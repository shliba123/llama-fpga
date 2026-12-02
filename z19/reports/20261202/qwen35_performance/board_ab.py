"""Run the MIT-weight timing comparison on monkey using the archived replacement Z19."""
import argparse
import fcntl
import hashlib
import json
import os
from pathlib import Path
import signal
import socket
import subprocess
import sys
import time

ROOT = Path.home() / 'qwen35_z19_nov20'
OLD = ROOT / 'nov25_qwen35_ctx16k_de1eb8cfa011'
QUAL = OLD / 'qualification'
COLD = ROOT / 'nov24_replacement_full_001'
XSCT = Path('/opt/ssd/Vivado/2024.1/xsct-trim/bin/xsct')
DRIVER = Path('/opt/ssd/llama-fpga-z19-qwen35-int4-20261105/runner_source_005')
SOURCE = Path(__file__).resolve().parent
GENERATOR = SOURCE / 'qwen35_generate.py'
if not GENERATOR.is_file():
    GENERATOR = SOURCE.parents[2] / 'tools/qwen35_generate.py'
sys.path.insert(0, str(DRIVER))


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def read(path):
    return json.loads(path.read_text())


def save(path, obj):
    temp = path.with_suffix('.tmp')
    temp.write_text(json.dumps(obj, indent=2) + '\n')
    temp.replace(path)


def call(log, command, timeout):
    with log.open('w') as out:
        subprocess.run(command, cwd=log.parent, stdout=out, stderr=subprocess.STDOUT, check=True, timeout=timeout)


def verified(path, sha):
    if digest(path) != sha:
        raise ValueError(f'Unexpected file digest: {path}')
    return path


def listening():
    with socket.socket() as probe:
        probe.settimeout(1)
        return probe.connect_ex(('127.0.0.1', 19019)) == 0


def board_id():
    from inference_network import Connection
    client = Connection('127.0.0.1')
    try:
        identity, capacity = client.request(0)
        cap, hz = client.request(11)
        flags, _ = client.request(10)
        if cap != 0x51335201 or capacity != 16384 or hz <= 0 or flags & 5:
            raise RuntimeError('Firmware is busy or its capabilities differ')
        return identity
    finally:
        client.close()


def prepare(work):
    if (work / 'weights_ready').exists():
        raise RuntimeError('This session already prepared DDR')
    if listening():
        raise RuntimeError('An inference service already owns the board')
    probe = work / 'before_init.log'
    call(probe, [XSCT, OLD / 'board_status.tcl'], 40)
    initial = probe.read_text().splitlines()
    for line in ('DNA0 44c121c5', 'DNA1 013a5543', 'DNA2 40000000', 'mstr 81040010', 'clk 01010602'):
        if line not in initial:
            raise RuntimeError(f'Unexpected cold board state: missing {line}')
    cold = verified(COLD / 'cold.tcl', 'c0d48f15dcdf5e8c04963ac914202d56613f287669d90f32aaa6506ab1080f37')
    wrapper = verified(COLD / 'cold_only.sh', '167878108db23557fd6afe2184b9d29bfdaf75568ec5e1a69e152e0760dea997')
    call(work / 'cold.log', ['bash', wrapper, 'perf', cold], 330)
    if 'QWEN35_INT4_COLD_INIT_DDR_PASS' not in (work / 'cold_perf.log').read_text().splitlines():
        raise RuntimeError('Cold DDR qualification failed')
    call(work / 'preload.log', [XSCT, QUAL / 'preload.tcl'], 7200)
    if 'MIT_16K_PRELOAD_VERIFIED bytes=472166400' not in (work / 'preload.log').read_text().splitlines():
        raise RuntimeError('MIT weight verification failed')
    (work / 'weights_ready').write_text(time.strftime('%Y-%m-%dT%H:%M:%S%z') + '\n')


def run_preload(script, log, idle_timeout):
    with log.open('w') as stream:
        proc = subprocess.Popen([XSCT, script], cwd=log.parent, stdout=stream, stderr=subprocess.STDOUT,
                                stdin=subprocess.DEVNULL, start_new_session=True)
        while proc.poll() is None:
            time.sleep(3)
            if time.time() - log.stat().st_mtime > idle_timeout and proc.poll() is None:
                os.killpg(proc.pid, signal.SIGTERM)
                try:
                    proc.wait(timeout=8)
                except subprocess.TimeoutExpired:
                    os.killpg(proc.pid, signal.SIGKILL)
                    proc.wait()
                stream.write('JTAG_PRELOAD_NO_PROGRESS\n')
                break
    return proc.returncode


