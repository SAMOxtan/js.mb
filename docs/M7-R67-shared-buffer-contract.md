# R67：恢复整数视图 Data Block 读取而不复发 42 条的修复契约

## 执行摘要

结论一：R66 的“Atomics 读缓存与 buffer 解码不一致”假设，**作为“28 条新红的根因”被推翻**；作为“放开整数视图实时解码后可能复发 14 条 Atomics BigInt 用例”的局部风险，则**成立但表述不准确**。精确失配不是 `dv_u64_text` 与 `to_string` 的文本差异，而是 `atomics_big_op`（`src/core/ch25_structured.mbt:1761`）在 `cur = match elems[idx]`（:1770）读取视图缓存；该缓存若由 `new BigInt64Array(buffer)` 构造时解码，或由 `ta_resync_view` 填充，`BigUint64Array` 会走 `ta_read_elem`（`ch23_indexed.mbt:532`）产生 `VBigInt(dv_u64_text(...))`，而 `atomics_big_text` 对 Int64 负数再调用 `to_string`（:1749）。两者在同一个负 `Int64` 位型上分别给出无符号十进制与有符号十进制，`cur` 与 `control[0]` 必然不同。最直接的断言是 `Atomics/*/bigint/good-views.js` 对每种 BigInt 视图比较 `Atomics.load(control,0)` 与 `control[0]`；对 `BigUint64Array`、位型负数场景会失配。

结论二：28 条新红不是“整数视图未实时读取”这一单点，而是 R65 把整数视图退回缓存后，既有写路径的错误被重新暴露。四类是：① `ta_sync_elem` 对 `at+bp > ab_size` 静默返回，造成越界/缩短缓冲期间缓存与 Data Block 分叉；② `reverse`/`copyWithin` 先读缓存再同步，且未按 Data Block 的跨视图语义取值；③ `sort` 对缓存排序后才有条件写回，比较器可增长/缩短缓冲，排序快照与最终 slot 不一致；④ `subarray`/同缓冲 `set`/`DataView` 写入后，旧缓存未失效。仅“让 Atomics 全走 `ta_elem_at`”无法拿回 28 条。

结论三：可以做到“整数视图有真实 buffer 即解码 + Atomics/sort/reverse/copyWithin/fill 均通过统一读写门 + 所有写路径统一同步”，但这不是把 `live_float` 改成 `true` 一行；最小正确集是三层契约：**Data Block 是唯一权威存储；`elems` 是带版本号的可丢弃缓存；Atomics 是共享内存的同步读写门而不是缓存门。**按本报告的 7 个函数改动与顺序实施，目标为 28 条转绿、42 条零复发、89403 分母不变。

## 一、假设验证：失配确实存在，但不是 28 条新红的原因

### 1.1 精确失配值、视图与断言

`ta_read_elem` 对 64 位 BigInt 视图从字节构造 `Int64` 后返回：

```moonbit
VBigInt(ch21_int64_to_radix(iv, 10))
```

现有实现注释甚至明确记录该函数本来是为避免 `filter/BigInt/values-are-not-cached.js` 比较 `42` 与 `42n`，因此它从一开始就是“按 ContentType 返回 BigInt”的规范解码路径。对 `BigInt64Array`，位型 `0xFFFFFFFFFFFFFFFF` 的文本是 `-1`；对 `BigUint64Array`，同一位型的规范文本是 `18446744073709551615`。`dv_u64_text` 正确实现了后一种无符号映射，而 `ch21_int64_to_radix` 与 `Int64.to_string`给出前一种有符号映射。

`atomics_big_op` 的 `cur` 却绕开 `ta_elem_at`，直接规范化 `elems[idx]`：

```moonbit
let cur = match elems[idx] {
  VBigInt(t) => VBigInt(atomics_big_text(kind, ch21_int64_of_str(t)))
  _ => VBigInt("0")
}
```

`atomics_big_text` 按 kind 决定有符号/无符号文本。若缓存中已是规范 ContentType 文本，这一步通常是恒等；若缓存由另一种通道写入了原始有符号文本，或 `ta_resync_view` 在 BigUint64 视图上重新解码，再由同一 `Int64` 经 `to_string` 输出，就会产生 `“-1” != “18446744073709551615”`。因此“文本规范化不一致”确实能造成 Atomics BigInt 失配，但它属于**缓存表示不变量不足**，而不是 DataView 的 `dv_u64_text` 本身错误。

