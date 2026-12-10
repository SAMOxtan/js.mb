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
  Ok(to_length(lv, rt))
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
/// Largest canonical array index for which `HasProperty(O, ToString(k))` can
/// be true on this receiver, covering own keys, dense elements and the
/// ordinary prototype chain (same 64-hop traversal as `has_prop`). This
/// engine has no Proxy and no indexed accessor on built-in prototypes, so the
/// set is exhaustive. Every k beyond the result is an absent hole in each
/// 23.1.3 loop and can be skipped without changing observable behaviour:
/// no Get, no callback, no Set would have happened there.
fn array_like_max_index(rt : RT, ov : Value, cap : Double) -> Int32 {
  let mut max = -1
  // Boxed / primitive String receivers expose their characters as indices.
  match ov {
    VStr(s) => {
      let n = s.length() - 1
      if n >= 0 && n.to_double() < cap {
        max = n
      }
    }
    _ => ()
  }
  let mut cur = obj_id_of(ov)
  if cur < 0 {
    // Function / built-in receivers have no object id; array_like_has starts
    // their lookup at %Function.prototype%, so must we.
    match ov {
      VFunc(_) | VNative(_) => cur = proto_of(rt, "Function")
      _ => ()
    }
  }
  let mut hops = 0
  while cur >= 0 && cur < rt.objs.length() && hops < 64 {
    let o = rt.objs[cur]
    if is_indexed_kind(o.kind) && o.elems.length() > 0 {
      let n = o.elems.length() - 1
      if n > max && n.to_double() < cap {
        max = n
      }
    }
    let mut i = 0
    while i < o.keys.length() {
      let idx = is_index_key(o.keys[i])
      if idx >= 0 && idx > max && idx.to_double() < cap {
        max = idx
      }
      i = i + 1
    }
    if o.proto.length() > 0 {
      cur = o.proto[0]
    } else {
      cur = -1
    }
    hops = hops + 1
  }
  max
}

