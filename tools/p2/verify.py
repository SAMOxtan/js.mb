#!/usr/bin/env python3
"""P2 conformance gates. Four machine-checked invariants:

  1. The checked-in expectation table is internally consistent (digest).
  2. The generated MoonBit tests match that table exactly (no hand edits).
  3. Node re-runs every case and agrees with every checked-in expectation.
  4. The host layer contains no core semantics, and the recorded coverage
     snapshot matches the on-disk assets (accurate-coverage discipline).

A green build may not silently drop a case, hand-edit an expectation, or
report a denominator that the assets do not support.
"""
import hashlib, json, os, re, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
CASES = os.path.join(HERE, "spec_cases.json")
ORACLE = os.path.join(HERE, "oracle.mjs")
GENERATED = os.path.join(ROOT, "src", "core", "p2_generated_wbtest.mbt")
CONFORMANCE = os.path.join(ROOT, "conformance.json")


def fail(msg):
    print("  FAIL", msg)
    return False


def digest(cases):
    payload = [[c["id"], c["clause"], c["src"], c["expect"]] for c in cases]
    return hashlib.sha256(json.dumps(payload, ensure_ascii=False,
                                     sort_keys=True).encode("utf-8")).hexdigest()[:16]


def gate_cases(doc):
    d = digest(doc["cases"])
    if doc.get("digest") != d:
        return fail("spec_cases.json digest %s != computed %s" % (doc.get("digest"), d))
    ids = [c["id"] for c in doc["cases"]]
    if len(ids) != len(set(ids)):
        return fail("duplicate case ids")
    # An empty String IS a valid expectation (e.g. `o.m.name === ""`);
    # only a missing key or a non-string value is malformed.
    if any(not isinstance(c.get("expect"), str) for c in doc["cases"]):
        return fail("case with a missing/non-string expectation (run gen.py --update-oracle)")
    print("  p2 spec cases: %d, digest %s OK" % (len(doc["cases"]), d))
    return True


def gate_generated(doc):
    if not os.path.exists(GENERATED):
        return fail("MISSING src/core/p2_generated_wbtest.mbt")
    with open(GENERATED, encoding="utf-8") as f:
        src = f.read()
    n = src.count('test "p2:')
    if n != len(doc["cases"]):
        return fail("generated %d tests != %d spec cases" % (n, len(doc["cases"])))
    m = re.search(r"// digest: ([0-9a-f]{16})\s+cases: (\d+)", src)
    if not m or m.group(1) != doc["digest"] or int(m.group(2)) != n:
        return fail("generated header digest/count mismatch")
    print("  generated p2 tests: %d = spec cases %d, digest OK" % (n, n))
    return True


def gate_oracle(doc):
    try:
        proc = subprocess.run(["node", ORACLE], text=True, capture_output=True,
                              timeout=180)
    except (OSError, subprocess.TimeoutExpired) as exc:
        return fail("node oracle unavailable: %s" % exc)
    if proc.stderr.strip():
        print("  oracle stderr:", proc.stderr.strip()[:400])
    try:
        result = json.loads(proc.stdout.strip().splitlines()[-1])
    except (ValueError, IndexError):
        return fail("oracle output was not JSON: %r" % proc.stdout[:200])
    if proc.returncode != 0 or result.get("bad", 1) != 0:
        return fail("Node disagrees with %s checked-in expectation(s)" % result.get("bad"))
    if result.get("node_major") != doc.get("node_major"):
        return fail("Node major %s != recorded %s" %
                    (result.get("node_major"), doc.get("node_major")))
    print("  Node %s oracle: %d cases, 0 divergences OK" %
          (result["node"], result["total"]))
    return True


# Core semantics must never be re-implemented in the host layer.
FORBIDDEN = ("FThrow(", "error_obj(", "update_empty(", "comp_value(",
             "RT.jobs", "eval_expr(", "env_get_binding_value(", "put_value(",
             "make_func(", "new_env(")


def gate_layering():
    host = os.path.join(ROOT, "src", "host")
    ok = True
    for name in sorted(os.listdir(host)):
        if not name.endswith(".mbt"):
            continue
        with open(os.path.join(host, name), encoding="utf-8") as f:
            src = f.read()
        hits = [t for t in FORBIDDEN if t in src]
        if hits:
            ok = fail("src/host/%s contains core semantics: %s" % (name, ", ".join(hits))) and ok
    core_pkg = os.path.join(ROOT, "src", "core", "moon.pkg")
    with open(core_pkg, encoding="utf-8") as f:
        if "/host" in f.read():
            ok = fail("core imports host (DAG violation)") and ok
    if ok:
        print("  layering: host has no core semantics, core does not import host OK")
    return ok


