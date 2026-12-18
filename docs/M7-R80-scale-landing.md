# R80：复发收口的连带放量、Proxy 单层实测、加速复核

## 一、R79 正式账与 178 条复发
CI `50231685620`（HEAD `59bee86`）= **85.20%（76,175/89,403）**，
相对 `50219408255` **364 转绿 / 178 新红**，净 +186。
178 新红按根因三簇：
- 144 条 Annex B `skip-early-err`（B.3.3.3 step 1.a.ii 词法阻断未实现）
- 28 条 `for-await-of` cover-init LHS 被静态语义误拒
- 6 条 eval Script 自带 `"use strict"` 指令时仍套用 Annex B

## 二、Step 2 ① 根因收口（三补丁，178/178 全清）
1. `spec_eval_lexical_blockers`（spec_semantics.mbt）：收集 eval Script 内
   let/const/class/catch 参数/for-in-of 词法绑定，B.3.3.3 阻断同名 var 影子绑定；
   `annexb_eval_blocked` 在 eval_decl_instantiation 与 annexb_eval_publish 两处共用。
2. `spec_cover_ok_stack`（spec_check.mbt）：for-await-of / for-in-of 表达式 LHS
   子树允许 CoverInitializedName，其余 ObjectLiteral 位置仍报 SyntaxError。
3. `eval_source_is_strict`（interp.mbt）：eval 自身 Use Strict Directive 也关闭
   `_b33_eval` marker（此前只看调用方 `rt.strict`）。

178 条 CI 复发定向批 **866/866 全绿 / 0 绿灯变红**。

## 三、一次被并发验证否掉的"放量"（如实更正）
等待期曾观察到 `sec-for-in-and-for-of...` 254 条全红族"全部转绿"，并准备按
226 条额外净增报账。**复核后确认是假象**：全域对拍后台脚本与定向批同时写
`src/host/full_t262_gap_wbtest.mbt`，定向批跑的其实是对拍片内容，254 个 id
全部"不在失败集"被误判为绿。无竞争重跑（942 tests）与 CI 50234344678 一致：
**254 族仅 32 条转绿、222 条仍红**，32 条正是 178 复发清单里的 for-await-of 份。
教训：同一工作树同一时刻只允许一个 emit 写手；收益必须以固定 ID 差集验收，
不能用"id 不在日志里"代替"case 实际执行且通过"。

## 四、Proxy 单层实测（契约预测偏差已如实收账）
`R80_report_A_proxy.md`：403 条目录口径红例，10 条内部方法零分发。
先落低风险切片 `proxy_reflect.mbt`：在 `call_reflect`（唯一返回 Result[Value,Flow]
的边界）统一分发 10 个 trap，含 10.5.3/10.5.4 不变量与 10.5.11 去重。
403 条定向批：**19 转绿 / 0 新红**（I-021 15、I-007 4）。

契约 P-B 预测 250-320 严重高估的原因已定位：残余 384 条中
**233 条走 `Object.*`（ch20_fundamental.mbt 热路径）、85 条走语言操作
（spec_ops.mbt / interp.mbt）、仅 66 条是 Reflect 残余**。
这些函数返回 Bool/Value 而非 Result，要做全路由须先做 Result 化签名改造，
属下一轮主杠杆，本轮不冒充收益。

## 五、加速复核
- `leverage_cache.pkl` 首次建缓存 8.7 s、命中 0.3-1.3 s；`fast_stats.py --diff` 0.2 s。
- 兄弟 fixture 目录索引（R79 落地）：生成 >5 min → 6.6 s。
- CI `N=1` 编译减半；本地 `-j $(nproc)`。
- 全域对拍 4 片在后台独立跑，每片一次编译。

## 六、下轮清单（按可归因规模）
1. Proxy 热路径 Result 化（233 Object.* + 85 语言操作），预期 250-320 条
2. `sec-import-call-runtime-semantics-evaluation` 263 条（动态 import 链接/求值语义）
3. `sec-functiondeclarations-in-ifstatement-statement-clauses` 225 条
4. ShadowRealm 124（构造器壳 + evaluate 主链，P2 per-realm 内建表侵入式）
5. I-002 轴内核 2134（R71 契约 P1/P2/P3）
