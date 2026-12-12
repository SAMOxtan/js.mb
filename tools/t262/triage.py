#!/usr/bin/env python3
"""Charter Step 3 root-cause triage — ONE pass, not one probe per guess.

Two modes, both reusable for every future round:

  --static    : pure-Python source-level census of the failing set. Reads the
                official test262 suite snapshot and emits a root-cause x count
                matrix in seconds. No compilation, no engine, no sampling.
  --messages  : engine-level message census with an ASYNC-AWARE $DONE shim.
                The stock message_probe.py wraps the body in try/catch, which
                cannot see a rejection inside a microtask (async tests), so it
                printed only `$DONE` markers and wasted whole batches. This
                mode injects a $DONE that logs the actual rejection reason.

Never edits a test262 file, never changes an expectation, never shrinks the
denominator. Diagnostic instrument only.

Usage:
  python3 tools/t262/triage.py --static --manifest X.json.gz
  python3 tools/t262/triage.py --messages --manifest X.json.gz --out msg.txt
"""
import argparse
import collections
import gzip
import json
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, HERE)
import full_gap as fg  # noqa: E402
import run as snapshot  # noqa: E402


def rj(p):
    if p.endswith(".gz"):
        with gzip.open(p, "rt", encoding="utf-8") as f:
            return json.load(f)
    with open(p, encoding="utf-8") as f:
        return json.load(f)


# The $DONE shim with a reason-logging branch. `console.log` output is
# collected by EvalOutcome.output, so one engine run yields every real
# assertion message without any per-case hand-written probe.
ASYNC_DONE_WITH_REASON = """
var __t262DoneState = 0;
globalThis.$DONE = function (error) {
  if (__t262DoneState !== 0) { console.log("__T262_DONE_MULTIPLE__"); return; }
  if (arguments.length === 0 || error === undefined) {
    __t262DoneState = 1;
    console.log("__T262_DONE_PASS__");
  } else {
    __t262DoneState = 2;
    console.log("__T262_DONE_FAIL__");
    console.log("MSG:" + String(error && error.name) + ":" +
                String(error && error.message));
  }
};
"""


def code_body(src):
    """Strip the /*--- ... ---*/ frontmatter. Its `description:` often quotes
    the spec grammar (`for await ( ForDeclaration of ... )`), which must never
    be classified as source code — doing so silently skewed the whole matrix.
    """
    return re.sub(r"(?s)/\*---.*?---\*/", "", src, count=1)


def head_lhs(src):
    """The text between `for await (` and the matching ` of `."""
    m = re.search(r"for\s+await\s*\((.*?)\s+of\s+", code_body(src), re.S)
    return m.group(1).strip() if m else ""


def features(src):
    f = []
    body = code_body(src)
    lhs = head_lhs(body)
    if not lhs:
        return ["NO_FOR_AWAIT_HEAD"]
    if lhs.startswith(("var ", "let ", "const ")):
        f.append("DECL")
        lhs = lhs.split(" ", 1)[1]
    else:
        f.append("LHS_EXPR")
    if lhs.startswith("["):
        f.append("ARRAY_PAT")
    if lhs.startswith("{"):
        f.append("OBJECT_PAT")
    # Computed property key: `[thrower()]: x`, `[expr]` inside an object pat
    if re.search(r"\[[^\]]+\]\s*:", lhs):
        f.append("COMPUTED_KEY")
    # Member-expression assignment target: x.y, x['y'], [x.y]
    if re.search(r"\b[A-Za-z_$][\w$]*\s*\.", lhs) or re.search(
            r"\b[A-Za-z_$][\w$]*\s*\[", lhs):
        f.append("MEMBER_TARGET")
    # `yield` as an IdentifierReference (not `yield*`, not a keyword use)
    if re.search(r"(?<![*\w])yield(?!\s*[\*\(])", lhs):
        f.append("YIELD_IDENT")
    if "..." in lhs:
        f.append("REST")
    if "=" in lhs and not lhs.startswith("="):
        f.append("DEFAULT")
    return f


def static_census(doc, files, index):
    by_id = {c["id"]: c for c in index}
    matrix = collections.Counter()
    templates = collections.Counter()
    samples = collections.defaultdict(list)
    missing = 0
    for fc in doc["failed_cases"]:
        c = by_id.get(fc["id"])
        if c is None:
            missing += 1
            continue
        src = files.get(c["path"], "")
        fs = features(src)
        key = (fc["actual"],) + tuple(fs)
        matrix[key] += 1
        if len(samples[key]) < 4:
            samples[key].append(c["path"].split("/")[-1])
        # Procedurally generated cases name their `.case` and `.template`.
        for m in re.finditer(r"- src/([^\s]+?)\.(case|template)", src):
            templates[m.group(1).split("/")[0] + "/" + m.group(2)] += 1
    print("== static root-cause matrix (%d cases, %d unindexed) ==" %
          (len(doc["failed_cases"]), missing))
    for k, v in matrix.most_common():
        print("%5d  %s" % (v, " | ".join(k)))
        print("        ex: %s" % ", ".join(samples[k][:3]))
    print("\n== generator source families ==")
    for k, v in templates.most_common(15):
        print("%5d  %s" % (v, k))
    return matrix


