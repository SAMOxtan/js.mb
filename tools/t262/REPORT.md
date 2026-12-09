# test262 conformance report

- Official commit: `d13898713a32f2078d86b3248e03c3dd5bd8fbcd`
- Source: https://github.com/tc39/test262/tree/d13898713a32f2078d86b3248e03c3dd5bd8fbcd
- Expanded executions (strict/noStrict double run): **1526**
- Skipped (unsupported goals/features): **89**
- Executed in this build: **1437**
- Passed: **1437**  Failed: **0**  Pass rate: **100.0%**
- `moon test` totals: 3148 tests, 2723 passed, 425 failed
- Engine regression tests (non-t262) failed: **0**
- Metamorphic differential divergences: **0**
- Metamorphic corpus: 345 variants, oracle-verified (`c7f701f810de84f6`, 345 observations, 0 divergences)
- `moon test` executed: **3148** (required >= emitted 1437): **OK**

## Per-directory results

| Directory | Executed | Failed | Pass |
| --- | ---: | ---: | ---: |
| `test/language/asi` | 204 | 0 | 100.0% |
| `test/language/comments` | 44 | 0 | 100.0% |
| `test/language/directive-prologue` | 57 | 0 | 100.0% |
| `test/language/future-reserved-words` | 85 | 0 | 100.0% |
| `test/language/identifiers` | 453 | 0 | 100.0% |
| `test/language/line-terminators` | 82 | 0 | 100.0% |
| `test/language/literals/numeric` | 175 | 0 | 100.0% |
| `test/language/literals/string` | 128 | 0 | 100.0% |
| `test/language/punctuators` | 22 | 0 | 100.0% |
| `test/language/reserved-words` | 53 | 0 | 100.0% |
| `test/language/white-space` | 134 | 0 | 100.0% |

## Skip reasons

- 82 — requires full Unicode ID_Start/ID_Continue property tables and private class fields (12.7.1/15.7)
- 5 — raw flag: test controls its own strict mode
- 2 — declared includes file is not part of this snapshot

## Missing capabilities

- `unicode-property-tables+private-class-fields` — 82 case(s)
- `raw-goal` — 5 case(s)
- `missing-include` — 2 case(s)

Skips are frozen by `skip_baseline.json`; adding a skip requires an
explicit baseline update and fails the CI verify step.
A skipped case is neither a pass nor a failure.


## Metamorphic differential divergences

None — all generated equivalence classes agree.


## Failed cases

None.

## Known limitations

All 1437 emitted official cases pass; the remaining 89 expanded cases are
explicit skips, not silent drops: 82 Unicode ID_Start/ID_Continue table
cases (require exact Unicode property tables plus private class fields,
12.7.1/15.7), 5 raw-flag tests and 2 tests whose includes file is
outside this snapshot. Module goals (16.2) are implemented: the
snapshot's module-goal case runs the real ParseModule → Link →
Evaluate graph, and 56 whole-graph four-tuple cases are verified
against Node vm.SourceTextModule. Full conformance also needs
13–17 runtime semantics: Reference Records, Completion Records with
UpdateEmpty, TDZ/var hoisting, descriptors and generators/jobs. A
failing case is an unimplemented normative requirement, not a runner
error.

Reproduce:

```sh
python3 tools/t262/run.py --summary
python3 tools/t262/run.py --emit src/host/t262_generated_wbtest.mbt --limit 0
moon test 2>&1 | tee /tmp/moon-test.log
python3 tools/t262/run.py --report-from-log /tmp/moon-test.log --write-report tools/t262/REPORT.md
```
