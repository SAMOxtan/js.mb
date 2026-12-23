///|
/// 27.1.2 Iterator Helpers over a GENERIC (user-subclassed) iterator.
///
/// The helper object is a lazy iterator: `drop(1)` on an infinite `next()`
/// must succeed and expose a `next` that consumes one value, not a snapshot
/// of the whole stream. Draining the underlying iterator eagerly caused
/// unbounded allocation in `test/built-ins/Iterator/prototype/drop/
/// get-return-method-throws.js` and OOM-trapped 15 CI batches.
///
/// Each helper owns `[[UnderlyingIterator]]` plus its own state in hidden
/// slots; its `next` / `return` are own native methods so the ordinary
/// [[Get]] path finds them before %Iterator.prototype%.next.

///|
fn helper_result(rt : RT, v : Value, done : Bool) -> Value {
  let id = new_obj(rt, "Object", proto_of(rt, "Object"))
  set_prop(rt, id, "value", v)
  set_prop(rt, id, "done", VBool(done))
  VObj(id)
}

///|
fn helper_new(
  rt : RT,
  kind : String,
  inner : Value,
  cb : Value,
  limit : Int32,
) -> Value {
  let id = new_obj(rt, "IteratorHelper", st_helper_proto(rt))
  set_prop(rt, id, "_helper_kind", VStr(kind))
  set_prop(rt, id, "_inner", inner)
  set_prop(rt, id, "_cb", cb)
  set_prop(rt, id, "_limit", VNum(limit.to_double()))
  set_prop(rt, id, "_counter", VNum(0.0))
  set_prop(rt, id, "_done", VBool(false))
  // flatMap: the active mapper-result iterator (GetIteratorFlattenable),
  // consumed lazily across next() calls.
  set_prop(rt, id, "_flat_sub", VUndefined)
  VObj(id)
}

///|
/// Step the pending flatMap mapper-result iterator once. Some(v) yields a
/// value; None means it is exhausted (slot cleared) so the outer loop can
/// step the underlying iterator again.
fn flat_step(rt : RT, it : Value) -> Result[Value?, Flow] {
  let hid = obj_id_of(it)
  let sub = get_prop(rt, hid, "_flat_sub")
  if iter_is_object(sub) == false {
    return Ok(None)
  }
  match iter_step_value(rt, sub) {
    Ok(Some(v)) => Ok(Some(v))
    Ok(None) => {
      set_prop(rt, hid, "_flat_sub", VUndefined)
      Ok(None)
    }
    Err(e) => {
      set_prop(rt, hid, "_flat_sub", VUndefined)
      Err(e)
    }
  }
}

///|
fn helper_state(
  rt : RT,
  it : Value,
) -> (String, Value, Value, Int32, Int32, Bool) {
  let id = obj_id_of(it)
  let kind = match get_prop(rt, id, "_helper_kind") {
    VStr(s) => s
    _ => ""
  }
  let counter = to_integer(get_prop(rt, id, "_counter"), rt)
  let limit = to_integer(get_prop(rt, id, "_limit"), rt)
  let done = match get_prop(rt, id, "_done") {
    VBool(b) => b
    _ => false
  }
  (
    kind,
    get_prop(rt, id, "_inner"),
    get_prop(rt, id, "_cb"),
    limit,
    counter,
    done,
  )
}

///|
fn helper_set(rt : RT, it : Value, counter : Int32, done : Bool) -> Unit {
  let id = obj_id_of(it)
  set_prop(rt, id, "_counter", VNum(counter.to_double()))
  set_prop(rt, id, "_done", VBool(done))
}

///|
/// 27.1.2.2 %IteratorHelperPrototype%.next is a generator resume: a
/// re-entrant call while the closure is executing must throw TypeError
/// (throws-typeerror-when-generator-is-running.js). Without the phase
/// check the nested call re-stepped the underlying iterator recursively
/// until the stack overflowed into a RangeError.
fn ch27_helper_next(rt : RT, it : Value) -> Result[Value, Flow] {
  if chunk_kind(rt, it) != "" {
    return chunk_next(rt, it)
  }
  let hid = obj_id_of(it)
  let running = match get_prop(rt, hid, "_running") {
    VBool(b) => b
    _ => false
  }
  if running {
    return Err(
      FThrow(error_obj(rt, "TypeError", "Iterator helper is already running")),
    )
  }
  set_prop(rt, hid, "_running", VBool(true))
  let r = ch27_helper_next_body(rt, it)
  set_prop(rt, hid, "_running", VBool(false))
  r
}

