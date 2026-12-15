# R32 — 方法论反思、杠杆点重估与整层重建路线

## 一、反思：为什么单轮提升小

对近 47 轮做结构复盘，净增中位数仅 +12；超过 500 的 4 次
（+8,319 / +1,127 / +794 / +542）**全部是按 ECMA 子句整层重写**，
没有一次来自逐例补丁。零贡献耗时集中在：

| 环节 | 结构占比 | 对通过率的贡献 |
| --- | --- | --- |
| 本地 1143 条全定向批连跑 11 轮 | 约 77 分钟纯空转（后 4 轮增量 0） | 0 |
| CI 249 job 各装工具链、拉包、解包 | 498 次进程启动 × 约 2.8 s tarball | 0（测量成本） |
| 每 chunk 一次 `moon fmt \|\| true` | 498 次空转 | 0 |
| 编译 24.6 s 冷 / 17.2 s 热、对账落盘 <1 s、三门禁约 21 s | 必须保留 | 间接 |

run `49431575135` 的 625.5 s / 142.9 cases/s 关键路径无气泡；
吞吐比 75 批时代低约 3.5 倍的根因是进程启动数，不是引擎慢。

**结构性根因三条**

1. `pick_debt.py` 用 `n × purity` 挑软柿子，把占 61% 失败但纯度低的
   I-019 一票弃选，也曾把 R31 里反向 +160 的 I-007 排第一。
2. **定向集只装「当前红 id」** → 负例与邻域绿在数学上不可见。
   这是 R31「本地 900 条全绿、CI 却漂移约 11%」的病根，
   也是「负例假绿转正例」反复出现的机制性原因。
3. 18 分钟一轮的反馈周期逼人只改单个分支，不敢做整层重建。

## 二、改进（已定为本轮及后续纪律）

- **选债可计算化**：`EV = n × P_close × (1 − 0.5R) / C`，`P_close` 由
  纯度 / 六级集中度 / 近 5 轮稳定度加权，`R` 为域内负例密度，
  `C = 20 + T_probe + T_edit + G4 预估秒数`；连续 2 轮
  EV 实现率 < 0.2 即冻结该簇、禁止第三次 CI，强制合债。
- **七道门最小充分验证**：G0 分母 → G1 契约 → G2 单测 → G3 探针 →
  G4 三方定向（红 ∪ 负例 ∪ 邻域，≤800 条 / 90 s）→ G5 变异熔丝 →
  G6 CI 全量只销账一次。本地预算 ≤160 s，CI 从「试错 11 次」
  降为「销账 1 次」。
- **工具改动点**：`incremental.main` 加 `--with-negative` /
  `--with-neighborhood`；`verify_charter` 加 `check_mutation` 熔丝；
  `cmd_collect` 加 chunk_meta 篡改自检与 p50/p95 计时；
  `close_issue.main` 拒收不洁 manifest（用 19 job 超时那次回放验收）；
  workflow 删每 chunk `moon fmt`、改条件安装；`triage` 加 `--gate4`；
  `full_gap` 加 `observed_split` 按实测二级 LPT + 波次打散。
- **静态防回归**（lumen 差分 fuzzer 的 MoonBit 版）：`spec_check.mbt`
  加两条编译期规则——ch28 非 options 文件禁止直接读 options 属性；
  ch23 方法体禁止直读 `.elems`。把「后人又写回逐例补丁」的路堵死。

## 三、lumen 精读结论：三条纪律，不是 JIT

- 树遍历解释器是唯一语义标准，test262 全绿须在 JIT 与 interp 两种
  模式下同时成立；字节码层整个函数要么编译要么不编译，运行时不 deopt，
  每条指令先守卫、失败退回同一个解释器；CI 里用差分 fuzzer 三层对拍。
- 属性状态、描述符、ArrayBuffer 字节各有唯一入口；错误以「抛出的值」
  传播，内部不变量违例直接 panic，绝不混进 Result。
- native 机器码在零 FFI 下不可行（沿用 `ARCH-lumen-lessons.md` 结论），
  shape / 内联缓存继续押后。

