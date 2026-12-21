# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **115 / 249** in one workflow run
- Measured: **21492** cases; passed **20089**, failed **1403** (93.47%)
- Charter denominator: **89403**; measured **21492** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **7** batches / **1393** cases (OOM or truncated — never counted as passes)
- Wall clock: **1557.2 s** → **13.8 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **1.0× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 16759 | 17777 | 1018 |
| `built-ins` | 3256 | 3639 | 383 |
| `harness` | 74 | 76 | 2 |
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
| `THROW:Test262Error:runtime` | 1020 |
| `THROW:TypeError:runtime` | 114 |
| `THROW:SyntaxError:parse` | 76 |
| `THROW:ReferenceError:runtime` | 60 |
| `OK` | 1 |
| `THROW:Error:runtime` | 99 |
| `THROW:RangeError:runtime` | 5 |
| `THROW:SyntaxError:runtime` | 16 |
| `THROW:SyntaxError:resolution` | 10 |
| `THROW:InternalError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 419 |
| `test/built-ins/TypedArray` | 43 |
| `test/built-ins/Number` | 216 |
| `test/language/module-code` | 80 |
| `test/language/statements` | 291 |
| `test/built-ins/Temporal` | 34 |
| `test/built-ins/TypedArrayConstructors` | 33 |
| `test/language/import` | 89 |
| `test/language/global-code` | 24 |
| `test/language/types` | 3 |
| `test/language/comments` | 1 |
| `test/built-ins/parseInt` | 1 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/language/eval-code` | 44 |
| `test/built-ins/Uint8Array` | 27 |
| `test/language/literals` | 18 |
| `test/language/function-code` | 10 |
| `test/built-ins/WeakSet` | 5 |
| `test/built-ins/WeakMap` | 12 |
| `test/built-ins/decodeURIComponent` | 4 |
| `test/language/arguments-object` | 22 |
| `test/language/computed-property-names` | 15 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/undefined` | 3 |
| `test/built-ins/ThrowTypeError` | 3 |
| `test/built-ins/parseFloat` | 2 |

## Integrity

**FAILED**
- missing batches: [102, 111, 117, 118, 119, 120, 121, 122, 123, 124, 125, 126, 127, 128, 129, 130, 131, 132, 133, 134, 135, 136, 137, 138, 139, 140, 141, 142, 143, 144, 145, 146, 147, 148, 149, 150, 151, 152, 153, 154, 155, 156, 157, 158, 159, 160, 161, 162, 163, 164, 165, 166, 167, 168, 169, 170, 171, 172, 173, 174, 175, 176, 177, 178, 179, 180, 181, 182, 183, 184, 185, 186, 187, 188, 189, 190, 191, 192, 193, 194, 195, 196, 197, 198, 199, 200, 201, 202, 203, 204, 205, 206, 207, 208, 209, 210, 211, 212, 213, 214, 215, 216, 217, 218, 219, 220, 221, 222, 223, 224, 225, 226, 227, 228, 229, 230, 231, 232, 233, 234, 235, 236, 237, 238, 239, 240, 241, 242, 243, 244, 245, 246, 247, 248]
- batch 1: no Total tests line (run did not finish)
- batch 9: no Total tests line (run did not finish)
- batch 15: no Total tests line (run did not finish)
- batch 16: no Total tests line (run did not finish)
- batch 25: no Total tests line (run did not finish)
- batch 32: no Total tests line (run did not finish)
- batch 91: no Total tests line (run did not finish)

The complete failing list is `full_parallel_failures.json` (1403 entries).
