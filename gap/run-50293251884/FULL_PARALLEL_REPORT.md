# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **248 / 249** in one workflow run
- Measured: **88412** cases; passed **76952**, failed **11460** (87.04%)
- Charter denominator: **89403**; measured **88412** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **1** batches / **792** cases (OOM or truncated — never counted as passes)
- Wall clock: **915.8 s** → **96.5 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **7.3× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 36888 | 40655 | 3767 |
| `built-ins` | 38918 | 46195 | 7277 |
| `annexB` | 930 | 1346 | 416 |
| `harness` | 216 | 216 | 0 |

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
| `THROW:Test262Error:runtime` | 8094 |
| `THROW:TypeError:runtime` | 1356 |
| `THROW:RangeError:runtime` | 391 |
| `THROW:SyntaxError:parse` | 605 |
| `THROW:ReferenceError:runtime` | 399 |
| `OK` | 8 |
| `THROW:Error:runtime` | 431 |
| `THROW:SyntaxError:resolution` | 44 |
| `THROW:SyntaxError:runtime` | 116 |
| `THROW:InternalError:runtime` | 10 |
| `THROW:TypeError:resolution` | 4 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 1699 |
| `test/built-ins/TypedArray` | 363 |
| `test/built-ins/Temporal` | 2106 |
| `test/language/statements` | 1253 |
| `test/language/module-code` | 248 |
| `test/built-ins/TypedArrayConstructors` | 194 |
| `test/built-ins/WeakMap` | 57 |
| `test/language/eval-code` | 94 |
| `test/language/import` | 205 |
| `test/language/global-code` | 33 |
| `test/language/types` | 24 |
| `test/built-ins/WeakSet` | 36 |
| `test/language/comments` | 8 |
| `test/built-ins/parseInt` | 14 |
| `test/built-ins/Uint8Array` | 45 |
| `test/language/literals` | 41 |
| `test/language/function-code` | 46 |
| `test/built-ins/global` | 4 |
| `test/built-ins/decodeURIComponent` | 6 |
| `test/language/computed-property-names` | 32 |
| `test/language/arguments-object` | 48 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/undefined` | 3 |
| `test/built-ins/ThrowTypeError` | 11 |
| `test/built-ins/parseFloat` | 8 |
| `test/language/destructuring` | 7 |
| `test/built-ins/encodeURI` | 4 |
| `test/built-ins/RegExp` | 499 |
| `test/language/statementList` | 15 |
| `test/built-ins/WeakRef` | 14 |
| `test/built-ins/Object` | 351 |
| `test/built-ins/Map` | 82 |
| `test/built-ins/Proxy` | 205 |
| `test/built-ins/Iterator` | 259 |
| `test/built-ins/Promise` | 190 |
| `test/built-ins/Set` | 156 |
| `test/built-ins/JSON` | 125 |
| `test/built-ins/ShadowRealm` | 126 |
| `test/built-ins/String` | 213 |
| `test/built-ins/Symbol` | 66 |

## Integrity

**FAILED**
- missing batches: [56]
- batch 224: no Total tests line (run did not finish)

The complete failing list is `full_parallel_failures.json` (11460 entries).
