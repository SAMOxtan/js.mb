///|
/// 6.2.5 Reference Record tests. End-to-end expectations were recorded from
/// Node v24 (vm) before the implementation; see tools/p2/p2_oracle.mjs.
fn rev(src : String) -> String {
  match eval(src) {
    Ok(s) => s
    Err(e) => "ERR:" + e
  }
}

///|
test "ref 6.2.5.2: unresolvable reference is detected" {
  let r = ref_unresolvable("nope", false)
  assert_eq(is_unresolvable_reference(r), true)
  assert_eq(is_property_reference(r), false)
  let rt = new_rt()
  match get_value(rt, r) {
    Err(FThrow(_)) => ()
    _ => assert_eq(true, false)
  }
}

///|
test "ref 6.2.5.7: GetThisValue returns the property base" {
  let r = ref_prop(VNum(7.0), "x", false)
  assert_eq(is_property_reference(r), true)
  assert_eq(is_unresolvable_reference(r), false)
  match get_this_value(r) {
    VNum(d) => assert_eq(d == 7.0, true)
    _ => assert_eq(true, false)
  }
  let er = ref_env(3, "a", false)
  assert_eq(is_property_reference(er), false)
}

///|
test "ref 6.2.5.5: null and undefined property bases throw TypeError" {
  assert_eq(str_contains(rev("null.x"), "TypeError"), true)
  assert_eq(str_contains(rev("undefined.x"), "TypeError"), true)
  assert_eq(str_contains(rev("null['x']"), "TypeError"), true)
  assert_eq(str_contains(rev("var u; u.y"), "TypeError"), true)
}

///|
test "ref 6.2.5.6: writing to a nullish property base throws TypeError" {
  assert_eq(str_contains(rev("null.x = 1"), "TypeError"), true)
  assert_eq(str_contains(rev("undefined.y = 2"), "TypeError"), true)
}

///|
test "ref 6.2.5.5: optional chaining short-circuits before GetValue" {
  assert_eq(rev("var a = null; a?.x"), "undefined")
  assert_eq(rev("var o = {p: null}; o.p?.z"), "undefined")
}

///|
test "ref 6.2.5: ordinary property reads and writes are unchanged" {
  assert_eq(rev("var o = {}; o.x"), "undefined")
  assert_eq(rev("var o = {}; o.x = 3; o.x"), "3")
  assert_eq(rev("var o = {a:1}; o['a']"), "1")
  assert_eq(rev("var o = {}; o['k'] = 5; o.k"), "5")
}

///|
test "ref 6.2.5.6: strict unresolvable assignment throws ReferenceError" {
  assert_eq(
    str_contains(rev("\"use strict\"; undeclared_x = 1"), "ReferenceError"),
    true,
  )
}

///|
test "ref 6.2.5.6: non-strict unresolvable assignment creates a global" {
  assert_eq(rev("undeclared_y = 5; undeclared_y"), "5")
}

///|
test "ref 6.2.5.6: assignment to a const binding throws TypeError" {
  assert_eq(str_contains(rev("const c = 1; c = 2"), "TypeError"), true)
}
