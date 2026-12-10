# R3 复盘：ArrowParameters 必须覆盖 ArrowFormalParameters

## 现象

R2c 收尾时 CI run `48551024217` 为 33,753 / 89,403 = 37.75%，
55,650 条失败里 **15,043 条仍是 parse 期 SyntaxError**：
language/statements 4,792、language/expressions 4,158、
built-ins/Temporal 3,256、RegExp 1,538。

240 条分层探针的 parse 错误消息里，最大公约数是
`expected ')' but found ...` / `expected ':' but found '('` /
`unexpected token '=>'`。最小复现：

```js
var f = ([a, b]) => a + b;      // Uncaught SyntaxError: unexpected token '=>'
var f = ({a, b}) => a + b;      // 同上
var f = ([a] = [7]) => a;       // 同上
var f = (...[a, b]) => a + b;   // unexpected token '...'
var f = ([[a], {b}]) => a + b;  // 同上
var f = (a, a) => a;            // 反而被错误地接受
```

## 根因

R2 重写了 `parse_params(p, unique)`，让方法、访问器、普通函数的
FormalParameters 支持 Array/ObjectBindingPattern、默认值与 rest，
并补齐 15.6/15.7 Early Error 全集。但**箭头函数头是另一段独立的
手写参数循环**（`src/core/parser.mbt::parse_paren`）：只认
`kind == "ident" || "keyword"`，遇到 `[` / `{` 就 `ok = false`
回退到普通括号表达式，于是 `=>` 变成 `unexpected token '=>'`。

换句话说，同一条 `FormalParameters` 产生式家族有三个解析器：
① 方法 / 访问器 / 普通函数（R2 修好）、② 箭头函数头（本轮修）、
③ async arrow 头（尚未实现，属独立根因）。R2 只修了 ①；
R2b 补了 ① 的普通函数变体；R2c 补了 SuperProperty 边界。
漏掉 ② 的直接后果就是 2,239 条 parse 期失败。

规范（`tc39/ecma262 main` 官方 `spec.html`，本轮重新下载逐条核对）：

> **Supplemental Syntax**: "When processing an instance of the production
> `ArrowParameters : CoverParenthesizedExpressionAndArrowParameterList`
> the interpretation ... is refined using the following grammar:
> `ArrowFormalParameters : ( UniqueFormalParameters )`."

> `ArrowParameters : CoverParenthesizedExpressionAndArrowParameterList` —
> "|CoverParenthesizedExpressionAndArrowParameterList| **must cover** an
> |ArrowFormalParameters|."

> `ArrowFunction : ArrowParameters [no LineTerminator here] => ConciseBody`

> Early Errors：ConciseBodyContainsUseStrict + IsSimpleParameterList=false；
> BoundNames(ArrowParameters) ∩ LexicallyDeclaredNames(ConciseBody) = ∅；
> `UniqueFormalParameters` 的 BoundNames 不得重复。

## 修法（一处改动，高内聚）

`parse_paren` 删掉手写循环，改为：

1. 先尝试 `parse_params(p, true)`（`true` = UniqueFormalParameters，
   无条件禁止重复 BoundNames）把括号头重解析为 BindingElement 列表；
2. 当且仅当紧随其后是 `=>` **且该 token 前无 LineTerminator** 时
   生成 `EArrow`；
3. 否则 `p.pos = save` 复位，走原来的括号表达式路径。

第 3 步是 cover grammar 的关键：`([a,b])`（数组表达式）、
`({a:1})`（对象字面量）、`(a=3)`（赋值表达式）不因本改动改变语义；
`([a]) => ...` 则被重解析为 ArrowFormalParameters。

求值器零改动：`bind_params` 的 `PPattern` / `PPatternDefault` /
`PRestPattern` 分支（R2 新增）直接复用 `bind_pattern`，
迭代器/默认值/空洞/rest 语义与 `let/const` 一致。
`UniqueFormalParameters` 判重、strict directive、
BoundNames vs LexicallyDeclaredNames 也复用 `spec_check_expr` 里
已有的 `param_check` / `spec_check_strict_directive`（EArrow 分支已覆盖）。

