# 到 95% 的量化路线图（诚实口径）

## 目标是什么

- 当前基线：CI run `48561916087`，**33,910 / 89,403 = 37.93%**，failed 55,493。
- 95% 门槛：**84,933 / 89,403**，需要净转绿 **51,023 条**。
- 分母 89,403 是章程口径（99,014 − staging 2,769 − intl402 6,842），
  只允许这两类排除；`excluded_batches: 0`，任何能力缺失都**计入 failed**。

**结论先说清**：51,023 条 ≈ 当前 55,493 条失败的 92%。这不是"改几处
语法就能提分"，而是要把下面 21 个能力域几乎全部实现。R2 一次改到
FormalParameters 根因提了 1,759 条；R3/R3b 两次共提 157 条；本轮
三族语法 + 单次 lookup 预计提分数百条。按当前每轮收益，95% 需要
**数十个串行 PR**，且后半程全是完整子系统（Temporal / Proxy / Unicode
属性表 / 共享 ArrayBuffer / 异步与模块）。

## 失败构成（run 48561916087，按观测）

| 观测 | 条数 | 含义 |
| --- | ---: | --- |
| `THROW:Test262Error:runtime` | 20,764 | 断言失败：属性描述符、迭代器、内建语义细节 |
| `THROW:SyntaxError:parse` | 14,491 | 语法家族未覆盖：async/await、generator、`for await`、module、RegExp `\p{...}`、`\u{...}`、私有字段、import attributes |
| `THROW:TypeError:runtime` | 9,383 | 内建原型/描述符/调用语义 |
| `THROW:ReferenceError:runtime` | 8,724 | **全局对象未实现**：Temporal 2,729、Proxy 471、`$262` 311、`TemporalHelpers` 48、harness includes 等 |
| `THROW:Error:runtime` | 1,681 | `$DONOTEVALUATE()` negative-parse 用例被放行（Early Error 缺失） |
| 其余 | 450 | SyntaxError:runtime、resolution、RangeError、InternalError |

## 按能力域的账本余额（21 个 open ID）

| ID | 聚类 | still | 实现要求（估） |
| --- | --- | ---: | --- |
| I-002 | Temporal | 9,252 | 7 个类 + 日历/时区/ISO 解析 + `TemporalHelpers` harness；L |
| I-004 | for-of / 解构运行时 | 8,215 | 迭代器协议、迭代关闭、解构求值顺序；L |
| I-016 | 核心内建细化 | 7,178 | Array/String/Number/Math/JSON/BigInt/RegExp 边界；L |
| I-019 | 其它语言语法 | 6,827 | async/await、generator、模板、运算符、class 语义；L |
| I-001 | 对象/类成员语法 | 4,938 | 私有字段、computed method/accessor、Early Error 全集；M |
| I-008 | TypedArray / DataView | 4,936 | 真实共享 ArrayBuffer 与视图内存模型；L |
| I-007 | 属性描述符 / defineProperty | 1,953 | 10.1.6.3 不变量、Reflect、%ThrowTypeError%；M |
| I-012 | Iterator helpers / DisposableStack | 1,554 | 迭代器辅助器与资源管理；M |
| I-006 | dynamic import / module goal | 1,384 | 模块图、import attributes、`import.meta`；L |
| I-005 | RegExp Unicode 属性转义 | 1,278 | Unicode 17 属性表（零依赖内置表）+ `v` flag；L |
| I-003 | for-await-of / 异步迭代 | 1,143 | 异步迭代器协议；M |
| I-009 | Promise / AsyncFunction / await | 1,009 | 微任务队列、Promise 组合器；L |
| I-018 | 严格模式 / this / arguments / eval | 954 | 10.2 严格语义细化；M |
| I-015 | Map / Set / WeakMap / WeakSet | 808 | 集合语义细化；M |
| I-017 | Annex B | 782 | 遗留语法与内建（**不得排除**）；M |
| I-013 | Atomics / SAB / ShadowRealm / $262 agent | 782 | 共享内存与 agent；L |
| I-010 | Proxy / Reflect | 709 | 完整 internal methods 与不变量；L |
| I-011 | Symbol well-known / @@species | 610 | well-known symbol 全表；M |
| I-021 | 其它 built-ins 兜底 | 603 | 逐簇；M |
| I-014 | Date 系统时钟与时区 | 525 | 真实时钟（wasm-gc 无系统时钟，需宿主注入）；M |
| I-020 | harness / $262 host API / raw / async $DONE | 53 | runner 契约；S |

## 分阶段（可验证的完成条件）

1. **P-A 语法与宿主契约（约 15,000 条）**：一次补齐 async/generator/
   for-await-of 语法家族、module goal、`\u{...}`/`\p{...}`、import
   attributes、完整 Early Error；同时实现 `$262`、raw、async `$DONE`、
   harness `includes` 递归。完成条件：parse 期失败从 14,491 降到 < 2,000，
   且 `newly failed` 每轮为 0。
2. **P-B 运行时协议（约 14,000 条）**：迭代器/异步迭代协议、Promise
   微任务、Proxy/Reflect internal methods、TypedArray 共享 buffer。
   完成条件：I-004 / I-008 / I-009 / I-010 / I-003 五个 ID 逐一清零。
3. **P-C 完整内建子系统（约 17,000 条）**：Temporal（7 类 + 日历）、
   Unicode 属性表、核心内建边界、Map/Set/Weak、Date、Annex B。
   完成条件：I-002 / I-005 / I-016 / I-015 / I-014 / I-017 清零。
4. **P-D 收尾（约 5,000 条）**：属性描述符不变量、严格模式、Symbol
   全表、harness 自检、逐目录扫剩余失败。
   完成条件：`ISSUES.md` 21 个 open 全变 fixed、CI `passed == 89,403`、
   `STATE.md` 标记 DONE。

## 本轮（R4）在路线图里的位置

属于 **P-A 的第一刀**：一次补齐三个高频语法家族
（ArrayBindingPattern Initializer / computed MethodDefinition /
for-in·of 解构 LHS），并把 lumen 的单次属性探测落地。
定向批 2,059 条中约 229 条转绿——**这是真实收益，不是 95%**。
本轮不标 DONE、不合 main、不虚报进度。

## 为什么不能"改改就到 95%"

- `THROW:ReferenceError` 8,724 条里 Temporal 一个就是 2,729 条，
  需要完整 ISO 8601 日历与时区数据，不是全局对象占位能糊过去的。
- RegExp `\p{...}` 526 条**全部**是 parse 期拒绝，需要内置 Unicode
  属性表；零第三方依赖约束下表必须自己生成进 MoonBit 源码。
- Proxy 709 条要重写 `[[Get]]`/`[[Set]]`/`[[DefineOwnProperty]]`
  全部 internal methods 的不变量检查。
- `THROW:Test262Error` 20,764 条是散落在 46,826 条 built-ins 用例里的
  语义细节，没有任何单一根因能一次清掉。

以上每一条在 `ISSUES.md` 都有 ID、影响面与状态；每轮按
「对账 → 选债 → 修复 → CI 复核 → 销账」推进，open 数不下降就必须在
汇报里解释并调整策略（账本铁律 3）。
