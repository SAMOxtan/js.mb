#!/usr/bin/env python3
"""
tools/diff/metamorphic.py — metamorphic / differential self-testing for js.mb.

Why this exists
---------------
A single execution path can be *consistently wrong*: if the parser and the
evaluator share the same mistaken assumption, every official test that does
not exercise that exact corner will still pass. Differential testing uses the
disagreement itself as the oracle. Lumen does this across three execution
tiers; js.mb has one tier, so we differential-test across *semantics-preserving
source transformations* instead:

    for every seed program S and every equivalence transform T:
        observe(S) == observe(T(S))

`observe` deliberately goes through the public facade only: `src/host/host.mbt`
turns ONE `@jsmb.evaluate` call into the four-tuple
`completion | error | side-effect trace | final global keys`. Nothing here
imports or inspects lexer/parser/runtime internals, which also makes this file
a live proof of the embedding boundary: if the facade becomes insufficient,
this harness is the first thing that fails.

Canonicalisation matters: only spec-observable results belong in the oracle.
Error *message text* is deliberately discarded — the first CI run produced a
false divergence between `1 +;` and `(1 +);` purely because each failed on a
different token. Constructor name and phase come from `eval_t262` instead.

Scope: clauses 11-17 language surface only. No built-in objects, no host
globals, no Promise/jobs. That keeps the corpus orthogonal to the built-in
layers, so it acts as a regression guard whenever those layers change (a
builtin change must not perturb arithmetic, ASI, literals or strictness).

The oracle is *agreement*, not correctness: two equally wrong variants agree.
Metamorphic testing complements the official test262 suite; it does not
replace it.

Usage:
  python3 tools/diff/metamorphic.py --emit src/host/diff_generated_wbtest.mbt
  python3 tools/diff/metamorphic.py --list
  python3 tools/diff/metamorphic.py --minimize observations.json
  python3 tools/diff/metamorphic.py --selftest
  python3 tools/diff/metamorphic.py --verify-oracle   # Node cross-check
"""

import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
import unicodedata

HERE = os.path.dirname(os.path.abspath(__file__))
DEFAULT_GROUPS = os.path.join(HERE, "groups.json")
DEFAULT_REGRESSIONS = os.path.join(HERE, "regressions.json")
DEFAULT_GENERATED = os.path.join(HERE, "..", "..", "src", "host", "diff_generated_wbtest.mbt")
DEFAULT_NEGATIVE = os.path.join(HERE, "negative_controls.json")
QUAD_ORACLE = os.path.join(HERE, "quad_oracle.mjs")

# ---------------------------------------------------------------------------
# Seeds. Each seed is a *language-layer* program split into a statement prefix
# and a final expression statement. The final expression gives `eval` a
# completion value, which makes the observation far more sensitive than a
# plain OK/THROW verdict.
#
# Every seed is strict-mode neutral unless noted: no undeclared assignment,
# duplicate parameters, legacy octal, `with`, `delete ident`, block-level
# function declarations or `this` dependence.
# ---------------------------------------------------------------------------

