# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **75 / 75** in one workflow run
- Measured: **71403** cases; passed **39647**, failed **31756** (55.53%)
- Charter denominator: **89403**; measured **71403** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **15** batches / **18000** cases (OOM or truncated — never counted as passes)
- Wall clock: **168.8 s** → **423.1 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **32.1× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 23710 | 36778 | 13068 |
| `built-ins` | 15478 | 33855 | 18377 |
| `annexB` | 242 | 553 | 311 |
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
| `THROW:Test262Error:runtime` | 13336 |
| `THROW:TypeError:runtime` | 11875 |
| `THROW:ReferenceError:runtime` | 1121 |
| `THROW:SyntaxError:parse` | 3926 |
| `THROW:Error:runtime` | 1326 |
| `THROW:TypeError:resolution` | 65 |
| `THROW:RangeError:runtime` | 11 |
| `THROW:SyntaxError:runtime` | 89 |
| `THROW:InternalError:runtime` | 4 |
| `OK` | 1 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/annexB/built-ins` | 185 |
| `test/annexB/language` | 126 |
| `test/built-ins/AsyncDisposableStack` | 148 |
| `test/built-ins/AsyncFromSyncIteratorPrototype` | 24 |
| `test/built-ins/AsyncGeneratorPrototype` | 30 |
| `test/built-ins/AsyncIteratorPrototype` | 11 |
| `test/built-ins/DisposableStack` | 155 |
| `test/built-ins/Iterator` | 449 |
| `test/built-ins/Proxy` | 210 |
| `test/built-ins/Reflect` | 134 |
| `test/built-ins/RegExpStringIteratorPrototype` | 20 |
| `test/built-ins/ShadowRealm` | 98 |
| `test/built-ins/SuppressedError` | 26 |
| `test/built-ins/TypedArray` | 1355 |
| `test/built-ins/Uint8Array` | 96 |
| `test/built-ins/Atomics` | 159 |
| `test/built-ins/Error` | 115 |
| `test/built-ins/Promise` | 151 |
| `test/built-ins/Symbol` | 77 |
| `test/language/module-code` | 206 |
| `test/built-ins/ArrayBuffer` | 176 |
| `test/built-ins/BigInt` | 62 |
| `test/built-ins/Temporal` | 7067 |
| `test/language/import` | 192 |
| `test/built-ins/AbstractModuleSource` | 8 |
| `test/built-ins/Map` | 53 |
| `test/built-ins/Set` | 115 |
| `test/built-ins/AggregateError` | 16 |
| `test/built-ins/GeneratorPrototype` | 21 |
| `test/built-ins/AsyncGeneratorFunction` | 16 |
| `test/built-ins/GeneratorFunction` | 17 |
| `test/built-ins/ArrayIteratorPrototype` | 14 |
| `test/built-ins/AsyncFunction` | 11 |
| `test/language/literals` | 89 |
| `test/built-ins/NaN` | 6 |
| `test/built-ins/DataView` | 214 |
| `test/built-ins/WeakSet` | 25 |
| `test/language/destructuring` | 7 |
| `test/language/eval-code` | 165 |
| `test/built-ins/undefined` | 5 |

## Integrity

**FAILED**
- batch 1: run aborted: Active test at executable exit; no Total tests line (run did not finish)
- batch 3: run aborted: Active test at executable exit; no Total tests line (run did not finish)
- batch 11: run aborted: SIGTRAP, Fatal JavaScript out of memory, Active test at executable exit, signal:; no Total tests line (run did not finish)
- batch 12: run aborted: SIGTRAP, Fatal JavaScript out of memory, Active test at executable exit, signal:; no Total tests line (run did not finish)
- batch 13: run aborted: SIGTRAP, Fatal JavaScript out of memory, Active test at executable exit, signal:; no Total tests line (run did not finish)
- batch 14: run aborted: SIGTRAP, Fatal JavaScript out of memory, Active test at executable exit, signal:; no Total tests line (run did not finish)
- batch 15: run aborted: SIGTRAP, Fatal JavaScript out of memory, Active test at executable exit, signal:; no Total tests line (run did not finish)
- batch 16: run aborted: SIGTRAP, Fatal JavaScript out of memory, Active test at executable exit, signal:; no Total tests line (run did not finish)
- batch 17: run aborted: SIGTRAP, Fatal JavaScript out of memory, Active test at executable exit, signal:; no Total tests line (run did not finish)
- batch 18: run aborted: SIGTRAP, Fatal JavaScript out of memory, Active test at executable exit, signal:; no Total tests line (run did not finish)
- batch 19: run aborted: SIGTRAP, Fatal JavaScript out of memory, Active test at executable exit, signal:; no Total tests line (run did not finish)
- batch 22: run aborted: SIGTRAP, Fatal JavaScript out of memory, Active test at executable exit, signal:; no Total tests line (run did not finish)
- batch 23: run aborted: SIGTRAP, Fatal JavaScript out of memory, Active test at executable exit, signal:; no Total tests line (run did not finish)
- batch 24: run aborted: SIGTRAP, Fatal JavaScript out of memory, Active test at executable exit, signal:; no Total tests line (run did not finish)
- batch 25: run aborted: SIGTRAP, Fatal JavaScript out of memory, Active test at executable exit, signal:; no Total tests line (run did not finish)

The complete failing list is `full_parallel_failures.json` (31756 entries).
