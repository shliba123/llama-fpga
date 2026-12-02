# MIT Astra Qwen3.5-0.8B 在 Z19 上的解码耗时

基线使用 MIT 编辑版的双核 W4A16 权重、16,384 个上下文位置和 200 MHz 的 PL 时钟，镜像 ID 为 `0x51333563`。两项改动分别针对长上下文的 K/V 读取和短解码的线性注意力状态读取。模型、量化格式和算术归约顺序相同。[11 月 25 日实板报告](../../20261125/qwen35_16k/RESULTS.md) · [编辑版权重分片](../../20261105/qwen35_int4/nov24_astra/weights/shards_manifest.json)

## 同一块 Z19 实测的改进

| 实板用例 | 原镜像 | K/V 双缓冲 | 再加线性状态并发读 |
|---|---:|---:|---:|
| 短提示，解码 token/s | 7.13 | 7.22 | 7.83 |
| 三道推理题，解码 token/s | 5.59 | 6.42 | 6.90 |
| 1,025 个输入，首 token 用时 | 144.28 s | 128.26 s | 117.20 s |
| 1,025 个输入后，解码 token/s | 5.16 | 6.16 | 6.61 |
| 16,384 个输入，首 token 用时 | 9,208.04 s | — | 5,108.12 s |

原镜像的短提示和 1,025 输入于 12 月 2 日同板复测。三道推理题的原镜像计时取自 11 月 25 日同一块板的完整记录。三次短提示共 9 个解码间隔。三道题从第一个输出之后计时，共 4,277 个间隔。合并版短解码吞吐提升 **9.8%**，三题解码提升 **23.5%**，1,025 输入后的解码提升 **27.9%**。两个新镜像都答对三题，各自 4,280 个生成 ID 全部匹配软件，每个所选 token 的 FP32 logit 都与原实板记录逐位相同。[逐项核对和计时](board_comparison.json) · [原镜像本次实测](physical/original) · [K/V 版](physical/candidate) · [合并版](physical/state)

原镜像、只改 K/V、两项合并的三题解码分别用 **765.63、666.08、619.87 s**。对三题中绝对位置 40 至 1,585 的相邻输出时间拟合，仅改 K/V 时，每多一个历史位置的增量从 **54.99 降到 24.69 µs**。加入线性状态并发读后，增量为 **24.70 µs**，同时每步固定耗时从 **136.95 降到 126.14 ms**。三版拟合的单步均方根误差均小于 0.22 ms。这两项板上变化分别对应历史 K/V 扫描和 18 层线性注意力读取递归状态。[三版板上时间戳拟合](board_comparison.json)

16,384 个输入的端到端测试覆盖 11 月 25 日的原镜像和 12 月 2 日的合并版。合并版用 **1 小时 25 分 08 秒**给出与软件一致的 token `256`，比原镜像少 **1 小时 08 分 20 秒**，整段输入吞吐从 **1.779 提到 3.207 token/s**。固件对 16,385 个输入返回状态 1。对合并版按原方法每分钟读取一次 A53 进度，85 次采样的位置从 90 严格递增到 16,282，错误码均为 0。最后一个完整采样区间实测 **1.931 个输入 token/s**。这些区间的拟合为 **100.73 ms + 0.02576 ms × 位置**。[16K 板上结果](physical/state/prefill_16384.json) · [软件预测](../../20261125/qwen35_16k/physical/qualification/cpu/software_16384.json) · [分钟采样](physical/state/prefill_progress.log) · [固件超限回执](physical/state/overflow.json)

![同一 Z19 上三种 RTL 的推理题解码时间，以及原镜像和合并版的 16K 预填充时间](board_timings.png)

## 原镜像的实板计时

