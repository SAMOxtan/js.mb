///|
/// ES2026 Iterator Chunking (sec-iterator.prototype.chunks /
/// sec-iterator.prototype.windows). Both methods share ONE lazy helper
/// object and ONE stepping machine; the only differences are the buffer
/// rule (chunk = flush on full, window = slide on full) and the
/// "allow-partial" trailing window.
///
/// The object is shaped like an %IteratorHelperPrototype% instance so
/// `IteratorStatic.next` / `IteratorStatic.return` provide GeneratorResume /
/// GeneratorResumeAbrupt (phase validation, "already running" TypeError,
/// completed short-circuit). `_phase` is the single source of truth; the
/// 7.4.1 [[NextMethod]] cache, IteratorStepValue and IteratorClose all live
/// in `iterator.mbt` and are never reimplemented here.

///|
/// Validation failure: IteratorClose MUST still be consulted (a poisoned
/// `return` getter is observed), but its abrupt completion is MASKED --
/// the original TypeError / RangeError is what the caller sees
/// (argument-validation-failure-close-throws.js).
fn chunk_validation_error(
  rt : RT,
  inner : Value,
  kind : String,
  msg : String,
) -> Result[Value, Flow] {
  let _ = iter_close(rt, inner)
  Err(FThrow(error_obj(rt, kind, msg)))
}

///|
/// 27.1.x: size is ALREADY a Number. Unlike take/drop there is no
/// ToNumber coercion at all (chunkSize-no-coercion.js). NaN / Infinity /
/// non-integral are TypeError; outside [1, 2^32-1] is RangeError.
fn chunk_check_size(rt : RT, inner : Value, v : Value) -> Result[Double, Flow] {
  let d = match v {
    VNum(x) => x
    _ => {
      let _ = iter_close(rt, inner)
      return Err(FThrow(error_obj(rt, "TypeError", "size is not a Number")))
    }
  }
  if is_nan(d) || d == inf() || d == 0.0 - inf() || d != floor_d(d) {
    let _ = iter_close(rt, inner)
    return Err(
      FThrow(error_obj(rt, "TypeError", "size is not an integral Number")),
    )
  }
  if d < 1.0 || d > 4294967295.0 {
    let _ = iter_close(rt, inner)
    return Err(FThrow(error_obj(rt, "RangeError", "size out of range")))
  }
  Ok(d)
}

///|
fn chunk_new(
  rt : RT,
  kind : String,
  inner : Value,
  size : Double,
  allow_partial : Bool,
) -> Value {
  let id = new_obj(rt, "IteratorHelper", st_helper_proto(rt))
  set_prop(rt, id, "_helper_kind", VStr("chunk"))
  set_prop(rt, id, "_inner", inner)
  set_prop(rt, id, "_cb", VUndefined)
  set_prop(rt, id, "_done", VBool(false))
  set_prop(rt, id, "_chunk_kind", VStr(kind))
  set_prop(rt, id, "_chunk_size", VNum(size))
  set_prop(rt, id, "_chunk_partial", VBool(allow_partial))
  set_prop(rt, id, "_chunk_buf", make_array(rt, []))
  st_set_phase(rt, VObj(id), 0)
  VObj(id)
}

///|
fn chunk_buf(rt : RT, it : Value) -> Array[Value] {
  array_elems(rt, get_prop(rt, obj_id_of(it), "_chunk_buf"))
}

///|
fn chunk_size(rt : RT, it : Value) -> Double {
  match get_prop(rt, obj_id_of(it), "_chunk_size") {
    VNum(d) => d
    _ => 1.0
  }
}

///|
fn chunk_kind(rt : RT, it : Value) -> String {
  match get_prop(rt, obj_id_of(it), "_chunk_kind") {
    VStr(s) => s
    _ => ""
  }
}

///|
fn chunk_partial(rt : RT, it : Value) -> Bool {
  match get_prop(rt, obj_id_of(it), "_chunk_partial") {
    VBool(b) => b
    _ => false
  }
}

///|
/// GetIteratorDirect(O): one cached Get(O, "next") and an IsCallable check.
/// A throwing getter propagates WITHOUT IteratorClose (get-next-method-throws.js).
fn chunk_get_direct(rt : RT, it : Value) -> Result[Value, Flow] {
  // 7.4.1 GetIteratorDirect only does `? Get(O, "next")` and caches
  // [[NextMethod]]. IsCallable is checked by 7.4.2 IteratorStep, i.e. at
  // the first `iter.next()` (this-non-callable-next.js asserts the
  // construction itself succeeds). iter_step already throws the same
  // TypeError there, so no abrupt completion is lost.
  let next = match iter_record_next(rt, it) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  Ok(next)
}

