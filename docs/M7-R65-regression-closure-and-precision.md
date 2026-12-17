# R65：42 条 CI 复发收口 + 浮点/增量/字段层精度

前序正式 CI `50046728421`（`b396bad`）：**83.07%（74,269/89,403）**，
38 转绿 / 42 新失败；249/249 批、`integrity: []`、分母 COMPLETE。
`close_issue.py` 对账：I-002 2208 → 2216（12 转绿 / 20 新红），
I-007 4 转绿、I-008 20 转绿 / 8 新红、I-013 14 新红、
I-016 2 转绿；其余 ID `new` 全 0。

## 一、42 条复发的三组根因（21 唯一文件 × default/strict）

1. **Atomics/*/bigint/good-views.js（14 条）与 TypedArray/sort 族（10 条）**：
   R64 让 `ta_elem_at` 对所有视图每次从 Data Block 解码，破坏了整数视图
   以 `elems` 为权威存储、Atomics 与 sort 内部直接写缓存的路径。
   修法：只对 `Float64Array` / `Float32Array` 做实时 Data Block 解码
   （跨视图位级重解释只发生在浮点视图），整数视图保留缓存。
2. **八个 `*/prototype/with/infinity-throws-rangeerror.js`（16 条）**：
   `tm_read_fields` 缓存层把 `Infinity` / `-Infinity` / NaN 原样
   `VNum` 缓存，后续 `d.to_int()` 不再抛 RangeError；且小数未被截断。
   修法：`tm_fields_num` 在 ToNumber 之后做 ToIntegerWithTruncation
   （`floor_d`/`ceil_d`），NaN/±Infinity 直接 RangeError，且不设
   Int32 上界（Duration 十字段可超 2^31）。
3. **ZDT `with/throws-on-temporal-object-with-{calendar,time-zone}.js`（4 条）**：
   RejectObjectWithCalendarOrTimeZone 必须拒绝带 Temporal 内部槽的对象，
   仅查 `calendar`/`timeZone` 属性不足以识别（本引擎暴露
   calendarId/timeZoneId）。修法：`tm_with` 先 `tm_is_temporal_obj`。

## 二、同批落地的精度与契约修正

- `f64_encode_bytes`（`ch25_structured.mbt`）：普通 double 的
  `(x-1)*2^52` 已是精确整数尾数，额外 `+0.5` 在 ULP==1 时把
  4000.0000000000005 推成 4000.000000000001；去掉该舍入。
- `spec_string_to_number`（`spec_ops.mbt`）与 `read_number_raw`
  （`lexer.mbt`）：小数不再逐位 `+d/scale` 多次舍入，改为整数尾数
  一次除以 scale；lexer 仅在拼接尾数超 2^53 时拆分整数/小数部分，
  保持 12.9.3.3 的「一次缩放」MV 语义。
- `tm_check_increment_value`：GetRoundingIncrementOption 先做
  ToIntegerWithTruncation 再范围校验（2.5 → 2 合法）。
- `tm_calendar_ymd`：DifferenceISODateTime 试商回退去掉
  `years > 0` / `months > 0` 守卫，改为越过上界即无条件递减
  （轴契约批 A 的核心一步；`tm_add_ym` 单调故不会死循环）。

## 三、验证口径

- 本地 I-002 定向批 1320/3520 → **1360/3520**；相对正式 CI
  `50046728421` 的定向域内 **40 转绿 / 0 新红**。
- 9,152 条全域对拍：0 真实新增回归、0 绿灯变红、抽样转绿 723/4000；
  `moon test` 2843/2843、三门禁全绿、`moon check` 0 warning。
- 42 条复发定向批验收见 `R65_new42_run.log` / `R65_new42.done`。


## 三之二、命令回来后的最后一起修复：sort 写回同步

42 条复发定向批结果：**36 转绿 / 6 仍红**，6 条全在
`TypedArray/prototype/sort/{comparefn-is-undefined,sorted-values-nan,stability}.js`
（default/strict）。根因：`call_ta_method` 的 sort 分支把 `elems` 缓存
原地交给 `c23_sort` 排序后直接返回，而浮点视图的 `ta_elem_at` 改为
从 Data Block 实时解码，排序后的缓存没写回共享缓冲（reverse 分支
显式 `ta_sync_elem`，sort 漏了）。修法：sort 返回前对每个索引
`ta_sync_elem`（整数视图为等价值写回，无副作用）。

CI `50046728421` 中 TypedArray/sort 族共 30 条失败，补丁收益以
`R65_6_run.log` 与正式 CI 差集为准，不预先承诺。

## 四、如实说明

I-002 未全部修复（定向批仍红 2160）；`nextDown` 依赖的
BigUint64Array 位级写入曾在上一轮留红，本轮由 f64_encode_bytes 与
浮点视图实时解码共同收口，但收益以 42 条定向批与正式 CI 差集为准。
不缩集、不 xfail、不改 harness；无 tzdb 的命名区 DST 与
`getTimeZoneTransition` 仍如实留红。

## 五、下一轮「一起修复」目标族规模（等待期统计）

基于 CI `50046728421` 失败清单：Temporal since/until 422 条、
add/subtract 428 条、roundingincrement 80 条、NumericLiteral MV 类
40 条、DataView setFloat 14 条。本轮落地的 `tm_check_increment_value`
截断、`tm_calendar_ymd` 无条件回退、`f64_encode_bytes` 尾数修正、
lexer/spec_ops 一次缩放，正是这些族的前置层；下一轮按
`R64_axis_contract.md`（批 A/B/C）、`R64_decimal_contract.md`（四批）
与 `R64_round_minimal.md`（B1/B2/B3）串行落地，每批以同一 CI 口径
对账，不把预测当承诺。
