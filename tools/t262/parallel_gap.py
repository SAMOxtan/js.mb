#!/usr/bin/env python3
"""Parallel full-test262 driver for the GitHub Actions workflow.

One workflow run starts N matrix jobs. Each job:

  1. fetches the js.mb tree with ONE codeload tarball (instead of the old
     per-blob Git Data API walk, which issued 108 serial HTTP requests);
  2. fetches the official test262 tarball at the pinned SHA;
  3. emits exactly one batch of generated MoonBit tests;
  4. runs `moon test --release -p ... -f ... -j $(nproc)` with the TLSF
     allocator enabled (MoonBit docs: MOON_WASM_NEW_ALLOCATOR=1);
  5. writes a machine-readable batch result to a non-triggering branch.

A final report job aggregates every batch into one honest gap report and
computes the measured throughput against the old single-batch baseline.

Zero third-party Actions, zero PAT: only curl, Python stdlib, the official
MoonBit installer and the workflow's own GITHUB_TOKEN.
"""
import argparse
import base64
import collections
import glob
import gzip
import hashlib
import json
import os
import re
import sys
import time
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, HERE)
import full_gap as fg  # noqa: E402

GENERATED = os.path.join(ROOT, "src", "host", "full_t262_gap_wbtest.mbt")
# Measured on the pre-change workflow: 1200 full-gap cases in ~91 s.
BASELINE_CASES_PER_SEC = 1200.0 / 91.0
CRASH_MARKERS = ("SIGTRAP", "Fatal JavaScript out of memory",
                 "Active test at executable exit", "signal:")


def sha_digest(obj):
    return hashlib.sha256(json.dumps(obj, ensure_ascii=False,
                                     sort_keys=True).encode("utf-8")).hexdigest()[:16]


# ---------------------------------------------------------------------------
# emit: one job, one batch
# ---------------------------------------------------------------------------

def cmd_emit(archive, batch, out):
    files = fg.load_archive(archive)
    with gzip.open(fg.INDEX, "rt", encoding="utf-8") as f:
        idx = json.load(f)
    manifest = json.load(open(fg.MANIFEST, encoding="utf-8"))
    if (idx.get("sha") != fg.SHA or
            idx.get("digest") != manifest.get("index_digest")):
        raise SystemExit("index SHA/digest does not match the committed manifest")
    cases = idx["cases"]
    executables = [c for c in cases if c["tier"] == "engine_exec"]
    total_batches = (len(executables) + fg.BATCH_SIZE - 1) // fg.BATCH_SIZE
    if batch < 0 or batch >= total_batches:
        raise SystemExit("batch %d out of range 0..%d" % (batch, total_batches - 1))
    # emit_batch is the SAME generator used by the frozen single-batch path,
    # so the parallel run produces byte-identical test sources. Only the
    # case->batch assignment changes: LPT balances the static cost so no
    # single 420s batch collects the generated full-Unicode RegExp chains.
    buckets = fg.balanced_batches(executables, files, total_batches)
    info = fg.emit_batch(files, cases, batch, out, chosen=buckets[batch])
    print("emit batch %d/%d: %d cases, digest %s" %
          (batch, total_batches, info["cases"], info["digest"]))
    return 0


# ---------------------------------------------------------------------------
# emit-chunk: split ONE cost-balanced batch into sub-runs, each with its own
# 420 s command timeout. The 420 s ceiling is a per-command integrity bound,
# never a relaxed timeout: every chunk is a disjoint subset of the same
# batch, so the union is exactly the original batch.
# ---------------------------------------------------------------------------

def split_chunks(bucket, files, nchunks):
    import heapq
    costs = {c["id"]: fg.case_cost(c, files) for c in bucket}
    order = sorted(bucket, key=lambda c: (-costs[c["id"]], c["id"]))
    out = [[] for _ in range(nchunks)]
    heap = [(0, i) for i in range(nchunks)]
    heapq.heapify(heap)
    for c in order:
        w, i = heapq.heappop(heap)
        out[i].append(c)
        heapq.heappush(heap, (w + costs[c["id"]], i))
    return out


