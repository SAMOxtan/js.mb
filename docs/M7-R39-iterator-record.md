# R39 — 7.4.1 IteratorRecord 与 [[NextMethod]] 一次捕获

基线 `49484165365`：67,157 / 89,403 = **75.12%**，22,246 失败。
本轮处理上一轮撤回项（STATE.md 的「R39 议题」）：迭代器协议改走
10.1.8 [[Get]] 后触发 wasm-gc OOM。选债按 ③ 同根因聚类 + EV 判据，
主归 **I-012**（Iterator / IteratorPrototype / GeneratorPrototype，755），
横切 I-004（for-of / dstr，754）。在 STATE.md 记录 Step 3 偏离：
不取 I-019（4,289 的兜底桶，纯度低），取解除条件已满足的撤回项。

## 1. 第一性原理：OOM 不是递归，是 [[NextMethod]] 被重复读取

官方用例
`test/built-ins/Iterator/prototype/toArray/get-next-method-only-once.js`：

```js
class TestIterator extends Iterator {
  get next() {
    ++nextGets;
    let counter = 5;
    return function () { /* counter 递减，到 0 返回 done */ };
  }
}
assert.sameValue(nextGets, 1);
```

ecma262 7.4.1 GetIteratorFromMethod 返回
`{ [[Iterator]], [[NextMethod]] }`，其中
`[[NextMethod]] = ? Get(iterator, "next")` **只执行一次**；
7.4.2 IteratorStep 用 `iteratorRecord.[[NextMethod]]` 调用，不再 Get。

仓库原本没有 IteratorRecord 层：`iter_step` 每次都用
`get_value_prop(rt, it, "next")` 快读。快读看不到 accessor，所以
`get next()` 根本不执行（用例报
`TypeError: Iterator helper called on incompatible receiver`）。
上一轮把 7 处方法读直接换成 `get_prop_accessor` 后，getter 每次
IteratorStep 都跑一遍、每次返回一个 **counter=5 的新闭包**，
迭代器永不 done → 无限分配 → `Ineffective mark-compacts near heap
limit` + SIGTRAP(5)。这与「call_value → getter 体 → for-of →
iter_step」的调用栈递归假设不同，必须靠最小复现区分。

### 最小复现与二分（本轮实跑）

固定 2 条用例批（`toArray` / `every` 的
`get-next-method-only-once.js [default]`）：

| 改动集 | rc | 现象 |
| --- | --- | --- |
| 仅 `iter_step` 的 next 读改 [[Get]] | 2 | `THROW:TypeError:runtime`，22 s，无 OOM |
| 仅 `ch27_control.call_iterator_method` 的 next 读改 [[Get]] | 2 | `THROW:TypeError:runtime`，18 s，无 OOM |
| 上述两处同时改 | 255 | SIGTRAP / heap OOM，27 s |
| 上一轮 T4 全 7 处 | 255 | SIGTRAP / heap OOM，28 s |

消息探针：单处 `iter_step` 时为
`TypeError: Iterator helper called on incompatible receiver`；
两处时先变成 `Test262Error: Expected SameValue(«2», «1»)`（getter
被读 2 次），证实「重复 Get」而非「无限调用栈」。

## 2. 单一算法层：iter_record_next

`RT` 增加 `iter_next_method : Map[Int32, Value]`
（oid → [[NextMethod]]；`objs` append-only，id 不复用）。
`src/core/iterator.mbt` 新增唯一入口：

```
fn iter_record_next(rt, it) -> Result[Value, Flow]
  命中缓存 → 直接返回
  未命中   → get_prop_accessor(rt, it, "next") 一次，写入缓存
```

四个调用方共享它，签名形态不变（调用点 diff 为零）：

- `iter_get`（7.4.1 GetIteratorFromMethod）：@@iterator 读改
  `get_value_slot`；返回 iterator 前捕获 [[NextMethod]]；
  `iter_string_code_points` 分支同样注册。