精确复现最小式（研究推导，不新增测试文件）：

```js
const ab = new ArrayBuffer(8);
new DataView(ab).setBigUint64(0, 0xffffffffffffffffn, true);
const u = new BigUint64Array(ab);
// 规范读取应为 18446744073709551615n
// 若 elems 被写入 Int64 有符号文本，Atomics.load(u,0) 可能返回 -1n
Atomics.load(u, 0);
```

`good-views.js` 的关键形状是对同一共享缓冲建立 `BigInt64Array` 与 `BigUint64Array` 等“good view”，并对每个视图执行 RMW，再断言返回值等于操作前 `control[0]`、缓冲内容等于预期。故失配断言具体是 `assert.sameValue(actual, control[0])` 一类 SameValue BigInt 比较，而不是 Number 精度比较。

### 1.2 为什么它不是 28 条新红的根因

28 条中没有任何 Atomics 用例；14 个唯一文件全部是 TypedArray/DataView/Array.sort 的越界、同缓冲别名、共享缓冲与增长/缩短场景。以 `reverse/reverts.js` 为例，失败形状是 reverse 后与另一视图/原缓冲对照，问题在于 `reverse` 读取 `ta_elem_at` 但写入 `elems[i]` 后再 `ta_sync_elem`；当视图是整数类型时，`ta_elem_at` 返回缓存，算法只是重排缓存。若源与目标区间跨视图、或缓冲在方法中变化，最终字节与规范 Data Block 算法不同。DataView `setUint8` 新红更直接：DataView 永远直接写 Data Block，但同缓冲 TypedArray 缓存未失效；只要断言随后读 TypedArray，就与缓存旧值分叉。

因此应把 R66 假设改写为：

> Atomics BigInt 读缓存确有内容类型规范化风险；但 28 条新红的直接根因是 R65 将整数视图的读取权威从 Data Block 退回缓存后，reverse/copyWithin/sort 的“缓存算法 + 事后同步”、越界静默停止同步、以及 DataView/同缓冲写入不失效缓存被暴露。Atomics 只是放开实时读取时必须同时收口的上游消费者。

### 1.3 42 条复发的真实三层根因

R65 文档把 42 条归为“整数缓存是 Atomics/sort 权威存储”，但按函数证据应分成三层：

1. **存储权限层**：R64 把 Data Block 当唯一真相，R65 又让整数视图缓存重新变成部分真相。Atomics 写双写，sort/reverse 读缓存，普通索引读缓存，形成多权威存储。
2. **算法快照层**：`call_ta_method` 在入口取得 `elems`/`n`，`c23_sort` 原地把缓存排序；比较器可增长、缩短、detach、写别名视图。排序完成后统一 `ta_sync_elem` 不能修复“比较阶段看到的快照”和“最终长度/越界状态”失配。
3. **与缓冲区变更无关的独立缺陷**：8+ 条 Temporal `with/infinity` 来自 `tm_fields_num` 未做 ToIntegerWithTruncation；4 条 ZDT calendar/timeZone 来自对象身份识别不足。这两组与 Data Block 无关，不能因为 42 条“全清”就反推存储层结论。

这意味着修复验收不能只用“42 条仍绿”判断存储契约正确；Temporal 两组必须保持既有修复，存储层则需另建不变量测试。

## 二、目标架构：Data Block 唯一权威，缓存只做版本化加速

### 2.1 不可破坏的不变量

- **I1 权威**：对有 `_buf` 且 buffer 未 detached 的视图，任何规范元素读取最终都从 Data Block 解码。`elems` 只是可丢弃镜像。
- **I2 内容类型**：`BigInt64Array` 读取返回有符号十进制 BigInt；`BigUint64Array` 返回无符号十进制 BigInt。内部 `Int64` 位型与对外 ContentType 文本不得混用。
- **I3 写入可见性**：任何直接 Data Block 写（DataView、另一视图、Atomics、detach/resize、普通索引写）必须使受影响视图缓存失效或递增版本；不得要求调用方记得手工刷新。
- **I4 越界语义**：缓存与 Data Block 的长度差异是规范状态；method 的快照长度不得替代每次访问的当前长度。越界缓存项必须返回 `undefined`，但已实现 growing buffer 时新字节必须实时可见。
- **I5 Atomics 语义**：Atomics 的读是 Shared Data Block 的同步读，不是普通缓存读；写必须同时更新缓存镜像和 Data Block。单线程解释器没有真并发数据竞争，但不可把“当前单线程”编码成允许缓存作为权威。

