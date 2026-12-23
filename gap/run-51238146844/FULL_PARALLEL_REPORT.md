# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **249 / 249** in one workflow run
- Measured: **74786** cases; passed **72419**, failed **2367** (96.83%)
- Charter denominator: **89403**; measured **74786** (INCOMPLETE — integrity exclusions or missing batches)
- Charter exclusions (rule 3, the ONLY two allowed): intl402 6842, staging 2769
- Excluded by integrity gate: **45** batches / **14617** cases (OOM or truncated — never counted as passes)
- Wall clock: **4169.6 s** → **17.9 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **1.4× throughput**

## Charter per-area result (rule 4 / rule 5)

Totals count integrity-clean batches ONLY, so `Total` summed over 
areas equals `Measured` above; excluded batches are never mixed in.

| Area | Passed | Total | Failed |
| --- | ---: | ---: | ---: |
| `language` | 32388 | 33574 | 1186 |
| `built-ins` | 38749 | 39811 | 1062 |
| `annexB` | 1112 | 1229 | 117 |
| `harness` | 170 | 172 | 2 |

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
| `THROW:Test262Error:runtime` | 1557 |
| `THROW:TypeError:runtime` | 221 |
| `THROW:SyntaxError:parse` | 189 |
| `THROW:ReferenceError:runtime` | 124 |
| `OK` | 5 |
| `THROW:Error:runtime` | 219 |
| `THROW:RangeError:runtime` | 19 |
| `THROW:SyntaxError:resolution` | 21 |
| `THROW:InternalError:runtime` | 4 |
| `THROW:URIError:runtime` | 2 |
| `THROW:TypeError:resolution` | 2 |
| `THROW:SyntaxError:runtime` | 4 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/module-code` | 162 |
| `test/built-ins/Temporal` | 201 |
| `test/built-ins/TypedArrayConstructors` | 26 |
| `test/language/expressions` | 321 |
| `test/language/import` | 134 |
| `test/language/global-code` | 26 |
| `test/language/statements` | 405 |
| `test/language/types` | 4 |
| `test/language/comments` | 6 |
| `test/harness/testIntl-getLocaleBaseName.js` | 2 |
| `test/language/literals` | 11 |
| `test/language/function-code` | 14 |
| `test/language/eval-code` | 54 |
| `test/built-ins/decodeURIComponent` | 2 |
| `test/language/arguments-object` | 34 |
| `test/language/rest-parameters` | 2 |
| `test/built-ins/undefined` | 1 |
| `test/built-ins/ThrowTypeError` | 3 |
| `test/built-ins/TypedArray` | 14 |
| `test/language/destructuring` | 5 |
| `test/built-ins/RegExp` | 136 |
| `test/built-ins/Proxy` | 37 |
| `test/built-ins/Number` | 3 |
| `test/built-ins/Object` | 41 |
| `test/built-ins/String` | 35 |
| `test/built-ins/Math` | 41 |
| `test/built-ins/ShadowRealm` | 34 |
| `test/built-ins/Symbol` | 4 |
| `test/built-ins/Promise` | 34 |
| `test/language/directive-prologue` | 4 |
| `test/built-ins/NaN` | 1 |
| `test/language/export` | 2 |
| `test/built-ins/RegExpStringIteratorPrototype` | 8 |
| `test/built-ins/Iterator` | 33 |
| `test/built-ins/Map` | 6 |
| `test/built-ins/decodeURI` | 2 |
| `test/built-ins/Reflect` | 10 |
| `test/built-ins/Atomics` | 174 |
| `test/annexB/language` | 102 |
| `test/built-ins/Array` | 66 |

## Integrity

**FAILED**
- batch 1: no Total tests line (run did not finish)
- batch 8: no Total tests line (run did not finish)
- batch 9: no Total tests line (run did not finish)
- batch 15: no Total tests line (run did not finish)
- batch 16: no Total tests line (run did not finish)
- batch 17: no Total tests line (run did not finish)
- batch 24: no Total tests line (run did not finish)
- batch 25: no Total tests line (run did not finish)
- batch 31: no Total tests line (run did not finish)
- batch 41: no Total tests line (run did not finish)
- batch 96: no Total tests line (run did not finish)
- batch 97: no Total tests line (run did not finish)
- batch 101: no Total tests line (run did not finish)
- batch 102: no Total tests line (run did not finish)
- batch 106: no Total tests line (run did not finish)
- batch 116: no Total tests line (run did not finish)
- batch 117: no Total tests line (run did not finish)
- batch 124: no Total tests line (run did not finish)
- batch 125: no Total tests line (run did not finish)
- batch 128: no Total tests line (run did not finish)
- batch 130: no Total tests line (run did not finish)
- batch 131: no Total tests line (run did not finish)
- batch 132: no Total tests line (run did not finish)
- batch 133: no Total tests line (run did not finish)
- batch 152: no Total tests line (run did not finish)
- batch 153: no Total tests line (run did not finish)
- batch 154: no Total tests line (run did not finish)
- batch 155: no Total tests line (run did not finish)
- batch 156: no Total tests line (run did not finish)
- batch 157: no Total tests line (run did not finish)
- batch 160: no Total tests line (run did not finish)
- batch 161: no Total tests line (run did not finish)
- batch 166: no Total tests line (run did not finish)
- batch 167: no Total tests line (run did not finish)
- batch 178: no Total tests line (run did not finish)
- batch 179: no Total tests line (run did not finish)
- batch 181: no Total tests line (run did not finish)
- batch 182: no Total tests line (run did not finish)
- batch 183: no Total tests line (run did not finish)
- batch 184: no Total tests line (run did not finish)
- batch 206: no Total tests line (run did not finish)
- batch 209: no Total tests line (run did not finish)
- batch 210: no Total tests line (run did not finish)
- batch 222: no Total tests line (run did not finish)
- batch 223: no Total tests line (run did not finish)

The complete failing list is `full_parallel_failures.json` (2367 entries).