///|
/// Body of the helper's next: step the underlying iterator until one
/// value passes the helper's transform, or mark the helper done.
fn ch27_helper_next_body(rt : RT, it : Value) -> Result[Value, Flow] {
  let (kind, inner, cb, limit, counter, done) = helper_state(rt, it)
  if done {
    return Ok(helper_result(rt, VUndefined, true))
  }
  if kind == "take" && counter >= limit {
    // 27.1.2.4: IteratorClose's abrupt completion propagates. Mark the
    // helper done FIRST (completed-after-abrupt-completion), then let a
    // throwing return() surface instead of swallowing its Flow.
    helper_set(rt, it, counter, true)
    match iter_close(rt, inner) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    return Ok(helper_result(rt, VUndefined, true))
  }
  // 27.1.2.x flatMap: resume the pending sub-iterator BEFORE stepping
  // the underlying iterator (each next() yields exactly one value).
  if kind == "flatMap" {
    match flat_step(rt, it) {
      Ok(Some(v)) => return Ok(helper_result(rt, v, false))
      Ok(None) => ()
      Err(e) => {
        helper_set(rt, it, counter, true)
        return Err(e)
      }
    }
  }
  let mut idx = counter
  let mut stepping = true
  while stepping {
    stepping = false
    let sv = match iter_step_value(rt, inner) {
      Ok(None) => {
        helper_set(rt, it, idx, true)
        return Ok(helper_result(rt, VUndefined, true))
      }
      Ok(Some(v)) => v
      Err(e) => {
        // 27.1.2.2: an abrupt completion from IteratorStepValue is
        // propagated as is — only the callback's abrupt completion runs
        // IfAbruptCloseIterator. Closing here called the underlying
        // return() (underlying-iterator-not-closed-when-step-throws.js).
        // The generator body's abrupt completion also COMPLETES the
        // helper, so later next()/return() must not touch the underlying
        // iterator again (completed-after-abrupt-completion.js).
        helper_set(rt, it, idx, true)
        return Err(e)
      }
    }
    if kind == "map" {
      let r = match
        call_value(rt, VUndefined, cb, [sv, VNum(idx.to_double())]) {
        Ok(v) => v
        Err(e) => {
          let _ = iter_close(rt, inner)
          // IfAbruptCloseIterator's abrupt completion also completes the
          // generator body (completed-after-abrupt-completion.js).
          helper_set(rt, it, idx, true)
          return Err(e)
        }
      }
      idx = idx + 1
      helper_set(rt, it, idx, false)
      return Ok(helper_result(rt, r, false))
    }
    if kind == "filter" {
      let r = match
        call_value(rt, VUndefined, cb, [sv, VNum(idx.to_double())]) {
        Ok(v) => v
        Err(e) => {
          let _ = iter_close(rt, inner)
          // IfAbruptCloseIterator's abrupt completion also completes the
          // generator body (completed-after-abrupt-completion.js).
          helper_set(rt, it, idx, true)
          return Err(e)
        }
      }
      idx = idx + 1
      if to_boolean(r, rt) {
        helper_set(rt, it, idx, false)
        return Ok(helper_result(rt, sv, false))
      }
      helper_set(rt, it, idx, false)
      stepping = true
    } else if kind == "drop" {
      idx = idx + 1
      if idx > limit {
        helper_set(rt, it, idx, false)
        return Ok(helper_result(rt, sv, false))
      }
      helper_set(rt, it, idx, false)
      stepping = true
    } else if kind == "take" {
      idx = idx + 1
      helper_set(rt, it, idx, false)
      return Ok(helper_result(rt, sv, false))
    } else if kind == "flatMap" {
      let r = match
        call_value(rt, VUndefined, cb, [sv, VNum(idx.to_double())]) {
        Ok(v) => v
        Err(e) => {
          let _ = iter_close(rt, inner)
          helper_set(rt, it, idx, true)
          return Err(e)
        }
      }
      idx = idx + 1
      helper_set(rt, it, idx, false)
      // GetIteratorFlattenable(mapperResult, reject-strings): primitive
      // strings and other non-objects throw; an object without
      // @@iterator serves as its OWN iterator (st_direct caches "next").
      let sub = match st_flatten(rt, r, true) {
        Ok(x) => x
        Err(e) => {
          let _ = iter_close(rt, inner)
          helper_set(rt, it, idx, true)
          return Err(e)
        }
      }
      set_prop(rt, obj_id_of(it), "_flat_sub", sub)
      match flat_step(rt, it) {
        Ok(Some(v)) => return Ok(helper_result(rt, v, false))
        Ok(None) => stepping = true
        Err(e) => {
          let _ = iter_close(rt, inner)
          helper_set(rt, it, idx, true)
          return Err(e)
        }
      }
    } else {
      idx = idx + 1
      helper_set(rt, it, idx, false)
      return Ok(helper_result(rt, sv, false))
    }
  }
  Ok(helper_result(rt, VUndefined, true))
}

