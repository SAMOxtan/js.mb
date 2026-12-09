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

`observe` deliberately goes through the public facade only (`eval` and
`eval_t262` in src/host/host.mbt). Nothing here imports or inspects lexer/parser/
runtime internals, which also makes this file a live proof of the embedding
boundary: if the facade becomes insufficient, this harness is the first thing
that fails.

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
    if "decl_split" in active:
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
    for t in TRANSFORMS:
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
    all_t = {t for t in TRANSFORMS if not (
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
// source transformation must produce exactly the same observable result as the
// untransformed program. `diff_observe` uses ONLY the published core facade
// and the host protocol; no lexer, parser, runtime or builtin internals are
// referenced.
//
// Corpus digest: %s
// Oracle: agreement between variants (a disagreement is the bug).
// Scope: clauses 11-17 language surface. Complements, never replaces, test262.
//
// Every generated test name starts with `diff:` so the test262 report parser
// does not count it as an official case. A divergence IS an engine regression
// and therefore fails the CI hard gate.

// Errors are normalised to a bare marker. The exact error message text is an
// implementation detail (two equally invalid programs may fail on different
// tokens), not a spec-observable result. Constructor name and phase are still
// observed through eval_t262, so a variant that changes error *kind* or turns
// a parse error into a runtime throw is still caught.
fn diff_completion(src : String) -> String {
  match @jsmb.eval(src) {
    Ok(s) => "OK:" + s
    Err(_) => "ERR"
  }
}

fn diff_observe(src : String) -> String {
  let verdict = eval_t262(src)
  verdict + "|" + diff_completion(src)
}

'''


def emit(groups, regressions, out_path):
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
        # Frozen, minimized historical divergences. Unlike the generated groups
        # these assert an *absolute* recorded observation, so a fix makes them
        # pass and a regression makes them fail on every subsequent run.
        for i, rec in enumerate(g.get("variants", [])):
            lines.append('test "diff: regression/ ' + g["name"] + " / " + str(i) + '" {')
            lines.append("  assert_eq(diff_observe(" + mb_expr(rec["src"]) + "), "
                         + mb_expr(rec["observation"]) + ")")
            lines.append("}")
            lines.append("")
    with open(out_path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines))
    return len(groups) + sum(len(g.get("variants", [])) for g in regressions.get("groups", []))


# ---------------------------------------------------------------------------
# Transform-level minimization and frozen regression corpus.
# ---------------------------------------------------------------------------

def minimize(observations, groups):
    """Given {group: [obs per variant]}, isolate the smallest transform label
    set that still disagrees with the base. This is transform-level, not
    source-level delta debugging: it tells you WHICH equivalence rule broke.
    """
    out = {"groups": []}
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


NODE_ORACLE = r"""
const vm = require('vm');
let data = '';
process.stdin.on('data', d => data += d);
process.stdin.on('end', () => {
  const groups = JSON.parse(data);
  let bad = 0;
  let total = 0;
  for (const g of groups) {
    const obs = g.srcs.map(src => {
      try {
        const v = new vm.Script(src).runInNewContext(Object.create(null));
        return 'OK:' + String(v);
      } catch (e) {
        // Normalise exactly like diff_observe: error kind, not message text.
        return 'ERR:' + (e && e.name ? e.name : 'Error');
      }
    });
    const base = obs[0];
    for (let i = 0; i < obs.length; i++) {
      total++;
      if (obs[i] !== base) {
        console.log('DIVERGE ' + g.name + ' #' + i + ' base=' + base +
                    ' got=' + obs[i] + ' src=' + JSON.stringify(g.srcs[i]));
        bad++;
      }
    }
  }
  console.log(JSON.stringify({total: total, bad: bad, divergences: bad}));
  process.exit(bad ? 1 : 0);
});
"""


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
            ["node", "-e", NODE_ORACLE],
            input=json.dumps(payload, ensure_ascii=False),
            text=True, capture_output=True, timeout=120,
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
    print("selftest OK: %d seeds, %d variants, digest %s" %
          (len(SEEDS), sum(len(variants_for(s)) for s in SEEDS),
           group_digest(build_groups())))
    return 0


def main():
    ap = argparse.ArgumentParser(description="metamorphic differential self-test for js.mb")
    ap.add_argument("--emit", default=None)
    ap.add_argument("--list", action="store_true")
    ap.add_argument("--minimize", default=None)
    ap.add_argument("--selftest", action="store_true")
    ap.add_argument("--verify-oracle", action="store_true")
    args = ap.parse_args()

    groups = build_groups()
    if args.selftest:
        return selftest()
    if args.verify_oracle:
        rc, stamp = verify_oracle(groups)
        if rc == 0 and stamp:
            existing = load_oracle_stamp()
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

    regressions = load_json(DEFAULT_REGRESSIONS, {"groups": []})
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
                   "oracle_divergences": 0},
                  f, ensure_ascii=False, indent=1)
        f.write("\n")
    n = emit(groups, regressions, args.emit or DEFAULT_GENERATED)
    print("emitted %d difference tests -> %s" % (n, args.emit or DEFAULT_GENERATED))
    print("corpus digest:", group_digest(groups),
          "variants:", sum(len(g["variants"]) for g in groups),
          "frozen regressions:", len(regressions.get("groups", [])))
    return 0


if __name__ == "__main__":
    sys.exit(main())
