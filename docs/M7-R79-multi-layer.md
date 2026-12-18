# R79：同批多层落地（放量 + 加速实录）

## 基线
R78 终局 CI 50219408255 = 85.00%（75,989/89,403），13,414 红。
fast_stats / leverage_scan（缓存命中 0.3 s）确认无单一千级开关：剩余最大
feature 是 Proxy 658，模块族 1010 已分裂为注册表/链接语义/语法层/命名空间
exotic 四根因。上千的现实路径是同批落地 4–5 个能力层。

## 本轮同批落地 6 层（全部先在演练副本逐层验证）
| 层 | 规范 | 修改点 | 定向收益 |
| --- | --- | --- | --- |
| 复发收口 | 10.4.7.2 | spec_ops.mbt SameValue 早返回后再判 immutable prototype | 4 |
| CoverInitializedName | 8.6.3 / 13.15.1 | parser.mbt shorthand 分支 + spec_check.mbt 谓词 | 59 |
| 字段初始化器 eval 上下文 | 16.2.1.7/9/10/11、15.7.14 | interp.mbt `_in_field_init` + `_super_home`、spec_early.mbt 三谓词 | 216（与下条合并 270） |
| Annex B eval 声明实例化 | 19.2.1.3 / B.3.3.3 | envrec.mbt eval_decl_instantiation + annexb_eval_publish、stmt_comp.mbt 两分支 | 54 |
| String.prototype.matchAll | 22.1.3.16 | ch22_string_methods.mbt sp_match_all + ch29_dispatch | 18 |
| for-in/of 头 Initializer [+Yield] | 14.7.5 | parser.mbt pat_has_yield 只走 target | 7 |

1942 条候选验收集：基线 876 绿 → r4 1230 绿，**354 转绿 / 0 绿灯变红 / 0 域外红**。
累计相对 CI 基线预测约 350+ 条正式转绿（正式 CI 未出，不销账）。

## 加速
- leverage_cache.pkl：87 MB 语料特征预计算，扫描 6.9s→1.3s；meta_cache.pkl + fast_stats.py 保持 0.3s。
- 兄弟 fixture 目录索引：emit 生成曾退化为 O(10^8)（95k 路径 × 1942 case，>5 min），
  改为每 emit 建一次目录索引后 **6.6 s**。该层实测 0 收益，未进主仓库（保留在演练契约）。
- CI N=1（编译减半）、本地 -j $(nproc)。

## 被演练否掉的判断
- 字段层 v1 沿环境链找 `_home_obj` 未做边界检查，673 个 case 崩溃（Error）：
  加 `eh>=0 && eh<rt.envs.length()` 后全消。
- 兄弟 fixture 注册表（355 个唯一源码函数、生成文件 20836 行）：预测能吃
  90 条计算说明符，实测 0 转绿——动态 import 的红因在链接/求值语义而非
  specifier 解析，已如实留红，不冒充收益。

## 下一批清单
1. Proxy 658（门面 + 内部方法全路由，消息普查后选最大同根因族）
2. ShadowRealm 124 / 全局安装 + evaluate/importValue
3. 动态 import 生成矩阵 392（链接/求值语义层，非注册表）
4. import attributes / import source 语法层 116 SyntaxError:parse
5. I-002 轴内核 2134（R71 契约 P1/P2/P3）
