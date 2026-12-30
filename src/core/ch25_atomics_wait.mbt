// ---------------------------------------------------------------------------
// Clause 25.5: Atomics.wait / waitAsync / notify algorithm layer.
//
// The engine is single-agent: no other agent can ever wake a waiter. That is
// not a shortcut around the spec — DoWait's observable steps are the
// ValidateSharedIntegerTypedArray check, ToIndex(index), the ContentType
// coercion of `value`, ToNumber(timeout), ToIntegerOrInfinity(count), and the
// first atomic load. With no possible notifier, the blocking phase can only
// end in "not-equal" (value differs) or "timed-out" (the implementation's
// DoWait result once no wake can occur). This layer owns those exact steps;
// the generic atomic RMW dispatcher never sees these method names.

///|
/// 25.5.x step: coerce `value` to the view's ContentType (ToInt32 for an
/// Int32Array, ToBigInt64 for a BigInt64Array). The coercion happens AFTER
/// ToIndex(index) and is observable through valueOf / @@toPrimitive.
fn atm_coerce_value(rt : RT, tid : Int32, v : Value) -> Result[Value, Flow] {
  if atomics_is_big(rt.objs[tid].kind) {
    let t = match atomics_big_coerce(rt, v) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(
      VBigInt(
        atomics_big_text(
          rt.objs[tid].kind,
          ch21_int64_of_str(
            match t {
              VBigInt(s) => s
              _ => "0"
            },
          ),
        ),
      ),
    )
  }
  let d = match to_number_checked(v, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  Ok(VNum(c25_to_int32(VNum(d), rt).to_double()))
}

///|
/// 25.5.x: ToNumber(timeout); NaN → +Infinity; negative → 0; finite values
/// keep their magnitude for the (here non-blocking) wait phase.
fn atm_timeout(rt : RT, v : Value) -> Result[Double, Flow] {
  let mut t = match to_number_checked(v, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if is_nan(t) {
    t = inf()
  } else if t < 0.0 {
    t = 0.0
  }
  Ok(t)
}

///|
/// 25.5.x Atomics.notify: ToIntegerOrInfinity(count), clamped to [0, +∞].
/// Its coercion is observable even though the engine has no waiting agents.
fn atm_notify_count(rt : RT, v : Value) -> Result[Double, Flow] {
  let d = match to_number_checked(v, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if is_nan(d) || d == inf() || d == 0.0 - inf() {
    return Ok(if is_nan(d) || d == 0.0 - inf() { 0.0 } else { inf() })
  }
  let i = if d < 0.0 { 0.0 - floor_d(0.0 - d) } else { floor_d(d) }
  Ok(if i < 0.0 { 0.0 } else { i })
}

///|
/// Result object of Atomics.waitAsync: { async, value }. The `value` field of
/// the async branch is a Promise resolved to "timed-out" (no wake possible).
fn atm_async_result(
  rt : RT,
  is_async : Bool,
  value : Value,
) -> Result[Value, Flow] {
  let id = new_obj(rt, "Object", proto_of(rt, "Object"))
  set_prop(rt, id, "async", VBool(is_async))
  set_prop(rt, id, "value", value)
  Ok(VObj(id))
}

///|
/// 25.5.x DoWait ( mode = sync / async ). Shared-ness and view validation
/// are enforced by atomics_check_view; ToIndex and the bounds check are done
/// by call_atomics before this entry is reached.
fn atm_do_wait(
  rt : RT,
  tid : Int32,
  m : String,
  elems : Array[Value],
  idx : Int32,
  args : Array[Value],
) -> Result[Value, Flow] {
  let expected = match atm_coerce_value(rt, tid, arg(args, 2)) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let _timeout = match atm_timeout(rt, arg(args, 3)) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // 25.5.10 DoWait step 6-7: AgentCanSuspend() is checked AFTER the
  // argument coercions but BEFORE the atomic load / value comparison.
  // A host with [[CanBlock]] = false throws TypeError for sync waits.
  if m == "wait" && rt.agent_can_block[0] == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "Atomics.wait: cannot suspend")),
    )
  }
  let cur = elems[idx]
  let equal = match (cur, expected) {
    (VNum(a), VNum(b)) => a == b
    (VBigInt(a), VBigInt(b)) => ch21_int64_of_str(a) == ch21_int64_of_str(b)
    _ => false
  }
  if equal == false {
    if m == "waitAsync" {
      return atm_async_result(rt, false, VStr("not-equal"))
    }
    return Ok(VStr("not-equal"))
  }
  // DoWait: a zero timeout returns "timed-out" synchronously, even for the
  // async branch (CreateWaitAsyncResultObject(false, "timed-out")).
  if _timeout == 0.0 {
    if m == "waitAsync" {
      return atm_async_result(rt, false, VStr("timed-out"))
    }
    return Ok(VStr("timed-out"))
  }
  // No other agent exists in this implementation, so the blocking phase
  // cannot be woken; DoWait reports "timed-out". waitAsync wraps that in a
  // Promise (its `async` flag is true in this branch).
  if m == "waitAsync" {
    let pr = match
      call_native(
        rt,
        get_prop(rt, rt.global[0], "Promise"),
        "Promise.resolve",
        [VStr("timed-out")],
      ) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return atm_async_result(rt, true, pr)
  }
  Ok(VStr("timed-out"))
}

///|
/// 25.5.x Atomics.notify on a shared view: after ValidateIntegerTypedArray,
/// ToIndex(index) and ToIntegerOrInfinity(count), the number of woken agents
/// is 0 because there are no waiting agents.
fn atm_do_notify(rt : RT, args : Array[Value]) -> Result[Value, Flow] {
  let _count = match atm_notify_count(rt, arg(args, 2)) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // 25.5.x: the +0 result for a non-shared Data Block comes AFTER
  // ToIntegerOrInfinity(count); a poisoned count is still observable
  // (non-shared-bufferdata-count-evaluation-throws.js).
  Ok(VNum(0.0))
}
