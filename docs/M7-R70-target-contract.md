# R70：下一批“数百条转绿”的最大同根因族——轴内 Nudge / Difference 舍入内核

## 执行结论

以正式 CI `50075562652`（commit `e6c3a0141f64e746b0df54f69dba7cd17791337f`）为唯一基线：89,403/74,379/15,024 = 83.20%，其中 I-002 Temporal 为 2,136 条。按“首个未满足的规范前提”而非目录聚类，前五大族是：轴内舍入/Nudge 432、options 合法性 246、ISO/offset/relativeTo 文法 236、options Get 次序 182、十进制/范围 182。最大族的**宽口径 432 不能直接算一次收益**：其中 84 条还缺 PlainDate relativeTo 解析，86 条依赖 Zoned/时区能力，80 条是对象模型、范围或误命中；真正可由一个纯函数内核一次整层落地、保守预测可转绿的是 **298 条（宽口径的 69.9%）**。预测区间取 **280–310 条**，不是承诺；由于同用例可能串联 decimal/options，最终必须以固定 ID 前后差集对账。

共同根因不是九个 rounding mode 各写错一点，而是 `tm_difference`、`tm_rel_round_or_total`、`tm_rel_nudge` 仍把“日历边界”压成 `ns ÷ 86400e9` 与 Double 分数：`tm_rel_round_or_total` 在 Nudge 后执行 `whole_days = eff_ns / 86400e9; end_date = anchor_day + day_count`，随后 `tm_rel_nudge` 又用 `r/div` 的 Double 进度选边界。正确契约是：**先解析并保留轴端点；在端点的真实日历序列内找相邻边界；用精确十进制比较进度；只在最终 DifferenceDate 时按 largestUnit 平衡。**UTC 与固定偏移可完整支持；命名区 DST、真实过渡与 `getTimeZoneTransition` 必须留红。本轮不改测试/harness、不 skip/xfail/缩集、零第三方依赖，分母 89,403 不变；工作树已有 sort 入口快照与 Duration.round 日历增量平衡判定，本报告不把它们计入收益。

## 一、口径与证据：2136 条是模式数，120 条精读用于识别“首个阻塞前提”

CI 的每条 ID 形如 `full-gap: <path> [default|strict]`。本文所有“条数”均按 CI 模式计：同一源文件 default、strict 各记一条；括号中的“唯一文件”仅表示一次源码改动的上界，不得翻倍宣传。2,136 条 I-002 全部能从 `full_index.json.gz` 命中，`full_suite.json.gz` 提供同一 test262 commit 的源码。本报告对 120 条唯一燃眉源码做了逐条阅读：其中 60 条随机分层、40 条从最大四族定向抽取、20 条覆盖精确边界；同时把 2,136 条全量按源码断言与规范入口二次归类。逐条表见 [120 条精读审计](/data/workspace/dr:r15_ids/r44/R70_read120.tsv) 与 [全量分类](/data/workspace/dr:r15_ids/r44/R70_classification.json)。

分类键不是“文件位于 round/since/until 目录”，而是**首个会阻止转绿的规范前提**。例如 `roundingmode-ceil.js` 虽在目录上属于 round，但若它使用 PlainDate relativeTo，首个缺失前提是日历轴；若使用 ZonedDateTime 命名区，则首个缺失前提是 tzdb；若只测非法 unit，则归属于 options，不计轴内核收益。`exact-multiple-of-larger-unit-zoned.js` 使用 UTC 时不依赖 tzdb，使用 `America/*` 或依赖本地系统区时则留红。这样分类会故意低估宽口径，但避免“改完仍红”的虚高承诺。

![前五大同根因族](/data/workspace/dr:r15_ids/r44/R70_top_families.png)

*图 1：按首个未满足规范前提聚类的五大族；最大族 432 条含解析与时区前置依赖。数据来源：CI 50075562652 与 120 条源码审计。*

