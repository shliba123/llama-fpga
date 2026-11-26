# MIT Astra 编辑版 Qwen3.5-0.8B 在 Z19 上的实测

## 短指令的效果与速度

在同一块 Z19 上，原版和 MIT 编辑版 INT4 的中文内容分都是 **5/14**，同时满足正确答案与指定格式的都是 **3/14**。14 道题中两版答对的是同样五道。用未量化的发布权重在 CPU 上以 FP32 运算，内容分从 **6/14 提高到 7/14**，严格分保持 **4/14**。[逐题评分与输出对照](comparison.json)

增加的一分来自盒子题。原始精度下，基座推理 463 个 token 后答 A，编辑版 351 个 token 后答出唯一正确的 B。转成 INT4 后，基座用 739 个 token 给出“A、B 或 C”，编辑版在三个选项之间反复枚举，生成 951 个 token 时用完上下文。编辑版在板上和同量化软件上的这 951 个 token 逐个相同。[基座原始精度](../nov24_replacement/quality/full_context/original.json) · [编辑版原始精度](cpu_edited_fp/boxes.json) · [编辑版实板](board_edited/boxes_full.json)

两版实板在 `blue32` 上均答 4。编辑版能把泵过热、换风扇和待复测三件事压缩到一句话，也能算出 37 × 24 = 888。库存题仍把退回的 5 个零件再次减去，错答 50。[blue32 对照](board_edited/blue32.json) · [交接摘要](board_edited/handover.json) · [乘法](board_edited/multiply.json) · [库存题](board_edited/stock.json)

同一组 16 个非思考请求、每题至多 64 个输出 token，基座测得 **7.0832 token/s**（338 个首 token 后间隔），编辑版 **7.0838 token/s**（339 个间隔）。另取每道题最长的实际输出，编辑版 **16/16** 条与 INT4 软件参考逐 token 匹配，共 **1,287 个 token**。[板上时间戳与软件对照](comparison.json)

## 开启思考后的数学题

幂运算、库存和矩形面积的正确答案分别为 1048、60 和 162。两版实板的三次输出都用尽各自可用的 985、970、982 个 token，均未生成结束思考标记或最终答复。每题板上推理约 168 秒。对编辑版，三题共 2,937 个输出 token 全部与 CPU 的 INT4 贪心参考一致。两版的未量化权重在相同贪心解码和长度限制下也都未完成这三道题。[三题原始输入](thinking.json) · [原版实板输出](board_base) · [编辑版实板输出](board_edited) · [逐题核验](comparison.json)

以作者模型卡的例题为例，编辑版在思考段内算出 `1024 + 24 = 1048`，还写出了 `\boxed{1048}`，随后反复验算。用户可见的最终答复仍为空。编辑版在这组短上下文贪心测试中没有带来数学完答率的提升。[幂运算完整输出](board_edited/think_power.json)

另外在 CPU 上用两版 INT4 权重各采样一次这道幂运算题。输入与上下文上限和板测相同，采用作者的 temperature 0.6、top-p 0.95、top-k 20、presence penalty 1.5，并固定请求的随机种子为 0。两版均生成 985 个 token，没有结束思考。这个单题、单种子的结果只覆盖上述采样条件。[基座采样](sampled_base.json) · [编辑版采样](sampled_edited.json) · [采样程序](sampler_check.py)

## 权重来源与实板版本

MIT CSAIL 的 *Sparks of Weight-Space Programming* 在实验 8 中编辑了 Qwen3.5-0.8B 第 15 和第 19 层的 MLP 下投影。作者在 2026 年 11 月 2 日发布研究，随后公开了逐位差分及模型。此处使用作者账号发布的 `RikiyaT/Qwen3.5-0.8B-weight-space-programming`，固定 revision 为 `d1671a178705bcab7644806d23c535517f35723b`。[作者实验](https://rikiyat.github.io/blog/weight-space-programming/) · [公开模型](https://huggingface.co/RikiyaT/Qwen3.5-0.8B-weight-space-programming/tree/d1671a178705bcab7644806d23c535517f35723b)

从先前实测的基座 revision `2fc06364715b967f1860aea9cf38778875588b17`、作者最终运行的稀疏差分和发布文件头重建了完整 safetensors。文件为 1,746,943,032 字节，SHA-256 `fd1e42acdd118ac1b300d37500fd2885e75f5a09de3a33010d802bf7f737b553`，与 Hugging Face LFS 完全一致。488 个张量中有 486 个逐字节相同，余下两个合计有 130,188 个 BF16 数值的二进制表示改变。配置、分词器和聊天模板也与基座相同。[作者差分](https://github.com/RikiyaT/lm_understand-logs/tree/4d09ba6d6a7e891dd8063974dfe81b3d78e3494f/exp8_math/runs/p50c/edit) · [发布文件核验](source/checkpoint.json) · [来源指纹](source/provenance.json)

实板沿用 GPTQ W4A16、group 128、原计算镜像 `0x51333533` 和 600 MHz x64 DDR。固定旧版校准输入与 Hessian，用原权重复算这两个矩阵，所有 INT4 编码和分组比例系数均与原实板部署逐位匹配。随后只对编辑过的两个矩阵作同样的量化，其他 185 个量化矩阵继续使用相同文件。两个计算核各有两段替换区域，合计 4,587,520 字节。四段在写入前分别匹配旧版哈希，写后回读和第二轮留存回读分别匹配新版哈希。[导出程序](prepare.py) · [四段原版与新版哈希](weights/manifest.json) · [板上回读记录](deployment.json)

## 比较条件

非思考任务沿用先前冻结的 14 道有标答中文题、1 条中文交接摘要和 1 条 `blue32` 对照。板上使用相同输入 token、贪心解码和 1024 个位置的上下文。首轮每题最多生成 64 个 token，达到上限的题用足上下文再测。测速用板载时间戳，取每题首 token 后的间隔。两版使用同一评分方法。内容分接受正确的末行结论，包括以粗体标出的唯一答案。严格分同时检查整段输出格式。三道另设的思考题分别考察幂运算、库存和矩形面积，两版都开启思考并用相同的贪心解码，数学答案取思考结束后明确给出的数值。[冻结题目](../nov24_replacement/quality/cases.json) · [思考题](thinking.json) · [板上运行方法](experiment.py) · [比较程序](compare.py)

作者的论文博客在开启思考、每题多次采样、最多 32,768 个输出 token 的条件下，报告 MATH-500 从 7.9% 提升到 48.1%。此板的比较衡量当前 1024 个位置和原生贪心推理下的效果。[作者的评测参数与结果](https://rikiyat.github.io/blog/weight-space-programming/)

## 运行文件

全部板测结束后再次运行 `blue32`，返回 `[19, 248046, 198, 248044]`，解码为 4。随后通过推理服务独立读回同样的四个 token，确认计算引擎空闲，编辑版服务驻留于 monkey 的 `127.0.0.1:19019`。[末次推理](board_edited/handoff_blue32.json) · [服务与状态寄存器回读](resident.json)

monkey 的 `/home/monkey/qwen35_z19_nov20/nov24_astra_001` 保存了作者完整权重 `snapshot/model/`、187 个矩阵的量化权重 `bundle/quantized/`、两个计算核各 236,083,200 字节的完整上板权重 `bundle/weights/`，以及新旧四段可切换的数据 `bundle/patch/`。本地报告同时附有各段数据与哈希。[四段部署文件](weights/manifest.json) · [GPTQ 矩阵清单](weights/gptq_manifest.json) · [双核权重布局](weights/shards_manifest.json) · [权重切换程序](deploy.py)
