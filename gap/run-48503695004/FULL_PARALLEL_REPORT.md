# Full test262 — parallel run result

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, path-level index, nothing dropped)
- Batches executed: **25 / 25** in one workflow run
- Measured: **29750** cases; passed **19334**, failed **10416** (64.99%)
- Excluded by integrity gate: **0** batches / **0** cases (OOM or truncated — never counted as passes)
- Wall clock: **193.7 s** → **153.6 cases/s**
- Old single-batch baseline: **13.2 cases/s** → **11.6× throughput**

Speed comes from four measured changes, not from a smaller suite:

| Lever | Source |
| --- | --- |
| 25 batches in one matrix run | GitHub Actions matrix, 256-job limit |
| `moon test --release` + wasm-opt -O2 | MoonBit commands.html / wasm build docs |
| `MOON_WASM_NEW_ALLOCATOR=1` (TLSF) | MoonBit wasm build docs |
| 1 codeload tarball instead of 108 per-blob API calls | workflow step 2 |
| `-p`/`-f` run only the generated file | MoonBit commands.html |

## Failing cases by observed result

| Observed | Count |
| --- | ---: |
| `THROW:Test262Error:runtime` | 7967 |
| `THROW:Error:runtime` | 576 |
| `THROW:TypeError:runtime` | 845 |
| `THROW:SyntaxError:parse` | 731 |
| `THROW:ReferenceError:runtime` | 242 |
| `THROW:RangeError:runtime` | 10 |
| `THROW:TypeError:resolution` | 2 |
| `OK` | 2 |
| `THROW:InternalError:runtime` | 4 |
| `THROW:SyntaxError:runtime` | 37 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/built-ins/AsyncFunction` | 20 |
| `test/built-ins/Number` | 240 |
| `test/built-ins/Promise` | 198 |
| `test/built-ins/Math` | 256 |
| `test/built-ins/NativeErrors` | 88 |
| `test/language/statements` | 828 |
| `test/built-ins/Error` | 30 |
| `test/built-ins/WeakSet` | 32 |
| `test/language/arguments-object` | 72 |
| `test/language/eval-code` | 156 |
| `test/built-ins/Function` | 258 |
| `test/built-ins/DataView` | 328 |
| `test/built-ins/undefined` | 8 |
| `test/built-ins/Map` | 78 |
| `test/built-ins/WeakMap` | 36 |
| `test/built-ins/ArrayBuffer` | 32 |
| `test/built-ins/parseFloat` | 16 |
| `test/built-ins/parseInt` | 24 |
| `test/language/function-code` | 52 |
| `test/built-ins/Set` | 74 |
| `test/language/global-code` | 11 |
| `test/built-ins/ThrowTypeError` | 9 |
| `test/built-ins/Infinity` | 6 |
| `test/built-ins/NaN` | 6 |
| `test/language/literals` | 112 |
| `test/language/module-code` | 12 |
| `test/language/rest-parameters` | 6 |
| `test/built-ins/MapIteratorPrototype` | 4 |
| `test/built-ins/Proxy` | 4 |
| `test/built-ins/SetIteratorPrototype` | 4 |
| `test/built-ins/eval` | 4 |
| `test/built-ins/isFinite` | 4 |
| `test/built-ins/isNaN` | 4 |
| `test/built-ins/ArrayIteratorPrototype` | 2 |
| `test/built-ins/Date` | 470 |
| `test/built-ins/global` | 18 |
| `test/language/export` | 2 |
| `test/built-ins/JSON` | 68 |
| `test/language/expressions` | 1137 |
| `test/language/computed-property-names` | 58 |

## Integrity

All 25 batch results present, SHA-consistent, no crash markers, harness smoke passed in every job, and every `moon test` failure is a `full-gap:` case.

The complete failing list is `full_parallel_failures.json` (10416 entries).
