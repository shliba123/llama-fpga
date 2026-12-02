"""Stage the extended-context native Z19 project from the qualified INT4 source."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
Z19 = HERE.parents[1]
REPORT = Z19 / 'reports/20261105/qwen35_int4'
BASE = REPORT / 'nov20_resume/native16'
ATTENTION = (
    'QwenAttentionDot4', 'QwenAttentionValue4', 'QwenFullAttentionCached4',
    'QwenFullAttentionCore4', 'QwenFullAttentionGated4', 'QwenFullAttentionLayer4',
    'QwenKvCacheFp32', 'QwenProjectedFull4',
)
RUNNER_SHA = {
    'qwen35_board_runner.h': '0060afd4dd28b5e6e51625843a57a4f804d88e6fc19914e4a3509449a4dc0f8c',
    'qwen35_network_loader.c': '87ce36403ae147c27c49a2eee47be5c514dc140ef231262ebea8f270fe1a828f',
}


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def verified_copy(source, destination, expected):
    if digest(source) != expected:
        raise ValueError(f'Baseline hash mismatch for {source}')
    shutil.copyfile(source, destination)


def prepare(destination, prefetch_kv=False, prefetch_state=False, compact_int4=False, *, bringup_rtl=False):
    if bringup_rtl and (prefetch_kv or prefetch_state or compact_int4):
        raise ValueError('The bring-up RTL and native 16K image options are mutually exclusive')
    prefetch_state = prefetch_state or compact_int4
    destination = destination.resolve()
    if destination.exists():
        raise FileExistsError(f'Build directory already exists: {destination}')
    destination.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=destination.parent) as temp:
        work = Path(temp) / 'project'
        (work / 'rtl').mkdir(parents=True)
        base_hashes = json.loads((BASE / 'platform/source_manifest.json').read_text())
        for name, expected in base_hashes.items():
            if Path(name).suffix in ('.sv', '.v'):
                verified_copy(REPORT / 'source_018' / name, work / 'rtl' / name, expected)
        for name in ATTENTION:
            shutil.copyfile(Z19 / 'rtl' / (name + '.sv'), work / 'rtl' / (name + '.sv'))
        if bringup_rtl:
            subprocess.run(['patch', '-s', '-p1', '-i', str(Z19 / 'rtl/bringup.patch')],
                           cwd=work, check=True)
            work.rename(destination)
            return
        for directory in ('runner', 'board', 'platform'):
            (work / directory).mkdir()
        for name, expected in RUNNER_SHA.items():
            verified_copy(BASE / 'runner030' / name, work / 'runner' / name, expected)
        subprocess.run(['patch', '-s', '-p1', '-i', str(HERE / 'native16k.patch')],
                       cwd=work, check=True)
        if compact_int4:
            subprocess.run(['patch', '-s', '-p1', '-i', str(HERE / 'compact_int4.patch')],
                           cwd=work, check=True)
        for name in ('ps_only.tcl', 'ps_common.tcl'):
            shutil.copyfile(Z19 / 'board' / name, work / 'board' / name)
        bd = (BASE / 'platform/qwen35_platform_int4_bd_004.tcl').read_text()
        if bd.count('CONFIG.PSU__DDRC__BUS_WIDTH {16 Bit}') != 1:
            raise ValueError('Expected the native PS block design')
        (work / 'qwen35_platform_int4_bd_004.tcl').write_text(bd.replace(
            'CONFIG.PSU__DDRC__BUS_WIDTH {16 Bit}', 'CONFIG.PSU__DDRC__BUS_WIDTH {64 Bit}'))
        synth = (BASE / 'platform/synth.tcl').read_text().replace('../source_018/', '../rtl/')
        (work / 'platform/synth.tcl').write_text(synth.replace('NATIVE16_SYNTH_COMPLETE','QWEN_16K_SYNTH_COMPLETE'))
        shutil.copyfile(HERE / 'implement.tcl', work / 'platform/implement.tcl')
        args = json.loads((BASE / 'runner030/build_command.json').read_text())
        args = [a.replace('/home/monkey/qwen35_z19_nov20/model_native16/runner_030',
                          '@RUNNER@') for a in args]
        (work / 'runner/build_command.json').write_text(json.dumps(args, indent=2)+'\n')
        shutil.copyfile(HERE / 'build_runner.py', work / 'runner/build_runner.py')
        shutil.copyfile(BASE / 'platform/server33_retry.tcl', work / 'runner/server_base.tcl')
        shutil.copyfile(HERE / 'build.py', work / 'build.py')
        if prefetch_state:
            shutil.copyfile(HERE / 'prefetch/QwenLinearStateDma.sv', work / 'rtl/QwenLinearStateDma.sv')
            for name in ('QwenDeltaTile.sv', 'QwenLinearLayer8.sv'):
                path = work / 'rtl' / name
                source = path.read_text()
                if source.count('QwenStateDmaWide ') != 1:
                    raise ValueError(f'Unexpected state DMA instances in {name}')
                path.write_text(source.replace('QwenStateDmaWide ', 'QwenLinearStateDma '))
        if prefetch_kv or prefetch_state:
            image = '51333565' if prefetch_state else '51333564'
            if compact_int4:
                image = '51333566'
            shutil.copyfile(HERE / 'prefetch/QwenKvCacheFp32.sv', work / 'rtl/QwenKvCacheFp32.sv')
            for name, old_id in [('rtl/QwenComputeHost.sv', '51333563'),
                                 ('runner/qwen35_board_runner.h', '51333563'),
                                 ('runner/server_base.tcl', '51333533')]:
                path = work / name
                source = path.read_text()
                if source.count(old_id) != 1:
                    raise ValueError(f'Unexpected original image ID in {name}')
                path.write_text(source.replace(old_id, image))
        files = {str(p.relative_to(work)): digest(p) for p in sorted(work.rglob('*')) if p.is_file()}
        (work / 'sources.json').write_text(json.dumps(files, indent=2)+'\n')
        work.rename(destination)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory', type=Path)
    parser.add_argument('--bringup-rtl', action='store_true', help='Stage only the original Qwen3.5 bring-up RTL')
    parser.add_argument('--prefetch-kv', action='store_true', help='Stage the overlapping K/V reader (image 0x51333564)')
    parser.add_argument('--prefetch-state', action='store_true', help='Also queue linear-state reads (image 0x51333565)')
    parser.add_argument('--compact-int4', action='store_true', help='Stage the compact weight reader and both prefetch paths (image 0x51333566)')
    args = parser.parse_args()
    prepare(args.directory, args.prefetch_kv, args.prefetch_state, args.compact_int4, bringup_rtl=args.bringup_rtl)
