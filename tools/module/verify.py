#!/usr/bin/env python3
"""P3 module gates. Four machine-checked invariants against on-disk assets:

1. Node re-derives every SYNTAX expectation in cases.json (vm.Script for the
   Script goal, vm.SourceTextModule for the Module goal).
2. Node re-derives every whole-graph FOUR-TUPLE expectation in
   graph_cases.json (graph_verify.py), and the generated tests match it.
3. The 16.2 graph is a real capability: `evaluate_module_graph` exists,
   module-goal test262 cases are emitted through `eval_t262_module`, and the
   module-goal skip is gone from the frozen baseline.
4. `conformance.json` records the true module-goal denominator instead of
   the P3-S1 `null` placeholder.

The old P3-S1 anti-demo guard (`module_goal: null`, "no goal-aware evaluate")
is GONE: a module-goal case is now reported as a pass only if the real
ParseModule → Link → Evaluate pipeline ran. Faking an "OK" without that
pipeline is still impossible because `eval_t262_module` is the only emitter
for module-goal cases and it calls `evaluate_module_graph`.
"""
import hashlib
import json
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
CASES = os.path.join(ROOT, "tools", "module", "cases.json")
GRAPH_CASES = os.path.join(ROOT, "tools", "module", "graph_cases.json")
GRAPH_VERIFY = os.path.join(ROOT, "tools", "module", "graph_verify.py")
ORACLE = os.path.join(ROOT, "tools", "module", "oracle.mjs")
GENERATED = os.path.join(ROOT, "src", "core", "module_syntax_generated_wbtest.mbt")
CONFORMANCE = os.path.join(ROOT, "conformance.json")
HOST = os.path.join(ROOT, "src", "host", "host.mbt")
ENGINE = os.path.join(ROOT, "src", "core", "engine.mbt")
T262_MANIFEST = os.path.join(ROOT, "tools", "t262", "manifest.json")
T262_BASELINE = os.path.join(ROOT, "tools", "t262", "skip_baseline.json")
T262_GENERATED = os.path.join(
    ROOT, "src", "host", "t262_generated_wbtest.mbt")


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
    print("  generated syntax tests: %d = corpus %d, digest %s OK" %
          (n, len(doc["cases"]), d))
    return True


def gate_graph_corpus():
    """The whole-graph four-tuple corpus is re-verified by Node on every
    build; a committed stamp is not evidence."""
    try:
        proc = subprocess.run([sys.executable, GRAPH_VERIFY],
                              text=True, capture_output=True, timeout=300,
                              cwd=ROOT)
    except (OSError, subprocess.TimeoutExpired) as exc:
        return fail("graph four-tuple gates unavailable: %s" % exc)
    for line in (proc.stdout or "").strip().splitlines():
        print("  " + line)
    if proc.returncode != 0:
        print("  " + (proc.stderr or "").strip()[:400], file=sys.stderr)
        return fail("graph four-tuple gates failed")
    return True


def gate_module_capability():
    ok = True
    eng = open(ENGINE, encoding="utf-8").read()
    host = open(HOST, encoding="utf-8").read()
    if not re.search(r"^pub\s+fn\s+evaluate_module_graph\b", eng, re.M):
        ok = fail("evaluate_module_graph facade is missing") and ok
    if not re.search(r"^pub\s+fn\s+eval_t262_module\b", host, re.M):
        ok = fail("eval_t262_module (module-goal protocol) is missing") and ok
    if not re.search(r"^pub\s+fn\s+observe_module_graph\b", host, re.M):
        ok = fail("observe_module_graph (four-tuple protocol) is missing") and ok
    with open(T262_BASELINE, encoding="utf-8") as f:
        base = json.load(f)
    caps = set(base.get("capabilities", {}))
    if "module-goal" in caps or "module-linking" in caps:
        ok = fail("module-goal / module-linking skips are still frozen") and ok
    with open(T262_GENERATED, encoding="utf-8") as f:
        emitted = f.read()
    n_module = emitted.count("eval_t262_module(")
    if n_module == 0:
        ok = fail("no module-goal case is emitted as an execution") and ok
    with open(CONFORMANCE, encoding="utf-8") as f:
        c = json.load(f)
    if c.get("module_goal") != n_module:
        ok = fail("conformance.module_goal=%r but %d module cases emitted" %
                  (c.get("module_goal"), n_module)) and ok
    with open(T262_MANIFEST, encoding="utf-8") as f:
        m = json.load(f)
    if m.get("skipped") != len(base.get("cases", [])):
        ok = fail("manifest.skipped != frozen baseline size") and ok
    if ok:
        print("  16.2 graph capability: %d module-goal execution(s), 0 module skips OK"
              % n_module)
    return ok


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
    with open(GRAPH_CASES, encoding="utf-8") as f:
        graphs = json.load(f)["cases"]
    gd = hashlib.sha256(json.dumps(graphs, ensure_ascii=False,
                                   sort_keys=True).encode("utf-8")).hexdigest()[:16]
    if c.get("module_graph_cases") != len(graphs):
        ok = fail("conformance.json module_graph_cases drift") and ok
    if c.get("module_graph_digest") != gd:
        ok = fail("conformance.json module_graph_digest drift") and ok
    if ok:
        print("  conformance snapshot: p3s1 %d cases / %d module graphs, digests OK" %
              (len(doc["cases"]), len(graphs)))
    return ok


def main():
    with open(CASES, encoding="utf-8") as f:
        doc = json.load(f)
    print("P3 module gates (syntax + graph execution + conformance)")
    results = [gate_oracle(doc), gate_generated(doc), gate_graph_corpus(),
               gate_module_capability(), gate_conformance_fields(doc)]
    if not all(results):
        print("P3 MODULE GATES FAILED")
        return 1
    print("P3 MODULE GATES OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
