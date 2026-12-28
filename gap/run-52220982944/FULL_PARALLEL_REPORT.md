# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **141 / 249** in one workflow run
- Measured: **27871** cases; passed **27732**, failed **139** (99.50% measured-only)

## Accurate coverage (unmeasured = FAILED)

- Coverage: **31.02%** = 27732 passed / 89403 charter denominator
- Full-suite coverage: **28.01%** = 27732 passed / 99014 expanded executions (includes the two charter exclusions)
- Effective failures: **61671** = 139 engine/harness failures + 61532 unmeasured (integrity-truncated batches counted as failed)
- Incomplete-batch cases: **0** in **0** batches; total unmeasured (including missing batches): **61532**
- Measured-only pass rate (99.50%) is a diagnostic, NOT coverage.
- Charter denominator: **89403**; measured **27871** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **3704.6 s** → **7.5 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **0.6× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 22947 | 23061 | 114 |
| `built-ins` | 4678 | 4701 | 23 |
| `harness` | 107 | 109 | 2 |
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
| `THROW:Test262Error:runtime` | 90 |
| `THROW:Error:runtime` | 21 |
| `THROW:TypeError:runtime` | 12 |
| `THROW:RangeError:runtime` | 1 |
| `THROW:ReferenceError:runtime` | 1 |
| `THROW:SyntaxError:parse` | 6 |
| `THROW:InternalError:runtime` | 2 |
| `THROW:SyntaxError:resolution` | 6 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/built-ins/Temporal` | 12 |
| `test/language/module-code` | 23 |
| `test/language/expressions` | 43 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/language/statements` | 22 |
| `test/language/literals` | 4 |
| `test/built-ins/TypedArrayConstructors` | 8 |
| `test/language/import` | 5 |
| `test/built-ins/decodeURIComponent` | 2 |
| `test/language/arguments-object` | 5 |
| `test/built-ins/undefined` | 1 |
| `test/language/eval-code` | 4 |
| `test/language/function-code` | 7 |
| `test/language/destructuring` | 1 |

## Integrity

**FAILED**
- missing batches: [101, 124, 125, 131, 132, 145, 147, 148, 149, 150, 151, 152, 153, 154, 155, 156, 157, 158, 159, 160, 161, 162, 163, 164, 165, 166, 167, 168, 169, 170, 171, 172, 173, 174, 175, 176, 177, 178, 179, 180, 181, 182, 183, 184, 185, 186, 187, 188, 189, 190, 191, 192, 193, 194, 195, 196, 197, 198, 199, 200, 201, 202, 203, 204, 205, 206, 207, 208, 209, 210, 211, 212, 213, 214, 215, 216, 217, 218, 219, 220, 221, 222, 223, 224, 225, 226, 227, 228, 229, 230, 231, 232, 233, 234, 235, 236, 237, 238, 239, 240, 241, 242, 243, 244, 245, 246, 247, 248]
- 10 chunk checkpoint(s) missing (resume only those)

The complete failing list is `full_parallel_failures.json` (139 entries).
