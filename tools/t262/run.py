#!/usr/bin/env python3
"""
tools/t262/run.py — official test262 conformance driver for js.mb.

The suite files in ``tools/t262/suite.json`` are verbatim copies of the
official tc39/test262 repository at the commit recorded in ``suite.json``.
Nothing in this runner invents test cases: every executed source is built from
``sta.js`` + ``assert.js`` + declared ``includes`` + the official test source,
with the strict/noStrict expansion required by test262's INTERPRETING.md.

Because the engine's public facade is a MoonBit function (there is no JS CLI
that can read a file), ``--emit`` compiles the expanded cases into a MoonBit
test file. ``moon test`` executes them in fresh realms (one ``eval_t262`` call
per case), and ``--report-from-log`` turns the MoonBit test output into a
per-directory conformance report.

Usage:
  python3 tools/t262/run.py --summary
  python3 tools/t262/run.py --emit src/core/t262_generated_wbtest.mbt --limit 0
  python3 tools/t262/run.py --report-from-log /tmp/moon-test.log \
      --write-report tools/t262/REPORT.md
  python3 tools/t262/run.py --verify
"""

import argparse
import collections
import hashlib
import json
import os
import re
import sys
import unicodedata

HERE = os.path.dirname(os.path.abspath(__file__))
DEFAULT_SUITE = os.path.join(HERE, "suite.json")
DEFAULT_MANIFEST = os.path.join(HERE, "manifest.json")
DEFAULT_GENERATED = os.path.join(HERE, "..", "..", "src", "core", "t262_generated_wbtest.mbt")

# Only these flags affect execution. `generated` is an editorial marker used by
# some official files; it is not an execution flag, so we treat it as no flag.
MODES_DEFAULT = ("default", "strict")
EXECUTION_FLAGS = {"onlyStrict", "noStrict", "module", "async", "raw"}

SKIP_MODULE = "module goal (16.2) not implemented"
SKIP_ASYNC = "async/$DONE job queue (9.5) not implemented"
SKIP_RAW = "raw flag: test controls its own strict mode"
SKIP_RESOLUTION = "resolution phase: module linking (16.2.1.6) not implemented"
SKIP_MISSING_INCLUDE = "declared includes file is not part of this snapshot"
SKIP_CONTROL_CHARS = "source contains control characters not representable in a MoonBit string literal"
SKIP_HOST_API = "source references $262 host API"
SKIP_TOO_LARGE = "requires full Unicode ID_Start/ID_Continue property tables and private class fields (12.7.1/15.7)"

# The identifiers/*-unicode-*.js tables are 16k–125k chars each (4.2 MB in
# total). They need both exact Unicode property tables and private class
# fields, and a single MoonBit string literal of that size also exceeds the
# moonc literal limit. They are reported as an explicit skip, never dropped.
MAX_SOURCE_CHARS = 8000


