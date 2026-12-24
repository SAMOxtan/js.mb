#!/usr/bin/env python3
"""jillclimb-style conformance measurement for js.mb.

Three commands mirror jillclimb's tests/conformance/BUILD.bazel pipeline:

    case_plan   -> case_plan.tsv   (one action per case, consecutive ordinals)
    case_results-> results.tsv    (one observation per case, exact shards)
    grade       -> conformance.json (per-profile scores, FAIL/XPASS/missing)

Rules are taken verbatim from jillclimb's .agents/skills/conformance/SKILL.md
and AGENTS.md:

  * "Each case counts once per profile. A timeout, crash or missing
    observation earns no credit, even when the test expects a throw."
  * "Profiles overlap. Report each profile's passes over its required cases
    separately from its grade. Both modes fail on FAIL and XPASS. ... An
    unexpected pass still counts as a raw pass."
  * "Test262 scores staging and unfinished proposals separately from required
    cases. A variant in both groups counts once, under staging. Staging cases
    can fail the grade."
  * "Expect the pinned number of rows, consecutive ordinals from zero and
    byte-for-byte agreement between runs."

The upstream pin here is the project's own test262 SHA (see full_gap.py), not
jillclimb's @test262_data pin; the *measurement discipline* is what is
aligned. Profiles are therefore:
    required = charter engine_exec cases (89,403)
    staging  = test/staging/            (2,769)
    intl402  = test/intl402/            (6,842)
    full     = every expanded execution (99,014)
"""
import argparse
import collections
import gzip
import hashlib
import io
import json
import os
import sys
import tarfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import full_gap as fg
import parallel_gap as pg

PLAN = "/data/workspace/jillclimb_align/case_plan.tsv"
RESULTS = "/data/workspace/jillclimb_align/results.tsv"
GRADE = "/data/workspace/jillclimb_align/conformance.json"
HEADER_PLAN = "ordinal\tprofile\tid\texpected\tcapability\n"
HEADER_RES = "ordinal\tverdict\tobservation\tshard\n"


def digest(path):
    return hashlib.sha256(open(path, "rb").read()).hexdigest()[:16]


def load_files():
    with gzip.open(fg.CACHE, "rt", encoding="utf-8") as f:
        d = json.load(f)
    return d["files"] if isinstance(d, dict) and "files" in d else d


def profile_of(c):
    p = c["path"]
    if p.startswith("test/staging/"):
        return "staging"
    if p.startswith("test/intl402/"):
        return "intl402"
    return "required"


def cmd_plan(out):
    idx = json.load(gzip.open(fg.INDEX, "rt", encoding="utf-8"))
    cases = idx["cases"]
    counts = collections.Counter()
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        f.write(HEADER_PLAN)
        for n, c in enumerate(cases):
            pr = profile_of(c)
            counts[pr] += 1
            f.write("%d\t%s\t%s\t%s\t%s\n" %
                    (n, pr, c["id"], c["expected"], c["capability"]))
    print("case_plan: %d cases, consecutive ordinals 0..%d" %
          (len(cases), len(cases) - 1))
    print("  profiles %s" % dict(sorted(counts.items())))
    print("  sha=%s digest=%s" % (fg.SHA, digest(out)))
    return 0


def chunk_docs(archive_path, run_id):
    """Yield (batch, chunk, doc) for every checkpoint in a ci-status tarball."""
    t = tarfile.open(archive_path)
    pref = "/gap/run-%s/" % run_id
    seen = set()
    for m in t.getmembers():
        n = m.name
        if pref not in n or not n.endswith(".json") or "-chunk-" not in n:
            continue
        base = os.path.basename(n)
        if base in seen:
            continue
        seen.add(base)
        try:
            d = json.load(t.extractfile(m))
        except (ValueError, KeyError, tarfile.TarError):
            continue
        if "batch" not in d or "chunk" not in d:
            continue
        yield d["batch"], d["chunk"], d
    t.close()


