"""Profile one native-16K decoder step with a bounded AXI service and optional verified MIT weights."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import struct
import sys

HERE = Path(__file__).resolve().parent
Z19 = HERE.parents[1]
WEIGHTS = Z19 / 'reports/20261105/qwen35_int4/nov24_astra/weights/shards_manifest.json'
sys.path.insert(0, str(Z19 / 'tools'))
from qwen35_compact_int4 import ABI as COMPACT_ABI


def build(work):
    rtl = work / 'system/rtl'
    obj = work / 'profile'
    obj.mkdir(exist_ok=True)
    # test_qwen35_context16k.py already adapted the ARM barrier and ELF section.
    runner = (work / 'qwen35_board_runner.h').read_text()
    start = runner.index('static void native_copy(')
    end = runner.index('static uint32_t native_small_parameters', start)
    host_copy = ('static void native_copy(void *destination, uint64_t logical, unsigned bytes) {\n'
                 '    if (!model_range(logical, bytes)) __builtin_trap();\n'
                 '    profile_copy(destination, logical, bytes);\n}\n')
    (obj / 'profile_runner.h').write_text(runner[:start] + host_copy + runner[end:])
    subprocess.run(['cc', '-O2', '-std=gnu11', '-I', work, '-I', obj, '-c', HERE / 'runner.c',
                    '-o', obj / 'runner.o'], check=True)
    with (obj / 'build.log').open('w') as out:
        subprocess.run(['verilator', '-j', '4', '-Wno-fatal', '--cc', '--exe', '--build', '-O3', '-DQWEN_FAST_NORM',
                        '--top-module', 'PlatformTest', '--Mdir', obj, HERE / 'PlatformTest.sv',
                        rtl / 'QwenPlatform.v', *sorted(rtl.glob('*.sv')), HERE / 'profile.cpp',
                        '-LDFLAGS', str(obj / 'runner.o')], stdout=out, stderr=subprocess.STDOUT, check=True)


def measure(work, position, delay, state_delay, output, weights):
    if state_delay is None:
        state_delay = delay
    command = [work / 'profile/VPlatformTest', work / 'plan16384.bin', str(position), str(delay), str(state_delay)]
    if weights:
        if position != 0:
            raise ValueError('The two-token real-weight run starts at position zero')
        magic, = struct.unpack_from('<I', (work / 'plan16384.bin').read_bytes())
        if magic == 0x35350405:
            manifest = json.loads((weights / 'manifest.json').read_text())
            original = json.loads(WEIGHTS.read_text())
            if (manifest['abi'] != COMPACT_ABI or manifest['revision'] != original['revision'] or
                [b['source_block80_sha256'] for b in manifest['cores']] != [b['sha256'] for b in original['cores']]):
                raise ValueError('Expected the compact MIT release')
        else:
            manifest = json.loads(WEIGHTS.read_text())
        for shard in manifest['cores']:
            path = weights / shard['file']
            with path.open('rb') as stream:
                digest = hashlib.sha256()
                for block in iter(lambda: stream.read(1 << 20), b''):
                    digest.update(block)
            if digest.hexdigest() != shard['sha256']:
                raise ValueError(f'Edited-weight digest mismatch for {path}')
            command.append(path)
    raw = subprocess.check_output(command, text=True)
    records = []
    for line in raw.splitlines():
        name, *values = line.split()
        if name == 'token':
            token, logit = map(int, values)
            records.append(dict(token=token, logit_bits=logit, stages={}, linear_cycles_per_core=[{}, {}]))
        elif name == 'linear':
            core, part, cycles = values
            records[-1]['linear_cycles_per_core'][int(core)][part] = int(cycles)
        else:
            cycles, read, write = map(int, values)
            records[-1]['stages'][name] = dict(cycles=cycles, read_bytes=read, write_bytes=write)
    assert len(records) == (2 if weights else 1)
    for record in records:
        stages = record['stages']
        assert len(stages) == 5
        for linear in record['linear_cycles_per_core']:
            assert len(linear) == 6 and sum(linear.values()) == stages['linear_attention']['cycles']
        record['total'] = {key: sum(row[key] for row in stages.values())
                           for key in ('cycles', 'read_bytes', 'write_bytes')}
    report = dict(position=position, first_beat_delay_cycles=delay, max_aggregate_beats_per_cycle=3,
                  linear_state_first_beat_delay=state_delay, clock_hz=200_000_000, weights=manifest['revision'] if weights else 'zero-valued W4A16 rows',
                  input_ids=[248045] if weights else None, records=records)
    output.write_text(json.dumps(report, indent=2) + '\n')
    print(raw, end='')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('work', type=Path, help='directory created by test_qwen35_context16k.py')
    parser.add_argument('output', type=Path)
    parser.add_argument('--position', type=int, default=63)
    parser.add_argument('--delay', type=int, default=64)
    parser.add_argument('--state-delay', type=int, help='override first read delay for linear-state addresses only')
    parser.add_argument('--weights', type=Path, help='directory of both verified MIT-edited shards')
    parser.add_argument('--built', action='store_true')
    args = parser.parse_args()
    work = args.work.resolve()
    if not args.built:
        build(work)
    measure(work, args.position, args.delay, args.state_delay, args.output, args.weights)
