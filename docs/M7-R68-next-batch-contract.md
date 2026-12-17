# R68：修正版“下一轮一起修复”函数级清单

## 执行摘要

本轮结论推翻上一版两条过强规则。P1 不再声称“日历单位 increment 仅允许 1”：Test262 明确允许 `days` 使用 `1e7`、`1e8−1`，允许 `weeks` 在显式 `largestUnit:'weeks'` 时使用 99；真正应拒绝的是“日历 increment ≠ 1 同时还要向更粗日历单位 balance”。因此新判定是：**解析后的 largest 若比 smallest 更粗，且 smallest 为日历单位、increment ≠ 1，则 RangeError；default/auto largest 与 smallest 同级时不得下压。**这只改变已读取值的解释，不新增 observable Get [1][2][3][4]。

P2 也不能简单归因为“total 出口两次舍入”。`precision-exact-mathematical-values-6/7` 当前分别是 Test262Error/RangeError，根因仍是 Decimal→Number 中间投影及范围/规范化层；`-5` 是极大时间量的精确 BalanceTimeDuration，单点 Number 投影是必要条件，但现有 `tm_duration_ns`、Duration 字段与 `dec_mul_small` 的数值通道若不保持精确，仍不会转绿。纯时间 `total` 出口应改成一次 `exact quotient → nearest Number`；相对轴 `total/precision-exact-mathematical-values-5` 与日历 total 不应被误改，轴层缺陷需继续留待批 A/B/C [5][6][7]。

以 CI `50069348107` 为唯一基线，分母 89,403，Temporal 失败 2,136。按要求精读的定向全集为 **296 条 CI 模式 / 148 个唯一文件**，远超“至少 60 条”的门槛；其中与两点直接同族的 **50 条**中，P1 42 条、纯 total 可归 P2 8 条。其余精读记录中 246 条需轴契约批 A/B/C、observable Get 或十进制槽；本批预测净转绿 **约 28–34 条（P1 24–28，P2 4–6）**，不是承诺。命名区 DST、本地日跨过渡与 `getTimeZoneTransition` 的行为族必须留红。

## 一、修正后的 P1：不是禁掉大 increment，而是禁掉“带 increment 的平衡”

**指定四例共同确定了正确真值表。** `roundingincrement-days-large.js` 要求 `smallestUnit:'days'`、`roundingIncrement:1e7` 或 `1e8−1` 成功，即使 `relativeTo` 缺省、PlainDate 或 UTC ZDT；所以“day 只能 1”已被直接推翻。`balances-up-to-weeks.js` 则要求 `weeks+99` 在省略 `largestUnit` 时 RangeError，而显式 `largestUnit:'weeks'` 时成功；这说明拒绝条件不是 increment 大小，而是 larger unit balancing。`round-and-balance-calendar-units-with-increment-disallowed.js` 把该规则扩展到 month→year、week→month、day→week。最后，`roundingincrement-non-integer.js` 要求先截断，`2.5→2`、`1e9+0.5→1e9`，且 day 的 1e9 路径必须成功 [1][2][3][4]。

设 `rank(year)=0, rank(month)=1, rank(week)=2, rank(day)=3, rank(hour)=4…`；“更粗”表示 rank 更小。精确判定为：

```text
calendar_unit(u) := u ∈ {year, month, week, day}
balances_to_coarser(largest, smallest) :=
    explicit_largest ∧ rank(largest) < rank(smallest)

reject_calendar_increment_with_balance(largest, smallest, inc) :=
    calendar_unit(smallest) ∧ inc ≠ 1 ∧ balances_to_coarser(largest, smallest)
```

这里 `explicit_largest` 必须是调用者显式给出的非 `auto` largest；`auto`、缺省后解析为与 smallest 同级，均不构成“向更粗单位 balance”。因此：

| smallest | increment | largest | 判定 | 代表用例 |
|---|---:|---|---|---|
| days | 1e7 / 99999999 | 缺省/auto | 合法 | `roundingincrement-days-large.js` |
| days | 2 / 1e9 | 缺省/auto | 合法 | `roundingincrement-non-integer.js` |
| weeks | 99 | 缺省 | RangeError | `balances-up-to-weeks.js` |
| weeks | 99 | weeks | 合法 | 同上 |
| months | 8 | years | RangeError | `...increment-disallowed.js` |
| months | 8 | 缺省/auto | 合法 | 同上 |
| months | 1 | years | 合法 | increment=1 不受 balance 限制 |

