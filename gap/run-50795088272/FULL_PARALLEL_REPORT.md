# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **249 / 249** in one workflow run
- Measured: **79750** cases; passed **75284**, failed **4466** (94.40%)
- Charter denominator: **89403**; measured **79750** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **32** batches / **9653** cases (OOM or truncated — never counted as passes)
- Wall clock: **7949.4 s** → **10.0 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **0.8× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 34108 | 35711 | 1603 |
| `built-ins` | 39890 | 42536 | 2646 |
| `annexB` | 1101 | 1316 | 215 |
| `harness` | 185 | 187 | 2 |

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
| `THROW:Test262Error:runtime` | 3335 |
| `THROW:TypeError:runtime` | 407 |
| `THROW:SyntaxError:parse` | 204 |
| `THROW:ReferenceError:runtime` | 137 |
| `OK` | 5 |
| `THROW:Error:runtime` | 246 |
| `THROW:RangeError:runtime` | 52 |
| `THROW:SyntaxError:runtime` | 45 |
| `THROW:SyntaxError:resolution` | 22 |
| `THROW:InternalError:runtime` | 5 |
| `THROW:TypeError:resolution` | 6 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 529 |
| `test/language/module-code` | 172 |
| `test/built-ins/Temporal` | 458 |
| `test/built-ins/TypedArrayConstructors` | 38 |
| `test/language/import` | 143 |
| `test/language/global-code` | 28 |
| `test/language/statements` | 519 |
| `test/language/types` | 12 |
| `test/language/comments` | 8 |
| `test/built-ins/parseInt` | 9 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/built-ins/Uint8Array` | 18 |
| `test/language/literals` | 31 |
| `test/language/function-code` | 18 |
| `test/language/eval-code` | 64 |
| `test/built-ins/WeakSet` | 17 |
| `test/built-ins/WeakMap` | 23 |
| `test/built-ins/decodeURIComponent` | 4 |
| `test/language/arguments-object` | 42 |
| `test/language/computed-property-names` | 8 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/TypedArray` | 92 |
| `test/built-ins/ThrowTypeError` | 2 |
| `test/built-ins/undefined` | 1 |
| `test/built-ins/parseFloat` | 7 |
| `test/language/destructuring` | 5 |
| `test/built-ins/RegExp` | 260 |
| `test/built-ins/encodeURI` | 2 |
| `test/language/statementList` | 13 |
| `test/built-ins/WeakRef` | 9 |
| `test/built-ins/Proxy` | 96 |
| `test/built-ins/Object` | 143 |
| `test/built-ins/JSON` | 69 |
| `test/built-ins/Number` | 46 |
| `test/built-ins/ShadowRealm` | 42 |
| `test/built-ins/String` | 90 |
| `test/built-ins/Math` | 78 |
| `test/built-ins/SharedArrayBuffer` | 21 |
| `test/built-ins/Iterator` | 100 |
| `test/built-ins/Symbol` | 23 |

## Integrity

**FAILED**
- batch 1: no Total tests line (run did not finish)
- batch 9: no Total tests line (run did not finish)
- batch 15: no Total tests line (run did not finish)
- batch 16: no Total tests line (run did not finish)
- batch 25: no Total tests line (run did not finish)
- batch 71: no Total tests line (run did not finish)
- batch 75: no Total tests line (run did not finish)
- batch 83: no Total tests line (run did not finish)
- batch 97: no Total tests line (run did not finish)
- batch 102: no Total tests line (run did not finish)
- batch 125: no Total tests line (run did not finish)
- batch 128: no Total tests line (run did not finish)
- batch 131: no Total tests line (run did not finish)
- batch 132: no Total tests line (run did not finish)
- batch 133: no Total tests line (run did not finish)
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
- batch 203: no Total tests line (run did not finish)
- batch 215: no Total tests line (run did not finish)

The complete failing list is `full_parallel_failures.json` (4466 entries).
