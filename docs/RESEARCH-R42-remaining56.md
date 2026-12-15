# R42 剩余 56 条红项：根因收敛、Wrapper 契约与条款级修复边界

## 结论摘要

56 条红项不是 56 个缺陷，也不是上轮假设的“harness `assert._toString` / `assert.compareArray` / 内建 `ToString` 在 Proxy 上额外读取”所致。56 = 28 个唯一文件 × `default`/`strict`，可收敛到四个单一抽象操作层：A) `%WrapForValidIteratorPrototype%` 被错误实现成带 phase、结果重建和校验的 Iterator Helper 状态机（16 条）；B) `Iterator.zipKeyed` 把规范要求逐个 key 交错执行的 `GetOwnProperty→Get→GetIteratorFlattenable` 提前批量化（18 条）；C) `Iterator.zip(..., {mode:"longest", padding})` 在构造期 eager 消费 padding（2 条）；D) zip 其余生命周期/结果契约（20 条，其中多数是同一 `st_zip_step` 状态机与关闭规则的不同观测面）。真实消息证明：Proxy 的 `Symbol.toPrimitive/valueOf/toString/Symbol.toStringTag` 三元组只出现在 `compareArray` 失败文本格式化阶段，而 zipKeyed trap 顺序失败中完全没有该三元组；因此它是**失败消息的二次噪声，不是被测试断言的迭代读取**。最小修复应集中在 `ch27_iterator_static.mbt` 的 `st_from/st_wrap_next/st_wrap_return`、`st_zip_keyed_values/st_zip`、`st_padding_list/st_zip` 与 helper 原型注册，不应修改 harness、测试、ToString 或通用 `iter_step/iter_close`。[1][2]

## 一、复算口径与事实基线

红清单 `/data/workspace/r15_ids/r41/red_ij2.json` 是 56 个字符串 ID；拆分后唯一测试文件恰好 28 个，每个均出现 `default` 与 `strict` 两条，因此“验收条数”在本报告中统一按 CI 变体计数，即“文件数 × 2”。目录分布为：`Iterator/from` 8 个文件/16 条，`Iterator/zip` 9 个文件/18 条，`Iterator/zipKeyed` 9 个文件/18 条，`Iterator/concat` 1 个文件/2 条；但按**根因抽象层**归并时，`padding-iteration.js` 的 2 条应独立成 C 族，其余 zip 16 条归入 D 族，concat 的 2 条是 helper 原型身份问题，可作为 D 族的原型注册验收项，而不引入新的抽象层。

![56 条红项的族别结构](/data/workspace/dr:tmp-r42/fig_1_families.png)

*图 1：56 条红项严格由 28 个文件的 default/strict 变体组成；按根因可压缩为 A–E 五个实现面，其中 E 仅是 D 的原型身份子项。数据来源：`red_ij2.json`。*

可下载复算表：[族别统计 CSV](/data/workspace/dr:tmp-r42/data_family_counts.csv)。本次 `tools/t262/triage.py --messages --manifest ... --out ...` 已执行，进程输出 `built 56 cases`、`batch 0: 0/56 lines rc=127`，产物为零字节；这说明探针依赖的外部测试运行入口在当前只读环境中不可用（exit 127），并不代表 56 条通过。因此消息证据以既有 `/data/workspace/r15_ids/r41/focus_msg.txt` 为准：它覆盖 12 个唯一文件、24 个 CI 变体。其余 32 条的消息未取得，本报告不编造；不过这 32 条与已取得消息的 28 个文件同路径成对出现，根因归类由官方源码中的确定性断言补足。

![已取得真实消息的类型分布](/data/workspace/dr:tmp-r42/fig_2_messages.png)

*图 2：已有 24 个变体消息中，10 条直接指向 wrapper receiver/委托失败；Proxy 三元组出现在 compareArray 文本，而不是 zipKeyed trap 断言。数据来源：`focus_msg.txt`（仅覆盖 24/56）。*

