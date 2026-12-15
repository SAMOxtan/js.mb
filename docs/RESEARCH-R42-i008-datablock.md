# R42 · I-008 Data Block、长度跟踪视图与 Witness 研究报告

## 结论摘要

“2,896 条”可以精确复现，但它不是稳定、互斥的根因集合：它等于当前失败清单中 `TypedArray(1,264)+TypedArrayConstructors(688)+DataView(454)+ArrayBuffer(334)=2,740`，再把整个 `SharedArrayBuffer(156)` 排除出 I-008、划给 I-013 后的余额口径。若按 I-008 原文同时包含“共享 buffer”，候选集合是 3,397；差 501 又恰好是当前 `Atomics` 失败数。因此，2,896 应理解为“当前重归属口径下的工作余额”，不是可审计的天然根因簇。[1][2]

真正需要一次做对的不是给 DataView 补几个长度字段，而是把当前 `Obj.elems` 担任字节真相源的模型下沉为独立 Data Block 表，再让 TypedArray/DataView 成为带 offset、length/maxLength、detach 代际的视图。现有源码已直接暴露根因：`elems` 保存解包后的 `Value`，Atomics 也直接读写 `elems`；DataView 又在构造时缓存 `byteLength`，无法观察后续 `resize`。[3][4] 建议新增 `DataBlock` arena，而不是把原始字节塞进 `Value`；`Value::VObj` 不必增加变体，但 `Obj`、`RT` 必须扩展内部槽。

按严格能力域切分，2,740 条核心余额中高置信度直接依赖块模型的是 1,420 条（TypedArray 598、DataView 454、ArrayBuffer 284、TypedArrayConstructors 84）；另有约 858 条主要卡在构造/species/原型与描述符，334 条主要是迭代器或方法算法异常转换，它们会从 Data Block 改造中间接受益，但不能把收益冒充为 RAB 完成。现实的一次实现预计覆盖 **1,250–1,550 条**，乐观上限 1,700 条；若只做 RAB+DataView 而不迁 TypedArray，预计仅 **600–850 条**。验收必须以固定 2,896 ID 差集为准，不触碰分母、harness、超时或排除项。

## 一、只读边界、复算基线与“干净工作树”偏差

本次研究只使用 `python3`、`git status` 的只读查询和文件读取；没有执行 `emit_ids.py`、测试、构建、格式化、探针运行器或任何写 `src/host/` 的命令。为避免 Git 因目录属主写入 safe.directory 配置，命令使用进程内 `-c safe.directory=...`，没有修改全局或仓库配置。实际起始 HEAD 为 `0a92f90`。

**工作树在本研究开始前已经不是干净状态，且本次未恢复或覆盖它。** 只读检查显示：

| 路径 | 起始状态 | 本次处理 |
|---|---|---|
| `src/message_probe/main.mbt` | modified | 不读取以改写、不恢复、不暂存 |
| `docs/RESEARCH-R42-remaining56.md` | untracked | 保留原状 |
| `docs/RESEARCH-R42-i008-datablock.md` | 本报告新增 | 唯一新增产物 |

这意味着“工作树必须保持干净”的前提与现场不一致，但研究过程保持了**零新增修改**：除了唯一报告文件，不写任何其他文件。报告不以该预存修改作为证据，也不依赖它。

CI 基线可逐项复算：

```text
total_cases  = 89,403
passed       = 67,597
failed       = 21,806
pass_rate    = 75.61%
unique IDs   = 21,806
default 10,050 / strict 9,394 / async 1,981 / module 368 / raw 13
```

失败清单结构是 `failed_cases:[{id,actual,expected,...}]`，`id` 形如 `full-gap: <posix路径> [default|strict]`。解析时只按最后一个 `[mode]` 切分，避免路径中括号造成误分。I-008 的 2,896 不能在 gz 顶层字段找到，因为清单没有 issue ID；它由项目历史“路径+观测疑似聚类”口径间接定义。现有仓库没有可审计的 `issue_map.py` 或 `close_issue.py`，所以历史脚本无法逐行复核；本报告的候选集合完全由下列显式规则得到。