- 对 4,293 个板上解码间隔拟合，处理绝对位置 `p` 的时间约为 **137.17 ms + 0.05499 ms × p**。实测位置为 40 至 1,585，拟合均方根误差为 0.179 ms。三份独立的推理记录各自得到的斜率在每位置 54.97 至 55.02 µs 之间。原来的 7.12 token/s 来自短提示后的 9 个解码间隔。三道推理题的 5.59 token/s 来自 4,277 个间隔，第一项输出随提示预填充完成。[板上计时拟合](board_fit.json) · [原始解码时间戳](../../20261125/qwen35_16k/physical/qualification/board)
- 16,384 个输入的首个预测用时 **9,208.04 s**，整段平均 **1.779 个输入 token/s**，最后一段实测 **0.982 个输入 token/s**。从位置 30 到 16,370 的 154 次 JTAG 采样估算，预填充每步约为 **112.83 ms + 0.05483 ms × p**。两组斜率接近。在末端，历史位置带来的时间约为每步 0.90 s。现有固件在中间输入位置跳过词表输出层，预填充和解码的固定耗时不同。[位置采样](../../20261125/qwen35_16k/physical/qualification/board/prefill_progress.log) · [拟合程序](analyze_board.py)

## 长上下文的 K/V 读取

每个历史位置在 6 个全注意力层中合计需要读 **24,576 字节**，由 2 个并行核、每核一组 K 和 V、每向量 256 个 FP32 分量得到。末端单步需要扫描 **384 MiB** 的历史 K/V。用这项增量流量除以预填充的实板增量时间，得到约 **0.448 GB/s**。这是 K/V 随位置增长所对应的有效处理速率，整机 AXI 总流量另行统计。[实板拟合和流量计算](board_fit.json)

原 K/V 模块先用 DMA 读完一个向量，再逐项读出并发送 256 个分量。候选镜像 `0x51333564` 使用两个向量缓冲区，计算单元消费前一个向量时，DMA 可以读取下一个向量。每四个分量共用一次 128 位本地 RAM 读取。成功读完整个向量才交给计算单元，DDR 出错时仍按顺序交付之前完整读回的向量。[候选 RTL](../../../vivado/qwen35_native16k/prefetch/QwenKvCacheFp32.sv)

完整缓存注意力模块在相同的请求、相同的数学输入和随机停顿规则下完成新旧 RTL 对照。16,384 位置、额外首拍延迟分别为 0、32、64 和 100 拍时，原版 / 候选的周期分别为 23,344,234 / 11,915,420，27,539,322 / 11,915,571，31,734,503 / 14,956,575 和 36,452,616 / 19,675,665。对应 **1.85 至 2.31 倍**的模块加速。每次成功执行的 1,024 个输出在新旧 RTL 间逐位相同。另有 127 个位置的稠密随机输入、K/V 读错、写错、后续命令恢复、暂停和地址边界检查。[完整周期和输出 SHA-256](attention_cycles.json) · [K/V 握手测试](kv_protocol.json)

在 Z19 的同一型号器件上单独综合和布线这个模块，资源从 **10,096 LUT、8,850 个寄存器**降到 **186 LUT、203 个寄存器、4 个 RAMB36E2**。新模块在 5 ns 时钟约束下的最差建立、保持余量为 **+3.199 ns、+0.046 ns**。这些数字来自单个 K/V 模块的独立布线。[独立布线统计](ooc.json) · [Vivado 模块报告](ooc)

K/V 双缓冲版已完成 **200 MHz 整机布线和位流生成**。旧整机使用 297,593 LUT、273,964 个寄存器和 622 个 RAMB36。新整机使用 276,774 LUT、256,522 个寄存器和 630 个 RAMB36，DSP 数同为 658。新整机 417,532 条待布线网络全部完成，建立和保持余量分别为 **+0.019、+0.006 ns**。Vivado 报告含 172 项 Warning 和 464 项 Advisory，Error 和 Critical Warning 均为零。已在本地对解压后的位流和配套固件复核构建 SHA-256。[整机资源与时序](whole_design.json) · [位流 0x51333564](../../../BITSTREAMS.md) · [固件](physical/candidate/network_loader.elf.gz) · [核对程序](score_builds.py)

## 短解码的耗时和流量

