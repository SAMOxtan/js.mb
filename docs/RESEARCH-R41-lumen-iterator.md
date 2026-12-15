# R41 参考 lumen 设计思路重写惰性迭代器静态方法族（只读研究）

## 摘要

本报告在 `/data/workspace/js.mb`（分支 `fix/builtins-i016-core-intrinsics`，HEAD `f4469a2`）纯只读完成：未改任何源码/工具/状态文件，未运行 `emit_ids.py` 或任何写 `src/host/` 的命令，未执行构建与测试；唯一新增文件即本报告。工作树中另有同轮姊妹文档 `docs/RESEARCH-R41-iterator-static-spec.md`（非本任务产物，未改动）。

结论一：lumen 的惰性不是“状态机库”，而是**栈式协程挂起**。公开可核实的类型只有两个：`Generator { closure, state, ctx }`（文档原话“a parked coroutine that yields values lazily (DESIGN D29)”），`GenState { Start, Suspended, Running, Done }`，其中 `Running` 的语义明确写着“guards re-entrancy”[1][2]。CLI 在 Linux x86-64 上由 corosensei fiber 支撑，standalone 引擎 std-only 构建则默认 JIT[3]。本仓没有 fiber 也没有 async 栈切换（零 FFI + wasm-gc），所以可迁移的不是机制而是这四态协议，落到 `_phase` 四值上同构。

结论二：lumen README 的差分 fuzzer 口径是“三档 tier 跑同一程序，completion value / thrown errors / observable side-effect trace / final global state 四项一致，分歧 delta 最小化入回归语料”[3]；JIT 纪律是“baked offset 运行时逐条测量，不成立就 fail closed 回 checked helper”[3]。映射到本轮惰性静态方法族即五条红线：禁止急切快照、return 不造新结果、Get/@@iterator 次数不得被缓存掩盖、close 逆序且只在 owning 边界触发、慢路径唯一。

结论三：README 明确 test262 为 53,400/53,400 且“including annexB, intl402, and staging”[3]，staging 在口径内意味着 Iterator.concat（ES2026）与 zip/zipKeyed（staging）理论上被覆盖；但 lumen 仓库源码中 concat/zip/zipKeyed 的错误分支写法本次**无法直接核实**（GitHub 页面与 raw 均不可读取），故第三章按委托要求给出“无对应实现可引用、不臆测”的结论，边界约定只从 ecma262 与本仓既有测试事实推导。

## 一、证据分级与核实边界

本报告的每条判断都标注来源等级，避免把“读到的”和“推出来的”混写。下表先给总账，后文引用时不再重复解释等级含义。

表1：本报告证据分三级，lumen 源码级细节有三处无法核实

| 编号 | 事实 | 等级 | 依据 |
|---|---|---|---|
| E1 | `Generator` 三字段与“parked coroutine”定义 | 实测（docs.rs 渲染的公开展库文档） | [1] |
| E2 | `GenState` 四变体及重入守卫语义 | 实测（同上） | [2] |
| E3 | README：tier 选择、difftest 四项一致、JIT fail closed、test262 53,400 含 staging | 实测（搜索引擎全文抓取的 README 正文） | [3] |
| E4 | CLI fiber/corosensei、standalone std-only 默认 JIT | 实测（同 E3 正文） | [3] |
| E5 | lumen 三层 = 树遍历 → 整函数栈字节码（不 deopt）→ 模板 JIT | 既有结论（R18 文档，注明“子智能体 B 读源码核实”） | [4] |
| E6 | shape/IC/PROTO_EPOCH 未迁移、native JIT 规范级不可迁移 | 既有结论 | [5] |
| E7 | 本仓 `iter_record_next` 单次捕获 [[NextMethod]]、iter_close 每次现取 return | 既有结论 + 本报告只读核对 `src/core/iterator.mbt` 第68–89行 | [6] |
| E8 | lumen `Iterator.concat/zip/zipKeyed` 源码错误分支写法 | 无法核实 | GitHub 网页与 raw.githubusercontent 均不可读 |
| E9 | lumen 是否存在名为 `Coroutine`/`Suspend` 的 JS 层公开抽象 | 无法核实；公开文档面只见 `Generator`/`GenState`，fiber 属 CLI 宿主层 | [1][3] |