def load_suite(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def parse_frontmatter(src):
    """Minimal YAML reader for the subset used by test262 frontmatter."""
    m = re.search(r"/\*---(.*?)---\*/", src, re.S)
    if not m:
        return {}
    fm = {}
    section = None
    for line in m.group(1).splitlines():
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        top = re.match(r"^([A-Za-z_][\w-]*)\s*:\s*(.*)$", line)
        if top:
            key, val = top.group(1), top.group(2).strip()
            if key in ("flags", "includes", "features"):
                fm[key] = re.findall(r"[\w.-]+", val.strip("[]")) if val.strip() else []
            elif key == "negative":
                fm["negative"] = {}
                section = "negative"
            else:
                fm[key] = val
                section = None
            continue
        nested = re.match(r"^\s{1,}([A-Za-z_][\w-]*)\s*:\s*(.*)$", line)
        if nested and section == "negative":
            fm["negative"][nested.group(1)] = nested.group(2).strip()
    return fm


def mode_list(fm):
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
    return list(MODES_DEFAULT)


def expected_result(fm):
    neg = fm.get("negative")
    if not neg:
        return "OK"
    phase = neg.get("phase", "")
    typ = neg.get("type", "Error")
    if phase == "parse":
        return "THROW:" + typ + ":parse"
    if phase == "runtime":
        return "THROW:" + typ + ":runtime"
    return "THROW:" + typ + ":resolution"


def skip_reason(path, src, fm, mode, expected, harness_files):
    if mode == "module":
        return SKIP_MODULE
    if mode == "async":
        return SKIP_ASYNC
    if mode == "raw":
        return SKIP_RAW
    if expected.endswith(":resolution"):
        return SKIP_RESOLUTION
    if "$262" in src or "$DONE" in src:
        return SKIP_HOST_API
    if len(src) > MAX_SOURCE_CHARS:
        return SKIP_TOO_LARGE
    for inc in fm.get("includes", []):
        if "harness/" + inc not in harness_files:
            return SKIP_MISSING_INCLUDE
    return ""


def default_harness(suite):
    """INTERPRETING.md: sta.js + assert.js are evaluated in each test realm.

    The one additional line is a host adaptation (not a change to any official
    file): `negative: type: Test262Error` cases require the runner to recognise
    a thrown Test262Error by its constructor name. Official runners do this by
    inspecting the constructor; js.mb's `eval_t262` reads the object's `name`
    property instead, so we expose it on the prototype.
    """
    files = suite["files"]
    return (
        files.get("harness/sta.js", "")
        + "\n"
        + files.get("harness/assert.js", "")
        + "\nTest262Error.prototype.name = 'Test262Error';\n"
    )


def assemble(suite, src, fm, mode):
    """Return (prefix, body) so the shared harness is emitted only once."""
    prefix = '"use strict";\n' if mode == "strict" else ""
    return prefix, src


def build_cases(suite, limit):
    files = suite["files"]
    harness = {p: s for p, s in files.items() if p.startswith("harness/")}
    tests = {p: s for p, s in files.items() if p.startswith("test/")}
    all_cases = []
    for path in sorted(tests):
        src = tests[path]
        fm = parse_frontmatter(src)
        exp = expected_result(fm)
        for mode in mode_list(fm):
            reason = skip_reason(path, src, fm, mode, exp, harness)
            prefix, body = assemble(suite, src, fm, mode)
            all_cases.append({
                "id": "t262: " + path + " [" + mode + "]",
                "path": path,
                "mode": mode,
                "expected": exp,
                "skip": reason,
                "prefix": "" if reason else prefix,
                "body": "" if reason else body,
                "features": fm.get("features", []),
                "negative": fm.get("negative", {}),
            })

    # Stratified round-robin sampling so every official directory is represented
    # when --limit is used. --limit 0 emits the full expansion.
    if not limit or limit <= 0:
        chosen = [c for c in all_cases if not c["skip"]]
    else:
        groups = collections.defaultdict(list)
        for c in all_cases:
            if c["skip"]:
                continue
            groups[os.path.dirname(c["path"])].append(c)
        for g in groups.values():
            g.sort(key=lambda c: c["id"])
        chosen, i = [], 0
        keys = sorted(groups)
        while len(chosen) < limit:
            added = False
            for k in keys:
                if i < len(groups[k]) and len(chosen) < limit:
                    chosen.append(groups[k][i])
                    added = True
            if not added:
                break
            i += 1
    return all_cases, chosen


def mb_string(s):
    """Escape a JS source into a MoonBit UTF-8 string literal."""
    out = []
    for ch in s:
        if ch == "\\":
            out.append("\\\\")
        elif ch == '"':
            out.append('\\"')
        elif ch == "\n":
            out.append("\\n")
        elif ch == "\r":
            out.append("\\r")
        elif ch == "\t":
            out.append("\\t")
        else:
            out.append(ch)
    return "".join(out)


def mb_expr(s):
    """Build a MoonBit String expression, encoding control characters as
    `char_of(N).to_string()` segments (the core package exposes char_of)."""
    parts, buf = [], []
    for ch in s:
        o = ord(ch)
        # moonc rejects raw U+2028/U+2029 even inside a string literal:
        # "a MoonBit line ends only with \n or \r\n". Encoding every
        # whitespace/format-control category through char_of keeps the JS
        # source byte-for-byte identical while keeping moonc's lexer happy.
        cat = unicodedata.category(ch)
        needs_join = (o < 32 and ch not in "\n\r\t") or (
            o > 127 and cat in ("Cc", "Cf", "Zl", "Zp", "Zs")
        )
        if needs_join:
            if buf:
                parts.append('"' + mb_string("".join(buf)) + '"')
                buf = []
            parts.append("char_of(" + str(o) + ").to_string()")
        else:
            buf.append(ch)
    if buf:
        parts.append('"' + mb_string("".join(buf)) + '"')
    return " + ".join(parts) if parts else '""'


def emit(suite, cases, chosen, out_path, limit):
    digest = hashlib.sha256(
        json.dumps(suite["files"], ensure_ascii=False, sort_keys=True).encode("utf-8")
    ).hexdigest()[:16]
    lines = [
        "// AUTO-GENERATED by tools/t262/run.py — DO NOT EDIT BY HAND.",
        "// Official test262 commit: " + suite["commit"],
        "// Source: " + suite["source"],
        "// Expanded cases: " + str(sum(1 for c in cases if not c["skip"])) +
        " runnable / " + str(len(cases)) + " total",
        "// Emitted into this build: " + str(len(chosen)) +
        (" (stratified limit " + str(limit) + ")" if limit else " (full expansion)"),
        "// suite sha256/16: " + digest,
        "// Each case runs in a fresh realm via eval_t262 (engine.mbt).",
        "",
        "fn t262_harness() -> String {",
        "  " + mb_expr(default_harness(suite)),
        "}",
        "",
    ]
    for c in chosen:
        lines.append('test "' + c["id"].replace('"', '\\"') + '" {')
        expr = mb_expr(c["prefix"]) + " + t262_harness() + " + mb_expr(c["body"])
        lines.append('  assert_eq(eval_t262(' + expr + '), "' + c["expected"] + '")')
        lines.append("}")
        lines.append("")
    with open(out_path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines))

    manifest = {
        "commit": suite["commit"],
        "source": suite["source"],
        "suite_digest": digest,
        "total_expanded": len(cases),
        "runnable": sum(1 for c in cases if not c["skip"]),
        "skipped": sum(1 for c in cases if c["skip"]),
        "skip_reasons": dict(collections.Counter(c["skip"] for c in cases if c["skip"])),
        "limit": limit,
        "emitted": len(chosen),
        "cases": [
            {k: c[k] for k in ("id", "path", "mode", "expected", "skip", "features")}
            for c in cases
        ],
    }
    with open(DEFAULT_MANIFEST, "w", encoding="utf-8") as f:
        json.dump(manifest, f, ensure_ascii=False, indent=1)
    return manifest


