## Nov 25 — 16K context for the native Qwen3.5 INT4 image

The replacement Z19 is serving the MIT Astra-edited Qwen3.5-0.8B W4A16 on the 200 MHz native 16K image `0x51333563` at `127.0.0.1:19019` on monkey. A single 16,384-token input produced software token 256 in 9,208.04 seconds. A direct firmware request with 16,385 inputs was rejected. Independent JTAG readback confirmed position 16,383 and 24 K/V vectors with maximum relative L2 error 0.04301%. The three reasoning answers were 1048, 60 and 162. All 4,280 generated board tokens exactly matched the edited INT4 software. Aggregate reasoning decode was 5.59 token/s and three blue32 runs averaged 7.12 token/s over nine decode intervals. Original INT4 weights on CPU exhausted the same 16K budget on all three problems. Board, firmware and software evidence are in `~/qwen35_z19_nov20/nov25_qwen35_ctx16k_de1eb8cfa011/qualification` on monkey and the local report. [16K report and binaries](../../20261125/qwen35_16k/RESULTS.md) · [Board measurements](../../20261125/qwen35_16k/physical/qualification/board_summary.json) · [Resident service recheck](../../20261125/qwen35_16k/physical/qualification/service_recheck.json)

## Nov 24 — MIT Astra-edited Qwen3.5-0.8B on the replacement Z19

The replacement board is serving the published MIT edit in W4A16 at `127.0.0.1:19019` on monkey. The complete reconstructed BF16 checkpoint matches the author's Hugging Face SHA-256. The four affected DDR regions matched their original hashes before loading and the edited hashes in two reads after loading. Both INT4 versions scored 5/14 on Chinese answer content and 3/14 with exact formatting. Short-context decode measured 7.0832 token/s for the base model and 7.0838 for the edit. All 1,287 non-thinking tokens and all 2,937 thinking tokens from the edited FPGA matched the corresponding software INT4 tokens. Both board variants reached the 1024-position limit on all three thinking problems. The final blue32 probe returned 4. Full checkpoints, exported shards and reversible weight changes are in `/home/monkey/qwen35_z19_nov20/nov24_astra_001`. [Results](nov24_astra/RESULTS.md) · [Paired measurements](nov24_astra/comparison.json) · [Resident service check](nov24_astra/resident.json)

## Nov 24 — replacement Z19, native x64 DDR

The replacement board passed both independent PS DMA trials using the original Qwen3.5-0.8B INT4 weights at 600 MHz x64. Four-channel DMA read the two complete test windows 32 times, totaling 256 MiB with zero errors. The same run on the previous board failed on 7–8 of 128 pages per training. The replacement matched all 1024 Vivado first-layer reference words and both full 518,533,120-byte memory scans. Five inference cases matched all 45 output tokens. Four runs of blue32 returned the expected answer. The 40 decode intervals took 5.556354 seconds, or 7.19897 token/s, compared with 2.84754 token/s on the old board at x16. The base model used the x64 service on monkey at `127.0.0.1:19019` during qualification. [Replacement board measurements](nov24_replacement/RESULTS.md) · [Previous board measurements](nov24_ddr/RESULTS.md) · [Verified board throughput](nov24_replacement/full/host_verification.json)

## Nov 22 evening — native x64 DDR

Fourteen clock, address, chip-select and frequency configurations on the Z19 failed full-width qualification. The independent PS DMA returned 1,891 incorrect bytes in the frozen copies across these comparisons, all on the two byte lanes wired to U5. At 1066.7 MHz, CL15/CWL11/2T, one-channel DMA passed 8 MiB and four-channel DMA failed 13 of 16 calls. The historical 0.6B 800 MHz image failed PHY training with the factory PL image. The independent test now rejects incomplete training and high error bits before touching external DDR. The evidence includes setup/hold hypotheses, raw copies, the original Micron-device mapping and PS supply measurements. [Measurements and fault report](nov22_repair/RESULTS.md)

Two additional 600 MHz reference trainings failed 32/32 and 31/32 four-channel DMA calls. In the former, 126 faulty burst observations contained the eight U5 halfwords of a different, uniquely identifiable seeded address. In the latter, 92 on-chip ADC samples bracketed by an active hardware DMA channel coincided with outstanding DDRC reads. Bank 504 I/O measured 1.1982–1.2008 V and the DDR PLL rail measured 1.7793–1.7834 V. Both model scratch windows and the original ADC configuration were restored. The factory PL and native x64 reference PS remain loaded. [DMA evidence](nov22_repair/independent_memory/evidence/native64_clock_margin/physical_comparison.json)

## Nov 22 — Independent PS DMA and the parallel x64 model on the Z19

The deployed parallel packed writer asserted WVALID only after accepting physical AW. A legal receiver that waits to see WVALID before accepting AW reproduced a deadlock on its first write. The corrected source `0x51333554` passed 2,400 randomized requests with data-first, address-first and simultaneous transfers, 227,767 physical beats and 761 page splits. The new full-model build uses a receiver that requires WVALID before accepting AW. The generated bitstream closed timing at 200 MHz with WNS 0.000 ns, WHS +0.010 ns and zero failing endpoints. All 441,183 routable nets completed. Its SHA-256 starts with `b21b8ed15eee3ddc`. The packed image uses six payload bytes per 64-bit word. [Bitstream signoff](nov22_repair/parallel48/axi_write/implementation/bitstream_signoff.json) [Reproduced stall](nov22_repair/parallel48/axi_write/board53.log) · [Differential regression](nov22_repair/parallel48/axi_write/fixed.log) · [Source and timing plan](nov22_repair/parallel48/axi_write/timing.md)

The factory FPGA image and AMD PS GDMA driver reproduced the read error with only one DMA channel. The CPU configured the transfer and checked an on-chip copy. At 600 MHz x16, all 104 MiB matched. At 600 MHz x64, 10 of 16 single-channel groups returned incorrect data. Of 17,544 incorrect bytes in completed faulty copies, 8,740 were at offset 2 and 8,804 at offset 3 within each 64-bit word. Seventy-nine captured eight-halfword sequences matched a unique address in the two original weight shards, including five with address XOR `0x1000` and four with XOR `0x1080`. [Paired physical DMA results](nov22_repair/independent_memory/evidence/gdma/results.json) · [Frozen data and original-weight search](nov22_repair/independent_memory/evidence/gdma/paired64/frozen_sources.json)

The parallel x64 bitstream `0x51333553` was loaded on the Z19. At four beats, both 662-block model checks passed and the shortest prompt returned the expected token 846 in 1.091455 s. Arithmetic prefill then stopped at zero-based position 5, layer 7. An independent sixteen-beat first-layer trial stopped at launch seven. The second sixteen-beat full-model load also passed two 662-block scans and all six debugger samples. Its first input token stopped in layer 0 with core-0 status `0x00040010` (bad group header before and after the input FIFO), before any output. Three DDRC snapshots reported `PSTAT=0x1a`. [Sixteen-beat full-model stall](nov22_repair/parallel48/evidence/board002/server_out/first_runner_error.txt) · [DDR status](nov22_repair/parallel48/evidence/board002/failed_status.log). The source-53 four-token 100-cycle-latency simulations reached 0.591 and 1.525 token/s at four and sixteen beats. [Physical prefix](nov22_repair/parallel48/evidence/board001/cap4/board_cases/prefix1.json) · [Arithmetic failure](nov22_repair/parallel48/evidence/board001/server_out/first_runner_error.txt) · [Sixteen-beat first layer](nov22_repair/parallel48/evidence/first_layer/cap16/layer.log) · [Simulation cycles](nov22_repair/parallel48/evidence/latency100/rates.json)

With the independent PS DMA source limited to one outstanding read and a single channel, the first 16 KiB copy on x64 contained 47 incorrect bytes in offsets 2 and 3. The next transfer timed out with DDRC port 5 still reading. The same ELF completed all 120 MiB on x16, including one and four channels at both outstanding limits. In separate logic simulations, the old writer stalled on the real model using a direct receiver that waits for write data. The actual vendor IP netlists for both physical write-port register slices accepted the address early, so both writers completed the same isolated transfer. [DMA issue limits](nov22_repair/independent_memory/evidence/gdma_issue/results.json) · [Actual vendor slices](nov22_repair/parallel48/axi_write/vendor_slices/results.json)

At 16:20 the source-53 fallback finished in `restore_x16_myDMUtXM`. The fresh 498-block upload and retention check passed. All five prompts matched, and four blue32 submissions returned the reference IDs. Forty post-first-token intervals took 14.05534 s for 2.84589 token/s. [Restored service measurements](nov22_repair/native16_after_parallel53/board_cases/decode_summary.json). At 17:07 the x16 service released the cable for original-format x64 testing. The packed source-54 bitstream was archived. All five full-width DDR address-delay settings reproduced errors with the independent PS DMA. At the user's request the active hardware tests stopped at 17:21, during the sparse first-layer preload. The full-model workload never started. The helper and its children were terminated after recording `nov22_native64_original_full_002/USER_STOP.json`. No board jobs are queued. An offline byte-by-byte audit also found the same three historical Qwen3-0.6B weight-byte errors in both November 4 captures, at DQ byte lanes 2, 2 and 3, with zero inference submissions. The checked DDR initialization fields and the independent hardware evidence are in the [DDR fault report](nov22_repair/RESULTS.md) and [cross-model audit](nov22_repair/independent_memory/evidence/native64_address_phase/cross_model_audit.json).

## Nov 22 — Independent A53 code on resident native x64 weights

The November 22 native-x16 recheck on the Z19 passed both 498-block model scans and all five prompts. Forty decode intervals took 14.0472 s, giving 2.84754 token/s. All four physical blue32 submissions on this preload returned IDs `[19, 248046, 198, 248044]`, including the standalone recovery submission. [Measured full-model baseline](nov22_repair/native16_recheck/board_cases/decode_summary.json) · [Final repeat](nov22_repair/native16_recheck/blue32_repeat/run3.json)

The two 498-block scans of 518,533,120 bytes each matched with zero retries. With that training retained, unmodified memtester 4.7.1 compared two 64 KiB resident pages against OCM on A53 core 0, 32 times each, with zero errors. Four CPUs then read the first page concurrently. Cores 2 and 3 reported one and three unequal comparisons respectively before any core finished its first pass. The library rereads both operands when reporting a mismatch. At each core’s first failing word the rereads matched the golden file. The controller had an outstanding port-1 read at the 45-second timeout. The Qwen engine was idle. This native attempt ended before inference. [Native physical control](nov22_repair/independent_memory/evidence/resident/results.json) · [Two whole-image scans](nov22_repair/independent_memory/evidence/resident/load.log)

The manufacturer FPGA image independently reproduced errors without Qwen logic. At its default x64 rate, vendor CPU pattern checks failed, and two consecutive JTAG reads of the same CPU-written increment contained 751 and 1,622 wrong bytes, exclusively in byte lanes 2 and 3. At 600 MHz x64 the standard AMD and memtester patterns and 32 MiB of single-CPU weight compares all passed. Four cores reported 311 unequal words on the first 64 KiB page (63 of 64 passes), then stalled reading the second. At 600 MHz x16 all tests, 32 MiB single-core and 128 MiB four-core weight compares, all JTAG comparisons and both scratch restorations passed. All physical results are archived locally. [Manufacturer x64](nov22_repair/independent_memory/evidence/factory64/results.json) · [600 MHz x64](nov22_repair/independent_memory/evidence/paired64/results.json) · [600 MHz x16](nov22_repair/independent_memory/evidence/paired16/results.json)

On a fresh manufacturer-image 600 MHz x64 boot, each of the four A53 cores read the same 64 KiB page correctly in 16 sequential passes. Hardware execution breakpoints in the unmodified memtester binary then captured the original unequal operands during simultaneous reads. At three physical addresses the external loads were wrong in byte lanes 2 and/or 3 and all OCM operands matched the host file. An OCM bit injection independently checked instruction location, register selection and lane decoding. The two separately tested DDRC scheduling-bit changes still produced bad concurrent reads. [Original operands](nov22_repair/independent_memory/evidence/operands/results.json) · [Scheduling changes](nov22_repair/independent_memory/evidence/scheduling/comparison.json)

An A–B–A address-tag experiment on one x64 training captured 35 unequal CPU loads. Sixteen faulty halfwords matched the unique tag 128 bytes away, and 19 matched the distinct range tag assigned to `0x29680000–0x2969ffff`. The other six bytes and the OCM references stayed exact. The real controller address map assigns byte-address bit 7 to column A3 and bit 19 to row A3. Individually programmable A3 delays 24 and 48 passed a short two-region test, then both failed the separate, longer real-weight controls. [Original address tags](nov22_repair/independent_memory/evidence/address_tags/same_training/results.json) · [Four delay settings](nov22_repair/independent_memory/evidence/a3_delay/results.json) · [Real-weight results](nov22_repair/independent_memory/evidence/a3_delay/full/results.json)

Four physical copies of each real weight word along address bits 7 and 19 were compared with an equal-capacity layout using bits 8 and 18. On separate 600 MHz native-x64 trainings, each layout passed 32 MiB of single-core comparisons. During 12 MiB of completed four-core comparisons, the targeted layout reported 26 unequal words and the control 964. Both then stalled reading the fourth 64 KiB page at `0x29630000`, DDRC port 1 pending. Neither layout qualified for inference. A separate x16 four-core CRC recheck completed 1 GiB. [Mirrored weight controls](nov22_repair/independent_memory/evidence/mirrored_weights/results.json) · [x16 four-core check](nov22_repair/independent_memory/evidence/x16_quad/run.log)

## Nov 22 — Low-address packed x64 passes all five prompts and three blue32 runs

The identical routed native scale-copy image `0x51333543`, sparse input bytes and 2,196 bus writes completed the physical first layer under x16. All 1,024 output words matched the Vivado reference; the seventh launch completed in 12 ms. That same launch had stalled on the x64 PS profile. [Same-image x16 control](nov22_repair/scale_copy/evidence/native_layer/copy_board_x16/numeric_comparison.json)

Both native64 error sets captured on this board were replayed through the entire 59-token blue32 request. The original-format C/RTL runs returned no tokens. The copied-scale C/RTL runs returned all four reference IDs in both cases. The separate native64 physical tests have already reproduced an invalid group header on the copied-scale bit. The full-board run is in `nov22_scale_copy_board_001` on monkey. [Four host replays](nov22_repair/scale_copy/evidence/capture_blue32/results.json)

The signed native43 bit was programmed on this Z19. The second original-format control and the first copied-scale control each passed both 14,942,208-byte debugger scans and both A53 norm checks. Both timed out on the seventh launch. Original-format ingress header flags were set on both compute cores, copied-format ingress on core 0 only. The copies rule out a complete fix from relocating just the scales. An independent four-token decode timing run with source43 RTL measured 13.892 token/s with always-available memory, 11.300 with aggregate transfers capped at 9.6 GB/s, and 8.781 with the existing random-backpressure 100-cycle memory model. Physical post-first-token speed for this native image still requires a successful board decode. [Native43 board state](nov22_repair/scale_copy/evidence/native_layer/copy_board_001/audit.json) · [Simulated decode rates](nov22_repair/scale_copy/evidence/decode_timing/measure.log)

On the physical Z19 the low-address cap-4 packed image passed two 662-block scans, six independent DAP samples, the five-prompt suite, and all three submissions of blue32. Each blue32 produced `[19,248046,198,248044]`. Time to first token was 123.154–123.155 s and subsequent decoding was 0.3326 token/s. All 32 Chinese IDs matched. Across 40 post-first-token intervals the suite achieved 0.333010 token/s. The high-address and low-address trials used separate DDR trainings. [Physical results](nov22_repair/packed48/low_cap4/board_cases/decode_summary.json) · [Completed repeat qualification](nov22_repair/packed48/low_cap4/board_workflow.log)

## Nov 22 — Five real prompts on high-address packed x64 and repeat timeout

The native x64 scale-copy candidate 0x51333543 closed at 200 MHz with WNS 0.000 ns, WHS +0.003 ns and zero failing endpoints. The signed bitstream and matching CPU executable are saved locally. On the raw native first-layer board control, both 14,942,208-byte pre-inference reads matched, then hardware returned error status 0x0e at launch 7. Both native RTL variants passed the same sparse-only 228-page memory and 2,196-command replay and correctly rejected a removed page. The low-aperture packed board controls matched the Vivado reference in all 1,024 outputs at caps 1, 4 and 16. [Native bitstream signoff](nov22_repair/scale_copy/evidence/implementation/bitstream_signoff.json) · [Raw native board log](nov22_repair/scale_copy/evidence/native_layer/raw_board/layer.log) · [Low-aperture first layer](nov22_repair/first_layer_board/low_aperture/results.json)

On the physical Z19, source017 at logical burst cap 4 passed both 662-block A53 scans and six independent DAP samples of the packed weights and state. It then produced all reference IDs on prefix1, arithmetic, blue8, blue32 and the 32-token Chinese output. Blue32 produced 19,248046,198,248044 after 123.691 s to first token. Across the suite, 40 subsequent token intervals totaled 120.680 s, or 0.331455 token/s. Each 64-bit DDR word carries six payload bytes in this configuration. The next submission of the same blue32 prompt stalled at zero-based input position 53, decoder layer 2, before its first output. The three-repeat qualification failed. Three status snapshots show AFI0 read activity and DDR port 2 pending. A prior cap-16 stall had AFI1 read activity. Physical native-width first-layer and low-aperture controls are the next comparisons in the same-board run. [Five board results](nov22_repair/packed48/high_cap4/board_cases/decode_summary.json) · [Runner state](nov22_repair/packed48/high_cap4/server_out/first_runner_error.txt) · [Controller snapshots](nov22_repair/packed48/high_cap4/after_failure/status.log)

## Nov 22 — Physical first-layer results and corrected A53 scanner

The real source017 packed first layer completed at burst caps 1, 4 and 16. All 1,024 FP32 words matched an independent full-sized Verilator replay using the actual Vivado 2024.1 FPO configuration at each cap. A separate A53 SHA-256 padding defect was fixed after a halfword store to its odd OCM stack address was captured. The corrected scanner completed its initial pass on 662 chunks. The ongoing full workload is on monkey in `~/qwen35_z19_nov20/nov22_packed_high_inference_002`. The independently implemented native scale-copy image builds under `nov22_native_scale_copy_001`. [Board runs, disassembly and model comparisons](nov22_repair/RESULTS.md)

The five-prompt CPU replay now covers four fixed native-x64 failure captures. Restoring only the INT4 group scales recovered all five reference sequences in all four captures. The two later captures preserved blue32 but altered Chinese generation at output token 21. The follow-up board worker is `nov22_factory_pair_001/follow_high002_v2.log` on monkey. It preserves a passing service, or records a failed runner before the independent original-native first layer and the low-aperture packed workload. [Recovery of all five prompts](nov22_repair/par12/clean_model/suite_scale_ablation.json) · [Later fault samples](nov22_repair/par12/clean_model/suite_retention_ablation.json)

## Nov 22 — Z19 schematic and DDR timing audit

The second native x64 DAP pass failed at chunk 417. The first read of this 1 MiB had matched the pinned shard. A later read had 150 wrong bytes, then four consecutive reads had the same 213 wrong bytes in lanes 2 and 3. A rewrite restored the source SHA twice. A subsequent read-only A53 scan failed on a different block. The software blue32 replay of each of these two later layer-14 captures still answers 4. The earlier layer-15 captures do change or invalidate the answer. In C/RTL, the first-token reference is now recovered with both earlier captures by the same-size scale-copy image `0x51333543`. The paired-row loader repair also passed an on-board injection and independent readback. The independent HP1/HPC1 probe completed all 176 transactions, including the original stalled address. Work on monkey is under `nov22_{native_scale_copy,independent_ports,first_layer_matrix}_001`. [Board measurements and simulation evidence](nov22_repair/RESULTS.md)

Pinned GPTQ W4A16 software blue32 replay isolated the numerically consequential data. The 16 originally misread words yield `!!!\n`; the single corrupted group scale alone yields the same wrong answer. Two DAP snapshots include a different group scale that became NaN. Keeping original scales with all other captured byte errors present restores `4\n` in both cases. [Software ablations](nov22_repair/par12/clean_model/blue32_scale_ablation.json) · [Register and memory evidence](nov22_repair/RESULTS.md)

Two x64 DDR bursts had their unique complete U5 halfword streams appear one physical DRAM row earlier, in bank 3 and bank 1 respectively. All six other byte lanes in both destination bursts matched the local source. In the same training, the independent DAP seed pass finished all 498 blocks (518,533,120 bytes), rewriting four chunks. The row-aware loader passed a host replay against the actual captures. On monkey the persistent native workload directory is `~/qwen35_z19_nov20/nov22_par12_001_word_repair_003`. [Live register mapping and source fingerprints](nov22_repair/par12/clean_model/row_alias.json) · [Loader regression](nov22_repair/par12/clean_model/row_replay_host.log) · [Board evidence](nov22_repair/RESULTS.md)

The Z19 development-board drawing places DQ[31:16] at U5. The manufacturer XSA uses a 2400 MT/s CL16 setting reserved for the fitted speed grade. The corrected factory CL17 and 600 MHz tFAW profiles have both been tested on the board. U5 recorded a command/address parity error in its on-chip DDR4 error log. Two native x64 profiles also corrupted original INT4 weight reads with the PL idle. See the [board measurements and model results](nov22_repair/RESULTS.md) and the [source and register audit](nov22_config_audit.md).

Both packed x64 readback passes completed over 520,323,072 logical bytes and 662 transfers each. The real source017 / ELF29 run then timed out in the first decoder layer before generating a token. On monkey the captured state is in `~/qwen35_z19_nov20/nov22_packed_stall_001`. It identifies M5/HPC1 after 14 of 16 beats, with an empty receiver and 12 exact bytes from the last delivered beat at `0x8a6ad9f70`. The same prefix generated token 846 in the combined C and full-vocabulary RTL simulation. The isolated first-layer replay is in `nov22_packed_layer0_001` and the HP1/HPC1 burst probe in `nov22_read_probe_001`. [Board transfers](nov22_repair/packed48/load.log) · [Captured read](nov22_repair/packed48/stall/burst_result.json)

The native x64 workload in `nov22_par12_001_word_repair_003` uploaded all 498 original blocks after correcting sixteen aligned words. A53 then reported a mismatch during the read-only sweep. With all four processors stopped, the independent DAP read also found the same cleared bit at physical address `0x2967c68a`, plus two other incorrect bits in the same 1 MiB chunk. The direct rewrite restored the exact source SHA-256. The full independent sweep is logged in `raw_dap.log` in that run directory. The physically relocated packed model candidate is in `nov22_packed_ps_aperture_001`. [Native A53 run](nov22_repair/par12/clean_model/load.log) · [Independent DAP byte differences](nov22_repair/par12/clean_model/observed_dap/29600000_ea722c6f0d7f2e6c.json) · [Post-write readback](nov22_repair/par12/clean_model/observed_dap/29600000_076bf3ebda3144f9.json)

## Nov 21 — Same-board access-width matrix

The same OCM program tested four CPU load widths and swapped data on both native64 and native16. External DDR had 23,220 bad word comparisons on native64, all confined to byte 2 or 3, with zero on native16. OCM was clean on both. See [results](nov21_width/RESULTS.md). Inference restoration directory on monkey is qwen35_z19_nov20/restore_x16_jArw3S3G.

## Full ALINX factory image and standalone CPU memory control

Original vendor bitstream plus the complete unmodified vendor PS initialization reproduced the native64 lane 2/3 failure with all inference software removed. The same OCM CPU executable reported 32,506 incorrect reads on native64 and zero on native16 over 64 MiB each. See [independent hardware controls](nov20_resume/wide64/factory_standalone/result.md). The final restoration is in monkey:qwen35_z19_nov20/restore_x16_aUdogL8J.

## 2026-11-20 21:21 CST — Native64 real-weight reads still fail on Z19

The 600 MHz x64 low-address control, read/write DBI, relaxed row timings, increased training repeats and page-close trials failed physical data integrity. DBI passed the entire upload but failed independent retention. The failing 16 data bits were reproduced with the PL idle. The ALINX factory XSA DDR setup also failed with all four CPUs halted. Two independent debugger reads of the same 1 MiB gave 1,966 and 4,954 wrong bytes, limited to lanes 2 and 3, which connect to U5 on the Z19 development-board schematic. Native16 was restored, both full passes and hardware blue32 verified, in monkey:qwen35_z19_nov20/restore_x16_NhSYFD3W. See [wide64 results](nov20_resume/wide64/RESULTS.md).

## 2026-11-20 20:23 CST — Qwen3.5-0.8B INT4 verified on physical Z19

Verified source018 native DDR4 x16 at 600 MHz, PL at 200 MHz, both physical weight/state windows preloaded and read back. The PL-only reload succeeded; identity 0x51333533. In nov20_resume/native16, the validated bitstream is repair_001/qwen35_native16_018.bit (SHA256 c9be62358bcd5f992592a9af37cbd81ebcc75cd66068104a723e9d9460b5297a), the board firmware is runner030/network_loader.elf (SHA256 274f773bd760b6019c0b2e4e36ed8ab68a083bd7f2511917df69004aaf8f1fbd), and platform/server33.tcl is the verified command server. Timing on 730,794 endpoints met setup/hold with WNS/WHS 0.000 ns at report precision; zero blocking DRCs. The first launcher polled the mailbox only once after 500 ms. A verified fresh startup needed 556 ms. Both the server and its generator now clear the signature with CPU0 halted, then wait for both ready words with a bounded timeout.