需要强调 E9：委托里“`Gen`/`Coroutine`/`Suspend` 之类”是示意说法，本报告不替它补名。能在公开文档面坐实的 Rust 标识符只有 `Generator`、`GenState`（`Start`/`Suspended`/`Running`/`Done`）与 `ExecContext`；`corosensei` 是 crates.io 上的第三方 fiber 库名（CLI 依赖，非引擎 crate 内部抽象），standalone 引擎按 README 是 std-only，不含它[3]。后文对照表一律以 E1/E2 的实名为准。

另有一处口径必须与姊妹文档对齐：lumen 的 53,400 是**用例文件数**且含 staging/intl402/annexB，本仓章程分母 89,403 是 default/strict/async 展开后的 case 数并排除 staging 与 intl402。R39 文档已明确“不得用 53,400 替换或稀释本仓库分母”[6]，本轮沿用，R41 验收仍以 89,403 为准。

## 二、惰性生成器与 IteratorRecord 的表达与映射

lumen 在 Rust std-only 下表达惰性的关键取舍是：不写状态机，借宿主栈。JS 层 `Generator` 只是一个“停车牌”——`closure` 记住函数体，`ctx: ExecContext` 在运行时为空（上下文正活在 VM 里），挂起时把整个执行上下文整块存回 `ctx`；`state` 四态只负责协议合法性[1]。恢复执行就是换栈续跑，yield 点之后的局部变量、try/finally 栈、for-of 内层迭代器天然都在原栈上，不需要手工存槽。README 补充的运行时事实是：Linux x86-64 CLI 每条 fiber 预留 64 MiB 虚拟地址、按需提交，池内最多缓存 8 条已结束栈；**放弃一个挂起中的 coroutine，其栈与捕获会留到进程退出**[3]。这一句对第四纪律很关键，见后文。

IteratorRecord 侧，lumen 公开资料没有披露独立的 `IteratorRecord` 结构体名（E8 同类不可核实），可核实的是同一定律的执行形态：README 说两个编译后端“use guarded inline caches and native arithmetic, with checked runtime helpers for other cases”[3]，即协议热点走快路径、语义判定收在 checked helper。本仓 R39 已经做了同构的事——`iter_record_next` 是 7.4.1 [[NextMethod]] 的唯一入口，首次走 `get_prop_accessor` 后按 oid 缓存；`iter_close` 的 `return` 读取按 7.4.6 每次现取、绝不缓存[6][7]。

### 设计思路对照表（不做逐行翻译）

表2：lumen 借栈挂起与 js.mb 显式状态槽在同一协议上同构

| 维度 | lumen（Rust，实测/既有） | js.mb 本轮（MoonBit，建议落点） | 同构点 |
|---|---|---|---|
| 挂起载体 | fiber 栈整体存入 `Generator.ctx` | `_phase` + `_iters` + `_plan` 三个堆槽 | 挂起点的全部语义靠“恢复时能接着走”表达，一个靠栈、一个靠槽 |
| 生命周期 | `GenState::Start/Suspended/Running/Done` | `_phase` 取 0/1/2/3 四值，同名语义 | Start 未启动、Running 挡重入、Done 后恒 `{value:undefined,done:true}` |
| 重入守卫 | `Running … guards re-entrancy`[2] | `_phase == 2` 时再入抛 TypeError | 守卫是状态机自带的，不靠调用方自觉 |
| yield 点 | 协程 `suspend(v)` 原地把控制权交还 | `_plan` 记“当前做到第几个 iterable / 第几列”，函数返回一次即一次 next | 每次 next 只推进一格就返回 |
| 内层迭代器存活 | 在 fiber 栈上自然存活 | `_iters: Array[Value]` 显式持有 IteratorRecord | 不用 Array 快照值，只持记录；惰性由此保住 |
| concat 换源 | `yield*` 语义由 VM 循环处理 | `_plan` 为 `Idx(i)`，done 则 i+1 再 `iter_get` | 下一个 iterable 的 @@iterator 必须推迟到上一源 done 之后才调 |
| zip 对齐 | 多协程各自 suspend，由驱动轮流 resume | `_iters` 定长数组每轮全步一次，按 mode 判定 | “同时推进”在显式槽里体现为一轮一写 |
| 提前终止 | 放弃 coroutine（栈泄漏到进程退出，CLI 已知代价） | `iter_close` 逆序关 `_iters` 中未关的记录 | 浏览器/嵌入式不能接受泄漏，js.mb 必须显式 close，这是与 lumen 刻意不同的一处 |
| IteratorRecord | checked helper + inline cache 收口协议热点 | `iter_record_next` 唯一入口（R39 已落） | 快路径只优化，语义只有一层 |

