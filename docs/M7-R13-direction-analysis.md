# M7-R13 — 重新深度分析：选「一次能吃下最大」的改进方向

> **本轮是方向分析轮**，无代码改动、无新 CI 成绩。
> 有效基线不变：CI run `48846172520`，50,371 / 89,403 = 56.34%，
> 失败 39,032，`excluded_batches: 0`、`integrity: []`。
> 所有结论落盘于本文件、`STATE.md`、`ISSUES.md`（I-002 条目）。

## 0. 结论

**选 I-002：Temporal 全命名空间完整实现（7,764 条，占全部失败的 19.9%）。**

它是唯一一个同时满足以下五点的方向：

1. **规模是第二名的 6.1 倍**（7,764 vs for-await-of 约 1,265）；
2. **失败原因是纯能力缺失**，不是语义错误：89% 为
   `THROW:TypeError:runtime`，消息级普查中
   `builtin '…' is not implemented` 的 **269 / 276 = 97.5%** 来自 Temporal；
3. **不需要任何新宿主能力**：7,764 条 `features` 全是 `[Temporal]`、
   `flags` 全为空、`mode` 只有 default/strict 各 3,882 条、
   `includes` 只有 `temporalHelpers.js` / `compareArray.js` /
   `propertyHelper.js`（runner 已注入）；
4. **不需要外部数据表**：不像 `\p{…}` 需要内置 Unicode 属性表，
   也不像 ZonedDateTime 的 IANA 时区需要外部数据（test262 绝大多数
   ZonedDateTime 用例使用 `UTC` / 固定 offset 字符串）；
5. **不会引入「放宽语法暴露 Early Error」类 regression**（R1/R2/R3/
   R4b/R5 反复踩过的坑）——它是新增内建算法，不动 parser、不动
   Early Error 集合、不动测试宿主。

预期单轮完整落地的收益 **7,000+**，超过历史最佳单轮
（R11 迭代器协议 +6,190）。

## 1. 方法论修正：上一轮为什么选小了

R12 用「消息级普查 + 穷尽源码扫描」找到了 AsyncGenerator 对象层
（并集 4,469），但只拿到 **998 转绿**。两个方法论错误：

- **错误 A：把「并集大小」当成「一次能吃下的量」**。4,469 条并集里
  混了三层能力（27.6 对象层、for-await-of 语法层、
  AsyncFromSyncIterator / async hint 迭代层）。修最薄的那一层，
  只能吃下属于它的 998 条。
- **错误 B：用半成品的实现量否定方向本身**。R12 把暂存的
  1,755 行 Temporal 实现接上，7,780 条固定集只转绿 741 条，
  于是判定「Temporal 不是巨量方向」。但**那是那份实现的覆盖度，
  不是方向的上限**：`ch28_temporal_dispatch.mbt` 的 `tm_dispatch`
  只有 **12 个 `if m ==` 分支**，尾部直接 `not_impl(rt, name)`；
  而 test262 的 Temporal 用例覆盖 **68 个不同实例方法 + 11 个静态方法**。
  16 / 68 的覆盖率拿到 741 条，恰恰说明方向是线性可补的。

本轮改用三个可证伪指标：**单一失败原因纯度**、**所需新增能力单元数**、
**是否依赖宿主/外部数据**。

## 2. 穷尽数据

### 2.1 「单一 actual 纯度 ≥85%」的大目录（成片性指标）

对 39,032 条失败按四级目录 × `actual` 交叉，规模 ≥300 且纯度 ≥85%：

| 目录 | 失败数 | 主 actual | 纯度 |
| --- | ---: | --- | ---: |
| Temporal/ZonedDateTime | 1,554 | TypeError:runtime | 90% |
| Temporal/PlainDateTime | 1,346 | TypeError:runtime | 91% |
| **for-await-of** | **1,142** | SyntaxError:parse | **100%** |
| Temporal/PlainDate | 1,114 | TypeError:runtime | 89% |
| Temporal/Duration | 922 | TypeError:runtime | 93% |
| **RegExp/property-escapes** | **900** | SyntaxError:parse | **100%** |
| Temporal/PlainYearMonth | 864 | TypeError:runtime | 87% |
| Temporal/PlainTime | 830 | TypeError:runtime | 90% |
| Temporal/Instant | 756 | TypeError:runtime | 93% |
| Object/defineProperty | 491 | Test262Error:runtime | 96% |

**Temporal 八个子类合计 7,764 条，且 90% 左右都是同一个 TypeError。**
`Object/defineProperty` 491 条虽然纯度 96%，但消息是分散的断言差异
（`verifyProperty` 细节），不是单一可补能力。

