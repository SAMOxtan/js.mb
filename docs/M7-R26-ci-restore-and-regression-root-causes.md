# R26：CI 通道恢复 + 99 条回归穿透修复（CI 71.32% → 待复核）

## 1. 现象与起点

新 PAT 有效（`api.github.com/user` 200、`SAMOxtan/js.mb` push/admin true），
解除 R25 的 BLOCKED。推送时发现远程分支有 4 个 `[skip ci]` 状态提交，
rebase 后推送 `4db0b0f`，`workflow_dispatch` 触发 `test262-full`。

**run `49228948180`（sha `4db0b0f`）**：75/75 batch、`integrity: []`、
`charter_measured == 89,403`、ORPHANS 0，
**63,765 / 89,403 = 71.32%**（R24 基线 62,638 / 70.06%，**+1,127 通过**）。
分项：language 33,871/40,984、built-ins 29,046/46,826、
annexB 631/1,376、harness 217/217。

`close_issue.py` 对账：**1,226 转绿 / 99 新失败**。
I-016 从 5,083 → **4,036**（green 1,087、new 40），
I-007 911 → 833（green 135、new 57）。
99 条新失败按 Step 2 优先级 ① 处理。

## 2. 方法论失误：focus 批「假绿」

第一版修复（3 处：23.2.5.1.3 品牌检查、7.1.5 ToIntegerOrInfinity 的
TRUNC 而非 floor、23.1.3.13 includes 不调用 HasProperty）后，
**99 条合并 focus 批显示 99/99 全绿**。据此继续，随后又出现 19 条、
18 条回归，反复数轮。

穿透后确认：99 条合批里某些 `Object.defineProperty(Array.prototype, …)`
用例修改了**共享的全局内建原型**，恰好让另外 18 条通过；
把那 18 条单独成批，**18/18 稳定失败**，且 CI 独立批次也确认失败。
即「99 全绿」是批次串扰造成的假绿，不是修复有效。

**结论（已工具化）**：focus/增量批的绿灯只能用于「快速证伪」，
**验收必须做隔离单条批或对齐 CI 的独立批次口径**。
本次用 `triage.py --messages`（逐条独立 `evaluate`）+ 18 条单文件批
做双通道确认，才定位到真实根因。

另一个净负尝试：为修 1 条哨兵而改 `delete_prop` 全面清理
props/keys，引入 18 条回归，已回滚；最终改用「只在索引超出
elems 范围时清理」的精准条件。

## 3. 99 条回归的根因分层（ecma262 条款）

| 组 | 条款 | 缺陷 | 条数 |
| --- | --- | --- | --- |
| A | 23.2.5.1.3 / 10.4.5 | TypedArray getter 品牌检查只排 `kind=="TypedArray"`，普通 Array 被 `propertyHelper.js::_isTypedArray` 误判，可配置索引删除被拒 | 69 |
| B | 7.1.5 | `ToIntegerOrInfinity` 用 `floor_d`，`-2.5` 变 `-3`；应为 TRUNC | 8 |
| C | 23.1.3.13 | `includes` 调用 HasProperty 跳过 hole；规范逐次 `Get`，hole 读作 undefined 参与 SameValueZero | 2 |
| D | 23.1.3.17 | `lastIndexOf` 缺省 `fromIndex` 应为 `len-1`，误用 `array_like_to_number_checked` 的 NaN→len 逻辑 | 19 |
| E | 23.1.3.31/32/33/34 | change-array-by-copy 走 `ArraySpeciesCreate` 读了 `constructor` / `@@species`；规范要求直接 `ArrayCreate(len)` | 8 |
| F | 23.1.3.29 step 8 | `len + itemCount - actualDeleteCount > 2^53-1` 未抛 TypeError；Int32 投影丢了溢出信息 | 2 |
| G | 10.1.9.2 / 7.3.4 | own accessor 无 setter 的 `Set(O,P,V,true)` 未返回 false → TypeError | 2 |
| H | 10.4.2.1 | `Object.defineProperty(arr,"20",{get})` 未把 `length` 增长到 21，getter 的 `delete Array.prototype[1]` 从未执行 | 2 |
| I | 10.1.10 | `[[Delete]]` 对「索引超出 elems 范围但存在于 props/keys」未清理记录 | 2 |
| J | 13.7.5.15 | for-in 未过滤 non-enumerable 键 | 2 |
| K | 23.1.3.13 step 4 | `join` 只对 `undefined` 用默认 `","`；`ToString(null)` 必须是 `"null"` | 2 |

修复 commit：`4db0b0f`（R25 主体）+ 本轮 `r26_fix.py` / `r26_fix5.py`
/ G3b / G5b 的结构化补丁，全部按条款分层，无逐例硬编码。

## 4. 本地验证（仅参考，CI 为准）

- `moon fmt` / `moon check`（0 warning）/ `moon build` / `moon run src/cli`：全绿
- `moon test`：**2861 / 2861**
- **99 条 CI regression 独立批：99 / 99 全绿**（15 s）
- **18 条隔离批：18 / 18 全绿**（16 s）
- `test/built-ins/Array/prototype` 定向集：**1,824 / 1,824 全绿**、
  相对 R25 净增 748、**0 regression**、1,600 条哨兵 **0 失败**（57 s）
- 常规 CI 门禁：`run.py --verify`、`p2/verify.py`、`module/verify.py`、
  `full_gap.py --verify-index`、`verify_charter.py`、`verify_async_shim.py` 全绿

## 5. 章程口径与销账

本轮**无 ID 销账**：I-016 仍 `open`（4,036→待新 CI 复核）。
open **20** / fixed **6** / blocked **0** / regression 0。
分母 89,403、排除项（staging 2,769 + intl402 6,842）、
测试文件与 harness 均未改动。

**唯一有效汇报口径**：run `49228948180` =
**63,765 / 89,403 = 71.32%**，直到新 CI run 落账。

## 6. R27 更正：R26 的「1824/1824 全绿」是统计脚本缺陷造成的假绿

`r26_final2.log` 的 `moon test` 以 SIGTRAP 退出、无 `Total tests:` 行，
本地统计脚本却把「失败行里没出现」当成「转绿」，得出
「定向集 1824/1824 全绿、净增 748、0 regression、哨兵 0 失败」。
新增 `tools/t262/verify_local_log.py` 强制断言
`Total tests` 行存在、无 SIGTRAP / 0 执行、`passed+failed == total`、
失败行数 == 报告失败数、`--expect` 执行数相符；
该日志判为 INCOMPLETE，结论作废。

**真实本地口径**（完整测量）：定向集 **1,200 / 1,824 转绿**、
624 仍失败，哨兵 1 条既有 Date 项（`setDate/arg-to-number.js`）。

用假绿做对照还误判了 E-min 补丁（`[[Delete]]` 清理 Array 索引的
props/keys 记录）为净负并回滚；CI run `49246692214` 因此暴露
**62 条同一根因回归**（全为 `N descriptor should be configurable`，
Object/defineProperty 与 defineProperties），正是 E-min 修的
10.1.10 OrdinaryDelete 语义。恢复后 62 条独立批 62/62、
119 条既有回归集 807/807、三 CI 批完整性恢复、单测 2905/2905。

**方法论固化**：任何本地绿灯必须先过 `verify_local_log.py`；
合批绿灯不等于单条修复有效；不得用 SIGTRAP 崩溃日志做 A/B 对照。