读表可得一个设计判断：显式状态槽不是 lumen 方案的“降级版”，而是 wasm-gc 约束下的等价物，且在一个点上更严格。lumen 敢在提前终止时扔掉挂起栈，是因为 CLI 进程短命；js.mb 跑在长寿命 Realm 与 CI 6,400 条对拍里，`Iterator.concat` 中途 `return()` 必须真的把未打开的 iterable 一个都不打开、已打开的按逆序 close，否则测试进程的堆与副作用 trace 都会脏。所以 `_phase` 不只是优化守卫，它是 close 唯一能判断“关几个、从哪个关”的依据。

`_plan` 的取值建议保持“数据而非代码”：concat 用游标 `Idx(usize)`；zip/zipKeyed 用 `Step(usize)` 加一个 `Mode`（Shortest/Longest/Strict）与预取的 `padding` 键表；from 不需要 plan（它只是 `iter_get` 的包装），这正好解释为什么 from 的 22 条里挂的是“惰性”而不是“算法”——本仓当前 `ch27_iter_snapshot` 急切填 Array 的写法，等价于把 lumen 的 fiber 在构造期一口气跑到底，语义上就是错的。

## 三、三层差分 fuzzer 与守卫纪律的五条红线

lumen 的 difftest 不是一个工具名，是一条约束写法：每个生成程序在三档 tier 各跑一遍，必须在 completion value、抛错、可观测副作用序列、最终全局状态四项上完全一致，分歧做 delta 最小化后固化进每次运行回放的回归语料[3]。配合 JIT 的“每个烘焙偏移运行时对活类型复测，不成立 fail closed 到 checked helper”[3]，本仓 R18 已把它译作 `SLOW`/`SLOW_STMT` 委托 `eval_expr`/`eval_stmt_comp`[4][5]。落到本轮惰性静态方法族，这套纪律不是口号，是可逐条写进 CR 的红线：

### 红线一：状态机不得持有急切快照

构造期（`Iterator.concat/zip/zipKeyed` 调用本身）只允许做参数校验与 `Record{[[OpenMethod]],[[Iterable]]}` 登记，禁止出现任何 `iter_step_value` 循环或 `ch27_iter_snapshot` 调用。判据直接来自 difftest 的“副作用序列”项：`get-iterator-method-only-once.js` 断言构造后 `iteratorGets==1 && iteratorCalls==0`，急切快照会让 count 在构造期就跳到 N。本仓 from 现有实现踩的正是这条（姊妹文档结论三）。快路径（比如“参数全是本仓原生数组”时预取 length”）即便语义等价也禁止写——它没有 checked helper 兜得住副作用时序。

### 红线二：return 转发不得造新结果

`_phase == 0`（suspended-start）时收到 `return()`：底层迭代器一次都不碰，直接返回 `CreateIterResultObject(undefined, true)`，且这个对象必须是新造的普通对象、不得复用入参、不得透传底层返回的任意对象。进入 `_iters` 后转发时，取 `iter_close` 的结果前必须先 `ToObject`（7.4.6 第二步语义），非对象则抛 TypeError，不得把底层 `return()` 返回的原始值包装成 `{value, done}` 冒充合法结果。判据是 difftest 的“completion value”项：`return-is-not-forwarded-before-initial-start.js` 与一批 `return-returns-non-object` 用例只认这一条路径。本仓 `iter_close` 已是唯一出口[6]，红线是“不许在 concat/zip 里另写一份 close”。

### 红线三：Get 次数与顺序不得被缓存掩盖

`iter_record_next` 的 oid 缓存只服务“同一个 IteratorRecord 多次 IteratorStep”这一情形[7]。静态方法族有三处**必须绕开缓存、按规范现取**：① 构造期每个参数的 `GetMethod(obj, @@iterator)` 按参数序逐个读，第 k 个抛错则第 k+1 个的 getter 不得触发（`arguments-checked-in-order.js`）；② concat 每换一个 iterable 才调一次 `[[OpenMethod]]`，返回值非 Object 当场 TypeError，然后才新建记录走 `iter_record_next`；③ `iter_close` 每次读 `return`（已由 R39 定型）。红线写法：任何新增代码出现 `iter_record_next` 以外的 `get_prop_accessor(rt, x, "next")` 或 `get_value_slot(rt, x, "next")`，CR 直接打回；任何把 @@iterator 结果存进 `_plan` 复用超过一次的写法同理。R39 两次复发（19 条、20 条）全部出自这一类，本轮不得重演。