///|
/// 27.1.2.3 %IteratorHelperPrototype%.return: close the underlying
/// iterator then report done. A throwing `return` getter propagates.
fn ch27_helper_return(
  rt : RT,
  it : Value,
  args : Array[Value],
) -> Result[Value, Flow] {
  if chunk_kind(rt, it) != "" {
    return chunk_return(rt, it, args)
  }
  let (_, inner, _, _, counter, done) = helper_state(rt, it)
  // 27.1.2.3: once the helper is exhausted its
  // [[UnderlyingIterator]] is EMPTY, so return() must NOT forward to
  // the underlying iterator again (return-is-not-forwarded-after-
  // exhaustion.js). Only an active helper runs IteratorClose.
  if done == false {
    // Close the ACTIVE mapper-result iterator first: its return() is
    // observable (return-is-forwarded-to-mapper-result.js expects
    // returnCount == 1) and must not be forwarded twice. Keep this
    // anchor smaller than the yb1334 close-completes-helper edit so both
    // layers can be applied in either order.
    let hid = obj_id_of(it)
    let sub = get_prop(rt, hid, "_flat_sub")
    if iter_is_object(sub) {
      set_prop(rt, hid, "_flat_sub", VUndefined)
      match iter_close(rt, sub) {
        Ok(_) => ()
        Err(e) => {
          helper_set(rt, it, counter, true)
          return Err(e)
        }
      }
    }
    match iter_close(rt, inner) {
      Ok(_) => ()
      Err(e) => {
        // 27.1.2.3: an abrupt IteratorClose also COMPLETES the helper,
        // so its [[UnderlyingIterator]] becomes EMPTY. Without this mark
        // a later next() would close the underlying iterator a second time
        // (return-is-not-forwarded-after-exhaustion.js).
        helper_set(rt, it, counter, true)
        return Err(e)
      }
    }
  }
  helper_set(rt, it, counter, true)
  Ok(helper_result(rt, arg(args, 0), true))
}

///|
/// 27.1.2.x lazy helper construction for the non-snapshot receiver path.
fn ch27_generic_helper(
  rt : RT,
  it : Value,
  m : String,
  args : Array[Value],
) -> Result[Value?, Flow] {
  // 7.4.1 GetIteratorDirect step 1 / 27.1.2.x step 2: a primitive
  // `this` is a TypeError before ANY argument conversion or `Get(next)`.
  // this-non-object.js poisons Number.prototype.next to detect the
  // opposite order.
  if iter_is_object(it) == false {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "Iterator helper called on incompatible receiver",
        ),
      ),
    )
  }
  let helper = if m == "map" || m == "filter" || m == "flatMap" {
    // 27.1.2.x: If IsCallable(mapper) is false, throw a TypeError
    // BEFORE GetIteratorDirect, i.e. before any observable `Get(next)`.
    let cb = arg(args, 0)
    if ch27_callable(cb) == false {
      let _ = iter_close(rt, it)
      return Err(FThrow(error_obj(rt, "TypeError", "mapper is not callable")))
    }
    Some(helper_new(rt, m, it, cb, 0))
  } else if m == "take" || m == "drop" {
    // 27.1.2.x: `? ToNumber(limit)` precedes GetIteratorDirect; a NaN,
    // non-integral, negative or > 2^53-1 limit is a RangeError without
    // any observable Get(next) (argument-effect-order.js).
    let n = match helper_limit(rt, arg(args, 0)) {
      Ok(x) => x
      Err(e) => {
        let _ = iter_close(rt, it)
        return Err(e)
      }
    }
    Some(helper_new(rt, m, it, VUndefined, n))
  } else {
    None
  }
  match helper {
    None => Ok(None)
    Some(h) =>
      // 7.4.1 GetIteratorDirect step 2: `? Get(O, "next")` happens at
      // CONSTRUCTION time. A throwing `next` accessor must propagate
      // here (get-next-method-throws.js), and [[NextMethod]] is cached so
      // later IteratorStep calls do not read it again.
      match iter_record_next(rt, it) {
        Ok(_) => Ok(Some(h))
        Err(e) => return Err(e)
      }
  }
}

