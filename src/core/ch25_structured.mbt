///|
/// Clause 25: Structured Data — JSON (25.1), ArrayBuffer (25.2/25.3),
/// DataView (25.4) and Atomics (25.5). Owned by impl-data.

// Int64-safe integer conversions (shared floor_d/to_uint32 truncate at 2^31,
// corrupting uint32/int32 DataView & Atomics values over the full range).
fn c25_floor(d : Double) -> Double {
  let i = d.to_int64()
  let f = i.to_double()
  if d < f {
    f - 1.0
  } else {
    f
  }
}

///|
/// 7.1.5 ToIntegerOrInfinity: NaN and -0 both become +0; a finite
/// double with |d| >= 2**63 is already an integer; otherwise truncate
/// toward zero. Atomics.store returns THIS value, not the ContentType
/// wrap performed by SetValueInBuffer.
fn c25_to_integer_or_infinity(d : Double) -> Double {
  if is_nan(d) || d == 0.0 {
    return 0.0
  }
  if d >= 9223372036854775808.0 || d <= 0.0 - 9223372036854775808.0 {
    return d
  }
  if d < 0.0 {
    0.0 - c25_floor(0.0 - d)
  } else {
    c25_floor(d)
  }
}

///|
fn c25_ceil(d : Double) -> Double {
  let i = d.to_int64()
  let f = i.to_double()
  if d > f {
    f + 1.0
  } else {
    f
  }
}

///|
fn c25_mod_u(x : Double, m : Double) -> Double {
  x - m * c25_floor(x / m)
}

///|
/// 7.1.7 ToUint32 as a Double, correct over the full 32-bit range.
fn c25_to_uint32(v : Value, rt : RT) -> Double {
  let d = to_number(v, rt)
  if is_nan(d) || d == inf() || d == 0.0 - inf() || d == 0.0 {
    return 0.0
  }
  let t = if d < 0.0 { c25_ceil(d) } else { c25_floor(d) }
  c25_mod_u(t, 4294967296.0)
}

///|
/// 7.1.6 ToInt32.
fn c25_to_int32(v : Value, rt : RT) -> Int32 {
  let u = c25_to_uint32(v, rt)
  let s = if u >= 2147483648.0 { u - 4294967296.0 } else { u }
  s.to_int()
}

// ===========================================================================
// Little / big endian byte codecs over a byte Data Block (ArrayBuffer.elems).
// Written in the Double domain so we never rely on fixed-width Int bit ops.

///|
fn dv_read_uint(
  rt : RT,
  bufid : Int32,
  off : Int32,
  nbytes : Int32,
  little : Bool,
) -> Double {
  let mut acc = 0.0
  let mut i = 0
  while i < nbytes {
    let b = ab_get_byte(rt, bufid, off + i)
    let shift = if little { i } else { nbytes - 1 - i }
    acc = acc + b.to_double() * pow_d(2.0, (shift * 8).to_double())
    i = i + 1
  }
  acc
}

///|
fn dv_write_uint(
  rt : RT,
  bufid : Int32,
  off : Int32,
  nbytes : Int32,
  little : Bool,
  val : Double,
) -> Unit {
  // Use Int64 so values up to 2^32 are not truncated by 32-bit Int (floor_d
  // is unsafe above 2^31). `val` is always an integer-valued Double here.
  let iv = val.to_int64()
  let mask = (255).to_int64()
  let mut i = 0
  while i < nbytes {
    let shift = if little { i } else { nbytes - 1 - i }
    let b = ((iv >> (shift * 8)) & mask).to_int()
    ab_set_byte(rt, bufid, off + i, b)
    i = i + 1
  }
}

///|
/// Two's-complement sign extension of an unsigned value of `nbytes`.
fn dv_sign_extend(u : Double, nbytes : Int32) -> Double {
  let bits = nbytes * 8
  let half = pow_d(2.0, (bits - 1).to_double())
  if u >= half {
    u - pow_d(2.0, bits.to_double())
  } else {
    u
  }
}

///|
/// IEEE-754 binary64 encode -> 8 little-endian bytes. Mantissa assembly uses
/// Int64 so bits above 2^31 are not lost by the 32-bit Int floor path.
fn f64_encode_bytes(d : Double) -> Array[Int32] {
  let neg = d < 0.0 || (d == 0.0 && 1.0 / d < 0.0)
  let a = abs_d(d)
  let two52 = 4503599627370496.0
  let mut expi : Int64 = (0).to_int64()
  let mut manti : Int64 = (0).to_int64()
  if is_nan(d) {
    expi = (2047).to_int64()
    manti = (1).to_int64() << 51
  } else if a == inf() {
    expi = (2047).to_int64()
    manti = (0).to_int64()
  } else if a == 0.0 {
    expi = (0).to_int64()
    manti = (0).to_int64()
  } else {
    let mut e = 0
    let mut x = a
    while x >= 2.0 {
      x = x / 2.0
      e = e + 1
    }
    while x < 1.0 {
      x = x * 2.0
      e = e - 1
    }
    if e >= -1022 {
      expi = (e + 1023).to_int64()
      // For a normal double, (x - 1.0) * 2^52 is EXACTLY the integer
      // mantissa field (already < 2^52). Adding 0.5 at the 2^52 scale
      // (ULP == 1) rounds to the next even integer and shifts the value
      // by one ULP — e.g. 4000.0000000000005 became 4000.000000000001.
      manti = ((x - 1.0) * two52).to_int64()
      if manti >= two52.to_int64() {
        manti = (0).to_int64()
        expi = expi + (1).to_int64()
      }
    } else {
      expi = (0).to_int64()
      manti = (a / pow_d(2.0, -1022.0) * two52 + 0.5).to_int64()
    }
  }
  let mut word = manti | (expi << 52)
  if neg {
    word = word | ((1).to_int64() << 63)
  }
  let mask = (255).to_int64()
  let out : Array[Int32] = []
  let mut i = 0
  while i < 8 {
    out.push(((word >> (i * 8)) & mask).to_int())
    i = i + 1
  }
  out
}

///|
fn f64_decode_bytes(
  b0 : Int32,
  b1 : Int32,
  b2 : Int32,
  b3 : Int32,
  b4 : Int32,
  b5 : Int32,
  b6 : Int32,
  b7 : Int32,
) -> Double {
  let mant = b0.to_double() +
    b1.to_double() * 256.0 +
    b2.to_double() * 65536.0 +
    b3.to_double() * pow_d(2.0, 24.0) +
    b4.to_double() * pow_d(2.0, 32.0) +
    b5.to_double() * pow_d(2.0, 40.0) +
    mod_u(b6.to_double(), 16.0) * pow_d(2.0, 48.0)
  let expf = floor_d(b6.to_double() / 16.0) +
    mod_u(b7.to_double(), 128.0) * 16.0
  let sign = if b7 >= 128 { -1.0 } else { 1.0 }
  if expf >= 2047.0 {
    if mant != 0.0 {
      nan()
    } else {
      sign * inf()
    }
  } else if expf == 0.0 {
    sign * (mant / pow_d(2.0, 52.0)) * pow_d(2.0, -1022.0)
  } else {
    sign * (1.0 + mant / pow_d(2.0, 52.0)) * pow_d(2.0, expf - 1023.0)
  }
}

///|
/// IEEE-754 binary32 encode -> 4 little-endian bytes.
fn f32_encode_bytes(d : Double) -> Array[Int32] {
  let out : Array[Int32] = []
  let neg = d < 0.0 || (d == 0.0 && 1.0 / d < 0.0)
  let a = abs_d(d)
  let mut expf = 0
  let mut mant = 0.0
  if is_nan(d) {
    expf = 255
    mant = pow_d(2.0, 22.0)
  } else if a == inf() {
    expf = 255
    mant = 0.0
  } else if a == 0.0 {
    expf = 0
    mant = 0.0
  } else {
    let mut e = 0
    let mut x = a
    while x >= 2.0 {
      x = x / 2.0
      e = e + 1
    }
    while x < 1.0 {
      x = x * 2.0
      e = e - 1
    }
    if e >= -126 && e <= 127 {
      expf = e + 127
      mant = floor_d((x - 1.0) * pow_d(2.0, 23.0) + 0.5)
      if mant >= pow_d(2.0, 23.0) {
        mant = 0.0
        expf = expf + 1
      }
    } else if e < -126 {
      expf = 0
      mant = floor_d(a / pow_d(2.0, -126.0) * pow_d(2.0, 23.0) + 0.5)
    } else {
      expf = 255
      mant = 0.0
    }
  }
  let b0 = mod_u(floor_d(mant), 256.0).to_int()
  let b1 = mod_u(floor_d(mant / pow_d(2.0, 8.0)), 256.0).to_int()
  let b2 = mod_u(floor_d(mant / pow_d(2.0, 16.0)), 128.0).to_int() +
    mod_u(expf.to_double(), 2.0).to_int() * 128
  let b3 = floor_d(expf.to_double() / 2.0).to_int() +
    (if neg { 128 } else { 0 })
  out.push(b0)
  out.push(b1)
  out.push(b2)
  out.push(b3)
  out
}

///|
fn f32_decode_bytes(b0 : Int32, b1 : Int32, b2 : Int32, b3 : Int32) -> Double {
  let mant = b0.to_double() +
    b1.to_double() * 256.0 +
    mod_u(b2.to_double(), 128.0) * 65536.0
  let e0 = if b2 >= 128 { 1.0 } else { 0.0 }
  let expf = e0 + mod_u(b3.to_double(), 128.0) * 2.0
  let sign = if b3 >= 128 { -1.0 } else { 1.0 }
  if expf >= 255.0 {
    if mant != 0.0 {
      nan()
    } else {
      sign * inf()
    }
  } else if expf == 0.0 {
    sign * (mant / pow_d(2.0, 23.0)) * pow_d(2.0, -126.0)
  } else {
    sign * (1.0 + mant / pow_d(2.0, 23.0)) * pow_d(2.0, expf - 127.0)
  }
}

///|
/// IEEE-754 binary16 <-> Double. 2^k for the half exponent range
/// (-24..15) is built by exact doublings/halvings, so every product below
/// is a precisely representable Double (no libm dependency).
fn f16_pow2(k : Int32) -> Double {
  let mut r = 1.0
  let mut i = 0
  if k >= 0 {
    while i < k {
      r = r * 2.0
      i = i + 1
    }
  } else {
    while i < 0 - k {
      r = r / 2.0
      i = i + 1
    }
  }
  r
}

///|
fn f16_decode_bits(bits : Int32) -> Double {
  let sign = if (bits & 32768) != 0 { 0.0 - 1.0 } else { 1.0 }
  let eh = (bits >> 10) & 31
  let fh = bits & 1023
  if eh == 31 {
    if fh == 0 {
      return sign * inf()
    }
    return nan()
  }
  if eh == 0 {
    // Half subnormals: fh * 2^-24 (NOT float32's 2^-149 subnormal step).
    return sign * fh.to_double() * f16_pow2(0 - 24)
  }
  sign * (1.0 + fh.to_double() / 1024.0) * f16_pow2(eh - 15)
}

///|
fn f16_encode_bits(d : Double) -> Int32 {
  let be = f64_encode_bytes(d)
  let neg = if (be[7] & 128) != 0 { 32768 } else { 0 }
  let e11 = (be[7] & 127) * 16 + (be[6] >> 4)
  let mhi = be[6] & 15
  let mant_nonzero = mhi != 0 || be[5] != 0 || be[4] != 0 ||
    be[3] != 0 || be[2] != 0 || be[1] != 0 || be[0] != 0
  if e11 == 2047 {
    return neg + 31744 + (if mant_nonzero { 512 } else { 0 })
  }
  if e11 == 0 {
    // A double zero/subnormal is far below half's smallest subnormal.
    return neg
  }
  // Exact 53-bit significand (implicit bit at 2^52) as a Double.
  let sig = (16 + mhi).to_double() * 281474976710656.0 +
    be[5].to_double() * 1099511627776.0 +
    be[4].to_double() * 4294967296.0 +
    be[3].to_double() * 16777216.0 +
    be[2].to_double() * 65536.0 +
    be[1].to_double() * 256.0 +
    be[0].to_double()
  let mut eh = e11 - 1008
  // Normal halves keep 10 stored mantissa bits (shift 42 from the
  // 53-bit significand); subnormal halves step by 2^-24.
  let shift = if eh >= 1 { 42 } else { 43 - eh }
  if shift > 60 {
    return neg
  }
  let q = sig / f16_pow2(shift)
  let m0 = floor_d(q)
  let frac = q - m0
  let mut m = m0.to_int()
  // Round to nearest, ties to even (the half's implicit/explicit LSB).
  if frac > 0.5 || (frac == 0.5 && (m & 1) != 0) {
    m = m + 1
  }
  if eh >= 1 {
    if m >= 2048 {
      eh = eh + 1
      m = 1024
    }
    if eh >= 31 {
      return neg + 31744
    }
    return neg + (eh << 10) + (m - 1024)
  }
  // m == 1024 is exactly the smallest normal half (eh=1, mant=0).
  neg + m
}

