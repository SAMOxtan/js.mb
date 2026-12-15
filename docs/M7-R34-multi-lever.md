# R34 — 多杠杆整层推进与「80% 目标」的口径澄清

## 目标偏差（如实）

R32 四路深度研究给出的「累计约 79.9%」是**五个整层 PR 的累计预测**
（L1 抽象操作层 → L2 迭代器层 → L3 Data Block 层 → L4-a RegExp →
L4-b Temporal），不是单次 CI。把它写成「下一轮 80%」是口径错误：
本轮起点 73.81%（65,984 / 89,403），到 80% 需净增 **5,538** 条，
相当于清掉剩余 23,419 条失败的 23.6%，且不存在覆盖这一量级的单一开关。

本轮按 EV 判据并行推进了能一次修一整片的多个杠杆，但没有把
「多个 PR 的累计」伪装成「一轮达标」。

## 全局根因普查（先看数据，再动手）

| 形态 | 条数 | 性质 |
| --- | ---: | --- |
| `THROW:Test262Error:runtime` | 15,663 | 断言失败，抽样 400 条消息普查后最大簇「Expected SameValue」约 1,880 条且最散 |
| `THROW:TypeError:runtime` | 3,684 | 校验/能力缺失 |
| `THROW:SyntaxError:parse` | 1,393 | 解析器误拒（1,350 期望 OK） |
| `THROW:Error:runtime` | 927 | 解析器漏拒（期望 parse 期 SyntaxError） |

按 4 层目录分组没有超过 1,242 条的单一簇；
按源码关键字 `BYTES_PER_ELEMENT` 命中的 1,013 条经读源码确认是
TypedArray 原型链/canonical key 等多种独立语义，**不是一张描述符表能修的**
——这正是「只匹配关键字」会得出的伪杠杆，已排除。

## 本轮落地的四处条款级修复

1. **Clause 17 / 9.3.3 内建 `length` / `name` 声明表**（新增
   `src/core/intrinsic_attrs.mbt` + `tools/t262/emit_intrinsic_attrs.py`）
   旧 `builtin_length_of` 先查三张前缀小表、再按「最后一个点号后的尾名」
   猜、默认值写死 1，导致 `Proxy`、`Iterator`、`Float32Array`、
   `Reflect.construct`、Annex B 方法全部错判。新表从官方
   `length.js` / `name.js` 夹具机械派生 **673 条全名声明**，
   按 dispatch 全名排序、纯 match 行访问器、O(log n) 二分、
   每次查找零分配；`name` 支持 getter 的 `"get <key>"` 形式。
   一个实现细节：MoonBit 的 `String <` 不是规范字典序，
   二分必须用项目已有的 `str_lt`，否则查表恒 misses。
2. **13.3.10 ImportCall 完整 Arguments 文法**：抽出
   `parse_import_call_v(p, skip)` 作为三种形态的单一真源，
   支持第二参数（import attributes）、尾逗号，以及
   `import.defer(...)` / `import.source(...)` 两个提案变体。
   `dynamic-import/syntax` 240 条全绿。
3. **28.1 Reflect 方法集整层补齐**：从 6 个方法补到 13 个，
   并实现 `reflect_need_object` / `reflect_arg_list` 两个抽象操作；
   `ToPropertyKey` 从无条件前置改为只在需要 key 的方法上执行
   （避免 `Reflect.ownKeys` 多观察一次 `Symbol.toPrimitive`）。
4. 更新过时自测 `module-syntax:m_attrs_rejected` 的期望
   （import attributes 已进标准），属修正引擎自测、不动 test262/harness。

## 验证

`moon fmt/check` 0 warning、`moon test` 2842/2842、三道门禁全绿、
`--neg-watch`（3,569 条 parse 负例域）真实新增假拒 0。
合并定向批 2,275 条（红 ∪ 改动域邻域）本地预测 **489 条转绿**。
420 s 超时、测试文件、harness、排除项、分母均未改动。

## 下一步路径（到 80% 的确定性拆解）

80% 需要下面按依赖序的整层重建累计兑现，而非继续挑软柿子：
A1 Temporal options/校验层（≈1,050）→ A2 relativeTo 日历算术（≈760）
→ B1 Data Block 块表（≈300）→ B2 witness + ElementType（≈1,150）
→ 语法层余额（误拒 1,150 + 漏拒 927 中可整层部分）
→ I-019 的 class / 迭代协议子层。
每阶段以 `close_issue.py` 的 REGRESS 为空、相邻组逐组
`after <= before`、分母 89,403 为验收，不缩集、不 xfail、不改 harness。
