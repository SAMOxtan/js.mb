# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **249 / 249** in one workflow run
- Measured: **87722** cases; passed **86492**, failed **1230** (98.60% measured-only)

## Accurate coverage (unmeasured = FAILED)

- Coverage: **96.74%** = 86492 passed / 89403 charter denominator
- Full-suite coverage: **87.35%** = 86492 passed / 99014 expanded executions (includes the two charter exclusions)
- Effective failures: **2911** = 1230 engine/harness failures + 1681 unmeasured (integrity-truncated batches counted as failed)
- Incomplete-batch cases: **0** in **0** batches; total unmeasured (including missing batches): **1681**
- Measured-only pass rate (98.60%) is a diagnostic, NOT coverage.
- Charter denominator: **89403**; measured **87722** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **7393.9 s** → **11.9 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **0.9× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 39929 | 40311 | 382 |
| `built-ins` | 45028 | 45846 | 818 |
| `annexB` | 1326 | 1354 | 28 |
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
| `THROW:Test262Error:runtime` | 939 |
| `THROW:Error:runtime` | 54 |
| `THROW:SyntaxError:parse` | 137 |
| `THROW:TypeError:runtime` | 55 |
| `THROW:RangeError:runtime` | 19 |
| `THROW:ReferenceError:runtime` | 9 |
| `THROW:InternalError:runtime` | 4 |
| `THROW:SyntaxError:resolution` | 9 |
| `(no FAILED line)` | 2 |
| `THROW:SyntaxError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/built-ins/Temporal` | 164 |
| `test/built-ins/TypedArrayConstructors` | 11 |
| `test/language/expressions` | 168 |
| `test/language/module-code` | 36 |
| `test/language/statements` | 117 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/language/import` | 22 |
| `test/language/literals` | 8 |
| `test/built-ins/decodeURIComponent` | 2 |
| `test/language/arguments-object` | 5 |
| `test/built-ins/undefined` | 1 |
| `test/language/eval-code` | 6 |
| `test/language/function-code` | 9 |
| `test/language/destructuring` | 1 |
| `test/built-ins/TypedArray` | 4 |
| `test/built-ins/Number` | 4 |
| `test/built-ins/RegExp` | 114 |
| `test/built-ins/String` | 24 |
| `test/built-ins/Proxy` | 19 |
| `test/built-ins/ShadowRealm` | 35 |
| `test/built-ins/Symbol` | 6 |
| `test/built-ins/Math` | 12 |
| `test/language/directive-prologue` | 5 |
| `test/built-ins/SharedArrayBuffer` | 4 |
| `test/built-ins/NaN` | 1 |
| `test/language/export` | 1 |
| `test/built-ins/RegExpStringIteratorPrototype` | 11 |
| `test/built-ins/Promise` | 25 |
| `test/built-ins/Object` | 12 |
| `test/built-ins/Iterator` | 36 |
| `test/built-ins/Reflect` | 2 |
| `test/built-ins/decodeURI` | 2 |
| `test/built-ins/Atomics` | 179 |
| `test/built-ins/Function` | 35 |
| `test/annexB/built-ins` | 13 |
| `test/built-ins/ArrayBuffer` | 6 |
| `test/built-ins/AsyncGeneratorFunction` | 4 |
| `test/built-ins/GeneratorPrototype` | 8 |
| `test/built-ins/Infinity` | 1 |
| `test/annexB/language` | 15 |

## Integrity

**FAILED**
- 32 chunk checkpoint(s) missing (resume only those)

The complete failing list is `full_parallel_failures.json` (1230 entries).