def resume_weights(work):
    if listening() or (work / 'weights_ready').exists():
        raise RuntimeError('RAM is already in service')
    old = verified(QUAL / 'preload.tcl', '8422abfc73e4a44204a04755d3e6a2bd22adc0ebd12314a1fbccf769382c5d6b')
    prefix, marker, _ = old.read_text().partition('set chunk_bytes ')
    if not marker or 'EXTENDED_PHYSICAL_WINDOWS_PASS' not in prefix:
        raise RuntimeError('Unexpected archived preload script')
    clock = 'puts "JTAG_HZ [jtag frequency 15000000]"'
    if prefix.count(clock) != 1:
        raise RuntimeError('Unexpected archived JTAG frequency setup')
    prefix = prefix.replace(clock, '''set frequency_set 0
foreach rate {10000000 7500000 15000000} {
    if {![catch {jtag frequency $rate} actual]} {set frequency_set 1; break}
}
if {!$frequency_set} {error "Unable to set JTAG frequency"}
puts "JTAG_HZ $actual"''')
    script = work / 'preload_parts.tcl'
    script.write_text(prefix + (SOURCE / 'preload_parts.tcl').read_text())
    log = work / 'preload.log'
    for attempt in range(5):
        if log.exists():
            previous = log.read_text()
            faults = ('usb bulk read failed', 'Invalid DAP IDCODE', 'Cannot flush JTAG server queue',
                      'JTAG_PRELOAD_NO_PROGRESS', 'ftdi_write_data failed')
            if not any(fault in previous for fault in faults):
                raise RuntimeError('Previous transfer log has no recoverable JTAG error')
            index = 1
            while (work / f'preload_interrupted_{index:02}.log').exists():
                index += 1
            log.rename(work / f'preload_interrupted_{index:02}.log')
        if run_preload(script, log, idle_timeout=150) == 0:
            break
        if attempt < 4:
            time.sleep(5)
    else:
        raise RuntimeError('JTAG transfer did not complete after five attempts')
    text = log.read_text()
    if (text.count('WEIGHT_VERIFIED core=') != 114 or text.count('PHYSICAL_SHARD_SHA core=') != 2
            or 'MIT_16K_PRELOAD_VERIFIED bytes=472166400' not in text.splitlines()):
        raise RuntimeError('Incomplete physical weight verification')
    (work / 'weights_ready').write_text(time.strftime('%Y-%m-%dT%H:%M:%S%z') + '\n')


def stop_ours(work, identity):
    if board_id() != identity:
        raise RuntimeError('Unexpected resident image')
    owner = read(work / 'server.json')
    pid = owner['pid']
    if owner['identity'] != identity or Path(f'/proc/{pid}/cwd').resolve() != work:
        raise RuntimeError('The listener was started by another process')
    os.killpg(pid, signal.SIGTERM)
    for _ in range(50):
        if not listening():
            break
        time.sleep(.2)
    else:
        raise RuntimeError('Listener still owns the board')
    # The frozen reload procedure requires all A53 cores halted at entry.
    tcl = work / 'halt_idle.tcl'
    tcl.write_text(f'''source /opt/ssd/llama-fpga-z19-qwen35-int4-20261105/hardware_int4_001/cold_helpers_001.tcl
connect -url tcp:127.0.0.1:3122
select_z19 PSU
if {{[read32 0xffcc100c]!=0x44c121c5 || [read32 0xffcc1010]!=0x013a5543 || [read32 0xffcc1014]!=0x40000000}} {{error "Z19 DNA"}}
if {{[read32 0x500000004]!={identity} || ([read32 0x500000000]&9)!=8}} {{error "Unexpected engine state"}}
select_z19 {{Cortex-A53 #0}}
if {{[string match {{Running*}} [state]]}} {{stop}}
require_halted
disconnect
''')
    call(work / 'halt_idle.log', [XSCT, tcl], 40)


def verified_image(build):
    bit = build / 'platform/qwen35_native64_16k.bit'
    elf = build / 'runner/network_loader.elf'
    products = read(build / 'build_complete.json')
    verified(bit, products[bit.name])
    verified(elf, products[elf.name])
    if 'All user specified timing constraints are met.' not in (build / 'platform/native16k_routed_timing.rpt').read_text():
        raise RuntimeError('Full-system timing has not closed')
    return bit, products[bit.name]


def reload_image(script, bit, checksum, log):
    call(log, [XSCT, script, bit, checksum], 600)
    text = log.read_text()
    if text.count('RETAINED_EDIT ') != 4 or 'QWEN35_PL_RELOAD_PASS_ALL_A53_HALTED' not in text:
        raise RuntimeError('PL reconfiguration or weight retention failed')


