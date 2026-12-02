# Z19 上的紧凑 INT4 权重

模型是 MIT 编辑版 Qwen3.5-0.8B，权重版本为 `d1671a178705bcab7644806d23c535517f35723b`。镜像 `0x51333566` 沿用 `0x51333565` 的双核、K/V 预取和线性注意力状态预取，支持 16,384 个输入位置。新增的紧凑权重格式使用运行计划 `0x35350405`。旧镜像和新镜像分别检查自己的运行计划。[权重来源](../../20261105/qwen35_int4/nov24_astra/weights/shards_manifest.json) · [上一版实板报告](../qwen35_performance/RESULTS.md)

## 权重布局与校验

每组仍包含 128 个有符号 INT4 权重和一个 FP32 缩放系数。现在每行从一个 16 字节的包头开始，依次存放最多四个小端 FP32 缩放系数，再连续存放各组的 64 字节权重。行末不足四组时，包头剩余的缩放系数位置补零。每个矩阵仍把偶数行和奇数行分开存储，两个分区分别按 256 字节对齐。A53 读取输入 embedding 和 FPGA 计算词表分数时共用这份矩阵。

- 1,024 列每行有 8 组，从 640 字节降到 544 字节。
- 1,792 列每行有 14 组，从 1,120 字节降到 960 字节，其中最后一个包头保留 8 个对齐字节。
- 两个完整分片各从 236,083,200 字节降到 201,043,968 字节。转换器从实际生成的文件反向还原，核对全部 386 个矩阵、FP32 张量和分区填充。两个还原文件的 SHA-256 分别等于原文件。[校验结果](repack.json) · [紧凑分片清单](manifest.json.gz)

## 实板解码

同一块 Z19 在同一轮实验中依次运行两种镜像，PL 为 200 MHz，PS DDR 配置为 x64。三次相同的短提示各生成 4 个 token，合计计入首个 token 之后的 9 个间隔。旧版为 7.839 token/s，新版为 8.794 token/s，提升 12.19%。首个 token 的时间由约 6.06 秒降到 5.47 秒。每次生成的 token 和对应的 FP32 选中分数均与已归档的运行一致。[同轮基线](physical/baseline) · [紧凑版权重实板记录](physical/compact)

三道推理题分别输出 1,341、1,395、1,544 个 token，最终答案为 1048、60、162。合并 4,277 个解码间隔，旧版耗时 619.87 秒，新版耗时 562.19 秒，速度由 6.900 提升至 7.608 token/s（+10.26%）。全部 4,280 个 token 与独立 W4 软件参考一致，在每一步选中 token 的 FP32 分数上，与旧 FPGA 的差异数为零。1,025-token 输入的首个输出由 117.20 秒降到 107.16 秒，随后解码由 6.606 提高到 7.239 token/s。[三题和长提示的原始结果](physical/compact) · [独立软件参考](../../20261125/qwen35_16k/physical/qualification/cpu)

完整输入 16,384 个 token 后，新版在 4,955.05 秒给出 token 256，与独立 W4 软件一致。选中 token 的 FP32 分数为 25.563133239746094，与旧 FPGA 逐位一致。旧版同一输入耗时 5,108.12 秒，这次缩短 153.07 秒（3.00%）。直接向固件发送 16,385 个输入时，返回拒绝状态 1。[16K 实板输出](physical/compact/prefill_16384.json) · [输入越界响应](physical/compact/overflow.json) · [全部对照与计时](comparison.json)

两个紧凑分片共 402,087,936 字节，通过 JTAG 逐块写入并从板上独立回读。第二片的传输中断后，重连了该板独占的 JTAG 服务，从已校验的块续传。两片回读所得 SHA-256 均与本地分片一致。重载 PL 后再次读取第 15 和第 19 层的四处编辑权重，内容一致。[DDR 回读](physical/compact/preload.log.gz) · [PL 重载与权重校验](physical/compact/reload.log.gz)

## RTL 测量

使用真实 MIT 权重，从输入 token 248045 连续执行两步，得到 846、198。两个选中 token 的 FP32 分数位分别为 1096968811 和 1101484328，与上一版一致。第二步的 PL 读流量从 492,640,256 字节降到 422,543,360 字节，写流量同为 20,668,416 字节。两者合计由 513.31 MB 降到 443.21 MB，每步减少 70,096,896 字节（13.66%）。这里的 MB 按一百万字节计算。[完整平台仿真](profile_astra.json) · [原版仿真](../qwen35_performance/profile_state_astra.json)

相同 AXI 响应延迟模型下，第二步由 17,840,851 周期降到 16,246,603 周期。双路 DMA 单独测试了每行 1、2、3、4、5、8、14、32 组，检查了非零权重、行顺序、背压、4 KiB 边界、短突发、缩放系数错误、AXI 错误和错误后下一条命令。[RTL 校验日志](rtl_checks.log)

在使用零值权重、保留同一 AXI 延迟的时序测试里，第 64、1,024 和 16,384 个位置也都减少 70,096,896 字节。在最后一个位置，单步总线流量由 915.91 MB 降至 845.82 MB，仿真周期减少 1.58%。K/V 缓存的读取量随上下文增长，这项改动只减少每步固定的权重流量。[逐位置对照](rtl_comparison.json)

## 复现

以下命令从仓库根目录执行。`BLOCK80_DIR` 指向原始 MIT 分片目录，`OUT` 指向本次实验新建的目录。权重转换需要 NumPy。布局转换和运行计划都从同一份原始清单生成。

```sh
python3 z19/tools/qwen35_compact_int4.py \
  z19/reports/20261105/qwen35_int4/nov24_astra/weights/shards_manifest.json \
  "$BLOCK80_DIR" "$OUT/weights"
python3 z19/tests/test_qwen35_compact_dma.py
python3 z19/tests/test_qwen35_context16k.py \
  --compact-manifest "$OUT/weights/manifest.json" "$OUT/check"
python3 z19/tests/qwen35_profile/measure.py "$OUT/check" "$OUT/profile.json" \
  --position 0 --delay 64 --weights "$OUT/weights"
```

实验使用的 7,300 字节紧凑运行计划和配套的位流、固件均已归档。构建产物解压后可按构建清单复核。权重分片可从相同的 block80 源文件按上述命令复现。[运行计划](plan.bin) · [200 MHz 位流](physical/compact/qwen35_native64_16k.bit.gz) · [匹配固件](physical/compact/network_loader.elf.gz) · [产物 SHA-256](physical/compact/build_complete.json)

单独准备 Vivado 2024.1 构建目录使用 `python3 z19/vivado/qwen35_native16k/prepare.py --compact-int4 "$OUT/build"`。独立的构建目录中包含 PL 设计、A53 固件和两者的 SHA-256 清单。[构建回执](build_receipt.json) · [时序检查](timing.md)
