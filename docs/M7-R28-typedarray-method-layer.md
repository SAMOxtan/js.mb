# R28：%TypedArray%.prototype 方法层重建（lumen 分层迁移 + ecma262 条款）

## 1. 起点与选债

CI 基线 `49250464159` = **64,313 / 89,403 = 71.94%**，
78 转绿 / 0 新失败，无复发、无 blocked。

按章程 ③ 做桶内再聚类（方法论审计 ③′：兜底一票否决 ∧ p1 ≥ 0.90 ∧
c4 ≥ 0.60，大杂桶不按裸条数盲选）：

| 层 | 条数 | 说明 |
| --- | ---: | --- |
| I-008 全桶 | 3,612 | TypedArray/TypedArrayConstructors/DataView/ArrayBuffer/SharedArrayBuffer |
| `TypedArray/prototype` | 1,820 | 38 个五级方法族 |
| 14 个未注册方法族 | 796 | 本轮定向集，纯度最高的单一缺口 |

其余 241 条残余以 `implements ArrayBuffer.prototype.resize`、
`$DETACHBUFFER` 负例为主，属 resizable-arraybuffer 横切能力域，
不在本层内，硬修只会得到补丁式反复。

## 2. 深度研究结论（3 个并行子智能体）

- **语义根因分层**：I-008 的 1,820 条分布在 38 个方法族，没有单一
  巨量簇；真正的共性是「%TypedArray%.prototype 只注册了 18 个方法」，
  即缺的是一整层算法分派，不是某一个用例族。
- **lumen 精读**：`crates/lumen/src/builtins/typedarray.rs` 的
  `ta_native` 用单一分派 + 共享 helper（`require_cb`、`ta_read`、
  `ta_store`、`TaInfo`、`ta_species_create`、`rel_index`），
  每个 23.2.3.x 算法独立闭包但共用 ValidateTypedArray 前置。
  lumen 侧建议最该迁移的是「对象内部方法 + exotic 分派」连带
  「数组元素存储」；js.mb 用字符串存属性标志、靠约定区分 Array 与
  TypedArray 是成片失败的架构来源。不可直接迁移：NaN-boxing、
  裸指针、`Rc<RefCell>`、线程局部、JIT 镜像。
- **方法论审计**（`methodology_audit.md`）：本地绿灯到 CI 计分之间
  仍有 6 条缝；最小充分验证协议 7 道门禁 90–150 秒；
  `close_issue.py` 不校验分母、`pick_debt.py` 默认旧 manifest、
  `ORPHANS: 0` 因 I-021 兜底恒真。核心判断：**引擎可以错，测量不能错**。

## 3. 修复（分层，不做逐例硬编码）

**新增 `src/core/ch23_ta_ops.mbt`**（本层唯一拥有算法实现的文件）：

| 抽象操作 | 条款 | 作用 |
| --- | --- | --- |
| `ta_validate` | 23.2.5.1.1 | [[TypedArrayName]] 品牌 + detached buffer 检查，所有方法共用前置 |
| `ta_require_cb` | 23.2.3.x | callback 必须 callable，且在长度/索引运算之前 |
| `ta_rel_index` | RelativeIndex | 负索引从 len 回数并 clamp |
| `ta_index_order` | 23.2.3.x | 正/逆序索引序列，避免每处手写循环 |
| `ta_create_like` | TypedArrayCreate | 同元素类型构造，change-array-by-copy 不读 @@species |
| `call_ta_ext_method` | 23.2.3 | 15 个算法的单一分派入口 |
| `ta_ext_method_names` | — | 本层拥有的名字，供注册层消费 |

实现的算法：`every`、`some`、`find`/`findIndex`/`findLast`/
`findLastIndex`、`reduceRight`、`lastIndexOf`、`copyWithin`、
`toReversed`、`toSorted`、`with`、`toSpliced`、`toLocaleString`、
`Symbol.toStringTag`（getter）。

**`ch23_indexed.mbt` 只做两件事**：把 `call_ta_method` 末尾的
`not_impl` 换成 `call_ta_ext_method(...)`，以及把
`ta_ext_method_names()` 追加到注册数组、注册 `@@toStringTag` getter。
模块间只通过公开接口交互，ch23_ta_ops 不碰注册、ch23_indexed 不碰算法。

**两处共性根因（不在新层内但被本层暴露）**：
1. 23.2.3.x 算法是 23.1.3.x 算法换用 [[ArrayLength]]，
   **保留可选 thisArg**；初版按「TypedArray 无 thisArg」删掉，
   16 条 `thisArg becomes the predicate this` 立刻证伪。
2. 23.2.6 ToBigInt64/ToBigUint64：**BigInt 视图的每个元素必须是
   BigInt**，读取也返回 BigInt。`ta_convert` 原先对 numeric 输入存
   `VNum`，使 `new BigInt64Array([1,2])[0]` 返回 `1` 而非 `1n`，
   连累 BigInt 变体的 every/find/reduce* 族。改用 `dv_big_wrap`
   （精确 mod 2^64 环绕）+ `dv_u64_text` 产出规范十进制文本；
   需要传播强制转换错误的调用方走 `ch21_bigint_value` 检查。

对照 lumen 的 `ta_native` 单分派+共享 helper 结构做 MoonBit 重写，
值表示用 `Value`/`RT`/`Flow`，不是 Rust 结构的逐行翻译。

## 4. 验证（本地仅参考，CI 为准）

- `moon fmt` / `moon check`（0 warning）/ `moon build`：全绿
- `moon test`：**2842 / 2842**
- **796 条定向集：555 转绿 / 241 仍失败**（23 秒，三次迭代：
  529 → 547 → 555）
- **4,113 条回归哨兵**：625 失败中 624 条能在 CI 基线找到；
  唯一「新增」1 条 `Date/prototype/setDate/arg-to-number.js [strict]`
  经 `git stash` A/B 确认 HEAD 版本同样失败，属既有本地/CI 口径差异，
  **真实新增回归 0**
- 常规五门禁：`run.py --verify`、`p2/verify.py`、`module/verify.py`、
  `verify_charter.py`、`verify_async_shim.py` 全绿

纪律：accept 前用隔离批（796 条单文件、1 条单文件）与逐条独立
`evaluate` 消息探针双通道，不用合批绿灯作销账依据（R26 假绿事故）；
回归判据机械化为「本地失败集 ⊆ 上一轮 CI 失败集」，差集再 A/B。

## 5. 章程口径

本轮无 ID 销账，open **20** / fixed **6** / blocked **0** / regression 0。
分母 89,403、排除项（staging 2,769 + intl402 6,842）、
测试文件与 harness 均未改动。71.94% ≠ 100%，未合 main。

**待新 CI run 复核**：相对 `ci_failures_49250464159.json.gz` 跑
`close_issue.py`，验收定向集转绿、`new = 0`、`integrity: []`。
