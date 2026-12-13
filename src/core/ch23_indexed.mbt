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
fn c23_min(a : Int32, b : Int32) -> Int32 {
  if a < b {
    a
  } else {
    b
  }
}

///|
/// Normalise an array index (23.1.x): negative -> n+i; clamp to [0, n].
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
fn c23_to_list(rt : RT, src : Value) -> Array[Value] {
  let out : Array[Value] = []
  let len_d = to_number(get_value_prop(rt, src, "length"), rt)
  if is_nan(len_d) || len_d <= 0.0 {
    return out
  }
  // 23.2.5.1.3: a Length beyond Int32 cannot be materialised. Returning
  // an empty list keeps every other caller safe; the TypedArray constructor
  // checks the same bound and raises RangeError first.
  if len_d > 2147483647.0 {
    return out
  }
  let n = len_d.to_int()
  let mut i = 0
  while i < n {
    out.push(get_value_prop(rt, src, i.to_string()))
    i = i + 1
  }
  out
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
  let d = to_number(r, rt)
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
  if callable {
    let d = match c23_call_cmp(rt, cmpv, a, b) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    Ok(d <= 0.0)
  } else {
    Ok(c23_str_compare(to_string(a, rt), to_string(b, rt)) <= 0)
  }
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
/// 23.1.3.30 Array.prototype.splice core: mutates `elems`, returns removed.
fn c23_do_splice(
  rt : RT,
  elems : Array[Value],
  args : Array[Value],
) -> Array[Value] {
  let n = elems.length()
  let mut start = to_integer(arg(args, 0), rt)
  if start < 0 {
    start = n + start
    if start < 0 {
      start = 0
    }
  }
  if start > n {
    start = n
  }
  let mut del = 0
  if args.length() == 0 {
    del = 0
  } else if args.length() == 1 {
    del = n - start
  } else {
    del = to_integer(arg(args, 1), rt)
    if del < 0 {
      del = 0
    }
    if del > n - start {
      del = n - start
    }
  }
  let removed : Array[Value] = []
  let mut k = 0
  while k < del {
    removed.push(elems[start + k])
    k = k + 1
  }
  let items : Array[Value] = []
  let mut ii = 2
  while ii < args.length() {
    items.push(args[ii])
    ii = ii + 1
  }
  let rebuilt : Array[Value] = []
  let mut a = 0
  while a < start {
    rebuilt.push(elems[a])
    a = a + 1
  }
  let mut b = 0
  while b < items.length() {
    rebuilt.push(items[b])
    b = b + 1
  }
  let mut c = start + del
  while c < n {
    rebuilt.push(elems[c])
    c = c + 1
  }
  while elems.length() > 0 {
    let _ = elems.pop()
  }
  let mut d = 0
  while d < rebuilt.length() {
    elems.push(rebuilt[d])
    d = d + 1
  }
  removed
}

// ---------------------------------------------------------------------------
// 23.1 Array.prototype methods.

///|
fn call_array_method(
  rt : RT,
  this_v : Value,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  // 22.1.3 Array.prototype.* are generic: a nullish this throws TypeError
  // (RequireObjectCoercible), while a primitive this is boxed by ToObject.
  // O — the object passed as the third callback argument and returned by
  // fill/copyWithin/reverse/sort/splice — must be that wrapper, not the
  // original primitive (22.1.3.x note). One conversion at the entry keeps
  // every method below free of duplicated boxing logic.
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
  let eff_this = ch20_to_object_value(rt, this_v)
  // 23.1.3: only a genuine Array uses the dense `elems` fast path. Every
  // other ToObject'd receiver (Math, Date, boxed primitives, plain objects
  // with a length) is an array-like and must go through LengthOfArrayLike +
  // HasProperty/Get/Set instead. See array_like.mbt; keeping the split at the
  // single entry point leaves the dense path byte-for-byte unchanged.
  let is_dense_array = match eff_this {
    VObj(id) => id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "Array"
    _ => false
  }
  if is_dense_array == false {
    return call_array_like_method(rt, eff_this, m, args)
  }
  let elems = array_elems(rt, eff_this)
  if m == "push" {
    let mut i = 0
    while i < args.length() {
      elems.push(args[i])
      i = i + 1
    }
    return Ok(VNum(elems.length().to_double()))
  }
  if m == "pop" {
    if elems.length() == 0 {
      return Ok(VUndefined)
    }
    let v = elems[elems.length() - 1]
    let _ = elems.pop()
    return Ok(v)
  }
  if m == "shift" {
    if elems.length() == 0 {
      return Ok(VUndefined)
    }
    let v = elems[0]
    let mut i = 0
    while i < elems.length() - 1 {
      elems[i] = elems[i + 1]
      i = i + 1
    }
    let _ = elems.pop()
    return Ok(v)
  }
  if m == "unshift" {
    let copy : Array[Value] = []
    let mut i = 0
    while i < args.length() {
      copy.push(args[i])
      i = i + 1
    }
    let mut j = 0
    while j < elems.length() {
      copy.push(elems[j])
      j = j + 1
    }
    while elems.length() > 0 {
      let _ = elems.pop()
    }
    let mut k = 0
    while k < copy.length() {
      elems.push(copy[k])
      k = k + 1
    }
    return Ok(VNum(elems.length().to_double()))
  }
  if m == "join" || m == "toString" {
    let sep = if m == "join" && args.length() > 0 {
      to_string(args[0], rt)
    } else {
      ","
    }
    let mut out = ""
    let mut i = 0
    while i < elems.length() {
      if i > 0 {
        out = out + sep
      }
      match elems[i] {
        VUndefined | VNull => ()
        x => out = out + to_string(x, rt)
      }
      i = i + 1
    }
    return Ok(VStr(out))
  }
  if m == "slice" {
    let n = elems.length()
    let start = c23_norm(to_integer(arg(args, 0), rt), n)
    let mut end = if args.length() > 1 && !is_nullish(arg(args, 1)) {
      c23_norm(to_integer(arg(args, 1), rt), n)
    } else {
      n
    }
    if end < start {
      end = start
    }
    let out : Array[Value] = []
    let mut i = start
    while i < end {
      out.push(elems[i])
      i = i + 1
    }
    return Ok(make_array(rt, out))
  }
  if m == "concat" {
    let out : Array[Value] = []
    let mut i = 0
    while i < elems.length() {
      out.push(elems[i])
      i = i + 1
    }
    let mut j = 0
    while j < args.length() {
      if is_array(rt, args[j]) {
        let ae = array_elems(rt, args[j])
        let mut k = 0
        while k < ae.length() {
          out.push(ae[k])
          k = k + 1
        }
      } else {
        out.push(args[j])
      }
      j = j + 1
    }
    return Ok(make_array(rt, out))
  }
  if m == "indexOf" {
    let target = arg(args, 0)
    let n = elems.length()
    let mut from = if args.length() > 1 && !is_nullish(arg(args, 1)) {
      to_integer(args[1], rt)
    } else {
      0
    }
    if from < 0 {
      from = n + from
      if from < 0 {
        from = 0
      }
    }
    let mut found = -1
    let mut i = from
    while i < n {
      if spec_same_value_zero(elems[i], target) {
        found = i
        break
      }
      i = i + 1
    }
    return Ok(VNum(found.to_double()))
  }
  if m == "lastIndexOf" {
    let target = arg(args, 0)
    let n = elems.length()
    let mut from = if args.length() > 1 && !is_nullish(arg(args, 1)) {
      to_integer(args[1], rt)
    } else {
      n - 1
    }
    if from < 0 {
      from = n + from
    }
    if from >= n {
      from = n - 1
    }
    let mut found = -1
    let mut i = from
    while i >= 0 {
      if spec_same_value_zero(elems[i], target) {
        found = i
        break
      }
      i = i - 1
    }
    return Ok(VNum(found.to_double()))
  }
  if m == "includes" {
    let target = arg(args, 0)
    let n = elems.length()
    let mut from = if args.length() > 1 { to_integer(args[1], rt) } else { 0 }
    if from < 0 {
      from = n + from
      if from < 0 {
        from = 0
      }
    }
    let mut hit = false
    let mut i = from
    while i < n {
      if spec_same_value_zero(elems[i], target) {
        hit = true
        break
      }
      i = i + 1
    }
    return Ok(VBool(hit))
  }
  if m == "reverse" {
    let mut i = 0
    while i < elems.length() / 2 {
      let j = elems.length() - 1 - i
      let t = elems[i]
      elems[i] = elems[j]
      elems[j] = t
      i = i + 1
    }
    return Ok(eff_this)
  }
  if m == "at" {
    let mut i = to_integer(arg(args, 0), rt)
    if i < 0 {
      i = elems.length() + i
    }
    if i < 0 || i >= elems.length() {
      return Ok(VUndefined)
    }
    return Ok(elems[i])
  }
  if m == "fill" {
    let v = arg(args, 0)
    let n = elems.length()
    let start = c23_norm(to_integer(arg(args, 1), rt), n)
    let end = if args.length() > 2 && !is_nullish(arg(args, 2)) {
      c23_norm(to_integer(args[2], rt), n)
    } else {
      n
    }
    let mut i = start
    while i < end {
      elems[i] = v
      i = i + 1
    }
    return Ok(eff_this)
  }
  if m == "copyWithin" {
    let n = elems.length()
    let to = c23_norm(to_integer(arg(args, 0), rt), n)
    let from = c23_norm(to_integer(arg(args, 1), rt), n)
    let mut fin = if args.length() > 2 && !is_nullish(arg(args, 2)) {
      c23_norm(to_integer(args[2], rt), n)
    } else {
      n
    }
    if fin < from {
      fin = from
    }
    let count = c23_min(fin - from, n - to)
    // 23.1.3.4: `len` is read once (step 2), before the ToInteger getters
    // run. R8's live-length rewrite broke the four coerced-values-* cases
    // (the expected result is the pre-shrink dense snapshot), so keep the
    // original algorithm. Map/Set.forEach have their own live-length rule.
    let tmp : Array[Value] = []
    let mut k = 0
    while k < count {
      let idx = from + k
      tmp.push(if idx < elems.length() { elems[idx] } else { VUndefined })
      k = k + 1
    }
    let mut j = 0
    while j < count {
      let idx = to + j
      if idx < elems.length() {
        elems[idx] = tmp[j]
      }
      j = j + 1
    }
    return Ok(eff_this)
  }
  if m == "splice" {
    let removed = c23_do_splice(rt, elems, args)
    return Ok(make_array(rt, removed))
  }
  if m == "toReversed" {
    let n = elems.length()
    let out : Array[Value] = []
    let mut i = n - 1
    while i >= 0 {
      out.push(elems[i])
      i = i - 1
    }
    return Ok(make_array(rt, out))
  }
  if m == "toSorted" {
    let out : Array[Value] = []
    let mut i = 0
    while i < elems.length() {
      out.push(elems[i])
      i = i + 1
    }
    let _ = match c23_sort(rt, out, arg(args, 0)) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    return Ok(make_array(rt, out))
  }
  if m == "toSpliced" {
    let work : Array[Value] = []
    let mut i = 0
    while i < elems.length() {
      work.push(elems[i])
      i = i + 1
    }
    let _ = c23_do_splice(rt, work, args)
    return Ok(make_array(rt, work))
  }
  if m == "with" {
    let n = elems.length()
    let mut idx = to_integer(arg(args, 0), rt)
    if idx < 0 {
      idx = n + idx
    }
    if idx < 0 || idx >= n {
      return Err(FThrow(error_obj(rt, "RangeError", "Invalid index")))
    }
    let out : Array[Value] = []
    let mut i = 0
    while i < elems.length() {
      out.push(if i == idx { arg(args, 1) } else { elems[i] })
      i = i + 1
    }
    return Ok(make_array(rt, out))
  }
  if m == "flat" || m == "flatMap" {
    let cb = arg(args, 0)
    let out : Array[Value] = []
    let mut i = 0
    while i < elems.length() {
      let e = if m == "flatMap" {
        match
          call_value(rt, VUndefined, cb, [
            elems[i],
            VNum(i.to_double()),
            eff_this,
          ]) {
          Ok(v) => v
          Err(er) => return Err(er)
        }
      } else {
        elems[i]
      }
      if is_array(rt, e) {
        let ae = array_elems(rt, e)
        let mut j = 0
        while j < ae.length() {
          out.push(ae[j])
          j = j + 1
        }
      } else {
        out.push(e)
      }
      i = i + 1
    }
    return Ok(make_array(rt, out))
  }
  if m == "forEach" ||
    m == "map" ||
    m == "filter" ||
    m == "some" ||
    m == "every" ||
    m == "find" ||
    m == "findIndex" ||
    m == "findLast" ||
    m == "findLastIndex" {
    let cb = arg(args, 0)
    let out : Array[Value] = []
    let mut i = 0
    let mut some = false
    let mut every = true
    let mut found_idx = -1
    if m == "findLast" || m == "findLastIndex" {
      let mut r = elems.length() - 1
      while r >= 0 {
        let res = match
          call_value(rt, VUndefined, cb, [
            elems[r],
            VNum(r.to_double()),
            eff_this,
          ]) {
          Ok(v) => v
          Err(er) => return Err(er)
        }
        if to_boolean(res, rt) {
          found_idx = r
          break
        }
        r = r - 1
      }
      if m == "findLast" {
        if found_idx < 0 {
          return Ok(VUndefined)
        }
        return Ok(elems[found_idx])
      }
      return Ok(VNum(found_idx.to_double()))
    }
    while i < elems.length() {
      let e = elems[i]
      let res = match
        call_value(rt, VUndefined, cb, [e, VNum(i.to_double()), eff_this]) {
        Ok(v) => v
        Err(er) => return Err(er)
      }
      if m == "map" {
        out.push(res)
      } else if m == "filter" {
        if to_boolean(res, rt) {
          out.push(e)
        }
      } else if m == "some" {
        if to_boolean(res, rt) {
          some = true
          break
        }
      } else if m == "every" {
        if to_boolean(res, rt) == false {
          every = false
          break
        }
      } else if m == "find" || m == "findIndex" {
        if to_boolean(res, rt) {
          found_idx = i
          break
        }
      }
      i = i + 1
    }
    if m == "forEach" {
      return Ok(VUndefined)
    }
    if m == "map" || m == "filter" {
      return Ok(make_array(rt, out))
    }
    if m == "some" {
      return Ok(VBool(some))
    }
    if m == "every" {
      return Ok(VBool(every))
    }
    if m == "find" {
      if found_idx < 0 {
        return Ok(VUndefined)
      }
      return Ok(elems[found_idx])
    }
    return Ok(VNum(found_idx.to_double()))
  }
  if m == "reduce" || m == "reduceRight" {
    let cb = arg(args, 0)
    let mut acc = VUndefined
    // 23.1.3.19 / 23.1.3.20: `len` is LengthOfArrayLike(O), read ONCE
    // before the loop. Each iteration then performs HasProperty(O, Pk):
    // a callback that truncates the array removes those indices, so they
    // are skipped — but the loop still walks the ORIGINAL index range, so a
    // callback that grows the array may expose the new properties. Reading
    // `elems[i]` without that check caused a wasm out-of-bounds trap on
    // test/built-ins/Array/prototype/reduce/15.4.4.21-9-4.js.
    let n = elems.length()
    if m == "reduce" {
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
        acc = elems[0]
        i = 1
      }
      while i < n {
        if i < elems.length() {
          let r = match
            call_value(rt, VUndefined, cb, [
              acc,
              elems[i],
              VNum(i.to_double()),
              eff_this,
            ]) {
            Ok(v) => v
            Err(er) => return Err(er)
          }
          acc = r
        }
        i = i + 1
      }
    } else {
      let mut i = n - 1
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
        acc = elems[n - 1]
        i = n - 2
      }
      while i >= 0 {
        if i < elems.length() {
          let r = match
            call_value(rt, VUndefined, cb, [
              acc,
              elems[i],
              VNum(i.to_double()),
              eff_this,
            ]) {
            Ok(v) => v
            Err(er) => return Err(er)
          }
          acc = r
        }
        i = i - 1
      }
    }
    return Ok(acc)
  }
  if m == "sort" {
    let _ = match c23_sort(rt, elems, arg(args, 0)) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    return Ok(eff_this)
  }
  if m == "keys" || m == "values" || m == "entries" {
    let out : Array[Value] = []
    let mut i = 0
    while i < elems.length() {
      if m == "keys" {
        out.push(VNum(i.to_double()))
      } else if m == "values" {
        out.push(elems[i])
      } else {
        let pair : Array[Value] = [VNum(i.to_double()), elems[i]]
        out.push(make_array(rt, pair))
      }
      i = i + 1
    }
    return Ok(ch27_make_iterator(rt, out))
  }
  not_impl(rt, "Array.prototype." + m)
}

