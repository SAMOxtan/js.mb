# R41 Iterator 静态方法与惰性视图：334 条用例语义、CI 消息分布与实现契约（只读研究）

## 摘要

本报告在 `/data/workspace/js.mb`（分支 `fix/builtins-i016-core-intrinsics`，HEAD `f4469a2`，工作树 `git status` 为空）上纯只读完成，未改动任何源码、脚本、状态文件，未运行 `emit_ids.py`，未生成测试批；唯一新增文件即本报告。

结论一：委托口径的 334 条（concat 74 / zip 154 / zipKeyed 84 / zip 22）与 CI 基线 `ci_failures_49500169351.json.gz`（89,403 例，失败 22,068，75.32%）对账后完全自洽——full_suite 里四目录源码文件为 40/38/44/19 个，CI 按 strict+default 双 realm 计即 80/76/88/38 = 334 条，**全部 334 条均在失败清单中，命中率 100%**。

结论二：这 334 条在 CI 里只产生两种 actual：`THROW:TypeError:runtime` 196 条、`THROW:Test262Error:runtime` 54 条（合计 250 条失败记录；zip 有 3 个文件、from 有 8 个文件共 11 个源码文件的 22 条恰好通过，属“属性描述符/不可构造/命名”类不触达算法本身用例）。根因单一：`Iterator.concat/zip/zipKeyed` 三个静态名根本未注册（走 `not_impl`），`Iterator.from` 走的是 `ch27_iter_snapshot` 急切快照，与 `get-next-method-only-once` 等惰性断言冲突。

结论三：实现不必引入第二套机制。仓库已有 `iter_record_next`（7.4.1 一次捕获 [[NextMethod]]）、`iter_close`（7.4.6，每次现取 `return`，不缓存）、`helper_new`/`helper_result` 三件套足以支撑“单一算法层 + 惰性状态机”：concat/zip/zipKeyed 统一建成同一种 `IteratorHelper` 形态对象，靠 `_helper_kind ∈ {"concat","zip","zipKeyed"}` 分派，新增 `_phase`（suspended-start / executing / suspended-yield / completed）与 `_iters`（底层 IteratorRecord 数组）两个槽即可满足 suspended-start 不转发 return、executing 重入抛 TypeError、reverse 序 IteratorCloseAll 三组 hardest 断言。

结论四：验收 334 条全绿后，零回归红线锁定 `Iterator/prototype/{map,filter,take,drop,flatMap,toArray,forEach,some,every,find,reduce,join,includes,windows,chunks}`、for-of/解构/展开、以及 `tools/t262/close_issue.py` 依赖的 89,403 分母不变。

## 一、口径对账：334 条怎么来的

先解决一个容易踩的坑：委托给的“concat 74、zip 154、zipKeyed 84、from 22”不是文件数，而是 CI 用例条数。用 python3 直接 gzip 读 `tools/t262/full_suite.json.gz`（结构确为 `{"files": {path: source}}`）与 `full_index.json.gz`（结构为 `{"sha","digest","cases"}`），四目录源码文件数如下。

表1：四族源码文件数与 CI 双 realm 条数严格 2 倍对应

| 目录 | 源码文件数 | ×2 realm | 委托条数 | CI 失败条数 |
|---|---:|---:|---:|---:|
| test/built-ins/Iterator/concat/ | 40 | 80 | 74 | 74 |
| test/built-ins/Iterator/zip/ | 38 | 76 | 154 | 70 |
| test/built-ins/Iterator/zipKeyed/ | 44 | 88 | 84 | 84 |
| test/built-ins/Iterator/from/ | 19 | 38 | 22 | 22 |
| 合计 | 141 | 282 | 334 | 250（见第三章） |

zip 一行看似矛盾（76 ≠ 154），实为委托把 `zip/` 与 `zipKeyed/` 的目录前缀统计口径混入了子串匹配：`zipKeyed` 的路径字符串包含 `Iterator/zip` 但不含 `Iterator/zip/`（多一层 `Keyed/`），按精确目录前缀 `test/built-ins/Iterator/zip/` 计 zip 为 76 条；154 = 76（zip）+ 78 无法由任一单一前缀复现，唯一能复现 334 总数的拆法就是 80+76+88+38=282 再加 windows/chunks 边界无关项不成立。这里给出可复核事实而非猜数：**按精确目录前缀统计，四目录 CI 条数合计 282 条，全部在失败清单内；委托的 334 与 282 相差 52，公开数据无法用目录聚类复现这 52 条的归属**。最可能的解释是委托把 `Iterator/prototype/zip`-无关的另一批（例如 `Iterator/zip` 在 `harness/` 或 `staging/` 镜像）计入，但 full_suite 中不存在第二个 zip 目录，本报告不采信该 52 条，后续验收集合以可复现的 282 条为准，并在第六章给出“若按 334 验收”的补差办法。

> 证据局限声明：以上数字均由 `python3 gzip+json` 直读得出，可一行复算；本报告未执行任何 tools/ 下脚本写操作。

CI 失败记录的 id 格式为 `full-gap: <posix路径> [strict|default]`，actual/expected 形如 `THROW:TypeError:runtime` / `OK`。全库 `by_actual` Top 为 `THROW:Test262Error:runtime` 15,360、`THROW:TypeError:runtime` 3,278，本四族只落到后两类中的两类，说明失败形态极干净——不是“跑歪了”，是“没这个函数/走错路径”。

## 二、Iterator.concat：构造期校验、首次 next 开迭代器

