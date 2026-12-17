# R56：后台长任务 + 并行分析 + 结果会师后一起修复

基线 CI `49962819681` = 73,223 / 89,403 = 81.90%。本轮按「长命令放后台，等待期间做问题分析，命令结束后一起修复」组织，不再空等耗时命令。

## 一、时间线与方法

1. **后台长命令**：`curl` 下载 tc39/ecma262 main 的 `spec.html`（3,094,226 B，落 `/data/workspace/r15_ids/r44/ecma262_spec.html`）+ 大规模清单聚类（16,180 条按 ID / actual / 目录深度 6 交叉统计，生成 4 份共 2,400 条源码语料）。产物 `R56_cluster.log`、`R56_corpus_*.md`、`R56_backend.done`。
2. **并行四路深度研究**（各精读 ≥150 条，A/B 落盘报告，C/D 因轮次耗尽以 result 返回结论）：
   - A I-002 Temporal 3,162 条全量归类 → `/data/workspace/dr:r15_ids/r44/R56_report_A_temporal.md`
   - B v 模式 ClassSet 192 条 → `/data/workspace/r15_ids/r44/R56_report_B_vregexp.md`
   - C class/elements 600 条（结论在对话）
   - D Proxy/长度/toString 600 条（结论在对话）
3. **等待期主流程归因**：读实现侧关键函数（`ch28_temporal_convert.mbt:610` 的 `_ns="0"` 硬写、`tm_round_time_point` 轴错、`ch22r_parse_class` 只有 ranges、`async_gen.mbt` 122 行、`array_like_clamped_len` Int32 截断），与契约交叉核对。
4. **会师后一起修复**：按「边界清晰 + 不可拆地基优先」选定 v 模式 ClassSet 整层，一次落地编译层 + 解析层 + 匹配层 + 早错单一真源修正。

## 二、四路契约结论（写入下轮计划，不夸大可兑现条数）

| 路 | 最大同根因族 | 规模 | 性质 |
| --- | --- | --- | --- |
| A Temporal | C1 时区偏移语义层（`_ns` + `timeZoneId` 快读掩盖、民用字段缺唯一派生出口）；C1 是 C2 前置 | 466 直接 / 约 500 连带 | 缺层，需 `tm_local_from_epoch_ns` + `InterpretISODateTimeOffset` |
| A Temporal | C2 本地轴舍入 + relativeTo 真相对换算 | 448 直接 / 约 718 连带 | 轴错，禁改 `tm_apply_rounding` 九模式表 |
| B v 模式 | 缺「字符串集合」数据模型（仅做运算符最多 50 条） | 182 | 本轮已落地 C1+C2 合并层 |
| C class | 异步生成器语义层（`async_gen.mbt` 缺 AsyncGeneratorYield 队列/await-return/drain），推翻 R53「私有方法」判断 | 260（+ 普通 async-generator 277 同因） | 功能实现不完整 |
| C class | 字段初始化器内 eval 的早错漏报 | 184 | 上下文标记缺层 |
| D I-016 | `Function.prototype.toString` 源码回显（Func 无 span） | 120 | 需 Parser 保留源码区间 |
| D I-016 | Proxy 内部方法全路由（has/deleteProperty/defineProperty/set trap 的 Result 通道） | 68（+ Annex B 残余 30） | 快读绕 trap |
| D I-016 | `array_like_clamped_len` 语义长度 Double 域 | 132 | 域错，循环仍须 `max_dense_elems` 上限 |

**共同判断**：剩余 16,180 条不是零碎补丁，而是 5 个完整能力域（Temporal 偏移/相对轴、异步生成器、v 模式 strings 属性数据、Proxy 内部方法、源码 span）。不存在覆盖数千条的单一开关；按契约整层推进，不缩集、不 xfail。

## 三、本轮落地的整层修复

### 22.2.1.1 ClassSetExpression 编译层（新 `ch22_regex_vset.mbt`，468 行）

- 编译期集合代数 `Ch22rSetVal{cps, strs}`：并/交/差分别作用于归一化码点区间与排序去重字符串，`ch22r_range_intersect` / `ch22r_range_subtract` 双指针 O(n+m)，`ch22r_str_subtract` 双指针。
- 递归下降 `ParseClassSet` → `ClassUnion` → `ClassOperand`（`&&`/`--` 同级左结合、不可混用）→ `ClassPrimary`（NestedClass / `\q{}` / `\p{}` / 转义 / ClassSetRange / ClassSetCharacter），实现 `ClassSetSyntaxCharacter` 十字符与 `ClassSetReservedDoublePunctuator` 早错。
- `Ch22rParser` 增 `vmode`；`ch22r_parse` / `regex_engine_static_error` / `ch22r_compile_prog` 全程携带 `v` 标志；`ch22r_parse_class` 在 vmode 下唯一转向新层，u 模式与无标志路径零改动。
- 新节点 `Ch22rNSet(cps, strs, negated)` 与 `ch22r_match_node` 分支：字符串最长优先（对 `ctx.units` 逐码元比较），再单码点；取补不展开（字符串侧无限集），`fuel` / `units` 热路径约定不变。
- **早错单一真源修正**（`parser.mbt`）：u-mode 的 `regex_prop_escapes_ok` / `regex_u_escape_ok` 启发式原本把 v 模式一并纳入（`u = has(u) || has(v)`），误拒 `\q{}`、`\p{Emoji_Keycap_Sequence}`、`\p{Greek}` 等合法 v 模式正例 42 条 + 31 条；改为仅 `v_mode == false` 时启用，v 模式的语法合法性由引擎解析器作唯一事实源。这正是 R46 教训的正面落地。

### 定向结果

240 条 v 模式验收集：**92 转绿 / 0 原绿变红**，全部落在 `unicodeSets/generated`；剩余 90 条中 39 个独立模式的根因是 UCD 数据层缺「字符串值属性」（`\p{RGI_Emoji}`、`\p{Emoji_Keycap_Sequence}` 等，只存储了码点区间）与部分属性别名（`Greek` 查表 -1），已登记为下一契约，不伪造数据、不硬编码用例。

## 四、验证与口径

- `moon fmt --check` / `moon check` 0 warning、`moon test` 全绿、三门禁全绿；
- 9,152 条全域对拍（4 × 2,288）：真实新增回归 / 绿灯变红以 `r56_verify.log` 为准；
- 未改 test262 测试文件、harness、420 s 超时、排除项与分母 89,403；
- 正式成绩以 CI 复核 run 为准，目标仍为 100%。
