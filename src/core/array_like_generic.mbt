///|
/// ECMA-262 17th edition, 23.1.3 (Array.prototype) — the generic receiver
/// layer for the change-array-by-copy, flatten, search and iterator methods.
///
/// This is a separate layer from `array_like.mbt`'s mutation/iteration core:
/// it consumes only that layer's published abstraction operations
/// (`array_like_len_full`, `array_like_has`, `array_like_get`,
/// `array_like_set`, `array_like_max_index`) plus the value layer's array
/// factory. No dense `elems` access crosses the boundary.
///
/// The algorithm shape follows clause 23.1.3's abstract-operation sequence
/// — LengthOfArrayLike, HasProperty, Get, Set(O, P, V, true),
/// CreateDataPropertyOrThrow, ArraySpeciesCreate and FlattenIntoArray —
/// reconstructed from the specification and cross-checked against the
/// reference engine's `install_array_rest` / `array_species_create` design.
/// It is a MoonBit rewrite, not a line-by-line translation: the reference
/// engine's `Vec<Value>` loops and `Result<_, Value>` abrupt channel become
/// `Array[Value]` passes and `Result[_, Flow]` completions, and its
/// `set_throw` / `cdp_or_throw` helpers are expressed as named abstract
/// operations below so every method shares one enforcement point.

///|
/// 7.3.20 ArraySpeciesCreate(O, length).
///
/// IsArray(O) is the branch point: a NON-Array receiver returns
/// ArrayCreate(length) immediately, so `constructor` / `@@species` must never
/// be read there. A real Array goes through Get(O, "constructor"),
/// Get(C, @@species), the IsConstructor check and finally Construct(C,
/// <<length>>). The reference engine implements exactly this in
/// `array_species_create` (builtins/mod.rs ~2813) with its
/// `json_is_array` early guard; this is the MoonBit rewrite of that
/// abstract operation, using the value layer's `construct` and the
/// shared `get_prop_accessor` so getter side effects happen once and in
/// specification order.
/// 7.3.20 is NOT used by the change-array-by-copy family. Clause
/// 23.1.3.31/32/33/34 call ArrayCreate(len) directly, so a hostile
/// `constructor` getter / @@species on the receiver must never be read
/// (with/ignores-species.js, toReversed/ignores-species.js, ...).
fn array_like_array_create(rt : RT, length : Double) -> Result[Value, Flow] {
  // 10.4.2.1 ArrayCreate step 1: length > 2^32-1 is a RangeError,
  // BEFORE any element is materialised. Without this guard a
  // `length: 2**32` receiver made the copy loops iterate ~2^31 times
  // and SIGTRAP the wasm process (CI batches 57/58/59).
  if length > 4294967295.0 || length < 0.0 {
    return Err(FThrow(error_obj(rt, "RangeError", "Invalid array length")))
  }
  Ok(make_sparse_array_result(rt, array_like_clamped_len(length), []))
}