///|
/// 7.3.11 HasProperty(O, P): own property on every receiver kind plus the
/// ordinary prototype chain. `has_prop` only takes an object id, so a
/// function / built-in receiver (obj_id_of == -1) needs the Value-level
/// own-property predicate first; otherwise every index reads as a hole and
/// `Array.prototype.every.call(function(){}, cb)` silently vacuously passes.
fn array_like_has(rt : RT, ov : Value, key : String) -> Bool {
  if spec_has_own_prop(rt, ov, key) {
    return true
  }
  match ov {
    VFunc(_) | VNative(_) => has_prop(rt, proto_of(rt, "Function"), key)
    _ => has_prop(rt, obj_id_of(ov), key)
  }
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
  let out : Array[Value] = []
  let mut k = 0
  while k < len {
    let key = k.to_string()
    if array_like_has(rt, ov, key) {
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
        out.push(v)
      }
      if m == "map" {
        out.push(r)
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
    return Ok(make_array(rt, out))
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
) -> Result[Value, Flow] {
  if len == 0 {
    return Ok(VNum(-1.0))
  }
  let target = arg(args, 0)
  let from_d = to_number(arg(args, 1), rt)
  let mut from = 0
  if m == "indexOf" {
    let n = if is_nan(from_d) { 0.0 } else { floor_d(from_d) }
    from = if n < 0.0 {
      let t = n + len.to_double()
      if t < 0.0 {
        0
      } else {
        t.to_int()
      }
    } else {
      n.to_int()
    }
  } else {
    let n = if is_nan(from_d) { len.to_double() } else { floor_d(from_d) }
    from = if n < 0.0 {
      let t = n + len.to_double()
      if t < 0.0 {
        -1
      } else {
        t.to_int()
      }
    } else if n >= len.to_double() {
      len - 1
    } else {
      n.to_int()
    }
  }
  if m == "indexOf" {
    let mut k = from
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
    let mut k = from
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
    let mut r = len - 1
    while r >= 0 {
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
      r = r - 1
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
/// 23.1.3.x mutators that only write elements: fill, copyWithin, reverse.
fn array_like_mutate(
  rt : RT,
  ov : Value,
  m : String,
  args : Array[Value],
  len : Int32,
) -> Result[Value, Flow] {
  if m == "fill" {
    let v = arg(args, 0)
    let start = c23_norm(to_integer(arg(args, 1), rt), len)
    let end = if args.length() > 2 && is_nullish(arg(args, 2)) == false {
      c23_norm(to_integer(args[2], rt), len)
    } else {
      len
    }
    let mut i = start
    while i < end {
      let _ = match array_like_set(rt, ov, i.to_string(), v) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      i = i + 1
    }
    return Ok(ov)
  }
  if m == "copyWithin" {
    let to = c23_norm(to_integer(arg(args, 0), rt), len)
    let from = c23_norm(to_integer(arg(args, 1), rt), len)
    let finish = if args.length() > 2 && is_nullish(arg(args, 2)) == false {
      c23_norm(to_integer(args[2], rt), len)
    } else {
      len
    }
    let count = if finish - from < len - to { finish - from } else { len - to }
    // Copy into a buffer first so overlapping ranges keep the original values.
    let buf : Array[Value] = []
    let mut j = 0
    while j < count {
      let key = (from + j).to_string()
      if array_like_has(rt, ov, key) {
        let v = match array_like_get(rt, ov, key) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        buf.push(v)
      } else {
        buf.push(VUndefined)
      }
      j = j + 1
    }
    let mut t = 0
    while t < count {
      let key = (to + t).to_string()
      if buf[t] is VUndefined &&
        array_like_has(rt, ov, (from + t).to_string()) == false {
        // A hole in the source deletes the destination element when possible.
        let _ = match array_like_set(rt, ov, key, VUndefined) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
      } else {
        let _ = match array_like_set(rt, ov, key, buf[t]) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
      }
      t = t + 1
    }
    return Ok(ov)
  }
  // reverse: swap present elements k <-> len-1-k.
  let mut lo = 0
  let hi = len / 2
  while lo < hi {
    let a = lo.to_string()
    let b = (len - 1 - lo).to_string()
    let ha = array_like_has(rt, ov, a)
    let hb = array_like_has(rt, ov, b)
    if ha || hb {
      let va = if ha {
        match array_like_get(rt, ov, a) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
      } else {
        VUndefined
      }
      let vb = if hb {
        match array_like_get(rt, ov, b) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
      } else {
        VUndefined
      }
      let _ = match array_like_set(rt, ov, a, vb) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      let _ = match array_like_set(rt, ov, b, va) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
    }
    lo = lo + 1
  }
  Ok(ov)
}

///|
/// 23.1.3.15 join / 23.1.3.30 toString: holes and undefined become "".
fn array_like_join(
  rt : RT,
  ov : Value,
  m : String,
  args : Array[Value],
  len : Int32,
) -> Result[Value, Flow] {
  let sep = if m == "join" &&
    args.length() > 0 &&
    is_nullish(arg(args, 0)) == false {
    to_string(arg(args, 0), rt)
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
        out = out + to_string(v, rt)
      }
    }
    k = k + 1
  }
  Ok(VStr(out))
}

///|
/// 23.1.3.x stack/queue methods and slice/concat/splice on array-likes.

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
fn array_like_stack(
  rt : RT,
  ov : Value,
  m : String,
  args : Array[Value],
  len : Int32,
  span : Int32,
) -> Result[Value, Flow] {
  if m == "push" {
    let mut k = 0
    while k < args.length() {
      let _ = match array_like_set(rt, ov, (len + k).to_string(), args[k]) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      k = k + 1
    }
    let nl = len + args.length()
    let _ = match array_like_set(rt, ov, "length", VNum(nl.to_double())) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    return Ok(VNum(nl.to_double()))
  }
  if m == "pop" {
    if len == 0 {
      return Ok(VUndefined)
    }
    let key = (len - 1).to_string()
    let v = match array_like_get(rt, ov, key) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    let _ = match
      array_like_set(rt, ov, "length", VNum((len - 1).to_double())) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    return Ok(v)
  }
  if m == "shift" {
    if len == 0 {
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
        let v = match array_like_get(rt, ov, key) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        let _ = match array_like_set(rt, ov, (k - 1).to_string(), v) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
      }
      k = k + 1
    }
    let _ = match
      array_like_set(rt, ov, "length", VNum((len - 1).to_double())) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    return Ok(first)
  }
  if m == "unshift" {
    let mut k = span - 1
    while k >= 0 {
      let key = k.to_string()
      if array_like_has(rt, ov, key) {
        let v = match array_like_get(rt, ov, key) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        let _ = match
          array_like_set(rt, ov, (k + args.length()).to_string(), v) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
      }
      k = k - 1
    }
    let mut j = 0
    while j < args.length() {
      let _ = match array_like_set(rt, ov, j.to_string(), args[j]) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      j = j + 1
    }
    let nl = len + args.length()
    let _ = match array_like_set(rt, ov, "length", VNum(nl.to_double())) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    return Ok(VNum(nl.to_double()))
  }
  // slice / concat: scan ONLY the indices that can be present, then give the
  // result its full logical length without materialising the holes. The old
  // `while k < len` + `out.push(VUndefined)` allocated 2^31 slots for
  // `{length: 2**53-1}` and killed the whole moon test process (SIGTRAP).
  let out : Array[Value] = []
  if m == "slice" {
    let start = c23_norm(to_integer(arg(args, 0), rt), len)
    let end = if args.length() > 1 && is_nullish(arg(args, 1)) == false {
      c23_norm(to_integer(args[1], rt), len)
    } else {
      len
    }
    let count = if end > start { end - start } else { 0 }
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
        out.push(v)
      } else {
        out.push(VUndefined)
      }
      k = k + 1
    }
    return Ok(make_sparse_array_result(rt, count, out))
  }
  let scan_end = if span < len { span } else { len }
  let mut k = 0
  while k < scan_end {
    let key = k.to_string()
    if array_like_has(rt, ov, key) {
      let v = match array_like_get(rt, ov, key) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      out.push(v)
    } else {
      out.push(VUndefined)
    }
    k = k + 1
  }
  let mut a = 0
  while a < args.length() {
    out.push(args[a])
    a = a + 1
  }
  Ok(make_sparse_array_result(rt, len + args.length(), out))
}

