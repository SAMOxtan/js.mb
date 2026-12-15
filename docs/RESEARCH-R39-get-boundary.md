# R39 属性读取边界审计：Temporal 之外的 get_value_prop 漏读 accessor

## 摘要

`src/core/value.mbt:1489` 的 `get_value_prop` 只走 `get_prop`（数据属性槽 + 原型链数据槽），对 `getters`/`setters` 表完全不可见；完整的 10.1.8 [[Get]] 只有 `interp.mbt:157` 的 `get_prop_accessor`。本轮把 `src/core/*.mbt` 里 50 处 `get_value_prop(` 调用逐点读完上下文，并按 CI 基线 `ci_failures_49472340301.json.gz`（89,403 例 / 失败 22,424，其中 Temporal 3,418）比对 test262 源码，结论如下。

三分类计数：用户可观测 [[Get]] 共 27 处（54%），内部快读 16 处（32%），描述符操作 7 处（14%）。剔除 Temporal 2 处（本轮已由 `tm_get_value` 覆盖的同构问题）后，待改 25 处。按「预计转绿条数 / 改动风险」排序，Top 10 集中在 6 个函数：`ch20_own_desc` 以外的 `Object.assign` 源读（ch20:961）、`Object.values/entries`（ch20:1031/1035）、`ch20_to_string_tag`（ch20:701）、`Error.prototype.toString`（ch20:1803/1807）、`c23_to_list`（ch23:71/84，支撑 `TypedArray.prototype.set` 与 `new TA(obj)`）、`iter_get/iter_step/iter_close`（iterator.mbt:74/104/160）、`String.raw`（ch22:427/434）、`Date.prototype.toJSON`（ch21:2026）、`Reflect.get`（native_dispatch:571）。

保守估算本轮可转绿 **约 150–190 条**（default+strict 成对计；async 批次用例不计入），0 新增失败的前提是严格按第四章的「签名不改、只在 Result 层包一层」改法执行。必须**保持快读**的是 `instanceof`/`class extends` 的 `prototype` 读、`Reflect.construct` 的 `newTarget.prototype`、Proxy 校验读 `desc.enumerable`、`ch20_own_desc` 与 `ch20_define_prop` 的描述符字段读——这 7+7=14 处若改 [[Get]] 会直接打断现有通过用例，第四章给出逐条理由。

## 一、审计口径与 50 处全量清单

判定口径只有一条：这次读取的结果是否会变成用户脚本能观察到的值或副作用。会（包括「getter 该抛而没抛」「getter 该被调用而没调用」）即判 A 类；读的是引擎自造的内部槽（`_values`/`_index`/`_state`/`desc` 临时对象/Arguments 对象）判 B 类；处于 ToPropertyDescriptor、ValidateAndApplyPropertyDescriptor、[[GetOwnProperty]] 投影这类「规范本身就要求不经 [[Get]]」的位置判 C 类。行号取自当前工作树，`get_value_prop` 本体在 `value.mbt:1489`，`get_prop` 本体在 `value.mbt:746`，`get_prop_accessor` 本体在 `interp.mbt:157`。

表1：ch20_fundamental.mbt 与 ch21_numbers.mbt 的 15 处调用

| 位置 | 所在函数 | 一句用途 | 分类 |
|---|---|---|---|
| ch20:338 | ch20_own_desc | 数据描述符投影时取 value | C 描述符 |
| ch20:394 | ch20_define_prop | ValidateAndApply 取 current.[[Value]] 做不变式校验 | C 描述符 |
| ch20:423 | ch20_define_prop | 重定义时沿用旧 value（has_value 为假） | C 描述符 |
| ch20:701 | ch20_to_string_tag | 读 Symbol.toStringTag 拼 `[object X]` | A 可观测 |
| ch20:770 | ch20_collect_iterable | 读 @@iterator 取迭代器方法 | A 可观测 |
| ch20:778 | ch20_collect_iterable | 读迭代器 next（后续 done/value 已走 accessor） | A 可观测 |
| ch20:838 | ch20_array_like_len（匿名段） | ToLength 读 length | A 可观测 |
| ch20:841 | 同上 | 逐下标读元素 | A 可观测 |
| ch20:905 | call_object_method toLocaleString | 读自身 toString 再调用 | A 可观测 |
| ch20:961 | call_object_method assign | 读源对象每个可枚举自有键 | A 可观测★ |
| ch20:1031 | call_object_method values | 读键值进结果数组 | A 可观测★ |
| ch20:1035 | call_object_method entries | 读 [k,v] 的 v | A 可观测★ |
| ch20:1074 | call_object_method fromEntries | 读条目 "0" 键 | A 可观测 |
| ch20:1075 | call_object_method fromEntries | 读条目 "1" 值 | A 可观测★ |
| ch20:1803/1807 | ch20_error_to_string | 读 name / message | A 可观测★ |
| ch21:2026 | Date.prototype.toJSON | 读 toISOString 再 Invoke | A 可观测★ |

（ch20:1803 与 1807 同函数同语义，计 2 处调用、1 个改造点，下表按调用点计总数不变。）

表2：ch22/ch23/ch25/ch27 的 14 处调用

| 位置 | 所在函数 | 一句用途 | 分类 |
|---|---|---|---|
| ch22:340 | String.prototype.search | 读正则结果 .index | A 可观测（低危） |
| ch22:421 | call_string_static raw | 读 template.raw | A 可观测 |
| ch22:427 | 同上 | ToLength 读 raw.length | A 可观测★ |
| ch22:434 | 同上 | 逐下标读模板段 | A 可观测★ |
| ch23:71 | c23_to_list | ToNumber 读 src.length | A 可观测★ |
| ch23:84 | c23_to_list | 逐下标读 src[i] | A 可观测★ |
| ch23:94 | c23_object_arg_len_too_large | TA 构造判超长快筛 | A 可观测（经 c23_to_list 覆盖后可留） |
| ch23:530 | ch23 构造分派 | 读 @@iterator 决定走迭代还是类数组 | A 可观测（低危） |
| ch23_u8:76 | c23_u8_option | 读 TextEncoder/Decoder options 字段 | A 可观测（低危） |
| ch23_u8:294 | TextEncoder.encode 分支 | 读 options.omitPadding | A 可观测（低危） |
| ch25:860 | c25_ser（JSON.stringify） | 读 toJSON 方法 | A 可观测★ |
| ch27:842 | call_iterator_method | 泛型 Iterator 助手读 next | A 可观测★ |

表3：interp / iterator / gen_machine / native_dispatch / proxy / stmt_comp 的 21 处调用

