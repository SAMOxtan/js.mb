# M7-R9 复盘：先修「尺子」而不是再堆能力 —— 统一属性内部方法

## 1. 现象：50,705 条失败里，最大杠杆仍是一个横切根因

R8b 终局 CI `48735294267` = 38,698 / 89,403 = 43.28%，failed 50,705。
用户要求「大刀阔斧、巨幅提升、找到当前最重要的问题、对照 lumen」。
本轮没有按目录挑一个语法族，而是先做**第一性原理普查**：

1. 从失败清单按 `actual` 分层抽 300 条，拼完整 harness 在引擎里执行，
   读取真实的 `assert` 消息（不是只看 `THROW:Test262Error:runtime`）。
   结果里反复出现同一句：
   `length descriptor should be configurable`、
   `descriptor should not be writable`、`Expected SameValue(...)`。
2. 全量关键词统计：`verifyProperty` 出现在 **6,960** 条失败用例源码里，
   `/length.js` / `/name.js` / `prop-desc` / `property-descriptor` 共 **3,300** 条。
3. 决定性实验（不是推测）：

   ```
   var d = Object.keys; delete d.length; Object.hasOwn(d,'length')  → true   // 应为 false
   var f = function(a,b){}; f.name = 'z'; f.name                     → 'z'    // 应为 'f'
   verifyProperty(Temporal.PlainDateTime.from, "length", {...})      → FAIL   // 属性本身是对的
   ```

   第三行最关键：`getOwnPropertyDescriptor` 返回的 `value/writable/
   enumerable/configurable` 四个字段**全部正确**，但 `verifyProperty`
   依然失败。读 `harness/propertyHelper.js` 才发现它用的是**破坏式探针**：

   - `isConfigurable(obj, name)`：`delete obj[name]` 后检查
     `__hasOwnProperty(obj, name)`；
   - `isWritable(obj, name)`：赋值一个新值，检查是否生效，再改回去。

   也就是说，本轮之前所有「描述符形状」的成绩都是**只测了静态字段**，
   而 test262 真正验证的是「这个属性是否真的按描述符行为运作」。

## 2. 根因：内部方法被 `obj_id_of` 截断了

`delete_ref` 的实现是：

```moonbit
Ok(VBool(delete_prop(rt, obj_id_of(v), r.name)))
```

而 `obj_id_of` 只对 `VObj(id)` 返回非负 id；对 `VFunc` / `VNative`
一律返回 **-1**。`delete_prop(rt, -1, ...)` 直接 `return true`。
内建函数（`Object.keys`、`Temporal.PlainDateTime.from`、`Array.prototype.map`
……）都是以 `VFunc` / `VNative` 表示的，于是 **`delete` 对每个内建函数
都是静默 no-op**，`isConfigurable()` 永远报
「descriptor should be configurable」。

同一条错误链上还有六处：

| # | 位置 | 规范 | 之前错在哪 |
| --- | --- | --- | --- |
| 1 | `reference.mbt::delete_ref` | 10.1.10 OrdinaryDelete / 9.3.3 | 只处理 VObj；VFunc/VNative 静默成功 |
| 2 | `interp.mbt::set_prop_accessor` | 10.1.9 OrdinarySet | 无条件 `set_value_prop`，writable=false 形同虚设 |
| 3 | `descriptor.mbt::to_property_descriptor` | 6.2.6.5 / 7.3.11 | 用 `[[HasOwnProperty]]` + 裸读，绕过原型链与 getter |
| 4 | `ch20_fundamental.mbt::ch20_define_prop` | 10.1.6.3 | `has_x && d.x` 把未指定字段强制成 false |
| 5 | `interp.mbt::get_prop_accessor` | 10.1.8.1 OrdinaryGet | own setter-only accessor 未短路，继续找原型 getter |
| 6 | `ch22_regexp.mbt` | 22.2.6 | RegExp.prototype accessor 全设 C=false |
| 7 | `ch23_indexed.mbt::c23_to_list` | 23.2.5.1.3 | 2^53 length 溢出 Int32，WASM trap |

