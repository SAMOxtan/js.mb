///|
fn call_string_method(
  rt : RT,
  this_v : Value,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if m == "@@iterator" {
    // 22.1.3.32 step 1: RequireObjectCoercible(this value) — null and
    // undefined must throw TypeError instead of stringifying to text.
    if is_nullish(this_v) {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "String.prototype[Symbol.iterator] requires object-coercible this",
          ),
        ),
      )
    }
    return Ok(iter_string_code_points(rt, to_string(this_v, rt)))
  }
  let s = to_string(this_v, rt)
  if m == "toString" || m == "valueOf" {
    return Ok(VStr(s))
  }
  if m == "charAt" || m == "at" {
    let mut i = to_integer(arg(args, 0), rt)
    if m == "at" && i < 0 {
      i = s.length() + i
    }
    if i < 0 || i >= s.length() {
      return Ok(VStr(""))
    }
    return Ok(VStr(slice_str(s, i, i + 1)))
  }
  if m == "charCodeAt" {
    let i = to_integer(arg(args, 0), rt)
    if i < 0 || i >= s.length() {
      return Ok(VNum(nan()))
    }
    return Ok(VNum(s[i].to_int().to_double()))
  }
  if m == "indexOf" || m == "lastIndexOf" || m == "includes" {
    let needle = to_string(arg(args, 0), rt)
    let pos = str_index_of(s, needle, 0)
    if m == "includes" {
      return Ok(VBool(pos >= 0))
    }
    if m == "lastIndexOf" {
      let mut last = -1
      let mut i = 0
      while i + needle.length() <= s.length() {
        if str_index_of(slice_str(s, i, s.length()), needle, 0) == 0 {
          last = i
        }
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
    if needle.length() > s.length() {
      return Ok(VBool(false))
    }
    return Ok(
      VBool(slice_str(s, s.length() - needle.length(), s.length()) == needle),
    )
  }
  if m == "slice" || m == "substring" {
    let n = s.length()
    let mut a = to_integer(arg(args, 0), rt)
    let mut b = if args.length() > 1 { to_integer(arg(args, 1), rt) } else { n }
    if a < 0 {
      a = n + a
    }
    if b < 0 {
      b = n + b
    }
    if a < 0 {
      a = 0
    }
    if b > n {
      b = n
    }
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
    if a < 0 {
      a = n + a
    }
    if a < 0 {
      a = 0
    }
    return Ok(VStr(slice_str(s, a, a + len)))
  }
  if m == "toUpperCase" {
    return Ok(VStr(to_upper(s)))
  }
  if m == "toLowerCase" {
    return Ok(VStr(to_lower(s)))
  }
  if m == "trim" || m == "trimStart" || m == "trimEnd" {
    return Ok(VStr(trim_str(s)))
  }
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
    if n < 0 {
      return Err(FThrow(error_obj(rt, "RangeError", "Invalid repeat count")))
    }
    return Ok(VStr(repeat_str(s, n)))
  }
  if m == "padStart" || m == "padEnd" {
    let target = to_integer(arg(args, 0), rt)
    let fill = if args.length() > 1 { to_string(args[1], rt) } else { " " }
    if target <= s.length() {
      return Ok(VStr(s))
    }
    let pad = repeat_str(fill, target - s.length() + 1)
    let cut = slice_str(pad, 0, target - s.length())
    if m == "padStart" {
      return Ok(VStr(cut + s))
    }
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
    let pos = str_index_of(s, needle, 0)
    if pos < 0 {
      return Ok(VStr(s))
    }
    // 22.2.3.16: a callable replacement is invoked with
    // (matched, offset, string) and thisArgument undefined; its result is
    // ToString'ed. Coercing the function itself to a string (the old
    // behaviour) never called it, which broke every strict-mode `this`
    // assertion that passes a function to String.prototype.replace.
    let rep_value = arg(args, 1)
    let rep = match rep_value {
      VFunc(_) | VNative(_) =>
        match
          call_value(rt, VUndefined, rep_value, [
            VStr(needle),
            VNum(pos.to_double()),
            VStr(s),
          ]) {
          Ok(v) => to_string(v, rt)
          Err(e) => return Err(e)
        }
      _ => to_string(rep_value, rt)
    }
    return Ok(
      VStr(
        slice_str(s, 0, pos) +
        rep +
        slice_str(s, pos + needle.length(), s.length()),
      ),
    )
  }
  if m == "match" {
    return Ok(VBool(str_contains(s, to_string(arg(args, 0), rt))))
  }
  not_impl(rt, "String.prototype." + m)
}

///|
fn call_string_static(
  rt : RT,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if m == "fromCharCode" {
    // 22.1.2.2 / 7.1.10 ToUint16: ToNumber, trunc toward zero, then math
    // modulo 2^16 (always a NON-NEGATIVE integer). Doing this through
    // `to_integer` is wrong twice: it narrows to Int32 (4294967294 saturates
    // to 2147483647 -> 65535) and it can pass an out-of-range Char to
    // char_of, trapping wasm. Both are observable in
    // test/built-ins/String/fromCharCode/S9.7_A2.1.js.
    let mut out = ""
    let mut i = 0
    while i < args.length() {
      let d = to_number(args[i], rt)
      let u = if is_nan(d) || d > 1.0e308 || d < -1.0e308 {
        0
      } else {
        let t = if d < 0.0 { -floor_d(-d) } else { floor_d(d) }
        let m = t % 65536.0
        (if m < 0.0 { m + 65536.0 } else { m }).to_int()
      }
      out = out + char_of(u)
      i = i + 1
    }
    return Ok(VStr(out))
  }
  not_impl(rt, "String." + m)
}

// ---------------------------------------------------------------------------
// Clause 22 entry points (String).

///|
fn call_ch22_text(
  rt : RT,
  this_v : Value,
  name : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if name == "String" {
    return Ok(VStr(to_string(arg(args, 0), rt)))
  }
  if slice_str(name, 0, 17) == "String.prototype." {
    return call_string_method(
      rt,
      this_v,
      slice_str(name, 17, name.length()),
      args,
    )
  }
  if slice_str(name, 0, 7) == "String." {
    return call_string_static(rt, slice_str(name, 7, name.length()), args)
  }
  not_impl(rt, name)
}

///|
fn new_ch22_text(
  rt : RT,
  name : String,
  _args : Array[Value],
) -> Result[Value, Flow] {
  if name == "String" {
    return Ok(VObj(new_obj(rt, "String", proto_of(rt, "String"))))
  }
  not_impl(rt, name)
}

///|
/// 22.1 String.
fn init_ch22_text(rt : RT) -> Unit {
  let sp = proto_of(rt, "String")
  let sm : Array[String] = [
    "charAt", "at", "charCodeAt", "indexOf", "lastIndexOf", "includes", "startsWith",
    "endsWith", "slice", "substring", "substr", "toUpperCase", "toLowerCase", "trim",
    "trimStart", "trimEnd", "split", "repeat", "padStart", "padEnd", "replace", "replaceAll",
    "concat", "toString", "valueOf", "match",
  ]
  let mut si = 0
  while si < sm.length() {
    def(rt, sp, sm[si], "String.prototype." + sm[si])
    si = si + 1
  }
  let string_ctor = make_native_func(rt, "String", "String", "String")
  let sid = func_id_of(string_ctor)
  set_func_prop(rt, sid, "fromCharCode", VNative("String.fromCharCode"))
  set_global(rt, "String", string_ctor)
}
