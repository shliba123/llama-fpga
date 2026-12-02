"""Compare the compact format to the previous native 16K image on identical inputs."""
import argparse
import json
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
PREVIOUS = HERE.parent / 'qwen35_performance'
sys.path.insert(0, str(PREVIOUS))
from score_board import BLUE, REASONING, PROMPT, FULL, pool, score


def read(path):
    return json.loads(path.read_text())


def rtl():
    files = [('profile_astra.json', 'astra'), *[(f'profile_{p}.json', str(p)) for p in (63,1023,16383)]]
    results = {}
    for filename, key in files:
        old = read(PREVIOUS / f'profile_state_{key}.json')
        new = read(HERE / filename)
        for field in ('position','first_beat_delay_cycles','linear_state_first_beat_delay','weights','input_ids'):
            assert old[field] == new[field]
        assert len(old['records']) == len(new['records'])
        for i,(a,b) in enumerate(zip(old['records'],new['records'])):
            assert (a['token'],a['logit_bits']) == (b['token'],b['logit_bits'])
            x,y = a['total'],b['total']
            assert x['read_bytes']-y['read_bytes'] == 70096896 and x['write_bytes']==y['write_bytes']
            results[f'{key}_{i}'] = dict(old=x,compact=y,cycle_reduction=1-y['cycles']/x['cycles'])
    return results


def physical():
    results = {}
    for name, image, directory, cases in (
        ('baseline_same_session',0x51333565,HERE/'physical/baseline',BLUE),
        ('previous',0x51333565,PREVIOUS/'physical/state',(*BLUE,PROMPT,*REASONING,FULL)),
        ('compact',0x51333566,HERE/'physical/compact',(*BLUE,PROMPT,*REASONING,FULL)),
    ):
        rows = {case: score(case,read(directory/(case+'.json')),image) for case in cases}
        assert all(r['selected_logit_bit_mismatches_vs_archived']==0 for r in rows.values())
        entry = dict(short=pool([rows[case] for case in BLUE]),cases=rows)
        if FULL in rows:
            entry['reasoning']=pool([rows[case] for case in REASONING])
            assert read(directory/'overflow.json')=={'input_positions':16385,'firmware_status':1}
        results[name] = entry
    return results


if __name__ == '__main__':
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--rtl-only',action='store_true')
    args=p.parse_args()
    report=dict(rtl=rtl())
    if not args.rtl_only:
        report['physical']=physical()
    print(json.dumps(report,indent=2))
