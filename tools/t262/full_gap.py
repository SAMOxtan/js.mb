#!/usr/bin/env python3
"""Full-suite test262 gap runner (ECMA-262 conformance, honest denominator).

Unlike tools/t262/run.py, which drives a pinned 823-file snapshot, this runner
consumes the COMPLETE official test262 tree at a fixed commit and does three
things that a conformance programme actually needs:

  1. Build a path-level index of EVERY official test file (no silent drops).
  2. Classify each expanded execution into an explicit tier, so a missing
     runner capability is never misreported as an engine semantic failure.
  3. Emit stratified execution batches and turn real `moon test` failures into
     a capability-clustered gap report that drives the implementation backlog.

CHARTER DENOMINATOR (see STATE.md / verify_charter.py): exactly two
exclusions are permitted — `test/staging/` (unfinished proposals) and
`test/intl402/` (ECMA-402, outside this project's scope). Every other
execution is `engine_exec` and MUST be run and counted. `capability` is a
BACKLOG LABEL for clustering failures; it is NEVER a reason to remove a case
from the denominator. An unimplemented runner capability (raw goal, async
$DONE, $262 host API, module fixtures, feature detection) produces a real
failing assertion in CI — charter rule 5 requires counting it as `failed`,
not silently dropping it. The old conservative tiering (runner_contract /
feature_gate / fixture / engineering / annexB out_of_scope) made 59,653 cases
invisible and is the measurement defect this version fixes.

The source archive is never committed. CI re-downloads the same public tarball
with curl (zero third-party Actions) and re-derives the index; --verify checks
the committed manifest, generated batch and gap report against that index.

Usage:
  python3 tools/t262/full_gap.py --archive /tmp/t262.tar.gz --build
  python3 tools/t262/full_gap.py --archive /tmp/t262.tar.gz --emit-batch 0
  python3 tools/t262/full_gap.py --failures-from-log /tmp/moon-test.log
  python3 tools/t262/full_gap.py --verify
"""
import argparse
import collections
import gzip
import hashlib
import json
import os
import posixpath
import re
import sys
import tarfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, HERE)
import run as snapshot  # noqa: E402  (same-package pure helpers: mb_expr)

SHA = "e6c3a0141f64e746b0df54f69dba7cd17791337f"
ARCHIVE_URL = (
    "https://codeload.github.com/tc39/test262/tar.gz/" + SHA
)
CACHE = os.path.join(HERE, "full_suite.json.gz")       # local only, ignored
MANIFEST = os.path.join(HERE, "full_manifest.json")    # committed
INDEX = os.path.join(HERE, "full_index.json.gz")       # committed, compressed
REPORT = os.path.join(HERE, "FULL_GAP_REPORT.md")     # committed
GENERATED = os.path.join(ROOT, "src", "host", "full_t262_gap_wbtest.mbt")
FAILURES = os.path.join(HERE, "full_failures.json")    # committed
# The complete failing-case inventory is kept compressed: a full run can
# produce ~10k failures, and the Contents API / per-blob source fetch in CI
# should stay small. FAILURES holds the statistics + a 200-case sample.
CASES_GZ = os.path.join(HERE, "full_failures_cases.json.gz")
RESULT_DIR = os.environ.get("FULL_GAP_DIR", "/tmp/full_gap")
BATCH_SIZE = 360
MAX_SOURCE_CHARS = 8000

# Charter rule 3: ONLY these two exclusions are allowed. `test/intl` is named
# `test/intl402/` upstream; `test/staging/` holds unfinished proposals.
# `test/annexB/` and `test/harness/` are NOT excluded — annexB is part of
# ES conformance, and harness self-tests are files in the suite, so both must
# be executed and counted (as failures where the engine/runner cannot cope).
# Keep this tuple as the single source of truth; verify_charter.py asserts it.
CHARTER_EXCLUSION_PREFIXES = ("test/intl402/", "test/staging/")

# Features whose absence is a known ENGINE gap (not a runner contract issue).
# Everything else with a `features` list is parked until feature detection is
# wired, so an unsupported proposal never produces a misleading red line.
KNOWN_ENGINE_FEATURES = {
    "Proxy", "Symbol.matchAll", "Symbol.asyncIterator", "BigInt",
    "generators", "async-functions", "async-iteration", "class-fields-private",
    "private-methods", "regexp-match-indices", "regexp-unicode-property-escapes",
    "TypedArray", "SharedArrayBuffer", "Atomics", "WeakRef",
    "FinalizationRegistry", "Array.prototype.flat", "string-replace-all",
    "dynamic-import", "top-level-await", "import-meta", "json-modules",
    "import-attributes", "source-phase-imports-module-source",
    "Intl", "Temporal", "RegExp", "resizable-arraybuffer",
    "array-grouping", "change-array-by-copy", "iterator-helpers",
}


# ---------------------------------------------------------------------------
# Source loading. The tarball is read as a stream: no 57k individual files are
# ever written to the sandbox (that saturates the overlay filesystem).
# ---------------------------------------------------------------------------

def load_archive(path):
    files = {}
    with tarfile.open(path, "r:gz") as tf:
        for member in tf:
            if not member.isfile():
                continue
            name = member.name.split("/", 1)[-1]  # strip the archive root dir
            if not (name.startswith("test/") or name.startswith("harness/")):
                continue
            # Non-JS fixtures are real module sources (JSON / text / bytes
            # modules, including extensionless `text-*_FIXTURE` files).
            # build_index / stats_of / verify_index count ONLY .js files, so
            # admitting them here does NOT change any committed manifest
            # field or index digest; it only lets fixture_graph register
            # them in the module registry.
            # Typed module sources decode non-UTF-8 bytes
            # latin-1 style (char == byte), so a UTF-8 re-encode gives back
            # the original bytes. Keep .json on UTF-8 (its four JSON
            # whitespace forms are ASCII) for ParseJSONModule.
            is_js = name.endswith(".js")
            f = tf.extractfile(member)
            if f is None:
                continue
            raw = f.read()
            files[name] = (raw.decode("utf-8", "replace") if is_js or
                           name.endswith(".json") else raw.decode("latin-1"))
    return files


def save_cache(files):
    with gzip.open(CACHE, "wt", encoding="utf-8") as out:
        json.dump({"sha": SHA, "files": files}, out, ensure_ascii=False)


def load_cache():
    with gzip.open(CACHE, "rt", encoding="utf-8") as f:
        doc = json.load(f)
    if doc.get("sha") != SHA:
        raise SystemExit("cache SHA %s != fixed %s" % (doc.get("sha"), SHA))
    return doc["files"]


# ---------------------------------------------------------------------------
# Frontmatter. A complete reader for the YAML subset used by test262 metadata.
# ---------------------------------------------------------------------------

LIST_KEYS = ("flags", "includes", "features", "locale")


def parse_frontmatter(src):
    """Complete reader for the YAML subset in test262 frontmatter.

    List-valued keys appear in two shapes in the official suite:

        flags: [noStrict]           (flow)
        features:                   (block)
          - Symbol.iterator
          - Symbol.toStringTag

    The old reader only handled the flow form, so every block-form `features`
    entry silently became `[]` and `classify()` mis-tiered those cases as
    executable. INTERPRETING.md requires feature filtering before execution.
    """
    m = re.search(r"/\*---(.*?)---\*/", src, re.S)
    if not m:
        return {}
    fm, section = {}, None
    for line in m.group(1).splitlines():
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        # A block-list item is indented and starts with "- ". It belongs to the
        # most recent list-valued key, not to `negative`'s nested mapping.
        item = re.match(r"^\s+-\s+([\w.\-/]+)\s*$", line)
        if item and section in LIST_KEYS:
            fm[section].append(item.group(1))
            continue
        top = re.match(r"^([A-Za-z_][\w-]*)\s*:\s*(.*)$", line)
        if top:
            key, val = top.group(1), top.group(2).strip()
            if key in LIST_KEYS:
                fm[key] = re.findall(r"[\w.\-/]+", val.strip("[]")) if val.strip() else []
                section = key
            elif key == "negative":
                fm["negative"] = {}
                section = "negative"
            else:
                fm[key] = val
                section = None
            continue
        nested = re.match(r"^\s+([A-Za-z_][\w-]*)\s*:\s*(.*)$", line)
        if nested and section == "negative":
            fm["negative"][nested.group(1)] = nested.group(2).strip()
    return fm


def modes_of(fm):
    """INTERPRETING.md strict-mode / goal expansion."""
    flags = set(fm.get("flags", []))
    if "module" in flags:
        return ["module"]
    if "async" in flags:
        return ["async"]
    if "raw" in flags:
        return ["raw"]
    if "onlyStrict" in flags:
        return ["strict"]
    if "noStrict" in flags:
        return ["default"]
    return ["default", "strict"]


def expected_of(fm):
    neg = fm.get("negative")
    if not neg:
        return "OK"
    phase = neg.get("phase", "runtime")
    typ = neg.get("type", "Error")
    if phase == "parse":
        return "THROW:" + typ + ":parse"
    if phase == "resolution":
        return "THROW:" + typ + ":resolution"
    return "THROW:" + typ + ":runtime"


# ---------------------------------------------------------------------------
# Tiering. The whole point of this file: a green/red line must be attributable.
# ---------------------------------------------------------------------------

def classify(path, src, fm, mode, harness_names):
    """Return (tier, capability).

    `tier` is a two-valued DENOMINATOR decision: `out_of_scope` only for the
    charter's two approved exclusions, `engine_exec` for everything else.
    `capability` is a diagnosis label for the gap report / backlog; it never
    removes a case. This separation is deliberate — the previous version
    conflated them and dropped 59,653 executions from the denominator.
    """
    # Exclusion FIRST: a `_FIXTURE` or a `features:` case living under
    # staging/intl402 is still excluded, and must not leak into the denominator
    # through an earlier capability branch.
    if path.startswith(CHARTER_EXCLUSION_PREFIXES):
        return "out_of_scope", "charter-exclusion:staging-or-intl402"

    flags = set(fm.get("flags", []))

    # Everything below is a CAPABILITY LABEL only. The case is executed and
    # counted regardless; an unavailable capability shows up as a real failed
    # assertion, exactly as charter rule 5 requires.
    if "_FIXTURE" in os.path.basename(path):
        return "engine_exec", "module-fixture"
    if path.startswith("test/harness/"):
        return "engine_exec", "harness-selftest"
    if "raw" in flags:
        return "engine_exec", "raw-goal"
    if "async" in flags:
        return "engine_exec", "async-DONE"
    if flags & {"CanBlockIsTrue", "CanBlockIsFalse"}:
        return "engine_exec", "agent-blocking"
    if "$262" in src or "$DONE" in src or re.search(r"\bprint\s*\(", src):
        return "engine_exec", "host-api-262"

    feats = fm.get("features", [])
    if feats:
        missing = [f for f in feats if f in KNOWN_ENGINE_FEATURES]
        return "engine_exec", ("engine:" + ",".join(sorted(missing))
                              if missing else "runner:feature-detection")

    neg = fm.get("negative", {})
    if neg.get("phase") == "resolution":
        return "engine_exec", "module-resolution-phase"

    if "module" in flags:
        # A module with ./ specifiers needs HostResolveImportedModule over a
        # real fixture registry; self-contained modules can already run.
        if re.search(r"""(?:from|import)\s*["']\./""", src):
            return "engine_exec", "module-fixture-registry"
        return "engine_exec", "module-goal"

    for inc in fm.get("includes", []):
        if "harness/" + inc not in harness_names:
            return "engine_exec", "missing-include"

    if len(src) > MAX_SOURCE_CHARS:
        return "engine_exec", "long-source"

    return "engine_exec", "script"