///|
fn dv_read_f16(rt : RT, bufid : Int32, off : Int32, little : Bool) -> Double {
  let b0 = ab_get_byte(rt, bufid, off)
  let b1 = ab_get_byte(rt, bufid, off + 1)
  let bits = if little { b0 + b1 * 256 } else { b1 + b0 * 256 }
  f16_decode_bits(bits)
}

///|
fn dv_write_f16(
  rt : RT,
  bufid : Int32,
  off : Int32,
  little : Bool,
  d : Double,
) -> Unit {
  let bits = f16_encode_bits(d)
  let b0 = bits & 255
  let b1 = (bits >> 8) & 255
  ab_set_byte(rt, bufid, off, if little { b0 } else { b1 })
  ab_set_byte(rt, bufid, off + 1, if little { b1 } else { b0 })
}

///|
fn dv_read_f64(rt : RT, bufid : Int32, off : Int32, little : Bool) -> Double {
  let b : Array[Int32] = []
  let mut i = 0
  while i < 8 {
    b.push(ab_get_byte(rt, bufid, off + i))
    i = i + 1
  }
  if little {
    f64_decode_bytes(b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7])
  } else {
    f64_decode_bytes(b[7], b[6], b[5], b[4], b[3], b[2], b[1], b[0])
  }
}

///|
fn dv_write_f64(
  rt : RT,
  bufid : Int32,
  off : Int32,
  little : Bool,
  d : Double,
) -> Unit {
  let be = f64_encode_bytes(d)
  let mut i = 0
  while i < 8 {
    let bb = if little { be[i] } else { be[7 - i] }
    ab_set_byte(rt, bufid, off + i, bb)
    i = i + 1
  }
}

///|
fn dv_read_f32(rt : RT, bufid : Int32, off : Int32, little : Bool) -> Double {
  let b : Array[Int32] = []
  let mut i = 0
  while i < 4 {
    b.push(ab_get_byte(rt, bufid, off + i))
    i = i + 1
  }
  if little {
    f32_decode_bytes(b[0], b[1], b[2], b[3])
  } else {
    f32_decode_bytes(b[3], b[2], b[1], b[0])
  }
}

///|
fn dv_write_f32(
  rt : RT,
  bufid : Int32,
  off : Int32,
  little : Bool,
  d : Double,
) -> Unit {
  let be = f32_encode_bytes(d)
  let mut i = 0
  while i < 4 {
    let bb = if little { be[i] } else { be[3 - i] }
    ab_set_byte(rt, bufid, off + i, bb)
    i = i + 1
  }
}

// ===========================================================================
// 25.1 JSON.parse — recursive-descent parser (replaces the legacy eval path).

///|
fn c25_is_callable(v : Value) -> Bool {
  match v {
    VFunc(_) | VNative(_) => true
    _ => false
  }
}

///|
fn c25_hexval(c : Int32) -> Int32 {
  if c >= 48 && c <= 57 {
    c - 48
  } else if c >= 97 && c <= 102 {
    c - 97 + 10
  } else if c >= 65 && c <= 70 {
    c - 65 + 10
  } else {
    -1
  }
}

///|
fn c25_skip_ws(src : String, pos : Array[Int32]) -> Unit {
  let n = src.length()
  let mut i = pos[0]
  let mut go = true
  while go && i < n {
    let c = src[i].to_int()
    if c == 32 || c == 9 || c == 10 || c == 13 {
      i = i + 1
    } else {
      go = false
    }
  }
  pos[0] = i
}

///|
fn c25_parse_string(src : String, pos : Array[Int32]) -> Result[String, String] {
  let n = src.length()
  let mut i = pos[0]
  if i >= n || src[i].to_int() != 34 {
    return Err("Unexpected token in JSON")
  }
  i = i + 1
  let mut out = ""
  let mut done = false
  while done == false {
    if i >= n {
      return Err("Unterminated string in JSON")
    }
    let c = src[i].to_int()
    if c == 34 {
      i = i + 1
      done = true
    } else if c == 92 {
      i = i + 1
      if i >= n {
        return Err("Unterminated string in JSON")
      }
      let e = src[i].to_int()
      if e == 34 {
        out = out + "\""
        i = i + 1
      } else if e == 92 {
        out = out + "\\"
        i = i + 1
      } else if e == 47 {
        out = out + "/"
        i = i + 1
      } else if e == 98 {
        out = out + char_of(8)
        i = i + 1
      } else if e == 102 {
        out = out + char_of(12)
        i = i + 1
      } else if e == 110 {
        out = out + char_of(10)
        i = i + 1
      } else if e == 114 {
        out = out + char_of(13)
        i = i + 1
      } else if e == 116 {
        out = out + char_of(9)
        i = i + 1
      } else if e == 117 {
        if i + 4 >= n {
          return Err("Invalid unicode escape in JSON")
        }
        let h1 = c25_hexval(src[i + 1].to_int())
        let h2 = c25_hexval(src[i + 2].to_int())
        let h3 = c25_hexval(src[i + 3].to_int())
        let h4 = c25_hexval(src[i + 4].to_int())
        if h1 < 0 || h2 < 0 || h3 < 0 || h4 < 0 {
          return Err("Invalid unicode escape in JSON")
        }
        let code = ((h1 * 16 + h2) * 16 + h3) * 16 + h4
        out = out + char_of(code)
        i = i + 5
      } else {
        return Err("Invalid escape in JSON")
      }
    } else {
      // 25.1.1.1 JSONStringCharacter: SourceCharacter but not `"` or `\`
      // or U+0000 through U+001F. An unescaped control character is a
      // SyntaxError; only \uHHHH / short escapes may carry those code
      // points (15.12.1.1-g4-*, 15.12.2-2-*).
      if c < 32 {
        return Err("Unescaped control character in JSON string")
      }
      out = out + char_of(c)
      i = i + 1
    }
  }
  pos[0] = i
  Ok(out)
}

///|
fn c25_parse_number(
  rt : RT,
  src : String,
  pos : Array[Int32],
) -> Result[Value, String] {
  let n = src.length()
  let start = pos[0]
  let mut i = pos[0]
  if i < n && src[i].to_int() == 45 {
    i = i + 1
  }
  let int_start = i
  let mut digits = 0
  while i < n && src[i].to_int() >= 48 && src[i].to_int() <= 57 {
    i = i + 1
    digits = digits + 1
  }
  if digits == 0 {
    return Err("Unexpected token in JSON")
  }
  // JSON forbids leading zeros ("01").
  if digits > 1 && src[int_start].to_int() == 48 {
    return Err("Unexpected token in JSON")
  }
  if i < n && src[i].to_int() == 46 {
    i = i + 1
    let mut f = 0
    while i < n && src[i].to_int() >= 48 && src[i].to_int() <= 57 {
      i = i + 1
      f = f + 1
    }
    if f == 0 {
      return Err("Unexpected token in JSON")
    }
  }
  if i < n && (src[i].to_int() == 101 || src[i].to_int() == 69) {
    i = i + 1
    if i < n && (src[i].to_int() == 43 || src[i].to_int() == 45) {
      i = i + 1
    }
    let mut e = 0
    while i < n && src[i].to_int() >= 48 && src[i].to_int() <= 57 {
      i = i + 1
      e = e + 1
    }
    if e == 0 {
      return Err("Unexpected token in JSON")
    }
  }
  let text = slice_str(src, start, i)
  pos[0] = i
  Ok(VNum(to_number(VStr(text), rt)))
}

///|
/// Hidden per-holder table of original JSON source texts for primitive
/// values (25.5.1.1 reviver `context.source`). Keys are NUL-prefixed hidden
/// slots so they never show up in Object.keys / getOwnPropertyNames.
fn c25_src_key() -> String {
  ch20_hidden("c25_sources")
}

///|
fn c25_set_source(rt : RT, holder : Int32, key : String, text : String) -> Unit {
  let cur = ch20_hidden_get(rt, holder, c25_src_key())
  let mut sid = -1
  match cur {
    VObj(x) => sid = x
    _ => {
      sid = new_obj(rt, "Object", -1)
      ch20_hidden_set(rt, holder, c25_src_key(), VObj(sid))
    }
  }
  set_prop(rt, sid, key, VStr(text))
}

///|
fn c25_source_of(rt : RT, holder : Value, key : String) -> Value {
  let id = obj_id_of(holder)
  if id < 0 || id >= rt.objs.length() {
    return VUndefined
  }
  match ch20_hidden_get(rt, id, c25_src_key()) {
    VObj(sid) => get_prop(rt, sid, key)
    _ => VUndefined
  }
}

///|
fn c25_parse_array(
  rt : RT,
  src : String,
  pos : Array[Int32],
) -> Result[Value, String] {
  let n = src.length()
  pos[0] = pos[0] + 1
  let elems : Array[Value] = []
  c25_skip_ws(src, pos)
  if pos[0] < n && src[pos[0]].to_int() == 93 {
    pos[0] = pos[0] + 1
    return Ok(make_array(rt, elems))
  }
  let src_texts : Array[String] = []
  let mut done = false
  while done == false {
    c25_skip_ws(src, pos)
    let start = pos[0]
    let v = match c25_parse_value(rt, src, pos) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    // 25.5.1.1: only primitive values get a `source` context property;
    // nested Array/Object values get a context with no properties.
    let st = if obj_id_of(v) < 0 { slice_str(src, start, pos[0]) } else { "" }
    src_texts.push(st)
    elems.push(v)
    c25_skip_ws(src, pos)
    if pos[0] >= n {
      return Err("Unexpected end of JSON input")
    }
    let c = src[pos[0]].to_int()
    if c == 44 {
      pos[0] = pos[0] + 1
    } else if c == 93 {
      pos[0] = pos[0] + 1
      done = true
    } else {
      return Err("Unexpected token in JSON")
    }
  }
  let arr = make_array(rt, elems)
  let aid = obj_id_of(arr)
  let mut si = 0
  while si < src_texts.length() {
    if src_texts[si].length() > 0 {
      c25_set_source(rt, aid, si.to_string(), src_texts[si])
    }
    si = si + 1
  }
  Ok(arr)
}

///|
fn c25_parse_object(
  rt : RT,
  src : String,
  pos : Array[Int32],
) -> Result[Value, String] {
  let n = src.length()
  pos[0] = pos[0] + 1
  let obj = new_obj(rt, "Object", proto_of(rt, "Object"))
  c25_skip_ws(src, pos)
  if pos[0] < n && src[pos[0]].to_int() == 125 {
    pos[0] = pos[0] + 1
    return Ok(VObj(obj))
  }
  let mut done = false
  while done == false {
    c25_skip_ws(src, pos)
    if pos[0] >= n || src[pos[0]].to_int() != 34 {
      return Err("Expected property name in JSON")
    }
    let key = match c25_parse_string(src, pos) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    c25_skip_ws(src, pos)
    if pos[0] >= n || src[pos[0]].to_int() != 58 {
      return Err("Expected ':' in JSON")
    }
    pos[0] = pos[0] + 1
    c25_skip_ws(src, pos)
    let start = pos[0]
    let v = match c25_parse_value(rt, src, pos) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    set_prop(rt, obj, key, v)
    if obj_id_of(v) < 0 {
      c25_set_source(rt, obj, key, slice_str(src, start, pos[0]))
    }
    c25_skip_ws(src, pos)
    if pos[0] >= n {
      return Err("Unexpected end of JSON input")
    }
    let c = src[pos[0]].to_int()
    if c == 44 {
      pos[0] = pos[0] + 1
    } else if c == 125 {
      pos[0] = pos[0] + 1
      done = true
    } else {
      return Err("Unexpected token in JSON")
    }
  }
  Ok(VObj(obj))
}

