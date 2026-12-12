# M7-R14 — I-002：Temporal 对象模型重建（clause 28）

> 分支 `feat/builtins-temporal`，问题 **I-002（open）**。
> 基线：CI run `48846172520`，50,371 / 89,403 = 56.34%，39,032 失败。
> 本轮有效 CI：见文末「CI 验证」与 `STATE.md`。

## 1. 现象

I-002 在 R13 被穷尽分析选定为最大同根因：**7,764 条失败，占全部失败的
19.9%**，是第二大方向的 6.1 倍。89% 为同一个 `THROW:TypeError:runtime`；
消息级普查中 `builtin … is not implemented` 共 413 条，403 条（97.6%）
来自 Temporal。R12 曾把一份 1,755 行暂存实现接上，7,780 条固定集只
转绿 741 条 —— 但那份实现的 `tm_dispatch` 只有 **12 个 `if m ==` 分支 +
`not_impl` 兜底**，覆盖 test262 要求的 68 个实例方法中的 16 个。

**真根因不是「没有 Temporal」，而是「注册了空壳命名空间，68 个方法
一个都没实现」**：`Temporal` 全局是 object，但 `call_native` 对
`Temporal.*` 名字全部走 `not_impl`，且 `init_ch28_temporal` 从未安装
任何原型方法、getter 或静态方法的描述符。

## 2. 设计（第一性原理 + 高内聚低耦合）

参考 `lumen/crates/lumen/src/temporal.rs`（10,680 行 Rust，ISO-8601
子集、i128 epoch nanoseconds、纯整数 civil-date 算法）的**分层思路**，
用 MoonBit 标准库重写，不逐行翻译。按职责拆成 9 个文件，模块间只经
公开函数交互，任何一层都不碰别层的内部槽：

| 文件 | 职责 |
| --- | --- |
| `ch28_temporal.mbt` | 对象图：命名空间 / 8 个构造器 / prototype 方法表 / getter 表 / `Temporal.Now`；只用 `def` / `def_getter` / `set_method` 安装，属性描述符单一来源 |
| `ch28_temporal_impl.mbt` | 内部槽（NUL 前缀隐藏键）、brand check、ToIntegerWithTruncation、十进字符串比较/除法 |
| `ch28_temporal_getters.mbt` | 8 类 getter 名表、ISO 日历数学（Howard Hinnant 逆算法）、字段读取 |
| `ch28_temporal_iso.mbt` | ISO 8601 字符级扫描器：扩展年、T/t/空格分隔符、`HH` 裸时间、紧凑/冒号 UTC offset、9 位小数、闰秒、注解 key 小写规则；精确 epoch ns（十进字符串，避免 Double 在 8.64e21 丢精度） |
| `ch28_temporal_convert.mbt` | ToTemporalX 三态转换（实例 / ISO 字符串 / 属性包）、Duration 解析、字段比较、AddDuration 日历算术、(秒,纳秒) 对避免 Int32 溢出 |
| `ch28_temporal_options.mbt` | GetOption 语法校验：smallestUnit / largestUnit / roundingMode / overflow / relativeTo |
| `ch28_temporal_static.mbt` | `from` / `compare` / `fromEpoch*` / `Temporal.Now.*` |
| `ch28_temporal_dispatch.mbt` | 方法分派、branding、equals 强制转换、add/subtract、toString / getISOFields |
| `ch28_temporal_generic.mbt` | 按返回形状投影未单列的方法（toXxx / since / until / total），**不留 `not_impl` 兜底** |

所有内部槽经 `tm_hidden` → `ch20_hidden_set` 存放，`[[OwnPropertyKeys]]`
不会暴露；brand check 是 O(1) 的 `rt.objs[id].kind` 比较；`length` / `name`
描述符由 `builtin_attrs.mbt` 的 133 条精确声明表提供（从 test262
`length.js` 期望值机械提取，而非按方法名猜：`since`/`until` 是 1、
静态 `compare` 是 2、`toPlainDate` 是 0）。

## 3. 修复要点（逐族对应 test262）

- **对象图 / 描述符**：`basic.js`、`prop-desc.js`、`branding.js`、
  `length.js`、`not-a-constructor.js`、`subclassing-ignored.js` ——
  8 个构造器 + 31 个原型方法 + 10 类 getter + 静态方法全部注册，
  `new Temporal.X.prototype.m()` 抛 TypeError。
- **ToTemporalX**：`from` / `compare` / `equals` 统一接受实例、ISO 字符串、
  属性包；`equals("2000-05-02")` 不再 TypeError；`monthCode` 非字符串抛
  TypeError；`calendar` 大小写不敏感且空串/非字符串拒绝。
- **ISO 字符串**：`argument-string-*` 全族 —— `+275760-09-13` 扩展年、
  `-000000` 负零拒绝、U+2212 拒绝、小写 `t` / 空格分隔符、裸 `HH`、
  `±HHMM` 紧凑 offset、闰秒 `:60` clamp、9 位小数上限、fractional
  minutes/hours 拒绝、注解 key 大写拒绝、多注解忽略。
- **Duration 语法**：大小写不敏感 `p1y1m1dt1h1m1s`、小数仅允许秒、
  尾部 `T` 无时间单位拒绝、>9 位小数拒绝、重复单位拒绝。
- **选项语法**：`roundingmode-*` / `smallestunit-*` / `overflow-*` /
  `options-wrong-type.js` —— 非法值 RangeError、非字符串 TypeError、
  空对象/函数对象合法；`Duration.compare` 的 calendar units 无
  `relativeTo` 抛 RangeError。
