# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **249 / 249** in one workflow run
- Measured: **78957** cases; passed **75903**, failed **3054** (96.13%)
- Charter denominator: **89403**; measured **78957** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **33** batches / **10446** cases (OOM or truncated — never counted as passes)
- Wall clock: **10867.8 s** → **7.3 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **0.6× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 34125 | 35548 | 1423 |
| `built-ins` | 40462 | 41938 | 1476 |
| `annexB` | 1133 | 1286 | 153 |
| `harness` | 183 | 185 | 2 |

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
| `THROW:Test262Error:runtime` | 2078 |
| `THROW:TypeError:runtime` | 307 |
| `THROW:SyntaxError:parse` | 207 |
| `THROW:ReferenceError:runtime` | 130 |
| `OK` | 5 |
| `THROW:Error:runtime` | 246 |
| `THROW:RangeError:runtime` | 35 |
| `THROW:SyntaxError:resolution` | 21 |
| `THROW:InternalError:runtime` | 5 |
| `THROW:TypeError:resolution` | 6 |
| `THROW:URIError:runtime` | 2 |
| `THROW:SyntaxError:runtime` | 12 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/module-code` | 170 |
| `test/built-ins/Temporal` | 245 |
| `test/built-ins/TypedArrayConstructors` | 62 |
| `test/language/expressions` | 438 |
| `test/language/import` | 144 |
| `test/language/global-code` | 25 |
| `test/language/statements` | 454 |
| `test/language/types` | 12 |
| `test/language/comments` | 6 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/language/literals` | 27 |
| `test/language/function-code` | 16 |
| `test/language/eval-code` | 56 |
| `test/built-ins/decodeURIComponent` | 2 |
| `test/language/arguments-object` | 43 |
| `test/language/computed-property-names` | 5 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/TypedArray` | 49 |
| `test/built-ins/ThrowTypeError` | 2 |
| `test/built-ins/undefined` | 1 |
| `test/language/destructuring` | 5 |
| `test/built-ins/RegExp` | 142 |
| `test/language/statementList` | 11 |
| `test/built-ins/WeakRef` | 7 |
| `test/built-ins/Proxy` | 64 |
| `test/built-ins/Number` | 9 |
| `test/built-ins/Object` | 60 |
| `test/built-ins/String` | 34 |
| `test/built-ins/Math` | 56 |
| `test/built-ins/ShadowRealm` | 40 |
| `test/built-ins/Symbol` | 4 |
| `test/built-ins/SuppressedError` | 7 |
| `test/built-ins/Promise` | 51 |
| `test/language/directive-prologue` | 4 |
| `test/built-ins/NaN` | 2 |
| `test/language/export` | 3 |
| `test/built-ins/RegExpStringIteratorPrototype` | 10 |
| `test/built-ins/Iterator` | 35 |
| `test/built-ins/NativeErrors` | 4 |
| `test/built-ins/Map` | 6 |

## Integrity

**FAILED**
- batch 1: no Total tests line (run did not finish)
- batch 9: no Total tests line (run did not finish)
- batch 25: no Total tests line (run did not finish)
- batch 32: no Total tests line (run did not finish)
- batch 33: no Total tests line (run did not finish)
- batch 41: no Total tests line (run did not finish)
- batch 71: no Total tests line (run did not finish)
- batch 83: no Total tests line (run did not finish)
- batch 99: no Total tests line (run did not finish)
- batch 117: no Total tests line (run did not finish)
- batch 125: no Total tests line (run did not finish)
- batch 128: no Total tests line (run did not finish)
- batch 129: no Total tests line (run did not finish)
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
- batch 222: run aborted: SIGTRAP, Fatal JavaScript out of memory, Active test at executable exit, signal:; no Total tests line (run did not finish)
- batch 223: run aborted: SIGTRAP, Fatal JavaScript out of memory, Active test at executable exit, signal:; no Total tests line (run did not finish)
- batch 229: no Total tests line (run did not finish)

The complete failing list is `full_parallel_failures.json` (3054 entries).
