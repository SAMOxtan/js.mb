# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **75 / 75** in one workflow run
- Measured: **89403** cases; passed **61604**, failed **27799** (68.91%)
- Charter denominator: **89403**; measured **89403** (COMPLETE)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **160.6 s** → **556.5 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **42.2× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 33463 | 40984 | 7521 |
| `built-ins` | 27295 | 46826 | 19531 |
| `annexB` | 629 | 1376 | 747 |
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
| `THROW:Test262Error:runtime` | 17518 |
| `THROW:TypeError:runtime` | 4836 |
| `THROW:ReferenceError:runtime` | 728 |
| `THROW:SyntaxError:parse` | 2315 |
| `THROW:TypeError:resolution` | 409 |
| `THROW:Error:runtime` | 1374 |
| `THROW:SyntaxError:runtime` | 77 |
| `THROW:RangeError:runtime` | 531 |
| `OK` | 5 |
| `THROW:InternalError:runtime` | 4 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/annexB/built-ins` | 384 |
| `test/annexB/language` | 363 |
| `test/built-ins/AsyncDisposableStack` | 179 |
| `test/built-ins/AsyncIteratorPrototype` | 22 |
| `test/built-ins/DisposableStack` | 186 |
| `test/built-ins/Iterator` | 746 |
| `test/built-ins/Proxy` | 495 |
| `test/built-ins/Reflect` | 212 |
| `test/built-ins/RegExpStringIteratorPrototype` | 34 |
| `test/built-ins/ShadowRealm` | 128 |
| `test/built-ins/SuppressedError` | 44 |
| `test/built-ins/TypedArray` | 1908 |
| `test/built-ins/AsyncGeneratorPrototype` | 36 |
| `test/built-ins/Atomics` | 519 |
| `test/built-ins/Error` | 128 |
| `test/built-ins/Promise` | 436 |
| `test/built-ins/ArrayBuffer` | 334 |
| `test/built-ins/BigInt` | 76 |
| `test/language/import` | 212 |
| `test/built-ins/AbstractModuleSource` | 8 |
| `test/built-ins/Map` | 133 |
| `test/built-ins/Set` | 358 |
| `test/built-ins/AggregateError` | 28 |
| `test/built-ins/GeneratorPrototype` | 28 |
| `test/built-ins/AsyncGeneratorFunction` | 24 |
| `test/built-ins/GeneratorFunction` | 22 |
| `test/built-ins/Uint8Array` | 60 |
| `test/built-ins/ArrayIteratorPrototype` | 16 |
| `test/built-ins/AsyncFunction` | 16 |
| `test/built-ins/Symbol` | 72 |
| `test/language/literals` | 265 |
| `test/built-ins/NaN` | 6 |
| `test/built-ins/DataView` | 488 |
| `test/built-ins/WeakSet` | 38 |
| `test/language/eval-code` | 289 |
| `test/built-ins/undefined` | 5 |
| `test/built-ins/AsyncFromSyncIteratorPrototype` | 22 |
| `test/built-ins/WeakMap` | 95 |
| `test/built-ins/JSON` | 156 |
| `test/built-ins/Function` | 336 |

## Integrity

All 75 batch results present, SHA-consistent, no crash markers, harness smoke passed in every job, and every `moon test` failure is a `full-gap:` case.

The complete failing list is `full_parallel_failures.json` (27799 entries).
