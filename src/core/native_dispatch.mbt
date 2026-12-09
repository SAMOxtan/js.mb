/// Native function dispatch. Each intrinsic group is isolated here so the
/// evaluator never needs to know how a built-in is implemented.

fn call_native(rt : RT, this_v : Value, name : String, args : Array[Value]) -> Result[Value, Flow] {
  if name == "parseInt" || name == "parseFloat" || name == "isNaN" || name == "isFinite" {
    return call_number_method(rt, this_v, name, args)
  }
  if name == "eval" { return call_eval(rt, args) }
  if name == "Object.defineProperty" {
    return call_object_method(rt, VUndefined, "defineProperty", args)
  }
  if name == "console.log" || name == "console.warn" || name == "console.error" {
    return call_console(rt, args)
  }
  if slice_str(name, 0, 5) == "Math." { return call_math(rt, slice_str(name, 5, name.length()), args) }
  if slice_str(name, 0, 5) == "JSON." { return call_json(rt, slice_str(name, 5, name.length()), args) }
  if slice_str(name, 0, 8) == "Reflect." { return call_reflect(rt, slice_str(name, 8, name.length()), args) }
  if slice_str(name, 0, 16) == "Array.prototype." {
    return call_array_method(rt, this_v, slice_str(name, 16, name.length()), args)
  }
  if slice_str(name, 0, 17) == "String.prototype." {
    return call_string_method(rt, this_v, slice_str(name, 17, name.length()), args)
  }
  if slice_str(name, 0, 17) == "Object.prototype." {
    return call_object_method(rt, this_v, slice_str(name, 17, name.length()), args)
  }
  if slice_str(name, 0, 17) == "Number.prototype." {
    return call_number_method(rt, this_v, slice_str(name, 17, name.length()), args)
  }
  if slice_str(name, 0, 19) == "Function.prototype." {
    return call_function_method(rt, this_v, slice_str(name, 19, name.length()), args)
  }
  if slice_str(name, 0, 18) == "Promise.prototype." {
    return call_promise_method(rt, this_v, slice_str(name, 18, name.length()), args)
  }
  if slice_str(name, 0, 17) == "RegExp.prototype." {
    return call_regexp_method(rt, this_v, slice_str(name, 17, name.length()), args)
  }
  if slice_str(name, 0, 14) == "Map.prototype." {
    return call_map_method(rt, this_v, slice_str(name, 14, name.length()), args)
  }
  if slice_str(name, 0, 14) == "Set.prototype." {
    return call_set_method(rt, this_v, slice_str(name, 14, name.length()), args)
  }
  if slice_str(name, 0, 7) == "Object." {
    return call_object_method(rt, this_v, slice_str(name, 7, name.length()), args)
  }
  if slice_str(name, 0, 6) == "Array." {
    return call_array_static(rt, slice_str(name, 6, name.length()), args)
  }
  if slice_str(name, 0, 7) == "Number." {
    return call_number_method(rt, this_v, slice_str(name, 7, name.length()), args)
  }
  if slice_str(name, 0, 7) == "String." {
    return call_string_static(rt, slice_str(name, 7, name.length()), args)
  }
  if slice_str(name, 0, 7) == "Symbol." {
    return call_symbol_static(rt, slice_str(name, 7, name.length()), args)
  }
  if slice_str(name, 0, 8) == "Promise." {
    return call_promise_static(rt, slice_str(name, 8, name.length()), args)
  }
  call_global_native(rt, name, args)
}

fn not_impl(rt : RT, name : String) -> Result[Value, Flow] {
  Err(FThrow(error_obj(rt, "TypeError", "builtin '" + name + "' is not implemented")))
}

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

