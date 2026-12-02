"""Compare compiled baseline and prefetch cached-attention RTL using identical inputs."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
from pathlib import Path
import re
import subprocess

from qwen35_context_vectors import make, make_dense


def measure(root, output, jobs):
    variants = ('original', 'candidate')
    cases = [(name, delay, 0) for name in ('64', '1025', '16384') for delay in (0, 32, 64, 100)]
    cases.extend(('dense127', 32, burst) for burst in (0, 504, 1014))
    fixtures = root / 'sweep'
    fixtures.mkdir(exist_ok=True)
    for name in dict.fromkeys(case[0] for case in cases):
        if name.startswith('dense'):
            make_dense(fixtures / name, int(name[5:]))
        else:
            make(fixtures / name, int(name))

    def run(item):
        variant, (name, delay, burst) = item
        directory = fixtures / name
        target = directory / f'{variant}-{delay}-{burst}.bin'
        args = [root / variant / 'cache16384/VQwenFullAttentionCached4',
                *(directory / f'{part}.bin' for part in ('dot', 'value', 'gate')),
                '16384', str(delay), target, str(burst)]
        log = subprocess.check_output(args, text=True, stderr=subprocess.STDOUT)
        if 'QWEN_FULL_ATTENTION_CACHED4_PASS' not in log:
            raise RuntimeError(log)
        cycles = [int(x) for x in re.findall(r'CACHED_RUN \d+ cycles=(\d+)', log)]
        assert len(cycles) == 4 and target.stat().st_size == 4096
        return dict(cycles=cycles[0], recovery_cycles=cycles[3], max_abs=float(log.split('max_abs=')[1]),
                    sha256=hashlib.sha256(target.read_bytes()).hexdigest())

    items = [(variant, case) for case in cases for variant in variants]
    with ThreadPoolExecutor(max_workers=jobs) as workers:
        results = dict(zip(items, workers.map(run, items)))
    rows = []
    for case in cases:
        name, delay, burst = case
        baseline, candidate = [results[variant, case] for variant in variants]
        assert baseline['sha256'] == candidate['sha256']
        n = int(name.removeprefix('dense'))
        rows.append(dict(fixture=name, tokens=n, extra_read_latency_cycles=delay, injected_fault_burst=burst,
                         read_bursts_per_success=8*n, write_bursts_per_success=8, original=baseline, candidate=candidate))
    report = dict(simulator=subprocess.check_output(['verilator', '--version'], text=True).strip(), rows=rows)
    output.write_text(json.dumps(report, indent=2) + '\n')
    for row in rows:
        print(row['fixture'], row['extra_read_latency_cycles'], row['injected_fault_burst'],
              row['original']['cycles'], row['candidate']['cycles'])


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('work', type=Path, help='contains the two test_qwen35_context16k.py builds: original and candidate')
    parser.add_argument('output', type=Path)
    parser.add_argument('--jobs', type=int, default=3)
    args = parser.parse_args()
    measure(args.work.resolve(), args.output, args.jobs)
