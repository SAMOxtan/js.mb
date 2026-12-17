# R59：薄层与功能接口缺失继续收口（I-002 相对轴 + 转换接口）

延续 R58 的口径：基线 CI `49986013926` = 73,649 / 89,403 = 82.38%，
I-002 剩余 2,832 条。用户追问「薄层和功能接口缺失都修了吗，继续」，
本轮按「长命令放后台 → 等待期做问题分析 → 命令结束后一起修复」组织，
目标是把 R54《薄层、标准接口与语法/功能不完整面盘点》里登记的待办面
在 I-002 内部的可修部分继续落地。

## 一、等待期的盘点结论

R54 登记的「仍不完整、明确登记待办的面」8 项，本轮开始前状态：

| 面 | 状态 |
| --- | --- |
| v 模式 ClassSetExpression | R56 已整层落地 |
| class/elements 异步生成器私有方法 `yield*` 委派 | 仍在 I-019（3,754） |
| I-002 Temporal 偏移语义 | R57 后剩 2,832，本轮继续 |
| Proxy trap 的 abrupt 通道 | 仍待 |
| `array_like_clamped_len` 语义长度 Double 域 | 仍待 |
| `Function.prototype.toString` 源码区间 | 仍待 |
| Atomics 多 agent 协作夹具 | 需宿主 `$262.agent` 能力 |
| Iterator windows/chunks、ShadowRealm | 仍待 |

即**「薄层和功能接口缺失」没有都修**。本轮聚焦 I-002 内部的两类：
算法近似（相对轴）与转换接口（toPlainDateTime / toZonedDateTime 的
plainTime 参数），以及 Get 定序薄层。

## 二、后台长任务与问题分析

- 后台长任务：9,152 条全域对拍 + `moon fmt --check` / `moon check` /
  `moon test` 2843/2843 + 三门禁，结果全绿；对拍显示 R58 改动遗留
  1 条真实新增回归（绿灯变红 1）：`PlainTime/prototype/subtract/options-ignored.js [strict]`
  —— overflow 贯通误把 PlainTime.add/subtract 的第二个参数也读了一遍。
- 等待期分析：R58 第四批剩余 1,315 唯一 / 2,630 CI 条，按根因粗分
  差值/加法 481 唯一、选项/读取定序 108、相对化轴 106、接口参数转换 93；
  另有 `propertyBagObserver` 相关定序用例 201 唯一。逐条核对
  `order-of-operations.js` 的期望 Get 序列，定位到三条结构性缺口：
  相对轴 gate 把「largest 日历 + smallest 时间」错踢回 epoch 轴、
  `toPlainDateTime` 完全忽略参数、`toZonedDateTime(item)` 忽略 `plainTime`。

## 三、一起落地的修复（5 批）

1. **相对日期轴混合算法**（`ch28_temporal_relative.mbt`）：
   `tm_rel_add_units` / `tm_rel_total_units` 新增，重写
   `tm_rel_round_or_total` 为三类出口——日历 smallestUnit 走
   NudgeToCalendarUnit、日历 largestUnit + 时间 smallestUnit 走
   「civil 轴分解日历字段 + 固定率轴分解日内余量」的混合路径、
   纯时间单位交回 epoch 轴；TotalDuration 的日历单位改为
   「整单位数 + 余量/下一单位精确本地长度」的有理数
   （`twoYears.total({unit:"years",relativeTo:2017-01-01}) = 2`）。
2. **`toPlainDateTime` 参数接口**（`ch28_temporal_generic.mbt`）：
   ToTemporalTime 的四种形态（undefined / PlainTime 实例 /
   ISO 时间串 / 属性包），ISO 注解文法复用 `tm_parse_iso_parts`。
3. **`toZonedDateTime(item)` 的 `plainTime` 接口**：抽
   `tm_temporal_time_fields` 共享出口，对象 item 在 `timeZone` 之后读
   `plainTime`（定序符合 order-of-operations.js）。
4. **Get 定序薄层**：`Duration.compare` 改为先 ToTemporalX 两参数再读
   options；`tm_duration_from_bag` 由「probe + conversion 双读」改为
   `tm_bag_value` 单次读取并缓存（十字段按字母序各一次 Get/valueOf/call）。
5. **回归收口**：`opt_methods` 与 `has_ov` 排除 PlainTime.add/subtract，
   第二个参数重新被忽略。

`moon fmt --check` / `moon check`（0 warning）通过；3,520 条 I-002 定向批
**990 passed / 2530 failed**：相对 R58 第四批 **+100 转绿 / 0 新失败**，
相对 R58 基线累计 **302 转绿 / 0 新红**。转绿来源以
`PlainDate/prototype/toPlainDateTime`（34）、
`PlainDate/prototype/toZonedDateTime`（32）、
`Duration/prototype/round`（12）、`Duration/prototype/total`（6）为主。

## 四、口径与禁改点

分母 89,403、排除项、420 s 超时、test262 文件与 harness 均未改；
不改测试、不 skip/xfail/缩集、不降低 100% 目标；无 tzdb 的命名区 DST
类用例如实留红，不以「命名区当 UTC」伪造绿。

## 五、如实说明

I-002 仍未全部修复，剩余约 2,530 条集中在差值/加法主算法
（DifferenceISODateTime 的试商回退与跨日进位、CalendarDateAdd）、
ZDT 本地日与日历相对差值、toString 注解与 offset 对账、数值域十进制化，
以及 NEEDS_TZDB 的命名区 DST 用例。R54 盘点的其他待办面（I-019
异步生成器、Proxy trap、源码 span、Double 域长度、Atomics 多 agent、
Iterator helpers / ShadowRealm）**仍未修**，契约在 STATE.md 下轮计划中登记。
