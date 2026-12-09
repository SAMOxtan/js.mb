# P3 交付说明 — ECMA-262 §16.2 模块图完整实现

日期：2026-12-09 · 目标：ECMA-262 第 17 版（ES2026）· 工具链：MoonBit 0.1.20261207 / moonc v1.0.0-rc2

## 结论

P3（16.2 Modules）已完整落地，不是语法层 demo：ParseModule → Link → Evaluate
全链路、顶层 await 状态机、Module Namespace Exotic Object、动态 `import()`、
`import.meta`、模块环境记录的 live binding 全部实现，并接入官方 test262 的
Module ParseGoal。

验证结果（本机最终一轮）：

- `moon check` 0 warnings；`moon build` 通过（wasm-gc）。
- `moon test`：**1947 / 1947 通过，0 失败**。
- 官方 test262：**1437 / 1437 emitted cases 100%**（1436 Script + 1 Module-goal），
  跳过从 90 降到 **89**，且 `module-goal` / `module-linking` 两类 capability skip 归零。
- 模块图四元语料：**56 个完整模块图**（含 4 个错误图、命名空间只读、动态 import
  拒绝、20 层星导出链、环与菱形依赖、TLA 链/混合/命名空间），期望值全部由
  Node 24 `vm.SourceTextModule` 独立推导，0 分歧。
- 41 条 ParseModule 语法用例（Node `vm.Script` / `vm.SourceTextModule`）0 分歧；
  7 条 core 内部状态机断言直接检查 `[[Status]]` / `[[EvaluationError]]` 等内部槽。
- 三套 CI 门禁 `tools/t262/run.py --verify`、`tools/p2/verify.py`、
  `tools/module/verify.py` 全绿；后者每次构建重跑两个 Node oracle。

## 架构（高内聚低耦合）

模块实现按规范层次拆成三个包内私有文件，`RT` 只持有图容器，宿主只持有
specifier→source 注册表：

| 层 | 文件 | 职责 |
| --- | --- | --- |
| 语法 | `parser.mbt` / `module_syntax.mbt` | ParseModule、16.2.1.1 Early Errors、保留字 `await`、`[[HasTopLevelAwait]]` |
| 记录 | `module_record.mbt` | 三层字段、幂等 `HostResolveImportedModule`、9.1.1.5 环境、声明实例化、ExecuteModule |
| 链接 | `module_link.mbt` | 迭代 `InnerModuleLinking` / `ResolveExport` / `GetExportedNames` / 10.4.6 命名空间异质对象 |
| 求值 | `module_eval.mbt` | 迭代 `InnerModuleEvaluation`、SCC、错误缓存、TLA 状态机、drain_lock、`ImportCall` |
| 门面 | `engine.mbt` / `host.mbt` | `evaluate_module_graph`（唯一图入口）、`eval_t262_module`、`observe_module_graph` |

约束：模块层导出 **0 个函数**（`pub(all) struct ModuleRecord` 只是 MoonBit 类型系统
要求：public `RT` 持有 `Array[ModuleRecord]`，不导出构造/行为）；host 层无核心语义；
core 不 import host；零第三方依赖、零 FFI；`tools/p2/verify.py` 机器校验门面白名单。

## 规范要点落实

- 七态 `[[Status]]` + 独立 `[[EvaluationError]]`：**Link 可重试**（失败时整个 DFS
  栈回滚到 `unlinked`），**Evaluate 不可重试**（重复调用重抛同一错误对象、返回同一
  capability）。
- `ResolveExport` 迭代化：显式帧栈 + 单调 `resolveSet`；`null` / `ambiguous` 严格区分；
  星导出环返回 `null` 并被透明跳过，具名再导出环才是链接期 SyntaxError。
  40 层星链单测保证不随依赖深度增长调用栈。
- 命名空间：`[[Exports]]` 按 UTF-16 码元排序、原型 `null`、不可扩展、`@@toStringTag`
  为 `"Module"`；每次 Get 重新解析绑定，不缓存值。
- 9.1.1.5 间接绑定：每次读取转发到目标模块环境（含 TDZ 判定），赋值 TypeError。
- 求值：DFSIndex / DFSAncestorIndex 处理 SCC；`[[CycleRoot]]`、`[[Async]]`、
  `[[AsyncEvaluation]]`、`[[PendingAsyncDependencies]]`、`[[AsyncParentModules]]`、
  `[[TopLevelCapability]]` 全字段驱动；按 DFSIndex 排序的 ready 队列 +
  `drain_lock` 防重入；fulfil / reject 传播同一错误对象。
- 动态 `import()` 永不同步抛异常；`import.meta` 每模块缓存一次并带 `url` 宿主钩子。
- Link 错误映射 test262 的 `resolution` 阶段，求值错误 `runtime`，解析错误 `parse`。

## 验证资产（单一事实源，禁止手写期望）

- `tools/module/cases.json` → `oracle.mjs` → `gen.py` → `tools/module/verify.py`
- `tools/module/graph_cases.json` → `graph_oracle.mjs` → `gen_graph.py` →
  `graph_verify.py`（负例覆盖与四字段完整性也在这里校验）
- `tools/module/make_graph_cases.py` 是图语料的唯一生成器，`graph_oracle.mjs` 写回
  `expect`，`gen_graph.py` 渲染 MoonBit 测试并盖 corpus digest。
- `src/core/module_graph_wbtest.mbt` 直接断言内部状态机（core 包可见私有符号）。

复现：

```sh
moon check && moon build && moon test
python3 tools/t262/run.py --verify --summary
python3 tools/p2/verify.py
python3 tools/module/verify.py
python3 tools/t262/run.py --report-from-log <moon-test.log> --write-report tools/t262/REPORT.md
```

## 已知边界（诚实清单）

- 仍是 **Source Text Module**：`import defer` / source phase（需 `ModuleRequest.[[Phase]]`）、
  JSON/WASM 模块与 import attributes（需非 SourceTextModule 记录）、CommonJS /
  `node:` / 文件系统（需 FFI）按 `COMPAT.md` 的 NON_GOALS 明确不做。
- 引擎没有栈式协程：`EAwait` 在微任务检查点排空后解包，rejected Promise 会抛出
  reason；TLA 图因此按 ready 队列推进，而不是挂起栈帧。已由 6 个 TLA 图与 Node
  对齐验证。
- Arena 用 `"Symbol(<desc>)"` 字符串表示 Symbol 键：命名空间回答 `@@toStringTag`、
  `Object.prototype.toString` 正确，`[[OwnPropertyKeys]]` 暴露排序后的字符串导出名；
  该键不出现在 `Object.getOwnPropertySymbols`，以免泄漏进 object-rest / for-in。
- test262 数字是**固定快照的 emitted 子集**，不是全量 53,400 声明；89 个残留跳过
  （Unicode 属性表 / 私有字段 82、raw 5、缺失 include 2）由 skip baseline 冻结。

详细限制清单见 `COMPAT.md`，逐目录结果见 `tools/t262/REPORT.md`。
