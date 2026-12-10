# 架构借鉴：lumen → js.mb（零依赖 MoonBit 版）

参考 `github.com/lucid-softworks/lumen`（std-only Rust、三层执行、
test262 全绿）。本文件只记录**可迁移的思路**与**本轮已落地的改动**，
不逐行翻译、不引入其 MIT 代码、不引入任何第三方运行时依赖或 FFI。

## lumen 的三层与关键优化

| lumen 机制 | 作用 | js.mb 现状 / 迁移判定 |
| --- | --- | --- |
| stack VM + slot-homed locals | 局部变量按槽位寻址，不做名字查表 | 当前是 AST 解释器 + 环境记录链；迁移需要 bytecode 层，属独立大工程，暂不做（性能不是当前瓶颈：CI 89,403 条 158 s） |
| **object shapes (hidden classes)** | 结构相同的对象共享 shape id，属性名→slot | js.mb 用 `Map[String,Value]` 作为「形状表」；**已落地**：`get_prop` 从 `contains + []` 双哈希改为单次 `get`（`src/core/value.mbt`），对应 lumen `props/access.rs::get` 的单次探测 |
| **per-site inline cache** | 命中 (shape, slot) 跳过查找 | 未落地：需要在 RT 上维护 `(obj,key)→owner` 缓存与失效协议；lumen 用全局 `PROTO_EPOCH` 计数在原型/属性变更时整体失效，迁移需先给 `Obj` 加缓存字段并覆盖所有 `set_prop`/`define`/`delete` 失效点，风险高于收益（Map 已是 O(1)） |
| **dense-array packed elements + `has_far`** | 规范数组索引走密集槽，稀疏插入后降级 | **已具备**：`Obj.elems` 密集数组 + `is_index_key` canonical index 快路径；R2 补了逻辑 `length` 与稀疏属性槽（`hidden_len_key` / `max_dense_elems`），与 lumen `canonical_index` + `has_far` 同构 |
| native template JIT (ARM64/x64) | 字节码下沉到机器码 | **不可迁移**：硬性约束零 FFI、仅 MoonBit 标准库、wasm-gc 目标；JIT 需要可执行内存映射 |
| `fasthash` / `fastalloc` | 自定义哈希与分配器 | 不可迁移（标准库之外） |
| coroutine / worker 线程池 | async、Atomics agent | 未迁移；`$262.agent`、Atomics、SharedArrayBuffer 仍是账本 I-013 |

## 本轮落地

- `src/core/value.mbt::get_prop`：属性读从两次 Map 探测降为一次；
  密集数组索引分支同样合并，miss 直接返回 `VUndefined`（等效 lumen
  「dense miss 证明不存在」的 `has_far=false` 快路径）。
- 语义不变：`Map.get` 返回 `Value?`，`Some(v)` 直接返回、`None` 继续
  原型链；`moon check` 与 2024 条单测零回归是验收条件。
- 未引入新模块边界，未改公共类型，符合「高内聚低耦合」。

## 为什么暂不做完整 shape/IC/JIT

1. **约束冲突**：JIT 与 FFI 被硬性约束排除；shape 表需要额外全局状态与
   失效协议，Map 已是摊销 O(1)，当前 CI 吞吐 565 cases/s。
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
