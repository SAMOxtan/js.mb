# R71：R70“298 条纯函数整层落地”的三补丁拆包

## 执行摘要

本轮不应再落一个新战略，而应把 R70 的 298 条预测面拆成三个可同批提交、按 commit 独立回滚的纯函数补丁：**P1 精确 Nudge 窗口、P2 取消 Nudge→ns→固定折天、P3 让 Difference/分解消费日历记录**。三者共同消除同一个错误链：真实日历边界先被压成 `ns ÷ 86400e9`，再把端点距离转成 Double 商做九模式判定。最危险的五处逐字位置是 `ch28_temporal_relative.mbt:215-216`（`tm_dec_number` 降级端点距离）、`:231/237`（Double 商决定边界与固定日长分支）、`:331-336`（`eff_ns / 86400e9` 反推 `end_date`），以及 `ch28_temporal_duration.mbt:363-375`（固定单位比例分解）。本轮 100 条最大族红例逐条审计：98 条可由这三个补丁直接覆盖，2 条属于后续范围/加法层；按 default+strict 推算，三补丁的直接覆盖预测分别为约 190、80、28 条，**高度重叠，合批净转绿预测仍取 R70 的 280–310 条，不是承诺**。所有补丁都只消费已读取设置与现有 `tm_dec_*`，不依赖 tzdb、不重排 options Get、不依赖隐藏 `_durdec` 槽；命名区 DST、真实过渡与 `getTimeZoneTransition` 必须留红。

## 一、落地边界：这是三个补丁，不是一次内核重写

R71 的正确切分不是“Nudge 补丁 + 大重构”，而是把旧函数保留为薄适配，先新增纯记录与纯判定，再逐步切换调用点。推荐提交顺序是：

1. **P1：精确 Nudge 窗口与九模式有理数判定**。只改 `tm_rel_nudge` 内部，不修改签名；收益最大、回归面最窄。
2. **P2：NudgeResult 直接驱动日历差分与 total**。在 `tm_rel_round_or_total` 中新增记录型内部通道；删除 `:331-336` 的固定折天反推，但不触碰解析层。
3. **P3：Difference 日历记录与固定时间轴分流**。让 `tm_difference`、`tm_round_and_decompose`、`tm_decompose` 接收“已解析的日历字段 + 时间余量”，不再从单一 ns 重造年月周天。

三者可一起应用，因为修改面只在 `tm_rel_nudge` 的返回值扩展、`tm_rel_round_or_total` 的消费方式和 Difference 的记录参数；不触碰 options 读取、对象布局、公开字段或时区解析。若必须拆 PR，P1 可先独立提交，P2/P3 应同批，因为只改 P1 而仍让 P2 把结果折成固定天数，收益会被旧通道吃掉。

**硬边界**：不改 `test/**`、harness、runner、skip/xfail；分母固定 89,403；公开 Duration 十字段继续为 Number；不引入 Intl/tzdb/第三方依赖；不修改 R69 已落地的 sort 入口快照与日历 increment 平衡真值表；不把 `P40D`、weeks+99 等已有语义重新解释。

## 二、逐字定位：Double 商与“ns 折固定天”的确切断裂点

### 2.1 `tm_rel_nudge`：端点本来精确，却在最后两行退化成 Double

`src/core/ch28_temporal_relative.mbt:196-232` 先用真实的 `tm_rel_add_units` 构造相邻边界，方向是正确的；但从 `:215` 开始，精确十进制距离被 `tm_dec_number` 压成 Double：

```moonbit
    let r = tm_dec_number(tm_dec_sub(end_ns, lo))
    let div = tm_dec_number(tm_dec_sub(hi, lo))
    ...
    let q2 = tm_apply_rounding("0", r, div, eff_mode, 1.0)
    return Ok(tm_dec_sub(if q2 == "0" { lo } else { hi }, anchor_ns))
```

这里有三层缺陷。第一，`r/div` 本身就是 Double，无法区分 1ns、月末长度与极大端点只差 1ULP 的情况。第二，`progress == 1` 的规范特例没有先于九模式判定；对 `P11M` 这类精确上界，任何 Double 比较都可能误判。第三，`tm_apply_rounding` 的 `halfEven` 以商 `q` 的奇偶判 tie，而规范应比较相邻整数候选项；窗口内 `q` 固定为 `"0"`，奇偶信息并不表达被选择单位的计数。

### 2.2 `tm_rel_round_or_total`：Nudge 的结果又被折回固定日长

`src/core/ch28_temporal_relative.mbt:323-336` 是全链最承重的错误：

