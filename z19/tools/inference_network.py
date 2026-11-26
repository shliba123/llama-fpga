#!/usr/bin/env python3
"""Load the author's repacked model and drive Z19 inference over PS Ethernet."""
import argparse
import hashlib
import heapq
import json
from pathlib import Path
import random
import socket
import struct
import time
import zlib

from repack_context import Layout, shard_address

CHUNK = 1 << 20
WIRE = struct.Struct('<IIIIQ')


class Connection:
    def __init__(self, host):
        self.sock = socket.create_connection((host, 19019), timeout=15)
        self.sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        self.sequence = 0

    def close(self):
        self.sock.close()

    def request(self, op, address=0, length=0, data=b''):
        self.sequence += 1
        self.sock.sendall(WIRE.pack(0x5a194e51, op, self.sequence, length, address) + data)
        answer = bytearray()
        while len(answer) < WIRE.size:
            part = self.sock.recv(WIRE.size - len(answer))
            if not part:
                raise RuntimeError('Board closed the connection')
            answer.extend(part)
        magic, status, seq, value, count = WIRE.unpack(answer)
        if (magic, status, seq) != (0x5a194e52, 0, self.sequence):
            raise RuntimeError(f'Invalid board response: {answer.hex()}')
        return value, count

    def check_identity(self, config):
        magic, tokens = self.request(0)
        control = int(config['control_base'], 0)
        mode = self.read(control + 0x54)
        if (magic, tokens, mode) != (77, config['max_tokens'], 2):
            raise RuntimeError(f'Wrong image: {magic=} {tokens=} {mode=}')
        if config.get('core1_memory_ports', 1) == 2 and self.read(control + 0x58) != 3:
            raise RuntimeError('Expected the dual-HPC image (feature mask 3)')
        print(f'NETWORK_IDENTITY_PASS max_tokens={tokens} memory_mode={mode}', flush=True)

    def write(self, address, data):
        crc, count = self.request(1, address, len(data), data)
        if count != len(data) or crc != zlib.crc32(data):
            raise RuntimeError(f'DDR write CRC mismatch at {address:#x}: {crc:08x}')

    def zero(self, address, length):
        crc, count = self.request(5, address, length)
        if count != length or crc != zlib.crc32(bytes(length)):
            raise RuntimeError(f'DDR zero CRC mismatch at {address:#x}')

    def read(self, address):
        value, count = self.request(3, address)
        if count != 4:
            raise RuntimeError('CSR read response length mismatch')
        return value

    def csr_write(self, address, value):
        _, count = self.request(4, address, value)
        if count != 4:
            raise RuntimeError('CSR write response length mismatch')


class Tokenizer:
    """Byte-exact BPE algorithm from au250/host_sdk.c, using its tkz.bin."""
    def __init__(self, path):
        self.vocab, self.scores = [], []
        with path.open('rb') as f:
            self.max_length, = struct.unpack('<I', f.read(4))
            for _ in range(32000):
                score, length = struct.unpack('<fI', f.read(8))
                if not 0 < length <= self.max_length:
                    raise ValueError('Invalid tokenizer length')
                word = f.read(length)
                if len(word) != length:
                    raise ValueError('Truncated tokenizer')
                self.vocab.append(word)
                self.scores.append(score)
            if f.read(1):
                raise ValueError('Trailing tokenizer data')
        self.lookup = {word: i for i, word in enumerate(self.vocab)}

    def encode(self, text):
        tokens = [1]
        if text:
            tokens.append(self.lookup[b' '])
        for char in text:
            data = char.encode('utf-8')
            if data in self.lookup:
                tokens.append(self.lookup[data])
            else:
                tokens.extend(byte + 3 for byte in data)
        # Keep the original highest-score, leftmost-tie rule. A linked list and
        # heap avoid rescanning the whole prompt for every merge at 16K context.
        previous = list(range(-1, len(tokens) - 1))
        following = list(range(1, len(tokens))) + [-1]
        versions = [0] * len(tokens)
        pending = []

        def offer(left):
            if left < 0:
                return
            right = following[left]
            if right < 0:
                return
            candidate = self.lookup.get(self.vocab[tokens[left]] + self.vocab[tokens[right]])
            if candidate is not None and self.scores[candidate] > -1e10:
                heapq.heappush(pending, (-self.scores[candidate], left, right,
                                        versions[left], versions[right], candidate))

        for left in range(len(tokens) - 1):
            offer(left)
        while pending:
            _, left, right, left_version, right_version, candidate = heapq.heappop(pending)
            if (following[left] != right or versions[left] != left_version or
                    versions[right] != right_version):
                continue
            tokens[left] = candidate
            versions[left] += 1
            versions[right] += 1
            following[left] = following[right]
            following[right] = -2
            if following[left] >= 0:
                previous[following[left]] = left
            offer(previous[left])
            offer(left)
        result, current = [], 0
        while current >= 0:
            result.append(tokens[current])
            current = following[current]
        return result

    def decode(self, tokens):
        pieces, previous = [], 0
        for token in tokens:
            if token == 2:
                break
            piece = self.vocab[token]
            if previous == 1 and piece.startswith(b' '):
                piece = piece[1:]
            if len(piece) == 6 and piece.startswith(b'<0x') and piece.endswith(b'>'):
                piece = bytes([int(piece[3:5], 16)])
            pieces.append(piece)
            previous = token
        return b''.join(pieces).decode('utf-8', errors='replace')