///|
fn call_array_static(
  rt : RT,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if m == "isArray" {
    return Ok(VBool(is_array(rt, arg(args, 0))))
  }
  if m == "of" {
    return Ok(make_array(rt, args))
  }
  if m == "from" {
    let src = arg(args, 0)
    let items = c23_to_list(rt, src)
    let mapfn = arg(args, 1)
    let out : Array[Value] = []
    if c23_is_callable(mapfn) {
      let mut i = 0
      while i < items.length() {
        let r = match
          call_value(rt, VUndefined, mapfn, [items[i], VNum(i.to_double())]) {
          Ok(v) => v
          Err(e) => return Err(e)
        }
        out.push(r)
        i = i + 1
      }
    } else {
      let mut i = 0
      while i < items.length() {
        out.push(items[i])
        i = i + 1
      }
    }
    return Ok(make_array(rt, out))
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
  name == "Float32Array" ||
  name == "Float64Array" ||
  name == "BigInt64Array" ||
  name == "BigUint64Array"
}

///|
fn ta_bpe(kind : String) -> Int32 {
  if kind == "Int8Array" || kind == "Uint8Array" || kind == "Uint8ClampedArray" {
    1
  } else if kind == "Int16Array" || kind == "Uint16Array" {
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
  } else if kind == "Float32Array" || kind == "Float64Array" {
    VNum(to_number(v, rt))
  } else {
    // BigInt64/BigUint64: keep bigint if given, else store numeric.
    match v {
      VBigInt(_) => v
      _ => VNum(to_number(v, rt))
    }
  }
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
  if kind == "Float32Array" {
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
    VBigInt(ch21_int64_to_radix(iv, 10))
  } else {
    let bpe = ta_bpe(kind)
    let u = dv_read_uint(rt, bufid, off, bpe, true)
    let val = if ta_signed(kind) { dv_sign_extend(u, bpe) } else { u }
    VNum(val)
  }
}

///|
fn ta_from_buffer(
  rt : RT,
  kind : String,
  bid : Int32,
  args : Array[Value],
) -> Value {
  let bpe = ta_bpe(kind)
  let blen = ab_size(rt, bid)
  let mut byteoff = 0
  if args.length() > 1 && !is_nullish(arg(args, 1)) {
    byteoff = to_integer(args[1], rt)
    if byteoff < 0 {
      byteoff = 0
    }
  }
  if byteoff > blen {
    byteoff = blen
  }
  let mut length = (blen - byteoff) / bpe
  if args.length() > 2 && !is_nullish(arg(args, 2)) {
    length = to_integer(args[2], rt)
  }
  if length < 0 {
    length = 0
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
  v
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
    VNum(_) => {
      let n = to_integer(a0, rt)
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
        Ok(ta_from_buffer(rt, kind, bid, args))
      } else {
        // 23.2.5.1.3 / 7.4.1: an iterable source uses GetIterator +
        // IteratorStepValue (IterableToList); only a non-iterable object
        // falls back to LengthOfArrayLike. The array-like-only path made
        // `new TA(iterable)` a zero-length view and broke the whole
        // `makeIterable` argument-factory family.
        let it_key = to_property_key(VSymbol("Symbol.iterator"), rt)
        let iter_method = get_value_prop(rt, a0, it_key)
        if c23_is_callable(iter_method) {
          let items = match ch20_collect_iterable(rt, a0) {
            Ok(x) => x
            Err(e) => return Err(e)
          }
          return Ok(ta_make(rt, kind, items))
        }
        if c23_object_arg_len_too_large(rt, a0) {
          return Err(
            FThrow(error_obj(rt, "RangeError", "Invalid typed array length")),
          )
        }
        Ok(ta_make(rt, kind, c23_to_list(rt, a0)))
      }
    }
    _ =>
      if c23_object_arg_len_too_large(rt, a0) {
        Err(FThrow(error_obj(rt, "RangeError", "Invalid typed array length")))
      } else {
        Ok(ta_make(rt, kind, c23_to_list(rt, a0)))
      }
  }
}

