# I-019 剩余 3,754 条红：整层杠杆、Goal 诊断通道与能力边界

## 执行摘要

以正式 CI `50040067901`（sha `e6c3a0141f64e746b0df54f69dba7cd17791337f`，74,273/89,403 = 83.08%，失败 15,130）为唯一基线，调用仓库 `tools/t262/issue_map.py::classify(path, actual)` 精确复现 I-019 = **3,754** 条；分母保持 89,403，未修改测试、harness、negative frontmatter 或仓库代码。本次对 **174 条**代表用例逐条读取路径、模式、frontmatter、features、expected/actual 与源码正文，并以全量确定性规则复算。结论不是“3754 条同属早错”：async generator / `yield*` 委派相关 **850** 条是最大的单一语义族；eval/源码 Goal 与 class 字段/super/eval 环境共 **786** 条；import/defer/模块 Goal **222** 条；仍有 **1,271** 条是表达式求值、内置子类、资源释放、模板与转换等异质运行时失败，不能包装成同根因。下一轮三个杠杆依次为：L1「parser 携带 Goal/行终止符 + 统一 EarlyError/Completion 报告」预测 850–1,250 条；L2「async generator 委派状态机单一出口」预测 700–900 条；L3「class/eval 源码环境与字段初始化通道」预测 220–380 条。三者存在串行暴露关系，区间**不可相加**；任何“预计转绿”都不是承诺。必须留红的硬边界包括真实模块解析/宿主能力、负例的 phase/type 严格匹配、语法扩展不能靠放宽 parser、以及 parser 尚不能安全推导的 AST 行终止符信息。

## 一、口径、复现方法与分类边界

**3,754 是 CI 模式展开后的条数，不是唯一源文件数。** CI JSON 的 `failed_cases` 共 15,130 条；以 `(path, actual)` 调用既有分类器后得到 I-019 3,754 条。同一源文件通常按 default/strict/async 等模式展开，本报告沿用 CI 的“条”口径。全量套件索引与源码均来自同一 sha `e6c3a0141f64e746b0df54f69dba7cd17791337f`；没有运行修改型实验，也没有把任何本地结果伪装成新 CI。

**“精读 174 条”有明确含义。** 从 I-019 全集中按“每个候选族先取 10 条，再按固定间隔补足到 170 条”的方式抽出 174 条，逐条读取 Test262 frontmatter、features、expected/actual 与源码正文；其中 14 条是 `negative: phase: parse`，用于核对错误阶段，而不是只按目录投票。样本覆盖 async generator、generator、模块/import、eval、私有名、class fields、正则 u/v、解构、参数与语句早错以及异质运行时族。全量 3,754 条随后用固定规则互斥归属，避免用 174 条样本外推。

**分类采用两个层次，防止“路径相关”冒充“同根因”。** 第一层是修复通道：解析器/诊断、异步控制、模块链接、源码求值、运行时语义。第二层才是同根因族。报告中的精确条数是互斥归属：一条用例只进入排序规则命中的第一族。另有 **1,271** 条归入 `R99_other_runtime`，这不是一个可整层修复的族，而是明确承认尚需按断言与实现路径二次拆分。把它记作一个“1,271 条杠杆”会违反同根因要求。

| 互斥族 | 精确条数 | 主要期望 | 当前失败特征 | 可整层修复判断 |
|---|---:|---|---|---|
| R1 async generator / `yield*` 委派 | 850 | OK | Test262Error、Promise/时序、完成记录 | 是，最大单族 |
| R2 generator `yield` 控制与文法 | 210 | OK / parse | 换行、spread、参数与 yield 上下文 | 部分可与 R1 共用上下文 |
| R3 import/defer/模块 Goal 与链接 | 222 | OK | resolution/runtime， deferred export | 是，但含真实 host 边界 |
| R4 eval/源码 Goal 与字段/super 环境 | 384 | OK / parse | eval 中 super、字段初始化、直接/间接 eval | 是，需与 class 环境联动 |
| R5 私有名作用域与 `#x in obj` | 121 | OK / parse | 未声明误拒、静态/实例环境混淆 | 是，私有名环境表 |
| R6 class fields、super、computed name | 402 | OK / parse | 求值顺序、字段名、static block | 部分可整层，部分属运行时 |
| R7 正则 u/v 文法残余 | 14 | OK / parse | 转义、Unicode 语法误拒 | 是，但规模小 |
| R8 解构早错与模式覆盖 | 4 | OK / parse | cover pattern、资源声明模式 | 是，规模不足以成为主杠杆 |
| R9 其余负例早错 | 185 | parse SyntaxError | 参数、标签、let/const、flow | 是，纳入 L1 |
| R10 内置子类/new.target 构造协议 | 91 | OK | subclass built-in、super 返回对象 | 否，应归 MOP/构造层 |
| R99 异质运行时失败 | 1,271 | 多数 OK | 表达式顺序、内置子类、模板、转换等 | 否，不得包装为同根族 |

