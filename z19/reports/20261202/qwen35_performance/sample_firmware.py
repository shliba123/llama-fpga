"""Sample the running A53's stage in a separate 256-token calibration on the baseline."""
import argparse
from collections import Counter
import fcntl
import json
import os
from pathlib import Path
import subprocess
import sys
import time

from board_ab import DRIVER, GENERATOR, OLD, QUAL, ROOT, XSCT, board_id, read, save


def observer(directory):
    runner = OLD / 'runner'
    cc = Path(read(runner / 'build_command.json')[0])
    nm = subprocess.check_output([cc.with_name('aarch64-none-elf-nm'), '-nS', runner / 'network_loader.elf'], text=True)
    names = ('runner_position', 'runner_layer_index', 'runner_phase', 'runner_input_count', 'runner_generated')
    required = set(names) | {'runner_active'}
    addr = {words[3]: int(words[0], 16) for row in nm.splitlines() if len(words := row.split()) == 4
            and words[3] in required and int(words[1], 16) == 4}
    assert addr.keys() == required
    start = min(addr[n] for n in names)
    count = 1 + (max(addr[n] for n in names) - start) // 4
    assert count <= 32 and 0xfffc0000 <= start < 0xfffe0000
    indices = ' '.join(str((addr[n] - start) // 4) for n in names)
    script = directory / 'sample.tcl'
    script.write_text(f'''source /opt/ssd/llama-fpga-z19-qwen35-int4-20261105/hardware_int4_001/cold_helpers_001.tcl
connect -url tcp:127.0.0.1:3122
select_z19 PSU
if {{[read32 0xffcc100c]!=0x44c121c5 || [read32 0xffcc1010]!=0x013a5543 || [read32 0xffcc1014]!=0x40000000 || [read32 0x500000004]!=0x51333563}} {{error "Expected baseline on the qualified Z19"}}
set seed 3519
puts SAMPLE_READY
flush stdout
set deadline [expr {{[clock seconds]+240}}]
while {{![file exists observer.stop] && [clock seconds]<$deadline}} {{
    if {{[read32 {addr['runner_active']}]}} {{
        set block [mrd -force -value {start} {count}]
        set values {{}}
        foreach index {{{indices}}} {{lappend values [expr {{wide([lindex $block $index]) & 0xffffffff}}]}}
        puts "SAMPLE [clock milliseconds] [join $values {{ }}]"
        flush stdout
    }}
    set seed [expr {{(1664525 * $seed + 1013904223) & 0xffffffff}}]
    after [expr {{36 + (($seed >> 8) % 67)}}]
}}
disconnect
''')
    return script


def run_calibration(work):
    if board_id() != 0x51333563:
        raise RuntimeError('Expected idle original hardware')
    out = work / 'sampling'
    out.mkdir(exist_ok=True)
    if (out / 'summary.json').exists():
        return
    reference = read(QUAL / 'board/think_power_16k.json')
    ids = reference['input_ids']
    (out / 'prompt.json').write_text(json.dumps(ids))
    gold = reference['generated_ids'][:256]
    env = dict(os.environ, PYTHONPATH=str(DRIVER), HF_HUB_OFFLINE='1')
    observed = {}
    for name in ('control','sampled'):
        path = out / (name + '.json')
        if not path.exists():
            args = [sys.executable, GENERATOR, '--model', ROOT/'nov24_astra_001/snapshot/model',
                    '--host', '127.0.0.1', '--plan-binary', OLD/'plan.bin', '--input-ids', out/'prompt.json',
                    '--max-new-tokens', '256', '--output', path, '--timeout', '240']
            proc = None
            with (out / (name + '.log')).open('w') as log, (out/'samples.log').open('a') as samples:
                try:
                    if name == 'sampled':
                        (out/'observer.stop').unlink(missing_ok=True)
                        proc = subprocess.Popen([XSCT, observer(out)], cwd=out, stdout=samples, stderr=subprocess.STDOUT)
                        for _ in range(80):
                            if 'SAMPLE_READY' in (out/'samples.log').read_text().splitlines(): break
                            if proc.poll() is not None: raise RuntimeError('OCM sampler failed')
                            time.sleep(.25)
                        else: raise RuntimeError('OCM sampler startup timeout')
                    subprocess.run(args, cwd=out, env=env, stdout=log, stderr=subprocess.STDOUT, check=True)
                finally:
                    if proc:
                        (out/'observer.stop').touch()
                        proc.wait(timeout=20)
        result = read(path)
        assert result['input_ids'] == ids and result['generated_ids'] == gold and result['image_identity'] == 0x51333563
        observed[name] = result['decode_tokens_per_second']
    categories = Counter()
    for line in (out/'samples.log').read_text().splitlines():
        if not line.startswith('SAMPLE '): continue
        _, position, layer, phase, inputs, _ = map(int, line.split()[1:])
        if inputs != len(ids) or not inputs <= position < inputs + len(gold) - 1: continue
        if phase in (1, 2) and layer < 24:
            kind = 'full' if layer % 4 == 3 else 'linear'
            category = kind + ('_configure' if phase == 1 else '_compute_and_readback')
        else:
            category = {0:'embedding',3:'head_configure',4:'head_compute'}.get(phase,'other')
        categories[category] += 1
    assert sum(categories.values()) >= 100
    report = dict(generated_per_run=256, exact_match=True, tokens_per_sec=observed, samples=sum(categories.values()),
                  counts=dict(categories), scope='A53 phase sampled in OCM; layer execution includes its MLP')
    save(out / 'summary.json', report)
    print(json.dumps(report), flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('build', type=Path)
    args = parser.parse_args()
    work = args.build.resolve() / 'physical_ab'
    while not (args.build / 'build_complete.json').exists():
        state = read(work / 'workflow.json')['stage']
        if state == 'failed':
            raise RuntimeError('Earlier board job stopped')
        if state == 'waiting_for_bitstream':
            with (work / 'physical.lock').open('a') as lock:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
                run_calibration(work)
            break
        time.sleep(12)