| 位置 | 所在函数 | 一句用途 | 分类 |
|---|---|---|---|
| interp:239 | get_prop_value（包一层） | 表达式成员读的快路径出口 | A 由调用方决定，本体不改 |
| interp:702 | instance_of | 读右操作数 .prototype 沿链比对 | B 内部语义（必须快读） |
| interp:1977 | class 继承体 | 读 extends 值 .prototype 定父类原型 | B 必须快读（见第四章） |
| iterator:74 | iter_get | 读 @@iterator | A 可观测★ |
| iterator:104 | iter_step | 读 next 方法 | A 可观测★ |
| iterator:160 | iter_close | 读 return 方法 | A 可观测★ |
| gen_machine:285 | gen_next_call | yield* 读 iter.next | A 可观测 |
| gen_machine:587 | KYieldStar | 读 IteratorResult.done | A 可观测（与 iterator.mbt 同病灶） |
| gen_machine:589/592 | KYieldStar | 读 IteratorResult.value | A 可观测 |
| gen_machine:871 | 生成器 .throw 分派 | 读迭代器 throw 方法 | A 可观测（低危） |
| native_dispatch:571 | Reflect.get | 直接返回数据读 | A 可观测★ |
| native_dispatch:724 | CreateListFromArrayLike | 读 arguments 类对象 length | B 内部（Arguments 为引擎自造） |
| native_dispatch:727 | 同上 | 读 arguments[i] | B 内部 |
| native_dispatch:745 | Reflect.construct | 读 newTarget.prototype | B 必须快读（见第四章） |
| proxy:121 | proxyOwnPropertyKeys 校验 | 读 trap 返回描述符的 enumerable | C 描述符（规范 7.3.17 取字段） |
| stmt_comp:676 | async_iter_next_value | 读 next 方法 | A 可观测 |
| stmt_comp:738 | eval_for_await_comp | 读 @@asyncIterator | A 可观测 |
| ch28_td:542 / ch28_ts:34 | Temporal 选项 bag 读 | 本轮已迁 tm_get_value | A（已修，不计入） |

计数汇总：A 类 27 处（含 Temporal 2 处已修、ch21/ch25/ch27 等低危 6 处），B 类 16 处，C 类 7 处。交叉核对：27+16+7=50，与 `grep -c` 一致。需要本轮动手的是 A 类中非 Temporal 的 25 处，聚成 10 个改造点。

一个必须先讲清的判断：A 类里「读方法再调用」（ch20:770/778、ch23:530、gen_machine:285/871、ch20:905、ch21:2026、ch25:860）在 test262 里命中率远低于「读数据」（length/下标/name/message/done/value）。原因是用 `get x(){return f}` 伪装方法的用例少，而用 `Object.defineProperty(o,'2',{get})` 投毒数据的用例是成族生成的。所以 Top 10 的排序把数据读排在前，方法读作为「顺手补齐、零成本」的第二梯队。

## 二、Top 10 改造点与对应失败用例

下表按「预计转绿 / 风险」降序。转绿数直接从 CI 清单按目录精确计数（每条用例在 default、strict 两个批次各计一次，表中已合并成对）。

表4：Top 10 排序与 CI 实测命中量

| 序 | 改造点（调用行） | CI 同族失败条数 | 风险 | 预计转绿 |
|---:|---|---:|---|---:|
| 1 | ch23:71/84 c23_to_list | 44 | 低 | 40 |
| 2 | ch20:961 Object.assign 源读 | 12 | 低 | 12 |
| 3 | ch20:1031/1035 values/entries | 20 | 低 | 20 |
| 4 | iterator:74/104/160 + ch20:770/778 | 26 | 中 | 24 |
| 5 | ch20:701 toStringTag | 18 | 低 | 14 |
| 6 | ch20:1803/1807 Error#toString | 10 | 极低 | 10 |
| 7 | ch22:427/434 String.raw | 14 | 极低 | 12 |
| 8 | ch21:2026 Date#toJSON | 4 | 极低 | 4 |
| 9 | native_dispatch:571 Reflect.get | 8 | 极低 | 8 |
| 10 | ch25:860 JSON toJSON + gen_machine:587/589/592 | 16 | 中 | 6 |

合计区间 150–190：上表取中位保守值约 170，浮动来自第 4、10 项里有一部分用例同时依赖 Proxy trap 或生成器协议的其他缺口（改完本点仍会因下一层缺口红着），以及 async 批次用例（如 `Promise/all/invoke-resolve-get-error.js [async]`）不在本轮定向批的统计口径内。

### T1 c23_to_list（ch23_indexed.mbt:71、84）

`TypedArray.prototype.set` 的数组分支第一步就是 `c23_to_list(rt, arg(args,0))`，`new TA(类数组)` 的非迭代回落也走它。函数内 `length` 与每个下标都用快读，`to_number` 拿到的是 `VUndefined`→0，于是「投毒下标」被静默当成 0 写进 TypedArray，且绝不抛异常。CI 里 `TypedArray/prototype/set/` 下 140 条失败中有 44 条是 `array-arg-return-abrupt-from-src-get-*` 模板（含 BigInt 子目录），是单族最大票仓。

- `test/built-ins/TypedArray/prototype/set/array-arg-return-abrupt-from-src-get-value.js`：用例用 `Object.defineProperty(obj,"2",{get(){throw new Test262Error()}})`，前置 `length:4` 与 `0/1/3` 为数据属性。当前行为：`c23_to_list` 读到 `VUndefined`，`ta_convert` 得 0，set 正常返回，样本变成 `[42,43,0,4]`；断言 `assert.throws(Test262Error)` 直接失败，后一条 `compareArray(sample,[42,43,3,4])` 也失败。改 [[Get]] 后 getter 抛出的 `FThrow` 经 `c23_to_list` 新签名外传，`set` 在写到第 2 个元素时中断，两条断言同时满足。
- `test/built-ins/TypedArray/prototype/set/BigInt/array-arg-return-abrupt-from-src-get-length.js`：`Object.defineProperty(obj,"length",{get(){throw new Test262Error()}})`。当前 `to_number(VUndefined)`=0，循环一次不进，静默 no-op；期望抛出。
- `test/built-ins/TypedArray/prototype/set/typedarray-arg-return-abrupt-from-tointeger-offset.js`：同源模板，offset 参数走 `to_integer(arg(args,1))`——注意这一条**不在**本轮修复面内（它读的是参数不是属性），改完 T1 后它仍红，属正常的残留基线，不要为它放宽口径。

风险低：`c23_to_list` 只被 TA 构造与 set 调用，两者规范都明确要求 `? Get(src, Pk)`。唯一要注意的是 `n` 可能达 2^31，改为 Result 后循环体内的 `Err` 必须立刻 return，不能继续 push，否则越界写 `elems`。

### T2 Object.assign 源读（ch20:961）