![I-019 根因族分布](/data/workspace/dr:i019/fig_i019_families.png)
*图 1：I-019 按函数级修复边界互斥归属；R99 明确表示异质剩余集，不是一个修复族。数据来源：CI `50040067901` 与 174 条源码精读。*

可下载逐条归属：[I-019 最终互斥分层 CSV](/data/workspace/dr:i019/data_final_families.csv)；[分层汇总 JSON](/data/workspace/dr:i019/data_final_summary.json)；[174 条精读样本](/data/workspace/dr:i019/read170.json)。

**当前账本与历史契约的关系必须校准。** R63 基于旧 CI `50035757499` 给出早错/negative 通道 1,636 条；R64 轴契约又说明新 CI 当时不可得。本轮新 CI 中，所有负例仅 395 条（parse 386、runtime 6、resolution 3），所以不能把旧 1,636 条原样搬到 I-019。新口径下，`parse-negative + eval Goal + module Goal + 行终止符/文法残余` 的可审计核心约 850–1,250 条预测面，而 3,754 条的主体还包括异步控制与异质运行时失败。

## 二、可直接整层修复的同根因族

**async generator / `yield*` 委派是唯一规模达到数百条且具备单一抽象操作的语义族。** 精确互斥归属为 **850** 条，代表用例包括 `test/language/statements/class/async-gen-method/yield-star-getiter-async-not-callable-symbol-throw.js`、`yield-star-getiter-async-null-sync-get-abrupt.js`、`yield-star-getiter-async-returns-abrupt.js`、`test/language/statements/class/elements/async-gen-private-method/yield-promise-reject-next-yield-star-async-iterator.js`。当前实现分散在 `src/core/async_gen.mbt`（`call_async_generator`、`agen_enqueue`、`agen_run_job`）、`src/core/gen_machine.mbt`（`KYieldStarOperand`、`KYieldStar`、`CYieldStar`、`gen_yield_star_next`）与 `src/core/iterator.mbt`（`iter_get_async`）。失败并非单纯“异步没实现”：`async_gen.mbt` 已有 Promise capability 与 microtask job；问题在于同步/异步 iterator 的取得、每次 `next` 的 Promise 解析、return/throw 完成传播、闭合 iterator、以及委派值透传没有收敛到规范规定的一条 `Yield*` 完成通道。期望条款为 ECMA-262 §27.6（AsyncGenerator）、§27.4（Generator）、§15.5（YieldExpression）以及 §27.1/§27.2 的 Promise 与 job 语义。

**普通 generator 的 `yield` 控制与 async 委派共享上下文，但不能用一个布尔值混成同一状态机。** 精确 **210** 条，代表 `test/language/expressions/generators/yield-newline.js`、`yield-identifier-spread-non-strict.js`、`test/language/expressions/class/elements/gen-private-method/yield-spread-obj.js`。当前入口仍是 `gen_machine.mbt` 的 `gen_expr_has_yield`、`gen_stmt_has_yield` 与 CEK continuation，解析器则在 `parser.mbt` 中以 `yield_param`、`await_param` 维护文法参数。规范期望 §12.10 的 `[no LineTerminator here]`、§15.5 的 `[Yield]` 文法参数与 YieldExpression 早错。可共享的是“上下文快照/恢复”，不可共享的是 async 的 Promise 解析队列；若把二者压成一套 resume 逻辑，最容易产生同步 yield 提前 promise 化的回归。

