///|
/// ECMA-262 17th edition (ES2026) 7.4 Operations on Iterator Objects.
///
/// This is the single layer implementing GetIterator (7.4.1), IteratorStep
/// (7.4.2), IteratorStepValue (7.4.3), IteratorClose (7.4.6) and
/// CreateIterResultObject (10.1.6.6). Every consumer — for-of (14.7.5),
/// array destructuring (8.6.2.2 / 13.15.1), spread and Promise combinators —
/// goes through these operations, so iterator exhaustion, abrupt completion
/// and `return` hooks are observed exactly once in one place. No consumer is
/// allowed to snapshot an iterable into an Array: that would lose laziness
/// and IteratorClose semantics.

///|
/// Result of IteratorBindingInitialization's iteration part (8.6.2.2).
/// `needs_close` is true when the iterator may still be open and the caller
/// must call `iter_close` if a binding initializer completes abruptly.
pub(all) struct IterCollect {
  items : Array[Value]
  rest : Array[Value]
  iterator : Value
  needs_close : Bool
}

///|
/// 6.1.7: an ECMAScript Object (including callable function objects), as
/// opposed to a primitive. IteratorStep / IteratorClose require this.
fn iter_is_object(v : Value) -> Bool {
  match v {
    VObj(_) | VFunc(_) | VNative(_) => true
    _ => false
  }
}

///|
/// 10.1.6.6 CreateIterResultObject ( value, done ).
fn iter_result(rt : RT, value : Value, done : Bool) -> Value {
  let id = new_obj(rt, "Object", proto_of(rt, "Object"))
  set_prop(rt, id, "value", value)
  set_prop(rt, id, "done", VBool(done))
  VObj(id)
}

///|
/// 22.1.3.%StringIteratorPrototype%: iterate by Unicode code point, not
/// by UTF-16 code unit. Surrogate pairs are combined into one string value.
fn iter_string_code_points(rt : RT, s : String) -> Value {
  let vals : Array[Value] = []
  let mut i = 0
  while i < s.length() {
    let c = s[i].to_int()
    if c >= 55296 && c <= 56319 && i + 1 < s.length() {
      let d = s[i + 1].to_int()
      if d >= 56320 && d <= 57343 {
        vals.push(VStr(slice_str(s, i, i + 2)))
        i = i + 2
      } else {
        vals.push(VStr(slice_str(s, i, i + 1)))
        i = i + 1
      }
    } else {
      vals.push(VStr(slice_str(s, i, i + 1)))
      i = i + 1
    }
  }
  ch27_make_iterator_spec(rt, vals, "StringIterator")
}

///|
/// 7.4.1 IteratorRecord: return the record's [[NextMethod]]. The first
/// read goes through 10.1.8 [[Get]] and is cached on the Realm; every
/// later IteratorStep of the same record reuses it. GetIteratorFromMethod,
/// IteratorStep and the iterator-helper dispatcher share this single
/// entry so a `next` accessor getter is observed exactly once.
fn iter_record_next(rt : RT, it : Value) -> Result[Value, Flow] {
  let oid = obj_id_of(it)
  match rt.iter_next_method.get(oid) {
    Some(cached) => Ok(cached)
    None => {
      let v = match get_prop_accessor(rt, it, "next") {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if oid >= 0 {
        rt.iter_next_method[oid] = v
      }
      Ok(v)
    }
  }
}

///|
/// 7.4.1 GetIteratorFromMethod / GetIterator (hint = normal).
/// The @@iterator method is looked up through the ordinary [[Get]] path so
/// inherited, accessor and user-defined methods work. Primitive strings fall
/// back to the intrinsic %StringIteratorPrototype% behaviour.
fn iter_get(rt : RT, v : Value) -> Result[Value, Flow] {
  let iter_method = match get_value_slot(rt, v, ch20_iterator_key(rt)) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if ch27_callable(iter_method) == false {
    match v {
      VStr(s) => {
        let it = iter_string_code_points(rt, s)
        match iter_record_next(rt, it) {
          Ok(_) => ()
          Err(e) => return Err(e)
        }
        return Ok(it)
      }
      _ =>
        return Err(
          FThrow(
            error_obj(rt, "TypeError", to_string(v, rt) + " is not iterable"),
          ),
        )
    }
  }
  match call_value(rt, v, iter_method, []) {
    Ok(it) =>
      if iter_is_object(it) {
        // 7.4.1 GetIteratorFromMethod step 6: capture [[NextMethod]] now,
        // before the first IteratorStep. Get(iterator, "next") is the last
        // observable Get of GetIterator and happens exactly once.
        match iter_record_next(rt, it) {
          Ok(_) => ()
          Err(e) => return Err(e)
        }
        Ok(it)
      } else {
        Err(
          FThrow(
            error_obj(rt, "TypeError", "@@iterator did not return an object"),
          ),
        )
      }
    Err(e) => Err(e)
  }
}

///|
/// 7.4.1 GetIterator ( obj, hint = async ), used by `yield*` inside an
/// AsyncGenerator (14.4.14 / 27.6.3.9) and ForIn/OfHeadEvaluation for
/// for-await-of. GetMethod(obj, @@asyncIterator) runs first and a non-
/// callable non-nullish value is a TypeError; when the method is absent,
/// GetMethod(obj, @@iterator) supplies a synchronous iterator that
/// CreateAsyncFromSyncIterator wraps. The returned iterator carries the
/// internal `_agen_yield_async` marker so the CEK delegation frame knows
/// whether `next` resolves to a Promise of an IteratorResult. Layer
/// boundary: this file owns the GetIterator protocol only; awaiting the
/// result belongs to the consumer's execution machine.
fn iter_get_async(rt : RT, v : Value) -> Result[Value, Flow] {
  let key = to_property_key(VSymbol("Symbol.asyncIterator"), rt)
  let amethod = match get_value_slot(rt, v, key) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if is_nullish(amethod) == false && ch27_callable(amethod) == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "@@asyncIterator is not callable")),
    )
  }
  if ch27_callable(amethod) {
    let it = match call_value(rt, v, amethod, []) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if iter_is_object(it) == false {
      return Err(
        FThrow(
          error_obj(rt, "TypeError", "@@asyncIterator did not return an object"),
        ),
      )
    }
    match iter_record_next(rt, it) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    set_prop(rt, obj_id_of(it), "_agen_yield_async", VBool(true))
    return Ok(it)
  }
  // CreateAsyncFromSyncIterator: the deferred `next` result and its value
  // are awaited by the consumer (AsyncFromSyncIteratorContinuation).
  let it = match iter_get(rt, v) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  set_prop(rt, obj_id_of(it), "_agen_yield_async", VBool(false))
  Ok(it)
}

