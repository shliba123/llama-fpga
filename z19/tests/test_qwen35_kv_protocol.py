"""Exercise overlapping KV reads, held outputs, late AXI errors and recovery."""
import argparse
import json
from pathlib import Path
import re
import subprocess

HERE = Path(__file__).resolve().parent


def test(work, output):
    results = {}
    for variant in ('original', 'candidate'):
        src = work / variant / 'system/rtl'
        obj = work / variant / 'kv_protocol'
        obj.mkdir(exist_ok=True)
        with (obj / 'build.log').open('w') as log:
            subprocess.run(['verilator', '--cc', '--exe', '--build', '-j', '4', '-Wno-fatal',
                            '--top-module', 'QwenKvCacheFp32', '-GCONTEXT_BITS=14', '--Mdir', obj,
                            src / 'QwenKvCacheFp32.sv', src / 'QwenStateDmaWide.sv', HERE / 'qwen35_kv_prefetch.cpp'],
                           check=True, stdout=log, stderr=subprocess.STDOUT)
        args = [obj / 'VQwenKvCacheFp32']
        if variant == 'candidate':
            args.append('prefetch')
        line = subprocess.check_output(args, text=True)
        print(variant, line, end='')
        assert line.startswith('KV_PROTOCOL_PASS ')
        results[variant] = {key: int(value) for key, value in re.findall(r'(\w+)=(\d+)', line)}
    output.write_text(json.dumps(results, indent=2) + '\n')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('work', type=Path)
    parser.add_argument('output', type=Path)
    args = parser.parse_args()
    test(args.work.resolve(), args.output)
