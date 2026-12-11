#!/usr/bin/env python3
"""Charter Step 1/3 diagnostic: for `THROW:SyntaxError:parse` failures, run the
official source through the engine WITHOUT harness wrapping and print the real
parser error message. Aggregating these messages reveals which grammar family
is the single largest parse-phase gap.

Diagnostic only: no test262 file is modified, no expectation is changed.

Usage: python3 tools/t262/parse_census.py --n 1200 --out /tmp/parse.txt
"""
import argparse
import collections
import gzip
import json
import os
import random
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


def emit(cases, path):
    lines = [
        "/// AUTO-GENERATED DIAGNOSTIC — never committed",
        "fn main {",
        "  let names : Array[String] = [",
    ]
    for n, _, _ in cases:
        lines.append("    " + snapshot.mb_expr(n) + ",")
    lines += ["  ]", "  let cases : Array[String] = ["]
    for _, s, _ in cases:
        lines.append("    " + fg.mb_wrapped(s, width=1200, indent="      ") + ",")
    lines += [
        "  ]",
        "  let asyncs : Array[Bool] = [" + ",".join(
            "true" if a else "false" for _, _, a in cases) + "]",
        "  let mut i = 0",
        "  while i < cases.length() {",
        "    let o = @jsmb.evaluate(cases[i], asyncs[i])",
        "    println(\"CASE \" + i.to_string() + \" @ \" + names[i] + \" @ \" "
        "+ o.kind + \"/\" + o.error_name + \"/\" + o.phase + \" @ \" "
        "+ o.message)",
        "    i = i + 1",
        "  }",
        "}",
    ]
    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--n", type=int, default=1200)
    ap.add_argument("--batch", type=int, default=200)
    ap.add_argument("--seed", type=int, default=20261212)
    ap.add_argument("--out", default="/tmp/parse_census.txt")
    ap.add_argument("--manifest", default=os.path.join(
        ROOT, "tools/t262/ci_failures_48771862926.json.gz"))
    a = ap.parse_args()
    doc = rj(a.manifest)
    files = rj(os.path.join(ROOT, "tools/t262/full_suite.json.gz"))["files"]
    index = rj(os.path.join(ROOT, "tools/t262/full_index.json.gz"))["cases"]
    by_id = {c["id"]: c for c in index}
    pool = [fc for fc in doc["failed_cases"]
            if fc["actual"] == "THROW:SyntaxError:parse"]
    rng = random.Random(a.seed)
    chosen = rng.sample(pool, min(a.n, len(pool)))
    built = []
    for fc in chosen:
        c = by_id.get(fc["id"])
        if c is None:
            continue
        src = files.get(c["path"], "")
        fm = fg.parse_frontmatter(src)
        strict = c["mode"] == "strict" or "onlyStrict" in (fm.get("flags") or [])
        prefix = '"use strict";\n' if strict else ""
        is_async = "async" in (fm.get("flags") or [])
        built.append((fc["id"], prefix + src, is_async))
    print("pool", len(pool), "built", len(built), flush=True)
    os.makedirs("src/parse_census", exist_ok=True)
    with open("src/parse_census/moon.pkg", "w", encoding="utf-8") as f:
        f.write('import {\n  "SAMOxtan/jsmb/core" @jsmb,\n}\n\n'
                'pkgtype(kind: "executable")\n')
    out = open(a.out, "w", encoding="utf-8")
    for start in range(0, len(built), a.batch):
        chunk = built[start:start + a.batch]
        emit(chunk, "src/parse_census/main.mbt")
        p = subprocess.run(["timeout", "300", "moon", "run", "src/parse_census"],
                           capture_output=True, text=True, cwd=ROOT)
        lines = [l for l in p.stdout.splitlines() if l.startswith("CASE ")]
        out.write("\n".join(lines) + "\n")
        out.flush()
        print("batch %d: %d/%d rc=%d" % (
            start // a.batch, len(lines), len(chunk), p.returncode), flush=True)
    out.close()
    print("wrote", a.out, flush=True)


if __name__ == "__main__":
    main()
