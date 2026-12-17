# R63：propertyBagObserver 横切缺口与单次可读顺序

## 一、等待期深度分析：不是 Temporal 语义，是通用能力缺口

正式 CI 复核期间对 `harness/temporalHelpers.js` 的
`propertyBagObserver` / `toPrimitiveObserver` 做穿透分析：
它用 `new Proxy` 把每个原始字段包装成带 `valueOf`/`toString`
getter 的对象，并断言 `Get → ToPrimitive` 的**精确可观察序列**。
CI 失败清单中直接依赖该 helper 或 `new Proxy` 的用例
**923 条**，横跨 Temporal 九个类型、Function/toString、
ShadowRealm、Object/toString、class elements 等多个 ID 域。

用完整 harness 拼接调试（`r62_ooo_src.js`）逐层定位
`PlainDateTime/prototype/since/order-of-operations.js`：
1. `TypeError: monthCode must be a string`
2. `RangeError: invalid largestUnit option`
3. `assert.compareArray` 差异：Actual 是「11 次 Get 连排 →
   按消费顺序转换」，Expected 是「按字母序逐字段
   Get + valueOf/toString 三连交错」。

三处根因全部是**规范抽象操作层的单点缺口**，不是逐用例补丁。

## 二、三处一起修复

1. **`tm_plain_from_bag` 的 monthCode**（`ch28_temporal_convert.mbt`）：
   规范 CalendarResolveFields 的 monthCode 经
   ToPrimitive(string)，结果必须是 String。旧代码直接要求缓存值是
   `VStr`，把 toPrimitiveObserver 包装对象一律拒掉。改为
   `to_primitive_input(rt, f.monthCode, "string")` 后再判 `VStr`；
   `5 / 5n / false / Symbol() / null / {toString: () => 5}`
   仍全部 TypeError（`from/month-code-wrong-type.js`）。
2. **`tm_opt_read` 的字符串通道**（`ch28_temporal_options.mbt`）：
   非 `VStr` 值改用 `to_string_checked`（Result 通道，走
   ToPrimitive(string)），不再用无副作用的 `to_string` 描述串。
   影响 largestUnit / smallestUnit / roundingMode / overflow /
   disambiguation / offset / calendarName / timeZoneName / unit
   全部字符串选项键。
3. **`tm_read_fields` 的交错转换**（`ch28_temporal_convert.mbt`）：
   新增 `tm_fields_num` / `tm_fields_str`，在**每个字段 Get 后立即**
   做 ToNumber / ToString，缓存转换后的 `VNum` / `VStr`。下游
   `tm_field_int` 与 `to_primitive_input` 对它们是无 observable 的
   恒等操作，单次读取纪律不变；字母序读取顺序与
   PrepareTemporalFields 的期望序列精确一致。

## 三、验证

- `order-of-operations.js` 定向批从 688/690 推进到 **690/690 全绿**；
  完整 harness 调试的实际日志与 expected 逐项一致。
- `moon fmt --check` / `moon check` 0 warning；干净串行门禁
  `moon test` 2843/2843、三门禁全绿（此前一次 `test=2` /
  990 失败是两个后台验证脚本并发改写生成文件造成的假象，
  已用 `R62_clean_gate.log` 复核排除）。
- 923 条 Proxy 依赖族的全量定向批在编译/运行阶段长时间占用 CPU
  （5 分钟后终止，未产出结果），改以「260 条 Temporal 子集 +
  9,152 条全域对拍」双口径验收：子集从 688/948 推进到 **734/948**
  （**46 转绿 / 0 新红**），全域对拍结果见 `R63_verify.log` /
  `allfails54.txt`。不以卡住的单批冒充收益或回归证据。
- 提交 `341aa1f`，正式 CI `50040067901` 复核中。

## 四、口径与禁改点

分母 89,403、排除项、420 s 超时、test262 文件与 harness 均未改。
改动仅 `src/core/*.mbt` 与 `docs/*.md`。无 tzdb 的命名区 DST
与 `getTimeZoneTransition` 仍如实留红。

## 五、如实说明

I-002 未全部修复；本轮也不是「几千条一轮」，而是找准了
一处横切抽象操作缺口（923 条直接相关）。目标未降低，
不缩集、不 xfail、不改 harness。