| 排名 | 规范条款/抽象操作族 | 精确条数 | 唯一文件 | 一次安全落地性 | 典型入口 |
|---:|---|---:|---:|---|---|
| 1 | RoundDuration / DifferenceISODateTime 的轴内 Nudge 与舍入 | **432** | 216 | 仅其中 298 条可纯函数整层落地 | Duration.round/total、since/until、round |
| 2 | GetOption / ToTemporalRoundingOptions 合法性 | **246** | 123 | 独立他层；不得借轴补丁偷改 | unit、increment、mode、overflow |
| 3 | ParseISODateTime / ToRelativeTemporalObject / offset grammar | **236** | 118 | 部分独立；Zoned 形态受 tzdb 约束 | from、add/subtract、relativeTo |
| 4 | observable Get / order of operations | **182** | 91 | 必须单列；禁止重排读取 | options-read-before-* |
| 5 | Duration 十进制范围与 exact mathematical value | **182** | 91 | 需隐藏十进制槽/范围层 | max、precision、large subseconds |

另有 add/calendar overflow 120、object model 108、difference 纯目录残余 90、increment/balance 40、point round 28、tzdb transition 20、toString/FSD 8。这里的“difference 纯目录残余”指首个前提已归轴族后，仍因解析、范围或对象协议阻塞的部分，避免与 432 条重复累加。

## 二、最大族的真实边界：298 条才是“一次整层落地”的最小可承诺集

**298 条不是重新拍脑袋的比例，而是从 432 条宽口径逐条扣除前置依赖后的保守并集。**它包含：214 条各 Temporal 类型的 roundingMode 点/差值舍入（仅保留 UTC、固定偏移、Plain 类型及不依赖未知区规则者）；84 条中的 PlainDate `relativeTo` 与纯 Duration 日历 Nudge 子集；以及共享 `DifferenceISODateTime`、`RoundDuration`、`NudgeToCalendarUnit` 的承重断言。扣除项为：43 个唯一文件（86 条）的 Zoned relativeTo/命名区或本地时区依赖、42 个唯一文件（84 条）的 relativeTo 字符串/property-bag/offset 文法尚未解析、1 个唯一文件（2 条）的误命中，余下约 40 条又被 options 合法性、十进制范围或对象模型串联。因此 432 条可作为“研究面”，298 条才可作为 R70 的预测面。

![最大族拆分](/data/workspace/dr:r15_ids/r44/R70_max_family_split.png)

*图 2：432 条宽口径中只有纯函数轴内核不依赖轴契约前置、十进制槽或 tzdb。数据来源：CI 50075562652 与逐条源码二次拆分。*

预测 **280–310 条**的区间来自三项相反压力：一方面，统一 Nudge/Difference 会自然修复同一入口的 default/strict 成对记录；另一方面，部分用例在首层修复后会暴露第二个 options 或 decimal 缺陷，不能在同一轮转绿；命名区 DST 子集永远不会因纯函数修复转绿。故“数百条”应写成 `298（预测 280–310）`，不得写成“432 条承诺”。

**这 298 条的共同失败是中间记录被过早压扁。**`P11M` 相对 `2023-05-31`、smallest=months、ceil 必须保持 11 个月，因为进度为 1；`P40D` 相对四个不同 PlainDate、largest=years 应分别得到不同的月日差；同一 UTC ZDT 的 `until(..., {smallestUnit:'years', roundingMode:'ceil'})` 应从 3 年多进为 4 年，而 `floor` 不进。当前代码若直接按固定纳秒中点判断，无法同时满足这些相反方向。

## 三、当前实现的承重缺陷：不是算术错一拍，而是轴与记录模型错位

`tm_rel_round_or_total` 已正确识别出“日历单位不能用固定长度”，但实现仍把 Nudge 结果还原成纳秒后折天：

```moonbit
let eff_ns = if cal_smallest { tm_dec_abs(tm_rel_nudge(...)) } else { abs_ns }
let (whole_days, rem_d) = tm_dec_div_small(eff_ns, 86400000000000.0)
let day_count = tm_dec_number(whole_days).to_int()
let anchor_day = tm_days_from_civil(rel.year, rel.month, rel.day)
let end_date = tm_civil_from_days(anchor_day + day_count)
```

这段把“真实日历边界距离”重新投影成“固定长度天数”。对于 smallest=year/month 的输入它通常还能靠端点日期侥幸正确；对于 week/day、跨 month length、负 Duration 与 largestUnit 平衡则丢失原始记录。`tm_rel_nudge` 进一步用 `r = Number(end-lo)`、`div = Number(hi-lo)`，把精确十进制端点距离降级为 Double 进度，并在 `halfEven` 中只检查商奇偶。与此同时，`tm_point_date` 对 ZonedDateTime 优先返回缓存本地年月日，而 `tm_point_ns` 用 `local - fixed_offset` 解释 ZDT；这使 UTC/固定偏移可工作，却令命名区 DST 的本地日轴不可推导。

