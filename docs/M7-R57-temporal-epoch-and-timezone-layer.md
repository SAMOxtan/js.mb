# R57：I-002 Temporal 整层推进（后台长任务 + 三路并行分析 + 会师后分批一起修复）

基线 CI `49970489831` = 73,319 / 89,403 = 82.01%，I-002（Temporal）3,162 条失败。
本轮按「长命令放后台 → 等待期并行做问题分析 → 命令结束后一起修复」组织，用户点名
「I-002 全部一次性修复完成」。

## 一、时间线与方法

1. **后台长任务**：从 CI 失败清单提取 3,162 条 I-002，按 6 层目录统计规模，生成
   4 份源码语料（Duration / ZonedDateTime / Plain* / Instant+Now，共 1,581 唯一用例）
   与 manifest，再跑 3,850 条定向基线（`Total tests: 3850, passed: 688, failed: 3162`）。
   产物 `/data/workspace/r15_ids/r44/R57_*`。
2. **等待期三路深度研究**（各精读 ≥120 条，产函数级可执行契约）：
   - A Duration 532 条 → `R57_report_A_duration.md`（相对化轴 134 唯一 / 268 条是主战场；
     S1+S2+S3 约 240 行可零回归转绿 110–130）
   - B ZonedDateTime 730 条 → `/data/workspace/dr:r15_ids/r44/R57_report_B_zoned.md`
     （C3 五处 `_ns="0"` 硬写驱动约 424 条；无 tzdb 是合法边界，不得伪造 DST）
   - C Plain*/Instant/Now 1,902 条 → `/data/workspace/dr:r15_ids/r44/R57_report_C_plain.md`
     （三条并存的选项读取路径互相矛盾；`toZonedDateTime` 是恒等投影；Now 丢弃 args）
3. **会师后一起修复**（三批，每批编译 0 warning 后跑定向批验证）：
   - 批 1：ZDT 单一派生出口层 + C3 五处接线 + 三个桩 + offset getter + getTimeZone；
     定向 3,162 条 **144 转绿 / 0 新失败**。
   - 批 2：时区标识符解析层 + Now.* 接 args + `toZonedDateTime(ISO)` 真实化 +
     `roundingIncrement` 单位名整除表 + 无参 round/total 的 TypeError；
     定向批 **+78 转绿 / 0 新失败**。
   - 批 3：`smallestUnit` 覆盖 `fractionalSecondDigits` + `Duration.add/subtract`
     真 AddDuration（分量和、混合符号 RangeError、BalanceTimeDuration 借位）；
     定向批结果见 `R57_i002_run3.log`。

## 二、落地的能力层

### `ch28_temporal_zdt.mbt`（新，单一派生出口）

- `tm_zdt_recompute_epoch_ns`：`_ns = tm_point_ns(ZonedDateTime) = local − fixedOffset(tz)`，
  经 `tm_check_instant_range` 的 Result 通道；`_ns` 语义严格保持 UTC epoch ns 十进制串。
- `tm_zdt_localize`：唯一的「epoch + tz → 民用字段」出口，构造函数内联派生改走此出口。
- `tm_zdt_offset_string` / `tm_zdt_tzid` / `tm_normalize_tzid` / `tm_resolve_zdt_tzid`。
- `tm_parse_time_zone_identifier`：28.x ToTemporalTimeZone / ParseTimeZoneIdentifier。
  UTC 大小写归一、±HH/±HHMM/±HH:MM 规范化、ISO date-time 串的 bracket 注解优先、
  sub-minute 偏移 / bare datetime / year-zero / 不可用命名区一律 RangeError，
  非字符串按 TypeError 或 RangeError 分派。**无 tzdb 时不伪造 DST**。

### 接线与桩

- `ch28_temporal_convert.mbt`：bag（H1/H2）、ISO 串（H3）、add/subtract（H4）四处
  `_ns="0"` / `timeZoneId="UTC"` 硬写全部改走派生出口；H3 用 `tm_scan_iso` 的
  offset 与 bracket 注解恢复真实 epoch 与时区。
- `ch28_temporal_dispatch.mbt`：`startOfDay` 本地日界截零、`withTimeZone` 保 instant
  换 tz、`withPlainTime` 换时间重算 epoch、`getTimeZone` 返回真实 tzid。
- `ch28_temporal_getters.mbt`：`offset` / `offsetNanoseconds` / `hoursInDay` 由 (epoch,tz) 派生。
- `ch28_temporal_generic.mbt`：`toZonedDateTimeISO` 与 `toZonedDateTime` 从恒等投影
  改为真实构造（时区文法校验 + 本地字段组合 + 派生出口）。
- `ch28_temporal_static.mbt`：`tm_now_method` 接 args，ISO 变体校验时区参数并写 tzid。

### 选项与算法层

- `tm_rounding_increment` 改吃单位名，按 28.x「必须整除上一级且严格小于上一级」
  建表（hour 24 / minute·second 60 / 三个亚秒 1000 / 日历单位 1e9）。
- 无参 `round()` / `total()` 由 RangeError 改为 TypeError（给了 options 对象仍 RangeError）。
- `tm_to_string_settings`：`smallestUnit` 覆盖 `fractionalSecondDigits`，非法 smallestUnit
  仍 RangeError（5 个 `smallestunit-fractionalseconddigits.js` 家族）。
