# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **249 / 249** in one workflow run
- Measured: **84915** cases; passed **78718**, failed **6197** (92.70%)
- Charter denominator: **89403**; measured **84915** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **12** batches / **4488** cases (OOM or truncated — never counted as passes)
- Wall clock: **1054.4 s** → **80.5 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **6.1× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 36781 | 39004 | 2223 |
| `built-ins` | 40588 | 44330 | 3742 |
| `annexB` | 1146 | 1376 | 230 |
| `harness` | 203 | 205 | 2 |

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
| `THROW:Test262Error:runtime` | 4889 |
| `THROW:TypeError:runtime` | 393 |
| `THROW:SyntaxError:parse` | 225 |
| `THROW:ReferenceError:runtime` | 169 |
| `OK` | 7 |
| `THROW:Error:runtime` | 294 |
| `THROW:RangeError:runtime` | 94 |
| `THROW:SyntaxError:runtime` | 86 |
| `THROW:SyntaxError:resolution` | 26 |
| `THROW:InternalError:runtime` | 6 |
| `THROW:TypeError:resolution` | 6 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 897 |
| `test/built-ins/TypedArray` | 164 |
| `test/built-ins/Number` | 540 |
| `test/language/module-code` | 195 |
| `test/language/statements` | 671 |
| `test/built-ins/Temporal` | 552 |
| `test/built-ins/TypedArrayConstructors` | 74 |
| `test/language/import` | 159 |
| `test/language/global-code` | 30 |
| `test/language/types` | 14 |
| `test/language/comments` | 8 |
| `test/built-ins/parseInt` | 12 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/language/eval-code` | 81 |
| `test/built-ins/Uint8Array` | 43 |
| `test/language/literals` | 32 |
| `test/language/function-code` | 47 |
| `test/built-ins/WeakSet` | 24 |
| `test/built-ins/WeakMap` | 34 |
| `test/built-ins/decodeURIComponent` | 4 |
| `test/language/arguments-object` | 43 |
| `test/language/computed-property-names` | 16 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/undefined` | 3 |
| `test/built-ins/ThrowTypeError` | 3 |
| `test/built-ins/parseFloat` | 8 |
| `test/language/destructuring` | 5 |
| `test/built-ins/RegExp` | 270 |
| `test/language/statementList` | 14 |
| `test/built-ins/encodeURI` | 2 |
| `test/built-ins/WeakRef` | 9 |
| `test/built-ins/Proxy` | 99 |
| `test/built-ins/Object` | 230 |
| `test/built-ins/JSON` | 108 |
| `test/built-ins/Map` | 32 |
| `test/built-ins/Set` | 27 |
| `test/built-ins/ShadowRealm` | 44 |
| `test/built-ins/String` | 143 |
| `test/built-ins/Math` | 78 |
| `test/built-ins/SharedArrayBuffer` | 21 |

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
- batch 181: no Total tests line (run did not finish)
- batch 182: no Total tests line (run did not finish)
- batch 183: no Total tests line (run did not finish)
- batch 184: no Total tests line (run did not finish)

The complete failing list is `full_parallel_failures.json` (6197 entries).
