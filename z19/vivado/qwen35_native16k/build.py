"""Build the staged A53 runner and the 200 MHz FPGA image on the lab host."""
from concurrent.futures import ThreadPoolExecutor
import fcntl
import hashlib
import json
from pathlib import Path
import subprocess
import sys

HERE=Path(__file__).resolve().parent
VIVADO='/opt/ssd/Vivado/2024.1/bin/vivado'


def command(args, cwd, log):
    with (cwd/log).open('w') as stream:
        subprocess.run(args,cwd=cwd,stdout=stream,stderr=subprocess.STDOUT,check=True)


def fpga():
    cwd=HERE/'platform'
    for name in ('synth','implement'):
        command([VIVADO,'-mode','batch','-source',name+'.tcl'],cwd,name+'.stdout')
    return cwd/'qwen35_native64_16k.bit'


def cpu():
    cwd=HERE/'runner'
    command([sys.executable,'build_runner.py'],cwd,'build.stdout')
    return cwd/'network_loader.elf'


if __name__=='__main__':
    with (HERE/'build.lock').open('a') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        for name, sha in json.loads((HERE/'sources.json').read_text()).items():
            if hashlib.sha256((HERE/name).read_bytes()).hexdigest()!=sha:
                raise RuntimeError(f'Staged source changed: {name}')
        with ThreadPoolExecutor(max_workers=2) as pool:
            jobs=[pool.submit(task) for task in (cpu,fpga)]
            products=[job.result() for job in jobs]
        final={p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in products}
        (HERE/'build_complete.json').write_text(json.dumps(final,indent=2)+'\n')
        print('QWEN_NATIVE16K_BUILD_COMPLETE',final,flush=True)
