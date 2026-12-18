# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **81 / 249** in one workflow run
- Measured: **16119** cases; passed **14561**, failed **1558** (90.33%)
- Charter denominator: **89403**; measured **16119** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **438.5 s** → **36.8 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **2.8× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 12157 | 13316 | 1159 |
| `built-ins` | 2354 | 2753 | 399 |
| `harness` | 50 | 50 | 0 |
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
| `THROW:Test262Error:runtime` | 1163 |
| `THROW:TypeError:runtime` | 148 |
| `THROW:RangeError:runtime` | 15 |
| `THROW:SyntaxError:parse` | 45 |
| `THROW:ReferenceError:runtime` | 78 |
| `OK` | 4 |
| `THROW:Error:runtime` | 96 |
| `THROW:SyntaxError:resolution` | 3 |
| `THROW:SyntaxError:runtime` | 4 |
| `THROW:InternalError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 583 |
| `test/built-ins/TypedArray` | 91 |
| `test/built-ins/Temporal` | 162 |
| `test/language/statements` | 343 |
| `test/language/module-code` | 55 |
| `test/built-ins/TypedArrayConstructors` | 68 |
| `test/built-ins/WeakMap` | 16 |
| `test/language/eval-code` | 33 |
| `test/language/import` | 63 |
| `test/language/global-code` | 31 |
| `test/language/types` | 4 |
| `test/built-ins/WeakSet` | 10 |
| `test/language/comments` | 1 |
| `test/built-ins/parseInt` | 6 |
| `test/built-ins/Uint8Array` | 34 |
| `test/language/literals` | 12 |
| `test/language/function-code` | 10 |
| `test/built-ins/global` | 2 |
| `test/built-ins/decodeURIComponent` | 5 |
| `test/language/computed-property-names` | 12 |
| `test/language/arguments-object` | 10 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/undefined` | 3 |
| `test/built-ins/ThrowTypeError` | 2 |

## Integrity

**FAILED**
- missing batches: [80, 81, 82, 83, 84, 85, 86, 87, 88, 89, 90, 91, 92, 93, 94, 95, 96, 97, 98, 99, 100, 101, 102, 103, 104, 105, 107, 108, 109, 110, 111, 112, 113, 114, 115, 116, 117, 118, 119, 120, 121, 122, 123, 124, 125, 126, 127, 128, 129, 130, 131, 132, 133, 134, 135, 136, 137, 138, 139, 140, 141, 142, 143, 144, 145, 146, 147, 148, 149, 150, 151, 152, 153, 154, 155, 156, 157, 158, 159, 160, 161, 162, 163, 164, 165, 166, 167, 168, 169, 170, 171, 172, 173, 174, 175, 176, 177, 178, 179, 180, 181, 182, 183, 184, 185, 186, 187, 188, 189, 190, 191, 192, 193, 194, 195, 196, 197, 198, 199, 200, 201, 202, 203, 204, 205, 206, 207, 208, 209, 210, 211, 212, 213, 214, 215, 216, 217, 218, 219, 220, 221, 222, 223, 224, 225, 226, 227, 228, 229, 230, 231, 232, 233, 234, 235, 236, 237, 238, 239, 240, 241, 242, 243, 244, 245, 246, 247, 248]

The complete failing list is `full_parallel_failures.json` (1558 entries).
