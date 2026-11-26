# Z19 换板对照，2026 年 11 月 24 日

换板后，使用相同的 ALINX 出厂 PL、600 MHz 原生 x64 DDR 配置、PS 硬件 DMA 程序和原始 Qwen3.5-0.8B INT4 权重。两次独立的 DMA 测试均通过。随后计算 RTL 的首层和五个整模推理用例全部通过，板上加权解码为 **7.20 token/s**。旧板 U5 的 A3 错读在新板消失，故障定位到旧板 DDR 通路。要区分旧板上的器件本体、板级信号和 PHY 时序裕量，需要电气测量。[新板身份](identity.log) · [旧板实测](../nov24_ddr/RESULTS.md) · [新板整模结果](full/physical_result.json)

## 原始权重，PS 硬件 DMA

第一次训练中，单通道 16 页共读取 8 MiB，四通道用相同 16 页共读取 32 MiB，均与原始权重一致。另用 16 页地址标签做四通道对照，32 MiB 一致。旧板每次都会读错的 `0x4a77c840` 位于本次 `b_31` 页内，四通道均完成 32 轮。两处各 1 MiB 的 DDR 源窗口在 DMA 前后由 JTAG 完整回读，结果与主机文件一致。OCM 的单比特注入对照检出了预期差异。[逐调用核对](matched/column_results.json) · [寄存器、OCM 对照与原始日志](matched/board.log)

第二次 PS 复位后，四通道遍历这两个窗口的全部 128 个 16 KiB 页，每页 32 轮。256 MiB 数据零错，其中 2 MiB 为独立权重内容。每页留存最后一轮的四份 OCM 副本，共 8 MiB，已由第二台主机逐字节复算。原板在相同的四次全页实验中，首次原始权重阶段分别有 7、7、7、8 页失败。新板两次测试后均恢复了暂存窗口并校验。[新板全页复算](allpages/encoding_results.json) · [旧板相同实验](../nov24_ddr/encoding/comparison.json)

在物理地址 `0x4a77c840`，原始 `core1.int4.bin` 的 8 字节按地址顺序为 `01 00 10 01 d2 11 ff 3f`。旧板冻结的四份 DMA 副本中有三份把中间两字节读成 `b1 3b`，这两个字节来自相距 128 字节的另一个地址。新板两次独立初始化所得的八份副本全部保留了正确的 `10 01`。[逐副本的 8 字节对照](hot_address.json)

