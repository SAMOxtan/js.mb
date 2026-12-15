# R31 — Unicode property escapes：整层重建

## 现象

`ci_failures_49283442689.json.gz` 中 900 条
`test/built-ins/RegExp/property-escapes` 全部以
`THROW:SyntaxError:parse` 失败，纯度 1.00；是剩余最大单一根因簇
（I-005）。

## 根因（按 ecma262 条款分层）

1. **22.2.1.1 UnicodeMatchProperty / UnicodeMatchPropertyValue**
   完全没有 UCD v17 属性表，语法层用 blanket 拒绝 `\p{...}`。
2. **12.9.5 / 22.2.3**：`LRegex(p, _)` 求值只写 `_pattern`，
   丢弃 flags，所有 `/.../u` 字面量退化成无标志模式，连带
   `source`/`flags`/`unicode` 等 own property 缺失。
3. **22.2.2.1**：匹配器按 UTF-16 码元推进，代理对无法作为一个
   CodePoint 命中属性集合。
4. **性能横切**：范围线性查找、`fromCodePoint` 逐字符拼接、
   `^` 试遍百万起点、数组索引写反复解析原型链、
   for-let 每迭代新建 Environment Record、CI 调度成本权重失真。

## 修复方式

- 新增 `src/core/ch22_unicode_props.mbt`：367 个 UCD v17 属性值集合、
  1714 个 loose-match 别名、显式字典序二分查表。数据由
  `tools/t262/emit_unicode.py` 从官方 test262 generated 夹具一次性
  派生；零第三方依赖、零运行时 I/O。该模块只暴露「查找 + 解码集合」
  契约，语法层与编译层不触碰其内部表示。
- `parser.mbt`：`regex_prop_escapes_ok` 按条款做早错检查，
  `regex_u_escape_ok` 把 `p`/`P` 纳入 u 模式字母表。
- `ch22_regex_engine.mbt`：`ch22r_parse_escape` 把属性转义展开成
  `Ch22rNClass`；`Ch22rProg`/`Ch22rCtx` 带 unicode 标志；
  `ch22r_read_cp` 用 O(1) code-unit 视图按码点推进；
  `ch22r_in_ranges` 二分 + `ch22r_normalize_ranges` 排序合并；
  `anchored` 起点优化；`ch22r_simple_step` 同步码点语义。
- `interp.mbt`：`LRegex` 改走 `ch22r_set_meta` 统一初始化；
  `set_prop_accessor` 普通数组索引写快路径。
- `ch22_text.mbt`：`String.fromCodePoint` 一次 `String::from_array`。
- `stmt_comp.mbt`：14.7.4.2 语义等价优化——循环体无闭包捕获时
  跳过 CreatePerIterationEnvironment（Environment Record 身份只能通过
  闭包观察）。
- `full_gap.py`：`case_cost` 真实权重 600、`BATCH_SIZE` 300（299 桶），
  LPT 确定性装箱；只改 case→job 映射。

## 验证

`moon fmt/check` 0 warning、`moon test` 2842/2842、
900 条定向集本地转绿、三道门禁全绿、章程分母 89,403 与排除项不变。
420 s 超时未放宽，测试文件 / harness / 期望值未改动。

CI 复核结果以 run 编号与 `close_issue.py` 对账为准；本地绿灯不销账。

## R31b 追加复盘（CI 调度超时根因）

第一次 249 批 CI（`49425947437`）有 19/20 个首批 job 在
「Run the batch in cost-balanced chunks」步骤失败：不是能力缺口，
而是单个 chunk 超过 420 s。分层诊断后定位到真实根因：
`slice_str` 用 `out = out + char_of(...)` 逐字符拼接，
`RegExp.prototype.exec` 要切出 1.1M 码元的完整匹配，
复杂度 O(n²)。一个 Hex_Digit 生成用例从 168 s 降到 19 s，
100-case chunk 从超时降到 25 s。

修复：`slice_str` 改用 `s.code_units()` 视图 + 一次
`String::from_array`；`parse_failures` 累加每个 chunk 的
`Total tests` 行；`emit-chunk` 把一批拆成 2 个不相交子集，
各自独立 420 s 超时（超时未放宽），collect 用 `--total-cases`
核对整批。249 桶 × 2 chunk 的并集经自检为 89,403，无重叠、
无遗漏，每 chunk 最多 1-2 个重量级用例、静态权重 ≤ 1298。