///|
/// Install-time construction. `call_iterator_method` routes here BEFORE
/// the snapshot-iterator fast path, so every receiver (intrinsic iterator,
/// generator, class extends Iterator, plain object) sees the same
/// GetIteratorDirect semantics.
fn chunk_construct(
  rt : RT,
  this_v : Value,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if iter_is_object(this_v) == false {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "Iterator helper called on incompatible receiver",
        ),
      ),
    )
  }
  let size = match chunk_check_size(rt, this_v, arg(args, 0)) {
    Ok(d) => d
    Err(e) => return Err(e)
  }
  let mut allow_partial = false
  if m == "windows" {
    let u = arg(args, 1)
    // sec-iterator.prototype.windows step 5: ONLY `undefined` defaults to
    // "only-full". `null` is an invalid undersized value (TypeError).
    if u is VUndefined {
      allow_partial = false
    } else {
      match u {
        VStr("only-full") => allow_partial = false
        VStr("allow-partial") => allow_partial = true
        _ =>
          return chunk_validation_error(
            rt, this_v, "TypeError", "invalid undersized value",
          )
      }
    }
  }
  match chunk_get_direct(rt, this_v) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  Ok(chunk_new(rt, m, this_v, size, allow_partial))
}

///|
/// One GeneratorResume of the closure. An abrupt completion from
/// IteratorStepValue completes the generator WITHOUT IteratorClose
/// (underlying-iterator-not-closed-when-step-throws.js); a yield leaves
/// phase 2 (suspended-yield) so a consumer `return()` closes the
/// underlying iterator from the Yield's completion.
fn chunk_next(rt : RT, it : Value) -> Result[Value, Flow] {
  let phase = st_phase(rt, it)
  if phase == 3 {
    return Ok(helper_result(rt, VUndefined, true))
  }
  if phase == 1 {
    return st_type_error(rt, "Iterator helper is already running")
  }
  st_set_phase(rt, it, 1)
  let inner = get_prop(rt, obj_id_of(it), "_inner")
  let size = chunk_size(rt, it)
  let kind = chunk_kind(rt, it)
  let buf = chunk_buf(rt, it)
  let mut limit = 0
  while limit < 1000000 {
    let step = match iter_step_value(rt, inner) {
      Ok(x) => x
      Err(e) => {
        st_set_phase(rt, it, 3)
        return Err(e)
      }
    }
    match step {
      None => {
        // Trailing partial chunk / allow-partial window is the LAST yield.
        if kind == "chunks" && buf.length() > 0 {
          let out = make_array(rt, buf)
          while buf.length() > 0 {
            let _ = buf.pop()
          }
          st_set_phase(rt, it, 2)
          return Ok(helper_result(rt, out, false))
        }
        if kind == "windows" &&
          chunk_partial(rt, it) &&
          buf.length() > 0 &&
          buf.length().to_double() < size {
          // The trailing partial window is the LAST yield. Clear the buffer
          // BEFORE returning, otherwise the next resume sees the same
          // non-empty buffer and yields forever (Array.from OOMs).
          let out = make_array(rt, buf)
          while buf.length() > 0 {
            let _ = buf.pop()
          }
          st_set_phase(rt, it, 2)
          return Ok(helper_result(rt, out, false))
        }
        while buf.length() > 0 {
          let _ = buf.pop()
        }
        st_set_phase(rt, it, 3)
        return Ok(helper_result(rt, VUndefined, true))
      }
      Some(v) => {
        if kind == "windows" && buf.length().to_double() >= size {
          let _ = buf.remove(0)
        }
        buf.push(v)
        if buf.length().to_double() >= size {
          let out = make_array(rt, buf)
          if kind == "chunks" {
            while buf.length() > 0 {
              let _ = buf.pop()
            }
          }
          st_set_phase(rt, it, 2)
          return Ok(helper_result(rt, out, false))
        }
      }
    }
    limit = limit + 1
  }
  st_set_phase(rt, it, 3)
  Ok(helper_result(rt, VUndefined, true))
}

///|
/// GeneratorResumeAbrupt from %IteratorHelperPrototype%.return: close the
/// underlying iterator (return hook forwarded, its error propagated), then
/// report done. `IteratorStatic.return` already short-circuits phase 3, so
/// an exhausted helper never forwards here.
fn chunk_return(
  rt : RT,
  it : Value,
  args : Array[Value],
) -> Result[Value, Flow] {
  st_set_phase(rt, it, 3)
  let inner = get_prop(rt, obj_id_of(it), "_inner")
  match iter_close(rt, inner) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  Ok(helper_result(rt, arg(args, 0), true))
}
