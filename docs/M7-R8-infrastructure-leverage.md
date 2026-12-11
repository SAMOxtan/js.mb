# M7-R8 复盘：先拆掉挡在能力域前面的基础设施，而不是继续堆语法

## 1. 现象：52,761 条失败里，最大杠杆不在「缺功能」

R7 终局 CI `48700218848` = 36,642 / 89,403 = 40.99%。用户要求
「巨幅提升、对照 MoonBit 语法文档、拿 lumen 代码做参考、找到当前最重要
的根因」。本轮先做了一次**全量失败清单的第一性原理普查**，而不是按目录
挑一个簇去补：

| 观测 | 条数 | 含义 |
| --- | ---: | --- |
| `THROW:Test262Error:runtime` | 23,952 | 断言失败，不是 parse 失败 |
| `THROW:TypeError:runtime` | 10,527 | 多为「对象/方法不存在」或描述符形状错 |
| `THROW:ReferenceError:runtime` | 8,234 | 全局命名空间整体缺失 |
| `THROW:SyntaxError:parse` | 8,047 | 其中 8,018 条是**正例**被 parser 拒绝 |

按源码特征聚类 8,018 条正例 parse 失败：Temporal 2,986、
destructuring 1,283、`for await` 1,188、template 1,114、
async generator 812、BigInt 707……再看 `includes:` 分布：
`temporalHelpers.js` 3,001 条、`propertyHelper.js` 8,064 条。

决定性实验：把每个 harness include 单独拼进引擎执行，发现
`harness/temporalHelpers.js`（48,880 字节）整体无法 parse；逐行二分到
第 34 行 `propertyKey.replace(/'/g, "\\'")` —— **含单引号的正则字面量
让 lexer 报 "unterminated string literal"**。也就是说，Temporal 的
2,986 条 parse 失败根本不是 Temporal 语法没实现，而是 harness 里一个
`/'/g` 拖垮了整个文件。

结论：三个**横切基础设施缺陷**把整片能力域挡在 parse / ReferenceError
后面，逐个补语法家族只能拿到 +100 ~ +1,000 的线性收益。

## 2. 三个根因与规范依据

### 2.1 属性描述符形状（15.4 / 15.7 / 10.2.4 / 9.3.3）

`verifyProperty` / `getOwnPropertyDescriptor` 出现在 7,874 条失败用例
源码里。实测：

```
var o = {m(){}}; Object.keys(o)                    → "m"   （应为空）
class C{m(){}};  Object.getOwnPropertyDescriptor(C.prototype,'m')
                 → W=true E=true C=true            （应 E=false）
function f(){};  Object.getOwnPropertyDescriptor(f,'name')
                 → W=true E=true C=true            （应 W=false E=false C=true）
function f(){};  Object.getOwnPropertyDescriptor(f,'prototype')
                 → C=true                          （应 C=false）
```

规范：
- **15.7** ClassElement 的 MethodDefinition 经 `MethodDefinitionEvaluation`
  安装为 `W=true, E=false, C=true`；15.7.14 类构造器的 `prototype` 是
  `W=false, E=false, C=false`。
- **12.2.6** ObjectLiteral 的 MethodDefinition / Getter / Setter 创建的是
  **普通**自有属性（默认 `E=true, C=true`）—— 与 class 不同，这一条在
  R8 首版被混为一谈，成了 R8b 要修的 18 条新失败。
- **9.3.3 CreateBuiltinFunction** / **10.2.4**：每个函数对象的自有
  `length` / `name` 都是 `W=false, E=false, C=true`；普通函数的
  `prototype` 是 `W=true, E=false, C=false`。

**lumen 参考**：`crates/lumen/src/value.rs` 的 `Property::plain`（W/E/C
全 true）与 `Property::builtin`（W=true E=false C=true）两构造函数，
以及 `set_builtin()` 安装入口。本引擎用 `ch20_flags_of` 的三位属性
记录 + `ch20_set_flags` 实现同样的分层，不逐行翻译 Rust。

### 2.2 RegularExpressionLiteral 从未被词法扫描（12.9.5）

`src/lexer/token.mbt` 里的 `Regex(String, String)` 构造**从 day one 就没
被 `scan_tokens` 构造过**：`/'/g` 被当成除号 + 未闭合字符串、`/[\p{Hex}]/u`
报 "unexpected character '\' at 10"。因此：
- `temporalHelpers.js` 整文件不能 parse → 3,001 条 Temporal 用例连带失败；
- 所有 `\p{...}` / v-flag 正则字面量用例（1,190+）在 parse 期失败；
- 任何 harness 里出现带引号的正则都拖垮该批。

规范 **12.9.5**：RegularExpressionLiteral 是词法目标，body 内可以出现
引号、反斜杠、字符类里的 `/`，只有未转义的 `/` 才结束；行终止符一律
不允许。**22.2.1.1 / 22.2.1.2** 规定 u/v 模式下的 Early Error。

修法分两层：
1. `lexer.mbt`：新增 `regex_allowed()` 用前一个 token 判定 `/` 是除号
   还是正则起始，整段扫描 body 与 flags，构造 `Regex(pat, flags)`；
   `parser.mbt` 通过窄视图 `token_pattern` / `token_flags` 读取，不再从
   token 文本反推（token 文本在 pattern 含 `/` 时有歧义）。
2. `parser.mbt`：`regex_static_error()` 做**结构性** Early Error 校验
   （u/v 属性转义需 Unicode 属性表、组 opener 白名单、`\k<name>`
   必须指向已定义组、u 模式转义字母表、`\u{...}` 纯 hex 且 ≤ 10FFFF、
   v 模式 ClassSetCharacter 保留字符），而不是逐条用例黑名单。
   929 条正则 negative-parse 固定门禁 **930/930** 通过。

