# M7 阶段笔记：全量 test262 的可信测量与超时根因

日期：2026-12-10 · 分支：`feat/full-test262-gap` · 阶段：M7 收尾冲 100%

## 1. 问题现象

CI run `48473793455`（`Full test262 (parallel, whole suite)`，sha `be157d9`）
报 **failure**。25 个 matrix job 中 9 个失败：

- batch 10 / 12 / 14：`ci-status:gap/run-48473793455/batch-N.json` 的
  `integrity_problems` = `run aborted: SIGTRAP, Fatal JavaScript out of memory,
  Active test at executable exit, signal:` + `no Total tests line`。
- batch 8 / 15 / 17 / 18 / 21 / 22：`elapsed_seconds ≈ 853`，
  `integrity_problems` = `no Total tests line (run did not finish)`，即超时。

同时 `FULL_PARALLEL_REPORT.md` 头条写 `23,287/29,750 passed (78.28%)`，
但这 9 个批次的 `failures=0` 被 `passed = case_count - failures` 算成
1200/1200 满分——**伪造成绩**。精确重算：16 个干净批次 12,487/18,950
(=65.89%)，9 批 10,800 条应被排除。

另一次 CI run `48474428282` 的第 14 步（顺序 25 批）跑满 300 分钟后被取消。

## 2. 根因（四层，不是九个功能缺失）

### 2.1 数字属性名被解析成空串 —— 本轮定位的最终真凶

`src/lexer/views.mbt::token_text` 中 `Num(_) => ""`：数字 token 只把解析后的
数值存在 `Token.Num(Double)`，`text` 字段为空。
`src/core/parser.mbt::parse_prop_key` 对 `num` token 直接取 `text(p, 0)`，
于是 `{0: 9}` 生成的属性键是 `""` 而不是 `"0"`。

分层探针（本轮实测，修复前）：

| 探针 | 结果 | 应为 |
| --- | --- | --- |
| `0 in {0:9,length:'Infinity'}` | `false` | `true` |
| `o[0]` | `undefined` | `9` |
| `Object.keys(o)` | `,length` | `0,length` |

规范依据：**12.2.6 PropertyDefinition / 7.1.19 ToPropertyKey** —— PropertyName
为 NumericLiteral 时，属性键是 `ToString(MV)`，即 `Number::toString` 的规范
形式（`{0x10:1}` → `"16"`，`{1e3:1}` → `"1000"`，`{1.5:1}` → `"1.5"`），
不是源码拼写，更不是空串。

**放大成超时的链条**：
`test/built-ins/Array/prototype/every/15.4.4.16-3-14.js` 用
`Array.prototype.every.call({0:9, length:"Infinity"}, cb)`。
7.1.20 `ToLength("Infinity")` → +∞ → clamp 2^53−1；
`src/core/spec_ops.mbt::to_len_int` 再 clamp 到 `Int32` 上限 2147483647。
23.1.3.5 `Array.prototype.every` 应在 k=0 命中属性 9、callback 返回 false
后**立即**结束；但属性键是 `""`，每次 `HasProperty(O, ToString(k))` 都落空，
`src/core/array_like.mbt::array_like_iterate` 的 `while k < len` 跑满 21 亿次。
该循环位于内建方法内部，**不经过 `eval_expr` / `eval_stmt_comp` 的 `tick`**，
所以上一轮加的执行步数与字符串预算完全拦不住它。

`-i` 二分（`/tmp/bisect.txt`）把 batch 8 的卡点收敛到 `STUCK_INDEX=775`，
对应 `15.4.4.16-3-14.js [default]`；单跑 `-i 775-776` 修复前 90 s 超时、
修复后 15 s 通过。

### 2.2 `new Array(2^32-1)` 与稀疏索引赋值物化

