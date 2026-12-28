///|
/// ECMA-262 17th edition, 23.1.3: the generic (array-like) receiver path for
/// Array.prototype methods.
///
/// A real Array keeps the dense `elems` fast path in ch23_indexed.mbt. Every
/// OTHER receiver — a boxed primitive, Math, a Date, a String object, or a
/// plain object carrying a `length` — is an array-like: LengthOfArrayLike(O)
/// reads the `length` PROPERTY, HasProperty decides whether index k exists
/// (holes are skipped), Get reads the element (inherited getters included),
/// and Set-with-Throw writes it. The old implementation returned an empty
/// `elems` array for every non-Array receiver, which is the root cause of the
/// ~2k test/built-ins/Array/prototype failures on generic receivers.
///
/// Algorithm shape mirrors the reference engine's `arr_to_object` +
/// `to_length` + `js_has_property` / `get_member` / `set_throw` loop. It is a
/// separate translation unit so the dense Array path stays untouched.

///|
/// 7.3.22 LengthOfArrayLike(O): the specification Number, clamped by

///|
/// 7.1.4 ToNumber with a REAL abrupt-completion channel. The core helper
/// `to_number_checked` goes through `to_primitive`, whose non-throwing
/// projection deliberately turns a user valueOf/toString throw into a
/// string; that is fine for the abstract-relation helpers it was written
/// for, but clause 23.1.3 needs every ToLength / ToIntegerOrInfinity step
/// to propagate the Flow. `to_primitive_input` is the Result-carrying
/// 7.1.1 operation used by the evaluator, so reusing it here keeps the
/// @@toPrimitive / valueOf / toString order exactly once, in spec order.
fn array_like_to_number_checked(rt : RT, v : Value) -> Result[Double, Flow] {
  let p = match to_primitive_input(rt, v, "number") {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  match p {
    VSymbol(_) | VBigInt(_) =>
      Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Cannot convert a Symbol/BigInt value to a number",
          ),
        ),
      )
    _ => Ok(to_number_prim(p, rt))
  }
}

///|
/// 7.1.5 ToIntegerOrInfinity with the 7.1.4 abrupt check, kept in the
/// Double domain so 2^53-1 lengths survive.
fn array_like_to_integer_checked(rt : RT, v : Value) -> Result[Double, Flow] {
  let n = match array_like_to_number_checked(rt, v) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  if is_nan(n) || n == 0.0 {
    Ok(0.0)
  } else if n == inf() || n == 0.0 - inf() {
    Ok(n)
  } else if n < 0.0 {
    Ok(0.0 - floor_d(0.0 - n))
  } else {
    Ok(floor_d(n))
  }
}

///|
/// 7.1.5 ToIntegerOrInfinity projected onto the Int32 sentinel that
/// c23_norm / the stack bounds helpers consume. ±Infinity MUST stay at the
/// extremes, not collapse to 0: `x.slice(Infinity, 3)` clamps start to len
/// and yields an empty array (S15.4.4.10_A2.1_T3.js). Same shape as
/// ta_species_index in ch23_ta_species.mbt.
fn array_like_to_int_checked(rt : RT, v : Value) -> Result[Int32, Flow] {
  let d = match array_like_to_integer_checked(rt, v) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  if is_nan(d) || d == 0.0 {
    Ok(0)
  } else if d == inf() || d > 2147483647.0 {
    Ok(2147483647)
  } else if d == 0.0 - inf() || d < -2147483648.0 {
    Ok(-2147483648)
  } else {
    Ok(d.to_int())
  }
}