- `iter_step`（7.4.2）：用 `iter_record_next`，不再逐次 Get。
- `ch27_control.call_iterator_method`（27.1.2 generic helper 分派）：
  用 `iter_record_next`，避免 helper 路径二次读 getter。
- `ch20_fundamental.ch20_collect_iterable`：@@iterator 读改
  `get_value_slot`，next 读改 `iter_record_next`。

**不缓存**的位置按规范保持每次 Get：
`iter_close` 的 return 读改 `get_value_slot`（7.4.6 step 2 每次
IteratorClose 都读）；`Object.prototype.toLocaleString` 的
toString 读改 `get_value_slot`。

修完最小批：**rc=0，690/690，17 s，无 OOM**。

## 3. 与 lumen 设计的对照（用户提供的 README 精读结论）

- lumen 报「100% = 53,400 / 53,400（含 annexB、intl402、staging）」，
  是**用例文件数**口径；本仓库章程分母 89,403 是
  default / strict / async 展开后的 **case 数**，且明确排除
  staging 2,769 + intl402 6,842。两者不是同一分母，
  不得用 53,400 替换或稀释本仓库分母。
- lumen 的 JIT 模板「every baked offset is measured at runtime
  against the live types and fails closed to the checked helper」，
  与本仓库已落地的 tier-1 bytecode JIT 守卫失败退回
  `eval_expr`/`eval_stmt_comp` 是同一条纪律：快路径只做优化，
  语义标准始终只有一层。本轮把 `iter_record_next` 做成
  IteratorRecord 的唯一入口，等价于给迭代器协议补上
  lumen 那层 checked helper 边界，而不是在 7 个调用点各打补丁。
- lumen 的三层 differential fuzzer 要求 completion value / 抛错 /
  可观测副作用序列 / 最终全局状态四项一致；本轮验证采用同一
  精神的「定向正批 + 全域失败集合对拍 + neg-watch 假拒监控」。
- 未迁移的部分：lumen 的 stackful coroutine 生成器、ARM64 JIT
  可执行页、runtime/event-loop 层。前者属 I-003/I-009 能力域，
  后两者受零 FFI 与 wasm-gc 目标约束，保持既有结论。

## 4. 验证（本地，CI 复核前）

- `moon fmt --check` / `moon check` 0 warning；`moon test` 2842/2842
- 三门禁（verify_charter / p2/verify / verify_async_shim）全绿
- `triage.py --neg-watch`：真实新增假拒 **0**
- 迭代器定向批 1,748 条（Iterator/、IteratorPrototype/、
  GeneratorPrototype/、for-of/、yield/star、Array/from、
  Promise/、TypedArray/prototype/set）：**100 转绿 / 0 新增失败**；
  主力为 `Iterator/prototype/*/get-next-method-only-once` 族
  （30 条）与 iterator-close / collect-iterable 横切族
- 6,400 条全域对拍（4,000 分层失败抽样 + 2,400 绿灯哨兵）：
  20 转绿、**0 变红 / 0 真实新增回归**
- 未改测试文件、harness、420 s 超时、排除项与分母

## 5. 方法论

上一轮把 OOM 组整组撤回而非局部调参是对的：验证工具自身
崩溃时「无结果」不能被统计成「全绿」。本轮先做最小复现 +
二分定位致因集，再从 ecma262 7.4.1 的 IteratorRecord 抽象出
单一缓存层，7 个调用点全部收口到同一入口——这是「先设计
分层、再一次性替换」，不是逐例修补。

**已定位但未动的下轮杠杆**（不做口头承诺，按依赖序整层推进）：
`Iterator.concat` 74、`Iterator/zip` 154、`Iterator/zipKeyed` 84、
`Iterator/from` 22 合计 **334 条**静态方法族仍是完整能力缺失
（消息普查中 118/400 为 `TypeError: undefined is not a function`，
集中在这几族）；`Iterator/prototype/windows` 74、
`chunks` 72、`includes` 48 是惰性视图语义缺口。

