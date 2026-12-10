# js.mb — JavaScript engine in MoonBit

A tree-walking JavaScript interpreter written in **MoonBit** (latest toolchain:
`moon 0.1.20261207 / moonc v1.0.0-rc2`), with **zero third-party dependencies** —
no mooncakes packages, no npm packages, no FFI, and no third-party GitHub Actions.

It targets **ECMA-262 17th edition (ECMAScript 2026, June 2026)**. The layers
cover, in order: a **clauses 1–10 alignment pass** against the normative HTML
edition; a **clause 8 Syntax-Directed Operations pass** (Scope Analysis,
Function Name Inference, AssignmentTargetType); a **clauses 11–17 language-grammar
pass** verified against official tc39/test262 (1437 emitted cases, 100% passing);
a **complete 16.2 module-graph pass** (ParseModule → Link → Evaluate, top-level
await, Module Namespace Exotic Objects, dynamic `import()` and `import.meta`)
verified against Node `vm.SourceTextModule` on 56 whole-module-graph four-tuple
cases; and **clauses 19–27 standard built-ins** in clause-isolated `chNN_*.mbt`
modules. Agents/Job scheduling beyond the Promise microtask queue and host
integration remain out of scope — see "Deliberate limitations".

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
               completion.mbt  6.2.4 Completion Record / UpdateEmpty
               envrec.mbt     9.1 Environment Records (incl. 9.1.1.5 module bindings)
               module_syntax.mbt   16.2.1.1 early errors / HasTopLevelAwait
               module_record.mbt   records + registry + declaration instantiation
               module_link.mbt     Link / ResolveExport / namespace exotic object
               module_eval.mbt     Evaluate / TLA state machine / dynamic import
               engine.mbt   published facade: EvalOutcome / eval / evaluate
src/host/      host.mbt     host policy: Script / Module test262 protocols,
                            four-tuple observation, microtask policy;
                            generated conformance suites live here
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
- The core publishes a small, closed surface: `eval` / `eval_with_output` /
  `version` for the CLI, and `evaluate` returning a structured `EvalOutcome`
  for hosts. No `RT`, `Env`, `Value` or `Flow` crosses the boundary.
- The host package is a **second consumer**, not a second implementation: it
  translates `EvalOutcome` into the test262 protocol and decides when to drain
  the Promise job queue. The core knows nothing about test262, and the host
  knows nothing about parsing or evaluation. `src/host/host_wbtest.mbt` is a
  live proof that the boundary holds.
- The dependency graph is a strict DAG: `lexer <- core <- {cli, host}`.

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

This pass is confined to `src/core/parser.mbt`, `ast.mbt`, `spec_check.mbt`,
`spec_semantics.mbt`, `spec_wbtest.mbt` and `tools/`; the built-in layers in
`chNN_*.mbt` never import these static-semantics helpers.

Implemented against the official ES2026 multipage text:

| Clause | What was aligned |
| --- | --- |
| 8.2.1 / 8.2.3 | `BoundNames` of patterns and FormalParameters; `IsConstantDeclaration` |
| 8.2.4 / 8.2.5 | `LexicallyDeclaredNames` of a StatementList; HoistableDeclaration is lexical inside Block / FunctionBody / CaseBlock |
| 8.2.6 / 8.2.10 / 8.2.11 | `VarDeclaredNames` recurses into Block / Catch / Finally / Switch but not into a function body; `TopLevelVarDeclaredNames` / `TopLevelVarScopedDeclarations` at Script level |
| 8.3.1–8.3.3 | Duplicate / undefined break & continue labels |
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
`src/host/t262_generated_wbtest.mbt` and executed one-per-fresh-realm by
`moon test`; the CI step `Test262 conformance report and gate` writes
`tools/t262/REPORT.md` with the per-directory pass rate and fails the build if
any non-test262 engine regression test breaks.

`eval_t262(src)` returns `OK` or `THROW:<Constructor>:<phase>` for Script
cases; module-goal cases are dispatched through `eval_t262_module(src)`, which
runs the real 16.2 graph in a fresh Realm. Link failures are `resolution`
phase, evaluation failures `runtime`, parse failures `parse`.