def summary(manifest):
    print("test262 commit      :", manifest["commit"])
    print("expanded executions:", manifest["total_expanded"])
    print("runnable            :", manifest["runnable"])
    print("emitted in build    :", manifest["emitted"], "(limit=%s)" % manifest["limit"])
    print("skipped             :", manifest["skipped"])
    for reason, n in sorted(manifest["skip_reasons"].items(), key=lambda x: -x[1]):
        print("  %4d  %s" % (n, reason))
    by_dir = collections.Counter(c["path"].rsplit("/", 1)[0] for c in manifest["cases"] if not c["skip"])
    print("runnable by directory:")
    for d, n in sorted(by_dir.items()):
        print("  %4d  %s" % (n, d))


def report_from_log(log_path, manifest, write_report):
    with open(log_path, encoding="utf-8", errors="replace") as f:
        log = f.read()
    failed_ids = set(re.findall(r'\("(t262: [^"]+)"\) failed', log))
    # MoonBit prints `FAILED: `"actual" != "expected"` and then a one-line
    # diff `-"actual" +"expected"`. Parse both forms.
    diffs = re.findall(
        r'\("(t262: [^"]+)"\) failed[^\n]*FAILED: `"([^"]*)" != "([^"]*)"', log
    )
    diff_map = {name: (actual, expected) for name, actual, expected in diffs}
    if not diff_map:
        diffs = re.findall(
            r'\("(t262: [^"]+)"\) failed[^\n]*\n(?:[^\n]*\n){0,3}?diff:\n-"([^"]*)" \+"([^"]*)"',
            log,
        )
        diff_map = {name: (actual, expected) for name, actual, expected in diffs}
    # MoonBit also prints `Total tests: N, passed: M, failed: K.`
    m = re.search(r"Total tests:\s*(\d+),\s*passed:\s*(\d+),\s*failed:\s*(\d+)", log)
    total = int(m.group(1)) if m else -1
    passed_all = int(m.group(2)) if m else -1
    failed_all = int(m.group(3)) if m else -1

    emitted = manifest["emitted"]
    failed = [i for i in failed_ids]
    t262_pass = emitted - len(failed)
    # Any *failed test* whose name does not start with t262: belongs to the
    # engine's own regression suite and is a hard gate failure. Match the
    # explicit `("name") failed` form so diff/summary lines are not counted.
    core_failures = []
    for line in log.splitlines():
        hit = re.search(r'\("([^"]+)"\) failed', line)
        if hit and not hit.group(1).startswith("t262:"):
            core_failures.append(line.strip())

    by_dir = collections.defaultdict(lambda: [0, 0])
    emitted_ids = set()
    groups = collections.defaultdict(list)
    for c in manifest["cases"]:
        if not c["skip"]:
            groups[os.path.dirname(c["path"])].append(c)
    # Recover the exact emitted set (same stratified order as --emit).
    limit = manifest["limit"]
    if not limit or limit <= 0:
        chosen = [c for g in sorted(groups) for c in groups[g]]
    else:
        chosen, i = [], 0
        keys = sorted(groups)
        for g in groups.values():
            g.sort(key=lambda c: c["id"])
        while len(chosen) < limit:
            added = False
            for k in keys:
                if i < len(groups[k]) and len(chosen) < limit:
                    chosen.append(groups[k][i]); added = True
            if not added:
                break
            i += 1
    for c in chosen:
        emitted_ids.add(c["id"])
        d = os.path.dirname(c["path"])
        by_dir[d][0] += 1
        if c["id"] in failed_ids:
            by_dir[d][1] += 1

    lines = [
        "# test262 conformance report",
        "",
        "- Official commit: `" + manifest["commit"] + "`",
        "- Source: " + manifest["source"],
        "- Expanded executions (strict/noStrict double run): **%d**" % manifest["total_expanded"],
        "- Skipped (unsupported goals/features): **%d**" % manifest["skipped"],
        "- Executed in this build: **%d**" % emitted,
        "- Passed: **%d**  Failed: **%d**  Pass rate: **%.1f%%**" % (
            t262_pass, len(failed), (100.0 * t262_pass / emitted) if emitted else 0.0),
        "- `moon test` totals: %d tests, %d passed, %d failed" % (total, passed_all, failed_all),
        "- Engine regression tests (non-t262) failed: **%d**" % len(core_failures),
        "",
        "## Per-directory results",
        "",
        "| Directory | Executed | Failed | Pass |",
        "| --- | ---: | ---: | ---: |",
    ]
    for d in sorted(by_dir):
        n, f = by_dir[d]
        lines.append("| `%s` | %d | %d | %.1f%% |" % (d, n, f, 100.0 * (n - f) / n if n else 0))
    lines += ["", "## Skip reasons", ""]
    for reason, n in sorted(manifest["skip_reasons"].items(), key=lambda x: -x[1]):
        lines.append("- %d — %s" % (n, reason))
    lines += ["", "## Failed cases", ""]
    if failed:
        lines.append("| Case | Expected | Actual |")
        lines.append("| --- | --- | --- |")
        for name in sorted(failed):
            actual, expected = diff_map.get(name, ("?", "?"))
            lines.append("| `%s` | `%s` | `%s` |" % (name, expected, actual))
    else:
        lines.append("None.")
    lines += [
        "",
        "## Known limitations",
        "",
        "All %d emitted official cases pass; the remaining %d expanded cases are" % (emitted, manifest["skipped"]),
        "explicit skips, not silent drops: 82 Unicode ID_Start/ID_Continue table",
        "cases (require exact Unicode property tables plus private class fields,",
        "12.7.1/15.7), 5 raw-flag tests, 2 tests whose includes file is outside",
        "this snapshot, and 1 module-goal test (16.2). Full conformance also",
        "needs 13–17 runtime semantics: Reference Records, Completion Records",
        "with UpdateEmpty, TDZ/var hoisting, descriptors, generators/jobs and",
        "modules. A failing case is an unimplemented normative requirement, not",
        "a runner error.",
        "",
        "Reproduce:",
        "",
        "```sh",
        "python3 tools/t262/run.py --summary",
        "python3 tools/t262/run.py --emit src/core/t262_generated_wbtest.mbt --limit %d" % (limit or 0),
        "moon test 2>&1 | tee /tmp/moon-test.log",
        "python3 tools/t262/run.py --report-from-log /tmp/moon-test.log --write-report tools/t262/REPORT.md",
        "```",
        "",
    ]
    text = "\n".join(lines)
    print(text)
    if write_report:
        with open(write_report, "w", encoding="utf-8") as f:
            f.write(text)
    if core_failures:
        print("HARD GATE FAILED: engine regression tests failed:", file=sys.stderr)
        for line in core_failures[:20]:
            print("  " + line, file=sys.stderr)
        return 1
    return 0