在原镜像上另跑了两遍同一条 256 输出的推理任务。常规运行和只读 A53 固件阶段的采样运行分别得到 **6.8385 和 6.8383 token/s**，两遍各 256 个输出都与参考相同。502 次解码采样中，321 次（63.9%）处于线性注意力层的执行及结果回读，78 次（15.5%）处于全注意力层的执行及结果回读，71 次（14.1%）处于词表计算。两类层的执行阶段均包括各自的 MLP。另有 31 次采到逐层配置，1 次采到输入嵌入。下文的双核 RTL 计数进一步拆开同一层的 MLP、注意力和状态 DMA。[固件实板阶段采样](physical/sampling/summary.json) · [原始采样](physical/sampling/samples.log)

按板上固件的顺序运行完整双核 RTL，连接五个读端口和两个写端口。模拟 DDR 每拍最多接受三个 16 字节数据传输，200 MHz 下总上限为 9.6 GB/s。默认从接收地址到可返回首拍额外等待 64 拍。A53 的寄存器访问经真实 AXI-Lite 握手，ARM 指令执行时间和 PS 内部 DDR 仲裁没有建模。这些时间用于比较改动。[整机计时模型](../../../tests/qwen35_profile/profile.cpp) · [仿真入口](../../../tests/qwen35_profile/measure.py)

- 使用 SHA-256 与发布记录相同的两个 MIT 权重分片，输入 `[248045]`。原 RTL 和 K/V 改动后的 RTL 都连续生成 `[846, 198]`，两个所选 token 的 logit 位模式也一致。独立 PyTorch 使用同一组重新量化的权重，得到相同的两个 token。第二步的线性注意力占原版总周期的 **50.7%**，MLP 占 **22.2%**，词表输出占 **17.7%**，全注意力占 **4.5%**，控制和归一化等合计占 **4.8%**。[原版整机](profile_original_astra.json) · [K/V 候选整机](profile_candidate_astra.json) · [PyTorch 对照](software_short.json)
- 用零值 W4 权重和零初始状态，从指定位置单独运行一个完整解码步。第 64 个位置的总耗时从 **104.93 ms 降至 102.99 ms**，约快 **1.9%**。第 1,024 个位置从 **158.80 ms 降至 127.36 ms**，约快 **24.7%**。总线字节数在两版之间完全相同。位置是从 1 开始计数，报告内的 `position` 从 0 开始。[64 位置原版](profile_original_63.json) · [64 位置候选](profile_candidate_63.json) · [1,024 位置原版](profile_original_1023.json) · [1,024 位置候选](profile_candidate_1023.json)
- 同一短解码步在位置 1 经 PL 的 AXI 实际完成 **492,640,256 字节读、20,668,416 字节写**。整个词表输出矩阵占 158,924,800 字节，MLP 占 165,150,720 字节。四类密集权重每步总共 469,934,080 字节。维持现有单路自回归和存储格式，仅权重的理想上限为 **20.43 token/s**。计入该步已观察到的全部 AXI 读写后，9.6 GB/s 对应 **18.70 token/s**。30 token/s 至少需要每秒 **15.40 GB** 的有效负载。更多并发读可以减少空等。超过这个物理流量上限需要减少每个输出 token 搬运的字节，或增加独立内存带宽。多请求共用一次权重读取能够提升总吞吐，单个请求的延迟需单独测量。[编辑版权重流量](board_fit.json) · [完整 RTL 传输计数](profile_original_astra.json)

![原镜像板上每步耗时随位置增长，以及 64 个位置时三种 RTL 的完整解码步耗时](timings.png)

## 线性注意力状态 DMA

第 64 个位置，原版一次完整解码中，两核并行工作。只看 core0 在 18 层线性注意力所花的时间，密集投影为 16.66 ms，递归状态读 DDR 为 14.93 ms，状态写回为 9.22 ms，递归计算为 6.08 ms，卷积状态传输为 2.26 ms。两个核的时间分别统计。每个 64 KiB 的递归状态矩阵被拆成 256 个 256 B 突发，原控制器收到一个突发的最后一拍后才发下一地址。[逐核阶段计数](profile_original_63.json)