All five physical cases (prefix1, arithmetic, blue8, blue32, Chinese) matched the pinned reference IDs using the board-resident runner. Blue32 generated 19,248046,198,248044 (decoded “4” plus newline, ending in EOS) on three independent prompt submissions, with the real original raw INT4 banks resident throughout. First-token latency for its 59-token input was 15.289–15.291 s, subsequent decode 2.833–2.834 token/s. Across the five-case suite, 40 post-first-token intervals totaled 14.0571 s, giving 2.8455 token/s. Model loading and prompt processing are excluded from this decode rate. Chinese case reached its requested 32 generated tokens. See board_cases_033/decode_summary.json and blue32_repeat/run{2,3}.json. Physical proof is distinct from the long-prompt RTL simulation in runner_cosim/blue32.log.

Current server is live on monkey at loopback port 19019. A PS reset or board power loss invalidates the DDR preload. For a new cold boot use the native x16 control and checker on monkey (~/qwen35_z19_nov20/x16_control/run.sh from that directory); after all-word retention passes, the reviewed reload33.tcl takes the bitstream and SHA above and preserves the preload. Start the verified server33.tcl, then use generate33.py with the existing runtime_plan_int4_001/plan.bin. All operational artifacts remain in ~/qwen35_z19_nov20/model_native16. The 64-bit DDR lane fault remains unresolved in the original wide configuration. This successful qualification applies to native x16.

## 2026-11-20 20:12 CST — full blue32 C runner + RTL passes, timing repair active

Using real INT4 weights and all 59 prompt token IDs, the source030 C scheduler and source018 full-platform RTL generated the four expected IDs 19, 248046, 198, 248044 and EOS. The original model tokenizer decodes the answer as 4 followed by a newline. See nov20_resume/native16/runner_cosim/blue32.log. No golden hidden states fed to this test.

Original source018 route had WNS -0.187 ns. Post-route optimization left WNS -0.017 ns, TNS -0.247 ns across 23 setup endpoints, and WHS 0.000 ns. Bit generation stopped. New checkpoint-based job on monkey in ~/qwen35_z19_nov20/model_native16/repair_001; qualification.log and repair.stdout, plus fallback_watch.log if still outside timing. No new constraint, clock or RTL changes. At 20:04 physical board read-only preflight still confirmed idle Z19, zero DDR transactions pending, checker seq 0x3e58, all CPUs halted. Real token/throughput await PL-only reload.

## 2026-11-20 17:04 CST — native16 platform implementation underway

Vivado completed source018 synthesis. Global WNS +0.183 ns at synthesis; final timing awaits placement/routing with hold repair. The active run is model_native16/platform_018/project/qwen35_platform.runs/impl_native16. Route/quality supervisor writes model_native16/{route.stdout,qualify_resume.log}. Read-only JTAG preflight after full retention verified all four CPUs halted, completion seq 0x3e58, DDR normal with zero pending transactions, PL idle. Keep PS running. Route generates its bitstream in the live verified routed design, then checks the digest before PL-only loading.

Single-input/single-output C-runner + full-vocabulary platform RTL simulation returns 846 and transfers 492,640,256 bytes on the PL AXI memory ports (471,971,840 read; 20,668,416 written). On native x16 at 600 MHz double data rate, peak 2.4 GB/s implies at most 4.87 such steps/s with no overhead. Decode at longer contexts and actual hardware TPS remain to be measured. Evidence nov20_resume/native16/traffic/prefix1.log.

## 2026-11-20 16:55 CST — physical 16-bit DDR control passed

Z19, CPU0 streaming from OCM, PL idle, no GEM traffic. All 498 original raw model/state chunks (472,166,400 weight bytes + 46,366,720 state bytes) passed both complete upload/immediate readback and a separate subsequent all-word retention comparison. CPU0 then halted. Markers OCM_FULL_WEIGHTS_STATE_RETENTION_PASS and NATIVE16_FULL_ORIGINAL_WEIGHTS_VERIFIED saved in nov20_resume/native16/board/{load,workflow}.log. Preserve PS and DDR for the pending PL-only switch. Native16 platform XSA generated DDRC/PHY sequence matches the board-tested init (832 matching lines). The ability to finish these CPU-only tests isolates the prior failures to the previous memory configuration/path; no evidence yet of which physical part failed.

Source018 native low-address PLATFORM RTL simulation: four injected fault/reset cases; all 24 layers for prefix1 and all 72 layer steps for prefix3 byte-identical final hidden states. Full-vocabulary argmax 846 on actual prefix1 simulated hidden; head-only blue32 replay using reference hidden states produces 19,248046,198,248044. Source030 actual C scheduling code (x86 host barriers/MMIO shim) also generated 846 from the input ID alone through the RTL platform. Full blue32 self-fed generator in model_native16/runner_cosim/blue32.log. Build supervisor model_native16/qualify_resume.log takes over from qualify.log after Vivado sub-process exit was mistaken for top-level exit. Platform implementation, real prefix1, real blue32 and hardware decode TPS are still pending. Scripts are detached on monkey and do not require a live Mac SSH session.

## 2026-11-20 16:38 CST — Z19 native DDR4 x16, raw INT4 banks

On the physical board the 64-bit controller with six payload bytes passed immediate readback of all 472,166,400 weight bytes despite 4,002 discrepancies in the discarded halfword. Subsequent independent retention reads stalled, with an outstanding DDR port read. The model was never run on that encoded image.

Reinitialized the same Z19 through JTAG with Vivado-generated DDR4 x16/600 MHz, CL10/CWL9/2T. Four patterns across eight low-DDR windows passed. All four previous hotspots passed 32 repeated full-page reads. The A53 checker is uploading original raw weights and zero state into the low banks at 0x20000000 and 0x40000000. Only the exact OCM_FULL_WEIGHTS_STATE_RETENTION_PASS marker certifies both 498-chunk passes. Source018 preserves the five parallel read channels and two write channels. ID 0x51333533, host runner030, unchanged original quantization and runtime plan. Build and validation run on monkey under ~/qwen35_z19_nov20/model_native16. Qualifying scripts and board evidence are under nov20_resume/native16. Check x16_control/load.log, model_native16/{qualify.log,sim/result.log,route.stdout,reload33.log,suite33.log} for latest. A restart of the PS invalidates this preload. Full model token and performance require board case output.

### 2026-11-20 16:23 CST — active lane48 verification

Remote working folder ~/qwen35_z19_nov20. The raw DDR path was shown unreliable with no PL or A53 inference. Even direct JTAG 1 KiB requests hit many errors then lost DAP at 0x88453fbc0. Recovery bridge + PS reset (no power cycle), reviewed DDR600 CL10 CWL9 2T / bit008 cold test passed. The private OCM28 firmware checked raw weights with one CPU, naturally aligned volatile 64-bit transactions separated by DSB SY + 32 NOP. Four suspect regions passed 32 rereads each, full load FAILED at 0x80224e000 (only bytes 2/3, original d101 vs returned 21ed). Raw native-weight suite not eligible. Source016 closed after postroute physopt +0.001/+0.003, baseline bitgen archive only; never launch old raw hardware workers.

New reversible six-payload-byte layout in independent physical windows 0x820000000, 0x8a0000000, preserving original weight files. OCM lane48/load.tcl writes 48 KiB source per 64 KiB physical, source CRC via OCM and checks each logical byte, separately counts mismatches in two excluded bytes (nonconstant tags). Whole two-bank upload+independent read-only sweep needed. Current board reserved for this XSCT process. Only after success, lane48/after_load.sh runs states.tcl to zero+verify mapped state regions then prepares halted ELF27. See lane48/{load.log,states.log,after_load.log}. At 16:23 first bank and >192 MiB of second passed payload comparisons despite thousands of observed tag errors. Not yet proof of full retention or inference.

Private source_017 (local report dir, remote model_lane48/source_017). ID 0x51333523, native 128-bit layout -> 96 payload bits per physical beat, five independent read converters/two write converters wrapped around existing serializer. Strengthened source016 effective mapping only for INT4+HOST_DMA mode. Six-cycle radix-16 translator, error and backpressure propagation, 4 KiB and 16-physical-beat boundaries, masked partial writes. Local 100,000 address, 2,400 randomized read bursts, 2,400 randomized write bursts passed. OOC routed read setup/hold +0.997/+0.046, write +1.017/+0.054 ns. Real full-host model with poisoned lane bits passed four injected fault/reset tests; prefix1/prefix3 simulations still in progress under model_lane48/sim.

Remote model_lane48/qualify.py checks sims, source hashes and synthesis, launches route with optional postroute physopt, checks timing/CDC/DRC/nets, bitgen and SHA, then only after prefix3 and actual encoded RAM+states verification programs Z19 via PL-only reload. ELF29 private (SHA 1098b0c54ec3e694eaedc4a341a555b4292401985743a32a3450ec3516b136d2) reads model bytes in encoded format, keeps small params in OCM, burst cap16, active fffd4f40 for ELF29 ONLY. Before reload, ELF27 active is fffd5640. New generation suite compares all five cases including 32 Chinese tokens strictly, no oracle in inference. Watch model_lane48/{platform_017/synth.stdout,sim/result.log,qualify.log,route.stdout,server23.log,suite23.log}. As of 16:23 no board model generation or TPS. No U250 actions, no SD/Flash changes. Do not restart a live JTAG job.

### 2026-11-20 15:58 CST

CPU-halted JTAG completed core0 weights/state and reached core1. load_v4 logged two more stable lane-2/3 words corrected and a transient 4 KiB page failure at 0x88103f000. Same page/no writes, repeated 32 full-page rounds per setting: JTAG request 4096/1024/256/64/4096/64 bytes yielded respectively 1/0/0/0/2/0 subrequest mismatches. Current XSCT load_v5 (dap_weights/load_v5.log): resumed that page after three clean 64-byte segmented reads; 1 KiB direct write+read chunks progressing, newest marker 296/498 and no additional anomalies at that point. Whole uninterrupted zero-error initial-read retention sweep still required. Acceptance CURRENT worker accept_routed_e.py still logs to acceptance_pipeline_d.log (measure_caps watches that same log). Impl full012 route_b.stdout in global routing, signoff pending. Unique active JTAG session; no other clients during preload.

### 2026-11-20 15:39 CST

NEW: prefix3_cap16 simulation completed; all 3 x 4096 bytes of final hidden state exactly match validated fastnorm prefix3, includes two recurrent state transitions. Includes 23760 parameter bursts.

Second JTAG mismatch with all cores halted at 0x807148000 (32 KiB block). Four 64-bit words affected lanes 2/3. Eight independent follow-up reads found no persistently wrong word. Current workflow load_v4.tcl compared affected region after rereads; 4 KiB transfer afterward, zero new anomalies to core0 offset 192 MiB. dap_weights/load_v4.log is current. Retention pass requires a whole 498-block sweep with zero discrepancies from first read. accept_routed_d.py (acceptance_pipeline_d.log) now waits for that pass; route_b.stdout still active. measure_caps.py waits for full cap1 board suite, then measures cap2/4/8/16 with blue32 and Chinese32 exact IDs and real decode TPS. No new FPGA image deployed or model token generated when this record was written.

### 2026-11-20 15:21 CST

Same baseline and all cores halted. load_v2 first raw mismatch during upload at core0 offset 75 MiB (0x804b00000), 5 words differing only in bytes 2/3. Before any rewrite, 8 independent 1 MiB reads and 64 B targeted reads identified two persistent words at offsets 0x4fd80 and 0x5efc0; three other words mismatched only the initial read. load_v3 repaired just these two 8-byte words from original bank, confirmed both and the entire 1 MiB block exact. Current upload/independent retention uses 32 KiB transfers in dap_weights/load_v3.tcl and load_v3.log. Current acceptance watcher accept_routed_c.py and acceptance_pipeline_c.log, same route_b.stdout implementation. Previous load_v2 error preserved, never use its completion status. New independent source016 three-token state-reuse regression on 16-beat cap running in ~/qwen35_z19_nov20/prefix3_cap16 with final 12 KiB comparison. No board tokens yet.

### 2026-11-20 15:14 CST active work

Source016 synthesis review COMPLETE (118 FF, input slack +0.033 ns, output +1.016 ns). All 52 frozen source hashes verified. Full fresh impl_full_012 launched on monkey under ~/qwen35_z19_nov20/build/llama-fpga-z19-qwen35-int4-20261105/platform_serial_transport_011/project; route_b.stdout, acceptance_pipeline_b.log are current. Initial route launcher used unsupported -dir and ended before creating a run; working project copy resides on home volume. Acceptance worker accept_routed_b.py checks routed timing, all nets, CDC, DRC, new paths, then bitgen and pinned Z19 board validation after verified DDR preload. It stops on first discrepancy. Check worker/log before starting any new hardware access.

Running board bit008 / baseline DDR600 CL10 CWL9 2T. CPU firmware upload immediate CRC discrepancy at 0x802000000, eight 1MiB rereads and all 256 page CRCs correct without rewrite. A separate read-only sweep failed at 0x800600000. Old mailbox server stopped. Four cores confirmed halted. Independent JTAG readback of both original 1MiB blocks exact SHA256 before any rewrite. Active XSCT in ~/qwen35_z19_nov20/dap_weights/load_v2.tcl performing direct write+read SHA256 for both banks and zero state and subsequent full read-only retention pass (498 blocks). load_v2.log is current. No second concurrent JTAG session. Full board results still pending.

## 2026-11-20 resumed on monkey

Qwen3.5-0.8B INT4 source_016 adds one globally outstanding PS AXI transaction, programmable part size CSR 0x1f8; firmware 027 uses OCM and strongly ordered model memory. Bit ID 0x51333513 is prospective. Source_014 reference final hidden for prefix1 matched all 4096 bytes for caps 1, 4, and 16 in full 24-layer simulation (nov20_resume/runtime.log); no board token acceptance yet. Serializer unit regression and all four injected faults passed. CPU direct-word comparison on raw weights failed for all six concurrent core pairs and passed on all individual cores. Round-robin serialized DDR reads passed 512 MiB on standard DDR600 CL10 CWL9 2T, concurrent control failed on that training. Data whitening was inconsistent. MPR page2 CL/CWL matched on all chips. Bit7-only address subsets still failed.

Platform 011 synthesized. Original report's PRIMITIVE_TYPE filter missed serial_transport; hierarchy reports 480 LUT / 118 FF. Reopened synthesized project for REF_NAME-filtered timing review. On host reboot server 027 stopped. No complete verified weights. Exact Z19 initially exposed PL and PMU only. Recovery and board preload workflow, fresh route script and logs on monkey in ~/qwen35_z19_nov20. Check live files there before restarting any process. ELFs, sources and original plan/banks preserved in remote 20261105 root. Z19 remote bridge reset restored PSU. First standard cold init timed out with PGSR 80c000ff. After capturing all 8 DX registers, a second full software reset and same cold init passed all 21-window DDR patterns. Working ELF27 server and chunk-CRC upload now under ~/qwen35_z19_nov20/retry1; check load.log, failure.json, retention.json and server.log. start_route.py watches for positive serialized synth capture/read reports and writes implementation run under the home drive due to SSD space. Only use ELF27 mailbox staging at 0xfffe0000. Keep separately pinned DDR init. No current TPS.

## CURRENT 2026-11-09 19:35 CST: allpairsFAIL, roundrobinserializedPASS; baseline retest ACTIVE

cpu_direct_core_combinations_001 COMPLETE: all4individualcores128MiB PASS; ALL6
pairsFAIL (onlyonecorefails perpair, othersfinish), quadFAIL3cores. Everyactualbad
64bword differsONLYbyte2/3. Exactresults.json; notspecificcoredefectisolated.

Conservative readgap001 deployed via FULLPSreset, initSHA
d61f6bd28026b5c778ee5d84b82b7192e186ae0248955401e3c10366d070a36d.
Privatefrozeninitbased600CL10CWL9 2T: ONLY2executablewrites differ:
DRAMTMG4t_ccd3->6 andDRAMTMG9t_ccd_s2->6, controller300MHz =>12DRAMcycles20ns.
NoPHY/clock/voltage/MR6change. Onlyappliedduringcoldinit, neverlivequasidynamicwrite.
ReviewprimaryUG1087links inps_ddr600_readgap_001/review.json. Increasedspacingabove
minimum asdiagnostic, notclaimnominalspecwrong. SampledDDR +source1MiBSHA PASS,
hardware_ddr600_readgap_001 directquadFAILcore1after3MB/core2after122MB, bothlane2/3.
ReadgapNOTFIX. Other2cores128MiBPASS; allhaltedatfinally.

NEW cpu_direct_serialized_quad_001 PASS512MiB (4x128MiB), actualstates2/countsexact.
All4coresrunning, butOCMroundrobintoken permitsonlyonecore toreadone4KiBpage atatime,
DSBbeforehandoff; othercores spinOCM. Samegold/directwordcomparison, sharedabort
onfirstmismatch. SAMEreadgap001training thatfailedunserialized. Thisiscausal
serializationevidence, NOTmodelperformance/correctnessfix. Needbaselineinitretest
beforearchitecturalchange. DDRglobaloneoutstanding/CPUOCMwait ispossiblecorrectness
route butpotentialmajorbandwidthcost; noRTLimplementationauthorizedbythisnotealone
beyondexistinggoal/userauthorization. Stillneedtimingdesignandactualclosure.

NOWhardware_serialization_baseline_001/workflow.py PID223444 ACTIVE:
reset/DAP +originalreviewed600CL10CWL92T init e68322d... +samebit008,
source1MiBuploadSHA, sameOCMserializedquad512MiB, thenunserializedquad512MiB.
Logs workflow.log,cold.log,serialized.log,concurrent.log; finalworkflow_result.json
reportsserialized_pass/concurrent_pass/percorebadwords. Require BASELINE_SERIALIZATION_COMPARISON_COMPLETE.
NoJTAGparallel. PSresetinvalidatesallfullweights; only1MiBtestsource willreload.
CurrentboardINRESTORE/TEST. Bit010stillbuiltNOTprogrammed/noacceptedmodeltoken/TPS.

Runtimeinspection: ELF19textONLY0x479c~18KiB +rodata0x621; totalBSSlarge(~3MiB).
So movingcriticalfirmwarecode/control/stacktoOCMisfeasiblewithoutentireconstants
array. Frozen runner_layers/layercontrol scalarBSS mustalsoOCM duringPLwait;
runner_constants520000words canstayDDR withCPUaccessonlyPLidle. Headercurrent
runner_step+mailboxloopaccessDDRcontrolglobalswhilePLbusy, soPL-onlyglobal
serializeralonewouldnotexcludeCPUrequests. Needaccountforallmasters ifimplementing.

## CURRENT 2026-11-09 19:20 CST: CPU0-only2GiB PASS thenquadFAIL; core combinations ACTIVE

cpu_direct_single_quad_aba_001 COMPLETE marker DIRECT_SINGLE_QUAD_ABA_COMPLETE.
All16CPU0-only128MiBpoints status2 bytes134217728 (2GiBtotal) PASS exactwordcompare.
Immediate SAMEtraining/SAMEreadonlysource/SAMEOCMELF fourcore repeat: cores0/2PASS,
core1FAILround13/53248B addr80b700ed8 expected1e2f4efd03100150 actual1e2fdc1b03100150,
core3FAILround2295/9400320B addr80b700340 expected002f012e3e1412f4 actual002f00ee3e1412f4.
Botherrorsonlybyte2/3. NoCRCconfound. Explicitresults.json single_2gib_pass=true,
quad_pass=false. Allhalted atfinalmarker; recheckCPU0stateafterXSCTreconnect.

NEXTACTIVE cpu_direct_core_combinations_001/run.tcl wrapperPID52887, logrun.log:
samecurrentDDR600CL10CWL92T/bit008PL200, no reset/tuning/clockchange. Exact same
OCMELF eachcoresingle128MiB (c0,c1,c2,c3), all6pairs256MiB(c01,c02,c03,c12,c13,c23),
thenfourcore512MiBc0123. Initialall4coresreset/halted, onlyactivecohortreleasedand
checkedatbarrier/polled. MailboxinactivecoreszeroNOTresults. Captureallactivefirstbad
words, finallyhaltall4; requireCORE_COMBINATIONS_COMPLETE andpergroupstatuses.
This distinguishesspecificcorepath frommulti-sourceconcurrencythreshold.
NoJTAGparallel. CurrentfullmodelweightsINVALID, only1MiBsource. Singlebeat010built
butNOTonboard; noacceptedmodeltoken/TPS. GoalACTIVE完整修复推理, nofixclaim.

## CURRENT 2026-11-09 19:14 CST: directword corruptions confirmed; gate/PLclock controls negative

Current board008 DDR600CL10CWL9 2T, PL200 enabled; no fullmodelweights, only1MiB
source80b700000. DDR600quadcontrolFAILED core0page6/core2page131/core3page240
allround0, core1PASS256MiB. Failure snapshots rereadcorrect; all4JTAGsourcepages
laterbyteexact. DoNOTinterpretpasscore1stalesnapshot: fieldsinvalidatedexplicitly.
Capturefirstattempt require_halted failed becauseCPU0wasRunning atsmoke_done after
priorXSCTexit; retry explicitlyselected/stoppedall4 andcapturedsources+trainedgates.
Treat 'allhalted' markersasverified atthatinstant; recheckstate beforefutureactions.

NEW decisive direct64-bitcompare: cpu_fourcore_direct_compare_001. Allcode/gold4KiB
inOCM, MMU/I/Dcacheoff, samepercorestacks/startbarrier. EachvolatileDDR64bload
comparedimmediatelytoOCMgold, storeactualvalue/address onFIRSTmismatch (noCRC,
noDDRreread beforestoring). Intended4x128MiB. CPU0PASS128MiB, CPU1failsafter55MB,
CPU2after1.6MB, CPU3after0.88MB. ALLbadwords differONLYbyte2/3, remaining6exact.
Examples addr80b700378 expected110f1540440123e4 actual110f3cfe440123e4;
addr80b700f60 expected0fe0f1c21e23efee actual0fe0823b1e23efee.
NoPLdata-path/Crc/modelarithmeticinvolved. results.json authoritative.

Boundedread_gate_margin_001 COMPLETE: freezeVT usingvendorPGCR6.INHVT+
PGSR1.VTSTOP, onlyDX2/3LCDLR2DQSGD fine+8/-8 aroundtrained98/104.
A/B/A/C/A baseline0,plus8,baseline1,minus8,baseline2 ALLFAIL, everybadwordlane2/3.
Originalgate+PGCR6exactrestoremarker GATE_REGISTERS_RESTORED_ALL_CPUS_HALTED.
Notadoptedfix; nofurtherblindfineadjustmentjustified. DDR600DGSLall3, so1200
pair2/3coarsegatestraddle isNOTnecessary forfailure.

pl_clock_ddr_control_001 COMPLETE: sameOCMdirectprogram enabled/disabled/enabled/
disabled/enabled PL0clockbit24, allfivepointsFAILsamebyte2/3. NoPLCSRaccesswhile
gated. Finally PL0_RESTORED_01010502_ALL_CPUS_HALTED. PLclockactivityalonecannot
explainallerrors; physicalchipfailurestillNOTproven.

NOW cpu_direct_single_quad_aba_001/run.tcl PID52023 ACTIVE: EXACTsameOCMELF,
16CPU0-only128MiBpoints (2GiBintended) thenquadrepeat512MiB, samecurrenttraining
andreadonly4KiBsource. Mustparseeverymailboxstatus/completedbytes, notgeneric
POINT_COMPLETED_NOT_ACCEPTANCE marker. Thischecksconcurrencywithdirectactualword
capture, noCRCconfound. All4CPUhaltatpointboundaries/finally. NoJTAGparallel.
Noacceptedmodeltoken/TPS; singlebeat010BUILTnotyetprogrammedbecausepreloadfailed.

## CURRENT 2026-11-09 19:04 CST: low-DDR also fails; DDR600 quad control ACTIVE

cpu_fourcore_low_ddr_001 low40000000 same1MiBsource JTAGverifiedSHA PASS, then
core0 CRCfailround0/page1 (001df843 vsb69800e1); cores1/2/3 stalledround0.
Stopped ownworker47616/rdi47934 AFTER confirmedCRCfail, capturedOCMmailboxes.
early_capture_stop.log: CPU0HALTED, othersCannotHalt/Running. NoDDRreread performed
understalledCPUs. FullPSreset required; no physicalpowerrequest. Low-address
placement workaround NOTsupported. low_scratch_before.bin preserved local+remote;
notrestored beforePSreset (cannot safely touchDDR with3CPUstalled).

New controlledworkflow test_ddr600_quad_control.py PID48814 ACTIVE:
hardware_ddr600_quad_control_001/{workflow,reset,dap,cold,source,quad}.log.
FullPSreset/DAPclear, SAMEPL008 200MHz, knownreviewed600MHz CL10/CWL9 2T init
SHAe68322d9e6b43998bd7e4a97671c777381a97f53b85e5f57fc6c0fd9c9c91d78,
thenSAMEhigh1MiBsource80b700000/SAME4coreOCMELF. No newPHYtuning. Followactual
markers andquadresult; timeoutnevermeanscompletion. FullweightsINVALIDafterreset.

Read-only training snapshot frombaseline1200 in lowcontrolprepare.log:
DGSL[0..7]=[5,5,4,5,4,4,4,4]; DQSGD=[17,18,69,0,64,60,59,57].
Corruptlogicalbytepair2/3 straddlescoarsegateboundary, but notproofthisiswrong.
AMDUG1085 ReadLeveling documentsDGSLhalfCK andfineDQSGD, whiledata-eyecontrols
measureanotheraxis. Needevidencebeforeanyboundedgatemarginexperiment; no manual
PHYregisterchangesapplied. AuthoritativeURL:
https://docs.amd.com/r/en-US/ug1085-zynq-ultrascale-trm/Read-Leveling?contentId=5MDBdDbm6jt2TabAcadW0A

## CURRENT 2026-11-09 19:0x CST: baseline preload failed; low-DDR control running