## 6. CI 复核 `49491529694` 与 19 条复发收口

先说明一次无效 run：`49489728913` 的 batch 230 在
「Install MoonBit toolchain (official installer)」步骤失败（GitHub
基础设施瞬时故障，非引擎），报告 248/249、`charter_measured`
88,611 = INCOMPLETE，**不计入有效口径**；原样重跑同一 SHA
`97e82a2c` 得到 `49491529694`。

**67,264 / 89,403 = 75.24%**，249/249 批、`integrity: []`、
`excluded_batches: 0`、分母完整、ORPHANS 0、wall 557.8 s。
分项：language 13,852/20,428、built-ins 27,762/42,593、
annexB 644/1,376、harness 168/168。
`close_issue.py` 相对 `ci_failures_49484165365.json.gz`：
**126 转绿 / 19 新失败**（I-012 −84 / new 18、I-019 −30、
I-004 −6、I-009 −4、I-003 −2 / new 1）。

按章程 Step 2 ①「复发最优先」，19 条收敛为三组同层根因：

1. **27.1.2.x 参数校验时序（14 条 `argument-effect-order.js`）**：
   建立 `iter_record_next` 后，`call_iterator_method` 在参数校验前
   预读 `Get(O,"next")`，触发 `get next` 副作用；且 consuming helpers
   缺 `IsCallable(predicate)` 校验（此前靠「快读看不到 getter」
   误抛 TypeError 而假绿）。修复：删除预读，`m == "next"` 时局部
   读；`ch27_generic_consume` 在 `iter_step_value` 之前补
   every/some/find/forEach/reduce 的 IsCallable 校验。
   规范依据 27.1.2.x step 3（IsCallable 先于 GetIteratorDirect）。
2. **IteratorStep 的 abrupt completion 不触发 IteratorClose
   （4 条 `join/does-not-close-on-*`）**：`ch27_generic_consume`
   的 `iter_step_value` Err 分支原来无条件 `iter_close`，触发
   `get return`。按 7.4.2 去掉该 close；回调抛错与提前返回
   （some/every/find/includes）的 IteratorClose 保持不变。
3. **`$262.IsHTMLDDA` host 契约缺失（1 条 annexB for-await-of）**：
   shim 只有 createRealm/gc/detachArrayBuffer，没有 IsHTMLDDA，
   用例的 `[Symbol.asyncIterator]` 落成 undefined → 回退同步
   `Get(@@iterator)` → 触发 `get [Symbol.iterator]` 抛 Test262Error。
   补齐 host 契约并落地 Annex B.3.7 语义：
   `VNative("host.IsHTMLDDA")` 全局 `__IsHTMLDDA`，
   `call_native` 返回 VNull，`js_typeof` → "undefined"、
   `to_boolean` → false、`is_nullish` → true、
   `spec_is_loosely_equal` 前置把该值按 VNull 处理
   （B.3.7.1.1，保住 `equals/emulates-undefined.js` 绿灯）。
   shim 由 runner 注入，源码注释明确「host-provided object,
   not part of any harness file」；未改 test262 测试文件、
   未改 harness 文件、未动索引与分母。

修后验证：19 条全绿（707/707，18 s）；
6,400 条全域对拍 33 抽样转绿、**0 变红 / 0 真实新增回归**
（其中 IsHTMLDDA 语义连带转绿 annexB 与
AsyncFromSyncIteratorPrototype 若干用例）；
`moon fmt --check`/`moon check` 0 warning、`moon test` 2842/2842、
三门禁全绿、neg-watch 真实新增假拒 0。

**方法论**：这 19 条与此前 12 条同性质——建立 [[Get]] 边界后，
原先被快读掩盖的「校验顺序 / close 边界 / host 契约」缺陷浮出
水面。先复发清零、再谈转绿，是章程要求也是唯一收口顺序。

## 6. CI 复核与两轮 19 / 20 条复发收口