**Result (2026-12-09): 1437 / 1437 emitted official cases pass (100%)** — 1436
Script cases plus the snapshot's single Module-goal case — and all 1947
`moon test` cases are green (1437 official + 56 whole-graph four-tuple cases
+ engine regression tests). This is a measured baseline over the emitted
subset, not a claim of full conformance: 89 expanded cases remain explicit
skips (Unicode property tables / private class fields, raw goal, missing
includes). Module goals are no longer skipped.

Full `test262` compliance additionally requires `test/built-ins`, `$262` host
hooks, a real RegExp engine, `Proxy`, typed arrays, `Date`/`Intl` and
arbitrary-precision `BigInt` — none of which are in scope for 11–17 alone.

## Metamorphic differential self-test (P0 / four-tuple P2-S8)

The official suite asserts *correctness*; `tools/diff/metamorphic.py` asserts
*self-consistency*. For each of 31 language-layer seed programs it applies
semantics-preserving source transformations (parenthesising, numeric/string
spelling, whitespace, comments with and without a LineTerminator, ASI at EOF,
strict-mode prefix, and their conjunction) and requires every variant to
produce the identical four-tuple observation. Four transforms came with the
clause-8 pass: `decl_split` (8.2.7 initializer is a runtime
BindingInitialization), `empty_stmt` / `empty_block`, and `hoist`
(8.2.11 TopLevelVarScopedDeclarations). That is **345 variants** across 31
seeds, covering P2's completion values, References, TDZ, destructuring,
NamedEvaluation, descriptors and loop/switch V accumulation.

One `@jsmb.evaluate` call in `src/host/host.mbt` yields all four observables —
**completion value | thrown error | side-effect trace | final global keys** —
so there is no second-evaluation window in which state could differ. Error
message *text* is discarded (two equally invalid programs may fail on
different tokens); constructor name and phase are retained. `diff_observe`
uses **only** the core facade and host protocol, which makes the harness a
live proof of the embedding boundary.

Four deliberately non-equivalent **negative controls**
(`tools/diff/negative_controls.json`) each change exactly one field.
`check_detectors.mjs` asserts which field moved, and the generated
`diff:negative/` tests assert that the pair diverges. An observation function
that collapsed to a constant would make every group pass — these controls
are what make the four-tuple corpus non-vacuous.

`--verify-oracle` replays all 345 variants through Node's four-tuple oracle
(`quad_oracle.mjs`, the single source of truth) and requires zero
divergences. CI runs `--verify-oracle --check-only` on **every** build: a
stamp committed before the push is not evidence. `--emit` refuses to
regenerate the MoonBit tests unless the stamp matches the current corpus.
Current result: `{"total":345,"bad":0,"divergences":0}`.

```sh
python3 tools/diff/metamorphic.py --selftest          # corpus floor, detectors, minimizer
python3 tools/diff/metamorphic.py --verify-oracle     # Node four-tuple cross-check
python3 tools/diff/metamorphic.py --verify-oracle --check-only   # CI, no write
python3 tools/diff/metamorphic.py --list              # inspect every variant
python3 tools/diff/metamorphic.py --emit src/host/diff_generated_wbtest.mbt
python3 tools/diff/metamorphic.py --minimize observations.json
```

Divergences are reported separately in `tools/t262/REPORT.md` and **do** fail
the CI hard gate. `regressions.json` freezes delta-minimized historical
divergences; each minimized variant is replayed **relatively** against its
base (no absolute observation string is baked in), and every frozen group is
re-verified against the Node four-tuple in CI.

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

- **Generated-file integrity** — `src/host/t262_generated_wbtest.mbt` must contain
  exactly `emitted` `test "t262:` declarations, and
  `diff_generated_wbtest.mbt` exactly the number of corpus groups plus frozen
  regressions. `groups.json` must carry a matching oracle stamp with zero
  divergences. Deleting or truncating a generated file can no longer leave a
  green "100%" behind.
- **Runtime denominator** — `moon test`'s `Total tests: N` must be at least
  `emitted`. A build that silently drops the generated cases fails with
  `CONFORMANCE DENOMINATOR MISMATCH`, instead of reporting 1437/1437 from a
  log that contains no official cases at all.

