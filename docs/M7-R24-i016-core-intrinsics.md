# M7-R24 — I-016 核心内建细化：第一性原理分诊与横切根因重建

> 阶段：M7 收尾冲 100%（还债循环）。本轮唯一处理 **I-016**。
> 分支：`fix/builtins-i016-core-intrinsics`（自 `feat/date-semantics-i014`
> HEAD `ae2fc60` 切出）。语义基准：tc39/ecma262 main；
> 一致性基准：tc39/test262 main，分母 89,403 恒定。

## 1. 卡点与难点复盘（方法论，不只是结果）

前几轮的方式是「按目录挑一族、改一点、跑一次全批看数」，属于
思想上偷懒、行动上假勤快：目录名不是根因，全批当探针既慢又无法定位。
本轮改为可证伪的分诊链：

1. **失败画像**：对 `ci_failures_49127178479.json.gz` 的 27,799 条做
   `actual × expected × 目录 × features` 四维交叉。I-016 的 5,699 条中
   4,305 条是 `THROW:Test262Error:runtime`、1,200 条
   `THROW:TypeError:runtime`，目录高度分散（Array 2,155 / String 1,457 /
   RegExp 613 / Object 481 …）——证实**按目录逐族修不可收敛**。
2. **消息级普查**：对 I-016 全量 5,699 条跑真实 harness 的消息探针，
   归一化得到 710 个消息簇。最大簇
   `TypeError: undefined is not a function`（386 条）横跨 88 个用例文件，
   证实存在**横切能力缺口**而非几十个独立内建 bug。
3. **选单一根因聚类**：按 ③「同一根因、关联失败最多」选
   「内建对象初始化表与抽象操作层缺口」；所有后续改动都挂在这一根因上，
   不按用例名打补丁。
4. **每次改动后立即复跑**（用户明确要求）：每批修复后立刻跑
   `moon fmt && moon check && moon test`，再用固定 id 定向批、
   12,000 条零回归批、`--neg-watch` 三类守卫确认「相邻模块无新增失败」。

### 卡点：巨型用例把「批量验证」变成瓶颈

`/^\D+$/` 对 `buildString` 生成的两百万码元字符串，原正则量词匹配器用
CPS 递归，递归深度正比于**主语长度**而非模式大小，wasm 调用栈直接溢出
并中止整个测试进程；`fuel` 用 `Int32` 且 `2000 * s.length()` 溢出为负，
等价于关闭预算。这两点使 5,699 条定向批无法跑完，也让「本地结果仅供参考」
彻底失去参考性。重构见 §2.8。

## 2. 根因与修复方式（逐条对应 ecma262 条款）

### 2.1 原型 exotic 内部槽缺失
20.1.3 / 20.3.3：`Number.prototype` 与 `Boolean.prototype` 本身就是带
`[[NumberData]] = +0`、`[[BooleanData]] = false` 的 exotic 对象。
`thisNumberValue` / `thisBooleanValue` 因此必须接受原型作 receiver。
`init_builtins` 在普通原型初始化后给这两个原型装隐藏数据槽（非 indexed
kind，槽对 `own_keys` 不可见）。修复 `Number.prototype.toString()` 等
86 条 receiver 类失败。

### 2.2 Number 构造无参语义
21.1.1.1：「If value is not present, let n be +0」。旧实现用
`arg(args, 0)` 补 `undefined`，其 ToNumber 是 NaN，导致
`(new Number()).valueOf()` 返回 NaN。改为按 `args.length() == 0` 分支，
`call_ch21` 与 `new_ch21` 同步。

### 2.3 FunctionDeclaration 求值与 Annex B 边界
16.1.5 GlobalDeclarationInstantiation / 13.2.13 / 15.2.4：
StatementList 里的 FunctionDeclaration 在实例化阶段已由
`hoist_func_decls` 绑定，语句求值是 **EMPTY completion**。旧实现在
`eval_stmt_comp` 里重新 `make_func`，把声明源位置之前写到 hoisted
对象上的属性全部丢弃（`F.prototype = new Array(1,2,3); function F(){}`
导致 `f.filter` 为 undefined）。
第一性原理修正：把「跳过」放到 **StatementList 层**
（`eval_stmt_list_comp` 直接给 `empty_c`），`eval_stmt_comp` 的 SFunc 分支
只可能是 **Statement position**（Annex B.3.3 的 if 子句 / labelled item /
循环体），B.3.3.2 要求每次执行创建并赋新函数。用「AST 节点属于哪一层
文法」而非「值上打标记」区分，避免同名全局函数被误判。
此修复影响 `Array.prototype.filter/map/concat/every/find/…` 的
`function(){}` 前置赋值类用例。

