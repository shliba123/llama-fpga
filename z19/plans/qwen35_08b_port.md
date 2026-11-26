Current checkpoint (2026-11-05): original Qwen3.5-0.8B is running on Z19.
The complete two-core platform closes 200 MHz timing (+0.178 ns setup,
+0.010 ns hold). Actual board prefix1 and prefix3 tests pass every decoder layer
and the full vocabulary head, matching CPU next tokens 846 and 3710. Full blue32 prompt and greedy continuation to EOS pass. This is the exact FP32 correctness path, not final INT4
throughput. The old 0.6B rollback bundle remains preserved. RESUME.md identifies
current jobs, frozen firmware and evidence; optional configuration batching
reduces diagnostic Ethernet overhead without changing the FPGA datapath.

# Qwen3.5-0.8B text decoder port assessment

Date: 2026-11-05. Status: mixed decoder platform integrated; short-prefix board correctness passed, blue32 59-token prompt and greedy continuation to EOS passed; broader coverage pending. See reports/20261104/qwen35_08b/RESUME.md for current evidence.

## Scope and baseline

First target: text-only, batch 1, 1024-token context budget. Keep the validated Qwen3-0.6B DDR4_1600K runtime as the rollback baseline. Vision and MTP are outside the first milestone. Support both Qwen/Qwen3.5-0.8B and RikiyaT/Qwen3.5-0.8B-weight-space-programming through the same new datapath; the latter changes weights, not architecture. Pin revisions and hashes before exporting either model.

## Verified differences

Official config: hidden 1024; MLP 3584; 24 layers, repeating three linear_attention and one full_attention (18/6); vocabulary 248320. Full attention: 8 Q heads, 2 KV heads, head dimension 256, output gate, partial rotary factor 0.25 and theta 10000000. Linear attention: 16 key/value heads, dimension 128, causal depthwise convolution kernel 4, gated delta recurrence.

Local DecoderModelConfig requires headDim == 128 and hardcodes its inverse-square-root scale. QwenLayout and export_qwen3.py assume 28 homogeneous attention layers, expanded KV, and Qwen3 tensor names. These cannot accept the new checkpoint by geometry edits alone.

Reuse candidates: dual HPC memory transport, dense projection engine, residual/MLP arithmetic and control interfaces. Reuse requires checking changed sizes and numerical semantics. Add mixed-layer scheduling and distinct state layouts, causal convolution, gated delta state update, gated normalization, gating nonlinearities, partial RoPE, full-attention output gating and 256-dimensional head support. Audit normalization weight conventions rather than copying Qwen3 norm weights directly.

Reference recurrence uses float32 state and arithmetic. Preserve this in the first implementation; do not apply existing INT8 KV storage to recurrent state. FP32 recurrent state alone is 18*16*128*128*4 = 18874368 bytes (18 MiB), excluding convolution and full-attention KV caches. Treat on-chip residency as a resource-budget decision, not an assumption.

## Execution milestones and acceptance

1. Pin original and edited model/config/tokenizer revisions, weight hashes, reference library versions and prompts. Run software BF16 and FP32 baselines, then FP16 as an explicitly separate experiment. Compare thinking on/off; include blue, arithmetic, Chinese and context-boundary cases. Record token IDs, logits, termination and time. Do not infer edited-model quality from the published math score alone.
2. Implement independent one-token delta recurrence reference and compare against the pinned official implementation. Verify convolution/state initialization, reset, prompt prefill versus incremental decode and multi-token accumulated drift. Capture intermediate layer tensors for golden vectors.
3. Specify new memory map and exporter, separate linear/full-attention state and weights. Add geometry and model-type rejection guards. Test original and edited weights using the same exporter. Begin with sensitive state, norm and gating values retained at reference precision; evaluate INT4 projection error separately.
4. Implement and simulate new datapath pieces, then a complete linear-attention layer and full-attention layer against golden vectors. Parameterize attention scaling/head dimensions and partial RoPE. Validate ready/valid backpressure, reset, state addresses and head boundaries.
5. Integrate mixed-layer instruction scheduling; synthesize and inspect resource usage/timing before replacing a board image. Reuse the verified DDR timing initialization. Validate one layer, full single-token inference, multi-token decode, 1024-token boundary, repeated reset and transfer CRCs in order.
6. Report original-versus-edited answer quality and end-to-end throughput, including prefill and tokens to completion. No throughput promise until weight/state traffic and operator costs have been measured. Long thinking output can outweigh improvements in token/s.

## Sources

- https://huggingface.co/Qwen/Qwen3.5-0.8B/raw/main/config.json
- https://github.com/huggingface/transformers/blob/main/src/transformers/models/qwen3_5/modeling_qwen3_5.py (inspected moving main; pin before implementation)
- https://huggingface.co/RikiyaT/Qwen3.5-0.8B-weight-space-programming
- Local: scala/src/main/scala/cfgGen/DecoderModelConfig.scala, z19/tools/qwen_layout.py, z19/tools/export_qwen3.py