These gates live in `tools/t262/run.py` and are wired into the two dedicated
CI steps (`Verify official test262 snapshot` and `Test262 conformance report
and gate`). Keeping those two steps in `ci.yml` is what makes the denominator a
controlled asset: reducing the workflow to a plain `moon test` would remove all
four gates at once.

## Modules: complete 16.2 graph (P3)

P3 delivers the whole Module pipeline, not a syntax-only demo. The host owns
the specifier registry (an in-memory `(specifier, source)` table); the core
owns everything normative:

- **ParseModule** (`parser.mbt` / `module_syntax.mbt`): all import/export
  forms, Module Early Errors, `[[HasTopLevelAwait]]`, and the reserved-word
  rule that makes `var await` a parse-time SyntaxError in Module code.
- **Records + registry** (`module_record.mbt`): `ImportEntry` / `ExportEntry`
  / `ModuleRequest` records, idempotent `HostResolveImportedModule`, 9.1.1.5
  Module Environment Records with live indirect bindings, and
  `ModuleDeclarationInstantiation`.
- **Link** (`module_link.mbt`): four-phase `Link` / `InnerModuleLinking` with
  an explicit DFS frame stack, **iterative** `ResolveExport` (monotonic
  `resolveSet`, `ambiguous` vs `null` kept distinct, star cycles transparent),
  `GetExportedNames`, `GetModuleNamespace` and the 10.4.6 namespace exotic
  object (UTF-16 code-unit sorted `[[Exports]]`, `@@toStringTag`, read-only,
  live reads). Link failures roll the whole DFS stack back to `unlinked`, so
  linking is retryable.
- **Evaluate** (`module_eval.mbt`): `Evaluate` / `InnerModuleEvaluation` with
  DFSIndex / DFSAncestorIndex SCC handling, `[[EvaluationError]]` caching
  (evaluation is **not** retryable), the full top-level-await state machine
  (`Async`, `AsyncEvaluation`, `PendingAsyncDependencies`,
  `AsyncParentModules`, `CycleRoot`, `TopLevelCapability` + a `drain_lock`
  ready queue), `ExecuteAsyncModule` fulfil/reject propagation, dynamic
  `ImportCall` resolution and `import.meta` caching.
- **Facades**: `parse_goal_report` (syntax report), `evaluate_module_graph`
  (the single curated graph entry point), `eval_t262_module` (official
  module-goal protocol) and `observe_module_graph` (four-tuple graph
  observation). No module internals are published.

Verification: `tools/module/cases.json` (41 syntax cases) and
`tools/module/graph_cases.json` (56 whole graphs, including 4 negative
graphs) are both single sources of truth. Expectations are derived by Node
`vm.Script` / `vm.SourceTextModule` in `tools/module/oracle.mjs` and
`tools/module/graph_oracle.mjs`, rendered by `tools/module/gen.py` /
`gen_graph.py`, and re-verified on every CI build by `tools/module/verify.py`
and `graph_verify.py`. `src/core/module_graph_wbtest.mbt` asserts the internal
state machine (rollback, error caching, iterative resolution, live bindings)
directly.

## Full-suite test262 gap programme

`tools/t262/run.py` keeps the **frozen 1437-case snapshot** as a regression
baseline. `tools/t262/full_gap.py` is the separate, honest full-suite view: it
consumes the **whole official tree** at commit
`e6c3a0141f64e746b0df54f69dba7cd17791337f` (54,276 test files, 99,014 expanded
executions), never drops a file, and emits stratified execution batches.

**All 29,750 `engine_exec` executions run in ONE GitHub Actions job, in order.**
The workflow downloads the tarball once, then for `b = 0..24` emits batch `b`,
runs `moon test`, and appends its log. No matrix, no 25 separate workflow runs,
no locally baked result. The generated batch file is a CI runtime artifact and
is not committed (25 × 3.8 MB is why the source cannot be one `.mbt` file).

Every expanded execution is assigned exactly one tier, so a missing runner
capability is never misreported as an engine failure:

| Tier | Count | Meaning |
| --- | ---: | --- |
| `engine_exec` | 29,750 | run against the engine; failures are real gaps |
| `feature_gate` | 50,691 | proposal feature detection not wired yet |
| `out_of_scope` | 11,188 | ECMA-402 / annexB / staging / harness self-tests |
| `runner_contract` | 6,701 | `raw` / `async` / `$262` / module fixtures / agent flags |
| `fixture` | 588 | `_FIXTURE` files, not standalone tests |
| `engineering` | 96 | source exceeds the moonc string-literal limit |

`tools/t262/summarize_all.py` reads the combined 25-batch log, checks that
every batch completed (an OOM/SIGTRAP-trapped batch is reported as truncated,
not hidden), deduplicates the failing cases and writes one authoritative
`FULL_GAP_REPORT.md`, `full_failures.json` and the complete gzip inventory.
These failures are **not** CI regressions — they are the implementation
backlog; `run.py` explicitly excludes the `full-gap:` prefix, and
`full_gap.py --verify` pins the reported counts, so a gap cannot be quietly
forgotten.

**The gap is derived inside the workflow, not locally.** The job prints the
full report into the Job Summary and publishes changed assets back. No
`uses:` Action and no PAT are involved — only `curl`, Python stdlib and the
workflow's own `GITHUB_TOKEN`. The job ceiling is 360 minutes (GitHub-hosted
limit is 6 h); the sequential step is capped at 300.

CI re-downloads the public tarball with `curl` (no third-party Action, no PAT)
and re-derives the entire index with `--verify-index`; the pushed manifest
cannot validate itself. Reproduce locally:

```sh
curl -sSL https://codeload.github.com/tc39/test262/tar.gz/e6c3a0141f64e746b0df54f69dba7cd17791337f -o /tmp/t262-full.tar.gz
: > /tmp/jsmb-all-gap.log
for b in $(seq 0 24); do
  echo "=== BATCH $b ===" >> /tmp/jsmb-all-gap.log
  python3 tools/t262/full_gap.py --archive /tmp/t262-full.tar.gz --emit-batch "$b"
  moon test 2>&1 | tee -a /tmp/jsmb-all-gap.log
done
python3 tools/t262/summarize_all.py /tmp/jsmb-all-gap.log
python3 tools/t262/full_gap.py --verify
```

The first full-suite run immediately found a real defect:
`new ArrayBuffer(7 * 1024**5)` used to attempt a multi-piB allocation and
crash the host with OOM. It now follows 6.2.9.1 `CreateByteDataBlock` and throws
`RangeError` instead (`src/core/ch25_structured.mbt`). This is the intended
loop: run the whole suite, read the failing diff, fix the capability, re-run.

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

Implemented and unit-tested (see `src/core/*_wbtest.mbt`,
`src/lexer/lexer_wbtest.mbt`):

- **Lexical grammar (clauses 11–12)**: Unicode identifiers with escapes, the
  full WhiteSpace / LineTerminator set, numeric / string / RegExp literals,
  punctuators, future reserved words, and directive prologues.
- **Automatic semicolon insertion (12.10)**: all three ASI rules plus the
  `[no LineTerminator here]` restrictions for `return`, `throw`, postfix `++`,
  labelled jumps and RegExp literals.
- **Static semantics (clause 8)**: BoundNames, LexicallyDeclaredNames,
  VarDeclaredNames / TopLevelVarDeclaredNames, duplicate labels, break/continue
  targets, AssignmentTargetType, HasName / IsFunctionDefinition /
  IsAnonymousFunctionDefinition, and the Block Early Errors.
- **Strict mode (11.2.2 / 18.2.1)**: function-level directives, direct-eval
  strictness inheritance, unresolvable-reference `ReferenceError`, and
  non-strict `this` substitution.
- **Core language (ES5–ES2022 syntax)**: literals, variables, operators,
  coercion, `==`/`===`, functions, closures, `this`, prototypes, `new`,
  `instanceof`, `in`, `delete`, `typeof`, control flow, labelled break,
  arrays/objects, `arguments`, `let`/`const`, arrow functions, default/rest/
  spread parameters, template literals, destructuring, computed/shorthand
  properties, `for-of`/`for-in`, classes with `extends`, static members, class
  fields and static blocks, optional chaining, nullish coalescing, logical
  assignment, exponentiation, `BigInt`/`Symbol` literals, `async`/`await`.