```moonbit
  let eff_ns = if cal_smallest {
    match tm_rel_nudge(rt, id, rel, sr, mode, inc) {
      Ok(x) => tm_dec_abs(x)
      Err(e) => return Err(e)
    }
  } else {
    abs_ns
  }
  let (whole_days, rem_d) = tm_dec_div_small(eff_ns, 86400000000000.0)
  let day_count = tm_dec_number(whole_days).to_int()
  let rem_ns = tm_int_dec(rem_d)
  let anchor = (rel.year, rel.month, rel.day)
  let anchor_day = tm_days_from_civil(rel.year, rel.month, rel.day)
  let end_date = tm_civil_from_days(anchor_day + day_count)
```

这五步把“日历轴上的目标日期”先变成绝对 ns，再除以固定 86,400e9 秒、取整、加回 civil days。对 simple day 它可能偶然一致，但对 month/year Nudge、月末 clamp、负 duration、`largestUnit` 不越界和 DST 边界都会丢失记录。`total` 路径随后又在 `:285` 用 `tm_dec_number(...) / tm_dec_number(unit_ns)`；这不是本轮必须一起动的隐藏槽问题，但 P2 应让日历 total 至少使用同一 `NudgeResult` 的锚点、目标日期与余量。

### 2.3 `tm_difference` / `tm_decompose`：日历单位不应由固定比例“顺手补齐”

`src/core/ch28_temporal_round.mbt:551-615` 已对 `lr <= 1` 走日期差，但一旦 `sr > 1` 就把余量交给 `tm_round_and_decompose`；该函数 `:410-421` 又按单位 ns 与固定比例分解。`ch28_temporal_duration.mbt:363-375` 明确跳过负单位与小于 smallest 的单位：

```moonbit
  while r <= smallest_rank {
    let unit_ns = tm_unit_ns(tm_unit_at(r))
    if unit_ns < 0.0 || unit_ns < smallest_ns {
      r = r + 1
      continue
    }
    let ratio = unit_ns / smallest_ns
    let (whole, rem) = tm_dec_div_small(remaining, ratio)
    fields[r] = tm_dec_number(whole) * sign
    remaining = tm_int_dec(rem)
    r = r + 1
  }
```

这不是“差一个分支”，而是记录模型的错位：年月周只能由锚点和日历加法产生；固定比例只能用于 hour→minute→second→subsecond，以及受约束的 day↔time 固定长度轴。P3 不改公开签名，而是给内部 Difference 增加“日历记录已有则原样保留，时间余量才分解”的守卫。

## 三、P1：精确 Nudge 窗口与九模式有理数判定

**改动文件与函数**：`src/core/ch28_temporal_relative.mbt`，`tm_rel_nudge`（`:178-238`）；建议新增私有记录 `TMRelWindow`、纯函数 `tm_rel_window`、`tm_rel_window_progress_cmp`、`tm_rel_choose_boundary`。不改变现有签名，调用点无需联动。

**当前精确替换段**（`:210-232`）：

```moonbit
    let lo = tm_rel_local_ns(rel, tm_rel_add_units(anchor, smallest, n * inc_i))
    let hi = tm_rel_local_ns(
      rel,
      tm_rel_add_units(anchor, smallest, (n + 1) * inc_i),
    )
    let r = tm_dec_number(tm_dec_sub(end_ns, lo))
    let div = tm_dec_number(tm_dec_sub(hi, lo))
    ...
    let q2 = tm_apply_rounding("0", r, div, eff_mode, 1.0)
    return Ok(tm_dec_sub(if q2 == "0" { lo } else { hi }, anchor_ns))
```

**替换后 MoonBit 风格骨架**（可直接照抄改写；`tm_dec_*` 名称按现有 API 微调）：