///|
fn call_array_like_method(
  rt : RT,
  ov : Value,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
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
  // Element-wise loops only need to visit indices that can be present. A
  // plain object like `{length: "Infinity", 0: 9}` otherwise made map,
  // reduceRight, indexOf, lastIndexOf and forEach run 2^31 iterations in a
  // loop that never calls `tick` — the CI timeouts of batches 17 / 18 / 21.
  // `span` is that sparse bound; it is computed once and shared. Stack/shift
  // methods ALSO need `clamped` as a numeric length for their `length` writes.
  let clamped = array_like_clamped_len(full)
  let span_n = array_like_max_index(rt, ov, full) + 1
  let span = if span_n < clamped { span_n } else { clamped }
  let needs_numeric_len = m == "push" ||
    m == "pop" ||
    m == "shift" ||
    m == "unshift" ||
    m == "slice" ||
    m == "concat"
  let len = if needs_numeric_len { clamped } else { span }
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
    return array_like_index_of(rt, ov, m, args, len)
  }
  if m == "reduce" || m == "reduceRight" {
    return array_like_reduce(rt, ov, m, args, len)
  }
  if m == "fill" || m == "copyWithin" || m == "reverse" {
    return array_like_mutate(rt, ov, m, args, len)
  }
  if m == "join" || m == "toString" {
    return array_like_join(rt, ov, m, args, len)
  }
  if m == "push" ||
    m == "pop" ||
    m == "shift" ||
    m == "unshift" ||
    m == "slice" ||
    m == "concat" {
    return array_like_stack(rt, ov, m, args, len, span)
  }
  not_impl(rt, "Array.prototype." + m + " (array-like receiver)")
}
