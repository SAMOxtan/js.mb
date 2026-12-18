# R82 契约：动态 import 263 条全红族（sec-import-call-runtime-semantics-evaluation）

来源：R81 等待期深度排查（259 个唯一文件逐份精读 + 4 个代表用例调试器实跑）。
报告正文因该轮工具上限未落盘，本文为结论与契约的整理，数字均来自实证。

## 1. 族的形状
263 条 actual 全部 `THROW:Test262Error:runtime`、期望全部 OK（无一条负例）；
259 个唯一文件；255 async、4 default、4 strict。

## 2. 单一根因：同步求值 + 错误通道错配
`module_dynamic_import`（src/core/module_eval.mbt:508）同步完成 link+evaluate，
失败走 `ch27_reject`，而规范要求走 Promise capability（16.2.1.5
FinishDynamicImport / 16.2.1.6 ContinueDynamicImport）。
实证：非字面量 specifier 用例报 `Failed to resolve module specifier '[object Object]'`，
规范要求的是 ToString 抛出的原始值（如 `"custom error"`）——说明 specifier 的
abrupt 没有走 IfAbruptRejectPromise，而是回落成解析错误。
`interp.mbt:2012` 把 specifier 求值 abrupt 转成同步 TypeError，规范要求 reject。

**R79「兄弟 fixture 目录索引」零收益的原因**：`relative_specifiers` 正则漏掉
`import.source` / `import.defer` 形态（33 处 `empty_FIXTURE` 只抓到 2 处），
但即便解析成功，用例仍会在后续 Promise 通道上失败——specifier 解析不是主因。

**次要缺口**：parser 的 `EImportCall(arg)` 只保留第一个参数，import attributes
用例（18 条）无法观测第二参数的求值序列。

## 3. 能力缺口计数（259 唯一文件，可重叠）
await 消费 86、specifier ToString/非 String 82、.then 消费 53、import.source 48、
ToString abrupt→reject 48、全局绑定实时更新 36、实例化阶段异常 32、
Script 目标 18、成员表达式形态 18、thenable 包装 18、ambiguous 16、
循环依赖 16、evaluate 异常 16、import.defer 16、第二参数 16。

## 4. 分层补丁（可独立回滚）
| 补丁 | 内容 | 预期 | 风险 |
| --- | --- | --- | --- |
| A 错误处理通道对齐 | IfAbruptRejectPromise + 消掉 interp.mbt:2012 同步 throw | 48-82 | 低 |
| B 异步化求值 | FinishDynamicImport / ContinueDynamicImport 队列化 | 86-140 | 高 |
| C fixture 正则 + 第二参数 | relative_specifiers 扩到 import.source/defer；EImportCall 保留第二参数 | 30-50 | 低 |

## 5. 回归风险
现有 wbtest 中 `g44_dynamic_import`、`g50_dynamic_import_failure` 依赖当前
同步求值路径的观测形态；`g56_dynamic_import_same_ns` 依赖 namespace 缓存语义。
异步化会改变这些用例的时序观测，需同步更新期望（不得改 test262 文件）。

## 6. 纪律
分层收益为推断值、未经补丁实测；落地时每层单独跑 263 条定向批，
用固定 ID 差集验收，禁止用「id 不在日志」代替「case 执行且通过」。
