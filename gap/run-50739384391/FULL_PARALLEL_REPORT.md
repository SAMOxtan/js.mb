# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **249 / 249** in one workflow run
- Measured: **81337** cases; passed **75701**, failed **5636** (93.07%)
- Charter denominator: **89403**; measured **81337** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **27** batches / **8066** cases (OOM or truncated — never counted as passes)
- Wall clock: **9588.5 s** → **8.5 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **0.6× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 34621 | 36534 | 1913 |
| `built-ins` | 39781 | 43268 | 3487 |
| `annexB` | 1111 | 1345 | 234 |
| `harness` | 188 | 190 | 2 |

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
| `THROW:Test262Error:runtime` | 4445 |
| `THROW:TypeError:runtime` | 379 |
| `THROW:SyntaxError:parse` | 207 |
| `THROW:ReferenceError:runtime` | 157 |
| `OK` | 5 |
| `THROW:Error:runtime` | 273 |
| `THROW:RangeError:runtime` | 51 |
| `THROW:SyntaxError:runtime` | 83 |
| `THROW:SyntaxError:resolution` | 24 |
| `THROW:InternalError:runtime` | 5 |
| `THROW:URIError:runtime` | 2 |
| `THROW:TypeError:resolution` | 5 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 681 |
| `test/built-ins/TypedArray` | 140 |
| `test/built-ins/Number` | 505 |
| `test/language/module-code` | 175 |
| `test/language/statements` | 625 |
| `test/built-ins/Temporal` | 472 |
| `test/built-ins/TypedArrayConstructors` | 62 |
| `test/language/import` | 148 |
| `test/language/global-code` | 28 |
| `test/language/types` | 12 |
| `test/language/comments` | 8 |
| `test/built-ins/parseInt` | 10 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/language/eval-code` | 78 |
| `test/built-ins/Uint8Array` | 34 |
| `test/language/literals` | 29 |
| `test/language/function-code` | 45 |
| `test/built-ins/WeakSet` | 18 |
| `test/built-ins/WeakMap` | 24 |
| `test/built-ins/decodeURIComponent` | 4 |
| `test/language/arguments-object` | 42 |
| `test/language/computed-property-names` | 14 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/undefined` | 3 |
| `test/built-ins/ThrowTypeError` | 3 |
| `test/built-ins/parseFloat` | 8 |
| `test/language/destructuring` | 4 |
| `test/built-ins/RegExp` | 267 |
| `test/built-ins/encodeURI` | 1 |
| `test/language/statementList` | 13 |
| `test/built-ins/WeakRef` | 9 |
| `test/built-ins/Proxy` | 96 |
| `test/built-ins/Object` | 220 |
| `test/built-ins/JSON` | 106 |
| `test/built-ins/Map` | 26 |
| `test/built-ins/ShadowRealm` | 44 |
| `test/built-ins/String` | 145 |
| `test/built-ins/Math` | 78 |
| `test/built-ins/SharedArrayBuffer` | 21 |
| `test/built-ins/Iterator` | 80 |

## Integrity

**FAILED**
- batch 1: no Total tests line (run did not finish)
- batch 5: no Total tests line (run did not finish)
- batch 9: no Total tests line (run did not finish)
- batch 16: no Total tests line (run did not finish)
- batch 83: no Total tests line (run did not finish)
- batch 91: no Total tests line (run did not finish)
- batch 97: no Total tests line (run did not finish)
- batch 117: no Total tests line (run did not finish)
- batch 124: no Total tests line (run did not finish)
- batch 125: no Total tests line (run did not finish)
- batch 132: no Total tests line (run did not finish)
- batch 139: no Total tests line (run did not finish)
- batch 143: no Total tests line (run did not finish)
- batch 153: no Total tests line (run did not finish)
- batch 154: no Total tests line (run did not finish)
- batch 155: no Total tests line (run did not finish)
- batch 156: no Total tests line (run did not finish)
- batch 157: no Total tests line (run did not finish)
- batch 160: no Total tests line (run did not finish)
- batch 161: no Total tests line (run did not finish)
- batch 166: run aborted: SIGTRAP, Fatal JavaScript out of memory, Active test at executable exit, signal:; no Total tests line (run did not finish)
- batch 167: run aborted: SIGTRAP, Fatal JavaScript out of memory, Active test at executable exit, signal:; no Total tests line (run did not finish)
- batch 181: no Total tests line (run did not finish)
- batch 182: no Total tests line (run did not finish)
- batch 183: no Total tests line (run did not finish)
- batch 184: no Total tests line (run did not finish)
- batch 215: no Total tests line (run did not finish)

The complete failing list is `full_parallel_failures.json` (5636 entries).