**模块族的核心不是动态 `import()` 语法，而是 Module Goal、deferred export 触发与链接阶段。** 精确 **222** 条，其中 212 条路径落在 `test/language/import/import-defer` 或动态 import。代表 `test/language/import/import-defer/evaluation-top-level-await/flattening-order/dep-2.2-tla_FIXTURE.js`、`errors/get-other-while-dep-evaluating-async.js`、`deferred-namespace-object/dep-defer-ns_FIXTURE.js`。当前实现位于 `parser.mbt::parse_module`、`module_syntax.mbt::module_early_check`、`engine.mbt::parse_goal_report/evaluate_module_graph`、`module_record.mbt`。实际错误横跨 parse、resolution、runtime，说明仅给 parser 传 `Goal::Module` 不够；还需要模块记录携带 `[[Deferred]]`、export inspection 触发求值、以及链接错误在进入求值前报告。期望条款为 §16.2（Modules）、§16.2.1.6（ParseModule）、import-defer 的 deferred evaluation 语义与 §16.2.1.6 Link/InitializeEnvironment 分阶段规则。

**eval 与 class 字段/super 构成“源码身份 + 环境上下文”族，而不是普通早错。** 互斥统计中 R4 为 **384** 条，R6 为 **402** 条。代表：`arrow-body-derived-cls-direct-eval-err-contains-supercall.js`、`indirect-eval-contains-superproperty-1.js`、`computed-name-toprimitive-returns-nonobject.js`、`nested-arrow-fnc-init-err-contains-super.js`。当前 `parser.mbt` 已有 `goal` 与 `allow_new_target`，注释也承认 direct eval 要继承 caller 的 `[[NewTarget]]`；但执行入口没有把 direct/indirect eval、class field initializer、arrow、super 指向、strict 继承与源码 Goal 组成不可变的 `SourceContext`。因此同一段文本在不同调用形态下会错误接受/拒绝，或把 parse 期错误延后为运行期错误。期望条款包括 §13.3.7/§13.3.8（super 与 new.target 静态限制）、§15.7（ClassBody/FieldDefinition）、§20.2.1.1（AllPrivateIdentifiersValid）、§19.2.1（eval）与 §11.1.6（ParseText）。

**私有名的真正同根集是“环境栈”，不是 `#` 字符识别。** 精确狭义 R5 **121** 条；若把 class elements 中的私有方法运行时也放宽合并可到约 250 条，但那会把 brand check、私有字段 presence 与 async generator 样本混入，故本表不这样做。代表 `test/language/expressions/in/private-field-presence-field.js`、`private-method-brand-check-super-class.js`、`syntax/early-errors/grammar-static-privatename-constructor.js`。当前实现位于 `spec_early.mbt::spec_ee_private_out_of_scope/private_in_environment`、`spec_check.mbt::spec_class_private_names`、`parser.mbt` 私有名帧。期望 §15.7 的 PrivateBoundNames/AllPrivateIdentifiersValid、静态与实例私有环境分离、`#x in obj` 的合法 presence 语义。这里最大的风险是：为让负例转绿而扩大拒绝范围，会把合法的 `#x in obj` 或派生类 brand check误杀。

**正则 u/v 与解构早错是真实但不足以成为下一轮主杠杆。** 正则 u/v 精确 **14** 条，代表 `escaped-get-e.js`、`escaped-static.js`；当前 `parser.mbt` 已有 `regex_u_pattern_error`、`regex_v_punct_class_error`、`regex_static_error`，但残余仍是文法位置与转义分类，不应把“补几个字符”宣传为 u/v 完整实现。期望 §22.2.1、§22.2.1.1 与 Unicode property/class set 文法。解构早错仅 **4** 条，代表 `object/fn-name-cover.js`、`destructuring/binding/typedarray-backed-by-resizable-buffer.js`；当前实现是 `parser.mbt::parse_pattern` 与 `destructure.mbt::assign_pattern`。期望 §13.3.3、§13.15、§14.3 的 BindingPattern/AssignmentPattern cover grammar。题设怀疑“数组/对象解构早错是最大杠杆”在本 CI 上**不成立**。

**其余 185 条 parse negative 应按规范构造而非按错误消息聚类。** 细分：参数/默认/重复相关 81、yield/await/async 71、标签与 break/continue/return 64、let/const/for 44、class fields 38、私有名 37、正则/Unicode 25、其他 26；因规则互斥优先级，数字对应最终归属中的 R9=185。它们应汇入统一 EarlyError 报表，但共同修复面是“报告通道”，不是一个语法补丁。代表 `object/getter-param-dflt.js`、`const-declaring-let-split-across-two-lines.js`、`fields-asi-3.js`、`optional-chaining/early-errors-tail-position-op-template-string-esi.js`。

