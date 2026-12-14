#!/usr/bin/env python3
"""Emit a SMALL verification batch from a failure-id list.

Methodology: instead of re-running the whole 1824-case directional batch
(~260 s) after every single edit, take a deterministic stratified sample of
the remaining failures plus an explicit focus set. `emit_ids.py` already
supports arbitrary id lists; this script just chooses the right ones so the
"edit -> verify" loop stays in seconds.

Usage:
  python3 tools/t262/incremental.py --failures r37_remain_ids.json \
      --focus focus.json --per-family 3 --out src/host/inc_wbtest.mbt
"""
import argparse, collections, json, os, sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
sys.path.insert(0, os.path.dirname(__file__))
import full_gap as fg  # noqa: E402


def rj(p):
    if p.endswith(".gz"):
        import gzip
        with gzip.open(p, "rt", encoding="utf-8") as f:
            return json.load(f)
    with open(p, encoding="utf-8") as f:
        return json.load(f)


def family(cid):
    return "/".join(cid.replace("full-gap: ", "").split("/")[:5])


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--failures", required=True)
    ap.add_argument("--focus", default="")
    ap.add_argument("--per-family", type=int, default=3)
    ap.add_argument("--out", default=os.path.join(ROOT, "src/host/inc_wbtest.mbt"))
    a = ap.parse_args()
    ids = rj(a.failures)
    focus = rj(a.focus) if a.focus else []
    groups = collections.defaultdict(list)
    for i in ids:
        groups[family(i)].append(i)
    chosen = []
    for k in sorted(groups):
        v = sorted(groups[k])
        # deterministic spread: take evenly spaced representatives, not just
        # the head, so a family with heterogeneous causes is not masked.
        n = min(a.per_family, len(v))
        if n == len(v):
            chosen.extend(v)
        else:
            step = len(v) / n
            chosen.extend(v[int(j * step)] for j in range(n))
    for i in focus:
        if i not in chosen:
            chosen.append(i)
    files = rj(os.path.join(ROOT, "tools/t262/full_suite.json.gz"))["files"]
    index = rj(os.path.join(ROOT, "tools/t262/full_index.json.gz"))["cases"]
    by = {c["id"]: c for c in index}
    cases = [by[i] for i in chosen if i in by]
    fg.stratified = lambda _c, _l, _o=0: cases
    fg.emit_batch(files, index, 0, out_path=a.out)
    with open(a.out, encoding="utf-8") as f:
        s = f.read()
    s = s.replace("full_t262_harness_async", "inc_harness_async").replace(
        "full_t262_harness", "inc_harness"
    )
    with open(a.out, "w", encoding="utf-8") as f:
        f.write(s)
    print("families %d, emitted %d cases" % (len(groups), len(cases)))


if __name__ == "__main__":
    main()