fn call_string_method(rt : RT, this_v : Value, m : String, args : Array[Value]) -> Result[Value, Flow] {
  let s = to_string(this_v, rt)
  if m == "toString" || m == "valueOf" { return Ok(VStr(s)) }
  if m == "charAt" || m == "at" {
    let mut i = to_integer(arg(args, 0), rt)
    if m == "at" && i < 0 { i = s.length() + i }
    if i < 0 || i >= s.length() { return Ok(VStr("")) }
    return Ok(VStr(slice_str(s, i, i + 1)))
  }
  if m == "charCodeAt" {
    let i = to_integer(arg(args, 0), rt)
    if i < 0 || i >= s.length() { return Ok(VNum(nan())) }
    return Ok(VNum(s[i].to_int().to_double()))
  }
  if m == "indexOf" || m == "lastIndexOf" || m == "includes" {
    let needle = to_string(arg(args, 0), rt)
    let pos = str_index_of(s, needle, 0)
    if m == "includes" { return Ok(VBool(pos >= 0)) }
    if m == "lastIndexOf" {
      let mut last = -1
      let mut i = 0
      while i + needle.length() <= s.length() {
        if str_index_of(slice_str(s, i, s.length()), needle, 0) == 0 { last = i }
        i = i + 1
      }
      return Ok(VNum(last.to_double()))
    }
    return Ok(VNum(pos.to_double()))
  }
  if m == "startsWith" {
    let needle = to_string(arg(args, 0), rt)
    return Ok(VBool(slice_str(s, 0, needle.length()) == needle))
  }
  if m == "endsWith" {
    let needle = to_string(arg(args, 0), rt)
    if needle.length() > s.length() { return Ok(VBool(false)) }
    return Ok(VBool(slice_str(s, s.length() - needle.length(), s.length()) == needle))
  }
  if m == "slice" || m == "substring" {
    let n = s.length()
    let mut a = to_integer(arg(args, 0), rt)
    let mut b = if args.length() > 1 { to_integer(arg(args, 1), rt) } else { n }
    if a < 0 { a = n + a }
    if b < 0 { b = n + b }
    if a < 0 { a = 0 }
    if b > n { b = n }
    if a > b {
      let t = a
      a = b
      b = t
    }
    return Ok(VStr(slice_str(s, a, b)))
  }
  if m == "substr" {
    let n = s.length()
    let mut a = to_integer(arg(args, 0), rt)
    let len = if args.length() > 1 { to_integer(arg(args, 1), rt) } else { n }
    if a < 0 { a = n + a }
    if a < 0 { a = 0 }
    return Ok(VStr(slice_str(s, a, a + len)))
  }
  if m == "toUpperCase" { return Ok(VStr(to_upper(s))) }
  if m == "toLowerCase" { return Ok(VStr(to_lower(s))) }
  if m == "trim" || m == "trimStart" || m == "trimEnd" { return Ok(VStr(trim_str(s))) }
  if m == "split" {
    let sep = if args.length() == 0 { "" } else { to_string(args[0], rt) }
    let parts = split_str(s, sep)
    let out : Array[Value] = []
    let mut i = 0
    while i < parts.length() {
      out.push(VStr(parts[i]))
      i = i + 1
    }
    return Ok(make_array(rt, out))
  }
  if m == "repeat" {
    let n = to_integer(arg(args, 0), rt)
    if n < 0 { return Err(FThrow(error_obj(rt, "RangeError", "Invalid repeat count"))) }
    return Ok(VStr(repeat_str(s, n)))
  }
  if m == "padStart" || m == "padEnd" {
    let target = to_integer(arg(args, 0), rt)
    let fill = if args.length() > 1 { to_string(args[1], rt) } else { " " }
    if target <= s.length() { return Ok(VStr(s)) }
    let pad = repeat_str(fill, target - s.length() + 1)
    let cut = slice_str(pad, 0, target - s.length())
    if m == "padStart" { return Ok(VStr(cut + s)) }
    return Ok(VStr(s + cut))
  }
  if m == "concat" {
    let mut out = s
    let mut i = 0
    while i < args.length() {
      out = out + to_string(args[i], rt)
      i = i + 1
    }
    return Ok(VStr(out))
  }
  if m == "replace" || m == "replaceAll" {
    let needle = to_string(arg(args, 0), rt)
    let rep = to_string(arg(args, 1), rt)
    let pos = str_index_of(s, needle, 0)
    if pos < 0 { return Ok(VStr(s)) }
    return Ok(VStr(slice_str(s, 0, pos) + rep + slice_str(s, pos + needle.length(), s.length())))
  }
  if m == "match" {
    return Ok(VBool(str_contains(s, to_string(arg(args, 0), rt))))
  }
  not_impl(rt, "String.prototype." + m)
}

