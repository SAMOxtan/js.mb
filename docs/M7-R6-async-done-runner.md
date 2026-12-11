# R6 复盘：test262 `flags: [async]` 的 `$DONE` runner 完成契约

## 现象

R5c 有效基线 `ci_failures_48611846024.json.gz`（36,110 passed /
53,293 failed）里，5,568 条 `flags: [async]` 用例中 **5,442 条失败**，
其中 768 条是 `THROW:ReferenceError:runtime`（`$DONE` 未定义）。
更隐蔽的是：126 条「通过」的 async 用例里有 43 条是**假通过**——
它们的 `.then` / `async body` 断言根本没执行过。

复现（精确到 test262 文件）：

- `test/harness/asyncHelpers-asyncTest-returns-undefined.js`
- `test/harness/asyncHelpers-asyncTest-then-resolves.js`
- `test/harness/asyncHelpers-throwsAsync-*.js`（17 条）
- `test/built-ins/Promise/all/S25.4.4.1_A2.2_T1.js`
- `test/built-ins/Promise/prototype/catch/S25.4.5.1_A3.1_T1.js`
- `test/language/module-code/top-level-await/await-awaits-thenables.js`

## 根因（规范依据）

test262 `INTERPRETING.md` 的 async 完成协议、ECMA-262 9.5 Jobs /
27.2.1.2 PromiseJobs：

1. **`$DONE` 是 runner 注入的全局**，test262 源文件从不定义它。
   `asyncHelpers.js` 的 `asyncTest()` 第一行就检查
   `Object.prototype.hasOwnProperty.call(globalThis, "$DONE")`。
   本仓库 `full_gap.py:full_harness()` 只拼了
   `sta.js + assert.js`，缺这一层 → 所有 async 用例
   ReferenceError 或 `asyncTest called without async flag`。
2. **微任务从未排空**。`host.mbt:eval_t262` 用
   `@jsmb.evaluate(src, false)`，checkpoint=false；异步断言只有在
   Promise job queue 排空后才会运行。`run_pending_jobs` 机制在 core
   里是完整的（`ch27_control.mbt`），但 host 的观测策略没接上。

两层缺失叠加：async 用例既无法 settle，又无法被观测。
`full_gap.py` 文件头其实已经把 `async $DONE` 列为
「unimplemented runner capability … produces a real failing
assertion in CI — charter rule 5」，只是从未实现。

## 修法（三次迭代，每次都有 CI 复核）

| 提交 | 内容 | CI | 结果 |
| --- | --- | --- | --- |
| `c15ba4d` R6 | shim 注入共享 harness + `eval_t262_async`（checkpoint=true、按 settle 标记判定） | `48681249162` | 36,346 / 40.65%，281 转绿 / 45 新失败 |
| `8d3c50e` R6b | 清 10 条真 regression：harness 分流、module+async 保持 Module goal | `48682457078` | 36,338 / 40.65%，263 转绿 / 35 新失败 |
| `14dcb49` R6c | 按用例自身 `flags: [async]` 而非 capability 标签分流 | `48683724084` | **36,380 / 40.69%，305 转绿 / 35 新失败** |

### R6b 修掉的两类真 regression

- 2 条 `test/harness/asyncHelpers-asyncTest-without-async-flag.js`
  明确断言 `!Object.hasOwn(globalThis, "$DONE")`（**没有** async
  flag 时 `$DONE` 不应存在）。R6 把 shim 注入共享 harness，
  破坏了这条自检。→ 改成分流：只有 async 用例用含 shim 的
  `full_t262_harness_async()`。
- 8 条 `flags: [module, async]` top-level-await 用例被 R6 误路由到
  `eval_t262_async`（**Script goal**）。top-level `await` 与
  Module ParseGoal 只在 `eval_t262_module` 下合法。→ module 一律
  走 `eval_t262_module`，只是按 async 与否选择 harness。

### R6c 的关键教训（第七/八次）

`capability` 是**聚类标签**，不是权威信号：
`test/harness/asyncHelpers-*.js` 有 `flags: [async]` 却被标成
`harness-selftest`；`import-defer-of-missing-module-fails.js` 是
`flags: [async, module]` 却被标成 `module-fixture`。R6b 用
`capability == "async-DONE"` 分流，误伤 18 条真转绿。
最终改为 `emit_batch()` 解析每条用例**自己的 frontmatter flags**，
一次算出 `async_ids`，再按 ParseGoal 选观测器：

```
mode == module      -> eval_t262_module + (async ? async : plain) harness
async + Script goal -> eval_t262_async  + async harness
non-async           -> eval_t262        + plain harness
```

