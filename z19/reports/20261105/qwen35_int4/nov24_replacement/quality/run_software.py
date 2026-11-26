"""Evaluate the same prompts before and after applying the deployed GPTQ matrices."""
import json
from pathlib import Path
import sys

import torch
import transformers
from transformers import AutoTokenizer, Qwen3_5ForConditionalGeneration

from run_board import ART, MODEL, campaign

sys.path.insert(0, str(ART / "source_001"))
from qwen35_int4 import activation_reference, dequantize_weight, unpack_nibbles
from qwen35_reference import sha256

REVISION = "2fc06364715b967f1860aea9cf38778875588b17"
MANIFEST = "3edc56b811e61343f9aac849d671ef97ca8f8e7c16882ae82f73674ba5174750"


def save(path, data):
    temp = path.with_suffix(".tmp")
    temp.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n")
    temp.replace(path)


def load_gptq(model):
    directory = ART / "gptq_g128_001"
    manifest = directory / "manifest.json"
    if sha256(manifest) != MANIFEST:
        raise ValueError("Unexpected quantized weight manifest")
    meta = json.loads(manifest.read_text())
    assert meta["completed"] and meta["revision"] == REVISION
    named = dict(model.named_parameters())
    matrices = meta["matrices"]
    with torch.no_grad():
        for entry in matrices:
            path = directory / entry["file"]
            assert sha256(path) == entry["sha256"]
            data = torch.load(path, weights_only=True, map_location="cpu")
            param = named[entry["name"]]
            assert list(param.shape) == data["shape"] and data["group"] == 128
            codes = unpack_nibbles(data["packed"]).reshape(param.shape[0], -1, data["group"])
            param.copy_(dequantize_weight(codes, data["scale"]))
    assert len(matrices) == 187
    for name, linear in model.named_modules():
        if isinstance(linear, torch.nn.Linear) and ("language_model" in name or name == "lm_head"):
            linear.register_forward_pre_hook(quantized_input)


def quantized_input(module, args):
    return (activation_reference(args[0]), *args[1:])


@torch.inference_mode()
def evaluate(model, tokenizer, input_ids, eos, cap):
    feed = torch.tensor([input_ids])
    cache = None
    generated = []
    margins = []
    for _ in range(cap):
        output = model(input_ids=feed, past_key_values=cache, use_cache=True, logits_to_keep=1)
        cache = output.past_key_values
        logits = output.logits[0, -1]
        if not torch.isfinite(logits).all():
            raise ArithmeticError("Nonfinite software logits")
        token = int(logits.argmax())
        generated.append(token)
        pair = logits.topk(2).values
        margins.append(float(pair[0] - pair[1]))
        if token in eos:
            break
        feed = torch.tensor([[token]])
    return dict(input_ids=input_ids, generated_ids=generated, eos=generated[-1] in eos,
                text=tokenizer.decode(generated, skip_special_tokens=True), top2_logit_margins=margins)


def main():
    cases, destination = campaign(__doc__)
    torch.set_num_threads(8)
    pin = json.loads((MODEL.parent / "model_files.json").read_text())
    assert pin["revision"] == REVISION and pin["model"] == "Qwen/Qwen3.5-0.8B"
    for name, entry in pin["files"].items():
        assert sha256(MODEL / name) == entry["sha256"]
    tokenizer = AutoTokenizer.from_pretrained(MODEL, local_files_only=True)
    model = Qwen3_5ForConditionalGeneration.from_pretrained(
        MODEL, local_files_only=True, dtype=torch.float32, attn_implementation="eager").eval()
    eos = model.generation_config.eos_token_id
    eos = {eos} if isinstance(eos, int) else set(eos)
    for variant in ("original", "gptq"):
        if variant == "gptq":
            load_gptq(model)
        results = {}
        for case, cap in cases:
            batch = tokenizer.apply_chat_template([dict(role="user", content=case["prompt"])],
                                                  enable_thinking=False, add_generation_prompt=True,
                                                  return_tensors="pt")
            ids = batch if isinstance(batch, torch.Tensor) else batch["input_ids"]
            results[case["id"]] = evaluate(model, tokenizer, ids[0].tolist(), eos, cap)
            print(variant, case["id"], json.dumps(results[case["id"]]["text"], ensure_ascii=False), flush=True)
        save(destination / (variant + ".json"), dict(model=pin["model"], revision=REVISION, mode=variant,
             software_compute_dtype="float32", torch=torch.__version__, transformers=transformers.__version__,
             gptq_manifest=MANIFEST if variant == "gptq" else None, eos_ids=sorted(eos), cases=results))


if __name__ == "__main__":
    main()
