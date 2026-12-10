# INVALID RESULT — do not use this run's numbers

Run `48452466948` (parallel workflow, 2026-12-10) reported
`17750 / 17750 passed (100%)` and `19.1x throughput`. Those numbers are
fabricated by a measurement bug, not by the engine.

Cause: `moon test -p host -f full_t262_gap_wbtest.mbt` printed
`Warning: no test entry found.` followed by `Total tests: 0, passed: 0,
failed: 0.` The fallback condition only checked for the *label*
`Total tests:`, so zero executions were accepted. `collect` then computed
`passed = 1200 - 0 failures = 1200` for each batch. Every batch JSON here
has `moon_test_totals.total = 0` and an empty-failure digest.

Additional failure: 9 of 25 batch results never landed on ci-status because
concurrent Contents API PUTs reused a stale branch sha; the aggregate step
correctly reported `Integrity: FAILED` with those batches missing.

Fixed in commit `83ebb1a` (branch `fix/parallel-integrity`):
non-zero executed-count guard, hard denominator check in `collect`, and
sha refresh on every publish retry.

The authoritative full-suite result is the sequential single-job run
`48452467119` on `feat/full-test262-gap`, which uses an unfiltered
`moon test` per batch and records per-batch executed totals.