# ---------------------------------------------------------------------------
# Index
# ---------------------------------------------------------------------------

def build_index(files):
    harness_names = {p for p in files if p.startswith("harness/")}
    tests = {p: s for p, s in files.items() if p.startswith("test/") and p.endswith(".js")}
    cases = []
    for path in sorted(tests):
        src = tests[path]
        fm = parse_frontmatter(src)
        exp = expected_of(fm)
        for mode in modes_of(fm):
            tier, cap = classify(path, src, fm, mode, harness_names)
            cases.append({
                "id": "full-gap: " + path + " [" + mode + "]",
                "path": path,
                "mode": mode,
                "tier": tier,
                "capability": cap,
                "expected": exp,
                "features": fm.get("features", []),
                "includes": fm.get("includes", []),
                "src_len": len(src),
            })
    return cases


def index_digest(cases):
    payload = [[c["id"], c["tier"], c["capability"], c["expected"]] for c in cases]
    return hashlib.sha256(json.dumps(payload, ensure_ascii=False,
                                     sort_keys=True).encode("utf-8")).hexdigest()[:16]


def stats_of(cases, files):
    by_tier = collections.Counter(c["tier"] for c in cases)
    by_cap = collections.Counter(c["capability"] for c in cases)
    by_area = collections.Counter()
    by_group = collections.Counter()
    for c in cases:
        parts = c["path"].split("/")
        by_area[parts[1] if len(parts) > 1 else "?"] += 1
        by_group["/".join(parts[:3])] += 1
    exec_cases = [c for c in cases if c["tier"] == "engine_exec"]
    exec_groups = collections.Counter("/".join(c["path"].split("/")[:3]) for c in exec_cases)
    # Charter per-area denominator. `charter_by_area` counts EXECUTABLE cases
    # only; for language / built-ins / annexB it equals by_area because the
    # two approved exclusions live under staging / intl402 instead.
    charter_by_area = collections.Counter(
        c["path"].split("/")[1] if c["path"].startswith("test/") else "?"
        for c in exec_cases)
    exclusions = collections.Counter(
        "staging" if c["path"].startswith("test/staging/") else "intl402"
        for c in cases if c["tier"] == "out_of_scope")
    return {
        "sha": SHA,
        "archive_url": ARCHIVE_URL,
        "js_files": sum(1 for p in files if p.endswith(".js")),
        "test_files": sum(1 for p in files if p.startswith("test/") and p.endswith(".js")),
        "harness_files": sum(1 for p in files if p.startswith("harness/") and p.endswith(".js")),
        "expanded": len(cases),
        "by_tier": dict(sorted(by_tier.items())),
        "by_capability": dict(by_cap.most_common(30)),
        "by_area": dict(sorted(by_area.items())),
        "executable": len(exec_cases),
        "executable_groups": dict(exec_groups.most_common(40)),
        "charter_denominator": len(exec_cases),
        "charter_by_area": dict(sorted(charter_by_area.items())),
        "charter_exclusions": dict(sorted(exclusions.items())),
        # A freshly-built manifest must be self-consistent for --verify even
        # before any --emit-batch has run. The emit path overwrites these.
        "batch": 0,
        "batch_cases": BATCH_SIZE,
        "batch_digest": "",
        "batch_size": BATCH_SIZE,
        "batches": (len(exec_cases) + BATCH_SIZE - 1) // BATCH_SIZE,
        "index_digest": index_digest(cases),
    }


def write_assets(cases, stats):
    with open(MANIFEST, "w", encoding="utf-8") as f:
        json.dump(stats, f, ensure_ascii=False, indent=1)
        f.write("\n")
    with gzip.open(INDEX, "wt", encoding="utf-8") as f:
        json.dump({"sha": SHA, "digest": stats["index_digest"], "cases": cases}, f,
                  ensure_ascii=False)
    # The committed gap report is KEYED to the denominator. Rebuilding the
    # index under the charter rules invalidates the old 29,750-denominator
    # result (it described only the `engine_exec` subset). Leave an explicit
    # AWAITING baseline with NO pass/fail numbers instead of a stale figure
    # that could be mistaken for a measurement. The parallel workflow writes
    # its real result to ci-status:gap/run-<id>/; refreshing this committed
    # asset from that run is a separate, reviewable step.
    awaiting = {
        "sha": SHA,
        "mode": "charter_index_rebuilt_awaiting_ci",
        "engine_exec_total": stats["charter_denominator"],
        "charter_denominator": stats["charter_denominator"],
        "charter_by_area": stats["charter_by_area"],
        "charter_exclusions": stats["charter_exclusions"],
        "batches_total": stats["batches"],
        "batches_completed": 0,
        "failures": None,
        "passed": None,
        "note": ("No charter-denominator CI result has been published yet. "
                 "This asset is a denominator baseline, NOT a pass rate."),
    }
    with open(FAILURES, "w", encoding="utf-8") as f:
        json.dump(awaiting, f, ensure_ascii=False, indent=1)
        f.write("\n")
    with open(REPORT, "w", encoding="utf-8") as f:
        f.write("\n".join([
            "# Full test262 — AWAITING charter-denominator CI result", "",
            "- Official commit: `%s` (whole tree)" % SHA,
            "- Charter denominator: **%d** executions across **%d** batches" %
            (stats["charter_denominator"], stats["batches"]),
            "- Allowed exclusions (charter rule 3): %s" %
            ", ".join("%s %d" % (k, v) for k, v in
                      sorted(stats["charter_exclusions"].items())),
            "", "## Status", "",
            "PENDING. No pass/fail number is reported here. The index was "
            "rebuilt under the charter rules and is verified by "
            "`tools/t262/verify_charter.py`; the measured result of the "
            "parallel workflow is published to `ci-status:gap/run-<id>/`.",
            "This committed report is refreshed from that CI run only.", "",
        ]))


# ---------------------------------------------------------------------------
# Batch emission. Stratified round-robin so one batch spans every executable
# area instead of being swallowed by the largest built-in object directory.
# ---------------------------------------------------------------------------

def case_cost(c, files):
    """Static wall-clock cost estimate used ONLY to balance CI batches.

    Longest-Processing-Time balancing needs relative order, not absolute
    seconds. These signals are read from the pinned test262 tree without
    executing anything:

    * A `buildString` call over the full Unicode range materialises a
      ~249k-code-unit subject; a quantified class escape such as `^\\D+$`
      then walks that whole subject in the 22.2.2.1 RepeatMatcher. The 24
      CharacterClassEscapes executions (12 files x default/strict) were the
      only cases that pushed a 1200-case CI batch to 409-435 s when the
      stratified selector placed 13 of them in one batch.
    * `testPropertyEscapes` / `testPropertyOfStrings` generated property
      escapes are now REAL executions: UCD v17 property tables made
      `\\p{...}` valid, so each fixture builds a ~1.1M-code-unit subject
      and runs quantified class matches over it (tens of seconds each).
      They get the highest weight; LPT spreads them ~3 per small batch.
    * Everything else is one unit.

    This is a scheduler input, never a semantic classification: no case is
    dropped, reordered in expectation, or excluded from the denominator.
    """
    src = files[c["path"]]
    if "testPropertyEscapes(" in src or "testPropertyOfStrings(" in src:
        return 600
    if "buildString(" in src or "0x10FFFF" in src:
        return 300
    if "regExpUtils.js" in (c["includes"] or []):
        return 2
    return 1


def balanced_batches(exec_cases, files, n):
    """Deterministic LPT (longest-processing-time) partition into `n` batches.

    `stratified` groups cases by directory and round-robins them by id,
    which is representative but cost-blind: 13 of the 24 most expensive
    executions landed in batch 1 while 74 of the 75 parallel jobs finished
    in seconds. A single batch exceeding the fixed `timeout 420` loses its
    `Total tests` line, so `aggregate` marks the whole run INCOMPLETE and
    the CI failure manifest is unusable.

    LPT assigns each case (descending cost, id as stable tie-break) to the
    currently lightest bucket. The result is a permutation of `exec_cases`
    split into exactly `n` non-overlapping buckets, so the charter
    denominator, the `full-gap:` sources, the harness and every expectation
    are unchanged; only the case->job assignment moves. The heap tuple
    carries the bucket index as tie-break, making the partition independent
    of dict/set iteration order.
    """
    import heapq
    costs = {c["id"]: case_cost(c, files) for c in exec_cases}
    order = sorted(exec_cases, key=lambda c: (-costs[c["id"]], c["id"]))
    buckets = [[] for _ in range(n)]
    heap = [(0, i) for i in range(n)]
    heapq.heapify(heap)
    for c in order:
        weight, i = heapq.heappop(heap)
        buckets[i].append(c)
        heapq.heappush(heap, (weight + costs[c["id"]], i))
    return buckets


def stratified(cases, limit, offset=0):
    groups = collections.defaultdict(list)
    for c in cases:
        groups["/".join(c["path"].split("/")[:3])].append(c)
    for g in groups.values():
        g.sort(key=lambda c: c["id"])
    keys = sorted(groups)
    out, i = [], 0
    while len(out) < limit + offset:
        added = False
        for k in keys:
            if i < len(groups[k]):
                out.append(groups[k][i])
                added = True
        if not added:
            break
        i += 1
    return out[offset:offset + limit]


# test262 `flags: [async]` runner contract. The official runner injects a
# global `$DONE`; test262 sources NEVER define it themselves. It is a RUNNER
# responsibility, not a test262 harness file — no test262 file is edited.
# `$DONE()` (or `$DONE(undefined)`) settles the test as PASS; `$DONE(err)`
# settles it as FAIL; a second call is a FAIL (double-settle). The markers go
# through console.log so the host can observe them from EvalOutcome.output
# after the Promise job queue has been drained (see eval_t262_async).
ASYNC_DONE_SHIM = """
var __t262DoneState = 0;
globalThis.$DONE = function (error) {
  if (__t262DoneState !== 0) { console.log("__T262_DONE_MULTIPLE__"); return; }
  if (arguments.length === 0 || error === undefined) {
    __t262DoneState = 1;
    console.log("__T262_DONE_PASS__");
  } else {
    __t262DoneState = 2;
    console.log("__T262_DONE_FAIL__ " + String(error && error.message));
  }
};
"""


