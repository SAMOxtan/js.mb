# R67：共享缓冲读取通道恢复（等待期分析 + 命令回来后一起修复）

## 一、长命令期间的问题分析

CI `50069348107` 与后台全域验证在跑期间完成：
- 委托只读研究 `r44/R67_shared_buffer_contract.md`：推翻「Atomics 读缓存
  失配是 28 条新红根因」的上一轮假设；真实根因是**整数视图退回
  `elems` 缓存**后，reverse/copyWithin/sort 使用入口快照、越界同步静默
  失败、DataView/同缓冲别名写不失效缓存。
- 但确认 BigUint64 存在**真实失配**：`ta_read_elem` 对 BigUint64 用
  `ch21_int64_to_radix(iv,10)`（负位型解码成 "-5"），而
  `atomics_big_text`/`dv_u64_text` 用无符号规范文本
  "18446744073709551615"。恢复 live read 前必须修该出口，否则
  `Atomics/*/bigint/good-views.js` 会复发。
- 精读 28 条新红代表源码：`reverse/reverts.js`（同缓冲两视图互相可见）、
  `copyWithin/byteoffset.js`（byteOffset 与底层 buffer 同步）、
  `set/typedarray-arg-set-values-same-buffer-other-type.js`、
  `out-of-bounds-get-and-set.js`（resize 后 OOB）、
  `DataView/setUint8/set-values-return-undefined.js`（DataView 写→TA 读）。
  全部是「通过另一个视图写、当前视图应读到新值」，恢复全视图
  Data Block 实时解码即可覆盖。

## 二、命令回来后的正式账

CI `50069348107`（`e4f8530`）：**83.17%（74,353/89,403）**，
249/249 批、`integrity: []`、分母 COMPLETE；相对 `50065551628`
**24 转绿 / 0 新红**，与 R66 toString 定向批预测完全一致，
I-002 2160 → 2136。P3 修复正式收口。

## 三、一起落地的三处修复（`r44/r67_patch_shared.py`）

A. `ta_read_elem`（`ch23_indexed.mbt:532`）：BigUint64 分支改走
   `dv_u64_text(iv)`，与 ContentType 无符号出口一致。
B. `ta_elem_at`（:928）：删去 R65 的 `live_float` 限定，任何带真实
   `_buf` 的视图都在 [[Get]] 时从 Data Block 解码，并把解码值刷新回
   `elems` 镜像——缓存只做镜像，不再当权威。
C. `atomics_big_op`（`ch25_structured.mbt:1761`）与 Number RMW 通道
   （:1892）的 `cur` 改走 `ta_elem_at`，写仍走
   `atomics_write_elem`（已 `ta_sync_elem`）；`atomics_big_text` 保留为
   位型→文本的单一出口。

未采纳契约中的 epoch/version 重构：读时解码已保证唯一真相源，
epoch 只是缓存加速，属于性能优化而非正确性前提，留待后续。

## 四、验证口径（三个集合，充要条件）

- 42 条复发批 `R65_new42_ids.json` 必须保持全绿；
- 28 条新红批 `R66_new28_ids.json` 必须全绿；
- 合并 70 条定向批 `R67_70_dry.log` / 主仓库复核；
- 全域 89403 对拍：0 真实新增回归、0 绿灯变红；
- `moon test` 2843/2843、三门禁全绿、`moon check` 0 warning。

## 五、如实说明

I-002 未全部修复（CI 残余 2136）。本轮 Fix 的收益以定向批与
下一次正式 CI 差集为准，不预先承诺 28 条全部转绿。
真多线程调度、完整 SharedArrayBuffer 内存模型、无 tzdb 的命名区 DST
与 `getTimeZoneTransition` 仍如实留红。
