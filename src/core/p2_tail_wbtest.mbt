///|
/// P2 tail: expression layer unified on Completion Records, Reference-based
/// `delete`, and 14.7.4.2 CreatePerIterationEnvironment. These are the three
/// gaps that COMPAT.md carried into the P3 boundary; each has a regression
/// test here so a later P3 module-graph change cannot silently undo them.
fn p2_err(src : String) -> String {
  match eval(src) {
    Ok(s) => "OK:" + s
    Err(e) => "ERR:" + e
  }
}

///|
test "p2-tail: delete routes through the Reference layer" {
  // 7.2.1 RequireObjectCoercible: a nullish property base is a TypeError,
  // not a silent `true` from an invalid object id.
  assert_eq(p2_err("delete null.x").contains("TypeError"), true)
  assert_eq(p2_err("delete undefined.x").contains("TypeError"), true)
  // `void <expr>` is not a Reference, so deleting it is a non-strict no-op.
  assert_eq(p2_err("delete void 0"), "OK:true")
  assert_eq(p2_err("delete (void 0).x").contains("TypeError"), true)
  // Non-reference operands and ordinary property deletion are unchanged.
  assert_eq(p2_err("delete 1"), "OK:true")
  assert_eq(p2_err("var o = {x:1}; delete o.x; o.x"), "OK:undefined")
  assert_eq(p2_err("var o = {x:1}; delete o['x']"), "OK:true")
  // The base expression is still evaluated exactly once.
  assert_eq(
    p2_err(
      "var n = 0; var o = { get p() { n++; return {x:1}; } }; delete o.p.x; n",
    ),
    "OK:1",
  )
}

///|
test "p2-tail: for (let ...) gets a per-iteration Environment Record" {
  // 14.7.4.2: each closure captures its OWN iteration's binding, not the
  // single loop-head binding. A copy-semantics implementation returns 3,3,3.
  assert_eq(
    p2_err(
      "var fns = []; for (let i = 0; i < 3; i++) { fns.push(function(){ return i; }); } fns[0]() + ',' + fns[1]() + ',' + fns[2]()",
    ),
    "OK:0,1,2",
  )
  assert_eq(
    p2_err(
      "var fns = []; for (let i = 0; i < 3; i++) fns.push(() => i); fns[0]() + ',' + fns[1]() + ',' + fns[2]()",
    ),
    "OK:0,1,2",
  )
  // The loop head still sees the updated value on the next iteration.
  assert_eq(
    p2_err("var s = 0; for (let i = 0; i < 4; i++) { s = s + i; } s"),
    "OK:6",
  )
  // `var` heads keep one shared binding (no per-iteration Record).
  assert_eq(
    p2_err(
      "var fns = []; for (var j = 0; j < 3; j++) { fns.push(function(){ return j; }); } fns[0]() + ',' + fns[1]() + ',' + fns[2]()",
    ),
    "OK:3,3,3",
  )
  // const is still immutable inside the per-iteration Record.
  assert_eq(
    p2_err("for (const k = 0; k < 1; k++) { k = 1; }").contains("TypeError"),
    true,
  )
}

///|
test "p2-tail: expression Completions preserve values and abrupt records" {
  // The expression layer now returns Comp; these assert no completion value
  // or abrupt propagation was lost at the boundary.
  assert_eq(p2_err("1; 2; 3"), "OK:3")
  assert_eq(p2_err("var a = 1, b = 2; a < b ? a + b : 0"), "OK:3")
  assert_eq(
    p2_err("try { throw new RangeError('x'); } catch (e) { e.name }"),
    "OK:RangeError",
  )
  assert_eq(p2_err("null.x").contains("TypeError"), true)
  assert_eq(p2_err("typeof undeclared_name_xyz"), "OK:undefined")
  assert_eq(p2_err("[1,2,3].map(x => x * 2).join(',')"), "OK:2,4,6")
}

///|
test "p2-tail: object rest in destructuring assignment" {
  assert_eq(
    p2_err(
      "var a, b; ({a, ...b} = {a:1, x:2, y:3}); a + ':' + Object.keys(b).join(',')",
    ),
    "OK:1:x,y",
  )
  assert_eq(
    p2_err("var a, b; ({a, ...b} = {}); a + ':' + Object.keys(b).length"),
    "OK:undefined:0",
  )
  assert_eq(
    p2_err("var k = 'a', a, b; ({[k]: a, ...b} = {a:1, z:9}); a + ':' + b.z"),
    "OK:1:9",
  )
  // A RestElement must be last and a simple target (8.6.4 early error).
  assert_eq(
    p2_err("var a, b; ({...b, a} = {a:1})").contains("SyntaxError"),
    true,
  )
}
