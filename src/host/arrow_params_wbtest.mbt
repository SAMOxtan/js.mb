// Regression guard for I-023: ArrowParameters must cover
// ArrowFormalParameters : ( UniqueFormalParameters? ). Every case maps to
// a real test262 template from ci_failures_48551024217.json.gz.
// Normative source: tc39/ecma262 main spec.html, sec-arrow-function-definitions
// (Supplemental Syntax + Static Semantics: Early Errors) and 12.7.1
// `Identifier : IdentifierName but not ReservedWord`.
// R3b additions lock the two regression classes found by CI run 48558110855.

///|
test "arrow-params: array binding pattern in arrow head" {
  assert_eq(eval_t262("var f=([a,b])=>a+b; f([1,2])===3"), "OK")
}

///|
test "arrow-params: object binding pattern in arrow head" {
  assert_eq(eval_t262("var f=({a,b})=>a+b; f({a:1,b:2})===3"), "OK")
}

///|
test "arrow-params: binding pattern with initializer" {
  assert_eq(eval_t262("var f=([a,b]=[1,2])=>a+b; f()===3"), "OK")
}

///|
test "arrow-params: rest binding pattern" {
  assert_eq(eval_t262("var f=(...[a,b])=>a+b; f(3,4)===7"), "OK")
}

///|
test "arrow-params: nested binding pattern" {
  assert_eq(eval_t262("var f=([[a],{b}])=>a+b; f([[1],{b:2}])===3"), "OK")
}

///|
test "arrow-params: nested object pattern" {
  assert_eq(eval_t262("var f=({a:[x]})=>x; f({a:[9]})===9"), "OK")
}

///|
test "arrow-params: plain arrow still works" {
  assert_eq(eval_t262("var f=(a)=>a; f(5)===5"), "OK")
}

///|
test "arrow-params: paren array expression falls back to cover grammar" {
  assert_eq(eval_t262("var a=1,b=2; ([a,b]).length===2"), "OK")
}

///|
test "arrow-params: paren object expression falls back" {
  assert_eq(eval_t262("var x=({a:1}); x.a===1"), "OK")
}

///|
test "arrow-params: paren assignment expression falls back" {
  assert_eq(eval_t262("var a; (a=3)===3"), "OK")
}

///|
test "arrow-params: UniqueFormalParameters rejects duplicate names" {
  assert_eq(eval_t262("var f=(a,a)=>a; f(1,2)"), "THROW:SyntaxError:parse")
}

///|
test "arrow-params: UniqueFormalParameters rejects pattern+name duplicate" {
  assert_eq(eval_t262("var f=([a],a)=>a"), "THROW:SyntaxError:parse")
}

///|
test "arrow-params: no LineTerminator between ArrowParameters and =>" {
  assert_eq(eval_t262("var f=(a)\n=>a"), "THROW:SyntaxError:parse")
}

///|
test "arrow-params: use strict + non-simple ArrowParameters is EE" {
  assert_eq(
    eval_t262("var f=([a])=>{'use strict'; return a}"),
    "THROW:SyntaxError:parse",
  )
}

///|
test "arrow-params: BoundNames vs ConciseBody lexical names is EE" {
  assert_eq(
    eval_t262("var f=([a])=>{let a=1; return a}"),
    "THROW:SyntaxError:parse",
  )
}

///|
test "arrow-params: object pattern with computed-ish key" {
  assert_eq(eval_t262("var f=({x:y})=>y; f({x:4})===4"), "OK")
}

///|
test "arrow-params: escaped ReservedWord is not a BindingIdentifier" {
  assert_eq(
    eval_t262("var x = ({ bre\\u0061k }) => {};"),
    "THROW:SyntaxError:parse",
  )
}

///|
test "arrow-params: unescaped ReservedWord shorthand in arrow head" {
  assert_eq(
    eval_t262("var x = ({ default }) => {};"),
    "THROW:SyntaxError:parse",
  )
}

///|
test "arrow-params: escaped ReservedWord in array pattern" {
  assert_eq(
    eval_t262("var x = ([bre\\u0061k]) => {};"),
    "THROW:SyntaxError:parse",
  )
}

///|
test "arrow-params: ReservedWord as ordinary formal parameter" {
  assert_eq(eval_t262("function f(break){}"), "THROW:SyntaxError:parse")
}

///|
test "arrow-params: literal is not a formal parameter" {
  assert_eq(eval_t262("function f(1){}"), "THROW:SyntaxError:parse")
}

///|
test "arrow-params: parenthesized arrow called immediately" {
  assert_eq(eval_t262("(() => 1)() === 1"), "OK")
}

///|
test "arrow-params: multi-arg parenthesized arrow called immediately" {
  assert_eq(eval_t262("((a,b)=>a+b)(1,4)===5"), "OK")
}

///|
test "arrow-params: await shorthand inside static block arrow" {
  assert_eq(
    eval_t262("class C { static { (() => ({ await })); } }; 1===1"),
    "OK",
  )
}

///|
test "arrow-params: await binding inside static block arrow" {
  assert_eq(
    eval_t262("class C { static { (() => { const await = 0; }); } }; 1===1"),
    "OK",
  )
}

///|
test "arrow-params: contextual keywords remain legal bindings" {
  assert_eq(
    eval_t262("var f=({get, set, of, async})=>get; f({get:1})===1"),
    "OK",
  )
}