SEEDS = [
    {
        "name": "arith/precedence",
        "prefix": "var a = 2; var b = 3; ",
        "expr": "a * b + 1",
        "num": [("2", "0x2"), ("3", "0b11"), ("1", "1e0")],
        "strict_safe": True,
    },
    {
        "name": "string/concat",
        "prefix": 'var s = "ab"; ',
        "expr": 's + "cd"',
        "str": [('"ab"', '"\\u0061b"'), ('"cd"', '"\\x63d"')],
        "strict_safe": True,
    },
    {
        "name": "logic/short-circuit",
        "prefix": "var x = 1; ",
        "expr": "x > 0 && x < 10",
        "num": [("10", "0xA"), ("0", "0e0"), ("1", "0x1")],
        "strict_safe": True,
    },
    {
        "name": "function/closure",
        "prefix": "var a = 1; function f(b) { return a + b; } ",
        "expr": "f(2)",
        "num": [("1", "0x1"), ("2", "0b10")],
        "strict_safe": True,
    },
    {
        "name": "array/index",
        "prefix": "var xs = [1, 2, 3]; ",
        "expr": "xs[1] + xs[2]",
        "num": [("1", "0x1"), ("2", "0b10"), ("3", "0b11")],
        "strict_safe": True,
    },
    {
        "name": "template/substitution",
        "prefix": "var n = 3; ",
        "expr": "`n=${n}`",
        "num": [("3", "0b11")],
        "strict_safe": True,
    },
    {
        "name": "cond/ternary",
        "prefix": "var ok = true; ",
        "expr": "ok ? 10 : 20",
        "num": [("10", "0xA"), ("20", "0x14")],
        "strict_safe": True,
    },
    {
        # 12.3 / 12.10: a LineTerminator inside a binary expression is legal;
        # `a +\n+b` is `a + (+b)` = 3, not two statements (which would leave
        # a completion value of 2). Distinct operands make the two parses
        # observationally different, so losing the newline flag is detectable.
        "name": "asi/line-terminator",
        "prefix": "var a = 1; var b = 2; ",
        "expr": "a +\n+b",
        "num": [("1", "0x1"), ("2", "0b10")],
        "strict_safe": True,
        "no_ws": True,
        "no_paren": True,
    },
    {
        # 13.4.2 [no LineTerminator here]: `a\n++b` is ASI-inserted as
        # `a;` then `++b;` (completion 1), NOT postfix `a++`. Parenthesising
        # this expression would suppress ASI inside the parens and is therefore
        # NOT an equivalence transform here, so `paren` is disabled.
        "name": "asi/postfix-update",
        "prefix": "var a = 1; var b = 0; ",
        "expr": "a\n++b",
        "num": [("1", "0x1"), ("0", "0e0")],
        "strict_safe": True,
        "no_ws": True,
        "no_paren": True,
    },
    {
        # 8.2.11 TopLevelVarScopedDeclarations: a HoistableDeclaration is
        # instantiated before the Script body runs, so moving it from the
        # front to the end of the statement list is semantics-preserving.
        "name": "static/hoistable-declaration",
        "prefix": "function f(b) { return b + 1; } var a = 2; ",
        "expr": "f(a)",
        "num": [("1", "0x1"), ("2", "0b10")],
        "strict_safe": True,
        "hoistable": "function f(b) { return b + 1; } ",
    },
    # ------------------------------------------------------------------
    # P2 regression surface: completion values, References, Environment
    # Records, destructuring, NamedEvaluation, descriptors and the loop /
    # switch V accumulation. Every seed is still a pure expression tail so
    # the `paren` transform remains an equivalence rule.
    # ------------------------------------------------------------------
    {
        "name": "completion/seq",
        "prefix": "var a = 1; var b = 2; ",
        "expr": "a + b",
        "num": [("1", "0x1"), ("2", "0b10")],
        "strict_safe": True,
    },
    {
        "name": "completion/cond",
        "prefix": "var a = 3; ",
        "expr": "a > 0 ? a : 0",
        "num": [("3", "0b11"), ("0", "0x0")],
        "strict_safe": True,
    },
    {
        "name": "completion/try-finally",
        "prefix": "var t = 0; try { t = 1; } finally { t = t + 2; } ",
        "expr": "t",
        "num": [("0", "0x0"), ("1", "0x1"), ("2", "0b10")],
        "strict_safe": True,
    },
    {
        # 14.12.2 CaseBlockEvaluation V accumulation.
        "name": "completion/switch",
        "prefix": "var r = 0; switch (2) { case 2: r = 9; } ",
        "expr": "r",
        "num": [("0", "0x0"), ("2", "0b10"), ("9", "0x9")],
        "strict_safe": True,
    },
    {
        # 13.7.1.7 / 14.7.4.2 loop V accumulation. decl_split is disabled:
        # splitting a `for` init would change the loop's test expression.
        "name": "completion/for-loop",
        "prefix": "var s = 0; for (var i = 0; i < 3; i++) { s = s + i; } ",
        "expr": "s",
        "num": [("0", "0x0"), ("3", "0b11")],
        "strict_safe": True,
        "no_decl_split": True,
    },
    {
        # 14.13.13 labelled break keeps the accumulated V.
        "name": "completion/labelled",
        "prefix": "var n = 0; L: for (var j = 0; j < 3; j++) { n = j; break L; } ",
        "expr": "n",
        "num": [("0", "0x0"), ("3", "0b11")],
        "strict_safe": True,
        "no_decl_split": True,
    },
    {
        "name": "reference/member",
        "prefix": "var o = {x: 7}; ",
        "expr": "o.x",
        "num": [("7", "0x7")],
        "strict_safe": True,
    },
    {
        "name": "reference/computed",
        "prefix": "var o = {x: 7}; ",
        "expr": "o[\"x\"]",
        "num": [("7", "0x7")],
        "str": [('"x"', '"\\x78"')],
        "strict_safe": True,
    },
    {
        "name": "reference/optional",
        "prefix": "var o = null; var p = 3; ",
        "expr": "o?.x == undefined ? p : 0",
        "num": [("3", "0b11"), ("0", "0x0")],
        "strict_safe": True,
    },
    {
        # 13.2.13: a block-level lexical binding must not leak.
        "name": "env/lexical-block",
        "prefix": "var a = 1; { let a = 2; } ",
        "expr": "a",
        "num": [("1", "0x1"), ("2", "0b10")],
        "strict_safe": True,
    },
    {
        "name": "env/const",
        "prefix": "const c = 4; ",
        "expr": "c",
        "num": [("4", "0b100")],
        "strict_safe": True,
    },
    {
        # 8.2.6: var is function/global scoped, not block scoped.
        "name": "env/var-hoist",
        "prefix": "if (true) { var h = 6; } ",
        "expr": "h",
        "num": [("6", "0b110")],
        "strict_safe": True,
    },
    {
        # 16.1.5 GDI pre-creates the binding as undefined.
        "name": "env/gdi",
        "prefix": "typeof gv; var gv = 5; ",
        "expr": "gv",
        "num": [("5", "0b101")],
        "strict_safe": True,
    },
    {
        "name": "destructure/array",
        "prefix": "var a,b; [a,b] = [3,4]; ",
        "expr": "a + b",
        "num": [("3", "0b11"), ("4", "0b100")],
        "strict_safe": True,
    },
    {
        "name": "destructure/object",
        "prefix": "var a,b; ({a,b} = {a:1,b:2}); ",
        "expr": "a + b",
        "num": [("1", "0x1"), ("2", "0b10")],
        "strict_safe": True,
    },
    {
        # 8.4.5: both `var f = function(){}` and `var f; f = function(){}`
        # name the function via NamedEvaluation (declaration AND assignment).
        "name": "named/evaluation",
        "prefix": "var f = function(){ return 0; }; ",
        "expr": "f.name",
        "num": [("0", "0x0")],
        "strict_safe": True,
    },
    {
        "name": "descriptor/define",
        "prefix": "var o = {}; Object.defineProperty(o,\"k\",{value:5}); ",
        "expr": "o.k",
        "num": [("5", "0b101")],
        "str": [('"k"', '"\\x6b"')],
        "strict_safe": True,
    },
    {
        "name": "string/index",
        "prefix": "var s = \"abc\"; ",
        "expr": "s.length",
        "str": [('"abc"', '"\\u0061bc"')],
        "strict_safe": True,
    },
    {
        "name": "array/spread",
        "prefix": "var a = [1,2]; var b = [0, ...a]; ",
        "expr": "b.length",
        "num": [("1", "0x1"), ("2", "0b10"), ("0", "0x0")],
        "strict_safe": True,
    },
    {
        "name": "logic/nullish",
        "prefix": "var x = null; ",
        "expr": "x ?? 7",
        "num": [("7", "0x7")],
        "strict_safe": True,
    },
    {
        # A parse error is a first-class observation. Transformations must not
        # accidentally turn an invalid program into a valid one.
        "name": "parse/negative",
        "prefix": "",
        "expr": "1 +",
        "num": [("1", "0x1")],
        "strict_safe": True,
    },
]