fn call_string_static(rt : RT, m : String, args : Array[Value]) -> Result[Value, Flow] {
  if m == "fromCharCode" {
    let mut out = ""
    let mut i = 0
    while i < args.length() {
      out = out + char_of(to_integer(args[i], rt))
      i = i + 1
    }
    return Ok(VStr(out))
  }
  not_impl(rt, "String." + m)
}

fn call_object_method(rt : RT, this_v : Value, m : String, args : Array[Value]) -> Result[Value, Flow] {
  if m == "keys" || m == "values" || m == "entries" || m == "getOwnPropertyNames" {
    let target = arg(args, 0)
    let ks = spec_own_property_keys(rt, target)
    let out : Array[Value] = []
    let mut i = 0
    while i < ks.length() {
      // 10.4.2 / 10.4.3: "length" is non-enumerable on arrays and strings.
      if ks[i] == "length" && m != "getOwnPropertyNames" {
        i = i + 1
        continue
      }
      if m == "keys" || m == "getOwnPropertyNames" { out.push(VStr(ks[i])) }
      else if m == "values" { out.push(get_value_prop(rt, target, ks[i])) }
      else {
        let pair : Array[Value] = [VStr(ks[i]), get_value_prop(rt, target, ks[i])]
        out.push(make_array(rt, pair))
      }
      i = i + 1
    }
    return Ok(make_array(rt, out))
  }
  if m == "hasOwn" || m == "hasOwnProperty" {
    let target = if m == "hasOwn" { arg(args, 0) } else { this_v }
    let key = to_string(if m == "hasOwn" { arg(args, 1) } else { arg(args, 0) }, rt)
    // 7.3.12 HasOwnProperty (own properties only, not the prototype chain).
    return Ok(VBool(spec_has_own_prop(rt, target, key)))
  }
  if m == "is" {
    // 7.2.9 SameValue.
    return Ok(VBool(spec_same_value(arg(args, 0), arg(args, 1))))
  }
  if m == "isExtensible" {
    // 10.1.3 OrdinaryIsExtensible.
    return Ok(VBool(spec_is_extensible(rt, arg(args, 0))))
  }
  if m == "preventExtensions" {
    // 10.1.4 OrdinaryPreventExtensions.
    let _ = spec_prevent_extensions(rt, arg(args, 0))
    return Ok(arg(args, 0))
  }
  if m == "assign" {
    let target = arg(args, 0)
    let mut i = 1
    while i < args.length() {
      let sid = obj_id_of(args[i])
      if sid >= 0 {
        let ks = own_keys(rt, sid)
        let mut j = 0
        while j < ks.length() {
          set_value_prop(rt, target, ks[j], get_prop(rt, sid, ks[j]))
          j = j + 1
        }
      }
      i = i + 1
    }
    return Ok(target)
  }
  if m == "create" {
    let pid = obj_id_of(arg(args, 0))
    let nid = new_obj(rt, "Object", pid)
    return Ok(VObj(nid))
  }
  if m == "getPrototypeOf" {
    // 10.1.1 OrdinaryGetPrototypeOf.
    return Ok(spec_get_prototype_of(rt, arg(args, 0)))
  }
  if m == "setPrototypeOf" {
    // 10.1.2 OrdinarySetPrototypeOf.
    if spec_set_prototype_of(rt, arg(args, 0), arg(args, 1)) == false {
      return Err(FThrow(error_obj(rt, "TypeError", "Cannot set prototype")))
    }
    return Ok(arg(args, 0))
  }
  if m == "freeze" { return Ok(arg(args, 0)) }
  if m == "toString" {
    let target = if obj_id_of(this_v) >= 0 { this_v } else { arg(args, 0) }
    return Ok(VStr("[object " + to_string(target, rt) + "]"))
  }
  if m == "valueOf" { return Ok(this_v) }
  if m == "isPrototypeOf" {
    return Ok(VBool(false))
  }
  if m == "defineProperty" {
    let target = arg(args, 0)
    let key = to_string(arg(args, 1), rt)
    let desc = obj_id_of(arg(args, 2))
    if desc >= 0 {
      let g = func_id_of(get_prop(rt, desc, "get"))
      let s = func_id_of(get_prop(rt, desc, "set"))
      if g >= 0 || s >= 0 {
        define_accessor(rt, obj_id_of(target), key, g, s)
      } else {
        set_value_prop(rt, target, key, get_prop(rt, desc, "value"))
      }
    }
    return Ok(target)
  }
  not_impl(rt, "Object." + m)
}

