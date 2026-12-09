// Host-layer contract tests. These are intentionally written against the
// *published* surface only: if the core ever leaks an internal type, or the
// protocol translation drifts from the Completion Record, this file fails.

test "host(run_host): normal completion carries value and console trace" {
  let r = run_host("console.log('a'); console.log('b'); 7")
  assert_eq(r.ok, true)
  assert_eq(r.value, "7")
  assert_eq(r.output.length(), 2)
  assert_eq(r.output[0], "a")
  assert_eq(r.output[1], "b")
}

test "host(run_host): abrupt completion is reported, not swallowed" {
  let r = run_host("throw new TypeError('boom')")
  assert_eq(r.ok, false)
  assert_eq(r.error != "", true)
}

test "host(eval_t262): parse-phase SyntaxError" {
  assert_eq(eval_t262("var = ;"), "THROW:SyntaxError:parse")
}

test "host(eval_t262): runtime-phase constructor name" {
  assert_eq(eval_t262("throw new RangeError('x')"), "THROW:RangeError:runtime")
  assert_eq(eval_t262("null.x"), "THROW:TypeError:runtime")
}

test "host(eval_t262): normal completion" {
  assert_eq(eval_t262("var x = 1; x + 1;"), "OK")
  assert_eq(eval_t262("function f() { return 3 } f()"), "OK")
}

test "host(core isolation): protocol does not depend on checkpoint policy" {
  // The same source must produce the same protocol verdict with and without
  // a microtask checkpoint, otherwise the host policy has leaked into the
  // language's observable completion.
  assert_eq(eval_t262("Promise.resolve(1).then(function(){}); 0"), "OK")
  assert_eq(run_host("Promise.resolve(1).then(function(){}); 0").ok, true)
}

test "host(version): delegates to core" {
  assert_eq(version(), @jsmb.version())
}