| 口径 | 路径规则 | 条数 | 解释 |
|---|---|---:|---|
| 当前核心余额 | `ArrayBuffer|DataView|TypedArray|TypedArrayConstructors` | **2,740** | 与用户给定 2,896 差 156 |
| 用户给定余额 | 核心余额但整个 `Atomics` 目录已划给 I-013 | **2,896** | 额外含 `SharedArrayBuffer` 156，不含 Atomics 501 |
| 宽口径候选 | 再加 `SharedArrayBuffer|Atomics` | **3,397** | 对应 ISSUES.md 的“共享 buffer”描述 |
| 额外固定长度 Tan 目录 | 再包含 14 个具体 Tan 顶层目录 | 3,453 | 仅敏感性检查，不采用 |

恒等式完全吻合：

```text
3,397 − 501(Atomics) = 2,896
2,896 − 156(SAB)    = 2,740
2,740 = 1,264 + 688 + 454 + 334
```

因此不能声称“I-008 客观只剩 2,896 条”。本报告把 **2,740 条**作为“核心 I-008 可审计集合”，把 **SAB 156 条**作为 RAB/SAB 交界集，合计 **2,896 条**作为用户余额；Atomics 501 条单列到 I-013 交界，不把同一条同时计进验收收益。

## 二、按引擎能力域而非 test262 目录重构聚类

路径目录只能作为证据入口，不能当根因。一个文件可能同时测试构造、species、越界和 detach，因此本报告给出两个口径：表 1 是**互斥实现优先级**，用于估算工作量；表 2 是**重叠能力标签**，用于发现一个改动可能连带影响的面。互斥分类按“块生命周期 → 视图边界 → 品牌/原型 → 数值转换 → 方法算法”的顺序判定，顺序本身就是工程优先级。

### 表 1：2,740 条核心集合的互斥实现分层

| 能力域 / 抽象操作面 | 条数 | 唯一文件 | 纯度判断 | actual 分布 | 代表用例 |
|---|---:|---:|---|---|---|
| R1 RAB 容量、`maxByteLength`、`resize`、长度跟踪 | 438 | 219 | 高；直接要求块容量及视图长度重算 | Test262Error 262 / TypeError 176 | `ArrayBuffer/options-maxbytelength-allocation-limit.js`；`TypedArray/resizable-buffer-length-tracking-1.js` |
| R2 分离、传输、slice、Detach 代际 | 482 | 241 | 中高；部分 slice 失败实为 species/构造 | Test262Error 424 / TypeError 58 | `ArrayBuffer/prototype/detached/detached-buffer.js`；`ArrayBuffer/prototype/slice/species-returns-same-arraybuffer.js` |
| R3 DataView 长度跟踪、witness、offset/length | 332 | 166 | 高；现有构造期缓存长度无法表达 auto 或 resize | Test262Error 310 / TypeError 22 | `DataView/custom-proto-access-resizes-buffer-invalid-by-length.js`；`DataView/byteOffset-validated-against-initial-buffer-length.js` |
| R4 TypedArray 多视图别名、回写、OOB | 168 | 86 | 高；直接证伪 `elems` 为元素真相源 | Test262Error 142 / TypeError 26 | `TypedArray/out-of-bounds-get-and-set.js`；`TypedArray/of/resized-with-out-of-bounds-and-in-bounds-indices.js` |
| R5 构造、species、newTarget、原型与描述符 | 858 | 437 | 低到中；许多是相邻品牌/属性根因，不是块表 | Test262Error 774 / TypeError 84 | `ArrayBuffer/Symbol.species/length.js`；`ArrayBuffer/prototype/Symbol.toStringTag.js` |
| R6 数值转换、舍入、clamp、字节序 | 68 | 34 | 中；编解码可能与块层相交但可独立修 | Test262Error 66 / RangeError 2 | `ArrayBuffer/toindex-length.js`；`TypedArray/prototype/fill/BigInt/fill-values-conversion-once.js` |
| R7 迭代器与批量方法算法、异常顺序 | 334 | 171 | 低；多数无需 RAB 也能修 | Test262Error 316 / TypeError 14 / SyntaxError 4 | `TypedArray/from/iter-access-error.js`；`ArrayBuffer/return-abrupt-from-length-symbol.js` |

R1+R2+R3+R4 = **1,420 条 / 712 唯一文件**，这是“Data Block 整层”的高置信度直接收益面；R5–R7 共 1,260 条是相邻债务。把 2,740 全说成 RAB 会重复历史上“按目录猜根因”的错误。