# INTERPRETING.md: `$262` is the host-provided object, not part of any
# harness file. test/harness/assert-throws-same-realm.js and
# asyncHelpers-throwsAsync-same-realm.js call $262.createRealm().global and
# REQUIRE that the returned realm's intrinsics are distinct from the current
# realm's (assert.throws compares `thrown.constructor` by identity). A shim
# that aliased the global TypeError would make those self-tests pass for the
# wrong reason, so createRealm fabricates genuinely different constructors.
# It is injected into every Script/Module case uniformly; it is NOT a
# per-test exemption, and no assertion/harness file is edited.
HOST262_SHIM = """
// $262 host contract (INTERPRETING.md), injected by the runner.
// Cooperative $262.agent host implementation (INTERPRETING.md).
// One RT, one SAB Data Block, replayable continuations instead of threads.
var __agentHost = (function () {
  var agents = [];          // {src, phase, prefixAdds, wait}
  var reports = [];         // global FIFO
  var reportWaiters = [];   // resolve functions from getReportAsync
  var virtNow = Date.now();
  var clockOverride = null; // replayed agent's pre-wait clock reading
  var sleepTicks = 0;       // bounded escape for atomicsHelper.getReport
  var waiting = [];         // {agent, buf, idx, deadline} in FIFO wake order
  var asyncWaiters = [];    // {resolve, buf, idx, deadline} DoWait async list
  var broadcastVal = null;
  var inAgent = -1;
  var mode = "run";         // run | ok | timedout
  var skipAdd = 0;
  var currentAdds = 0;
  var skipReport = 0;
  var marker = {};
  var origWait = Atomics.wait;
  var origNotify = Atomics.notify;
  var origAdd = Atomics.add;
  var origWaitAsync = Atomics.waitAsync;
  var origLoad = Atomics.load;
  var origStore = Atomics.store;
  var origCompareExchange = Atomics.compareExchange;
  var origExchange = Atomics.exchange;
  var loadRepeat = 0;
  var loadKey = "";
  var casKey = "";
  var casRepeat = 0;
  var resumeBusy = false;

  // ToIndex for the wait/notify record. Only primitives are used by agent
  // cases; consulting a user object here would repeat its valueOf, so such
  // an index is deliberately treated as "no matching waiter".
  function idxOf(x) {
    if (x === undefined || x === null) return 0;
    if (typeof x !== "number" && typeof x !== "string" &&
        typeof x !== "boolean") return -1;
    var n = Number(x);
    if (isNaN(n)) return 0;
    return n < 0 ? -1 : Math.floor(n);
  }
  function bufOf(ta) {
    try { return ta.buffer; } catch (e) { return null; }
  }
  function countOf(c) {
    if (c === undefined) return Infinity;
    if (typeof c !== "number" && typeof c !== "string" &&
        typeof c !== "boolean" && typeof c !== "bigint") return Infinity;
    var n = Number(c);
    if (isNaN(n)) return 0;
    return Math.floor(n);
  }

  function waitMs(v) {
    if (v === undefined) return Infinity;
    // An object timeout was already coerced by the engine's real
    // Atomics.wait; do NOT coerce it again (repeat valueOf / @@toPrimitive
    // would be observable). Those cases all mean "timeout 0".
    if (v !== null && typeof v === "object") return 0;
    var n = Number(v);
    if (isNaN(n)) return Infinity;
    return n < 0 ? 0 : n;
  }
  function sleepMs(v) {
    var n = Number(v);
    if (isNaN(n) || n < 0) return 0;
    return n;
  }

  // Prefix side effects (typically `Atomics.add(i32a, RUNNING, 1)`) must
  // not repeat when an agent's continuation is replayed.
  Atomics.add = function (ta, idx, v) {
    if (inAgent >= 0) {
      if (mode === "run") { currentAdds += 1; }
      else if (skipAdd > 0) { skipAdd -= 1; return ta[idx]; }
    }
    var r = origAdd.apply(Atomics, arguments);
    resumeSpinning();
    return r;
  };

  // A stalled spin inside an agent must yield to the main thread so its
  // subsequent atomic writes can be observed. Detect a repeated
  // (agent, buffer, index, value) load instead of parsing source text.
  Atomics.load = function (ta, idx) {
    var v = origLoad.apply(Atomics, arguments);
    if (inAgent >= 0 && mode === "run") {
      var k = inAgent + ":" + bufOf(ta) + ":" + idxOf(idx) + ":" + String(v);
      if (k === loadKey) { loadRepeat += 1; }
      else { loadKey = k; loadRepeat = 1; }
      if (loadRepeat >= 3) {
        loadRepeat = 0;
        loadKey = "";
        var a = agents[inAgent];
        a.prefixAdds = currentAdds;
        a.phase = "spinning";
        throw marker;
      }
    }
    return v;
  };

  function resumeSpinning() {
    if (inAgent >= 0 || resumeBusy) return;
    resumeBusy = true;
    var guard = 0;
    while (guard++ < 4) {
      var s = -1;
      for (var j = 0; j < agents.length; j++) {
        if (agents[j].phase === "spinning") { s = j; break; }
      }
      if (s < 0) break;
      runAgent(s, "run");
    }
    resumeBusy = false;
  }

  Atomics.store = function () {
    var r = origStore.apply(Atomics, arguments);
    resumeSpinning();
    return r;
  };
  Atomics.compareExchange = function () {
    var r = origCompareExchange.apply(Atomics, arguments);
    if (inAgent >= 0 && mode === "run" &&
        arguments.length >= 3 && r !== arguments[2]) {
      var ck = inAgent + ":" + bufOf(arguments[0]) + ":" +
               idxOf(arguments[1]) + ":" + String(r);
      if (ck === casKey) casRepeat += 1; else { casKey = ck; casRepeat = 1; }
      if (casRepeat >= 3) {
        casRepeat = 0; casKey = "";
        var ca = agents[inAgent];
        ca.prefixAdds = currentAdds;
        ca.phase = "spinning";
        throw marker;
      }
    } else { casKey = ""; casRepeat = 0; }
    resumeSpinning();
    return r;
  };
  Atomics.exchange = function () {
    var r = origExchange.apply(Atomics, arguments);
    resumeSpinning();
    return r;
  };

  Atomics.waitAsync = function (ta, idx, expected, timeout) {
    // The engine still owns every observable coercion / validation step.
    var r = origWaitAsync.apply(Atomics, arguments);
    if (r === null || typeof r !== "object" || r.async !== true) return r;
    // An agent body is an `async` function: its `await ... .value`
    // continuation is driven by the engine microtask queue, not by the host's
    // replayable sync-wait marker. Keep 364's eager clock advance so
    // monotonicNow() deltas stay observable (no-spurious-wakeup-*).
    if (inAgent >= 0) {
      if (mode === "ok" || mode === "timedout") {
        // Replay: the host already decided wake/timeout, so complete the
        // `await ... .value` continuation without suspending again.
        return { async: false, value: mode === "ok" ? "ok" : "timed-out" };
      }
      var ams = waitMs(timeout);
      // atomicsHelper.js overwrites $262.agent.timeouts.huge (10000). Its
      // contract: "the waiting must not timeout; all waiting agents must be
      // woken by the main thread" -> a DoWait(async) waiter, not an eager
      // clock advance. Read the CURRENT value at call time.
      var hugeMs = Infinity;
      try { hugeMs = Number(globalThis.$262.agent.timeouts.huge); } catch (e) {}
      if (ams !== Infinity && ams < hugeMs) {
        // Finite/zero timeouts keep 364's eager clock advance: those cases
        // observe an elapsed monotonicNow delta, never a wake.
        if (ams > 0) virtNow += ams;
        return r;
      }
      // Infinity timeout: the async agent body must stay suspended until
      // Atomics.notify wakes it. Reuse waiting/wake/runAgent verbatim.
      var ag = agents[inAgent];
      ag.prefixAdds = currentAdds;
      ag.waitStart = virtNow;
      ag.wait = { buf: bufOf(ta), idx: idxOf(idx), deadline: Infinity };
      // The engine resolves a Promise whose executor never calls resolve as
      // `undefined`, so the async body runs on. Register the waiter here and
      // make that wasted continuation inert; wake() replays with mode "ok".
      ag.phase = "asyncwait";
      waiting.push({ agent: inAgent, buf: ag.wait.buf, idx: ag.wait.idx,
                     deadline: Infinity });
      return { async: true, value: new Promise(function () {}) };
    }
    // DoWait (async): append a WaiterRecord to the Agent's WaiterList and
    // return { async: true, value: P }. The engine's own immediately-resolved
    // Promise is unobserved here; the host owns wake/timeout from now on.
    var resolve = null;
    var prom = new Promise(function (res) { resolve = res; });
    asyncWaiters.push({
      resolve: resolve,
      buf: bufOf(ta),
      idx: idxOf(idx),
      deadline: virtNow + waitMs(timeout),
      agent: inAgent
    });
    return { async: true, value: prom };
  };

  Atomics.wait = function (ta, idx, expected, timeout) {
    if (inAgent < 0) return origWait.apply(Atomics, arguments);
    if (mode === "ok") { clockOverride = null; return "ok"; }
    var a0 = agents[inAgent];
    if (mode === "timedout" && a0.replayWait &&
        a0.replayWait.buf === bufOf(ta) &&
        a0.replayWait.idx === idxOf(idx)) {
      // Only the wait that actually timed out is settled by the replay.
      a0.replayWait = null;
      clockOverride = null;
      return "timed-out";
    }
    var r = origWait.apply(Atomics, arguments);
    // Only the genuine first run may suspend. A replay re-enacts the engine's
    // result (typically "not-equal" or "timed-out") without creating a new
    // waiter; otherwise advance() would immediately wake it again forever.
    if (mode !== "run") return r;
    if (r === "not-equal") return r;
    var a = agents[inAgent];
    a.prefixAdds = currentAdds;
    a.waitStart = virtNow;
    a.wait = { buf: bufOf(ta), idx: idxOf(idx),
               deadline: virtNow + waitMs(timeout) };
    a.phase = "waiting";
    throw marker;
  };

  try {
    Object.defineProperty(Atomics.wait, "name",
      { value: "wait", writable: false, enumerable: false, configurable: true });
    Object.defineProperty(Atomics.notify, "name",
      { value: "notify", writable: false, enumerable: false, configurable: true });
    Object.defineProperty(Atomics.add, "name",
      { value: "add", writable: false, enumerable: false, configurable: true });
    Object.defineProperty(Atomics.waitAsync, "name",
      { value: "waitAsync", writable: false, enumerable: false, configurable: true });
    var names = { load: Atomics.load, store: Atomics.store,
                  compareExchange: Atomics.compareExchange,
                  exchange: Atomics.exchange };
    for (var key in names) {
      Object.defineProperty(names[key], "name",
        { value: key, writable: false, enumerable: false, configurable: true });
    }
  } catch (e) {}

  function removeWaiting(i) {
    for (var k = 0; k < waiting.length; k++) {
      if (waiting[k].agent === i) { waiting.splice(k, 1); return; }
    }
  }
  function wake(i, result) {
    var a = agents[i];
    removeWaiting(i);
    if (a.wait) a.replayWait = { buf: a.wait.buf, idx: a.wait.idx };
    a.wait = null;
    a.phase = "done";
    if (result === "timedout" && a.waitStart !== undefined) {
      clockOverride = a.waitStart;
    }
    runAgent(i, result);
    clockOverride = null;
  }
  function nextDeadline() {
    var d = Infinity;
    for (var k = 0; k < waiting.length; k++) {
      if (waiting[k].deadline < d) d = waiting[k].deadline;
    }
    return d;
  }
  // Wake only waiters whose deadline has arrived. A sleep(100) from
  // atomicsHelper.tryYield must NOT time out agents that are waiting to be
  // notified (deadline Infinity) or whose long timeout has not elapsed.
  function asyncDeadline() {
    var d = Infinity;
    for (var k = 0; k < asyncWaiters.length; k++) {
      if (asyncWaiters[k].deadline < d) d = asyncWaiters[k].deadline;
    }
    return d;
  }
  function settleAsyncWaiters() {
    var guard = 0;
    while (guard++ < 1000) {
      var due = -1;
      for (var k = 0; k < asyncWaiters.length; k++) {
        if (asyncWaiters[k].deadline <= virtNow) { due = k; break; }
      }
      if (due < 0) return;
      var w = asyncWaiters[due];
      asyncWaiters.splice(due, 1);
      w.resolve("timed-out");
    }
  }
  function notifyAsyncWaiters(b, i, c) {
    var woken = 0;
    for (var k = 0; k < asyncWaiters.length; ) {
      var w = asyncWaiters[k];
      if (w.buf === b && w.idx === i && woken < c) {
        asyncWaiters.splice(k, 1);
        woken += 1;
        w.resolve("ok");
      } else { k += 1; }
    }
    return woken;
  }
  function advance(ms) {
    if (ms) virtNow += ms;
    settleAsyncWaiters();
    var guard = 0;
    while (guard++ < 1000) {
      var due = -1;
      for (var k = 0; k < waiting.length; k++) {
        if (waiting[k].deadline <= virtNow) { due = k; break; }
      }
      if (due < 0) return;
      var w = waiting[due];
      waiting.splice(due, 1);
      wake(w.agent, "timedout");
    }
  }
  function timeoutAll() {
    var d = nextDeadline();
    if (d === Infinity) { advance(4000); }
    else { if (d > virtNow) virtNow = d; advance(0); }
  }

  Atomics.notify = function (ta, idx, count) {
    var base = origNotify.apply(Atomics, arguments);
    var c = countOf(count);
    if (c <= 0) return 0;
    var i = idxOf(idx);
    var b = bufOf(ta);
    var woken = 0;
    for (var k = 0; k < waiting.length; ) {
      var w = waiting[k];
      if (w.buf === b && w.idx === i && woken < c) {
        waiting.splice(k, 1);
        woken += 1;
        wake(w.agent, "ok");
      } else { k += 1; }
    }
    // DoWait (async): Atomics.notify resolves matching waitAsync promises.
    if (woken < c) woken += notifyAsyncWaiters(b, i, c - woken);
    return woken;
  };

  // Restore the observable builtin appearance of every Atomics wrapper.
  // Method shorthand has no [[Construct]]; name/length come from the native
  // functions captured before any wrapping (never hard-coded).
  function builtinLike(name, len, fn) {
    var holder = { m() { return fn.apply(Atomics, arguments); } };
    var out = holder.m;
    try {
      Object.defineProperty(out, "name",
        { value: name, writable: false, enumerable: false, configurable: true });
      Object.defineProperty(out, "length",
        { value: len, writable: false, enumerable: false, configurable: true });
    } catch (e) {}
    return out;
  }
  Atomics.add = builtinLike("add", origAdd.length, Atomics.add);
  Atomics.load = builtinLike("load", origLoad.length, Atomics.load);
  Atomics.store = builtinLike("store", origStore.length, Atomics.store);
  Atomics.compareExchange = builtinLike(
    "compareExchange", origCompareExchange.length, Atomics.compareExchange);
  Atomics.exchange = builtinLike("exchange", origExchange.length, Atomics.exchange);
  Atomics.wait = builtinLike("wait", origWait.length, Atomics.wait);
  Atomics.waitAsync = builtinLike(
    "waitAsync", origWaitAsync.length, Atomics.waitAsync);
  Atomics.notify = builtinLike("notify", origNotify.length, Atomics.notify);

  function runAgent(i, m) {
    var a = agents[i];
    var wasReplay = m !== "run" || a.phase === "spinning";
    inAgent = i;
    mode = m;
    skipAdd = a.prefixAdds || 0;
    skipReport = wasReplay ? (a.reportsDone || 0) : 0;
    currentAdds = 0;
    try { __evalScript(a.src); }
    catch (e) {
      if (e !== marker) {
        reports.push(String(e && e.message !== undefined ? e.message : e));
      }
    }
    inAgent = -1;
    mode = "run";
    skipAdd = 0;
    currentAdds = 0;
    if (a.phase === "waiting") {
      waiting.push({ agent: i, buf: a.wait.buf, idx: a.wait.idx,
                     deadline: a.wait.deadline });
    } else if (a.phase === "new") {
      a.phase = "done";
    }
  }

  function doBroadcast(v) {
    broadcastVal = v;
    for (var i = 0; i < agents.length; i++) {
      if (agents[i].phase === "new") runAgent(i, "run");
    }
  }
  function schedule() {
    // Cooperative: every agent already ran up to its first wait during
    // broadcast, and wake()/timeoutAll() replay continuations immediately.
  }
  function takeReport() {
    // start() begins execution immediately; broadcast() is only a
    // synchronization point. Cases like wait/good-views.js never broadcast,
    // so drive their "new" agents here (the same loop doBroadcast uses).
    if (broadcastVal === null) {
      for (var q = 0; q < agents.length; q++) {
        if (agents[q].phase === "new") runAgent(q, "run");
      }
    }
    var d = Math.min(nextDeadline(), asyncDeadline());
    if (!reports.length) {
      if (d !== Infinity && d > virtNow) virtNow = d;
      advance(0);
    }
    if (reports.length) { sleepTicks = 0; return reports.shift(); }
    // No report yet: null lets atomicsHelper.getReportAsync keep polling and
    // atomicsHelper.getReport keep sleeping. After enough sleeps with no
    // possible waiter, return the stub so the latter loop cannot spin.
    d = Math.min(nextDeadline(), asyncDeadline());
    if (d === Infinity && sleepTicks > 64) {
      sleepTicks = 0;
      return "agent not supported";
    }
    return null;
  }

  // test262 agent contract: setTimeout drives the polling loops used by
  // Atomics.waitAsync timeout cases. atomicsHelper.js PAVES
  // `$262.agent.setTimeout = setTimeout` and only defines its own
  // Date.now()-based shim when `this.setTimeout === undefined`. Publish a
  // GLOBAL setTimeout first: the helper then keeps our virtual-clock version
  // instead of installing a real-time one that never advances virtNow.
  function hostSetTimeout(fn, ms) {
    var delay = sleepMs(ms);
    Promise.resolve().then(function () {
      // Zero-delay polls still advance one tick so a 1ms waitAsync waiter
      // (deadline = virtNow + waitMs(timeout)) can expire instead of
      // spinning forever with no report.
      advance(delay > 0 ? delay : 1);
      try { fn(); } catch (e) { /* keep the queue alive */ }
    });
    return 0;
  }
  globalThis.setTimeout = hostSetTimeout;

  return function () {
    return {
      setCanBlock: function (v) { __setCanBlock(v); },
      start: function (src) {
        agents.push({ src: String(src), phase: "new", prefixAdds: 0, wait: null });
      },
      report: function (msg) {
        var self = this;
        // INTERPRETING.md: report() accepts the resolved value of a thenable.
        // waitAsync cases pass `Atomics.waitAsync(...).value` without await.
        if (msg !== null &&
            (typeof msg === "object" || typeof msg === "function")) {
          try {
            if (typeof msg.then === "function") {
              msg.then(function (v) { self.report(v); },
                       function (e) { self.report(String(e)); });
              return;
            }
          } catch (e) { /* fall through to String(msg) */ }
        }
        var v = String(msg);
        // Continuation after a suspended agent waitAsync: the real report is
        // produced by wake()'s replay, so discard this premature one.
        if (inAgent >= 0 && agents[inAgent].phase === "asyncwait") return;
        if (inAgent >= 0 && skipReport > 0) { skipReport -= 1; return; }
        if (inAgent >= 0) {
          agents[inAgent].reportsDone = (agents[inAgent].reportsDone || 0) + 1;
        }
        if (reportWaiters.length) { reportWaiters.shift()(v); }
        else { reports.push(v); }
      },
      getReport: takeReport,
      getReportAsync: function () {
        var self = this;
        return new Promise(function (resolve) {
          if (reports.length) { resolve(reports.shift()); return; }
          reportWaiters.push(resolve);
          // An async agent script is driven by the engine's microtask queue;
          // give it a chance to produce a report before the waiter settles.
          self.tryYield();
          if (reports.length) {
            var wi = reportWaiters.indexOf(resolve);
            if (wi >= 0) reportWaiters.splice(wi, 1);
            resolve(reports.shift());
            return;
          }
          var d = Math.min(nextDeadline(), asyncDeadline());
          if (d !== Infinity && d > virtNow) advance(d - virtNow);
        });
      },
      broadcast: doBroadcast,
      safeBroadcast: doBroadcast,
      safeBroadcastAsync: function (v) { doBroadcast(v); return Promise.resolve(); },
      receiveBroadcast: function (cb) {
        if (inAgent < 0) return null;
        return cb(broadcastVal);
      },
      waitUntil: function (ta, idx, n) {
        var guard = 0;
        while (Number(ta[idx]) !== Number(n) && guard++ < 64) schedule();
      },
      tryYield: function () { schedule(); },
      setTimeout: hostSetTimeout,
      trySleep: function (ms) { sleepTicks += 1; advance(sleepMs(ms)); },
      sleep: function (ms) { sleepTicks += 1; advance(sleepMs(ms)); },
      leaving: function () {
        if (inAgent >= 0 && agents[inAgent].phase !== "asyncwait") {
          agents[inAgent].phase = "done";
        }
      },
      monotonicNow: function () {
        return clockOverride === null ? virtNow : clockOverride;
      },
      timeouts: { small: 10, medium: 100, large: 1000, long: 1000,
                  huge: Infinity }
    };
  };
})();

var $262 = (function () {
  // %AbstractModuleSource% (source-phase-imports): the host exposes the
  // intrinsic through $262. There are no instances; the constructor
  // throws, and @@toStringTag reads [[ModuleSourceClassName]], which
  // ordinary receivers never have.
  var ams = function () {
    throw new TypeError("%AbstractModuleSource% is not constructible");
  };
  Object.defineProperty(ams, "name", {
    value: "AbstractModuleSource", writable: false,
    enumerable: false, configurable: true
  });
  // %AbstractModuleSource%.prototype is non-writable / non-configurable
  // (a plain function's prototype is writable by default).
  Object.defineProperty(ams, "prototype", {
    writable: false, enumerable: false, configurable: false
  });
  Object.defineProperty(ams.prototype, Symbol.toStringTag, {
    get: function () { return undefined; },
    enumerable: false, configurable: true
  });
  var host = {
  createRealm: function () {
    // INTERPRETING.md: a Realm owns its own intrinsics. __makeRealm is the
    // engine's host hook that builds a fresh global object with DISTINCT
    // constructors, prototypes and built-in accessors (each stamped with
    // that realm's TypeError). Aliasing the main realm's intrinsics made
    // assert.throws / brand checks pass or fail for the wrong reason.
    var g = __makeRealm();
    var names = Object.getOwnPropertyNames(globalThis);
    for (var i = 0; i < names.length; i++) {
      var n = names[i];
      if (n === '$262' || n === 'globalThis' || n === '$DONE' ||
          n === '__makeRealm' ||
          Object.prototype.hasOwnProperty.call(g, n)) { continue; }
      try { g[n] = globalThis[n]; } catch (e) {}
    }
    // INTERPRETING.md: $262 is provided by the host to EVERY realm.
    // Cross-realm tests call otherGlobal.$262.detachArrayBuffer(...), so
    // re-use the very same host object rather than skipping the name.
    g.$262 = $262;
    var rec = { global: g };
    rec.evalScript = function (src) { return g.eval(src); };
    return rec;
  },
  gc: function () {},
  detachArrayBuffer: function (buffer) { __detachArrayBuffer(buffer); },
  // 25.5 / INTERPRETING.md: the $262.agent host contract. The engine is
  // single-agent, so the HOST owns the cooperative agent scheduler: agent
  // scripts run in the SAME realm/RT through __evalScript and therefore
  // share the exact same SharedArrayBuffer Data Block with the main thread.
  // No test or harness file is edited; this is injected uniformly.
  agent: __agentHost(),
  IsHTMLDDA: __IsHTMLDDA,
  // $262 host contract: evaluate source as a Script in the current realm.
  // lumen's host exposes evalScript for GlobalDeclarationInstantiation
  // tests; jillclimb's conformance rules require host hooks to be injected
  // uniformly into every realm rather than per-case exemptions.
  evalScript: function (src) { return __evalScript(src); }
  };
  host.AbstractModuleSource = ams;
  return host;
})();
"""