def build_case(fc, by_id, files, harness, harness_async):
    c = by_id.get(fc["id"])
    if c is None:
        return None, False
    src = files.get(c["path"], "")
    fm = fg.parse_frontmatter(src)
    flags = fm.get("flags") or []
    is_async = "async" in flags and c["mode"] != "module"
    strict = c["mode"] == "strict" or "onlyStrict" in flags
    inc = ""
    for name in c.get("includes") or fm.get("includes") or []:
        inc += files.get("harness/" + name, "") + "\n"
    prefix = '"use strict";\n' if strict else ""
    # Async tests get the reason-logging $DONE; sync tests get the ordinary
    # try/catch MSG wrapper (their assertion throws synchronously).
    h = (harness + ASYNC_DONE_WITH_REASON) if is_async else harness_async
    if is_async:
        full = prefix + h + inc + src
    else:
        full = prefix + h + (
            "try {\n" + inc + src +
            '\n} catch (e) {\n  console.log("MSG:" + String(e && e.name) + ":" + '
            'String(e && e.message));\n}\n')
    return full, is_async


def emit_probe(cases, out_mbt):
    names = [c[0] for c in cases]
    srcs = [c[1] for c in cases]
    asyncs = [c[2] for c in cases]
    lines = [
        "/// AUTO-GENERATED DIAGNOSTIC — never committed",
        "fn main {",
        "  let names : Array[String] = [",
    ]
    for n in names:
        lines.append("    " + snapshot.mb_expr(n) + ",")
    lines += ["  ]", "  let cases : Array[String] = ["]
    for s in srcs:
        lines.append("    " + fg.mb_wrapped(s, width=1200, indent="      ") + ",")
    lines += [
        "  ]",
        "  let asyncs : Array[Bool] = [" + ",".join(
            "true" if a else "false" for a in asyncs) + "]",
        "  let mut i = 0",
        "  while i < cases.length() {",
        "    let o = @jsmb.evaluate(cases[i], asyncs[i])",
        "    let mut buf = \"\"",
        "    let mut j = 0",
        "    while j < o.output.length() {",
        "      buf = buf + o.output[j] + \" | \";",
        "      j = j + 1",
        "    }",
        "    println(\"CASE \" + i.to_string() + \" @ \" + names[i] + \" @ \" "
        "+ o.kind + \"/\" + o.error_name + \"/\" + o.phase + \" @ \" + buf)",
        "    i = i + 1",
        "  }",
        "}",
    ]
    with open(out_mbt, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")


def message_census(doc, files, index, out_path, batch, limit):
    by_id = {c["id"]: c for c in index}
    harness = fg.full_harness(files)
    harness_async = fg.full_harness_async(files)
    built = []
    for fc in doc["failed_cases"][:limit]:
        full, is_async = build_case(fc, by_id, files, harness, harness_async)
        if full is not None:
            built.append((fc["id"], full, is_async))
    print("built %d cases" % len(built), flush=True)
    os.makedirs("src/message_probe", exist_ok=True)
    with open("src/message_probe/moon.pkg", "w", encoding="utf-8") as f:
        f.write('import {\n  "SAMOxtan/jsmb/core" @jsmb,\n}\n\n'
                'pkgtype(kind: "executable")\n')
    out = open(out_path, "w", encoding="utf-8")
    for start in range(0, len(built), batch):
        chunk = built[start:start + batch]
        emit_probe(chunk, "src/message_probe/main.mbt")
        p = subprocess.run(
            ["timeout", "300", "moon", "run", "src/message_probe"],
            capture_output=True, text=True, cwd=ROOT)
        lines = [l for l in p.stdout.splitlines() if l.startswith("CASE ")]
        out.write("\n".join(lines) + "\n")
        out.flush()
        print("batch %d: %d/%d lines rc=%d" % (
            start // batch, len(lines), len(chunk), p.returncode), flush=True)
    out.close()
    # Aggregate the real reasons right here: no second analysis pass.
    msgs = collections.Counter()
    for l in open(out_path, encoding="utf-8", errors="replace"):
        m = re.search(r"MSG:([^|]*)", l)
        if m:
            k = m.group(1).strip()
            k = re.sub(r'"[^"]*"', 'X', k)
            k = re.sub(r'«[^»]*»', 'X', k)
            k = re.sub(r'\d+', 'N', k)
            msgs[k[:120]] += 1
    print("\n== real assertion reasons (%d with MSG) ==" % sum(msgs.values()))
    for k, v in msgs.most_common(30):
        print("%5d  %s" % (v, k))
    print("wrote", out_path)


def neg_watch(index, domain, out_dir, batch_ids):
    """Charter red line: predict NEGATIVE early-error regressions BEFORE a
    parser/early-error change, instead of discovering them at the 12,000-case
    zero-regression gate. verify_charter.py guards only the denominator,
    verify_async_shim.py compares strings, moon test runs no test262 cases,
    and a targeted batch contains only currently-red ids — so green negative
    cases were structurally invisible until the final gate.

    Source of truth: full_index.json.gz `expected == "THROW:SyntaxError:parse"`.
    `domain` is a path regex narrowing to the changed semantic area.
    """
    import shutil
    neg = [c["id"] for c in index
           if c["expected"] == "THROW:SyntaxError:parse" and
           (domain == "" or re.search(domain, c["path"]))]
    if batch_ids:
        neg = [i for i in neg if i in set(batch_ids)]
    print("neg-watch: %d parse-negative cases (domain=%s)" %
          (len(neg), domain or "ALL"), flush=True)
    ids_path = os.path.join(out_dir, "neg_watch_ids.json")
    gen_path = os.path.join(ROOT, "src/host/neg_watch_wbtest.mbt")
    with open(ids_path, "w", encoding="utf-8") as f:
        json.dump(neg, f)
    # emit_ids.py generates top-level harness functions; two generated files
    # in src/host at once collide ("declared twice"). Move any sibling away.
    moved = []
    for name in os.listdir(os.path.join(ROOT, "src/host")):
        if name.endswith("_wbtest.mbt") and name != "neg_watch_wbtest.mbt" and \
                name != "t262_generated_wbtest.mbt":
            src = os.path.join(ROOT, "src/host", name)
            dst = os.path.join(out_dir, "parked_" + name)
            shutil.move(src, dst)
            moved.append((dst, src))
    env = dict(os.environ)
    env["PATH"] = os.path.join(os.getenv("MOON_HOME", "/data/workspace/.moon"),
                               "bin") + ":" + env.get("PATH", "")
    try:
        p = subprocess.run(
            ["python3", os.path.join(HERE, "emit_ids.py"),
             "--ids", ids_path, "--out", gen_path],
            capture_output=True, text=True, cwd=ROOT, env=env)
        if p.returncode != 0:
            print("emit failed:", p.stderr[-400:])
            return 2
        p = subprocess.run(
            ["timeout", "1200", "moon", "test", "--release",
             "src/host/neg_watch_wbtest.mbt", "-f", "full-gap: *"],
            capture_output=True, text=True, cwd=ROOT, env=env)
        log_path = os.path.join(out_dir, "neg_watch.log")
        with open(log_path, "w", encoding="utf-8") as f:
            f.write(p.stdout + "\n" + p.stderr)
        fails = []
        lines = p.stdout.splitlines()
        for i, l in enumerate(lines):
            m = re.search(r'\("(full-gap: [^"]+)"\) failed:', l)
            if m:
                act = ""
                if i + 2 < len(lines) and lines[i + 1].strip() == "diff:":
                    d = re.search(r'-"([^"]*)"', lines[i + 2])
                    if d:
                        act = d.group(1)
                fails.append((m.group(1), act))
        m = re.search(r"Total tests:\s*(\d+),\s*passed:\s*(\d+),\s*failed:\s*(\d+)",
                      p.stdout)
        print("neg-watch result: %s" % (m.group(0) if m else "no totals"),
              flush=True)
        for fid, act in fails[:30]:
            print("  REGRESSION %s -> %s" % (fid, act), flush=True)
        print("log:", log_path, flush=True)
        return 1 if fails else 0
    finally:
        if os.path.exists(gen_path):
            os.remove(gen_path)
        for dst, src in moved:
            shutil.move(dst, src)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--static", action="store_true")
    ap.add_argument("--messages", action="store_true")
    ap.add_argument("--manifest", required=True)
    ap.add_argument("--out", default="/tmp/triage_msg.txt")
    ap.add_argument("--batch", type=int, default=250)
    ap.add_argument("--limit", type=int, default=100000)
    ap.add_argument("--neg-watch", action="store_true")
    ap.add_argument("--domain", default="")
    ap.add_argument("--out-dir", default="/data/workspace/r15_ids")
    a = ap.parse_args()
    doc = rj(a.manifest)
    files = rj(os.path.join(ROOT, "tools/t262/full_suite.json.gz"))["files"]
    index = rj(os.path.join(ROOT, "tools/t262/full_index.json.gz"))["cases"]
    if a.static:
        static_census(doc, files, index)
    if a.messages:
        message_census(doc, files, index, a.out, a.batch, a.limit)
    if a.neg_watch:
        sys.exit(neg_watch(index, a.domain, a.out_dir,
                           [fc["id"] for fc in doc["failed_cases"]]
                           if a.limit != 100000 else None))


if __name__ == "__main__":
    main()
