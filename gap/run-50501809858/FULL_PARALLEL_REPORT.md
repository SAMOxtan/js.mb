# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **249 / 249** in one workflow run
- Measured: **88611** cases; passed **79238**, failed **9373** (89.42%)
- Charter denominator: **89403**; measured **88611** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **1** batches / **792** cases (OOM or truncated — never counted as passes)
- Wall clock: **1013.9 s** → **87.4 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **6.6× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 37721 | 40820 | 3099 |
| `built-ins` | 40224 | 46229 | 6005 |
| `annexB` | 1079 | 1346 | 267 |
| `harness` | 214 | 216 | 2 |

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
| `THROW:Test262Error:runtime` | 7686 |
| `THROW:TypeError:runtime` | 633 |
| `THROW:RangeError:runtime` | 127 |
| `THROW:SyntaxError:parse` | 235 |
| `THROW:ReferenceError:runtime` | 247 |
| `OK` | 8 |
| `THROW:Error:runtime` | 336 |
| `THROW:SyntaxError:runtime` | 59 |
| `THROW:SyntaxError:resolution` | 28 |
| `THROW:InternalError:runtime` | 6 |
| `THROW:TypeError:resolution` | 6 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 1476 |
| `test/built-ins/TypedArray` | 336 |
| `test/built-ins/Temporal` | 1821 |
| `test/language/statements` | 939 |
| `test/language/module-code` | 195 |
| `test/built-ins/TypedArrayConstructors` | 141 |
| `test/built-ins/WeakMap` | 58 |
| `test/language/import` | 163 |
| `test/language/global-code` | 30 |
| `test/language/types` | 23 |
| `test/built-ins/WeakSet` | 36 |
| `test/language/comments` | 8 |
| `test/built-ins/parseInt` | 14 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/language/eval-code` | 80 |
| `test/built-ins/Uint8Array` | 45 |
| `test/language/literals` | 34 |
| `test/language/function-code` | 46 |
| `test/built-ins/global` | 4 |
| `test/built-ins/decodeURIComponent` | 6 |
| `test/language/computed-property-names` | 24 |
| `test/language/arguments-object` | 47 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/undefined` | 3 |
| `test/built-ins/ThrowTypeError` | 9 |
| `test/built-ins/parseFloat` | 8 |
| `test/language/destructuring` | 7 |
| `test/built-ins/encodeURI` | 4 |
| `test/built-ins/RegExp` | 335 |
| `test/language/statementList` | 15 |
| `test/built-ins/WeakRef` | 12 |
| `test/built-ins/Object` | 297 |
| `test/built-ins/Proxy` | 162 |
| `test/built-ins/Iterator` | 233 |
| `test/built-ins/Map` | 40 |
| `test/built-ins/JSON` | 125 |
| `test/built-ins/Promise` | 143 |
| `test/built-ins/Set` | 106 |
| `test/built-ins/ShadowRealm` | 53 |
| `test/built-ins/String` | 198 |

## Integrity

**FAILED**
- batch 225: no Total tests line (run did not finish)

The complete failing list is `full_parallel_failures.json` (9373 entries).
