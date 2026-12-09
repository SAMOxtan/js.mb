#!/usr/bin/env python3
"""P3 module-graph four-tuple gates.

The graph corpus is a second, independent conformance suite alongside the
official test262 subset: whole Module graphs (not single sources) are checked
against Node vm.SourceTextModule. This gate makes the expectation table, the
generated MoonBit tests and the Node oracle mathematically inseparable:

  1. Every checked-in expectation is re-derived by Node on THIS build.
  2. Any drift between the table and the oracle fails the gate.
  3. The generated tests are complete, digest-stamped and not hand-edited.
  4. Negative graphs are present (a suite of only happy paths is vacuous).
"""
import hashlib
import json
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
CASES = os.path.join(HERE, "graph_cases.json")
ORACLE = os.path.join(HERE, "graph_oracle.mjs")
GENERATED = os.path.join(ROOT, "src", "host", "module_graph_generated_wbtest.mbt")


def fail(msg):
    print("  FAIL:", msg)
    return False


def cases_digest(cases):
    return hashlib.sha256(
        json.dumps(cases, ensure_ascii=False, sort_keys=True).encode("utf-8")
    ).hexdigest()[:16]


def gate_oracle(doc):
    """Re-run the Node reference implementation; it writes the observed
    four-tuples back into graph_cases.json. Compare before/after."""
    before = {c["name"]: c["expect"] for c in doc["cases"]}
    try:
        proc = subprocess.run(
            ["node", "--experimental-vm-modules", ORACLE],
            text=True, capture_output=True, timeout=300, cwd=ROOT)
    except (OSError, subprocess.TimeoutExpired) as exc:
        return fail("Node graph oracle unavailable: %s" % exc)
    if proc.returncode != 0:
        return fail("Node graph oracle failed: " + proc.stderr.strip()[:400])
    try:
        result = json.loads(proc.stdout.strip().splitlines()[-1])
    except (ValueError, IndexError):
        return fail("oracle output was not JSON: %r" % proc.stdout[:200])
    if result.get("major") != doc.get("node_major"):
        return fail("Node major %s != recorded %s" %
                    (result.get("major"), doc.get("node_major")))
    if result.get("total") != len(doc["cases"]):
        return fail("oracle total %s != corpus %d" %
                    (result.get("total"), len(doc["cases"])))
    with open(CASES, encoding="utf-8") as f:
        after = {c["name"]: c["expect"] for c in json.load(f)["cases"]}
    drift = [n for n in before if before[n] != after.get(n)]
    if drift:
        return fail("Node disagrees with %d checked-in expectation(s): %s" %
                    (len(drift), ", ".join(drift[:5])))
    if any(not isinstance(v, str) or not v for v in after.values()):
        return fail("an expectation is empty (run graph_oracle.mjs)")
    print("  Node %s graph oracle: %d graphs, 0 divergences OK" %
          (result["node"], result["total"]))
    return True


def gate_generated(doc):
    d = cases_digest(doc["cases"])
    if not os.path.exists(GENERATED):
        return fail("MISSING " + GENERATED)
    with open(GENERATED, encoding="utf-8") as f:
        src = f.read()
    if d not in src:
        return fail("generated tests do not match corpus digest " + d)
    n = src.count('test "module-graph:')
    if n != len(doc["cases"]):
        return fail("generated %d tests != %d graphs" % (n, len(doc["cases"])))
    for c in doc["cases"]:
        if '"module-graph:' + c["name"] + '"' not in src:
            return fail("generated tests missing graph " + c["name"])
    print("  generated graph tests: %d = corpus %d, digest %s OK" %
          (n, len(doc["cases"]), d))
    return True


def gate_negative_coverage(doc):
    """A four-tuple suite of only successful graphs cannot detect a broken
    error channel. Require link errors, evaluation errors and a rejected
    dynamic import, all with a non-empty error field."""
    errs = [c for c in doc["cases"] if c["expect"].startswith("ERR|")]
    names = {c["name"] for c in errs}
    required = {"g45_link_missing_export", "g47_cycle_tdz",
                "g48_module_throws"}
    if not required.issubset(names):
        return fail("negative graphs missing: %s" %
                    ", ".join(sorted(required - names)))
    if len(errs) < 4:
        return fail("only %d negative graphs" % len(errs))
    rejection = [c for c in doc["cases"]
                 if c["name"] == "g50_dynamic_import_failure"]
    if not rejection or "TypeError" not in rejection[0]["expect"]:
        return fail("dynamic-import rejection is not observable")
    # Every tuple must have exactly four fields.
    for c in doc["cases"]:
        if len(c["expect"].split("|")) != 4:
            return fail("malformed four-tuple: " + c["name"])
    print("  negative coverage: %d error graphs, 4-field tuples OK" % len(errs))
    return True


def main():
    with open(CASES, encoding="utf-8") as f:
        doc = json.load(f)
    print("P3 module-graph four-tuple gates")
    results = [gate_oracle(doc), gate_generated(doc), gate_negative_coverage(doc)]
    return 0 if all(results) else 1


if __name__ == "__main__":
    sys.exit(main())
