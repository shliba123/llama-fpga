"""Run the same greedy decoder on the published tensors and on the deployed INT4 codes."""
import sys
import torch
from transformers import AutoTokenizer, Qwen3_5ForConditionalGeneration

from experiment import ART, BASE_GPTQ, BASE_MODEL, HERE, QUALITY, REVISION, inputs, read, save

sys.path.insert(0, str(QUALITY))
from run_software import evaluate, load_gptq, quantized_input
from qwen35_int4 import dequantize_weight, unpack_nibbles
from qwen35_reference import sha256


def load_edited_gptq(model):
    directory = HERE / "bundle/quantized"
    manifest = read(directory / "manifest.json")
    assert manifest["revision"] == REVISION and manifest["base_quantized_manifest_sha256"] == BASE_GPTQ
    assert len(manifest["matrices"]) == 187 and manifest["completed"]
    with torch.no_grad():
        for record in manifest["matrices"]:
            path = directory / record["file"]
            assert sha256(path) == record["sha256"]
            data = torch.load(path, weights_only=True, map_location="cpu")
            w = model.get_parameter(record["name"])
            assert data["group"] == 128 and list(w.shape) == record["shape"]
            q = unpack_nibbles(data["packed"]).reshape(w.shape[0], -1, 128)
            w.copy_(dequantize_weight(q, data["scale"]))
    for name, module in model.named_modules():
        if isinstance(module, torch.nn.Linear) and ("language_model" in name or name == "lm_head"):
            module.register_forward_pre_hook(quantized_input)


def run(variant, precision):
    directory = HERE / "snapshot/model" if variant == "edited" else BASE_MODEL
    destination = HERE / f"cpu_{variant}_{precision}"
    destination.mkdir(exist_ok=True)
    tk = AutoTokenizer.from_pretrained(directory, local_files_only=True)
    model = Qwen3_5ForConditionalGeneration.from_pretrained(directory, local_files_only=True,
                     dtype=torch.float32, attn_implementation="eager").eval()
    if precision == "w4":
        if variant == "edited":
            load_edited_gptq(model)
        else:
            assert sha256(ART / "gptq_g128_001/manifest.json") == BASE_GPTQ
            load_gptq(model)
    eos = model.generation_config.eos_token_id
    eos = {eos} if isinstance(eos, int) else set(eos)
    assert eos == {248044}
    for name, record in inputs().items():
        if variant == "base" and not record["thinking"]:
            continue
        result = destination / (name + ".json")
        if not result.exists():
            cap = record["max_new_tokens"]
            data = evaluate(model, tk, record["input_ids"], eos, cap)
            save(result, data)
        data = read(result)
        assert data["input_ids"] == record["input_ids"]
        print(variant, precision, name, len(data["generated_ids"]), data["eos"], flush=True)
    save(destination / "complete.json", dict(variant=variant, precision=precision))


if __name__ == "__main__":
    precision, = sys.argv[1:]
    assert precision in ("fp", "w4")
    torch.set_num_threads(8)
    for variant in ("edited", "base"):
        run(variant, precision)
