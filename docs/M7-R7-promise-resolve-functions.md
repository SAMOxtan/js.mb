# M7-R7 复盘：Promise 解析语义按 ecma262 重写

> 对象：I-009（Promise / 异步运行时）中「27.2.1.3 Promise Resolve Functions /
> 27.2.1.5 NewPromiseCapability / 27.2.4.1 组合器」这一同一根因簇。
> 唯一汇报口径：CI run `48698284251`（R7）与其后的 R7b run。

## 1. 现象

R6c（CI `48683724084`）把 async 用例的 `checkpoint` 从 false 改为 true 后，
35 条 `test/built-ins/Promise/*` 用例由「假通过」变成真实失败：断言以前从未
执行过。R7 Step 1 对账确认这 35 条全部归属已有 I-009，不是已修问题复发；
I-022 pinned 370 条残留 0/370、I-023/I-024 无复发、ORPHANS 0。

固定复现集（35 条，用 `emit_ids.py` 生成，与 CI 同款 harness）：

```
Total tests: 36, passed: 1, failed: 35.
35 × -"THROW:Test262Error:runtime" +"OK"
```

代表用例：

- `test/built-ins/Promise/all/reject-deferred.js`、`reject-immed.js`：
  thenable 的 `then(_, reject)` 从未被调用，Promise.all 直接把 thenable 当值。
- `test/built-ins/Promise/prototype/then/ctor-access-count.js`：
  `constructor` 属性被读 0 次（SpeciesConstructor 缺失）。
- `test/built-ins/Promise/resolve/resolve-self.js`：
  自解析未抛 TypeError。
- `test/built-ins/Promise/race/resolve-prms-cstm-then.js`：
  promise 实例上自定义的 `then` 未被 Invoke 调用。
- `test/built-ins/Promise/prototype/then/rxn-handler-*-invoke-strict.js`：
  严格模式下 reaction handler 的 `this` 是 globalThis 而非 undefined
  （`flags: [async, onlyStrict]` 被 runner 丢掉了 `"use strict"`）。

## 2. 根因（第一性原理：对照 ecma262 main 逐条）

`src/core/ch27_control.mbt` 是 demo 级实现，把规范里的**四个不同抽象操作**
压成了一条内部 reaction 链：

| 规范条款 | 规范要求 | 旧实现 |
| --- | --- | --- |
| 27.2.1.3.2 CreateResolvingFunctions | 自解析 TypeError；`Get(resolution,"then")` abrupt → RejectPromise；`then` 不可调用 → FulfillPromise；否则 `HostEnqueuePromiseJob(NewPromiseResolveThenableJob)`，且每对 resolve/reject 共享一个 `[[AlreadyResolved]]` | `ch27_resolve` 只认原生 Promise 对象，其余一律 `ch27_settle(fulfilled, v)` |
| 27.2.1.5 NewPromiseCapability(C) | `Construct(C, « executor »)`；executor 一次性；resolve/reject 必须 callable | 完全不存在，只有 `ch27_new_pending_promise` 造内部对象 |
| 27.2.4.1 / 27.2.4.2 / 27.2.4.3 / 27.2.4.5 | `GetPromiseResolve(C)` → 每个元素 `Call(promiseResolve, C, « nextValue »)` → **`Invoke(nextPromise, "then", « onFulfilled, onRejected »)`** | `ch27_attach` 把内部 reaction 直接挂到非 Promise 值上，绕过 `C.resolve` 与用户 `then` |
| 27.2.5.4 Promise.prototype.then | `SpeciesConstructor(promise, %Promise%)` → `NewPromiseCapability(C)` → `PerformPromiseThen(..., capability)` | 直接造一个裸 pending promise |
| 27.2.1.4 PromiseResolve(C, x) | 只有 `IsPromise(x)` 且 `x.constructor === C` 时才返回 x | `Promise.resolve` 写成「是 Promise 就原样返回」 |
| 27.2.1.2 HostEnqueuePromiseJob | FIFO 微任务队列 | `run_pending_jobs` 每次 pop 都把数组整体左移，深链是 O(n²) |

另外三处相邻模块的真实规范偏差，在「证明零附带损伤」的本地大批量验证中暴露：

