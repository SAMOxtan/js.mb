///|
/// 23.2.4.3 %TypedArray%.from / 23.2.4.4 %TypedArray%.of.
///
/// Both are generic factory methods: the receiver `C` is the constructor,
/// the result is produced by TypedArrayCreate(C) (IsConstructor →
/// Construct(C, «len») → ValidateTypedArray), and every element is written
/// with Set(A, Pk, value, true). This layer is the single implementation
/// shared by %TypedArray%.from/of and the eleven concrete constructors'
/// inherited copies.

///|
/// 23.2.4.2 TypedArrayCreate: one Construct, one validation exit.
fn ta_typed_array_create(
  rt : RT,
  ctor : Value,
  len : Int32,
) -> Result[Value, Flow] {
  if is_constructor_value(rt, ctor) == false {
    return Err(FThrow(error_obj(rt, "TypeError", "C is not a constructor")))
  }
  let a = match construct(rt, ctor, [VNum(len.to_double())]) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // 23.2.4.2 TypedArrayCreate step 3: when argumentsList is a List of
  // exactly one Number, a constructor that returns a SHORTER view is a
  // TypeError. Passing an empty args list here skipped the check entirely,
  // so a custom `from`/`of` ctor returning `new TA(1)` silently accepted a
  // 2-element source (custom-ctor-returns-smaller-instance-throws.js).
  ta_validate_created(rt, a, "", [VNum(len.to_double())], true)
}

///|
/// 7.4.1 GetIterator / 7.4.2 IteratorStepValue, specialised to the
/// from() source: an iterable takes priority over an array-like object.
/// The list is materialised before Construct, matching 23.2.4.3 steps 6-12.
fn ta_from_items(
  rt : RT,
  items_v : Value,
  mapfn : Value,
  this_arg : Value,
) -> Result[(Bool, Int32, Array[Value]), Flow] {
  // (prefetched?, arraylike length, prefetched list)
  let out : Array[Value] = []
  // 23.2.4.3 step 3 must precede step 4 (GetMethod(items, @@iterator)):
  // a non-callable mapfn throws before the source's @@iterator getter is
  // ever observed (mapfn-is-not-callable.js asserts getIterator === 0).
  let use_map = c23_is_callable(mapfn)
  if mapfn is VUndefined {
    let _ = ()
  } else if use_map == false {
    return Err(FThrow(error_obj(rt, "TypeError", "mapfn is not callable")))
  }
  let iter_key = to_property_key(VSymbol("Symbol.iterator"), rt)
  let iter_method = match get_value_slot(rt, items_v, iter_key) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let mut items : Array[Value] = []
  if c23_is_callable(iter_method) {
    // 23.2.4.3 step 8: IterableToList is allowed (and required) BEFORE
    // TypedArrayCreate; the resulting list is the step 12 source.
    // 23.2.4.3 step 8 uses the method obtained at step 4; calling
    // ch20_collect_iterable here re-ran GetMethod and observed a getter
    // TWICE. ch20_collect_iterable_generic's meth_hint is the exact
    // reuse channel (same one the Array fast path delegates to).
    items = match ch20_collect_iterable_generic(rt, items_v, iter_method) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok((true, items.length(), items))
  }
  // 23.2.4.3 step 6: ONLY LengthOfArrayLike(items) is read before
  // Construct(C, «len»). c23_to_list also read every element, which made
  // a custom ctor's "construct(1)" come AFTER "get source[0]"
  // (custom-ctor-returns-immutable-arraybuffer.js).
  let len_v = match get_value_slot(rt, items_v, "length") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let len_d = match to_number_checked(len_v, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let mut len = 0
  if is_nan(len_d) == false && len_d > 0.0 {
    if len_d > 2147483647.0 {
      len = 2147483647
    } else {
      len = len_d.to_int()
    }
  }
  return Ok((false, len, items))
  // 23.2.4.3 step 6: IterableToArrayLike returns the RAW list. The
  // mapper (step 12.c) belongs AFTER Construct(C, «len») (step 9) and
  // interleaved with Set (step 12.e); applying it here made a mapper
  // that detaches / resizes the result's buffer break
  // ta_validate_created before the result even existed
  // (from-*mapper-detaches-result / makes-result-out-of-bounds).
  // Unreachable (both branches returned above); kept only so the function
  // has a well-typed final expression.
  let _ = this_arg
  Ok((true, 0, out))
}

///|
/// 23.2.4.3 step 12.e: Set(targetObj, Pk, mappedValue, true) on an
/// integer-indexed exotic object. 10.4.5.9 IntegerIndexedElementSet
/// performs the ToNumber / ToBigInt conversion FIRST, then returns
/// unused (silently, no throw) when the view is out of bounds or the
/// index is no longer valid. ta_checked_convert already owns the
/// content-type checks and the conversion hooks.
fn ta_set_from_elem(
  rt : RT,
  aid : Int32,
  idx : Int32,
  v : Value,
) -> Result[Unit, Flow] {
  let kind = rt.objs[aid].kind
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
/// 23.2.2: %TypedArray% is a constructor function object (ES6 22.2.1.1
/// `%TypedArray%()` checks NewTarget then AllocateTypedArray), even though
/// constructing it directly throws "not directly constructable". Only
/// this receiver is exempted from the step-2 IsConstructor shortcut in
/// call_ta_from_of; `is_constructor_value` itself stays unchanged so
/// Reflect.construct and the not-a-constructor cluster are untouched.
fn ta_is_intrinsic_ctor(rt : RT, v : Value) -> Bool {
  match v {
    VFunc(fid) =>
      fid >= 0 &&
      fid < rt.funcs.length() &&
      rt.funcs[fid].native == "TypedArray"
    _ => false
  }
}

///|
/// 23.2.4.3 / 23.2.4.4 dispatch. `ctor` is the receiver of the static
/// method; `fallback_kind` is the intrinsic name when the receiver is the
/// %TypedArray% intrinsic itself (which has no [[Construct]]).
fn call_ta_from_of(
  rt : RT,
  ctor : Value,
  fallback_kind : String,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  // 23.2.2.1 / 23.2.2.2 step 2: C is `this`. A detached
  // `var from = TA.from; from([])` has a non-constructor `this` and MUST
  // throw TypeError BEFORE any argument coercion. The old fallback to
  // the global constructor of `fallback_kind` silently succeeded
  // (invoked-as-func.js).
  if is_constructor_value(rt, ctor) == false &&
    ta_is_intrinsic_ctor(rt, ctor) == false {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "TypedArray.from/of called on non-constructor",
        ),
      ),
    )
  }
  let mut vals : Array[Value] = []
  let mut prefetched = true
  let mut alen = 0
  if m == "of" {
    let mut i = 0
    while i < args.length() {
      vals.push(args[i])
      i = i + 1
    }
  } else {
    let (pf, n, list) = match
      ta_from_items(rt, arg(args, 0), arg(args, 1), arg(args, 2)) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    prefetched = pf
    alen = n
    vals = list
  }
  let n = if prefetched { vals.length() } else { alen }
  let c = ctor
  let a = match ta_typed_array_create(rt, c, n) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let aid = obj_id_of(a)
  // 23.2.4.3 step 12: Call(mapfn, thisArg, «kValue, 𝔽(k)») happens
  // AFTER Construct(C, «len») and immediately BEFORE
  // Set(targetObj, Pk, mappedValue, true). `of` has no mapper, so its
  // path is byte-for-byte equivalent to the old loop.
  let mapper = if m == "from" { arg(args, 1) } else { VUndefined }
  let mapper_this = if m == "from" { arg(args, 2) } else { VUndefined }
  let mut j = 0
  while j < n {
    // 23.2.4.3 step 12.b: Get(items, Pk) for an arraylike source happens
    // AFTER Construct(C, «len»), interleaved with mapfn / Set.
    let raw = if prefetched {
      vals[j]
    } else {
      match get_value_slot(rt, arg(args, 0), j.to_string()) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    }
    let v = if mapper is VUndefined {
      raw
    } else {
      match
        call_value(rt, mapper_this, mapper, [raw, VNum(j.to_double())]) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    }
    let _ = match ta_set_from_elem(rt, aid, j, v) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    j = j + 1
  }
  Ok(a)
}