///|
fn c25_parse_value(
  rt : RT,
  src : String,
  pos : Array[Int32],
) -> Result[Value, String] {
  c25_skip_ws(src, pos)
  let n = src.length()
  let i = pos[0]
  if i >= n {
    return Err("Unexpected end of JSON input")
  }
  let c = src[i].to_int()
  if c == 34 {
    let s = match c25_parse_string(src, pos) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(VStr(s))
  }
  if c == 91 {
    return c25_parse_array(rt, src, pos)
  }
  if c == 123 {
    return c25_parse_object(rt, src, pos)
  }
  if c == 116 {
    if i + 4 <= n && slice_str(src, i, i + 4) == "true" {
      pos[0] = i + 4
      return Ok(VBool(true))
    }
    return Err("Unexpected token in JSON")
  }
  if c == 102 {
    if i + 5 <= n && slice_str(src, i, i + 5) == "false" {
      pos[0] = i + 5
      return Ok(VBool(false))
    }
    return Err("Unexpected token in JSON")
  }
  if c == 110 {
    if i + 4 <= n && slice_str(src, i, i + 4) == "null" {
      pos[0] = i + 4
      return Ok(VNull)
    }
    return Err("Unexpected token in JSON")
  }
  c25_parse_number(rt, src, pos)
}

///|
/// 25.5.1.1 InternalizeJSONProperty step 4.c.iii: this is
/// val.[[DefineOwnProperty]](P, desc), NOT CreateDataPropertyOrThrow.
/// A false result (e.g. an own non-configurable property) is silently
/// ignored; only an abrupt completion from the Proxy trap propagates.
fn c25_iv_cdp(
  rt : RT,
  out : Value,
  key : String,
  v : Value,
) -> Result[Unit, Flow] {
  let oid = obj_id_of(out)
  if oid >= 0 && oid < rt.objs.length() && rt.objs[oid].kind == "Proxy" {
    let did = new_obj(rt, "Object", proto_of(rt, "Object"))
    set_prop(rt, did, "value", v)
    set_prop(rt, did, "writable", VBool(true))
    set_prop(rt, did, "enumerable", VBool(true))
    set_prop(rt, did, "configurable", VBool(true))
    let ps : Array[Value] = [out, proxy_key_value(key), VObj(did)]
    match proxy_reflect_dispatch(rt, "defineProperty", out, key, ps) {
      Ok(Some(_)) => return Ok(())
      Ok(None) => {
        let _ = array_like_cdp(rt, proxy_chain_leaf(rt, oid), key, v)
        return Ok(())
      }
      Err(e) => return Err(e)
    }
  }
  if spec_has_own_prop(rt, out, key) &&
    ch20_flag_at(ch20_flags_of(rt, out, key), 2) == false {
    return Ok(())
  }
  if spec_has_own_prop(rt, out, key) == false &&
    spec_is_extensible(rt, out) == false {
    return Ok(())
  }
  let _ = array_like_cdp(rt, out, key, v)
  Ok(())
}

///|
/// 7.3.5 CreateDataPropertyOrThrow with the Proxy defineProperty trap.
/// InternalizeJSONProperty writes into a value the reviver may have
/// swapped for a Proxy, so the trap's abrupt completion is observable.
fn c25_cdp_checked(
  rt : RT,
  out : Value,
  key : String,
  v : Value,
) -> Result[Unit, Flow] {
  let oid = obj_id_of(out)
  if oid >= 0 && oid < rt.objs.length() && rt.objs[oid].kind == "Proxy" {
    let did = new_obj(rt, "Object", proto_of(rt, "Object"))
    set_prop(rt, did, "value", v)
    set_prop(rt, did, "writable", VBool(true))
    set_prop(rt, did, "enumerable", VBool(true))
    set_prop(rt, did, "configurable", VBool(true))
    let ps : Array[Value] = [out, proxy_key_value(key), VObj(did)]
    match proxy_reflect_dispatch(rt, "defineProperty", out, key, ps) {
      Ok(Some(VBool(b))) => if b { return Ok(()) }
      Ok(Some(_)) => return Ok(())
      Ok(None) => return array_like_cdp(rt, proxy_chain_leaf(rt, oid), key, v)
      Err(e) => return Err(e)
    }
    return Err(
      FThrow(error_obj(rt, "TypeError", "Cannot create property '" + key + "'")),
    )
  }
  array_like_cdp(rt, out, key, v)
}

///|

