# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **248 / 249** in one workflow run
- Measured: **88937** cases; passed **88937**, failed **0** (100.00% measured-only)

## Accurate coverage (unmeasured = FAILED)

- Coverage: **99.48%** = 88937 passed / 89403 charter denominator
- Full-suite coverage: **89.82%** = 88937 passed / 99014 expanded executions (includes the two charter exclusions)
- Effective failures: **466** = 0 engine/harness failures + 466 unmeasured (integrity-truncated batches counted as failed)
- Incomplete-batch cases: **0** in **0** batches; total unmeasured (including missing batches): **466**
- Measured-only pass rate (100.00%) is a diagnostic, NOT coverage.
- Charter denominator: **89403**; measured **88937** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **7686.1 s** → **11.6 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **0.9× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 40626 | 40626 | 0 |
| `built-ins` | 46720 | 46720 | 0 |
| `annexB` | 1376 | 1376 | 0 |
| `harness` | 215 | 215 | 0 |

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
- missing batches: [108]
- 7 chunk checkpoint(s) missing (resume only those)

The complete failing list is `full_parallel_failures.json` (0 entries).