**对照出的关键缺口**：tier-1 快路径复用了 `to_primitive` 的吞错版本，
不是解释器的忠实投影；`_buf` 这类引擎内部状态挂在普通属性上、能被
用户 JS 改写，是 I-007 / I-008 / I-004 三簇长期不消的同源根因。

## 四、杠杆点重估（按 EV 排序，非按目录名匹配关键字）

| 杠杆 | 规模 | 根因集中度 | 结论 |
| --- | ---: | --- | --- |
| **Temporal（I-002）** | 3,440 | 高，两个同层缺口 | **主域**：①合规 Options/校验层；②relativeTo 驱动的日历算术（RoundDuration / TotalDuration / DifferenceTemporalX） |
| **TypedArray + ArrayBuffer（I-008）** | 3,026 / 2,384 | 中高，三簇叠加 | **次域**：先重建 Data Block 存储层，再逐方法接 witness |
| 内建函数 `.length` 签名 | 约 1,271 | 横切，跨十几个域 | 一张声明表统一刷，性价比高 |
| Proxy（I-010） | 575 | 半单一 | 13 trap 转发骨架 + 不变式校验，约 450 条 |
| I-019（4,297） | 4,297 | **低** | 零碎集合：async/生成器语法 587、复合赋值 281、dynamic-import、class、迭代协议分属多个子系统，**不存在一个开关** |

**Temporal 的条款级根因**（读源码 + esid 普查，非断言名匹配）：
- 1,572 条 `assert.throws` 集中在 `GetOption` / `GetDifferenceSettings` /
  `GetRoundingIncrementOption` / `GetRoundingModeOption`；现有
  `tm_diff_settings` / `tm_opt_string` 没走「按字母序读完再统一校验」。
- `assertDuration` 568 + 标量 720 条：`tm_duration_ns` 把年月日按
  固定系数（年 365.2425d、月 30d）折成纳秒再做十进制除法，
  **数学上不可能产出依赖日历的结果**
  （`relativeto-balances-up-differently-depending-on-relative-date.js`）。
- 读取顺序 46 条（order-of-operations 136 个文件）同源。

**整层路线**（文件零重叠，可分别合入、分别定位回归）：
- A1 options 层 + `TemporalErr` 收口 ≈1,050；
- A2 `get_relative_to` + 日历算术 + EpochNs + RoundDuration/TotalDuration ≈760；
- A3 DifferenceTemporalX 统一 + AdjustRoundedDurationDays + Zoned 分支 ≈1,050；
- A4 格式化与 ToTemporalX 读取顺序 ≈430；A5 长尾 ≈150。
- B1 Data Block 块表 + AB 构造/resize/detach ≈300；
- B2 witness 入口 + ElementType 表 ≈1,150；
- B3 subarray 视图语义 / SpeciesCreate ≈790；B4 长尾 ≈144。

**零回归机制**：以 `ci_failures_49431575135.json.gz` 为只读基线，
按用例 id（含 `[strict]`/`[default]` 后缀）做集合 diff，输出
FIXED / REGRESS / 仍红 / 形态变化四类；REGRESS 必须为空，
且相邻组 `after[g] <= before[g]` 逐组断言（不看总数，防跨组波动掩盖）；
每阶段合入前连跑 2 次全量、失败集合必须完全相同。

## 五、限制（如实）

- 73.42% 是 CI 实测，转绿数字是按 R24/R29/R30 实际战果外推的区间，
  **不是实测**，以每阶段 CI 全量复核为准。
- lumen 网页正文与源码文件本轮不可达，方案引用的是已核验的
  `ARCH-lumen-lessons.md` 记录与公开设计描述，没有逐行翻译。
- Temporal 命名 IANA 时区在零依赖约束下无法内置 tzdb；普查显示
  命名区用例集中在 `from/timezone-*.js` 约 8 条，计入 A5 长尾。
- 全程不缩小测试集、不改 harness、不放宽 420 s 超时，
  100% 目标不变。