///|
/// 25.5.1 InternalizeJSONProperty(holder, name, reviver).
/// Recursively walks the parsed value through [[Get]] / [[Delete]] /
/// CreateDataPropertyOrThrow, then calls the reviver bottom-up. Both the
/// array and the ordinary-object branch must be observable: reviver tests
/// inject Proxies and getters into `this` to check the exact operation order.
fn c25_internalize(
  rt : RT,
  holder : Value,
  name : String,
  reviver : Value,
) -> Result[Value, Flow] {
  let val = match get_value_slot(rt, holder, name) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let id = obj_id_of(val)
  if id >= 0 {
    if is_array(rt, val) {
      // 7.3.18 LengthOfArrayLike: Get(val, "length") with abrupt checks.
      let len_v = match get_value_slot(rt, val, "length") {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      let len = match to_len_int_checked(len_v, rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      let mut i = 0
      while i < len {
        let prop = i.to_string()
        let ne = match c25_internalize(rt, val, prop, reviver) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        match ne {
          VUndefined => {
            // step 4.c: ? val.[[Delete]](prop) (deleteProperty trap).
            let ok = match proxy_delete(rt, val, prop) {
              Ok(b) => b
              Err(e) => return Err(e)
            }
          }
          _ =>
            match c25_iv_cdp(rt, val, prop, ne) {
              Ok(_) => ()
              Err(e) => return Err(e)
            }
        }
        i = i + 1
      }
    } else {
      // 25.5.1 step 3: ? EnumerableOwnPropertyNames -> ownKeys /
      // getOwnPropertyDescriptor traps of a Proxy val must be observable.
      let keys = match proxy_enumerable_own_keys(rt, val) {
        Ok(xs) => xs
        Err(e) => return Err(e)
      }
      let mut j = 0
      while j < keys.length() {
        let prop = keys[j]
        let ne = match c25_internalize(rt, val, prop, reviver) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        match ne {
          VUndefined => {
            // step 4.c: ? val.[[Delete]](prop) (deleteProperty trap).
            let ok = match proxy_delete(rt, val, prop) {
              Ok(b) => b
              Err(e) => return Err(e)
            }
          }
          _ =>
            match c25_iv_cdp(rt, val, prop, ne) {
              Ok(_) => ()
              Err(e) => return Err(e)
            }
        }
        j = j + 1
      }
    }
  }
  // 25.5.1.1: Call(reviver, holder, « name, val, context »).
  // context is a plain object; `source` exists only for a primitive value
  // that came from the original JSON text (not Array/Object, not a value
  // added or replaced by the reviver itself).
  let ctx = new_obj(rt, "Object", proto_of(rt, "Object"))
  let src = c25_source_of(rt, holder, name)
  if (src is VUndefined) == false {
    set_prop(rt, ctx, "source", src)
  }
  call_value(rt, holder, reviver, [VStr(name), val, VObj(ctx)])
}

///|
fn c25_json_parse(rt : RT, src : String) -> Result[Value, Flow] {
  let pos : Array[Int32] = [0]
  let v = match c25_parse_value(rt, src, pos) {
    Ok(x) => x
    Err(e) => return Err(FThrow(error_obj(rt, "SyntaxError", e)))
  }
  c25_skip_ws(src, pos)
  if pos[0] != src.length() {
    return Err(
      FThrow(
        error_obj(
          rt,
          "SyntaxError",
          "Unexpected non-whitespace character after JSON at position " +
          pos[0].to_string(),
        ),
      ),
    )
  }
  Ok(v)
}

// ===========================================================================
// 25.1 JSON.stringify — replacer (function/array), space, toJSON, cycle check.

///|
priv struct C25JsonCtx {
  replacer : Value
  has_fn : Bool
  has_list : Bool
  list : Array[String]
  gap : String
  stack : Array[Int32]
}

///|
fn c25_hex2(c : Int32) -> String {
  let h = "0123456789abcdef"
  let hi = c / 16
  let lo = c % 16
  slice_str(h, hi, hi + 1) + slice_str(h, lo, lo + 1)
}

///|
fn c25_escape(s : String) -> String {
  let mut out = ""
  let mut i = 0
  while i < s.length() {
    let c = s[i].to_int()
    if c == 34 {
      out = out + "\\\""
    } else if c == 92 {
      out = out + "\\\\"
    } else if c == 8 {
      out = out + "\\b"
    } else if c == 12 {
      out = out + "\\f"
    } else if c == 10 {
      out = out + "\\n"
    } else if c == 13 {
      out = out + "\\r"
    } else if c == 9 {
      out = out + "\\t"
    } else if c < 32 {
      out = out + "\\u00" + c25_hex2(c)
    } else if c >= 55296 && c <= 56319 && i + 1 < s.length() {
      // 25.5.1.1 QuoteJSONString: a well-formed surrogate PAIR is emitted
      // verbatim; anything else in the surrogate range is a lone unit and
      // must be escaped as \uXXXX (lowercase hex).
      let c2 = s[i + 1].to_int()
      if c2 >= 56320 && c2 <= 57343 {
        out = out + char_of(c) + char_of(c2)
        i = i + 2
        continue
      }
      out = out + "\\u" + c25_hex2(c / 256) + c25_hex2(c % 256)
    } else if c >= 55296 && c <= 57343 {
      out = out + "\\u" + c25_hex2(c / 256) + c25_hex2(c % 256)
    } else {
      out = out + char_of(c)
    }
    i = i + 1
  }
  out
}

///|
fn c25_join(arr : Array[String], sep : String) -> String {
  let mut out = ""
  let mut i = 0
  while i < arr.length() {
    if i > 0 {
      out = out + sep
    }
    out = out + arr[i]
    i = i + 1
  }
  out
}

///|
fn c25_contains(stack : Array[Int32], id : Int32) -> Bool {
  let mut i = 0
  while i < stack.length() {
    if stack[i] == id {
      return true
    }
    i = i + 1
  }
  false
}

///|
fn c25_contains_str(a : Array[String], s : String) -> Bool {
  let mut i = 0
  while i < a.length() {
    if a[i] == s {
      return true
    }
    i = i + 1
  }
  false
}

///|
fn c25_ser_array(
  rt : RT,
  ctx : C25JsonCtx,
  id : Int32,
  indent : String,
) -> Result[String, Flow] {
  // 25.5.1 SerializeJSONArray step 4: ? LengthOfArrayLike(value) =
  // ? Get(value, "length") then ToLength. A Proxy get trap that supplies
  // length and a poisoned length getter are both observable.
  let len_v = match get_value_slot(rt, VObj(id), "length") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let n = match to_len_int_checked(len_v, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if n == 0 {
    return Ok("[]")
  }
  let parts : Array[String] = []
  let mut i = 0
  while i < n {
    // step 8: ? Get(value, !ToString(i)) before SerializeJSONProperty.
    let ev = match get_value_slot(rt, VObj(id), i.to_string()) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let r = match
      c25_ser(rt, ctx, ev, VObj(id), i.to_string(), indent + ctx.gap) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    match r {
      Some(s) => parts.push(s)
      None => parts.push("null")
    }
    i = i + 1
  }
  if ctx.gap == "" {
    return Ok("[" + c25_join(parts, ",") + "]")
  }
  let inner = indent + ctx.gap
  Ok("[\n" + inner + c25_join(parts, ",\n" + inner) + "\n" + indent + "]")
}

///|
fn c25_ser_object(
  rt : RT,
  ctx : C25JsonCtx,
  id : Int32,
  indent : String,
) -> Result[String, Flow] {
  let keys0 = own_keys(rt, id)
  let keys : Array[String] = []
  if ctx.has_list {
    let mut li = 0
    while li < ctx.list.length() {
      let k = ctx.list[li]
      if c25_contains_str(keys0, k) {
        keys.push(k)
      }
      li = li + 1
    }
  } else {
    // 25.5.1 SerializeJSONObject: ? EnumerableOwnPropertyNames — string
    // keys only, enumerable, through the Proxy ownKeys/descriptor traps.
    // own_keys() leaked symbol keys (value-symbol.js) and non-enumerable
    // internals such as RegExp lastIndex (value-tojson-not-function.js).
    let ek = match proxy_enumerable_own_keys(rt, VObj(id)) {
      Ok(xs) => xs
      Err(e) => return Err(e)
    }
    let mut ki = 0
    while ki < ek.length() {
      keys.push(ek[ki])
      ki = ki + 1
    }
  }
  let parts : Array[String] = []
  let mut i = 0
  while i < keys.length() {
    let k = keys[i]
    // 25.5.1 SerializeJSONObject: ? Get(value, P), i.e. the [[Get]]
    // internal method with getters and abrupt propagation.
    let pv = match get_value_slot(rt, VObj(id), k) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let r = match c25_ser(rt, ctx, pv, VObj(id), k, indent + ctx.gap) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    match r {
      Some(s) =>
        parts.push(
          "\"" +
          c25_escape(k) +
          "\":" +
          (if ctx.gap == "" { "" } else { " " }) +
          s,
        )
      None => ()
    }
    i = i + 1
  }
  if parts.length() == 0 {
    return Ok("{}")
  }
  if ctx.gap == "" {
    return Ok("{" + c25_join(parts, ",") + "}")
  }
  let inner = indent + ctx.gap
  Ok("{\n" + inner + c25_join(parts, ",\n" + inner) + "\n" + indent + "}")
}

///|
fn c25_ser(
  rt : RT,
  ctx : C25JsonCtx,
  value : Value,
  holder : Value,
  key : String,
  indent : String,
) -> Result[String?, Flow] {
  let mut v = value
  // 25.5.1 SerializeJSONProperty step 3: Type(value) is Object OR BigInt.
  // GetV on a BigInt primitive starts at %BigInt.prototype% (yb1280), so
  // BigInt.prototype.toJSON is observable and its receiver is `v` itself.
  if obj_id_of(v) >= 0 || v is VBigInt(_) {
    let tj = match get_value_slot(rt, v, "toJSON") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if c25_is_callable(tj) {
      v = match call_value(rt, v, tj, [VStr(key)]) {
        Ok(r) => r
        Err(e) => return Err(e)
      }
    }
  }
  if ctx.has_fn {
    v = match call_value(rt, holder, ctx.replacer, [VStr(key), v]) {
      Ok(r) => r
      Err(e) => return Err(e)
    }
  }
  // 25.5.1 SerializeJSONProperty step 5: an object with a [[RawJSON]]
  // internal slot serialises to its raw text verbatim (no quoting, no
  // escaping), after toJSON and the replacer have been applied.
  let rid = obj_id_of(v)
  if rid >= 0 && rid < rt.objs.length() && rt.objs[rid].kind == "RawJSON" {
    let raw = match get_value_slot(rt, v, "rawJSON") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let txt = match to_string_checked(raw, rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(Some(txt))
  }
  // 25.5.1 SerializeJSONProperty step 4: Number/String wrappers go
  // through the abrupt-capable ? ToNumber / ? ToString (a valueOf or
  // toString hook is observable); Boolean/BigInt read their internal slot.
  // The replacer-array branch above already uses to_string_checked.
  let vid = obj_id_of(v)
  if vid >= 0 && vid < rt.objs.length() {
    let wk = rt.objs[vid].kind
    if (wk == "Number" || wk == "String") && rt.objs[vid].elems.length() > 0 {
      if wk == "Number" {
        let d = match to_number_checked(v, rt) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        v = VNum(d)
      } else {
        let s = match to_string_checked(v, rt) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        v = VStr(s)
      }
    } else if (wk == "Boolean" || wk == "BigInt") &&
      rt.objs[vid].elems.length() > 0 {
      v = rt.objs[vid].elems[0]
    }
  }
  match v {
    VNull => Ok(Some("null"))
    VBool(b) => Ok(Some(if b { "true" } else { "false" }))
    VNum(d) =>
      Ok(
        Some(
          if is_nan(d) || d == inf() || d == 0.0 - inf() {
            "null"
          } else {
            format_num(d)
          },
        ),
      )
    VBigInt(_) =>
      Err(
        FThrow(
          error_obj(rt, "TypeError", "Do not know how to serialize a BigInt"),
        ),
      )
    VStr(s) => Ok(Some("\"" + c25_escape(s) + "\""))
    VUndefined | VFunc(_) | VNative(_) | VSymbol(_) => Ok(None)
    VObj(id) => {
      if id < 0 || id >= rt.objs.length() {
        return Ok(Some("null"))
      }
      if c25_contains(ctx.stack, id) {
        return Err(
          FThrow(
            error_obj(rt, "TypeError", "Converting circular structure to JSON"),
          ),
        )
      }
      ctx.stack.push(id)
      let kind = rt.objs[id].kind
      let is_arr = is_array(rt, v) || (is_ta_kind(kind) && kind != "TypedArray")
      let res = if is_arr {
        c25_ser_array(rt, ctx, id, indent)
      } else {
        c25_ser_object(rt, ctx, id, indent)
      }
      let _ = ctx.stack.pop()
      match res {
        Ok(s) => Ok(Some(s))
        Err(e) => Err(e)
      }
    }
  }
}

///|
fn c25_json_stringify(
  rt : RT,
  value : Value,
  replacer : Value,
  space : Value,
) -> Result[String?, Flow] {
  let mut replacer_fn = VUndefined
  let mut has_fn = false
  let list : Array[String] = []
  let mut has_list = false
  if c25_is_callable(replacer) {
    replacer_fn = replacer
    has_fn = true
  } else if obj_id_of(replacer) >= 0 &&
    obj_id_of(replacer) < rt.objs.length() &&
    rt.objs[obj_id_of(replacer)].kind == "Proxy" &&
    ch27_is_object(proxy_handler(rt, obj_id_of(replacer))) == false {
    // 7.2.2 IsArray: a Proxy with a null [[ProxyHandler]] throws.
    // is_array() returns Bool and silently falls through, so the whole
    // PropertyList path (and every revoked trap) was skipped.
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "Cannot perform 'get' on a proxy that has been revoked",
        ),
      ),
    )
  } else if is_array(rt, replacer) {
    has_list = true
    // 25.5.1 step 4.b: len = ? ToLength(? Get(replacer, "length")),
    // then for each i: v = ? Get(replacer, ! ToString(i)); if v is a
    // String/Number primitive OR a built-in with [[StringData]] /
    // [[NumberData]], append ? ToString(v) unless already present.
    let len_v = match get_value_slot(rt, replacer, "length") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let len = match to_len_int_checked(len_v, rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let mut i = 0
    while i < len {
      let item = match get_value_slot(rt, replacer, i.to_string()) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      let usable = match item {
        VStr(_) | VNum(_) => true
        VObj(oid) =>
          oid >= 0 &&
          oid < rt.objs.length() &&
          (rt.objs[oid].kind == "String" || rt.objs[oid].kind == "Number") &&
          rt.objs[oid].elems.length() > 0
        _ => false
      }
      if usable {
        let str = match to_string_checked(item, rt) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        if c25_contains_str(list, str) == false {
          list.push(str)
        }
      }
      i = i + 1
    }
  }
  let mut gap = ""
  // 25.5.1 step 6: an Object-typed space is first ? ToNumber / ? ToString
  // (observable valueOf/toString), not an internal-slot projection.
  let mut space_v = space
  let sid = obj_id_of(space)
  if sid >= 0 && sid < rt.objs.length() {
    let sk = rt.objs[sid].kind
    if (sk == "Number" || sk == "String") && rt.objs[sid].elems.length() > 0 {
      if sk == "Number" {
        let d = match to_number_checked(space, rt) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        space_v = VNum(d)
      } else {
        let s = match to_string_checked(space, rt) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        space_v = VStr(s)
      }
    }
  }
  match space_v {
    VNum(_) => {
      let mut k = to_integer(space_v, rt)
      if k > 10 {
        k = 10
      }
      if k < 0 {
        k = 0
      }
      let mut s = ""
      let mut j = 0
      while j < k {
        s = s + " "
        j = j + 1
      }
      gap = s
    }
    VStr(s) => if s.length() > 10 { gap = slice_str(s, 0, 10) } else { gap = s }
    _ => ()
  }
  let ctx : C25JsonCtx = {
    replacer: replacer_fn,
    has_fn,
    has_list,
    list,
    gap,
    stack: [],
  }
  let holder = new_obj(rt, "Object", proto_of(rt, "Object"))
  set_prop(rt, holder, "", value)
  c25_ser(rt, ctx, value, VObj(holder), "", "")
}

// ===========================================================================
// 25.2 / 25.3 ArrayBuffer / SharedArrayBuffer.

///|
fn call_arraybuffer(
  rt : RT,
  this_v : Value,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  // 25.2.4.x get ArrayBuffer.prototype.{byteLength,detached,immutable} and
  // get ArrayBuffer [ @@species ]. RequireInternalSlot([[ArrayBufferData]])
  // rejects the prototype object and Object.create(ArrayBuffer.prototype).
  if m == "byteLength" ||
    m == "sabByteLength" ||
    m == "detached" ||
    m == "immutable" ||
    m == "Symbol.species" {
    if m == "Symbol.species" {
      return Ok(this_v)
    }
    let id = obj_id_of(this_v)
    let has_slot = id >= 0 &&
      id < rt.objs.length() &&
      get_prop(rt, id, "_abData") is VBool(true) &&
      rt.objs[id].kind ==
        (if m == "sabByteLength" { "SharedArrayBuffer" } else { "ArrayBuffer" })
    if has_slot == false {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "ArrayBuffer getter called on incompatible receiver",
          ),
        ),
      )
    }
    if m == "detached" {
      return Ok(VBool(ab_is_detached(rt, id)))
    }
    if m == "immutable" {
      return Ok(VBool(get_prop(rt, id, "_immutable") is VBool(true)))
    }
    // 25.2.4.1: a detached buffer's [[ArrayBufferByteLength]] is 0.
    if ab_is_detached(rt, id) {
      return Ok(VNum(0.0))
    }
    return Ok(VNum(ab_size(rt, id).to_double()))
  }
  // 25.2.3.x / 25.3.3.x: Resizable ArrayBuffer and Growable
  // SharedArrayBuffer. The getter and the resize/grow operation both
  // require the [[ArrayBufferMaxByteLength]] internal slot, encoded as
  // `_maxByteLength` on the Data Block owner.
  if m == "resizable" ||
    m == "growable" ||
    m == "maxByteLength" ||
    m == "sabMaxByteLength" ||
    m == "resize" ||
    m == "grow" {
    let id = obj_id_of(this_v)
    let want_shared = m == "growable" || m == "grow" || m == "sabMaxByteLength"
    let kind_ok = id >= 0 &&
      id < rt.objs.length() &&
      rt.objs[id].kind ==
      (if want_shared { "SharedArrayBuffer" } else { "ArrayBuffer" })
    if kind_ok == false {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "ArrayBuffer method called on incompatible receiver",
          ),
        ),
      )
    }
    // 25.2.4.x: these getters/methods require the [[ArrayBufferData]]
    // internal slot as well as the right intrinsic kind, so calling the
    // getter with ArrayBuffer.prototype as `this` throws TypeError.
    if (get_prop(rt, id, "_abData") is VBool(true)) == false {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "ArrayBuffer method called on incompatible receiver",
          ),
        ),
      )
    }
    let maxv = get_prop(rt, id, "_maxByteLength")
    let max_len = match maxv {
      VNum(d) => d.to_int()
      _ => -1
    }
    if m == "resizable" || m == "growable" {
      return Ok(VBool(max_len >= 0))
    }
    if m == "maxByteLength" || m == "sabMaxByteLength" {
      return Ok(
        VNum((if max_len >= 0 { max_len } else { ab_size(rt, id) }).to_double()),
      )
    }
    if max_len < 0 {
      return Err(
        FThrow(error_obj(rt, "TypeError", "ArrayBuffer is not resizable")),
      )
    }
    // 25.2.4.1 step 4 comes BEFORE step 5 IsDetachedBuffer: the
    // argument's valueOf hook must run even for an already-detached
    // buffer (coerced-new-length-detach.js asserts called === true).
    // ToIndex -> ToIntegerOrInfinity maps NaN/-0 to +0, so NaN is
    // NOT a RangeError here. Reuse `nv`: a second ToPrimitive would
    // double user valueOf calls.
    let nv = match to_number_checked(arg(args, 0), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if nv == inf() || nv == 0.0 - inf() || nv < 0.0 {
      return Err(
        FThrow(error_obj(rt, "RangeError", "Invalid ArrayBuffer length")),
      )
    }
    let new_len = if is_nan(nv) { 0 } else { nv.to_int() }
    if ab_is_detached(rt, id) {
      return Err(
        FThrow(
          error_obj(rt, "TypeError", "Cannot operate on a detached buffer"),
        ),
      )
    }
    if new_len > max_len {
      return Err(
        FThrow(error_obj(rt, "RangeError", "newLength exceeds maxByteLength")),
      )
    }
    let mut cur = ab_size(rt, id)
    if m == "grow" && new_len < cur {
      return Err(
        FThrow(error_obj(rt, "RangeError", "SharedArrayBuffer cannot shrink")),
      )
    }
    while cur < new_len {
      rt.objs[id].elems.push(VNum(0.0))
      cur = cur + 1
    }
    while cur > new_len {
      let _ = rt.objs[id].elems.pop()
      cur = cur - 1
    }
    set_prop(rt, id, "byteLength", VNum(new_len.to_double()))
    return Ok(VUndefined)
  }
  if m == "isView" {
    let v = arg(args, 0)
    let id = obj_id_of(v)
    if id < 0 {
      return Ok(VBool(false))
    }
    let k = rt.objs[id].kind
    return Ok(VBool((is_ta_kind(k) && k != "TypedArray") || k == "DataView"))
  }
  if m == "slice" || m == "SharedArrayBuffer.slice" {
    let want_shared = m == "SharedArrayBuffer.slice"
    let id = obj_id_of(this_v)
    let ok = id >= 0 &&
      id < rt.objs.length() &&
      get_prop(rt, id, "_abData") is VBool(true) &&
      rt.objs[id].kind ==
      (if want_shared { "SharedArrayBuffer" } else { "ArrayBuffer" })
    if ok == false || ab_is_detached(rt, id) {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "ArrayBuffer method called on incompatible receiver",
          ),
        ),
      )
    }
    let size = ab_size(rt, id)
    // 25.2.3.13 / 25.3.3.4: ToIntegerOrInfinity preserves ±Infinity.
    // ta_to_int (to_integer_checked) folds +Infinity and >1e308 to 0,
    // which broke slice(Infinity, ...) / slice(..., 0x100000000).
    // array_like_to_int_checked is the exact c23_norm sentinel channel.
    let start = c23_norm(
      match array_like_to_int_checked(rt, arg(args, 0)) {
        Ok(x) => x
        Err(e) => return Err(e)
      },
      size,
    )
    let mut end = if args.length() > 1 && (arg(args, 1) is VUndefined) == false {
      c23_norm(
        match array_like_to_int_checked(rt, args[1]) {
          Ok(x) => x
          Err(e) => return Err(e)
        },
        size,
      )
    } else {
      size
    }
    if end < start {
      end = start
    }
    let newlen = end - start
    // 25.2.3.13 step 10: ToIntegerOrInfinity called user valueOf hooks,
    // which may have detached O. Reject BEFORE SpeciesConstructor / copy.
    if ab_is_detached(rt, id) {
      return Err(
        FThrow(error_obj(rt, "TypeError", "Detached ArrayBuffer")),
      )
    }
    // 25.2.3.13 step 13-25: SpeciesConstructor → Construct → validate
    // the result → copy. SharedArrayBuffer.prototype.slice is the same
    // algorithm with %SharedArrayBuffer% as the default constructor.
    return ab_species_slice(rt, this_v, id, start, newlen)
  }
  not_impl(rt, "ArrayBuffer." + m)
}

