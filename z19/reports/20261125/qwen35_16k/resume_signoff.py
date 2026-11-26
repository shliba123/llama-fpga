"""Finish the original routed job and record its artifacts, keeping the submission intact."""
import fcntl
import hashlib
import json
from pathlib import Path
import subprocess

HERE = Path(__file__).resolve().parent
BUILD = HERE.parent
PLATFORM = BUILD/'platform'


def sha(path):
    with path.open('rb') as src:
        total=hashlib.sha256()
        for block in iter(lambda:src.read(1<<20), b''):
            total.update(block)
        return total.hexdigest()


def save(path, data):
    temp=path.with_suffix('.tmp')
    temp.write_text(json.dumps(data,indent=2)+'\n')
    temp.replace(path)


def main():
    with (BUILD/'build.lock').open('a') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        if (BUILD/'build_complete.json').exists():
            return
        for name,digest in json.loads((BUILD/'sources.json').read_text()).items():
            if sha(BUILD/name)!=digest:
                raise ValueError('Submitted source changed: '+name)
        impl=PLATFORM/'project/qwen35_platform.runs/impl_1'
        checkpoint=impl/'qwen35bd_wrapper_routed.dcp'
        script=HERE/'implement_resumed.tcl'
        assert (impl/'.route_design.end.rst').exists()
        note=dict(checkpoint=sha(checkpoint), script=sha(script),
                  original_run_status='Not started phys_opt_design (Post-Route)')
        save(HERE/'signoff_resume.json', note)
        subprocess.run(['/opt/ssd/Vivado/2024.1/bin/vivado','-mode','batch','-source',script,
                        '-tclargs',checkpoint],cwd=PLATFORM,check=True)
        bit=PLATFORM/'qwen35_native64_16k.bit'
        elf=BUILD/'runner/network_loader.elf'
        if 'All user specified timing constraints are met.' not in (PLATFORM/'native16k_routed_timing.rpt').read_text():
            raise RuntimeError('Timing is open')
        products={file.name:sha(file) for file in (bit,elf)}
        assert products[elf.name]=='eade76d74048e79aaf720bf2a929ecb1b9ee0edad063c8ae960f6634784da479'
        save(HERE/'signoff_resume.json',dict(note,products=products))
        save(BUILD/'build_complete.json',products)
        print('QWEN_NATIVE16K_BUILD_COMPLETE',products,flush=True)


if __name__=='__main__':
    main()