```moonbit
priv struct TMRelWindow {
  lo_date : (Int32, Int32, Int32)
  hi_date : (Int32, Int32, Int32)
  lo_ns : String      // 精确十进制，不投影 Double
  hi_ns : String
  end_ns : String
  n : Int32
  inc : Int32
}

fn tm_rel_window(rel : TMRel, anchor, end_ns, rank, inc) -> TMRelWindow { ... }

/// Compare 2*(end-lo) with (hi-lo) using existing DecimalString primitives.
fn tm_rel_twice_progress_cmp(w : TMRelWindow) -> Int32 {
  let lhs = tm_dec_mul_small(tm_dec_sub(w.end_ns, w.lo_ns), "2")
  tm_dec_cmp(lhs, tm_dec_sub(w.hi_ns, w.lo_ns))
}

fn tm_rel_is_exact_upper(w : TMRelWindow) -> Bool {
  tm_dec_cmp(tm_dec_sub(w.end_ns, w.lo_ns), tm_dec_sub(w.hi_ns, w.lo_ns)) == 0
}

fn tm_rel_choose_up(w, mode, sign) -> Bool {
  if tm_rel_is_exact_upper(w) { return true }
  let c = tm_rel_twice_progress_cmp(w)
  if mode == "trunc" { false }
  else if mode == "expand" { true }
  else if mode == "floor" { sign < 0.0 }
  else if mode == "ceil" { sign > 0.0 }
  else if mode == "halfExpand" { c >= 0 }
  else if mode == "halfTrunc" { c > 0 }
  else if mode == "halfFloor" { if c > 0 { true } else if c == 0 { sign < 0.0 } else { false } }
  else if mode == "halfCeil" { if c > 0 { true } else if c == 0 { sign > 0.0 } else { false } }
  else /* halfEven */ {
    if c > 0 { true } else if c < 0 { false }
    else { tm_dec_is_odd(tm_dec_add(tm_int_dec(w.n), tm_int_dec(w.inc))) }
  }
}

fn tm_rel_nudge(...) -> Result[String, Flow> {
  ...
  let w = tm_rel_window(rel, anchor, end_ns, smallest, inc_i)
  let up = tm_rel_choose_up(w, eff_mode, sign)
  let chosen = if up { w.hi_ns } else { w.lo_ns }
  Ok(tm_dec_sub(chosen, anchor_ns))
}
```

这里必须复用 `tm_apply_rounding` 的**九模式语义表**，但 Nudge 不调用其 Double `q/r/div` 入口；应把九模式判定抽成接收 `cmp` 与候选计数奇偶的纯函数，供 `tm_apply_rounding` 与 Nudge 共享。`halfEven` 的 tie 要判断“所选单位计数”奇偶，即 `(n+inc)` 的奇偶；不能继续用固定 `"0"` 的奇偶。

**预计转绿**：约 190 条直接覆盖预测，包含 roundingMode 九模式、end-of-month、exact multiple、四锚点 P40D 与 Plain/Instant/UTC/固定偏移 ZDT 的交集；因与 P2/P3 重叠，不计作净增量。口径是“目标 ID ∩ 本轮 current_pass”，default/strict 各一条。

**≥6 个精确验收 ID**：
- `full-gap: test/built-ins/Temporal/Duration/prototype/round/end-of-month-round-up.js [default]`
- `full-gap: test/built-ins/Temporal/Duration/prototype/round/end-of-month-round-up.js [strict]`
- `full-gap: test/built-ins/Temporal/Duration/prototype/round/exact-multiple-of-larger-unit-plaindate.js [default]`
- `full-gap: test/built-ins/Temporal/Duration/prototype/round/case-where-relativeto-affects-rounding-mode-half-even.js [strict]`
- `full-gap: test/built-ins/Temporal/PlainDateTime/prototype/since/roundingmode-halfEven.js [default]`
- `full-gap: test/built-ins/Temporal/PlainTime/prototype/until/roundingmode-halfCeil.js [strict]`
- `full-gap: test/built-ins/Temporal/PlainYearMonth/prototype/since/roundingmode-floor.js [default]`
- `full-gap: test/built-ins/Temporal/Instant/prototype/since/roundingmode-undefined.js [default]`

**禁改点**：不改 `tm_resolve_relative` 与 options 读取；不新增 Get；不把年月乘 365.2425/30；不引入 BigInt 到公开边界；不为单条用例写日期特判；不把命名区当固定偏移。

**独立回滚触发**：① `P11M` ceil 不再保持 11M；② 40 天四锚点不是 `1M9D/1M11D/1M9D/1M10D`；③ 任一九模式 default/strict 新红；④ `halfEven` 需要按 `relativeTo` 存在与否写特判；⑤ 出现第二次 observable Get。回滚只 revert P1，不影响 P2/P3 之外的既有补丁。

## 四、P2：用 NudgeResult 替代“Nudge→ns→86400e9→civil days”

**改动文件与函数**：`src/core/ch28_temporal_relative.mbt`，`tm_rel_nudge`、`tm_rel_round_or_total`；建议新增私有记录 `TMRelNudged { date, ns_from_anchor, sign, rank, inc }` 与纯函数 `tm_rel_nudged_date`。`tm_rel_duration_ns` 仅内部复用，不再作为日历目标日期的唯一真值来源。

**当前精确替换段**（`:323-336`）：

