# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **20 / 249** in one workflow run
- Measured: **199** cases; passed **159**, failed **40** (79.90%)
- Charter denominator: **89403**; measured **199** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **19** batches / **3781** cases (OOM or truncated — never counted as passes)
- Wall clock: **617.0 s** → **0.3 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **0.0× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 138 | 164 | 26 |
| `built-ins` | 20 | 34 | 14 |
| `harness` | 1 | 1 | 0 |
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
| `THROW:Test262Error:runtime` | 24 |
| `THROW:SyntaxError:parse` | 7 |
| `THROW:TypeError:runtime` | 6 |
| `THROW:RangeError:runtime` | 1 |
| `THROW:Error:runtime` | 1 |
| `THROW:TypeError:resolution` | 1 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 13 |
| `test/language/statements` | 7 |
| `test/built-ins/TypedArray` | 6 |
| `test/built-ins/Temporal` | 4 |
| `test/built-ins/TypedArrayConstructors` | 3 |
| `test/language/eval-code` | 2 |
| `test/language/module-code` | 2 |
| `test/built-ins/WeakMap` | 1 |
| `test/language/block-scope` | 1 |
| `test/language/import` | 1 |

## Integrity

**FAILED**
- missing batches: [20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 63, 64, 65, 66, 67, 68, 69, 70, 71, 72, 73, 74, 75, 76, 77, 78, 79, 80, 81, 82, 83, 84, 85, 86, 87, 88, 89, 90, 91, 92, 93, 94, 95, 96, 97, 98, 99, 100, 101, 102, 103, 104, 105, 106, 107, 108, 109, 110, 111, 112, 113, 114, 115, 116, 117, 118, 119, 120, 121, 122, 123, 124, 125, 126, 127, 128, 129, 130, 131, 132, 133, 134, 135, 136, 137, 138, 139, 140, 141, 142, 143, 144, 145, 146, 147, 148, 149, 150, 151, 152, 153, 154, 155, 156, 157, 158, 159, 160, 161, 162, 163, 164, 165, 166, 167, 168, 169, 170, 171, 172, 173, 174, 175, 176, 177, 178, 179, 180, 181, 182, 183, 184, 185, 186, 187, 188, 189, 190, 191, 192, 193, 194, 195, 196, 197, 198, 199, 200, 201, 202, 203, 204, 205, 206, 207, 208, 209, 210, 211, 212, 213, 214, 215, 216, 217, 218, 219, 220, 221, 222, 223, 224, 225, 226, 227, 228, 229, 230, 231, 232, 233, 234, 235, 236, 237, 238, 239, 240, 241, 242, 243, 244, 245, 246, 247, 248]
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
- batch 13: no Total tests line (run did not finish)
- batch 14: no Total tests line (run did not finish)
- batch 15: no Total tests line (run did not finish)
- batch 16: no Total tests line (run did not finish)
- batch 17: no Total tests line (run did not finish)
- batch 18: no Total tests line (run did not finish)
- batch 19: no Total tests line (run did not finish)

The complete failing list is `full_parallel_failures.json` (40 entries).
