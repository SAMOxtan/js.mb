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
2. `array_like.mbt` 的只读循环仍不调用 `tick`；第 2 节修对属性键只解决了
   `every` 这类会早退的方法，第 7 节用稀疏上界覆盖了 `map` / `reduceRight` /
   `indexOf` / `lastIndexOf` / `forEach`。若将来引入 Proxy 或带副作用的原型
   getter，"最大存在索引"的等价性需要重新论证。
3. `BigIntLiteral` 属性名（`{1n:x}`）未规范化，见 backlog#6。
4. 宿主预算是**策略不是语义**：`exec_steps=8M` / 8 MiB 字符串 / 100K 稠密上限
   会让极少数合法的 stress 用例变成 `InternalError`。章程规则 2 禁止"降低超时
   阈值规避失败"，因此这些上限必须在 `STATE.md` 显式登记，并在 runner 契约
   改造时重新评估，不能悄悄保留。
5. `-f 'full-gap: *'` 只选 1201 条生成用例；若生成器命名变化，门禁的
   `case_count + 1` 下界会立刻报红（已验证负控）。
6. CI job 日志下载被 403 策略挡住，复核依赖 `ci-status` 产物与 Job Summary。

---

# 追加：卡点可观测性（本轮）

日期：2026-12-10 · 分支：`feat/full-test262-gap`
任务：提交两个可观测性工具并重新触发并行全量 CI（用户指定，一轮一件事）。

## 1. 问题现象

上一轮为定位 batch 8 的超时用例，对 `moon test -i lo-hi` 做了**二分**。
用户质疑："每完成一个就打印一行日志，卡在哪行不知道吗？"

这是对的——二分是惯性，不是必需。但本轮做了实测，发现"打印"必须选对层：

1. `moon test` 对**通过**的用例静默，只在失败时打印；
2. 给生成器加 `--trace-cases`（1201 对 `BEGIN`/`END` println）后，用
   `timeout 35 moon test --release -j 1 -p host -f 'full-gap: *'` 验证，
   结果 **`BEGIN=0` / `END=0`**。moon test 把测试进程的 wasm stdout 缓冲到
   该进程结束才吐出；卡住的进程永远不结束，于是内部打印一行也看不到。
3. 但**父进程/shell 层不带缓冲**：先 `echo START i-j` 再启动
   `moon test -i i-j`，超时日志的最后一行就是答案，一次线性扫描即可，
   不需要折半。

顺带纠正上一轮的状态误报：`/tmp/bisect.txt` 里其实已有
`STUCK_INDEX=775`（`15.4.4.16-3-14.js [default]`），我却说"被中断未拿到"；
且 `STATE.md` / 本文件已由 `df2fcc9` 创建、修复也已提交，不是"还在本地"。

## 2. 根因（工具层，非规范层）

- **可观测性边界**：测试进程的 stdout 由 `moon test` 缓冲，测试内部
  `println` 不是实时日志；父进程 stdout 才是。
- **CI 触发路径缺项**：`.github/workflows/test262-full.yml` 的
  `on.push.paths` 原本只有 `parallel_gap.py` 与 workflow 自身。改生成器
  `full_gap.py` 或新增 `localize_hang.py` 不会触发全量重跑——若不修，本轮
  "提交并重新触发"会静默失效。

## 3. 修法

| 位置 | 改动 |
| --- | --- |
| `tools/t262/full_gap.py` | `emit_batch(..., trace=False)` + CLI `--trace-cases`；每条用例首尾各一行 `println`。**默认关闭**，产物字节与 digest 不变（实测 plain sha `9fbcf6d2c0b0a0b7` / 3,961,268 字节、无 println；trace 版恰 1201 对）。用途限定为**跑完后**核对 1201 对 BEGIN/END 齐全，不声称能定位卡住，注释已写死该限制 |
| `tools/t262/localize_hang.py`（新增） | 父进程 `flush=True` 线性扫：每块先 `START lo-hi` 再 `moon test -i lo-hi`，输出 `END lo-hi rc=… Total tests: …`；超时即 `HANG lo-hi`，随后逐条打印 `START i-(i+1) <用例名>` 直到 `STUCK index=N`。索引→用例名取自 `moon test --outline`。仅用 Python stdlib，不编辑生成文件 |
| `.github/workflows/test262-full.yml` | `on.push.paths` 补入 `tools/t262/full_gap.py`、`tools/t262/localize_hang.py`，并注明理由：改动会改变 25 个 job 执行的内容，必须全量重跑 |