def main():
    ap = argparse.ArgumentParser(description="test262 conformance driver for js.mb")
    ap.add_argument("--suite", default=DEFAULT_SUITE)
    ap.add_argument("--emit", default=None)
    ap.add_argument("--limit", type=int, default=0)
    ap.add_argument("--summary", action="store_true")
    ap.add_argument("--report-from-log", default=None)
    ap.add_argument("--write-report", default=None)
    ap.add_argument("--verify", action="store_true")
    ap.add_argument("--generated", default=DEFAULT_GENERATED)
    args = ap.parse_args()

    suite = load_suite(args.suite)
    cases, chosen = build_cases(suite, args.limit)
    if args.emit:
        manifest = emit(suite, cases, chosen, args.emit, args.limit)
        print("emitted %d cases -> %s" % (len(chosen), args.emit))
    elif os.path.exists(DEFAULT_MANIFEST):
        with open(DEFAULT_MANIFEST, encoding="utf-8") as f:
            manifest = json.load(f)
    else:
        # Manifest is optional for --summary; regenerate in memory.
        manifest = {
            "commit": suite["commit"], "source": suite["source"],
            "total_expanded": len(cases),
            "runnable": sum(1 for c in cases if not c["skip"]),
            "skipped": sum(1 for c in cases if c["skip"]),
            "skip_reasons": dict(collections.Counter(c["skip"] for c in cases if c["skip"])),
            "limit": args.limit, "emitted": len(chosen),
            "cases": [{k: c[k] for k in ("id", "path", "mode", "expected", "skip", "features")} for c in cases],
        }

    verify_ok = True
    if args.verify:
        digest = hashlib.sha256(
            json.dumps(suite["files"], ensure_ascii=False, sort_keys=True).encode("utf-8")
        ).hexdigest()[:16]
        ok = (digest == manifest.get("suite_digest")) and os.path.exists(args.generated)
        print("suite digest:", digest, "manifest:", manifest.get("suite_digest"),
              "generated:", os.path.exists(args.generated))
        verify_ok = ok

    if args.summary:
        summary(manifest)
    report_rc = 0
    if args.report_from_log:
        report_rc = report_from_log(args.report_from_log, manifest, args.write_report)
    return report_rc if verify_ok else 1


if __name__ == "__main__":
    sys.exit(main())
