# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **235 / 249** in one workflow run
- Measured: **78316** cases; passed **68942**, failed **9374** (88.03%)
- Charter denominator: **89403**; measured **78316** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **742.8 s** → **105.4 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **8.0× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 35431 | 38688 | 3257 |
| `built-ins` | 32651 | 38468 | 5817 |
| `annexB` | 657 | 957 | 300 |
| `harness` | 203 | 203 | 0 |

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
| `THROW:Test262Error:runtime` | 6847 |
| `THROW:TypeError:runtime` | 1157 |
| `THROW:RangeError:runtime` | 300 |
| `THROW:SyntaxError:parse` | 257 |
| `THROW:ReferenceError:runtime` | 226 |
| `OK` | 8 |
| `THROW:Error:runtime` | 388 |
| `THROW:SyntaxError:runtime` | 145 |
| `THROW:SyntaxError:resolution` | 28 |
| `THROW:InternalError:runtime` | 10 |
| `THROW:TypeError:resolution` | 6 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 1503 |
| `test/built-ins/TypedArray` | 343 |
| `test/built-ins/Temporal` | 1714 |
| `test/language/statements` | 1058 |
| `test/language/module-code` | 207 |
| `test/built-ins/TypedArrayConstructors` | 187 |
| `test/built-ins/WeakMap` | 57 |
| `test/language/import` | 169 |
| `test/language/global-code` | 27 |
| `test/language/types` | 22 |
| `test/built-ins/WeakSet` | 34 |
| `test/language/comments` | 2 |
| `test/built-ins/parseInt` | 10 |
| `test/language/eval-code` | 77 |
| `test/built-ins/Uint8Array` | 44 |
| `test/language/literals` | 32 |
| `test/language/function-code` | 45 |
| `test/built-ins/global` | 4 |
| `test/built-ins/decodeURIComponent` | 6 |
| `test/language/computed-property-names` | 32 |
| `test/language/arguments-object` | 47 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/undefined` | 3 |
| `test/built-ins/ThrowTypeError` | 11 |
| `test/built-ins/parseFloat` | 8 |
| `test/language/destructuring` | 7 |
| `test/built-ins/encodeURI` | 4 |
| `test/built-ins/RegExp` | 414 |
| `test/language/statementList` | 15 |
| `test/built-ins/WeakRef` | 14 |
| `test/built-ins/Object` | 295 |
| `test/built-ins/Map` | 62 |
| `test/built-ins/Proxy` | 183 |
| `test/built-ins/Iterator` | 221 |
| `test/built-ins/Set` | 127 |
| `test/built-ins/JSON` | 112 |
| `test/built-ins/Promise` | 139 |
| `test/built-ins/ShadowRealm` | 55 |
| `test/built-ins/String` | 163 |
| `test/built-ins/Math` | 81 |

## Integrity

**FAILED**
- missing batches: [203, 224, 225, 238, 239, 240, 241, 242, 243, 244, 245, 246, 247, 248]

The complete failing list is `full_parallel_failures.json` (9374 entries).