这也是对 `M7-R66-contract-corrections.md` 的进一步收口：原 P1“日历单位 increment 仅允许 1”过强；原 P2“auto largest 不该下压到 smallest”同样过强。正确说法是 **auto/default 解析结果不得因 increment 规则被人为下压；但显式更粗 largest 与 inc≠1 的组合必须拒绝**。

### P1 改动一：`tm_check_increment_value` 只做与 largest 无关的纯值校验

**文件与函数**：`src/core/ch28_temporal_round.mbt:64-143`，`tm_check_increment_value`。当前精确逻辑的核心是：

```moonbit
if d > 1000000000.0 { return Err(...) }
let maximum = match smallest { ... _ => 1000000000.0 }
let solar = match smallest { ... _ => 1000000000.0 }
let time_unit = ...
if time_unit { ... }
Ok(d)
```

日历单位落入 `_ => 1000000000.0`，随后绕过 `time_unit` 校验；day/week 的 1e7、1e9 当前虽能过值域，却在上层被错误拒绝，month/year 又可能与 balance 规则混在一起。建议把签名扩展成不读取 options 的纯判定：

```moonbit
fn tm_check_increment_value(
  rt : RT,
  d0 : Double,
  smallest : String,
  largest_ctx : TMLargestCtx,
) -> Result[Double, Flow] {
  let d = truncate_to_integer(d0)       // 保持 2.5 -> 2
  if not (1.0 <= d && d <= 1000000000.0) { return Err(range_error) }
  let u = tm_unit_norm(smallest)
  if is_time_unit(u) { return tm_check_increment_time(rt, d, u) }
  if is_calendar_unit(u) && d != 1.0 &&
     tm_explicit_largest_coarser_than(largest_ctx, u) {
    return Err(range_error)
  }
  Ok(d)
}
```

`TMLargestCtx` 只携带 `{ explicit : Bool; rank : Int32 }`，绝不携带 options 对象、不触发 Get。若暂时不能改签名，可保留旧函数并新增 `tm_check_increment_value_ex`；旧函数只转发 `NoLargest`，避免破坏 since/until 现有调用。

### P1 改动二：三处调用点只传“已读取的 largest 上下文”

**调用点 1：`tm_rounding_increment`（`ch28_temporal_round.mbt:41-58`）。**当前只有 `(rt, options, smallest)`，而 options 已在本轮读取过 `largestUnit`，不能再 Get。把签名改成：

```moonbit
fn tm_rounding_increment(
  rt : RT, options : Value, smallest : String, largest_ctx : TMLargestCtx,
) -> Result[Double, Flow] {
  let v = tm_get_value(rt, options, "roundingIncrement")? // 原先唯一一次 Get
  ...
  tm_check_increment_value(rt, d, smallest, largest_ctx)
}
```

对 Difference/Point round 调用点传 `NoLargest`；这些 API 的 day/week/month/year increment 不由 Duration 的 largest-balance 规则拒绝，仍沿各自既有校验与后续轴逻辑。

**调用点 2：`tm_read_diff_settings:295`。**此处 options 已按 `largestUnit → relativeTo → roundingIncrement → roundingMode → smallestUnit` 各读一次。第 235–267 行先保存 `largest`/`lr`，但当前在第 295 行只传 `inc_v, smallest`。修改方式是复用已有值构造上下文，不重新解析：

```moonbit
let largest_ctx = if largest == "" || largest == "auto" {
  NoLargest
} else {
  ExplicitLargest(lr)
}
let inc = tm_check_increment_value(rt, inc_v, smallest, largest_ctx)?
```

必须保留 `lr > sr` 的既有 RangeError；新规则只额外处理 `inc≠1 && explicit largest coarser`。这样 `weeks+99` 无 largest 时仍可先完成值校验，再在最终显式-largest 判定中抛错；若希望错误类型一致，可在 `tm_duration_round_total` 的单位一致性检查处统一抛 RangeError，而无需第二次读取。

**调用点 3：`tm_duration_round_total` 的最终单位解析（约 `:701-735`，用户所称 `:871` 是当前实现后的解析/消费区）。**此处已有 `opts.largest`、`opts.lr`、`round_shorthand`、`auto_lr`、`sr0`、`inc`。建议新增纯函数：

