import json
import sys
from pathlib import Path

q = Path(sys.argv[1]).resolve()
astra = q.parent.parent / 'nov24_astra_001'
sys.path.insert(0, str(astra))
from compare import rate, thinking_result, trace
from transformers import AutoTokenizer

def read(path):
    return json.loads(path.read_text())

def persist(path, value):
    temporary = path.with_suffix('.tmp')
    temporary.write_text(json.dumps(value, ensure_ascii=False, indent=2) + '\n')
    temporary.replace(path)

tokenizer = AutoTokenizer.from_pretrained(astra / 'snapshot/model', local_files_only=True)
questions = read(astra / 'thinking.json')
board = q / 'board'
control = read(astra / 'board_edited/blue32.json')
summary = {'thinking': {}, 'controls': {}, 'boundaries': {}}
observed = []
base = {}
for case in questions:
    name = case['id']
    stem = name + '_16k.json'
    raw_base = q / 'cpu_base' / stem
    if raw_base.exists():
        stock = read(raw_base)
        base[name] = thinking_result(stock, tokenizer, case['answer'])
        base[name]['prefix_matches_previous'] = stock['prefix_matches_1k']
    if not (board / stem).exists():
        continue
    hw = read(board / stem)
    sw = read(q / 'cpu' / stem)
    old = read(astra / 'board_edited' / (name + '.json'))
    old_ids = old['generated_ids']
    score = thinking_result(hw, tokenizer, case['answer'])
    score.update(trace=trace(hw, sw), old_output_tokens=len(old_ids),
                 old_prefix_exact=old_ids == hw['generated_ids'][:len(old_ids)],
                 first_token_seconds=hw['first_token_seconds'],
                 decode=rate([hw]))
    summary['thinking'][name] = score
    observed.append(hw)

if observed:
    summary['total_reasoning_tokens'] = sum(len(i['generated_ids']) for i in observed)
    summary['reasoning_decode'] = rate(observed)
for name in ['blue_before', 'blue_after', 'blue_final']:
    if (board / (name + '.json')).exists():
        hw = read(board / (name + '.json'))
        summary['controls'][name] = dict(trace=trace(hw, control), answer=hw['text'].strip(),
                                         eos=hw['eos'], decode=rate([hw]))
for n, name in ((1025, 'real_prompt_1025'), (16384, 'prefill_16384')):
    if (board / (name + '.json')).exists():
        hw = read(board / (name + '.json'))
        ref = read(q / 'cpu' / f'software_{n}.json')
        detail = {'input_count': len(hw['input_ids']), 'generated_ids': hw['generated_ids'],
                  'trace': trace(hw, ref), 'first_token_seconds': hw['first_token_seconds'],
                  'board_seconds': hw['board_seconds'],
                  'average_prefill_tokens_per_second': len(hw['input_ids'])/hw['first_token_seconds']}
        if len(hw['generated_ids']) > 1:
            detail['decode'] = rate([hw])
        summary['boundaries'][name] = detail
if (board / 'overflow.json').exists():
    summary['boundaries']['overflow'] = read(board / 'overflow.json')
if (board / 'terminal_kv/comparison.json').exists():
    raw = read(board / 'terminal_kv/comparison.json')
    rows = raw['vectors']
    summary['cache_readback'] = dict(firmware_final_position=raw['firmware_final_position'],
        vector_count=len(rows), dimensions=256, positions=sorted({r['position'] for r in rows}),
        min_cosine=min(r['cosine'] for r in rows), max_relative_l2=max(r['relative_l2'] for r in rows),
        max_abs=max(r['max_abs'] for r in rows))
persist(q / 'board_summary.json', summary)
persist(q / 'cpu_base/math_summary.json', base)
print('board', {n:(r['output_tokens'], r['last_boxed_number'], r['trace']['exact'])
                for n,r in summary['thinking'].items()}, 'boundaries', list(summary['boundaries']))
print('base', {n:(r['output_tokens'],r['eos'],r['last_boxed_number']) for n,r in base.items()})