### 表 2：重叠能力标签（同一条可命中多个标签）

| 标签 | 命中条数 | 唯一文件 | 用途 |
|---|---:|---:|---|
| 字节序与标量读写 | 1,102 | 549 | 反映 DataView/TypedArray 方法测试面，不代表 1,102 条都是编解码缺陷 |
| 批量方法算法 | 1,928 | 950 | 表明方法层是最大噪声源 |
| 原型/描述符相关路径 | 2,138 | 1,070 | 主要是路径词命中，不能当纯度 |
| 构造/species/newTarget | 1,016 | 508 | 与 slice、transfer、TypedArray 派生构造重叠 |
| 越界/偏移/对齐 | 546 | 273 | 与 RAB、detach、DataView 高度重叠 |
| RAB 关键字 | 534 | 267 | 比互斥 R1 多，因为 resize 测试也命中方法名 |
| 长度跟踪/witness 关键字 | 462 | 231 | 包含普通 byteLength getter，仍需人工核验 |
| detach/transfer | 406 | 203 | 与 slice/species 重叠 |
| 数值转换/clamp | 312 | 156 | 可拆成独立 ToIndex/ToBigInt 工作项 |
| 多视图别名/回写 | 178 | 89 | 最直接证明块表缺失 |
| 迭代器 | 142 | 71 | 与 `from`/`values` 重叠 |
| SAB/Atomics 共享性（核心 2,740 内） | 178 | 89 | 多为 SharedArrayBuffer 构造与 DataView 对 SAB 的拒绝路径 |

`actual` 在核心 2,740 条中只有四种观测：

| actual | 条数 | 解读 |
|---|---:|---|
| `THROW:Test262Error:runtime` | 2,334 | 断言值、边界、别名或属性语义错误；消息主体未包含在失败清单中 |
| `THROW:TypeError:runtime` | 394 | 品牌检查、detach、receiver、不可构造/不可调用路径 |
| `THROW:SyntaxError:parse` | 6 | 明显不属于 Data Block；需转交语法/负测试归因 |
| `THROW:RangeError:runtime` | 6 | 可能是容量或索引边界，也可能只是错误顺序；无消息正文不能细分 |

把 SharedArrayBuffer 156 条并入后的 2,896 条，actual 为 Test262Error 2,604、TypeError 456、SyntaxError 6、RangeError 6；mode 为 strict 1,452、default 1,444。没有 async 变体。需要强调：失败清单没有完整 diff/stack，所谓“actual 消息分布”只能严格到 `THROW:ErrorType:phase`，本报告没有编造更细消息文本。

### RAB 与 SAB 的边界

RAB 高置信度集合包括 `resizable`、`maxByteLength`、`resize`、`length-tracking`、固定长度转换等测试；核心集合内约 438 条以 RAB 为首要根因。SAB 156 条并非都要等 Atomics：其中约 66 条命中 RAB/容量语义，38 条命中 detach/传输/构造边界，剩余大量是 SAB 自己的品牌、prototype、toIndex 与异常顺序。真正需要跨线程原子性、等待/唤醒与 agent 调度的能力应继续归 I-013；把 SAB 全放进 I-008 会让“DataView witness”任务偷偷背上并发运行时。

### 被错误归到 I-008 的根因

1. **语法错误 6 条**：`THROW:SyntaxError:parse` 不可能由块表修复，应重新归语法/负测试。
2. **species/newTarget/原型描述符约 858 条（互斥分层）**：例如 `Symbol.species`、prototype immutable、`invoked-as-accessor`。Data Block 可能改变 slice 的构造路径，但主缺陷是 intrinsic 与属性契约。
3. **迭代器和方法算法约 334 条**：TypedArray.from/of、reduce、find、sort 等错误顺序、闭包、迭代协议不是 witness。
4. **纯数值转换约 68 条**：ToIndex/ToIntegerOrInfinity、BigInt 转换、clamp 可独立实现。
5. **Atomics 501 条**：虽然操作 TypedArray，但共享内存语义与调度属于 I-013。
6. **负测试/特性检测类**：例如 `custom-proto-access-throws.js`、`TestTypedArray` 相关失败可能只是缺少 harness 构造对象；不能被算成 RAB 收益。由于失败清单不含源码正文，本报告不把这些文件硬归某一个替代 ID。

## 三、从规范第一性原理反推必须实现的抽象操作

