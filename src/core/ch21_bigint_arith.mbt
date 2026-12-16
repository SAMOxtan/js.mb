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
  Ok(None)
}