另一个候选镜像 `0x51333565` 保留 K/V 双缓冲，并允许同一线性状态读 DMA 最多有 **4 个**按序返回的读突发。DDR 的首拍延迟和总带宽约束与前两版相同。第 64 个位置，core0 的递归读取时间降至 **3.77 ms**，卷积状态传输降至 **1.22 ms**。完整解码步从原版的 **104.93 ms 降至 90.77 ms**，吞吐提升 **15.6%**。相对只改 K/V 的版本，吞吐进一步提升 **13.5%**。三版此步均读 494,163,968 字节、写 20,668,416 字节。另做一个单独对照，只在线性状态读地址上取消额外 64 拍首拍等待，保留 K/V 改动和原先每次只发一个突发的控制器，得到 90.09 ms。这反映了此项延迟在该模拟内存条件下的影响。[状态并发读取 RTL](../../../vivado/qwen35_native16k/prefetch/QwenLinearStateDma.sv) · [整机周期](profile_state_63.json) · [延迟对照](profile_candidate_state0.json)

状态 DMA 在 192 突发的卷积缓冲和 256 突发的递归缓冲上均实际观察到 4 个未完成读取。两种尺寸各测了九次命令，覆盖读取暂停、最多只能接收一个地址、首中末突发注错、写入数据与响应错误、40 位地址边界和后续命令恢复。[协议测试](state_dma.log) · [测试源代码](../../../tests/qwen35_state_read_ahead.cpp)

两项改动合并后的整机也已完成 200 MHz 布线，418,323 条待布线网络全部完成。建立、保持余量为 **+0.024 ns、+0.010 ns**，共使用 277,089 LUT、256,809 个寄存器、630 个 RAMB36、28 个 RAMB18 和 658 个 DSP。相对只改 K/V 的镜像，状态读请求队列共增加 315 个 LUT 和 287 个寄存器。Vivado 记录 176 项 Warning、464 项 Advisory，Error 和 Critical Warning 均为零。[三版整机统计](whole_design.json) · [位流 0x51333565](../../../BITSTREAMS.md) · [固件与报告](physical/state)

使用 MIT 实际权重做两步正常生成时，三版的 token 和所选 logit 的 32 位位模式逐步相同。第二步已建立递归状态。原版、只改 K/V、再加状态并发读分别用 **20,290,907、20,282,367、17,840,851 拍**，两项合计提升此步吞吐 **13.7%**。第一步清空状态并跳过历史递归状态读取，状态并发读对这一步没有额外收益。[实际权重状态并发读记录](profile_state_astra.json) · [三版逐项对比](comparison.json)

第 1,024 个位置加入两项改动后，整步耗时为 **115.14 ms**，相对原版 158.80 ms 的吞吐提升 **37.9%**。第 16,384 个位置在零初始状态下单独运行一整步，原版、只改 K/V、再加状态并发读分别为 **1,020.49、517.19 和 504.99 ms**，两项合计吞吐达到原版的 **2.02 倍**。三种 RTL 的分阶段读写字节数、输出 token 和所选 logit 位模式完全相同。[1,024 位置记录](profile_state_1023.json) · [16,384 位置原版](profile_original_16383.json) · [K/V 双缓冲](profile_candidate_16383.json) · [再加状态并发读](profile_state_16383.json)

两项改动后的末端单步仍有 **83.2%** 的周期花在六个全注意力层。K 和 V 各通过一个 32 位接口送往计算单元，每个已就绪的核每拍接收一个历史分量。两个核合计最多每秒接收 1.6 GB 的历史 K/V，末端 384 MiB 的 K/V 即使连续送入也需要 **251.66 ms**。要进一步缩短长输入的耗时，可以让计算单元同时处理多个分量或多个历史位置。点积与注意力加权求和的 FP32 归约顺序会影响结果，需继续用实际权重核对。[注意力单元接口](../../../rtl/QwenFullAttentionCore4.sv)