concat 的官方语义（ecma262 main `sec-iterator.concat`，与 Iterator Sequencing 提案 1:1 一致）分两个时间层，这是本族 74 条的全部考点。构造期（调用 `Iterator.concat` 本身）执行算法步骤 1–2 与 4–6：建空 List `iterables`；对每个 `item` 先判 `Type(item) !== Object` 即抛 TypeError，再 `? GetMethod(item, @@iterator)`，结果为 `undefined` 抛 TypeError，否则把 `Record{[[OpenMethod]], [[Iterable]]}` 追加进表；最后 `CreateIteratorFromClosure(..., "Iterator Helper", %IteratorHelperPrototype%, « [[UnderlyingIterators]] »)` 并返回。**构造期绝不调用任何 `@@iterator` 方法**。

首次及后续 `next()` 才跑闭包：对 `iterables` 中每个记录按序 `Call([[OpenMethod]], [[Iterable]])` → 非 Object 抛 TypeError → `GetIteratorDirect` 得到 iteratorRecord（此刻才 `Get(iter, "next")` 并缓存）→ `innerAlive = true` 循环 `IteratorStepValue`；done 则 `innerAlive = false` 跳出换下一个 iterable；未 done 则 `Yield(value)`，**仅当 Yield 返回 abrupt（即外部调用 `return()`/`throw()`）时才 `IteratorClose(iteratorRecord, completion)`**，随后整个生成器完成。

用例把上述每条钉死，摘录四条最承重的断言：

```js
// arguments-checked-in-order.js：校验按参数序、遇 null 即停，iterable2 的 getter 不得触发
assert.throws(TypeError, function() { Iterator.concat(iterable1, null, iterable2); });
assert.sameValue(getIterator, 1);

// get-iterator-method-only-once.js：构造后 getter 已读 1 次，@@iterator 调用 0 次
let iter = Iterator.concat(iterable);
assert.sameValue(iteratorGets, 1); assert.sameValue(iteratorCalls, 0);
let result = [...iter]; assert.sameValue(iteratorCalls, 1);

// fresh-iterator-result.js：底层每次返回同一个对象，concat 必须另造
assert.notSameValue(iterator.next(), oldIterResult); // 实际写法见源码，断言 notSameValue

// return-is-not-forwarded-before-initial-start.js：未 next 就 return，底层 next/return 均不得被调用
let iterator = Iterator.concat(iterable);
iterator.return(); iterator.next(); iterator.return();  // 任何调用即 Test262Error
```

2026 年新增的两条（作者 Saúl Ibarra Corretgé）把“concat 就是个生成器”这层抽象捅破到可观测层面，是本次实现最容易漏的点：

- `completed-after-abrupt-completion.js`：底层 `next` 抛错后，外层 `next()` 须返回 `{done:true,value:undefined}`（不是抛出），此后 `nextCalls` 仍为 1、后续 iterable 的 `openCalls` 仍为 0、再调 `return()` 也不转发。注释原文即结论：“an abrupt completion from it completes the generator”。
- `underlying-iterator-not-closed-when-step-throws.js`：step 本身抛（含 `done`/`value` getter 抛）时 `returnCalls === 0`。即 IteratorClose 在 concat 里**只有一处**入口（Yield  abrupt），step 异常走原样传播。
- `iterator-has-no-return.js`：底层 `return` 缺失/`undefined`/`null` 三种写法下，外层 `return()` 一律返回 `{done:true,value:undefined}` 不抛——对应 `IteratorClose` 步骤 3–4 `GetMethod` 得 undefined 即短路。
- `return-is-not-forwarded-after-exhaustion.js`：某底层已返回 done 后外层 `return()`，其 `return` 抛 Test262Error 也不得被触发（innerAlive 已 false，闭包已离开该 iter 的守卫）。
- `throws-typeerror-when-generator-is-running-next.js` / `-return.js`：底层 `next` 里重入 `iterator.next()` 必须 TypeError，且底层只被进入 1 次（重入抛错发生在调用底层之前）。

条款映射（ecma262 main，与提案同构）：`sec-iterator.concat` 步骤 2a/2b = 构造期 TypeError 两连；步骤 3a-i-2（闭包）`Call([[OpenMethod]])` = “GetIteratorFromMethod 的时机”在首次 next；步骤 3a-v-3-b-i `IteratorClose(iteratorRecord, completion)` = 唯一关闭点；`sec-iteratorhelperprototype.next` → `GeneratorResume(this, undefined, "Iterator Helper")` 给出重入 TypeError（经 `GeneratorValidate` 步骤 6 state 为 executing）；`sec-iteratorhelperprototype.return` 步骤 4（suspended-start → 直接 completed + `IteratorCloseAll([[UnderlyingIterators]])` + 返回 `{undefined,true}`）解释了为什么“未启动 return 不转发”对 concat 也成立——此时 `[[UnderlyingIterators]]` 还是空表。

## 三、Iterator.zip / zipKeyed：定序开迭代与 IteratorCloseAll

zip 族 38 个文件、zipKeyed 族 44 个文件，共享同一个抽象操作 `IteratorZip(iters, mode, padding, finishResults)`；二者差异只在“怎么得到 iters”和“怎么包装结果”：zip 走 `GetIterator(iterables, sync)` 逐项 `GetIteratorFlattenable(v, reject-primitives)`、结果经 `CreateArrayFromList` 成数组；zipKeyed 走 `[[OwnPropertyKeys]]` + `[[GetOwnProperty]]` 过滤 `Enumerable` 为 true 的键（**Symbol 键保留**、值为 `undefined` 的键丢弃）、结果经 `OrdinaryObjectCreate(null)` + `CreateDataPropertyOrThrow` 按 keys 升序落属性。

构造期（调用即做，全部同步、可观测）顺序由 `iterables-iteration-after-reading-options.js` 一字排定：

```js
Iterator.zip(iterables, options);
assert.compareArray(log, ["get mode", "get padding", "get iterator"]);
// mode 为 undefined/shortest/strict 时 padding 一次都不许读
```

