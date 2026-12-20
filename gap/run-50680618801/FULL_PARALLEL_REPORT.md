# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **248 / 249** in one workflow run
- Measured: **84124** cases; passed **71429**, failed **12695** (84.91%)
- Charter denominator: **89403**; measured **84124** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **12** batches / **4488** cases (OOM or truncated — never counted as passes)
- Wall clock: **1042.9 s** → **80.7 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **6.1× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 30071 | 38840 | 8769 |
| `built-ins` | 40031 | 43733 | 3702 |
| `annexB` | 1125 | 1347 | 222 |
| `harness` | 202 | 204 | 2 |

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
| `THROW:TypeError:runtime` | 6948 |
| `THROW:Test262Error:runtime` | 4832 |
| `THROW:SyntaxError:parse` | 224 |
| `THROW:ReferenceError:runtime` | 167 |
| `OK` | 7 |
| `THROW:Error:runtime` | 290 |
| `THROW:RangeError:runtime` | 101 |
| `THROW:SyntaxError:runtime` | 86 |
| `THROW:SyntaxError:resolution` | 26 |
| `THROW:InternalError:runtime` | 6 |
| `THROW:TypeError:resolution` | 6 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 4775 |
| `test/language/statements` | 3217 |
| `test/built-ins/TypedArray` | 164 |
| `test/built-ins/Number` | 538 |
| `test/language/module-code` | 194 |
| `test/built-ins/Temporal` | 560 |
| `test/built-ins/TypedArrayConstructors` | 74 |
| `test/language/arguments-object` | 169 |
| `test/language/import` | 158 |
| `test/language/global-code` | 30 |
| `test/language/types` | 14 |
| `test/language/comments` | 8 |
| `test/built-ins/parseInt` | 12 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/language/eval-code` | 81 |
| `test/built-ins/Uint8Array` | 43 |
| `test/language/literals` | 32 |
| `test/language/function-code` | 46 |
| `test/built-ins/WeakSet` | 23 |
| `test/built-ins/WeakMap` | 34 |
| `test/built-ins/decodeURIComponent` | 4 |
| `test/language/computed-property-names` | 16 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/undefined` | 3 |
| `test/built-ins/ThrowTypeError` | 3 |
| `test/built-ins/parseFloat` | 8 |
| `test/language/destructuring` | 5 |
| `test/built-ins/RegExp` | 264 |
| `test/language/statementList` | 13 |
| `test/built-ins/encodeURI` | 2 |
| `test/built-ins/WeakRef` | 9 |
| `test/built-ins/Proxy` | 99 |
| `test/built-ins/Object` | 229 |
| `test/built-ins/JSON` | 105 |
| `test/built-ins/Map` | 32 |
| `test/built-ins/Set` | 27 |
| `test/built-ins/ShadowRealm` | 43 |
| `test/built-ins/String` | 141 |
| `test/built-ins/Math` | 77 |
| `test/built-ins/SharedArrayBuffer` | 20 |

## Integrity

**FAILED**
- missing batches: [206]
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

The complete failing list is `full_parallel_failures.json` (12695 entries).
