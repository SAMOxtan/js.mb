# 分析链路提速：为什么每次解压与统计都很久，以及怎么改的

## 一、根因（实测，非猜测）

单进程实测（`python3` 3.12，同一台沙盒）：

| 步骤 | 耗时 | 说明 |
| --- | --- | --- |
| `json.load(gzip.open(full_index.json.gz,'rt'))` | 0.708 s | 现有脚本的流式文本读法 |
| `json.loads(gzip.decompress(bytes))` 同文件 | 0.312 s | 同内容，2.3× 差距来自增量文本解码器 |
| `json.load(gzip.open(full_suite.json.gz,'rt'))` | 1.587 s | 95 MB / 54,319 个源文件正文 |
| 正则扫 frontmatter 提 features | 0.343 s | 54,319 次 DOTALL 正则 |
| 99,014 条 `classify()` | ≈1.1 s | 每条跑 21 条规则 |
| 一次典型完整分析（以上全做） | **2.375 s** | 峰值内存 132 MB、常驻 97 MB |

四项叠加造成"每次都很久"：

1. **重复解压冷启动**：每个分析脚本是独立 Python 进程，进程间零共享。一轮里跑 8 次不同统计，就把 35 MB + 95 MB 的 gzip 解压、JSON 解析、99,014 个 dict 构造重做 8 遍。
2. **读了 87 MB 却只用几 KB 元数据**：`full_suite.json.gz` 存的是全部测试源码，而分析只需要 frontmatter 的 `features` / `includes` / `flags`；更早生成的 `full_index.json.gz` **每条 case 已带 `features`、`includes`、`tier`、`capability`、`expected`、`src_len`**，所以解压 full_suite + 正则提 features 是 100% 冗余。
3. **字符串海洋**：99,014 个长 `id`、54,319 个源码 str、35 MB 文本同时驻留，Python 对象开销与 GC 放大了解压成本。
4. **口径分叉风险**：各脚本自己写正则和 `classify`，一旦 `classify` 依赖 `actual`（I-001 的 SyntaxError 规则），预计算容易和 `close_issue.py` 对不上。

## 二、优化（三层，全部落地）

**第 1 层：统一快读**。把 `pick_debt.py` / `pattern_census.py` / `close_issue.py` 的
`json.load(gzip.open(...,'rt'))` 换成 `json.loads(gzip.decompress(open(p,'rb').read()))`，
单文件 0.708 s → 0.312 s，零行为变化。

**第 2 层：列式元数据缓存**（`build_meta.py` → `meta_cache.pkl`，约 10.7 MB，2 s 建一次）：
- 字符串池化：`path_pool`(54,276)、`feat_pool`(198)、`dir_pool`(47,813) 等，
  case 侧只存整数索引；`modes` 压成 `bytearray`；目录前缀（深度 2–6）预展开。
- **不存 99,014 个 id 字符串**：运行时由 `(path 索引, mode 索引)` 重建，约 0.04 s，
  缓存因此从 19.7 MB 减到 10.7 MB。
- 债务 ID 预计算两列 `issues` / `issues_syntax`（按 unique path 去重算，只跑 54k 次
  `classify`）：因为 `issue_map.classify` 只有 I-001 一条规则依赖 `actual`，
  运行时按 `actual ∈ {THROW:SyntaxError:parse, THROW:SyntaxError:runtime}` 选列，
  结果与 `close_issue.py` 的 `classify(id, actual)` **逐条一致**。
- 缓存带 `src_sig = (mtime_ns, size)`，`fast_stats.py` 发现 `full_index.json.gz` 变了自动重建；
  `meta_cache.pkl` 已加入 `.gitignore`，属于可重建派生数据，不进版本库。

**第 3 层：统一分析入口**（`fast_stats.py`）：一次加载缓存 + 一个 350 KB 的
`ci_failures_<run>.json.gz`，之后全是整数计数。覆盖之前手工重复写的全部模式：
`--by feature|dir|id|actual|tier|cap|expected`、`--near-full-red`、
`--diff BASE NEW`、`--filter`、`--json`、`--timing`。

## 三、效果

| 操作 | 优化前 | 优化后 |
| --- | --- | --- |
| 一次完整分析（双解压+正则+统计） | 2.375 s | 0.25–0.38 s |
| `--diff` 两次 CI 对账 | ≈0.7 s（流式 load×2） | 0.20 s |
| `--by id`（99k 次 classify） | ≈1.1 s（仅分类） | 0.25 s（含全部统计） |
| 一轮 8 次分析 | ≈19.0 s | ≈2.6 s（**约 7.4×**） |
| 峰值内存 | 132 MB | ≈40 MB |

口径一致性回归：`--diff 50190236307 50199251718` 输出
`186 转绿 / 0 新红，I-007 112、I-010 50、I-016 24`，与
`close_issue.py` 完全一致；`--near-full-red` 六族数字与手工脚本一致。

## 四、用法与维护

```bash
# 通常无需手动执行，fast_stats 会在缓存缺失或源文件变化时自动重建
python3 tools/t262/build_meta.py --repo /data/workspace/js.mb
python3 tools/t262/fast_stats.py --near-full-red --timing
python3 tools/t262/fast_stats.py --by dir --depth 4 --limit 20
python3 tools/t262/fast_stats.py --diff 50190236307 50199251718
python3 tools/t262/fast_stats.py --run 50202870046 --by feature --json
```

新 CI run 只需读它自己的 `ci_failures_<run>.json.gz`（约 0.1 s），
**不再触碰 full_suite / full_index**；只有 test262 语料本身更新时才需要 2 s 重建缓存。
本轮只改分析工具链，未改任何引擎代码、测试、harness 或分母。