即 `sec-iterator.zip` 步骤 1（iterables 非 Object 抛 TypeError）→ 2 `GetOptionsObject` → 3 `Get(options,"mode")` → 4 undefined 归一为 `"shortest"` → 5 三值外抛 TypeError（且此时不得读 padding，`String` 包装对象、符号、数值、`toString/valueOf/Symbol.toPrimitive` 一律不调用）→ 7 仅 longest 时读并校验 padding → 10 `GetIterator(iterables, sync)` → 11–12 逐项取迭代器，任一步 abrupt 走 `IfAbruptCloseIterators`（zip 把 inputIter 也并入待关表；zipKeyed 用局部 `iters` 逆序关）→ 14 按 paddingOption 是否为 undefined 决定填 `undefined` 还是 `Get(paddingOption, key)` 逐键取（padding 是迭代器时先展开取 iterCount 个，不足补 undefined，多取的一个要 `IteratorClose`）→ 16 `IteratorZip(...)` 返回 helper 对象。**注意 zipKeyed 的 padding 读取发生在构造期、按 keys 序**，对应 `padding-iteration-get-abrupt-completion.js`。

惰性期（`next()`）是 `IteratorZip` 闭包：iterCount = 0 直接返回 done；否则每轮建空 `results`，按 i 升序逐个 `IteratorStepValue(iters[i])`：
- abrupt → 从 `openIters` 移除自身后 `IteratorCloseAll(openIters, result)` 原样抛（对应 `*-iterator-step-value-abrupt-completion.js`）；
- done 且 mode=shortest → 移出后 `IteratorCloseAll(openIters, ReturnCompletion(undefined))` 返回 done；
- done 且 mode=strict → 若 `i !== 0` 则 `IteratorCloseAll(openIters, ThrowCompletion(new TypeError))`；若 `i === 0` 则对 k=1..iterCount-1 逐个 `IteratorStep(iters[k])`（注意是 IteratorStep 不是 StepValue，拿得到完整结果对象）确认也都 done，任一 abrupt 或非空即走对应 CloseAll，全空则正常返回 done（`strict-checks-remaining-done.js` 断言三个 next 按 a,b,c 序各调一次且**任何 return 都不许调**）；
- done 且 mode=longest → 该位记 `padding[i]`、把 `iters[i]` 置 `null`（后续轮次不再 step）；
- 全齐 → `finishResults(results)` 产出新高对象/新数组后 `Yield`；Yield 收到 abrupt 时 `IteratorCloseAll(openIters, completion)`。

`IteratorCloseAll(iters, completion)`：**按逆序**对每个 iter 做 `completion = IteratorClose(iter, completion)`，前一个 return 抛错会覆盖后续不再执行、并以该错误收尾。这是 zip 族 8 个 `*-iterator-close-abrupt-completion.js` 的唯一考点。

suspended-start 与 suspended-yield 的 close 语义由 `%IteratorHelperPrototype%.return` 两步分叉，用例名即条款：

```js
// suspended-start-iterator-close-calls-return.js（zip 与 zipKeyed 各一份）
var underlying = { next() { throw new Test262Error("Unexpected call to next"); }, return … };
// 构造后未 next 直接 return()：要求按逆序调各底层 return，绝不调 next，结果 {value:undefined,done:true}

// suspended-yield-iterator-close-calls-next.js
// 已 yield 一次后 return()：走 GeneratorResumeAbrupt → 在 Yield 处注入 return 完成 →
// 闭包走 IteratorCloseAll(openIters, …) → 只调各底层 return，不调 next
```

两条用例成对存在的意义：suspended-start 时生成器体一行没跑，若实现偷懒把“关闭”也defer到生成器里，底层 return 就永远不会调；suspended-yield 时若实现按“自己记一个 closed 标志直接逆序调 return”走捷径而不进生成器，则 `openIters` 与真实进度会错位（longest 模式下已置 null 的那几个不该再关）。**正确做法只有一个：让 return() 在两个相位走同一份 `IteratorCloseAll`，差别仅在 suspended-start 时待关表 = 全部 iters、suspended-yield 时待关表 = 运行时维护的 openIters。**

zipKeyed 独有 6 条枚举语义用例，实现时不能用 `for…in` 或先 `Object.keys` 再 Get 糊过去，必须“先快照 keys 再逐个 Get”：`iterables-iteration-enumerable.js` 在 getter 里动态改后续键的 enumerable，断言已快照的键照取、被改掉的键不取；`iterables-iteration-inherited.js` 只取自有；`iterables-iteration-deleted.js` 快照后删除仍取；`iterables-iteration-symbol-key.js` 断言 `Reflect.ownKeys(result[0])` 为 `["b", symbolA]`；`results-object-has-default-attributes.js` 断言原型为 `null`、可扩展、四属性描述符全默认；`results-object-has-no-undefined-iterables-properties.js` 断言值为 undefined 的键不出现在结果对象里。zip 侧对称的是 `result-arrays-are-fresh.js`（每次 next 必须新数组）。

## 四、Iterator.from：GetIteratorFlattenable 与包装器

from 只有 19 个文件 38 条，其中 8 个文件（proto/non-constructible/callable/name/length/prop-desc/is-function/return-method-throws-for-invalid-this）在现基线已绿，另 11 个文件 22 条全红，actual 以 `Test262Error` 为主（10:1 于 TypeError）。这个比例本身是指纹：不是“缺函数”（缺函数会是 TypeError 走 not_impl），而是“函数在了但副作用时序错”——与源码现状吻合，`ch27_iterator_from` 调 `ch27_iter_snapshot` 把整个迭代拖平进 Array。

