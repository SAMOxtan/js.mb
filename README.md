# js.mb — JavaScript engine in MoonBit

A tree-walking JavaScript interpreter written in **MoonBit** (latest toolchain:
`moon 0.1.20261207 / moonc v1.0.0-rc2`), with **zero third-party dependencies** —
no mooncakes packages, no npm packages, no FFI, and no third-party GitHub Actions.

It targets **ECMA-262 17th edition (ECMAScript 2026, June 2026)**. The lexer,
parser, value model, prototype chain, closures, control flow, classes and
intrinsics cover the core language; the repository has completed a **clauses
1–10 alignment pass** against the normative HTML edition, followed by a
**clauses 11–17 language-grammar alignment pass** verified against the official
tc39/test262 suite (1436 emitted cases, 100% passing; see below), plus a
**clause 8 Syntax-Directed Operations alignment pass** (Scope Analysis,
Function Name Inference, AssignmentTargetType; see the dedicated section).
Clauses 18–29 (built-ins, modules and host integration) remain out of scope.

## Architecture (high cohesion, low coupling)

```
src/lexer/     token.mbt  lexer.mbt  views.mbt
                 │ narrow String-based view API (token_kind/text/number/...)
src/core/      ast.mbt      syntax tree (ES5..ES2022 nodes)
               parser.mbt   recursive descent + Pratt expressions
               value.mbt    values, arena, property access, coercions
               builtins.mbt prototypes & global objects
               native_dispatch.mbt  intrinsics (isolated from evaluator)
               interp.mbt   evaluator, calls, classes, control flow
               engine.mbt   public facade: eval : String -> Result[String,String]
src/cli/       main.mbt     executable smoke test
```

Layering rules:

- The syntax layer never pattern-matches a lexer constructor; it only calls the
  narrow `views.mbt` accessors. Replacing the token representation does not
  touch the parser.
- Runtime state lives in an arena (`RT`) referenced by integer ids; all mutable
  state is held in `Map`/`Array` references, so struct copies share state.
- Native functions are dispatched by name from one isolated file; the evaluator
  knows nothing about how `Array.prototype.map` or `JSON.stringify` work.
- The public surface is one function taking a `String` and returning a
  `Result[String, String]`. Embedding the engine requires no MoonBit type
  from this module.

## Toolchain / official syntax alignment

Verified against `moon 0.1.20261207` + `moonc v1.0.0-rc2` on CI:

- **`expr?` is not a Result propagation operator on the current toolchain.**
  The current official docs describe `match` / `unwrap` / `map` / `bind` for
  `Result` and `raise` / `noraise` / `try … catch … noraise` for error handling.
  All error propagation here uses explicit
  `match call { Ok(v) => v; Err(e) => return Err(e) }`.
- `match` arms are separated by `;` (or a newline), never `,`.
- MoonBit keywords cannot be identifiers: `guard`, `test`, `catch`, `of` are
  renamed to `hops`, `test_expr`, `catch_clause`, `is_of` throughout the code.
- Module manifests use the current `moon.mod` / `moon.pkg` DSL, not the
  legacy `.json` files.

`probe/` is an independent syntax-probe module (`cd probe && moon check`)
containing the verified official patterns and documentation of the removed
`?` syntax. It is not part of the engine module.

## ECMA-262 17th edition (ES2026): clauses 1–10

Normative source: the official HTML edition at
<https://262.ecma-international.org/17.0/>, with the ES2026 snapshot at
<https://tc39.es/ecma262/2026/multipage/> used for per-clause reading. The
official PDF table of contents confirms the 1–10 clause structure
(Scope → Ordinary and Exotic Objects Behaviours).

`src/core/spec_wbtest.mbt` holds the alignment tests. Each test quotes the
official EXAMPLE/NOTE verbatim where one exists; otherwise it asserts the
deterministic result of the cited algorithm. Official examples executed as
tests include 5.1.1 Note 1 (`eval` parses the same String twice), and clause
9's `function f() { eval("var x; x = (delete x, 0);"); }` is quoted as the
DeleteBinding illustration. Algorithm-level assertions cover 5.2.4, 5.2.6,
6.1.6.1, 6.1.6.1.20, 7.1.4.1, 7.2.9, 7.2.10, 7.2.13/14, 7.3.12, 8.2/8.3/8.6.4,
9.1/9.3/9.4, 10.1 and 10.4.2/10.4.3.

