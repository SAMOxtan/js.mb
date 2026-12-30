# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **106 / 249** in one workflow run
- Measured: **52603** cases; passed **52344**, failed **259** (99.51% measured-only)

## Accurate coverage (unmeasured = FAILED)

- Coverage: **58.55%** = 52344 passed / 89403 charter denominator
- Full-suite coverage: **52.87%** = 52344 passed / 99014 expanded executions (includes the two charter exclusions)
- Effective failures: **37059** = 259 engine/harness failures + 36800 unmeasured (integrity-truncated batches counted as failed)
- Incomplete-batch cases: **0** in **0** batches; total unmeasured (including missing batches): **36800**
- Measured-only pass rate (99.51%) is a diagnostic, NOT coverage.
- Charter denominator: **89403**; measured **52603** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **5039.0 s** → **10.4 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **0.8× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 17327 | 17361 | 34 |
| `built-ins` | 33565 | 33788 | 223 |
| `annexB` | 1364 | 1366 | 2 |
| `harness` | 88 | 88 | 0 |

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
| `THROW:Test262Error:runtime` | 223 |
| `THROW:ReferenceError:runtime` | 26 |
| `THROW:TypeError:runtime` | 9 |
| `THROW:Error:runtime` | 1 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/built-ins/TypedArray` | 32 |
| `test/language/expressions` | 23 |
| `test/language/statements` | 7 |
| `test/language/rest-parameters` | 1 |
| `test/built-ins/Temporal` | 22 |
| `test/built-ins/ShadowRealm` | 15 |
| `test/built-ins/TypedArrayConstructors` | 2 |
| `test/built-ins/Atomics` | 48 |
| `test/built-ins/Array` | 57 |
| `test/built-ins/Date` | 24 |
| `test/language/module-code` | 3 |
| `test/built-ins/Function` | 5 |
| `test/built-ins/AsyncGeneratorPrototype` | 3 |
| `test/built-ins/AsyncDisposableStack` | 1 |
| `test/built-ins/RegExp` | 14 |
| `test/annexB/built-ins` | 2 |

## Integrity

**FAILED**
- missing batches: [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 43, 63, 65, 66, 68, 69, 70, 71, 72, 74, 75, 76, 77, 78, 79, 80, 81, 82, 83, 84, 85, 86, 87, 88, 89, 90, 91, 92, 93, 94, 95, 96, 97, 98, 99, 100, 101, 102, 103, 104, 105, 106, 107, 108, 109, 110, 111, 112, 113, 114, 115, 116, 117, 118, 119, 120, 121, 122, 123, 124, 125, 126, 127, 128, 129, 130, 131, 132, 133, 134, 135, 136, 137, 138, 139, 140, 141, 142, 143, 144, 145, 146, 147, 148, 149, 150, 151, 152, 153, 154, 155, 156, 157, 158, 159, 160, 161, 162, 163, 164, 165, 166, 167, 168, 169, 170, 171, 172, 173, 174, 175, 176, 177, 178, 179, 180, 181, 182, 183, 184, 185, 186, 187]
- 2 chunk checkpoint(s) missing (resume only those)

The complete failing list is `full_parallel_failures.json` (259 entries).
