# M7 · R41：Iterator 静态方法惰性层（concat / zip / zipKeyed / from）

> 唯一有效 CI 口径：`49526364457`（`90aaa83`）= **67,597 / 89,403 = 75.61%**。
> 章程依据：tc39/ecma262 main 为唯一语义基准，tc39/test262 main
> （`e6c3a0141f64e746b0df54f69dba7cd17791337f`）为一致性基准。
> 只读研究：`RESEARCH-R41-iterator-static-spec.md`（用例语义与消息分布）、
> `RESEARCH-R41-lumen-iterator.md`（lumen 惰性设计思路对照）。

## 1. 口径对账（先解决一个坑）

上轮 `next_actions` 写的「静态方法族 334 条」不是文件数，也不是精确
目录前缀可复现的条数。用 `full_suite.json.gz` + `full_index.json.gz`
逐目录核对，四族源码文件数 40/38/44/19 = 141，按 default+strict
双 realm 展开为 80/76/88/38 = **282 条**，全部属于 `engine_exec`：

| 目录前缀 | 文件 | CI 条数 | 基线红 |
| --- | ---: | ---: | ---: |
| `test/built-ins/Iterator/concat/` | 40 | 80 | 74 |
| `test/built-ins/Iterator/zip/` | 38 | 76 | 70 |
| `test/built-ins/Iterator/zipKeyed/` | 44 | 88 | 84 |
| `test/built-ins/Iterator/from/` | 19 | 38 | 22 |
| 合计 | 141 | 282 | 250 |

委托给的 334 与 282 相差 52，公开数据无法用任何单一目录聚类复现，
本报告不采信、不摊薄分母；验收集按可复现的 **282 条**给。
基线 250 条红的 actual 只有两类、双 realm 逐格对称：
`THROW:TypeError:runtime` 196（78.4%）、`THROW:Test262Error:runtime` 54。
指纹说明「不是跑歪了，是能力缺失 / 副作用时序错」：
`concat/zip/zipKeyed` 三个静态名未注册走 `not_impl`，
`Iterator.from` 走 `ch27_iter_snapshot` 急切快照撞上惰性断言。
另有 32 条「免费绿」（含 3 条 `not_impl` 假绿）必须保绿，
它们是回归探针而非功能证据。

## 2. 规范穿透（条款级结论）

**构造期同步做、惰到 `next()` 才做的分界**是全部考点的轴。

`sec-iterator.concat`：构造期只校验参数（Type(item) ≠ Object 抛
TypeError、`? GetMethod(item, @@iterator)` 得 undefined 抛 TypeError），
封存 `Record{[[OpenMethod]], [[Iterable]]}`，**绝不调用 @@iterator**。
首次 `next()` 才 `Call([[OpenMethod]])` → `GetIteratorDirect`（此刻才
`Get(iter,"next")`）→ `IteratorStepValue` 循环 → `Yield(value)`。
IteratorClose 在此只有一处入口（Yield abrupt）：底层 step 抛错
**不关**底层、`completed-after-abrupt-completion.js` 要求生成器完成
而非抛出；`iterator-has-no-return.js` 与
`return-is-not-forwarded-after-exhaustion.js` 钉住 close 短路；
`throws-typeerror-when-generator-is-running-{next,return}.js` 钉住重入。

`sec-iterator.zip` / `sec-iterator.zipkeyed`：步骤 1 的 iterables
对象守卫在 **GetOptionsObject 之前**（`iterables-primitive.js` 用抛错的
`mode` getter 检测顺序）；options 的 `null` 是 TypeError，仅 `undefined`
归一；mode 三值外抛 TypeError 且不得读 padding；仅 longest 读 padding
且必须是对象。`iterables-iteration-after-reading-options.js` 排定
`["get mode","get padding","get iterator"]`。zip 走
`GetIterator(iterables, sync)` + 逐项 `GetIteratorFlattenable(v,
reject-primitives)`；zipKeyed 走 `[[OwnPropertyKeys]]` 快照 → 逐个
`[[GetOwnProperty]]` 判 enumerable（**Proxy 走
getOwnPropertyDescriptor trap**）→ `[[Get]]` → 值为 undefined 的键丢弃
→ Symbol 键保留。`IteratorZip` 闭包每轮按 i 升序 StepValue，
shortest / strict / longest 三分支 + `IteratorCloseAll` **逆序**；
`%IteratorHelperPrototype%.return` 在 suspended-start 关全部 iters、
suspended-yield 关 openIters，两者共用同一份 close 逻辑。

