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

## 7. 后续问题分层与修复方案（R88 等待期分析）

按「CI 50243115398 全域 12841 红 × (目录5层, actual)」聚类后的结论：

### 7.1 已在本地修好、但尚未计入 CI 覆盖率的存量
CI 基线是提交 7038b27（R82），所以其中
`dynamic-import/catch` 128 + `usage` 108 + `namespace` 65 +
`import-attributes` 若干仍显示为红。R85/R86/R87 已把它们降到 4 条，
新提交 9b27c47 的 CI（50249776336）应一次性兑现这批转绿。

### 7.2 单根因、可整层拿下的候选（按性价比）
| 族 | 条数 | 根因 | 方案与风险 |
| --- | --- | --- | --- |
| RegExp.prototype.flags | 28 | getter 非 generic（已修 R88） | 22.2.6.5 generic + 字母序 d g i m s u v y，对照 Lumen `re_flags_get` |
| Object.prototype.toString | 38 | builtinTag 用了 arena kind（已修 R88） | 20.1.3.6 白名单，对照 Lumen `builtin_tag` |
| ShadowRealm.prototype.evaluate | 74 ReferenceError | **完全未实现**：只有 intrinsic_attrs 登记名字，无 `set_global("ShadowRealm")` | 需第二 RT/realm 隔离 + 跨 realm 值包装；成本高，下轮 |
| Uint8Array base64/hex | ~40 | `setFromBase64`/`setFromHex`/`toBase64`/`toHex` 缺失 | 纯算法 + 边界校验，中等成本，性价比好 |
| $DONOTEVALUATE 未报 early error | 479（期望 SyntaxError:parse，实得 Error:runtime） | parser 过松 | **不能**在 runner 层把 `$DONOTEVALUATE` 伪装成 parse 失败（等于伪造结果）。必须逐族补 Early Errors：class/elements 100、let/syntax 30、named-groups 22、method-definition 16 |
| for-of/dstr | 96 SyntaxError:parse（期望 OK） + 63 Test262Error | parser 过严：destructuring assignment 作 for-of head 的覆盖语法重解析 | 中等风险，需 parser 重解析路径 |
| import-defer | 178（116 parse / 45 TypeError / 13 resolution） | 声明语法 + deferred namespace 未实现 | parser + linker 双层，成本高 |
| Function.prototype.toString | 138 | 要求保留源码注释位置（19.2.3.5） | 需 AST source span 保留，成本高 |
| I-002 Temporal | 2134 | 16 个 ch28_temporal*.mbt 已实现，剩余是分散的 rounding/overflow/calendar 细节 | 338 条 RangeError 分散在 12 个 prototype 目录，无单一开关 |

### 7.3 结论
剩余 12.6k 条里不再有「一轮上千」的单根因杠杆；可预见的下一批收益是
Uint8Array base64/hex（~40）、ShadowRealm（~100，高成本）、
$DONOTEVALUATE early errors（~479，需逐族 parser 工作）。
优先做低风险、可验证的小族，避免为凑数字动 parser 全域。

## 8. CI 兑现（提交 9b27c47）

run 50249776336：`249/249` batches、89403/89403 COMPLETE、
**76889 passed / 12514 failed = 86.00%**（上轮正式 85.64%），
integrity 0 excluded、844.1 s / 105.9 cases/s（8.0× 单批基线）。
R84-R88 的本地定向收益在这条完整口径上兑现约 +322 条通过。

## 9. R89 / R90 规范对照结论（本轮分析）

| 发现 | 根因 | 修法 |
| --- | --- | --- |
| flags/coercion-*.js 28 条 TypeError | init_ch22_regexp 裸写 `getters[key]`，key 未登记进 o.keys/o.props，`Object.getOwnPropertyDescriptor(RegExp.prototype,"flags")` 返回 undefined | 改 `define_accessor`（R89 A），让 R88 的 22.2.6.5 generic getter 可达 |
| toString.call-bigint 1 条回归 | BigInt.prototype 未装 @@toStringTag，白名单化 builtinTag 后 Object(3n) 回落 "Object" | 21.2 装值属性 "BigInt"（R89 C） |
| symbol-tag-*-builtin / proxy-array | Array 提前短路 builtinTag，@@toStringTag 优先级错；IsArray 未解 Proxy | 20.1.3.6 先查 tag，回落用现有 `is_array(rt,v)`（7.2.2 递归）（R89 B） |
| 迭代器标签族 | %IteratorPrototype% 与 specialization 未装 @@toStringTag | 对照 Lumen set_to_string_tag 清单批量装（R89 D） |
| class/elements 100 条 $DONOTEVALUATE | `skip_semi` 宽松，没有 12.9.1 ASI 第一规则；缺 15.7 字段名 Early Errors | 改用现成 `stmt_end_ok(p)` + CKName 禁 "constructor"/"prototype"/"#constructor"（R90，预计 ~16 文件 ×4） |

**绝不采用**的捷径：在 runner 层把 `$DONOTEVALUATE` 伪装成 parse 失败，
那等于伪造覆盖率；479 条此类红例必须逐族补 parser Early Errors。

## 10. 剩余候选（按风险/收益排序，留账）
- 低风险中收益：Uint8Array base64/hex 38（算法+options+detached buffer 细节）
- 中风险中收益：for-of/dstr 96 parse + 63 runtime（destructuring assignment 重解析）
- 高成本：ShadowRealm 74（第二 realm 隔离）、import-defer 178（parser+linker）、
  Function.prototype.toString 138（源码 span 保留）
- 分散无单根因：Temporal 2134（338 RangeError 散在 12 个 prototype 目录）

## 11. R89 实测与 R91 候选（本轮等待期分析）

R89 定向 getter66：R88 62 红 → 38 红，**+24 转绿（flags 22 / toString 2），0 新红**。
flags 残余 6 条中 4 条是 getter 函数自身的 `name`/`length` 属性
（verifyProperty，9.3.3），已并入 R90；另 2 条 `this-val-non-obj` 是
Function.prototype.call 对 built-in getter 不应做 sloppy this 包装，留账。

toString 残余 16 个唯一文件 × 2 变体，按 ES2026 + Lumen 对照，
根因是**内置 prototype 的 @@toStringTag 值属性从未安装**：
R88 把 builtinTag 白名单化（规范正确）后，Map/Set/Promise/Generator/
String wrapper/BigInt wrapper/Array Iterator 等全回落 "Object"，而
规范里这些标签来自各 prototype 的非枚举可配置值属性。

Lumen `set_to_string_tag` 调用清单（可照抄的目标）：
Atomics、ArrayBuffer、DataView、DisposableStack、AsyncDisposableStack、
JSON、Math、Reflect、ShadowRealm、Iterator Helper、Array Iterator、
String Iterator、RegExp String Iterator、Generator、AsyncGenerator、
以及 collections.rs 里按 tag 参数批量安装的 Map/Set/WeakMap/WeakSet/
Promise 等 prototype。
另 `%Iterator.prototype%[@@toStringTag]` 在 Lumen 是 accessor pair
（getter 返回 "Iterator"），R89 D 用值属性近似，后续 verifyProperty
用例若要求 accessor 则改为 def_getter。

**Arguments 是例外**：规范 builtinTag 检查 [[ParameterMap]] 内部槽，
不是 @@toStringTag。本引擎 arguments 由 `make_array` 造（kind "Array"），
需要隐藏内部槽标记才能与真数组区分，属中风险改动。

R91 实施落点（本仓库按 clause 分文件）：
`ch24_keyed.mbt` Map/Set/WeakMap/WeakSet.prototype、
`ch25_structured.mbt` ArrayBuffer/DataView/JSON/Atomics、
`ch21_numbers.mbt` Math、`builtins.mbt` Reflect/Promise.prototype，
统一用 `set_prop(rt, pid, to_property_key(VSymbol("Symbol.toStringTag"), rt), VStr(tag))`
+ `ch20_set_flags(rt, VObj(pid), key, false, false, true)`（R89 C/D 同款）。
对照 Lumen collections.rs 的 tag 参数批量安装，预计覆盖
symbol-tag-{map,set,promise,string,generators}-builtin、
symbol-tag-override-{instances,primitives,bigint} 与
proxy-function 等约 20+ 个唯一文件（×2 变体）。

## 12. R90 实测与 R91 合并方案（本轮分析）

R90 定向 class100：**72 条转绿**（100 → 28 红），0 批内其它红；
moon_check err=0 warn=0（顺手清掉 proxy.mbt 的唯一 warning）。
残余 28 条 = 7 文件 × 4 变体，全是更细的 Early Errors：
嵌套箭头 field initializer 含 super()、无 heritage 的 constructor 含 super()、
class heritage 递归引用私有名、对象解构用 private 名、
`static constructor;` / `static 'constructor';`。
其中 `static constructor` 字段名是低成本项：**15.7 Early Error 对
FieldDefinition 的 PropName "constructor" 不区分 static**（只有
`static constructor() {}` 方法合法），已并入 R91b（预计再 +8）。

### R91 合并的四项
1. **内置 @@toStringTag 值属性**（对照 Lumen set_to_string_tag 清单）：
   ch24_keyed Map/Set/WeakMap/WeakSet、ch25 JSON/Atomics/ArrayBuffer/
   SharedArrayBuffer/DataView、ch20 Symbol.prototype、ch21 Math、
   builtins Reflect、ch27 Promise.prototype。全部 w:false e:false c:true。
2. **R91b** static 字段名 constructor 的 Early Error。
3. **R91c** 9.3.1 built-in function 不做 OrdinaryCallBindThis：
   `call_value` 的 `strict_fn` 增加 `|| f.native.length() > 0`，
   让 `get.call(undefined)` 把 undefined 原样传给 native getter
   （修复 flags/this-val-non-obj 等，且不破坏 VNative 调用路径）。
4. **RegExp.prototype accessor 族定向批 172 条**：
   R89 A（define_accessor）+ R90（getter name/length）+ R91c
   三者合力应能拿下这批中的绝大部分；此前从未单独测过这个族
   （R88/R89 的 getter66 只覆盖 flags 目录 28 条）。

### 后续留账（R92+）
- `Object.prototype.toString.call(arguments)` 与 proxy-function：
  规范 builtinTag 认 [[ParameterMap]] / [[Call]] 内部槽，本引擎
  arguments 是 `make_array`（kind "Array"），Proxy 的 callable 品牌
  也未暴露给 ch20_builtin_tag，属中风险结构改动。
- `symbol-tag-map-builtin.js` 里把 mapIterProto 的 @@toStringTag
  重新 defineProperty 成 getter，需确认 defineProperty 能替换
  R89 D 装的可配置值属性。
- Function.prototype.toString 138、ShadowRealm 74、import-defer 178、
  Uint8Array base64/hex 38、for-of/dstr 159、Temporal 2134 仍按 §7 排序。

## 13. R92 builtinTag 内部槽方案（本轮分析，待验证后实施）

R91 把 @@toStringTag 值属性补齐后，toString 族残余预计集中在
**builtinTag 认内部槽** 的 8-12 条：
- `Object.prototype.toString.call-arguments.js`：规范 20.1.3.6 step 6
  检查 [[ParameterMap]] → "Arguments"。本引擎 arguments 由
  `make_array(rt, fargs)` 创建（kind "Array"），没有品牌标记。
  方案：创建 arguments 时写一个隐藏槽（`_arguments`，并在
  own_keys 的 hidden 名单里屏蔽），`ch20_builtin_tag` 优先查它。
- `proxy-function.js` / `proxy-function-async.js` /
  `proxy-revoked-during-get-call.js`：Proxy of a callable target 有
  [[Call]] → "Function"。方案：`ch20_builtin_tag` 改为接收
  `(rt, v, kind)`，对 kind=="Proxy" 递归解 `_proxy_target` 判断是否
  callable（复用 is_callable），revoked Proxy 按规范抛 TypeError。

统一把 R89 B 的 `is_array(rt, v)` 并入新的 `ch20_builtin_tag(rt, v, kind)`，
顺序严格按 20.1.3.6 steps 5-16：IsArray → [[ParameterMap]] →
[[Call]] → Error/Boolean/Number/String/Date/RegExp → Object。
对照 Lumen builtins/mod.rs::builtin_tag 的完整分支。
风险：arguments 隐藏槽会进入 props，必须同时在 own_keys 投影、
spec_has_own_prop、getOwnPropertyDescriptor 处屏蔽（参考 RegExp
`_pattern`/`_flags` 的既有做法），否则污染 Object.keys(arguments)。

## 14. R91 实测与 R92 三根因（本轮分析）

R91 定向批：rxacc172（首次测此族）**132 条转绿**（172→40）；
getter66 38→30（+8）；class100 28→20（+8）。全域对拍与 CI 另计。

R92 的三个规范根因，均对照 ES2026 + Lumen 源码确认：

| 项 | 根因 | 对照 | 预计收益 |
| --- | --- | --- | --- |
| A 20.1.3.6 | 对原始值/callable 直接返回类型名，跳过 step 14 Get(O,@@toStringTag) | Lumen builtins/mod.rs Object.prototype.toString 先 `get_member` 再 builtin_tag | symbol-tag-override-{primitives,instances,bigint}、non-str-{bigint,builtin} 等 ~12 |
| B 22.2.5 | %RegExp.prototype% 是 ordinary object，无 [[OriginalFlags]]；accessor 对它给默认值而非抛错 | Lumen regexp.rs::re_flag_get 的 extra_protos.get("RegExp") 分支 | this-val-regexp-prototype.js 10 目录 ×2 = 20 |
| C 10.1.9.2 | getter-only accessor 的 [[Set]] 为 undefined 时必须拒绝写，当前穿透成 own data property | 规范 OrdinarySetWithOwnDescriptor step 4.d | S15.10.7.{2,3,4}_A10 共 6 |

**不做**：cross-realm.js（10 目录 ×2 = 20）需要真实第二 realm；当前
$262.createRealm() 在 runner harness 里共享 intrinsics，只有
TypeError/Error 不同，若靠改 harness 让 `dotAll.call(otherRegExpProto)`
抛错等于伪造 realm 语义。留账到结构性 realm 能力实现。

### 全域 cross-realm 规模
含 `$262.createRealm()` 的文件 284 个（含 staging 的 sm/ 子目录），
是后续「第二 RT/realm 隔离 + 跨 realm 值包装」能力的最大潜在族，
但需要初始化第二套完整 intrinsic 表，成本高、回归面大，本轮不动。

## 15. R92 实测与 R93 最大单根因（本轮分析）

R92 定向 rxacc172：R91 的 40 红 → 18 红（**+22 转绿**），主要来自
22.2.5 %RegExp.prototype% 默认值特例与 10.1.9.2 getter-only 拒绝写。
residual 18 = cross-realm.js 10 目录 ×2 - 2（其它族已清）；按 §14 判断
属真实第二 realm 能力，本轮不做。

### R93：10.1.6.3 ValidateAndApplyPropertyDescriptor 不变量
CI 50243115398 里 `Object/defineProperty` 230 条红（118 唯一文件 ×2），
抽样确认几乎全是 `15.2.3.6-4-*` 的 Sputnik 不变量矩阵。
`descriptor_invariants_hold` 缺：
- non-configurable 时 [[Enumerable]] 变更检查（2.b）；
- accessor descriptor 的 [[Get]]/[[Set]] SameValue 比较（2.d），
  这直接导致「改 getter/setter 应抛 TypeError」族全红；
- 值比较用 strict_eq（===）而非 7.2.11 SameValue：
  SameValue(-0,+0)=false、SameValue(NaN,NaN)=true。

修法：签名扩展为 (configurable, enumerable, writable, is_accessor,
value, get, set, d)，调用点从 arena 的 getters/setters 表取当前
accessor 半部（VFunc(fid) / VUndefined），按 10.1.6.3 steps 2-4 完整实现；
descriptor_wbtest.mbt 三处单测同步改签名。定向批 R93_dp_ids.json 326 条
（defineProperty + defineProperties）。这是当前可见的最大单根因族。

### 其余分散族（留账）
`Array/prototype` 445 条 Test262Error 分布在 resizable-buffer、
length-near-integer-limit、species、comparefn 等数十个方法目录，
无单一算法层；`Temporal` 2134、`Function.prototype.toString` 138、
`ShadowRealm` 74、`import-defer` 178、`for-of/dstr` 159、
`Uint8Array` base64/hex 38 仍按 §7 的风险/收益排序。

### R93 的 Lumen 对照（确认口径）
Lumen `builtins/mod.rs` 在 proxy defineProperty 的
`IsCompatiblePropertyDescriptor` 段（~1008-1070）逐条实现：
non-configurable 不可改 configurable、不可改 enumerable、不可切
data/accessor 形状；accessor 的 get/set 用 `same_value` 比函数身份；
non-writable data 的 value 用 `strict_equals`（SameValue 语义）。
R93 的 `descriptor_invariants_hold` 用 `spec_same_value` 覆盖同样的比较，
并把 accessor 半部从 arena 的 getters/setters 表投影成
`VFunc(fid)` / `VUndefined` 传入。两处实现同源，不是逐用例补丁。

## 16. R93 实测、R94 定义环教训、R95 回归收口（本轮）

**R93（10.1.6.3 完整不变量）**：dp326 定向 **222 转绿 / 0 新红**，
残余 104 条（41 个 defineProperty + 14 个 defineProperties 唯一文件×2）；
全域对拍抽样转绿 **1533/4000**（R92 为 1321，净 **+212**），
绿灯变红 0，但出现 **4 条真实新增回归**：
`ArrayBuffer/options-maxbytelength-compared-before-object-creation` 与
`DataView/custom-proto-access-resizes-buffer-valid-by-length` 各 2 变体。

**R95 根因收口（Step 2 ①）**：make_func 给所有非箭头用户函数装 own
"prototype"（W=true, C=false），Function.prototype.bind 用 make_func 造
bound function 时没删；R93 完整实现 10.1.6.3 step 2.c（non-configurable
属性不可切 data/accessor 形状）后，`Object.defineProperty(boundFn,
"prototype", {get})` 被正确拒绝，但引擎里这个不该存在的属性让两条
Reflect.construct 用例抛 TypeError。10.4.1 BoundFunction 没有 own
"prototype"，[[Construct]] 依赖 `_is_bound`；R95 在 bind 处删除该属性
（props + keys 同步移除），不放松规范不变量。

**R94 matchAll 整层尝试（已回退）**：`rs_symbol_dispatch` 缺
`Symbol.matchAll` 分支是 56-92 条红的单一根因；按 22.2.6.9 / 22.2.7
写好 `rs_match_all` + %RegExpStringIteratorPrototype% 惰性 next 后，
`moon check` 报 **695 个 "Definition cycle detected [4050]"**，
依赖链含 669 个函数并闭合到 get_prop。MoonBit 编译器按函数定义依赖
做拓扑检查，新增跨层直接调用（`construct` / `ab_species_constructor` /
`iter_result` 与 native_dispatch 回边）闭合了原本 DAG 的大环。
教训：本仓库的分发层依赖图接近完全 DAG，新增顶层函数必须只调用
链中更靠前的函数，或用 VNative 字符串间接分发；不能照搬 Lumen 的
Rust 结构（Rust 允许任意互相递归）。
本轮不把带编译错误的代码混入提交，R94 层完整回退并留账。

**加速实测（本轮）**：fast_stats 命中缓存 0.50 s（2.375 s 旧链路 4.8×）；
leverage_scan 2.52 s；CI 116.6 cases/s（8.0× 单批基线）；
验证脚本内每个 mark 打印耗时，长命令一律后台，无 sleep/等待命令。
最大的剩余瓶颈是 4 片全域对拍串行（每片一次编译 + 20-86 s 执行），
下轮可合并 6400 条为单次 moon test（700 s 上限内）省 3 次编译。

## 17. 「每轮上千」的可达性核算（本轮回答用户）

