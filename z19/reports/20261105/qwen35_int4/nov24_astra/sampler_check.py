"""Paired software-only W4 sampling on the example in the authors' model card."""
import torch
from transformers import AutoTokenizer, Qwen3_5ForConditionalGeneration
from cpu import load_edited_gptq, load_gptq
from experiment import BASE_MODEL, HERE, inputs, save


@torch.inference_mode()
def sample(model, ids, cap):
    rng = torch.Generator(device="cpu").manual_seed(0)
    feed = torch.tensor([ids])
    past = None
    generated = []
    seen = torch.zeros(model.config.text_config.vocab_size, dtype=torch.bool)
    for _ in range(cap):
        step = model(input_ids=feed, past_key_values=past, use_cache=True, logits_to_keep=1)
        past = step.past_key_values
        logits = step.logits[0, -1].float()
        assert torch.isfinite(logits).all()
        adjusted = (logits - seen * 1.5) / 0.6
        values, indices = adjusted.topk(20)
        probs = values.softmax(dim=0)
        cumulative_before = probs.cumsum(dim=0) - probs
        probs = probs.masked_fill(cumulative_before >= 0.95, 0)
        token = int(indices[torch.multinomial(probs, 1, generator=rng)].item())
        generated.append(token)
        seen[token] = True
        if token == 248044:
            break
        feed = torch.tensor([[token]])
    return generated


def run(mode):
    directory = BASE_MODEL if mode == "base" else HERE / "snapshot/model"
    tokenizer = AutoTokenizer.from_pretrained(directory, local_files_only=True)
    model = Qwen3_5ForConditionalGeneration.from_pretrained(directory, local_files_only=True,
                        dtype=torch.float32, attn_implementation="eager").eval()
    if mode == "base":
        load_gptq(model)
    else:
        load_edited_gptq(model)
    case = inputs()["think_power"]
    ids = sample(model, case["input_ids"], case["max_new_tokens"])
    close = tokenizer.convert_tokens_to_ids("</think>")
    endings = [i for i, value in enumerate(ids) if value == close]
    last = tokenizer.decode(ids[endings[-1]+1:], skip_special_tokens=True) if endings else ""
    save(HERE / ("sampled_"+mode+".json"), dict(mode=mode, runtime="CPU W4A16", question="think_power",
        total_context=1024, temperature=0.6, top_p=0.95, top_k=20, presence_penalty=1.5, seed=0,
        input_ids=case["input_ids"], generated_ids=ids, eos=ids[-1]==248044,
        text=tokenizer.decode(ids,skip_special_tokens=True), final_text=last))
    print(mode, len(ids), ids[-1]==248044, repr(last[-180:]), flush=True)


if __name__ == "__main__":
    torch.set_num_threads(4)
    for variant in ("base", "edited"):
        run(variant)