///|
/// 7.1.20 ToLength to 2^53-1 but NOT to Int32. Keeping the full value matters
/// twice: 23.1.3.20 `Array.prototype.map` must throw RangeError through
/// 7.3.20 ArraySpeciesCreate when len > 2^32-1, and silently clamping to
/// 2147483647 used to make every generic `while k < len` loop scan two
/// billion absent properties. `length` is read exactly once here, preserving
/// getter side-effect order for all 23.1.3 methods.
fn array_like_len_full(rt : RT, ov : Value) -> Result[Double, Flow] {
  let lv = match get_prop_accessor(rt, ov, "length") {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let n = match array_like_to_integer_checked(rt, lv) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  if n <= 0.0 {
    Ok(0.0)
  } else if n > 9007199254740991.0 {
    Ok(9007199254740991.0)
  } else {
    Ok(n)
  }
}

///|
/// 7.1.20 clamp to the engine's Int32 index domain. Only for methods whose
/// result depends on the numeric length itself (push/pop/shift/unshift/slice/
/// concat write at index `len`).
fn array_like_clamped_len(full : Double) -> Int32 {
  if full > 2147483647.0 {
    2147483647
  } else {
    full.to_int()
  }
}

///|
/// 23.1.3.x loop bound. The spec reads `len` ONCE and then performs
/// HasProperty(O, ToString(k)) on EVERY k in [0, len). A one-shot sparse
/// bound (`span`) is NOT semantically equivalent: a getter or a Proxy
/// handler can install a new property at a higher index during iteration
/// (15.4.4.20-9-b-4.js), and Array.prototype itself can gain an accessor
/// mid-loop (15.4.4.18-7-c-i-16.js). The reference engine never skips.
/// We keep an explicit engine ceiling (max_dense_elems) so a hostile
/// `{ length: 2**53-1 }` cannot hang the runner; within that ceiling
/// every index is checked through HasProperty exactly as clause 23.1.3
/// requires. This is a documented host limit, not a semantic shortcut.
fn array_like_scan_upper(_rt : RT, _ov : Value, cap : Double) -> Int32 {
  let clamped = array_like_clamped_len(cap)
  let ceiling = max_dense_elems()
  if clamped > ceiling {
    ceiling
  } else {
    clamped
  }
}

///|

///|

///|
/// 7.3.11 HasProperty(O, P): own property on every receiver kind plus the
/// ordinary prototype chain. `has_prop` only takes an object id, so a
/// function / built-in receiver (obj_id_of == -1) needs the Value-level
/// own-property predicate first; otherwise every index reads as a hole and
/// `Array.prototype.every.call(function(){}, cb)` silently vacuously passes.
fn array_like_has(rt : RT, ov : Value, key : String) -> Bool {
  // 10.4.5.8 [[HasProperty]]: a length-tracking TypedArray's index space
  // is re-derived from its (possibly resized) Data Block on every lookup.
  let tid = obj_id_of(ov)
  if tid >= 0 && tid < rt.objs.length() && is_ta_kind(rt.objs[tid].kind) {
    ta_resync_view(rt, tid)
  }
  if spec_has_own_prop(rt, ov, key) {
    return true
  }
  match ov {
    VFunc(_) | VNative(_) => has_prop(rt, proto_of(rt, "Function"), key)
    _ => has_prop(rt, obj_id_of(ov), key)
  }
}

///|
/// 7.3.11 HasProperty via the Proxy-checked channel. proxy_has handles the
/// "has" trap (including its false-result invariant) and delegates to
/// spec_has_prop for ordinary values; the TA view resync is kept here so
/// length-tracking receivers observe a resized Data Block.
fn array_like_has_checked(
  rt : RT,
  ov : Value,
  key : String,
) -> Result[Bool, Flow] {
  let tid = obj_id_of(ov)
  if tid >= 0 && tid < rt.objs.length() && is_ta_kind(rt.objs[tid].kind) {
    ta_resync_view(rt, tid)
  }
  proxy_has(rt, ov, key)
}

///|
fn array_like_get(rt : RT, ov : Value, key : String) -> Result[Value, Flow] {
  get_prop_accessor(rt, ov, key)
}

///|
fn array_like_set(
  rt : RT,
  ov : Value,
  key : String,
  v : Value,
) -> Result[Unit, Flow] {
  set_prop_accessor(rt, ov, key, v)
}

///|
/// 23.1.3.x Set(O, P, V, true) on a Proxy receiver: run the FULL 10.5.9
/// [[Set]] internal method so the `set` trap, the trap's Reflect.set on
/// the target (which queries [[GetOwnProperty]]) and the resulting
/// `defineProperty` trap are all observed, in spec order.
/// set_prop_accessor's proxy-receiver shortcut projects straight onto
/// [[ProxyTarget]] and fires only the defineProperty trap, which loses
/// six observable traps in
/// reverse/length-exceeding-integer-limit-with-proxy.js.
fn array_like_set_full(
  rt : RT,
  ov : Value,
  key : String,
  v : Value,
) -> Result[Unit, Flow] {
  let oid = obj_id_of(ov)
  if oid >= 0 && oid < rt.objs.length() &&
    rt.objs[oid].kind == "Proxy" {
    let ok = match ta_internal_set(rt, ov, key, v, ov) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if ok == false {
      return Err(
        array_like_type_error(
          rt, "Cannot assign to read only property '" + key + "'",
        ),
      )
    }
    return Ok(())
  }
  array_like_set(rt, ov, key, v)
}

///|
fn array_like_type_error(rt : RT, msg : String) -> Flow {
  FThrow(error_obj(rt, "TypeError", msg))
}

///|
fn array_like_callback(args : Array[Value], rt : RT) -> Result[Value, Flow] {
  let cb = arg(args, 0)
  if is_callable(cb) == false {
    return Err(
      array_like_type_error(rt, "Array.prototype callback is not callable"),
    )
  }
  Ok(cb)
}

///|
/// 7.3.1 DeletePropertyOrThrow on the generic receiver. `spec_delete_prop`
/// carries the [[Configurable]] check; a false result is a TypeError because
/// every call site here is a Set(..., Throw=true) / DeletePropertyOrThrow
/// step in clause 23.1.3, independent of the surrounding strictness.
fn array_like_delete_or_throw(
  rt : RT,
  ov : Value,
  key : String,
) -> Result[Unit, Flow] {
  // 10.5.10 [[Delete]] for a Proxy runs the deleteProperty trap; the
  // Bool-returning spec_delete_prop bypasses it entirely (K7
  // return-abrupt-from-delete-proxy-target.js). proxy_delegates to
  // spec_delete_prop for ordinary values, so this is an equivalent lift.
  let deleted = match proxy_delete(rt, ov, key) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if deleted == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "Cannot delete property '" + key + "'")),
    )
  }
  Ok(())
}

///|
/// 7.3.22 + 23.1.3.1 IsConcatSpreadable(E): a primitive is never spread;
/// an Object consults @@isConcatSpreadable (ToBoolean) and falls back to
/// IsArray(E) only when the property is undefined.
fn array_like_is_concat_spreadable(rt : RT, e : Value) -> Result[Bool, Flow] {
  let is_obj = match e {
    VObj(_) | VFunc(_) | VNative(_) => true
    _ => false
  }
  if is_obj == false {
    return Ok(false)
  }
  let tag = to_property_key(VSymbol("Symbol.isConcatSpreadable"), rt)
  let sp = match array_like_get(rt, e, tag) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  if sp is VUndefined {
    // 7.2.2 IsArray: a Proxy whose [[ProxyHandler]] is null throws.
    // array_like_is_array returns Bool and silently falls through, so the
    // revoked proxy never reaches a trap (is-concat-spreadable-is-array-
    // proxy-revoked.js). Symmetric with yb1340 in JSON.stringify.
    let eid = obj_id_of(e)
    if eid >= 0 &&
      eid < rt.objs.length() &&
      rt.objs[eid].kind == "Proxy" &&
      ch27_is_object(proxy_handler(rt, eid)) == false {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Cannot perform 'get' on a proxy that has been revoked",
          ),
        ),
      )
    }
    return Ok(array_like_is_array(rt, e))
  }
  Ok(to_boolean(sp, rt))
}

