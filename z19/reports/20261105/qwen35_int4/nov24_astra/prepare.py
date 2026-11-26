"""Reconstruct the published checkpoint and export its two edits with frozen board calibration."""
import copy
import hashlib
import mmap
import os
from pathlib import Path
import shutil
import struct
import sys
import tempfile

import numpy as np
import requests
import torch
from safetensors import safe_open
from transformers import AutoTokenizer, Qwen3_5ForConditionalGeneration

from experiment import ART, BASE_GPTQ, BASE_MODEL, BASE_REVISION, HERE, REVISION, read, save

sys.path.insert(0, str(ART / "source_001"))
from qwen35_gptq import CALIBRATION, quantize_gptq
from qwen35_int4 import pack_nibbles
from qwen35_int4_weights import encode_matrix
from qwen35_reference import sha256

MODEL = "RikiyaT/Qwen3.5-0.8B-weight-space-programming"
BN = "model.safetensors-00001-of-00001.safetensors"
LFS = "fd1e42acdd118ac1b300d37500fd2885e75f5a09de3a33010d802bf7f737b553"
BASE_LFS = "04b1c301231dd422b8860db31311ab2721511346a32cb1e079c4c4e5f1fe4696"
TENSORS = {f"model.language_model.layers.{i}.mlp.down_proj.weight" for i in (15, 19)}
CORE_SHA = ["fb2078c3815719acfd0cfe3ba5dc9634008e63df1231ef845cb90cb2810f9569",
            "d5fbd7b12dd884a52fc2b43c3feeb45051633cc45f86547f91971d23f6beab3f"]


def hash_bytes(data):
    return hashlib.sha256(data).hexdigest()


def official_assets(model_dir, records):
    for item in records:
        name = item["rfilename"]
        if "/" in name or name == ".gitattributes" or name == BN:
            continue
        base = BASE_MODEL / name
        data = base.read_bytes() if base.exists() else b""
        def matches(content):
            if "lfs" in item:
                return hash_bytes(content) == item["lfs"]["sha256"]
            git = hashlib.sha1(f"blob {len(content)}\0".encode() + content).hexdigest()
            return git == item["blobId"]
        if base.is_file() and matches(data):
            (model_dir / name).symlink_to(base)
        else:
            url = f"https://huggingface.co/{MODEL}/resolve/{REVISION}/{name}"
            response = requests.get(url, timeout=(10, 45))
            response.raise_for_status()
            if not matches(response.content):
                raise ValueError(f"Published file differs from its repository hash: {name}")
            (model_dir / name).write_bytes(response.content)


def snapshot(out):
    import json
    source = HERE / "source"
    model_dir = out / "model"
    model_dir.mkdir()
    hf = read(source / "published_model.json")
    assert hf["sha"] == REVISION and hf["id"].lower() == MODEL.lower()
    official = next(x for x in hf["siblings"] if x["rfilename"] == BN)
    assert official["lfs"]["sha256"] == LFS
    meta = read(source / "edit_manifest.json")
    assert {v["name"] for v in meta["tensors"]} == TENSORS
    parent = read(BASE_MODEL.parent / "model_files.json")
    assert parent["revision"] == BASE_REVISION and sha256(BASE_MODEL / BN) == parent["files"][BN]["sha256"] == BASE_LFS
    header = (source / "hf_header.bin").read_bytes()
    assert struct.unpack("<Q", header[:8])[0] == len(header) - 8
    published = json.loads(header[8:])
    published.pop("__metadata__", None)
    ordered = sorted(published, key=lambda k: published[k]["data_offsets"][0])
    changed = {}
    with (BASE_MODEL / BN).open("rb") as stream, mmap.mmap(stream.fileno(), 0, access=mmap.ACCESS_READ) as raw:
        n, = struct.unpack("<Q", raw[:8])
        original = json.loads(raw[8:8+n])
        original.pop("__metadata__", None)
        assert len(original) == 488 and original.keys() == published.keys()
        with np.load(source / "edit.npz", allow_pickle=False) as delta:
            for i, t in enumerate(meta["tensors"]):
                name = t["name"]
                lo, hi = original[name]["data_offsets"]
                tensor = raw[8+n+lo:8+n+hi]
                assert hash_bytes(tensor) == t["base_sha256"] and t["form"] == "sparse"
                bits = np.frombuffer(tensor, dtype="<u2").copy()
                idx, values = delta[f"t{i}_idx"], delta[f"t{i}_val"]
                assert idx.dtype == np.int32 and values.dtype == np.uint16
                assert idx.min() >= 0 and idx.max() < bits.size
                assert np.unique(idx).size == idx.size == t["changed_entries"] and np.all(bits[idx] != values)
                assert np.unique(idx % t["shape"][1]).size == t["changed_columns"] == 64
                bits[idx] = values
                changed[name] = bits.tobytes()
                assert hash_bytes(changed[name]) == t["edited_sha256"]
        with (model_dir / BN).open("xb") as dest:
            dest.write(header)
            for name in ordered:
                src, dst = original[name], published[name]
                assert src["dtype"] == dst["dtype"] and src["shape"] == dst["shape"]
                lo, hi = src["data_offsets"]
                start, end = dst["data_offsets"]
                assert hi-lo == end-start and dest.tell() == len(header) + start
                if name in changed:
                    dest.write(changed[name])
                else:
                    dest.write(memoryview(raw)[8+n+lo:8+n+hi])
    assert (model_dir / BN).stat().st_size == official["size"] and sha256(model_dir / BN) == LFS
    official_assets(model_dir, hf["siblings"])
    for name in ("config.json", "chat_template.jinja", "tokenizer.json", "tokenizer_config.json"):
        assert sha256(model_dir / name) == sha256(BASE_MODEL / name)
    save(out / "verification.json", dict(model=MODEL, revision=REVISION, parent_revision=BASE_REVISION,
         safetensors_bytes=official["size"], safetensors_sha256=LFS, tensor_count=len(ordered),
         changed_tensors=meta["tensors"], changed_bf16_values=meta["changed_entries_total"],
         other_tensors_exact=len(ordered)-len(changed), tokenizer_and_config_match=True))
    print("PUBLISHED_CHECKPOINT_SHA256_VERIFIED", LFS, flush=True)


