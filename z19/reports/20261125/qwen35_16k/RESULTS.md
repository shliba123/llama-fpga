# Qwen3.5-0.8B 实板上下文扩容

11 月 25 日，替换后的 ALINX Z19 完成 MIT Astra 编辑版 Qwen3.5-0.8B W4A16 的 **16,384 位置实板验证**。单次填满 16K 后，板卡与同权重软件均输出 token ID `256`。三道在旧镜像上被截断的推理题全部给出正确最终答案，4,280 个生成 token 与软件逐个相同。19:37 全部测试结束，20:49 在 monkey 上再次读到镜像 `0x51333563`、容量 16,384、空闲计算状态和最后一次 `blue32` 的完整答复。[实板汇总](physical/qualification/board_summary.json) · [全部运行记录](physical/qualification/acceptance.log) · [最终镜像哈希](physical/qualification/final_resident.json) · [服务复查](physical/qualification/service_recheck.json)

## 上下文边界与吞吐

使用 40 个提示 token 加上上一轮实板生成的 985 个真实 token，形成第一个长输入。FPGA 在 144.33 秒给出首个 token，8 个输出 ID 全部匹配软件，为 `[262, 348, 256, 393, 16, 15, 19, 23]`。余下 7 个解码间隔的吞吐为 5.17 token/s。[1,025 个输入的实板输出](physical/qualification/board/real_prompt_1025.json) · [同输入软件输出](physical/qualification/cpu/software_1025.json)

满长用例保留这 40 个提示 token，再循环填入历史思考 token，用于验证位置寻址与缓存容量。一次提交 **16,384 个输入**，到首个输出共 **9,208.04 秒（2 小时 33 分 28 秒）**，平均输入处理速度 **1.78 token/s**。FPGA 与软件对同一输入均预测 `256`。独立 JTAG 观察每分钟读取一次固件状态，154 次采样的位置严格递增，错误码均为 0。在 8,192 附近的一分钟为 1.78 token/s，在 16,311 至 16,370 的一分钟为 0.98 token/s。6 层全注意力在每个新位置都要扫描更长的历史 K/V。另一条直接送入固件的 16,385 输入请求返回错误状态 1。[16K 实板输出与计时](physical/qualification/board/prefill_16384.json) · [同输入软件预测](physical/qualification/cpu/software_16384.json) · [固件逐分钟采样](physical/qualification/board/prefill_progress.log) · [超限回执](physical/qualification/board/overflow.json)

在下一个请求开始前，独立从 OCM 读到固件结束位置 **16,383**。从物理 DDR 取出第 3、23 层（从 0 编号）在两个核上位于 0、1,024、16,383 的 K 和 V，共 **24 个 256 维向量**。与同位置软件缓存比较，最低余弦相似度为 **0.9999999076**，最大相对 L2 误差为 **0.04301%**，最大分量绝对误差为 0.002401。对每个向量，仅在同层、同核、同类型的三个位置间比较时，24 次最高相似度都对应正确位置。[固件末位置回读](physical/qualification/board/terminal_kv/capture.log) · [各物理地址、向量误差](physical/qualification/board/terminal_kv/comparison.json) · [软件参考向量](physical/qualification/cpu_kv/kv)

装载后、运行满长输入后和整组测试结束时，三次 `blue32` 均回答 **4**，均以相同的四个 token 结束。这三次共九个首 token 后的解码间隔，合计 **7.12 token/s**。[初始短输入](physical/qualification/board/blue_before.json) · [满长输入之后](physical/qualification/board/blue_after.json) · [最终短输入](physical/qualification/board/blue_final.json)

## 推理题与原版对照

三题各自从原始短提示开始，采用贪心解码和相同的 16K 总位置预算。下列最终答案均出现在结束思考标记之后，模型随后自行输出 EOS。每题的 FPGA 输出既与同权重软件全程一致，也与旧 1K 镜像在截断之前的全部输出一致。[逐题评分、时长和逐 token 核对](physical/qualification/board_summary.json) · [原题](../../20261105/qwen35_int4/nov24_astra/thinking.json)

- **幂运算**给出 **1048**。40 个输入，1,341 个输出，较旧镜像多生成 356 个 token。整题 240.62 秒，解码 5.68 token/s。[实板输出](physical/qualification/board/think_power_16k.json)
- **库存题**给出 **60**。55 个输入，1,395 个输出，较旧镜像多生成 425 个 token。整题 255.10 秒，解码 5.60 token/s。[实板输出](physical/qualification/board/think_stock_16k.json)
- **矩形面积**给出 **162 cm²**。43 个输入，1,544 个输出，较旧镜像多生成 562 个 token。整题 285.64 秒，解码 5.50 token/s。[实板输出](physical/qualification/board/think_area_16k.json)

三题首 token 之后的 4,277 个解码间隔合计 765.63 秒，平均 **5.59 token/s**。另在 CPU 上用原版 Qwen3.5-0.8B 的 INT4 权重对照，采用相同提示、贪心策略和 16K 总预算。原版三题分别生成 16,345、16,330、16,342 个 token 后用尽预算，均停留在思考段，最终答复为空。最后一个输入位置直接给出第一个预测，因此最多可生成的 token 数为 16,384 减去输入数再加 1。[编辑版软件评分](physical/qualification/cpu/math_summary.json) · [原版软件评分](physical/qualification/cpu_base/math_summary.json) · [monkey 上的计分脚本](physical/qualification/score_physical.py)

## 与之前板卡记录的关系

