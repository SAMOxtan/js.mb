# R5b 复盘：放宽语法后必须补齐的 12 项 Early Error

## 现象

R5 CI run `48594862166`：35,457 / 89,403 = 39.66%，
对账 R4b → R5 = **904 转绿 / 499 新失败**。

499 条里 479 条是 `negative: phase: parse, type: SyntaxError`
的模板，观测从 `THROW:SyntaxError:parse`（R4b 的**假通过**——
整段语法根本解析不了，恰好撞上期望）变成
`THROW:Error:runtime`（`$DONOTEVALUATE()` 被放行）；
另 20 条是 `expected: OK` 的
`test/built-ins/{Function,eval}/private-identifiers-not-empty.js`。

按章程 Step 2 优先级 ①，regression 不归零不得更新基线。

## 这是第六次同一条教训

R1 方法修饰符 → 370 regression；R2 FormalParameters → 50；
R2b strict directive → 4；R2c `super.#x` → 0；
R3 箭头头 → 100；R3b 解码 ReservedWord → 0；
R4 三族语法 → 16；R4b 14.6.4/5 yield EE → 0；
**R5 四个语法根因 → 499**。

而且 R5 里那个最值得修的 bug 恰好是**已有的 EE 检查写反了**
（`EYield => ctx.want_yield`），说明每轮对账不能只看新失败，
也要抽查「为什么这条正例一直红」。

## 12 项 EE（规范依据）

| # | EE | 规范 | 代表 test262 模板 |
| --- | --- | --- | --- |
| 1 | `#k` 引用必须在声明它的 class 私有环境内（词法继承到嵌套 class）；heritage 无私有环境 | 15.7 AllPrivateIdentifiersValid, 16.2.1.11, 20.2.1.1 | `invalid-names-*`、`grammar-private-environment-*`、`privatename-not-valid-eval-earlyerr-*`、`private-*-on-nested-class` |
| 2 | `delete this.#x` | 15.7 / 13.5.3 | `method-delete-covered-err-*` |
| 3 | `void yield` / `++yield`：YieldExpression 是 AssignmentExpression | 15.5 | `yield-as-identifier-reference*` |
| 4 | async arrow 里 `await` 作标识符（含转义 `\u0061wait`、嵌套参数默认值） | 15.8 | `await-as-binding-identifier*`、`await-as-param-nested-arrow-*` |
| 5 | async arrow 里 `super()` / `super.x` | 15.8 | `early-errors-arrow-body/formals-contains-super-*` |
| 6 | generator/async 形参默认值含 YieldExpression / AwaitExpression | 15.6 / 15.8 | `static-gen-method-param-dflt-yield.js` |
| 7 | `({}) = 1` 空 ObjectAssignmentPattern 无有效 AssignmentTargetType | 8.6.4 | `assignmenttargettype/direct-asyncarrowfunction-1.js` |
| 8 | `yield * x = 1`（无括号）vs `yield * (x = 1)`（合法） | 15.5 / 8.6.4 | `assignmenttargettype/direct-yieldexpression-1.js` |
| 9 | `new import('')` / `new import('').prop` | 13.3.10 | `nested-async-arrow-function-*-no-new-call-expression*` |
| 10 | `class extends async () => {} {}` | 15.7 ClassHeritage | `class-heritage-array-literal-async-arrow-heritage.js` |
| 11 | `yield 3 + yield 4`（`yield (yield 1)` 合法） | 15.5 | `yield-weak-binding.js`、`methods-gen-yield-weak-binding.js` |
| 12 | `for (yield * '' in {}; ; )` | 14.6.1 `Expression[~In]` | `star-in-iteration-stmt.js` |

每一项都先用 `node -e 'new Function(src)'` 对照 V8 的
SyntaxError / OK 再落地，避免把合法程序误判为 EE。

## 架构

- `src/core/spec_check.mbt`：
  - `spec_private_stack : Array[Array[String]]` —— 每个 `EClass`
    压入其 PrivateBoundIdentifiers，`spec_check_expr` wrapper 负责
    push/pop；ClassHeritage 单独用**空 frame** 检查（heritage 在
    私有环境外求值）；嵌套 class 引用外层私有名由「任意一层 frame
    含 k」满足。
  - `spec_assignment_pattern(EObject([])) => false`。
  - `SFor` 的 init 调用 `spec_check_for_init_ee`（拒 `in` / YieldExpression）。