### 2.2 建议缓存表示

最小改动不要求重构所有 `Array[Value]`；在 view 对象上增加逻辑版本即可。若当前对象结构不能新增字段，可把版本号放在现有 view 私有属性表，避免改变 JS 可见属性。

```moonbit
// 概念结构，不是对外 JS 属性
struct TaCache {
  elems : Array[Value]
  version : Int64       // 每次本视图缓存写 +1
  buf_version : Int64  // 关联 Data Block 的全局写版本镜像
  buf_len : Int32
}
```

Buffer 维护一个 `write_epoch`。每次 `ab_set_byte`、DataView 写、TypedArray 同步写、Atomics 写、resize 填充新字节都递增；视图读取时若 `_buf_epoch != view_epoch` 或长度变化，不整表复制，只标记“该视图镜像过期”。`ta_elem_at` 仍单元素按需解码，避免恢复 R64 的全表性能问题。

如果短期不允许改对象布局，可用现有 `_tracking` + `elems.length` 判定长度变化，但必须新增一个最小 `buf_epoch` 才能覆盖“等长别名写”；否则 28 条中的 DataView/set 同缓冲用例无法稳定收口。

## 三、函数级最小改动清单

### 3.1 改动顺序与提交分层

1. **先建立读门**：修 `ta_read_elem` 的 BigUint64 出口与 `ta_elem_at` 的“有真实 buffer 即解码”。此时预期会暴露 Atomics BigInt，不要直接跑全量当成功。
2. **再统一 Atomics 读**：`atomics_big_op` 与 Number RMW 的 `cur` 都走 `ta_elem_at`；写仍走 `atomics_write_elem`。这一层应让 42 条 Atomics 保持绿。
3. **再建立 epoch 失效**：所有 Data Block 直接写路径递增 epoch；`ta_elem_at` 比对 epoch。此时 DataView/set/同缓冲别名族具备转绿条件。
4. **再把批量算法改成 Data Block 算法**：reverse、copyWithin、fill、sort 使用“每轮从当前长度与当前索引读取、每轮写入并同步”的循环；不允许先抓 `elems` 当真相。
5. **最后修越界同步与 resize**：`ta_sync_elem` 不再把越界当成功；但普通 JS 索引写入越界仍是静默丢弃。两者必须区分。
6. **保持 Temporal 修复不动**：`tm_fields_num`、ZDT `tm_with` 的对象身份检查不回退。

建议分为 6 个本地验证检查点，但可作为一个原子提交；不得把“只放开 live read”先提交。

### 3.2 `ta_read_elem`：ContentType 出口必须唯一

文件：`src/core/ch23_indexed.mbt:532`。

现状对 BigInt64/BigUint64 都返回 `ch21_int64_to_radix(iv,10)`。应改为：

```moonbit
fn ta_read_elem(rt : RT, kind : String, bufid : Int32, off : Int32) -> Value {
  ...
  } else if kind == "BigInt64Array" || kind == "BigUint64Array" {
    let iv = dv_read_u64(rt, bufid, off, true)
    if kind == "BigUint64Array" {
      VBigInt(dv_u64_text(iv))
    } else {
      VBigInt(ch21_int64_to_radix(iv, 10))
    }
  }
  ...
}
```

注意：现有大端访问在 TypedArray 读路径固定 `true`，这是引擎内部小端 Data Block 表示；不要把参数暴露成 JS 可见字节序。`dv_read_u64` 已精确处理 64 位，不应退回到 Double。

**禁改点**：不要修改 `dv_u64_text` 去迎合缓存；它是 BigUint64 ContentType 的正确出口。不要将 `VBigInt` 统一成“内部有符号文本再在 toString 时转换”，那会把类型信息推迟到所有消费者，扩大风险。

### 3.3 `ta_elem_at`：恢复全视图 live read

文件：`src/core/ch23_indexed.mbt:928`。

骨架：