## 三、L1：parser 携带 Goal/行终止符，统一 EarlyError/Completion 报告

**这是收益最高但也最危险的杠杆，正确目标不是“让 parser 更宽”，而是让每次解析都有不可变源码身份、Goal、文法参数与诊断阶段。** 当前 `Parser` 已经有 `goal: String`、`strict`、Await/Yield/In 等文法参数，token stream 也保存 `nls[]`；缺口是 AST 不保存行终止符边界，执行入口还以 `Result[_, String]` 传递错误，导致 phase、error constructor、源码 Goal 与 direct eval 上下文在途中丢失。`spec_statement_body_decl_ok` 中甚至明确写着：因 AST 无法区分合法 `let\n{}` 与声明，检查被禁用，需等“parser carries line-terminator info into AST”。这证明 Goal/行终止符通道不是猜测，而是现有代码已识别的结构性缺口。

**建议把诊断做成显式记录，而不是继续用字符串匹配。** 新增 `src/core/diagnostic.mbt`，定义 `ParseGoal::Script|Module|Eval|FunctionBody|Pattern|Regex`、`SourceContext`、`EarlyError`、`CompletionPhase`；parser 返回 `ParseReport{ast, diagnostics, context}`。模块链接、解析与运行期完成都转成同一 `Diagnostic`，但 phase 永不混淆。Test262 runner 只在负例的 `negative.phase/type` 与诊断完全一致时判绿。

```text
enum Goal { Script; Module; DirectEval; IndirectEval; FunctionBody; FormalParams; Pattern; Regex }
enum Phase { Parse; Resolution; Runtime }
record SourceContext {
  goal: Goal
  strict: Bool
  directEval: Bool
  newTargetAllowed: Bool
  await: GrammarParam
  yield: GrammarParam
  privateFrames: Stack[Set[String]]
  tokenStarts: Array[Int32]
  lineBefore: Array[Bool]        # 从 lexer nls[] 迁入 AST span/flags，不重词法化
}
record Diagnostic { phase: Phase; error: ErrorKind; span: Span; message: String }

parse_with_context(source, ctx):
  tokens = lex_once(source)      # nls/starts/raw 保留
  ast, grammar_diags = descend(tokens, ctx)
  static_diags = run_early_error_pass(ast, ctx)
  return ParseReport(ast, merge_sorted(grammar_diags, static_diags), ctx)

report_completion(diag):
  if diag.phase == Parse: throw SyntaxError/diag.message
  if diag.phase == Resolution: return LinkError(diag)
  return runtime_completion(diag)

eval_source(text, callerCtx):
  ctx = if directEval then inherit_caller(callerCtx, goal=DirectEval)
        else public_context(goal=IndirectEval, strict=false)
  report = parse_with_context(text, ctx)
  if report.hasEarlyError: return report.firstDiagnostic  # 在 eval 执行体前
  return evaluate(report.ast, ctx)
```

**改动文件应围绕入口收口，而不是在每条语法分支复制检查。** 首选：`src/core/parser.mbt`（Goal/文法参数/AST span）、新增 `src/core/diagnostic.mbt`、`src/core/engine.mbt::parse_goal_report`、`src/core/spec_early.mbt`、`src/core/spec_check.mbt`、`src/core/module_syntax.mbt::module_early_check`、`src/core/ch19_global.mbt` 的 eval 入口、`src/host/host.mbt` 的 Test262 phase/type 判定。次要影响：`module_record.mbt`、`interp.mbt`、`reference.mbt`。不得修改 `tools/t262` 测试映射、frontmatter 或 runner 判定表来迎合实现。

**验收用例前缀应同时覆盖正例与负例。** 正向：`test/language/expressions/class/elements/arrow-body-derived-cls-*`、`nested-private-arrow-fnc-init-*`、`test/language/expressions/in/private-field-presence-*`、`test/language/import/import-defer/deferred-namespace-object/`。负向：`test/language/statements/const/syntax/`、`test/language/expressions/object/getter-param-dflt.js`、`class/elements/syntax/early-errors/`、`fields-asi-*`、`optional-chaining/early-errors-*`、`escaped-as-import-specifier.js`。必须证明“同一 parser 缺陷恰好产生 SyntaxError”的历史假绿没有反向回归。

