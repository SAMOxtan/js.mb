///|
/// Clause 23: Indexed Collections — Array (23.1) and TypedArray (23.2).
/// Owned by impl-data. Only this file + its *_wbtest.mbt are delivered.

// ---------------------------------------------------------------------------
// Small local helpers (unique names to avoid clashes across the package).

fn c23_is_callable(v : Value) -> Bool {
  match v {
    VFunc(_) | VNative(_) => true
    _ => false
  }
}

///|
/// Lexicographic (code-unit) string comparison. MoonBit's native `>` on
/// String orders by length first, which is wrong for 23.1.3.30 default sort;
/// this helper gives the spec's code-unit ordering, returning -1/0/1.
fn c23_str_compare(a : String, b : String) -> Int32 {
  let na = a.length()
  let nb = b.length()
  let mut i = 0
  while i < na && i < nb {
    let ca = a[i].to_int()
    let cb = b[i].to_int()
    if ca < cb {
      return -1
    }
    if ca > cb {
      return 1
    }
    i = i + 1
  }
  if na < nb {
    -1
  } else if na > nb {
    1
  } else {
    0
  }
}

///|
fn c23_ends_with(s : String, suffix : String) -> Bool {
  if suffix.length() > s.length() {
    return false
  }
  slice_str(s, s.length() - suffix.length(), s.length()) == suffix
}

///|
/// 23.1.2.1 Array.from: GetMethod(items, @@iterator) chooses the
/// iterator path or the array-like path; mapfn is applied PER ELEMENT in
/// both paths so an infinite iterator stops at the first mapping error
/// (iter-map-fn-err.js) with IteratorClose. Primitive receivers are boxed
/// by ToObject for the method lookup only.
fn ch23_from_items(
  rt : RT,
  src : Value,
  mapfn : Value,
  t : Value,
) -> Result[Array[Value], Flow] {
  let has_map = c23_is_callable(mapfn)
  let boxed = ch20_to_object_value(rt, src)
  let key = to_property_key(VSymbol("Symbol.iterator"), rt)
  let meth = match get_prop_accessor(rt, boxed, key) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let out : Array[Value] = []
  if is_undef_or_null(meth) {
    let items = match c23_to_list(rt, src) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let mut i = 0
    while i < items.length() {
      if has_map {
        let r = match
          call_value(rt, t, mapfn, [items[i], VNum(i.to_double())]) {
          Ok(v) => v
          Err(e) => return Err(e)
        }
        out.push(r)
      } else {
        out.push(items[i])
      }
      i = i + 1
    }
    return Ok(out)
  }
  if c23_is_callable(meth) == false {
    return Err(FThrow(error_obj(rt, "TypeError", "@@iterator is not callable")))
  }
  let it = match call_value(rt, boxed, meth, []) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if iter_is_object(it) == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "@@iterator did not return an object")),
    )
  }
  let mut k = 0
  let mut loop_guard = 0
  while loop_guard < 1000000 {
    loop_guard = loop_guard + 1
    match iter_step_value(rt, it) {
      Ok(Some(v)) =>
        if has_map {
          let r = match call_value(rt, t, mapfn, [v, VNum(k.to_double())]) {
            Ok(x) => x
            Err(e) => {
              let _ = iter_close(rt, it)
              return Err(e)
            }
          }
          out.push(r)
        } else {
          out.push(v)
        }
      Ok(None) => return Ok(out)
      Err(e) => {
        let _ = iter_close(rt, it)
        return Err(e)
      }
    }
    k = k + 1
  }
  Ok(out)
}

///|
fn c23_norm(i : Int32, n : Int32) -> Int32 {
  let mut r = i
  if r < 0 {
    r = n + r
    if r < 0 {
      r = 0
    }
  }
  if r > n {
    r = n
  }
  r
}