代码整洁：删掉 `localize_hang.py` 里未使用的 `json` import、
`OUTLINE_CACHE` 常量和 `--archive` 参数；`--trace-cases` 的开关只经过
`emit_batch` 一个参数，不扩散到 `build_index` / `write_assets` / digest 计算。

## 4. 验证记录（本地，章程规则 1：仅参考）

- `python3 -m py_compile` 三个工具 rc=0。
- 默认产物不变 + trace 1201 对 BEGIN/END（见上）。
- **卡点识别路径最小失败用例**（人为注入超时，非真实引擎卡住）：
  `localize_hang.py --batch 8 --step 1201 --timeout 1` →
  `START 0-1201` → `HANG 0-1201` →
  `START 0-1 full-gap: harness smoke` → `STUCK index=0 …`，rc=1。
- **完整线性扫描**（`--batch 8 --step 50 --timeout 60`）：25 行
  `START`/`END`，末尾 `NO HANG: all 1201 tests completed`。这同时复核了
  `df2fcc9` 的 NumericLiteral 属性键修复确实消除了 21 亿次循环。
- `moon check` rc=0（0 warning）、`moon build` rc=0；干净 checkout 形态
  （生成文件已删）`moon test` = **1947 / 1947 / failed 0 / 97 s**。
- `run.py --verify`、`tools/p2/verify.py`、`tools/module/verify.py`、
  `full_gap.py --verify-index` 全部 rc=0。

## 5. 参考依据

- **ecma262**（用户本轮提供的 `https://github.com/tc39/ecma262`）：确认该仓库
  是 ECMA-262 当前草案源码，`npm run build` 产出 `out/` 可读 HTML。本轮改动
  全在**测试宿主 / runner 层**，不触及语言语义，因此没有需要核对的规范条款；
  不声称逐字核对了规范原文。
- **lumen**（用户本轮提供的 README）：借鉴的是**验证纪律**，不是组件：
  其三 tier 差分 fuzzer 要求每个生成程序在 completion value / thrown errors /
  observable side-effect trace / final global state 四元上一致，分歧
  delta-minimize 后写进回归语料、每次运行回放。对应到 js.mb：把"每一行
  `START`/`END` + 每批 `integrity_problems` + `excluded_batches`"当作可回放的
  观测证据，宁可少报通过，也不把没跑完算成满分（ARES-6 非零退出纪律）。
  **明确不照搬**：ARM64 JIT / mmap / N-API dlopen / Intl+CLDR / `node:` /
  WinterTC / Vite / 53,400 这个含 annexB+intl402+staging 的数字。

## 6. 遗留风险

1. CI run `48489469838` 被 **cancelled**：26 job 中 23 success，`run (17)` /
   `(18)` / `(21)` 卡在第 7 步，未产出 `FULL_PARALLEL_REPORT.md`。已落盘的
   22 份产物里，原先 9 个失败批次中的 **6 个**（8/10/12/14/15/22）首次在 CI
   上跑完且 `integrity_problems: []`，证实 `df2fcc9` 生效；3 个仍卡住。
2. 本轮重跑若 17/18/21 仍卡，用 `localize_hang.py --batch N --step 50` 读最后
   一行 `START` 即可拿到确切用例路径，写进 STATE.md 留待下一轮修（本轮不修，
   章程 Step 2 一轮一件事）。
3. `--trace-cases` 的缓冲限制已写进生成器注释；误用它会得到"零行日志"的
   假安全感。
4. runner 口径仍违反章程：`feature_gate` / `runner_contract` / annexB 等
   59,653 条被排除在 29,750 分母外，章程分母应为 89,403。见
   `STATE.md::exclusions`，P0 未解除。