def plan(model):
    for row in (model / 'load_plan.tsv').read_text().splitlines():
        if not row or row.startswith('#'):
            continue
        core, offset, size, label = row.split('\t')
        yield int(core), int(offset), int(size), label


def transfer(conn, model, manifest, verify_only=False):
    files = [(model / shard['file']).open('rb') for shard in manifest['shards']]
    config = manifest['hardware']
    done, checksums = 0, [0, 0]
    start = last = time.monotonic()
    try:
        for core, offset, size, label in plan(model):
            files[core].seek(offset)
            for advance in range(0, size, CHUNK):
                data = files[core].read(min(CHUNK, size - advance))
                if len(data) != min(CHUNK, size - advance):
                    raise ValueError('Truncated model shard')
                address = shard_address(config, core, offset + advance)
                if verify_only:
                    crc, count = conn.request(2, address, len(data))
                    if (crc, count) != (zlib.crc32(data), len(data)):
                        raise RuntimeError(f'Weight readback CRC mismatch at {address:#x}')
                else:
                    conn.write(address, data)
                checksums[core] = zlib.crc32(data, checksums[core])
                done += len(data)
            now = time.monotonic()
            if now - last > 10:
                print(f'WEIGHTS progress={done}/{manifest["static_upload_bytes"]} '
                      f'MiB_s={done / (now-start) / 2**20:.2f} {label}', flush=True)
                last = now
        expected = [int(s['static_upload_crc32'], 16) for s in manifest['shards']]
        if checksums != expected or done != manifest['static_upload_bytes']:
            raise ValueError('Source static weight CRC/size differs from author-verified manifest')
        result = dict(bytes=done, seconds=time.monotonic()-start, crc32=[f'{v:08x}' for v in checksums])
        print(('WEIGHT_READBACK_PASS ' if verify_only else 'WEIGHT_UPLOAD_DDR_CRC_PASS ') + json.dumps(result), flush=True)
        return result
    finally:
        for f in files:
            f.close()


def clear_kv(conn, config, tokens):
    layout = Layout(config['max_tokens'])
    tokens = (tokens + 15) // 16 * 16
    if not 0 < tokens <= config['max_tokens']:
        raise ValueError('Context exceeds the built layout')
    total = 0
    for core, split in enumerate(config['dma_split']):
        for layer in range(32):
            for head in range(16):
                base = layout.embedding + layer * layout.layer + layout.norm + head * layout.head + 3 * layout.q
                for start, width in ((0, 128), (128, 128), (256, 4), (260, 4)):
                    for bank in range(split):
                        offset = base + start * layout.tokens + bank * width * layout.tokens // split
                        length = width * tokens // split
                        for advance in range(0, length, CHUNK):
                            chunk = min(CHUNK, length - advance)
                            conn.zero(shard_address(config, core, offset + advance), chunk)
                            total += chunk
    print(f'KV_CLEAR_DDR_CRC_PASS tokens={tokens} bytes={total}', flush=True)