**预计转绿 850–1,250 条，是预测不是承诺。** 下限接近 R4+R9+R7+R8 的核心 587 条，再加部分 R3/R5/R6 中因阶段或 Goal 错配的用例；上限假设直接或间接 eval、模块负例、class/eval 环境的大部分二级错误在第一通道消除。185 条纯负例、384 条 eval、222 条模块并不会全部由 parser 修复：其中真实链接、模块求值触发和运行时环境仍需后续工作。风险为高：AST 体积、每次解析分配、错误顺序可观察、Phase 混淆与过度拒绝都可能制造新红。

**可行性结论是“可做，但必须分三批”。** 批 1 只把现有 `String` 错误提升为 `Diagnostic{phase,type,span}`，不改变接受语言；批 2 把 `goal` 从 parser 局部字段提升为 `SourceContext`，接 eval/module/function body；批 3 才把 `nls[]` 以 span flag 或 token relation 带入 AST，恢复 `let\n[`、字段 ASI、`yield\n*` 等检查。禁止一次重写 lexer/parser；禁止“错误信息相同即同阶段”；禁止为负例放宽合法新语法。

## 四、L2：async generator `yield*` 委派状态机单一出口

**这条杠杆的风险低于 L1，且是当前最大的单族收益。** 精确 R1 为 850 条，代表前缀包括 `test/language/statements/class/async-gen-method/yield-star-*`、`test/language/statements/class/elements/async-gen-private-method/yield-*`、`test/language/expressions/async-generator/`。当前 `agen_run_job` 每次只调用一次 `gen_next`，而 `gen_machine.mbt` 的 `KYieldStar` 仍以同步 iterator 的 `done/value` 快路径为中心；委派中 `GetMethod(iterator, next)`、每次 `next()` 结果 Promise、内部 `Await`、`return(value)` 的传播、`throw(error)` 与外层 generator 队列之间缺少统一完成协议。

**正确模型应把“取得迭代器”“每次拉取”“完成/异常关闭”拆成可恢复状态。** 不建议继续在 `KYieldStar` 里同步递归，也不建议把 `async_gen.mbt` 变成第二个完整状态机。应在 CEK 中增加委派状态，复用现有 job queue 与 Promise capability。

```text
enum DelegateState { Start; Next; AwaitResult; Return; Throw; Done }

record YieldStarFrame {
  iterator: Value
  state: DelegateState
  awaiting: Bool
  closing: Bool
}

async_yield_star_enter(operand):
  iter = GetIterator(operand, asyncHint)          # async iterator 优先，同步则包装
  push(KYieldStarDelegate(iter, Start))
  return async_pull(iter, "next", undefined)

async_pull(iter, method, arg):
  result = Call(GetMethod(iter, method), iter, [arg])
  promise = ResolvePromise(result)
  return Await(promise)                            # 每次 next 都经 Await

on_delegate_result(record):
  if record is abrupt:
     if completion == Return: return close_then_return(iter, value)
     if completion == Throw:  return close_then_throw(iter, error)
  done = ToBoolean(Get(record,"done"))
  if done: return CValue(Get(record,"value"))
  CYield(Get(record,"value"))

close_iterator(iter, mode):
  method = GetMethod(iter, "return")
  if method undefined: return mode
  inner = Call(method, iter, [])
  Await(ResolvePromise(inner))                     # return/throw 也必须消费 Promise
```

改动文件以 `src/core/gen_machine.mbt`、`src/core/async_gen.mbt`、`src/core/iterator.mbt` 为核心；`src/core/stmt_comp.mbt`、`interp.mbt` 只负责进入/退出委派，不得复制状态逻辑。验收前缀：`async-gen-method/yield-star-getiter-async-*`、`async-gen-private-method/yield-*`、`for-await-of/*`、`AsyncFromSyncIterator/*`，并回归普通 `generators/yield-star-*` 与 `test/built-ins/AsyncGeneratorPrototype/*`。禁改点：不得同步递归排空 microtask；不得把 sync iterator 包装成普通数组；不得吞掉 `return`/`throw` 完成；不得在 `done` 后继续调用 `next`；不得为某个 class-private 样本另开一条状态机。