当前 ecma262 main 已把 DataView 长度访问改造成 witness record。核心不是“缓存 byteLength”本身，而是**每次抽象操作只读取一次共享长度，再用同一份 witness 做越界检查与长度计算**，避免检查后 buffer 被另一 agent 改变。规范原文把 witness 定义为 `[[Object]]` 与 `[[CachedBufferByteLength]]` 两个字段；`GetViewByteLength` 仅在 `[[ByteLength]]` 为 `auto` 时用缓存的 buffer 长度减 offset。[5][6]

### 表 3：Data Block 整层的最小抽象操作契约

| 层 | 必须实现 | 现有状态 / 判断 |
|---|---|---|
| 7.4 Data Block / 内存模型 | `CreateByteDataBlock(length)`、`CreateSharedByteDataBlock(length)`、`CopyDataBlockBytes(dst, dstOff, src, srcOff, n)`、`GetValueFromBuffer(...)`、`SetValueInBuffer(...)`、`GetRawBytesFromSharedBlock(...)`、`RawBytesToNumeric(...)`、`NumericToRawBytes(...)`、`IsValidIntegerIndex(...)` | 当前只有 `Obj.elems` 与编解码助手；没有独立 block identity，也没有内存序参数。[3][4] |
| 25.1 ArrayBuffer | `AllocateArrayBuffer(constructor, byteLength, maxByteLength)`、`ArrayBufferByteLength(buffer, order)`、`IsDetachedBuffer`、`IsFixedLengthArrayBuffer`、`IsResizableArrayBuffer`、`IsSharedArrayBuffer`、`DetachArrayBuffer`、`CloneArrayBuffer`、`ArrayBufferCopyAndDetach`、`HostResizeArrayBuffer`、可选 `MakeIdempotentArrayBufferByteLengthGetter` | 仅有 detached 标记和 `byteLength` 属性；`maxByteLength` 未形成槽。[3][7] |
| 25.2 SharedArrayBuffer | `AllocateSharedArrayBuffer`、`IsGrowableSharedArrayBuffer`、shared length block、seq-cst 读取、grow 路径 | 当前 SAB 基本沿用普通 buffer；没有 shared block 与 order，并发正确性不可由当前实现保证。 |
| 25.3 DataView | `MakeDataViewWithBufferWitnessRecord(obj, order)`、`GetViewByteLength(viewRecord)`、`IsViewOutOfBounds(viewRecord)`、`GetViewValue`、`SetViewValue` | 当前在构造期把 `byteLength` 写入对象；getter 返回静态值，不能表达 `auto`。[4] |
| 23.2 TypedArray exotic | `AllocateTypedArray`、`InitializeTypedArrayFromArrayBuffer`、`TypedArrayByteLength`、`TypedArrayLength`、`IsTypedArrayOutOfBounds`、`IsValidTypedArrayIndex`、`MakeTypedArrayWithBufferWitnessRecord`、length-tracking 判断 | 当前 `length`、`_byteLength`、dense `elems` 三处近似视图状态，缺少单一真相源。[3][8] |
| 内部一致性 | block 代际、detach 代际、view revision、resize 事务、OOB 视图投影 | 现有 `_buf/_byteLength` 字符串隐藏槽不足以保证原子性。 |

规范中 `AllocateArrayBuffer` 在有 `maxByteLength` 时追加 `[[ArrayBufferMaxByteLength]]`，并要求可分配 `maxByteLength` 的 Data Block；实现可预留虚拟地址，也可以在无法预留时抛 RangeError。[7] 这对 MoonBit/WASM 很关键：若没有可靠 reserve/commit 原语，应采用“容量上限逻辑预留 + 实际字节惰性提交”的引擎内部模型，但不能把逻辑容量暴露成已初始化内容；扩容时必须显式零初始化新增字节。

`MakeIdempotentArrayBufferByteLengthGetter` 在当前抓取到的规范片段中没有完整条文，因此不能把它写成强制接口。若后续规范/实现需要 `length-tracking` getter 身份或优化路径，它可以作为 `ArrayBuffer.prototype.byteLength` 的可选内部包装；正确性的承重操作仍是 `ArrayBufferByteLength(buffer, order)` 与 witness，不是 getter 名称。

## 四、现有 MoonBit 架构能否承载：不是改 DataView，而是改真相源