///|
/// 27.1.2.x take/drop limit validation: ToNumber with abrupt
/// propagation, then the integral / non-negative / safe-integer bound.
fn helper_limit(rt : RT, v : Value) -> Result[Int32, Flow] {
  let p = match to_primitive_input(rt, v, "number") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  match p {
    VSymbol(_) | VBigInt(_) =>
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Cannot convert a Symbol/BigInt value to a number",
          ),
        ),
      )
    _ => ()
  }
  let d = to_number_prim(p, rt)
  if is_nan(d) {
    return Err(FThrow(error_obj(rt, "RangeError", "limit out of range")))
  }
  // 27.1.2.4: truncate(+Infinity) is +Infinity, which is NOT < 0, so
  // take/drop(Infinity) are legal. The Int32 counter can never reach
  // this bound, so projecting it to the Int32 max is equivalent.
  if d == inf() {
    return Ok(2147483647)
  }
  if d == 0.0 - inf() {
    return Err(FThrow(error_obj(rt, "RangeError", "limit out of range")))
  }
  // 7.1.5 ToIntegerOrInfinity truncates BEFORE the 27.1.2.4 range check:
  // -0.5 -> +0 is legal, while -1 is not.
  let t = if d < 0.0 { 0.0 - floor_d(0.0 - d) } else { floor_d(d) }
  if t < 0.0 || t > 9007199254740991.0 {
    return Err(FThrow(error_obj(rt, "RangeError", "limit out of range")))
  }
  Ok(if t > 2147483647.0 { 2147483647 } else { t.to_int() })
}

