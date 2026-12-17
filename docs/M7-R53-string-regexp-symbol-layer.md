# R53 复盘：四路深度根因分析 → String/RegExp 协议整层

## 现象与选债

R52 终局 `49832309355` = 71,409/89,403（79.87%），失败 17,994 条全部有归属。
`pick_debt.py` ③ 命中 I-007（624 条、purity 91.0%）；本轮按 STATE.md 已登记的
R52 下轮计划 ① 与 EV 判据（`n × P_close × (1−0.5R)/C`）偏离到 I-016 的
String/prototype 子族，理由：该族 1,017 条、五种方法占 51%、前五个根因族
占 70%，是「同一根因、关联失败最多」的可整层清零面，且 I-007 的纯度优势
不足以抵消单轮收益上限。**Step 3 偏离记录在此**，阶段不推进、分母不变。

## 四路深度研究（每个子智能体 ≥120 条用例精读，共 960 条互不重叠语料）

- **A / class 族（240 条 I-019）**：最大同根因族是 async generator 的
  `yield*` 委派（88 条，`async_await_value` 用 `run_pending_jobs` 同步泵空微任务
  冒充 Await），其次字段初始化器里 eval 字符串内 `super()`/`arguments` 的
  早错漏报（29 条）、类元素安装方式（约 20 条）。未落盘报告，结论记于此。
- **B / String/prototype 族（240 条 I-016）**：12 个根因族，前 5 族占 70%：
  split 的 RegExp/limit 分支 57、match/replace/search 的 RegExp 分支与
  GetSubstitution 53、trim 空白集 25、position 定序 20、this 强制转换的
  abrupt 通道 20。单一最大同根因是「语义层被快读实现掩盖」：`call_string_method`
  用非 checked 的 `to_string`/`to_integer` 吞掉用户可见异常，split 把分隔符当
  字符串、match 直接返回布尔、trim 只认 4 个空白字符。未落盘报告，结论记于此。
- **C / Temporal ZonedDateTime（240 条 I-002）**：报告落盘于
  `/data/workspace/r15_ids/r44/R53_report_C_temporal.md`。单一最大同根因族是
  「时区偏移是标签而非语义」（54 条，牵动 110–135 条）：`_ns` 是唯一真值源、
  民用字段按 UTC 零点拆出、`timeZoneId` 只在 toString 时读一次；舍入层 56 条
  缺的是「本地轴舍入后 InterpretISODateTimeOffset 往返」而非九模式表；
  `tm_to_temporal` 对 ZDT 字符串硬写 `_ns="0"` 是零风险可删的快读（25 条）。
  三条契约 C1 偏移语义层 / C2 舍入与增量整除层 / C3 删快读硬写。
- **D / Array+Function+Object/prototype（240 条 I-016）**：报告落盘于
  `/data/workspace/dr:R53D/R53_report_D_arrayfn.md`。最大同根因是
  `__defineGetter__/__defineSetter__/__lookupGetter__/__lookupSetter__/__proto__`
  五组 Annex B 遗留访问器完全缺实现（108 条，全量约 200）；Array 侧约 55 条
  同源于 `array_like_clamped_len` 把语义长度 Int32 化（应 ≤2^53−1）；
  Function 21 条是 `Function.prototype.toString` 无源码区间留存。

**跨族结论**：B/D 共享 `7.3.4 Set` / `7.3.6 ToPropertyKey` / `10.1.8 [[Get]]`
缺层，A/C 属各自能力域的完整算法层缺失，不存在覆盖数千条的单一开关；
按 lumen「树遍历解释器为唯一语义标准、守卫失败退回 checked helper、属性/字节
各有唯一入口」的纪律，本轮选择把 B 族做成单一算法层 + 协议边界。

## 根因分层与修复方式（本轮唯一问题：I-016 String/prototype 语义层）

1. **checked 抽象操作单一入口**：`to_string_checked`（7.1.18 带 abrupt）、
   `to_integer_checked`（7.1.5）、`sp_to_uint32_checked`（7.1.7）替换
   `call_string_method` 里所有快读投影；`sp_position` 统一
   ToIntegerOrInfinity + clamp。修掉「toString/valueOf/@@toPrimitive 抛错被吞」
   与 position 定序族。
2. **ToString(this) 递归切断 + [[StringData]] 单一真相源**：
   `String.prototype.toString/valueOf` 在 ToString(O) 之前按 [[StringData]]
   直接返回、非 String 抛 TypeError；`new String(value)` 改为
   `ch20_wrap_primitive` 安装隐藏 primitive 槽。此前 `ToPrimitive(string)`
   调 `String.prototype.toString` 会无限递归（实测栈溢出），空 wrapper 又让
   53 条 Sputnik split 用例从「值错」变「TypeError」。
3. **TrimString 白空间表**：`sp_trim_ws` 覆盖 WhiteSpace（含整个 Zs 类别）
   与 LineTerminator；`sp_trim` 按 whereStart/whereEnd 分别实现，替换只认
   4 个字符的 `trim_str` 三方法共用。
4. **isRegExp / GetMethod 协议边界**：`sp_is_reg_exp`（7.2.8，@@match 覆盖）、
   `sp_get_method`（7.3.11）；`startsWith`/`endsWith`/`includes`/`split`/
   `match`/`search`/`replace`/`replaceAll` 全部先走一次 GetMethod/IsRegExp，
   再进 checked 内建分支。定序依据各自 22.1.3.x 条款（如 split 的
   ToUint32(limit) 先于 ToString(separator)）。
