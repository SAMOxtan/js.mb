# js.mb — 用 MoonBit 写的 JavaScript 引擎

**简体中文** | [English](README.md)

一个用 **MoonBit** 编写、采用树遍历解释执行的 JavaScript 解释器，**零第三方依赖**：不使用 mooncakes 包、npm 包、FFI，也不使用第三方 GitHub Actions。目标是 **ECMA-262 第 17 版（ECMAScript 2026）**。

## Test262 覆盖率

测试基于固定在 `e6c3a0141f64e746b0df54f69dba7cd17791337f` 的官方
[tc39/test262](https://github.com/tc39/test262) 套件：54,276 个测试文件，按执行目标展开为
**99,014 次执行**（default/strict 各一次，另有 module、async、raw 目标）。覆盖率由
`tools/t262/conformance.py` 的用例级评测流程（plan → observe → grade）给出：每个用例一次
观测、分片精确对账、序号连续、计划文件逐字节可复现。超时、崩溃或缺失观测一律不得分，
即使该用例本来期望抛错也是如此。

**最近一次完整测量** —— run `51493834046`，由其分片 checkpoint 重建：

| 口径 | 用例数 | 通过数 | 通过率 | FAIL / XPASS / MISSING |
| --- | ---: | ---: | ---: | --- |
| **required** | 89,403 | 84,165 | **94.14%** | 2,387 / 7 / 2,851 |
| staging | 2,769 | 0 | 0.00% | 0 / 0 / 2,769 |
| required + staging | 92,172 | 84,165 | 91.31% | 2,387 / 7 / 5,620 |
| full（含 ECMA-402） | 99,014 | 84,165 | 85.00% | 2,387 / 7 / 12,462 |

主口径是 **required**：89,403 = 99,014 − 6,842 个 ECMA-402（`intl402`）− 2,769 个 staging。
ECMA-402 与 staging 不计入覆盖率分母，也从未执行过，因此单独列出而不算作通过。
聚合报告口径为 **94.13%（84,158/89,403）**：相差的 7 条是 XPASS（用例期望抛错，
引擎却正常返回），按评分规则仍计入原始通过数，但会导致评分不通过。

有效失败 5,245 = 2,387 条真实失败 + 7 条 XPASS + 2,851 条因分片 checkpoint 缺失而未测的用例。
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
src/cli/       main.mbt     可执行冒烟测试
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