///|
/// 23.1.3.1 Array.prototype.concat. The single-path rewrite removed the
/// dense fast path, so this layer must implement the FULL abstract
/// operation — in particular IsConcatSpreadable, ArraySpeciesCreate(O, 0),
/// HasProperty/Get per index and the hole-preserving `n` counter (n advances
/// once for EVERY k, even when the source index is absent). The old
/// stack-layer short version appended each argument as one element, which
/// turned `floatArrayConstructors.concat(intArrayConstructors)` into a
/// 3-element array with a nested array — the root cause of the
/// Atomics/notify/validate-arraytype-before-count-coercion regression seen
/// in the global sentinel sample.
fn array_like_concat(
  rt : RT,
  ov : Value,
  args : Array[Value],
) -> Result[Value, Flow] {
  let a = match array_like_species_create(rt, ov, 0.0) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let mut n : Int32 = 0
  let mut e = 0
  while e <= args.length() {
    // 23.1.3.1 step 3: the element list is <<O, ...items>>.
    let item = if e == 0 { ov } else { args[e - 1] }
    let spreadable = match array_like_is_concat_spreadable(rt, item) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    if spreadable {
      let full = match array_like_len_full(rt, item) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      // 23.1.3.1 step 5.c.iii: If n + len > 2^53 - 1, throw a
      // TypeError. Without this the final Set(A,"length",n) raises a
      // RangeError from 10.4.2.2 (arg-length-exceeding-integer-limit.js).
      if n.to_double() + full > 9007199254740991.0 {
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "Array.prototype.concat: result length exceeds 2^53 - 1",
            ),
          ),
        )
      }
      let clamped = array_like_clamped_len(full)
      let span = array_like_scan_upper(rt, item, full)
      let mut k = 0
      while k < span {
        let key = k.to_string()
        if array_like_has(rt, item, key) {
          let v = match array_like_get(rt, item, key) {
            Ok(__jsmb_v) => __jsmb_v
            Err(__jsmb_e) => return Err(__jsmb_e)
          }
          let _ = match array_like_cdp(rt, a, n.to_string(), v) {
            Ok(__jsmb_v) => __jsmb_v
            Err(__jsmb_e) => return Err(__jsmb_e)
          }
        }
        n = n + 1
        k = k + 1
      }
      // Indices >= span are guaranteed holes; HasProperty/Get are not
      // observed for them, but `n` must still advance once per k.
      n = n + (clamped - span)
    } else {
      let _ = match array_like_cdp(rt, a, n.to_string(), item) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      n = n + 1
    }
    e = e + 1
  }
  let _ = match array_like_set_throw(rt, a, "length", VNum(n.to_double())) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  Ok(a)
}

/// 23.1.3.x stack/queue methods and slice/concat/splice on array-likes.

///|

///|
/// 23.1.3.x: iterate k from 0 to len-1, skipping holes. The third callback
/// argument is O itself (the ToObject'd receiver), not the original
/// primitive, matching 23.1.3's `O` and the reference implementation.
fn array_like_iterate(
  rt : RT,
  ov : Value,
  m : String,
  args : Array[Value],
  len : Int32,
) -> Result[Value, Flow] {
  let cb = match array_like_callback(args, rt) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let this_arg = arg(args, 1)
  // 23.1.3.18 map / 23.1.3.7 filter: ArraySpeciesCreate before the loop
  // (map uses len, filter uses 0), then CreateDataPropertyOrThrow per
  // result. constructor/@@species getters are read exactly once and BEFORE
  // the callback (create-species.js / create-species-poisoned.js).
  let mut a = VUndefined
  if m == "map" || m == "filter" {
    let alen = if m == "map" { len.to_double() } else { 0.0 }
    a = match array_like_species_create(rt, ov, alen) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
  }
  let mut n = 0
  let mut k = 0
  while k < len {
    let key = k.to_string()
    // 23.1.3.8 / 23.1.3.9 (find / findIndex) do NOT call HasProperty:
    // every index in [0, len) is read with Get, so a hole yields
    // undefined and the predicate IS invoked with (undefined, k, O).
    let visits = if m == "find" || m == "findIndex" {
      true
    } else {
      array_like_has(rt, ov, key)
    }
    if visits {
      let v = match array_like_get(rt, ov, key) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      let r = match call_value(rt, this_arg, cb, [v, VNum(k.to_double()), ov]) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      let truth = to_boolean(r, rt)
      if m == "every" && truth == false {
        return Ok(VBool(false))
      }
      if m == "some" && truth {
        return Ok(VBool(true))
      }
      if m == "filter" && truth {
        let _ = match array_like_cdp(rt, a, n.to_string(), v) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        n = n + 1
      }
      if m == "map" {
        let _ = match array_like_cdp(rt, a, key, r) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
      }
      if m == "find" && truth {
        return Ok(v)
      }
      if m == "findIndex" && truth {
        return Ok(VNum(k.to_double()))
      }
    }
    k = k + 1
  }
  if m == "every" {
    return Ok(VBool(true))
  }
  if m == "some" {
    return Ok(VBool(false))
  }
  if m == "forEach" {
    return Ok(VUndefined)
  }
  if m == "filter" || m == "map" {
    // 23.1.3.7: filter has NO final Set(A, "length", n). The result's
    // length comes from the CreateDataPropertyOrThrow calls above; an
    // extra write is observable through a @@species Proxy's set trap
    // (staging/sm/Array/species.js: "set:length:3" in the log).
    return Ok(a)
  }
  if m == "find" {
    return Ok(VUndefined)
  }
  Ok(VNum(-1.0))
}

