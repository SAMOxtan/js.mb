# R83 下一批契约：Proxy 链（target-is-proxy）77 条

## 形状
R82 定向批残余 234 条中，77 条文件名含 `target-is-proxy` /
`target-is-revoked`，均匀分布在 13 个 trap 族（每族 4-6 条）：
has / apply / getOwnPropertyDescriptor / defineProperty /
getPrototypeOf / get / set / deleteProperty / setPrototypeOf /
construct / preventExtensions / isExtensible / ownKeys 等。

## 单一根因（两层）
1. **trap 查找不穿透链**：`proxy_trap(rt, id, name)` 只查最外层 handler；
   10.5.x 规定 trap 缺失时执行 `target.[[X]]`，而 target 本身是 Proxy，
   应递归调用内层 Proxy 的内部方法（可能命中内层 trap）。
2. **普通路径落点错**：各 `Ok(None)` 回退把最外层 Proxy 本身（或
   `proxy_target` 一层）交给 `ch20_own_desc` / `spec_is_extensible` /
   `has_prop` 等普通投影，读的是 Proxy arena 的近乎空的 props，
   不是最内层非 Proxy target 的属性表。

## 补丁草案（可独立回滚）
- `proxy_trap` 增加 `proxy_chain_trap(rt, id, name)`：沿 `_proxy_target`
  链找第一个有可调用 trap 的 Proxy，返回 `(owner_id, trap)`；revoked 判定
  逐层生效（10.5.16 ValidateNonRevokedProxy）。
- 各 Result 边界分发器（proxy_object_dispatch / proxy_reflect_dispatch /
  proxy_has / proxy_delete / proxy_set / proxy_set_prototype_of）的
  `Ok(None)` 分支改用 `proxy_chain_target(rt,id)`（最内层非 Proxy target）
  作为普通算法落点，并先尝试 `proxy_chain_trap`。
- 验收：403 定向批成批转绿、0 新红；全域对拍 0 真实新增回归。

## 风险
链穿透改变 `is_array`/`own_keys`（value.mbt:1140）等现有 Proxy 解包行为；
`_proxy_target` 在 revoke 后被置 null，链遍历必须在 revoked 处终止。
先做只读验证再改，避免重演 R80 并发假绿。

## 其余残余（不动）
- apply/construct 44 条：需改 `call_value` VObj 分支与 `is_callable`。
- defineProperty 32 条：22 targetdesc、14 not-configurable、12 realm、
  12 extensible，属 10.5.6 descriptor 兼容性，逐条写。
- get 12 条：10.5.8 不变量（SameValue / accessor-get-undefined）。