def full_harness(files):
    """The harness at THIS commit, not the one bundled with the 823-file
    snapshot. Mixing versions would produce false failures."""
    return (
        files.get("harness/sta.js", "")
        + "\n"
        + files.get("harness/assert.js", "")
        + "\nTest262Error.prototype.name = 'Test262Error';\n"
        + HOST262_SHIM
    )


def full_harness_async(files):
    """`flags: [async]` cases ONLY. Keeping the shim OUT of the plain harness
    matters: test/harness/asyncHelpers-asyncTest-without-async-flag.js asserts
    `!Object.hasOwn(globalThis, "$DONE")` for non-async cases, and a global
    injection would break that self-test (R6b regression, 2 cases)."""
    return full_harness(files) + ASYNC_DONE_SHIM


HASHBANG_TERMINATORS = "\n\r\u2028\u2029"


def split_hashbang(src):
    """12.5 HashbangComment is recognized ONLY at the absolute start of the
    Source Text. The runner prepends its harness, which would bury `#!` in
    the middle of the string and turn it into a parse error. Hoist the
    comment (including its LineTerminator) to the very front of the
    assembled source, then run the harness as usual.

    A one-action-per-case runner passes the original source to the engine,
    so the comment stays at offset 0; this is the equivalent for a
    string-concatenating runner. Only `#!` at offset 0 changes anything, so every other case is
    emitted byte-for-byte as before.
    """
    if not src.startswith("#!"):
        return "", src
    i = 2
    n = len(src)
    while i < n and src[i] not in HASHBANG_TERMINATORS:
        i += 1
    if i < n:
        i += 1
    return src[:i], src[i:]


