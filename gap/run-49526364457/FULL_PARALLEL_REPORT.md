# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **249 / 249** in one workflow run
- Measured: **89403** cases; passed **67597**, failed **21806** (75.61%)
- Charter denominator: **89403**; measured **89403** (COMPLETE)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **646.6 s** → **138.3 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **10.5× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 13856 | 20428 | 6572 |
| `built-ins` | 28072 | 42593 | 14521 |
| `annexB` | 663 | 1376 | 713 |
| `harness` | 168 | 168 | 0 |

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
| `THROW:Test262Error:runtime` | 15250 |
| `THROW:RangeError:runtime` | 645 |
| `THROW:TypeError:resolution` | 414 |
| `THROW:SyntaxError:parse` | 1059 |
| `THROW:TypeError:runtime` | 3060 |
| `OK` | 5 |
| `THROW:Error:runtime` | 927 |
| `THROW:ReferenceError:runtime` | 369 |
| `THROW:SyntaxError:runtime` | 65 |
| `THROW:InternalError:runtime` | 10 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 3159 |
| `test/language/statements` | 2132 |
| `test/built-ins/Temporal` | 3294 |
| `test/built-ins/TypedArray` | 1264 |
| `test/built-ins/TypedArrayConstructors` | 688 |
| `test/language/eval-code` | 289 |
| `test/language/module-code` | 398 |
| `test/language/import` | 212 |
| `test/built-ins/WeakMap` | 95 |
| `test/language/global-code` | 36 |
| `test/language/types` | 30 |
| `test/built-ins/WeakSet` | 38 |
| `test/language/block-scope` | 33 |
| `test/built-ins/Uint8Array` | 56 |
| `test/language/comments` | 12 |
| `test/built-ins/parseInt` | 18 |
| `test/language/literals` | 104 |
| `test/language/function-code` | 50 |
| `test/built-ins/global` | 4 |
| `test/built-ins/isFinite` | 14 |
| `test/language/arguments-object` | 51 |
| `test/built-ins/decodeURIComponent` | 6 |
| `test/language/computed-property-names` | 32 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/undefined` | 3 |
| `test/built-ins/ThrowTypeError` | 11 |
| `test/built-ins/isNaN` | 14 |
| `test/built-ins/parseFloat` | 10 |
| `test/language/destructuring` | 7 |
| `test/built-ins/encodeURI` | 4 |
| `test/built-ins/RegExp` | 1300 |
| `test/language/statementList` | 15 |
| `test/built-ins/WeakRef` | 14 |
| `test/built-ins/Object` | 915 |
| `test/built-ins/String` | 1127 |
| `test/built-ins/Set` | 354 |
| `test/built-ins/Promise` | 436 |
| `test/built-ins/Proxy` | 451 |
| `test/built-ins/Iterator` | 426 |
| `test/built-ins/Map` | 127 |

## Integrity

All 249 batch results present, SHA-consistent, no crash markers, harness smoke passed in every job, and every `moon test` failure is a `full-gap:` case.

The complete failing list is `full_parallel_failures.json` (21806 entries).