///|
/// Turn an array / array-like / string into a plain Value list by reading
/// `length` and each index through the generic property accessor.
fn c23_to_list(rt : RT, src : Value) -> Result[Array[Value], Flow] {
  let out : Array[Value] = []
  let len_d = match get_value_slot(rt, src, "length") {
    Ok(v) =>
      match to_number_checked(v, rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    Err(e) => return Err(e)
  }
  if is_nan(len_d) || len_d <= 0.0 {
    return Ok(out)
  }
  // 23.2.5.1.3: a Length beyond Int32 cannot be materialised. Returning
  // an empty list keeps every other caller safe; the TypedArray constructor
  // checks the same bound and raises RangeError first.
  if len_d > 2147483647.0 {
    return Ok(out)
  }
  let n = len_d.to_int()
  let mut i = 0
  while i < n {
    // 7.3.19 CreateListFromArrayLike: an abrupt Get(src, Pk) stops the
    // loop immediately; TypedArray.prototype.set has already written the
    // earlier elements, matching "values are set until exception".
    match get_value_slot(rt, src, i.to_string()) {
      Ok(v) => out.push(v)
      Err(e) => return Err(e)
    }
    i = i + 1
  }
  Ok(out)
}

///|
/// 23.2.5.1.3: `new TA({ length: 2**53 })` must fail with RangeError, not
/// overflow an Int32 index and trap in WASM while materialising the list.
fn c23_object_arg_len_too_large(rt : RT, v : Value) -> Bool {
  let n = to_number(get_value_prop(rt, v, "length"), rt)
  is_nan(n) == false && n > 2147483647.0
}

///|
fn c23_call_cmp(
  rt : RT,
  cmpv : Value,
  a : Value,
  b : Value,
) -> Result[Double, Flow] {
  let r = match call_value(rt, VUndefined, cmpv, [a, b]) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let d = match to_number_checked(r, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if is_nan(d) {
    Ok(0.0)
  } else {
    Ok(d)
  }
}

///|
/// 23.1.3.30 requires a STABLE sort (ES2019+). Bottom-up merge sort keeps
/// that property while being O(n log n) instead of the old O(n^2) insertion
/// sort. The quadratic version made
/// test/built-ins/Array/prototype/sort/stability-2048-elements.js perform
/// ~2,000,000 comparator calls; each call_value pushes a fresh function Env
/// and arguments object into the Realm, reaching 1.35 GB and OOM-trapping the
/// whole moon test process (SIGTRAP, CI run 48508680499 batch 49). Merge sort
/// needs ~22k comparisons for the same input.
///
/// `take_left` is true when a <= b; choosing the left run on ties is exactly
/// what makes the merge stable.
fn c23_sort_take_left(
  rt : RT,
  cmpv : Value,
  callable : Bool,
  a : Value,
  b : Value,
) -> Result[Bool, Flow] {
  // 23.1.3.30 SortCompare steps 4-6 / jillclimb
  // array_compare::begin: "Undefined sorts after all defined values
  // without invoking the comparator or performing coercions."
  // `a.cmp(&b)` on the undefined flags maps to: both -> Equal (keep
  // left for stability), left undefined -> Greater (take right),
  // right undefined -> Less (take left).
  if a is VUndefined || b is VUndefined {
    return Ok((a is VUndefined) == false || b is VUndefined)
  }
  if callable {
    let d = match c23_call_cmp(rt, cmpv, a, b) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    Ok(d <= 0.0)
  } else {
    // 23.1.3.30 SortCompare: ToString(x) / ToString(y) are 7.1.17
    // ToPrimitive(hint=string), so an object's own toString/valueOf
    // takes part in the default sort order (S15.4.4.11_A2/A3 family).
    // to_string(VObj) renders "[object Object]" and skips them.
    let sa = match to_string_checked(a, rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let sb = match to_string_checked(b, rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    Ok(c23_str_compare(sa, sb) <= 0)
  }
}

///|
/// 23.2.3.27 %TypedArray%.prototype.sort default comparator: numeric
/// ordering, NOT the string SortCompare of Array.prototype.sort.
fn c23_num_le(a : Double, b : Double) -> Bool {
  let an = a != a
  let bn = b != b
  if an && bn {
    true
  } else if an {
    false
  } else if bn {
    true
  } else {
    a <= b
  }
}

///|
fn c23_sort_take_left_numeric(
  rt : RT,
  cmpv : Value,
  callable : Bool,
  a : Value,
  b : Value,
) -> Result[Bool, Flow] {
  if callable {
    let d = match c23_call_cmp(rt, cmpv, a, b) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    Ok(d <= 0.0)
  } else {
    match (a, b) {
      (VBigInt(x), VBigInt(y)) => Ok(tm_dec_cmp(x, y) <= 0)
      (VNum(x), VNum(y)) =>
        // 23.2.3.27 SortCompare: after the x<y / x>y steps, -0 and +0
        // have dedicated steps (-0 before +0). c23_num_le's `a <= b`
        // is true in BOTH directions because IEEE-754 equates them, so a
        // stable merge kept the input order [0, -0] instead of the
        // required [-0, 0] (sorted-values.js "0s").
        if x == 0.0 && y == 0.0 {
          let xn = spec_is_neg_zero(x)
          let yn = spec_is_neg_zero(y)
          if xn && yn == false {
            Ok(true)
          } else if xn == false && yn {
            Ok(false)
          } else {
            Ok(true)
          }
        } else {
          Ok(c23_num_le(x, y))
        }
      _ => Ok(c23_str_compare(to_string(a, rt), to_string(b, rt)) <= 0)
    }
  }
}

///|
fn c23_sort_numeric(
  rt : RT,
  elems : Array[Value],
  cmpv : Value,
) -> Result[Unit, Flow] {
  let n = elems.length()
  if n < 2 {
    return Ok(())
  }
  let callable = c23_is_callable(cmpv)
  let buf : Array[Value] = []
  let mut i = 0
  while i < n {
    buf.push(elems[i])
    i = i + 1
  }
  let mut w = 1
  while w < n {
    let mut lo = 0
    while lo < n {
      let mid = if lo + w < n { lo + w } else { n }
      let hi = if mid + w < n { mid + w } else { n }
      let mut a = lo
      let mut b = mid
      let mut k = lo
      while k < hi {
        if a < mid && b < hi {
          let left = match
            c23_sort_take_left_numeric(rt, cmpv, callable, elems[a], elems[b]) {
            Ok(__jsmb_v) => __jsmb_v
            Err(__jsmb_e) => return Err(__jsmb_e)
          }
          if left {
            buf[k] = elems[a]
            a = a + 1
          } else {
            buf[k] = elems[b]
            b = b + 1
          }
        } else if a < mid {
          buf[k] = elems[a]
          a = a + 1
        } else {
          buf[k] = elems[b]
          b = b + 1
        }
        k = k + 1
      }
      lo = hi
    }
    let mut t = 0
    while t < n {
      elems[t] = buf[t]
      t = t + 1
    }
    w = w * 2
  }
  Ok(())
}

///|
fn c23_sort(rt : RT, elems : Array[Value], cmpv : Value) -> Result[Unit, Flow] {
  let n = elems.length()
  if n < 2 {
    return Ok(())
  }
  let callable = c23_is_callable(cmpv)
  // Two distinct arrays: `elems` is the source, `buf` receives each merge
  // pass. Copying back after every width keeps memory at O(n) Values.
  let buf : Array[Value] = []
  let mut i = 0
  while i < n {
    buf.push(elems[i])
    i = i + 1
  }
  let mut w = 1
  while w < n {
    let mut lo = 0
    while lo < n {
      let mid = if lo + w < n { lo + w } else { n }
      let hi = if mid + w < n { mid + w } else { n }
      let mut a = lo
      let mut b = mid
      let mut k = lo
      while k < hi {
        if a < mid && b < hi {
          let left = match
            c23_sort_take_left(rt, cmpv, callable, elems[a], elems[b]) {
            Ok(__jsmb_v) => __jsmb_v
            Err(__jsmb_e) => return Err(__jsmb_e)
          }
          if left {
            buf[k] = elems[a]
            a = a + 1
          } else {
            buf[k] = elems[b]
            b = b + 1
          }
        } else if a < mid {
          buf[k] = elems[a]
          a = a + 1
        } else {
          buf[k] = elems[b]
          b = b + 1
        }
        k = k + 1
      }
      lo = hi
    }
    let mut t = 0
    while t < n {
      elems[t] = buf[t]
      t = t + 1
    }
    w = w * 2
  }
  Ok(())
}

///|
fn call_array_method(
  rt : RT,
  this_v : Value,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  // RequireObjectCoercible: a nullish `this` throws before ToObject.
  if is_nullish(this_v) {
    return Err(
      FThrow(
        error_obj(
          rt,
          "TypeError",
          "Array.prototype." + m + " called on null or undefined",
        ),
      ),
    )
  }
  // O, the receiver of every [[Get]] / [[Set]] / [[HasProperty]] below, is
  // the ToObject'd value; it is also the third callback argument.
  let eff_this = ch20_to_object_value(rt, this_v)
  call_array_like_method(rt, eff_this, m, args)
}

///|
/// 23.1.2.1 Array.from ( items [ , mapfn [ , thisArg ] ] ).
/// Full spec path: GetMethod(items, @@iterator), IsConstructor(C),
/// Construct(C) / Construct(C, «len»), CreateDataPropertyOrThrow,
/// Set(A, "length", k, true), and IfAbruptCloseIterator.
fn ch23_array_from(
  rt : RT,
  c : Value,
  src : Value,
  mapfn : Value,
  t : Value,
) -> Result[Value, Flow] {
  let has_map = (mapfn is VUndefined) == false
  if has_map && c23_is_callable(mapfn) == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "Array.from mapfn is not callable")),
    )
  }
  // 7.3.9 GetMethod: GetV on null/undefined is a TypeError.
  if is_undef_or_null(src) {
    return Err(
      FThrow(
        error_obj(rt, "TypeError", "Array.from items is null or undefined"),
      ),
    )
  }
  let boxed = ch20_to_object_value(rt, src)
  let key = to_property_key(VSymbol("Symbol.iterator"), rt)
  let meth = match get_prop_accessor(rt, boxed, key) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let c_is_ctor = is_constructor_value(rt, c) &&
    (c is VNative("Array")) == false
  if is_undef_or_null(meth) == false {
    if c23_is_callable(meth) == false {
      return Err(
        FThrow(error_obj(rt, "TypeError", "@@iterator is not callable")),
      )
    }
    // step 6.a: Construct(C) with NO arguments (iter-cstm-ctor.js).
    let a = if c_is_ctor {
      match construct(rt, c, []) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    } else {
      make_array(rt, [])
    }
    let it = match call_value(rt, boxed, meth, []) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if iter_is_object(it) == false {
      return Err(
        FThrow(
          error_obj(rt, "TypeError", "@@iterator did not return an object"),
        ),
      )
    }
    let mut k = 0
    let mut loop_guard = 0
    while loop_guard < 1000000 {
      loop_guard = loop_guard + 1
      let step = match iter_step_value(rt, it) {
        Ok(x) => x
        Err(e) => {
          let _ = iter_close(rt, it)
          return Err(e)
        }
      }
      let v = match step {
        None => break
        Some(x) => x
      }
      let mapped = if has_map {
        match call_value(rt, t, mapfn, [v, VNum(k.to_double())]) {
          Ok(x) => x
          Err(e) => {
            let _ = iter_close(rt, it)
            return Err(e)
          }
        }
      } else {
        v
      }
      match c25_cdp_checked(rt, a, k.to_string(), mapped) {
        Ok(_) => ()
        Err(e) => {
          // 6.g.x IfAbruptCloseIterator(iterator, defineStatus)
          let _ = iter_close(rt, it)
          return Err(e)
        }
      }
      k = k + 1
    }
    let _ = match array_like_set_throw(rt, a, "length", VNum(k.to_double())) {
      Ok(u) => u
      Err(e) => return Err(e)
    }
    return Ok(a)
  }
  // array-like path (steps 7-19).
  let len = match array_like_len_full(rt, boxed) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // step 12: Construct(C, «len») -- Array.from_forwards-length-*.js
  let a = if c_is_ctor {
    match construct(rt, c, [VNum(len)]) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  } else {
    make_array(rt, [])
  }
  let mut i = 0L
  while i.to_double() < len {
    let v = match array_like_get(rt, boxed, i.to_string()) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let mapped = if has_map {
      match call_value(rt, t, mapfn, [v, VNum(i.to_double())]) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    } else {
      v
    }
    let _ = match c25_cdp_checked(rt, a, i.to_string(), mapped) {
      Ok(u) => u
      Err(e) => return Err(e)
    }
    i = i + 1L
  }
  let _ = match array_like_set_throw(rt, a, "length", VNum(len)) {
    Ok(u) => u
    Err(e) => return Err(e)
  }
  Ok(a)
}

