# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **166 / 249** in one workflow run
- Measured: **37211** cases; passed **35247**, failed **1964** (94.72% measured-only)

## Accurate coverage (unmeasured = FAILED)

- Coverage: **39.42%** = 35247 passed / 89403 charter denominator
- Full-suite coverage: **35.60%** = 35247 passed / 99014 expanded executions (includes the two charter exclusions)
- Effective failures: **54156** = 1964 engine/harness failures + 52192 unmeasured (integrity-truncated batches counted as failed)
- Incomplete-batch cases: **0** in **0** batches; total unmeasured (including missing batches): **52192**
- Measured-only pass rate (94.72%) is a diagnostic, NOT coverage.
- Charter denominator: **89403**; measured **37211** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **3887.5 s** → **9.6 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **0.7× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 25502 | 27341 | 1839 |
| `built-ins` | 9613 | 9736 | 123 |
| `harness` | 132 | 134 | 2 |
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
| `THROW:SyntaxError:parse` | 1094 |
| `THROW:Test262Error:runtime` | 570 |
| `THROW:TypeError:runtime` | 111 |
| `THROW:Error:runtime` | 130 |
| `THROW:ReferenceError:runtime` | 16 |
| `THROW:RangeError:runtime` | 3 |
| `THROW:SyntaxError:resolution` | 18 |
| `THROW:InternalError:runtime` | 20 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 1263 |
| `test/built-ins/Temporal` | 45 |
| `test/language/import` | 110 |
| `test/built-ins/TypedArrayConstructors` | 26 |
| `test/language/module-code` | 94 |
| `test/language/statements` | 262 |
| `test/language/types` | 4 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/language/eval-code` | 33 |
| `test/language/literals` | 4 |
| `test/language/function-code` | 12 |
| `test/language/global-code` | 23 |
| `test/built-ins/decodeURIComponent` | 2 |
| `test/language/arguments-object` | 28 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/undefined` | 1 |
| `test/built-ins/ThrowTypeError` | 3 |
| `test/language/destructuring` | 1 |
| `test/built-ins/RegExp` | 23 |
| `test/built-ins/Proxy` | 4 |
| `test/built-ins/Number` | 1 |
| `test/built-ins/String` | 4 |
| `test/built-ins/ShadowRealm` | 8 |
| `test/built-ins/Math` | 1 |
| `test/built-ins/Symbol` | 1 |
| `test/built-ins/SharedArrayBuffer` | 2 |
| `test/language/directive-prologue` | 2 |
| `test/built-ins/NaN` | 1 |
| `test/language/export` | 1 |
| `test/built-ins/RegExpStringIteratorPrototype` | 1 |

## Integrity

**FAILED**
- missing batches: [124, 125, 152, 153, 154, 155, 156, 157, 160, 161, 166, 167, 178, 179, 180, 181, 182, 183, 184, 185, 186, 187, 188, 189, 190, 191, 192, 193, 194, 195, 196, 197, 198, 199, 200, 201, 202, 203, 204, 205, 206, 207, 208, 209, 210, 211, 212, 213, 214, 215, 216, 217, 218, 219, 220, 221, 222, 223, 224, 225, 226, 227, 228, 229, 230, 231, 232, 233, 234, 235, 236, 237, 238, 239, 240, 241, 242, 243, 244, 245, 246, 247, 248]
- 23 chunk checkpoint(s) missing (resume only those)

The complete failing list is `full_parallel_failures.json` (1964 entries).