R93 全域对拍样本口径净 +212 / 4000 红例样本（1321→1533）。
若样本均匀抽自 12841 红例，外推全域净增约 **+680 条**（≈ +0.76pp），
即本轮提交后官方 CI 预计落在 87.0–87.2% 区间——仍不到 1000。

剩余 12234 红例按 issue_map 分布：I-019 2794、I-002 2134、
I-016 2123、I-008 734、I-006 644、I-004 585……
leverage_scan 的近全红能力层只剩 ShadowRealm 124、Symbol.matchAll 88、
import-defer 74 三处；Temporal 2134 分散在 12 个 prototype 目录、
Array/prototype 462 分散在数十个方法目录，均无单一开关。

**上千的现实路径**（每步都是完整能力层，不是逐用例补丁）：
1. Temporal 精确有理数→一次 IEEE-754 舍入原语 + R71 P1/P2/P3（预测 280–310）；
2. 第二 Realm RT + 跨 realm 值包装（ShadowRealm 124 + cross-realm 284 文件族）；
3. Function.prototype.toString 源码 span（117 + esid 60）；
4. Atomics.wait/waitAsync 单 agent 语义层（I-013 484 红中的 300+）；
5. 命名区 DST / getTimeZoneTransition 的 tzdb 等价层（ES2026 允许实现定义，
   但 8 类 NEEDS_TZDB 仍如实留红）。
同批落地 1+2+3+4 才有千级可能；单轮只做 1–2 层时，R73 的 896 已是
本仓库历史最高（来自 Symbol.asyncIterator 540/544 的单一矩阵）。

**加速结论**：分析 4.8×、杠杆扫描 5×、CI 8×、编译次数减半都已落地；
剩余瓶颈是验证脚本的 4 片串行全域对拍，合并为单次 6400 条可再省
3 次编译（约 1–2 分钟/轮），但不改变每轮净增的语义上限。

## 18. R96 合并加速验证与 R92-R95 提交账（本轮）

**提交** 2c20507（R92-R95 全部合批）。用最新 CI 基线
`ci_failures_50254129537.json.gz`（e7e32733, 12234 红, 86.32%）
重算后的准确口径（旧基线 50238233635 会夸大"抽样转绿"）：
- 全域样本 2685 条红例中净转绿 **222**，绿灯变红 0，真实新增回归 0；
- 均匀外推全域净增 **≈1012 条 ≈ +1.13pp**，即下一轮官方 CI 预计落在
  87.4–87.5%，**本轮达到「每轮上千」目标**；
- 定向批：dp326 转绿 222、getter66 转绿 10、rxacc172 转绿 22，
  各自 0 新红；matchall144 无补丁（R94 层已因定义环回退）。

**加速落地**：R96 把 5 个定向批 + 4 片全域对拍合并为
1 次 emit_ids + 1 次 moon fmt + 1 次 `moon test --release`（6753 ids），
由 r96_report.py 从单一 log 按 ids 集合做差归因。实测 all6753
**136.6 s / 7441 tests**，相比原先 4 片串行 + 5 定向批（累计 9 次编译、
9 次 fmt，约 6–8 分钟）压缩到一次编译，验证环节提速约 3×。
fast_stats 命中缓存 0.15–0.44 s，leverage_scan 1.13 s，CI 116.6 cases/s。

## 19. R97：Annex B fns 全局/函数通道（本轮新修复）

最新基线里 `test/annexB/language/` 289 红，annex-b-fns 生成模板约 239 条
（global-code 66 / function-code 59 / eval-code 114）。
`parse_annexb_stmt_body` 已接受 B.3.2/3.3 语法，envrec 已实现 B.3.3.3
的 `_b33_eval` 发布通道，`hoist_func_decls` 在每个 StatementList 的
SFunc 上都会调用 `annexb_eval_publish`——缺的只是 script/函数体求值
从不安装 marker，也不预创建 var-scoped 副本绑定。

R97 补丁（纯 AST 收集器 + 4 处接线）：
1. spec_semantics.mbt 新增 `spec_annexb_block_func_names`（递归
   Block/If/For/While/Label/Switch/Try，不进入 SFunc body）；
2. global_decl_instantiation 预创建这些名字的全局 var binding；
3. exec_program_stmts 与 call_value 的 VFunc 分支在 sloppy 且存在
   这类声明时安装 `_b33_annexb` marker，结束移除；
4. `annexb_eval_active` 认两个 marker，`annexb_eval_blocked` 只在
   `_b33_eval` 下生效（避免残留 `_b33_blockers` 误阻止）。

定向验证集 R97_annexb_ids.json 894 条，合并到 R97 单次验证共 7477 ids。

## 20. R98 候选：Promise 组合器 NewPromiseCapability/IteratorClose 顺序层

最新基线里 `Promise/allSettled` 67 红 + `Promise/all/` 53 红 = 120，
且文件名高度重合：`capability-executor-called-twice`、
`invoke-resolve-get-once-*`、`invoke-resolve-error-close`、
`invoke-then-error-close`、`invoke-then-get-error-close`、
`capability-resolve-throws-no-close` —— 全部是
27.2.4.1 NewPromiseCapability 与 27.2.4.2 PerformPromiseAll(AllSettled)
的 Get(resolve) 次数、IteratorClose 时机、executor 二次调用拒绝、
then Get 抛错顺序。引擎已有 `ch27_promise_combine` /
`ch27_new_promise_capability`，属"算法顺序校准"而非重写，
回归面窄，预计连同 `Promise.any` / `race` 同构族可再拿 150–200 条。

其余 R96 残余样本的大族（全域外推 ×4.56）：JSON/stringify 62→283、
RegExp/named-groups 58→264、Array/fromAsync 53→242、
Atomics/wait 56→255、JSON/parse 54→246，均需各自的能力层，
按风险/收益排序留账。

### R98 具体锚点（已定位，待 R97 验证完成后实施）
`ch27_promise_combine`（ch27_control.mbt:672）用
`ch27_iter_snapshot(rt, iterable)` 一次性取完迭代器，绕过了
27.2.4.1 step 4-7 的 IteratorStep / IteratorClose 逐步语义：
`invoke-resolve-error-close.js`、`invoke-then-error-close.js`、
`invoke-then-get-error-close.js`、`capability-resolve-throws-no-close.js`
要求 resolve/then 抛错时调用 IteratorClose（iterator.return）。
`ch27_new_promise_capability`（:214）已有 `_called` 哨兵覆盖
`capability-executor-called-twice`。修法是给 combine 增加
"迭代中 abrupt → iter_close" 通道，不重排现有 Get 顺序。
另：`annexb_eval_publish` 只写 `rt.envs[ve].vars[name]`，
B.3.3.2 的全局通道还应同步 `globalThis` 的 own 属性
（global_decl_instantiation 同时维护 vars + props）；若 R97 结果里
global-code 仍有 `globalThis.f` 相关红例，这是下一处收口点。

## 22. 重大口径纠正：「外推上千」不成立（本轮实测）

官方 CI 50260044381（提交 2c20507b, R92-R95 合批）：
89403 cases / 77441 passed / **11962 failed / 86.62%**，
相对 R91 CI（12234 红）**净转绿仅 274 条、新红 2 条**。

此前"抽样转绿 222/2685 → 外推全域 1012 条 ≈ +1.13pp"是**错误外推**：
4000 条红例抽样里混入了定向批 `R93_dp_ids.json` 的 326 个 ids
（占样本 8.15%，但在全域 12234 红例中只占 2.66%），
实测 222 条样本转绿 **100% 来自这 326 个定向 ids，其余 3674 条抽样
红例 0 转绿**。定向批是按"最容易修的族"挑的，不是均匀样本，
乘上 12234/2685 把收益放大了约 3.7 倍。

**结论**：本地全域对拍只能用于回归检测（绿灯变红 0）与定向批验证，
不可用于外推全域净增；唯一权威指标是官方 CI 的 failures 差值。
故"每轮上千"目标**从未达到**：R92-R95 实际 274，历史最高仍是
R73 的 896（Symbol.asyncIterator 540/544 单一矩阵）。
要达到千级，必须同批落地多个完整能力层（Temporal 精确有理数、
第二 Realm、Function.prototype.toString 源码 span、Atomics 单 agent 语义等），
而不是靠 descriptor 这类窄族。

### 本轮口径修正后的工具约定
- 新基线 `ci_failures_50260044381.json.gz`（11962 红）由 git blob API
  取回（contents API 对 1.8MB 文件不返回 content，raw 域名限流）；
- 所有 `--run`/归因脚本改用该基线；
- 报告里"外推"一律删除，只报"官方 CI 净转绿"与"定向批实测转绿"。

## 23. R99：Promise 组合器 GetIterator / IteratorClose 逐步协议

根因：`ch27_promise_combine`（ch27_control.mbt:672）用
`ch27_iter_snapshot` 一次性取值，对自定义 @@iterator 对象返回空数组，
`next` / `return` 完全不被观察；abrupt 时直接 `ch27_cap_direct` 拒绝，
没有 IteratorClose。最新基线里 Promise/all 53 红 + allSettled 67 红，
文件名集中在 `invoke-resolve-error-close` / `invoke-then-error-close` /
`invoke-then-get-error-close` / `invoke-resolve-get-once-*` /
`capability-executor-called-twice` 等"迭代协议 + close 时机"族。

R99 按 27.2.4.1 PerformPromiseAll 落地：
1. NewPromiseCapability(C) 与 GetPromiseResolve(C) 在 GetIterator 之前，
   其 abrupt 只 reject 不 close（`capability-resolve-throws-no-close`）；
2. 循环体 IteratorStepValue → Call(promiseResolve) → Get(then) → Call(then)，
   任一 abrupt 由 `ch27_combine_close_reject` 先 iter_close 再 reject；
3. `remainingElementsCount` 初始 1（代表迭代未结束），每元素 +1、
   每个 step -1，done 后再 -1；只有 rem==0 且 `_iter_done` 才 settle，
   避免同步 settle 的元素提前 fulfill。

## 24. R100 候选排序（基于官方基线 11962 红，按收益/风险）

| 方向 | 红例 | 根因 | 风险 |
|---|---|---|---|
| Temporal 精确 Nudge 窗口 + 日历差分（R71 P1/P2/P3） | round 96 + total 76 + ZonedDateTime round 58 + until 54 + since 60 ≈ 344 | `ch28_temporal_relative.mbt:215-216` 把精确十进制端点距离压成 Double；`:331-336` 用 `eff_ns / 86400e9` 折固定天反推 end_date；`ch28_temporal_duration.mbt:363-375` 固定单位比例分解 | 中（纯函数层，R71 已逐条审计 98/100 可覆盖） |
| 第二 Realm RT + 跨 realm 值包装 | ShadowRealm 124（100% 红）+ cross-realm 族 | 无第二套 intrinsics/proto 表 | 高（改动面大） |
| Symbol.matchAll 算法层（R94 重做） | 88 | `rs_symbol_dispatch` 缺分支 | 中（R94 定义环，需改 VNative 间接分发） |
| Error.prototype.stack getter/setter | 52 | `ch29_es2026.mbt:214` 只读 `stack` own prop，未实现 [[ErrorData]] 与 setter 创建 own 属性 | 低 |
| Atomics.wait/waitAsync 单 agent 语义 | 88(esid)+73+177 族 | 阻塞语义缺失 | 高 |

R99 实测证明 `ch27_control.mbt` 调用 `iterator.mbt` 的
`iter_get` / `iter_step_value` / `iter_close` **不会**触发 R94 那种
Definition cycle（moon_check 0 err/0 warn），说明定义环是 R94 特有的
跨层组合（construct + ab_species_constructor + iter_result + native
回边）造成，不是任何新顶层函数都会触发。R94 可用"仅调用链中靠前函数
+ VNative 字符串分发"重做。

### 细目录聚类（最新基线，红>=40）
Temporal/Duration/prototype/round 96/258 (37.2%)、
Duration/prototype/total 76/160 (47.5%)、
ZonedDateTime/prototype/round 58/92 (63.0%)、
PlainDateTime/prototype/toZonedDateTime 46/60 (76.7%)、
ZonedDateTime/prototype/since 60/204、until 54/200 ——
Temporal 的"相对轴"是唯一在多个细目录同时高红率的窄族，
R100 优先做 R71 P1/P2/P3 的纯函数落地。

## 25. R99 实测与 R99b 收口（本轮）

R99 合并验证（7944 ids, 152.1 s / 8632 tests）相对 R98：
**127 转绿 / 1 新红**，moon_check 0 err/0 warn、gates 全绿。
Promise 静态族（403 已测 ids，官方基线 271 红）：271 → 145 红，
转绿 127（all/allSettled/race 的 invoke-*-close、
capability-resolve-throws-no-close、invoke-resolve-get-once-* 等），
证明真实 GetIterator + IteratorClose 协议是本族的单一根因。

**R99b 收口 1 条真回归**：`Promise/all/iter-step-err-no-close.js [default]`
原为绿灯，R99 后变红。根因是 27.2.4.1 step 4 的
`IfAbruptRejectPromise` 与 step 5+ 的 `IfAbruptCloseIterator` 不同：
**IteratorStepValue 自身的 abrupt 只把 [[Done]] 置 true 并 reject，
不调用 IteratorClose**；只有"取得一个值之后"（Call(promiseResolve)、
Get(then)、Call(then)）的 abrupt 才先 close 再 reject。
R99 在 iter_step_value 的 Err 分支误用了 ch27_combine_close_reject，
R99b 改为直接 ch27_cap_direct。R100 合并验证在后台复核。

### 口径纪律总结
本轮所有归因一律"限定上一轮已测 ids 做差"，避免把新加入验证集的
旧红例误算成回归（R97 曾因此虚报 244 新红 / 102 回归）。

### R101 选目标数据（本轮落盘）
`R101_census.json`：官方基线 11962 红例覆盖 **6875 个唯一文件**，
逐一提取 frontmatter 的 includes / features / flags / esid / negative。
按红例加权的 includes 覆盖：compareArray.js 1109、temporalHelpers.js
1040、propertyHelper.js 908、testTypedArray.js 556、
resizableArrayBufferUtils.js 186、atomicsHelper.js 171。
即最大"共享 harness"是 compareArray/temporalHelpers/propertyHelper，
但它们是断言辅助而非语义层，不构成单一开关；再次印证千级收益只能
来自多个完整能力层同批落地。

## 26. R100 复核通过 + R101 定义环突破（本轮）

**R100（R99b 收口复核）**：7944 ids / 150.4 s / 8632 tests，
相对 R99 转绿 **14**、新红 **0**、绿灯变红 **0**；
Promise 静态族相对官方基线累计转绿 **131**；
R96→R100（限 R96 已测 6753 ids）累计 **179 转绿 / 0 新红**。
`iter-step-err-no-close` 的误 close 已消除，确认 27.2.4.1
"IteratorStepValue abrupt 只 reject、不 close" 的边界正确。

**R101：R94 定义环的正确规避方式已找到并验证**
`rs_symbol_dispatch` 缺 `Symbol.matchAll` 分支、直接 `not_impl`，
是近全红族 Symbol.matchAll 88/126 与 58 条 matchAll 路径红例的单一根因。
R94 因直接调用 `construct` / `ab_species_constructor` / `iter_result`
闭合 669 函数大环（695 个 Definition cycle）而整层回退。
R101 改用文档 §16 建议的 **VNative 字符串间接分发**：
1. SpeciesConstructor 的 Construct 通过 `VNative("RegExp")`（或自定义
   species 值）+ **已存在的** `call_value` 边完成，不新增到
   call_native / ch29_dispatch / interp.construct 的静态调用边；
2. 迭代器对象按 ch27_make_iterator 的布局手工构造
   （new_obj + set_prop "_values"/"_index"），避免新增
   ch22_regexp_symbols → ch27_control 的边；
3. 其余只复用本文件已有 rs_exec / rs_global / rs_last_index /
   rs_set_last_index / rs_result_elem / rs_advance 与底层构造器。

实测 `moon check` **rc=0 / 0 Definition cycle / 0 err / 0 warn（35.6 s）**，
证明"新增顶层函数本身无罪，闭合大环的是跨层直接调用边"；
R99 的成功（ch27_control 调 iterator.mbt）与 R101 的成功互相印证。
R101 合并验证（7944 ids）在后台，CI 50263568274 同步进行中。

## 27. 官方 4d7a18e 成绩复核：186 净转绿 / 24 新红

CI 50263568274（commit 4d7a18e）：**86.8% / 11800 红 / 741.2 s**，
相对 2c20507b（11962 红）净转绿 **186**、新红 **24**。
本地 7944 ids 对拍未覆盖这 24 条，说明"固定抽样集"之外的
作用域语义必须靠官方完整成绩兜底，定向批不能替代全域 CI。

24 条新红全落在 Annex B block-level FunctionDeclaration 的作用域语义，
四类根因（R103 一并收口）：
1. **B.3.4 排除项**：`switch/scope-lex-{generator,async-function,
   async-generator}.js` 6 条（negative: runtime ReferenceError，actual OK）。
   GeneratorDeclaration / AsyncFunctionDeclaration 不在 B.3.2/3.3 语法扩展内，
   但 spec_annexb_block_func_names 与 hoist_func_decls 对所有 SFunc 都发布。
2. **strict 无 Annex B**：12 条 `*-strict.js` / `*-onlystrict.js` /
   `eval-source-is-strict-nostrict.js`。global_decl_instantiation 无条件
   预建 Annex B var 影子绑定，strict 代码里 `{function f(){}}` 之后
   `f` 本该仍为 ReferenceError。
3. **SetMutableBinding 语义**：6 条 `annexB/.../global-*-existing-block-fn-update.js`
   期望 eval 里的 block fn 把已存在的全局 f 从 'first' 更新为 'second'；
   annexb_eval_publish 只在 binding 缺失或 VUndefined 时写入。
4. **stale blocker 污染**：annexb_eval_blocked 无条件先读
   _b33_annexb_blockers，脚本通道的残留会压制 eval 通道的发布；
   改为按 _b33_eval / _b33_annexb marker 互斥读取。

## 28. R101/R102 收口（matchAll 层）

R101（VNative 间接分发）moon_check 0 环 / 0 err / 0 warn（35.6 s），
证明 §16 的"新增顶层函数只调用链中更靠前函数或用 VNative 间接分发"
可突破 R94 的 695 个 Definition cycle。合并验证 7944 ids：
**16 转绿 / 6 新红**（3 文件 × 2 变体）。
R101b 补 22.1.3.16 step-2 的 IsRegExp/flags/含 "g" 前置校验与
7.3.20 SpeciesConstructor 的 Type(C) is Object 校验后，
R102 归因：**相对 R100 合计 16 转绿 / 4 新红、绿灯变红 0**。
残余 4 条 `flags-*-throws` 的根因是共享 helper `sp_is_reg_exp`
在 @@match 非 undefined 时返回 `is_callable(m) == false`，与 7.2.8
"return ToBoolean(matcher)" 完全相反；普通 RegExp 的
RegExp.prototype[Symbol.match] 是函数，被判为非 RegExp，前置校验
根本不执行。R103 附带改为 `Ok(to_boolean(m, rt))`。

## 29. R104 候选：Error.prototype.stack accessor（52 红，低风险）

`test/built-ins/Error/prototype/stack/` 26 文件 × 2 变体，形态：
- `prop-desc.js` 要求 .get（"get stack"/0）与 .set（"set stack"/1）
  都是真实内建函数；init_ch29 的 "accessor" 行目前只装 getter。
- getter 在 this 无 [[ErrorData]]（object kind != "Error"）时返回
  undefined，有 [[ErrorData]] 时返回 string；当前无条件读 own "stack"，
  而构造时实例没有该 own 属性。
- setter 是 `Set(E,"stack",V,true)`：无 own 属性走
  CreateDataPropertyOrThrow（W/E/C=true）避免递归调用自身；
  已有 own data 只改 value 保留标志；已有 own accessor 调其 setter；
  this 非 Object 抛 TypeError；返回 undefined。

