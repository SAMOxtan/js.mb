# R18 — JIT 落地：现象 → 根因 → 修法 → 验收 → 遗留风险

> 本轮按章程 Step 0→8 执行。CI 口径以 `test262-full.yml` 的 75/75 batch
> 全量 run 为准；本地定向批、差分单测与吞吐数字仅作参考。
> 语义依据：tc39/ecma262 main（17th ed / ES2026）；架构参照
> `github.com/lucid-softworks/lumen`，用 MoonBit 重写，不逐行翻译。

## 一、现象与策略偏离

用户明确指令「jit 也要想办法实现」。`docs/ARCH-lumen-lessons.md` 自 R4 起把
「native template JIT (ARM64/x64)」判为「不可迁移：JIT 需要可执行内存映射」，
`docs/M7-R9-property-internal-methods.md`、`docs/M7-full-test262-gap.md`
与 STATE.md / ISSUES.md 多处重复该结论。本轮用 4 个深度研究子智能体并行
拆解工具链、lumen 源码、引擎落点、章程口径，再用第一性原理重审。

章程「功能开发条件」要求 open=0 且 CI 全绿才可推进新阶段；本轮起点是
open 21、CI 64.39%（run `49014495581`）。故按「确需偏离时在 STATE.md
记录原因」写入显式偏离：**current_stage 仍为 M7-收尾冲 100%，不推进阶段、
不标 DONE；Step 1~8 与 Step 2 选债口径不变；JIT 作为还债循环内的架构性
子任务挂在独立分支 `feat/jit-bytecode-tier`；分母恒 89,403、排除项恒为
staging + intl402；JIT 合入前后任一 ID 的 `new` 列必须为 0，违则整分支回滚。**
不新增 issue ID：章程禁新增 ID 的语境是 Step 1c 的 CI 失败聚类，JIT 不产生
失败；若产生失败则按真实根因归入既有 ID 并当轮清零。

## 二、根因：native 机器码 JIT 为什么不可能（规范级）

JIT 的本质是「把数据当指令取指执行」，要求 (a) 可写可执行内存页、
(b) 整数转函数指针调用、或 (c) 让宿主把字节串实例化为模块。wasm-gc
**三条全断，且是规范不变量而非实现缺陷**：

1. 控制流结构化：分支只能指向结构化构造，不存在间接跳转/寄存器间接分支。
2. 线性内存只是数据；wasm-gc 下 MoonBit 数据结构以 `struct`/`array`
   引用类型表达，默认不用线性内存，写内存改不到指令流。
3. 间接调用只能经 table 且 Validation 阶段做类型校验；`FuncRef` 的 ABI
   是 `funcref`，无法从 `Int` 构造，MoonBit 没有 int→fn 的表达。
4. 模块实例化属于 embedder（WebAssembly 规范 1.2.2），运行中的 wasm
   实例载入不了新代码。

`moon build --help` 的 `--target` 只有 wasm / wasm-gc / js / native / llvm；
CI 唯一执行的是 `moon test --release` 的 wasm-gc。native 路径必须
`extern "c"` 调 mmap/mprotect/dlopen，即 FFI；本地
`/data/workspace/.moon/lib/core` 全量包 grep `mmap|mprotect|dlopen` 零命中。
**零 FFI 下 native 机器码 JIT 可行路径数为 0。** 历史结论成立，但理由从
「需要可执行内存映射」升级为上述规范级论证，使「换个后端试试」无法反驳。

被否决的伪路径：生成 wasm 二进制再在引擎内解释（解释器的解释器，净负
收益）；生成 MoonBit 源码再调 `moon build`（进程调用即 FFI，CI 里 wasm
实例不可载入产物）；只加个缓存就说实现 JIT（无可证伪的编译与派发证据）。

## 三、约束内能做到的最高层：Tier-1 bytecode JIT

JIT 的学术定义是「运行时把源表示编译为另一种可执行表示再执行」，与是否
落到 CPU 无关。约束内的天花板是 **运行时 AST→紧凑字节码 + 直接线程化
派发 + 慢路径回退**，即 V8/SpiderMonkey 口径的 baseline tier。

lumen 三层的真实结构（子智能体 B 读源码核实）：树遍历解释器（唯一语义
标准）→ 整个函数一次性编译成栈式字节码（不做 deopt）→ ARM64/x64 模板
JIT；**JIT 每条指令先做守卫，失败就跳回 Rust 慢路径函数**。本轮把这套
「守卫失败→慢路径」算法用 MoonBit 重写，但不生成机器码：
`SLOW` / `SLOW_STMT` 指令直接委托 `eval_expr` / `eval_stmt_comp`。这不是
妥协，是与 lumen 机器码层同构的架构对齐。

对应规范依据：14.7.2.2（循环 100000 次上限）、13.15.2（赋值先取
Reference 再求 RHS）、13.2.13 / 10.2.1（函数体 child 环境与词法绑定）、
6.2.4 Completion Record、9.5 / 27.2.1.2（微任务只能由宿主策略排空）。

## 四、修法（按层，模块边界不变）

- **`src/core/tier1_compile.mbt`**：`T1Op` 无参枚举（wasm-gc 下按整数
  编译，不装箱）+ 平行 `Array[Int32]` 操作数流 + 常量/名字/表达式/语句
  池。编译期谓词拒绝会被外层循环消费的 completion（break/continue/
  label/with/try）与 `for (let …)` 头；其余语句按子集展开成跳转，
  复杂节点编成 `SLOW` / `SLOW_STMT`。赋值走 `PUSHREF`/`PUTREF` 保持
  13.15.2 的求值顺序；`ECond`/`ESeq` 用跳转与 POP 展开。