```moonbit
  let eff_ns = if cal_smallest {
    match tm_rel_nudge(rt, id, rel, sr, mode, inc) {
      Ok(x) => tm_dec_abs(x)
      Err(e) => return Err(e)
    }
  } else {
    abs_ns
  }
  let (whole_days, rem_d) = tm_dec_div_small(eff_ns, 86400000000000.0)
  let day_count = tm_dec_number(whole_days).to_int()
  let rem_ns = tm_int_dec(rem_d)
  let anchor = (rel.year, rel.month, rel.day)
  let anchor_day = tm_days_from_civil(rel.year, rel.month, rel.day)
  let end_date = tm_civil_from_days(anchor_day + day_count)
```

**替换后骨架**：

```moonbit
priv struct TMRelNudged {
  date : (Int32, Int32, Int32)
  delta_ns : String
  sign : Double
  rank : Int32
  inc : Int32
}

fn tm_rel_nudge_ex(...) -> Result[TMRelNudged, Flow] {
  let w = tm_rel_window(...)
  let up = tm_rel_choose_up(w, mode, sign)
  let chosen_date = if up { w.hi_date } else { w.lo_date }
  Ok({ date: chosen_date, delta_ns: tm_dec_sub(tm_rel_local_ns(rel, chosen_date), anchor_ns), ... })
}

fn tm_rel_round_or_total(...) {
  ...
  let nudged = if cal_smallest { Some(tm_rel_nudge_ex(...)?) } else { None }
  let end_date = match nudged {
    Some(x) => x.date,
    None => tm_rel_end_date_from_exact_parts(rel, abs_ns), // 仅纯时间余量
  }
  let rem_ns = match nudged {
    Some(x) => tm_dec_sub(tm_rel_local_ns(rel, x.date), tm_rel_local_ns(rel, anchor)),
    None => tm_dec_mod(abs_ns, 86400000000000.0),
  }
  if is_total && cal_total {
    return Ok(Some(VNum(tm_rel_total_from_record(rel, anchor, nudged, end_date, rem_ns, total_rank, neg))))
  }
  let f = tm_rel_date_diff_record(anchor, end_date, lr, nudged)
  ...
}

fn tm_rel_total_from_record(...) -> Double {
  let whole = tm_rel_count_units(anchor, target_date, rank)
  let base = tm_rel_local_ns(rel, tm_rel_add_units(anchor, rank, whole))
  let next = tm_rel_local_ns(rel, tm_rel_add_units(anchor, rank, whole + 1))
  tm_dec_rational_to_number(tm_dec_add(tm_int_dec(whole), tm_dec_sub(end_abs, base)), tm_dec_sub(next, base))
}
```

关键是不再从 `eff_ns / 86400e9` 反推目标日期；目标日期必须来自 P1 的 `hi_date/lo_date`。`rem_ns` 也只能由同一目标日期和锚点差分。日历 total 的分母用“下一真实单位长度”，只在最终 `Number` 边界做一次投影；若现有 `tm_dec_rational_to_number` 不存在，可新增纯函数，但不得借机迁移隐藏 `_durdec` 槽。

**预计转绿**：约 80 条直接覆盖预测，主要是 P1 后仍被固定折天、月末 clamp、四锚点平衡、negative duration 或 total 分母阻塞的用例；与 P1/P3 重叠。

**≥6 个精确验收 ID**：
- `full-gap: test/built-ins/Temporal/Duration/prototype/round/relativeto-balances-up-differently-depending-on-relative-date.js [default]`
- `full-gap: test/built-ins/Temporal/Duration/prototype/round/relativeto-balances-up-differently-depending-on-relative-date.js [strict]`
- `full-gap: test/built-ins/Temporal/Duration/prototype/total/rounds-calendar-units-in-durations-without-calendar-units.js [default]`
- `full-gap: test/built-ins/Temporal/Duration/prototype/total/balances-days-up-to-both-years-and-months.js [strict]`
- `full-gap: test/built-ins/Temporal/PlainDateTime/prototype/until/exact-multiple-of-larger-unit.js [default]`
- `full-gap: test/built-ins/Temporal/PlainYearMonth/prototype/until/roundingmode-halfExpand.js [strict]`
- `full-gap: test/built-ins/Temporal/ZonedDateTime/prototype/since/exact-multiple-of-larger-unit.js [default]`

**禁改点**：不改 `tm_resolve_relative` 的 ZDT/Plain 分流；不扩大命名区能力；不把 `end_date` 再投影为天数；不修改已验收的 weeks+99 / days+1e7 真值表；不把 `total` 改为 BigInt/字符串；不依赖 `_durdec`。

