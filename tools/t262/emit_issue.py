#!/usr/bin/env python3
"""Emit a targeted MoonBit verification batch for ONE ISSUES.md ledger item.

Every debt-repayment round must prove, locally first, that the selected
cluster's real test262 cases turn from red to green. This tool selects the
cases that a given CI failure manifest attributes to one issue ID (via
issue_map.classify), stratified across sub-directories, and renders them with
EXACTLY the same harness/assertion format as the full-suite runner.

Usage:
  python3 tools/t262/emit_issue.py --issue I-001 \
      --failures tools/t262/ci_failures_48525241131.json.gz --limit 60
  moon test src/host/full_t262_gap_wbtest.mbt -f 'full-gap: *'

The generated file is the same gitignored path the full runner uses, so it
never enters a commit and never changes any digest/gate asset.
"""
import argparse
import collections
import gzip
import json
import os
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
sys.path.insert(0, os.path.dirname(__file__))
import full_gap as fg  # noqa: E402
from issue_map import classify  # noqa: E402


def read_json(path):
    if path.endswith(".gz"):
        with gzip.open(path, "rt", encoding="utf-8") as f:
            return json.load(f)
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--issue", required=True)
    ap.add_argument("--failures", required=True)
    ap.add_argument("--limit", type=int, default=60)
    ap.add_argument("--out", default=fg.GENERATED)
    a = ap.parse_args()

    files = read_json(os.path.join(ROOT, "tools/t262/full_suite.json.gz"))["files"]
    index = read_json(os.path.join(ROOT, "tools/t262/full_index.json.gz"))["cases"]
    by_id = {c["id"]: c for c in index}
    doc = read_json(a.failures)

    wanted = []
    for f in doc["failed_cases"]:
        cid = f["id"]
        path = cid.replace("full-gap: ", "").split(" [")[0]
        if classify(path, f.get("actual", "")) != a.issue:
            continue
        if f.get("expected") != "OK":
            continue  # negative cases are a different semantic surface
        c = by_id.get(cid)
        if c is not None and c["tier"] == "engine_exec":
            wanted.append(c)

    # Stratified by 4-level directory so one giant generated-method template
    # directory cannot swallow the whole probe.
    groups = collections.defaultdict(list)
    for c in wanted:
        groups["/".join(c["path"].split("/")[:4])].append(c)
    for g in groups.values():
        g.sort(key=lambda c: c["id"])
    keys = sorted(groups)
    chosen, i = [], 0
    while len(chosen) < a.limit:
        added = False
        for k in keys:
            if i < len(groups[k]) and len(chosen) < a.limit:
                chosen.append(groups[k][i])
                added = True
        if not added:
            break
        i += 1
    print("issue %s: %d candidate cases, emitted %d across %d subdirs" %
          (a.issue, len(wanted), len(chosen), len(keys)))
    if not chosen:
        sys.exit("no cases selected")

    # Reuse the full runner's renderer verbatim (harness, includes, strict
    # prefix, module goal, expectation string). Only the selection differs.
    fg.stratified = lambda _cases, _limit, _offset=0: chosen
    fg.emit_batch(files, index, 0, out_path=a.out)
    with open("/tmp/issue_probe_ids.json", "w", encoding="utf-8") as f:
        json.dump([c["id"] for c in chosen], f, indent=1)


if __name__ == "__main__":
    main()