fn call_number_method(rt : RT, this_v : Value, m : String, args : Array[Value]) -> Result[Value, Flow] {
  if m == "parseInt" || m == "parseFloat" {
    let s = trim_str(to_string(arg(args, 0), rt))
    let mut i = 0
    let mut neg = false
    if i < s.length() && (s[i].to_int() == 43 || s[i].to_int() == 45) {
      neg = s[i].to_int() == 45
      i = i + 1
    }
    let mut acc = 0.0
    let mut any = false
    while i < s.length() {
      let c = s[i].to_int()
      if c < 48 || c > 57 { break }
      acc = acc * 10.0 + (c - 48).to_double()
      any = true
      i = i + 1
    }
    if m == "parseFloat" && i < s.length() && s[i].to_int() == 46 {
      i = i + 1
      let mut frac = 0.1
      while i < s.length() {
        let c = s[i].to_int()
        if c < 48 || c > 57 { break }
        acc = acc + (c - 48).to_double() * frac
        frac = frac / 10.0
        i = i + 1
      }
    }
    if any == false { return Ok(VNum(nan())) }
    return Ok(VNum(if neg { -acc } else { acc }))
  }
  if m == "isNaN" {
    let d = to_number(arg(args, 0), rt)
    return Ok(VBool(is_nan(d)))
  }
  if m == "isFinite" {
    let d = to_number(arg(args, 0), rt)
    return Ok(VBool(is_nan(d) == false && d < 1.0e308 && d > -1.0e308))
  }
  if m == "isInteger" {
    let d = to_number(arg(args, 0), rt)
    return Ok(VBool(is_nan(d) == false && d == floor_d(d)))
  }
  if m == "toFixed" {
    let d = to_number(this_v, rt)
    let digits = to_integer(arg(args, 0), rt)
    if digits < 0 || digits > 20 {
      return Err(FThrow(error_obj(rt, "RangeError", "toFixed digits out of range")))
    }
    let mut out = format_num(floor_d(d * pow_d(10.0, digits.to_double())) / pow_d(10.0, digits.to_double()))
    if digits > 0 && str_contains(out, ".") == false { out = out + ".0" }
    return Ok(VStr(out))
  }
  if m == "toString" || m == "valueOf" {
    return Ok(if m == "toString" { VStr(to_string(this_v, rt)) } else { VNum(to_number(this_v, rt)) })
  }
  not_impl(rt, "Number." + m)
}

fn call_function_method(rt : RT, this_v : Value, m : String, args : Array[Value]) -> Result[Value, Flow] {
  if m == "call" {
    let t = arg(args, 0)
    let rest : Array[Value] = []
    let mut i = 1
    while i < args.length() {
      rest.push(args[i])
      i = i + 1
    }
    return call_value(rt, t, this_v, rest)
  }
  if m == "apply" {
    let t = arg(args, 0)
    let rest = array_elems(rt, arg(args, 1))
    return call_value(rt, t, this_v, rest)
  }
  if m == "bind" {
    let t = arg(args, 0)
    match this_v {
      VFunc(fid) => {
        let f = rt.funcs[fid]
        let bound = make_func(rt, f.name, f.params, f.body, f.env, false, f.is_async, t, f.native)
        return Ok(bound)
      }
      _ => return Ok(this_v)
    }
  }
  if m == "toString" { return Ok(VStr("function")) }
  not_impl(rt, "Function.prototype." + m)
}