```moonbit
fn ta_elem_at(rt : RT, tid : Int32, idx : Int32) -> Value {
  if tid < 0 || idx < 0 { return VUndefined }
  ta_resync_view(rt, tid)
  if idx >= ta_view_len(rt, tid) || idx >= rt.objs[tid].elems.length() {
    return VUndefined
  }
  match get_prop(rt, tid, "_buf") {
    VNum(x) => {
      let bid = x.to_int()
      if bid >= 0 && !ab_is_detached(rt, bid) {
        let off = ...
        let at = off + idx * ta_bpe(kind)
        if at + ta_bpe(kind) <= ab_size(rt, bid) {
          let v = ta_read_elem(rt, kind, bid, at)
          // 可选：刷新镜像，但不得改变 Data Block
          if rt.objs[tid].elems.length() > idx {
            rt.objs[tid].elems[idx] = v
          }
          return v
        }
      }
      VUndefined
    }
    _ => rt.objs[tid].elems[idx]
  }
}
```

删去 `live_float` 分支。保留无 `_buf` 视图的 `elems` 路径：这些是由长度/可迭代对象创建且尚未物化的视图；若直接要求 buffer，将引发不必要的分配和 Get 顺序变化。

**性能约束**：每次不整表 resync；只在长度变化或 epoch 变化时调整 `elems`。单元素的 `elems[idx] = v` 是镜像刷新，可在高频读路径做成“epoch 相同才写”，避免无意义写。

### 3.4 Atomics：读走 `ta_elem_at`，写走统一写门

文件：`src/core/ch25_structured.mbt:1761`、Number 通道约 :1892。

BigInt 通道：

```moonbit
fn atomics_big_op(..., elems : Array[Value], idx : Int32, ...) {
  let cur = match ta_elem_at(rt, tid, idx) {
    VBigInt(t) => VBigInt(atomics_big_text(kind, ch21_int64_of_str(t)))
    _ => VBigInt("0")
  }
  ...
  let _ = atomics_write_elem(rt, tid, idx, VBigInt(atomics_big_text(kind, nv)))
  Ok(cur)
}
```

Number 通道：

```moonbit
let cur = match ta_elem_at(rt, tid, idx) {
  VNum(d) => d
  _ => 0.0
}
```

`atomics_write_elem` 保留“转换→更新镜像→`ta_sync_elem`”；但需增加同步结果检查。若 buffer detached，应已在 Validate 阶段拒绝；若越界，规范访问此前已检查。不得把 Atomics 写越界静默成功。

**不必删除 `atomics_big_text`**：它是写值规范化与比较旧值的安全层。真实修复是让输入 `cur` 先成为当前 ContentType 值，而不是把文本函数本身改掉。

### 3.5 直接 Data Block 写：统一 epoch 失效

涉及：

- `ta_write_one`（`ch23_indexed.mbt:748`）
- `ta_sync_elem`（:782）
- `ta_sync_buffer`（:810）
- DataView 所有 set 分支（`ch25_structured.mbt`）
- `ta_exotic_set`（`ch23_ta_internal.mbt:213`）
- `ta_set_target_elem`、`ta_set_created_elem`（`ch23_ta_species.mbt`）

统一出口建议：

```moonbit
fn ta_commit_elem(rt : RT, tid : Int32, idx : Int32, v : Value) -> Result[Unit, Flow] {
  let cv = ta_checked_convert(rt, kind, v)?
  rt.objs[tid].elems[idx] = cv
  ta_sync_elem(rt, tid, idx)?     // 越界只在需要抛异常的路径传播
  ta_bump_view_version(rt, tid)
  Ok(())
}
```

DataView 写后不能知道所有别名视图，故应递增 buffer 全局 `write_epoch`；视图在 `ta_elem_at` 比较 epoch。这样无需维护 O(视图数) 的注册表和弱引用。

**禁改点**：禁止在 DataView 写时遍历所有对象猜“哪些视图别名该 buffer”；既脆弱又可能观察未初始化对象。用 epoch 是最小且可证明的方案。

### 3.6 reverse / copyWithin / fill：每步当前态读写

`reverse` 当前实现（:1349）：

```moonbit
let t = ta_elem_at(rt, tid, i)
elems[i] = ta_elem_at(rt, tid, j)
elems[j] = t
ta_sync_elem(...)
```

问题不是读取，而是 `n` 与 `elems` 在入口快照；应在每轮重新取当前长度，并以统一提交写：

```moonbit
let mut i = 0
while i < ta_view_len(rt, tid) / 2 {
  let j = ta_view_len(rt, tid) - 1 - i
  let x = ta_elem_at(rt, tid, i)
  let y = ta_elem_at(rt, tid, j)
  ta_commit_elem(rt, tid, i, y)?
  ta_commit_elem(rt, tid, j, x)?
  i += 1
}
```