Supersedes prior activeworkers: preload002 FAILED write-CRC at80cc00000 (~204MiB
into core0). No010PLreload/inference occurred. finishworker44542 explicitly stopped
beforeload/reload. Baseline2T008 remains programmed, fullweightsINVALID/partial.
Repeatedsame1MiBCPUCRC withoutwrites:11PASS/1FAIL. HaltedJTAGreadfull1MiB matches
weightfile byteexact (bad_bytes0, SHA b3fd1625963053969699b570e2f0546c6f6fa923cb1febff189318a32b6bf1c1).
First capture script exited AlreadyStopped onCPU1; fixed conditionalstop, retryPASS.

Built OCM-only upload/CRC mailbox ELF ocm_upload_crc_001/a53_smoke.elf SHA
508239b6b18c662793838500daa28364bcc473b7da845090935f831d5414ba2e.
Private diagnostic only, supports identity/CRC/upload/zero/idle+2CSRreads, NOTmodel.
OCMcode eliminatesDDRinstructionfetch asconfound; 4/8/12/1024BknownCRC PASS,
8successive1MiB CRC PASS then9thFAIL. No newweightsuploaded. Failure preserved in
hardware_singlebeat010_preload_ocm_003/{failure,ocm_crc_control}.json.
OwnOCMserverstopped before nexttest. No currentmailboxserver; nofullfixclaim.

Next controlledtest ACTIVE: cpu_fourcore_low_ddr_001/workflow.py PID47616.
Samebaseline DDRtraining1200CL17CWL122T, bit008 unchanged; same4core OCMCRCprogram
butsource80b700000 ->40000000 ONLY. Backedup1MiBlowscratch_before.bin beforewrite,
uploadsame1MiBsourcegold andJTAGverifySHA, snapshotall8laneLCDLR0..5/GTR0readonly,
thenaggregate1GiBquad. Needinspect prepare.log/run.log/workflow_result.json next.
Restorelow_scratch_before.bin aftertest if allCPUhalt; capture evidence first.
This can test whether low2GiBDDR region offersa usable472MBmodelplacement; noassumption.

Singlebeat010 BITSHA489b41b97de4055751043a59b484d6eb1e7e748eb0b67103d61232c2924df326.
Full route/bitgenPASS, NOTprogrammed yet. Offline readbackmetadata exportPASS:
readback_metadata_010/singlebeat010_capture.ll (1.2GiB), from010routedDCP.
Mustuse this exactmetadata for010 andprior008metadata forcurrent008.

## CURRENT 2026-11-09 18:52 CST: baseline restored; full upload active; singlebeat010 built

Current board: full PS reset/DAP recovery and baseline1200 CL17 CWL12 2T + bit008
cold init PASSED, sampled DDR test PASS. Full modelweights NOT YET verified:
restore_2t_preload_singlebeat010_002.py PID43608 uploading/CRC checking472MB.
Logs hardware_singlebeat010_preload_002/{workflow,load_retention,cold}.log.
Own JTAG server44240; do not start parallel JTAG. Full reset invalidated oldweights.

Singlebeat010 routePASS WNS+.020 TNS0 WHS+.010 THS0, all436761nets routed,
DRC0Error/Critical; bitgen explicit DIAGNOSTIC_BITGEN_COMPLETE at18:47.
New finish_singlebeat010.py worker44542 waits full preload+retention PASS then
PL-only reload010, strict prefix/arithmetic/blue8/blue32/Chinese reference tests,
capture globals+CSR and workflow_result. Original worker exited on missing logfile
race before preload created log; fixed exists() guard and restarted. Preserved
workflow.log.startup_race + workflow_failure.json.startup_race. No010board result yet.

Additional isolation: cpu_fourcore_samepage_001 with same4KiB source under1T003:
cores0/2 CRCfail rounds224/195, cores1/3 PASS256MiB each. Failure rereads correct;
pass-core snapshots stale, explicitly invalidated in results.json. Thus rotating
pages/row switches alone do not explain failure. cpu_fourcore_ocm_control_001 same
4core CRC loop reading embedded identical4KiB inOCM all4 PASS aggregate1GiB,
explicit FOURCORE_OCM_ONLY_1GIB_CRC_PASS + allCPUsHALTED. Narrows PS-DDR path.

Vendor-generated readDBI experiment ps_ddr1200_read_dbi_001 SHA
eddbdf8eb3141384b2e9abbc22ed9193eb02c8cc547b432d7dbf8e5b23a07667 deployed:
DDR1200 CL20 DBI/CWL12 1T tRAS50/tRC65, only vendor DDRC/PHY changes.
Init+sampled tests+1MiBsourceSHA PASS; quad cores0/2 CRCfail round0, cores1/3
stalled and could nothalt. Terminated own test processes after confirmedfail,
saved early_mailboxes.bin, then full PSreset andbaseline restore succeeded above.
ReadDBI rejected as fix. No physicalchipfailure proof; no valid currenttoken/TPS.

## UPDATE: guardband003 TERMINAL FAIL; currentboard1T50/65, no valid modelweights

003init+sourceuploadPASSED, quad1GiB FAILED: core0PASS256MiB, core1failround49,
core2round104,core3round44. WideningtRAS50/tRC65 didNOTeliminateerror (similar
failureaftertensMiB to35/50). No fixclaim; no further blindtimingwidening justified.
All4CPUsHALTED bytestfinally. Currentbit008 DDR1200CL17CWL121T tRAS50/tRC65,
AFIlimit8PL200. CPU0freestandingquadELF, noJTAGserver. FullweightsINVALID;only
1MiBsource80b700000verifiedloadedafterreset. RestoreELF19/retentionloader identity
beforeanyfuturePLreload; doNOTinferloaderpresencefromoldOCMlogvalue.

Rootfinding thisgoalturn: purePS4core readonly CRC reproducer fails A/B/A while
sameELFsingleCPU256MiBPASS; snapshotcaughtsametwo-byte-lanecorruptionandJTAGsource
correct. IndependentofallPLAXI/SmartConnect/modelmath. No physicalchipfailureproof.
Next useful CPUcontrol: fourcores repeatedlyreadSAME4KiBpage, versuscurrentdistinct
rotatingpages. Can distinguish concurrentdatareturn pressure fromrow/addressswitching
withoutnewDDRtimingchanges. Preservebinary/CRCtables andseparatestacks/mailboxes.

Singlebeatroute010 stillactivephysicalplacement inparallel; needclosureandboard
comparison forfulltask. Noacceptedmodeltoken/TPS, no complete/blockstatus.

## LATEST: purePSconcurrency isolation + timingguardband test003 ACTIVE

FOURCORECRC failures independentofPL/SmartConnect/modelreproducedTWICE at2T:
firstall4failround0, singleCPU SAMEELF/SAMEtraining PASS256MiB, repeatall4failround0.
OriginalCPU3failureOCMsnapshot2badbytesonlylanes2/3; all4JTAGsourcepagescorrect.
Do NOTassertphysicalchipbroken; PSsharedmemorypath underconcurrenttrafficisolated.

1Tconservative002 cold+source1MiBSHAchecksPASS butquadstillFAIL. Important counts:
core0failround55/page127, core1round126/page137, core2round44/page219,
core3PASS256rounds. Thus improvedversus2Tfirstpages butNOTfixed; trainingconfound
andchanged1T+tRAS35/tRC50 prohibitsolecausalclaim.

Startedrestorebaseline2T008+preloadworkflow33422 then STOPPED purposelytofollow
improvementbeforeuploading472MB. Parent33422,loader34657thenserver34565stopped
AFTERCLIENT_CLOSED. cold2TrestorehadPASS; onlypartialweightupload, weightsINVALID.
halt_before_timing.log markerinheritednameWEIGHTS_VERIFIED... meansloader/CPUready
ONLYinthisusage, NOTweightCRCproof. Noabortedprocessleftactive.

Generated/reviewed1T003: DDR1200 CL17 CWL12 unchanged, tRAS50ns/tRC65ns guardband.
Only4DDRtimingregistervaluesdifferfrom1T002, controller/PHY both tRAS50ns,tRC65ns.
InitSHA3fa9635a526b3d60cdd0637313030a182f646df2587c8ebeaf48d7ccdce28f9e.
Nooffspecclock/voltage/falsepathchange. Test experiment notperformanceacceptance.
NOW test_ddr1200_1t_guardband.py wrapper36978 ACTIVE, logs
hardware_ddr1200_cl17_1t_003/workflow.log +workflow_result.json.
RemotePSreset/DAPpass, coldSAMEbit008+newinit then1MiBsourceSHAupload andSAME
fourcoreCRC1GiB. Inspectresultnext. CurrentboardINIT/TESTINPROGRESS; noJTAGparallel.
FullmodelweightsINVALIDafterreset;mustreloadfullbeforeinference.

Singlebeatroute010 stillactive27577/27960, atglobalplacementphysical synthesis,
notbitgen/program. GoalACTIVE, noacceptedtoken/TPS/fullfixclaim. Thisturn actual
progress=independentPSCPU A/B/A reproducer +timingcandidatecontrolledtest.

## LATEST GOAL BREAKTHROUGH: purePS4core CRCfails twice; sameELFsinglecorePASS. 1TtestACTIVE

Built freestandingOCM cpu_fourcore_crc_001: codefffc0000+1cbc, separate8KiBstacks
perMPIDR0..3 andmailboxesffff0000+256*id, CRCtablesOCMreadonly. MMU/I/Dcacheoff,
NO DDR WRITES. Sharedstartbarrier verified all4coreIDs. Read real1MiB at80b700000,
per4KiBCRC expectedfromsameweightfile;256rounds/core=1GiBtotal intended.
4coresALLFAILEDround0 first1-6pages. Core3failuresnapshotdiffONLYbytes3546/3547
(logicalbyte2/3), othersresampledpagescorrect. All4JTAGsourcepagesafterfailure
matchedgold. Results cpu_fourcore_crc_001/results.json. FPGAcomputeidle/noPLAXI
traffic, independentofSmartConnect/modelRTL. StrongunderlyingPSmemorypath evidence.
Controlcpu_singlecore_crc_control_001 SAMEELF/SAMEtraining/data withonlyCPU0
running PASS256MiB. Second4corecpu_fourcore_crc_repeat_001 ALLfailagainround0
pages6/23/36/54. Repeat snapshotscorrect(re-readcanrecover). AllCPUshaltedaftertests.
DoNOTcallphysicalchipfailureproven; sharedPSDDR/controller/PHY readpath isolated.

Offline1200CL17CWL12 1T_001 REJECTED/notdeployed: generatedtRAS38cycles31.667ns
potentiallybelow32ns min. Regenerated1T_002 withconservativetRAS35/tRC50ns.
Reviewed5changedmaskwritesONLY DDRC/PHY, sameDDR1200/PL200/CL17/CWL12.
ControllerandPHYtRAS35ns,controller tRC50ns verified. InitSHA
ab962bcb3a84f9762fb3d0a141c83e904b32295fa865aa736702f1acdaf7290e.
Confound: 1T AND tRAS/tRCchanged, noisolatedcausalityclaim ifimproves.

NOW test_ddr1200_1t_conservative.py wrapper30941 ACTIVE. Output
hardware_ddr1200_cl17_1t_002/workflow.log +workflow_result.json.
RemotePSsoftreset ->DAP ->coldSAMEbit008 andreviewednew1Tinit ->JTAGupload+SHAverify
ONLYknown1MiBsource ->SAMEfourcoreELFtest. Gateeachstepmarkers. NoU250/powerrequest.
CurrentboardRECOVERY/INITINPROGRESS, weightsINVALID afterPSreset (mustreloadall
beforemodel); no manualJTAGparallelwhileworkeractive. Inspectresult next.

Singlebeatroute010 independentlyRUNNING wrapper27577 child27960, unchangedsource015.
No010bitexists yet. Fullinference goalACTIVE, noacceptedboardtoken/TPS/fixclaim.

## LATEST GOAL PROGRESS: synth009 reviewedPASS; fresh route010 RUNNING

Authoritative synth009 completedDIAGNOSTIC_SYNTH_REVIEW_READY. 242diagnosticFFs
retained. Source_manifest exactverified. EstimatedWNS+.475/TNS0; unplacedhold-.108
NOTfinalacceptance. Capture setup+1.662/read+3.879. DRC80warnings464advisories,
noError/CriticalWarning. synthesis_review.txt saved. Allsource015protocol/fault/
full24layerbyteexacttests previouslyPASS. No sourceRTLchanges thisturn.

Freshimpl_full_010 launchedwrapper27577 via
resume_20261107_pm/route_singlebeat_diag_full_010.tcl inplatform_singlebeat_diag_009.
NOincrementalcheckpoint. route.stdout, project/...impl_full_010/runme.log.
Stopsafterroute+reports in full_010/, NOTbitgen/program. Needactualsetup/hold,
DRC/routestatus/CDC/diagnosticpathreviewbeforebitgen. Singlebeatdiagnostic remains
an isolation experiment, not final highperformancefix. Strictall5caseboardacceptance
script validate_singlebeat_diag_010.py preparedincludingChinese32tokenmatch.

Currentboardstill008 DDR1200CL17CWL122T PL200, AFIRDISSUE7, CPUallHALTED ELF19,
loaderIDrestored, full472MBretentionverifiedafterread-eye; noJTAGserveractive.
Weightsretained sofuturePL-onlyreloadcanavoiduploadbutmustretentioncheckagain.
No newvalidtoken/fullsuite/TPS. Goal ACTIVE. Thisturnprogress=completedsynthesis
reviewandstartednextrequiredimplementation. No blocked/completestatus warranted.

## LATEST GOAL PROGRESS: strict Chinese acceptance gate added; synthesis opening netlist

Prepared resume_20261107_pm/validate_singlebeat_diag_010.py fromexistingvalidated
skiploadsuite. RemovedChineseexception: ALLprefix1/arithmetic/blue8/blue32/Chinese
mustpass--expected-ids; Chinese32tokenreference verifiedpresent. Scriptcompiled
for syntax; NOTexecuted onboard andnoPASSclaim. Validation auditJSON stored
platform_singlebeat_diag_009/validation_audit.json. DoNOT countChineseprocess
completion aloneas inferencecorrectness. source014vs015allSVdiffverifiedonly
QwenDenseDmaInt4.sv changed(singlebeatcap);noarithmetic/weightschanges.

SynthesiscomputeOOCcompleted0errors0critical at~10min; topalsoprogressedto
parentopening/readingintegratedIPcheckpoints, main21654live~16min. Actualtail
nowFP32IPcheckpointreading; stillNO DIAGNOSTIC_SYNTH_REVIEW_READY yet. Continue
sameprocess, no restart. Thisgoalturnprogress=strengthenedrealboardacceptance,
plusverifiedwaitonspecificlivebuild. Boardreadyaspriorentry, nohardwarechanges.
Goal完整修复推理 stillACTIVE, noacceptedboardtoken/fullsuite/nofixclaim.

## LATEST GOAL PROGRESS: post-eye full weight retention PASS; loader restored ready

hardware_after_eye_retention_001: restartedELF19afterOCMeyeprogram, full472MB
452chunkCRCretentionPASS (POST_EYE_FULL_WEIGHT_RETENTION_PASS). Stoppedownrdi
server25461afterclientclosed. halt_ready.tcl explicit
WEIGHTS_VERIFIED_LOADER_READY_ALL_CPU_HALTED. CPU0nowELF19 HALTED, othershalted,
loaderidentityffff0ff0=5a19a001 restored; noJTAGserver/clientactive. Board008,
DDR1200CL17CWL122T PL200, AFIallRDISSUE7, weightsretainedverified. Readyforfuture
PL-onlyswitchwithout10minuteweightupload (stillretentionverifyafterreflash).
No newinferenceattemptandnoacceptedtoken. Priorlayer7errorhardwarestatepreserved.

Synthesis009stilllive child22977 at7m19s ~102%CPU,main21654. UsualgammaRAMstyle
warnings, no terminalfailure seen. Authoritativeprocess+runme.log polled; doNOT
restartfromobservationwait. AwaitDIAGNOSTIC_SYNTH_REVIEW_READYthenreview/newroute.
Thisgoalturnprogress=restoredrequiredloaderstate+fullweightintegrityafterdiagnostic;
no completion/block claim. Fullinference objective stillACTIVE.

## LATEST GOAL PROGRESS: bounded vendor DDR read-eye executed; lane2/3 NOT narrow

Currentboard008 DDR1200CL17CWL12 2T PL200 AFIlimit8. CPU0 HALTED runningOCM
vendor_read_eye_bounded_001 ELF, othershalted,noJTAGserver. IMPORTANT loader
identityffff0ff0 may be overwrittenbyOCMBSPboot: restartELF19 once beforefuture
PL-onlyreload require_loader_idle; weightsretained. NeverassumeELF19stillloaded.

BuiltboundeddriveraroundinstalledAMD2024.1 unmodifiedread-eyefunctions; renamed
interactivevendor main only inprivatecopy, wrapperrunsone64KiBscan atlowDDR40000000.
ELFentirelyOCM fffc0000+138c0,ffff0000+5c40, resultsfffd8000 outsideimage.
Hostscript snapshot19PHY/refreshregs +64KiBscratch beforeexecution; wrapperandhost
finallyrestoreQSD/QSNDall8,PGCR6,DTCR0,RFSHCTL3 exactly; scratchSHAverifiedsame.
run.log explicitVENDOR_READ_EYE_COMPLETED andPHY_AND_SCRATCH_RESTORED_CPU_HALTED,
status2/config0/scan0/restoremismatches0. NoDDRreset/clockchange/modelweightwrites.

result.json lane(left,right,width):0(-27,25,52),1(-28,26,54),2(-31,29,60),
3(-29,25,54),4(-26,26,52),5(-27,26,53),6(-25,24,49),7(-24,23,47).
Thus CPUdriven64KiBvendorread-eye NOTsupportnarrowstaticlane2/3eyecenterhypothesis.
Notproof allDDRhealthy nor excludesburst/gatebehavior; doNOTblindshiftPHYcenters.
Thisisactualdiagnosticprogress changingnextaction (continueburstisolation).

Singlebeat009synthesisstillactive:21654mainVivado,childcomputeOOCrunrunning,
logplatform_singlebeat_diag_009/synth.stdout andproject/...compute.../runme.log.
No synthcomplete marker yet, no route009/newbit. Fullsource01524layerregression
alreadyPASSbyteexact. Needreviewactualsynthresultthenroute/boardcomparison.
Goal完整修复推理 ACTIVE; noacceptedmodeltoken/fullsuite/TPS, nofixclaim.

## LATEST: singlebeat source015 FULL REGRESSION PASS; SYNTH009 STARTED

Authoritative runtime.log now endsQWEN_ERROR_DIAG_REGRESSION_PASS, all24layers
completed, finalhidden BYTEEXACT decoder_int4_002/final_hidden_prefix1.bin.
Existingprotocol/backpressure/error-drain/recovery/headtest and4fault/resetclear
PASSED. Synthgate20613 launchedchildVivado afterPASSandmanifestverification;
platform_singlebeat_diag_009/synth.stdout nowcreated. Inspectliveprocess+log,
requireDIAGNOSTIC_SYNTH_REVIEW_READY thenreview beforefreshroute. No newbit yet.
Goal remainsfullcorrectinference, notdiagnosticpass. Board008 DDR1200CL17CWL12
2TPL200, AFIoutstanding8restored, CPUhaltedweightsretained,noJTAGserver.

Independent preparation completed: vendor_dram_diagnostics_build_001 offline
build of UNMODIFIED installedAMD2024.1 zynqmp_dram_test sources usingexisting
read-onlystandaloneBSP. ELF fitsOCM: fffc0000+126c0, ffff0000+5c40, entryffff0000.
review.json records hash/segments andrequiredstate-save/restore beforeexecution.
NEVEREXECUTED onboard, no PHYdelaywrites. This is futuremargin-test readiness,
notmemoryacceptanceorfaultfix. AMDAR70006explicitlydoesnotapplyPSDDR4.
Thisgoalturn progress=fullregressioncompleted, nextbuildstarted, officialdiagnostic
artifactbuiltandOCMplacementreviewed. No blocked/completestatus warranted.

## GOAL CONTINUATION AUDIT: verified live wait, full inference repair remains ACTIVE

Authoritativepoll: PID20620 runtime live100%CPU at3m17s, normalregression through
layer6; PID20613 synthgate alive waitingfull24layerPASS. No tests/process restarted.
Priorgoalturn progress=createdsinglebeatvariant,passingprotocol/faults,launchtests.
Thisturn verifiedwait=specificliveprocessesabove; no blocker/goalcompletionclaim.
AMDprimarysourceAR70006 explicitlyexcludesPS-DDR4, so doNOTapplythatPL-MIG
workaround asifrelevant. UG1085 readleveling/data training references reviewed;
no confirmedmatchingerratum found and no speculativePHYwrites made.
Next actualaction afterregressionmarker: reviewsynth009; thenrouteclosure and
boardburst1vsburst16comparison, followedfullstrictarith/blue/Chinesesuite.
Success remainscompletecorrectinference, NOT diagnostic/regressionpassalone.

## LATEST: layer7full failure same16bitlane; source015 single-beat isolation TESTING

hardware_full_readback008_001 worker completedFULL008_READBACK_COMPLETE,
191frames3260FFbits1219CSRcalibratedbitsPASS. Fullenginecore0stripe0error1,
core_finished1,issue_left9392; other3DMAcompletednoerror. head_candidates.json:
base807c02000 posted11088,nextbeat10961 addr807c2cd10 expected
ffd011101005f0020a22d01f220c3ef2 observedffd04e0d1005f0020a22013c220c3ef2.
ONLYbytes2,3,10,11differ, samelogical16bitlane aspriorlinearweightreads.
Other3headsFULLfilematches. Leafcoreerror0clearedbyfailedreset, notexonerating.
AllPLreadbacksrestoredclock01010502, CPUallhalted; AFIRDISSUErestored7.
Currentboard008 DDR1200CL17CWL122T PL200 weightsretained/noJTAGserver.

Createdsource015 frozenfrom014 AFTER timingplan singlebeat_timing_design.txt.
ONLYfunctionalRTLchange next_beats cap16->1 inQwenDenseDmaInt4, makingARLEN0;
8outstanding,FIFO/error-drain,ingressmod5observer unchanged. Diagnosticnotperf.
CanonicalproductionRTLuntouched. Tests compute_singlebeat_diag_001 via
run_singlebeat_diag_tests.sh wrapper20432 running: existingprotocoltestPASS,
normalheadtoken170(logit2047.94) cycles43242 expectedslower. Faults+24layerspending.

Auto synth gate20613 synth_singlebeat_after_tests.py waits fullregressionPASS
then verifies source_manifest.json andstartsSYNTHONLY platform_singlebeat_diag_009
usingqwen35_platform_singlebeat_diag_synth_009.tcl. loglauncher.log,synth.stdout.
NOautoroute/bitgen/program; needsynthreview, routedclosure beforeboarduse.
No source015bitgenerated/programmedyet. Noacceptedmodeltoken orfixclaim.

## UPDATE: layer7fullattention readback worker ACTIVE

capture_full_readback008_worker.py PID19289 waits008metadataexport, selects
currentfull_engine control/DMA/head_data plusCSR/diagnosticpipe, thenCSRcapture,
freeze/readback/finallythaw andcalibrateddecode. Output hardware_full_readback008_001/
worker.log, selected.ll, frames.txt, csr.json, decoded.json. Requirefinal
FULL008_READBACK_COMPLETE andPL0_RESTORED. NoJTAGparallelwhileworkerrunning.
No source015 created. CurrentAFIRDIssue restored7, DDR1200,bit008,CPUhalted.

## LATEST: AFI outstanding8->1 test failed later atlayer7; restored8, metadata008 exporting

Controlledsingleissue test hardware_afi_single_001: allsixAFIFM RDISSUE originals7,
set0(oneoutstanding), ctrl3b0allports. PL-onlyreset preservedDDR1200+weights.
ELF19boot+fullretentionPASS; prefix1FAILED layer7fullattention (mode likely6),
CSR30=0 34=0 38=D1000004 3c=0. Earlierlinearlayers passedthisrun, butonecomparison
notproof concurrencyrootcause. Fullcore0error only, exactleafcause notcaptured.
OwnJTAGserver18259stopped, CPUallHALTED. RestoredallRDISSUE7 explicitPASS
hardware_afi_single_001/restore.log. NoDDRreset/clockchanges; bit008retained,
weightsretained. Mustnotleavelimit0andclaimperformancesolution.

Export008readbackLL NOWrunning atreadback_metadata_008/export.stdout,
export_logic_locations.tcl DCPplatform_ingress_diag_007/full_008/diagnostic_routed.dcp
output ingress008_capture.ll. NoRTLchanges/noFPGAreprogram. Need inspectfullcore0
failure inexistingstablelayer7scene via current008LL, neverreuse006LL.
Existingreadback_source003 freeze/finallythaw validELF19active411340.
NoactiveJTAGclient/servernow; metadataexportdoesnotaccessboard. Rootunresolved.
Reference RDISSUE UG1087 documents value0=1command,7=8; dynamicregister.

## LATEST: ingress008 ON BOARD; malformed header ALREADY AT AXI INPUT confirmed

Automatedworkflow completed validationexit1 andcapturePASS. Newbit008 SHA
2708a349bbd45eaaf65420ac222da9599abd550722fe4ccfbb01dbeaff854413.
PL-onlyreloadPASS allPS/DDRregs preserved. DDR1200CL17CWL122T PL200, weights
full472MBCRC+retentionPASSbeforeandafterreflash. Prefix1failedlayer0QKV.
CSRs30=00060410 34=0 38=D1000001 3c=0. Bit18AXIINGRESSBADHEADER IS SET,
bit4corebadheader set, bit17stripe1failed, projection0. Core1noerror.
This DIRECTLY confirms malformedRDATA acceptedfromAXI BEFORE FIFOwrite;
not merelybadBRAMreadback/computeheaderinference. AXI RRESP/RLAST/errorflagsclear.
Does NOT distinguish DDRPHY/controller fromPSport/SmartConnectdata path; no
physicalchipfailureproven. Priorfixedbyte2/3corruption supports16bitlane hypothesis.
Next focus UPSTREAM ofQwenDenseDmaInt4FIFO, notmodelarithmetic/FIFObuffering.
No acceptedhardwaretoken/TPS, nofixclaim.

