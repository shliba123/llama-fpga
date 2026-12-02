"""Repack verified block80 dual-row shards without changing scale or weight bits."""
import argparse
import hashlib
import json
import tempfile
from pathlib import Path

from qwen35_weights import digest

ABI = 'qwen35_w4a16_dualrow_pack4_v1'
DTYPE = 'int4_group128_pack4_dualrow'
SOURCE_ABI = 'qwen35_w4a16_dualrow_v1'
SOURCE_DTYPE = 'int4_group128_block80_dualrow'


def row_bytes(columns):
    if columns <= 0 or columns % 128:
        raise ValueError(f'Invalid INT4 width {columns}')
    groups = columns // 128
    return 64 * groups + 16 * ((groups + 3) // 4)


def align256(size):
    return (size + 255) & ~255


def transcode_rows(data, groups, restore=False):
    """Operate on raw bytes, including the byte order of FP32 scales."""
    import numpy as np

    width = row_bytes(groups * 128)
    original = np.frombuffer(data, dtype=np.uint8)
    if restore:
        compact = original.reshape(-1, width)
        block = np.zeros((len(compact), groups, 80), dtype=np.uint8)
    else:
        block = original.reshape(-1, groups, 80)
        if np.any(block[:, :, 4:16]):
            raise ValueError('Nonzero block80 reserved bytes')
        compact = np.zeros((len(block), width), dtype=np.uint8)
    offset = 0
    for first in range(0, groups, 4):
        count = min(4, groups - first)
        group = block[:, first:first + count]
        header = compact[:, offset:offset + 16]
        scales = header[:, :4 * count]
        codes = compact[:, offset + 16:offset + 16 + 64 * count]
        if restore:
            if np.any(header[:, 4 * count:]):
                raise ValueError('Nonzero reserved compact scale lanes')
            group[:, :, :4] = scales.reshape(-1, count, 4)
            group[:, :, 16:] = codes.reshape(-1, count, 64)
        else:
            scales[:] = group[:, :, :4].reshape(-1, count * 4)
            codes[:] = group[:, :, 16:].reshape(-1, count * 64)
        offset += 16 + count * 64
    return (block if restore else compact).tobytes()


def zeros(stream, count):
    if count < 0 or count > 255 or stream.read(count) != bytes(count):
        raise ValueError('Invalid alignment padding')


def convert_bank(source, output, bank, restore=False):
    tensors = []
    for tensor in bank['tensors']:
        zeros(source, tensor['offset'] - source.tell())
        output.write(bytes(align256(output.tell()) - output.tell()))
        new = dict(tensor, offset=output.tell())
        if tensor['dtype'] == 'float32':
            payload = source.read(tensor['bytes'])
            if len(payload) != tensor['bytes']:
                raise ValueError('Truncated FP32 tensor')
            output.write(payload)
        else:
            if tensor['dtype'] != (DTYPE if restore else SOURCE_DTYPE):
                raise ValueError('Unexpected tensor format')
            rows, cols = tensor['shape']
            if rows <= 0 or rows % 2:
                raise ValueError('Unequal row stripes')
            old, new_width = cols // 128 * 80, row_bytes(cols)
            if restore:
                old, new_width = new_width, old
            height = rows // 2
            if tensor['stripe_bytes'] != align256(height * old) or tensor['bytes'] != 2 * tensor['stripe_bytes']:
                raise ValueError('Unexpected source stripe extent')
            new.update(dtype=SOURCE_DTYPE if restore else DTYPE, stripe_bytes=align256(height * new_width))
            for _ in range(2):
                for start in range(0, height, 1024):
                    size = min(1024, height - start) * old
                    raw = source.read(size)
                    if len(raw) != size:
                        raise ValueError('Truncated INT4 tensor')
                    output.write(transcode_rows(raw, cols // 128, restore))
                zeros(source, tensor['stripe_bytes'] - height * old)
                output.write(bytes(new['stripe_bytes'] - height * new_width))
        new['bytes'] = output.tell() - new['offset']
        tensors.append(new)
    zeros(source, bank['bytes'] - source.tell())
    if source.read(1):
        raise ValueError('Unlisted data after the last tensor')
    output.write(bytes(align256(output.tell()) - output.tell()))
    return dict(bank, tensors=tensors, bytes=output.tell())


def convert(manifest_path, source_dir, destination):
    from qwen35_runtime_plan import build_plan, write_binary

    original = json.loads(manifest_path.read_text())
    if original['abi'] != SOURCE_ABI or original['group'] != 128 or original['block_bytes'] != 80:
        raise ValueError('Expected block80 group128 weights')
    build_plan(original, 16384)
    if destination.exists():
        raise FileExistsError(destination)
    destination.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=destination.parent) as stage:
        output = Path(stage) / 'compact'
        output.mkdir()
        compact = dict(original, abi=ABI, cores=[], source_block80_manifest_sha256=digest(manifest_path),
                       groups_per_packet=4, header_bytes=16)
        del compact['block_bytes']
        for bank in original['cores']:
            if Path(bank['file']).name != bank['file']:
                raise ValueError('Expected a shard filename')
            source = source_dir / bank['file']
            if digest(source) != bank['sha256']:
                raise ValueError(f'Source SHA-256 mismatch for {source}')
            path = output / bank['file']
            with source.open('rb') as src, path.open('xb') as dst:
                converted = convert_bank(src, dst, bank)
            converted.update(sha256=digest(path), source_block80_sha256=bank['sha256'])
            with path.open('rb') as src, tempfile.TemporaryFile(dir=stage) as restored:
                rebuilt = convert_bank(src, restored, converted, restore=True)
                restored.seek(0)
                checksum = hashlib.sha256()
                for chunk in iter(lambda: restored.read(1 << 20), b''):
                    checksum.update(chunk)
            if rebuilt['tensors'] != bank['tensors'] or rebuilt['bytes'] != bank['bytes'] or checksum.hexdigest() != bank['sha256']:
                raise ValueError(f'Lossless reconstruction failed for {source}')
            compact['cores'].append(converted)
        (output / 'manifest.json').write_text(json.dumps(compact, indent=2) + '\n')
        plan = build_plan(compact, 16384)
        write_binary(plan, output / 'plan.bin')
        (output / 'plan.json').write_text(json.dumps(plan, indent=2) + '\n')
        output.rename(destination)
    return compact


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('manifest', type=Path)
    parser.add_argument('source_dir', type=Path)
    parser.add_argument('output', type=Path)
    args = parser.parse_args()
    for bank in convert(args.manifest, args.source_dir, args.output)['cores']:
        print(bank['file'], bank['bytes'], bank['sha256'], flush=True)
