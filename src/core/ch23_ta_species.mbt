///|
/// 23.2.4.1 TypedArraySpeciesCreate / 23.2.4.2 TypedArrayCreateFromConstructor,
/// plus the five %TypedArray%.prototype methods that consume the species
/// channel (slice, subarray, map, filter) or need the same ordered
/// validation boundary (set).
///
/// Design: ONE channel (ta_species_create) and ONE exit (ta_validate_created),
/// with every user-visible step expressed in ecma262 order. The engine's
/// Result[Value, Flow] completion channel replaces the checked-helper
/// fallback of the reference design; the view state stays derived from the
/// Data Block (ta_view_len / ta_elem_at / ta_sync_elem), never from a
/// snapshot captured at method entry.

///|
/// 6.2.9 / 25.2: IsImmutableBuffer is a property of the Data Block owner.
fn ab_is_immutable(rt : RT, id : Int32) -> Bool {
  id >= 0 &&
  id < rt.objs.length() &&
  get_prop(rt, id, "_immutable") is VBool(true)
}

///|
/// 23.2.6: the ContentType of a typed array is derived from its
/// [[TypedArrayName]], not stored in a writable slot.
fn ta_content_is_big(kind : String) -> Bool {
  kind == "BigInt64Array" || kind == "BigUint64Array"
}

///|
/// 23.2.5.1.4: IsTypedArrayOutOfBounds — a fixed-length view whose Data
/// Block shrank below its byteOffset + byteLength, or a detached view.
/// Length-tracking views stay in bounds (their length is re-derived).
fn ta_view_oob(rt : RT, tid : Int32) -> Bool {
  if tid < 0 || tid >= rt.objs.length() {
    return true
  }
  match get_prop(rt, tid, "_buf") {
    VNum(d) => {
      let bid = d.to_int()
      if ab_is_detached(rt, bid) {
        return true
      }
      let tracking = get_prop(rt, tid, "_tracking") is VBool(true)
      let off = match get_prop(rt, tid, "_byteOffset") {
        VNum(x) => x.to_int()
        _ => 0
      }
      let bpe = ta_bpe(rt.objs[tid].kind)
      // 23.2.5.1.4: an auto-length view is OOB when its byteOffset is
      // beyond the (possibly resized) Data Block; a fixed-length view is
      // OOB when byteOffset + [[ArrayLength]]*BPE exceeds the Block.
      if tracking {
        ab_size(rt, bid) < off
      } else {
        ab_size(rt, bid) < off + rt.objs[tid].elems.length() * bpe
      }
    }
    _ => false
  }
}

///|
/// 23.2.5.1.1 ValidateTypedArray (with the 2026 accessMode parameter).
/// `write` additionally rejects an immutable Data Block.
fn ta_validate_typed_array(
  rt : RT,
  tid : Int32,
  write : Bool,
) -> Result[Unit, Flow] {
  let bid = match get_prop(rt, tid, "_buf") {
    VNum(d) => d.to_int()
    _ => -1
  }
  if bid >= 0 && ab_is_detached(rt, bid) {
    return Err(
      FThrow(error_obj(rt, "TypeError", "Cannot operate on a detached buffer")),
    )
  }
  if ta_view_oob(rt, tid) {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "Cannot operate on an out-of-bounds TypedArray",
        ),
      ),
    )
  }
  if write && bid >= 0 && ab_is_immutable(rt, bid) {
    return Err(
      FThrow(error_obj(rt, "TypeError", "Cannot write to an immutable buffer")),
    )
  }
  Ok(())
}

