# js.mb — JavaScript engine in MoonBit

A tree-walking JavaScript interpreter written in **MoonBit** (latest toolchain:
`moon 0.1.20261207 / moonc v1.0.0-rc2`), with **zero third-party dependencies** —
no mooncakes packages, no npm packages, no FFI, and no third-party GitHub Actions.

It implements the **core language** of ECMAScript up to ES2022: lexer, parser,
value model, prototype chain, closures, control flow, classes and intrinsics.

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
4. On failure, publishes full command output to the `ci-status` branch
   (`ci-diag.txt`) so failures remain inspectable through the API.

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

## License

AGPL-3.0-only (inherited from the repository's LICENSE).
