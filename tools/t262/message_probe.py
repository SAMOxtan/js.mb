#!/usr/bin/env python3
"""Charter Step 1/3 census: run a STRATIFIED sample of the current CI failure
list through the real runner harness and print each case's actual assertion
message (not just `THROW:Test262Error:runtime`).

A `THROW:*` label says which assertion helper fired; the `message` says WHY.
Cross-cutting root causes are visible only at the message level. This is a
diagnostic instrument: it never edits a test262 file, never changes an
expectation, and never shrinks the denominator.

Usage:
  python3 tools/t262/message_probe.py --n 1000 --batch 200 --out /tmp/msg.txt
"""
import argparse
import gzip
import json
import os
import random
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
    h = harness_async if is_async else harness
    # Print the real assertion message through console.log; the engine's
    # evaluate() collects console output into EvalOutcome.output.
    # 12.5: a HashbangComment must stay at offset 0 of the assembled
    # Source Text. fg.split_hashbang is shared with full_gap.emit_batch so
    # the local diagnostic and the CI shard see identical source.
    hashbang, body_src = fg.split_hashbang(src)
    body = inc + body_src
    # Mirror full_gap.emit_batch's host prefix: a standalone module fixture
    # has no setup_FIXTURE.js defining globalThis.evaluations.
    if (c.get("capability") == "module-fixture" and
            "globalThis.evaluations.push" in body_src):
        body = "globalThis.evaluations = [];\n" + body
    wrapped = (
        'try {\n' + body +
        '\n} catch (e) {\n'
        '  console.log("MSG:" + String(e && e.name) + ":" + '
        'String(e && e.message));\n}\n'
    )
    full = hashbang + prefix + h + wrapped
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


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--n", type=int, default=1000)
    ap.add_argument("--batch", type=int, default=200)
    ap.add_argument("--seed", type=int, default=20261212)
    ap.add_argument("--out", default="/tmp/message_probe.txt")
    ap.add_argument("--manifest", default=os.path.join(
        ROOT, "tools/t262/ci_failures_48771862926.json.gz"))
    a = ap.parse_args()
    doc = rj(a.manifest)
    files = rj(os.path.join(ROOT, "tools/t262/full_suite.json.gz"))["files"]
    index = rj(os.path.join(ROOT, "tools/t262/full_index.json.gz"))["cases"]
    by_id = {c["id"]: c for c in index}
    failed = doc["failed_cases"]
    # Stratify by `actual` in proportion to its share.
    groups = {}
    for fc in failed:
        groups.setdefault(fc["actual"], []).append(fc)
    rng = random.Random(a.seed)
    chosen = []
    for actual, group in sorted(groups.items(), key=lambda kv: -len(kv[1])):
        k = max(1, round(a.n * len(group) / len(failed)))
        chosen += rng.sample(group, min(k, len(group)))
    rng.shuffle(chosen)
    harness = fg.full_harness(files)
    harness_async = fg.full_harness_async(files)
    built = []
    for fc in chosen:
        full, is_async = build_case(fc, by_id, files, harness, harness_async)
        if full is not None:
            built.append((fc["id"] + " {" + fc["actual"] + "}", full, is_async))
    print("built %d / %d cases" % (len(built), len(chosen)), flush=True)
    os.makedirs("src/message_probe", exist_ok=True)
    with open("src/message_probe/moon.pkg", "w", encoding="utf-8") as f:
        f.write('import {\n  "SAMOxtan/jsmb/core" @jsmb,\n}\n\n'
                'pkgtype(kind: "executable")\n')
    out = open(a.out, "w", encoding="utf-8")
    for start in range(0, len(built), a.batch):
        chunk = built[start:start + a.batch]
        emit_probe(chunk, "src/message_probe/main.mbt")
        p = subprocess.run(
            ["timeout", "300", "moon", "run", "src/message_probe"],
            capture_output=True, text=True, cwd=ROOT)
        lines = [l for l in p.stdout.splitlines() if l.startswith("CASE ")]
        out.write("\n".join(lines) + "\n")
        out.flush()
        print("batch %d: %d/%d lines rc=%d" % (
            start // a.batch, len(lines), len(chunk), p.returncode), flush=True)
        if p.returncode != 0:
            out.write("BATCH_ERROR %d rc=%d stderr=%s\n" % (
                start // a.batch, p.returncode, p.stderr[-500:]))
            out.flush()
    out.close()
    print("wrote", a.out, flush=True)


if __name__ == "__main__":
    main()