def cmd_emit_chunk(archive, batch, chunk, nchunks, out):
    files = fg.load_archive(archive)
    with gzip.open(fg.INDEX, "rt", encoding="utf-8") as f:
        idx = json.load(f)
    manifest = json.load(open(fg.MANIFEST, encoding="utf-8"))
    if (idx.get("sha") != fg.SHA or
            idx.get("digest") != manifest.get("index_digest")):
        raise SystemExit("index SHA/digest does not match the committed manifest")
    cases = idx["cases"]
    executables = [c for c in cases if c["tier"] == "engine_exec"]
    total_batches = (len(executables) + fg.BATCH_SIZE - 1) // fg.BATCH_SIZE
    if batch < 0 or batch >= total_batches:
        raise SystemExit("batch %d out of range" % batch)
    if chunk < 0 or chunk >= nchunks:
        raise SystemExit("chunk %d out of range 0..%d" % (chunk, nchunks - 1))
    buckets = fg.balanced_batches(executables, files, total_batches)
    parts = split_chunks(buckets[batch], files, nchunks)
    info = fg.emit_batch(files, cases, batch, out, chosen=parts[chunk])
    meta = {"batch": batch, "nchunks": nchunks,
            "total_cases": len(buckets[batch]),
            "chunk_sizes": [len(x) for x in parts]}
    with open("/tmp/chunk_meta.json", "w", encoding="utf-8") as f:
        json.dump(meta, f)
    # Accumulate the emitted chunk's case ids so cmd_collect can derive
    # per-area denominators for the WHOLE batch when nchunks > 1 (the
    # generated file only ever contains the last chunk).
    with open("/tmp/chunk_case_ids.txt", "w" if chunk == 0 else "a",
              encoding="utf-8") as f:
        for c in parts[chunk]:
            f.write(c["id"] + "\n")
    print("emit batch %d chunk %d/%d: %d cases, digest %s" %
          (batch, chunk, nchunks, info["cases"], info["digest"]))
    return 0


# ---------------------------------------------------------------------------
# collect: one job, one result document
# ---------------------------------------------------------------------------