**独立回滚触发**：① `round/total` 任一既有 precision 用例由绿转红；② UTC/固定偏移 ZDT 出现新红；③ `largestUnit` 在默认场景上浮；④ target date 与 Nudge 窗口边界不一致；⑤ 命名区被静默映射 UTC。回滚只切回旧 `end_date` 通路，但保留 P1 的精确窗口供后续验证。

## 五、P3：Difference 用“日历记录 + 时间余量”，而不是从 ns 重造年月

**改动文件与函数**：`src/core/ch28_temporal_round.mbt` 的 `tm_difference`（`:529-617`）、`tm_round_and_decompose`（`:402-429`）；`src/core/ch28_temporal_duration.mbt` 的 `tm_decompose`（`:348-378`）。建议新增内部记录 `TMDiffParts { ymwd, time_ns, axis }` 与 `tm_decompose_time_only`。不改 `tm_make_duration` 的 Number 字段契约。

**当前承重片段**：

```moonbit
    let f = if lr == 1 {
      ...
      tm_round_and_decompose(rem_signed, 3, sr, mode, inc, folded)
    } else {
      tm_round_and_decompose(rem_signed, 3, sr, mode, inc, basic)
    }
    return Ok(tm_make_duration(rt, f))
  ...
  let f = tm_round_and_decompose(diff, lr, sr, mode, inc, zero)
```

以及 `tm_decompose` 的 `unit_ns < 0.0 || unit_ns < smallest_ns` 跳过逻辑。问题不是“跳过”本身，而是上层在已有 `years/months/days` 后仍把 `rem_signed` 送进公共分解，导致日历记录与时间轴反复转换。

**替换后骨架**：

```moonbit
priv enum DiffAxis { EpochNs, CalendarYMD, LocalDateTime }

priv struct TMDiffParts {
  ymwd : Array[Double]     // 仅年月日周；绝不从固定比例反推
  time_ns : String         // 精确余量
  axis : DiffAxis
}

fn tm_decompose_time_only(q_smallest, largest_rank, smallest_rank, sign) -> Array[Double] {
  if largest_rank <= 3 { return tm_decompose_calendar_record_only(...) }
  tm_decompose(q_smallest, largest_rank, smallest_rank, sign)
}

fn tm_difference(...) {
  ...
  if lr <= 1 {
    ...
    let parts = { ymwd: basic_or_folded, time_ns: rem_signed, axis: CalendarYMD }
    if sr <= 1 { return Ok(tm_make_duration(tm_calendar_nudge_record(parts, ...))) }
    let time_fields = tm_decompose_time_only(rem_signed, if lr == 1 { 3 } else { 3 }, sr, mode, inc)
    return Ok(tm_make_duration(tm_merge_calendar_time(parts.ymwd, time_fields)))
  }
  let diff = ...
  Ok(tm_make_duration(tm_decompose_time_only(diff, lr, sr, mode, inc)))
}
```

P3 要保留 `tm_decompose` 对纯时间入口的现有行为；新增的“日历记录保护”只在 `largest_rank <= 3 && smallest_rank <= 3` 且调用方明确传入 `ymwd` 时启用。这样不会影响 `Instant`、PlainTime 与 hour 以下的成熟路径，也让 R64 increment 真值表继续由已解析 `lr/sr/inc` 决策。

**预计转绿**：约 28 条直接覆盖预测；主要修复“已有日历记录被分解覆盖”、weeks/days 边界与负号对称性，与 P1/P2 高度重叠。

**≥6 个精确验收 ID**：
- `full-gap: test/built-ins/Temporal/Duration/prototype/round/balances-up-to-weeks.js [default]`
- `full-gap: test/built-ins/Temporal/Duration/prototype/round/balances-up-to-weeks.js [strict]`
- `full-gap: test/built-ins/Temporal/PlainDateTime/prototype/since/does-not-include-higher-units-than-necessary.js [default]`
- `full-gap: test/built-ins/Temporal/PlainDateTime/prototype/until/does-not-include-higher-units-than-necessary.js [strict]`
- `full-gap: test/built-ins/Temporal/PlainYearMonth/prototype/since/roundingmode-halfEven.js [default]`
- `full-gap: test/built-ins/Temporal/ZonedDateTime/prototype/since/does-not-include-higher-units-than-necessary.js [strict]`
- `full-gap: test/built-ins/Temporal/PlainTime/prototype/since/roundingmode-trunc.js [default]`

**禁改点**：不得让年月由 ns 反推；不得修改公开字段类型；不得修改 `tm_check_increment_value`/已落地 increment 真值表；不得改动 options 读取顺序；不得把 `tm_decompose` 全部改成记录型而导致纯时间路径回归。

