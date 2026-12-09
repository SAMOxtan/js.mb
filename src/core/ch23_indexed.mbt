fn call_array_method(rt : RT, this_v : Value, m : String, args : Array[Value]) -> Result[Value, Flow] {
  let elems = array_elems(rt, this_v)
  if m == "push" {
    let mut i = 0
    while i < args.length() {
      elems.push(args[i])
      i = i + 1
    }
    return Ok(VNum(elems.length().to_double()))
  }
  if m == "pop" {
    if elems.length() == 0 { return Ok(VUndefined) }
    let v = elems[elems.length() - 1]
    let _ = elems.pop()
    return Ok(v)
  }
  if m == "shift" {
    if elems.length() == 0 { return Ok(VUndefined) }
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
    while elems.length() > 0 { let _ = elems.pop() }
    let mut k = 0
    while k < copy.length() {
      elems.push(copy[k])
      k = k + 1
    }
    return Ok(VNum(elems.length().to_double()))
  }
  if m == "join" || m == "toString" {
    let sep = if m == "join" && args.length() > 0 { to_string(args[0], rt) } else { "," }
    let mut out = ""
    let mut i = 0
    while i < elems.length() {
      if i > 0 { out = out + sep }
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
    let mut start = to_integer(arg(args, 0), rt)
    let mut end = if args.length() > 1 { to_integer(arg(args, 1), rt) } else { n }
    if start < 0 { start = n + start }
    if end < 0 { end = n + end }
    if start < 0 { start = 0 }
    if end > n { end = n }
    let out : Array[Value] = []
    let mut i = start
    while i < end && i < n {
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
  if m == "indexOf" || m == "lastIndexOf" || m == "includes" {
    let target = arg(args, 0)
    let mut found = -1
    let mut i = 0
    while i < elems.length() {
      if spec_same_value_zero(elems[i], target) { found = i }
      i = i + 1
    }
    if m == "includes" { return Ok(VBool(found >= 0)) }
    if m == "lastIndexOf" { return Ok(VNum(found.to_double())) }
    let mut j = 0
    let mut first = -1
    while j < elems.length() {
      if spec_same_value_zero(elems[j], target) { first = j; break }
      j = j + 1
    }
    return Ok(VNum(first.to_double()))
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
    return Ok(this_v)
  }
  if m == "at" {
    let mut i = to_integer(arg(args, 0), rt)
    if i < 0 { i = elems.length() + i }
    if i < 0 || i >= elems.length() { return Ok(VUndefined) }
    return Ok(elems[i])
  }
  if m == "fill" {
    let v = arg(args, 0)
    let mut i = 0
    while i < elems.length() {
      elems[i] = v
      i = i + 1
    }
    return Ok(this_v)
  }
  if m == "forEach" || m == "map" || m == "filter" || m == "some" || m == "every" ||
     m == "find" || m == "findIndex" || m == "reduce" {
    let cb = arg(args, 0)
    let out : Array[Value] = []
    let mut acc = if m == "reduce" { arg(args, 1) } else { VUndefined }
    let mut i = 0
    let mut some = false
    let mut every = true
    let mut found_idx = -1
    while i < elems.length() {
      let e = elems[i]
      let call_args : Array[Value] = if m == "reduce" {
        [acc, e, VNum(i.to_double()), this_v]
      } else {
        [e, VNum(i.to_double()), this_v]
      }
      let r = match call_value(rt, VUndefined, cb, call_args) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      if m == "reduce" { acc = r }
      else if m == "map" { out.push(r) }
      else if m == "filter" {
        if to_boolean(r, rt) { out.push(e) }
      } else if m == "some" {
        if to_boolean(r, rt) { some = true; break }
      } else if m == "every" {
        if to_boolean(r, rt) == false { every = false; break }
      } else if m == "find" {
        if to_boolean(r, rt) { found_idx = i; break }
      } else if m == "findIndex" {
        if to_boolean(r, rt) { found_idx = i; break }
      }
      i = i + 1
    }
    if m == "forEach" { return Ok(VUndefined) }
    if m == "map" || m == "filter" { return Ok(make_array(rt, out)) }
    if m == "reduce" { return Ok(acc) }
    if m == "some" { return Ok(VBool(some)) }
    if m == "every" { return Ok(VBool(every)) }
    if m == "find" {
      if found_idx < 0 { return Ok(VUndefined) }
      return Ok(elems[found_idx])
    }
    return Ok(VNum(found_idx.to_double()))
  }
  if m == "sort" {
    let mut i = 0
    while i < elems.length() {
      let mut j = i + 1
      while j < elems.length() {
        if to_string(elems[j], rt) < to_string(elems[i], rt) {
          let t = elems[i]
          elems[i] = elems[j]
          elems[j] = t
        }
        j = j + 1
      }
      i = i + 1
    }
    return Ok(this_v)
  }
  if m == "flat" {
    let out : Array[Value] = []
    let mut i = 0
    while i < elems.length() {
      if is_array(rt, elems[i]) {
        let ae = array_elems(rt, elems[i])
        let mut j = 0
        while j < ae.length() {
          out.push(ae[j])
          j = j + 1
        }
      } else {
        out.push(elems[i])
      }
      i = i + 1
    }
    return Ok(make_array(rt, out))
  }
  if m == "keys" || m == "values" || m == "entries" {
    let out : Array[Value] = []
    let mut i = 0
    while i < elems.length() {
      if m == "keys" { out.push(VNum(i.to_double())) }
      else if m == "values" { out.push(elems[i]) }
      else {
        let pair : Array[Value] = [VNum(i.to_double()), elems[i]]
        out.push(make_array(rt, pair))
      }
      i = i + 1
    }
    return Ok(make_array(rt, out))
  }
  not_impl(rt, "Array.prototype." + m)
}

fn call_array_static(rt : RT, m : String, args : Array[Value]) -> Result[Value, Flow] {
  if m == "isArray" { return Ok(VBool(is_array(rt, arg(args, 0)))) }
  if m == "of" { return Ok(make_array(rt, args)) }
  if m == "from" {
    let src = arg(args, 0)
    if is_array(rt, src) {
      let src_elems = array_elems(rt, src)
      let out : Array[Value] = []
      let mut i = 0
      while i < src_elems.length() {
        out.push(src_elems[i])
        i = i + 1
      }
      return Ok(make_array(rt, out))
    }
    let s = to_string(src, rt)
    let out2 : Array[Value] = []
    let mut j = 0
    while j < s.length() {
      out2.push(VStr(slice_str(s, j, j + 1)))
      j = j + 1
    }
    return Ok(make_array(rt, out2))
  }
  not_impl(rt, "Array." + m)
}


// ---------------------------------------------------------------------------
// Clause 23 entry points (Array / %ArrayIterator% / TypedArrays).

fn call_ch23(rt : RT, this_v : Value, name : String, args : Array[Value]) -> Result[Value, Flow] {
  if name == "Array" { return new_ch23(rt, name, args) }
  if slice_str(name, 0, 16) == "Array.prototype." {
    return call_array_method(rt, this_v, slice_str(name, 16, name.length()), args)
  }
  if slice_str(name, 0, 6) == "Array." {
    return call_array_static(rt, slice_str(name, 6, name.length()), args)
  }
  not_impl(rt, name)
}

fn new_ch23(rt : RT, name : String, args : Array[Value]) -> Result[Value, Flow] {
  if name == "Array" {
    if args.length() == 1 {
      match args[0] {
        VNum(_) => {
          let n = to_integer(args[0], rt)
          let elems : Array[Value] = []
          let mut i = 0
          while i < n {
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
  not_impl(rt, name)
}

/// 23.1 Array / 23.2 TypedArray Objects.
fn init_ch23(rt : RT) -> Unit {
  let ap = proto_of(rt, "Array")
  let am : Array[String] = [
    "push", "pop", "shift", "unshift", "join", "slice", "concat", "indexOf",
    "lastIndexOf", "includes", "reverse", "sort", "forEach", "map", "filter",
    "reduce", "find", "findIndex", "some", "every", "at", "fill", "flat",
    "toString", "keys", "values", "entries",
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

  let tas : Array[String] = [
    "Int8Array", "Uint8Array", "Uint8ClampedArray", "Int16Array", "Uint16Array",
    "Int32Array", "Uint32Array", "Float32Array", "Float64Array",
    "BigInt64Array", "BigUint64Array",
  ]
  let mut ti = 0
  while ti < tas.length() {
    set_global(rt, tas[ti], make_native_func(rt, tas[ti], tas[ti], tas[ti]))
    ti = ti + 1
  }
}