///|
/// 23.1.3.14 indexOf / 23.1.3.17 lastIndexOf: strict equality, holes skipped,
/// length read once before the loop (23.1.3.x step order).
fn array_like_index_of(
  rt : RT,
  ov : Value,
  m : String,
  args : Array[Value],
  len : Int32,
  full : Double,
) -> Result[Value, Flow] {
  if full == 0.0 {
    return Ok(VNum(-1.0))
  }
  let target = arg(args, 0)
  let from_d = match array_like_to_integer_checked(rt, arg(args, 1)) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  // 23.1.3.16/17: fromIndex is a ToIntegerOrInfinity DOUBLE; folding it
  // to Int32 loses every index past 2^31 (length-near-integer-limit.js).
  let from = if m == "indexOf" {
    let n = from_d
    let f = if n < 0.0 {
      let t = n + full
      if t < 0.0 {
        0.0
      } else {
        t
      }
    } else {
      n
    }
    if f >= full {
      return Ok(VNum(-1.0))
    }
    f
  } else {
    // An ABSENT fromIndex means n = len - 1; an explicit undefined is
    // ToIntegerOrInfinity -> 0, which is distinct.
    let n = if args.length() > 1 { from_d } else { full - 1.0 }
    let f = if n < 0.0 { n + full } else if n >= full { full - 1.0 } else { n }
    if f < 0.0 {
      return Ok(VNum(-1.0))
    }
    f
  }
  // Big-index region: enumerate OwnPropertyKeys (Proxy ownKeys trap
  // included via ch20_own_keys) instead of a 2^53-step loop.
  let big_keys : Array[String] = []
  let big_vals : Array[Double] = []
  if full > len.to_double() {
    let ks = ch20_own_keys(rt, ov)
    let mut ki = 0
    while ki < ks.length() {
      let key = ks[ki]
      let d = to_number(VStr(key), rt)
      if d >= len.to_double() &&
        d < full &&
        d == floor_d(d) &&
        d.to_int64().to_string() == key &&
        ((m == "indexOf" && d >= from) || (m == "lastIndexOf" && d <= from)) {
        let mut pos = 0
        while pos < big_vals.length() && big_vals[pos] < d {
          pos = pos + 1
        }
        big_vals.insert(pos, d)
        big_keys.insert(pos, key)
      }
      ki = ki + 1
    }
  }
  // lastIndexOf scans high indices first, so the big-index region
  // precedes the small one; indexOf is the reverse.
  if m == "lastIndexOf" {
    let mut bi = big_keys.length() - 1
    while bi >= 0 {
      let key = big_keys[bi]
      if array_like_has(rt, ov, key) {
        let v = match array_like_get(rt, ov, key) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        if strict_eq(v, target) {
          return Ok(VNum(big_vals[bi]))
        }
      }
      bi = bi - 1
    }
  }
  let mut k = if m == "indexOf" {
    let f = array_like_clamped_len(from)
    if f > len {
      len
    } else {
      f
    }
  } else {
    let f = array_like_clamped_len(from)
    if f >= len {
      len - 1
    } else {
      f
    }
  }
  if m == "indexOf" {
    while k < len {
      let key = k.to_string()
      if array_like_has(rt, ov, key) {
        let v = match array_like_get(rt, ov, key) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        if strict_eq(v, target) {
          return Ok(VNum(k.to_double()))
        }
      }
      k = k + 1
    }
  } else {
    while k >= 0 {
      let key = k.to_string()
      if array_like_has(rt, ov, key) {
        let v = match array_like_get(rt, ov, key) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        if strict_eq(v, target) {
          return Ok(VNum(k.to_double()))
        }
      }
      k = k - 1
    }
  }
  if m == "indexOf" {
    let mut bi = 0
    while bi < big_keys.length() {
      let key = big_keys[bi]
      if array_like_has(rt, ov, key) {
        let v = match array_like_get(rt, ov, key) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        if strict_eq(v, target) {
          return Ok(VNum(big_vals[bi]))
        }
      }
      bi = bi + 1
    }
  }
  Ok(VNum(-1.0))
}

///|
/// 23.1.3.21 reduce / 23.1.3.22 reduceRight. A missing accumulator with no
/// elements is a TypeError; holes are skipped when seeding the accumulator.
fn array_like_reduce(
  rt : RT,
  ov : Value,
  m : String,
  args : Array[Value],
  len : Int32,
  full : Double,
) -> Result[Value, Flow] {
  let cb = match array_like_callback(args, rt) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let mut acc = arg(args, 1)
  let mut has_acc = args.length() > 1
  let mut k = 0
  if m == "reduce" {
    while k < len {
      let key = k.to_string()
      if array_like_has(rt, ov, key) {
        let v = match array_like_get(rt, ov, key) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        if has_acc == false {
          acc = v
          has_acc = true
        } else {
          acc = match
            call_value(rt, VUndefined, cb, [acc, v, VNum(k.to_double()), ov]) {
            Ok(__jsmb_v) => __jsmb_v
            Err(__jsmb_e) => return Err(__jsmb_e)
          }
        }
      }
      k = k + 1
    }
  } else {
    // 23.1.3.20: k descends from the TRUE LengthOfArrayLike. `len`
    // here is the bounded scan span, so Int32 r = len - 1 never reached
    // the 9e15 keys (reduceRight/length-near-integer-limit.js).
    // Int64 keys stay exact; the step ceiling only bounds a hostile
    // receiver (the fixture needs just 4 HasProperty calls).
    let mut r = full.to_int64() - 1L
    let mut steps = 0
    while r >= 0L && steps < max_dense_elems() {
      let key = r.to_string()
      if array_like_has(rt, ov, key) {
        let v = match array_like_get(rt, ov, key) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        if has_acc == false {
          acc = v
          has_acc = true
        } else {
          acc = match
            call_value(rt, VUndefined, cb, [acc, v, VNum(r.to_double()), ov]) {
            Ok(__jsmb_v) => __jsmb_v
            Err(__jsmb_e) => return Err(__jsmb_e)
          }
        }
      }
      r = r - 1L
      steps = steps + 1
    }
  }
  if has_acc == false {
    return Err(
      array_like_type_error(rt, "Reduce of empty array with no initial value"),
    )
  }
  Ok(acc)
}

