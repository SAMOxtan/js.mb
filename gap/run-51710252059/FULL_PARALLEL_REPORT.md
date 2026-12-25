# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **230 / 249** in one workflow run
- Measured: **72939** cases; passed **71741**, failed **1198** (98.36% measured-only)

## Accurate coverage (unmeasured = FAILED)

- Coverage: **80.24%** = 71741 passed / 89403 charter denominator
- Full-suite coverage: **72.46%** = 71741 passed / 99014 expanded executions (includes the two charter exclusions)
- Effective failures: **17662** = 1198 engine/harness failures + 16464 unmeasured (integrity-truncated batches counted as failed)
- Incomplete-batch cases: **0** in **0** batches; total unmeasured (including missing batches): **16464**
- Measured-only pass rate (98.36%) is a diagnostic, NOT coverage.
- Charter denominator: **89403**; measured **72939** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **6236.1 s** → **11.7 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **0.9× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 36691 | 37249 | 558 |
| `built-ins` | 34079 | 34700 | 621 |
| `annexB` | 779 | 796 | 17 |
| `harness` | 192 | 194 | 2 |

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
| `THROW:Test262Error:runtime` | 795 |
| `THROW:TypeError:runtime` | 112 |
| `THROW:Error:runtime` | 63 |
| `THROW:ReferenceError:runtime` | 19 |
| `THROW:SyntaxError:parse` | 155 |
| `THROW:RangeError:runtime` | 13 |
| `THROW:SyntaxError:resolution` | 27 |
| `THROW:InternalError:runtime` | 4 |
| `(no FAILED line)` | 2 |
| `THROW:SyntaxError:runtime` | 2 |
| `THROW:URIError:runtime` | 2 |
| `THROW:TypeError:resolution` | 4 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/built-ins/Temporal` | 125 |
| `test/language/import` | 58 |
| `test/built-ins/TypedArrayConstructors` | 10 |
| `test/language/expressions` | 192 |
| `test/language/module-code` | 120 |
| `test/language/statements` | 153 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/language/literals` | 7 |
| `test/built-ins/decodeURIComponent` | 2 |
| `test/language/arguments-object` | 5 |
| `test/built-ins/undefined` | 1 |
| `test/language/eval-code` | 6 |
| `test/language/function-code` | 9 |
| `test/language/destructuring` | 1 |
| `test/built-ins/TypedArray` | 4 |
| `test/built-ins/Number` | 4 |
| `test/built-ins/RegExp` | 96 |
| `test/built-ins/String` | 18 |
| `test/built-ins/Proxy` | 17 |
| `test/built-ins/ShadowRealm` | 37 |
| `test/built-ins/Symbol` | 5 |
| `test/built-ins/Math` | 12 |
| `test/built-ins/Iterator` | 45 |
| `test/language/directive-prologue` | 5 |
| `test/built-ins/SharedArrayBuffer` | 4 |
| `test/built-ins/NaN` | 1 |
| `test/language/export` | 1 |
| `test/built-ins/RegExpStringIteratorPrototype` | 11 |
| `test/built-ins/Promise` | 18 |
| `test/built-ins/Object` | 8 |
| `test/built-ins/Reflect` | 8 |
| `test/built-ins/decodeURI` | 2 |
| `test/built-ins/Atomics` | 103 |
| `test/built-ins/Function` | 24 |
| `test/annexB/built-ins` | 9 |
| `test/built-ins/ArrayBuffer` | 3 |
| `test/built-ins/AsyncGeneratorFunction` | 2 |
| `test/built-ins/GeneratorPrototype` | 7 |
| `test/built-ins/Infinity` | 1 |
| `test/built-ins/Array` | 20 |

## Integrity

**FAILED**
- missing batches: [222, 223, 228, 231, 233, 234, 236, 237, 238, 239, 240, 241, 242, 243, 244, 245, 246, 247, 248]
- 29 chunk checkpoint(s) missing (resume only those)

The complete failing list is `full_parallel_failures.json` (1198 entries).