TRANSFORMS = (
    "paren", "ws", "num", "str", "comment", "comment_nl", "semi", "strict",
    # clause-8 static-semantics equivalence rules
    "decl_split", "empty_stmt", "empty_block", "hoist",
)


def replace_tokens(text, pairs):
    """Replace whole numeric tokens (longest first) without touching digits
    inside identifiers, hex spelling, exponents or string literals."""
    if not pairs:
        return text
    alts = sorted((a for a, _ in pairs), key=len, reverse=True)
    pattern = re.compile(r"(?<![\w.])(?:" + "|".join(re.escape(a) for a in alts) + r")(?![\w.])")
    table = dict(pairs)
    return pattern.sub(lambda m: table[m.group(0)], text)


def render(seed, active):
    """Apply a set of equivalence transforms to one seed. Every transform is
    individually semantics-preserving; their conjunction is too."""
    prefix = seed["prefix"]
    expr = seed["expr"]
    hoisted = ""
    if "hoist" in active and seed.get("hoistable"):
        h = seed["hoistable"]
        if prefix.startswith(h):
            hoisted = h
            prefix = prefix[len(h):]
    if "num" in active:
        prefix = replace_tokens(prefix, seed.get("num", []))
        expr = replace_tokens(expr, seed.get("num", []))
    if "str" in active:
        for a, b in seed.get("str", []):
            prefix = prefix.replace(a, b)
            expr = expr.replace(a, b)
    if "decl_split" in active and not seed.get("no_decl_split"):
        # 8.2.7 VarScopedDeclarations: the initializer is a runtime
        # BindingInitialization, so `var x = V;` and `var x; x = V;` agree.
        prefix = re.sub(r"\bvar\s+(\w+)\s*=\s*([^;]+);", r"var \1; \1 = \2;", prefix)
    if "ws" in active and not seed.get("no_ws") and not any(
        q in expr for q in ('"', "'", "`")
    ):
        # Tabs and doubled spaces are WhiteSpace (12.1); neither changes a
        # token boundary or a completion value.
        expr = expr.replace(" ", "\t")
    if "paren" in active and not seed.get("no_paren"):
        expr = "(" + expr + ")"
    body = prefix + expr + ";"
    if "comment" in active:
        body = body.replace("; ", "; /* c */ ")
    if "comment_nl" in active:
        # 12.4: a MultiLineComment containing a LineTerminator counts as one.
        # It is inserted only between already `;`-terminated statements, so
        # ASI is not affected.
        body = re.sub(r"; (?=\S)", "; /*\n c */\n", body, count=1)
    if "semi" in active:
        # 12.10 rule 1: a semicolon is inserted at EOF.
        body = body[:-1]
    if hoisted != "":
        # A trailing HoistableDeclaration does not change the completion
        # value and is instantiated before the first statement (8.2.11).
        body = body + "\n" + hoisted
    if "empty_stmt" in active:
        body = "; " + body
    if "empty_block" in active:
        body = "{ } " + body
    if "strict" in active and seed.get("strict_safe"):
        body = '"use strict";\n' + body
    return body


