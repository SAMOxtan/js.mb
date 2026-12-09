# js.mb — JavaScript engine in MoonBit

A tree-walking JavaScript interpreter written in **MoonBit** (latest toolchain:
`moon 0.1.20261207 / moonc v1.0.0-rc2`), with **zero third-party dependencies** —
no mooncakes packages, no npm packages, no FFI, and no third-party GitHub Actions.

It targets **ECMA-262 17th edition (ECMAScript 2026, June 2026)**. The lexer,
parser, value model, prototype chain, closures, control flow and classes cover
the core language; the repository has completed a **clauses 1–10 alignment
pass** against the normative HTML edition (see below) and implements the
**built-ins chapters 19–27** (The Global Object through Control Abstraction) in
dedicated `chNN_*.mbt` modules. Clauses 11–18 (the expression / statement /
function grammar) remain the simplified core described under "Coverage"; the
built-ins are implemented with documented, deterministic limitations (see the
per-chapter table and "Deliberate limitations").

## Architecture (high cohesion, low coupling)

```
src/lexer/     token.mbt  lexer.mbt  views.mbt
                 │ narrow String-based view API (token_kind/text/number/...)
src/core/      ast.mbt      syntax tree (ES5..ES2022 nodes)
               parser.mbt   recursive descent + Pratt expressions
               value.mbt    values, arena, property access, coercions
               builtins.mbt prototypes & global objects, shared helpers
               native_dispatch.mbt  intrinsics router (isolated from evaluator)
               interp.mbt   evaluator, calls, classes, control flow
               engine.mbt   public facade: eval : String -> Result[String,String]
               ch19_global .. ch27_control   per-clause built-ins modules
src/cli/       main.mbt     executable smoke test
```

Layering rules:

- The syntax layer never pattern-matches a lexer constructor; it only calls the
  narrow `views.mbt` accessors. Replacing the token representation does not
  touch the parser.
- Runtime state lives in an arena (`RT`) referenced by integer ids; all mutable
  state is held in `Map`/`Array` references, so struct copies share state.
- Native functions are dispatched by name from one isolated file
  (`native_dispatch.mbt`); each clause file exports `init_chNN` / `call_chNN` /
  `new_chNN`, so the evaluator knows nothing about how `Array.prototype.map` or
  `JSON.stringify` work.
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
10.1.6 `[[DefineOwnProperty]]`. Clauses 11–18 (source text, lexical grammar,
expressions, statements, functions/classes, modules) remain the simplified
core language described under "Coverage". The built-ins chapters are covered next.

## Built-ins coverage: clauses 19–27

Each chapter has a dedicated module under `src/core/chNN_*.mbt` with its own
`chNN_wbtest.mbt`. Status is **done** (behaviour implemented and unit-tested)
or **partial** (a substantial, tested subset with documented, deterministic
limitations — see "Deliberate limitations").

| Clause | Module | Contents | Status |
| --- | --- | --- | --- |
| 19 | `ch19_global.mbt` | Global Object: `undefined`/`NaN`/`Infinity`, `eval`, `isFinite`/`isNaN`, `parseInt`/`parseFloat`, URI `encodeURI`/`decodeURI(Component)` | done |
| 20 | `ch20_fundamental.mbt` | Object (ctor, statics, prototype methods), Function (ctor from source, apply/bind/call/toString), Boolean, Symbol (registry, well-known), Error family incl. URIError/AggregateError | partial |
| 21 | `ch21_numbers.mbt` | Number (ctor, statics, prototype), Math (incl. transcendentals), BigInt, Date | partial |
| 22 | `ch22_text.mbt` · `ch22_regexp.mbt` · `ch22_regex_engine.mbt` | String + ~35 prototype methods; RegExp object model + self-contained backtracking regex engine | partial |
| 23 | `ch23_indexed.mbt` | Array (~30 prototype methods, spec-ordered sort), TypedArray family | partial |
| 24 | `ch24_keyed.mbt` | Map, Set, WeakMap, WeakSet (SameValueZero key identity) | partial |
| 25 | `ch25_structured.mbt` | JSON (real recursive-descent parser + stringify), ArrayBuffer, DataView, Atomics | partial |
| 26 | `ch26_memory.mbt` | WeakRef, FinalizationRegistry (exact registration bookkeeping) | partial |
| 27 | `ch27_control.mbt` | Promise (three-state, real microtask queue), Iterator Helpers (`from`/`map`/`filter`/`take`/`drop`/`flatMap`/`reduce`/`toArray`/…); GeneratorFunction is parse-only | partial |