`src/core/ch23_indexed.mbt::new_ch23` 的 `new Array(n)` 与
`src/core/value.mbt::set_prop` 的索引分支用 `while` 逐个 `push(VUndefined)`，
同样不调用 `tick`。10.4.2.2 `ArraySetLength` 中 `length` 是逻辑 own-data
property，不是 `Array[Value]` 的物理长度；且 `n.to_int()` 会把 4294967295
溢出成 −1。

### 2.3 `moon test -f` 语义误用（CI 放大器）

`.github/workflows/test262-full.yml` 把生成的 `.mbt` **文件名**传给 `-f`。
`moon test --help` 实测：`-f, --filter <FILTER>` 是**测试名 glob**。
它匹配不到任何测试 → `Warning: no test entry found` + `Total tests: 0` →
25 个 job 全部回退到全包 3148 测试，每个 job 白跑 1948 条无关用例，
把 20 分钟的 job 推到超时。

### 2.4 聚合器把"没跑完"算成满分

`tools/t262/parallel_gap.py::cmd_collect` 对无 `Total tests:` 行的批次仍写入
`failures: 0`；`cmd_aggregate` 用 `passed = case_count - failures` 求和，
于是 9 个死批次各贡献 1200 个"通过"。

## 3. 修法

| 位置 | 改动 |
| --- | --- |
| `src/core/parser.mbt::parse_prop_key` | `num` token 改用 `format_num(num_at(p,0))`，即 `Number::toString(MV)`；其它 token 保持原样 |
| `src/core/value.mbt` | 新增 `hidden_len_key` / `max_dense_elems()`(100,000) / `array_length_of`；`get_prop`/`set_prop`/`has_prop` 走逻辑 length + 稀疏属性槽；length 比较在 Double 域先做再 `to_int`；`to_string` 数组分支加 8 MiB 守卫；`RT.str_bytes` 与 `tick` 联动；`exec_steps` 保持 8M（1M/200K 试点均已回滚） |
| `src/core/ch23_indexed.mbt::new_ch23` | 超大 `new Array(n)` 走稀疏、越界 `RangeError` |
| `src/core/interp.mbt` | `budget_concat`：`+` 每次 8 MiB / 每 Realm 累计 64 MiB，超限为可报告 `InternalError` |
| `.github/workflows/test262-full.yml` | `-f 'full-gap: *'`（1201 条），并修正注释 |
| `.github/workflows/ci.yml` | 顺序 25 批加 `if: github.event_name == 'workflow_dispatch'`，不再每次 push 重复跑 |
| `tools/t262/parallel_gap.py::cmd_aggregate` | 带 `integrity_problems` 的批次从分子分母排除，新增 `excluded_batches` / `excluded_cases` 并在报告头部标注 |
| `COMPAT.md` | 记录宿主双预算、稀疏表示、`-f` 语义、去重 |

设计约束：**单一职责、不瞎融合**。稀疏逻辑集中在 `value.mbt` 一处；
`array_like.mbt` 保持独立的通用接收者路径，稠密 Array 快路径不动；
core 不认识 test262 协议，host 不含 core 语义；零第三方依赖、零 FFI。

## 4. 验证记录

- 分层探针 C1–C7（最小失败用例）+ 边界 E1–E6：
  `has 0 → true`、`o[0] → 9`、`keys → 0,length`、
  `every("Infinity") → false`、`every("+Infinity") → false`、
  `every("-Infinity") → true`、`accessed → true`；
  `0x10 → 16`、`1e3 → 1000`、`1.5 → 1.5`、`'0' → 0`、`1e21 → 1e+21`。
  全部通过，耗时 24 s。
- 单条 `-i 775-776`：修复前 rc=124/90 s → 修复后 rc=0/15 s。
- `moon check`：0 error / 0 warning（`moon 0.1.20261207` / `moonc v1.0.0-rc2+ca74ebe6d`）。
- 三批（batch 8 / 10 / 0）用 CI 同款
  `moon test --release -j $(nproc) -p host -f 'full-gap: *'` 验证，结果见本轮汇报。
