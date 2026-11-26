"""Activate the routed native 16K build on the prepared replacement board and run acceptance."""
import fcntl
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
import time

from board_acceptance import ASTRA, ROOT, RUNNERS, read

WORK = Path(__file__).resolve().parent
BUILD = WORK.parent
PLATFORM = BUILD / 'platform'
XSCT = '/opt/ssd/Vivado/2024.1/xsct-trim/bin/xsct'


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def update(stage, **details):
    now = time.strftime('%Y-%m-%dT%H:%M:%S%z')
    result = dict(stage=stage, time=now, **details)
    temp = WORK / 'stage.tmp'
    temp.write_text(json.dumps(result, indent=2)+'\n')
    temp.replace(WORK / 'stage.json')
    print(now, stage, details, flush=True)


def checked_text(path, before, after):
    if path.count(before) != 1:
        raise ValueError('Unexpected baseline Tcl')
    return path.replace(before, after)


def prepare_reload():
    source = ROOT / 'nov24_replacement_full_001/reload.tcl'
    if digest(source) != '6670b344c147e50dc6a9bd0e5e9e5a57481c54d4c76da1bd8f482bc1720f063f':
        raise ValueError('The replacement-board reload procedure changed')
    code = source.read_text()
    previous = next(line for line in code.splitlines() if 'Native checker completion missing' in line)
    code = checked_text(code, previous, '''    foreach {reg val} {0xffcc100c 0x44c121c5 0xffcc1010 0x013a5543 0xffcc1014 0x40000000 0xfd070000 0x81040410} {
        if {[read32 $reg]!=$val} {error "Unexpected replacement board or DDR configuration"}
    }''')
    code = checked_text(code, '0x51333533', '0x51333563')
    extents = read(ASTRA/'bundle/patch/manifest.json')['extents']
    if len(extents) != 4:
        raise ValueError('Expected the four published edit extents')
    lines = []
    for entry in extents:
        addr, size, sha = entry['physical'], entry['size'], entry['after_sha256']
        if size != 1146880 or not re.fullmatch('[0-9a-f]{64}', sha):
            raise ValueError('Invalid edit extent')
        lines += [f'    mrd -force -bin -file retention.bin 0x{addr:x} {size//4}',
                  f'    if {{[file size retention.bin]!={size} || [lindex [exec sha256sum retention.bin] 0] ne "{sha}"}} {{error "Post-reload weight mismatch at 0x{addr:x}"}}',
                  f'    puts "RETAINED_EDIT 0x{addr:x} {size} {sha}"']
    marker='    puts "QWEN35_PL_RELOAD_PASS_ALL_A53_HALTED SHA256=$digest"'
    code = checked_text(code, marker, '\n'.join(lines+[marker]))
    (WORK/'reload_16k.tcl').write_text(code)


def run():
    update('waiting_for_route_and_weights')
    while True:
        preload = (WORK/'preload.log').read_text()
        if ('MIT_16K_PRELOAD_VERIFIED bytes=472166400' in preload.splitlines()
                and (BUILD/'build_complete.json').exists()
                and (WORK/'cpu/software_16384.json').exists()):
            break
        time.sleep(15)
    for core in range(2):
        checked = re.findall(rf'^WEIGHT_VERIFIED core={core} offset=(\d+) bytes=(\d+) sha256=([0-9a-f]{{64}})$',
                             preload, re.M)
        offset = 0
        for address, size, _ in checked:
            assert int(address) == offset
            offset += int(size)
        assert offset == 236083200
    products=read(BUILD/'build_complete.json')
    bit=PLATFORM/'qwen35_native64_16k.bit'
    assert digest(bit)==products[bit.name]
    assert digest(BUILD/'runner/network_loader.elf')==products['network_loader.elf']
    timing=(PLATFORM/'native16k_routed_timing.rpt').read_text()
    if 'All user specified timing constraints are met.' not in timing:
        raise ValueError('The routed timing report has failing paths')
    route=(PLATFORM/'native16k_route.rpt').read_text()
    def nets(name):
        return int(re.search(r'# of '+name+r'\.+\s*:\s*(\d+)',route).group(1))
    assert nets('routable nets') == nets('fully routed nets') > 0 and nets('nets with routing errors') == 0
    if subprocess.check_output(['ss','-Hlnpt','sport = :19019'],text=True).strip():
        raise RuntimeError('A separate inference service is listening')
    prepare_reload()
    update('programming', bit_sha256=products[bit.name])
    with (WORK/'reload.log').open('x') as log:
        subprocess.run([XSCT, WORK/'reload_16k.tcl', bit, products[bit.name]], cwd=WORK,
                       stdout=log, stderr=subprocess.STDOUT, timeout=300, check=True)
    reload_log=(WORK/'reload.log').read_text()
    if f'QWEN35_PL_RELOAD_PASS_ALL_A53_HALTED SHA256={products[bit.name]}' not in reload_log.splitlines():
        raise RuntimeError('PL activation or retained weight verification failed')
    update('starting_firmware', elf_sha256=products['network_loader.elf'])
    with (WORK/'server.log').open('x') as log:
        server=subprocess.Popen([XSCT, BUILD/'runner/server.tcl'], cwd=WORK, stdin=subprocess.DEVNULL,
                               stdout=log, stderr=subprocess.STDOUT, start_new_session=True)
    (WORK/'server.pid').write_text(str(server.pid)+'\n')
    deadline=time.monotonic()+120
    while 'JTAG_MAILBOX_SERVER_READY localhost:19019' not in (WORK/'server.log').read_text().splitlines():
        if server.poll() is not None or time.monotonic()>deadline:
            raise RuntimeError('New firmware service failed to start')
        time.sleep(1)
    sys.path.insert(0,str(RUNNERS))
    from inference_network import Connection
    conn=Connection('127.0.0.1')
    try:
        image, capacity = conn.request(0)
        capability, frequency = conn.request(11)
        flags, count = conn.request(10)
    finally:
        conn.close()
    assert (image,capacity,capability)==(0x51333563,16384,0x51335201) and frequency>0 and flags & 5 == 0
    resident=dict(image_identity=hex(image), capacity=capacity, capability=hex(capability),
                  tick_frequency=frequency, flags=flags, count=count, bit_sha256=products[bit.name],
                  elf_sha256=products['network_loader.elf'], retained_extents=reload_log.count('RETAINED_EDIT '))
    (WORK/'initial_resident.json').write_text(json.dumps(resident,indent=2)+'\n')
    update('running_board_cases', identity=hex(image), capacity=capacity)
    with (WORK/'acceptance.log').open('x') as log:
        subprocess.run([sys.executable,'-u',WORK/'board_acceptance.py',BUILD,WORK/'board',
                        '--references',WORK/'cpu'],cwd=WORK,stdout=log,stderr=subprocess.STDOUT,check=True)
    update('complete')


if __name__=='__main__':
    with (WORK/'activation.lock').open('a') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        try:
            run()
        except Exception as exc:
            update('failed', error=str(exc))
            raise
