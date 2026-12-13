# R19 — 标准内置对象与宿主契约的覆盖缺口：现象 → 根因 → 修法 → 验收 → 遗留风险

> 本轮按章程 Step 0→8 执行。CI 口径以 `test262-full.yml` 的 75/75 batch
> 全量 run 为准；本地定向批、消息探针与差分门禁仅作参考。
> 语义依据：tc39/ecma262 main（17th ed / ES2026）；test262 INTERPRETING.md
> 规定 runner / host 契约。

## 一、现象与方法论修正

R18 后 CI 为 57,570 / 89,403 = 64.39%，失败 31,833。用户要求「突破固化
思维、巨幅提升、不要思想上偷懒」。本轮先承认前几轮的方法论错误：**按
issue ID 或按 `actual` 大类分诊都太粗**，pick_debt 的 `purity` 判据把
21 个大 ID 内部混在一起，得出「③ 为空」的结论，从而只能按 ④ 挑小 ID。

本轮改用三条更接近第一性原理的取数链路，并用 3 个深度研究子智能体并行
交叉验证（工具链/生成器族/宿主契约）：

1. **消息探针**：`message_probe.py --n 1500` 分层抽样跑真实 runner，拿到
   1,504 条真实断言消息而非 `THROW:*` 大类。归一化后最大具体簇是
   `TypeError: undefined is not a function` 167 条（放大约 3,530 条）、
   `ReferenceError: Proxy is not defined` 49 条（放大约 1,037 条）。
2. **capability × 失败交叉制表**：`module-fixture` 498、`host-api-262` 592、
   `engine:Proxy` 794、`engine:resizable-arraybuffer` 568 等。
3. **源码调用名 vs 引擎字符串表**：把失败用例里的 `.<method>(` 与
   `src/core/*.mbt` 里出现过的名字对比，找出**引擎完全没注册**的方法族。

结论：不存在第二个 R11 级（+6,190）的单点，**96.5% 的失败是真实引擎
语义缺口**；但「未注册/未实现的 ES2024-2026 内置方法」与「INTERPRETING.md
runner 契约未对齐」合起来是一个可在一轮内成批补齐的根因聚类。

## 二、根因（规范条款）

1. **16.2.1 / INTERPRETING.md Module `_FIXTURE`**：`_FIXTURE.js` 文件按
   构造就是 Module 源码，但 `full_gap.py::emit_batch` 只有
   `mode == "module"` 才走 `eval_t262_module`。498 条 fixture 失败里
   430 条含 `export`/`import`，全被按 Script 解析成
   `'export' declarations are only allowed in module code`。
2. **`$262.createRealm` (INTERPRETING.md host contract)**：shim 只返回
   `{ global: { TypeError, Error } }`，缺全部其他 intrinsics。377 条
   cross-realm 用例取 `.global.Symbol` / `.global.Function` /
   `.global.eval` 得到 undefined。保留伪造的 TypeError/Error 是必要的：
   `assert-throws-same-realm.js` 要求构造器身份不同。
3. **25.4.4 DataView / 24.3.1 GetViewValue**：引擎的 `dvm` 注册表只有
   16 个 32/64 位 Number 方法，缺 `getFloat16`/`setFloat16`（ES2025
   Float16Array 配套）与 4 个 BigInt64 方法。另有三处顺序/类型守卫缺失：
   7.1.20 ToIndex 对 Symbol/BigInt 必须先抛 TypeError；7.1.4 ToNumber
   对 setter 操作数同理；GetViewValue step 7 的 IsDetachedBuffer 检查
   必须在 out-of-range byteOffset 之前。
4. **23.2.x Uint8Array base64/hex codecs（ES2026）**：`toHex`/`fromHex`/
   `setFromHex`/`toBase64`/`fromBase64`/`setFromBase64` 六个方法完全未注册，
   调用得到 `undefined is not a function`。规范要求参数非 String 时直接
   TypeError（不触发 ToString 强制转换），detached buffer 视图抛 TypeError。

## 三、修法（按层，模块边界不变）

- **`tools/t262/full_gap.py`**：`is_module = mode == "module" or
  capability == "module-fixture"`，capability 来自冻结的 full_index，是
  确定性 ParseGoal 判定，不是测试集或期望值变更；`$262.createRealm` 用
  `Object.getOwnPropertyNames(globalThis)` 复制完整 intrinsic 集合，
  跳过 `$262`/`globalThis`/`$DONE`，并把 TypeError/Error 换成不同构造器。