- **Properties (10.1)**: ordinary object internal methods, accessor
  descriptors via `Object.defineProperty`, `[[Extensible]]` enforcement, and
  Array / String exotic own-property keys.
- **Built-ins (clauses 19–27)**, each in its own module with its own tests:

  | Clause | Coverage |
  | --- | --- |
  | 19 Global Object | `undefined`/`NaN`/`Infinity`, `eval`, `isFinite`/`isNaN`, `parseInt`/`parseFloat`, URI codec |
  | 20 Fundamental Objects | Object / Function / Boolean / Symbol and the Error family |
  | 21 Numbers and Dates | Number (static + prototype), Math, BigInt, Date |
  | 22 Text Processing | String methods and a self-contained backtracking RegExp engine |
  | 23 Indexed Collections | Array methods and the TypedArray family |
  | 24 Keyed Collections | Map / Set / WeakMap / WeakSet with SameValueZero keys |
  | 25 Structured Data | recursive-descent `JSON.parse`, ArrayBuffer / DataView / Atomics |
  | 26 Managing Memory | WeakRef + FinalizationRegistry bookkeeping |
  | 27 Control Abstraction | Promise three-state machine with a real microtask queue; Iterator helpers |

- **Verification**: official test262 runner with a pinned snapshot, a frozen
  skip inventory, a 345-variant four-tuple differential corpus with four
  independent negative controls, and machine-checked CI conformance gates
  (see the sections above and `tools/p2/verify.py`).
- **Modules (16.2, P3)**: the complete graph pipeline is implemented and
  verified: 41 syntax cases, 56 whole-graph four-tuple cases (Node oracle),
  one official module-goal test262 execution, and 0 module-goal skips.
  `conformance.json::module_goal = 1`.

## Deliberate limitations

This is a **core-language + built-ins reference implementation**, not a
test262-conformant production engine. The following are intentional and
deterministic; none of them are silently wrong. The authoritative,
clause-indexed list is [COMPAT.md](COMPAT.md); `conformance.json` is the
machine-checked coverage snapshot (a suite that was not run is `null`,
never "0 failures").

### Language core (clauses 1–18)

- **ES modules (16.2)**: the full pipeline is implemented (linking,
  evaluation, TLA, namespace objects, dynamic import, import.meta). Still
  deferred by design: `import defer` / source phase (needs
  `ModuleRequest.[[Phase]]`), JSON/WASM modules and import attributes (need a
  non-SourceTextModule record), and CommonJS / `node:` resolution (needs FFI
  and filesystem facilities that the zero-dependency constraint forbids).
  See `COMPAT.md` for the clause-indexed list.
- **Generators / `yield`**: parsed, evaluate to `undefined`; there is no
  generator state machine or iterator protocol wire-up.
- **Runtime semantics (13–17)**: P2 implements Completion Records and
  `UpdateEmpty` (6.2.4), Reference Records (6.2.5), Property Descriptors
  (6.2.6), Environment Records with TDZ (9.1), GDI (16.1.5),
  NamedEvaluation (8.4.5), destructuring assignment (8.6.2) and
  Completion-aware statement evaluation for all of clauses 13–14. The
  remaining gaps — the `Result`-shaped expression layer, `for let`
  per-iteration bindings, the full iterator protocol and descriptor
  invariants — are itemised in `COMPAT.md`.
- **Meta-programming**: no user `Proxy`; `Reflect` covers get/set/has/
  deleteProperty/ownKeys; no `Symbol.toPrimitive` hooks; no private class
  fields or full Unicode ID_Start/ID_Continue property tables (these account
  for 82 of the 89 explicit test262 skips).
- **Realm / Agent model**: Realm records (9.3), Agents / Agent Clusters
  (9.6–9.7) and general Jobs (9.5) are not modelled beyond the Promise
  microtask queue; the full `[[DefineOwnProperty]]` invariants (10.1.6) and
  Annex B switches are not implemented.