def cmd_collect(log_path, batch, out, elapsed, generated=GENERATED,
                total_cases=None):
    text = open(log_path, encoding="utf-8", errors="replace").read()
    failures, totals, smoke = fg.parse_failures(log_path)
    crash = [m for m in CRASH_MARKERS if m in text]
    gap_failed = len(re.findall(
        r'\("full-gap: (?!harness smoke)[^"]+"\) failed', text))
    src = open(generated, encoding="utf-8").read() if os.path.exists(generated) else ""
    case_count = (total_cases if total_cases is not None
                  else src.count('test "full-gap:') - 1)

    problems = []
    if crash:
        problems.append("run aborted: " + ", ".join(crash))
    if not smoke:
        problems.append("harness smoke failed")
    if not totals:
        problems.append("no Total tests line (run did not finish)")
    if totals and gap_failed != totals["failed"]:
        problems.append("%d full-gap failures != %d moon failures" %
                        (gap_failed, totals["failed"]))
    if totals and totals["failed"] > case_count:
        problems.append("more failures than cases")
    # A filter mismatch yields "Total tests: 0" while parse_failures still
    # returns zero failures; without this check the batch is recorded as
    # `passed = case_count - 0`, i.e. a completely fabricated 100% pass.
    # The generated file contributes case_count gap tests plus one smoke test
    # (plus the frozen snapshot when the full package is run), so any number
    # below case_count + 1 means the engines never saw the batch at all.
    if totals and totals.get("total", 0) < case_count + 1:
        problems.append(
            "moon test executed only %d tests; expected >= %d (batch + smoke)"
            % (totals.get("total", 0), case_count + 1))
    if case_count <= 0:
        problems.append("generated batch has no cases")

    by_group = collections.Counter()
    by_actual = collections.Counter()
    by_expected = collections.Counter()
    for f in failures:
        path = f["id"].split(" [")[0].replace("full-gap: ", "")
        by_group["/".join(path.split("/")[:3])] += 1
        by_expected[f["expected"]] += 1
        by_actual[f["actual"] or "(no FAILED line)"] += 1

    # Charter rule 4 requires per-area numerators/denominators. Derive them
    # from THIS batch's generated test names (not from a global manifest), so
    # every batch result can be audited against its own `moon test` log.
    def area_of(test_id):
        path = test_id.split(" [")[0].replace("full-gap: ", "")
        return path.split("/")[1] if path.startswith("test/") else "?"

    # With nchunks > 1 the generated file holds only the last chunk, so
    # prefer the accumulated ids written by cmd_emit_chunk when they cover
    # exactly this batch's case count.
    area_ids_path = "/tmp/chunk_case_ids.txt"
    area_ids = []
    if os.path.exists(area_ids_path):
        with open(area_ids_path, encoding="utf-8") as f:
            area_ids = [line.strip() for line in f if line.strip()]
    if len(area_ids) == case_count:
        area_cases = collections.Counter(area_of(x) for x in area_ids)
    else:
        area_cases = collections.Counter(
            area_of(t) for t in re.findall(r'test "(full-gap: [^"]+)"', src)
            if t != "full-gap: harness smoke")
    area_failed = collections.Counter(area_of(f["id"]) for f in failures)

    doc = {
        "sha": fg.SHA,
        "batch": batch,
        "cases": case_count,
        "passed": case_count - len(failures),
        "failures": len(failures),
        "elapsed_seconds": float(elapsed),
        "harness_smoke_passed": smoke,
        "moon_test_totals": totals,
        "integrity_problems": problems,
        "by_group": dict(by_group.most_common()),
        "by_expected": dict(by_expected.most_common()),
        "by_actual": dict(by_actual.most_common()),
        "by_area_cases": dict(sorted(area_cases.items())),
        "by_area_failed": dict(sorted(area_failed.items())),
        # Full list, never truncated: this is the implementation backlog.
        "failed_cases": failures,
        "digest": sha_digest([f["id"] for f in failures]),
    }
    with open(out, "w", encoding="utf-8") as f:
        json.dump(doc, f, ensure_ascii=False, separators=(",", ":"))
    print("collect batch %d: %d/%d passing, %d failing, %.1fs%s" %
          (batch, doc["passed"], case_count, len(failures), float(elapsed),
           " PROBLEMS: " + "; ".join(problems) if problems else ""))
    return 1 if problems else 0


# ---------------------------------------------------------------------------
# publish: write one batch result to a non-triggering branch via Contents API
# ---------------------------------------------------------------------------

def publish_batch(path, branch, remote_path, token, repo, run_id):
    data = open(path, "rb").read()
    hdr = {"Authorization": "Bearer " + token,
           "Accept": "application/vnd.github+json"}
    url = "https://api.github.com/repos/%s/contents/%s?ref=%s" % (
        repo, remote_path, branch)
    old_sha = ""
    try:
        with urllib.request.urlopen(urllib.request.Request(url, headers=hdr)) as r:
            cur = json.load(r)
        if base64.b64decode(cur.get("content", "")) == data:
            print("  %s unchanged" % remote_path)
            return 0
        old_sha = cur.get("sha", "")
    except Exception:
        pass
    payload = {"message": "ci(test262): batch result from run %s [ci skip]" % run_id,
               "content": base64.b64encode(data).decode("ascii"),
               "branch": branch}
    if old_sha:
        payload["sha"] = old_sha
    url_put = "https://api.github.com/repos/%s/contents/%s" % (repo, remote_path)
    # 75 matrix jobs publish to the SAME branch concurrently. Contents API
    # PUTs are commits: a 409 means another job moved the branch head, so the
    # stale `sha` in the payload must be refreshed before retrying. Reusing
    # one immutable Request made every retry fail with the same stale sha.
    # Run 48516771149 batch 48 exhausted 8 attempts during the 75-job write
    # burst and left a hole in the aggregate. Widen the window and add jitter
    # so simultaneous retries do not re-collide in lockstep.
    jitter = (hash(remote_path) & 0xff) / 255.0
    for attempt in range(16):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=hdr)) as r:
                cur = json.load(r)
            fresh = cur.get("sha", "")
            if fresh:
                payload["sha"] = fresh
            else:
                payload.pop("sha", None)
        except Exception:
            pass
        req = urllib.request.Request(
            url_put,
            data=json.dumps(payload).encode("utf-8"),
            headers={**hdr, "Content-Type": "application/json"}, method="PUT")
        try:
            with urllib.request.urlopen(req) as r:
                json.load(r)
            print("  %s published (attempt %d)" % (remote_path, attempt + 1))
            return 0
        except Exception as e:
            print("  PUT %s attempt %d: %s" % (remote_path, attempt + 1, e))
            time.sleep(min(4.0, 0.3 * (attempt + 1)) + jitter)
    return 1