`sec-iterator.from`：`GetIteratorFlattenable(O, iterate-string-primitives)`
→ `OrdinaryHasInstance(%Iterator%, it)` 为真则原样返回 → 否则造
`%WrapForValidIteratorPrototype%` 包装器。三条可观测契约：
`get next` 构造期恰好 1 次（`iter_record_next` 缓存）、`get return`
推迟到 `return()` 那一刻、底层 return 结果**原样透传**（不重包
`CreateIterResultObject`）。这与 concat/zip 造新 `{undefined,true}`
恰好相反。

## 3. 实现层：单一算法层 + 惰性状态机

新增 `src/core/ch27_iterator_static.mbt`，不引入第二套执行机器：
生成器闭包的可观测状态放在一个 `IteratorHelper` 形态对象的隐藏槽里。

- `_skind` = `concat` | `zip` | `zipKeyed` | `wrap` | `""`（legacy）
- `_phase` = 0 suspended-start / 1 executing / 2 suspended-yield / 3 completed
- `_iters` 只存底层 IteratorRecord 对象，**不存值**（lumen 纪律：
  `GenState` 四态一一映射，不写协程、不逐行翻译）
- `_plan` / `_open` / `_pad` / `_keys` / `_cur` / `_active` / `_mode`

`next`/`return` 是 `%IteratorHelperPrototype%` 上的 own native，
由 `ch27_static_next` / `ch27_static_return` 做相位校验与一次恢复；
底层迭代器**只**经 `iter_step_value`（7.4.2，Err 不关）与
`iter_close`（7.4.6，每次现取 return，不缓存）驱动，
复用 R39 落地的 `iter_record_next`（7.4.1 [[NextMethod]] 一次捕获）。
`st_close_all` 实现 IteratorCloseAll 的逆序 + completion 累积；
`st_zip_step` 一张状态转移表覆盖 shortest/strict/longest 与
close 类最硬断言；`st_concat_step` 只在 Yield abrupt 处 close；
`st_wrap_next` / `st_wrap_return` 走 from 旁路，透传底层结果。

**关键否定项**：不能复用既有 `ch27_helper_next/_return`（缺相位判断，
会让未启动 return 误关、zip 多关），故并列新写静态层；
`ch27_iterator_from` 的 `ch27_iter_snapshot` 急切快照整条路径删除。

### 连带补齐的四层缺口（不是额外范围蠕变，是同一语义层的前提）

1. **23.1.2.1 Array.from 迭代器路径**：原 `c23_to_list` 是纯
   array-like 长度投影，导致 `Array.from(Iterator.from(...))` 全空。
   新增 `ch23_from_items` 走 `GetMethod(@@iterator)` →
   `GetIteratorFromMethod` → 逐元素 `IteratorStepValue`，且
   **mapfn 在每个元素上即时调用**（`iter-map-fn-err.js` 的无限迭代器
   必须在首个映射错误处 IteratorClose 并停止，曾一度 OOM）。
2. **10.5.8.1 Proxy [[Get]]**：在 10.1.8 边界接入 handler `get` trap，
   参数 `(target, P, Receiver)`；absent trap 回落到 target 的 ordinary
   [[Get]]。这是 zip/padding 用例里 Proxy 日志与
   `get-iterator-flattenable-abrupt-completion` 的前提。
3. **`%IteratorHelperPrototype%` 统一**：`st_helper_proto` 建一个
   Realm 级原型对象（`[[Prototype]]` = %Iterator.prototype%），
   `helper_new` 与静态层共用；`result-is-iterator-helper.js` /
   `result-is-iterator.js` 要求的原型恒等与
   `@@toStringTag = "Iterator Helper"` 由此成立。
4. **String primitive 的 GetMethod 边界**：`st_string_iterator_method`
   在 %String.prototype% 上取 @@iterator 并**以 primitive 作 `this`**
   调用 getter（`iterable-primitives.js` 断言 `typeof this === "string"`）；
   boxed String 在原型方法被删时按码点回落。

