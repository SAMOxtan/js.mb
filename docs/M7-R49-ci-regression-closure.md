# R49 复盘：R48 整层修复的 54 条 CI 复发，按根因整组收口

## 现象

R48 的 I-008 整层修复在 CI run `49777140738` 上兑现
**71,329 / 89,403 = 79.78%**（相对 R47 `49736779934` 净增 1,404 转绿），
但 `close_issue.py` 同时给出 **54 条新增失败**，按章程 Step 2 ① 为最高优先级。
分布：I-013 +22（Atomics good-views）、I-008 +16、I-019 +14、I-021 +2。

用 54 条消息普查把断言文本归到 10 组抽象操作根因，一次修完再复核，
不逐用例打补丁。

## 根因分组与修复

| # | 根因（条款） | 影响 | 修复 |
| --- | --- | --- | --- |
| 1 | 13.8.1 ApplyStringOrNumericBinaryOperator：混合 BigInt 类型检查放在 ToPrimitive 之前 | 2 条 `coerce-bigint-to-string.js` | `apply_binop` 在 `+` 先做 ToPrimitive，仅当两操作数都不是 String 且含 BigInt 时抛 TypeError |
| 2 | 10.4.5.3 [[DefineOwnProperty]]：对 `configurable:true` 的规范索引描述符错误拒绝 | 4 条 `key-is-numericindex-desc-configurable.js` | 移除该拒绝分支，保留 accessor / enumerable / writable 不变量与 IntegerIndexedElementSet |
| 3 | 7.1.14 StringToBigInt：空串/全空白应为 0n | 2 条 `set/BigInt/array-arg-src-tonumber-value-type-conversions.js` | `ch21_parse_bigint` 空串返回 `Ok("0")`；`[]` / 空字符串经 ToBigInt 得 0n |
| 4 | 7.3.10 GetMethod：`null` 与 `undefined` 同样表示「无方法」 | 2 条 `iterator-is-null-as-array-like.js` | `ta_from_object_arg` 的 GetMethod 判定放行 VNull |
| 5 | 25.3.3.4：SAB.prototype.slice 复用 25.2.3.13 算法后丢失 brand 检查 | 2 条 `this-is-arraybuffer.js` | 专用分派名 `SharedArrayBuffer.slice`，`call_arraybuffer` 按 kind 严格校验 |
| 6 | 23.1.3.13：Array.prototype.join 的 separator 未走 7.1.18 ToString abrupt 通道 | 2 条 `custom-separator-result-from-tostring-on-each-value.js` | `array_like_join` 改用 `to_string_checked`，与 TypedArray.join 一致 |
| 7 | 23.2.3.17：lastIndexOf 的 fromIndex valueOf 可 detach buffer，需用转换后长度 | 4 条 `detached-buffer-during-fromIndex-returns-minus-one-for-undefined.js` | `ta_to_int` 之后重新取 `ta_view_len`，为 0 直接返回 -1 |
| 8 | 9.1.1.3.3 GetPrototypeFromConstructor：ch25 原生派生类未 stamp newTarget.prototype | 12 条 `subclass-builtins/subclass-{ArrayBuffer,SharedArrayBuffer,DataView}.js` | `call_native_new_t` 的 ch25 分支复用 `ch23_apply_newtarget_proto` |
| 9 | 25.5 / 6.2.9：Atomics 直接改元素缓存、不按 ContentType 转换、不写 Data Block | 22 条 `Atomics/*/good-views.js` | 新建 `atomics_write_elem` / `atomics_convert_elem` 单一通道（ta_checked_convert + ta_sync_elem）；`atomics_big_op` 按 BigInt64/BigUint64 的规范文本规范化，compareExchange 的 expected 先按元素类型 wrap |
| 10 | 10.2.4：`%GeneratorFunction%` 被误列入 non-constructor 表 | 2 条 `GeneratorFunction/is-a-constructor.js` | 从 `native_is_constructor` 的 non_ctors 移除 `GeneratorFunction` |

## 验证

- 54 条固定 id 定向批：初测 28 绿 / 26 红 → 逐组修复后 **742/742（54 条全部转绿、0 集外失败）**。
- `moon fmt --check` / `moon check` 0 warning、`moon test` 2843/2843、
  `verify_charter.py` / `p2/verify.py` / `module/verify.py` 三门禁全绿。
- 9,152 条全域对拍（4 × 2,288 固定 id）用于确认集外零回归。
- 最终口径以推送后 GitHub Actions 全量 test262 run 为准，见 STATE.md / ISSUES.md 终局块。

## 纪律

不复原 R48 的整层收益；所有复发都在新抽象层内修根因，
不改测试文件、harness、超时、排除项与分母；不缩集、不 xfail。