# ---------------------------------------------------------------------------
# aggregate: one report job, all batches
# ---------------------------------------------------------------------------

def cmd_aggregate(indir, report, failures_out, run_seconds, expected_batches):
    paths = sorted(glob.glob(os.path.join(indir, "batch-*.json")))
    docs = [json.load(open(p, encoding="utf-8")) for p in paths]
    docs.sort(key=lambda d: d["batch"])
    batches = [d["batch"] for d in docs]
    missing = sorted(set(range(expected_batches)) - set(batches))
    problems = []
    if missing:
        problems.append("missing batches: %s" % missing)
    if len(set(batches)) != len(batches):
        problems.append("duplicate batch results")
    for d in docs:
        if d.get("sha") != fg.SHA:
            problems.append("batch %d SHA drift" % d["batch"])
        if d.get("integrity_problems"):
            problems.append("batch %d: %s" %
                            (d["batch"], "; ".join(d["integrity_problems"])))

    # Only batches with a clean integrity record are measured evidence. An
    # OOM-trapped batch has failures=0 and passed=case_count; counting it
    # would fabricate a 100% pass in the headline numbers. Report both the
    # measured subset and the excluded denominator explicitly.
    measured = [d for d in docs if not d.get("integrity_problems")]
    excluded = len(docs) - len(measured)
    excluded_cases = sum(
        d["cases"] for d in docs if d.get("integrity_problems"))
    total_cases = sum(d["cases"] for d in measured)
    total_pass = sum(d["passed"] for d in measured)
    total_fail = sum(d["failures"] for d in measured)
    by_group = collections.Counter()
    by_actual = collections.Counter()
    by_expected = collections.Counter()
    all_cases = []
    # An integrity-truncated batch has failures=0 by construction. Including
    # it in any numerator/denominator is what fabricated the old 78.28% pass
    # rate. All statistics below therefore come from `measured` ONLY; the
    # excluded batches are reported as their own explicit line.
    for d in measured:
        by_group.update(d["by_group"])
        by_actual.update(d["by_actual"])
        by_expected.update(d["by_expected"])
        all_cases.extend(d["failed_cases"])

    wall = float(run_seconds) if run_seconds else 0.0
    throughput = total_cases / wall if wall > 0 else 0.0
    speedup = throughput / BASELINE_CASES_PER_SEC if throughput else 0.0
    pct = 100.0 * total_pass / total_cases if total_cases else 0.0

    # Charter rule 4: per-area numerators and denominators, summed from each
    # batch's own generated test names. `annexB` MUST appear here (rule 3/5) —
    # its absence would mean cases were silently dropped.
    area_cases = collections.Counter()
    area_failed = collections.Counter()
    for d in measured:
        area_cases.update(d.get("by_area_cases", {}))
        area_failed.update(d.get("by_area_failed", {}))
    charter_areas = {}
    for area in sorted(set(area_cases) | set(area_failed)):
        t = area_cases.get(area, 0)
        f = area_failed.get(area, 0)
        charter_areas[area] = {"total": t, "passed": t - f, "failed": f}
    try:
        manifest = json.load(open(fg.MANIFEST, encoding="utf-8"))
    except (OSError, ValueError):
        manifest = {}
    charter_den = manifest.get("charter_denominator")
    charter_excl = manifest.get("charter_exclusions", {})

    doc = {
        "sha": fg.SHA,
        "batches": len(docs),
        "expected_batches": expected_batches,
        "total_cases": total_cases,
        "passed": total_pass,
        "failures": total_fail,
        "pass_rate": round(pct, 2),
        "wall_seconds": wall,
        "cases_per_second": round(throughput, 1),
        "baseline_cases_per_second": round(BASELINE_CASES_PER_SEC, 1),
        "speedup_vs_single_batch": round(speedup, 1),
        "by_group": dict(by_group.most_common()),
        "by_actual": dict(by_actual.most_common()),
        "by_expected": dict(by_expected.most_common()),
        "integrity_problems": problems,
        "excluded_batches": excluded,
        "excluded_cases": excluded_cases,
        "charter_denominator": charter_den,
        "charter_exclusions": charter_excl,
        "charter_measured": total_cases,
        "charter_by_area": charter_areas,
        "failed_cases": all_cases,
    }
    with open(failures_out, "w", encoding="utf-8") as f:
        json.dump(doc, f, ensure_ascii=False, separators=(",", ":"))

    L = [
        "# Full test262 — parallel run result", "",
        "- Official commit: `%s` (whole tree, path-level index, nothing dropped)" % fg.SHA,
        "- Batches executed: **%d / %d** in one workflow run" %
        (len(docs), expected_batches),
        "- Measured: **%d** cases; passed **%d**, failed **%d** (%.2f%%)" %
        (total_cases, total_pass, total_fail, pct),
        "- Charter denominator: **%s**; measured **%d** (%s)" %
        (charter_den if charter_den is not None else "n/a", total_cases,
         "COMPLETE" if charter_den is not None and total_cases == charter_den
         else "INCOMPLETE — integrity exclusions or missing batches"),
        "- Charter exclusions (rule 3, the ONLY two allowed): %s" %
        (", ".join("%s %d" % (k, v) for k, v in sorted(charter_excl.items()))
         or "n/a"),
        "- Excluded by integrity gate: **%d** batches / **%d** cases "
        "(OOM or truncated — never counted as passes)" %
        (excluded, excluded_cases),
        "- Wall clock: **%.1f s** → **%.1f cases/s**" % (wall, throughput),
        "- Old single-batch baseline: **%.1f cases/s** → **%.1f× throughput**" %
        (BASELINE_CASES_PER_SEC, speedup),
        "",
        "## Charter per-area result (rule 4 / rule 5)", "",
        "Totals count integrity-clean batches ONLY, so `Total` summed over ",
        "areas equals `Measured` above; excluded batches are never mixed in.",
        "",
        "| Area | Passed | Total | Failed |", "| --- | ---: | ---: | ---: |",
    ]
    for area in ("language", "built-ins", "annexB", "harness"):
        a = charter_areas.get(area)
        if a:
            L.append("| `%s` | %d | %d | %d |" %
                     (area, a["passed"], a["total"], a["failed"]))
    if not charter_areas.get("annexB"):
        L.append("| `annexB` | **MISSING — cases were dropped** | — | — |")
    L += [
        "",
        "`annexB` is counted, never excluded. A missing runner capability "
        "(raw goal, async `$DONE`, `$262`, module fixtures) is a real failed "
        "assertion here, per charter rule 5.",
        "",
        "Speed comes from four measured changes, not from a smaller suite:",
        "",
        "| Lever | Source |",
        "| --- | --- |",
        "| %d batches in one matrix run | GitHub Actions matrix, 256-job limit |" %
        expected_batches,
        "| `moon test --release` + wasm-opt -O2 | MoonBit commands.html / wasm build docs |",
        "| `MOON_WASM_NEW_ALLOCATOR=1` (TLSF) | MoonBit wasm build docs |",
        "| 1 codeload tarball instead of 108 per-blob API calls | workflow step 2 |",
        "| `-p`/`-f` run only the generated file | MoonBit commands.html |",
        "",
        "## Failing cases by observed result", "",
        "| Observed | Count |", "| --- | ---: |",
    ]
    L += ["| `%s` | %d |" % (k, v) for k, v in by_actual.items()] or ["| — | 0 |"]
    L += ["", "## Failing cases by area (top 40)", "",
          "| Area | Failing |", "| --- | ---: |"]
    L += ["| `%s` | %d |" % (k, v) for k, v in list(by_group.items())[:40]]
    L += ["", "## Integrity", ""]
    if problems:
        L += ["**FAILED**"] + ["- " + p for p in problems]
    else:
        L += ["All %d batch results present, SHA-consistent, no crash markers, "
              "harness smoke passed in every job, and every `moon test` failure "
              "is a `full-gap:` case." % len(docs)]
    L += ["", "The complete failing list is `%s` (%d entries)." %
          (os.path.basename(failures_out), len(all_cases)), ""]
    with open(report, "w", encoding="utf-8") as f:
        f.write("\n".join(L))
    print("aggregate: %d batches, %d cases, %d pass / %d fail, %.1fs, %.1f cases/s "
          "(%.1fx baseline)" %
          (len(docs), total_cases, total_pass, total_fail, wall, throughput, speedup))
    if problems:
        for p in problems:
            print("  FAIL:", p)
        return 1
    return 0


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)

    ec = sub.add_parser("emit-chunk")
    ec.add_argument("--archive", required=True)
    ec.add_argument("--batch", type=int, required=True)
    ec.add_argument("--chunk", type=int, required=True)
    ec.add_argument("--nchunks", type=int, default=2)
    ec.add_argument("--out", default=GENERATED)

    e = sub.add_parser("emit")
    e.add_argument("--archive", required=True)
    e.add_argument("--batch", type=int, required=True)
    e.add_argument("--out", default=GENERATED)

    c = sub.add_parser("collect")
    c.add_argument("--log", required=True)
    c.add_argument("--batch", type=int, required=True)
    c.add_argument("--out", required=True)
    c.add_argument("--elapsed", default="0")
    c.add_argument("--generated", default=GENERATED)
    c.add_argument("--total-cases", type=int, default=None)

    p = sub.add_parser("publish")
    p.add_argument("--file", required=True)
    p.add_argument("--remote-path", required=True)
    p.add_argument("--branch", default="ci-status")

    a = sub.add_parser("aggregate")
    a.add_argument("--dir", required=True)
    a.add_argument("--report", required=True)
    a.add_argument("--failures-out", required=True)
    a.add_argument("--run-seconds", default="0")
    a.add_argument("--expected-batches", type=int, required=True)

    args = ap.parse_args()
    if args.cmd == "emit":
        return cmd_emit(args.archive, args.batch, args.out)
    if args.cmd == "emit-chunk":
        return cmd_emit_chunk(args.archive, args.batch, args.chunk,
                              args.nchunks, args.out)
    if args.cmd == "collect":
        return cmd_collect(args.log, args.batch, args.out, args.elapsed,
                           args.generated, args.total_cases)
    if args.cmd == "publish":
        return publish_batch(args.file, args.branch, args.remote_path,
                             os.environ.get("GH_TOKEN", ""),
                             os.environ.get("GITHUB_REPOSITORY", ""),
                             os.environ.get("GITHUB_RUN_ID", "local"))
    if args.cmd == "aggregate":
        return cmd_aggregate(args.dir, args.report, args.failures_out,
                             args.run_seconds, args.expected_batches)
    return 1


if __name__ == "__main__":
    sys.exit(main())
