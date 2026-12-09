# Official test262 snapshot provenance

`tools/t262/suite.json` contains **verbatim** copies of files from the official
ECMAScript conformance suite, with no edits, no invented cases and no rewritten
assertions.

- Repository: <https://github.com/tc39/test262>
- Pinned commit: `d13898713a32f2078d86b3248e03c3dd5bd8fbcd` (2026-12-08)
- Fetched via the GitHub contents API / `raw.githubusercontent.com` at that
  commit. The full commit SHA is also stored in `suite.json` under `commit`.
- Files: 835 — 12 `harness/*.js` files and 823 `test/language/*.js` files.

## Directories included

```
harness/                                  (sta.js, assert.js, compareArray.js, ...)
test/language/asi                         (102)
test/language/directive-prologue          (62)
test/language/white-space                 (67)
test/language/line-terminators            (41)
test/language/comments                    (23)
test/language/reserved-words              (27)
test/language/future-reserved-words       (55)
test/language/identifiers                 (268)
test/language/literals/string             (73)
test/language/literals/numeric            (94)
test/language/punctuators                 (11)
```

These are the official directories that exercise ECMA-262 17th edition
clauses 11–12 (source text, lexical grammar) and the early-error surfaces of
clauses 13–17. No `test/built-ins` files are included in this snapshot.

## Runner contract

`tools/t262/run.py` implements the parts of `INTERPRETING.md` that apply to
this subset:

- Frontmatter parsing (`flags`, `negative.phase`, `negative.type`, `includes`,
  `features`).
- Strict/noStrict expansion: a case with no `onlyStrict`/`noStrict` flag runs
  **twice** — once verbatim, once with `"use strict";\n` prepended.
- `sta.js` + `assert.js` are evaluated in each fresh realm before the test
  source (except `raw`, which is reported as skipped).
- `negative.phase: parse` maps to `THROW:SyntaxError:parse`;
  `negative.phase: runtime` maps to `THROW:<type>:runtime`;
  `resolution` is skipped because module linking is not implemented.
- Host protocol: `eval_t262` in `src/host/host.mbt` returns `OK` or
  `THROW:<Constructor>:<parse|runtime>`, translated from the core's
  structured `EvalOutcome` (`src/core/engine.mbt`).

Cases are emitted into a MoonBit test file
(`src/host/t262_generated_wbtest.mbt`) because the engine exposes a library
facade rather than a JS CLI. `moon test` executes each case in a fresh realm.
`--limit N` uses stratified round-robin sampling so every official directory
is represented; `--limit 0` emits the full strict/noStrict expansion.

## Reproduction

```sh
python3 tools/t262/run.py --verify --summary
python3 tools/t262/run.py --emit src/host/t262_generated_wbtest.mbt --limit 0
moon test 2>&1 | tee /tmp/moon-test.log
python3 tools/t262/run.py --report-from-log /tmp/moon-test.log \
  --write-report tools/t262/REPORT.md
```

Pass rates are only comparable when the commit above is unchanged.