def cmd_observe(archive, run_id, out):
    files = load_files()
    idx = json.load(gzip.open(fg.INDEX, "rt", encoding="utf-8"))
    all_cases = idx["cases"]
    plan_by_id = {c["id"]: n for n, c in enumerate(all_cases)}
    executables = [c for c in all_cases if c["tier"] == "engine_exec"]
    nb = (len(executables) + fg.BATCH_SIZE - 1) // fg.BATCH_SIZE
    buckets = fg.balanced_batches(executables, files, nb)

    docs = {(b, k): d for b, k, d in chunk_docs(archive, run_id)}
    print("observe: %d chunk checkpoints from run %s" % (len(docs), run_id))

    # verdict[ordinal] = (verdict, observation, shard)
    verdict = [None] * len(all_cases)
    chunk_stat = collections.Counter()
    mismatch = []
    parts_cache = {}

    for (b, k), d in sorted(docs.items()):
        nchunks = d.get("nchunks", 0)
        if nchunks <= 0 or b >= nb or k >= nchunks:
            mismatch.append("batch %d chunk %d: bad nchunks=%d" % (b, k, nchunks))
            continue
        if (b, nchunks) not in parts_cache:
            parts_cache[(b, nchunks)] = pg.split_chunks(buckets[b], files, nchunks)
        parts = parts_cache[(b, nchunks)]
        ids = [c["id"] for c in parts[k]]
        shard = "batch-%d-chunk-%d" % (b, k)
        bad = bool(d.get("integrity_problems"))
        fails = {}
        for fc in d.get("failed_cases", []):
            fails[fc["id"]] = fc
        # Exact shard accounting: the checkpoint's own denominator must equal
        # the deterministic slice, or the observation is not attributable.
        if d.get("cases") != len(ids) and not bad:
            mismatch.append("%s: cases=%d != plan=%d" %
                            (shard, d.get("cases", -1), len(ids)))
        npass = 0
        nfail = 0
        for cid in ids:
            n = plan_by_id[cid]
            if bad:
                v, obs = "MISSING", "no observation (crash/timeout)"
                chunk_stat["missing"] += 1
            elif cid in fails:
                fc = fails[cid]
                obs = fc.get("actual") or "(no FAILED line)"
                expected = fc.get("expected") or ""
                # expected != OK and engine returned OK: the engine passed a
                # case the suite expected to throw. jillclimb calls this
                # XPASS; it is still a raw pass but fails the grade.
                if expected != "OK" and obs == "OK":
                    # jillclimb: "An unexpected pass still counts as a raw
                    # pass" AND "Both modes fail on FAIL and XPASS". For the
                    # shard's own moon-test accounting it is still a FAILED
                    # assertion; only the grade's raw_pass column credits it.
                    v = "XPASS"
                    nfail += 1
                else:
                    v = "FAIL"
                    nfail += 1
                chunk_stat[v] += 1
            else:
                v, obs = "PASS", ""
                npass += 1
                chunk_stat["PASS"] += 1
            if verdict[n] is not None:
                mismatch.append("duplicate observation for ordinal %d (%s)" % (n, cid))
            verdict[n] = (v, obs, shard)
        # Reconcile PASS/FAIL/XPASS/MISSING against the shard's own numbers.
        if not bad:
            want_pass = npass
            want_fail = nfail
            if (want_pass != d.get("passed") or want_fail != d.get("failures")):
                mismatch.append("%s: reconstructed %d pass/%d fail != doc %d/%d" %
                                (shard, want_pass, want_fail,
                                 d.get("passed", -1), d.get("failures", -1)))

    # Every case in the plan gets exactly one observation (or MISSING).
    for n, c in enumerate(all_cases):
        if verdict[n] is None:
            verdict[n] = ("MISSING", "no checkpoint published", "-")
            chunk_stat["missing"] += 1

    with open(out, "w", encoding="utf-8", newline="\n") as f:
        f.write(HEADER_RES)
        for n, (v, obs, shard) in enumerate(verdict):
            f.write("%d\t%s\t%s\t%s\n" % (n, v, obs.replace("\t", "\\t"), shard))
    print("  verdicts %s" % dict(sorted(chunk_stat.items())))
    print("  rows=%d digest=%s" % (len(verdict), digest(out)))
    if mismatch:
        print("  SHARD MISMATCHES (%d), first 8:" % len(mismatch))
        for m in mismatch[:8]:
            print("   ", m)
        return 1
    print("  exact shard accounting OK")
    return 0