`copyWithin` 位于 `ta_ops`，同一原则：每一轮先 `ta_view_len`，从当前源索引 `ta_elem_at`，再提交目标；重叠区间按规范方向复制，不能把 `elems` 原地 `memmove` 后一次同步。当前规范允许按保序复制语义实现，方向仍需与源目标关系一致。

`fill` 已逐项 `ta_sync_elem`，但使用入口 `start/end/n`。边界参数应在规范规定时点计算；计算后循环写入可缓存这些整数，但每次写仍检查当前越界状态。缩短 buffer 后的写入若 IsValidIntegerIndex 失败应静默丢弃；增长不应凭旧 `end` 扩展 fill。

**关键区别**：普通 TypedArray 索引越界写是静默 no-op；Atomics 越界访问抛 RangeError；method 内部已验证的 slot 写不能因 `ta_sync_elem` 的保守 `at+bp > size` 返回而谎报成功。增加一个返回结果的低层同步函数，由调用方选择异常语义。

### 3.7 sort：排序描述符而不是缓存本体，提交时逐槽校验

`sort` 当前把 `elems` 交给 `c23_sort` 后再同步（:1362）。问题：`Array.prototype.sort/comparefn-grow.js` 的比较器可增长 buffer；TypedArray sort 的比较器也可改变长度/别名。浮点视图曾因“排序缓存但 live read”失败，整数视图则因“缓存权威”失败。正确最小实现：

1. 入口取 `len = ta_view_len` 并按规范 Validate；
2. 建立索引排列 `order = [0..len-1]`；
3. 比较器每次以 `ta_elem_at(rt,tid,order[a])`、`ta_elem_at(...,order[b])` 取当前值；
4. 排序只交换 `order`；
5. 提交阶段对 `i in [0,len-1]`：若当前仍是合法索引，读取排序结果值并 `ta_commit_elem`；
6. 若 buffer 缩短导致合法性失败，按该方法的验证/越界语义处理，不得把未提交缓存留在 Data Block。

对 `comparefn-shrink`，排序过程中比较器缩短缓冲后，后续访问应按当前视图长度与 undefined/越界语义；最终不得因旧 `len` 写回而抛错误地成功。对 `stability` 和 `sorted-values-nan`，排序键必须采用规范比较，不改变现有 `c23_sort` 稳定性；只替换其值访问间接层。

### 3.8 `ta_sync_elem` 与越界：返回值不能继续写死 Unit

建议新增内部函数，保留现有签名作为兼容包装：

```moonbit
fn ta_sync_elem_ex(rt : RT, tid : Int32, idx : Int32) -> Result[Unit, SyncState] {
  // Ok：写入 Data Block
  // Detached/OOB：由调用方决定 no-op 或 throw
}

fn ta_sync_elem(rt : RT, tid : Int32, idx : Int32) -> Unit {
  let _ = ta_sync_elem_ex(rt, tid, idx)
}
```

普通索引写、`set` 源 detach 后的尾写：OOB 为 no-op。Atomics：OOB 已在访问验证阶段抛异常，若同步阶段再次 OOB 属于状态突变，应按相应规范错误处理。reverse/copyWithin/sort/fill：仅在方法已经验证且语义要求写入的槽位上，OOB 不应无声造成“缓存已改、buffer 未改”。

### 3.9 DataView 与 Object.defineProperty：直接写必须失效别名缓存

DataView set 路径本身直接写 Data Block，无需引入 TypedArray 缓存作为中介。每次成功写字节递增 buffer epoch。`Object.defineProperty`/`defineProperties` 对 TypedArray integer index 会走 `ta_exotic_define`；它必须既更新镜像也同步 Data Block，并在不可定义、内容类型错误、越界时严格遵循 exotic define 语义。

`subarray` 返回新视图对象但共享 `_buf`；新视图初始 epoch 应从 buffer 当前 epoch 建立，不能复制父视图可能过期的镜像。父/子视图任何一方的写入递增 buffer epoch，另一方下一次 `ta_elem_at` 自动 live decode。

## 四、三个验收集合的精确口径

### 4.1 42 条复发批

文件：`/data/workspace/r15_ids/r44/R65_new42_ids.json`。