Currentboard008, CPU0HALTED bycapture (allothershalted), noJTAGserver, weights
retained. Output hardware_ingress_diag_008/{workflow_result.json,reload.log,
validation.log,capture.log,bit_sha256.txt}. Automatedworkerfinished. New008LL
neededforfutureconfigurationreadback; metadata006LL nowINVALIDforthisbit.
No furtherPSreset/clockchanges made. Exact serial210512180081;U250untouched.

## LATEST Nov9 15:16: HOST REBOOT interrupted008workflow; recovery ACTIVE

Detectedmonkeyuptime1h41 at15:15, prior60067/60184/preload59530 allGONE.
No008bit existed, bitgenabortedwhiletimingquery; preloadstoppedsecondbank68MiB.
Do NOT claim008programmed. Newhw_server12692 tcp3122; probe showsnoPSU.
Restarted008bitgenfromapprovedfull008DCP wrapper12615, bitgen.stdout reused
(oldlogpreservedbitgen_interrupted_001.stdout), bitgen_resume_001.log.

Recoveryorchestrator13225 resume_ingress008_after_host_reboot.py ACTIVE,
loghardware_resume_20261109_pm/workflow.log. ExactZ19recovery003 -> PSsoftreset
->clearDAP -> cold reviewed1200CL17CWL122T withbit006 -> restartpreloadserver
andfullweightCRC+retention -> restartfinish_ingress008.py automatednewbitreload,
suiteandCSRsnapshot. Eachcriticalstepchecksmarker; failuresstopwithlog. NoU250.
DoNOTparallelJTAGwhilethisactive. InspectrecoverylogFIRST, then008workflowlogs.
BoardstatecurrentlyRECOVERYINPROGRESS, weightsINVALID. Pendingrootcauseunchanged.

## LATEST: route008 ACCEPTED; bitgen + automatic board workflow ACTIVE

Route008 finalreviewPASS: WNS+.171/TNS0 WHS+.010/THS0, all437249netsfullyrouted,
noDRCerror/critical, capture setup+1.002 read+2.678 hold+.036both, noCDC.
platform_ingress_diag_007/full_008/review.txt saved. Bitgenwrapper60067running,
full_008/bitgen.stdout requireDIAGNOSTIC_BITGEN_COMPLETE.

Preloadingweights now withold006 retained DDR1200CL17CWL12 2T/PL200:
hardware_ingress008_preload_001/load_retention.log, python59530. OwnJTAGserver
jtag_ingress008_preload_server.tcl wrapper59357. DoNOTparallelJTAGclient.

AUTO BOARD WORKFLOW python60184 finish_ingress008.py ACTIVE. Waitsbitgenmarker
andpreloadfullCRC+retentionmarker, hashpinsnewbit, stopsONLYownrdiJTAGserver,
PL-onlyreloadpreservingPSDDR, verifiesreloadPASS, startsELF19newserver,
validate_ingress_diag_008.py fullretention+prefix1/arithmetic/blue/Chinese;
onexitstopsownserverandcapture_ingress_diag_008.tcl CPUglobals+CSR30..3c.
Outputs hardware_ingress_diag_008/{workflow.log,workflow_result.json OR
workflow_failure.json,reload.log,validation.log,capture.log,bit_sha256.txt}.
Scriptrejectsambiguousserveridentityandhasdeadlines. NoPSreset/DDRinit/flash.
Next inspectworkflowresult beforeanymanualJTAG or additionalreload. Ifcompleted,
boardCPU0HALTED, newbit008 iff reloadPASS, DDR1200unchanged, weightsretained.
CSR30/34 bit18=badAXIingressheader; bit4=badcoreheader, diagnosticstillpending.
Noacceptedhardwaretoken/TPS yet. Thisautomationcontinueswithoutnewusercommand.

## LATEST: ingress007 synthesis reviewed; fresh route008 RUNNING

Synth007 explicitDIAGNOSTIC_SYNTH_REVIEW_READY,244diagcellsretained, frozenmanifest
exactverified. DRCnoerror/critical; WNS+.475estimated, observationcapture+1.465,
read+3.879; unplacedhold-.105 NOT finalclosure. synthesis_review.txt saved.
Startedfreshimpl_full_008 wrapper52538 usingroute_ingress_diag_full_008.tcl,
platform_ingress_diag_007/route.stdout. NO incrementalcheckpoint. Reportswillbe
full_008. Stopsbeforebitgen; need routedsetup/hold/DRC/CDC/placementreview.
Boardstilldiag006 DDR1200CL17CWL12 2TPL200 CPUhalted; modelsweightsINVALIDdue
completedCPUstress. All24layer+fault/protocoltests source014PASS. Nohardwaretoken.

## UPDATE: source014 full regression PASS

compute_ingress_diag_001/runtime.log nowendsQWEN_ERROR_DIAG_REGRESSION_PASS:
all24layersnormal completed, finalhidden BYTEEXACT existingreference, nofalse
AXIheaderalarm. Protocolsuite+4faultinjections+resetclearPASS. Synth007ongoing.

## LATEST 2026-11-09: CPU1200 stress PASS; AXI-ingress observer source014 tests/synth running

CPU520MiB8patterns3reads completedPASS, allCPUshalted. DDR1200CL17CWL12 2T,
bitdiag006 PL200. Weights OVERWRITTEN bystress, INVALIDuntilreload. NoJTAGserver.
Noacceptedtoken/TPS. DoNOTclaimphysicalchipfaultproven: CPU1200largepatternsPASS
whileFPGA4streamreading failsfixedlogical16bitlane. NeedobservebeforevsafterFIFO.

Created frozen remote source014 copyofsource013; canonicalproductionRTLuntouched.
Timingnote writtenBEFOREedit resume_20261107_pm/ingress_diag_timing_design.txt,
usingactual006WNS+.017/WHS+.010 andworstpaths. OnlyRTLedit QwenDenseDmaInt4:
3bitmodulo5 counter onfifo_push resetCHECK, registeredfour32bit header-invalid
partialchecks plusregisteredvalid, nextcycle stickyerror_detail[18]. No functional
feedback/handshakechanges. Existingparentspropagateall32bits; CSR30/34 bit18 now
meansbadincomingAXIheader (beforeFIFO), bit4 badcoreheader. Maylocalizefault.
No speculativeDDRdelaywrites. Needactualroutedtimingreviewbeforeprogramming.

compute_ingress_diag_001 regression running via run_ingress_diag_tests.sh PID47846.
Protocol/backpressure/busywrite/readdraindescriptor/reset/head testPASS.
Fault1badheaderPASS detail50410 (bit18set), all4fault/resettestsPASS. Normal24layers
runtime.logcurrentlylayer4+; requiresfinalQWEN_ERROR_DIAG_REGRESSION_PASS andbyteexact
cmp againstdecoder_int4_002/final_hidden_prefix1.bin. C++harness verifies no false
bit18 atnormaloutput, addsCSRreads(thuscyclesnotcomparabletooldharness).

platform_ingress_diag_007 SYNTHRUNNING wrapperPID48110. Script
qwen35_platform_ingress_diag_synth_007.tcl uses source014; newobservationregs included
in diagnosticcapture/readtimingreports. Frozen source_manifest.json. Synth-only,
NOauto-route/bitgen/program. InspectDIAGNOSTIC_SYNTH_REVIEW_READY, newpaths,
placementfanout beforefreshroute. Currentboardremains006. GeneratedPSconfig in
platformbasedold800CL10: NEVERuseitsPSinit; retainseparatevalidated1200init.

## LATEST 2026-11-09: DDR1200 model FAILED; pure CPU stress RUNNING, weights overwritten

1200MHz CL17 CWL12 2T did NOT fix inference. Full472MBuploadCRC and452chunks
retentionPASS, prefix1failedlayer0. hardware_jtag_1200_001/capture.log:
CSR30=30410 CSR34=20410 CSR38=D1000003 CSR3c=0; threeQKVstripesbadheader,
core1stripe0finishednormally. Serverrdi44461STOPPED, CPUhaltedthenOCMstressbooted.

Readback hardware_readback_1200_20261109 calibrated1217bitsPASS401frames,
11530FFbits. SAMEfixedlane corruption at1200 as600: threefailingDMAhead_data
mismatches ONLYbytes2,3,10,11. c0s0beat1461 addr804f18b50, c0s1beat1286
addr805008060, c1s1beat2581 addr88500d150. Core1stripe0headexactfileoffset5002ff0.
head_candidates.json anddecoded.json savedremote/local. PLclockrestored01010502.

NOW pureCPUstress run_stress_1200.tcl wrapperPID46837 realrdi46922 running,
loghardware_cpu_stress_1200_001/stress.log. ExistingOCM-only ELF from
cpu_stress_ocm_page_001, MMU/cacheoff, FPGAidle, 520MiBx8patternsx3reads.
At74s round2phase0bank2, nofailureyet. Runtimewritesovermodelmemory:
WEIGHTS NOW INVALID, mustreload+CRCbeforefuturemodelrun. NoJTAGparallelclient.
DDRstill1200CL17CWL12 2T, bitdiag006PL200. Noacceptedtoken/TPS.
Next inspectstressresult; onfailurehostalreadycapturesCPUvsJTAGpages automatically.
Do notcall1200configurationafix; rootcausefixed16bitlogicalmemorylane unresolved.

## LATEST 2026-11-09: DDR1200 candidate ON BOARD; full weight/model suite RUNNING

Offlineps_ddr1200_cl17_2t_002 generatedacceptedDDR4_2400U; actual1200MHz,
CL17 CWL12 2T, controller600MHz PL200 unchanged. Reviewed MicronTable155 and
Z19max1200, 47changedmaskwrites ONLY DDRC/PHYandDDRdivider4->2. InitSHA
5f715c9d88e0453b22715e9218b694b9b763701ac8d0dce0d77ed151e0a22625.
Remote documentedPSreset, PSUrestored, cold_program_ddr1200_cl17_2t.tcl reprograms
SAMEdiagnostic006 SHA d5601c... then vendorinit. ExplicitCOLD_INIT_DDR_PASS and
sampledRW/addressaliasPASS. Next existingELF25 real1MiB copied1000timesCRC PASS.
Logs hardware_ddr1200_cl17_2t_001/{reset,dap,cold,fast_crc}.log. No manualpower.

NOW boardDDR1200 CL17 CWL12 2T (NOT600), bit006 PL200, CPUELF19/GEMreset.
JTAGserver jtag_1200_server.tcl realrdiPID44461 (wrapper44376), ready19019.
Fullsuite python PID44759 resume_20261107_pm/run_jtag_1200_validation.py running.
Output hardware_jtag_1200_001/validation.log. Loading472MBviaJTAG(~10min),
thenfullretention452chunks, thenprefix1/arith/blue/Chinese automatic. Latestcore0
68MiBprogress. DO NOTstartanotherJTAGclient whilethisserveractive. Onfailure
stoponlyownrdi44461 afterclientclosed, usecapture_1200_failure.tcl forCSRs30..3c
andCPUglobals. Needcheckpassedfailurejson andsuitefinalmarker, noacceptedtokenyet.
Currentreadback metadata006stillvalid forbit, but old snapshotsare600training.
Rollback600 requiresremotePSreset+reviewedoldinit, NOTliveDDRclockpatch.

## LATEST 2026-11-09: captured lane-specific data corruption; DDR candidate generation pending

Current board diag006 bit remains, DDR600CL10 2T same training, PL200; CPU0 now
HALTED ELF25 after same-training CPUcopyCRC1000x1MiB PASS. No server/client active.
No DDR PHY settings changed. No new valid hardwaretoken/TPS.

Exported current006 LL at readback_metadata_006/diag006_capture.ll using routedDCP,
no bit/reprogram changes. hardware_readback_diag006_20261109 captures401frames,
11530bits; NEW calibration1217bitsPASS via config/index/busy +47 diagnosticpipebits.
Currentimplementation merged old error_flag_reg_0 alias away; doNOTskip calibration:
updated decoder requires captured diagnostic_pipe match CSRs30..3c if aliasmissing.
Decoder z19/tools/decode_readback.py fixed BRAMregister polarity per official
https://download.amd.com/docnav/documents/XAPP1230.pdf Table1: CLB inverted,
BRAM outputregister NOTinverted. TestsCLB/BRAMfixture, legacy1171CSR, new1217CSR,
intentionallywrongdiagnosticCSRreject allPASS. Oldobservations restrictedCLBunchanged.

Keyevidence head_lane_evidence.json / head_candidates.json:
The post-bad-header prefetched128b head_data can be uniquely matched to expected
weightbeat within DMApostedwindow, modulo5=1. THREE engines differ ONLY bytes
2,3,10,11 of128bitbeat (logicalbyte2/3 ofevery64b); remaining12bytesmatch.
c0s0 nextbeat1871 addr804f1a4f0 observed0f0f153ce1e01ff4e01f00003e2e1d1f
 expected0f0f0019e1e01ff4e01f02ff3e2e1d1f.
c0s1 nextbeat45646 addr8050b54e0 lane matches source -32bytes exactly.
c1s0 nextbeat551 addr884f15270 lane matches source +128bytes exactly.
c1s1 nextbeat9316 addr885027640 FULL16bytesexactfile (readbackpolaritycrosscheck).
Candidate preceding headers at theseaddr-16 are inference fromprefetchprotocol,
notdirect firstbadheader capture. JTAG512bytes startingeachheader ALL BYTEEXACT
sourcefiles. ActualFIFO holdsbadlane, notwhole-beat misalignment. Samebytepattern
as earlier pureCPUOCMfaults strongly suggestsDDR16bitlane/training/accesspath;
notproof physicalchip failure, notabsolute exclusionofRTL. AXIresponseflagszero.
Bothcaptureattempts completeandPL0_RESTORED01010502.

CPU same-training experiment hardware_cpu_same_training_20261109/test.log:
ExistingELF25, source80b700000 alreadyloaded(nohighDDRwrite), verifiedJTAGsource,
1000fast1MiBcopyCRC PASS. DDRnotreset, PLidle. Contextdependentfault persists;
thisPASSdoesNOTclearDDR. Snapshotphy.log all8lanes saved.

Offline DDR1200 CL17 CWL12 2T candidate NOT deployed:
_001 generationfailed at separatelysetting2400R withold800MHzdefaults; discard.
_002 atomic DDR4_2400U +1200+CL17+CWL12+2T generation nowrunningPID43014;
resume_20261107_pm/ddr1200_export_002.stdout, ps_ddr1200_cl17_2t_002.
Need verify generator acceptsbin, actualclocktimings and Micron/board ratingsbefore
anyhardwareuse. Current600remains. Existingrecovery003+PSsoftresetavailable.

## LATEST: diagnostic006 ON BOARD; direct sticky BAD WEIGHT HEADER on all4 QKV stripes

Full006 bitgen success, SHA256 d5601c755c9afade21c9d31daecaf5333eb8010c3b7a4227a22b1baf76506acd.
PL-only reload explicitPASS, allsavedPS/DDRregs unchanged. Newbitprogrammed!
ELF19 server jtag_diag_006_server.tcl started, full452chunkretentionPASSbothbanks,
prefix1failed runner_error1 at layer0/mode4. Stoppedserver actualrdiPID35461,
capture_diag_006.tcl completed; CPU0HALTED othershalted noJTAGserver now.
hardware_diag_006/capture.log: CSR30=00030410 CSR34=00030410 CSR38=D1000003
CSR3c=0. Decoding: bothcores bothstripes error, projection0QKV, bad-headerbit4;
no quantnonfinite/geometry/RRESP/RLAST flags; topAXIflagszero. This DIRECTLY
confirms coreobserved malformed weightheader, not merely priorreadbackinference.
Still DOES NOT distinguish actual DDR data vs downstreamFIFO/dataalignment.
No valid token. Latestbitdiffersprior004 now; OLD004readbackLL NOT valid on006.
Need next inspect header data/address path; future006readback requires006LL.
Weights preserved CPUCRCpass beforecompute. No sourcefunctionalRTLchanges yet.

## LATEST: calibrated output-head capture succeeds; one of four DMA stripes failed

hardware_readback_head_20261108 retry capture PASS188frames3508FFbits,
CSRcalibration1171bitsPASS; finally PL0_RESTORED01010502 CPUremainsHALTED.
Local decoded.json/txt saved. Outputhead nonfinite=0, failed=1, finished=3.
Core1 seen124160 (complete); core0 seen17745. Only core0 stripe1 DMA error=1,
core_finished=1 issue_left2128128; other3DMA error=0 issue_left=0.
Leafcore error0 may be cleared by failed-reset; not evidence no coreevent.
No valid token, final precise rootcause still unconfirmed. Newbitgen running.

## LATEST 2026-11-08: full006 route accepted, bitgen running; failure NOW output head

Fresh impl_full_006 finished: fully routed436962/436962, zero routing errors,
WNS+.017/TNS0 WHS+.010/THS0; capture setup+.423 read+2.774 hold+.015both.
DRC no Error/Critical Warning, CDC no crossings. Review saved full_006/review.txt.
BITGEN now nohup PID23980 at platform_error_diag_005/full_006/bitgen.stdout,
script resume_20261107_pm/bitgen_error_diag_full_006.tcl. Require explicit
DIAGNOSTIC_BITGEN_COMPLETE then hash/artifact checks before PL-only program.
Do NOT use generated PS init; preserve DDR600CL10 2T. No new bit programmed yet.

Weight load and all452CRC chunks retention PASS. Prefix1 on original004 failed
runner_error1, but IMPORTANT CHANGE: layer_index=24 (0x18), mode=1 OUTPUT HEAD,
NOT first-layerQKV this time. All24 layers completed, no token generated.
Hardware hidden1024allfinite; vs same248045 input RTLreference relL2 .000612502,
maxabs .000879213; NOT byteexact(all1024words differ), no end-to-end acceptance.
Saved hardware_resume_20261108/final_hidden_comparison.json and capture.log.
Stopped own JTAG server PID12603 after client closed; CPU0 nowHALTED, allidle,
weightsretained. No active mailboxserver; do NOT assume oldPIDs active.

Outputhead readback hardware_readback_head_20261108: first frames failed because
far_list missing0x prefixes, finally thaw RESTORED01010502. Fixed separate
far_list_retry.txt; retry_frames.txt capture currently running (session4845),
3508LLbits188frames; require retry_readback.log finalPL0_RESTORED before newJTAG.
csr.json savedall64config for decoder calibration. Source readback_source_003.
Need decode with z19/tools/decode_readback.py --qwen35-csr csr.json, inspect
output_head error/failed/nonfinite/seen anddenseDMAcursor/core_finished.

## LATEST 2026-11-08 11:43: Z19 remotely recovered; full weight upload running

Recovery003 reflash restored PSU. Read-only regs showed cold/uninitialized DDR.
Issued documented PS soft reset, cleared DAP (explicit marker), then existing
cold_program_ddr600_2t.tcl: QWEN35_INT4_COLD_INIT_DDR_PASS and sampled RW/alias PASS.
Board NOW original production004, DDR600CL10 2T, PL200, ELF19 JTAG mailbox runner,
GEM3 held reset. No manual power action, no U250 mutation.
JTAG server resume_20261107_pm/jtag_resume_20261108_server.tcl wrapper PID12518,
READY on127.0.0.1:19019. Weight uploader PID12721 running load_resume_20261108.py;
it ONLY loads weights and full retention checks, no inference. Log
hardware_resume_20261108/load_retention.log, expected final marker
JTAG_WEIGHT_LOAD_AND_RETENTION_PASS_NO_INFERENCE. Check failure.json too.
Do not open another JTAG client while server is running. Stop only own server
before future PL-only reflash. Reflash later must preserve initialized DDR.
Fresh impl_full_006 still running; see prior note. No new diagnostic bit yet.

## LATEST 2026-11-08 11:40: incremental route005 REJECTED; fresh impl_full_006 running

Full report review found PDIL-1 invalid SLICE_X64Y467 HFF2 site configuration,
RTSTAT-2 eight partially routed nets and RTSTAT-11 eighteen invalid site warnings.
WNS +.031 / WHS +.001 and zero TNS/THS DO NOT qualify this checkpoint for bitgen.
No diagnostic bit generated or programmed. Do not use route005 READY marker alone.
Preserved failed impl_1. Started fresh impl_full_006 in same project from unchanged
synth_1/source013, same flow/strategy/constraints, NO incremental checkpoint.
Script resume_20261107_pm/route_error_diag_full_006.tcl adds blocking DRC gate.
Log platform_error_diag_005/route_full_006.stdout; reports will be full_006/.
nohup wrapper PID10204. Explicit FRESH_IMPLEMENTATION_NO_INCREMENTAL_CHECKPOINT
seen; child implementation started. No RTL changes this turn.

Monkey rebooted at about11:34; prior board state must NOT be assumed retained.
Restarted hw_server tcp3122 PID10776. Read-only probe shows exact Z19 PS TAP,
PMU and PL but no PSU/A53. U250 untouched. Programming hash-pinned independent
recovery003 via existing recovery_program_20261107.tcl, log in
hardware_resume_20261108/recovery_program.log. Next: verify program marker,
existing reset_bridge.tcl, clear_dap_if_needed_after_reset.tcl, then reviewed
600CL10 2T cold init if PS recovered. Weights require reload after reset.
No accepted INT4 token or throughput yet.

## LATEST: diagnostic005 synthesis reviewed; incremental route RUNNING

platform_error_diag_005/synth.stdout DIAGNOSTIC_SYNTH_REVIEW_READY, 202diagnostic
FFs retained. SynthWNS+.475 (estimated), observationcapture+1.140, read+3.895.
Unplacedhold-.105 NOTfinalacceptance. DRC80warnings464advisory noerrors/critical.
BRAM374+18 DSP658 unchanged. Source_manifest exact verified. Reviewtxt saved.
Startednohuproute PID310601 at~00:47 Nov8:
Vivado -source ../resume_20261107_pm/route_error_diag.tcl
logplatform_error_diag_005/route.stdout. Reusesplatform_int4_004/platform_routed.dcp
viaINCREMENTAL_CHECKPOINT. Stopsafterroute+timing/DRC/CDC/placement reports,
NOTbitgen/program; needexplicitDIAGNOSTIC_ROUTE_REVIEW_READY_NO_BITSTREAM and
routedsetup/hold+newobservationpaths+CDC inspectionbeforebitgen.
DoNOTextendMLP/fullleafdiagnosticsnow: calibratedcurrentreadbackconfirmsfailure
onlinearQKVprojection0, all4stripes, coveredbycurrent005. No source014 created.
Boardstilloriginal004, DDR600CL102T, PL200 restored, CPU0ELF26inactiveerrorloop,
noJTAGserver. FullweightCRC passed againbeforecurrentreadback; noacceptedtokens.

## LATEST: calibrated current PL readback narrows to QKV INT4 weight stream

Synth005stillrunningpost-synthnetlistlink/report (nohup303316), no route launched.
40cycle accumulator latency isolatedsimulation compute_error_diag_acc40_001 also
PASS4faults+resetclear+normal24layers byteexact. source013synthfrozenunchanged.

Found/reusedexisting provenreadbacksource001/LLmetadata (oldhistory priorMLPerror).
Createdreadback_source003 ONLYcapture_clock global runner_active addresschanged
ELF7 b17360 -> ELF26 411340 (nmverified). No readbackJTAGprotocolchange.
RebootedonlyELF26 viajtag_readback_current_server.tcl, samebit004600CL102TPL200,
fullretentionbothbanksPASS thenprefix1 againerror1. Savedall64configCSRs +status.
Stoppedserverrdi307801; captured160frameswithfreeze/finallythaw:
hardware_readback_current_003 decodedCSR1171bitsPASS,1952FFbits.
Bothcoreslinear_engine/INT4dual/all4DMAengines error1, core_finished1.
NoMLP/fullerrorinthissnapshot. Current005diagnosticscoverthispath; no needextend.

hardware_readback_linear_004 selectionregexmissedleadingdotin .linear_engine,
soonlysame1952bits; notadditionaldata. Keptasvalidbutuninformativerepeat.
hardware_readback_linear_005 correctedselectionSLICE-only,166frames,2825bits,
1171CSRcalibrationPASS. Bothcoreprojection0 (QKV); all4DMAcore_finished1,
issue_leftnonzero, FIFOreadpointerwellpast1: suggests earlycorebadheader during
weightstream ratherthan initialinputquantization. DIRECTcausestickylatchstill
needed; originalcoreerrorresetbyDMAfailed logic so0doesNOTmean no coreerror.
Seeinterpretation.json forINFERREDcandidatebadheaderaddresses, notproof.
DO NOTtrustoldhead_dataBRAMoutputdecodewithoutseparatecalibration: currentdecoder
invertsallLatchentries; knownCSRcalibratesCLBFFonly. Newextra regsselectSLICE only.
AllreadbacksrestoredPLclock01010502; CPU0resumedELF26inactiveerrorloop, noactiveJTAG
server now. Existingweights retained. Noacceptedhardwareinference/TPS.

## LATEST 2026-11-08: diagnostic RTL regression PASS; synthesis running