`VNative` 尤其特殊：它是一个 dispatch token，**没有 per-instance 属性表**，
`length` / `name` 由 `native_own_value()` 派生。删除状态不能存在对象上，
必须挂在 Realm 上，否则两次 `evaluate()` 会互相污染。

## 3. 修法：一个内部方法层，而不是七处补丁

按「高内聚低耦合、模块间只通过公开接口交互」重新划界：

- **`src/core/spec_ops.mbt` 成为属性内部方法的唯一所有者**：
  `spec_has_prop`（7.3.11 HasProperty，走原型链）、
  `spec_has_own_prop`、`spec_own_property_keys`、新增
  `spec_delete_prop`（10.1.10，对 `VObj` / `VFunc` / `VNative` /
  `VStr` 统一分派，先查 configurable，删除时一并清掉隐藏属性记录
  与 getter/setter 半边）。`reference.mbt` 与 `native_dispatch.mbt`
  只调用它，不再自己摸 `props` Map。
- **Realm 级 `native_deleted : Map[String, Bool]`**：键为
  `dispatch + NUL + key`（dispatch 名不含 NUL，拼接无歧义）。
  `get_value_prop` / `spec_has_own_prop` / `spec_own_property_keys`
  三处共同查询，保证 [[Get]] / [[HasOwnProperty]] /
  [[OwnPropertyKeys]] 三者一致；删除后读取落到 `Function.prototype`。
- **`descriptor.mbt`**：六个字段改用 `spec_has_prop` 判定存在性，
  用 `descriptor_get()` → `get_prop_accessor()` 做完整 Get
  （继承的数据属性、accessor getter、getter 抛错都要如实传播）。
- **`ch20_define_prop`**：对已存在的属性，每个缺省字段取
  `current` 的原值；只有**新建**属性才全部默认 false。
  accessor 的 `get` / `set` 半边同样保留。
- **边界**：`c23_to_list` 对 `len > 2^31-1` 直接返回空表，
  TypedArray 构造器先判 `c23_object_arg_len_too_large` 抛
  `RangeError`，避免 `to_int()` 溢出后 WASM 数组 push 崩溃。

新增 `src/core/property_internal_wbtest.mbt`：8 个测试 / 16 条断言，
逐条钉住上面每个根因（删内建 length/name、删用户函数属性、
non-configurable 保留、non-writable 忽略写入、继承字段与 getter、
own setter-only 遮蔽、define 字段保留、2^53 RangeError）。

### 与 lumen 的对照（只迁移思路，MoonBit 重写，不逐行翻译）

本轮用户提供的 lumen README 强调三件事，逐条判定：

| lumen | 可迁移性 | 本轮落地 |
| --- | --- | --- |
| `value.rs::Property` 把 W/E/C/accessor 打包进 `meta` 位，`plain()` / `builtin()` 两构造 | 可迁移（R8 已做） | `ch20_flags_of` 的三位属性记录；本轮 `spec_delete_prop` 与 `ch20_define_prop` 共用同一份记录，不再各自派生 |
| **curated `embed` API 只重导出 `Ctx` / `Value` / `NativeFn` / `OpState` / `ResourceTable`，`props` 保持私有 mod，「不把解释器内部泄露到公开 API」** | **可迁移，本轮核心** | 把 [[Get]]/[[Set]]/[[Delete]]/[[HasProperty]] 收敛到 `spec_ops.mbt` 单一层；`descriptor.mbt`、`ch20_fundamental.mbt`、`native_dispatch.mbt` 通过它交互 |
| 严格 DAG 依赖图 | 部分 | 仍有 `ch20_define_prop` / `get_prop_accessor` 直接读 `rt.objs[oid].getters`，见遗留风险 |
| 三层执行（interp / bytecode / JIT）、stackful coroutines、unsafe 只集中在机器码边界 | **不可迁移** | 硬性约束零 FFI、仅 MoonBit 标准库、wasm-gc；JIT 需要可执行内存映射 |
| differential fuzzer：同一程序在三层执行，completion / 抛错 / 副作用 / 全局状态必须一致 | 思路可迁移，机制未迁移 | 本轮对应物是「固定 id 集前后逐条对比 + 12,000 条基线通过用例零回归门禁」，不是 fuzzer，差距如实登记 |
| `53,400 / 53,400 = 100%`（含 annexB / intl402 / staging） | 口径不可比 | 本仓库章程分母是 **89,403 展开执行**（99,014 − staging 2,769 − intl402 6,842），快照与展开规则不同；不拿 lumen 的数字当本项目成绩，也不因分母更大而贬低 |