5. **22.1.3.24 split 规范算法**：GetMethod(@@split) → limit → ToString →
   SplitMatch；字符串分支含 separator undefined、空分隔符码元切分、
   limit 截断；`sp_limit` 统一 2^32−1 默认值。
6. **22.2.6 RegExp @@ 算法层**（新文件 `ch22_regexp_symbols.mbt`）：
   `rs_match` / `rs_search` / `rs_replace` / `rs_split` 以 `ch22_regex_exec`
   为唯一 RegExpExec 入口；`rs_get_substitution` 实现 $$ / $& / $` / $' /
   $n / $nn / $<name>；`rs_advance` 处理 unicode 码点推进与空匹配防死循环；
   `rs_set_last_index` 走 [[Set]] 通道。`ch29_dispatch` 只做转发，
   clause-22 语义不进声明层。
7. **String/RegExp 协议对接**：`sp_match` / `sp_search` / `sp_replace` 通过
   `sp_regexp_create`（单一 RegExpCreate 入口）回退到内建 @@ 算法；
   `replaceAll` 先按规范检查 global flag 再取 @@replace；字符串分支的函数
   替换与 GetSubstitution 走同一抽象操作。
8. **回归收口**：`new String` 语义修对后，`st_zip` 用 `to_string(mode)` 投影
   把 String wrapper 当成合法 mode（4 条 CI 绿灯变红）。按 27.1.3.x
   GetOptions 改为「mode 必须是 String primitive，不调用任何转换钩子」，
   692 条定向批复核全绿。

## 验证

- **本地定向**：I-016 String/prototype 1,017 条失败定向批 **757 转绿 / 0 原绿变红**；
  分阶段 432 → 589 → 757，每阶段 `moon check` 0 warning。
- **全域对拍**：9,152 条，抽样转绿 641/4,000、绿灯变红 0，真实新增回归 4 条
  （zip/zipKeyed options-mode），已根因收口并复核 692/692。
- **常规门禁**：`moon fmt --check` / `moon check` 0 warning、`moon test`
  2843/2843、三门禁全绿；删除 `trim_str`（原 split_str）与所有诊断目录，
  无死代码、无调试输出。
- 测试文件、harness、420 s 超时、排除项（仅 staging 2,769 + intl402 6,842）
  与分母 89,403 均未改；目标 100% 未降低。

## 下轮杠杆（按四路研究的契约排序）

1. I-016 残余（Annex B 五组访问器约 200 条、ArrayLike 长度 Number 化
   250–330 条、Function 元信息 150–190 条）——D 契约 P0/P1/P2。
2. I-002 Temporal C1/C2/C3（ZDT 偏移语义层 110–135 条，牵动 730 条族）。
3. I-019/I-016 的 class async generator 层（A 契约 88 条）与
   Unicode 大小写/规范化层（本轮剩余小族）。

## CI 结果与 22 条复发收口（R53 终章）

**CI `49846037728` = 72,709 / 89,403 = 81.33%**（249/249 批、
`integrity: []`、分母完整、wall 897.1 s）：相对 R52 终局
1,322 转绿 / 22 新失败，净 +1,300 passed（+1.46pp）。
分项 language 14,694 / built-ins 32,170 / annexB 839 / harness 168。

22 条新失败是「整层补齐后原本靠 `not_impl` 恰好抛 TypeError 而假绿」
的典型：基线里 `RegExp.prototype.Symbol.match` 未实现，`assert.throws(
TypeError, ...)` 恰好通过；真算法落地后若 lastIndex 写绕过描述符标志，
就不再抛错。按 Step 2 ① 全数登记到 I-011（20）/ I-016（2），收敛为
四组 ecma262 根因并一次修完（`62cb2b8`）：

1. **7.3.4 `Set(rx,"lastIndex",n,true)`**：Throw 标志与调用方 strictness
   无关。`rs_set_last_index` 改为先查 own `lastIndex` 的 writable 标志、
   再走 `set_prop_accessor`；`ch22r_exec` 的失败复位与成功推进两处
   `set_prop` 全部改走这一通道（22.2.3.3 step 8 / 17、22.2.6.x）。
2. **22.2.6.2 RegExpExec**：`Get(R,"exec")` 可观察，callable override
   的结果必须是 Object 或 null；`rs_exec` 走普通 [[Get]] 与 `call_value`，
   内置 `ch22_regex_exec` 只作为无 override 时的唯一回退。
   exec 结果的 `0` / `length` / `index` / `groups` 一律经
   `get_value_slot` 读取，不再用 `array_elems` 快投影。
3. **namedCaptures**：`@@replace` 收集结果时读 `groups`，非 undefined
   且 nullish 时按 GetSubstitution 的 ToObject 抛 TypeError。
4. **22.1.3 slice**：两端只 clamp、绝不交换（交换是 substring 的规则），
   修 `slice/S15.5.4.13_A2_T8.js` 2 条。

复核验证：22 条复发批 710/710、`moon test` 2865/2865、
9,152 条全域对拍 0 真实新增回归 / 0 绿灯变红 / 抽样转绿 645。
复核 CI `49940606763` = **72,799 / 89,403 = 81.43%**：90 转绿 /
0 新失败，22 条复发全部确认清零，19 个静态 ID 的 `new` 列全 0。
R53 相对 R52 终局净增 1,390 passed（+1.56pp）；不降低 100% 目标。