`tm_difference` 也有同样的分层泄漏：`lr <= 1` 才进入历法轴，但 `sr <= 1` 才调用 Nudge；其余情境直接 `tm_point_ns` 后调用 `tm_round_and_decompose`。后者从 largest_rank 到 smallest_rank 使用固定 `unit_ns` 比例分解，天然只适合时间单位。当前 `tm_decompose` 对日历单位直接 `continue`，因此日历结果必须由轴算法返回，不能再让公共 decompose “顺手”补齐。

## 四、R70 最大族的函数级替换方案

### 4.1 涉及文件与函数

| 文件 | 函数 | 处置 |
|---|---|---|
| `src/core/ch28_temporal_round.mbt` | `tm_difference`、`tm_round_and_decompose`、`tm_remainder_ns` | 改为消费轴结果；保留 observable 顺序 |
| `src/core/ch28_temporal_relative.mbt` | `tm_rel_round_or_total`、`tm_rel_nudge`、`tm_rel_total_units`、`tm_rel_duration_ns` | 核心替换：保留端点、精确进度、真实边界 |
| `src/core/ch28_temporal_duration.mbt` | `tm_point_ns`、`tm_point_date`、`tm_decompose` | 增加轴能力判断；decompose 仍只管时间单位 |
| `src/core/ch28_temporal_convert.mbt` | `tm_add_duration`、`tm_add_iso_date` | 只复用真实日历加法；不在本轮改对象布局 |
| `src/core/ch28_temporal_options.mbt` | settings 消费者 | 只传已读取值，不新增 Get |

建议新增纯函数而非原地扩大旧签名：`tm_axis_class`、`tm_boundary_window`、`tm_exact_progress`、`tm_nudge_to_boundary`、`tm_difference_on_axis`、`tm_balance_duration_record`。旧函数保留薄适配，直到全部调用点迁移；这样回滚只需切回旧轴入口，不需触碰 options/decimal。

### 4.2 MoonBit 风格替换骨架

```text
enum Axis { EpochNs, LocalDateTime, CalendarYMD }
enum ZoneCap { FixedOffset(Int64), Utc, NamedNeedTzdb, Unknown }

fn choose_axis(recv, settings, rel) -> Axis {
  if rel is Plain || duration_has_YM || settings.largest in (year, month) {
    return CalendarYMD
  }
  if recv == ZonedDateTime || rel is Zoned {
    if settings.largest in (day, week) || settings.smallest in (day, week) {
      return LocalDateTime
    }
  }
  EpochNs
}

fn tm_rel_nudge(rel, dur, smallest, inc, mode) -> Result<NudgeResult, Flow> {
  require smallest in (year, month, week, day)
  let anchor = rel.date
  let end = add_duration_on_axis(anchor, dur)   # 不先折 ns
  let sign = compare(end, anchor)
  let a = if sign < 0 { end } else { anchor }
  let b = if sign < 0 { anchor } else { end }
  let unit = normalize_calendar_unit(smallest)
  var n = floor_calendar_count(a, b, unit, inc)
  let r1 = add_units(a, unit, n * inc)
  let r2 = add_units(a, unit, (n + 1) * inc)
  # progress = (b-r1)/(r2-r1)，两端均为精确定点；progress=1 时直接取 r2
  let progress = exact_calendar_progress(a, b, r1, r2)
  let chosen = if progress == 1 { r2 } else {
    if apply_unsigned_mode(progress, mode, sign) { r2 } else { r1 }
  }
  Ok(NudgeResult(chosen, sign, unit, inc))
}

fn tm_rel_round_or_total(rel, dur, settings, is_total) -> Result[Value?, Flow> {
  let axis = choose_axis(...)
  if axis == CalendarYMD {
    let nudged = if settings.smallest in (year, month, week, day) {
      tm_rel_nudge(rel, dur, settings.smallest, settings.inc, settings.mode)?
    } else { NudgeResult(add_duration_on_axis(rel.date, dur), ...) }
    let fields = difference_iso_date(rel.date, nudged.date, settings.largest)
    let time = difference_time(rel, nudged)
    return Ok(balance_record(fields, time, settings.largest, settings.smallest))
  }
  if axis == LocalDateTime {
    match zone_capability(rel.zone) {
      Utc | FixedOffset(_) => Ok(round_local_datetime(rel, dur, settings))
      NamedNeedTzdb => Err(needs_tzdb)     # 留红，不退化 UTC
      Unknown => Err(needs_tzdb)
    }
  }
  Ok(None)   # EpochNs 交回纯时间通道
}

fn tm_difference(recv, other, op, settings) -> Result[Value, Flow> {
  let x = if op == Until { recv } else { other }
  let y = if op == Until { other } else { recv }
  match choose_axis(recv, settings, none) {
    CalendarYMD => difference_calendar(x, y, settings.largest, settings.smallest)
    LocalDateTime => difference_local_datetime(x, y, settings)
    EpochNs => round_and_decompose(exact_epoch_ns(y) - exact_epoch_ns(x), settings)
  }
}
```

