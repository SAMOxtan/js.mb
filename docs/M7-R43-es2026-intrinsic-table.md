# R43 · 整层补齐 ES2025/2026 内建声明表与底层 BigInt 通道

## 现象

基线 CI `49571071775` = 67,725 / 89,403（75.75%），失败 21,678。
对 `not-a-constructor.js` 族做消息普查，108 条里 100 条是
`isConstructor invoked with a non-function value`：不是"构造器标记错"，
而是**一大批 ES2025/2026 内建方法根本没安装**。这些名字只出现在
`intrinsic_attrs.mbt`（由官方 length/name fixture 机械派生的声明表），
引擎既没注册也没实现。每个名字背后是 test262 一个完整目录
（Set 新方法 302、RegExp Symbol 方法 400、Promise 新静态 240、
annexB String HTML 202、ArrayBuffer transfer 130 …），合计 1,588 条。

## 根因（四处承重）

1. **一元运算符把 BigInt 退化成 Number**：`-5n` 走 `ToNumber`，
   得到 Number -5，污染 IntegerIndexedElementSet、Atomics BigInt 通道、
   Temporal epoch 算术。6.1.6.2 的一元 +/−/~ 需要 BigInt 分支。
2. **Data Block 没有共享身份/动态长度**：`ab_new_kind` 把 SAB 建成
   普通 ArrayBuffer，`atomics_is_shared` 永远 false；`ValidateIntegerTypedArray`
   与 `ValidateSharedIntegerTypedArray` 被混为一谈（notify 对非共享块
   应在 ToIndex 后返回 0，DoWait 才要求 shared）。
3. **direct-eval 的 arguments 冲突检查缺失**：19.2.1.3 要求 var 声明
   `arguments` 与调用者环境的 arguments/参数绑定冲突时抛 SyntaxError；
   async 函数的参数实例化 abrupt 必须 reject 结果 Promise。
4. **声明表与实现脱节**：`intrinsic_attrs` 是机械真源，但注册分散在
   十余个 `init_chXX` 中，新增提案的方法没有单一入口。

## 修复方式（按层，不逐例打补丁）

- `ch21_numbers.mbt`：`ch21_bigint_neg` / `ch21_bigint_bitnot` 在十进制
  大数域实现；`interp.mbt` 一元运算加 BigInt 分支（+ 抛 TypeError）。
- `builtins.mbt`：`ab_new_kind` 让 SharedArrayBuffer 拥有独立 kind；
  `ch25_structured.mbt` 新建 `atomics_check_view` 单一校验层、
  `atomics_is_shared`、`atomics_big_op`（BigInt64 RMW 单算法）、
  notify 非共享返回 0。
- `interp.mbt`：`eval_arguments_conflict` + `_param_arguments` 标记，
  async 参数 abrupt 吸收为 rejected promise。
- `ch24_keyed.mbt`：`ch24_set_record` + `ch24_set_combine` 一个算法层
  实现 7 个 Set 组合方法；`ch24_get_or_insert` 实现 Map/WeakMap 四个方法。
- `ch22_text.mbt`：`ch22_html_tag/attr/escape` 实现 B.2.3 CreateHTML 13 法。
- **新增 `ch29_es2026.mbt`**：34 行声明表 + `init_ch29` 幂等注册
  （已存在的不覆盖）+ `ch29_is_name` 的 match 决策树（零分配 O(1)）
  + `ch29_dispatch` 单算法层（Math.f16round/sumPrecise、
  JSON.rawJSON/isRawJSON、Promise.try、ArrayBuffer transfer 四法、
  %TypedArray% 不可构造、Generator 协议、Date.toTemporalInstant）。
- `ch28_temporal_methods.mbt`：ISO 日期极限改为 ±100,000,000 天边界
  （-271821-04-19 / +275760-09-13）。
- `ch27_iterator_static.mbt` / `native_dispatch.mbt`：
  `%WrapForValidIteratorPrototype%` 独立分派 + RequireInternalSlot。

## 方法论

不按"哪个簇条数多"选债，而是**先找底层操作，再让声明表做机械真源**：
四处根因都是横切多个能力域的单一抽象操作，一次修好会同时带动
Atomics/BigInt TA/Temporal、direct-eval 模板族、13 个 annexB 方法、
7 个 Set 方法等。研究结论明确排除了两个伪杠杆：语法层误拒 62%
是功能缺失连带（改判定无效），逐方法补丁会被 harness 的
构造器×参数工厂矩阵放大成反复返工。

## 验证

`moon fmt --check` / `moon check` 0 warning、`moon test` 2843/2843、
18 条复发定向 706/706、direct-eval arguments 185 条 184 转绿、
Set 302 条 190 转绿、annexB HTML 202 条 130 转绿、Atomics 447 条 48 转绿、
9,152 条全域对拍 **真实新增回归 0 / 绿灯变红 0 / 2,000 抽样转绿 456**
（外推约 2,471 条）、三道门禁全绿。中间态 35 条回归由
`makeImmutableArrayBuffer` factory 触发（注册了 transferToImmutable
却未实现），补齐 transfer 四法 + 原型 receiver brand 后 f5_3 2288/2288 全绿。

测试文件、harness、期望值、420 s 超时、排除项（仅 staging 2,769 +
intl402 6,842）、分母 89,403 均未改动。