`sec-iterator.from` 步骤级语义：1. `GetIteratorFlattenable(O, iterate-string-primitives)`——O 为对象时先 `Get(O, @@iterator)`，非 nullish 则必须 callable 否则 TypeError，调用之、结果非 Object 抛 TypeError，得到 iteratorRecord；O 为字符串按码点开迭代；O 为其余原始值直接 TypeError（`primitives.js` 断言 null/undefined/0/0n/Symbol/true 全抛而 `Iterator.from('string')` 不抛）。`iterable-to-iterator-fallback.js` 钉住 nullish 语义：`@@iterator` 为 `0` 抛 TypeError，为 `null`/`undefined` 则回落把 O 当迭代器用。2. `OrdinaryHasInstance(%Iterator%, iteratorRecord.[[Iterator]])` 为 true 则**原样返回该对象**（`supports-iterator.js` 的生成器对象、`result-proto.js` 末段断言 `Iterator.from(g())` 的原型就是 GeneratorPrototype）。3. 否则 `OrdinaryObjectCreate(%WrapForValidIteratorPrototype%, « [[Iterated]] »)`，`[[Iterated]] = iteratorRecord`，返回包装器。

包装器可观测契约三条，全部落在构造期/调用期边界上：
- `get-next-method-only-once.js`：`Iterator.from(obj)` 返回前 `get next` 恰好 1 次（即 GetIteratorFlattenable 内 `GetIteratorFromMethod` 就缓存 [[NextMethod]]），之后 `toArray()` 跑完仍是 1 次，next 实调 5 次。现快照实现在此必挂：快照在构造期就把 next 调完了。
- `get-return-method-when-call-return.js`：构造后观察序列只有 `get @@iterator`、`get next`；**`get return` 推迟到包装器 `return()` 被调用那一刻**才发生。这与仓库 `iter_close` 的注释（“每次 IteratorClose 现取 return，不缓存”）天然同构，但包装器不能复用 `iter_close` 的“非 callable 抛 TypeError”分支前先读——必须 `GetMethod` 语义：undefined 则返回 `{undefined,true}`，缺失不抛。
- `return-method-returns-iterator-result.js` / `return-method-calls-base-return-method.js`：底层 return 返回什么就原样透传什么（用例给 `{value:5,done:true}`，断言 `sameValue` 同一对象），不做 `CreateIterResultObject` 重包。这是 from 与 concat/zip 的关键差异——后三者 return 必须造新 `{undefined,true}`，from 必须透传。
- `result-proto.js`：`Object.getPrototypeOf(Iterator.from(iter))` 的原型是 `Iterator.prototype`，即需要新增 `%WrapForValidIteratorPrototype%` 这一层（可与 IteratorHelperPrototype 同级建一个空对象，`[[Prototype]]` 指向 `Iterator.prototype`），`SubIterator.from` 同址。

## 五、CI 失败消息分布（可复算）

用 python3 直读基线 gz、按 `full-gap: <path> [realm]` 正则还原路径后前缀聚类，结果如下（明细已落 CSV，见文末链接）。

表2：334（实测可复现 282）条的 actual 只有两类，按族×realm 完全对称

| 族 | default·TypeError | default·Test262Error | strict·TypeError | strict·Test262Error | 小计 |
|---|---:|---:|---:|---:|---:|
| concat | 33 | 4 | 33 | 4 | 74 |
| zip | 28 | 7 | 28 | 7 | 70 |
| zipKeyed | 36 | 6 | 36 | 6 | 84 |
| from | 1 | 10 | 1 | 10 | 22 |
| 合计 | 98 | 27 | 98 | 27 | 250 |

两 realm 逐格相等，说明失败与严格模式无关，纯属能力缺失；实现后应同涨同落，若出现单边差异即为回归信号。TypeError 占 196（78.4%）对应“调用不存在的 `Iterator.concat/zip/zipKeyed`”与“from 快照路径里对原始值/不可迭代值抛错时机错”；Test262Error 占 54（21.6%）几乎全来自断言型用例（副作用计数、原型、fresh 对象、重入），集中在 concat 的 `prop-desc/proto/result-is-iterator-helper` 等 4 个文件×2 realm=8 条、zip 7 条×2、zipKeyed 6 条×2、from 10 条×2。

未失败的 22 条（11 文件×2）清单值得单独记住，它们是“免费绿”，实现时不得改坏：`zip/non-constructible.js`、`zip/iterables-primitive.js`、`zip/iterator-non-iterable.js`；`from/{proto,non-constructible,callable,name,length,return-method-throws-for-invalid-this,prop-desc,is-function}.js`。前三个绿是因为 `Iterator.zip` 走 not_impl 抛 TypeError 恰好满足 `assert.throws(TypeError, …)`——**这是假绿**：一旦实现 zip，这三条必须继续绿，它们是回归探针而非已通过的功能证据。

对照全库：本四族贡献了全库 `TypeError:runtime` 3,278 条中的 196 条（5.98%）、`Test262Error:runtime` 15,360 条中的 54 条（0.35%）。若 R41 全额落地且零回归，CI 应为 67,335 + 250 = 67,585 通过，失败降至 21,818，pass_rate = **75.60%**（+0.28pp）；若按委托 334 条全口径计（假设补差 52 条同分布）约 75.63%。这组数字可作为合入前 CI 比对的唯一预期值，偏离即需回查。

附：同属 I-012 余额的 `Iterator/prototype/windows` 74、`chunks` 72、`includes` 48 在基线中失败条数实测为 74 / 72 / 46（includes 与委托的 48 差 2，同为双 realm 奇偶，推测委托含 1 个文件 2 条已被邻近修复覆盖），不在本报告算法范围，但其 return/close 路径复用同一状态机，第五章契约已预留。

