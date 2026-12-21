# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **249 / 249** in one workflow run
- Measured: **82129** cases; passed **77741**, failed **4388** (94.66%)
- Charter denominator: **89403**; measured **82129** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **26** batches / **7274** cases (OOM or truncated — never counted as passes)
- Wall clock: **13388.1 s** → **6.1 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **0.5× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 35063 | 36696 | 1633 |
| `built-ins` | 41300 | 43865 | 2565 |
| `annexB` | 1188 | 1376 | 188 |
| `harness` | 190 | 192 | 2 |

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
| `THROW:Test262Error:runtime` | 3288 |
| `THROW:TypeError:runtime` | 367 |
| `THROW:SyntaxError:parse` | 209 |
| `THROW:ReferenceError:runtime` | 138 |
| `OK` | 5 |
| `THROW:Error:runtime` | 253 |
| `THROW:RangeError:runtime` | 49 |
| `THROW:SyntaxError:runtime` | 42 |
| `THROW:SyntaxError:resolution` | 25 |
| `THROW:InternalError:runtime` | 5 |
| `THROW:URIError:runtime` | 2 |
| `THROW:TypeError:resolution` | 5 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 541 |
| `test/language/module-code` | 179 |
| `test/built-ins/Temporal` | 474 |
| `test/built-ins/TypedArrayConstructors` | 38 |
| `test/language/import` | 147 |
| `test/language/global-code` | 29 |
| `test/language/statements` | 523 |
| `test/language/types` | 12 |
| `test/language/comments` | 8 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/built-ins/Uint8Array` | 14 |
| `test/language/literals` | 30 |
| `test/language/function-code` | 20 |
| `test/language/eval-code` | 66 |
| `test/built-ins/WeakSet` | 18 |
| `test/built-ins/WeakMap` | 23 |
| `test/built-ins/decodeURIComponent` | 2 |
| `test/language/arguments-object` | 41 |
| `test/language/computed-property-names` | 9 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/TypedArray` | 81 |
| `test/built-ins/ThrowTypeError` | 3 |
| `test/built-ins/undefined` | 2 |
| `test/language/destructuring` | 4 |
| `test/built-ins/RegExp` | 187 |
| `test/language/statementList` | 13 |
| `test/built-ins/WeakRef` | 9 |
| `test/built-ins/Proxy` | 98 |
| `test/built-ins/Object` | 146 |
| `test/built-ins/Number` | 41 |
| `test/built-ins/String` | 59 |
| `test/built-ins/Math` | 78 |
| `test/built-ins/ShadowRealm` | 40 |
| `test/built-ins/SharedArrayBuffer` | 21 |
| `test/built-ins/Iterator` | 83 |
| `test/built-ins/JSON` | 68 |
| `test/built-ins/Symbol` | 20 |
| `test/built-ins/Reflect` | 35 |
| `test/built-ins/SuppressedError` | 7 |
| `test/built-ins/Promise` | 87 |

## Integrity

**FAILED**
- batch 1: no Total tests line (run did not finish)
- batch 9: no Total tests line (run did not finish)
- batch 71: no Total tests line (run did not finish)
- batch 83: no Total tests line (run did not finish)
- batch 91: no Total tests line (run did not finish)
- batch 97: no Total tests line (run did not finish)
- batch 102: no Total tests line (run did not finish)
- batch 124: no Total tests line (run did not finish)
- batch 125: no Total tests line (run did not finish)
- batch 128: no Total tests line (run did not finish)
- batch 131: no Total tests line (run did not finish)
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

The complete failing list is `full_parallel_failures.json` (4388 entries).