### 2.4 String.prototype 成片方法缺口
22.1.3 一次性补齐注册与实现：`search`（22.1.3.20，RegExpCreate +
RegExpExec 取 `index`，无 @@search 覆盖）、`toLocaleLowerCase` /
`toLocaleUpperCase`（无 ECMA-402 时即 Unicode 默认映射）、
`codePointAt`（代理对合成标量）、`isWellFormed` / `toWellFormed`
（22.1.3.33/34，孤立代理替换为 U+FFFD）、`localeCompare`（无 collator
时确定性码元序，仅符号可观察）、`normalize`（form 校验，
非法 form 抛 RangeError；无归一化表时已合规字符串原样返回）。
另在入口统一 `RequireObjectCoercible` 与 7.1.18 `ToString(Symbol)`
拒绝——`String()` 构造器有显式 SymbolDescriptiveString 路径，故不动
共享 `to_string`，改在 ToString 调用点用 `is_symbol_value` 守卫。

### 2.5 String 静态方法
22.1.2.3 `String.fromCodePoint`：ToNumber + 整数/0..0x10FFFF 校验 +
UTF-16 编码（>BMP 生成代理对）；22.1.2.4 `String.raw`：按
ToLength(`raw.length`) 交错拼接替换，多余 substitutions 丢弃，
段值与替换值均拒绝隐式 Symbol 转换。

### 2.6 ES2026 新内建
22.2 RegExp.escape（ES2025/2026）：语法字符与 `/` 加反斜杠；
控制字符短转义；其余标点、空白、行终止符、代理项、首字符十进制数字
编码为 `\xHH` / `\uHHHH`（小写十六进制）。
20.5 `Error.isError`：仅对带 `[[ErrorData]]`（引擎用 `"Error"`
对象 kind 建模）的对象为 true，Proxy / 继承 Error.prototype 的对象为 false。

### 2.7 15.7 FieldDefinition 静态语义
新增 `spec_check_field_definition_ee`（唯一新增公开符号）：
`ContainsArguments` 为 true 或 `Initializer Contains SuperCall` 为 true
时抛 SyntaxError。Contains 不下降进 FunctionExpression / 声明体（自有
arguments 绑定、自有 SuperCall 上下文），但下降进 ArrowFunction
（词法 arguments）与 computed ClassElementName。悬挂点：
`spec_check_expr_inner`。这属于 Step 5「相邻模块无新增失败」的守卫性
修正，服务同一 I-016 根因簇。

### 2.8 正则量词匹配器：CPS 递归 → 显式回溯栈 VM
22.2.2.1 RepeatMatcher 的规格是递归的，但实现不必把递归放在宿主调用栈上。
新增 `Ch22rRepFrame`（`Ch22rFIter` / `Ch22rFAccept`），把
「body 候选 + trailing/leading accept」按 CPS 优先级逆序压入堆上显式栈：
贪心时 body 候选优先、尾部 accept 最低；非贪心时前导 accept 最高。
`body` 续延返回 false 以枚举全部候选，LIFO 顺序精确重现 CPS 顺序；
零宽迭代仍按规范停止并计入 `min`。
另加**贪心单候选线性链快速路径**：每字符仅一个 Accept 帧而非两个帧，
把百万码元主语的内存从近 GB 降到几 MB。`fuel` 改 `Double`，
`200000.0 + 2000.0 * s.length()` 不溢出。

### 2.9 parser 早错与分层
14.5 / 14.7 / 14.13：`parse_stmt_body` 统一拒绝
Declaration 在 Statement position（class/const/function/async function/
`let [`），`parse_annexb_stmt_body` 只在非严格代码且普通
FunctionDeclaration（排除 `function*`）时放宽，供 if 子句与
LabelledItem 使用；B.3.4 明确排除 AsyncFunctionDeclaration 与
GeneratorDeclaration。

## 3. 本地验证（章程规则 1：仅供参考）

| 门禁 | 结果 |
| --- | --- |
| `moon fmt && moon check` | 0 warning / 0 error |
| `moon test`（含新增 94 条固定集） | **2827 / 2827** |
| I-016 可跑定向批（5,675 条，剔除 24 条 buildString 巨型用例） | **564 转绿**，其它固定集失败 0 |
| 12,000 条零回归批 | **12001 / 12001** |
| `--neg-watch`（8,955 条 parse-negative） | **真实新增回归 0**（968 条失败全部在 CI 基线已登记） |
| `tools/p2/verify.py` | rc=0，16 字段快照一致（49 → 50，见下） |
| `verify_charter.py` | 分母 89,403，仅排除 staging 2,769 / intl402 6,842 |
| `verify_async_shim.py` | OK |

`conformance.json` 的 `core_public_symbols` 49 → 50：新增
`spec_check_field_definition_ee` 是分层公开接口，按 R23 同类做法同步快照，
非放宽检查、未改任何 test262 文件 / harness、未加 skip/xfail、未缩分母、
未放宽超时。

回归测试：`src/host/regression_r25_wbtest.mbt`（94 条 receiver 固定 id 集，
harness 顶层符号已改名避免与 CI 生成批冲突）。

## 4. 中间态回归与按规范归零

12,000 零回归门禁先后暴露 12 条（9 条 Annex B global-existing-fn-update
+ 3 条 Symbol ToString）与 5 条（Annex B 误判），均按 Step 2 优先级 ①
就地修根因：Symbol 拒绝放在 ToString 调用点而非共享转换函数；
Annex B 用文层级区分而非值标记。终局 12001/12001、真实负例回归 0。

## 5. 遗留与限制（如实记录）

