# R64：with 字段通道收口 + 精确纳秒累加 + 等待期契约登记

前序正式 CI `50040067901`（`341aa1f`）：**83.08%（74,273/89,403）**，
132 转绿 / 8 新失败，249/249 批、`integrity: []`、分母 COMPLETE。
8 条复发全部是 `*/from/month-code-wrong-type.js`
（PlainDate/PlainDateTime/PlainYearMonth/ZonedDateTime × default/strict）。

## 一、一起应用的两处修复

1. **`tm_fields_str` 保留 ToPrimitive 结果类型**（`ch28_temporal_convert.mbt`）：
   R63 把 monthCode 做了 `to_string_checked`，使 `5 / 5n / false /
   null / {toString:()=>5}` 变成 "5"/"false"/"null"，下游误抛
   `RangeError: invalid monthCode`；规范要求 `TypeError`。
   改为 `to_primitive_input(rt, v, "string")` 后原样缓存，
   由下游统一判 `VStr`，既修掉 8 条复发，又保持
   `toPrimitiveObserver("M06")` 的可观察序列。
2. **`tm_with` 复用 `tm_read_fields` 缓存层**（`ch28_temporal_dispatch.mbt`）：
   旧实现按 `year,month,day,...` 非字母序逐键 `get_value_prop` +
   `tm_to_int`，且 ZDT 分支对 `month`/`monthCode` 二次 Get。
   改为字母序单次 Get + 交错转换（R63 已落地的缓存层），
   monthCode/calendar/timeZone 全部从缓存取；Duration.with
   的十字段单独走 `tm_dur_keys()` 的同样纪律。

## 二、精度层与 Data Block 读取

- `tm_duration_ns` 改为十进制字符串域累加（`tm_dec_mul_small`），
  不再用 `tm_int_dec(v * factor)` 的 Double 乘积（4000 小时 =
  1.44e16 ns 已超 2^53 精确整数域）。`total({unit:'hours'})`
  现在正确返回 `4000.0000000000005`。
- TypedArray 整数索引 [[Get]] 改为每次从 Data Block 解码
  （`ta_elem_at`），落实「Data Block 是唯一真相源」。
  `total/precision-exact-mathematical-values-*` 仍红，
  完整 harness 调试定位到 `nextDown(expected)` 的
  `BigUint64Array` 位级操作：写入后 `Float64Array` 与 `DataView`
  读到的字节仍不一致，**该根因未修好**，不得计入本轮收益。

## 三、验证

- I-002 全量定向批：1188/3520 → **1320/3520**（+132 转绿 / 0 新红）。
- 全域对拍：0 真实新增回归 / 0 绿灯变红、抽样转绿 713/4000；
  `moon test` 2843/2843、三门禁全绿、`moon check` 0 warning。
- 第二轮改动（十进制累加 + ta_elem_at）的全量对拍见
  `R64_verify2_main.log` / `R62_final.done`。

## 四、等待期深度分析（下轮契约）

四路只读研究各精读 ≥100 条，报告落盘 `r44/R64_*.md`：
- `R64_axis_contract.md`：三轴主算法 478 条直接覆盖，
  批 A 相对历法轴 166 / 批 B ZDT 本地日轴 120 / 批 C 加法分解 192。
- `R64_decimal_contract.md`：Duration 436 条、218 唯一文件，
  建议「公开十字段仍为 Number + 隐藏 `_durdec` 精确槽」四批路线。
- `R64_options_contract.md`：options/注解/offset/ZDT-with 共 676 条，
  最高价值单点是 with 共享出口状态机（约 300 条）。
- `R64_round_minimal.md`：round/total 180 条 = 90 唯一文件，
  B1 total 出口 10 / B2 单位-增量-auto 24 / B3 relativeTo 与 Nudge 112。
- `R64_i019_levers.md`：I-019 3754 条，async generator/yield* 850、
  class/eval 源码环境 786、import-defer 222、私有名环境 121，
  余 1271 为异质运行时失败。

## 五、如实说明

I-002 未全部修复（CI 残余 2208 条）；本轮 +132 是 CI 前本地定向
口径，正式复核尚未跑完。目标未降低，不缩集、不 xfail、不改 harness；
无 tzdb 的命名区 DST 与 `getTimeZoneTransition` 仍如实留红。
