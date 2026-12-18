# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **249 / 249** in one workflow run
- Measured: **88611** cases; passed **75958**, failed **12653** (85.72%)
- Charter denominator: **89403**; measured **88611** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **1** batches / **792** cases (OOM or truncated — never counted as passes)
- Wall clock: **924.0 s** → **95.9 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **7.3× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 36558 | 40820 | 4262 |
| `built-ins` | 38307 | 46229 | 7922 |
| `annexB` | 877 | 1346 | 469 |
| `harness` | 216 | 216 | 0 |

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
| `THROW:Test262Error:runtime` | 8822 |
| `THROW:TypeError:runtime` | 1609 |
| `THROW:SyntaxError:parse` | 738 |
| `THROW:RangeError:runtime` | 391 |
| `THROW:ReferenceError:runtime` | 450 |
| `OK` | 8 |
| `THROW:Error:runtime` | 518 |
| `THROW:SyntaxError:resolution` | 44 |
| `THROW:SyntaxError:runtime` | 57 |
| `THROW:InternalError:runtime` | 10 |
| `THROW:TypeError:resolution` | 4 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 2029 |
| `test/built-ins/TypedArray` | 357 |
| `test/built-ins/Temporal` | 2106 |
| `test/language/statements` | 1408 |
| `test/language/module-code` | 251 |
| `test/built-ins/TypedArrayConstructors` | 195 |
| `test/built-ins/WeakMap` | 60 |
| `test/language/eval-code` | 95 |
| `test/language/import` | 206 |
| `test/language/global-code` | 34 |
| `test/language/types` | 23 |
| `test/built-ins/WeakSet` | 38 |
| `test/language/comments` | 8 |
| `test/built-ins/parseInt` | 14 |
| `test/built-ins/Uint8Array` | 45 |
| `test/language/literals` | 42 |
| `test/language/function-code` | 50 |
| `test/built-ins/global` | 4 |
| `test/built-ins/decodeURIComponent` | 6 |
| `test/language/computed-property-names` | 32 |
| `test/language/arguments-object` | 48 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/undefined` | 3 |
| `test/built-ins/ThrowTypeError` | 11 |
| `test/built-ins/parseFloat` | 8 |
| `test/language/destructuring` | 7 |
| `test/built-ins/encodeURI` | 4 |
| `test/built-ins/RegExp` | 662 |
| `test/language/statementList` | 15 |
| `test/built-ins/WeakRef` | 14 |
| `test/built-ins/Object` | 604 |
| `test/built-ins/Map` | 84 |
| `test/built-ins/Proxy` | 227 |
| `test/built-ins/Iterator` | 259 |
| `test/built-ins/Promise` | 322 |
| `test/built-ins/Set` | 162 |
| `test/built-ins/JSON` | 127 |
| `test/built-ins/ShadowRealm` | 126 |
| `test/built-ins/String` | 218 |
| `test/built-ins/Symbol` | 67 |

## Integrity

**FAILED**
- batch 225: no Total tests line (run did not finish)

The complete failing list is `full_parallel_failures.json` (12653 entries).