```moonbit
fn tm_validate_calendar_inc_balance(
  smallest : String, explicit_largest : Bool, lr : Int32, inc : Double,
) -> Result[Unit, Flow] {
  if is_calendar_unit(smallest) && inc != 1.0 &&
     explicit_largest && lr < tm_unit_rank(smallest) {
    Err(range_error)
  } else { Ok(()) }
}
```

在 `lr,sr,mode` 解析完成后、进入相对轴前调用。注意不要在 `auto_lr > sr0` 旧分支把 auto 视作显式更粗；同时应删除或修正“auto largest 永远不得比 smallest 更细”的钳制，使 auto/default 在 `days+1e7` 时保持 auto，而不是被压成 day。该改动属于 P1 与解析协作，但仍不重排 observable Get。

**预计转绿**：24–28 条模式。核心依据是当前 P1 同族 42 条中，约 18 条仍由 time-unit 整除表、错误类型或轴层共同阻塞；不能把 42 条全算本批。验收 ID 前缀至少包括：

1. `test/built-ins/Temporal/Duration/prototype/round/roundingincrement-days-large.js`
2. `test/built-ins/Temporal/Duration/prototype/round/balances-up-to-weeks.js`
3. `test/built-ins/Temporal/Duration/prototype/round/round-and-balance-calendar-units-with-increment-disallowed.js`
4. `test/built-ins/Temporal/Duration/prototype/round/roundingincrement-non-integer.js`
5. `test/built-ins/Temporal/PlainTime/prototype/since/roundingincrement-`
6. `test/built-ins/Temporal/PlainTime/prototype/until/roundingincrement-`
7. `test/built-ins/Temporal/PlainDateTime/prototype/since/roundingincrement-`
8. `test/built-ins/Temporal/PlainYearMonth/prototype/since/roundingincrement-`

**禁改点**：不得恢复“日历单位只能 1”；不得把 1e9 当作 day/week/month/year 的语义上限而拒绝合法 1e9；不得把 `largestUnit:'weeks'` 自动上浮；不得新增对 options 的 Get；不得改变 `ToIntegerWithTruncation` 在范围检查前发生；不得为指定四例写路径特判；不得把 UTC ZDT 与命名区混同。

**回滚触发**：① `roundingincrement-days-large` 任一模式由红变错误答案或仍抛 RangeError；② `balances-up-to-weeks` 无 largest 的首例不再抛 RangeError；③ any `since/until roundingincrement-*` 出现新红；④ 出现第二次 observable Get、错误信息被测试依赖或 point round 行为变化。回滚应只 revert `TMLargestCtx` 与 balance 判定，保留已验证的 time-unit 表修复。

## 二、修正后的 P2：只冻结纯时间 total 的单点 Number 投影

**结论：precision‑5/6/7 不能笼统称为“total 出口两次舍入”。**当前代码有两条出口：

```moonbit
// tm_duration_round_total，纯时间路径
let (qq, rr) = tm_dec_div_small(ns, tns)
let frac = rr / tns
return Ok(VNum(tm_dec_number(qq) + frac))

// tm_rel_round_or_total，相对轴路径
let frac = tm_dec_number(tm_dec_sub(end_ns, base_ns)) /
           tm_dec_number(unit_ns)
let v = n.to_double() + frac
```

前者确实存在多次 Number 投影，适合本轮修；后者是相对轴的总量计算，`precision-exact-mathematical-values-5` 的失败栈顶是 RangeError，而 `-6/-7` 分别显示 Test262Error/RangeError，说明还有十进制范围、Duration 规范化或当前 Int32/Number 通道问题。把相对轴 `frac` 改成“单点投影”不会自动修复端点、单位长度和越界逻辑，因而不应声称属本轮两点可直接解决。

### P2 改动：新增 `tm_ns_quotient_to_number`，仅接管 non-calendar total

**文件与函数**：`src/core/ch28_temporal_round.mbt` 的 `tm_duration_round_total:760-782`；新增纯函数。当前精确出口为：

```moonbit
let (qq, rr) = tm_dec_div_small(ns, tns)
let frac = rr / tns
return Ok(VNum(tm_dec_number(qq) + frac))
```

替换骨架：

