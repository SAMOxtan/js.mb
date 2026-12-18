# R77 深度推进：三处根因一起修复

## 一、选杠杆

用 `fast_stats.py --near-full-red`（新分析链路，0.3 s）在基线 `50207124452`
（84.59%，75,624/89,403）上得到四大近全红族：
`Proxy` 658/924、`iterator-chunking` 146/164、`ShadowRealm` 124/124、
`Symbol.matchAll` 104/126。选 `iterator-chunking`：单一 feature、生成矩阵
（80 chunks + 84 windows 文件，约 40 唯一模板 × default/strict）、
`intrinsic_attrs.mbt` 已登记 `name`/`length`（row 240/254）但
`init_ch27` 从未把方法装到 %Iterator.prototype%，是典型「装机未接线」薄层。

## 二、三处根因（会师后一起修）

### 1. chunking 整层（`ch27_chunk.mbt` + 两处接线）
- `call_iterator_method` 前置 `chunks`/`windows` 分支；`init_ch27` 加 `def`。
- 一个惰性 helper 状态机复用现有 `%IteratorHelperPrototype%`
  （`IteratorStatic.next`/`return`）、`_phase`、`iter_record_next` /
  `iter_step_value` / `iter_close`，不重排 observable Get。
- 规范定序：非对象 this → size 已是 Number（**无 ToNumber 强制**，TypeError）→
  integral（TypeError）→ `[1, 2^32-1]`（RangeError）→ undersized →
  校验失败仍 `IteratorClose` 且**屏蔽 close 的 abrupt** → GetIteratorDirect
  （一次缓存 Get(next)）→ CreateIteratorFromClosure。
- chunks = 满即 flush、尾块允许不足；windows = 满则滑窗、
  `allow-partial` 只在耗尽时 yield 一次尾窗（**yield 前清空 buffer**，
  否则下一次 resume 见同一非空 buffer 无限 yield，Array.from 直接 OOM）——
  演练 SIGTRAP / V8 heap OOM 定位。
- abrupt step 直接完成 generator、**不** IteratorClose；resume 时 `return`
  转发到底层；phase 3 短路。

### 2. `{ __proto__: X }` 字面量（跨族根因，`interp.mbt`）
12.2.6 PropertyDefinitionEvaluation 规定非 computed 的 `__proto__` 且值是
Object/Null 时执行 `[[SetPrototypeOf]]`，**不是**数据属性。引擎 EObject
的 `PropKV` 一律 `set_prop`，own 的 "__proto__" 数据属性遮蔽 Annex B
存取器，导致 `Object.getPrototypeOf(o) === X` 为 false、
`o.chunks` undefined。修复只在 `PropKV` 分支按 12.2.6 分流；
`["__proto__"]` / method / accessor 仍走普通 CreateDataProperty。
影响面实测：134 个 case 含该字面量，96 红；68/70 在
`Iterator/prototype`，另 28 红散布 object/super/Error/zipKeyed。

### 3. AsyncGeneratorYield 的 Await（Step 2 ① 复发收口，`async_gen.mbt`）
R76 把 `async_iter_next_value` 的 value-await 限定回
AsyncFromSyncIteratorContinuation（7.4.x IteratorStepValue 正确语义），
37 条 Array.fromAsync 转绿，但 12 条生成模板
`yield-promise-reject-next-for-await-of-async-iterator` 从绿变红。
根因不是 R76 改错，而是 27.6.3.8 的 `Await(value)` 从未在
AsyncGeneratorResolve 边界实现：`yield Promise.reject(err)` 被包成
`{ value: Promise.reject(err), done: false }`，旧 for-await-of 的二次 Await
一直掩盖这个洞。在 `agen_enqueue`（同步启动）与 `agen_run_job` 两处
settling 前加 `agen_yield_await`，Await 后再 settle；abrupt Await 变为
capability rejection。用户自定义 async iterator 的 `next()` 不经此层，
所以 `Array.fromAsync` 的不 flatten 语义不受影响。

## 三、演练中推翻的判断

- `function* k(){ for(let i=0;i<3;++i) yield i; }` 的值全是 undefined：
  引擎 generator CEK 恢复时 for 循环 let 绑定未保持，属**既有缺陷**，
  与 chunking 无关。粗估 195 个 case 含 generator+for、122 红，
  登记为下一轮候选杠杆（需先做状态机级演练）。
- `array_elems` 返回共享引用；chunking 的 buffer 直接 push/pop 有效，
  不需要 set_prop 写回（曾误判为副本）。

## 四、纪律

未改测试、harness、420 s 超时、排除项与分母 89,403；
未缩集、未 xfail、未新增依赖。全域 9,152 抽样对拍与固定 ID 差集
作为零回归与收益口径。