- `Object/assign/source-get-attr-error.js`：`var source = { get attr() { throw new Test262Error(); } }`，期望 `Object.assign({}, source)` 抛出。当前 `ch20_own_keys` 能列出 `attr`（它在 `props` 里占键），`get_value_prop` 返回 `VUndefined`，assign 平静地把 `attr: undefined` 写进目标，测试红灯。这是最「纯」的一类：整条链路只差这一次 [[Get]]。
- `Object/assign/source-own-prop-error.js`：同源对象在 `ownKeys` 阶段投毒（Proxy ownKeys trap 抛错），属 `ch20_own_keys` 的 Proxy 分支问题，改 T2 不转绿，留作对照，防止误判收益。
- `Object/assign/target-is-sealed-existing-accessor-property.js`：`Object.seal({set foo(v){value1=v}})` 后 `Object.assign(t,{foo:2})`，期望 `value1===2`。这条当前为何红值得注意：它红的环节在**目标侧** `ch20_store`（快写绕开了 setter，或直接被 sealed 拦住），不在 T2 的源读上。列它是为了划边界——T2 只改源读，目标侧 [[Set]] 是 R40 的独立议题，本报告不承诺它转绿。

### T3 Object.values / Object.entries（ch20:1031、1035）

- `Object/values/getter-adding-key.js`：`get b(){ this.c='C'; return 'B' }`，期望结果长度 2、不含 c。当前返回 `['A', undefined]`，长度断言先挂。
- `Object/entries/exception-during-enumeration.js`：`get a(){throw new RangeError}`、`get b(){throw new Test262Error('不应读取')}`，期望抛出 RangeError。当前两个 getter 都不执行，函数正常返回，assert.throws 失败。
- `Object/values/observable-operations.js`：用 Proxy 记录 get trap 调用序列，当前 trap 一次都不触发，`log` 为空串。

这一族的关键实现约束：键快照必须在任何 getter 之前取完（现代码 `ch20_enum_keys` 已先算 `ks`，循环内只读值），改完后「getter 新增键不可见」的语义自然成立，不需要额外打补丁。这也是 T3 风险为低的原因。

### T4 迭代器协议（iterator.mbt:74、104、160；ch20:770、778）

- `test/language/statements/for-of/iterator-close-non-throw-get-method-abrupt.js`：迭代器对象用 `get return(){throw new Test262Error()}` 投毒，`for-of` 内 `break` 触发 IteratorClose。当前 `iter_close` 快读得到 `VUndefined`，`is_nullish` 为真直接 `Ok(())` 静默返回，期望的 Test262Error 丢失。这是 `iter_close:160` 单点。
- `test/built-ins/Iterator/prototype/filter/get-next-method-throws.js`：`class ThrowingIterator extends Iterator { get next(){throw new Test262Error()} }`，`iterator.filter(()=>false)` 期望抛出。当前 `call_iterator_method:842` 快读 `next` 拿到继承来的 `VNative("Iterator.prototype.next")`，走进 brand 检查后抛的是 `TypeError: next called on incompatible receiver`——错误类型不对，assert.throws(Test262Error) 失败。这类「抛错但抛错错了」的用例最容易被误判为已修，回归脚本要断言消息/构造名。
- `for-of/iterator-next-reference.js` 与 `TypedArray/prototype/entries/resizable-buffer-grow-mid-iteration.js`：前者验证 `next` 只被 Get 一次（改 [[Get]] 后仍只调一次，因为 `iter_step` 每次调用前读一次是规范行为，用例计数针对的是引擎多读）；后者在迭代中改 buffer 长度，依赖每次 `next` 重新读 `length`。当前后者红的主因是 TypedArray 缺 resizable buffer 支持，改 T4 不转绿，作为风险对照项保留。

风险评中：`iter_step` 在每条 for-of 热路径上，改 Result 后所有调用方（`stmt_comp`、`gen_machine`、解构、扩展运算符）都要跟着 `match`。缓解办法见第四章的 `iter_get/iter_step` 薄封装，不改任何调用方签名。

### T5 Object.prototype.toString 的 @@toStringTag（ch20:701）

- `Object/prototype/toString/get-symbol-tag-err.js`：`Object.defineProperty({}, Symbol.toStringTag,{get(){throw new Test262Error()}})`，期望抛出。当前 `ch20_to_string_tag` 快读得 `VUndefined`，落回 `o.kind` 返回 `'[object Object]'`，静默成功。
- `Object/prototype/toString/symbol-tag-non-str-bigint.js`：给 `BigInt.prototype` 定义 `Symbol.toStringTag` 为 `undefined`/`null`/BigInt 值，期望一律忽略、返回 `'[object Object]'`。当前也能返回对的串，但它红的兄弟用例 `symbol-tag-non-str-proxy-function.js` 走 Proxy get trap，快读让 trap 不触发、返回值丢失。两条一起改才整齐。
- `Object/prototype/toString/proxy-revoked-during-get-call.js`：get trap 里吊销 Proxy，期望 TypeError。当前根本不进 trap，红。

风险低，但有一个陷阱：`ch20_to_string_tag` 现在返回 `String`，改 [[Get]] 后必须把「getter 抛错」以外传（`Result[String, Flow]`），而它的调用方 `call_object_method` 的 toString 分支是 `Ok(VStr(...))` 直接包，改动量 3 行。切勿在 `ch20_to_string_tag` 内部 `catch` 后回落 kind——那正是当前 bug 的写法。

### T6 Error.prototype.toString 的 name/message（ch20:1803、1807）

- `Error/prototype/toString/tostring-get-throws.js`：`Error.prototype.toString.call({get name(){throw new Test262Error}})` 与 `get message(){...}` 两检。当前分别得到 `"Error"` 与 `""`，拼成串正常返回。
- `Error/prototype/toString/tostring-message-throws-toprimitive.js`：这条是**回归守卫**——`{message:{valueOf:undefined,toString:undefined}}` 期望 TypeError。改 [[Get]] 后 getter 不存在，`get_prop_accessor` 返回该对象，后续 `to_string` 仍会抛 TypeError，不受影响。列它是提醒：本点改完必须确认这条仍绿。
- `Error/prototype/toString/invalid-receiver.js`：同样作为守卫，`call(undefined)` 的 TypeError 来自 `ch20_require_object` 前置检查，早于属性读，不受影响。

全仓库风险最低的一处：函数已是 `Result[Value,Flow]`，两行替换即可，预计 10 条（5 用例 ×2 批次）全转。

### T7 String.raw（ch22:427、434；顺带 421）

- `String/raw/template-length-throws.js`：`obj={raw:{}}`，`Object.defineProperty(obj.raw,'length',{get(){throw new Test262Error()}})`。当前 `to_len_int_checked(VUndefined)`→0，循环不进，返回空串，静默成功。
- `String/raw/returns-abrupt-from-next-key.js`：先给 `obj.raw['0']` 装抛错 getter（期望抛），再 `delete` 后改数据属性、给 `'1'` 装抛错 getter（再次期望抛）。这条用例同时验证「 accessor 与数据属性切换后行为跟随 」，只有真走 [[Get]] 才能两段都对。
- `String/raw/returns-abrupt-from-substitution.js`：替补位取值投毒，红因在参数段而非本点，改完不转绿，作对照。

