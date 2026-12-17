# R72：把 IteratorStep / GetMethod 的 [[Get]] 通道统一到单一真相源

## 一、长命令期间的问题分析

复核 CI `50101187754` 放后台期间，换主战场到最大的 **I-019（3754 条）**：
- 只读研究对 3754 条按「首个未满足的规范前提」重聚类：async-generator
  `yield*` 委派约 723、class 字段初始化器内 eval/super 约 579、
  早错漏拒约 391、import.defer/module goal 约 183、subclass/super/new.target
  约 195、BigInt 二元约 180、私有名/brand 约 148、函数名与作用域约 129。
  失败文本分布 2681 THROW:Test262Error、387 Error、355 SyntaxError:parse、
  196 TypeError、74 ReferenceError；expected 侧 386 条是「该拒未拒」。
- 实现侧交叉核对推翻了研究里的两处推断：委派 return/throw 的
  `iter_close` / `gen_delegated_throw` / `AbstractClose` 收口**已经存在**
  （`gen_machine.mbt` 的 `gen_unwind`）；`async_await_value` 的
  `run_pending_jobs` 属 CEK/promise 驱动层，本轮不动。
- 真正可整层落地的横切根因是**同一个抽象操作**：少数 IteratorStep /
  GetMethod 消费者仍用 `get_value_prop` 快读，绕过 accessor getter 与其
  abrupt 通道，并重复一次 observable `Get(iterator,"next")`。而
  `iter_step` / `iter_step_value` / `gen_yield_star_next` / `iter_record_next`
  早已统一到 `get_prop_accessor`。全库扫描定位 12 处残余，分布在
  `gen_machine.mbt`、`stmt_comp.mbt`、`ch24_keyed.mbt`、`ch29_es2026.mbt`。

## 二、两层补丁（`r44/r72_patch_yieldstar.py` + `r44/r72_patch_iterget.py`）

1. `gen_next_call` 复用 `iter_record_next` 已捕获的 [[NextMethod]]；
   同步 `KYieldStar` 分支的 IteratorResult `done`/`value` 改走
   `get_prop_accessor` 的 Result 通道。
2. `async_iter_next_value`（for-await-of）、`eval_for_await_comp`
   （GetMethod @@asyncIterator）、`ch24_set_record`（GetSetRecord keys）、
   `ch29_sum_precise`（Math.sumPrecise）同样改走 `iter_record_next` +
   `get_prop_accessor`。

不改任何签名与调用点、不新增 observable Get、不碰 test/harness。
演练副本 `moon check` 0 error / 0 warning。

## 三、命令回来后一起修复

演练副本与主仓库先后跑同一 1252 条合并验收集（`R72_all_ids.json`
= yield* / for-await-of / async-generator / Set.prototype / sumPrecise /
iter-step-err / getiter 全红族）：
- 相对正式 CI `50093614462` 的失败清单，**4 转绿 / 0 绿灯变红 / 0 域外红**；
  4 条全部来自第一层（`star-rhs-iter-nrml-res-done-err.js` 与
  `star-rhs-iter-nrml-res-value-err.js` 的 default/strict）。
- 第二层（for-await-of / GetSetRecord / Math.sumPrecise）**没有额外转绿**，
  但把同一抽象操作的 [[Get]] 通道收口完整，且 0 回归；如实不计收益。
- 主仓库全域验证 `R72_verify_main.log`：`moon test` 2843/2843、
  三门禁全绿、`moon check` 0 warning、9152 条全域对拍
  **0 真实新增回归 / 0 绿灯变红 / 抽样转绿 723/4000**，
  I-002 定向批 1386/3520 未变（补丁不触碰 Temporal）。

这与 R71 的「演练推翻预测」一致：同一抽象操作的完整收口往往先表现为
正确性统一，收益只在恰好被快读掩盖的用例上兑现。12 处 `get_value_prop`
残余已全库清零。

## 四、如实说明

I-002 未全部修复，I-019 也未全部修复；收益以固定 ID 前后差集为准，
预测不是承诺。不缩集、不 xfail、不改 harness、分母 89403 不变。
