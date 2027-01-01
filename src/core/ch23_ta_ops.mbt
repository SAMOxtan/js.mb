// Clause 23.2.3 — %TypedArray%.prototype methods that are not part of the
// dense-element core dispatch. Layer rule: this module owns the algorithm
// implementations; ch23_indexed.mbt owns the dispatcher and registration.
// Nothing here reaches into another clause's internal data: all access goes
// through the value/clause-23 public helpers (ta_make, ta_convert, call_value,
// to_integer, c23_sort, spec_same_value_zero, strict_eq, ...).

///|
/// 23.2.5.1.1 ValidateTypedArray: the receiver must carry a
/// [[TypedArrayName]] (encoded as the object kind) and its
/// [[ViewedArrayBuffer]] must not be detached. Every 23.2.3 method runs this
/// before any argument coercion, so a coercion hook that detaches the buffer
/// is observable on the NEXT step instead of silently succeeding.
fn ta_validate(rt : RT, tid : Int32, kind : String) -> Result[Unit, Flow] {
  if is_ta_kind(kind) == false || tid == proto_of(rt, kind) {
    // %TypedArray%.prototype and every concrete constructor's .prototype
    // carry the kind name but have NO [[ViewedArrayBuffer]] /
    // [[TypedArrayName]] slot. ValidateTypedArray must reject them
    // (23.2.3.x this-value-invalid.js).
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "TypedArray method called on incompatible receiver",
        ),
      ),
    )
  }
  match get_prop(rt, tid, "_buf") {
    VNum(d) =>
      if ab_is_detached(rt, d.to_int()) {
        return Err(
          FThrow(
            error_obj(rt, "TypeError", "Cannot operate on a detached buffer"),
          ),
        )
      }
    _ => ()
  }
  // 23.2.5.1.1 / 6.2.9: ValidateTypedArray checks IsTypedArrayOutOfBounds
  // too. A fixed-length view whose Data Block shrank below byteOffset +
  // byteLength behaves like a detached buffer at method entry.
  if ta_view_oob(rt, tid) {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "Cannot operate on an out-of-bounds TypedArray",
        ),
      ),
    )
  }
  Ok(())
}

///|
/// 7.3.x / 23.2.3: predicate and reducer methods require the first argument
/// to be callable. This check happens after ValidateTypedArray and before
/// any length/index arithmetic.
fn ta_require_cb(rt : RT, cb : Value) -> Result[Unit, Flow] {
  if is_callable(cb) {
    Ok(())
  } else {
    Err(FThrow(error_obj(rt, "TypeError", "callback is not a function")))
  }
}

