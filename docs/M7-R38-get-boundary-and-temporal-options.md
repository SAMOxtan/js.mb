# R38 — 定序 GetOption 与全域 [[Get]] 边界

基线 `49472340301`：66,979 / 89,403 = **74.92%**，22,424 失败。
本轮两路杠杆：I-002 的 A1 Temporal options 层（3,418 条），
以及一条此前完全没被识别的横切根因——**内部 helper 用
`get_value_prop` 快读用户可观测属性，不触发 accessor getter**。

## 1. 深度研究与一次结论纠偏

三路并行：① I-002 选项层条款穿透；② 该修复的回归边界审计；
③ 全域 50 处 `get_value_prop(` 的 [[Get]] 边界审计
（`docs/RESEARCH-R39-get-boundary.md`，编号沿用研究材料，不表示轮次）。

**纠偏**：此前研究曾给出「非字符串选项值应直接抛 TypeError」。
对照官方 `harness/temporalHelpers.js` 的
`checkStringOptionWrongType` 后确认这是错的：null / Boolean /
Number / BigInt / 普通对象经 ToString 变成非法枚举串 → **RangeError**，
只有 Symbol → TypeError，且对象只读 `toString`、不碰 `valueOf`。
现仓库 `tm_opt_str_check` 的 Symbol 分支本就正确，改错了会打红整族。
这条纠偏直接决定了本轮实现形态：**不是加类型守卫，而是补读取顺序与枚举键**。

## 2. 单一算法层：定序 GetOption

`src/core/ch28_temporal_options.mbt` 重写为条款对齐的一层：

- `tm_get_value(rt, v, key) -> Result[Value, Flow]`：委托
  `get_prop_accessor`（10.1.8），作为 Temporal 层与对象内部方法之间
  **唯一**的可观测读取边界。
- `tm_opt_read` 实现 13.43 GetOption：读一次、ToString、查
  `tm_option_valid` 枚举表，Symbol 先 TypeError、其余非法值 RangeError。
  枚举表补齐 `disambiguation`（compatible/earlier/later/reject）、
  `offset`（prefer/use/ignore/reject）、`calendarName`、
  `timeZoneName`、`fractionalSecondDigits`。
- `tm_options_check` 改为**按方法签名表驱动的键序**：
  `since`/`until`/`difference` → largestUnit, roundingIncrement,
  roundingMode, smallestUnit；`round` 加 relativeTo；
  `from` → overflow；`compare` → relativeTo。
  `roundingIncrement` 走 ToNumber 的独立转换入口，保证 abrupt `valueOf`
  在官方 fixture 期望的位置抛出。
- `tm_to_string_order(cname)` 给出四类 toString 的官方键序
  （Duration；ZonedDateTime；Instant；PlainDateTime/PlainDate/
  PlainYearMonth/PlainMonthDay），`tm_to_string_settings` 由同一张表
  驱动，不再 smallestUnit 抢跑、不再用裸 `get_value_prop` 读
  `fractionalSecondDigits`。
- `tm_calendar_annotation` 补齐 28.x 的 calendarName 输出：
  `always` → `[u-ca=iso8601]`、`critical` → `[!u-ca=iso8601]`，
  PlainYearMonth 追加 referenceISODay `-01`，ZonedDateTime 的注解
  并入时区方括号。`tm_point_string_base` 落在 dispatch/format 层，
  round 层不持有对象状态。

`ch28_temporal_convert.mbt` 的 `tm_bag_value` 改为 Result 形态并经
`tm_get_value`，`ch28_temporal_round.mbt` 的 12 处 `tm_opt_string`
全部改为 ToString 且传播 abrupt completion。

## 3. 全域 [[Get]] 边界（第二杠杆）

`src/core/value.mbt` 新增 `get_value_slot`（= `get_prop_accessor`），
仅用于 ecma262 明文写 `? Get(O, P)` 的位置。按研究材料的三分类，
50 处调用中 27 处 A 类、16 处 B 类（内部槽）、7 处 C 类（描述符）。
本轮落地 9 个低危改造点：

| 点 | 位置 | 条款意图 |
| --- | --- | --- |
| T1 | `c23_to_list`（ch23_indexed） | 7.3.19 CreateListFromArrayLike，abrupt Get 立刻中断 |
| T2 | `Object.assign` 源读（ch20） | 20.1.2.1 `? Get(from, nextKey)` |
| T3 | `Object.values` / `entries`（ch20） | Enumerator 的 `? Get(O, key)` |
| T5 | `ch20_to_string_tag`（ch20） | @@toStringTag 经 [[Get]] |
| T6 | `Error.prototype.toString`（ch20） | name / message 经 [[Get]] |
| T7 | `String.raw`（ch22_text） | raw / length / 下标三处同族 |
| T8 | `Date.prototype.toJSON`（ch21） | 读 toISOString 再 Invoke |
| T9 | `Reflect.get`（native_dispatch） | `? target.[[Get]](key, receiver)` |
| T10a | `JSON.stringify` 的 toJSON（ch25） | 序列化前的 `? Get(value, "toJSON")` |

**禁改 14 处**（写进代码注释与本报告防回归）：`ch20_own_desc`、
`ch20_define_prop` 两处、Proxy 描述符 enumerable、`instance_of`、
class extends 的 prototype 读、CreateListFromArrayLike 的 Arguments
读、`Reflect.construct` 的 `newTarget.prototype`、
`c23_object_arg_len_too_large`、`String.prototype.search` 的 .index、
`Object.keys`。其中 `Reflect.construct` 与 class extends 两处与仓库
已记录的 `throw-type-error-before-custom-proto-access.js` 事故直接对撞。

### 撤回记录（硬红线）

