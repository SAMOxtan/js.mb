# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **249 / 249** in one workflow run
- Measured: **82129** cases; passed **77818**, failed **4311** (94.75%)
- Charter denominator: **89403**; measured **82129** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **26** batches / **7274** cases (OOM or truncated — never counted as passes)
- Wall clock: **10459.8 s** → **7.9 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **0.6× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 35073 | 36699 | 1626 |
| `built-ins` | 41368 | 43863 | 2495 |
| `annexB` | 1188 | 1376 | 188 |
| `harness` | 189 | 191 | 2 |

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
| `THROW:Test262Error:runtime` | 3225 |
| `THROW:TypeError:runtime` | 357 |
| `THROW:SyntaxError:parse` | 213 |
| `THROW:ReferenceError:runtime` | 139 |
| `OK` | 5 |
| `THROW:Error:runtime` | 254 |
| `THROW:RangeError:runtime` | 49 |
| `THROW:SyntaxError:runtime` | 34 |
| `THROW:SyntaxError:resolution` | 23 |
| `THROW:InternalError:runtime` | 5 |
| `THROW:URIError:runtime` | 2 |
| `THROW:TypeError:resolution` | 5 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 534 |
| `test/language/module-code` | 178 |
| `test/built-ins/Temporal` | 473 |
| `test/built-ins/TypedArrayConstructors` | 41 |
| `test/language/import` | 149 |
| `test/language/global-code` | 27 |
| `test/language/statements` | 523 |
| `test/language/types` | 12 |
| `test/language/comments` | 8 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/built-ins/Uint8Array` | 14 |
| `test/language/literals` | 31 |
| `test/language/function-code` | 16 |
| `test/language/eval-code` | 67 |
| `test/built-ins/WeakSet` | 17 |
| `test/built-ins/WeakMap` | 22 |
| `test/built-ins/decodeURIComponent` | 2 |
| `test/language/arguments-object` | 42 |
| `test/language/computed-property-names` | 10 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/TypedArray` | 80 |
| `test/built-ins/undefined` | 3 |
| `test/built-ins/ThrowTypeError` | 3 |
| `test/language/destructuring` | 5 |
| `test/built-ins/RegExp` | 183 |
| `test/language/statementList` | 13 |
| `test/built-ins/WeakRef` | 9 |
| `test/built-ins/Proxy` | 98 |
| `test/built-ins/Object` | 125 |
| `test/built-ins/String` | 85 |
| `test/built-ins/Number` | 23 |
| `test/built-ins/Math` | 78 |
| `test/built-ins/ShadowRealm` | 40 |
| `test/built-ins/SharedArrayBuffer` | 21 |
| `test/built-ins/Iterator` | 79 |
| `test/built-ins/JSON` | 68 |
| `test/built-ins/Symbol` | 12 |
| `test/built-ins/Reflect` | 33 |
| `test/built-ins/SuppressedError` | 7 |
| `test/built-ins/Promise` | 87 |

## Integrity

**FAILED**
- batch 1: no Total tests line (run did not finish)
- batch 9: no Total tests line (run did not finish)
- batch 15: no Total tests line (run did not finish)
- batch 25: no Total tests line (run did not finish)
- batch 41: no Total tests line (run did not finish)
- batch 97: no Total tests line (run did not finish)
- batch 102: no Total tests line (run did not finish)
- batch 124: no Total tests line (run did not finish)
- batch 125: no Total tests line (run did not finish)
- batch 131: no Total tests line (run did not finish)
- batch 132: no Total tests line (run did not finish)
- batch 133: no Total tests line (run did not finish)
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

The complete failing list is `full_parallel_failures.json` (4311 entries).
