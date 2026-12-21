# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **249 / 249** in one workflow run
- Measured: **81138** cases; passed **76670**, failed **4468** (94.49%)
- Charter denominator: **89403**; measured **81138** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **28** batches / **8265** cases (OOM or truncated — never counted as passes)
- Wall clock: **8842.0 s** → **9.2 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **0.7× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 34752 | 36370 | 1618 |
| `built-ins` | 40604 | 43234 | 2630 |
| `annexB` | 1127 | 1345 | 218 |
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
| `THROW:Test262Error:runtime` | 3336 |
| `THROW:TypeError:runtime` | 409 |
| `THROW:SyntaxError:parse` | 204 |
| `THROW:ReferenceError:runtime` | 137 |
| `OK` | 5 |
| `THROW:Error:runtime` | 250 |
| `THROW:RangeError:runtime` | 47 |
| `THROW:SyntaxError:runtime` | 44 |
| `THROW:SyntaxError:resolution` | 23 |
| `THROW:InternalError:runtime` | 5 |
| `THROW:TypeError:resolution` | 6 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 538 |
| `test/language/module-code` | 175 |
| `test/built-ins/Temporal` | 458 |
| `test/built-ins/TypedArrayConstructors` | 41 |
| `test/language/import` | 145 |
| `test/language/global-code` | 26 |
| `test/language/statements` | 524 |
| `test/language/types` | 12 |
| `test/language/comments` | 8 |
| `test/built-ins/parseInt` | 11 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/built-ins/Uint8Array` | 18 |
| `test/language/literals` | 29 |
| `test/language/function-code` | 18 |
| `test/language/eval-code` | 64 |
| `test/built-ins/WeakSet` | 17 |
| `test/built-ins/WeakMap` | 22 |
| `test/built-ins/decodeURIComponent` | 4 |
| `test/language/arguments-object` | 41 |
| `test/language/computed-property-names` | 10 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/TypedArray` | 81 |
| `test/built-ins/undefined` | 3 |
| `test/built-ins/ThrowTypeError` | 3 |
| `test/built-ins/parseFloat` | 7 |
| `test/language/destructuring` | 4 |
| `test/built-ins/RegExp` | 252 |
| `test/built-ins/encodeURI` | 2 |
| `test/language/statementList` | 13 |
| `test/built-ins/WeakRef` | 9 |
| `test/built-ins/Proxy` | 95 |
| `test/built-ins/Object` | 144 |
| `test/built-ins/JSON` | 69 |
| `test/built-ins/Number` | 46 |
| `test/built-ins/ShadowRealm` | 43 |
| `test/built-ins/String` | 84 |
| `test/built-ins/Math` | 78 |
| `test/built-ins/SharedArrayBuffer` | 21 |
| `test/built-ins/Iterator` | 102 |
| `test/built-ins/Symbol` | 23 |

## Integrity

**FAILED**
- batch 1: no Total tests line (run did not finish)
- batch 5: no Total tests line (run did not finish)
- batch 9: no Total tests line (run did not finish)
- batch 25: no Total tests line (run did not finish)
- batch 41: no Total tests line (run did not finish)
- batch 91: no Total tests line (run did not finish)
- batch 102: no Total tests line (run did not finish)
- batch 117: no Total tests line (run did not finish)
- batch 125: no Total tests line (run did not finish)
- batch 131: no Total tests line (run did not finish)
- batch 132: no Total tests line (run did not finish)
- batch 134: no Total tests line (run did not finish)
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

The complete failing list is `full_parallel_failures.json` (4468 entries).
