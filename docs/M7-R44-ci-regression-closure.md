# R44 · CI 基线同步与 31 条复发整组收口

## 现象

R43 提交 `a577cab` 经 CI run `49598136595`（249/249 批、分母 89,403）
复核：**68,644 / 89,403 = 76.78%**，相对 R42 基线 `49571071775`
（67,725 / 75.75%）转绿 **950** 条、新失败 **31** 条，`close_issue.py`
按 ID 分布：I-015 −268、I-018 −184、I-017 −130、I-016 −96、
I-008 −66、I-002 −52、I-013 −48、I-009 −37、I-011 −32、
I-019 −27、I-014 −8、I-012 −2；19 个静态 ID 的 `new` 列合计 31。

按章程 Step 2 ①，这 31 条是本轮唯一待修问题，必须先清复发再推进。

## 根因分层（5 组横切，不逐例打补丁）

1. **品牌与定序**（8 条）：`ch29_buffer_transfer` 接受两种 receiver 但
   未按方法名区分 `ArrayBuffer.prototype.transfer*` 与
   `SharedArrayBuffer.prototype.slice`；`Promise.try` 缺
   IsConstructor(this) 检查（27.2.4）。
2. **ValidateIntegerTypedArray 的 detach 定序**（4 条）：`atomics_check_view`
   把 notify 的 detached 检查留到 ToIndex 之后，poisoned `valueOf` 被求值。
3. **IsCallable 相对 Has 的定序**（4 条）：`ch24_get_or_insert` 先查
   `Has` 再校验 `callbackfn`，已存在键时绕过 TypeError。
4. **ToNumeric 单一入口**（2 条）：`EUnary` 只对 `VBigInt` 直接值做
   BigInt 分支，`Object(1n)` / `@@toPrimitive` 返回 BigInt 时退化成
   ToNumber。改为 ToPrimitive(number) → 按类型分派（6.1.6.1）。
5. **R43 ISO 极限与符号层的连带**（13 条）：
   - `tm_fraction` 取绝对值的末 9 位，pre-epoch instant 全报 999ms/999us；
     改为与 `floor(ns/1e9)` 配对的**非负模 1e9**（GetISOPartsFromEpoch）。
   - `tm_parse_iso_parts` 对 ZonedDateTime 未检查 InterpretISODateTimeOffset
     的 epoch ns 范围；start-of-day 加 bracket 固定偏移时区注解后
     （`-271821-04-20[+01]` / `+275760-09-13[-01]`）越 ±8.64e21 ns
     必须 RangeError。
   - `ch24_can_be_held_weakly` 把 registered symbol 也当成弱键；
     规范 CanBeHeldWeakly 接受「不在 GlobalSymbolRegistry 的 symbol」。
   - `eval_arguments_conflict` 用「任意非词法函数环境」近似参数环境，
     误拒 sloppy 函数体 `eval("var arguments;")`（12.2.1-11）。
     改为 `_in_param_binding` 标记（bind_params 两处调用点包夹）。

## 方法论

不按 31 条逐个打补丁，也不按断言消息聚类：先用独立消息探针把 31 条
收敛为 5 组函数级契约，每组一次修好覆盖多个目录族。四个深度研究子智能体
分别精读 120~200 条失败用例（Temporal / language / RegExp+String /
结构化数据），产出按 ecma262 抽象操作归因的函数级修复契约与依赖顺序，
报告落在 `r15_ids/r44/RESEARCH-*.md`（仓外研究数据，不进交付物）。
关键结论：语言层 696 条解析期报错全是合法语法误拒（非正确早错）、
Temporal 选项定序与 ISO 文法、DataBlock 视图状态是后续三个整层杠杆。

## 验证

`moon fmt --check` / `moon check` 0 warning、`moon test` 4443/4443
（含 2288 条定向批）、31 条复发定向批 **719/719**、全域对拍
9,152 条 **真实新增回归 0 / 绿灯变红 0 / 抽样转绿 456**、
三门禁全绿。测试文件、harness、420 s 超时、排除项（仅 staging 2,769
+ intl402 6,842）、分母 89,403 均未改动。

## CI 复核与二次收口

run `49637747684` = 68,728 / 89,403（76.87%），91 转绿 / 7 新失败。
7 条全部落在 I-018 的 `arrow-...-declare-arguments-assign` 族，
报 `THROW:SyntaxError:runtime`：R44 的 `_in_param_binding` 守卫误加在
箭头函数的参数环境上。按 19.2.1.3 缩窄为「仅非箭头函数环境设置该标记」
（箭头无自有 varEnv），并清理 `message_probe/moon.pkg` 的未用 import
使 `moon check` 恢复 0 warning。本地 7 条定向 695/695、
31+7 条合并批 726/726、`moon test` 2843/2843、三门禁全绿。

## 终局

`49641276690` 因 batch-137 的 codeload 瞬时失败、report 聚合只有
248/249 批而无效（不计入）；其 248 批独立预对账为 0 新失败。
重触发 run `49679839763`：**68,735 / 89,403 = 76.88%**，
249/249 批、`integrity: []`、ORPHANS 0；相对 `49637747684`
**7 转绿 / 0 新失败**，19 个静态 ID 的 `new` 列全 0。

R44 净转绿 **1,048 条**（75.75% → 76.88%），清掉 38 条复发，
无新增 issue。后续三大整层杠杆（语言覆盖文法、Temporal 选项/ISO 层、
TypedArray 视图状态单一真相源）已有函数级契约，见
`r15_ids/r44/RESEARCH-*.md` 研究数据。