User asks why not fixed: explained currentINT4 highperformancebit004 notaccepted,
old/partialpasses notend-to-endcurrentacceptance. Continueautonomously.
CPUparamELF26 failedfirstlayeratPL200, CPUcacheconstants2015488bytes exactexpected.
PL100 samebit004+ELF26 alsofailsfirstlayer, fullretentionPASSagain. Capturedlogs
hardware_jtag_cpu_params_001 andhardware_jtag_pl100_001. PLclockRESTORED200MHz,
restore200.log explicitPL200_RESET_IDLE_DDR_PRESERVED. DDR600CL10 2Tstill,
allCPUshalted, GEMreset, noactiveJTAGserver, fullweightsretainedbutnotfreshlychecked.
No validhardwaretoken/TPS.

Read/applying /Users/shliba/.codex/skills/fpga-rtl-timing/SKILL.md.
Diagnostic-only source_013 (localdiagnostic_source_013) copiedexactsource_011 then
8module observationedits; canonicalproductionRTL NOTmodified. Timingplanwritten
BEFOREedits resume_20261107_pm/error_diag_timing_design.txt. 200MHz5ns,
originalWNS+.015/WHS+.010; nofunctional handshake/arithmetic changes.
NewreadonlyCSRs0x30 core0details,0x34core1,0x38summary(signatureD1highbyte),
0x3cAXIresponseflags. StickyflagsresetonlycoordinatedPLreset,<=8cyclepipeline.
Detailsbits:0DMAgeometry,1RRESP,2RLAST,3quantnonfinite,4badweightheader,
5coregeometry,6dualgeometry,7dualindex,8dualcount,9linearattentionerror,
10projectionerror,13:11projectionindex,16stripe0error,17stripe1error.
Summarybits1:0linearcores,3:2fullcores,5:4MLPcores,6joinindex.
Interfacebits0/1mainRRESPcores0/1,2/3stripeRRESPcores0/1,4parameterRRESP,5/6BRESP.

compute_error_diag_001 testsPASS: existinghostDMA protocol/backpressure/drain,
fault1badheader(10410),2AXIRRESP(10402),3NaNquant(30408),4geometry(440),
resetclearall, normal24layerfinaloutputBYTEEXACToldreference; nofalsediagflags.
Runtime.log explicitQWEN_ERROR_DIAG_REGRESSION_PASS. source_013cpps frozen.

ACTIVE Vivado synthesis via nohup pid303316, platform_error_diag_005/synth.stdout,
scriptqwen35_platform_error_diag_synth_005.tcl. StopsAFTERsynth+reports forreview,
NOTauto-routeorprogram. Need requireDIAGNOSTIC_SYNTH_REVIEW_READY theninspect
newcapture/readpaths/structuralregs beforeimplementation. Sourcehashmanifest
platform_error_diag_005/source_manifest.json. BuildusesexistingBD004 unchanged;
DO NOTusegeneratedPSinit (old800CL10): eventualPL-onlyreloadpreservesvalidated
600CL10 2T externalinit. No diagnosticbitgeneratedyet.

## LATEST 2026-11-08: FULL WEIGHT CRC PASS, first compute fails; CPU params A/B

hardware_jtag_600_fresh_001: all472166400bytes writeCRC PASS (596.375s),
452chunks fullretention PASS (14.072s). prefix1FAIL runner_error1, CSR0xe,
DMA idle, runnerlayer0 position0 phase5, generated0. mode4 (normal decoder),
lastparameterDMA address804bca000 words1024 target100400; parameterDMA completed.
Input embedding1024 FP32 words byte-exact reference (embedding_comparison.json).
Hardware error occurs during firstlayer computation, not hosttokenization.
Existing compute_host_dma_runtime_001/test.log simulation24layers bitexact PASS.
Stopped JTAGserverrdi297611, haltedCPU; capture.log/runner_hidden.bin/layers.bin saved.

ELF26 runner_source/software_026_cpu_params (SHA e095b2d1e11ecbf21a5eedb7dac01683d83f248246711d0bfd6e80638ec30c50)
changes ONLY runner_dma=0 in load_plan, CPU streams constants to samebit004.
No production RTLchange. pulse_pl_idle.tcl verified allCPUshalted, DMAidle,
pulsed existingPLresetGPIO31, exactPSDDR/clockstatepreserved andCSRready8 PASS.
Weights retained. jtag_cpu_params_server.tcl currentlybooting (ELF26), then
run_cpu_params_validation.py checks fullretention beforeprefix/arithmetic/blue/Chinese.
Outputhardware_jtag_cpu_params_001. No acceptedinference/TPSyet.

## LATEST: fresh600 real1GiB PASS; fullweights + inference validation starting

hardware_ddr600_2t_003/real_fast.log explicitBSP_FAST_CAPTURE_1000MB_PASS;
ELF25 unchanged,1000 rounds on previously failing1MiB, round999/status2.
This is after independentfullPSreset and same600CL10 2T init; prior6002T
intermittentfailures remain valid. DoNOTclaimfixed based onthisPASS.
New JTAGserver run_jtag_600_fresh_server? Actualscript jtag_600_fresh_server.tcl,
active session14010, loghardware_jtag_600_fresh_001/server.log. UsesELF19.
Next/ongoing run_jtag_600_fresh_validation.py: full472MB upload, retentionCRC,
prefix/arithmetic/blue/Chinese generation. No model/TPS resultyet.
533 CL10 2T candidate003 timedout round0; doNOTpromote533. Board6002T now.

## LATEST: DDR533 fast test TIMEOUT; restored600, fresh comparison RUNNING

hardware_ddr533_2t_003/real_fast.log: status1 round0 after300s, CPUcannotstop.
NotPASS. cpu.log PC102180 inside fastcopy loop; generalregs unavailable (Running),
no reliable ESR captured. inspect exited (no register match sys); no activeinspect.
Remote fullPSreset successfully restored600CL10 2T using existing candidate001.
hardware_ddr600_2t_003/cold.log explicitQWEN35_INT4_COLD_INIT_DDR_PASS.
Now run_real600_fresh_fast.tcl reloads same1MiB then sameELF25, no priorstress,
to distinguish clock effect vs fresh initialization/context. Active log
hardware_ddr600_2t_003/real_fast.log. No hardware model acceptance / TPS.
533003 safeinit generation doesNOT establish reliableCPUaccess. Do not promote.

## LATEST: actual DDR533 initialized; real-weight repeated CRC RUNNING

Candidate003 ACT_DDR_FREQ_MHZ=533.333313, controller266.666656,
DPLL FBDIV64 DIV2=1 DDRdivider4. Generated from Vivado BASIC_CLOCK override.
Only DPLL consumers GDMA/GPU/DPDMA reduce600->533; PLclk unchanged.
Full PSreset+production bit004+vendor init PASS, DDRsample PASS.
Logs hardware_ddr533_2t_003/{reset,dap,cold}.log.
Currently run_real533_fast.tcl (session79548) writes exact known failing1MiB to
0x80b700000, JTAG verifies source, runs unchanged ELF25 1000 copy+CRC passes.
GEMheldreset. Result real_fast.log; MUST check explicit PASS before fullupload.
New jtag_533_server.tcl/run_jtag_533_validation.py prepared, NOT started yet.
533 candidates001/002 rejected (actual480). No model/TPS acceptance yet.

## LATEST: ELF24/25 FAIL; actual-clock review ongoing (2026-11-07)

Board remains DDR600 CL10 CWL9 2T, production bit004; CPU0 halted after ELF25.
GEM3 held reset; no inference / TPS accepted, no active JTAG mailbox server.
ELF24 buffered 1000 MiB PASS, direct CRC fails round405 with ae0b7d4d.
ELF25 fast copy+CRC fails round826 with same ae0b7d4d. Captured snapshot CRC
 a6fe51ba, 32 bad bytes, all lanes2/3. Block dc000 bad16bytes exactly matches
 expected source cc000 (64KiB earlier). Replacing only dc000 produces CPU badCRC.
Extra snapshot block20b00 retains previous stress pattern in same lanes.
Repeat JTAG snapshot unchanged; high DDR source exact expected CRC5ff694cf.
See runner_software_025_fast_capture/{lane_evidence,comparison,recapture_comparison}.json.

Requested533 candidate001 actually DDR480 (controller240, DPLLfb72/div5):
REJECTED, never deployed, CL10 tCK exceeds Micron1.9ns max.
Candidate002 direct FBDIV64 setting was overwritten by automatic clock calculation;
REJECTED too. Candidate003 offline generation uses BASIC_CLOCK override, FBDIV64,
DDRdivider4; MUST check generated actual clock and all changed clock consumers
before any board deployment. Generation session75367; gen533_override.stdout.
No production RTL edits. Continue autonomously.

## CURRENT: 2T NOT finalfix; realweight CRC persists; BSP capture running

hardware_jtag_2t_001 fullupload FAILED at0x80b700000 (offset183MiB), CPUCRC
 ae0b7d4d expected5ff694cf. GEM3heldreset, no inferenceactive.
StoppedownJTAGserverrdi289049; captured1MiBJTAGreadback: exactexpected,
0badbytes. Mailboxinputaddr/len correct, outputbadCRCconfirmed. Files
hardware_jtag_2t_001/{capture.log,failed_readback.bin,expected_failed.bin,
comparison.json,failure.json,validation.log}. Two2TpatternstresspassesdoNOT
establishrealmodelmemorycorrectness; nohardware/modelacceptance.

cpu_crc_ocm_2t_real_001: sameexisting1MiBnotrewritten, freestandingOCMcode/stack,
MMU/I/Dcacheoff;1000bufferedcopiesCRC+1000directCRC=2000MiB PASS.
Thus next isolatefirmwarecontext vsactualdatapath. ARMdocsconfirmMMUoff
Device-nGnRnEdata;https://documentation-service.arm.com/static/63a43e333f28e5456434e18b
ELF23 runner_source/software_023_jtag_strong changesONLY highmodelmapping
NORM_NONCACHE -> STRONG_ORDERED (BSPDevice-nGnRnE), othercode/stackcached.
GEMheldreset. repeat_real_crc.py repeats op2 same1MiB: FAILED iteration61,
againCRCae0b7d4d;61completed,1.935s. hardware_jtag_strong_001/repeat1000.json.
ChangingmemoryattributesaloneNOTfix. Stoppedserverrdi290861.

NOW ELF24 runner_source/software_024_bsp_real_capture:
SHA a35eeca1e54ab97d371e5b69cd33cb3b362c93e5232d5c084bf2294bba044dfb.
BasedELF23; transplantsEXACTOCMrealweightchecker+expected256pageCRCtableinto
BSPenvironment (code/stackDDRcached,highmodelSTRONG_ORDERED,OCMbufferNC).
NoGEM, noJTAGmailboxloop. 1000bufferedcopyCRC then1000directCRC; firstfailure
copies4KiBbufferatfffd0000 andflags0xffff0000. ActiveXSCTsession49169,
logrunner_software_024_bsp_real_capture/run.log, scriptrun_bsp_real_capture.tcl.
IfFAILcheckphase/round/block/expected/actual andfailed_buffer.bin; compare
hostCRC+expectedmodelpage toseparatedatacorruptionvsbadexpected/CRCcalculation.
IfPASScontextcomparisoninconclusive; doNOTclaimfix. Server19019notrunning.
NoPHYdelayadjustmentperformed; vendorreadeyetoolonlyreviewed.

## CURRENT: JTAG2T full validation RUNNING, GEM3 explicitly heldreset

StoppedfirstJTAG2TserverrdiPID288699 beforeanyload, added GEM3 reset bit3 at
ff5e0230 afterhaltingallCPUs andbeforeELF19load. This preventsoldnetworkDMA
fromwritingoldRXbuffersduringnoGEMisolation. ActiveforegroundserverSSH77692,
log hardware_jtag_2t_001/server_gem_reset.log showsGEM3_HELD_IN_RESET andREADY.
ActivevalidationSSH53021 runsrun_jtag_2t_validation.py; output
hardware_jtag_2t_001/validation.log. First1MiBwrite+CPUCRC passed; fullupload
currentlyunderway. DoNOTstartanotherJTAGclientwhilethisserverownsdebugport.
Checkvalidationcompletion/failurefirst. No productioninferenceaccepted/TPSyet.

## CURRENT: 2T memory stress passes but network still fails; JTAG validation next

Two independent2T eightpattern520MiB runsPASS, fresh1T recheckFAIL. DoNOTclaim
all memory/board fixed: realnetworkupload failed evenon2T.
- network001 neverloaded: boothelper omittedexistingGEM3init, PS DDRpreset
  intentionallyENET3disabled; PCdetect_phy, GEMversion0. Fixedhelperbycopying
  exactnetwork_init/mdio helpersfromcanonicalnetwork_jtag.tcl, PHY1id22:1622PASS.
  ESR1fe00000 inthatstartupdumpwasSTALE; actualPCwasdetect_phy failureloop.
- network002 ELF14normal: first64KiBwritespass; uploadtimeout~171kBACKED,
  CPUinmain/XTime_GetTime, GEMFCS/symbol/overrun/etc0. No inference.
- builtELF22 normalFPGAparamDMA plusONLY2..4MiBRXpool/heapNormalNC.
  SHA05d8d83470491a61fe1135d885ea0407bb28ccef0b53b14e14d922d70e68afc3.
  network003 alsofailed~81kBACKED; CPUCAUGHTsynchronousfault:
  PC10f4b8 Xil_SyncErrorHandler, ELR101138(do_memp_malloc_pool),
  ESR96000004, FARfbffffffff7fffff. ThusRXNCnotfix; poolpointercorruptionpersists.
  network003/{cpu.log,gem.log,failure.json}, source/ELF22frozen. Donotpromote22.

NOW existingnoGEM JTAGELF19 booting in hardware_jtag_2t_001/server.log.
XSCTserverforegroundSSHsession56978, localhost19019. RequireREADY thenrun
python3 -u resume_20261107_pm/run_jtag_2t_validation.py > hardware_jtag_2t_001/validation.log.
UsesoriginalELF19 SHA f276... normalcachedcode+params, highmodelNC, OCMmailbox.
Willloadfullweights1MiBchunks+fullretentionCRC+prefix/arithmetic/blue/Chinese.
Capturefirstfailure; no retriesconcealingCRC. No currentvalidmodel/TPS.
GEMenabledfrompriorstartup butELF19doesnotinitialize/serviceit; mayneed explicitly
quiesceGEM DMA forstrictnoGEM isolation (originalJTAGserverdoesNOTdoit).
No productionRTL/code changes thisturn; onlyfrozendiagnostics andinitcandidate.
Userrequestsautonomouscontinuation; doNOTendafterintermediateresult.

## CURRENT: 2T independently PASS twice, normal network ELF14 booting

hardware_ddr600_2t_002/stress.log explicit
STRESS_520M_8_PATTERNS_3_READS_PASS. SecondindependentPSreset/training,
sameexactELF/data/addressrange. Combinedtwo2Truns32.5GiBread/writePASS.
Interveningfresh1T recheckFAIL => evidencefor2Tconfigurationimprovement.
Precisephysicalmechanismnotisolated (threegeneratedtimingchanges).

NOW boot_tcp_normal_checked.tcl loading SHA05ae... ELF14 withTCP/IPsoftware
checks andnormalFPGAparamDMA (no CPUparam/auditprofiling). Output
hardware_ddr600_2t_002/boot_network.log. RequireTCP_NORMAL_ELF_STARTED.
Then run python3 resume_20261107_pm/run_post_memory_validation.py, redirectto
resume_20261107_pm/post_memory_validation.log (outdircreatedbyscript).
Fullupload472166400bytes, perwriteCRC, independentfullretentionCRC, then
prefix1/arithmetic/blue8/blue32/Chinese withnormalresidentrunner. NoTPSyet.
DoNOTstopatmemoryPASS; userexplicitlyrequestsautonomouscontinuation.

## CURRENT: A/B/A supports2T timing fix; second2T coldrestore underway

Original1T pure stress failed repeatedly in logical byte lanes2/3.
2T001: eightpattern/threefullreads520MiB PASS (16.25GiBtotal traffic).
Fresh1T recheck afterfullPSreset/retraining FAILED firstpattern/firstread:
hardware_ddr600_1t_recheck_001/stress.log at0x881278040,
expected44eb56f5a6a0d82c got44eb56f5c056d82c. Again bits16..31.
Readtaptraining2/3 sameaspassing2T, writesmalltapdifference. Failure evidence
andCPU/JTAGpagecaptures preservedlocally+remote. No permanentchipfaultclaim.

NOW restore exact2T e683... init in hardware_ddr600_2t_002:
strong_reset_upload_002 -> clearDAP -> cold_program_ddr600_2t.tcl.
AfterexplicitCOLD_PASS, run read_phy600 and run_stress_2t_retry.tcl withsameELF.
IfPASS, boot_tcp_normal_checked.tcl (ELF14 SHA05ae...), then
run_post_memory_validation.py (createshardware_post_memory_network_001).
This performsweightload64KiBchunks + fullretentionCRC +prefix1/arithmetic/
blue8/blue32/Chinese. Allruntimehelpers alreadyprepared; DO NOT awaitusercommand.
No newmodel/TPSresults yet. Currentworkingconfig2T restorationinprogress.

## CURRENT: 2T full stress PASS; fresh1T A/B recheck RUNNING

hardware_ddr600_2t_001/stress.log explicit
STRESS_520M_8_PATTERNS_3_READS_PASS. 520MiB x8writes x3reads =16.25GiB
combined traffic, noerrors. Matching code is cpu_stress_ocm_page_001 ELF.
PHY snapshot in hardware_ddr600_2t_001/phy.log; differs onlysmalltrainedtap
values vs prior1Tbad (phy_diff.txt savedlocal). This alone is NOT proof2Tfix.

Then fullremotePSreset and restore ORIGINAL1T edc65... ps_ddr600_cl10_001,
bit004unchanged; hardware_ddr600_1t_recheck_001/cold.log explicitPASS.
Read-only PHY snapshot then SAME stress nowrunning with output
hardware_ddr600_1t_recheck_001/stress.log (first60snoJTAG).
Next: inspectresult. If1Tfailthenrestore2Tinfreshdir002, verifycold andmemory,
then networkweights+retention+modelcases via prepared run_post_memory_validation.py.
If1Tpass, investigate retrainingconfound ratherthanclaim2Trootcause.
No model has yet run, no new TPS. Do not stop at this intermediate result.

## CURRENT: DDR600 CL10 2T controlled test running, not yet accepted

Vendor-generated 2T init ps_ddr600_cl10_2t_001/psu_init.tcl SHA
 e68322d9e6b43998bd7e4a97671c777381a97f53b85e5f57fc6c0fd9c9c91d78.
Only3 generated mask writes changed vs1T: MSTR bit10, DRAMTMG0 WR2PRE b->c,
DRAMTMG1 RD2PRE2->3. PHY DCR stays0800040c per unmodified generator (PUB
training2T bit stays0); do not hand patch it. Actual MSTR2T asserted afterinit.
Original1T edc65... preserved. Firstoffline launcher used -tclargs incorrectly
before-log flags, failed beforegeneration; corrected retry completed.

hardware_ddr600_2t_001/{reset.log,dap.log,cold.log}: full remote PSreset,
production bit004 unchanged, valid600CL10, explicit COLD_INIT_DDR_PASS.
SAME cpu_stress_ocm_page_001 ELF; stress.log currently passed rounds0,1,2,
round3 underway (8 patterns,3 complete reads each,520MiB). No conclusion yet.
Next require final PASS, then restore1T with freshPSreset/retraining and run
same test to separate2T effect from incidentaltraining improvement.
NO inference boot while stress running. boot_tcp_normal_checked.tcl prepared
for later, NOTRUN. Host weights/plan qwen35_load --verify-only passed.
Network172.31.209.19 route enp4s0 source172.31.209.85. No currentweightsvalid.

Vendor zynqmp_dram_test read-eye sources copiedlocally under vendor_dram_test_001
for review only, NOTRUN (it mutates perlane delays, must restore afterwards).
Z19 manual pages10-15 extractedto resume_20261107_pm/z19_ps_ddr_pins.txt;
confirmslogicalDQS2/3 andDQ16..31 PS pin names; chip reference mappingnotgiven.

## CURRENT: four pure-memory failures isolated to logical byte lanes 2/3

All runs use valid DDR600 CL10, production bit004 idle; no model or GEM.
520 MiB immediate/30-second retention test PASSED but repeated traffic FAILED.
Evidence resume_20261107_pm/stress_failures.json summarizes first three runs.
- full: 0x8896f8040, CPU XOR 62f20000 vs expected; JTAG page correct.
- quiet (no JTAG first60s): 0x8896f8000, XOR23920000; JTAG page correct.
- live (JTAG reads BEFORE CPU halt): 0x80824c000, XOR61b60000;
  entire JTAG page correct while CPU still spinning in OCM. Thus halting CPU
  is not needed for correct JTAG readback. Repeated CPU reads wrong8/8.
- page capture: firstpattern third read, 0x88c0e8000, XOR21ee0000.
  CPU copies complete4KiB page into OCM immediately on failure. Host checks:
  CPU page differs in12bytes, exactly byte offsets2,3 of first6 64-bitwords;
  other4084bytes correct. JTAG fullpage BEFORE CPU halt all4096bytes correct.
  cpu_stress_ocm_page_001/{run.log,cpu_page.bin,failure_page.bin,
  expected_page.bin,cpu_vs_jtag.json,expected_comparison.json,phy600.log}.

Strong evidence of independently reproducible underlying memory-access fault,
not merely model/INT4 arithmetic/ethernet. Exact physical cause NOT established;
logical byte lanes2/3 suggest examining corresponding DDR PHY/board mapping,
read gating/timing and controller configuration. Do not label broken DRAM or
RTL proven. No DDR timing registers changed this turn. Pure tests disable MMU,
I/Dcache and run code/stack from OCM. Compiler disassembly confirms rereads LDR.

PHY600 snapshot: PGSR0=80004fff (training completion not memory acceptance).
DX2/3 GTR=00020003, LCDLR1=84; other lanes stored for comparison. No speculative
PHY register patch applied. Next inspect trained margin/config/physical mapping
and perform a controlled configuration A/B with this reproducer before inference.
Board CPU0 HALTED after final test; all tests finished, no validation/server active.
Weights overwritten by memory patterns: MUST reload+verify before inference.
No new token/s. Earlier CURRENT headings below are historical/superseded.

## CURRENT: 2026-11-07 full-range OCM stress reproduces CPU read mismatch

cpu_retention_ocm_full_001 passed 520 MiB immediate + 30-second retention.
Two high banks each 256 MiB and low bank 8 MiB. ELF SHA
0c7582c42b8a1ef5816442ecd19d4e207f7f94ac469bd90c83665886c4d62794.

cpu_stress_ocm_full_001 uses same regions, 8 changing patterns, 3 full reads
per write. FAILED first pattern, first read, bank 2 at 0x8896f8040:
expected 47e956f5a1a6d82c, CPU read 47e956f5c354d82c; 8 immediate
CPU rereads all same incorrect value. No model/GEM/inference running;
code/stack in OCM, MMU and I/D caches disabled. Test stops first failure.
JTAG afterward read correct word and entire 4 KiB page exactly matched
independent host-generated expected data (comparison.json: zero bad bytes).
Thus this failure does NOT establish permanent stored corruption.

Without DDR rewrite or PS reset, cpu_stress_reread_001 reset CPU0 and loaded
OCM-only read program: 4096 reads all correct, SCTLR_EL3=00c52838 confirms
M/C/I clear. This narrows to intermittent CPU/read-path behavior but does
NOT isolate PHY/controller/SoC or exclude all software initialization causes.

NOW cpu_stress_ocm_quiet_001/run.log: same stress ELF, no JTAG requests for
first 60 seconds; afterward 30-second polling. Check explicit final marker.
No production source changes, no model accuracy acceptance or measured TPS.
Earlier CURRENT headings below are history.

## CURRENT 2026-11-07: remote recovery and 24 MiB retention test PASS

Independent recovery003 PL bridge successfully read LPD reset registers with
RRESP OKAY, then reset_bridge.tcl set volatile alternate JTAG boot and requested
PS software reset. PSU/APU debug restored; no manual power cycle required.
Evidence: hardware_retention_600_001/bridge_probe.*, bridge_reset.*,
bridge_reset_dap.log. DDR600 CL10 initialization now completed with explicit
QWEN35_INT4_COLD_INIT_DDR_PASS in hardware_retention_600_001/cold.log.

run_retention.tcl completed: auto-refresh enabled (FD070060=0).
Immediate 24 MiB verification and verification after 30 seconds idle PASSED.
Explicit RETENTION_24M_30_SECONDS_PASS; CPU0 halted at end.
This limited test does not clear earlier intermittent CRC/one-bit faults.
Next: broaden controlled memory stress across full weight ranges, preserve
first failing address/data and distinguish stored corruption from CPU read errors.
No inference acceptance or new TPS measurement; no weights resident/validated.
All earlier CURRENT sections below are chronological history, superseded here.

## CURRENT: recover missing PSU after second DDR800 attempt

hardware_jtag_ddr800_002 trainingcompleted (PS_INITIALIZATION_PASS), but
FIRST DDRsamplecheck timedout reading0x7ffffc00 (APtransactiontimeout).
NoELF20serverorfullclientstarted. FailedDDR800configurationmustnotbeused.
Attemptedrestore600CL10 viahardware_retention_600_001 failedbeforePSreset:
select_z19PSU foundnone. ThereforeboardhasNOTyetreturnedto600.
NOW ownrecovery_program_20261107.tcl reflashindependentrecovery003 at5MHz,
loghardware_retention_600_001/recovery_program.log; chainedread-onlyprobe
recovery_probe.log. ForegroundSSHcurrentlyactive. FIRSTcheckcompletion.
DoNOTaskmanualpowercycle. IfPSUrestored, strongsoftreset->DAPclear->
cold_program_ddr600_cl10.tcl requiredbeforememorytests. Ifnotrestored,
independentPLbridgeisavailablebuthasNOTyetprovenLPDresetpath; onlyuseafter
successfulread-onlyidentity/registerprobe. NeverassertFPDbit9withoutreleasepath.

