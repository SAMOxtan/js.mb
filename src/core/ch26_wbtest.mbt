///|
/// Clause 26 white-box tests: WeakRef (26.1) and FinalizationRegistry (26.2).
/// The arena cannot collect, so `deref()` always returns its target and cleanup
/// callbacks are never auto-run — those are documented limitations. The tests
/// pin down the deterministic parts: constructor validation, deref identity and
/// the register / unregister bookkeeping.
fn ev26(src : String) -> String {
  match eval(src) {
    Ok(s) => s
    Err(e) => "ERR:" + e
  }
}

// ---------------------------------------------------------------------------
// 26.1 WeakRef.

///|
test "ch26(WeakRef): deref returns the original target" {
  assert_eq(
    ev26("let o = {a:1}; let w = new WeakRef(o); w.deref() === o"),
    "true",
  )
  assert_eq(ev26("let o = {a: 42}; let w = new WeakRef(o); w.deref().a"), "42")
}

///|
test "ch26(WeakRef): target must be an object" {
  assert_eq(
    ev26("new WeakRef(5)"),
    "ERR:Uncaught TypeError: WeakRef target must be an object",
  )
}

// ---------------------------------------------------------------------------
// 26.2 FinalizationRegistry.

///|
test "ch26(FinalizationRegistry): register then unregister by token" {
  assert_eq(
    ev26(
      "let fr = new FinalizationRegistry(() => {}); let t = {}; let tok = {}; fr.register(t, 'held', tok); fr.unregister(tok)",
    ),
    "true",
  )
}

///|
test "ch26(FinalizationRegistry): second unregister returns false" {
  assert_eq(
    ev26(
      "let fr = new FinalizationRegistry(() => {}); let t = {}; let tok = {}; fr.register(t, 'h', tok); fr.unregister(tok); fr.unregister(tok)",
    ),
    "false",
  )
}

///|
test "ch26(FinalizationRegistry): duplicate token is allowed" {
  // 26.2.3.1 has NO "token already in use" check: the same unregister
  // token may be registered repeatedly, and unregister removes ALL cells
  // carrying it (Node 24 / return-undefined-register-symbol.js).
  assert_eq(
    ev26(
      "let fr = new FinalizationRegistry(() => {}); let a = {}; let b = {}; let tok = {}; fr.register(a, 'x', tok); fr.register(b, 'y', tok)",
    ),
    "undefined",
  )
}

///|
test "ch26(FinalizationRegistry): register target must be an object" {
  assert_eq(
    ev26("let fr = new FinalizationRegistry(() => {}); fr.register(5, 'x')"),
    "ERR:Uncaught TypeError: FinalizationRegistry.prototype.register target must be an object",
  )
}

///|
test "ch26(FinalizationRegistry): unregister token must be an object" {
  assert_eq(
    ev26("let fr = new FinalizationRegistry(() => {}); fr.unregister()"),
    "ERR:Uncaught TypeError: FinalizationRegistry unregister token must be an object",
  )
}

///|
test "ch26(FinalizationRegistry): cleanup must be a function" {
  assert_eq(
    ev26("new FinalizationRegistry(5)"),
    "ERR:Uncaught TypeError: FinalizationRegistry cleanup must be a function",
  )
}
