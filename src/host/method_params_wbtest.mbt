// Regression guard for R2 / R2b (FormalParameters BindingPattern + 15.6/15.7
// MethodDefinition / ClassElement Early Errors). Every case maps to a real
// test262 template from ci_failures_48535324909.json.gz / I-022 /
// ci_failures_48545220700.json.gz (the 50 R2 regressions).
// Normative source: tc39/ecma262 main spec.html.

///|
test "method-params: array binding pattern in formal params" {
  assert_eq(eval_t262("function f([a,b]){return a+b} f([1,2])===3"), "OK")
}

///|
test "method-params: object binding pattern in formal params" {
  assert_eq(eval_t262("function f({x,y}){return x+y} f({x:3,y:4})===7"), "OK")
}

///|
test "method-params: binding pattern with initializer" {
  assert_eq(eval_t262("function f([a,b]=[5,6]){return a+b} f()===11"), "OK")
}

///|
test "method-params: rest binding pattern" {
  assert_eq(eval_t262("function f(...[a,b]){return a+b} f(7,8)===15"), "OK")
}

///|
test "method-params: nested binding pattern" {
  assert_eq(
    eval_t262("function f([[a],{b}]){return a+b} f([[10],{b:20}])===30"),
    "OK",
  )
}

///|
test "method-params: pattern in object method" {
  assert_eq(eval_t262("var o={m([x,y]){return x+y}}; o.m([2,9])===11"), "OK")
}

///|
test "method-params: pattern in static class method" {
  assert_eq(
    eval_t262("class C{static m({v}){return v}} C.m({v:42})===42"),
    "OK",
  )
}

///|
test "method-params: ordinary function may repeat simple params" {
  assert_eq(eval_t262("function f(a,a){return a} f(1,2)===2"), "OK")
}

///|
test "method-params: UniqueFormalParameters rejects duplicates" {
  assert_eq(eval_t262("class C{m(a,a){}}"), "THROW:SyntaxError:parse")
}

///|
test "method-params: object method rejects duplicate params" {
  assert_eq(eval_t262("var o={m(a,a){}}"), "THROW:SyntaxError:parse")
}

///|
test "method-params: non-simple params reject duplicates" {
  assert_eq(eval_t262("function f([a],a){}"), "THROW:SyntaxError:parse")
}

///|
test "method-params: yield reserved in GeneratorMethod body" {
  assert_eq(eval_t262("var o={*g(){var yield;}}"), "THROW:SyntaxError:parse")
}

///|
test "method-params: await reserved in AsyncMethod body" {
  assert_eq(
    eval_t262("var o={async m(){var await;}}"),
    "THROW:SyntaxError:parse",
  )
}

///|
test "method-params: yield reserved in async generator params" {
  assert_eq(eval_t262("var o={async *g(yield){}}"), "THROW:SyntaxError:parse")
}

///|
test "method-params: use strict with rest params is EE" {
  assert_eq(
    eval_t262("var o={m(a,...r){'use strict';}}"),
    "THROW:SyntaxError:parse",
  )
}

///|
test "method-params: param vs let redeclaration is EE" {
  assert_eq(eval_t262("var o={*g(a){let a=3;}}"), "THROW:SyntaxError:parse")
}

///|
test "method-params: constructor may not be a generator" {
  assert_eq(eval_t262("class C{*constructor(){}}"), "THROW:SyntaxError:parse")
}

///|
test "method-params: static prototype method is EE" {
  assert_eq(
    eval_t262("class C{static *prototype(){}}"),
    "THROW:SyntaxError:parse",
  )
}

///|
test "method-params: duplicate private name is EE" {
  assert_eq(eval_t262("class C{#m; *#m(){}}"), "THROW:SyntaxError:parse")
}

///|
test "method-params: super call in non-constructor method is EE" {
  assert_eq(
    eval_t262("class C extends Object{*m(){super();}}"),
    "THROW:SyntaxError:parse",
  )
}

///|
test "method-params: private name in object literal is EE" {
  assert_eq(eval_t262("var o={*#m(){}}"), "THROW:SyntaxError:parse")
}