**“本地/CI 一致”意味着这是语义缺失，而不是环境抖动。** 上轮 R41 注释称 wrapper “返回对象，其 next 读取捕获的 NextMethod，return 原样转发”，但实际代码没有建立独立的 wrapper 对象与 `[[Iterated]]` 记录，而是复用 `st_new(rt,"wrap")`，写入 `_skind/_phase/_iters` 等 helper 私有槽，并把原型临时改成一个每次新建的 `WrapForValidIteratorPrototype`。这与规范中的普通对象 + `[[Iterated]]` Iterator Record 不是同一抽象。

## 二、Proxy 读取假设的证伪：三元组是格式化噪声

上轮假设需要解释 `focus_msg.txt` CASE 0/2 的序列：

```text
iterables::Symbol(Symbol.iterator),
iterables::Symbol(toPrimitive), iterables::valueOf,
iterables::toString, iterables::Symbol(toStringTag), ...
iterables::next, call next
```

这个假设**部分正确但归因错误**。Test262 harness 的 `assert._toString` 在对象无法 identity-free 格式化时会执行 `String(value)`；失败后 `compareArray` 再将实际/期望数组转成消息。官方 harness 明确给出这条路径：

```js
function formatSimpleValue(value) {
  var basic = formatIdentityFreeValue(value);
  if (basic) return basic;
  try { return String(value); }
  catch (err) {
    if (err.name === 'TypeError') {
      return Object.prototype.toString.call(value);
    }
    throw err;
  }
}
```

因此，一旦 compareArray 已失败，消息构造本身会对失败上下文中的对象执行 `String(value)`；若对象或相关值是 Proxy，就会触发 `@@toPrimitive → valueOf → toString`，而 `Object.prototype.toString` 又读取 `@@toStringTag`，形成可见三元组。它不是 zip 在每次 step 前多做的规范操作。

**决定性的反证来自 zipKeyed 的 trap 顺序断言。** `zipKeyed/iterables-iteration.js` 的 Proxy 只记录 `ownKeys/getOwnPropertyDescriptor/get`，期望序列是：

```text
[[OwnPropertyKeys]]
[[GetOwnProperty]](a), [[Get]](a),
  first::[[Get]](@@iterator), first::[[Get]](next)
[[GetOwnProperty]](b), [[Get]](b),
  second::[[Get]](@@iterator)
...
```

真实消息 CASE 1/3 的 Actual 序列是：

```text
[[OwnPropertyKeys]],
[[GetOwnProperty]](a), [[Get]](a),
[[GetOwnProperty]](b), [[Get]](b),
[[GetOwnProperty]](c), [[Get]](c),
first::[[Get]](@@iterator), first::[[Get]](next),
second::[[Get]](@@iterator),
third::[[Get]](@@iterator), third::[[Get]](next)
```

这里完全没有 `toPrimitive/valueOf/toString/toStringTag`。这说明：第一，Proxy 三元组不是所有红项的共同根因；第二，zipKeyed 的真实错误是 **eager 批量化**——先把 a/b/c 全部 `GetOwnProperty+Get`，再统一打开 iterator，而规范要求每个 key 完成“描述符检查→Get→GetIteratorFlattenable”后才进入下一 key。消息是 compareArray 直接比较 trap 日志产生的，无需格式化 Proxy 值。

本地 `to_string()` 也不支持“引擎 ToString 自己多读”的说法。`src/core/value.mbt:1235` 的普通对象分支只读取包装对象的内建 data slot，或按 Array/Error 等内建形状生成字符串，不走用户 `@@toPrimitive`；`ch20_to_string_tag()` 则在 `Object.prototype.toString` 时读取一次 `Symbol.toStringTag`。也就是说，若宿主自己在迭代热路径调用这些函数，应能在 zipKeyed trap-only 用例中看到，但没有看到。assert/compareArray 无需修改；修改它们只会掩盖消息，不能改变任何测试判定。

