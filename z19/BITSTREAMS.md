# Z19 Qwen3.5-0.8B 16K bitstreams

Download the bitstreams, the compact weight archive and `SHA256SUMS` from the [Z19 release](https://github.com/shliba123/llama-fpga/releases/tag/z19-qwen35-0.8b-16k-compact-int4). Image `0x51333566` is the board-tested compact INT4 version.

Each release attachment is named `qwen35-z19-<image ID>.bit.gz`. Use the firmware and plan for the same image. The four build manifests record SHA-256 for the uncompressed bitstream and firmware used on the board. Commit `9942937` preserves the JTAG firmware source from before the cleanup.

- `0x51333563` runs the original 16K block80 design. [Manifest](reports/20261125/qwen35_16k/physical/build_complete.json) · [A53 firmware](reports/20261125/qwen35_16k/physical/runner/network_loader.elf) · [Plan](reports/20261125/qwen35_16k/plan.bin)
- `0x51333564` adds K/V prefetch. [Manifest](reports/20261202/qwen35_performance/physical/candidate/build_complete.json) · [A53 firmware](reports/20261202/qwen35_performance/physical/candidate/network_loader.elf.gz) · [Plan](reports/20261125/qwen35_16k/plan.bin)
- `0x51333565` adds linear-state prefetch to K/V prefetch. [Manifest](reports/20261202/qwen35_performance/physical/state/build_complete.json) · [A53 firmware](reports/20261202/qwen35_performance/physical/state/network_loader.elf.gz) · [Plan](reports/20261125/qwen35_16k/plan.bin)
- `0x51333566` uses compact INT4 weights and includes both prefetch changes. [Manifest](reports/20261202/qwen35_compact_int4/physical/compact/build_complete.json) · [A53 firmware](reports/20261202/qwen35_compact_int4/physical/compact/network_loader.elf.gz) · [Compact plan](reports/20261202/qwen35_compact_int4/plan.bin)

Place the four compressed files in `z19/release-assets/`, or pass their directory with `--assets`. From the repository root, verify the uncompressed images, their matching firmware and the archived Vivado reports.

```sh
python3 z19/reports/20261202/qwen35_performance/score_builds.py --assets /path/to/qwen35-z19-16k
```

To extract the compact image for programming, run the following command in the attachment directory.

```sh
gzip -dc qwen35-z19-0x51333566.bit.gz > qwen35_native64_16k.bit
```

## Compact weights

The weight archive contains both FPGA shards, their manifest, the matching 16K runtime plan and the model notices. It expands into a `weights/` directory. From the repository root, set `ASSETS` to the download directory and `OUT` to a new output directory. The commands verify the downloaded files, check the digest of each unpacked shard and regenerate the binary plan.

```sh
(cd "$ASSETS" && sha256sum -c SHA256SUMS)
mkdir -p "$OUT"
tar -xzf "$ASSETS/qwen35-z19-0x51333566-weights.tar.gz" -C "$OUT"
python3 z19/tools/qwen35_runtime_plan.py --weights "$OUT/weights" --context 16384 --output "$OUT/rebuilt-plan"
cmp "$OUT/weights/plan.bin" "$OUT/rebuilt-plan/plan.bin"
```

The compact shards use the published MIT weight edit at revision `d1671a178705bcab7644806d23c535517f35723b`. [Source checkpoint](https://huggingface.co/RikiyaT/Qwen3.5-0.8B-weight-space-programming/tree/d1671a178705bcab7644806d23c535517f35723b) · [Quantization and board comparison](reports/20261105/qwen35_int4/nov24_astra/RESULTS.md)