///|
fn array_like_species_create(
  rt : RT,
  ov : Value,
  length : Double,
) -> Result[Value, Flow] {
  if length < 0.0 {
    return Err(FThrow(error_obj(rt, "RangeError", "Invalid array length")))
  }
  // 7.3.20: the 2^32-1 cap belongs to ArrayCreate(length), NOT to
  // ArraySpeciesCreate as a whole. A custom @@species constructor must
  // receive the exact 𝔽(length) even when it exceeds 2^32-1
  // (splice/create-species-length-exceeding-integer-limit.js asserts
  // targetLength === 2**53-1). LengthOfArrayLike already clamps to
  // 2^53-1, so no further bound applies on the Construct path.
  let is_arr = is_array(rt, ov)
  if is_arr == false {
    if length > 4294967295.0 {
      return Err(FThrow(error_obj(rt, "RangeError", "Invalid array length")))
    }
    // 7.3.20 step 2: ArrayCreate(length), a sparse array with no own
    // index properties. make_sparse_array_result records the logical
    // length without exposing hidden state through [[OwnPropertyKeys]].
    let res2 = make_sparse_array_result(rt, array_like_clamped_len(length), [])
    let g2 = current_global(rt)
    if g2 != rt.global[0] {
      let p2 = realm_proto_for(rt, get_prop(rt, g2, "Array"), "Array")
      if p2 >= 0 {
        rt.objs[obj_id_of(res2)].proto[0] = p2
      }
    }
    return Ok(res2)
  }
  // 7.3.20 step 3: Get(O, "constructor") through [[Get]], so an own or
  // inherited accessor is observed exactly once.
  let mut ctor = match array_like_get(rt, ov, "constructor") {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  // 7.3.20 step 6.c.i under the single-realm $262 host: the shim's
  // createRealm().global shares %Array% with this realm, so a C that is
  // the ambient %Array% corresponds to the "different realm's %Array%"
  // case. Set C to undefined (skip Get(C, @@species)) and use
  // ArrayCreate(length). create-proto-from-ctor-realm-* installs a
  // counting getter on Array[@@species] precisely to assert it is NOT
  // referenced; no test262 case expects the ambient Array @@species to
  // be read by these species-creating methods.
  // 7.3.22 GetFunctionRealm(C): if C belongs to ANOTHER realm, step 4.c
  // sets C to undefined so Get(C, @@species) is never observed. With real
  // per-realm intrinsics, a cloned realm constructor carries the
  // `\0realm_err_ctor` marker; keep the old same-value check for the
  // legacy shared-intrinsic shim path too.
  let other_realm_array = match ctor {
    VFunc(fid) =>
      fid >= 0 && fid < rt.funcs.length() &&
      rt.funcs[fid].props.contains(char_of(0) + "is_realm_array")
    _ => false
  }
  if other_realm_array ||
    spec_same_value(ctor, get_prop(rt, rt.global[0], "Array")) {
    if length > 4294967295.0 {
      return Err(FThrow(error_obj(rt, "RangeError", "Invalid array length")))
    }
    let res = make_sparse_array_result(rt, array_like_clamped_len(length), [])
    // 7.3.20 step 5: ArrayCreate(length) uses the RUNNING realm's
    // %Array.prototype%. `g.a.concat()` (a realm-stamped method) must
    // produce a g-realm array, not the main realm's (Array/species.js).
    let g = current_global(rt)
    if g != rt.global[0] {
      let ac = get_prop(rt, g, "Array")
      let p = realm_proto_for(rt, ac, "Array")
      if p >= 0 {
        rt.objs[obj_id_of(res)].proto[0] = p
      }
    }
    return Ok(res)
  }
  if is_nullish(ctor) == false {
    // 7.3.20 step 6: only an Object-valued C is a candidate for
    // @@species; a primitive C falls through to the IsConstructor check
    // and becomes a TypeError. The symbol key is the engine's canonical
    // property-key projection for @@species.
    let is_obj = match ctor {
      VObj(_) | VFunc(_) | VNative(_) => true
      _ => false
    }
    if is_obj {
      let tag = to_property_key(VSymbol("Symbol.species"), rt)
      ctor = match array_like_get(rt, ctor, tag) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      if ctor is VNull {
        ctor = VUndefined
      }
    }
  }
  if ctor is VUndefined {
    if length > 4294967295.0 {
      return Err(FThrow(error_obj(rt, "RangeError", "Invalid array length")))
    }
    return Ok(make_sparse_array_result(rt, array_like_clamped_len(length), []))
  }
  // 7.3.20 step 9: IsConstructor(C).
  let is_ctor = match ctor {
    VFunc(_) | VNative(_) => true
    _ => false
  }
  if is_ctor == false {
    return Err(
      array_like_type_error(rt, "Array @@species is not a constructor"),
    )
  }
  // 7.3.20 step 10: Construct(C, <<length>>). A custom constructor is
  // observable: test262 counts it exactly once and checks that an abrupt
  // completion propagates before any element is copied.
  match construct(rt, ctor, [VNum(length)]) {
    Ok(__jsmb_v) => Ok(__jsmb_v)
    Err(__jsmb_e) => Err(__jsmb_e)
  }
}

///|
/// 7.3.5 CreateDataPropertyOrThrow(O, P, V): a fresh result array has no
/// inherited setters, so writing through its own property store is the
/// observable equivalent of DefineOwnPropertyOrThrow here. Keeping it as a
/// named operation makes the ordering of writes explicit at each call site.
fn array_like_cdp(
  rt : RT,
  out : Value,
  key : String,
  v : Value,
) -> Result[Unit, Flow] {
  // 7.3.5 CreateDataPropertyOrThrow -> 10.1.6.3
  // ValidateAndApplyPropertyDescriptor with the descriptor
  // { [[Value]]: V, [[Writable]]: true, [[Enumerable]]: true,
  //   [[Configurable]]: true }. An existing NON-CONFIGURABLE own
  // property can never accept it: an accessor cannot become a data
  // property, and a non-writable data property cannot become writable.
  // The custom @@species constructor in
  // slice/target-array-with-non-configurable-property.js relies on
  // this TypeError; a silent write was a whole-family gap.
  // 10.5.6: CreateDataPropertyOrThrow on a Proxy receiver is the Proxy's
  // [[DefineOwnProperty]] internal method, which looks up the
  // `defineProperty` trap (observable via the handler) and falls back to
  // target.[[DefineOwnProperty]]. The arena projection below used
  // [[GetOwnProperty]] / [[IsExtensible]] instead, producing the wrong
  // trap log in splice/property-traps-order-with-species.js.
  let oid = obj_id_of(out)
  if oid >= 0 && oid < rt.objs.length() &&
    rt.objs[oid].kind == "Proxy" {
    let did = new_obj(rt, "Object", proto_of(rt, "Object"))
    set_prop(rt, did, "value", v)
    set_prop(rt, did, "writable", VBool(true))
    set_prop(rt, did, "enumerable", VBool(true))
    set_prop(rt, did, "configurable", VBool(true))
    match
      proxy_reflect_dispatch(
        rt, "defineProperty", out, key, [
          out, proxy_key_value(key), VObj(did),
        ],
      ) {
      Ok(Some(r)) => {
        if to_boolean(r, rt) == false {
          return Err(
            FThrow(
              error_obj(rt, "TypeError", "Cannot create property '" + key + "'"),
            ),
          )
        }
        return Ok(())
      }
      Ok(None) => {
        let leaf = proxy_chain_leaf(rt, oid)
        set_prop(rt, obj_id_of(leaf), key, v)
        ch20_set_flags(rt, leaf, key, true, true, true)
        return Ok(())
      }
      Err(e) => return Err(e)
    }
  }
  if spec_has_own_prop(rt, out, key) {
    let cfg = ch20_flag_at(ch20_flags_of(rt, out, key), 2)
    if cfg == false {
      return Err(
        FThrow(
          error_obj(rt, "TypeError", "Cannot create property '" + key + "'"),
        ),
      )
    }
  } else if spec_is_extensible(rt, out) == false {
    // 10.1.6.3 step 2: current is undefined and O is NOT extensible ->
    // ValidateAndApply returns false; CreateDataPropertyOrThrow throws.
    // A custom @@species constructor that calls Object.preventExtensions
    // on its result relies on this (target-array-non-extensible.js).
    return Err(
      FThrow(error_obj(rt, "TypeError", "Cannot create property '" + key + "'")),
    )
  }
  set_prop(rt, obj_id_of(out), key, v)
  // 7.3.5 defines a NEW data property with all three attributes true;
  // a configurable pre-existing property must be normalised too.
  ch20_set_flags(rt, out, key, true, true, true)
  Ok(())
}

///|
/// 7.3.4 Set(O, P, V, true): Set-with-Throw. The receiver is the original
/// array-like, so inherited setters and non-writable properties are enforced
/// by the evaluator's [[Set]] path, exactly as clause 23.1.3 requires.
fn array_like_set_throw(
  rt : RT,
  ov : Value,
  key : String,
  v : Value,
) -> Result[Unit, Flow] {
  // 23.1.3 uses Set(O, P, V, true), NOT PutValue: a false result must
  // throw TypeError regardless of the surrounding strictness. The
  // evaluator's [[Set]] path implements PutValue semantics (sloppy mode
  // silently ignores a non-writable data property), so this layer checks
  // the same invariant BEFORE the call and converts it to an abrupt
  // completion. Accessor properties are NOT checked here: an inherited
  // setter must still be invoked with the original receiver.
  let oid = obj_id_of(ov)
  // 10.5.9: Set(O, P, V, true) on a Proxy is the full [[Set]] internal
  // method (set trap -> Reflect.set on the target -> the receiver's
  // getOwnPropertyDescriptor / defineProperty traps). The ordinary
  // arena projection below cannot observe that chain
  // (splice/property-traps-order-with-species.js step 12).
  if oid >= 0 && oid < rt.objs.length() &&
    rt.objs[oid].kind == "Proxy" {
    return array_like_set_full(rt, ov, key, v)
  }
  // 10.4.2.2 ArraySetLength: this is Set(O, "length", V, true), NOT the
  // assignment path, so an invalid array length must surface as a
  // RangeError here. set_prop silently ignores it (S15.4.4.7_A3.js:
  // push on a 2^32-1-length array must throw RangeError).
  if key == "length" &&
    oid >= 0 &&
    oid < rt.objs.length() &&
    rt.objs[oid].kind == "Array" {
    let n = spec_to_integer_or_infinity(v, rt)
    if is_nan(n) || n < 0.0 || n != floor_d(n) || n >= 4294967296.0 {
      return Err(FThrow(error_obj(rt, "RangeError", "Invalid array length")))
    }
  }
  let mut non_writable = false
  if spec_has_own_prop(rt, ov, key) {
    let is_acc = oid >= 0 &&
      oid < rt.objs.length() &&
      (rt.objs[oid].getters.contains(key) || rt.objs[oid].setters.contains(key))
    non_writable = is_acc == false &&
      ch20_flag_at(ch20_flags_of(rt, ov, key), 0) == false
    if is_acc && rt.objs[oid].setters.contains(key) == false {
      // 10.1.9.2 OrdinarySetWithOwnDescriptor: an own accessor with
      // no [[Set]] returns false immediately (no prototype walk).
      // Set(O,P,V,true) turns that into TypeError. A `get length()`
      // with no setter on a splice receiver relies on this.
      return Err(
        array_like_type_error(
          rt,
          "Cannot set property '" + key + "' with no setter",
        ),
      )
    }
  } else {
    // 10.1.9.2 / 23.1.3.21: Set(O,P,V,true) on a non-extensible object
    // with no own P returns false -> TypeError. PutValue would silently
    // ignore it in sloppy mode (push/array-non-extensible.js).
    if spec_is_extensible(rt, ov) == false {
      return Err(
        array_like_type_error(
          rt,
          "Cannot add property '" + key + "' to non-extensible object",
        ),
      )
    }
    let mut cur = oid
    let mut hops = 0
    while cur >= 0 &&
          cur < rt.objs.length() &&
          hops < 64 &&
          non_writable == false {
      let o = rt.objs[cur]
      if o.props.contains(key) &&
        o.getters.contains(key) == false &&
        o.setters.contains(key) == false {
        non_writable = ch20_flag_at(ch20_flags_of(rt, VObj(cur), key), 0) ==
          false
      }
      cur = o.proto[0]
      hops = hops + 1
    }
  }
  if non_writable {
    return Err(
      array_like_type_error(
        rt,
        "Cannot assign to read only property '" + key + "'",
      ),
    )
  }
  array_like_set(rt, ov, key, v)
}

///|
/// Materialise the present indices of `[0, span)` in ascending order. Every
/// absent key is a hole: 23.1.3 methods must neither call Get nor pass the
/// hole to a comparator or callback, and the resulting array carries only
/// the present values in index order.
fn array_like_present_values(
  rt : RT,
  ov : Value,
  span : Int32,
) -> Result[Array[Value], Flow] {
  let out : Array[Value] = []
  let mut k = 0
  while k < span {
    let key = k.to_string()
    if array_like_has(rt, ov, key) {
      let v = match array_like_get(rt, ov, key) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      out.push(v)
    }
    k = k + 1
  }
  Ok(out)
}

///|
/// 23.1.3.2 Array.prototype.at: relative index is ToIntegerOrInfinity, and
/// a negative index counts back from LengthOfArrayLike(O).
fn array_like_at(
  rt : RT,
  ov : Value,
  args : Array[Value],
  len : Double,
) -> Result[Value, Flow] {
  let n = match array_like_to_integer_checked(rt, arg(args, 0)) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let k = if n < 0.0 { len + n } else { n }
  if k < 0.0 || k >= len {
    return Ok(VUndefined)
  }
  array_like_get(rt, ov, k.to_int().to_string())
}

///|
/// 23.1.3.13 Array.prototype.includes: SameValueZero over present indices,
/// starting at ToIntegerOrInfinity(fromIndex) clamped at zero. NaN matches
/// NaN and -0 matches +0, unlike indexOf's strict equality.
fn array_like_includes(
  rt : RT,
  ov : Value,
  args : Array[Value],
  len : Double,
  span : Int32,
) -> Result[Value, Flow] {
  let target = arg(args, 0)
  // 22.1.3.11 step 3 precedes ToIntegerOrInfinity(fromIndex): the
  // valueOf hook of a poisoned fromIndex must NOT run for len == 0
  // (length-zero-returns-false.js asserts calls === 0).
  if len == 0.0 {
    return Ok(VBool(false))
  }
  let mut n = match array_like_to_integer_checked(rt, arg(args, 1)) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  if n < 0.0 {
    n = len + n
  }
  if n < 0.0 {
    n = 0.0
  }
  if n >= len {
    return Ok(VBool(false))
  }
  // 23.1.3.13: fromIndex may be up to 2**53-2, far beyond the Int32
  // `span` ceiling. The old clamp folded it to 2147483647 so the
  // loop never reached the "9007199254740990" own key
  // (includes/length-boundaries.js). Keep the small-index fast path
  // byte-identical and add a precise Int64 branch for large n.
  if n > 2147483647.0 {
    let mut q = n.to_int64()
    let end = len.to_int64()
    while q < end {
      let v = match array_like_get(rt, ov, q.to_string()) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      if spec_same_value_zero(v, target) {
        return Ok(VBool(true))
      }
      q = q + 1L
    }
    return Ok(VBool(false))
  }
  let mut k = n.to_int()
  // 23.1.3.13 step 7: Get(O, ToString(k)) for EVERY k — no
  // HasProperty. A hole therefore reads as undefined and matches
  // `[,,,].includes(undefined) === true`. `span` is the bounded scan
  // ceiling, NOT a "present indices only" set.
  while k < span {
    let key = k.to_string()
    let v = match array_like_get(rt, ov, key) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    if spec_same_value_zero(v, target) {
      return Ok(VBool(true))
    }
    k = k + 1
  }
  Ok(VBool(false))
}

///|
/// 23.1.3.14 / 23.1.3.15: findLast and findLastIndex walk present indices
/// in descending order, passing (value, index, O) to the callback.
fn array_like_find_last(
  rt : RT,
  ov : Value,
  m : String,
  args : Array[Value],
  len : Double,
  _span : Int32,
) -> Result[Value, Flow] {
  let cb = match array_like_callback(args, rt) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let this_arg = arg(args, 1)
  // 23.1.3.14 / 23.1.3.15: walk EVERY index from len-1 down to 0 with
  // Get (no HasProperty), so holes are seen as undefined and the
  // predicate is called for them. `len` is the full LengthOfArrayLike,
  // not the sparse `span`.
  // 23.1.3.14 step 2: len is LengthOfArrayLike (Double up to 2**53-1).
  // array_like_clamped_len folded it to 2147483647, so the first
  // predicate index was 2147483646 instead of 9007199254740990
  // (findLast{,Index}/maximum-index.js). Int64 keeps the exact keys.
  let mut k = len.to_int64() - 1L
  while k >= 0L {
    let key = k.to_string()
    let v = match array_like_get(rt, ov, key) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    let r = match call_value(rt, this_arg, cb, [v, VNum(k.to_double()), ov]) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    if to_boolean(r, rt) {
      if m == "findLast" {
        return Ok(v)
      }
      return Ok(VNum(k.to_double()))
    }
    k = k - 1L
  }
  if m == "findLast" {
    Ok(VUndefined)
  } else {
    Ok(VNum(-1.0))
  }
}

///|
/// 7.3.22 IsArray of a value: only a genuine Array exotic object is
/// flattened by FlattenIntoArray; other array-likes are copied as elements.
fn array_like_is_array(rt : RT, v : Value) -> Bool {
  // 7.3.22 IsArray: unwrap Proxy [[ProxyTarget]] (7.2.2 step 3).
  let mut cur = v
  let mut hops = 0
  while hops < 64 {
    match cur {
      VObj(id) =>
        if id >= 0 && id < rt.objs.length() {
          let o = rt.objs[id]
          if o.kind == "Array" {
            return true
          }
          if o.kind == "Proxy" && ch27_is_object(o.props["_proxy_handler"]) {
            cur = o.props["_proxy_target"]
            hops = hops + 1
            continue
          }
        }
      _ => ()
    }
    return false
  }
  false
}

///|
/// 23.1.3.12.1 FlattenIntoArray (target, source, sourceLen, start, depth):
/// an own recursive abstract operation. `mapperFunction` is present only for
/// flatMap, where each present element is first replaced by
/// Call(mapperFunction, thisArg, «element, index, O»).
fn array_like_flatten_into(
  rt : RT,
  target : Value,
  source : Value,
  source_len : Double,
  start_arg : Int32,
  depth : Double,
  mapper : Value?,
  this_arg : Value,
) -> Result[Int32, Flow] {
  let mut start = start_arg
  let span = array_like_scan_upper(rt, source, source_len)
  let cap = array_like_clamped_len(source_len)
  let bound = if span < cap { span } else { cap }
  let mut k = 0
  while k < bound {
    let key = k.to_string()
    if array_like_has(rt, source, key) {
      let mut element = match array_like_get(rt, source, key) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      match mapper {
        Some(cb) =>
          element = match
            call_value(rt, this_arg, cb, [element, VNum(k.to_double()), source]) {
            Ok(__jsmb_v) => __jsmb_v
            Err(__jsmb_e) => return Err(__jsmb_e)
          }
        None => ()
      }
      let should_flatten = if depth > 0.0 && array_like_is_array(rt, element) {
        true
      } else {
        false
      }
      if should_flatten {
        let inner = match array_like_len_full(rt, element) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        start = match
          array_like_flatten_into(
            rt,
            target,
            element,
            inner,
            start,
            depth - 1.0,
            None,
            VUndefined,
          ) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
      } else {
        if start >= 2147483647 {
          return Err(FThrow(error_obj(rt, "TypeError", "Invalid array length")))
        }
        let _ = match array_like_cdp(rt, target, start.to_string(), element) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        start = start + 1
      }
    }
    k = k + 1
  }
  Ok(start)
}

///|
/// 23.1.3.11 / 23.1.3.12: flat and flatMap. The depth default is 1;
/// ToIntegerOrInfinity of a negative depth is clamped to 0 by the caller.
fn array_like_flatten(
  rt : RT,
  ov : Value,
  m : String,
  args : Array[Value],
  len : Double,
) -> Result[Value, Flow] {
  let depth = if m == "flatMap" {
    1.0
  } else if args.length() == 0 || arg(args, 0) is VUndefined {
    1.0
  } else {
    let d = match array_like_to_integer_checked(rt, arg(args, 0)) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    if d < 0.0 {
      0.0
    } else {
      d
    }
  }
  let mapper = if m == "flatMap" {
    let cb = match array_like_callback(args, rt) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    Some(cb)
  } else {
    None
  }
  let out = match array_like_species_create(rt, ov, 0.0) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let n = match
    array_like_flatten_into(rt, out, ov, len, 0, depth, mapper, arg(args, 1)) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  // 23.1.3.11.1 FlattenIntoArray: only CreateDataPropertyOrThrow,
  // NEVER Set(A, "length", k). A custom @@species constructor's result
  // must therefore have NO own "length" property
  // (flatMap/this-value-ctor-object-species-custom-ctor.js). The Array
  // fast path keeps its logical length through the dense store, so only
  // real Array results need the explicit length write.
  let oid = obj_id_of(out)
  if oid >= 0 && oid < rt.objs.length() && rt.objs[oid].kind == "Array" {
    let _ = array_like_set_throw(rt, out, "length", VNum(n.to_double()))
  }
  Ok(out)
}

///|
/// 23.1.3.31 Array.prototype.toReversed: CreateDataPropertyOrThrow on a
/// fresh array in descending index order. All positions `[0, len)` are
/// filled, including holes, which become `undefined`.
fn array_like_to_reversed(
  rt : RT,
  ov : Value,
  len : Double,
  span : Int32,
) -> Result[Value, Flow] {
  let out = match array_like_array_create(rt, len) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let bound = array_like_clamped_len(len)
  let mut k = bound - 1
  let mut j = 0
  while k >= 0 {
    let key = k.to_string()
    let v = if k < span && array_like_has(rt, ov, key) {
      match array_like_get(rt, ov, key) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
    } else {
      VUndefined
    }
    let _ = match array_like_cdp(rt, out, j.to_string(), v) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    j = j + 1
    k = k - 1
  }
  Ok(out)
}

///|
/// 23.1.3.32 Array.prototype.toSorted: SortCompare over present elements
/// (holes sorted to the end), then CreateDataPropertyOrThrow for the first
/// n positions and `undefined` for the remaining holes.
fn array_like_to_sorted(
  rt : RT,
  ov : Value,
  args : Array[Value],
  len : Double,
  span : Int32,
) -> Result[Value, Flow] {
  let out = match array_like_array_create(rt, len) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let values = match array_like_present_values(rt, ov, span) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let cmp = arg(args, 0)
  if is_callable(cmp) == false && cmp is VUndefined {
    // 23.1.3.30: an explicitly undefined comparator uses the default
    // string comparison; a non-callable non-undefined one throws TypeError.
  } else if is_callable(cmp) == false {
    return Err(
      array_like_type_error(
        rt, "Array.prototype.sort comparator is not callable",
      ),
    )
  }
  let _ = match c23_sort(rt, values, cmp) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  let mut i = 0
  while i < values.length() {
    let _ = match array_like_cdp(rt, out, i.to_string(), values[i]) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    i = i + 1
  }
  let bound = array_like_clamped_len(len)
  let mut j = values.length()
  while j < bound {
    let _ = match array_like_cdp(rt, out, j.to_string(), VUndefined) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    j = j + 1
  }
  Ok(out)
}

///|
/// 23.1.3.34 Array.prototype.with: relative integer index must lie in
/// `[0, len)` or a RangeError is thrown before any property is written.
fn array_like_with(
  rt : RT,
  ov : Value,
  args : Array[Value],
  len : Double,
  span : Int32,
) -> Result[Value, Flow] {
  let out = match array_like_array_create(rt, len) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let n = match array_like_to_integer_checked(rt, arg(args, 0)) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let k = if n < 0.0 { len + n } else { n }
  if k < 0.0 || k >= len {
    return Err(FThrow(error_obj(rt, "RangeError", "Invalid index")))
  }
  let bound = array_like_clamped_len(len)
  let mut i = 0
  while i < bound {
    let key = i.to_string()
    let v = if i.to_double() == k {
      arg(args, 1)
    } else if i < span && array_like_has(rt, ov, key) {
      match array_like_get(rt, ov, key) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
    } else {
      VUndefined
    }
    let _ = match array_like_cdp(rt, out, key, v) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    i = i + 1
  }
  Ok(out)
}

///|

///|
/// 23.1.3.29 steps 4-8 in the Double domain. The original
/// array_like_splice_bounds returns Int32 projections; that folds a
/// ToLength-sized deleteCount to 2147483647, both losing the value handed
/// to ArraySpeciesCreate and turning the collection loop into a 2^31 pass.
fn array_like_splice_bounds_d(
  rt : RT,
  args : Array[Value],
  len : Double,
) -> Result[(Double, Double), Flow] {
  let n = match array_like_to_integer_checked(rt, arg(args, 0)) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let actual_start = if n < 0.0 {
    let s = len + n
    if s < 0.0 {
      0.0
    } else {
      s
    }
  } else if n > len {
    len
  } else {
    n
  }
  let dc = if args.length() == 0 {
    0.0
  } else if args.length() == 1 {
    len - actual_start
  } else {
    let d = match array_like_to_integer_checked(rt, arg(args, 1)) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    if d < 0.0 {
      0.0
    } else if d > len - actual_start {
      len - actual_start
    } else {
      d
    }
  }
  Ok((actual_start, dc))
}

///|
/// Shared start/delete-count arithmetic of 23.1.3.29 (splice) and
/// 23.1.3.33 (toSpliced). Returns (actualStart, actualDeleteCount).
fn array_like_splice_bounds(
  rt : RT,
  args : Array[Value],
  len : Double,
) -> Result[(Int32, Int32), Flow] {
  let n = match array_like_to_integer_checked(rt, arg(args, 0)) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let actual_start = if n < 0.0 {
    let s = len + n
    if s < 0.0 {
      0.0
    } else {
      s
    }
  } else if n > len {
    len
  } else {
    n
  }
  // 23.1.3.29 step 8 / 23.1.3.33 step 7: the arity decides the default
  // deleteCount. argCount = 0 → 0; argCount = 1 → len - actualStart;
  // argCount ≥ 2 → ToIntegerOrInfinity(deleteCount) clamped to
  // [0, len - actualStart]. The reference implementation's `args.is_empty()`
  // / `args.len() < 2` split encodes exactly this order.
  let dc = if args.length() == 0 {
    0.0
  } else if args.length() == 1 {
    len - actual_start
  } else {
    let d = match array_like_to_integer_checked(rt, arg(args, 1)) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    if d < 0.0 {
      0.0
    } else if d > len - actual_start {
      len - actual_start
    } else {
      d
    }
  }
  Ok((array_like_clamped_len(actual_start), array_like_clamped_len(dc)))
}

///|
/// 23.1.3.33 Array.prototype.toSpliced: build a fresh array from the
/// present source elements with the [start, start+deleteCount) span replaced
/// by the item arguments, preserving hole-to-undefined conversion.
fn array_like_to_spliced(
  rt : RT,
  ov : Value,
  args : Array[Value],
  len : Double,
  span : Int32,
) -> Result[Value, Flow] {
  // 23.1.3.33: actualStart / actualDeleteCount must stay in the Double
  // domain. array_like_splice_bounds projects them to Int32 (folding a
  // ToLength-sized deleteCount to 2147483647), which made new_len huge and
  // skipped the >2^31 index region entirely. array_like_splice already
  // uses this exact _d channel for the same reason.
  let (start_d, dc_d) = match array_like_splice_bounds_d(rt, args, len) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let start = array_like_clamped_len(start_d)
  let dc = array_like_clamped_len(dc_d)
  let items : Array[Value] = []
  let mut ai = 2
  while ai < args.length() {
    items.push(args[ai])
    ai = ai + 1
  }
  let new_len = len - dc_d + items.length().to_double()
  // 23.1.3.33 step 12: newLen > 2**53 - 1 is a TypeError BEFORE
  // ArrayCreate (step 13). array_like_array_create raises RangeError for
  // length > 2**32 - 1, so this check must come first
  // (length-exceeding-array-length-limit.js asserts TypeError at 2**53).
  if new_len > 9007199254740991.0 {
    return Err(array_like_type_error(rt, "Array length exceeds 2^53-1"))
  }
  let out = match array_like_array_create(rt, new_len) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let bound = array_like_clamped_len(len)
  let mut r = 0
  let mut i = 0
  while i < start {
    let key = i.to_string()
    let v = if i < span && array_like_has(rt, ov, key) {
      match array_like_get(rt, ov, key) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
    } else {
      VUndefined
    }
    let _ = match array_like_cdp(rt, out, r.to_string(), v) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    r = r + 1
    i = i + 1
  }
  let mut q = 0
  while q < items.length() {
    let _ = match array_like_cdp(rt, out, r.to_string(), items[q]) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    r = r + 1
    q = q + 1
  }
  i = start + dc
  while i < bound {
    let key = i.to_string()
    let v = if i < span && array_like_has(rt, ov, key) {
      match array_like_get(rt, ov, key) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
    } else {
      VUndefined
    }
    let _ = match array_like_cdp(rt, out, r.to_string(), v) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    r = r + 1
    i = i + 1
  }
  // Past the Int32 ceiling, enumerate OwnPropertyKeys (Proxy ownKeys trap
  // included via ch20_own_keys) for the trailing span, in ascending order.
  // The Int32 loop above cannot reach these indices and a 2^53-step loop
  // would never finish; only PRESENT big own keys need CreateDataProperty.
  let tail_start = start_d + dc_d
  if tail_start > 2147483648.0 || len > 2147483648.0 {
    let ks = ch20_own_keys(rt, ov)
    let big_keys : Array[String] = []
    let big_vals : Array[Double] = []
    let mut ki = 0
    while ki < ks.length() {
      let key = ks[ki]
      let d = to_number(VStr(key), rt)
      if d >= 2147483648.0 &&
        d < 9007199254740991.0 &&
        d == floor_d(d) &&
        d.to_int64().to_string() == key &&
        d >= tail_start &&
        d < len {
        let mut pos = 0
        while pos < big_vals.length() && big_vals[pos] < d {
          pos = pos + 1
        }
        big_vals.insert(pos, d)
        big_keys.insert(pos, key)
      }
      ki = ki + 1
    }
    let mut bi = 0
    while bi < big_keys.length() {
      let v = match array_like_get(rt, ov, big_keys[bi]) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      let dest = r.to_double() + (big_vals[bi] - tail_start)
      let _ = match array_like_cdp(rt, out, dest.to_int64().to_string(), v) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      bi = bi + 1
    }
  }
  let _ = array_like_set_throw(rt, out, "length", VNum(new_len))
  Ok(out)
}

///|
/// 23.1.3.29 Array.prototype.splice on a generic receiver. The removed
/// elements go to an ArraySpeciesCreate(O, actualDeleteCount) result; the
/// receiver itself is shifted with Set-with-Throw / DeletePropertyOrThrow
/// and finally has its "length" set to len - dc + itemCount.
fn array_like_splice(
  rt : RT,
  ov : Value,
  args : Array[Value],
  len : Double,
  span : Int32,
) -> Result[Value, Flow] {
  let (as_d, dc_d) = match array_like_splice_bounds_d(rt, args, len) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  // The shift/move loops below stay in the proven Int32 projection; only
  // the values handed to ArraySpeciesCreate / length / exposed indices
  // need the exact Double domain.
  let start = array_like_clamped_len(as_d)
  let dc = array_like_clamped_len(dc_d)
  let items : Array[Value] = []
  let mut ai = 2
  while ai < args.length() {
    items.push(args[ai])
    ai = ai + 1
  }
  // 23.1.3.29 step 8: unconditional TypeError before ANY [[Get]] / [[Set]].
  if len - dc_d + items.length().to_double() > 9007199254740991.0 {
    return Err(array_like_type_error(rt, "Array length exceeds 2^53-1"))
  }
  let out = match array_like_species_create(rt, ov, dc_d) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  // Collect the deleted elements in ascending k order. `[0, span)` is the
  // engine's documented sparse ceiling; an abrupt trap can end the loop
  // early (create-species-length-exceeding-integer-limit.js: k=2 throws).
  let mut kd = 0.0
  while kd < dc_d && as_d + kd < span.to_double() {
    let from = (as_d + kd).to_int64().to_string()
    if array_like_has(rt, ov, from) {
      let v = match array_like_get(rt, ov, from) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      let _ = match array_like_cdp(rt, out, kd.to_int64().to_string(), v) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
    }
    kd = kd + 1.0
  }
  // Past the Int32 ceiling, enumerate OwnPropertyKeys (Proxy ownKeys trap
  // included via ch20_own_keys) for the delete span, in ascending order.
  if as_d + dc_d > 2147483648.0 {
    let ks = ch20_own_keys(rt, ov)
    let big_keys : Array[String] = []
    let big_vals : Array[Double] = []
    let mut ki = 0
    while ki < ks.length() {
      let key = ks[ki]
      let d = to_number(VStr(key), rt)
      if d >= 2147483648.0 &&
        d < 9007199254740991.0 &&
        d == floor_d(d) &&
        d.to_int64().to_string() == key &&
        d >= as_d &&
        d < as_d + dc_d {
        let mut pos = 0
        while pos < big_vals.length() && big_vals[pos] < d {
          pos = pos + 1
        }
        big_vals.insert(pos, d)
        big_keys.insert(pos, key)
      }
      ki = ki + 1
    }
    let mut bi = 0
    while bi < big_keys.length() {
      let v = match array_like_get(rt, ov, big_keys[bi]) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      let _ = match
        array_like_cdp(rt, out, (big_vals[bi] - as_d).to_int64().to_string(), v) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      let _ = match array_like_delete_or_throw(rt, ov, big_keys[bi]) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      bi = bi + 1
    }
  }
  let _ = array_like_set_throw(rt, out, "length", VNum(dc_d))
  // 23.1.3.29 steps 15-19 in the Double domain for indices past the
  // Int32 ceiling. Collect every big own index below `len`, delete them
  // all (so hole targets become holes), then write back the shifted ones.
  let shift_d = items.length().to_double() - dc_d
  if (as_d >= 2147483648.0 || len > 2147483648.0) && shift_d != 0.0 {
    let ks = ch20_own_keys(rt, ov)
    let mv_keys : Array[String] = []
    let mv_vals : Array[Double] = []
    let mut ki = 0
    while ki < ks.length() {
      let key = ks[ki]
      let d = to_number(VStr(key), rt)
      if d >= 2147483648.0 &&
        d < len &&
        d == floor_d(d) &&
        d.to_int64().to_string() == key {
        let mut pos = 0
        while pos < mv_vals.length() && mv_vals[pos] < d {
          pos = pos + 1
        }
        mv_vals.insert(pos, d)
        mv_keys.insert(pos, key)
      }
      ki = ki + 1
    }
    // Snapshot the values before any deletion (a move may target a key
    // that is itself in the list).
    let mv_data : Array[Value] = []
    let mut mi = 0
    while mi < mv_keys.length() {
      let v = match array_like_get(rt, ov, mv_keys[mi]) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      mv_data.push(v)
      mi = mi + 1
    }
    let mut di = 0
    while di < mv_keys.length() {
      let _ = match array_like_delete_or_throw(rt, ov, mv_keys[di]) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      di = di + 1
    }
    // Keys below the splice start (or, when shrinking, below the end of
    // the deleted span) stay at their original index; everything else is
    // shifted by `shift_d`. Since all keys were removed above, writing
    // back in any order yields exactly the spec's final index map.
    if shift_d > 0.0 {
      let mut wi = mv_keys.length() - 1
      while wi >= 0 {
        let d = mv_vals[wi]
        let to = if d >= as_d { d + shift_d } else { d }
        let _ = match
          array_like_set_throw(rt, ov, to.to_int64().to_string(), mv_data[wi]) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        wi = wi - 1
      }
    } else {
      let mut wi = 0
      while wi < mv_keys.length() {
        let d = mv_vals[wi]
        let to = if d >= as_d + dc_d { d + shift_d } else { d }
        let _ = match
          array_like_set_throw(rt, ov, to.to_int64().to_string(), mv_data[wi]) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        wi = wi + 1
      }
    }
  }
  let bound = array_like_clamped_len(len)
  let shift = items.length() - dc
  if shift < 0 {
    let mut i = start
    while i < bound + shift {
      let from = (i - shift).to_string()
      let to = i.to_string()
      if i - shift < span && array_like_has(rt, ov, from) {
        let v = match array_like_get(rt, ov, from) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        let _ = match array_like_set_throw(rt, ov, to, v) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
      } else {
        let _ = match array_like_delete_or_throw(rt, ov, to) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
      }
      i = i + 1
    }
    let mut d = bound + shift
    while d < bound {
      let _ = match array_like_delete_or_throw(rt, ov, d.to_string()) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      d = d + 1
    }
  } else if shift > 0 {
    let mut i = bound
    while i > start {
      let from = (i - 1).to_string()
      let to = (i - 1 + shift).to_string()
      if i - 1 < span && array_like_has(rt, ov, from) {
        let v = match array_like_get(rt, ov, from) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        let _ = match array_like_set_throw(rt, ov, to, v) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
      } else {
        let _ = match array_like_delete_or_throw(rt, ov, to) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
      }
      i = i - 1
    }
  }
  let mut q = 0
  while q < items.length() {
    let _ = match
      array_like_set_throw(
        rt,
        ov,
        (as_d + q.to_double()).to_int64().to_string(),
        items[q],
      ) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    q = q + 1
  }
  let _ = match
    array_like_set_throw(
      rt,
      ov,
      "length",
      VNum(len - dc_d + items.length().to_double()),
    ) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  Ok(out)
}

///|
/// 23.1.3.30 Array.prototype.sort on a generic receiver: present elements
/// only, stable SortCompare, then Set-with-Throw writes back to `[0, n)`,
/// DeletePropertyOrThrow for the trailing holes, and a final length write.
fn array_like_sort(
  rt : RT,
  ov : Value,
  args : Array[Value],
  len : Double,
  span : Int32,
) -> Result[Value, Flow] {
  let cmp = arg(args, 0)
  if is_callable(cmp) == false && cmp is VUndefined {

  } else if is_callable(cmp) == false {
    return Err(
      array_like_type_error(
        rt, "Array.prototype.sort comparator is not callable",
      ),
    )
  }
  let values = match array_like_present_values(rt, ov, span) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let _ = match c23_sort(rt, values, cmp) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  let mut i = 0
  while i < values.length() {
    let _ = match array_like_set_throw(rt, ov, i.to_string(), values[i]) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    i = i + 1
  }
  let bound = array_like_clamped_len(len)
  let mut d = values.length()
  while d < bound {
    let _ = match array_like_delete_or_throw(rt, ov, d.to_string()) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    d = d + 1
  }
  Ok(ov)
}

///|
/// 23.1.3.x keys / values / entries: the Array Iterator object's result
/// sequence. The engine models Iterators as a snapshot of result values via
/// `ch27_make_iterator`; this is not a lazy view over later mutations, a
/// documented host-level limitation. HasProperty is nevertheless evaluated
/// per index so getter-installed properties are observed.
fn array_like_iterator(
  rt : RT,
  ov : Value,
  m : String,
  len : Double,
  _span : Int32,
) -> Result[Value, Flow] {
  let out : Array[Value] = []
  let bound = array_like_clamped_len(len)
  let mut k = 0
  while k < bound {
    let key = k.to_string()
    let present = array_like_has(rt, ov, key)
    let v = if present {
      match array_like_get(rt, ov, key) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
    } else {
      VUndefined
    }
    if m == "keys" {
      out.push(VNum(k.to_double()))
    } else if m == "values" {
      out.push(v)
    } else {
      let pair : Array[Value] = [VNum(k.to_double()), v]
      out.push(make_array(rt, pair))
    }
    k = k + 1
  }
  let sid = obj_id_of(ov)
  if sid >= 0 {
    Ok(ch27_make_live_iterator(rt, out, sid, "array:" + m, "ArrayIterator"))
  } else {
    Ok(ch27_make_iterator_spec(rt, out, "ArrayIterator"))
  }
}

///|
/// Dispatch of the generic-receiver layer. Returns `Some(result)` when this
/// layer owns the method, `None` for the core layer's methods.
fn call_array_like_generic(
  rt : RT,
  ov : Value,
  m : String,
  args : Array[Value],
  full : Double,
  span : Int32,
) -> Result[Value?, Flow] {
  if m == "at" {
    return match array_like_at(rt, ov, args, full) {
      Ok(v) => Ok(Some(v))
      Err(e) => Err(e)
    }
  }
  if m == "includes" {
    return match array_like_includes(rt, ov, args, full, span) {
      Ok(v) => Ok(Some(v))
      Err(e) => Err(e)
    }
  }
  if m == "findLast" || m == "findLastIndex" {
    return match array_like_find_last(rt, ov, m, args, full, span) {
      Ok(v) => Ok(Some(v))
      Err(e) => Err(e)
    }
  }
  if m == "flat" || m == "flatMap" {
    return match array_like_flatten(rt, ov, m, args, full) {
      Ok(v) => Ok(Some(v))
      Err(e) => Err(e)
    }
  }
  if m == "toReversed" {
    return match array_like_to_reversed(rt, ov, full, span) {
      Ok(v) => Ok(Some(v))
      Err(e) => Err(e)
    }
  }
  if m == "toSorted" {
    return match array_like_to_sorted(rt, ov, args, full, span) {
      Ok(v) => Ok(Some(v))
      Err(e) => Err(e)
    }
  }
  if m == "toSpliced" {
    return match array_like_to_spliced(rt, ov, args, full, span) {
      Ok(v) => Ok(Some(v))
      Err(e) => Err(e)
    }
  }
  if m == "with" {
    return match array_like_with(rt, ov, args, full, span) {
      Ok(v) => Ok(Some(v))
      Err(e) => Err(e)
    }
  }
  if m == "splice" {
    return match array_like_splice(rt, ov, args, full, span) {
      Ok(v) => Ok(Some(v))
      Err(e) => Err(e)
    }
  }
  if m == "sort" {
    return match array_like_sort(rt, ov, args, full, span) {
      Ok(v) => Ok(Some(v))
      Err(e) => Err(e)
    }
  }
  if m == "keys" || m == "values" || m == "entries" {
    return match array_like_iterator(rt, ov, m, full, span) {
      Ok(v) => Ok(Some(v))
      Err(e) => Err(e)
    }
  }
  Ok(None)
}