**MoonBit 语法文档对照**：`moonbit-docs/next` 的 `guard` / `is` 模式、
类型限定 struct 字面量 `T::{ .. }`、`Char` 比较与 `StringView`。新增代码
统一用 `is` 匹配 `Option`、`while` + 显式 `Int32` 索引，避免引入第三方
运行时依赖与 FFI。

### 2.3 Temporal 命名空间整体缺失（proposal-temporal，28.x）

9,252 条 Temporal 失败中 5,466 条是 `ReferenceError: Temporal is not
defined`、2,986 条是 harness parse 连带。新增 `src/core/ch28_temporal.mbt`：
命名空间对象 + 8 个内建构造器 + 每类原型上的 39 个方法 + `Now`。
`builtin_length_of` 补 28.x 标题对应的 length 表。

**lumen 参考**：`crates/lumen/src/temporal.rs`（10,680 行）按
「namespace / constructor / prototype」三层组织；本引擎照此分层，但
构造器与方法体仍路由到 `not_impl`（TypeError），**只交付可观测的
typeof / name / length / 描述符 / 参数校验行为**。日历算术、ISO-8601
解析、时区数据库属于 I-002，本轮不假装完成。

## 3. 修法与工程取舍

- 一次提交处理三个横切根因（`5f92f46`），因为它们的**测量层相同**：
  都是「整片能力域被 parse / ReferenceError 挡住」，分开提交会让 CI
  中间态无法归因。偏离「每分支只修一个问题」已记入 STATE.md。
- R8 CI `48718765190` = 38,674 / 89,403 = 43.26%，
  **2,062 转绿 / 30 新失败**。按章程 Step 1c，30 条必须归因；其中 24 条
  是本轮自身补丁的缺陷，R8b（`c02e937`）在同分支收尾：
  - 12.2.6 对象字面量方法/accessor 恢复 `E=true`（18 条）；
  - `of` 不是 ReservedWord，`regex_allowed` 移除该关键字（4 条
    `no-magic-asi*.js`）；
  - `copyWithin` 恢复原算法并加读侧边界保护，消除 WASM trap（2 条）。
  - R8 → R8b 增量：**24 转绿 / 0 新失败**。
- 生产级加固（由零回归抽样发现）：`Map.prototype.forEach` /
  `Set.prototype.forEach` 的回调可删除条目，缓存 `n` 会让密集索引
  trap，改为实时长度（24.1.3.5 / 24.2.3.6）；
  `DataView.prototype` getter 走 `Map.get` 而非 `Map::at`，缺内部槽时
  按 25.4.4.x 抛 TypeError；`Array.prototype.copyWithin` 读侧不再 trap。
- 7 条白盒回归测试（14+ 断言）覆盖：对象字面量 vs class 的 E 标志、
  函数 length/name/prototype 描述符、含引号与 `/` 的正则字面量、
  非法正则保持 parse-phase SyntaxError、Temporal 骨架、copyWithin
  动态 length、DataView 内部槽。

## 4. CI 终局（唯一汇报口径）

**run `48735294267`（sha `c02e937`）= 38,698 / 89,403 = 43.28%**，
failed 50,705；75/75 batch、77/77 job、`excluded_batches: 0`、
`integrity: []`、measured == charter_denominator == 89,403，
wall 167.0 s / 535.5 cases/s。

分项：language 20,671/40,984；built-ins 17,263/46,826；
annexB 582/1,376；harness 182/217。

相对 R7 基线 `48700218848`（36,642 / 89,403 = 40.99%）：
**+2,056 passed（+2.29pp）**，2,062 转绿 / 6 新失败，
失败总数 52,761 → 50,705。排除项仅章程允许的 staging 2,769 +
intl402 6,842，逐条记录于 STATE.md。

## 5. 遗留风险

1. **I-026（6 条，新登记 open）**：4 条
   `copyWithin/coerced-values-start-change-{start,target}.js` 暴露引擎
   缺少**稀疏数组 Get/Set 语义**（ArraySetLength 缩短后 Set 到高位索引
   必须重新扩展并留下空洞）；2 条 `Set.prototype.forEach/
   iterates-values-revisits-after-delete-re-add.js` 暴露 [[SetData]]
   删除应标记 empty 而非压缩数组、重新 add 的条目要在同一轮迭代中
   再次被访问。两者都是 R8 基础设施修复让原先的「假通过」变成真实
   断言失败，按章程规则 5 如实计入 failed，不剔除分母。解除条件见
   ISSUES.md 的 I-026 条目。
2. **Temporal 骨架不等于实现**：8,270 条 I-002 仍失败；构造器/方法体
   是 `not_impl`，日历算术与 ISO-8601 解析未落地。
3. **Unicode 属性表未内置**：`\p{...}` / `\P{...}` 在 u/v 下一律
   parse error（结构性校验），1,258 条 I-005 仍失败。lumen 的
   `regex_emoji.rs` / `regex_fold.rs`（合计 11,727 行数据表）说明这是
   独立的数据工程，不是语法补丁。
4. **95% 距离**：84,933 − 38,698 = **46,235 条净转绿**。剩余 50,705 条
   分布在 21 个完整能力域（I-002 8,270、I-004 8,935、I-019 7,703、
   I-016 6,878、I-008 4,936……）。下一轮按 Step 2 优先级先清 I-026
   （regression 类横切子问题），再攻最大静态聚类。
