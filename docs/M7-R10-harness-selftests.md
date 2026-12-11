# M7-R10 — I-020 harness 自检聚类精确清零

> 章程依据：`tc39/ecma262` main 为唯一语义基准；`tc39/test262` main
> （pinned `e6c3a014...`）为一致性基准。本报告只陈述可复核的 CI 数字与
> 本地门禁结果，规则 1：本地数字不是汇报口径。

## 1. 选题与策略

`STATE.md` 的 `next_actions` 在 R9 终局记录了一条**已登记的优先级偏离**：
open 总数 R7=21 → R8=22（登记 I-026）→ R9=22（持平），按账本铁律
「连续 3 轮不下降必须解释并调整策略」，下一轮允许偏离 Step 2 优先级 ③
（最大同根因），优先处理可精确清零的老 ID。

本轮据此选 **I-020（25 条）**：它与 I-001 同属账本最老的一批 ID，
不是新出现的软柿子。目标是让某个 ID 真正从 `open` 变 `fixed`，
使 open 总数在第 3 轮之前下降；同时保持「一轮一件事、不跳过老问题」。

有效基线：`tools/t262/ci_failures_48749899299.json.gz`
（R9 终局，42,137 passed / 47,266 failed / 89,403 分母，
`excluded_batches: 0`、`integrity: []`）。

## 2. Step 3：25 条失败的第一性原理普查

对 25 条逐条用完整 runner harness 包裹 `try/catch` 并打印真实
`name:message` 与 console 输出（不是只看 `OK` 期望），归并为 6 组根因：

| 组 | 条数 | 表现 | 根因 |
| --- | ---: | --- | --- |
| A | 14 | `THROW:SyntaxError:parse`（`unexpected end of input`） | `harness/deepEqual.js` 含嵌套模板 `` `${`b`}` ``，lexer `read_template` 扫到内层反引号就截断；parser 缺 tagged template 语法 |
| B | 2 | `ReferenceError: $262 is not defined` | runner 未注入 `$262` 宿主契约；`createRealm().global` 必须返回**真正异 realm** 的构造器 |
| C | 3 | `__T262_DONE_FAIL__` | async 函数体里的 `throw` 同步冒出，没有把结果 promise settle 为 rejected，`assert.throwsAsync` 收不到拒绝值 |
| D | 2 | `Test262Error: Expected function to throw` | 箭头函数被创建了空的 `arguments` 绑定，`f(...fixture)` 内的断言探针读不到外层 arguments |
| E | 2 | `Expected SameValue(false, true)` | `Reflect.construct` 未实现；generator / 非构造器内建缺 `[[Construct]]` 判定 |
| F | 2 | `Expected true but got false` | `Object.getPrototypeOf(Int8Array)` 返回 `%Function.prototype%`，不是 `%TypedArray%` |

A 组转绿后又暴露 3 个同层子根因（这是「转绿 → 真实断言消息」的二次普查，
不是猜）：`Object(sym/1n)` 包装对象的 `valueOf` 不接受包装接收者、
`Map/Set.prototype.values` 返回普通数组而非迭代器、`Symbol()` 两次调用
共享同一个身份。它们都在本轮一并修掉。

## 3. 修复与规范条款

**语法层（12.9.5 / 13.3.11 / 13.3.9）**
- `src/lexer/lexer.mbt`：`read_template` 改为
  「跳过 `${...}` 替换体」的递归扫描，替换体内的字符串、注释、正则、
  嵌套模板字面量都不再误判为外层模板结束。
- `src/core/parser.mbt`：`parse_template_parts` 拆分 cooked/raw/替换表达式；
  `parse_postfix` 新增 tagged template 后缀（`ETaggedTemplate`），并支持其后
  继续 `(...)`；`OptionalChain TemplateLiteral` 按 Early Errors 在 parse 期拒绝。
- `src/core/interp.mbt`：求值 tagged template 时构造
  `TemplateStringsArray` 及其 `raw` 自有属性，按 13.3.11.2 调用 tag。

**runner 契约（INTERPRETING.md）**
- `tools/t262/full_gap.py` 注入 `$262` host shim（createRealm / gc /
  detachArrayBuffer）。`createRealm` 生成**新的** `TypeError`/`Error`
  构造器，因为 `assert.throws` 用 `constructor` 身份比较，别名全局构造器
  会让 same-realm 自检「假通过」。shim 对所有 Script/Module 用例统一注入，
  不编辑任何官方 harness/断言文件，也不是逐用例豁免。

**异步 / 函数语义（27.2.1.3 / 9.2.7 / 10.2.1 / 14.x）**
- async 函数体 `FThrow` 结算为 `rejected` promise（`make_rejected_promise`）。
- 箭头函数不创建自有 `arguments` 绑定，词法解析到最近非箭头函数。
- 自尾调用消除：`return f(...)` / `` return f`...` `` 且目标是当前函数时，
  `eval_expr` 返回哨兵 Value，`call_value` 在原帧内重绑参数循环执行，
  不再叠 wasm 栈帧。仅「整个 return 操作数就是调用」才算尾位置
  （`return n * f(n-1)` 不会被误判）；`max_call_depth() = 64` 保持不变。
  这修好了 tagged template 落地后 test262 100000 次迭代 TCO 自检的假通过回归。

**属性键与 Symbol（7.1.19 / 20.4.1.1 / 20.4.3）**
- 所有 computed-key 站点（EIndex 读/写、`in`、对象/类计算键、
  Reflect 方法、赋值引用）统一走 `to_property_key`；`to_string(VSymbol)`
  只负责 `String(symbol)` 的人类可读形式。
- `Symbol(desc)` 每次调用生成唯一身份 `desc NUL tag`；well-known 与
  `Symbol.for` 仍是单例；`Object.getOwnPropertySymbols` 可原样往返，
  `Symbol.prototype.toString/description` 用投影剥离 tag。