// ===========================================================================
// 25.4 DataView.

///|
fn dv_byte_size(m : String) -> Int32 {
  if m == "getInt8" || m == "getUint8" || m == "setInt8" || m == "setUint8" {
    1
  } else if m == "getInt16" ||
    m == "getUint16" ||
    m == "setInt16" ||
    m == "setUint16" {
    2
  } else if m == "getFloat16" || m == "setFloat16" {
    2
  } else if m == "getInt32" ||
    m == "getUint32" ||
    m == "setInt32" ||
    m == "setUint32" ||
    m == "getFloat32" ||
    m == "setFloat32" {
    4
  } else {
    8
  }
}

///|
/// IEEE-754 binary16 decode. `b0`/`b1` are big-endian bytes.
fn f16_decode_bytes(b0 : Int32, b1 : Int32) -> Double {
  let bits = b0 * 256 + b1
  let sign = if bits >= 32768 { -1.0 } else { 1.0 }
  let e = bits / 1024 % 32
  let mant = bits % 1024
  if e == 31 {
    if mant == 0 {
      return sign * inf()
    }
    return nan()
  }
  if e == 0 {
    return sign * mant.to_double() * pow_d(2.0, -24.0)
  }
  sign * (1.0 + mant.to_double() / 1024.0) * pow_d(2.0, (e - 15).to_double())
}

///|
/// IEEE-754 binary16 encode, round-to-nearest-even. Returns 2 big-endian
/// bytes. Reuses the binary64 bit layout from f64_encode_bytes so -0, NaN,
/// infinities and subnormals all follow the same path as clause 6.1.6.1.
fn f16_encode_bytes(d : Double) -> Array[Int32] {
  // f64_encode_bytes emits LITTLE-endian bytes (out[i] = word >> i*8),
  // while every bit extraction below assumes big-endian.
  let le = f64_encode_bytes(d)
  let be : Array[Int32] = [
    le[7],
    le[6],
    le[5],
    le[4],
    le[3],
    le[2],
    le[1],
    le[0],
  ]
  let neg = be[0] >= 128
  let signbit = if neg { 32768 } else { 0 }
  let exp11 = be[0] % 128 * 16 + be[1] / 16
  // The 52-bit mantissa occupies bits 51..0: be[1]'s low nibble is
  // bit 51 (weight 2^48), be[7] is bits 7..0 (weight 2^0).
  let m52 = (be[1] % 16).to_int64() * (1L << 48) +
    be[2].to_int64() * (1L << 40) +
    be[3].to_int64() * (1L << 32) +
    be[4].to_int64() * (1L << 24) +
    be[5].to_int64() * (1L << 16) +
    be[6].to_int64() * (1L << 8) +
    be[7].to_int64()
  if exp11 == 2047 {
    // binary16 mantissa is 10 bits: a quiet NaN uses 0x200 (512),
    // not 1024 which would carry into the sign bit (0x8000 = -0).
    let mant = if m52 == 0L { 0 } else { 512 }
    let h = signbit + 31744 + mant
    return [h / 256, h % 256]
  }
  if exp11 == 0 && m52 == 0L {
    let h = signbit
    return [h / 256, h % 256]
  }
  let mut e = exp11 - 1023 + 15
  let mut m = m52
  if e >= 31 {
    let h = signbit + 31744
    return [h / 256, h % 256]
  }
  if e <= 0 {
    // Subnormal: include the implicit leading 1 before the right shift.
    let full = m + (1L << 52)
    let shift = 1 - e + 42
    m = full >> shift
    let rem = full - (m << shift)
    let half = 1L << (shift - 1)
    if rem > half || (rem == half && (m & 1L) != 0L) {
      m = m + 1L
    }
    let h = signbit + m.to_int()
    return [h / 256, h % 256]
  }
  let shift = 42
  m = m52 >> shift
  let rem = m52 - (m << shift)
  let half = 1L << (shift - 1)
  if rem > half || (rem == half && (m & 1L) != 0L) {
    m = m + 1L
  }
  if m == 1024L {
    m = 0L
    e = e + 1
    if e >= 31 {
      let h = signbit + 31744
      return [h / 256, h % 256]
    }
  }
  let h = signbit + e * 1024 + m.to_int()
  [h / 256, h % 256]
}

///|
/// Exact 8-byte unsigned read into Int64 (dv_read_uint uses Double and
/// would lose the low 11 bits above 2^53 for BigInt64 views).
fn dv_read_u64(rt : RT, bufid : Int32, off : Int32, little : Bool) -> Int64 {
  let mut acc = 0L
  let mut i = 0
  while i < 8 {
    let b = ab_get_byte(rt, bufid, off + i).to_int64()
    let shift = if little { i } else { 7 - i }
    acc = acc | (b << (shift * 8))
    i = i + 1
  }
  acc
}

///|
fn dv_write_u64(
  rt : RT,
  bufid : Int32,
  off : Int32,
  little : Bool,
  val : Int64,
) -> Unit {
  let mask = 255L
  let mut i = 0
  while i < 8 {
    let shift = if little { i } else { 7 - i }
    let b = ((val >> (shift * 8)) & mask).to_int()
    ab_set_byte(rt, bufid, off + i, b)
    i = i + 1
  }
}

///|
/// 7.2.3 ToBigInt64 / 7.2.4 ToBigUint64 on a VBigInt decimal string,
/// wrapping modulo 2^64 exactly like BigInt.asIntN(64, x).
fn dv_big_wrap(v : Value, rt : RT) -> Result[Int64, Flow] {
  match ch21_bigint_value(rt, v) {
    Err(f) => Err(f)
    Ok(VBigInt(s)) => Ok(ch21_int64_of_str(s))
    Ok(_) => Ok(0L)
  }
}

///|
/// Double a canonical decimal string exactly (no Double rounding).
fn dv_dec_double(s : String) -> String {
  let mut out = ""
  let mut carry = 0
  let mut i = s.length() - 1
  while i >= 0 {
    let v = (s[i].to_int() - 48) * 2 + carry
    out = (v % 10).to_string() + out
    carry = v / 10
    i = i - 1
  }
  if carry > 0 {
    out = carry.to_string() + out
  }
  out
}

///|
/// 6.1.6.2.3 ToBigUint64 / 6.1.6.2.4: unsigned decimal text of an Int64
/// bit pattern. Negative Int64 values represent 2^63..2^64-1; split into
/// two 32-bit halves and use exact decimal-string arithmetic so no Double
/// ever holds a value above 2^53.
fn dv_u64_text(n : Int64) -> String {
  if n >= 0L {
    return n.to_string()
  }
  let hi = (n >> 32) & 4294967295L
  let lo = n & 4294967295L
  let mut t = hi.to_string()
  let mut k = 0
  while k < 32 {
    t = dv_dec_double(t)
    k = k + 1
  }
  tm_dec_add(t, lo.to_string())
}

