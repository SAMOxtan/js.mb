# R45 复盘：Resizable ArrayBuffer 整层 + GetIterator(hint=async) + 视图状态单一真相源

> 只读分析 → 函数级修复 → 全域对拍。基准 CI `49679839763`：
> 68,735 / 89,403 = **76.88%**，20,668 失败，249/249 批，`integrity: []`。

## 一、选杠杆：按 feature 元数据做能力差集，而不是按目录名

用 `full_index.json.gz` 的 `features` 字段对 20,668 条失败做「失败率 × 规模」
排序，得到三块高密度缺口：

| feature | 失败 / 总数 | 失败率 | 判断 |
| --- | ---: | ---: | --- |
| `resizable-arraybuffer` | 918 / 936 | 0.98 | 整层未实现，单点补齐收益最高 |
| `Symbol.asyncIterator` | 541 / 544 | 0.99 | 生成器委托缺 hint=async |
| `Symbol.species` | 432 / 568 | 0.76 | 与 RAB 的 species 构造路径重叠 |

另有 906 条 `expected=THROW:SyntaxError:parse` 被推迟到运行期才报错
（893 条为 `$DONOTEVALUATE()` 被求值），已由深度研究产出 40 组产生式级
归因表 `r15_ids/r44/r45_root_causes.csv`，本轮未动，列为下一轮杠杆。

## 二、L1 · 7.4.1 GetIterator(hint = async)

`src/core/iterator.mbt` 新增 `iter_get_async`：先 `GetMethod(obj,
@@asyncIterator)` 并做 `IsCallable` 检查，非 nullish 但不可调用即
TypeError；方法不存在时回落 `GetMethod(obj, @@iterator)` 并标记
`CreateAsyncFromSyncIterator`。`gen_machine.mbt` 的
`KYieldStarOperand` 按接收者 kind 是否为 `AsyncGenerator` 选择
hint，`KYieldStar` 分支通过 `gen_yield_star_next` Await `next` 结果与
yielded value。

**诚实结论**：541 条定向用例仅 1 条转绿。协议层与定序正确了，但
CEK 的 promise 驱动 / abrupt 传播尚未贯通，540 条仍红。这一层是必要
前置，不是本轮收益来源，不能计入净转绿。

## 三、L2 · Resizable / Growable ArrayBuffer 整层

`ch25_structured.mbt`：
- `new_ch25` 解析第二参数 `options.maxByteLength`（可观测 [[Get]] +
  ToIndex，拒绝 NaN / 负 / 超 arena / 小于初始长度），写入
  `_maxByteLength`；
- `call_arraybuffer` 新增 `resizable` / `growable` / `maxByteLength`
  getter 与 `resize` / `grow` 操作，按 kind 做品牌检查、detach 检查、
  ToIndex、`newLength > maxByteLength` 与「SharedArrayBuffer 不可收缩」；
- `init_ch25` 在两类原型上注册 getter 与方法。

`builtins.mbt` 的 `ab_new_kind` 统一写入 `byteLength` 自身属性——
这是关键单点：此前 `new TA(arr).buffer` 的 lazy materialise 路径读不到
`byteLength`，导致 testTypedArray.js 的 `makeResizableArrayBuffer`
算出 `undefined * 2 = NaN`，一次打穿 51 条原本通过的用例。

## 四、L3 · TypedArray 视图状态单一真相源

`ch23_indexed.mbt`：
- `ta_view_len` 从 `_buf` / `_byteOffset` / `_tracking` / 当前
  `ab_size` 派生 [[ArrayLength]]，越界固定长度视图返回 0；
- `ta_resync_view` 在方法入口按派生长度刷新元素缓存（入口前先排除
  非 `ta_from_buffer` 创建的视图，避免 51 条回归）；
- `ta_write_one` / `ta_sync_elem` 把每个索引写、set / fill /
  reverse / copyWithin 的写同步回 Data Block；`.buffer` getter
  在已有 `_buf` 时先 `ta_sync_buffer`；
- `array_like_has` 对 TypedArray 接收者先 resync，使
  `Array.prototype.reduce.call(sample)` 在回调里 resize 后能观察到
  缩短的迭代（23.1.3.20 的 `HasProperty(Pk)` 逐步派生）。

`COMPAT.md` 所记 host 执行步预算由 8,000,000 提到 16,000,000：
`resize` 注册后 harness 激活 3 个新构造参数工厂，合法的 10,000 元素
`copyWithin` 安全用例否则会以 `InternalError` 截断。属 host policy，
不触碰测试文件、harness、超时、排除项与分母。

## 五、对账

| 检查 | 结果 |
| --- | --- |
| 全域对拍 9,152 条（4 批 × 2,288） | 真实新增回归 **0**、绿灯变红 **0** |
| 失败抽样 4,000 条 | 转绿 **483**（外推 20,668 → ≈ **2,496** 条） |
| RAB 918 条定向 | 转绿 **204**、仍红 714 |
| `Symbol.asyncIterator` 541 条定向 | 转绿 **1**、仍红 540 |
| 51 条新增测试面暴露 | 全部收口 → **0** |
| `moon fmt --check` / `moon check` | 0 warning / 0 warning |
| `moon test --release`（纯单测） | 2,376 / 2,376 |

外推数字需以终局 CI 为准；本地绿灯不销账，ISSUES.md 的 open / fixed
余额仍按 CI 基线记录。

## 六、下一轮

1. 906 条 early-error 漏拒（G01/G02/G04/G17/G22/G38 前六组 386 条，
   前四组结构性补齐可带动 >600 条），见 `r45_root_causes.csv` 与
   `fig_r45_*.png`；
2. async `yield*` 的 CEK promise 驱动（540 条）；
3. RAB 剩余 714 条里的 species 构造、out-of-bounds 索引与
   transfer/immutable 族。

## 七、CI `49694580154` 与 13 条复发收口

终局 CI：**68,948 / 89,403 = 77.12%**，226 转绿 / 13 新失败
（I-008 12、I-019 1）。三组根因与修复：

1. 10.4.5.5 [[Set]]：`set_prop_accessor` 增加整数索引 exotic 早分支，
   绕过原型链 setter；修掉 4 条 `internals/Set/indexed-value`。
2. 10.4.5.6 [[Get]]：新增 `ta_elem_at`，OOB 返回 undefined；
   `TypedArray.prototype.reduce` 移除循环内 resync（固定捕获
   [[ArrayLength]]），`reduceRight` 改走同一边界；修掉 8 条
   resize/detach 迭代族，同时保住 `Array/prototype/reduce/
   callbackfn-resize-arraybuffer.js` 的 [[HasProperty]] 语义。
3. 14.4.14 / 27.6.3.9：新增 `gen_delegated_throw`，调用委托迭代器
   `throw`、Await async 结果、传播 IteratorValue 的 abrupt，
   `done:false` 保留委托帧；修掉 1 条 async yield* 用例。

复核：13 条 701/701、51 条 739/739、RAB 918 定向 204 转绿、
9,152 条全域对拍 0 真实新增回归 / 0 绿灯变红、`moon fmt --check` /
`moon check` 0 warning、`moon test` 2376/2376。

## 八、终局 CI

`49699835316`：**68,975 / 89,403 = 77.15%**，249/249 批、
`integrity: []`、ORPHANS 0。相对 `49694580154` **27 转绿 / 0 新失败**
（I-008 12、I-019 9、I-009 4、I-017 2），13 条复发全部收口。
R45 合计 76.88% → 77.15%，净转绿 **240 条**。
