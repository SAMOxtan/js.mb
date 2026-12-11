# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **75 / 75** in one workflow run
- Measured: **87003** cases; passed **47966**, failed **39037** (55.13%)
- Charter denominator: **89403**; measured **87003** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **2** batches / **2400** cases (OOM or truncated — never counted as passes)
- Wall clock: **164.2 s** → **529.8 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **40.2× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 25947 | 40262 | 14315 |
| `built-ins` | 21196 | 45210 | 24014 |
| `annexB` | 606 | 1314 | 708 |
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
| `THROW:Test262Error:runtime` | 16895 |
| `THROW:TypeError:runtime` | 14379 |
| `THROW:ReferenceError:runtime` | 1667 |
| `THROW:SyntaxError:parse` | 4337 |
| `THROW:Error:runtime` | 1454 |
| `THROW:TypeError:resolution` | 169 |
| `THROW:RangeError:runtime` | 19 |
| `THROW:SyntaxError:runtime` | 108 |
| `THROW:InternalError:runtime` | 4 |
| `OK` | 3 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/annexB/built-ins` | 359 |
| `test/annexB/language` | 349 |
| `test/built-ins/AsyncDisposableStack` | 148 |
| `test/built-ins/AsyncFromSyncIteratorPrototype` | 24 |
| `test/built-ins/AsyncGeneratorPrototype` | 30 |
| `test/built-ins/AsyncIteratorPrototype` | 11 |
| `test/built-ins/DisposableStack` | 155 |
| `test/built-ins/Iterator` | 722 |
| `test/built-ins/Proxy` | 575 |
| `test/built-ins/Reflect` | 184 |
| `test/built-ins/RegExpStringIteratorPrototype` | 20 |
| `test/built-ins/ShadowRealm` | 98 |
| `test/built-ins/SuppressedError` | 26 |
| `test/built-ins/TypedArray` | 1887 |
| `test/built-ins/Uint8Array` | 96 |
| `test/built-ins/Atomics` | 507 |
| `test/built-ins/Error` | 115 |
| `test/built-ins/Promise` | 437 |
| `test/built-ins/Symbol` | 77 |
| `test/language/module-code` | 483 |
| `test/built-ins/ArrayBuffer` | 334 |
| `test/built-ins/BigInt` | 62 |
| `test/built-ins/Temporal` | 7741 |
| `test/language/import` | 197 |
| `test/built-ins/AbstractModuleSource` | 8 |
| `test/built-ins/Map` | 108 |
| `test/built-ins/Set` | 356 |
| `test/built-ins/AggregateError` | 16 |
| `test/built-ins/GeneratorPrototype` | 21 |
| `test/built-ins/AsyncGeneratorFunction` | 16 |
| `test/built-ins/GeneratorFunction` | 15 |
| `test/built-ins/ArrayIteratorPrototype` | 14 |
| `test/built-ins/AsyncFunction` | 11 |
| `test/language/literals` | 241 |
| `test/built-ins/NaN` | 6 |
| `test/built-ins/DataView` | 642 |
| `test/built-ins/WeakSet` | 25 |
| `test/language/destructuring` | 7 |
| `test/language/eval-code` | 265 |
| `test/built-ins/undefined` | 5 |

## Integrity

**FAILED**
- batch 1: run aborted: Active test at executable exit; no Total tests line (run did not finish)
- batch 3: run aborted: Active test at executable exit; no Total tests line (run did not finish)

The complete failing list is `full_parallel_failures.json` (39037 entries).
