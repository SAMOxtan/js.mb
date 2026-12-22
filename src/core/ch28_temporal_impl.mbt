///|
/// Temporal semantics (ECMA-262 Temporal / proposal-temporal Stage 4).
///
/// Pure routing-to-semantics layer for the `Temporal.*` dispatch family.
/// No third-party dependency, no FFI: ISO-8601 arithmetic is implemented
/// with integer/decimal-string primitives from the standard library only.
///
/// Internal slots live in the arena object's hidden props under a NUL
/// prefix, so [[OwnPropertyKeys]] never exposes them (10.1.11.1) while
/// brand checks and getters can read them in O(1). The `kind` of the arena
/// object ("Temporal.Instant", …) is the [[TemporalInstant]]-style brand.
///
/// Module boundary: `native_dispatch.mbt` owns name routing,
/// `ch28_temporal.mbt` owns intrinsic registration, this file owns the
/// algorithms. Shared abstractions come from value/spec_ops/ch20 only.

///|
fn tm_hidden(key : String) -> String {
  ch20_hidden("tm:" + key)
}

///|
fn tm_set(rt : RT, id : Int32, key : String, v : Value) -> Unit {
  ch20_hidden_set(rt, id, tm_hidden(key), v)
}

///|
fn tm_get(rt : RT, id : Int32, key : String) -> Value {
  ch20_hidden_get(rt, id, tm_hidden(key))
}

///|
fn tm_brand(cname : String) -> String {
  "Temporal." + cname
}

///|
/// Allocate a Temporal instance with the correct prototype and internal
/// slots. `new_obj` already wires [[Prototype]] to the registered
/// "Temporal.<cname>.prototype" intrinsic.
fn tm_new(rt : RT, cname : String) -> Value {
  VObj(
    new_obj(rt, tm_brand(cname), proto_of(rt, tm_brand(cname) + ".prototype")),
  )
}

///|
/// 28.x RequireInternalSlot: a method/getter invoked with a receiver that
/// is not an instance of the exact Temporal type throws TypeError.
fn tm_require(rt : RT, v : Value, cname : String) -> Result[Int32, Flow] {
  match v {
    VObj(id) =>
      if id >= 0 && id < rt.objs.length() && rt.objs[id].kind == tm_brand(cname) {
        Ok(id)
      } else {
        Err(
          FThrow(
            error_obj(
              rt,
              "TypeError",
              "Temporal." + cname + " method called on incompatible receiver",
            ),
          ),
        )
      }
    _ =>
      Err(
        FThrow(
          error_obj(
            rt,
            "TypeError",
            "Temporal." + cname + " method called on incompatible receiver",
          ),
        ),
      )
  }
}

///|
fn tm_type(rt : RT, msg : String) -> Result[Value, Flow] {
  Err(FThrow(error_obj(rt, "TypeError", msg)))
}

