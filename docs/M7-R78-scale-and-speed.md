# R78：放量瓶颈在哪，以及本轮落地的加速

## 一、为什么单轮难以上千（数据，不是判断）

用 `leverage_scan.py`（0.15 s 缓存命中）扫 R77 终局基线
`50207124452` / `50216874264` 的 13,779→13,606 红例：

| 候选层 | 红例 | 形态 |
| --- | --- | --- |
| 模块族 dynamic-import + import-defer + module-code | **1010** | 404 TypeError:resolution、367 Test262Error、176 SyntaxError:parse |
| Proxy feature | 658 / 924 | 陷阱门面 + 内部方法全路由 |
| `sec-performeval-rules-in-initializer` | 248 / 320 | class 字段初始化器内 eval/super 早错 |
| `sec-import-call-runtime-semantics-evaluation` | 264 / 1360 | 动态 import 生成矩阵 |
| `Symbol.matchAll` feature | 104 / 126 | 接口已登记、dispatch 无分支 |
| ShadowRealm | 128 / 130 | 整个能力未安装 |
| esid 全红 `sec-module-namespace-exotic-objects` | 71 / 71 | 命名空间 exotic 内部方法 |

**结论：不存在一个开关覆盖 1000+ 条。** R73 的 896 来自
`Symbol.asyncIterator` 一个 feature 矩阵（44 case × 10 模板）；当前剩下的
近全红 feature 最大只有 658，而最大的 1010 条模块族已经分裂成
「runner 注册表 / 链接语义 / 语法层 / 命名空间 exotic」四个不同根因。
上千转绿的现实路径是**同批落地 4–5 个能力层**，不是找银弹。

## 二、本轮落地的第一个模块层

`16.2.1.7 HostResolveImportedModule` 的 runner 能力：引擎早就有
`evaluate_module_graph(entry, sources, checkpoint)` 与 `rt.module_sources`
精确字符串查表，但 `eval_t262_module` 只塞了 `("t262:module", src)` 一对，
于是每个 `import './x_FIXTURE.js'` 都是 `THROW:TypeError:resolution`。

- `src/host/host.mbt` 新增 `eval_t262_module_registry(sources)`；
- `tools/t262/full_gap.py` 的 `emit_batch` 为每个 module-goal case 递归
  收集相对说明符图（`fixture_graph`），批次内按 `(spec, source)` 池化成
  `full_t262_fx_N()` 唯一源码函数（318 个唯一 fixture / 530 个 case），
  避免重复嵌入 MB 级文本拖慢 wasm 编译；
- 未改任何 test262 文件、`harness/*.js`、期望值、排除项与分母。

1010 条模块族定向批：**188 转绿 / 0 绿灯变红 / 0 域外红**，全部是
`THROW:TypeError:resolution`（I-006 183、I-021 5）。剩余 216 条
resolution 里 214 条已有完整 registry pairs，说明是链接语义层的真错误
（不是注册表缺失）；367 条 Test262Error 是动态 import 生成矩阵的语义层，
176 条 SyntaxError:parse 是 `with {}` / `import source` 语法层。

## 三、加速（三处，均可测）

1. **分析链路**：`tools/t262/leverage_scan.py` 把 87 MB 语料的
   frontmatter / skeleton / API token / esid 预计算进 `leverage_cache.pkl`
   （按 `full_suite.json.gz` 的 size+mtime 失效）。首次 6.9 s → 命中
   **1.3 s（约 5×）**；叠加上一轮的 `meta_cache.pkl` + `fast_stats.py`，
   一轮 10 次扫描从 ~22 s 降到 ~13 s 量级，且新增了 esid / 前缀 / 模板
   三个维度而不再写 ad-hoc 脚本。
2. **CI**：`.github/workflows/test262-full.yml` 的 `N=2` → `N=1`。每次
   `moon test` 都重编 wasm 测试二进制，2 chunks 白付一次编译；一批约
   359 case，420 s 单命令上限不动，完整性门仍要求 `segs == N`。
3. **本地验证**：定向批与全域对拍统一 `-j $(nproc)`（此前定向批 `-j 3`），
   配合池化后的生成文件，1010 条定向批一次编译跑完。

## 四、下一批同批落地清单（按可归因性排序）

1. `import attributes` / `import source` 语法层（176 SyntaxError:parse +
   `sec-import-call` 矩阵的语法部分）；
2. `sec-performeval-rules-in-initializer` 248（字段初始化器 eval/super 早错）；
3. `sec-module-namespace-exotic-objects` 71 + `namespace/internals` 46；
4. Proxy 门面 658 的消息普查后选最大同根因族；
5. ShadowRealm 128（全局安装 + evaluate/importValue）。

纪律不变：不缩集、不 xfail、不改 harness 或期望值，分母 89,403。
