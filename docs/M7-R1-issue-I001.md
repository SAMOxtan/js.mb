# R1 复盘：I-001 成员语法变体解析（15.6 / 12.2.6 / 15.7）

## 现象

`ISSUES.md` 初始化时把 run 48525241131 的 57,497 条失败按
`tools/t262/issue_map.py` 归为 21 个聚类，I-001 最大（11,075 条）。
定向批 `emit_issue.py --issue I-001 --limit 60` 修前 **0/60 通过**。

探针（真实官方源码，`@jsmb.evaluate`）给出错误签名：

| 用例 | 修复前错误 |
| --- | --- |
| `test/language/statements/class/async-gen-method-static/dflt-params-abrupt.js` | `invalid property name '*'` |
| `test/language/expressions/object/__proto__-permitted-dup.js` | `invalid property name '*'` |
| `test/language/computed-property-names/object/accessor/getter.js` | `expected '}' but found '['` |
| `test/language/expressions/async-generator/dstr/ary-init-iter-close.js` | `expected ')' but found 'x'`（另一根因：解构形参） |

## 根因

- **ECMA-262 15.6 Method Definitions** 定义 `GeneratorMethod : * ClassElementName (...)`、
  `AsyncMethod : async [no LT] ClassElementName (...)`、
  `AsyncGeneratorMethod : async [no LT] * ClassElementName (...)`；
  **12.2.6 PropertyDefinition** 让对象字面量复用 MethodDefinition；
  **15.7 ClassElement** 同样允许这些前缀（可叠加 `static`）。
- `parse_object` / `parse_class_tail` 原来只处理 `get`/`set` 与无前缀方法，
  其余一律走 `parse_prop_key`，遇到 `*` 即 `Err("invalid property name '*'")`。
- **12.2.6** 的 computed accessor `get [ AssignmentExpression ] (...)` 未被识别：
  `parse_object` 的 get/set lookahead 硬编码「offset 2 是 `(`」，
  computed key 的 offset 2 是字符串/标识符，于是落到 shorthand 分支报错。
- 这些循环全在 parser 内部，合法语法被拒绝，整批用例连运行时都到不了。

## 修法（高内聚：一处解析助手，两处复用）

- `ast.mbt`：新增 `MethodKind`（4 种）并给 `PropMethod` / `CEMethod`
  加种类字段；新增 `PropComputedAccessor(Expr, Bool, params, body)`，
  computed key 保留表达式而非提前字符串化（ToPropertyKey 在对象创建时做一次）。
- `parser.mbt`：`eat_method_modifiers` 统一识别 `async` / `*` / `async *`，
  用 `[no LT]` + lookahead 排除 `async() {}` / `async: 1` / `async,` 歧义；
  object 与 class 两处调用同一助手；computed get/set 单独分支且排在
  普通 accessor 之前。
- `interp.mbt`：`method_is_async` 把 `MKAsync` / `MKAsyncGenerator` 接到
  `make_func` 的 `is_async`（27.5 AsyncFunction 返回 promise）；
  `MKGenerator` / `MKAsyncGenerator` 的种类**保留在 AST**，
  栈式协程（27.4）属后续账目，不静默丢弃语法信息。
  computed accessor 求 key → `to_string` → `define_accessor`。
- `spec_check.mbt` / `spec_semantics.mbt`：补 match 分支，
  clause 8 早期错误遍历仍能走到新节点里的表达式与函数体。

## 验证

- `src/host/method_forms_wbtest.mbt`：10 条正式回归（四种方法形式、
  class 默认参数 abrupt、computed getter/setter、key 只求值一次、
  `async()`/`async: 1`/`async,` 歧义、async 方法返回 promise、
  `async *get()` 命名方法），10/10 通过。
- `moon fmt/check/build` 0 warning；干净 `moon test` **1947/1947**；
  六道门禁全绿。
- I-001 定向 60 条：**0/60 → 25/60** 转绿，零新增失败。

## 遗留风险

- 剩余 35/60 的根因是解构形参、`async function*` 运行时、迭代器协议，
  属 I-004 / I-019 / I-009，按账本重新归属，不算 I-001 未修完。
- `MKGenerator` 的方法目前按普通函数求值（generator 状态机未实现），
  `COMPAT.md` 已登记；本轮只保证语法层正确与信息不丢失。
- `static` 作为方法名（`static() {}`）仍被 `parse_class_tail` 误判为
  static 修饰符，是既有独立缺口，未在 I-001 范围内顺手改动。
- CI 复核结果（passed/total、I-001 差集）在本轮 push 的 run 产出后
  回填 `STATE.md` 与 `ISSUES.md`。