T4（迭代器协议：`iter_get` / `iter_step` / `iter_close`、
`ch20_collect_iterable` 两处、`call_iterator_method`、
`toLocaleString` 的 toString 读，共 7 处）曾一并改为
`get_value_slot`，实测在
`Iterator/prototype/toArray/get-next-method-only-once.js` 与
`Iterator/prototype/every/get-next-method-only-once.js` 触发
wasm-gc heap OOM（`Ineffective mark-compacts near heap limit`），
`moon test` debug 与 release 批次均 SIGTRAP。按「绝不带病交付」
**整组撤回**，回滚后 `moon test` 2842/2842 且全域验证批不再 OOM。
这 7 处属 `get_prop_accessor` 在迭代器自举路径上的递归/内存问题，
留作 R39 独立议题，本轮不计入成果、不降低零回归门槛。

## 4. 验证（本地，CI 复核前）

- `moon fmt --check` / `moon check` 0 warning；`moon test` 2842/2842
- 三门禁（verify_charter / p2/verify / verify_async_shim）全绿
- `triage.py --neg-watch`：真实新增假拒 **0**
- I-002 定向批 3,418 条：**110 转绿 / 0 新增失败**
- 读取边界定向批 1,084 条：**38 转绿 / 0 新增失败**
- 全域对拍 6,400 条（4,000 条分层失败抽样 + 2,400 条绿灯哨兵，
  分 4 批）：抽样失败 19 转绿、绿灯哨兵 **0 变红**、
  **真实新增回归 0**
- 未改测试文件、harness、420 s 超时、排除项与分母

两个定向集互不重叠，本地预测 CI 净增 **≥148 条**。

## 5. 方法论

- 本轮最大的杠杆不是「又补一个 API」，而是发现
  `get_prop`（数据槽快读）与 `get_prop_accessor`（10.1.8 [[Get]]）
  的分界线从未在内置层系统执行。一次性建立边界 + 枚举表 + 键序表，
  比逐例打补丁高一个数量级。
- 三路研究里有一路专门做「回归边界审计」，先划出 14 处禁改点
  再动手，因此 25 处改动没有出现 R34–R36 那种装一层暴露邻层的复发。
- OOM 组整组撤回而非局部调参：验证工具自身失败时，
  「无结果」不能被统计成「全绿」（上一轮曾出现过这种误读）。

## 6. CI 复核 `49481381395` 与 12 条复发收口

**67,133 / 89,403 = 75.09%**，249/249 批、`integrity: []`、
`excluded_batches: 0`、分母完整、ORPHANS 0、wall 594.4 s。
分项：language 13,814/20,428、built-ins 27,668/42,593、
annexB 645/1,376、harness 168/168（净 +154 全在 built-ins）。
`close_issue.py` 相对 `ci_failures_49472340301.json.gz`：
**166 转绿 / 12 新失败**（I-002 −110、I-008 −24、I-016 −24、
I-010 −4、I-014 −4；I-002 `new` 4、I-008 `new` 8）。

按章程 Step 2 ①「复发最优先」，12 条收敛为三组同层根因：

1. **ZonedDateTime.toString 的 offset 语法**（2 条）：
   `tm_option_valid` 把 `offset` 只按 from/with 的
   prefer/use/ignore/reject 校验，而
   `TemporalZonedDateTimeString` 的 GetTemporalShowOffsetOption
   只接受 `auto`/`never`。加 `for_to_string` 上下文参数，
   `tm_to_string_settings` 传 true、选项层传 false。
2. **from 的 ISO 字符串解析顺序**（2 条）：
   `observable-get-overflow-argument-string-invalid.js` 要求
   字符串参数解析先于 overflow 的 [[Get]]，否则 getter 被误触发。
   `from` 对 VStr 第一参数改为先 `tm_to_temporal` 再
   `tm_options_check`；property bag 维持原顺序，保住
   `from/overflow-invalid-string.js`。
3. **TypedArray.prototype.set 的 TA 源**（8 条）：
   规范用内部 [[ArrayLength]]/元素槽，不读 `Get(src,"length")`。
   T1 把 `c23_to_list` 改成 [[Get]] 后，TA 源也被读到了
   投毒的 `length` getter。在 `set` 分支按 `is_ta_kind` 取内部
   `elems`，仅 array-like 源走 `c23_to_list`。

修后验证：12 条全绿、166 条转绿无回退、2,400 绿灯哨兵 0 变红、
6,400 条全域对拍相对新 CI 基线 0 真实新增回归；
`moon fmt/check` 0 warning、`moon test` 2842/2842、三门禁全绿。

**方法论**：这三组全是「建立 [[Get]] 边界后，原本被快读掩盖的
读取顺序/语法上下文错误浮出水面」，不是新缺陷。先修复发、
再谈转绿，是章程要求也是本轮唯一的收口顺序。

## 7. 终局（run `49484165365`）

**67,157 / 89,403 = 75.12%**，249/249 批、`integrity: []`、
`excluded_batches: 0`、分母完整、ORPHANS 0、wall 583.0 s。
分项：language 13,814/20,428、built-ins 27,692/42,593、
annexB 645/1,376、harness 168/168。

`close_issue.py` 相对 R37 基线 `ci_failures_49472340301.json.gz`：
**178 转绿 / 0 新失败**，19 个静态 ID 的 `new` 列全 0。
按 ID：I-002 −122、I-008 −24、I-016 −24、I-010 −4、I-014 −4。
相对中间 run `49481381395`：24 转绿 / 0 新失败（12 条复发全清零 +
12 条同层连带转绿）。

本地预测 ≥148，CI 实测 178；差值来自定序表与 calendarName 注解
在未被抽样覆盖的目录里的连带收益。两次 CI 之间严格按
Step 2 ① 先清复发再谈转绿，最终 `new = 0`。
