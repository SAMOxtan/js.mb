# STATE.md — js.mb 跨轮状态（唯一记忆载体）

> 本文件每轮结束前必须更新并提交。回复中出现的任何关键结论都必须能在此找到。
> 章程依据：tc39/ecma262 main 为唯一语义基准；tc39/test262 main 为一致性基准。
> 上一次更新：2026-12-10；本文件为本轮首次创建（此前缺失，已按 Step 0 初始化）。

## current_stage

`M7-收尾冲 100%（全量 test262 无水分验收）`

P1–P3（11–17 语言语法本体、18–27 内建对象、host 抽离、运行时语义、16.2 模块图）已在
`feat/p1-p3-core-semantics`（HEAD `8c295bc`）完成并推送；18–27 已融合进 `main`
（`e5fe99f`）。当前阶段是在 `feat/full-test262-gap` 上让完整 test262 套件在 CI 上
跑出可逐条复核的成绩，并按章程规则收敛到 100%。**未 DONE。**

## current_branch

`feat/full-test262-gap`

- 远端 HEAD（本轮开始时）：`49aff62`
- 本轮改动：**仍在本地工作树，尚未提交、尚未推送**
- `main` 受保护，只允许 PR + CI 全绿后 squash merge；本分支不合 main。
- `ci-status` 是 `[skip ci]` 报告回写分支，不放代码。

## test262

### 章程口径（唯一验收口径）

上游快照 `e6c3a0141f64e746b0df54f69dba7cd17791337f`（tc39/test262），
**99,014 条展开执行**。章程规则 3 只允许排除 `test/staging`（2,769）与
`test/intl`（intl402，6,842），合计 9,611 条：

| 项 | 条数 | 状态 |
| --- | ---: | --- |
| 章程分母 | **89,403** | = 99,014 − 9,611 |
| `language` | 40,984 | CI 未按此口径执行 |
| `built-ins` | 46,826 | CI 未按此口径执行 |
| `annexB` | 1,376 | CI 未按此口径执行 |
| `harness/` 非用例文件 | 217 | 上游 INTERPRETING.md 规定 harness 不计为测试，见 exclusions |

**CI 结果：暂无符合章程的成绩（passed = null / total = 89,403）。**
不报告百分比，因为分子未由 CI 产出。任何"78.28%""65.89%"都**不是**验收成绩，
只是下述子集参考值。

### 最近一次全量 CI（真实读取）

- CI run `48473793455`（`Full test262 (parallel, whole suite)`，sha `be157d9`）：**failure**
- CI run `48474428282`（`MoonBit CI`，sha `49aff62`）：**cancelled**（第 14 步顺序 25 批超时后主动取消；前 13 步全绿）
- CI run `48473793437`（`MoonBit CI`，sha `be157d9`）：**failure**（P2/S8 gate 的 `core_public_symbols` 资产落后，已由 `49aff62` 修复）

`ci-status:gap/run-48473793455/` 的 25 份真实产物精确重算：

| 项 | 数值 |
| --- | ---: |
| integrity 干净的批次 | 16 / 25 |
| 干净批次实测 | **12,487 passed / 18,950**（= 65.89%），failed 6,463 |
| 被完整性门禁排除 | 9 批 / 10,800 条（batch 8,10,12,14,15,17,18,21,22） |
| 旧报告头条 23,287/29,750 = 78.28% | **判定为伪造成绩**：9 个 OOM/超时批次 `failures=0` 被 `passed = case_count - failures` 算成满分 |

本轮已修 `tools/t262/parallel_gap.py::cmd_aggregate`：带 `integrity_problems` 的批次
从通过率分子分母中排除，新增 `excluded_batches` / `excluded_cases` 并在报告头部标注。
**修复后的 CI 尚未重跑**，所以上表仍是修复前代码的成绩。

### 其它可信基线（口径不同，不可与上面相加）

- 冻结快照 `tools/t262/REPORT.md`：**1437 / 1437**（1436 Script + 1 Module-goal），
  CI run `48474428282` 前 13 步验证通过，89 条 skip 冻结。
- 345 个四元差分变体、56 个模块图语料：CI gate 0 分歧。
- 本地 batch 0 抽样 1200 条：918 passed / 282 failed（上一轮 425 → 282，
  转绿 94 条、新增失败 0，依据 `tools/t262/full_failures.json` 逐条 diff）。
  **本地数字仅作参考，不作为汇报口径（章程规则 1）。**

### 对比上一轮

无符合章程口径的 CI 成绩可比。子集层面：`be157d9` 的六簇根因修复让 batch 0
由 425 → 282 失败；本轮修复 `15.4.4.16-3-14.js` 所在批次的超时根因，
使 9 个 integrity 失败批次具备产出 `Total tests:` 行的条件（待 CI 确认）。