fn call_map_method(rt : RT, this_v : Value, m : String, args : Array[Value]) -> Result[Value, Flow] {
  let id = obj_id_of(this_v)
  if id < 0 { return Ok(VUndefined) }
  if m == "set" {
    set_prop(rt, id, "_" + to_string(arg(args, 0), rt), arg(args, 1))
    return Ok(this_v)
  }
  if m == "get" { return Ok(get_prop(rt, id, "_" + to_string(arg(args, 0), rt))) }
  if m == "has" { return Ok(VBool(has_prop(rt, id, "_" + to_string(arg(args, 0), rt)))) }
  if m == "delete" { return Ok(VBool(delete_prop(rt, id, "_" + to_string(arg(args, 0), rt)))) }
  if m == "clear" { return Ok(VUndefined) }
  not_impl(rt, "Map.prototype." + m)
}

fn call_set_method(rt : RT, this_v : Value, m : String, args : Array[Value]) -> Result[Value, Flow] {
  let id = obj_id_of(this_v)
  if id < 0 { return Ok(VUndefined) }
  let key = "_" + to_string(arg(args, 0), rt)
  if m == "add" {
    set_prop(rt, id, key, arg(args, 0))
    return Ok(this_v)
  }
  if m == "has" { return Ok(VBool(has_prop(rt, id, key))) }
  if m == "delete" { return Ok(VBool(delete_prop(rt, id, key))) }
  not_impl(rt, "Set.prototype." + m)
}

fn call_promise_method(rt : RT, this_v : Value, m : String, args : Array[Value]) -> Result[Value, Flow] {
  let v = promise_value(rt, this_v)
  if m == "then" {
    let cb = arg(args, 0)
    let r = match call_value(rt, VUndefined, cb, [v]) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
    return Ok(make_promise(rt, r))
  }
  if m == "catch" { return Ok(make_promise(rt, v)) }
  if m == "finally" {
    let cb = arg(args, 0)
    let _ = match call_value(rt, VUndefined, cb, []) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
    return Ok(make_promise(rt, v))
  }
  not_impl(rt, "Promise.prototype." + m)
}

fn call_promise_static(rt : RT, m : String, args : Array[Value]) -> Result[Value, Flow] {
  if m == "resolve" { return Ok(make_promise(rt, arg(args, 0))) }
  if m == "reject" { return Ok(make_promise(rt, arg(args, 0))) }
  if m == "all" {
    let elems = array_elems(rt, arg(args, 0))
    let out : Array[Value] = []
    let mut i = 0
    while i < elems.length() {
      out.push(promise_value(rt, elems[i]))
      i = i + 1
    }
    return Ok(make_promise(rt, make_array(rt, out)))
  }
  not_impl(rt, "Promise." + m)
}

fn call_regexp_method(rt : RT, this_v : Value, m : String, args : Array[Value]) -> Result[Value, Flow] {
  let id = obj_id_of(this_v)
  let pat = if id >= 0 { to_string(get_prop(rt, id, "_pattern"), rt) } else { "" }
  let s = to_string(arg(args, 0), rt)
  if m == "test" { return Ok(VBool(str_contains(s, pat))) }
  if m == "exec" {
    if str_contains(s, pat) == false { return Ok(VNull) }
    let one : Array[Value] = [VStr(pat)]
    return Ok(make_array(rt, one))
  }
  if m == "toString" { return Ok(VStr("/" + pat + "/")) }
  not_impl(rt, "RegExp.prototype." + m)
}