# The published facade is deliberately small. P2's new modules must not
# widen it, and host/cli may only use facade symbols (plus char_of, which is
# a pure helper consumed by generated conformance sources).
P2_MODULES = ("completion.mbt", "reference.mbt", "descriptor.mbt",
              "destructure.mbt", "envrec.mbt", "stmt_comp.mbt",
              "module_syntax.mbt", "module_record.mbt", "module_link.mbt",
              "module_eval.mbt")
# P3-S1 registers ONE new curated facade symbol: parse_goal_report is the
# ParseGoal *syntax* hook. Registering it here is an explicit, reviewed
# widening of the embed surface (it is not an evaluation entry point).
# R85 registers evaluate_with_modules: the Script-goal fixture registry
# entry used by test262 `flags: [async]` dynamic-import cases.
FACADE_SYMBOLS = {"evaluate", "eval", "eval_with_output", "version",
                  "char_of", "run_pending_jobs", "parse_goal_report",
                  "evaluate_module_graph", "evaluate_with_modules"}


def gate_embed_surface():
    ok = True
    core = os.path.join(ROOT, "src", "core")
    for name in P2_MODULES:
        with open(os.path.join(core, name), encoding="utf-8") as f:
            src = f.read()
        # A `pub(all) struct` in module_record.mbt is a MoonBit type-system
        # necessity (public RT holds Array[ModuleRecord]); it exports no
        # constructor, accessor or behaviour. What matters for the embed
        # surface is that no FUNCTION/VALUE is published from these modules.
        pubs = re.findall(r"^pub(?:\(all\))?\s+(?:fn|let|const)\s+(\w+)",
                          src, re.M)
        if pubs:
            ok = fail("P2 module %s widens the facade: %s" %
                      (name, ", ".join(pubs))) and ok
    used = set()
    for pkg in ("host", "cli"):
        d = os.path.join(ROOT, "src", pkg)
        for name in os.listdir(d):
            if name.endswith(".mbt"):
                with open(os.path.join(d, name), encoding="utf-8") as f:
                    used |= set(re.findall(r"@jsmb\.(\w+)", f.read()))
    extra = used - FACADE_SYMBOLS
    if extra:
        ok = fail("host/cli depend on non-facade core symbols: %s" %
                  ", ".join(sorted(extra))) and ok
    if ok:
        print("  embed surface: P2 modules publish 0 symbols; host/cli use %d facade symbols OK" %
              len(used))
    return ok


DIFF_DIR = os.path.join(ROOT, "tools", "diff")
QUAD_ORACLE = os.path.join(DIFF_DIR, "quad_oracle.mjs")
CHECK_DETECTORS = os.path.join(DIFF_DIR, "check_detectors.mjs")
METAMORPHIC = os.path.join(DIFF_DIR, "metamorphic.py")
NEGATIVE = os.path.join(DIFF_DIR, "negative_controls.json")
REGRESSIONS = os.path.join(DIFF_DIR, "regressions.json")


def gate_quad_oracle():
    """Re-run the reference four-tuple oracle in CI. A stamp committed before
    the push is not evidence; the corpus must be re-verified on every build."""
    try:
        proc = subprocess.run(
            [sys.executable, METAMORPHIC, "--verify-oracle", "--check-only"],
            text=True, capture_output=True, timeout=300, cwd=ROOT)
    except (OSError, subprocess.TimeoutExpired) as exc:
        return fail("metamorphic re-verification unavailable: %s" % exc)
    if proc.returncode != 0:
        print("  " + (proc.stdout or "").strip()[:400])
        print("  " + (proc.stderr or "").strip()[:400], file=sys.stderr)
        return fail("Node four-tuple oracle reported a divergence or stamp drift")
    print("  " + proc.stdout.strip().splitlines()[-1])
    return True


def gate_detectors():
    """Each of the four observables must be independently effective. A
    constant observation function would make every metamorphic group pass;
    the negative controls are what makes the harness non-vacuous."""
    try:
        proc = subprocess.run(["node", CHECK_DETECTORS], text=True,
                              capture_output=True, timeout=180, cwd=ROOT)
    except (OSError, subprocess.TimeoutExpired) as exc:
        return fail("detector check unavailable: %s" % exc)
    if proc.returncode != 0:
        print("  " + (proc.stdout or "").strip()[:400])
        return fail("a four-tuple field is not independently observable")
    with open(NEGATIVE, encoding="utf-8") as f:
        controls = json.load(f).get("controls", [])
    print("  detectors: %d independent fields, all isolated OK" % len(controls))
    return True


