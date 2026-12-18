# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **244 / 249** in one workflow run
- Measured: **85443** cases; passed **74587**, failed **10856** (87.29%)
- Charter denominator: **89403**; measured **85443** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **935.4 s** → **91.3 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **6.9× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 36502 | 40164 | 3662 |
| `built-ins` | 37032 | 43841 | 6809 |
| `annexB` | 841 | 1226 | 385 |
| `harness` | 212 | 212 | 0 |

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
| `THROW:Test262Error:runtime` | 7876 |
| `THROW:TypeError:runtime` | 1301 |
| `THROW:RangeError:runtime` | 371 |
| `THROW:SyntaxError:parse` | 379 |
| `THROW:ReferenceError:runtime` | 280 |
| `OK` | 8 |
| `THROW:Error:runtime` | 481 |
| `THROW:SyntaxError:resolution` | 31 |
| `THROW:SyntaxError:runtime` | 111 |
| `THROW:InternalError:runtime` | 10 |
| `THROW:TypeError:resolution` | 6 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 1662 |
| `test/built-ins/TypedArray` | 361 |
| `test/built-ins/Temporal` | 2000 |
| `test/language/statements` | 1222 |
| `test/language/module-code` | 244 |
| `test/built-ins/TypedArrayConstructors` | 191 |
| `test/built-ins/WeakMap` | 57 |
| `test/language/eval-code` | 93 |
| `test/language/import` | 175 |
| `test/language/global-code` | 34 |
| `test/language/types` | 22 |
| `test/built-ins/WeakSet` | 36 |
| `test/language/comments` | 6 |
| `test/built-ins/parseInt` | 14 |
| `test/built-ins/Uint8Array` | 44 |
| `test/language/literals` | 42 |
| `test/language/function-code` | 46 |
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
| `test/built-ins/RegExp` | 474 |
| `test/language/statementList` | 15 |
| `test/built-ins/WeakRef` | 14 |
| `test/built-ins/Object` | 328 |
| `test/built-ins/Map` | 76 |
| `test/built-ins/Proxy` | 199 |
| `test/built-ins/Iterator` | 247 |
| `test/built-ins/Promise` | 181 |
| `test/built-ins/Set` | 147 |
| `test/built-ins/JSON` | 123 |
| `test/built-ins/ShadowRealm` | 57 |
| `test/built-ins/String` | 200 |
| `test/built-ins/Symbol` | 64 |

## Integrity

**FAILED**
- missing batches: [224, 225, 238, 239, 248]

The complete failing list is `full_parallel_failures.json` (10856 entries).