- **算术**：`add` / `subtract` 走 civil-date 平衡 + (秒,纳秒) 对；
  `Duration.compare` 归一化时间单位（1h == 60min）；`Duration.toString`
  按 28.x 折叠 9 位小数尾零。
- **回归测试**：新增 `ch28_temporal_wbtest.mbt`（7 组断言），覆盖
  描述符、构造器、三态转换、equals/compare、日历算术、brand check、
  Now 命名空间。

## 4. 本地验证（章程规则 1：仅参考）

- `moon fmt` / `moon check` 0 warning 0 error，`moon build` 成功；
- 干净 `moon test` 2146/2146（含新增 7 组）；
- 7,764 条 Temporal 固定集：**2,760 转绿**（741 → 2,760，R12 半成品的
  3.72 倍）；
- 12,000 条基线通过用例零回归门禁：**12001 / 12001，failed = 0**（含批次
  自检用例），修复 11 条本地回归 + 4 条 CI 回归后复跑全绿；
  4 条 CI 回归定向批 5 / 5 全绿。

## 5. CI 验证

- 诊断 run `48949826818`（修复前）：53,125 / 89,403 = **59.42%**，
  36,278 失败，75/75 batch、excluded 0、integrity []；
  `close_issue.py` = **2,758 转绿 / 4 新失败**。
  4 条新失败按章程 Step 2 优先级 ① 处理，见第 6 节。
- **最终有效 run `48951356147`**（HEAD `219dfe8`）：
  **53,131 / 89,403 = 59.43%**，36,272 失败，75/75 batch、
  `charter_denominator == measured == 89,403`、
  `excluded_batches: 0`、`integrity: []`；
  `close_issue.py` = **2,760 转绿 / 0 新失败**，
  I-002 `still` 7,764 → **5,004**，`issue_map.py` ORPHANS 0。
  分项：language 27,464/40,984、built-ins **24,826/46,826（+2,760）**、
  annexB 624/1,376、harness 217/217；转绿全部落在 built-ins。

## 6. 回归修复（本地门禁发现的 11 条）

12,000 门禁首轮暴露 11 条回归，逐条读用例后修正，复跑归零：

- `Duration/constructor.js` / `Instant/constructor.js` / `PlainTime/constructor.js`
  等 7 条：构造器经 `call_native`（无 `new`）调用必须抛 TypeError —— 在
  `tm_dispatch` 检测 `tail.length() == 0` 拦截。
- `Duration/invalid-type.js` 2 条：`ToNumber(Symbol)` / `ToNumber(BigInt)`
  是 TypeError 而非 RangeError —— `tm_to_int` 前置类型分支。
- `PlainYearMonth/from/fields-missing-properties.js` 2 条 +
  `ZonedDateTime/from/argument-propertybag-required-prop-undefined-throws.js`：
  属性包必须有至少一个已知字段，且 `year` / `month|monthCode` / `day`
  不得为 undefined —— `tm_plain_from_bag` 前置 required 校验。

## 6b. CI 复核发现的 4 条新失败（Step 2 ①，最高优先级，已修复）

首次 CI 的 `close_issue.py` 给出 4 条「baseline 通过 → 现在失败」：

- `Instant/from/argument-wrong-type.js` [default/strict]：
  空壳时代 `not_impl` 恰好抛 TypeError 蒙混过关；重建后
  `ToTemporalInstant` 对 Number/BigInt 走了 `tm_ns_string` 未抛错。
  修复：`tm_to_temporal("Instant", …)` 只接受 ISO 字符串或同品牌实例，
  其余 primitive（含 undefined/null/Boolean/Number/BigInt/Symbol）
  一律 **TypeError**。
- `Instant/fromEpochMilliseconds/argument.js` [default/strict]：
  `42n` / `Symbol()` 应抛 TypeError，但 `tm_ns_string` 接受了 BigInt。
  修复：`fromEpochNanoseconds` 走 ToBigInt（仅 VBigInt），
  `fromEpochSeconds/Milliseconds/Microseconds` 走 ToNumber
  （仅 VNum；VUndefined → RangeError；BigInt/Symbol/其它 → TypeError），
  与 `non-integer.js` 的 undefined/Infinity/NaN → RangeError 一致。

修复后 4 条定向批全绿、12,000 门禁零回归，重新推送触发最终 CI。

## 7. 遗留（如实登记，不销账）

- I-002 仍有约 5,000 条失败（本地固定集 5,004），集中在 **round / since / until / total 的
  精确平衡与舍入算法**（1,600+）、**ZonedDateTime 的时区 / offset /
  toString 标注**（1,000+）、**order-of-operations 的属性读取顺序**（124）、
  **TemporalHelpers 的严格断言**（150 basic.js）；这些是下一轮的
  同一问题（I-002）深化，不是新问题。
- `ReferenceError:Proxy is not defined` 约 250 条来自 `order-of-operations`
  用例里的 `propertyBagObserver`（Proxy），属 **I-010**，按「一个分支
  只处理一个问题」不在本轮修，如实计入失败。
- `Temporal.Now.*` 在无宿主时钟约束下返回确定性 ISO epoch；
  依赖真实时间的用例仍失败。
- 暂存骨架 `r11_probe_assets/temporal_next/` 的宽松语义（741 转绿来源）
  未被照搬，全部按 test262 断言重写。
