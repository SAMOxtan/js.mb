/// 13.1.7 / 13.2.13 / 13.15.2 / 14.13.13 completion-value tests.
/// Expected values were recorded from Node v24 (vm.runInNewContext) as an
/// independent oracle before these assertions were written; see
/// tools/p2_oracle.mjs for the exact oracle harness.

fn scv(src : String) -> String {
  match eval(src) {
    Ok(s) => s
    Err(e) => "ERR:" + e
  }
}

test "comp stmt 13.2.13: a block propagates its completion value" {
  assert_eq(scv("{ 1; }"), "1")
  assert_eq(scv("{ }"), "undefined")
  assert_eq(scv("{ 1; 2; 3; }"), "3")
  assert_eq(scv("{ { 7; } }"), "7")
}

test "comp stmt 13.1.7: an empty statement inherits the previous value" {
  assert_eq(scv("1; ; 2;"), "2")
  assert_eq(scv("1; var q = 9;"), "1")
  assert_eq(scv(";"), "undefined")
}

test "comp stmt 14.3.3: if propagates the taken branch's value" {
  assert_eq(scv("if (true) { 2; }"), "2")
  assert_eq(scv("if (false) 1;"), "undefined")
  assert_eq(scv("if (false) 1; else 4;"), "4")
  assert_eq(scv("var x = 0; if (true) { x = 3; }"), "3")
}

test "comp stmt 13.15.2: try/catch/finally completion rules" {
  assert_eq(scv("try { 5 } catch (e) {}"), "5")
  assert_eq(scv("try { 5 } finally { }"), "5")
  // A normal finally does NOT override the try completion value.
  assert_eq(scv("try { 5 } finally { 9; }"), "5")
  assert_eq(scv("try { throw new Error('x'); 5 } catch (e) { 7 }"), "7")
  // An abrupt finally does override it.
  assert_eq(str_contains(scv("try { 5 } finally { throw new Error('f') }"),
                         "Error: f"), true)
}

test "comp stmt 14.13.13: labelled statement keeps the item's value" {
  assert_eq(scv("L: { 4; }"), "4")
}

test "comp stmt: abrupt completions still propagate out of the list" {
  assert_eq(str_contains(scv("1; throw new RangeError('x'); 2;"), "RangeError"), true)
  assert_eq(str_contains(scv("function f(){ 1; return 2 } f()"), "2"), true)
}

test "comp stmt 6.2.4.4: the facade projects an empty [[Value]] to undefined" {
  assert_eq(scv("while (false) { }"), "undefined")
  assert_eq(scv("var a = 1;"), "undefined")
}

test "comp stmt 18.2.1.1: direct eval inherits the caller's environment" {
  // Node oracle: `eval("1; 2;")` yields 2, and the eval body sees the
  // caller's bindings. A top-level `return` inside eval is a SyntaxError in
  // Node, so no assertion here claims otherwise; the engine's legacy
  // acceptance of it is documented as a deliberate limitation, not a
  // spec-aligned behaviour.
  assert_eq(scv("var r = eval('1; 2;'); r"), "2")
  assert_eq(scv("var k = 5; var r = eval('k + 1'); r"), "6")
}