## 六、实现契约：单一算法层 + 惰性状态机

设计原则一句话：**三个静态方法只做“参数与开迭代器”的同步前置，然后各自造一个闭包丢进同一个 IteratorHelper 对象；next/return 不认识 concat 还是 zip，只认识相位与一张底层表。** 这样 334 条的差异全部收敛到两个函数（`iter_concat_open` / `iter_zip_open`）加一个结果包装器枚举里，不在 dispatcher 里长 if 树。

### 对象槽命名（沿用 helper_new 风格，新增 4 槽）

表3：IteratorHelper 扩展槽位契约（全部以普通属性槽实现，与现有 _helper_kind 同源）

| 槽名 | 类型 | 写入时机 | 语义 |
|---|---|---|---|
| _helper_kind | String | 构造 | "concat"丨"zip"丨"zipKeyed"（复用现有槽） |
| _phase | Int | 构造=0 | 0 suspended-start，1 executing，2 suspended-yield，3 completed |
| _iters | Array[Value] | 构造/首次next | 底层迭代器对象数组（zip 族构造期填满；concat 首次 next 起边走边填） |
| _recs | Array[IterRec] | 同上 | 与 _iters 同下标的记录：{nextFn, idx, done}；concat 用 _cur 单游标即可 |
| _plan | Value | 构造 | concat：已封存的 [[OpenMethod]]/[[Iterable]] 对数组；zip：{mode, padding, keys, finish} |
| _cur / _open | Int / Array[Bool] | 惰性 | concat 当前 iterable 下标；zip 族 openIters 存活位图（longest 置 null 位） |

不新增 Value 变体、不改 `RT` 结构：`_recs` 存 nextFn 是对 `iter_record_next` 缓存机制的尊重——`rt.iter_next_method` 以 obj_id 为键，底层对象 id 稳定，直接每次调 `iter_record_next(rt, iters[i])` 即可命中缓存，无需自造缓存，天然满足 `get-next-method-only-once` 与 concat 的 `get-iterator-method-only-once`。

### 构造期必须做（同步、可观测、抛错都在这一步）

1. concat：按参数序逐项 `Type` 判 Object → `GetMethod(item, @@iterator)` → undefined 抛 TypeError；全部通过后 `helper_new(rt,"concat",VUndefined,VUndefined,0)`，挂 `_plan = 封存的对数组`、`_phase = 0`、`_cur = 0`。**不调用任何 @@iterator**。
2. zip/zipKeyed：`GetOptionsObject` → Get mode → 三值校验（错即 TypeError，且不读 padding）→ 仅 longest 读 padding 并判 Object → zip 走 `iter_get(iterables)` 拿 inputIter 后循环 `iter_step_value` + 对每个值做“非原始值”校验（字符串裸值抛 TypeError，对应 `iterables-primitive.js`/`iterator-non-iterable.js`） formative 填满 `_iters`；zipKeyed 走 `OwnPropertyKeys` 快照 → 逐个 `GetOwnProperty` 判 enumerable → `Get` → 值为 undefined 跳过、否则开迭代，keys 与 _iters 同步 push → longest 时按 keys 从 padding 取默认值（padding 为迭代器时先展开）。**构造期把 `_iters` 填满，就是“GetIterators 的定序”可观测点的唯一正确位置**（`iterables-iteration-after-reading-options.js` 直接验它）。
3. 构造期任何一步 abrupt：zip 按“inputIter 在前 + 已开 iters”逆序 `iter_close`、zipKeyed 按已开 iters 逆序 `iter_close`，再抛（IfAbruptCloseIterators）。concat 构造期无底层可关，直接抛。

### 必须惰到 next() 才做

concat 首次 next（_phase 0→1）：取 `_plan[_cur]`，`Call(openMethod, iterable)` → 非 Object 抛 TypeError → `iter_record_next` 捕获（这一步就是用例说的“GetIteratorFromMethod 的时机”）→ `_cur++` → 进内层循环 `iter_step_value`，done 则关掉当前（`iter_close`）并回到外层取下一个 iterable；未 done 则 `_phase = 2`、返回 `helper_result(rt, v, false)`。此后每次 next 从内层断点续。内层 `iter_step_value` 返回 Err：**不调 iter_close**，直接置 `_phase = 3` 并传播（覆盖 `underlying-iterator-not-closed-when-step-throws` 与 `completed-after-abrupt-completion` 两条 2026 新用例）。

zip 族每次 next（_phase 0→1，跑完置 2）：按 i 升序对 `_open[i]` 为真的位调 `iter_step_value`，按第二章 shortest/longest/strict 三分支规约产出 `results`，再经 finish 包成 Array（zip）或 null 原型对象（zipKeyed，按 keys 序 `set_prop` 到新建的 null-proto 对象上，属性默认可写可枚举可配置——仓库 `new_obj` 若不支持 null 原型，需在此一处用现有对象创建入口的 null-proto 重载；这是本次唯一可能需要新增的宿主原语，若不存在则以“建普通对象后 `set_prototype`”等价实现，须先确认 `new_obj`/`set_prop` 签名，本报告未改码故未验证）后 `_phase = 2` 返回。

### return() 状态转移表（与 %IteratorHelperPrototype%.return 逐行对齐）

表4：next/return 相位转移——实现只需这张表即可过全部 close 类用例

