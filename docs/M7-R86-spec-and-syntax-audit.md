# R86 审计：MoonBit 语法 / ES2026 规范 / Lumen 源码对照

本轮按「先查证、再改、改完全量 CI 验覆盖率」执行，避免在语言语法和规范理解上反复犯错。

## 1. MoonBit 最新语法核对

来源：`docs.moonbitlang.com`（Fundamentals / Introduction / 数组教程）、
`mooncakes.io` core 0.1.20261105+65efd5b93 Array 包文档、
`moonbitlang.cn/updates/2026/11/05`（v0.10.19）、`2026/05/13`（v0.9.2）。

| 本轮用到的形态 | 官方语法 | 结论 |
| --- | --- | --- |
| `sources[0].1` | 元组组件 `t.0` / `t.1`（Introduction 明列） | 合法 |
| `let owner : Array[Int32] = []` + `owner.push(x)` | 数组字面量 `[a,b]` 是 `Array[T]`；元素可变性由类型决定，`let mut` 只控制变量重绑定 | 合法，无需 `mut` |
| `args[0] = v` / `ks[i]` | `arr[index] = value` / `Array::set` | 合法 |
| `let mut trap = m` / `let mut extra : Array[Value] = []` | `let mut` 可重新赋值 | 合法 |
| `Expr?` + `Some(o)` / `None` | Option 模式 | 合法 |
| `match` 分支 `=>`、`while` + `hops += 1` | 标准形式 | 合法 |
| `pub fn` / `pub(all) struct` | 发布面由 `tools/p2/verify.py` 的 `FACADE_SYMBOLS` 与 `conformance.json` 双重登记 | 新增 `evaluate_with_modules` 已登记 |

v0.9.2 起 struct 自定义构造器语法简化、新增 `extenum`；v0.10.19 新增 `declare pub let`、
bytes 正则、静态链接库。本轮改动不触及这些新特性。
**最终校验以 `moon fmt` / `moon check`（0 warning / 0 error）为准**，不靠记忆写语法。

## 2. ES2026 规范条款（ECMA-262 17th edition, June 2026）

来源：Ecma International ECMA-262 页面、TC39 `proposal-source-phase-imports`、
`proposal-esm-phase-imports`（Stage 2.7, 2026-12-01）、`proposal-frozen-json-modules`、
read262 的 10.5 Proxy 内部方法全文、MDN `import.source()` / `import source`。

- **13.3.10 Import Calls** 产生式：
  `ImportCall : import ( AssignmentExpression ) | import . source ( AssignmentExpression )`
  （另有 `import.defer` 变体）。
- **13.3.10.1 Evaluation** → `Return ? EvaluateImportCall(AssignmentExpression, phase)`，
  `phase ∈ {evaluation, source}`。`?` 意味着 **Evaluation / GetValue 的 abrupt 同步传播**，
  不能包装成 TypeError，也不能改写成 Promise rejection。
- **13.3.10.2 EvaluateImportCall(specifierExpression, phase [, optionsExpression])**：
  step 3-5 同步求值 specifier 与 options；step 7 `NewPromiseCapability(%Promise%)`；
  step 8-9 `Completion(ToString(specifier))` + **IfAbruptRejectPromise**（reason 是原始抛出的值）；
  step 11 options 非 undefined 时 `Get(options,"with")` → `EnumerableOwnProperties(attrsObj, key+value)`
  → 属性校验，所有 abrupt 走 IfAbruptRejectPromise，类型不符 reject TypeError；
  step 13 `HostLoadImportedModule`。
- **13.3.10.2.1 ContinueDynamicImport**：`phase = source` 且 module 的
  `[[ModuleSource]]` 为空（当前只有 WebAssembly 模块有源对象）→
  `! Call(promiseCapability.[[Reject]], « 新创建的 SyntaxError »)`。
  MDN 同样说明：`import.source()` 对不支持源阶段的模块类型以 SyntaxError 拒绝，
  且**不加载依赖、不链接、不求值**。
- **10.5 Proxy 内部方法**：trap 缺失时执行 `target.[[X]]`；target 本身是 Proxy 时递归进入
  内层内部方法（10.5.1-10.5.11 全部条款一致）。10.5.11 `[[OwnPropertyKeys]]` 的
  不变量（重复项、非可配置键、非可扩展目标键集）已逐条对照。

## 3. Lumen 源码对照（lucid-softworks/lumen）

README 声明：`std only, zero deps`，三层 tier（interp / bytecode / JIT，含 ARM64 JIT），
**100% tc39/test262：53,400/53,400**（含 annexB、intl402、staging），
语言面覆盖 generators/async、RegExp、typed arrays、Proxy/Reflect、
ES modules（top-level await、import defer、source phase）、Intl、Temporal。

