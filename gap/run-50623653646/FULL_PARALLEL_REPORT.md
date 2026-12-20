# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **249 / 249** in one workflow run
- Measured: **86911** cases; passed **80011**, failed **6900** (92.06%)
- Charter denominator: **89403**; measured **86911** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **8** batches / **2492** cases (OOM or truncated — never counted as passes)
- Wall clock: **1008.1 s** → **86.2 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **6.5× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 37181 | 39664 | 2483 |
| `built-ins` | 41482 | 45662 | 4180 |
| `annexB` | 1141 | 1376 | 235 |
| `harness` | 207 | 209 | 2 |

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
| `THROW:Test262Error:runtime` | 5508 |
| `THROW:TypeError:runtime` | 481 |
| `THROW:SyntaxError:parse` | 227 |
| `THROW:ReferenceError:runtime` | 146 |
| `OK` | 8 |
| `THROW:Error:runtime` | 312 |
| `THROW:RangeError:runtime` | 124 |
| `THROW:SyntaxError:runtime` | 52 |
| `THROW:SyntaxError:resolution` | 28 |
| `THROW:InternalError:runtime` | 6 |
| `THROW:TypeError:resolution` | 6 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 1051 |
| `test/built-ins/TypedArray` | 204 |
| `test/language/statements` | 765 |
| `test/language/module-code` | 195 |
| `test/built-ins/Temporal` | 899 |
| `test/built-ins/TypedArrayConstructors` | 94 |
| `test/built-ins/WeakMap` | 55 |
| `test/language/import` | 161 |
| `test/language/global-code` | 30 |
| `test/language/types` | 24 |
| `test/built-ins/WeakSet` | 36 |
| `test/language/comments` | 8 |
| `test/built-ins/parseInt` | 14 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/language/eval-code` | 77 |
| `test/built-ins/Uint8Array` | 46 |
| `test/language/literals` | 32 |
| `test/language/function-code` | 46 |
| `test/built-ins/global` | 4 |
| `test/built-ins/decodeURIComponent` | 4 |
| `test/language/computed-property-names` | 20 |
| `test/language/arguments-object` | 43 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/undefined` | 3 |
| `test/built-ins/ThrowTypeError` | 9 |
| `test/built-ins/parseFloat` | 8 |
| `test/language/destructuring` | 5 |
| `test/built-ins/RegExp` | 282 |
| `test/language/statementList` | 15 |
| `test/built-ins/encodeURI` | 2 |
| `test/built-ins/WeakRef` | 9 |
| `test/built-ins/Object` | 271 |
| `test/built-ins/Proxy` | 109 |
| `test/built-ins/JSON` | 113 |
| `test/built-ins/Map` | 34 |
| `test/built-ins/Set` | 28 |
| `test/built-ins/ShadowRealm` | 51 |
| `test/built-ins/String` | 174 |
| `test/built-ins/Math` | 92 |
| `test/built-ins/Number` | 70 |

## Integrity

**FAILED**
- batch 154: no Total tests line (run did not finish)
- batch 155: no Total tests line (run did not finish)
- batch 156: no Total tests line (run did not finish)
- batch 157: no Total tests line (run did not finish)
- batch 160: no Total tests line (run did not finish)
- batch 161: no Total tests line (run did not finish)
- batch 166: run aborted: SIGTRAP, Fatal JavaScript out of memory, Active test at executable exit, signal:; no Total tests line (run did not finish)
- batch 167: run aborted: SIGTRAP, Fatal JavaScript out of memory, Active test at executable exit, signal:; no Total tests line (run did not finish)

The complete failing list is `full_parallel_failures.json` (6900 entries).
