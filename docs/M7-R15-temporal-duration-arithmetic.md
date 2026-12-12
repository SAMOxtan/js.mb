# M7-R15 — I-002：DifferenceTemporalX / RoundDuration 精确算术层

> 分支 `feat/builtins-temporal-duration`，问题 **I-002（open）**。
> 基线：CI run `48951356147`，53,131 / 89,403 = 59.43%，I-002 `still = 5,004`。
> 本轮有效 CI：见文末「CI 验证」与 `STATE.md`。

## 1. 选债（Step 2/3）

基线 `close_issue.py` 对 R12：**2,760 转绿 / 0 新失败**；
`issue_map.py` ORPHANS 0；fixed 抽查无复发；blocked 0 → 优先级 ①② 空。
按 ③「同一根因、关联失败最多」量化三大候选：

| 候选 | 失败 | 最大四级族 | TOP4 六级族 | 判定 |
| --- | ---: | ---: | ---: | --- |
| I-019 | 6,085 | 25.9% | 5.0% | 多根因兜底聚类 |
| I-016 | 5,747 | 33.9% | 0.4% | 多根因兜底聚类 |
| **I-002** | 5,004 | 20.8% | **13.0%** | 唯一存在大规模单一算法缺口 |

**偏离记录**：按纯数字应选 I-019，但章程 ③ 限定「同一根因」，且 R12
已证伪「按并集大小选方向」。I-002 的 `since`/`until`/`round`/`total`
约 1,900 条共享 `DifferenceTemporalX + RoundDuration` 缺口，可线性扩展
R14 的 9 文件架构，故继续修旧问题 I-002，不跳过。

## 2. 真根因

R14 交付的对象图把 68 个方法全部注册，但 `generic.mbt` 里
`since`/`until`/`total` 只返回 **零 Duration**，`round` 返回
`new_like` 占位；没有实现任何差值/舍入算法。7,764 条固定集转绿
2,760 后，剩余 5,004 条的主要部分正是这层占位：

- `TemporalHelpers.assertDuration` 期望精确平衡的十字段，得到全 0；
- `round`/`total` 期望按 `smallestUnit` 舍入，得到未舍入的占位对象；
- `toString({smallestUnit})` 期望固定小数位，得到自动格式；
- ISO 注解扫描器在 `=` 处 `break`，导致 `[UTC][u-ca=…]` 多注解失败。

## 3. 设计（第一性原理 + 高内聚低耦合）

新增 2 个文件，严格分层、模块间只经公开函数交互：

| 文件 | 职责 |
| --- | --- |
| `ch28_temporal_duration.mbt` | **纯算术层**：十进字符串加减/取负/绝对值、除以小整数因子的精确长除（商+带符号余数）、乘小因子、单位 ns 表与秩表、epoch-ns 时间点、9 种 roundingMode、十字段分解、Duration 对象物化。**不读任何对象槽或选项** |
| `ch28_temporal_round.mbt` | **操作层**：GetDifferenceSettings / GetRoundingIncrementOption / DifferenceISODate / NudgeToCalendarUnit / round-and-decompose / DifferenceTemporalX / TotalDuration / round 时间点 / toString 选项。读选项与对象，但不实现算术 |

关键点：Temporal 的 ±8.64e21 epoch ns 超出任何 32/64 位整数，也超出
Double 的纳秒精度。全部中间量保持**规范化的有符号十进字符串**，用
逐位长除（每步 `rem*10 + digit` 均 < 2^53）得到精确商与余数——没有
BigInt 库、没有第三方依赖。参考 lumen 的分层思路用 MoonBit 重写，
不逐行翻译。

### 逐族修复

- **精确差值**：`since` = this − other，`until` = other − this；十字段共享
  单一符号；`largestUnit` 从粗到细分解，`smallestUnit` 决定舍入粒度。
- **默认设置**：PlainDate/PlainMonthDay 默认 smallest=day、
  PlainYearMonth 默认 month、其余 nanosecond；默认 largest 按类型
 （PlainTime/ZDT=hour、Instant=second、PlainYearMonth=year、其余 day）；
  显式 smallest 提升 auto-largest 到同单位。
- **类型单位范围**：Instant/PlainTime 只允许 rank≥4（无日历字段）、
  PlainDate ≤day、PlainYearMonth 只允许 year/month；越界 RangeError。
- **NudgeToCalendarUnit**：舍入到 year/month 不能按固定 ns 除，改为比较两个
  相邻日历边界的精确距离；trunc/expand/floor/ceil 是方向模式不比距离，
  half* 模式比距离、平局按模式；结果按 largest 平衡（1 year 1 month
  而非 13 months）。
- **9 种 roundingMode**：ceil/floor/expand/trunc/halfCeil/halfFloor/
  halfExpand/halfTrunc/halfEven，全部基于带符号余数判定。
- **round 时间点 vs round Duration**：`Duration.round` 平衡 duration；
  其它 7 类的 `round` 舍入时间点并返回同品牌对象（先前误路由到
  Duration 算法）。
- **ZonedDateTime 时间点**：不再用占位 `_ns="0"`，改用本地 ISO 字段构造
  精确 epoch-ns（固定 offset 区域语义正确）。
- **toString 选项**：严格只接受 minute/second/millisecond/microsecond/
  nanosecond 单数；`fractionalSecondDigits` = auto 或 0..9；两者互斥；
  roundingMode 默认 trunc；固定小数位、auto 去尾零、minute 省略秒。
- **Duration.toString 负号**：全负 duration 用单个前导 `-`（`-P1Y`
  而非 `P-1Y`）。