`49491529694`（97e82a2）：**67,264 / 89,403 = 75.24%**，
相对 `ci_failures_49484165365.json.gz` 126 转绿 / 19 新失败。
19 条按 Step 2 ① 收敛为 3 组：`argument-effect-order.js`
的构造 helper 参数校验须先于 `Get(next)`；7.4.2 IteratorStepValue
的 abrupt 不跑 IteratorClose；`$262.IsHTMLDDA` 的
Annex B.3.7 nullish/toBoolean host 契约。已在 1e1fe50 修复。
（另有一次 `49489728913` 因 run(230) 的 MoonBit 工具链安装步骤
瞬时失败，248/249 批、分母 88,611 INCOMPLETE，按章程不得作为
口径，直接重跑。）

`49496869919`（1e1fe50）：**67,307 / 89,403 = 75.28%**，
相对 R38 基线 160 转绿 / 10 新失败；相对中间 run 63 转绿 /
20 新失败。集合分解：10 条是
`{drop,filter,flatMap,map,take}/this-non-object.js`，
另 10 条是同 5 个目录的 `get-next-method-throws.js`
（B 转绿后又红，属 Step 2 ① 复发）。

**同一个根因**：1e1fe50 把 `iter_record_next` 从
`call_iterator_method` 里移走后，构造 helper 完全不再执行
7.4.1 GetIteratorDirect 的 `Get(O,"next")`，于是
`get next` 抛错用例不抛；而 primitive receiver 也没有在
`Get(next)` 之前被 7.4.1 step 1 拦下，被投毒的
`Number.prototype.next` getter 抢先抛出。

**修复（R40 收口）**：`ch27_generic_helper` 建立
27.1.2.x 构造 helper 的定序层：
① `iter_is_object(it)` 守卫（primitive this → TypeError，
先于任何参数转换与 `Get(next)`）；
② mapper IsCallable / take-drop limit 的
`? ToNumber` + integral·非负·≤2^53−1 校验（NaN / 超限
→ RangeError，且不触碰 `get next`）；
③ `iter_record_next` 执行 GetIteratorDirect 的一次
`Get(O,"next")`，abrupt 原样传播；
④ 才 `helper_new`。`ch27_generic_consume` 顶部同样加对象守卫。
新增 `helper_limit` 用 `to_primitive_input` 的 Result 通道，
让 `valueOf` 抛出的 Test262Error 不被 `to_primitive` 吞掉。

本地：20 条待修全绿、160 条已转绿无回退、19 条旧复发无回退、
2,400 绿灯哨兵 0 变红；2,599 条定向批 3,287/3,287；
6,400 条全域对拍 0 真实新增回归；
`moon fmt/check` 0 warning、`moon test` 2842/2842、三门禁全绿。

## 7. 终局（run `49500169351`）

**67,335 / 89,403 = 75.32%**，249/249 批、`integrity: []`、
`excluded_batches: 0`、分母完整、ORPHANS 0、wall 593.2 s。
分项：language 13,852/20,428、built-ins 27,814/42,593、
annexB 663/1,376、harness 168/168。

`close_issue.py` 相对 `ci_failures_49484165365.json.gz`：
**178 转绿 / 0 新失败**，19 个静态 ID 的 `new` 全 0。
按 ID：I-012 −118、I-019 −30、I-017 −12、I-004 −12、
I-009 −4、I-003 −2。相对上一 run `49496869919`：
28 转绿 / 0 新失败，末轮 20 条全部确认清零。
本地预测（20 条定向 + 6,400 对拍）与 CI 实测一致。

两次「先清复发再谈转绿」的收口顺序都得到验证：
R39 的净收益不是来自某个 API 补齐，而是把 7.4.1
IteratorRecord 与 7.4.1 GetIteratorDirect 两个抽象层补齐后，
7 个调用点收口到唯一入口；复发全部是「补齐一层后，
原本被快读掩盖的定序错误浮出水面」。
