# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **204 / 249** in one workflow run
- Measured: **53772** cases; passed **47718**, failed **6054** (88.74%)
- Charter denominator: **89403**; measured **53772** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **492.6 s** → **109.2 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **8.3× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 30617 | 33604 | 2987 |
| `built-ins` | 16911 | 19967 | 3056 |
| `annexB` | 18 | 29 | 11 |
| `harness` | 172 | 172 | 0 |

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
| `THROW:Test262Error:runtime` | 4376 |
| `THROW:TypeError:runtime` | 628 |
| `THROW:RangeError:runtime` | 218 |
| `THROW:SyntaxError:parse` | 186 |
| `THROW:ReferenceError:runtime` | 156 |
| `OK` | 8 |
| `THROW:Error:runtime` | 397 |
| `THROW:SyntaxError:resolution` | 24 |
| `THROW:SyntaxError:runtime` | 49 |
| `THROW:InternalError:runtime` | 8 |
| `THROW:TypeError:resolution` | 2 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 1359 |
| `test/built-ins/TypedArray` | 309 |
| `test/built-ins/Temporal` | 1139 |
| `test/language/statements` | 1016 |
| `test/language/module-code` | 155 |
| `test/built-ins/TypedArrayConstructors` | 168 |
| `test/built-ins/WeakMap` | 52 |
| `test/language/eval-code` | 85 |
| `test/language/import` | 142 |
| `test/language/global-code` | 31 |
| `test/language/types` | 15 |
| `test/built-ins/WeakSet` | 20 |
| `test/language/comments` | 1 |
| `test/built-ins/parseInt` | 6 |
| `test/built-ins/Uint8Array` | 38 |
| `test/language/literals` | 38 |
| `test/language/function-code` | 35 |
| `test/built-ins/global` | 2 |
| `test/built-ins/decodeURIComponent` | 6 |
| `test/language/computed-property-names` | 32 |
| `test/language/arguments-object` | 47 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/undefined` | 3 |
| `test/built-ins/ThrowTypeError` | 11 |
| `test/built-ins/parseFloat` | 8 |
| `test/language/destructuring` | 7 |
| `test/built-ins/encodeURI` | 4 |
| `test/built-ins/RegExp` | 203 |
| `test/language/statementList` | 12 |
| `test/built-ins/WeakRef` | 14 |
| `test/built-ins/Object` | 162 |
| `test/built-ins/Map` | 49 |
| `test/built-ins/Proxy` | 118 |
| `test/built-ins/Iterator` | 131 |
| `test/built-ins/Set` | 72 |
| `test/built-ins/JSON` | 54 |
| `test/built-ins/Promise` | 91 |
| `test/built-ins/ShadowRealm` | 37 |
| `test/built-ins/String` | 79 |
| `test/built-ins/Symbol` | 24 |

## Integrity

**FAILED**
- missing batches: [203, 205, 206, 207, 208, 209, 210, 211, 212, 213, 214, 215, 216, 217, 218, 219, 220, 221, 222, 223, 224, 225, 226, 227, 228, 229, 230, 231, 232, 233, 234, 235, 236, 237, 238, 239, 240, 241, 242, 243, 244, 245, 246, 247, 248]

The complete failing list is `full_parallel_failures.json` (6054 entries).