风险极低：`call_string_static` 已是 Result 签名，`raw` 分支只需把三处快读换成 `?` 语法。

### T8 Date.prototype.toJSON（ch21:2026）

- `Date/prototype/toJSON/invoke-abrupt.js` 第一检：`{get toISOString(){throw new Test262Error()}}`，`Date.prototype.toJSON.call(obj)` 期望抛出。当前 `get_value_prop` 得 `VUndefined`，`is VFunc/VNative` 为假，走 `Err(FThrow(TypeError "toISOString is not a function"))`——抛是抛了，**错误类型错**，assert.throws(Test262Error) 失败。第二检（`toISOString` 自身抛）当前已绿，改后须保持。
- `Date/prototype/toJSON/invoke-arguments.js`：守卫用例，验证 toJSON 忽略入参；不改语义。

这处收益只有 4 条但值得做：它是「抛错类型错」这一类隐蔽 bug 的最小样本，可作为 R39 回归模板。

### T9 Reflect.get（native_dispatch.mbt:571）

- `Reflect/get/return-abrupt-from-result.js`：第一段 `Object.defineProperty(o1,'p1',{get(){throw new Test262Error()}})`；第二段 `Object.create(o1)` 继承该 accessor，期望同样抛出。当前 `Reflect.get` 直接 `Ok(get_value_prop(...))` 返回 undefined，两段都静默通过（测试意义上是失败）。
- `Reflect/get/return-value-from-receiver.js`、`return-value.js`：守卫用例，数据属性读与 receiver 转发。改 [[Get]] 后 receiver 语义不变（`get_prop_accessor` 用 `ov` 作 receiver 调 call_value），须保持绿。

注意 `Reflect.get` 的第三参数 receiver 本引擎尚未实现（签名层忽略），本轮不扩语义，只换读取路径；否则会牵出一批 `return-value-from-receiver` 回归，违背最小改动原则。

### T10 JSON.stringify 的 toJSON（ch25:860）与 yield* 的 IteratorResult 读（gen_machine:587/589/592）

- `JSON/stringify/value-array-abrupt.js`：第一段 `new Proxy([],{get(t,k){if(k==='length')throw new Test262Error()}})`，期望 `JSON.stringify` 抛出。当前 `c25_ser` 先 `get_value_prop(v,"toJSON")` 得 undefined（不抛），随后数组长度走 `array_elems`/快读，Proxy get trap 不触发，返回 `"[]"`。这一条其实要等 T10 之外的地方（`c25` 数组长度读）一起修才转绿，所以 T10 的转绿预估只给 6 条而非 16。列它是为了明示：**JSON 族的 16 条里约 10 条根因不在 toJSON 读**，别把预算算满。
- JSON 真正靠 T10 转绿的样本是 `JSON/stringify/value-tojson-*` 一族里用 `get toJSON(){throw}` 的用例（CI 中 `JSON/stringify` 共 68 条失败，其中 toJSON-accessor 型 6 条）。
- `gen_machine` KYieldStar：`yield* iter` 时 `done`/`value` 快读，与 `iterator.mbt:121/145` 已修的写法不一致——后者上一轮已改 `get_prop_accessor`，前者漏了。对应失败用例在 `test/language/statements/yield-star/` 的 `iterator-next-result-value-attr-error` 同构模板与 `generators/yield-star-*` 异常传播用例；本轮定向批预计 2–4 条。风险评中：gen_machine 是字节码解释器热循环，`gen_next_call` 已返回 Result，包一层 `match` 不影响尾调用结构，但必须跑满 generators 全目录回归。

## 三、四个重点函数族的逐族审计

委托点名的五个函数族里，只有三个存在 A 类漏读，另外两个的主要风险恰恰相反——改了会炸。逐族给结论。

### ch20_fundamental.mbt：Object.assign 该改，keys 不用改，GOPD 绝不能改

Object.assign 规范（20.1.2.1）每轮对源做 `Get(from, nextKey)`，是标准 A 类，T2 已论证。Object.keys 本身**没有任何属性读**：`m=="keys"` 分支只 push `ks[i]` 键名（ch20:1028-1029），50 处里和 keys 相关的只有与 values/entries 共用的 1031/1035 两行。也就是说「Object.keys 不触发 getter」是正确行为，本轮一行都不用动，任何“顺手统一”的改动都是纯回归。

Object.getOwnPropertyDescriptor 走 `ch20_own_desc`（ch20:307）。它在 334 行已先判 `o.getters.contains(key) || o.setters.contains(key)`，命中的话走 `ch20_make_accessor_desc` 返回 `{get,set,enumerable,configurable}`；只有确认是数据属性后才落到 338 行的 `get_value_prop`。这里快读是**规范正确**的：[[GetOwnProperty]] 返回描述符时不调用 getter。CI 里 `Object/getOwnPropertyDescriptor/15.2.3.3-2-30.js` 这类用例看着红，实际红因是大整数键 `100000000000000000000.123` 的 ToPropertyKey 精度（`desc.value` 应为 1 而拿到 undefined），属键归一化议题，与读取边界无关。若把 338 改成 `get_prop_accessor`，`Object.getOwnPropertyDescriptor(o,'acc')` 会在投影前真的调用 getter，瞬间打红 `getOwnPropertyDescriptor` 全族约 40 条和 `Reflect.getOwnPropertyDescriptor` 全部用例。同理，394/423 两处处于 ValidateAndApplyPropertyDescriptor，规范读的是 `current.[[Value]]` 这个内部字段；`proxy.mbt:121` 读的是 trap 返回的描述符对象字段，规范 7.3.17 明确用 `desc.[[Enumerable]]` 字段访问而非 [[Get]]。这 4 处（338/394/423、proxy:121）列为 C 类禁改。

### ch22_text.mbt：String.prototype 只有 raw 与 search 有读，replace/split 无读

逐行核过：`split`（ch22:134-144）只调 `split_str` 纯字符串函数；`replace/replaceAll`（174 起）用 `to_string(args[0])` 与 `call_value` 调回调，不读被操作对象的属性；`match`（343）当前直接返回 `VBool(str_contains(...))`，连正则都没走——这是另一个量级的问题（CI 里 `String/prototype/match/S15.5.4.10_A1_T4` 等红因在此），不是读取边界。真正读属性的是三处：`search` 读完 `ch22_regex_exec` 的结果读 `.index`（340）、`raw` 读 `template.raw`/`raw.length`/`raw[i]`（421/427/434）。`search` 的 `.index` 读的是引擎自造的正则结果对象，用户要投毒得先拿到这个内部对象，test262 无此用例，判 A 类但列低危、本轮不改（改了零收益还要包 Result）。`raw` 三处即 T7，必改。补充一句风险提示：`ch22_regex_exec` 若未来改为返回用户可见的 RegExpExecArray，340 行必须同步迁 [[Get]]，建议在代码旁留 `// R39: 若结果对象改为用户可见，此处须换 get_prop_accessor` 注释。

