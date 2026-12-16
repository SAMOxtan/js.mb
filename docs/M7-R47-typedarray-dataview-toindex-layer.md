# M7 R47 — I-008：ToIndex/ToInteger abrupt 通道与 Data Block 视图契约整层收口

## 一、选债

章程 Step 3 ③ 由 `pick_debt.py` 明确选中 **I-008**（n=2596、purity 91.3%、
score 2370；I-019 4050 条但 purity 73.8% 属多根因桶，不可选）。
基线 CI `49721077703` = 69,395 / 89,403 = 77.62%，20,008 失败，
249/249 批、`integrity: []`、ORPHANS 0。

I-008 分布：TypedArray/prototype 1146、DataView/prototype 388、
TypedArrayConstructors/internals 274、ArrayBuffer/prototype 166、
ctors/ctors-bigint 234、SharedArrayBuffer/prototype 56 等。
`features` 差集显示 `resizable-arraybuffer` 712/942、`Symbol.species`
432/568、`BigInt` 1355/2953、`TypedArray` 2121/4959 失败率最高。

**方法**：先跑 600 条 I-008 消息普查（`triage.py --messages` 的异步感知
$DONE shim），把 2596 条 `THROW:Test262Error:runtime` 收敛成「断言文本 →
规范条款」的少数族，再按 ecma262 抽象操作整层修，不逐例打补丁。

## 二、根因分层与实现（全部 Result 通道，零非 abrupt 吞异常）

### 1. 23.2.5.1.3 InitializeTypedArrayFromArrayBuffer（92 条）

`ta_from_buffer` 原返回 `Value` 且用非 abrupt 的 `to_integer`：负值/越界
被 clamp 到 0、valueOf/toString 异常被吞，detach 检查顺序也错。
改为 `Result[Value, Flow]`，新增 `ta_to_index`（7.1.21 ToIndex 走
`to_number_checked` 的 7.1.4 abrupt 通道）；按规范次序：
`ToIndex(byteOffset)` → `IsDetachedBuffer` → byteOffset 越界 /
元素对齐 → （显式 length 时）`ToIndex(newLength)` → 越界检查 →
读元素。
受益：`ctors/buffer-arg` 48、`ctors-bigint/buffer-arg` 44。

### 2. 23.2.3.x 的 ToIntegerOrInfinity 通道（+90 条）

`call_ta_method` 的 slice/subarray/fill/set/indexOf/includes/at 七处
`to_integer` 全部换成 `ta_to_int`（`to_integer_checked` = 7.1.5 +
7.1.4 abrupt）；`set` 的负 offset 改为 RangeError（原 clamp 到 0）。
受益：subarray/fill/set/slice 各 16、indexOf/includes 各 8、
ctors length-arg 8、`at` 2。

### 3. 25.4 DataView ToIndex + ArrayBuffer 构造双重求值（+230 条）

- `call_dataview` 的 byteOffset 从「Symbol/BigInt 特判 + `to_integer`」
  改为统一 `ta_to_index`：NaN、负、±Infinity、超 Int32 全部在
  detached/bounds 检查前抛（原 `to_integer` 把 Infinity 折成 0）。
- `new_ch25` 的 DataView 第二/三参数同样换 `ta_to_index`。
- `ArrayBuffer` / `SharedArrayBuffer` 构造与 `resize`/`maxByteLength`
  原先用 `to_number_checked` 校验后又调用 `to_integer(a0)` 第二次跑
  ToPrimitive，`valueOf`/`toString` 调用计数族因此错。改为复用已算出的
  `raw.to_int()`。
受益：DataView 各 get/set 方法族（getInt32 14、getBigInt64 10、
setFloat16 10 … 共 230）。

### 4. 25.2 Data Block 品牌槽与继承 accessor（+58 条）

- `ab_new_kind` 写 `_abData` 品牌槽，使
  `ArrayBuffer.prototype` / `Object.create(ArrayBuffer.prototype)` 可被
  RequireInternalSlot 拒绝。
- 在 `abp` / `sbp` 注册 `byteLength`、`detached`、`immutable` 三个继承
  getter；`call_arraybuffer` 增品牌检查分支：detached 时 byteLength=0，
  immutable 读 `_immutable`。
- `ArrayBuffer [ @@species ]` 注册为返回构造器的 accessor。
- `host.detachArrayBuffer` 与 `ch29_buffer_transfer` 的 DetachArrayBuffer
  同步把便利 own `byteLength` 置 0。
受益：ArrayBuffer/prototype/detached 18、byteLength 16、
SharedArrayBuffer/prototype/byteLength 14、immutable 8。

### 5. 25.1.5.x transfer / slice 契约（+54 条）

- `ch29_buffer_transfer` 的 `end` 不再 clamp 到源长度（25.2.3.?? step 9
  只让 copyLength=min，新 buffer 长度就是 newByteLength，尾部补零）；
  brand 检查加 `_abData`。
- `call_arraybuffer` 的 `slice` 加品牌 + detach 检查，start/end 走
  `ta_to_int`，使 `source.slice()` 在 transfer 后抛 TypeError。