**独立回滚触发**：① `Instant`/PlainTime 的 roundingMode 新红；② `balances-up-to-weeks` 的真值表被破坏；③ Duration 十字段出现非 Number；④ 负 duration 的共享符号被破坏；⑤ 任一 `precision-exact` 由绿转红。

## 六、100 条最大族红例逐条审计：98 条落在这三个补丁上，但不是 98 条净收益

本报告实际逐条审计了 100 条唯一源文件（等价 200 条 default/strict CI 模式；分类表为默认模式代表）。分类规则以测试源码断言为准，而不是目录命中：若源码需要命名 IANA 区或过渡数据，归“必须留红”；若首个阻塞是 range/add、options Get 或解析文法，归“需后续轴契约批”；只有明确验证 roundingMode、exact multiple、relative date balance、end-of-month 等纯轴语义的才归“本轮补丁可直接解决”。

![100条最大族红例分类](/data/workspace/dr:r15_ids/r44/R71_100_case_triage.png)

*图 1：100 条唯一红例源码审计中，98 条首个阻塞前提属于本轮纯函数轴内核，2 条属于范围/加法层；若按 CI default+strict，三分类为 196/4/0（另有命名区用例未进入本定向 100，不计入伪造绿）。数据来源：CI 50075562652 与 test262 `e6c3a01` 源码逐条审计。*

| 分类 | 唯一源文件 | CI模式推算 | 处置 |
|---|---:|---:|---|
| 本轮 2–3 补丁可直接解决 | 98 | 196 | P1/P2/P3 合批验收；重叠严重，不能当净转绿 |
| 需后续轴契约批 | 2 | 4 | PlainYearMonth add/subtract end-of-month-out-of-range |
| 必须留红 | 0（本定向集） | 0（本定向集） | 全量中的 TZDB/过渡族另列，不得自然“名义转绿” |

本轮 100 条样本当前失败文本均为 `THROW:Test262Error`，不是 RangeError/TypeError/OK-mismatch；这说明 CI 汇总只暴露顶层 Test262Error，不能仅靠 `actual` 文本区分九模式断言失败。真正的分类依据是测试源码中的承重断言与执行路径。完整逐条表：[100 条分类 TSV](/data/workspace/dr:r15_ids/r44/R71_60plus_classification.tsv)；JSON：[100 条分类 JSON](/data/workspace/dr:r15_ids/r44/R71_60plus_classification.json)。

**20+ 个代表 case id 与失败文本类型**：

1. `Duration/prototype/round/end-of-month-round-up.js [default]` — THROW:Test262Error；P11M ceil 应保持 11M。
2. `Duration/prototype/round/exact-multiple-of-larger-unit-plaindate.js [default]` — THROW:Test262Error；精确上界 progress=1。
3. `Duration/prototype/round/relativeto-balances-up-differently-depending-on-relative-date.js [strict]` — THROW:Test262Error；四锚点 40 天。
4. `Duration/prototype/round/case-where-relativeto-affects-rounding-mode-half-even.js [default]` — THROW:Test262Error；候选计数奇偶。
5. `Duration/prototype/round/roundingmode-ceil.js [default]` — THROW:Test262Error；真实边界方向。
6. `Duration/prototype/round/roundingmode-floor.js [strict]` — THROW:Test262Error。
7. `Duration/prototype/round/roundingmode-expand.js [default]` — THROW:Test262Error。
8. `Duration/prototype/round/roundingmode-trunc.js [strict]` — THROW:Test262Error。
9. `Duration/prototype/round/roundingmode-halfCeil.js [default]` — THROW:Test262Error。
10. `Duration/prototype/round/roundingmode-halfFloor.js [strict]` — THROW:Test262Error。
11. `Duration/prototype/round/roundingmode-halfTrunc.js [default]` — THROW:Test262Error。
12. `PlainDateTime/prototype/since/roundingmode-halfEven.js [default]` — THROW:Test262Error。
13. `PlainDateTime/prototype/until/roundingmode-halfExpand.js [strict]` — THROW:Test262Error。
14. `PlainTime/prototype/since/roundingmode-halfCeil.js [default]` — THROW:Test262Error。
15. `PlainTime/prototype/until/roundingmode-trunc.js [strict]` — THROW:Test262Error。
16. `PlainYearMonth/prototype/since/roundingmode-floor.js [default]` — THROW:Test262Error。
17. `PlainYearMonth/prototype/until/roundingmode-halfEven.js [strict]` — THROW:Test262Error。
18. `Instant/prototype/since/roundingmode-undefined.js [default]` — THROW:Test262Error；默认 halfExpand。
19. `Instant/prototype/until/roundingmode-wrong-type.js [strict]` — THROW:Test262Error；需确认是选项层还是轴层串联，不承诺。
20. `ZonedDateTime/prototype/round/roundingmode-ceil.js [default]` — THROW:Test262Error；仅 UTC/固定偏移子集可纳预测。
21. `ZonedDateTime/prototype/since/roundingmode-halfEven.js [strict]` — THROW:Test262Error。
22. `ZonedDateTime/prototype/since/exact-multiple-of-larger-unit.js [default]` — THROW:Test262Error。
23. `PlainYearMonth/prototype/add/end-of-month-out-of-range.js [default]` — THROW:Test262Error；**后续范围/加法层**。
24. `PlainYearMonth/prototype/subtract/end-of-month-out-of-range.js [strict]` — THROW:Test262Error；**后续范围/加法层**。

