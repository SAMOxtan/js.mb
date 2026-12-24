# js.mb — JavaScript engine in MoonBit

[English](README.md) | [简体中文](README.zh-CN.md)

A tree-walking JavaScript interpreter written in **MoonBit**, with **zero
third-party dependencies** — no mooncakes packages, no npm packages, no FFI and
no third-party GitHub Actions. It targets **ECMA-262 17th edition (ECMAScript
2026)**.

## Test262 coverage

Measured against the official [tc39/test262](https://github.com/tc39/test262)
suite pinned at `e6c3a0141f64e746b0df54f69dba7cd17791337f`: 54,276 test files
expanded into **99,014 executions** (default/strict double runs, plus module,
async and raw goals). Coverage is graded by the case-level conformance
pipeline in `tools/t262/conformance.py` (plan → observe → grade): one action
per case, exact shard accounting, consecutive ordinals and byte-for-byte
reproducible plans. A timeout, crash or missing observation earns no credit,
even when the test expects a throw.

**Latest complete measurement** — run `51493834046`, rebuilt from its chunk
checkpoints:

| Profile | Cases | Raw pass | Pass rate | FAIL / XPASS / MISSING |
| --- | ---: | ---: | ---: | --- |
| **required** | 89,403 | 84,165 | **94.14%** | 2,387 / 7 / 2,851 |
| staging | 2,769 | 0 | 0.00% | 0 / 0 / 2,769 |
| required + staging | 92,172 | 84,165 | 91.31% | 2,387 / 7 / 5,620 |
| full (incl. ECMA-402) | 99,014 | 84,165 | 85.00% | 2,387 / 7 / 12,462 |

The headline is the **required** profile: 89,403 = 99,014 − 6,842 ECMA-402
(`intl402`) − 2,769 staging. ECMA-402 and staging are excluded from the
coverage denominator and have never been executed; they are reported separately
rather than counted as passes. The equivalent aggregate-report figure is
**94.13% (84,158/89,403)**: the 7-case difference is XPASS (a test expects a
throw but the engine returns normally), which still counts as a raw pass under
the grading rules but fails the grade.

Effective failures (5,245) = 2,387 real failures + 7 XPASS + 2,851 unmeasured
cases caused by missing checkpoint shards. FAIL and XPASS both fail the grade;
an unexpected pass is still a raw pass. Staging and unfinished proposals are
scored separately and can fail the grade.

Reproduce after a full-suite run (checkpoints are published to the `ci-status`
branch):

```sh
python3 tools/t262/conformance.py plan --out case_plan.tsv
python3 tools/t262/conformance.py observe \
  --archive ci-status.tar.gz --run <run-id> --out results.tsv
python3 tools/t262/conformance.py grade \
  --plan case_plan.tsv --results results.tsv --out conformance.json
```

`.github/workflows/test262-full.yml` shards the suite into chunk checkpoints: a
crashed shard loses only that slice, and completed chunks are never replayed.
The numbers above are a **snapshot**, not a live value — a new full run is
required to refresh them. `tools/t262/full_gap.py` derives the full-suite index
from the pinned tarball; `tools/t262/SOURCE.md` records provenance.

## Architecture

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
               envrec.mbt     9.1 Environment Records
               module_*.mbt  16.2 records, linking, evaluation, TLA
               chNN_*.mbt   clauses 19–27 built-ins, one module per clause
               engine.mbt   published facade: EvalOutcome / eval / evaluate
src/host/      host.mbt     host policy: Script / Module test262 protocols,
                            four-tuple observation, microtask policy
src/cli/       main.mbt     executable smoke test
tools/t262/    full-suite index, runner and conformance grading
```

Layering rules:

- The syntax layer never pattern-matches a lexer constructor; it only calls
  the narrow `views.mbt` accessors. Replacing the token representation does not
  touch the parser.
- Runtime state lives in an arena (`RT`) referenced by integer ids; all mutable
  state is held in `Map`/`Array` references, so struct copies share state.
- Native functions are dispatched by name from one isolated file; the evaluator
  knows nothing about how `Array.prototype.map` or `JSON.stringify` work.
- The core publishes a small, closed surface (`eval`, `eval_with_output`,
  `version`, `evaluate`). No `RT`, `Env`, `Value` or `Flow` crosses the
  boundary. The host package is a second consumer, not a second
  implementation.
- Dependency graph is a strict DAG: `lexer <- core <- {cli, host}`.

The engine covers clauses 1–27: Completion Records, Environment Records and
static semantics; the complete 16.2 module graph (ParseModule → Link →
Evaluate, top-level await, namespace exotic objects, dynamic `import()`); and
clause-isolated built-ins including a self-contained RegExp engine, typed
arrays, JSON, Promise microtask queue and Iterator helpers. Regression tests
live in `src/core/*_wbtest.mbt`, `src/lexer/lexer_wbtest.mbt` and
`src/host/*_wbtest.mbt`.

## Build & test

```sh
moon check
moon build
moon test
moon run src/cli
```

Toolchain: `moon 0.1.20261207 / moonc v1.0.0-rc2`. Error propagation uses
explicit `match` on `Result` (the current toolchain has no `?` operator for
`Result`); `probe/` holds the verified official syntax patterns.

## CI

- `.github/workflows/ci.yml` — on every push to `main`: rebuilds the tree via
  the GitHub Git Data API, installs the official MoonBit toolchain, then
  `moon fmt` → `moon check` → `moon build` → `moon test` → `moon run src/cli`.
  Full output is published to the `ci-status` branch.
- `.github/workflows/test262-full.yml` — the parallel whole-suite run that
  produces the chunk checkpoints behind the coverage numbers above.

No checkout action, no third-party action and no PAT are used; only `curl`,
Python stdlib and the workflow's own `GITHUB_TOKEN`.

## Scope

This is a **core-language + built-ins reference implementation**, not a
production engine. The remaining Test262 failures are concentrated in whole
subsystems rather than isolated cases: `for-of` and destructuring statement
semantics, `import defer` / source-phase imports, assignment destructuring,
class elements, ShadowRealm, `Atomics.wait` / `waitAsync` (multi-agent
scheduling), RegExp `unicodeSets`, and Temporal ZonedDateTime / Duration.
Current gaps are tracked against the measured failure inventory; ECMA-402 and
staging are excluded profiles, not engine defects, and unmeasured checkpoint
shards are a CI-side gap.

## License

AGPL-3.0-only (inherited from the repository's LICENSE).