```moonbit
/// Exact signed integer nanoseconds / positive exact unit nanoseconds.
/// The ONLY permitted rounding to IEEE-754 binary64 happens here.
fn tm_ns_quotient_to_number(num_ns : String, den_ns : Double) -> Double {
  let (q, r) = tm_dec_div_small(num_ns, den_ns)
  let whole = tm_dec_number(q)                 // exact integer → Number
  let frac = tm_dec_number(r) / den_ns         // remainder < unit
  let mag = if whole < 0.0 { whole - frac } else { whole + frac }
  if tm_dec_is_negative_zero_or_negative(num_ns) && mag == 0.0 { -0.0 } else { mag }
}

if is_total {
  if tm_duration_has_calendar_fields_for_total(d) && rel == None {
    return Err(range_error)                    // 保持既有语义
  }
  let tns = tm_total_unit_ns(total_unit, unit_ns)
  return Ok(VNum(tm_ns_quotient_to_number(ns, tns)))
}
```

更稳健的实现应避免 `whole ± frac` 二次舍入，直接对精确十进制有理数执行规范要求的 `Number(exact numerator / exact denominator)`；若现有 `tm_dec_*` 没有此原语，可新增 `tm_dec_rational_to_number(num, den)`，仍不引入隐藏 `_durdec` 槽。本轮“单点 Number 投影”是 API 边界契约，不要求完成整个 Duration 十进制槽迁移。

相对轴只在**最终值**复用同一边界函数：

```moonbit
let exact_num = tm_dec_add(tm_int_dec(whole), tm_dec_sub(end_abs, base_ns))
return VNum(tm_ns_quotient_to_number(exact_num, tm_dec_sub(next_ns, base_ns)))
```

但这属于批 A 的收口，不应计入本轮硬收益。`tm_rel_total_units` 当前 `tm_dec_number(...) / tm_dec_number(...)` 必须最终消除；在轴端点仍错时先不要扩大修改面。

**预计转绿**：4–6 条模式，对应 `precision-exact-mathematical-values-6`、`-7`；`float64-representable-integer` 与 `round/precision-exact-in-balance-time-duration` 还受 round 字段投影/大值通道影响，`-5` 受相对轴或当前数值通道影响，列为条件转绿而非承诺。纯时间 `total/precision-exact-mathematical-values-1/2/3/4` 若当前已绿，必须保持绿。

**验收 ID 前缀**：

1. `test/built-ins/Temporal/Duration/prototype/total/precision-exact-mathematical-values-5.js`
2. `test/built-ins/Temporal/Duration/prototype/total/precision-exact-mathematical-values-6.js`
3. `test/built-ins/Temporal/Duration/prototype/total/precision-exact-mathematical-values-7.js`
4. `test/built-ins/Temporal/Duration/prototype/total/precision-`
5. `test/built-ins/Temporal/Duration/prototype/round/precision-exact-in-balance-time-duration.js`
6. `test/built-ins/Temporal/Duration/prototype/round/float64-representable-integer.js`

**禁改点**：不得把 `total` 返回 BigInt/字符串；公开 Duration 十字段仍为 Number；不得用 `toFixed`、十进制舍入或 ULP 特例；不得改变 unit 常量；不得改变 roundingIncrement（total 不应用 increment）；不得用单点投影顺手重排 options；不得把相对轴当前 RangeError 放宽成数值结果。

**回滚触发**：① 任一既有 `total/precision-*` 由绿转红；② `typeof total(...) !== 'number'`；③ `-0`、负数或极大值边界变化；④ round 输出字段变化；⑤ 为匹配 `-5` 而新增隐藏十进制槽或轴特判。P2 应可独立 revert，不影响 P1。

## 三、精读 296 条的可复现分类

**口径**：基线 `tools/t262/ci_failures_50069348107.json.gz`，`total_cases=89403`、`passed=74353`、`failures=15050`，`test/built-ins/Temporal` 失败 **2,136**。本轮按 `Duration/prototype/{round,total}` 以及 `roundingincrement|precision|largestunit|smallestunit` 定向展开，实际精读 **296 条 CI 模式 / 148 个唯一源文件**，远超要求的 60 条；default 与 strict 各计 1 条，不合并。逐条记录见 [R68 分类 JSON](/data/workspace/dr:r15_ids/r44/R68_classification.json)。