## 三、A 族：Wrapper 不是 Iterator Helper

### 3.1 正确 Realm 级契约

`Iterator.from(O)` 的条款顺序是：令 `iteratorRecord` 为 `? GetIteratorFlattenable(O, iterate-string-primitives)`；若 `OrdinaryHasInstance(%Iterator%, iteratorRecord.[[Iterator]])` 为 true，原样返回该对象；否则以 `%WrapForValidIteratorPrototype%` 为原型创建普通对象，添加 `[[Iterated]]` 私有槽并设为该 record，返回包装对象。这里“valid iterator”的判定不是“有 next 方法”，而是原型链上能找到 `%Iterator.prototype%`。

Realm 级对象图必须稳定为：

```text
%WrapForValidIteratorPrototype%
  [[Prototype]] = %Iterator.prototype%
  own next       = WrapForValidIteratorPrototype.next
  own return     = WrapForValidIteratorPrototype.return
  （无自己的 @@toStringTag；从 %Iterator.prototype% 继承 "Iterator"）

wrapper instance
  [[Prototype]] = %WrapForValidIteratorPrototype%
  [[Iterated]]   = Iterator Record { [[Iterator]], [[NextMethod]] }
```

`SubIterator extends Iterator` 时，`SubIterator.from(iter)` 仍必须返回以 **同一个** `%WrapForValidIteratorPrototype%` 为原型的对象，不能按 constructor 另建子类原型。`GeneratorPrototype` 特例来自 `OrdinaryHasInstance`：generator object 的原型链含 `%Iterator.prototype%`，所以 `Iterator.from(g()) === g()`，原样返回，不包装、不读取其 `next`，也不调用 `return`。`return` 的正确语义是对 `[[Iterated]].[[Iterator]]` 执行一次 `GetMethod(iterator,"return")`；若 undefined，返回 `CreateIterResultObject(undefined,true)`；否则 `? Call(returnMethod, iterator)`，调用结果**原样返回**，不检查对象形状、不重建 done/value。`next` 则是 `? Call(record.[[NextMethod]], record.[[Iterator]])`，结果同样原样返回，不读取 done、不检查对象。

### 3.2 当前实现的精确偏差链

`st_from()` 在 `src/core/ch27_iterator_static.mbt:846` 先 `st_flatten`，再 `st_has_iterator_proto`；前半正确。问题从 854 行开始：

1. `st_new(rt,"wrap")` 创建的是 helper 形状，写入 `_skind="wrap"`、`_phase=0`、`_iters` 等（26–45 行），而不是只创建带 `[[Iterated]]` 的普通对象。
2. 859–864 行每次调用 `new_obj("WrapForValidIteratorPrototype", proto_of(rt,"Iterator"))`，再把 helper 原型改指过去；这没有 Realm intrinsic 单例语义，也使 `SubIterator.from` 的原型身份不可靠。
3. wrapper 实际方法走 `ch27_static_next` 的 helper 分发。`st_wrap_next`（869–903）检查 phase，调用 `iter_record_next`，随后要求 result 是 Object、读取 `done`、把它重建为 `helper_result`。规范四步中没有任何这些操作。
4. `st_wrap_return`（907–932）要求 result 是 Object 并强制 phase=3；规范要求原样返回结果，也没有“完成态后固定返回 {undefined,true}”的缓存语义。
5. `iter_record_next` 的全局/Realm 缓存在 wrapper 场景下还造成“只 Get 一次”的实现方式依赖 helper record；这恰好与 `get-next-method-only-once` 的表面期望接近，但对象模型和 receiver 已错，真实消息为 `TypeError: next called on incompatible receiver`。

