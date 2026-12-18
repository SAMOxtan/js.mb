# R74：长命令放后台、等待期分析、命令回来后一起修复四个杠杆

## 一、长命令期间的问题分析（无 sleep）

后台跑 4 片全域对拍 + 744 条 Proxy 定向批（长命令），等待期做：
1. **features × 目录 × 可归因性排序**：Proxy 728/924 = 78.79% 红为唯一高红率、
   足够规模、单一归因的主族；Array/prototype 476 条 93.5% 同类 THROW。
2. **只读深度研究**：Array/prototype 六族聚类（F1 length 写回与不变量 92、
   F2 species/ctor 56、F3 Proxy/exotic receiver 32、F4 RAB/TA 70、
   F5 observable Get/HasProperty 114、F6 SortCompare 44），定位
   `ch20_define_prop` 缺 Array `[[DefineOwnProperty]]`/ArraySetLength 通道，
   `array_like_species_create` 的 IsArray 判定缺 Proxy 透传。
3. **薄层普查**：全库 `Proxy.revocable` 只有 `intrinsic_attrs.mbt` 一行属性登记，
   没有安装、没有 dispatch；116 条红例（59 文件）直接调用它，全部
   "undefined is not a function"。这是「功能接口缺失」而非算法偏差。
4. **完整 harness 单用例调试器**：`null-handler.js` 修前报
   `TypeError: undefined is not a function`；`15.2.3.6-4-168.js` 修前
   "Expected a TypeError to be thrown but no exception was thrown at all"。
5. **四补丁叠加演练**：小副本 `moon check` 0 error / 0 warning，
   锚点静态核对全部通过。

## 二、命令回来后一起修复的四个杠杆

| 杠杆 | 文件 | 规范前提 |
| --- | --- | --- |
| P1 Proxy handler/trap 门面 | `proxy.mbt`、`interp.mbt` | 10.5.5.1 GetMethod：revoked / abrupt / non-callable 三类异常必须传播，只有 undefined/null/缺失陷阱回退 target |
| P2 Array length 异质定义 | `ch20_fundamental.mbt` | 10.4.2.1/10.4.2.2：length 非枚举非配置，值走 ArraySetLength，收缩不得删除不可配置元素 |
| P3 Proxy.revocable 薄层 | `builtins.mbt`、`proxy.mbt`、`native_dispatch.mbt` | 28.2.2.1.1 / 10.5.16：安装静态方法 + revocation record 闭包函数 |
| P4 IsArray Proxy 透传 | `builtins.mbt`、`array_like_generic.mbt` | 7.2.2 / 7.3.22：IsArray 递归查看 [[ProxyTarget]] |

**为什么不单独落 P1**：后台 744 条 Proxy 定向批证明门面单独只有
**4 转绿 / 0 转红**——revocable 缺失使门面语义没有可作用的对象。
四补丁一起应用才是「一起修复」的价值所在。

被废弃的 Await v1（R73）与本次 `ch27_is_object(o.props["_proxy_handler"])`
的 revoked 判定边界都已记录；不新增 observable Get、不碰 test/harness。

## 三、验证

四补丁叠加后 9,152 条固定全域对拍（`R74_global_fails.txt`）：
**170 条全域抽样转绿 / 0 全域转红 / 0 相对 CI 真实新增回归**，
抽样转绿 937/4000、绿灯变红 0。四补丁小副本与主仓库
`moon fmt --check` / `moon check` 均 0 error / 0 warning。
完整 harness 单用例调试器：`Proxy.revocable({},{}).revoke()` 后
`proxy.x` 正确抛 TypeError；`15.2.3.6-4-168.js`、
`15.2.3.6-4-168` 的 non-configurable 元素收缩冲突不再"该报未报"；
`Array.isArray(new Proxy([],{}))` 透传为真。
注意：固定全域对拍抽样只覆盖 1,674 条目标集的一部分，
收益以正式 CI 固定 ID 差集为准；对拍只证明零回归。

## 四、下轮候选（等待期登记，未落地）

- class 派生类 `super-must-be-called` 34 条：未初始化 `this` 未抛
  ReferenceError（`this` TDZ 检查缺失），单一根因、可整层落地。
- `regular-subclassing` 26 条、`dflt-params-ref-self` 14×2 条。
- 必须留红：R71 Temporal 轴内核 / tzdb / module 前置 / RAB length-tracking /
  SortCompare 重写 / Symbol.unscopables。

如实说明：预测不是承诺，收益以固定 ID 前后差集为准。
不缩集、不 xfail、不改 harness、分母 89403 不变。