///|
fn call_dataview(
  rt : RT,
  this_v : Value,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  let vid = obj_id_of(this_v)
  if vid < 0 || rt.objs[vid].kind != "DataView" {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "DataView method called on incompatible receiver",
        ),
      ),
    )
  }
  // 25.4.4.x RequireInternalSlot(O, [[DataView]]): DataView.prototype
  // itself has no internal slots. Its getter must throw TypeError, not trap
  // on a missing Map key (get_prop used to hide the accessor as a plain
  // property; R8's descriptor fix makes it observable).
  let bufv = rt.objs[vid].props.get("_buf")
  if bufv is None {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "DataView method called on incompatible receiver",
        ),
      ),
    )
  }
  let bufid = match bufv {
    Some(VNum(d)) => d.to_int()
    _ => -1
  }
  let base = match rt.objs[vid].props.get("_offset") {
    Some(VNum(d)) => d.to_int()
    _ => 0
  }
  let fixed_len = match rt.objs[vid].props.get("_len") {
    Some(VNum(d)) => d.to_int()
    _ => 0
  }
  let auto = match rt.objs[vid].props.get("_auto") {
    Some(VBool(b)) => b
    _ => false
  }
  // 6.2.9 IsViewOutOfBounds / 25.4.4.3: an `auto` view's effective
  // [[ByteLength]] is max(0, current buffer byte length - byteOffset).
  let blen_now = ab_size(rt, bufid)
  let len = if auto {
    let v = blen_now - base
    if v < 0 {
      0
    } else {
      v
    }
  } else {
    fixed_len
  }
  // 25.4.4.1–25.4.4.3: get buffer / byteOffset / byteLength. These are
  // accessor getters on DataView.prototype, not own data properties.
  if m == "buffer" {
    return Ok(VObj(bufid))
  }
  if m == "byteOffset" {
    // 25.4.4.2 / 25.4.4.3: a detached Data Block makes [[ByteOffset]]
    // and [[ByteLength]] read as +0 (detached-buffer.js). The same
    // web-reality zero applies while the view is out of bounds after a
    // RAB shrink (resizable-array-buffer-{auto,fixed}.js).
    if ab_is_detached(rt, bufid) ||
      base > blen_now ||
      (auto == false && base + len > blen_now) {
      return Ok(VNum(0.0))
    }
    return Ok(VNum(base.to_double()))
  }
  if m == "byteLength" {
    if ab_is_detached(rt, bufid) {
      return Ok(VNum(0.0))
    }
    // 25.4.4.3: a fixed view that is out of bounds reads as +0.
    if auto == false && base + len > blen_now {
      return Ok(VNum(0.0))
    }
    return Ok(VNum(len.to_double()))
  }
  let nbytes = dv_byte_size(m)
  // 6.2.9 IsViewOutOfBounds + 25.3.x: a resize that shrinks the Data Block
  // below byteOffset + byteLength makes EVERY GetViewValue/SetViewValue
  // throw TypeError. SetViewValue additionally rejects an immutable Data
  // Block BEFORE ToIndex(byteOffset) / ToNumber(value) / ToBoolean — the
  // coercion hooks must not run at all on an immutable view.
  let is_set = slice_str(m, 0, 3) == "set"
  if is_set && ab_is_immutable(rt, bufid) {
    return Err(
      FThrow(error_obj(rt, "TypeError", "Cannot write to an immutable buffer")),
    )
  }
  // 7.1.21 ToIndex (with the 7.1.4 abrupt channel): Symbol / BigInt,
  // negative, NaN, infinite and out-of-range byteOffsets all throw BEFORE
  // any detached-buffer or bounds check. `to_integer` folded infinity and
  // swallowed valueOf completions, which made a whole family of
  // `getIndex == Infinity` / `-Infinity` negative tests see no exception.
  let idxv = arg(args, 0)
  let rel = match ta_to_index(idxv, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // For getters `littleEndian` is the 2nd argument (index 1); for setters the
  // value is 2nd (index 1) and `littleEndian` is the 3rd (index 2).
  let is_get = slice_str(m, 0, 3) == "get"
  let le_v = if is_get { arg(args, 1) } else { arg(args, 2) }
  let one_byte = m == "getInt8" ||
    m == "getUint8" ||
    m == "setInt8" ||
    m == "setUint8"
  // 25.3.x SetViewValue step 4: ToBigInt / ToNumber(value) happens BEFORE
  // the Detach / out-of-bounds checks and exactly ONCE. Doing it inside the
  // write branches inverted `detached-buffer-after-*`,
  // `range-check-after-value-conversion` and `return-abrupt-from-tonumber-value`
  // families, and repeated ToPrimitive for Float16/Float32/Float64.
  let mut number_val = 0.0
  let mut big_bits : Int64 = 0L
  if is_get == false {
    if m == "setBigInt64" || m == "setBigUint64" {
      big_bits = match dv_big_wrap(arg(args, 1), rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    } else {
      number_val = match to_number_checked(arg(args, 1), rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    }
  }
  // 25.3.x SetViewValue step 5: ToBoolean(littleEndian).
  let little = if one_byte { false } else { to_boolean(le_v, rt) }
  // 25.3.x step 6-7: IsDetachedBuffer / OOB checks precede the bounds test.
  if ab_is_detached(rt, bufid) {
    return Err(FThrow(error_obj(rt, "TypeError", "Detached ArrayBuffer")))
  }
  if base + len > ab_size(rt, bufid) {
    return Err(FThrow(error_obj(rt, "TypeError", "DataView is out of bounds")))
  }
  if rel < 0 || rel + nbytes > len {
    return Err(
      FThrow(
        error_obj(
          rt, "RangeError", "Offset is outside the bounds of the DataView",
        ),
      ),
    )
  }
  let abs_off = base + rel
  // Reads.
  if m == "getInt8" {
    return Ok(
      VNum(dv_sign_extend(dv_read_uint(rt, bufid, abs_off, 1, little), 1)),
    )
  }
  if m == "getUint8" {
    return Ok(VNum(dv_read_uint(rt, bufid, abs_off, 1, little)))
  }
  if m == "getInt16" {
    return Ok(
      VNum(dv_sign_extend(dv_read_uint(rt, bufid, abs_off, 2, little), 2)),
    )
  }
  if m == "getUint16" {
    return Ok(VNum(dv_read_uint(rt, bufid, abs_off, 2, little)))
  }
  if m == "getInt32" {
    return Ok(
      VNum(dv_sign_extend(dv_read_uint(rt, bufid, abs_off, 4, little), 4)),
    )
  }
  if m == "getUint32" {
    return Ok(VNum(dv_read_uint(rt, bufid, abs_off, 4, little)))
  }
  if m == "getFloat32" {
    return Ok(VNum(dv_read_f32(rt, bufid, abs_off, little)))
  }
  if m == "getFloat64" {
    return Ok(VNum(dv_read_f64(rt, bufid, abs_off, little)))
  }
  if m == "getFloat16" {
    let u = dv_read_uint(rt, bufid, abs_off, 2, little).to_int()
    return Ok(VNum(f16_decode_bytes(u / 256, u % 256)))
  }
  if m == "getBigInt64" {
    return Ok(VBigInt(dv_read_u64(rt, bufid, abs_off, little).to_string()))
  }
  if m == "getBigUint64" {
    return Ok(VBigInt(dv_u64_text(dv_read_u64(rt, bufid, abs_off, little))))
  }
  // 25.4.4.x BigInt setters: ToBigInt64 / ToBigUint64 wrap modulo 2^64,
  // so the raw Int64 bit pattern can be written directly.
  if m == "setBigInt64" || m == "setBigUint64" {
    dv_write_u64(rt, bufid, abs_off, little, big_bits)
    return Ok(VUndefined)
  }
  // Writes: the ToNumber(value) result above is the single source.
  let raw = c25_mod_u(
    c25_to_uint32(VNum(number_val), rt),
    pow_d(2.0, (nbytes * 8).to_double()),
  )
  if m == "setInt8" || m == "setUint8" {
    dv_write_uint(rt, bufid, abs_off, 1, little, raw)
    return Ok(VUndefined)
  }
  if m == "setInt16" || m == "setUint16" {
    dv_write_uint(rt, bufid, abs_off, 2, little, raw)
    return Ok(VUndefined)
  }
  if m == "setInt32" || m == "setUint32" {
    dv_write_uint(rt, bufid, abs_off, 4, little, raw)
    return Ok(VUndefined)
  }
  if m == "setFloat32" {
    dv_write_f32(rt, bufid, abs_off, little, number_val)
    return Ok(VUndefined)
  }
  if m == "setFloat64" {
    dv_write_f64(rt, bufid, abs_off, little, number_val)
    return Ok(VUndefined)
  }
  if m == "setFloat16" {
    let be = f16_encode_bytes(number_val)
    let bb = if little { [be[1], be[0]] } else { be }
    ab_set_byte(rt, bufid, abs_off, bb[0])
    ab_set_byte(rt, bufid, abs_off + 1, bb[1])
    return Ok(VUndefined)
  }
  not_impl(rt, "DataView.prototype." + m)
}

// ===========================================================================
// 25.5 Atomics — deterministic implementation over a TypedArray's elems.

///|
/// 25.5.x ValidateSharedIntegerTypedArray / ValidateIntegerTypedArray.
/// Single entry point for every Atomics operation: brand, shared Data Block
/// and waitable-type checks all happen BEFORE any ToIndex / ToBigInt64 of
/// the remaining arguments, so a poisoned coercion hook is never evaluated
/// when the view is invalid (non-shared-bufferdata-throws,
/// null-bufferdata-throws, non-int32-typedarray-throws).
fn atomics_check_view(rt : RT, m : String, ta : Value) -> Result[Int32, Flow] {
  let tid = obj_id_of(ta)
  if tid < 0 || !is_ta_kind(rt.objs[tid].kind) {
    return Err(
      FThrow(
        error_obj(rt, "TypeError", "Atomics operation requires a TypedArray"),
      ),
    )
  }
  // ValidateIntegerTypedArray / ValidateSharedIntegerTypedArray step 5:
  // with waitable = true only Int32Array and BigInt64Array are admitted.
  // Atomics.notify uses ValidateIntegerTypedArray (a non-shared buffer is
  // legal and makes the call return 0), while DoWait requires a Shared
  // Data Block with non-null [[ArrayBufferData]].
  if m == "wait" || m == "waitAsync" || m == "notify" {
    if rt.objs[tid].kind != "Int32Array" && rt.objs[tid].kind != "BigInt64Array" {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "ValidateSharedIntegerTypedArray: invalid view type",
          ),
        ),
      )
    }
    if m != "notify" && atomics_is_shared(rt, tid) == false {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "ValidateSharedIntegerTypedArray: non-shared or detached buffer",
          ),
        ),
      )
    }
    // 25.5 Atomics.notify uses ValidateIntegerTypedArray: a detached
    // Data Block throws TypeError BEFORE ToIndex(index), so the poisoned
    // valueOf in null-bufferdata-throws.js is never evaluated. A valid
    // non-shared buffer is legal and returns +0 later (step 3).
    if m == "notify" {
      let mut bid = -1
      match get_prop(rt, tid, "_buf") {
        VNum(d) => bid = d.to_int()
        _ => ()
      }
      if bid >= 0 && bid < rt.objs.length() && ab_is_detached(rt, bid) {
        return Err(
          FThrow(
            error_obj(rt, "TypeError", "Cannot operate on a detached buffer"),
          ),
        )
      }
    }
  }
  // 25.5 ValidateIntegerTypedArray step 5: the view's ContentType must be
  // an integer type. Float16/32/64 and Uint8ClampedArray are the
  // "nonAtomicsFriendlyTypedArrayConstructors" of testTypedArray.js and
  // must throw TypeError BEFORE ToIndex / value coercion. The wait family
  // above already narrowed to Int32Array / BigInt64Array.
  let kind = rt.objs[tid].kind
  if kind == "Float16Array" ||
    kind == "Float32Array" ||
    kind == "Float64Array" ||
    kind == "Uint8ClampedArray" {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "ValidateIntegerTypedArray: invalid view type",
        ),
      ),
    )
  }
  // 25.5: an immutable Data Block is rejected by ValidateIntegerTypedArray
  // as well, again before ANY index/value coercion hook may run
  // (immutable-buffer.js asserts calls === []).
  let mut bid = -1
  match get_prop(rt, tid, "_buf") {
    VNum(d) => bid = d.to_int()
    _ => ()
  }
  // 25.5 ValidateTypedArray step 4: an immutable Data Block is rejected
  // ONLY when accessMode is ~write~. The eight RMW/store methods use
  // ~write~; Atomics.load (read) must still read the value and
  // Atomics.notify must return +0 for a non-shared/immutable buffer
  // (non-shared-bufferdata.js, immutable-buffer-returns-0.js).
  let write_mode = m == "add" ||
    m == "and" ||
    m == "compareExchange" ||
    m == "exchange" ||
    m == "or" ||
    m == "store" ||
    m == "sub" ||
    m == "xor"
  if write_mode &&
    bid >= 0 &&
    bid < rt.objs.length() &&
    ab_is_immutable(rt, bid) {
    return Err(
      FThrow(
        error_obj(rt, "TypeError", "Cannot operate on an immutable buffer"),
      ),
    )
  }
  Ok(tid)
}

///|
/// 25.5 IsSharedArrayBuffer on the view's [[ViewedArrayBuffer]], including
/// the detached ([[ArrayBufferData]] = null) case.
fn atomics_is_shared(rt : RT, tid : Int32) -> Bool {
  let mut bid = -1
  match get_prop(rt, tid, "_buf") {
    VNum(d) => bid = d.to_int()
    _ => ()
  }
  bid >= 0 &&
  bid < rt.objs.length() &&
  rt.objs[bid].kind == "SharedArrayBuffer" &&
  ab_is_detached(rt, bid) == false
}

///|
/// Integer-indexed BigInt kinds store VBigInt decimal text in `elems`.
fn atomics_is_big(kind : String) -> Bool {
  kind == "BigInt64Array" || kind == "BigUint64Array"
}