fn call_math(rt : RT, m : String, args : Array[Value]) -> Result[Value, Flow] {
  let a = to_number(arg(args, 0), rt)
  let b = to_number(arg(args, 1), rt)
  if m == "abs" { return Ok(VNum(abs_d(a))) }
  if m == "floor" { return Ok(VNum(floor_d(a))) }
  if m == "ceil" { return Ok(VNum(ceil_d(a))) }
  if m == "round" { return Ok(VNum(floor_d(a + 0.5))) }
  if m == "trunc" { return Ok(VNum(if a < 0.0 { ceil_d(a) } else { floor_d(a) })) }
  if m == "sign" {
    if is_nan(a) { return Ok(VNum(nan())) }
    return Ok(VNum(if a > 0.0 { 1.0 } else if a < 0.0 { -1.0 } else { 0.0 }))
  }
  if m == "max" || m == "min" {
    let mut r = if m == "max" { -inf() } else { inf() }
    let mut i = 0
    while i < args.length() {
      let d = to_number(args[i], rt)
      if m == "max" && d > r { r = d }
      if m == "min" && d < r { r = d }
      i = i + 1
    }
    return Ok(VNum(r))
  }
  if m == "pow" { return Ok(VNum(pow_d(a, b))) }
  if m == "sqrt" { return Ok(VNum(sqrt_d(a))) }
  if m == "hypot" {
    let mut sum = 0.0
    let mut i = 0
    while i < args.length() {
      let d = to_number(args[i], rt)
      sum = sum + d * d
      i = i + 1
    }
    return Ok(VNum(sqrt_d(sum)))
  }
  if m == "random" { return Ok(VNum(0.5)) }
  not_impl(rt, "Math." + m)
}

fn call_json(rt : RT, m : String, args : Array[Value]) -> Result[Value, Flow] {
  if m == "stringify" { return Ok(VStr(json_stringify(rt, arg(args, 0), 0))) }
  if m == "parse" {
    let src = to_string(arg(args, 0), rt)
    match parse_expression_source(src) {
      Ok(e) => {
        let v = match eval_expr(rt, 0, VUndefined, e) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
        return Ok(v)
      }
      Err(msg) => return Err(FThrow(error_obj(rt, "SyntaxError", msg)))
    }
  }
  not_impl(rt, "JSON." + m)
}

fn call_reflect(rt : RT, m : String, args : Array[Value]) -> Result[Value, Flow] {
  let target = arg(args, 0)
  let key = to_string(arg(args, 1), rt)
  if m == "get" { return Ok(get_value_prop(rt, target, key)) }
  if m == "set" {
    set_value_prop(rt, target, key, arg(args, 2))
    return Ok(VBool(true))
  }
  if m == "has" { return Ok(VBool(has_prop(rt, obj_id_of(target), key))) }
  if m == "deleteProperty" { return Ok(VBool(delete_prop(rt, obj_id_of(target), key))) }
  if m == "ownKeys" {
    let id = obj_id_of(target)
    let ks = if id >= 0 { own_keys(rt, id) } else { [] }
    let out : Array[Value] = []
    let mut i = 0
    while i < ks.length() {
      out.push(VStr(ks[i]))
      i = i + 1
    }
    return Ok(make_array(rt, out))
  }
  not_impl(rt, "Reflect." + m)
}

fn call_console(rt : RT, args : Array[Value]) -> Result[Value, Flow] {
  let mut out = ""
  let mut i = 0
  while i < args.length() {
    if i > 0 { out = out + " " }
    out = out + to_string(args[i], rt)
    i = i + 1
  }
  rt.output.push(out)
  Ok(VUndefined)
}

fn call_symbol_static(rt : RT, m : String, args : Array[Value]) -> Result[Value, Flow] {
  if m == "for" { return Ok(VSymbol(to_string(arg(args, 0), rt))) }
  not_impl(rt, "Symbol." + m)
}

fn call_eval(rt : RT, args : Array[Value]) -> Result[Value, Flow] {
  let src = to_string(arg(args, 0), rt)
  // 18.2.1.1: a direct eval in strict mode code evaluates its source as
  // strict mode code even when that source has no directive of its own.
  let call_env = if rt.eval_env.length() > 0 { rt.eval_env[0] } else { 0 }
  if rt.strict.length() > 0 && rt.strict[0] {
    exec_program_in(rt, "\"use strict\";\n" + src, call_env)
  } else {
    exec_program_in(rt, src, call_env)
  }
}