///|
fn call_array_static(
  rt : RT,
  this_v : Value,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if m == "isArray" {
    // 7.2.2 IsArray step 3.a: a revoked Proxy ([[ProxyHandler]] is
    // null) is a TypeError, not `false`. is_array() is a Bool projection
    // used by many non-throwing call sites, so the abrupt is raised at
    // this single `? IsArray(argument)` boundary instead.
    let av = arg(args, 0)
    // 7.2.2 / 10.5.15: IsArray walks the [[ProxyTarget]] chain. A revoked
    // Proxy ANYWHERE in that chain is an abrupt TypeError, not `false`
    // (staging/sm/Array/isArray.js recursive-proxy case).
    let mut cur = av
    let mut hops = 0
    while hops < 64 {
      match cur {
        VObj(cid) =>
          if cid >= 0 && cid < rt.objs.length() &&
            rt.objs[cid].kind == "Proxy" {
            if ch27_is_object(rt.objs[cid].props["_proxy_handler"]) == false {
              return Err(
                FThrow(
                  error_obj(rt, "TypeError", "IsArray on a revoked Proxy"),
                ),
              )
            }
            cur = rt.objs[cid].props["_proxy_target"]
            hops = hops + 1
            continue
          }
        _ => ()
      }
      break
    }
    return Ok(VBool(is_array(rt, av)))
  }
  if m == "of" {
    // 23.1.2.2 Array.of: the this value C is the constructor, and the
    // three observable steps below all use `?` (return-abrupt-from-*).
    let len = args.length()
    let a = if is_constructor_value(rt, this_v) &&
      (this_v is VNative("Array")) == false {
      match construct(rt, this_v, [VNum(len.to_double())]) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    } else {
      make_array(rt, [])
    }
    let mut k = 0
    while k < len {
      let _ = match c25_cdp_checked(rt, a, k.to_string(), args[k]) {
        Ok(u) => u
        Err(e) => return Err(e)
      }
      k = k + 1
    }
    let _ = match array_like_set_throw(rt, a, "length", VNum(len.to_double())) {
      Ok(u) => u
      Err(e) => return Err(e)
    }
    return Ok(a)
  }
  if m == "from" {
    // 23.1.2.1: the receiver C is the constructor. The old branch
    // collected items then made a plain Array, dropping Construct(C),
    // CreateDataPropertyOrThrow and Set(A,"length",k,true).
    return ch23_array_from(rt, this_v, arg(args, 0), arg(args, 1), arg(args, 2))
  }
  not_impl(rt, "Array." + m)
}

// ---------------------------------------------------------------------------
// 23.2 TypedArray.

///|
fn ta_ctor(name : String) -> Bool {
  name == "Int8Array" ||
  name == "Uint8Array" ||
  name == "Uint8ClampedArray" ||
  name == "Int16Array" ||
  name == "Uint16Array" ||
  name == "Int32Array" ||
  name == "Uint32Array" ||
  name == "Float16Array" ||
  name == "Float32Array" ||
  name == "Float64Array" ||
  name == "BigInt64Array" ||
  name == "BigUint64Array"
}

///|
fn ta_bpe(kind : String) -> Int32 {
  if kind == "Int8Array" || kind == "Uint8Array" || kind == "Uint8ClampedArray" {
    1
  } else if kind == "Int16Array" || kind == "Uint16Array" ||
    kind == "Float16Array" {
    2
  } else if kind == "Int32Array" ||
    kind == "Uint32Array" ||
    kind == "Float32Array" {
    4
  } else {
    8
  }
}

///|
fn ta_signed(kind : String) -> Bool {
  kind == "Int8Array" || kind == "Int16Array" || kind == "Int32Array"
}

// Int64-safe integer conversions. The shared `floor_d`/`to_uint32` go through
// 32-bit `Int` and truncate values >= 2^31, which corrupts Uint32/Int32 typed
// array elements (e.g. 4294967295). These local helpers use `Int64` flooring.

///|
fn c23_floor(d : Double) -> Double {
  let i = d.to_int64()
  let f = i.to_double()
  if d < f {
    f - 1.0
  } else {
    f
  }
}

///|
fn c23_ceil(d : Double) -> Double {
  let i = d.to_int64()
  let f = i.to_double()
  if d > f {
    f + 1.0
  } else {
    f
  }
}

///|
fn c23_mod_u(x : Double, m : Double) -> Double {
  x - m * c23_floor(x / m)
}

///|
/// 7.1.7 ToUint32 as a Double, correct for the whole 32-bit range.
fn c23_to_uint32(v : Value, rt : RT) -> Double {
  let d = to_number(v, rt)
  if is_nan(d) || d == inf() || d == 0.0 - inf() || d == 0.0 {
    return 0.0
  }
  let t = if d < 0.0 { c23_ceil(d) } else { c23_floor(d) }
  c23_mod_u(t, 4294967296.0)
}

///|
fn c23_to_int32(v : Value, rt : RT) -> Int32 {
  let u = c23_to_uint32(v, rt)
  let s = if u >= 2147483648.0 { u - 4294967296.0 } else { u }
  s.to_int()
}

///|
/// 23.2.5 numeric element conversion: round/convert then store.
fn ta_convert(rt : RT, kind : String, v : Value) -> Value {
  if kind == "Int8Array" {
    VNum(to_int8(v, rt).to_double())
  } else if kind == "Uint8Array" {
    VNum(to_uint8(v, rt).to_double())
  } else if kind == "Uint8ClampedArray" {
    VNum(to_uint8_clamp(v, rt).to_double())
  } else if kind == "Int16Array" {
    VNum(to_int16(v, rt).to_double())
  } else if kind == "Uint16Array" {
    VNum(to_uint16(v, rt).to_double())
  } else if kind == "Int32Array" {
    VNum(c23_to_int32(v, rt).to_double())
  } else if kind == "Uint32Array" {
    VNum(c23_to_uint32(v, rt))
  } else if kind == "Float16Array" {
    VNum(f16_decode_bits(f16_encode_bits(to_number(v, rt))))
  } else if kind == "Float32Array" {
    // 23.2.5.1.1: the ContentType is binary32, so the stored value must
    // be IEEE-754 rounded to the nearest float32. Views without a real
    // Data Block keep `elems` as the read authority, so an unrounded
    // Double here leaks out of `new Float32Array([2147483647])[0]` and
    // out of map/set results (2147483647 -> 2147483648). Reuse the same
    // encode/decode pair that dv_write_f32 / dv_read_f32 use.
    let b = f32_encode_bytes(to_number(v, rt))
    VNum(f32_decode_bytes(b[0], b[1], b[2], b[3]))
  } else if kind == "Float64Array" {
    VNum(to_number(v, rt))
  } else {
    // 23.2.6 ToBigInt64 / ToBigUint64: EVERY stored element of a BigInt
    // view is a BigInt, and reads yield BigInt (not Number). Storing a
    // VNum here made `new BigInt64Array([1,2])[0]` return 1 instead of
    // 1n and broke the BigInt variants of every 23.2.3 method.
    // dv_big_wrap applies the exact modulo-2^64 wrap.
    match dv_big_wrap(v, rt) {
      Ok(n) =>
        if kind == "BigUint64Array" {
          VBigInt(dv_u64_text(n))
        } else {
          VBigInt(n.to_string())
        }
      Err(_) => VBigInt("0")
    }
  }
}

///|
/// 10.4.5.9 IntegerIndexedElementSet / 23.2.5.1.1: the ONLY abrupt-aware
/// numeric conversion channel for a TypedArray element write. ToNumber /
/// ToBigInt (and their ToPrimitive step) run exactly once, and a user
/// valueOf / toString / @@toPrimitive completion propagates instead of
/// being silently collapsed into NaN or 0n.
fn ta_checked_convert(rt : RT, kind : String, v : Value) -> Result[Value, Flow] {
  if ta_content_is_big(kind) {
    // IsBigIntElementType: a Number or Symbol is rejected BEFORE the
    // ToBigInt conversion (23.2.3.30 Set(..., true) semantics).
    match v {
      VNum(_) | VSymbol(_) =>
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "cannot store a Number/Symbol in a BigInt view",
            ),
          ),
        )
      _ => ()
    }
    let p = match ch21_bigint_value(rt, v) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(ta_convert(rt, kind, p))
  }
  // 7.1.4 ToNumber rejects Symbol/BigInt with TypeError and propagates
  // abrupt ToPrimitive completions from objects.
  let d = match to_number_checked(v, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  Ok(ta_convert(rt, kind, VNum(d)))
}

///|
/// Create a TypedArray object of `kind` from a list of raw Values.
fn ta_make(rt : RT, kind : String, vals : Array[Value]) -> Value {
  let id = new_obj(rt, kind, proto_of(rt, kind))
  let bpe = ta_bpe(kind)
  let mut i = 0
  while i < vals.length() {
    rt.objs[id].elems.push(ta_convert(rt, kind, vals[i]))
    i = i + 1
  }
  set_prop(rt, id, "_byteLength", VNum((vals.length() * bpe).to_double()))
  set_prop(rt, id, "_byteOffset", VNum(0.0))
  VObj(id)
}

///|
/// Read one element (as Value) from a backing ArrayBuffer, little-endian.
fn ta_read_elem(rt : RT, kind : String, bufid : Int32, off : Int32) -> Value {
  if kind == "Float16Array" {
    VNum(dv_read_f16(rt, bufid, off, true))
  } else if kind == "Float32Array" {
    VNum(dv_read_f32(rt, bufid, off, true))
  } else if kind == "Float64Array" {
    VNum(dv_read_f64(rt, bufid, off, true))
  } else if kind == "BigInt64Array" || kind == "BigUint64Array" {
    // 23.2.6: GetValueFromBuffer with type BigInt64/BigUint64 yields a
    // BigInt, not a Number. Reading it back as VNum made
    // filter/BigInt/values-are-not-cached.js compare 42 against 42n.
    let mut iv : Int64 = 0L
    let mut j = 0
    while j < 8 {
      iv = iv | (ab_get_byte(rt, bufid, off + j).to_int64() << (j * 8))
      j = j + 1
    }
    // 23.2.6 GetValueFromBuffer: BigUint64 is UNSIGNED. The raw Int64
    // bit pattern must be projected through dv_u64_text, otherwise
    // negative bit patterns decode as -5 instead of 2^64-5 and the
    // Atomics good-views assertions see a stale signed text.
    if kind == "BigUint64Array" {
      VBigInt(dv_u64_text(iv))
    } else {
      VBigInt(ch21_int64_to_radix(iv, 10))
    }
  } else {
    let bpe = ta_bpe(kind)
    let u = dv_read_uint(rt, bufid, off, bpe, true)
    let val = if ta_signed(kind) { dv_sign_extend(u, bpe) } else { u }
    VNum(val)
  }
}

