"""Compare paired board output, software traces and answer quality for the published edit."""
import math
import re
import sys

from transformers import AutoTokenizer
from experiment import BASE_MODEL, HERE, REVISION, ROOT, read, save

QUALITY = ROOT / "nov24_native64_archive_001/nov24_replacement/quality"
sys.path.insert(0, str(QUALITY))
from score import correct, correct_final_answer


def base_outputs(name):
    modes = dict(fp=read(QUALITY / "original.json")["cases"][name],
                 w4=read(QUALITY / "gptq.json")["cases"][name],
                 board=read(QUALITY / "board" / (name + ".json")))
    for subdir in ("extended", "full_context"):
        folder = QUALITY / subdir
        if (folder / "board" / (name + ".json")).exists():
            modes = dict(fp=read(folder / "original.json")["cases"][name],
                         w4=read(folder / "gptq.json")["cases"][name],
                         board=read(folder / "board" / (name + ".json")))
    return modes


def content(case, text):
    if correct_final_answer(case, text):
        return True
    lines = text.strip().splitlines()
    if not lines:
        return False
    bold = re.findall(r"\*\*([^*]+)\*\*", lines[-1])
    return len(bold) == 1 and correct(case, bold[0])


def rate(records):
    intervals = []
    for value in records:
        assert value["normal_path"] and not value["layer_readback_over_network"]
        t = value["token_timestamps_seconds"]
        assert len(t) == len(value["generated_ids"]) and all(b > a > 0 for a, b in zip(t, t[1:]))
        intervals.extend(b - a for a, b in zip(t, t[1:]))
    return dict(intervals=len(intervals), seconds=math.fsum(intervals),
                tokens_per_second=len(intervals)/math.fsum(intervals))


def trace(a, b):
    assert a["input_ids"] == b["input_ids"]
    x, y = a["generated_ids"], b["generated_ids"]
    mismatch = next((i for i, (one, two) in enumerate(zip(x, y)) if one != two), None)
    if mismatch is None and len(x) != len(y):
        mismatch = min(len(x), len(y))
    return dict(exact=mismatch is None, first_different_output_index=mismatch,
                board_tokens=len(x), software_tokens=len(y))


def thinking_result(value, tokenizer, expected):
    ids = value["generated_ids"]
    close = tokenizer.convert_tokens_to_ids("</think>")
    end_thought = [i for i, token in enumerate(ids) if token == close]
    final = tokenizer.decode(ids[end_thought[-1]+1:], skip_special_tokens=True).strip() if end_thought else ""
    pattern = r"\\boxed\s*\{\s*([0-9][0-9,]*(?:\.\d+)?)\s*(?=\}|\\)"
    boxes = re.findall(pattern, final)
    thought_ids = ids[:end_thought[-1]] if end_thought else ids
    thought = tokenizer.decode(thought_ids, skip_special_tokens=True)
    thought_boxes = re.findall(pattern, thought)
    last = boxes[-1].replace(",", "") if boxes else None
    return dict(input_tokens=len(value["input_ids"]), output_tokens=len(ids), eos=value["eos"],
                closed_thinking=bool(end_thought), final_text=final, last_boxed_number=last,
                correct_box_inside_thought=any(float(v.replace(",", "")) == float(expected) for v in thought_boxes),
                boxed_answer_correct=last is not None and float(last) == float(expected),
                board_seconds=value.get("board_seconds"))


def main():
    questions = read(QUALITY / "cases.json")
    previous = []
    current = []
    details = {}
    scores = {variant: {mode: dict(content=0, strict=0) for mode in ("board", "w4", "fp")}
              for variant in ("base", "edited")}
    for case in questions:
        name = case["id"]
        before = base_outputs(name)
        first = read(HERE / "board_edited" / (name + ".json"))
        previous.append(read(QUALITY / "board" / (name + ".json")))
        current.append(first)
        hw = first if first["eos"] else read(HERE / "board_edited" / (name + "_full.json"))
        assert hw["generated_ids"][:len(first["generated_ids"])] == first["generated_ids"]
        after = dict(board=hw, w4=read(HERE / "cpu_edited_w4" / (name + ".json")),
                     fp=read(HERE / "cpu_edited_fp" / (name + ".json")))
        assert all(x["input_ids"] == hw["input_ids"] for x in (*before.values(), *after.values()))
        item = dict(base_trace=trace(before["board"], before["w4"]), edited_trace=trace(hw, after["w4"]),
                    edited_vs_base_board_same_ids=hw["generated_ids"] == before["board"]["generated_ids"])
        for variant, runs in (("base", before), ("edited", after)):
            item[variant] = {}
            for mode, value in runs.items():
                record = dict(tokens=len(value["generated_ids"]), eos=value["eos"], final_lines=value["text"].strip().splitlines()[-2:])
                if case["rule"] not in ("sample", "control"):
                    record.update(strict=correct(case, value["text"]), content=content(case, value["text"]))
                    for metric in ("strict", "content"):
                        scores[variant][mode][metric] += int(record[metric])
                item[variant][mode] = record
        details[name] = item
    tokenizer = AutoTokenizer.from_pretrained(BASE_MODEL, local_files_only=True)
    thinking = {}
    for case in read(HERE / "thinking.json"):
        name = case["id"]
        thinking[name] = {}
        for model in ("base", "edited"):
            b = read(HERE / ("board_"+model) / (name+".json"))
            q = read(HERE / ("cpu_"+model+"_w4") / (name+".json"))
            f = read(HERE / ("cpu_"+model+"_fp") / (name+".json"))
            assert b["input_ids"] == f["input_ids"]
            thinking[name][model] = dict(trace=trace(b, q), board=thinking_result(b, tokenizer, case["answer"]),
                fp=thinking_result(f, tokenizer, case["answer"]), w4=thinking_result(q, tokenizer, case["answer"]))
        assert read(HERE / "board_base" / (name+".json"))["input_ids"] == read(HERE / "board_edited" / (name+".json"))["input_ids"]
    out = dict(model_revision=REVISION, context_positions=1024, board_decoding="greedy",
        short_graded=sum(c["rule"] not in ("sample","control") for c in questions),
        short_scores=scores, initial_non_thinking_decode=dict(base=rate(previous),edited=rate(current)),
        short_traces_exact=sum(v["edited_trace"]["exact"] for v in details.values()),
        short_output_tokens=sum(v["edited_trace"]["board_tokens"] for v in details.values()), short=details,
        thinking=thinking, deployment=read(HERE / "deployment.json"))
    save(HERE / "comparison.json", out)
    print(scores, out["initial_non_thinking_decode"], flush=True)
    for name, row in thinking.items():
        print(name, [(m,row[m]["board"]["output_tokens"],row[m]["board"]["boxed_answer_correct"]) for m in ("base","edited")])


if __name__ == "__main__":
    main()
