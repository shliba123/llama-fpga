"""Run the MIT 0.8B boundary and reasoning checks on an already loaded 16K image."""
import argparse
import json
import os
from pathlib import Path
import signal
import socket
import struct
import subprocess
import sys

ROOT = Path('/home/monkey/qwen35_z19_nov20')
ASTRA = ROOT/'nov24_astra_001'
RUNNERS = Path('/opt/ssd/llama-fpga-z19-qwen35-int4-20261105/runner_source_005')


def read(p):
    return json.loads(p.read_text())


def full_prompt(record, capacity):
    prompt = record['input_ids']
    continuation = record['generated_ids']
    if not continuation or record['eos'] or len(prompt) >= capacity:
        raise ValueError('The boundary test needs an unfinished historical sequence')
    repeats, tail = divmod(capacity - len(prompt), len(continuation))
    return prompt + continuation * repeats + continuation[:tail]


def reject_overflow():
    from inference_network import WIRE
    count = 16385
    payload = struct.pack('<III', count, 1, 1) + bytes((count * 3 + 3) & ~3)
    with socket.create_connection(('127.0.0.1', 19019), timeout=30) as sock:
        with sock.makefile('rb') as stream:
            sock.sendall(WIRE.pack(0x5a194e51, 9, 1, len(payload), 0) + payload)
            reply = WIRE.unpack(stream.read(WIRE.size))
    if reply != (0x5a194e52, 1, 1, 0, 0):
        raise ValueError(f'Unexpected response to 16,385 positions: {reply!r}')
    return dict(input_positions=count, firmware_status=reply[1])


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('build',type=Path)
    parser.add_argument('output',type=Path)
    parser.add_argument('--references',type=Path)
    args=parser.parse_args()
    build=args.build.resolve()
    output=args.output.resolve()
    sys.path.insert(0,str(RUNNERS))
    from inference_network import Connection
    client=Connection('127.0.0.1')
    try:
        if client.request(0)!=(0x51333563,16384) or client.request(10)[0]&5:
            raise RuntimeError('Expected the idle native 16K inference service')
    finally:
        client.close()
    output.mkdir(parents=True,exist_ok=False)
    model_path=ASTRA/'snapshot/model'
    env=dict(os.environ,PYTHONPATH=str(RUNNERS),HF_HUB_OFFLINE='1')

    def submit(label,ids,limit,expected=None):
        src=output/(label+'_input.json')
        src.write_text(json.dumps(ids))
        result=output/(label+'.json')
        cmd=[sys.executable,str(build/'generate.py'),'--host','127.0.0.1',
             '--model',str(model_path),'--plan-binary',str(build/'plan.bin'),
             '--input-ids',str(src),'--max-new-tokens',str(limit),'--output',str(result),'--verbose']
        if expected is not None:
            cmd.extend(['--expected-ids',json.dumps(expected)])
        with (output/(label+'.log')).open('w') as stream:
            subprocess.run(cmd,env=env,stdout=stream,stderr=subprocess.STDOUT,check=True)
        data=read(result)
        assert data['image_identity']==0x51333563 and data['context_positions']==16384
        print(label, 'prompt', len(ids), 'generated', len(data['generated_ids']),
              'eos', data['eos'], 'board_seconds', data['board_seconds'], flush=True)
        return data

    blue=read(ASTRA/'board_edited/blue32.json')
    submit('blue_before',blue['input_ids'],8,blue['generated_ids'])
    (output/'overflow.json').write_text(json.dumps(reject_overflow())+'\n')
    ref=read(ASTRA/'board_edited/think_power.json')
    long_input=ref['input_ids']+ref['generated_ids']
    assert len(long_input)==1025

    references=args.references or (Path(__file__).resolve().parent/'cpu')
    ref_long=read(references/'software_1025.json')
    terminal=read(references/'software_16384.json')
    assert ref_long['input_ids']==long_input and terminal['input_ids']==full_prompt(ref,16384)
    submit('real_prompt_1025',long_input,8,ref_long['generated_ids'])

    extended=submit('think_power_16k',ref['input_ids'],16384-len(ref['input_ids'])+1)
    assert extended['generated_ids'][:len(ref['generated_ids'])]==ref['generated_ids']
    assert len(extended['generated_ids'])>len(ref['generated_ids'])
    def record_trace(name, actual):
        software=read(references/f'{name}.json')
        assert actual['input_ids']==software['input_ids']
        a,b=actual['generated_ids'],software['generated_ids']
        equal=next((i for i,(x,y) in enumerate(zip(a,b)) if x!=y),min(len(a),len(b)))
        trace=dict(matching_prefix=equal,board_count=len(a),software_count=len(b),exact=a==b)
        (output/f'{name}_comparison.json').write_text(json.dumps(trace)+'\n')
    record_trace('think_power_16k',extended)
    observer_script=Path(__file__).resolve().with_name('watch_position.tcl')
    with (output/'prefill_progress.log').open('w') as log:
        observer=subprocess.Popen(['/opt/ssd/Vivado/2024.1/xsct-trim/bin/xsct',observer_script,
                                   build/'runner/server.tcl',output],cwd=output,stdout=log,
                                  stderr=subprocess.STDOUT,stdin=subprocess.DEVNULL,start_new_session=True)
        try:
            final_slot=submit('prefill_16384',terminal['input_ids'],1,terminal['generated_ids'])
        finally:
            (output/'observer.stop').touch()
            try:
                observer.wait(timeout=20)
            except subprocess.TimeoutExpired:
                os.killpg(observer.pid,signal.SIGTERM)
    assert len(final_slot['input_ids'])==16384 and len(final_slot['generated_ids'])==1
    from capture_context import capture
    capture(build, output/'terminal_kv')
    submit('blue_after',blue['input_ids'],8,blue['generated_ids'])
    print('QWEN_16K_BOARD_SEQUENCE_COMPLETE',len(extended['generated_ids']),extended['eos'])
    for name in ('think_stock','think_area'):
        old=read(ASTRA/f'board_edited/{name}.json')
        case=submit(name+'_16k',old['input_ids'],16384-len(old['input_ids'])+1)
        record_trace(name+'_16k',case)
    submit('blue_final',blue['input_ids'],8,blue['generated_ids'])


if __name__=='__main__':
    main()