### 红线四：close 边界唯一且逆序，abrupt 不误关

zip 的 shortest 模式在一路 done 时、strict 模式在长度不齐抛 TypeError 时、concat 在外部 `return()`/`throw()` 穿透 Yield 时，都走同一个 `IteratorCloseAll(_iters, completion)`：从末尾往前关，已关的槽置空去重，单个 close 抛错不得打断其余关闭（按规范让后续错误覆盖或按 completion 传播，二选一须全族一致）。反过来，IteratorStep 本身返回 abrupt（底层 next 抛错）时**不**触发 close——R39 第 6 节已因 `join/does-not-close-on-*` 四条吃过一次[6]。difftest 的“副作用 trace”项会把多关一次 `return` 直接判成分歧。

### 红线五：快路径必须有可证明的等价慢路径，且差分开关常驻

参照 R18 的 `t1_enabled` 双跑差分[4]，本轮惰性族要留一个运行期开关（例如内部 `iter_fast_path: Bool`，默认开、测试可关）：关掉时 concat/zip/zipKeyed 全部走“逐次 `iter_record_next` + 不预取 padding + 不合并空 iterable”的直译路径。两条路径跑同一脚本，EvalOutcome 八字段（kind/value/error_name/phase/message/output/global_keys/module_state）必须逐字段相等，覆盖：空参数 `Iterator.concat()`、单参数、含空数组、无限生成器 + `take(3)`、底层 next 返回非对象、padding 缺键、mode 拼写非法、字符串直传 zip。没有这条开关，红线一到四就只能靠人眼 review，等于没有 difftest。

补一条纪律的纪律：lumen 语料是“分歧即 delta 最小化入回放”[3]，本仓对应物是姊妹文档锁定的 282 条可复现定向批 + 6,400 条全域对拍 + `--neg-watch` 假拒监控。本轮任何一条新红线的违反，表现一定是“定向批全绿但全域对拍变红”，所以全域对拍不是可选项。

## 四、Iterator.concat 类的错误处理约定：无 lumen 实现可引

按委托第三问逐字回答：lumen README 明确 test262 口径为 53,400/53,400 且含 annexB、intl402、staging，JIT 档与 `LUMEN_TIER=interp` 档均跑同一份[3]；Iterator Helpers 属 ES2025 落地、concat 属 ES2026、zip/zipKeyed 在 staging，按此口径逻辑上在覆盖范围内。但是——README 与可读取的公开文档面（docs.rs 公开展库、仓库描述行）没有任何一处给出 concat/zip/zipKeyed 的实现细节或错误分支写法，GitHub 网页与 raw 链接本次均不可读取。**故：无对应实现，不臆测。** 本报告不编写任何“lumen 是这样处理 concat 的”句子。

本轮可依据的边界约定只有两个来源，下文列出时均标明出处，不与 lumen 挂钩：

来源一，ecma262 `sec-iterator.concat` 与 Iterator Sequencing 提案（经姊妹文档 R41 逐条对过 test262 原文）。构造期：参数非 Object → TypeError；`GetMethod(item, @@iterator)` 为 undefined → TypeError；按参数序校验，遇错即停；构造期零次调用 @@iterator。运行期：每次打开才 GetIteratorDirect，返回值非 Object → TypeError；一个源 done 才开下一个；外部 abrupt 才 close 当前源并结束。字符串直传因 `GetMethod` 拿到 undefined 而 TypeError（不经包装），裸迭代器需先 `Iterator.from`。

来源二，本仓已固化的既有行为，本轮不得改动：`iter_is_object` 守卫先于任何转换与 Get(next)（R39 第 6 节定序层①②③④）[6]；`iter_record_next` 单次捕获[7]；`iter_close` 每次现取 return 且不因 IteratorStep 的 abrupt 触发[6]。

表3：concat/zip/zipKeyed/from 边界约定落点（源自规范与本仓，非 lumen）

