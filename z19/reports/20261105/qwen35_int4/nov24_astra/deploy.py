"""Switch the four verified DDR extents while the inference engine is idle."""
import argparse
import fcntl
import hashlib
from pathlib import Path
import subprocess
import sys
import tempfile
import time

from experiment import BASE_SERVICE, EDITED_SERVICE, HERE, ROOT, REVISION, live_owner, read, save

sys.path.insert(0, str(ROOT / "nov22_parallel48_tools_001"))
from after_fallback import release, socket_owner
from inference_network import Connection

XSCT = "/opt/ssd/Vivado/2024.1/xsct-trim/bin/xsct"
SERVER_SHA = "7e08034ba6897c99209b4b6e48f476b0ffa10f2ab13045a4800dfc977b4f9f81"


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def start(directory, attempt):
    if socket_owner(directory) is not None:
        raise RuntimeError("Inference listener already exists")
    log = attempt / "server.log"
    with log.open("x") as stream:
        server = subprocess.Popen([XSCT, str(directory / "server.tcl")], cwd=directory, stdout=stream,
                                  stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL, start_new_session=True)
    for _ in range(110):
        if "JTAG_MAILBOX_SERVER_READY localhost:19019" in log.read_text(errors="replace").splitlines():
            break
        if server.poll() is not None:
            raise RuntimeError("Model server exited")
        time.sleep(1)
    else:
        raise TimeoutError("Model listener startup")
    pid = live_owner(directory)
    client = Connection("127.0.0.1")
    try:
        assert client.request(0) == (0x51333533, 1024)
        assert client.request(11)[0] == 0x51335201
    finally:
        client.close()
    return pid


def transfer(mode, attempt, rows):
    patch = HERE / "bundle/patch"
    stage = Path(tempfile.mkdtemp(prefix=mode+"-", dir=attempt))
    table = stage / "extents.tcl"
    table.write_text("set extents {\n" + "".join(
        "{%s 0x%x %d %s %s}\n" % (r["label"], r["physical"], r["size"], r["before_sha256"], r["after_sha256"])
        for r in rows) + "}\n")
    with (stage / "board.log").open("x") as out:
        subprocess.run([XSCT, str(HERE / "patch.tcl"), str(table), str(patch), str(stage), mode],
                       cwd=stage, stdout=out, stderr=subprocess.STDOUT, check=True, timeout=420)
    assert f"ALL_FOUR_DDR_EXTENTS_VERIFIED {mode}" in (stage / "board.log").read_text().splitlines()
    evidence = []
    for entry in rows:
        name = entry["label"]
        target = entry["after_sha256"] if mode == "apply" else entry["before_sha256"]
        before = sha(stage / (name + "_before.bin"))
        after = sha(stage / (name + "_after.bin"))
        retained = sha(stage / (name + "_retention.bin"))
        assert before in (entry["before_sha256"], entry["after_sha256"])
        assert after == retained == target
        evidence.append(dict(label=name, physical=hex(entry["physical"]), bytes=entry["size"],
                             before=before, after=after, retention=retained))
    save(stage / "verification.json", dict(mode=mode, extents=evidence, checked_on_host=True))
    return stage


def perform(mode):
    template = BASE_SERVICE / "server.tcl"
    assert sha(template) == SERVER_SHA
    EDITED_SERVICE.mkdir(exist_ok=True)
    old_path = str(BASE_SERVICE / "server_out")
    text = template.read_text()
    assert text.count(old_path) == 1
    server_text = text.replace(old_path, str(EDITED_SERVICE / "server_out"))
    candidate = EDITED_SERVICE / "server.tcl"
    if candidate.exists():
        assert candidate.read_text() == server_text
    else:
        candidate.write_text(server_text)
    manifest = read(HERE / "bundle/patch/manifest.json")
    assert manifest["revision"] == REVISION and len(manifest["extents"]) == 4
    for row in manifest["extents"]:
        for version, key in (("base", "before_sha256"), ("edited", "after_sha256")):
            assert sha(HERE / "bundle/patch" / (row["label"] + "_" + version + ".bin")) == row[key]
    target, previous = (EDITED_SERVICE, BASE_SERVICE) if mode == "apply" else (BASE_SERVICE, EDITED_SERVICE)
    statefile = HERE / "deployment.json"
    if statefile.exists() and read(statefile)["mode"] == mode:
        known = read(statefile)
        try:
            already_active = live_owner(target) == known["server_pid"]
        except RuntimeError:
            already_active = False
        if already_active:
            print("VERIFIED_SERVICE_ALREADY_ACTIVE", target, flush=True)
            return
    attempt = Path(tempfile.mkdtemp(prefix=mode+"-board-", dir=HERE))
    live_owner(previous)
    client = Connection("127.0.0.1")
    try:
        assert client.request(0) == (0x51333533, 1024)
        flags, _ = client.request(10)
        if flags & 5 or (client.read(0x500000000) & 9) != 8:
            raise RuntimeError("Finish the active prompt before switching resident weights")
    finally:
        client.close()
    release(previous, 0x51333533, False, attempt / "handoff.json")
    print("PREVIOUS_SERVICE_RELEASED", previous, flush=True)
    try:
        result = transfer(mode, attempt, manifest["extents"])
        print("FOUR_EXTENTS_ON_BOARD", result, flush=True)
        pid = start(target, attempt)
    except Exception:
        if socket_owner(target) is not None:
            release(target, 0x51333533, False, attempt / "failed_service.json")
        reverse = "restore" if mode == "apply" else "apply"
        recovery = transfer(reverse, attempt, manifest["extents"])
        start(previous, recovery)
        print("PREVIOUS_VERIFIED_WEIGHTS_AND_SERVICE_RESTORED", flush=True)
        raise
    state = dict(mode=mode, revision=REVISION, source_sha256=sha(template), server_pid=pid,
                 service=str(target), evidence=str(result), checks=read(result / "verification.json"))
    save(attempt / "deployment.json", state)
    save(HERE / "deployment.json", state)
    print("RESIDENT_MODEL_VERIFIED", mode, target, pid, flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("apply", "restore"))
    args = parser.parse_args()
    with (HERE / "transition.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        perform(args.mode)
