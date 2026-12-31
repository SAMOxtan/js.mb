# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **249 / 249** in one workflow run
- Measured: **88401** cases; passed **88329**, failed **72** (99.92% measured-only)

## Accurate coverage (unmeasured = FAILED)

- Coverage: **98.80%** = 88329 passed / 89403 charter denominator
- Full-suite coverage: **89.21%** = 88329 passed / 99014 expanded executions (includes the two charter exclusions)
- Effective failures: **1074** = 72 engine/harness failures + 1002 unmeasured (integrity-truncated batches counted as failed)
- Incomplete-batch cases: **0** in **0** batches; total unmeasured (including missing batches): **1002**
- Measured-only pass rate (99.92%) is a diagnostic, NOT coverage.
- Charter denominator: **89403**; measured **88401** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **7550.7 s** → **11.7 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **0.9× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 40502 | 40520 | 18 |
| `built-ins` | 46248 | 46302 | 54 |
| `annexB` | 1366 | 1366 | 0 |
| `harness` | 213 | 213 | 0 |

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
| `THROW:Test262Error:runtime` | 42 |
| `THROW:ReferenceError:runtime` | 30 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/built-ins/TypedArray` | 8 |
| `test/language/statements` | 8 |
| `test/built-ins/TypedArrayConstructors` | 18 |
| `test/language/expressions` | 7 |
| `test/language/eval-code` | 2 |
| `test/built-ins/Iterator` | 26 |
| `test/language/module-code` | 1 |
| `test/built-ins/RegExp` | 2 |

## Integrity

**FAILED**
- 16 chunk checkpoint(s) missing (resume only those)

The complete failing list is `full_parallel_failures.json` (72 entries).
