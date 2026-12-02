"""Generate boundary-sensitive FP32 fixtures for the cached-attention RTL bench."""
import argparse
import struct
from pathlib import Path

import numpy as np


def make(directory, length):
    directory.mkdir(parents=True, exist_ok=True)
    anchors = [0, min(1023, length - 3), min(1024, length - 2), length - 1]
    # At exactly 1,025 positions, keep both 1,023 and 1,024 as distinct sentinels.
    assert len(set(anchors)) == 4
    query = np.zeros((4, 256), np.float32)
    keys = np.zeros((length, 256), np.float32)
    values = np.zeros_like(keys)
    lane = np.arange(256)
    for head, index in enumerate(anchors):
        query[head, head] = 16
        keys[index, head] = 14 + head
        values[index] = ((lane * (2 * head + 1) + head * 7) % 31 - 15) / 16
    write_attention(directory, query, keys, values, np.zeros_like(query))


def make_dense(directory, length):
    directory.mkdir(parents=True, exist_ok=True)
    rng = np.random.RandomState(3526)
    def samples(shape):
        return rng.uniform(-0.75, 0.75, shape).astype(np.float32)
    write_attention(directory, samples((4, 256)), samples((length, 256)),
                    samples((length, 256)), samples((4, 256)))


def write_attention(directory, query, keys, values, gate):
    length = len(keys)
    scores = query.astype(np.float64) @ keys.T / 16
    exp = np.exp(scores - scores.max(axis=1, keepdims=True))
    probabilities = exp / exp.sum(axis=1, keepdims=True)
    raw = probabilities @ values
    def write(name, count, arrays):
        with (directory / name).open('wb') as out:
            out.write(struct.pack('<I', count))
            for array in arrays:
                out.write(np.asarray(array, dtype='<f4').tobytes())
    write('dot.bin', length, (query, keys, scores.T))
    write('value.bin', length, (probabilities.T, values, raw))
    write('gate.bin', 1024, (raw, gate, raw / (1 + np.exp(-gate.astype(np.float64)))))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory', type=Path)
    parser.add_argument('length', type=int, choices=(1024, 1025, 16384))
    args = parser.parse_args()
    make(args.directory, args.length)