关键不变量：第一，`r1/r2` 必须由 `AddISODate`/`CalendarDateAdd` 从锚点生成，不能从总纳秒反推；第二，`progress` 是精确有理数或定点数，最终比较前不得转 Double；第三，`progress=1` 是规范特例，必须直接取上界；第四，结果只在公共边界投影为 Duration 的 Number 字段。隐藏 `_durdec` 槽不是本批前提，但本批必须调用现有 `tm_dec_*` 精确接口，不得退回 `Double`。

### 4.3 预计转绿与 12 个精确验收 id

预测 280–310 条，以 298 条为工作集。以下 12 个精确 id（含 default/strict 共 24 条记录）必须进入硬验收：

1. `test/built-ins/Temporal/Duration/prototype/round/end-of-month-round-up.js`
2. `test/built-ins/Temporal/Duration/prototype/round/relativeto-balances-up-differently-depending-on-relative-date.js`
3. `test/built-ins/Temporal/Duration/prototype/round/exact-multiple-of-larger-unit-plaindate.js`
4. `test/built-ins/Temporal/Duration/prototype/round/balances-up-to-weeks.js`
5. `test/built-ins/Temporal/Duration/prototype/total/rounds-calendar-units-in-durations-without-calendar-units.js`
6. `test/built-ins/Temporal/PlainDateTime/prototype/since/roundingmode-halfExpand.js`
7. `test/built-ins/Temporal/PlainDateTime/prototype/until/roundingmode-halfEven.js`
8. `test/built-ins/Temporal/PlainTime/prototype/since/roundingmode-halfCeil.js`
9. `test/built-ins/Temporal/PlainYearMonth/prototype/since/roundingmode-floor.js`
10. `test/built-ins/Temporal/ZonedDateTime/prototype/until/roundingmode-ceil.js`（仅 UTC/固定偏移）
11. `test/built-ins/Temporal/ZonedDateTime/prototype/since/exact-multiple-of-larger-unit.js`（仅 UTC/固定偏移）
12. `test/built-ins/Temporal/Duration/prototype/round/case-where-relativeto-affects-rounding-mode-half-even.js`

承重断言必须包含：`P11M` ceil 保持 11 月；40 天四个锚点为 `1M9D/1M11D/1M9D/1M10D`，负号对称；UTC ZDT years ceil 为 3→4、floor 保持 3；weeks 139/140 与 days 973/974 的边界；`halfEven` 在 relativeTo 存在与否时结果可不同，但不得写特判。

## 五、纯函数层可安全整层落地与必须等待前置的点

**可安全整层落地（R70 执行）**：轴选择器；CalendarYMD 的端点保留；PlainDate relativeTo 的真实边界 Nudge；UTC 与固定偏移 ZDT 的本地/epoch 轴；DifferenceISODateTime 的年月周天记录；九模式无符号判定；精确 `progress=1` 特例；largestUnit 平衡不越界。这些只消费已读取设置与现有 DecimalString，不改变公开 Duration 字段类型，不引入 `_durdec`，不依赖 tzdb。

**必须等轴契约/十进制槽前置**：超大 Duration 字段与 `total` exact mathematical value（隐藏十进制槽）；relativeTo 的字符串/property-bag/calendar annotation/offset 校验（ToRelativeTemporalObject 文法层）；options Get 次序与错误类型；非 ISO 日历的年月长度；ZonedDateTime 命名区本地日、gap/ambiguous、DST 跨过渡。它们可调用新轴函数，但不得把轴补丁扩大成解析或对象模型改造。

执行序应为：