![三补丁直接覆盖预测](/data/workspace/r15_ids/r44/R71_patch_coverage.png)

*图 2：P1/P2/P3 的直接覆盖预测高度重叠，因此 190+80+28 不得相加；合批净转绿仍以 298 条工作集和 280–310 条预测区间为准。数据来源：R70 目标契约与本轮 100 条逐条审计。*

## 七、一起应用后的本地验收命令与可提交充要条件

建议在 `/data/workspace/js.mb` 按以下顺序执行；任何一步失败就停在对应 commit，不继续叠补丁：

```text
git status --short                        # 仅预期三个源码文件；测试/harness必须零改动
moon fmt
moon check                                # 零 warning、零类型错误
moon test                                 # 基线 2843；不得减少用例或放宽断言

# 1) P1 纯 Nudge：先跑最敏感的九模式与精确上界
tools/t262/run_ids.py --ids R71_P1_ids.txt --mode both
# 2) P2 记录通道：跑日历 round/total 与固定偏移/UTC ZDT
tools/t262/run_ids.py --ids R71_P2_ids.txt --mode both
# 3) P3 Difference：跑 since/until、PlainTime/Instant、weeks/days
tools/t262/run_ids.py --ids R71_P3_ids.txt --mode both
# 4) 护栏：R64/R69 已落地真值表与全 Temporal
tools/t262/run_ids.py --prefix test/built-ins/Temporal/Duration/prototype/round --mode both
tools/t262/run_ids.py --prefix test/built-ins/Temporal/Duration/prototype/total --mode both
tools/t262/run_ids.py --prefix test/built-ins/Temporal/PlainDateTime/prototype --mode both
tools/t262/run_ids.py --prefix test/built-ins/Temporal/PlainTime/prototype --mode both
tools/t262/run_ids.py --prefix test/built-ins/Temporal/PlainYearMonth/prototype --mode both
tools/t262/run_ids.py --prefix test/built-ins/Temporal/Instant/prototype --mode both
tools/t262/run_ids.py --prefix test/built-ins/Temporal/ZonedDateTime/prototype --mode both

# 5) 全量同口径对拍，分母固定
tools/t262/run_full.py --cases tools/t262/full_suite.json.gz --index tools/t262/full_index.json.gz
python3 tools/t262/diff_failures.py \
  --baseline tools/t262/ci_failures_50075562652.json.gz \
  --current <new_full_report>.json.gz \
  --denominator 89403
```

如果仓库当前没有上述 runner 的具体脚本名，应以仓库真实入口为准；这里固定的是**命令语义与顺序**，不新增测试支持文件。禁止用临时手写 JS 特例替代 Test262。

净转绿差集口径必须写死：

```text
target = R70 298 条已冻结 ID（default/strict 各一条）
green      = baseline_failures ∩ current_pass
regress    = baseline_pass ∩ current_fail
patch_green= green ∩ target
net_i002   = |Temporal_fail ∩ current_pass| − |Temporal_pass ∩ current_fail|
P1/P2/P3重叠 = 分别统计，不从 190+80+28 直接求和
```

**可提交的充要条件**是：`regress = ∅`；298 条目标集中净转绿落在 280–310 的预测区间或每条偏离都有源码级解释；`moon check` 零 warning、`moon test` 全绿；没有修改测试/harness/runner/skip；分母仍为 89,403；公开 Duration 十字段 typeof 仍为 number；options 每键一次 Get 的观察日志不变；UTC/固定偏移无新红；命名区 DST 未被伪装成结果；三个 commit 的回滚边界各自可独立 revert。只要出现任一新红、第二次 observable Get、把年月乘固定天数、或修改测试中的任一项，就不能提交。

