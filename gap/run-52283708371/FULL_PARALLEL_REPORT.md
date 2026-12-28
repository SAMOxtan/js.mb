# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **249 / 249** in one workflow run
- Measured: **87719** cases; passed **87011**, failed **708** (99.19% measured-only)

## Accurate coverage (unmeasured = FAILED)

- Coverage: **97.32%** = 87011 passed / 89403 charter denominator
- Full-suite coverage: **87.88%** = 87011 passed / 99014 expanded executions (includes the two charter exclusions)
- Effective failures: **2392** = 708 engine/harness failures + 1684 unmeasured (integrity-truncated batches counted as failed)
- Incomplete-batch cases: **0** in **0** batches; total unmeasured (including missing batches): **1684**
- Measured-only pass rate (99.19%) is a diagnostic, NOT coverage.
- Charter denominator: **89403**; measured **87719** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **7575.9 s** → **11.6 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **0.9× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 40109 | 40311 | 202 |
| `built-ins` | 45346 | 45843 | 497 |
| `annexB` | 1347 | 1354 | 7 |
| `harness` | 209 | 211 | 2 |

`annexB` is counted, never excluded. A missing runner capability (raw goal, async `$DONE`, `$262`, module fixtures) is a real failed assertion here, per charter rule 5.

Speed comes from four measured changes, not from a smaller suite:

| Lever | Source |
| --- | --- |
| 249 batches in one matrix run | GitHub Actions matrix, 256-job limit |
| `moon test --release` + wasm-opt -O2 | MoonBit commands.html / wasm build docs |
| `MOON_WASM_NEW_ALLOCATOR=1` (TLSF) | MoonBit wasm build docs |
| 1 codeload tarball instead of 108 per-blob API calls | workflow step 2 |
| `-p`/`-f` run only the generated file | MoonBit commands.html |

## Failing cases by observed result

| Observed | Count |
| --- | ---: |
| `THROW:Test262Error:runtime` | 588 |
| `THROW:Error:runtime` | 42 |
| `THROW:TypeError:runtime` | 30 |
| `THROW:RangeError:runtime` | 1 |
| `THROW:ReferenceError:runtime` | 2 |
| `THROW:SyntaxError:parse` | 21 |
| `THROW:InternalError:runtime` | 4 |
| `THROW:SyntaxError:resolution` | 8 |
| `OK` | 4 |
| `(no FAILED line)` | 6 |
| `THROW:SyntaxError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/built-ins/Temporal` | 52 |
| `test/language/module-code` | 34 |
| `test/language/expressions` | 84 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/language/statements` | 46 |
| `test/language/literals` | 8 |
| `test/built-ins/TypedArrayConstructors` | 10 |
| `test/built-ins/decodeURIComponent` | 2 |
| `test/language/import` | 5 |
| `test/language/arguments-object` | 5 |
| `test/built-ins/undefined` | 1 |
| `test/language/eval-code` | 4 |
| `test/language/function-code` | 7 |
| `test/language/destructuring` | 1 |
| `test/built-ins/TypedArray` | 4 |
| `test/built-ins/Proxy` | 10 |
| `test/built-ins/RegExp` | 62 |
| `test/built-ins/Object` | 10 |
| `test/built-ins/Symbol` | 2 |
| `test/built-ins/Math` | 12 |
| `test/language/directive-prologue` | 5 |
| `test/built-ins/NaN` | 1 |
| `test/language/export` | 1 |
| `test/built-ins/Promise` | 25 |
| `test/built-ins/ShadowRealm` | 7 |
| `test/built-ins/Reflect` | 2 |
| `test/built-ins/decodeURI` | 2 |
| `test/built-ins/Atomics` | 179 |
| `test/built-ins/Function` | 57 |
| `test/built-ins/GeneratorPrototype` | 8 |
| `test/built-ins/Infinity` | 1 |
| `test/built-ins/SharedArrayBuffer` | 2 |
| `test/built-ins/AsyncFromSyncIteratorPrototype` | 8 |
| `test/built-ins/Array` | 10 |
| `test/built-ins/GeneratorFunction` | 2 |
| `test/built-ins/AsyncGeneratorPrototype` | 8 |
| `test/built-ins/String` | 2 |
| `test/built-ins/AsyncDisposableStack` | 4 |
| `test/built-ins/AbstractModuleSource` | 8 |
| `test/annexB/built-ins` | 1 |

## Integrity

**FAILED**
- 35 chunk checkpoint(s) missing (resume only those)

The complete failing list is `full_parallel_failures.json` (708 entries).
