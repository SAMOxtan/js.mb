# R75：命令回来后一起修复的两个新杠杆（等待期分析产物）

## 等待期分析（长命令 = R74 正式 CI `50199251718` 在后台）
1. 重算 `features` 近全红族，发现五个「功能接口缺失」大族：
   ShadowRealm 124/124=100%、iterator-chunking 146/164=89%、
   Array.fromAsync 90/100=90%、Symbol.matchAll 104/126=82.5%、
   await-dictionary(Promise.allKeyed/allSettledKeyed) 94/122=77%。
2. 定位 `ch29_es2026.mbt`：34 个 ES2025/26 接口已由登记表安装，
   但 `ch29_dispatch` 对 `Promise.allKeyed` / `allSettledKeyed` /
   `Array.fromAsync` 等没有算法分支，统一走 `not_impl`。
3. 定位 `construct` / `construct_newtarget`：派生类构造体返回
   undefined 时直接 `derived_bound_this` 回退，从未做
   GetThisBinding 的 uninitialized 检查（9.1.1.3.4），
   34 个 `super-must-be-called.js` 生成用例「该抛 ReferenceError 未抛」。
4. 两补丁在小副本叠加演练：`moon check` 0 error / 0 warning，
   完整 harness 调试器 5 个代表用例全部转绿。

## 一起修复
- **P1 派生类 this 初始化**（`interp.mbt`）：新增
  `derived_this_uninit`，在两处 `[[Construct]]` 回退前检查，
  uninitialized 则抛 ReferenceError；隐式 super 会把标志置 false。
- **P2 allKeyed 接口层**（`ch29_es2026.mbt` + `ch27_control.mbt`）：
  复用 `ch27_new_promise_capability` / `ch27_make_step_fn` /
  `ch27_cap_direct`，实现 keyed 版组合器：own enumerable keys
  （含 symbol、`ch20_own_keys` 覆盖函数对象）、null-prototype 结果、
  allKeyed 首个拒绝即 reject、allSettledKeyed 记录
  {status,value|reason}。

## R74 正式账
`50199251718` = 84.42%（75,471/89,403），186 转绿 / 0 新红
（I-007 112、I-010 50、I-016 24），19 个静态 ID `new` 全 0。
低于 R74 契约预测的 250–430，如实记录：门面单独只有 4 转绿，
收益主要来自 revocable 薄层与 IsArray 透传，Proxy 陷阱异常
传播类用例仍有其它前置依赖。

如实说明：预测不是承诺；不缩集、不 xfail、不改 harness、分母 89403 不变。
