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


// ---------------------------------------------------------------------------
// Clause 21 entry points (Number / Math / BigInt / Date).

fn call_ch21(rt : RT, this_v : Value, name : String, args : Array[Value]) -> Result[Value, Flow] {
  if name == "Number" { return Ok(VNum(to_number(arg(args, 0), rt))) }
  if name == "BigInt" { return Ok(VBigInt(trim_str(to_string(arg(args, 0), rt)))) }
  if name == "Date" { return Ok(VStr(to_string(this_v, rt))) }
  if slice_str(name, 0, 5) == "Math." {
    return call_math(rt, slice_str(name, 5, name.length()), args)
  }
  if slice_str(name, 0, 17) == "Number.prototype." {
    return call_number_method(rt, this_v, slice_str(name, 17, name.length()), args)
  }
  if slice_str(name, 0, 7) == "Number." {
    return call_number_method(rt, this_v, slice_str(name, 7, name.length()), args)
  }
  not_impl(rt, name)
}

fn new_ch21(rt : RT, name : String, args : Array[Value]) -> Result[Value, Flow] {
  if name == "Number" { return Ok(VObj(new_obj(rt, "Number", proto_of(rt, "Number")))) }
  if name == "BigInt" { return Ok(VBigInt(trim_str(to_string(arg(args, 0), rt)))) }
  if name == "Date" {
    let id = new_obj(rt, "Date", proto_of(rt, "Date"))
    return Ok(VObj(id))
  }
  not_impl(rt, name)
}

/// 21.1 Number / 21.2 Math / 21.3 BigInt / 21.4 Date.
fn init_ch21(rt : RT) -> Unit {
  let np = proto_of(rt, "Number")
  def(rt, np, "toFixed", "Number.prototype.toFixed")
  def(rt, np, "toString", "Number.prototype.toString")
  def(rt, np, "valueOf", "Number.prototype.valueOf")
  let number_ctor = make_native_func(rt, "Number", "Number", "Number")
  let nid = func_id_of(number_ctor)
  // 21.1.2: Number.parseInt / Number.parseFloat are the clause-19 functions.
  set_func_prop(rt, nid, "parseInt", VNative("parseInt"))
  set_func_prop(rt, nid, "parseFloat", VNative("parseFloat"))
  set_func_prop(rt, nid, "isNaN", VNative("Number.isNaN"))
  set_func_prop(rt, nid, "isFinite", VNative("Number.isFinite"))
  set_func_prop(rt, nid, "isInteger", VNative("Number.isInteger"))
  set_func_prop(rt, nid, "MAX_VALUE", VNum(1.7976931348623157e308))
  set_func_prop(rt, nid, "MIN_VALUE", VNum(5.0e-324))
  set_func_prop(rt, nid, "NaN", VNum(nan()))
  set_func_prop(rt, nid, "POSITIVE_INFINITY", VNum(inf()))
  set_func_prop(rt, nid, "NEGATIVE_INFINITY", VNum(-inf()))
  set_func_prop(rt, nid, "EPSILON", VNum(2.220446049250313e-16))
  set_global(rt, "Number", number_ctor)

  set_global(rt, "BigInt", make_native_func(rt, "BigInt", "BigInt", "BigInt"))

  let math = new_obj(rt, "Math", proto_of(rt, "Object"))
  let mf : Array[String] = [
    "abs", "floor", "ceil", "round", "trunc", "sign", "max", "min", "pow",
    "sqrt", "hypot", "random",
  ]
  let mut fi = 0
  while fi < mf.length() {
    def(rt, math, mf[fi], "Math." + mf[fi])
    fi = fi + 1
  }
  set_prop(rt, math, "PI", VNum(3.141592653589793))
  set_prop(rt, math, "E", VNum(2.718281828459045))
  set_prop(rt, math, "LN2", VNum(0.6931471805599453))
  set_prop(rt, math, "LN10", VNum(2.302585092994046))
  set_prop(rt, math, "SQRT2", VNum(1.4142135623730951))
  set_global(rt, "Math", VObj(math))

  set_global(rt, "Date", make_native_func(rt, "Date", "Date", "Date"))
}
