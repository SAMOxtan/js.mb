# R33 — 深度研究后的杠杆重选：Early Error 语法层

## 起因

4 路深度研究子智能体并行分析（失败清单语义分层 / lumen 精读迁移 /
验证与 CI 审计 / 最大能力域实现方案），一致指向同一结论：
此前 `n × purity` 挑软柿子、定向集只装当前红 id，导致
「本地全绿、CI 漂移」。本轮改为按 ecma262 条款级根因普查，
从 **actual 形态 × expected 形态 × 用例源码** 三层重新找杠杆。

## 新发现的横切杠杆（此前按目录名/断言名匹配完全看不到）

| 形态 | 条数 | expected | 含义 |
| --- | ---: | --- | --- |
| `THROW:Error:runtime` | 1,052 | 1,018 × `SyntaxError:parse`、34 × `OK` | 解析器**漏拒**：负例的 `$DONOTEVALUATE()` 被执行，抛通用 Error |
| `THROW:SyntaxError:parse` | 1,379 | 1,350 × `OK` | 解析器**误拒**：新语法（import attributes / import-defer / dstr / v-mode / modifiers）语法层缺失 |

两者合计 **2,431 条 ≈ 剩余失败的 10.2%**，且都落在同一个
`src/lexer` + `src/core/parser.mbt` 语法层，属于可整层推进的单一能力域。
对比 Temporal 3,440（需 options + 日历算术两套新层）与
I-019 4,297（零碎集合，无单一开关），这一层的
「预期转绿 / 预期成本」比最高。

## 本轮按条款实现的四处根因修复（非逐例补丁）

1. **12.9.3 NumericLiteralSeparator**（105 条，纯度 1.00）
   词法器此前在所有数字累积循环里无条件 `if d == 95 { advance; continue }`，
   于是 `0b_1`、`0x0_n`、`0_1`、`1__0`、`10._1`、`1_e1` 全部被接受。
   新增 `numeric_separators_valid(raw)` 在 `read_number` 出口对**整个已扫描
   token**做一次语法校验：分隔符必须严格处于该进制的两个数字之间；
   前导零的 LegacyOctalLike / NonOctalDecimalIntegerLiteral 一律不许分隔符；
   `read_number_raw` 保留纯 MV 计算，语法与数值计算彻底分层。
   本地 105 条定向集 **105/105 转绿**。

2. **12.9.5 / 22.2.1.1 正则字面量 Pattern 早错单一真源**
   `regex_static_error`（parser.mbt）原本是手写黑名单，与
   `ch22r_parse` 引擎用的 Pattern 文法必然不一致。
   新增 `regex_engine_static_error(pattern, flags)`，让解析期 Early Error
   直接复用引擎的 flags 归一化 + Pattern 解析器，两层不可能再分歧。
   另修 `u/v` 互斥与 `v` 标志字母表（R32 已落）。
   本地 20 条正则负例转绿（named-groups / unicodeSets / 早错标志）。

3. **12.1 <USP> / 12.7.1**：U+205F MEDIUM MATHEMATICAL SPACE 是
   WhiteSpace（Zs），`is_id_start` 的排除表漏了 8287，导致 `/x/g\u205f;`
   的 flags 被扫成 `"g\u205f"`，合法用例被误拒为 Invalid flags。
   补进排除表，`after-regular-expression-literal-medium-mathematical-space.js`
   两条回归消除。

4. **12.7.1 / 13.15.1**：转义拼出的保留字（`bre\u0061k`）由词法器
   解码为 `ident` 文本，绕过了 keyword 分支。IdentifierReference 位置
   补 `is_reserved_word` 早错，与 `check_binding_id` 对 BindingIdentifier
   的检查形成对称（本地定向批无增量，但负例门禁 0 新增假拒）。

## 验证（本地，仅供参考）

`moon fmt` / `moon check`（0 warning）/ `moon test` **2842/2842**、
`verify_charter.py` / `tools/p2/verify.py` / `verify_async_shim.py` 全绿；
1,050 条轻量 parse 负例定向批 **125 转绿 / 925 仍红**；
`--neg-watch`（3,569 条 parse 负例，域 regexp|numeric-separators|
literals|class/elements|dstr）报告 30 条失败，**与基线失败集逐条比对后
真实新增假拒 = 0**。

## 限制与下一步

- 925 条仍红是**多个独立 Early Error 产生式**（dstr 90、class elements 100、
  unicodeSets 56、redeclaration 62、switch/let/object 语法 77 等），
  不是第二个单一开关；按 EV 判据下一轮应做「块级词法声明重复检查」
  与「class field Initializer Contains 检查」两个子层。
- 1,379 条 parse 误拒属 import attributes / import-defer / v-mode generated
  等新语法解析能力，需按 lumen「语法层唯一真源」纪律整层补，
  不得逐例加白名单。
- 唯一口径仍是 CI 全量；本地绿灯不销账、不缩小测试集、
  不改 harness、不放宽 420 s、100% 目标不变。

## CI 终局复核（run `49446528591`）

**65,984 / 89,403 = 73.81%**，249/249 批、`integrity: []`、
`excluded_batches: 0`、分母完整、ORPHANS 0、wall 581.0 s。
`close_issue.py` 相对 `ci_failures_49441481938.json.gz`：
**125 转绿 / 0 新失败**，与本地 1,050 条定向批的 125 条预测**完全一致**
（I-018 119、I-005 6），19 个静态 ID 的 `new` 列全 0。
分项：language 13,569/20,428、built-ins 26,768/42,593、
annexB 641/1,376、harness 168/168。
本轮无 ID 转 fixed；open 20 / fixed 6 / blocked 0。
