"""Run the predefined quality prompts on the resident x64 replacement board."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys

HERE = Path(__file__).resolve().parent
RUN = Path("/home/monkey/qwen35_z19_nov20/nov24_replacement_full_001")
ART = Path("/opt/ssd/llama-fpga-z19-qwen35-int4-20261105")
MODEL = Path("/opt/ssd/llama-fpga-z19-qwen35-08b-20261104/snapshot_original_001/model")
MAX_NEW = 64
EXTENDED_MAX_NEW = 256


def campaign(description):
    parser = argparse.ArgumentParser(description=description)
    select = parser.add_mutually_exclusive_group()
    select.add_argument("--extend-truncated", action="store_true")
    select.add_argument("--finish-truncated", action="store_true")
    args = parser.parse_args()
    cases = json.loads((HERE / "cases.json").read_text())
    if not args.extend_truncated and not args.finish_truncated:
        return [(case, MAX_NEW) for case in cases], HERE
    source = HERE / "extended" if args.finish_truncated else HERE
    software = [json.loads((source / (mode + ".json")).read_text())["cases"] for mode in ("original", "gptq")]
    selected = []
    for case in cases:
        name = case["id"]
        if name not in software[0]:
            continue
        board = json.loads((source / "board" / (name + ".json")).read_text())
        if not board["eos"] or any(not records[name]["eos"] for records in software):
            cap = 1024 - len(board["input_ids"]) + 1 if args.finish_truncated else EXTENDED_MAX_NEW
            selected.append((case, cap))
    path = HERE / ("full_context" if args.finish_truncated else "extended")
    path.mkdir(exist_ok=True)
    return selected, path


def main():
    if not json.loads((RUN / "physical_result.json").read_text())["fully_qualified"]:
        raise RuntimeError("The x64 model has not completed qualification")
    listener = subprocess.check_output(["ss", "-Hlnpt", "sport = :19019"], text=True)
    owners = set(re.findall(r"pid=(\d+)", listener))
    if len(owners) != 1 or "127.0.0.1:19019" not in listener:
        raise RuntimeError("The resident model service is unavailable")
    pid = owners.pop()
    if Path("/proc", pid, "cwd").resolve() != RUN:
        raise RuntimeError("The listener belongs to another model service")
    cases, destination = campaign(__doc__)
    out = destination / "board"
    out.mkdir(exist_ok=True)
    env = {**os.environ, "PYTHONPATH": str(ART / "runner_source_005"), "HF_HUB_OFFLINE": "1"}
    for case, cap in cases:
        result = out / (case["id"] + ".json")
        if not result.exists():
            command = [sys.executable, str(RUN / "generate.py"), "--host", "127.0.0.1",
                       "--model", str(MODEL), "--plan-binary", str(ART / "runtime_plan_int4_001/plan.bin"),
                       "--prompt", case["prompt"], "--max-new-tokens", str(cap), "--output", str(result)]
            with (out / (case["id"] + ".log")).open("a") as stream:
                subprocess.run(command, cwd=RUN, env=env, stdout=stream, stderr=subprocess.STDOUT,
                               check=True, timeout=360)
        data = json.loads(result.read_text())
        if data["image_identity"] != 0x51333533 or not data["normal_path"] or data["layer_readback_over_network"]:
            raise RuntimeError("Unexpected hardware path in " + case["id"])
        print(case["id"], json.dumps(data["text"], ensure_ascii=False), flush=True)


if __name__ == "__main__":
    main()
