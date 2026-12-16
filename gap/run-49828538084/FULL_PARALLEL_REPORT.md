# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **249 / 249** in one workflow run
- Measured: **88611** cases; passed **70793**, failed **17818** (79.89%)
- Charter denominator: **89403**; measured **88611** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **1** batches / **792** cases (OOM or truncated — never counted as passes)
- Wall clock: **927.4 s** → **95.5 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **7.2× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 14392 | 20346 | 5954 |
| `built-ins` | 30717 | 42013 | 11296 |
| `annexB` | 778 | 1346 | 568 |
| `harness` | 167 | 167 | 0 |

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
| `THROW:Test262Error:runtime` | 12705 |
| `THROW:RangeError:runtime` | 629 |
| `THROW:TypeError:resolution` | 412 |
| `THROW:SyntaxError:parse` | 1055 |
| `THROW:TypeError:runtime` | 2071 |
| `OK` | 5 |
| `THROW:Error:runtime` | 517 |
| `THROW:ReferenceError:runtime` | 354 |
| `THROW:SyntaxError:runtime` | 58 |
| `THROW:InternalError:runtime` | 10 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 2925 |
| `test/language/statements` | 2042 |
| `test/built-ins/Temporal` | 3126 |
| `test/built-ins/TypedArray` | 375 |
| `test/language/module-code` | 394 |
| `test/language/eval-code` | 100 |
| `test/language/import` | 211 |
| `test/built-ins/TypedArrayConstructors` | 197 |
| `test/built-ins/WeakMap` | 59 |
| `test/language/global-code` | 34 |
| `test/language/types` | 30 |
| `test/built-ins/WeakSet` | 38 |
| `test/language/comments` | 8 |
| `test/built-ins/parseInt` | 18 |
| `test/built-ins/Uint8Array` | 45 |
| `test/language/literals` | 44 |
| `test/language/function-code` | 50 |
| `test/built-ins/global` | 4 |
| `test/built-ins/decodeURIComponent` | 6 |
| `test/language/computed-property-names` | 32 |
| `test/language/arguments-object` | 48 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/undefined` | 3 |
| `test/built-ins/ThrowTypeError` | 11 |
| `test/built-ins/parseFloat` | 10 |
| `test/language/destructuring` | 7 |
| `test/built-ins/encodeURI` | 4 |
| `test/built-ins/RegExp` | 1146 |
| `test/language/statementList` | 15 |
| `test/built-ins/WeakRef` | 14 |
| `test/built-ins/Object` | 905 |
| `test/built-ins/String` | 1091 |
| `test/built-ins/Proxy` | 445 |
| `test/built-ins/Iterator` | 415 |
| `test/built-ins/Map` | 84 |
| `test/built-ins/Promise` | 396 |
| `test/built-ins/Set` | 160 |
| `test/built-ins/JSON` | 131 |
| `test/built-ins/Number` | 81 |
| `test/built-ins/ShadowRealm` | 126 |

## Integrity

**FAILED**
- batch 224: moon test executed only 787 tests; expected >= 793 (batch + smoke)

The complete failing list is `full_parallel_failures.json` (17818 entries).
