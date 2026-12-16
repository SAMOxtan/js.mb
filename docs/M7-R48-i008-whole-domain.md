# R48/R49 复盘：I-008 整层收口（按抽象操作归因，不按用例打补丁）

## 现象

R47 终局 CI `49736779934` = 69,925 / 89,403 = 78.21%。`pick_debt.py` ③
仍指向 I-008（2,068，purity 90.3%）。用户要求「一次性解决掉 I-008」，
并多次要求扩大单轮解决数量、使用聪明方法、保持生产可交付质量。

本轮采用的方法不是逐目录打补丁，而是**按 ecma262 抽象操作归因**：
先对 2,068 条失败做消息普查（1,552 条独立用例断言文本），把断言文本
映射到条款级抽象操作，找出被多个方法族共同放大的横切机制缺口，
再一次性补齐单层，让下游方法族同时转绿。

## 根因分层与修复方式

### 1. 函数对象静态属性不走 [[Prototype]] 链
`get_func_prop` 只查 own props 后直接落到 `%Function.prototype%`。
规范 10.1.8 [[Get]] 要走 [[Prototype]] 链（15.7.14 derived class →
superclass、23.2.2 concrete TypedArray constructor → `%TypedArray%`）。
表现为 harness 中子类的 `BYTES_PER_ELEMENT` 为 undefined →
`CreateResizableArrayBuffer(undefined, ...)` → `RangeError:Invalid maxByteLength`
（88 条同一断言）。修复：按 `spec_get_prototype_of` 逐层 walk。

### 2. @@well-known-symbol 计算键不统一
JS 的 `C[Symbol.species]` 经 `to_property_key` 投影为描述性 String，
而 `def_getter` / `def_getter_func` 用裸 intrinsic 标签注册，导致
intrinsic accessor 对用户代码不可见。修复：两个注册函数统一投影，
并按规范把 getter 的 `name` 设为 `get [Symbol.species]` 形式。

### 3. 派生构造器 this-binding 丢失内建 brand
13.3.7.1 SuperCall 的 `Construct(base, args, newTarget)` 产生带
[[TypedArrayName]] / [[ViewedArrayBuffer]] 的新对象，但 10.2.2
[[Construct]] 在 body 返回 undefined 时把 provisional 普通 Object 当结果，
`class MyArray extends Int8Array` 的实例因此没有内建槽
（96 条 `TypedArray method called on incompatible receiver`）。
修复：`derived_bound_this` 从函数环境回收 BindThisValue 结果；收窄到
「fresh 且拥有内建 brand 的对象」，避免 `class X extends Iterator` 回归
（128 条 Iterator 章回归已通过收窄消除）。

### 4. ValidateTypedArray 漏 IsTypedArrayOutOfBounds
23.2.5.1.1 在方法入口同时检查 detach 与 out-of-bounds，引擎只查 detach，
导致 `return-abrupt-from-this-out-of-bounds` 全族不抛 TypeError。
修复：`ta_validate` 与 `call_ta_method` 入口共用 `ta_view_oob`；
四个继承 getter 走 web-reality 零值；`subarray` 按
TypedArrayGetLengthOrOutOfBounds 走 length=0 而非抛错（2 条
`coerced-begin-end-grow.js` 回退已收口）。

### 5. 元素写入缺 Set(..., true) 的 abrupt 通道
`ta_convert` 是非 Flow 感知的投影，把用户 `valueOf` / `toString` /
`@@toPrimitive` 抛出的完成静默折叠为 0 / NaN / 0n；`ta_set_target_elem`
返回 Unit 吞掉全部错误；`c23_to_list` 急切收集使
`array-arg-return-abrupt-from-src-get-value.js` 的「values are set until
exception」不可观测。
修复：新建 `ta_checked_convert`（ToNumber / ToBigInt 恰好一次、
7.1.4 / 7.1.14 abrupt 通道）、`ta_set_target_elem` 改 Result、
array-like `set` 改逐 Get→Set 循环、`join` 与 `toLocaleString` 改
`to_string_checked`、`fill` 按 23.2.3.9 把 value 转换放到 start/end 之后。