**预计转绿 700–900 条。** 850 是互斥归属，部分用例还依赖 Promise 时序、iterator close 或私有方法 brand，因此首次修复可能只改变错误类型。风险中高，因为改动触及所有 generator；但可通过保留同步 `KYieldStar` 快路径、仅对 async generator 打开新状态来降低影响。验收必须看操作序列，不只看最终值。

## 五、L3：class/eval 源码环境与字段初始化单一通道

**本杠杆解决的是“同一源码在不同环境里应看到什么”，不是重写 class parser。** R4 384 条与 R6 402 条高度交叠，互斥后合计 786 条。三条主要错误链是：direct eval 未完整继承 caller 的 strict/new-target/super 可用性；field initializer、computed key、static block 的上下文标志在解析与执行间漂移；私有名环境在派生类、静态侧和 `#x in` 中误用。代表前缀：`class/elements/arrow-body-derived-cls-*`、`nested-*init-err-contains-super*`、`computed-name-*`、`private-method-brand-check-*`。

```text
record ClassContext {
  privateInstance: Environment
  privateStatic: Environment
  superClass: Value?
  derived: Bool
  fieldPhase: Key | Initializer | StaticBlock | Method
}

record EvalContext {
  direct: Bool
  callerRealm: Realm
  strict: Bool
  newTargetAllowed: Bool
  functionEnv: Environment?      # super/new.target 继承所需
}

eval_call(text, direct, caller):
  ctx = direct ? inherit(caller) : public_eval_context()
  report = parse_with_context(text, ctx.withGoal(DirectEval))
  if report.earlyError: throw report.error      # eval 执行体之前
  return evaluate(report.ast, ctx)

class_element_key(element, ctx):
  old = enter_phase(Key, ctx)
  value = evaluate_key_expression(element)
  exit(old)
  return value

class_field_initializer(element, instance, ctx):
  old = enter_phase(Initializer, ctx)
  # 实例字段体不能用未初始化的 class binding；super/new.target 按方法环境解析
  result = evaluate_with_context(element.init, ctx)
  exit(old)
  return result
```

改动文件：`src/core/ch19_global.mbt`（direct/indirect eval）、`src/core/parser.mbt`（`allow_new_target`、private frames、field phase）、`src/core/spec_check.mbt`、`src/core/spec_early.mbt`、`src/core/interp.mbt`（class element 求值顺序）。规范条款：§19.2.1 eval、§15.7 class、§13.3.7 super、§13.3.8 new.target、§20.2.1.1 AllPrivateIdentifiersValid。验收前缀：`class/elements/evaluation-error/`、`arrow-body-derived-cls-*-eval*`、`nested-private-arrow-fnc-init-*`、`computed-property-names/class/`、`expressions/in/private-field-presence-*`。禁改点：不得把 direct eval 当 indirect；不得把 super 静态文本扫描扩展到嵌套函数；不得改变 computed key/field initializer 的可观察求值顺序；不得让 `#x in obj` 因未声明而假绿。

**预计转绿 220–380 条，风险中。** 这项收益与 L1 重叠：若 L1 已完成 SourceContext，L3 主要是把 class/eval 环境接到该上下文；若跳过 L1 单独做，容易再次产生字符串错误与 phase 分叉。内置子类/new.target 的 91 条不纳入本杠杆，它们更接近构造/MOP 通道。

## 六、分层中的反向证据与不可杠杆区域

**“class fields 与私有名早错”没有题设预期那么大。** 若按路径宽松合并，private 相关会超过 1,000 条，但精读显示其中大量文件是 `async-gen-private-method/yield-*`，真正失败的是 async generator 行为；另一些 `private-field-presence-*` 是被 parser 误拒的正例。狭义私有名环境族为 121 条，class 字段/super/eval 为 402 条。把 async generator 样本借给“私有名早错”会人为制造一个不存在的千条杠杆。

**正则 u/v 文法残余只有 14 条，且“v 模式集合代数已落地”不能外推为 parser 完全收敛。** 当前 parser 对 u/v 采用局部字符白名单与错误函数；代表样本主要是转义关键字、方法名和 Unicode 文法位置。完整 v-mode class set 语义若仍有问题，应落在正则编译/匹配族，不应归入 I-019 的 parser 负例。解构只有 4 条，说明历史 parser 修复已显著消化该族；剩余主要是 cover grammar 或运行时资源模式，不是数百条早错。