- `resize` 复用 `nv` 而非二次 ToPrimitive。
受益：transferToFixedLength 26、transfer 18、transferToImmutable 4、
sliceToImmutable 2、slice 2、transfer 额外 2（合并计入 522）。

## 三、验证漏斗

每批改动后：定向批 → I-008 全量 2596 条定向批 → 9,152 条全域对拍。

| 阶段 | I-008 转绿 | 全域对拍 |
| --- | --- | --- |
| ① ta_from_buffer | 92 | 0 新增回归 |
| ② ta_to_int 七处 | 182 | 0 新增回归 / 0 绿灯变红 / 抽样转绿 501 |
| ③ DataView ToIndex | 412 | — |
| ④ 品牌槽 + getter | 470 | — |
| ⑤ transfer/slice | **522** | **0 新增回归 / 0 绿灯变红 / 抽样转绿 550** |

中间态零回退：`(ids-a)-(ids-b)` 每轮均为空。
`moon fmt --check` / `moon check` 0 warning、`moon test` 2376/2376。

## 四、参考对照（lumen 设计思路，非逐行翻译）

lumen 的「Data Block 是唯一真相源、视图状态从 Data Block 重算」纪律，
本轮落实为 `_abData` 品牌槽 + detach 时统一置零 byteLength；其
「守卫失败退回 checked helper」对应 `ta_to_index` / `ta_to_int` 的
Result 通道——所有用户可控参数在单个 checked 入口完成
ToPrimitive→ToNumber→ToIndex，不留非 abrupt 的快读捷径。

## 五、遗留

I-008 仍红 2074 条，集中在 species 自定义构造器定序（约 304）、
resizable/immutable 视图状态单一真相源（约 274/88）、
TypedArray internals 的 [[Get]]/[[Set]] exotic 顺序（274）、
DataView 的 resizable-buffer 越界（42）等。下一步仍按 ③ 在 I-008 内
选可精确清零的抽象操作层。目标未降低，不缩集、不 xfail、不改 harness。

## 六、CI `49731979736` 的 48 条复发与 Step 2 ① 收口

CI `49731979736` = **69,871 / 89,403 = 78.15%**，249/249 批、
`integrity: []`、ORPHANS 0。相对 R46 终局 `49721077703`：
**524 转绿 / 48 新失败**（全部归 I-008，40 条 `RangeError:runtime`
+ 8 条 `Test262Error:runtime`，19 个静态 ID 的 `new` 列除 I-008 外全 0）。
48 条按章程 Step 2 ① 优先收口，两组根因：

| 族 | 条数 | 根因 | 处理 |
| --- | --- | --- | --- |
| `DataView/**/toindex-byteoffset*.js` | 40 | `ta_to_index` 把 `is_nan(d)` 当 RangeError，且用 `d < 0` 在截断前判负。7.1.21 是「先 ToIntegerOrInfinity 再拒 <0 / >2^53-1」：NaN→+0 合法，负小数（-0.1 / -0.99999）截断为 -0 也合法 | NaN → Ok(0)；先 `d.to_int()` 再判 `i < 0`；`d > 2147483647` 仍为 RangeError（+Infinity 族不受影响） |
| `TypedArray/prototype/{includes,indexOf}/**/length-zero-returns-*` | 8 | 换成 abrupt ToInteger 通道后暴露规范定序：23.2.3.13/14 step 4 要求 len=0 在 ToIntegerOrInfinity(fromIndex) 之前返回，coercion hook 根本不该被调用 | `indexOf` 在 ta_to_int 前 `n==0 → -1`，`includes` 在 ta_to_int 前 `n==0 → false` |

**假绿回退 2 条（如实留红）**：
`TypedArrayConstructors/ctors/buffer-arg/resizable-out-of-bounds.js`
在 ⑤ 阶段靠错误的 NaN→RangeError 恰好满足了
`assert.throws(RangeError, ...)`；修正 NaN 语义后回到真实红色
（根因是 `class MyUint8Array extends Uint8Array` 的静态
`BYTES_PER_ELEMENT` 继承缺失，属另一能力域）。这两条本就在 R46
基线失败集内，全域对拍不计为新增回归，不删除条目、不缩分母。

收口后验证：48 条 CI 复发定向批 **736/736**、I-008 2596 条定向批
**528 转绿 / 2 条假绿回退**、9,152 条全域对拍
**0 真实新增回归 / 0 绿灯变红 / 抽样转绿 550（4000 抽样）**、
`moon fmt --check` / `moon check` 0 warning、`moon test` 2376/2376。

## 七、终局 CI

`49736779934`：**69,925 / 89,403 = 78.21%**，249/249 批、
`integrity: []`、ORPHANS 0。相对 R46 终局 `49721077703`
**530 转绿 / 0 新失败**（I-008 528、I-013 2），
19 个静态 ID `new` 列全 0。中间态 48 条复发全部收口；
2 条 R46 既有失败在中间态的假绿如实回退。
R47 合计 77.62% → 78.21%，净转绿 **530 条**。
