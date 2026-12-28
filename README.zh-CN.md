# js.mb — 用 MoonBit 写的 JavaScript 引擎

**简体中文** | [English](README.md)

一个用 **MoonBit** 编写、采用树遍历解释执行的 JavaScript 解释器，**零第三方依赖**：不使用 mooncakes 包、npm 包，核心引擎不使用 FFI，也不使用第三方 GitHub Actions。目标是 **ECMA-262 第 17 版（ECMAScript 2026）**。

## Test262 覆盖率

测试基于固定在 `e6c3a0141f64e746b0df54f69dba7cd17791337f` 的官方
[tc39/test262](https://github.com/tc39/test262) 套件：54,276 个测试文件，按执行目标展开为
**99,014 次执行**（default/strict 各一次，另有 module、async、raw 目标）。覆盖率由
`tools/t262/conformance.py` 的用例级评测流程（plan → observe → grade）给出：每个用例一次
观测、分片精确对账、序号连续、计划文件逐字节可复现。超时、崩溃或缺失观测一律不得分，
即使该用例本来期望抛错也是如此。

**最近一次完整测量** —— run `51725800927`，由其分片 checkpoint 重建：

| 口径 | 用例数 | 通过数 | 通过率 | FAIL / XPASS / MISSING |
| --- | ---: | ---: | ---: | --- |
| **required** | 89,403 | 86,255 | **96.48%** | 1,464 / 0 / 1,684 |
| staging | 2,769 | 0 | 0.00% | 0 / 0 / 2,769 |
| required + staging | 92,172 | 86,255 | 93.58% | 1,464 / 0 / 4,453 |
| full（含 ECMA-402） | 99,014 | 86,255 | 87.11% | 1,464 / 0 / 11,295 |

主口径是 **required**：89,403 = 99,014 − 6,842 个 ECMA-402（`intl402`）− 2,769 个 staging。
ECMA-402 与 staging 不计入覆盖率分母，也从未执行过，因此单独列出而不算作通过。
聚合报告口径同为 **96.48%（86,255/89,403）**：本次测量没有 XPASS 用例。

有效失败 3,148 = 1,464 条真实失败 + 1,684 条因分片 checkpoint 缺失而未测的用例。
FAIL 与 XPASS 都会使评分不通过；意外通过仍算原始通过。staging 与未定稿提案单独计分，
同样可以影响评分。

全量测试结束后可复现（checkpoint 发布在 `ci-status` 分支）：

```sh
python3 tools/t262/conformance.py plan --out case_plan.tsv
python3 tools/t262/conformance.py observe \
  --archive ci-status.tar.gz --run <run-id> --out results.tsv
python3 tools/t262/conformance.py grade \
  --plan case_plan.tsv --results results.tsv --out conformance.json
```

`.github/workflows/test262-full.yml` 把套件拆成分片 checkpoint：某个分片崩溃只影响该切片，
已完成的分片不会被重跑。上面的数字是**快照**而非实时值，需要新的一次全量运行才会刷新。
`tools/t262/full_gap.py` 从固定版本的测试包生成全量索引，来源记录在
`tools/t262/SOURCE.md`。

## 架构

```
src/lexer/     token.mbt  lexer.mbt  views.mbt
                 │ 基于 String 的窄视图接口（token_kind/text/number/...）
src/core/      ast.mbt      语法树（ES5..ES2022 节点）
               parser.mbt   递归下降 + Pratt 表达式
               value.mbt    值、对象池、属性访问、类型转换
               builtins.mbt 原型与全局对象
               native_dispatch.mbt  内置函数（与求值器隔离）
               interp.mbt   求值、调用、类、控制流
               completion.mbt  6.2.4 Completion Record / UpdateEmpty
               envrec.mbt     9.1 Environment Records
               module_*.mbt  16.2 记录、链接、求值、TLA
               chNN_*.mbt    第 19–27 章内置对象，每章一个模块
               engine.mbt    对外门面：EvalOutcome / eval / evaluate
src/host/      host.mbt     宿主策略：Script / Module test262 协议、
                            四元组观测、微任务策略
src/cli/       main.mbt     node 风格 CLI（文件 / -e / 冒烟测试）
tools/t262/    全量索引、运行器与覆盖率评分
```

分层约定：

- 语法层从不直接匹配词法器的构造器，只调用窄接口 `views.mbt`。更换 token 表示方式
  不会影响 parser。
- 运行时状态放在由整数 id 引用的对象池（`RT`）中；所有可变状态都由 `Map`/`Array`
  引用持有，因此结构体副本共享同一份状态。
- 内置函数按名称在一个独立文件中分派，求值器不需要知道 `Array.prototype.map`
  或 `JSON.stringify` 如何实现。
- 核心层只对外暴露一小块封闭接口（`eval`、`eval_with_output`、`version`、`evaluate`）。
  `RT`、`Env`、`Value`、`Flow` 都不跨边界。host 包是第二个使用者，而不是第二套实现。
- 依赖关系是严格的 DAG：`lexer <- core <- {cli, host}`。

引擎覆盖第 1–27 章：Completion Record、Environment Record 与静态语义；完整的 16.2
模块图（ParseModule → Link → Evaluate、顶层 await、模块命名空间异质对象、动态 `import()`）；
以及按章隔离的内置对象，包括自包含的 RegExp 引擎、TypedArray、JSON、Promise 微任务队列
和 Iterator helpers。回归测试位于 `src/core/*_wbtest.mbt`、`src/lexer/lexer_wbtest.mbt`
和 `src/host/*_wbtest.mbt`。

## 构建与测试

```sh
moon check
moon build
moon test
moon run src/cli
```

工具链：`moon 0.1.20261207 / moonc v1.0.0-rc2`。错误传播使用对 `Result` 的显式
`match`（当前工具链没有用于 `Result` 的 `?` 运算符）；`probe/` 存放已验证的官方语法写法。

## 库用法

引擎是一个名为 `SAMOxtan/jsmb`、`source = "src"` 的 MoonBit 模块，没有 FFI、
没有 mooncakes 包，也不提供 JS 侧绑定。嵌入方式是在同一模块的包里导入 `core`
（或把 `src/core` + `src/lexer` 放进自己的模块并相应调整导入路径）：

```moonbit
// 你的 moon.pkg
import {
  "SAMOxtan/jsmb/core" @jsmb,
}
```

`src/core/engine.mbt` 是唯一对外门面，`RT`、`Env`、`Value`、`Flow` 都不会越过
这一层：

| 函数 | 返回值 |
| --- | --- |
| `eval(src : String) -> Result[String, String]` | 完成值，或未捕获错误的消息 |
| `eval_with_output(src : String) -> Result[String, String]` | console 各行，再接完成值 |
| `evaluate(src : String, checkpoint : Bool) -> EvalOutcome` | 结构化 Completion Record |
| `evaluate_with_modules(src, sources, checkpoint)` | Script goal，附带内存版 `import()` 注册表 |
| `evaluate_module_graph(entry, sources, checkpoint)` | 在全新 Realm 中执行完整 16.2 模块图 |
| `parse_goal_report(src, goal : String) -> GoalReport` | 只解析不求值，`goal` 为 `"script"` 或 `"module"` |
| `version() -> String` | 构建标识 |

`sources` 是 `Array[(String, String)]` 形式的 `(specifier, 源码文本)` 列表：
宿主负责说明符解析，核心负责加载、Link 与 Evaluate。`EvalOutcome` 的字段包括
`kind`（`"normal"`／`"throw"`／`"internal"`）、`value`、`error_name`、`phase`
（抛错时为 `"parse"`／`"resolution"`／`"runtime"`）、`message`、`output`
（console 各行）、`global_keys`（全局对象自有键的排序清单）与 `module_state`
（排序后的 `spec.name=value` 清单，Script 求值时空）。`checkpoint` 是宿主的
微任务策略：`true` 在观测前排空 Promise 任务队列，`false` 观测原始完成记录
（test262 协议使用 `false`）。每次调用都创建全新 Realm，彼此完全独立。

```moonbit
// src/your_app/main.mbt
fn main {
  // 1. 最简用法：只要完成值。
  match @jsmb.eval("1 + 2") {
    Ok(v) => println(v)                 // "3"
    Err(e) => println("error: " + e)
  }
  // 2. console 输出 + 完成值。
  match @jsmb.eval_with_output("console.log('hello'); 40 + 2") {
    Ok(s) => println(s)                // "hello\n42"
    Err(e) => println("error: " + e)
  }
  // 3. 结构化结果，并排空微任务队列。
  let o = @jsmb.evaluate("Promise.resolve(7).then(x => console.log(x)); 0", true)
  println(o.kind)                     // "normal"
  println(o.value)                    // "0"
  println(o.output[0])                // "7"
  println(o.global_keys.length().to_string())
  // 4. 模块图：说明符与源码全部在内存中解析。
  let sources : Array[(String, String)] = [
    ("main", "import { value } from 'dep'; export const result = value * 2;"),
    ("dep", "export const value = 21;"),
  ]
  let m = @jsmb.evaluate_module_graph("main", sources, true)
  println(m.module_state)             // "dep.value=21;main.result=42"
  println(@jsmb.version())
}
```

`host` 包（`SAMOxtan/jsmb/host`）是第二个消费者，不是第二套实现：它提供
`run_host(src) -> HostResult`（独立微任务策略）、test262 协议
`eval_t262`／`eval_t262_async`／`eval_t262_module`／`eval_t262_module_registry`、
四元组观测 `observe`／`observe_module_graph` 以及 `goal_syntax`。

## 命令行用法

`src/cli` 是一个 **node 风格的小 CLI**。`moon run` 需要用 `--` 把它自己的参数
与脚本参数隔开，`--` 之后的内容由 `@env.args()` 接收：

```sh
# 运行 JS 文件（仓库自带 examples/hello.js）。
moon run src/cli -- examples/hello.js
# doubled: 2,4,6,8
# sum: 10

# 直接求值源码字符串，类似 `node -e`。
moon run src/cli -- -e 'console.log(1 + 1)'
# 2

moon run src/cli -- --version
moon run src/cli -- --help

# 不带参数：执行 CI 使用的内嵌冒烟脚本。
moon run src/cli
# doubled: 2,4,6,8
# sum: 10
# 10          <- 内嵌脚本的完成值
```

| 选项 | 行为 |
| --- | --- |
| `<file.js>` | 读取文件，在全新 Realm 中求值 |
| `-e`，`--eval <code>` | 求值一段源码字符串 |
| `-v`，`--version` | 打印构建标识 |
| `-h`，`--help` | 打印用法 |

和 node 一样：只打印 `console` 输出（不打印 Script 完成值）；解析错误、运行时抛错
或文件不存在时打印错误并以状态 **1** 退出。不提供 REPL，也没有 stdin 模式。

核心门面仍然只接受 `String`、不含任何 IO：文件读取只发生在 CLI 这一层，
通过 `@env.args()` 与 MoonBit 运行时的宿主接口（`__moonbit_fs_unstable`）
完成，`src/core` 不受影响，也没有引入包依赖。

### 一致性驱动

官方一致性驱动会把展开后的 test262 用例编译成 `host` 包中的 MoonBit 测试，
再执行与评分：

```sh
python3 tools/t262/run.py --emit src/host/t262_generated_wbtest.mbt --limit 0
moon test -p host
python3 tools/t262/run.py --report-from-log moon-test.log \
  --write-report tools/t262/REPORT.md
python3 tools/t262/run.py --verify     # 校验固定版本的套件快照
```

常用过滤：`moon test -p host -f 'full-gap: *'` 运行生成的分片，
`moon test` 运行完整回归。用例级 `conformance.py plan → observe → grade`
命令见 [Test262 覆盖率](#test262-覆盖率)。

## CI

- `.github/workflows/ci.yml` —— 每次推送到 `main` 时，通过 GitHub Git Data API 重建源码树，
  安装官方 MoonBit 工具链，依次执行 `moon fmt` → `moon check` → `moon build` →
  `moon test` → `moon run src/cli`。完整输出发布到 `ci-status` 分支。
- `.github/workflows/test262-full.yml` —— 并行的全量套件运行，产出上述覆盖率数字所依赖的
  分片 checkpoint。

不使用 checkout action、第三方 action 或 PAT，只用 `curl`、Python 标准库和工作流自带的
`GITHUB_TOKEN`。

## 范围

这是**核心语言 + 内置对象的参考实现**，不是生产级引擎。Test262 中剩余的失败集中在整块
子系统，而非零散用例：`for-of` 与解构语句语义、`import defer`／source phase imports、
赋值解构、class elements、ShadowRealm、`Atomics.wait`／`waitAsync`（多 agent 调度）、
RegExp `unicodeSets`，以及 Temporal 的 ZonedDateTime／Duration。当前缺口以实测失败清单
为准；ECMA-402 与 staging 是覆盖率分母之外的独立口径，不是引擎缺陷；分片 checkpoint
未测属于 CI 侧缺口。

## 许可证

AGPL-3.0-only（沿用仓库的 LICENSE）。