///|
/// 7.1.21 ToIndex with the 7.1.4 abrupt channel. `to_integer` silently
/// swallows getter / valueOf / toString completions and folds infinity, so
/// EVERY buffer-view constructor boundary must use this instead. Values
/// above Int32 range cannot possibly fit in a Data Block and are RangeError
/// by ToIndex (or by the length check that follows).
fn ta_to_index(v : Value, rt : RT) -> Result[Int32, Flow] {
  let d = match to_number_checked(v, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // 7.1.21: ToIndex = ToIntegerOrInfinity THEN reject <0 / >2^53-1.
  // NaN becomes +0 (valid); negative FRACTIONS (-0.1, -0.99999) truncate
  // to -0 and are therefore valid index 0. Checking `d < 0` before the
  // truncation broke the whole `toindex-byteoffset` positive family.
  if is_nan(d) {
    return Ok(0)
  }
  if d > 2147483647.0 {
    return Err(FThrow(error_obj(rt, "RangeError", "Invalid typed array index")))
  }
  let i = d.to_int()
  if i < 0 {
    return Err(FThrow(error_obj(rt, "RangeError", "Invalid typed array index")))
  }
  Ok(i)
}

///|
/// 23.2.5.1.3 InitializeTypedArrayFromArrayBuffer. The old `Value`-only
/// implementation clamped negative / out-of-range offsets and lengths to
/// zero and used the non-abrupt `to_integer`, which swallowed ToPrimitive
/// completions: every `byteoffset-to-number-throws`,
/// `byteoffset-is-negative-throws`, `detachedbuffer` negative test saw no
/// exception at all. Now all spec-ordered checks are Result-carrying.
fn ta_from_buffer(
  rt : RT,
  kind : String,
  bid : Int32,
  args : Array[Value],
) -> Result[Value, Flow] {
  let bpe = ta_bpe(kind)
  let mut byteoff = 0
  if args.length() > 1 && (arg(args, 1) is VUndefined) == false {
    byteoff = match ta_to_index(arg(args, 1), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  }
  // 22.2.4.5 steps 6-9: ToIndex(byteOffset) -> (step 7) alignment
  // RangeError -> (step 8.a) ToIndex(length) -> (step 9) IsDetachedBuffer
  // TypeError. A detached buffer with an UNALIGNED offset must still throw
  // RangeError, and a length coercion hook that detaches must surface the
  // TypeError instead of a stale-length view.
  if byteoff % bpe != 0 {
    return Err(
      FThrow(error_obj(rt, "RangeError", "byteOffset not element-aligned")),
    )
  }
  let tracking = arg(args, 2) is VUndefined
  let mut length = 0
  if tracking == false {
    length = match ta_to_index(arg(args, 2), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  }
  if ab_is_detached(rt, bid) {
    return Err(FThrow(error_obj(rt, "TypeError", "detached buffer")))
  }
  let blen = ab_size(rt, bid)
  if byteoff > blen {
    return Err(FThrow(error_obj(rt, "RangeError", "byteOffset out of bounds")))
  }
  if tracking {
    // 23.2.5.1.3: a LENGTH-TRACKING view over a RESIZABLE ArrayBuffer
    // derives [[ArrayLength]] from
    // floor((bufferByteLength - byteOffset) / elementSize) and does NOT
    // require byteLength to be element-size aligned. Only fixed-length
    // buffers keep the alignment invariant (Node v24: a 10-byte RAB
    // yields Float64Array length 1). `_maxByteLength` marks a RAB.
    let resizable = get_prop(rt, bid, "_maxByteLength") is VNum(_)
    if resizable == false && (blen - byteoff) % bpe != 0 {
      return Err(
        FThrow(error_obj(rt, "RangeError", "buffer length not element-aligned")),
      )
    }
    length = (blen - byteoff) / bpe
  } else {
    // Step 9 (IsDetachedBuffer) and ToIndex(length) already ran above.
    if length > (blen - byteoff) / bpe {
      return Err(
        FThrow(error_obj(rt, "RangeError", "typed array length out of bounds")),
      )
    }
  }
  let vals : Array[Value] = []
  let mut i = 0
  while i < length {
    vals.push(ta_read_elem(rt, kind, bid, byteoff + i * bpe))
    i = i + 1
  }
  let v = ta_make(rt, kind, vals)
  let vid = obj_id_of(v)
  set_prop(rt, vid, "_byteOffset", VNum(byteoff.to_double()))
  set_prop(rt, vid, "_byteLength", VNum((length * bpe).to_double()))
  set_prop(rt, vid, "_buf", VNum(bid.to_double()))
  set_prop(rt, vid, "_tracking", VBool(tracking))
  Ok(v)
}

///|
fn new_typed_array(
  rt : RT,
  kind : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if args.length() == 0 {
    return Ok(ta_make(rt, kind, []))
  }
  let a0 = args[0]
  // 7.1.4 ToNumber(Symbol) / ToNumber(BigInt) throws TypeError, and
  // 23.2.5.1 step 6.c.ii applies ToIndex(firstArgument) BEFORE
  // AllocateTypedArray / GetPrototypeFromConstructor. Without this check
  // `Reflect.construct(Int8Array, [Symbol()], newTarget)` silently created
  // a zero-length view instead of throwing.
  match a0 {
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
  match a0 {
    // 23.2.5.1 step 6.c.ii: when firstArgument is NOT an Object,
    // AllocateTypedArray applies ToIndex to it. Strings / booleans /
    // null / undefined are lengths, NOT array-like sources
    // (length-arg/toindex-length.js "string '0'").
    VNum(_) | VStr(_) | VBool(_) | VNull | VUndefined => {
      let n = match ta_to_index(a0, rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if n < 0 {
        return Err(
          FThrow(error_obj(rt, "RangeError", "Invalid typed array length")),
        )
      }
      let vals : Array[Value] = []
      let mut i = 0
      while i < n {
        vals.push(VNum(0.0))
        i = i + 1
      }
      Ok(ta_make(rt, kind, vals))
    }
    VObj(bid) => {
      let bk = rt.objs[bid].kind
      if bk == "ArrayBuffer" || bk == "SharedArrayBuffer" {
        ta_from_buffer(rt, kind, bid, args)
      } else {
        // 23.2.5.1.3/.4/.5: GetMethod(@@iterator), IterableToList or
        // CreateListFromArrayLike, then Set per element (abrupt-aware).
        ta_from_object_arg(rt, kind, a0)
      }
    }
    // 23.2.5.1.3/.4/.5: a FUNCTION is an object argument too. Falling
    // through to an empty view skipped GetMethod(@@iterator) entirely, so
    // `var obj = function(){}; obj[Symbol.iterator] = {}; new TA(obj)`
    // did not throw (ctors/object-arg/iterator-not-callable-throws.js).
    VFunc(_) | VNative(_) => ta_from_object_arg(rt, kind, a0)
    _ => Ok(ta_make(rt, kind, []))
  }
}

///|

///|
/// 23.2.4.3 / 23.2.4.4: the static factory layer owns Construct and Set
/// semantics; `kind` is only the intrinsic fallback name for %TypedArray%.
fn call_ta_static(
  rt : RT,
  this_v : Value,
  kind : String,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  call_ta_from_of(rt, this_v, kind, m, args)
}

///|
/// 23.2.5.1.2 / 24.1.1.5: encode the current integer-indexed elements into
/// their Data Block in little-endian order. A view created from an iterable
/// or a length owns a real ArrayBuffer; materialising it lazily is only
/// correct if `.buffer` observes the element bits (NaN payload preservation
/// in `set/bit-precision.js`, `makeArrayBuffer` constructor arguments, …).
fn ta_write_one(
  rt : RT,
  kind : String,
  bid : Int32,
  off : Int32,
  v : Value,
) -> Unit {
  let bpe = ta_bpe(kind)
  if kind == "Float16Array" {
    dv_write_f16(rt, bid, off, true, to_number(v, rt))
  } else if kind == "Float32Array" {
    dv_write_f32(rt, bid, off, true, to_number(v, rt))
  } else if kind == "Float64Array" {
    dv_write_f64(rt, bid, off, true, to_number(v, rt))
  } else if kind == "BigInt64Array" || kind == "BigUint64Array" {
    let iv = match v {
      VBigInt(t) => ch21_int64_of_str(t)
      x => to_number(x, rt).to_int64()
    }
    let mut j = 0
    while j < 8 {
      let b = ((iv >> (j * 8)) & (255).to_int64()).to_int()
      ab_set_byte(rt, bid, off + j, b)
      j = j + 1
    }
  } else {
    dv_write_uint(rt, bid, off, bpe, true, to_number(v, rt))
  }
}

///|
/// 6.2.9 / 23.2.5: write ONE element of a view back into its
/// [[ViewedArrayBuffer]] at the view's byte offset. Every in-place mutation
/// path (index [[Set]], set, fill, reverse, copyWithin, sort) calls this so
/// the Data Block is the single source of truth and a later view over the
/// same buffer observes the write.
fn ta_sync_elem(rt : RT, tid : Int32, idx : Int32) -> Unit {
  if tid < 0 || tid >= rt.objs.length() {
    return
  }
  let kind = rt.objs[tid].kind
  if is_ta_kind(kind) == false || idx < 0 || idx >= rt.objs[tid].elems.length() {
    return
  }
  let bid = match get_prop(rt, tid, "_buf") {
    VNum(d) => d.to_int()
    _ => return
  }
  if ab_is_detached(rt, bid) {
    return
  }
  let off = match get_prop(rt, tid, "_byteOffset") {
    VNum(d) => d.to_int()
    _ => 0
  }
  let bp = ta_bpe(kind)
  let at = off + idx * bp
  if at + bp > ab_size(rt, bid) {
    return
  }
  ta_write_one(rt, kind, bid, at, rt.objs[tid].elems[idx])
}

///|
fn ta_sync_buffer(
  rt : RT,
  kind : String,
  bid : Int32,
  elems : Array[Value],
) -> Unit {
  let bpe = ta_bpe(kind)
  let mut i = 0
  while i < elems.length() {
    ta_write_one(rt, kind, bid, i * bpe, elems[i])
    i = i + 1
  }
}

///|
/// 23.2.5.1.4 / 6.2.9.5.2: the ONLY source of a TypedArray view's length.
/// A view created without an explicit length is length-tracking, so its
/// length is re-derived from [[ViewedArrayBuffer]]'s current byte length on
/// every method entry; a fixed-length view whose backing buffer has shrunk
/// below its byte offset + byte length is out of bounds and behaves as
/// detached (length 0). Views constructed from an iterable or a number own
/// no `_buf` and keep their element array as the store.
fn ta_view_len(rt : RT, tid : Int32) -> Int32 {
  if tid < 0 || tid >= rt.objs.length() {
    return 0
  }
  let kind = rt.objs[tid].kind
  if is_ta_kind(kind) == false || kind == "TypedArray" {
    return rt.objs[tid].elems.length()
  }
  let bpe = ta_bpe(kind)
  if bpe <= 0 {
    return rt.objs[tid].elems.length()
  }
  match get_prop(rt, tid, "_buf") {
    VNum(d) => {
      let bid = d.to_int()
      if ab_is_detached(rt, bid) {
        return 0
      }
      let off = match get_prop(rt, tid, "_byteOffset") {
        VNum(x) => x.to_int()
        _ => 0
      }
      let blen = ab_size(rt, bid)
      let tracking = match get_prop(rt, tid, "_tracking") {
        VBool(b) => b
        _ => false
      }
      if tracking {
        let t = (blen - off) / bpe
        if t < 0 {
          0
        } else {
          t
        }
      } else {
        let fixed = rt.objs[tid].elems.length()
        if blen < off + fixed * bpe {
          0
        } else {
          fixed
        }
      }
    }
    _ => rt.objs[tid].elems.length()
  }
}

///|
/// Refresh the element cache when the derived length changed (a resize or
/// grow/shrink happened since the last method entry). Growing reads the new
/// bytes through the same little-endian decoder used at construction, so
/// NaN payloads and BigInt content types stay exact. Writes to the cache
/// are untouched while the length is stable.
fn ta_resync_view(rt : RT, tid : Int32) -> Unit {
  if tid < 0 || tid >= rt.objs.length() {
    return
  }
  // Only views built by ta_from_buffer carry `_tracking`; every other
  // creation path (ta_make, species create, lazy `.buffer` materialise)
  // keeps its element array as the store and must not be re-derived here.
  if (get_prop(rt, tid, "_tracking") is VBool(_)) == false {
    return
  }
  // 23.2.5.1.4: a FIXED-length view whose Data Block shrank below
  // byteOffset + [[ArrayLength]]*BPE is out-of-bounds, but its
  // [[ArrayLength]] must NOT be re-derived to 0. ValidateTypedArray
  // (ta_view_oob at the method-dispatch entry) throws TypeError on every
  // method call; the four inherited getters read web-reality zeros via
  // ta_view_len instead. Collapsing elems here would make ta_view_oob
  // see `ab_size < off + 0` == false and silently turn the OOB view into
  // a normal empty array (resizable-buffer.js across 20+ methods).
  let tracking_now = get_prop(rt, tid, "_tracking") is VBool(true)
  if tracking_now == false && ta_view_oob(rt, tid) {
    return
  }
  let want = ta_view_len(rt, tid)
  let mut cur = rt.objs[tid].elems.length()
  if want == cur {
    return
  }
  let kind = rt.objs[tid].kind
  let bpe = ta_bpe(kind)
  let mut bid = -1
  let mut off = 0
  match get_prop(rt, tid, "_buf") {
    VNum(d) => bid = d.to_int()
    _ => ()
  }
  match get_prop(rt, tid, "_byteOffset") {
    VNum(d) => off = d.to_int()
    _ => ()
  }
  while cur < want {
    rt.objs[tid].elems.push(ta_read_elem(rt, kind, bid, off + cur * bpe))
    cur = cur + 1
  }
  while cur > want {
    let _ = rt.objs[tid].elems.pop()
    cur = cur - 1
  }
}

///|
/// 10.4.5.6 [[Get]] / 10.4.5.7: an integer index outside the CURRENT view
/// length (buffer shrunk or detached mid-iteration) reads as undefined.
/// TypedArray.prototype.reduce captures [[ArrayLength]] once and keeps
/// calling the callback for every k < len; the value itself must come from
/// this boundary instead of the stale element cache.
fn ta_elem_at(rt : RT, tid : Int32, idx : Int32) -> Value {
  if tid < 0 || tid >= rt.objs.length() || idx < 0 {
    return VUndefined
  }
  // 10.4.5.6: the view length is derived from the Data Block on EVERY
  // read. Re-sync the element cache first so a resize between iterations
  // is immediately observable (grow → new bytes, shrink → undefined).
  ta_resync_view(rt, tid)
  if idx >= ta_view_len(rt, tid) || idx >= rt.objs[tid].elems.length() {
    return VUndefined
  }
  // 10.4.5.6: [[Get]] reads from [[ViewedArrayBuffer]]'s Data Block, not
  // from a per-view element cache. ta_resync_view only fixes the LENGTH,
  // so a same-length write by another view over the same buffer would
  // otherwise stay invisible (BigUint64Array bit tricks over a
  // Float64Array buffer). Views without a real buffer keep their elems.
  let bid = match get_prop(rt, tid, "_buf") {
    VNum(d) => d.to_int()
    _ => -1
  }
  // 10.4.5.6: every view with a real Data Block decodes the CURRENT
  // bytes on each [[Get]]. Restricting this to float views made cross-view
  // writes invisible for integer views (28 CI regressions); keeping the
  // cache as authority made Atomics/sort see stale values (42 regressions).
  // The cache is only a mirror: refresh it from the decoded value so all
  // in-place algorithms share one source of truth.
  let kind = rt.objs[tid].kind
  if bid >= 0 && ab_is_detached(rt, bid) == false {
    let off = match get_prop(rt, tid, "_byteOffset") {
      VNum(d) => d.to_int()
      _ => 0
    }
    let bpe = ta_bpe(kind)
    let at = off + idx * bpe
    if at + bpe <= ab_size(rt, bid) {
      let v = ta_read_elem(rt, kind, bid, at)
      rt.objs[tid].elems[idx] = v
      return v
    }
  }
  rt.objs[tid].elems[idx]
}

///|
fn call_ta_method(
  rt : RT,
  this_v : Value,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  let tid = obj_id_of(this_v)
  // 23.2.3.33 get %TypedArray%.prototype [ @@toStringTag ]: a BRAND-ONLY
  // getter. When `getter()` is invoked as a plain function the this value
  // is not an Object; the spec returns undefined, NOT a TypeError. This
  // branch must precede the generic receiver check below.
  if m == "Symbol.toStringTag" {
    if tid < 0 {
      return Ok(VUndefined)
    }
    let gkind = rt.objs[tid].kind
    if is_ta_kind(gkind) == false ||
      gkind == "TypedArray" ||
      tid == proto_of(rt, gkind) {
      return Ok(VUndefined)
    }
    return Ok(VStr(gkind))
  }
  if tid < 0 {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "TypedArray method called on incompatible receiver",
        ),
      ),
    )
  }
  let kind = rt.objs[tid].kind
  // 23.2.5.1.1 ValidateTypedArray: EVERY %TypedArray%.prototype method
  // (not only the ext-method layer) requires [[TypedArrayName]] /
  // [[ViewedArrayBuffer]]. Without this brand check, `TypedArray.prototype.map.call({})`
  // created a zero-length view instead of throwing TypeError
  // (invoked-as-method.js / not-typedarray-object.js families).
  if is_ta_kind(kind) == false ||
    kind == "TypedArray" ||
    tid == proto_of(rt, kind) {
    let msg = if m == "byteLength" ||
      m == "byteOffset" ||
      m == "length" ||
      m == "buffer" {
      "TypedArray.prototype getter requires a TypedArray receiver"
    } else {
      "TypedArray method called on incompatible receiver"
    }
    return Err(FThrow(error_obj(rt, "TypeError", msg)))
  }
  // 23.2.5.1.1 / 25.1: accessMode=write rejects an immutable Data
  // Block at METHOD ENTRY, before any ToNumber / ToBigInt of arguments
  // (immutable-buffer.js asserts `calls === []`). The mutating methods
  // in this layer are fill / reverse / sort; `set` and the species
  // methods have their own ValidateTypedArray(write) channels.
  if m == "fill" || m == "reverse" || m == "sort" {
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
  // 23.2.5.1.1: ValidateTypedArray rejects an out-of-bounds view at
  // method entry. The four inherited getters use web-reality zeros
  // instead, and @@toStringTag is a brand-only getter.
  let is_view_getter = m == "byteLength" ||
    m == "byteOffset" ||
    m == "length" ||
    m == "buffer" ||
    m == "Symbol.toStringTag"
  // 23.2.3.29 subarray uses TypedArrayGetLengthOrOutOfBounds instead of
  // ValidateTypedArray: an OOB receiver yields length 0 and the parameter
  // coercion hooks may grow the buffer back in bounds (coerced-*-grow.js).
  if is_view_getter == false && m != "subarray" && ta_view_oob(rt, tid) {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "Cannot operate on an out-of-bounds TypedArray",
        ),
      ),
    )
  }
  // 23.2.5.1.4: re-derive the view length before ANY algorithm or getter
  // reads it, so a resize between calls is observable exactly as specified.
  ta_resync_view(rt, tid)
  // 23.2.4.1: the species channel and its ordered validation boundary own
  // these five algorithms; every other method keeps the cached view store.
  if m == "slice" ||
    m == "subarray" ||
    m == "map" ||
    m == "filter" ||
    m == "set" {
    return call_ta_species_method(rt, this_v, kind, tid, m, args)
  }
  let elems = rt.objs[tid].elems
  let n = elems.length()
  // 23.2.5 getters on %TypedArray%.prototype. View state lives in hidden
  // slots on the instance; these are inherited accessors, not own data
  // properties (propertyHelper.js requires `.get` to be callable).
  // 23.2.5.1.3 / 10.4.5: a receiver WITHOUT [[ViewedArrayBuffer]] MUST
  // throw TypeError. That includes %TypedArray%.prototype itself (whose
  // kind string also ends in "Array") and every ordinary value. Without
  // this full brand check, propertyHelper.js `_isTypedArray` misclassifies
  // a plain Array as a TypedArray and rejects a genuine configurable
  // index deletion with "Expected TypedArray index deletion to be ignored".
  if (m == "byteLength" || m == "byteOffset" || m == "length" || m == "buffer") &&
    (is_ta_kind(kind) == false || kind == "TypedArray") {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "TypedArray.prototype getter requires a TypedArray receiver",
        ),
      ),
    )
  }
  if m == "byteLength" || m == "length" {
    // 23.2.5.1.4 get byteLength / 23.2.5.1.5 get length: both derive
    // from TypedArrayByteLength / TypedArrayLength, which are 0 for a
    // detached or out-of-bounds view and re-derived from the Data Block
    // for a length-tracking view. The cached `_byteLength` is NOT a
    // source of truth after a resize.
    let len = ta_view_len(rt, tid)
    return Ok(
      VNum(
        (if m == "byteLength" { len * ta_bpe(kind) } else { len }).to_double(),
      ),
    )
  }
  if m == "byteOffset" {
    // 23.2.5.1.3: IsDetachedBuffer(buffer) OR IsViewOutOfBounds(view)
    // → return 0 (web-reality alignment). ta_view_oob also covers the
    // RAB-shrink case for both length-tracking and fixed views.
    if ta_view_oob(rt, tid) {
      return Ok(VNum(0.0))
    }
    match get_prop(rt, tid, "_buf") {
      VNum(d) => if ab_is_detached(rt, d.to_int()) { return Ok(VNum(0.0)) }
      _ => ()
    }
    return Ok(
      match get_prop(rt, tid, "_byteOffset") {
        VNum(d) => VNum(d)
        _ => VNum(0.0)
      },
    )
  }
  if m == "buffer" {
    // 23.2.5.1.2 get buffer: a view created from an iterable/length still
    // owns a real Data Block. Materialise it lazily so ordinary typed arrays
    // pay no allocation; `$DETACHBUFFER(sample.buffer)` then observes the
    // same object the view validates against.
    match get_prop(rt, tid, "_buf") {
      VNum(d) => {
        // A lazily materialised buffer must reflect every in-place write to
        // the view since the last `.buffer` observation.
        if !ab_is_detached(rt, d.to_int()) {
          ta_sync_buffer(rt, kind, d.to_int(), elems)
        }
        return Ok(VObj(d.to_int()))
      }
      _ => ()
    }
    let bid = ab_new(rt, n * ta_bpe(kind))
    ta_sync_buffer(rt, kind, bid, elems)
    set_prop(rt, tid, "_buf", VNum(bid.to_double()))
    return Ok(VObj(bid))
  }
  if m == "keys" || m == "values" || m == "entries" {
    // 23.2.5.1.1 / 22.2.3.5.1 ValidateTypedArray: the receiver must own
    // a [[TypedArrayName]] slot AND its [[ViewedArrayBuffer]] must not be
    // detached. Registering these three methods without the brand check
    // turned six previously-green `this-is-not-typedarray-instance` /
    // `detached-buffer` self-tests into false passes.
    if is_ta_kind(kind) == false {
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
    let out : Array[Value] = []
    let mut i = 0
    while i < n {
      if m == "keys" {
        out.push(VNum(i.to_double()))
      } else if m == "values" {
        out.push(ta_elem_at(rt, tid, i))
      } else {
        let pair : Array[Value] = [VNum(i.to_double()), ta_elem_at(rt, tid, i)]
        out.push(make_array(rt, pair))
      }
      i = i + 1
    }
    return Ok(ch27_make_live_iterator(rt, out, tid, "ta:" + m, "ArrayIterator"))
  }
  if m == "fill" {
    // 23.2.3.9: ToIntegerOrInfinity(start/end) precedes the value
    // conversion; only then is ToNumber / ToBigInt(value) performed.
    let start = c23_norm(
      match ta_to_int(rt, arg(args, 1)) {
        Ok(x) => x
        Err(e) => return Err(e)
      },
      n,
    )
    let end = if args.length() > 2 && (arg(args, 2) is VUndefined) == false {
      c23_norm(
        match ta_to_int(rt, args[2]) {
          Ok(x) => x
          Err(e) => return Err(e)
        },
        n,
      )
    } else {
      n
    }
    let v = match ta_checked_convert(rt, kind, arg(args, 0)) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    // 23.2.3.9: revalidate the TypedArray AFTER the observable
    // coercions. A valueOf hook may detach the buffer or resize it out
    // of bounds (coerced-*-detach.js, coerced-value-start-end-resize.js).
    if ta_view_oob(rt, tid) {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Cannot operate on a detached or out-of-bounds TypedArray",
          ),
        ),
      )
    }
    let mut i = start
    while i < end {
      elems[i] = v
      ta_sync_elem(rt, tid, i)
      i = i + 1
    }
    return Ok(this_v)
  }
  if m == "forEach" {
    let cb = arg(args, 0)
    // 23.2.3.7: thisArg is the callback's this value; reduce/reduceRight
    // deliberately keep undefined, so only this method consumes args[1].
    let this_arg = arg(args, 1)
    let mut i = 0
    while i < n {
      let _ = match
        call_value(rt, this_arg, cb, [
          ta_elem_at(rt, tid, i),
          VNum(i.to_double()),
          this_v,
        ]) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
      i = i + 1
    }
    return Ok(VUndefined)
  }
  if m == "reduce" {
    let cb = arg(args, 0)
    // 22.1.3.19 step 3 precedes the len == 0 / initialValue check.
    // Not going through call_value avoids the wrong abrupt shape for
    // reduce() / reduce(undefined) / reduce(null) / reduce({}) / ...
    if is_callable(cb) == false {
      return Err(
        FThrow(error_obj(rt, "TypeError", "Reduce: callback is not callable")),
      )
    }
    let mut acc = VUndefined
    let mut i = 0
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
      acc = ta_elem_at(rt, tid, 0)
      i = 1
    }
    while i < n {
      let r = match
        call_value(rt, VUndefined, cb, [
          acc,
          ta_elem_at(rt, tid, i),
          VNum(i.to_double()),
          this_v,
        ]) {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      acc = r
      i = i + 1
    }
    return Ok(acc)
  }
  if m == "join" || m == "toString" {
    // 23.1.3.13 step 4: separator === undefined means the default ","
    // even when the argument was passed explicitly; null must still be
    // ToString'd into "null".
    let sep = if m == "join" &&
      args.length() > 0 &&
      (args[0] is VUndefined) == false {
      match to_string_checked(args[0], rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    } else {
      ","
    }
    let mut out = ""
    let mut i = 0
    while i < n {
      if i > 0 {
        out = out + sep
      }
      // 23.1.3.13: undefined / null elements use the EMPTY string;
      // to_string(VUndefined) would emit the literal "undefined" for a
      // detached or out-of-bounds view (detached-buffer-during-*.js).
      let ev = ta_elem_at(rt, tid, i)
      if (ev is VUndefined) == false && (ev is VNull) == false {
        out = out + to_string(ev, rt)
      }
      i = i + 1
    }
    return Ok(VStr(out))
  }
  if m == "indexOf" {
    let target = arg(args, 0)
    // 23.2.3.13 step 4: len = 0 returns -1 BEFORE
    // ToIntegerOrInfinity(fromIndex), so the coercion hook is never called.
    if n == 0 {
      return Ok(VNum(-1.0))
    }
    let from_arg = if args.length() > 1 && (arg(args, 1) is VUndefined) == false {
      match ta_from_index_double(rt, args[1]) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    } else {
      0.0
    }
    // 23.2.3.13 step 6: +infinity starts beyond the captured length, so
    // no element is scanned; -infinity starts at 0. ToIntegerOrInfinity
    // must not be folded to 0 (to_integer_checked's Int32 projection).
    if from_arg == inf() {
      return Ok(VNum(-1.0))
    }
    let mut from = if from_arg == 0.0 - inf() { 0 } else { from_arg.to_int() }
    if from < 0 {
      from = n + from
      if from < 0 {
        from = 0
      }
    }
    // align-detached-buffer-semantics-with-web-reality: after the
    // fromIndex hook detaches, every HasProperty(O, k) is false → -1.
    match get_prop(rt, tid, "_buf") {
      VNum(d) => if ab_is_detached(rt, d.to_int()) { return Ok(VNum(-1.0)) }
      _ => ()
    }
    // 23.2.5.1.4: a fromIndex hook may SHRINK the resizable buffer.
    // ta_view_oob distinguishes fixed-length (byteOffset + len*BPE >
    // block size => OOB => -1) from length-tracking (re-derived length,
    // normal scan). coerced-searchelement-fromindex-shrink.js asserts both.
    if ta_view_oob(rt, tid) {
      return Ok(VNum(-1.0))
    }
    let mut found = -1
    let mut i = from
    while i < n {
      // 22.1.3.12 step 8.b.ii: Strict Equality Comparison, NOT
      // SameValueZero (indexOf(NaN) must be -1). ch23_ta_ops.mbt uses
      // strict_eq for the same family; includes below keeps SameValueZero.
      if strict_eq(ta_elem_at(rt, tid, i), target) {
        found = i
        break
      }
      i = i + 1
    }
    return Ok(VNum(found.to_double()))
  }
  if m == "includes" {
    let target = arg(args, 0)
    // 23.2.3.14 step 4: len = 0 returns false BEFORE
    // ToIntegerOrInfinity(fromIndex), so the coercion hook is never called.
    if n == 0 {
      return Ok(VBool(false))
    }
    let from_arg = if args.length() > 1 {
      match ta_from_index_double(rt, args[1]) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    } else {
      0.0
    }
    // 23.2.3.14: +infinity is past the captured length (false);
    // -infinity starts at 0 like a large negative fromIndex.
    if from_arg == inf() {
      return Ok(VBool(false))
    }
    let mut from = if from_arg == 0.0 - inf() { 0 } else { from_arg.to_int() }
    if from < 0 {
      from = n + from
      if from < 0 {
        from = 0
      }
    }
    // 23.2.5.1.1 / align-detached-buffer-semantics-with-web-reality:
    // ValidateTypedArray runs BEFORE ToIntegerOrInfinity(fromIndex), so the
    // coercion hook may detach the buffer mid-call. The algorithm does NOT
    // re-check detachment: it keeps walking the captured len, and every
    // Get(O, ToString(k)) on the detached view yields undefined. With
    // searchElement === undefined that is a SameValueZero hit -> true.
    let mut hit = false
    let mut i = from
    while i < n {
      if spec_same_value_zero(ta_elem_at(rt, tid, i), target) {
        hit = true
        break
      }
      i = i + 1
    }
    return Ok(VBool(hit))
  }
  if m == "reverse" {
    let mut i = 0
    while i < n / 2 {
      let j = n - 1 - i
      let t = ta_elem_at(rt, tid, i)
      elems[i] = ta_elem_at(rt, tid, j)
      elems[j] = t
      ta_sync_elem(rt, tid, i)
      ta_sync_elem(rt, tid, j)
      i = i + 1
    }
    return Ok(this_v)
  }
  if m == "sort" {
    // 23.2.3.27: IsCallable(comparefn) is checked BEFORE collecting the
    // elements. c23_sort would otherwise silently fall back to the
    // default comparison for a non-callable comparator.
    let sort_cmp = arg(args, 0)
    if (sort_cmp is VUndefined) == false && c23_is_callable(sort_cmp) == false {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "TypedArray sort comparator is not callable",
          ),
        ),
      )
    }
    // 23.2.3.27 / SortIndexedProperties: collect the items ONCE, before
    // any comparator call. Sorting a private snapshot keeps the domain
    // stable even when the comparator resizes the backing buffer and
    // ta_resync_view truncates the view's element cache mid-sort.
    let snap : Array[Value] = []
    let mut k = 0
    while k < n {
      snap.push(ta_elem_at(rt, tid, k))
      k = k + 1
    }
    let _ = match c23_sort_numeric(rt, snap, arg(args, 0)) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    // A comparator may shrink the buffer enough to make this view out of
    // bounds; then the sorted result is not written back at all.
    if ta_view_oob(rt, tid) {
      return Ok(this_v)
    }
    // Commit through the element cache + ta_sync_elem so the Data Block
    // stays the single source of truth; out-of-range slots are no-ops.
    let mut si = 0
    while si < n {
      if si < rt.objs[tid].elems.length() {
        rt.objs[tid].elems[si] = snap[si]
      }
      ta_sync_elem(rt, tid, si)
      si = si + 1
    }
    return Ok(this_v)
  }
  if m == "at" {
    let mut i = match ta_to_int(rt, arg(args, 0)) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if i < 0 {
      i = n + i
    }
    if i < 0 || i >= n {
      return Ok(VUndefined)
    }
    return Ok(ta_elem_at(rt, tid, i))
  }
  call_ta_ext_method(rt, this_v, kind, tid, elems, m, args)
}

