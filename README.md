# js.mb — JavaScript engine in MoonBit

[English](README.md) | [简体中文](README.zh-CN.md)

A tree-walking JavaScript interpreter written in **MoonBit**, with **zero
third-party dependencies** — no mooncakes packages, no npm packages, no FFI in
the core engine and no third-party GitHub Actions. It targets **ECMA-262 17th
edition (ECMAScript 2026)**.

## Test262 coverage

Measured against the official [tc39/test262](https://github.com/tc39/test262)
suite pinned at `e6c3a0141f64e746b0df54f69dba7cd17791337f`: 54,276 test files
expanded into **99,014 executions** (default/strict double runs, plus module,
async and raw goals). Coverage is graded by the case-level conformance
pipeline in `tools/t262/conformance.py` (plan → observe → grade): one action
per case, exact shard accounting, consecutive ordinals and byte-for-byte
reproducible plans. A timeout, crash or missing observation earns no credit,
even when the test expects a throw.

**Latest complete measurement** — run `51725800927`, rebuilt from its chunk
checkpoints:

| Profile | Cases | Raw pass | Pass rate | FAIL / XPASS / MISSING |
| --- | ---: | ---: | ---: | --- |
| **required** | 89,403 | 86,255 | **96.48%** | 1,464 / 0 / 1,684 |
| staging | 2,769 | 0 | 0.00% | 0 / 0 / 2,769 |
| required + staging | 92,172 | 86,255 | 93.58% | 1,464 / 0 / 4,453 |
| full (incl. ECMA-402) | 99,014 | 86,255 | 87.11% | 1,464 / 0 / 11,295 |

The headline is the **required** profile: 89,403 = 99,014 − 6,842 ECMA-402
(`intl402`) − 2,769 staging. ECMA-402 and staging are excluded from the
coverage denominator and have never been executed; they are reported separately
rather than counted as passes. The equivalent aggregate-report figure is also **96.48% (86,255/89,403)**:
there are no XPASS cases in this measurement.

Effective failures (3,148) = 1,464 real failures + 1,684 unmeasured cases
caused by missing checkpoint shards. FAIL and XPASS both fail the grade;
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
src/cli/       main.mbt     node-style CLI (file / -e / smoke test)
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

## Library Usage

The engine is a MoonBit module named `SAMOxtan/jsmb` with `source = "src"`;
there is no FFI, no mooncakes package and no JS-facing binding. To embed it,
import the `core` package from another package in this module (or vendor
`src/core` + `src/lexer` into your own module and adjust the import path):

```moonbit
// your moon.pkg
import {
  "SAMOxtan/jsmb/core" @jsmb,
}
```

`src/core/engine.mbt` is the published facade — no `RT`, `Env`, `Value` or `Flow`
crosses the boundary:

| Function | Returns |
| --- | --- |
| `eval(src : String) -> Result[String, String]` | completion value, or the uncaught error message |
| `eval_with_output(src : String) -> Result[String, String]` | console lines, then the completion value |
| `evaluate(src : String, checkpoint : Bool) -> EvalOutcome` | structured Completion Record |
| `evaluate_with_modules(src, sources, checkpoint)` | Script goal with an in-memory `import()` registry |
| `evaluate_module_graph(entry, sources, checkpoint)` | a complete 16.2 module graph in a fresh Realm |
| `parse_goal_report(src, goal : String) -> GoalReport` | parse-only report, `goal` = `"script"` or `"module"` |
| `version() -> String` | build identity |

`sources` is an `Array[(String, String)]` of `(specifier, source text)` pairs:
the host owns specifier resolution, the core owns loading, Link and Evaluate.
`EvalOutcome` carries `kind` (`"normal"` / `"throw"` / `"internal"`), `value`,
`error_name`, `phase` (`"parse"` / `"resolution"` / `"runtime"` for throws),
`message`, `output` (console lines), `global_keys` (sorted own keys of the
global object) and `module_state` (a sorted `spec.name=value` inventory, empty
for Scripts). `checkpoint` is the host's microtask policy: `true` drains the
Promise job queue before observation, `false` observes the raw completion
(the test262 protocol uses `false`). Every call creates a fresh Realm, so
calls are fully independent.

```moonbit
// src/your_app/main.mbt
fn main {
  // 1. Minimal: completion value only.
  match @jsmb.eval("1 + 2") {
    Ok(v) => println(v)                 // "3"
    Err(e) => println("error: " + e)
  }
  // 2. Console trace + completion value.
  match @jsmb.eval_with_output("console.log('hello'); 40 + 2") {
    Ok(s) => println(s)                // "hello\n42"
    Err(e) => println("error: " + e)
  }
  // 3. Structured outcome, with the microtask queue drained.
  let o = @jsmb.evaluate("Promise.resolve(7).then(x => console.log(x)); 0", true)
  println(o.kind)                     // "normal"
  println(o.value)                    // "0"
  println(o.output[0])                // "7"
  println(o.global_keys.length().to_string())
  // 4. Module graph: sources are resolved entirely in memory.
  let sources : Array[(String, String)] = [
    ("main", "import { value } from 'dep'; export const result = value * 2;"),
    ("dep", "export const value = 21;"),
  ]
  let m = @jsmb.evaluate_module_graph("main", sources, true)
  println(m.module_state)             // "dep.value=21;main.result=42"
  println(@jsmb.version())
}
```

The `host` package (`SAMOxtan/jsmb/host`) is a second consumer, not a second
implementation. It adds `run_host(src) -> HostResult` (standalone microtask
policy), the test262 protocols `eval_t262` / `eval_t262_async` /
`eval_t262_module` / `eval_t262_module_registry`, the four-tuple observations
`observe` / `observe_module_graph`, and `goal_syntax`.

## CLI Usage

`src/cli` is a small **node-style CLI**. `moon run` needs `--` to separate its
own arguments from the script's; arguments after `--` reach `@env.args()`.

```sh
# Run a JavaScript file (the repository ships examples/hello.js).
moon run src/cli -- examples/hello.js
# doubled: 2,4,6,8
# sum: 10

# Evaluate a source string, like `node -e`.
moon run src/cli -- -e 'console.log(1 + 1)'
# 2

moon run src/cli -- --version
moon run src/cli -- --help

# No arguments: the embedded smoke script that CI runs.
moon run src/cli
# doubled: 2,4,6,8
# sum: 10
# 10          <- completion value of the embedded script
```

| Option | Behaviour |
| --- | --- |
| `<file.js>` | read the file and evaluate it in a fresh Realm |
| `-e`, `--eval <code>` | evaluate a source string |
| `-v`, `--version` | print the build identity |
| `-h`, `--help` | print usage |

Like node, the CLI prints `console` output (not the Script's completion
value), reports uncaught errors and exits with status **1** on a parse error,
runtime throw or missing file. There is no REPL and no stdin mode.

The core facade still accepts only a `String` and has no IO: the CLI is the
single place where file reading happens, using MoonBit's runtime host
interface (`__moonbit_fs_unstable`) via `@env.args()`. This keeps `src/core`
unchanged and does not add a package dependency.

### Conformance driver

The official conformance driver compiles expanded test262 cases into MoonBit
tests in the `host` package, then grades them:

```sh
python3 tools/t262/run.py --emit src/host/t262_generated_wbtest.mbt --limit 0
moon test -p host
python3 tools/t262/run.py --report-from-log moon-test.log \
  --write-report tools/t262/REPORT.md
python3 tools/t262/run.py --verify     # verify the pinned suite snapshot
```

Useful filters: `moon test -p host -f 'full-gap: *'` runs a generated shard,
and `moon test` runs the full regression suite. The case-level
`conformance.py plan → observe → grade` commands are listed under
[Test262 coverage](#test262-coverage).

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
