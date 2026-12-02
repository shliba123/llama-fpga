"""Fit position-dependent timings from the archived Z19 timer and JTAG position samples."""
import json
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
Z19 = HERE.parents[2]
BOARD = Z19 / 'reports/20261125/qwen35_16k/physical/qualification/board'
WEIGHTS = Z19 / 'reports/20261105/qwen35_int4/nov24_astra/weights/shards_manifest.json'


def load(path):
    return json.loads(path.read_text())


def intervals(raw):
    times = np.array(raw['token_timestamps_seconds'])
    delta = np.diff(times)
    position = np.arange(len(delta)) + len(raw['input_ids'])
    return position, delta


def decoded(name):
    raw = load(BOARD / (name + '.json'))
    assert raw['image_identity'] == 0x51333563
    return intervals(raw)


def fit(x, y):
    (intercept, slope), *_ = np.linalg.lstsq(x, y, rcond=None)
    residual = y - x @ [intercept, slope]
    return dict(intercept_sec=intercept, seconds_per_additional_position=slope,
                rmse_sec=float(np.sqrt(np.mean(residual**2))), samples=len(y))


def decode_fit(records):
    p = np.concatenate([r[0] for r in records])
    delta = np.concatenate([r[1] for r in records])
    result = fit(np.column_stack([np.ones(len(p)), p]), delta)
    return dict(**result, first_position=int(p.min()), last_position=int(p.max()),
                decode_tokens_per_second=len(p) / delta.sum())


def prefill_fit(board=BOARD):
    samples = []
    for line in (board / 'prefill_progress.log').read_text().splitlines():
        if line.startswith('PREFILL_SAMPLE '):
            time_ms, active, position, _, _, error = map(int, line.split()[1:])
            assert active and not error
            samples.append((time_ms * .001, position))
    ts, p = np.array(samples).T
    dp = np.diff(p)
    assert np.all(dp > 0)
    # A sample can be partway through a layer. Fit elapsed intervals as sums
    # of position-dependent step times instead of amplifying that timing error.
    x = np.column_stack([dp, dp * (p[1:] + p[:-1] + 1) / 2])
    info = fit(x, np.diff(ts))
    final = load(board / 'prefill_16384.json')
    return dict(**info, first_position=int(p[0]), last_position=int(p[-1]),
                terminal_sample_input_per_sec=dp[-1] / (ts[-1] - ts[-2]),
                full_prefill_sec=final['first_token_seconds'],
                full_prefill_input_per_sec=len(final['input_ids']) / final['first_token_seconds'])


def matrix_bytes():
    totals = dict(mlp=0, linear_projections=0, full_projections=0, vocabulary_head=0)
    manifest = load(WEIGHTS)
    for core in manifest['cores']:
        for t in core['tensors']:
            if t['dtype'] != 'int4_group128_block80_dualrow':
                continue
            name = t['name']
            if name == 'embed_tokens.weight':
                group = 'vocabulary_head'
            elif '.mlp.' in name:
                group = 'mlp'
            elif '.linear_attn.' in name:
                group = 'linear_projections'
            elif '.self_attn.' in name:
                group = 'full_projections'
            else:
                raise ValueError(name)
            totals[group] += t['bytes']
    return totals


if __name__ == '__main__':
    math = [decoded('think_' + name + '_16k') for name in ('power', 'area', 'stock')]
    short = [decoded('blue_' + name) for name in ('before', 'after', 'final')]
    all_decodes = short + math + [decoded('real_prompt_1025')]
    pref = prefill_fit()
    weights = matrix_bytes()
    kv_per_position = 6 * 2 * 2 * 256 * 4
    result = dict(image='0x51333563', decode_fit=decode_fit(all_decodes),
                  short=decode_fit(short), reasoning_pooled=decode_fit(math),
                  individual_reasoning_fits=[decode_fit([r]) for r in math], prefill_fit=pref,
                  dense_weight_bytes_per_decode=weights, kv_bytes_per_position=kv_per_position,
                  terminal_kv_read_bytes=16384*kv_per_position,
                  marginal_kv_GBps=kv_per_position/pref['seconds_per_additional_position']/1e9,
                  ddr_peak_GBps=9.6, weight_only_token_per_sec_ceiling=9.6e9/sum(weights.values()))
    (HERE / 'board_fit.json').write_text(json.dumps(result, indent=2)+'\n')
    print(json.dumps({k: result[k] for k in ('decode_fit','prefill_fit','dense_weight_bytes_per_decode')}, indent=2))