// ---------------------------------------------------------------------------
// Clause 23 entry points.

///|
fn call_ch23(
  rt : RT,
  this_v : Value,
  name : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  // 23.2.3 get %TypedArray% [ @@species ]: return the receiver. The
  // getter is installed on the %TypedArray% intrinsic (not a global), and
  // concrete constructors inherit it via rt.func_prototypes.
  if name == "TypedArray.Symbol.species" {
    return Ok(this_v)
  }
  if name == "Array" {
    return new_ch23(rt, name, args)
  }
  if slice_str(name, 0, 16) == "Array.prototype." {
    return call_array_method(
      rt,
      this_v,
      slice_str(name, 16, name.length()),
      args,
    )
  }
  if slice_str(name, 0, 6) == "Array." {
    return call_array_static(
      rt,
      this_v,
      slice_str(name, 6, name.length()),
      args,
    )
  }
  if slice_str(name, 0, 21) == "TypedArray.prototype." {
    return call_ta_method(rt, this_v, slice_str(name, 21, name.length()), args)
  }
  // 23.2.x Uint8Array base64 / hex codecs (ES2026). Kept in a separate
  // module; the dispatcher only recognises the six names it owns.
  if slice_str(name, 0, 21) == "Uint8Array.prototype." ||
    name == "Uint8Array.fromHex" ||
    name == "Uint8Array.fromBase64" {
    return c23_u8_codec(rt, this_v, name, args)
  }
  // Concrete TypedArray statics: "<TA>.from" / "<TA>.of".
  if c23_ends_with(name, ".from") || c23_ends_with(name, ".of") {
    let head = native_head(name)
    if ta_ctor(head) {
      let m = if c23_ends_with(name, ".from") { "from" } else { "of" }
      return call_ta_static(rt, this_v, head, m, args)
    }
  }
  not_impl(rt, name)
}

