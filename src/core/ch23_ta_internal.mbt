///|
/// 10.4.5 Integer-Indexed Exotic Objects: the six internal methods that
/// differ from OrdinaryObject, expressed once and dispatched from the
/// engine's existing property entry points.
///
/// 7.1.20 CanonicalNumericIndexString is the gate: only keys whose
/// StringNumericLiteral value round-trips through ToString(Number) are
/// canonical. Non-canonical keys ("1.0", "x", symbols already projected)
/// keep the ordinary object semantics unchanged, so this layer cannot
/// regress non-TypedArray objects.

///|
fn ta_is_instance(rt : RT, id : Int32) -> Bool {
  if id < 0 || id >= rt.objs.length() {
    return false
  }
  let kind = rt.objs[id].kind
  is_ta_kind(kind) && kind != "TypedArray" && id != proto_of(rt, kind)
}

///|
/// 7.1.20 CanonicalNumericIndexString, projected to (isCanonical, index).
/// `index >= 0` means a valid Int32 integer index; `index == -1` means a
/// canonical numeric key that IsIntegerIndex rejects ("-0", "1.5",
/// "Infinity", "NaN", "1e+21", negative integers).
fn ta_canonical_index(key : String) -> (Bool, Int32) {
  if key == "-0" {
    return (true, -1)
  }
  let d = spec_string_to_number(key)
  if format_num(d) != key {
    return (false, 0)
  }
  if is_nan(d) || d != floor_d(d) || d < 0.0 || d > 2147483647.0 {
    return (true, -1)
  }
  (true, d.to_int())
}

///|
/// 10.4.5.9 IsValidIntegerIndex: detached / out-of-bounds views and
/// out-of-range indices all fail; length-tracking length is re-derived
/// from the Data Block on every call.
fn ta_valid_index(rt : RT, tid : Int32, idx : Int32) -> Bool {
  idx >= 0 && idx < ta_view_len(rt, tid) && ta_view_oob(rt, tid) == false
}

///|
/// 10.4.5.1 [[GetOwnProperty]].
fn ta_exotic_own_desc(rt : RT, tid : Int32, key : String) -> (Bool, Value) {
  if ta_is_instance(rt, tid) == false {
    return (false, VUndefined)
  }
  let (canon, idx) = ta_canonical_index(key)
  if canon == false {
    return (false, VUndefined)
  }
  if ta_valid_index(rt, tid, idx) == false {
    return (true, VUndefined)
  }
  // 10.4.5.1 (ES2026): { value, writable: mutable, enumerable: true,
  //             configurable: mutable } where mutable is false iff the
  // viewed ArrayBuffer is immutable. index-prop-desc.js wants all true;
  // immutable-buffer.js wants writable=false / configurable=false.
  let bid = match get_prop(rt, tid, "_buf") {
    VNum(d) => d.to_int()
    _ => -1
  }
  let mutable = ab_is_immutable(rt, bid) == false
  (true, ch20_make_desc(rt, ta_elem_at(rt, tid, idx), mutable, true, mutable))
}

///|
/// 10.4.5.2 [[HasProperty]] / `in` / Reflect.has.
fn ta_exotic_has(rt : RT, tid : Int32, key : String) -> (Bool, Bool) {
  if ta_is_instance(rt, tid) == false {
    return (false, false)
  }
  let (canon, idx) = ta_canonical_index(key)
  if canon == false {
    return (false, false)
  }
  (true, ta_valid_index(rt, tid, idx))
}

///|
/// 10.4.5.6 [[Get]] for canonical keys. An out-of-range canonical key
/// returns undefined WITHOUT consulting the prototype chain.
fn ta_exotic_get(rt : RT, tid : Int32, key : String) -> (Bool, Value) {
  if ta_is_instance(rt, tid) == false {
    return (false, VUndefined)
  }
  let (canon, idx) = ta_canonical_index(key)
  if canon == false {
    return (false, VUndefined)
  }
  if ta_valid_index(rt, tid, idx) == false {
    return (true, VUndefined)
  }
  (true, ta_elem_at(rt, tid, idx))
}

