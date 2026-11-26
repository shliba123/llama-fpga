# Qwen3.5 original FP32 bring-up host ABI v1

Control physical base `0x500000000`, size8KiB. Identity `0x51333501`.
All accesses aligned32-bit/fullWSTRB. Each AXI-Lite AW/W channel has an independent
capture slot; B/R responses hold under backpressure. Failed/unsupported accesses
return SLVERR. This ABI is incompatible with the old0.6B image and network loader.

| Offset | Read | Write |
|---|---|---|
|0x000|status: bit0busy,1done,2error,3selected-engine-ready|1 starts selected engine|
|0x004|identity|unsupported|
|0x008|last head token|unsupported|
|0x00c|last head FP32 logit bits|unsupported|
|0x010|stream index|set stream index|
|0x020|unsupported|vector word at index[9:0] to selected engine|
|0x024|unsupported|decoder norm word: index[10] post/pre, [9:0] element|
|0x028|unsupported|decoder parameter: index[19]core,[18:16]kind,[14:0]element|
|0x02c|unsupported|head finalnorm gamma at index[9:0]|
|0x100..0x1fc|64 configuration words|update while idle|
|0x1000..0x1ffc|1024 FP32 output words after successful decoder completion|unsupported|

Configuration word0: bit0 selectshead; otherwisedecoder. bit1fullattention,
bit2clearstate, bits[17:8]tokenposition. Four words perbase slot begin atword4:
core0low32, core0high8, core1low32, core1high8. Ten slots in runtime-plan order:
projection0/1/2/3,attention_out,state0,state1,MLPgate,MLPup,MLPdown.
Head uses slot0 for its two tiedembedding matrix bases. Words1..3 and44..63
reserved. Configuration and streams cannot be written whilebusy; no softreset.
Stream B response acknowledges actual engine handshake, not merely buffering.
START clearssticky done/error. Busy clears only after selectedengine completion;
failed commands invalidate sequence state and results. ResultRAM is a snapshot
of lastdecoder output; do not interpret it as the head's output. Head uses8/12.

`QwenComputeHost` multiplexes two logical128-bit DDR banks between decoder/head.
`QwenPlatform.v` exports six physical AXI masters: M0..M3→HP0..HP3, M4/M5→HPC0/HPC1.
Single-outstanding read bursts round-robin within eachbank; writes stayM0/M4.
This reference DMA does not overlap bursts, so sixports do not imply aggregated
bandwidth. Allclocked from PSpl_clk0≈200MHz (actual199999985Hz metadata). Perport
registerslices and SmartConnect bridge toPS. Retain DDR4_1600K/800MHz/CL11.

`qwen35_network_loader.c` is a separate A53 Ethernet program, compiled against
validated existing GEM3 BSP. It checksnewidentity before serving traffic and
restricts model/state DDR to the two allocated arenas. `qwen35_network.py` checks
originalweightSHA256, imageidentity, CRC for resident/uploads, all24layer outputs
andfinaltoken/logit againstgivenCPUfixture. `--verify-only` opens no board
connection. Host-mediated perlayer configuration/intermediate transfers are for
correctness bring-up, not accelerator throughput measurement.

Current tests: host AXI-Lite reorder/stall/RAM/error; readstripe2/4ports; actual
originalweight linear/fullattention layers viaAXI-Lite inclDDRfault/recovery;
full248320word head throughAXI-Lite. EntirePS+PL build running; no board verified.

For PL-only updates, the loader explicitly pulses PSPL0reset GPIO DATA_5bit31
afterconfiguration andbeforeCSRaccess, preservingallotherGPIO bitsandPSDDR.
Vendorfunctionalresettest covers this already-running-PSstartupscenario.
Do not rely solely on the POR behavior observed in functionalnetlists.

## Optional Ethernet configuration batching

Dedicated firmware capability request op7 (address/length zero) returns
`0x51334201, 1048576`. With this capability, op6 accepts a payload of little-endian
`(CSR offset u32, value u32)` pairs, address zero, nonzero length divisible by 8,
at most 1 MiB. The firmware buffers the entire payload and validates every offset
before applying any write. Only ordinary configuration/stream writes are allowed;
start register offset zero is forbidden. Compute must be idle. An incomplete
payload changes no registers; invalid entries abort the connection without any
batch writes. Valid writes execute in order and return payload CRC32 and byte count.
Validation is atomic; hardware execution is not transactional and cannot roll back
if the board loses power during writes. The host flushes before reads or a separate
op4 start. This changes Ethernet transport only, not RTL arithmetic or clocking.

`qwen35_network.py --batch` requires the capability explicitly. The original
scalar mode remains available. Firmware source and ELF are frozen separately for
reproducible comparisons; see the report's RESUME.md for the active artifact.