- **缓存身份（关键正确性修复）**：函数 id 每个 Script 从 0 重启，纯
  `fid` 全局缓存会让两个 Script 共用编译产物。`RT` 增加
  `t1_gen : Array[Int32]`，`new_rt()` 取全局递增代际，缓存 key 为
  `(t1_gen, fid)`，与 RT 里「Realm-scoped 状态不跨 evaluation 共享」的
  既有设计一致。
- **`src/core/tier1_vm.mbt`**：单层派发循环，每条指令 `tick(rt)`；
  所有值运算委托 `apply_binop` / `to_boolean` / `resolve_binding` /
  `get_value` / `put_value`，VM 内不出现裸 MoonBit 算术，故 -0、NaN、
  `%`、`**`、ToPropertyKey 与错误文案不可能分叉；不排空微任务、不内联
  展开 JS 调用（`max_call_depth = 64` 不变）；`LOOPBACK` 复刻
  `eval_while_comp` 的 100000 次上限。
- **`src/core/interp.mbt`**：`call_value` 的 VFunc 分支把
  `eval_block_comp` 换成 `tier1_body`，约 6 行；未编译/被拒的函数体原样
  走 AST tier。
- **确定性计数器**：`t1_units` / `t1_ops` / `t1_slow` 证明「编译发生了、
  派发循环真的跑了」，而不是只加了个缓存。
- **`src/core/tier1_wbtest.mbt`**：5 个差分测试，同一 Script 用
  `t1_enabled` 开关跑两遍，比对 EvalOutcome 全部 8 个字段（kind / value /
  error_name / phase / message / output / global_keys / module_state）。
  覆盖 -0、NaN、进制字符串转换、位运算、幂、赋值顺序、短路委托、
  ECond/ESeq、while 控制流与循环上限、throw / try / eval / with / for、
  嵌套函数调用。

零新增 `pub` 符号：`tools/p2/verify.py` 的 `core_public_symbols` 是源码
正则实时计数，保持 47，conformance.json 接口盘点未动。

## 五、验收（本地仅参考，CI 为准）

- `moon fmt --check` / `moon check` / `moon build` / `moon test`：
  全绿，**2155 / 2155**（原 2150 + 5 个新差分测试），0 warning。
- 定点零回归批：从 run `49014495581` 的通过集（57,570 条，
  与 CI 分子逐条一致）固定种子抽样 → 2,000 条 `2001/2001`、
  12,000 条 `12001/12001`，均 0 失败。
- 四道门禁：`verify_charter.py`（分母 89,403、排除项仅 staging 2,769 +
  intl402 6,842）、`verify_async_shim.py`、`p2/verify.py`（16 字段快照
  全匹配）、`module/verify.py` 全绿。
- 修复提交：`f919c64`（分支 `feat/jit-bytecode-tier`）。
- **CI 复核（终局）**：run `49019912038`（sha `f919c64`，75/75 batch、
  `excluded_batches: 0`、`integrity: []`、wall 163.4 s / 547.1 cases/s）
  = **57,570 / 89,403 = 64.39%**，failed 31,833；
  `close_issue.py` 相对 R17 = **0 转绿 / 0 新失败**，
  `issue_map.py` ORPHANS 0；常规 MoonBit CI `49019911803` success。
  分项 language 30,323/40,984、built-ins 26,405/46,826、
  annexB 625/1,376、harness 217/217，与 R17 逐项一致。
  这是 JIT 默认启用后由全量 CI 真实跑出的结果，零回归。

## 六、遗留风险

1. **native 机器码 JIT 永久不做**，除非用户显式解除「零 FFI + 仅标准库」
   并允许 CI 增加 native job（约 120 行自写 C 做 mmap/mprotect + 跳转，
   等价于引入第三方运行时，当前章程下不合法）。
2. 本期是 T1（bytecode）。T3 按 shape/hidden class 的 per-site inline
   cache 与 `PROTO_EPOCH` 失效协议（lumen `shapes.rs` / `access.rs`）尚未
   落地；T4 热点计数 + 超指令融合 + deopt 到 T1 也未落地。两者都不改
   test262 分母，是后续轮次的明确扩展点。
3. 编译期谓词保守：`SFor` / `SReturn(Some)` / `SBlock` / `SVar` /
   `STry` 等委托 `SLOW_STMT`，循环热路径的收益主要来自 `SWhile` 展开与
   表达式指令化。谓词任何放宽都必须先跑 `triage.py --neg-watch` 并复跑
   12,000 条零回归批。
4. 编译缓存按代际累积、未做 LRU 上限；单批 1,201 个 Script 的规模下
   内存可控，若 CI 出现 `integrity_problems` / OOM，首选把缓存挂到 RT
   上随 Realm 回收，而不是缩小测试集。
5. CI 墙钟 / cases_per_second 受共享 runner 噪声影响（同 SHA 重跑可差
   ±10%），只作性能观测，**不得**写进汇报的 passed/total 槽位，也不得
   冒充通过率提升。
6. open 总数已连续多轮持平 21；JIT 不改变任何 ID 的失败数，按章程
   不因此销账、不标 DONE。下一轮仍按 Step 2 优先级 ③/④ 选债。