///|
/// 23.2.3 RelativeIndex: ToIntegerOrInfinity with negative values counted
/// back from `len`, clamped to [0, len]. Used by copyWithin/fill/slice-like
/// algorithms that must not read out of the captured length.
/// 23.2.3.5: the Double-domain sibling of ta_rel_index. ToIntegerOrInfinity
/// must keep ±Infinity alive until the [0, n] clamp (ta_to_int / Int32
/// projection folds it to 0, breaking copyWithin(..., Infinity)).
fn ta_rel_index_d(rt : RT, v : Value, n : Int32) -> Result[Int32, Flow] {
  let d = match sp_int_or_inf_checked(v, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let x = if d < 0.0 { 0.0 - floor_d(0.0 - d) } else { floor_d(d) }
  if is_nan(x) || x <= 0.0 {
    Ok(0)
  } else if x >= n.to_double() {
    Ok(n)
  } else {
    Ok(x.to_int())
  }
}

///|
/// 22.2.3.5 / 22.1.3.3 copyWithin RelativeIndex: unlike ta_rel_index_d
/// (a plain [0, n] clamp), a negative value counts back from len.
/// ToIntegerOrInfinity keeps ±Infinity alive until the clamp so that
/// `copyWithin(-Infinity, 0)` lands at 0 and `copyWithin(Infinity, 0)`
/// at len; trunc is toward zero, and NaN becomes 0.
fn ta_copywithin_rel(rt : RT, v : Value, n : Int32) -> Result[Int32, Flow] {
  let d = match sp_int_or_inf_checked(v, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let x = if d < 0.0 { 0.0 - floor_d(0.0 - d) } else { floor_d(d) }
  let len = n.to_double()
  let r = if is_nan(x) {
    0.0
  } else if x < 0.0 {
    let y = len + x
    if y < 0.0 {
      0.0
    } else {
      y
    }
  } else if x > len {
    len
  } else {
    x
  }
  Ok(r.to_int())
}

///|
fn ta_rel_index(i : Int32, n : Int32) -> Int32 {
  if i < 0 {
    let k = n + i
    if k < 0 {
      0
    } else {
      k
    }
  } else if i > n {
    n
  } else {
    i
  }
}

///|
/// TypedArrayCreate(sameType, len): the change-array-by-copy family and the
/// non-species algorithms produce a view of the SAME element type as the
/// receiver, never consulting @@species (23.2.3.x step "Let A be ?
/// TypedArrayCreate(O, ...)"). `ta_make` performs the element-type
/// conversion on every supplied value.
fn ta_create_like(rt : RT, kind : String, vals : Array[Value]) -> Value {
  ta_make(rt, kind, vals)
}

///|
/// Build the canonical descending/ascending index sequence for a reducer or
/// predicate without allocating a Value array: the caller passes a Bool for
/// direction and an Int32 length, and we hand back an Int32 array of indices.
fn ta_index_order(n : Int32, reverse : Bool) -> Array[Int32] {
  let out : Array[Int32] = []
  if reverse {
    let mut k = n - 1
    while k >= 0 {
      out.push(k)
      k = k - 1
    }
  } else {
    let mut k = 0
    while k < n {
      out.push(k)
      k = k + 1
    }
  }
  out
}

///|
/// %TypedArray%.prototype algorithm dispatch (23.2.3). Called only for
/// method names the dense core in ch23_indexed.mbt does not own. `elems` is
/// the live element store captured by the caller; every write goes through
/// ta_convert so BigInt/Number content types stay exact.
fn call_ta_ext_method(
  rt : RT,
  this_v : Value,
  kind : String,
  tid : Int32,
  elems : Array[Value],
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  let _ = match ta_validate(rt, tid, kind) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  // 23.2.5.1.1 accessMode=write: copyWithin is the only mutating method
  // in the ext-method layer; reject an immutable Data Block BEFORE
  // `arg(args, 0)` / any parameter coercion (immutable-buffer.js).
  if m == "copyWithin" {
    let wbid = match get_prop(rt, tid, "_buf") {
      VNum(d) => d.to_int()
      _ => -1
    }
    if wbid >= 0 && ab_is_immutable(rt, wbid) {
      return Err(
        FThrow(
          error_obj(rt, "TypeError", "Cannot write to an immutable buffer"),
        ),
      )
    }
  }
  let n = elems.length()
  let cb = arg(args, 0)
  // 23.2.3.x algorithms are the 23.1.3.x ones with [[ArrayLength]]: the
  // optional thisArg becomes the callback's this value — EXCEPT reduceRight
  // (and reduce), whose args[1] is the initialValue and which has NO
  // thisArg parameter. Passing 0 as the callback's `this` broke
  // reduceRight/callbackfn-this.js (expected globalThis).
  let this_arg = if m == "reduceRight" { VUndefined } else { arg(args, 1) }

  // 23.2.3.7 / 23.2.3.xx: every / some. Abort as soon as the predicate
  // decides the answer; callback receives (value, index, O).
  if m == "every" || m == "some" {
    let _ = match ta_require_cb(rt, cb) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let want_all = m == "every"
    let mut i = 0
    while i < n {
      let r = match
        call_value(rt, this_arg, cb, [
          ta_elem_at(rt, tid, i),
          VNum(i.to_double()),
          this_v,
        ]) {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      let truthy = to_boolean(r, rt)
      if want_all && truthy == false {
        return Ok(VBool(false))
      }
      if want_all == false && truthy {
        return Ok(VBool(true))
      }
      i = i + 1
    }
    return Ok(VBool(want_all))
  }

  // 23.2.3.x find / findIndex / findLast / findLastIndex. Reverse variants
  // walk the same captured length in descending order.
  if m == "find" || m == "findIndex" || m == "findLast" || m == "findLastIndex" {
    let _ = match ta_require_cb(rt, cb) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let want_value = m == "find" || m == "findLast"
    let reverse = m == "findLast" || m == "findLastIndex"
    let order = ta_index_order(n, reverse)
    let mut j = 0
    while j < order.length() {
      let k = order[j]
      let v = ta_elem_at(rt, tid, k)
      let r = match
        call_value(rt, this_arg, cb, [v, VNum(k.to_double()), this_v]) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if to_boolean(r, rt) {
        if want_value {
          return Ok(v)
        }
        return Ok(VNum(k.to_double()))
      }
      j = j + 1
    }
    if want_value {
      return Ok(VUndefined)
    }
    return Ok(VNum(-1.0))
  }

  // 23.2.3.x reduceRight: same accumulator protocol as reduce but the
  // index order is reversed. No initial value on an empty view is a
  // TypeError, not undefined.
  if m == "reduceRight" {
    let _ = match ta_require_cb(rt, cb) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let order = ta_index_order(n, true)
    let mut acc = VUndefined
    let mut start = 0
    if args.length() > 1 {
      acc = args[1]
    } else {
      if n == 0 {
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "Reduce of empty array with no initial value",
            ),
          ),
        )
      }
      acc = elems[order[0]]
      start = 1
    }
    let mut j = start
    while j < order.length() {
      let k = order[j]
      let r = match
        call_value(rt, this_arg, cb, [
          acc,
          ta_elem_at(rt, tid, k),
          VNum(k.to_double()),
          this_v,
        ]) {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      acc = r
      j = j + 1
    }
    return Ok(acc)
  }

  // 23.2.3.x lastIndexOf: strict equality (NaN never matches), fromIndex
  // defaults to len-1, negative values count back from len.
  if m == "lastIndexOf" {
    let target = arg(args, 0)
    if n == 0 {
      return Ok(VNum(-1.0))
    }
    let from_arg = if args.length() > 1 {
      match ta_from_index_double(rt, args[1]) {
        Ok(v) => v
        Err(e) => return Err(e)
      }
    } else {
      (n - 1).to_double()
    }
    // 23.2.3.17 step 3/7: len is captured BEFORE the fromIndex coercion,
    // so a resize inside valueOf cannot change the relative index space.
    // The detach/OOB effect is observed per element through
    // 10.4.5.2 [[HasProperty]] (ta_valid_index), not by re-deriving len.
    // +/-infinity are preserved by ToIntegerOrInfinity: +infinity clamps
    // to n-1 (the last index), -infinity leaves k negative (no scan).
    let mut k = if from_arg == inf() {
      n - 1
    } else if from_arg == 0.0 - inf() {
      -1
    } else {
      let fi = from_arg.to_int()
      let r = if fi < 0 { n + fi } else { fi }
      if r >= n {
        n - 1
      } else {
        r
      }
    }
    while k >= 0 {
      if ta_valid_index(rt, tid, k) && strict_eq(ta_elem_at(rt, tid, k), target) {
        return Ok(VNum(k.to_double()))
      }
      k = k - 1
    }
    return Ok(VNum(-1.0))
  }

  // 23.2.3.x copyWithin: clamp target/start/end to the captured length,
  // copy from a snapshot so overlapping regions cannot be overwritten
  // before being read.
  if m == "copyWithin" {
    // 23.2.3.5: [[ArrayLength]] and the element values must come from
    // the CURRENT Data Block. ta_resync_view refreshes the element cache
    // for a length-tracking view (RAB grow/shrink between writes and the
    // copyWithin call); the outer `n` is a construction-time Int32 snapshot.
    ta_resync_view(rt, tid)
    let cw_n = elems.length()
    let to = match ta_copywithin_rel(rt, arg(args, 0), cw_n) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let from = match ta_copywithin_rel(rt, arg(args, 1), cw_n) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let fin = if args.length() > 2 && (arg(args, 2) is VUndefined) == false {
      match ta_copywithin_rel(rt, args[2], cw_n) {
        Ok(v) => v
        Err(e) => return Err(e)
      }
    } else {
      cw_n
    }
    // 23.2.3.5 step 11.c: a valueOf hook may detach the buffer during
    // ANY of the three ToIntegerOrInfinity coercions above. Validate the
    // receiver BEFORE the count computation so the early `count <= 0`
    // return cannot bypass the detached check
    // (copyWithin/coerced-values-*-detached.js).
    let _ = match ta_validate(rt, tid, kind) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let count = if fin - from < cw_n - to { fin - from } else { cw_n - to }
    if count <= 0 {
      return Ok(this_v)
    }
    // 23.2.3.5 step 11.c: IsDetachedBuffer(O.[[ViewedArrayBuffer]])
    // AFTER all three ToIntegerOrInfinity coercions — a valueOf hook
    // may detach the buffer mid-call.
    let _ = match ta_validate(rt, tid, kind) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    // 23.2.3.5 steps 10.c-i: MakeTypedArrayWithBufferWitnessRecord reads
    // the CURRENT RAB length (a valueOf hook above may have resized it),
    // then to/from/final are clamped to it and count is recomputed.
    ta_resync_view(rt, tid)
    let live_n = ta_view_len(rt, tid)
    let cto = if to > live_n { live_n } else { to }
    let cfrom = if from > live_n { live_n } else { from }
    let cfin = if fin > live_n { live_n } else { fin }
    // 23.2.3.6: count comes from the length captured BEFORE the
    // ToIntegerOrInfinity coercions, so a valueOf hook that GROWS the RAB
    // cannot copy into the new slots (coerced-target-start-grow.js). But a
    // hook that SHRINKS it must truncate the copy to the LIVE length,
    // otherwise the snapshot reads out-of-bounds elements
    // (coerced-target-start-end-shrink.js). Take the min of both.
    let live_count = if cfin - cfrom < live_n - cto {
      cfin - cfrom
    } else {
      live_n - cto
    }
    let ccount = if count < live_count { count } else { live_count }
    let snapshot : Array[Value] = []
    let mut j = 0
    while j < ccount {
      // 10.4.5.6 [[Get]]: decode the CURRENT Data Block bytes, not the
      // view's element cache. ta_resync_view fixes only the LENGTH, so a
      // same-length write through another view over the same RAB would
      // otherwise stay invisible (copyWithin/resizable-buffer.js).
      snapshot.push(ta_elem_at(rt, tid, cfrom + j))
      j = j + 1
    }
    let mut q = 0
    while q < ccount {
      // 10.4.5.9 / 23.2.3.5 step 11: Set() on an integer-indexed exotic
      // object IGNORES an out-of-bounds index. The RAB can shrink during
      // one of the ToIntegerOrInfinity coercions above, and ta_elem_at's
      // ta_resync_view then pops `elems` below `count`. Check the live
      // cache length AND the spec's IsValidIntegerIndex before writing,
      // otherwise Array::set traps and kills the whole shard.
      if cto + q >= 0 && cto + q < elems.length() &&
        ta_valid_index(rt, tid, cto + q) {
        elems[cto + q] = ta_convert(rt, kind, snapshot[q])
        ta_sync_elem(rt, tid, cto + q)
      }
      q = q + 1
    }
    return Ok(this_v)
  }

  // 23.2.3.x change-array-by-copy family. TypedArrayCreate uses the SAME
  // element type; @@species is never consulted by these three algorithms.
  if m == "toReversed" {
    let vals : Array[Value] = []
    let mut k = n - 1
    while k >= 0 {
      vals.push(ta_elem_at(rt, tid, k))
      k = k - 1
    }
    return Ok(ta_create_like(rt, kind, vals))
  }
  if m == "toSorted" {
    // 23.2.3.x toSorted step 1: IsCallable check BEFORE reading length.
    let cmpv = arg(args, 0)
    if (cmpv is VUndefined) == false && is_callable(cmpv) == false {
      return Err(
        FThrow(error_obj(rt, "TypeError", "comparator is not a function")),
      )
    }
    let vals : Array[Value] = []
    let mut k = 0
    while k < n {
      vals.push(ta_elem_at(rt, tid, k))
      k = k + 1
    }
    let _ = match c23_sort_numeric(rt, vals, cmpv) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    return Ok(ta_create_like(rt, kind, vals))
  }
  if m == "with" {
    // 23.2.3.x (2025 revision) step 4-8: ToIntegerOrInfinity(index) runs
    // BEFORE ToNumber/ToBigInt(value), but BOTH run before the index range
    // check (order-of-evaluation.js, index-throw-completion.js). The old
    // order coerced value first, and ta_to_int folded ±Infinity / 2**53 to
    // zero, so every out-of-range infinity silently succeeded.
    let di = match ta_from_index_double(rt, arg(args, 0)) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    // ta_checked_convert is the single abrupt-aware element-conversion
    // channel (it covers both content types and ToPrimitive hooks).
    let nv = match ta_checked_convert(rt, kind, arg(args, 1)) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    // step 7: IsValidIntegerIndex against the view's CURRENT state. A
    // coercion hook may resize the RAB, so re-sync and re-read the length
    // here instead of using the dispatch-time snapshot `n`.
    ta_resync_view(rt, tid)
    let cur = ta_view_len(rt, tid)
    let kd = if di < 0.0 { n.to_double() + di } else { di }
    if is_nan(kd) || kd < 0.0 || kd >= cur.to_double() || kd != floor_d(kd) {
      return Err(
        FThrow(error_obj(rt, "RangeError", "Invalid typed array index")),
      )
    }
    // The result keeps the length captured at step 3. ta_elem_at decodes
    // the CURRENT Data Block, so a coercion hook that shrinks the RAB
    // makes the remaining reads return undefined. Only BigInt views reject
    // undefined (Set with a BigInt content type -> TypeError); numeric
    // views convert it to 0 / NaN as the spec's `converted` expects.
    let big_view = kind == "BigInt64Array" || kind == "BigUint64Array"
    let vals : Array[Value] = []
    let mut j = 0
    while j < n {
      let ev = ta_elem_at(rt, tid, j)
      if big_view && ev is VUndefined {
        return Err(
          FThrow(
            error_obj(rt, "TypeError", "TypedArray element is out of bounds"),
          ),
        )
      }
      vals.push(ev)
      j = j + 1
    }
    let ki = kd.to_int()
    if ki < n {
      vals[ki] = nv
    }
    return Ok(ta_create_like(rt, kind, vals))
  }
  if m == "toSpliced" {
    let vals : Array[Value] = []
    let mut j = 0
    while j < n {
      vals.push(ta_elem_at(rt, tid, j))
      j = j + 1
    }
    return Ok(ta_create_like(rt, kind, vals))
  }

  // 23.2.3.x toLocaleString: walk the captured length, invoke each
  // element's toLocaleString, join with the host's list separator.
  if m == "toLocaleString" {
    let mut out = ""
    let mut i = 0
    while i < n {
      if i > 0 {
        out = out + ","
      }
      // 23.2.3.x: the loop still uses the CAPTURED length, but a user
      // toLocaleString hook may shrink the resizable buffer mid-loop.
      // ta_elem_at then returns undefined for out-of-range slots; the
      // spec's "if nextElement is not undefined and not null" skips
      // them, leaving only the separator (user-provided-…-shrink.js).
      let elem = ta_elem_at(rt, tid, i)
      if (elem is VUndefined) == false {
        let f = match get_prop_accessor(rt, elem, "toLocaleString") {
          Ok(v) => v
          Err(e) => return Err(e)
        }
        if is_callable(f) {
          let s = match call_value(rt, elem, f, []) {
            Ok(v) => v
            Err(e) => return Err(e)
          }
          // 7.1.18: ToString on the toLocaleString result is
          // abrupt-capable; a valueOf/toString hook that throws must
          // propagate.
          let str = match to_string_checked(s, rt) {
            Ok(x) => x
            Err(e) => return Err(e)
          }
          out = out + str
        } else {
          let str = match to_string_checked(elem, rt) {
            Ok(x) => x
            Err(e) => return Err(e)
          }
          out = out + str
        }
      }
      i = i + 1
    }
    return Ok(VStr(out))
  }

  not_impl(rt, "TypedArray.prototype." + m)
}

///|

///|
/// 7.1.5 ToIntegerOrInfinity for fromIndex, preserving +/-infinity.
/// `to_integer_checked` folds |d| > 1e308 into 0 because it returns an
/// Int32; the indexOf / lastIndexOf / includes algorithms clamp to the
/// captured length themselves, so that fold is observable
/// (fromIndex-infinity.js). Infinity and any magnitude beyond Int32
/// saturate here; finite values are floored toward -infinity.
fn ta_from_index_double(rt : RT, v : Value) -> Result[Double, Flow] {
  let d = match to_number_checked(v, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if is_nan(d) {
    return Ok(0.0)
  }
  if d == inf() || d > 1.0e15 {
    return Ok(inf())
  }
  if d == 0.0 - inf() || d < 0.0 - 1.0e15 {
    return Ok(0.0 - inf())
  }
  Ok(floor_d(d))
}

///|
/// 7.1.5 ToIntegerOrInfinity with abrupt-completion propagation: a Symbol
/// (or an object whose valueOf returns one) must throw TypeError instead
/// of silently becoming 0. 23.2.3.x copyWithin / lastIndexOf / with run
/// this on user-controlled arguments BEFORE any index arithmetic.
fn ta_to_int(rt : RT, v : Value) -> Result[Int32, Flow] {
  to_integer_checked(v, rt)
}

///|
/// Names owned by this layer. ch23_indexed.mbt registers them on
/// %TypedArray%.prototype so the dispatcher can route them here.
fn ta_ext_method_names() -> Array[String] {
  [
    "every", "some", "find", "findIndex", "findLast", "findLastIndex", "reduceRight",
    "lastIndexOf", "copyWithin", "toReversed", "toSorted", "with", "toSpliced", "toLocaleString",
  ]
}