| 分类 | 模式条数 | 唯一文件 | 处置 |
|---|---:|---:|---|
| 本轮两点可直接解决（P1 + 纯 total P2） | **50** | **25** | P1 42；纯 P2 8；预测实际净转绿 28–34 |
| 需轴契约批 A/B/C | 238 | 121 | 相对历法轴、Nudge、balance、加法、range |
| 需 observable Get 调整（他层） | 8 | 4 | order-of-operations、options-read-before-validation |
| 需十进制槽/字段通道 | 0（精读定向集内） | 0 | 本批不引入 `_durdec`；precision 超大值仍可能需后续十进制贯通 |
| 必须留红（TZDB 能力） | 0（此定向集内） | 0 | 全 I-002 中明确 8 条 / 4 文件 |

若把“需轴契约”与“需 observable Get”合并为报告的“需轴契约批 A/B/C”桶，则为 **246 条 / 123 文件**；这是精读定向集，不代表 I-002 全量。全 I-002 粗分类中必须留红恰为 8 条 / 4 个 unique ID，另有大量“axis + TZDB”交界不能承诺转绿。

![精读 296 条分类](/data/workspace/dr:r15_ids/r44/R68_triage.png)

*图 1：精读定向集中两点直接解决、后续轴批次与留红的模式计数。数据来源：CI `50069348107` 与逐条源码归因。*

**“需十进制槽”为何记 0 而不是把 precision 全算进去**：用户限定本轮不依赖隐藏十进制槽。当前 `tm_dec_*` 字符串域足以实现 P2 的最终一次 Number 投影，因此 P2 的 8 条不要求新增槽；但 `precision-exact-mathematical-values-5`、超大字段 round 若仍红，说明现有 Duration 字段/转换通道还有截断，属于后续十进制贯通，不应在本轮分类中假称“已由单点出口解决”。

## 四、一起应用的验收顺序与净转绿差集

**实现顺序**：先 P1 的 `TMLargestCtx` 纯传递和真值表，再 P2 的 `tm_ns_quotient_to_number`，最后只做两者交界的 auto-largest 回归。两者可同批提交但必须拆 commit，以便独立回滚。

```text
1. moon fmt && moon check
2. moon test
3. 定向 P1：指定 4 个文件 + roundingincrement-* + since/until roundingincrement-*
4. 定向 P2：Duration/total/precision-*、Duration/round/precision-*、float64-representable-integer
5. 护栏：Duration/round/*、Duration/total/*、Plain* round/since/until、Instant/ZDT round
6. 全量 89,403，同 test262 sha e6c3a0141f64e746b0df54f69dba7cd17791337f
7. 与 50069348107 固定 ID 对账
```

唯一合法的净转绿口径：

```text
green   = baseline_failures ∩ current_pass
regress = baseline_pass ∩ current_fail                 # 必须为 ∅
p1_green= green ∩ declared_P1_ids
p2_green= green ∩ declared_P2_ids
net_i002= |baseline_Temporal_failures ∩ current_pass|
        − |baseline_Temporal_pass ∩ current_fail|
```

预测 **P1 24–28 + P2 4–6 = 28–34**，两族重叠预期很小；若与轴批次同时落地，必须单独列 `P1∩axis`、`P2∩axis`，禁止把“相关目录失败减少”算进本批。唯一文件数不得替代 CI 模式数。分母始终 89,403，不 skip、不 xfail、不缩集。

**硬验收条件**：`regress=0`；指定四个 P1 用例所有模式符合真值表；`total('hours')` 的 string 仍表示 unit；每键一次 observable Get；`typeof duration.total('hours')==='number'`；Duration 十字段仍为 Number；命名区不得被映射为 UTC；NEEDS_TZDB 族仍如实红。若 P2 只让 `-6/-7` 转绿而 `-5` 仍红，可合入 P2；若 P1 让 days+1e7 转绿但 weeks+99 无 largest 不再抛错，必须整体回滚。

## 五、必须留红与不得伪造的边界

以下不是本轮“尚未优化项”，而是零第三方依赖、无 tzdb 的能力边界：