- **NamedEvaluation（15.2.5 / 9.2.10）**：命名函数表达式没有自己的
  immutable name binding，`function self(){ self = 1 }` 在严格模式下抛
  `ReferenceError` 而非 `TypeError`，sloppy 下污染全局。`envrec.mbt` 的
  `consts` 原本只表达「const」，无法表达 `CreateImmutableBinding(n, false)`
  这条「sloppy 静默失败、strict TypeError」的语义。
- **23.1.3.19 / 23.1.3.20 reduce / reduceRight**：缓存 `n = elems.length()`
  后按 `i < n` 直接索引 `elems[i]`；回调把 `arr.length = 2` 后越界读，
  wasm 直接 trap（`15.4.4.21-9-4.js`）。规范要求 `len` 只读一次、每轮
  `HasProperty(O, Pk)`，不存在的索引跳过。
- **22.1.2.2 String.fromCharCode**：缺 `ToUint16`。先走 `to_integer`
  会窄化成 Int32（4294967294 饱和成 2147483647 → 65535 而非 65534），
  且负值/大于 0xFFFF 的码点会传给 `char_of` 触发 wasm trap
  （`S9.7_A2.1.js`）。

## 3. 修复方式

`src/core/ch27_control.mbt` 按规范分层重写（不逐行翻译任何现有实现，
按条款重新组织公开/私有边界）：

- `ch27_resolve` 实现 27.2.1.3.2 完整状态机；
  `PromiseResolvingRecord` 承载共享 `[[AlreadyResolved]]`；
  `ch27_run_thenable_job` 实现 NewPromiseResolveThenableJob 的
  `alreadyResolved` 与 abrupt-call 回退。
- 新增 `ch27_new_promise_capability` / `ch27_promise_resolve` /
  `ch27_species_constructor` / `ch27_cap_direct` / `ch27_cap_settle` /
  `ch27_make_step_fn`，分别对应 27.2.1.5、27.2.1.4、7.3.20、
  IfAbruptRejectPromise、以及组合器每个元素的 `[[AlreadyCalled]]` /
  `[[Index]]` 记录。
- `Promise.all/allSettled/race/any` 统一走 `Invoke(next, "then")`，
  用户覆盖的 `then` 成为可观测行为；`Promise.resolve/reject` 走
  `PromiseResolve` / `NewPromiseCapability`；`then/catch/finally` 走
  SpeciesConstructor + capability。
- `run_pending_jobs` 改用 head 索引 FIFO 排空，不再搬移数组。
- 删除死路径 `ch27_attach`、`ch27_race_step` 与 reaction 的 step 分派。

相邻模块：`interp.mbt`（EFunc 建立 fresh declarative env + immutable
name binding）、`envrec.mbt`（`consts` Bool 升级为「该 immutable binding
是否 strict」）、`ch23_indexed.mbt`（len 一次 + HasProperty 跳过）、
`ch22_text.mbt`（Double 域 ToUint16）、`tools/t262/full_gap.py`
（`onlyStrict` 与 `async` 正交，async goal 也必须注入 `"use strict"`）。

回归测试（MoonBit 白盒，全部新增）：13 条 Promise 规范级用例、
2 条 reduce/reduceRight 截断、4 条命名函数/const、1 条 ToUint16。
**没有修改任何 test262 文件或 harness、没有 skip/xfail、没有缩小分母。**

## 4. 验证（CI 为唯一口径）

R7 CI run `48698284251`（sha `a55b755`，77/77 job success，75/75 batch，
`excluded_batches: 0`、`integrity: []`、measured 89,403 = charter denominator）：

| 项 | R6c `48683724084` | R7 `48698284251` | 变化 |
| --- | ---: | ---: | ---: |
| passed / total | 36,380 / 89,403 | **36,630 / 89,403** | **+250** |
| 通过率 | 40.69% | **40.97%** | +0.28pp |
| failed | 53,023 | **52,773** | −250 |
| 转绿 / 新失败 | — | **252 / 2** | — |
| I-009 余额 | 965 | **738** | −227（229 转绿 + 2 新失败） |
| I-019 余额 | 8,428 | **8,405** | −23（NamedEvaluation 修复） |

