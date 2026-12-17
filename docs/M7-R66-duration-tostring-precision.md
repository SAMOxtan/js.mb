# R66：Duration.toString 精度出口 + 等待期契约修正

## 一、正式 CI 收账

`50065551628`（`bdd053e`）：**83.14%（74,329/89,403）**，249/249 批、
`integrity: []`、分母 COMPLETE；相对 `50046728421` **88 转绿 / 28 新红**，
净 +60 通过。I-002 **56 转绿 / 0 新红**（2216 → 2160）；
42 条 R65 复发全部清零。

28 条新红（14 唯一文件 × default/strict）全部落在
TypedArray / DataView / Array.sort，且正是 R64 的 38 条转绿中的那部分：
`reverse/reverts.js`、`copyWithin/byteoffset.js`、`subarray/*shared-buffer`、
`set/typedarray-arg-set-values-same-buffer-other-type`、
`DataView/setUint8/*`、`Object/definePropert*` 等。
根因是 R65 为收口 42 条复发，把 `ta_elem_at` 的「每次从 Data Block 解码」
**限定为浮点视图**，整数视图退回 `elems` 缓存；跨视图一致性收益随之消失。
这是复发收口的显式代价，不是新 bug，仍如实计为 CI 红。

## 二、等待期问题分析：三处契约修正

`r44/R66_batch_contract.md` 给出 P1/P2/P3 三点与 346 条预测；
完整 harness 调试（`r44/r66_dbg.py` + `r60_dbg/js.mb`）与源码精读后
发现骨架不能直接照抄，详见 `docs/M7-R66-contract-corrections.md`：

- **P2 方向错误**：`tm_unit_rank` 是 0=year（最粗）→ 9=nanosecond（最细），
  largest 必须不比 smallest 更细。当前 `if auto_lr > r { r }` 是正确的
  上界 clamp；契约给的替换恰好取反。`total/precision-*-1/-2` 已由 R65
  的 ULP 修复转绿，`-5/-6/-7` 仍红于相对轴/范围层，非 auto largest。
- **P1 会破坏合法用例**：`roundingincrement-days-large.js`（inc 1e7、
  1e8-1 合法）、`balances-up-to-weeks.js`（有 largestUnit 时 99 合法）、
  `round-and-balance-calendar-units-with-increment-disallowed.js`
  共同说明正确条件是「smallest 为日历单位且 inc != 1 时，
  解析后的 largest 不得比 smallest 更粗」，必须带 largest 上下文，
  而 `tm_check_increment_value` 只有两参数、三处调用点。
- **P3 成立且路径收窄**：`tm_to_string_settings`（:954）与
  `tm_to_string_order`（:924）已完整实现
  ToTemporalDurationToStringPrecision，缺口只在出口——
  `tm_dispatch` 的 toString 分支对所有 cname 走 `tm_to_string_with_options`
  的 `tm_point_ns` 点轴，Duration 从不进入 `tm_duration_string`。
  完整 harness 定位 `toString/smallestunit-valid-units.js`
  → `Expected SameValue(«"P1Y2M3W4DT5H6M7.987654321S"»,
  «"P1Y2M3W4DT5H6M7S"»)`。

## 三、命令回来后一起落地的修复

`r44/r66_patch_duration_tostring.py`：
1. `tm_duration_string` → `tm_duration_string_ex(rt, id, digits)`：
   支持固定小数位（digits 0..9 保留尾零）、minute（-1）、auto（-2 去尾零），
   并把 `ams*1000000 + aus*1000 + ans` 的 Int32 溢出判断改为
   `ams != 0 || aus != 0 || ans != 0`。`toJSON` 仍走 auto。
2. `tm_to_string_with_options` 开头对 `cname == "Duration"` 分流：
   复用 `tm_to_string_settings` 单次 Get 顺序 → 只对时间部分
   （hours..nanoseconds）构造精确十进制 ns → `tm_round_ns_for_string`
   九模式舍入 → `tm_decompose` 平衡回时间字段 → 日历字段原样 → 格式化。
   不重排任何 Get、不依赖隐藏槽、不依赖 tzdb。

## 四、验证

- 演练副本预验证（`R66_tostring_dry.log`）与主仓库定向批
  （`R66_tostring_run.log`）一致：776 总测试、746 通过；
  toString 族 88 个 id 中 **24 转绿 / 0 绿灯变红 / 0 域外红**
  （基线红 54、基线绿 34）。
- `moon check` 0 error / 0 warning；全域对拍见 `R66_verify_main.log`。
- 下轮验收仍按 `emit_ids → fmt → check → moon test(2843) → 定向批 →
  全域 89403 对拍 → close_issue 差集`，净转绿口径
  `baseline_fail ∩ current_pass ∩ target_prefixes`，regress 必须为 0。

## 五、下轮「一起修复」登记

要拿回 28 条新红，需恢复整数视图的 Data Block 读取，但必须先统一
Atomics 的读取通道：`atomics_write_elem`（:1731）已写缓存并
`ta_sync_elem`，而 `atomics_big_op`（:1760）与 Number 通道的
`cur = match elems[idx]` 仍读缓存。假设是 BigInt 文本规范化
（`dv_u64_text` vs `to_string`）在 buffer 解码与缓存之间不一致，
导致 `Atomics/*/bigint/good-views.js` 的 `cur` 与 `control[0]` 失配。
验证顺序：先让 Atomics 读走 `ta_elem_at`，再放开 `ta_elem_at` 的
`live_float` 限定，跑 42 条复发批 + 28 条新红批 + 全域对拍，
三者同时满足才提交。

P1/P2 的修正版排在 Atomics 之后；8 条 NEEDS_TZDB /
`getTimeZoneTransition` 与命名区 DST 仍如实留红。

## 六、如实说明

I-002 未全部修复（CI 残余 2160 条）；本轮 24 条是定向批口径，
正式复核尚未跑完。目标未降低，不缩集、不 xfail、不改 harness。
