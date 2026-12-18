#!/usr/bin/env python3
"""Charter Step 1 census: quantify which harness/API patterns dominate the
current CI failure list. Pure text analysis of the pinned official test262
snapshot, so it is fast, exhaustive, and independent of the engine.

Usage: python3 tools/t262/pattern_census.py [ci_failures.json.gz]
"""
import collections
import gzip
import json
import os
import re
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))


def rj(p):
    if p.endswith(".gz"):
        # json.loads(decompressed bytes) is ~2.3x faster than
        # json.load(text stream) and avoids incremental decoder overhead.
        return json.loads(gzip.decompress(open(p, "rb").read()))
    with open(p, encoding="utf-8") as f:
        return json.load(f)


def main():
    manifest = sys.argv[1] if len(sys.argv) > 1 else os.path.join(
        ROOT, "tools/t262/ci_failures_48771862926.json.gz")
    doc = rj(manifest)
    files = rj(os.path.join(ROOT, "tools/t262/full_suite.json.gz"))["files"]
    index = rj(os.path.join(ROOT, "tools/t262/full_index.json.gz"))["cases"]
    by_id = {c["id"]: c for c in index}
    failed = doc["failed_cases"]

    # Patterns worth counting: harness probe helpers, intrinsic families,
    # syntax forms. Patterns are deliberately literal, not inferred.
    patterns = {
        "verifyProperty": "verifyProperty",
        "compareArray": "compareArray",
        "assert.throws": "assert.throws",
        "assert.sameValue": "assert.sameValue",
        "assert.deepEqual": "assert.deepEqual",
        "testWithTypedArrayConstructors": "testWithTypedArrayConstructors",
        "propertyHelper": "propertyHelper.js",
        "$DONOTEVALUATE": "$DONOTEVALUATE",
        "Symbol.iterator": "Symbol.iterator",
        "Object.defineProperty": "Object.defineProperty",
        "getOwnPropertyDescriptor": "getOwnPropertyDescriptor",
        "Reflect.": "Reflect.",
        "Proxy": "Proxy",
        "async": "async",
        "await": "await",
        "yield": "yield",
        "class": "class ",
        "=>": "=>",
        "for-of/await-of": " of ",
        "Temporal": "Temporal",
        "BigInt": "BigInt",
        "ArrayBuffer": "ArrayBuffer",
        "SharedArrayBuffer": "SharedArrayBuffer",
        "Atomics": "Atomics",
        "RegExp": "RegExp",
        "RegExp /u /v": "/u",
        "toPrimitive": "toPrimitive",
        "valueOf": "valueOf",
        "toString": "toString",
        "prototype": "prototype",
        "length": "length",
        "name": "name",
    }
    counts = collections.Counter()
    co = collections.Counter()
    sources = {}
    for fc in failed:
        cid = fc["id"]
        c = by_id.get(cid)
        if c is None:
            continue
        src = files.get(c["path"], "")
        sources[cid] = src
        for label, needle in patterns.items():
            if needle in src:
                counts[label] += 1
        # co-occurrence of the two biggest harness probes
        if "verifyProperty" in src and "compareArray" in src:
            co["verifyProperty & compareArray"] += 1
    total = len(sources)
    print("manifest:", manifest)
    print("failed cases with source:", total, "/", len(failed))
    print("\n=== pattern counts (occurrences among FAILED cases) ===")
    for label, n in counts.most_common():
        print("  %-34s %6d  %5.1f%%" % (label, n, 100.0 * n / max(1, total)))
    print("\n=== co-occurrence ===")
    for k, v in co.most_common():
        print("  %-34s %6d" % (k, v))

    # Group by actual + dominant pattern to expose cross-cutting causes.
    print("\n=== top patterns within each `actual` ===")
    by_actual = collections.defaultdict(list)
    for fc in failed:
        by_actual[fc["actual"]].append(fc["id"])
    for actual, ids in sorted(by_actual.items(), key=lambda kv: -len(kv[1])):
        cc = collections.Counter()
        for cid in ids:
            src = sources.get(cid, "")
            for label, needle in patterns.items():
                if needle in src:
                    cc[label] += 1
        print("  %s (%d): %s" % (actual, len(ids), ", ".join(
            "%s=%d" % (k, v) for k, v in cc.most_common(8))))

    # Third-level directory breakdown for the largest `actual` groups.
    print("\n=== area within THROW:Test262Error:runtime ===")
    ca = collections.Counter()
    for fc in failed:
        if fc["actual"] == "THROW:Test262Error:runtime":
            p = fc["id"].replace("full-gap: ", "").split(" [")[0]
            ca["/".join(p.split("/")[:4])] += 1
    for k, v in ca.most_common(30):
        print("  %-62s %5d" % (k, v))


if __name__ == "__main__":
    main()
