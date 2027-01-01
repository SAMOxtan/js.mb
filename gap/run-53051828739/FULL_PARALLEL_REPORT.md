# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **237 / 249** in one workflow run
- Measured: **79285** cases; passed **79281**, failed **4** (99.99% measured-only)

## Accurate coverage (unmeasured = FAILED)

- Coverage: **88.68%** = 79281 passed / 89403 charter denominator
- Full-suite coverage: **80.07%** = 79281 passed / 99014 expanded executions (includes the two charter exclusions)
- Effective failures: **10122** = 4 engine/harness failures + 10118 unmeasured (integrity-truncated batches counted as failed)
- Incomplete-batch cases: **0** in **0** batches; total unmeasured (including missing batches): **10118**
- Measured-only pass rate (99.99%) is a diagnostic, NOT coverage.
- Charter denominator: **89403**; measured **79285** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **6278.5 s** → **12.6 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **1.0× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 38721 | 38724 | 3 |
| `built-ins` | 39342 | 39343 | 1 |
| `annexB` | 1016 | 1016 | 0 |
| `harness` | 202 | 202 | 0 |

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
| `THROW:Test262Error:runtime` | 4 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/statements` | 2 |
| `test/language/module-code` | 1 |
| `test/built-ins/RegExp` | 1 |

## Integrity

**FAILED**
- missing batches: [236, 238, 239, 240, 241, 242, 243, 244, 245, 246, 247, 248]
- 10 chunk checkpoint(s) missing (resume only those)

The complete failing list is `full_parallel_failures.json` (4 entries).