def variants_for(seed):
    out = [{"labels": ["base"], "src": render(seed, set())}]
    seen = {out[0]["src"]}
    skip = {"decl_split"} if seed.get("no_decl_split") else set()
    for t in TRANSFORMS:
        if t in skip:
            continue
        if t == "num" and not seed.get("num"):
            continue
        if t == "str" and not seed.get("str"):
            continue
        if t == "ws" and (seed.get("no_ws") or any(
            q in seed["expr"] for q in ('"', "'", "`")
        )):
            continue
        if t == "strict" and not seed.get("strict_safe"):
            continue
        if t == "paren" and seed.get("no_paren"):
            continue
        if t == "hoist" and not seed.get("hoistable"):
            continue
        src = render(seed, {t})
        if src in seen:
            continue
        seen.add(src)
        out.append({"labels": [t], "src": src})
    # A stacked variant exercises transform composition.
    all_t = {t for t in TRANSFORMS if t not in skip and not (
        (t == "num" and not seed.get("num")) or
        (t == "str" and not seed.get("str")) or
        (t == "ws" and (seed.get("no_ws") or any(
            q in seed["expr"] for q in ('"', "'", "`")))) or
        (t == "paren" and seed.get("no_paren")) or
        (t == "hoist" and not seed.get("hoistable")) or
        (t == "strict" and not seed.get("strict_safe"))
    )}
    stacked = render(seed, all_t)
    if stacked not in seen:
        out.append({"labels": ["all"], "src": stacked})
    return out


