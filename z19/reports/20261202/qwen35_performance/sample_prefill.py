"""Use the archived one-sample-per-minute observer during the combined image's 16K prefill."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import time

XSCT = '/opt/ssd/Vivado/2024.1/xsct-trim/bin/xsct'


def watch(work, build, template):
    out = work / 'state'
    target = out / 'prefill_16384.json'
    while not (out / 'prefill_16384.log').exists():
        time.sleep(5)
    if target.exists():
        return
    text = template.read_text()
    identity = '[read32 0x500000004]!=0x51333563 || [read32 0xffcc100c]!=0x44c121c5'
    sample = 'puts "PREFILL_SAMPLE [clock milliseconds] [join $values { }]"'
    assert text.count(identity) == text.count(sample) == 1
    script = out / 'watch_prefill.tcl'
    check = identity.replace('0x51333563', '0x51333565')
    check += ' || [read32 0xffcc1010]!=0x013a5543 || [read32 0xffcc1014]!=0x40000000'
    script.write_text(text.replace(identity, check).replace(sample, 'if {[lindex $values 0]} {' + sample + '}'))
    log = out / 'prefill_progress.log'
    attempts = []
    for _ in range(4):
        if target.exists() or json.loads((work / 'workflow.json').read_text())['stage'] != 'state':
            break
        with log.open('a') as stream:
            proc = subprocess.Popen([XSCT, script, build / 'runner/server.tcl', out], cwd=out,
                                    stdout=stream, stderr=subprocess.STDOUT)
            while proc.poll() is None:
                if json.loads((work / 'workflow.json').read_text())['stage'] != 'state':
                    (out / 'observer.stop').touch()
                time.sleep(5)
        attempts.append(proc.returncode)
        if not proc.returncode:
            break
        time.sleep(15)
    samples = sum(line.startswith('PREFILL_SAMPLE ') for line in log.read_text().splitlines()) if log.exists() else 0
    meta = dict(attempt_return_codes=attempts, samples=samples, period_seconds=60,
                archived_template_sha256=hashlib.sha256(template.read_bytes()).hexdigest(),
                observer_sha256=hashlib.sha256(script.read_bytes()).hexdigest())
    (out / 'prefill_observer.json').write_text(json.dumps(meta, indent=2) + '\n')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('physical_session', type=Path)
    parser.add_argument('state_build', type=Path)
    parser.add_argument('archived_observer', type=Path)
    args = parser.parse_args()
    watch(args.physical_session.resolve(), args.state_build.resolve(), args.archived_observer.resolve())
