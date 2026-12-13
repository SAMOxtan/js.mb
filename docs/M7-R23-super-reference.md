# M7-R23：Super Reference 语义补齐与长期门禁欠账修正

> 起点：R22 CI `49122326996` = 61,598 / 89,403（68.90%），
> 310 转绿 / 6 新失败；常规 CI `49122327332` 为 failure。
> 口径：CI 完整套件为准，本地仅参考。

## 现象 → 根因 → 修法

### 1. `delete super.x` 未抛 ReferenceError（4 条）

`test/language/expressions/delete/super-property-method.js` 与
`super-property.js`（default / strict）期望 `assert.throws(ReferenceError)`，
实际无异常。

13.5.1.2 Delete Operator 规定：若 ref 是 Property Reference 且是
**Super Reference**，直接抛 ReferenceError。R22 的
`ref_super_property` 构造出的 Ref 只有 `RBProp` 基，没有任何标记，
`delete_ref` 把它当普通属性删除并返回 true。

修法：`Ref` 增加 `super_ref : Bool`；所有 `ref_*` 构造器显式置 false，
`ref_super_property` 置 true；`delete_ref` 在 Super Reference 上
立即返回 `FThrow(ReferenceError)`。

### 2. SuperCall 前访问 `super.x` 未抛 ReferenceError（2 条）

`test/language/expressions/super/prop-dot-cls-this-uninit.js` 期望
`caught.constructor === ReferenceError`，实际 caught 为 undefined。

13.3.6.2 MakeSuperPropertyReference 第 2 步 `Let actualThis be ? GetThisBinding()`，
9.1.1.3.4 GetThisBinding 在派生构造函数
`[[ThisBindingStatus]] = uninitialized` 时抛 ReferenceError。
旧实现把 `this_v` 直接塞进 Reference，完全跳过了 GetThisBinding。

修法：`ref_super_property` 沿 8.3.2 GetThisEnvironment 的环境链找
`_this_uninit`，把结果存进 `Ref.this_uninit`；新增 `check_super_this`，
在 `get_value` / `put_value` 入口统一校验。这样读、写、调用
`super.method()` 和 `delete super.x` 走同一条规范路径。

### 3. `tools/p2/verify.py` 长期 failure（基础设施欠账）

常规 CI 连续三次 failure（`49122327332`、`49108986160`、
`49108067088`），唯一失败步骤是 P2/S8 gates：
`conformance.json core_public_symbols=47, asset says 49`。

`verify.py` 从 `src/core/*.mbt` 现场统计 `pub` 声明数，
快照在 `3bd0415` 时代写成 47，之后新增两个分层公开接口：
`PatKey`（AST 解构键枚举）与 `parse_eval_program`（18.2.1.1
eval parse goal），源码变为 49 而快照未同步。

修法：把 `conformance.json` 的 `core_public_symbols` 同步为 49
（纯 name-inventory 快照，不是行为兼容断言）；未修改 test262
测试文件或 harness、未放宽任何检查。此前数轮汇报把常规 CI
记为 success 属误判，在 STATE.md 中更正。

## 验证门禁（每次改动后即跑）

| 门禁 | 结果 |
| --- | --- |
| `moon fmt` / `moon check` | 0 warning, 0 error |
| `moon test` | 2732 / 2732 |
| 6 条固定集 `regression_r24_wbtest.mbt` | 577 / 577 |
| 12,000 条已通过用例零回归 | 12001 / 12001 |
| 六门禁（含 p2 真实 rc=0） | 全绿 |
| verify_charter / verify_async_shim | 全绿 |

## 遗留风险

- 6 条 CI 归零以本轮新 CI run 为准，本地绿不冒充 CI。
- `super[expr]` 计算键与 optional-chain 形式的 SuperProperty 仍走
  旧 `EIndex` 路径，未接入 `ref_super_property`。
- `_this_uninit` 通过隐藏槽建模环境记录的 [[ThisBindingStatus]]；
  箭头/静态块内的 SuperProperty 尚未做全面定向普查。

## 终局 CI 复核

`49127178479`：**61,604 / 89,403 = 68.91%**，6 转绿 / 0 新失败，
I-019 `still 4745`，ORPHANS 0；常规 CI `49127177618` = success。
6 条 Super Reference regression 已按 CI 口径归零，
常规 CI 的 p2 快照欠账已销。阶段仍未完结。
