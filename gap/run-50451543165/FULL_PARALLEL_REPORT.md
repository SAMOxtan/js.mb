# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **249 / 249** in one workflow run
- Measured: **89403** cases; passed **79224**, failed **10179** (88.61%)
- Charter denominator: **89403**; measured **89403** (COMPLETE)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **942.8 s** → **94.8 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **7.2× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 37603 | 40984 | 3381 |
| `built-ins` | 40303 | 46826 | 6523 |
| `annexB` | 1103 | 1376 | 273 |
| `harness` | 215 | 217 | 2 |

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
| `THROW:Test262Error:runtime` | 8207 |
| `THROW:TypeError:runtime` | 882 |
| `THROW:RangeError:runtime` | 135 |
| `THROW:SyntaxError:parse` | 235 |
| `THROW:ReferenceError:runtime` | 218 |
| `OK` | 8 |
| `THROW:Error:runtime` | 336 |
| `THROW:SyntaxError:runtime` | 112 |
| `THROW:SyntaxError:resolution` | 28 |
| `THROW:InternalError:runtime` | 10 |
| `THROW:TypeError:resolution` | 6 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 1562 |
| `test/built-ins/TypedArray` | 336 |
| `test/built-ins/Temporal` | 1848 |
| `test/language/statements` | 1076 |
| `test/language/module-code` | 228 |
| `test/built-ins/TypedArrayConstructors` | 196 |
| `test/built-ins/WeakMap` | 58 |
| `test/language/import` | 179 |
| `test/language/global-code` | 30 |
| `test/language/types` | 24 |
| `test/built-ins/WeakSet` | 36 |
| `test/language/comments` | 8 |
| `test/built-ins/parseInt` | 14 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/language/eval-code` | 81 |
| `test/built-ins/Uint8Array` | 46 |
| `test/language/literals` | 34 |
| `test/language/function-code` | 46 |
| `test/built-ins/global` | 4 |
| `test/built-ins/decodeURIComponent` | 6 |
| `test/language/computed-property-names` | 32 |
| `test/language/arguments-object` | 47 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/undefined` | 3 |
| `test/built-ins/ThrowTypeError` | 9 |
| `test/built-ins/parseFloat` | 8 |
| `test/language/destructuring` | 7 |
| `test/built-ins/encodeURI` | 4 |
| `test/built-ins/RegExp` | 422 |
| `test/language/statementList` | 15 |
| `test/built-ins/WeakRef` | 12 |
| `test/built-ins/Object` | 357 |
| `test/built-ins/Proxy` | 206 |
| `test/built-ins/Iterator` | 260 |
| `test/built-ins/Map` | 40 |
| `test/built-ins/JSON` | 126 |
| `test/built-ins/Promise` | 154 |
| `test/built-ins/Set` | 138 |
| `test/built-ins/ShadowRealm` | 58 |
| `test/built-ins/String` | 201 |

## Integrity

All 249 batch results present, SHA-consistent, no crash markers, harness smoke passed in every job, and every `moon test` failure is a `full-gap:` case.

The complete failing list is `full_parallel_failures.json` (10179 entries).