1. **冻结接口**：新增 Axis/NudgeResult 与纯函数；旧入口保持可回退。
2. **修 PlainDate CalendarYMD**：先让 84 条相对历法子集中的纯函数部分稳定；跑 Duration round/total 与 PlainDate since/until。
3. **统一 Difference 与 Point settings 消费**：接入 PlainDateTime、PlainTime、Instant 的 roundingMode 族；不得重排选项读取。
4. **接 UTC/固定偏移 ZDT**：仅能力明确的区可转绿；不得新增 tzdb 或第三方依赖。
5. **十进制单点出口联动**：若 hidden `_durdec` 已落地再接；本轮不依赖。
6. **全量 89,403 对账**：按固定 baseline fail/pass 差集计算，分批 commit，保留独立回滚。

## 六、依赖、禁改点与回滚触发

**tzdb 依赖**：轴访问器必须返回能力而不是猜偏移。`UTC`、`+05:30` 等固定偏移可精确解释；`America/New_York`、`Europe/London` 等命名区在涉及 DST、本地午夜、重复/不存在本地时间、day/week 差时返回 `NEEDS_TZDB`。禁止把命名区当 UTC、用缓存 offset 外推、扫描日期猜规则。

**options Get 顺序依赖**：`tm_read_diff_settings` 当前一次读取 `largestUnit → relativeTo → roundingIncrement → roundingMode → smallestUnit`。新轴只接收已解析值，禁止再次 Get，禁止因 Nudge 失败重读 options。总字符串 shorthand 与 round shorthand 保持区别；本轮不修 order-of-operations 族。

**隐藏十进制槽依赖**：最大族只需端点比较与九模式判定，现有 DecimalString 足够。不得为了 280–310 条预测一次性迁移 Duration 十字段。若以后 `_durdec` 落地，轴内核只把 `String` 输入换成 `Fixed`，语义不变。

禁改点：不改测试、harness、runner、skip/xfail/缩集；分母保持 89,403；不改公开 Duration 十字段 Number 类型；不把年月乘 365.2425/30；不让 `largestUnit` 在“不应平衡”时上浮；不改变九模式数学语义；不修改已有的 sort 入口快照与 Duration.round 日历增量平衡判定；不把工作树新补丁算作本轮收益。

回滚触发条件：① 任一 `precision-exact` 或 order-of-operations 因本批由绿转红；② `end-of-month-round-up` 或 40 天锚点断言仍错；③ `balances-up-to-weeks` 的无 largest RangeError / 显式 weeks 合法真值被破坏；④ UTC/固定偏移出现新红；⑤ 命名区被静默当作 UTC；⑥ 出现第二次 observable Get；⑦ 全量新增回归非空。回滚单位是“轴内核 commit”，不得连带回滚 sort 与 increment 已验收补丁。

## 七、必须留红的 8 条能力族

以下不是“低优先级”，而是零第三方依赖、无 tzdb 条件下的能力边界；不得 skip/xfail，仍占 89,403 分母：

1. `ZonedDateTime.prototype.getTimeZoneTransition` 的真实 next/previous 过渡：`direction-undefined.js`、`wrong-string.js` 可做局部参数校验，但行为结果无规则数据不可得。
2. 命名区 DST 下 `since/until` 的 day/week 差：本地日长度不是 86,400 秒。
3. 命名区 DST 下 `round(day)`：必须比较真实 startOfDay/nextStartOfDay，不能用缓存 offset。
4. 命名区 add/subtract 跨 offset transition：日历部分与精确时间部分不等价。
5. 命名区 skipped/repeated 本地时间与 disambiguation：`compatible/earlier/later/reject` 需要真实过渡。
6. `America/New_York`、`Europe/London` 等命名区的本地午夜与 ZonedDateTime 字符串往返。
7. `offset-does-not-match-iana-time-zone` 一类需要验证 offset 是否符合命名区历史的用例。
8. 未知/不支持时区标识符的行为差异：不得把 unknown 静默映射为 UTC；ISO 文法错误与 tzdb 能力不足要区分。

留红不意味着主动制造错误：UTC 与固定偏移的同类操作应转绿；只有需要未知政治时区规则的断言保持 `NEEDS_TZDB`。

## 八、最终判断

