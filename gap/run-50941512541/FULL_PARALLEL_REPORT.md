# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **249 / 249** in one workflow run
- Measured: **79745** cases; passed **76073**, failed **3672** (95.40%)
- Charter denominator: **89403**; measured **79745** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **35** batches / **9658** cases (OOM or truncated — never counted as passes)
- Wall clock: **3095.8 s** → **25.8 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **2.0× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 33719 | 35215 | 1496 |
| `built-ins` | 40988 | 43002 | 2014 |
| `annexB` | 1185 | 1345 | 160 |
| `harness` | 181 | 183 | 2 |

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
| `THROW:Test262Error:runtime` | 2689 |
| `THROW:TypeError:runtime` | 309 |
| `THROW:SyntaxError:parse` | 199 |
| `THROW:ReferenceError:runtime` | 129 |
| `OK` | 5 |
| `THROW:Error:runtime` | 247 |
| `THROW:RangeError:runtime` | 41 |
| `THROW:SyntaxError:resolution` | 20 |
| `THROW:InternalError:runtime` | 5 |
| `THROW:SyntaxError:runtime` | 20 |
| `THROW:TypeError:resolution` | 6 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/module-code` | 167 |
| `test/built-ins/Temporal` | 351 |
| `test/built-ins/TypedArrayConstructors` | 39 |
| `test/language/expressions` | 479 |
| `test/language/import` | 141 |
| `test/language/global-code` | 27 |
| `test/language/statements` | 481 |
| `test/language/types` | 12 |
| `test/language/comments` | 8 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/language/literals` | 28 |
| `test/language/function-code` | 15 |
| `test/language/eval-code` | 62 |
| `test/built-ins/WeakSet` | 18 |
| `test/built-ins/WeakMap` | 21 |
| `test/built-ins/decodeURIComponent` | 2 |
| `test/language/arguments-object` | 41 |
| `test/built-ins/Uint8Array` | 7 |
| `test/language/computed-property-names` | 6 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/TypedArray` | 70 |
| `test/built-ins/undefined` | 3 |
| `test/built-ins/ThrowTypeError` | 2 |
| `test/language/destructuring` | 5 |
| `test/built-ins/RegExp` | 166 |
| `test/language/statementList` | 13 |
| `test/built-ins/WeakRef` | 9 |
| `test/built-ins/Proxy` | 93 |
| `test/built-ins/Object` | 114 |
| `test/built-ins/String` | 85 |
| `test/built-ins/Number` | 9 |
| `test/built-ins/Math` | 78 |
| `test/built-ins/ShadowRealm` | 39 |
| `test/built-ins/SharedArrayBuffer` | 21 |
| `test/built-ins/Symbol` | 4 |
| `test/built-ins/Reflect` | 32 |
| `test/built-ins/SuppressedError` | 7 |
| `test/built-ins/Promise` | 72 |
| `test/language/directive-prologue` | 4 |
| `test/built-ins/NaN` | 2 |

## Integrity

**FAILED**
- batch 1: no Total tests line (run did not finish)
- batch 9: no Total tests line (run did not finish)
- batch 15: no Total tests line (run did not finish)
- batch 32: no Total tests line (run did not finish)
- batch 41: no Total tests line (run did not finish)
- batch 67: no Total tests line (run did not finish)
- batch 83: no Total tests line (run did not finish)
- batch 91: no Total tests line (run did not finish)
- batch 97: no Total tests line (run did not finish)
- batch 99: no Total tests line (run did not finish)
- batch 102: no Total tests line (run did not finish)
- batch 114: no Total tests line (run did not finish)
- batch 117: no Total tests line (run did not finish)
- batch 125: no Total tests line (run did not finish)
- batch 128: no Total tests line (run did not finish)
- batch 129: no Total tests line (run did not finish)
- batch 130: no Total tests line (run did not finish)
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
- batch 215: no Total tests line (run did not finish)

The complete failing list is `full_parallel_failures.json` (3672 entries).
