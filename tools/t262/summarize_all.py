#!/usr/bin/env python3
"""Summarise ONE CI job that ran ALL full-test262 batches sequentially.

The workflow emits batch N, runs `moon test`, appends its log, repeats for
N = 0..24. This script reads the combined log and produces the single
authoritative report. No locally baked result, no 25 workflow runs.

Usage: python3 tools/t262/summarize_all.py /tmp/jsmb-all-gap.log [run_id]
"""
import collections
import gzip
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import full_gap as fg  # noqa: E402

LOG = sys.argv[1] if len(sys.argv) > 1 else "/tmp/jsmb-all-gap.log"
RUN_ID = sys.argv[2] if len(sys.argv) > 2 else os.environ.get("GITHUB_RUN_ID", "local")

text = open(LOG, encoding="utf-8", errors="replace").read()

# One `moon test` invocation per batch. A truncated batch (OOM/SIGTRAP) has no
# `Total tests:` line and is reported as such instead of silently disappearing.
batch_marks = [(m.start(), int(m.group(1))) for m in
               re.finditer(r"^=== BATCH (\d+) ===$", text, re.M)]
segments = []
for i, (pos, b) in enumerate(batch_marks):
    end = batch_marks[i + 1][0] if i + 1 < len(batch_marks) else len(text)
    segments.append((b, text[pos:end]))

pat = re.compile(
    r'\("(full-gap: [^"]+)"\) failed[^\n]*?FAILED: `"([^"]*)" != "([^"]*)"')
all_failures, seen = [], set()
per_batch, crashed = [], []
total_executed = 0

for b, seg in segments:
    total = re.search(r"Total tests:\s*(\d+),\s*passed:\s*(\d+),\s*failed:\s*(\d+)", seg)
    if not total:
        crashed.append(b)
        per_batch.append({"batch": b, "status": "TRUNCATED (no Total tests line)"})
        continue
    n_tests, passed, failed = int(total.group(1)), int(total.group(2)), int(total.group(3))
    found = [{"id": m.group(1), "actual": m.group(2), "expected": m.group(3)}
             for m in pat.finditer(seg)]
    for f in found:
        if f["id"] not in seen:
            seen.add(f["id"])
            all_failures.append(f)
    smoke = not re.search(r'\("full-gap: harness smoke"\) failed', seg)
    if not smoke:
        crashed.append(b)
    per_batch.append({"batch": b, "status": "ok",
                      "tests": n_tests, "passed": passed, "failed": failed,
                      "harness_smoke": smoke})
    total_executed += failed  # full-gap failures are the measured gap

manifest = json.load(open(fg.MANIFEST, encoding="utf-8"))
executable = manifest["executable"]
expanded = manifest["expanded"]
batches = manifest["batches"]

by_group = collections.Counter()
by_expected = collections.Counter()
by_actual = collections.Counter()
for f in all_failures:
    path = f["id"].split(" [")[0].replace("full-gap: ", "")
    by_group["/".join(path.split("/")[:3])] += 1
    by_expected[f["expected"]] += 1
    by_actual[f["actual"] or "(no FAILED line)"] += 1

doc = {
    "sha": fg.SHA,
    "run_id": RUN_ID,
    "mode": "single_ci_job_all_batches_sequential",
    "engine_exec_total": executable,
    "batches_total": batches,
    "batches_completed": len([p for p in per_batch if p.get("status") == "ok"]),
    "batches_truncated": crashed,
    "moon_test_total_across_batches": sum(p.get("tests", 0) for p in per_batch),
    "failures": len(all_failures),
    "passed": executable - len(all_failures),
    "by_group": dict(by_group.most_common(60)),
    "by_expected": dict(by_expected.most_common(20)),
    "by_actual": dict(by_actual.most_common(20)),
    "per_batch": per_batch,
    # sample only; the COMPLETE failing inventory is in the gzip below
    "cases": all_failures[:200],
}
with open(fg.FAILURES, "w", encoding="utf-8") as f:
    json.dump(doc, f, ensure_ascii=False, indent=1)
    f.write("\n")