PreparedNOTRUN: cpu_retention_ocm_001 OCM-only24MiB data retention test.
SHA4e80c5b4afaf9ddfea205733f551461041c567bde270ea26f8c0d64c52c8f2c3.
8MiB each at08000000,800000000,880000000; pseudorandom64-bitstores;
immediateverifythen30sidlehost-controlledOCMflagthenverifyagain.
run_retention.tcl firstrequiresliveauto-refreshenabled,DDRnormal,computeidle.
Mailboxffff0000 magic52544e31,state1running/3idle-ready/2pass/bad00001fail;
phaseword2,bank3,failaddr4/5,want6/7,got8/9,hostreleaseword16(ffff0040).
DoNOTrununtilDDRtraining/initialsamplepassrestored.

## CURRENT: DDR800 CL11 cold training retry002 running; first failed

ELF20 Dcacheoff fullupload FAILED at0x80d500000 (213MiB /223346688B),
response76df07f5 expected2669c1d0. Later directJTAG1MiBreadbackexactlymatches
expected(0badbytes). ThuscacheoffisNOTafix; doNOTpromoteitbasedon100CRCpass.
Savedhardware_jtag_dcache_off_001/{capture_failure.log,failure_compare.json,
failed_readback.bin,expected_failed.bin,validation.log,failure.json}.
ELF21 cachedbutL1prefetch0 builtONLY, SHA06c2df3e21b1684a549e03c65e6245261c67cde4f57304cc17d525a816a6f565;
NOTdeployed, noresults. 855873workaroundverifiedinactualbootdisassembly(bit44),
so notmissingfromBSPbinary. NoautomaticCRC retryorclaimoffix.

StoppedownELF20JTAGserverrdi_xsctPID262149 beforePSreset.
Restoringknown800CL11/CWL11initfromruntime_bundle_001/psu_init_ddr1600k.tcl,
SHAfacfc1622fac689d52991b0d45783849992f7a27e5d67aeefcf3af94406f35f8,
exactsameproductionINT4bit004. hardware_jtag_ddr800_001 coldFAILED:
PGSR0=808000ff duringPHYtraining, bit23WLAERR (writelevelingadjustmenterror),
perAMDUG1087 https://docs.amd.com/r/en-US/ug1087-zynq-ultrascale-registers/PGSR0-DDR_PHY-Register
All8laneGSR/GTR/LCDLRsnapshottraining_failure.log. REFRESH=1 becauseinitstopped
beforethefinalrefreshenable; this isexpectedafterfailedinit, notproofthat
previousfullyinitialized600runhadrefreshdisabled. NoELForloadranonfailed800.
Initialwait-launcherPythonhadquotingSyntaxError, correctedlocalfile+scp;
NOvalidationwasstartedbythatfailedlauncher.

CURRENT secondcontrolled800coldtrainingattempt hardware_jtag_ddr800_002:
strongsoftreset->DAPclear->cold_program_ddr800_cl11.tcl->ELF20JTAGserver
ONLYiftrainingpasses. ForegroundSSH. FIRSTinspectcold.log/server.log.
Noactiveclientyet. Ifserverready, runresume_20261107_pm/wait_jtag_ddr800.py
(corrected), whichcallsrun_jtag_ddr800_retry_validation.py.
Iftrainingfailsagain, doNOTuseDDR; preserveevidenceandrestorevalid600CL10
throughfreshsoftreset/initbeforememoryaccess. Neverrequestmanualpowercycle.

## CURRENT: D-cache-off JTAG full upload/suite running

INT4 fresh OCM CPU200MiB read test ALSO PASSED, matchingminimalfreshcase.
NoevidencefromthisA/BthatmerelypresenceofINT4RTLcauseserror. EarlierOCMbad
samplehadalreadybeencorrupted; allinputsmustbeverifiedbeforecausalcomparison.

ELF20 based19 ONLYadds Xil_DCacheDisable beforemailboxloop (Icachekept).
SHA f9f7e9f858dbe8b30a11192c48b0035164d8f2efb380cc798a48e916c79cc9f8.
SameDDR600CL10, productionINT4bit004, noGEM, samehighDDRNormalNCmapping.
RepeatedCPUCRC100/100 PASS onuntouched1MiB,3.163s. ThisisnewvalidCL10cacheoff
result (oldELF13cacheoffwasinvalidCL9). NOTyetproofofallrootcausesfixed.

ACTIVE server resume_20261107_pm/jtag_dcache_off_server.tcl viaforegroundXSCT,
logjtag_dcache_off_server.log, localhost19019only, exactZ19JTAG15MHz.
ACTIVE fulljob resume_20261107_pm/run_jtag_dcache_off_validation.py,
logs hardware_jtag_dcache_off_001/validation.log, failure.json ifferror.
Stages472MBupload,completeCRCretention,prefix1/arithmetic/blue8/blue32/Chinese.
NoCRC retries. Nootherboardclientswhilejobactive. Weightsincompleteuntilpass.
Productioncanonicalfilesunchanged; diagnosticfrozen-source20only.

## CURRENT A/B: minimal fresh PASS; INT4 fresh OCM CRC test running

cpu_crc_ocm_minimal_001 initiallyfailedsameblock201 becauseinputalreadybad;
NOT causal evidence aboutminimalPL. Then fresh1MiBinputrewrite+JTAGbyteexact
cmp passed BEFORECPUstart, cpu_crc_ocm_minimal_fresh_001 completed all
100buffered+100direct CRC iterations (200MiBreads) PASS, CPUhalted.
Current program_int4_crc.tcl restores exactplatform004 with NO PSreset or
DDRtimingchange, rewrites/verifies same1MiB, runsidenticalOCM ELF.
Outputcpu_crc_ocm_int4_fresh_001/run.log. AwaitresultbeforeattributingtoPL.
BothuseDDR600CL10, samephysicalsource0x800900000, sameOCMcode/cacheoff.
No Ethernet. CurrentbitstreamwillbeproductionINT4againbutnoinferencefirmware.
No completeweights. Serverstopped. Allsource/dataevidencepreserved.
GeneratedTclrefreshconfiguration reviewed: initializationDIS_AUTO_REFRESH1
isfollowedbydirectmwr0xFD070060=0 atpsu_ddr_phybringup_dataend; no evidence
refreshleftdisabledfromstaticcode. Needlivecheckbeforeanyclaim.

## CURRENT: actual one-bit corruption captured with OCM-only CPU program

JTAG full upload failed first CRC at0x800900000 (9MiB):02731201 vs0aeb83cc.
Then3repeatedCPUCRC andJTAG1MiB readback matchedexpectedexactly (0badbytes).
No-write CRC repetition failed again atiteration36 (37th), CRC2e292e4f.
OCM response retained2e292e4f in3reads at15MHz and3reads at1MHz: not justhostdisplay.
At1MHz another no-write repetition failediteration8, value3068608773.

Stopped JTAG bridge server PID249866 (own rdi_xsct); no localhost19019server now.
OCM-only freestanding program cpu_crc_ocm_001, code+stack+bufferallOCM,
MMU/Dcache/Icacheoff, noGEM, noJTAGaccessfirst10sec, no inference.
ELF SHA4e056b472472eea0be07f3a288ce5bac45b1d1c209aa8629eaef7e78c1b9bb96.
Checks2564KiBchunks ofpreviouslyuploaded1MiB at0x800900000 againsthostCRC.
Failedround0,block201,address0x8009c9000. CapturedOCMbufferCRC2ba861b9,
expected07f8bb6f; host CRC matches CPU'sbadCRC. Exactly1badbyte atoffset2947:
address0x8009c9b83 expectedF3 actualD3 xor20 (byte lane3 / DQ29 ifstraight64-bitmapping).
CPUthenhalted. Direct JTAG DDRreadback ALSOhasexactly1badbyte,sameCRC2ba861b9.
Thus stored/readbacksourceisnowbad, notmerelyCRCcomputation. Notyetproofphysical
DRAMdefect vsPHYtiming/signal/power/othermaster. Do NOT call onlylwIPissue.

NOW program_minimal_crc.tcl replacingINT4bitwithknownindependentrecovery003
(noinferenceengines), preservesPSDDR600CL10, runs sameOCMCRC.
Outputcpu_crc_ocm_minimal_001/run.log. IMPORTANT originalsourcealreadycorrupted:
this first minimalrun is NOT valid isolation unless inputreloaded/verifiedfirst.
Nextmustrewriteexpected1MiB at0x800900000 andJTAGverifybeforeminimalrepeat,
usinghardware_jtag_mailbox_001/expected_failed.bin (hostcorrect1MiB).
CPUcoresstoppedexceptduringOCMtest. Nofullweights; boardnotproductionimageafterreflash.
CurrentjobforegroundSSH. Observebeforeadditionalboardaccess.

## CURRENT: complete JTAG-only weight upload and inference validation running

Pure CPU mixed-width192MiB test PASSED (hardware_store_width_001/cpu_copy.log),
all3regions, all8phases. No general CPU store-width failure reproduced.
Now bypass Ethernet entirely to validate model separately from transport.
ELF19 from production normalDMA ELF14, no GEM/lwIP init, OCM mailbox loop.
SHA f276a7d991eb23ddea31bdbff0046e3a334623a4ccaeb6ac4417cdfcd842f55b.
Frozen source019_jtag_mailbox/software019_jtag_mailbox. No productioncodepatch.
Mailbox0xffff8000 uint64 fields: identity514a544147303031, submittedseq,
completedseq,status,value,count,op,address,length. Host submits seq LAST;
CPU acks seq LAST. Payload for plan/start at OCMfffc0000 max64KiB.
Writes into weight RAM through JTAG, CPU validates CRC and invalidates
runner parameter cache onop1. Runtime compute uses production DMA engines.

Server: resume_20261107_pm/jtag_mailbox_server.tcl, log
jtag_mailbox_server_retry.log. XSCT owns Z19 debug connection, listens ONLY
monkey127.0.0.1:19019. It bridges existing protocol to JTAG+mailbox.
JTAG cable exact210512180081, frequency15MHz. First server exited because no
JTAG device selected forfrequency; fixed explicit serial selection, reloaded.
Server is foreground SSH/XSCT (not systemd); don't create competing clients.
64KiB write+CPUCRC+repeatCRC PASS, write0.11355s. probe.json records it.

Fulljob resume_20261107_pm/run_jtag_validation.py, foreground SSH, logs
hardware_jtag_mailbox_001/validation.log andfailure.json onfailure.
Stages: full472166400B upload (1MiBrequests; noCRC retry), statezero,
fullretentionCRC, prefix1, arithmetic/blue8/blue32/Chinese suite.
All host operations via localhostJTAGserver; sockettimeout120s.
Do NOT claim inference orspeed until results. Inspect activejob first.
Weights still incomplete until load/retention pass. No manual power action.

## CURRENT: mixed-width pure CPU test hardware_store_width_001

ELF17 audit failed before first JSONL row: first4KiB WRITE and sourceCRC
requests completed, then op13 timed out. Both pointer/assert mailboxes0.
CPU exception captured: ELR_EL3=114ce4 (memcpy LDP from x1),
ESR=96000004, FAR=5ac9ca29ccc5acc9. Caller receive request-header memcpy,
then tcp_input/ip4_input/ethernet_input/xemacpsif_input. See canary_stack.log.
Stack saved original packet3ebfc0, current partbfc0 and length3132; this
suggests corrupted pbuf chain/metadata but exact writer remains unproven.
No assertion/canary was reached before this invalid read. Not a clean pass.

Currently running reset/init600CL10 -> ELF18 pure CPU mixed-width test,
NO Ethernet initialized. Source018_store_width, software018_store_width,
SHA d15c1c4d5f47c79992f8eb7dbb569fbcbbfc64620813bc5a2564aab97ae8e32f.
Each of 3 regions (high bank0/high bank1/8MiB low source) tests8phases:
volatile8/16/32/64-bit zero stores, STP XZR pair, SIMD STRQ zero,
interleaved byte-lane stores, 251-byte memcpy chunks (varying alignment).
Before EACH phase fills A55AC33C via32-bit stores, then verifies EVERYbyte0.
Total192MiB checked acrossphases. Mailboxffff1000 magic53545731,
state1running/2pass/bad00001fail; words2bank,3phase,4/5failaddr,6expected,7actual.
Script resume_20261107_pm/run_store_width.sh; log hardware_store_width_001/cpu_copy.log.
First inspect this job; no simultaneous board client while test running.

## CURRENT: pure CPU CL10 PASS; ELF17 pool canary test running

hardware_cl10_cpu_copy_001/cpu_copy.log reports
PURE_CPU_NORMAL_NC_COPY_128MB_PASS, mailbox magic4e435432/state2.
This is a new valid600CL10 result. CPU0 halted cleanly afterwards, then
ELF17 loaded without DDR reset. No full model weights resident.
ELF17 source017_pool_canary, software017_pool_canary, SHA
 e68f25206c60a9ebc61c025218631cede4e724da7d858ee87fcc763336c48fc0.
Private BSP MEMP_OVERFLOW_CHECK1 plus actual LWIP_PLATFORM_ASSERT handler
(original BSP assertion macro was EMPTY). Pointer guards from16 retained.
Assertion mailbox0xffff8100 64-bit fields: magic415353455254,line,message pointer.
Bad pool pointer mailbox0xffff8000 same as16. Both initialized0 onboot.
Canaries change pool stride/layout; nm PBUF poolbase300100,sizef803f;
DMA descriptors800000..a00000; lwIP2..6MiB NormalNoncache, restcached.
No hardcoded ELF15 globals valid for this layout. All changes diagnostic only.
Logs resume_20261107_pm/loader_pool_canary.log,upload_pool_canary.log/jsonl.
Audit4KiB requests64MiB/bank, perwrite/source/destCRC, stops onfirstfailure.
Test running foreground SSH; inspect before any second board client.

## Latest test in progress: hardware_cl10_cpu_copy_001

ELF16 cold4KiB audit failed by timeout after147 completed blocks (602112 B),
all completed CRC checks pass, TCP checksum drops0. OCM guard magic still0:
no bad-pointer guard event captured. DDR status/PHY ready; not a clean pass.
Current action: remote PS reset, valid600CL10 init, frozen ELF10 pureCPU copy
128MiB verification (8MiB low-DDR source,64MiB in each high-DDR bank), no GEM init.
Script resume_20261107_pm/run_cpu_copy_cl10.sh, log hardware_cl10_cpu_copy_001/cpu_copy.log.
Must collect result; this reruns prior CL9 experiment at qualified CL10 timing.

## CURRENT 2026-11-07: RX pool corruption captured; ELF16 guard test

Latest configuration: platform_int4_004, DDR600 CL10/CWL9, PL200 MHz.
Weights INCOMPLETE; no full inference acceptance or decode TPS this session.
All earlier ACTIVE sections below are historical. CL10 full upload failed at
0x805670000 with source correct / destination wrong. Slow 4 KiB upload timed
out around 176 MB; CPU was in main loop then, software TCP checksum drops79,
GEM FCS/symbol/alignment/resource/overrun/IP/TCP error counters all zero.
This does not establish a single root cause. Do not silently retry CRC failures.

ELF15 RX/lwIP 2..4 MiB region Normal Noncache, rest cached; software TCP/IP
checks and source/destination CRC audit retained. ELF SHA
 d5c7474f1110599409f8a10e71fb7e60604c0ed6e64462f17805e875af6f669a.
64 KiB upload passed 18 chunks (1,179,648 B), timed out on 0x800120000,
with only1422 B received. All completed chunks source/destination CRC matched;
TCP software checksum errors0, GEM error counters0.
CPU can halt/resume BUT is in Xil_SyncErrorHandler infinite loop (PC0x10f4c8).
rrd sys 4/5/6 (not bare register names) captured:
ELR_EL3=0x101138, ESR_EL3=0x96000004, FAR_EL3=0xffffffffffffffff.
Fault instruction ldr x3,[x20] in do_memp_malloc_pool; x20=all ones.
Pool free-list head at0x300248 also contains ffffffffffffffff.
Stack: pbuf_alloc -> setup_rx_bds -> emacps_recv_handler -> XEmacPs_IntrHandler.
DDRSTAT1, PGSR0=80004fff, CSR8. This is transport pool corruption, not
inference arithmetic. Root writer/cause still unknown, not proof of model/RTL bug.
RX test does NOT prove all corruption fixed by removing cache.

Frozen ELF16 pool_guard based ELF15 adds private BSP pointer validation before
allocation/free-link changes. On invalid pointer writes OCM0xffff8000:
64-bit words magic504f4f4c424144, phase, desc, tab, node, badpointer, base,
size,num,currenthead; then WFE. Phases1=head,2=next,3=free-node,4=free-head.
This is diagnostic-only, no production patch. Does not alter base BSP.
First ELF16 run timed out after16 completed64KiB chunks; software TCP drops3.
CPU could not halt; independent PSU read OCM guard magic0 (not triggered),
DDRSTAT1,PGSR0=80004fff,CSR8. Not proof of same freelist failure.
ELF16 SHA a437c29d662cb0d1691ae1ad017f9c7d542e6bc2901354cda33e06cbe05b96c1.
Historical: software PS reset + same600CL10 init + ELF16 cold reload +4KiB audit,
script resume_20261107_pm/run_pool_guard_cold.sh (foreground SSH).
Logs hardware_pool_guard_cold_001; JSONL resume_20261107_pm/upload_pool_guard_cold.jsonl.
Inspect process/log before a second board client.
If upload times out, capture OCM and PC, then CPU-only loader reload if idle.
No manual power cycle requested; no U250 access or flash writes.

Evidence scripts/logs: resume_20261107_pm/{inspect_rx_stall,inspect_rx_fault,
inspect_rx_sys}.tcl and corresponding logs; rx_fault.log holds ESR/ELR/FAR.
Packet capture unavailable to normal remote user (tcpdump permission denied,
sudo -n requires password); ss showed SYN retransmission while CPU fault loop.
Do not claim packet capture performed.

## CURRENT 2026-11-07 ~14:09 CST: FIX RESERVED CL9, RUN CL10

CRITICALdatasheetaudit: Micron16Gb RevF Table155 p350/p351, boardpart
MT40A1G16KD-062E. -062E supportedCL10..22,24; 1333MT/s downbinCL10 with
1.5<=tCK<=1.9ns. CL9only-062Y, not-062E. PreviousDDR600CL9 was OUTOFSPEC.
Localprimaryextract z19/reports/20261104/qwen3_06b/ddr_timing_review/micron_page_350.txt
and351.txt. DoNOTtreatpreviousDDR600CL9failure/successasvalidratedacceptance.
DDR400export(toolaccepted) alsooutsideDLL-on tCKmax1.9ns; clock2.5ns. Itsinitial
sample+CPU610304PASS butunitexplicitlystopped BEFOREinference; noqualifiedresult.
DoNOTreuseDDR400orCL9. Normal800CL11waspreviousvalidinitbuthadCRCfailures;
CL10fixdoesNOTyetexplainallhistoryorproveallrootcause.

ELF12 softwareTCPchecks caught7badpackets, then at0x801f80000 SOURCEd0129309
correct, DESTfe5b5f17 wrong (3repeatCRCs same). Bothprecopy andpostcopy corruption
wereobserved across11/12, so notonlynetworkinput oronlymodelweightwrite.
ELF13same12butDCacheDisable: 2TCPchecksumdrops, reached0x800d60000 thenhosttimeout
onnextchunk; CPUstopfailed(timeout). This CL9 run does not rule out cache problems at valid timing. RemotesoftPSreset worked.

Newps_ddr600_cl10_001 init SHAedc65c92768f254bd726b676be9736c752daa6f6368a956fc6bc4048043483f2.
ACTDDR600MHz, CL10,CWL9, PL199.999985. ParsedALLcase-insensitivemaskwrites459;
only6DDRcontroller/PHYvalueschangedfromCL9. NoPLL/PLclock/address/maskchanges.
Addressesfd0700dc,fd070108,fd070190,fd0701b4,fd080128,fd080180. Auditdiff_from_cl9.json.
NoteinitialDDR400auditregexp lowercase0xmisseduppercaseaddresses; corrected459writes,
29changesonlyDDR+DDRdivider4->6. No relianceonincorrect35writeaudit.

ACTIVE systemduserunit qwen35-int4-cl10-20261107, scriptresume_20261107_pm/run_cl10.sh:
softwarePSreset->DAPclear->sameINT4platform004+NEW600CL10init->CPU610304test->
ELF12(cachedCPUparams,softwareTCPchecks+SOURCECRCdiagnostic)->full472MBload64KiB
andfullpostCRC->prefix1,arithmetic,blue8,blue32,Chinese32tokenssuite.
Logs I/hardware_cl10_001, masterresume_20261107_pm/cl10_run.log. FIRSTTHINGcheckjob.
No100MHzPLtesteverreached. Currentjobownsboard; doNOTparallelboardclients.
OriginalELF6productionDMAstillneedsrestoreafterdiagnostics. NoFPGAmodelacceptanceyet.

## ACTIVE 2026-11-07 ~14:00 CST: INPUT CRC IS ALREADY WRONG

PostrebootDDR600 fulluploadELF7 failed core0 0x800020000. Captured64KB JTAG:
178badbytes, allmod8=2/3 retainedAA55 (priorCPUtestpattern). JTAGrewriteexact
same64KB: 0badbytes, CPUCRCmatched. resume_20261107_pm/jtag_write_compare.json.
ELF8 volatile32 upload+zero diagnostic: 5x64KBzero/reloadPASS, fulluploadfailed
0x8004d0000 with2badbytes offsets34682/3 actualFFFF. NOTa fix. Frozen sources008,
ELF SHA4a64c5e2ac3b3b1feb605b071f580383274a896637b8fff78e6d8c268c8c1034.
Host33024alignment/lengthcopy+zero guardtestsPASS; disassembly confirmsSTRW.

PureCPU expanded OCM test MMU/cacheoff:33640448words PASS (64MB/core+oldwindows),
cpu_ddr002_64mb ELF48773b0786bb0747ef2970fe4c647792a66db0661e9e9ff83838c47c02de47af.
PureCPU SAME normalNC mapping asloader128MB fill+readPASS ELF9. PureCPU NC8MB
source interleavedread/writecopy128MB PASS ELF10. NoEthernetinit/PLDMAinboth.
NCtest initialhalt-check failurespreserved: target-propertiesstate_reasonstale;
actualstateStopped/ResetCatch. Checkedtargetstate+stopcatch+waitworked.

ELF11 upload diagnostic computesrollingSOURCECRC BEFOREmemcpy, separate DDRCRC.
Failed at0x801e60000 (30MB): hostexpected232ee7e4, SOURCEfa5a63a2,
DESTfa5a63a2, repeatedDDRCRCfa5a63a2. Thus at leastthisfailureexistsbeforeweight
write; inspectRXbuffers/GEMDMA/cache ratherthanclaimcomputeRTL. Fileupload_crc.jsonl.
ELF11 SHAd12eab0b28089087a8356b972bb76432915003cc97d33fecb189bc6182dd2b8e.

OriginalBSPsoftwareTCP/IPchecksumchecksdisabled; GEMdefaultRXoffloadenabled,
IsCacheCoherent0 anddriverdoesinvalidateRX. New PRIVATEBSP runner_software012_tcp_check
(rebuiltlwiponly; originalBSPuntouched) enablessoftwareTCP/IPchecks, diagnostic
qwen_rx_checksum_errorscounter inTCPdropbranch. Frozenrunner_source012 based11;
networkop12 returnslastSOURCE/DESTCRC, op13TCPdropcount. NoRTLchanges.
ELF12 SHA391ae818f3012347e38fed1b445f9c8f8f9111079c5c1a8e1a2e2a30c9fcaab6.
CURRENT reload/audit12 foregroundSSH execsession15722, audit_tcp_check.py writes
resume_20261107_pm/upload_tcp_check.{log,jsonl}, 64MB/core, stopfirstmismatch.
DO NOTstartanotherboardclientuntiltestcomplete. Currentimageplatform004 DDR600
PL200 remains; weights INCOMPLETE/overwrittenbyCPUtests. Noinferenceacceptance.
Clockcompare002 neverreached; no100MHztestyet. Alloriginalreports preserved.

## RESUMED 2026-11-07 ~13:43 CST

monkey rebooted; network enp4s0 172.31.209.85 restored. New hwserver
z19-hw-server-20261107 tcp3122. Initially onlyPS TAP/PMU, noPSU ornetwork.
Reflashed independentclock recovery003 pinned a732a0...: PSU/A53 targets restored.
Bridge debugcore visible, but LPDfirstread ff5e0200 timedout (noPSwrites); independent
LPD recovery NOTverified. DirectPSU readsworked: boot5, PL0=00052000, DDRstat/PGSR0.
PSwasuninitialized. UsedexistingvolatileJTAGoverride+documentedPSsoftreset,
DAPclear thenexactplatform004 +DDR600init PASS, CPU610304wordsPASS.

ACTIVE qwen35-int4-resume-pm-20261107 runs resume_20261107_pm/bringup.sh:
ELF7 CPUparams ->64KiBweightload+fullpostCRC -> clock_compare002 100MHz diagnostic
prefix1repeat5 thenCPUreferencecases; finallyrestorePL0200MHz. Noresultyet.
Allnewlogs under I/resume_20261107_pm, nooldlogs overwritten. clock_compare002
usesfixedhelperpath. User saidcontinue; proceedwithoutmanualpowerrequests.

## PAUSED FOR USER SHUTDOWN 2026-11-07

User requested shutdown; no further tests launched. All Qwen test/capture units
inactive/failed, no active inference. Network shutdown check: ID 0x51333503,
runner flags262 (done+error1, inactive), CSR14 (ready/done/error, notbusy).
No host shutdown command issued. Unrelated U250 work left untouched.

