# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **75 / 75** in one workflow run
- Measured: **85384** cases; passed **61319**, failed **24065** (71.82%)
- Charter denominator: **89403**; measured **85384** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **3** batches / **4019** cases (OOM or truncated — never counted as passes)
- Wall clock: **280.1 s** → **304.9 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **23.1× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 32594 | 39344 | 6750 |
| `built-ins` | 27950 | 44579 | 16629 |
| `annexB` | 567 | 1253 | 686 |
| `harness` | 208 | 208 | 0 |

`annexB` is counted, never excluded. A missing runner capability (raw goal, async `$DONE`, `$262`, module fixtures) is a real failed assertion here, per charter rule 5.

Speed comes from four measured changes, not from a smaller suite:

| Lever | Source |
| --- | --- |
| 75 batches in one matrix run | GitHub Actions matrix, 256-job limit |
| `moon test --release` + wasm-opt -O2 | MoonBit commands.html / wasm build docs |
| `MOON_WASM_NEW_ALLOCATOR=1` (TLSF) | MoonBit wasm build docs |
| 1 codeload tarball instead of 108 per-blob API calls | workflow step 2 |
| `-p`/`-f` run only the generated file | MoonBit commands.html |

## Failing cases by observed result

| Observed | Count |
| --- | ---: |
| `THROW:Test262Error:runtime` | 15311 |
| `THROW:TypeError:runtime` | 3951 |
| `THROW:SyntaxError:parse` | 2180 |
| `THROW:ReferenceError:runtime` | 699 |
| `THROW:Error:runtime` | 926 |
| `THROW:RangeError:runtime` | 518 |
| `THROW:TypeError:resolution` | 395 |
| `THROW:SyntaxError:runtime` | 74 |
| `THROW:InternalError:runtime` | 4 |
| `OK` | 5 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/built-ins/Temporal` | 3295 |
| `test/language/expressions` | 3304 |
| `test/built-ins/TypedArray` | 1811 |
| `test/language/statements` | 2067 |
| `test/built-ins/String` | 1092 |
| `test/built-ins/Object` | 975 |
| `test/built-ins/RegExp` | 2057 |
| `test/built-ins/TypedArrayConstructors` | 725 |
| `test/built-ins/Iterator` | 721 |
| `test/built-ins/Proxy` | 474 |
| `test/built-ins/DataView` | 469 |
| `test/built-ins/Promise` | 422 |
| `test/built-ins/Atomics` | 501 |
| `test/language/module-code` | 384 |
| `test/built-ins/ArrayBuffer` | 318 |
| `test/built-ins/Function` | 325 |
| `test/language/literals` | 243 |
| `test/built-ins/Reflect` | 202 |
| `test/built-ins/Set` | 346 |
| `test/language/eval-code` | 282 |
| `test/language/import` | 203 |
| `test/built-ins/AsyncDisposableStack` | 173 |
| `test/built-ins/DisposableStack` | 180 |
| `test/built-ins/JSON` | 147 |
| `test/built-ins/Map` | 128 |
| `test/built-ins/NativeErrors` | 56 |
| `test/built-ins/ShadowRealm` | 122 |
| `test/built-ins/SharedArrayBuffer` | 149 |
| `test/built-ins/WeakMap` | 91 |
| `test/built-ins/WeakSet` | 38 |
| `test/built-ins/AsyncFunction` | 15 |
| `test/built-ins/AsyncGeneratorPrototype` | 33 |
| `test/built-ins/BigInt` | 75 |
| `test/built-ins/Date` | 74 |
| `test/built-ins/Error` | 102 |
| `test/built-ins/Math` | 114 |
| `test/built-ins/Number` | 85 |
| `test/built-ins/RegExpStringIteratorPrototype` | 29 |
| `test/built-ins/SuppressedError` | 41 |
| `test/built-ins/Uint8Array` | 58 |

## Integrity

**FAILED**
- batch 57: run aborted: SIGTRAP, Fatal JavaScript out of memory, Active test at executable exit, signal:; no Total tests line (run did not finish)
- batch 58: run aborted: SIGTRAP, Fatal JavaScript out of memory, Active test at executable exit, signal:; no Total tests line (run did not finish)
- batch 59: run aborted: SIGTRAP, Fatal JavaScript out of memory, Active test at executable exit, signal:; no Total tests line (run did not finish)

The complete failing list is `full_parallel_failures.json` (24065 entries).