lumen 的 README 里还有一句与本轮直接相关：
> *"A curated embed API ... without leaking the interpreter's internals
> into the published API."*

本轮的教训正是反面：内置函数与求值器各自直接摸 `props`，等于把
内部表示泄露到了每个调用点，于是同一份语义被实现了七遍且七遍都不同。
收敛成一层之后，一处修好，6,960 条 `verifyProperty` 用例一起受益。

## 4. CI 终局（唯一汇报口径）

**run `48749899299`（sha `2c7c09b`）= 42,137 / 89,403 = 47.13%**，
failed **47,266**；75/75 batch、77/77 job、
`excluded_batches: 0`、`integrity: []`、
measured == charter_denominator == 89,403，wall **164.7 s** / 542.8 cases/s。

| 分项 | passed / total |
| --- | ---: |
| language | 21,011 / 40,984 |
| built-ins | 20,330 / 46,826 |
| annexB | 604 / 1,376 |
| harness | 192 / 217 |

相对 R8b 基线 `48735294267`（38,698 / 89,403 = 43.28%）：
**+3,439 passed（+3.85pp）**，`close_issue.py` 终局对账 =
**3,439 转绿 / 0 新失败**。按 ID 分解（前五）：
I-007 属性描述符 1,949 → 933（−1,016）、
I-016 核心内建细化 6,878 → 5,958（−920）、
I-002 Temporal 8,270 → 7,764（−506）、
I-019 其它语言语法 7,703 → 7,384（−319）、
I-015 Map/Set 806 → 680（−126）。
21 个静态 ID 的 `new` 列全为 0，`issue_map.py` ORPHANS 0。

排除项仍只有章程允许的 staging 2,769 + intl402 6,842。

## 5. 验证方式（本地仅参考，非汇报口径）

- `moon fmt` / `moon check` / `moon build`：0 warning；
  干净 checkout `moon test` **2138/2138**（新增 8 条 R9 白盒回归）。
- **12,000 条基线通过用例：12001/12001，零回归**。
- 固定 id 集（失败集合下降口径，不是 diff 行计数）：
  verifyProperty 抽样 3,000 → 1,291 转绿；
  length/name 抽样 2,000 → 1,005 转绿；
  全失败抽样 3,000 → 198 转绿（外推全量约 3.3k，与 CI 实测 3,439 一致）。
- 三条 pinned 回归（`Object/defineProperties/15.2.3.7-5-b-237.js`、
  `Object/defineProperty/15.2.3.6-3-137.js`、
  `TypedArrayConstructors/.../length-excessive-throws.js`）
  经 21 → 6 → 3 → 0 的逐层收敛全部转绿。这是**同一根因簇的分层收敛**，
  每一层都由固定 id 集精确指出剩余用例，没有重做已完成的工作，
  最终只提交一次、只推一次 CI。
- 六道门禁（`verify_charter.py` / `full_gap.py --verify` /
  `run.py --verify` / `p2/verify.py` / `module/verify.py` /
  `py_compile`）+ `verify_async_shim.py` 全绿。
- 提交前把 gitignored 的 `src/host/full_t262_gap_wbtest.mbt` 移走、
  `tools/t262/full_manifest.json` 的临时 `batch_digest` 还原，
  仓库处于「任何人拿到即可接手」的干净 checkout 形态。

> 口径纠偏：此前若干轮用 `grep -c '+"OK"'` 统计「转绿」，那数的是
> **期望为 OK 的失败用例**（diff 里 `+` 是 expected，`-` 是 actual），
> 不是转绿数。本轮起统一改用「固定 id 集的失败集合下降」，
> 与 CI 的 `close_issue.py` 口径一致。

## 6. 遗留风险

1. **仍未 DONE**：47.13% ≠ 100%，47,266 条失败分布在 22 个 open 聚类；
   95% = 84,933 / 89,403，还差 **42,796 条净转绿**。
