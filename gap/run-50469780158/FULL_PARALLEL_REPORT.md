# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **249 / 249** in one workflow run
- Measured: **87819** cases; passed **78266**, failed **9553** (89.12%)
- Charter denominator: **89403**; measured **87819** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **2** batches / **1584** cases (OOM or truncated — never counted as passes)
- Wall clock: **934.7 s** → **94.0 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **7.1× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 37394 | 40656 | 3262 |
| `built-ins` | 39604 | 45632 | 6028 |
| `annexB` | 1055 | 1316 | 261 |
| `harness` | 213 | 215 | 2 |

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
| `THROW:Test262Error:runtime` | 7831 |
| `THROW:TypeError:runtime` | 646 |
| `THROW:RangeError:runtime` | 125 |
| `THROW:SyntaxError:parse` | 235 |
| `THROW:ReferenceError:runtime` | 219 |
| `OK` | 8 |
| `THROW:Error:runtime` | 334 |
| `THROW:SyntaxError:runtime` | 109 |
| `THROW:SyntaxError:resolution` | 28 |
| `THROW:InternalError:runtime` | 10 |
| `THROW:TypeError:resolution` | 6 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 1548 |
| `test/built-ins/TypedArray` | 336 |
| `test/built-ins/Temporal` | 1796 |
| `test/language/statements` | 1034 |
| `test/language/module-code` | 194 |
| `test/built-ins/TypedArrayConstructors` | 174 |
| `test/built-ins/WeakMap` | 57 |
| `test/language/import` | 162 |
| `test/language/global-code` | 30 |
| `test/language/types` | 23 |
| `test/built-ins/WeakSet` | 36 |
| `test/language/comments` | 8 |
| `test/built-ins/parseInt` | 14 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/language/eval-code` | 78 |
| `test/built-ins/Uint8Array` | 44 |
| `test/language/literals` | 34 |
| `test/language/function-code` | 46 |
| `test/built-ins/global` | 4 |
| `test/built-ins/decodeURIComponent` | 6 |
| `test/language/computed-property-names` | 24 |
| `test/language/arguments-object` | 47 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/undefined` | 3 |
| `test/built-ins/ThrowTypeError` | 9 |
| `test/built-ins/parseFloat` | 8 |
| `test/language/destructuring` | 7 |
| `test/built-ins/encodeURI` | 4 |
| `test/built-ins/RegExp` | 332 |
| `test/language/statementList` | 15 |
| `test/built-ins/WeakRef` | 12 |
| `test/built-ins/Object` | 321 |
| `test/built-ins/Proxy` | 161 |
| `test/built-ins/Iterator` | 256 |
| `test/built-ins/Map` | 40 |
| `test/built-ins/JSON` | 124 |
| `test/built-ins/Promise` | 141 |
| `test/built-ins/Set` | 103 |
| `test/built-ins/ShadowRealm` | 53 |
| `test/built-ins/String` | 196 |

## Integrity

**FAILED**
- batch 224: no Total tests line (run did not finish)
- batch 225: no Total tests line (run did not finish)

The complete failing list is `full_parallel_failures.json` (9553 entries).
