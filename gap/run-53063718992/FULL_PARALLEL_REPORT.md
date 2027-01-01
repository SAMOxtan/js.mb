# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **187 / 249** in one workflow run
- Measured: **44774** cases; passed **44774**, failed **0** (100.00% measured-only)

## Accurate coverage (unmeasured = FAILED)

- Coverage: **50.08%** = 44774 passed / 89403 charter denominator
- Full-suite coverage: **45.22%** = 44774 passed / 99014 expanded executions (includes the two charter exclusions)
- Effective failures: **44629** = 0 engine/harness failures + 44629 unmeasured (integrity-truncated batches counted as failed)
- Incomplete-batch cases: **0** in **0** batches; total unmeasured (including missing batches): **44629**
- Measured-only pass rate (100.00%) is a diagnostic, NOT coverage.
- Charter denominator: **89403**; measured **44774** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **5789.1 s** → **7.7 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **0.6× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 30636 | 30636 | 0 |
| `built-ins` | 13983 | 13983 | 0 |
| `harness` | 155 | 155 | 0 |
| `annexB` | **MISSING — cases were dropped** | — | — |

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
| — | 0 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |

## Integrity

**FAILED**
- missing batches: [181, 182, 183, 184, 191, 192, 193, 194, 195, 196, 197, 198, 199, 200, 201, 202, 203, 204, 205, 206, 207, 208, 209, 210, 211, 212, 213, 214, 215, 216, 217, 218, 219, 220, 221, 222, 223, 224, 225, 226, 227, 228, 229, 230, 231, 232, 233, 234, 235, 236, 237, 238, 239, 240, 241, 242, 243, 244, 245, 246, 247, 248]
- 6 chunk checkpoint(s) missing (resume only those)

The complete failing list is `full_parallel_failures.json` (0 entries).
