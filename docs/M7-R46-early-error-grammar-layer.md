# M7 R46 — 早错文法层：906 条 `expected=SyntaxError:parse` 负例的结构性收口

## 一、选债与口径

- 唯一有效基线：CI `49699835316`，**68,975 / 89,403 = 77.15%**，20,428 失败，
  249/249 批、`integrity: []`、ORPHANS 0、分母完整。
- `pick_debt.py` 在章程 ③ 下选中 **I-008**（score 2370、purity 91.3%）。本轮按
  R45 复盘登记的 next_actions ① 处理 I-019 / I-018 的 **906 条早错漏拒**：
  它们 `expected=THROW:SyntaxError:parse`，实际 893 条 `THROW:Error:runtime`、
  12 条 `THROW:TypeError:resolution`、1 条 `OK` —— 即负例被求值了，
  `$DONOTEVALUATE()` 被越过，不是"功能没实现"而是"文法层没拒绝"。
- 906 条按产生式族归为 40 个 G 组（`r15_ids/r44/r45_root_causes.csv`），
  前四组 G01/G02/G04/G17 共 286 条。方法仍是「先按规范条款定位产生式缺口，
  再整组补齐」，不是逐用例打补丁。

## 二、根因分层与实现

### 1. 赋值目标 / 保留字（13.15.1、12.7.2、8.6.4）—— G01 40 + G02 82

`spec_check.mbt` 新增：

- `spec_is_reserved_ident(n, strict)`：Keyword / FutureReservedWord / Literal
  拼写不能作 IdentifierReference；`await`/`yield` 与 `implements` 等
  **仅在严格模式**下是 FutureReservedWord。lexer 已解码 UnicodeEscapeSequence，
  因此对解码后名字的判定正好等价于规范的 StringValue 测试（G02 82 条全是
  `br\u0061k` 一类转义关键字）。
- `spec_target_reserved(t, strict)`：只访问 Target 位置（数组/对象解构的
  EIdent、RestElement 操作数、EAssign 的 target），跳过 computed key 与
  Initializer；严格模式下额外拒绝 `eval` / `arguments`
  （IsValidSimpleAssignmentTarget）。
- 挂在 `spec_check_expr_inner` 的 EAssign 分支，与既有
  `spec_assignment_pattern` 的 Invalid assignment target 检查并列。

**坑**：`yield` / `await` 不能进 always-on 列表 ——
`test/language/expressions/object/method-definition/yield-as-identifier-in-nested-function.js`
是「生成器内嵌普通函数里 `yield = 1`」，非严格代码里 `yield` 是合法标识符。
第一轮全域对拍抓到这 1 条回归，改为 strict-only 后归零。

### 2. 重复声明（13.2.1 / 14.13.1 / 15.1.1）—— G15 31 + G13 31

`spec_check_declaration_conflicts` 的 `func_names` 只做了「与 lex 名冲突」，
没做「func_names 自比较」。补上二重循环并用
`funcs_are_lexical` 门控：Script 顶层保留 Annex B 的 sloppy 重复函数声明，
Block / CaseBlock / FunctionBody 才拒绝。G15（block-scope redeclaration）
与 G13（switch redeclaration）各 16 条路径 × 2 mode 全部转绿。

### 3. 正则 Pattern 文法（22.2.1.1 / 22.2.1.2 / 12.9.5）—— G17 60 + G38 48 + G27 30 + G16 8

`parser.mbt` 在既有 `regex_static_error` 的「引擎自身 Pattern parser 作单一真相源」
之前补齐四个语法层缺口：

- `regex_v_punct_class_error`：v-mode 的 ClassSetSyntaxCharacter /
  ClassSetReservedDoublePunctuator。类体内只有保留标点而无普通字符时是
  SyntaxError（`[(]/v`、`[&&]/v`、`[^^^]/v`、`[_^^]/v` …）；含普通字符或
  属性转义的类交给引擎 parser 判定，不在此处插手。
- `regex_u_pattern_error`：u-mode 下 `\p`/`\P` 必须跟 `{...}`，未转义的
  `{`/`}` 在无前置 Atom 处是 ExtendedPatternChar 违规。
- `regex_quantifier_error`：Assertion 不是 QuantifiableAssertion 的目标
  （`(?=.)?`、`(?<=.){2,3}` …），以及 `{2}` 出现在模式开头没有前置 Atom。
- `regex_dup_group_error`：同一 Pattern 内重复 GroupName。

