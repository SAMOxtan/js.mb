# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **249 / 249** in one workflow run
- Measured: **80740** cases; passed **75228**, failed **5512** (93.17%)
- Charter denominator: **89403**; measured **80740** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **30** batches / **8663** cases (OOM or truncated — never counted as passes)
- Wall clock: **10042.6 s** → **8.0 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **0.6× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 34154 | 36039 | 1885 |
| `built-ins` | 39772 | 43167 | 3395 |
| `annexB` | 1115 | 1345 | 230 |
| `harness` | 187 | 189 | 2 |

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
| `THROW:Test262Error:runtime` | 4325 |
| `THROW:TypeError:runtime` | 387 |
| `THROW:SyntaxError:parse` | 204 |
| `THROW:ReferenceError:runtime` | 157 |
| `OK` | 5 |
| `THROW:Error:runtime` | 268 |
| `THROW:RangeError:runtime` | 52 |
| `THROW:SyntaxError:runtime` | 80 |
| `THROW:SyntaxError:resolution` | 22 |
| `THROW:InternalError:runtime` | 5 |
| `THROW:URIError:runtime` | 2 |
| `THROW:TypeError:resolution` | 5 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 678 |
| `test/built-ins/TypedArray` | 135 |
| `test/built-ins/Number` | 497 |
| `test/language/module-code` | 174 |
| `test/language/statements` | 609 |
| `test/built-ins/Temporal` | 467 |
| `test/built-ins/TypedArrayConstructors` | 58 |
| `test/language/import` | 143 |
| `test/language/global-code` | 28 |
| `test/language/types` | 12 |
| `test/language/comments` | 8 |
| `test/built-ins/parseInt` | 10 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/language/eval-code` | 78 |
| `test/built-ins/Uint8Array` | 32 |
| `test/language/literals` | 31 |
| `test/language/function-code` | 42 |
| `test/built-ins/WeakSet` | 18 |
| `test/built-ins/WeakMap` | 24 |
| `test/built-ins/decodeURIComponent` | 4 |
| `test/language/arguments-object` | 41 |
| `test/language/computed-property-names` | 13 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/ThrowTypeError` | 2 |
| `test/built-ins/undefined` | 1 |
| `test/built-ins/parseFloat` | 8 |
| `test/language/destructuring` | 4 |
| `test/built-ins/RegExp` | 264 |
| `test/built-ins/encodeURI` | 2 |
| `test/language/statementList` | 13 |
| `test/built-ins/WeakRef` | 9 |
| `test/built-ins/Proxy` | 95 |
| `test/built-ins/Object` | 218 |
| `test/built-ins/JSON` | 71 |
| `test/built-ins/Map` | 26 |
| `test/built-ins/ShadowRealm` | 44 |
| `test/built-ins/String` | 143 |
| `test/built-ins/Math` | 78 |
| `test/built-ins/SharedArrayBuffer` | 21 |
| `test/built-ins/Iterator` | 80 |

## Integrity

**FAILED**
- batch 1: no Total tests line (run did not finish)
- batch 9: no Total tests line (run did not finish)
- batch 16: no Total tests line (run did not finish)
- batch 32: no Total tests line (run did not finish)
- batch 71: no Total tests line (run did not finish)
- batch 75: no Total tests line (run did not finish)
- batch 83: no Total tests line (run did not finish)
- batch 97: no Total tests line (run did not finish)
- batch 102: no Total tests line (run did not finish)
- batch 124: no Total tests line (run did not finish)
- batch 125: no Total tests line (run did not finish)
- batch 129: no Total tests line (run did not finish)
- batch 132: no Total tests line (run did not finish)
- batch 133: no Total tests line (run did not finish)
- batch 139: no Total tests line (run did not finish)
- batch 141: no Total tests line (run did not finish)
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

The complete failing list is `full_parallel_failures.json` (5512 entries).