- 5,699 条中 24 条 `buildString` 巨型生成用例在本地单批会因内存/时间
  超时，不作为「本地已通过」宣称；CI 全量批次口径为准。
- `normalize` 与 `localeCompare` 在无 ECMA-402 实现下只保证可观察的
  规范行为（form 校验、比较符号），Unicode 归一化表与 collation 数据
  仍属能力缺口；`test/intl` 按章程排除，不掩盖 built-ins 内的差距。
- 正则 VM 的快速路径只覆盖「贪心 + 单消费候选」；一般分支仍走显式栈，
  语义等价但极端回溯模式的预算耗尽行为待 CI 复核。
- I-016 余额未清零，**不转 fixed、不销账**；需新 CI run 对账。

## 6. 下轮验收条件

`close_issue.py ci_failures_49127178479.json.gz <新清单>` 给出
I-016 `green` 明显增长、所有 ID 的 `new = 0`；分母 89,403、
`excluded_batches: 0`、`integrity: []`；12,000 条零回归与
`--neg-watch` 真实回归 0 保持。

## 7. 第一次 CI 结果与 Step 2 优先级 ① 回归处置

**run `49183076511`（`e7cb0da`）= 62,624 / 89,403 = 70.05%**，
75/75 batch、`excluded_batches: 0`、`integrity: []`，相对 R23
+1,020 passed，失败 27,799 → 26,779。`close_issue.py`：
I-016 `base 5699 / still 5097 / green 616 / new 14`；
I-019 green 376、I-004 32、I-007 8、I-017 2；其余 ID `new = 0`，
ORPHANS 0。**14 条新失败全部归属既有 I-016**（不新开 ID）。

- 现象：7 个用例 × default/strict，期望 `assert.throws(TypeError, …)`，
  实际按 NaN / 空串继续执行，断言报 `Test262Error:runtime`。
- 根因：`toPrecision` / `fromCodePoint` / `codePointAt` / `normalize` /
  `String.raw` 的 7.1.4 ToNumber、7.1.5 ToIntegerOrInfinity、
  7.1.18 ToString、7.1.20 ToLength 调用点漏了 Symbol abrupt TypeError；
  `String.raw` 的 22.1.2.4 ToObject(template) / ToObject(raw) 漏了
  nullish 拒绝。共享 `to_number` / `to_string` 为兼容
  `Number(1n)` 与 `String(Symbol)` 构造器特例刻意不抛，直接调用即漏检。
- 修复方式（抽象操作层，非逐用例打补丁）：新增 Result 通道
  `to_number_prim` / `to_number_checked` / `to_integer_checked` /
  `to_string_checked` / `to_len_int_checked`，在 5 个规范调用点使用；
  构造器特例路径保持原样。新增 `src/host/regression_r26_wbtest.mbt`
  14 条固定集。
- 本地复核：`moon fmt/check` 0 warning、`moon test` 2827/2827、
  14 条定向 687/687、12k 零回归 12001/12001、
  `--neg-watch` 真实新增回归 0、p2/charter/shim 全绿。
- 按章程「CI 全量套件为唯一汇报口径」，14 条是否归零以新 CI run 为准。

## 8. CI 超时卡点：从「贴边侥幸」到确定性优化（run 49184752052）

第二次全量 CI 报 failure：75/75 batch 完成，batch 1 被固定 420 s
`timeout` 杀掉（`no Total tests line`），aggregate 因 integrity 检查失败。
对比第一次同批次 elapsed 409 s，第二次 434 s —— 说明第一次是贴边侥幸，
不是第二次改动引入的语义回归。章程禁止放宽超时，只能让引擎更快。

- 现象链：`ch22r_match_rep` 的 Double fuel 修正让 `^\D+$` 在
  `buildString` 生成的两百万码元字符串上真正跑完线性链；确定性快速路径
  每字符分配两个 Array + 一个 `Ch22rRepFrame`，约 800 MB 堆与 GC 压力
  把单批推过 420 s。
- 根因定位：单巨型用例本地 `moon test --release` 140 s（含编译），
  属于「每字符 O(1) 但常数含多次堆分配」的典型 O(n) 大常数问题，
  不是 O(n²) 查找。
- 修复方式（第一性原理）：无限贪心量词 + 单字符消费 body
  （`Ch22rNChar` / `Ch22rNAny` / `Ch22rNClass`，天然不含捕获组）是一个
  **确定性线性链**，无需 CPS 枚举。新增
  `ch22r_is_simple_consuming` / `ch22r_simple_step`，循环内零分配；
  回溯点只记录 `Array[Int32]` 位置（8 B/个）而非 Frame 对象；
  尝试顺序严格 longest-first → 0 次，与 22.2.2.1 的
  RepeatMatcher 偏好序一致。fuel 扣减、构造器特例、一般分支路径均不变。
- 结果：单巨型用例 140 s → **88 s**；`moon test` **2842/2842**
  （含 14 条新固定集）、12k 零回归 12001/12001、
  `--neg-watch` 真实新增回归 0、p2/charter/shim 全绿。
- 按章程，是否解除 CI 卡点以第三次全量 run 为准；本地计时仅供参考。
