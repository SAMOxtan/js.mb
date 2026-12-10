#!/usr/bin/env python3
"""Linear hang localisation for one generated test262 batch.

`moon test` is silent for passing tests AND buffers a test's wasm stdout until
the executable finishes, so neither its own output nor `full_gap.py
--trace-cases` can show which case hangs. Binary-searching `-i` ranges works,
but it is fragile and needlessly clever: the shell/parent process is unbuffered,
so simply printing one line per chunk BEFORE running it tells you the answer
on the first pass.

    python3 tools/t262/localize_hang.py --batch 8 --step 50

Each line is `START lo-hi` / `END lo-hi result` emitted with flush=True. On a
timeout the chunk is narrowed one index at a time and the offending test name
is printed. Exit 0 = no hang in this batch, 1 = hang found, 2 = usage error.

Uses only the Python stdlib and the already-installed `moon`. The generated
file is produced by `full_gap.py --emit-batch`; this script never edits it.
"""
import argparse
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
GENERATED = os.path.join(ROOT, "src", "host", "full_t262_gap_wbtest.mbt")
# An OOM-trapped chunk does NOT time out: it exits early with SIGTRAP and no
# `Total tests:` line. Treat both as abnormal so the linear scan localises
# memory bombs as well as infinite loops.
CRASH_MARKERS = ("SIGTRAP", "Fatal JavaScript out of memory",
                 "Active test at executable exit", "signal:")


def moon_cmd():
    moon = os.path.join(os.environ.get("MOON_HOME", os.path.expanduser("~/.moon")),
                        "bin", "moon")
    return moon if os.path.exists(moon) else "moon"


def outline_names():
    """`moon test --outline` is the authority for index -> test name."""
    p = subprocess.run([moon_cmd(), "test", GENERATED, "--outline"],
                       capture_output=True, text=True, cwd=ROOT, timeout=180)
    names = {}
    for line in (p.stdout + p.stderr).splitlines():
        if "index=" in line and 'name="' in line:
            try:
                idx = int(line.split("index=")[1].split()[0])
                name = line.split('name="')[1].rsplit('"', 1)[0]
                names[idx] = name
            except (ValueError, IndexError):
                pass
    return names


def run_chunk(lo, hi, timeout):
    # -i is left-inclusive / right-exclusive (moon test --help).
    args = [moon_cmd(), "test", GENERATED, "-i", "%d-%d" % (lo, hi)]
    try:
        p = subprocess.run(args, cwd=ROOT, capture_output=True, text=True,
                           timeout=timeout)
        text = p.stdout + p.stderr
        tail = ""
        for line in text.splitlines():
            if "Total tests:" in line:
                tail = line.strip()
        if not tail or any(m in text for m in CRASH_MARKERS):
            return None
        return "rc=%d %s" % (p.returncode, tail)
    except subprocess.TimeoutExpired:
        return None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--batch", type=int, required=True)
    ap.add_argument("--step", type=int, default=50)
    ap.add_argument("--timeout", type=int, default=60)
    a = ap.parse_args()

    if not os.path.exists(GENERATED):
        print("MISSING generated batch; run full_gap.py --emit-batch %d first"
              % a.batch, file=sys.stderr)
        return 2
    names = outline_names()
    total = max(names) + 1 if names else 0
    if total == 0:
        print("MISSING outline; moon test --outline produced no indices",
              file=sys.stderr)
        return 2
    print("batch %d: %d indexed tests, step=%d, timeout=%ds"
          % (a.batch, total, a.step, a.timeout), flush=True)

    hang_chunk = None
    for lo in range(0, total, a.step):
        hi = min(lo + a.step, total)
        print("START %d-%d" % (lo, hi), flush=True)
        res = run_chunk(lo, hi, a.timeout)
        if res is None:
            print("HANG %d-%d" % (lo, hi), flush=True)
            hang_chunk = (lo, hi)
            break
        print("END %d-%d %s" % (lo, hi, res), flush=True)
    if hang_chunk is None:
        print("NO HANG: all %d tests completed" % total, flush=True)
        return 0

    # Narrow linearly, one test per line. No bisection: the log itself is the
    # map, and every line is emitted before the process that may never return.
    lo, hi = hang_chunk
    for i in range(lo, hi):
        print("START %d-%d %s" % (i, i + 1, names.get(i, "?")), flush=True)
        res = run_chunk(i, i + 1, a.timeout)
        if res is None:
            print("STUCK index=%d %s" % (i, names.get(i, "?")), flush=True)
            return 1
        print("END %d-%d %s" % (i, i + 1, res), flush=True)
    print("NO SINGLE HANG in %d-%d (chunk-level flake)" % hang_chunk,
          flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
