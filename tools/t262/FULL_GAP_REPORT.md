# Full test262 — single CI job, all batches, sequential

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree)
- CI run: `49194798496` — results derived from THIS run's `moon test` logs
- Official test files: **54276**; expanded executions: **99014**
- Tier: `engine_exec` **89403** executions across **75** batches, run in order in ONE job

## Result

- Batches completed: **75 / 75**
- Executed: **89403 / 89403** engine_exec cases; passed: **62638 / 89403** (70.1%); failing: **26765**
- Harness smoke test: **PASS in every batch**

## Failing cases by observed result

| Observed | Count |
| --- | ---: |
| `THROW:Test262Error:runtime` | 17448 |
| `THROW:SyntaxError:parse` | 2315 |
| `THROW:TypeError:runtime` | 4266 |
| `THROW:SyntaxError:runtime` | 77 |
| `THROW:RangeError:runtime` | 531 |
| `THROW:ReferenceError:runtime` | 728 |
| `THROW:TypeError:resolution` | 409 |
| `THROW:Error:runtime` | 980 |
| `OK` | 5 |
| `THROW:InternalError:runtime` | 4 |
| `THROW:URIError:runtime` | 2 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/language/expressions` | 3472 |
| `test/built-ins/Temporal` | 3440 |
| `test/built-ins/RegExp` | 2205 |
| `test/language/statements` | 2192 |
| `test/built-ins/Array` | 2063 |
| `test/built-ins/TypedArray` | 1908 |
| `test/built-ins/Object` | 1262 |
| `test/built-ins/String` | 1141 |
| `test/built-ins/TypedArrayConstructors` | 752 |
| `test/built-ins/Iterator` | 746 |
| `test/built-ins/Atomics` | 519 |
| `test/built-ins/Proxy` | 495 |
| `test/built-ins/DataView` | 488 |
| `test/built-ins/Promise` | 436 |
| `test/language/module-code` | 398 |
| `test/annexB/built-ins` | 382 |
| `test/annexB/language` | 363 |
| `test/built-ins/Set` | 358 |
| `test/built-ins/Function` | 336 |
| `test/built-ins/ArrayBuffer` | 334 |
| `test/language/eval-code` | 289 |
| `test/language/literals` | 265 |
| `test/built-ins/Reflect` | 212 |
| `test/language/import` | 212 |
| `test/built-ins/DisposableStack` | 186 |
| `test/built-ins/AsyncDisposableStack` | 179 |
| `test/built-ins/SharedArrayBuffer` | 156 |
| `test/built-ins/JSON` | 156 |
| `test/built-ins/Map` | 133 |
| `test/built-ins/ShadowRealm` | 128 |
| `test/built-ins/Math` | 118 |
| `test/built-ins/Error` | 108 |
| `test/built-ins/WeakMap` | 95 |
| `test/built-ins/Number` | 86 |
| `test/built-ins/Date` | 78 |
| `test/built-ins/BigInt` | 76 |
| `test/built-ins/Symbol` | 72 |
| `test/built-ins/Uint8Array` | 60 |
| `test/built-ins/NativeErrors` | 58 |
| `test/language/arguments-object` | 56 |

## Per-batch completion

| Batch | Tests | Failed | Status |
| ---: | ---: | ---: | --- |
| 0 | 4043 | 381 | ok |
| 1 | 4043 | 461 | ok |
| 2 | 4043 | 412 | ok |
| 3 | 4043 | 413 | ok |
| 4 | 4043 | 430 | ok |
| 5 | 4043 | 466 | ok |
| 6 | 4043 | 446 | ok |
| 7 | 4043 | 467 | ok |
| 8 | 4043 | 523 | ok |
| 9 | 4043 | 523 | ok |
| 10 | 4043 | 456 | ok |
| 11 | 4043 | 476 | ok |
| 12 | 4043 | 481 | ok |
| 13 | 4043 | 405 | ok |
| 14 | 4043 | 454 | ok |
| 15 | 4043 | 474 | ok |
| 16 | 4043 | 453 | ok |
| 17 | 4043 | 457 | ok |
| 18 | 4043 | 452 | ok |
| 19 | 4043 | 432 | ok |
| 20 | 4043 | 477 | ok |
| 21 | 4043 | 422 | ok |
| 22 | 4043 | 463 | ok |
| 23 | 4043 | 589 | ok |
| 24 | 4043 | 462 | ok |
| 25 | 4043 | 430 | ok |
| 26 | 4043 | 558 | ok |
| 27 | 4043 | 553 | ok |
| 28 | 4043 | 524 | ok |
| 29 | 4043 | 569 | ok |
| 30 | 4043 | 464 | ok |
| 31 | 4043 | 490 | ok |
| 32 | 4043 | 260 | ok |
| 33 | 4043 | 305 | ok |
| 34 | 4043 | 367 | ok |
| 35 | 4043 | 373 | ok |
| 36 | 4043 | 363 | ok |
| 37 | 4043 | 349 | ok |
| 38 | 4043 | 319 | ok |
| 39 | 4043 | 461 | ok |
| 40 | 4043 | 398 | ok |
| 41 | 4043 | 387 | ok |
| 42 | 4043 | 277 | ok |
| 43 | 4043 | 327 | ok |
| 44 | 4043 | 188 | ok |
| 45 | 4043 | 192 | ok |
| 46 | 4043 | 175 | ok |
| 47 | 4043 | 218 | ok |
| 48 | 4043 | 256 | ok |
| 49 | 4043 | 368 | ok |
| 50 | 4043 | 311 | ok |
| 51 | 4043 | 312 | ok |
| 52 | 4043 | 248 | ok |
| 53 | 4043 | 272 | ok |
| 54 | 4043 | 162 | ok |
| 55 | 4043 | 165 | ok |
| 56 | 4043 | 210 | ok |
| 57 | 4043 | 235 | ok |
| 58 | 4043 | 503 | ok |
| 59 | 4043 | 331 | ok |
| 60 | 4043 | 147 | ok |
| 61 | 4043 | 220 | ok |
| 62 | 4043 | 198 | ok |
| 63 | 4043 | 185 | ok |
| 64 | 4043 | 354 | ok |
| 65 | 4043 | 381 | ok |
| 66 | 4043 | 63 | ok |
| 67 | 4043 | 387 | ok |
| 68 | 4043 | 171 | ok |
| 69 | 4043 | 143 | ok |
| 70 | 4043 | 309 | ok |
| 71 | 4043 | 217 | ok |
| 72 | 4043 | 59 | ok |
| 73 | 4043 | 315 | ok |
| 74 | 3446 | 245 | ok |

## Discipline

- Every official file is present in `full_index.json.gz`; nothing is dropped.
- `runner_contract` / `feature_gate` / `out_of_scope` tiers are NOT engine failures.
- The frozen 1437-case snapshot remains a separate regression baseline.
- Complete failing inventory: `full_failures_cases.json.gz`.

Reproduce (one job, no matrix):

```sh
curl -sSL https://codeload.github.com/tc39/test262/tar.gz/e6c3a0141f64e746b0df54f69dba7cd17791337f -o /tmp/t262-full.tar.gz
for b in $(seq 0 74); do
  python3 tools/t262/full_gap.py --archive /tmp/t262-full.tar.gz --emit-batch $b
  moon test 2>&1 | tee -a /tmp/jsmb-all-gap.log
done
python3 tools/t262/summarize_all.py /tmp/jsmb-all-gap.log
```
