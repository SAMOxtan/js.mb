///|
/// 9.1 Environment Records / 16.1.5 GDI / TDZ tests.
/// Every expectation was recorded from Node v24 (vm) before implementation;
/// the same cases live in tools/p2/p2_oracle.mjs.
fn eev(src : String) -> String {
  match eval(src) {
    Ok(s) => s
    Err(e) => "ERR:" + e
  }
}

///|
test "envrec 9.1.1.1.6: TDZ throws before InitializeBinding" {
  assert_eq(
    str_contains(eev("{ console.log(x); let x = 1; }"), "ReferenceError"),
    true,
  )
  assert_eq(str_contains(eev("{ c; const c = 1; }"), "ReferenceError"), true)
}

///|
test "envrec 9.1.1.1.6: a block-level let shadows an outer var (TDZ)" {
  // Without a TDZ slot the engine would find the outer `var x` and print 1.
  assert_eq(
    str_contains(
      eev("var x = 1; { console.log(x); let x = 2; }"),
      "ReferenceError",
    ),
    true,
  )
}

///|
test "envrec 13.5.3: typeof a TDZ binding still throws" {
  assert_eq(
    str_contains(eev("{ typeof x; let x = 1; }"), "ReferenceError"),
    true,
  )
}

///|
test "envrec 9.1.1.1.5: writing to a TDZ binding throws" {
  assert_eq(str_contains(eev("{ y = 2; let y = 1; }"), "ReferenceError"), true)
}

///|
test "envrec 9.1.1.4: lexical bindings initialize and do not leak" {
  assert_eq(eev("{ let b = 4; b }"), "4")
  assert_eq(eev("var a = 0; { let a = 1; } a"), "0")
  assert_eq(eev("{ class K {} K.name }"), "K")
}

///|
test "envrec 8.2.6: var is function/global scoped, not block scoped" {
  assert_eq(eev("{ var v = 7; } v"), "7")
  assert_eq(eev("if (true) { var w = 3; } w"), "3")
  assert_eq(eev("function f(){ { var q = 9; } return q } f()"), "9")
}

///|
test "envrec 16.1.5: GDI pre-creates top-level var names as undefined" {
  assert_eq(eev("typeof v2; var v2 = 1;"), "undefined")
  assert_eq(eev("typeof gv2; var gv2 = 5;"), "undefined")
}

///|
test "envrec 9.1.1.3: a function's var does not leak to the global object" {
  assert_eq(eev("function f(){ var z = 1 } f(); typeof z"), "undefined")
}

///|
test "envrec: function declarations remain hoisted" {
  assert_eq(eev("function h(){ return 6 } h()"), "6")
  assert_eq(eev("h(); function h(){ return 6 }"), "6")
}

///|
test "envrec: const assignment still throws TypeError" {
  assert_eq(str_contains(eev("const c = 1; c = 2"), "TypeError"), true)
}
