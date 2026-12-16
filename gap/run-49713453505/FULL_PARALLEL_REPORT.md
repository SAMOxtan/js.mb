# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **248 / 249** in one workflow run
- Measured: **89204** cases; passed **69262**, failed **19942** (77.64%)
- Charter denominator: **89403**; measured **89204** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **664.0 s** → **134.3 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **10.2× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 14392 | 20346 | 5954 |
| `built-ins` | 29178 | 42577 | 13399 |
| `annexB` | 787 | 1376 | 589 |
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
| `THROW:Test262Error:runtime` | 14537 |
| `THROW:RangeError:runtime` | 770 |
| `THROW:TypeError:resolution` | 412 |
| `THROW:SyntaxError:parse` | 1111 |
| `THROW:TypeError:runtime` | 2202 |
| `OK` | 5 |
| `THROW:Error:runtime` | 472 |
| `THROW:ReferenceError:runtime` | 360 |
| `THROW:SyntaxError:runtime` | 61 |
| `THROW:InternalError:runtime` | 10 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 2952 |
| `test/language/statements` | 2016 |
| `test/built-ins/Temporal` | 3193 |
| `test/built-ins/TypedArray` | 1200 |
| `test/built-ins/TypedArrayConstructors` | 682 |
| `test/language/module-code` | 395 |
| `test/language/eval-code` | 99 |
| `test/language/import` | 211 |
| `test/built-ins/WeakMap` | 60 |
| `test/language/global-code` | 34 |
| `test/language/types` | 30 |
| `test/built-ins/WeakSet` | 38 |
| `test/language/comments` | 8 |
| `test/built-ins/parseInt` | 18 |
| `test/built-ins/Uint8Array` | 50 |
| `test/language/literals` | 44 |
| `test/language/function-code` | 50 |
| `test/built-ins/global` | 4 |
| `test/built-ins/decodeURIComponent` | 6 |
| `test/language/computed-property-names` | 31 |
| `test/language/arguments-object` | 48 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/undefined` | 3 |
| `test/built-ins/ThrowTypeError` | 10 |
| `test/built-ins/parseFloat` | 10 |
| `test/language/destructuring` | 7 |
| `test/built-ins/encodeURI` | 4 |
| `test/built-ins/RegExp` | 1168 |
| `test/language/statementList` | 15 |
| `test/built-ins/WeakRef` | 14 |
| `test/built-ins/Object` | 915 |
| `test/built-ins/String` | 1103 |
| `test/built-ins/Proxy` | 451 |
| `test/built-ins/Iterator` | 420 |
| `test/built-ins/Map` | 84 |
| `test/built-ins/Promise` | 399 |
| `test/built-ins/Set` | 164 |
| `test/built-ins/JSON` | 132 |
| `test/built-ins/Number` | 82 |
| `test/built-ins/ShadowRealm` | 128 |

## Integrity

**FAILED**
- missing batches: [87]

The complete failing list is `full_parallel_failures.json` (19942 entries).
