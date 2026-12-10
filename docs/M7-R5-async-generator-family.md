# R5 复盘：async/generator/private 语法家族的四个根因

## 现象

R4b 收尾 CI run `48588518440` = 35,052/89,403 = 39.21%，
54,351 条失败里 **10,763 条仍是 parse 期 SyntaxError**，且
**10,734 条（99.7%）是 `expected=OK` 的正例** —— 不是
negative-parse 模板，而是本该成功执行的用例被语法/能力挡住。

两次真实引擎普查（2,000 条分层 + 2,000 条与 CI 完全一致注入
`harness + includes + src`）给出精确消息分布：

| 消息 | 样本数 | 归属 |
| --- | ---: | --- |
| `unexpected token '*' (punct)` | 404 | `yield*` |
| `expected '(' but found 'await'` | 220 | `for await` |
| `unterminated string literal` | 304 | `temporalHelpers.js` 模板字符串 |
| `unexpected character '\'` | 300 | RegExp Unicode 属性表 |
| `ASI: unexpected token '$_'` | 211 | 私有成员访问 |
| `import/export ... only allowed in module code` | 205 | module goal |
| `unexpected token '=>'` / `expected ')' but found '=>'` | 59 | async arrow |
| `invalid yield/await/super in method body` | 47 | **EE 方向反了** |
| `invalid property name '['` | 21 | 解构形参 computed key |

（Temporal 的 331 条在裸源码探针里其实是 `ReferenceError:
Temporal is not defined`；注入 `temporalHelpers.js` 后整段变成
`unterminated string literal`。这是 runner 观测假象，不是测试
源码问题，已记录但不从分母剔除、不拿它凑转绿。）

## 根因一：Early Error 方向反了（最值得修的真 bug）

最小复现：

```js
class C { static async m(v){ return await v } }
// => SyntaxError: invalid yield/await/super in method body
```

`src/core/spec_method.mbt::spec_expr_violation`：

```moonbit
EIdent(n) => array_has(ctx.forbid, n)
EYield(_)  => ctx.want_yield     // WRONG
EAwait(_)  => ctx.want_await     // WRONG
```

而 `EarlyCtx` 的构造是 `want_yield: gen, want_await: async_kind`，
即这两个字段表示「**该 body 是 GeneratorBody / AsyncFunctionBody**」，
对应表达式在那里是**合法**的。旧代码把"允许"当成"违规"，
于是：
- 所有 async 方法体里的 `await` 被拒绝；
- 所有 generator 方法体里的 `yield` 被拒绝；
- 反过来，普通方法体里的 `await`/`yield` 表达式被放过。

规范 15.6 / 15.8 Static Semantics: Early Errors 只禁止
**标识符拼写**（`forbid` 里的 `yield` / `await`），
AwaitExpression / YieldExpression 在参数化产生式下是合法节点。

修法：

```moonbit
EYield(_)      => ctx.want_yield == false
EYieldStar(_)  => ctx.want_yield == false
EAwait(_)      => ctx.want_await == false
```

`forbid` 保持不变（仍拒绝 `EIdent("await")` 等）。
`want_super` 的语义不同（它表示"禁止 SuperCall"），未改。

## 根因二：`yield *` 没有语法

15.5 `YieldExpression : yield * AssignmentExpression`。
`parse_unary` 的 yield 分支只处理 `yield [expr]`。
新增 `EYieldStar(Expr)` AST 变体，parser 检测 `*`，
`interp` / `spec_check` / `spec_semantics` / `spec_method` /
`pat_expr_has_yield` 各补一个分支。求值器对 delegate 仍返回
`VUndefined` —— generator 迭代是 I-003/I-019 的开放能力，
本轮只承诺语法与静态语义，不写假断言。

## 根因三：async arrow 未实现

15.8 AsyncArrowFunction 有两种形式：
`async [no LT] AsyncArrowBindingIdentifier => AsyncConciseBody`
与 `CoverCallExpressionAndAsyncArrowHead => AsyncConciseBody`。

