# Qwen3.5-0.8B RTL port

The released Z19 design runs compact INT4 weights at 200 MHz and supports 16,384 context positions. The FP32 bring-up notes below describe an earlier stage. [Release files](../BITSTREAMS.md) · [Compact INT4 board results](../reports/20261202/qwen35_compact_int4/RESULTS.md)

This directory contains the Qwen3.5 attention RTL and the bring-up patch. The older
Qwen3-0.6B runtime is preserved as a separate rollback bundle.
The original FP32 bring-up used weights expanded exactly to FP32 and a
row-major FP32 weight ABI. The modules and tests described below cover
that bring-up. Original revision:
`2fc06364715b967f1860aea9cf38778875588b17`.

Stage a complete RTL directory from the repository root. Use a new output directory for each design.

```sh
python3 z19/vivado/qwen35_native16k/prepare.py --compact-int4 /tmp/qwen35-16k
python3 z19/vivado/qwen35_native16k/prepare.py --bringup-rtl /tmp/qwen35-bringup
```

The first command stages the current 16K project. The second recreates the bring-up sources from
commit `3957e97` in `/tmp/qwen35-bringup/rtl/`. Both use the [shared RTL](../reports/20261105/qwen35_int4/source_018)
and the attention modules here. The [bring-up patch](bringup.patch) preserves the earlier DDR
address mapping, image identity and diagnostics.

## Connected modules

- `QwenDecoderLayerPair`: two logical AXI memory masters, input RMSNorm,
  native two-core attention shards, tagged partial-result join and residual,
  post-attention RMSNorm, MLP and final residual. Supports a selected linear or
  full-attention decoder layer. The host schedules all 24 layers. Actual board prefix1 and prefix3
  tests pass all layers plus the full vocabulary head; longer-context validation
  is tracked in the current report.
- `QwenProjectedLinear8`: DDR QKV/Z/A/B projections, eight-head linear attention
  with recurrent/convolution context load/save, and output-projection partial.
- `QwenProjectedFull4`: DDR Q/gate/K/V projections, four Q heads sharing one KV
  head, Q/K RMSNorm, partial RoPE64 of head256, FP32 DDR KV history, stable
  softmax, V weighted sum, sigmoid gate and output-projection partial.
- `QwenMlpShardFp32`: 1024→1792 gate/up projections, SiLU(gate)*up, 1792→1024
  down projection. Both cores' down-projection partials must be summed.
- `QwenDenseDmaFp32` / `QwenDenseFp32x4`: exact-weight FP32 reference GEMV,
  four weights per 128-bit beat, full-range accumulators, ordered output FIFO.
- `QwenLinearLayer8`: 48KiB convolution-context DMA plus eight 64KiB recurrent
  head transactions. `QwenLinearAttentionCore` remains configurable for 8 or16
  heads. Linear attention output before projection has128 values per head.
- `QwenFullAttentionLayer4`, `QwenFullAttentionCached4`,
  `QwenFullAttentionGated4`, `QwenFullAttentionCore4`: successively compose
  Q/K preparation, DDR cache, sigmoid output gate, and score/softmax/value kernels.
- `QwenKvCacheFp32`: append one256-element vector or read vectors0..position.
  K and V use distinct arenas; the caller owns the valid position and sequence.
- `QwenResidualReduceFp32`: `(core0_partial+core1_partial)+residual` for an
  aligned input tuple. The layer-pair controller supplies the tagged join.

## Arithmetic and state rules

Use ordinary RMSNorm effective gamma=`1+checkpoint_weight`; linear gated RMS
uses raw gamma. Linear delta state remainsFP32. Q/K L2 normalization, decay and
beta follow the original recurrence. Qwen3.5 full attention uses native GQA,
head256, partial rotary64 and output gating; do not reuse Qwen3 head128 layouts.

The old `fp32acc22` configuration truncates small squared values and failed an
actual gated-norm fixture. Use the separately generated `qwen_fp32norm_acc`
(INPUT_MSB127, ACCUM_MSB138, LSB-149, fixed Add, actual latency40) for new
normalization/dot/GEMV kernels. `qwen_fp32log` is also a new isolated IP.
Do not modify old0.6B project IPs in place. Historical failed IP attempts and
precision evidence are preserved in the report directory.

All current arithmetic is single-clock200MHz. Input/output streams support
backpressure. Start is accepted only with `start_ready`; callers must load all
required weights/constants/input vectors first. Memories are not initialized
by reset. At a new sequence, linear attention requires `clear_state`; full
attention starts with token position0 and ignores later cached entries.

Reset of an AXI master requires a quiescent interface or coordinated fabric
reset. Arithmetic-only pipelines drain stale non-resettable IP results.
On a DMA failure, a command drains the active transaction group and reports
`done && error`; prior writes and outputs are provisional. Invalidate the
sequence/reload inputs rather than treating a failed command as atomic.

State layout ABI3 defaults to FP32 KV and uses 23,183,360 bytes per core at1024
positions, excluding weights/scratch. Offsets are relative, not board physical
addresses. The exact-FP32 reference weight plan is 1,504,905,216 bytes per core;
its ABI v2 uses 256-byte alignment. Recurrent state bases are 64KiB aligned;
full-attention KV arenas each reserve 1024 positions. Old weight ABI1 and state
ABI2 are incompatible with the current DMA alignment guards. The manifest is
not the old INT4 hardware load format. The validated platform
has8GiB PS DDR, core0 viaHP0–HP3 and core1 viaHPC0/HPC1; these new logical AXI
masters are not yet connected to that platform routing.

## Evidence and remaining work

Current status, frozen remote source directories, vendor tests and routed timing
are recorded in `../reports/20261104/qwen35_08b/RESUME.md` and `status.json`.
Projected linear/full attention and MLP have real-weight two-shard functional
tests. Actual vendor IP tests cover the composed full-attention layer, earlier
composed linear core, GEMV and individual arithmetic kernels. Some wrappers
have separate OOC routed200MHz checks; those are not whole-platform closure.

The C++ arithmetic models preserve FP32 primitive latency/ready-valid behavior;
wide accumulation uses a double surrogate and latency22, while actual vendor
IP latency40 is checked separately. Invalid cycles do not call arithmetic DPI.
Never infer vendor denormal behavior or timing from surrogate tests alone.

The complete 24-layer chain and final vocabulary top1 pass for three chat-prefix
 tokens using original weights and actual RTL intermediate vectors. The hidden
RAM repair is bitexact in this replay and closes standalone200MHz at+.166ns.
Full blue32 prompt simulation remains running. This is not board validation.

PS control and six physicalHP/HPC masters are integrated in QwenPlatform.v;
see QWEN35_HOST_ABI.md. AXI-Lite-driven trained linear/fullattention layers,
DDRfault/recovery andfullvocab head pass. The generatedresetIP passesvendor
assert/deassert tests after explicit active-highauxreset repair. EntirePS+PL
place/route is running; programming is gated on its final timing andbitstream.

Remaining: full-blue32 validation, complete routed platform image,
board correctness and throughput, then INT4-path adaptation/evaluation and only
then a separate edited-weight comparison. Preserve the validated0.6B rollback
bundle and DDR4_1600K initialization.