///|
/// 23.2.5.1.3 InitializeTypedArrayFromList / 23.2.5.1.4 FromArrayLike /
/// 23.2.5.1.5 FromIterable: one channel for the object argument of a
/// TypedArray constructor. GetMethod(@@iterator) decides the source, and
/// every element is written through Set(O, Pk, value, true), so a Symbol /
/// mismatched content type or an abrupt valueOf / @@toPrimitive is an
/// observable completion rather than a silently coerced zero.
fn ta_from_object_arg(rt : RT, kind : String, v : Value) -> Result[Value, Flow] {
  let key = to_property_key(VSymbol("Symbol.iterator"), rt)
  let iter_method = match get_value_slot(rt, v, key) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let use_iter = c23_is_callable(iter_method)
  // 7.3.10 GetMethod: a non-undefined, non-callable @@iterator is a
  // TypeError before any length or element access.
  // 7.3.10 GetMethod: null/undefined mean "no method"; anything else
  // non-callable is a TypeError.
  if use_iter == false &&
    (iter_method is VUndefined) == false &&
    (iter_method is VNull) == false {
    return Err(FThrow(error_obj(rt, "TypeError", "@@iterator is not callable")))
  }
  if use_iter == false && c23_object_arg_len_too_large(rt, v) {
    return Err(
      FThrow(error_obj(rt, "RangeError", "Invalid typed array length")),
    )
  }
  let items = if use_iter {
    match ch20_collect_iterable(rt, v) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  } else {
    match c23_to_list(rt, v) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  }
  let zero = if ta_content_is_big(kind) { VBigInt("0") } else { VNum(0.0) }
  let zeros : Array[Value] = []
  let mut z = 0
  while z < items.length() {
    zeros.push(zero)
    z = z + 1
  }
  let view = ta_make(rt, kind, zeros)
  let tid = obj_id_of(view)
  let mut i = 0
  while i < items.length() {
    let _ = match ta_set_created_elem(rt, tid, i, items[i]) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    i = i + 1
  }
  Ok(view)
}
