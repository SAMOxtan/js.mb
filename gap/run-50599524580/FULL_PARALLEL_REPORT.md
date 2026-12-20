# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **249 / 249** in one workflow run
- Measured: **89403** cases; passed **81934**, failed **7469** (91.65%)
- Charter denominator: **89403**; measured **89403** (COMPLETE)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **948.0 s** → **94.3 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **7.2× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 38400 | 40984 | 2584 |
| `built-ins` | 42174 | 46826 | 4652 |
| `annexB` | 1145 | 1376 | 231 |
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
| `THROW:Test262Error:runtime` | 5989 |
| `THROW:TypeError:runtime` | 509 |
| `THROW:RangeError:runtime` | 159 |
| `THROW:SyntaxError:parse` | 239 |
| `THROW:ReferenceError:runtime` | 148 |
| `OK` | 8 |
| `THROW:Error:runtime` | 324 |
| `THROW:SyntaxError:runtime` | 51 |
| `THROW:SyntaxError:resolution` | 28 |
| `THROW:InternalError:runtime` | 6 |
| `THROW:TypeError:resolution` | 6 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 1074 |
| `test/built-ins/TypedArray` | 270 |
| `test/language/statements` | 831 |
| `test/language/module-code` | 195 |
| `test/built-ins/Temporal` | 971 |
| `test/built-ins/TypedArrayConstructors` | 116 |
| `test/built-ins/WeakMap` | 58 |
| `test/language/import` | 163 |
| `test/language/global-code` | 30 |
| `test/language/types` | 24 |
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
| `test/language/computed-property-names` | 20 |
| `test/language/arguments-object` | 47 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/undefined` | 3 |
| `test/built-ins/ThrowTypeError` | 9 |
| `test/built-ins/parseFloat` | 8 |
| `test/language/destructuring` | 5 |
| `test/built-ins/encodeURI` | 4 |
| `test/built-ins/RegExp` | 292 |
| `test/language/statementList` | 15 |
| `test/built-ins/WeakRef` | 12 |
| `test/built-ins/Object` | 298 |
| `test/built-ins/Proxy` | 161 |
| `test/built-ins/Map` | 40 |
| `test/built-ins/Iterator` | 191 |
| `test/built-ins/JSON` | 114 |
| `test/built-ins/Promise` | 117 |
| `test/built-ins/Set` | 105 |
| `test/built-ins/ShadowRealm` | 54 |
| `test/built-ins/String` | 174 |

## Integrity

All 249 batch results present, SHA-consistent, no crash markers, harness smoke passed in every job, and every `moon test` failure is a `full-gap:` case.

The complete failing list is `full_parallel_failures.json` (7469 entries).
