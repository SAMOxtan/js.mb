# R36 — SuperCall brand 传播与声明表的第二数据源

## CI 基线（本轮起点）

`49456446624` = **66,529 / 89,403 = 74.41%**，249/249 批、
`integrity: []`、分母完整、ORPHANS 0、wall 563.5 s。
`close_issue.py` 相对 `ci_failures_49453892993.json.gz`：
**84 转绿 / 4 新失败**。R35 的 68 条 Step 2 ① 复发全部在 CI 上确认清零。

## 4 条新失败（Step 2 ①）

`String/prototype/toLocaleLowerCase/S15.5.4.17_A11.js` 与
`toLocaleUpperCase/S15.5.4.19_A11.js`（default + strict）。

根因不是新功能缺失，而是**声明表数据源不全**：R35 把
`intrinsic_attrs` 行的 `length` 由「缺失即 0.0」修正为 `Double?`
后，`toLocaleLowerCase` / `toLocaleUpperCase` 落回
`builtin_length_of` 的尾名表，而尾名表没有这两项，默认 1.0；
规范（21.1.3）与 Sputnik 官方夹具要求 **0**。
R34 那版错误的 0.0 恰好把这 4 条蒙成通过，属于「负例假绿」的镜像。

**结构性修复（不逐例打补丁）**：`emit_intrinsic_attrs.py` 增加第二
机械数据源——扫描官方 Sputnik 老夹具里
`if (<intrinsic>.length !== N)` 断言，共 15 个表达式、值全部唯一且
与现代 `length.js` 夹具零冲突；把值写入同一张全名声明表。
于是「规范给 0 而尾名表默认 1」这一整类缺口被数据层一次性堵住，
而不是往 `builtin_length_of` 里再加两个特判。
生成器现在同时产出 673 条声明，其中 621 条有明确 length 值。

## Temporal 子类化能力域（13.3.7.1 / 10.2.2）

### 现象

`test/built-ins/Temporal/*/subclass.js`（16 条）报
`TypeError: Temporal.Duration method called on incompatible receiver`；
`checkSubclassingIgnored` 90 条、`subclassing-ignored` 等共 114 条
同域。诊断显示 `new C(...)` 得到的对象 `kind == "Object"`，
而不是 `"Temporal.Duration"`。

### 三层根因（必须同时修，缺一层仍失败）

1. **7.3.13 / 10.2.4**：`native_is_constructor` 把任何含 "." 的
   dispatch 名一律判为非构造器。八个 `Temporal.<Ctor>` 构造器正是由
   `make_native_func` 用全名安装的，导致 `class C extends
   Temporal.Duration` 直接 TypeError。改为只对 `Temporal.` 前缀且
   尾名在八个构造器白名单内时返回 true，其余含 "." 仍为非构造器。
2. **10.2.2 OrdinaryCreateFromConstructor**：新增
   `call_native_new_t(rt, name, args, new_target)`，把 `newTarget`
   从 `construct` / `construct_newtarget` / SuperCall 一路传到
   `tm_construct`；新增 `tm_new_from_constructor`，用
   `newTarget.prototype` 作 [[Prototype]]、仍以 `tm_brand(cname)`
   作内部 brand。`call_native_new` 保留为薄封装（无 newTarget）。
3. **13.3.7.1 SuperCall step 8 BindThisValue(F, result)**：
   派生类 `[[Construct]]` 预先建的 `_super_this` 是普通 "Object"，
   `super.constructor` 分派在 result 为 fresh 时一律返回
   `VUndefined`，于是 `super_this` 为空、`[[Construct]]` 返回预建
   普通对象，brand 丢失；`_this_binding` 也指向它。
   修复：`super.constructor` 对 native-backed base 且 result fresh
   返回 result；`_this_binding` 赋值同样优先取 result。
   两处都限定在 `Temporal.` 前缀，普通派生类路径完全不变。

修复后 `class C extends Temporal.Duration {}` 的实例
`getPrototypeOf(x) === C.prototype`、`x instanceof Temporal.Duration`、
`x.days === 1` 全部成立。114 条定向批本地 12 条转绿（其余
102 条属 `checkSubclassingIgnored` 的选项算法与 `undefined is not
a function`，是 I-002 的选项层余额，不是本层缺口）。

## 验证

`moon fmt/check` 0 warning、`moon test` 2842/2842、三门禁全绿、
neg-watch 真实新增假拒 0、4 条复发定向批 692/692 全绿、
2,461 条综合定向批相对 R33 基线预测 575 转绿。
未改测试文件、harness、420 s 超时、排除项与分母。

## 方法论

- 「缺失字段」与「数据源不全」是同一类错误的两种表现：
  声明数据必须由**所有官方夹具机械派生**，不能靠回退默认值猜。
- 分层能力域要一次修完所有层次：本次若只改构造器判定或只改
  newTarget 传播，`[[Construct]]` 仍返回错误对象，等于白改。
  诊断必须落到「对象 kind」这一层，不能停在消息文本。

## CI 终局复核（run `49459265246`）

**66,555 / 89,403 = 74.44%**，249/249 批、`integrity: []`、
`excluded_batches: 0`、分母完整、ORPHANS 0、wall 606.7 s。
分项：language 13,814/20,428、built-ins 27,090/42,593、
annexB 651/1,376、harness 168/168。

`close_issue.py` 相对 `ci_failures_49456446624.json.gz`：
**26 转绿 / 0 新失败**，按 ID：I-002 −22（Temporal 子类化）、
I-016 −4（Sputnik 声明数据源）。19 个静态 ID 的 `new` 列全 0，
R36 的 4 条 ① 复发在 CI 上确认清零，无 ORPHANS。

相对本轮起点 `49453892993`（66,449 / 74.33%）：
**净 +106 passed / 0 新失败**，复发全清。
