# Z19 Qwen3.5-0.8B 16K bitstreams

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