在当前 DDR 配置下，单个请求达到 30 token/s 的每步总流量预算是 **320 MB**。即使 DDR 连续满速工作，相比短解码已观察到的 513.31 MB 也至少要减少 **37.7%**。第 16,384 个位置的整步实测 RTL 计数为 895,244,288 字节读、20,668,416 字节写，仅这项流量就把 9.6 GB/s 下的理论上限降到 **10.48 token/s**。若要求满 16K 后连续以 30 token/s 解码，当前读写量需要 **27.48 GB/s**，其中历史 K/V 本身就需要 12.08 GB/s。短解码中，MLP 与词表输出权重每步共计 324.08 MB，超过整个 30 token/s 的流量预算。若要求单个请求达到这一速度，需要一起考虑权重流量和独立内存带宽。[权重分项](board_fit.json) · [末端读写计数](profile_state_16383.json)

## 权重布局还能减少多少流量

两个 SHA-256 匹配的真实 MIT 分片共含 386 个密集矩阵、5,874,176 个 INT4 分组。每组有 4 字节 FP32 缩放系数、12 字节零填充和 64 字节权重码。逐组移除填充、补回零后，全部 469,934,080 字节逐字节匹配。保留缩放系数和权重码可以把密集矩阵压到 **399,443,968 字节**，理论上每个输出少读 **70.49 MB**。若每个矩阵行都独立按 16 字节对齐，密集矩阵为 399,837,184 字节。[实际分片扫描和假设流量](weight_padding.json) · [扫描程序](audit_weight_padding.py)

保留其他读写，按行对齐方案对应短解码 **443.21 MB/token**，9.6 GB/s 下的上限约 **21.66 token/s**。这是已核对的文件格式推算，两版候选镜像仍使用原 80 字节分组。要兑现这项收益，需要同步修改分片导出、地址步长和密集矩阵读取器，并在 128 位总线上连续取数。当前读取器每组接收一个独立的 16 字节头，其余四拍是权重码。[现有分片导出](../../../tools/qwen35_int4_weights.py) · [现有密集矩阵计算单元](../../20261105/qwen35_int4/source_018/QwenDenseInt4x32.sv)

还有一项与外部 DDR 带宽独立的开销。每次解码，A53 从 24 层各读回 1,024 个 FP32 隐藏分量，随后把同一份数据写给下一层或词表输出。每个分量的发送需要一次索引写和一次数据写。24 次传递合计产生 **24,576 次 AXI-Lite 读和 49,152 次写**。在 PL 内直接转送这 4 KiB 的层间向量，可以省去这些访问。计数来自固件的正常推理循环，计算其实际节省时间还需要单独的板上对照。[固件中的层间读写](../../../bringup/qwen35_board_runner.h)

## 复现方法

以下命令从仓库根目录运行。Python 需要 NumPy，编译使用 C 编译器和 Verilator。图可通过本目录的 `plot.py` 和 Matplotlib 重新生成。两个实际权重分片由计时工具对照分片清单逐个校验 SHA-256。

```sh
work=$(mktemp -d)
report=z19/reports/20261202/qwen35_performance
python3 z19/tests/test_qwen35_context16k.py "$work/original"
python3 z19/tests/test_qwen35_context16k.py "$work/candidate" --prefetch-kv
python3 z19/tests/test_qwen35_context16k.py "$work/state" --prefetch-state
python3 z19/tests/test_qwen35_kv_protocol.py "$work" "$work/kv_protocol.json"
python3 z19/tests/test_qwen35_state_dma.py "$work/state"
python3 z19/tests/measure_qwen35_attention.py "$work" "$work/attention_cycles.json"
for variant in original candidate state; do
    python3 z19/tests/qwen35_profile/measure.py "$work/$variant" "$work/$variant-63.json"
    cmp "$work/$variant-63.json" "$report/profile_${variant}_63.json"
    for position in 1023 16383; do
        python3 z19/tests/qwen35_profile/measure.py "$work/$variant" "$work/$variant-$position.json" --built --position "$position"
        cmp "$work/$variant-$position.json" "$report/profile_${variant}_${position}.json"
    done
    python3 z19/tests/qwen35_profile/measure.py "$work/$variant" "$work/$variant-astra.json" --built --position 0 --weights "$weights_dir"
    cmp "$work/$variant-astra.json" "$report/profile_${variant}_astra.json"
done
python3 "$report/analyze_board.py"
python3 "$report/compare_profiles.py"
python3 "$report/audit_weight_padding.py" "$weights_dir"
python3 "$report/score_builds.py"
python3 "$report/score_board.py"
python3 "$report/plot.py"
```

