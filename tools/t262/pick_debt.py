#!/usr/bin/env python3
"""Charter Step 2/3 debt selection, made COMPUTABLE instead of a hand-written
waiver in STATE.md every round.

Rule ③ says "the single root cause with the most associated failures". A raw
failure count is not that: I-019 (6085) is a multi-root-cause fallback bucket,
while I-003 (1143) is one parser production. This tool computes the purity
that the rule actually asks for, on the SAME denominator, and prints a ranked,
read-only scorecard.

Score = n * purity, where purity is the share of the dominant `actual` label.
Added diagnostics: parse purity, top-4-level family concentration, top-4
six-level family share. A bucket with purity < 0.9 is NOT a single root cause
and must not be selected under ③ (and cannot be cleanly closed).

Read-only: never edits ISSUES.md / STATE.md / any test262 file, never changes
the denominator, never adds an ID.

Usage:
  python3 tools/t262/pick_debt.py
  python3 tools/t262/pick_debt.py --manifest tools/t262/ci_failures_XXXX.json.gz
"""
import argparse
import collections
import gzip
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, HERE)
from issue_map import classify  # noqa: E402


def rj(p):
    if p.endswith(".gz"):
        # json.loads(decompressed bytes) is ~2.3x faster than
        # json.load(text stream) and avoids incremental decoder overhead.
        return json.loads(gzip.decompress(open(p, "rb").read()))
    with open(p, encoding="utf-8") as f:
        return json.load(f)


def path_of(fid):
    return fid.replace("full-gap: ", "").split(" [")[0]


def family(p, depth):
    return "/".join(p.split("/")[:depth])


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--manifest", default=os.path.join(
        ROOT, "tools/t262/ci_failures_48971164807.json.gz"))
    ap.add_argument("--top", type=int, default=21)
    a = ap.parse_args()
    doc = rj(a.manifest)
    g = collections.defaultdict(list)
    for fc in doc["failed_cases"]:
        g[classify(path_of(fc["id"]), fc["actual"])].append(
            (path_of(fc["id"]), fc["actual"]))
    rows = []
    for iid, xs in g.items():
        n = len(xs)
        acts = collections.Counter(x[1] for x in xs)
        purity = acts.most_common(1)[0][1] / n
        parse_purity = sum(v for k, v in acts.items()
                           if "SyntaxError:parse" in k) / n
        c4 = collections.Counter(family(p, 4) for p, _ in xs)
        c6 = collections.Counter(family(p, 6) for p, _ in xs)
        top4 = sum(v for _, v in c6.most_common(4)) / n
        rows.append({
            "id": iid,
            "n": n,
            "purity": purity,
            "score": n * purity,
            "parse": parse_purity,
            "c4": c4.most_common(1)[0][1] / n,
            "top4_6": top4,
            "dominant": acts.most_common(1)[0][0],
        })
    rows.sort(key=lambda r: -r["score"])
    print("== charter ③ scorecard (manifest %s, %d failures) ==" %
          (os.path.basename(a.manifest), len(doc["failed_cases"])))
    print("%-7s %7s %8s %9s %8s %8s %8s  %s" %
          ("ID", "n", "purity", "score", "parse", "c4top", "top4-6", "dominant"))
    for r in rows[:a.top]:
        flag = "  <-- ③ single root cause" if r["purity"] >= 0.9 else ""
        print("%-7s %7d %7.1f%% %9.0f %7.1f%% %7.1f%% %7.1f%%  %s%s" %
              (r["id"], r["n"], r["purity"] * 100, r["score"],
               r["parse"] * 100, r["c4"] * 100, r["top4_6"] * 100,
               r["dominant"], flag))
    ok = [r for r in rows if r["purity"] >= 0.9]
    if ok:
        w = ok[0]
        print("\nPICK under ③: %s (score %.0f, %d failures, %.1f%% single actual)"
              % (w["id"], w["score"], w["n"], w["purity"] * 100))
        over = max(rows, key=lambda r: r["n"])
        if over["id"] != w["id"]:
            print("  waiver: raw-count leader %s (%d) has purity %.1f%% -> "
                  "multi-root-cause bucket, not eligible under ③" %
                  (over["id"], over["n"], over["purity"] * 100))
    else:
        print("\nNO bucket meets purity >= 0.9; ③ is empty, fall through to ④")
    return 0


if __name__ == "__main__":
    sys.exit(main())
