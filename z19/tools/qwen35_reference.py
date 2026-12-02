#!/usr/bin/env python3
"""Original Qwen3.5-0.8B text-only CPU baseline; no FPGA/INT4 substitution."""
import argparse
import hashlib
import json
from pathlib import Path
import platform
import time


def stream_sha256(stream):
    digest = hashlib.sha256()
    for block in iter(lambda: stream.read(8 << 20), b''):
        digest.update(block)
    return digest.hexdigest()


def sha256(path):
    with path.open('rb') as stream:
        return stream_sha256(stream)


REVISION = '2fc06364715b967f1860aea9cf38778875588b17'
ARITHMETIC = 'What is 2 + 2? Answer with only the number.'


def blue_prompt(count):
    return ' '.join(['blue'] * count) + '\n' + ARITHMETIC


PROMPTS = (('arithmetic', ARITHMETIC), ('blue8', blue_prompt(8)),
           ('blue32', blue_prompt(32)), ('chinese', '请用中文简短介绍你自己。'))


def verify_snapshot(snapshot, *, revision=None, check_size=False):
    pin = json.loads((snapshot / 'model_files.json').read_text())
    if pin['model'] != 'Qwen/Qwen3.5-0.8B' or (revision is not None and pin['revision'] != revision):
        raise ValueError('Unexpected Qwen3.5 model or revision')
    for name, meta in pin['files'].items():
        path = snapshot / 'model' / name
        if (check_size and path.stat().st_size != meta['bytes']) or sha256(path) != meta['sha256']:
            raise ValueError(f'Snapshot mismatch: {name}')
    return pin


def text_config(root):
    config = root['text_config']
    required = dict(hidden_size=1024, intermediate_size=3584, num_hidden_layers=24,
                    num_attention_heads=8, num_key_value_heads=2, head_dim=256,
                    vocab_size=248320, linear_num_key_heads=16, linear_num_value_heads=16,
                    linear_key_head_dim=128, linear_value_head_dim=128, linear_conv_kernel_dim=4)
    for key, expected in required.items():
        if config.get(key) != expected:
            raise ValueError(f'Unexpected geometry: {key}={config.get(key)}')
    if config['layer_types'] != (['linear_attention'] * 3 + ['full_attention']) * 6:
        raise ValueError('Unexpected layer schedule')
    return config


def load_text_model(directory, dtype):
    from transformers import AutoTokenizer, Qwen3_5ForConditionalGeneration
    model = Qwen3_5ForConditionalGeneration.from_pretrained(
        directory, local_files_only=True, dtype=dtype, attn_implementation='eager').eval()
    return model, AutoTokenizer.from_pretrained(directory, local_files_only=True)


def prompt_ids(tokenizer, prompt, *, thinking=False):
    import torch
    batch = tokenizer.apply_chat_template([dict(role='user', content=prompt)],
        add_generation_prompt=True, enable_thinking=thinking, return_tensors='pt')
    return batch if isinstance(batch, torch.Tensor) else batch['input_ids']


def greedy_decode(model, ids, limit, eos, *, record_top8=False):
    import torch
    generated, steps, cache, feed = [], [], None, ids
    with torch.inference_mode():
        for _ in range(limit):
            if record_top8:
                begin = time.perf_counter()
            out = model(input_ids=feed, past_key_values=cache, use_cache=True, logits_to_keep=1)
            cache = out.past_key_values
            logits = out.logits[0, -1].float()
            if not torch.isfinite(logits).all():
                raise ValueError(f'Nonfinite logits at step {len(generated)}')
            token = int(logits.argmax())
            generated.append(token)
            if record_top8:
                values, indices = logits.topk(8)
                steps.append(dict(token=token, top8_ids=indices.tolist(),
                                  top8_logits=values.tolist(), seconds=time.perf_counter()-begin))
            if token in eos:
                break
            feed = torch.tensor([[token]])
    return generated, steps


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--snapshot', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--dtype', choices=['float32', 'bfloat16', 'float16'], default='bfloat16')
    parser.add_argument('--thinking', action='store_true')
    parser.add_argument('--max-new-tokens', type=int, default=64)
    args = parser.parse_args()
    if args.max_new_tokens < 1:
        parser.error('--max-new-tokens must be positive')
    if args.output.exists():
        raise ValueError('Use a new output directory to preserve evidence')
    import torch
    import transformers
    from transformers.models.qwen3_5 import modeling_qwen3_5

    torch.set_num_threads(8)
    torch.set_num_interop_threads(1)
    pin = verify_snapshot(args.snapshot, check_size=True)
    directory = args.snapshot / 'model'
    config = text_config(json.loads((directory / 'config.json').read_text()))
    model, tokenizer = load_text_model(directory, getattr(torch, args.dtype))
    args.output.mkdir(parents=True)
    result = dict(model=pin['model'], revision=pin['revision'], dtype=args.dtype,
                  weight_manifest_sha256=sha256(args.snapshot / 'model_files.json'),
                  torch=torch.__version__, transformers=transformers.__version__,
                  implementation_sha256=sha256(Path(modeling_qwen3_5.__file__)),
                  python=platform.python_version(), threads=8, device='cpu',
                  thinking=args.thinking, sampling=False, hardware_validated=False,
                  config=config, cases=[], completed=False)
    eos = model.generation_config.eos_token_id
    eos = set(eos if isinstance(eos, list) else [eos])
    for name, prompt in PROMPTS:
        ids = prompt_ids(tokenizer, prompt, thinking=args.thinking)
        started = time.perf_counter()
        generated, steps = greedy_decode(model, ids, args.max_new_tokens, eos, record_top8=True)
        elapsed = time.perf_counter()-started
        if name == 'arithmetic':
            with torch.inference_mode():
                independent = model.generate(input_ids=ids, max_new_tokens=args.max_new_tokens,
                    do_sample=False, use_cache=True, pad_token_id=tokenizer.pad_token_id)
                if independent[0, ids.shape[1]:].tolist() != generated:
                    raise ValueError('Manual decode differs from generate()')
        entry = dict(name=name, prompt=prompt, input_ids=ids[0].tolist(),
                     generated_ids=generated, text=tokenizer.decode(generated, skip_special_tokens=True),
                     eos=generated[-1] in eos, steps=steps, seconds=elapsed)
        result['cases'].append(entry)
        (args.output / 'reference.json').write_text(json.dumps(result, ensure_ascii=False, indent=2)+'\n')
        print(name, json.dumps(entry['text'], ensure_ascii=False), 'eos=', entry['eos'], flush=True)
    result['completed'] = True
    (args.output / 'reference.json').write_text(json.dumps(result, ensure_ascii=False, indent=2)+'\n')
    print('QWEN35_REFERENCE_COMPLETE', args.dtype, flush=True)


if __name__ == '__main__':
    main()