- **选项 ToString 语义**：`GetOption` 对非字符串值先 ToString 再校验，
  故 null/Boolean/Number/BigInt/普通对象 → RangeError，Symbol → TypeError
 （`checkStringOptionWrongType`）。
- **ISO 注解**：修复在 `=` 处提前 break 导致的多注解解析错误；bare 注解
  是时区注解（Instant/ZDT 至多 1 个，其它类型 0 个）；多个 calendar
  注解若任一 critical 则拒绝；UTC designator / offset 按目标类型拒绝。
- **内部槽读取**：跨品牌 Temporal 对象经隐藏槽读字段，不触发子类
  覆写 getter（`use-internal-slots.js`）。

## 4. 本地验证（章程规则 1：仅参考）

- `moon fmt` / `moon check` 0 warning 0 error；
- 干净 `moon test` **2150/2150**（新增 4 组 R15 回归断言）；
- 5,004 条 I-002 固定集：**1,256 转绿**（0 → 1,256），剩余 3,748；
- 12,000 条基线通过用例零回归门禁：**12001 / 12001, failed 0**（每轮
  修复后复跑，末轮仍全绿）；
- 六门禁 + async shim 全绿；`py_compile` 通过。

## 5. CI 验证

（见 `STATE.md` 的 R15 终局段：run 编号、分子/分母、close_issue 对账。）

## 6. 遗留（如实登记，不销账）

- I-002 本地剩余 **3,748** 条：`order-of-operations` /
  `options-read-before-algorithmic-validation` 共约 214 条依赖 **I-010
  Proxy**（`ReferenceError: Proxy is not defined`），按「一个分支只处理
  一个问题」不在本轮修；ZonedDateTime 的命名时区/offset/toString 标注、
  Duration.round/total 的 relativeTo 日历平衡、ISO 字符串极限边界、
  `subclassing-ignored` 的 harness 断言、`basic.js` 精确值。
- I-002 未清零（`still` 见 CI 对账），**保持 open**，不虚报销账。
- 未修改任何 test262 文件 / harness / 分母；`excluded_batches: 0`、
  `integrity: []` 保持。

## 7. 中间 CI `48963854978` 的 288 条 regression（Step 2 优先级 ①）

首次 CI（54,099 / 89,403 = 60.51%，1,256 转绿）暴露 **288 条新失败**，
全部由 `issue_map.py` 归入 **I-002**（无 orphan、无新 ID）。按章程
① 复发/新失败最高优先级，就地修复后重跑：

| 根因 | 修复 |
| --- | --- |
| ISO 注解扫描把 `[UTC]` 当"仅 Instant/ZDT 合法"、"多个 critical calendar 一律拒绝" | bare 注解是时区注解且所有类型各允许 1 个；critical 非 `u-ca` 键拒绝；首个 `u-ca` 值须为合法 calendar ID，后续 calendar 注解忽略 |
| UTC offset 被按类型拒；`Z` 仍按类型拒绝 | offset 允许附加在 Plain* 字符串上；Z designator 保持类型限制 |
| `GetOption` 未做 ToString 转换 | null/Boolean/Number/BigInt/普通对象 → RangeError，Symbol → TypeError |
| `toString` 的 smallestUnit 未接受复数 | 五种亚分单位复数形式一并接受 |
| 跨品牌对象 `tm_is_temporal_obj` 误把 prototype 对象当字段源 | 精确 brand 白名单 |
| 属性包 `calendar` 只允许 "iso8601" | 允许 ISO 日期字符串 / calendar-bearing Temporal 对象；非法 ID 与空串 RangeError，其它类型 TypeError |
| 属性包读取全部时间字段（`second: 60` 泄漏到 PlainDate 差值） | 只读取目标类型相关字段；`second: 60` constrain 到 59 |
| Duration 字段出现 IEEE-754 **-0**（同符号分解把 0 乘 -1） | `tm_make_duration` 物化时把 -0 正规化为 +0 |
| PlainYearMonth 字符串的 compact/扩展年形式 | fallback 解析器支持 `197611` / `+00197611` / `-009999-11`，并对尾部注解做完整校验 |
| PlainTime 字符串前导 `T` | ToTemporalTime 转换前剥离 |
| `largestUnit: "auto"` 被当作显式 day | auto 取源 duration 最大非零字段 |
| Duration.round 舍入到日历单位时 11 个月被 ns 除法丢弃 | 非日历部分为零且无 increment 时保留日历字段 |
| ZonedDateTime 构造/属性包丢失 fixed offset | ±HH:MM 偏移在构造时平移本地字段、在 `tm_point_ns` 反算 epoch |
| getTimeZoneTransition 非字符串参数 | TypeError |

**本地验收**：288 条固定集 **289/289**（含 smoke）、5004 固定集
**1,468 转绿**、12,000 条零回归门禁 **12001/12001**、
干净 `moon test` 2150/2150。最终以 CI 复核为准。

## 8. 终局 CI 验证（Step 6/7）

**CI run `48971164807`**（sha `32e2e57`）：
**54,669 / 89,403 = 61.15%**，75/75 batch、
`excluded_batches: 0`、`integrity: []`、ORPHANS 0。
`close_issue.py` 对 R14 基线：**1,538 转绿 / 0 新失败**，
I-002 `5,004 → 3,466`。分项：language 27,464/40,984、
built-ins 26,364/46,826、annexB 624/1,376、harness 217/217；
转绿全部落在 built-ins，其余三区零变化。

两次中间 CI（`48963854978` 288 条、`48969360826` 28 条新失败）
均按 Step 2 优先级 ① 就地修复并复核归零，最终 0 新失败。

I-002 未清零（`still = 3,466`），保持 **open**；
open 总数 21、blocked 0、fixed 5。**未合 main、未 DONE。**