///|
fn call_ta_static(
  rt : RT,
  kind : String,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if m == "of" {
    return Ok(ta_make(rt, kind, args))
  }
  if m == "from" {
    let items = c23_to_list(rt, arg(args, 0))
    let mapfn = arg(args, 1)
    let out : Array[Value] = []
    if c23_is_callable(mapfn) {
      let mut i = 0
      while i < items.length() {
        let r = match
          call_value(rt, VUndefined, mapfn, [items[i], VNum(i.to_double())]) {
          Ok(v) => v
          Err(e) => return Err(e)
        }
        out.push(r)
        i = i + 1
      }
    } else {
      let mut i = 0
      while i < items.length() {
        out.push(items[i])
        i = i + 1
      }
    }
    return Ok(ta_make(rt, kind, out))
  }
  not_impl(rt, kind + "." + m)
}

///|
/// 23.2.5.1.2 / 24.1.1.5: encode the current integer-indexed elements into
/// their Data Block in little-endian order. A view created from an iterable
/// or a length owns a real ArrayBuffer; materialising it lazily is only
/// correct if `.buffer` observes the element bits (NaN payload preservation
/// in `set/bit-precision.js`, `makeArrayBuffer` constructor arguments, …).
fn ta_sync_buffer(
  rt : RT,
  kind : String,
  bid : Int32,
  elems : Array[Value],
) -> Unit {
  let bpe = ta_bpe(kind)
  let mut i = 0
  while i < elems.length() {
    let off = i * bpe
    let v = elems[i]
    if kind == "Float32Array" {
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
    i = i + 1
  }
}

///|
fn call_ta_method(
  rt : RT,
  this_v : Value,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  let tid = obj_id_of(this_v)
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
  let elems = rt.objs[tid].elems
  let n = elems.length()
  // 23.2.5 getters on %TypedArray%.prototype. View state lives in hidden
  // slots on the instance; these are inherited accessors, not own data
  // properties (propertyHelper.js requires `.get` to be callable).
  // 23.2.5.1.3: a receiver WITHOUT [[ViewedArrayBuffer]] — e.g. invoking
  // the getter on %TypedArray%.prototype itself — MUST throw TypeError.
  if (m == "byteLength" || m == "byteOffset" || m == "length" || m == "buffer") &&
    kind == "TypedArray" {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "TypedArray.prototype getter requires a TypedArray receiver",
        ),
      ),
    )
  }
  if m == "byteLength" {
    return Ok(
      match get_prop(rt, tid, "_byteLength") {
        VNum(d) => VNum(d)
        _ => VNum((n * ta_bpe(kind)).to_double())
      },
    )
  }
  if m == "byteOffset" {
    // 23.2.5.1.3: IsDetachedBuffer(buffer) is true → return 0 (web-reality
    // alignment). Must be checked before the cached offset slot.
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
  if m == "length" {
    return Ok(VNum(n.to_double()))
  }
  if m == "buffer" {
    // 23.2.5.1.2 get buffer: a view created from an iterable/length still
    // owns a real Data Block. Materialise it lazily so ordinary typed arrays
    // pay no allocation; `$DETACHBUFFER(sample.buffer)` then observes the
    // same object the view validates against.
    match get_prop(rt, tid, "_buf") {
      VNum(d) => return Ok(VObj(d.to_int()))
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
        out.push(elems[i])
      } else {
        let pair : Array[Value] = [VNum(i.to_double()), elems[i]]
        out.push(make_array(rt, pair))
      }
      i = i + 1
    }
    return Ok(ch27_make_iterator(rt, out))
  }
  if m == "subarray" || m == "slice" {
    let start = c23_norm(to_integer(arg(args, 0), rt), n)
    let mut end = if args.length() > 1 && !is_nullish(arg(args, 1)) {
      c23_norm(to_integer(args[1], rt), n)
    } else {
      n
    }
    if end < start {
      end = start
    }
    let vals : Array[Value] = []
    let mut i = start
    while i < end {
      vals.push(elems[i])
      i = i + 1
    }
    return Ok(ta_make(rt, kind, vals))
  }
  if m == "set" {
    let src = c23_to_list(rt, arg(args, 0))
    let mut offset = to_integer(arg(args, 1), rt)
    if offset < 0 {
      offset = 0
    }
    let mut i = 0
    while i < src.length() {
      if offset + i < n {
        elems[offset + i] = ta_convert(rt, kind, src[i])
      }
      i = i + 1
    }
    return Ok(VUndefined)
  }
  if m == "fill" {
    let v = ta_convert(rt, kind, arg(args, 0))
    let start = c23_norm(to_integer(arg(args, 1), rt), n)
    let end = if args.length() > 2 && !is_nullish(arg(args, 2)) {
      c23_norm(to_integer(args[2], rt), n)
    } else {
      n
    }
    let mut i = start
    while i < end {
      elems[i] = v
      i = i + 1
    }
    return Ok(this_v)
  }
  if m == "forEach" {
    let cb = arg(args, 0)
    let mut i = 0
    while i < n {
      let _ = match
        call_value(rt, VUndefined, cb, [elems[i], VNum(i.to_double()), this_v]) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
      i = i + 1
    }
    return Ok(VUndefined)
  }
  if m == "map" {
    let cb = arg(args, 0)
    let vals : Array[Value] = []
    let mut i = 0
    while i < n {
      let r = match
        call_value(rt, VUndefined, cb, [elems[i], VNum(i.to_double()), this_v]) {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      vals.push(r)
      i = i + 1
    }
    return Ok(ta_make(rt, kind, vals))
  }
  if m == "filter" {
    let cb = arg(args, 0)
    let vals : Array[Value] = []
    let mut i = 0
    while i < n {
      let r = match
        call_value(rt, VUndefined, cb, [elems[i], VNum(i.to_double()), this_v]) {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      if to_boolean(r, rt) {
        vals.push(elems[i])
      }
      i = i + 1
    }
    return Ok(ta_make(rt, kind, vals))
  }
  if m == "reduce" {
    let cb = arg(args, 0)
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
      acc = elems[0]
      i = 1
    }
    while i < n {
      let r = match
        call_value(rt, VUndefined, cb, [
          acc,
          elems[i],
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
    let sep = if m == "join" && args.length() > 0 {
      to_string(args[0], rt)
    } else {
      ","
    }
    let mut out = ""
    let mut i = 0
    while i < n {
      if i > 0 {
        out = out + sep
      }
      out = out + to_string(elems[i], rt)
      i = i + 1
    }
    return Ok(VStr(out))
  }
  if m == "indexOf" {
    let target = arg(args, 0)
    let mut from = if args.length() > 1 && !is_nullish(arg(args, 1)) {
      to_integer(args[1], rt)
    } else {
      0
    }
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
    let mut found = -1
    let mut i = from
    while i < n {
      if spec_same_value_zero(elems[i], target) {
        found = i
        break
      }
      i = i + 1
    }
    return Ok(VNum(found.to_double()))
  }
  if m == "includes" {
    let target = arg(args, 0)
    let mut from = if args.length() > 1 { to_integer(args[1], rt) } else { 0 }
    if from < 0 {
      from = n + from
      if from < 0 {
        from = 0
      }
    }
    // 23.2.5.1.1 / align-detached-buffer-semantics-with-web-reality:
    // ValidateTypedArray runs BEFORE ToIntegerOrInfinity(fromIndex), so the
    // coercion hook may detach the buffer mid-call. Every subsequent
    // Get(O, ToString(k)) then yields undefined, hence `false`.
    match get_prop(rt, tid, "_buf") {
      VNum(d) => if ab_is_detached(rt, d.to_int()) { return Ok(VBool(false)) }
      _ => ()
    }
    let mut hit = false
    let mut i = from
    while i < n {
      if spec_same_value_zero(elems[i], target) {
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
      let t = elems[i]
      elems[i] = elems[j]
      elems[j] = t
      i = i + 1
    }
    return Ok(this_v)
  }
  if m == "sort" {
    let _ = match c23_sort(rt, elems, arg(args, 0)) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    return Ok(this_v)
  }
  if m == "at" {
    let mut i = to_integer(arg(args, 0), rt)
    if i < 0 {
      i = n + i
    }
    if i < 0 || i >= n {
      return Ok(VUndefined)
    }
    return Ok(elems[i])
  }
  not_impl(rt, "TypedArray.prototype." + m)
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
    return call_array_static(rt, slice_str(name, 6, name.length()), args)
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
      return call_ta_static(rt, head, m, args)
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
          let elems : Array[Value] = []
          let mut i = 0
          while i < d.to_int() {
            elems.push(VUndefined)
            i = i + 1
          }
          return Ok(make_array(rt, elems))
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
    "with", "toString", "keys", "values", "entries",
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
  set_global(rt, "Array", array_ctor)

  // %TypedArray%.prototype methods are shared by every concrete kind.
  let tp = proto_of(rt, "TypedArray")
  let tm : Array[String] = [
    "subarray", "slice", "set", "fill", "forEach", "map", "filter", "reduce", "join",
    "toString", "indexOf", "includes", "reverse", "sort", "at", "keys", "values",
    "entries",
  ]
  let mut mi = 0
  while mi < tm.length() {
    def(rt, tp, tm[mi], "TypedArray.prototype." + tm[mi])
    mi = mi + 1
  }
  def_getter(rt, tp, "buffer", "TypedArray.prototype.buffer")
  def_getter(rt, tp, "byteLength", "TypedArray.prototype.byteLength")
  def_getter(rt, tp, "byteOffset", "TypedArray.prototype.byteOffset")
  def_getter(rt, tp, "length", "TypedArray.prototype.length")

  // 23.2.2: %TypedArray% is an intrinsic function object whose .prototype
  // is tp and which is the [[Prototype]] of every concrete constructor.
  // It is NOT installed as a global.
  let ta_ctor = make_native_func(rt, "TypedArray", "TypedArray", "TypedArray")
  let tas : Array[String] = [
    "Int8Array", "Uint8Array", "Uint8ClampedArray", "Int16Array", "Uint16Array",
    "Int32Array", "Uint32Array", "Float32Array", "Float64Array", "BigInt64Array",
    "BigUint64Array",
  ]
  let mut ti = 0
  while ti < tas.length() {
    let tn = tas[ti]
    let ctor = make_native_func(rt, tn, tn, tn)
    let cfid = func_id_of(ctor)
    set_func_prop(rt, cfid, "from", VNative(tn + ".from"))
    set_func_prop(rt, cfid, "of", VNative(tn + ".of"))
    let bpe = ta_bpe(tn)
    set_func_prop(rt, cfid, "BYTES_PER_ELEMENT", VNum(bpe.to_double()))
    let cproto = proto_of(rt, tn)
    if cproto >= 0 {
      set_prop(rt, cproto, "BYTES_PER_ELEMENT", VNum(bpe.to_double()))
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