JTAG 读到的型号是 `xczu19`，PS IDCODE 为 `0x14758093`。本次已保存新器件的 96 位 DNA。旧板这批对照日志仅记录了线缆序列号，不能用线缆序列号辨认芯片。本次采用操作者报告的换板信息和新读取的器件身份。[新器件寄存器读数](identity.log) · [AMD 芯片 DNA 寄存器](https://docs.amd.com/r/en-US/ug1087-zynq-ultrascale-registers/DNA_0-EFUSE-Register?contentId=WKMiQdsUC7sR4naWoUjYNw)

## 原始 INT4 权重在首层的计算结果

第三次独立初始化后，板上读到 DDRC MSTR 为 `0x81040410`，数据总线宽度为 64 位，计算镜像 ID 为 `0x51333533`。首层的 18 个连续内存区域合计 14,942,208 字节，装载和留存两轮回读均为零重试、零错、零忽略字节。A53 另行验证了两个归一化参数页。[内存布局](first_layer/manifest.json) · [两轮回读](first_layer/load.log) · [归一化参数](first_layer/norm.log)

计算 RTL 经七次启动生成首层输出。实板的 1024 个 FP32 数值与采用 Vivado 浮点 IP 的参考输出逐位相等。两个 4096 字节的文件在 Mac 上再次直接比较一致，SHA-256 为 `8f81fd5c22fd9d4f8c6a33b2471d305c7dd516aaed4ca030212cd5660e312516`。对单独的软件浮点近似参考，最大绝对误差为 `5.06e-6`。[实板结果](first_layer/board_hidden.bin) · [Vivado 参考](../nov22_repair/first_layer_board/vendor_reference/hidden.bin) · [计算日志](first_layer/layer.log) · [两种参考的比较](first_layer/numeric_comparison.json)

## 软件模型复核

在 monkey 的 CPU 上用同一模型快照和 GPTQ 权重重新运行 W4A16 参考程序。程序核对了快照及各矩阵文件的哈希。187 个量化矩阵的误差记录和四条提示词的全部输出 token 与原参考一致。普通算术、前置 8 个 `blue`、前置 32 个 `blue` 均回答 `4`，中文用例的 32 个输出 token 也一致。[本次 CPU 结果](software/result.json) · [原软件参考](full/software_reference.json)

## 整模型的原生 x64 回读

第四次独立 PS 复位并训练 DDR 后，将两份各 236,083,200 字节的原始权重和初始状态按实板地址装载，共 518,533,120 字节。首轮逐块写入并读回，第二轮只读。两轮的 498 块均与预期 SHA-256 完全相同，零重试、零忽略字节。两处原板故障窗口分别位于第 151 块和第 417 块。A53 随后再次独立核验两个归一化参数页。[地址清单](full/transfers.tcl) · [模型清单](full/image_manifest.json) · [两轮完整日志](full/load.log) · [逐轮汇总](full/preload.json) · [A53 检查](full/norm.log)

## 整模推理与实测速度

使用计算镜像 `0x51333533` 和原始 GPTQ W4A16 权重，板上按正常推理流程完成单 token 前缀、普通算术、`blue8`、`blue32` 和中文生成。五个用例共输出 45 个 token，逐个与参考 ID 相等。其中中文生成 32 个 token。`blue32` 的 59 个输入 token 首次运行耗时 6.742 秒出首 token，返回 `[19, 248046, 198, 248044]`，可见文本为 `4`。在同一份驻留权重上共做了四次 `blue32`，每次都正确结束。[五个用例](full/board_cases/decode_summary.json) · [CPU 参考](software/result.json) · [两次复测](full/repeats.log) · [最后一次复测](full/short_decode/blue32_final.json)

取每个用例首 token 之后的板载时间戳，40 个间隔共 5.556354 秒，即 **7.19897 token/s**，平均 138.9 ms/token。计时包含板上调度和 PS/PL 传输，排除一次性装载和各用例的预填充。旧板 x16 跑同一镜像、同一组提示词为 2.84754 token/s，新板 x64 实测为其 2.53 倍。这项比较同时更换了板和 DDR 位宽。[新板逐 token 复核](full/host_verification.json) · [旧板 x16 测速](../nov22_repair/native16_recheck/board_cases/decode_summary.json)

## 短输入的 RTL 访存量

用原始两份权重和已验证的 Verilator 平台运行同一输入 `[248045]`，分别生成 1 个和 4 个 token，后一组返回 `[846, 198, 3710, 369]`。将两个请求的 AXI 握手计数相减，消去相同的首 token，再除以 3，得到平均每个后续 token 读取 492,664,832 字节、写入 20,668,416 字节。这是计算 RTL 的传输量，板上解码速度另用板载时间戳测量。[逐请求的计数](rtl_replay/traffic.json) · [单 token 仿真](rtl_replay/prefix1.log) · [四 token 仿真](rtl_replay/prefix4.log)

将相同的四 token 请求发给实板，输出与 RTL 仿真相同，板上解码为 7.2933 token/s。结合仿真读写量，折合 PL 有效载荷约 3.74 GB/s。按 600 MHz、双倍数据率和 64 位数据总线计算，DDR 引脚理论峰值为 9.6 GB/s。这条输入平均每个后续 token 的 PL 读写合计 513.33 MB，若全部由 DDR 服务，完美利用带宽对应 18.70 token/s，30 token/s 则需要 15.40 GB/s。板上训练频率、输入长度和访存方案决定这一估算的适用范围。[短输入实板时间戳](full/short_decode/prefix4.json) · [计数与换算](full/host_verification.json)

结束时，模型与权重已驻留在新板上。monkey 的 `127.0.0.1:19019` 服务返回镜像 `0x51333533`、推理固件 `0x51335201` 和四个正确的上次生成 ID，计算引擎空闲。[服务状态](full/short_decode/resident_service.json) · [镜像加载日志](full/reload.log)
