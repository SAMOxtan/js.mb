# R63 等待期：跨 ID 通用能力杠杆登记

来源：`/data/workspace/r15_ids/r44/R63_cross_id_levers.md`
（精读 150+ 条、基于 CI `50035757499` 失败清单的互斥统计）。
本文件只登记契约，不改变验收口径。

## 严格达标的两个跨 ID 缺口

| 排名 | 杠杆 | 直接覆盖 | 预计转绿 | 跨 ID | 风险 |
| --- | --- | --- | --- | --- | --- |
| 1 | 统一抽象转换 / 十进制与边界层 | 3,018 | 2,400–3,000 | 8 | 中 |
| 2 | 解析期早错 / negative phase 通道 | 1,636 | 1,100–1,700 | 12 | 高 |
| 3 | MOP vtable + Proxy 十 trap 投影 | 748（严格同根集未达 800，标记 failure） | 748 直接 + 300–900 传播 | 9 | 高 |

杠杆 1 的账本分布：I-002 2332、I-019 273、I-008 156、I-016 138、
I-013 65、I-015 14、I-014 10、I-017 10。建议新增
`src/core/conversion.mbt` 作为 §7.1 单一管道（hint、完成状态、
原始值类型、CanonicalDecimal 十进制数学值、ToIndex 0≤x<2³²−1、
模 2³² 窄化），`spec_ops.mbt` 只留薄适配；Temporal 内部须持有
DecimalRecord，只在最终输出时降精度为 IEEE754。

杠杆 2 需先建立 phase/type 基线，放宽 parser 最容易制造负例假绿。
杠杆 3 触及所有属性访问，应最后做并允许跨两轮。

## 验收协议

每轮固定 ID 集合；先记录 base，再本地跑目标族、相邻正例、
负例白名单，最后以同一 CI 口径对账；分母始终 89,403；
报告 `green/new/still`，不得用新失败换转绿；任何「预计转绿」
只在 CI 差集确认后销账。不得把相关性包装成同一根因。

## 必须留红

约 82 条 host/TZ 边界候选（NEEDS_TZDB、命名区历史 DST、
`getTimeZoneTransition`、真实独立 realm / $262 agent /
Atomics.wait 唤醒 / ICU 能力、frontmatter `negative` 的
phase/type 严格判定）仍是原始 15,254 失败的一部分，
不得 skip / xfail / 改名 / 移出分母。

## 最优策略

不是同时大改三层，而是先转换、再诊断阶段、最后 MOP/Proxy；
Promise/async 作业链 225 条进入后续路线。
