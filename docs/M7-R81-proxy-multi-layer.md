# R81：Proxy 同根因五层落地（放量 + 加速实测）

## 起点
R80 终局 CI `50236561637` = **85.45%（76,394/89,403）**，13,009 红；
相对 `50234344678` 37 转绿 / 0 新红，其中 19 条来自 R80 的 Reflect 边界层。
`R80_report_A_proxy.md` 给出 403 条目录口径红例，10 条内部方法零分发。

## 同批落地 5 层（每层单独跑 403 条定向批，逐层对拍）
| 层 | 修改点 | 规范 | 定向转绿 | 新红 |
| --- | --- | --- | --- | --- |
| 1 Object.* 边界 5 trap | 新增 `proxy_object.mbt::proxy_object_dispatch`，接 `call_object_method` | 10.5.1/3/4/5/6 | **103** | 0 |
| 2 `in` 操作符 has trap | `proxy_has` 替换 `interp.mbt` EBinary "in" 的 `has_prop` | 10.5.7 | **20** | 0 |
| 3 ownKeys trap | `proxy_object_own_keys_dispatch`，接 `call_object_method` | 10.5.11 | **16** | 0 |
| 4 delete 操作符 | `proxy_delete` 替换 `delete_ref` 的 `spec_delete_prop` | 10.5.10 | **14** | 0 |
| 5 赋值 set trap | `proxy_set` 替换 `put_value` 的 `set_prop_accessor` | 10.5.9 | **20** | 0 |

**403 条定向批：403 红 → 230 红，173 转绿 / 0 新红。**
每层独立提交/回滚粒度清晰；所有新分发都只在已存在的 `Result[..., Flow]`
边界接线（call_object_method / eval_expr / delete_ref / put_value），
**没有改动任何 Bool/Value 热路径函数签名**——这正是 R81 契约里
「Proxy 热路径 Result 化」的替代实现：用现成的 Result 边界绕开侵入式改造。

## 加速实测
- `max_parallel` 20 → 40：CI 墙钟 **891.7 s → 733.0 s**，
  **100.3 → 122.0 cases/s（+21.6%）**，249/249 batches、完整性门 0 排除。
- leverage_cache / meta_cache / fast_stats 保持 0.1-1.3 s；CI N=1 编译减半。
- 纪律：同一工作树同一时刻只允许一个 emit 写手（R80 并发假绿教训）；
  收益一律用固定 ID 差集验收。

## 残余 230 条（可归因，留给下一轮）
defineProperty 32、construct 24、ownKeys 22、apply 20、
getOwnPropertyDescriptor 20、has 19、set 18、setPrototypeOf 16、
getPrototypeOf 12、get 12、deleteProperty 9、isExtensible 6、
preventExtensions 5、revocable 5，另 8 条分散。
主体是 **10.5.x 不变量细节**（descriptor 兼容性、realm、call-order）
与 **apply/construct 44 条**（需动 `is_callable` / typeof 语义，风险中）。

## 等待期深度研究
`sec-import-call-runtime-semantics-evaluation` 263 条全红族完成逐份精读
（259 唯一文件）+ 4 个调试器代表用例，结论与分层契约见
`docs/M7-R82-dynamic-import-contract.md`：根因是同步求值 + 错误通道错配，
不是 specifier 解析（这解释了 R79 兄弟 fixture 索引零收益）。

## 下轮清单
1. Proxy 残余不变量 + apply/construct（230）
2. 动态 import 263（R82 契约 A/B/C 三层）
3. ShadowRealm 124（P1 壳 + evaluate）
4. AnnexB 225 / for-in-of 222 / I-002 轴内核 2134
