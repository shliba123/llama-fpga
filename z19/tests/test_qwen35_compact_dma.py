"""Build the compact dual DMA and compare nonzero GEMV output under AXI stalls."""
import subprocess
import tempfile
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / 'vivado/qwen35_native16k'))
from prepare import prepare


def test_compact_dma():
    with tempfile.TemporaryDirectory() as directory:
        work = Path(directory)
        prepare(work/'system', compact_int4=True)
        rtl = work/'system/rtl'
        names = ['QwenDenseDmaInt4Dual','QwenDenseDmaInt4','QwenDenseInt4x32',
                 'QwenBlockQuant16','QwenInt4Dot32','QwenIntScaleFp32','QwenFp32Sim','QwenFp32MathSim']
        subprocess.run(['verilator','--cc','--exe','--build','-j','4','-O3','-Wno-fatal',
                        '--Mdir',work/'obj','--top-module',names[0],*[rtl/(n+'.sv') for n in names],
                        HERE/'qwen35_compact_dma.cpp'],check=True)
        subprocess.run([work/'obj/VQwenDenseDmaInt4Dual'],check=True)


if __name__ == '__main__':
    test_compact_dma()
