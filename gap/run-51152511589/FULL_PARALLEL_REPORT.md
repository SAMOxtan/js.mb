# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **249 / 249** in one workflow run
- Measured: **80744** cases; passed **77686**, failed **3058** (96.21%)
- Charter denominator: **89403**; measured **80744** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **27** batches / **8659** cases (OOM or truncated — never counted as passes)
- Wall clock: **14829.3 s** → **5.4 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **0.4× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 35110 | 36534 | 1424 |
| `built-ins` | 41227 | 42702 | 1475 |
| `annexB` | 1159 | 1316 | 157 |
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
| `THROW:Test262Error:runtime` | 2084 |
| `THROW:TypeError:runtime` | 291 |
| `THROW:SyntaxError:parse` | 213 |
| `THROW:ReferenceError:runtime` | 131 |
| `OK` | 7 |
| `THROW:Error:runtime` | 248 |
| `THROW:RangeError:runtime` | 35 |
| `THROW:SyntaxError:resolution` | 22 |
| `THROW:InternalError:runtime` | 5 |
| `THROW:TypeError:resolution` | 6 |
| `THROW:URIError:runtime` | 2 |
| `THROW:SyntaxError:runtime` | 14 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/module-code` | 177 |
| `test/built-ins/Temporal` | 259 |
| `test/built-ins/TypedArrayConstructors` | 63 |
| `test/language/expressions` | 439 |
| `test/language/import` | 147 |
| `test/language/global-code` | 29 |
| `test/language/statements` | 449 |
| `test/language/types` | 12 |
| `test/language/comments` | 6 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/language/literals` | 26 |
| `test/language/function-code` | 15 |
| `test/language/eval-code` | 57 |
| `test/built-ins/decodeURIComponent` | 2 |
| `test/language/arguments-object` | 41 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/undefined` | 2 |
| `test/built-ins/ThrowTypeError` | 2 |
| `test/built-ins/TypedArray` | 44 |
| `test/language/destructuring` | 4 |
| `test/built-ins/RegExp` | 145 |
| `test/language/statementList` | 11 |
| `test/built-ins/WeakRef` | 5 |
| `test/built-ins/Proxy` | 62 |
| `test/built-ins/Number` | 9 |
| `test/built-ins/Object` | 60 |
| `test/built-ins/String` | 35 |
| `test/built-ins/Math` | 57 |
| `test/built-ins/ShadowRealm` | 40 |
| `test/built-ins/Symbol` | 4 |
| `test/built-ins/SuppressedError` | 7 |
| `test/built-ins/Promise` | 49 |
| `test/language/directive-prologue` | 4 |
| `test/built-ins/NaN` | 2 |
| `test/language/export` | 3 |
| `test/built-ins/RegExpStringIteratorPrototype` | 10 |
| `test/built-ins/Iterator` | 35 |
| `test/built-ins/NativeErrors` | 4 |
| `test/built-ins/Map` | 6 |
| `test/built-ins/decodeURI` | 2 |

## Integrity

**FAILED**
- batch 5: no Total tests line (run did not finish)
- batch 9: no Total tests line (run did not finish)
- batch 15: no Total tests line (run did not finish)
- batch 67: no Total tests line (run did not finish)
- batch 75: no Total tests line (run did not finish)
- batch 97: no Total tests line (run did not finish)
- batch 125: no Total tests line (run did not finish)
- batch 131: no Total tests line (run did not finish)
- batch 132: no Total tests line (run did not finish)
- batch 134: no Total tests line (run did not finish)
- batch 139: no Total tests line (run did not finish)
- batch 143: no Total tests line (run did not finish)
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
- batch 222: run aborted: SIGTRAP, Fatal JavaScript out of memory, Active test at executable exit, signal:; no Total tests line (run did not finish)
- batch 223: run aborted: SIGTRAP, Fatal JavaScript out of memory, Active test at executable exit, signal:; no Total tests line (run did not finish)

The complete failing list is `full_parallel_failures.json` (3058 entries).