### 调试过程中定位并修正的四个真实语义错误

- `st_zip_step` 在 longest 模式下所有底层都 done 后仍继续 yield
  一行 padding → `iterator-zip-iteration.js` OOM（JS heap 耗尽）。
  修法：本轮最后一个 open 位关闭后直接返回 `ReturnCompletion`。
- strict 模式全部一致 done 时误跑 `IteratorCloseAll`，多出
  `call third return` / `call second return`。修法：仅长度不一致才 close。
- `st_close_all` 先前让每个 close 错误互相覆盖；正确语义是
  **逆序第一个** close 错误胜出（THROW completion 抑制后续新错误）。
- `ch27_static_return` 相位：suspended-start 先置 completed 再
  IteratorCloseAll（close hook 内嵌 `return()` 必须是 no-op），
  suspended-yield 先置 executing 再关闭。

## 4. 本地验证

| 项目 | 结果 |
| --- | --- |
| 282 条定向验收集 | 194 转绿 / 56 仍红 / **0 原绿变红** / 0 新增失败 |
| 6,400 条全域对拍（4 × 1,600 分层） | **0 真实新增回归**，283 抽样转绿，0 绿灯哨兵变红 |
| `moon fmt --check` / `moon check` | 0 / 0 warning |
| `moon test` | 2843 / 2843 |
| 三门禁（charter / p2 / async_shim） | 全绿 |

本地 56 条红与 CI 实测 56 条**逐条一致**（0 本地红但 CI 绿、
0 CI 红但本地绿），说明分层 runner 与 CI 口径同构。

## 5. CI 终局（run `49526364457`）

**67,597 / 89,403 = 75.61%**，249/249 批、`integrity: []`、
`excluded_batches: 0`、`charter_denominator == charter_measured`、
ORPHANS 0、wall 646.6 s（138.3 cases/s，10.5× 基线）。
分项：language 13,856/20,428、built-ins 28,072/42,593、
annexB 663/1,376、harness 168/168。

相对 `ci_failures_49500169351.json.gz`（R39 终局 75.32%）：
**262 转绿 / 0 新失败**，19 个静态 ID 的 `new` 列全 0。
按 ID：I-012 −198、I-016 −38、I-010 −20、I-004 −4、I-002 −2。
282 验收集内贡献 194 条，另 68 条来自 Array.from 迭代器路径、
Proxy [[Get]]、%IteratorHelperPrototype% 统一等连带面。
研究报告预测 67,585（75.60%），实际 67,597，多出的 12 条即
连带面收益，方向一致、无意外。

当前余额：I-019 4,259、I-016 3,648、I-002 3,294、I-008 2,896、
I-012 439、I-004 738、I-006 828、I-007 624、I-013 670、
I-017 702、I-015 620、I-011 576、I-009 566、I-018 509、
I-010 433、I-005 414、I-021 326、I-003 220、I-014 44。
本轮无 ID 转 fixed；open **20** / fixed **6** / blocked **0**；
75.61% ≠ 100%，**阶段未完结，不可合并主分支**。

## 6. 剩余 56 条与下轮

56 条红集中在：zip / zipKeyed 的 Proxy `[[Get]]` 与
`[[GetOwnProperty]]` 可观测序列（引擎的字符串化路径仍额外读
`Symbol.toPrimitive` / `valueOf` / `toString` /
`Symbol.toStringTag`）、padding 迭代器 close 的 completion 传播、
zipKeyed Symbol 键编码、`%WrapForValidIteratorPrototype%` 的
`result-proto` / `return` 透传、concat 的 helper 原型恒等。
它们是**同一个根因族的不同侧面**：内建算法里的 `ToString` /
`assert._toString` 会在 Proxy 上产生额外可观测 Get，
且 from 包装器的原型链尚未与
`Object.getPrototypeOf(Iterator.from([]).drop(0))` 对齐。

下轮优先级：① 把 harness `assert._toString` 与内建 ToString
的 Proxy 读序列收敛到 spec 的单一路径（预计一次清掉大半 56 条）；
② `%WrapForValidIteratorPrototype%` 作为 Realm 级唯一原型；
③ 之后回到 I-008（2,896）B1/B2 Data Block 块表 + witness 入口。