## 八、必须留红的 8 条能力族

以下 8 项不是“低优先级”，而是无 tzdb、零第三方依赖下的能力边界。它们仍占 89,403 分母，不 skip、不 xfail、不缩集，也不得因为本地时区碰巧与预期相同而伪造绿：

1. `ZonedDateTime.prototype.getTimeZoneTransition` 的真实 previous/next 过渡；参数类型校验可正确，但行为结果不能凭空推导。
2. 命名区 DST 下 `since/until` 的 day/week 差；本地日不是固定 86,400 秒。
3. 命名区 DST 下 `round(day)`；必须比较真实 startOfDay/nextStartOfDay。
4. 命名区 `add/subtract` 跨 offset transition；日期加法与精确时间加法不等价。
5. 命名区 skipped/repeated 本地时间与 `compatible/earlier/later/reject`；需要真实过渡规则。
6. `America/New_York`、`Europe/London` 等命名区的本地午夜、gap、歧义与字符串往返。
7. `offset-does-not-match-iana-time-zone` 一类需要验证 offset 是否符合命名区历史的用例。
8. 未知/不支持时区标识符的差异；不得静默映射为 UTC，应区分 ISO 文法错误与 NEEDS_TZDB 能力不足。

UTC 与 `+05:30` 等固定偏移不属于这 8 项：它们没有未知政治时区规则，可在纯函数层完整支持。留红是“如实报告失败/能力不足”，不是主动制造错误答案。

## 九、最终判断

R71 的最小可执行单位已经收敛：P1 先让 Nudge 在 DecimalString 窗口上做九模式判定；P2 再把窗口边界直接作为 Difference/total 的日历记录；P3 最后阻止 Difference 与 decompose 把年月周从 ns 反推。三个补丁共享一个新内部记录，但不改变公开对象布局，不需要 `_durdec`，不碰 tzdb 和 options 读取。最需要警惕的不是“少修一个模式”，而是为了快速转绿继续保留 Nudge 精确、出口折天的混合结构——那会把 P1 的收益在 `:331-336` 重新抹掉。合批后可以提交，但只有全量差集中 `regress=∅` 且 8 类 TZDB 能力仍如实留红时，280–310 条的预测才具备可信度。

## 引用来源

[1] /data/workspace/js.mb/docs/M7-R70-target-contract.md
> “真正可由一个纯函数内核一次整层落地、保守预测可转绿的是 298 条（宽口径的 69.9%）。预测区间取 280–310 条，不是承诺。”

[2] /data/workspace/js.mb/src/core/ch28_temporal_relative.mbt
> “let r = tm_dec_number(tm_dec_sub(end_ns, lo))”

[3] /data/workspace/js.mb/src/core/ch28_temporal_relative.mbt
> “let (whole_days, rem_d) = tm_dec_div_small(eff_ns, 86400000000000.0)”

[4] /data/workspace/js.mb/src/core/ch28_temporal_duration.mbt
> “if unit_ns < 0.0 || unit_ns < smallest_ns { ... continue }”

[5] /data/workspace/r15_ids/r44/R64_axis_contract.md
> “先选轴（EPOCH_NS / LOCAL_DATETIME / CALENDAR_YMD），再在轴内舍入，最后才把结果平衡到 largestUnit”

[6] /data/workspace/js.mb/docs/M7-R68-next-batch-contract.md
> “增量校验只解释已读取的 largest，不读取 options；total 出口只承诺纯时间精确商的一次 Number 投影”

[7] /data/workspace/js.mb/docs/M7-R66-contract-corrections.md
> “正确说法是 auto/default 解析结果不得因 increment 规则被人为下压；但显式更粗 largest 与 inc≠1 的组合必须拒绝”

[8] /data/workspace/js.mb/docs/M7-R69-landing-skeleton.md
> “判定落在解析后的 lr/sr/inc”

[9] /data/workspace/js.mb/tools/t262/ci_failures_50075562652.json.gz
> `"total_cases": 89403, "passed": 74379, "failures": 15024, "pass_rate": 83.2`

[10] /data/workspace/dr:r15_ids/r44/R71_60plus_classification.tsv
> “本轮 100 条唯一红例的逐条分类；direct=98，later_axis=2。”

[11] https://tc39.es/proposal-temporal/docs/balancing.html
> “relativeTo is required when balancing to or from weeks, months, or years.”

[12] https://developer.mozilla.org/docs/Web/JavaScript/Reference/Global_Objects/Temporal/Duration/round
> “If largestUnit is 'auto', then '24 hours 90 minutes' becomes '25 hours 30 minutes'.”
