# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **113 / 249** in one workflow run
- Measured: **22446** cases; passed **22134**, failed **312** (98.61% measured-only)

## Accurate coverage (unmeasured = FAILED)

- Coverage: **24.76%** = 22134 passed / 89403 charter denominator
- Full-suite coverage: **22.35%** = 22134 passed / 99014 expanded executions (includes the two charter exclusions)
- Effective failures: **67269** = 312 engine/harness failures + 66957 unmeasured (integrity-truncated batches counted as failed)
- Incomplete-batch cases: **0** in **0** batches; total unmeasured (including missing batches): **66957**
- Measured-only pass rate (98.61%) is a diagnostic, NOT coverage.
- Charter denominator: **89403**; measured **22446** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **2692.1 s** → **8.3 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **0.6× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 18284 | 18563 | 279 |
| `built-ins` | 3771 | 3802 | 31 |
| `harness` | 79 | 81 | 2 |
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
| `THROW:Test262Error:runtime` | 190 |
| `THROW:TypeError:runtime` | 28 |
| `THROW:Error:runtime` | 3 |
| `THROW:ReferenceError:runtime` | 7 |
| `THROW:SyntaxError:parse` | 72 |
| `THROW:RangeError:runtime` | 1 |
| `THROW:SyntaxError:resolution` | 9 |
| `THROW:InternalError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/built-ins/Temporal` | 19 |
| `test/language/import` | 30 |
| `test/built-ins/TypedArrayConstructors` | 6 |
| `test/language/expressions` | 104 |
| `test/language/module-code` | 49 |
| `test/language/statements` | 76 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/language/literals` | 2 |
| `test/language/eval-code` | 5 |
| `test/language/global-code` | 8 |
| `test/built-ins/decodeURIComponent` | 2 |
| `test/language/rest-parameters` | 2 |
| `test/language/arguments-object` | 3 |
| `test/built-ins/undefined` | 1 |
| `test/built-ins/ThrowTypeError` | 3 |

## Integrity

**FAILED**
- missing batches: [97, 101, 109, 116, 117, 118, 119, 120, 121, 122, 123, 124, 125, 126, 127, 128, 129, 130, 131, 132, 133, 134, 135, 136, 137, 138, 139, 140, 141, 142, 143, 144, 145, 146, 147, 148, 149, 150, 151, 152, 153, 154, 155, 156, 157, 158, 159, 160, 161, 162, 163, 164, 165, 166, 167, 168, 169, 170, 171, 172, 173, 174, 175, 176, 177, 178, 179, 180, 181, 182, 183, 184, 185, 186, 187, 188, 189, 190, 191, 192, 193, 194, 195, 196, 197, 198, 199, 200, 201, 202, 203, 204, 205, 206, 207, 208, 209, 210, 211, 212, 213, 214, 215, 216, 217, 218, 219, 220, 221, 222, 223, 224, 225, 226, 227, 228, 229, 230, 231, 232, 233, 234, 235, 236, 237, 238, 239, 240, 241, 242, 243, 244, 245, 246, 247, 248]
- 3 chunk checkpoint(s) missing (resume only those)

The complete failing list is `full_parallel_failures.json` (312 entries).
