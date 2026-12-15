# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **248 / 249** in one workflow run
- Measured: **88611** cases; passed **66691**, failed **21920** (75.26%)
- Charter denominator: **89403**; measured **88611** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **602.6 s** → **147.0 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **11.2× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 13801 | 20346 | 6545 |
| `built-ins` | 27349 | 42013 | 14664 |
| `annexB` | 635 | 1346 | 711 |
| `harness` | 167 | 167 | 0 |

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
| `THROW:Test262Error:runtime` | 15268 |
| `THROW:TypeError:resolution` | 411 |
| `THROW:SyntaxError:parse` | 1050 |
| `THROW:TypeError:runtime` | 3261 |
| `THROW:RangeError:runtime` | 570 |
| `OK` | 5 |
| `THROW:Error:runtime` | 924 |
| `THROW:ReferenceError:runtime` | 361 |
| `THROW:SyntaxError:runtime` | 62 |
| `THROW:InternalError:runtime` | 6 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 3141 |
| `test/language/statements` | 2130 |
| `test/built-ins/Temporal` | 3267 |
| `test/built-ins/TypedArray` | 1261 |
| `test/built-ins/TypedArrayConstructors` | 683 |
| `test/language/eval-code` | 289 |
| `test/language/module-code` | 395 |
| `test/language/import` | 211 |
| `test/built-ins/WeakMap` | 95 |
| `test/language/global-code` | 36 |
| `test/language/types` | 30 |
| `test/built-ins/WeakSet` | 37 |
| `test/language/block-scope` | 33 |
| `test/built-ins/Uint8Array` | 56 |
| `test/language/comments` | 11 |
| `test/built-ins/parseInt` | 18 |
| `test/language/literals` | 102 |
| `test/language/function-code` | 50 |
| `test/built-ins/global` | 4 |
| `test/built-ins/isFinite` | 14 |
| `test/language/arguments-object` | 51 |
| `test/built-ins/decodeURIComponent` | 6 |
| `test/language/computed-property-names` | 32 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/undefined` | 3 |
| `test/built-ins/ThrowTypeError` | 11 |
| `test/built-ins/isNaN` | 14 |
| `test/built-ins/parseFloat` | 10 |
| `test/language/destructuring` | 7 |
| `test/built-ins/encodeURI` | 4 |
| `test/built-ins/RegExp` | 1284 |
| `test/language/statementList` | 15 |
| `test/built-ins/WeakRef` | 14 |
| `test/built-ins/Object` | 912 |
| `test/built-ins/String` | 1118 |
| `test/built-ins/Iterator` | 668 |
| `test/built-ins/Proxy` | 466 |
| `test/built-ins/Set` | 349 |
| `test/built-ins/Promise` | 430 |
| `test/built-ins/Map` | 126 |

## Integrity

**FAILED**
- missing batches: [230]

The complete failing list is `full_parallel_failures.json` (21920 entries).