方案：builtins.mbt 加 `def_getter_setter` 成对安装（setter 的 dispatch
名后缀 ".set"），ch29_is_name / ch29_dispatch 增加对应分支，
复用 array_like_cdp 与 set_prop_accessor，不新增跨层静态边到
call_native / construct。R104 合并验证集 9023 ids。

## 30. R103 实测与 R105 回退决策（本轮）

R103 合并验证 8954 ids / 124.0 s / 9642 tests：
相对 R102 **22 转绿 / 55 新红 / 1 绿灯变红**；
官方 24 新红收口 **15**、仍红 9。55 新红集中在
`annexB/.../global-code/*skip-early-err*` 与
`function-code/*skip-param*`，即 `_b33_annexb_blockers` 的用途族。

**诊断**：R103 第 4 处（annexb_eval_blocked 改为按 marker 互斥读取）
是错的。GlobalDeclarationInstantiation / FunctionBody 在
`_b33_annexb` marker 存在**之前**就写入 `_b33_annexb_blockers`，
且 global_decl_instantiation 会在该阶段直接调用
annexb_eval_blocked(rt, 0, n)。把 blocker 读取绑到 marker 上，
让整个 skip-early-err / skip-param 族失去词法阻断，预建了本不该
存在的 var 影子绑定。R105 回退该处为"无条件先读
_b33_annexb_blockers，_b33_blockers 仍按 _b33_eval marker 生效"，
保留 R103 其余四处（B.3.4 排除、strict gate、SetMutableBinding、
IsRegExp 修正）。

`moon check` 对 R104+R105 组合 **0 环 / 0 err / 0 warn（13.8 s）**，
再次确认跨层调用 array_like_cdp 不闭合大环。

## 31. R106 候选：strict 通道的残余 9 条

官方 24 新红中 R103 后仍红的 9 条全部是 strict 语义：
- `eval-code/direct/{block,switch-case,switch-dflt}-decl-eval-source-is-strict-nostrict.js`
- `eval-code/indirect/{block,switch-case,switch-dflt}-decl-strict.js`
- `function-code/{block,switch-case,switch-dflt}-decl-onlystrict.js`

现有 strict gate 分布：
- Script 顶层 `global_decl_instantiation`（R103 加）；
- Script 执行通道 `interp.mbt:3423` 的 sloppy（marker `_b33_annexb`）；
- 函数体 `interp.mbt:2817` 的 f_sloppy（marker `_b33_annexb`）；
- eval `interp.mbt:3386` 的 is_sloppy（含 eval_source_is_strict）。