1. `ZonedDateTime.prototype.getTimeZoneTransition` 的真实上一/下一过渡行为；虽然 UTC、固定偏移“无过渡”与若干参数校验可独立正确，但不能据此声称命名区行为已支持。
2. 命名 IANA 区的 DST、重复/歧义本地时间、gap、跨 offset transition 的本地午夜与 day/week 差。
3. 不得把 `America/New_York`、`Europe/London` 等映射为 UTC，不得用缓存 offset 外推 DST，不得扫日期猜规则。
4. 不得 skip/xfail、修改测试/harness、缩集或改分母；公开 Duration 十字段仍为 Number。
5. `NEEDS_TZDB` 应作为内部能力信号与分类标签，不是伪造 OK 的开关。

本轮 P1 允许 UTC ZDT 与 PlainDate 作为 `relativeTo` 的 day/week increment 场景，因为这不需要未知 tzdb；但显式命名区跨过渡的正确结果仍不能由算法推导。

## 六、最终判断

修正版的核心是两条边界：**increment 校验只解释已读取的 largest，不读取 options；total 出口只承诺纯时间精确商的一次 Number 投影，不冒充相对轴修复。**这既满足 Test262 四组指定用例，也纠正了上一版“日历 increment 一律 1”和“auto largest 永不下压”的相反误判。

最值得优先落地的是 P1，因为它预测收益最大、可写成纯函数真值表，且指定用例覆盖充分。P2 只建议冻结纯时间出口契约；`-5/-6/-7` 中仍红者应沿 BigDecimal/范围层与相对轴继续归因，不能继续在 total 出口加特例。若一起应用后出现新红，先分别 revert，不要把轴批次、隐藏十进制槽或 tzdb 能力混入本轮。

## 引用来源

[1] /data/workspace/js.mb/tools/t262/full_suite.json.gz
> test/built-ins/Temporal/Duration/prototype/round/roundingincrement-days-large.js

[2] /data/workspace/js.mb/tools/t262/full_suite.json.gz
> test/built-ins/Temporal/Duration/prototype/round/balances-up-to-weeks.js

[3] /data/workspace/js.mb/tools/t262/full_suite.json.gz
> test/built-ins/Temporal/Duration/prototype/round/round-and-balance-calendar-units-with-increment-disallowed.js

[4] /data/workspace/js.mb/tools/t262/full_suite.json.gz
> test/built-ins/Temporal/Duration/prototype/round/roundingincrement-non-integer.js

[5] /data/workspace/js.mb/tools/t262/full_suite.json.gz
> test/built-ins/Temporal/Duration/prototype/total/precision-exact-mathematical-values-5.js

[6] /data/workspace/js.mb/tools/t262/full_suite.json.gz
> test/built-ins/Temporal/Duration/prototype/total/precision-exact-mathematical-values-6.js

[7] /data/workspace/js.mb/tools/t262/full_suite.json.gz
> test/built-ins/Temporal/Duration/prototype/total/precision-exact-mathematical-values-7.js

[8] /data/workspace/js.mb/tools/t262/ci_failures_50069348107.json.gz
> {"sha":"e6c3a0141f64e746b0df54f69dba7cd17791337f","total_cases":89403,"passed":74353,"failures":15050,"pass_rate":83.17}

[9] /data/workspace/js.mb/src/core/ch28_temporal_round.mbt
> "Calendar units have no coarser unit, so the absolute maximum of 1e9 applies."

[10] /data/workspace/js.mb/src/core/ch28_temporal_round.mbt
> "let frac = rr / tns; return Ok(VNum(tm_dec_number(qq) + frac))"

[11] /data/workspace/js.mb/src/core/ch28_temporal_relative.mbt
> "let frac = tm_dec_number(tm_dec_sub(end_ns, base_ns)) / tm_dec_number(unit_ns)"

[12] /data/workspace/r15_ids/r44/R68_classification.json
> {"baseline":"50069348107","detailed_read":296,"detailed_unique_files":148,...}

[13] /data/workspace/r15_ids/r44/R64_axis_contract.md
> "先选轴（EPOCH_NS / LOCAL_DATETIME / CALENDAR_YMD），再在轴内舍入，最后才把结果平衡到 largestUnit"

[14] /data/workspace/r15_ids/r44/R64_round_minimal.md
> "Number 只在 total 出口产生一次。"

[15] /data/workspace/r15_ids/r44/R66_batch_contract.md
> "P1 increment 校验/整除表；P2 auto largest + 精确出口"

[16] /data/workspace/r15_ids/r44/R64_decimal_contract.md
> "公开十字段继续保持 JS Number"