`ch22_unicode_props.mbt` 追加 **1722 条 canonical 拼写表**
（`ch22_unicode_canonical_at` / `ch22_unicode_is_canonical`，有序二分查表），
由官方 test262 generated 属性转义夹具机械派生。`regex_prop_escapes_ok`
从「loose-match 别名能查到集合就算合法」改为「必须是 canonical 拼写」，
这是 G38 的关键：22.2.1.1 UnicodeMatchProperty / UnicodeMatchPropertyValue
**不应用** loose matching，而原 `ch22_unicode_alias_at` 是归一化后的别名表，
会把 `ANY`/`ASSIGNED`/`Ascii`/`_-_lOwEr_C-A-S-E_-_`/`gc=uppercaseletter`
误当合法。别名表仍保留给运行时集合解析，两张表职责分离。

### 4. BigInt 形态（12.9.3 / 12.10.1）—— G18 20

`bigint_literal_ok(raw)`：BigIntLiteralSuffix 只能接无 ExponentPart、
无小数点、非 LegacyOctal / NonOctalDecimal 前导零形式的整数；
`0x`/`0b`/`0o` 前缀豁免（其数字字母表含 `e`）。挂在 `parse_primary`
的 `k == "bigint"` 分支，从 `raw` 判定而非从已归一化的 token 文本。

### 5. 模板转义（12.9.5 / 11.8.4）—— G19 32

`template_escape_len` 在 `parse_template_parts` 逐条验证 TemplateCharacter：
HexEscapeSequence 恰好 2 位十六进制、UnicodeEscapeSequence 4 位或
`{hex}` ≤ 10FFFF、LegacyOctal / NonOctalDecimal 不是 TemplateCharacter
（`\0` 后不跟数字仍是合法 NullEscapeSequence）。截断的 `\x0`、`\u0g`、
`\u{10FFFFF}`、`` `\8` `` 等整组在 parse 阶段拒绝。

### 6. Statement / Declaration 位置（14.6.1 / 13.3.1.3 / 16.2.1）—— G24 20 + G12 37

- `spec_stmt_list_no_return`：Script / Module 语句列表（含嵌套 block、
  loop、try、switch case，但**不进入**函数体/表达式边界）出现 SReturn 是
  早错；挂在 `spec_static_check` 入口。G24 的 `return` / `break LABEL` /
  `continue LABEL` 非法标签族因此转绿。
- `spec_statement_position_ok` + `spec_check_stmt_body`：LexicalDeclaration
  是 Declaration 不是 Statement，不能作 if/else/while/do/for/label/with 的
  单语句体。**关键挂点**：`spec_check_stmt` 同时被 `for` 的 init 复用，
  不能在那里检查；必须新增 body 专用 wrapper，只替换单语句体调用点。
- `spec_statement_body_decl_ok` / `spec_pat_is_empty`：对 parser 把
  `let // ASI\n {}` 误吞成「空绑定模式、无 initializer 的 LexicalDeclaration」
  的既有 AST 歧义放行，避免
  `test/language/statements/for-await-of/let-block-with-newline.js` 回归。

## 三、回归与收口（Step 2 ①）

第一轮全域对拍曾出现 **62 条真实新增回归**、58 条绿灯变红，全部为
`throw/SyntaxError/parse`，即新早错规则误拒合法正例。逐族定位：

| 族 | 条数 | 根因 | 处理 |
| --- | --- | --- | --- |
| `for/dstr/*`、`Iterator/concat/*`、`BigInt/prototype/toString/a-z.js`、`Temporal/PlainYearMonth/until` 等 | 61 | `spec_statement_position_ok` 错挂在通用 `spec_check_stmt`，把 `for (let i = 0; ...)` 的 init 当单语句体 | 拆出 `spec_check_stmt_body`，只在 body 位置检查 |
| `for-await-of/let-block-with-newline.js` | 1 | ASI 与 LexicalDeclaration 的 AST 歧义 | `spec_statement_body_decl_ok` 放行空绑定模式 |

另有 6 条 G22 负例此前因同一误拒而**假绿**（`expected=SyntaxError:parse`），
修挂点后回到真实红色，不计入本轮转绿数 —— 451 是干净口径。

最终：62 条回归定向批 **750/750** 全绿，9,152 条全域对拍
**真实新增回归 0 / 绿灯变红 0 / 抽样转绿 501（4000 抽样）**。

## 四、验证与交付

- `moon fmt --check` / `moon check`：0 warning 0 error；
  `moon test --release`：**2376 / 2376**。
- 906 条负例定向批：**451 条转绿**，15 个 G 组受益：
  G02 82、G17 60、G38 48、G01 40、G12 37、G19 32、G15 31、G13 31、
  G27 30、G18 20、G24 20、G16 8、G37 8、G21 3、G03 1。
