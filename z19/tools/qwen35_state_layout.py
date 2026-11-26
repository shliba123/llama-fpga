"""Persistent state arenas for two-core text-only Qwen3.5-0.8B.

Offsets are relative to each core's state arena. RTL compatibility describes
the reserved arena size. Shorter prompts can run within a matching arena.
"""
import argparse
import json


def state_layout(tokens=1024, cache_dtype='float32'):
    if not 1 <= tokens <= 16384:
        raise ValueError('Context budget must be between 1 and 16384 positions')
    if cache_dtype not in ('float32', 'float16'):
        raise ValueError('Cache dtype must be float32 or float16')
    cache_width = 4 if cache_dtype == 'float32' else 2
    reserved_tokens = 1 << max(10, (tokens - 1).bit_length())
    rtl_compatible = cache_dtype == 'float32' and reserved_tokens in (1024, 16384)
    def align(n, boundary=4096):
        return (n + boundary - 1) // boundary * boundary
    cores = []
    for core in range(2):
        offset, layers = 0, []
        for layer in range(24):
            kind = 'full_attention' if layer % 4 == 3 else 'linear_attention'
            regions = []
            specs = [('recurrent', [8, 128, 128], 4), ('convolution', [3, 8, 128, 4], 4)] if kind == 'linear_attention' else [
                ('key_cache', [1, tokens, 256], cache_width), ('value_cache', [1, tokens, 256], cache_width)]
            for name, shape, width in specs:
                # Reserve the entire power-of-two KV arena checked by the RTL.
                alignment = 65536 if name == 'recurrent' else 4096
                offset = align(offset, alignment)
                count = 1
                for dimension in shape:
                    count *= dimension
                size = count * width
                allocation = align(reserved_tokens*256*width if name.endswith('_cache') else size)
                regions.append(dict(name=name, offset=offset, bytes=size,
                    allocation_bytes=allocation, alignment=alignment, shape=shape,
                    dtype='float32' if width == 4 else 'float16'))
                offset += allocation
            layers.append(dict(layer=layer, kind=kind,
                native_heads=list(range(core*8, (core+1)*8)) if kind=='linear_attention' else [core],
                query_heads=None if kind=='linear_attention' else list(range(core*4, (core+1)*4)),
                regions=regions))
        cores.append(dict(core=core, arena_bytes=offset, layers=layers))
    return dict(model='qwen3.5-0.8b', abi_version=3,
        status='rtl_integrated' if rtl_compatible else 'proposed_not_integrated',
        max_tokens=tokens, address_semantics='core_local_state_arena_relative',
        recurrent_order='head,key_dim,value_dim',
        convolution_order='Q_then_K_then_V,local_head,channel,oldest_to_newest',
        initialization='clear all recurrent and convolution state at new sequence; KV valid length starts at zero',
        full_attention_cache_precision=cache_dtype,
        reserved_cache_tokens=reserved_tokens,
        current_rtl_compatible=rtl_compatible,
        precision_note='FP32 correctness baseline; optional FP16 requires separate numerical validation',
        cores=cores)


if __name__ == '__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--tokens',type=int,default=1024)
    parser.add_argument('--cache-dtype',choices=['float32','float16'],default='float32')
    args=parser.parse_args()
    print(json.dumps(state_layout(args.tokens,args.cache_dtype),indent=2))