The test suite currently totals **222 unit tests** (`moon test`), covering both
the core language and the built-ins above.

## Build & test

```sh
moon check
moon build
moon test
moon run src/cli
```

## CI

`.github/workflows/ci.yml` runs on every push (feature branches and `main`):

1. Rebuilds the source tree from the authenticated GitHub Git Data API (no
   checkout action, no third-party action).
2. Installs the official MoonBit toolchain via `cli.moonbitlang.com`.
3. `moon fmt` → `moon check` → `moon build` → `moon test` → `moon run src/cli`.
4. On every run, publishes full command output to the `ci-status` branch
   (`ci-diag.txt`) so check/test output stays inspectable through the API.

## Coverage (core language, clauses 1–18)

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
  `BigInt`/`Symbol` literals, `async`/`await`, `async` functions.
- Punctuators/lexemes through ES2022: numeric separators, binary/octal/hex,
  `>>>`, `??=`, `&&=`, `||=`, `**=`, `?.`, `#private` names, block comments,
  `\u{...}` escapes.
- Intrinsics are provided by the clause modules `ch19`–`ch27` (see the table
  above): Object, Function, Boolean, Symbol, Error family, Number, Math, BigInt,
  Date, String, RegExp, Array, TypedArray, Map/Set/WeakMap/WeakSet,
  JSON/ArrayBuffer/DataView/Atomics, WeakRef/FinalizationRegistry,
  Promise/Iterator, plus `console`, `Reflect` (partial) and the global functions.

## Deliberate limitations

This is a **core-language + built-ins reference implementation**, not a
test262-conformant production engine. Everything below is intentional and
deterministic; nothing is silently wrong.

### Built-ins chapters 19–27

- **Clause 20 (Fundamental Objects) — property descriptors & symbols.** The
  arena stores no property-attribute bits; `writable`/`enumerable`/`configurable`
  are approximated by a hidden per-key flag record, so
  `getOwnPropertyDescriptor(s)` / `isFrozen` / `isSealed` are consistent, but
  `[[Set]]`-level enforcement is not modelled: assignment still writes
  non-writable data properties and `delete` still removes non-configurable ones
  (only `[[Extensible]]` is enforced). Accessor properties degrade to plain
  method values (the engine has no property getters). `Value.VSymbol` identifies
  a symbol by its description string, so `Symbol.for(k)` and `Symbol(k)` with the
  same description collide.
- **Clause 21 (Number/Math/BigInt/Date).** `Math` transcendental functions use
  series approximations (not V8 bit-identical). `Date` has no system clock:
  `Date.now()` returns a fixed epoch **1700000000000** (2023-11-14T22:13:20Z) and
  the local time zone is treated as **UTC** (`getTimezoneOffset()` == 0); all
  date arithmetic still works normally. `BigInt` is stored as a decimal `String`
  and only the **signed 64-bit** range is supported (`asIntN`/`asUintN`/
  `toString(radix)` operate within Int64; arithmetic operators are handled by
  the evaluator).
- **Clause 22 (String / RegExp).** RegExp is a self-contained backtracking
  engine (pattern parsing + matching); it is not a full test262 regexp
  implementation (some advanced syntax/Unicode property escapes are limited).
