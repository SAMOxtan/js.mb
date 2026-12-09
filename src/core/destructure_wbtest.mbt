///|
/// 8.6.2 destructuring assignment / 8.4.5 NamedEvaluation tests.
/// Expectations recorded from Node v24 (vm) before implementation; see
/// tools/p2/p2_oracle.mjs.
fn dev(src : String) -> String {
  match eval(src) {
    Ok(s) => s
    Err(e) => "ERR:" + e
  }
}

///|
test "destructure 13.15.1: object assignment pattern" {
  assert_eq(
    dev("const o = {a:1,b:2}; var a,b; ({a,b} = o); a + ',' + b"),
    "1,2",
  )
  assert_eq(dev("var a,b; ({a,b} = {a:1,b:2}); a+b"), "3")
}

///|
test "destructure 13.15.1: array assignment pattern and holes" {
  assert_eq(dev("var x,y; [x,y] = [3,4]; x + ',' + y"), "3,4")
  assert_eq(dev("var x,y; [x,,y] = [1,2,3]; x + ',' + y"), "1,3")
}

///|
test "destructure 8.6.3: array rest element" {
  assert_eq(dev("var a,b; [a,...b] = [1,2,3]; a + ',' + b.length"), "1,2")
}

///|
test "destructure 13.15.1: nested patterns and member targets" {
  assert_eq(dev("var o={}; ({a: o.x} = {a:5}); o.x"), "5")
  assert_eq(dev("var a,b; [[a],{b}] = [[7],{b:8}]; a + ',' + b"), "7,8")
}

///|
test "destructure 6.2.5.6: PutValue through a Reference, not a raw env write" {
  // A destructuring target that is a const binding must still throw.
  assert_eq(str_contains(dev("const a = 1; ({a} = {a:2})"), "TypeError"), true)
  // A nullish RHS base must throw TypeError via GetValue.
  assert_eq(str_contains(dev("var a; ({a} = null)"), "TypeError"), true)
}

///|
test "destructure 8.4.5: NamedEvaluation on declarations and assignments" {
  assert_eq(dev("var t = function(){}; t.name"), "t")
  assert_eq(dev("let g = function(){}; g.name"), "g")
  assert_eq(dev("var f = function named(){}; f.name"), "named")
}

///|
test "destructure 8.4.5: member assignment does not name the function" {
  // Node oracle: `o.m = function(){}` leaves name == "".
  assert_eq(dev("var o = {}; o.m = function(){}; o.m.name"), "")
}

///|
test "destructure 8.6.4: invalid targets are still rejected" {
  assert_eq(str_contains(dev("(a?.b) = 1"), "SyntaxError"), true)
}
