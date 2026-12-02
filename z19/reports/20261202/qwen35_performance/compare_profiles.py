"""Cross-check the full-platform A/B profiles, read/write volume and edited token IDs."""
import json
from pathlib import Path

HERE = Path(__file__).resolve().parent


def load(name):
    return json.loads((HERE / (name + '.json')).read_text())


def compare(before, after):
    rows = []
    for key in ('position', 'first_beat_delay_cycles', 'max_aggregate_beats_per_cycle',
                'clock_hz', 'weights', 'input_ids'):
        assert before[key] == after[key], key
    assert len(before['records']) == len(after['records'])
    for a, b in zip(before['records'], after['records']):
        assert (a['token'], a['logit_bits']) == (b['token'], b['logit_bits'])
        assert a['total']['read_bytes'] == b['total']['read_bytes']
        assert a['total']['write_bytes'] == b['total']['write_bytes']
        for name in a['stages']:
            for key in ('read_bytes', 'write_bytes'):
                assert a['stages'][name][key] == b['stages'][name][key]
        first, second = a['total']['cycles'], b['total']['cycles']
        rows.append(dict(cycles_before=first, cycles_after=second,
                         speedup=first/second, saved_ms=(first-second)/200_000,
                         read_bytes=a['total']['read_bytes'], write_bytes=a['total']['write_bytes']))
    return rows


if __name__ == '__main__':
    math = load('board_fit')
    full = load('profile_original_astra')
    software = load('software_short')
    for name in ('original', 'candidate', 'state'):
        real = load(f'profile_{name}_astra')
        assert real['weights'] == software['revision'] and real['input_ids'] == software['input_ids']
        assert [row['token'] for row in real['records']] == software['generated_ids']
    labels = ('astra', '63', '1023', '16383')
    compare_kv = {label: compare(load('profile_original_' + label), load('profile_candidate_' + label))
                  for label in labels}
    compare_state = {label: compare(load('profile_candidate_' + label), load('profile_state_' + label))
                     for label in labels}
    # The same fixed matrix and state schedule is used at all warm decode positions.
    p1 = full['records'][1]['total']
    kv = math['kv_bytes_per_position']
    for label in labels[1:]:
        position = int(label)
        record = load('profile_original_' + label)['records'][0]['total']
        assert record['read_bytes'] == p1['read_bytes'] + (position - 1) * kv
        assert record['write_bytes'] == p1['write_bytes']
    payload = p1['read_bytes'] + p1['write_bytes']
    result = dict(kv_only=compare_kv, state_queue_over_kv=compare_state,
                  optimistic_state_latency=compare(load('profile_candidate_63'), load('profile_candidate_state0')),
                  warm_position1_total_axi_bytes=payload, warm_position1_ideal_ddr_token_s=9.6e9/payload,
                  required_GBps_for_30_single_stream_tokens=30*payload/1e9,
                  max_bytes_per_token_at_30=9.6e9/30,
                  minimum_payload_reduction_for_30=1-(9.6e9/30)/payload)
    (HERE/'comparison.json').write_text(json.dumps(result, indent=2)+'\n')
    print('All profiles and software token checks passed')