Readback captures COMPLETE and PL0 restored to 0x01010502 (200MHz), CPU resumed.
Evidence local evidence/20261107/readback and readback2; remote readback_capture001/002
(actual folder names use underscores). decode_readback.py now supports
--qwen35-csr; calibrated1171bits including1155configbits against actualCSR.
Negative test withwrongbusy rejects. No old7B calibration used.
Sticky errors: core1 MLP -> INT4 dual dense -> engine0 DMA error.
core_finished1, issue_left0x2e50, address0x8858bc800, cursor0x88591a300,
FIFOfr0x36/fw0x38. Core child errors cleared by parent failed-reset.
Suggests early core error during weight stream; exact cause NOTyetproved.
Captured head_data 0x02fc0101fc9c2dee02edbafda67f81204 notfound verbatim in
host core1 weights, but needs further validation of mapping before conclusions.
Full memory CRC after prior failure passed; no complete model board acceptance yet.

Clock comparison DID NOT RUN: both set100 and restore200 scripts failed at first
source command (missing ./cold_helpers001.tcl), BEFORE any connection/registerwrite.
Thus no actual frequency change and no lowclock result. Local set_clock.tcl path
fixed to ../hardware_int4_001/cold_helpers_001.tcl, notexecuted after userstop.
Remote clock_compare001 holds original failedscript/logs; preserve them and use
new directory/unit on resume. Baseline last successful capture restored200MHz.

CURRENT board DDR600diagnostic + INT4 platform004 + CPUparamdiagnostic ELF7.
Restore production polling ELF6 eventually; do notpresent ELF7 performanceasfinal.
Next: continue errorcause isolation (capture or narrow sticky cause), optionally
run guarded100vs200 clockdiagnostic with fixedhelper, then full arithmetic/blue32
acceptance. Clockreduction is diagnostic only. Host weights/runtimeplan persisted;
a powercycle needs PS init, bit/ELF reprogram, full472MB weight reload+CRC.

Independentclock recovery003 audit: WNS9.539/WHS.013, unconstrained0, DRC7warnings,
noerrors. bitSHA a732a0da9d9552e46c5aea66eaa627b1ad1584971f2f0e6bde3827fc59984f7c;
ltxSHA41c034cfcfae29f12ede3fb55b1b050c04ba288fbd764b8deb27dd22a584c3ef.
NOTboardtested; do notassertFPDreset before verifying independent releasepath.
Use remote reflash/recovery first; user requests no repeated manualpowercycling.

## CURRENT 2026-11-07 ~01:34 CST: DDR600 + INT4 ERROR CAPTURE

Afteruserrestart, CPU610304words andnetworksize16B..1MiBPASS. FullDDR800upload
failedCRCcore1addr887d00000 expected623f8da2 actuala90a264e;repeatedreadstable.
crc_corruption.json locatesbyteoffsetmod8=2,3 ->FF, alternating64Bsections near
887df8042;limited64badbytes. Samebadaddress4KiB4patternrewritesPASS.
64KiBuploadthenhungcore0~4MiB. No inference atDDR800. Preservelogs.

OfflineDDR667exportfailedVivadoCL/CWLvalidation. DDR600exportSUCCESS:
ps_ddr600001/psu_init.tcl,actual600MHz CL9/CWL9 PL199.999985MHz.
425maskwrites sameaddresses/masks asvalidated800K baseline,36changedvalues;
onlyoutsideDDRchangeFD1A0080 divider3->4. init_diff.json. DiagnosticconfigONLY.
DDR600coldinit +CPU610304PASS; pollingELF6 installed. Complete472MBweights loaded
with64KiBchunks, perwriteCRC+all450?1MiBchunkpostloadCRCPASS(retention_ddr600.json).

FIRST ACTUAL INT4 prefix1 PASS token846/logit15.03232193,board0.120063935s.
This is singleinput/singleoutput latency, NOTsteadydecode/tens/s.
Arithmetic failedengineerror1 atposition8 layer22(mode800), count0. Runnerinactive,
CSR0xe meansdone,error,ready. EntireweightsCRCaftererrorPASS.
Samearithmeticretryfailedposition0layer23(mode6), differentplace; all1024hidden
inputvaluesfinite range-1.233..3.608. No sustaineddecode orblueboardproof.

ToisolatehostparameterDMA, madefrozenrunner_source007_cpu_config forcedrunner_dma0
(samecache/paramsbutCPUCSRloads) andbuiltpollingnormalELF7(no profiling):
runner_software007_cpu_config/network_loader.elf SHA
cf27c99c97e2b00b4b2ef6d900d8d38bbba0f34118d58aab54733a1d35ed77dc.
CURRENTBOARDusesELF7+sameINT4ID3bit+DDR600. PL-onlyreload+GPIOreset preservesDDR,
clearedstatearenas; CPUconfigprefix1failedengineerror1 atposition0layer2(mode4).
WeightCRCagainPASS. HostDMAbypassNOTfix; don'tattributetoonlyDMA. Boardinactiveidle,
CPUrunningloader; noactiveboardtests. hardware_cpu_config001/{reload,loader,prefix1,
inspect_error,retention}.log. ELF7 isDIAGNOSTIC; productionnormal6stillavailable.

CURRENTBACKGROUND qwen35-int4-readback-metadata-20261107: openpassedplatform004DCP,
export LLmetadataONLY readback_metadata001/int4_capture.ll; noRTL/reprogram.
Pendingnext:selecterror/phase/core_finished/controlcfg/indexFFframes fromLL, capture
withreadback_source001/capture_readback.py --frames ..., finallyrestoresPLclock/CPU.
Localadaptedcapture_clock validatesID3/idle/pinnedELF7runner_active0xb17360 andlogs
CSR0,4,8,c,10,100. Preflightnetworkrunnerinactive beforefreeze. NoCSRwhilegated.
Originaldecode_readback.py calibratesold7Bregisters; MUSTadaptnewcfg/indexchecks,
neverclaimsoldcalibrationPASS. Needreaderrorstatesbeforeanynewinference/reset.

Independentclockrecovery003BUILT+timingPASS WNS9.539/WHS.013/TNS0THS0,notboardtested.
I/recovery_independent_build003/recovery_bridge.runs/impl1/recovery_wrapper.bit
(actualdirectoryusesunderscores impl_1); recovery.ltx. Sources003 noinvalidCLKport.
001failedSVmodref,002failedSTARTUPE3CLKport; failurespreserved.
CFGMCLK/8BUFG independentofPSclock,onlyLPDbridge; timings100MHzrawmax/12.5MHzout.
EarlierFPDresetviaFFD80608bit9cutAXIDAPaccessandcouldn'trelease; userrestartclearedit.
DoNOTrepeatFPDresetunlessindependentrecoveryLPDpathisverifiedoperationalfirst.
Usercannotpowercycle andasksnottoaskagain; prioritizevalidatedremoterecovery.
UnrelatedU250buildrunning;leavealone.

## USER RESTART RECOVERED 2026-11-07 ~01:10 CST (CURRENT)
User physicallyrestartedFPGA; explicitpreference remainsavoidaskingpowercycle.
PriorFPDheldreset clearedbyrestart; identifyPSUrestoredbootSDnormalDDR80004fff.
Independentrecoveryclocksource/TIMINGPLAN prepared recovery_independent001, uploaded,
NOTBUILT/TESTED/PROGRAMMED. DoNOTuse asvalidatedartifact. Noongoingrecoverybuild.
Newremote qwen35-int4-user-restart-20261107 complete:controlledreset+INT4bit,
correctPSinit,all4DAPpatternsPASS; cpu_ddr001/run_user_restart.log PASS610304words,
including21windowsx4patterns plus1MiB eachweightbank. A53OCMtestnoMMU/cache.
PollingnormalELF6running(ID3), loader_after_user_restart.logPASS.
network_sizes.log PASS16,256,1460,4096,16K,64K,256K,1MiB CRC;1MiB.0992seconds.
PriorIRQ/pollinguploadfailurecauseNOTisolated; don'tclaimpollingfixedit.
CURRENT qwen35-int4-board-after-restart-20261107 runningrun_int4_load_suite003:
fullweightsload_after_restart.json/log thenprefix1/arithmetic/blue8/blue32/chinese
hardware_int4_001 outputs. Nootherboardclientuntilcomplete. Source/suitecurrentfrozen.
Nextinspectactualsuiteoutputs,timingthenmeasure/diagnose asneeded. ModelW4A16,
noactualtokenproofyetatthischeckpoint. U250buildunrelatedrunning,leavealone.

## USER RECOVERY PREFERENCE 2026-11-07 ~00:58 (CURRENT)
User cannot power-cycle Z19 and explicitly authorizes reprogramming/software recovery.
Do not repeat requests for manual power cycling. Continue remote recovery, preserving
failure evidence and distinguishing software-recoverable state from actual hardware limits.
Resuming controlled full PS reset/reprogram/DDR training + independent CPU memory test.

## DDR TRAINING BLOCK 2026-11-07 ~00:54 CST (LATEST)

SSH recovered. Persistentqwen35-int4-cpu-ddr-20261107 launchedandFAILED in
cold_program004 BEFORE CPUtest: pollFD080030 maskFFF expectedFFF actual808000FF.
This is DDRPHYtrainingfailure, beforeweights/modelcompute. CPUOCMtestnotrun.
Useraskedasync tophysicallypowercycleZ19~10sec,keepUSB/network; nofurtherresetloop.
Currentboard: INT4PLconfigured, DDRnotready, A53noinference/loader, volatileJTAGboot100
(originalsaved5); hardware_int4_001/cold_program004.log exactfailure. NoFlash/SDwrites.
Onreturnpowercycle: identifyexactserial, readbootstate, controlledPSreset fromSDboot,
thenpinnedINT4program+correctDDRinit, allDAPpatterns, cpu_ddr001/run.tcl mustPASS610304,
thenpollingnormalELF6, networkwriteincrementalsizes beforeattemptfull472MBupload.
BothIRQELF5andpollingELF6 failedfirst1MiBupload; pollingnotestablishedfix.
NoINT4inferenceoutput/speedyet. Fulltimingandnativebluepredictiontrajectoryverified
asbelow. CPUtestbinarycompiled andready; preserveallfailures anddonotclaimrunPASS.

## CONNECTION BLOCK 2026-11-07 ~00:51 CST (LATEST)

SSH192.168.42.147 port22 now consecutiveconnecttimeouts. cold_program004 didNOT
start: firstSSHconnectfailed, readconfirmedlogmissing, retryconnectfailed too.
LastconfirmedboardstatePSU/APUreset afterstrong_reset_upload003, no loader/inference.
Next restoreSSH, run hardware_int4_001/cold_program_int4_002.tcl loggingcold_program004,
requirePASS, then cpu_ddr_001/run.tcl (independentOCMmemorytest) beforefurthernetwork.
LocalRESUMEupdated; lastscpRESUMEfailed. useraskedviaasync tochecknetwork/VPN.
DoNOTinferDDRtestexecuted. PreviouslyphysicalINT4program/ID3confirmed butPSresetnow.

## ACTIVE 2026-11-07 ~00:49 CST (CURRENT; work ongoing)

Final platform004 COMPLETE:200MHz WNS+.015/WHS+.010,TNS/THS0,unconstrained0,
DRCwarnings/advisoriesonly;bit bf605bbcb45533589d92c83eddb7fc6f669984d2fa98a05b218547a5356f692f,
XSA76c37ee0ac0e5200c50a3ebc1792853d437bc4c744eb14bb4c6fa3a9087e9966.
Artifacts saved locally z19/artifacts/qwen35_int4_20261107; XSAembeddedbit exact.
Native62token simcompleted measurementmode, oldstrictnumerical thresholds fail.
Head on propagatedhidden tokens59/60/61/62 yields [19,248046,198,248044] matching
CPUtrajectory throughEOS. 59/60/62 headstrictPASS;61winninglogitfails(34.2669vs34.2631).
Evidence head_blue32_20261107/result{,60,61,62}.log; doNOTclaimstrictalllayerPASS.

INT4 ID3 physicallyprogrammed and networkidentityconfirmed0x51333503.
Currentwork hardware_int4_001. Coldboard fromSDboot requiredPSreset+freshPSinit
fromplatform004XSA(correctDDR1600K); DDR267writes identicalknownvalidated0.6init.
InitialDAPDDRtesttimeout2ndpattern → DAPresetfailed → recoverybridgebit
06cd7c8ee52dce035e77096e5ad33b1afb0f50322ece653c9f5ba27e1b688121 +LPDreset
recoveredPSUwithoutmanualpower. INT4reloaded, lower1MHzJTAGall4patterns21windowsPASS.
Bootmode restored5 aftersuccess. Old5normalELFloadstarted/networkready.
BUT first1MiBweightupload timedout; no inference or completeweightload.
CPUPC10b608 inemacps_sgsend, cannotreliablyhalt. FPGAidleCSR8,PSregistersreadable.
Built pollingELF runner_software006 SHA cdbc57ff9b70efe6f27837ea6c1b32b2f168f3fb82ce8c9b64bea521f8f6e385,
Z19_NETWORK_POLLING=1,QWEN_PROFILE_RUNNERoff; samesource005, noRTLchanges.
FullPSreset+DDRretestPASS, pollingELFstarted, FIRSTuploadagainfails. Pollingnotfix.
Preserveload.log/load_006.log; bothboard-suiteunitsfailed beforeprefix1.
NoactualINT4token/performanceyet.

Now independentCPU DDRtest cpu_ddr001 prepared/built: OCMELF,noMMU/cache,
21windows4KiB4patterns +1MiB eachweightbank,expected610304words.
ELF SHA f80dc6d4e4abddc17a1d8c63a8f38ed21da1e5eb74cda71036b948883a0d67a9.
Lateststrong_reset_upload002(3rdlog) restoredPSU; cold_program_int4002 currently
running again -> cold_program004.log. AfterPASS run cpu_ddr001/run.tcl andinspect.
Noactiveinferenceclient. NetworkloadercurrentlyNOTRUNNING duePSreset.

Recoverydetail: CPU-onlyreset leftEDITRnotready/cacheflusherror. strong_reset_upload002
writesonlyvolatileJTAGoverride+PSresetwithmwr -bypass-cache-sync; supportedforWRITES,
NOTmrd. strong_reset_upload001 failedunsupportedmrdoptionBEFOREWRITES.
clear_dap_if_needed_after_reset followedfullreset; confirmedPSUresetstate.
Eachcoldprogram002 pinnedbit,1MHzDDRtest,restoresboot5,resetsallA53tohalt.
Recoveryprogram20261107 fixesoldPLchildtarget toexactserialPS TAP; U250untouched.
MacSSHoverVPN occasionallystalls30-60s; doNOTassumeremotecommandfailed/relaunch
untilsessions/logsconfirmed. CurrentremoteI sameasbelow. Saveallfailurelogs.

## RESUMED 2026-11-06 ~13:12 CST (CURRENT)

monkey rebooted (uptime3min at13:08); all previous transient services gone.
Platform004 stopped atpower optimization onNov5 04:03, platform003 atplacement;
neither finished, no INT4 bitstream. Nativeblue stoppedtoken26layer12, NOTPASS.
Preserved old004 impl/logs in platform_int4_004/interrupted_impl_20261106.tar.gz.
Resumed ONLY final004 from saved complete synthesis, reset interrupted impl_1:
- qwen35-int4-platform004-resume-20261106 active, Vivado CPUactive, linking design.
- Tcl resume_platform004_20261106.tcl retains setup/hold gates beforebitgen.
- logs platform_int4_004/resume_20261106.log and project/.../impl_1/runme.log.
Nativeblue restarted fromtoken0 because no recurrentstate resumecheckpoint:
- qwen35-int4-blue32-resume-20261106 active; decoder_int4_blue32_001/resume_20261106.log
- oldlog andpartialhidden preserved interrupted_20261106.log/interrupted_hidden_20261106.bin.
Source011 allSHAverified source_audit_20261106.log; INT4weight/plan preflightPASS;
normalELF5 SHA unchanged211bfa2c497de5ea1f2d76880198c689c4e77f1050e877cc06791a4268137630.

IMPORTANT boardstateCHANGED since shutdown: network172.31.209.19 unreachable,
enp4s0 linkUP/address172.31.209.85. JTAGexactZ19serial210512180081 present.
All4A53 reportedRunning; loader markerffff0ff0=0; clockff5e00c0=01010602,
NOTexpected01010502. DDRstat1/PGSR80004fff; GPIOdata/dir/oen bit31set.
No reset/program/write performed onboard this session. Cannotreuse prior idle/
residentweights assertions. Must recover cold PS/loader/weights using validated
correctDDR4_1600K init, or inspect currentstate further before any PLtransition.
Existing reload helper correctlyrejects this mismatchedstate; doNOTbypassguards.
JTAGserver z19-hw-server-20261106 on3122; selectexactserial, leaveU250alone.
Probe source probe_resume_20261106.tcl. Continuefulltiming/DRCaudit beforeINT4board.

## SHUTDOWN CHECKPOINT 2026-11-05 ~04:00 CST (READ FIRST)

User is shutting down the Mac; implementation/programming paused for shutdown.
All source edits are saved locally. No new INT4 bitstream has been programmed.
Board verified over network: identity=(1362310401,1024) = FP32 ID 0x51333501;
runner_status=(2,1), engine_status=10: completed, inactive/idle.
Current production ELF is runner_software_005 (no profiling); exact hashes below.

Remote persistent systemd user jobs were all active at 03:59:39 CST:
- qwen35-int4-platform-003-20261105: fallback INT4 ID2, full implementation.
- qwen35-int4-platform-004-20261105: intended ID3 with parameter DMA,
  source_011 frozen; synthesis finished and implementation processing XDC.
- qwen35-int4-decoder-blue32-001-20261105: native simulation at token24 layer8;
  strict numerical threshold differences still logged; not a strict CPU-match PASS.
They survive Mac shutdown while monkey stays powered on. Leave unrelated U250 jobs alone.

Resume: inspect these jobs and full setup/hold/DRC reports first. Only program a
fully timing-qualified bitstream, checking runner inactive and exact Z19 serial
210512180081. Preserve PS DDR/clocks. Load verified INT4 weights/plan, then validate
prefix1, arithmetic, blue32 through EOS and Chinese generation. Measure actual
normal-path throughput; no INT4 on-board performance result exists yet.
Use runner_source_005 directly for host Python tools (NOT a hosttools subdirectory).
For board inspection use Connection.read(address), not read32.
Remote root: /opt/ssd/llama-fpga-z19-qwen35-int4-20261105.
Prior detailed entries below supersede older historical TODOs chronologically.

## Update ~03:53 (CURRENT BOARD + LATEST QUALIFICATION)

- BoardNOW usesNORMAL(no profiling) runner_software_005/network_loader.elf
  SHA211bfa2c497de5ea1f2d76880198c689c4e77f1050e877cc06791a4268137630,
  witholdFP32bit platform006 still. normal_board003 halt/startPASS andprefix1.json
  expectedtoken846PASS (2.22085s,notINT4speed). Currentsequenceidleafter1token.
  Networkpreflightinactivebeforehalt, preservedPSDDR/noPLreflash. ProfilingELF001
  isNOlongerinstalled. NewnormalELF5supportsIDs1/2/3 +automaticparameterDMAonID3.
- NewprofileELF runner_profile002 SHA81e899212bca8e2cd2d7b6a5e9c978c61baa314bb6f72751ea626f5cca758c76
  isavailableforlaterINT4bottleneckmeasurement, NOTinstalled. Productionnormal5
  compilemacroOFF; source runner_source005. CmockPASS145DMAloads+errorabort/cache/
  FP32fallback/INT4embedding/timeoutdrain.
- Realweight HOSTparameterDMA decoder integration COMPLETE:
  compute_host_dma_runtime001/test.log endsQWEN_HOST_DMA_DECODER_24LAYERS_BITEXACT.
  UsesactualAXILitecommands,5readports,statewritechannels,all24layersrealcompact
  weights; outputbits EXACT nativeINT4baselineprefix1. 7920parameterbursts. Source012
  qwen_compute_host_dma_runtime.cpp linkscompute_host_dma001model(HEAD_ROWS128test
  dimensionunusedduringdecoder). Full124160headalreadytestedseparately.
- HostStreamDMA OOCroute PASS WNS+1.714/WHS+.004,zeroTNS/THS200MHz. Fullplatform003
  (ID2,nohostDMA)currentlyglobalplacement;platform004(ID3,latestHOST_DMA)compute
  synthesiscompleted03:49,wrappersynthesis/link/implementationnext. Exactsource011
  andcompiledefinesverified:actualQwenVectorNormFp32Fast instantiated,BDINT4=1+
  HOST_DMA=1. DoNOToverwritefrozen sources/runningbuilds. FullclosurestillPENDING.
- NewID3 JTAGhelpers inlocalbringup andrunner_source005/bringup:
  qwen35_dma_reload_pl.tcl accepts priorIDs1/2/3,requiresnewID3,exactserialPS-TAP,
  preservesPSDDR/pulsesPLreset; qwen35_dma_network_jtag.tcl requiresID3;
  qwen35_dma_halt_idle_loader.tcl requiresID3. Commoninference_jtag copiedBvalidated.
  HelpersNOTyetexecuted. Mustchecknetworkrunnerinactive beforehalt/reflash.
- NormalCLI qwen35_generate.py now defaulttextonly; --outputreportoptional;
  --verbose explicitvalidationcounts/JSON/PASS. Forupcomingvalidation use--verbose
  whenlogPASSmarkersdesired. Supports --prompt OR--input-ids. Latestscriptuploaded
  runner_source005; oldsource002remainsfrozenoldverbosebehavior. Syntaxchecked.
- Allfunctionaloptimizationsqualified. Outstandingmainwork: wholeplatformtiming/
  DRC/XSA/hashes, thenprogrampassedcandidate,loadweights,normalprefix/arithmetic/
  blue32+EOS/chinese32tokbenchmark,productionnormalELF5final. IfID2platform003finishes
  earliercanvalidateINT4mathwhileID3buildruns; eventualhighperfversionmustID3DMA
  becausemeasuredCPUconfig55.8msfloor. Needkeepworkingautonomouslyuntilboardresults.
- Backgroundnativeblue62tokens stillRUNNING (~token15around03:53); measurementmode
  reportsstrictCPUfloatthresholdfailuresbutdoesnotfalselylabelPASS. DoNOTawaitit
  unnecessarily ifactualboardblue/EOSchecksfinishfirst; preservepartialifstopped.
  Itusesfastnorm/delta4source007math; hostDMAdoesn'tchange math asbitwiseproved.

## Update ~03:32 (CURRENT)

- Board STILL FP32 platform006, TEMP profilingELF runner_profile001; prefix1normal
  actualboardPASS expectedtoken846. profile_board001/profile_prefix1.json measured
  config55.834ms,compute2139.825ms,readback3.619ms,total2217.003ms. Thismeasured
  configfloorlimits<18tok/s irrespectivecompute, so NEWparameterDMA necessary.
  Boardidleafterprefix1; noINT4bitprogrammed. ProfileELFhashandhelpersbelow.
- NEW QwenHostStreamDma.sv reusesproven8outstanding/256reservedbeatFIFOfrontend,
  serializes128beat into4FP32streamwords,registeredindex/kind. Source256aligned,
  wordcountmultiple4 max65536, dest20bitoverflowcheck; retainsARonfault/drains.
  source009 module+unit; host_stream_dma001/test_002.log PASS(earlier test.log failed
  testbench eval-before-ready, fixedharness). Tests8outstanding,stalls,shorttails,
  invalidbase/end/index/count,RRESPwhileARheld,recovery. OOCroute_host_stream_dma001
  PASS200MHz; exactslackneedreadreport.
- Integratedparameter HOST_DMA default0 intoQwenComputeHost/QwenPlatform; INT4+HOST_DMA
  identity51333503. cfgbit3 DMAcommand, descriptorsCSR1b0/1b4 source40,1b8 words17,
  1bc kind2<<20|index20. Busycontrols streammux andsuppressesdecoder/headstart.
  Newreadport p_* ->physicalM2/HP2; weightsstillHP0+HP1/HPC0+HPC1. Legacydefaults
  preserved. ComputeHostHEAD_ROWSdefault124160 addedforscaledheadinterfaceunit.
  Source010earlylintPASS; source011currentfrozenRTLincludesHEAD_ROWS, allfastnorm+
  delta4. Don'trerun/tmp/qwen_host_dma_integrate.py(non-idempotent).
- compute_host_dma001/test.log PASS actualAXILite+5AXIreadports, imageID3, invalid
  descriptor rejectswithoutDDR, busyconfigwriteSLVERR,readerror/drain/recovery,
  DMA-fedvector+gamma ->syntheticheadcorrecttoken170/logit2047.9375. TestHEAD_ROWS128
  (fullvocabheadalreadyseparatelyPASS). Source011/run_compute_host_dma001 script.
  Needfullrealdecoderparamkind2 DMAintegrationtestnext; existingnativeDecoderPair
  doesn'texercisehostDMA. Module/integration/OOCgatespassed.
- Productionfirmwarelocalheaderupdated autoID3DMAlargearrays(>=128words),tinyCSR,
  skipunusedlargeCPUcachecopies. Per24layers+head145DMAcommands. ID1/2fallbackold
  CSRcachedflow preserved. HelperpolltimeoutretainsrunneractiveuntilAXIidle;errors
  abortsequence. MocktestsPASS successful145transfersandDMAerrorabort afterfixing
  Cmisleading-indentationwarning. source runner_source005/bringup/tests. NOTcompiled
  newELFyet. LatestexistingnormalELF003supportsID1/2only; mustbuildID3normalandprofile.
  Hostgenerate/loadupdated allowINT4planimage2 onactualimage2or3, recordactualID.
  Needuploadlatesthosttools intofinalrunnersource. NewJTAGID3helpersstillTODO.