### 2.2 消息级普查（runtime，2,250 条分层样本）

`message_probe.py --n 6000`（本轮取前 2,250 条已产出部分，
1,950 条带消息）：

| 归一化消息族 | 样本数 |
| --- | ---: |
| 其它 runtime（断言细节分散） | 607 |
| **Temporal `builtin … is not implemented`** | **403** |
| `Expected SameValue(…)` | 347 |
| `Expected a X to be thrown but no exception` | 255 |
| `undefined is not a function` | 223 |
| 全局 `is not defined` | 105 |
| **非 Temporal 的 `is not implemented`** | **10** |

关键结论：**「内置方法未实现」这一整类几乎完全等于 Temporal**
（403 / 413 = 97.6%）。除 Temporal 外，引擎的内置分派基本齐全，
剩余失败是语义精度问题，不是方法名缺失。这排除了
「批量补内置分派就能吃下几千条」的假设。

`is not implemented` 的 Temporal 构造器分布（样本）：
ZonedDateTime 46、PlainDateTime 41、PlainDate 32、PlainTime 27、
Duration 27、PlainYearMonth 26、Instant 25、PlainMonthDay 7。

全局未定义族（样本）：Proxy 41、AsyncDisposableStack 8、
ShadowRealm 2、DisposableStack 2、SuppressedError 1。
放大到全量，Proxy 族约 975 条（与静态源码引用统计 975 吻合）。

### 2.3 parse 全族普查（1,800 / 4,389，放大系数 2.44）

| parse 根因 | 样本 | 放大全量 | 主要去向 |
| --- | ---: | ---: | --- |
| `for await` 语法（`expected '(' but found 'await'`） | 519 | **~1,265** | for-await-of 484 |
| `\p{…}` Unicode 属性转义 | 414 | **~1,009** | property-escapes 354 + unicodeSets 54 |
| module goal（`X declarations are only allowed in module code`） | 346 | **~843** | dynamic-import 135 + import-defer 80 + top-level-await 34 |
| 其它 parse（using / await-using / 赋值目标…） | 271 | ~660 | — |
| computed 属性名 `invalid property name '['` | 81 | ~197 | class 两处 52 |
| regexp modifiers | 50 | ~121 | — |
| import attributes | 37 | ~90 | dynamic-import |

### 2.4 候选方向打分（按「理论上限 × 达成厚度」）

| 方向 | 理论上限 | 单一原因纯度 | 所需新增能力 | 厚度判定 |
| --- | ---: | --- | --- | --- |
| **Temporal 全命名空间** | **7,764** | 89% / not_impl 97.5% | 8 类 ISO-8601 算法、68 实例 + 11 静态方法；**无宿主/外部数据依赖** | 厚但**边界封闭、线性可补** |
| for-await-of 语法 | ~1,265 | 100% | 一个产生式 + async hint 迭代求值（可复用 R12 的 AsyncGenerator 对象层） | 薄，但绝对量仅第 2 |
| RegExp `\p{…}` | ~1,009 | 100% | 内置 Unicode 17 属性表；零第三方依赖 + 禁止代码生成外挂下必须手写数据 | **数据厚度最高**，达成难度与量不匹配 |
| Proxy 全局 + traps | ~975 | 高（ReferenceError） | 13 种 trap + invariants + revocable | 中 |
| module goal / import | ~843 | 100% | module goal 分派 + import-defer / attributes / TLA | 中，且分散在 4 个子能力 |
| computed 属性名 | ~197 | 100% | parser 一处 | 薄但量小 |

**只有 Temporal 能把单轮收益推到 6,000 以上。**

## 3. 可达性验证（排除「看起来大但做不到」）

对 7,764 条 Temporal 失败逐条读 frontmatter：

- `features`：7,764 条全部为 `[Temporal]`（叠加 Symbol 584、
  BigInt 342、arrow-function 318 等已实现特性）；
  只有 20 条带 `Intl.Era-monthcode`。
- `flags`：**全部为空** —— 没有 `async` / `module` / `raw` / `onlyStrict`，
  不需要 `$DONE`、`$262` agent、module fixture 或顶层 await。
- `mode`：default 3,882 / strict 3,882，runner 已原生支持。
- `includes`：`temporalHelpers.js` 2,986、`compareArray.js` 694、
  `propertyHelper.js` 92，全是 test262 自带 harness，
  runner 的 `full_harness` 已注入，不需改宿主。
- `ReferenceError:runtime` 只有 148 条（1.9%），集中在
  `order-of-operations.js`（用例内引用了未定义的局部符号），
  属实现细节，不是宿主契约缺口。