- 冻结快照 1437/1437、345 四元变体、56 模块图语料作为不变式。
- `moon fmt` / `moon check` / `moon build` rc=0、0 warning；
  `moon test` 全包 3148 / 2866 / 282，其中非 `full-gap:` 失败 **0**、
  `InternalError` **0**；`run.py --verify` / `p2/verify.py` /
  `module/verify.py` / `full_gap.py --verify-index` 全绿。
- **自制回归回滚**：把 `exec_steps` 压到 200K / 1M 分别制造 38 / 28 条
  `THROW:InternalError:runtime` 假失败（decodeURI / decodeURIComponent
  stress 用例）。已恢复 8M；batch 0 回到 282 真实失败、0 InternalError。
  这是"为了快速终止 runaway 而全局压预算"的反面教材：真凶是不调用
  `tick` 的内建循环，压 eval 步数既拦不住它又污染合法用例。

## 5. 参考依据

- **规范**：用户本轮提供的 `https://github.com/tc39/ecma262` 页面确认该仓库
  是 ECMA-262 当前草案源码，`npm run build` 产出可读 HTML 到 `out/`。
  本轮具体条款（12.2.6 / 7.1.19 / 7.1.20 / 10.4.2.2 / 23.1.3.5）依据仓库内
  既有条款注释 + 分层探针实测；**未克隆构建 ecma262 源码树**，不声称逐字核对原文。
- **lumen**：用户本轮提供的 `https://github.com/lucid-softworks/lumen` README。
  借鉴的**纪律**（未读其 Rust 源码，未逐行翻译，未引入许可证冲突）：
  1. 三 tier 差分 fuzzer 比对 *completion value / thrown errors / observable
     side-effect trace / final global state* → 对应本项目已有的四元差分语料与
     `cmd_collect` 完整性判定；
  2. 严格 DAG `lumen ← lumen-host ← {op crates}` → 对应 `lexer ← core ← {cli, host}`；
  3. embed API 只暴露最小面 → 对应 `EvalOutcome` / `evaluate` facade；
  4. feature 关闭要可观测、`https` 明确拒绝而非静默降级 → 对应能力缺席应显式报错；
  5. ARES-6「失败或指标缺失即非零退出，而不是隐藏失败」→ 对应本轮
     `integrity_problems` 排除逻辑：**宁可少报通过，不可把没跑完算成满分**。
  **明确不照搬**：ARM64 JIT / mmap / N-API dlopen / Intl+CLDR / `node:` 兼容 /
  Vite 下游 / `53,400/53,400` 这个含 annexB+intl402+staging 的数字。

## 6. 遗留风险

1. **runner 口径违反章程**：`STATE.md::exclusions` 列出 59,653 条被非法排除
   （含 annexB 1,376）。章程分母应为 89,403。这是 P0，不能拿 29,750 分母报成绩。
2. `array_like.mbt` 六个 `while k < len` 循环仍不调用 `tick`；本轮靠修对属性键
   消除了 21 亿次循环，但下一个"无 index 0 + 巨大 length"的用例仍可能拖垮宿主。
3. `BigIntLiteral` 属性名（`{1n:x}`）未规范化，见 backlog#6。
4. 宿主预算是**策略不是语义**：`exec_steps=8M` / 8 MiB 字符串 / 100K 稠密上限
   会让极少数合法的 stress 用例变成 `InternalError`。章程规则 2 禁止"降低超时
   阈值规避失败"，因此这些上限必须在 `STATE.md` 显式登记，并在 runner 契约
   改造时重新评估，不能悄悄保留。
5. `-f 'full-gap: *'` 只选 1201 条生成用例；若生成器命名变化，门禁的
   `case_count + 1` 下界会立刻报红（已验证负控）。
6. CI job 日志下载被 403 策略挡住，复核依赖 `ci-status` 产物与 Job Summary。