- Fullplatform004 NOW RUNNING latestsource011 INT4=1,HOST_DMA=1,QWEN_FAST_NORM,
  qwen35-int4-platform-004-20261105. bd004/build004 scriptsinI andlocalreports.
  WholeplatformclosurePENDING. Ownsuperseded002stopped afternewgates; reasonpreserved.
  Platform003(source007fastnorm,NOhostDMA,ID2)stillrunningasfallback/earlierboardpath.
  Platform001&002stopped, NOTPASS. NootherU250jobsmodified.
- Fastnorm source007 full3token BITEXACT vsoriginalINT4, OOC+2.262setup/.010hold.
  Fullblue62token nativeRTL qwen35-int4-decoder-blue32-001-20261105 runningCPUonly,
  decoder_int4_blue32_001/runtime_blue32.log. Itusesfastnorm/delta4 butnohostDMA(same
  math). Measurementmode reportsoldstrictCPUthresholdfailures withoutfalsePASS;
  actualCPU/RTLsameinputlayerspass; alloptimizedpathsbitexactbaseline. Seebelow.
- NeedfinishrealhostDMAdecoderintegration, compilefirmware5+profile2, wholeplatform
  timing/DRC/hashes; thenexactZ19PS-TAPprogram,weightsload,normalprefix+blue32+Chinese
  andmeasureactualINT4throughput. Goalstillactive user'shighperfINT4/removenormal
  diagnostics; nofinalatmilestone. Keepupdatesfrequent; noagentsauthorized.

## Update ~03:15 IMPORTANT BOARD CHANGE

Board stillFP32bit platform006 but NOW runs TEMPORARY profiling ELF
I/runner_profile_001/network_loader.elf SHA46b77dffade6b45236ddf307bbd5338e176b01fed554470c141043a8482916b7.
Checkednetworkrunnerinactive(flags2,count4),CSR10 beforehalt. Halt/startPASS saved
I/profile_board_001/{halt,start}.log; noPLreflash/noDDRreset. ThisELF supportsFP32
andINT4, hascacheconstants plus compiletimeQWEN_PROFILE_RUNNER extraop10 addresses
4configticks/5computeticks/6readbackticks. ProductionELF003 hasNOprofiling macro.
Currentshortprefix1 generation started viahost source002/qwen35_generate.py using
oldFP32plan, explicitinput[248045], expected[846], maxnew1. I/profile_board_001/prefix1
.{json,log}; execsession27677. Needreadprofilecountersaftercompletion todecideif
parameterMMIOcostrequiresDMAoffload beforetens/s. DoNOTreflashwhileactive.
Newoptionalprofilecode localheader/C/buildscript frozenrunner_source004. Existing
productionELF003 remainsnormalwithoutmeasurements; no needrebuildunlessotherchanges.
Fastnormfull3token BITEXACTPASS +OOC WNS+2.262/WHS+.010. Latestplatform003 source007
+QWEN_FAST_NORM build launched, platform002delta4 stillrunning. Ownsupersededplatform001
wasstopped viaitsdedicatedsystemdunit aftertestsPASS; reasonfilepreserved, NOtimingPASS.
Fullblue62token nativeRTL measurementrunning decoder_int4_blue32_001, source008 C++
linksfastnormcompiledmodel, strictlyrejectsnonfiniteoutputs, flusheshiddeneachtoken.
Potentialhours; boardtestsneedn'twaitifearliergatespass. NootherU250jobsmodified.

## Update ~03:07 (CURRENT)

- Board still originalFP32 bit/platform006 + normalELF001; noINT4boardprogramming.
- Delta4 OOC PASS route_delta4_001 WNS+.577/WHS+.005/TNS0/THS0 at200MHz.
  Fullmodel delta4 prefix1 ANDprefix3 BITEXACT vs scalarINT4 baseline:
  decoder_int4_delta4_002 anddecoder_int4_delta4_prefix3_001 logs endPASS markers.
  Linear layer cycles~966k->769k(~20% wholelayer reduction), standalonehead3.9x.
- Fullplatform002 (source005, INT4+delta4) RUNNING qwen35-int4-platform-002-20261105.
  Platform001 scalarINT4 now implementation stage; preserve asfirstboardbaseline.
  Source005hasSimfilesaddedafterfirstfailednativebuild. Sourcehashes platform002.
- FirmwareNEW cache FP32norm/conv/dt/etc constants (~2MB) in cachedA53RAM, retained
  across tokens; cacheinvalidated on planreload andDDRwrites/zero. Firstcacheload
  included in firsttokentiming. runner_source003 +runner_software003 compiledPASS,
  ELF SHAe4842ef744d6baafdfb785b5efaffe112d8bba95af55db9bf852217343f8e75f.
  MockPASS inclcachebounds. Notinstalled. Header/C localcurrentmatchsource003.
- Boardloadwithoutgolden: qwen35_load.py inrunner_source002 preflightPASS. Normal
  qwen35_generate.py now supports --prompt OR--input-ids JSON forprefixsmoke. Upload
  latesthostscripttofinalrunnersourcebeforeuse. CRCweightloadusesimageID2only.
- Newqwen35_int4_reload_pl.tcl +qwen35_int4_network_jtag.tcl inlocalbringup and
  runner_source003/bringup; copiedvalidatedB scripts, reloadaccepts oldID1/newID2
  priorstateandrequiresnewID2,loaderrequiresID2. ExactZ19serial210512180081 PS TAP
  rootselected, preservePSDDR,GPIOresetpulse. Neednetworkrunnerstatusinactive before
  XSCTtransition (CSRidlealone insufficient betweenlayers). HelpersNOTexecuted.
- Normalnativeheadprefix3 PASS token3710 expected3710,logit16.5078vs16.5074error.000410.
  head_int4_001/propagated_head3.log. Prefix1 propagatedheadtoken846matchesbutstrict
  logitgatefails .0024error; sameinputheadexactPASS. Keepqualificationnuancebelow.
- Additionalperformanceprototype NEW QwenVectorNormFp32Fast.sv output two pipelined
  mul8 instead ofserializedALU,32creditsFIFO, samefactor/loadmath. norm_fast_001
  testPASS30casesbitexact length1/4/128/256/1024/tinyvalues/longoutputstalls/restart.
  FirstlinkfailedmissingDPIexp/log;fixedfast_build002.1024case24502->4765cycles(stalls).
  OOCroute_norm_fast_001 RUNNING. Timingplanrecorded beforechanges.
  Wrapper QwenVectorNormFp32 uses `ifdef QWEN_FAST_NORM` fornewmodule, defaultold
  body remains. Frozen source007 includesallnewRTL+sim; noexistingbuildmodified.
  Fullmodel fastnorm prefix3 regression RUNNING decoder_int4_fastnorm_001 unit
  qwen35-int4-decoder-fastnorm-001-20261105; has+define+QWEN_FAST_NORM, comparesall3
  tokenfinalhiddenbitsexact againstscalarINT4. Currentfirst6layersbitsmatch.
  NOTyetfullplatformbuildfastnorm; onceOOC+fullregressionpass considerplatform003
  withsource007 ANDset_property verilog_define {QWEN_FAST_NORM} [current_fileset].
- Need finish wholeplatformtiming, XSA/bit/hashaudit; programonlypassedimage then
  newELF003,loadINT4weights, shortprefixsmoke+normalblue32/arithmetic/Chinese32token
  throughput. Avoidclaimingtens/s beforemeasurement. MajorPS/PLMMIOparametercopies
  remain evenaftercache; nativecyclescurrently~660klinear/368kfull+head4M suggests
  bus/CPUoverheadmustbemeasured. UserrequesthighperformanceINT4/removenormaldiagnostics
  remainsactive; donotfinalatintermediate milestone. Noautoagentpermission.

## Update ~02:54 (CURRENT)

- Normal runner updated for INT4 plan403/imageID2, embedding dualrowdequant; compiled
  runner_software_002/network_loader.elf SHA9f64d67dc9fc3b3ab751939d817c88b1373e5006028cec1389bdd7f0cbccd1d8.
  MocktestPASS. Board stillFP32oldnormalELF001, notprogrammed.
  NEW qwen35_load.py standaloneupload(nooracle needed) validatesplan+hashes+image+idle,
  CRCeachwrite, clearsstate; preflightPASS runner_source002. HostgenerateIDfromplan.
- FullINT4 prefix1 strictCPUcomparison FAILS cumulative relative1e-4 gate atlayer11;
  preserved decoder_int4_001 (standardTorch) and003 (integerdenseCPUoracle).
  Measurement run002 finished24layers; finalrelative4.90e-4,maxabs5.69e-4 againstTorch,
  notlabeledPASS. Head onpropagatedhidden stilltoken846 matchingCPU butlogit15.0316
  vs15.034 failsoldstrictlogittolerance. Do nothide these differences.
- Toisolate: newqwen35_int4_dense_reference.py exactinteger128group/A16/scales/double
  accum +2columnshards. Unit10casesbitexactPASS. capture_dense_prefix1_001 generated
  with--rtl-dense +--quantized +--activation16. RTL same-input perlayer run
  decoder_int4_004 PASS ALL24layers, maxabs2.87294e-5 (oldstrictthresholds unchanged).
  Manylayersbitexact. Thispointstoaccumulatedrounding/quantizationratherthanlayoutbug.
  Head sameCPUhidden alsoPASS token846/logitbitexact, head_int4_001/gold_head.log.
  Fullsequences/blueonboardstillrequired beforecallingqualificationcomplete.
- CPU capture_blue32_001 COMPLETE62tokens(prompt59+3referencecontinuations), original
  GPTQ+A16torch. Newcaptureappendacceptsquantizedmanifestprovenance. NativeRTL
  decoder_int4_prefix3_001 measurementfinished3tokens (somecumulative1e-4gatefail);
  finalhidden3*1024words, needlasttokenheadcheck. No fullblue59RTLrunyet.
- Performance improvement NEW QwenDeltaHeadPipeline4.sv fourcolumns/cycle maintaining
  percolumnFP32roworder. Timingplan recorded first. delta4_001 testPASS8tokens,
  ALL16384statewordsand128outputs bitexact scalarbaseline, clear/restore/stalls.
  ~33180cycles->8500,clear~37280->12590. OOCroute_delta4_001 RUNNING.
  Canonicalintegration onlyINT4 uses4lanes: ProjectedLinear->LinearLayer8 DELTA_LANES
  ->LinearAttentionCore->DeltaTile PIPELINED2; FP32defaultpreserved.
  Frozen source005 includesnewRTL+simIP (simIPcopiedaftermissingfilesfailedfirstbuild).
  Fullmodel delta4 regression RUNNING decoder_int4_delta4_002, comparesfinalhiddenbits
  toscalarINT4 run002. First delta4_001buildfailedmissingSim.sv, preserved.
- Fullplatform baseline source002 remains RUNNING platform_int4_001, ~10mincompute
  synthesis; uses scalarrecurrence. Do notoverwrite source002. DedicatedmoduleBD
  confirmedINT4=1. NoFPGAprogramminguntiltiming+functionalchecks. Neednewfullplatform
  source005 afterdelta4timing/fullmodelpass; watchmemorycompetingunrelatedU250build
  (~23GiB), DO NOTtouchU250 processes. 48GiBdiskfree;free+cache~20GiB.
- Local evidence directory collected denseOOCtiming,perlayerisolated,headsameinput,
  dual4statebitexact,weightaudits. Remainingoriginalresults remoteI.

## Update 2026-11-05 ~02:41 (CURRENT; supersedes older statuses)

- I=/opt/ssd/llama-fpga-z19-qwen35-int4-20261105; B=...qwen35-08b-20261104.
- Board STILL validated FP32 platform006 + normal-runner ELF001; idle. NO INT4 programmed.
- INT4 dual-row layout weights_int4_001 COMPLETE 236083200bytes/core; all386dense
  matrices EXACT code/scale roundtrip audited independently, FP32constants byteexact
  against B/weights_fp32_002. audit.log PASS. Plan runtime_plan_int4_001 generated,
  magic35350403 imageID51333502; stateABI3. GPTQheldout blue/arithmetic CPU pass below.
- QwenDenseInt4x32 complete integerdot/blockA16/FP32scale/wideacc streamingcore.
  QwenDenseDmaInt4 8outstanding/256beatreservedFIFO, drains acceptedrequests onerror.
  QwenDenseDmaInt4Dual two engines even/odd rowstripes, independent AXI/mergeorder.
  dense_int4_001 PASS10numericcases; dense_dma_int4_001 PASS numeric+error/drain;
  source002 latest quantizer repair also PASS block_quant_003 213blocks,
  dense_dma_int4_003 allcases and dense_dual_int4_002 independentports/errors/recovery.
  block_quant002/dense_dma002 failed BUILD ONLY (extra parentmodules invalidtop),
  corrected source lists for003. Dual001 missingalgorithm include; fixed002.
- DenseOOC route001 FAILED WNS-.325 quant BRAM->RNEoutput path. Split quantizer into
  READ/PREP/SHIFT/ROUND/OUTPUT; route_dense_int4_002 now PASS WNS+.701,hold+.010,
  TNS/THS0 200MHz with registeredboundaryharness and real FP32IP. Dotroute004 alsoPASS.
  Wholeplatform closure PENDING, do not claimboardready.
- Integrated canonical RTL parameterINT4 default0 through ComputeHost/DecoderPair/
  ProjectedLinear/Full/MLP/Head using NEW QwenDenseSelect adapter. Full secondary
  readport plumbing, INT4 bypasses QwenReadStripe: core0 HP0+HP1;core1 HPC0+HPC1.
  FP32default paths preserved. NewHostControl parameteridentity. Source snapshot
  source_002 (currentquantizer), earlier integrated_src001 oldquantizer. Platform
  lint both modes PASS but fullfunctionaltest pending. Do notrerun /tmp integration
  patchscript(non-idempotent). No userScala modified bythiswork.
- CPU capture_prefix1_001 PASS exactGPTQweights+A16hooks; new optional flags on
  qwen35_capture_decoder.py. Full24layer RTL compare RUNNING
  qwen35-int4-decoder-prefix1-001-20261105; I/decoder_int4_001/runtime_prefix1.log.
  First5layers passed oldstrictthresholds, layer4rel9.78e-5; mayhit quantization
  rounding accumulation tolerance next. Investigate beforeloosening thresholds.
  NEW qwen_decoder_int4_runtime.cpp tests4readports,shortbursts,statewriteordering,
  embeddings. Testbench only1outstanding/port (multioutstandingseparateunitPASS).
  Source002 + run_decoder_int4_prefix1_001.sh. Finalheadnotincludedyet.
- Fullhardwarebuild LAUNCHED qwen35-int4-platform-001-20261105,
  I/platform_int4_001/build.log; exact sourcehashes there. Reads source002,
  qwen35_platform_int4_build_001.tcl +qwen35_platform_int4_bd_001.tcl; explicit
  INT4=1, resetAUXhigh1/EXThigh0, originalPSDDR/GEM/clock200MHz. No auto-boardprogram.
- Newlocal runner supports plan403 andembeddingW4dequant; validates imageID matches
  plan. Mocktest PASS FP32flow plus crossformatreject/INT4stripeendpoints/signs.
  Frozen runner_source_002/bringup +tests; NOTcompiledELF yet, NOTinstalled.
  qwen35_generate.py host readsplanmagic toselectidentity. Needuploadhostsource.
- Next: finishdecoderprefix1 +head/longprefix; compile newrunnerELF; fullplatform
  timingcheck; onlythenprogramZ19exactserial210512180081 PS-TAP andloadweights.
  PreserveoldFP32rollback. Need quantizedCPUlongcaptures/continuation metadata
  compatibility (capturecurrentlyappend_reference expectsFP32dtype reference).
  Neednormalendtoend measured INT4tok/s, no guarantee oftens/s untilmeasurement.

## Update 2026-11-05 02:06 (CURRENT)

- Board NOW running FP32 bitstream with NEW normal-runner ELF
  I/runner_software_001/network_loader.elf SHA256
  6d40a098761c1b179a30c358e3686d333f8b6722fb62354813ce651d0a699858.
  No PL reflash/DDRreset. Safehalt+newloader logs I/runner_board_001/{halt,start}.log.
- Actual normalpath board PASS I/runner_board_002/{arithmetic,blue32}.json/log.
  No perlayer networkcommands/readback/oracle; generated[19,248046,198,248044] both.
  arithmetic26input TTFT40.3716s decode0.44638tok/s;
  blue3259input TTFT90.8574s decode0.44522tok/s, total97.5956s.
  This ISmeasured normalFP32generation includingPS/PLcopies, NOTINT4performance.
  Showsdiagnosticremovalaloneinsufficient; lowDDR single-outstanding likelymajor.
  qwen35-normal-runner-board-002-20261105 completedPASS; noactiveboardclient.
- First runner_board001 failedhosttokenizerreturnshape beforelaunch(nohardwarejob).
  Fixedqwen35_generate.py normalizeBatchEncodingtensor toflatints;002rerunwithout
  loaderrestart. Normalhostsource I/runner_source_001/qwen35_generate.py.
- Newrunner actualheader mocktest PASS malformed/truncatedplan,contextlimits,
  EOS,firsttokenonlyclearstate, timeoutcannotreleaseactiveDMA. Testsunder
  I/runner_source_001/tests/test_qwen35_runner.py, localz19/tests. NewC/header
  compilednoCwarnings (usualbaremetalRWXlinkwarningonly).
- Dot32 GROUP_BEATS1/2/4 all2000groupsPASS. Route001internalOOCWNS+3.483ns,hold+.014,
  LUT2544,FF1380,DSP0. But inputmultipliersI/Ounconstrained in001; route002 tried
  addingexplicitI/O delays butfailedinvalidremove_from_collection(TclSynopsyscmd).
  CURRENT qwen35-int4-dot32-route-003-20261105 usesget_ports-filter, explicitI/O
  max/min0with5nsclock tocoverboundarypaths. I/route_dot32_003/route.log routing.
- NEW QwenBlockQuant16.sv actual128FP32->A16 power2block quantizer withRNE,
  saturation+/-32767,minscale-149, nonfiniteblockrejectnooutput. 213blocksPASS
  I/block_quant_001/test.log includesfloatmax,subnormals,ties,randomscales,stalls.
  Source source_001, fixturegen_qwen_block_quant.py andqwen_block_quant.cpp.
  Memory128x32 syncRAM; LOAD->SCALE->READ->CONVERT->OUTPUT, ~4cycles/element with
  outputstall. NotyetOOC/vendor/fullintegrationtested. Candidate128groupfixed
  matchesqualifiedGPTQcodes. Needintegergroupscaling/fullGEMV+DMAintegration next.
- GPTQW4A16qualification PASS recordedbelow; no needrepeatnaiveRTN. Preserved
  quantizedpackedcodes I/gptq_g128_001, mustexporttheseEXACTcodes/scales.
- Nextdenseperformance architecture shouldconsider2parallel32-lane engines/core
  processingeven/oddrows with2AXI128ports/core (4total), interleaveoutputs tokeep
  roworderwithoutlargebuffer; thisrequiresnewstripedrowABI andsecondaryreadports
  throughwrappers/top. Single32lane/corecannotachievetens/sbyitself. Alsoconsider
  vectorized4lanerecurrentpipeline afterdensebaseline. Recordtimingbeforechanges.

# Current INT4 performance task (2026-11-05 ~01:56)

User explicitly requested high-performance INT4 version and removal of diagnostics.
Continue implementation, do not stop at plan/status. No subagents authorized.
Repo /Users/shliba/llama-fpga. Remote monkey reachable. New root
/opt/ssd/llama-fpga-z19-qwen35-int4-20261105 (I below). Validated originalFP32 root
/opt/ssd/llama-fpga-z19-qwen35-08b-20261104 (B), board still that image/currentbatch
ELF software_002. No new hardware programmed this turn. Old0.6B rollback intact.
Skill fpga-rtl-timing read/applied; TIMING_AND_ARCHITECTURE.md written beforeRTL.
No AGENTS.md found at ancestor locations. Working tree already verydirty, don'treset.

## Completed

- qwen35_int4.py signed W4 group128 [-7,7], FP32 scales, packedlowfirstnibble;
  A16 dynamicpower2 blockscale, RNE/clamp32767, normal/subnormalhandling numerical
  Python reference. qwen35_int4_reference.py quantized officialmodel tests.
- NaiveRTN FAILS onCPU, NOTFPGA: I/reference_w4a16_001 and reference_w4g128_003
  answer2 for2+2/repeatblue; W4g32 reference_w4g32_002 arithmetic4 butblue2. All
  failures preserved. W4A16vsW4FP32samefailure isolatesweights, notactivation.
- qwen35_gptq.py independent CPU implementation GPTQ (paper Algorithm1, primary
  https://github.com/IST-DASLab/gptq/blob/main/gptq.py reviewed). 24 varied bilingual
  calibration prompt/assistant pairs exclude2+2 andblueheldout. 958vectors/layer,
  H=XTX, damping1%, contiguousgroups128, noactorder (hardwarefriendly), rowtiles4096.
  Quantizesall dense matrices includingtiedembedding usinglm_headH; conv/norm/state
  remainFP32. Savespackedcodes/scalespermat andSHAmanifest (nooriginalweightschange).
- I/gptq_g128_001 export COMPLETE; serviceqwen35-gptq-001-20261105 finished.
- I/reference_gptq_w4a16_001 PASS arithmetic,blue8,blue32 all4+EOS. Chinese text
  generated but claims7900万parameters incorrectly; NOTgeneraleffectivenesseval.
  serviceqwen35-gptq-reference-001-20261105 completed. Quantizedmodelmuststillbe
  validatedagainstactualRTL arithmetic and broaderprompts. Do notclaimonboardINT4.
- NEWRTL z19/rtl/QwenInt4Dot32.sv exact32signed4×signed16 dot, GROUP_BEATS parameter
  1/2/4, product+5registeredreductionstages, signed32groupacc,16creditresultFIFO.
  Inputregistereddataunconditional (nohugeCE/resetfanout), validtags/resetdrain,
  outputstableunderstall. 2000groups GROUP_BEATS4 extrema/backpressure/reset PASS
  I/dot32_001/test.log, qwen_int4_dot.cpp. InitialbuildfailedrelativeC++path, retry
  build_retry.log usesabsolute. GROUP_BEATS1/2 tests stilltodo.
- Dot32 standalone OOC200MHz ROUTEPASS I/route_dot32_001/{route.log,routed_timing.rpt,
  utilization.rpt,drc.rpt,dot32.dcp}. qwen35-int4-dot32-route-001-20261105 completed.
  Needcollectexactslack/resources. OOCnotfullplatformproof.
- New boardresident scheduler HEADER z19/bringup/qwen35_board_runner.h written,
  integratedinto canonical qwen35_network_loader.c. NOTCOMPILED/TESTED/DEPLOYEDYET.
  Planop8 parsesexistingFP32 plan.bin 0x35350402; op9 launchesasyncnormalinference
  frompromptIDs+maxnew; op10 status/token/timestamps;op11cap0x51335201 andtimerfreq.
  NoCPUgolden/intermediateEthernet. A53runs24layers,passes1024hiddenlocally,
  readsresidentweights/params,computesRoPEcos/sin,headonlylastpromptandgeneratedsteps,
  emitsactualgreedytokens/EOS. PerlayerPS/PLCSRcopiesstillremain (futureopt).
  Runsrunner_step innetworkmainloop; rejectsconfig/memorywriteswhilejobactive;
  timeoutsdrainDMA beforeidlepublication. InitialformatFP32ONLY; INT4embedding and
  planID mustbeexplicitlyaddedwhennewlayoutready. PreservefrozenB/software_source002.
- Existing test_qwen35_batch.py updatedharness runner_active +headerboundary; all4
  testsPASS afterloaderintegration. DoesNOTtestnewrunneritself. NeedrunnerCmocktests,
  compilednewELFinfreshworkdir, boardFP32regressionnofullreflashneeded toverify
  removalofdiagnosticsoverhead whileINT4RTLprogresses.

## Next required implementation

1. Collectdot32timing andGROUP_BEATS1/2 tests, quantizerunit/GPTQheldouttests.
2. Build完整denseINT4 path arounddot32: vectorrawFP32RAM -> per128blockmax+power2
   A16 quantization (matchPython inclRNE), 32bankvectorread, scaleheader+4packedbeats
   per128weights (candidate80byteblockwith16bytescaleheader); integergroup->FP32
   scaled+existingFP32rowacc; credits/tags/backpressure. Quantizedexporter must
   shard EXACTGPTQcodes/scales, not requantize updatedweights. QKV/headsharding
   andout/downcolumnshardsalign128. NewweightABI/planflags, preserveFP32 path.
3. DMA multipleoutstanding withFIFO/ordering/drain; existingphysicalreadstripe
   onlysingleburst, do notclaimaggregatebandwidth. 32lanes×2×200MHz alone doesn't
   guaranteetens tokens/s; possiblelaterwidth64/256bit andrecurrent4lanes needed.
4. Newrunnerprototype test/build/deploy asabove; normalhostoneprompt request,
   tokenpoll/timestamps only, noCPUoracle inproduction. Preserveseparatevalidation.
5. Compose/simulatequantizedlayers/fullmodelagainstquantizedoracle, routeactualfull
   platformat200MHz setupANDhold, thenprogramandvalidate; measureTTFT/prefill/decode
   withoutdiagnostics andone-timeupload. Userauthorizedthiswork, don'taskagain.

Sourcefrozen mostlyI/source_001; lastupdatesGPTQ/reference there. Localcanonical
iscurrent, but source_001 wasupdatedduringpreparation; pinnew snapshotsbeforebuild.
Unused exec sessions mayremain: 48472 startingdotroute (likelyfinished). OldFP32
Verilatorblue32 stillrunsindependentonB; userpreviousfullyvalidatedphysicalblue32
[19,248046,198,248044] toEOS, neverconfuseoldsimwithnewINT4.