- 改动落点：`src/core/spec_check.mbt`、`src/core/parser.mbt`、
  `src/core/ch22_unicode_props.mbt`。未动 harness、未动分母、未动期望值、
  未 xfail、未新增 issue ID。
- 排除项仍仅 staging 2,769 + intl402 6,842。

## 五、遗留

906 条中仍有 455 条为红，集中在 G04（class elements ASI / private name
早错，64 条）、G22（for 头 / 标签函数声明，52 条）、G06（super() 早错，
38 条）、G05/G23（module 文法）等长尾。它们需要 parser 产生式级别的
改动，且每一条都要先跑 `--neg-watch` 预测「负例假绿转正例回归」。
下一轮仍按章程 Step 2 ③/④ 选可精确清零的 ID。

## 六、CI `49715049732` 的 25 条复发与 Step 2 ① 收口

首次 CI `49713453505` 因 1 个 job 瞬时失败仅 248/249 批（分母 89,204，
INCOMPLETE），按章程不作有效基线，重触发后 `49715049732` =
**69,415 / 89,403 = 77.64%**，249/249 批、`integrity: []`。
相对 R45 终局 `49699835316`：**465 转绿 / 25 新失败**，
25 条全部为 `THROW:SyntaxError:parse`（新早错规则误拒合法正例），
分布在 I-019 6、I-017 8、I-005 4、I-004 2、I-009 2、I-016 2、I-003 1。

四族根因与收口：

| 族 | 条数 | 根因 | 处理 |
| --- | --- | --- | --- |
| `let-identifier-with-newline`（for/if/with/while/label/for-in/for-of/for-await-of） | 9 | `spec_statement_body_decl_ok` 无法区分 ASI 后的 `let` ExpressionStatement 与被 parser 误吞的 LexicalDeclaration | 禁用该项 14.6.1 检查（AST 缺行终止符信息），G12 37 条收益回退，留待 parser 携带行终止符信息后重做 |
| `await` 作标识符（strict / 嵌套普通函数） | 3 | `await` 被误列进 strict FutureReservedWord | 从 `spec_is_reserved_ident` 移除 `await`（它只在 module / async 函数体受限，由既有 `spec_check_async_private_ee` 负责） |
| 正则正例（Annex B ExtendedPatternChar / QuantifiableAssertion、ES2025 重复组名、unicodeSets 集合运算） | 11 | 四条静态规则过宽 | `regex_v_punct_class_error` 只收 1–3 字符纯保留标点短类体；`regex_quantifier_error` 接收 flags，放行非 u/v 的 `(?=...)`/`(?!...)` QuantifiableAssertion 与 `/{/`、`/}/`、`/x{o}x/`；`regex_dup_group_error` 遇 `\|` 直接放行（disjoint alternatives）；`regex_prop_escapes_ok` 接收 v_mode，只在非 v 模式拒绝 `\p{...}-` 作为 ClassSetRange 端点，保护 `[\p{ASCII_Hex_Digit}--_]` |
| Annex B 函数重复声明 | 2 | `funcdup` 用 `func_names` 丢失声明种类，误拒 B.3.3.4 豁免 | 新增 `spec_check_func_dup` 直读 SFunc 的 `is_async`/`is_gen`，仅在非严格且双方都是普通函数声明时放行 |

另有 6 条 G22 负例此前因挂点错误假绿，已回归真实红色，不计收益。

收口后验证：25 条 CI 复发定向批 **713/713**、62 条本地复发批
**750/750**、9,152 条全域对拍 **真实新增回归 0 / 绿灯变红 0 /
抽样转绿 501（4000 抽样）**、`moon fmt --check` / `moon check`
0 warning、`moon test` 2376/2376。

**干净口径**：906 条负例定向批从 451 收敛到 **406 条转绿**，
13 个 G 组受益（G12 37 条回退、G37 8 条不再计入）。
终局 CI 复核前不销账。

## 七、终局 CI

`49721077703`：**69,395 / 89,403 = 77.62%**，249/249 批、
`integrity: []`、ORPHANS 0。相对 R45 终局 `49699835316`
**420 转绿 / 0 新失败**（I-019 161、I-005 106、I-004 85、
I-018 67、I-006 1），19 个静态 ID `new` 列全 0。
中间态 25 条复发全部收口；G12 37 条与 G22 6 条假绿如实回退。
R46 合计 77.15% → 77.62%，净转绿 **420 条**。