///|
/// 7.4.1 GetIteratorFromMethod: the [[IteratorMethod]] was ALREADY obtained
/// by GetMethod, so calling Get(obj, @@iterator) a second time would be an
/// extra observable property access. `iter_get` is the convenience wrapper
/// that performs the lookup itself; callers that own the method (Array.fromAsync,
/// ForIn/OfHeadEvaluation) must use this entry point instead.
fn iter_get_from_method(
  rt : RT,
  v : Value,
  iter_method : Value,
) -> Result[Value, Flow] {
  if ch27_callable(iter_method) == false {
    match v {
      VStr(s) => {
        let it = iter_string_code_points(rt, s)
        match iter_record_next(rt, it) {
          Ok(_) => ()
          Err(e) => return Err(e)
        }
        return Ok(it)
      }
      _ =>
        return Err(
          FThrow(
            error_obj(rt, "TypeError", to_string(v, rt) + " is not iterable"),
          ),
        )
    }
  }
  match call_value(rt, v, iter_method, []) {
    Ok(x) =>
      if iter_is_object(x) {
        match iter_record_next(rt, x) {
          Ok(_) => ()
          Err(e) => return Err(e)
        }
        Ok(x)
      } else {
        Err(
          FThrow(
            error_obj(rt, "TypeError", "@@iterator did not return an object"),
          ),
        )
      }
    Err(e) => Err(e)
  }
}

///|
/// 23.1.2.x / 14.7.5.6: async-hint GetIterator with the methods already
/// returned by GetMethod(@@asyncIterator) / GetMethod(@@iterator). No further
/// Get on the object's iterator keys is performed.
fn iter_get_async_from_methods(
  rt : RT,
  v : Value,
  amethod : Value,
  syncmethod : Value,
) -> Result[Value, Flow] {
  if ch27_callable(amethod) {
    let it = match call_value(rt, v, amethod, []) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if iter_is_object(it) == false {
      return Err(
        FThrow(
          error_obj(rt, "TypeError", "@@asyncIterator did not return an object"),
        ),
      )
    }
    match iter_record_next(rt, it) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    set_prop(rt, obj_id_of(it), "_agen_yield_async", VBool(true))
    return Ok(it)
  }
  let it = match iter_get_from_method(rt, v, syncmethod) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  set_prop(rt, obj_id_of(it), "_agen_yield_async", VBool(false))
  Ok(it)
}

