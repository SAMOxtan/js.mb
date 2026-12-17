# R60：CI 复发收口 + toString/with/withPlainTime 接口层

前序 CI `50012949653`（提交 `73b7005`，R58+R59 合并落地）：
**294 转绿 / 30 新失败**，73,913 / 89,403 = **82.67%**，249/249 批、
`integrity: []`、分母 COMPLETE。30 条新失败全在 I-002。

## 一、30 条复发的根因收口（按 Step 2 ① 整组修复）

后台长任务（9,152 条全域对拍 + 三门禁）在 CI 排队期间完成，
等待期做了三项分析：剩余 2,530 条红的分层统计、C/A 报告的
契约细化、三批补丁的 dry-run 与编译演练（0 error / 0 warning）。
命令结束后一起应用了 4 批修复 + 3 轮定向对账。

1. **ToTemporalRoundingOptions 的 auto largestUnit 语义**
   （`tm_read_diff_settings` / `tm_duration_round_total`）：
   R58 的单次读取通道把 13.46 GetDifferenceSettings 的「auto
   largestUnit 提升为 smallestUnit」误套到 Duration.round/total，
   使 `auto_lr`（源 duration 最大非零字段）分支失效，所有平衡后的
   duration 塌成 smallestUnit：`P23H59M59.999999997S.round({smallestUnit:
   "nanoseconds"})` 变成 `PT0.000000214S`。修法：`with_relative_to`
   通道保留 largest 原值（区分「未给」与显式 "auto"），
   `TMDiffOpts` 增 `smallest_explicit`，`has_smallest` / `has_largest`
   按显式性判断；largest 为 auto 时跳过 lr/sr 关系检查、由 RoundDuration
   自选 lr。同时恢复 `options-wrong-type.js` 与
   `throws-if-neither-largestUnit-nor-smallestUnit-is-given.js` 的
   TypeError/RangeError 边界。
2. **CalendarDateFromFields 的负 month/day**（`tm_plain_from_bag`）:
   R58 的 constrain 层把负值也 clamp 到 1，导致
   `from({month:-1})` 不再抛 RangeError。规范与 2025 新增的
   `negative-month-or-day.js` / `negative-month.js` 要求负值在两种
   overflow 下都 RangeError，只有正值越界才 clamp。
3. **NudgeToCalendarUnit 的日历轴**（`tm_rel_nudge`）：
   R59 用「anchor 月长度」当固定单位长舍入日历单位，
   `P11M.round({smallestUnit:"months", roundingMode:"ceil",
   relativeTo:2023-05-31})` 得到 `P11M6D`。改为在相对轴上比较
   AddISODate 的相邻边界（含 inc），用规范 rounding mode 选边界；
   负 duration 时按 28.x 对 mode 做镜像（floor↔ceil、
   halfFloor↔halfCeil），并由此修复
   `out-of-range-nudged-epochns.js` 的 ±1e9 天大数边界。

对账：`R60_new30_ids.json` 定向批 718 条（30 复发 + 哨兵）从
710/718 分三轮推进到 **718/718 全绿、0 复发残留**；
每次改动 `moon check` 0 warning。

## 二、等待期备好的三批接口层（一起应用）

1. **toString 选项层**（`ch28_temporal_round.mbt`）：
   `fractionalSecondDigits` 改走 ToString → 数值 → floor（2.5→2、
   -0.6→RangeError、Symbol→TypeError）；ZDT 的 calendarName
   always/critical 注解改为独立 bracket；`offset:"never"` 与
   `timeZoneName:"never"` 的显示开关后置到格式化之后。
2. **ZDT with 状态机**（`ch28_temporal_dispatch.mbt` /
   `ch28_temporal_options.mbt`）：先拒绝 calendar/timeZone 字段，
   再字母序读取数值字段与 monthCode，options 在字段之后读
   `disambiguation, offset, overflow`；补时间字段 overflow 约束、
   month/monthCode 冲突检测、「至少一个字段」检查与 epoch 重算。
3. **withPlainTime 共享出口**：改调 `tm_temporal_time_fields`，
   统一 T 前缀歧义、ISO 注解文法、闰秒与属性包读取顺序。

## 三、口径与禁改点

分母 89,403、排除项（intl402 6842 / staging 2769）、420 s 超时、
test262 文件与 harness 均未改；本轮 `git diff --name-only` 仅含
6 个 `src/core/*.mbt` 文件。无 tzdb 的命名区 DST 用例仍如实留红，
不以「命名区当 UTC」伪造绿。

## 四、如实说明

I-002 仍未全部修复；剩余主战场为差值/加法主算法、ZDT 本地日与
日历相对差值、Duration 数值域十进制化，以及 NEEDS_TZDB 的 8 条。
R54 盘点的其他待办面（I-019 异步生成器、Proxy trap、源码 span、
Double 域长度、Atomics 多 agent、Iterator helpers / ShadowRealm）
仍未修，契约在 STATE.md 下轮计划中登记。