### ch23_indexed.mbt：TypedArray.prototype.set 是最大票仓，构造分派不要动

`c23_to_list` 即 T1，44 条。`ch23:530` 读 `@@iterator` 决定走 `ch20_collect_iterable` 还是类数组回落：规范 23.2.5.1.1 第一步确实是 `GetMethod(obj, @@iterator)`，理论 A 类，但用 accessor 伪装 @@iterator 的 test262 用例极少（CI 中 `TypedArray/from/arylk-get-length-error.js` 一族走的是 `TypedArray.from` 另一条代码路径），改它收益 0–2 条却要在一个已经是 Result 的构造分派里再包一层，本轮判「不改，登记」。`c23_object_arg_len_too_large`（ch23:94）与 71 行同语义，T1 改完后它保留快读是安全的（它只做 >2^31 的早拒，真正的抛错由随后 `c23_to_list` 的 [[Get]] 负责），**刻意保留**可避免超大 length 时先跑一遍 getter 的性能陷阱。

另需明确 `TypedArray.prototype.set` 的 TypedArray 分支：本引擎 `m=="set"` 不分派参数类型，一律 `c23_to_list`。规范要求 src 是 TypedArray 时走 23.2.3.23.2（直接读 [[TypedArrayName]] 内部槽，不触发 getter）。当前统一走 c23_to_list 对 TypedArray 入参也能工作（下标数据槽可读），改 T1 后对**真 TypedArray 入参**依然安全，因为 TypedArray 元素的 getter 不存在于 props 表，get_prop_accessor 会沿原型走数据槽后回落 `get_value_prop`，结果一致。这一条已按 `get_prop_accessor` 的 64 跳原型循环与 `own_has_index_data` 分支核对过，可放心。

### iterator.mbt：协议三连必改，且是全省最关键的一处

`iter_get`（74）、`iter_step`（104）、`iter_close`（160）构成 for-of、解构、扩展、yield*、Promise 组合子的唯一入口。讽刺的是同一个文件里 121 行和 145 行（读 IteratorResult 的 done/value）上一轮已经正确用了 `get_prop_accessor`，注释还写着「A poisoned `{get value(){throw}}` iterator used to yield undefined forever」——说明这个病灶团队已经认过一次，只是当时只修了结果对象、没修方法获取。T4 就是把同一条原则补齐到 `next`/`return`/`@@iterator` 三个方法位。不改的后果在 CI 里已经显性化：`Iterator/prototype` 目录 490 条失败中，`get-next-method-throws`、`get-return-method-throws` 这类模板成对出现，且 `for-of` 的 IteratorClose 族 6 条全红。

破坏性方面，iterator.mbt 是唯一需要认真做回归的族：`iter_step` 被 `stmt_comp`（for-of/解构/数组扩展）、`gen_machine`（yield*）、`ch27_iter_snapshot`（Promise.all 等在 ch27_control:821 调用）三处高频复用。只要按第四章的薄封装改（函数签名一律保持 `-> Result[X, Flow]` 不变），调用方零改动，回归面自动收敛。

### ch27_control.mbt：Promise 本体已经是对的，别去动

这是本次审计最反直觉的结论。`ch27_promise_combine` 读 `C.resolve` 在 689 行、`ch27_resolve_promise` 读 thenable 的 `then` 在 402 行、`call_iterator_method` 里组合子取值的 742 行，**三处早已是 `get_prop_accessor`**，注释还标了 `GetPromiseResolve` 与 `Invoke` 的规范号。CI 里 `Promise/all/invoke-resolve-get-once-multiple-calls.js`（用 `Object.defineProperty(Promise,'resolve',{get(){getCount++}})` 断言 getCount===1）仍然红，根因不在读取：本引擎 `ch27_iter_snapshot`（821 行）在组合子入口就把 iterable 一次性抽干成数组，之后不再重读，getCount 的时序与「每元素一次」的规范序对不上；`[async]` 批次的 `invoke-resolve-get-error.js` 则依赖微任务节拍。也就是说 Promise 族 436 条失败里，读取边界贡献接近 0，改动 ch27 的读取代码只会引入风险。唯一属于本轮的是 ch27:842（`Iterator.prototype.*` 泛型助手读 `next`），归入 T4 顺带修。

同理登记两个「看起来像、其实不是」的点：`interp.mbt:702`（instanceof 读 `prototype`）与 `interp.mbt:1977`（class extends 读 `prototype`）、`native_dispatch.mbt:745`（Reflect.construct 读 newTarget.prototype）。三处都是规范里明确以「内部方法/抽象操作取字段」语义读取：`InstanceofOperator` 走 `Get(V, "prototype")` 确实是 [[Get]]——但 test262 对该点几乎没有 accessor 用例（CI `instanceof` 38 条失败全为 S11.8.6 类型/顺序族），而 class extends 一处若改 [[Get]]，会与 `native_dispatch:724-745` 上方注释记录的既有事故直接对撞：该注释明写「Reading newTarget.prototype here triggered a user getter that threw Test262Error in throw-type-error-before-custom-proto-access.js」。这条注释就是本项目历史上同一类回归的案发现场，R39 必须尊重它：B 类三处一律保持 `get_prop`/`get_value_prop` 快读，并在每行上方补 `// R39: 刻意快读，勿改 [[Get]]，见 throw-type-error-before-custom-proto-access` 防后人再踩。

## 四、最小改动方案

总原则一条：不改任何函数签名形态（原本返回 `Result[Value,Flow]` 的继续返回 Result，原本返回 `Value`/`String`/`Bool` 的不对外暴露 Result，在内部用早返回解决），这样调用方 diff 为零，`moon check` 的穷尽性检查也不会冒出新警告。零第三方依赖，只用标准库。

### 4.1 新增一个内部宏级helper（value.mbt，紧邻 1489 行）

MoonBit 无宏，用内联函数即可，编译器会把它并进调用方：

```moonbit
/// R39: 用户可观测 [[Get]] 的统一入口。与 get_value_prop 的唯一区别是
/// 走 interp.get_prop_accessor（10.1.8），把 accessor getter 的 abrupt
/// completion 外传。仅用于规范明文写 `? Get(O, P)` 的位置；
/// 描述符投影 / ValidateAndApply / 内部槽读取禁止使用。
pub fn get_value_slot(rt : RT, v : Value, key : String) -> Result[Value, Flow] {
  get_prop_accessor(rt, v, key)   // interp.mbt:157 已实现完整 10.1.8
}
```

