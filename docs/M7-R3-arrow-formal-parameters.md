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
