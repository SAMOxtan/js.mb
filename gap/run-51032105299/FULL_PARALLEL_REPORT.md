# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **249 / 249** in one workflow run
- Measured: **82328** cases; passed **78865**, failed **3463** (95.79%)
- Charter denominator: **89403**; measured **82328** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **25** batches / **7075** cases (OOM or truncated — never counted as passes)
- Wall clock: **3085.7 s** → **26.7 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **2.0× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 35331 | 36862 | 1531 |
| `built-ins` | 42132 | 43896 | 1764 |
| `annexB` | 1210 | 1376 | 166 |
| `harness` | 192 | 194 | 2 |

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
| `THROW:Test262Error:runtime` | 2479 |
| `THROW:TypeError:runtime` | 298 |
| `THROW:SyntaxError:parse` | 216 |
| `THROW:ReferenceError:runtime` | 132 |
| `OK` | 5 |
| `THROW:Error:runtime` | 254 |
| `THROW:RangeError:runtime` | 24 |
| `THROW:SyntaxError:resolution` | 22 |
| `THROW:InternalError:runtime` | 5 |
| `THROW:SyntaxError:runtime` | 20 |
| `THROW:TypeError:resolution` | 6 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/module-code` | 175 |
| `test/built-ins/Temporal` | 263 |
| `test/built-ins/TypedArrayConstructors` | 41 |
| `test/language/expressions` | 490 |
| `test/language/import` | 149 |
| `test/language/global-code` | 29 |
| `test/language/statements` | 482 |
| `test/language/types` | 12 |
| `test/language/comments` | 8 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/language/literals` | 27 |
| `test/language/function-code` | 16 |
| `test/language/eval-code` | 67 |
| `test/built-ins/WeakSet` | 18 |
| `test/built-ins/WeakMap` | 23 |
| `test/built-ins/decodeURIComponent` | 2 |
| `test/language/arguments-object` | 41 |
| `test/language/computed-property-names` | 5 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/TypedArray` | 52 |
| `test/built-ins/ThrowTypeError` | 3 |
| `test/built-ins/undefined` | 2 |
| `test/language/destructuring` | 5 |
| `test/built-ins/RegExp` | 149 |
| `test/language/statementList` | 14 |
| `test/built-ins/WeakRef` | 9 |
| `test/built-ins/Proxy` | 94 |
| `test/built-ins/Object` | 89 |
| `test/built-ins/String` | 59 |
| `test/built-ins/Number` | 9 |
| `test/built-ins/Math` | 76 |
| `test/built-ins/ShadowRealm` | 40 |
| `test/built-ins/SharedArrayBuffer` | 10 |
| `test/built-ins/Symbol` | 4 |
| `test/built-ins/Reflect` | 33 |
| `test/built-ins/SuppressedError` | 7 |
| `test/built-ins/Promise` | 59 |
| `test/language/directive-prologue` | 4 |
| `test/built-ins/NaN` | 2 |
| `test/language/export` | 3 |

## Integrity

**FAILED**
- batch 1: no Total tests line (run did not finish)
- batch 9: no Total tests line (run did not finish)
- batch 15: no Total tests line (run did not finish)
- batch 67: no Total tests line (run did not finish)
- batch 71: no Total tests line (run did not finish)
- batch 97: no Total tests line (run did not finish)
- batch 102: no Total tests line (run did not finish)
- batch 125: no Total tests line (run did not finish)
- batch 128: no Total tests line (run did not finish)
- batch 129: no Total tests line (run did not finish)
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

The complete failing list is `full_parallel_failures.json` (3463 entries).