5. `full_gap.py --verify` 仍报 `not all batches completed: [2,10,12,14,18,22]`
   （上一轮失败 CI 留在 `full_failures.json` 的真实记录），按红线 1 不改资产
   凑绿；常规 push CI 不调用该 gate。

## 7. 后续：batch 17 / 18 / 21 的第二次超时（本轮修复）

### 现象

CI run `48495543394`（sha `188f6b3`）与 `48489469838`（sha `df2fcc9`）
**连续两次 cancelled**：25 个 matrix job 里 23 个 success，
`run (17)` / `run (18)` / `run (21)` 从 06:42 跑到 07:02 被取消，
report job 因缺 3 份结果而 failure。第 2 节的修复让 6 个批次转绿，
但这三个仍在卡。

### 定位（用户指出：不该二分，应逐条打印）

`moon test` 对通过的用例静默，且**缓冲测试进程的 wasm stdout 到该进程结束**——
实测给生成器加 `--trace-cases`（1201 对 `BEGIN`/`END` println）后，
35 s 超时日志里 `BEGIN=0`。所以"在测试内部打印"看不到实时进度。
把打印放在**父进程**即可：`tools/t262/localize_hang.py` 每跑一块先
`START lo-hi`（flush=True）再启动 `moon test -i lo-hi`，卡住时最后一行
就是答案，无需二分。实测：

```
batch 17: 1201 indexed tests, step=100, timeout=120s
START 0-100   → END 0-100 rc=2 Total tests: 100, passed: 81, failed: 19.
START 100-200 → HANG 100-200
START 100-101 full-gap: test/built-ins/Object/defineProperty/...
```

（batch 8 完整线性扫描 25 行，结论 `NO HANG: all 1201 tests completed`。）
静态扫描三批用例源码，共同模式是 Array.prototype 泛型方法配
`Infinity` / `4294967295` / `Number.MAX_SAFE_INTEGER` 的 `length`：

| 用例 | 期望 |
| --- | --- |
| `test/built-ins/Array/prototype/map/15.4.4.19-3-14.js` | `length:"Infinity"` → **RangeError** |
| `test/built-ins/Array/prototype/reduceRight/length-near-integer-limit.js` | 只处理实际存在的索引 |
| `test/built-ins/Array/prototype/lastIndexOf/15.4.4.15-3-14.js` | `length:"-Infinity"` → -1 |
| `test/built-ins/Array/prototype/{every,indexOf,forEach}` 同族 | 快速返回 |

### 根因

`array_like_len` 把 7.3.22 `LengthOfArrayLike(O)` 的结果经 `to_len_int`
钳到 **2147483647**，随后 23.1.3 的每个只读循环 `while k < len` 逐 k 做
`HasProperty(O, ToString(k))`。对 `{length:"Infinity", 0: 9}` 这种对象，
21 亿次查找全是空洞，而循环位于内建方法内部、**不经过 `tick`**，
执行步数与字符串预算都拦不住。第 2 节修好 NumericLiteral 属性键后，
`every` 因 k=0 命中并回调返回 false 而早退；`map` / `reduceRight` /
`indexOf` / `lastIndexOf` / `forEach` 不会早退，于是仍跑满 21 亿次。

另外 `to_len_int` 的钳位还掩盖了规范错误：23.1.3.20 `map` 的
`ArraySpeciesCreate(O, len)`（7.3.20）在 len > 2^32-1 时必须抛
**RangeError**，钳到 2^31-1 后既不抛错又试图构造巨型数组。

### 修法（只动 `src/core/array_like.mbt` 一处模块）

- `array_like_len_full`：保留规范 ToLength 的 **Double 全值**（上限 2^53-1），
  `length` 只读一次，getter 副作用顺序不变。
- `array_like_max_index`：沿 `has_prop` 同样的 64-hop 原型链，收集自身
  `keys` / 稠密 `elems` / 字符串接收者中小于 `full` 的最大 canonical
  array index。本引擎无 Proxy、内置原型无索引访问器，故该集合是穷尽的。
- `call_array_like_method`：
  - `map` 且 `full > 4294967295` → `RangeError`（23.1.3.20 / 7.3.20）；
  - `push/pop/shift/unshift/slice/concat` 保留钳位长度（它们写入 index `len`）；
  - 其余只读循环用 `min(full, max_index + 1)` 作上界。规范循环对不存在的
    k 只做 HasProperty 且无 Get / 回调 / Set，故截断等价。