本轮直接下载 `main` 源码对照关键实现：

- `crates/lumen/src/ast.rs`：`Expr::ImportCall { spec, phase: ImportPhase, options: Option<P<Expr>> }`，
  `ImportPhase = { Evaluation, Source, Defer }`。**与 R86 的
  `EImportCall(Expr, Expr?, String)` 一一对应**（phase 用字符串代替枚举）。
- `crates/lumen/src/eval.rs::op_expr_import_call`：
  `self.eval(spec, env)?` → `opts_val = self.eval(o, env)?`（注释明确「options 同步求值，
  abrupt 在任何 promise 存在之前传播」）→ `to_string` 的 Err 走
  `new_promise()` + `reject_promise(abrupt_value(e))` →
  `ImportPhase::Source` 直接 reject SyntaxError →
  Evaluation/Defer 时 `import_attributes(o)` 的 Err 同样转 reject。
- `crates/lumen/src/eval.rs::import_attributes`：注释明确
  「EnumerableOwnProperties(with, key+value): own string keys in order
  (**through a proxy's ownKeys/getOwnPropertyDescriptor traps**),
  re-checking each descriptor before its Get; every attribute value must be a string」。
  对照到本引擎：`ch20_enum_keys` → `ch20_own_keys` → `spec_own_property_keys` →
  `own_keys` → `proxy_own_keys`（R84 链族补丁已让它走 `proxy_chain_trap`）。

**与 Lumen 有意保留的差异**（更贴近规范，不盲目照抄）：
1. R86 在 `phase = source` 时先 `module_resolve(rt, spec)`，加载失败 reject 原错误而非无条件
   SyntaxError（规范 ContinueDynamicImport 先有 moduleCompletion）；
2. capability 在 ToString **之前**创建（规范 step 7），Lumen 延迟创建是等价优化；
3. 属性值允许 `String | Boolean`（规范 ImportAttribute Record），Lumen 只接受 String。

## 4. CI 完整性与加速口径

`max_parallel=40` 时两次出现 1 个 batch / 792 cases 被完整性门排除（OOM 或截断，
**从不计入通过**）：`50240638052`、`50245332060` 均为 INCOMPLETE。
`max_parallel=20` 的 `50236561637` 为 COMPLETE（733.0 s / 122.0 cases/s）。
R86 起用 **30**：保留大部分并发收益，同时保证 249/249 batches、
分母 COMPLETE、integrity `[]`、excluded 0 —— 章程口径优先于墙钟数字。

被排除的总是 **batch 224**：360 条 `test/language/statements/class` 用例、
450 KB 源码、4 条 async、0 条 module，是全表最重的 class 生成矩阵批次。
40 并发时它与相邻批次抢内存导致 `no Total tests line`。
这是「加速上限由最重批次决定」的实证，不是随机抖动。

每轮改动落盘后都推送 `feat/core-iterator-static-methods` 并 dispatch
`test262-full.yml`，收 `FULL_PARALLEL_REPORT.md` 的覆盖率与 diff 账。

## 5. 本轮按对照结论落地的修复

| 层 | 内容 | 定向批实测 |
| --- | --- | --- |
| R84 | `proxy_chain_trap` / `proxy_chain_leaf`，10.5.x trap 缺失时递归进内层 Proxy | 403 Proxy：230 → 208（+22，0 新红） |
| R85 | `evaluate_with_modules` / `eval_t262_async_registry`，Script-goal `import()` 的 fixture 注册表 | 262 import：210 → 41（+169，0 新红） |
| R86 | `EImportCall(Expr, Expr?, String)` + options 同步求值 + ToString IfAbruptRejectPromise + phase=source SyntaxError + p2 门禁登记 | 262 import：41 → 6（+35，含 source-phase 30 / attributes 6） |
| R87 | `proxy_enumerable_own_keys`，options 的 `with` 枚举走 ownKeys/gopd traps 且 abrupt 可传播 | 见本轮定向批 |

门禁：`moon fmt` / `moon check` 0 error 0 warning、三门禁全绿、单测 2843/2843。
全域对拍（R86）：0 真实新增回归 / 0 绿灯变红 / 抽样转绿 1289/4000。

## 6. 剩余与诚实说明
- 262 族残余涉及 generator CEK 的 `yield` 恢复（`2nd-param-yield-expr`、
  `2nd-param-evaluation-abrupt-return`）与 test262 host JSON module 约定
  （`2nd-param_FIXTURE.json`），不是 ImportCall 语义，登记下轮。
- 距 100% 仍差约 12.6k 条；I-002 Temporal 2134 条是分散的完善族，
  不存在单一千级开关。「每轮上千」在剩余问题结构上不现实，如实留账。
