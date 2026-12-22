# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **249 / 249** in one workflow run
- Measured: **81138** cases; passed **77607**, failed **3531** (95.65%)
- Charter denominator: **89403**; measured **81138** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **28** batches / **8265** cases (OOM or truncated — never counted as passes)
- Wall clock: **3045.0 s** → **26.6 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **2.0× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 34852 | 36369 | 1517 |
| `built-ins` | 41386 | 43234 | 1848 |
| `annexB` | 1181 | 1345 | 164 |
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
| `THROW:Test262Error:runtime` | 2545 |
| `THROW:TypeError:runtime` | 304 |
| `THROW:SyntaxError:parse` | 210 |
| `THROW:ReferenceError:runtime` | 133 |
| `OK` | 5 |
| `THROW:Error:runtime` | 252 |
| `THROW:RangeError:runtime` | 27 |
| `THROW:SyntaxError:resolution` | 23 |
| `THROW:InternalError:runtime` | 5 |
| `THROW:SyntaxError:runtime` | 20 |
| `THROW:URIError:runtime` | 2 |
| `THROW:TypeError:resolution` | 5 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/module-code` | 176 |
| `test/built-ins/Temporal` | 276 |
| `test/built-ins/TypedArrayConstructors` | 40 |
| `test/language/expressions` | 482 |
| `test/language/import` | 146 |
| `test/language/global-code` | 27 |
| `test/language/statements` | 480 |
| `test/language/types` | 12 |
| `test/language/comments` | 8 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/language/literals` | 27 |
| `test/language/function-code` | 16 |
| `test/language/eval-code` | 67 |
| `test/built-ins/WeakSet` | 17 |
| `test/built-ins/WeakMap` | 22 |
| `test/built-ins/decodeURIComponent` | 2 |
| `test/language/arguments-object` | 42 |
| `test/built-ins/Uint8Array` | 8 |
| `test/language/computed-property-names` | 5 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/TypedArray` | 66 |
| `test/built-ins/undefined` | 2 |
| `test/built-ins/ThrowTypeError` | 2 |
| `test/language/destructuring` | 5 |
| `test/built-ins/RegExp` | 148 |
| `test/language/statementList` | 13 |
| `test/built-ins/WeakRef` | 9 |
| `test/built-ins/Proxy` | 93 |
| `test/built-ins/Object` | 104 |
| `test/built-ins/String` | 59 |
| `test/built-ins/Number` | 9 |
| `test/built-ins/Math` | 76 |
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
- batch 25: no Total tests line (run did not finish)
- batch 41: no Total tests line (run did not finish)
- batch 75: no Total tests line (run did not finish)
- batch 97: no Total tests line (run did not finish)
- batch 102: no Total tests line (run did not finish)
- batch 124: no Total tests line (run did not finish)
- batch 125: no Total tests line (run did not finish)
- batch 128: no Total tests line (run did not finish)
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
- batch 215: no Total tests line (run did not finish)

The complete failing list is `full_parallel_failures.json` (3531 entries).