**1,271 条 R99 必须诚实留作后续分散归属。** 它们包括复合赋值中 `ToPropertyKey` 只调用一次的断言、模板 TV/转义、BigInt 与转换、内置子类构造、函数 name、using/await using、表达式求值顺序等。共同点仅是“当前红”，没有一条函数级改动能同时修复。任何把它们计入 L1–L3 收益的做法都会把预测变成虚报。

**动态 import 与 import defer 的 222 条也不能全部由 Goal 参数解决。** Goal 能让 parser 正确接受/拒绝源码，但 deferred namespace 的 export 读取触发、TopLevelAwait 扁平化、循环依赖和 resolution error 属于模块记录/链接状态机。parser 改动只覆盖其中语法与 Goal 错配子集；其余应单列模块 MOP/TLA 杠杆。

## 七、必须留红的能力边界与禁止事项

**负数例必须按预期 phase/type 失败，不能捕获任意异常判绿。** 386 条 `negative: phase: parse` 中，只有 parser/early-error 在求值前抛出对应 `SyntaxError` 才算修复。6 条 runtime negative 与 3 条 resolution negative 不得被 L1 顺手改成 parse 错误。negative frontmatter、测试文本、harness 均不得修改。

**不得通过放宽 parser 换取正例，或通过扩大拒绝换取负例。** 禁止删除 `$DONOTEVALUATE()` 相关保护；禁止把合法 `#x in obj`、派生类私有 brand、direct eval 的 super/new.target、模块顶层的 await 一并拒绝；禁止把未知正则表达式扩展视为合法；禁止把 cover grammar 的合法对象模式误判为早错。

**真实 host/模块能力缺口必须继续红。** 没有真实模块解析能力、文件系统/网络、独立 realm、真实 source phase import、JSON/Text module、import attributes 宿主行为时，不得用内置假模块、固定 fixture 或同 realm eval 伪装。动态 `import()` 的语法转绿不等于模块加载能力完成。

**parser 可携带信息不等于可以猜语义。** 行终止符必须从 lexer 已有 `nls[]/starts[]` 进入 AST span，不得重新按源码换行猜测，不得把注释或字符串中的换行算入。Goal 必须从调用入口显式传入，不能根据 `import`/`export` 关键字启发式推断。Completion phase 必须记录规范阶段，不能从错误消息文本倒推。

**零依赖和分母约束是硬边界。** 不引入第三方 parser、正则库、Unicode 属性表或测试框架；不 skip/xfail/缩集；不把 R99 或真实能力缺口移出 89,403。预计转绿区间不得相加，也不得从分母中扣除。任何新 CI 必须以同口径 89,403 对账，并报告 green/new/still。

## 八、下一轮执行顺序与验收门禁

**唯一合理顺序是 L1 的诊断骨架 → L2 的 async 委派 → L1 的 Goal/行终止符深批 → L3 环境接线。** 若先大规模 parser 改写，async 与 class 的现有假绿会放大回归；若先做 L3 而没有 Diagnostic，eval 早错仍会以字符串穿越各层。建议每批只打开一个接收语言变化的开关：第一批错误表示不改变接受语言；第二批仅 async generator 委派；第三批才恢复 `let`、字段 ASI、`yield` 换行等 AST 行终止符检查。

| 批次 | 首要交付 | 硬验收 | 预计转绿（非承诺） | 风险 |
|---|---|---|---:|---|
| R64-A | Diagnostic phase/type/span 单一出口 | 386 条 parse negative 的 phase/type 全量对账；无正例新红 | 250–450 | 高 |
| R64-B | async `yield*` 委派帧 | 代表前缀转绿；同步 generator 全回归 | 700–900 | 中高 |
| R64-C | SourceContext + Goal + AST newline flags | `let\n[`、fields ASI、yield newline、eval Goal | 600–800 增量 | 高 |
| R64-D | class/eval 私有名与字段环境 | private presence、super/new.target、computed key | 220–380 | 中 |

“预计转绿”不是四批相加。R64-A 与 R64-C 同属 L1，R64-D 与 L1 大量重叠；最终应以新一轮 CI 差集为准。每批验收至少包含：目标族、全部 395 条 negative、12,000 条相邻正例冻结集、完整 89,403 同口径 CI。若出现新红，先检查诊断阶段、Goal 继承与文法参数，不以测试白名单掩盖。