- **Clause 23 (Array / TypedArray).** TypedArray elements are the object's own
  `elems` array, so an `ArrayBuffer` + `byteOffset` + `length` construction
  reads the initial bytes correctly (little-endian) but **multiple views over
  one ArrayBuffer are not live aliases**. Direct `ta[i] = x` assignment goes
  through the shared property layer and does **not** type-clamp or write back to
  the underlying buffer — use the constructor / `.set()` / `.fill()` / the
  typed-array methods for type-safe writes (direct reads `ta[i]` are correct);
  `DataView` is the byte-level authoritative interface.
  `BigInt64Array` / `BigUint64Array` are placeholders (no 64-bit bit-level
  conversion).
- **Clause 24 (Map/Set/WeakMap/WeakSet).** Keys use SameValueZero; object keys
  match by identity. `WeakMap`/`WeakSet` enforce object keys but do **not**
  implement real weak reclamation (entries are strong until deleted).
  `keys`/`values`/`entries` return plain **Array** values (not a true Iterator),
  because `for-of` in this engine only iterates Array/String.
- **Clause 25 (JSON / ArrayBuffer / DataView / Atomics).** `JSON.parse` is a real
  recursive-descent parser (replacing the old `eval`-based path) and
  `JSON.stringify` is string-based; `\uXXXX` with code points **> 255** may be
  imperfect on the byte-level string engine (ordinary ASCII / CJK round-trip is
  correct). `ArrayBuffer`/`DataView` are byte-level. `Atomics` is a minimal
  deterministic implementation (not real shared memory / locking; operates on
  TypedArray elements; `isLockFree(4|8)` == `true`).
- **Clause 26 (WeakRef / FinalizationRegistry).** Registration bookkeeping
  (`register` / `unregister` / `heldValue` / token) is exact, but there is no
  garbage collector: `deref()` keeps returning the target and cleanup callbacks
  are never auto-invoked.
- **Clause 27 (Promise / Iterator / Generator).** `Promise` is a real
  three-state machine; `then`/`catch`/`finally` continuations are enqueued on a
  job queue and drained at microtask checkpoints (asynchronous semantics).
  Iterator Helpers are implemented but **not wired to `Symbol.iterator`**, so
  generic `for-of` over iterables is not supported (Array/String only).
  `yield` / generators are parsed but evaluate to `undefined` (no generator
  state machines).

### Core language (clauses 1–18)

- **Generators / `yield`**: parsed, evaluate to `undefined`; no iterator protocol.
- **ES modules**: `import`/`export`/dynamic `import` are not implemented.
- **Meta-programming**: no user `Proxy`; `Reflect` covers only get/set/has/
  deleteProperty/ownKeys; no property descriptors or `Symbol.toPrimitive` hooks.
- **ASI**: semicolons are optional, but there is no line-based automatic
  semicolon insertion; `return` followed by a newline needs an explicit value
  on the same line.
- **Completion values**: `eval` returns the value of the last top-level
  expression statement; completion values from nested blocks are not
  propagated. Use an explicit variable instead.
- **Strict mode / edge semantics**: no strict mode, no `with`, no tail calls,
  no precise IEEE-754 corner cases, no labelled `continue`, `super`, or
  private-field access checks. `var` uses block-ish scoping rather than
  function hoisting.
- **Clauses 1–10 scope**: the alignment above is structural and algorithmic,
  not conformance-level. Realm records (9.3), Jobs/Agents (9.5/9.6), module
  environment records (9.1.1.5), Property Descriptors (6.2.6), Reference
  Records (6.2.5), `Proxy` (28), and the full `[[DefineOwnProperty]]` invariants
  (10.1.6) are not implemented.

### Fixed in this branch

- **Shared `floor_d` / `ceil_d` integer conversion.** They previously used the
  32-bit `Double.to_int()`, so `to_uint32` / `to_int32` truncated values with
  `|x| ≥ 2^31` (e.g. `4294967295` → `2147483647`). They now use `to_int64()`,
  making shared `to_uint32` / `to_int32` correct across the full 32-bit range
  (exercised by `Math.imul` / `Math.clz32` and array-index validation).

## License

AGPL-3.0-only (inherited from the repository's LICENSE).