R3 修了普通箭头头，`parse_primary` 却没有 `async` 前缀的投机解析。
本轮在 `parse_primary` 开头加：
- `async ( params ) => body`：投机调用 `parse_params(p, true)`，
  只有紧跟 `=>` 且无 LineTerminator 时生成 `EArrow(..., true)`；
- `async x => body`：单 BindingIdentifier 形式；
- 两者都检查 `raw_has_no_escape`（`\u0061sync` 不是修饰符终端符）
  与 `nl_before`，失败复位 `p.pos`，保证 `async(1)` 仍是普通调用。

求值器零改动：`EArrow` 第三参数本来就是 `is_async`，
`make_func(..., is_async, ...)` 已支持。

## 根因四：私有成员访问没合并 `#`

最小复现：

```js
class C { #$_; $(v){ this.#$_=v; return this.#$ } }
// => ASI: unexpected token '$_' without line terminator
```

lexer 把 `#` 发成独立 punct token。`parse_prop_key` 里有
15.7 的合并逻辑（`#` + IdentifierName，且检查 no-whitespace），
但 `parse_member` / `parse_member_only` 的 `.` 分支只做
`EMember(e, text(p,0))`，于是 `this.#$` 变成
`EMember(this, "#")`，`$`/`$_` 留给下一条语句的 ASI 检查。

修法：两处 `.` 分支统一合并 `"#" + IdentifierName`，
并保留 15.7 的 `start_at(p,1) == start_at(p,0)+1` 无空白检查。
R2c 的 `super.#x` 静态拒绝（13.3.7 无此产生式）**未破坏**，
回归用例单独锁住。

## 验证

- `moon fmt/check/build` rc=0、0 warning；干净 `moon test`
  **2065/2065**（2048 + 17 新回归）；六道门禁全绿。
- `src/host/r5_family_wbtest.mbt` 17/17，覆盖四个根因与
  边界（普通方法里 await/yield 的 EE、`async(3)` 回退、
  escaped async、私有 getter/setter、`super.#x` 仍拒绝）。
- 宽口径定向批 3,313 条：**138/3314 passed（137 条转绿）**。
  其余 3,176 条如实计 failed：1,380 条仍是其它 parse 缺口，
  1,338 条已从 parse 前进到 runtime 断言失败。

## 六轮同一条教训（续）

R1 只补方法修饰符 → 370 regression；R2 补 FormalParameters 语法
+ 15.6/15.7 EE → 50；R2b 补函数形式 strict directive → 4；
R2c 补 `super.#private` → 0；R3 补箭头头 → 100；
R3b 补解码后 ReservedWord → 0；R4 补三族语法 → 16；
R4b 补 14.6.4/5 yield EE → 0；**R5 补的是"静态语义方向反了"**。
这次不是"放宽语法漏补 EE"，而是**已有的 EE 检查本身写反了**，
所以每轮对账不能只看新失败，也要抽查"为什么这条正例一直红"。

## 遗留风险

- `is_generator: false` 仍硬编码在 `make_func`，
  `yield*`/async 语法放行后大量用例到 runtime 就失败，
  这是 R6 的 P-B 运行时协议债（I-003/I-009/I-004）。
- `temporalHelpers.js` 的 `unterminated string literal` 是
  lexer 对模板字符串嵌套 `${...}` 的未覆盖点，影响约 1,500 条
  观测分类；修它不会转绿（Temporal 全局未实现），但会让归属更准。
- 解构形参 computed key `{ [expr]: x }`、RegExp Unicode 属性表、
  module `_FIXTURE` goal 仍是开放语法缺口，逐项在
  `docs/ROADMAP-to-95.md` 的 P-A 里。
- 本轮不销账任何 ID、不标 DONE、不合 main；
  CI 差集若出现 `newly failed`，按 Step 2 优先级 ① 先清。
