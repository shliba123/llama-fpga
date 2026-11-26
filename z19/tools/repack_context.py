#!/usr/bin/env python3
"""Preserve the author's PS/PL AWQ bytes while expanding zero KV storage to 16K.

The source is the repository's LLAMA_SD_ZCU104_PS_PL.zip (1024-token layout,
DMA_SPLIT=[4,1]). Do not install its BOOT.bin on Z19. Generated files are sparse;
load_plan.tsv lists static weights only. The inference runner loads embeddings on
demand and initializes the cache prefix used by the inference test separately.
"""
import argparse
from dataclasses import dataclass
import hashlib
import json
from pathlib import Path
import zipfile
import zlib


SOURCE_SHA256 = {
    "llmps.bin": "8e76c8e6f2d12de8991693eec8ac9353e37f23e1d174e55c0f84f5f91bf69a78",
    "llmpl.bin": "eb97cc8a11a7d2824b388815204cab8a9e865783fd1aaa9ee41aaf2e32fe81ce",
    "tkz.bin": "50a52ef822ee9e83de5ce9d0be0a025a773d019437f58b5ff9dcafb063ece361",
}


def page(n):
    return (n + 8191) // 8192 * 8192


def dense(out_dim, in_dim):
    return out_dim * in_dim // 2 + out_dim * in_dim // 128 * 2 + out_dim * in_dim // 256


@dataclass(frozen=True)
class Layout:
    tokens: int
    embedding: int = 32000 * 2048 * 2
    norm: int = 8192
    q: int = page(dense(128, 4096))
    attn_o: int = page(dense(4096, 2048))
    mlp_g: int = page(dense(11008, 2048))
    mlp_u: int = page(11008 * 1088)
    mlp_d: int = page(11008 * 1088)
    lm_head: int = page(dense(32000, 2048))

    @property
    def head(self):
        return 3 * self.q + 264 * self.tokens

    @property
    def tail(self):
        return self.attn_o + self.norm + self.mlp_g + self.mlp_u + self.mlp_d

    @property
    def layer(self):
        return self.norm + 16 * self.head + self.tail

    @property
    def total(self):
        return self.embedding + 32 * self.layer + self.norm + self.lm_head


def shard_address(manifest, core, offset):
    if not 0 <= offset < manifest["bytes_per_shard"]:
        raise ValueError("Offset outside shard")
    if core == 0:
        return int(manifest["ps_base"], 0) + offset
    if offset < manifest["split_offset"]:
        return int(manifest["pl_cpu_base"], 0) + offset
    return int(manifest["shard1_second_base"], 0) + offset - manifest["split_offset"]


def sha256(path):
    h = hashlib.sha256()
    with path.open("rb") as f:
        while data := f.read(8 << 20):
            h.update(data)
    return h.hexdigest()


def repack(archive, output, manifest):
    old, new = Layout(1024), Layout(manifest["max_tokens"])
    required = dict(model="llama2-7b", num_cores=2, dma_split=[4, 1],
                    memory_topology="ps_only", weight_bits=4, group_size=128, scale_up=4)
    for name, value in required.items():
        if manifest.get(name) != value:
            raise ValueError(f"Unsupported manifest field: {name}")
    if (new.total != manifest["bytes_per_shard"] or new.head != manifest["head_bytes"]
            or new.layer != manifest["layer_bytes"]
            or new.embedding + 16 * new.layer != manifest["split_offset"]):
        raise ValueError("Python layout differs from the built RTL manifest")
    output.mkdir(parents=True, exist_ok=True)
    plan, records = [], []
    with zipfile.ZipFile(archive) as z:
        for core, name in enumerate(("llmps.bin", "llmpl.bin")):
            if z.getinfo("LLAMA_SD/" + name).file_size != old.total:
                raise ValueError(f"Incorrect 1024-token source length: {name}")
            digest = hashlib.sha256()
            weight_digest = hashlib.sha256()
            load_crc = 0
            temporary = output / (name + ".partial")
            with z.open("LLAMA_SD/" + name) as source, temporary.open("wb") as dest:
                def read_exact(length):
                    data = source.read(length)
                    if len(data) != length:
                        raise ValueError("Truncated source shard")
                    digest.update(data)
                    return data

                def copy(length, label, load=True):
                    nonlocal load_crc
                    offset = dest.tell()
                    if offset < manifest["split_offset"] < offset + length:
                        raise ValueError("Static weight span crosses a physical address discontinuity")
                    if load:
                        plan.append((core, offset, length, label))
                    remaining = length
                    while remaining:
                        data = read_exact(min(remaining, 8 << 20))
                        dest.write(data)
                        weight_digest.update(data)
                        if load:
                            load_crc = zlib.crc32(data, load_crc)
                        remaining -= len(data)

                copy(old.embedding, "embedding", load=False)
                for layer in range(32):
                    start = dest.tell()
                    copy(old.norm, f"layer{layer}_attn_norm")
                    for head in range(16):
                        copy(3 * old.q, f"layer{layer}_head{head}_qkv")
                        cache = read_exact(264 * old.tokens)
                        if cache.strip(b"\0"):
                            raise ValueError("Source KV cache is not zero; refuse a used/unknown image")
                        dest.seek(264 * new.tokens, 1)
                    copy(old.tail, f"layer{layer}_tail")
                    if dest.tell() - start != new.layer:
                        raise ValueError("Layer size mismatch")
                    print(f"REPACK core={core} layer={layer} bytes={dest.tell()}", flush=True)
                copy(old.norm + old.lm_head, "final_norm_lm_head")
                if source.read(1) or dest.tell() != new.total:
                    raise ValueError("Shard length mismatch")
            if digest.hexdigest() != SOURCE_SHA256[name]:
                raise ValueError(f"Author SHA-256 mismatch: {name}")
            temporary.replace(output / name)
            records.append(dict(file=name, core=core, source_sha256=digest.hexdigest(),
                                bytes=new.total, static_bytes_sha256=weight_digest.hexdigest(),
                                static_upload_crc32=f"{load_crc:08x}",
                                sha256=sha256(output / name)))
        tokenizer = z.read("LLAMA_SD/tkz.bin")
        if hashlib.sha256(tokenizer).hexdigest() != SOURCE_SHA256["tkz.bin"]:
            raise ValueError("Tokenizer SHA-256 mismatch")
        (output / "tkz.bin").write_bytes(tokenizer)
    with (output / "load_plan.tsv").open("w") as f:
        f.write("# core\tlogical_offset\tbytes\tlabel\n")
        # Load one complete layer of both cores at a time for useful progress.
        for row in sorted(plan, key=lambda row: (row[1], row[0])):
            f.write("\t".join(str(v) for v in row) + "\n")
    record = dict(source=str(archive), source_layout_tokens=1024, hardware=manifest,
                  weight_conversion="none; identical weight bytes, expanded zero KV buffers",
                  embeddings="loaded on demand by the inference runner", shards=records,
                  static_upload_bytes=sum(row[2] for row in plan),
                  tokenizer_sha256=SOURCE_SHA256["tkz.bin"])
    (output / "model_manifest.json").write_text(json.dumps(record, indent=2) + "\n")
    print("MODEL_REPACK_AND_AUTHOR_HASH_PASS", flush=True)


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("archive", type=Path)
    p.add_argument("--manifest", type=Path, required=True)
    p.add_argument("--output", type=Path, required=True)
    args = p.parse_args()
    repack(args.archive, args.output, json.loads(args.manifest.read_text()))


if __name__ == "__main__":
    main()
