"""Check the 16K firmware ABI, complete platform address path and cached attention."""
import hashlib
import argparse
import json
from pathlib import Path
import subprocess
import sys
import tempfile

Z19 = Path(__file__).resolve().parents[1]
TESTS = Z19/'tests'
sys.path[:0] = [str(Z19/'tools'), str(Z19/'bringup'), str(Z19/'vivado/qwen35_native16k')]
from prepare import prepare
from qwen35_generate import prompt_payload
from qwen35_runtime_plan import build_plan, write_binary
from qwen35_state_layout import state_layout
from qwen35_context_vectors import make


def run(args, log):
    with log.open('w') as stream:
        command = subprocess.run(args, stdout=stream, stderr=subprocess.STDOUT)
    if command.returncode:
        raise RuntimeError(f'{args[0]} exited {command.returncode}\n{log.read_text()[-2500:]}')
    return log.read_text()


def validate(temp, prefetch_kv=False, prefetch_state=False, compact_manifest=None):
    system = temp/'system'
    prepare(system, prefetch_kv=prefetch_kv, prefetch_state=prefetch_state, compact_int4=compact_manifest is not None)
    src = system/'rtl'
    manifest = json.loads((Z19/'reports/20261105/qwen35_int4/nov24_astra/weights/shards_manifest.json').read_text())
    plans = {n: build_plan(manifest,n) for n in (1024,16384)}
    if compact_manifest is not None:
        plans[16384] = build_plan(json.loads(compact_manifest.read_text()), 16384)
        if plans[16384]['image_identity'] != 0x51333566:
            raise ValueError('Expected compact weight manifest')
    for n, plan in plans.items():
        layout = state_layout(n)
        assert layout['current_rtl_compatible'] and layout['status'] == 'rtl_integrated'
        write_binary(plan,temp/f'plan{n}.bin')
    assert not state_layout(8192)['current_rtl_compatible']
    assert not state_layout(16384,'float16')['current_rtl_compatible']
    frozen = json.loads((Z19/'reports/20261105/qwen35_int4/nov24_replacement/rtl_replay/input_hashes.json').read_text())
    baseline = next(v for k,v in frozen.items() if k.endswith('/plan.bin'))
    assert hashlib.sha256((temp/'plan1024.bin').read_bytes()).hexdigest()==baseline
    ids = [0,248044] + [(i*367)%248320 for i in range(16382)]
    (temp/'prompt.bin').write_bytes(prompt_payload(ids,1,16384))
    for invalid in [(ids,2), (ids+[0],1), ([248320],1), ([0],16385)]:
        try:
            prompt_payload(*invalid,16384)
        except ValueError:
            continue
        raise AssertionError('Invalid prompt was accepted')
    # Hosted C test replaces only the ELF section annotation and the ISA-specific barrier.
    runner=(system/'runner/qwen35_board_runner.h').read_text()
    runner=runner.replace('__attribute__((section(".bss.runner_constants"), aligned(8)))','__attribute__((aligned(8)))')
    runner=runner.replace('__asm__ volatile("dsb sy" ::: "memory");','__atomic_thread_fence(__ATOMIC_SEQ_CST);')
    (temp/'qwen35_board_runner.h').write_text(runner)
    loader=(system/'runner/qwen35_network_loader.c').read_text()
    (temp/'model_range.h').write_text(loader[loader.index('static int model_range'):loader.index('static uint32_t crc32_memory')])
    image_id = '0x51333565U' if prefetch_state else ('0x51333564U' if prefetch_kv else '0x51333563U')
    if compact_manifest is not None:
        image_id = '0x51333566U'
    run(['cc','-O2',f'-DTEST_IMAGE_ID={image_id}','-I',temp,TESTS/'qwen35_16k_runner.c','-o',temp/'test_runner','-lm'],temp/'cc.log')
    print(run([temp/'test_runner',temp/'plan16384.bin',temp/'prompt.bin'],temp/'runner.log'),end='')

    (temp/'math.cpp').write_text(f'#include "{TESTS / "qwen35_fp_test_math.h"}"\n')
    common=['verilator','-j','4','-Wno-fatal']
    run([*common,'--binary','--timing','-DQWEN_FAST_NORM','--top-module','Native16kPaths','--Mdir',temp/'platform',
         TESTS/'qwen35_native16k_paths.sv',src/'QwenPlatform.v',*sorted(src.glob('*.sv')),temp/'math.cpp'],temp/'platform_build.log')
    print(run([temp/'platform/VNative16kPaths'],temp/'paths.log').splitlines()[0])
    for capacity, lengths in [(1024,[1024]),(16384,[1025,16384])]:
        obj=temp/f'cache{capacity}'
        run([*common,'--cc','--exe','--build','-O3','--top-module','QwenFullAttentionCached4',
             f'-GCONTEXT_BITS={capacity.bit_length()-1}','--Mdir',obj,f'-I{src}',
             src/'QwenFullAttentionCached4.sv',src/'QwenFp32Sim.sv',src/'QwenFp32MathSim.sv',
             TESTS/'qwen_full_attention_cached.cpp'],temp/f'compile{capacity}.log')
        for n in lengths:
            inputs=temp/f'vectors{n}'
            make(inputs,n)
            log=run([obj/'VQwenFullAttentionCached4',inputs/'dot.bin',inputs/'value.bin',inputs/'gate.bin',str(capacity)],temp/f'cache{n}.log')
            print(log.splitlines()[-1],flush=True)


if __name__=='__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory', type=Path, nargs='?')
    parser.add_argument('--prefetch-kv', action='store_true')
    parser.add_argument('--prefetch-state', action='store_true')
    parser.add_argument('--compact-manifest', type=Path, help='Validate the compact INT4 image against this weights manifest')
    args = parser.parse_args()
    if args.directory:
        target=args.directory.resolve()
        target.mkdir(parents=True,exist_ok=False)
        validate(target, args.prefetch_kv, args.prefetch_state, args.compact_manifest)
    else:
        with tempfile.TemporaryDirectory() as directory:
            validate(Path(directory), args.prefetch_kv, args.prefetch_state, args.compact_manifest)
