# Full test262 gap report

- Official commit: `e6c3a0141f64e746b0df54f69dba7cd17791337f` (whole tree, not a curated subset)
- Source: https://codeload.github.com/tc39/test262/tar.gz/e6c3a0141f64e746b0df54f69dba7cd17791337f
- `.js` files in archive: **54319**; test files: **54276**; harness files: **43**
- Expanded executions (INTERPRETING.md strict/goal rules): **99195**
- Index digest: `b64ecb367ced3cd3`

## Why the denominator is not a pass rate

Every official file is present in `full_index.json.gz`. Nothing is
silently dropped. Each expanded execution belongs to exactly one tier:

| Tier | Count | Meaning |
| --- | ---: | --- |
| `feature_gate` | 50663 | proposal feature detection not wired yet |
| `engine_exec` | 29778 | run against the engine; failures are real gaps |
| `out_of_scope` | 11369 | ECMA-402 / annexB / staging (COMPAT.md non-goal) |
| `runner_contract` | 6701 | INTERPRETING.md capability the host harness lacks |
| `fixture` | 588 | _FIXTURE file, not a standalone test |
| `engineering` | 96 | source exceeds the moonc string-literal limit |

## Execution queue

- `engine_exec` total: **29778** executions in **25** batches of 1200.
- Currently executed: **batch 0**, 1200 stratified cases (every
  executable area represented, not the largest directory only).
- Batches 1..24 are queued; each is one `--emit-batch N` + `moon test`.

## Batch 0 — real results

- Harness compatibility smoke test: **PASS**
- Passed: **775 / 1200** (64.6%); failing: **425**
- `moon test` totals: {'total': 3148, 'passed': 2723, 'failed': 425}

Failing cases are **not** CI build failures. They are the implementation
backlog. `tools/t262/run.py` explicitly excludes the `full-gap:` prefix
from its engine-regression gate; `full_gap.py --verify` instead asserts
that the reported failure count matches this run, so a gap can never
be silently forgotten.

### Failing cases by area

| Area | Failing |
| --- | ---: |
| `test/built-ins/ThrowTypeError` | 21 |
| `test/language/function-code` | 21 |
| `test/built-ins/DataView` | 19 |
| `test/language/computed-property-names` | 19 |
| `test/built-ins/Promise` | 17 |
| `test/built-ins/SetIteratorPrototype` | 16 |
| `test/built-ins/AsyncFunction` | 15 |
| `test/built-ins/NativeErrors` | 15 |
| `test/built-ins/Number` | 15 |
| `test/built-ins/Error` | 14 |
| `test/built-ins/Map` | 14 |
| `test/built-ins/WeakSet` | 13 |
| `test/language/arguments-object` | 13 |
| `test/built-ins/MapIteratorPrototype` | 12 |
| `test/built-ins/eval` | 12 |
| `test/built-ins/WeakMap` | 12 |
| `test/built-ins/Math` | 11 |
| `test/language/statements` | 11 |
| `test/built-ins/undefined` | 10 |
| `test/language/eval-code` | 9 |
| `test/built-ins/Set` | 9 |
| `test/language/global-code` | 9 |
| `test/built-ins/Infinity` | 8 |
| `test/built-ins/NaN` | 8 |
| `test/language/rest-parameters` | 8 |
| `test/language/identifier-resolution` | 8 |
| `test/language/expressions` | 8 |
| `test/language/module-code` | 8 |
| `test/built-ins/parseFloat` | 8 |
| `test/built-ins/parseInt` | 8 |
| `test/built-ins/Function` | 7 |
| `test/built-ins/ArrayBuffer` | 7 |
| `test/built-ins/isFinite` | 6 |
| `test/built-ins/isNaN` | 6 |
| `test/language/literals` | 6 |
| `test/built-ins/Date` | 5 |
| `test/built-ins/Proxy` | 4 |
| `test/built-ins/Object` | 3 |
| `test/built-ins/ArrayIteratorPrototype` | 2 |
| `test/built-ins/global` | 2 |

### Failing cases by expected outcome

| Expected | Count |
| --- | ---: |
| `OK` | 397 |
| `THROW:SyntaxError:parse` | 25 |
| `THROW:SyntaxError:runtime` | 2 |
| `THROW:ReferenceError:runtime` | 1 |

### Failing cases by observed result

This is the actionable view: which engine capability produced the
wrong outcome (assertion failure, missing built-in, parse rejection).

| Observed | Count |
| --- | ---: |
| `THROW:Test262Error:runtime` | 188 |
| `THROW:TypeError:runtime` | 147 |
| `THROW:SyntaxError:parse` | 47 |
| `THROW:Error:runtime` | 24 |
| `THROW:ReferenceError:runtime` | 12 |
| `OK` | 3 |
| `THROW:RangeError:runtime` | 2 |
| `THROW:TypeError:resolution` | 2 |

## Interpretation discipline

- A `runner_contract` case is NOT evidence that the engine is wrong.
  Promote it only after the corresponding host capability exists.
- A `feature_gate` case needs feature detection before execution; the
  feature name is recorded in `full_index.json.gz`.
- `out_of_scope` is a declared architectural boundary, not a bug.
- The 1437/1437 snapshot result in `REPORT.md` remains a separate,
  frozen regression baseline. This report does not supersede it.

Reproduce:

```sh
curl -sSL https://codeload.github.com/tc39/test262/tar.gz/e6c3a0141f64e746b0df54f69dba7cd17791337f -o /tmp/t262.tar.gz
python3 tools/t262/full_gap.py --archive /tmp/t262.tar.gz --build
python3 tools/t262/full_gap.py --archive /tmp/t262.tar.gz --emit-batch 0
moon test 2>&1 | tee /tmp/moon-test.log
python3 tools/t262/full_gap.py --failures-from-log /tmp/moon-test.log
python3 tools/t262/full_gap.py --verify
```
