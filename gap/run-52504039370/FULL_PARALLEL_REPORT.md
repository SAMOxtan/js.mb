# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **217 / 249** in one workflow run
- Measured: **63614** cases; passed **63270**, failed **344** (99.46% measured-only)

## Accurate coverage (unmeasured = FAILED)

- Coverage: **70.77%** = 63270 passed / 89403 charter denominator
- Full-suite coverage: **63.90%** = 63270 passed / 99014 expanded executions (includes the two charter exclusions)
- Effective failures: **26133** = 344 engine/harness failures + 25789 unmeasured (integrity-truncated batches counted as failed)
- Incomplete-batch cases: **0** in **0** batches; total unmeasured (including missing batches): **25789**
- Measured-only pass rate (99.46%) is a diagnostic, NOT coverage.
- Charter denominator: **89403**; measured **63614** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **6058.9 s** → **10.5 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **0.8× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 34961 | 35192 | 231 |
| `built-ins` | 27653 | 27765 | 112 |
| `annexB` | 473 | 474 | 1 |
| `harness` | 183 | 183 | 0 |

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
| `THROW:Test262Error:runtime` | 305 |
| `THROW:InternalError:runtime` | 4 |
| `THROW:TypeError:runtime` | 2 |
| `THROW:SyntaxError:resolution` | 8 |
| `THROW:Error:runtime` | 18 |
| `THROW:SyntaxError:parse` | 2 |
| `THROW:ReferenceError:runtime` | 1 |
| `(no FAILED line)` | 2 |
| `THROW:SyntaxError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/statements` | 129 |
| `test/language/expressions` | 55 |
| `test/built-ins/decodeURIComponent` | 2 |
| `test/language/module-code` | 30 |
| `test/language/import` | 3 |
| `test/built-ins/TypedArrayConstructors` | 8 |
| `test/built-ins/Temporal` | 4 |
| `test/language/eval-code` | 4 |
| `test/language/function-code` | 7 |
| `test/language/literals` | 2 |
| `test/built-ins/TypedArray` | 4 |
| `test/built-ins/RegExp` | 11 |
| `test/language/export` | 1 |
| `test/built-ins/decodeURI` | 2 |
| `test/built-ins/ShadowRealm` | 2 |
| `test/built-ins/Atomics` | 71 |
| `test/built-ins/AsyncGeneratorPrototype` | 2 |
| `test/built-ins/Function` | 4 |
| `test/built-ins/AbstractModuleSource` | 2 |
| `test/annexB/built-ins` | 1 |

## Integrity

**FAILED**
- missing batches: [181, 184, 217, 218, 219, 222, 223, 224, 225, 226, 227, 228, 229, 230, 231, 232, 233, 234, 235, 236, 237, 238, 239, 240, 241, 242, 243, 244, 245, 246, 247, 248]
- 27 chunk checkpoint(s) missing (resume only those)

The complete failing list is `full_parallel_failures.json` (344 entries).
