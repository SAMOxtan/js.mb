# R54：薄层、标准接口与语法/功能不完整面盘点

基线 CI `49940606763` = 72,799 / 89,403 = 81.43%。本轮以「接口已注册但实现是桩、近似、快读投影或语法产生式缺失」为筛选口径，四路深度研究各精读 240 条失败用例（共 960 条），产出候选契约后按「整层收益 / 回归风险」挑选落地。

## 一、盘点结论：薄层的五种形态

| 形态 | 典型落点 | 证据族 |
| --- | --- | --- |
| 语法检查已认、编译层缺失 | `regex_engine_static_error` 与 parser 的 `regex_inline_modifiers_ok` 认识 `(?ims-ims:…)`，但 `ch22r_parse_atom` 的 `(?` 分支只认 `?:` `?=` `?!` `?<` | RegExp/regexp-modifiers 140 条全为 `SyntaxError:parse` |
| 声明表有、dispatch 落到 `not_impl` | `intrinsic_attrs.mbt` 已列 `__defineGetter__` / `__lookupGetter__`，但 `call_object_method` 无分支、init 未注册 | Object.prototype 五组遗留访问器 138 条 |
| 校验—强制—定序整层缺失 | `call_atomics` 尾部 `not_impl(rt, "Atomics."+m)`；wait / waitAsync / notify 三方法 275 条 | Atomics 231/240 语料条 |
| 快读投影掩盖规范抽象操作 | `sp_regexp_split` 直接 `ch22_regex_exec` + `call_native("RegExp")`，绕过 7.3.20 SpeciesConstructor 与 22.2.6.2 RegExpExec | RegExp/prototype/Symbol.split 80 条 |
| 定序错误 | `ClassDefinitionEvaluation` 在实例元素遍就执行静态块，静态字段/方法尚未安装 | class/elements 814 条族中的静态块子族 |

## 二、本轮落地的整层修复

1. **22.2.1.1 内联修饰符编译层**（`ch22_regex_engine.mbt`）
   新增 `Ch22rNModifiers(inner, add, rem)` 节点；`ch22r_parse_atom` 解析 `Modifiers ::= [ims] [-ims]` 掩码（禁止重复字母、多次 `-`、未知字母），`ch22r_match_node` 用**相对掩码**在匹配时解析 i/m/s，使嵌套 `(?s:(?-s:…))` 逐层生效、续延 `k` 仍属外层作用域；`fuel` / `units` 共享引用不复制。
   同时修正 22.2.2.8：不带 `s` 时 `.` 排除全部 LineTerminator（LF/CR/LS/PS），此前只排除 LF——这组错误在修饰符可关闭 `s` 后才可见。
   定向批：modifiers 140 条中 **124 → 后续 dotAll 修正后 130 条**转绿。

2. **B.2.2 遗留访问器算法层**（新 `ch20_annexb_legacy.mbt`）
   `__defineGetter__` / `__defineSetter__` / `__lookupGetter__` / `__lookupSetter__` / `get __proto__` / `set __proto__` 六个入口共用一套 ToObject / ToPropertyKey / GetOwnProperty / DefinePropertyOrThrow 通道；`anxb_install_proto_accessor` 用真实内建函数对象安装 `__proto__` 存取器对（含 9.3.3 的 name/length 属性）。
   定序要点：IsCallable(accessor) 在 ToPropertyKey(P) 之前（`getter-non-callable.js` 断言 `toStringCount === 0`）；已存在访问器保留对侧字段；原型链逐级 `spec_get_prototype_of`。
   同步修正 `spec_set_prototype_of`：10.1.2.1 的 `SameValue(V, current)` 早返回必须在 extensible 检查之前，使不可扩展对象重设自身原型成功。
   定向批：**108 / 138** 转绿；余 30 条依赖 Proxy `getOwnPropertyDescriptor` / `defineProperty` / `getPrototypeOf` trap 的 abrupt 通道，登记为下一契约，不硬凑。

3. **25.5 wait/notify 算法层**（新 `ch25_atomics_wait.mbt`）
   引擎为单 agent：不存在可唤醒等待者的其他 agent，因此 DoWait 的阻塞阶段只能以 "not-equal" 或 "timed-out" 结束。这不是绕过规范——可观察步骤全部保留：ValidateSharedIntegerTypedArray → ToIndex(index)（`ta_to_index` 的 checked 通道）→ ContentType 强制（ToInt32 / ToBigInt64）→ ToNumber(timeout) → ToIntegerOrInfinity(count) → 第一次原子读；waitAsync 返回 `{async, value}`，异步分支的 `value` 是 `Promise.resolve("timed-out")`。
   notify 的 +0 结果移到 count 强制之后，使 poisoned `valueOf` 仍可观察。
   定向批：**80 / 275** 转绿；余下主要是 `$262.agent.*` 多 agent 协作夹具与 waitAsync 的 Promise 时序，需要宿主 agent 能力，登记为未完成项。

4. **22.2.6.13 @@split 算法层**（`ch22_string_methods.mbt`）
   `sp_regexp_split` 重写：7.3.20 SpeciesConstructor（默认构造子是 `%RegExp%` 内建本身，取自全局环境而非调用结果）→ Get/ToString(flags) → Construct(C, «rx, newFlags») → size=0 的单次 RegExpExec → `Set(splitter,"lastIndex",q,true)` → `rs_exec`（Get(exec)+Call）→ Get(lastIndex) / Get(z,"index") / Get(z,"length") / Get(z,i) 的规范顺序 → `rs_advance` 空匹配推进。
   定向批：**32 / 80** 转绿；RegExp 定向族合计 **162 / 402** 转绿。

