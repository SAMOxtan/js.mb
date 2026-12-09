# js.mb — A JavaScript engine written in MoonBit

`js.mb` is a tree-walking JavaScript interpreter implemented in **MoonBit** with
**zero third-party dependencies** (only the built-in core library). It targets
the ECMAScript core language through ES2022.

## Design goals

- **High cohesion, low coupling.** Each layer is a separate package with a small
  public surface; upper layers only see the interface below them.
- **Zero dependencies.** No mooncakes packages, no npm packages, no FFI.
- **CI-verified.** Every push compiles, builds and unit-tests on GitHub Actions
  with the latest official MoonBit toolchain.

## Layers

```
src/lexer/     tokens + scanner (UTF-16, ES2022 punctuators)
src/ast/       syntax tree (ES2022 grammar nodes)
src/parser/    recursive-descent + Pratt expression parser
src/runtime/   values, objects, prototype chain, environments, intrinsics
src/interp/    evaluator (statements, expressions, control flow, calls)
src/engine/    public facade: eval(source) -> Result[String, String]
src/cli/       executable entry point
```

## Build & test locally

```sh
moon check
moon build
moon test
moon run src/cli
```

## CI

`.github/workflows/ci.yml` installs the official toolchain, then runs
`moon check`, `moon build`, `moon test` and the CLI smoke test on every push.

## Status

This repository is being built incrementally; see the coverage table in
README for the current implementation state. The lexer layer is complete and
covered by unit tests.
