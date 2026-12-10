#!/usr/bin/env python3
"""Charter Step 1/7: reconcile two CI failure manifests against the ledger.

Given the baseline manifest and a fresh CI manifest, print for every issue ID:
  baseline count, still-failing count, turned-green count, newly-failed count.
"Turned green" is objective: an id present in the old failed_cases and absent
from the new one. A newly failed id is a regression candidate (Step 1b).

Usage:
  python3 tools/t262/close_issue.py OLD.json[.gz] NEW.json[.gz] [ISSUE_ID]
"""
import collections
import gzip
import json
import sys

sys.path.insert(0, __file__.rsplit("/", 1)[0])
from issue_map import classify  # noqa: E402


def load(path):
    if path.endswith(".gz"):
        with gzip.open(path, "rt", encoding="utf-8") as f:
            return json.load(f)
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def by_id(doc):
    return {c["id"]: c for c in doc["failed_cases"]}


def iid_of(cid, actual):
    return classify(cid.replace("full-gap: ", "").split(" [")[0], actual)


def main():
    old, new = load(sys.argv[1]), load(sys.argv[2])
    target = sys.argv[3] if len(sys.argv) > 3 else None
    o, n = by_id(old), by_id(new)
    turned = sorted(set(o) - set(n))
    new_fail = sorted(set(n) - set(o))
    old_counts = collections.Counter(iid_of(k, v.get("actual", "")) for k, v in o.items())
    new_counts = collections.Counter(iid_of(k, v.get("actual", "")) for k, v in n.items())
    tg = collections.Counter(iid_of(k, o[k].get("actual", "")) for k in turned)
    nf = collections.Counter(iid_of(k, n[k].get("actual", "")) for k in new_fail)

    print("baseline %s: %d failed / %d passed" %
          (old.get("sha", "?"), old.get("failures", len(o)), old.get("passed", "?")))
    print("new      %s: %d failed / %d passed" %
          (new.get("sha", "?"), new.get("failures", len(n)), new.get("passed", "?")))
    print("turned green: %d   newly failed: %d" % (len(turned), len(new_fail)))
    print("\n%-7s %8s %8s %8s %8s" % ("ID", "base", "still", "green", "new"))
    for iid in sorted(set(old_counts) | set(new_counts)):
        print("%-7s %8d %8d %8d %8d" %
              (iid, old_counts[iid], new_counts[iid], tg[iid], nf[iid]))
    if target:
        print("\n== %s closing evidence ==" % target)
        print("turned-green cases: %d" % tg[target])
        for k in turned:
            if iid_of(k, o[k].get("actual", "")) == target:
                print("  ", k)
        print("still failing: %d" % new_counts[target])
    if new_fail:
        print("\n== regression candidates (new failures) ==")
        for k in new_fail[:30]:
            print("  ", k, n[k].get("actual"))
    assert len(n) == new.get("failures", len(n)), "new manifest inconsistent"


if __name__ == "__main__":
    main()