11 月 24 日实际运行 MIT 权重的 Z19 镜像为 `0x51333533`，固件读回 **1024 个位置**。10 月 20 日的 **16,384** 是 Llama 7B 专用设计的容量。那次长输入收到 6,833 次提交，拒绝数为 0，随后应用户要求停止。Qwen3.5-0.8B 首期移植另行把上下文设在 1024。昨天三道思考题的完成情况只适用于当时的 1024 上限。[10 月实板停止记录](../../20261020/full_context/bringup_summary.json) · [Qwen 初期移植范围](../../../plans/qwen35_08b_port.md) · [昨天的实板容量回读](../../20261105/qwen35_int4/nov24_astra/resident.json)

## 16K 实现与验证

实板镜像 ID 为 `0x51333563`。位置索引从 10 位扩到 14 位，覆盖从 0 到 16,383 的绝对位置。两个核的注意力分数、softmax 和概率缓冲同时扩容。6 层全注意力的两路 FP32 K/V 缓存合计由 24 MiB 增至 384 MiB。每个计算核的物理 DDR 窗口由 256 MiB 扩至 512 MiB，权重与状态加对齐占用 428.109375 MiB。18 层线性注意力继续使用原有递归状态。主机布局工具已更新，能识别已实现的 1K 和 16K FP32 缓存，复测生成的两份二进制地址计划分别与旧板档案和本次实板逐字节相同。[内存布局及二进制计划哈希](layout.json) · [时序设计](timing.md) · [MIT 权重与版本](../../20261105/qwen35_int4/nov24_astra/weights/manifest.json)

用独立 FP64 软件参考检查全注意力、真实 RTL 的 K/V 存取和门控输出。测试向不同位置写入可辨认的数据，并使用随机 AXI 停顿。旧版 1,024 个位置通过。候选版在 **1,025 和 16,384** 个位置均通过，两次正常执行之间分别注入读错误、写错误并检查恢复。16K 的 1,024 个输出分量与参考的最大绝对误差为 **5.96 × 10⁻⁸**。这里的输入是模块验证向量。[1K 回归](validation/cache1024.log) · [跨越 1K](validation/cache1025.log) · [16K 末位置](validation/cache16384.log)

整机 RTL 仿真通过真实 AXI-Lite 寄存器发起命令，检查解码器在启动边沿锁存的位置 1023、1024、8192 和 16383。另向内部地址线施加数据，验证 7 个外部 AXI 地址输出在两个物理窗口内的换算，覆盖偏移 256 MiB 两侧及 512 MiB 窗口末端。[整机信号验证](validation/paths.log) · [验证用例](../../../tests/qwen35_native16k_paths.sv)

固件在主机模拟的 MMIO 上接受 16,384 个输入 ID 和全部 16,384 个输出记录，拒绝第 16,385 个位置、截断输入和错误状态地址。16K 输入用 3 字节存一个 ID，含头共 49,164 字节，装得进原 64 KiB 邮箱。目标 Cortex-A53 的独立编译确认输入、输出、logit 和时间记录共 320 KiB，进入基线链接脚本放在 DDR 的段。旧 1K 二进制地址计划重建后与 11 月 24 日实板使用的文件 SHA-256 相同。[固件边界](validation/runner.log) · [A53 目标文件符号](validation/a53_object.json) · [整组验证入口](../../../tests/test_qwen35_context16k.py)

## 构建和装载

monkey 重启后于 14:02 收到 16K 构建。A53 固件已用实验室 BSP 链接，校验了五组 DDR 符号与 OCM 入口。板卡 DNA 与 11 月 24 日的替换板相符，重启时的 PL 时钟和 DDR 配置来自开机镜像。重新初始化后，600 MHz x64 的 DDR 在 8 个窗口通过四组图样，同时两个 512 MiB 窗口各自通过跨 256 MiB 边界的地址区分测试。15:03 前已写入 MIT 的两个权重分片。114 个连续数据块共 472,166,400 字节，每块的独立 JTAG 回读均与主机文件的 SHA-256 相同。[远端提交](build_queue.json) · [正式 A53 链接](physical/runner/build.stdout) · [开机寄存器](physical/initial_status.log) · [DDR 初始化](physical/qualification/cold_resumed.log) · [全部权重回读核验](physical/qualification/weight_verification.json)

200 MHz 布线后，740,918 个端点的建立和保持时序全部通过，两项最差余量均为 +0.010 ns。438,546 条需要布线的网络全部完成，路由错误为 0。Vivado 已写出布线检查点，首版构建脚本把后续可选步骤的状态误当成布线失败。修订后的脚本检查实际布线步骤及完整连线数，从同一 DCP 继续签核并生成实板所用的位流。可重建包中只有该 Tcl 脚本和相应哈希变动。[布线后时序](physical/platform/native16k_routed_timing.rpt) · [布线统计](physical/platform/native16k_route.rpt) · [检查点与最终哈希](physical/qualification/signoff_resume.json) · [修订后的构建包](build-inputs-final.tar.gz) · [原始提交包](build-inputs.tar.gz)

16:46 将 16K 镜像和配套 A53 固件装入替换板。四段 MIT 编辑权重在重配 PL 后的回读仍全部匹配。本轮远程目录为 `~/qwen35_z19_nov20/nov25_qwen35_ctx16k_de1eb8cfa011`。板上推理服务通过 monkey 的 `127.0.0.1:19019` 访问。本地已保存位流、固件、地址计划、软件对照和实板逐 token 原始输出。[硬件初次回读](physical/qualification/initial_resident.json) · [权重保留检查](physical/qualification/reload.log) · [实板验证入口](board_acceptance.py) · [位流](physical/platform/qwen35_native64_16k.bit) · [配套 A53 固件](physical/runner/network_loader.elf) · [16K 地址计划](plan.bin)