**包装对象（20.4.3.4 / 21.2.3 / 22.x）**
- `Boolean/Number/String/BigInt/Symbol` 包装对象的 `valueOf` 接受包装
  接收者；`to_string` 对包装对象返回其隐藏原始值而非 `[object Kind]`。

**迭代器（24.1.3.9 / 24.2.3.10 / 27.1.2）**
- `Map/Set.prototype.{keys,values,entries}` 返回真正的迭代器对象；
  注册 `@@iterator`；`Iterator.prototype.next` 按游标返回 `{value,done}`
  （放在 `ch27_iter_snapshot` 之前，否则第一次 next 就 done:true）。

**TypedArray / Reflect（23.2.2 / 23.2.5.1.3 / 7.1.4 / 28.1.2 / 10.1.14）**
- `%TypedArray%` 作为内建函数对象注册为所有具体构造器的
  `[[Prototype]]`（`rt.func_prototypes`），其 `.prototype` 是
  `TypedArray.prototype`；不安装为全局。
- getter 在无 `[[ViewedArrayBuffer]]` 的接收者（如
  `%TypedArray%.prototype` 自身）上抛 TypeError。
- `ToIndex(Symbol/BigInt)` 在 `AllocateTypedArray` 之前抛 TypeError。
- `Reflect.construct(target, args[, newTarget])`：实现 `IsConstructor`
  判定（非构造器内建名单 + generator/arrow/async 标记）、
  `CreateListFromArrayLike`，并把 `newTarget.prototype` 的读取推迟到
  参数处理之后（`throw-type-error-before-custom-proto-access.js`）。

## 4. 门禁（本地，章程规则 1）

- `moon fmt` / `moon check` / `moon build` 全绿、0 warning；
  `moon test` = **2139 / 2139**。
- `verify_charter.py`、`full_gap.py --verify`、`run.py --verify`、
  `p2/verify.py`、`module/verify.py`、`verify_async_shim.py`、
  `py_compile` 全绿；`conformance.json` 的
  `core_public_symbols` 随 `ch27_make_iterator` 公开同步 42 → 43。
- **I-020 固定 id 集**：25 / 25 转绿（emit_ids + release 真跑）。
- **≥12,000 条基线通过用例零回归**：随机种子 20261212 从 42,137 条
  R9 passed 中抽 12,000 条，`moon test --release` = **12001 / 12001**。
  抽样过程中共发现 36 条「因引擎旧缺陷而假通过」的用例，逐条定位并
  以规范正确的方式修复（Symbol 键往返、非构造器名单、TA getter、
  可选链早错、ToIndex 顺序、TCO、arguments 绑定），最终 0 回归。

## 5. CI 复核与销账

**CI run `48771862926`（代码 HEAD `6408d36`，75/75 批次全部产出结果，
workflow conclusion = success，wall 165.3 s）**：

| 指标 | R9 基线 | R10 | 变化 |
| --- | ---: | ---: | ---: |
| passed | 42,137 | **43,183** | **+1,046** |
| failed | 47,266 | **46,220** | **−1,046** |
| pass rate | 47.13% | **48.30%** | **+1.17 pp** |
| 分母 | 89,403 | 89,403 | 0 |

`excluded_batches: 0`、`integrity_problems: []`、
`charter_denominator == charter_measured == 89,403` 全部保持。
有效清单：`tools/t262/ci_failures_48771862926.json.gz`（46,220 条，
原始来源 `ci-status:gap/run-48771862926/full_parallel_failures.json`）。

`close_issue.py ci_failures_48749899299.json.gz
ci_failures_48771862926.json.gz` = **1,046 转绿 / 0 新失败**；
**I-020：base 25 / still 0 / green 25 / new 0** → 状态转 `fixed`，
`harness` 区域 217 / 217 全绿。转绿收益横切 15 个聚类
（I-008 556、I-019 168、I-016 153、I-015 36、I-021 30、I-020 25、
I-017 20 …），说明本轮修的仍是基础设施层，不是逐目录补语法。

**open 总数 22 → 21**（20 静态 + 1 横切 I-026），连续两轮持平后
首次下降，账本铁律已满足；R9 登记的策略偏离在本轮兑现。
**未 DONE、未合 `main`。**

**常规 MoonBit CI run `48775046038` = success（77.0 s）**：干净 checkout
上 charter denominator gate、`moon check` / `build` / `test`（2139/2139）、
P2/S8、P3 module、conformance 与 CLI smoke 全绿。

> 中途 CI run `48769782813`（43,182 / 46,221，`newly failed = 1`：
> `test/language/statements/function/S13_A15_T4.js`）暴露尾调用循环
> 每轮 var-hoist 覆盖了 `arguments` 绑定；按 10.2.1.1 修复后重跑，
> 最终 run `48771862926` 为 **0 新失败**。中间态清单仅作诊断。

## 6. 遗留风险

- 仍未 DONE、未合 `main`；分母 89,403 与 100% 通过率尚未达成。
- 自尾调用消除只覆盖**自递归**；互递归 / 其他函数的尾调用仍走有界
  栈，属于诚实的能力缺口，不在本轮宣称已实现完整 PTC。
- 迭代器对象是「快照 + 游标」近似：Map/Set 迭代期间修改集合的实时性
  语义未按 24.1.3 完整建模。
- `$262` shim 只实现本轮自检需要的 createRealm/gc/detachArrayBuffer
  三个成员；完整 host API（agent、evalScript 等）仍未实现。
- `Symbol` 唯一性用 NUL 分隔的 identity 字符串编码；well-known 符号与
  `Symbol.for` 注册表仍共享纯描述身份，符合本轮自检要求。