fn call_global_native(rt : RT, name : String, args : Array[Value]) -> Result[Value, Flow] {
  if name == "Object" { return call_native_new(rt, "Object", args) }
  if name == "Array" { return call_native_new(rt, "Array", args) }
  if name == "String" { return Ok(VStr(to_string(arg(args, 0), rt))) }
  if name == "Number" { return Ok(VNum(to_number(arg(args, 0), rt))) }
  if name == "Boolean" { return Ok(VBool(to_boolean(arg(args, 0), rt))) }
  if name == "BigInt" {
    let s = to_string(arg(args, 0), rt)
    return Ok(VBigInt(trim_str(s)))
  }
  if name == "Symbol" { return Ok(VSymbol(to_string(arg(args, 0), rt))) }
  if name == "Error" || name == "TypeError" || name == "RangeError" ||
     name == "SyntaxError" || name == "EvalError" || name == "ReferenceError" {
    return Ok(error_obj(rt, name, to_string(arg(args, 0), rt)))
  }
  if name == "Map" || name == "Set" || name == "RegExp" || name == "Promise" || name == "Function" {
    return call_native_new(rt, name, args)
  }
  if name == "parseInt" || name == "parseFloat" || name == "isNaN" || name == "isFinite" {
    return call_number_method(rt, VUndefined, name, args)
  }
  not_impl(rt, name)
}

fn call_native_new(rt : RT, name : String, args : Array[Value]) -> Result[Value, Flow] {
  if name == "Object" {
    let v = arg(args, 0)
    match v {
      VObj(_) | VFunc(_) => return Ok(v)
      _ => return Ok(VObj(new_obj(rt, "Object", proto_of(rt, "Object"))))
    }
  }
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
  if name == "String" { return Ok(VObj(new_obj(rt, "String", proto_of(rt, "String")))) }
  if name == "Number" { return Ok(VObj(new_obj(rt, "Number", proto_of(rt, "Number")))) }
  if name == "Boolean" { return Ok(VObj(new_obj(rt, "Boolean", proto_of(rt, "Boolean")))) }
  if name == "BigInt" { return Ok(VBigInt(to_string(arg(args, 0), rt))) }
  if name == "Error" || name == "TypeError" || name == "RangeError" ||
     name == "SyntaxError" || name == "EvalError" || name == "ReferenceError" {
    return Ok(error_obj(rt, name, to_string(arg(args, 0), rt)))
  }
  if name == "Map" { return Ok(VObj(new_obj(rt, "Map", proto_of(rt, "Map")))) }
  if name == "Set" { return Ok(VObj(new_obj(rt, "Set", proto_of(rt, "Set")))) }
  if name == "Promise" {
    let executor = arg(args, 0)
    let mut result = VUndefined
    if executor is VFunc(_) || executor is VNative(_) {
      let resolve = VNative("Promise.resolve")
      let r = match call_value(rt, VUndefined, executor, [resolve, VNative("Promise.reject")]) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      result = r
    }
    return Ok(make_promise(rt, result))
  }
  if name == "RegExp" {
    let id = new_obj(rt, "RegExp", proto_of(rt, "RegExp"))
    set_prop(rt, id, "_pattern", VStr(to_string(arg(args, 0), rt)))
    return Ok(VObj(id))
  }
  if name == "Function" {
    let n = args.length()
    let params : Array[Param] = []
    let mut i = 0
    while i + 1 < n {
      params.push(PSimple(to_string(args[i], rt)))
      i = i + 1
    }
    let src = if n > 0 { to_string(args[n - 1], rt) } else { "" }
    let body = match parse_program(src) { Ok(ss) => ss; Err(_) => [] }
    // 20.2.1.1: the Function constructor always creates non-strict code
    // unless its body has its own Use Strict Directive.
    let saved_strict = rt.strict[0]
    rt.strict[0] = false
    let f = make_func(rt, "anonymous", params, body, 0, false, false, VUndefined, "")
    rt.strict[0] = saved_strict
    return Ok(f)
  }
  Ok(VObj(new_obj(rt, "Object", proto_of(rt, "Object"))))
}
