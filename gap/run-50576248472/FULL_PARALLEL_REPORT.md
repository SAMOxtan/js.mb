# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **249 / 249** in one workflow run
- Measured: **89403** cases; passed **81173**, failed **8230** (90.79%)
- Charter denominator: **89403**; measured **89403** (COMPLETE)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **829.2 s** → **107.8 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **8.2× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 38145 | 40984 | 2839 |
| `built-ins` | 41672 | 46826 | 5154 |
| `annexB` | 1141 | 1376 | 235 |
| `harness` | 215 | 217 | 2 |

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
| `THROW:Test262Error:runtime` | 6698 |
| `THROW:TypeError:runtime` | 552 |
| `THROW:RangeError:runtime` | 167 |
| `THROW:SyntaxError:parse` | 239 |
| `THROW:ReferenceError:runtime` | 148 |
| `OK` | 8 |
| `THROW:Error:runtime` | 324 |
| `THROW:SyntaxError:runtime` | 52 |
| `THROW:SyntaxError:resolution` | 28 |
| `THROW:InternalError:runtime` | 6 |
| `THROW:TypeError:resolution` | 6 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 1278 |
| `test/built-ins/TypedArray` | 270 |
| `test/language/statements` | 880 |
| `test/built-ins/Temporal` | 1322 |
| `test/language/module-code` | 195 |
| `test/built-ins/TypedArrayConstructors` | 140 |
| `test/built-ins/WeakMap` | 58 |
| `test/language/import` | 164 |
| `test/language/global-code` | 30 |
| `test/language/types` | 24 |
| `test/built-ins/WeakSet` | 36 |
| `test/language/comments` | 8 |
| `test/built-ins/parseInt` | 14 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/language/eval-code` | 81 |
| `test/built-ins/Uint8Array` | 46 |
| `test/language/literals` | 34 |
| `test/language/function-code` | 46 |
| `test/built-ins/global` | 4 |
| `test/built-ins/decodeURIComponent` | 6 |
| `test/language/computed-property-names` | 20 |
| `test/language/arguments-object` | 47 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/undefined` | 3 |
| `test/built-ins/ThrowTypeError` | 9 |
| `test/built-ins/parseFloat` | 8 |
| `test/language/destructuring` | 5 |
| `test/built-ins/encodeURI` | 4 |
| `test/built-ins/RegExp` | 295 |
| `test/language/statementList` | 15 |
| `test/built-ins/WeakRef` | 12 |
| `test/built-ins/Object` | 301 |
| `test/built-ins/Proxy` | 162 |
| `test/built-ins/Iterator` | 234 |
| `test/built-ins/Map` | 40 |
| `test/built-ins/JSON` | 114 |
| `test/built-ins/Promise` | 119 |
| `test/built-ins/Set` | 108 |
| `test/built-ins/ShadowRealm` | 54 |
| `test/built-ins/String` | 176 |

## Integrity

All 249 batch results present, SHA-consistent, no crash markers, harness smoke passed in every job, and every `moon test` failure is a `full-gap:` case.

The complete failing list is `full_parallel_failures.json` (8230 entries).