## exclusions

章程规则 3 只允许以下两项，**逐条记录理由**：

1. `test/staging/` — 2,769 条展开执行。未完成提案，不属于一致性范围（章程允许）。
2. `test/intl402/` — 6,842 条展开执行。属 ECMA-402，不在本项目范围（章程允许）；
   引擎无 CLDR 表，按 lumen README 的"feature 关闭要可观测"原则应显式拒绝而非静默降级。
3. `harness/` — 217 条。上游 `INTERPRETING.md` 规定 harness 文件不是测试用例（`_FIXTURE`
   更不能单独执行），属套件结构而非排除用例。

### 违规排除项（必须消除，不是已获批准的排除）

当前 runner 的 tier 分类把下列 **59,653 条**排除在 `engine_exec` 分母之外。
按章程规则 3/5，这些**全部必须计入分母并如实计 failed**，不得因引擎能力缺失而剔除：

| tier | 条数 | 说明 |
| --- | ---: | --- |
| `feature_gate` | 50,691 | `features` 前置条件未满足（`intl402`/`Temporal`/`ShadowRealm` 等部分超出范围，但 `Symbol.iterator`/`tail-call-optimization` 等属语言核心，必须计入） |
| `runner_contract` | 6,701 | `raw` goal、`async`/`$DONE`、`$262` agent API、module fixture 磁盘解析 —— runner 契约缺失，不是引擎"不适用" |
| `out_of_scope`（剩余） | 1,593 | 含 **annexB 1,376**（章程明确不允许排除）与 harness 217 |
| `fixture` | 572 | `_FIXTURE` 支持文件 |
| `engineering` | 96 | 超大资源压力用例 |

**结论：runner 口径与章程冲突，是 P0 阻塞项，不得用 29,750 分母报成绩。**

## backlog

按优先级，规模 S/M/L：

1. **[P0, M] runner 契约改造，使分母符合章程。** 实现 `raw` / `async`+`$DONE` /
   `$262` host API / `includes` 递归 / `features` 过滤 / module fixture 磁盘解析；
   把 `feature_gate`、`runner_contract`、`annexB`、`fixture`、`engineering` 全部
   计入 89,403 分母并如实计 failed。完成条件：CI 输出按章程口径的
   `passed / 89403`，分项给出 language / built-ins / annexB。
2. **[P0, S] 本轮修复的 CI 验收。** 完成条件：`test262-full.yml` 25/25 matrix job
   success、`excluded_batches: 0`、9 个原失败批次各自有 `Total tests: 1201`；
   `ci.yml` 前 13 步与 1437/1437 冻结基线零回归。
3. **[P1, L] 剩余 6,463 条（旧子集口径）按目录聚类批量修复。** 密集区：
   `test/language/statements` 417、`test/built-ins/DataView` 328、
   `Number` 206、`Math` 206、`Promise` 198、`Function` 162、`eval-code` 156、
   `NativeErrors` 88、`arguments-object` 72。
4. **[P1, M] 数值与内存模型：** 任意精度 BigInt（现 Int64）、Date 系统时钟
   （现固定 1700000000000）、TypedArray 真实共享 buffer、WeakRef/FinalizationRegistry
   真实 GC、Atomics/agents。
5. **[P1, M] Proxy / Reflect、迭代器协议、generator/async 栈式协程。**
6. **[P2, S] BigIntLiteral 属性名规范化**（`{1n: x}` 应得键 `"1"`）；
   本轮只修了 NumericLiteral，见 `src/core/parser.mbt::parse_prop_key`。
7. **[P2, M] 宿主护栏完备化：** `src/core/array_like.mbt` 六个 `while k < len`
   循环仍不调用 `tick`（本轮 15.4.4.16-3-14.js 的 21 亿次循环即由此放大），
   需在不改变正常用例行为的前提下接入执行预算。
8. **[P3, M] 性能：** 单文件 ≤800 行拆分、避免 O(n²) 查找、release + TLSF Allocator
   已在 CI 使用，继续减少重复分配。

## blockers

1. **无符合章程的 CI 成绩。** 解除条件：runner 按 backlog#1 改造，CI 产出
   89,403 分母的完整逐条日志。
2. **9 个批次的 OOM / 超时（本轮已定位并本地修复，待 CI 确认）。** 解除条件：
   25/25 matrix success 且 `excluded_batches: 0`。
3. **本轮 9 个改动文件未提交、未推送。** 解除条件：本轮 Step 5/6 完成。
4. **已解除**：`tools/t262/full_manifest.json` 的本地 `--emit-batch` 改写已
   `git checkout --` 还原；gitignored 的 `src/host/full_t262_gap_wbtest.mbt`
   运行时产物已删除，本地已是干净 checkout 形态。
