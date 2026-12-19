# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **249 / 249** in one workflow run
- Measured: **88611** cases; passed **78589**, failed **10022** (88.69%)
- Charter denominator: **89403**; measured **88611** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **1** batches / **792** cases (OOM or truncated — never counted as passes)
- Wall clock: **961.0 s** → **92.2 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **7.0× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 37443 | 40820 | 3377 |
| `built-ins` | 39854 | 46229 | 6375 |
| `annexB` | 1078 | 1346 | 268 |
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
| `THROW:Test262Error:runtime` | 8106 |
| `THROW:TypeError:runtime` | 840 |
| `THROW:RangeError:runtime` | 127 |
| `THROW:SyntaxError:parse` | 235 |
| `THROW:ReferenceError:runtime` | 216 |
| `OK` | 8 |
| `THROW:Error:runtime` | 334 |
| `THROW:SyntaxError:runtime` | 110 |
| `THROW:SyntaxError:resolution` | 28 |
| `THROW:InternalError:runtime` | 10 |
| `THROW:TypeError:resolution` | 6 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 1565 |
| `test/built-ins/TypedArray` | 336 |
| `test/built-ins/Temporal` | 1821 |
| `test/language/statements` | 1074 |
| `test/language/module-code` | 226 |
| `test/built-ins/TypedArrayConstructors` | 175 |
| `test/built-ins/WeakMap` | 57 |
| `test/language/import` | 178 |
| `test/language/global-code` | 30 |
| `test/language/types` | 24 |
| `test/built-ins/WeakSet` | 36 |
| `test/language/comments` | 8 |
| `test/built-ins/parseInt` | 14 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/language/eval-code` | 79 |
| `test/built-ins/Uint8Array` | 45 |
| `test/language/literals` | 34 |
| `test/language/function-code` | 46 |
| `test/built-ins/global` | 4 |
| `test/built-ins/decodeURIComponent` | 6 |
| `test/language/computed-property-names` | 32 |
| `test/language/arguments-object` | 47 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/undefined` | 3 |
| `test/built-ins/ThrowTypeError` | 9 |
| `test/built-ins/parseFloat` | 8 |
| `test/language/destructuring` | 7 |
| `test/built-ins/encodeURI` | 4 |
| `test/built-ins/RegExp` | 418 |
| `test/language/statementList` | 15 |
| `test/built-ins/WeakRef` | 12 |
| `test/built-ins/Object` | 351 |
| `test/built-ins/Proxy` | 203 |
| `test/built-ins/Iterator` | 257 |
| `test/built-ins/Map` | 40 |
| `test/built-ins/JSON` | 125 |
| `test/built-ins/Promise` | 150 |
| `test/built-ins/Set` | 105 |
| `test/built-ins/ShadowRealm` | 58 |
| `test/built-ins/String` | 199 |

## Integrity

**FAILED**
- batch 224: no Total tests line (run did not finish)

The complete failing list is `full_parallel_failures.json` (10022 entries).
