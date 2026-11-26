"""Compare the published MIT edit with the measured Qwen3.5-0.8B x64 deployment."""
import json
import os
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path("/home/monkey/qwen35_z19_nov20")
HERE = Path(__file__).resolve().parent
ART = Path("/opt/ssd/llama-fpga-z19-qwen35-int4-20261105")
BASE_MODEL = Path("/opt/ssd/llama-fpga-z19-qwen35-08b-20261104/snapshot_original_001/model")
BASE_SERVICE = ROOT / "nov24_replacement_full_001"
QUALITY = ROOT / "nov24_replacement_quality_001"
EDITED_SERVICE = HERE / "service"
REVISION = "d1671a178705bcab7644806d23c535517f35723b"
BASE_REVISION = "2fc06364715b967f1860aea9cf38778875588b17"
BASE_GPTQ = "3edc56b811e61343f9aac849d671ef97ca8f8e7c16882ae82f73674ba5174750"


def read(path):
    return json.loads(path.read_text())


def save(path, value):
    temp = path.with_suffix(".partial")
    temp.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n")
    temp.replace(path)


def inputs():
    from transformers import AutoTokenizer
    tokenizer = AutoTokenizer.from_pretrained(BASE_MODEL, local_files_only=True)
    cases = [(case["id"], case["prompt"], False) for case in read(QUALITY / "cases.json")]
    cases.extend((case["id"], case["prompt"], True) for case in read(HERE / "thinking.json"))
    result = {}
    for name, prompt, thinking in cases:
        batch = tokenizer.apply_chat_template([dict(role="user", content=prompt)], tokenize=True,
                                              add_generation_prompt=True, enable_thinking=thinking,
                                              return_dict=True)
        ids = batch["input_ids"]
        assert ids and isinstance(ids[0], int)
        if not thinking:
            assert ids == read(QUALITY / "board" / (name + ".json"))["input_ids"]
        result[name] = dict(input_ids=ids, thinking=thinking, max_new_tokens=1024 - len(ids) + 1)
    return result


def live_owner(directory):
    listing = subprocess.check_output(["ss", "-Hlnpt", "sport = :19019"], text=True)
    pids = set(re.findall(r"pid=(\d+)", listing))
    if len(pids) != 1 or "127.0.0.1:19019" not in listing:
        raise RuntimeError("Expected one resident inference service")
    pid = pids.pop()
    if Path("/proc", pid, "cwd").resolve() != directory:
        raise RuntimeError("The listener belongs to another model run")
    return int(pid)


def board(mode):
    service = BASE_SERVICE if mode == "base" else EDITED_SERVICE
    live_owner(service)
    out = HERE / ("board_" + mode)
    out.mkdir(exist_ok=True)
    cases = inputs()
    save(out / "inputs.json", cases)
    env = {**os.environ, "PYTHONPATH": str(ART / "runner_source_005"), "HF_HUB_OFFLINE": "1"}
    def generate(name, label, cap):
        record = cases[name]
        ids = out / (name + "_ids.json")
        save(ids, record["input_ids"])
        result = out / (label + ".json")
        if not result.exists():
            live_owner(service)
            args = [sys.executable, str(BASE_SERVICE / "generate.py"), "--host", "127.0.0.1", "--model",
                    str(BASE_MODEL), "--plan-binary", str(ART / "runtime_plan_int4_001/plan.bin"),
                    "--input-ids", str(ids), "--max-new-tokens", str(cap), "--output", str(result)]
            with (out / (label + ".log")).open("a") as log:
                subprocess.run(args, cwd=service, env=env, stdout=log, stderr=subprocess.STDOUT,
                               check=True, timeout=360)
        data = read(result)
        assert data["input_ids"] == record["input_ids"] and data["image_identity"] == 0x51333533
        assert data["normal_path"] and not data["layer_readback_over_network"]
        assert 0 < len(data["generated_ids"]) <= cap
        print(mode, label, len(data["generated_ids"]), "eos", data["eos"], repr(data["text"][-90:]), flush=True)
        return data
    if mode == "edited":
        for name, record in cases.items():
            if record["thinking"]:
                continue
            first = generate(name, name, 64)
            if not first["eos"]:
                full = generate(name, name + "_full", record["max_new_tokens"])
                assert full["generated_ids"][:64] == first["generated_ids"]
    for name, record in cases.items():
        if record["thinking"]:
            generate(name, name, record["max_new_tokens"])
    control = generate("blue32", "handoff_blue32", 8)
    if mode == "base":
        assert control["generated_ids"] == [19, 248046, 198, 248044] and control["eos"]
    else:
        assert control["generated_ids"] == read(out / "blue32.json")["generated_ids"][:8]
    save(out / "complete.json", dict(mode=mode, service=str(service), listener_pid=live_owner(service)))


if __name__ == "__main__":
    if len(sys.argv) != 2 or sys.argv[1] not in ("base", "edited"):
        raise SystemExit("usage: experiment.py base|edited")
    board(sys.argv[1])
