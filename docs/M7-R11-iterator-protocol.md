# M7-R11 — I-004 迭代器协议：从快照到规范协议 + 生成器 CEK 机器

> 有效 CI：run **48839870522**（sha `ed27332`），
> **49,373 / 89,403 = 55.23%**，75/75 batch，`excluded_batches: 0`、
> `integrity: []`，77/77 job success。相对 R10 基线
> `48771862926`（43,183 / 89,403 = 48.30%）：
> **6,190 转绿 / 0 新失败**（+6.92pp）。
> 代码链：`3bd0415` → `59f4d96` → `ed27332`（同分支顺序 CI 复核）。

## 1. 现象

R10 终局的失败清单里 `for-of/await-of` 相关模式占 **57.0%**
（26,337 / 46,220），`THROW:SyntaxError:parse` 中 2,594 条也属该家族。
I-004（8,935 条）与 I-019（7,216 条）的失败不是「某个语法分支没写」，
而是同一层基础设施缺失：引擎把可迭代对象**整体快照成数组**再遍历，
既没有 `GetIterator` / `IteratorStep` / `IteratorClose`，也没有
生成器对象。定向批（`emit_issue.py --issue I-004 --limit 1200`）
在修复后由 1,200 条中 689 条转绿，说明协议层是真正的杠杆点。

## 2. 根因（ecma262 main）

- **7.4.1 GetIterator / 7.4.2 IteratorStep / 7.4.3 IteratorStepValue /
  7.4.6 IteratorClose**：`next()` 必须按步调用，`done` / `value` 可以是
  throwing accessor；IteratorClose 在 throw completion 下**抑制**
  `GetMethod(iterator, "return")` 的异常（7.4.6 step 6-7）。
- **14.7.5.4 ForIn/OfBodyEvaluation** 与 **8.6.2.2
  IteratorBindingInitialization**：每次迭代一步，绑定初始化 abrupt 时
  关闭迭代器；rest 元素要收集剩余值。
- **13.3.6 ArgumentListEvaluation** 的 SpreadElement 用 GetIterator。
- **23.2.5.1.3** TypedArray 构造的 iterable 分支走
  IterableToList，不是 LengthOfArrayLike。
- **27.1.2** Iterator Helpers 是**惰性**的：`drop(1)` 用在无限 `next()`
  上必须能立刻返回 helper；把底层迭代器 drain 成 Array 会造成
  无界分配（CI 中 15 个批次 OOM / SIGTRAP）。
- **27.1.1.1 / 27.1.2.x**：%Iterator% 不可直接调用或构造，但**可派生**；
  helper 的 `next` / `return` 是自己的方法。
- **27.4.1**：GeneratorFunction 的 [[Call]] 不执行函数体，返回携带
  reified [[GeneratorContext]] 的生成器对象。
- **13.3.7.1 / 15.7.14 / 10.2.2 / 9.1.1.3.4**：SuperCall 是
  Construct(GetSuperConstructor(), argList, newTarget)，随后
  BindThisValue；派生构造器的 this 绑定状态在 super() 前为
  `uninitialized`。
- **27.4.2.1 / 20.2.1.1.1**：`CreateDynamicFunction(..., "generator", args)`
  产生 `name = "anonymous"` 的函数；%GeneratorFunction%.prototype 是
  %Generator.prototype%（可扩展的普通对象）。
- **25.2.2.9 / 23.2.5.1.1 / align-detached-buffer-semantics-with-web-reality**：
  `$262.detachArrayBuffer` 必须是真实状态变化；`byteOffset` 在 detached
  时返回 0，`indexOf` / `includes` 在 fromIndex 钩子 detach 后返回
  -1 / false；BigInt64Array 元素读取结果是 BigInt。

## 3. 修法（架构：参考 lumen 的分层，不迁移 JIT/FFI）