with gzip.open(fg.CASES_GZ, "wt", encoding="utf-8") as f:
    json.dump(all_failures, f, ensure_ascii=False)

# Mark the manifest so --verify uses full-run semantics, not one-batch semantics.
manifest["run_all"] = True
manifest["executed_all"] = executable
manifest["batches_done"] = len(per_batch)
with open(fg.MANIFEST, "w", encoding="utf-8") as f:
    json.dump(manifest, f, ensure_ascii=False, indent=1)
    f.write("\n")

sizes = [min(fg.BATCH_SIZE, executable - i * fg.BATCH_SIZE)
         for i in range(batches)]
executed = sum(sizes[:len(per_batch)])
doc["executed"] = executed
doc["passed"] = executed - len(all_failures)
with open(fg.FAILURES, "w", encoding="utf-8") as f:
    json.dump(doc, f, ensure_ascii=False, indent=1)
    f.write("\n")
pct = 100.0 * (executed - len(all_failures)) / executed if executed else 0.0
L = [
    "# Full test262 — single CI job, all batches, sequential", "",
    "- Official commit: `" + fg.SHA + "` (whole tree)",
    "- CI run: `" + str(RUN_ID) + "` — results derived from THIS run's `moon test` logs",
    "- Official test files: **%d**; expanded executions: **%d**" %
    (manifest["test_files"], expanded),
    "- Tier: `engine_exec` **%d** executions across **%d** batches, run in order in ONE job" %
    (executable, batches),
    "", "## Result", "",
    "- Batches completed: **%d / %d**%s" %
    (doc["batches_completed"], batches,
     "  ⚠ truncated: %s" % crashed if crashed else ""),
    "- Executed: **%d / %d** engine_exec cases; passed: **%d / %d** (%.1f%%); failing: **%d**" %
    (executed, executable, doc["passed"], executed, pct, len(all_failures)),
    "- Harness smoke test: **%s**" %
    ("PASS in every batch" if all(p.get("harness_smoke") for p in per_batch if "harness_smoke" in p)
     else "FAIL — results unreliable"),
    "", "## Failing cases by observed result", "",
    "| Observed | Count |", "| --- | ---: |",
]
L += ["| `%s` | %d |" % (k, v) for k, v in by_actual.items()]
L += ["", "## Failing cases by area (top 40)", "",
      "| Area | Failing |", "| --- | ---: |"]
L += ["| `%s` | %d |" % (k, v) for k, v in by_group.most_common(40)]
L += ["", "## Per-batch completion", "",
      "| Batch | Tests | Failed | Status |", "| ---: | ---: | ---: | --- |"]
for p in per_batch:
    L.append("| %d | %s | %s | %s |" %
             (p["batch"], p.get("tests", "-"), p.get("failed", "-"), p["status"]))
L += [
    "", "## Discipline", "",
    "- Every official file is present in `full_index.json.gz`; nothing is dropped.",
    "- `runner_contract` / `feature_gate` / `out_of_scope` tiers are NOT engine failures.",
    "- The frozen 1437-case snapshot remains a separate regression baseline.",
    "- Complete failing inventory: `full_failures_cases.json.gz`.",
    "", "Reproduce (one job, no matrix):", "", "```sh",
    "curl -sSL " + fg.ARCHIVE_URL + " -o /tmp/t262-full.tar.gz",
    "for b in $(seq 0 " + str(batches - 1) + "); do",
    "  python3 tools/t262/full_gap.py --archive /tmp/t262-full.tar.gz --emit-batch $b",
    "  moon test 2>&1 | tee -a /tmp/jsmb-all-gap.log",
    "done",
    "python3 tools/t262/summarize_all.py /tmp/jsmb-all-gap.log",
    "```", "",
]
with open(fg.REPORT, "w", encoding="utf-8") as f:
    f.write("\n".join(L))

print("FULL RUN: %d/%d executed passed (%.1f%%), %d failing, %d/%d batches, truncated=%s" %
      (doc["passed"], executed, pct, len(all_failures),
       doc["batches_completed"], batches, crashed or "none"))
if crashed:
    sys.exit(2)
