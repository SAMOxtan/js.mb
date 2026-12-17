# R60 等待期问题分析备忘（CI `50012949653` 排队期间）

提交 `73b7005` = R58+R59 合并落地（相对日期轴、转换接口、单次读取选项层、
字段缓存层、Duration 定序薄层）。本地验收：3,520 条 I-002 定向批
**990 passed / 2530 failed**（相对 R58 基线 +302 转绿 / 0 新红），
9,152 条全域对拍 **0 真实新增回归 / 0 绿灯变红**，`moon test` 2843/2843、
三门禁全绿。

## 剩余 2,530 条的根因分层

| 层 | 唯一用例 | 主要落点 |
| --- | --- | --- |
| 计算轴混用（差值/加法、ZDT since/until、round） | ~526 since/until + 206 Duration round/total | `tm_difference` 的 lr<=1 固定 86400e9 日长、`tm_add_duration` 的日历平衡 |
| 注解与选项输出（toString 族） | ~188 | `tm_to_string_settings` 的 fractionalSecondDigits 数值解析、calendarName/offset/timeZoneName 注解 |
| 属性包与读取定序薄层 | ~201（propertyBagObserver 相关） | 剩余 order-of-operations / options-read-before 族 |
| 功能接口状态机 | ZDT with 29 + withPlainTime 13 + toZonedDateTime 45 | `tm_with` 只复制数值字段；`disambiguation`/`offset`/`overflow` 三选项状态机未建 |
| 数值域十进制化 | ~322 RangeError 中的大部分 | 十字段仍走 Int32/Int32 截断（`P104249991374D` 等上界用例） |
| NEEDS_TZDB | 8 | 命名区 DST、`getTimeZoneTransition`，无 tzdb 不得伪造绿 |

按失败文本：`THROW:Test262Error` 861 唯一、`THROW:RangeError` 322 唯一、
`THROW:TypeError` 82 唯一。RangeError 集中在数值域与选项校验，
Test262Error 集中在算法结果不对。

## 已备好的下一批修复契约（不缩集、不改 harness）

1. **toString 选项层**（`r60_patch1.py`）：fractionalSecondDigits 从
   ToString 枚举改为「ToString → 数值 → floor」（2.5→2、-0.6→RangeError）；
   calendarName always/critical 的 ZDT 注解改为独立 bracket；
   `offset: "never"` / `timeZoneName: "never"` 的显示开关。
2. **ZDT with 状态机**：ToTemporalZonedDateTime 的字母序字段读取 +
   disambiguation/offset/overflow 三选项，复用 `tm_read_fields`。
3. **差值/加法主算法**：DifferenceISODateTime 的试商回退与跨日进位、
   CalendarDateAdd 的 reject/constrain、ZDT 本地日轴。
4. **数值域**：十字段从 Int32 提升到精确十进制串（跨 4 文件，
   回归面最大，放最后）。

执行序：1 → 2 → 3 → 4；每片 `moon check` 0 warning + 定向批 +
全域对拍 0 回归后才合入。NEEDS_TZDB 的 8 条如实留红登记。

## 下一轮契约细化（等待期精读 C 报告 §3–§5 / A 报告 §3）

- **ZDT 差值三轴**：`largest <= hour` 走 epoch 轴；`day/week` 走本地日轴
  （`localA = epochA + offsetA`，本地日序号差 + 剩余本地纳秒，候选本地时间
  重新映射为 epoch）；`month/year` 走迭代锚点（AddMonthsToISODate 试商回退、
  constrain 短月）。无 tzdb 时命名区返回 NEEDS_TZDB，UTC/固定偏移可完整转绿。
- **ZDT round(day)**：按本地日边界（非 UTC 午夜）舍入；increment 对 day 只允许 1；
  舍入后边界构造时才做范围检查；`hoursInDay` 仅固定偏移可返回 24。
- **ZDT with 状态机**：RejectObjectWithCalendarOrTimeZone 先读
  `calendar`/`timeZone`，再按字母序
  `day, hour, microsecond, millisecond, minute, month, monthCode, nanosecond,
  offset, second, year`，options 在字段后读
  `disambiguation, offset, overflow`；offset/disambiguation 状态表只在精确时区执行。
  见 `R58_report_C_zoned.md` §5。
- **数值域**：十字段从 Int32 提升为精确十进制串后再做
  IsValidDuration（±(2^53−1) ns 时间域、日历字段 ≤ ±1e9），
  涉及 `tm_duration_from_bag` / `tm_duration_parse` / `tm_dur_keys` 消费侧，
  回归面最大，放最后。

已备好的三个补丁脚本均通过 dry-run 校验（8+6 对替换全部命中、锚点齐全），
待 CI `50012949653` 结束后一起应用、验证、提交、复核。

## 备好补丁的验收对照（CI 结束后一起应用）

按 `R59_i002_run1.log` 剩余红统计，三片的目标族上限：
`r60_patch1.py` → toString 选项/注解 **168 CI 条 / 84 唯一**；
`r60_patch2.py` → ZDT with **58 / 29**；
`r60_patch3.py` → withPlainTime **54 / 27**；
三族合计 **280 CI 条 / 140 唯一**（含不能完全修的深层状态机用例）。
验收标准：定向批转绿数 ≥ 目标族合理比例、0 新增失败；
9,152 条全域对拍 0 真实新增回归、0 绿灯变红。
