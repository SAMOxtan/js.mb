# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **151 / 249** in one workflow run
- Measured: **30349** cases; passed **27977**, failed **2372** (92.18%)
- Charter denominator: **89403**; measured **30349** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **452.4 s** → **67.1 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **5.1× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 23047 | 24866 | 1819 |
| `built-ins` | 4813 | 5364 | 551 |
| `harness` | 117 | 119 | 2 |
| `annexB` | **MISSING — cases were dropped** | — | — |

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
| `THROW:Test262Error:runtime` | 1715 |
| `THROW:TypeError:runtime` | 201 |
| `THROW:RangeError:runtime` | 28 |
| `THROW:SyntaxError:parse` | 134 |
| `THROW:ReferenceError:runtime` | 86 |
| `OK` | 5 |
| `THROW:Error:runtime` | 170 |
| `THROW:SyntaxError:runtime` | 12 |
| `THROW:SyntaxError:resolution` | 18 |
| `THROW:InternalError:runtime` | 2 |
| `THROW:TypeError:resolution` | 1 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 837 |
| `test/built-ins/TypedArray` | 163 |
| `test/language/statements` | 520 |
| `test/language/module-code` | 132 |
| `test/built-ins/Temporal` | 118 |
| `test/built-ins/TypedArrayConstructors` | 105 |
| `test/built-ins/WeakMap` | 44 |
| `test/language/import` | 122 |
| `test/language/global-code` | 27 |
| `test/language/types` | 10 |
| `test/built-ins/WeakSet` | 16 |
| `test/language/comments` | 1 |
| `test/built-ins/parseInt` | 6 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/language/eval-code` | 52 |
| `test/built-ins/Uint8Array` | 38 |
| `test/language/literals` | 28 |
| `test/language/function-code` | 27 |
| `test/built-ins/global` | 2 |
| `test/built-ins/decodeURIComponent` | 6 |
| `test/language/computed-property-names` | 20 |
| `test/language/arguments-object` | 31 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/undefined` | 3 |
| `test/built-ins/ThrowTypeError` | 9 |
| `test/built-ins/parseFloat` | 8 |
| `test/language/destructuring` | 5 |
| `test/built-ins/encodeURI` | 4 |
| `test/built-ins/RegExp` | 16 |
| `test/language/statementList` | 5 |
| `test/built-ins/Proxy` | 4 |
| `test/built-ins/Object` | 2 |
| `test/built-ins/JSON` | 1 |
| `test/built-ins/Math` | 1 |
| `test/built-ins/Number` | 1 |
| `test/built-ins/Set` | 1 |
| `test/built-ins/ShadowRealm` | 1 |
| `test/built-ins/SharedArrayBuffer` | 1 |
| `test/built-ins/String` | 1 |

## Integrity

**FAILED**
- missing batches: [150, 151, 152, 153, 154, 155, 156, 157, 158, 159, 160, 161, 162, 164, 165, 166, 167, 168, 169, 170, 171, 172, 173, 174, 175, 176, 177, 178, 179, 180, 181, 182, 183, 184, 185, 186, 187, 188, 189, 190, 191, 192, 193, 194, 195, 196, 197, 198, 199, 200, 201, 202, 203, 204, 205, 206, 207, 208, 209, 210, 211, 212, 213, 214, 215, 216, 217, 218, 219, 220, 221, 222, 223, 224, 225, 226, 227, 228, 229, 230, 231, 232, 233, 234, 235, 236, 237, 238, 239, 240, 241, 242, 243, 244, 245, 246, 247, 248]

The complete failing list is `full_parallel_failures.json` (2372 entries).
