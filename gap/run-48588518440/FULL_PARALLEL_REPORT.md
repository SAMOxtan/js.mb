# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **75 / 75** in one workflow run
- Measured: **89403** cases; passed **35052**, failed **54351** (39.21%)
- Charter denominator: **89403**; measured **89403** (COMPLETE)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **163.1 s** → **548.0 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **41.6× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 18633 | 40984 | 22351 |
| `built-ins` | 15681 | 46826 | 31145 |
| `annexB` | 572 | 1376 | 804 |
| `harness` | 166 | 217 | 51 |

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
| `THROW:Test262Error:runtime` | 21906 |
| `THROW:TypeError:runtime` | 10748 |
| `THROW:ReferenceError:runtime` | 8803 |
| `THROW:SyntaxError:parse` | 10763 |
| `THROW:Error:runtime` | 1681 |
| `THROW:TypeError:resolution` | 176 |
| `THROW:RangeError:runtime` | 34 |
| `OK` | 5 |
| `THROW:SyntaxError:runtime` | 229 |
| `THROW:InternalError:runtime` | 4 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/annexB/built-ins` | 406 |
| `test/annexB/language` | 398 |
| `test/built-ins/AggregateError` | 38 |
| `test/built-ins/ArrayIteratorPrototype` | 48 |
| `test/built-ins/AsyncDisposableStack` | 179 |
| `test/built-ins/AsyncFromSyncIteratorPrototype` | 39 |
| `test/built-ins/AsyncGeneratorPrototype` | 61 |
| `test/built-ins/AsyncIteratorPrototype` | 22 |
| `test/built-ins/BigInt` | 108 |
| `test/built-ins/DisposableStack` | 186 |
| `test/built-ins/Error` | 140 |
| `test/built-ins/GeneratorPrototype` | 110 |
| `test/built-ins/Iterator` | 1120 |
| `test/built-ins/MapIteratorPrototype` | 22 |
| `test/built-ins/Proxy` | 607 |
| `test/built-ins/Reflect` | 234 |
| `test/built-ins/RegExpStringIteratorPrototype` | 34 |
| `test/built-ins/SetIteratorPrototype` | 22 |
| `test/built-ins/ShadowRealm` | 130 |
| `test/built-ins/StringIteratorPrototype` | 14 |
| `test/built-ins/SuppressedError` | 44 |
| `test/built-ins/Temporal` | 9252 |
| `test/built-ins/TypedArray` | 2640 |
| `test/built-ins/Uint8Array` | 128 |
| `test/built-ins/Atomics` | 567 |
| `test/built-ins/Promise` | 796 |
| `test/built-ins/Symbol` | 140 |
| `test/language/module-code` | 512 |
| `test/built-ins/ArrayBuffer` | 356 |
| `test/built-ins/AsyncFunction` | 26 |
| `test/language/import` | 228 |
| `test/built-ins/AsyncGeneratorFunction` | 34 |
| `test/built-ins/GeneratorFunction` | 40 |
| `test/built-ins/AbstractModuleSource` | 8 |
| `test/built-ins/Map` | 191 |
| `test/built-ins/Set` | 402 |
| `test/built-ins/TypedArrayConstructors` | 1038 |
| `test/built-ins/WeakSet` | 60 |
| `test/language/eval-code` | 299 |
| `test/built-ins/FinalizationRegistry` | 42 |

## Integrity

All 75 batch results present, SHA-consistent, no crash markers, harness smoke passed in every job, and every `moon test` failure is a `full-gap:` case.

The complete failing list is `full_parallel_failures.json` (54351 entries).