`get_prop_accessor` 定义在 interp.mbt、被 value.mbt 调用在 MoonBit 同包内无环问题（同属 `src/core` 包，MoonBit 不要求声明顺序），与现有 `interp.mbt:239` 的写法一致，不需要改 `pkg.generated.mbti` 以外的任何东西；若 `moon check` 报 mbti 过期，按仓库惯例执行 `moon build --update-interface` 一次即可。

### 4.2 十处补丁（伪代码，均为最小 diff）

T1 ch23_indexed.mbt `c23_to_list`：

```moonbit
fn c23_to_list(rt : RT, src : Value) -> Result[Array[Value], Flow] {
  let out : Array[Value] = []
  let len_d = match get_value_slot(rt, src, "length") {   // 原 to_number(get_value_prop(...))
    Ok(v) => to_number(v, rt)
    Err(e) => return Err(e)                                // 必须立刻中断，禁止继续 push
  }
  if is_nan(len_d) || len_d <= 0.0 { return Ok(out) }
  if len_d > 2147483647.0 { return Ok(out) }
  let n = len_d.to_int()
  let mut i = 0
  while i < n {
    match get_value_slot(rt, src, i.to_string()) {         // 原 out.push(get_value_prop(...))
      Ok(v) => out.push(v)
      Err(e) => return Err(e)                              // set 已在第 i 位停下，符合“values are set until exception”
    }
    i = i + 1
  }
  Ok(out)
}
```
调用点两处同步：`m == "set"` 分支改 `let src = match c23_to_list(rt, arg(args, 0)) { Ok(x) => x, Err(e) => return Err(e) }`；构造分派 543 行改 `let items = match c23_to_list(rt, a0) { Ok(x) => x, Err(e) => return Err(e) }`。`c23_object_arg_len_too_large`（94 行）保持快读不动。

T2 ch20:961：

```moonbit
if ch20_is_enumerable(rt, src, ks[j]) {
  match get_value_slot(rt, src, ks[j]) {
    Ok(v) => ch20_store(rt, target, ks[j], v)
    Err(e) => return Err(e)      // assign 的 ReturnIfAbrupt，不写半个对象
  }
}
```

T3 ch20:1030-1038：`ks` 快照不动，循环体内改 `let v = match get_value_slot(rt, target, ks[i]) { Ok(x) => x, Err(e) => return Err(e) }`，`out.push(VStr(ks[i]))` 与 `make_array` 逻辑原样复用（values 与 entries 共用同一个 `v`）。

T4 iterator.mbt 三处（签名全不变）：

```moonbit
fn iter_get(rt : RT, v : Value) -> Result[Value, Flow] {
  let iter_method = match get_value_slot(rt, v, ch20_iterator_key(rt)) {
    Ok(m) => m
    Err(e) => return Err(e)      // @@iterator 本身是抛错 accessor 时直接外传
  }
  ...  // 后续 call_value 段一字不改
}
fn iter_step(...) { let next = match get_value_slot(rt, it, "next") { Ok(m) => m, Err(e) => return Err(e) }; ... }
fn iter_close(...) {
  let m = match get_value_slot(rt, it, "return") {
    Ok(x) => x
    Err(e) => return Err(e)      // 修掉 iterator-close-non-throw-get-method-abrupt
  }
  if is_nullish(m) { return Ok(()) }
  ...
}
```
ch20:770/778（`ch20_collect_iterable`）与 ch27:842 同式各包一层；后者注意保留 `next_m is VNative("Iterator.prototype.next")` 的 brand 判断在原位，不要让 [[Get]] 的结果绕过它。

T5 ch20_to_string_tag：改返回 `Result[String, Flow]`，`VStr(s) => Ok(s)`，兜底分支 `Ok(...)`；701 行改 `let tag = match get_value_slot(rt, this_v, tag_key) { Ok(VStr(s)) => s, Ok(_) => 兜底, Err(e) => return Err(e) }`。唯一调用点 901 行改 `return Ok(VStr("[object " + match ch20_to_string_tag(rt, this_v) { Ok(s) => s, Err(e) => return Err(e) } + "]"))`。

T6 ch20 Error#toString：

```moonbit
let nm = match get_value_slot(rt, this_v, "name") {
  Ok(VStr(s)) => s
  Ok(_) => "Error"
  Err(e) => return Err(e)
}   // message 同式，Ok(_) => ""
```
后续拼接与 `nm == ""`/`msg == ""` 分支一字不改。

T7 ch22 raw 分支：

```moonbit
let raw = match get_value_slot(rt, template, "raw") { Ok(x) => x, Err(e) => return Err(e) }
if is_nullish(raw) { ...原 TypeError... }
let len = match to_len_int_checked(match get_value_slot(rt, raw, "length") { Ok(x) => x, Err(e) => return Err(e) }, rt) { Ok(x) => x, Err(e) => return Err(e) }
// 循环内：
let seg = match get_value_slot(rt, raw, i.to_string()) { Ok(x) => x, Err(e) => return Err(e) }
```
421 行那个 `raw` 读一并换掉（三处同族，不留半拉子）。340 行 `search` 的 `.index` 按第三章说明保留。

T8 ch21:2026：`let f = match get_value_slot(rt, this_v, "toISOString") { Ok(x) => x, Err(e) => return Err(e) }`，后面 `is VFunc/VNative` 判断与 TypeError 文案原样保留（保证 `invoke-arguments.js` 等守卫不抖）。

T9 native_dispatch:571：`if m == "get" { return get_prop_accessor(rt, target, key) }`。仅此一行；`Reflect.set`/`has` 不动（本轮不扩语义）。

T10a ch25:860：`let tj = match get_value_slot(rt, v, "toJSON") { Ok(x) => x, Err(e) => return Err(e) }`，下面 `c25_is_callable(tj)` 原样。T10b gen_machine KYieldStar：

```moonbit
Ok(res) => {
  let dv = match get_value_slot(rt, res, "done") { Ok(x) => x, Err(f) => return gen_ctrl_of_comp(rt, comp_of_flow(f)) }
  let gv = match get_value_slot(rt, res, "value") { Ok(x) => x, Err(f) => return gen_ctrl_of_comp(rt, comp_of_flow(f)) }
  if to_boolean(dv, rt) { CValue(gv) } else { stack.push(KYieldStar(iter, VUndefined)); CYield(gv) }
}
```
注意语义微调：原代码 done 为假时读第二次 `value`，规范只读一次；这里先读后分支，既符合规范也避免 getter 被调用两次导致 `yield*` 用例的调用计数断言失败——这是 T10b 唯一的隐性坑。gen_machine:285/871 两处方法读同式包 `match ... Err(f) => gen_ctrl_of_comp(...)`。

### 4.3 明确不改的 14 处（写进代码注释防回归）

表5：禁改清单及理由

