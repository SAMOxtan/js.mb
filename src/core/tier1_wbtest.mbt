///|
/// Tier-1 bytecode JIT differential tests.
///
/// Every case runs the same Script twice: once with the bytecode tier
/// disabled (AST interpreter, the semantic reference) and once with it
/// enabled. All eight EvalOutcome fields must match, so a divergence in
/// ToNumber/-0/NaN, Reference resolution, Completion Records, thrown error
/// names, console output or global bindings fails the build. The counters
/// at the end prove the dispatcher actually ran, guarding against a tier
/// that is compiled but never entered.

///|
fn t1_arr_eq(a : Array[String], b : Array[String]) -> Bool {
  if a.length() != b.length() {
    return false
  }
  let mut i = 0
  while i < a.length() {
    if a[i] != b[i] {
      return false
    }
    i = i + 1
  }
  true
}

///|
/// Returns "" on equivalence, otherwise the name of the first diverging
/// field. Kept as a plain value so the helper needs no error-typed signature.
fn t1_diff(src : String) -> String {
  t1_enabled[0] = false
  let a = evaluate(src, false)
  t1_enabled[0] = true
  let b = evaluate(src, false)
  if b.kind != a.kind {
    return "kind"
  }
  if b.value != a.value {
    return "value"
  }
  if b.error_name != a.error_name {
    return "error_name"
  }
  if b.phase != a.phase {
    return "phase"
  }
  if b.message != a.message {
    return "message"
  }
  if t1_arr_eq(b.output, a.output) == false {
    return "output"
  }
  if t1_arr_eq(b.global_keys, a.global_keys) == false {
    return "global_keys"
  }
  if b.module_state != a.module_state {
    return "module_state"
  }
  ""
}

///|
test "tier1(JIT): arithmetic, literals and identifiers" {
  assert_eq(
    t1_diff("(function(){ var x = 1 + 2 * 3; x = x - 4; return x / 2; })()"),
    "",
  )
  assert_eq(t1_diff("(function(){ return 1 / -0; })()"), "")
  assert_eq(t1_diff("(function(){ return '0x10' - 0; })()"), "")
  assert_eq(t1_diff("(function(){ return NaN !== NaN && 0 === -0; })()"), "")
  assert_eq(t1_diff("(function(){ return '5' | 0; })()"), "")
  assert_eq(t1_diff("(function(){ return 2 ** -1; })()"), "")
  assert_eq(t1_diff("(function(){ return undefined; })()"), "")
}

///|
test "tier1(JIT): assignment, sequence and conditional" {
  assert_eq(t1_diff("(function(){ var i = 0; i = i + 1; return i; })()"), "")
  assert_eq(
    t1_diff("(function(){ var a = 0, b = 1; return (a, b, a + b); })()"),
    "",
  )
  assert_eq(
    t1_diff("(function(){ var x = 1; return x > 0 ? 'yes' : 'no'; })()"),
    "",
  )
  assert_eq(
    t1_diff("(function(){ var x = 0; x = ({a: 1}).a; return x; })()"),
    "",
  )
  // ECall / EMember / EIndex / EUnary / EUpdate are SLOW delegates.
  assert_eq(
    t1_diff(
      "(function(){ var o = { a: 3 }; return o.a + o['a'] + typeof o; })()",
    ),
    "",
  )
  assert_eq(t1_diff("(function(){ var i = 0; i++; return i; })()"), "")
}

///|
test "tier1(JIT): control flow and loop cap" {
  assert_eq(
    t1_diff(
      "(function(){ var s = 0; var i = 0; while (i < 10) { s = s + i; i = i + 1; } return s; })()",
    ),
    "",
  )
  assert_eq(
    t1_diff(
      "(function(){ var x = 0; if (x === 0) { x = 1; } else { x = 2; } return x; })()",
    ),
    "",
  )
  assert_eq(t1_diff("(function(){ return; })()"), "")
  // 14.7.2.2: the back edge must exit at the same 100000-iteration cap.
  assert_eq(
    t1_diff(
      "(function(){ var n = 0; while (true) { n = n + 1; } return n; })()",
    ),
    "",
  )
}

///|
test "tier1(JIT): abrupt completions and slow-path statements" {
  assert_eq(t1_diff("(function(){ throw new Error('boom'); })()"), "")
  assert_eq(
    t1_diff("(function(){ try { throw 1; } catch (e) { return e; } })()"),
    "",
  )
  assert_eq(t1_diff("(function(){ return eval('1 + 2'); })()"), "")
  assert_eq(t1_diff("(function(){ with ({a: 1}) { return a; } })()"), "")
  assert_eq(
    t1_diff("(function(){ for (var i = 0; i < 3; i = i + 1) { } return i; })()"),
    "",
  )
  assert_eq(
    t1_diff("(function(){ var f = function(n){ return n; }; return f(7); })()"),
    "",
  )
}

///|
test "tier1(JIT): dispatcher observability counters" {
  let units_before = t1_units[0]
  let ops_before = t1_ops[0]
  assert_eq(
    t1_diff(
      "(function(){ var s = 0; var i = 0; while (i < 50) { s = s + i; i = i + 1; } return s; })()",
    ),
    "",
  )
  assert_eq(t1_units[0] > units_before, true)
  assert_eq(t1_ops[0] > ops_before, true)
}