| 场景 | 判定时机 | 动作 | 本仓承接点 |
|---|---|---|---|
| 参数非对象（含 null、字符串） | 构造期，按参数序 | TypeError，后续参数 getter 不触发 | 新增 `iter_is_object` 前置循环 |
| @@iterator 为 undefined/null | 构造期 | TypeError | `get_value_slot` 取 @@iterator 后判 callable |
| 打开结果非对象 | 首次推进到该源时 | TypeError，已开源逆序 close | `iter_get` 返回后复核 |
| zip 长度不齐 | 运行期每轮 | shortest 停并 close 全部；strict 抛 TypeError 并 close 全部；longest 用预取 padding 填 undefined | `_plan` 的 Mode 分支 + `IteratorCloseAll` |
| zipKeyed 键序 | 构造期 | 按 `ownKeys` 一次定序冻结，padding 只认这些键 | `_plan` 存键表快照（键是数据不是迭代器，可快照） |
| 未启动即 return | 任意 | 不碰底层，返回新 `{value:undefined,done:true}` | `_phase == 0` 早退 |
| from 传裸迭代器 | 构造期 | 走 GetIteratorDirect 包装，不快照 | 替换 `ch27_iter_snapshot` 调用 |

表3 里唯一“可以快照”的是 zipKeyed 的键名表——这是本轮需要向 review 讲清的例外：键是规范要求在调用期枚举并冻结的**数据**，不是迭代状态；把键表快照和把迭代值快照是两件事，后者违红线一，前者不做反而错。

zip/zipKeyed 的 padding 还有一条易漏时序：padding 对象只在 mode 为 `"longest"` 时读取并校验，且键在调用期一次性取完；`"shortest"`/`"strict"` 下 padding 即便写了也不许 Get。这条放 difftest 的副作用 trace 里一跑即现，不需要额外断言代码。

## 五、MoonBit 重写的五条架构纪律

把 lumen 的思路迁进 js.mb，本质是把“栈协程 + guard-fail-to-checked-helper + 四向差分”三件事换成 wasm-gc 能表达的形状。下面五条按“已有 / 本轮必增”标注，供 R41 实施与 CR 直接引用。

### 纪律一（已有）：单一算法层，快路径只做优化

R18 的 tier-1 bytecode JIT 已把“每条指令先守卫，失败 `SLOW` 回 `eval_expr`”落地[4]；R39 把迭代器协议收口到 `iter_record_next` 唯一入口[6]。本轮不新开任何迭代器读取原语：concat/zip/zipKeyed/from 的 next 只能调 `iter_record_next`、`iter_step_value`、`iter_close` 三者，模块内不得出现第二处 `get_prop_accessor(rt, _, "next")`。状态：已有，本轮零新增、只守。

### 纪律二（已有，需扩面）：IteratorRecord 缓存层只缓存“记录内”的东西

缓存层的语义边界在 R39 已证：缓存键是 oid，生命周期是“一次 GetIteratorDirect 到 IteratorClose”。本轮扩展一句成文规则——`_iters` 数组存的就是这些记录，缓存随记录走；凡“跨记录”的读取（@@iterator、构造期参数校验、close 的 return）一律不进 `iter_next_method`。状态：已有机制，本轮新增的是这条书面边界与红三的 grep 级检查。

### 纪律三（本轮必增）：四态 `_phase` 是唯一真源，close 只认它

参照 `GenState` 的 Start/Suspended/Running/Done 与 Running 自带的重入守卫[2]，本轮为 IteratorHelper 对象增 `_phase`（0 未启动 / 1 挂起 / 2 执行中 / 3 完成）与 `_iters`（记录数组，关闭后置空槽）。三条硬约束：入 next 时若 `_phase==2` 抛 TypeError（规范“helper already executing”类断言）；`_phase==3` 后 next 恒返回新造的 `{value:undefined,done:true}`，不再碰 `_iters`；return/throw 从 `_phase` 读出该关的区间，关完置 3。不做 `_phase` 而用 Bool 标记的方案一律不批——Bool 表达不了“未启动”，红线二直接失守。

### 纪律四（本轮必增）：惰性由“持记录不持值”保证，构造期零副作用

`_plan` 只存游标与模式，不存值；concat 换源、zip 每轮推进之前不允许出现任何 `iter_step_value`。from 本轮必须把 `ch27_iter_snapshot` 调用删掉改为 `iter_get` 包装（这是四族里唯一需要改既有代码的一处，也是回归风险最高的一处，须单独跑 for-of/展开/Array.from 定点批）。状态：必增，且是本次唯一允许触碰既有路径的改动。

### 纪律五（本轮必增）：双路径差分开关 + 四向断言入回放