### 4.1 当前架构的三条致命短路

**第一，TypedArray 的索引值直接位于 `Obj.elems`。** `Value` 是 VUndefined/VNull/VBool/VNum/VBigInt/VStr/VSymbol/VObj/VFunc/VNative 的闭合 enum；`Obj` 有 `props/keys/proto/extensible/kind/elems/getters/setters/holes/ns_module`。TypedArray 注释明确写“elements live in `elems`”，`ta_sync_buffer` 还要在读取 `.buffer` 时反向生成字节。[3] 这使同一块的两个视图不可能自然别名，也让数值解包后的 NaN payload、BigInt64 位模式和大整数范围难以稳定。

**第二，DataView 保存逻辑值而不是裸字节。** codec 助手最终对 buffer 的 `elems` 做 `VNum` 读写，DataView 构造时又把 `byteLength` 固定成属性。[4] 因此 `new DataView(ab, 0)`, `ab.resize(...)`, 再观察 `dv.byteLength` 的结构在现有表示里没有位置。

**第三，Atomics 直接操作 TypedArray `elems`。** 当前 `call_atomics` 取 `rt.objs[tid].elems`，对 `VNum` 做算术再写回。[4] 这意味着块迁移后如果只改 DataView，Atomics 会发生“视图看新块、Atomics 看旧 elems”的撕裂。即便 Atomics 余额归 I-013，R42 也必须为它保留 block 访问门面，否则不能完成安全迁移。

### 4.2 推荐对象模型

```text
RT
 ├─ objs : Array[Obj]                 // 只保存 JS 可观察对象与视图槽
 ├─ blocks : Array[DataBlock]         // 新增：append-only block arena
 ├─ block_bytes : Array[Array[Byte]]  // 或紧凑分段存储，BlockId 间接引用
 ├─ detach_gen : Array[Int32]         // 每块分离代际；视图另存 observed_gen
 └─ block_revision : Array[Int64]     // 每次 resize 单调递增；视图 OOB 状态可失效

Obj.kind = "ArrayBuffer" | "SharedArrayBuffer" | "DataView" | "Uint8Array" ...
ArrayBuffer 隐藏槽: block:BlockId, byteLength, maxByteLength?, detachKey, detached
DataView 隐藏槽  : buffer:ObjId, offset, length(auto|fixed), observedGen
TypedArray 隐藏槽: buffer:ObjId, offset, length(auto|fixed), arrayLength, observedGen
```

**不建议改 `Value` 增加 `VBlock` 或 `VBytes`。** JS 程序不能直接持有 Data Block 值，block 只由 ArrayBuffer/SAB 对象经内部槽引用；把它藏在 `RT` 的独立 arena 中更符合“块不是语言值”的第一性原理，也避免 GC、相等性、序列化、函数传参全面扩散。VObj 继续只携带对象 id 即可。

**必须改 `Obj`，但不要继续滥用 `elems`。** 当前 `elems` 同时服务 Array、TypedArray、bound arguments、primitive wrapper 等。[3] 建议增加强类型 private slot 区域（可用一个小 `Array[ViewSlot]` 或按 kind 的 side table），把 ArrayBuffer/DataView/TypedArray 的状态从通用 `props` 中移出。若 MoonBit 结构复制语义使原地更新成本敏感，沿用仓库既有“一元素 Array 作为共享单元”的约定。

**必须改 `RT`，因为 block 生命周期是 Realm 级而非某个 JS 对象级。** 新增 block arena、容量/长度账本、detach 代际与 shared-order 门面；不能把块放在全局 mutable static，否则破坏现有 Realm 隔离设计。[3]

### 4.3 需要改动的模块与迁移顺序

