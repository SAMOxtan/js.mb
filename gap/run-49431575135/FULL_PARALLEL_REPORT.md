# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **249 / 249** in one workflow run
- Measured: **89403** cases; passed **65640**, failed **23763** (73.42%)
- Charter denominator: **89403**; measured **89403** (COMPLETE)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **625.5 s** → **142.9 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **10.8× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 13427 | 20428 | 7001 |
| `built-ins` | 26570 | 42593 | 16023 |
| `annexB` | 637 | 1376 | 739 |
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
| `THROW:Test262Error:runtime` | 15840 |
| `THROW:SyntaxError:parse` | 1379 |
| `THROW:TypeError:resolution` | 409 |
| `THROW:TypeError:runtime` | 3628 |
| `THROW:RangeError:runtime` | 537 |
| `OK` | 5 |
| `THROW:Error:runtime` | 1052 |
| `THROW:ReferenceError:runtime` | 728 |
| `THROW:SyntaxError:runtime` | 177 |
| `THROW:InternalError:runtime` | 6 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 3434 |
| `test/language/statements` | 2150 |
| `test/built-ins/Temporal` | 3440 |
| `test/built-ins/TypedArray` | 1304 |
| `test/built-ins/TypedArrayConstructors` | 746 |
| `test/language/eval-code` | 289 |
| `test/language/module-code` | 398 |
| `test/language/import` | 212 |
| `test/built-ins/WeakMap` | 95 |
| `test/language/global-code` | 36 |
| `test/language/types` | 30 |
| `test/built-ins/WeakSet` | 38 |
| `test/language/block-scope` | 33 |
| `test/built-ins/Uint8Array` | 60 |
| `test/language/comments` | 12 |
| `test/built-ins/parseInt` | 18 |
| `test/language/literals` | 229 |
| `test/language/function-code` | 50 |
| `test/built-ins/global` | 4 |
| `test/built-ins/isFinite` | 14 |
| `test/language/arguments-object` | 62 |
| `test/built-ins/decodeURIComponent` | 6 |
| `test/language/computed-property-names` | 32 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/undefined` | 3 |
| `test/built-ins/ThrowTypeError` | 11 |
| `test/built-ins/isNaN` | 14 |
| `test/built-ins/parseFloat` | 10 |
| `test/language/destructuring` | 7 |
| `test/built-ins/encodeURI` | 4 |
| `test/built-ins/RegExp` | 1330 |
| `test/language/statementList` | 15 |
| `test/built-ins/WeakRef` | 14 |
| `test/built-ins/Object` | 1115 |
| `test/built-ins/String` | 1145 |
| `test/built-ins/Iterator` | 746 |
| `test/built-ins/Proxy` | 495 |
| `test/built-ins/Set` | 358 |
| `test/built-ins/Promise` | 436 |
| `test/built-ins/Map` | 133 |

## Integrity

All 249 batch results present, SHA-consistent, no crash markers, harness smoke passed in every job, and every `moon test` failure is a `full-gap:` case.

The complete failing list is `full_parallel_failures.json` (23763 entries).