| Clause | What was aligned | Landing point |
| --- | --- | --- |
| 1–4 | Version and conformance target explicitly declare the 17th edition; the conformance boundary is documented below | `version()`, README |
| 5 | Completion Records (`Ok`/`Err(Flow)`), `?` shorthand documented, `floor` semantics | `spec_ops.mbt`, `spec_wbtest.mbt` |
| 6 | Eight language types via `spec_type`, `+0`/`-0`/`NaN`/`±Infinity`, `Number::toString`, SameValue | `value.mbt`, `spec_ops.mbt` |
| 7 | `ToNumber(StringNumericLiteral)`, `ToIntegerOrInfinity`, SameValue/SameValueZero, IsLooselyEqual, HasOwnProperty | `spec_ops.mbt`, `native_dispatch.mbt` |
| 8 | Post-parse Early Errors: duplicate lexical names, `const` without initializer, duplicate/undefined labels, invalid assignment targets | `spec_semantics.mbt`, `spec_check.mbt`, `parser.mbt` |
| 9 | Global/declarative Environment Records, immutable bindings, `globalThis`, Realm/Execution Context naming | `value.mbt`, `builtins.mbt`, `interp.mbt` |
| 10 | `[[GetPrototypeOf]]`, `[[SetPrototypeOf]]`, `[[IsExtensible]]`, `[[PreventExtensions]]`, `[[OwnPropertyKeys]]`; Array/String exotic keys | `value.mbt`, `spec_ops.mbt`, `native_dispatch.mbt` |

Not aligned in this pass (explicitly out of scope): full Property Descriptor
records (6.2.6), Reference Records (6.2.5), private environments (9.2),
Jobs/Agents and agent clusters (9.5–9.8), module environment records
(9.1.1.5), user-defined `Proxy` (28), and the complete invariant set of
10.1.6 `[[DefineOwnProperty]]`. Clauses 11–17 now carry official test262
evidence for source text, lexical grammar, directives, literals, identifiers,
ASI and statements; the remaining gaps are the 13–17 runtime-semantics items
in the P2–P4 table below.

## Clause 8 Syntax-Directed Operations (static semantics)

This pass touches only `src/core/parser.mbt`, `ast.mbt`, `spec_check.mbt`,
`spec_semantics.mbt`, `spec_wbtest.mbt` and `tools/`, so it stays orthogonal
to the in-progress clauses 18–27 builtin branch.

Implemented against the official ES2026 multipage text:

| Clause | What was aligned |
| --- | --- |
| 8.2.1 / 8.2.3 | `BoundNames` of patterns and FormalParameters; `IsConstantDeclaration` |
| 8.2.4 / 8.2.5 | `LexicallyDeclaredNames` of a StatementList; HoistableDeclaration is lexical inside Block / FunctionBody / CaseBlock |
| 8.2.6 / 8.2.10 / 8.2.11 | `VarDeclaredNames` recurses into Block / Catch / Finally / Switch but not into a function body; `TopLevelVarDeclaredNames` / `TopLevelVarScopedDeclarations` at Script level |
| 8.3 | Duplicate / undefined break & continue labels (pre-existing) |
| 8.4.1–8.4.3 | `HasName`, `IsFunctionDefinition`, `IsAnonymousFunctionDefinition` (query operations; NamedEvaluation is runtime, P2) |
| 8.6.4 | `AssignmentTargetType`: `simple` targets for `=` and UpdateExpression; ArrayLiteral / ObjectLiteral AssignmentPattern only as LHS of `=`; rest element must be last |

The normative Block Early Errors are quoted verbatim in `spec_check.mbt`:

> It is a Syntax Error if the LexicallyDeclaredNames of StatementList contains any duplicate entries.
> It is a Syntax Error if any element of the LexicallyDeclaredNames of StatementList also occurs in the VarDeclaredNames of StatementList.

This is why `let x; { var x; }` and `{ function f(){} var f; }` are rejected
while `var f; function f(){}` and `{ let x; { let x; } }` are accepted. All 32
parse-phase assertions in `spec_wbtest.mbt` were cross-checked against a
reference implementation's parse phase before being written.

**Explicitly not in this pass**: 8.5 `Contains` / `ComputedPropertyContains`
(needs grammar-parameter context), 8.6.5 `PropName` (duplicate `__proto__`
Early Error), duplicate parameter names in strict mode, and 8.4.5 NamedEvaluation
(runtime semantics). Also, 8.6.4 now *accepts* destructuring assignment
targets statically; evaluating an AssignmentPattern still belongs to the P2
runtime layer, so `({a} = o)` currently reaches a runtime `ReferenceError`
rather than a spec result. That gap is recorded, not hidden.

## test262 conformance (clauses 11–17)

The repository now runs the **official** tc39/test262 suite rather than
hand-written examples. See `tools/t262/SOURCE.md` for provenance: 835 verbatim
official files at commit `d13898713a32f2078d86b3248e03c3dd5bd8fbcd`
(2026-12-08), covering `harness/`, `asi`, `directive-prologue`, `white-space`,
`line-terminators`, `comments`, `reserved-words`, `future-reserved-words`,
`identifiers`, `literals/{string,numeric}` and `punctuators`.

`tools/t262/run.py` implements the `INTERPRETING.md` contract for this subset:
frontmatter parsing, strict/noStrict double runs, `sta.js` + `assert.js` realm
injection, `negative.phase` mapping and feature/goal skips. The engine exposes
`eval_t262(src)` returning `OK` or `THROW:<Constructor>:<parse|runtime>`, with
parse-phase errors decided **before** evaluation. Cases are compiled into
`src/core/t262_generated_wbtest.mbt` and executed one-per-fresh-realm by
`moon test`; the CI step `Test262 conformance report and gate` writes
`tools/t262/REPORT.md` with the per-directory pass rate and fails the build if
any non-test262 engine regression test breaks.

**Result (2026-12-09): 1436 / 1436 emitted official cases pass (100%)**, every
one of the 11 directories at 100%, and all 1476 `moon test` cases (1436 test262
+ 40 engine regression tests) green. This is a measured baseline over the
emitted subset, not a claim of full conformance: 90 expanded cases remain
explicit skips (Unicode property tables, private class fields, raw/module
goals, missing includes). The remaining 11–17 gaps, in the order they must be
fixed, are:

| Phase | Scope | Blocking work |
| --- | --- | --- |
| DONE | 11.2 / 12.10 / 12.7 / 12.9 | ASI three rules with `nl_before`, directive prologue + strict mode, Unicode identifier ranges, literal MV/SV/TV/TRV early errors — all emitted official cases pass |
| P2 | 13 / 14 / 16.1 | Reference Record + GetValue/PutValue, Completion Record with `UpdateEmpty`, TDZ slots, `var` hoisting, `GlobalDeclarationInstantiation`, iteration protocol |
| P3 | 15 / 9.5 | property descriptors, private names/super, generator trampoline, microtask jobs |
| P4 | 16.2 / 17 | module parse/link/evaluate three phases, Annex B switches |

Full `test262` compliance additionally requires `test/built-ins`, `$262` host
hooks, a real RegExp engine, `Proxy`, typed arrays, `Date`/`Intl` and
arbitrary-precision `BigInt` — none of which are in scope for 11–17 alone.

## Metamorphic differential self-test (P0)