///|
test "method-params: method prefix needs a parameter list" {
  assert_eq(eval_t262("var o={*foo};"), "THROW:SyntaxError:parse")
}

///|
test "method-params: escaped async is not the modifier" {
  assert_eq(eval_t262("var o={\\u0061sync* m(){}}"), "THROW:SyntaxError:parse")
}

///|
test "method-params: no LineTerminator between async and star" {
  assert_eq(eval_t262("var o={async\n* m(){}}"), "THROW:SyntaxError:parse")
}

///|
test "method-params: whitespace in private name is EE" {
  assert_eq(eval_t262("class C{* # m(){}}"), "THROW:SyntaxError:parse")
}

///|
test "method-params: delete of private member is EE" {
  assert_eq(
    eval_t262("class C{#x; x=delete this.#m; *#m(){}}"),
    "THROW:SyntaxError:parse",
  )
}

///|
test "method-params: strict directive with simple params is legal" {
  assert_eq(eval_t262("function f(a){'use strict';return a} f(3)===3"), "OK")
}

///|
test "method-params: stray 'use strict' is not a directive" {
  assert_eq(
    eval_t262("function f([a]){var s='use strict';return a} f([4])===4"),
    "OK",
  )
}

///|
test "method-params: strict + default param is EE (function expr)" {
  assert_eq(
    eval_t262("function f(a=1){'use strict';return a}"),
    "THROW:SyntaxError:parse",
  )
}

///|
test "method-params: strict + array pattern is EE (function expr)" {
  assert_eq(
    eval_t262("function f([a]){'use strict';return a}"),
    "THROW:SyntaxError:parse",
  )
}

///|
test "method-params: strict + object pattern is EE (function expr)" {
  assert_eq(
    eval_t262("0,function({a}){'use strict';return a}"),
    "THROW:SyntaxError:parse",
  )
}

///|
test "method-params: strict + rest param is EE (function expr)" {
  assert_eq(
    eval_t262("function f(...a){'use strict';return a}"),
    "THROW:SyntaxError:parse",
  )
}

///|
test "method-params: strict + pattern is EE (function declaration)" {
  assert_eq(
    eval_t262("function f([a]){'use strict'}"),
    "THROW:SyntaxError:parse",
  )
}

///|
test "method-params: strict + pattern is EE (async generator)" {
  assert_eq(
    eval_t262("0,async function*([a]){'use strict';yield a}"),
    "THROW:SyntaxError:parse",
  )
}

///|
test "method-params: strict + pattern is EE (arrow)" {
  assert_eq(
    eval_t262("var f=([a])=>{'use strict';return a}"),
    "THROW:SyntaxError:parse",
  )
}

///|
test "method-params: super[index] in object method is SuperProperty, not SuperCall" {
  assert_eq(
    eval_t262(
      "var o={m(){var c;try{super[zzz]}catch(e){c=e}return c instanceof ReferenceError}}; o.m()===true",
    ),
    "OK",
  )
}

///|
test "method-params: delete super.x in class method is SuperProperty" {
  assert_eq(
    eval_t262(
      "class B{} class C extends B{m(){try{return delete super.x}catch(e){return e instanceof ReferenceError}}}; new C().m()===true",
    ),
    "OK",
  )
}

///|
test "method-params: static super property is not a parse error" {
  let r = eval_t262(
    "class B{static x(){return 7}} class C extends B{static m(){return super.x()}} C.m()===7",
  )
  assert_eq(r == "THROW:SyntaxError:parse", false)
}

///|
test "method-params: super() in non-constructor method stays an EE" {
  assert_eq(
    eval_t262("class C extends Object{m(){super()}}"),
    "THROW:SyntaxError:parse",
  )
}

///|
test "method-params: super.#private has no grammar production" {
  assert_eq(
    eval_t262("class C{#m=1; Child=class extends C{access(){return super.#m}}}"),
    "THROW:SyntaxError:parse",
  )
}

///|
test "method-params: super.#private() has no grammar production" {
  assert_eq(
    eval_t262(
      "class C{#m=function(){return 1}; Child=class extends C{method(){return super.#m()}}}",
    ),
    "THROW:SyntaxError:parse",
  )
}
