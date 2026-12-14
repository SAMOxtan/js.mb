# R25：Array.prototype 单路径重建 + 验证方法论重构

## 1. 现象

CI run `49194365590` 的 I-016 余额 5,083 条中，`test/built-ins/Array/prototype`
占 1,824 条固定集（R27 定向批）。它们不是彼此独立的小毛病，而是同一个
架构缺陷的投影：引擎把 Array.prototype 方法拆成「真 Array 走
`ch23_indexed.mbt` 的密集 `elems` 快路径」与「其它 receiver 走
`array_like.mbt` 泛型路径」两套实现，两套语义不一致。

## 2. 根因（按 ecma262 条款）

| # | 条款 | 缺陷 |
| --- | --- | --- |
| 1 | 10.4.2.2 / 10.1.10 | 密集 `elems` 用 VUndefined 同时表示「值为 undefined」与「不存在该属性」；`delete`、数组字面量省略项、`new Array(n)` 都未标记 hole |
| 2 | 10.1.8.1 | 密集槽上的 own data property 不能遮蔽原型链 accessor；`props.contains` 看不到 elems |
| 3 | 7.3.20 | `ArraySpeciesCreate` 被写成「非 Array 也读 constructor/@@species」，且未真正 Construct 自定义构造器 |
| 4 | 7.3.5 | `CreateDataPropertyOrThrow` 是无失败写入；目标上已存在 non-configurable 属性时未抛 TypeError |
| 5 | 7.3.4 | `Set(O,P,V,true)` 用 PutValue 语义，sloppy 模式下静默吞掉 non-writable 写入 |
| 6 | 7.1.4 / 7.1.5 | `ToNumber` / `ToIntegerOrInfinity` 走 `to_primitive` 的非抛错投影，用户 valueOf/toString/Symbol 的 abrupt 被吞成字符串 |
| 7 | 23.1.3.1 | `concat` 未实现 `IsConcatSpreadable`，把数组参数整体当单个元素追加 |
| 8 | 23.1.3.4 | `copyWithin` 用缓冲快照代替单向逐步 HasProperty/Get/Set，违反方向规则与可观察顺序 |
| 9 | 23.1.3.8/9/14/15 | `find` / `findIndex` / `findLast` / `findLastIndex` 错误跳过 hole；规范不调用 HasProperty |
| 10 | 23.1.3.x 全部 | **一次性 `span` 稀疏上界假设「索引 ≥ span 必为 hole」**，但 getter 可在遍历中安装更高索引属性、Array.prototype 可中途获得 accessor；lumen 从不跳过，逐次 HasProperty |

第 10 条是最后才穿透的横切根因，也是本轮最大的杠杆。

## 3. 修复方式（一次性分层重建，不逐例补丁）

- **值层**（`value.mbt`）：`Obj` 增加 `holes : Map[String, Bool]`；`get_prop` /
  `set_prop` / `delete_prop` / `own_keys` / `has_prop` / `spec_has_own_prop`
  统一以 hole 集为「存在性」唯一真源；显式 `Object.defineProperty` 安装的
  属性优先于 hole 标记。
- **抽象操作层**（`array_like_generic.mbt`，新建）：
  `array_like_get` / `has` / `set` / `set_throw` / `cdp` / `delete_or_throw` /
  `species_create` / `to_number_checked` / `to_integer_checked` 六件套，
  全部经公开接口交互，不跨层摸 arena 内部。
- **分派层**（`ch23_indexed.mbt`）：删除 584 行密集快路径，
  `call_array_method` 改为 `RequireObjectCoercible → ToObject → 单一
  call_array_like_method`。
- **有界动态扫描**：`array_like_scan_upper` 用 `min(clamped,
  max_dense_elems())` 取代 `array_like_max_index` 的「保证缺失」语义；
  所有 23.1.3 循环仍逐次调用 HasProperty，显式上限是宿主工程限制而非语义捷径。
- **构造器/字面量**：`new Array(n)` 与 `[,,,]` 的省略项都产生 hole，
  不产生 own property。

## 4. 方法论反思（本轮最重要的产出）

**① 假勤快的验证循环**：本轮前期跑了 10+ 次 2,512 条全定向批（每次
约 260 s）、10+ 次 2,842 条全套单测、2 次千条级消息普查（约 1,500 s），
而每次改动平均只影响 10–160 条。总耗时 >80% 是重复全量验证。

**② 只匹配关键字**：按 `testResult !== true` / `Expected SameValue(X,X)`
这类断言名聚类得到 30 个零信息量桶，无法定位根因。有效路径是
「读用例源码 → 对照 lumen 抽象操作 → 对照 ecma262 条款」，本轮直到
中段才采用，属顺序错误。跨族同编号（`-1-8` / `-1-9` / `-2-18` 等）
才是高杠杆信号。

**③ 补丁式修补**：`species_create` 改 3 版、`copyWithin` 改 2 版、hole
语义打 4 处补丁。第一步就该精读参考实现的完整层并列出抽象操作清单，
一次性设计分层。

**④ 哨兵建立太晚**：1,600 条分层哨兵在中段才建，随即抓到 3 条真实回归
（Atomics/concat、Object.defineProperty/hole、既有 Date 项）。应在第一次
大改之前建立。

**⑤ 重构前无快照**：一次区间替换误删了 `array_like.mbt` 的 10 个函数，
靠 HEAD worktree 的函数块 + 重放局部修改才恢复。**结构性替换必须先做
可回滚快照**，且替换后立即 `moon check`，不能堆叠多个替换再一次性编译。

## 5. 落地的改进（工具化，不靠自觉）

- `tools/t262/incremental.py`：从失败集做确定性分层抽样（每族均匀取
  代表，非取头部），支持 `--focus` 显式注入待验用例；生成小批 MoonBit
  测试文件。
- **验证漏斗**：`moon check`（秒）→ 增量批（111 条 / 17–50 s）→
  `--focus` 批（58 条 / 22 s）→ 收尾时一次全定向批 + 哨兵。
  相比「每次改动都跑 260 s 全批」加速 5–15 倍。
- **工作区单一批纪律**：`-p host` 会跑 `src/host` 下所有批文件；
  漏斗生效的前提是只保留当前一批，其余移出。
- **哨兵常住**：1,600 条分层抽样覆盖 62,638 条基线通过用例，
  每次收尾必跑。

## 6. 数字（本地，仅参考）

- 定向集 1,824 条：**1,076 转绿 / 748 仍失败 / 0 regression**
- `moon fmt` / `moon check`：0 warning、0 error
- `moon test`：**2,842 / 2,842**
- 1,600 条哨兵：仅 1 条失败
  `test/built-ins/Date/prototype/setDate/arg-to-number.js [strict]`，
  经 HEAD 干净 worktree A/B 确认是既有问题，非本轮引入。
- 中间态回归：20 条（`copyWithin` / `fill` 的 `return-abrupt-from-*`），
  根因是重建时漏重放 `checked` 转换补丁，`--focus` 批 22 s 定位并清零。

## 7. 章程口径

**本轮没有新 CI run**，唯一有效汇报口径仍是 run `49194365590`：
**62,638 / 89,403 = 70.06%**。本地全绿不构成销账；I-016 仍 `open`，
open 总数 20、fixed 6、blocked 0。分母 89,403、排除项、测试文件与
harness 均未改动。剩余 748 条中约 79 条属 `resizable-arraybuffer`
能力域（`CreateRabForTest` 等 harness + Resizable ArrayBuffer 引擎支持，
归入 I-008），约 30 条属迭代器惰性视图，其余为各方法的长尾边界。
