# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **75 / 75** in one workflow run
- Measured: **89403** cases; passed **50371**, failed **39032** (56.34%)
- Charter denominator: **89403**; measured **89403** (COMPLETE)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **179.4 s** → **498.4 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **37.8× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 27464 | 40984 | 13520 |
| `built-ins` | 22066 | 46826 | 24760 |
| `annexB` | 624 | 1376 | 752 |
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
| `THROW:Test262Error:runtime` | 17788 |
| `THROW:TypeError:runtime` | 13240 |
| `THROW:ReferenceError:runtime` | 1798 |
| `THROW:SyntaxError:parse` | 4389 |
| `THROW:Error:runtime` | 1490 |
| `THROW:TypeError:resolution` | 178 |
| `THROW:RangeError:runtime` | 19 |
| `OK` | 5 |
| `THROW:SyntaxError:runtime` | 119 |
| `THROW:InternalError:runtime` | 4 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/annexB/built-ins` | 388 |
| `test/annexB/language` | 364 |
| `test/built-ins/AsyncDisposableStack` | 179 |
| `test/built-ins/AsyncFromSyncIteratorPrototype` | 38 |
| `test/built-ins/AsyncGeneratorPrototype` | 61 |
| `test/built-ins/AsyncIteratorPrototype` | 22 |
| `test/built-ins/DisposableStack` | 186 |
| `test/built-ins/Iterator` | 748 |
| `test/built-ins/Proxy` | 607 |
| `test/built-ins/Reflect` | 212 |
| `test/built-ins/RegExpStringIteratorPrototype` | 34 |
| `test/built-ins/ShadowRealm` | 130 |
| `test/built-ins/SuppressedError` | 44 |
| `test/built-ins/TypedArray` | 1908 |
| `test/built-ins/Uint8Array` | 124 |
| `test/built-ins/Atomics` | 519 |
| `test/built-ins/Error` | 128 |
| `test/built-ins/Promise` | 450 |
| `test/built-ins/Symbol` | 104 |
| `test/language/module-code` | 506 |
| `test/built-ins/ArrayBuffer` | 336 |
| `test/built-ins/BigInt` | 78 |
| `test/built-ins/Temporal` | 7764 |
| `test/language/import` | 226 |
| `test/built-ins/AbstractModuleSource` | 8 |
| `test/built-ins/Map` | 135 |
| `test/built-ins/Set` | 360 |
| `test/built-ins/AggregateError` | 30 |
| `test/built-ins/GeneratorPrototype` | 28 |
| `test/built-ins/AsyncGeneratorFunction` | 26 |
| `test/built-ins/GeneratorFunction` | 22 |
| `test/built-ins/ArrayIteratorPrototype` | 16 |
| `test/built-ins/AsyncFunction` | 18 |
| `test/language/literals` | 265 |
| `test/built-ins/NaN` | 6 |
| `test/built-ins/DataView` | 658 |
| `test/built-ins/WeakSet` | 40 |
| `test/language/destructuring` | 11 |
| `test/language/eval-code` | 294 |
| `test/built-ins/undefined` | 5 |

## Integrity

All 75 batch results present, SHA-consistent, no crash markers, harness smoke passed in every job, and every `moon test` failure is a `full-gap:` case.

The complete failing list is `full_parallel_failures.json` (39032 entries).