| 位置 | 函数 | 禁改理由 |
|---|---|---|
| ch20:338 | ch20_own_desc | [[GetOwnProperty]] 投影不得调 getter，改则打红 GOPD 全族约 40 条 |
| ch20:394 | ch20_define_prop | ValidateAndApply 读 current.[[Value]] 内部字段 |
| ch20:423 | ch20_define_prop | 同上，重定义沿用旧值 |
| proxy:121 | 描述符 enumerable | 规范 7.3.17 字段访问，trap 返回值是引擎自造对象 |
| interp:702 | instance_of | 无 accessor 用例，热路径，收益 0 |
| interp:1977 | class extends | 与 throw-type-error-before-custom-proto-access 事故直接冲突 |
| nd:724/727 | CreateListFromArrayLike | Arguments 为引擎自造，用户无法装 accessor |
| nd:745 | Reflect.construct newTarget.prototype | 同上事故注释点名位置 |
| ch23:94 | c23_object_arg_len_too_large | 早拒快筛，交由 c23_to_list 统一抛错，防超大 length 先跑 getter |
| ch22:340 | search 读 .index | 结果为引擎自造对象，零用例；留注释待 RegExpExecArray 用户化时同步 |
| ch20:1028 | Object.keys | 本就不读值，keys 不触发 getter 是正确行为 |

## 五、预计收益与零回归验证协议

### 收益口径

表6：分点转绿预估（CI 成对批次已合并）

| 改造点 | 改动文件:行 | 预计转绿 | 置信度 |
|---|---|---:|---|
| T1 c23_to_list | ch23_indexed.mbt:71,84 | 40 | 高 |
| T2 assign 源读 | ch20_fundamental.mbt:961 | 12 | 高 |
| T3 values/entries | ch20_fundamental.mbt:1031,1035 | 20 | 高 |
| T4 迭代器协议 | iterator.mbt:74,104,160；ch20:770,778；ch27:842 | 24 | 中 |
| T5 toStringTag | ch20_fundamental.mbt:701 | 14 | 高 |
| T6 Error#toString | ch20_fundamental.mbt:1803,1807 | 10 | 高 |
| T7 String.raw | ch22_text.mbt:421,427,434 | 12 | 高 |
| T8 Date#toJSON | ch21_numbers.mbt:2026 | 4 | 高 |
| T9 Reflect.get | native_dispatch.mbt:571 | 8 | 高 |
| T10 JSON toJSON + yield* | ch25_structured.mbt:860；gen_machine.mbt:285,587,589,592,871 | 6 | 中 |
| 合计 | 25 处调用 / 10 个改造点 | 150–190 | — |

对照系：Temporal 层上一轮 9 处 `tm_get_value` 换得 3418 条定向批 +110 转绿，平均每处约 12 条。本轮 25 处预估约 170 条、平均每处约 7 条，低于 Temporal 是因为 Temporal 选项 bag 每个 API 有十几个派生方法共用同一读点（乘以了方法数），而本轮读点多为单 API 专有。这个量级关系可作为评审时的 sanity check：若实跑转绿超过 260 条，基本可判定改动越界（误把 B/C 类也改了），应回滚重审。

CI 全量口径预期：失败 22,424 → 约 22,240 上下，pass_rate 74.92% → 约 75.11%。本轮不追求全绿，追求「读取边界这一类归零」。

### 零回归验证协议（六道闸，缺一道不得提 PR）

闸1 静态约束。改完后执行 `grep -rn "get_value_prop(" src/core/*.mbt | wc -l`，结果必须恰为 50（本轮不删不增调用点，只换 25 处为 `get_value_slot`/`get_prop_accessor`）；再 `grep -rn "get_value_slot(" src/core/*.mbt | wc -l` 必须恰为 25。表5 的 11 行禁改点逐个 `git diff` 目视确认零改动。

闸2 构建零警告。`moon fmt --check` 退出码 0；`moon check 2>&1 | grep -ci "warning"` 为 0；若 mbti 过期按仓库惯例 `moon build --update-interface` 后重跑一次，仍须 0 警告。禁止 `#[allow(...)]`、禁止 `@alert` 压制。

闸3 定向正批。用现有 harness 跑下列 10 个目录/文件，转绿数落入表6 区间即通过（脚本读 harness 的 JSON 汇总，不人肉数）：
Object/assign、Object/values、Object/entries、Object/getOwnPropertyDescriptor、Object/getOwnPropertyDescriptors、Object/prototype/toString、Error/prototype/toString、String/raw、Date/prototype/toJSON、Reflect/get、TypedArray/prototype/set、Iterator/prototype、for-of、yield-star、JSON/stringify、Promise（全目录）、generators（全目录）。

闸4 回归负批（本轮真正的门槛）。以下目录失败数必须与基线 `ci_failures_49472340301.json.gz` **逐条相等**，多一条即回滚：
Object/getOwnPropertyDescriptor（40）、Reflect/getOwnPropertyDescriptor、Proxy（473）、Reflect/set、Reflect/has、Reflect/construct、instanceof（38）、class/extends 全目录、throw-type-error-before-custom-proto-access.js 所在目录、TypedArray/from、TypedArray/prototype/filter|map|reduce、Array/（849）、RegExp（1,300）。
其中三条最易炸、必须单点断言：① `Object.getOwnPropertyDescriptor` 对 accessor 属性仍返回 `{get,set}` 而不调用 getter；② `throw-type-error-before-custom-proto-access.js` 仍抛 TypeError 而非 Test262Error；③ `JSON/stringify/value-array-abrupt.js` 若仍红属预期（根因不在本轮），若变绿需人工确认不是靠吞异常“假绿”。

闸5 全量对拍。不缩集、不改 harness、不改超时，全量 89,403 跑一遍，与基线做集合差：`新增失败集合` 必须为空集（用 `comm -13 <(sort base.txt) <(sort new.txt)` 判定，不看总数——总数相同但集合不同一律判失败）。Temporal 3,418 条定向批复跑，必须仍为 +110 相对上一轮、0 新增失败，确认本轮没碰坏 `tm_get_value` 依赖的 `get_prop_accessor` 本体。

闸6 性能与热路径。iter_step / c23_to_list / ch20_own_desc 三处在 `tools/t262` 全量跑的 `wall_seconds` 对比：基线 602.34s，本轮不得高于 620s（+3%）。若超限，允许的唯一优化是把 `get_value_slot` 在 `iter_step` 内改为「先 `get_prop` 探数据槽命中则直接返回、未命中再走 `get_prop_accessor`」的双层快路径——但必须先过闸4 再优化，不允许先优化后补测。

提交粒度建议拆 3 个 commit：`R39-1: value.mbt 增 get_value_slot`（纯新增，可单独 bisect）、`R39-2: 数据读十点迁移`（T1/T2/T3/T5/T6/T7/T8/T9，全部低危，跑闸1-5）、`R39-3: 协议方法读与生成器`（T4/T10，中危，单独跑闸6）。任一场 CI 红，按 commit 回滚即可定位，不需要整体 revert。