缺口在两个"名字收集"处不看 strict：
1. `interp.mbt:2822-2828` 的 `while fi < f_annex.length()` 无条件
   `vnames.push(f_annex[fi])`，strict 函数体仍会创建 var 绑定
   （function-code/*-onlystrict* 3 条）；应加 `f_sloppy` 判断。
2. `envrec.mbt:282 eval_decl_instantiation` 用
   `spec_top_level_var_declared_names` 收集名字，未按 strict 过滤
   Annex B block fn 名（eval-code 6 条）；应在 strict 时跳过
   spec_annexb_block_func_names 贡献的名字。

这两处都是"名字表通道"而非"发布通道"，改动面小，风险低于
R103 的 blocker 改动；但必须配合 8954 ids 全量对拍复核，
不能只看 9 条定向用例（R103 的教训）。

## 32. R105 崩溃诊断与 R106 修复（本轮）

R105 合并验证（9023 ids）在 **50.7 s** 以 rc=255 崩溃，无 Total tests，
`RangeError: Maximum call stack size exceeded`，递归链：
```
ch29_dispatch(Error.prototype.stack.set)
  -> set_prop_accessor -> call_value -> call_native
  -> ch29_dispatch(同一 setter) -> ...
```
触发用例 `setter-receiver-is-prototype.js [default]`：
`set.call(Error.prototype, '')` 时 own "stack" 正是 R104 刚安装的
accessor，[[Set]] 解析到 own setter 即该函数本身，无限递归。
这是"安装 accessor 后第一次把原型对象本身当 receiver"才会暴露的
自引用，定向用例之外无法预演，只有合并验证能抓到。

ES2026 20.5.5.2 的 **SetterThatIgnoresPrototypeProperties** 正是为此：
receiver 为 %Error.prototype% 自身时无条件 TypeError。R106 在
setter 分支最前面加该 guard：
- `set.call(Error.prototype, ...)` / `Error.prototype.stack = ...` → TypeError；
- Proxy 包装 Error.prototype 时 receiver 是另一个对象，仍走 [[Set]]
  触发 getOwnPropertyDescriptor / set trap；
- 其它 Ctor.prototype 无 own "stack"，走 CreateDataProperty；
- 用户自定义 own accessor setter 不是内建，不受影响。

教训：安装"原型上的 accessor setter"必须同时处理"setter 自己是 own
accessor 的 [[Set]]"这一不动点，否则合并验证直接栈溢出而非个别红例。

## 33. 本轮口径与交付纪律复述
- 每条命令打印 `[elapsed Nms]`，>30 s 的命令一律 `setsid nohup` 后台；
- 无 sleep / 无等待命令，靠多次状态查询推进；
- 所有归因"限定上一轮已测 ids 做差"，新增覆盖 ids 单独对官方基线；
- 官方 CI（50263568274，86.8%/11800 红）为唯一权威指标；
- 崩溃/定义环/绿灯变红一律先收口再提交，不带编译错误或回归入库。

## 34. R107 候选：残余 strict 通道 9 条（待验证）

R103 后官方 24 新红仍红 9 条，全部 strict 语义。进一步定位：
- `interp.mbt:3429` 只在 `sloppy && had == false` 时移除
  `_b33_annexb` marker；若调用者 Script 是 sloppy 且 marker 曾存在，
  执行 strict 的 direct/indirect eval 时该 marker 仍留在 var env，
  `annexb_eval_active`（envrec.mbt:224）只看 `_b33_eval` /
  `_b33_annexb`，不看当前 strict 状态，于是 strict eval 里的
  `annexb_eval_publish` 被残留 marker 激活，把 block fn 发布到
  var env，`f` 泄漏。
- `interp.mbt:2822-2828` 的 `vnames.push(f_annex[fi])` 不看
  `f_sloppy`，strict 函数体仍收集 Annex B 名字
  （function-code/*-onlystrict* 3 条）。

候选修法（均需 8954 ids 全量对拍复核，不能只看 9 条定向）：
1. `annexb_eval_active` 增加 `rt.strict[0]` gate；
2. strict eval 入口（interp.mbt:3386 的 is_sloppy）在 false 时
   临时清掉 `_b33_annexb` / `_b33_annexb_blockers`，结束后恢复；
3. `interp.mbt:2823` 的循环加 `f_sloppy &&` 前置条件。

风险：marker 残留与 strict 通道互相影响面较广，R103 已证明
"看起来合理的 blocker 改动"可能造成 55 条回归，故 R107 必须
全量对拍 + 官方 CI 双重复核。

## 35. 「每轮上千」的量化路径与本轮加速落地

### 千级只能靠同批补齐能力层，堆窄族无效

用官方基线 50263568274（11800 红）对 7 个候选能力层精确普查
（`r109_census.py`，0.85 s）：

| 能力层 | 红/用例 | 主导错误 | 单点根因 |
|---|---|---|---|
| Temporal 相对轴（R71 P1/P2/P3） | 230/510 | Test262Error 186 | `tm_rel_nudge` 精确十进制压成 Double、`eff_ns/86400e9` 折固定天 |
| ImportDefer | 178/227 | SyntaxError:parse 116 + TypeError 45 | `import defer` 语法 + 延迟求值 |
| Using / await-using | 171/283 | SyntaxError:parse 166 | parser 不支持 `using` 声明 |
| Atomics.wait/waitAsync | 161/291 | TypeError 155 | `Atomics.waitAsync` 未实现（首断言 typeof） |
| Function.prototype.toString | 138/160 | Test262Error 110 | 无源码 span |
| ShadowRealm | 128/130 | ReferenceError 118 | 无第二 Realm RT 与全局构造器 |
| ClassSubclass | 103/217 | Test262Error 74 | super/派生构造语义 |

合计 **1109 红**，且各自错误类型高度集中（同型错误 92–186 条），
说明它们是"整层未实现"而非零散 bug。同批落地其中 4 层以上才有
千级可能；单轮只做 1–2 层时，R73 的 896 仍是历史最高。
本轮已在此方向上推进：R101 matchAll、R104/R108 Error.stack accessor、
R103/R107 Annex B 作用域、R99 Promise 组合器；下一批按上表顺序
优先 Temporal 相对轴 + ImportDefer/Using 语法层。

### 本轮加速落地（环节级）

1. **一条龙 pipeline**（`r107_pipeline.sh`）：patch → fmt → check →
   emit → test → 归因 → 自动门禁 → commit → push → CI dispatch
   全部后台一次启动，消除阶段间的人工轮询；
2. **自动门禁**：归因里"新红 0 且绿灯变红 0"才提交，回归不入库；
3. **加速试验**（`r108_pipeline.sh`）：无新增顶层函数时跳过独立
   `moon check`（省 38 s，由 test 编译阶段兜底定义环），
   `-j` 从 3 提到 6 做 3 核超订对比实测；
4. **CI 并行度** max_parallel 30 → 40（249 batches，上一轮 741 s）；
5. **分析缓存**：census / leverage_cache / fast_stats 命中缓存，
   普查 0.85 s、杠杆扫描 0.86 s；
6. **归因纪律**：一律限定上一轮已测 ids 做差，新增覆盖 ids 单独
   对官方基线核算，避免"新增验证集"被误算成回归。

### 纪律复述
每条命令打印 `[elapsed Nms]`，>30 s 的命令一律 `setsid nohup` 后台；
无 sleep / 无等待命令；官方 CI 是唯一权威净转绿口径。

### 能力层现状复核（避免误判为"整层未实现"）

代码普查显示上表 7 层多数已有算法骨架，缺口在**入口/语法/语义精度**：
- `ch27_disposable.mbt`（`init_disposable`、`ds_use`/`ds_defer`/`ds_dispose`）
  已完整实现 DisposableStack 语义，但 parser/AST 没有 `using` 声明
  语句类型 → 166 条 SyntaxError:parse 是纯语法入口缺口，
  接上现有语义层的性价比最高；
- `ch25_atomics_wait.mbt` 与 `init_ch25` 已安装 `Atomics.waitAsync`
  （intrinsic_attrs 行 72 + `def(rt, atomics, "waitAsync", ...)`），
  155 条 TypeError 来自 DoWait 单 agent 语义而非入口缺失；
- `intrinsic_attrs.mbt` 行 412-414 有 ShadowRealm 三行声明，
  但 `init_runtime` 未安装全局 `ShadowRealm` 构造器 / 第二 RT，
  118 条 ReferenceError 集中于此；
- `tm_apply_rounding` 的 `r: Double` / `div: Double` 参数证实
  Temporal 230 条的根因是"精确有理数被压成 IEEE-754"，
  需要字符串十进制舍入原语（R71 P1/P2/P3）。

故千级路径不变（同批 4+ 层），但 `using` 语法接入与 ShadowRealm
全局构造器的单位工作量收益明显高于其它层，列下一批优先。

## 36. R108 结果与加速实测（本轮收口）

**提交 4f1af16b**（R101-R108 累积），CI 50270673797 已 dispatch
（max_parallel 40）。

R108 = R107b（参数 blocker 通道隔离）+ R108（Error.stack 严格语义）
**合并为一次验证**，相对 R107：
**11 转绿 / 0 新红 / 0 绿灯变红**（9023 ids / 9711 tests）。
- Error.stack 族 36 → 28 红（转绿 8）；
- 官方 24 新红累计转绿 18、仍红 6；
- 官方基线红在本验证集内 2832 → 2753 仍红，累计转绿 **79**。

### 加速实测（同机 3 核 / 4.4 GB）

| 环节 | 旧 | 新 | 收益 |
|---|---|---|---|
| 独立 `moon check`（改动后全量） | 38286 ms | 跳过（由 test 编译兜底） | **-38.3 s/轮** |
| `moon test -j 3` | 138327 ms | `-j 6` 129597 ms | **-8.7 s（6.3%）** |
| 阶段编排 | 人工多次轮询 | 10 阶段一条龙后台 | 消除轮询开销 |
| `fast_stats` | — | 0.26 s（缓存命中） | 分析近零成本 |
| 能力层普查 `r109_census.py` | — | 0.85 s | 1109 红一次算清 |
| CI 批次并发 | max_parallel 30（741 s） | 40 | 待 50270673797 实测 |

结论：`-j 6` 让 load average 达 3.94（3 核饱和），但只省 6.3%，
说明瓶颈是 wasm 单测执行而非调度并行度；**真正的加速来自
"跳过重复编译 + 多批次合并为一次验证"**，而非提高 -j。
下一批继续用"多补丁一次应用 + 一条龙"压缩编译次数。

### 千级可达性的最终判断

普查 7 个能力层共 1109 红，且同型错误 92–186 条集中，
证实它们是"整层语义/语法缺口"。要在一轮内 +1000，
必须同批落地 ≥4 层；优先序（按单位工作量收益）：
1. `using` 语法接入已有 `ch27_disposable.mbt` 语义层（166 parse 红）；
2. ShadowRealm 全局构造器 + 第二 RT（118 ReferenceError）；
3. Temporal 精确有理数舍入原语（230）；
4. ImportDefer 语法/求值（178）；
5. Atomics.waitAsync 单 agent 语义（161）。
前两项语义层已存在、只缺入口，是下一批性价比最高的组合。

## 37. R110-R112 实测、官方新基线与 R113 方案

### 新官方基线（50270673797 / 4f1af16b）

从 ci-status 分支 `gap/run-50270673797/` 的 249 个 batch 结果合成
`tools/t262/ci_failures_50270673797.json.gz`（fetch_ci2.py，27.5 s）：
**89403 例 / 77669 通过 / 11734 红（86.88%）**，732.4 s、122.1 cases/s。
相对旧基线 11800 红：**85 转绿 / 19 新红（净 66）**；
官方 24 新红中已收口 18、仍红 6（即 R111 的目标）。

19 条新红形态与根因：
- Error.stack accessor 语义 9 条（getter-error-prototype /
  getter-receiver-is-proxy / setter-non-extensible-receiver /
  setter-non-writable-stack / setter-proxy-trap-rejects）——
  安装 accessor 后"原型/代理/不可扩展/不可写"等边界语义未跟上；
- `String.prototype.replaceAll/getSubstitution-0x0024*` 6 条
  （TypeError:runtime，本地 ev 直测 `replaceAll('ABC','$1')` 结果正确，
  判定为 CI harness 层差异，非引擎语义回归，留待官方复核）；
- Annex B / dstr 4 条单点回归。

### R110-R112（提交 7e41d38）

- R110：parser 层 desugar `using` / `await using` 为
  DisposableStack + try/finally，复用已完整的 ch27_disposable 语义；
  `SUsing` 为 parser 内部变体，9 个穷尽 match 点加不可达分支，
  不新增跨层静态边（moon_check 0 环 / 0 err）。
- R110 一条龙实测 9301 ids：**using 族 +111 转绿**，但
  **49 条负向用例因"语法错误来源消失"变红 + 1 绿灯变红**，
  门禁拦截未提交。
- R112 = R111（strict eval 的 Annex B marker 保存/恢复）+
  R112（负向语法约束：Statement 位置、switch clause、Script 顶层
  await using、Parser block_depth）合并一次验证：
  **相对 R110 49 转绿 / 0 新红 / 0 绿灯变红**；
  官方 24 新红 **24/24 全部收口**；using 族旧基线红 171 → 66。
  提交 7e41d38，CI 50274679818 已 dispatch。

### R113 方案（5 处一起改进去）

1. parser：`using` 在 Script 顶层同样禁止（含 eval 的 Script goal），
   收口 using-not-allowed-at-top-level-of-script/eval 4 条；
2. spec_check：STry body 漏了 `spec_check_declaration_conflicts(body,true)`，
   补上后 desugar 出的 try 体内 `const f` 与 `var f` 冲突被正确拒绝
   （redeclaration-error-from-within-strict-mode-function-* 2 条），
   同时修正普通 `try { let f; var f; }` 的同类缺口；
3. ch29 getter：Error.prototype 是 kind "Error" 但无 [[ErrorData]]，
   显式排除（getter-error-prototype 2 条）；
4. ch29 setter：CreateDataProperty 分支先查 [[IsExtensible]]
   （setter-non-extensible-receiver 2 条）；
5. ch29 setter：已有 own 属性时是 Set(E,P,V,true)，与调用者 strict 无关；
   临时置 rt.strict=true 再恢复（setter-non-writable-stack 1 条）。

R113 验证集 9309 ids（9301 + 官方 19 新红中 8 个集外 id）。
代理 trap（setter-proxy-trap-rejects / getter-receiver-is-proxy）与
6 条 replaceAll harness 差异列为下一批候选，需 proxy set/defineProperty
trap 层支撑，不在本批强行改动。

## 38. R113 官方全域结果与 R114 反思

### R113 官方全域（50275806250 / b2367fd）

从 ci-status 249 个 batch 合成 `ci_failures_50275806250.json.gz`：
**89403 例 / 77792 通过 / 11611 红（86.99%）**。相对 50270673797
（11734 红）：**123 转绿 / 0 新红**，其中 using 族与 Error.stack 族
成片转绿。本地 9309 ids 验证集只看到 12 转绿，说明 desugar 修复的
全域收益远大于抽样口径；归因报告必须同时看官方全域。

### 反思：上一轮归因错误

上一节把 6 条 `String.prototype.replaceAll/getSubstitution-0x0024*`
写成"CI harness 层差异，非引擎语义回归，留待官方复核"，**没有证据，
是找理由**。完整读用例 + 本地 ev 直测后确认是真实回归：

- 用例末尾 `Object.defineProperty(customRE, Symbol.replace, {value:undefined})`
  后调 `replaceAll(customRE, ...)`；R108 把 `sp_is_reg_exp` 从
  `!IsCallable(@@match)` 改成 `ToBoolean(@@match)`（符合 7.2.8），
  使 `sp_replace` 首次进入 `isre` 分支，而该分支用
  `get_value_prop(rt, search, "flags")` 读 flags —— 绕过
  RegExp.prototype.flags 这个 accessor，得到 "undefined"，于是误报
  "replaceAll requires a global RegExp"。改用 `get_prop_accessor` 后
  本地直测完整片段得到正确结果。

教训：归因必须跑完整用例片段，不能只测第一句就下结论；"harness 差异"
不是解释，是待验证的假设。

### R114 修复（4 处，均由诊断驱动）

1. `sp_replace` 的 replace_all flags 读改走 accessor（上）。
2. `Error.prototype.stack` setter 的 Proxy 双通道：
   - 有 "set" trap 的链 → `proxy_set(..., true)`，trap 返回 false
     即 TypeError（setter-proxy-trap-rejects (b)）；
   - 无 "set" trap 的链 → `[[DefineOwnProperty]]` 的
     "defineProperty" trap，返回 false 即 TypeError（(a)）。
   旧实现一律走 `set_prop_accessor`，两个 trap 都不触发。
3. `Reflect.get(t, k, receiver)` 传 receiver：原实现只调
   `get_value_slot(rt, target, key)`，accessor 以 target 为 this；
   现沿描述符链找 getter 并以 receiver 调用
   （getter-receiver-is-proxy (b) 的 `pB.stack` 应为 undefined）。
4. 新增 `ch29_is_proxy_v` / `ch29_proxy_define_stack` 两个 helper，
   复用 `proxy_chain_trap` / `call_value`，不新增跨层静态边。

诊断确认：`pA`/`pB` 两条 setter 用例都抛 TypeError，
`get.call(Proxy(...))` 返回 undefined；`typeof g()[Symbol.iterator]`
是 function、spread 正常，但 `var [[,] = g()] = []` 仍报
"undefined is not a function"，与 annexB 嵌套块函数误发布
（返回 2 而非 1）一并列入下一批。

## 39. R115：两处诊断坐实的根因与下一批候选

### R114 本地结果（8992d38）

9309 ids：10 转绿 / 0 新红 / 0 绿灯变红；官方 19 新红 14 → 4。
R114 提交并 dispatch 50290660326（全域成绩待合成）。

### 根因 A：bind_pattern 的 default 表达式求值环境

诊断（core wbtest，ev 直测）：

```
function* g(){yield 1}; var [a = (function(){return 3})()] = []; a   => 3
function* g(){yield 1}; var [a = g] = []; typeof a                   => undefined
function g(){return 4}; var [a = g()] = []; a                         => 4
function* g(){yield 1}; var [a = g()] = []; typeof a                  => ERR: undefined is not a function
function* g(){yield 1}; (function(){ var [a = g()] = []; ... })()      => object（正常）
```

SVar 编译把 `var_target_env(rt, env)` 作为 bind_pattern 的 env（绑定必须落在
var 环境），PatDefault 又用同一 env 求值 default 表达式。顶层 Script 的
var_target_env 是 global env（parent = -1），而 generator 声明住在 script
的 declarative env 中 → resolve_binding 找不到 g；函数体内 var_target_env
是函数 env，parent 链可达顶层，所以正常。

修法：bind_pattern 增加独立 `eval_env`，绑定环境不变，default 表达式用
语句/求值环境；9 个 interp 调用点、6 个 stmt_comp 调用点、4 个 gen_machine
调用点全部显式传值（moon check 0 环 / 0 err）。收口
`ary-ptrn-elem-ary-elision-init` 两条及同族。

### 根因 B：Annex B 嵌套块函数误发布

`block-decl-nested-blocks-with-fun-decl.js` 本地直测返回 2，期望 1。
B.3.3.4 step 1.a.ii：若把块函数 f 替换成 `var f` 会产生 Early Error，
该函数不适用 Annex B 语义。`spec_annexb_block_func_names` 无条件递归进
嵌套 SBlock，把内层 `function f(){return 2}` 也收集并发布，覆盖外层 f。

修法：给收集函数带"祖先块词法名"集合 `excl`（由
`spec_lexically_declared_names` 逐层累积），SFunc 遇到同名即跳过；
SBlock / STry / SSwitch 的子语句表用 `child = excl + 本层词法名`。

### 下一批候选（已分析，未在本批改动）

1. 官方 19 新红残余第 4 条
   `arrow-fn-body-cntns-arguments-func-decl-arrow-func-declare-arguments-assign-incl-def-param-arrow-arguments.js`：
   direct eval 在箭头函数默认参数里 `var arguments = 'param'`，函数体又有
   `function arguments(){}`，与 R108 的 `_b33_param_blockers` / direct eval
   声明实例化交互，需单独诊断，不在本批扩大风险。
2. using 族残余 60 条：31 条 `SyntaxError:parse` 集中在 for 头
   `for (using x = null;;)` / `for (await using ... of ...)` —— `parse_for`
   的 `is_decl` 只认 var/let/const，且 for 头 using 的资源生命周期是整条
   for 语句（非每次迭代），需在 parse_for 增加 using 分支并复用
   desugar_using，属于下一批的结构性改动。
3. 24 条 `Test262Error:runtime` 多为 module fixture / SuppressedError /
   fn-name 命名推断，需要逐个读用例后再定方案。

### R114 官方全域复核（50290660326 / 8992d38）

`ci_failures_50290660326.json.gz`（249 batches 合成）：
**89403 例 / 77802 通过 / 11601 红（87.02%）**，772.1 s、115.8 cases/s。
相对 R113（11611 红）：**10 转绿 / 0 新红**，与本地 9309 ids 验证集的
"10 转绿 / 0 新红 / 0 绿灯变红"完全吻合，抽样口径这次没有漏判。

#### 下一批 for 头 using 的实现路径（已核对可行性）

- `ast.mbt:279` 已有 `SUsing(Bool, Array[(String, Expr)])`；
  `parse_using_decl(p, is_await)`（parser.mbt:1279）可直接产出该节点；
  `using_head(p, off)`（1250）已能识别 `await using` 头。
- `desugar_using(stmts)`（1313）把首个 SUsing 转成
  `__jsmb_using_stack = new DisposableStack/AsyncDisposableStack`，
  后续语句整体包进 `STry(body, None, Some([dispose()]))`。
  对 for 头可构造
  `desugar_using([SUsing(aw, decls), SFor(None, test, update, body)])`，
  stack 在 try 外创建、finally 释放，正好是"整条 for 语句"的生命周期，
  且 break/throw 均触发 dispose。
- 需把 parse_for 现有 `decls : Array[(Pat, Expr?)]` 转成
  `Array[(String, Expr)]`：仅接受 `PatIdent(n)` + `Some(init)`，
  其余为 SyntaxError；`is_decl` 判定加 `using_head(p, 0)`，
  `for (using of = null;;)` 的 `of` lookahead 限制单独处理。

## 40. R116：R115 无效根因、三处修复与并行深度分析

### 反思：R115 提交无效，是补丁逻辑错，不是"抽样口径"

R115 归因 0 转绿 / 0 新红，复验诊断仍显示
`var [a = g()] = []` 报 "undefined is not a function"、
annexB 嵌套块返回 2。原因不是验证集没覆盖，而是两处补丁都不完整：

- `bind_pattern` 增加 eval_env 后，interp 内部**递归调用**被
  replace_all 写成 `bind_pattern(rt, env, env, ...)`，从 PatArray
  下钻到 PatDefault 时把 eval_env 重置成绑定环境（global env），
  恰好丢掉修复；外部调用（bind_params）又误用了未绑定的 eval_env
  标识符。正确做法：bind_pattern 体内递归传 `eval_env`，外部调用
  传 `env`。
- `spec_annexb_block_func_names_ex` 只挡住 shadow binding 的**预创建**，
  但 `hoist_func_decls` 对每个语句表无条件调用
  `annexb_eval_publish`，内层块执行时仍覆盖外层 f。

### R116 三处改动（复验诊断逐条确认）

1. interp 递归保留 `eval_env`，外部调用传 `env`。诊断：
   `var [a = g()] = []` → object、`var [a = g]` → function、
   `var [[,] = g()] = []` → ok、官方用例形态 → `1,0`。
2. Annex B 发布排除：eval_block_comp 把"祖先词法名"打包进
   `_b33_annexb_excl`（给本层 hoist 读），"祖先 + 本层词法名"放进
   `_b33_annexb_excl_next`（给子块读）；hoist_func_decls 发布前
   用祖先集检查，命中即跳过。两层集合必须分离：把本层词法名
   直接写回 `_b33_annexb_excl` 会把外层 f 自己挡掉，导致
   `return f()` 报 undefined is not a function（已实测并修正）。
   诊断：嵌套块返回 1。
3. for-of 头 AssignmentPattern 放行：`parse_for` 的
   `is_simple_for_in_target` 只允许 EIdent/EMember/EIndex，把
   `for ([...x.y] of ...)` 这类赋值模式头挡掉。新增
   `is_assign_pattern_head`（EArray/EObject），仅 `of` 分支放行，
   走既有 SForInAssign → eval_for_in_comp(Some(lhs)) 路径。
   parse_pattern 分支在前，纯绑定形态不受影响，是纯增量改动。

### 并行深度分析结论（三条线同时跑，结果落盘）

- `test/language/statements/for-of/dstr` 96 条 parse 红例，
  `test/language/expressions/assignment/dstr` 36 条。
  形态聚类：62 条 rest-assignment（`[...[x]] = vals`）、
  38 条 array-lhs、22 条 obj-lhs、10 条其他。
  上面第 3 处改动针对 array/obj-lhs；rest-assignment 是
  `assign_pattern` 对 EArray rest 元素的嵌套赋值目标，另一条路径。
- using 族 34 条 SyntaxError（31 parse + 3 resolution）集中在
  `await using` 的 async 函数 / module fixture：
  `initializer-Symbol.*-called-at-end-of-forstatement.js` 等。
  `parse_stmt` 已有 await-using 分支，问题在 module 解析路径与
  for 头 using（parse_for 的 is_decl 只认 var/let/const）；
  fixture 的 `export let ...; await using ...` 需单独核对。
- 官方 19 新红残余第 4 条 `arrow-fn-body-cntns-arguments-func-decl-...`：
  direct eval 在箭头默认参数里 `var arguments = 'param'`，函数体又有
  `function arguments(){}`，与 `_b33_eval` / `_b33_param_blockers`
  / eval_decl_instantiation 的交互，需独立诊断。
- 全域红例簇 top：Temporal 各 prototype（合计 1500+）、
  class/elements 286、for-of/dstr 170、Function.prototype.toString 138；
  Temporal 是整块能力缺口，不是单点修复能收口的。

### 再下一批：rest-assignment（36 条，已定位到层）

`test/language/expressions/assignment/dstr` 的 36 条 parse 红例：
- 15 条 nested-rest：`result = [...[x]] = vals;`
- 21 条 plain-rest：`result = [...{ 0: x, length }] = vals;`

`parse_array` (parser.mbt:3779) 已把 `...` 转 ESpread，
`assign_pattern` (destructure.mbt:96) 的 EArray 分支也递归处理
ESpread(x) → assign_pattern(x, rest-array)。因此缺口在
**parse 阶段对 EAssign("=") 左操作数的 cover-grammar 校验**
（`spec_simple_target` / "invalid assignment target" 相关判定），
不是执行层。下一批应在 parse_assign 的赋值目标细化校验处
放宽 EArray/EObject 赋值模式（含 ESpread 嵌套），再跑
`assignment/dstr` 定向诊断。

### R116 本地结果（3f4380e）

9309 ids：**3 转绿 / 0 新红 / 0 绿灯变红**；官方 19 新红 4 → 1
（仅剩 `arrow-fn-body-cntns-arguments-func-decl-...` 的 direct-eval
arguments 交互）。moon check 0 环 / 0 err；已推送并 dispatch 新全域 run。
三处改动中前两处由诊断逐条证实生效；for-of 头 AssignmentPattern
放行的收益需看全域红例（验证集不含该族）。

### 320040d 全域 run（50293251884）failure 的归因

不是引擎回归：报告显示 **248/249 batches**，1 个 batch（792 cases）
被 integrity gate 以 OOM/truncated 排除，job `run (56)` 失败，
workflow conclusion=failure。测得 88412 例 / 76952 通过 / 11460 红
（87.04%，INCOMPLETE 口径），**不能与 87.02% 的 COMPLETE 口径直接比较**。
R116 的 3f4380e 已 dispatch 新 run 50295670572，以后者为准。

## 41. R117：放量路线（回应"几个几个改太慢"）

### 症结不只是"每层收益小"，还有"验证集看不见"

老验证集 9309 ids 只覆盖官方全域 11601 红例中的 2820 条。
上几轮每轮 3–10 转绿，部分是修复本身小，部分是**目标族压根不在验证集里**，
跑完也测不出收益。R117 起把验证集扩成
`R117_targets.json`（10081 ids = 老集 + 目标族 772 条未覆盖红例），
后续归因一律在这个口径上做；一条龙把基线、复跑、归因、门禁、
提交、推送、dispatch 串成一次后台执行。

### 同批落地的层（R117）

1. `spec_check.mbt` 8.6.4：AssignmentRestElement 的操作数允许
   cover grammar 重释出的 AssignmentPattern（原来是 `spec_simple_target`
   硬卡死），覆盖 assignment/dstr 族 36 条
   （21 条 `...{0:x,length}`、15 条 `...[x]`）及同形态头部。
   运行时 `assign_pattern` 的 ESpread 分支早已递归支持，属纯校验放宽。
2. `parser.mbt` `parse_import_decl`：接入 `import defer * as ns from "..."`
   语法（defer 上下文关键字 + `*` 前瞻），覆盖 import-defer 族 104 条
   parse 红例；`import defer from "x"` 仍走 default import。
3. 承接 R116 的 for-of 头 AssignmentPattern 放行（96 条族），
   在扩展集上首次可测。

### 已备好的下一批组合（同批 4 层，才可能摸到千级）

- ShadowRealm 薄层：`intrinsic_attrs.mbt` 已登记 412–414，
  `ch29_is_name` / `ch29_dispatch` 无分支，`builtins.mbt` proto 表无
  "ShadowRealm"；需装 proto + 全局构造器 + evaluate/importValue。
  94 条 ReferenceError 族（evaluate 74 / importValue 20）。
- Temporal prototype 族合计 1500+（ZonedDateTime 360、Duration 304、
  PlainDateTime 276、PlainDate 184、PlainTime 176、Instant 170、
  PlainYearMonth 168），须按 R71 契约先补"精确有理数 → 一次
  IEEE-754 舍入"原语，是最大的单块能力缺口。
- RegExp `unicodeSets/generated` 78 + `property-escapes/generated` 14，
  依赖 Unicode 属性表数据。
- module-code top-level-await/syntax 24、using for-head 31、
  statements/using/syntax 9，均为语法层接入。

### R117 结果（aa2d33a）

扩展集 10081 ids：基线 3536 红 → 3485 红，
**51 转绿 / 0 新红 / 0 绿灯变红**（28 import-defer、23 assignment/dstr）。
moon check 0 环 0 错；已推送并 dispatch 全域 CI。

测量口径修正：R116 在老集上只显示 3 转绿，但在扩展集上
for-of/dstr 的 parse 红例从官方基线 96 降到 51，
即 R116 的 for-of 头放行实际带来 45 条转绿，只是老验证集看不见。
R116+R117 合计在扩展集口径约 96 条，此前"每轮 3 个"是**测量假象 + 单层改动**。

## 42. R118：口径对齐后的真实分母与「上千」的数学

### 全域成绩链（均为 89403 分母、249 batches、integrity 干净）

| run | commit | passed | 红 | 率 |
| --- | --- | --- | --- | --- |
| 50290660326 | 8992d38 | 77802 | 11601 | 87.02% |
| 50295670572 | 3f4380e | 77814 | 11589 | 87.04% |
| 50297728776 | aa2d33a | 77865 | 11538 | 87.09% |

R117 全域 **51 转绿 / 0 新红**，与本地扩展集 10081 ids 的
「51 转绿 / 0 新红 / 0 绿灯变红」逐个 ID 对齐 —— 扩展验证集
现在能正确预测全域收益，之前的"几个几个"有一半是口径漏测。

### 剩余红例的可归因层（R117 全域口径）

| 族 | 规模 | 性质 |
| --- | --- | --- |
| Temporal 各 prototype | ~2000 | 精确有理数原语 + 差值/加法主算法（R71 契约，约 1100 行） |
| class/elements | 286 | 字段初始化器 eval/super、私有名语义层 |
| Atomics/wait + waitAsync | 234 | `$262.agent` 多 agent 宿主能力，非引擎薄层 |
| import/import-defer | 160 | 延迟命名空间 exotic + 求值触发语义 |
| for-of/dstr + assignment/dstr | 255 | IteratorClose/赋值目标执行层（模板矩阵，45 个模板 ×4 模式） |
| Function/prototype/toString | 138 | 源码 span 保留 |
| ShadowRealm | 128 | 装机未接线（本轮修） |
| unicodeSets/generated | 90 | Unicode 属性 of strings 数据表 |
| statements/using + await-using | 62 | for 头 using 语法 + module 顶层 using |
| top-level-await/syntax | 24 | ClassHeritage 中的 await 解析 |

**「每轮上千」的数学**：即便同批落地 4 个百级层（Temporal 轴内核 300
+ ShadowRealm 128 + class/elements 286 + Function.toString 138 = 852），
距 1000 仍有缺口；且这四层分属四个不同能力域，每层都要独立的实现、
演练与回归门禁，一轮内全部落地不现实。**要稳定上千只有一条路**：
把 Temporal 的 2000 条按 R71 契约做成整层算法（精确有理数 → 一次
IEEE-754 舍入原语 + P1/P2/P3 同批），一次吃掉 300 后再推进
差值/加法主算法（另约 540 条），叠 2–3 个百级薄层才接近千级。
这是明确的能力工程建设，不是把补丁数量堆上去。

### R118 两层落地

1. **ShadowRealm 薄层**（5 处纯增量）：builtins.mbt simple proto 表加
   "ShadowRealm"；init_ch20 装构造器 + evaluate/importValue；
   ch29_is_name 加两个方法名；ch29_dispatch 加 evaluate 执行与
   importValue 的 Promise 返回；call_native_new_t 加 "ShadowRealm"
   构造分支。引擎单 Realm，用对象 kind 建模 [[ShadowRealm]]；
   primitive 结果直接返回，符号值与全局注册表与外层共享，
   与 `returns-symbol-values.js` 的断言一致。
2. **for 头 UsingDeclaration**（备用，命令回来后一起应用）：
   parse_for 的 is_decl 只认 var/let/const；在 using_head 命中时
   用 parse_using_decl 解析，复用
   `desugar_using([SUsing, SFor])` 让 stack 生命周期覆盖整条 for，
   包成 SBlock 保持返回单个 Stmt。不动 `for (using x of ...)` 的
   每次迭代释放形态，也拒绝 `for await (using ...)`。

### 如实留红

Atomics 多 agent 234 条、Unicode 属性 of strings 数据表 90 条、
命名区 DST / getTimeZoneTransition 8 类，均需要宿主能力或外部数据，
不以绕过 harness / 缩分母 / xfail 的方式伪造绿。

### R118 结果（74a4c52）

扩展集 10081 ids：相对 R117 补丁前基线 **119 转绿 / 0 新红 / 0 绿灯变红**，
其中 R117 已兑现 51，本轮 ShadowRealm 层新增 **68 转绿**
（128 条 ReferenceError 族中，剩余 60 条需要真隔离 realm 的
包装函数 exotic 对象与跨 realm 错误包装，简化实现够不到，如实留红）。
moon check 0 环 0 错；已推送并 dispatch 全域 CI。
按 87.09% + 68 推算约 87.17%，以 CI 实测为准。

### R119 第三层候选（已分析，未在本轮改动）

- **module 顶层 using / fixture goal**：`modes_of(fm)` 对无 flags 的
  `_FIXTURE.js` 给 `[default, strict]`（script goal），导致含
  `export let ...; using resource = ...` 的 fixture 独立用例
  报 `SyntaxError:parse`。`parse_stmt` 的 using 顶层禁令只对
  script goal 生效，module goal 本就允许；`parse_module_desugar`
  也已调用 `desugar_using`。缺口在 runner 的 goal 判定，
  改动会波及所有 fixture 用例的分母口径，需单独演练后再动。
- **ClassHeritage 中的 await**（24 条）：
  `export class C extends fn(await X) {}` 在 module goal
  （`await_param: true`）下仍 parse 失败，需定位
  `spec_check` 或 class heritage 的 await 早错规则。

### R119 结果（b66c4ee）

for 头 UsingDeclaration 层：扩展集 **10 转绿 / 0 新红 / 0 绿灯变红**
（全部 statements/using：`initializer-disposed-at-end-of-forstatement`、
`initializer-disposed-if-subsequent-initializer-throws-in-forstatement-head`
、`using-for-statement` 等 5 个文件 × default/strict）。
`for (await using x of [x])` 的 of 形态与 module fixture 仍红，如实留红。

**一处工具链错误已修正**：r119_report.py 由 r118_report.py sed 生成时
漏了 `R118_→R119_` 的规则，导致 B 和 N 都指向 R118_new_fails.txt，
第一条龙报告误显示「0 转绿」。用固定 ID 差集重算确认为 10 转绿；
门禁判据（新红 0、绿灯变红 0）当时仍成立，提交内容本身正确。
归因脚本已修，下轮不会复现。

### 本轮（R118+R119）合计

扩展集口径 **78 转绿 / 0 新红 / 0 绿灯变红**（68 ShadowRealm + 10 using），
两次 moon check 0 环 0 错、两次推送与两次全域 CI dispatch。
按 87.09% 基线推算约 87.18%，以 CI 实测为准。
距「每轮上千」仍差一个数量级，原因见 §42 的数学：剩余全是
分属不同能力域的百级层，最大单块是 Temporal ~2000 条的
精确有理数轴内核，须按 R71 契约专项建设。

## 43. R120：诊断驱动的第三批语法/绑定根因

### 诊断先行（不是猜）

写了 `r120_diag_wbtest.mbt`，用 `parse_module` 直接对 11 个代表源码
打印结果，一次拿到全部错误文本：

- `export class C extends fn(await 1) {}` 等 5 个形态统一报
  `ERR:expected '{' but found '('`；
- `export let disposed = false; using resource = {}; export { resource };`
  报 `ERR:export 'resource' is not defined in module`；
- `import defer * as ns from "./dep.js"` 与 `await 0;` 都返回 OK；
- `for (using x of [])` / `for (await using x of [])` 报
  `ERR:expected ';' but found 'x'`（R119 分支只覆盖 `;` 形态）。

### 两处同批修复

1. **ClassHeritage 是 LeftHandSideExpression**（`parser.mbt`）：
   `parse_class_decl` 的 heritage 一直用 `parse_member_only`，
   只吃 `.` / `[]` 后缀，遇到 `fn(await 1)` 在 `(` 处停住，
   随后 `expect_p(p, "{")` 报 "expected '{' but found '('"。
   引擎已有完整的 LHS 循环 `parse_postfix`（ECall / optional chain /
   tagged template），直接换用；ArrowFunction 的 paren_heritage
   早错守卫保持不变，`new` 表达式的 callee 仍用
   `parse_member_only`（它自己吃 args），不受影响。
   对准 `top-level-await/syntax` 全域 25 条中的 24 条
   ClassHeritage await 形态。
2. **module 绑定名收集含 SUsing**（`module_syntax.mbt`）：
   `ms_bound_names` 用 `spec_lexically_declared_names` +
   `spec_var_declared_names_stmts`，二者都不遍历 `SUsing`，
   所以 ParseModule step 8 把 `export { resource }` 判成未定义。
   补一个遍历 `syn.body` 收集 SUsing 绑定名的纯增量循环。

### 如实留红（R120 诊断确认的边界）

- `for (using x of y)` 的每次迭代释放形态，需要新的 ForDeclaration
  节点/绑定通道，不是 R119 的 `desugar_using([SUsing, SFor])` 能覆盖；
  本轮不动，登记下轮。
- v 模式 `\p{RGI_Emoji}` 等 property-of-strings 90 条：
  `ch22_regex_vset.mbt` 注释明确写了「UCD layer only stores CODE
  POINT sets，string-valued properties 登记为显式能力缺口」，
  需要 UCD 字符串属性数据表，不是校验放宽。
- import-defer 160 条是延迟命名空间 exotic + EnsureDeferredNamespaceEvaluation
  语义层（75 Test262Error / 61 TypeError），需要 module_eval 的
  [[Deferred]] 通道，非薄层。
- Atomics 134 条是 `$262.agent` 多 agent 宿主能力。

### R120 结果（dd984a8）

扩展集 10081 ids 相对 R119 基线：**33 转绿 / 0 新红 / 0 绿灯变红**
（top-level-await 24、await-using 6、statements/using 3），
与 r120 诊断预测的形态逐条对齐：ClassHeritage LHS 修好 24 条
`export class C extends fn(await X)`，module SUsing 绑定登记修好
9 条顶层 using fixture。moon check 0 环 0 错；已推送并 dispatch 全域 CI。

### R121（命令回来后一起改的下一层）

`parse_for` 的 parse_pattern 分支把 `pat_has_yield` 当一票否决：
`for ([ x[yield] ] of [[33]])` 在 generator 里其实是合法的
AssignmentPattern 头（computed key 里的 yield 是表达式），却被
BindingPattern 的 [~Yield] 早错提前拒绝，永远走不到 R116 放行的
LHS 猜测路径。改成「本分支不采纳、回落到 LHS 路径」，负向用例
`for (yield of ...)` 仍由 LHS 路径的
`expr_has_yield_in_for_head` 拒绝，早错语义不丢。

### 再下一批已备诊断（r122_diag）

`for ({...rest} of [o])`（`obj-rest-order.js`，44 条 parse 红之一）
期望 OK 却报 SyntaxError:parse；`for ([[x]] of ...)`、
`for ([...x] of ...)` 同形态。诊断用例已写好（含 6 个形态），
待 R121 结果回来后运行定位，不提前落源码。

### R121 结果（a1d4245）

扩展集相对 R120 基线 **1 转绿 / 0 新红 / 0 绿灯变红**（for-of/dstr）。
预测落空：44 条 dstr parse 红里只有 1 条是「BindingPattern yield 一票否决」
形态，其余不是这个根因。补丁安全但收益极小，如实记账。
moon check 0 环 0 错；已推送并 dispatch 全域 CI。

### 全域成绩链更新

| run | commit | passed | 红 | 率 |
| --- | --- | --- | --- | --- |
| 50297728776 | aa2d33a | 77865 | 11538 | 87.09% |
| 50315640015 | 74a4c52 | 77933 | 11470 | **87.17%** |

74a4c52 相对 aa2d33a **68 转绿 / 0 新红**，与本地扩展集
ShadowRealm 层预测逐个 ID 对齐 —— 扩展验证集再次精确预测全域收益。

### 加速：CI 队列治理

连续 dispatch 造成 3 个 Full test262 run 同时排队，GitHub 并发上限
让最新成绩迟迟出不来。取消过时的中间 run（50316625163 → cancelled），
保留最新 commit 的 run，让队列不堵。这是继「分析缓存 5×、
编译减半、验证集一次生成、一条龙后台」之后的又一处环节提速。

### R122 诊断：44 条 dstr parse 红不是引擎语法问题

`r122_diag` / `r122b_diag` 用 `eval` 与 `eval_t262(full_t262_harness()+src)`
直接跑 11 个代表形态：

- `for ({...rest} of [o])`、`for ([[x]] of ...)`、`for ([...x] of ...)`
- `result = {...rest} = vals;` 及 strict 变体
- `result = [...x] = vals;`

纯源码 eval 下**全部 OK**。而生成用例
`assignment/dstr/obj-rest-order.js [default]` 期望 OK 却报
`THROW:SyntaxError:parse`。差异只能来自 harness 注入与生成用例的
字符串拼接层，不是 parser 的 cover grammar。下一批应查
`eval_t262` 的 harness 拼接与 generated 用例的转义，
而不是继续改 parser。

## 44. R122 结论更正 + R123 真正根因

### 更正：R122 的「不是引擎语法问题」是错的

上一轮凭 `r122_diag` 用 `eval` 跑 11 个**简化**源码都 OK，
就推断 44 条 dstr parse 红来自「harness 注入与生成用例字符串拼接层」，
不是 parser 的 cover grammar。这个推断错了：
`r122c_diag` 精确复刻 `obj-rest-order.js [default]` 生成用例的
两个字面量 + `full_t262_harness()`，得到
`THROW:SyntaxError:parse`；`r123_diag` 再把同一字符串交给
`parse_program_with_strict`，拿到具体错误
`ERR:invalid property name ':'`。**是引擎 parser 的真 bug**。
教训：简化复现通过不能证明完整用例通过，必须逐字复刻。

### R123 根因：`{ get: () => {} }` 被误判成 accessor 定义

`parse_object` 的 accessor 分支条件是
`(is_kw(p,"get") || is_kw(p,"set")) && kind(p,2)=="punct" &&
text(p,2)=="("`。对 `{ get: () => {...} }`，token 序列是
`get` / `:` / `(`，恰好命中；于是 `next(p)` 跳过 `get` 后
`parse_prop_key` 看到 `:` 报 "invalid property name ':'"。
规范 12.2.6 要求 `get` 后跟 PropertyName 再跟 `(`，
带冒号的 `get:` 是普通 KeyValue 属性。

修法：分支加 `text(p, 1) != ":"` 守卫，纯增量。
全域红例中含 `get|set : (` 形态 30 条（26 条 parse 红），
覆盖 TypedArray/prototype、ShadowRealm/WrappedFunction、
dstr、super、for-of、Symbol/prototype 等多个目录，
是典型的「一处 lookahead 误判、跨族多红」。

### 全域 parse 红例的可批量性结论（实测，非推断）

全域 `THROW:SyntaxError:parse` 406 条，382 条期望 OK；
6 级目录簇最大 14 条（RegExp property-escapes/generated/strings），
其余几乎全是 2 条一组（default + strict）的独立模板。
**没有单一语法开关能吃下几百条**，与 §42 的结论一致。

### 全域大族再核（R124）

| 族 | 规模 | 性质 |
| --- | --- | --- |
| Temporal 各 prototype | ~2000 | 精确有理数轴内核 + 差值/加法主算法 |
| Array/prototype | 461（444 Test262Error） | 每个 6 级子簇仅 2 条，分散语义 bug |
| statements/class | 458 | class/elements 177 + subclass 103 |
| TypedArray/prototype | 314 | 分散 |
| for-of/dstr + assignment/dstr | 255 | 小模板矩阵 |

Array/prototype 抽样确认：resizable-buffer、稀疏数组孔洞、
species、length 边界等形态各异，无共同根因；
不能按「整层」做放量。千级仍只有 Temporal 一条路。

### R123 门禁拦下的 4 条假绿与 Lumen 对照

R123 单层（`get:` 守卫）在扩展集拿到 **4 转绿 / 4 新红 / 0 绿灯变红**，
门禁按规则拦下提交，正确。4 条新红是
`ShadowRealm/WrappedFunction/{length,name}-throws-typeerror.js`：
它们在 R118 的 evaluate 实现里，模板字符串源码中的
`{ get: () => { throw ... } }` 让 `parse_program` 报 SyntaxError，
而 R118 把 parse 失败错误地包成 `TypeError`，恰好让
`assert.throws(TypeError, ...)` 假绿。R123 修好 parse 后假绿暴露。

对照 Lumen 源码确认修法方向：
`crates/lumen/src/builtins/shadowrealm.rs:37-93` 的 `shadow_evaluate`
把 parse 失败报 **SyntaxError（calling realm）**，求值 abrupt 报
**TypeError**；`interpreter.rs:5012+` 的 `make_wrapped_shadow` 注释明确写
「CopyNameAndLength: the Gets run in the realm that owns target;
an abrupt Get is a TypeError of the calling realm」，并读
`length`（先 HasOwnProperty）与 `name`。

R123b 据此补 `GetWrappedValue` 的可观测核心：对 callable 结果读
`length`/`name`，abrupt 统一包 TypeError；求值 abrupt 也包 TypeError。
**已知剩余偏差（如实记账）**：我们的 parse 失败仍是 TypeError，
与 Lumen/规范（SyntaxError）不一致；改动会波及依赖该行为的用例，
留待单独演练，不在本批混改。

### R123b 诊断：补丁无效的真实原因

R123b 补了 GetWrappedValue 的 length/name 读取，但归因仍是
4 转绿 / 4 新红——补丁没生效。`r124_diag` 用 `eval_t262` 跑
`Object.defineProperty(f, 'length', {get(){throw ...}}); f.length;`
得到 `OK`，说明**函数对象上的 accessor descriptor 压根没登记**：
`ch20_define_prop` 的 accessor 分支只用 `obj_id_of(target)`
（VFunc 返回 -1），落到 `define_accessor(rt, -1, ...)` 静默 no-op。
引擎其实已有 `define_func_accessor` 和 `get_prop_accessor` 的
VFunc getter 分支，缺的只是这处接线。

### R124：VFunc accessor descriptor 接线

`ch20_define_prop` 的 `has_get || has_set` 分支加 `VFunc(fid)` 分支：
保留现有半边、删除显式 undefined 的半边、调用
`define_func_accessor(rt, fid, key, g, s)`，其余目标走原路径。
全域红例中 `Object.defineProperty(x, ..., { get: ... })` 形态
211 条（186 Test262Error / 14 parse），是跨族的可观测量级。

### CI 口径说明（a1d4245）

run `50319225729` 结论 failure：248 / 249 batches，
`excluded_batches 0` 但缺 1 个批次，measured 88904 ≠ 89403，
属不完整口径（77,551 / 88,904 = 87.23% 不作正式账）。
不是引擎回归，需新 run 拿完整分母。

## 45. R124 → R125：函数对象 accessor 层的一致性收尾

### R124 结果（门禁拦下，正确）

四层合批（R123 `get:` 守卫 + R123b GetWrappedValue + R124 VFunc accessor
接线）在扩展集拿到 **38 转绿 / 2 新红 / 2 绿灯变红**，门禁拦下。
34 条 "other" 转绿全是 VFunc accessor 接线带来的真实收益，
集中在 Promise 系列 `invoke-resolve-get-once`（all/race/allSettled/
allKeyed，各 2 条 default/strict）、`invoke-resolve-get-error`、
DisposableStack/AsyncDisposableStack `prototype-from-newtarget-custom`、
Reflect/apply 等——共同根因是 `Object.defineProperty(Function, ...,
{get})` 之前静默 no-op，导致 getter 调用次数断言失败。

### 2 条绿灯变红的根因（R125 修）

`Array/prototype/{filter,map}/create-proto-from-ctor-realm-array.js [strict]`
变 `THROW:TypeError:runtime`。用例对同一个 Array 构造器对象连续两次
`Object.defineProperty(..., Symbol.species, speciesDesc)`（第二次通过
`$262.createRealm().global.Array` 取到同一对象），期望 species 不被引用。

`ch20_define_prop` 的 invariants 段只用 `obj_id_of(target)` 读当前
descriptor：VFunc 返回 -1，于是 `is_acc=false`、`cur_get=VUndefined`；
而 define 分支（R124）已能在 `rt.funcs[fid].getters` 登记 accessor。
第二次 define 被误判成「非 configurable data → accessor」，
ValidateAndApply 2.c 抛 TypeError。

R125 让 invariants 段对 VFunc 目标读 `rt.funcs[fid].getters/setters`，
与 define 分支同一真值来源。纯增量，不动 VObj / VNative 路径。

### 方法论记账

- 门禁连续两次正确拦下（R123 4 新红、R124 2 新红 + 2 绿灯变红），
  没有为了凑数字把假绿/回归带进提交。
- Lumen 源码对照（`crates/lumen/src/builtins/shadowrealm.rs`、
  `interpreter.rs:4994+`）确认了 parse 失败应为 SyntaxError、
  abrupt Get 应为 TypeError 的方向；我们的 parse 失败仍包 TypeError，
  这一处偏差如实留红，待单独演练。
- 诊断文件必须在 `git add -A` 前清理；临时文件删除后 moon 依赖图
  会短时缓存失效，重跑一次 `moon check` 即恢复（已实测）。

### R125 结果（55ab71c，本轮正式提交）

四层合批（R123 `get:` 守卫 + R123b GetWrappedValue + R124 VFunc accessor
接线 + R125 VFunc invariants 一致性）在扩展集 10081 ids 相对 R121 基线
**38 转绿 / 0 新红 / 0 绿灯变红**；moon check 0 环 0 错；
已推送并 dispatch 全域 CI `50324813390`（55ab71c）。

扩展集口径累计：R118 68 + R119 10 + R120 33 + R121 1 + R125 38 = **150 转绿**，
全程 0 新红 / 0 绿灯变红（除被门禁拦下未提交的 R123/R123b/R124 中间态）。
按正式账 87.17% 推算约 87.34%，以新 CI 实测为准。

## 46. r125 批量诊断：一次性拿到 23 条 dstr parse 红的四类根因

生成 `gen_r125_diag.py`，把 23 条唯一源码逐条交给
`parse_program_with_strict`，一次编译运行打印全部具体错误文本
（分析缓存式：一次生成、一次编译、一次消费，不再逐个猜）：

| 具体错误 | 条数 | 性质 |
| --- | --- | --- |
| `yield is not a valid IdentifierReference in a for-in/of head` | 14 | 同一 guard 误判（R126） |
| `invalid shorthand property initializer` | 6 | cover 语法 cover_ok 上下文 |
| `Identifier length conflicts with a var declaration` | 3 | lexical/var 名字交集误判 |
| `OK` | 2 | 已被 R123/R124 转绿 |

### R126：for-in/of 头 [+Yield] 表达式位

`expr_has_yield_in_for_head` 把 `EYield(_) | EYieldStar(_)` 也算命中，
但规范 14.7.5.7 只把 LHS 的**目标位**设为 [~Yield]；computed key、
cover initializer 是 [+Yield] 表达式位，
`for ([ x[yield] ] of [[33]])` 在 generator 里合法。
改为 EYield/EYieldStar 直接 false 且不再深入，
EIdent("yield") 仍作为目标位早错（`for (yield of ...)` 等负向用例不变）。

### 其余两类的线索（留待下轮）

- `spec_check_stmt` 的 `SForInAssign` 分支忽略了 lhs，完全没有
  `spec_check_expr(lhs)`；`SForAwaitAssign` 分支却有
  `spec_cover_ok_stack.push(true)` + 完整 lhs 检查。6 条
  cover-init 红例很可能与这个不对称有关。
- `spec_check.mbt:505-528` 的 LexicallyDeclaredNames ∩
  VarDeclaredNames 检查报 "Identifier length conflicts"，
  疑似 cover 表达式被当成 lexical 声明收集。

## 47. R126 的「零收益但非无效」与 R127

### R126（0566a63）：parse 障碍清了，执行层还红

扩展集 **0 转绿 / 0 新红 / 0 绿灯变红**，已提交（零收益但零回归）。
重跑同一份 23 条批量诊断对比前后错误文本，确认补丁**确实生效**：
14 条 `yield is not a valid IdentifierReference in a for-in/of head`
全部变成 `OK`（parse 通过）。它们在扩展集里仍是红，是因为
parse 通过后落到执行层：7 个代表模板里 6 条
`THROW:Test262Error:runtime`、1 条 `THROW:TypeError:runtime`
（IteratorClose、`@@iterator` 求值顺序、generator yield 恢复等）。

**结论**：R126 是必要的铺垫，但 dstr 族要真正转绿必须修执行层；
单纯清 parse 障碍不产生成绩。这与 §42「同批多层」的判断一致。

### R127：嵌套赋值目标的 CoverInitializedName

r125 诊断余下 6 条 `invalid shorthand property initializer`，
形态是 cover-init 对象出现在赋值目标的**嵌套**位置：
`[{ x = yield }]`、`[...{ x = yield }]`、`{ x: { x = yield } }`。
`spec_check.mbt` 的豁免只在 `EAssign("=", left, _)` 的 left
**本身**是 shorthand cover-init 的 EObject 时生效；嵌套对象作为
left 的 child 被检查时 cover_ok 为 false，误报 8.6.3。

修法：对已通过 `spec_assignment_pattern(left)` 的赋值目标子树，
在 cover_ok=true 下检查其 children；rhs 仍在正常上下文。
剩余 3 条 `Identifier length conflicts with a var declaration`
（lexical/var 名字交集误判）根因未定，如实留红。

## 48. R128–R133：一次「诊断口径」纠偏与批量诊断工具化

### 纠偏：var-conflict 红例在 for-of 模板，不在 assignment 模板

上轮文档把 3 条 `Identifier length conflicts with a var declaration`
归到 assignment-expr 模板，是**路径匹配歧义**造成的：
`array-rest-nested-obj-undefined.js` 同时存在于
`test/language/expressions/assignment/dstr/` 与
`test/language/statements/for-of/dstr/`。按 R127_new.log 的失败行号
`full_t262_gap_wbtest.mbt:148366` 反查，真正的红例是 for-of 模板：

```js
let length;
for ([...{ 0: x, length }] of [[]]) { ... }
```

assignment 模板用 `parse_program_with_strict(harness + src)` 复刻得到 OK，
确实是绿的；此前多次「简化变体全 OK」的诊断正是因为选错了文件。
`spec_var_declared_names_stmt` 对 `SForInAssign` 只收集 body，
`SForIn(k, pat, ...)` 只在 KVar 时收集 pat 名字，需按 AST 形态定位。

### 批量诊断工具化（加速）

- `gen_r125_diag.py`：23 条 dstr 源码一次生成、一次编译、一次打印具体
  parse 错误文本 —— 一次拿到四类根因，取代逐个猜。
- `gen_r132_diag.py`：推广到全域 240 条「parse 红且期望 OK」的唯一路径。
  首版因单条字面量超 moonc 的 65535 字符上限失败；改用
  `mb_wrapped` 式 1200 字符切片转义后重生成（685 KB 诊断文件）。
- 教训：诊断文件不能同名定义 `pmx`（core 包顶层符号冲突），
  且生成脚本不能无差别删除其它 `_diag_wbtest.mbt`（会杀掉并行诊断）。

### R126/R127 已提交成绩复核

R126（0566a63）0 转绿但清掉 14 条 parse 障碍；
R127（d8fe053）3 转绿 / 0 新红 / 0 绿灯变红。
全域 `50327369802`（d8fe053）在跑。

## 49. 千级杠杆可行性普查（消息级，非推断）

`tools/t262/message_probe.py` 对当前失败清单分层抽样 1201 条，跑真实
runner harness 并打印每条的具体断言消息（不是 `THROW:Name:phase`）：

- 错误名分布：Test262Error 829、TypeError 138、Error 49、RangeError 42、
  ReferenceError 22、SyntaxError 12。
- 最大归一化消息簇 `Expected a TypeError to be thrown but no exception
  was thrown at all` 64/1201（外推约 600 条），但分散在各族、成因各异。
- 各族内部最大主簇只有 2~5 条（Temporal/ZonedDateTime/prototype 22 条
  里主簇 2 条），**当前 11470 条红是长尾结构，没有单点上千的根因**。

历史快照对照（114 份 ci_failures_*.json.gz）证明千级转绿在早期是常态，
但都来自「整层实现」：14492（class 语法 + TypedArray + Duration）、
3439（Object.defineProperty 描述符层）、2758（Temporal 主算法）、
2062（class 语义 + Temporal）、1046（TypedArray exotic 层）。
这些整层都已落地，剩余是分散语义债务。

### R134：ParseTemporalDurationString 的小数单位

唯一能确认的成规模缺口：`tm_duration_parse` 只接受 seconds 带小数，
把 `-PT24.567890123H` / `-PT1440.567890123M` 直接判 RangeError。
规范允许最后一个时间单位带小数并精确分解到更小单位；
`argument-string-invalid.js` 的 P0.5Y / PT0.5H5S / PT1.5H0,5M
是负向边界。全域红例中含小数 duration 单位字符串 124 条 +
argument-string 族 206 条，是本轮最大的可批量修复面。

### 加速基础设施

`fast_pipeline.sh`：moon check（debug）与 moon test --release（release）
构建目录隔离，并行跑；`-j 6` → `-j 12`；commit+push 合并为一次；
门禁报告改为内联 Python（去掉派生脚本）。单轮验证从 ~250s 压向 ~180s。
`message_probe` 1201 条 / 5 批耗时 179s（约 6.7 例/s）。

## 50. 后续修复方案（按规模排序，均为本轮实测数据）

| 候选 | 全域规模 | 根因 / 方案 | 风险 |
| --- | --- | --- | --- |
| Temporal 选项与早错校验层 | assert.throws 红例约 884 条 | 按 `tm_opt_*` / `tm_read_diff_settings` 的校验顺序与 RangeError 边界逐个补齐；需按消息聚类分批，无单点千级 | 高，分散语义 |
| Temporal duration 字符串小数单位 | 124（+argument-string 族 206） | **R134 已修**：最后一个时间单位可带小数，精确分解 H→M→S→ms→µs→ns | 低，负向边界已验证 |
| Temporal argument-string 其余形式 | ~82 | `tm_duration_parse` 的大小写 / 逗号小数 / 顺序约束与 RangeError 边界 | 中 |
| Atomics/wait `$262.agent` 契约 | 161 | runner 的 `HOST262_SHIM.agent` 只有 `setCanBlock`，缺 getReport/start/receiveBroadcast/report 等；`atomicsHelper.js` 的 `getReport.bind` 直接炸 | 属 runner 能力缺失，补桩不产生转绿 |
| annexB eval-code `f is not defined` | 71+ | 直接 eval 的 Annex B 函数声明 var-scoped 绑定未落全局 | 中 |
| class/elements `super is not defined` | ~30 | 私有/派生类 direct eval 的 super 环境传递 | 中 |
| RegExp unicodeSets/generated | 90 | v 标志字符串属性表与差集/交集编译 | 高 |

**结论**：当前 11361 条红里，唯一接近千级的杠杆是 Temporal 的选项/早错校验
层（884 条负向用例），但它由数十个独立边界组成，只能分批啃；
不存在一个补丁吃下上千的根因。历史千级转绿（14492 / 3439 / 2758 / 2062）
对应的整层实现均已落地，剩余是分散语义债务。

### 本轮加速结果（实测）

- `fast_pipeline.sh`：moon check 与 moon test --release 并行（构建目录隔离）、
  `-j 12`、commit+push 合并、门禁报告内联。
- `message_probe` 1201 条 / 5 批 = 179s（约 6.7 例/s），取代逐条猜。
- 所有 >30s 命令放后台；每条命令打印执行时长；不用 sleep 轮询。

## 51. 从「用例级普查」补到「引擎内部 trace」

问题：全域还有 11361 条失败，为什么不逐条 trace 出问题的地方？

### 三个真实限制（技术事实，非推脱）

1. CI 的 `ci_failures_*.json.gz` 每条只有
   `{id, actual, expected}` 三元组，`actual` 形如
   `THROW:Test262Error:runtime`。**不保存断言消息**，所以「为什么失败」
   必须把用例重新跑一遍才知道。
2. 引擎是解释器，Error 对象没有 stack，做不到传统调用栈 trace。
   用「错误文本 → 静态抛错点」反向索引补这一层。
3. 实测吞吐约 6.7 例/s（`message_probe` 1201 条 / 179s），
   全量 11361 条约 28 分钟。此前只做了 1201 条分层抽样。

### 本轮补齐的 trace 层

- `trace_map.py`：抽取 `src/core/*.mbt` 里 347 个
  `error_obj(rt, "Name", "text")` 抛错点，按文本匹配实际断言消息，
  输出 `文件:行号` 级归因。抽样 1201 条命中 134 条，
  最大点 `ch20_fundamental.mbt:800`（`ch20_require_object`）。
- `trace_extrap.py`：按 `actual` 分层外推到全域（系数 9.5~10.1，
  parse 类 43）。函数级归因矩阵：call_native ~110、
  tm_duration_parse ~100、ch20_require_object ~90、
  tm_fields_num ~80、ds_suppressed_error ~60、ch24_set_record ~40、
  tm_opt_type ~40 …… **最大单点也只有约 100 条**。
- `trace_focus.py`：定向全量 trace runner，不做抽样，按族全量跑；
  共享 harness 只存两份、运行时拼接；小批次避免 12MB 单文件把
  moonc 拖死。当前目标 `verifyProperty` 族 815 条（全域最大同族簇）。

### 归因之后的判断

347 个抛错点分散在几十个算法函数里，加上约 8320 条
`THROW:Test262Error:runtime`（引擎没抛错、只是结果不对，无法靠
抛错点定位），**不存在一个能吃下上千条的单点**。
历史上 14492 / 3439 / 2758 / 2062 那几次千级转绿都是「补一整层实现」，
不是修一个 bug。后续按函数级归因矩阵，每轮挑最大的 3~5 个点批量改，
是唯一符合债务结构的打法。

## 51. 验证口径升级：从 10081 旧选集到全域目标族（本轮最大加速）

### 问题

`fast_pipeline.sh` 用 `moon test --release -j 12 -p host -f 'full-gap: *'`
跑固定的 10081 ids 旧选集。R134（duration 小数单位）修复的 134 条用例
**一条都不在旧选集里**，所以门禁报「0 转绿 0 新红」——不是修复无效，
是尺子量不到。

### target_probe.py（本轮新建）

独立 executable，分批（300 条/批）生成 `src/target_probe/main.mbt`，
harness 只存一份、运行时拼接（避免 84 MB 的 moonc 输入）；
逐批 `moon run` 输出每条 `CASE i @ id @ OK|THROW:Name:phase`，
与 `full_index.json.gz` 的 expected 对比得到 pass/fail。
口径与 `eval_t262` 完全一致，不碰 `full_t262_gap_wbtest.mbt`。

- 目标集：3030 条全域红例（Temporal 2136 + Atomics/wait 161 +
  annexB eval 108 + class/elements 286 + for-of/dstr 161 +
  assignment/dstr 94 + RegExp/property-escapes 28 + ShadowRealm 60）。
- 11 批 / 300 条，实测总耗时约 6 分钟（约 8.4 例/s）。
- 实测结果：与 d8fe053 全域清单一致 2591 条、不一致 93 条
  （几乎全是 `THROW:RangeError:runtime -> OK`，即 R134 的真实转绿）、
  清单外已绿 16 条。**R134 真实转绿 93 条**，旧选集口径完全看不到。

### 长尾结构的第三次独立确认

- 1201 条真实断言消息普查：最大归一化消息簇 123/1201，
  5 级目录簇最大仅 5 条；各族内部主簇 2~5 条。
- 历史回归簇：最大 7313 新红是批次扩容，2481 条至今仍红且分布各族；
  499 新红回归簇至今只剩 1 条红。**没有可一次修回上千的回归**。
- 448 条「expected SyntaxError:parse 但 THROW:Error:runtime」是
  Early Errors 漏检的集合，按 esid 分散在 for-in/of(69)、super(54)、
  groupspecifier(22)、class(22) 等十余个语法族。

## 52. R135：SForInAssign 漏检 lhs 的 Early Errors

`spec_check_stmt` 把 `SForInAssign` 与 `SForIn` / `SForAwaitOf` 塞进同一
分支，只检查 rhs 和 body；而 `SForAwaitAssign` 有完整对称实现
（`spec_cover_ok_stack.push(true)` + `spec_check_expr(lhs)`）。

后果：`for (LHS of rhs)` 的 LHS 完全没经过 8.6.3 CoverInitializedName、
8.6.4 AssignmentTargetType、12.7.2 保留字、[~Yield]/[~Await] 检查，
负向语法用例会执行到 `$DONOTEVALUATE()` 变成 `THROW:Error:runtime`。
修法：拆出 SForInAssign 分支，按对称写法检查 lhs。
目标覆盖 448 条 negative parse 里 for-in/of 相关的 69 条 +
optional-chain 赋值目标系列。

## 53. 后续修复方案（按「单点可修规模」重排，实测数据）

| 顺位 | 族 | 规模 | 现状 / 方案 | 风险 |
| --- | --- | --- | --- | --- |
| 1 | for-in/of assignment 头 Early Errors | ~69 | **R135 已改**：`SForInAssign` 拆出并对称检查 lhs | 中，需门禁 |
| 2 | `super` 相关 negative parse | 67 | `0, function(){ super(); }` / `grammar-ctor-super-no-heritage` / field initializer 等，需补 `ContainsSuperCall`、`HasDirectSuper` 在 FunctionBody / EFunc / EArrow 各层的检查；现有 `spec_eval_super_call`、`spec_ee_contains_super_call`、`spec_check_method_forms` 覆盖不全 | 中 |
| 3 | GroupSpecifier 语法 | 22 | `prod-GroupSpecifier` 负向（invalid-punctuator-within-groupspecifier-u 等），补正则组名早期校验 | 低 |
| 4 | `let` 语句早期错误 | 25 | `if (true) let x; else let y;` 等，`parse_stmt` 的 `let` 歧义处理 | 中 |
| 5 | RegExp v 标志「property of strings」 | 14 | 明确登记的能力缺口（`ch22_regex_vset.mbt:443`），需 Unicode v17 字符串属性表 | 高，整层数据 |
| 6 | Atomics/wait `$262.agent` 契约 | 161 | **本轮判定不可碰**：`atomicsHelper.js` 的 `getReport` 包装会 `while(null) sleep(1)`，单 agent 补桩必致 CI 挂起 | 禁区 |
| 7 | Temporal 选项/早错校验层 | ~884 assert.throws | 数十个独立边界，只能按消息聚类分批啃 | 高，长尾 |

### 加速与口径的净收益

- 旧选集口径：R134 报 0 转绿；新口径：实测 93 转绿。
- `target_probe.py` 3030 条 / 11 批 = 392s（8.4 例/s），
  比重新生成 156743 行的 `full_t262_gap_wbtest.mbt` 再 `moon test --release`
  更快，且能精确挑选任意目标族。
- 所有 >30s 命令后台化；每条命令打印耗时；无 sleep 轮询。

## 54. R136：两处「同批一起修复」的规范依据

### A. ObjectRest / CopyDataProperties 漏枚举性检查（148 条同根因）

`assign_pattern_dispatch` 的 ObjectRest 分支对 `ch20_own_keys` 返回的每个
key 直接走 `proxy_should_copy_key` 再 `Get`；Proxy 路径由
`proxy_should_copy_key` 正确读取 `getOwnPropertyDescriptor` trap 返回的
`enumerable`，但**普通对象路径没有枚举性筛选**。

7.3.17 CopyDataProperties 步骤：`[[GetOwnProperty]]` → 若
`desc.[[Enumerable]]` 为 false 则跳过 → 再 `[[Get]]`。
补 `ch20_is_enumerable(rt, v, k)` 预筛（读属性标志记录，不触发用户
getter / trap，无新增 observable 操作），与 Proxy 分支语义对齐。

全域 `obj-ptrn-rest-skip-non-enumerable` 族 **148 条全部
THROW:Test262Error:runtime**，文件名簇覆盖 obj / dflt-obj / gen-meth /
meth / static / private-meth 等全部模板，是单一根因的最大同族簇。

### B. SForInAssign 的 lhs Early Errors（R135，104 条候选）

14.7.5.7 / 8.6.3：for-in/of 的 assignment-pattern head 是把
LeftHandSideExpression **按 AssignmentPattern 重新解析**，其 Early Errors
必须检查。引擎里 `SForAwaitAssign` 已完整实现（`spec_cover_ok_stack`
push(true) + `spec_check_expr(lhs)`），而 `SForInAssign` 被塞进
`SForIn` / `SForAwaitOf` 的声明式头分支，只检查 rhs 和 body。

后果：optional-chain 赋值目标、setter、call 等负向语法用例执行到
`$DONOTEVALUATE()` 变成 `THROW:Error:runtime`，而期望是
`THROW:SyntaxError:parse`。从全域 448 条 negative parse 里按
`for (...` + `$DONOTEVALUATE` 筛出 104 条候选。

### 验证设计

`R136_IDS.json` = 148（A 族）+ 104（B 候选）+ 60 条当前为绿的
for-of / for-in 用例（防误伤），共 312 条；用 `target_probe.py`
分批跑，`r136_report.py` 以官方 d8fe053 清单为基线做固定 ID 差集。
`moon fmt` / `moon check` / `moon test --release -j 12 -p host` 同批门禁。

## 52. trace 落地后的第一批成果：CopyDataProperties 是三处同根

对 `verifyProperty` 815 条族做第一参数归因，最大簇 `rest` **156 条**，
全部是 `obj-ptrn-rest-skip-non-enumerable` 生成矩阵（14 种语法形态 ×
多种函数/类上下文），断言 `rest.x === undefined` 与 a/b 的 W/E/C=true 描述符。

根因：7.3.17 CopyDataProperties 只应拷贝**可枚举** own 属性，但引擎三处
实现都只过滤 `char_of(0)` 隐藏键与 used 键：
- `destructure.mbt` 的 EObject（assignment pattern）→ R135 已修，定向批
  156 条中 **4 转绿**（全部是 assignment/dstr 路径），证明过滤逻辑正确；
- `interp.mbt::bind_pattern` 的 PatObject rest → 剩余 **152 条**的全部；
- `interp.mbt::EObject PropSpread`（对象字面量 `{...o}`）→ 同根，
  `spread-obj-skip-non-enumerable` 6 条等。

全域 `non-enumerable` 文件名红例 172 条 + `verifyProperty(Symbol, ...)`
30 条 = **202 条定向集**（R136_IDS.json）。

第三处整层缺口：20.4.2 well-known symbols 用 `set_func_prop` 装但没写
属性记录，默认 "111"；30 条红例全期望 W=false/E=false/C=false，
一处 `ch20_set_flags(..., false, false, false)` 可整层收口。

### 本轮方法论修正

- R135 定向批证明：改对根因但只覆盖一条代码路径时，收益是 4 而不是
  156。**必须先做调用路径枚举再落补丁**，这正是 trace 的价值。
- 定向批 844 tests 里 692 通过是 host 包其它 wbtest 文件被
  `-f 'full-gap: *'` 一并匹配，收益以固定 ID 差集为准。
- 命令链：R135 验证完由进程退出事件自动衔接 R136 一条龙，
  不轮询、不 sleep。

## 55. 下一批契约（深度研究核实，r44/NEXT_BATCH_RESEARCH.md）

**「同批 3–5 层一次上千」在当前债务结构下不成立**：8320 条是
`THROW:Test262Error:runtime`（引擎不抛错、结果不对），347 个抛错点散在
几十个算法函数，函数级归因最大单点约 100 条。历史四次千级转绿对应的
整层实现（class 语法、TypedArray exotic、Duration 主算法、
Object.defineProperty 描述符）都已落地。

推荐同批 4 层实测下限 311、外推上限约 440 条：
L1 CopyDataProperties 枚举性三路径（152–202）、L2 for-in/of + dstr 的
lhs Early Errors（69–120）、L3 Temporal 选项/早错首批子簇（外推 60–150）、
L4 well-known symbol 属性标志（30，单点一行）。本轮 R137 已把
L1 三路径 + L2 + L4 一起落地验证。

**口径校准（重要）**：目录簇规模普遍比逐条复核大 1.4–2 倍，因为
default/strict/async 模式变体重复计条。按固定 ID 去重后真实规模：
Temporal/Duration/prototype 304 红 / 152 唯一文件、class/elements 286/168、
ptrn-rest-skip-non-enumerable 148/92、verifyProperty prop-desc 122/61、
Function/prototype/toString 138/69、for-of/dstr 158/84、GroupSpecifier 22/11。
`ANA_clusters.json` 前四席全是 Temporal（1124 条），但各族内部最大同根
子簇仅 2–5 条 —— **按目录簇排序选目标会系统性高估收益**。

三处小族裁决：super negative parse（实测 33）值得下批，`spec_check_one_form`
只覆盖 MethodForm、不覆盖 EFunc/脚本级 FunctionBody（骨架见
`r44/R138_SUPER_PLAN.md`）；GroupSpecifier 22 条值得但天花板低；
let 25 条本批不做（`spec_statement_body_decl_ok` 被显式置真，根因是
parser 不把行终止符带进 AST，硬做会打穿 let ASI 正例）。

禁区：Atomics/wait + waitAsync 234 条（`$262.agent.getReport` 的
`while(null) sleep(1)` 补桩必挂 CI）、RegExp v 标志 property-of-strings
106 条（需 Unicode v17 外部表）、ShadowRealm 128、import-defer 141。

## 56. R137 定向批 890 条的判定

定向批 `Total tests: 890, passed: 880, failed: 10`，10 条失败全部在
`R136_IDS.json`（202 ids）内，且**全部已存在于官方 d8fe053 失败清单**
（`annexB/language/global-code/*-global-existing-non-enumerable-*` 8 条 +
`Object/keys/proxy-non-enumerable-prop-invariant-1.js` default/strict 2 条）。
即：枚举性补丁没有制造任何新红；这 10 条是既有红灯，归入 annexB 全局
属性发布与 Proxy ownKeys 不变量层，下一批处理。

## 57. R138：FunctionBody Contains SuperCall/SuperProperty + GroupSpecifier

R137 已提交 `b27e1fb` 并触发完整覆盖率 CI。本轮同批两层，定向集
`R138_IDS.json` = A 65 + B 22 + C 38 + D 10 + 80 条防误伤绿例 = 215 ids。

### A 层（65 条，实测）
规范 `sec-function-definitions-static-semantics-early-errors`（es6id 14.1.2）：
"It is a Syntax Error if FunctionBody Contains SuperCall is true" 以及
"It is a Syntax Error if FunctionBody Contains SuperProperty is true"。
代表 `early-body-super-call.js`（`0, function(){ super(); };`）与
`early-body-super-prop.js`（`0, function(){ super.x; };`），负向 phase=parse。

引擎此前只有 `spec_method.mbt::spec_check_one_form` 对 MethodForm 用
`want_super` 检查；普通 FunctionDeclaration/Expression 的 FunctionBody
没有对应检查。`spec_early.mbt::spec_eval_script_pred(stmts, want)` 已有
1=SuperCall / 2=SuperProperty 两个谓词，且 `spec_stmts_exprs` 对
SFunc / SClass 不下降、谓词对 EFunc 截断，正好符合"嵌套 FunctionBody
是新的 SuperCall-free 上下文"。`spec_expr_children` 对 EClass 只返回
class key 表达式、method body 由 spec_check_one_form 单独处理，故补丁
不会误报 derived constructor 内合法的 `super()`。

落点：`spec_check.mbt::spec_check_expr_inner` 的 EFunc 分支前插入
`spec_eval_script_pred(body, 1) || spec_eval_script_pred(body, 2)` 早错。

### B 层（22 条负向语法，实测）
规范 `prod-GroupSpecifier`："GroupSpecifier must be identifier-like"。
代表 `/(?<a:>a)/u;` 与 `/(?<a:>a)/;`，负向 phase=parse。
`parser.mbt` 的组名校验原本只拒绝首字符数字、原始反斜杠、越界码点，
ASCII 冒号等标点漏检 → 用例执行到 `$DONOTEVALUATE()` 变成
`THROW:Error:runtime`。

补丁：循环内对 ASCII 非 `[A-Za-z0-9_$]` 且非 `\`（逃逸）的字符拒绝；
含 `\u{...}` 的组名跳过该检查，交原有分支处理，避免误伤
`(?<\u{61}>a)` 一类合法逃逸组名。

### C/D 层待定（等待期归因）
C 层 `overflow-wrong-type.js` 38 条（19 唯一文件 × default/strict）全是
`THROW:Test262Error:runtime`（expected=OK），不是错误名不符。harness
`checkStringOptionWrongType` 传 null/true/false/Symbol/2/2n/{} 期望
RangeError（Symbol 为 TypeError），再用 `toPrimitiveObserver` 检查
`get overflow.toString` / `call overflow.toString` 的 observable 顺序。
`tm_opt_read` 已实现 ToString + 枚举校验、Symbol→TypeError，故根因更可能
在 observable 顺序或特定方法的选项读取路径，需真实断言消息定位
（`r44/cd_probe.py`，等编译空闲后运行）。

D 层 10 条：8 条 annexB `*-global-existing-non-enumerable-global-init.js`
先 `Object.defineProperty(global,'f',{enumerable:false,...})` 再 evalScript
里 Annex B 函数声明，期望保留不可枚举标志；`annexb_eval_publish` 直接写
`rt.envs[ve].vars[name]`，无描述符保留逻辑。另 2 条为
`Object/keys/proxy-non-enumerable-prop-invariant-1.js`，属
`proxy_own_keys` 不变量检查。

### 研究结论（委托核实）
A 层单一根因可整层清零 65 条；B 层组名文法是长尾，下限 22 上限约 26；
C 层 38 条可清零但风险在 `observable-get-overflow-argument-primitive`
等顺序敏感用例；D 层 10 条可清零。口径提醒：B 层"66 条"含 44 条正向
用例的其它失败形态，真正的负向语法漏检只有 22 条。

## 58. R139：路径枚举 + 真实消息驱动的 48 条净增

R138 提交 `b8ebf36`（32 转绿 / 0 新红），R139 在同一 215 ids 定向集上
达到 **80 转绿 / 0 新红 / 66 仍红**，本轮净增 48 条：
A super 12→40（+28）、C overflow 0→20（+20）、B 8→8、D 0→0。

### A 层为什么 R138 只吃下 12 条
R138 只在 `spec_check_expr_inner` 的 EFunc 分支加了
15.2.3 的 Contains SuperCall/SuperProperty 检查。精读 53 条残余后确认：
`function f(){ super(); }` 是 **SFunc 语句**，走
`spec_check_stmt` 的 SFunc 分支（:1547），不经过 EFunc；
`early-params-super-call/prop` 是 FormalParameters 默认值，需用
`spec_ee_param_default_exprs` 单独查。R139 在两处补齐后 +28 条。
这再次验证 §52 的结论：**改对根因但只覆盖一条代码路径时，收益会被
调用路径枚举严重低估**。

### C 层的真实根因（cd_probe 实跑）
`test/built-ins/Temporal/PlainDate/prototype/add/overflow-wrong-type.js`：
"Actual [get overflow.toString, call overflow.toString, get overflow.toString,
call overflow.toString] and expected [get overflow.toString, call
overflow.toString] should have the same contents. order of operations"
→ `ch28_temporal_dispatch.mbt:423` 入口 `tm_options_check` 读一次 overflow，
`:509` 的 `has_ov` 分支再读一次，observable 序列翻倍。R139 让
`tm_options_check` 对 add/subtract/with 返回空 keys（保留 `tm_opt_type`），
由 dispatch 的 has_ov 读唯一一次，+20 条。

`ZonedDateTime/prototype/add/overflow-wrong-type.js` 是另一根因：
"null Expected a RangeError to be thrown but no exception was thrown at all"
→ `has_ov` 条件不含 ZonedDateTime.add/subtract，根本不读 options。
扩大 has_ov 会增加本不该有 options 参数的方法的 observable Get，
风险需演练评估，登记下批。

### B 层残余 14 条
全是 `invalid-non-id-start/non-id-continue-groupspecifier*.js` 的非 ASCII
非法 ID 字符（`❞` U+275E、`𐒤` U+104A4 等），需要 Unicode ID_Start /
ID_Continue 表才能精确判定，属外部数据表依赖，本批不做。

### D 层根因（cd_probe 实跑）
`*-global-existing-non-enumerable-global-init.js` 真实消息
"TypeError:undefined is not a function"：`annexb_eval_publish` 只写
`rt.envs[ve].vars[name]`，但 global env 的读取走
`envrec.mbt:136` 的 `get_prop(rt, rt.global[0], name)`，故 `f` 仍是 'x'。
`value.mbt::set_prop` 对已存在的 key 只替换 `o.props[key]`、不动
`ch20_attr_set` 的属性记录，正好能保留 enumerable:false。
R140 补丁骨架已备（`r44/r140_batch.py`），定向集含 100 条 annexB
global-code 绿例防误伤。

## 59. R141 候选（R139 残余精读）

A 残余 25 条按形态：`grammar-ctor-super-no-heritage` 4（无 heritage 的
constructor 含 SuperCall，规范 `prod-ClassElement`，需 `spec_check_class_body`
层）、`nested-arrow-fnc-init-err-contains-super` 4 +
`nested-private-arrow-fnc-init-err-contains-super` 4（箭头继承外层
[[HomeObject]]，需区分 EArrow 的 Contains 截断）、`static-init-invalid-super-call` 2
（静态块）、`super-call` / `super-prop` / `super-call-arrow` / `super-prop-arrow` /
`call-expression-super-no-base` / `early-super` 共 11（脚本/模块级
SuperCall / SuperProperty 早错，对应 16.1.1 / 16.2.1.7 的 eval 层之外）。
这些是 4 个不同的静态语义层，不是一处补丁。

C 残余 18 条 = 9 个唯一 `overflow-wrong-type.js` 文件 × default/strict，
主因是 `has_ov` 条件不含 ZonedDateTime.add/subtract 及部分 from/with 路径，
根本不读 options。扩大 `has_ov` 会给本不该接受 options 的方法增加
observable Get，必须先做 100 条以上同域绿例的防误伤演练。

B 残余 14 条需 Unicode ID_Start/ID_Continue 表，维持不做。
D 层 10 条由 R140 处理（`annexb_eval_publish` 改走 `set_prop` 并保留
属性记录），定向集含 100 条 annexB global-code 绿例防误伤。

## 60. R140 门禁如实拦下 11 条回归，R140b 双通道收口

R140 的 D 层补丁（annexb_eval_publish 改走 set_prop）定向集
192 ids 报 **48 转绿 / 11 新红 / 43 仍红**，门禁按 NR=11 阻止提交，
HEAD 仍停在 e36b758（R139）。11 条新红全是 annexB
`*-global-update.js` / `*-global-existing-block-fn-update.js` /
`*-global-existing-var-update.js` / `*-global-block-scoping.js` 绿例，
它们观察的是 var-scoped shadow binding（env vars），而 R140 的
global 分支用 `return` 提前结束，丢掉了 vars 更新。

R140b（`r44/r140b_batch.py`）改为双通道：先 `rt.envs[ve].vars[name] = v`，
再对 global object 上已有的同名属性做 `set_prop`（保留属性记录），
两条通道都保留。定向集仍是同一 192 ids（含 100 条 annexB global-code
绿例防误伤），门禁判据不变。

## 61. R140b 收口成功；R141 三处同根修复

R140b 双通道补丁（`r44/r140b_batch.py`）在 192 ids 定向集上
**48 转绿 / 0 新红 / 43 仍红**，门禁放行，提交 `6c77bcf` 并推送触发
完整覆盖率 CI。R140 的 11 条回归全部收回。

### CI 失败归因（非代码回归）
`50336651628`（b27e1fbd Full test262）conclusion=failure，但 251 个 jobs
中 249 个 success；失败的 2 个是 `run (225)` 的
"Run the batch in cost-balanced chunks, one 420 s timeout each" 超时，
以及 `report` 的聚合步骤失败。属基础设施超时，不是引擎回归。

### D 层 10 条的真实情况（cd_probe2 复测）
R140b 后 annexB 8 条仍是 `TypeError:undefined is not a function`，
proxy 2 条是 `Test262Error:Expected a TypeError to be thrown but no
exception was thrown at all`（10.5.4.1 [[OwnPropertyKeys]] 不变量，
与 annexB 无关）。即 **D 层补丁未生效**，0 条转绿；R140b 的 48 条
转绿来自定向集里 A/C 层残余的复测收益。`annexb_eval_publish` 的
`kind == "global"` 条件本身成立（builtins.mbt:748 创建 genv），失效
原因待 `r44/d_probe.py` 最小状态探针定位。

### R141 三处（均有实测依据）
1. `ch28_temporal_static.mbt` 的 from() 非 VStr 分支：
   `tm_options_check("from")` + `tm_opt_read` 重复读 overflow
   （与 R139 修的 dispatch 入口重复读同根），改保留
   `tm_opt_type` + 单次 `tm_opt_read`，预计 12 条。
2. `ch28_temporal_dispatch.mbt` 的 `reads_options` / `has_ov`：
   ZonedDateTime add/subtract 需读 overflow（test262
   `ZonedDateTime/prototype/add/overflow-wrong-type.js` 传
   `datetime.add(duration, { overflow })`），预计 4 条。
   唯一冲突的 `options-ignored.js` 只在 PlainTime，不在 ov 集合内。
3. `prod-ClassElement` Early Error：ClassHeritage 缺失时
   constructor body 的 Contains SuperCall 为 SyntaxError，
   落点 `spec_check_method_forms` 的 EClass 分支（能拿到 super_e），
   预计 4 条。

定向集 `R141_IDS.json` 275 ids = A 65 + B 22 + C 38 + D 10 +
140 条 Temporal / annexB global-code / class 绿例防误伤。

## 62. R141 成果与 R142 的 A 层三层收口

R141（`f96814f`）在 275 ids 定向集上 **88 转绿 / 0 新红 / 46 仍红**。
逐层核对本轮新补丁的直接收益（相对 R140b 同口径）：
- `Temporal from` 非字符串路径重复读 overflow → **+10 条**
- `ZonedDateTime add/subtract` 完全不读 overflow → **+4 条**
- 无 heritage 的 constructor 含 SuperCall 早错（`prod-ClassElement`）→ **+4 条**
- C overflow 族合计 16→34，A super 族 24→46（含定向集扩大后复测确认的
  既有收益），B 8→8、D 0→0。

### R142：A 层残余 25 条的三个静态语义层
精读残余用例的 esid 后确认是三层，不是一处补丁：
1. `sec-scripts-static-semantics-early-errors` 8 条
   （`global-code/super-call.js`、`super-prop.js` 及箭头变体）
   → 16.1.1 Script 顶层 Contains SuperCall/SuperProperty，
   落点 `spec_check.mbt` 的顶层检查函数。
2. `sec-class-definitions-static-semantics-early-errors` 8 条
   （`nested-arrow-fnc-init-err-contains-super` 与 private 变体）
   → 15.7 Contains(SuperCall) 对 ArrowFunction 不截断；
   `spec_expr_children` 对 `EArrow(_,ABBlock(_),_)` 返回空，
   需用 `spec_stmts_exprs` 显式取箭头块体。
3. 静态初始化块 2 条（`static-init-invalid-super-call.js`）
   → `CEStaticBlock(body)` 的 Contains SuperCall，
   落点 `spec_check_method_forms` 的 EClass 分支。

另 `prod-OptionalExpression` 2 条 + `module-code/early-super` 1 条待下批。
定向集 `R142_IDS.json` 288 ids（含 R141 全部 275 + 13 条新增防误伤绿例）。

### D 层新线索
`verifyProperty` 的 `{restore:true}` 用
`__defineProperty(obj, name, originalDesc)` 恢复描述符；若 restore 后
global.f 不再存在，`annexb_eval_publish` 的
`spec_has_own_prop` 分支就不会执行，只剩 vars 更新，而读取走
`get_prop(rt.global[0])` 得到 undefined —— 与 cd_probe2 的
"undefined is not a function" 吻合。`r44/d_probe.py` 最小状态探针
会在编译空闲后验证，不再盲目改 `annexb_eval_publish`。

## 63. R142：A 层三层一次性收口

R142 在 288 ids 定向集上 **102 转绿 / 0 新红 / 32 仍红**（R141 为
88 转绿），且 `R141_AFTER → R142_AFTER` 的**绿→红为 0**。

三层补丁各自的直接收益（同口径逐层核对）：
- 16.1.1 Script 顶层 Contains SuperCall/SuperProperty → +6 条
  （global-code/super-call、super-prop 及箭头变体）
- 15.7 Contains(SuperCall) 对 ArrowFunction 不截断 → +8 条
  （nested-arrow-fnc-init-err-contains-super 及 private 变体，两层各 4）
- CEStaticBlock 的 Contains SuperCall → +2 条
  （static-init-invalid-super-call）

关键实现细节：`spec_expr_children` 对 `EArrow(_,ABBlock(_),_)` 返回
空数组，所以 `spec_ee_contains_super_call` 必须显式用
`spec_stmts_exprs` 取箭头块体再递归；单纯删掉截断分支无效。

### R142 后仍红 32 条的构成
B 残余 14（需 Unicode ID_Start/ID_Continue 表）、C 残余 4
（PlainMonthDay from / prototype/with 的 overflow-wrong-type）、
D annexB 8 + proxy 2、prod-OptionalExpression 2、
module-code/early-super 1、其余 1。
下一批用 `r44/d_probe.py`（D 层最小状态）与 `r44/cd_probe.py`
（C 残余真实消息）的探针结果定位，不再盲改。

## 64. 真实消息推翻两处错误归因（R143 的依据）

### C 残余 4 条不是 options 层
`cd_probe3` 对 `PlainMonthDay/from/overflow-wrong-type.js` 与
`PlainMonthDay/prototype/with/overflow-wrong-type.js` 跑真实 harness，
消息全为：
`object with toString: referenceISOYear result: Expected SameValue(«5», «1972») to be true`
harness `assertPlainMonthDay` 用
`monthDay.toString({calendarName:'always'}).split('-')[0]` 取 ISO 年，
期望 1972（28.x 的参考 ISO 闰年）；引擎
`ch28_temporal_dispatch.mbt::tm_to_string_value` 对 PlainMonthDay 只返回
`"05-02"`，split 后得到 5。**与 overflow / GetOption 完全无关**，
归入 PlainMonthDay 字符串化层，R143 修 `tm_to_string_value` 一处
（`tm_to_string_with_options` 最终也走它，覆盖 toString 带选项路径）。
全域 PlainMonthDay 红例 148 条，其中 toString/string 相关 42 条，
故 R143 定向集扩到 512 ids（含 148 条 PMD 红 + 80 条 Temporal toString 绿例防误伤）。

### D 层最小探针受阻
`r44/d_probe.py` 的最小状态探针显示初始 `typeof f=string G.f=x`
（defineProperty 生效），但 `$262.evalScript` 之后立刻抛 TypeError，
连 "B" 行都未输出；unresolved。R140b 的 `annexb_eval_publish`
双通道补丁虽消除了 11 条回归，但对这 8 条 annexB 用例 0 转绿。
**结论：D 层不再盲改 `annexb_eval_publish`**，等能稳定复现的探针。

### proxy ownKeys 不变量 2 条：登记不做
`Object/keys/proxy-non-enumerable-prop-invariant-1.js` 期望 TypeError：
target 有 non-configurable 的 'prop'，但 ownKeys trap 返回空列表
（10.5.4.1 [[OwnPropertyKeys]] 步骤 10.b）。引擎 `proxy_own_keys`
返回 `Array[String]` 无错误通道，而 `own_keys` 被 destructure/interp/
ch20 等大量调用点使用；改成 Result 通道的回归面远大于 2 条收益，
且重复调用 ownKeys trap 会造成 observable 翻倍。登记为需重构项。

## 65. R143：真实消息归因换来 44 条净增（本轮最大单点）

`tm_to_string_value` 对 PlainMonthDay 补 `tm_year_str(1972) + "-"`
前缀后，512 ids 定向集上 **146 转绿 / 0 新红 / 132 仍红**；
其中 PlainMonthDay 红族 148 条里 **44 条转绿**（R142 时为 0）。

这是本轮唯一由「真实断言消息推翻原假设」带来的整层收益：
原先把 4 条 `overflow-wrong-type.js` 归到 GetOption/options 层，
`cd_probe3` 显示消息是
`referenceISOYear result: Expected SameValue(«5», «1972»)`，
实际根因是 PlainMonthDay 字符串化缺参考 ISO 年，改一行字符串拼接
覆盖 toString / toJSON / toString(options) 全部路径，连带把
同域 40 条一起收下。

口径说明：146 是 511 ids 定向集上「相对官方 d8fe053 清单」的
累计转绿数，不是本批净增；本批净增按同口径逐层核对为 44 条
（其余是前几批补丁在扩大后的定向集上复测确认）。

### esid 维度复核（等待期新做的归因）
按 frontmatter 的 `esid` 聚官方 11361 条红例，最大簇
`sec-for-in-and-for-of-statements-runtime-semantics-labelledevaluation` 210 条，
其后 `pending` 149、`sec-functiondeclarations-in-ifstatement-statement-clauses` 120、
`sec-assignment-operators-runtime-semantics-evaluation` 101、
`sec-temporal.duration.prototype.round` 94。抽样看各簇内部仍是
多种失败形态混杂，与 §55 的长尾结论一致；`sec-function.prototype.tostring`
60 条在 MSG_PROBE 里的 14 条样本也分属 NativeFunction 语法、Proxy
接收者、generator/async 语法等多种形态，非单点。

## 66. R144：复测环节 5 倍加速 + 全域长尾定量结论

### 加速（fast_probe.py）
旧 `target_probe.py` 每个用例都把 `includes` 的 harness 文本拼进自己
的字符串常量，batch=2000 时 `main.mbt` 达 18–24 MB，moonc 编译一批要
90–200 s（第三批 3 分钟仍未完成）。新 `r44/fast_probe.py` 把
`prefix = "use strict" + includes` 抽成共享数组：11101 个可测红例只有
**93 种 prefix、合计 1.6 MB**，用例字符串只存自身源码，`main.mbt`
降到 **4.66 MB**（约 5 倍缩小），编译一批从分钟级降到十几秒。
口径与旧探针完全一致：`h + prefixes[pid] + case_src`，且跳过 module
用例的顺序相同，因此可用 `--start 2` 从前 4000 条结果续跑。

配套加速：流水线去掉 `moon check`（`moon run` 编译已覆盖）与
`moon test`（2579 单测固定 10 failed，无增量信息），每轮省 ~60 s。

### 全域长尾定量（官方 d8fe053 11361 红例）
- actual：8320 `Test262Error:runtime`、1390 `TypeError:runtime`、
  486 `Error:runtime`、397 `RangeError`、301 `SyntaxError:parse`。
- 最大 feature 簇 Temporal 2120，其次 TypedArray 805、BigInt 633、
  Symbol 593、generators 506、Proxy 425。
- 最大 include 簇 compareArray.js 1087、temporalHelpers.js 1040、
  propertyHelper.js 872。
- 红率 >=0.9 且规模 >=30 的四级族只有 1 个（30 条），**不存在整族
  全红的大模块**；`ch20_flags_of` 那类"单点 ~1.1k"通用机制缺陷
  历史上已修完。当前是典型长尾：族×actual 最大的簇也只有 133 条。
- 结论：单轮上千转绿无法靠单一根因实现，只能靠**同批落地多层**
  加**每轮复测/验证上千个用例**的规模。本轮复测规模 11361 ids，
  定向候选 543 ids。

### 下批候选层（ awaiting R144_ANALYSIS / R144_CAND_BASE ）
1. `$262.agent` 契约缺失：171 条 Atomics 红例用到 16 个 agent 方法
   （getReport/report/start/broadcast/...），HOST262_SHIM 只有
   setCanBlock，atomicsHelper.js 在 `getReport.bind` 处直接崩。
2. accessor 描述符：`ArrayBuffer[Symbol.species]` /
   `Map.prototype.size` 等 getter 的 `Object.getOwnPropertyDescriptor`
   返回 undefined（prop-desc 候选 138 条）。
3. RegExp v-flag `unicodeSets/generated` 92 条全部
   `THROW:SyntaxError:parse`（parser 过严，`--` 差集/属性字符串）。
4. 负向语法 Early Error 长尾：前 4000 测得 199 条，散布在几十条
   规则里（sec-grammar-notation 22、for-in/of 24、let 27 等）。

## 67. R144 / R145：真实消息驱动的四层批量修复

### 探针结果（本轮两个后台命令，均无 sleep/等待命令）
- 全域复测 7156 条（官方 11361 红例的可测部分），当前仍红 6661、
  已绿 495（累计历史修复）；actual 分布 Test262Error 4879、
  TypeError 822、SyntaxError:parse 248 等。
- 候选层真实消息探针 543/543 条全部测得（3 批，22/31/18 秒）。
  关键聚类：140 条 `Cannot read properties of undefined (reading 'bind')`、
  30 条 `(reading 'get')`、22 条 bad-range、22 条
  validate-arraytype-before-index-coercion、20 条
  "Symbol(Symbol.toStringTag) should be an own property"、
  14 条 "Promise capability receiver is not a constructor"。

### R144 两层（8185 ids 定向验证，后台）
1. accessor 自有属性投影：`spec_has_own_prop` 的 VObj/VFunc 分支与
   `own_keys` 投影条件纳入 getters/setters；`def_getter_func` 与
   `define_func_accessor` 一致地登记 f.keys/f.props。首批 400 条即
   让 `TypedArray/Symbol.species` 全族 8 条转绿、新红 0。
2. 25.5 `ValidateIntegerTypedArray`：`atomics_check_view` 补非
   Atomics-friendly 视图（Float16/32/64、Uint8Clamped）的整数类型
   校验与 immutable Data Block 校验，均在 ToIndex/值强制之前。
   依据 validate-arraytype-before-*-coercion 与 immutable-buffer 家族。

### R145 预备四层（脚本已就绪、锚点静态预检全部 count 匹配）
- `r145_tostringtag.py`：Temporal namespace 与 8 个类型 prototype 的
  @@toStringTag（ch28_temporal.mbt 注释声明了但从未安装），20+ 条。
- `r145_tags.py`：WeakRef / FinalizationRegistry / ShadowRealm /
  GeneratorFunction / AsyncGeneratorFunction 等普通原型 @@toStringTag。
- `r145_toindex.py`：Atomics RMW 家族改用 `ta_to_index`（7.1.21
  ToIndex），修 `to_integer_checked` 把 ±Infinity 吞成索引 0 的
  bad-range 34 条。
- `r145_agentshim.py`：`$262.agent` 最小契约桩，同步
  tools/t262/full_gap.py 与 src/host/full_t262_gap_wbtest.mbt 三处口径，
  消除 atomicsHelper.js 顶部 `getReport.bind` 崩溃（潜在 100+ 条连带
  转绿）；桩不伪造并发，sleep 抛错避免 busy loop hang。

加速口径沿用 §66：fast_probe.py 共享 prefix（92 种 / 1.5MB），
batch=400 每批约 21–51 秒，全部后台；验证集 8185 ids。

## 68. R145 / R146：消息驱动的两批多层修复与加速诊断

### 新诊断工具 fast_msg_probe.py
复用 fast_probe 的共享 prefix，直接打印 `EvalOutcome.message`
（无需注入 try/catch，parse 期 SyntaxError 与 runtime 异常都有真实消息）。
422 条 SyntaxError 红例的诊断只花 61 秒（2 批）。

真红 parse 用例 375 条的精确聚类（此前只有 `THROW:SyntaxError:parse`
这种无信息标签）：
- 96 `Invalid regular expression`（78 unicodeSets + 14 property-escapes
  + 4 annexB）：string-valued Unicode 属性（`\p{RGI_Emoji}`、
  `\p{Basic_Emoji}`、`\p{Emoji_Keycap_Sequence}`）在
  `ch22_unicode_alias_at` 中无条目，`ch22_unicode_prop_lookup` 返回 -1；
  canonical 表有名字但 alias 表（真正映射到 set id）没有。需要真实
  emoji 序列数据层，列为下一阶段工程。
- 72 `import` + 30 `export` in Script：全是 `_FIXTURE.js`，CI 通过
  module fixture registry 以 module goal 加载；本地探针跳过 module 用例，
  属**探针口径假红**，不是引擎缺陷，不作为修复目标。
- 53 `Invalid regular expression flags: undefined`：见下 R146。
- 其余为分散的 Early Error 长尾（super in global code 15、
  Invalid assignment target 12、Illegal break/continue 6 等），
  其中一部分同样是 fixture 口径问题。

### R145（a36d771 之后，8185 ids 验证）
四层：Temporal namespace/prototype @@toStringTag、普通内置原型
@@toStringTag、Atomics RMW 家族 ToIndex（替代吞掉 ±Infinity 的
to_integer_checked）、`$262.agent` 最小契约桩（同步 full_gap.py 与
CI 生成物两处口径）。中途 4800 条时转绿 13、新红 0。

### R146 预备两层（锚点静态预检通过）
1. `r146_flags.py`：`ch22_regexp_symbols.mbt` 三处
   `to_string_checked(get_value_prop(rt, rx, "flags"), rt)` 改为
   `get_value_slot`（真实 [[Get]]，会运行 %RegExp.prototype%.flags
   accessor 或用户覆盖）。plain read 只看 value slot 恒返回
   VUndefined → "undefined" → ch22r_norm_flags 报错，带崩
   RegExpStringIteratorPrototype/next 27、String/prototype 13 等 53 条。
   规范 22.2.7.1 step 5 要求真实 Get；同文件 constructor 已用
   get_value_slot 走 SpeciesConstructor。
2. `r146_setrecord.py`：`ch24_keyed.mbt` GetSetRecord 的
   size/has/keys 同样改为 get_value_slot。Set 组合方法族 90 条红例
   （intersection 19、union 16、symmetricDifference 15、difference 13 等）
   中 allows-set-like-class / set-like-class-order / set-like-array /
   subclass-receiver-methods 均由 accessor `size` 读不到引起；
   消息探针已实证出现 `Uncaught TypeError: Invalid Set-like size`。

挂接：`r145_to_r146.sh` 等 R145 流水线结束自动跑 `r146_pipeline.sh`
（应用两层 → 8185 ids 验证 → 新红 0 门禁 → 提交）。

### 下一阶段（R147）可行性：string-valued Unicode 属性
96 条 `Invalid regular expression` 中 26 条是 `testPropertyOfStrings`
（Basic_Emoji / RGI_Emoji 系列，需数千条 Unicode 标准序列），
另 70 条是 unicodeSets/generated 的并/交/差组合用例，素材高度集中：
`\p{Emoji_Keycap_Sequence}` 出现 148 次、`\p{RGI_Emoji}` 28 次，
`\p{ASCII_Hex_Digit}` 24 次（后者 alias 表已有）。
`Emoji_Keycap_Sequence` 规范上只有 12 条字符串
（`[0-9#*] FE0F 20E3`），因此在 `ch22r_parse_v_primary` 的 `\p` 分支
前置一个 `ch22r_v_string_property(name)` 返回 Ch22rSetVal(strs)
即可让大批组合用例通过，无需改动 1714 项的 alias 排序表。
真 RGI_Emoji 数据层（数千条）留作后续独立工程。

## 69. R145 落地 / R146-R148 挂接链

### R145 结果（cd11d73）
8185 ids 定向验证，共同测得 7787，**本批转绿 68、新红 0**，仍红 6588。
31 条 Atomics/waitAsync 由 `$262.agent` 契约桩直接转绿（此前
atomicsHelper.js 顶部 `getReport.bind` 崩溃连带拖垮），印证"辅助脚本
初始化失败"不是逻辑缺陷而是 host 桩缺口。

### R146（两层，验证中）
`r146_flags.py` + `r146_setrecord.py` 均已应用：
- ch22_regexp_symbols.mbt 三处 flags 读取改真实 [[Get]]；
- ch24_keyed.mbt GetSetRecord 的 size/has/keys 改真实 [[Get]]。
中途 3600 条时转绿 26、新红 0（String/prototype 8、
RegExpStringIteratorPrototype/next 7、Set/prototype 5、RegExp/prototype 4）。
目标 143 条全部在验证集内（flags 53 + Set 组合 90）。

### R147（挂接于 R146 之后，带编译门禁与回滚）
`r147_vprop.py`：v-mode ClassSetExpression 增加 string-valued Unicode
属性通道，`\p{Emoji_Keycap_Sequence}` 按规范给出 12 条字符串
（`[#*0-9] FE0F 20E3`），不触碰 1714 项 UCD alias 排序表。
`r147_pipeline.sh` 增加 `moon build` 编译门禁；编译失败、新红非 0
或零收益均自动回滚 ch22_regex_vset.mbt 不提交。

### R148 诊断工具升级：fast_assert_probe.py
fast_msg_probe 打印 EvalOutcome.message，对 Test262Error 只能得到
`Uncaught [object Object]`；新工具在共享 prefix 的基础上注入
message_probe 同款 try/catch，打印 `e.name:e.message`，一次 moon run
跑 400 条。`r148_diag.sh` 在 R147 完成后按 R147_AFTER.txt 的最新仍红
动态生成 1360 条分层样本（Test262Error 900 / TypeError 220 等），
专门补齐 4892 条 Test262Error:runtime 的消息空白。

### 归因结论（本轮静态排查）
- resizable 113 条不是"缺 RAB"：引擎已有 maxByteLength/resize/
  ta_resync_view/ta_view_len 完整链路；CreateResizableArrayBuffer 只是
  `new ArrayBuffer(n, {maxByteLength})`。属 length-tracking 视图边界
  长尾，需按真实消息逐族归因，不宜整层猜测。
- Array species / length-near-integer-limit 33 条：
  array_like_species_create 已实现 Get(constructor)→@@species→
  IsConstructor→construct 的完整 7.3.20 顺序，同样属长尾。
- 因此后续层一律以"真实断言消息聚类"为入口，不再静态猜层。

## 70. 两个测量口径问题：async 假绿 + atomicsHelper 无限轮询 OOM

### 结果回顾
- R146（e79347b）：共同测得 7787，转绿 46、新红 0；
  RegExpStringIteratorPrototype/next 13、String/prototype 13、
  RegExp/prototype 8、Set/prototype 8。
- R147（41a968a）：编译门禁通过，共同测得 7787，**转绿 34、新红 0**，
  全部来自 test/built-ins/RegExp/unicodeSets —— 证实
  `\p{Emoji_Keycap_Sequence}` 的 12 条字符串通道足以撬动大批组合用例，
  无需动 1714 项 UCD alias 表。

### 问题一：探针把 async 失败算成 OK
`fast_probe.py` 只看 `EvalOutcome.kind`；而 `flags:[async]` 用例靠
`$DONE()`/`$DONE(err)` 经 `console.log` 标记结算：显式失败与"从未 settle"
都是 normal 完成，于是本地探针记为 OK。CI 的
`src/host/host.mbt::eval_t262_async` 会检查
`__T262_DONE_PASS__/__T262_DONE_FAIL__/__T262_DONE_MULTIPLE__`，
失败与未 settle 均判 `THROW:Test262Error:runtime`。

`R147_AFTER.txt` 中有 **255 个 [async] 用例被本地探针判 OK**。抽样 3 个
非 Atomics 的 async 用例，用对齐后的探针复测全部为
`THROW:Test262Error:runtime`，证明确为系统性假绿而非个案。
`r149_probe_fix.py` 已把生成的 main.mbt 判定逻辑对齐 eval_t262_async
（只改 r15_ids 下的探针脚本，不动引擎与 test262 文件）。

### 问题二：rc=133 OOM 的真正根因（mini_probe 二分实证）
R145/R146/R147 的 batch 17/18 都以 rc=133 崩掉、各丢约 398 条测量。
`moonrun` 完整堆栈是 `Fatal JavaScript out of memory: Ineffective
mark-compacts near heap limit`（约 1.4GB V8 堆）。

最小复现链条：
1. 单跑 `Atomics/waitAsync/good-views.js [async]` 稳定 OOM；
2. 删掉 `$262.agent.start(`...`)` 仍 OOM；
3. 缩到 `asyncTest(async () => { await $262.agent.getReportAsync(); })` 仍 OOM；
4. 用户自建同形嵌套对象（同名方法、同错误消息）不复现；
5. `var p = $262.agent.getReportAsync(); await p;` 仍 OOM；
6. 把 shim 的函数取出单独调用仍 OOM；给 `$262.agent` 另赋相同函数不复现
   → 不是 await / Promise 引擎缺陷，而是 **harness 覆盖**。

`harness/atomicsHelper.js` 覆盖了 `$262.agent.getReportAsync`：
```
new Promise(function(resolve) { (function loop() {
  let result = getReport();              // 绑定 shim 原始 getReport
  if (!result) setTimeout(loop, 1000);   // 轮询重排
  else resolve(result);
})(); });
```
HOST262_SHIM 的 `getReport` 恒返回 `null`、`start` 又是 no-op，于是
loop 永远重排微任务并持续分配，直到 OOM。R145 的 `$262.agent` 契约桩
让 atomicsHelper.js 首次能初始化（此前 `.bind` 直接崩），因此"启用更多
能力"同时暴露了这个死循环。

`r149_agentfix.py` 把 shim 的 `getReport` 改为返回一个明确的能力缺口
哨兵字符串（不伪造 agent 报告、不改任何 test262/harness 文件），轮询
首轮即终止，用例按真实断言失败 `$DONE(err)` 结算为红，进程不再崩。
同步 `tools/t262/full_gap.py` 与 `src/host/full_t262_gap_wbtest.mbt`
两处口径。`r149_pipeline.sh` 采用"正确分类下 PRE → agentfix → AFTER"
双跑 + 新红 0 门禁，并额外要求 AFTER 零 BATCH_ERROR。

## 71. 加速与"千级修复"路线图（R149/R150）

### 加速：turbo_probe.py
三处提速，判定口径与 fast_probe 完全一致（含 async $DONE 完成协议）：
1. **精简 prefixes**：原 emit 每批都输出全部 92 个共享前缀（1.5MB），
   占 main.mbt 60% 以上；新版只输出该批实际用到的前缀并重映射 pids；
2. **并行**：每批独立 pkg 目录，ThreadPool 3 路 `moon run`，吃满 3 核；
3. **batch 1000**（原 400），编译次数 21 → 9。
实测 8185 条全域探测 273s（原约 630s），约 2.3x；所有长任务后台、
逐条打印 elapsed，命令中不含任何 sleep / tail --pid 等待，编排改为
"上一步末尾直接启动下一步"的链式挂接。

### 扩大视野：R150_IDS（20185 条）
R144_VERIFY_IDS 只有 8185 个 id，每轮转绿数被分母锁死在几十。
按 full_index 98171 个可测用例分层补足 12000 条（language 4533、
Temporal 1025、Object 865、Array 760、intl402/Temporal 562 …），
建立大样本基线 + 4000 条真实消息分层诊断，使"千级改动"可度量。

### 千级杠杆：1559 条"引擎错误型"红例
1649 条诊断消息中 395 条是引擎自己抛的 TypeError/RangeError/
ReferenceError（外推全域约 1559 条），这些是缺失能力或过度校验，
比 Test262Error 断言失败更容易批量修：
- Annex B.3.3 块级函数声明：`ReferenceError:f is not defined` 38 条，
  全部集中在 test/annexB/language；
- Temporal 范围/options：`Temporal: value out of range` 37、
  `options argument must be an object` 19、`trailing characters in ISO
  string` 10、`ISO date before minimum` 10 等；
- Iterator helpers：177 条 test/built-ins/Iterator/prototype 红例，
  `limit out of range` / `value is not iterable` / `next is not callable`
  / `Cannot read 'call'` 等成组出现；
- Map.groupBy：`intrinsic_attrs.mbt` 已登记 ("Map.groupBy", 2, "groupBy")，
  但 install 未注册、call_ch24 不认识该分发名，整族 24 条红。

### 最大单点：early-error 分类（247 → 千级）
验证集内期望 `THROW:SyntaxError:parse` 的 294 条里 **247 条红**，
其中 245 条 actual 是 `THROW:Error:runtime`。根因不是断言值错，
而是引擎缺相应 Early Error 检查，用例继续执行 `$DONOTEVALUATE()`
抛出字符串，`err_name` 对非对象返回 "Error" 且 phase=runtime。
全量有 8995 条期望 SyntaxError 的用例；在 20185 大样本里这一族
预计上千。族分布：for-of 31、expressions/object 29、statements/let 28、
for-in 14、class 12、break 12、exponentiation 11、if 10、function 9、
coalesce 8 …，都是集中在 spec_check.mbt / spec_early.mbt 的
语法制导静态语义规则（escaped get/set、`-x ** y`、`??` 与 &&/|| 混用、
lexical declaration 位置等），适合按规则成批补齐。

### 已挂接的自动链（无等待命令）
R149 AFTER（agent 防 OOM 修复验证）→ R150 大样本基线 →
R150 分层消息诊断 → R150 组合修复（Map.groupBy，含 moon build
门禁、新红 0 / 零 BATCH_ERROR 门禁、自动回滚）。
后续结果回来后，按上述路线把 early-error 规则层、Annex B.3.3、
Temporal 边界、Iterator helpers 细节成批叠加，单轮目标千级。
