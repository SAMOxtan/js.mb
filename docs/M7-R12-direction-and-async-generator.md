# M7-R12 — 方向重选：从「最大目录」到「最大同根因」，落地 27.6 AsyncGenerator

> 有效 CI：run **48846172520**（sha `e391a0e`），
> **50,371 / 89,403 = 56.34%**，75/75 batch、`excluded_batches: 0`、
> `integrity: []`、77/77 job success。相对 R11 基线
> `48839870522`（49,373 / 89,403 = 55.23%）：
> **998 转绿 / 0 新失败**（+1.11pp）。

## 1. 为什么重新选方向

按目录看，最大失败簇是 `test/built-ins/Temporal`（7,764），
工作区外还暂存了 1,755 行的 Temporal 拆分实现。惯性做法是把它接上，
但**先做了实测再决定**：接入后跑 7,780 条 Temporal 固定集，
只有 **741 条转绿**，仍有 7,040 条失败。也就是说这堆实现只吃下
9.5% 的最大目录，不构成巨量提升。接线已回滚，文件保留在
`r11_probe_assets/temporal_next/` 供后续按需取用。

## 2. 深度分析（不是凭目录猜）

### 2.1 消息级普查

`tools/t262/message_probe.py --n 2400`（按 `actual` 分层抽样）
对 2,403 条失败跑真实 harness 并打印断言消息，归一化聚类结果：

| 消息簇 | 条数 | 主要去向 |
| --- | ---: | --- |
| (no message / parse-phase) | 591 | SyntaxError:parse |
| `TypeError:undefined is not a function` | **233** | language/expressions 76、statements 60、TypedArray 28 |
| `Test262Error:Expected SameValue(...)` | 112 | 通用断言 |
| `Test262Error:Expected a TypeError to be thrown` | 85 | 负向用例 |
| `ReferenceError:Proxy is not defined` | 61 | Proxy / ShadowRealm |
| `TypeError:iterator.next is not callable` | 35 | 迭代器协议 |
| `TypeError:builtin 'Temporal...' is not implemented` | 10+ | Temporal 骨架 |

最大运行期消息簇 `undefined is not a function` 的 257 条样本里，
**88 条落在 `class/dstr`**（48 `statements/class/dstr` + 40
`expressions/class/dstr`），源码模板高度统一：
`static async *m([pattern]) { ... }` 或 `static * #m(...)` 经
`static get m(){ return this.#m }` 暴露，然后 `C.m(args).next().then(...)`。

### 2.2 探针证伪了「私有元素缺失」的直觉

```
private getter        => function
private field #x=7    => 7
private own keys      => 1
sync *m().next()      => n=1
async function* g()   => typeof it.next == function
static async *m()     => typeof C.m([1]).next == undefined   ← 唯一断点
```

私有字段、私有方法、私有 getter、同步生成器方法**都已正常工作**。
真正的断点是 `call_value` 里 `method_is_generator(MKAsyncGenerator)`
返回 false，且 `mark_gen_method` 明确写了「AsyncGeneratorMethod 刻意
不投影」（R11 为避免半实现留的口子）。于是 `async *m` 被当普通
async 函数执行 → 返回 Promise → `.next` 是 undefined →
`undefined is not a function`。

### 2.3 量化：同一根因的并集

穷尽扫描 40,030 条失败源码与路径：

| 信号 | 条数 |
| --- | ---: |
| `async-iteration` feature / AsyncFromSyncIterator | 4,352 |
| `async-gen` / `AsyncGenerator` 路径 | 3,839 |
| `async *` 语法 | 2,224 |
| `for-await-of` | 1,142 |
| **并集（去重）** | **4,469** |

并集的三级目录：for-await-of 1,142、statements/class 965、
expressions/class 963、expressions/async-generator 528、
statements/async-generator 258、expressions/object 239。
结论：**27.6 AsyncGenerator 对象层缺失**是当前最大的可单次修复
同根因，规模是 Temporal 实测收益的 6 倍，且与 R11「迭代器协议」
同属一层基础设施，可复用已建好的 CEK 机与 Promise 微任务队列。

