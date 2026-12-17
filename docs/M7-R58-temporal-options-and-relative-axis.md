# R58：I-002 整层推进（后台长任务 + 三路并行分析 + 会师后一起修复）

基线 CI `49986013926` = 73,649 / 89,403 = 82.38%，I-002 剩余 **2,832** 条失败。
本轮按「长命令放后台 → 等待期并行做问题分析 → 命令结束后一起修复」组织，
用户点名「I-002 全部一次性修复完成」。

## 一、时间线与方法

1. **后台长任务**：从最新 CI 清单提取 2,832 条 I-002，按 6 层目录统计规模，
   生成 4 份源码语料（Duration 520 / ZonedDateTime 536 / Plain* 1,532 /
   other 244），再跑 3,520 条定向基线
   （`Total tests: 3520, passed: 688, failed: 2832`）。
   产物 `/data/workspace/r15_ids/r44/R58_*`。
2. **等待期三路深度研究**（各精读 ≥120 条，产函数级可执行契约）：
   - A Duration 520 条 → `R58_report_A_duration.md`（相对化轴 274 条、
     S3/S2/S1 最小切片 128 条、S5 数值域 118 条）
   - B Plain*/Instant 1,532 条 → 结论：算术只占四分之一，
     overflow 贯通约 266 条、选项读取定序 170 条、差值九步约 110 条
   - C ZonedDateTime 536 + other 244 条 → `R58_report_C_zoned.md`
     （S1 共享读取/校验 250–310 条、S2 本地日与日历相对差值、
     S3 with/toString 注解、S4 NEEDS_TZDB 留红）
3. **会师后分批一起修复**，每批 `moon check` 0 warning 后跑 3,520 条定向批：
   - 批 1（132 转绿 / 0 新失败）：overflow 贯通（from / add / subtract / with）、
     CalendarResolveFields 的 monthCode 优先与冲突检查、日期与时间字段的
     constrain/reject、add 的 reject 分支。
   - 批 2（+26 / 0 新失败）：选项单通道 `tm_read_diff_settings`
     （一次按规范键序读取并保留值，消除 `tm_options_check` + `tm_diff_settings`
     的三条并存读取路径）、`tm_check_increment_value` 拆分。
   - 批 3（+58，其中 2 条中间回归已按 gate 收口）：since/until 的
     ToTemporalX(other) 先于 options 读取；接入 `ch28_temporal_relative.mbt`
     相对日期轴（ToRelativeTemporalObject / AddISODate / DifferenceISODate /
     NudgeToCalendarUnit / TotalDuration 精确有理数）；消除 round/total 的重复读。
   - 批 4：PrepareTemporalFields 单次字母序读取 + 字段缓存层，替换
     probe / required / conversion 三重读取。

## 二、落地的能力层

### 选项与转换

- `tm_read_diff_settings`：13.46 GetDifferenceSettings 的唯一实现，键序
  `largestUnit → relativeTo → roundingIncrement → roundingMode → smallestUnit`，
  一次遍历填满 `TMDiffOpts`；下游只读记录，不再 Get。
- `tm_check_increment_value`：校验已读取的增量值，杜绝二次 Get；
  maximum / solar 双表沿用 R57 已修规范表。
- `tm_read_fields`：28.x PrepareTemporalFields 单次字母序读取 + `TMFields`
  缓存；calendar / timeZone 先行，字段按 day, hour, microsecond,
  millisecond, minute, month, monthCode, nanosecond, offset, second, year 顺序。
- overflow 贯通到 `tm_plain_from_bag` 与 `tm_add_duration`，constrain/reject
  分别 clamp 与 RangeError；`tm_with` 合并后按同一规则校验。

### `ch28_temporal_relative.mbt`（新，相对日期轴）

- `tm_resolve_relative`：吃已读取的 relativeTo 值，解析 ISO 串 / 属性包 /
  ZonedDateTime，产 `TMRel`（无 tzdb 不伪造 DST）。
- `tm_add_iso_date` / `tm_rel_local_ns` / `tm_rel_date_diff` /
  `tm_rel_duration_ns` / `tm_rel_nudge` / `tm_rel_round_or_total`。
- 启用 gate：仅当 smallestUnit 或 total unit 是日历单位时以 civil 轴为准；
  时间单位仍走epoch 轴（auto largest=day 不触发 civil 轴）。

## 三、口径与禁改点

- 分母 89,403、排除项、420 s 超时、test262 文件与 harness 均未改。
- 禁改点沿用：`tm_apply_rounding` 九模式表、`tm_dec_*` 十进制原语、
  `tm_dur_keys()` 字段序、`tm_get_value`→`get_prop_accessor` 通道、
  `tm_scan_iso` 已绿拒绝规则、`_ns` 的 UTC epoch 语义、
  R57 单一派生出口 `tm_zdt_recompute_epoch_ns` / `tm_zdt_localize`。
- 不缩集、不 xfail、不改 harness；无 tzdb 的 DST 类用例如实留红。

## 四、如实说明

I-002 本轮仍未全部修复：剩余红主要集中在差值/加法主算法
（DifferenceISODateTime 的试商回退、CalendarDateAdd）、ZDT 本地日与
日历相对差值、toString 注解与 offset 对账、数值域十进制化，以及
NEEDS_TZDB 的命名区 DST 用例。这些是完整能力域而非逐用例补丁。
