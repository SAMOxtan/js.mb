#!/usr/bin/env python3
"""Charter compliance gate for the full test262 index.

The charter allows EXACTLY two exclusions: `test/staging/` (unfinished
proposals, outside the conformance scope) and `test/intl` (ECMA-402, outside
this project's scope; upstream names that directory `test/intl402/`).
Everything else, including `test/annexB/`, MUST be executed and counted as
`failed` when the engine or the runner cannot satisfy it. A tier that removes
cases from the denominator is a measurement bug, not a capability label.

This module doubles as the minimal failing case for that rule: it names
concrete upstream test paths from every previously-excluded tier. Run it
BEFORE changing the classifier to see it fail, then afterwards to prove the
denominator is honest.

    python3 tools/t262/verify_charter.py

Exit 0 = charter-compliant index; 1 = violation (details on stdout).
"""
import collections
import gzip
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import full_gap as fg  # noqa: E402

# Concrete upstream paths, one per tier the old classifier illegally excluded.
# These are real test262 files at the pinned SHA, not synthetic IDs.
REPRESENTATIVE_PATHS = (
    # annexB (was `out_of_scope`): charter rule 3 forbids excluding it.
    "test/annexB/built-ins/Array/from/iterator-method-emulates-undefined.js",
    "test/annexB/built-ins/Date/prototype/getYear/B.2.4.js",
    # `$262` host API (was `runner_contract`).
    "test/built-ins/AbstractModuleSource/length.js",
    # `features:` frontmatter (was `feature_gate`).
    "test/built-ins/AggregateError/cause-property.js",
    # `_FIXTURE` support file (was `fixture`).
    "test/built-ins/ShadowRealm/prototype/importValue/import-value_FIXTURE.js",
    # long source (was `engineering`).
    "test/built-ins/Math/sqrt/results.js",
    "test/built-ins/RegExp/prototype/exec/S15.10.6.2_A3_T2.js",
)

ALLOWED_EXCLUSION_PREFIXES = ("test/staging/", "test/intl402/")


def check(index_path=fg.INDEX, manifest_path=fg.MANIFEST):
    with gzip.open(index_path, "rt", encoding="utf-8") as f:
        idx = json.load(f)
    stats = json.load(open(manifest_path, encoding="utf-8"))
    cases = idx["cases"]
    problems = []
    def fail(msg):
        problems.append(msg)

    # 1. Only the two charter-approved exclusions may exist.
    excluded = [c for c in cases if c["tier"] == "out_of_scope"]
    illegal = [c for c in excluded
               if not c["path"].startswith(ALLOWED_EXCLUSION_PREFIXES)]
    if illegal:
        fail("%d cases excluded outside staging/intl402; first: %s" %
             (len(illegal), illegal[0]["path"]))
    tiers = collections.Counter(c["tier"] for c in cases)
    unknown = sorted(set(tiers) - {"engine_exec", "out_of_scope"})
    if unknown:
        fail("non-charter tiers still classify cases: %r" % unknown)

    # 2. Denominator: every expanded execution except the two exclusions.
    expected_den = len(cases) - len(excluded)
    executed = [c for c in cases if c["tier"] == "engine_exec"]
    if len(executed) != expected_den:
        fail("denominator %d != %d (expanded %d - allowed exclusions %d)" %
             (len(executed), expected_den, len(cases), len(excluded)))
    if stats.get("executable") != len(executed):
        fail("manifest executable %r != index engine_exec %d" %
             (stats.get("executable"), len(executed)))
    if stats.get("charter_denominator") != expected_den:
        fail("manifest charter_denominator %r != %d" %
             (stats.get("charter_denominator"), expected_den))

    # 3. Minimal failing cases: each named upstream path must be executable.
    by_path = collections.defaultdict(list)
    for c in cases:
        by_path[c["path"]].append(c)
    for p in REPRESENTATIVE_PATHS:
        found = by_path.get(p, [])
        if not found:
            fail("representative upstream path missing from index: " + p)
            continue
        for c in found:
            if c["tier"] != "engine_exec":
                fail("%s [%s] tier=%s (must be engine_exec)" %
                     (p, c["mode"], c["tier"]))

    # 4. annexB is fully in scope, and per-area totals are complete.
    annex = [c for c in cases if c["path"].startswith("test/annexB/")]
    if not annex:
        fail("no annexB cases in the index")
    if any(c["tier"] != "engine_exec" for c in annex):
        fail("annexB cases are still excluded")
    area_total = collections.Counter()
    area_exec = collections.Counter()
    for c in cases:
        area = c["path"].split("/")[1] if c["path"].startswith("test/") else "?"
        area_total[area] += 1
        if c["tier"] == "engine_exec":
            area_exec[area] += 1
    for area in ("language", "built-ins", "annexB"):
        if area_exec[area] != area_total[area]:
            fail("area %s: %d executed / %d total" %
                 (area, area_exec[area], area_total[area]))
    charter_areas = stats.get("charter_by_area", {})
    for area in ("language", "built-ins", "annexB"):
        if charter_areas.get(area) != area_total[area]:
            fail("manifest charter_by_area[%s]=%r != %d" %
                 (area, charter_areas.get(area), area_total[area]))

    # 5. Capability tags survive (they are backlog labels, NOT exclusions).
    caps = {c["capability"] for c in executed}
    if len(caps) < 5:
        fail("capability clustering information was lost (%d tags)" % len(caps))

    print("Charter index gate")
    print("  expanded %d, allowed exclusions %d (staging %d / intl402 %d)" %
          (len(cases), len(excluded),
           sum(1 for c in excluded if c["path"].startswith("test/staging/")),
           sum(1 for c in excluded if c["path"].startswith("test/intl402/"))))
    print("  denominator %d; language %d, built-ins %d, annexB %d" %
          (len(executed), area_exec["language"], area_exec["built-ins"],
           area_exec["annexB"]))
    print("  capability tags %d; representative paths %d checked" %
          (len(caps), len(REPRESENTATIVE_PATHS)))
    if problems:
        for p in problems:
            print("  FAIL:", p)
        return 1
    print("  OK: charter-compliant denominator, no illegal exclusions")
    return 0


if __name__ == "__main__":
    sys.exit(check())
