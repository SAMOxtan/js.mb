# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **197 / 249** in one workflow run
- Measured: **51657** cases; passed **48080**, failed **3577** (93.08%)
- Charter denominator: **89403**; measured **51657** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **2** batches / **998** cases (OOM or truncated — never counted as passes)
- Wall clock: **717.1 s** → **72.0 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **5.5× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 30313 | 32116 | 1803 |
| `built-ins` | 17516 | 19262 | 1746 |
| `annexB` | 90 | 116 | 26 |
| `harness` | 161 | 163 | 2 |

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
| `THROW:Test262Error:runtime` | 2691 |
| `THROW:TypeError:runtime` | 248 |
| `THROW:SyntaxError:parse` | 169 |
| `THROW:ReferenceError:runtime` | 117 |
| `OK` | 7 |
| `THROW:Error:runtime` | 238 |
| `THROW:RangeError:runtime` | 37 |
| `THROW:SyntaxError:runtime` | 38 |
| `THROW:SyntaxError:resolution` | 22 |
| `THROW:InternalError:runtime` | 6 |
| `THROW:TypeError:resolution` | 2 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 706 |
| `test/built-ins/TypedArray` | 139 |
| `test/built-ins/Number` | 429 |
| `test/language/module-code` | 142 |
| `test/language/statements` | 560 |
| `test/built-ins/Temporal` | 289 |
| `test/built-ins/TypedArrayConstructors` | 66 |
| `test/language/import` | 141 |
| `test/language/global-code` | 27 |
| `test/language/types` | 5 |
| `test/language/comments` | 1 |
| `test/built-ins/parseInt` | 4 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/language/eval-code` | 67 |
| `test/built-ins/Uint8Array` | 36 |
| `test/language/literals` | 28 |
| `test/language/function-code` | 39 |
| `test/built-ins/WeakSet` | 11 |
| `test/built-ins/WeakMap` | 28 |
| `test/built-ins/decodeURIComponent` | 4 |
| `test/language/arguments-object` | 43 |
| `test/language/computed-property-names` | 16 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/undefined` | 3 |
| `test/built-ins/ThrowTypeError` | 3 |
| `test/built-ins/parseFloat` | 8 |
| `test/language/destructuring` | 5 |
| `test/built-ins/RegExp` | 124 |
| `test/language/statementList` | 14 |
| `test/built-ins/encodeURI` | 2 |
| `test/built-ins/WeakRef` | 9 |
| `test/built-ins/Proxy` | 51 |
| `test/built-ins/Object` | 116 |
| `test/built-ins/JSON` | 53 |
| `test/built-ins/Map` | 14 |
| `test/built-ins/ShadowRealm` | 31 |
| `test/built-ins/String` | 49 |
| `test/built-ins/Math` | 36 |
| `test/built-ins/SharedArrayBuffer` | 10 |
| `test/built-ins/Iterator` | 38 |

## Integrity

**FAILED**
- missing batches: [154, 155, 156, 157, 160, 161, 181, 182, 183, 184, 203, 208, 209, 210, 211, 212, 213, 214, 215, 216, 217, 218, 219, 220, 221, 222, 223, 224, 225, 226, 227, 228, 229, 230, 231, 232, 233, 234, 235, 236, 237, 238, 239, 240, 241, 242, 243, 244, 245, 246, 247, 248]
- batch 166: run aborted: SIGTRAP, Fatal JavaScript out of memory, Active test at executable exit, signal:; no Total tests line (run did not finish)
- batch 167: run aborted: SIGTRAP, Fatal JavaScript out of memory, Active test at executable exit, signal:; no Total tests line (run did not finish)

The complete failing list is `full_parallel_failures.json` (3577 entries).
