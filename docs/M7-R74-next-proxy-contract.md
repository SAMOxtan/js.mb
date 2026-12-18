# R74 下一轮巨量突破契约：Proxy handler/trap 门面

来源：只读深度研究（R74_proxy_contract），本轮不落地、不计收益。

## 选型
候选按「失败率×规模×可归因性」排序，**Proxy 是唯一同时具备高红率、
足够规模与单一归因的主族**：feature 口径 924 条中 728 红（78.79%），
目录口径 607 条中 451 红（74.30%）。class 881/611 与 Array/prototype
478 虽大，但根因分散在多个抽象操作；dynamic-import 430 强依赖 module
前置。预测 P1+P2 转绿 250–430 条（中值约 330），**预测非承诺**。

## 单一根因
`src/core/proxy.mbt:46-59` 的 `proxy_trap` 把四类情况统一降级为
`None`（回退 target 行为）：
1. revoked proxy（`_proxy_handler` 为 null）→ 规范应抛 TypeError；
2. `get_prop_accessor` 的 abrupt（getter 抛错）→ 规范应传播；
3. trap 取值非 undefined/null 且不可调用 → 规范应抛 TypeError；
4. trap 缺失 / undefined / null → 才允许回退 target。

且 `proxy_own_keys` 等分发点用 `Err(_) => []` 吞掉 trap 调用的 abrupt，
`get_prop_accessor` 通道已在 R72 统一，正好使 P1 可安全落地。

## 执行序
- **P1**：`proxy_trap` 改成 `Result[Value?, Flow]`，携带 revoked /
  abrupt / non-callable 三类异常；先修门面与异常传播。
- **P2**：收敛 `proxy_own_keys` 及全部分发点到新门面，不再吞 Err。
- 验收：16 个精确 id（报告内），≥8 个带 [default]/[strict]；
  禁改 observable Get 顺序、不碰 test/harness；独立回滚条件为
  `null-handler` 与 `trap-is-not-callable` 族任一变红、
  或全域对拍出现真实新增回归。
- **必须留红**：R71 Temporal 轴内核、tzdb、module/dynamic-import、
  ShadowRealm 前置族。

## 状态
R73 正式 CI `50190236307` 验收中；本报告为下轮计划，未修改任何代码。
