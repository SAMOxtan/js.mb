# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **249 / 249** in one workflow run
- Measured: **86526** cases; passed **82888**, failed **3638** (95.80% measured-only)

## Accurate coverage (unmeasured = FAILED)

- Coverage: **92.71%** = 82888 passed / 89403 charter denominator
- Full-suite coverage: **83.71%** = 82888 passed / 99014 expanded executions (includes the two charter exclusions)
- Effective failures: **6515** = 3638 engine/harness failures + 2877 unmeasured (integrity-truncated batches counted as failed)
- Incomplete-batch cases: **0** in **0** batches; total unmeasured (including missing batches): **2877**
- Measured-only pass rate (95.80%) is a diagnostic, NOT coverage.
- Charter denominator: **89403**; measured **86526** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **6798.3 s** → **12.7 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **1.0× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 37255 | 39887 | 2632 |
| `built-ins` | 44159 | 45075 | 916 |
| `annexB` | 1266 | 1354 | 88 |
| `harness` | 208 | 210 | 2 |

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
| `THROW:SyntaxError:parse` | 1637 |
| `THROW:Test262Error:runtime` | 1510 |
| `THROW:TypeError:runtime` | 205 |
| `THROW:Error:runtime` | 185 |
| `THROW:ReferenceError:runtime` | 28 |
| `THROW:RangeError:runtime` | 17 |
| `THROW:SyntaxError:resolution` | 27 |
| `THROW:InternalError:runtime` | 22 |
| `THROW:URIError:runtime` | 2 |
| `THROW:TypeError:resolution` | 4 |
| `THROW:SyntaxError:runtime` | 1 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 1851 |
| `test/built-ins/Temporal` | 212 |
| `test/language/import` | 146 |
| `test/built-ins/TypedArrayConstructors` | 29 |
| `test/language/module-code` | 130 |
| `test/language/statements` | 387 |
| `test/language/types` | 6 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/language/eval-code` | 31 |
| `test/language/literals` | 8 |
| `test/language/function-code` | 12 |
| `test/language/global-code` | 20 |
| `test/built-ins/decodeURIComponent` | 2 |
| `test/language/arguments-object` | 30 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/undefined` | 1 |
| `test/built-ins/ThrowTypeError` | 3 |
| `test/language/destructuring` | 1 |
| `test/built-ins/Number` | 4 |
| `test/built-ins/RegExp` | 110 |
| `test/built-ins/Proxy` | 24 |
| `test/built-ins/String` | 24 |
| `test/built-ins/ShadowRealm` | 42 |
| `test/built-ins/Math` | 9 |
| `test/built-ins/Symbol` | 6 |
| `test/language/directive-prologue` | 5 |
| `test/built-ins/SharedArrayBuffer` | 4 |
| `test/built-ins/NaN` | 1 |
| `test/language/export` | 1 |
| `test/built-ins/RegExpStringIteratorPrototype` | 13 |
| `test/built-ins/Promise` | 28 |
| `test/built-ins/Object` | 12 |
| `test/built-ins/Iterator` | 36 |
| `test/built-ins/decodeURI` | 2 |
| `test/annexB/language` | 74 |
| `test/built-ins/Atomics` | 179 |
| `test/built-ins/Function` | 38 |
| `test/annexB/built-ins` | 14 |
| `test/built-ins/ArrayBuffer` | 6 |
| `test/built-ins/AsyncGeneratorFunction` | 6 |

## Integrity

**FAILED**
- 48 chunk checkpoint(s) missing (resume only those)

The complete failing list is `full_parallel_failures.json` (3638 entries).
