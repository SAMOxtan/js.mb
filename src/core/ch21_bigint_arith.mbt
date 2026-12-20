///|
/// 6.1.6.2 BigInt arithmetic. The engine represents BigInts as canonical
/// signed decimal strings; this layer implements the exact mathematical
/// operations on that representation using the existing decimal-string
/// primitives (tm_dec_add / tm_dec_sub / tm_dec_cmp / tm_dec_abs).
/// It is the ONLY source of BigInt binary results, so the Number path in
/// apply_binop stays untouched for non-BigInt operands.

///|
/// Schoolbook multiplication of two canonical signed decimal strings.
fn bi_mul(a : String, b : String) -> String {
  let an = a.length() > 0 && a[0].to_int() == 45
  let bn = b.length() > 0 && b[0].to_int() == 45
  let x = tm_dec_abs(a)
  let y = tm_dec_abs(b)
  if x == "0" || y == "0" {
    return "0"
  }
  let mut acc = "0"
  let mut i = x.length() - 1
  let mut shift = ""
  while i >= 0 {
    let digit = x[i].to_int() - 48
    if digit > 0 {
      let mut carry = 0
      let mut out = ""
      let mut j = y.length() - 1
      while j >= 0 {
        let cur = (y[j].to_int() - 48) * digit + carry
        out = (cur % 10).to_string() + out
        carry = cur / 10
        j = j - 1
      }
      if carry > 0 {
        out = carry.to_string() + out
      }
      acc = tm_dec_add_abs(acc, tm_norm_dec(out) + shift)
    }
    shift = shift + "0"
    i = i - 1
  }
  let r = tm_norm_dec(acc)
  if an != bn && r != "0" {
    "-" + r
  } else {
    r
  }
}

///|
/// Exact division / remainder of canonical signed decimal strings.
/// BigInt division truncates toward zero; the remainder keeps the sign of
/// the dividend (6.1.6.2.3 / 6.1.6.2.4).
fn bi_divmod(a : String, b : String) -> (String, String) {
  let an = a.length() > 0 && a[0].to_int() == 45
  let bn = b.length() > 0 && b[0].to_int() == 45
  let x = tm_dec_abs(a)
  let y = tm_dec_abs(b)
  if y == "0" {
    return ("0", "0")
  }
  let mut q = ""
  let mut rem = "0"
  let mut i = 0
  while i < x.length() {
    rem = tm_dec_add_abs(
      tm_dec_mul_small(rem, 10.0),
      (x[i].to_int() - 48).to_string(),
    )
    let mut d = 0
    while d < 9 && tm_dec_cmp(bi_mul_small(y, d + 1), rem) <= 0 {
      d = d + 1
    }
    q = q + d.to_string()
    if d > 0 {
      rem = tm_dec_sub_abs(rem, bi_mul_small(y, d))
    }
    i = i + 1
  }
  let qs = tm_norm_dec(q)
  let rs = tm_norm_dec(rem)
  let sign_q = if an != bn && qs != "0" { "-" + qs } else { qs }
  let sign_r = if an && rs != "0" { "-" + rs } else { rs }
  (sign_q, sign_r)
}

///|
/// Multiply a canonical decimal string by a single decimal digit (0..9).
fn bi_mul_small(s : String, d : Int32) -> String {
  if d == 0 || s == "0" {
    return "0"
  }
  let mut carry = 0
  let mut out = ""
  let mut i = s.length() - 1
  while i >= 0 {
    let cur = (s[i].to_int() - 48) * d + carry
    out = (cur % 10).to_string() + out
    carry = cur / 10
    i = i - 1
  }
  if carry > 0 {
    out = carry.to_string() + out
  }
  tm_norm_dec(out)
}

///|
/// 6.1.6.2.5 BigInt::exponentiate: non-negative BigInt exponent only.
/// Exponentiation by squaring keeps the digit growth bounded.
fn bi_pow(base : String, exp : String) -> String? {
  if exp.length() > 0 && exp[0].to_int() == 45 {
    return None
  }
  let mut e = exp
  let mut result = "1"
  let mut b = base
  while tm_dec_cmp(e, "0") > 0 {
    let (q, r) = bi_divmod(e, "2")
    if r == "1" {
      result = bi_mul(result, b)
    }
    e = q
    if tm_dec_cmp(e, "0") > 0 {
      b = bi_mul(b, b)
    }
  }
  Some(result)
}

///|
/// 6.1.6.2 BigInt bitwise layer. The runtime keeps BigInts as canonical
/// signed DECIMAL strings, so bitwise operations convert to an exact
/// little-endian two's-complement bit array (infinite sign extension:
/// -n is the complement of n-1), operate, then convert back.

