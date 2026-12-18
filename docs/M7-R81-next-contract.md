# R81 契约：按「规模 × 可归因性」排的下批能力层

基线 CI `50234344678` = 85.41%（76,357/89,403），13,046 红。
终局 CI `50236561637`（HEAD dc7cdd2，含 Proxy Reflect 层）以 max_parallel=40
试加速，结果待收。

## 1. Proxy 热路径 Result 化（主杠杆，约 318 条）
R80_report_A_proxy.md：403 目录口径红例，Reflect 边界已接 10 个 trap（19 转绿）。
残余 384 条中 233 走 `Object.*`（ch20_fundamental.mbt::ch20_define_prop /
ch20_own_desc / ch20_own_keys）、85 走语言操作（spec_ops.mbt::spec_has_prop /
spec_delete_prop / spec_is_extensible / spec_prevent_extensions /
spec_get_prototype_of、interp.mbt::set_prop_accessor）、66 是 Reflect 残余不变量。
这些函数返回 Bool/Value，须先 Result 化签名再接 `proxy_reflect_dispatch`
（或新建统一 `proxy_internal` 分发器）。按 10.5.3-10.5.11 实现不变量。
验收：403 定向批成批转绿、19 个静态 ID `new` 全 0。

## 2. `sec-import-call-runtime-semantics-evaluation` 263 条
动态 import 生成矩阵，红因在链接/求值语义而非 specifier 解析（兄弟 fixture
注册表实测 0 收益已证）。需按 16.2.1.5 FinishDynamicImport 与
ContinueDynamicImport 的 Promise capability / 模块求值顺序建单一算法层。

## 3. `sec-functiondeclarations-in-ifstatement-statement-clauses` 225 条
Annex B 函数/全局代码路径（非 eval）的 B.3.3.3 影子绑定；R80 已实现
`spec_eval_lexical_blockers` 可复用到 GlobalDeclarationInstantiation 路径。

## 4. `sec-for-in-and-for-of...` 222 条残余
106 SyntaxError:parse + 105 Test262Error + 11 TypeError，分布在
for-of/dstr 生成模板；需按生成注释做 case/template 矩阵再定位单一解析/求值缺口。

## 5. ShadowRealm 124（P1 壳 + evaluate 主链，预期 30-40）
R80_report_B_shadowrealm.md：接口已登记（intrinsic_attrs 412-414）但
init_runtime 未安装构造器；P2 per-realm 内建表侵入式，须单独评审。

## 6. I-002 轴内核 2134（R71 契约 P1/P2/P3）
先补「精确有理数 → 一次 IEEE-754 舍入」原语，再同批落地
P1 精确 Nudge 窗口 + P2 NudgeResult 记录通道 + P3 Difference 日历记录。

## 纪律与加速
- 同一工作树同一时刻只允许一个 emit 写手（R80 并发假绿教训）。
- 收益一律用固定 ID 差集验收；`id 不在日志` ≠ `case 执行且通过`。
- leverage_cache / meta_cache / fast_stats 保持 0.1-1.3 s 分析；CI N=1；
  max_parallel 由 20 提到 40 的加速效果待 50236561637 实测。