照 R18 `t1_enabled` 的先例[4]与 lumen difftest 的四项一致[3]，新增内部开关控制“快路径/直译路径”切换，定向批每个用例跑两遍比 EvalOutcome 八字段；全域对拍与 `--neg-watch` 沿用姊妹文档口径；任何分歧先做最小复现再改码，禁止调参（R39 方法论[6]）。另需在验收记录里写死：89,403 分母不变、staging 与 intl402 仍排除、53,400 不得入汇报口径。

表4：五条纪律的落地状态与验收锚点

| 纪律 | 状态 | 验收锚点 |
|---|---|---|
| 一 单一算法层 | 已有（R18/R39） | 模块内 `get_prop_accessor(…,"next")` 零新增 |
| 二 缓存只跨同记录 | 已有机制，本轮成文 | 红三三类现取点各有 1 条定向用例 |
| 三 `_phase` 四态唯一真源 | 本轮必增 | 重入 TypeError、Done 后恒 done、suspended-start 不转发 |
| 四 持记录不持值 | 本轮必增（含改 from） | `get-iterator-method-only-once` 族全绿 + for-of/展开定点批 |
| 五 双路径四向差分 | 本轮必增 | 八字段双跑零差异、6,400 对拍零变红、neg-watch 零假拒 |

最后给一条不写进纪律、但决定排期的判断：lumen 敢把惰性交给 fiber，代价是“挂起即泄漏、进程退出才回收”[3]；js.mb 在 wasm-gc 里没有这个退路，纪律三与红线四因此不是风格问题而是内存正确性问题。若实施中发现 `_iters` 逆序 close 与某条 test262 用例冲突，正确动作是回查 7.4.6/IteratorCloseAll 的 completion 传播顺序，不是给 close 加 try/swallow——后者会让 difftest 的副作用 trace 在别处变红，R39 已经付过两次学费。

## 引用来源

[1] https://docs.rs/lumen-lang/latest/lumen/object/struct.Generator.html
> pub struct Generator { pub closure: GcRef, pub state: GenState, pub ctx: ExecContext, } … A generator: a parked coroutine that yields values lazily (DESIGN D29).

[2] https://docs.rs/lumen-lang/latest/lumen/object/enum.GenState.html
> Running Currently running (its context is live in the VM; guards re-entrancy). Done Finished (returned or errored).

[3] 搜索引擎全文抓取的 github.com/lucid-softworks/lumen README 正文（GitHub 网页与 raw.githubusercontent.com/lucid-softworks/lumen/main/README.md 本次均不可读取，故此条为 README 正文的抓取副本，非浏览器直读）
> The execution tiers are also held together by a differential fuzzer: every generated program runs in all three tiers, which must agree on the completion value, thrown errors, the observable side-effect trace, and final global state.
> every baked offset is measured at runtime against the live types and fails closed to the checked helper if anything doesn't hold
> Passes 100% of tc39/test262: 53,400/53,400 (including annexB, intl402, and staging) — on the default JIT tier and under LUMEN_TIER=interp.
> As with the worker backend, abandoning a suspended coroutine retains its stack and captures until process exit.

[4] /data/workspace/js.mb/docs/M7-R18-tier1-bytecode-jit.md（仓库既有文档，只读）
> lumen 三层的真实结构（子智能体 B 读源码核实）：树遍历解释器（唯一语义标准）→ 整个函数一次性编译成栈式字节码（不做 deopt）→ ARM64/x64 模板 JIT；JIT 每条指令先做守卫，失败就跳回 Rust 慢路径函数。

[5] /data/workspace/js.mb/docs/ARCH-lumen-lessons.md（仓库既有文档，只读）
> 每条指令先守卫，失败跳回慢路径。本仓的 SLOW / SLOW_STMT 直接委托 eval_expr / eval_stmt_comp，等价于 lumen JIT 的 guard-failure-to-Rust-slow-path

[6] /data/workspace/js.mb/docs/M7-R39-iterator-record.md（仓库既有文档，只读）
> 本轮把 iter_record_next 做成 IteratorRecord 的唯一入口，等价于给迭代器协议补上 lumen 那层 checked helper 边界，而不是在 7 个调用点各打补丁。

[7] /data/workspace/js.mb/src/core/iterator.mbt 第68–89行（只读核对，未修改）
> // 7.4.1 IteratorRecord: return the record's [[NextMethod]]. The first read goes through 10.1.8 [[Get]] and is cached on the Realm; every later IteratorStep of the same record reuses it.