这解释了 A 族十条已取得消息：`result-proto.js` 与 return 三例为 `undefined is not a function`（原型/方法分派未建立）；`get-next-method-only-once`、`supports-iterator`、`iterable-to-iterator-fallback` 为 receiver 不兼容；`supports-iterable` 把 `new String('str')` 当成字符串字符迭代，得到 `[`,`o`,`b`,`j`,...，说明 primitive string 分支或 String wrapper 分支未满足 GetIteratorFlattenable 的“先 GetMethod 再按原 receiver 调用”的语义；`iterable-primitives` 得到 `undefined` 而期望 `"string"`，也是同一 primitive receiver/this 绑定问题。

### 3.3 A 族修复契约

新增（或等价建立）Realm intrinsic `%WrapForValidIteratorPrototype%`：进程/Realm 内懒创建一次，`[[Prototype]]=%Iterator.prototype%`，own `next/return` 为两个专用 native。wrapper 实例改为普通对象，只持有 `[[Iterated]]`；`_skind="wrap"` 不应再参与 `ch27_static_next/return` 的 helper 状态机。可保留现有 hidden-slot 存储机制，但必须让 wrapper 与 helper 在对象 kind 或 `[[Iterated]]` 槽上可区分。

| 函数 | 必须改成 | 不可变化的调用点 |
|---|---|---|
| `st_from` | GetIteratorFlattenable → OrdinaryHasInstance 原样返回 → 创建普通 wrapper | `iter_get/st_flatten` 的规范顺序；不得改变 zip/concat |
| `WrapForValidIteratorPrototype.next` | `Call(record.[[NextMethod]], record.[[Iterator]])`，原样返回 | 不得读取 done/value，不得校验对象 |
| `WrapForValidIteratorPrototype.return` | `GetMethod(inner,"return")`；undefined→`{value:undefined,done:true}`；否则 Call 并原样返回 | 不得缓存 phase，不得校验 result 对象 |
| Realm 原型注册 | 每 Realm 一个 wrapProto；proto=`Iterator.prototype` | 不得给 wrapProto 增加 own `@@toStringTag` |

零回归红线：generator 必须原样返回；`SubIterator.from` 仍用同一 intrinsic wrapProto；`Iterator.from([...]).map/...` 的行为只依赖 wrapper.next 的透明委托；`IteratorClose` 的 return 读取与调用规则继续由通用 `iter_close` 负责。A 族验收 **16 条（8 文件 ×2）**。

## 四、B 族：zipKeyed 必须逐 key 交错，不能预先物化

规范对 `Iterator.zipKeyed` 的 `iterables` 处理是单次 `[[OwnPropertyKeys]]` 后，对每个 key 依次执行：`[[GetOwnProperty]](key)` → 检查 enumerable → `Get(iterables,key)` → 若非 undefined，追加 key → `GetIteratorFlattenable(value, reject-strings)` → 追加 record。下一 key 的操作必须等上一 key 的 record 已建立。这既保证 Proxy trap 交错，也保证前面已开启的 iterator 在后面 getter 抛错时能按逆序关闭。

当前 `st_zip_keyed_values()`（424–453 行）先遍历全部 key，收集 `(key,value)`；`st_zip()` 在 569–587 行再统一对每个 value 调 `st_flatten`。真实消息准确显示实际顺序为全部 `GetOwnProperty/Get` 后才开始各 iterator 的 `@@iterator/next`。这还会破坏 abrupt completion：`get-abrupt-completion` 期望第三项 getter 抛错时关闭已开启的第二、第一项；`get-own-property-abrupt-completion` 期望 descriptor trap 抛错时关闭前项；`inherited` 期望继承 accessor 完全不被读取；`symbol-key` 期望 symbol  key 保留并在结果对象中以正确 own-key 顺序写回。

最小修复不是新增“Proxy 特判”，而是删除 `st_zip_keyed_values` 的批量返回结构，把它改为消费者式一步回调，或直接在 `st_zip` 的 keyed 分支按规范单步循环：每次只处理一个 key，失败立即进入现有 `failure` 关闭路径。关闭顺序必须复用 `st_close_all` 的逆序逻辑；不可为了兼容旧实现先收集 pairs。普通对象的 own-key 枚举、enumerability、symbol key、undefined 跳过语义全部保持不变。

