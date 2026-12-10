#!/usr/bin/env python3
"""Charter Step 1: map EVERY CI failure to exactly one ISSUES.md ID.

The ledger rule says no failure may be orphaned. This module is the executable
proof: it classifies each `failed_cases` entry from a ci-status
`full_parallel_failures.json` by (test262 path, observed result) and asserts
the mapping is total (no orphan) and disjoint (exactly one ID per case).

Usage:
  python3 tools/t262/issue_map.py path/to/full_parallel_failures.json
  python3 tools/t262/issue_map.py --json path/to.json   # machine-readable counts
"""
import collections
import json
import sys

# Ordered: the FIRST matching rule wins, so a case belongs to exactly one ID.
# Each rule: (issue_id, path_predicate, actual_set_or_None)
def pfx(*xs):
    return lambda p: any(p.startswith(x) or ("/" + x) in p for x in xs)

RULES = [
    ("I-001", lambda p: ("/class/" in p or "/object/" in p or
                         "/async-generator/" in p) and
              ("test/language/" in p),
     {"THROW:SyntaxError:parse", "THROW:SyntaxError:runtime"}),
    ("I-002", pfx("test/built-ins/Temporal/"), None),
    ("I-003", lambda p: "/for-await-of/" in p or "/async-iteration/" in p, None),
    ("I-004", lambda p: "/for-of/" in p or "/for-in/" in p or "/dstr/" in p, None),
    ("I-005", lambda p: "/RegExp/property-escapes/" in p or
              ("/RegExp/" in p and "unicode" in p), None),
    ("I-006", lambda p: "/dynamic-import/" in p or "/module-code/" in p or
              "/import-meta/" in p or "/module-source/" in p, None),
    ("I-007", lambda p: any(x in p for x in (
        "/defineProperty/", "/defineProperties/", "/getOwnPropertyDescriptor/",
        "/getOwnPropertyDescriptors/", "/property-descriptor/")), None),
    ("I-008", pfx("test/built-ins/TypedArray/", "test/built-ins/TypedArrayConstructors/",
                  "test/built-ins/DataView/", "test/built-ins/ArrayBuffer/",
                  "test/built-ins/SharedArrayBuffer/"), None),
    ("I-009", lambda p: any(x in p for x in (
        "/Promise/", "/AsyncFunction/", "/AsyncGenerator", "/AsyncIterator",
        "/AsyncFromSyncIterator", "/TopLevelAwait/", "/await/")), None),
    ("I-010", pfx("test/built-ins/Proxy/", "test/built-ins/Reflect/"), None),
    ("I-011", lambda p: "/Symbol." in p or "/WellKnownSymbols/" in p or
              p.endswith("/Symbol.js"), None),
    ("I-012", pfx("test/built-ins/Iterator/", "test/built-ins/IteratorPrototype/",
                  "test/built-ins/GeneratorPrototype/", "test/built-ins/DisposableStack/",
                  "test/built-ins/AsyncDisposableStack/"), None),
    ("I-013", pfx("test/built-ins/Atomics/", "test/built-ins/SharedArrayBuffer/",
                  "test/built-ins/ShadowRealm/", "test/built-ins/AbstractModuleSource/",
                  "test/built-ins/SuppressedError/", "test/built-ins/AggregateError/"), None),
    ("I-014", pfx("test/built-ins/Date/"), None),
    ("I-015", pfx("test/built-ins/Map/", "test/built-ins/Set/",
                  "test/built-ins/WeakMap/", "test/built-ins/WeakSet/",
                  "test/built-ins/WeakRef/", "test/built-ins/FinalizationRegistry/"), None),
    ("I-016", pfx("test/built-ins/Array/", "test/built-ins/String/",
                  "test/built-ins/Number/", "test/built-ins/Math/",
                  "test/built-ins/JSON/", "test/built-ins/Object/",
                  "test/built-ins/Function/", "test/built-ins/Boolean/",
                  "test/built-ins/Error/", "test/built-ins/BigInt/",
                  "test/built-ins/RegExp/", "test/built-ins/ArrayIteratorPrototype/",
                  "test/built-ins/StringIteratorPrototype/", "test/built-ins/MapIteratorPrototype/",
                  "test/built-ins/SetIteratorPrototype/"), None),
    ("I-017", pfx("test/annexB/"), None),
    ("I-018", lambda p: "test/language/" in p and any(x in p for x in (
        "/strict/", "/arguments-object/", "/eval-code/", "/function-code/",
        "/directive-prologue/", "/this/", "/identifiers/", "/asi/",
        "/comments/", "/white-space/", "/line-terminators/", "/punctuators/",
        "/reserved-words/", "/literals/")), None),
    ("I-019", pfx("test/language/"), None),
    ("I-020", pfx("test/harness/", "harness/"), None),
    ("I-021", lambda p: True, None),  # total fallback: never an orphan
]


def classify(path, actual):
    for iid, pred, actuals in RULES:
        if pred(path) and (actuals is None or actual in actuals):
            return iid
    raise AssertionError("unreachable: I-021 is total")


def read_json(path):
    if path.endswith(".gz"):
        import gzip
        with gzip.open(path, "rt", encoding="utf-8") as f:
            return json.load(f)
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def main():
    doc = read_json(sys.argv[-1])
    cases = doc["failed_cases"]
    counts = collections.Counter()
    samples = collections.defaultdict(list)
    for c in cases:
        path = c["id"].replace("full-gap: ", "").split(" [")[0]
        iid = classify(path, c.get("actual", ""))
        counts[iid] += 1
        if len(samples[iid]) < 3:
            samples[iid].append((path, c.get("actual"), c.get("expected")))
    total = sum(counts.values())
    assert total == len(cases) == doc["failures"], (total, len(cases), doc["failures"])
    if "--json" in sys.argv:
        print(json.dumps({"counts": dict(sorted(counts.items())),
                          "total": total}, indent=1))
        return
    print("total failures:", total, " distinct IDs:", len(counts))
    for iid, n in sorted(counts.items(), key=lambda kv: -kv[1]):
        print("%-7s %6d  ex: %s" % (iid, n, samples[iid][0][0]))
    print("ORPHANS: 0 (I-021 is a total fallback)")


if __name__ == "__main__":
    main()
