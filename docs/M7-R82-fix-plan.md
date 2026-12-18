# R82 后续问题分析与修复方案（等待后台验证期间形成）

## 1. R81 set 回退修复的 4 条回落
`set` trap 缺失时，`proxy_set` 把 Receiver 从 target 改回原 proxy 后，
`trap-is-undefined.js` / `trap-is-undefined-no-property.js`（各 default+strict）
回落：属性写在了 proxy 自身而非 target。规范 10.5.9 step 3 是
`target.[[Set]](P, V, Receiver)`，OrdinarySet 最终调用
`Receiver.[[DefineOwnProperty]]`；对 Proxy receiver 该调用投影到
`[[ProxyTarget]]`（defineProperty trap 缺失时）。
**方案**：只在 `set_prop_accessor` 末尾的 `set_value_prop` 处，把 Proxy
receiver 投影到 target（一行条件），不动共享 `set_value_prop`，
因此 `__proto__` setter 的 `setPrototypeOf` trap 观测（set-abrupt 2 条）不变。

## 2. 动态 import 263 族的关键区分（纠正 R82 契约的一处表述）
13.3.10.1 ImportCall：
- steps 2-3 `? Evaluation of AssignmentExpression` / `? GetValue` 是**同步传播**
  abrupt，且必须保留原始抛出的值。`assign-expr-get-value-abrupt-throws.js`
  用 `assert.throws(Test262Error, () => import(obj.err))` 与
  `assert.throws(ReferenceError, () => import(refErr))` 明确断言同步抛。
  当前 `interp.mbt:2012` 把 abrupt 包成 `TypeError: ImportCall specifier
  evaluation failed`，**bug 是替换了原始值，不是"应该 reject"**。
- step 5-6 `ToString(specifier)` 的 abrupt 才走
  `IfAbruptRejectPromise(specifierString, promiseCapability)`。
  当前 `to_string(comp_value(c))` 无 Result 通道，ToString 抛错被吞并回落成
  `Failed to resolve module specifier '[object Object]'`，正是 48 条
  ToString abrupt→reject 用例与"非字面量 specifier"族的失败形态。
**方案（补丁 A）**：`is_abrupt(c) => return c`；ToString 改用
`to_string_checked`，其 `Err(Flow)` 用 `ch27_new_pending_promise` +
`ch27_reject(me_flow_value(f))` 构造 rejected Promise（原始 reason 保真）。
`module_dynamic_import` 已有 `ch27_new_pending_promise`/`ch27_reject` 通道，
`g44/g50/g56` 三个模块图自测的观测形态不变。

## 3. fixture 注册（补丁 C 的低风险部分）
`full_gap.py::relative_specifiers` 正则只匹配 `from`/`import` 两种前缀，
漏掉 `import.source` / `import.defer` 形态。263 族中旧正则命中 172、
扩成 `(?:from|import(?:\.(?:source|defer))?)` 后命中 204（+32）。
**方案**：只改这一个正则；EImportCall 第二参数保留（AST 变更）本轮不动。

## 4. 下轮（风险中，登记不动）
- Proxy apply/construct 44 条：`call_value`（interp.mbt:2555）的 VObj 分支
  与 `is_callable`（descriptor.mbt:42）需同时改，`typeof`、thenable、
  Function.prototype.call 都受影响；R80 报告 P-C 建议与函数对象模型合并评审。
- ShadowRealm 124：`init_runtime` 在 `set_global(...,"Proxy",...)` 同处安装
  构造器，native_dispatch 接 evaluate/importValue；P2 per-realm 内建表侵入式。
- Proxy 残余不变量（defineProperty 32、ownKeys 22、getOwnPropertyDescriptor 20
  等）：descriptor 兼容性 / realm / call-order，需逐条写，无单一开关。

## 5. 验收纪律
- 同一工作树同一时刻只允许一个 emit 写手（R80 并发假绿教训）。
- 收益一律用固定 ID 差集验收；分层单独跑 403 / 263 定向批。
- 长命令一律后台，完成标记 + 每条耗时；命令内不写 sleep/轮询等待。