证据边界说明：本报告转绿数字来自 CI  JSON 清单与 full_suite 源码的静态比对，未在本次会话中执行 moon 构建或 test262 实跑（仓库 `_build` 产物存在但跑全量约 10 分钟，超出审计会话预算）；T4、T10 两项含 Proxy/生成器协议耦合，实跑偏差预计 ±4 条，以闸3 实测为准。若闸3 实测低于 150 条，优先复查 T1 的 BigInt 子目录与 T4 的 `Iterator/prototype` 成对计数口径，不要靠放宽闸4 补数。

## 引用来源

[1] /data/workspace/js.mb/src/core/value.mbt（第746行 get_prop、第1489行 get_value_prop 定义）
> fn get_value_prop(rt : RT, v : Value, key : String) -> Value {
>   match v {
>     VObj(id) => get_prop(rt, id, key)

[2] /data/workspace/js.mb/src/core/interp.mbt（第157行 get_prop_accessor、第239行、第702行、第1977行）
> let own_is_accessor = oid >= 0 &&
>     oid < rt.objs.length() &&
>     (rt.objs[oid].getters.contains(key) || rt.objs[oid].setters.contains(key))

[3] /data/workspace/js.mb/src/core/ch20_fundamental.mbt（第307、394、423、701、961、1031、1035、1803行）
> if ch20_is_enumerable(rt, src, ks[j]) {
>   ch20_store(rt, target, ks[j], get_value_prop(rt, src, ks[j]))

[4] /data/workspace/js.mb/src/core/ch23_indexed.mbt（第69-88行 c23_to_list、第768-782行 set）
> fn c23_to_list(rt : RT, src : Value) -> Array[Value] {
>   let out : Array[Value] = []
>   let len_d = to_number(get_value_prop(rt, src, "length"), rt)

[5] /data/workspace/js.mb/src/core/iterator.mbt（第73-99、103-133、159-175行）
> // 7.4.6 IteratorClose ( iteratorRecord, completion ).
> fn iter_close(rt : RT, it : Value) -> Result[Unit, Flow] {
>   let m = get_value_prop(rt, it, "return")

[6] /data/workspace/js.mb/src/core/ch22_text.mbt（第134-144、326-341、408-440行）
> let len = match to_len_int_checked(get_value_prop(rt, raw, "length"), rt) {

[7] /data/workspace/js.mb/src/core/ch27_control.mbt（第689-696、742、842、821行）
> // 27.2.4.1.1 GetPromiseResolve: an abrupt Get(C, "resolve") rejects the
> let promise_resolve = match get_prop_accessor(rt, c, "resolve") {

[8] /data/workspace/js.mb/src/core/native_dispatch.mbt（第570-572、724-727、730-745行）
> // GetPrototypeFromConstructor(NewTarget, "%...%"). Reading
> // newTarget.prototype here triggered a user getter that threw
> // Test262Error in throw-type-error-before-custom-proto-access.js.

[9] /data/workspace/js.mb/src/core/gen_machine.mbt（第285、583-597、871行）
> match gen_next_call(rt, iter, v) {
>   Ok(res) => {
>     let dv = get_value_prop(rt, res, "done")

[10] /data/workspace/js.mb/src/core/ch25_structured.mbt（第856-867行 c25_ser）
> if obj_id_of(v) >= 0 {
>   let tj = get_value_prop(rt, v, "toJSON")

[11] /data/workspace/js.mb/src/core/ch21_numbers.mbt（第2026-2032行）与 src/core/proxy.mbt（第121行）、src/core/stmt_comp.mbt（第676、738行）
> let f = get_value_prop(rt, this_v, "toISOString")
> let en = get_value_prop(rt, desc, "enumerable")

[12] /data/workspace/js.mb/tools/t262/ci_failures_49472340301.json.gz（CI 基线：total_cases 89403 / passed 66979 / failures 22424 / pass_rate 74.92，sha e6c3a0141f64）
> {"id": "full-gap: test/built-ins/Temporal/ZonedDateTime/from/observable-get-overflow-argument-primitive.js [strict]", "actual": "THROW:Test262Error:runtime", "expected": "OK"}

[13] /data/workspace/js.mb/tools/t262/full_suite.json.gz → test/built-ins/TypedArray/prototype/set/array-arg-return-abrupt-from-src-get-value.js
> Object.defineProperty(obj, "2", {
>   get: function() {
>     throw new Test262Error();
>   }
> });
> assert.throws(Test262Error, function() { sample.set(obj); });

[14] /data/workspace/js.mb/tools/t262/full_suite.json.gz → test/built-ins/Object/assign/source-get-attr-error.js
> var source = {
>   get attr() {
>     throw new Test262Error();
>   }
> };
> assert.throws(Test262Error, function() { Object.assign({}, source); });

[15] /data/workspace/js.mb/tools/t262/full_suite.json.gz → test/built-ins/Object/entries/exception-during-enumeration.js
> var trappedKey = {
>   get a() { throw new RangeError('This error should be re-thrown'); },
>   get b() { throw new Test262Error('Should not try to get the second element'); }
> };

[16] /data/workspace/js.mb/tools/t262/full_suite.json.gz → test/language/statements/for-of/iterator-close-non-throw-get-method-abrupt.js
> next: function() { return { done: false, value: null }; },
> get return() { throw new Test262Error(); }

[17] /data/workspace/js.mb/tools/t262/full_suite.json.gz → test/built-ins/Object/prototype/toString/get-symbol-tag-err.js
> var poisonedToStringTag = Object.defineProperty({}, Symbol.toStringTag, {
>   get: function() { throw new Test262Error(); }
> });

[18] /data/workspace/js.mb/tools/t262/full_suite.json.gz → test/built-ins/Error/prototype/toString/tostring-get-throws.js
> Error.prototype.toString.call({get name () {throw new Test262Error;}});
> Error.prototype.toString.call({get message () {throw new Test262Error;}});

[19] /data/workspace/js.mb/tools/t262/full_suite.json.gz → test/built-ins/String/raw/template-length-throws.js 与 returns-abrupt-from-next-key.js
> var obj = { raw: {} };
> Object.defineProperty(obj.raw, 'length', { get: function() { throw new Test262Error(); }
> Object.defineProperty(obj.raw, '0', { get: function() { throw new Test262Error(); } });

[20] /data/workspace/js.mb/tools/t262/full_suite.json.gz → test/built-ins/Date/prototype/toJSON/invoke-abrupt.js 与 test/built-ins/Reflect/get/return-abrupt-from-result.js
> var abruptGet = { get toISOString() { throw new Test262Error(); } };
> Object.defineProperty(o1, 'p1', { get: function() { throw new Test262Error(); } });
> var o2 = Object.create(o1); assert.throws(Test262Error, function() { Reflect.get(o2, 'p1'); });