The official suite asserts *correctness*; `tools/diff/metamorphic.py` asserts
*self-consistency*. For each of 11 language-layer seed programs it applies
semantics-preserving source transformations (parenthesising, numeric/string
spelling, whitespace, comments with and without a LineTerminator, ASI at EOF,
strict-mode prefix, and their conjunction) and requires every variant to
produce the identical observation. Four transforms came with the clause-8 pass:
`decl_split` (8.2.7 initializer is a runtime BindingInitialization),
`empty_stmt` / `empty_block`, and `hoist` (8.2.11 TopLevelVarScopedDeclarations).
That is **122 variants** across 11 seeds. The oracle is the disagreement itself, so
it catches the class of bug a single execution path can be consistently wrong
about — the reason Lumen differentials its three execution tiers.

`diff_observe` uses **only** `eval` / `eval_t262`. No lexer, parser, runtime or
builtin internals are imported, which makes the harness a live proof of the
embedding boundary. The corpus deliberately excludes all built-in objects and
host globals, so it stays orthogonal to the in-progress clauses 18–27 work and
acts as a regression guard when that branch lands. This complements test262; it
does not replace it, since two equally wrong variants still agree.

`--verify-oracle` independently replays all 122 variants in a reference
implementation and requires zero divergences, so an incorrectly advertised
"equivalence" transform fails before it can silently weaken the harness.
It writes an oracle stamp (corpus digest + observation count) into
`groups.json`, and **`--emit` refuses to regenerate the MoonBit tests unless
that stamp matches the current corpus**. Changing any seed or transform
without re-running the oracle is therefore a hard failure, not a silent
weakening. The stamp is also printed in every conformance report.
Current result: `{"total":122,"bad":0,"divergences":0}`.

```sh
python3 tools/diff/metamorphic.py --selftest          # source-level checks
python3 tools/diff/metamorphic.py --verify-oracle     # Node cross-check
python3 tools/diff/metamorphic.py --list              # inspect every variant
python3 tools/diff/metamorphic.py --emit src/core/diff_generated_wbtest.mbt
python3 tools/diff/metamorphic.py --minimize observations.json
```

Divergences are reported separately in `tools/t262/REPORT.md` and **do** fail
the CI hard gate. `regressions.json` freezes minimized historical divergences
as absolute observations, replayed on every run.

## Skip inventory gate (P0)

`tools/t262/skip_baseline.json` freezes the path-level inventory of all 90
explicit skips, grouped by the missing capability (`module-goal`, `raw-goal`,
`missing-include`, `unicode-property-tables+private-class-fields`, …). The
existing CI step `Verify official test262 snapshot` now also verifies this
inventory: adding or removing a skip, or shrinking the runnable/emitted count,
fails the build until `--update-skip-baseline` is run deliberately. Otherwise
a failing case could be reclassified as a skip, shrinking the pass-rate
denominator while the report still reads 100%.

## Harness integrity gate (P0)

Two more failure modes are now hard failures of `run.py --verify` (already a
CI step) and of the conformance report:

- **Generated-file integrity** — `t262_generated_wbtest.mbt` must contain
  exactly `emitted` `test "t262:` declarations, and
  `diff_generated_wbtest.mbt` exactly the number of corpus groups plus frozen
  regressions. `groups.json` must carry a matching oracle stamp with zero
  divergences. Deleting or truncating a generated file can no longer leave a
  green "100%" behind.
- **Runtime denominator** — `moon test`'s `Total tests: N` must be at least
  `emitted`. A branch with only 222 self-tests while the manifest declares
  1436 official cases now fails the hard gate with
  `CONFORMANCE DENOMINATOR MISMATCH`, instead of reporting 1436/1436 from a
  log that contains no official cases at all.

