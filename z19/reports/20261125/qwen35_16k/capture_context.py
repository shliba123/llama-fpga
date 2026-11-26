"""Read the finished 16K request's position and sparse native K/V vectors over JTAG."""
import hashlib
import json
from pathlib import Path
import re
import subprocess


def capture(build, output):
    import numpy as np
    work = Path(__file__).resolve().parent
    layout = json.loads((work/'layout.json').read_text())
    if hashlib.sha256((build/'plan.bin').read_bytes()).hexdigest() != layout['plan_sha256']:
        raise ValueError('Unexpected board address plan')
    server = (build/'runner/server.tcl').read_text()
    position = re.search(r'\bposition (0x[0-9a-f]+)',server).group(1)
    commands = [
        'source /opt/ssd/llama-fpga-z19-qwen35-int4-20261105/hardware_int4_001/cold_helpers_001.tcl',
        'connect -url tcp:127.0.0.1:3122', 'after 350', 'select_z19 PSU',
        'if {[read32 0x500000004]!=0x51333563 || ([read32 0x500000000]&5)} {error "Expected idle 16K image"}',
        f'set pos [read32 {position}]', 'puts "FINAL_POSITION $pos"',
        'if {$pos!=16383} {error "Firmware did not reach the terminal position"}']
    records = []
    output.mkdir(exist_ok=False)
    for layer in (3,23):
        for core in (0,1):
            for lane, kind in enumerate(('key','value')):
                logical = int(layout['full_layers'][str(layer)][core][lane],16)
                physical = 0x20000000 * (core+1) + logical-(0x800000000+(core<<31))
                for pos in (0,1024,16383):
                    address = physical + 1024*pos
                    name = f'l{layer}_c{core}_{kind}_p{pos}.bin'
                    commands.append(f'mrd -force -bin -file {name} 0x{address:x} 256')
                    records.append(dict(layer=layer,core=core,kind=kind,position=pos,physical=hex(address),file=name))
    commands += ['puts "TERMINAL_CACHE_CAPTURED"', 'disconnect']
    (output/'capture.tcl').write_text('\n'.join(commands)+'\n')
    with (output/'capture.log').open('w') as log:
        subprocess.run(['/opt/ssd/Vivado/2024.1/xsct-trim/bin/xsct','capture.tcl'],cwd=output,
                       stdout=log,stderr=subprocess.STDOUT,check=True,timeout=90)
    if 'TERMINAL_CACHE_CAPTURED' not in (output/'capture.log').read_text().splitlines():
        raise RuntimeError('Incomplete terminal K/V capture')
    for row in records:
        pred = np.fromfile(output/row['file'],dtype='<f4').astype('float64')
        ref = np.fromfile(work/'cpu_kv/kv'/row['file'],dtype='<f4').astype('float64')
        if pred.shape != (256,) or ref.shape != (256,) or not np.isfinite(pred).all():
            raise ValueError(f'Invalid cache row {row["file"]}')
        row['relative_l2'] = float(np.linalg.norm(pred-ref)/np.linalg.norm(ref))
        row['cosine'] = float(np.dot(pred,ref)/(np.linalg.norm(pred)*np.linalg.norm(ref)))
        row['max_abs'] = float(np.max(np.abs(pred-ref)))
    summary = dict(firmware_final_position=16383, vectors=records)
    (output/'comparison.json').write_text(json.dumps(summary,indent=2)+'\n')
