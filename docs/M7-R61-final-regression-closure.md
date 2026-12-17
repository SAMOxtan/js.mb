# R61：最后两条回归收口 + 下轮契约登记

## 一、本轮解决的两条 R60 遗留回归

1. **`Duration.prototype.round` 字符串简写**（`smallestunit-string-shorthand-string.js`）：
   R60 把 ToTemporalRoundingOptions 的 auto largestUnit 语义修回后，
   `{smallestUnit:"hour"}` 正确采用「源最大非零字段」= day，得到
   `P4DT5H`；但字符串简写分支仍把 `lr` 设为 `sr`（hour），得到
   `PT101H`。改为复用 `auto_lr`（clamp 到 sr），使
   `round(u)` 与 `round({smallestUnit:u})` 完全等价。
2. **`Duration.prototype.with` 符号被钳制**（`with/sign-replace.js`）：
   R60 的 ZDT with 状态机给 `tm_with` 的所有 18 个键加了 ISO 字段
   overflow 钳制，把 Duration 十字段的负值也 clamp 到 0，
   `with({years:-1,days:0,minutes:-1})` 得到零 duration。
   修法：`i >= 9`（十个 Duration 字段）跳过 ISO 钳制，原样写入符号。

定向批 `R61_two.log`：**692 / 692 全绿**。

## 二、本地验收（CI 前）

- I-002 定向批 `R60_i002_run1.log` 重跑：**1086 / 3520**
  （2434 红），相对 R58 基线累计 **+398 转绿 / 0 相对正式 CI
  `49986013926` 的新红**。
- 9,152 条全域对拍：**0 真实新增回归 / 0 绿灯变红**，
  抽样转绿 713 / 4000。
- `moon fmt --check` / `moon check` 0 warning / `moon test` 2843/2843 /
  三门禁全绿。
- 仅改 6 个 `src/core/*.mbt`；分母、排除项、超时、test262 文件与
  harness 均未改。

提交 `f5711ca`，正式 CI `50031384103` 复核中（结果见 STATE.md）。

## 三、等待期问题分析产出

- 深度研究报告 `/data/workspace/r15_ids/r44/R61_next_contracts.md`
  （199 条精读、精确根因分层、4 个整层杠杆、十进制四批方案）。
- 契约登记 `docs/M7-R61-next-contracts.md`：剩余 2434 红按抽象操作
  归类，唯一安全顺序「语义轴 → 接口层 → offset 状态机 → 十进制表示」，
  等待期量化基线（目标族规模、失败文本分布），以及族归因修正：
  `PlainTime/since|until/argument-string-*` 实为
  ParseTemporalTimeString 文法未复用，不是跨午夜轴问题。
- 下轮首个补丁 `r62_patch1.py`（`tm_to_temporal` 的 PlainTime
  字符串分支改调 `tm_temporal_time_fields` 单一出口）已在演练副本
  编译通过（0 error / 0 warning），待 CI 复核后一起应用。

## 四、如实说明

I-002 仍未全部修复，剩余约 2434 条；目标未降低，不缩集、
不 xfail、不改 harness。无 tzdb 的命名区 DST 与
`getTimeZoneTransition` 的 8 条必须留红。