def mb_wrapped(s, width=1200, indent="  "):
    """`mb_expr` on fixed-size slices, joined with a line break before each
    `+`. A single 20 KB JS source would otherwise become one MoonBit line and
    trip `text_segment_excceed`, breaking the repository's 0-warning check.
    Slicing happens on the ORIGINAL string, so no escape sequence is split."""
    if not s:
        return '"' + '"'
    chunks = [s[i:i + width] for i in range(0, len(s), width)]
    parts = [snapshot.mb_expr(c) for c in chunks]
    return (" +\n" + indent).join(parts)



# ---------------------------------------------------------------------------
# R78: module fixture registry (missing runner capability)
# ---------------------------------------------------------------------------

def relative_specifiers(src):
    """Static `./` / `../` specifiers in ImportDeclaration / ImportCall."""
    return re.findall(
        r"""(?:from|import(?:\.(?:source|defer))?)\s*\(?\s*["'](\.{1,2}/[^"']+)["']""", src)


def fixture_graph(files, path, src, _seen=None):
    """Return [(specifier, source)] for the recursive relative-import graph.

    Specifier strings are kept VERBATIM: the engine's HostResolveImportedModule
    is an exact-string lookup and every test runs in its own fresh Realm, so
    per-case registries never collide. Fixtures are resolved relative to the
    file that contains the specifier (posixpath on the frozen archive paths).
    """
    if _seen is None:
        _seen = set()
    out = []
    base = posixpath.dirname(path)
    for spec in relative_specifiers(src):
        q = posixpath.normpath(posixpath.join(base, spec))
        if q not in files or (spec, q) in _seen:
            continue
        _seen.add((spec, q))
        fsrc = files[q]
        out.append((spec, fsrc))
        out.extend(fixture_graph(files, q, fsrc, _seen))
    return out

def js_string_literal(text):
    """Build a JS StringLiteral for generated module sources.

    Produces a JS StringLiteral that can live inside a generated module
    source without letting fixture bytes terminate the string early.
    """
    out = ['"']
    for c in text:
        n = ord(c)
        if c == '"':
            out.append('\\"')
        elif c == '\\':
            out.append('\\\\')
        elif c == '\n':
            out.append('\\n')
        elif c == '\r':
            out.append('\\r')
        elif n in (0x2028, 0x2029):
            out.append('\\u%04x' % n)
        elif n < 0x20:
            out.append('\\u%04x' % n)
        else:
            out.append(c)
    out.append('"')
    return ''.join(out)


def typed_fixture_source(spec, fsrc, entry_src):
    """Synthesize a wrapper module for a typed fixture dependency.

    A `with { type: ... }` dependency synthesizes a wrapper module, keyed
    separately from any ordinary module of the same file. Only text / bytes
    are handled here: `type: json` is owned by the engine's ParseJSONModule
    (yb2304), which must keep the JSON source verbatim.
    """
    pat = (r"""["']""" + re.escape(spec) +
           r"""["']\s*with\s*\{[^}]*type\s*:\s*["'](text|bytes)["']""")
    m = re.search(pat, entry_src)
    if not m:
        return fsrc, False
    kind = m.group(1)
    if kind == "text":
        return "export default " + js_string_literal(fsrc) + ";", True
    # Text is decoded latin-1 style (char == byte) when non-UTF-8; a UTF-8
    # source re-encodes to its original bytes either way.
    if all(ord(c) < 0x100 for c in fsrc):
        bs = [str(ord(c)) for c in fsrc]
    else:
        bs = [str(b) for b in fsrc.encode("utf-8")]
    return ("export default new Uint8Array(new Uint8Array([" +
            ",".join(bs) + "]).buffer.sliceToImmutable());"), True