## 验证

- `moon fmt / check / build` rc=0、0 warning；干净 `moon test`
  **2014/2014**（1998 基线 + 16 条新回归）；六道门禁全绿。
- `src/host/arrow_params_wbtest.mbt` **16/16**，逐条锁住：
  6 个解构/默认值/rest/嵌套箭头正例、3 个 cover grammar 回退正例、
  plain arrow 正例、duplicate 参数与 pattern+name 重复的 SyntaxError、
  `[no LineTerminator here]`、strict directive、BoundNames 冲突。
- **I-023 固定 2,440 条定向批**：113/2441 passed（含 1 条 harness
  smoke，即 **112 条 case 转绿**）；parse 期错误 2,239 → 1,729，
  约 510 条从 parse 前进到运行期。
- 其余 1,729 条 parse 错误来自 private fields / `yield*` /
  RegExp `\p` / module `import` 等**其它语法缺口**，如实计 failed，
  不从分母剔除。

## 遗留风险

- `async ([a]) => a` 仍失败：`AsyncArrowFunction` 的
  `CoverCallExpressionAndAsyncArrowHead` 未实现，属独立根因，
  登记为下一轮候选，不并入本轮。
- `UniqueFormalParameters` 收紧后，`(a,a)=>a` 由"被接受"变为
  parse 错误；规范明确禁止，但 AnnexB 边界需 CI 全量差集确认，
  尤其要检查 `newly failed` 是否归零。
- 静态正则筛出的 2,440 条是**疑似聚类**（含模板字符串里的箭头等
  误匹配），精确归属以 CI 差集为准。

## 选债说明（章程要求）

regression 0 / blocked 0；③ 严格指向 I-002 Temporal（9,252），
但它是 7 个类 + 时区/日历的完整内建子系统，单轮无法闭环销账，
而 Step 7 要求本轮所选问题能改为 `fixed`。本轮改处理从最大 parse
失败簇下钻出的单一语法根因 I-023（可闭环、收益可逐条复核），
偏离理由已写入 `STATE.md`；I-002 不跳过不搁置，排为 R4 第一位。

## 三轮的同一条教训

R2 → R2b → R2c → R3 都在做同一件事：**规范里一条产生式的所有变体
必须一次补全**。R1 只补方法修饰符（净退 252）；R2 补 FormalParameters
语法 + 15.6/15.7 EE（净提 1,759）；R2b 补普通函数/生成器/async/arrow
的 strict directive 与 SuperCall/SuperProperty 区分；R2c 补
`super.#private` 语法边界；R3 补箭头头的 BindingPattern 重解析。
每漏一个变体，CI 就用一批 negative-parse 或 `unexpected token`
精确指出来。逐轮对账比"凭印象改一处"麻烦，但这是唯一不制造新债的走法。

## R3b 复盘：CI 复核发现的 100 条 regression

R3 CI run `48558110855`：33,822 passed / 55,581 failed（37.83%），
对账 R2c → R3 = **169 转绿 / 100 新失败**。按章程 Step 2 优先级 ①，
100 条 regression 必须先清零才能销账 I-023。两类根因都是 R3 自己引入：

**82 条 `arrow-function/dstr/syntax-error-ident-ref-*.js`。**
`var x = ({ bre\u0061k }) => {};` 期望 parse 期 SyntaxError。规范
12.7.1 `Identifier : IdentifierName but not ReservedWord` —— lexer 把
`\u0062reak` 解码成 String value `break` 却标为 `ident`（它是转义拼出的，
不是保留字终端符），所以 binding 位置必须在**解码后**复查 ReservedWord。
R3 之前这些用例走括号表达式路径恰好报 parse 错误而"通过"，R3 放开
解构形参后被接受，`$DONOTEVALUATE()` 在运行期抛错。

**18 条 expected=OK 变 parse 错误。** `(() => 1)()` 报
`unexpected token ')'`：R2 重写的 `parse_params` else 分支接受**任意
token**作为参数名，`(` 被吞成 `PSimple("(")`，外层括号看到 `=>` 就被
误判成箭头头。`prototype-rules.js`、static block 里的 `await` 合法绑定
用例全部因此转红。