///|
/// 23.2.4.2 / 23.2.4.1: the single exit for a species-created view.
/// Enforces "did return a real TypedArray", content type equality,
/// ValidateTypedArray(write), and the single-Number length lower bound.
fn ta_validate_created(
  rt : RT,
  result : Value,
  exemplar_kind : String,
  args : Array[Value],
  write : Bool,
) -> Result[Value, Flow] {
  let id = obj_id_of(result)
  let kind = if id >= 0 && id < rt.objs.length() {
    rt.objs[id].kind
  } else {
    ""
  }
  if is_ta_kind(kind) == false ||
    kind == "TypedArray" ||
    id == proto_of(rt, kind) {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "species constructor did not return a TypedArray",
        ),
      ),
    )
  }
  // An empty exemplar means "no content-type constraint" (TypedArrayCreate
  // from a static factory, where C decides the element type).
  if exemplar_kind.length() > 0 &&
    ta_content_is_big(kind) != ta_content_is_big(exemplar_kind) {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "species constructor returned a different content type",
        ),
      ),
    )
  }
  let _ = match ta_validate_typed_array(rt, id, write) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if args.length() == 1 {
    match args[0] {
      VNum(d) => {
        if ta_view_oob(rt, id) {
          return Err(
            FThrow(
              error_obj(rt, "TypeError", "species result is out of bounds"),
            ),
          )
        }
        if ta_view_len(rt, id).to_double() < d {
          return Err(
            FThrow(error_obj(rt, "TypeError", "species result is too short")),
          )
        }
      }
      _ => ()
    }
  }
  Ok(result)
}

///|
/// 23.2.4.1 TypedArraySpeciesCreate ( exemplar, argumentList [ , accessMode ] ).
/// 7.3.20 SpeciesConstructor is inlined here so the TA default constructor
/// (table 73, keyed by [[TypedArrayName]]) can be passed as fallback.
/// Every Get runs through the abrupt-capable [[Get]] channel, exactly once.
fn ta_species_create(
  rt : RT,
  exemplar : Value,
  kind : String,
  args : Array[Value],
  write : Bool,
) -> Result[Value, Flow] {
  let fallback = get_prop(rt, rt.global[0], kind)
  let c = match get_prop_accessor(rt, exemplar, "constructor") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if c is VUndefined {
    let r = match construct(rt, fallback, args) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return ta_validate_created(rt, r, kind, args, write)
  }
  let is_obj = match c {
    VObj(_) | VFunc(_) | VNative(_) => true
    _ => false
  }
  if is_obj == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "constructor is not an object")),
    )
  }
  let species_key = to_property_key(VSymbol("Symbol.species"), rt)
  let s = match get_prop_accessor(rt, c, species_key) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let ctor = if is_nullish(s) { fallback } else { s }
  if is_constructor_value(rt, ctor) == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "@@species is not a constructor")),
    )
  }
  let r = match construct(rt, ctor, args) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  ta_validate_created(rt, r, kind, args, write)
}

///|
/// 10.4.5.5 [[Set]] on a species result: Integer-Indexed exotic writes
/// convert through the target's ContentType. An out-of-bounds or detached
/// result is an abrupt TypeError (Set(..., true) semantics).
fn ta_set_created_elem(
  rt : RT,
  aid : Int32,
  idx : Int32,
  v : Value,
) -> Result[Unit, Flow] {
  let kind = rt.objs[aid].kind
  if ta_content_is_big(kind) {
    if v is VNum(_) || v is VSymbol(_) {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "cannot store a Number/Symbol in a BigInt view",
          ),
        ),
      )
    }
  } else if v is VBigInt(_) || v is VSymbol(_) {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "cannot store a BigInt/Symbol in a Number view",
        ),
      ),
    )
  }
  // 10.4.5.9 IntegerIndexedElementSet: the ToNumber / ToBigInt
  // conversion (and its abrupt completions) happens FIRST, then an
  // out-of-bounds / invalid index simply returns unused. A species
  // result over a RAB may grow/shrink during the map callback
  // (speciesctor-resizable-buffer-grow/shrink.js); throwing here
  // aborted the whole loop instead of silently skipping the write.
  let cv = match ta_checked_convert(rt, kind, v) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if idx < 0 || idx >= ta_view_len(rt, aid) || ta_view_oob(rt, aid) {
    return Ok(())
  }
  rt.objs[aid].elems[idx] = cv
  ta_sync_elem(rt, aid, idx)
  Ok(())
}