///|
/// 27.1.2.x consuming helpers: step lazily, apply the callback per value,
/// and always IteratorClose on an abrupt completion or early return.
fn ch27_generic_consume(
  rt : RT,
  it : Value,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  // 7.4.1 GetIteratorDirect step 1: the receiver must be an Object
  // before any argument conversion or iterator protocol read.
  if iter_is_object(it) == false {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "Iterator helper called on incompatible receiver",
        ),
      ),
    )
  }
  let cb = arg(args, 0)
  // 27.1.2.x: IsCallable(predicate/mapper/reducer) is checked before
  // GetIteratorDirect, i.e. before any observable `Get(O, "next")`.
  // Construction helpers already do this in ch27_generic_helper; consuming
  // helpers must do it here at the same boundary.
  if m == "every" ||
    m == "some" ||
    m == "find" ||
    m == "forEach" ||
    m == "reduce" {
    if ch27_callable(cb) == false {
      let _ = iter_close(rt, it)
      return Err(FThrow(error_obj(rt, "TypeError", "callback is not callable")))
    }
  }
  let target = if m == "includes" { arg(args, 0) } else { VUndefined }
  // 27.1.2.12: skippedElements is ALREADY a Number. There is NO
  // ToNumber coercion (skipped-elements-no-coercion.js asserts valueOf /
  // toString are never called); NaN and non-integral Numbers are
  // TypeError; +Infinity is legal (skips everything, no IteratorClose);
  // negative or > 2^53-1 is RangeError. Keep this as a Double: the
  // previous Int32 `to_int()` overflowed at MAX_SAFE_INTEGER+1 and let
  // the helper fall through to `next` ("next should not be read").
  let mut skipped = 0.0
  if m == "includes" && args.length() > 1 {
    let d = match arg(args, 1) {
      // "If skippedElements is undefined, let skipped be 0":
      // skipped-elements-default.js passes an explicit undefined.
      VUndefined => 0.0
      VNum(x) => x
      _ => {
        let _ = iter_close(rt, it)
        return Err(
          FThrow(error_obj(rt, "TypeError", "skippedElements is not a Number")),
        )
      }
    }
    if is_nan(d) || (d != inf() && d != 0.0 - inf() && d != floor_d(d)) {
      let _ = iter_close(rt, it)
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "skippedElements must be an integral Number",
          ),
        ),
      )
    }
    if d < 0.0 || (d != inf() && d > 9007199254740991.0) {
      let _ = iter_close(rt, it)
      return Err(
        FThrow(error_obj(rt, "RangeError", "skippedElements out of range")),
      )
    }
    skipped = d
  }
  let sep = if m == "join" {
    let s = arg(args, 0)
    if s is VUndefined {
      ","
    } else {
      match to_string_checked(s, rt) {
        Ok(x) => x
        Err(e) => {
          // 27.1.2.13: ? ToString(separator) precedes GetIteratorDirect's
          // Get(O,"next"), but the receiver is already captured, so an
          // abrupt conversion still runs IteratorClose (return is called,
          // next stays unobserved). jillclimb iterator_join::Join::text:
          // "Close on abrupt conversion, including before GetIteratorDirect".
          // jillclimb iterator_record::Closing::failed:
          //   BuiltinStep::Error/Throw (original) => self.original
          // i.e. spec 7.4.6 step 3/6: when the COMPLETION is already a
          // throw, IteratorClose calls `return` but must NOT replace the
          // original with a fresh TypeError from a non-object return value.
          // `closes-on-separator-coercion-exception.js` has
          // `return: function(){ calledReturn = true; }` (undefined result);
          // returning the close error made the first assert.throws see
          // TypeError instead of Test262Error (AR POST evidence).
          let _ = iter_close(rt, it)
          return Err(e)
        }
      }
    }
  } else {
    ""
  }
  let mut acc = if m == "reduce" && args.length() >= 2 {
    args[1]
  } else {
    VUndefined
  }
  let mut has_acc = m == "reduce" && args.length() >= 2
  let mut idx = 0
  let out : Array[Value] = []
  let mut joined = ""
  let mut count = 0
  let mut done = false
  while done == false {
    let v = match iter_step_value(rt, it) {
      Ok(None) => {
        done = true
        VUndefined
      }
      Ok(Some(x)) => x
      Err(e) =>
        // 7.4.2 IteratorStepValue's abrupt completion does NOT run
        // IteratorClose: the iterator record failed to produce a result,
        // so `Get(iterator, "return")` must stay unobserved
        // (join/does-not-close-on-iterator-error.js and the
        // -protocol-violation.js family).
        return Err(e)
    }
    if done {
      break
    }
    let r = match m {
      "reduce" =>
        if has_acc {
          match
            call_value(rt, VUndefined, cb, [acc, v, VNum(idx.to_double())]) {
            Ok(x) => x
            Err(e) => {
              let _ = iter_close(rt, it)
              return Err(e)
            }
          }
        } else {
          v
        }
      "forEach" | "some" | "every" | "find" =>
        match call_value(rt, VUndefined, cb, [v, VNum(idx.to_double())]) {
          Ok(x) => x
          Err(e) => {
            let _ = iter_close(rt, it)
            return Err(e)
          }
        }
      _ => VUndefined
    }
    if m == "reduce" {
      acc = r
      has_acc = true
    } else if m == "forEach" {
      // side effect only
    } else if m == "some" && to_boolean(r, rt) {
      match iter_close(rt, it) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
      return Ok(VBool(true))
    } else if m == "every" && to_boolean(r, rt) == false {
      match iter_close(rt, it) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
      return Ok(VBool(false))
    } else if m == "find" && to_boolean(r, rt) {
      match iter_close(rt, it) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
      return Ok(v)
    } else if m == "includes" &&
      idx.to_double() >= skipped &&
      spec_same_value_zero(v, target) {
      match iter_close(rt, it) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
      return Ok(VBool(true))
    } else if m == "toArray" {
      out.push(v)
    } else if m == "join" {
      if count > 0 {
        joined = joined + sep
      }
      match v {
        VUndefined | VNull => ()
        x =>
          match to_string_checked(x, rt) {
            Ok(t) => joined = joined + t
            Err(e) => {
              // 27.1.3.x: IfAbruptCloseIterator on element coercion.
              let _ = iter_close(rt, it)
              return Err(e)
            }
          }
      }
      count = count + 1
    }
    idx = idx + 1
  }
  if m == "reduce" {
    if has_acc {
      return Ok(acc)
    }
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "Reduce of empty iterator with no initial value",
        ),
      ),
    )
  }
  if m == "toArray" {
    return Ok(make_array(rt, out))
  }
  if m == "join" {
    return Ok(VStr(joined))
  }
  if m == "some" || m == "every" || m == "includes" {
    return Ok(VBool(m == "every"))
  }
  Ok(VUndefined)
}
