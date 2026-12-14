# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **75 / 75** in one workflow run
- Measured: **89403** cases; passed **64235**, failed **25168** (71.85%)
- Charter denominator: **89403**; measured **89403** (COMPLETE)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **326.0 s** → **274.2 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **20.8× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 33958 | 40984 | 7026 |
| `built-ins` | 29429 | 46826 | 17397 |
| `annexB` | 631 | 1376 | 745 |
| `harness` | 217 | 217 | 0 |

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
| `THROW:Test262Error:runtime` | 16001 |
| `THROW:TypeError:runtime` | 4114 |
| `THROW:SyntaxError:parse` | 2315 |
| `THROW:ReferenceError:runtime` | 728 |
| `THROW:Error:runtime` | 980 |
| `THROW:RangeError:runtime` | 533 |
| `THROW:TypeError:resolution` | 409 |
| `THROW:SyntaxError:runtime` | 77 |
| `THROW:InternalError:runtime` | 4 |
| `OK` | 5 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/built-ins/Temporal` | 3440 |
| `test/language/expressions` | 3440 |
| `test/built-ins/TypedArray` | 1882 |
| `test/language/statements` | 2144 |
| `test/built-ins/String` | 1141 |
| `test/built-ins/Object` | 1013 |
| `test/built-ins/RegExp` | 2198 |
| `test/built-ins/TypedArrayConstructors` | 752 |
| `test/built-ins/Iterator` | 746 |
| `test/built-ins/Proxy` | 495 |
| `test/built-ins/DataView` | 488 |
| `test/built-ins/Promise` | 436 |
| `test/built-ins/Atomics` | 519 |
| `test/language/module-code` | 398 |
| `test/built-ins/ArrayBuffer` | 334 |
| `test/built-ins/Function` | 336 |
| `test/language/literals` | 265 |
| `test/built-ins/Reflect` | 210 |
| `test/built-ins/Set` | 358 |
| `test/language/eval-code` | 289 |
| `test/language/import` | 212 |
| `test/built-ins/AsyncDisposableStack` | 179 |
| `test/built-ins/DisposableStack` | 186 |
| `test/built-ins/JSON` | 154 |
| `test/built-ins/Map` | 133 |
| `test/built-ins/NativeErrors` | 58 |
| `test/built-ins/ShadowRealm` | 128 |
| `test/built-ins/SharedArrayBuffer` | 156 |
| `test/built-ins/WeakMap` | 95 |
| `test/built-ins/WeakSet` | 38 |
| `test/built-ins/AsyncFunction` | 16 |
| `test/built-ins/AsyncGeneratorPrototype` | 36 |
| `test/built-ins/BigInt` | 76 |
| `test/built-ins/Date` | 76 |
| `test/built-ins/Error` | 108 |
| `test/built-ins/Math` | 118 |
| `test/built-ins/Number` | 86 |
| `test/built-ins/RegExpStringIteratorPrototype` | 34 |
| `test/built-ins/SuppressedError` | 44 |
| `test/built-ins/Uint8Array` | 60 |

## Integrity

All 75 batch results present, SHA-consistent, no crash markers, harness smoke passed in every job, and every `moon test` failure is a `full-gap:` case.

The complete failing list is `full_parallel_failures.json` (25168 entries).
