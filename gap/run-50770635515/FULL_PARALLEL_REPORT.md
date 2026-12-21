# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **249 / 249** in one workflow run
- Measured: **81138** cases; passed **76290**, failed **4848** (94.02%)
- Charter denominator: **89403**; measured **81138** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **28** batches / **8265** cases (OOM or truncated — never counted as passes)
- Wall clock: **3348.1 s** → **24.2 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **1.8× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 34582 | 36369 | 1787 |
| `built-ins` | 40403 | 43235 | 2832 |
| `annexB` | 1118 | 1345 | 227 |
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
| `THROW:Test262Error:runtime` | 3624 |
| `THROW:TypeError:runtime` | 418 |
| `THROW:SyntaxError:parse` | 205 |
| `THROW:ReferenceError:runtime` | 160 |
| `OK` | 5 |
| `THROW:Error:runtime` | 266 |
| `THROW:RangeError:runtime` | 52 |
| `THROW:SyntaxError:runtime` | 83 |
| `THROW:SyntaxError:resolution` | 22 |
| `THROW:InternalError:runtime` | 5 |
| `THROW:TypeError:resolution` | 6 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/built-ins/TypedArray` | 127 |
| `test/language/expressions` | 600 |
| `test/language/module-code` | 177 |
| `test/language/statements` | 584 |
| `test/built-ins/Temporal` | 466 |
| `test/built-ins/TypedArrayConstructors` | 44 |
| `test/language/import` | 145 |
| `test/language/global-code` | 27 |
| `test/language/types` | 12 |
| `test/language/comments` | 8 |
| `test/built-ins/parseInt` | 11 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/language/eval-code` | 77 |
| `test/built-ins/Uint8Array` | 18 |
| `test/language/literals` | 30 |
| `test/language/function-code` | 43 |
| `test/built-ins/WeakSet` | 17 |
| `test/built-ins/WeakMap` | 23 |
| `test/built-ins/decodeURIComponent` | 4 |
| `test/language/arguments-object` | 42 |
| `test/language/computed-property-names` | 14 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/undefined` | 3 |
| `test/built-ins/ThrowTypeError` | 2 |
| `test/built-ins/parseFloat` | 8 |
| `test/language/destructuring` | 4 |
| `test/built-ins/RegExp` | 263 |
| `test/built-ins/encodeURI` | 2 |
| `test/language/statementList` | 13 |
| `test/built-ins/WeakRef` | 9 |
| `test/built-ins/Proxy` | 96 |
| `test/built-ins/Object` | 159 |
| `test/built-ins/JSON` | 70 |
| `test/built-ins/Number` | 46 |
| `test/built-ins/ShadowRealm` | 43 |
| `test/built-ins/String` | 141 |
| `test/built-ins/Math` | 78 |
| `test/built-ins/SharedArrayBuffer` | 21 |
| `test/built-ins/Iterator` | 80 |
| `test/built-ins/Symbol` | 23 |

## Integrity

**FAILED**
- batch 1: no Total tests line (run did not finish)
- batch 9: no Total tests line (run did not finish)
- batch 25: no Total tests line (run did not finish)
- batch 41: no Total tests line (run did not finish)
- batch 83: no Total tests line (run did not finish)
- batch 91: no Total tests line (run did not finish)
- batch 97: no Total tests line (run did not finish)
- batch 99: no Total tests line (run did not finish)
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

The complete failing list is `full_parallel_failures.json` (4848 entries).