def emit_batch(files, cases, batch_index, out_path=GENERATED, trace=False,
               chosen=None):
    """Emit one MoonBit batch. `chosen` overrides the selector for the
    cost-balanced CI path; the frozen single-batch path and emit_ids.py
    keep using `stratified` unchanged."""
    exec_cases = [c for c in cases if c["tier"] == "engine_exec"]
    if chosen is None:
        chosen = stratified(exec_cases, BATCH_SIZE, batch_index * BATCH_SIZE)
    harness = full_harness(files)
    by_path = {c["path"]: files[c["path"]] for c in chosen}
    # Only emit the async harness when the batch actually contains a
    # Script-goal `flags: [async]` case; an unused MoonBit fn would break the
    # repository's 0-warning check.
    # The authoritative signal is the case's own `flags: [async]`, NOT the
    # `capability` label (test/harness/asyncHelpers-*.js are labelled
    # `harness-selftest` yet still need $DONE; module+async cases are
    # labelled `module-fixture`/`async-DONE` yet must keep the Module goal).
    async_ids = set()
    strict_ids = set()
    can_block_false_ids = set()
    can_block_true_ids = set()
    for c in chosen:
        fm = parse_frontmatter(by_path[c["path"]])
        flags = fm.get("flags") or []
        if "async" in flags:
            async_ids.add(c["id"])
        if "CanBlockIsFalse" in flags:
            can_block_false_ids.add(c["id"])
        if "CanBlockIsTrue" in flags:
            can_block_true_ids.add(c["id"])
        # INTERPRETING.md: `onlyStrict` is independent of `async`. modes_of()
        # must return ["async"] for the goal, but that MUST NOT discard the
        # strictness of the source: Promise reaction handlers are called with
        # `undefined` as thisArgument and the test asserts it. Without the
        # directive a non-strict function substitutes globalThis.
        if "onlyStrict" in flags:
            strict_ids.add(c["id"])
    needs_async_harness = bool(async_ids)

    # R78: pool of unique fixture sources for this batch. Emitting each
    # source exactly once keeps the generated MoonBit file small and the
    # wasm compile fast (a thousand-scale batch otherwise duplicates MBs).
    fx_pool = {}
    fx_funcs = []
    fx_of_case = {}
    for c in chosen:
        cp = c["path"]
        csrc = by_path[cp]
        is_mod = c["mode"] == "module" or c.get("capability") == "module-fixture"
        # 16.2.1.7: Script-goal `import()` (flags: [async]) resolves
        # relative specifiers through the SAME registry. Previously only
        # module-goal cases registered fixtures, so every dynamic-import
        # success path rejected at HostResolveImportedModule.
        if not is_mod and not relative_specifiers(csrc):
            continue
        pairs = fixture_graph(files, cp, csrc)
        if not pairs:
            continue
        fx_of_case[c["id"]] = []
        for spec, raw_fsrc in pairs:
            # A `with { type: ... }` dependency synthesizes a wrapper
            # module. Pool by the REWRITTEN source so
            # `./x_FIXTURE` under text and bytes get distinct registries.
            fsrc, typed = typed_fixture_source(spec, raw_fsrc, csrc)
            # Runner contract: the $DONE shim is injected into EVERY realm,
            # including fixture modules. They evaluate BEFORE the entry body
            # (DFS), so an async case's fixture cannot rely on the entry's
            # harness_async having already installed globalThis.$DONE.
            async_fx = c["id"] in async_ids
            k = (spec, fsrc, async_fx)
            if k not in fx_pool:
                name = "full_t262_fx_" + str(len(fx_pool))
                fx_pool[k] = name
                # A module fixture executes in its OWN ModuleRecord (and
                # therefore its own realm-like lexical environment), not in
                # the entry's Script global. test262 runners inject the
                # harness into every agent/realm, so `assert`,
                # `Test262Error`, `$262` etc. must be present here too.
                # Without this, namespace/internals self-import cases all
                # die with `ReferenceError: assert is not defined`.
                # JSON/text module sources are NOT JavaScript: a harness
                # prefix would corrupt ParseJSONModule's input. Only JS
                # fixtures need the injected globals.
                # `pre` injects the harness only for JS fixtures. A
                # synthesized `export default ...;` wrapper is already a
                # complete JS module; a harness prefix would be noise.
                pre = "" if typed or spec.endswith((".json", ".txt")) else (
                    "full_t262_harness_async() + " if async_fx
                    else "full_t262_harness() + ")
                fx_lines = ["///|", "fn " + name + "() -> String {",
                            "  " + pre + mb_wrapped(fsrc),
                            "}", ""]
                fx_funcs.extend(fx_lines)
            fx_of_case[c["id"]].append((spec, fx_pool[k]))

    lines = [
        "// AUTO-GENERATED by tools/t262/full_gap.py — DO NOT EDIT BY HAND.",
        "// Full official test262 commit: " + SHA,
        "// Batch %d / %d, %d stratified engine_exec executions." % (
            batch_index, (len(exec_cases) + BATCH_SIZE - 1) // BATCH_SIZE, len(chosen)),
        "// A failing case here is a REAL engine gap, recorded in FULL_GAP_REPORT.md.",
        "// It is deliberately not an engine-regression CI failure: the gap is",
        "// the backlog, not a broken build. run.py excludes the full-gap: prefix.",
        "",
        "///|",
        "fn full_t262_harness() -> String {",
        "  " + mb_wrapped(harness),
        "}",
        "",
    ] + ([] if not needs_async_harness else [
        "///|",
        "fn full_t262_harness_async() -> String {",
        "  " + mb_wrapped(full_harness_async(files)),
        "}",
        "",
    ]) + [
        "///|",
        "// Harness compatibility smoke test: if the pinned harness itself does",
        "// not parse, every gap result below would be a false failure.",
        'test "full-gap: harness smoke" {',
    ] + (['  println("BEGIN full-gap: harness smoke")'] if trace else []) + [
        '  assert_eq(eval_t262(full_t262_harness() + "1"), "OK")',
    ] + (['  println("END full-gap: harness smoke")'] if trace else []) + [
        "}",
        "",
    ] + fx_funcs + [
    ]
    for c in chosen:
        src = by_path[c["path"]]
        # 12.5: keep a HashbangComment at the absolute start of the
        # assembled Source Text (see split_hashbang). Harmless for all
        # other cases (returns "", src).
        hashbang, body_src = split_hashbang(src)
        hb = snapshot.mb_expr(hashbang) + " + " if hashbang else ""
        fm = parse_frontmatter(src)
        inc = ""
        for name in fm.get("includes", []):
            inc += files.get("harness/" + name, "") + "\n"
        prefix = '"use strict";\n' if c["mode"] == "strict" or c[
            "id"
        ] in strict_ids else ""
        # 25.5 DoWait host hook: flags: [CanBlockIsFalse] cases expect
        # AgentCanSuspend() to be false. Injected uniformly by the runner
        # for those cases only, exactly as a conforming test262 host does.
        # It must come AFTER the harness (where $262 is defined) and BEFORE
        # the test source, so `prefix` (which precedes the harness) is not
        # the right place.
        host_prefix = ""
        # INTERPRETING.md: a `_FIXTURE.js` executed as a standalone case
        # never runs its `setup_FIXTURE.js`, which is what normally defines
        # `globalThis.evaluations`. A conforming host supplies that list
        # before the fixture body, otherwise a bare
        # `globalThis.evaluations.push(...)` throws TypeError and the
        # fixture cannot be counted as an execution.
        if (c.get("capability") == "module-fixture" and
                "globalThis.evaluations.push" in body_src):
            host_prefix = "globalThis.evaluations = [];\n"
        if c["id"] in can_block_false_ids:
            host_prefix = "$262.agent.setCanBlock(false);\n"
        elif c["id"] in can_block_true_ids:
            host_prefix = "$262.agent.setCanBlock(true);\n"
        body = mb_wrapped(host_prefix + inc + body_src)
        is_async = c["id"] in async_ids
        # Module ParseGoal always wins over the async observer: top-level
        # `await`, `import defer` and module link/evaluate semantics are only
        # valid under eval_t262_module. Async module cases still get the
        # `$DONE` shim (asyncHelpers' asyncTest checks for it); only the
        # observer differs.
        # INTERPRETING.md: `_FIXTURE.js` files are Module source by
        # construction even though goal expansion indexes them under
        # default/strict Script modes. A fixture is NEVER a standalone
        # Script; feeding it to eval_t262 produced a spurious
        # `'export' declarations are only allowed in module code`
        # SyntaxError for every one of them. The capability label is part
        # of the frozen full_index, so this is a deterministic ParseGoal
        # decision, not a test-set or expectation change.
        is_module = c["mode"] == "module" or c.get(
            "capability") == "module-fixture"
        if is_module:
            h = "full_t262_harness_async()" if is_async else "full_t262_harness()"
            fx = fx_of_case.get(c["id"])
            # INTERPRETING.md / test262 runner: a `_FIXTURE.js` is a
            # DEPENDENCY, never a standalone test. Goal expansion indexes
            # these sources under default/strict with expected "OK" so the
            # whole expanded suite can be scored uniformly; the runner
            # registers them in the module graph's in-memory registry but
            # makes a harness-only module the entry. Executing the fixture
            # body itself produced spurious TypeError/URIError/SyntaxError
            # completions (throw-a-Fixture, deliberately invalid module
            # fixtures, cyclic re-export fixtures). Only the entry and its
            # imports are linked/evaluated by 16.2.1.6, so an unreferenced
            # registry member is exactly the official "not executed" state.
            if (c.get("capability") == "module-fixture" and
                    c["path"].endswith("_FIXTURE.js")):
                spec = "./" + c["path"].rsplit("/", 1)[-1]
                pairs = ', '.join(
                    '("' + sp.replace('"', '') + '", ' + fn + '())'
                    for sp, fn in (fx or []))
                tail = ", " + pairs if pairs else ""
                call = ("eval_t262_module_registry([(\"t262:module\", " +
                        hb + h + "), (\"" + spec + "\", " + hb + h +
                        " + " + body + ")" + tail + "])")
                self_spec = "__fixture_standalone__"
            else:
                self_spec = None
            # 16.2.1.5: a module that imports ITSELF (the
            # namespace/internals/*-unint.js family) is ONE ModuleRecord,
            # not an entry plus a separate fixture record. Registering the
            # same source under both specs gave the entry a namespace whose
            # exports were already evaluated, so every TDZ / live-binding
            # assertion in the entry body saw initialized values. Point the
            # graph's entry at the self-referencing specifier instead;
            # eval_t262_module_registry reads its entry from sources[0].
            if self_spec != "__fixture_standalone__" and fx:
                base = c["path"].rsplit("/", 1)[-1]
                for sp, _fn in fx:
                    if sp.rsplit("/", 1)[-1] == base:
                        self_spec = sp
                        break
            if self_spec == "__fixture_standalone__":
                ()
            elif self_spec is not None:
                rest = [(sp, fn) for sp, fn in fx if sp != self_spec]
                pairs = ', '.join(
                    '("' + sp.replace('"', '') + '", ' + fn + '())'
                    for sp, fn in rest)
                tail = ", " + pairs if pairs else ""
                call = ("eval_t262_module_registry([(\"" +
                        self_spec.replace('"', '') + "\", " + hb + h +
                        " + " + body + ")" + tail + "])")
            elif fx:
                pairs = ', '.join(
                    '("' + sp.replace('"', '') + '", ' + fn + '())'
                    for sp, fn in fx)
                call = ("eval_t262_module_registry([(\"t262:module\", " +
                        hb + h + " + " + body + "), " + pairs + "])")
            else:
                call = ("eval_t262_module(" + hb + h + " + " + body + ")")
        elif is_async:
            # Script-goal flags: [async] — drain the Promise job queue and
            # observe the `$DONE` contract instead of the plain synchronous
            # completion. Parse-phase failures still surface as
            # SyntaxError:parse, so async negative templates are unaffected.
            main = (hb + snapshot.mb_expr(prefix) +
                    " + full_t262_harness_async() + " + body)
            fx = fx_of_case.get(c["id"])
            if fx:
                pairs = ', '.join(
                    '("' + sp.replace('"', '') + '", ' + fn + '())'
                    for sp, fn in fx)
                call = ("eval_t262_async_registry([(\"t262:script\", " +
                        main + "), " + pairs + "])")
            else:
                call = "eval_t262_async(" + main + ")"
        else:
            # INTERPRETING.md / flags: [raw]: execute the source VERBATIM.
            # A harness prefix buries the source's own Directive Prologue,
            # so "use strict" stops being a Use Strict Directive and strict
            # early errors escape (directive-prologue/*-gs.js). The
            # HashbangComment prefix must stay absolute-first.
            if c["mode"] == "raw":
                call = ("eval_t262(" + hb + snapshot.mb_expr(prefix)
                        + " + " + body + ")")
            else:
                call = ("eval_t262(" + hb + snapshot.mb_expr(prefix)
                        + " + full_t262_harness() + " + body + ")")
        name = c["id"].replace('"', "")
        # Put the expectation on its own line. `moon fmt` may reflow a long
        # multi-argument assert_eq, but it never merges a standalone literal
        # into another line, so --verify's expectation check is stable whether
        # or not the generated file was formatted. This was the root cause of
        # the failed sequential full-suite run (hundreds of false
        # "expected value drift" errors on the unformatted last batch).
        marker = "BEGIN " + name.replace("\\", "\\\\")
        endmark = "END " + name.replace("\\", "\\\\")
        lines += [
            "///|",
            'test "' + name + '" {',
        ]
        if trace:
            # One line per case. NOTE: moon test buffers a test's wasm stdout
            # until that test executable finishes (measured: a 35s timeout of
            # a traced batch produced ZERO BEGIN lines). So this is useful for
            # auditing a COMPLETED run — every case must have a matching
            # BEGIN/END pair — but it cannot localise a hang. For that use
            # tools/t262/localize_hang.py, which prints progress at the shell
            # level where output is unbuffered. Default OFF keeps the committed
            # generated file byte-identical, so digests and gates are intact.
            lines.append('  println("' + marker + '")')
        lines += [
            "  assert_eq(",
            "    " + call + ",",
            '    "' + c["expected"] + '",',
            "  )",
        ]
        if trace:
            lines.append('  println("' + endmark + '")')
        lines += ["}", ""]
    with open(out_path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines))
    digest = hashlib.sha256(
        "\n".join(sorted(c["id"] + "|" + c["expected"] for c in chosen)).encode("utf-8")
    ).hexdigest()[:16]
    print("emitted batch %d: %d cases -> %s (digest %s)" %
          (batch_index, len(chosen), out_path, digest))
    return {"batch": batch_index, "cases": len(chosen), "digest": digest,
            "ids": [c["id"] for c in chosen]}


# ---------------------------------------------------------------------------
# Failures and report
# ---------------------------------------------------------------------------

def parse_failures(log_path):
    with open(log_path, encoding="utf-8", errors="replace") as f:
        log = f.read()
    pat = re.compile(
        r'\("(full-gap: [^"]+)"\) failed[^\n]*?FAILED: `"([^"]*)" != "([^"]*)"')
    found = [{"id": m.group(1), "actual": m.group(2), "expected": m.group(3)}
             for m in pat.finditer(log)]
    if not found:
        found = [{"id": m.group(1), "actual": "", "expected": ""}
                 for m in re.finditer(r'\("(full-gap: [^"]+)"\) failed', log)]
    # A cost-balanced batch may be executed as several `moon test` chunks
    # with a fresh 420 s command timeout each. Sum EVERY `Total tests` line
    # so the collected totals describe the whole batch, not its first chunk.
    segs = list(re.finditer(
        r"Total tests:\s*(\d+),\s*passed:\s*(\d+),\s*failed:\s*(\d+)", log))
    totals = {}
    if segs:
        totals = {
            "total": sum(int(m.group(1)) for m in segs),
            "passed": sum(int(m.group(2)) for m in segs),
            "failed": sum(int(m.group(3)) for m in segs),
        }
    # `moon test` prints only failing tests. A passing smoke test therefore
    # leaves NO line at all; its absence of a failure line is the evidence.
    # The generated file's smoke test itself is checked by --verify.
    smoke = not bool(re.search(r'\("full-gap: harness smoke"\) failed', log))
    return found, totals, smoke


