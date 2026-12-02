"""Exercise the recurrent and convolution state DMA geometries in the staged image."""
import argparse
from pathlib import Path
import subprocess

if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('work', type=Path)
    args = parser.parse_args()
    work = args.work.resolve()
    src = work / 'system/rtl'
    for bursts in (192, 256):
        obj = work / f'state_dma{bursts}'
        obj.mkdir(exist_ok=True)
        with (obj/'build.log').open('w') as log:
            subprocess.run(['verilator', '--cc', '--exe', '--build', '-j', '4', '-Wno-fatal',
                            '--top-module', 'QwenLinearStateDma', f'-GBURSTS={bursts}', '--Mdir', obj,
                            src/'QwenLinearStateDma.sv', src/'QwenStateDmaWide.sv',
                            Path(__file__).resolve().with_name('qwen35_state_read_ahead.cpp')],
                           stdout=log, stderr=subprocess.STDOUT, check=True)
        subprocess.run([obj/'VQwenLinearStateDma', str(bursts)], check=True)
