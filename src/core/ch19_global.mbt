/// ECMA-262 17th edition (ES2026) clause 19: The Global Object.
///
/// Value properties (undefined / NaN / Infinity) and the global functions
/// (eval, isFinite, isNaN, parseFloat, parseInt, URI handling) live here.
/// Clause 21's Number.parseInt / Number.parseFloat share the same built-in
/// function objects, so both are registered under the same native name and
/// routed into this file.

/// 19.2.5 parseInt ( string [ , radix ] ). The ch19_* helpers below are the
/// shared contract used by the clause-21 Number statics.
fn ch19_parse_int(rt : RT, args : Array[Value]) -> Result[Value, Flow] {
  let s = trim_str(to_string(arg(args, 0), rt))
  let mut radix = if args.length() > 1 { to_integer(args[1], rt) } else { 0 }
  if radix != 0 && (radix < 2 || radix > 36) {
    return Err(FThrow(error_obj(rt, "RangeError", "radix out of range")))
  }
  let mut i = 0
  let mut neg = false
  if i < s.length() && (s[i].to_int() == 43 || s[i].to_int() == 45) {
    neg = s[i].to_int() == 45
    i = i + 1
  }
  // StrNumericLiteral: 0x / 0X prefix selects radix 16 when radix is 0/absent.
  if radix == 0 || radix == 16 {
    if i + 2 <= s.length() && s[i].to_int() == 48 &&
       (s[i + 1].to_int() == 120 || s[i + 1].to_int() == 88) {
      radix = 16
      i = i + 2
    } else if radix == 0 {
      radix = 10
    }
  }
  let mut acc = 0.0
  let mut any = false
  while i < s.length() {
    let c = s[i].to_int()
    let mut d = -1
    if c >= 48 && c <= 57 { d = c - 48 }
    else if c >= 97 && c <= 122 { d = c - 87 }
    else if c >= 65 && c <= 90 { d = c - 55 }
    if d < 0 || d >= radix { break }
    acc = acc * radix.to_double() + d.to_double()
    any = true
    i = i + 1
  }
  if any == false { return Ok(VNum(nan())) }
  Ok(VNum(if neg { -acc } else { acc }))
}

/// 19.2.4 parseFloat ( string ).
fn ch19_parse_float(rt : RT, args : Array[Value]) -> Result[Value, Flow] {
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
  if i < s.length() && s[i].to_int() == 46 {
    i = i + 1
    let mut frac = 0.1
    while i < s.length() {
      let c = s[i].to_int()
      if c < 48 || c > 57 { break }
      acc = acc + (c - 48).to_double() * frac
      frac = frac / 10.0
      any = true
      i = i + 1
    }
  }
  if any == false { return Ok(VNum(nan())) }
  // Exponent part is significant for parseFloat (unlike parseInt).
  if i < s.length() && (s[i].to_int() == 101 || s[i].to_int() == 69) {
    let save = i
    let mut eneg = false
    i = i + 1
    if i < s.length() && (s[i].to_int() == 43 || s[i].to_int() == 45) {
      eneg = s[i].to_int() == 45
      i = i + 1
    }
    let mut e = 0
    let mut edigits = 0
    while i < s.length() {
      let c = s[i].to_int()
      if c < 48 || c > 57 { break }
      e = e * 10 + (c - 48)
      edigits = edigits + 1
      i = i + 1
    }
    if edigits > 0 {
      if e > 400 { e = 400 }
      let mut factor = 1.0
      let mut k = 0
      while k < e {
        factor = factor * 10.0
        k = k + 1
      }
      if eneg { acc = acc / factor } else { acc = acc * factor }
    } else {
      i = save
    }
  }
  Ok(VNum(if neg { -acc } else { acc }))
}

/// 19.2.2 isFinite ( number ): coerces its argument first.
fn ch19_is_nan(rt : RT, args : Array[Value]) -> Result[Value, Flow] {
  let d = to_number(arg(args, 0), rt)
  Ok(VBool(is_nan(d)))
}

/// 19.2.1 isFinite ( number ): coerces its argument first.
fn ch19_is_finite(rt : RT, args : Array[Value]) -> Result[Value, Flow] {
  let d = to_number(arg(args, 0), rt)
  Ok(VBool(is_nan(d) == false && d < inf() && d > 0.0 - inf()))
}

/// 19.2.3 isNaN ( number ) is ch19_is_nan; kept as a named alias because the
/// clause 21 Number.isNaN deliberately does not coerce.

fn call_eval(rt : RT, args : Array[Value]) -> Result[Value, Flow] {
  let src = to_string(arg(args, 0), rt)
  exec_program(rt, src)
}

/// Clause 19 entry: every fully-qualified name owned by this clause arrives
/// here with its full name ("eval", "parseInt", "decodeURI", …).
fn call_ch19(rt : RT, _this_v : Value, name : String, args : Array[Value]) -> Result[Value, Flow] {
  if name == "eval" { return call_eval(rt, args) }
  if name == "parseInt" { return ch19_parse_int(rt, args) }
  if name == "parseFloat" { return ch19_parse_float(rt, args) }
  if name == "isNaN" { return ch19_is_nan(rt, args) }
  if name == "isFinite" { return ch19_is_finite(rt, args) }
  not_impl(rt, name)
}

/// 19.1 Value Properties of the Global Object + 19.2 Function Properties.
fn init_ch19(rt : RT) -> Unit {
  set_global(rt, "undefined", VUndefined)
  set_global(rt, "NaN", VNum(nan()))
  set_global(rt, "Infinity", VNum(inf()))
  set_global(rt, "parseInt", VNative("parseInt"))
  set_global(rt, "parseFloat", VNative("parseFloat"))
  set_global(rt, "isNaN", VNative("isNaN"))
  set_global(rt, "isFinite", VNative("isFinite"))
  set_global(rt, "eval", VNative("eval"))
}