///|
/// 23.2.3.29/.30 SetTypedArrayFrom* writes into the RECEIVER. After a
/// detach during a source Get, the tail of the loop must not throw: the
/// writes are simply discarded by IsValidIntegerIndex.
///|
/// 23.2.3.30: the value has ALREADY been converted (ToNumber/ToBigInt)
/// by the time Set() runs, so IsValidIntegerIndex only decides whether
/// the write is discarded. Conversion side effects must stay observable.
fn ta_set_target_converted(
  rt : RT,
  tid : Int32,
  idx : Int32,
  cv : Value,
) -> Result[Unit, Flow] {
  if idx < 0 || idx >= ta_view_len(rt, tid) || ta_view_oob(rt, tid) {
    return Ok(())
  }
  rt.objs[tid].elems[idx] = cv
  ta_sync_elem(rt, tid, idx)
  Ok(())
}

///|
fn ta_set_target_elem(
  rt : RT,
  tid : Int32,
  idx : Int32,
  v : Value,
) -> Result[Unit, Flow] {
  // IsValidIntegerIndex failure (detach during a source Get) discards
  // this write silently; the conversion-channel errors still propagate.
  if idx < 0 || idx >= ta_view_len(rt, tid) || ta_view_oob(rt, tid) {
    return Ok(())
  }
  let kind = rt.objs[tid].kind
  let cv = match ta_checked_convert(rt, kind, v) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  rt.objs[tid].elems[idx] = cv
  ta_sync_elem(rt, tid, idx)
  Ok(())
}

///|
/// The five species-adjacent algorithms. `call_ta_method` owns the brand
/// check; this layer owns everything after ValidateTypedArray.

