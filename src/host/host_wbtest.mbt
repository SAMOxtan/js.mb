// Host-layer contract tests. These are intentionally written against the
// *published* surface only: if the core ever leaks an internal type, or the
// protocol translation drifts from the Completion Record, this file fails.

///|
test "host(run_host): normal completion carries value and console trace" {
  let r = run_host("console.log('a'); console.log('b'); 7")
  assert_eq(r.ok, true)
  assert_eq(r.value, "7")
  assert_eq(r.output.length(), 2)
  assert_eq(r.output[0], "a")
  assert_eq(r.output[1], "b")
}

///|
test "host(run_host): abrupt completion is reported, not swallowed" {
  let r = run_host("throw new TypeError('boom')")
  assert_eq(r.ok, false)
  assert_eq(r.error != "", true)
}

///|
test "host(eval_t262): parse-phase SyntaxError" {
  assert_eq(eval_t262("var = ;"), "THROW:SyntaxError:parse")
}

///|
test "host(eval_t262): runtime-phase constructor name" {
  assert_eq(eval_t262("throw new RangeError('x')"), "THROW:RangeError:runtime")
  // An engine-generated TypeError, so the protocol is checked end-to-end
  // rather than only through an explicit `throw`. `null.x` is deliberately
  // NOT used here: the current evaluator still returns undefined for a
  // nullish property base, which is a 6.2.5 GetValue gap owned by P2, not
  // a host-layer concern. See the P2 invariant on unresolvable references.
  assert_eq(
    eval_t262("Object.defineProperty({}, 'x', 1)"),
    "THROW:TypeError:runtime",
  )
}

///|
test "host(eval_t262): normal completion" {
  assert_eq(eval_t262("var x = 1; x + 1;"), "OK")
  assert_eq(eval_t262("function f() { return 3 } f()"), "OK")
}

///|
test "host(core isolation): protocol does not depend on checkpoint policy" {
  // The same source must produce the same protocol verdict with and without
  // a microtask checkpoint, otherwise the host policy has leaked into the
  // language's observable completion.
  assert_eq(eval_t262("Promise.resolve(1).then(function(){}); 0"), "OK")
  assert_eq(run_host("Promise.resolve(1).then(function(){}); 0").ok, true)
}

///|
test "host(version): delegates to core" {
  assert_eq(version(), @jsmb.version())
}

// R6 regression guard: test262 `flags: [async]` runner contract.
// This is the EXACT shim injected by tools/t262/full_gap.py ASYNC_DONE_SHIM;
// keep the two in sync (tools/t262/verify_async_shim.py asserts it).

///|
let async_done_shim : String = "var __t262DoneState = 0;\n" +
  "globalThis.$DONE = function (error) {\n" +
  "  if (__t262DoneState !== 0) { console.log(\"__T262_DONE_MULTIPLE__\"); return; }\n" +
  "  if (arguments.length === 0 || error === undefined) {\n" +
  "    __t262DoneState = 1;\n" +
  "    console.log(\"__T262_DONE_PASS__\");\n" +
  "  } else {\n" +
  "    __t262DoneState = 2;\n" +
  "    console.log(\"__T262_DONE_FAIL__\");\n" +
  "  }\n" +
  "};\n"

///|
fn async_src(body : String) -> String {
  async_done_shim + body
}

///|
test "host(eval_t262_async): one $DONE() settles PASS" {
  assert_eq(eval_t262_async(async_src("$DONE();")), "OK")
}

///|
test "host(eval_t262_async): $DONE(undefined) settles PASS" {
  assert_eq(eval_t262_async(async_src("$DONE(undefined);")), "OK")
}

///|
test "host(eval_t262_async): $DONE() from a Promise reaction (job drain)" {
  assert_eq(
    eval_t262_async(
      async_src("Promise.resolve(1).then(function(){ $DONE(); });"),
    ),
    "OK",
  )
}

///|
test "host(eval_t262_async): $DONE from async function body (await)" {
  assert_eq(
    eval_t262_async(
      async_src("(async function(){ await Promise.resolve(1); $DONE(); })();"),
    ),
    "OK",
  )
}

///|
test "host(eval_t262_async): $DONE(err) settles FAIL" {
  assert_eq(
    eval_t262_async(async_src("$DONE(new TypeError('x'));")),
    "THROW:Test262Error:runtime",
  )
}

///|
test "host(eval_t262_async): double settle is FAIL" {
  assert_eq(
    eval_t262_async(async_src("$DONE(); $DONE();")),
    "THROW:Test262Error:runtime",
  )
}

///|
test "host(eval_t262_async): never settled is FAIL, not a silent drop" {
  assert_eq(eval_t262_async(async_src("1;")), "THROW:Test262Error:runtime")
}

///|
test "host(eval_t262_async): parse-phase failure keeps SyntaxError:parse" {
  assert_eq(eval_t262_async(async_src("var = ;")), "THROW:SyntaxError:parse")
}

///|
test "host(eval_t262_async): synchronous runtime throw is a FAIL" {
  assert_eq(
    eval_t262_async(async_src("throw new RangeError('boom');")),
    "THROW:RangeError:runtime",
  )
}

///|
test "host(eval_t262): the shim does not disturb plain observations" {
  assert_eq(eval_t262(async_src("1 + 1;")), "OK")
}
