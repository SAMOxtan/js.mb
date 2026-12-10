# R2 复盘：FormalParameters 语法与 15.6/15.7 Early Error 全集

## 现象与"没改到根因"的确认

R1 只补了 `async` / `*` / `async *` 方法修饰符，CI run 48535324909
出现 **118 转绿 / 370 新失败 / 净 −252**。用户质疑"是不是没改到根因、
成绩这么差应该很容易改改就提高" —— 数据证明质疑成立：

| 证据 | 数值 |
| --- | --- |
| class 目录 `expected=OK` 失败 | 11,141 条 |
| 其中 parse 期 SyntaxError | **8,083 条（72.6%）** |
| 200 条分层探针的 parse 错误 | 142 条，其中 111 条为 `expected ')' but found TOK` |
| 典型报错 | `expected ')' but found '['` / `'{'` / `'...'` / `'x'` |

全部指向同一个缺口：**`parse_params` 只接受裸 BindingIdentifier，
不接受 Array/ObjectBindingPattern、默认值与 rest pattern**。
test262 的 `dflt-ary-ptrn-*` / `obj-ptrn-*` / `*-ptrn-elem-*` 模板
在 class/object 方法里成片生成，修一处语法就能放行几千条。

同时，370 条 regression 全部是 `negative: phase: parse` 用例：
R1 放宽修饰符后 parser 接受了它们，但 clause 15.6/15.7 的 Early Error
（UniqueFormalParameters、yield/await 保留字、strict+非简单形参、
constructor/prototype/private、super、escaped async）一个都没补，
于是 `$DONOTEVALUATE()` 在运行时抛出，观测从 `SyntaxError:parse`
变成 `Error:runtime`。

**两者是同一个根因家族**：`MethodDefinition : ClassElementName
( UniqueFormalParameters ) { FunctionBody }` 的 FormalParameters 既要有
BindingPattern 语法，也要有 BoundNames 与保留字的静态语义。R1 只改了
产生式左半边。

## 规范依据（tc39/ecma262 main 官方 spec.html 原文）

用户给的 `262.ecma-international.org` 与 `tc39.es` 在本环境被 403；
改用 GitHub raw `raw.githubusercontent.com/tc39/ecma262/main/spec.html`
（1.5 MB，main 快照）下载后逐条核对，不凭印象实现：

> UniqueFormalParameters : FormalParameters — *It is a Syntax Error if the
> BoundNames of |FormalParameters| contains any duplicate elements.*

> FormalParameters : FormalParameterList — *It is a Syntax Error if
> IsSimpleParameterList of |FormalParameterList| is false and the BoundNames
> of |FormalParameterList| contains any duplicate elements.*

> MethodDefinition — *It is a Syntax Error if FunctionBodyContainsUseStrict
> of |FunctionBody| is true and IsSimpleParameterList of
> |UniqueFormalParameters| is false.*

> GeneratorMethod — *It is a Syntax Error if |UniqueFormalParameters|
> Contains |YieldExpression| is true.*
> AsyncGeneratorMethod — 同上并加 |AwaitExpression|。

> ClassBody — duplicate `constructor` / duplicate PrivateBoundIdentifiers
> （允许一对同 static 性的 getter+setter）；`ClassElementName :
> PrivateIdentifier` 中 `#constructor` 是 Syntax Error；SpecialMethod
> 禁止 constructor 为 generator/async/accessor；static `prototype`；
> HasDirectSuper；`delete` 私有成员表达式。

> 12.2.6 PropertyDefinition : MethodDefinition — HasDirectSuper 为 true 是 EE。

> 5.1.5 Grammar Notation — terminal symbols "are to appear in a script
> exactly as written"，故 `\u0061sync` 不是 `async` 修饰终端符。

## 修法（高内聚：AST 一处扩展，语法/求值/静态语义各司其职）

- `ast.mbt`：`Param` 增 `PPattern(Pat)` / `PPatternDefault(Pat, Expr)` /
  `PRestPattern(Pat)`。复用已有 `Pat` 与 `parse_pattern` / `bind_pattern`，
  不新增第二套解构实现。
- `parser.mbt`：`parse_params(p, unique)` 遇到 `[` / `{` 调 `parse_pattern`；
  `seen` 收集全部 BoundNames，末尾按 `unique || p.strict || !simple`
  统一判重（修掉"即时判重漏掉 `function f([a],a){}`"）。
  object/class/accessor 传 `unique=true`，普通函数 `false`。
  另补：escaped async（`raw_has_no_escape` 改为扫全 raw，修掉跳过首字符
  反斜杠的 bug）、`[no LineTerminator here]`、方法前缀必须跟参数表、
  `#` 与私有名相邻性。
- `lexer.mbt`：`tokenize_with_raw` 增返回 token 起始偏移（第 4 元组字段），
  供相邻性判断；其余输出不变。
- `interp.mbt::bind_params`：三个新变体统一走 `bind_pattern`，
  迭代器/默认值/空洞/rest 语义与 `let/const` 完全一致。
- `spec_method.mbt`（新建，clause 8 唯一入口）：实现全集 ——
  yield/await 保留字（含 async generator 双禁）、params Contains
  Yield/Await/Super、strict+非简单形参、BoundNames vs
  LexicallyDeclaredNames、constructor/prototype/private、
  HasDirectSuper、object 私有名、`delete this.#x`、private get/set 配对例外。
  由 `spec_check_expr` 在 EObject / EClass 节点调用。
- `spec_check.mbt` / `spec_semantics.mbt` / `ch20_fundamental.mbt` /
  `builtins.mbt::param_length`：只补 match 分支与名称收集，不改无关语义。

## 验证

- `moon fmt` / `check` / `build` rc=0、0 warning；干净 `moon test`
  **1983/1983**；六道门禁全绿（`conformance.json core_public_symbols`
  40 → 41 已同步，仅为名称清单，不涉及行为兼容声明）。
- 新回归 `src/host/method_params_wbtest.mbt` 26 条全绿，逐条对应真实
  test262 模板（解构形参 7、UniqueFormalParameters 3、yield/await 3、
  strict/redecl 2、class grammar 6、escaped/no-LT/private adjacency 等 5）。
- **I-022 固定 370 条定向批 371/371 全绿**（修前 0/370）。
  用 `tools/t262/emit_ids.py` 固定 id 列表，避免分层抽样候选池变化
  污染前后对比（R1 曾因此误判 25/60 → 1/60）。
- class 200 条分层探针：parse 期错误 **142 → 74**，证明语法修复生效；
  其余 74 条为 private methods / `yield*` / ASI 等其它根因。

## 遗留风险

- parse 放行不等于语义通过：class 目录大量用例从 `SyntaxError:parse`
  前进到运行期后仍因迭代器协议、generator 状态机、私有字段语义失败。
  这些如实计 failed，按账本归 I-001 / I-019，不从分母剔除。
- `spec_method.mbt` 的 private get/set 配对例外按规范实现，但
  nested class / 字段初始化器边界未逐条抽样；CI 全量差集是最终判据。
- 57,749 条失败里最大的仍是 Temporal（9,252，全新内建）、
  TypedArray 共享 buffer（4,936）、RegExp Unicode 属性转义（1,278）等，
  不属于"改改就提高"的范畴；本轮只解决 parser / clause 8 这一层。
- CI run 结论、逐条差集与销账在本轮 push 产出后回填 `STATE.md`
  与 `ISSUES.md`。