///|
fn bi_twos_bits(s : String, extra : Int32) -> Array[Int32] {
  let neg = s.length() > 0 && s[0].to_int() == 45
  let mut mag = tm_dec_abs(s)
  if neg {
    mag = tm_dec_sub_abs(mag, "1")
  }
  let bits : Array[Int32] = []
  while mag != "0" {
    let (q, r) = tm_dec_div_small(mag, 2.0)
    bits.push(r.to_int())
    mag = q
  }
  if bits.length() == 0 {
    bits.push(0)
  }
  if neg {
    let mut j = 0
    while j < bits.length() {
      bits[j] = 1 - bits[j]
      j = j + 1
    }
  }
  let sb = if neg { 1 } else { 0 }
  let mut k = 0
  while k < extra {
    bits.push(sb)
    k = k + 1
  }
  bits
}

///|
fn bi_bits_to_dec(bits : Array[Int32]) -> String {
  let neg = bits.length() > 0 && bits[bits.length() - 1] == 1
  let work : Array[Int32] = []
  if neg {
    let mut i = 0
    while i < bits.length() {
      work.push(1 - bits[i])
      i = i + 1
    }
    let mut carry = 1
    let mut j = 0
    while j < work.length() {
      let v = work[j] + carry
      work[j] = v % 2
      carry = v / 2
      j = j + 1
    }
    if carry > 0 {
      work.push(carry)
    }
  } else {
    let mut i = 0
    while i < bits.length() {
      work.push(bits[i])
      i = i + 1
    }
  }
  let mut dec = "0"
  let mut k = work.length() - 1
  while k >= 0 {
    dec = bi_mul_small(dec, 2)
    if work[k] == 1 {
      dec = tm_dec_add_abs(dec, "1")
    }
    k = k - 1
  }
  let d = tm_norm_dec(dec)
  if neg && d != "0" {
    "-" + d
  } else {
    d
  }
}

///|
fn bi_bitwise(op : String, a : String, b : String) -> String {
  let x = bi_twos_bits(a, 1)
  let y = bi_twos_bits(b, 1)
  let sx = x[x.length() - 1]
  let sy = y[y.length() - 1]
  let n = if x.length() > y.length() { x.length() } else { y.length() }
  while x.length() < n {
    x.push(sx)
  }
  while y.length() < n {
    y.push(sy)
  }
  let r : Array[Int32] = []
  let mut i = 0
  while i < n {
    let v = if op == "&" {
      x[i] & y[i]
    } else if op == "|" {
      x[i] | y[i]
    } else {
      x[i] ^ y[i]
    }
    r.push(v)
    i = i + 1
  }
  bi_bits_to_dec(r)
}

///|
fn bi_pow2(n : Int32) -> String {
  let mut p = "1"
  let mut i = 0
  while i < n {
    p = bi_mul_small(p, 2)
    i = i + 1
  }
  p
}

///|
fn bi_small_int(s : String) -> Int32 {
  let mut v = 0
  let mut i = 0
  while i < s.length() {
    v = v * 10 + (s[i].to_int() - 48)
    if v > 100000 {
      return 100000
    }
    i = i + 1
  }
  v
}

///|
/// 6.1.6.2.6 / 6.1.6.2.7: a negative shift count reverses direction.
/// None means the shift is too large for the engine's BigInt bound.
fn bi_shift(a : String, b : String, is_left : Bool) -> String? {
  let neg_b = b.length() > 0 && b[0].to_int() == 45
  let n = bi_small_int(tm_dec_abs(b))
  if n > 10000 {
    return None
  }
  let left = if neg_b { is_left == false } else { is_left }
  let p = bi_pow2(n)
  if left {
    return Some(bi_mul(a, p))
  }
  // BigInt::signedRightShift is floor(x / 2**n), while bi_divmod truncates
  // toward zero with a dividend-signed remainder.
  let (q, r) = bi_divmod(a, p)
  let an = a.length() > 0 && a[0].to_int() == 45
  if an && r != "0" {
    Some(tm_dec_sub(q, "1"))
  } else {
    Some(q)
  }
}

///|
/// Exact decimal integer expansion of a finite IEEE-754 Double. Doubles
/// with |n| >= 2**53 are already integers; reduce by powers of two until
/// the mantissa fits Int64, then scale back in the decimal-string domain.
/// Returns None for NaN / Infinity / non-integral values.
fn bi_double_exact_dec(n : Double) -> String? {
  if is_nan(n) || n == inf() || n == 0.0 - inf() {
    return None
  }
  if n < 9007199254740992.0 && n > 0.0 - 9007199254740992.0 && n != floor_d(n) {
    return None
  }
  let neg = n < 0.0
  let mut x = if neg { 0.0 - n } else { n }
  let mut k = 0
  while x >= 9007199254740992.0 {
    x = x / 2.0
    k = k + 1
  }
  let mut dec = x.to_int64().to_string()
  let mut i = 0
  while i < k {
    dec = bi_mul_small(dec, 2)
    i = i + 1
  }
  if neg && dec != "0" {
    Some("-" + dec)
  } else {
    Some(dec)
  }
}

