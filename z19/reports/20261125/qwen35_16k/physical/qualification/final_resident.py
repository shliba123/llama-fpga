import datetime
import json
import sys
from pathlib import Path

q = Path(sys.argv[1]).resolve()
def read(path):
    return json.loads(path.read_text())
if read(q / 'stage.json')['stage'] != 'complete':
    raise SystemExit('Board acceptance is still running')
sys.path.insert(0, '/opt/ssd/llama-fpga-z19-qwen35-int4-20261105/runner_source_005')
from inference_network import Connection
conn = Connection('127.0.0.1')
try:
    identity, positions = conn.request(0)
    capability, frequency = conn.request(11)
    flags, count = conn.request(10)
    compute = conn.read(0x500000000)
    assert (identity, positions, capability, flags, count) == (0x51333563, 16384, 0x51335201, 2, 4)
    assert compute & 5 == 0
    tokens = [conn.request(10, 1, i)[0] for i in range(count)]
finally:
    conn.close()
control = read(q / 'board/blue_final.json')
assert tokens == control['generated_ids'] == [19, 248046, 198, 248044]
products = read(q.parent/'build_complete.json')
initial = read(q/'initial_resident.json')
assert (products['qwen35_native64_16k.bit'], products['network_loader.elf']) == (initial['bit_sha256'], initial['elf_sha256'])
out = dict(checked_at=datetime.datetime.now().astimezone().isoformat(), revision='d1671a178705bcab7644806d23c535517f35723b',
           endpoint='monkey/127.0.0.1:19019', server_launcher_pid=int((q/'server.pid').read_text()),
           identity=hex(identity), max_context_positions=positions, runner_capability=hex(capability),
           timer_ticks_per_second=frequency, runner_flags=flags, compute_status=hex(compute),
           last_prompt='blue32', generated_ids=tokens, answer=control['text'].strip(),
           bit_sha256=initial['bit_sha256'], elf_sha256=initial['elf_sha256'])
target=q/'final_resident.json'
tmp=target.with_suffix('.tmp')
tmp.write_text(json.dumps(out, indent=2)+'\n')
tmp.replace(target)
print(out)