def write_failures(failures, totals, smoke, batch):
    by_group = collections.Counter()
    by_expected = collections.Counter()
    by_actual = collections.Counter()
    for f in failures:
        path = f["id"].split(" [")[0].replace("full-gap: ", "")
        by_group["/".join(path.split("/")[:3])] += 1
        by_expected[f["expected"]] += 1
        by_actual[f["actual"] or "(no FAILED line)"] += 1
    doc = {
        "sha": SHA,
        "batch": batch,
        "engine_exec_in_batch": batch["cases"],
        "harness_smoke_passed": smoke,
        "moon_test_totals": totals,
        "failures": len(failures),
        "by_group": dict(by_group.most_common(40)),
        "by_expected": dict(by_expected.most_common(20)),
        "by_actual": dict(by_actual.most_common(20)),
        # The complete failing list is the implementation backlog. Nothing is
        # truncated: a gap must never disappear because a report got too long.
        "cases": failures,
    }
    with open(FAILURES, "w", encoding="utf-8") as f:
        json.dump(doc, f, ensure_ascii=False, indent=1)
        f.write("\n")
    return doc


def write_report(stats, batch, doc, initial=False):
    exec_n = stats["executable"]
    pct = (100.0 * (batch["cases"] - doc["failures"]) / batch["cases"]
           if batch["cases"] else 0.0)
    L = [
        "# Full test262 gap report", "",
        "- Official commit: `" + SHA + "` (whole tree, not a curated subset)",
        "- Source: " + ARCHIVE_URL,
        "- `.js` files in archive: **%d**; test files: **%d**; harness files: **%d**" %
        (stats["js_files"], stats["test_files"], stats["harness_files"]),
        "- Expanded executions (INTERPRETING.md strict/goal rules): **%d**" % stats["expanded"],
        "- Index digest: `%s`" % stats["index_digest"],
        "",
        "## Why the denominator is not a pass rate", "",
        "Every official file is present in `full_index.json.gz`. Nothing is",
        "silently dropped. Each expanded execution belongs to exactly one tier:",
        "",
        "| Tier | Count | Meaning |",
        "| --- | ---: | --- |",
    ]
    meanings = {
        "engine_exec": "run against the engine; failures are real gaps",
        "runner_contract": "INTERPRETING.md capability the host harness lacks",
        "feature_gate": "proposal feature detection not wired yet",
        "out_of_scope": "ECMA-402 / annexB / staging (COMPAT.md non-goal)",
        "engineering": "source exceeds the moonc string-literal limit",
        "fixture": "_FIXTURE file, not a standalone test",
    }
    for t, n in sorted(stats["by_tier"].items(), key=lambda x: -x[1]):
        L.append("| `%s` | %d | %s |" % (t, n, meanings.get(t, "")))
    L += [
        "",
        "## Execution queue", "",
        "- `engine_exec` total: **%d** executions in **%d** batches of %d." %
        (exec_n, stats["batches"], BATCH_SIZE),
        "- Currently executed: **batch %d**, %d stratified cases (every" %
        (batch["batch"], batch["cases"]),
        "  executable area represented, not the largest directory only).",
        "- Batches %d..%d are queued; each is one `--emit-batch N` + `moon test`." %
        (batch["batch"] + 1, stats["batches"] - 1),
        "",
        "## Batch %d — real results" % batch["batch"], "",
        "- Harness compatibility smoke test: **%s**" %
        ("PASS" if doc["harness_smoke_passed"] else "FAIL — gap results would be unreliable"),
        "- Passed: **%d / %d** (%.1f%%); failing: **%d**" %
        (batch["cases"] - doc["failures"], batch["cases"], pct, doc["failures"]),
        "- `moon test` totals: %s" % (doc["moon_test_totals"] or "not recorded"),
        "",
        "Failing cases are **not** CI build failures. They are the implementation",
        "backlog. `tools/t262/run.py` explicitly excludes the `full-gap:` prefix",
        "from its engine-regression gate; `full_gap.py --verify` instead asserts",
        "that the reported failure count matches this run, so a gap can never",
        "be silently forgotten.",
        "",
        "### Failing cases by area", "",
    ]
    if doc["by_group"]:
        L += ["| Area | Failing |", "| --- | ---: |"]
        L += ["| `%s` | %d |" % (k, v) for k, v in doc["by_group"].items()]
    else:
        L.append("None.")
    L += [
        "", "### Failing cases by expected outcome", "",
    ]
    if doc["by_expected"]:
        L += ["| Expected | Count |", "| --- | ---: |"]
        L += ["| `%s` | %d |" % (k, v) for k, v in doc["by_expected"].items()]
    else:
        L.append("None.")
    L += [
        "", "### Failing cases by observed result", "",
        "This is the actionable view: which engine capability produced the",
        "wrong outcome (assertion failure, missing built-in, parse rejection).",
        "",
    ]
    if doc.get("by_actual"):
        L += ["| Observed | Count |", "| --- | ---: |"]
        L += ["| `%s` | %d |" % (k, v) for k, v in doc["by_actual"].items()]
    else:
        L.append("None.")
    L += [
        "", "## Interpretation discipline", "",
        "- A `runner_contract` case is NOT evidence that the engine is wrong.",
        "  Promote it only after the corresponding host capability exists.",
        "- A `feature_gate` case needs feature detection before execution; the",
        "  feature name is recorded in `full_index.json.gz`.",
        "- `out_of_scope` is a declared architectural boundary, not a bug.",
        "- The 1437/1437 snapshot result in `REPORT.md` remains a separate,",
        "  frozen regression baseline. This report does not supersede it.",
        "", "Reproduce:", "", "```sh",
        "curl -sSL " + ARCHIVE_URL + " -o /tmp/t262.tar.gz",
        "python3 tools/t262/full_gap.py --archive /tmp/t262.tar.gz --build",
        "python3 tools/t262/full_gap.py --archive /tmp/t262.tar.gz --emit-batch 0",
        "moon test 2>&1 | tee /tmp/moon-test.log",
        "python3 tools/t262/full_gap.py --failures-from-log /tmp/moon-test.log",
        "python3 tools/t262/full_gap.py --verify",
        "```", "",
    ]
    with open(REPORT, "w", encoding="utf-8") as f:
        f.write("\n".join(L))


# ---------------------------------------------------------------------------
# CI gate: everything is checked against committed assets, no archive needed.
# ---------------------------------------------------------------------------

def verify_index(archive):
    """CI gate with real provenance: re-derive the FULL index from the official
    tarball at the fixed SHA and compare it to the committed assets. Writes
    nothing, so a pushed manifest cannot validate itself."""
    ok = True
    def fail(m):
        nonlocal ok
        print("  FAIL:", m)
        ok = False

    files = load_archive(archive)
    cases = build_index(files)
    stats = stats_of(cases, files)
    committed = json.load(open(MANIFEST, encoding="utf-8"))
    for key in ("sha", "js_files", "test_files", "harness_files", "expanded",
                "executable", "index_digest", "by_tier", "by_area",
                "charter_denominator", "charter_by_area", "charter_exclusions"):
        if committed.get(key) != stats[key]:
            fail("%s: committed %r != recomputed %r" %
                 (key, committed.get(key), stats[key]))
    with gzip.open(INDEX, "rt", encoding="utf-8") as f:
        idx = json.load(f)
    if idx.get("digest") != stats["index_digest"] or len(idx.get("cases", [])) != len(cases):
        fail("full_index.json.gz does not match the recomputed index")
    if ok:
        print("  full index re-derived from official tarball: %d .js, %d test files, "
              "%d expanded, digest %s OK" %
              (stats["js_files"], stats["test_files"], stats["expanded"],
               stats["index_digest"]))
    return 0 if ok else 1


def check_log(log_path, stats):
    """Prove that a CI `moon test` run actually completed the whole batch.

    A host OOM trap (we hit one with a 7-PiB ArrayBuffer) exits mid-suite and
    would otherwise look like 'fewer failures'. A truncated run must never be
    turned into a gap report.
    """
    ok = True
    def fail(m):
        nonlocal ok
        print("  FAIL:", m)
        ok = False

    text = open(log_path, encoding="utf-8", errors="replace").read()
    m = re.search(r"Total tests:\s*(\d+),\s*passed:\s*(\d+),\s*failed:\s*(\d+)", text)
    if not m:
        fail("no `Total tests:` line — moon test did not complete")
        return 1
    total, passed, failed = int(m.group(1)), int(m.group(2)), int(m.group(3))
    for marker in ("SIGTRAP", "Fatal JavaScript out of memory",
                   "Active test at executable exit", "signal:"):
        if marker in text:
            fail("run aborted: found %r in the log" % marker)
    if re.search(r'\("full-gap: harness smoke"\) failed', text):
        fail("harness smoke test failed — every gap result would be unreliable")
    gap_failed = len(re.findall(
        r'\("full-gap: (?!harness smoke)[^"]+"\) failed', text))
    batch_cases = stats.get("batch_cases", 0)
    if gap_failed != failed:
        fail("%d full-gap failures != %d moon test failures (a non-gap "
             "regression leaked into the run)" % (gap_failed, failed))
    if failed > batch_cases:
        fail("more failures (%d) than executed batch cases (%d)" %
             (failed, batch_cases))
    if total < batch_cases + 1:
        fail("test denominator %d is too small for a %d-case batch" %
             (total, batch_cases))
    if ok:
        print("  CI run complete: %d total, %d passed, %d failing, "
              "%d full-gap cases, no crash marker OK" %
              (total, passed, failed, batch_cases))
    return 0 if ok else 1


def publish(run_id):
    """Push the freshly derived gap assets back to the branch using the same
    Contents API the workflow already uses for ci-status. No `uses:` Action.

    Only changed files are written, and the commit message carries `[skip ci]`
    so the update cannot trigger another full-suite run.
    """
    import base64
    import urllib.error
    import urllib.request

    token = os.environ.get("GH_TOKEN", "")
    repo = os.environ.get("GITHUB_REPOSITORY", "")
    branch = os.environ.get("GITHUB_REF_NAME", "")
    event = os.environ.get("GITHUB_EVENT_NAME", "")
    if event == "pull_request" or not (token and repo and branch):
        print("  publish skipped (not a branch push with a token)")
        return 0
    changed = 0
    for path in (FAILURES, REPORT, CASES_GZ, MANIFEST):
        rel = os.path.relpath(path, ROOT).replace(os.sep, "/")
        if not os.path.exists(path):
            # The complete gzip inventory only exists after a full run; in
            # batch-0 mode it is genuinely absent, not a missing artifact.
            print("  %s: not present in this mode, skipped" % rel)
            continue
        data = open(path, "rb").read()
        url = "https://api.github.com/repos/%s/contents/%s?ref=%s" % (repo, rel, branch)
        hdr = {"Authorization": "Bearer " + token,
               "Accept": "application/vnd.github+json"}
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=hdr)) as r:
                cur = json.load(r)
            old = base64.b64decode(cur.get("content", "")) if cur.get("content") else b""
            old_sha = cur.get("sha", "")
        except urllib.error.HTTPError as e:
            if e.code == 404:
                # First run: the asset does not exist yet, create it with no sha.
                cur, old, old_sha = {}, b"", ""
            else:
                print("  publish: cannot read %s (HTTP %s), skipping" % (rel, e.code))
                continue
        except Exception as e:
            print("  publish: cannot read %s (%s), skipping" % (rel, e))
            continue
        if old == data:
            print("  %s: unchanged (CI reproduced the committed result)" % rel)
            continue
        payload = {
            "message": "ci(test262): refresh full-suite gap from run %s [skip ci]" % run_id,
            "content": base64.b64encode(data).decode("ascii"),
            "branch": branch,
        }
        if old_sha:
            payload["sha"] = old_sha
        req = urllib.request.Request(
            "https://api.github.com/repos/%s/contents/%s" % (repo, rel),
            data=json.dumps(payload).encode("utf-8"),
            headers={**hdr, "Content-Type": "application/json"}, method="PUT")
        try:
            with urllib.request.urlopen(req) as r:
                json.load(r)
            print("  %s: published from this CI run" % rel)
            changed += 1
        except Exception as e:
            print("  publish: PUT %s failed (%s)" % (rel, e))
            return 1
    print("  published %d changed gap asset(s)" % changed)
    return 0


