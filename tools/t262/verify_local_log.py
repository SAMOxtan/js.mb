#!/usr/bin/env python3
"""Verify that a local `moon test` log is a COMPLETE measurement.

A missing `Total tests:` line, a SIGTRAP / wasm abort, or a test-name glob
that matched zero cases must never be read as "everything turned green".
The local conformance ledger used to infer "turned green" from the ABSENCE
of a case in the failure lines, which silently accepted a crashed run
(r26_final2.log: rc=255, no Total tests line) as 1824/1824 green.

Usage:
  python3 tools/t262/verify_local_log.py LOG [--expect N] [--json]

Exit 0 = the log is a complete, trustworthy measurement.
Exit 1 = INCOMPLETE / untrustworthy; do NOT draw conclusions from it.
"""
import argparse
import json
import re
import sys

TOTAL = re.compile(r"^Total tests: (\d+), passed: (\d+), failed: (\d+)\.$")
FAIL = re.compile(r'\("(full-gap: [^"]+)"\) failed:')
TRAP = ("SIGTRAP", "exited with signal", "Active test at executable exit",
        "Warning: no test entry found")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("log")
    ap.add_argument("--expect", type=int, default=0,
                    help="expected number of executed tests (0 = any)")
    ap.add_argument("--json", action="store_true")
    a = ap.parse_args()
    text = open(a.log, encoding="utf-8", errors="replace").read()
    lines = text.splitlines()
    totals = [TOTAL.match(l.strip()) for l in lines]
    totals = [m for m in totals if m]
    failed = sorted({m.group(1) for l in lines for m in [FAIL.search(l)] if m})
    crash = [t for t in TRAP if t in text]
    last = totals[-1] if totals else None
    total = int(last.group(1)) if last else 0
    passed = int(last.group(2)) if last else 0
    nfail = int(last.group(3)) if last else 0
    reasons = []
    if last is None:
        reasons.append("no Total tests line")
    if crash:
        reasons.append("crash marker: " + ", ".join(crash))
    if total == 0:
        reasons.append("zero executed tests")
    if a.expect and total != a.expect:
        reasons.append("expected %d executed, got %d" % (a.expect, total))
    if last and passed + nfail != total:
        reasons.append("passed+failed != total")
    if last and nfail != len(failed):
        reasons.append("failure-line count %d != reported failed %d" %
                       (len(failed), nfail))
    ok = not reasons
    out = {"ok": ok, "total": total, "passed": passed, "failed": nfail,
           "failure_ids": len(failed), "reasons": reasons}
    if a.json:
        print(json.dumps(out, ensure_ascii=False))
    else:
        print(("OK  " if ok else "INCOMPLETE  ") + a.log +
              ": total=%d passed=%d failed=%d" % (total, passed, nfail))
        for r in reasons:
            print("  - " + r)
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
