# R73：巨量突破——按「生成矩阵 × 抽象操作」一次收口 async 整层

## 一、方法：不再按 ID 逐个打补丁

用 `features` frontmatter 对 15,018 条红做「失败率 × 规模」差集，命中三个
近全红大族：`Symbol.asyncIterator` **540/544 = 99.3%**、`Proxy` 728/924
= 78.8%、`iterator-chunking` 146/164 = 89%。再按文件名×模板目录做矩阵
分析，发现 `Symbol.asyncIterator` 的 540 条里有 **44 个 case 源 × 10 个
模板 = 440 唯一文件**（class expr/decl、async-gen-method、private-method、
async-generator、object method-definition）。这是典型的「单一根因、数百条
同时转绿」形态，优先于分散的 Proxy 728 条。

用完整 harness 单用例调试器（`r44/r73_dbg.py`，注入 `$DONE` 并 dump
`log`）拿真实失败文本，避免 CI 汇总的 `THROW:Test262Error` 掩盖根因。
关键探针结果（修前）：

```
CAUGHT undefined: Expected SameValue(«0», «1»)
LOG=[before yield*, get [Symbol.asyncIterator], call [Symbol.asyncIterator],
     get next, call next]        <- 到 call next 就断了，没有 get next then
```

期望的 log 是 15 项（`get next then (1)` → `call next then (1)` →
`get next done (1)` → `get next value (1)` → …）。定位到三个抽象操作缺口。

## 二、三个一起落地的补丁

1. **Await 的 thenable 吸收**（`r44/r73_patch_await2.py`，`stmt_comp.mbt`
   的 `async_await_value`）：旧实现只认 `Promise` 品牌，用户 thenable
   直接透传，丢了 `Get(thenable,"then")` + resolving-functions 调用。
   改为在引擎的同步 CEK 模型里**内联**执行 NewPromiseResolveThenableJob
   （`ch27_make_resolving_functions` + `call_value`），不排空全局 job 队列。
   *被推翻的 v1*：`ch27_resolve` 会 enqueue thenable job，再
   `run_pending_jobs()` 会从一次 generator resume 内部排空全局队列，
   把 `AsyncGeneratorEnqueue` job 交错进来（`after yield*` 早于
   `call next then (1)`），全域对拍还多出 6 条真实回归；已废弃。
2. **描述符真正换型**（`r44/r73_patch_desc.py`，`ch20_fundamental.mbt`
   的 `ch20_define_prop`）：`define_accessor` 只增不删，accessor→data
   重定义后 `get_prop_accessor` / `ch20_own_desc` 仍看到旧 getter/setter。
   在 data 分支删除 `o.getters/o.setters` 的旧键，accessor 分支对显式
   `get:undefined`/`set:undefined` 删除对应半边。
3. **AsyncGenerator 同步启动**（`r44/r73_patch_agenstart.py`，
   `async_gen.mbt` 的 `agen_enqueue`）：`suspendedStart` 时首次 resume
   内联执行（`gen_next` + `ch27_settle`），后续步骤仍走 job 通道。
   test262 生成模板在 `iter.next()` 后同步断言 `callCount === 1`；
   旧实现把整个 body 推迟到 microtask，导致 `$DONE_OK` 仍被同步
   `assert.sameValue` 打红。这正是 R70/R71 契约里标注的
   「CEK/promise 驱动前置」，本轮以最小改动落地，没有重构驱动。

三个补丁都不改签名与调用点、不新增规范外的 observable Get、不碰
test/harness、零第三方依赖。

## 三、验证

三补丁叠加后的 2964 条目标验收集（`R73_target_final.log`）：
**850 转绿 / 0 绿灯变红 / 0 域外红**，仍红 2110。
按顶层目录：statements/class 224、expressions/class 224、
statements/for-await-of 174、expressions/async-generator 114、
statements/async-generator 57、expressions/object 57。
按 feature：850 条全部带 `async-iteration`，其中 492/540 带
`Symbol.asyncIterator`——与「44 case 源 × 10 模板」矩阵预测一致。

另跑 `r62_final_verify.sh` 全域验证：
`moon fmt --check` / `moon check` 0 warning、`moon test` 2843/2843、
三门禁全绿、9152 条全域对拍 **0 真实新增回归 / 0 绿灯变红 /
抽样转绿 723/4000**。注意：全域对拍是 9152 条固定抽样，不含本轮
850 条目标族，所以它只能证明零回归；收益以目标验收集固定 ID 差集为准。

代表用例 `yield-star-async-next.js` 修复后：完整 harness 调试器输出
`DONE_OK` 且 `LOG` 15 项顺序与规范逐项吻合（`get next then (1)` →
`call next then (1)` → `get next done (1)` → … → `after yield*`）。

## 四、如实说明

I-002 / I-019 均未全部修复；预测不是承诺，收益以固定 ID 前后差集为准。
不缩集、不 xfail、不改 harness、分母 89403 不变；8 类 NEEDS_TZDB /
getTimeZoneTransition / 命名区 DST 仍如实留红。