验收 **18 条（9 文件 ×2）**。零回归红线：zip（非 keyed）仍走 `GetIterator(iterables)` 并逐个 step；padding 逻辑不得因重构改变；zipKeyed 结果对象仍为 null-prototype、按 keys 顺序 `CreateDataPropertyOrThrow`。

## 五、C/D 族：padding 与 zip 生命周期必须延迟且按 completion 关闭

### 5.1 C 族：padding 不能在构造期消耗

`padding-iteration.js` 要求 padding iterator 只在需要填充时按 `GetIterator` → 最多 `iterCount` 次 `IteratorStepValue` → `IteratorClose` 的顺序运行；Proxy get 日志必须严格是 `@@iterator`、一次 `next` 捕获、每次调用 `next`，最后才 `return`。当前 `st_padding_list()`（459–517 行）在 `st_zip()` 构造阶段立即消费最多 count 次，并额外 step 一次检查耗尽。这导致生命周期过早、调用次数错误；`padding-iteration.js` 两条真实消息是“期望 TypeError 但没有抛出”，其余 abrupt-completion 用例则证明错误 completion 与关闭顺序会被 eager 实现污染。

修复契约：padding 不在 `st_zip` 中展开为纯值列表。保存 padding 规范值及其“尚未打开”状态；在 `st_zip_step` 首次需要某列填充值时才 `GetIterator`，之后每次需要该列时 step；padding 耗尽即 `usingIterator=false`，后续填 undefined；正常结束后 close padding。若打开、step、close 任一步 abrupt，则先按规范把已完成 padding record 纳入 `IteratorCloseAll`，再传播 completion。现有 `st_padding_list` 只可作为非 iterator padding 的普通值填充辅助，不能承担 iterable padding 生命周期。验收 C 族 **2 条**。

### 5.2 D 族：zip 的状态机观测面与结果原型

D 族不是新增“zip 大重构”，而是同一 `st_zip_step` 对规范 closure 的观测语义不完整：strict 模式在一方提前 done 时必须验证其余仍-open iterator 是否也 done；长度不一致才关闭并抛 TypeError；全部一致 done 时不得调用 return。当前代码在 722–769 行已接近，但使用缓存 flags 与 helper phase，且在 abrupt/stepValue 边界有额外读取或错误关闭面。`iterables-iteration.js` 的 Proxy 日志还证明 zip 的 input iterable 读取顺序本身基本正确，异常只来自格式化噪声；真正需修的是 padding、strict close、abrupt close 与 helper identity。

`Iterator.zip([])` 与 `Iterator.zipKeyed({})` 必须返回对象，其原型是每 Realm 的 `%IteratorHelperPrototype%`，该原型的 `[[Prototype]]` 为 `%Iterator.prototype%`，own `next/return` 方法身份稳定，`@@toStringTag` 为 `"Iterator Helper"`。当前 `st_helper_proto()` 的原型结构方向正确，但 `st_new()` 还添加大量 own enumerable-like 状态槽，并用 own `next/return` 的 native 路由；若 `concat/result-is-iterator-helper` 仅检查 `getPrototypeOf/next/return/toStringTag`，可通过，但 wrapper 复用导致 from 族失败。修复 A 族时必须保证 concat/zip/zipKeyed 仍取得同一 helper prototype，不能把 wrapProto 与 helperProto 合并。

D 族验收按剩余 **20 条**计：zip 非 padding 18 条 + concat 2 条。若把 concat 仅视为原型注册回归，则其核心实现验收可在 2 条内完成；严格模式、step/close abrupt 共 16 条覆盖 `st_zip_step` 的 completion 分支。

## 六、推荐实施顺序与回归红线

**第一刀只碰 wrapper 对象模型。** 在 `ch27_iterator_static.mbt` 中把 wrap 从 `st_new` 状态机拆出，建立 Realm 级 wrapProto 与 `[[Iterated]]`；随后运行 A 族 16 条。此改动不应触碰 `iter_step/iter_close`，以免波及其他 75,791 条已通过基线。

