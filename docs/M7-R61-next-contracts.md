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

## 等待期量化基线（R60_i002_run1.log，2434 条红）

失败文本：`THROW:Test262Error` 1658、`THROW:RangeError` 606、
`THROW:TypeError` 170。

下轮杠杆目标族精确规模（CI 条）：
杠杆 1 的 ZDT 五方法 252、PlainDateTime 四方法 162、
PlainTime since/until 120；杠杆 4 的 Duration 数值域 180；
杠杆 2 的 options 定序/枚举 548（族间与杠杆 1 重叠，不可相加）。

验收门禁：任一批次须 I-002 定向批净转绿、0 相对正式 CI 的新红，
9,152 条全域对拍 0 真实新增回归 / 0 绿灯变红。

## 等待期精读的族归因修正

- `PlainTime/prototype/since|until/argument-string-{calendar-annotation,
  critical-unknown, multiple-calendar, multiple-time-zone, ...}.js`
  不是「跨午夜轴」问题，而是 **ToTemporalTime(string) 的 ISO
  注解文法未在 since/until 的参数转换上复用**：应走与
  `tm_temporal_time_fields` 相同的单一字符串解析出口（含 T 前缀
  歧义、annotation key 小写规则、闰秒、UTC offset）。归入杠杆 2
  的接口文法层，预计比轴改造更早转绿、风险更低。
- `ZonedDateTime/prototype/until/roundingmode-ceil.js` 是三轴选择 +
  舍入模式的组合用例：UTC 区可完整支持，正好作为杠杆 1 的验收锚点。
- `Duration/compare/argument-duration-max.js` 的
  `P104249991374DT7H36M31.999999999S` 证实 `tm_num_field` 的 Int32
  截断是数值域改造（杠杆 4 批次 A）的直接触发点。

## 落地顺序修正建议（等待期二次精读）

`ZonedDateTime/prototype/{since,until}` 剩余 63 唯一 / 126 CI 条中，
多数不是轴问题，而是**参数转换与 options 定序**：
`argument-propertybag-{invalid-offset-string, offset-not-agreeing-with-timezone,
timezone-string-datetime, timezone-wrong-type}.js`、
`largestunit-wrong-type.js`、`options-read-before-algorithmic-validation.js`、
`order-of-operations.js` 等。结合 `PlainTime/since|until/argument-string-*`
实为 ParseTemporalTimeString 文法未复用，建议把**接口文法/定序层
（杠杆 2）提到语义轴（杠杆 1）之前**：它风险低、可独立验收、
不会与轴改造互相旁路，且能先清掉数百条分散失败。轴改造随后以
`ZonedDateTime/prototype/until/roundingmode-ceil.js` 等固定偏移用例
作锚点，避免把「接口类红」误算进轴修复的 KPI。

## 下轮首补丁的演练预演（等待期实跑，未应用主仓库）

在演练副本对 `r62_patch1.py` 做 60 个
`PlainTime/{since,until}/argument-string-*` id 的定向批对比：
基线 712/748，补丁后 732/748 → **28 转绿 / 8 新红（净 +20）**。
新红 8 条的根因已定位，下轮补丁必须配套修掉：

1. `argument-string-calendar-annotation.js`（4 CI 条）：
   `[u-ca=hebrew]` / `[u-ca=unknown]` / `[!u-ca=unknown]` /
   第二个 `[u-ca=discord]` 在 ParseTemporalTimeString 中应**忽略**，
   但 `tm_iso_annotations` 用 `tm_calendar_id_ok` 拒绝非 ISO 值。
   需要「时间串文法」与「日期串文法」的 calendar 校验分档。
2. `argument-string-minus-sign.js`（4 CI 条）：
   `"−009999-11-18T15:23:30.12"`（U+2212 变体减号）在截取
   T 之后的时间部分时被丢掉，导致不抛 RangeError；
   `"1976-11-18T15:23:30.12−02:00"` 同理。截取前须对整串做
   U+2212 / 非法字符的拒绝。

结论：`r62_patch1.py` 不能单独应用，须与这两条配套修正一起落地，
验收按「净转绿 ≥ 28、0 新红」口径。

## 配套修正已在演练副本验收通过

`r62_patch2.py`（整串 ASCII 检查 + 时间串 u-ca 值归一化）与
`r62_patch1.py` 一起在演练副本实跑：60 个 PlainTime
argument-string id 的定向批从基线 712/748 提升到 **740/748**，
**28 转绿 / 0 新红**；`moon check` 0 error / 0 warning。
两脚本待正式 CI 复核结束后一起应用。

## 下轮第二个杠杆的目标族规模（等待期统计）

`R60_i002_run1.log` 中 options 定序/枚举/文法关键词族：
**394 唯一 / 788 CI 条**，按目录 TOP 为 Duration/round 18、
Duration/toString 17、PlainDateTime/{since,until} 各 16、
ZonedDateTime/{round,since,until} 各 16、PlainTime/{since,until} 各 15、
PlainYearMonth/{since,until} 各 14。
`PlainDateTime/prototype/since/order-of-operations.js` 的期望是
ToTemporalDateTime 的 30 次字母序 Get 后接 GetDifferenceSettings 的
12 次 Get；`tm_read_fields` + `tm_read_diff_settings` 的单次读取层
理论上已满足，下轮需实测差异点（疑似 `offset`/`timeZone` 额外读取
或 `tm_to_temporal` 的 VObj 分支旁路）。

## 等待期对 options 族的实测诊断

`PlainDateTime/prototype/since/order-of-operations.js` 的 2 条定向
批失败文本是 `THROW:TypeError:runtime`（不是 assert.compareArray 差异），
说明不是纯粹的 Get 次序错。调试副本用等价普通对象跑
`since(other,{largestUnit:'years',...})` 正常返回
`-P1Y1MT10H48M16.737153571S`，故疑点收敛到
`TemporalHelpers.propertyBagObserver` 的 Proxy 路径：
`additional` 属性、`["calendar"]` 排除列表、或 `assert.compareArray`
前的 `actual.splice(0)`。下轮先定位 Proxy trap 的具体 TypeError，
再决定是否属于杠杆 2 的 options 描述符层，避免误改读取层。

## R62 等待期：options 族 788 条可能的共同 blocker（待验证假设）

`TemporalHelpers.propertyBagObserver`（`harness/temporalHelpers.js`）用
`new Proxy` 的 `ownKeys` / `getOwnPropertyDescriptor` / `get` / `has`
四个陷阱，并把每个原始值包装成 `toPrimitiveObserver`（getter 返回
函数、内含 `call` 日志）。`formatPropertyName` 还依赖
`Symbol.keyFor` 与 `Symbol.prototype.description`。

`PlainDateTime/prototype/since/order-of-operations.js` 的失败文本是
`THROW:TypeError:runtime`，而等价普通对象调用正常 —— 这提示
**788 条 options 定序/枚举族里相当一部分可能不是 Temporal 语义缺口，
而是 Proxy trap / getter-function / Symbol.description 的组合能力缺口**。
这不是 R61 报告里「声明式 options 编译器」能修的；下轮应先用
`docs` 外的调试副本复现该 Proxy 用例的最小 TypeError，若确属
通用 Proxy 能力，则修一处可带动多个目录族，收益可能高于
options 描述符层。验证前不得把它计入任何转绿预测。