高内聚：三个新函数都在 `array_like.mbt`；稠密 Array 快路径
（`ch23_indexed.mbt`）与 core 其它模块零改动；未改任何测试或 harness。

### 验证

- Step 3 最小失败探针 6 条：修复前 `moon test` 90 s 超时（rc=124、零输出），
  修复后 **6/6 通过、24 s**（`map` → RangeError、`reduceRight` → 3、
  `indexOf` → 0、`lastIndexOf` → -1、`every` → false、`forEach` → 1 次回调）。
- 边界 10 条全通过、21 s：正常长度、hole 跳过、**原型链索引属性**
  （`Object.prototype[7]` → indexOf 7）、**length getter 只读一次**（n=1）、
  字符串接收者、稀疏 2^32-2 索引、lastIndexOf/findIndex 巨大 length。
- `moon check` 0 error / 0 warning；batch 17/18/21/0 的 release 验证见本轮
  STATE.md 与 CI 产物。
- 已知边界（不在本轮修）：`is_index_key` 用 Int32 累加，`"4294967294"`
  溢出，故该索引的 `indexOf` 返回 -1；登记在 STATE.md。

### 方法论沉淀

- 卡点定位固定用 `tools/t262/localize_hang.py`（父进程逐行打印），
  **不再二分**；`--trace-cases` 只用于跑完后核对 1201 对 BEGIN/END 齐全。
- 连续两次同类 CI cancelled 时，"再触发一次"是惯性；先读 job 级
  耗时与最后一行日志定位根因。
- 上一轮的教训仍然成立：全局压 `exec_steps` 治不了不调用 `tick` 的内建循环，
  只会制造 decodeURI 的假 `InternalError`。修循环结构，不调阈值。

## 8. 本轮 CI 验收（run 48503695004）

- workflow `Full test262 (parallel, whole suite)`，sha `66e0c52`：
  **success，27 / 27 job success**；常规 `MoonBit CI` run `48503694896`
  同样 success。
- **25 / 25 批次全部产出结果**，`excluded_batches: 0`、
  `excluded_cases: 0`。这是连续两次 cancelled 之后的第一次完整运行。
- `Measured: 29750 cases; passed 19334, failed 10416 (64.99%)`；
  wall clock **193.7 s**（153.6 cases/s，11.6× 旧单批基线）。
  分项（engine_exec 口径）：`language` 7,730/10,231、
  `built-ins` 11,604/19,519、`annexB` 0/1,376（非法排除，未执行）。
- 三批解锁后的耗时：17 → 29 s、18 → 28 s、21 → 81 s（此前均跑满
  20 分钟被取消）；batch 0 维持 282 失败，零回归。
- 25 份 `ci-status:gap/run-48503695004/batch-*.json` 的
  `integrity_problems` 全空；batch 24 的 `Total tests: 951` 是最后一批
  950 条 + smoke 的正常值，不是截断。
- **章程口径仍不达标**：分母应为 89,403，当前 29,750；
  59,653 条被 runner 非法排除。64.99% 是「engine_exec 子集」成绩，
  不是验收成绩。旧报告 78.28% 已确认为伪造成绩。
- 触发路径修正：commit `66e0c52` 把 `src/**` 补入
  `test262-full.yml` 的 `on.push.paths`；否则 `7c49aa3` 只改
  `array_like.mbt` 时根本不会跑全量，修复将「未经测量」。

## 9. 章程分母的第一次 CI 与两类进程级崩溃（本轮修复）

### 现象

`5526446` 把分母从 29,750 扩到 **89,403**、批次 25 → 75 后，CI run
`48508680499` 的 76 个 job 中 72 success、**2 failure、2 in_progress**，
report job 未产出：

| job | integrity_problems |
| --- | --- |
| `run (42)` | `Active test at executable exit`, 无 `Total tests:` 行，21 s |
| `run (49)` | `SIGTRAP`, `Fatal JavaScript out of memory`, 64 s |
| `run (51)` / `run (68)` | 跑满 20 分钟未结束 |

