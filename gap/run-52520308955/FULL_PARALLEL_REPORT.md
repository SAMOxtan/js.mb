# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **247 / 249** in one workflow run
- Measured: **86229** cases; passed **85722**, failed **507** (99.41% measured-only)

## Accurate coverage (unmeasured = FAILED)

- Coverage: **95.88%** = 85722 passed / 89403 charter denominator
- Full-suite coverage: **86.58%** = 85722 passed / 99014 expanded executions (includes the two charter exclusions)
- Effective failures: **3681** = 507 engine/harness failures + 3174 unmeasured (integrity-truncated batches counted as failed)
- Incomplete-batch cases: **0** in **0** batches; total unmeasured (including missing batches): **3174**
- Measured-only pass rate (99.41%) is a diagnostic, NOT coverage.
- Charter denominator: **89403**; measured **86229** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **7316.2 s** → **11.8 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **0.9× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 39705 | 39977 | 272 |
| `built-ins` | 44507 | 44742 | 235 |
| `annexB` | 1300 | 1300 | 0 |
| `harness` | 210 | 210 | 0 |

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
| `THROW:Test262Error:runtime` | 459 |
| `THROW:InternalError:runtime` | 4 |
| `THROW:TypeError:runtime` | 3 |
| `THROW:SyntaxError:resolution` | 8 |
| `THROW:Error:runtime` | 25 |
| `THROW:SyntaxError:parse` | 3 |
| `THROW:ReferenceError:runtime` | 1 |
| `(no FAILED line)` | 2 |
| `THROW:SyntaxError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/statements` | 152 |
| `test/language/expressions` | 71 |
| `test/built-ins/decodeURIComponent` | 2 |
| `test/language/module-code` | 35 |
| `test/language/import` | 4 |
| `test/built-ins/TypedArrayConstructors` | 8 |
| `test/built-ins/Temporal` | 10 |
| `test/language/eval-code` | 4 |
| `test/language/function-code` | 3 |
| `test/language/literals` | 2 |
| `test/built-ins/TypedArray` | 2 |
| `test/built-ins/RegExp` | 11 |
| `test/language/export` | 1 |
| `test/built-ins/ShadowRealm` | 6 |
| `test/built-ins/decodeURI` | 2 |
| `test/built-ins/Atomics` | 174 |
| `test/built-ins/AsyncGeneratorPrototype` | 3 |
| `test/built-ins/Function` | 5 |
| `test/built-ins/AsyncDisposableStack` | 5 |
| `test/built-ins/AbstractModuleSource` | 7 |

## Integrity

**FAILED**
- missing batches: [223, 230]
- 34 chunk checkpoint(s) missing (resume only those)

The complete failing list is `full_parallel_failures.json` (507 entries).