![三个整层杠杆收益与风险](/data/workspace/dr:i019/fig_leverage.png)
*图 2：预测区间按函数级影响面估算，不可相加；L1 高风险来自解析接受面与 phase 可观察性，L2 中高来自所有 generator 共用状态机。数据来源：CI `50040067901`、174 条精读与源码影响面。*

**最终判断。** I-019 的当前最大矛盾不是“parser 缺少 Goal”：parser 已有 Goal，真正缺的是 Goal、文法参数、行终止符和源码身份贯穿 AST/执行入口，并以 phase/type 明确的 Diagnostic 统一报告。该杠杆能触及数百到上千条，但必须把模块链接、真实 host 与运行时环境分开。最稳妥的高收益顺序是先做不改变接受语言的诊断重构，再修 async generator 委派这个最大单族，最后恢复对行终止符敏感的检查与 class/eval 环境。R99 的 1,271 条必须继续按异质运行时问题拆分，不得借“早错通道”邀功。

## 引用来源

[1] /data/workspace/js.mb/tools/t262/ci_failures_50040067901.json.gz
> {"total_cases":89403,"passed":74273,"failures":15130,"pass_rate":83.08,"sha":"e6c3a0141f64e746b0df54f69dba7cd17791337f"}

[2] /data/workspace/js.mb/tools/t262/issue_map.py
> def classify(path, actual): for iid, pred, actuals in RULES: if pred(path) and (actuals is None or actual in actuals): return iid

[3] /data/workspace/js.mb/src/core/parser.mbt
> goal: "script", fn_depth: 0, await_param: false, yield_param: false, forbid_await_name: false, in_async_context: false

[4] /data/workspace/js.mb/src/core/parser.mbt
> pub fn parse_module(src : String) -> Result[ModuleSyntax, String]

[5] /data/workspace/js.mb/src/core/spec_early.mbt
> One entry point (`spec_check_async_private_ee`) is called from `spec_check_expr` for every expression, so parser lookahead stays clean.

[6] /data/workspace/js.mb/src/core/spec_early.mbt
> Disabled until the parser carries line-terminator info into the AST; the G12 negative family stays red.

[7] /data/workspace/js.mb/src/core/async_gen.mbt
> The body itself is still suspended by the same CEK machine used for synchronous generators (gen_machine.mbt)

[8] /data/workspace/js.mb/src/core/gen_machine.mbt
> KYieldStarOperand(Int32, Value) KYieldStar(Value, Value)

[9] /data/workspace/js.mb/src/core/module_syntax.mbt
> fn module_early_check(syn : ModuleSyntax) -> Result[Unit, String]

[10] /data/workspace/js.mb/src/core/engine.mbt
> pub fn parse_goal_report(src : String, goal : String) -> GoalReport

[11] /data/workspace/r15_ids/r44/R63_cross_id_levers.md
> 解析期早错与否定例完成通道按互斥去重覆盖 1,636 条、跨 12 个 ID

[12] /data/workspace/r15_ids/r44/R64_axis_contract.md
> 本轮以正式 CI `50035757499`…失败 15,254 条

[13] /data/workspace/r15_ids/r44/R61_next_contracts.md
> 剩余 I-002 红的主矛盾是：中间量已经十进制化，但计算轴仍混合

[14] https://tc39.es/ecma262/pr/3759/multipage/ecmascript-language-source-code.html
> Attempt to parse sourceText using goalSymbol as the goal symbol, and analyse the parse result for any early error conditions.

[15] https://www.ecma-international.org/wp-content/uploads/ECMA-262.pdf
> This grammar has ECMAScript tokens defined by the lexical grammar as its terminal symbols. It defines productions, starting from two alternative goal symbols Script and Module.

[16] /data/workspace/dr:i019/data_final_families.csv
> id,path,mode,actual,expected,neg_phase,neg_type,family

[17] /data/workspace/dr:i019/read170.json
> 174 条精读样本，包含负例 parse/runtime/resolution 与全部重点语义族

[18] /data/workspace/dr:i019/fig_i019_families.png
> I-019 按函数级修复边界互斥归属；R99 明确表示异质剩余集

[19] /data/workspace/dr:i019/fig_leverage.png
> 三个整层杠杆收益与风险；预测区间不可相加
