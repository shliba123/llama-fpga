"""Qualify compact weights on the replacement Z19 using the existing JTAG loader."""
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import signal
import struct
import subprocess
import sys
import time

import board_ab as board

HERE = Path(__file__).resolve().parent
BUILD = HERE.parent
WORK = board.ROOT / 'dec02_kv_prefetch_d229bb681229/physical_ab'
PARENT = board.ROOT / 'dec02_state_prefetch_15b2eebefc80'
PARENT_ID, COMPACT_ID = 0x51333565, 0x51333566
SHORT = ('blue_before', 'blue_after', 'blue_final')
TASKS = ('think_power_16k', 'think_stock_16k', 'think_area_16k')
WEIGHTS = HERE / 'weights'
MANIFEST = WEIGHTS / 'manifest.json'


def status(stage):
    board.save(HERE / 'status.json', dict(stage=stage, time=time.strftime('%Y-%m-%dT%H:%M:%S%z')))
    print(stage, flush=True)


def run_case(name, compact):
    reference = board.read(board.QUAL / 'board' / (name + '.json'))
    if compact:
        plan, identity, output = WEIGHTS / 'plan.bin', COMPACT_ID, HERE / 'compact'
    else:
        plan, identity, output = board.OLD / 'plan.bin', PARENT_ID, HERE / 'baseline'
    output.mkdir(exist_ok=True)
    result = output / (name + '.json')
    if not result.exists():
        ids = output / (name + '.input')
        ids.write_text(json.dumps(reference['input_ids']))
        limit = 8 if name in (*SHORT, 'real_prompt_1025') else 16385 - len(reference['input_ids'])
        command = [sys.executable, HERE / 'qwen35_generate.py', '--host', '127.0.0.1',
                   '--model', board.ROOT / 'nov24_astra_001/snapshot/model', '--plan-binary', plan,
                   '--input-ids', ids, '--max-new-tokens', str(limit), '--output', result, '--timeout', '14400']
        env = dict(os.environ, PYTHONPATH=str(board.DRIVER), HF_HUB_OFFLINE='1')
        with (output / (name + '.log')).open('w') as log:
            subprocess.run(command, cwd=output, env=env, stdout=log, stderr=subprocess.STDOUT, check=True)
    actual = board.read(result)
    bits = lambda record: b''.join(struct.pack('<f', x) for x in record['logits'])
    if (actual['image_identity'] != identity or actual['input_ids'] != reference['input_ids'] or
        actual['generated_ids'] != reference['generated_ids'] or bits(actual) != bits(reference)):
        raise RuntimeError(f'Output mismatch for {name}')
    print(name, len(actual['generated_ids']), actual['decode_tokens_per_second'], flush=True)


def baseline():
    if board.board_id() == 0x51333563:
        board.activate(WORK, PARENT, 0x51333563, PARENT_ID)
    if board.board_id() != PARENT_ID:
        raise RuntimeError('Unexpected original image')
    for name in SHORT:
        run_case(name, False)


def preload():
    manifest = board.read(MANIFEST)
    if len(set(b['bytes'] for b in manifest['cores'])) != 1:
        raise ValueError('The qualified transfer expects equal shard lengths')
    size = manifest['cores'][0]['bytes']
    hashes = [b['sha256'] for b in manifest['cores']]
    src = board.verified(board.QUAL / 'preload.tcl', '8422abfc73e4a44204a04755d3e6a2bd22adc0ebd12314a1fbccf769382c5d6b').read_text()
    src = src[:src.index('mwr -force -bypass-cache-sync 0xff5e0230')]
    src = re.sub(r'^set model .*$', 'set model {' + str(WEIGHTS) + '}', src, flags=re.M)
    src = re.sub(r'^set shard_bytes .*$', f'set shard_bytes {size}', src, flags=re.M)
    src = re.sub(r'^set hashes .*$', 'set hashes {'+' '.join(hashes)+'}', src, flags=re.M)
    src = src.replace('0x51333503', hex(PARENT_ID)).replace('frequency 15000000','frequency 10000000')
    script = HERE / 'preload.tcl'
    script.write_text(src + (HERE/'preload_parts.tcl').read_text())
    if board.listening():
        board.stop_ours(WORK, PARENT_ID)
    log = HERE / 'preload.log'
    for attempt in range(6):
        if log.exists():
            prior = log.read_text()
            if 'MIT_16K_PRELOAD_VERIFIED' in prior:
                break
            retryable = ('usb bulk read failed', 'Invalid DAP IDCODE', 'Cannot flush JTAG server queue',
                         'JTAG_PRELOAD_NO_PROGRESS', 'ftdi_write_data failed', 'Cable is busy', 'context does not support')
            if not any(e.lower() in prior.lower() for e in retryable):
                raise RuntimeError('Prior transfer failed; inspect preload.log')
            log.rename(HERE / ('preload_interrupted_%d.log' % time.time_ns()))
        with log.open('w') as stream:
            worker = subprocess.Popen([board.XSCT, script], cwd=HERE, stdin=subprocess.DEVNULL,
                                      stdout=stream, stderr=subprocess.STDOUT, start_new_session=True)
            while worker.poll() is None:
                time.sleep(3)
                if time.time() - log.stat().st_mtime > 180 and worker.poll() is None:
                    os.killpg(worker.pid, signal.SIGTERM)
                    try:
                        worker.wait(timeout=8)
                    except subprocess.TimeoutExpired:
                        os.killpg(worker.pid, signal.SIGKILL)
                        worker.wait()
                    stream.write('JTAG_PRELOAD_NO_PROGRESS\n')
                    break
        if worker.returncode == 0 and f'MIT_16K_PRELOAD_VERIFIED bytes={2*size}' in log.read_text().splitlines():
            break
        time.sleep(4)
    lines = log.read_text().splitlines()
    if (f'MIT_16K_PRELOAD_VERIFIED bytes={2*size}' not in lines or
        any(not any(x.startswith(f'PHYSICAL_SHARD_SHA core={c} ') and x.endswith(h) for x in lines)
            for c, h in enumerate(hashes))):
        raise RuntimeError('Physical compact weight SHA-256 check incomplete')
    board.save(HERE/'weights_ready.json', dict(bytes=2*size, hashes=hashes))