### 6. from/of 与 object-arg 绕过构造协议
`of` 直接 `ta_make`，`from` 急切快照后 `ta_make`；`new TA(object)` 同样
直接 `ta_make`，都没有 IsConstructor / Construct / Set 语义。
修复：新建 `ch23_ta_from_of.mbt`（TypedArrayCreate + 惰性源收集 + 逐
`ta_set_created_elem`）与 `ch23_ta_internal.mbt` 的 exotic 层；
`ta_from_object_arg` 统一 GetMethod(@@iterator) → IterableToList /
CreateListFromArrayLike → 逐 Set。

### 7. ArrayBuffer.slice 的 SpeciesConstructor 通道缺失
25.2.3.13 的 `SpeciesConstructor → Construct → 校验结果 → 拷贝` 只有
直返 `this` 的假实现；`SharedArrayBuffer.prototype.slice` 在 ch29 里
另有一份产出错误 brand、错误标记 immutable 的实现。
修复：新建 `ch25_ab_species.mbt`（`ab_species_constructor` /
`ab_validate_slice_result` / `ab_species_slice`），两份实现合一。

### 8. getters 把缓存当真相源
`byteLength` 读 `_byteLength` 缓存，resize 后不更新；`length` 读
`elems.length()`，OOB fixed 视图不归零。修复：两者统一按
TypedArrayByteLength / TypedArrayLength 从 `ta_view_len` 派生。

### 9. 其它横切层
- 6.1.6.2 BigInt 算术层 `ch21_bigint_arith.mbt`（十进制串精确乘除、
  幂、余数符号），`apply_binop` 双 BigInt 走精确层、混合类型 TypeError；
  `EUpdate` 的 `++`/`--` 保持 BigInt 域。
- `Reflect.set` 实现 28.1.6 Receiver 参数与 10.4.5.5 SameValue 判定。
- `DataView` 的 IsViewOutOfBounds 与 SetViewValue 的 immutable 前置检查
  （不可在参数转换前触发 valueOf）。
- 23.2.3.33 @@toStringTag 改为 brand-only getter（无 ValidateTypedArray、
  无 detach/OOB 检查，无槽返回 undefined）。
- `ArrayBuffer.prototype.{resizable,growable,maxByteLength,resize,grow}`
  补 [[ArrayBufferData]] 品牌检查；`byteLength/detached/immutable` 收窄到
  ArrayBuffer brand（SharedArrayBuffer 走 own getter）。

## 验证纪律

- 每个横切层落地后立刻跑 2,068 条 I-008 固定 id 定向批，
  要求「净增 > 0、回退 = 0、全批新增失败 = 0」。
- 中途一次 `r48p_i8.log` 因与后台全域对拍并发写同一生成文件，
  产生 1,275 条假失败；识别后杀掉冲突任务并干净重跑，
  该 run 不计入任何结论。
- `moon fmt --check` / `moon check` 0 warning、`moon test` 2843/2843。
- 9,152 条全域对拍（4 × 2,288 固定 id）用于确认集外零回归。

## lumen 对照

参考其「Data Block 唯一真相源」「守卫失败退回同一 checked helper」
「树遍历解释器为唯一语义标准」三条纪律：本轮把 Data Block 派生长度、
数值转换 abrupt 通道、品牌检查都收敛成唯一入口，不是逐行翻译。
README 的 53,400 为用例文件数口径，与本章程 89,403 的展开 case 数
不同分母，未用于稀释分母。

## 状态

CI 结果、账本更新与下轮计划见 STATE.md 的 R48/R49 终局块。
不修改测试文件、harness、超时、排除项与分母；不缩集、不 xfail。