崩溃日志直接给出用例名（不再二分）：batch 42 =
`test/language/expressions/call/tco-non-eval-function-dynamic.js`，
batch 49 = `test/built-ins/Array/prototype/sort/stability-2048-elements.js`。

### 根因

1. **9.4 执行上下文 / 实现定义的栈上限**：树遍历解释器每层 JS 调用约消耗
   十个嵌套 WASM 帧（`call_value → eval_block_comp → eval_stmt_list_comp →
   eval_stmt_comp → expr_comp → eval_expr → eval_args → …`）。无边界的深递归
   在 guard 触发之前就打爆宿主栈，`moon test` 整个可执行文件中止，
   同批其余 1199 条拿不到任何结果。
2. **23.1.3.30 排序复杂度**：旧实现是 O(n²) 稳定插入排序，2048 元素 ×
   约 2,000,000 次 comparator `call_value`；每次调用都新建函数 Env 与
   arguments 对象并留在 Realm 中，堆涨到 1.35 GB 后 SIGTRAP。
3. **23.1.3 泛型 stack/slice/concat**：`while k < len` 对
   `length = 2**53-1` 的稀疏接收者逐 k 物化 `VUndefined`，同类 OOM 来源。

### 修法（四个文件，边界清晰）

- `src/core/value.mbt`：`RT.call_depth` + `max_call_depth()`；`new_rt()`
  初始化为 0。
- `src/core/interp.mbt`：`call_value` 的 VFunc 分支进入 FunctionBody 前
  检查深度，超限抛 JS 层 `RangeError`（规范允许的实现定义行为），
  单一递减点在 `r` 求值之后，无早退泄漏。
- `src/core/ch23_indexed.mbt`：`c23_sort` 改为自底向上**稳定归并排序**
  （O(n log n)，平局取左保证稳定），新增 `c23_sort_take_left` 把
  comparator / 默认字符串比较收敛到一处；2048 元素约 22k 次比较。
- `src/core/array_like.mbt`：`array_like_stack` 增加 `span` 参数，
  `shift` / `unshift` / `slice` / `concat` 的循环只扫描「最大存在索引 + 1」；
  新增 `make_sparse_array_result` 用 hidden length 槽表达逻辑长度，
  不再物化数十亿空洞。
- `tools/t262/parallel_gap.py`：`cmd_aggregate` 的 `by_group` /
  `by_actual` / `by_expected` / 章程分项一律只从 `measured` 批次统计，
  integrity 排除批次不进任何分子分母。
- `tools/t262/localize_hang.py`：把 SIGTRAP / OOM / 无 `Total tests:` 行
  也判为异常块，线性定位同时覆盖超时与内存炸弹。

### 验证与遗留

- 修复前探针 `moon test --release` rc=255（27–34 s 崩）；修复后 6/6 通过、
  53 s，`f(20000)` → `RangeError`、sort 2048 稳定、巨型 length 六法快速返回、
  10 条正常边界零回归。`moon fmt/check/build` 0 warning、干净
  `moon test` 1947/1947、六道门禁全绿。
- **已知取舍**：`max_call_depth() = 64`（512/256 实测仍会溢出宿主栈）。
  深度超过 64 的普通递归现在会如实计为 failed；是否上调由新 CI 的
  batch 0 失败数复核，不以「交出更好看的数字」为理由放宽。
- **未实现**：proper tail calls、raw goal、async `$DONE`、`$262`、
  includes 递归、features 过滤、module fixture 解析。这些用例已计入分母
  并如实计 failed，不是排除项。
- CI 75/75 结论与章程分项数字在本轮 push 触发的 run 产出后回填
  `STATE.md`。

## 10. 第二次 CI：崩溃已消除，剩下两个工程故障

CI run `48516771149`（sha `f612588`，75 批）在 GitHub Actions 上复核了第 9 节
的修复：76 个 job 中 74 success，73 份 `ci-status:gap/run-48516771149/batch-*.json`
全部 `integrity_problems: []`，零 SIGTRAP / 零 `Active test at executable exit`。
常规 `MoonBit CI` `48516771054` = success。**但 report job 仍未产出**，原因是
两处与引擎语义无关的工程故障：

