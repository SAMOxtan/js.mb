#!/usr/bin/env python3
"""CI gate: the published report must state ACCURATE coverage.

Reference: jillclimb's conformance/coverage workflows put the acceptance
rule into the build configuration instead of a prose document. Their
published conformance report carries the engine commit, date, upstream
suite revision and per-profile counts; runners such as Zipp/Cruft keep
skips in the denominator. Our charter (STATE.md / verify_charter.py)
already says "counted as failed when the engine or the runner cannot
satisfy it" -- this gate enforces the arithmetic in CI.

    python3 tools/t262/verify_report_accuracy.py full_parallel_failures.json

Exit 0 = honest report; 1 = denominator or coverage was manipulated.
"""
import json
import os
import sys

REQUIRED = (
    "passed", "failures", "total_cases", "charter_denominator",
    "charter_measured", "charter_exclusions", "coverage",
    "measured_pass_rate", "full_index_total", "full_suite_coverage",
    "effective_failures", "unmeasured_as_failed", "excluded_batches",
    "excluded_cases", "missing_chunk_checkpoints",
)


def check(path):
    d = json.load(open(path, encoding="utf-8"))
    bad = []
    for k in REQUIRED:
        if k not in d:
            bad.append("missing field " + k)
    if bad:
        print("  FAIL:", "; ".join(bad))
        return 1
    den = d["charter_denominator"]
    passed = d["passed"]
    measured = d["charter_measured"]
    excl = sum(d["charter_exclusions"].values())

    def near(a, b, eps=0.011):
        return abs(a - b) <= eps

    # jillclimb results.bzl / report/lib.rs `aggregate`: `count == shards`,
    # `seen.len() == count`, and "missing {label} shard {shard}". A run that
    # silently drops a whole shard must not publish a conformance number.
    if d.get("expected_batches", 0) <= 0 or d.get("batches") != d["expected_batches"]:
        bad.append("batches != expected_batches (a shard is missing)")
    for pr in d.get("integrity_problems", []):
        if "missing batches" in pr or "duplicate batch" in pr or "SHA drift" in pr:
            bad.append("integrity: " + pr)
    if d["total_cases"] != measured:
        bad.append("total_cases != charter_measured")
    # jillclimb report/lib.rs: "Check exact IDs, not just a count: an
    # incorrect verdict must not silently remove a different test from the
    # required score." passed + failures must exhaust the measured inventory.
    if d["passed"] + d["failures"] != measured:
        bad.append("passed + failures != charter_measured (verdict lost)")
    unmeasured = max(0, den - measured)
    if d["unmeasured_as_failed"] != unmeasured:
        bad.append("unmeasured_as_failed %r != %d" %
                   (d["unmeasured_as_failed"], unmeasured))
    if d["effective_failures"] != d["failures"] + unmeasured:
        bad.append("effective_failures excludes unmeasured cases")
    cov = 100.0 * passed / den if den else 0.0
    if not near(d["coverage"], cov) or not near(d["pass_rate"], cov):
        bad.append("coverage/pass_rate %.2f is not %.2f (measured-only rate is %s)" %
                   (d["coverage"], cov, d["measured_pass_rate"]))
    full = 100.0 * passed / d["full_index_total"] if d["full_index_total"] else 0.0
    if not near(d["full_suite_coverage"], full):
        bad.append("full_suite_coverage %.2f is not %.2f" %
                   (d["full_suite_coverage"], full))
    if d["full_index_total"] != den + excl:
        bad.append("full_index_total != charter_denominator + exclusions")
    # jillclimb exceptions.bzl / conformance SKILL: only INVALID_TEST with
    # a verified upstream merged correction may leave the required count.
    # Our charter fixes exactly two exclusions; any third prefix is an
    # undeclared removal from the denominator.
    if set(d["charter_exclusions"]) != {"intl402", "staging"}:
        bad.append("undeclared charter exclusion: %s" %
                   sorted(d["charter_exclusions"]))
    # jillclimb conformance SKILL: "Both modes fail on FAIL and XPASS ...
    # An unexpected pass still counts as a raw pass." Our by_expected.OK
    # counts cases whose expectation was NOT OK (the stale-baseline shape).
    # It is already inside `failures`, so it must never be zero-summed away.
    unexpected_pass = d.get("by_expected", {}).get("OK", 0)
    if unexpected_pass and d["failures"] < unexpected_pass:
        bad.append("unexpected pass hidden from failures")
    # jillclimb exceptions.bzl: "exceptions require exact case IDs" and
    # "Review one mismatch. INVALID_TEST also requires a merged correction."
    # known_failures.bzl: "An empty list permits no XFAILs" (theirs are all
    # empty). Any declared exception/known-failure must be an exact ID with
    # a nonempty reason and an exact escaped observation; a wildcard or
    # prefix silently removing cases is an undeclared denominator edit.
    for key in ("exceptions", "disputes"):
        for e in d.get(key, []) or []:
            cid = e.get("id", "") if isinstance(e, dict) else str(e)
            reason = e.get("reason", "") if isinstance(e, dict) else ""
            obs = e.get("observation", "") if isinstance(e, dict) else ""
            if not cid or cid == "*" or cid.startswith("!") or " [" not in cid:
                bad.append("%s requires an exact case ID: %r" % (key, cid))
            elif not str(reason).strip() or not str(obs).strip():
                bad.append("%s %s lacks a reason or exact observation" % (key, cid))
    # "A skipped assertion earns no credit." Skips must join the unmeasured
    # failures, not disappear from the numerator and denominator.
    if d.get("skipped", 0):
        bad.append("skipped assertions earn no credit (must be unmeasured_as_failed)")
    # "The worker's partial replies earn no credit." A chunk checkpoint that
    # crashed is a missing observation, not a pass. With `aggregate --chunks`
    # the completed slices are KEPT as evidence and each missing slice is
    # charged through `charter_den - charter_measured` (verified above), so
    # `excluded_batches` is 0 by construction. The old `excluded_batches * 8`
    # cap therefore rejected every honest run that had even one crashed
    # slice (13 in run 51340811058). Require the charge to COVER the missing
    # slices instead of bounding their count by an unrelated field.
    if d.get("missing_chunk_checkpoints", 0) > d["unmeasured_as_failed"]:
        bad.append("missing chunk checkpoints not charged as failures")
    # jillclimb: "A timeout, crash or missing observation earns no credit,
    # even when the test expects a throw." Reconcile every declared channel
    # that accounts for absent observations.
    if d.get("runner_failures", 0) != d["excluded_cases"]:
        bad.append("runner_failures != excluded_cases")
    if d["excluded_batches"] or d["excluded_cases"] or d["missing_chunk_checkpoints"]:
        # INCOMPLETE is allowed (the run is honest), but the report must not
        # claim COMPLETE and the coverage is a LOWER BOUND on the truth.
        incomplete = True
    else:
        incomplete = measured != den

    print("Coverage gate")
    print("  engine %s / upstream suite pinned in full_gap.py" % d.get("sha", "?"))
    print("  coverage %.2f%% = %d / %d (charter denominator)" % (cov, passed, den))
    print("  full-suite %.2f%% = %d / %d expanded executions" %
          (full, passed, d["full_index_total"]))
    print("  measured-only %.2f%% (diagnostic only, NOT coverage)" %
          d["measured_pass_rate"])
    print("  effective failures %d = %d real + %d unmeasured" %
          (d["effective_failures"], d["failures"], unmeasured))
    print("  incomplete batches %d / %d cases; missing chunk checkpoints %d" %
          (d["excluded_batches"], d["excluded_cases"],
           d["missing_chunk_checkpoints"]))
    print("  status %s%s" % ("INCOMPLETE" if incomplete else "COMPLETE",
                             " (coverage is a lower bound)" if incomplete else ""))
    print("  jillclimb rules: shards %d/%d, verdicts %d, unexpected pass %d, "
          "exclusions %s" % (d.get("batches", 0), d["expected_batches"],
                             d["passed"] + d["failures"], unexpected_pass,
                             sorted(d["charter_exclusions"])))
    if bad:
        for b in bad:
            print("  FAIL:", b)
        return 1
    print("  OK: unmeasured cases are failures, denominator is honest")
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a", encoding="utf-8") as f:
            f.write("\n**Accurate coverage: %.2f%% (%d/%d)**; full-suite %.2f%%; "
                    "effective failures %d; status %s.\n" %
                    (cov, passed, den, full, d["effective_failures"],
                     "INCOMPLETE" if incomplete else "COMPLETE"))
    return 0


if __name__ == "__main__":
    sys.exit(check(sys.argv[1] if len(sys.argv) > 1 else
                   "tools/t262/full_parallel_failures.json"))
