# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **84 / 249** in one workflow run
- Measured: **16529** cases; passed **16475**, failed **54** (99.67% measured-only)

## Accurate coverage (unmeasured = FAILED)

- Coverage: **18.43%** = 16475 passed / 89403 charter denominator
- Full-suite coverage: **16.64%** = 16475 passed / 99014 expanded executions (includes the two charter exclusions)
- Effective failures: **72928** = 54 engine/harness failures + 72874 unmeasured (integrity-truncated batches counted as failed)
- Incomplete-batch cases: **0** in **0** batches; total unmeasured (including missing batches): **72874**
- Measured-only pass rate (99.67%) is a diagnostic, NOT coverage.
- Charter denominator: **89403**; measured **16529** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **4956.3 s** → **3.3 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **0.3× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 13617 | 13656 | 39 |
| `built-ins` | 2808 | 2821 | 13 |
| `harness` | 50 | 52 | 2 |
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
| `THROW:Test262Error:runtime` | 33 |
| `THROW:Error:runtime` | 7 |
| `THROW:TypeError:runtime` | 5 |
| `THROW:RangeError:runtime` | 1 |
| `THROW:ReferenceError:runtime` | 1 |
| `THROW:SyntaxError:parse` | 4 |
| `THROW:InternalError:runtime` | 2 |
| `THROW:SyntaxError:resolution` | 1 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/built-ins/Temporal` | 6 |
| `test/language/module-code` | 2 |
| `test/language/expressions` | 22 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/language/statements` | 8 |
| `test/language/literals` | 2 |
| `test/built-ins/TypedArrayConstructors` | 4 |
| `test/built-ins/decodeURIComponent` | 2 |
| `test/language/import` | 3 |
| `test/language/arguments-object` | 2 |
| `test/built-ins/undefined` | 1 |

## Integrity

**FAILED**
- missing batches: [84, 85, 86, 87, 88, 89, 90, 91, 92, 93, 94, 95, 96, 97, 98, 99, 100, 101, 102, 103, 104, 105, 106, 107, 108, 109, 110, 111, 112, 113, 114, 115, 116, 117, 118, 119, 120, 121, 122, 123, 124, 125, 126, 127, 128, 129, 130, 131, 132, 133, 134, 135, 136, 137, 138, 139, 140, 141, 142, 143, 144, 145, 146, 147, 148, 149, 150, 151, 152, 153, 154, 155, 156, 157, 158, 159, 160, 161, 162, 163, 164, 165, 166, 167, 168, 169, 170, 171, 172, 173, 174, 175, 176, 177, 178, 179, 180, 181, 182, 183, 184, 185, 186, 187, 188, 189, 190, 191, 192, 193, 194, 195, 196, 197, 198, 199, 200, 201, 202, 203, 204, 205, 206, 207, 208, 209, 210, 211, 212, 213, 214, 215, 216, 217, 218, 219, 220, 221, 222, 223, 224, 225, 226, 227, 228, 229, 230, 231, 232, 233, 234, 235, 236, 237, 238, 239, 240, 241, 242, 243, 244, 245, 246, 247, 248]
- 9 chunk checkpoint(s) missing (resume only those)

The complete failing list is `full_parallel_failures.json` (54 entries).