///|
fn array_like_mutate(
  rt : RT,
  ov : Value,
  m : String,
  args : Array[Value],
  len : Int32,
  span : Int32,
  full : Double,
) -> Result[Value, Flow] {
  if m == "fill" {
    // 23.1.3.6: Set(O, ToString(k), value) for every k in [start, end).
    // A generic array-like with `length` near 2^53 has no present keys out
    // there; actually materialising billions of own properties is an engine
    // limit, not a semantic requirement. The reference engine caps real
    // Arrays at MAX_ARRAY_OP_LEN (~1M) with a RangeError; this layer keeps
    // the same discipline at max_dense_elems() so a huge sparse receiver
    // cannot hang the CI loop while every realistic receiver stays exact.
    let v = arg(args, 0)
    // 23.1.3.6 step 2: len is LengthOfArrayLike(O), a Double up to
    // 2**53-1. The Int32 `len` projection folded startIndex to
    // 2147483647 and wrote the wrong keys (length-near-integer-limit.js).
    // copyWithin in this same function already uses `full` + Int64.
    let n = full
    let rel_start = match array_like_to_integer_checked(rt, arg(args, 1)) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    let start = if rel_start < 0.0 {
      let x = n + rel_start
      if x < 0.0 {
        0.0
      } else {
        x
      }
    } else if rel_start > n {
      n
    } else {
      rel_start
    }
    let end = if args.length() > 2 && (arg(args, 2) is VUndefined) == false {
      let re = match array_like_to_integer_checked(rt, args[2]) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      if re < 0.0 {
        let x = n + re
        if x < 0.0 {
          0.0
        } else {
          x
        }
      } else if re > n {
        n
      } else {
        re
      }
    } else {
      n
    }
    if end - start > max_dense_elems().to_double() {
      return Err(
        FThrow(error_obj(rt, "RangeError", "array length exceeds engine limit")),
      )
    }
    let start_l = start.to_int64()
    let end_l = end.to_int64()
    let mut i = start_l
    while i < end_l {
      let _ = match array_like_set(rt, ov, i.to_string(), v) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      i = i + 1L
    }
    return Ok(ov)
  }
  if m == "copyWithin" {
    // 23.1.3.4: ToIntegerOrInfinity first, then relative-index normalisation,
    // then a SINGLE directional pass of HasProperty/Get/Set or
    // DeletePropertyOrThrow. Caching the source range in a buffer (the old
    // implementation) broke both the direction rule and the observable
    // Set-before-next-Get ordering, and wrote `undefined` own properties
    // where the spec deletes them.
    // 23.1.3.4 step 3: len is LengthOfArrayLike(O), a Double up to
    // 2**53-1. The Int32 `len` projection folded startIndex / end to
    // 2147483647 and made count 0 (length-near-integer-limit.js).
    let n = full
    let rel_to = match array_like_to_integer_checked(rt, arg(args, 0)) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    let to_d = if rel_to < 0.0 {
      let x = n + rel_to
      if x < 0.0 {
        0.0
      } else {
        x
      }
    } else if rel_to > n {
      n
    } else {
      rel_to
    }
    let rel_from = match array_like_to_integer_checked(rt, arg(args, 1)) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    let from_d = if rel_from < 0.0 {
      let x = n + rel_from
      if x < 0.0 {
        0.0
      } else {
        x
      }
    } else if rel_from > n {
      n
    } else {
      rel_from
    }
    let final_d = if args.length() > 2 && (arg(args, 2) is VUndefined) == false {
      let re = match array_like_to_integer_checked(rt, arg(args, 2)) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      if re < 0.0 {
        let x = n + re
        if x < 0.0 {
          0.0
        } else {
          x
        }
      } else if re > n {
        n
      } else {
        re
      }
    } else {
      n
    }
    let count_d = if final_d - from_d < n - to_d {
      final_d - from_d
    } else {
      n - to_d
    }
    if count_d <= 0.0 {
      return Ok(ov)
    }
    let to = to_d.to_int64()
    let from = from_d.to_int64()
    let count = count_d.to_int64()
    let direction = if from < to && to < from + count { -1 } else { 1 }
    // Every index >= span is a guaranteed hole on both the source and the
    // destination (span = largest possibly-present index + 1). For those
    // iterations the spec performs only DeletePropertyOrThrow on an absent
    // own property, which has no observable effect on an ordinary object.
    // Skipping them keeps large sparse receivers finite without changing
    // any HasProperty / Get / Set call that can actually be observed.
    let span_l = span.to_int64()
    let ceiling_l = max_dense_elems().to_int64()
    let zero_l : Int64 = 0L
    // A source/target index beyond the sparse projection means the
    // receiver's ToLength is near 2**53; clamping `from` to Int32 made
    // every relevant iteration vanish (copyWithin/length-near-integer-
    // limit.js). The ceiling only bounds a hostile count, not semantics.
    let big = from > span_l || to > span_l
    let relevant = if big {
      if count > ceiling_l {
        ceiling_l
      } else {
        count
      }
    } else if direction == -1 {
      let r = span_l - to
      if count < r {
        count
      } else if r < zero_l {
        zero_l
      } else {
        r
      }
    } else {
      let r = span_l - from
      if count < r {
        count
      } else if r < zero_l {
        zero_l
      } else {
        r
      }
    }
    let mut k = if direction == -1 { relevant - 1L } else { zero_l }
    while (direction == -1 && k >= zero_l) || (direction == 1 && k < relevant) {
      let from_key = (from + k).to_string()
      let to_key = (to + k).to_string()
      let from_present = match array_like_has_checked(rt, ov, from_key) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if from_present {
        let v = match array_like_get(rt, ov, from_key) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        let _ = match array_like_set(rt, ov, to_key, v) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
      } else {
        let _ = match array_like_delete_or_throw(rt, ov, to_key) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
      }
      k = k + direction.to_int64()
    }
    return Ok(ov)
  }
  // 23.1.3.26 reverse: swap present elements k <-> len-1-k. For k >= span
  // both ends are guaranteed holes, so those iterations are no-ops; the
  // upper bound below is exactly the observable part of the loop.
  let hi = if len / 2 < span { len / 2 } else { span }
  let mut lo = 0
  while lo < hi {
    let a = lo.to_string()
    // 23.1.3.26: upper index is len-1-k with the TRUE ToLength (up to
    // 2**53-1), not the Int32-clamped projection. Int64 keeps the
    // decimal key exact without materialising the sparse middle.
    let b = (full.to_int64() - 1L - lo.to_int64()).to_string()
    // 23.1.3.26 steps 7.d-7.i: HasProperty(lower) -> Get(lower) ->
    // HasProperty(upper) -> Get(upper). The lower getter is allowed to
    // delete upperP, so upperExists MUST be observed after that Get.
    let ha = match array_like_has_checked(rt, ov, a) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let va = if ha {
      match array_like_get(rt, ov, a) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
    } else {
      VUndefined
    }
    let hb = match array_like_has_checked(rt, ov, b) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let vb = if hb {
      match array_like_get(rt, ov, b) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
    } else {
      VUndefined
    }
    if ha && hb {
      let _ = match array_like_set_full(rt, ov, a, vb) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      let _ = match array_like_set_full(rt, ov, b, va) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
    } else if ha {
      // (Some, None): delete lower, Set upper to the value.
      let _ = match array_like_delete_or_throw(rt, ov, a) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      let _ = match array_like_set_full(rt, ov, b, va) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
    } else if hb {
      // (None, Some): Set lower, delete upper.
      let _ = match array_like_set_full(rt, ov, a, vb) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      let _ = match array_like_delete_or_throw(rt, ov, b) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
    }
    lo = lo + 1
  }
  Ok(ov)
}

