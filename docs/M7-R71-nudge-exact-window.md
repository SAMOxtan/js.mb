# R71：等待期分析——精确 Nudge 窗口的演练结论

## 一、长命令期间做了什么

正式 CI `50093614462`（R69 提交 `f2072e5`）放后台期间完成：
- 只读深度研究 `docs/M7-R71-axis-landing.md`：把 R70 的「298 条纯函数
  工作集」拆成 P1 精确 Nudge 窗口 / P2 NudgeResult 记录通道 /
  P3 Difference 日历记录三个可独立回滚补丁，逐字定位
  `src/core/ch28_temporal_relative.mbt` 的 Double 商与固定折天断裂点，
  精读 100 条最大族红例（196 条 CI 模式）做三分类。
- 实现侧交叉核对：`tm_rel_nudge`（:178-238）、`tm_rel_round_or_total`
  （:300-356）、`tm_rel_total_units`（:265-289）、
  `tm_apply_rounding`（`ch28_temporal_duration.mbt:290`）、
  `tm_dec_*` 十进制原语全集。确认本地 `spec.html` 不含 Temporal 条文，
  九模式语义以 `tm_apply_rounding` 现有真值表为准。
- 构造 P1 最小补丁 `r44/r71_patch_nudge.py`：不动签名、不动调用点、
  不新增 observable Get，只把 `tm_dec_number(end-lo)` /
  `tm_dec_number(hi-lo)` 的 Double 投影换成
  `c = tm_dec_cmp(tm_dec_mul_small(gap, 2.0), window)` 的精确比较，
  九模式表与 `tm_apply_rounding` 的 `r>0` 侧逐项对齐，
  `halfEven` tie 改用下界计数 `n` 的奇偶（旧实现恒看 `q="0"`，
  tie 永远走下界，是规范 bug）。

## 二、演练数据推翻了「P1 单独可带来约 190 条」的预测

演练副本 `r60_dry/js.mb` 应用 P1 后：
- `moon fmt --check` / `moon check`：0 error、0 warning；
- I-002 全量定向批 3520 条：`R71_i002_dry.log` =
  **1386 / 3520**，与主仓库 R69 基线 `R62_i002_final.log`
  **1386 / 3520 完全一致**；
- 精确 ID 差集：**0 转绿 / 0 转红**。

证实 R71 报告自己的限定：「只改 P1 而仍让 P2 把结果折成固定天数，
收益会被旧通道吃掉」。也就是说 `tm_rel_round_or_total` 的
`eff_ns → /86400e9 → end_date` 通道在固定偏移/UTC/Plain 轴上本是精确的，
P1 的精度修复在这条通道下完全被下游吞掉；P1 是**正确性前置**而非收益层。

## 三、决策：不把零收益改动冒充收益提交

等待期另写了单点 Number 投影草稿 `r44/r71_patch_total.py`，核对后发现
现有 `tm_dec_to_double` 是逐位累加（多次舍入）、`ch19_parse_float` 与
`spec_ops.mbt` 才有「整数 mantissa / 一次 scale 除法」的一次舍入能力，
Temporal 层缺少「精确有理数 → 一次 IEEE-754 舍入」的原语。
草稿未达可照抄标准，不应用、不计收益。

因此本轮不提交 P1 单独版本占 CI 名额；P1 与 P2/P3 必须同批落地，
且先补一次舍入原语。R70/R71 契约完整保留在 `docs/`，未跳过、未搁置。

## 四、如实说明

I-002 未全部修复（CI `50075562652` 口径残余 2136 条）。
等待期结论全部来自静态精读 + 演练副本实测，未改测试/harness、
不 skip/xfail/缩集，分母 89403 不变。
