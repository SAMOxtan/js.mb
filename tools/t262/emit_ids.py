#!/usr/bin/env python3
"""Emit a MoonBit verification batch from an EXPLICIT list of case ids.

Used for strict before/after comparisons: the stratified selector changes
when the CI failure manifest changes, so a fixed id list is the only way to
prove a fix did (or did not) turn specific real test262 cases green.
"""
import argparse, gzip, json, os, sys
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
sys.path.insert(0, os.path.dirname(__file__))
import full_gap as fg  # noqa: E402

def rj(p):
    if p.endswith(".gz"):
        with gzip.open(p, "rt", encoding="utf-8") as f: return json.load(f)
    with open(p, encoding="utf-8") as f: return json.load(f)

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--ids", required=True)
    ap.add_argument("--out", default=fg.GENERATED)
    a = ap.parse_args()
    ids = rj(a.ids)
    files = rj(os.path.join(ROOT, "tools/t262/full_suite.json.gz"))["files"]
    index = rj(os.path.join(ROOT, "tools/t262/full_index.json.gz"))["cases"]
    by = {c["id"]: c for c in index}
    chosen = [by[i] for i in ids if i in by]
    print("emitting %d / %d ids" % (len(chosen), len(ids)))
    fg.stratified = lambda _c, _l, _o=0: chosen
    fg.emit_batch(files, index, 0, out_path=a.out)

if __name__ == "__main__": main()