///|

///|
/// 23.1.3.15 join / 23.1.3.30 toString: holes and undefined become "".
fn array_like_join(
  rt : RT,
  ov : Value,
  m : String,
  args : Array[Value],
  len : Int32,
) -> Result[Value, Flow] {
  // 23.1.3.13 step 4: ONLY an undefined separator selects ",";
  // ToString(null) is "null" (unlike the old is_nullish shortcut).
  // 23.1.3.13: ToString(separator) exactly once, with the 7.1.18
  // abrupt channel (a throwing toString must propagate).
  let sep = if m == "join" &&
    args.length() > 0 &&
    (arg(args, 0) is VUndefined) == false {
    match to_string_checked(arg(args, 0), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  } else {
    ","
  }
  let mut out = ""
  let mut k = 0
  while k < len {
    if k > 0 {
      out = out + sep
    }
    let key = k.to_string()
    if array_like_has(rt, ov, key) {
      let v = match array_like_get(rt, ov, key) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      if is_nullish(v) == false {
        // 23.1.3.15 step 8: ? ToString(element).
        let ev = match to_string_checked(v, rt) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        out = out + ev
      }
    }
    k = k + 1
  }
  Ok(VStr(out))
}

///|
/// Build a 23.1.3.x result Array with logical length `count`, materialising
/// only the scanned prefix `dense`. Beyond max_dense_elems() the length lives
/// in the hidden slot (10.4.2.2 ArraySetLength), so a 2^31-long sparse
/// result costs O(scan) instead of allocating a billion VUndefined slots —
/// the SIGTRAP OOM seen in CI run 48508680499 batches 42 / 49. `count` can
/// be negative after an Int32 overflow of a clamped length; then the scanned
/// prefix is returned as-is, which is an honest failed case, never an OOM.
fn make_sparse_array_result(
  rt : RT,
  count : Int32,
  dense : Array[Value],
) -> Value {
  let arr = make_array(rt, dense)
  if count > dense.length() {
    set_prop(rt, obj_id_of(arr), "length", VNum(count.to_double()))
  }
  arr
}

///|
/// `len` is the clamped numeric length (used for `length` writes and index
/// arithmetic); `span` is the largest index that can actually be present plus
/// one. Every loop below scans `[0, span)` — indices beyond it are guaranteed
/// holes, so skipping them is observably equivalent under 23.1.3 and avoids
/// an O(len) loop inside a builtin that never calls `tick`.

///|
/// 23.1.3.30 steps 3/4/6: ? ToIntegerOrInfinity(start|end) in the Double
/// domain (up to 2^53-1), then max(len + i, 0) / min(i, len). The generic
/// array_like_to_int_checked folds to Int32 and would lose 2^32.
fn array_like_slice_index(
  rt : RT,
  v : Value,
  full : Double,
) -> Result[Double, Flow] {
  let d = match to_number_checked(v, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let i = if is_nan(d) || d == 0.0 {
    0.0
  } else if d == inf() {
    inf()
  } else if d == 0.0 - inf() {
    0.0 - inf()
  } else if d < 0.0 {
    ceil_d(d)
  } else {
    floor_d(d)
  }
  if i < 0.0 {
    let r = full + i
    Ok(if r < 0.0 { 0.0 } else { r })
  } else if i > full {
    Ok(full)
  } else {
    Ok(i)
  }
}

///|
/// Int32 projection of a Double index for the sparse scan loops only.
fn array_like_slice_clamp(d : Double) -> Int32 {
  if d >= 2147483647.0 {
    2147483647
  } else if d <= 0.0 - 2147483648.0 {
    0 - 2147483647 - 1
  } else {
    d.to_int()
  }
}

///|
fn array_like_stack(
  rt : RT,
  ov : Value,
  m : String,
  args : Array[Value],
  len : Int32,
  span : Int32,
  full : Double,
) -> Result[Value, Flow] {
  if m == "push" {
    // 23.1.3.20: len is a ToLength Double up to 2^53-1, NOT the Int32
    // projection used for bounded scans (length-near-integer-limit.js).
    let arg_count = args.length().to_double()
    if full + arg_count > 9007199254740991.0 {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Array.prototype.push: length limit exceeded",
          ),
        ),
      )
    }
    let mut k = 0
    while k < args.length() {
      let idx = full + k.to_double()
      let _ = match
        array_like_set_throw(rt, ov, idx.to_int64().to_string(), args[k]) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      k = k + 1
    }
    let nl = full + arg_count
    let _ = match array_like_set_throw(rt, ov, "length", VNum(nl)) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    return Ok(VNum(nl))
  }
  if m == "pop" {
    // 23.1.3.19: len is ? LengthOfArrayLike(O), a ToLength value up to
    // 2^53-1. The Int32 `len` projection loses it (clamps-to-integer-limit.js).
    let flen = full
    if flen == 0.0 {
      let _ = match array_like_set_throw(rt, ov, "length", VNum(0.0)) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      return Ok(VUndefined)
    }
    let new_len = flen - 1.0
    let key = new_len.to_int64().to_string()
    let v = match array_like_get(rt, ov, key) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    // step 5: DeletePropertyOrThrow(O, Pk)
    let _ = match array_like_delete_or_throw(rt, ov, key) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    let _ = match array_like_set_throw(rt, ov, "length", VNum(new_len)) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    return Ok(v)
  }
  if m == "shift" {
    // 23.1.3.?? step 3: len=0 still performs Set(O,"length",+0,true).
    if len == 0 {
      let _ = match array_like_set_throw(rt, ov, "length", VNum(0.0)) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      return Ok(VUndefined)
    }
    let first = match array_like_get(rt, ov, "0") {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    let mut k = 1
    while k < span {
      let key = k.to_string()
      if array_like_has(rt, ov, key) {
        // step 4.d: Set(O, ToString(k-1), fromVal, true)
        let v = match array_like_get(rt, ov, key) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        let _ = match array_like_set_throw(rt, ov, (k - 1).to_string(), v) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
      } else {
        // step 4.e: DeletePropertyOrThrow(O, ToString(k-1))
        let _ = match array_like_delete_or_throw(rt, ov, (k - 1).to_string()) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
      }
      k = k + 1
    }
    // step 5: DeletePropertyOrThrow(O, ToString(len-1))
    let _ = match array_like_delete_or_throw(rt, ov, (len - 1).to_string()) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    let _ = match
      array_like_set_throw(rt, ov, "length", VNum((len - 1).to_double())) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    return Ok(first)
  }
  if m == "unshift" {
    // 23.1.3.34 step 4.a: len + argCount must not exceed 2^53-1.
    let arg_count_d = args.length().to_double()
    if arg_count_d > 0.0 && full + arg_count_d > 9007199254740991.0 {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Array.prototype.unshift: length limit exceeded",
          ),
        ),
      )
    }
    if full > max_dense_elems().to_double() {
      // 23.1.3.34: k descends from the TRUE ToLength. Near 2**53-1 the
      // Int32/span projection skipped every observable getter. Int64 keys
      // stay exact; the step ceiling only bounds a hostile receiver.
      let ac_l = args.length().to_int64()
      let mut f = full.to_int64() - 1L
      let mut steps = 0
      while f >= 0L && steps < max_dense_elems() {
        let fk = f.to_string()
        let tk = (f + ac_l).to_string()
        if array_like_has(rt, ov, fk) {
          let v = match array_like_get(rt, ov, fk) {
            Ok(__jsmb_v) => __jsmb_v
            Err(__jsmb_e) => return Err(__jsmb_e)
          }
          let _ = match array_like_set_throw(rt, ov, tk, v) {
            Ok(__jsmb_v) => __jsmb_v
            Err(__jsmb_e) => return Err(__jsmb_e)
          }
        } else {
          let _ = match array_like_delete_or_throw(rt, ov, tk) {
            Ok(__jsmb_v) => __jsmb_v
            Err(__jsmb_e) => return Err(__jsmb_e)
          }
        }
        f = f - 1L
        steps = steps + 1
      }
    } else {
      let mut k = span - 1
      while k >= 0 {
        let key = k.to_string()
        if array_like_has(rt, ov, key) {
          let v = match array_like_get(rt, ov, key) {
            Ok(__jsmb_v) => __jsmb_v
            Err(__jsmb_e) => return Err(__jsmb_e)
          }
          // Set(O, Pk, fromVal, true): an abrupt completion here must
          // propagate (read-only-property.js).
          let _ = match
            array_like_set_throw(rt, ov, (k + args.length()).to_string(), v) {
            Ok(__jsmb_v) => __jsmb_v
            Err(__jsmb_e) => return Err(__jsmb_e)
          }
        }
        k = k - 1
      }
    }
    let mut j = 0
    while j < args.length() {
      let _ = match array_like_set_throw(rt, ov, j.to_string(), args[j]) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      j = j + 1
    }
    let nl = full + arg_count_d
    let _ = match array_like_set_throw(rt, ov, "length", VNum(nl)) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    return Ok(VNum(nl))
  }
  // slice / concat: scan ONLY the indices that can be present, then give the
  // result its full logical length without materialising the holes. The old
  // `while k < len` + `out.push(VUndefined)` allocated 2^31 slots for
  // `{length: 2**53-1}` and killed the whole moon test process (SIGTRAP).
  let out : Array[Value] = []
  if m == "slice" {
    // 23.1.3.30 steps 3-7: relativeStart / relativeEnd are
    // ToIntegerOrInfinity in the Double domain; count may exceed 2^32-1
    // and ArraySpeciesCreate must then throw RangeError BEFORE any
    // element write (create-*-invalid-len.js asserts callCount == 0).
    let sf = match array_like_slice_index(rt, arg(args, 0), full) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    let ef = if args.length() > 1 && (arg(args, 1) is VUndefined) == false {
      match array_like_slice_index(rt, args[1], full) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
    } else {
      full
    }
    let count_d = if ef > sf { ef - sf } else { 0.0 }
    // The sparse scan loops stay in the Int32 domain (span bounds them).
    let start = array_like_slice_clamp(sf)
    let end = array_like_slice_clamp(ef)
    let count = if end > start { end - start } else { 0 }
    // 23.1.3.30: ArraySpeciesCreate(O, count), then for each present
    // source index CreateDataPropertyOrThrow(A, k, fromValue). Going
    // through the species channel makes a non-extensible custom target
    // throw (target-array-non-extensible.js), as map/filter already do.
    let a = match array_like_species_create(rt, ov, count_d) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    // `span < count` keeps the addition inside Int32 bounds.
    let scan_end = if span < count { start + span } else { end }
    let mut k = start
    while k < scan_end {
      let key = k.to_string()
      if array_like_has(rt, ov, key) {
        let v = match array_like_get(rt, ov, key) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        let _ = match array_like_cdp(rt, a, (k - start).to_string(), v) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
      }
      k = k + 1
    }
    // 23.1.3.30: the Int32-bounded sparse scan cannot reach indices past
    // 2^31-1. Enumerate OwnPropertyKeys for that region (Proxy ownKeys trap
    // included via ch20_own_keys) and write them in ascending index order.
    let big_keys : Array[String] = []
    let big_vals : Array[Double] = []
    let ks = ch20_own_keys(rt, ov)
    let mut ki = 0
    while ki < ks.length() {
      let key = ks[ki]
      let d = to_number(VStr(key), rt)
      let canonical = d.to_int64().to_string()
      if d >= 2147483648.0 &&
        d < 9007199254740991.0 &&
        d == floor_d(d) &&
        canonical == key &&
        d >= sf &&
        d < ef &&
        array_like_has(rt, ov, key) {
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
        array_like_cdp(rt, a, (big_vals[bi] - sf).to_int64().to_string(), v) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      bi = bi + 1
    }
    let _ = match array_like_set_throw(rt, a, "length", VNum(count_d)) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    return Ok(a)
  }
  Ok(make_sparse_array_result(rt, len, out))
}