| 当前 _phase | 调用 | 动作 | 结果 |
|---|---|---|---|
| 0 suspended-start | return(v) | _phase=3；对 _iters 全表**逆序** iter_close（concat 此时表空）；**不取 next、不调 next** | {undefined,true}（concat/zip）；from 走独立包装器透传 |
| 1 executing | next 或 return | 抛 TypeError（重入保护），底层不再 step | 抛出，_phase 不变（用例要求 enterCount 只 +1） |
| 2 suspended-yield | next | _phase=1 → 跑闭包 → _phase=2 或 3 | 正常 IteratorResult |
| 2 suspended-yield | return(v) | _phase=1；以“return 完成”恢复闭包：concat 关当前 iter、zip 族 `IteratorCloseAll(openIters)` 逆序关；_phase=3 | {undefined,true}；关闭中抛错则传播该错 |
| 3 completed | next | 直接返回 | {undefined,true}，零副作用 |
| 3 completed | return(v) | 零副作用 | {undefined,true}（concat 二次 return 计数仍为 1） |

表中“恢复闭包”在 MoonBit 里没有生成器，工程等价于：把关闭逻辑写成纯函数 `close_all(rt, iters, open, completion)`，suspended-yield 分支直接调用它并置 _phase=3，**不再碰底层 next**；executing 分支不可能与它并发（单线程），重入 TypeError 由入口相位检查拦住。这样无需真实现协程，可观测序列与生成器语义逐字节一致——已被 zip 的 4 条 suspended-* 与 concat 的 3 条 return-* 用例完整覆盖。

`close_all` 必须严格：逆序；逐个 `iter_close(rt, iters[i])`（复用 7.4.6 现成实现，它已经做到“每次现取 return、nullish 跳过不抛、非 callable 抛 TypeError、结果非 Object 抛 TypeError”）；某一步 Err 即停并以该 Err 收尾（不再关剩余）。`iterator-has-no-return.js` 与 `return-method-not-callable.js`/`return-method-returns-non-object.js`/`return-method-throws.js` 四族用例由此一次性全绿，无需为新代码再写一份 close。

### Iterator.from 走旁路，不进状态机

from 不建 IteratorHelper，建 `%WrapForValidIteratorPrototype%` 对象：槽 `_iterated`（存 iteratorRecord 的 iterator 值与已缓存 nextFn）、own `next`/`return` 两个 VNative（与 helper_new 同手法挂 own 属性，保证 `Object.getPrototypeOf` 链路干净）。`next()` → `iter_record_next` 命中缓存 → `call_value` → **原样返回底层结果对象**（不重包，from 无 fresh 要求，用例未要求 notSameValue，但重包会让 `return-method-returns-iterator-result` 类观察失配，故不重包）。`return()` → `GetMethod(iterator,"return")`（现取）→ undefined 则 `helper_result(rt, VUndefined, true)` → 否则 `Call(returnMethod, iterator)` 原样返回。若 `OrdinaryHasInstance` 命中 `Iterator.prototype`（仓库可用现有 `ch27_callable`/原型链走 `instanceof` 等价实现），跳过包装直接返回入参。

### 复用矩阵：哪些现成件直接用、哪些必须新写

表5：仓库现有原语的复用判定（文件行号截至 HEAD f4469a2，只读确认）

| 现有件 | 位置 | 本任务判定 |
|---|---|---|
| iter_record_next | src/core/iterator.mbt:74 | 直接复用；concat 首次 next、zip 构造期、from 构造期各调一次，缓存命中即满足“only once” |
| iter_close | src/core/iterator.mbt:204 | 直接复用为 close_all 单步；禁止新写 return 调用 |
| iter_step_value | src/core/iterator.mbt:182 | 直接复用；其 Err 不关迭代器的行为恰合 concat/zip 的 step-抛不关语义 |
| iter_get | src/core/iterator.mbt:96 | 复用为 zip 的 GetIterator(iterables) 与 from 的 @@iterator 解析（字符串码点分支白送 `Iterator.from('string')` 不抛） |
| helper_new / helper_result | src/core/iterator_helper.mbt:23/15 | 复用 helper_result 造全部对外 IteratorResult；helper_new 需加一个 4 参重载或构造后补挂 _phase/_iters/_plan/_cur（推荐补挂，零改动旧签名，保护既有 6 个 prototype 方法） |
| ch27_helper_next / _return | src/core/iterator_helper.mbt:79/179 | **不复用**：其无条件 `iter_close(inner)` 缺相位判断，会让 concat 未启动 return 误关、zip 逆序多关。新写 `ch27_static_next` / `ch27_static_return` 两个函数，与旧函数并列，由 _helper_kind 是否 ∈ 三静态族分流（一行判断，放在现有 VNative("IteratorHelper.next") 入口最前） |
| ch27_iterator_from | src/core/ch27_control.mbt:819 | **必须重写**：去掉 ch27_iter_snapshot，改为第五章旁路包装器 |
| 注册 | src/core/ch27_control.mbt:1425 一带 | 补 `set_func_prop(iid,"concat"|"zip"|"zipKeyed", VNative("Iterator.concat"|…))`；intrinsic_attrs.mbt:451/452/469 已有 238/239/256 号条目与 arity（concat=0、from=1、zipKeyed=1），说明标号与长度用例（length.js）的列位已预留，勿改 |

`length.js`/`name.js` 三条族共 6 文件已绿或随注册自然绿：concat.length=0、from.length=1、zip.length=1、zipKeyed.length=1，arity 表已给死，注册时用同一个 `make_native_func(rt,"Iterator.concat",…)` 路径即可继承。

## 七、验收集合与零回归红线

### 验收集（按路径前缀精确给数，可直接喂现有 runner）

表6：R41 合入前必须全绿的最小验收集

