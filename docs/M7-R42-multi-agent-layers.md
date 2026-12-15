# R42 · 多子智能体分层归因与横切层一次性修复

## 现象

R41 终局 CI `49526364457` = 67,597 / 89,403 = **75.61%**，失败 21,806。
此前每轮 100–400 条的提升来自「按目录/断言名聚类 + 逐例补丁」，
验证成本 >80% 花在重复全量定向批。用户要求改为「多个深度研究子智能体
各自分析至少 100 个失败用例并给出修复方案，主流程只负责实现与重跑」。

## 方法

1. 从基线 gz 按能力域切出 **6 份互不重叠、每份 200 条** 的分层抽样清单
   （`plan_temporal/syntax/datablock/text/module/class.json`），共 1,200 条，
   互斥重叠 0。
2. 6 个只读研究子智能体并行精读官方用例源码 + 引擎源码，逐条归因到
   最小抽象操作层，产出函数级修复契约、条款号、可观测序列、零回归红线。
3. 主流程按「高把握 / 局部 / 零漏拒风险」排序实现，不按目录打补丁。

## 根因与修复（本轮落地）

| 层 | 根因 | 修复 |
|---|---|---|
| 7.1 转换通道 | `to_number_checked` / `to_string_checked` 用非抛出投影 `to_primitive`，把 getter / valueOf / toString 的异常吞成字符串或 NaN | 改走 `to_primitive_input` 的 Result 通道；25 个内建算法调用点从 `to_number` 切到 `to_number_checked` 并传播 Flow |
| 27.1.3.1 Wrapper | `Iterator.from` 的包装对象被做成 Iterator Helper 相位状态机，每次新建 WrapProto | 新增 Realm 级 `%WrapForValidIteratorPrototype%`；wrapper 只持有 `[[Iterated]]`；next/return 按 27.1.3.1.x 四步原样返回，不读 done/value、不缓存 phase |
| 12.5 Hashbang | 词法层无 `#!` 分支，文件首 hashbang 被误拒 | `scan_tokens` 在注释分支前、且仅 `pos==0` 时消费到行终止符，不产 token |
| 22.2.1.1 修饰符 | `regex_static_error` 的 `(?` opener 白名单不含内联修饰符 | 新增 `regex_inline_modifiers_ok`：add/remove 段限 i/m/s、整段码点不重复、必须以 `:` 收口；不放宽其它早错 |
| 9.1.?? GetPrototypeFromConstructor | `tm_new_from_constructor` 用 `get_func_prop` 直读 props，吞掉 `prototype` accessor 的 abrupt completion | 改走 `get_prop_accessor` + `Result[Value, Flow]`，3 个调用点传播 |
| 28.x 标识文法 | `tm_calendar` 非字符串直接 RangeError；ZonedDateTime 的 tz 非字符串静默降级 UTC | `to_string_checked` 后按 `tm_calendar_value_ok` / `tm_time_zone_name_ok` 校验，Symbol→TypeError、非法→RangeError |
| 28.x ISO 解析 | 注解分支丢弃 `tm_iso_annotations` 返回的消费位置 | 校验 `end == s.length()`，否则 trailing characters |
| 25.5 命名空间 | `Atomics` 注册缺 wait/notify/waitAsync/pause，导致 typeof/描述符/name 全红 | 注册补齐 4 个 intrinsic（不改 wait/notify 的调度语义，属 I-013） |

## 验证（本地，仅供参考）

- `moon fmt --check` / `moon check`：0 warning、0 error；`moon test` 2843/2843。
- 6 域 1,200 条验收集：39 条转绿、0 集外新增失败（分层抽样命中率有限，
  不代表整族收益）。
- 负例门禁 `--neg-watch`（domain regexp/RegExp/comments）：801 条
  expected=SyntaxError:parse，184 条 RED **全部为基线已失败**，
  **基线绿灯→真回归 0**；证实放宽内联修饰符未打穿 loose-matching 负例。
- 全域对拍 9,152 条（4×2288）：**真实新增回归 0**、绿灯变红 0、
  4,000 条抽样失败集内 **339 条转绿**（8.48%，外推约 1,848 条）。
- 三道门禁 `verify_charter.py`（分母 89,403、排除项合规）、
  `verify_async_shim.py`、`p2/verify.py` 全绿；420 s 超时、测试文件、
  harness、排除项（仅 staging 2,769 + intl402 6,842）、分母均未改。

## 子智能体结论摘要（未落地的按依赖序进入下轮）

- **Temporal 200**：4 高把握族 154 条（标识符文法 51 / ISO 解析 50 /
  边界精度 37 / 原型 abrupt 16），契约 C1–C7，保守 136 / 上限 171。
  本轮落地 C1、C2 部分、C3 注解闸；C4 极限日、C5–C7 后置。
- **语法 200**：F1 内联修饰符 63、F3 Hashbang 9、F2 属性转义 37；
  F16 启发式中风险须换精确判定，F2 严禁「查不到属性名就放行」。
- **DataBlock 200**：抽样中 Atomics 162（其中 51 属 I-013 阻塞唤醒）；
  `call_atomics` 只实现 10 个操作且 brand 检查顺序反；整层块表见
  `docs/RESEARCH-R42-i008-datablock.md`（预计 1,250–1,550 条）。
- **Text 200**：编译表示层压扁 flags 与匹配状态是 106 条主根因，需
  编译/匹配/结果/符号协议四个单一入口，属整层重建、风险最高。
- **Module 200**：范围校正为 `test/language/eval-code/direct`，185 条
  共享 direct-eval `EvalDeclarationInstantiation` 缺宿主上下文；需
  `HostEvalContext` 单一入口，预计 197–200 条，是下一轮最大杠杆。
- **Class 200**：生成器/异步生成器协议 67 条为最大共享面，计算属性名
  18、静态块 12；不得重写私有 brand。

## 限定

CI 完整套件为唯一汇报口径。本轮本地绿灯与外推均不作销账依据；
`close_issue.py` 相对新 CI 失败清单对账后才更新 ID 余额与通过率。
