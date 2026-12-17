# R61：下轮 I-002 整层契约登记（等待期深度分析产出）

来源：`/data/workspace/r15_ids/r44/R61_next_contracts.md`（199 条精读 +
全量失败清单统计）。本文件只登记契约，不改变验收口径。

## 剩余红的分层（2440 条 CI 口径，族间有重叠）

| 抽象操作 / 族 | 当前实现函数 | 证据条数 |
| --- | --- | --- |
| DifferenceISODateTime | `tm_difference` / `tm_calendar_ymd` / `tm_add_ym` | 454 |
| ZDT since/until 本地日轴 | `tm_point_ns` / `tm_point_date` | 462（与上重叠） |
| RoundDuration 跨 largestUnit | `tm_duration_round_total` / `tm_decompose` | 310 |
| CalendarDateAdd | `tm_add_duration` / `tm_add_ym` | 372 |
| ZDT round(day) | `tm_round_time_point` ZDT 分支 | 58 |
| Duration 数值域 | `tm_duration_from_bag` / `tm_duration_parse` | 140 |
| toString / 注解 | `tm_to_string_settings` / `tm_duration_string` | 116 |
| options 定序 | `tm_read_diff_settings` / `tm_opt_read` | 228 |
| ZDT with / withPlainTime | `tm_with` / 共享出口 | 226 |
| offset 对账 | ZDT parse/from 分支 | 22 |
| NEEDS_TZDB（必须留红） | `getTimeZoneTransition` / 命名区分支 | 8 |

按类型：ZDT 510、Duration 456、PlainDateTime 358、PlainTime 324、
PlainDate 250、PlainYearMonth 240、Instant 218、PlainMonthDay 152、其他 22。

## 四个整层杠杆（按收益/风险）

1. **统一相对时间轴与主算法入口**（预计 650–850 条，风险中高）：
   轴枚举 `EPOCH_NS` / `LOCAL_DATETIME` / `CALENDAR_YMD`，
   `tm_difference`、Duration.round/total、CalendarDateAdd 经同一轴选择器；
   固定偏移 ZDT 可完整支持，命名区无 tzdb 留 NEEDS_TZDB，不回退 UTC。
   禁改：不得用固定 86400e9 处理 DST 日、不得把年月折算固定 ns、
   不得改变 public options 读取次序。
2. **声明式 options/toString 编译器**（220–330 条，风险低）：
   操作描述符（键名/读取器/文法/默认值/显式性/错误类型），
   读取阶段只做一次 observable Get；Difference 与 Duration.round
   分别使用 GetDifferenceSettings 与 ToTemporalRoundingOptions。
   禁改：fractionalSecondDigits 必须接受数值并 floor；
   offset 在 from/with 与 toString 是两套文法；explicit absent 与
   "auto" 不得合并。
3. **ZDT with / withPlainTime / offset 对账状态机**（120–190 条，风险中）。
4. **Duration 十进制入口与精确 Balance**（300–520 条，风险最高）：
   分 A（解析/构造不截断）→ B（内部记录贯通）→ C（持久表示迁移）
   → D（边界收口）四批；公开字段仍为 Number，内部记录才用十进制串。

## 唯一安全顺序

语义轴 → 接口层 → offset 状态机 → 十进制表示。每批 `moon check`
零 warning + I-002 定向批 + 9,152 条全域对拍；只有净转绿且
0 真实新增回归才合入。预计条数不作 KPI，族间重叠与双重依赖不可相加。

## R61 本轮状态

- 上一轮 30 条 CI 复发的根因收口完成、最后 2 条本地回归
  （`round` 字符串简写等价于 `{smallestUnit:u}` 的 auto largestUnit；
  `Duration.with` 的十字段不得套用 ISO 字段 overflow 钳制）已修复，
  定向批 692/692 全绿。
- 本地 I-002 定向批 **1086 / 3520**（相对 R58 基线累计 +398 转绿、
  0 相对正式 CI 49986013926 的新红）；全域对拍与三门禁复核中。
- 正式 CI 复核后按 `close_issue.py` 对账并更新 STATE.md。
