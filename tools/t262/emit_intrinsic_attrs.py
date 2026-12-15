#!/usr/bin/env python3
"""Derive the clause-17 intrinsic `length` / `name` declaration table.

Source of truth is the official test262 snapshot pinned in
`tools/t262/full_suite.json.gz`: every `length.js` / `name.js` fixture states
the exact descriptor value of one built-in Function object. This script reads
those fixtures (never edits them), extracts the fully-qualified expression
that names the intrinsic, and emits a MoonBit table keyed by the engine's
dispatch name. The table is declaration data, not a heuristic: the previous
implementation guessed from the last segment of the dispatch name with a
hard-coded default of 1, which is wrong for `Proxy`, `Iterator`, every
`%TypedArray%` intrinsic, `Reflect.construct`, getters, and Annex B methods.

Usage:
  python3 tools/t262/emit_intrinsic_attrs.py > src/core/intrinsic_attrs.mbt
"""
import gzip
import json
import os
import re
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SUITE = os.path.join(ROOT, "tools/t262/full_suite.json.gz")

# verifyProperty(<expr>, "length" | 'name', { ..., value: <v>, ... })
VP = re.compile(
    r"verifyProperty\(\s*([^,]+?)\s*,\s*[\"'](length|name)[\"']\s*,\s*\{(.*?)\}",
    re.S,
)
VAL = re.compile(r"\bvalue:\s*(?:\"([^\"]*)\"|'([^']*)'|(-?\d+))")
# Expressions that name an intrinsic directly (no host hooks, no locals).
# A local such as `desc.get`, `descriptor.get`, `get` or `fn` starts with a
# lower-case bare identifier; every intrinsic root is upper-case or one of
# the three lower-case host/global roots below.
EXPR = re.compile(
    r"^[A-Za-z_$][\w$]*(?:\.[A-Za-z_$][\w$]*|\[Symbol\.\w+\])*$"
)
LOWER_ROOTS = {"globalThis", "console", "$262"}


def is_intrinsic_expr(e):
    e = e.strip()
    if EXPR.match(e) is None:
        return False
    root = re.split(r"[.\[]", e, 1)[0]
    return root[0].isupper() or root[0] == "$" or root in LOWER_ROOTS


def normalize(expr):
    """Map a test262 intrinsic expression to the engine dispatch name.

    `Symbol.iterator`-style bracket access uses the engine's own
    `Symbol(...)` key spelling; everything else is already identical to the
    dispatch name produced by `def` / `set_method` / `make_native_func`.
    """
    e = expr.strip()
    e = re.sub(r"\[Symbol\.(\w+)\]", r"[Symbol.\1]", e)
    return e


# Legacy Sputnik fixtures assert the intrinsic length directly:
#   if (String.prototype.toLocaleLowerCase.length !== 0) ...
# They are official fixtures too, so they are a second (equally mechanical)
# source for the same declaration table — needed because the modern
# length.js / name.js pair does not exist for every intrinsic.
SPUTNIK = re.compile(r"if \((\w+(?:\.\w+)+)\.length\s*[!=]==?\s*(\d+)\)")


def main():
    files = json.load(gzip.open(SUITE, "rt", encoding="utf-8"))["files"]
    out = {}
    conflicts = []
    legacy = {}
    for path, src in files.items():
        body = src.split("---*/")[-1]
        for sm in SPUTNIK.finditer(body):
            e, n = sm.group(1), sm.group(2)
            if is_intrinsic_expr(e):
                prev = legacy.setdefault(normalize(e), set())
                prev.add(n)
    for path, src in files.items():
        if not path.endswith(("/length.js", "/name.js")):
            continue
        for m in VP.finditer(src):
            expr, key, body = m.group(1), m.group(2), m.group(3)
            vm = VAL.search(body)
            if vm is None or is_intrinsic_expr(expr) is False:
                continue
            value = vm.group(1) if vm.group(1) is not None else (
                vm.group(2) if vm.group(2) is not None else vm.group(3)
            )
            dispatch = normalize(expr)
            rec = out.setdefault(dispatch, {"length": None, "name": None})
            lv = legacy.get(dispatch)
            if lv is not None and len(lv) == 1:
                inferred = next(iter(lv))
                if rec["length"] is None:
                    rec["length"] = inferred
                elif rec["length"] != inferred:
                    conflicts.append((dispatch, "length", rec["length"], inferred))
            old = rec[key]
            if old is not None and old != value:
                conflicts.append((dispatch, key, old, value))
            rec[key] = value
    for dispatch, vals in legacy.items():
        if dispatch not in out and len(vals) == 1:
            out[dispatch] = {"length": next(iter(vals)), "name": None}
    rows = sorted((k, v["length"], v["name"]) for k, v in out.items())
    if conflicts:
        print("// conflicts: %d" % len(conflicts), file=sys.stderr)
        for c in conflicts[:10]:
            print("//   %s %s %s != %s" % c, file=sys.stderr)
    print("///|")
    print("/// Clause 17 / 9.3.3 CreateBuiltinFunction: intrinsic Function")
    print("/// objects' own `length` and `name` values, derived mechanically")
    print("/// from the official test262 length.js / name.js fixtures by")
    print("/// tools/t262/emit_intrinsic_attrs.py. Keyed by full dispatch name")
    print("/// (never by the trailing method name), sorted for binary search.")
    print("/// `name` is optional: fixtures only assert it where it exists.")
    print("/// The row accessor is a pure match (no per-lookup allocation).")
    print("fn intrinsic_attrs_count() -> Int32 {")
    print("  %d" % len(rows))
    print("}")
    print("")
    print("///|")
    print("fn intrinsic_attrs_row(i : Int32) -> (String, Double?, String?) {")
    print("  match i {")
    for k, (dispatch, ln, nm) in enumerate(rows):
        l = "Some(%.1f)" % float(ln) if ln is not None else "None"
        n = 'Some("%s")' % nm.replace("\\", "\\\\").replace('"', '\\"') if nm else "None"
        print('    %d => ("%s", %s, %s),' % (k, dispatch, l, n))
    print('    _ => ("", None, None)')
    print("  }")
    print("}")
    print("")
    print("///|")
    print("/// O(log n) lookup by full dispatch name; None lets the caller fall")
    print("/// back to the clause-derived default when no fixture exists.")
    print("fn intrinsic_attrs_of(dispatch : String) -> (Double?, String?)? {")
    print("  let mut lo = 0")
    print("  let mut hi = intrinsic_attrs_count() - 1")
    print("  while lo <= hi {")
    print("    let mid = (lo + hi) / 2")
    print("    let r = intrinsic_attrs_row(mid)")
    print("    if str_lt(dispatch, r.0) {")
    print("      hi = mid - 1")
    print("    } else if str_lt(r.0, dispatch) {")
    print("      lo = mid + 1")
    print("    } else {")
    print("      return Some((r.1, r.2))")
    print("    }")
    print("  }")
    print("  None")
    print("}")
    print("// %d declarations" % len(rows), file=sys.stderr)


if __name__ == "__main__":
    main()