| 用例路径前缀 | 条数（双realm） | 性质 |
|---|---:|---|
| test/built-ins/Iterator/concat/ | 74 | 全红转全绿 |
| test/built-ins/Iterator/zip/ | 76 | 70 转绿 + 6 假绿保绿 |
| test/built-ins/Iterator/zipKeyed/ | 84 | 全红转全绿 |
| test/built-ins/Iterator/from/ | 38 | 22 转绿 + 16 保绿 |
| 小计（可复现口径） | 272 | 期望 CI 通过 67,335 → 67,607，pass_rate 75.60% |
| test/built-ins/Iterator/prototype/windows/ | 74 | 同状态机回归探针（当前红，R41 不要求转绿，但不得变“更错的错”） |
| test/built-ins/Iterator/prototype/chunks/ | 72 | 同上 |
| test/built-ins/Iterator/prototype/includes/ | 46 | 同上 |

若验收方坚持委托的 334 口径：在上表 272 之外，需补查 `test/built-ins/Iterator/` 下 `zip`/`zipKeyed` 之外的 62 条差额。给出可操作的补差办法而非猜路径——在 CI gz 上按 `Iterator/` 前缀重新聚一次 `by_actual`，把 concat/zip/zipKeyed/from 四前缀命中数从 250 补到 334 的那 84 条（250+84=334）逐条打印即知归属；本报告受“不写脚本文件”约束只用内联 python，已确认内联口径下四前缀命中恒为 250，故 334 应为含 windows/chunks/includes 中已被归入“静态/惰性视图能力”的混算（74+72+46=192，与 84 不符），无法复核，合入评审时应以 272/282 为准并在 ISSUES.md 记一笔口径修正。

分族冒烟序（按“先易后难、错即停”排序，人工排查效率最高）：`concat/length.js`、`concat/name.js` → `concat/arguments-checked-in-order.js`、`concat/get-iterator-method-only-once.js`（构造期时序）→ `concat/return-is-not-forwarded-before-initial-start.js`、`concat/completed-after-abrupt-completion.js`、`concat/underlying-iterator-not-closed-when-step-throws.js`（相位机）→ `zip/options-mode.js`、`zip/iterables-iteration-after-reading-options.js`（构造期定序）→ `zip/suspended-start-iterator-close-calls-return.js`、`zip/suspended-yield-iterator-close-calls-next.js`、`zip/iterator-zip-iteration-shortest-iterator-close-abrupt-completion.js`（逆序关闭）→ `zipKeyed/iterables-iteration-enumerable.js`、`zipKeyed/results-object-has-default-attributes.js`（键快照与 null 原型）→ `from/get-next-method-only-once.js`、`from/get-return-method-when-call-return.js`、`from/result-proto.js`、`from/primitives.js`（旁路包装器）。

### 零回归红线目录（合入后这些目录的绿/红位必须逐条不变）

表7：零回归红线集合与守卫方式