///|
/// 7.1.5 ToIntegerOrInfinity for the slice / subarray relative index.
/// `to_integer_checked` clamps |d| > 1e308 (including both infinities)
/// to 0, which turned `slice(Infinity)` into `slice(0)`. Map the two
/// infinities onto Int32 sentinels; c23_norm then clamps to [0, len].
fn ta_species_index(rt : RT, v : Value) -> Result[Int32, Flow] {
  let d = match to_number_checked(v, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if is_nan(d) {
    return Ok(0)
  }
  if d == inf() {
    return Ok(2147483647)
  }
  if d == 0.0 - inf() {
    return Ok(-2147483648)
  }
  if d > 2147483647.0 {
    return Ok(2147483647)
  }
  if d < -2147483648.0 {
    return Ok(-2147483648)
  }
  Ok(d.to_int())
}

///|
fn call_ta_species_method(
  rt : RT,
  this_v : Value,
  kind : String,
  tid : Int32,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if m != "subarray" {
    let _ = match ta_validate_typed_array(rt, tid, false) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  }
  let len = ta_view_len(rt, tid)
  if m == "slice" {
    let start = c23_norm(
      match ta_species_index(rt, arg(args, 0)) {
        Ok(x) => x
        Err(e) => return Err(e)
      },
      len,
    )
    // 23.2.3.x: relativeEnd is len ONLY when end is undefined;
    // every other value (including null -> 0) goes through
    // ToIntegerOrInfinity (tointeger-end.js).
    let mut end = if args.length() > 1 && (args[1] is VUndefined) == false {
      c23_norm(
        match ta_species_index(rt, args[1]) {
          Ok(x) => x
          Err(e) => return Err(e)
        },
        len,
      )
    } else {
      len
    }
    if end < start {
      end = start
    }
    let count = end - start
    // 23.2.3.x: Construct happens BEFORE the source is re-validated, so a
    // custom species ctor detaching the source with count=0 still succeeds.
    let a = match
      ta_species_create(rt, this_v, kind, [VNum(count.to_double())], true) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let aid = obj_id_of(a)
    if count > 0 {
      if ta_view_oob(rt, tid) {
        return Err(
          FThrow(error_obj(rt, "TypeError", "source is out of bounds")),
        )
      }
      // 23.2.3.x step 14: re-witness the SOURCE after
      // ToIntegerOrInfinity(start) / the species Construct may have
      // resized its backing buffer (checked at step 14.b above).
      // c. endIndex = min(endIndex, TypedArrayLength(taRecord))
      // d. countBytes = max(endIndex - startIndex, 0)
      // The result A was already created with the ORIGINAL count, so
      // shrinking only skips copies and leaves its zero-filled elements.
      let now_len = ta_view_len(rt, tid)
      let capped_end = if end < now_len { end } else { now_len }
      let copy_count = if capped_end > start { capped_end - start } else { 0 }
      // Sequential element writes: a species ctor may return a view that
      // aliases the source buffer, so no memcpy shortcut is permitted.
      let mut j = 0
      while j < copy_count {
        let v = ta_elem_at(rt, tid, start + j)
        let _ = match ta_set_created_elem(rt, aid, j, v) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        j = j + 1
      }
    }
    return Ok(a)
  }
  if m == "subarray" {
    let begin = c23_norm(
      match ta_species_index(rt, arg(args, 0)) {
        Ok(x) => x
        Err(e) => return Err(e)
      },
      len,
    )
    // 23.2.3.x: relativeEnd is len ONLY when end is undefined;
    // every other value (including null -> 0) goes through
    // ToIntegerOrInfinity (tointeger-end.js).
    let mut end = if args.length() > 1 && (args[1] is VUndefined) == false {
      c23_norm(
        match ta_species_index(rt, args[1]) {
          Ok(x) => x
          Err(e) => return Err(e)
        },
        len,
      )
    } else {
      len
    }
    if end < begin {
      end = begin
    }
    let new_len = end - begin
    // A view built from a number/iterable owns no Data Block until its
    // `buffer` getter materialises one; subarray's Construct receives that
    // real buffer, so the lazy path must be exercised here first.
    let bid = match get_prop(rt, tid, "_buf") {
      VNum(d) => d.to_int()
      _ =>
        match call_ta_method(rt, this_v, "buffer", []) {
          Ok(VObj(x)) => x
          _ => -1
        }
    }
    let off = match get_prop(rt, tid, "_byteOffset") {
      VNum(d) => d.to_int()
      _ => 0
    }
    let begin_byte = off + begin * ta_bpe(kind)
    // 23.2.3.28 step 15-18: the 2-argument species form is reserved for
    // a LENGTH-TRACKING view over a RESIZABLE ArrayBuffer. `_tracking`
    // alone is not enough — ta_from_buffer sets it whenever `length` was
    // omitted, even for a fixed-length ArrayBuffer, so subarray dropped
    // newLength from the Construct argumentList. `_maxByteLength` marks
    // a RAB (same test as ta_from_buffer).
    let tracking = get_prop(rt, tid, "_tracking") is VBool(true)
    let resizable = get_prop(rt, bid, "_maxByteLength") is VNum(_)
    let arguments : Array[Value] = [VObj(bid), VNum(begin_byte.to_double())]
    if tracking == false || resizable == false || args.length() > 1 {
      arguments.push(VNum(new_len.to_double()))
    }
    return ta_species_create(rt, this_v, kind, arguments, false)
  }
  if m == "map" {
    let cb = arg(args, 0)
    if is_callable(cb) == false {
      return Err(
        FThrow(error_obj(rt, "TypeError", "callback is not a function")),
      )
    }
    let this_arg = arg(args, 1)
    // 23.2.3.x map: A is created BEFORE the callback loop, so a species
    // abrupt completion must happen with zero callback calls.
    let a = match
      ta_species_create(rt, this_v, kind, [VNum(len.to_double())], true) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let aid = obj_id_of(a)
    let mut k = 0
    while k < len {
      let v = ta_elem_at(rt, tid, k)
      let r = match
        call_value(rt, this_arg, cb, [v, VNum(k.to_double()), this_v]) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      let _ = match ta_set_created_elem(rt, aid, k, r) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      k = k + 1
    }
    return Ok(a)
  }
  if m == "filter" {
    let cb = arg(args, 0)
    if is_callable(cb) == false {
      return Err(
        FThrow(error_obj(rt, "TypeError", "callback is not a function")),
      )
    }
    let this_arg = arg(args, 1)
    // 23.2.3.x filter: the callback loop finishes BEFORE the species
    // channel is consulted; the argument is the exact kept count.
    let kept : Array[Value] = []
    let mut k = 0
    while k < len {
      let v = ta_elem_at(rt, tid, k)
      let r = match
        call_value(rt, this_arg, cb, [v, VNum(k.to_double()), this_v]) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if to_boolean(r, rt) {
        kept.push(v)
      }
      k = k + 1
    }
    let a = match
      ta_species_create(
        rt,
        this_v,
        kind,
        [VNum(kept.length().to_double())],
        true,
      ) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let aid = obj_id_of(a)
    let mut j = 0
    while j < kept.length() {
      let _ = match ta_set_created_elem(rt, aid, j, kept[j]) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      j = j + 1
    }
    return Ok(a)
  }
  if m == "set" {
    // 23.2.3.29 step 5: immutable target is rejected BEFORE any argument
    // conversion, so source length / offset valueOf hooks must not run.
    let tbid = match get_prop(rt, tid, "_buf") {
      VNum(d) => d.to_int()
      _ => -1
    }
    if tbid >= 0 && ab_is_immutable(rt, tbid) {
      return Err(
        FThrow(
          error_obj(rt, "TypeError", "Cannot write to an immutable buffer"),
        ),
      )
    }
    let target_offset = match ta_species_index(rt, arg(args, 1)) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if target_offset < 0 {
      return Err(FThrow(error_obj(rt, "RangeError", "offset out of bounds")))
    }
    let _ = match ta_validate_typed_array(rt, tid, false) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let src_v = arg(args, 0)
    let sid = obj_id_of(src_v)
    let src_is_ta = sid >= 0 &&
      sid < rt.objs.length() &&
      is_ta_kind(rt.objs[sid].kind) &&
      rt.objs[sid].kind != "TypedArray"
    if src_is_ta {
      let src_len = ta_view_len(rt, sid)
      if target_offset > len || src_len > len - target_offset {
        return Err(FThrow(error_obj(rt, "RangeError", "source is too long")))
      }
      if ta_content_is_big(rt.objs[sid].kind) != ta_content_is_big(kind) {
        return Err(
          FThrow(
            error_obj(rt, "TypeError", "source and target content types differ"),
          ),
        )
      }
      let _ = match ta_validate_typed_array(rt, sid, false) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      // Snapshot the source values before writing: the two views may share
      // a Data Block (SetTypedArrayFromTypedArray requires memmove order).
      let vals : Array[Value] = []
      let mut k = 0
      while k < src_len {
        vals.push(ta_elem_at(rt, sid, k))
        k = k + 1
      }
      let mut j = 0
      while j < vals.length() {
        let _ = match ta_set_target_elem(rt, tid, target_offset + j, vals[j]) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        j = j + 1
      }
      return Ok(VUndefined)
    }
    // 23.2.3.30 SetTypedArrayFromArrayLike: LengthOfArrayLike, then
    // ? Get(src, Pk) → ? Set(target, Pk, value, true) ONE element at a
    // time. Eager collection would lose "values are set until exception".
    // 22.2.3.23.1 step 15: `Let src be ? ToObject(array)`.
    // 7.1.18 (NOT 20.1.1.1 Object(value)): nullish throws TypeError.
    // ch20_to_object_value alone would box undefined/null into an empty
    // object, so guard first (same pattern as SWith in stmt_comp.mbt).
    if is_nullish(src_v) {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Cannot convert undefined or null to object",
          ),
        ),
      )
    }
    let src = ch20_to_object_value(rt, src_v)
    let lenv = match get_value_slot(rt, src, "length") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let mut src_len = match ta_to_int(rt, lenv) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if src_len < 0 {
      src_len = 0
    }
    if target_offset > len || src_len > len - target_offset {
      return Err(FThrow(error_obj(rt, "RangeError", "source is too long")))
    }
    let mut j = 0
    while j < src_len {
      let item = match get_value_slot(rt, src, j.to_string()) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      let cv = match ta_checked_convert(rt, kind, item) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      let _ = match ta_set_target_converted(rt, tid, target_offset + j, cv) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      j = j + 1
    }
    return Ok(VUndefined)
  }
  Err(FThrow(error_obj(rt, "TypeError", "unknown TypedArray method")))
}