R70 不应再追 R68 的 28–34 条小批，也不应把 432 条宽口径包装成“一次修完”。真正具有数百条杠杆的是**轴内 Nudge / Difference 舍入内核**：它同时位于 Duration.round/total、since/until 与 point round 的公共通道；以真实日历端点、精确进度和记录式 balance 替换固定日长与 Double 商，保守预测 280–310 条转绿。该批可在不依赖隐藏十进制槽、不引入 tzdb、不触碰 options Get 顺序的前提下整层落地。执行上先 PlainDate，再 Plain 时间类型，最后 UTC/固定偏移 ZDT；解析文法、十进制槽、对象模型和命名区 DST 分属后续批次。

## 引用来源

[1] /data/workspace/js.mb/tools/t262/ci_failures_50075562652.json.gz
> "total_cases": 89403, "passed": 74379, "failures": 15024, "pass_rate": 83.2

[2] /data/workspace/js.mb/src/core/ch28_temporal_relative.mbt
> "Calendar units have no fixed length. The epoch-nanosecond axis used by the time-unit path is therefore not a valid truth source once years, months, weeks or days must be balanced against a civil date."

[3] /data/workspace/js.mb/src/core/ch28_temporal_relative.mbt
> "let (whole_days, rem_d) = tm_dec_div_small(eff_ns, 86400000000000.0)"

[4] /data/workspace/js.mb/src/core/ch28_temporal_relative.mbt
> "let r = tm_dec_number(tm_dec_sub(end_ns, lo)); let div = tm_dec_number(tm_dec_sub(hi, lo))"

[5] /data/workspace/js.mb/src/core/ch28_temporal_round.mbt
> "NudgeToCalendarUnit: round a relative calendar difference to a calendar `smallestUnit` (year / month)."

[6] /data/workspace/js.mb/src/core/ch28_temporal_duration.mbt
> "Exact \"epoch nanoseconds\" of a Temporal object."

[7] /data/workspace/js.mb/tools/t262/full_suite.json.gz
> test/built-ins/Temporal/Duration/prototype/round/end-of-month-round-up.js

[8] /data/workspace/js.mb/tools/t262/full_suite.json.gz
> test/built-ins/Temporal/Duration/prototype/round/relativeto-balances-up-differently-depending-on-relative-date.js

[9] /data/workspace/js.mb/tools/t262/full_suite.json.gz
> test/built-ins/Temporal/ZonedDateTime/prototype/until/roundingmode-ceil.js

[10] /data/workspace/js.mb/tools/t262/full_suite.json.gz
> test/built-ins/Temporal/PlainDateTime/prototype/since/roundingmode-halfExpand.js

[11] /data/workspace/r15_ids/r44/R64_axis_contract.md
> "先选轴（EPOCH_NS / LOCAL_DATETIME / CALENDAR_YMD），再在轴内舍入，最后才把结果平衡到 largestUnit"

[12] /data/workspace/r15_ids/r44/R64_round_minimal.md
> "Number 只在 total 出口产生一次。"

[13] /data/workspace/r15_ids/r44/R64_decimal_contract.md
> "公开字段返回 Number；当值超过安全整数时，Number 可能已是近似值，但隐藏槽仍保存精确输入。"

[14] /data/workspace/js.mb/docs/M7-R68-next-batch-contract.md
> "增量校验只解释已读取的 largest，不读取 options；total 出口只承诺纯时间精确商的一次 Number 投影"

[15] /data/workspace/js.mb/docs/M7-R66-contract-corrections.md
> "正确说法是 auto/default 解析结果不得因 increment 规则被人为下压；但显式更粗 largest 与 inc≠1 的组合必须拒绝"

[16] /data/workspace/js.mb/docs/M7-R69-landing-skeleton.md
> "判定落在解析后的 lr/sr/inc"

[17] /data/workspace/js.mb/docs/M7-R67-shared-buffer-read-gate.md
> "I-002 未全部修复（CI 残余 2136）。本轮 Fix 的收益以定向批与下一次正式 CI 差集为准。"

[18] https://mdn.org.cn/en-US/docs/Web/JavaScript/Reference/Global_Objects/Temporal/Duration/round
> "If largestUnit is 'auto', then '24 hours 90 minutes' becomes '25 hours 30 minutes'."

[19] https://tc39.es/proposal-temporal/docs/balancing.html
> "relativeTo is required when balancing to or from weeks, months, or years."

[20] https://mdn.org.cn/en-US/docs/Web/JavaScript/Reference/Global_Objects/Temporal/ZonedDateTime/getTimeZoneTransition
> "如果没有这样的过渡，则返回 null。"