1. `run (48)`：step 9 `publish_batch` 的 Contents API PUT 在 75 个 job 并发
   提交 `ci-status` 分支时，8 次重试全部撞上 409（分支头被其它 job 移动），
   `batch-48.json` 缺失 → aggregate 会报 missing batch。
   修法：重试 8 → 16 次，退避上限 4 s，并按 remote_path 加抖动，避免
   同步重撞。
2. `run (68)`：step 7 的**三层 fallback**（`-f 'full-gap: *'` → 整包 release
   → 整包 debug，各 `timeout 420`）合计最多 21 分钟，超过 job 的 20 分钟
   上限；该 job 被 cancelled，且回退到整包 3148 测试本身就不是这一批的
   1201 条结果。修法：删除两层 fallback，第一层没有 `Total tests: [1-9]`
   就打印日志尾部并 `exit 1`；`Collect` 步骤改为 `if: always()`，保证失败
   批次也写出带 `integrity_problems` 的结果，report 能明确报 FAILED 而不是
   静默缺一份。

这两个改动不改测试、不改分母、不降低任何超时阈值（内层仍为 420 s）。
下一轮 CI 若仍有批次跑不完，会**在 7 分钟内**给出带用例名的诊断，
而不是烧掉整个晚上。

## 11. batch 68 死循环：`pow_d` 对非有限指数（6.1.6.1.3）

### 现象与定位（由 CI 产物反推，不做长等待）

run `48521640333` 是第一次产出 report 的 75 批运行：75/75 批次有产物，
74 批 integrity 干净，**31,508 / 88,203 = 35.72%**，但
`ci-status:gap/run-48521640333/batch-68.json` 记
`elapsed_seconds = 431`、`moon_test_totals = {}`、
`integrity_problems = ["no Total tests line (run did not finish)"]`。
本地 `moon test --release` 整批复核为 900 s 超时且零输出。
batch 68 的用例清单显示它集中在
`test/language/expressions/exponentiation/applying-the-exp-operator_*.js`
（`Math.pow(0.999999999999999, -Infinity)` 等）与
`test/language/expressions/equals/S11.9.1_A4.*`。

### 根因

`src/core/builtins.mbt::pow_d` 的旧实现：

```
if b < 0.0 { return 1.0 / pow_d(a, -b) }
let mut e = b
while e >= 1.0 { r = r * a; e = e - 1.0 }
```

`Math.pow(x, -Infinity)` → `1.0 / pow_d(x, +Infinity)` →
`while Infinity >= 1.0` 里 `Infinity - 1.0 === Infinity`，**永不退出**。
`**` 运算符（`src/core/interp.mbt::apply_binop`）也直接裸调 `pow_d`，
所以 `2 ** Infinity` 同样卡死。这个循环在内建函数内部，**不经过 `tick`**，
8M 步执行预算与 64 MiB 字符串预算都拦不住；整批 `moon test` 进程因此
拿不到 `Total tests:` 行，同批其余 1199 条全部无结果。

规范依据：**ECMA-262 6.1.6.1.3 Number::exponentiate** 对
`exponent = ±∞`、`base = ±∞ / ±0`、`|base| = 1` 等组合给出了确定的
结果表，根本不需要迭代。此外旧循环对有限但巨大的整数指数（如 `1e17`）
是 O(b) 次乘法，生产级实现不可接受。

### 修法（三处，单一语义入口）

- `builtins.mbt::pow_d`：改为**平方求幂**（`while e >= 1.0` 内
  `base *= base; e = floor(e/2)`，O(log b)）；非有限输入直接返回 NaN，
  保证低层 helper 全函数化，任何新调用者都不会再次进入死循环。
- `ch21_numbers.mbt::ch21_pow`：按 6.1.6.1.3 补全所有非有限特例
  （`±∞` 指数 / `±∞` 底数 / `±0` 底数的奇偶符号 / 负底数非整数指数 → NaN），
  并明确它是 `Math.pow` 与 `**` **共用**的唯一语义入口。
