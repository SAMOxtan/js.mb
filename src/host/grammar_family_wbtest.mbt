// Regression guard for the R4 grammar-family refactor: 13.3.3.1
// ArrayBindingPattern Initializer, 12.2.6 computed MethodDefinition,
// 14.6.4/5 for-in/of with a destructuring LeftHandSideExpression.
// Normative source: tc39/ecma262 main spec.html; the shapes of every
// case come from ci_failures_48561916087.json.gz.

///|
test "grammar-family: array pattern element initializer" {
  assert_eq(eval_t262("var [a = 1, b = 2] = []; a + b === 3"), "OK")
}

///|
test "grammar-family: array pattern initializer not used when value present" {
  assert_eq(eval_t262("var [a = 1] = [9]; a === 9"), "OK")
}

///|
test "grammar-family: array pattern initializer on undefined element" {
  assert_eq(eval_t262("var [a = 4] = [undefined]; a === 4"), "OK")
}

///|
test "grammar-family: nested array pattern initializer" {
  assert_eq(eval_t262("var [[a = 5] = []] = []; a === 5"), "OK")
}

///|
test "grammar-family: array pattern initializer in catch param" {
  assert_eq(
    eval_t262("var x = 0; try { throw [] } catch ([a = 7]) { x = a } x === 7"),
    "OK",
  )
}

///|
test "grammar-family: array pattern initializer as formal parameter" {
  assert_eq(eval_t262("var f = ([a = 3]) => a; f([]) === 3"), "OK")
}

///|
test "grammar-family: array rest pattern still works" {
  assert_eq(eval_t262("var [a, ...b] = [1, 2, 3]; b.length === 2"), "OK")
}

///|
test "grammar-family: array hole still works" {
  assert_eq(eval_t262("var [, a] = [1, 2]; a === 2"), "OK")
}

///|
test "grammar-family: computed method" {
  assert_eq(
    eval_t262("var k = 'm'; var o = { [k]() { return 7 } }; o.m() === 7"),
    "OK",
  )
}

///|
test "grammar-family: computed method key evaluated once" {
  assert_eq(
    eval_t262(
      "var n = 0; var o = { [String(++n)]() { return 1 } }; o['1']() + n === 2",
    ),
    "OK",
  )
}

///|
test "grammar-family: computed method with params" {
  assert_eq(
    eval_t262(
      "var k = 'm'; var o = { [k](a, b) { return a + b } }; o.m(2, 3) === 5",
    ),
    "OK",
  )
}

///|
test "grammar-family: computed generator method syntax accepted" {
  // Generator *evaluation* (IteratorResult / .next) is an open capability
  // (I-003 / I-019), not part of this round's grammar refactor. Lock the
  // contract this round DOES promise: `[k]() { yield ... }` with a `*` or
  // `async` prefix must be parsed, never rejected at parse time.
  let r = eval_t262(
    "var k = 'm'; var o = { *[k]() { yield 3 } }; typeof o.m === 'function'",
  )
  assert_eq(r == "THROW:SyntaxError:parse", false)
}

///|
test "grammar-family: computed async method syntax accepted" {
  let r = eval_t262(
    "var k = 'm'; var o = { async [k]() { return 1 } }; typeof o.m === 'function'",
  )
  assert_eq(r == "THROW:SyntaxError:parse", false)
}

///|
test "grammar-family: computed data property still works" {
  assert_eq(eval_t262("var k = 'x'; var o = { [k]: 4 }; o.x === 4"), "OK")
}

///|
test "grammar-family: computed accessor still works" {
  assert_eq(
    eval_t262("var k = 'x'; var o = { get [k]() { return 6 } }; o.x === 6"),
    "OK",
  )
}

///|
test "grammar-family: for-of array pattern lhs" {
  assert_eq(eval_t262("var a = 0; for ([a] of [[1], [2]]) {} a === 2"), "OK")
}

///|
test "grammar-family: for-of object pattern lhs" {
  assert_eq(
    eval_t262("var x = 0; for ({x} of [{x: 1}, {x: 5}]) {} x === 5"),
    "OK",
  )
}

///|
test "grammar-family: for-in array pattern lhs" {
  assert_eq(
    eval_t262("var s = ''; for ([s] in { a: 1 }) {} s.length === 1"),
    "OK",
  )
}

///|
test "grammar-family: ordinary for with object-expression init is unchanged" {
  assert_eq(
    eval_t262("var i = 0; for ({a: 1}; i < 2; i += 1) {} i === 2"),
    "OK",
  )
}

///|
test "grammar-family: for-of declaration pattern unchanged" {
  assert_eq(
    eval_t262("var s = 0; for (const [a] of [[1], [2]]) { s += a } s === 3"),
    "OK",
  )
}

///|
// 12.7.2 / 14.7.5: without the [Yield] grammar parameter `yield` is a
// plain IdentifierReference in sloppy code, NOT a YieldExpression, so
// `for ([x = yield] of ...)` parses and reads the (unbound) identifier.
// test262 `for-of/dstr/*yield-ident-valid.js` asserts exactly this.
test "grammar-family: for-of LHS yield identifier is an IdentifierReference" {
  assert_eq(
    eval_t262("for ([x = yield] of [[]]) ;"),
    "THROW:ReferenceError:runtime",
  )
}

///|
test "grammar-family: for-in LHS yield identifier is an IdentifierReference" {
  assert_eq(
    eval_t262("for ({ x = yield } in [{}]) ;"),
    "THROW:ReferenceError:runtime",
  )
}

///|
test "grammar-family: for-of LHS nested yield identifier is an IdentifierReference" {
  assert_eq(
    eval_t262("for ([{ x = yield }] of [[{}]]) ;"),
    "THROW:ReferenceError:runtime",
  )
}

///|
test "grammar-family: generator body yield shorthand in for-of LHS is an Early Error" {
  assert_eq(
    eval_t262("(function*(){ for ({ yield } of [{}]) ; }); 1===1"),
    "THROW:SyntaxError:parse",
  )
}
