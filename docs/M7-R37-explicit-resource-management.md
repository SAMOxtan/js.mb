# R37 — ES2026 显式资源管理整层落地

## 选债判据与杠杆

基线 `49459265246` = 66,555 / 89,403（74.44%），22,848 失败。
按 `EV = n × P_close × (1−0.5R)/C` 在桶内再聚类，选中此前从未实现的
**27.4 显式资源管理**能力域：`DisposableStack`、
`AsyncDisposableStack`、`SuppressedError` 三个 intrinsic 完全缺失，
`Symbol.dispose` / `Symbol.asyncDispose` 两个 well-known symbol 未安装。

这不是「按目录名匹配关键字」：先对 1,693 条 `verifyProperty` 失败做
300 条确定性分层消息普查，Top 根因是
`ReferenceError:DisposableStack is not defined`（36）与
`ReferenceError:AsyncDisposableStack is not defined`（36），
再用官方夹具的 `esid` 反向确认条款族
（`sec-disposablestack.prototype.use` 19、
`sec-asyncdisposablestack.prototype.disposeAsync` 19、
`sec-suppressederror-constructor` 11 …），
才锁定一个内聚的抽象操作层。定向批 461 条。

按章程在 STATE.md 记录 Step 3 偏离：open=20 时推进能力域而非按
③ 取最大余额桶，理由是 I-019 为纯度 62% 的兜底桶，而本层
`n × purity` 更高；阶段不推进、分母与选债口径不变、
`new` 列必须全 0。

## 条款级实现（一次建层，不逐例打补丁）

新建 `src/core/ch27_disposable.mbt`，作为唯一算法层：

- **对象图**：栈 = arena 对象，`kind` 为 intrinsic brand，
  `_dispose_state` / `_dispose_stack` 两个隐藏槽在
  `value.mbt` 的 [[OwnPropertyKeys]] 投影边界过滤，
  `Object.keys(stack)` / `getOwnPropertyNames` 只看原型链。
- **AddDisposableResource**：`use`（GetMethod 一次捕获
  @@dispose / @@asyncDispose，异步栈缺 @@asyncDispose 时按 27.4
  回退 @@dispose）、`adopt`、`defer` 统一写成
  `[tag, resource, onDispose]` 三元组，`DisposeResources` 单一逆序循环。
- **DisposeResources**：捕获每个 abrupt completion，多个错误用
  `SuppressedError` 链聚合（后抛的作 `error`，先抛的作
  `suppressed`）；`disposeAsync` 返回 resolved/rejected Promise。
- **move**：O(1) 移交资源列表对象，原栈仅翻状态位，不执行 disposer；
  子类化时新栈仍是 intrinsic 而非派生类（官方
  `still-returns-new-disposablestack-when-subclassed.js`）。
- **disposed getter**：`def_getter` 产出 `get disposed` 名字与
  `length = 0` 的函数级属性（`builtins.mbt` 补齐），
  `@@toStringTag` 用不可写不可枚举可配置的数据属性而非 getter。
- **SuppressedError**：`error` / `suppressed` 自有属性，
  `message` 仅第三参数非 undefined 时 ToString 后安装；
  原型 `name` / `message` 属性标志按 20.5 设置。

横切依赖（同一根因链，必须同轮修完，否则「假通过转正例」）：

1. `ch20_fundamental.mbt` 的 20.4.2 well-known symbol 表补
   `asyncDispose` / `dispose`。
2. `native_dispatch.mbt` 增加 `call_disposable` 单一分派入口；
   `call_native_new_t` 对两个栈构造器走
   `ds_new_stack_t`（GetPrototypeFromConstructor 用
   `get_prop_accessor` 读 `newTarget.prototype`，accessor 恰好一次且
   abrupt completion 传播）。
3. `reflect_construct` 改用 `call_native_new_t` 传 newTarget；
   `is_constructor_value` 补 10.5 Proxy exotic 的 [[Construct]] 判定。
4. `ds_native_ctor` 泛化 SuperCall 的 native base 判定：
   13.3.7.1 BindThisValue 用 fresh brand 对象作 this binding，
   使 `class C extends DisposableStack {}` 的实例保留 intrinsic brand。
5. `init_ch27` 调 `init_disposable` 安装全局与原型。

## 验证

- `moon fmt/check` 0 warning、`moon test` 2842/2842
- 三门禁（verify_charter / p2/verify / verify_async_shim）全绿
- `triage.py --neg-watch`：真实新增假拒 **0**
- 461 条定向批：**384 转绿 / 77 仍失败**；
  剩余主要是 `using` / `await-using` 语法层（46 条，属另一层）
  与异步微任务时序（I-009），不是本层缺口
- 3,000 条零回归哨兵（分 3 批，章程排除项外有效 2,712 条）：
  基线失败 737 条中 172 条转绿，**真实新增回归 0**
- 未改测试文件、harness、420 s 超时、排除项与分母

## 方法论

- 声明数据、对象图、分派、SuperCall brand、accessor 属性标志是
  **一条链**；只装 intrinsic 不修 newTarget 传播，会立刻把
  `prototype-from-newtarget-*` 整族变成新失败。本轮先列出全部
  横切依赖再动手，避免 R34/R35/R36 那种「装一层、暴露邻层契约」的复发。
- 剩余 77 条按层归位：`using`/`await-using` 是 15.9 语法产生式，
  异步时序是 9.5 Jobs；不塞进本层打补丁。

## CI 终局复核（run `49472340301`）

**66,979 / 89,403 = 74.92%**，249/249 批、`integrity: []`、
`excluded_batches: 0`、分母完整、ORPHANS 0、wall 602.3 s。
分项：language 13,814/20,428、built-ins 27,514/42,593、
annexB 645/1,376、harness 168/168（+424 全部落在 built-ins）。

`close_issue.py` 相对 `ci_failures_49459265246.json.gz`：
**424 转绿 / 0 新失败**。按 ID：I-012 −339、I-013 −34、
I-008 −28、I-011 −13、I-010 −6、I-021 −4；
19 个静态 ID 的 `new` 列全 0，无复发、无 ORPHANS。

本地 461 条定向批预测 384 转绿，CI 实测 424：
多出的 40 条是同轮 5 条横切依赖的连带收益
（accessor `get <key>` 名字与 length、Proxy [[Construct]]、
SuperCall brand 泛化、newTarget 传播），
方向一致且预测保守。0 新失败证明「先列全横切依赖再动手」
确实堵住了 R34–R36 那种装一层暴露邻层的复发。