def install():
    products = board.read(BUILD / 'build_complete.json')
    bit = board.verified(BUILD/'platform/qwen35_native64_16k.bit', products['qwen35_native64_16k.bit'])
    board.verified(BUILD/'runner/network_loader.elf', products['network_loader.elf'])
    if 'All user specified timing constraints are met.' not in (BUILD/'platform/native16k_routed_timing.rpt').read_text():
        raise RuntimeError('Timing did not close')
    manifest = board.read(MANIFEST)
    if board.read(HERE/'weights_ready.json')['hashes'] != [b['sha256'] for b in manifest['cores']]:
        raise RuntimeError('Wrong physical weights')
    src = board.verified(board.QUAL/'reload_16k.tcl','fb5f01ef65d983369d668a8f8752da197e25e24d1b5297e42e5d7d13051e0dc8').read_text()
    src = src.replace('0x51333503', hex(PARENT_ID)).replace('0x51333563', hex(COMPACT_ID))
    first=src.index('    mrd -force -bin -file retention.bin')
    end=src.index('    puts "QWEN35_PL_RELOAD_PASS', first)
    checks=[]
    for layer in (15,19):
        for c,bank in enumerate(manifest['cores']):
            tensor=next(t for t in bank['tensors'] if t['name']==f'layers.{layer}.mlp.down_proj.weight')
            address=0x20000000*(c+1)+tensor['offset']
            with (WEIGHTS/bank['file']).open('rb') as stream:
                stream.seek(tensor['offset']); raw=stream.read(tensor['bytes'])
            sha=hashlib.sha256(raw).hexdigest()
            checks.append(f'    mrd -force -bin -file retention.bin {address:#x} {len(raw)//4}\n'
                          f'    if {{[file size retention.bin]!={len(raw)} || [lindex [exec sha256sum retention.bin] 0] ne "{sha}"}} {{error "Retained weight mismatch"}}\n'
                          f'    puts "RETAINED_EDIT {address:#x} {len(raw)} {sha}"\n')
    script=HERE/'reload.tcl'; script.write_text(src[:first]+''.join(checks)+src[end:])
    log=HERE/'reload.log'
    board.call(log,[board.XSCT,script,bit,products[bit.name]],600)
    if log.read_text().count('RETAINED_EDIT ')!=4 or 'QWEN35_PL_RELOAD_PASS_ALL_A53_HALTED' not in log.read_text():
        raise RuntimeError('Weight retention or PL load failed')
    server_log=HERE/'server.log'
    with server_log.open('w') as out:
        proc=subprocess.Popen([board.XSCT,BUILD/'runner/server.tcl'],cwd=HERE,stdin=subprocess.DEVNULL,
                              stdout=out,stderr=subprocess.STDOUT,start_new_session=True)
    board.save(HERE/'server.json',dict(pid=proc.pid,identity=COMPACT_ID))
    for _ in range(120):
        if 'JTAG_MAILBOX_SERVER_READY localhost:19019' in server_log.read_text().splitlines():
            if board.board_id()==COMPACT_ID:
                return
            break
        if proc.poll() is not None:
            break
        time.sleep(1)
    raise RuntimeError('Compact inference service failed to start')


def test():
    if board.board_id()!=COMPACT_ID:
        raise RuntimeError('Unexpected board image')
    sys.path.insert(0,str(board.QUAL))
    from board_acceptance import reject_overflow
    for name in (*SHORT,'real_prompt_1025',*TASKS):
        status(name)
        run_case(name,True)
    board.save(HERE/'compact/overflow.json',reject_overflow())
    status('prefill_16384')
    run_case('prefill_16384',True)


if __name__=='__main__':
    action=sys.argv[1]
    with (WORK/'physical.lock').open('a') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        status(action)
        {'baseline':baseline,'preload':preload,'install':install,'test':test}[action]()
        status(action+'_complete')