///|
/// 7.4.2 IteratorStep: return the IteratorResult object, or None when done.
fn iter_step(rt : RT, it : Value) -> Result[Value?, Flow] {
  // 7.4.1: [[NextMethod]] is captured once by GetIteratorFromMethod,
  // via `? Get(iterator, "next")`, and reused by every IteratorStep.
  let next = match iter_record_next(rt, it) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if ch27_callable(next) == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "iterator.next is not callable")),
    )
  }
  match call_value(rt, it, next, []) {
    Ok(res) =>
      if iter_is_object(res) == false {
        Err(
          FThrow(error_obj(rt, "TypeError", "IteratorResult is not an object")),
        )
      } else {
        // 7.4.2: Get(iteratorResult, "done") may be an accessor whose
        // getter throws. Reading through the plain Value-returning lookup
        // swallowed that abrupt completion and made the iterator look
        // never-ending (test262 `*-iter-step-err.js` templates).
        let done_v = match get_prop_accessor(rt, res, "done") {
          Ok(v) => v
          Err(e) => return Err(e)
        }
        if to_boolean(done_v, rt) {
          Ok(None)
        } else {
          Ok(Some(res))
        }
      }
    Err(e) => Err(e)
  }
}

///|
/// 7.4.3 IteratorStepValue: the yielded value, or None when done.
fn iter_step_value(rt : RT, it : Value) -> Result[Value?, Flow] {
  match iter_step(rt, it) {
    Ok(None) => Ok(None)
    Ok(Some(res)) => {
      // 7.4.3: same abrupt-completion rule for the `value` getter. A
      // poisoned `{ get value(){ throw new Test262Error() } }` iterator
      // used to yield undefined forever and exhaust the wasm heap
      // (dflt-ary-ptrn-rest-id-iter-val-err.js).
      let v = match get_prop_accessor(rt, res, "value") {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      Ok(Some(v))
    }
    Err(e) => Err(e)
  }
}

///|
/// 7.4.6 IteratorClose ( iteratorRecord, completion ).
/// The `return` hook is invoked through the ordinary [[Get]] path; a
/// non-object result is a TypeError (7.4.6 step 6).
fn iter_close(rt : RT, it : Value) -> Result[Unit, Flow] {
  // 7.4.6 step 2: `Get(iterator, "return")` is a fresh observable read
  // on every IteratorClose (unlike [[NextMethod]], it is NOT cached).
  let m = match get_value_slot(rt, it, "return") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if is_undef_or_null(m) {
    return Ok(())
  }
  if ch27_callable(m) == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "iterator.return is not callable")),
    )
  }
  match call_value(rt, it, m, []) {
    Ok(res) =>
      if iter_is_object(res) {
        Ok(())
      } else {
        Err(
          FThrow(
            error_obj(rt, "TypeError", "iterator.return must return an object"),
          ),
        )
      }
    Err(e) => Err(e)
  }
}

///|
/// 8.6.2.2 IteratorBindingInitialization's iteration part: step the iterator
/// `count` times (undefined for exhausted positions), then collect the rest
/// until done when `has_rest` is true. An abrupt IteratorStepValue is
/// propagated directly: 14.7.5.7 / 8.6.2.2 only run IteratorClose when a
/// BINDING INITIALIZER completes abruptly (the `needs_close` channel below),
/// not when `next()` itself throws (thrw-close-skip.js).
fn iter_collect(
  rt : RT,
  v : Value,
  count : Int32,
  has_rest : Bool,
) -> Result[IterCollect, Flow] {
  let it = match iter_get(rt, v) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  iter_collect_from(rt, it, count, has_rest)
}

///|
/// Same stepping protocol for callers that must hold the iterator record
/// themselves (13.15.1 evaluates lRefs before the first IteratorStepValue).
fn iter_collect_from(
  rt : RT,
  it : Value,
  count : Int32,
  has_rest : Bool,
) -> Result[IterCollect, Flow] {
  let items : Array[Value] = []
  let rest : Array[Value] = []
  let mut i = 0
  let mut done = false
  while i < count {
    if done {
      items.push(VUndefined)
    } else {
      match iter_step_value(rt, it) {
        Ok(None) => {
          done = true
          items.push(VUndefined)
        }
        Ok(Some(x)) => items.push(x)
        Err(e) => return Err(e)
      }
    }
    i = i + 1
  }
  if has_rest {
    let mut stepping = done == false
    while stepping {
      match iter_step_value(rt, it) {
        Ok(None) => stepping = false
        Ok(Some(x)) => rest.push(x)
        Err(e) => return Err(e)
      }
    }
    return Ok({ items, rest, iterator: it, needs_close: false, })
  }
  // Without a rest binding the iterator is NOT closed when it still has
  // unconsumed elements (8.6.2.2); the caller must close it only if one of
  // the binding initializers throws.
  Ok({ items, rest, iterator: it, needs_close: done == false, })
}