修法：`check_binding_id`（ReservedWord + strict 保留字 + eval/arguments）
与 `check_binding_token`（先要求 `kind == ident || keyword`），替换
`parse_pattern` 对象简写分支 / PatIdent 分支与 `parse_params` rest /
else 分支的散落检查。`await`、`yield`、`get`、`set`、`of`、`async` 是
上下文关键字，不在 ReservedWord 表，保持合法。错误消息沿用
`invalid binding pattern at '...'`，不破坏既有断言。

### 16 条"假通过"与基线口径

R3 的 169 条转绿里有 16 条
`class/elements/.../field-init-*-call-expression-*.js`
（如 `f = (() => {})().#x`）是**假通过**：R3 的 parse 误报恰好撞上
`negative: SyntaxError / parse`，并非真的实现了 15.7 私有名有效性
Early Error。R3b 纠正误报后它们回到运行期错误。核对 R2c 基线可确认
这 16 条在 R2c 本来就是 failed，因此**从未真正销账**：
归属 I-001、不新增 ID、不剔除分母；且规定后续对账一律以 R2c
`ci_failures_48551024217.json.gz` 为唯一有效基线，R3 中间 run 只作诊断。

### R3b 验证

- `moon fmt/check/build` rc=0、0 warning；干净 `moon test` **2024/2024**；
  `arrow_params_wbtest.mbt` **26/26**；六道门禁全绿。
- **100 条固定 id 定向批 101/101**（修前 0/100）。
- **169 条 R3 转绿 id 154/170**（16 条为假通过纠正，其余 153 条零回退）。

### 第四次的同一条教训

R1 只补方法修饰符 → 370 条 regression；R2 补 FormalParameters 语法 +
15.6/15.7 EE → 50 条；R2b 补全函数形式 strict directive 与
SuperCall/SuperProperty → 4 条；R2c 补 `super.#private` 语法边界 → 0；
R3 补箭头头的 BindingPattern 重解析 → 100 条；R3b 补解码后
ReservedWord 复查与 token kind 边界 → 待 CI 终判。
**每一次"放宽语法"都必须同步补齐该产生式的 Early Error 与 token 边界**，
否则 CI 会用一批 negative-parse / `unexpected token` 精确指出来。

## 终局（Step 7，CI run 48561916087）

| run | passed | failed | 通过率 | 相对 R1 前基线 |
| --- | ---: | ---: | ---: | ---: |
| 48525241131（R1 前） | 31,906 | 57,497 | 35.69% | — |
| 48535324909（R1） | 31,654 | 57,749 | 35.41% | −252 |
| 48545220700（R2） | 33,665 | 55,738 | 37.66% | +1,759 |
| 48549226384（R2b） | 33,749 | 55,654 | 37.75% | +1,843 |
| 48551024217（R2c） | 33,753 | 55,650 | 37.75% | +1,847 |
| 48558110855（R3 中间态） | 33,822 | 55,581 | 37.83% | +1,916 |
| 48561916087（R3b） | **33,910** | **55,493** | **37.93%** | **+2,004** |

- 75/75 batch、77/77 jobs success，分母 89,403 == charter
  denominator，`excluded_batches: 0`，`integrity: []`。
- `close_issue.py R2c R3b`（唯一有效基线）：**157 转绿 / 0 新失败**；
  `close_issue.py R1前基线 R3b`：2,004 转绿 / 0 新失败。
- I-023 的 100 条 regression 残留 0/100 → 销账 `fixed`；
  I-022 370 条 fixed 抽查 0/370 无复发；I-001 保持 open。
- 余额：open 21 / blocked 0 / regression 追踪 0 / fixed 2 / 失败 55,493。
  未标 DONE（37.93% ≠ 100%）。

R3 单次净 +157 且全局零回归。R3 中间 run 的 100 条 regression 与
16 条假通过都在本轮如实处理：regression 清零、假通过归回 I-001、
不新增 ID、不剔除分母。R4 起不再细分大簇，直接整块啃 I-002
Temporal（9,252），目标让 open 总数真正下降。