| 模块 | 必须改动 | 风险 |
|---|---|---|
| `src/core/value.mbt` | 扩展 `Obj`/`RT`；增加 block/view slot 类型与访问器；TypedArray 不再以 `elems` 为真相源 | 最高；触及所有属性访问，但无需改 `Value` enum |
| `src/core/ch25_structured.mbt` | ArrayBuffer/SAB/DataView 构造、resize、detach、slice、witness、Get/SetViewValue | 高；当前 1,706 行同时含 JSON，应拆出 `datablock.mbt`/`arraybuffer.mbt`/`dataview.mbt` |
| `src/core/ch23_indexed.mbt` | TypedArray 构造、buffer 构造路径、length/byteLength/byteOffset getter、索引 trapping | 最高；当前直接读 `elems` 并调用 `ta_sync_buffer` |
| `src/core/ch23_ta_ops.mbt` | 所有批量方法改为经 `ta_get/ta_set`，每次可能 detach/resize 的操作重新验证 | 高；I-008 收益与回归风险都集中于此 |
| Atomics 调用面 | 从 `elems` 改为 `GetValueFromBuffer/SetValueInBuffer` | 高；并发语义仍归 I-013，但数据通路必须一起迁 |
| JSON/结构化克隆/序列化 | 改为只观察字节，不依赖解包 Value | 中；避免 typed array 与 buffer 双向 sync |
| host / $262 | 只保留既有 `detachArrayBuffer` 等能力；不扩大 host API | 中；不得改测试接口 |

建议分四层而不是“一次大函数”：

1. `datablock.mbt`：block ID、字节分配、容量、resize、copy、detach 代际、内存序门面；不依赖 JS 对象层。
2. `arraybuffer.mbt`：ArrayBuffer/SAB exotic 槽与 25.1/25.2 抽象操作；不依赖 DataView 方法。
3. `view_witness.mbt`：DataView/TypedArray witness、长度、OOB、索引转换；只通过 block API 访问字节。
4. 现有 `ch23/ch25` 方法层：把直接 `elems` 访问全量替换为 `ta_get/ta_set/dv_get/dv_set`。

### 4.4 可实现性与覆盖区间

**可实现性判断：可行，但不是“两周小修”；它是核心表示迁移。** 不存在需要新增到 `Value` 的变体，也不要求真实线程调度即可先完成固定 ArrayBuffer、RAB、DataView witness 与单线程 TypedArray 别名；SAB 的跨线程 seq-cst、growable SAB、Atomics wait/notify 则需要 host/agent 能力，不能由纯字节表假装完成。

覆盖预测按下述可复算口径：

| 方案 | 预计转绿 | 依据 | 不承诺部分 |
|---|---:|---|---|
| 仅 RAB + DataView，TypedArray 仍用 elems | 600–850 | R1 438 + R3 332 = 770，扣掉其中 species/原型/特性检测重复 | 别名、TypedArray OOB、Atomics 仍红 |
| Block 表 + RAB + DataView + TypedArray 别名 | **1,250–1,550** | R1+R3+R4=938，再加 R2 中约 250–450 条 detach/slice/transfer 可直接受益，及部分 R6 | 858 构造/原型与 334 方法算法大部分不动 |
| 再顺带修块相关 species/构造顺序 | 1,500–1,700 | 在上一方案上吸收约 250–400 条 R5 | 纯语法 6、迭代算法、SAB 并发仍不在承诺内 |
| 声称覆盖 2,896 | 不推荐 | 其中至少约 1,192 条主要是原型、方法、转换或语法；SAB 并发另有 I-013 | 会形成虚假验收 |

区间不是“保证条数”：最终收益受失败清单中每个文件两条 mode、negative test 判定和现有 intrinsic 缺口影响。最可靠的验收口径是先固定本次 2,896 ID，再分别报告 block-direct 1,420 的子集转绿率与全体余额，不把 CI 总数下降全部归功于本任务。

## 五、“一次做对”的实现契约

### 5.1 模块分层与公开接口

建议内部接口保持窄而完整，不暴露给 JS：

```text
BlockId = Int32

datablock.mbt
  block_alloc(len:Int, max?:Int) -> Result[BlockId, Throw]
  block_len(id:BlockId, order:MemoryOrder) -> Int
  block_max(id:BlockId) -> Int?
  block_resize(id:BlockId, newLen:Int) -> Result[Unit, Throw]
  block_copy(dst, dstOff, src, srcOff, n) -> Result[Unit, Throw]
  block_read(id, off, type, order, littleEndian) -> Prim
  block_write(id, off, type, order, littleEndian, value) -> Result[Unit, Throw]
  block_detach(id) -> Result[Unit, Throw]
  block_generation(id) -> Int

arraybuffer.mbt
  ab_slot(objId) -> ABSlot
  ab_byte_length(objId, order) -> Result[Int, Throw]
  ab_is_detached(objId) -> Bool
  ab_is_fixed_length(objId) -> Bool
  ab_is_resizable(objId) -> Bool
  ab_allocate(ctor, len, max?) -> Result[ObjId, Throw]
  ab_copy_and_detach(obj, newLen?, preserve) -> Result[ObjId, Throw]

view_witness.mbt
  make_dv_witness(dv, order) -> DVWitness
  dv_view_byte_length(w) -> Result[Int, Throw]
  dv_is_oob(w) -> Bool
  ta_make_witness(ta, order) -> TAWitness
  ta_length(w) -> Result[Int, Throw]
  ta_is_valid_index(w, index) -> Result[Bool, Throw]
```