///|
fn new_ch23(rt : RT, name : String, args : Array[Value]) -> Result[Value, Flow] {
  if name == "Array" {
    if args.length() == 1 {
      match args[0] {
        VNum(d) => {
          // 23.1.1.1 Array(len): the length is a value, NOT a request to
          // allocate `len` slots. `new Array(4294967295)` used to loop four
          // billion times inside a constructor that never calls `tick`,
          // hanging the whole batch. Out-of-range lengths are RangeError.
          if is_nan(d) || d < 0.0 || d != floor_d(d) || d >= 4294967296.0 {
            return Err(
              FThrow(error_obj(rt, "RangeError", "Invalid array length")),
            )
          }
          let a = make_array(rt, [])
          if d > max_dense_elems().to_double() {
            set_prop(rt, obj_id_of(a), "length", VNum(d))
            return Ok(a)
          }
          // 23.1.1.1 Array(len) creates only the `length` property:
          // every index below it is a HOLE, never an own property. The
          // old dense fill made `new Array(10)` look like ten own
          // `undefined` values, breaking reduceRight callback counts and
          // inherited-accessor tests. make_sparse_array_result grows the
          // dense store through ArraySetLength, which marks each new slot
          // as a hole, while the logical length stays exact.
          return Ok(make_sparse_array_result(rt, d.to_int(), []))
        }
        _ => ()
      }
    }
    return Ok(make_array(rt, args))
  }
  if ta_ctor(name) {
    return new_typed_array(rt, name, args)
  }
  if name == "TypedArray" {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "Abstract class TypedArray not directly constructable",
        ),
      ),
    )
  }
  not_impl(rt, name)
}

