"""Check how much of the verified MIT W4 traffic can be removed without requantization."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path

import numpy as np

from analyze_board import HERE, WEIGHTS, load


def audit(directory):
    manifest = load(WEIGHTS)
    assert manifest['group'] == 128 and manifest['block_bytes'] == 80
    counts = Counter()
    for core in manifest['cores']:
        data = np.memmap(directory / core['file'], dtype=np.uint8, mode='r')
        assert len(data) == core['bytes'] and hashlib.sha256(data).hexdigest() == core['sha256']
        for tensor in core['tensors']:
            if tensor['dtype'] != 'int4_group128_block80_dualrow':
                continue
            rows, width = tensor['shape']
            groups = width // 128
            size = tensor['bytes']
            assert width % 128 == 0 and size == rows * groups * 80
            start = tensor['offset']
            matrix = data[start:start + size].reshape(-1, 80)
            for i in range(0, len(matrix), 32768):
                blocks = matrix[i:i + 32768]
                compact = np.concatenate((blocks[:, :4], blocks[:, 16:]), axis=1)
                restored = np.zeros_like(blocks)
                restored[:, :4], restored[:, 16:] = compact[:, :4], compact[:, 4:]
                if not np.array_equal(restored, blocks):
                    raise ValueError(f"Nonzero reserved byte in core {core['core']} {tensor['name']}")
            counts['dense_tensors'] += 1
            counts['groups'] += len(matrix)
            counts['current_dense_bytes'] += size
            counts['compact_dense_bytes'] += rows * groups * 68
            counts['compact_dense_bytes_aligned_each_row_to_16'] += rows * ((groups * 68 + 15) // 16 * 16)
    raw = load(HERE / 'profile_original_astra.json')['records'][1]['total']
    total = raw['read_bytes'] + raw['write_bytes']
    overhead = total - counts['current_dense_bytes']
    assert counts['current_dense_bytes'] == sum(load(HERE / 'board_fit.json')['dense_weight_bytes_per_decode'].values())
    return dict(revision=manifest['revision'], verified_shards=[c['sha256'] for c in manifest['cores']],
                all_dense_bytes_restored_exactly=True, **counts, current_total_axi_bytes=total,
                zero_padding_bytes_per_decode=counts['groups'] * 12,
                compact_total_bytes_if_other_transfers_unchanged=overhead + counts['compact_dense_bytes'],
                row_aligned_total_bytes_if_other_transfers_unchanged=overhead + counts['compact_dense_bytes_aligned_each_row_to_16'],
                ideal_compact_short_tokens_per_sec=9.6e9 / (overhead + counts['compact_dense_bytes']),
                ideal_row_aligned_short_tokens_per_sec=9.6e9 / (overhead + counts['compact_dense_bytes_aligned_each_row_to_16']))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('weights', type=Path)
    result = audit(parser.parse_args().weights)
    (HERE / 'weight_padding.json').write_text(json.dumps(result, indent=2) + '\n')
    print(json.dumps(result, indent=2))