///|
/// 7.1.4.1 StringIntegerLiteral -> exact BigInt decimal (the ToNumeric
/// branch of 7.2.12 for a String facing a BigInt). None means the String
/// is not an integer literal and falls back to ToNumber.
fn bi_string_to_bigint(s : String) -> String? {
  let t = spec_trim_ws(s)
  // 7.1.4.1: an empty / whitespace-only String has MV +0.
  if t.length() == 0 {
    return Some("0")
  }
  let mut i = 0
  let mut neg = false
  if t[0].to_int() == 43 || t[0].to_int() == 45 {
    neg = t[0].to_int() == 45
    i = 1
  }
  let mut base = 10
  if i + 1 < t.length() && t[i].to_int() == 48 {
    let c = t[i + 1].to_int()
    if c == 120 || c == 88 {
      base = 16
    } else if c == 111 || c == 79 {
      base = 8
    } else if c == 98 || c == 66 {
      base = 2
    }
    if base != 10 {
      i = i + 2
    }
  }
  let mut dec = "0"
  let mut any = false
  let mut prev_sep = false
  while i < t.length() {
    let c = t[i].to_int()
    if c == 95 {
      if any == false || prev_sep {
        return None
      }
      prev_sep = true
      i = i + 1
      continue
    }
    let d = if c >= 48 && c <= 57 {
      c - 48
    } else if c >= 97 && c <= 102 {
      c - 87
    } else if c >= 65 && c <= 70 {
      c - 55
    } else {
      -1
    }
    if d < 0 || d >= base {
      return None
    }
    dec = tm_dec_add_abs(bi_mul_small(dec, base), d.to_string())
    any = true
    prev_sep = false
    i = i + 1
  }
  if any == false || prev_sep {
    return None
  }
  let v = tm_norm_dec(dec)
  if neg && v != "0" {
    Some("-" + v)
  } else {
    Some(v)
  }
}

///|
/// Exact comparison of a BigInt decimal string against a Number.
/// Returns -1 / 0 / 1; NaN also yields 0 (caller treats it as the
/// spec's "undefined" result, making every relational operator false).
fn bi_cmp_bigint_number(b : String, n : Double) -> Int32 {
  if is_nan(n) {
    return 0
  }
  if n == inf() {
    return -1
  }
  if n == 0.0 - inf() {
    return 1
  }
  match bi_double_exact_dec(n) {
    Some(d) => tm_dec_cmp(b, d)
    None => {
      // Fractional Number: an integer b cannot equal n. b > floor(n)
      // implies b > n; otherwise b < n.
      let f = bi_double_exact_dec(floor_d(n))
      match f {
        Some(fd) => if tm_dec_cmp(b, fd) > 0 { 1 } else { -1 }
        None => 0
      }
    }
  }
}

///|
/// 6.1.6.2 BigInt binary operations. Returns None for a mixed Number/BigInt
/// arithmetic pair (13.x step: TypeError) or an unsupported operator.
fn bigint_binop(
  rt : RT,
  op : String,
  a : String,
  b : String,
) -> Result[String?, Flow] {
  if op == "+" {
    return Ok(Some(tm_dec_add(a, b)))
  }
  if op == "-" {
    return Ok(Some(tm_dec_sub(a, b)))
  }
  if op == "*" {
    return Ok(Some(bi_mul(a, b)))
  }
  if op == "/" || op == "%" {
    if b == "0" {
      return Err(FThrow(error_obj(rt, "RangeError", "Division by zero")))
    }
    let (q, r) = bi_divmod(a, b)
    return Ok(Some(if op == "/" { q } else { r }))
  }
  if op == "**" {
    match bi_pow(a, b) {
      Some(v) => return Ok(Some(v))
      None =>
        return Err(
          FThrow(error_obj(rt, "RangeError", "BigInt negative exponent")),
        )
    }
  }
  // 6.1.6.2.9: BigInt::unsignedRightShift always throws.
  if op == ">>>" {
    return Err(
      FThrow(error_obj(rt, "TypeError", "BigInts have no unsigned right shift")),
    )
  }
  if op == "&" || op == "|" || op == "^" {
    return Ok(Some(bi_bitwise(op, a, b)))
  }
  if op == "<<" || op == ">>" {
    match bi_shift(a, b, op == "<<") {
      Some(v) => return Ok(Some(v))
      None =>
        return Err(FThrow(error_obj(rt, "RangeError", "BigInt too large")))
    }
  }
  Ok(None)
}
