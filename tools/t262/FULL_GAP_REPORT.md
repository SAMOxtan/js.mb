# Full test262 — single CI job, all batches, sequential

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree)
- CI run: `48452467119` — results derived from THIS run's `moon test` logs
- Official test files: **54276**; expanded executions: **99014**
- Tier: `engine_exec` **29750** executions across **25** batches, run in order in ONE job

## Result

- Batches completed: **19 / 25**  ⚠ truncated: [2, 10, 12, 14, 18, 22]
- Executed: **29750 / 29750** engine_exec cases; passed: **19417 / 29750** (65.3%); failing: **10333**
- Harness smoke test: **PASS in every batch**

## Failing cases by observed result

| Observed | Count |
| --- | ---: |
| `THROW:TypeError:runtime` | 3465 |
| `THROW:Test262Error:runtime` | 5425 |
| `THROW:RangeError:runtime` | 10 |
| `THROW:Error:runtime` | 409 |
| `THROW:SyntaxError:parse` | 794 |
| `THROW:TypeError:resolution` | 2 |
| `THROW:ReferenceError:runtime` | 185 |
| `OK` | 3 |
| `THROW:SyntaxError:runtime` | 40 |

## Failing cases by area (top 40)

| Area | Failing |
| --- | ---: |
| `test/built-ins/Object` | 2303 |
| `test/built-ins/Array` | 2066 |
| `test/language/expressions` | 1096 |
| `test/built-ins/String` | 766 |
| `test/language/statements` | 740 |
| `test/built-ins/Date` | 457 |
| `test/built-ins/RegExp` | 416 |
| `test/built-ins/DataView` | 338 |
| `test/built-ins/Math` | 316 |
| `test/built-ins/Number` | 260 |
| `test/built-ins/Function` | 200 |
| `test/built-ins/Promise` | 190 |
| `test/language/eval-code` | 127 |
| `test/language/literals` | 112 |
| `test/language/function-code` | 99 |
| `test/built-ins/Set` | 98 |
| `test/built-ins/NativeErrors` | 91 |
| `test/built-ins/Map` | 85 |
| `test/built-ins/JSON` | 73 |
| `test/language/arguments-object` | 63 |
| `test/language/computed-property-names` | 54 |
| `test/built-ins/WeakMap` | 35 |
| `test/built-ins/WeakSet` | 34 |
| `test/built-ins/ArrayBuffer` | 29 |
| `test/language/types` | 28 |
| `test/built-ins/parseInt` | 23 |
| `test/built-ins/AsyncFunction` | 20 |
| `test/built-ins/Error` | 20 |
| `test/built-ins/global` | 18 |
| `test/built-ins/parseFloat` | 12 |
| `test/built-ins/decodeURI` | 12 |
| `test/built-ins/decodeURIComponent` | 12 |
| `test/language/global-code` | 11 |
| `test/built-ins/Boolean` | 11 |
| `test/language/block-scope` | 11 |
| `test/language/module-code` | 10 |
| `test/built-ins/ThrowTypeError` | 9 |
| `test/language/rest-parameters` | 8 |
| `test/built-ins/eval` | 8 |
| `test/built-ins/undefined` | 8 |

## Per-batch completion

| Batch | Tests | Failed | Status |
| ---: | ---: | ---: | --- |
| 0 | 3148 | 376 | ok |
| 1 | 3148 | 350 | ok |
| 2 | - | - | TRUNCATED (no Total tests line) |
| 3 | 3148 | 471 | ok |
| 4 | 3148 | 497 | ok |
| 5 | 3148 | 466 | ok |
| 6 | 3148 | 628 | ok |
| 7 | 3148 | 698 | ok |
| 8 | 3148 | 518 | ok |
| 9 | 3148 | 575 | ok |
| 10 | - | - | TRUNCATED (no Total tests line) |
| 11 | 3148 | 684 | ok |
| 12 | - | - | TRUNCATED (no Total tests line) |
| 13 | 3148 | 621 | ok |
| 14 | - | - | TRUNCATED (no Total tests line) |
| 15 | 3148 | 761 | ok |
| 16 | 3148 | 606 | ok |
| 17 | 3148 | 570 | ok |
| 18 | - | - | TRUNCATED (no Total tests line) |
| 19 | 3148 | 711 | ok |
| 20 | 3148 | 505 | ok |
| 21 | 3148 | 718 | ok |
| 22 | - | - | TRUNCATED (no Total tests line) |
| 23 | 3148 | 381 | ok |
| 24 | 2898 | 215 | ok |

## Discipline

- Every official file is present in `full_index.json.gz`; nothing is dropped.
- `runner_contract` / `feature_gate` / `out_of_scope` tiers are NOT engine failures.
- The frozen 1437-case snapshot remains a separate regression baseline.
- Complete failing inventory: `full_failures_cases.json.gz`.

Reproduce (one job, no matrix):

```sh
curl -sSL https://codeload.github.com/tc39/test262/tar.gz/e6c3a0141f64e746b0df54f69dba7cd17791337f -o /tmp/t262-full.tar.gz
for b in $(seq 0 24); do
  python3 tools/t262/full_gap.py --archive /tmp/t262-full.tar.gz --emit-batch $b
  moon test 2>&1 | tee -a /tmp/jsmb-all-gap.log
done
python3 tools/t262/summarize_all.py /tmp/jsmb-all-gap.log
```
