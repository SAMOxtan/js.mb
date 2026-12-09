///|
/// 6.2.4 Completion Record invariants. Every assertion traces to a clause
/// of ECMA-262 17th edition; the suite is deliberately independent of the
/// evaluator so it survives the P2-S1 return-type migration unchanged.
fn vshort(v : Value) -> String {
  match v {
    VUndefined => "undefined"
    VNum(_) => "number"
    VStr(s) => "string:" + s
    _ => "value"
  }
}

///|
fn cshape(c : Comp) -> String {
  let k = match c.kind {
    CNormal => "normal"
    CThrow => "throw"
    CReturn => "return"
    CBreak => "break"
    CContinue => "continue"
    CInternal => "internal"
  }
  let v = match c.value {
    CVEmpty => "empty"
    CVHas(x) => vshort(x)
  }
  k + ":" + v + ":" + c.target
}

///|
fn rshape(r : Result[Value, Flow]) -> String {
  match r {
    Ok(v) => "ok:" + vshort(v)
    Err(FThrow(v)) => "throw:" + vshort(v)
    Err(FReturn(v)) => "return:" + vshort(v)
    Err(FBreak(t)) => "break:" + t
    Err(FContinue(t)) => "continue:" + t
    Err(FError(m)) => "internal:" + m
  }
}

///|
test "comp 6.2.4.1: NormalCompletion carries its value" {
  assert_eq(cshape(normal_c(VNum(1.0))), "normal:number:")
  assert_eq(cshape(normal_c(VUndefined)), "normal:undefined:")
}

///|
test "comp 6.2.4.2 / 6.2.4.3: throw and return are abrupt" {
  assert_eq(cshape(throw_c(VStr("e"))), "throw:string:e:")
  assert_eq(cshape(return_c(VNum(3.0))), "return:number:")
  assert_eq(is_abrupt(throw_c(VStr("e"))), true)
  assert_eq(is_abrupt(return_c(VNum(3.0))), true)
}

///|
test "comp: break/continue keep an empty [[Value]] and their [[Target]]" {
  assert_eq(cshape(break_c("outer")), "break:empty:outer")
  assert_eq(cshape(continue_c("inner")), "continue:empty:inner")
  assert_eq(is_abrupt(break_c("")), true)
  assert_eq(is_abrupt(continue_c("")), true)
}

///|
test "comp: internal completion keeps its diagnostic String" {
  assert_eq(cshape(internal_c("bad state")), "internal:string:bad state:")
  assert_eq(is_abrupt(internal_c("bad state")), true)
}

///|
test "comp 6.2.4.4: UpdateEmpty fills an empty [[Value]]" {
  let c = update_empty(break_c("outer"), VNum(7.0))
  assert_eq(cshape(c), "break:number:outer")
  assert_eq(is_abrupt(c), true)
}

///|
test "comp 6.2.4.4: UpdateEmpty is a no-op when [[Value]] is not empty" {
  let c = update_empty(normal_c(VNum(1.0)), VNum(2.0))
  assert_eq(cshape(c), "normal:number:")
  match comp_value(c) {
    VNum(d) => assert_eq(d == 1.0, true)
    _ => assert_eq(true, false)
  }
}

///|
test "comp 6.2.4.4: abrupt records with a value are returned unchanged" {
  let c = update_empty(throw_c(VStr("keep")), VNum(9.0))
  assert_eq(cshape(c), "throw:string:keep:")
}

///|
test "comp 6.2.4.4: UpdateEmpty preserves [[Type]] and [[Target]]" {
  let c = update_empty(continue_c("loop"), VUndefined)
  assert_eq(cshape(c), "continue:undefined:loop")
}

///|
test "comp 6.2.4: only CNormal is a normal completion" {
  assert_eq(is_abrupt(normal_c(VUndefined)), false)
  assert_eq(is_abrupt(break_c("")), true)
  assert_eq(is_abrupt(continue_c("")), true)
  assert_eq(is_abrupt(internal_c("x")), true)
}

///|
test "comp: an unfilled [[Value]] projects to undefined" {
  assert_eq(vshort(comp_value(break_c(""))), "undefined")
  assert_eq(vshort(comp_value(normal_empty_probe())), "undefined")
}

// Exercises the empty-value constructor used by break/continue.

///|
fn normal_empty_probe() -> Comp {
  empty_c(CNormal, "")
}

///|
test "comp bridge: Ok / FThrow / FReturn round-trip" {
  assert_eq(rshape(result_of_comp(comp_of_result(Ok(VNum(5.0))))), "ok:number")
  assert_eq(
    rshape(result_of_comp(comp_of_result(Err(FThrow(VStr("e")))))),
    "throw:string:e",
  )
  assert_eq(
    rshape(result_of_comp(comp_of_result(Err(FReturn(VNum(2.0)))))),
    "return:number",
  )
}

///|
test "comp bridge: FBreak / FContinue / FError round-trip without loss" {
  assert_eq(
    rshape(result_of_comp(comp_of_result(Err(FBreak("outer"))))),
    "break:outer",
  )
  assert_eq(
    rshape(result_of_comp(comp_of_result(Err(FContinue("inner"))))),
    "continue:inner",
  )
  assert_eq(
    rshape(result_of_comp(comp_of_result(Err(FError("bad"))))),
    "internal:bad",
  )
}

///|
test "comp bridge: an empty completion is filled before projection" {
  assert_eq(rshape(result_of_comp(break_c("L"))), "break:L")
  assert_eq(rshape(result_of_comp(empty_c(CNormal, ""))), "ok:undefined")
}
