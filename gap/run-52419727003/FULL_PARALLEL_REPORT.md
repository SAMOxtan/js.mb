# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **249 / 249** in one workflow run
- Measured: **87388** cases; passed **86727**, failed **661** (99.24% measured-only)

## Accurate coverage (unmeasured = FAILED)

- Coverage: **97.01%** = 86727 passed / 89403 charter denominator
- Full-suite coverage: **87.59%** = 86727 passed / 99014 expanded executions (includes the two charter exclusions)
- Effective failures: **2676** = 661 engine/harness failures + 2015 unmeasured (integrity-truncated batches counted as failed)
- Incomplete-batch cases: **0** in **0** batches; total unmeasured (including missing batches): **2015**
- Measured-only pass rate (99.24%) is a diagnostic, NOT coverage.
- Charter denominator: **89403**; measured **87388** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **8335.3 s** → **10.5 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **0.8× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 39985 | 40197 | 212 |
| `built-ins` | 45194 | 45636 | 442 |
| `annexB` | 1337 | 1344 | 7 |
| `harness` | 211 | 211 | 0 |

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
| `(no FAILED line)` | 95 |
| `THROW:Test262Error:runtime` | 470 |
| `THROW:InternalError:runtime` | 4 |
| `THROW:TypeError:runtime` | 30 |
| `THROW:SyntaxError:resolution` | 8 |
| `THROW:SyntaxError:parse` | 17 |
| `THROW:Error:runtime` | 34 |
| `THROW:ReferenceError:runtime` | 1 |
| `THROW:SyntaxError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/statements` | 110 |
| `test/built-ins/decodeURIComponent` | 2 |
| `test/language/module-code` | 35 |
| `test/language/arguments-object` | 5 |
| `test/language/import` | 4 |
| `test/built-ins/undefined` | 1 |
| `test/built-ins/TypedArrayConstructors` | 8 |
| `test/language/expressions` | 36 |
| `test/built-ins/Temporal` | 28 |
| `test/language/eval-code` | 4 |
| `test/language/function-code` | 7 |
| `test/language/literals` | 4 |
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
| `test/built-ins/ShadowRealm` | 7 |
| `test/built-ins/Reflect` | 2 |
| `test/built-ins/Promise` | 13 |
| `test/built-ins/decodeURI` | 2 |
| `test/built-ins/Atomics` | 176 |
| `test/built-ins/Function` | 57 |
| `test/built-ins/GeneratorPrototype` | 8 |
| `test/built-ins/Infinity` | 1 |
| `test/built-ins/Array` | 3 |
| `test/built-ins/SharedArrayBuffer` | 2 |
| `test/built-ins/AsyncFromSyncIteratorPrototype` | 6 |
| `test/built-ins/GeneratorFunction` | 2 |
| `test/built-ins/AsyncGeneratorPrototype` | 2 |
| `test/built-ins/String` | 2 |
| `test/built-ins/AsyncDisposableStack` | 5 |
| `test/built-ins/AbstractModuleSource` | 8 |
| `test/annexB/built-ins` | 1 |
| `test/annexB/language` | 6 |

## Integrity

**FAILED**
- 37 chunk checkpoint(s) missing (resume only those)

The complete failing list is `full_parallel_failures.json` (661 entries).