def activate(work, build, previous, target):
    if not (work / 'weights_ready').exists():
        raise RuntimeError('Verified weights required')
    bit, checksum = verified_image(build)
    if listening():
        stop_ours(work, previous)
    elif previous != 0x51333503:
        raise RuntimeError('Missing previous inference service')
    template = verified(QUAL / 'reload_16k.tcl', 'fb5f01ef65d983369d668a8f8752da197e25e24d1b5297e42e5d7d13051e0dc8').read_text()
    assert template.count('0x51333503') == template.count('0x51333563') == 1
    # Apply both substitutions to different lines, including a rollback to the baseline.
    reload = ''.join(line.replace('0x51333503', hex(previous)) if '0x51333503' in line
                     else line.replace('0x51333563', hex(target)) for line in template.splitlines(keepends=True))
    script = work / f'reload_{target:x}.tcl'
    script.write_text(reload)
    log = work / f'reload_{target:x}.log'
    reload_image(script, bit, checksum, log)
    start_firmware(build, target, work / f'server_{target:x}.log')


def start_firmware(build, target, server_log):
    work = server_log.parent
    with server_log.open('w') as stream:
        proc = subprocess.Popen([XSCT, build / 'runner/server.tcl'], cwd=work, stdin=subprocess.DEVNULL,
                                stdout=stream, stderr=subprocess.STDOUT, start_new_session=True)
    save(work / 'server.json', dict(pid=proc.pid, identity=target))
    for _ in range(120):
        if 'JTAG_MAILBOX_SERVER_READY localhost:19019' in server_log.read_text().splitlines():
            if board_id() != target:
                raise RuntimeError('Unexpected loaded image')
            return
        if proc.poll() is not None:
            break
        time.sleep(1)
    raise RuntimeError('Firmware service failed to start')


def generate_case(result, input_ids, limit, plan, generator):
    if not result.exists():
        result.parent.mkdir(exist_ok=True)
        inputs = result.with_suffix('.input')
        inputs.write_text(json.dumps(input_ids))
        command = [sys.executable, generator, '--host', '127.0.0.1',
                   '--model', ROOT / 'nov24_astra_001/snapshot/model', '--plan-binary', plan,
                   '--input-ids', inputs, '--max-new-tokens', str(limit), '--output', result, '--timeout', '14400']
        env = dict(os.environ, PYTHONPATH=str(DRIVER), HF_HUB_OFFLINE='1')
        with result.with_suffix('.log').open('w') as log:
            subprocess.run(command, env=env, cwd=result.parent, stdout=log, stderr=subprocess.STDOUT, check=True)
    return read(result)


def test(work, identity, variant, full16k):
    sys.path.insert(0, str(QUAL))
    from board_acceptance import reject_overflow
    if board_id() != identity:
        raise RuntimeError('The requested variant is not active')
    out = work / variant
    cases = ['blue_before', 'blue_after', 'blue_final', 'real_prompt_1025']
    if variant in ('candidate', 'state'):
        cases += ['think_power_16k', 'think_stock_16k', 'think_area_16k']
        if full16k:
            cases.append('prefill_16384')
    for name in cases:
        old = read(QUAL / 'board' / f'{name}.json')
        limit = 8 if name.startswith('blue_') or name == 'real_prompt_1025' else 16385 - len(old['input_ids'])
        actual = generate_case(out / (name + '.json'), old['input_ids'], limit, OLD / 'plan.bin', GENERATOR)
        if actual['image_identity'] != identity or actual['input_ids'] != old['input_ids'] or actual['generated_ids'] != old['generated_ids']:
            raise RuntimeError(f'Token comparison failed in {name}')
        print(variant, name, len(actual['generated_ids']), actual['first_token_seconds'], actual['decode_tokens_per_second'], flush=True)
    save(out / 'overflow.json', reject_overflow())


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('build', type=Path, help='independent candidate build directory on monkey')
    parser.add_argument('action', choices=('prepare', 'resume-weights', 'original', 'candidate', 'state', 'restore', 'restore-state'))
    parser.add_argument('--full16k', action='store_true')
    parser.add_argument('--session', type=Path, help='reuse verified board weights and a service started by this experiment')
    args = parser.parse_args()
    work = args.session.resolve() if args.session else args.build.resolve() / 'physical_ab'
    work.mkdir(exist_ok=True)
    with (work / 'physical.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        if args.action == 'prepare':
            prepare(work)
        elif args.action == 'resume-weights':
            resume_weights(work)
        else:
            target, previous = {
                'original': (0x51333563, 0x51333503), 'candidate': (0x51333564, 0x51333563),
                'state': (0x51333565, 0x51333563), 'restore': (0x51333563, 0x51333564),
                'restore-state': (0x51333563, 0x51333565),
            }[args.action]
            if not listening() or board_id() != target:
                activate(work, args.build if args.action in ('candidate', 'state') else OLD, previous, target)
            if args.action in ('original', 'candidate', 'state'):
                test(work, target, args.action, args.full16k)