- `interp.mbt::apply_binop` 的 `**`：由 `pow_d(x, y)` 改调 `ch21_pow(x, y)`，
  顺带修掉分数指数被截断的错误（`9 ** 0.5` 现在得 3）。

模块边界不变：`builtins.mbt` 只提供数值 helper，
`ch21_numbers.mbt` 持有规范语义，`interp.mbt` 只做分派。

### 验证与遗留

- 最小失败用例 8 条：修复前 12 s 超时无输出；修复后 8/8 通过（18 s），
  `Math.pow(0.999…, -Inf) = Infinity`、`2 ** Infinity = Infinity`、
  `0.5 ** Infinity = 0`、`2 ** -Infinity = 0`、`2 ** 10 = 1024`、
  `9 ** 0.5 = 3`、`(-2) ** 3 = -8`、`0 ** -1 = Infinity`。
- `moon fmt/check/build` 0 warning，干净 `moon test` 1947/1947，
  六道门禁全绿。
- **遗留**：46 条 batch 68 之外的真实语义差距（generator 状态机、
  Proxy/Reflect、`$262`、async `$DONE`、raw goal、module fixture 等）
  仍按 capability 标签如实计 failed；本轮只消除「整批无结果」这一
  测量故障，未宣称任何通过率提升。
- CI 结论（75/75、`excluded_batches`、章程分项）在本轮 push 的 run
  产出后回填 `STATE.md`。

## 12. 首次完整分母、零排除的 CI 成绩（run 48525241131）

`78fa27a` 推送后，GitHub Actions run
[48525241131](https://github.com/SAMOxtan/js.mb/actions/runs/48525241131)
给出第一份**分母完整且可由 CI 逐条复核**的章程口径成绩：

| 项 | 数值 |
| --- | ---: |
| jobs | 77 / 77 success（prepare + 75 matrix + report） |
| passed / total | **31,906 / 89,403 = 35.69%**，failed 57,497 |
| language | 15,497 / 40,984 |
| built-ins | 15,673 / 46,826 |
| annexB | 572 / 1,376 |
| harness/ | 164 / 217 |
| `charter_denominator` / measured | 89,403 / 89,403（COMPLETE） |
| `excluded_batches` / `excluded_cases` | **0 / 0** |
| `integrity_problems` | `[]` |
| Wall clock | 173.4 s（515.6 cases/s，39.1× 旧单批基线） |
| 常规 CI `48525241148` | success |

batch 68 = 15.0 s、`Total tests: 1201, passed: 383, failed: 818`、
`integrity_problems: []`，对比上一 run 的 431 s 无结果。

对比 `48521640333`（31,508/88,203 = 35.72%，1 批排除）：measured
+1,200、passed +398、failed +802；通过率略降纯粹是分母补齐的数学结果，
74 个原有批次结果未变。任何"78.28%""65.89%""64.99%""35.72%"都不是
当前验收口径。

**这不是完成**：章程唯一验收标准是 100%，当前 35.69%，`STATE.md` 未
标记 DONE。剩余 57,497 条失败按 `by_group` / `by_actual` 聚类，
由后续 PR 逐簇收敛；runner 能力缺失（`raw` / `async $DONE` / `$262` /
`includes` / `features` / module fixture）如实计入 failed，不算排除项。

### 已知遗留风险（未在本轮改动，留待下一轮）

- 静态审计发现 `src/core/ch21_numbers.mbt` 的
  `ch21_to_exponential` / `ch21_num_to_radix` / `ch21_clz32` 等仍有
  内建函数内部的 `while` 循环不调用 `tick`。对 `±Infinity` / `±0` 已有
  前置分支，但**数值格式化边界探针在本轮 12–40 s 短超时内无输出，原因
  未确认（可能是编译开销，也可能是另一条慢路径）**，故不写入结论。
  下一轮若某批再次 `no Total tests line`，优先用
  `localize_hang.py --batch N --step 50` 定位并复核这些循环。
- `max_call_depth() = 64` 是防御 WASM 宿主栈溢出的实测上限，可能让
  深度 > 64 的正常递归计为失败；以 CI `by_actual` 中的 `RangeError`
  数量复核，不因数字好看而放宽。
