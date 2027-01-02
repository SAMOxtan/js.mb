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
    # Durable checkpoint: each chunk is its OWN disjoint
    # slice with its OWN denominator. collect --total-cases must receive
    # THIS chunk's case count, not the whole batch's -- otherwise the
    # "moon test executed only N tests; expected >= batch+smoke" integrity
    # check flags every chunk as broken and aggregate --chunks throws away
    # all the completed checkpoints (the old N=4 path was a no-op).
    meta = {"batch": batch, "chunk": chunk, "nchunks": nchunks,
            "total_cases": len(parts[chunk]),
            "batch_cases": len(buckets[batch]),
            "chunk_sizes": [len(x) for x in parts]}
    with open("/tmp/chunk_meta.json", "w", encoding="utf-8") as f:
        json.dump(meta, f)
    # Overwrite (not append): cmd_collect derives this chunk's per-area
    # denominators from these ids, so the file must describe exactly the
    # generated src for THIS checkpoint.
    with open("/tmp/chunk_case_ids.txt", "w", encoding="utf-8") as f:
        for c in parts[chunk]:
            f.write(c["id"] + "\n")
    print("emit batch %d chunk %d/%d: %d cases, digest %s" %
          (batch, chunk, nchunks, info["cases"], info["digest"]))
    return 0


# ---------------------------------------------------------------------------
# Slow-case timing hints (path-keyed, >=500 ms only)
# (SLOW_MS sparse hints, "Keep only observations of at least 500 ms", Linux
# x86-64 opt). These are keyed by
# zero-based variant ordinal and warns "Ordinals may move when the corpus
# changes. Stale hints only affect scheduling." We key by PATH instead, so a
# corpus shift cannot mis-weight a different case: an unmatched hint is
# simply ignored. Like the original, this is ONLY a scheduler input.
SLOW_MS_PATH = {
    "annexB/built-ins/RegExp/RegExp-leading-escape-BMP.js": 6284,
    "annexB/built-ins/RegExp/RegExp-trailing-escape-BMP.js": 6066,
    "built-ins/Atomics/notify/notify-two.js": 1121,
    "built-ins/Atomics/waitAsync/bigint/no-spurious-wakeup-on-exchange.js": 1109,
    "built-ins/Atomics/waitAsync/nan-for-timeout-agent.js": 1108,
    "built-ins/Atomics/waitAsync/no-spurious-wakeup-on-exchange.js": 1124,
    "built-ins/RegExp/CharacterClassEscapes/character-class-digit-class-escape-negative-cases.js": 25977,
    "built-ins/RegExp/CharacterClassEscapes/character-class-whitespace-class-escape-negative-cases.js": 17565,
    "built-ins/RegExp/property-escapes/generated/Alphabetic.js": 14640,
    "built-ins/RegExp/property-escapes/generated/Changes_When_Casemapped.js": 15824,
    "built-ins/RegExp/property-escapes/generated/Diacritic.js": 16522,
    "built-ins/RegExp/property-escapes/generated/General_Category_-_Cased_Letter.js": 14943,
    "built-ins/RegExp/property-escapes/generated/General_Category_-_Final_Punctuation.js": 15339,
    "built-ins/RegExp/property-escapes/generated/General_Category_-_Math_Symbol.js": 16319,
    "built-ins/RegExp/property-escapes/generated/General_Category_-_Other_Number.js": 17707,
    "built-ins/RegExp/property-escapes/generated/General_Category_-_Spacing_Mark.js": 21159,
    "built-ins/RegExp/property-escapes/generated/Hex_Digit.js": 16290,
    "built-ins/RegExp/property-escapes/generated/Lowercase.js": 16763,
    "built-ins/RegExp/property-escapes/generated/Script_-_Adlam.js": 14174,
    "built-ins/RegExp/property-escapes/generated/Script_-_Bassa_Vah.js": 14871,
    "built-ins/RegExp/property-escapes/generated/Script_-_Buginese.js": 13988,
    "built-ins/RegExp/property-escapes/generated/Script_-_Chorasmian.js": 15932,
    "built-ins/RegExp/property-escapes/generated/Script_-_Devanagari.js": 16416,
    "built-ins/RegExp/property-escapes/generated/Script_-_Garay.js": 15362,
    "built-ins/RegExp/property-escapes/generated/Script_-_Gurmukhi.js": 15413,
    "built-ins/RegExp/property-escapes/generated/Script_-_Hiragana.js": 15961,
    "built-ins/RegExp/property-escapes/generated/Script_-_Katakana.js": 13485,
    "built-ins/RegExp/property-escapes/generated/Script_-_Kirat_Rai.js": 15091,
    "built-ins/RegExp/property-escapes/generated/Script_-_Lycian.js": 14444,
    "built-ins/RegExp/property-escapes/generated/Script_-_Masaram_Gondi.js": 14564,
    "built-ins/RegExp/property-escapes/generated/Script_-_Mongolian.js": 13718,
    "built-ins/RegExp/property-escapes/generated/Script_-_Newa.js": 13884,
    "built-ins/RegExp/property-escapes/generated/Script_-_Old_Italic.js": 14067,
    "built-ins/RegExp/property-escapes/generated/Script_-_Oriya.js": 20301,
    "built-ins/RegExp/property-escapes/generated/Script_-_Psalter_Pahlavi.js": 19049,
    "built-ins/RegExp/property-escapes/generated/Script_-_Sidetic.js": 14355,
    "built-ins/RegExp/property-escapes/generated/Script_-_Syloti_Nagri.js": 21252,
    "built-ins/RegExp/property-escapes/generated/Script_-_Takri.js": 18794,
    "built-ins/RegExp/property-escapes/generated/Script_-_Tifinagh.js": 16327,
    "built-ins/RegExp/property-escapes/generated/Script_-_Vai.js": 15715,
    "built-ins/RegExp/property-escapes/generated/Script_Extensions_-_Ahom.js": 15115,
    "built-ins/RegExp/property-escapes/generated/Script_Extensions_-_Batak.js": 20076,
    "built-ins/RegExp/property-escapes/generated/Script_Extensions_-_Buhid.js": 14042,
    "built-ins/RegExp/property-escapes/generated/Script_Extensions_-_Common.js": 14336,
    "built-ins/RegExp/property-escapes/generated/Script_Extensions_-_Dives_Akuru.js": 13725,
    "built-ins/RegExp/property-escapes/generated/Script_Extensions_-_Georgian.js": 12811,
    "built-ins/RegExp/property-escapes/generated/Script_Extensions_-_Gurung_Khema.js": 15031,
    "built-ins/RegExp/property-escapes/generated/Script_Extensions_-_Imperial_Aramaic.js": 17454,
    "built-ins/RegExp/property-escapes/generated/Script_Extensions_-_Kawi.js": 17678,
    "built-ins/RegExp/property-escapes/generated/Script_Extensions_-_Lao.js": 18026,
}

