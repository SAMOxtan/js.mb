# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **249 / 249** in one workflow run
- Measured: **88405** cases; passed **81091**, failed **7314** (91.73%)
- Charter denominator: **89403**; measured **88405** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **2** batches / **998** cases (OOM or truncated — never counted as passes)
- Wall clock: **946.7 s** → **93.4 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **7.1× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 38098 | 40654 | 2556 |
| `built-ins` | 41635 | 46160 | 4525 |
| `annexB` | 1145 | 1376 | 231 |
| `harness` | 213 | 215 | 2 |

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
| `THROW:Test262Error:runtime` | 5851 |
| `THROW:TypeError:runtime` | 507 |
| `THROW:RangeError:runtime` | 154 |
| `THROW:SyntaxError:parse` | 236 |
| `THROW:ReferenceError:runtime` | 148 |
| `OK` | 8 |
| `THROW:Error:runtime` | 317 |
| `THROW:SyntaxError:runtime` | 51 |
| `THROW:SyntaxError:resolution` | 28 |
| `THROW:InternalError:runtime` | 6 |
| `THROW:TypeError:resolution` | 6 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 1064 |
| `test/built-ins/TypedArray` | 270 |
| `test/language/statements` | 818 |
| `test/language/module-code` | 195 |
| `test/built-ins/Temporal` | 935 |
| `test/built-ins/TypedArrayConstructors` | 116 |
| `test/built-ins/WeakMap` | 58 |
| `test/language/import` | 162 |
| `test/language/global-code` | 30 |
| `test/language/types` | 24 |
| `test/built-ins/WeakSet` | 36 |
| `test/language/comments` | 8 |
| `test/built-ins/parseInt` | 14 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/language/eval-code` | 80 |
| `test/built-ins/Uint8Array` | 45 |
| `test/language/literals` | 32 |
| `test/language/function-code` | 46 |
| `test/built-ins/global` | 4 |
| `test/built-ins/decodeURIComponent` | 6 |
| `test/language/computed-property-names` | 20 |
| `test/language/arguments-object` | 46 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/undefined` | 3 |
| `test/built-ins/ThrowTypeError` | 9 |
| `test/built-ins/parseFloat` | 8 |
| `test/language/destructuring` | 5 |
| `test/built-ins/encodeURI` | 4 |
| `test/built-ins/RegExp` | 288 |
| `test/language/statementList` | 15 |
| `test/built-ins/WeakRef` | 12 |
| `test/built-ins/Object` | 288 |
| `test/built-ins/Proxy` | 156 |
| `test/built-ins/Map` | 40 |
| `test/built-ins/JSON` | 114 |
| `test/built-ins/Promise` | 114 |
| `test/built-ins/Set` | 103 |
| `test/built-ins/ShadowRealm` | 52 |
| `test/built-ins/String` | 172 |
| `test/built-ins/Math` | 92 |

## Integrity

**FAILED**
- batch 166: run aborted: SIGTRAP, Fatal JavaScript out of memory, Active test at executable exit, signal:; no Total tests line (run did not finish)
- batch 167: run aborted: SIGTRAP, Fatal JavaScript out of memory, Active test at executable exit, signal:; no Total tests line (run did not finish)

The complete failing list is `full_parallel_failures.json` (7314 entries).
