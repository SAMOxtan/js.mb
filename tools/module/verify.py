#!/usr/bin/env python3
"""P3-S1 gates. Three invariants, all machine-checked against on-disk assets:

1. Node re-derives every syntax expectation in cases.json (vm.Script for the
   Script goal, vm.SourceTextModule for the Module goal).
2. The generated MoonBit tests are complete and match the corpus digest.
3. ParseGoal is a SYNTAX-only capability: no goal-aware `evaluate` facade,
   `goal_syntax` prefixes its result with SYNTAX:, and the locked test262
   snapshot still records `module_goal: null` (P3-S8 is the only legal unlock).

Rule 3 is the anti-demo guard: a module-goal case must never be reported as a
passing *execution* while ModuleEvaluation (P3-S3) does not exist.
"""
import hashlib
import json
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
CASES = os.path.join(ROOT, "tools", "module", "cases.json")
ORACLE = os.path.join(ROOT, "tools", "module", "oracle.mjs")
GENERATED = os.path.join(ROOT, "src", "core", "module_syntax_generated_wbtest.mbt")
CONFORMANCE = os.path.join(ROOT, "conformance.json")
HOST = os.path.join(ROOT, "src", "host", "host.mbt")
ENGINE = os.path.join(ROOT, "src", "core", "engine.mbt")


def fail(msg):
    print("  FAIL:", msg)
    return False


def gate_oracle(doc):
    try:
        proc = subprocess.run(
            ["node", "--experimental-vm-modules", ORACLE],
            text=True, capture_output=True, timeout=180, cwd=ROOT)
    except (OSError, subprocess.TimeoutExpired) as exc:
        return fail("Node syntax oracle unavailable: %s" % exc)
    if proc.returncode != 0:
        return fail("Node syntax oracle: " + proc.stderr.strip()[:400])
    line = proc.stdout.strip().splitlines()[-1]
    r = json.loads(line)
    if r["major"] != doc["node_major"]:
        return fail("Node major mismatch: %s" % r)
    if r["bad"] != 0 or r["total"] != len(doc["cases"]):
        return fail("oracle totals: %s" % r)
    print("  Node v%s syntax oracle: %d cases, %d independently checked, 0 mismatches OK"
          % (r["major"], r["total"], r["node_checked"]))
    return True


def gate_generated(doc):
    d = hashlib.sha256(json.dumps(doc["cases"], ensure_ascii=False,
                                  sort_keys=True).encode("utf-8")).hexdigest()[:16]
    if not os.path.exists(GENERATED):
        return fail("MISSING generated module syntax tests")
    src = open(GENERATED, encoding="utf-8").read()
    if d not in src:
        return fail("generated tests do not match corpus digest " + d)
    n = src.count('test "module-syntax:')
    if n != len(doc["cases"]):
        return fail("generated %d tests, corpus has %d" % (n, len(doc["cases"])))
    print("  generated tests: %d = corpus %d, digest %s OK" % (n, len(doc["cases"]), d))
    return True


def gate_conformance_fields(doc):
    with open(CONFORMANCE, encoding="utf-8") as f:
        c = json.load(f)
    d = hashlib.sha256(json.dumps(doc["cases"], ensure_ascii=False,
                                  sort_keys=True).encode("utf-8")).hexdigest()[:16]
    ok = True
    if c.get("p3s1_cases") != len(doc["cases"]):
        ok = fail("conformance.json p3s1_cases drift") and ok
    if c.get("p3s1_digest") != d:
        ok = fail("conformance.json p3s1_digest drift") and ok
    if ok:
        print("  conformance snapshot: p3s1 %d cases, digest %s OK" %
              (len(doc["cases"]), d))
    return ok


def gate_no_false_execution():
    ok = True
    eng = open(ENGINE, encoding="utf-8").read()
    if re.search(r"^pub\s+fn\s+evaluate_goal\b", eng, re.M):
        ok = fail("a goal-aware evaluate facade exists before P3-S3") and ok
    host = open(HOST, encoding="utf-8").read()
    if '"SYNTAX:OK:"' not in host or '"SYNTAX:THROW:"' not in host:
        ok = fail("goal_syntax must prefix results with SYNTAX:") and ok
    if re.search(r"^pub\s+fn\s+eval_t262\b[^\n]*goal", host, re.M):
        ok = fail("eval_t262 must stay single-goal until P3-S8") and ok
    with open(CONFORMANCE, encoding="utf-8") as f:
        c = json.load(f)
    if c.get("module_goal") is not None:
        ok = fail("module_goal must remain null until P3-S8") and ok
    if ok:
        print("  ParseGoal is syntax-only; module_goal=null; no false execution OK")
    return ok


def main():
    with open(CASES, encoding="utf-8") as f:
        doc = json.load(f)
    print("P3-S1 module syntax gates")
    results = [gate_oracle(doc), gate_generated(doc),
               gate_conformance_fields(doc), gate_no_false_execution()]
    if not all(results):
        print("P3-S1 GATES FAILED")
        return 1
    print("P3-S1 GATES OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