**结论：这 7,764 条完全落在现有 runner 能力范围内，补引擎实现即可直接跑。**

## 4. 「一次做到位」的实施方案（不做 741 那种半成品）

暂存骨架 `r11_probe_assets/temporal_next/`（1,755 行）里
`tm_civil_from_days` / `tm_days_from_civil` / `tm_dec_cmp` /
`tm_parse_iso_parts` / `tm_pad` 等纯函数可复用；但**必须废弃
「12 个 if + not_impl fallback」的分派结构**，改为：

1. **抽象操作层**（`ch28_temporal_ops.mbt`）：按 ecma262 clause 28
   实现 ISO Date/Time 记录、epoch nanoseconds 的十进字符串算术
   （避免 Double 精度丢失）、`ISODateToEpochDays` / `BalanceISODate` /
   `AddDuration` / `RoundDuration` / `DifferenceISODateTime` /
   `ToTemporalInstant` / `ParseTemporalInstantString` 等。
   整数/字符串域运算，零 FFI、零第三方依赖。
2. **8 个构造器 + 属性包转换**（`ch28_temporal_ctor.mbt`）：
   Instant / PlainDate / PlainDateTime / PlainTime / PlainYearMonth /
   PlainMonthDay / Duration / ZonedDateTime，统一走
   `ToTemporalX` + 范围校验 + `GetOptionsObject` 读取顺序
   （`order-of-operations.js` 族要求严格的读取次序）。
3. **方法全表**（`ch28_temporal_methods.mbt`）：68 个实例方法 +
   11 个静态方法 + `Temporal.Now.*`，**不留 `not_impl` fallback**；
   每个方法按 `since`(982) → `until`(976) → `round`(546) →
   `toString`(510) → `equals`(476) → `add`(444) → `subtract`(440)
   → `with`(282) → `total`(148) 的失败规模顺序实现。
4. **ZonedDateTime 子类**（1,554 条，最大）：按规范用
   固定 offset / `UTC` 时区路径覆盖 test262 主体；IANA 命名时区
   只需实现 `UTC` 与 offset 字符串，不引入外部时区库。
5. **分派与注册**（`native_dispatch.mbt` / `ch28_temporal.mbt`）：
   单一 `Temporal.` 前缀路由，`init_ch28_temporal` 安装全部
   prototype 方法、`length` / `name` 描述符与 getter 集合
   （`prop-desc.js` / `length.js` 族）。

架构保持不变：pure ops / ctor / methods / dispatch 四层各自独立，
共享操作只经公开接口，单文件控制在 800 行内，公共接口带文档注释。

## 5. 验收条件（可验证，不降标准）

- 以 `tools/t262/ci_failures_48846172520.json.gz` 为唯一有效基线；
- `emit_ids.py --ids` 生成 7,764 条 Temporal 固定集，
  本地定向批的转绿数逐子类上报（Instant 756 → PlainDate 1,114
  → … → ZonedDateTime 1,554），不达全绿不收尾；
- 12,000 条基线通过用例零回归、干净 `moon test` 2139/2139、
  `moon fmt/check/build` 0 warning、六门禁 + async shim 全绿；
- CI 全量 75/75 batch、`excluded_batches: 0`、
  `charter_denominator == measured == 89,403`，
  `close_issue.py` 的 `newly failed = 0`、I-002 的 `still` 归零则销账；
- 不改任何 test262 文件 / harness，不加 skip/xfail，不动分母。

## 6. 遗留风险（如实登记）

- ZonedDateTime 的 1,554 条里含 `getTimeZoneTransition` /
  DST 相关用例；若 test262 使用命名 IANA 时区且要求真实转换表，
  零依赖约束下需要内置最小 TZif 数据，可能需要单独一轮。
- `temporalHelpers.js` 的 2,986 条用例大量使用
  `assertDuration` / `assertPlainDate` 等 helper，
  对 ISO 字符串格式、calendarName / 临界标注的输出精度要求极高，
  `toString` 的 510 条是主要精度风险点。
- 20 条 `Intl.Era-monthcode` 依赖 ECMA-402 的 era/monthCode 数据，
  按章程不在 intl 排除范围内（它们在 `test/built-ins/Temporal`），
  须如实计 failed 或按规范最小实现。
- 暂存骨架里 `tm_dispatch` 已实现方法的语义精度不足
  （741 转绿中有相当部分来自 `toString`/`equals` 的宽松实现），
  复用时必须逐条用 test262 断言校准，不能照搬。