`MemoryOrder` 至少区分 `unordered` 与 `seq-cst`；在尚无真实线程时， Single-agent 实现可以让两者都走同一安全路径，但 API 必须保留 order 参数，避免 SAB 接入时全量改签名。

### 5.2 不可破坏的不变量

1. **单一真相源**：字节只存在 DataBlock；任何 TypedArray/DataView 都不得再把解包后的元素作为持久状态。
2. **视图三元组稳定**：每个视图同时保存 `(buffer, offset, length)`，其中 `length` 可为 `auto`；公开 getter 由 witness 计算，不缓存可变结果。
3. **witness 单次读取**：一次 `GetViewValue`/`SetViewValue` 或一次 TypedArray 方法步骤只读取一次 buffer 长度；后续边界判断与地址计算必须复用同一 witness。
4. **resize 原子性**：成功时长度、revision、新字节清零必须同时提交；失败时旧长度与旧字节完全不变。
5. **detach 单向性**：detach 成功后 block 不再可通过任何旧视图访问；代际不可复用。分离后所有视图操作按规范抛 TypeError，但 getter 是否有特殊返回必须按各视图条款执行。
6. **容量不是长度**：`maxByteLength` 只限制合法 resize，不暴露未初始化字节，不参与有效长度。
7. **OOB 视图不地址化**：长度跟踪视图缩到 offset 以下时成为 OOB；访问必须失败，不能把负长度或环绕偏移送去 memcpy。
8. **别名可观察**：同一 block 的两个视图读写必须立即互相可见；`.buffer` 访问不得触发有副作用的“同步”。
9. **检查顺序即语义**：receiver/brand → detach → index/offset 转换 → witness/OOB → value conversion 的顺序必须按各条款，不得为了代码复用合并。
10. **Realm 隔离**：block arena 属于 RT；不得用进程全局缓存 block、detach key 或 length getter 身份。

### 5.3 零回归红线目录

以下区域应纳入“改动必须可解释”的回归门禁；本报告不修改测试或门禁：

- `test/built-ins/Array/`、`test/built-ins/Object/`、`test/built-ins/Function/`：Obj 槽变化最容易伤到通用属性模型。
- `test/built-ins/Proxy/`、`test/built-ins/Reflect/`：视图 exotic 与通用 trap 顺序不能互相污染。
- `test/built-ins/JSON/`：序列化应观察字节，不得因 block 迁移改变 typed array JSON 行为。
- `test/built-ins/TypedArray*/`、`DataView/`、`ArrayBuffer/`、`SharedArrayBuffer/`、`Atomics/`：核心功能区，既看转绿也看新红。
- `test/language/statements/for-of*`、`test/built-ins/Iterator*/`、`test/built-ins/*/Symbol.iterator`：Iterator 惰性视图问题不得被误纳入本次块层。
- `test/built-ins/Temporal*/`、`RegExp/`、`Temporal`：这些大簇与本次无关，任何数量变化都应先解释共享基础设施影响。
- `test/built-ins/Proxy` 的 `revoked`、`defineProperty`、描述符与 `delete` 回归：不得把隐藏槽投影成用户可见 own property。

### 5.4 验收协议

1. 冻结本次输入：CI run `49526364457`、sha、89,403 分母、21,806 失败、2,896 工作余额；验收报告必须记录这些数字。
2. 分别给出四个互斥指标：block-direct 1,420 的转绿数；SAB 156 的转绿数；用户余额 2,896 的转绿数；全量 21,806 的净变化。
3. 验收目标按 **1,250–1,550** 判定“一次做对”；低于 1,000 说明仍是局部 RAB/DataView 补丁；超过 1,700 必须逐条核验，很可能混入了原型或方法层收益。
4. 不得把新失败藏进 async、module、skip、xfail、超时或排除项；分母固定 89,403。
5. 白盒不变量测试至少覆盖：双视图回写、resize 后长度跟踪、缩容成 OOB、扩容零初始化、resize 失败回滚、detach 后各访问、witness 单次长度读取、DataView auto/fixed 两种长度、TypedArray length-tracking、NaN/BigInt64 位模式。
6. 只有 block-direct 集转绿且红线目录 `new=0`，才能把 I-008 标记为“RAB/DataView 核心完成”；由于仍有原型、方法与 SAB 并发债务，不能据此关闭整个 I-008。

