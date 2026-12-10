// R5 regression guard: the async/generator grammar family.
// Normative source: tc39/ecma262 main spec.html (15.5 YieldExpression,
// 15.7 ClassElementName/PrivateIdentifier, 15.8 AsyncArrowFunction,
// 13.3.7 MemberExpression . PrivateIdentifier, Static Semantics:
// Early Errors for AsyncFunctionBody / GeneratorBody).

///|
test "r5-family: await is legal in an async method" {
  assert_eq(
    eval_t262(
      "class C { static async m(v){ return await v } }; typeof C.m === 'function'",
    ),
    "OK",
  )
}

///|
test "r5-family: await is legal in an async private method" {
  assert_eq(
    eval_t262(
      "class C { static async #m(v){ return await v } }; typeof C === 'function'",
    ),
    "OK",
  )
}

///|
test "r5-family: await is an Early Error in a plain method" {
  assert_eq(
    eval_t262("class C { m(){ return await 1 } }; 1===1"),
    "THROW:SyntaxError:parse",
  )
}

///|
test "r5-family: yield is an Early Error in a plain method" {
  assert_eq(
    eval_t262("class C { m(){ return yield 1 } }; 1===1"),
    "THROW:SyntaxError:parse",
  )
}

///|
test "r5-family: async function body await still works" {
  assert_eq(
    eval_t262("async function f(v){ return await v }; typeof f === 'function'"),
    "OK",
  )
}

///|
test "r5-family: yield star parses in a generator" {
  assert_eq(
    eval_t262("function *g(){ yield * [1,2] }; typeof g === 'function'"),
    "OK",
  )
}

///|
test "r5-family: yield star as an import argument parses" {
  assert_eq(eval_t262("function *g(){ import(yield * [1]) }; 1===1"), "OK")
}

///|
test "r5-family: plain yield still parses" {
  assert_eq(
    eval_t262("function *g(){ yield 1 }; typeof g === 'function'"),
    "OK",
  )
}

///|
test "r5-family: async arrow with no params" {
  assert_eq(
    eval_t262("var f = async () => await 1; typeof f === 'function'"),
    "OK",
  )
}

///|
test "r5-family: async arrow with params" {
  assert_eq(
    eval_t262("var f = async (a, b) => await a + b; typeof f === 'function'"),
    "OK",
  )
}

///|
test "r5-family: async arrow single binding identifier" {
  assert_eq(
    eval_t262("var f = async x => await x; typeof f === 'function'"),
    "OK",
  )
}

///|
test "r5-family: async call expression still parses" {
  assert_eq(
    eval_t262("var async = function(x){ return x * 2 }; async(3) === 6"),
    "OK",
  )
}

///|
test "r5-family: escaped async is not an arrow modifier" {
  assert_eq(eval_t262("var \\u0061sync = 1; \\u0061sync === 1"), "OK")
}

///|
test "r5-family: private field read in a method" {
  assert_eq(
    eval_t262(
      "class C { #$_; $(v){ this.#$_=v; return this.#$_ } }; new C().$(1) === 1",
    ),
    "OK",
  )
}

///|
test "r5-family: private getter and setter" {
  assert_eq(
    eval_t262(
      "class C { #x; get #g(){ return this.#x } set #s(v){ this.#x=v } m(v){ this.#s=v; return this.#g } }; new C().m(7) === 7",
    ),
    "OK",
  )
}

///|
test "r5-family: plain member access unchanged" {
  assert_eq(eval_t262("var o = { a: 1 }; o.a === 1"), "OK")
}

///|
test "r5-family: super private still has no grammar production" {
  assert_eq(
    eval_t262("class C { m(){ return super.#x } }; 1===1"),
    "THROW:SyntaxError:parse",
  )
}
