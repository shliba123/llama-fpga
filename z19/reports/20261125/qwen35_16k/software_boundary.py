"""Software references for the MIT W4 model on the same token sequences as the Z19."""
import argparse
import json
from pathlib import Path
import sys
import time

from board_acceptance import ASTRA, read, full_prompt


def save(path, value):
    temp = path.with_suffix('.tmp')
    temp.write_text(json.dumps(value, ensure_ascii=False) + '\n')
    temp.replace(path)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('output', type=Path)
    modes=parser.add_mutually_exclusive_group()
    modes.add_argument('--prefill-only', action='store_true')
    modes.add_argument('--other-thinking', action='store_true')
    modes.add_argument('--base-thinking', action='store_true')
    parser.add_argument('--threads', type=int, default=6)
    args = parser.parse_args()
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    import torch
    from transformers import AutoTokenizer, Qwen3_5ForConditionalGeneration
    sys.path.insert(0, str(ASTRA))
    from cpu import load_edited_gptq
    from experiment import ART, BASE_GPTQ, BASE_MODEL
    from run_software import evaluate, load_gptq
    torch.set_num_threads(args.threads)
    model_path = BASE_MODEL if args.base_thinking else ASTRA / 'snapshot/model'
    tokenizer = AutoTokenizer.from_pretrained(model_path, local_files_only=True)
    model = Qwen3_5ForConditionalGeneration.from_pretrained(
        model_path, local_files_only=True, dtype=torch.float32, attn_implementation='eager').eval()
    if args.base_thinking:
        import hashlib
        assert hashlib.sha256((ART/'gptq_g128_001/manifest.json').read_bytes()).hexdigest()==BASE_GPTQ
        load_gptq(model)
    else:
        load_edited_gptq(model)
    if args.other_thinking or args.base_thinking:
        cases=('think_power','think_stock','think_area') if args.base_thinking else ('think_stock','think_area')
        historical='board_base' if args.base_thinking else 'board_edited'
        for name in cases:
            old=read(ASTRA/f'{historical}/{name}.json')
            limit=16384-len(old['input_ids'])+1
            print('CPU_THINK_START', name, flush=True)
            started=time.monotonic()
            result=evaluate(model,tokenizer,old['input_ids'],{248044},limit)
            result.update(elapsed=time.monotonic()-started, prefix_matches_1k=
                          result['generated_ids'][:len(old['generated_ids'])]==old['generated_ids'])
            save(output/f'{name}_16k.json',result)
            print('CPU_THINK_COMPLETE', name, len(result['generated_ids']), result['eos'], flush=True)
        return
    prior = read(ASTRA / 'board_edited/think_power.json')
    real = prior['input_ids'] + prior['generated_ids']
    assert len(real) == 1025

    def greedy(logits):
        if not bool(torch.isfinite(logits).all()):
            raise ValueError('Nonfinite software logits')
        pair = logits.topk(2)
        return int(pair.indices[0]), float(pair.values[0] - pair.values[1])

    with torch.inference_mode():
        gold = evaluate(model, tokenizer, real, {248044}, 8)
        save(output/'software_1025.json', gold)
        print('CPU_1025', gold['generated_ids'], flush=True)
        # Include the 1K boundary in the same chunked pass used at the final position.
        ids = full_prompt(prior, 16384)
        assert ids[:1025] == real
        cache = None
        start = 0
        for boundary in (1025, len(ids)):
            while start < boundary:
                end = min(boundary, start + 128)
                step = model(input_ids=torch.tensor([ids[start:end]]), past_key_values=cache,
                             use_cache=True, logits_to_keep=1)
                cache = step.past_key_values
                start = end
            top, margin = greedy(step.logits[0, -1])
            if boundary == 1025 and top != gold['generated_ids'][0]:
                raise ValueError('Chunked software disagrees at position 1024')
            print('CPU_PREFILL', boundary, top, margin, flush=True)
        save(output/'software_16384.json', dict(input_ids=ids, generated_ids=[top],
             top2_logit_margins=[margin], chunk=128, capacity=16384))
        kv = output/'kv'
        kv.mkdir(exist_ok=True)
        for layer in (3,23):
            for kind, tensor in [('key',cache.layers[layer].keys),('value',cache.layers[layer].values)]:
                if tuple(tensor.shape) != (1,2,16384,256):
                    raise ValueError(f'Unexpected software {kind} shape {tuple(tensor.shape)}')
                for core in (0,1):
                    for position in (0,1024,16383):
                        vector=tensor[0,core,position].contiguous().numpy().astype('<f4')
                        vector.tofile(kv/f'l{layer}_c{core}_{kind}_p{position}.bin')
        del cache, step
        if args.prefill_only:
            return

        ids = prior['input_ids']
        feed = torch.tensor([ids])
        cache = None
        tokens, margins = [], []
        start_time = time.monotonic()
        for _ in range(16384 - len(ids) + 1):
            step = model(input_ids=feed, past_key_values=cache, use_cache=True, logits_to_keep=1)
            cache = step.past_key_values
            token, margin = greedy(step.logits[0, -1])
            tokens.append(token)
            margins.append(margin)
            if len(tokens) % 256 == 0:
                save(output/'thinking_progress.json', dict(generated=len(tokens), elapsed=time.monotonic()-start_time))
            if token == 248044:
                break
            feed = torch.tensor([[token]])
        result = dict(input_ids=ids, generated_ids=tokens, top2_logit_margins=margins,
                      text=tokenizer.decode(tokens, skip_special_tokens=True), eos=tokens[-1]==248044,
                      prefix_matches_1k=tokens[:len(prior['generated_ids'])] == prior['generated_ids'],
                      elapsed=time.monotonic()-start_time)
        save(output/'think_power_16k.json', result)
        print('CPU_THINK_POWER_COMPLETE', len(tokens), result['eos'], result['prefix_matches_1k'], flush=True)


if __name__ == '__main__':
    main()
