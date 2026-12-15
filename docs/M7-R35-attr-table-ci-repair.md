# R35 — CI 复发清零与声明表口径修正

## 现象

R34 的 CI `49453892993` = 66,449 / 89,403（74.33%），
`close_issue.py` 给 533 转绿 / **68 新失败**。
68 条全部是 `THROW:Test262Error:runtime`，集中在
`Array.isArray/15.4.3.2-0-2.js`、`String.prototype.concat/S15.5.4.6_A11.js`
这类 Sputnik 老用例与 `Reflect.setPrototypeOf` / `Proxy/setPrototypeOf`。

## 根因（两处，都属 Step 2 ① 最高优先级复发）

1. **声明表把「无 length 夹具」当成 0**：
   `emit_intrinsic_attrs.py` 生成行时，若某个 dispatch 只有 `name.js`
   夹具而没有 `length.js` 夹具，把 `length` 缺省写成 `0.0`，
   于是 `Array.isArray`（应 1）、`String.prototype.concat`（应 1）等
   被新表覆盖成 0，破坏了原先正确的回退值。另有
   `DataView.prototype.getInt16/length.js` 使用
   `verifyPrimordialProperty` 而非 `verifyProperty`，派生脚本未识别，
   同样落到错误的缺省。
   修法：行的 `length` 改为 `Double?`，只有官方夹具明确给出值时才
   覆盖 `builtin_length_of` 的条款派生回退；673 条声明中 617 条有
   明确 length 值。
2. **`Reflect.setPrototypeOf` 安装后暴露 Proxy trap 缺口**：
   此前该方法未安装，`not_impl` 恰好抛 TypeError，
   于是 4 条 `Reflect/setPrototypeOf` 与 4 条
   `Proxy/setPrototypeOf` 用例是「假通过」。安装真实实现后，
   `spec_set_prototype_of` 直接改 proxy 对象自身原型，违反
   10.5.6.1 [[SetPrototypeOf]] 与不变式检查。
   修法：在 `proxy.mbt` 实现 10.5.6.1 完整算法
   （GetMethod → Call trap → ToBoolean → extensibleTarget →
   SameValue(V, targetProto) 不变式）；`call_reflect` 与
   `ch20_fundamental` 的 Object.setPrototypeOf 都按
   `VObj(id)` 的 `kind == "Proxy"` 路由到它；
   28.1.9 / 20.1.2.22 的 proto 类型检查按条款前置。

两处都是「安装/覆盖一层时没处理与其相邻层的契约」，
不是新的功能缺失；按章程复发优先、不登记新 ID。

## 本地验证

`moon fmt/check` 0 warning、`moon test` 2842/2842、
三道门禁全绿、neg-watch 真实新增假拒 0；
68 条复发定向批 **756/756 全绿**；
2,343 条综合定向批相对 R33 基线预测 **559 转绿**。
未改测试文件、harness、420 s 超时、排除项与分母。

## 方法论补强

新增一条机械约束：**从官方夹具派生声明数据时，缺失字段必须是
`None` 而非 0 / "" 等合法值**，否则「回退路径」会被静默覆盖。
这一类错误不会在 `moon check` 暴露，只能靠
「红 ∪ 已绿邻域」的合并定向批发现——本轮 68 条正是靠把
上一轮 CI 的新失败集合回灌进本地定向集才定位到的。