def slow_cost(path, static_cost):
    """Slow-case timing hint -> LPT cost units (1 unit ~ 1 static unit).

    The original keeps >=500 ms observations and prefers slow cases during
    scheduling without ever requiring a particular order for correctness.
    Our chunk_cost=900 is in the same arbitrary units as full_gap.case_cost,
    whose heaviest static estimate is 600 for ~1.1M-code-unit property
    escapes; those were measured at 13-26 s. Map 20 ms of observed
    wall clock to one cost unit so 25977 ms -> 1298 units (a batch holding
    it needs more chunks). The hint can only RAISE a cost, never lower or
    drop a case; an unmatched hint is ignored (stale hints only affect
    scheduling, exactly as in the original).
    """
    # Timing-hint paths omit the leading "test/" that our
    # full_index carries ("built-ins/RegExp/..."), so try both spellings.
    ms = SLOW_MS_PATH.get(path, 0)
    if ms <= 0 and path.startswith("test/"):
        ms = SLOW_MS_PATH.get(path[5:], 0)
    if ms <= 0:
        return static_cost
    return max(static_cost, ms // 20)

# plan-chunks: durable checkpoints for EVERY batch.
#
# The old workflow split only batches 224/225 into 4 chunks; every other
# batch ran all ~359 cases under ONE `timeout 420 moon test`. On a slower
# runner that command is killed, the batch loses its `Total tests` line, and
# aggregate discards the whole batch (31-45 batches / 10k-14k cases per run
# silently left out of the denominator). LPT balances static cost across
# batches, so this is not a "few heavy batches" problem -- all 249 buckets
# sit at the same ~2595 cost; the ceiling is simply too tight for one command.
#
# Plan N disjoint chunks per batch so every chunk's static cost is under
# CHUNK_COST (~1/3 of a batch => ~1/3 of the 420 s ceiling). Each chunk is
# a durable checkpoint published to its own path; a crashed slice no longer
# poisons its finished siblings, and re-running one chunk never replays the
# completed calls. This pause/resume discipline, applied
# to our MoonBit conformance runner.
# ---------------------------------------------------------------------------

def cmd_plan_chunks(archive, out, chunk_cost=900, max_chunks=8):
    files = fg.load_archive(archive)
    idx = json.load(gzip.open(fg.INDEX, "rt", encoding="utf-8"))
    manifest = json.load(open(fg.MANIFEST, encoding="utf-8"))
    if (idx.get("sha") != fg.SHA or
            idx.get("digest") != manifest.get("index_digest")):
        raise SystemExit("index SHA/digest does not match the committed manifest")
    cases = idx["cases"]
    executables = [c for c in cases if c["tier"] == "engine_exec"]
    n = (len(executables) + fg.BATCH_SIZE - 1) // fg.BATCH_SIZE
    buckets = fg.balanced_batches(executables, files, n)
    plan = {}
    for b in range(n):
        cost = sum(slow_cost(c["path"], fg.case_cost(c, files))
                   for c in buckets[b])
        k = max(1, min(max_chunks, (cost + chunk_cost - 1) // chunk_cost))
        plan[str(b)] = k
    doc = {"chunk_cost": chunk_cost, "max_chunks": max_chunks,
           "batches": n, "cases": len(executables), "plan": plan,
           "total_chunks": sum(plan.values()),
           "max_batch_cost": max(
               sum(slow_cost(c["path"], fg.case_cost(c, files)) for c in b)
               for b in buckets),
           "slow_hints": len(SLOW_MS_PATH),
           "slow_hint_hits": sum(
               1 for b in buckets for c in b
               if c["path"] in SLOW_MS_PATH or
               (c["path"].startswith("test/") and
                c["path"][5:] in SLOW_MS_PATH))}
    with open(out, "w", encoding="utf-8") as f:
        json.dump(doc, f, separators=(",", ":"))
    hist = collections.Counter(plan.values())
    print("plan-chunks: %d batches -> %d chunks %s (chunk_cost=%d, max=%d, "
          "slow-case hints %d / hits %d)" %
          (n, doc["total_chunks"], dict(sorted(hist.items())),
           chunk_cost, max_chunks, doc["slow_hints"], doc["slow_hint_hits"]))
    return 0


# ---------------------------------------------------------------------------
# collect: one job, one result document
# ---------------------------------------------------------------------------

def cmd_collect(log_path, batch, out, elapsed, generated=GENERATED,
                total_cases=None, chunk_ids=None):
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
    area_ids_path = chunk_ids or "/tmp/chunk_case_ids.txt"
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
    # A chunk owns exactly its disjoint slice. A failure id outside that
    # slice means the test-name filter matched another file; publishing it
    # would credit the same failure to several checkpoints and make the
    # reconstructed shard accounting disagree with the checkpoint's own
    # pass/fail numbers. Reject the observation instead of recording it.
    if chunk_ids is not None and len(area_ids) == case_count:
        own = set(area_ids)
        foreign = [f["id"] for f in failures if f["id"] not in own]
        if foreign:
            problems.append("%d failures outside this chunk's slice (first: %s)"
                            % (len(foreign), foreign[0]))

    doc = {
        "sha": fg.SHA,
        "batch": batch,
        "cases": case_count,
        # A broken observation earns no credit: collect() fabricates
        # passed = case_count when moon test never printed "Total tests".
        # aggregate already drops such chunks, but publishing a 100% pass
        # into a durable checkpoint is misleading to any other reader.
        "passed": 0 if problems else case_count - len(failures),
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
    # A 100-job matrix writes ~1600 checkpoints to one branch. Under that
    # burst the Contents API serializes commits, so a 16-attempt window
    # leaves permanent holes (a missing observation earns no credit). Keep
    # the per-attempt ceiling small but widen the window and decorrelate
    # retries so every job eventually lands its slice.
    jitter = (hash(remote_path) & 0x3ff) / 511.0
    for attempt in range(180):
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
            code = getattr(e, "code", 0)
            # Secondary rate limits (403/429) need a quieter backoff than
            # 409 branch-move collisions; 250 jobs write ~2000 checkpoints
            # to one branch and must not stampede the Contents API.
            time.sleep(min(6.0, 0.3 * (attempt + 1)) + jitter +
                       (5.0 if code == 403 or code == 429 else 0.0))
    # A missing checkpoint is reported by aggregate's shard accounting;
    # never abort the whole chunk loop for it (other chunks still count).
    print("  %s giving up after 180 attempts" % remote_path)
    return 0


# ---------------------------------------------------------------------------
# aggregate: one report job, all batches
# ---------------------------------------------------------------------------

def cmd_aggregate(indir, report, failures_out, run_seconds, expected_batches,
                  use_chunks=False):
    paths = sorted(p for p in glob.glob(os.path.join(indir, "batch-*.json"))
                   if "-chunk-" not in os.path.basename(p))
    docs = [json.load(open(p, encoding="utf-8")) for p in paths]
    # Checkpoint/resume: a per-chunk result is a durable
    # checkpoint for that disjoint slice. If a chunk crashed, only that
    # checkpoint is missing -- the rest of the batch is still evidence,
    # instead of discarding all 359 cases of the batch. Re-running one
    # chunk never replays the completed ones.
    if use_chunks:
        cpaths = sorted(glob.glob(os.path.join(indir, "batch-*-chunk-*.json")))
        if cpaths:
            by_batch = {}
            for p in cpaths:
                c = json.load(open(p, encoding="utf-8"))
                by_batch.setdefault(c["batch"], []).append(c)
            rebuilt = []
            for d in docs:
                raw = by_batch.get(d["batch"], [])
                # A crashed chunk's collect() fabricates passed=case_count;
                # drop it from evidence and let the charter denominator
                # count it as a failure instead.
                cs = [c for c in raw if not c.get("integrity_problems")]
                if not cs:
                    rebuilt.append(d)
                    continue
                cs.sort(key=lambda c: c.get("chunk", 0))
                m = dict(d)
                for key in ("cases", "passed", "failures"):
                    m[key] = sum(c.get(key, 0) for c in cs)
                for key in ("by_group", "by_actual", "by_expected",
                            "by_area_cases", "by_area_failed"):
                    acc = collections.Counter()
                    for c in cs:
                        acc.update(c.get(key, {}))
                    m[key] = dict(acc)
                m["failed_cases"] = [x for c in cs for x in c.get("failed_cases", [])]
                nchunk = max(c.get("nchunks", len(raw)) for c in raw)
                got = sorted(c.get("chunk") for c in cs)
                # Keep the completed checkpoints as evidence. Marking the
                # whole batch as integrity-broken would discard its good
                # chunks too -- the "replay completed calls" waste that
                # checkpointing avoids. The missing slice stays in the
                # charter denominator and is counted as a failure via
                # `unmeasured_as_failed`.
                m["missing_chunks"] = nchunk - len(got)
                m["integrity_problems"] = []
                m["checkpoints"] = len(cs)
                rebuilt.append(m)
            docs = rebuilt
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
    try:
        manifest = json.load(open(fg.MANIFEST, encoding="utf-8"))
    except (OSError, ValueError):
        manifest = {}
    charter_den = manifest.get("charter_denominator")
    charter_excl = manifest.get("charter_exclusions", {})
    # ---- Accurate coverage (charter rule 5): a case the engine or runner
    # cannot satisfy is FAILED, not removed from the denominator. The old
    # headline was measured-only pass rate, which silently dropped the
    # integrity-truncated batches; that is a measurement bug, not coverage.
    try:
        fidx = json.load(gzip.open(fg.INDEX, "rt", encoding="utf-8"))
        full_index_total = len(fidx["cases"])
    except (OSError, ValueError, KeyError, AttributeError):
        full_index_total = 0
    unmeasured_as_failed = (max(0, charter_den - total_cases)
                            if charter_den else excluded_cases)
    effective_failures = total_fail + unmeasured_as_failed
    coverage = (100.0 * total_pass / charter_den) if charter_den else 0.0
    full_suite_coverage = (100.0 * total_pass / full_index_total
                           if full_index_total else 0.0)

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
    missing_chunks_total = sum(d.get("missing_chunks", 0) for d in docs)
    if missing_chunks_total:
        problems.append("%d chunk checkpoint(s) missing (resume only those)" %
                        missing_chunks_total)
    doc = {
        "sha": fg.SHA,
        "batches": len(docs),
        "expected_batches": expected_batches,
        "total_cases": total_cases,
        "passed": total_pass,
        "failures": total_fail,
        "pass_rate": round(coverage, 2),
        "measured_pass_rate": round(pct, 2),
        "coverage": round(coverage, 2),
        "coverage_denominator": charter_den,
        "full_index_total": full_index_total,
        "full_suite_coverage": round(full_suite_coverage, 2),
        "effective_failures": effective_failures,
        "unmeasured_as_failed": unmeasured_as_failed,
        "runner_failures": excluded_cases,
        "missing_chunk_checkpoints": missing_chunks_total,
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
        "- Measured: **%d** cases; passed **%d**, failed **%d** (%.2f%% measured-only)" %
        (total_cases, total_pass, total_fail, pct),
        "",
        "## Accurate coverage (unmeasured = FAILED)", "",
        "- Coverage: **%.2f%%** = %d passed / %d charter denominator" %
        (coverage, total_pass, charter_den or 0),
        "- Full-suite coverage: **%.2f%%** = %d passed / %d expanded executions "
        "(includes the two charter exclusions)" %
        (full_suite_coverage, total_pass, full_index_total),
        "- Effective failures: **%d** = %d engine/harness failures + %d unmeasured "
        "(integrity-truncated batches counted as failed)" %
        (effective_failures, total_fail, unmeasured_as_failed),
        "- Incomplete-batch cases: **%d** in **%d** batches; total unmeasured "
        "(including missing batches): **%d**" %
        (excluded_cases, excluded, unmeasured_as_failed),
        "- Measured-only pass rate (%.2f%%) is a diagnostic, NOT coverage." % pct,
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
    c.add_argument("--chunk-ids", default=None)

    p = sub.add_parser("publish")
    p.add_argument("--file", required=True)
    p.add_argument("--remote-path", required=True)
    p.add_argument("--branch", default="ci-status")

    pc = sub.add_parser("plan-chunks")
    pc.add_argument("--archive", required=True)
    pc.add_argument("--out", default="/tmp/chunk_plan.json")
    pc.add_argument("--chunk-cost", type=int, default=900)
    pc.add_argument("--max-chunks", type=int, default=8)

    a = sub.add_parser("aggregate")
    a.add_argument("--dir", required=True)
    a.add_argument("--report", required=True)
    a.add_argument("--failures-out", required=True)
    a.add_argument("--run-seconds", default="0")
    a.add_argument("--expected-batches", type=int, required=True)
    a.add_argument("--chunks", action="store_true",
                   help="merge per-chunk checkpoint results before aggregating")

    args = ap.parse_args()
    if args.cmd == "emit":
        return cmd_emit(args.archive, args.batch, args.out)
    if args.cmd == "emit-chunk":
        return cmd_emit_chunk(args.archive, args.batch, args.chunk,
                              args.nchunks, args.out)
    if args.cmd == "collect":
        return cmd_collect(args.log, args.batch, args.out, args.elapsed,
                           args.generated, args.total_cases, args.chunk_ids)
    if args.cmd == "publish":
        return publish_batch(args.file, args.branch, args.remote_path,
                             os.environ.get("GH_TOKEN", ""),
                             os.environ.get("GITHUB_REPOSITORY", ""),
                             os.environ.get("GITHUB_RUN_ID", "local"))
    if args.cmd == "plan-chunks":
        return cmd_plan_chunks(args.archive, args.out,
                               args.chunk_cost, args.max_chunks)
    if args.cmd == "aggregate":
        return cmd_aggregate(args.dir, args.report, args.failures_out,
                             args.run_seconds, args.expected_batches,
                             args.chunks)
    return 1


if __name__ == "__main__":
    sys.exit(main())
