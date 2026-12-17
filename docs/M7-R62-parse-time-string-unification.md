# R62：ParseTemporalTimeString 单一出口 + CI 复发收口

前序正式 CI `50031384103`（`f5711ca`）：**82.81%（74,039/89,403）**，
134 转绿 / 8 新失败，249/249 批、`integrity: []`、分母 COMPLETE。
`close_issue.py` 对账：I-002 2568 → 2442，其余 18 个 ID `new` 全 0。

## 一、8 条 CI 复发的根因收口（Step 2 ①）

8 条全在 `withPlainTime/{argument-string-minus-sign,year-zero}.js`
（PlainDateTime / ZonedDateTime × default/strict）。R60 的
withPlainTime 共享出口调用 `tm_temporal_time_fields`，但该函数的
字符串分支有两个文法漏洞：

1. **U+2212 变体减号被截掉**：截取 T 之后的 `time_part` 时，
   日期前缀里的非法字符连同前缀一起丢弃，
   `"−009999-11-18T15:23:30.12"` 静默变成合法时间。
   修法：截取前对**整串**做 ASCII 检查（>127 即 RangeError）。
2. **date 前缀完全不校验**：`"-000000-12-07T03:24:30"`
   （负零扩展年）被同样丢弃，不抛 RangeError。
   修法：`j >= 0` 时先用 `tm_scan_iso` 校验
   `date_prefix + "T00:00"`，其扩展年规则拒绝负零。

定向批 `R62_new8_run2.log`：**696 / 696 全绿、0 复发残留**。

## 二、等待期演练带来的净增（一起修复）

`tm_to_temporal` 的 PlainTime 字符串分支原本手写 HH:MM 解析，
忽略全部 ISO 注解文法；改调 `tm_temporal_time_fields` 单一出口
（`r62_patch1.py`），并配套两项时间串文法分档（`r62_patch2.py`）：

- 28.x ParseTemporalTimeString **忽略 calendar 注解的值**（只管
  key 语法、critical、重复规则），而日期/时区串才校验 calendar id。
  在共享出口里把 `u-ca=` 值归一化为合法占位符，保留 key 检查。
- 上述整串 ASCII 检查。

演练副本先跑 60 个 `PlainTime/{since,until}/argument-string-*`
id：基线 712/748 → 只上 patch1 为 732/748（28 转绿 / 8 新红），
加上 patch2 后 **740/748（28 转绿 / 0 新红）**，`moon check`
0 error / 0 warning。主仓库应用后实跑一致（740/748）。

## 三、口径与禁改点

分母 89,403、排除项（intl402 6842 / staging 2769）、420 s 超时、
test262 文件与 harness 均未改；改动仅 `src/core/*.mbt` 与
`docs/*.md`。无 tzdb 的命名区 DST 与 `getTimeZoneTransition`
仍如实留红。

## 四、如实说明

I-002 未全部修复，残余约 2442 条；主要在三轴主算法、
参数文法/定序、Duration 数值域十进制化，契约见
`docs/M7-R61-next-contracts.md`。本轮净增有限（134 条 CI 转绿 +
28 条本地待验收），不是「几千条一轮」；目标未降低，
不缩集、不 xfail、不改 harness。
