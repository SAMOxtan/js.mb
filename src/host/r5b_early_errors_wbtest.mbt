// R5b regression guard: Early Errors that MUST accompany the R5
// async/generator/private grammar widening. Normative clauses are in
// src/core/spec_early.mbt and docs/M7-R5b-early-errors.md.

///|
test "r5b-ee: private name outside any class is an EE" {
  assert_eq(eval_t262("var o = {}; o.#f; 1===1"), "THROW:SyntaxError:parse")
}

///|
test "r5b-ee: private name inside declaring class is legal" {
  assert_eq(
    eval_t262("class C { #x; m(){ return this.#x } }; typeof C === 'function'"),
    "OK",
  )
}

///|
test "r5b-ee: nested class may reference outer private name" {
  assert_eq(
    eval_t262(
      "var C = class { #o = 1; B = class { m(o){ return o.#o } } }; typeof new C().B === 'function'",
    ),
    "OK",
  )
}

///|
test "r5b-ee: private name not declared in current class is an EE" {
  assert_eq(
    eval_t262("var C = class { m(){ return this.#missing } }; 1===1"),
    "THROW:SyntaxError:parse",
  )
}

///|
test "r5b-ee: dynamic eval private name is an EE" {
  assert_eq(
    eval_t262(
      "try { eval('this.#x'); false } catch (e) { e instanceof SyntaxError }",
    ),
    "OK",
  )
}

///|
test "r5b-ee: Function constructor private name is an EE" {
  assert_eq(
    eval_t262(
      "try { new Function('o.#f'); false } catch (e) { e instanceof SyntaxError }",
    ),
    "OK",
  )
}

///|
test "r5b-ee: class heritage has no private environment" {
  assert_eq(
    eval_t262("var C = class extends (o) => [o.#foo] { #foo; }; 1===1"),
    "THROW:SyntaxError:parse",
  )
}

///|
test "r5b-ee: delete private member is an EE" {
  assert_eq(
    eval_t262("class C { #x; m(){ return delete this.#x } }; 1===1"),
    "THROW:SyntaxError:parse",
  )
}

///|
test "r5b-ee: yield is not a UnaryExpression operand" {
  assert_eq(eval_t262("void yield; 1===1"), "THROW:SyntaxError:parse")
}

///|
test "r5b-ee: await identifier in async arrow is an EE" {
  assert_eq(
    eval_t262("async () => { var await; return 1 }; 1===1"),
    "THROW:SyntaxError:parse",
  )
}

///|
test "r5b-ee: await expression in async arrow body is legal" {
  assert_eq(
    eval_t262("var f = async () => await 1; typeof f === 'function'"),
    "OK",
  )
}

///|
test "r5b-ee: nested await identifier in param default is an EE" {
  assert_eq(
    eval_t262("async() => { (a = await/r/g) => {} }; 1===1"),
    "THROW:SyntaxError:parse",
  )
}

///|
test "r5b-ee: super call in async arrow is an EE" {
  assert_eq(
    eval_t262("async () => { super() }; 1===1"),
    "THROW:SyntaxError:parse",
  )
}

///|
test "r5b-ee: super property in async arrow is an EE" {
  assert_eq(
    eval_t262("async () => { return super.x }; 1===1"),
    "THROW:SyntaxError:parse",
  )
}

///|
test "r5b-ee: empty object target in arrow ExpressionBody is invalid" {
  assert_eq(eval_t262("async () => ({}) = 1; 1===1"), "THROW:SyntaxError:parse")
}

///|
test "r5b-ee: bare empty object assignment pattern is valid" {
  assert_eq(eval_t262("var r; r = {} = 1; r === 1"), "OK")
}

///|
test "r5b-ee: nonempty object destructuring target is valid" {
  assert_eq(eval_t262("var a; ({a} = {a: 1}); a === 1"), "OK")
}

///|
test "r5b-ee: unparenthesised yield-star assignment is an EE" {
  assert_eq(eval_t262("yield * x = 1; 1===1"), "THROW:SyntaxError:parse")
}

///|
test "r5b-ee: parenthesised yield-star assignment is legal" {
  assert_eq(
    eval_t262("function* g(){ yield * (x = [1]) }; typeof g === 'function'"),
    "OK",
  )
}

///|
test "r5b-ee: weak yield binding stays an identifier" {
  assert_eq(eval_t262("var yield; yield * 2 === 8"), "OK")
}

///|
test "r5b-ee: new import call is an EE" {
  assert_eq(eval_t262("new import(''); 1===1"), "THROW:SyntaxError:parse")
}

///|
test "r5b-ee: new import call with property is an EE" {
  assert_eq(eval_t262("new import('').prop; 1===1"), "THROW:SyntaxError:parse")
}

///|
test "r5b-ee: async arrow as class heritage is an EE" {
  assert_eq(
    eval_t262("var C = class extends async () => {} {}; 1===1"),
    "THROW:SyntaxError:parse",
  )
}

///|
test "r5b-ee: yield expression in generator formal parameters is an EE" {
  assert_eq(
    eval_t262("var o = { *g(x = yield) {} }; 1===1"),
    "THROW:SyntaxError:parse",
  )
}

///|
test "r5b-ee: yield is not an arithmetic operand" {
  assert_eq(
    eval_t262("var o = { *g(){ yield 3 + yield 4 } }; 1===1"),
    "THROW:SyntaxError:parse",
  )
}

///|
test "r5b-ee: yield star in for-loop initializer is an EE" {
  assert_eq(
    eval_t262("function* g(){ for (yield * '' in {}; ; ) ; }; 1===1"),
    "THROW:SyntaxError:parse",
  )
}