def build_groups():
    groups = []
    for seed in SEEDS:
        groups.append({
            "name": seed["name"],
            "scope": "clauses 11-17 language surface; no builtins/host globals",
            "variants": variants_for(seed),
        })
    return groups


def group_digest(groups):
    payload = [[v["src"] for v in g["variants"]] for g in groups]
    return hashlib.sha256(
        json.dumps(payload, ensure_ascii=False, sort_keys=True).encode("utf-8")
    ).hexdigest()[:16]


# ---------------------------------------------------------------------------
# MoonBit emitter. Deliberately minimal syntax: only `let` and `assert_eq`,
# no loops, no local helper types. The observation function is the only new
# symbol introduced into the core package.
# ---------------------------------------------------------------------------

def mb_string(s):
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
    parts, buf = [], []
    for ch in s:
        o = ord(ch)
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


HEADER = '''// AUTO-GENERATED by tools/diff/metamorphic.py — DO NOT EDIT BY HAND.
//
// Metamorphic differential self-test. For each seed, every semantics-preserving
// source transformation must leave ALL FOUR observables unchanged:
//   completion value | thrown error | side-effect trace | final global keys
//
// `diff_observe` is the host's `observe` (src/host/host.mbt): ONE evaluate
// call through the published core facade, no second evaluation window, no
// lexer/parser/runtime internals. Error message TEXT is deliberately excluded
// (two equally invalid programs may fail on different tokens); constructor
// name and phase are spec-observable and retained.
//
// Corpus digest: %s
// Oracle: agreement between variants (a disagreement is the bug), plus a
// fresh Node four-tuple cross-check in CI. Scope: clauses 11-17 language
// surface. Complements, never replaces, test262.
//
// Every generated test name starts with `diff:` so the test262 report parser
// does not count it as an official case. A divergence IS an engine regression
// and therefore fails the CI hard gate. The `diff:negative/` tests are the
// deliberately NON-equivalent controls: if the observation collapsed to a
// constant, they would stop diverging and CI would go red.

fn diff_observe(src : String) -> String {
  observe(src)
}

'''