///|
/// 23.1 Array / 23.2 TypedArray Objects.
fn init_ch23(rt : RT) -> Unit {
  let ap = proto_of(rt, "Array")
  let am : Array[String] = [
    "push", "pop", "shift", "unshift", "join", "slice", "concat", "indexOf", "lastIndexOf",
    "includes", "reverse", "sort", "forEach", "map", "filter", "reduce", "reduceRight",
    "find", "findIndex", "findLast", "findLastIndex", "some", "every", "at", "fill",
    "flat", "flatMap", "copyWithin", "splice", "toReversed", "toSorted", "toSpliced",
    "with", "toString", "toLocaleString", "keys", "values", "entries",
  ]
  let mut ai = 0
  while ai < am.length() {
    def(rt, ap, am[ai], "Array.prototype." + am[ai])
    ai = ai + 1
  }
  let array_ctor = make_native_func(rt, "Array", "Array", "Array")
  let aid = func_id_of(array_ctor)
  set_func_prop(rt, aid, "isArray", VNative("Array.isArray"))
  set_func_prop(rt, aid, "from", VNative("Array.from"))
  set_func_prop(rt, aid, "of", VNative("Array.of"))
  // 23.1.5.1 Array.prototype[@@unscopables]: a null-prototype object
  // whose own keys shadow the newer Array.prototype methods inside `with`.
  // `with` itself is a reserved word and MUST NOT be listed.
  let us = new_obj(rt, "Object", -1)
  let uk : Array[String] = [
    "at", "copyWithin", "entries", "fill", "find", "findIndex", "findLast", "findLastIndex",
    "flat", "flatMap", "includes", "keys", "values", "toReversed", "toSorted", "toSpliced",
  ]
  let mut ui = 0
  while ui < uk.length() {
    set_prop(rt, us, uk[ui], VBool(true))
    ch20_set_flags(rt, VObj(us), uk[ui], true, true, true)
    ui = ui + 1
  }
  let us_key = to_property_key(VSymbol("Symbol.unscopables"), rt)
  set_prop(rt, ap, us_key, VObj(us))
  ch20_set_flags(rt, VObj(ap), us_key, false, false, true)
  set_global(rt, "Array", array_ctor)

  // %TypedArray%.prototype methods are shared by every concrete kind.
  let tp = proto_of(rt, "TypedArray")
  let tm : Array[String] = [
    "subarray", "slice", "set", "fill", "forEach", "map", "filter", "reduce", "join",
    "toString", "indexOf", "includes", "reverse", "sort", "at", "keys", "values",
    "entries",
  ]
  let ext = ta_ext_method_names()
  let mut ei = 0
  while ei < ext.length() {
    tm.push(ext[ei])
    ei = ei + 1
  }
  let mut mi = 0
  while mi < tm.length() {
    def(rt, tp, tm[mi], "TypedArray.prototype." + tm[mi])
    mi = mi + 1
  }
  def_getter(
    rt, tp, "Symbol.toStringTag", "TypedArray.prototype.Symbol.toStringTag",
  )
  def_getter(rt, tp, "buffer", "TypedArray.prototype.buffer")
  def_getter(rt, tp, "byteLength", "TypedArray.prototype.byteLength")
  def_getter(rt, tp, "byteOffset", "TypedArray.prototype.byteOffset")
  def_getter(rt, tp, "length", "TypedArray.prototype.length")
  // 22.2.3.28: %TypedArray%.prototype.toString is THE SAME built-in
  // function object as Array.prototype.toString, not a separate intrinsic
  // (toString.js: assert.sameValue fails on two distinct VNative tokens).
  set_prop(rt, tp, "toString", VNative("Array.prototype.toString"))
  ch20_set_flags(rt, VObj(tp), "toString", true, false, true)

  // 23.2.2: %TypedArray% is an intrinsic function object whose .prototype
  // is tp and which is the [[Prototype]] of every concrete constructor.
  // It is NOT installed as a global.
  let ta_ctor = make_native_func(rt, "TypedArray", "TypedArray", "TypedArray")
  // 23.2.3 get %TypedArray% [ @@species ]: inherited by every concrete
  // constructor through rt.func_prototypes, and returns `this`.
  def_getter_func(
    rt,
    func_id_of(ta_ctor),
    "Symbol.species",
    "TypedArray.Symbol.species",
  )
  // 23.2.2.x / 23.2.3.x: %TypedArray% owns `from` and `of`; concrete
  // constructors inherit them through rt.func_prototypes. The static
  // dispatch names are registered in intrinsic_attrs (rows 619/620), so
  // length/name/prop-desc fixtures project exactly like the concrete ones.
  set_func_prop(rt, func_id_of(ta_ctor), "from", VNative("TypedArray.from"))
  ch20_set_flags(rt, ta_ctor, "from", true, false, true)
  set_func_prop(rt, func_id_of(ta_ctor), "of", VNative("TypedArray.of"))
  ch20_set_flags(rt, ta_ctor, "of", true, false, true)
  let tas : Array[String] = [
    "Int8Array", "Uint8Array", "Uint8ClampedArray", "Int16Array", "Uint16Array",
    "Int32Array", "Uint32Array", "Float16Array", "Float32Array", "Float64Array", "BigInt64Array",
    "BigUint64Array",
  ]
  let mut ti = 0
  while ti < tas.length() {
    let tn = tas[ti]
    let ctor = make_native_func(rt, tn, tn, tn)
    let cfid = func_id_of(ctor)
    // 23.2.2: `from` / `of` are OWN properties of %TypedArray% only;
    // concrete constructors inherit the very same function objects
    // through rt.func_prototypes (inherited.js). Installing own copies
    // made TA.from !== TypedArray.from and hasOwnProperty("from") true.
    let bpe = ta_bpe(tn)
    // 23.2.4: BYTES_PER_ELEMENT is {w:false,e:false,c:false} on BOTH the
    // constructor and its .prototype. Plain set_prop made it writable and
    // enumerable, and the descriptor fixtures (prop-desc.js) saw a data
    // property with the wrong flags.
    set_const(rt, VFunc(cfid), "BYTES_PER_ELEMENT", VNum(bpe.to_double()))
    let cproto = proto_of(rt, tn)
    if cproto >= 0 {
      set_const(rt, VObj(cproto), "BYTES_PER_ELEMENT", VNum(bpe.to_double()))
    }
    if tn == "Uint8Array" {
      let u8m : Array[String] = [
        "toHex", "setFromHex", "toBase64", "setFromBase64",
      ]
      let mut ui = 0
      while ui < u8m.length() {
        def(rt, cproto, u8m[ui], "Uint8Array.prototype." + u8m[ui])
        ui = ui + 1
      }
      set_func_prop(rt, cfid, "fromHex", VNative("Uint8Array.fromHex"))
      set_func_prop(rt, cfid, "fromBase64", VNative("Uint8Array.fromBase64"))
    }
    set_global(rt, tn, ctor)
    rt.func_prototypes[cfid] = ta_ctor
    ti = ti + 1
  }
}