This matters for integration: a long-lived feature branch forked before the
test262 harness existed will legitimately report "222/222 passed" on its own
CI, because it never had the generated cases. Merging such a branch must keep
`main`'s `ci.yml` steps (`Verify official test262 snapshot` + `Test262
conformance report and gate`) — the feature branch's CI is a reduced workflow
with no conformance gate. Otherwise all four gates silently disappear.

## Build & test

```sh
moon check
moon build
moon test
moon run src/cli
```

## CI

`.github/workflows/ci.yml` runs on every push to `main`:

1. Rebuilds the source tree from the authenticated GitHub Git Data API (no
   checkout action, no third-party action).
2. Installs the official MoonBit toolchain via `cli.moonbitlang.com`.
3. `moon fmt` → `moon check` → `moon build` → `moon test` → `moon run src/cli`.
4. On every run, publishes full command output to the `ci-status` branch
   (`ci-diag.txt`) so check/test output stays inspectable through the API.

## Coverage

Implemented and unit-tested (see `src/core/core_wbtest.mbt`,
`src/lexer/lexer_wbtest.mbt`):

- ES5 core: literals, variables, operators, coercion, `==`/`===`, functions,
  closures, `this`, prototypes, `new`, `instanceof`, `in`, `delete`, `typeof`,
  `if`/`for`/`while`/`do`/`switch`, `try`/`catch`/`finally`, labeled break,
  arrays and objects, `arguments`, getters as methods.
- ES2015–ES2022 syntax: `let`/`const`, arrow functions, default/rest/spread
  parameters, template literals with substitutions, destructuring (array,
  object, defaults, rest), computed/shorthand properties, `for-of`/`for-in`,
  classes with `extends`, static members, class fields and static blocks,
  optional chaining, nullish coalescing, logical assignment, exponentiation,
  `BigInt`/`Symbol` literals, `async`/`await` (simplified), `async` functions.
- Punctuators/lexemes through ES2022: numeric separators, binary/octal/hex,
  `>>>`, `??=`, `&&=`, `||=`, `**=`, `?.`, `#private` names, block comments,
  `\u{...}` escapes.
- Intrinsics: Object, Array (+~25 prototype methods), String (+~25 methods),
  Number, Boolean, Function, Math, JSON, console, Error family, Symbol,
  BigInt, Map/Set (simplified), Promise (simplified), Reflect (partial),
  RegExp (simplified), `parseInt`/`parseFloat`/`isNaN`/`isFinite`, `eval`.

## Deliberate limitations

This is a **core-language reference implementation**, not a test262-conformant
production engine. The following are parsed but simplified or not implemented:

- **Generators / `yield`**: parsed, evaluate to `undefined`; no iterator protocol.
- **Promise**: `then`/`catch`/`finally` run synchronously; there is no real
  microtask queue, job scheduling or rejection tracking. `async`/`await` resolve
  immediately.
- **ES modules**: `import`/`export`/dynamic `import` are not implemented.
- **Meta-programming**: no `Proxy`; `Reflect` covers only get/set/has/
  deleteProperty/ownKeys; no property descriptors, accessors (`get`/`set`
  declarations are treated as plain methods) or `Symbol.toPrimitive` hooks.
- **RegExp**: literal syntax is accepted but matching is plain substring
  search; flags, groups, quantifiers and backreferences are not implemented.
- **ASI**: semicolons are optional, but there is no line-based automatic
  semicolon insertion; `return` followed by a newline needs an explicit value
  on the same line.
- **Standard library**: `Date`, `Intl`, typed arrays, `WeakMap`/`WeakSet`,
  full `Error` stacks, `globalThis` exhaustive bindings, and many prototype
  methods are absent. `BigInt` arithmetic is not arbitrary precision.
- **Completion values**: `eval` returns the value of the last top-level expression
  statement; completion values from nested blocks (e.g. the last expression of a
  `catch` block) are not propagated. Use an explicit variable instead.
- **Strict mode / edge semantics**: no strict mode, no `with`, no tail calls,
  no precise IEEE-754 corner cases, no labelled `continue`, `super`, or
  private-field access checks. `var` uses block-ish scoping rather than
  function hoisting.

- **ES2026 clauses 1–10 scope**: the alignment above is structural and
  algorithmic, not conformance-level. Realm records (9.3), Jobs/Agents
  (9.5/9.6), module environment records (9.1.1.5), Property Descriptors
  (6.2.6), Reference Records (6.2.5), `Proxy` (28), and the full
  `[[DefineOwnProperty]]` invariants (10.1.6) are not implemented. Clauses
  11–29 are not yet aligned clause-by-clause.

## License

AGPL-3.0-only (inherited from the repository's LICENSE).
