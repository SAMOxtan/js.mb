# R17 — I-003 for-await-of / 异步迭代：现象 → 根因 → 修法 → 遗留风险

> 本轮按章程 Step 0→8 执行「还债循环」。CI 口径以
> `test262-full.yml` 的 75/75 batch 全量 run 为准；本地定向批仅作参考。
> 语义依据：tc39/ecma262 main（17th ed / ES2026）。

## 一、现象与选债

Step 0/1 对账基线 `tools/t262/ci_failures_48971164807.json.gz`
（54,669 / 89,403 = 61.15%，34,734 失败）显示：`pick_debt.py` 在
R14/R15 两份清单上唯一点名 **I-003**（n=1,143，purity=100%，
parse 100%，score=1,143）；裸计数第一的 I-019 有 6,085 条但
纯度仅 62.3%，是兜底桶。Step 2 优先级 ① 复发为空、
② blocked 解除为空，故 ③ 选 I-003。

分层普查：1,143 条失败全部是 `THROW:SyntaxError:parse`，
错误集中在 `expected '(' but found 'await'`。这是单一语法根因，
不是 21 个能力域的长尾。

## 二、根因（规范条款）

1. **14.7.5.6~7 ForIn/OfHeadEvaluation (async) / 14.7.5.5
   ForIn/OfBodyEvaluation**：`for await (… of …)` 需要
   `SForAwaitOf` / `SForAwaitAssign` 产生式、GetIterator 走
   `@@asyncIterator`、每轮 IteratorStepValue 后 Await。此前
   `parse_for` 不识别 `await` 修饰符，整族 1,143 条在 parse 期被拒。
   关联：`27.6.1.x` AsyncGenerator 对象、`27.1.2`、
   `25.1.4 CreateAsyncFromSyncIterator`。
2. **13.15.1 AssignmentTargetType / 8.6.3 AssignmentElement**：
   非声明 LHS 必须重解析为 AssignmentPattern 且无剩余 token。
3. **12.7.2 FutureReservedWords / 11.2.2 strict directive**：
   放宽语法后必须同步补 Early Error，否则负例 `$DONOTEVALUATE()`
   会在运行期抛 `Error`，形成「负例假绿转正例回归」。
   这是 R1/R2/R4b/R5 已五次验证的同一条教训。
4. **14.3.1 ExpressionStatement `[lookahead ∉ { …, let [ }]`**
   与 **14.5/14.7 Statement body**：`let [` 歧义只在
   Statement（非 StatementListItem）位判定；`let {}` / `let x = 1`
   经 ASI 后是合法 ExpressionStatement。
5. **7.4.2 IteratorNext step 3 / 7.4.6 IteratorClose step 6 /
   25.1.4.2 AsyncFromSyncIteratorPrototype.throw**：
   委托迭代器 `next()` / `return()` 返回非对象必须 TypeError；
   无 `throw` 方法的同步委托须 IteratorClose 后以 TypeError 拒绝。

## 三、修法（按层，模块边界不变）

- **parser / AST**：`SForAwaitOf` / `SForAwaitAssign`、
  `parse_for` 的 await 分支、`for_await_of_ok` 的
  `spec_for_await_lhs_valid`、`MethodKind` 保留到 AST。
- **求值器 / runtime**：`stmt_comp.mbt::eval_for_await_comp`、
  `async_iter_next_value`、`async_await_value`、`gen_machine.mbt`
  的 `_is_async_generator` brand、`yield*` 改走 `iter_get`。
- **静态层**：`spec_check.mbt` 新增 `spec_assignment_element`、
  `spec_for_await_lhs_valid`、`spec_await_target_ok`、
  `spec_init_strict_reserved` + `spec_strict_stack` /
  `spec_yield_stack`（[Yield] 上下文隔离）、
  `spec_expr_body_yield_flags`；`parser.mbt` 新增
  `parse_stmt_body`，把 14.3.1 的 `let [` lookahead 精确限定到
  if/while/do/for/with/label 的单语句 body 位。
- **生成器层**：`gen_machine.mbt::gen_next_call` 补 7.4.2 的
  IteratorResult 类型断言；`gen_unwind` 把 `KYieldStar` 作为
  unwind barrier，实现 7.4.6 IteratorClose 与 25.1.4.2 的
  同步委托 throw fallback。
- **方法论工具**：`tools/t262/triage.py`（`--static` 2.4 s 扫
  34,734 条、`--messages` 分层、`--neg-watch` 改动前预测负例回归）、
  `tools/t262/pick_debt.py`（把 ③ 「同一根因」变成可计算判据
  `n × purity`）。此前 11 次 1,143 条全批里有 4 轮增量 0，
  根因是「拿全批当探针」；改成分诊优先后不再重复。

## 四、CI 复核与销账

| run | sha | passed | failed | 说明 |
| --- | --- | ---: | ---: | --- |
| 48971164807 | 32e2e57 | 54,669 | 34,734 | R15 基线 |
| 49005754976 | 6da6337 | 57,543 | 31,860 | I-003 主体 + 8 条回归 |
| 49011567139 | fccc1ea | 57,449 | 31,954 | 清 8 条回归，但带出 121 条 parse 回归 |
| **49014495581** | **dac810b** | **57,570** | **31,833** | **终局** |

终局：`close_issue.py 48971164807 49014495581` =
**2,901 转绿 / 0 新失败**；75/75 batch、
`excluded_batches: 0`、`integrity: []`、
`charter_denominator == charter_measured == 89,403`、
`issue_map.py` ORPHANS 0。允许排除仅 staging 2,769 +
intl402 6,842。

三次中间态的回归全部按 Step 2 优先级 ① 就地修复后归零：
8 条（strict Initializer 的 yield、`let [` body lookahead、
yield* 迭代器协议）、121 条（module top-level `await` 被
误判为 FutureReservedWord、108 条 `let/dstr` 声明被过宽的
lookahead 拒绝）。修复均以规范条款为单位，不按用例名硬编码；
`triage.py --neg-watch` 的 53 条负例白名单与 955 条相邻正例簇
定向批 `956/956`、148 条合并批 `149/149`、12,000 条基线
零回归用于改动前后预测与复验。

**I-003 未销账**：终局 `still = 231`（206 条异步微任务时序 +
24 条 parse 早错 + 1 条横切语法），仍为 open。按章程
「未经 CI 复核且 still 归零不得销账」，不虚报 fixed。

## 五、遗留风险

1. 剩余 231 条已是多根因长尾，`pick_debt.py` 显示无 purity ≥0.9
   的桶，③ 为空；需按 ④ 或新方向分析选债。
2. `neg-watch` 的 `let-array-with-newline.js` 已在本轮由
   `parse_stmt_body` 精确修掉；但 `let [` 的 ASI/换行组合仍属
   横切语法层，任何放宽都必须先跑 `--neg-watch`。
3. 异步迭代器的微任务时序仍是「同步排空」近似，未按
   9.5 Jobs / 27.2.1.2 真正让出执行权；`AsyncFromSyncIterator`
   没有独立对象，靠 CEK 帧的 fallback 模拟。修这一层会动
   全引擎任务调度，需单独一轮并配 12,000 条零回归门禁。
4. `IteratorClose` 的 Await 时序、`CopyDataProperties` 枚举顺序、
   `AsyncGenerator` 的 `return`/`throw` 队列化尚未按 27.6.1.x
   完全建模。
5. `parser.mbt` 3,907 行、`interp.mbt` 2,373 行仍超章程
   「单文件约 800 行」的整洁目标，属既有架构债，本轮未顺手重构。
