# R20 — Date 语义域（I-014）：现象 → 根因 → 修法 → 验收 → 遗留风险

> 按章程 Step 0→8 还债循环。语义依据 tc39/ecma262 main 的 7.1 / 21.4 /
> B.2.3 与 21.4.5 TimeClip；一致性依据 test262 main。
> CI 口径以 `test262-full.yml` 75/75 batch 全量 run 为准，本地定向批仅作参考。

## 一、选债（Step 2）

`pick_debt.py --manifest ci_failures_49070065679.json.gz` 在 ③ 判据下
唯一命中 **I-014（393 条失败、91.1% 单 actual、score 358）**；原始条数
最大的 I-019（6,008，purity 67.4%）与 I-016（5,709，72.3%）是多根因桶，
按章程不可选。I-014 账本定义是「Date 系统时钟与时区」，实际是 Date
抽象操作的成片语义缺口，符合「最大同根因」实质。

## 二、根因复现（Step 3）

对 393 条跑定向消息探针（1:1，393/393 行），归一化后：
`length descriptor value should be N` 64 条、setter 参数/异常/NaN 顺序
约 130 条、Date.UTC/构造器/TimeClip 约 60 条、toJSON/toUTCString/
toTemporalInstant 等未注册方法约 60 条。逐条读源码与规范后定位 6 个根因：

1. **clause 17 / builtin_length_of**：Date.prototype 的 `length` 靠
   method-name 表兜底为 1，而 get* 应为 0、setFullYear 3、setHours 4、
   setMonth 2 等；37 个 `verifyProperty` 用例因此失败。
2. **7.1.3 ToNumber 的 Flow 丢失**：`to_number` 是历史遗留的非抛出投影，
   `to_primitive` 把 `Err(_)` 折叠成字符串，用户 `valueOf` 抛出的
   Test262Error 被吞掉（arg-to-number-err、coercion-errors、A4_T0~T6）。
3. **21.4.4.x setter 顺序与 NaN 语义**：规范要求先读 [[DateValue]] 到局部
   t，再按序 `? ToNumber` 全部参数；若 t 为 NaN 返回 NaN 且**不写回**
   （即使 valueOf 钩子内部 setTime(0) 改了 [[DateValue]]，该改动须保留）。
   原实现用 `[1970,0,1,...]` 兜底并算出具体时间写回。
4. **21.4.5 TimeClip / MakeDay / MakeTime / MakeDate**：原实现用 Int32
   中间量 + 无 TimeClip，`NaN`/`Infinity` 参数被 `to_int()` 变成 0，
   年份 0..99 的 +1900 偏移缺失，`-0` 未归一，±8.64e15 边界未裁剪；
   单参数 `new Date(dateObj)` 未读 [[DateValue]] 而走 ToPrimitive 兜底。
5. **21.4.4.37 toJSON**：旧实现直接返回 ISO 串，缺 ToObject(this) →
   ToPrimitive(number) → 有限性检查 → Invoke(O,"toISOString") 的可观测
   调用链；普通对象接收者被拒。
6. **未注册方法**：`toUTCString`（21.4.4.40）、Annex B `toGMTString`
   别名（B.2.3.3）缺失。

## 三、修法

- `src/core/builtin_attrs.mbt`：新增 `date_lengths` 精确声明表（48 项，
  dispatch 全名 → length），置于通用 method-name 表之前。属规范声明数据，
  不读测试期望值、不改期望值。
- `src/core/ch21_numbers.mbt`：
  - 新增 `ch21_date_to_number`（Result 通道，Symbol/BigInt 抛 TypeError）、
    `ch21_time_clip`/`ch21_trunc_d`、`ch21_days_from_civil_d`（Double 域）、
    `ch21_make_date_components`（MakeDay+MakeTime+MakeDate+TimeClip，
    全部组件先 ToIntegerOrInfinity 再运算）、`ch21_date_args_to_ms`
    （七参数按序 `? ToNumber` + 0..99 年份偏移）。
  - 重写 `ch21_date_setter`：Result 通道 ToNumber、t-NaN 提前返回不写回、
    非有限参数写 NaN、结果 TimeClip。
  - 重写 `ch21_new_date` 单参/多参分支与 `ch21_date_static("UTC")`，
    复用同一算法；单参对象优先读 [[DateValue]]，其余 ToPrimitive("string")
    后 ToNumber/parse，异常传播。
  - `ch21_date_method` 新增 toUTCString 分支；toJSON 改走
    ToPrimitive(number) + Invoke(O,"toISOString")；`init_ch21` 注册
    toUTCString 与 toGMTString 别名。

零新增 `pub` 符号、零第三方依赖、零 FFI、零 test262/harness 改动、
零分母/期望值变更。

## 四、验收

- 本地（仅参考）：`moon fmt --check` / `check` / `build` / `test`
  **2155/2155**、0 warning；四道门禁全绿。
- I-014 定向批 393 条：**327 转绿 / 66 失败**（+1 条 runner 汇总行），
  剩余见「遗留风险」。
- **Regression 处理**：两次门禁分别暴露「假通过转正例」1 条
  （`Date/UTC/non-integer-values.js`，MakeDay 未对 year/month 截断）与
  1 条（`annexB/.../toGMTString/value.js`，注册 toUTCString 后别名缺失），
  均按规范条款补根因修复，重跑 12,000 条零回归批 `12001/12001`，
  未按用例名硬编码。
- **CI 终局复核**：run `49073161804` = **58,456 / 89,403 = 65.38%**，
  75/75 batch、`excluded_batches: 0`、`integrity: []`；相对 R19
  `close_issue.py` = **352 转绿 / 0 新失败**，`issue_map.py` ORPHANS 0，
  常规 MoonBit CI `49073162172` success；**I-014 393 → 49（344 转绿）**。
  中间 CI `49072383392` 曾带出 8 条「假通过转正例」regression
  （setFullYear 的 NaN→+0 规范分支、Date.UTC 缺省月 +0），按条款修根因
  后重跑 CI 归零。有效基线 `ci_failures_49073161804.json.gz`。

## 五、遗留风险（如实入账）

1. I-014 未清零（CI still 49），**不标 fixed、不销账**：
   - `toTemporalInstant` 18 条：ES2026 新增方法，需要 Temporal.Instant
     对象与 `epochNanoseconds` BigInt 语义，涉及 ch28，留下一轮独立处理。
   - setter `arg-*-to-number` 约 20 条：参数 ToNumber 的可观测细节
     （valueOf 调用参数/this、部分字符串数值解析）。
   - 年份/格式化边界（negative-year、format、toDateString）约 14 条。
   - toJSON 调用链 5 条、Date.parse 边界与 A4/A6 老用例约 8 条。
2. `new Date` 单参 ToPrimitive 用 hint "string"（让 ordinary 走
   toString→valueOf），@@toPrimitive 收到 "string" 而规范无 hint 时为
   "default"；若后续出现该可观测差异需补 hint 语义。
3. 引擎把本地时区固定为 UTC、系统时钟固定为 2023-11-14T22:13:20Z，
   这是章程允许的确定性嵌入，不能靠"接真实时钟"刷通过率。
4. 本轮只动一个 ID 的语义域；`pick_debt` ③ 下一轮仍会在剩余 20 个
   open 里重算，不预设结论。
