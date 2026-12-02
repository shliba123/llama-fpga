"""Run the short control and read the resident board identity after restoring the frozen image."""
import argparse
import fcntl
import json
import os
from pathlib import Path
import subprocess
import sys
import time


def confirm(build):
    work = build / 'physical_ab'
    sys.path.insert(0, str(build/'comparison_resume'))
    from board_ab import DRIVER, GENERATOR, OLD, QUAL, ROOT, board_id, read, save, verified
    from inference_network import Connection
    with (work/'physical.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        assert read(work/'workflow.json')['stage'] == 'complete'
        assert board_id() == 0x51333563
        expected = read(QUAL/'board/blue_final.json')
        inputs = work/'original/blue_final.input'
        assert json.loads(inputs.read_text()) == expected['input_ids']
        dest = work/'restored_blue.json'
        command = [sys.executable, GENERATOR, '--host', '127.0.0.1',
                   '--model', ROOT/'nov24_astra_001/snapshot/model', '--plan-binary', OLD/'plan.bin',
                   '--input-ids', inputs, '--max-new-tokens', '8', '--output', dest, '--timeout', '120']
        with (work/'restored_blue.log').open('w') as log:
            subprocess.run(command, cwd=work, env=dict(os.environ, PYTHONPATH=str(DRIVER), HF_HUB_OFFLINE='1'),
                           stdout=log, stderr=subprocess.STDOUT, check=True)
        short = read(dest)
        client = Connection('127.0.0.1')
        try:
            identity, capacity = client.request(0)
            cap, hz = client.request(11)
            flags, count = client.request(10)
            compute = client.read(0x500000000)
            assert (identity, capacity, cap, flags, count) == (0x51333563, 16384, 0x51335201, 2, 4)
            assert compute & 5 == 0 and hz > 0
            ids = [client.request(10, 1, i)[0] for i in range(count)]
            assert ids == short['generated_ids'] == expected['generated_ids']
            assert short['logits'] == expected['logits']
        finally:
            client.close()
        products = read(OLD/'build_complete.json')
        for kind, name in [('platform','qwen35_native64_16k.bit'), ('runner','network_loader.elf')]:
            verified(OLD/kind/name, products[name])
        save(work/'restore_confirmation.json', dict(
            checked_at=time.strftime('%Y-%m-%dT%H:%M:%S%z'), identity=hex(identity),
            capacity=capacity, capability=hex(cap), timer_hz=hz, flags=flags,
            compute_status=hex(compute), control_tokens=ids, exact_logits=True,
            products=products, server_pid=read(work/'server.json')['pid']))


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('kv_build', type=Path)
    confirm(p.parse_args().kv_build.resolve())