新增 `src/core/iterator.mbt`（协议层）、`iterator_helper.mbt`（惰性 helper）、
`gen_machine.mbt` + `gen_runtime.mbt`（CEK 机与 intrinsic 注册）。
层间只经公开接口交互：`iter_get` / `iter_step_value` / `iter_close` /
`iter_collect` / `ch27_make_iterator` / `ch27_generic_helper` /
`ch27_generic_consume` / `ch27_helper_next` / `ch27_helper_return`。

- 求值器、destructure、stmt_comp、ch20/ch22/ch23 统一改用协议层；
  `Ref` / `RefBase` 变为 `pub(all)` 只因生成器 CEK 的 continuation
  需要把 Reference 作为数据保存（MoonBit 类型系统要求）。
- 生成器用 **CEK 机 + 每个生成器对象一份 continuation 栈数据**
  （`RT.gen_frames`），挂起的生成器不保留 wasm 栈帧；这是 lumen
  stackful coroutine 思路在零依赖 wasm-gc 约束下的等价改写。
- SuperCall 走 `construct_newtarget`，显式 newTarget 让
  GetPrototypeFromConstructor 得到派生类原型；隐式派生构造器
  `constructor(...args){super(...args)}` 在字段初始化前完成
  BindThisValue。
- `host.detachArrayBuffer` 由 runner 的 `$262` shim 委托给引擎
  （INTERPRETING.md host hook），不修改任何 test262 文件。

## 4. CI 复核链与回归消解

| run | 结果 | 处置 |
| --- | --- | --- |
| `48829404903` | 39,647/71,403（15 批 integrity 排除），28 条新失败 | 定位到 `Iterator/prototype/drop/get-return-method-throws.js` 的无限迭代 OOM；改为惰性 helper |
| `48837287532` | 47,966/87,003（2 批排除），8 条新失败 | lazy helper 的 IsCallable 校验、String @@iterator 的 RequireObjectCoercible、继承 `next` 的 brand check 消除无限递归 |
| `48839870522` | **49,373/89,403，0 排除，0 新失败** | 有效终局 |

中间态出现的 36 条新失败全部在终局前转绿，按章程 Step 2 作为诊断
处理，未登记新 ID、未改动分母。终局 `issue_map.py` = 40,030 失败 /
20 个静态 ID / **ORPHANS 0**；`close_issue.py` 相对 R10 =
6,190 转绿 / 0 新失败，I-004 8,935 → **4,705**。

**常规 MoonBit CI run `48840993633` = success**（干净 checkout）。

## 5. 本地验证（章程规则 1：仅参考）

`moon fmt` / `check` / `build` 0 warning；干净 `moon test` **2139/2139**；
12,000 条 R10 通过用例 **12001/12001 零回归**；
36 条中间态新失败固定集全部转绿；六道门禁 + async `$DONE` shim 全绿；
batch 1/3/11/12/19/25 本地全批跑完且无 abort 标记。

## 6. 遗留风险

- I-004 仍有 **4,705** 条失败：异步迭代 / for-await-of 协议、
  IteratorClose 的部分边界、生成器 `yield*` 与 return/throw 的完整
  resumption 语义尚未实现（异步生成器刻意未投影到同步生成器对象，
  避免半实现产生错误可观测行为）。
- Iterator Helper 的 flatMap 仍是「子迭代整体收集后取第一个」的
  近似，未按 27.1.2.x 建模嵌套迭代器的 suspend/resume；
  通用 helper 的 `return` 未实现 SetUpIteratorCloseHandler 的
  完整 [[GeneratorContext]] 语义。
- 快照式 `ch27_make_iterator` 仍用于内建 Array/TA/String 迭代器，
  迭代中修改集合的实时性未按 24.1.3 建模。
- `construct_newtarget` 对 native-backed 构造器仍走
  `call_native_new`（无 newTarget 形参），派生内建的
  GetPrototypeFromConstructor 只对 Iterator 特判安装了派生原型。
- `$262.detachArrayBuffer` 仅实现 detach 状态与字节清空；
  resizable / immutable ArrayBuffer 与跨 agent 语义未实现。
- Temporal（I-002，7,764）按章程「一轮一事」留到下一轮；
  相关拆分文件暂存于工作区外，未进入本轮提交。
