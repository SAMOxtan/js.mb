# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **249 / 249** in one workflow run
- Measured: **87551** cases; passed **86958**, failed **593** (99.32% measured-only)

## Accurate coverage (unmeasured = FAILED)

- Coverage: **97.27%** = 86958 passed / 89403 charter denominator
- Full-suite coverage: **87.82%** = 86958 passed / 99014 expanded executions (includes the two charter exclusions)
- Effective failures: **2445** = 593 engine/harness failures + 1852 unmeasured (integrity-truncated batches counted as failed)
- Incomplete-batch cases: **0** in **0** batches; total unmeasured (including missing batches): **1852**
- Measured-only pass rate (99.32%) is a diagnostic, NOT coverage.
- Charter denominator: **89403**; measured **87551** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **7565.5 s** → **11.6 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **0.9× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 39968 | 40251 | 283 |
| `built-ins` | 45431 | 45740 | 309 |
| `annexB` | 1348 | 1349 | 1 |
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
| `THROW:Test262Error:runtime` | 530 |
| `THROW:InternalError:runtime` | 4 |
| `THROW:TypeError:runtime` | 5 |
| `THROW:SyntaxError:resolution` | 8 |
| `THROW:Error:runtime` | 27 |
| `THROW:SyntaxError:parse` | 14 |
| `THROW:ReferenceError:runtime` | 1 |
| `(no FAILED line)` | 2 |
| `THROW:SyntaxError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/statements` | 153 |
| `test/language/expressions` | 75 |
| `test/built-ins/decodeURIComponent` | 2 |
| `test/language/module-code` | 35 |
| `test/language/import` | 4 |
| `test/built-ins/TypedArrayConstructors` | 8 |
| `test/built-ins/Temporal` | 26 |
| `test/language/eval-code` | 4 |
| `test/language/function-code` | 7 |
| `test/language/literals` | 4 |
| `test/built-ins/TypedArray` | 4 |
| `test/built-ins/RegExp` | 60 |
| `test/language/export` | 1 |
| `test/built-ins/ShadowRealm` | 7 |
| `test/built-ins/decodeURI` | 2 |
| `test/built-ins/Atomics` | 178 |
| `test/built-ins/AsyncGeneratorPrototype` | 4 |
| `test/built-ins/Function` | 5 |
| `test/built-ins/AsyncDisposableStack` | 5 |
| `test/built-ins/AbstractModuleSource` | 8 |
| `test/annexB/built-ins` | 1 |

## Integrity

**FAILED**
- 35 chunk checkpoint(s) missing (resume only those)

The complete failing list is `full_parallel_failures.json` (593 entries).