///|
/// 7.1.x ToIntegerWithTruncation / ToPositiveIntegerWithTruncation used by
/// every Temporal constructor and `with` operation. Non-integer finite
/// numbers truncate toward zero; non-finite or non-number -> RangeError.
fn tm_to_int(rt : RT, v : Value) -> Result[Int32, Flow] {
  // 7.1.x ToNumber(Symbol) / ToNumber(BigInt) is a TypeError, not a
  // RangeError; every Temporal constructor observes the distinction
  // (Duration/invalid-type.js).
  match v {
    VSymbol(_) | VBigInt(_) =>
      return Err(
        FThrow(error_obj(rt, "TypeError", "cannot convert to a number")),
      )
    _ => ()
  }
  let d = match to_number_checked(v, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if is_nan(d) || d == inf() || d == 0.0 - inf() {
    return Err(
      FThrow(error_obj(rt, "RangeError", "Temporal: value out of range")),
    )
  }
  let t = if d < 0.0 { ceil_d(d) } else { floor_d(d) }
  if t > 2147483647.0 || t < 0.0 - 2147483648.0 {
    return Err(
      FThrow(error_obj(rt, "RangeError", "Temporal: value out of range")),
    )
  }
  Ok(t.to_int())
}

///|
/// 28.x ToIntegerWithTruncation for Duration fields: NO Int32 ceiling.
/// Duration components reach 104249991374 (days), Number.MAX_SAFE_INTEGER
/// (sub-second units) and ~9.007e24 (nanoseconds). tm_to_int's Int32 bound
/// over-rejects valid durations (R170); the arena stores these as VNum
/// already, so only the three entry conversions need widening.
fn tm_to_int_d(rt : RT, v : Value) -> Result[Double, Flow] {
  match v {
    VSymbol(_) | VBigInt(_) =>
      return Err(
        FThrow(error_obj(rt, "TypeError", "cannot convert to a number")),
      )
    _ => ()
  }
  let d = match to_number_checked(v, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if is_nan(d) || d == inf() || d == 0.0 - inf() {
    return Err(
      FThrow(error_obj(rt, "RangeError", "Temporal: value out of range")),
    )
  }
  Ok(if d < 0.0 { ceil_d(d) } else { floor_d(d) })
}

///|
/// 28.x ToTemporalDurationRecord field conversion: ToNumber, then
/// REQUIRE an integral value. Unlike PrepareTemporalFields'
/// ToIntegerWithTruncation (which accepts 1.7 and truncates it), a
/// duration record field of 1.5 / -1.5 is a RangeError
/// (non-integer-throws-rangeerror.js across 8 Temporal receivers).
/// Only the duration-bag path uses this; every other caller of
/// tm_to_int_d / tm_fields_num keeps truncation semantics.
fn tm_dur_field_num(rt : RT, v : Value) -> Result[Double, Flow] {
  match v {
    VSymbol(_) | VBigInt(_) =>
      return Err(
        FThrow(error_obj(rt, "TypeError", "cannot convert to a number")),
      )
    _ => ()
  }
  let d = match to_number_checked(v, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if is_nan(d) || d == inf() || d == 0.0 - inf() {
    return Err(
      FThrow(error_obj(rt, "RangeError", "Temporal: value out of range")),
    )
  }
  // 28.x: truncate(number) must equal number.
  let t = if d < 0.0 { ceil_d(d) } else { floor_d(d) }
  if t != d {
    return Err(
      FThrow(error_obj(rt, "RangeError", "duration field must be an integer")),
    )
  }
  Ok(d)
}

///|
/// Decimal-string division by 10^k with floor semantics (used for the
/// epochSeconds / epochMilliseconds / epochMicroseconds getters, where a
/// Double would lose nanosecond precision above 2^53).
fn tm_dec_div_floor(s : String, k : Int32) -> String {
  if k == 0 {
    return s
  }
  let neg = s.length() > 0 && s[0].to_int() == 45
  let body = if neg { slice_str(s, 1, s.length()) } else { s }
  let mut digits = ""
  let mut i = 0
  while i < body.length() {
    let ch = body[i].to_int()
    if ch >= 48 && ch <= 57 {
      digits = digits + char_of(body[i].to_int())
    }
    i = i + 1
  }
  if digits.length() == 0 {
    return "0"
  }
  let cut = digits.length() - k
  if cut <= 0 {
    return if neg { "-1" } else { "0" }
  }
  let q = slice_str(digits, 0, cut)
  if neg {
    // floor(-x/10^k) = -ceil(x/10^k): increment when the discarded tail
    // contains any non-zero digit.
    let mut extra = false
    let mut j = cut
    while j < digits.length() {
      if digits[j].to_int() != 48 {
        extra = true
      }
      j = j + 1
    }
    if extra {
      "-" + tm_dec_add_one(q)
    } else if q == "0" {
      "0"
    } else {
      "-" + q
    }
  } else {
    q
  }
}

///|
fn tm_dec_add_one(s : String) -> String {
  let mut out = ""
  let mut carry = 1
  let mut i = s.length() - 1
  while i >= 0 {
    let d = s[i].to_int() - 48 + carry
    if d >= 10 {
      out = (d - 10).to_string() + out
      carry = 1
    } else {
      out = d.to_string() + out
      carry = 0
    }
    i = i - 1
  }
  if carry == 1 {
    "1" + out
  } else {
    out
  }
}

///|
/// Normalise a BigInt / numeric / string epoch-nanoseconds argument to the
/// canonical decimal string. Matches ToTemporalInstant's epochNanoseconds
/// conversion for the primitive forms used by the constructor and `from`.
fn tm_ns_string(rt : RT, v : Value) -> Result[String, Flow] {
  match v {
    VBigInt(s) => Ok(tm_norm_dec(s))
    VNum(d) =>
      if is_nan(d) || d == inf() || d == 0.0 - inf() || d != floor_d(d) {
        Err(
          FThrow(
            error_obj(rt, "RangeError", "epochNanoseconds must be an integer"),
          ),
        )
      } else {
        Ok(tm_norm_dec(format_num(d)))
      }
    VStr(s) => {
      let t = tm_norm_dec(s)
      if t.length() == 0 {
        Err(
          FThrow(
            error_obj(rt, "RangeError", "invalid epoch-nanoseconds string"),
          ),
        )
      } else {
        Ok(t)
      }
    }
    // ToBigInt(false) = 0n and ToBigInt(true) = 1n are both legal
    // epochNanoseconds arguments (argument-convert.js). Keep the same
    // decimal-string internal representation as VBigInt.
    VBool(b) => Ok(if b { "1" } else { "0" })
    _ =>
      Err(
        FThrow(
          error_obj(
            rt, "TypeError", "epochNanoseconds must be a BigInt or integer string",
          ),
        ),
      )
  }
}

///|
/// Canonical decimal: optional leading '-', digits only, no leading zeros.
/// Returns "" when the input is not a decimal integer.
fn tm_norm_dec(s : String) -> String {
  let mut body = s
  let mut neg = false
  if body.length() > 0 && (body[0].to_int() == 45 || body[0].to_int() == 43) {
    neg = body[0].to_int() == 45
    body = slice_str(body, 1, body.length())
  }
  if body.length() == 0 {
    return ""
  }
  let mut digits = ""
  let mut i = 0
  while i < body.length() {
    let ch = body[i].to_int()
    if ch < 48 || ch > 57 {
      return ""
    }
    digits = digits + char_of(body[i].to_int())
    i = i + 1
  }
  let mut j = 0
  while j + 1 < digits.length() && digits[j].to_int() == 48 {
    j = j + 1
  }
  let d = slice_str(digits, j, digits.length())
  if d == "0" {
    return "0"
  }
  if neg {
    "-" + d
  } else {
    d
  }
}

///|
/// Compare two canonical decimal strings (must be tm_norm_dec output).
fn tm_dec_cmp(a : String, b : String) -> Int32 {
  let an = a.length() > 0 && a[0].to_int() == 45
  let bn = b.length() > 0 && b[0].to_int() == 45
  if an != bn {
    return if an { -1 } else { 1 }
  }
  let aa = if an { slice_str(a, 1, a.length()) } else { a }
  let bb = if bn { slice_str(b, 1, b.length()) } else { b }
  let mut r = 0
  if aa.length() > bb.length() {
    r = 1
  } else if aa.length() < bb.length() {
    r = -1
  } else {
    let mut i = 0
    while i < aa.length() {
      if aa[i].to_int() > bb[i].to_int() {
        return if an { -1 } else { 1 }
      }
      if aa[i].to_int() < bb[i].to_int() {
        return if an { 1 } else { -1 }
      }
      i = i + 1
    }
    return 0
  }
  if an {
    0 - r
  } else {
    r
  }
}

///|
/// Instant internal slot must satisfy ±8.64e21 ns (100 million days).
fn tm_check_instant_range(rt : RT, ns : String) -> Result[Unit, Flow] {
  let lim = "8640000000000000000000"
  if tm_dec_cmp(ns, lim) > 0 || tm_dec_cmp(ns, "-" + lim) < 0 {
    return Err(
      FThrow(
        error_obj(rt, "RangeError", "Instant epochNanoseconds out of range"),
      ),
    )
  }
  Ok(())
}