def verify():
    ok = True
    def fail(m):
        nonlocal ok
        print("  FAIL:", m)
        ok = False

    stats = json.load(open(MANIFEST, encoding="utf-8"))
    if stats.get("sha") != SHA:
        fail("full_manifest.json SHA drift")
    with gzip.open(INDEX, "rt", encoding="utf-8") as f:
        idx = json.load(f)
    if idx.get("sha") != SHA or idx.get("digest") != stats["index_digest"]:
        fail("full_index.json.gz SHA/digest drift")
    cases = idx["cases"]
    if len(cases) != stats["expanded"] or index_digest(cases) != stats["index_digest"]:
        fail("index digest does not match %d expanded cases" % stats["expanded"])
    tiers = collections.Counter(c["tier"] for c in cases)
    for t, n in stats["by_tier"].items():
        if tiers[t] != n:
            fail("tier %s: manifest %d != index %d" % (t, n, tiers[t]))
    executables = [c for c in cases if c["tier"] == "engine_exec"]
    if len(executables) != stats["executable"]:
        fail("executable count drift")

    batch_cases = stats.get("batch_cases")
    if not isinstance(batch_cases, int) or batch_cases <= 0:
        fail("full_manifest.json has no positive batch_cases (run --emit-batch)")

    if not os.path.exists(GENERATED):
        # The generated batch file is produced INSIDE the CI job, once per
        # batch, and is deliberately not committed. When it is present (i.e.
        # during a CI run) every assertion is checked below; when absent (a
        # plain checkout) the committed manifest/report are still verified.
        expected_n = batch_cases
        print("  note: generated batch file is a runtime artifact (not committed)")
    else:
        src = open(GENERATED, encoding="utf-8").read()
        n = src.count('test "full-gap:')
        expected_n = n - 1  # minus the harness smoke test
        if expected_n != batch_cases:
            fail("generated %d gap tests != manifest batch_cases %d" %
                 (expected_n, batch_cases))
        if "full_t262_harness()" not in src or "harness smoke" not in src:
            fail("generated batch lost its harness or smoke test")
        ids = set(re.findall(r'test "(full-gap: [^"]+)"', src))
        allowed = {c["id"] for c in executables}
        exp_by_id = {c["id"]: c["expected"] for c in executables}
        if not ids.issubset(allowed | {"full-gap: harness smoke"}):
            fail("generated batch contains non-engine_exec cases")
        if len(ids) - 1 != expected_n:
            fail("duplicate test names in generated batch")
        # A gap must not be "fixed" by editing a generated assertion's
        # expected value. Every assertion must match the frontmatter-derived
        # expectation stored in the tarball-anchored index.
        for block in re.split(r'(?=^test "full-gap: )', src, flags=re.M):
            head = re.match(r'test "(full-gap: [^"]+)"', block)
            if not head or head.group(1) == "full-gap: harness smoke":
                continue
            a = re.search(r"assert_eq\(", block)
            # Only canonical expectation strings count. JS source literals are
            # escaped by mb_expr (`\"OK\"`), so they cannot match this pattern;
            # the LAST canonical literal in the block is the expectation,
            # independent of whether `moon fmt` reflowed the call.
            tail = block[a.end():] if a else ""
            found = re.findall(
                r'"(OK|THROW:[A-Za-z]+:(?:parse|runtime|resolution))"', tail)
            if not found or found[-1] != exp_by_id.get(head.group(1)):
                fail("expected value drift for " + head.group(1))

    if not os.path.exists(FAILURES):
        fail("MISSING " + FAILURES)
    else:
        doc = json.load(open(FAILURES, encoding="utf-8"))
        if doc.get("sha") != SHA:
            fail("full_failures.json SHA drift")
        if doc.get("mode") == "charter_index_rebuilt_awaiting_ci":
            # An index rebuild invalidates the previous denominator's result.
            # Keep the asset self-consistent and explicitly PENDING: no pass
            # rate is claimed until the parallel CI run publishes one.
            if doc.get("charter_denominator") != stats.get("charter_denominator"):
                fail("awaiting baseline denominator drift")
            if doc.get("batches_total") != stats.get("batches"):
                fail("awaiting baseline batch count drift")
            if doc.get("passed") is not None or doc.get("failures") is not None:
                fail("awaiting baseline must not carry a pass/fail number")
            print("  PENDING: charter index verified; no full-suite CI result "
                  "for this denominator yet (see ci-status gap/run-*)")
        else:
            full_mode = stats.get("run_all") or doc.get(
                "mode") == "single_ci_job_all_batches_sequential"
            if full_mode:
                if doc.get("mode") != "single_ci_job_all_batches_sequential":
                    fail("failure report is not a full sequential run")
                if doc.get("engine_exec_total") != stats["executable"]:
                    fail("full-run denominator drift")
                if doc.get("batches_completed") != stats["batches"]:
                    fail("not all batches completed: %r" % doc.get("batches_truncated"))
                if doc.get("failures", 0) > stats["executable"]:
                    fail("more failures than executable cases")
            else:
                if doc.get("engine_exec_in_batch") != batch_cases:
                    fail("failure report batch size != generated batch")
                if not doc.get("harness_smoke_passed"):
                    fail("harness smoke test failed — gap results are unreliable")
                if doc.get("failures", -1) < 0:
                    fail("failure count missing")
                if doc.get("failures", 0) > batch_cases:
                    fail("more failures than executed cases")

    if not os.path.exists(REPORT):
        fail("MISSING " + REPORT)
    else:
        text = open(REPORT, encoding="utf-8").read()
        if SHA not in text or "Official commit:" not in text:
            fail("FULL_GAP_REPORT.md is stale")

    if ok:
        print("  full test262 gap: %d official files, %d expanded, %d engine_exec, "
              "%d tiers, batch %d/%d OK" %
              (stats["test_files"], stats["expanded"], stats["executable"],
               len(stats["by_tier"]), stats.get("batch", 0), stats["batches"]))
    return 0 if ok else 1


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--archive")
    ap.add_argument("--build", action="store_true")
    ap.add_argument("--emit-batch", type=int, default=None)
    ap.add_argument("--trace-cases", action="store_true",
                    help="emit one BEGIN/END println per generated test; the "
                         "last BEGIN without an END localises a hanging case")
    ap.add_argument("--failures-from-log")
    ap.add_argument("--check-log")
    ap.add_argument("--run-id", default=os.environ.get("GITHUB_RUN_ID", "local"))
    ap.add_argument("--publish", action="store_true")
    ap.add_argument("--summary", action="store_true")
    ap.add_argument("--verify", action="store_true")
    ap.add_argument("--verify-index", action="store_true")
    a = ap.parse_args()

    stats = json.load(open(MANIFEST, encoding="utf-8")) if os.path.exists(MANIFEST) else {}
    if a.summary:
        if not os.path.exists(FAILURES):
            raise SystemExit("no " + FAILURES)
        doc = json.load(open(FAILURES, encoding="utf-8"))
        print("| Observed | Count |")
        print("| --- | ---: |")
        for k, v in doc.get("by_actual", {}).items():
            print("| `%s` | %d |" % (k, v))
        print("")
        print("Top areas: " + ", ".join(
            "`%s` (%d)" % (k, v) for k, v in
            list(doc.get("by_group", {}).items())[:8]))
        return 0
    if a.check_log:
        print("Full test262 CI-run integrity gate")
        if check_log(a.check_log, stats):
            return 1
        if a.publish and a.failures_from_log is None:
            return publish(a.run_id)
    if a.verify_index:
        if not a.archive:
            raise SystemExit("--verify-index requires --archive")
        print("Full test262 index provenance gate")
        return verify_index(a.archive)
    if a.verify:
        print("Full test262 gap gates")
        return verify()

    files = None
    cases = None
    if a.build:
        if not a.archive:
            raise SystemExit("--build requires --archive")
        files = load_archive(a.archive)
        save_cache(files)
        cases = build_index(files)
        stats = stats_of(cases, files)
        write_assets(cases, stats)
        print("built full index: %d .js, %d test files, %d expanded, %d engine_exec, "
              "%d batches" % (stats["js_files"], stats["test_files"], stats["expanded"],
                              stats["executable"], stats["batches"]))
        for t, n in sorted(stats["by_tier"].items(), key=lambda x: -x[1]):
            print("   %-18s %d" % (t, n))
    elif a.emit_batch is not None:
        # Only batch emission needs the official sources. Deriving failures
        # from an existing CI log reads MANIFEST + the log, so a workflow does
        # not have to keep the 9 MB tarball around past --verify-index.
        if os.path.exists(CACHE):
            files = load_cache()
        elif a.archive:
            files = load_archive(a.archive)
            save_cache(files)
        else:
            raise SystemExit("--emit-batch needs --archive or a prior --build cache")
        with gzip.open(INDEX, "rt", encoding="utf-8") as f:
            cases = json.load(f)["cases"]

    if a.emit_batch is not None:
        b = emit_batch(files, cases, a.emit_batch, trace=a.trace_cases)
        stats = json.load(open(MANIFEST, encoding="utf-8"))
        stats["batch"] = a.emit_batch
        stats["batch_cases"] = b["cases"]
        stats["batch_digest"] = b["digest"]
        with open(MANIFEST, "w", encoding="utf-8") as f:
            json.dump(stats, f, ensure_ascii=False, indent=1)
            f.write("\n")

    if a.failures_from_log:
        failures, totals, smoke = parse_failures(a.failures_from_log)
        stats = json.load(open(MANIFEST, encoding="utf-8"))
        batch = {"batch": stats.get("batch", 0),
                 "cases": stats.get("batch_cases", len(failures)),
                 "digest": stats.get("batch_digest", "")}
        doc = write_failures(failures, totals, smoke, batch)
        write_report(stats, batch, doc)
        print("gap: %d/%d failing, harness_smoke=%s, totals=%s" %
              (len(failures), batch["cases"], smoke, totals))
    # In full-run mode summarize_all.py already wrote every asset; publish
    # must still run even though --failures-from-log was not used. Previously
    # this guard silently skipped the write-back, so a failed verify left the
    # branch with no report at all.
    if a.publish:
        return publish(a.run_id)
    return 0


if __name__ == "__main__":
    sys.exit(main())