///|
/// ToBigInt64 / ToBigUint64: wrap a BigInt-ish argument into the Int64
/// domain (modulo 2^64) and back to canonical decimal text.
fn atomics_big_coerce(rt : RT, v : Value) -> Result[Value, Flow] {
  // 7.1.14 ToBigInt: ? ToPrimitive(argument, number) BEFORE the
  // primitive-type dispatch. An object with valueOf(){return 33n} is
  // a legal Atomics.store value (store/bigint/good-views.js); the old
  // `_ => TypeError` rejected it. to_primitive_input is the same
  // checked channel used by ToBigInt64 elsewhere in the engine.
  let p = match to_primitive_input(rt, v, "number") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let t = match p {
    VBigInt(x) => x
    VBool(b) => if b { "1" } else { "0" }
    VNum(d) =>
      if d == c25_floor(d) {
        ch21_int64_to_radix(d.to_int64(), 10)
      } else {
        return Err(
          FThrow(error_obj(rt, "RangeError", "BigInt from non-integral Number")),
        )
      }
    VStr(x) => x
    VSymbol(_) | VUndefined | VNull =>
      return Err(
        FThrow(error_obj(rt, "TypeError", "Cannot convert to a BigInt")),
      )
    _ =>
      return Err(
        FThrow(error_obj(rt, "TypeError", "Cannot convert to a BigInt")),
      )
  }
  let mut i = 0
  let mut neg = false
  if t.length() > 0 && t[0].to_int() == 45 {
    neg = true
    i = 1
  }
  let mut acc : Int64 = 0L
  while i < t.length() {
    let c = t[i].to_int()
    if c < 48 || c > 57 {
      return Err(FThrow(error_obj(rt, "SyntaxError", "invalid BigInt literal")))
    }
    acc = acc * 10L + (c - 48).to_int64()
    i = i + 1
  }
  if neg {
    acc = -acc
  }
  Ok(VBigInt(ch21_int64_to_radix(acc, 10)))
}

///|
/// 25.5 / 6.2.9: every atomic write goes through IntegerIndexedElementSet —
/// convert to the view's ContentType, update the element cache AND the
/// Data Block (single source of truth), so a later view over the same
/// SharedArrayBuffer observes exactly the same bits.
fn atomics_convert_elem(rt : RT, tid : Int32, v : Value) -> Result[Value, Flow] {
  ta_checked_convert(rt, rt.objs[tid].kind, v)
}

///|
fn atomics_write_elem(
  rt : RT,
  tid : Int32,
  idx : Int32,
  v : Value,
) -> Result[Value, Flow] {
  let cv = match atomics_convert_elem(rt, tid, v) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  rt.objs[tid].elems[idx] = cv
  ta_sync_elem(rt, tid, idx)
  Ok(cv)
}

///|
/// 6.1.6.2.3 / 6.1.6.2.4: canonical BigInt element text for the
/// BigInt64Array (signed) or BigUint64Array (unsigned) content type.
fn atomics_big_text(kind : String, n : Int64) -> String {
  if kind == "BigUint64Array" {
    dv_u64_text(n)
  } else {
    n.to_string()
  }
}

///|
/// 25.5 AtomicReadModifyWrite over the BigInt64 channel. One algorithm for
/// load / store / add / sub / and / or / xor / exchange / compareExchange;
/// the old value is always returned from the same `elems` slot.
fn atomics_big_op(
  rt : RT,
  tid : Int32,
  m : String,
  _elems : Array[Value],
  idx : Int32,
  args : Array[Value],
) -> Result[Value, Flow] {
  let kind = rt.objs[tid].kind
  // 25.5: the old value must come from the CURRENT Data Block, not from
  // a per-view cache that a different view over the same buffer wrote.
  let cur = match ta_elem_at(rt, tid, idx) {
    VBigInt(t) => VBigInt(atomics_big_text(kind, ch21_int64_of_str(t)))
    _ => VBigInt("0")
  }
  if m == "load" {
    return Ok(cur)
  }
  let v = match atomics_big_coerce(rt, arg(args, 2)) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if m == "store" {
    let _ = match atomics_write_elem(rt, tid, idx, v) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(v)
  }
  let expected = if m == "compareExchange" {
    match atomics_big_coerce(rt, arg(args, 3)) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  } else {
    VBigInt("0")
  }
  let c = match cur {
    VBigInt(t) => ch21_int64_of_str(t)
    _ => 0L
  }
  let y = match v {
    VBigInt(t) => ch21_int64_of_str(t)
    _ => 0L
  }
  let nv = if m == "add" {
    c + y
  } else if m == "sub" {
    c - y
  } else if m == "and" {
    c & y
  } else if m == "or" {
    c | y
  } else if m == "xor" {
    c ^ y
  } else if m == "exchange" {
    y
  } else if m == "compareExchange" {
    // arg(2) is expectedValue (already coerced into `v` / `y`) and
    // arg(3) is replacementValue (coerced into `expected`). The old
    // code compared against arg(3) and then read a nonexistent arg(4),
    // so `compareExchange(view, 8, 0n, 10n)` wrote back the old 0n.
    if c == y {
      match expected {
        VBigInt(t) => ch21_int64_of_str(t)
        _ => 0L
      }
    } else {
      c
    }
  } else {
    return not_impl(rt, "Atomics." + m)
  }
  let _ = match
    atomics_write_elem(rt, tid, idx, VBigInt(atomics_big_text(kind, nv))) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  Ok(cur)
}