def context_command_budget(prefill_tokens, new_tokens, max_tokens):
    # The last output is returned to the host without another accelerator input.
    commands = prefill_tokens + new_tokens - 1
    if prefill_tokens < 1 or new_tokens < 1 or commands > max_tokens:
        raise ValueError('Requested context exceeds the bitstream limit')
    return commands


def memory_counters(conn, config):
    if config.get('core1_memory_ports', 1) != 2:
        return None
    base = int(config['control_base'], 0)

    def read64(offset):
        for _ in range(4):
            high = conn.read(base + offset + 4)
            low = conn.read(base + offset)
            if high == conn.read(base + offset + 4):
                return (high << 32) | low
        raise RuntimeError('Memory counter changed too quickly for a consistent read')

    return dict(read_bytes=[read64(0x60 + 8*i) for i in range(2)],
                read_bursts=[conn.read(base + 0x70 + 4*i) for i in range(2)],
                response_stall_cycles=[conn.read(base + 0x78 + 4*i) for i in range(2)])


def infer(conn, model, manifest, prompt, new_tokens, timeout, prefill_window=1, stop_on_eos=True):
    config = manifest['hardware']
    base = int(config['control_base'], 0)
    tokenizer = Tokenizer(model / 'tkz.bin')
    tokens = tokenizer.encode(f'[INST] {prompt} [/INST]')
    budget = context_command_budget(len(tokens), new_tokens, config['max_tokens'])
    if not 1 <= prefill_window <= 32:
        raise ValueError('Prefill window must be between 1 and 32 (hardware FIFO is 64)')
    files = [(model / shard['file']).open('rb') for shard in manifest['shards']]
    loaded = set()
    def embedding(token):
        if not 0 <= token < 32000:
            raise ValueError(f'Invalid output token: {token}')
        if token not in loaded:
            for core, f in enumerate(files):
                f.seek(token * 4096)
                data = f.read(4096)
                if len(data) != 4096:
                    raise ValueError('Truncated embedding')
                conn.write(shard_address(config, core, token * 4096), data)
            loaded.add(token)
    def wait_status(predicate):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            value = conn.read(base + 4)
            if predicate(value):
                return value
            time.sleep(0.002)
        snapshot = {hex(offset): conn.read(base + offset) for offset in (4, 8, 0x20, 0x4c, 0x50)}
        raise TimeoutError(f'Accelerator stalled: {snapshot}')
    try:
        conn.csr_write(base + 0xc0, 1)
        time.sleep(0.05)
        if any(conn.read(base + off) for off in (4, 0x20, 0x4c, 0x50)):
            raise RuntimeError('Accelerator reset did not clear counters')
        clear_kv(conn, config, budget)
        for token in set(tokens):
            embedding(token)
        print(f'PREFILL_WINDOW {prefill_window}', flush=True)
        print('PREFILL_TOKENS ' + json.dumps(tokens), flush=True)
        start = time.monotonic()
        for index, token in enumerate(tokens):
            last = index + 1 == len(tokens)
            conn.csr_write(base, (0x50000 if last else 0x30000) | token)
            if not last and (index + 1) % prefill_window == 0:
                wait_status(lambda value: value & 0xffff == index + 1)
                if (index + 1) % 64 == 0:
                    print(f'PREFILL_PROGRESS completed={index + 1}/{len(tokens)} '
                          f'seconds={time.monotonic() - start:.3f}', flush=True)
        generated, times = [], []
        first_output_counters = None
        for index in range(new_tokens):
            value = wait_status(lambda value: value & 0x80000000)
            # StateGen's position counter wraps after the last cache slot.
            completed = len(tokens) + index
            if value & 0xffff != completed % config['max_tokens']:
                raise RuntimeError(f'Output completion counter mismatch: {value:#x}, expected {completed}')
            token = value >> 16 & 0x7fff
            if token >= 32000:
                raise ValueError(f'Invalid output token: {token}')
            generated.append(token)
            times.append(time.monotonic() - start)
            print(f'DECODE index={index} token={token} seconds={times[-1]:.3f} '
                  f'text={json.dumps(tokenizer.decode(generated), ensure_ascii=False)}', flush=True)
            conn.csr_write(base + 0x80, 1)
            if index == 0:
                first_output_counters = memory_counters(conn, config)
            if (stop_on_eos and token == 2) or index + 1 == new_tokens:
                break
            embedding(token)
            conn.csr_write(base, 0x90000 | token)
        rejected = conn.read(base + 0x50)
        if rejected:
            raise RuntimeError('Hardware rejected a token')
        submitted, status = conn.read(base + 0x4c), conn.read(base + 4)
        completed = len(tokens) + len(generated) - 1
        if submitted != completed or status != completed % config['max_tokens']:
            raise RuntimeError(f'Final counters differ: {submitted=}, {status=}, {completed=}')
        return dict(prompt=prompt, prefill_window=prefill_window,
                    prefill_tokens=tokens, generated_tokens=generated,
                    generated_text=tokenizer.decode(generated), token_seconds=times,
                    command_budget=budget, completed_commands=completed,
                    stop_on_eos=stop_on_eos,
                    rejected=rejected, submitted=submitted, status=status,
                    memory_counters_first_output=first_output_counters,
                    memory_counters_final=memory_counters(conn, config))
    finally:
        for f in files:
            f.close()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['identity', 'benchmark', 'upload', 'verify', 'infer'])
    parser.add_argument('--host', default='172.31.209.19')
    parser.add_argument('--model', type=Path, required=True)
    prompts = parser.add_mutually_exclusive_group()
    prompts.add_argument('--prompt', default='Hello!')
    prompts.add_argument('--prompt-file', type=Path)
    parser.add_argument('--new-tokens', type=int, default=24)
    parser.add_argument('--timeout', type=float, default=120)
    parser.add_argument('--prefill-window', type=int, default=1,
                        help='Number of prompt tokens queued before waiting, 1..32')
    parser.add_argument('--result', type=Path)
    args = parser.parse_args()
    manifest = json.loads((args.model / 'model_manifest.json').read_text())
    config = manifest['hardware']
    if config['max_tokens'] != 16384 or config['memory_topology'] != 'ps_only':
        raise ValueError('The loader must match the 16K PS-only image')
    if hashlib.sha256((args.model / 'tkz.bin').read_bytes()).hexdigest() != manifest['tokenizer_sha256']:
        raise ValueError('Tokenizer SHA256 mismatch')
    conn = Connection(args.host)
    try:
        conn.check_identity(config)
        result = {}
        if args.action == 'benchmark':
            data = random.Random(0x5a19).randbytes(CHUNK)
            start = time.monotonic()
            for i in range(64):
                conn.write(int(config['ps_base'], 0) + i * CHUNK, data)
            elapsed = time.monotonic() - start
            result = dict(bytes=64 * CHUNK, seconds=elapsed, MiB_s=64 / elapsed)
            print('ETHERNET_DDR_BENCHMARK_CRC_PASS ' + json.dumps(result), flush=True)
        elif args.action in ('upload', 'verify'):
            result = transfer(conn, args.model, manifest, verify_only=args.action == 'verify')
        elif args.action == 'infer':
            transfer(conn, args.model, manifest, verify_only=True)
            prompt = args.prompt_file.read_text() if args.prompt_file else args.prompt
            result = infer(conn, args.model, manifest, prompt, args.new_tokens,
                           args.timeout, args.prefill_window)
            print('INFERENCE_COMPLETED ' + json.dumps(result, ensure_ascii=False), flush=True)
        if args.result:
            args.result.write_text(json.dumps(result, ensure_ascii=False, indent=2) + '\n')
    finally:
        conn.close()


if __name__ == '__main__':
    main()
