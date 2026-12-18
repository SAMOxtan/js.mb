# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **173 / 249** in one workflow run
- Measured: **38027** cases; passed **34013**, failed **4014** (89.44%)
- Charter denominator: **89403**; measured **38027** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **696.8 s** → **54.6 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **4.1× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 25913 | 28496 | 2583 |
| `built-ins` | 7959 | 9390 | 1431 |
| `harness` | 141 | 141 | 0 |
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
| `THROW:Test262Error:runtime` | 2895 |
| `THROW:TypeError:runtime` | 342 |
| `THROW:RangeError:runtime` | 81 |
| `THROW:SyntaxError:parse` | 205 |
| `THROW:ReferenceError:runtime` | 139 |
| `OK` | 5 |
| `THROW:Error:runtime` | 308 |
| `THROW:SyntaxError:resolution` | 18 |
| `THROW:SyntaxError:runtime` | 16 |
| `THROW:InternalError:runtime` | 4 |
| `THROW:TypeError:resolution` | 1 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 1184 |
| `test/built-ins/TypedArray` | 254 |
| `test/built-ins/Temporal` | 499 |
| `test/language/statements` | 852 |
| `test/language/module-code` | 135 |
| `test/built-ins/TypedArrayConstructors` | 147 |
| `test/built-ins/WeakMap` | 50 |
| `test/language/eval-code` | 78 |
| `test/language/import` | 130 |
| `test/language/global-code` | 31 |
| `test/language/types` | 12 |
| `test/built-ins/WeakSet` | 16 |
| `test/language/comments` | 1 |
| `test/built-ins/parseInt` | 6 |
| `test/built-ins/Uint8Array` | 38 |
| `test/language/literals` | 38 |
| `test/language/function-code` | 28 |
| `test/built-ins/global` | 2 |
| `test/built-ins/decodeURIComponent` | 6 |
| `test/language/computed-property-names` | 32 |
| `test/language/arguments-object` | 45 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/undefined` | 3 |
| `test/built-ins/ThrowTypeError` | 11 |
| `test/built-ins/parseFloat` | 8 |
| `test/language/destructuring` | 7 |
| `test/built-ins/encodeURI` | 4 |
| `test/built-ins/RegExp` | 82 |
| `test/language/statementList` | 5 |
| `test/built-ins/WeakRef` | 6 |
| `test/built-ins/Object` | 59 |
| `test/built-ins/Map` | 19 |
| `test/built-ins/Proxy` | 39 |
| `test/built-ins/Iterator` | 32 |
| `test/built-ins/Promise` | 29 |
| `test/built-ins/Set` | 16 |
| `test/built-ins/JSON` | 16 |
| `test/built-ins/ShadowRealm` | 12 |
| `test/built-ins/String` | 21 |
| `test/built-ins/Symbol` | 5 |

## Integrity

**FAILED**
- missing batches: [173, 174, 175, 176, 177, 178, 179, 180, 181, 182, 183, 184, 185, 186, 187, 188, 189, 190, 191, 192, 193, 194, 195, 196, 197, 198, 199, 200, 201, 202, 203, 204, 205, 206, 207, 208, 209, 210, 211, 212, 213, 214, 215, 216, 217, 218, 219, 220, 221, 222, 223, 224, 225, 226, 227, 228, 229, 230, 231, 232, 233, 234, 235, 236, 237, 238, 239, 240, 241, 242, 243, 244, 245, 246, 247, 248]

The complete failing list is `full_parallel_failures.json` (4014 entries).