5. **GitHub Actions job 日志下载返回 403**（blob 策略），所以 CI 结果必须靠
   `ci-status` 分支的 `gap/run-*/` 产物与 Job Summary 复核，不能依赖日志 API。
6. **`python3 tools/t262/full_gap.py --verify` 在本地仍报红**：
   `FAIL: not all batches completed: [2, 10, 12, 14, 18, 22]`。这是上一轮
   顺序 CI 留在 `tools/t262/full_failures.json` 的**真实未完成记录**，报红是
   正确信号，按红线 1 不得改资产凑绿。解除条件：本轮 CI 跑完 25 批并由
   workflow 刷新该资产后重跑 `--verify`。常规 push CI 不调用此 gate
   （第 9 步只跑 `--verify-index`），故不阻塞普通构建。
7. **工具链离线安装**：`moon 0.1.20261207` / `moonc v1.0.0-rc2+ca74ebe6d`
   已从 GitHub `chawyehsu/moonbit-binaries` 取并装到 `/data/workspace/.moon`；
   CI 用官方安装器。二者版本一致。

### 本轮 Step 1 / Step 4 本地验证记录（章程规则 1：仅参考，非汇报口径）

- 工具链：`moon 0.1.20261207 (454d7df)` / `moonc v1.0.0-rc2+ca74ebe6d`；
  `moon fmt`（仅 4 个改动 .mbt）/ `moon check` / `moon build` 均 rc=0，0 warning。
- `moon test` 全包：`Total tests: 3148, passed: 2866, failed: 282`，
  耗时 121 s。**282 条全部是 `full-gap:` 已知差距用例；非 gap 的核心/
  回归/冻结快照失败数为 0，`InternalError` 为 0**。项目设计上 gap 用例是
  报告项（`ci.yml` 第 12 步显式 `exit 0`），因此不是"构建失败"，但按章程
  Step 1 字面要求不能宣称 `moon test` 全绿——如实记录。
- 分层探针 C1–C7 + 边界 E1–E6：13/13 通过。
- `-i 775-776`：修复前 rc=124 / 90 s 超时 → 修复后 rc=0 / 15 s。
- 用 CI 同款 `moon test --release -j $(nproc) -p host -f 'full-gap: *'`
  （`MOON_WASM_NEW_ALLOCATOR=1`）：
  | batch | 结果 | 耗时 | crash |
  | --- | --- | ---: | --- |
  | 8 | 1201 / 802 passed / 399 failed | 43 s | 0 |
  | 10 | 1201 / 752 passed / 449 failed | 54 s | 0 |
  | 0 | 1201 / 891 passed / **282 failed** | 111 s | 0 |
  这三个批次在修复前分别是 853 s 超时与 SIGTRAP OOM。
- 门禁：`run.py --verify`、`tools/p2/verify.py`、`tools/module/verify.py`、
  `full_gap.py --verify-index` 全部 rc=0；`full_gap.py --verify` 的剩余红灯见 blockers#6。
- **自制回归已回滚**：`exec_steps` 试点降到 200K / 1M 分别制造 38 / 28 条
  `THROW:InternalError:runtime` 假失败（decodeURI / decodeURIComponent），
  已恢复到有实测依据的 8M，batch 0 回到 282 真实失败 / 0 InternalError。
  850 s 超时的真因是不经 `tick` 的内建循环，与步数上限无关。

## next_actions

1. 完成本轮 Step 4/5：确认 batch 8/10/0 三批本地验证通过 → 还原 manifest →
   `moon fmt && moon check && moon test` 全绿 → 提交并 push 到
   `feat/full-test262-gap` → 读取真实 CI run 结论。
2. 按 backlog#1 起一个独立 PR 改造 runner 契约（一轮一件事，不与本轮混做）。
3. 建立 `docs/` 阶段笔记与 STATE.md 的自动一致性校验，防止数字漂移。

## 本轮任务与完成定义

**本轮唯一任务**（章程 Step 2：一轮只做一个任务）：
修复 `test/built-ins/Array/prototype/every/15.4.4.16-3-14.js` 所在的
batch 8 超时根因，并让 9 个 integrity 失败批次具备产出完整结果的条件。

最小失败用例：`test/built-ins/Array/prototype/every/15.4.4.16-3-14.js`
（分层探针 C1–C7 与边界 E1–E6，见 `docs/M7-full-test262-gap.md`）。

完成条件：单条 `-i 775-776` 不再超时；batch 8/10/0 用
`moon test --release -p host -f 'full-gap: *'` 均输出 `Total tests: 1201`
且无 SIGTRAP / `no Total tests line`；`moon check` 0 warning；CI 读取真实结论。