- **Completion values**: 6.2.4 Completion Records and `UpdateEmpty` are
  implemented in `completion.mbt`; the entire statement layer is the single
  Completion-aware implementation in `stmt_comp.mbt`, and `exec_program`
  consumes `Comp` directly. Loops and `switch` accumulate their completion
  value per 13.7 / 14.12. `eval_expr` remains the last
  `Result[Value, Flow]` island (see `COMPAT.md`).
- **Reference Records**: 6.2.5 is implemented in `reference.mbt` and used by
  identifier/member reads, assignments, updates and calls. `null.x` /
  `undefined.x` now correctly throw TypeError. `delete` on a nullish base
  and `super` / private references are not modelled.
- **Destructuring**: 8.6.2 / 13.15.1 assignment patterns go through the same
  PutValue path as simple assignment (`destructure.mbt`). Array/String
  element access is used instead of the full iterator protocol;
  CoverInitializedName (`({a = 1} = o)`) and object rest in assignment
  patterns are not parsed yet. 8.4.5 NamedEvaluation is implemented for
  identifier bindings.

### Built-ins (clauses 19–27)

- **Clause 20 — property attributes and symbols.** The arena stores no
  attribute bits; `writable`/`enumerable`/`configurable` are approximated by a
  hidden per-key flag record, so `getOwnPropertyDescriptor(s)`, `isFrozen` and
  `isSealed` are consistent, but `[[Set]]`-level enforcement is absent:
  assignment still writes non-writable data properties and `delete` still
  removes non-configurable ones (only `[[Extensible]]` is enforced).
  Accessor getters/setters themselves are dispatched correctly.
  `Value.VSymbol` identifies a symbol by its description, so `Symbol.for(k)`
  and `Symbol(k)` with the same description collide.
- **Clause 21 — Math / BigInt / Date.** Math transcendental functions use
  series approximations (not bit-identical to V8). `Date` has no system clock:
  `Date.now()` returns a fixed epoch **1700000000000** and local time is UTC
  (`getTimezoneOffset()` is 0); date arithmetic works normally. `BigInt` is
  limited to the signed 64-bit range and stored as a decimal String.
- **Clause 22 — RegExp.** The backtracking engine handles pattern parsing and
  matching, but is not a full test262 RegExp implementation (some advanced
  syntax and Unicode property escapes are limited).
- **Clause 23 — TypedArray.** Elements live in the object's own `elems` array,
  so multiple views over one ArrayBuffer are not live aliases. A direct
  `ta[i] = x` write does not type-clamp or write back to the buffer; use the
  constructor, `.set()`, `.fill()` or typed-array methods for type-safe writes.
  `BigInt64Array`/`BigUint64Array` are placeholders.
- **Clause 24 — Map/Set.** `keys`/`values`/`entries` return plain Arrays, since
  generic `for-of` over iterables is not wired to `Symbol.iterator`.
  `WeakMap`/`WeakSet` hold strong references until deleted.
- **Clause 25 — JSON / shared memory.** `JSON.parse` is a real
  recursive-descent parser; `\uXXXX` escapes with code points above 255 may be
  imperfect on the byte-level String engine (ASCII/CJK round-trips are
  correct). `Atomics` is a deterministic minimal implementation, not real
  shared memory or locking.
- **Clause 26 — WeakRef.** Registration bookkeeping is exact, but there is no
  garbage collector: `deref()` keeps returning the target and cleanup callbacks
  are never auto-invoked.
- **Clause 27 — Promise / Iterator.** Promise is a real three-state machine
  whose reactions are enqueued and drained at microtask checkpoints. Iterator
  Helpers exist but are not wired to `Symbol.iterator`, so `for-of` only
  iterates Array/String.

### Verification boundary

The **1437/1437** result is over the *emitted* subset of the pinned test262
snapshot, not the full suite: 89 expanded cases are explicit skips (82 for
Unicode property tables / private class fields, 5 `raw` goal, 2 missing
harness includes). Module goals are implemented and their one official case
is executed. `test/built-ins`, `$262` host hooks, `Intl`, `Temporal` and
`annexB` are not in scope. The skips are frozen by `skip_baseline.json` and
any change to the denominator fails CI.

## License

AGPL-3.0-only (inherited from the repository's LICENSE).