## 六、实施判断与最终建议

**最优策略不是按 `ch25_dataview.mbt` 文件名修 DataView，而是先建立 block ABI，再迁移现有读取点。** 第一优先级是 `CreateByteDataBlock`、block identity、detach 代际与 fixed RAB；第二优先级是 DataView witness 与 auto length；第三优先级是 TypedArray 从 `elems` 迁到 block；第四优先级才是 transfer/slice 与 SAB order。原因很简单：DataView 只有约 454 条，而 TypedArray 族有 1,952 条；只修 DataView 永远无法验证“多视图非实时别名”这一 I-008 的核心假设。

**不要为了覆盖数字提前吞下 I-013。** SAB 156 条可纳入本次余额，但其中只有 buffer 结构与普通长度语义适合本任务；真正 growable shared、Atomics wait/notify、agent 调度应保留独立接口和验收。把 Atomics 501 条算入 I-008 会夸大本次范围，也会掩盖并发调度缺口。

**不建议修改 Value enum，但建议把“隐藏字符串槽”升级成类型化内部槽。** 当前 `_buf`、`_byteLength` 一类属性字符串既难审计，又可能与用户属性命名空间冲突。ViewSlot/ABSlot 应由模块私有访问器维护，不出现在 `ownKeys`、Proxy trap 或普通 Get/Set。

**最重要的风险是回归而非分配器。** 一次 memcpy/resize 函数并不难；难的是 `ch23_indexed.mbt`、`ch23_ta_ops.mbt`、`ch25_structured.mbt` 中大量直接 `elems` 访问都暗含“视图即数组”的旧假设。迁移应采用编译期可搜索的门面：删除公开 `elems` 直访后，逐个调用点改成 `ta_*`/`dv_*`；在全部调用点迁完前，不允许通过缓存属性维持临时同步，否则会形成第二真相源。

最终建议以 **1,250–1,550 条**作为可信、可验收的“一次做对”目标：这是 Data Block、RAB、DataView witness 与 TypedArray 别名共同完成的直接收益区间。2,896 是余额口径，不是本任务可诚实承诺的覆盖上限。

## 引用来源

[1] /data/workspace/js.mb/tools/t262/ci_failures_49526364457.json.gz
> `{"total_cases":89403,"passed":67597,"failures":21806,"pass_rate":75.61}`

[2] /data/workspace/js.mb/ISSUES.md
> `I-008 | open | 4936 | TypedArray / DataView / ArrayBuffer 共享 buffer`

[3] /data/workspace/js.mb/src/core/value.mbt
> `Objects, functions and environments live in an arena and are referenced by integer ids; all mutable state sits inside Map/Array references`

[4] /data/workspace/js.mb/src/core/ch25_structured.mbt
> `// 25.2 / 25.3 ArrayBuffer / SharedArrayBuffer.`

[5] https://read262.jedfox.com/structured-data/dataview-objects/
> `A DataView With Buffer Witness Record is a Record value used to encapsulate a DataView along with a cached byte length of the viewed buffer.`

[6] https://read262.jedfox.com/structured-data/dataview-objects/
> `GetViewByteLength takes argument viewRecord ... Return byteLength - view.[[ByteOffset]].`

[7] https://tc39.es/ecma262/pr/3689/multipage/structured-data.html
> `If maxByteLength is present ... Append [[ArrayBufferMaxByteLength]] to slots.`

[8] /data/workspace/js.mb/src/core/ch23_indexed.mbt
> `fn ta_sync_buffer(`

[9] /data/workspace/js.mb/src/core/ch23_ta_ops.mbt
> `%TypedArray%.prototype methods ... elems is`

[10] /data/workspace/js.mb/COMPAT.md
> `ArrayBuffer / SharedArrayBuffer now reject requests above the arena's`