**第二刀删除 zipKeyed 的 pair 物化。** 将 `st_zip_keyed_values` 改成逐 key 驱动；用现有 `failure/st_close_all` 完成逆序关闭。验收 B 族 18 条，并重点复核 symbol key、继承 accessor、Proxy descriptor trap。

**第三刀把 padding 从值列表改为 lazy record。** 只在列需要时打开与 step，正常/异常路径分别 close；验收 C 族 2 条，再跑 D 族 strict/abrupt 18 条。

绝对红线：不得修改 Test262 用例、harness、超时、分母或排除项；不得 skip/xfail；不得为通过测试在 zipKeyed 中识别 Proxy 并特判；不得把 `assert._toString`、`ch20_to_string_tag`、`to_string` 当作修复点；不得改变通用 `IteratorClose` 的每次 fresh `Get(return)`、`IteratorStep` 的 `done` 读取或 `IteratorStepValue` 的 `value` 读取。这些通用抽象操作已被大量非 Iterator-static 用例覆盖，本次证据不支持改动。

最终验收口径：A 16 + B 18 + C 2 + D/E 20 = **56/56**；同时至少复核现有 `ch27_wbtest` 的 Iterator.from/map/filter/take/drop/flatMap/reduce/forEach/some/every/find 与 string source 断言，确认 wrapper 恢复透明委托后没有回归。报告未运行任何构建、测试或代码生成命令；`git status` 在当前可疑属主环境下无法可靠输出，但本次仅读取文件，并在任务目录外唯一新增指定报告文件。

## 引用来源

[1] /data/workspace/js.mb/tools/t262/full_suite.json.gz
> "full_suite.json.gz" = {"files":{path:source}}；本报告的 28 个官方用例均按完整路径从此只读索引提取。

[2] /data/workspace/r15_ids/r41/red_ij2.json
> 56 个 full-gap ID；解析后为 28 个唯一测试路径，每个路径均有 [default] 与 [strict]。

[3] /data/workspace/r15_ids/r41/focus_msg.txt
> "Actual [iterables::Symbol(Symbol.iterator), iterables::Symbol(Symbol.toPrimitive), iterables::valueOf ...] and expected [...] should have the same contents."

[4] /data/workspace/js.mb/src/core/ch27_iterator_static.mbt
> "sec-iterator.from. Returns an object whose `next` reads the captured [[NextMethod]] ... and whose `return` forwards the underlying `return` result verbatim."

[5] /data/workspace/js.mb/src/core/iterator.mbt
> "7.4.6 step 2: `Get(iterator, "return")` is a fresh observable read on every IteratorClose (unlike [[NextMethod]], it is NOT cached)."

[6] /data/workspace/js.mb/src/core/ch20_fundamental.mbt
> "20.1.3.6 Object.prototype.toString tag: type-based built-in tag with the @@toStringTag value property taking precedence for objects."

[7] /data/workspace/js.mb/src/core/value.mbt
> "fn to_string(v : Value, rt : RT) -> String"; 普通对象分支不使用用户 ToPrimitive 三阶段协议。

[8] /data/workspace/js.mb/docs/M7-R41-iterator-static.md
> R41 的 Iterator 静态方法惰性层设计记录；本报告的修复契约以该实现为对照对象。

[9] https://tc39.es/proposal-iterator-helpers/
> "Let wrapper be OrdinaryObjectCreate(%WrapForValidIteratorPrototype%, « [[Iterated]] »). Set wrapper.[[Iterated]] to iteratorRecord. Return wrapper."

[10] /data/workspace/dr:tmp-r42/msg56.stdout
> "built 56 cases"; "batch 0: 0/56 lines rc=127"; 表明本环境 triage 消息探针缺少可运行测试入口，未虚构其余 32 条消息。