## 3. 修法（高内聚低耦合）

新增 `src/core/async_gen.mbt`（129 行），只负责 AsyncGenerator
的 brand、capability 包装与 enqueue job；CEK 机
（`gen_machine.mbt` / `gen_runtime.mbt`）与 Promise 作业队列
（`ch27_control.mbt`）各守自己的边界：

- `gen_create(..., async_gen : Bool)` 用 kind 参数选择
  `"Generator"` / `"AsyncGenerator"` 品牌与原型，共用同一份
  FunctionDeclarationInstantiation + bind_params 路径，无重复分配。
- `agen_enqueue` 造一个普通 `PromiseJob` 记录（`_kind =
  "async-generator"`），压入 `rt.jobs` FIFO；`ch27_run_job` 按
  `_kind` 分派到 `agen_run_job`，后者调一次 `gen_next` 再用
  `ch27_settle` 兑现/拒绝 Promise。
- `ch27_run_job` 只加一个分支；`call_value` 在同步生成器分支之前
  检查 `_is_async_generator`；`mark_gen_method` 把
  `MKAsyncGenerator` 投影到该独立品牌，两个生成器品牌互斥。
- `init_gen` 调 `init_async_gen` 注册
  `%AsyncGenerator.prototype%.next/return/throw/@@asyncIterator`
  与 `AsyncGeneratorFunction.prototype` 链接。
- `native_dispatch.mbt` 按 `"AsyncGenerator.prototype."` 前缀路由。

语义依据：27.6.1.1 / 27.6.1.3 / 27.6.1.4、9.5 Jobs、
27.2.1.2 HostEnqueuePromiseJob、15.6 / 15.7 MethodDefinition。

## 4. 验证

- **CI**：`48846172520` = 50,371 / 89,403 = 56.34%，
  `close_issue.py` 相对 R11 = **998 转绿 / 0 新失败**，
  I-004 4,705 → 3,921（−784）、I-019 −179、I-018 −35。
  与本地 4,469 条固定定向批的 **998 转绿**完全一致。
- **探针**：`.next().then` 链观察到 `after:1`、`v:7:false`、
  两步 yield `a:1 / b:2:false`；同步生成器与普通 async 函数不变。
- **本地（章程规则 1：仅参考）**：`moon fmt/check/build` 0 warning，
  干净 `moon test` 2139/2139，12,000 条基线通过用例
  12001/12001 零回归，六门禁 + async shim 全绿。

## 5. 遗留风险与下一杠杆

- 4,469 条方向集里仍有 3,471 条失败，最大剩余簇是
  **for-await-of 1,142（全部 `SyntaxError:parse`）**，
  其次 `expressions/async-generator` 528 +
  `statements/async-generator` 258、class 两处 1,088。
  这些属**语法与异步迭代协议层**（for-await-of 产生式、
  AsyncFromSyncIterator、GetIterator with hint=async、
  await 每个 IteratorResult），不是对象层能解决的。
- `async function* g()` 声明仍走同步生成器品牌（未投影到
  `_is_async_generator`），本轮为守零回归未动；规范上应与
  AsyncGeneratorMethod 统一，留待语法层那一轮一起处理。
- AsyncGenerator 的 `return` / `throw` 复用 `gen_next` 的
  completion 处理，未实现 27.6.1.3 中 AsyncGeneratorResolve 对
  thenable IteratorResult 的完整排队语义；`AsyncGeneratorPrototype`
  的 57 条专用用例仍失败，如实计入 failed。
- Temporal 拆分实现（741 条实测收益）、Proxy（61 条
  `ReferenceError:Proxy is not defined` 及其 607 条目录失败）
  是后续独立聚类，按「一轮一事」不在本轮处理。