运行实际权重对照时，`weights_dir` 为包含两个 MIT 编辑版 `core*.int4.bin` 的目录。独立模块的 Vivado 检查可在空目录运行 `vivado -mode batch -source cache_ooc.tcl -tclargs <staged-rtl>`，指定本仓库中的 Tcl 和对应的已准备 RTL 目录。[模块布线 Tcl](../../../vivado/qwen35_native16k/prefetch/cache_ooc.tcl)

## 实板对照记录

12 月 2 日重新识别到 11 月验证过的替换板。其 USB 转接器已枚举，但 Linux 的 `ftdi_sio` 当时占用了专用 JTAG 接口。释放该接口后读到了完整的 xczu19、PSU 和 A53 调试目标，三项板卡 DNA 与上次相同。使用同一 x64 DDR 配置重新初始化后，八个窗口的四组图样和跨窗口地址测试通过。实验在独立目录中准备原镜像、K/V 双缓冲版和增加线性状态并发读取版，地址计划和两份编辑权重共用。三版实板的输入和输出已按原报告中的同一组提示逐项比较。[JTAG 和板卡身份](board_driver_probe.log) · [候选构建记录](build_receipt.json) · [状态并发版构建记录](state_build_receipt.json) · [实板对照程序](board_ab.py)

首次装载完成 31 个 4 MiB 数据块的写入与独立校验后，JTAG 服务停止响应。重新连接后读出的板卡 DNA、DDR 配置、时钟和空闲镜像均相同。第二次装载完成 core0 全部分片并越过第一次停住的地址。读取 core1 的 `0x462B9000` 时，FTDI 报告 USB bulk read 失败。此次共完成 81 个逻辑块的字节核对。错误发生后再次读出正确的板卡身份和 DDR 状态。后续流程改为 10 MHz JTAG、每次传输 256 KiB，逐块保存独立回读的原始字节，按地址拼接后与两个发布分片的 SHA-256 对照。[首次中断](physical/preload_interrupted_01.log) · [第二次的 USB 错误](physical/preload_interrupted_02.log) · [中断后板卡状态](physical/probe_after_second.log) · [分块回读程序](preload_parts.tcl)

13:59 将每核的 57 个物理读回文件按地址拼接，计算两份完整分片的 SHA-256，得到 `41af84df…b5bedea2` 与 `39861d84…4a3c41cc`，合计 472,166,400 字节均匹配 MIT 编辑权重。Linux 内核也记录了错误时同一 USB 序列号的断开与重新枚举。每次重配 PL 后，四段编辑权重都要再次验明 SHA-256。[完整权重回读](physical/preload.log) · [USB 内核记录](physical/jtag_usb_events.log) · [原镜像首次回读](physical/initial_51333563.log) · [K/V 镜像回读](physical/reload_51333564.log)

三版 1,025 输入后的 8 个生成 ID 与软件一致，所选 token 的 FP32 logit 与 11 月原实板记录逐位相同。[同日原版记录](physical/original/real_prompt_1025.json) · [K/V 版记录](physical/candidate/real_prompt_1025.json) · [合并版记录](physical/state/real_prompt_1025.json)

16:00 完成合并版满长与超限用例，按计划恢复已保存的原镜像。16:02 通过原固件正常入口再次运行短提示，读回镜像 ID `0x51333563`、容量 16,384、运行完成标志及空闲计算单元。4 个 token ID 与所选 logit 均与原版控制记录相同。两项改动的位流、固件和 Vivado 报告均归档于本性能分支。[恢复后的板卡状态和文件哈希](physical/restore_confirmation.json) · [恢复后的实际推理](physical/restored_blue.json) · [实板步骤完成记录](physical/completed_steps.json)