def cmd_grade(plan, results, out, commit, started):
    pl = [l.rstrip("\n").split("\t") for l in
          open(plan, encoding="utf-8")][1:]
    rs = [l.rstrip("\n").split("\t") for l in
          open(results, encoding="utf-8")][1:]
    if len(pl) != len(rs):
        print("FAIL: plan rows %d != results rows %d" % (len(pl), len(rs)))
        return 1
    for n, (p, r) in enumerate(zip(pl, rs)):
        if int(p[0]) != n or int(r[0]) != n:
            print("FAIL: ordinal discontinuity at %d" % n)
            return 1

    profiles = collections.defaultdict(lambda: collections.Counter())
    details = []
    for p, r in zip(pl, rs):
        ordinal, pr, cid, expected, cap = p
        v, obs, shard = r[0 + 1], r[2], r[3]
        c = profiles[pr]
        c["required"] += 1
        c[v] += 1
        # "An unexpected pass still counts as a raw pass."
        raw_pass = v in ("PASS", "XPASS")
        c["raw_pass"] += 1 if raw_pass else 0
        # "Both modes fail on FAIL and XPASS"; a missing observation earns
        # no credit even when the test expects a throw.
        c["grade_fail"] += 1 if v in ("FAIL", "XPASS", "MISSING") else 0
        if v != "PASS":
            details.append({"id": cid, "verdict": v, "reason": obs,
                            "shard": shard, "profile": pr})

    doc = {
        "engine_commit": commit,
        "suite_sha": fg.SHA,
        "started_at": started,
        "plan_rows": len(pl),
        "plan_digest": digest(plan),
        "results_digest": digest(results),
        "profiles": {},
        "case_details": details,
        "rules": [
            "Each case counts once per profile",
            "FAIL and XPASS fail the grade; XPASS is still a raw pass",
            "timeout/crash/missing observation earns no credit, even when a throw is expected",
            "staging is scored separately and can fail the grade",
        ],
    }
    for pr in sorted(profiles):
        c = profiles[pr]
        doc["profiles"][pr] = {
            "required_cases": c["required"],
            "raw_passes": c["raw_pass"],
            "pass_rate": round(100.0 * c["raw_pass"] / c["required"], 4)
                          if c["required"] else 0.0,
            "grade_failures": c["grade_fail"],
            "PASS": c["PASS"], "FAIL": c["FAIL"],
            "XPASS": c["XPASS"], "MISSING": c["MISSING"],
        }
    # Overlapping composite profiles, still reported separately (jillclimb:
    # "Profiles overlap. Report each profile's passes ... separately").
    for name, keys in (("required+staging", ("required", "staging")),
                       ("full", ("required", "staging", "intl402"))):
        acc = collections.Counter()
        for k in keys:
            acc.update(profiles[k])
        doc["profiles"][name] = {
            "required_cases": acc["required"],
            "raw_passes": acc["raw_pass"],
            "pass_rate": round(100.0 * acc["raw_pass"] / acc["required"], 4)
                          if acc["required"] else 0.0,
            "grade_failures": acc["grade_fail"],
            "PASS": acc["PASS"], "FAIL": acc["FAIL"],
            "XPASS": acc["XPASS"], "MISSING": acc["MISSING"],
        }
    with open(out, "w", encoding="utf-8") as f:
        json.dump(doc, f, ensure_ascii=False, indent=1)
        f.write("\n")

    print("conformance grade (jillclimb rules)")
    print("  engine %s / suite %s / plan %d rows" %
          (commit, fg.SHA, len(pl)))
    print("  plan_digest=%s results_digest=%s" %
          (doc["plan_digest"], doc["results_digest"]))
    for pr, d in doc["profiles"].items():
        print("  %-18s %6d cases  %6d raw pass  %7.4f%%  grade_fail %d "
              "(FAIL %d XPASS %d MISSING %d)" %
              (pr, d["required_cases"], d["raw_passes"], d["pass_rate"],
               d["grade_failures"], d["FAIL"], d["XPASS"], d["MISSING"]))
    return 0


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd")
    p = sub.add_parser("plan")
    p.add_argument("--out", default=PLAN)
    o = sub.add_parser("observe")
    o.add_argument("--archive", required=True)
    o.add_argument("--run", required=True)
    o.add_argument("--out", default=RESULTS)
    g = sub.add_parser("grade")
    g.add_argument("--plan", default=PLAN)
    g.add_argument("--results", default=RESULTS)
    g.add_argument("--out", default=GRADE)
    g.add_argument("--commit", default="")
    g.add_argument("--started", default="")
    a = ap.parse_args()
    if a.cmd == "plan":
        return cmd_plan(a.out)
    if a.cmd == "observe":
        return cmd_observe(a.archive, a.run, a.out)
    if a.cmd == "grade":
        return cmd_grade(a.plan, a.results, a.out, a.commit, a.started)
    ap.print_help()
    return 1


if __name__ == "__main__":
    sys.exit(main())