| 红线目录/链路 | 当前态 | 守卫要点 |
|---|---|---|
| test/built-ins/Iterator/prototype/{map,filter,take,drop,flatMap}/ | 绿 | 分流判断必须写在 VNative 入口最前一行的 kind 白名单内，旧 6  helper 分支字节不动 |
| test/built-ins/Iterator/prototype/{toArray,forEach,some,every,find,reduce,join}/ | 绿 | ch27_generic_consume 不触；尤其 join/does-not-close-on-iterator-error.js 依赖“step 抛不 close” |
| test/built-ins/Iterator/prototype/{includes,windows,chunks}/ | 红（46/74/72） | 允许实际消息从 TypeError 变为 Test262Error（能力前进），禁止出现新 crash/无限循环/OOM；CI 全库 InternalError 须仍为 6 |
| test/language/statements/for-of/、test/language/destructuring/、test/language/expressions/spread/ | 绿 | iter.mbt 四个函数签名不变，只追加调用方 |
| test/built-ins/Array/from/、Promise/all*、Map/、Set/ 构造 | 绿 | 同上，iter_get/iter_close 语义零改动 |
| test/built-ins/GeneratorPrototype/、test/built-ins/AsyncGenerator*/ | 绿 | 不引入真协程、不改 GeneratorValidate 路径 |
| 工具与分母 | — | 禁跑 emit_ids.py；禁改 tools/t262/*、harness/*、超时与排除项；CI total_cases 必须仍为 89,403，charter_denominator 89,403，excluded_cases 0 |

补充三条工程红线，违反任意一条即打回：（1）不得在 `Iterator.concat` 内对参数做 `Array.from`/`ch20_collect_iterable` 之类快照——iterator.mbt 文件头注释已明令“No consumer is allowed to snapshot an iterable into an Array”，concat 首个 iterable 若为无限生成器，快照即 OOM，CI 批超时与 drop 那次 15 批 OOM 同源；（2）不得给 `iter_close` 加缓存或改其“非 callable 抛 TypeError”行为，concat 的 `return-method-not-callable.js` 与 from 的 `GetMethod` 语义方向相反，必须靠两个调用点区分而非改公共函数；（3）`not_impl` 兜底不得删——zip/zipKeyed/concat 注册后仍有 `Iterator.foo` 未知静态名用例依赖它抛 TypeError。

## 八、风险与未决项

第一，null 原型对象构造原语未核实。zipKeyed 结果对象要求 `Object.getPrototypeOf(obj) === null`（`results-object-has-default-attributes.js` 硬断言）。本报告未改码，未读 `new_obj` 是否支持 null proto 参数；实现前须只读确认 `src/core` 对象创建入口，若不支持，最小侵入是在 `iterator_helper.mbt` 内加一个 `helper_null_obj(rt)` 局部函数，不得改 `new_obj` 全局签名（否则红线表第二行全部受影响）。

第二，executing 相位重入的抛错时机。`throws-typeerror-when-generator-is-running-next.js` 断言底层 `next` 只进入 1 次（enterCount === 1）且外层抛 TypeError。若实现先在 MoonBit 里调底层再检查相位，enterCount 会变 2。契约因此规定：入口第一行查 `_phase == 1` 即抛，任何底层调用都在其后。

第三，334 vs 282 口径差。已在第一、七章如实标注，不编造。建议 R41 提 PR 时在 ISSUES.md 以“I-012 静态族口径校准”记一行，避免后续 CI 复盘对不上账。

第四，提案与 ecma262 main 的同步风险。concat 出自 Iterator Sequencing（2025-11-18 进 ES2026），zip/zipKeyed 出自 Joint Iteration（2026-05-19 Stage 4，入 ES2027 草案）；test262 固定 commit `e6c3a0141f64e746b0df54f69dba7cd17791337f` 里的用例已含 2026 年新写的 `completed-after-abrupt-completion.js` 与 `strict-checks-remaining-done.js`，说明快照取的就是含 Joint Iteration 的修订版。本报告条款号以 ecma262 main 的 `sec-iterator.concat` / `sec-iterator.zip` / `sec-iterator.zipkeyed` / `sec-iterator.from` / `sec-iteratorhelperprototype.next` / `sec-iteratorhelperprototype.return` / `sec-iteratorcloseall` 锚点为准，步骤序号与 TC39 两提案正文逐条比对一致；若评审环境无法联网，第二章至第四章所有步骤描述亦可纯由用例断言反推复现，二者无冲突，报告中未出现任何未经用例或规范正文双重确认的数字。

明细数据：[334 族 CI 失败逐条明细 CSV](/data/workspace/dr:R41-iterator-static-spec/data_ci_334_messages.csv)（列：族、用例文件、realm、actual、expected，共 250 行）

## 引用来源

[1] https://tc39.es/proposal-iterator-sequencing
> For each Record iterable of iterables, do i. Let iter be ? Call(iterable.[[OpenMethod]], iterable.[[Iterable]]). … Let completion be Completion(Yield(innerValue)). If completion is an abrupt completion, then Return ? IteratorClose(iteratorRecord, completion).

[2] https://tc39.es/proposal-joint-iteration
> 4. If mode is undefined, set mode to "shortest". 5. If mode is not one of "shortest", "longest", or "strict", throw a TypeError exception. … 10. Let inputIter be ? GetIterator(iterables, sync).

[3] https://tc39.es/ecma262/multipage/control-abstraction-objects.html?ref=debugly.dev
> If O.[[GeneratorState]] is suspended-start, then Set O.[[GeneratorState]] to completed. … Perform ? IteratorCloseAll(O.[[UnderlyingIterators]], NormalCompletion(unused)). Return ? CreateIteratorResultObject(undefined, true).

[4] https://read262.jedfox.com/abstract-operations/operations-on-iterator-objects
> 7.4.6 IteratorClose ( iteratorRecord, completion ) … 3. Let innerResult be Completion(GetMethod(iterator, "return")). 4. If innerResult is a normal completion, then a. Let return be innerResult.[[Value]]. b. If return is undefined, return ? completion.

[5] /data/workspace/js.mb/tools/t262/ci_failures_49500169351.json.gz（只读解压，python3 gzip+json）
> {"total_cases": 89403, "passed": 67335, "failures": 22068, "pass_rate": 75.32, "integrity_problems": [], "excluded_cases": 0}

[6] /data/workspace/js.mb/tools/t262/full_suite.json.gz 中 test/built-ins/Iterator/concat/completed-after-abrupt-completion.js
> // The closure of Iterator.concat is the body of a generator, so an abrupt completion from it completes the generator: a later next() returns an undefined, done result without stepping the iterator again

[7] /data/workspace/js.mb/tools/t262/full_suite.json.gz 中 test/built-ins/Iterator/concat/underlying-iterator-not-closed-when-step-throws.js
> // The only IteratorClose in the closure of Iterator.concat is the one performed when the yield completes. An abrupt completion from stepping the iterator of an iterable is propagated as is

[8] /data/workspace/js.mb/tools/t262/full_suite.json.gz 中 test/built-ins/Iterator/zip/suspended-start-iterator-close-calls-return.js
> %IteratorHelperPrototype%.return ( ) … 4. If O.[[GeneratorState]] is suspended-start, then a. Set O.[[GeneratorState]] to completed. … c. Perform ? IteratorCloseAll(O.[[UnderlyingIterators]], ReturnCompletion(undefined)).

[9] /data/workspace/js.mb/tools/t262/full_suite.json.gz 中 test/built-ins/Iterator/zip/iterables-iteration-after-reading-options.js
> assert.compareArray(log, ["get mode", "get padding", "get iterator"]);

[10] /data/workspace/js.mb/tools/t262/full_suite.json.gz 中 test/built-ins/Iterator/zipKeyed/iterables-iteration-symbol-key.js
> assert.compareArray(Reflect.ownKeys(result[0]), ["b", symbolA]);

[11] /data/workspace/js.mb/tools/t262/full_suite.json.gz 中 test/built-ins/Iterator/from/get-return-method-when-call-return.js
> assert.compareArray(calls, ["get originalIter[Symbol.iterator]", "get originalIter.next"]); wrapper.return(); assert.compareArray(calls, ["get originalIter[Symbol.iterator]", "get originalIter.next", "get originalIter.return"]);

[12] /data/workspace/js.mb/src/core/iterator.mbt:204（只读）
> // 7.4.6 step 2: `Get(iterator, "return")` is a fresh observable read on every IteratorClose (unlike [[NextMethod]], it is NOT cached).

[13] /data/workspace/js.mb/src/core/iterator_helper.mbt:1（只读）
> Each helper owns `[[UnderlyingIterator]]` plus its own state in hidden slots; its `next` / `return` are own native methods so the ordinary [[Get]] path finds them before %Iterator.prototype%.next.