def gate_regressions():
    """Frozen, delta-minimized historical divergences must be replayable:
    every minimized variant must now agree with its base under the Node
    four-tuple. An empty corpus is a valid state, not a skipped gate."""
    with open(REGRESSIONS, encoding="utf-8") as f:
        doc = json.load(f)
    if doc.get("schema") != 1:
        return fail("regressions.json schema drift")
    groups = doc.get("groups", [])
    payload = []
    for g in groups:
        if not g.get("base_src"):
            return fail("frozen group %s has no base_src" % g.get("name"))
        payload.append({"name": g["name"],
                        "srcs": [g["base_src"]] +
                                [v["src"] for v in g.get("variants", [])]})
    if payload:
        try:
            proc = subprocess.run(["node", QUAD_ORACLE], text=True,
                                  input=json.dumps(payload, ensure_ascii=False),
                                  capture_output=True, timeout=180, cwd=ROOT)
        except (OSError, subprocess.TimeoutExpired) as exc:
            return fail("regression replay unavailable: %s" % exc)
        if proc.returncode != 0:
            return fail("a frozen regression still diverges")
    print("  frozen regressions: %d groups, replay %s OK" %
          (len(groups), "verified" if payload else "empty (no recorded divergences)"))
    return True


def gate_conformance(doc):
    if not os.path.exists(CONFORMANCE):
        return fail("MISSING conformance.json")
    with open(CONFORMANCE, encoding="utf-8") as f:
        c = json.load(f)
    with open(os.path.join(ROOT, "tools", "t262", "manifest.json"), encoding="utf-8") as f:
        m = json.load(f)
    with open(os.path.join(ROOT, "tools", "t262", "skip_baseline.json"), encoding="utf-8") as f:
        s = json.load(f)
    with open(os.path.join(ROOT, "tools", "diff", "groups.json"), encoding="utf-8") as f:
        g = json.load(f)
    # Count the published name inventory from source so the snapshot cannot
    # drift when a symbol becomes package-private. This is a name count,
    # NOT a behavioural-compatibility claim.
    pub_count = 0
    core_dir = os.path.join(ROOT, "src", "core")
    for name in os.listdir(core_dir):
        if name.endswith(".mbt") and not name.endswith("_wbtest.mbt"):
            with open(os.path.join(core_dir, name), encoding="utf-8") as f:
                pub_count += len(re.findall(
                    r"^pub(?:\(all\))?\s+(?:fn|struct|enum|type)\s+\w+",
                    f.read(), re.M))
    checks = [
        ("test262_commit", m["commit"]),
        ("suite_digest", m["suite_digest"]),
        ("skip_digest", s["skip_digest"]),
        ("expanded", m["total_expanded"]),
        ("skipped", m["skipped"]),
        ("executed", m["runnable"]),
        ("emitted", m["emitted"]),
        ("metamorphic_digest", g["corpus_digest"]),
        ("metamorphic_variants", g["oracle_observations"]),
        ("p2_cases", len(doc["cases"])),
        ("p2_digest", doc["digest"]),
        ("quad_observables", 4),
        ("negative_controls", len(json.load(open(NEGATIVE, encoding="utf-8"))["controls"])),
        ("metamorphic_observations", g["oracle_observations"]),
        ("metamorphic_node_major", g["oracle_node_major"]),
        ("core_public_symbols", pub_count),
    ]
    ok = True
    for key, expected in checks:
        if c.get(key) != expected:
            ok = fail("conformance.json %s=%r, asset says %r" %
                      (key, c.get(key), expected)) and ok
    if ok:
        print("  conformance snapshot: %d fields match on-disk assets OK" % len(checks))
    return ok


def main():
    with open(CASES, encoding="utf-8") as f:
        doc = json.load(f)
    print("P2 conformance gates")
    results = [gate_cases(doc), gate_generated(doc), gate_oracle(doc),
               gate_layering(), gate_embed_surface(),
               gate_quad_oracle(), gate_detectors(), gate_regressions(),
               gate_conformance(doc)]
    return 0 if all(results) else 1


if __name__ == "__main__":
    sys.exit(main())