`full_t262_harness_async()` 只在 batch 确实含 async 用例时才生成，
避免未使用函数触发 MoonBit 的 0-warning 门禁。

### 观测器 `eval_t262_async` 的判定顺序

1. parse-phase throw → 原样 `THROW:<name>:parse`（async negative
   模板必须保留 SyntaxError 期望）；
2. `__T262_DONE_MULTIPLE__` / `__T262_DONE_FAIL__` → 真失败；
3. 同步 runtime throw → 真失败（即使 `$DONE()` 也跑过）；
4. 恰好一次 `__T262_DONE_PASS__` 且 normal → `OK`；
5. 从未 settle → 真失败，**绝不静默丢弃或移出分母**。

标记走 `console.log` → `EvalOutcome.output`，零 FFI、零 core 改动。
`tools/t262/verify_async_shim.py` 门禁保证 full_gap.py 的 shim 与
`src/host/host_wbtest.mbt` 的回归常量字节一致。

## 35 条 newly failed 不是 regression

`close_issue.py ci_failures_48611846024.json.gz
ci_failures_48683724084.json.gz` 显示 35 条新失败，**全部**是
`test/built-ins/Promise/*`（`prototype/then` 11 条、`all`、
`race`、`resolve`、`any`、`allSettled`），全部归已有 I-009。

它们的共同点是：R5c 基线里 `checkpoint=false` 导致 `.then` 回调
从未运行，脚本同步完成 → `eval_t262` 返回 OK（**假通过**）。
R6 排空微任务后，引擎的 thenable assimilation /
NewPromiseCapability 语义错误暴露出来，走到 `$DONE(err)` 分支。
按章程「无水分规则」第 5 条，能力缺失必须如实计入 failed；
它们**不是已修问题复发**，不属 Step 2 优先级 ①，已归属 I-009，
ORPHANS 0。换句话说 R5c 的 36,110 里含 35 条水分，R6 的
36,380 更硬。

## 验证

- CI `48683724084`：75/75 batch、77/77 jobs success，
  measured = charter denominator = 89,403，`excluded_batches: 0`、
  `integrity: []`；**36,380 / 89,403 = 40.69%**。
- 分项（charter_by_area）：language 19,906/40,984、
  built-ins 15,722/46,826、annexB 572/1,376、harness 180/217。
- 本地：`moon fmt/check/build` rc=0、0 warning；干净
  `moon test` **2101/2101**；六门禁 + shim 门禁全绿；
  `conformance snapshot 16 fields OK`。
- 固定 id 复验：28 条 R6/R6b 边界 26 passed（3 条残余在 R5c
  基线即失败）；126 条已通过 async id 92 稳定 + 35 正确暴露；
  120 条分层 async 12 条真转绿；10 条协议回归用例 17/17。
- I-022 pinned 370 残留 0/370，I-023 无复发。

## 遗留风险

1. **I-009 的 35 条真实失败**（thenable / NewPromiseCapability /
   SpeciesConstructor 语义）是 R7 首选，完成条件是相对本轮
   `newly failed` 归零且 I-009 still 明显下降。
2. `$DONE(err)` 统一映射成 `THROW:Test262Error:runtime`，未区分
   原始构造器；async 用例期望均为 `OK`，不影响判定，但将来若有
   `expected` 为特定 throw 的 async 用例需细化。
3. module+async 仍走 `eval_t262_module`（evaluate_module_graph
   的 checkpoint=false），top-level-await 的微任务顺序未被新观测
   覆盖，属 I-006 遗留。
4. 其它 runner 契约缺口仍在：`$262` host API（createRealm /
   IsHTMLDDA / detachArrayBuffer / agent）、`raw` goal、
   module fixture registry、feature detection。
5. 「未 settle 即失败」对极少数故意不调用 `$DONE` 的 async 用例
   可能过严；当前 5,568 条 async 用例期望全为 OK，实测无误伤。

## 账本

- **I-024 → fixed**（本轮 Step 1 登记、Step 2 选中、Step 7 销账；
  历史 R2/R3 的 I-022/I-023 同一模式）。fixed 2 → 3。
- 21 个静态聚类 open 仍 21，余额 53,293 → **53,023**（-270）。
  R1–R6 连续 6 轮 open=21，根因是它们都是完整能力域；调整后的
  策略是把横切前置依赖拆成可独立精确验证的子问题。
- 有效基线切换为 `tools/t262/ci_failures_48683724084.json.gz`。
  `48681249162` / `48682457078` 仅作中间态诊断。
- 未标 DONE、未合 main。