- Duration 的 `add/subtract` 不再是 `tm_new_like(did)` 恒等返回：分量和 + 符号一致
  检查 + 时间部分按最大非零时间单位 BalanceTimeDuration（借位跨单位传播）+ 基类品牌。

## 三、口径与禁改点

- `moon fmt` / `moon check` 0 warning、`moon test` 全绿、三门禁全绿；
  每批定向批 0 新失败；全域对拍见 `R57_verify.log`。
- 未改 test262 测试文件、harness、420 s 超时、排除项与分母 89,403。
- 禁改点遵守：`tm_apply_rounding` 九模式表、`tm_dec_*` 十进制原语、
  `tm_dur_keys()` 字段序、`tm_get_value`→`get_prop_accessor` 通道、
  `tm_scan_iso` 已绿拒绝规则、`_ns` 的 UTC epoch 语义。

## 四、如实说明

I-002 本轮**未全部修复**：3,162 条中仅整层契约能安全覆盖的部分转绿。剩余主战场
是 A 契约 S4 相对化轴（`tm_to_relative_temporal_object` + RoundDuration/TotalDuration
的日历分支，约 500–700 行，268 条）、S5 数值域（十字段去 Int32/Double）、
C 契约 S7 差值/加法主算法（约 420 条，与 S4 同源）、以及无 tzdb 的 DST 类用例。
这些不是逐个补丁，而是下一轮的完整能力域；不缩集、不 xfail、不改 harness。

## 七、终局

复核 CI `49986013926` = **73,649 / 89,403 = 82.38%**：相对 R56 终局
**330 转绿 / 0 新失败**，全部归 I-002（3,162 → 2,832），
19 个静态 ID 的 `new` 列全 0。定向批三批累计 236 转绿，
CI 实测 330（多出 94 条为连带收益与收口后的真语义转绿），
方向与归因一致。I-002 未全部修复，剩余 2,832 条的契约已完整
登记，按章程 Step 3 偏离原因见 STATE.md。目标未降低。

## 五、按章程 Step 2 ① 的回归收口

全域对拍 9,152 条发现 **4 条真实新增回归**（绿灯变红 4），按根因收口：
- 3 条 `valid-increments` / `roundingincrement` 族：`roundingIncrement` 新表只认
  单数单位名，把复数 `hours`/`weeks` 落到 1e9 整除校验；且对日历单位
  误加了「必须整除上一级」要求（日历单位无更粗单位，只有 1e9 绝对上限）。
- 1 条 `withPlainTime/incorrectly-spelled-properties-ignored.js`：`withPlainTime`
  误用读取**位置参数**的 `tm_time_fields`，把属性包对象当 hour 做 ToInteger；
  改为按 28.x ToTemporalTime 读六个单数键，错拼 / 复数键自然缺席被忽略。

收口后 8 个 case 定向批 **8/8 全绿**，再跑全域对拍复核。

## 六、CI `49981852098` 的 14 条复发收口（Step 2 ①）

CI 终局 73,527 / 89,403 = 82.24%，相对 R56 **222 转绿 / 14 新失败**。
本地全域对拍（9,152 条抽样）为 0 回归，14 条落在抽样之外；定向批里也
本来是绿，因此按「补齐一层后原本假绿的真语义浮出水面」处理，逐条按
根因收口到 0：

| 根因 | 用例族 | 修法 |
| --- | --- | --- |
| 增量表把「上一级量」当上限，且日历单位误加整除要求 | `out-of-range-nudged-epochns`、`allow-increments-that-divide-evenly-into-solar-days` | 重建 `GetRoundingIncrementOption`：maximum=上一级量、solar=一天内本级量；`d==maximum` 或 `d>=solar` 报错，低于 maximum 时要求整除 maximum，高于时要求整除 solar；日历单位只受 1e9 绝对上限 |
| `withTimeZone("+0000")` 未走标识符归一，被当 IANA 名拒绝 | `equals/argument-object` | 统一走 `tm_parse_time_zone_identifier` |
| 属性包 ZDT 的 `timeZone` 是 ISO 串时未解析 bracket 注解 | `equals/argument-propertybag-timezone-string-multiple-offsets` | bag 路径复用同一解析器 |
| `tm_add_duration` 时间进位丢掉跨日数（原被 `_ns=0` 占位掩盖） | `subtract/casts-argument`、`subtract-duration-object` | `day_carry = floor(sec_total/86400)` 回写 `days` 后再 `tm_civil_from_days` |
| toString 把 epoch 轴当本地轴格式化；`withPlainTime` 只认位置参数 | `withPlainTime/basic` | 新增 `tm_zdt_local_ns`（派生出口的逆），`withPlainTime` 支持 PlainTime 实例/字符串/属性包三形态 |
| `tm_decompose` 迭代越过 smallest_rank 导致 ratio<1 崩；auto largest 细于 smallest | `out-of-range-nudged-epochns` | 循环止于 `smallest_rank`、跳过 ratio<1，auto largest clamp 到 smallest |

收口后 14 个 case 定向批 **14/14 全绿**，无 test262/harness 改动。