///|
fn call_atomics(
  rt : RT,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if m == "isLockFree" {
    let n = to_integer(arg(args, 0), rt)
    return Ok(VBool(n == 4 || n == 8))
  }
  // 25.5 Atomics.pause takes NO arguments and performs NO validation;
  // it is purely a host hint and returns undefined. The generic
  // atomics_check_view below would reject the missing TypedArray with
  // a TypeError (pause/returns-undefined.js).
  if m == "pause" {
    return Ok(VUndefined)
  }
  let tid = match atomics_check_view(rt, m, arg(args, 0)) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // 25.5: ToIndex(index) (7.1.21) applies to every atomic method. The
  // wait/notify family additionally has fixtures with Infinity / Symbol /
  // poisoned valueOf indices, so ta_to_index's checked channel is used for
  // those; the RMW family keeps its established ToIntegerOrInfinity path.
  let idx = if m == "wait" || m == "waitAsync" || m == "notify" {
    match ta_to_index(arg(args, 1), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  } else {
    // 7.1.21 ToIndex: reject <0 and >2^53-1 (in particular ±Infinity)
    // with RangeError BEFORE the elems-length check. to_integer_checked
    // clamps huge magnitudes to 0 and let Infinity through as index 0.
    match ta_to_index(arg(args, 1), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  }
  let elems = rt.objs[tid].elems
  if idx < 0 || idx >= elems.length() {
    return Err(FThrow(error_obj(rt, "RangeError", "Invalid atomic index")))
  }
  // 25.5 wait / waitAsync / notify: their own DoWait algorithm layer. The
  // generic RMW dispatcher must never see these method names; previously
  // they fell through to not_impl, which made every validation fixture fail
  // with a TypeError instead of the expected result.
  if m == "wait" || m == "waitAsync" {
    return atm_do_wait(rt, tid, m, elems, idx, args)
  }
  if m == "notify" {
    return atm_do_notify(rt, args)
  }
  // 25.5: a single read-modify-write algorithm for the BigInt64 channel;
  // the Number channel below keeps its established semantics unchanged.
  if atomics_is_big(rt.objs[tid].kind) {
    return atomics_big_op(rt, tid, m, elems, idx, args)
  }
  let cur = match ta_elem_at(rt, tid, idx) {
    VNum(d) => d
    _ => 0.0
  }
  if m == "load" {
    return Ok(VNum(cur))
  }
  if m == "store" {
    let v = match to_number_checked(arg(args, 2), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    // 25.5.11: SetValueInBuffer wraps to the ContentType, but the
    // returned v is 𝔽(ToIntegerOrInfinity(value)) UNWRAPPED. cv is
    // the wrapped element (e.g. Int8Array(123456789) -> 21), so
    // returning it failed good-views.js on every int8/uint8 view.
    let _ = match atomics_write_elem(rt, tid, idx, VNum(v)) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(VNum(c25_to_integer_or_infinity(v)))
  }
  if m == "add" {
    let v = match to_number_checked(arg(args, 2), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let _ = match atomics_write_elem(rt, tid, idx, VNum(cur + v)) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(VNum(cur))
  }
  if m == "sub" {
    let v = match to_number_checked(arg(args, 2), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let _ = match atomics_write_elem(rt, tid, idx, VNum(cur - v)) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(VNum(cur))
  }
  if m == "and" {
    let nv = c25_to_int32(VNum(cur), rt) & c25_to_int32(arg(args, 2), rt)
    let _ = match atomics_write_elem(rt, tid, idx, VNum(nv.to_double())) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(VNum(cur))
  }
  if m == "or" {
    let nv = c25_to_int32(VNum(cur), rt) | c25_to_int32(arg(args, 2), rt)
    let _ = match atomics_write_elem(rt, tid, idx, VNum(nv.to_double())) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(VNum(cur))
  }
  if m == "xor" {
    let nv = c25_to_int32(VNum(cur), rt) ^ c25_to_int32(arg(args, 2), rt)
    let _ = match atomics_write_elem(rt, tid, idx, VNum(nv.to_double())) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(VNum(cur))
  }
  if m == "exchange" {
    let v = match to_number_checked(arg(args, 2), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let _ = match atomics_write_elem(rt, tid, idx, VNum(v)) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(VNum(cur))
  }
  if m == "compareExchange" {
    // 25.5.11: the expected value is converted to the view's ContentType
    // BEFORE comparison (IntegerIndexedElementSet conversion), so
    // 123456789 on an Int16Array compares equal to its wrapped -13035.
    let expected_v = match atomics_convert_elem(rt, tid, arg(args, 2)) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let expected = match expected_v {
      VNum(d) => d
      _ => 0.0
    }
    let replacement = match to_number_checked(arg(args, 3), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if cur == expected {
      let _ = match atomics_write_elem(rt, tid, idx, VNum(replacement)) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    }
    return Ok(VNum(cur))
  }
  not_impl(rt, "Atomics." + m)
}

// ===========================================================================
// JSON object + clause entry points.

///|
fn call_json(rt : RT, m : String, args : Array[Value]) -> Result[Value, Flow] {
  if m == "stringify" {
    let r = match
      c25_json_stringify(rt, arg(args, 0), arg(args, 1), arg(args, 2)) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    match r {
      Some(s) => Ok(VStr(s))
      None => Ok(VUndefined)
    }
  } else if m == "parse" {
    // 25.5.1 JSON.parse ( text ) step 1: ? ToString(text).
    let src = match to_string_checked(arg(args, 0), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let unfiltered = match c25_json_parse(rt, src) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let reviver = arg(args, 1)
    if c25_is_callable(reviver) {
      let root = new_obj(rt, "Object", proto_of(rt, "Object"))
      set_prop(rt, root, "", unfiltered)
      // The root primitive's source is the whole JSON text minus leading
      // and trailing whitespace (c25_json_parse already validated it).
      if obj_id_of(unfiltered) < 0 {
        c25_set_source(rt, root, "", trim_str(src))
      }
      return c25_internalize(rt, VObj(root), "", reviver)
    }
    return Ok(unfiltered)
  } else {
    not_impl(rt, "JSON." + m)
  }
}

///|
fn call_ch25(
  rt : RT,
  this_v : Value,
  name : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if slice_str(name, 0, 5) == "JSON." {
    return call_json(rt, slice_str(name, 5, name.length()), args)
  }
  if slice_str(name, 0, 22) == "ArrayBuffer.prototype." {
    return call_arraybuffer(
      rt,
      this_v,
      slice_str(name, 22, name.length()),
      args,
    )
  }
  if slice_str(name, 0, 12) == "ArrayBuffer." {
    return call_arraybuffer(
      rt,
      this_v,
      slice_str(name, 12, name.length()),
      args,
    )
  }
  // SharedArrayBuffer.prototype.* is a longer prefix than the static
  // "SharedArrayBuffer." branch below; without this, grow/growable/
  // maxByteLength were truncated to "prototype.grow" etc. and fell
  // through to not_impl (TypeError instead of the real algorithm).
  if slice_str(name, 0, 28) == "SharedArrayBuffer.prototype." {
    let sm = slice_str(name, 28, name.length())
    let m = if sm == "maxByteLength" {
      "sabMaxByteLength"
    } else if sm == "byteLength" {
      // Distinguish the SHARED getter from ArrayBuffer.prototype's: the
      // same VNative name would let `sabByteLengthGetter.call(new ArrayBuffer)`
      // pass the [[ArrayBufferData]] slot check (this-is-arraybuffer.js).
      "sabByteLength"
    } else {
      sm
    }
    return call_arraybuffer(rt, this_v, m, args)
  }
  if slice_str(name, 0, 18) == "SharedArrayBuffer." {
    return call_arraybuffer(
      rt,
      this_v,
      slice_str(name, 18, name.length()),
      args,
    )
  }
  if slice_str(name, 0, 19) == "DataView.prototype." {
    return call_dataview(rt, this_v, slice_str(name, 19, name.length()), args)
  }
  if slice_str(name, 0, 8) == "Atomics." {
    return call_atomics(rt, slice_str(name, 8, name.length()), args)
  }
  not_impl(rt, name)
}

///|
fn new_ch25(rt : RT, name : String, args : Array[Value]) -> Result[Value, Flow] {
  if name == "ArrayBuffer" || name == "SharedArrayBuffer" {
    let a0 = arg(args, 0)
    let mut size = 0
    if !is_nullish(a0) {
      // 6.2.9.1 CreateByteDataBlock: when a Data Block of the requested
      // size cannot be created, throw a RangeError. The arena stores bytes
      // in an Array, so its real ceiling is far below 2^53-1; check in the
      // Double domain BEFORE ToInteger (an Int32 conversion of 7 PiB would
      // otherwise wrap into a small positive value and actually allocate).
      let raw = match to_number_checked(a0, rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      // 7.1.21 ToIndex: negative FRACTIONS (-0.1, -0.99999)
      // truncate to -0 and are valid index 0; only a negative
      // INTEGER is a RangeError (toindex-length.js).
      if is_nan(raw) == false && (raw.to_int() < 0 || raw > 67108864.0) {
        return Err(
          FThrow(error_obj(rt, "RangeError", "Invalid ArrayBuffer length")),
        )
      }
      // Reuse the ALREADY-computed `raw`: calling to_integer(a0) again
      // would run ToPrimitive a second time, which is observable in the
      // `valueOf`/`toString` call-count negative family.
      size = if is_nan(raw) { 0 } else { raw.to_int() }
      if size < 0 {
        return Err(
          FThrow(error_obj(rt, "RangeError", "Invalid ArrayBuffer length")),
        )
      }
    }
    // 25.2.1.1 AllocateArrayBuffer / 25.3.1.1 AllocateSharedArrayBuffer:
    // the optional second argument carries `maxByteLength`. Get(options,
    // "maxByteLength") is an observable [[Get]]; ToIndex rejects NaN,
    // negative, infinite and out-of-arena values with RangeError.
    let mut max_len = -1
    if args.length() > 1 && is_nullish(arg(args, 1)) == false {
      let ov = match get_value_slot(rt, arg(args, 1), "maxByteLength") {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if ov is VUndefined {
        max_len = -1
      } else {
        let raw = match to_number_checked(ov, rt) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        if is_nan(raw) ||
          raw == inf() ||
          raw == 0.0 - inf() ||
          raw < 0.0 ||
          raw > 67108864.0 {
          return Err(
            FThrow(error_obj(rt, "RangeError", "Invalid maxByteLength")),
          )
        }
        max_len = raw.to_int()
        if max_len < size {
          return Err(
            FThrow(
              error_obj(
                rt, "RangeError", "maxByteLength is smaller than the initial length",
              ),
            ),
          )
        }
      }
    }
    let id = ab_new_kind(rt, size, name)
    set_prop(rt, id, "byteLength", VNum(size.to_double()))
    if max_len >= 0 {
      set_prop(rt, id, "_maxByteLength", VNum(max_len.to_double()))
    }
    return Ok(VObj(id))
  }
  if name == "DataView" {
    let bufv = arg(args, 0)
    let bid = obj_id_of(bufv)
    // 25.4.2.1 steps 2-3: Type(buffer) is Object AND it owns an
    // [[ArrayBufferData]] internal slot. A plain object / Array /
    // TypedArray / DataView has an obj id but no such slot, so the
    // byteOffset valueOf hook must NOT be reached (the fixture throws
    // Test262Error from it to prove the order).
    if bid < 0 ||
      (
        rt.objs[bid].kind != "ArrayBuffer" &&
        rt.objs[bid].kind != "SharedArrayBuffer"
      ) {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "First argument to DataView constructor must be an ArrayBuffer",
          ),
        ),
      )
    }
    let blen = ab_size(rt, bid)
    let mut off = 0
    if args.length() > 1 && (arg(args, 1) is VUndefined) == false {
      off = match ta_to_index(args[1], rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    }
    let mut len = blen - off
    let mut auto = true
    if args.length() > 2 && (arg(args, 2) is VUndefined) == false {
      len = match ta_to_index(args[2], rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      auto = false
    }
    // 25.4.2.1 step 8: IsDetachedBuffer runs AFTER ToIndex(byteOffset)
    // and ToIndex(byteLength), so a user valueOf hook is still observed
    // (detached-buffer.js asserts toNumberOffset === 1).
    if ab_is_detached(rt, bid) {
      return Err(FThrow(error_obj(rt, "TypeError", "Detached ArrayBuffer")))
    }
    // 25.4.2.1 step 6: offset alone must not exceed the INITIAL
    // bufferByteLength. The auto byteLength is blen-off, so the
    // off+len>blen check below can never catch this case.
    if off > blen {
      return Err(FThrow(error_obj(rt, "RangeError", "Invalid DataView offset")))
    }
    if off + len > blen {
      return Err(FThrow(error_obj(rt, "RangeError", "Invalid DataView length")))
    }
    let id = new_obj(rt, "DataView", proto_of(rt, "DataView"))
    set_prop(rt, id, "_buf", VNum(bid.to_double()))
    set_prop(rt, id, "_offset", VNum(off.to_double()))
    set_prop(rt, id, "_len", VNum(len.to_double()))
    // 25.4.2.1: [[ByteLength]] is `auto` when byteLength was omitted;
    // get byteLength and the view bounds must then track the RAB's
    // current byte length (resizable-array-buffer-auto.js).
    if auto {
      set_prop(rt, id, "_auto", VBool(true))
    }
    return Ok(VObj(id))
  }
  not_impl(rt, name)
}

///|
/// 25.1 JSON / 25.2 ArrayBuffer / 25.3 SharedArrayBuffer / 25.4 DataView /
/// 25.5 Atomics.
fn init_ch25(rt : RT) -> Unit {
  let tag_key = to_property_key(VSymbol("Symbol.toStringTag"), rt)
  let json = new_obj(rt, "JSON", proto_of(rt, "Object"))
  def(rt, json, "stringify", "JSON.stringify")
  def(rt, json, "parse", "JSON.parse")
  // 25.1 JSON[@@toStringTag] = "JSON" (Lumen json.rs:157).
  set_prop(rt, json, tag_key, VStr("JSON"))
  ch20_set_flags(rt, VObj(json), tag_key, false, false, true)
  set_global(rt, "JSON", VObj(json))

  // ArrayBuffer.
  let ab_ctor = make_native_func(
    rt, "ArrayBuffer", "ArrayBuffer", "ArrayBuffer",
  )
  let abfid = func_id_of(ab_ctor)
  set_func_prop(rt, abfid, "isView", VNative("ArrayBuffer.isView"))
  set_global(rt, "ArrayBuffer", ab_ctor)
  let abp = proto_of(rt, "ArrayBuffer")
  if abp >= 0 {
    def(rt, abp, "slice", "ArrayBuffer.prototype.slice")
    def(rt, abp, "resize", "ArrayBuffer.prototype.resize")
    def_getter(rt, abp, "resizable", "ArrayBuffer.prototype.resizable")
    def_getter(rt, abp, "maxByteLength", "ArrayBuffer.prototype.maxByteLength")
    // 25.2.4.x: inherited accessors. The engine also keeps a convenience
    // own `byteLength` data property on each Data Block owner for internal
    // readers; the prototype getter still owns the semantic brand check.
    def_getter(rt, abp, "byteLength", "ArrayBuffer.prototype.byteLength")
    def_getter(rt, abp, "detached", "ArrayBuffer.prototype.detached")
    def_getter(rt, abp, "immutable", "ArrayBuffer.prototype.immutable")
  }
  // 25.2.3.x: get ArrayBuffer [ @@species ] returns the constructor.
  // `abfid` is a FUNC id, not an rt.objs index — def_getter would have
  // installed the accessor on an unrelated arena object.
  def_getter_func(rt, abfid, "Symbol.species", "ArrayBuffer.Symbol.species")

  // SharedArrayBuffer (shares the ArrayBuffer prototype methods).
  set_global(
    rt,
    "SharedArrayBuffer",
    make_native_func(
      rt, "SharedArrayBuffer", "SharedArrayBuffer", "SharedArrayBuffer",
    ),
  )
  let sbp = proto_of(rt, "SharedArrayBuffer")
  if sbp >= 0 {
    def(rt, sbp, "grow", "SharedArrayBuffer.prototype.grow")
    def_getter(rt, sbp, "growable", "SharedArrayBuffer.prototype.growable")
    def_getter(
      rt, sbp, "maxByteLength", "SharedArrayBuffer.prototype.maxByteLength",
    )
    def_getter(rt, sbp, "byteLength", "SharedArrayBuffer.prototype.byteLength")
    def_getter(rt, sbp, "detached", "ArrayBuffer.prototype.detached")
    def_getter(rt, sbp, "immutable", "ArrayBuffer.prototype.immutable")
  }

  // DataView.
  set_global(
    rt,
    "DataView",
    make_native_func(rt, "DataView", "DataView", "DataView"),
  )
  let dvp = proto_of(rt, "DataView")
  let dvm : Array[String] = [
    "getInt8", "getUint8", "getInt16", "getUint16", "getInt32", "getUint32", "getFloat32",
    "getFloat64", "setInt8", "setUint8", "setInt16", "setUint16", "setInt32", "setUint32",
    "setFloat32", "setFloat64", "getFloat16", "setFloat16", "getBigInt64", "getBigUint64",
    "setBigInt64", "setBigUint64",
  ]
  let mut di = 0
  while di < dvm.length() {
    def(rt, dvp, dvm[di], "DataView.prototype." + dvm[di])
    di = di + 1
  }
  // 25.4.4: the three view fields are inherited accessor properties. The
  // constructor stores the view state in hidden slots only.
  def_getter(rt, dvp, "buffer", "DataView.prototype.buffer")
  def_getter(rt, dvp, "byteOffset", "DataView.prototype.byteOffset")
  def_getter(rt, dvp, "byteLength", "DataView.prototype.byteLength")

  // Atomics.
  let atomics = new_obj(rt, "Atomics", proto_of(rt, "Object"))
  let am : Array[String] = [
    "load", "store", "add", "sub", "and", "or", "xor", "exchange", "compareExchange",
    "isLockFree", "wait", "notify", "waitAsync", "pause",
  ]
  let mut ai = 0
  while ai < am.length() {
    def(rt, atomics, am[ai], "Atomics." + am[ai])
    ai = ai + 1
  }
  // 25.5 Atomics[@@toStringTag] = "Atomics" (Lumen atomics.rs:298).
  set_prop(rt, atomics, tag_key, VStr("Atomics"))
  ch20_set_flags(rt, VObj(atomics), tag_key, false, false, true)
  set_global(rt, "Atomics", VObj(atomics))
  // 25.2.4 / 25.3 / 25.4: ArrayBuffer / SharedArrayBuffer / DataView
  // prototype @@toStringTag (Lumen typedarray.rs:280 / dataview.rs:235).
  let view_protos : Array[(Int32, String)] = [
    (proto_of(rt, "ArrayBuffer"), "ArrayBuffer"),
    (proto_of(rt, "SharedArrayBuffer"), "SharedArrayBuffer"),
    (proto_of(rt, "DataView"), "DataView"),
  ]
  let mut vi = 0
  while vi < view_protos.length() {
    let (vp, vt) = view_protos[vi]
    if vp >= 0 {
      set_prop(rt, vp, tag_key, VStr(vt))
      ch20_set_flags(rt, VObj(vp), tag_key, false, false, true)
    }
    vi = vi + 1
  }
}