def emit(groups, regressions, negative, out_path):
    lines = [HEADER % group_digest(groups), ""]
    for g in groups:
        lines.append('test "diff: ' + g["name"] + '" {')
        base = g["variants"][0]["src"]
        lines.append("  let base = diff_observe(" + mb_expr(base) + ")")
        for v in g["variants"][1:]:
            lines.append("  assert_eq(diff_observe(" + mb_expr(v["src"]) + "), base)")
        lines.append("}")
        lines.append("")
    for g in regressions.get("groups", []):
        # Frozen, minimized historical divergences. Replay is RELATIVE: the
        # minimized variant must now agree with its base on all four fields.
        # No absolute observation string is baked in, so an engine change to
        # the observation format cannot silently invalidate the corpus.
        base_src = g["base_src"]
        for i, rec in enumerate(g.get("variants", [])):
            lines.append('test "diff: regression/ ' + g["name"] + " / " + str(i) + '" {')
            lines.append("  assert_eq(diff_observe(" + mb_expr(rec["src"]) +
                         "), diff_observe(" + mb_expr(base_src) + "))")
            lines.append("}")
            lines.append("")
    # Negative controls: the pair MUST diverge. These are the guard against a
    # vacuously-passing observation function (e.g. one that always returns "").
    # check_detectors.mjs additionally proves WHICH of the four fields moved.
    for c in negative.get("controls", []):
        lines.append('test "diff:negative/ ' + c["name"] + '" {')
        lines.append("  // detector: " + c["detector"])
        lines.append("  assert_eq(diff_observe(" + mb_expr(c["bad"]) +
                     ") == diff_observe(" + mb_expr(c["src"]) + "), false)")
        lines.append("}")
        lines.append("")
    with open(out_path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines))
    return (len(groups) +
            sum(len(g.get("variants", [])) for g in regressions.get("groups", [])) +
            len(negative.get("controls", [])))


# ---------------------------------------------------------------------------
# Transform-level minimization and frozen regression corpus.
# ---------------------------------------------------------------------------

def minimize(observations, groups):
    """Given {group: [obs per variant]}, isolate the smallest transform label
    set that still disagrees with the base. This is transform-level, not
    source-level delta debugging: it tells you WHICH equivalence rule broke.
    """
    out = {"schema": 1, "groups": []}
    by_name = {g["name"]: g for g in groups}
    for name, obs in sorted(observations.items()):
        g = by_name.get(name)
        if not g or len(obs) != len(g["variants"]):
            print("  skip %s: observation count mismatch" % name, file=sys.stderr)
            continue
        base = obs[0]
        bad = [(i, o) for i, o in enumerate(obs) if o != base]
        if not bad:
            continue
        # Prefer single-transform divergences; they are minimal by construction.
        bad.sort(key=lambda x: (len(g["variants"][x[0]]["labels"]), x[0]))
        best = bad[0]
        i, observation = best
        v = g["variants"][i]
        out["groups"].append({
            "name": name,
            "minimized_labels": v["labels"],
            "base_src": g["variants"][0]["src"],
            "base_observation": base,
            "observation": observation,
            "variants": [{"src": v["src"], "labels": v["labels"],
                          "observation": observation}],
        })
        print("  %-24s divergent transform: %-12s (base=%s, got=%s)" %
              (name, "+".join(v["labels"]), base, observation))
    return out


def load_json(path, fallback):
    if not os.path.exists(path):
        return fallback
    with open(path, encoding="utf-8") as f:
        return json.load(f)


# Node-side four-tuple observation lives in quad_oracle.mjs, shared with
# check_detectors.mjs. Keeping ONE implementation prevents "equivalent" from
# meaning one thing in the generator and another in the CI gate.


