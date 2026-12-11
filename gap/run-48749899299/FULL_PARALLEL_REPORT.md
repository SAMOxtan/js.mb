# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **75 / 75** in one workflow run
- Measured: **89403** cases; passed **42137**, failed **47266** (47.13%)
- Charter denominator: **89403**; measured **89403** (COMPLETE)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **164.7 s** → **542.8 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **41.2× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 21011 | 40984 | 19973 |
| `built-ins` | 20330 | 46826 | 26496 |
| `annexB` | 604 | 1376 | 772 |
| `harness` | 192 | 217 | 25 |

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
| `THROW:Test262Error:runtime` | 20267 |
| `THROW:TypeError:runtime` | 17686 |
| `THROW:ReferenceError:runtime` | 2942 |
| `THROW:SyntaxError:parse` | 4504 |
| `THROW:Error:runtime` | 1493 |
| `THROW:TypeError:resolution` | 178 |
| `THROW:RangeError:runtime` | 62 |
| `OK` | 5 |
| `THROW:SyntaxError:runtime` | 123 |
| `THROW:InternalError:runtime` | 4 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/annexB/built-ins` | 388 |
| `test/annexB/language` | 384 |
| `test/built-ins/AggregateError` | 34 |
| `test/built-ins/ArrayIteratorPrototype` | 48 |
| `test/built-ins/AsyncDisposableStack` | 179 |
| `test/built-ins/AsyncFromSyncIteratorPrototype` | 39 |
| `test/built-ins/AsyncGeneratorPrototype` | 61 |
| `test/built-ins/AsyncIteratorPrototype` | 22 |
| `test/built-ins/DisposableStack` | 186 |
| `test/built-ins/GeneratorPrototype` | 110 |
| `test/built-ins/Iterator` | 1068 |
| `test/built-ins/MapIteratorPrototype` | 22 |
| `test/built-ins/Proxy` | 607 |
| `test/built-ins/Reflect` | 220 |
| `test/built-ins/RegExpStringIteratorPrototype` | 34 |
| `test/built-ins/SetIteratorPrototype` | 22 |
| `test/built-ins/ShadowRealm` | 130 |
| `test/built-ins/StringIteratorPrototype` | 14 |
| `test/built-ins/SuppressedError` | 44 |
| `test/built-ins/TypedArray` | 2640 |
| `test/built-ins/Uint8Array` | 128 |
| `test/built-ins/Atomics` | 545 |
| `test/built-ins/Error` | 130 |
| `test/built-ins/Promise` | 452 |
| `test/built-ins/Symbol` | 114 |
| `test/language/module-code` | 507 |
| `test/built-ins/ArrayBuffer` | 342 |
| `test/built-ins/BigInt` | 82 |
| `test/built-ins/Temporal` | 7764 |
| `test/language/import` | 226 |
| `test/built-ins/AbstractModuleSource` | 8 |
| `test/built-ins/Map` | 153 |
| `test/built-ins/Set` | 374 |
| `test/built-ins/WeakSet` | 42 |
| `test/language/eval-code` | 296 |
| `test/built-ins/AsyncGeneratorFunction` | 28 |
| `test/built-ins/GeneratorFunction` | 34 |
| `test/built-ins/WeakMap` | 99 |
| `test/built-ins/AsyncFunction` | 20 |
| `test/built-ins/TypedArrayConstructors` | 994 |

## Integrity

All 75 batch results present, SHA-consistent, no crash markers, harness smoke passed in every job, and every `moon test` failure is a `full-gap:` case.

The complete failing list is `full_parallel_failures.json` (47266 entries).