口径：数组长度 42，元素是“`full-gap: ` + Test262 相对路径 + ` [default|strict]`”的完整 id；21 个唯一文件 × default/strict。验收时以 id 精确相等匹配，不做路径前缀模糊匹配，不因等价失败文本而改名。

构成：

- Atomics BigInt good-views：14 条（7 个操作文件 ×2 模式）；
- TypedArray sort：10 条（5 个文件 ×2 模式）；
- Temporal `with/infinity` 与 negative infinity：16 条（8 个文件 ×2 模式）；
- ZDT with calendar/timeZone：4 条（2 个文件 ×2 模式）；
- Temporal 字段与对象身份共 18 条与 buffer 层无关，必须保持绿。

判定：`R65_new42_ids` 中 42/42 为 pass；其中 Atomics+sort 的 24 条用于验证存储层，其余 18 条用于验证不回退。任何一条由 pass 变 fail 即阻断。

### 4.2 28 条新红批

文件：`/data/workspace/r15_ids/r44/R66_new28_ids.json`。

口径：数组长度 28，14 个唯一文件 × default/strict，id 格式同上。当前 CI `50069348107` 若已有 `tools/t262/ci_failures_50069348107.json.gz`，以新清单为事实源；若不存在，则沿用 `50065551628` 与 R66_close 差集，并在报告中写明“新 CI 尚未收账”。截至本次研究，新清单不存在。

唯一文件分类：

1. reverse：`reverse/reverts.js`、`reverse/BigInt/reverts.js`；
2. copyWithin：`copyWithin/byteoffset.js`；
3. sort：`TypedArray/.../sort/comparefn-shrink.js`、`Array/.../sort/comparefn-grow.js`；
4. 同缓冲/共享子视图：`set/typedarray-arg-set-values-same-buffer-other-type.js`、`subarray/result-is-new-instance-with-shared-buffer.js`、`subarray/BigInt/result-is-new-instance-with-shared-buffer.js`、`slice/speciesctor-return-same-buffer-with-offset.js`；
5. resizable buffer 属性：`Object/defineProperty/typedarray-backed-by-resizable-buffer.js`、`Object/defineProperties/...`；
6. DataView setUint8：`set-values-return-undefined.js`、`toindex-byteoffset.js`；
7. 越界：`TypedArray/out-of-bounds-get-and-set.js`。

判定：28/28 pass，且不能以改变 id、模式或归类方式“达成”。

### 4.3 全域 89403 对拍

分母固定 89403，批次 249/249，不得排除、skip、xfail、缩集。基准为正式 CI `50065551628`：passed 74,329、failures 15,074、pass_rate 83.14%。当前工作树正式 CI `50069348107` 完成后，若其基线不同，必须以同一补丁前后的同环境结果做主对账，并保留 R66 基线作次级对账。

全域判定的计算公式：

- `target_green = R66_new28_ids ∩ current_pass`；
- `keep_green_42 = R65_new42_ids ⊆ current_pass`；
- `regression = baseline_pass ∩ current_fail`，按完整 id 精确比较；
- `denom_ok = total_cases == 89403 && batches == 249 && excluded == 0 && integrity == []`；
- 对 Tier/能力边界变化另做 `new_fail_not_in_known_boundary` 检查，防止“总红数不变但能力倒退”。

**可提交的充要条件**：

1. 28 条新红全部 pass；
2. 42 条复发批全部 pass；
3. 相对同环境基线，完整 id 级 regression 为 0；
4. 全域总数恰为 89403、249 批、0 excluded、integrity 为空；
5. `moon check` 0 error/0 warning；既有单元/白盒测试全绿；
6. 改动不引入第三方依赖、不改 harness/测试、不新增 skip/xfail；
7. 至少新增 5 条仓库内部不变量白盒断言（不改变 Test262 分母）：BigUint64 负位型、DataView→TypedArray epoch、Atomics BigInt content type、sort grow/shrink、reverse OOB sync；
8. 性能护栏：对 1e6 元素 Float64/Uint8 顺序读与 reverse 做前后基准，不得出现超过既有性能预算的整表复制；live read 必须是单元素按需解码。

满足 1–8 是充分条件；任一不满足即不可提交。尤其不能因为“28+42 都绿”而忽略全域 regression。

## 五、允许与禁止的最小改动边界

### 5.1 可以改

