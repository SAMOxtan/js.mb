# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **232 / 249** in one workflow run
- Measured: **82492** cases; passed **80075**, failed **2417** (97.07% measured-only)

## Accurate coverage (unmeasured = FAILED)

- Coverage: **89.57%** = 80075 passed / 89403 charter denominator
- Full-suite coverage: **80.87%** = 80075 passed / 99014 expanded executions (includes the two charter exclusions)
- Effective failures: **9328** = 2417 engine/harness failures + 6911 unmeasured (integrity-truncated batches counted as failed)
- Incomplete-batch cases: **0** in **0** batches; total unmeasured (including missing batches): **6911**
- Measured-only pass rate (97.07%) is a diagnostic, NOT coverage.
- Charter denominator: **89403**; measured **82492** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **4817.8 s** → **17.1 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **1.3× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 35843 | 37084 | 1241 |
| `built-ins` | 42814 | 43861 | 1047 |
| `annexB` | 1227 | 1354 | 127 |
| `harness` | 191 | 193 | 2 |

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
| `THROW:Test262Error:runtime` | 1535 |
| `THROW:TypeError:runtime` | 238 |
| `THROW:SyntaxError:parse` | 203 |
| `THROW:ReferenceError:runtime` | 134 |
| `OK` | 7 |
| `THROW:Error:runtime` | 247 |
| `THROW:RangeError:runtime` | 15 |
| `THROW:SyntaxError:resolution` | 22 |
| `THROW:InternalError:runtime` | 4 |
| `THROW:TypeError:resolution` | 6 |
| `THROW:URIError:runtime` | 2 |
| `THROW:SyntaxError:runtime` | 4 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/built-ins/Temporal` | 208 |
| `test/language/import` | 142 |
| `test/language/module-code` | 178 |
| `test/built-ins/TypedArrayConstructors` | 29 |
| `test/language/expressions` | 324 |
| `test/language/global-code` | 25 |
| `test/language/statements` | 436 |
| `test/language/types` | 5 |
| `test/language/comments` | 6 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/language/literals` | 14 |
| `test/language/function-code` | 14 |
| `test/language/eval-code` | 54 |
| `test/built-ins/decodeURIComponent` | 2 |
| `test/language/arguments-object` | 30 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/undefined` | 1 |
| `test/built-ins/ThrowTypeError` | 2 |
| `test/language/destructuring` | 1 |
| `test/built-ins/RegExp` | 139 |
| `test/built-ins/TypedArray` | 4 |
| `test/built-ins/Proxy` | 40 |
| `test/built-ins/Number` | 3 |
| `test/built-ins/String` | 32 |
| `test/built-ins/ShadowRealm` | 41 |
| `test/built-ins/Iterator` | 72 |
| `test/built-ins/Object` | 25 |
| `test/built-ins/Math` | 9 |
| `test/built-ins/Symbol` | 6 |
| `test/language/directive-prologue` | 5 |
| `test/built-ins/SharedArrayBuffer` | 4 |
| `test/built-ins/Promise` | 36 |
| `test/built-ins/NaN` | 1 |
| `test/language/export` | 3 |
| `test/built-ins/RegExpStringIteratorPrototype` | 12 |
| `test/built-ins/Map` | 6 |
| `test/built-ins/decodeURI` | 2 |
| `test/built-ins/Atomics` | 179 |
| `test/annexB/language` | 111 |
| `test/annexB/built-ins` | 16 |

## Integrity

**FAILED**
- missing batches: [9, 84, 85, 86, 87, 88, 89, 90, 91, 92, 93, 94, 95, 96, 97, 98, 99]
- 27 chunk checkpoint(s) missing (resume only those)

The complete failing list is `full_parallel_failures.json` (2417 entries).
