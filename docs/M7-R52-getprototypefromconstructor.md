# R52 复盘：GetPrototypeFromConstructor 的精确定义与三轮 CI 复发收口

## 现象

R48 的 I-008 整层修复在 CI 上带动 1,404 条净转绿，但连续三轮 CI
各暴露一组新的新增失败：54 → 16 → 26。按章程 Step 2 ①，每轮都先
把复发清零再推进。三轮合计 96 条复发最终全部转绿，终局
`49832309355` = **71,409 / 89,403 = 79.87%**（相对 R47 终局
净增 1,484 条 / +1.66pp）。

## 根因与修复（按轮）

**R50 首轮 54 条**：10 组 ecma262 抽象操作根因，见
`docs/M7-R49-ci-regression-closure.md`。核心是把「快读」路径换回
规范通道：13.8.1 ToPrimitive 定序、10.4.5.3 描述符不变量、
7.1.14 StringToBigInt(空串)、7.3.10 GetMethod(null)、
25.3.3.4 SAB brand、23.1.3.13 ToString abrupt 通道、
23.2.3.17 长度捕获、9.1.1.3.3 派生类原型、
25.5 Atomics 单一 IntegerIndexedElementSet 通道、
10.2.4 %GeneratorFunction% [[Construct]]。

**R51 二轮 16 条**：2 组根因。
- `apply_binop` 把混合 BigInt/Number 的 TypeError 判定从「全部算术
  运算符」收窄为「除 `+` 外的算术运算符」时，漏掉了
  `Symbol / 1n` 一类必须先由 ToNumeric 拒绝的情形；修正为在
  `big_pair == None` 且 `op != "+"` 时提前判定。
- `lastIndexOf` 错误地在 `fromIndex` 转换后重新取长度；规范
  23.2.3.17 的 len 在转换**之前**捕获，resize/detach 只能由逐元素
  10.4.5.2 [[HasProperty]]（`ta_valid_index`）观察。

**R52 三轮 26 条 + 1 条历史绿灯**：`custom-proto-if-object-is-used`
族要求 `Reflect.construct(DataView, [buf, 0], newTarget)` 时把
newTarget 的自定义 `prototype` 数据属性 stamp 到实例；而
`custom-proto-access-resizes-buffer-valid-by-length.js` 要求 bound
function 作为 newTarget 时，其 `prototype` accessor **只被读取一次**
（getter 的 resize 副作用可观察）。此前按「是否派生类」或
「是否 accessor」区分，两种判据都各错一半。

按 9.1.1.3.3 的第一性原理重做：

- `Function.prototype.bind` 显式标记 `_is_bound`（10.4.1 BoundFunction
  无 own `prototype`）；
- `ch23_apply_newtarget_proto` 改为返回 `Result[Value, Flow]`，
  对 newTarget 做**一次**普通 [[Get]]（`get_prop_accessor`，带 abrupt
  通道），且仅当存在 own `prototype` 描述符（data 或 accessor）时；
- 结果为 Object 且不等于 intrinsicDefaultProto 时改写实例
  [[Prototype]]，否则保留原生构造器已装好的默认原型；
- bound function / 无 own `prototype` 的 newTarget 直接返回，不做
  %Function.prototype% 的继承查找。

这样派生类、Reflect.construct 自定义 newTarget、bound newTarget
三种路径统一落在一个规范抽象操作上，不再靠结构启发式猜。

## 验证

- 96 条合并复发哨兵（54 + 16 + 26 + 2 历史绿灯）：784/784 全绿。
- `moon fmt --check` / `moon check` 0 warning、`moon test` 2843/2843、
  `verify_charter.py` / `p2/verify.py` / `module/verify.py` 全绿。
- 9,152 条全域对拍：0 真实新增回归、0 绿灯变红、4,000 抽样转绿 581。
- 终局 CI 相对上一有效基线：26 转绿 / **0 新失败**，
  19 个静态 ID `new` 列全 0，ORPHANS 0，分母 89,403。

## 纪律

- 中间 run `49828538084` 因 batch-224 瞬时失败导致 1 批 / 792 条被
  integrity gate 排除、分母 88,611 INCOMPLETE，按章程不作口径，
  重触发 `49832309355` 复核后才落账。
- 不删问题条目、不缩集、不 xfail、不改 harness / 测试文件 / 超时 /
  排除项；目标 100% 未降低。