分项：language 19,929/40,984、built-ins 15,949/46,826、
annexB 572/1,376、harness 180/217。

252 条转绿全部可归因：229 条 I-009（Promise 解析）、23 条 I-019
（命名函数表达式 name binding）。2 条新失败全部是
`test/built-ins/Promise/create-resolving-functions-{resolve,reject}.js`：
R7 让 `Promise.prototype.then` 的 override 第一次真正执行，暴露出
`CreateResolvingFunctions` 产出的 resolve/reject 应是**匿名内置函数**
（`length === 1`、`name === ""`、不可构造），而 `make_func` 对
native-backed 函数不写这两个属性。按章程 Step 2 登记为 **I-025（open）**，
不是已修问题复发。

R7b 收尾（同根因、同分支，避免多次返工）：`ch27_make_resolving_functions`
补 `length=1` / `name=""`，`NewPromiseCapability` 的 executor 补
`length=2` / `name=""`；新增 2 条白盒回归。验证结果见本文件末节与
`STATE.md` / `ISSUES.md` 的 R7b 终局记录。

## 5. R7b 终局（CI run 48700218848）

R7b（commit `2f003e3`）在同分支补上 `CreateResolvingFunctions` 与
`NewPromiseCapability` executor 的 `[[Length]]` / `name`，新增 2 条
白盒回归。CI run `48700218848`（sha `2f003e3`，77/77 job success，
75/75 batch，`excluded_batches: 0`、`integrity: []`、
measured 89,403 = charter denominator）：

| 项 | R7 `48698284251` | R7b `48700218848` | 变化 |
| --- | ---: | ---: | ---: |
| passed / total | 36,630 / 89,403 | **36,642 / 89,403** | **+12** |
| 通过率 | 40.97% | **40.99%** | +0.02pp |
| failed | 52,773 | **52,761** | −12 |
| 转绿 / 新失败 | — | **12 / 0** | — |
| I-009 余额 | 738 | **726** | −12 |

分项：language 19,929/40,984、built-ins 15,961/46,826、
annexB 572/1,376、harness 180/217。
`close_issue.py` 相对 R7 基线 = **12 转绿 / 0 新失败**；
I-022 pinned 370 残留 0/370，I-023 / I-024 无复发，ORPHANS 0。

12 条转绿全部可归因于 R7b 的内置函数属性修复：
`create-resolving-functions-{resolve,reject}.js [async]`（I-025 的 2 条）、
`exec-args.js`（default/strict）、
`{resolve,reject,executor}-function-property-order.js`（各 default/strict）、
`race/invoke-then.js`（default/strict）。
另 2 条同名 `yield-thenable-create-resolving-functions-*.js` 在 R7
基线即失败（async generator 的 yield 语义，属 I-009 其它根因），
R7b 未让它们变红，零附带损伤。

**I-025 → fixed**；有效基线切换为
`tools/t262/ci_failures_48700218848.json.gz`。逐条详情见
`ISSUES.md`「I-025 逐条详情」，终局结论见 `STATE.md`
「Step 7 终局（R7 系列）」。

## 6. 复盘结论（第一性原理）

- 旧实现的错误不是「少了几个特例」，而是**把 4 个不同的规范抽象操作
  压成一条内部 reaction 链**：一旦按条款重建边界（resolve 函数 /
  capability / PromiseResolve / Invoke），thenable、SpeciesConstructor、
  自定义 `then`、内置函数属性这些看似无关的断言会同时转绿。
- 「假通过」比「失败」更危险：R6 的 runner 契约修复让 35 条断言第一次
  真正执行，R7 的引擎修复让 `Promise.prototype.then` 的 override
  第一次真正执行，两次都暴露了此前不可观测的缺口。每一轮都按章程
  如实计入 failed、登记 ID、CI 复核后再销账，没有从分母里拿掉任何东西。
- 相邻模块的 3 个规范偏差是在**大规模零回归验证**（2,000 条已通过
  抽样 + 全量 async + 965 条 I-009）中暴露的，不是顺手改的；
  修完后再用同一批固定 id 复跑，确认没有新失败。