- `src/core/spec_early.mbt`（新模块，集中 12 项 EE）：
  `spec_check_async_private_ee(e)` 由 `spec_check_expr` 对每个表达式
  调用；私有环境判定、`delete` 私有名、yield 作 Unary/算术操作数、
  async 箭头 await 子树（区分参数上下文与 body）、super 引用、
  `new import`、heritage 箭头、`EYieldStar` 括号边界的兜底。
  两个入口函数保持**包内私有**，公共 API 未扩大。
- `src/core/spec_method.mbt`：`spec_params_violation` 新增
  `spec_param_expr_has_forbidden_expr` —— body 里合法 ≠ 形参里合法。
- `src/core/parser.mbt`：`yield*` 加 `[no LineTerminator here]` 与
  `had_paren` 源码级 lookahead。全套件 54,276 个文件里无括号
  `yield * X =` 只出现 1 次（正是那条 negative 用例），零误伤。

## 验证

- `moon fmt/check/build` rc=0、0 warning；干净 `moon test`
  **2090/2090**（2048 + 17 R5 + 25 R5b）；六道门禁全绿，
  `conformance snapshot: 16 fields match on-disk assets OK`。
- `src/host/r5b_early_errors_wbtest.mbt` **25/25**，逐项锁住
  正例 / 负例边界（含动态 eval、嵌套 class、括号 yield*、
  空/非空解构、super property、for init）。
- **499 条固定 regression id：500/500 passed**（含 harness smoke），
  精确清零；**904 条 R5 转绿 id：905/905 passed**，零回退。
- 中间态迭代记录：首轮 EE 后 341/500 → 补私有环境后 472/500 →
  补参数/super 后 478/500 → 补 5 个语法 EE 后 496/500 →
  补 `new import('').prop` 后 500/500。其中一次私有名栈只查
  最内层 frame 曾误伤 29 条「嵌套 class 引用外层私有名」正例，
  改为词法继承后全部恢复。

## 遗留风险

- `temporalHelpers.js` 模板字符串造成的 `unterminated string literal`
  仍是 lexer 未覆盖点，影响约 1,500 条失败用例的观测分类；
  Temporal 全局未实现，修它不会转绿。
- `is_generator` 仍硬编码 `false`，async/generator 语法放行后
  大量用例到 runtime 断言失败（P-B 运行时协议债）。
- RegExp Unicode 属性表、module `_FIXTURE` goal、解构形参
  computed key 仍是开放语法缺口，见 `docs/ROADMAP-to-95.md`。
- 本轮不销账任何 ID、不标 DONE、不合 main。

## 追加：R5c 的三条括号/作用域精度修正

R5b CI（`48608952883`）证明 499 条 R5 regression 已清零、904 条转绿
全部保住，但相对 R4b 基线又冒出 **18 条 newly failed** —— 全是
`expected: OK` 的正例被 R5b 的三条 EE 误伤。原因是 AST 丢弃括号、
以及 `in` 的递归检查过宽：

| 误伤 | 正确语义（node 对照） | 精确修法 |
| --- | --- | --- |
| `result = {} = vals;`（10 条） | `{}` 作 ObjectAssignmentPattern 合法；`({}) = 1` 非法只差括号 | 恢复 `spec_assignment_pattern(EObject([])) = true`，改在 `spec_ee_arrow_empty_object_target` 只拒「箭头 ExpressionBody 直接是 `EAssign(EObject([]), _)`」 |
| `for (C = class { get ['x' in o]() {} }; ; )`（6 条） | computed key / 条件分支里的 `in` 合法 | `spec_ee_for_init_bad` 只拒 for init **顶层** `in`，或递归含 YieldExpression |
| `new (import(''))`（2 条） | 括号包裹合法（运行时 TypeError），无括号 `new import('')` 才 SyntaxError | 判定移入 `parse_new`，用 `new_callee_paren` 源码级 lookahead |

**教训（第七次）**：AST 丢弃括号后，凡是靠「括号有无」区分合法/非法的
规则，必须在 parser 层用源码级 lookahead 决定，不能放到静态语义层靠
AST 形状猜。三处修正后：干净 `moon test` 2091/2091、
18 条误伤 19/19 恢复、499 条 500/500、904 条 905/905。
