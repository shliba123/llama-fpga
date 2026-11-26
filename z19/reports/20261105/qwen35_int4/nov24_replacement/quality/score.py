"""Check the three sets of input IDs, output traces and predefined answer formats."""
import hashlib
import json
import math
from pathlib import Path

HERE = Path(__file__).resolve().parent
MODES = ("board", "gptq", "original")


def read(path):
    return json.loads(path.read_text())


def correct(case, text):
    value = text.strip()
    if case["rule"] == "json":
        try:
            obj = json.loads(value)
        except ValueError:
            return False
        return obj == case["answer"] and type(obj["qty"]) is int
    if case["rule"] == "csv":
        return [field.strip() for field in value.split(",")] == case["answer"]
    return value == case["answer"]


def correct_final_answer(case, text):
    if correct(case, text):
        return True
    lines = text.strip().splitlines()
    if not lines:
        return False
    if case["rule"] == "json":
        if lines[0].strip().lower() in ("```json", "```") and lines[-1].strip() == "```":
            return correct(case, "\n".join(lines[1:-1]))
        return False
    final = lines[-1].strip()
    if final.startswith("**") and final.endswith("**"):
        final = final[2:-2].strip()
    return correct(case, final)


def stage(path):
    board = {p.stem: read(p) for p in (path / "board").glob("*.json")}
    forms = {name: read(path / (name + ".json"))["cases"] for name in ("gptq", "original")}
    return {"board": board, **forms}


def main():
    fixture = HERE / "cases.json"
    cases = read(fixture)
    names = {c["id"] for c in cases}
    traces = stage(HERE)
    assert all(set(table) == names for table in traces.values())
    first_pass = traces["board"].copy()
    rerun = {}
    for folder in ("extended", "full_context"):
        more = stage(HERE / folder)
        unfinished = {k for k in names if any(not traces[m][k]["eos"] for m in MODES)}
        assert all(set(table) == unfinished for table in more.values())
        rerun[folder] = sorted(unfinished)
        for m in MODES:
            for k, result in more[m].items():
                old = traces[m][k]
                assert old["input_ids"] == result["input_ids"]
                assert result["generated_ids"][:len(old["generated_ids"])] == old["generated_ids"]
                traces[m][k] = result

    measured = []
    details = {}
    totals = dict.fromkeys(MODES, 0)
    content_totals = dict.fromkeys(MODES, 0)
    exact_traces = 0
    for c in cases:
        k = c["id"]
        board, quantized, original = (traces[m][k] for m in MODES)
        assert board["input_ids"] == quantized["input_ids"] == original["input_ids"]
        assert board["image_identity"] == 0x51333533 and board["normal_path"] and not board["layer_readback_over_network"]
        equal = board["generated_ids"] == quantized["generated_ids"]
        exact_traces += int(equal)
        if c["rule"] not in ("sample", "control"):
            measured.append(k)
            grades = {mode: correct(c, traces[mode][k]["text"]) for mode in MODES}
            content = {mode: correct_final_answer(c, traces[mode][k]["text"]) for mode in MODES}
            for mode, hit in grades.items():
                totals[mode] += int(hit)
                content_totals[mode] += int(content[mode])
        else:
            grades = content = None
        details[k] = dict(strict_pass=grades, final_content_pass=content, board_matches_gptq_tokens=equal,
                          generated_tokens={m: len(traces[m][k]["generated_ids"]) for m in MODES},
                          eos={m: traces[m][k]["eos"] for m in MODES})
    blue = traces["board"]["blue32"]
    assert blue["generated_ids"] == [19, 248046, 198, 248044] and blue["text"].strip() == "4"
    intervals = []
    for result in first_pass.values():
        stamps = result["token_timestamps_seconds"]
        assert all(b > a for a, b in zip([0] + stamps, stamps))
        intervals.extend(b - a for a, b in zip(stamps, stamps[1:]))
    out = dict(cases_sha256=hashlib.sha256(fixture.read_bytes()).hexdigest(), scored_questions=len(measured),
               outputs_compared=len(cases), exact_board_gptq_traces=exact_traces,
               strict_scores=totals, final_content_scores=content_totals,
               rerun_due_to_length=rerun, board_tokens_in_longest_available_traces=sum(
                   len(x["generated_ids"]) for x in traces["board"].values()),
               initial_decode_intervals=len(intervals), initial_decode_tokens_per_second=len(intervals)/math.fsum(intervals),
               cases=details)
    (HERE / "scores.json").write_text(json.dumps(out, ensure_ascii=False, indent=2) + "\n")
    print("strict", totals, "content", content_totals, "complete matching traces", exact_traces)


if __name__ == "__main__":
    main()
