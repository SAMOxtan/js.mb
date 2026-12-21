# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **249 / 249** in one workflow run
- Measured: **81532** cases; passed **77164**, failed **4368** (94.64%)
- Charter denominator: **89403**; measured **81532** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **29** batches / **7871** cases (OOM or truncated — never counted as passes)
- Wall clock: **14263.6 s** → **5.7 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **0.4× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 34591 | 36203 | 1612 |
| `built-ins` | 41200 | 43763 | 2563 |
| `annexB` | 1185 | 1376 | 191 |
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
| `THROW:Test262Error:runtime` | 3275 |
| `THROW:TypeError:runtime` | 361 |
| `THROW:SyntaxError:parse` | 209 |
| `THROW:ReferenceError:runtime` | 140 |
| `OK` | 5 |
| `THROW:Error:runtime` | 252 |
| `THROW:RangeError:runtime` | 49 |
| `THROW:SyntaxError:runtime` | 42 |
| `THROW:SyntaxError:resolution` | 22 |
| `THROW:InternalError:runtime` | 5 |
| `THROW:TypeError:resolution` | 6 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 537 |
| `test/language/module-code` | 174 |
| `test/built-ins/Temporal` | 467 |
| `test/built-ins/TypedArrayConstructors` | 40 |
| `test/language/import` | 145 |
| `test/language/global-code` | 27 |
| `test/language/statements` | 517 |
| `test/language/types` | 12 |
| `test/language/comments` | 8 |
| `test/built-ins/parseInt` | 3 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/built-ins/Uint8Array` | 16 |
| `test/language/literals` | 29 |
| `test/language/function-code` | 20 |
| `test/language/eval-code` | 64 |
| `test/built-ins/WeakSet` | 17 |
| `test/built-ins/WeakMap` | 21 |
| `test/built-ins/decodeURIComponent` | 2 |
| `test/language/arguments-object` | 41 |
| `test/language/computed-property-names` | 8 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/TypedArray` | 79 |
| `test/built-ins/undefined` | 2 |
| `test/built-ins/ThrowTypeError` | 2 |
| `test/language/destructuring` | 5 |
| `test/built-ins/RegExp` | 198 |
| `test/language/statementList` | 14 |
| `test/built-ins/WeakRef` | 9 |
| `test/built-ins/Proxy` | 98 |
| `test/built-ins/Object` | 145 |
| `test/built-ins/JSON` | 72 |
| `test/built-ins/Number` | 41 |
| `test/built-ins/ShadowRealm` | 44 |
| `test/built-ins/String` | 62 |
| `test/built-ins/Math` | 78 |
| `test/built-ins/SharedArrayBuffer` | 21 |
| `test/built-ins/Iterator` | 83 |
| `test/built-ins/Symbol` | 24 |
| `test/built-ins/Reflect` | 35 |
| `test/built-ins/SuppressedError` | 7 |

## Integrity

**FAILED**
- batch 1: no Total tests line (run did not finish)
- batch 9: no Total tests line (run did not finish)
- batch 25: no Total tests line (run did not finish)
- batch 41: no Total tests line (run did not finish)
- batch 67: no Total tests line (run did not finish)
- batch 75: no Total tests line (run did not finish)
- batch 83: no Total tests line (run did not finish)
- batch 91: no Total tests line (run did not finish)
- batch 97: no Total tests line (run did not finish)
- batch 102: no Total tests line (run did not finish)
- batch 117: no Total tests line (run did not finish)
- batch 125: no Total tests line (run did not finish)
- batch 129: no Total tests line (run did not finish)
- batch 131: no Total tests line (run did not finish)
- batch 132: no Total tests line (run did not finish)
- batch 133: no Total tests line (run did not finish)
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

The complete failing list is `full_parallel_failures.json` (4368 entries).
