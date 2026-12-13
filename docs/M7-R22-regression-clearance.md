# M7-R22：CI 复核、221 条 regression 归零与规范层重构

> 起点：R21 本地 I-001 定向批 2503/2503；首次 CI `49108066750` 全批编译失败
> （`i001_wbtest.mbt` 与 CI 生成批共用 `full_t262_harness` 顶层符号）。
> 改名后 CI `49108986081`：**61,294 / 89,403 = 68.56%**，
> 3,059 转绿 / 221 新失败；I-001 `still = 0` 销账。
> 口径：CI 完整套件为准，本地仅参考。

## 现象 → 根因 → 修法

### 0. CI 批次编译失败（基础设施）

`parallel_gap.py emit` 生成 `src/host/full_t262_gap_wbtest.mbt`，
其 harness helper 与仓库内固定回归批重名，75/75 批全部 0 measured。
修法：固定集 helper 按轮次命名（`i001_harness` / `r22_harness`），
并在本地用 `--release` + 真实 emit 批复现后再推送。

### 1. 15.7 PrivateEnvironment brand 平行栈（25 + 6 条）

嵌套类方法引用外层 `#x` 时，旧实现用「当前执行上下文的 brand」编码
私有键，导致内层 brand 覆盖外层。`private_env_brands` 与
`private_env` 帧平行维护；`private_name_brand_opt` 沿词法帧链找声明者，
`key_private_brand` 把 brand 带在 Reference 里，PrivateFieldGet/Set
直接比对编码键。同时区分「计算属性得到的 `#constructor` 字符串键」
（`is_private_identifier` vs brand-encoded `is_private_prop_key`），
避免 `["#constructor"]` 被误当私有名反射过滤。

### 2. 10.4.1.1 BoundFunction（8 条）

`C.method.bind(C)()` 需要恢复 target 的**整个**私有环境帧链，
而不只是当前 brand。MoonBit 记录字段 immutable，故用
`rt.funcs[bid] = {..rt.funcs[bid], private_names: ..., private_env_brands: ...}`
的结构更新语法安装。

### 3. 18.2.1.1 PerformEval 的 direct/indirect 分流（20 + 4 条）

- `rt.eval_direct` 由 ECall 求值器按「callee 是解析到 %eval% 的
  IdentifierReference」设置；indirect eval 不再继承 strictness、
  PrivateEnvironment 与 [[NewTarget]] parse goal。
- `8.3.2 GetThisEnvironment`：Env 新增 `this_mode_lexical`，
  `env_has_function_record` 跳过箭头环境，使
  `() => eval('new.target;')` 得到 SyntaxError，而普通函数 direct eval
  仍可读取 `new.target`。
- indirect eval 强制 Script parse goal（`allow_fun=false`），
  求值环境取调用者环境链根，保证 harness 全局声明可见。

### 4. 13.3.6 SuperProperty（2 条，能力补齐）

类方法/构造函数安装 `_home_obj`（实例元素为 proto，静态元素为 F）；
调用时写入 `_super_home`；`ref_super_property` 按
MakeSuperPropertyReference 构造 Reference（base = GetSuperBase，
[[ThisValue]] = 实际 this），`get_value` / `put_value` /
ECall 的 member 分支统一走它。`spec_get_prototype_of` 补
15.7.14 派生构造函数 [[Prototype]] = superclass，使
`super.method()` 与 `super.x` 的静态 getter 正确解析。

### 5. 20.4.1 Symbol 的 [[Construct]]（4 条 + is-constructor）

`isConstructor(Symbol)` 为 true（Reflect.construct 可作 newTarget），
但 `new Symbol()` 抛 TypeError；从 `native_is_constructor` 的
non_ctors 表移除 "Symbol"，`new_ch20` 保持抛错。
`class S extends Symbol {}` 合法，`new S()` 按 13.3.7.1 传递后抛错。

### 6. 13.3.7.1 SuperCall 返回既有对象（2 条）

`class C extends Base { #field; ... }` 且 Base 的 constructor
返回外部对象 o 时，派生类的 this binding 与字段初始化都应落在 o 上。
用 arena 阈值区分「SuperCall 内新建的对象」与「base 显式 return 的
既有对象」：仅后者采用 result 作为 `_this_binding`、stamp 派生类
private brand，并让 [[Construct]] 采用该对象。前者保持既有 arena
路径，避免 128 条 Iterator 派生类回归。

### 7. 相邻能力（R21 链上已落地）

13.16 逗号表达式 `KSeqItem` 逐项求值、27.7.5 async 返回
`ch27_resolve` adopting、10.5 Proxy 的 ownKeys /
getOwnPropertyDescriptor 与 7.3.17 CopyDataProperties。

## 验证门禁（每次改动后即跑）

| 门禁 | 结果 |
| --- | --- |
| `moon fmt` / `moon check` | 0 warning, 0 error |
| `moon test` | 2725 / 2725 |
| 221 条回归固定集 | 570 / 570 |
| 12,000 条已通过用例零回归 | 12001 / 12001 |
| `triage.py --neg-watch`（8955 条 parse-negative） | 真实回归 0 |
| 六门禁 / verify_charter / verify_async_shim | 全绿 |

中途两次暴露的回归都按条款收窄修复：12k 门禁的 10 条 annexB
indirect eval（`fnGlobalObject is not defined`）→ parse goal 与环境分离；
221 定向批的 26 条 indirect new.target → 强制 Script goal。
另有一次 128 条 Iterator 回归 → arena 阈值区分。

## 遗留风险

- 221 条 CI 归零以本轮新 CI run 为准，本地绿不冒充 CI。
- SuperProperty 的 [[HomeObject]] 通过 `_home_obj` 隐藏槽建模，
  `super[expr]` 计算键与 optional-chain 形式仍走旧路径。
- Symbol 作为 newTarget 的 GetPrototypeFromConstructor 只在
  类继承路径验证；Proxy 的其余 11 个 internal methods 未实现。
- arena 阈值法对「base constructor 返回本次 SuperCall 内新建对象」
  的情形仍采用旧 receiver；需在后续迭代器/内建子类化轮次补全。