- **`src/core/ch25_structured.mbt`**：`dv_byte_size` 加 Float16=2、
  BigInt64=8；新增 `f16_decode_bytes`/`f16_encode_bytes`（基于
  `f64_encode_bytes` 的位模式，round-to-nearest-even，覆盖 -0/NaN/Inf/
  subnormal）、`dv_read_u64`/`dv_write_u64`（Int64 精确 8 字节，避免
  `dv_read_uint` 的 Double 在 2^53 以上丢位）、`dv_u64_text`（拆两个
  32 位半区 + 十进字符串倍增 32 次，全程不用 Double 表示 2^64）；
  `call_dataview` 加 6 个分派分支与三处守卫；`dvm` 注册 6 个方法。
- **`src/core/ch23_uint8_codec.mbt`（新，337 行）**：纯值层运算，只通过
  `ta_make`/`get_value_prop`/`set_prop`/`error_obj`/`ab_is_detached` 与
  runtime 交互；`{read, written}` 结果对象、`lastChunkHandling` 与
  alphabet/omitPadding 选项、detached 守卫、非 String 参数 TypeError。
- **`src/core/ch23_indexed.mbt`**：`call_ch23` 加六名分派；`init_ch23`
  在 `Uint8Array` 分支注册 4 个原型方法 + 2 个静态方法。

零新增 `pub` 符号（p2 接口盘点仍 47）；零第三方依赖、零 FFI、零 test262
或 harness 文件改动、零分母/期望值改动。

## 四、验收（本地仅参考，CI 为准）

- `moon fmt --check` / `moon check` / `moon build` / `moon test`：
  全绿 **2155/2155**、0 warning。
- 定点零回归批：12,000 条当前已通过用例 `12001/12001`；合并定向批
  1,657 条失败用例中 **421 条转绿**。
- **Regression 处理（Step 2 优先级 ①）**：首次 12,000 门禁暴露 15 条
  「假通过转正例回归」，全部是注册新方法后原本靠 `undefined is not a
  function` 恰好通过的用例现在真实执行断言。逐条按规范修根因（ToIndex/
  ToNumber Symbol 守卫、IsDetachedBuffer 顺序、参数不做 ToString 强制、
  detached 视图 TypeError），重跑 `12001/12001` 归零，未按用例名硬编码。
- 四道门禁：`verify_charter.py`、`verify_async_shim.py`、`p2/verify.py`、
  `module/verify.py` 全绿。
- 修复提交：`83f5210`（分支 `feat/stdlib-coverage-gap`）。
- **CI 复核**：见 Step 7 落盘后的 STATE.md 与本报告终局对账块。

## 五、遗留风险

1. **没有魔法杠杆**：消息级、capability 级、源码级三路普查一致显示，剩余
   失败是二十多个近乎完整的能力域，不存在一次修好转绿上万的单一根因。
   R11 的 +6,190 是因为当时迭代器协议是唯一横切缺口。到 100% 必须按
   能力域逐块补齐，这一点如实写进 STATE.md，不包装成「接近完成」。
2. **Proxy 全局未实现**：`engine:Proxy` 794 条 + 消息放大约 1,037 条
   `Proxy is not defined`，且 Temporal 的 214 条 `order-of-operations.js`
   依赖它。13 个 traps 与不变量检查是独立大轮次，本轮不碰。
3. **Resizable / immutable ArrayBuffer**：`resize` 在 460 条失败用例中出现，
   `resizable` 444、`transfer` 114、`immutable` 101，合计约 819 条。
   需要 `new ArrayBuffer(n, {maxByteLength})`、resize、transfer 系列与
   所有 TA/DataView 的 OOB 处理，是下一轮最大候选簇。
4. **fixture 走 Module goal 后仍有 346 条失败**：其中 `module-fixture-registry`
   71 条需要真实 HostResolveImportedModule 图链接，`module-resolution-phase`
   22 条必须在 core 早错里打（只在 host 改字符串算作弊）。
5. `CanBlockIsTrue` 14 条在 wasm 单线程下做不了真阻塞 agent；如实计入
   failed，不挂 blocked、不从分母剔除。
6. 本轮是「一次补齐多个同根因簇」，按章程在 STATE.md 记录选债理由：
   Step 2 优先级 ③ 按 ID purity 为空，但按**初始化表/宿主契约**这一
   根因聚类可计算，且 `close_issue.py` 的 `new` 列必须全 0。