def calibration(model):
    assert [list(p) for p in CALIBRATION] == read(ART / "gptq_g128_001/calibration.json")
    tokenizer = AutoTokenizer.from_pretrained(BASE_MODEL, local_files_only=True)
    hessians = {name: torch.zeros((3584, 3584)) for name in TENSORS}
    samples = dict.fromkeys(TENSORS, 0)
    hooks = []
    for name in TENSORS:
        layer = model.get_submodule(name.removesuffix(".weight"))
        def capture(module, args, name=name):
            x = args[0].detach().float().reshape(-1, 3584)
            hessians[name].addmm_(x.T, x)
            samples[name] += x.shape[0]
        hooks.append(layer.register_forward_pre_hook(capture))
    with torch.inference_mode():
        for question, answer in CALIBRATION:
            ids = tokenizer.apply_chat_template([dict(role="user", content=question),
                dict(role="assistant", content=answer)], enable_thinking=False, add_generation_prompt=False,
                return_tensors="pt", return_dict=True)["input_ids"]
            model(input_ids=ids, use_cache=False, logits_to_keep=0)
    for hook in hooks:
        hook.remove()
    return {name: h / samples[name] for name, h in hessians.items()}, samples


def encode_part(codes, scales, core):
    first, last = core * 1792, (core + 1) * 1792
    return encode_matrix(codes.reshape(1024, 3584)[:, first:last],
                         scales[:, first//128:last//128].contiguous())[0]


def bundle(out):
    baseline = ART / "gptq_g128_001"
    original = ART / "weights_int4_001"
    assert sha256(baseline / "manifest.json") == BASE_GPTQ
    base_quant = read(baseline / "manifest.json")
    base_shards = read(original / "manifest.json")
    model = Qwen3_5ForConditionalGeneration.from_pretrained(BASE_MODEL, local_files_only=True,
                      dtype=torch.float32, attn_implementation="eager").eval()
    hs, samples = calibration(model)
    quant = out / "quantized"
    weights = out / "weights"
    patch = out / "patch"
    for d in (quant, weights, patch):
        d.mkdir()
    qm = copy.deepcopy(base_quant)
    wm = copy.deepcopy(base_shards)
    qm.update(model=MODEL, revision=REVISION, base_quantized_manifest_sha256=BASE_GPTQ,
              calibration_source="unchanged original model and previously validated calibration prompts")
    (quant / "calibration.json").symlink_to(baseline / "calibration.json")
    wm.update(model=MODEL, revision=REVISION)
    rows = []
    audit = {}
    with safe_open(HERE / "snapshot/model" / BN, framework="pt", device="cpu") as edited:
        for entry in qm["matrices"]:
            name = entry["name"]
            old_file = baseline / entry["file"]
            assert sha256(old_file) == entry["sha256"]
            if name not in TENSORS:
                (quant / entry["file"]).symlink_to(old_file)
                continue
            layer = name.split(".")[3]
            old = torch.load(old_file, weights_only=True, map_location="cpu")
            h = hs.pop(name)
            assert samples[name] == entry["calibration_vectors"]
            old_q, old_s = quantize_gptq(model.get_parameter(name).detach(), h)
            assert torch.equal(pack_nibbles(old_q), old["packed"]) and torch.equal(old_s.view(torch.int32), old["scale"].view(torch.int32))
            new_q, new_s = quantize_gptq(edited.get_tensor(name).float(), h)
            coded = dict(packed=pack_nibbles(new_q), scale=new_s, shape=entry["shape"], group=128)
            torch.save(coded, quant / entry["file"])
            entry["sha256"] = sha256(quant / entry["file"])
            entry.pop("seconds", None)
            audit[name] = dict(base_codes_and_scales_bit_exact=True, calibration_vectors=samples[name],
                changed_int4_codes=int((new_q != old_q).sum()), changed_group_scales=int((new_s != old_s).sum()))
            for core in (0, 1):
                before = encode_part(old_q, old_s, core)
                after = encode_part(new_q, new_s, core)
                tensors = base_shards["cores"][core]["tensors"]
                rec, = [item for item in tensors if item["name"] == name.removeprefix("model.language_model.")]
                assert len(before) == len(after) == rec["bytes"] and rec["shape"] == [1024, 1792]
                with (original / f"core{core}.int4.bin").open("rb") as stream:
                    stream.seek(rec["offset"])
                    assert stream.read(rec["bytes"]) == before
                label = f"layer{layer}_core{core}"
                (patch / (label + "_base.bin")).write_bytes(before)
                (patch / (label + "_edited.bin")).write_bytes(after)
                rows.append(dict(label=label, core=core, tensor=name, offset=rec["offset"],
                    physical=(0x20000000 if core == 0 else 0x40000000)+rec["offset"], size=rec["bytes"],
                    before_sha256=hash_bytes(before), after_sha256=hash_bytes(after),
                    changed_bytes=int(np.count_nonzero(np.frombuffer(before, "u1") != np.frombuffer(after, "u1")))))
    assert len(rows) == 4 and not hs
    save(quant / "manifest.json", qm)
    wm["source_quantized_manifest_sha256"] = sha256(quant / "manifest.json")
    wm["source_manifest_sha256"] = sha256(HERE / "snapshot/verification.json")
    for core, rec in enumerate(wm["cores"]):
        src = original / rec["file"]
        dst = weights / rec["file"]
        assert sha256(src) == rec["sha256"] == CORE_SHA[core]
        shutil.copyfile(src, dst)
        spans = [x for x in rows if x["core"] == core]
        with dst.open("r+b") as stream:
            for x in spans:
                stream.seek(x["offset"])
                stream.write((patch / (x["label"] + "_edited.bin")).read_bytes())
        old_map, new_map = (np.memmap(p, mode="r", dtype="uint8") for p in (src, dst))
        assert np.count_nonzero(old_map != new_map) == sum(x["changed_bytes"] for x in spans)
        rec["sha256"] = sha256(dst)
    save(weights / "manifest.json", wm)
    save(patch / "manifest.json", dict(model=MODEL, revision=REVISION, base_revision=BASE_REVISION,
        base_shards=CORE_SHA, edited_shards=[c["sha256"] for c in wm["cores"]], calibration=audit, extents=rows))
    print("FOUR_HARDWARE_EXTENTS_VERIFIED", sum(x["size"] for x in rows), flush=True)


def main():
    torch.set_num_threads(8)
    for name, build, marker in (("snapshot", snapshot, "verification.json"), ("bundle", bundle, "patch/manifest.json")):
        final = HERE / name
        if final.exists():
            evidence = read(final / marker)
            assert evidence["revision"] == REVISION
            if name == "snapshot":
                assert sha256(final / "model" / BN) == evidence["safetensors_sha256"] == LFS
            else:
                for i, digest in enumerate(evidence["edited_shards"]):
                    assert sha256(final / "weights" / f"core{i}.int4.bin") == digest
                for part in evidence["extents"]:
                    for version, key in (("base", "before_sha256"), ("edited", "after_sha256")):
                        assert sha256(final / "patch" / (part["label"]+"_"+version+".bin")) == part[key]
            continue
        with tempfile.TemporaryDirectory(prefix=name+"-", dir=HERE) as temp:
            dest = Path(temp) / name
            dest.mkdir()
            build(dest)
            os.rename(dest, final)


if __name__ == "__main__":
    main()
