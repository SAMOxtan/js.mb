# 架构借鉴：lumen → js.mb（零依赖 MoonBit 版）

参考 `github.com/lucid-softworks/lumen`（std-only Rust、三层执行、
test262 全绿）。本文件只记录**可迁移的思路**与**本轮已落地的改动**，
不逐行翻译、不引入其 MIT 代码、不引入任何第三方运行时依赖或 FFI。

## lumen 的三层与关键优化

| lumen 机制 | 作用 | js.mb 现状 / 迁移判定 |
| --- | --- | --- |
| stack VM + slot-homed locals | 局部变量按槽位寻址，不做名字查表 | **R18 已落地 tier-1 形态**：`tier1_compile.mbt` / `tier1_vm.mbt` 运行时把 FunctionBody 编译成 `T1Op` 指令流 + 池，直接线程化派发；变量仍走 `resolve_binding`（未做定槽），语义等价由慢路径委托与差分单测保证 |
| **object shapes (hidden classes)** | 结构相同的对象共享 shape id，属性名→slot | js.mb 用 `Map[String,Value]` 作为「形状表」；**已落地**：`get_prop` 从 `contains + []` 双哈希改为单次 `get`（`src/core/value.mbt`），对应 lumen `props/access.rs::get` 的单次探测 |
| **per-site inline cache** | 命中 (shape, slot) 跳过查找 | 未落地：需要在 RT 上维护 `(obj,key)→owner` 缓存与失效协议；lumen 用全局 `PROTO_EPOCH` 计数在原型/属性变更时整体失效，迁移需先给 `Obj` 加缓存字段并覆盖所有 `set_prop`/`define`/`delete` 失效点，风险高于收益（Map 已是 O(1)） |
| **dense-array packed elements + `has_far`** | 规范数组索引走密集槽，稀疏插入后降级 | **已具备**：`Obj.elems` 密集数组 + `is_index_key` canonical index 快路径；R2 补了逻辑 `length` 与稀疏属性槽（`hidden_len_key` / `max_dense_elems`），与 lumen `canonical_index` + `has_far` 同构 |
| native template JIT (ARM64/x64) | 字节码下沉到机器码 | **不可迁移（规范级）**：wasm-gc 控制流结构化、线性内存不可执行、`funcref` 不能由 Int 构造、模块实例化属 embedder；native 路径需 `extern "c"` mmap/mprotect，违反零 FFI。约束内落地的是 bytecode JIT，见 `docs/M7-R18-tier1-bytecode-jit.md` |
| `fasthash` / `fastalloc` | 自定义哈希与分配器 | 不可迁移（标准库之外） |
| coroutine / worker 线程池 | async、Atomics agent | 未迁移；`$262.agent`、Atomics、SharedArrayBuffer 仍是账本 I-013 |

## 本轮落地

- `src/core/value.mbt::get_prop`：属性读从两次 Map 探测降为一次；
  密集数组索引分支同样合并，miss 直接返回 `VUndefined`（等效 lumen
  「dense miss 证明不存在」的 `has_far=false` 快路径）。
- 语义不变：`Map.get` 返回 `Value?`，`Some(v)` 直接返回、`None` 继续
  原型链；`moon check` 与 2024 条单测零回归是验收条件。
- 未引入新模块边界，未改公共类型，符合「高内聚低耦合」。

## 为什么只做到 bytecode JIT（R18 分层结论）

1. **约束冲突**：native 机器码 JIT 与 FFI 被硬性约束排除（见上表与
   `docs/M7-R18-tier1-bytecode-jit.md` 第二章的规范级论证）；bytecode
   JIT 不需要任何可执行内存，已在 R18 落地。shape/IC 需要额外全局状态
   与失效协议，Map 已是摊销 O(1)，留作 T3 扩展。
2. **当前瓶颈不是 CPU**：55,493 条失败里 20,764 是 `Test262Error`、
   14,491 是 parse 期 SyntaxError、8,724 是 `ReferenceError`（Temporal /
   Proxy / $262 等全局未实现）。这些是**能力缺失**，加缓存不会让它们转绿。
3. **顺序**：先把语法家族与内建子系统补齐（见 `docs/ROADMAP-to-95.md`），
   等 CI 通过率收敛后再引入 bytecode + IC，避免给一个语义不完整的
   求值器加缓存失效复杂度。

## 参考

- lumen `crates/lumen/src/value/props/shapes.rs`：`SHAPE_EMPTY`、
  `ShapeTable::transitions`、`PROTO_EPOCH` 失效协议。
- lumen `crates/lumen/src/value/props/access.rs`：`get` / `slot_of` /
  `entry_at`，密集索引 miss 快速返回。
- lumen `README.md` 第 18–26 行：三层 tier 与 IC 描述。

## R18 增补

- 已落地：`src/core/tier1_compile.mbt`（AST→`T1Op` 指令流，编译期守卫）、
  `src/core/tier1_vm.mbt`（直接线程化派发）、`call_value` 接入、
  `RT.t1_gen` Realm 代际缓存键、`src/core/tier1_wbtest.mbt` 八字段差分测试
  与 `t1_units`/`t1_ops`/`t1_slow` 确定性计数器。
- 与 lumen 机器码层的算法对齐点：**每条指令先守卫，失败跳回慢路径**。
  本仓的 `SLOW` / `SLOW_STMT` 直接委托 `eval_expr` / `eval_stmt_comp`，
  等价于 lumen JIT 的 guard-failure-to-Rust-slow-path，只是慢路径产物
  不是机器码而是同一个 AST 求值器。
- 未迁移/未落地：mmap、裸指针、ARM64 模板、shape→slot 的 per-site IC
  与 `PROTO_EPOCH` 失效协议、热点计数 tier-up（T4）。这些都需要额外
  失效点覆盖，且必须在 12,000 条零回归门禁下逐轮验证。