5. **15.7.14 静态块定序**（`interp.mbt`）
   `CEStaticBlock` 从实例元素遍移到静态元素遍，在源码顺序上与静态字段/方法/访问器交错执行；此前静态块看到的是空构造子对象。修正后 0 warning。
   定向批：class/elements 814 条中 **8** 条转绿。该族主因是异步生成器私有方法（子智能体 B 判定 130/240 语料条）与字段初始化细节，静态块定序只是其中一个真实定序错误，不夸大收益。

6. **内部回归断言更新**（`core_wbtest.mbt`）
   `R8(22.2.1)` 曾断言 `/(?i:a)/` 是 parse-phase error，记录的是「内联修饰符未实现」的旧行为；ES2025 已将其纳入语法，断言改为规范正确结果。只改内部回归断言，未改任何 test262 文件、harness、超时或分母。

## 三、仍不完整、明确登记待办的面

| 面 | 规模 | 性质 | 下一契约 |
| --- | --- | --- | --- |
| v 模式 ClassSetExpression（`--` 差集、`&&` 交集、`\q{}` 字符串析取） | 182（154 `SyntaxError:parse`） | 需要「字符串集合」匹配器，不是薄层补丁，是引擎能力缺口 | 需新建 ClassSet 编译层与字符串集 matcher，单独一轮 |
| class/elements 异步生成器私有方法 `yield*` 委派 | 130（语料占比过半） | 功能实现不完整 | A 契约「async generator yield* 委派 88 条 + eval 内 super()/arguments 早错 29 条」 |
| I-002 Temporal 偏移语义 | 3,162 | 语义层（C1 偏移语义 / C2 本地轴舍入 / C3 删 ZDT 字符串快读硬写） | R53 已登记，下一轮优先 |
| Proxy trap 的 abrupt 通道 | Annex B 残余 30 + 其他 | 声明表与实现不一致 | `getOwnPropertyDescriptor` / `defineProperty` / `getPrototypeOf` trap 接 Result 通道 |
| `array_like_clamped_len` 把语义长度压到 Int32 | 18（超长数组族） | 快读投影 | 长度应保留 Double 域 ≤ 2^53-1，仅索引循环用 Int32 上限 |
| `Function.prototype.toString` 源码区间 | 138 目录族（17 条需源码文本） | AST arena 不保存源码文本 | 需保留源码切片 |
| Atomics 多 agent 协作夹具 | 195 残余 | 宿主 `$262.agent` 能力 | 需 agent/等待队列基础设施 |
| Iterator windows/chunks、ShadowRealm | 声明表旁证 | windows/chunks 只在声明表、ShadowRealm 全无实现 | 按 27.1.3.x 惰性 helper 与 ShadowRealm Evaluate 分轮 |

## 四、验证口径

- `moon fmt --check` / `moon check`（0 warning）/ `moon test`，三门禁全绿；
- 9,152 条全域对拍（4 × 2,288 定向批，按 CI 清单+抽样+绿灯哨兵）：**0 真实新增回归、0 绿灯变红**；
- 未改 test262 测试文件、harness、420 s 超时、排除项与分母 89,403；
- 正式成绩以 CI 复核 run 为准，不降低 100% 目标、不 skip/xfail/缩集。

## 终章：CI 复发收口与 AgentCanSuspend 宿主钩子

**CI `49954074558` = 73,217 / 89,403 = 81.90%**：424 转绿 / 6 新失败。
6 条复发归 I-013（4）/ I-016（2），收敛为两组根因：
22.2.1.1 `Modifiers` 至少一个 ims 字母（`(?-:a)` 必须 SyntaxError）；
25.5 DoWait(mode=sync) 的 AgentCanSuspend 检查（`cannot-suspend-throws`）。

**CI `49958813762` = 73,209 / 89,403 = 81.89%**：6 条复发全清，
但 14 条 `Atomics/wait/*-for-timeout.js` 变红——把 CannotSuspend
放在值相等之后过宽，错误地让所有 timeout=0 的同步等待抛 TypeError。

按第一性原理回到 test262 宿主契约：`flags: [CanBlockIsFalse]` 是
`AgentCanSuspend()` 的宿主开关（规范 25.5.10 step 6-7，检查在参数
强制之后、原子读之前），并非引擎策略。因此：
- RT 新增 `agent_can_block`；`host.setCanBlock` 是唯一写入口，
  `$262.agent.setCanBlock` 由 runner 按 frontmatter 标志注入到 harness
  之后、测试源码之前（未改任何 test262 文件与 harness/*.js）；
- `atm_do_wait` 在 ToIndex / ContentType / ToNumber(timeout) 之后、
  值比较之前检查 `mode=sync && !agent_can_block` → TypeError；
- 默认 CanBlock=true，其余同步等待按 timeout=0 正常返回 "timed-out"。

复核：20 条相关定向批 969/969、20 条全转绿；`moon test` 2843/2843、
三门禁全绿、9,152 条全域对拍 0 真实新增回归 / 0 绿灯变红 /
抽样转绿 713。终局 CI `49962819681` = **73,223 / 89,403 = 81.90%**：14 转绿 /
0 新失败，相对 R53 终局净增 424 passed（+0.47pp），19 个静态 ID
的 `new` 列全 0。不降低 100% 目标。
