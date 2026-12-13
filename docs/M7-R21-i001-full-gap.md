# M7-R21：I-001 定向批精确清零（本地终局）

> 轮次：R21（用户连续「继续 / 深入」指令）
> 分支：`feat/date-semantics-i014`（沿用 R20 分支，未合 main）
> 起点：R20 终局 CI `49073161804`，I-001 余额 347（`ISSUES.md` Step 2 ④
> 指定的「最老/最小、可精确清零」目标）
> 口径：本地 `moon test` 定向批 **2503 / 2503**，不是 CI 89,403 全量口径。

## 结论

I-001 的本地定向批由 **347 失败 / 2503** 打到 **0 失败 / 2503**。
全程未改 test262 源码、未改期望值、未缩分母、未新增 issue ID。
`moon fmt` / `moon check`（0 warning, 0 error）/ `moon test` 全绿；
`triage.py --neg-watch` 8955 条 parse-negative 的**真实负例回归 0**；
`verify_charter.py` 章程分母门禁通过（89,403，仅 staging / intl402 排除）。

**不销账**：章程红线「未经 CI 复核不得销账」。I-001 仍为 `open`，
`close_issue.py` 需要新一次 CI run 的 `still = 0` 才能转 fixed；
本地全绿只是提交前的回归证据，不冒充 CI 口径。

## 根因清单（按规范条款，不按用例名）

### 15.7 Private Names / ClassDefinitionEvaluation

- **brand 机制**：每次 ClassDefinitionEvaluation 分配唯一 brand
  （`RT.private_brand` / `private_brand_seq`），`#x` 在 arena 中的存储键
  编码为 `#<brand>:#x`。不同类里同名私有成员不再串台，
  `PrivateFieldGet/Set` 先比对 receiver 上的 brand，foreign object 抛
  TypeError。`Func.private_brand` 用单元素 Array 保持跨 struct 拷贝共享。
- **反射边界**：`has_prop` / `spec_has_own_prop` / `own_keys` 统一过滤
  `is_private_prop_key` 与 `_private_brand`；私有成员不是属性键。
- **静态私有 accessor**：`Func` 新增 `getters` / `setters` 表与
  `define_func_accessor`，静态私有 getter/setter 挂在构造函数上。
- **classScope**：F 在 ClassElement 求值之前创建并绑定 className，
  静态块与装饰器里的 `@C.#$` 不再撞 TDZ；`ctor_params` / `body`
  用共享数组后填，`length` 在填充后重算。
- **装饰器 lexical brand**：DecoratorExpression 属于外围代码的
  PrivateEnvironment，`outer_brand` 在求值装饰器时临时恢复。
- **静态 this**：静态字段初始化器与 ClassStaticBlock 的 `this_v` = F。
- **SetFunctionName**：类方法（含私有标识符）安装 `name`。
- **私有继承给 bound function**：`Function.prototype.bind` 生成的
  bound function 继承 target 的 `private_brand`。

### 15.7 / 15.5 / 14.6 语法层

- **ClassHeritage**：直接 `class extends () => {}` 是 Syntax Error，
  `class extends (() => {}) {}` 是合法语法、运行时 TypeError
  （`is_constructor_value` 检查）；用 `(` 后一 token 区分箭头自身参数表
  与包裹括号，恢复 `class-heritage-array-literal-arrow-heritage` 负例。
- **[Yield] 参数化**：`yield` 只在 generator 体是 YieldExpression，
  其余场合是 IdentifierReference；补 `void yield` 等模板的 EE。
- **yield 弱绑定**：`yield 3 + yield 4` 的 EYield 操作数内含 EBinary
  且有 YieldExpression → Syntax Error；`(yield 3) + (yield 4)` 合法。
- **yield 无操作数**：`:` 也终止 ConditionalExpression 的 consequent。
- **14.5 标签**：嵌套栈 `spec_label_nest_stack` 区分嵌套重名（EE）与
  兄弟同名（合法）；`labels` 仍是全程序扁平集合供 break/continue 校验。
- **14.6.4/5 LHS**：新增 `SForInAssign` 与 `[~In]` 参数 `Parser.no_in`，
  `for (this.#field of [1])` 走 PutValue；`is_simple_for_in_target`
  把 AssignmentPattern 让给 BindingPattern 路径，避免 100 条负例假绿；
  `for (async of ...)` 按条款拒绝。
- **16.2 匿名默认导出类**：`export default class { ... }` 的绑定为
  `default`（className），静态字段里 `this.name === "default"`。

### 27.x / 10.5 运行时

- **生成器 CEK**：`ESeq` 的 stub 改为 `KSeqItem` 逐项求值，
  comma 表达式里每个 `yield` 都能挂起（`*g4() { yield, yield; }`）。
- **async 返回 adopting**：`make_promise` 走 `ch27_resolve`，
  `async m(){ return this.#m(); }` 不再把内层 Promise 当值 resolve。
- **10.5 Proxy**：新增 `proxy.mbt` 骨架（`proxy_create` / `proxy_trap` /
  `proxy_own_keys` / `proxy_should_copy_key`），`own_keys` 转发
  `ownKeys` trap；BindingPattern 与 ObjectAssignmentPattern 的 rest
  都按 7.3.17 CopyDataProperties 先 GetOwnProperty 再 Get，
  只对未排除键调用 `getOwnPropertyDescriptor` trap。
  `Proxy` 从 `native_is_constructor` 的 non_ctors 表移除并注册全局。

## 门禁记录

| 门禁 | 结果 |
| --- | --- |
| `moon fmt` / `moon check` | 0 warning, 0 error |
| `moon test` | **2503 / 2503**（起点 2429 / 2503） |
| `triage.py --neg-watch` | 8956 批，真实负例回归 **0**（曾出现 100 条 / 2 条，均按条款收窄修复） |
| `verify_charter.py` | OK，分母 89,403，非法排除 0 |
| 定向批余额 | I-001 347 → **0**（本地） |

## 遗留与下轮

1. 触发新 CI run，用 `close_issue.py ci_failures_49073161804.json.gz <新>` 对账；
   `still = 0` 且 `new = 0` 才把 I-001 标 fixed，open 21 → 20。
2. Proxy 目前只实现 `ownKeys` / `getOwnPropertyDescriptor` 两个 trap 与
   构造；`get` / `set` / `has` / `deleteProperty` / `apply` / `construct`
   等 10.5 internal methods 及 invariants 仍属 I-010 等聚类，未纳入本轮。
3. 修 parse/语义根因时反复出现「负例原先靠同一缺陷恰好报 SyntaxError」的
   假绿转正例回归；`--neg-watch` 必须放在改动前后各跑一轮。
