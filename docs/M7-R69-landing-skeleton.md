# R69：等待期落地骨架 + 命令回来后一起修复

## 一、等待期问题分析

正式 CI `50075562652` 在跑期间完成：
- 只读深度研究 `R69_landing_skeleton.md`（附 sort 族状态表、
  P1 真值表）：精读 sort/toSorted 全族 48 个用例与 Temporal rounding
  函数，给出两条主线的最小骨架。
- **comparefn-shrink 根因**：不是排序值算错，而是排序对象选错。
  当前把视图的 `elems` 镜像数组交给 `c23_sort`，比较器里
  `rab.resize()` 触发 `ta_resync_view` 截断该数组，排序域被污染；
  排完又按入口长度全量写回。完整 harness 探针显示 fixedLength 段
  数据保持 `[10,9]` 正确，失败在 lengthTracking 段：`newData=[0,0]`。
  规范 SortIndexedProperties 在**比较器调用前一次性收集 items**，
  因此最小修复是「入口快照排序 + 提交前 OOB 检查」，不改 c23_sort
  签名、不影响 Array.prototype.sort。
- **P1 修正版**：真值表由四例共同确定——`roundingincrement-days-large`
  （days+1e7/1e8-1 合法）、`balances-up-to-weeks`（weeks+99 无 largest
  RangeError、显式 largestUnit:'weeks' 合法）、
  `round-and-balance-calendar-units-with-increment-disallowed`
  （months+8 显式 years RangeError、auto 合法、inc=1 合法）、
  `roundingincrement-non-integer`（2.5→2、1e9+0.5→1e9 合法）。
  判定落在**解析后的 lr/sr/inc**：`sr∈[0,3] && inc≠1 && lr<sr`
  → RangeError；三处调用点无需新增 observable Get。
- 研究发现一处契约分歧：since/until 与 Duration.round 共用读取函数，
  不能把判定放进 `tm_check_increment_value`（会误拒合法用例），
  只能放在 `tm_duration_round_total` 的 lr/sr 解析之后。

## 二、演练副本分层验证

`r60_dry/js.mb` 先应用 OOB 检查 + P1 判定，164 条验收集
（`R69_verify_ids.json` = 42 复发 + 28 新红 + 72 P1 定向 + 26 sort 族）：
42 复发全绿、28 新红 26 转绿、P1 定向 2 转绿、0 绿灯变红、0 域外红；
comparefn-shrink 2 条仍红。据此补上「入口快照排序」增强补丁
（`r69_patch_sort_snap.py`），二次演练见 `R69_verify_dry2.log`。

## 三、命令回来后一起落地的修复

正式 CI `50075562652`（R67 提交 `0203042`）：**83.20%（74,379/89,403）**，
相对 `50069348107` **26 转绿 / 0 新红**，与 R67 定向批 26 转绿完全一致；
I-007 4 转绿、I-008 20 转绿、I-016 2 转绿，19 个静态 ID 的 `new` 列全 0。

二次演练 `R69_verify_dry2.log`：164 条验收集 **94 转绿 / 0 绿灯变红 /
0 域外红**——42 复发全绿、28 新红全绿（含 comparefn-shrink 2 条）、
P1 定向 2 转绿。主仓库一起应用三处修复：
1. `%TypedArray%.prototype.sort` 入口一次性收集 items 快照（对齐
   SortIndexedProperties），排序私有副本，提交前 `ta_view_oob` 检查，
   提交经 `elems` + `ta_sync_elem` 写回；
2. `tm_duration_round_total` 在 lr/sr 解析后加纯判定
   `sr∈[0,3] && inc≠1 && lr<sr → RangeError`（用已读值，0 新增 Get）；
3. 保留 R67 的共享缓冲读门不动。

验收：主仓库 164 条复核 42 复发 / 28 新红全绿；全域 89403 对拍、
`moon test` 2843/2843、三门禁、0 warning 见 `R69_verify_main.log`
与 `R62_final.done`。下轮契约 `docs/M7-R70-target-contract.md`：
最大同根因族为轴内 Nudge/Difference 舍入 432 条，保守纯函数工作集
298 条（预测 280–310 转绿，非承诺），执行序 PlainDate → Plain 时间
类型 → UTC/固定偏移 ZDT。

## 四、如实说明

I-002 未全部修复；收益以定向批与下一次正式 CI 差集为准。
不缩集、不 xfail、不改 harness、分母 89403 不变。
