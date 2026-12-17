# R66 等待期分析：契约修正与三条精确失败定位

正式 CI `50065551628` 复核期间做的只读分析，目的不是再写战略，而是
**避免照抄错误骨架**。基线 `50046728421`：74,269/89,403（83.07%），
I-002 残余 2216 条；`r44/R66_batch_contract.md` 给出 P1/P2/P3 三点，
预测并集 346 条（15.6%）。本文件记录对该契约的三处实质性修正。

## 一、P2 骨架方向错误（rank 语义反了）

`tm_unit_rank`（`ch28_temporal_duration.mbt:132`）是
**0=year（最粗）→ 9=nanosecond（最细）**，`tm_unit_at` 注释明确
"coarse → fine"。规范要求 largestUnit 不比 smallestUnit 更细，
即 `rank(largest) <= rank(smallest)`。

当前实现：
```moonbit
(if auto_lr > r { r } else { auto_lr }, r, "halfExpand")
(if auto_lr > sr0 { sr0 } else { auto_lr }, sr0, mode0)
```
是在 auto 比 smallest 更细时把 largest 压到 smallest，属于**正确的
上界 clamp**。契约第二章给的替换
`(if a > r { a } else { r }, r, ...)` 恰好取反，会让 largest 比
smallest 更细，制造非法区间。该骨架不可照抄。

完整 harness 调试（`r44/r66_dbg.py` + `r60_dbg/js.mb`）三条精确失败：
- `round/relativeto-largestunit-smallestunit-combinations.js`
  → `Combination of largestUnit years and smallestUnit weeks, relative to
  [object Temporal.PlainDate]: weeks result: Expected SameValue(«0», «1»)`
  根因是**相对历法轴 / Nudge**（轴契约批 A、R64_round_minimal B3），
  不是 auto largest 下压。
- `round/largestunit-correct-rebalancing.js`
  → `RangeError: Temporal: value out of range`，与 CI 失败文本
  `THROW:RangeError:runtime` 一致，根因在范围/数值域层，同样不是 auto。
- `toString/smallestunit-valid-units.js`
  → `Expected SameValue(«"P1Y2M3W4DT5H6M7.987654321S"»,
  «"P1Y2M3W4DT5H6M7S"»)`，确认 **P3 成立**：toString 完全忽略
  smallestUnit。

结论：P2 的"auto largest 不该下压到 smallest"前提不成立；其 144 条
覆盖里真正可安全落地的只有 `total` 单点 Number 投影
（`tm_ns_quotient_to_number`），其余归入轴契约与范围层。

## 二、P1 骨架会破坏两条已明确的合法用例

契约 P1 说"日历单位 increment 仅允许 1"。精读源码后不成立：

- `round/roundingincrement-days-large.js`：
  `{smallestUnit:'days', roundingIncrement:1e7}` 与
  `1e8-1` 均**合法**（无 largestUnit 时），期望舍入结果。
- `round/balances-up-to-weeks.js`：
  `{smallestUnit:'weeks', roundingIncrement:99}` 无 largestUnit 时
  RangeError，但加 `largestUnit:'weeks'` 后**合法**（99/6/57 均可）。
- `round/round-and-balance-calendar-units-with-increment-disallowed.js`：
  `largestUnit:'years'` + `smallestUnit:'months'` + inc 8 → RangeError；
  不写 largestUnit 时 inc 8 合法。

正确条件是：smallest 为日历单位且 inc != 1 时，只有**解析后的
largest 不比 smallest 更粗**才放行；auto largest 需要用源记录最大
非零字段参与判定。这需要把 largest 上下文传入校验，而
`tm_check_increment_value(rt, d, smallest)` 只有两个参数、三处调用点。
当前实现对 day/week/year/month 走 `_ => 1e9` 且 `time_unit=false`，
完全跳过整除校验；但 `roundingincrement-days-large.js` 的 RangeError
来自后续舍入/范围层，不是校验过松。因此 P1 不能按契约骨架落地，
须与 `tm_read_diff_settings` 的 largest 解析一起改（禁改 Get 顺序）。

## 三、P3 成立且路径已收窄

`tm_to_string_settings`（`ch28_temporal_round.mbt:954`）与
`tm_to_string_order`（:924）**已经完整实现** Duration 的
ToTemporalDurationToStringPrecision，按
`["fractionalSecondDigits","roundingMode","smallestUnit"]` 顺序单次读取，
返回 `(digits, unit_ns, mode, ...)`；`tm_round_ns_for_string`（:1155）
可对精确十进制 ns 做九模式舍入。

缺口只在出口：`tm_dispatch` 的 toString 分支对**所有** cname 调
`tm_to_string_with_options`，而后者走 `tm_point_ns` 点轴，Duration
从不进入 `tm_duration_string`（`ch28_temporal_dispatch.mbt:142`）。
且 `tm_duration_string` 自身 `ams*1000000 + aus*1000 + ans` 在
Int32 域溢出。

最小修复：在 `tm_to_string_with_options` 开头对 `cname == "Duration"`
分流——只对时间部分（hours..nanoseconds）构造精确 ns，按
`unit_ns/mode` 舍入后平衡回时间字段，日历字段原样保留，再格式化。
不重排任何 Get、不依赖隐藏槽、不依赖 tzdb。

## 四、下一轮一起修复的落地顺序

1. P3 出口分流（独立、回归面最小）。
2. P2 的 total 单点 Number 投影（独立、B1 契约已验证）。
3. P1 与 largest 解析联动（需先锁定 observable Get 白名单，最后做）。

每批仍按 `emit_ids → moon fmt → moon check → moon test(2843) →
定向批 → 全域 89403 对拍 → close_issue 差集` 验收；
净转绿口径 `baseline_fail ∩ current_pass ∩ target_prefixes`，
regress 必须为 0。8 条 NEEDS_TZDB / `getTimeZoneTransition`
与命名区 DST 仍如实留红。