def load_oracle_stamp():
    """Read the previously recorded oracle result, if any."""
    if not os.path.exists(DEFAULT_GROUPS):
        return {}
    try:
        with open(DEFAULT_GROUPS, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def verify_oracle(groups):
    """Independently check that every claimed equivalence really holds in a
    reference implementation. This guards against writing a transform that is
    *not* semantics-preserving — the one failure mode a self-consistency
    oracle cannot detect on its own.
    """
    payload = [{"name": g["name"], "srcs": [v["src"] for v in g["variants"]]}
               for g in groups]
    try:
        proc = subprocess.run(
            ["node", QUAD_ORACLE],
            input=json.dumps(payload, ensure_ascii=False),
            text=True, capture_output=True, timeout=180,
        )
    except (OSError, subprocess.TimeoutExpired) as exc:
        print("oracle unavailable:", exc)
        return 1
    print(proc.stdout.strip() or "(no oracle output)")
    if proc.stderr.strip():
        print(proc.stderr.strip()[:2000], file=sys.stderr)
    if proc.returncode != 0:
        return proc.returncode, {}
    try:
        result = json.loads(proc.stdout.strip().splitlines()[-1])
    except (ValueError, IndexError):
        print("oracle output was not JSON", file=sys.stderr)
        return 1, {}
    stamp = {
        "oracle_verified": group_digest(groups),
        "oracle_observations": result.get("total", 0),
        "oracle_divergences": result.get("bad", 0),
        "oracle_node_major": result.get("node_major"),
        "oracle_node": result.get("node"),
    }
    return 0, stamp


def selftest():
    """Verify the equivalence claims at the source level (no MoonBit needed)."""
    problems = []
    for seed in SEEDS:
        for v in variants_for(seed):
            src = v["src"]
            if src.strip() == "":
                problems.append((seed["name"], v["labels"], "empty source"))
            if "\x00" in src:
                problems.append((seed["name"], v["labels"], "NUL in source"))
        if seed["prefix"] and not seed["prefix"].endswith(" "):
            problems.append((seed["name"], [], "prefix must end with whitespace"))
    for p in problems:
        print("  PROBLEM", p)
    if problems:
        return 1
    # Corpus floor: the four-tuple oracle is only convincing at scale.
    groups = build_groups()
    variants = sum(len(g["variants"]) for g in groups)
    if variants < 260:
        problems.append(("corpus", [], "only %d variants (<260)" % variants))
    # Negative controls must be well formed and each must isolate one field.
    negative = load_json(DEFAULT_NEGATIVE, {"controls": []})
    detectors = {"completion", "error", "trace", "global_keys"}
    for c in negative.get("controls", []):
        if c.get("detector") not in detectors:
            problems.append(("negative", [c.get("name")], "unknown detector"))
        if c.get("src") == c.get("bad"):
            problems.append(("negative", [c.get("name")], "src == bad"))
    if len(negative.get("controls", [])) != len(detectors):
        problems.append(("negative", [], "one control per detector required"))
    # Minimizer self-check: a synthetic single-transform divergence must be
    # isolated to exactly that transform and produce a replayable record.
    obs = {g["name"]: ["BASE"] * len(g["variants"]) for g in groups}
    first = groups[0]
    obs[first["name"]][1] = "DIVERGED"
    mini = minimize(obs, groups)
    if len(mini.get("groups", [])) != 1:
        problems.append(("minimizer", [], "did not isolate one group"))
    else:
        rec = mini["groups"][0]
        if rec["minimized_labels"] != first["variants"][1]["labels"]:
            problems.append(("minimizer", [], "wrong minimized label set"))
        if len(rec["variants"]) != 1 or not rec.get("base_src"):
            problems.append(("minimizer", [], "record is not replayable"))
    if problems:
        for x in problems:
            print("  PROBLEM", x)
        return 1
    print("selftest OK: %d seeds, %d variants, %d detectors, minimizer OK, digest %s" %
          (len(SEEDS), variants, len(negative["controls"]),
           group_digest(groups)))
    return 0


def main():
    ap = argparse.ArgumentParser(description="metamorphic differential self-test for js.mb")
    ap.add_argument("--emit", default=None)
    ap.add_argument("--list", action="store_true")
    ap.add_argument("--minimize", default=None)
    ap.add_argument("--selftest", action="store_true")
    ap.add_argument("--verify-oracle", action="store_true")
    ap.add_argument("--check-only", action="store_true",
                    help="CI mode: re-run the Node oracle without rewriting groups.json")
    args = ap.parse_args()

    groups = build_groups()
    if args.selftest:
        return selftest()
    if args.verify_oracle:
        rc, stamp = verify_oracle(groups)
        if rc == 0 and stamp:
            existing = load_oracle_stamp()
            if args.check_only:
                # A green CI must re-run the reference oracle, not trust a
                # stamp baked into the repository before the push.
                if existing.get("oracle_verified") != stamp["oracle_verified"]:
                    print("ORACLE DRIFT: checked-in", existing.get("oracle_verified"),
                          "!= recomputed", stamp["oracle_verified"], file=sys.stderr)
                    return 1
                if existing.get("oracle_observations") != stamp["oracle_observations"]:
                    print("ORACLE COUNT DRIFT", file=sys.stderr)
                    return 1
                if existing.get("oracle_node_major") != stamp["oracle_node_major"]:
                    print("ORACLE NODE DRIFT", file=sys.stderr)
                    return 1
                print("CI re-verification OK: %s, %d four-tuple observations, 0 divergences" %
                      (stamp["oracle_verified"], stamp["oracle_observations"]))
                return 0
            existing.update(stamp)
            with open(DEFAULT_GROUPS, "w", encoding="utf-8") as f:
                json.dump({"corpus_digest": group_digest(groups),
                           "groups": groups, **existing},
                          f, ensure_ascii=False, indent=1)
                f.write("\n")
            print("oracle stamp written:", DEFAULT_GROUPS,
                  "observations:", stamp["oracle_observations"])
        return rc
    if args.list:
        for g in groups:
            print("== %s (%d variants)" % (g["name"], len(g["variants"])))
            for i, v in enumerate(g["variants"]):
                print("  %2d %-12s %s" % (i, "+".join(v["labels"]),
                                          json.dumps(v["src"], ensure_ascii=False)))
        return 0
    if args.minimize:
        observations = load_json(args.minimize, None)
        if observations is None:
            print("missing observations file", file=sys.stderr)
            return 1
        result = minimize(observations, groups)
        with open(DEFAULT_REGRESSIONS, "w", encoding="utf-8") as f:
            json.dump(result, f, ensure_ascii=False, indent=1)
            f.write("\n")
        print("regression corpus written:", DEFAULT_REGRESSIONS)
        return 0

    regressions = load_json(DEFAULT_REGRESSIONS, {"schema": 1, "groups": []})
    negative = load_json(DEFAULT_NEGATIVE, {"controls": []})
    digest = group_digest(groups)
    stamp = load_oracle_stamp()
    if stamp.get("oracle_verified") != digest or stamp.get("oracle_divergences", 1) != 0:
        print("REFUSING to emit: the corpus changed (or was never oracle-verified).",
              file=sys.stderr)
        print("Run `python3 tools/diff/metamorphic.py --verify-oracle` first; an",
              file=sys.stderr)
        print("unverified 'equivalence' transform would silently weaken the harness.",
              file=sys.stderr)
        return 1
    with open(DEFAULT_GROUPS, "w", encoding="utf-8") as f:
        json.dump({"corpus_digest": digest, "groups": groups,
                   "oracle_verified": stamp["oracle_verified"],
                   "oracle_observations": stamp["oracle_observations"],
                   "oracle_node_major": stamp.get("oracle_node_major"),
                   "oracle_node": stamp.get("oracle_node"),
                   "oracle_divergences": 0},
                  f, ensure_ascii=False, indent=1)
        f.write("\n")
    n = emit(groups, regressions, negative, args.emit or DEFAULT_GENERATED)
    print("emitted %d difference tests -> %s" % (n, args.emit or DEFAULT_GENERATED))
    print("corpus digest:", group_digest(groups),
          "variants:", sum(len(g["variants"]) for g in groups),
          "frozen regressions:", len(regressions.get("groups", [])),
          "negative controls:", len(negative.get("controls", [])))
    return 0


if __name__ == "__main__":
    sys.exit(main())
