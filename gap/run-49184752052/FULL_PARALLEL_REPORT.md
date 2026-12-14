# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **75 / 75** in one workflow run
- Measured: **88203** cases; passed **61899**, failed **26304** (70.18%)
- Charter denominator: **89403**; measured **88203** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **1** batches / **1200** cases (OOM or truncated — never counted as passes)
- Wall clock: **477.4 s** → **184.8 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **14.0× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 33597 | 40626 | 7029 |
| `built-ins` | 27457 | 46012 | 18555 |
| `annexB` | 628 | 1348 | 720 |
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
| `THROW:Test262Error:runtime` | 17187 |
| `THROW:TypeError:runtime` | 4168 |
| `THROW:ReferenceError:runtime` | 679 |
| `THROW:SyntaxError:parse` | 2299 |
| `THROW:TypeError:resolution` | 400 |
| `THROW:Error:runtime` | 962 |
| `THROW:SyntaxError:runtime` | 75 |
| `THROW:RangeError:runtime` | 525 |
| `THROW:InternalError:runtime` | 4 |
| `OK` | 3 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/annexB/built-ins` | 368 |
| `test/annexB/language` | 352 |
| `test/built-ins/AsyncDisposableStack` | 165 |
| `test/built-ins/AsyncIteratorPrototype` | 11 |
| `test/built-ins/DisposableStack` | 172 |
| `test/built-ins/Iterator` | 732 |
| `test/built-ins/Proxy` | 485 |
| `test/built-ins/Reflect` | 202 |
| `test/built-ins/RegExpStringIteratorPrototype` | 20 |
| `test/built-ins/ShadowRealm` | 114 |
| `test/built-ins/SuppressedError` | 30 |
| `test/built-ins/TypedArray` | 1895 |
| `test/built-ins/AsyncGeneratorPrototype` | 27 |
| `test/built-ins/Atomics` | 514 |
| `test/built-ins/Error` | 104 |
| `test/built-ins/Promise` | 432 |
| `test/built-ins/ArrayBuffer` | 332 |
| `test/built-ins/BigInt` | 67 |
| `test/language/import` | 198 |
| `test/built-ins/AbstractModuleSource` | 8 |
| `test/built-ins/Map` | 122 |
| `test/built-ins/Set` | 358 |
| `test/built-ins/AggregateError` | 18 |
| `test/built-ins/GeneratorPrototype` | 25 |
| `test/built-ins/AsyncGeneratorFunction` | 14 |
| `test/built-ins/GeneratorFunction` | 17 |
| `test/built-ins/Uint8Array` | 54 |
| `test/built-ins/ArrayIteratorPrototype` | 16 |
| `test/built-ins/AsyncFunction` | 9 |
| `test/built-ins/Symbol` | 63 |
| `test/language/literals` | 251 |
| `test/built-ins/NaN` | 6 |
| `test/built-ins/DataView` | 476 |
| `test/built-ins/WeakSet` | 27 |
| `test/language/eval-code` | 277 |
| `test/built-ins/undefined` | 5 |
| `test/built-ins/AsyncFromSyncIteratorPrototype` | 14 |
| `test/built-ins/WeakMap` | 83 |
| `test/built-ins/JSON` | 145 |
| `test/built-ins/Function` | 331 |

## Integrity

**FAILED**
- batch 1: no Total tests line (run did not finish)

The complete failing list is `full_parallel_failures.json` (26304 entries).
