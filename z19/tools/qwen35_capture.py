#!/usr/bin/env python3
"""Validate all original 0.8B linear layers and save a first-layer RTL fixture."""
import argparse
import json
from pathlib import Path
import torch
import transformers
from transformers import AutoTokenizer, Qwen3_5ForConditionalGeneration
from qwen35_reference import sha256
from qwen35_delta_reference import linear_attention_step


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--snapshot', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    if args.output.exists():
        raise ValueError('Preserve prior captures; use a new directory')
    torch.set_num_threads(8)
    pin = json.loads((args.snapshot/'model_files.json').read_text())
    assert pin['model'] == 'Qwen/Qwen3.5-0.8B'
    for name, meta in pin['files'].items():
        assert sha256(args.snapshot/'model'/name) == meta['sha256'], name
    model = Qwen3_5ForConditionalGeneration.from_pretrained(args.snapshot/'model',
        local_files_only=True, dtype=torch.float32, attn_implementation='eager').eval()
    tokenizer = AutoTokenizer.from_pretrained(args.snapshot/'model', local_files_only=True)
    ids = tokenizer.apply_chat_template([dict(role='user', content='blue blue blue blue\nWhat is 2 + 2? Answer with only the number.')],
        enable_thinking=False, add_generation_prompt=True, return_tensors='pt')
    if not isinstance(ids, torch.Tensor):
        ids = ids['input_ids']
    args.output.mkdir(parents=True)
    results = dict(model=pin['model'], revision=pin['revision'], dtype='float32',
                   torch=torch.__version__, transformers=transformers.__version__,
                   input_ids=ids[0].tolist(), layers=[], hardware_validated=False, completed=False)
    handles = []

    def hook(name):
        def check(layer, inputs, kwargs, output):
            x = kwargs.get('hidden_states', inputs[0] if inputs else None)
            conv, state, serial = None, None, []
            weights = layer.state_dict()
            for t in range(x.shape[1]):
                value, conv, state = linear_attention_step(x[:, t], weights, conv, state)
                serial.append(value)
            actual = torch.stack(serial, dim=1)
            relative_l2 = ((actual-output).norm()/output.norm().clamp_min(1e-12)).item()
            maximum = (actual-output).abs().max().item()
            # Chunked official prefill and serial FP32 accumulation need not be bit-exact.
            assert torch.isfinite(actual).all() and relative_l2 < 1e-4, (name, relative_l2, maximum)
            results['layers'].append(dict(name=name, relative_l2=relative_l2, max_abs=maximum,
                recurrent_shape=list(state.shape), conv_shape=list(conv.shape)))
            if len(results['layers']) == 1:
                fixture = dict(weights={k:v.clone() for k,v in weights.items()}, input=x.clone(),
                    official_output=output.clone(), serial_output=actual, final_conv=conv,
                    final_recurrent=state, input_ids=ids.clone())
                torch.save(fixture, args.output/'first_linear_layer.pt')
                results['fixture_sha256'] = sha256(args.output/'first_linear_layer.pt')
            print(name, 'relative_l2=', relative_l2, 'max_abs=', maximum, flush=True)
            (args.output/'capture.json').write_text(json.dumps(results, indent=2)+'\n')
        return check

    for name, module in model.named_modules():
        if module.__class__.__name__ == 'Qwen3_5GatedDeltaNet':
            handles.append(module.register_forward_hook(hook(name), with_kwargs=True))
    assert len(handles) == 18, len(handles)
    with torch.inference_mode():
        model(input_ids=ids, use_cache=False, logits_to_keep=1)
    for handle in handles:
        handle.remove()
    assert len(results['layers']) == 18
    results['completed'] = True
    (args.output/'capture.json').write_text(json.dumps(results, indent=2)+'\n')
    print('QWEN35_TRAINED_LINEAR_CAPTURE_COMPLETE', flush=True)


if __name__ == '__main__':
    main()