- `ta_read_elem` 的 BigUint64 ContentType 出口；
- `ta_elem_at` 的 `live_float` 限制与缓存镜像刷新；
- `ta_sync_elem` 增加内部结果态而不改变 JS 可见行为；
- Atomics Number/BigInt 的 `cur` 读取路径；
- reverse/copyWithin/fill/sort 的当前长度、当前元素访问与逐槽提交；
- 新增 buffer write epoch / view cache epoch；
- DataView set、TypedArray exotic set/define、species target write 的 epoch 失效；
- 为不变量增加仓库白盒测试。

### 5.2 禁改点

- 不改 Test262 用例、harness、include、预期元数据；
- 不 skip/xfail/黑名单/缩集，分母始终 89403；
- 不修改 `dv_u64_text` 的规范无符号语义；
- 不删除 `tm_fields_num` 的 ToIntegerWithTruncation 与 ±Infinity/NaN RangeError；
- 不回退 ZDT `tm_with` 的 Temporal 对象内部槽识别；
- 不把 Atomics 改成“只读 Data Block、完全不维护 elems”，因为其他旧路径仍可能读镜像；
- 不在普通 TypedArray 越界索引写处新增异常；
- 不在 DataView 写入时扫描全堆寻找别名视图；
- 不把 sort 的旧 `elems` 排序结果整体 memcpy 到 buffer；
- 不引入第三方依赖、线程锁或宿主 API。

## 六、回归风险与对策

| 风险 | 触发机制 | 影响 | 对策 |
|---|---|---|---|
| BigInt 文本双重规范化 | `ta_read_elem` 与 `atomics_big_text` 都转换 | 返回值类型仍对但性能下降 | 明确 `ta_elem_at` 已返回 ContentType；`atomics_big_text` 仅做位型→文本的单一出口 |
| epoch 误增导致缓存抖动 | DataView 批量写逐字节 bump | live read 性能下降 | 批量 API 以操作结束 bump 一次；单字节语义不变 |
| sort 比较器副作用 | 排序中 resize/detach/写入别名 | 稳定性或异常时点错误 | 只排序 index order；比较与提交均重新验证当前态 |
| reverse OOB 语义过严 | 把 sync OOB 一律抛异常 | 普通 JS 写越界错误抛错 | 同步结果由调用语境映射：普通写 no-op，Atomics/方法验证失败才 throw |
| copyWithin 重叠方向 | 按错误方向逐项写 | 同缓冲复制结果错误 | 遵循规范保序复制；必要时先判定方向或使用临时可读源序列 |
| 普通索引写入性能 | 每次写都整表 sync | 大循环显著变慢 | 单元素写只写对应 slot 并 bump epoch；不整表复制 |
| Float 路径回退 | 统一 live read 改动影响 NaN payload | R65 浮点精度红 | 保留 `f64_encode_bytes` 与现有 float live read 语义，新增特性测试 |
| Temporal 误伤 | 重构公共属性读取路径 | 18 条复发 | 本轮不触碰 Temporal 字段函数 |

## 七、推荐评审检查表

评审者应按以下顺序看补丁，而不是按文件字母序：

1. `ta_read_elem`：BigUint64 是否返回无符号文本；
2. `ta_elem_at`：`live_float` 是否彻底删除，无 buffer 的旧语义是否保留；
3. epoch：DataView、Atomics、TypedArray sync、resize/detach 是否覆盖；
4. Atomics：`cur` 是否来自 `ta_elem_at`，写是否仍经 `atomics_write_elem`；
5. reverse/copyWithin/fill：是否使用当前长度而不是入口 `elems/n` 快照；
6. sort：是否只排序索引、每次比较 live read、提交时当前态验证；
7. `ta_sync_elem_ex`：OOB/Detached 是否交由调用语境决定；
8. 42/28 id 是否逐条精确匹配；
9. 是否保持 89403/249/0 excluded；
10. 是否没有任何测试或 harness 修改。

## 八、能力边界：这些必须继续留红

以下不是本契约承诺修复的范围，不得为了“28+42”而伪装成已解决：