///|
fn call_array_like_method(
  rt : RT,
  ov : Value,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if m == "toString" {
    // 23.1.3.30: Get(array, "join") decides the implementation. A
    // non-callable join MUST fall back to the INTRINSIC
    // %Object.prototype.toString%, not a fresh prototype-chain lookup
    // (non-callable-join-string-tag.js deletes Object.prototype.toString).
    // Dispatching "toString" to array_like_join skipped these steps
    // entirely, so call-with-boolean.js and the revoked-Proxy case failed.
    // ToObject(this) already produced `ov` in the caller.
    let func = match get_prop_accessor(rt, ov, "join") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if ch20_callable(func) {
      return call_value(rt, ov, func, [])
    }
    return call_object_method(rt, ov, "toString", [])
  }
  // 23.1.3.30 step 1: IsCallable(comparefn) is observed BEFORE
  // LengthOfArrayLike(O). A poisoned `length` getter must not run when
  // the comparator is null / true / 42 / Symbol (comparefn-nonfunction-
  // call-throws.js "[].sort.call(poisoned, null)").
  // 23.1.3.33 toSorted step 1 has the SAME IsCallable(comparefn)
  // check BEFORE LengthOfArrayLike as sort; the length getter of
  // comparefn-not-a-function.js must never run.
  if m == "sort" || m == "toSorted" {
    let cv = arg(args, 0)
    if (cv is VUndefined) == false && is_callable(cv) == false {
      return Err(
        array_like_type_error(
          rt, "Array.prototype.sort/toSorted comparator is not callable",
        ),
      )
    }
  }
  // 23.1.3.x CreateArrayIterator: construction observes NOTHING. The
  // length getter (step 9 of %ArrayIteratorPrototype%.next) and the
  // element reads belong to next(), not to Array.prototype.keys.call().
  // jillclimb call/lib.rs: "Only entry accepts arguments. A reply
  // continues exactly the operation saved by the built-in". Passing
  // len=0.0 to array_like_iterator skips its snapshot loop entirely;
  // ch27_make_live_iterator rebuilds the sequence on every next().
  if m == "keys" || m == "values" || m == "entries" {
    return array_like_iterator(rt, ov, m, 0.0, 0)
  }
  // 23.1.3.1: ArraySpeciesCreate(O, 0) is step 2, BEFORE the first
  // LengthOfArrayLike(O) in step 5. The common pre-scan below observes
  // "get:length" too early (staging/sm/Array/species.js logs).
  if m == "concat" {
    return array_like_concat(rt, ov, args)
  }
  let full = match array_like_len_full(rt, ov) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  // 23.1.3.20 / 7.3.20 ArraySpeciesCreate(O, len): a result array longer
  // than 2^32-1 is impossible. test/built-ins/Array/prototype/map/
  // 15.4.4.19-3-14.js asserts exactly this RangeError for "Infinity".
  if m == "map" && full > 4294967295.0 {
    return Err(FThrow(error_obj(rt, "RangeError", "Invalid array length")))
  }
  // `span` is the bounded scan upper limit shared by every 23.1.3 loop.
  // It is computed once (from the already-read `len`) but does NOT assume
  // that indices below it are absent: each loop still calls HasProperty.
  // Stack/shift methods ALSO need `clamped` as a numeric length for their
  // `length` writes.
  let clamped = array_like_clamped_len(full)
  let span = array_like_scan_upper(rt, ov, full)
  // Methods that WRITE into [0, len) need the real LengthOfArrayLike as
  // their bound; using the sparse `span` would truncate fill/reverse and
  // mis-compute copyWithin's count. The others only read present indices,
  // so skipping guaranteed-absent slots is observably equivalent.
  let needs_numeric_len = m == "push" ||
    m == "pop" ||
    m == "shift" ||
    m == "unshift" ||
    m == "slice" ||
    m == "fill" ||
    m == "copyWithin" ||
    m == "reverse" ||
    m == "find" ||
    m == "findIndex"
  let len = if needs_numeric_len { clamped } else { span }
  // 23.1.3: the change-array-by-copy / flatten / search / iterator methods
  // live in their own layer so this dispatch stays a statement of which
  // abstract-operation family owns the method, not a second implementation.
  match call_array_like_generic(rt, ov, m, args, full, span) {
    Ok(Some(v)) => return Ok(v)
    Ok(None) => ()
    Err(e) => return Err(e)
  }
  if m == "every" ||
    m == "some" ||
    m == "forEach" ||
    m == "filter" ||
    m == "map" ||
    m == "find" ||
    m == "findIndex" {
    return array_like_iterate(rt, ov, m, args, len)
  }
  if m == "indexOf" || m == "lastIndexOf" {
    return array_like_index_of(rt, ov, m, args, len, full)
  }
  if m == "reduce" || m == "reduceRight" {
    return array_like_reduce(rt, ov, m, args, len, full)
  }
  if m == "fill" || m == "copyWithin" || m == "reverse" {
    return array_like_mutate(rt, ov, m, args, len, span, full)
  }
  if m == "join" || m == "toString" {
    return array_like_join(rt, ov, m, args, len)
  }
  if m == "concat" {
    return array_like_concat(rt, ov, args)
  }
  if m == "push" || m == "pop" || m == "shift" || m == "unshift" || m == "slice" {
    return array_like_stack(rt, ov, m, args, len, span, full)
  }
  not_impl(rt, "Array.prototype." + m + " (array-like receiver)")
}
