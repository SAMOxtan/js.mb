# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **75 / 75** in one workflow run
- Measured: **0** cases; passed **0**, failed **0** (0.00%)
- Charter denominator: **89403**; measured **0** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **75** batches / **89403** cases (OOM or truncated — never counted as passes)
- Wall clock: **135.0 s** → **0.0 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **0.0× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `annexB` | **MISSING — cases were dropped** | — | — |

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
| — | 0 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |

## Integrity

**FAILED**
- batch 0: no Total tests line (run did not finish)
- batch 1: no Total tests line (run did not finish)
- batch 2: no Total tests line (run did not finish)
- batch 3: no Total tests line (run did not finish)
- batch 4: no Total tests line (run did not finish)
- batch 5: no Total tests line (run did not finish)
- batch 6: no Total tests line (run did not finish)
- batch 7: no Total tests line (run did not finish)
- batch 8: no Total tests line (run did not finish)
- batch 9: no Total tests line (run did not finish)
- batch 10: no Total tests line (run did not finish)
- batch 11: no Total tests line (run did not finish)
- batch 12: no Total tests line (run did not finish)
- batch 13: no Total tests line (run did not finish)
- batch 14: no Total tests line (run did not finish)
- batch 15: no Total tests line (run did not finish)
- batch 16: no Total tests line (run did not finish)
- batch 17: no Total tests line (run did not finish)
- batch 18: no Total tests line (run did not finish)
- batch 19: no Total tests line (run did not finish)
- batch 20: no Total tests line (run did not finish)
- batch 21: no Total tests line (run did not finish)
- batch 22: no Total tests line (run did not finish)
- batch 23: no Total tests line (run did not finish)
- batch 24: no Total tests line (run did not finish)
- batch 25: no Total tests line (run did not finish)
- batch 26: no Total tests line (run did not finish)
- batch 27: no Total tests line (run did not finish)
- batch 28: no Total tests line (run did not finish)
- batch 29: no Total tests line (run did not finish)
- batch 30: no Total tests line (run did not finish)
- batch 31: no Total tests line (run did not finish)
- batch 32: no Total tests line (run did not finish)
- batch 33: no Total tests line (run did not finish)
- batch 34: no Total tests line (run did not finish)
- batch 35: no Total tests line (run did not finish)
- batch 36: no Total tests line (run did not finish)
- batch 37: no Total tests line (run did not finish)
- batch 38: no Total tests line (run did not finish)
- batch 39: no Total tests line (run did not finish)
- batch 40: no Total tests line (run did not finish)
- batch 41: no Total tests line (run did not finish)
- batch 42: no Total tests line (run did not finish)
- batch 43: no Total tests line (run did not finish)
- batch 44: no Total tests line (run did not finish)
- batch 45: no Total tests line (run did not finish)
- batch 46: no Total tests line (run did not finish)
- batch 47: no Total tests line (run did not finish)
- batch 48: no Total tests line (run did not finish)
- batch 49: no Total tests line (run did not finish)
- batch 50: no Total tests line (run did not finish)
- batch 51: no Total tests line (run did not finish)
- batch 52: no Total tests line (run did not finish)
- batch 53: no Total tests line (run did not finish)
- batch 54: no Total tests line (run did not finish)
- batch 55: no Total tests line (run did not finish)
- batch 56: no Total tests line (run did not finish)
- batch 57: no Total tests line (run did not finish)
- batch 58: no Total tests line (run did not finish)
- batch 59: no Total tests line (run did not finish)
- batch 60: no Total tests line (run did not finish)
- batch 61: no Total tests line (run did not finish)
- batch 62: no Total tests line (run did not finish)
- batch 63: no Total tests line (run did not finish)
- batch 64: no Total tests line (run did not finish)
- batch 65: no Total tests line (run did not finish)
- batch 66: no Total tests line (run did not finish)
- batch 67: no Total tests line (run did not finish)
- batch 68: no Total tests line (run did not finish)
- batch 69: no Total tests line (run did not finish)
- batch 70: no Total tests line (run did not finish)
- batch 71: no Total tests line (run did not finish)
- batch 72: no Total tests line (run did not finish)
- batch 73: no Total tests line (run did not finish)
- batch 74: no Total tests line (run did not finish)

The complete failing list is `full_parallel_failures.json` (0 entries).