- 无 tzdb 时命名时区 DST 与 `getTimeZoneTransition` 相关能力；
- IANA 时区数据库依赖的完整 ZonedDateTime 行为；
- I-002 中除本批直接相关之外的残余失败；
- Temporal `since/until`、add/subtract、roundingincrement 等大族中尚未进入本批目标的失败；
- DataView Float16/Float32/Float64 既有未覆盖精度问题，除非被 28 条直接牵引且经全域验证；
- SharedArrayBuffer 真多线程调度、Atomics.wait/notify 跨 agent 阻塞语义。当前解释器可提供确定性单 agent 行为，但不能声称实现完整并发调度器；
- 可增长 SharedArrayBuffer 在真并发下的无撕裂/内存模型保证。单线程 Test262 可见一致性可以修复，内存模型的 axiomatic 保证不在本补丁范围。

留红必须以完整 id、能力原因和依赖条件记录；不得通过减少分母、排除批次或修改 expected 来处理。

## 九、最终判断

推荐实施“统一读取与版本化缓存”而不是“简单恢复 R64 全量实时解码”。R64 的失败教训是每次整表重建/整表权威切换会带来性能和生命周期问题；R65 的正确部分是浮点 live read 与 sort 写回，错误部分是把整数视图重新降级为缓存权威。R67 应保留 R65 的浮点与 Temporal 修复，把 live read 扩展至所有有真实 buffer 的整数视图，同时用 epoch 解决等长别名写，用逐槽当前态访问解决 sort/reverse/copyWithin。

对用户提出的合并方案，结论是：**可以同时满足 28 条拿回与 42 条不复发，但成立条件不是“所有写路径都调用现有 `ta_sync_elem`”这么简单。**现有 `ta_sync_elem` 对 detached/OOB 静默返回，且不会产生失效 epoch；必须至少增强其内部语义，并让批量算法放弃入口缓存快照。完成这些后，Data Block 才是可证明的唯一权威，缓存才只是性能优化。

## 引用来源

[1] /data/workspace/js.mb/docs/M7-R66-duration-tostring-precision.md
> 要拿回 28 条新红，需恢复整数视图的 Data Block 读取，但必须先统一 Atomics 的读取通道。

[2] /data/workspace/js.mb/docs/M7-R65-regression-closure-and-precision.md
> R64 让 `ta_elem_at` 对所有视图每次从 Data Block 解码，破坏了整数视图以 `elems` 为权威存储、Atomics 与 sort 内部直接写缓存的路径。

[3] /data/workspace/js.mb/docs/M7-R64-with-fields-and-precision.md
> TypedArray 整数索引 [[Get]] 改为每次从 Data Block 解码（`ta_elem_at`），落实「Data Block 是唯一真相源」。

[4] /data/workspace/r15_ids/r44/R66_close.log
> passed 74329 failures 15074 batches 249 integrity [] excluded 0 cases 15074 denom 89403 89403

[5] /data/workspace/js.mb/src/core/ch23_indexed.mbt
> let live_float = kind == "Float64Array" || kind == "Float32Array"

[6] /data/workspace/js.mb/src/core/ch23_indexed.mbt
> fn ta_sync_elem(rt : RT, tid : Int32, idx : Int32) -> Unit

[7] /data/workspace/js.mb/src/core/ch25_structured.mbt
> fn atomics_big_op(

[8] /data/workspace/js.mb/src/core/ch25_structured.mbt
> fn dv_u64_text(n : Int64) -> String {

[9] /data/workspace/r15_ids/r44/R65_new42_ids.json
> full-gap: test/built-ins/Atomics/load/bigint/good-views.js [default]

[10] /data/workspace/r15_ids/r44/R66_new28_ids.json
> full-gap: test/built-ins/TypedArray/prototype/reverse/reverts.js [default]

[11] https://tc39.es/ecma262/pr/3770/multipage/indexed-collections.html
> 23.2.3.6 %TypedArray%.prototype.copyWithin ( target, start [ , end ] )

[12] https://read262.jedfox.com/structured-data/atomics-object/
> Return (accessIndex × elementSize) + offset.

[13] https://read262.jedfox.com/memory-model/
> The memory consistency model, or memory model, specifies the possible orderings of Shared Data Block events, arising via accessing TypedArray instances backed by a SharedArrayBuffer and via methods on the Atomics object.

[14] https://developer.mozilla.org/zh-CN/docs/Web/JavaScript/Guide/Typed_arrays
> DataView 不需要对齐，多字节读写可以从任意指定的偏移量开始。

[15] https://developer.mozilla.org/zh-CN/docs/Web/JavaScript/Reference/Global_Objects/Atomics
> The static Atomics.load() method returns a value at a given position in the array.
