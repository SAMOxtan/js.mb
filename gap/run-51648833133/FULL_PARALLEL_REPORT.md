# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **249 / 249** in one workflow run
- Measured: **88111** cases; passed **86402**, failed **1709** (98.06% measured-only)

## Accurate coverage (unmeasured = FAILED)

- Coverage: **96.64%** = 86402 passed / 89403 charter denominator
- Full-suite coverage: **87.26%** = 86402 passed / 99014 expanded executions (includes the two charter exclusions)
- Effective failures: **3001** = 1709 engine/harness failures + 1292 unmeasured (integrity-truncated batches counted as failed)
- Incomplete-batch cases: **0** in **0** batches; total unmeasured (including missing batches): **1292**
- Measured-only pass rate (98.06%) is a diagnostic, NOT coverage.
- Charter denominator: **89403**; measured **88111** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **7306.5 s** → **12.1 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **0.9× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 39673 | 40483 | 810 |
| `built-ins` | 45201 | 46052 | 851 |
| `annexB` | 1318 | 1364 | 46 |
| `harness` | 210 | 212 | 2 |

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
| `THROW:Test262Error:runtime` | 1180 |
| `THROW:TypeError:runtime` | 135 |
| `THROW:Error:runtime` | 148 |
| `THROW:ReferenceError:runtime` | 29 |
| `THROW:SyntaxError:parse` | 153 |
| `THROW:RangeError:runtime` | 21 |
| `THROW:SyntaxError:resolution` | 28 |
| `THROW:InternalError:runtime` | 4 |
| `(no FAILED line)` | 4 |
| `THROW:URIError:runtime` | 2 |
| `THROW:TypeError:resolution` | 4 |
| `THROW:SyntaxError:runtime` | 1 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/built-ins/Temporal` | 164 |
| `test/language/import` | 64 |
| `test/built-ins/TypedArrayConstructors` | 11 |
| `test/language/expressions` | 271 |
| `test/language/module-code` | 128 |
| `test/language/types` | 6 |
| `test/language/statements` | 252 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/language/literals` | 8 |
| `test/language/function-code` | 12 |
| `test/language/eval-code` | 18 |
| `test/language/global-code` | 12 |
| `test/built-ins/decodeURIComponent` | 2 |
| `test/language/arguments-object` | 28 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/undefined` | 1 |
| `test/built-ins/ThrowTypeError` | 3 |
| `test/language/destructuring` | 1 |
| `test/built-ins/TypedArray` | 4 |
| `test/built-ins/Number` | 4 |
| `test/built-ins/RegExp` | 114 |
| `test/built-ins/String` | 24 |
| `test/built-ins/Proxy` | 24 |
| `test/built-ins/ShadowRealm` | 39 |
| `test/built-ins/Symbol` | 6 |
| `test/built-ins/Math` | 12 |
| `test/language/directive-prologue` | 5 |
| `test/built-ins/SharedArrayBuffer` | 4 |
| `test/built-ins/NaN` | 1 |
| `test/language/export` | 1 |
| `test/built-ins/RegExpStringIteratorPrototype` | 11 |
| `test/built-ins/Promise` | 28 |
| `test/built-ins/Object` | 12 |
| `test/built-ins/Iterator` | 36 |
| `test/built-ins/Reflect` | 8 |
| `test/built-ins/decodeURI` | 2 |
| `test/built-ins/Atomics` | 180 |
| `test/built-ins/Function` | 38 |
| `test/annexB/built-ins` | 14 |
| `test/built-ins/ArrayBuffer` | 6 |

## Integrity

**FAILED**
- 25 chunk checkpoint(s) missing (resume only those)

The complete failing list is `full_parallel_failures.json` (1709 entries).