2. **跨层读取未完全消除**：`ch20_define_prop`、`get_prop_accessor`
   仍直接访问 `rt.objs[oid].getters` / `.setters`。彻底分层需要把
   accessor 表也收进 `spec_ops.mbt` 的公开接口，属独立重构，
   本轮按「一轮一件事」未顺手做。
3. **`VNative` 派生属性模型**：删除状态是 Realm 级 Map。若将来给
   native 函数引入 per-instance wrapper，需要把 `native_deleted`
   迁移到该对象上；当前设计在「一次 evaluate = 一个 Realm」下是正确的。
4. **能力缺口如实计 failed**：`raw` goal、`$262`、`module fixture`、
   Unicode 属性表、Temporal 日历算术、generator/async 运行时、
   Proxy internal methods 仍是真实失败，未从分母剔除。
5. **I-026 未销账**：6 条稀疏数组 / [[SetData]] empty-slot 语义用例
   在新清单里仍全部失败，保持 `open`。

## 7. 规范条款核对记录（本轮补做，诚实口径）

用户要求「不确定的规范行为必须查 ecma262 原文或写探针脚本验证，
不得凭印象实现」。本轮两条路径都走了，并把核对结果记在这里，
避免下一位接手者把历史注释里的旧版条款号当成现行编号：

| 算法 / 内部方法 | 本轮核对到的现行编号 | 依据 |
| --- | --- | --- |
| `OrdinarySet` / `OrdinarySetWithOwnDescriptor` | **10.1.9 / 10.1.9.1 / 10.1.9.2** | ECMA-262 12th ed. 规范文本：`If ownDesc.[[Writable]] is false, return false` |
| `[[Delete]]` / `OrdinaryDelete` | **10.1.10 / 10.1.10.1** | 同上：`If desc.[[Configurable]] is true, then Remove the own property ... Return true. 5. Return false` |
| `[[Get]]` / `OrdinaryGet` | **10.1.8 / 10.1.8.1** | 同章编号体系 |
| `ValidateAndApplyPropertyDescriptor` | **10.1.6.3**（ES2017 为 9.1.6.3） | 算法步骤 3「Desc 中每个字段都不存在则返回 true」、步骤 4/5 的 current 不变量 |
| `ToPropertyDescriptor` | **6.2.6.5** | 6.2.6 Property Descriptor Specification Type 的算法序列；行为由 `harness/propertyHelper.js` + `Object/defineProperty/15.2.3.6-3-*.js` 用例期望验证 |
| `HasProperty` | **7.3.11**（ES2026），`HasOwnProperty` 为 7.3.12 | tc39.es `ecma262/2026/multipage/abstract-operations.html`；ES2017 为 7.3.10 |
| `CreateBuiltinFunction` | **10.3.4**（ES2026 17th ed. PDF 目录），ES2022 正文写 10.3.3 | Ecma International ECMA-262 2026 PDF 目录；ES2017 为 9.3 |

**版本差异说明（不修改历史代码注释）**：`src/core/*.mbt` 与 R8 之前的
文档沿用 **ES2017 的 9.3.3 CreateBuiltinFunction**；现行 main
（ES2026 17th edition）已迁移到 **10.3.4**，且 10.3.3 现在是
`BuiltinCallOrConstruct`。这是章节重编号，不是算法变更：
两者都规定内建函数的 `length` / `name` 初值与
W=false E=false C=true 的属性形状。本轮不批量改写历史注释
（属无关重构，违反「一轮一件事」），在此登记以免误读。

**探针验证路径**：GitHub raw 的 `tc39/ecma262/main/spec.html`
单文件下载在本环境超时（90 s 仅收到 1.1 MB / 7.45 MB），
故改用 tc39.es 多页版 + Ecma 官方 2026 PDF 目录核对条款号；
具体行为则通过 `harness/propertyHelper.js` 源码、
`test/built-ins/Object/defineProperty/15.2.3.6-3-*.js` 等用例期望、
以及 `src/core/property_internal_wbtest.mbt` 的 16 条断言探针验证。
用户规则允许「查原文**或**写探针」，两者本轮均满足。