///|
/// 10.4.5.3 [[DefineOwnProperty]]. Three-way result:
///   Ok(None)      - not a TA / not a canonical index; ordinary path applies
///   Ok(Some(false)) - invariant failure (28.1.5: Reflect -> false,
///                    Object.defineProperty -> TypeError)
///   Ok(Some(true))  - the exotic definition succeeded
///   Err(flow)       - a `?` hook (ToNumber / ToBigInt) abrupted; MUST
///                    propagate, never be turned into `false`.
fn ta_exotic_define(
  rt : RT,
  tid : Int32,
  key : String,
  d : Desc,
) -> Result[Bool?, Flow] {
  if ta_is_instance(rt, tid) == false {
    return Ok(None)
  }
  let (canon, idx) = ta_canonical_index(key)
  if canon == false {
    return Ok(None)
  }
  if ta_valid_index(rt, tid, idx) == false {
    return Ok(Some(false))
  }
  if is_accessor_descriptor(d) {
    return Ok(Some(false))
  }
  // 10.4.5.3 / test262 internals: a [[Configurable]]: true descriptor on
  // a valid canonical index is accepted; the exotic object's own descriptor
  // stays non-configurable. Only the other invariants below reject.
  let _ = ()
  // 9.4.5.3 step 3.b: a [[Configurable]]: false field on a valid
  // canonical index returns false. The Some(false) channel maps to
  // `false` for Reflect.defineProperty and TypeError for
  // Object.defineProperty, exactly like the two invariants below.
  let bid = match get_prop(rt, tid, "_buf") {
    VNum(x) => x.to_int()
    _ => -1
  }
  // 10.4.5.1: the exotic descriptor is { writable: mutable,
  // enumerable: true, configurable: mutable }. ValidateAndApplyProperty-
  // Descriptor compares against THAT, so on an immutable Data Block a
  // `configurable: false` / `writable: false` field is COMPATIBLE, while
  // `true` is an invariant failure (the old code had this backwards and
  // rejected every immutable define).
  let mutable = ab_is_immutable(rt, bid) == false
  if d.has_configurable && d.configurable != mutable {
    return Ok(Some(false))
  }
  if d.has_enumerable && d.enumerable == false {
    return Ok(Some(false))
  }
  if d.has_writable && d.writable != mutable {
    return Ok(Some(false))
  }
  if mutable == false {
    // A non-writable, non-configurable data property may only be
    // redefined with a SameValue [[Value]]. 10.4.5.3 still runs
    // ToNumber / ToBigInt on the value BEFORE the invariant check, so
    // user valueOf hooks are observable exactly once.
    if d.has_value {
      let kind = rt.objs[tid].kind
      if ta_content_is_big(kind) {
        let _ = match dv_big_wrap(d.value, rt) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
      } else {
        let _ = match to_number_checked(d.value, rt) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
      }
      if spec_same_value(d.value, ta_elem_at(rt, tid, idx)) == false {
        return Ok(Some(false))
      }
    }
    return Ok(Some(true))
  }
  if d.has_value {
    // 10.4.5.3 / RAB: a ToPropertyKey or ToNumber hook may have resized
    // the Data Block after this view was created. ta_valid_index above reads
    // the CURRENT bounds, so elems must be re-derived before indexing it.
    ta_resync_view(rt, tid)
    let kind = rt.objs[tid].kind
    if ta_content_is_big(kind) {
      let bits = match dv_big_wrap(d.value, rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      let off = match get_prop(rt, tid, "_byteOffset") {
        VNum(x) => x.to_int()
        _ => 0
      }
      // The ToBigInt hook may detach the buffer; the write is then dropped.
      if ab_is_detached(rt, bid) == false {
        dv_write_u64(rt, bid, off + idx * ta_bpe(kind), true, bits)
      }
      rt.objs[tid].elems[idx] = ta_convert(rt, kind, d.value)
    } else {
      let num = match to_number_checked(d.value, rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if ta_valid_index(rt, tid, idx) == false {
        // A ToNumber hook may detach the buffer; the descriptor is still
        // accepted but the write is dropped (align-detached semantics).
        return Ok(Some(true))
      }
      rt.objs[tid].elems[idx] = ta_convert(rt, kind, VNum(num))
      ta_sync_elem(rt, tid, idx)
    }
  }
  Ok(Some(true))
}

///|
/// 10.4.5.4 [[Delete]]: a valid index is non-configurable; out-of-range
/// canonical keys are absent and therefore deletable.
fn ta_exotic_delete(rt : RT, tid : Int32, key : String) -> (Bool, Bool) {
  if ta_is_instance(rt, tid) == false {
    return (false, false)
  }
  let (canon, idx) = ta_canonical_index(key)
  if canon == false {
    return (false, false)
  }
  (true, ta_valid_index(rt, tid, idx) == false)
}

///|
/// 10.4.5.8 [[OwnPropertyKeys]]: integer indices first, in ascending
/// order, then the ordinary own keys.
fn ta_exotic_own_keys(rt : RT, tid : Int32) -> Array[String] {
  let out : Array[String] = []
  let n = ta_view_len(rt, tid)
  let mut i = 0
  while i < n {
    out.push(i.to_string())
    i = i + 1
  }
  let ks = own_keys(rt, tid)
  let mut j = 0
  while j < ks.length() {
    let (canon, _) = ta_canonical_index(ks[j])
    if canon == false {
      out.push(ks[j])
    }
    j = j + 1
  }
  out
}

///|
/// 10.4.5.5 [[Set]] on canonical keys. `Ok((handled, success))`: success
/// false is a soft failure for Reflect.set and a strict-mode TypeError for
/// an assignment expression.
fn ta_exotic_set(
  rt : RT,
  tid : Int32,
  key : String,
  v : Value,
) -> Result[(Bool, Bool), Flow] {
  if ta_is_instance(rt, tid) == false {
    return Ok((false, false))
  }
  let (canon, idx) = ta_canonical_index(key)
  if canon == false {
    return Ok((false, false))
  }
  // 25.1 Immutable-ArrayBuffer: a canonical numeric index of a view
  // over an immutable Data Block is a NON-WRITABLE own data property, so
  // [[Set]] returns false (Reflect.set -> false; strict PutValue ->
  // TypeError) WITHOUT coercing the RHS and without creating an own
  // property (immutable-buffer-key-is-canonical*-strict.js).
  // lumen's set_member / typedarray::ta_set check the same bit before
  // any ToNumber / ToBigInt of the value.
  let bid = match get_prop(rt, tid, "_buf") {
    VNum(d) => d.to_int()
    _ => -1
  }
  if ab_is_immutable(rt, bid) {
    return Ok((true, false))
  }
  if ta_valid_index(rt, tid, idx) == false {
    // 10.4.5.16 TypedArraySetElement: ToNumber / ToBigInt runs BEFORE the
    // IsValidIntegerIndex check, so a user valueOf hook is observed exactly
    // once even though the write is dropped. (10.4.5.5 step 2.b.ii's
    // "value is not coerced" applies only when Receiver != O, which never
    // reaches this function.)
    let ikind = rt.objs[tid].kind
    if ta_content_is_big(ikind) {
      match dv_big_wrap(v, rt) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
    } else {
      let num = match to_number_checked(v, rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      // 10.4.5.16 step 3: IsValidIntegerIndex is checked AFTER the RHS
      // conversion. The valueOf hook above may have resized the RAB, so a
      // formerly out-of-bounds index can now be valid
      // (resized-out-of-bounds-to-in-bounds-index.js). Write the ALREADY
      // converted number here; falling through to the ordinary path would
      // call ToNumber a second time and observe valueOf twice.
      if ta_valid_index(rt, tid, idx) {
        if idx >= rt.objs[tid].elems.length() {
          ta_resync_view(rt, tid)
        }
        if idx < rt.objs[tid].elems.length() {
          rt.objs[tid].elems[idx] = ta_convert(rt, ikind, VNum(num))
          ta_sync_elem(rt, tid, idx)
        }
      }
    }
    return Ok((true, true))
  }
  let kind = rt.objs[tid].kind
  // 10.4.5.5: ta_valid_index uses the CURRENT view length (which a
  // length-tracking view derives from the RAB), while elems is the
  // construction-time cache. A grow between view creation and this
  // write leaves the cache shorter and Array::set traps.
  if idx >= rt.objs[tid].elems.length() {
    ta_resync_view(rt, tid)
  }
  if idx >= rt.objs[tid].elems.length() {
    return Ok((true, true))
  }
  if ta_content_is_big(kind) {
    if v is VNum(_) || v is VSymbol(_) {
      return Err(
        FThrow(
          error_obj(rt, "TypeError", "cannot store a Number in a BigInt view"),
        ),
      )
    }
    match dv_big_wrap(v, rt) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
  } else {
    if v is VBigInt(_) || v is VSymbol(_) {
      return Err(
        FThrow(
          error_obj(rt, "TypeError", "cannot store a BigInt in a Number view"),
        ),
      )
    }
    let num = match to_number_checked(v, rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    // 10.4.5.16 / 23.2.5.1.6: IsValidIntegerIndex is checked AFTER the
    // RHS conversion. A valueOf hook may resize the RAB so this
    // fixed-length view becomes out of bounds; writing the cached element
    // then corrupted the shorter Data Block
    // (Array/prototype/fill/typed-array-resize.js).
    if ta_valid_index(rt, tid, idx) == false {
      return Ok((true, true))
    }
    rt.objs[tid].elems[idx] = ta_convert(rt, kind, VNum(num))
    ta_sync_elem(rt, tid, idx)
    return Ok((true, true))
  }
  rt.objs[tid].elems[idx] = ta_convert(rt, kind, v)
  ta_sync_elem(rt, tid, idx)
  Ok((true, true))
}
