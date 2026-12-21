# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **245 / 249** in one workflow run
- Measured: **80935** cases; passed **76245**, failed **4690** (94.21%)
- Charter denominator: **89403**; measured **80935** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **28** batches / **7672** cases (OOM or truncated — never counted as passes)
- Wall clock: **4458.7 s** → **18.2 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **1.4× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 34075 | 35708 | 1633 |
| `built-ins` | 40831 | 43661 | 2830 |
| `annexB` | 1151 | 1376 | 225 |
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
| `THROW:Test262Error:runtime` | 3508 |
| `THROW:TypeError:runtime` | 453 |
| `THROW:SyntaxError:parse` | 207 |
| `THROW:ReferenceError:runtime` | 135 |
| `OK` | 5 |
| `THROW:Error:runtime` | 245 |
| `THROW:RangeError:runtime` | 53 |
| `THROW:SyntaxError:runtime` | 50 |
| `THROW:SyntaxError:resolution` | 22 |
| `THROW:InternalError:runtime` | 5 |
| `THROW:URIError:runtime` | 2 |
| `THROW:TypeError:resolution` | 5 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 564 |
| `test/language/module-code` | 170 |
| `test/built-ins/Temporal` | 466 |
| `test/built-ins/TypedArrayConstructors` | 39 |
| `test/language/import` | 142 |
| `test/language/global-code` | 28 |
| `test/language/statements` | 515 |
| `test/language/types` | 12 |
| `test/language/comments` | 8 |
| `test/built-ins/parseInt` | 10 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/language/eval-code` | 65 |
| `test/built-ins/Uint8Array` | 16 |
| `test/language/literals` | 28 |
| `test/language/function-code` | 19 |
| `test/built-ins/WeakSet` | 16 |
| `test/built-ins/WeakMap` | 21 |
| `test/built-ins/decodeURIComponent` | 3 |
| `test/language/arguments-object` | 41 |
| `test/language/computed-property-names` | 12 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/TypedArray` | 92 |
| `test/built-ins/ThrowTypeError` | 3 |
| `test/built-ins/undefined` | 2 |
| `test/built-ins/parseFloat` | 7 |
| `test/language/destructuring` | 5 |
| `test/built-ins/RegExp` | 267 |
| `test/built-ins/encodeURI` | 2 |
| `test/language/statementList` | 13 |
| `test/built-ins/WeakRef` | 9 |
| `test/built-ins/Proxy` | 98 |
| `test/built-ins/Object` | 160 |
| `test/built-ins/JSON` | 72 |
| `test/built-ins/Number` | 46 |
| `test/built-ins/ShadowRealm` | 44 |
| `test/built-ins/String` | 138 |
| `test/built-ins/Math` | 78 |
| `test/built-ins/SharedArrayBuffer` | 21 |
| `test/built-ins/Iterator` | 106 |
| `test/built-ins/Symbol` | 24 |

## Integrity

**FAILED**
- missing batches: [56, 71, 79, 83]
- batch 1: no Total tests line (run did not finish)
- batch 9: no Total tests line (run did not finish)
- batch 15: no Total tests line (run did not finish)
- batch 25: no Total tests line (run did not finish)
- batch 67: no Total tests line (run did not finish)
- batch 68: no Total tests line (run did not finish)
- batch 97: no Total tests line (run did not finish)
- batch 102: no Total tests line (run did not finish)
- batch 124: no Total tests line (run did not finish)
- batch 125: no Total tests line (run did not finish)
- batch 129: no Total tests line (run did not finish)
- batch 131: no Total tests line (run did not finish)
- batch 132: no Total tests line (run did not finish)
- batch 134: no Total tests line (run did not finish)
- batch 139: no Total tests line (run did not finish)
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

The complete failing list is `full_parallel_failures.json` (4690 entries).
