"""Compare timed Z19 runs with the archived board and the independent W4 software."""
import argparse
import json
import math
from pathlib import Path
import struct

from analyze_board import decode_fit, intervals, prefill_fit

HERE = Path(__file__).resolve().parent
REPORTS = HERE.parents[1]
QUAL = REPORTS / '20261125/qwen35_16k/physical/qualification'
BLUE_CPU = REPORTS / '20261105/qwen35_int4/nov24_astra/cpu_edited_w4/blue32.json'
BLUE = ('blue_before', 'blue_after', 'blue_final')
REASONING = ('think_power_16k', 'think_stock_16k', 'think_area_16k')
PROMPT = 'real_prompt_1025'
FULL = 'prefill_16384'
CASES = {
    'archived': (*BLUE, PROMPT, *REASONING, FULL),
    'original': (*BLUE, PROMPT),
    'candidate': (*BLUE, PROMPT, *REASONING),
    'state': (*BLUE, PROMPT, *REASONING, FULL),
}
IMAGES = {'archived': 0x51333563, 'original': 0x51333563, 'candidate': 0x51333564, 'state': 0x51333565}


def read(path):
    return json.loads(path.read_text())


def pool(runs):
    elapsed = math.fsum(r['elapsed_decode_seconds'] for r in runs)
    count = sum(r['decode_intervals'] for r in runs)
    return dict(intervals=count, seconds=elapsed, tokens_per_second=count / elapsed if count else None)


def score(name, record, image):
    baseline = read(QUAL / 'board' / (name + '.json'))
    if name in BLUE:
        software = read(BLUE_CPU)
    elif name in REASONING:
        software = read(QUAL / 'cpu' / (name + '.json'))
    else:
        software = read(QUAL / 'cpu' / ('software_1025.json' if name == PROMPT else 'software_16384.json'))
    assert record['image_identity'] == image and record['context_positions'] == 16384
    assert record['normal_path'] and not record['layer_readback_over_network']
    assert record['input_ids'] == baseline['input_ids'] == software['input_ids']
    assert record['generated_ids'] == baseline['generated_ids'] == software['generated_ids']
    assert record['eos'] == baseline['eos']
    t = record['token_timestamps_seconds']
    logits = record['logits']
    assert len(t) == len(logits) == len(baseline['logits']) == len(record['generated_ids'])
    assert t[0] == record['first_token_seconds'] and all(y > x for x, y in zip(t, t[1:]))
    mismatched = sum(struct.pack('<f', a) != struct.pack('<f', b) for a, b in zip(logits, baseline['logits']))
    return dict(inputs=len(record['input_ids']), outputs=len(t), software_match=True,
                selected_logit_bit_mismatches_vs_archived=mismatched, first_token_seconds=t[0],
                elapsed_decode_seconds=t[-1] - t[0], decode_intervals=len(t)-1,
                decode_tokens_per_second=(len(t)-1)/(t[-1]-t[0]) if len(t)>1 else None)


def summary(partial):
    result = {}
    for variant, names in CASES.items():
        root = QUAL / 'board' if variant == 'archived' else HERE / 'physical' / variant
        rows = {}
        timing = {}
        for name in names:
            path = root / (name + '.json')
            if partial and not path.is_file():
                continue
            record = read(path)
            rows[name] = score(name, record, IMAGES[variant])
            if len(record['generated_ids']) > 1:
                timing[name] = intervals(record)
        overflow = root / 'overflow.json'
        if not partial or overflow.exists():
            assert read(overflow) == {'input_positions': 16385, 'firmware_status': 1}
        if not rows:
            continue
        item = dict(image=hex(IMAGES[variant]), cases=rows, overflow_verified=overflow.exists(),
                    complete=len(rows) == len(names) and overflow.exists())
        for group, members in [('short', BLUE), ('reasoning', REASONING)]:
            if all(name in rows for name in members):
                item[group] = pool([rows[name] for name in members])
        if all(name in timing for name in REASONING):
            item['reasoning_position_fit'] = decode_fit([timing[name] for name in REASONING])
        if FULL in rows and (root / 'prefill_progress.log').exists():
            item['prefill_position_fit'] = prefill_fit(root)
        result[variant] = item
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--partial', action='store_true', help='score cases with completed records')
    args = parser.parse_args()
    result = summary(args.partial)
    (HERE / 'board_comparison.json').write_text(json.dumps(result, indent=2) + '\n')
    for name, entry in result.items():
        print(name, len(entry['cases']), entry.get('short'), entry.get('reasoning'))
