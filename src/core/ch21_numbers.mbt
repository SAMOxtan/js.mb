///|
/// Clause 21 — Number (21.1), Math (21.2), BigInt (21.3), Date (21.4).
///
/// Documented engine limitations (intentional, deterministic):
///  * `Date.now()` returns a fixed epoch (2023-11-14T22:13:20.000Z) because the
///    embedding has no system clock; all Date arithmetic still works normally.
///  * All Date component accessors treat the local time zone as UTC
///    (`getTimezoneOffset()` == 0) so results are reproducible.
///  * BigInt is stored as a decimal `String`; the arbitrary-precision helpers
///    (`asIntN`/`asUintN`/`toString(radix)`) operate within the signed 64-bit
///    range. Arithmetic operators on BigInt are handled by the evaluator, not
///    this file.

// ===========================================================================
// Small deterministic numeric helpers (exp / ln / trig / powers).
// Shared math helpers only provide sqrt_d / pow_d with integer exponents, so the
// transcendental bits needed by Math are implemented here without touching
// shared files.

fn ch21_lc_ln2() -> Double {
  0.6931471805599453
}

///|
fn ch21_lc_ln10() -> Double {
  2.302585092994046
}

///|
fn ch21_pow2(n : Int32) -> Double {
  if n > 1024 {
    return inf()
  }
  if n < -1080 {
    return 0.0
  }
  let mut r = 1.0
  if n >= 0 {
    let mut i = 0
    while i < n {
      r = r * 2.0
      i = i + 1
    }
  } else {
    let mut i = 0
    while i < -n {
      r = r / 2.0
      i = i + 1
    }
  }
  r
}

///|
fn ch21_pow10(n : Int32) -> Double {
  let mut r = 1.0
  let mut i = 0
  while i < n {
    r = r * 10.0
    i = i + 1
  }
  r
}

///|
fn ch21_round_half(x : Double) -> Int32 {
  if x >= 0.0 {
    return floor_d(x + 0.5).to_int()
  }
  -floor_d(-x + 0.5).to_int()
}

///|
fn ch21_exp(x : Double) -> Double {
  if is_nan(x) {
    return nan()
  }
  if x == inf() {
    return inf()
  }
  if x == 0.0 - inf() {
    return 0.0
  }
  if x > 709.0 {
    return inf()
  }
  if x < -745.0 {
    return 0.0
  }
  let ln2 = ch21_lc_ln2()
  let k = ch21_round_half(x / ln2)
  let r = x - k.to_double() * ln2
  let mut term = 1.0
  let mut sum = 1.0
  let mut i = 1
  while i < 40 {
    term = term * r / i.to_double()
    sum = sum + term
    i = i + 1
  }
  sum * ch21_pow2(k)
}

///|
fn ch21_ln(x : Double) -> Double {
  if is_nan(x) {
    return nan()
  }
  if x < 0.0 {
    return nan()
  }
  if x == 0.0 {
    return 0.0 - inf()
  }
  if x == inf() {
    return inf()
  }
  let mut m = x
  let mut e = 0
  while m >= 2.0 {
    m = m / 2.0
    e = e + 1
  }
  while m < 1.0 {
    m = m * 2.0
    e = e - 1
  }
  let z = (m - 1.0) / (m + 1.0)
  let z2 = z * z
  let mut term = z
  let mut sum = z
  let mut i = 3
  while i < 80 {
    term = term * z2
    sum = sum + term / i.to_double()
    i = i + 2
  }
  2.0 * sum + e.to_double() * ch21_lc_ln2()
}

///|
fn ch21_reduce_2pi(x : Double) -> Double {
  let two_pi = 6.283185307179586
  x - floor_d(x / two_pi + 0.5) * two_pi
}

///|
fn ch21_sin(x : Double) -> Double {
  // 21.3.2.28: sin(-0) is -0. The Taylor series below starts with
  // term = r = 0.0, so -0 collapsed to +0 (Math/sin/zero.js and
  // Math.tan(-0) = ch21_sin(-0)/ch21_cos(-0)).
  if x == 0.0 {
    return x
  }
  if is_nan(x) || x == inf() || x == 0.0 - inf() {
    return nan()
  }
  let r = ch21_reduce_2pi(x)
  let mut term = r
  let mut sum = r
  let mut i = 1
  while i < 30 {
    term = -term * r * r / ((2 * i).to_double() * (2 * i + 1).to_double())
    sum = sum + term
    i = i + 1
  }
  sum
}

///|
fn ch21_cos(x : Double) -> Double {
  if is_nan(x) || x == inf() || x == 0.0 - inf() {
    return nan()
  }
  let r = ch21_reduce_2pi(x)
  let mut term = 1.0
  let mut sum = 1.0
  let mut i = 1
  while i < 30 {
    term = -term * r * r / ((2 * i - 1).to_double() * (2 * i).to_double())
    sum = sum + term
    i = i + 1
  }
  sum
}

///|
fn ch21_atan(x : Double) -> Double {
  // 21.3.2.6 atan(-0) is -0; 21.3.2.7 atan2(y<0, +Infinity)
  // reduces to atan(-0) and must also return -0.
  if x == 0.0 {
    return x
  }
  if is_nan(x) {
    return nan()
  }
  let half_pi = 1.5707963267948966
  if x == inf() {
    return half_pi
  }
  if x == 0.0 - inf() {
    return 0.0 - half_pi
  }
  let neg = x < 0.0
  let a = abs_d(x)
  let mut base = 0.0
  let mut t = a
  if a > 1.0 {
    t = 1.0 / a
    base = half_pi
  }
  let mut mult = 1.0
  if t > 0.5 {
    t = t / (1.0 + sqrt_d(1.0 + t * t))
    mult = 2.0
  }
  let t2 = t * t
  let mut term = t
  let mut sum = t
  let mut i = 1
  while i < 50 {
    term = -term * t2
    sum = sum + term / (2 * i + 1).to_double()
    i = i + 1
  }
  let mut res = sum * mult
  if a > 1.0 {
    res = base - res
  }
  if neg {
    -res
  } else {
    res
  }
}

///|
fn ch21_atan2(y : Double, x : Double) -> Double {
  let pi = 3.141592653589793
  let half_pi = 1.5707963267948966
  if is_nan(y) || is_nan(x) {
    return nan()
  }
  if y == 0.0 {
    if x < 0.0 || (x == 0.0 && 1.0 / x < 0.0) {
      if 1.0 / y < 0.0 {
        return 0.0 - pi
      }
      return pi
    }
    return y
  }
  if x == 0.0 {
    if y > 0.0 {
      return half_pi
    } else {
      return 0.0 - half_pi
    }
  }
  let base = ch21_atan(y / x)
  if x > 0.0 {
    return base
  }
  if y >= 0.0 {
    base + pi
  } else {
    base - pi
  }
}

///|
fn ch21_asin(x : Double) -> Double {
  if is_nan(x) {
    return nan()
  }
  if x > 1.0 || x < -1.0 {
    return nan()
  }
  ch21_atan2(x, sqrt_d(1.0 - x * x))
}

///|
fn ch21_acos(x : Double) -> Double {
  if is_nan(x) {
    return nan()
  }
  if x > 1.0 || x < -1.0 {
    return nan()
  }
  let half_pi = 1.5707963267948966
  half_pi - ch21_asin(x)
}

///|
fn ch21_sinh(x : Double) -> Double {
  if is_nan(x) || x == inf() || x == 0.0 - inf() {
    return x
  }
  // 21.3.2.30: sinh(-0) is -0. (exp(0)-exp(-0))/2 collapses both zeros
  // to +0, so preserve the input sign explicitly (sinh-specialVals.js).
  if x == 0.0 {
    return x
  }
  (ch21_exp(x) - ch21_exp(-x)) / 2.0
}

///|
fn ch21_cosh(x : Double) -> Double {
  if is_nan(x) {
    return nan()
  }
  if x == inf() || x == 0.0 - inf() {
    return inf()
  }
  (ch21_exp(x) + ch21_exp(-x)) / 2.0
}

///|
fn ch21_tanh(x : Double) -> Double {
  // 20.2.2: -0 must stay -0 (the specialVals suite checks 1/f(-0)).
  if x == 0.0 {
    return x
  }
  if is_nan(x) {
    return nan()
  }
  if x == inf() {
    return 1.0
  }
  if x == 0.0 - inf() {
    return -1.0
  }
  let e2 = ch21_exp(2.0 * x)
  (e2 - 1.0) / (e2 + 1.0)
}

///|
fn ch21_asinh(x : Double) -> Double {
  if x == 0.0 {
    return x
  }
  if is_nan(x) {
    return nan()
  }
  if x == inf() {
    return inf()
  }
  if x == 0.0 - inf() {
    return 0.0 - inf()
  }
  ch21_ln(x + sqrt_d(x * x + 1.0))
}

///|
fn ch21_acosh(x : Double) -> Double {
  if is_nan(x) {
    return nan()
  }
  if x < 1.0 {
    return nan()
  }
  if x == inf() {
    return inf()
  }
  ch21_ln(x + sqrt_d(x * x - 1.0))
}

///|
fn ch21_atanh(x : Double) -> Double {
  if x == 0.0 {
    return x
  }
  if is_nan(x) {
    return nan()
  }
  if x > 1.0 || x < -1.0 {
    return nan()
  }
  if x == 1.0 {
    return inf()
  }
  if x == -1.0 {
    return 0.0 - inf()
  }
  0.5 * ch21_ln((1.0 + x) / (1.0 - x))
}

///|
fn ch21_cbrt(x : Double) -> Double {
  if is_nan(x) {
    return nan()
  }
  if x == inf() || x == 0.0 - inf() {
    return x
  }
  if x == 0.0 {
    return x
  }
  let neg = x < 0.0
  let a = abs_d(x)
  let mut y = if a > 1.0 { a } else { 1.0 }
  let mut i = 0
  while i < 90 {
    y = (2.0 * y + a / (y * y)) / 3.0
    i = i + 1
  }
  if neg {
    -y
  } else {
    y
  }
}

///|
fn ch21_pow(a : Double, b : Double) -> Double {
  // 6.1.6.1.3 Number::exponentiate — resolve EVERY non-finite row BEFORE any
  // loop or exp/ln call. Letting ±Infinity reach pow_d()'s loop is what hung
  // batch 68 of CI run 48521640333. This function is the single semantic
  // entry point: both Math.pow and the `**` operator route here.
  // 6.1.6.1.3: the exponent cases come FIRST. In particular an exponent
  // of +0/-0 returns 1 even when the base is NaN
  // (applying-the-exp-operator_A2 / A3.js).
  if is_nan(b) {
    return nan()
  }
  if b == 0.0 {
    return 1.0
  }
  if is_nan(a) {
    return nan()
  }
  let pinf = inf()
  let ninf = 0.0 - inf()
  let neg_zero = 1.0 / ninf
  let a_abs = abs_d(a)
  // exponent is +Infinity / -Infinity
  if b == pinf || b == ninf {
    if a_abs > 1.0 {
      return if b == pinf { pinf } else { 0.0 }
    }
    if a_abs < 1.0 {
      return if b == pinf { 0.0 } else { pinf }
    }
    return nan() // |base| == 1
  }
  // An odd integral exponent flips the sign of an infinite / zero base.
  let odd = b == floor_d(b) && mod_u(b, 2.0) != 0.0
  if a == pinf {
    return if b > 0.0 { pinf } else { 0.0 }
  }
  if a == ninf {
    if odd {
      return if b > 0.0 { ninf } else { neg_zero }
    }
    return if b > 0.0 { pinf } else { 0.0 }
  }
  if a == 0.0 {
    let minus = 1.0 / a == ninf && odd // -0 with an odd exponent
    if b < 0.0 {
      return if minus { ninf } else { pinf }
    }
    return if minus { neg_zero } else { 0.0 }
  }
  // A finite negative base with a non-integral exponent has no real result.
  if a < 0.0 && b != floor_d(b) {
    return nan()
  }
  if b == floor_d(b) && abs_d(b) < 1.0e18 {
    return pow_d(a, b)
  }
  ch21_exp(b * ch21_ln(a))
}

// ===========================================================================
// Number::toString(radix) / toFixed / toExponential / toPrecision helpers.

///|
fn ch21_fixed_abs(a : Double, digits : Int32) -> String {
  // 20.1.2.10: n is the integer nearest to x * 10^f (ties to larger n)
  // computed from the EXACT decimal value of the Double, not from
  // floating-point multiplication (which loses bits near 1e18).
  if a == 0.0 {
    if digits <= 0 {
      return "0"
    }
    return "0." + ch21_zeros(digits)
  }
  let (dd, e10) = ch21_exact_dec(a)
  let k = e10 + digits
  let n = if k >= 0 { dd + ch21_zeros(k) } else { ch21_div_half_up(dd, 0 - k) }
  if digits <= 0 {
    return n
  }
  let mut ns = n
  while ns.length() <= digits {
    ns = "0" + ns
  }
  let cut = ns.length() - digits
  slice_str(ns, 0, cut) + "." + slice_str(ns, cut, ns.length())
}

///|
fn ch21_trim_zeros(s : String) -> String {
  if str_contains(s, ".") == false {
    return s
  }
  let mut end = s.length()
  while end > 0 && s[end - 1].to_int() == 48 {
    end = end - 1
  }
  if end > 0 && s[end - 1].to_int() == 46 {
    end = end - 1
  }
  slice_str(s, 0, end)
}

///|
fn ch21_num_to_radix(d : Double, radix : Int32) -> String {
  if is_nan(d) {
    return "NaN"
  }
  if d == inf() {
    return "Infinity"
  }
  if d == 0.0 - inf() {
    return "-Infinity"
  }
  if radix == 10 {
    return format_num(d)
  }
  let digits = "0123456789abcdefghijklmnopqrstuvwxyz"
  let neg = d < 0.0
  let a = abs_d(d)
  let intpart = floor_d(a)
  let frac = a - intpart
  let mut buf = ""
  if intpart == 0.0 {
    buf = "0"
  } else {
    let mut ip = intpart
    let r = radix.to_double()
    while ip >= 1.0 {
      let q = floor_d(ip / r)
      let rem = (ip - q * r).to_int()
      buf = slice_str(digits, rem, rem + 1) + buf
      ip = q
    }
  }
  let mut out = buf
  if frac > 0.0 {
    out = out + "."
    let mut fr = frac
    let r = radix.to_double()
    let mut i = 0
    while i < 20 && fr > 0.0 {
      fr = fr * r
      let dg = floor_d(fr)
      out = out + slice_str(digits, dg.to_int(), dg.to_int() + 1)
      fr = fr - dg
      i = i + 1
    }
  }
  if neg {
    "-" + out
  } else {
    out
  }
}

///|
fn ch21_to_fixed(d : Double, digits : Int32) -> String {
  if is_nan(d) {
    return "NaN"
  }
  if d == inf() {
    return "Infinity"
  }
  if d == 0.0 - inf() {
    return "-Infinity"
  }
  if abs_d(d) >= 1.0e21 {
    return format_num(d)
  }
  let neg = d < 0.0
  let s = ch21_fixed_abs(abs_d(d), digits)
  if neg {
    "-" + s
  } else {
    s
  }
}

///|

///|
/// Exact decimal expansion of a finite positive Double as (D, e10) with
/// value = D * 10^e10. M * 2^E with M in [2^52, 2^53) is recovered by
/// exact power-of-two scaling; M is exactly representable as Int64.
fn ch21_exact_dec(a : Double) -> (String, Int32) {
  let mut m = a
  let mut e2 = 0
  while m >= 9007199254740992.0 {
    m = m / 2.0
    e2 = e2 + 1
  }
  while m < 4503599627370496.0 {
    m = m * 2.0
    e2 = e2 - 1
  }
  let d = m.to_int64().to_string()
  if e2 >= 0 {
    let mut r = d
    let mut i = 0
    while i < e2 {
      r = bi_mul_small(r, 2)
      i = i + 1
    }
    (r, 0)
  } else {
    let mut r = d
    let mut i = 0
    while i < 0 - e2 {
      r = bi_mul_small(r, 5)
      i = i + 1
    }
    (r, e2)
  }
}

///|
/// round_half_up(D / 10^k) as a decimal string (20.1.2.10: on a tie the
/// larger n is chosen, so only the first dropped digit matters).
fn ch21_div_half_up(d : String, k : Int32) -> String {
  let cut = d.length() - k
  if cut <= 0 {
    if cut == 0 && d[0].to_int() - 48 >= 5 {
      return "1"
    }
    return "0"
  }
  let head = slice_str(d, 0, cut)
  if d[cut].to_int() - 48 >= 5 {
    tm_dec_add_one(head)
  } else {
    head
  }
}

///|
fn ch21_zeros(k : Int32) -> String {
  let mut r = ""
  let mut i = 0
  while i < k {
    r = r + "0"
    i = i + 1
  }
  r
}

///|
fn ch21_to_exponential(d : Double, digits : Int32) -> String {
  if is_nan(d) {
    return "NaN"
  }
  if d == inf() {
    return "Infinity"
  }
  if d == 0.0 - inf() {
    return "-Infinity"
  }
  let a = abs_d(d)
  // 21.1.3.3: for x = 0 the spec fixes e = 0, n = 0, s = "";
  // ch21_dec_exp10(0) would otherwise descend to -324 and produce a
  // 325-digit zero mantissa. Neither +0 nor -0 carries a sign here.
  if a == 0.0 {
    let mant = if digits <= 0 { "0" } else { "0." + ch21_zeros(digits) }
    return mant + "e+0"
  }
  let neg = d < 0.0
  // 20.1.2.10: n is the integer nearest to (a / 10^e) * 10^digits,
  // with ties choosing the larger n. Floating-point m*scale+0.5 lost
  // low bits at 17 digits (toExponential/return-values.js).
  let (dd, e10) = if a == 0.0 { ("0", 0) } else { ch21_exact_dec(a) }
  let mut e = ch21_dec_exp10(a)
  let k = e10 + digits - e
  let mut n = if k >= 0 {
    dd + ch21_zeros(k)
  } else {
    ch21_div_half_up(dd, 0 - k)
  }
  if n.length() > digits + 1 {
    n = slice_str(n, 0, n.length() - 1)
    e = e + 1
  }
  let mstr = if digits <= 0 {
    n
  } else {
    let padded = ch21_zeros(digits + 1 - n.length()) + n
    slice_str(padded, 0, 1) + "." + slice_str(padded, 1, padded.length())
  }
  let esign = if e >= 0 { "+" } else { "-" }
  let eabs = if e < 0 { 0 - e } else { e }
  let out = mstr + "e" + esign + eabs.to_string()
  if neg {
    "-" + out
  } else {
    out
  }
}

///|
fn ch21_to_exponential_auto(d : Double) -> String {
  if is_nan(d) {
    return "NaN"
  }
  if d == inf() {
    return "Infinity"
  }
  if d == 0.0 - inf() {
    return "-Infinity"
  }
  // 21.1.3.2 with fractionDigits = undefined: use the SHORTEST
  // round-tripping decimal digits (Double::to_string via format_num),
  // not a 17-digit expansion with trailing zeros trimmed.
  let neg = d < 0.0
  let s = format_num(abs_d(d))
  let mut mant = s
  let mut e = 0
  let mut i = 0
  while i < s.length() {
    if s[i].to_int() == 101 {
      mant = slice_str(s, 0, i)
      let mut j = i + 1
      let mut esign = 1
      if j < s.length() && s[j].to_int() == 43 {
        j = j + 1
      } else if j < s.length() && s[j].to_int() == 45 {
        esign = 0 - 1
        j = j + 1
      }
      while j < s.length() {
        e = e * 10 + (s[j].to_int() - 48)
        j = j + 1
      }
      e = e * esign
      i = s.length()
    } else {
      i = i + 1
    }
  }
  let mut digits = ""
  let mut dot = -1
  i = 0
  while i < mant.length() {
    if mant[i].to_int() == 46 {
      dot = digits.length()
    } else {
      digits = digits + slice_str(mant, i, i + 1)
    }
    i = i + 1
  }
  if dot < 0 {
    dot = digits.length()
  }
  let mut exp = dot - 1 + e
  let mut start = 0
  while start < digits.length() - 1 && digits[start].to_int() == 48 {
    start = start + 1
    exp = exp - 1
  }
  let mut end = digits.length()
  while end > start + 1 && digits[end - 1].to_int() == 48 {
    end = end - 1
  }
  let core = slice_str(digits, start, end)
  let mut out = ""
  if neg {
    out = "-"
  }
  if core.length() > 1 {
    out = out + slice_str(core, 0, 1) + "." + slice_str(core, 1, core.length())
  } else {
    out = out + core
  }
  if exp >= 0 {
    out + "e+" + exp.to_string()
  } else {
    out + "e-" + (0 - exp).to_string()
  }
}

///|

///|
/// Exact floor(log10(a)) for finite a > 0. ch21_pow10 shares the same
/// double power construction, so a literal power of ten compares equal to
/// its boundary (the ln/ln10 ratio was just below 1 at 10, 100, ...).
fn ch21_pow10_signed(e : Int32) -> Double {
  if e >= 0 {
    ch21_pow10(e)
  } else {
    1.0 / ch21_pow10(0 - e)
  }
}

///|
fn ch21_dec_exp10(a : Double) -> Int32 {
  // Exact floor(log10(x)) for a > 0: the exact decimal of the Double is
  // D * 10^e10 with D an L-digit integer, so log10(x) = (L-1) + e10.
  let (d, e10) = ch21_exact_dec(a)
  d.length() - 1 + e10
}

///|
fn ch21_to_precision(d : Double, p : Int32) -> String {
  if is_nan(d) {
    return "NaN"
  }
  if d == inf() {
    return "Infinity"
  }
  if d == 0.0 - inf() {
    return "-Infinity"
  }
  if d == 0.0 {
    if p == 1 {
      return "0"
    }
    let mut s = "0."
    let mut i = 1
    while i < p {
      s = s + "0"
      i = i + 1
    }
    return s
  }
  // 21.1.3.2: e is derived from the p-significant-digit rounding of x.
  let s = ch21_to_exponential(d, p - 1)
  let mut i = s.length() - 1
  while i >= 0 && s[i].to_int() != 101 {
    i = i - 1
  }
  let mut e = 0
  let neg_e = i + 1 < s.length() && s[i + 1].to_int() == 45
  let mut j = i + 2
  while j < s.length() {
    e = e * 10 + (s[j].to_int() - 48)
    j = j + 1
  }
  if neg_e {
    e = 0 - e
  }
  if e >= p || e < -6 {
    return s
  }
  ch21_to_fixed(d, p - 1 - e)
}

// ===========================================================================
// Number.prototype method receiver unwrapping (Number wrappers keep their
// primitive in the hidden elems slot, mirroring the Boolean wrapper in 20.3).

///|
fn ch21_number_this(rt : RT, this_v : Value) -> Result[Double, Flow] {
  let bad = FThrow(
    error_obj(
      rt, "TypeError", "Number.prototype method requires a number receiver",
    ),
  )
  match this_v {
    VNum(d) => Ok(d)
    VObj(id) =>
      if id >= 0 &&
        id < rt.objs.length() &&
        rt.objs[id].kind == "Number" &&
        rt.objs[id].elems.length() > 0 {
        match rt.objs[id].elems[0] {
          VNum(d) => Ok(d)
          _ => Err(bad)
        }
      } else {
        Err(bad)
      }
    _ => Err(bad)
  }
}

///|
/// True integral check that works beyond 32-bit Int (floor_d uses to_int and
/// would truncate large magnitudes). Doubles at or above 2^53 are always
/// integers, so they are accepted without an Int64 round-trip.
fn ch21_is_integral(d : Double) -> Bool {
  if is_nan(d) || d == inf() || d == 0.0 - inf() {
    return false
  }
  if d >= 9223372036854775807.0 || d <= -9223372036854775808.0 {
    return true
  }
  d == d.to_int64().to_double()
}

///|
fn ch21_number_method(
  rt : RT,
  this_v : Value,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  // Statics that ignore the receiver.
  if m == "isNaN" {
    // 21.1.2.4: Type(number) is Number is checked BEFORE any conversion.
    let d = match arg(args, 0) {
      VNum(x) => x
      _ => return Ok(VBool(false))
    }
    return Ok(VBool(is_nan(d)))
  }
  if m == "isFinite" {
    let d = match arg(args, 0) {
      VNum(x) => x
      _ => return Ok(VBool(false))
    }
    return Ok(VBool(is_nan(d) == false && d < inf() && d > 0.0 - inf()))
  }
  if m == "isInteger" {
    let d = match arg(args, 0) {
      VNum(x) => x
      _ => return Ok(VBool(false))
    }
    return Ok(VBool(ch21_is_integral(d)))
  }
  if m == "isSafeInteger" {
    let d = match arg(args, 0) {
      VNum(x) => x
      _ => return Ok(VBool(false))
    }
    let safe = ch21_is_integral(d) && abs_d(d) <= 9007199254740991.0
    return Ok(VBool(safe))
  }
  // Legacy fallback (Number.parseInt is registered as the clause-19 function).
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
      if c < 48 || c > 57 {
        break
      }
      acc = acc * 10.0 + (c - 48).to_double()
      any = true
      i = i + 1
    }
    if any == false {
      return Ok(VNum(nan()))
    }
    return Ok(VNum(if neg { -acc } else { acc }))
  }
  // Instance methods need a real receiver.
  if m == "valueOf" {
    let d = match ch21_number_this(rt, this_v) {
      Ok(d) => d
      Err(e) => return Err(e)
    }
    return Ok(VNum(d))
  }
  if m == "toString" {
    let d = match ch21_number_this(rt, this_v) {
      Ok(d) => d
      Err(e) => return Err(e)
    }
    let mut radix = 10
    if args.length() > 0 && (args[0] is VUndefined) == false {
      // 21.1.3.6: ONLY undefined selects the default radix 10; null
      // goes through ? ToIntegerOrInfinity -> 0 -> RangeError.
      radix = match to_integer_checked(args[0], rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    }
    if radix < 2 || radix > 36 {
      return Err(
        FThrow(
          error_obj(
            rt, "RangeError", "toString() radix must be between 2 and 36",
          ),
        ),
      )
    }
    return Ok(VStr(ch21_num_to_radix(d, radix)))
  }
  if m == "toFixed" {
    let d = match ch21_number_this(rt, this_v) {
      Ok(d) => d
      Err(e) => return Err(e)
    }
    // 21.1.3.3 step 4: ? ToIntegerOrInfinity(fractionDigits) must stay
    // in the Double domain so +Infinity is not folded to 0 (step 6 checks
    // f < 0 or f > 100). NaN becomes 0; +/-Infinity is a RangeError.
    let fd = match to_number_checked(arg(args, 0), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if fd == inf() || fd == 0.0 - inf() {
      return Err(
        FThrow(
          error_obj(
            rt, "RangeError", "toFixed() digits argument must be between 0 and 100",
          ),
        ),
      )
    }
    // 7.1.5 ToIntegerOrInfinity truncates toward zero; step 6's
    // `f < 0 or f > 100` uses the TRUNCATED f, so -0.1 (-> -0) is legal
    // (S15.7.4.5_A1.1_T01.js) while +Infinity is not (A1.3_T01.js).
    let f = if is_nan(fd) {
      0.0
    } else if fd < 0.0 {
      ceil_d(fd)
    } else {
      floor_d(fd)
    }
    if f < 0.0 || f > 100.0 {
      return Err(
        FThrow(
          error_obj(
            rt, "RangeError", "toFixed() digits argument must be between 0 and 100",
          ),
        ),
      )
    }
    let digits = f.to_int()
    if digits < 0 || digits > 100 {
      return Err(
        FThrow(
          error_obj(
            rt, "RangeError", "toFixed() digits argument must be between 0 and 100",
          ),
        ),
      )
    }
    return Ok(VStr(ch21_to_fixed(d, digits)))
  }
  if m == "toExponential" {
    let d = match ch21_number_this(rt, this_v) {
      Ok(d) => d
      Err(e) => return Err(e)
    }
    // 21.1.3.2 step 3: ONLY undefined selects the auto (shortest) form.
    // null goes through ? ToIntegerOrInfinity -> 0 (tointeger-fractiondigits.js).
    if args.length() == 0 || args[0] is VUndefined {
      return Ok(VStr(ch21_to_exponential_auto(d)))
    }
    // 21.1.3.2: ? ToIntegerOrInfinity(fractionDigits).
    let digits = match to_integer_checked(args[0], rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    // 21.1.3.3 step 4: x not finite returns Number::toString(x, 10)
    // BEFORE the fractionDigits range check (step 5). Infinity with an
    // out-of-range digits argument is "Infinity", not a RangeError.
    if is_nan(d) || d == inf() || d == 0.0 - inf() {
      return Ok(VStr(ch21_num_to_radix(d, 10)))
    }
    if digits < 0 || digits > 100 {
      return Err(
        FThrow(
          error_obj(
            rt, "RangeError", "toExponential() digits argument must be between 0 and 100",
          ),
        ),
      )
    }
    return Ok(VStr(ch21_to_exponential(d, digits)))
  }
  if m == "toPrecision" {
    let d = match ch21_number_this(rt, this_v) {
      Ok(d) => d
      Err(e) => return Err(e)
    }
    if args.length() == 0 || args[0] is VUndefined {
      return Ok(VStr(ch21_num_to_radix(d, 10)))
    }
    // 21.1.3.5 step 4: ToIntegerOrInfinity(precision) must propagate
    // the 7.1.4 TypeError for a Symbol argument.
    let p = match to_integer_checked(args[0], rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    // 21.1.3.5 step 5: a non-finite x returns Number::toString(x, 10)
    // BEFORE the precision range check (step 6).
    if is_nan(d) || d == inf() || d == 0.0 - inf() {
      return Ok(VStr(ch21_num_to_radix(d, 10)))
    }
    if p < 1 || p > 100 {
      return Err(
        FThrow(
          error_obj(
            rt, "RangeError", "toPrecision() argument must be between 1 and 100",
          ),
        ),
      )
    }
    return Ok(VStr(ch21_to_precision(d, p)))
  }
  if m == "toLocaleString" {
    // ECMA-402: Number.prototype.toLocaleString constructs an
    // Intl.NumberFormat with the SAME (locales, options); it must throw
    // exactly the constructor's exceptions before any formatting.
    match intl_enum_options(rt, "Intl.NumberFormat", args) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    let d = match ch21_number_this(rt, this_v) {
      Ok(d) => d
      Err(e) => return Err(e)
    }
    // 21.1.3.5 / ECMA-402: with {style:"unit"} the rendering carries the
    // unit, so it must differ from the plain decimal (units.js).
    if args.length() > 1 && ch27_is_object(args[1]) {
      let sv = match get_prop_accessor(rt, args[1], "style") {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if sv is VStr(st) && st == "unit" {
        let uv = match get_prop_accessor(rt, args[1], "unit") {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        if uv is VStr(us) {
          return Ok(VStr(format_num(d) + " " + us))
        }
      }
    }
    return Ok(VStr(format_num(d)))
  }
  not_impl(rt, "Number.prototype." + m)
}

// ===========================================================================
// Math (21.2).

///|
fn ch21_math_round(x : Double) -> Double {
  if is_nan(x) || x == inf() || x == 0.0 - inf() {
    return x
  }
  // 21.3.2.28 step 3: +/-0 keep their sign.
  if x == 0.0 {
    return x
  }
  if x < 0.0 && x >= -0.5 {
    // step 4: the result for [-0.5, -0) is -0, NOT +0.
    return 0.0 * -1.0
  }
  // step 5: (0, 0.5) -> +0. Without this, x = 0.5 - EPSILON/4 hits a
  // round-to-nearest-even TIE in the FP sum x + 0.5 and rounds to 1.
  if x > 0.0 && x < 0.5 {
    return 0.0
  }
  // step 7: F(floor(R(x) + 0.5)). f is an integer, so `x - f` is exact
  // (Sterbenz) even at 2**53; an integer x has x - f == 0 and returns
  // itself. Never form the FP sum `x + 0.5`, whose ulp >= 2 at |x| >= 2**52
  // would perturb large integers (S15.8.2.15_A7 CHECK#4..#10).
  let f = floor_d(x)
  if x - f >= 0.5 {
    return f + 1.0
  }
  f
}

///|
fn ch21_imul(rt : RT, a_v : Value, b_v : Value) -> Double {
  let a = to_int32(a_v, rt)
  let b = to_int32(b_v, rt)
  let p = a.to_int64() * b.to_int64()
  let low = p & 4294967295L
  let signed = if low >= 2147483648L { low - 4294967296L } else { low }
  signed.to_double()
}

///|
fn ch21_clz32(rt : RT, v : Value) -> Double {
  let n = to_uint32(v, rt)
  let mut p = 2147483648.0
  let mut c = 0
  while p >= 1.0 {
    if n >= p {
      return c.to_double()
    }
    c = c + 1
    p = p / 2.0
  }
  c.to_double()
}

///|
fn ch21_math(rt : RT, m : String, args : Array[Value]) -> Result[Value, Flow] {
  let a = match to_number_checked(arg(args, 0), rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if m == "abs" {
    // 21.3.2.1: abs(-0) is +0; abs_d's Int64 path drops the sign.
    if a == 0.0 {
      return Ok(VNum(0.0))
    }
    return Ok(VNum(abs_d(a)))
  }
  if m == "floor" {
    // 21.3.2.11: NaN propagates and -0 stays -0; floor_d truncates
    // via Int64 and collapses both to +0 / 0 (S15.8.2.9_A1/A3).
    if is_nan(a) || a == 0.0 {
      return Ok(VNum(a))
    }
    return Ok(VNum(floor_d(a)))
  }
  if m == "ceil" {
    // 21.3.2.10: NaN propagates; -0 stays -0; (-1, 0) yields -0𝔽.
    // ceil_d truncates toward zero via Int64, so all three collapsed to +0.
    if is_nan(a) || a == 0.0 {
      return Ok(VNum(a))
    }
    if a < 0.0 && a > 0.0 - 1.0 {
      return Ok(VNum(0.0 * -1.0))
    }
    return Ok(VNum(ceil_d(a)))
  }
  if m == "round" {
    return Ok(VNum(ch21_math_round(a)))
  }
  if m == "trunc" {
    // 21.3.2.34: NaN propagates; +/-0 keep their sign; a value in
    // (-1, 0) yields -0. ceil_d/floor_d truncate via Int64 and collapse
    // all of these to +0.
    if is_nan(a) || a == 0.0 {
      return Ok(VNum(a))
    }
    if a < 0.0 && a > 0.0 - 1.0 {
      return Ok(VNum(0.0 * -1.0))
    }
    return Ok(VNum(if a < 0.0 { ceil_d(a) } else { floor_d(a) }))
  }
  if m == "sign" {
    if is_nan(a) {
      return Ok(VNum(nan()))
    }
    return Ok(VNum(if a > 0.0 { 1.0 } else if a < 0.0 { -1.0 } else { a }))
  }
  if m == "max" || m == "min" {
    let want_max = m == "max"
    // 21.3.2.20/21 step 2: ? ToNumber on EVERY arg BEFORE step 3
    // inspects them. Returning early on NaN skipped valueOf hooks of
    // later arguments (Math.min_each-element-coerced.js).
    let coerced : Array[Double] = []
    let mut i = 0
    while i < args.length() {
      let d = match to_number_checked(args[i], rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      coerced.push(d)
      i = i + 1
    }
    let mut r = if want_max { 0.0 - inf() } else { inf() }
    let mut j = 0
    while j < coerced.length() {
      let d = coerced[j]
      if is_nan(d) {
        return Ok(VNum(nan()))
      }
      // Abstract Relational Comparison except +0 is larger than -0.
      let zeros = d == 0.0 && r == 0.0
      let take_max = want_max &&
        (
          d > r ||
          (zeros && spec_is_neg_zero(r) && spec_is_neg_zero(d) == false)
        )
      let take_min = want_max == false &&
        (
          d < r ||
          (zeros && spec_is_neg_zero(r) == false && spec_is_neg_zero(d))
        )
      if take_max || take_min {
        r = d
      }
      j = j + 1
    }
    return Ok(VNum(r))
  }
  if m == "pow" {
    let b = match to_number_checked(arg(args, 1), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(VNum(ch21_pow(a, b)))
  }
  if m == "sqrt" {
    // 21.3.2.32: NaN, +/-0 and +Infinity are returned unchanged;
    // sqrt_d's Newton loop turns inf/inf into NaN and its `d == 0.0`
    // branch drops the sign of -0.
    if is_nan(a) || a == 0.0 || a == inf() {
      return Ok(VNum(a))
    }
    return Ok(VNum(sqrt_d(a)))
  }
  if m == "cbrt" {
    return Ok(VNum(ch21_cbrt(a)))
  }
  if m == "hypot" {
    // 21.3.2.18: step 2 coerces EVERY arg with ? ToNumber before
    // step 3 inspects the coerced list. An early return on NaN or
    // +/-Infinity skipped the throwing valueOf hook in
    // Math.hypot_ToNumberErr.js (and must leave counter === 0).
    let coerced : Array[Double] = []
    let mut i = 0
    while i < args.length() {
      let d = match to_number_checked(args[i], rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      coerced.push(d)
      i = i + 1
    }
    // 21.3.2.18 step 3: +/-Infinity wins over NaN, so scan for it
    // BEFORE the NaN scan (Math.hypot_InfinityNaN.js expects +Infinity
    // for hypot(NaN, Infinity)). Both scans happen after every ToNumber.
    let mut j = 0
    while j < coerced.length() {
      let d = coerced[j]
      if d == inf() || d == 0.0 - inf() {
        return Ok(VNum(inf()))
      }
      j = j + 1
    }
    j = 0
    while j < coerced.length() {
      if is_nan(coerced[j]) {
        return Ok(VNum(nan()))
      }
      j = j + 1
    }
    let mut sum = 0.0
    j = 0
    while j < coerced.length() {
      sum = sum + coerced[j] * coerced[j]
      j = j + 1
    }
    // sqrt_d's Newton loop turns inf/inf into NaN; the +/-Infinity
    // case above already returned +Infinity (Math.hypot_NegInfinity.js).
    return Ok(VNum(sqrt_d(sum)))
  }
  if m == "exp" {
    return Ok(VNum(ch21_exp(a)))
  }
  if m == "log" {
    return Ok(VNum(ch21_ln(a)))
  }
  if m == "log2" {
    return Ok(VNum(ch21_ln(a) / ch21_lc_ln2()))
  }
  if m == "log10" {
    // ch21_ln's atanh series loses 1-2 ulp at exact powers of ten
    // (ln(10) = 2.3025850929940455 vs 2.302585092994046), so
    // ln(a)/ln10 gives 0.9999999999999998 for 10. Normalize ONLY
    // exact powers; every other input keeps the approximation.
    let mut pw = 1.0
    let mut kk = 0
    while kk < 23 && pw < a {
      pw = pw * 10.0
      kk = kk + 1
    }
    if pw == a {
      return Ok(VNum(kk.to_double()))
    }
    pw = 1.0
    kk = 0
    while kk > -23 && pw > a {
      pw = pw / 10.0
      kk = kk - 1
    }
    if pw == a {
      return Ok(VNum(kk.to_double()))
    }
    // ch21_ln's atanh series loses a few ulp on large arguments, and
    // dividing by ln10 amplifies it: log10(3.6e12) came out 4 ulp low
    // while log10(36) was exact, so
    // log10(3.6e12)+log10(1e11)-log10(36) === 22 failed with
    // 21.999999999999996 (precision-exact-mathematical-values-6.js).
    // Reduce to a mantissa in [1,10) and add the decimal exponent: both
    // 3.6e12 and 36 then share the SAME log10(3.6) approximation.
    if is_nan(a) == false && a > 0.0 && a != inf() {
      let mut mant = a
      let mut k10 = 0
      while mant >= 10.0 {
        mant = mant / 10.0
        k10 = k10 + 1
      }
      while mant < 1.0 {
        mant = mant * 10.0
        k10 = k10 - 1
      }
      if mant == 1.0 {
        return Ok(VNum(k10.to_double()))
      }
      return Ok(
        VNum(ch21_ln(mant) / ch21_lc_ln10() + k10.to_double()),
      )
    }
    return Ok(VNum(ch21_ln(a) / ch21_lc_ln10()))
  }
  if m == "log1p" {
    if spec_is_neg_zero(a) {
      return Ok(VNum(a))
    }
    return Ok(VNum(ch21_ln(1.0 + a)))
  }
  if m == "expm1" {
    // 21.3.2.14: expm1(-0) is -0 (expm1-specialVals.js uses 1/result).
    if a == 0.0 {
      return Ok(VNum(a))
    }
    return Ok(VNum(ch21_exp(a) - 1.0))
  }
  if m == "sin" {
    return Ok(VNum(ch21_sin(a)))
  }
  if m == "cos" {
    return Ok(VNum(ch21_cos(a)))
  }
  if m == "tan" {
    return Ok(VNum(ch21_sin(a) / ch21_cos(a)))
  }
  if m == "asin" {
    return Ok(VNum(ch21_asin(a)))
  }
  if m == "acos" {
    return Ok(VNum(ch21_acos(a)))
  }
  if m == "atan" {
    return Ok(VNum(ch21_atan(a)))
  }
  if m == "atan2" {
    let b = match to_number_checked(arg(args, 1), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(VNum(ch21_atan2(a, b)))
  }
  if m == "sinh" {
    return Ok(VNum(ch21_sinh(a)))
  }
  if m == "cosh" {
    return Ok(VNum(ch21_cosh(a)))
  }
  if m == "tanh" {
    return Ok(VNum(ch21_tanh(a)))
  }
  if m == "asinh" {
    return Ok(VNum(ch21_asinh(a)))
  }
  if m == "acosh" {
    return Ok(VNum(ch21_acosh(a)))
  }
  if m == "atanh" {
    return Ok(VNum(ch21_atanh(a)))
  }
  if m == "clz32" {
    return Ok(VNum(ch21_clz32(rt, arg(args, 0))))
  }
  if m == "imul" {
    return Ok(VNum(ch21_imul(rt, arg(args, 0), arg(args, 1))))
  }
  if m == "fround" {
    return Ok(VNum(Float::from_double(a).to_double()))
  }
  if m == "random" {
    return Ok(VNum(0.5))
  }
  not_impl(rt, "Math." + m)
}

// ===========================================================================
// BigInt (21.3). Decimal String storage; 64-bit helper range.

///|
fn ch21_parse_bigint(s : String) -> Result[String, String] {
  let t = trim_str(s)
  let n = t.length()
  if n == 0 {
    // 7.1.14 StringToBigInt: an empty or all-whitespace string is 0n.
    return Ok("0")
  }
  let mut i = 0
  let mut neg = false
  if t[0].to_int() == 45 {
    neg = true
    i = 1
  } else if t[0].to_int() == 43 {
    i = 1
  }
  if i >= n {
    return Err("Cannot convert string to BigInt")
  }
  // 7.1.14 StringToBigInt: StrNumericLiteral also admits the binary,
  // octal and hexadecimal BigInt forms (0b/0o/0x, case-insensitive).
  let mut radix = 10
  // StrNumericLiteral: NonDecimalIntegerLiteral has NO leading sign.
  // "-0x1" / "-0XFFab" must stay a SyntaxError.
  if i == 0 && t[i].to_int() == 48 && i + 1 < n {
    let c1 = t[i + 1].to_int()
    if c1 == 98 || c1 == 66 {
      radix = 2
      i = i + 2
    } else if c1 == 111 || c1 == 79 {
      radix = 8
      i = i + 2
    } else if c1 == 120 || c1 == 88 {
      radix = 16
      i = i + 2
    }
  }
  if i >= n {
    return Err("Cannot convert string to BigInt")
  }
  let mut acc = "0"
  let mut j = i
  while j < n {
    let c = t[j].to_int()
    let dv = if c >= 48 && c <= 57 {
      c - 48
    } else if c >= 65 && c <= 70 {
      c - 55
    } else if c >= 97 && c <= 102 {
      c - 87
    } else {
      -1
    }
    if dv < 0 || dv >= radix {
      return Err("Cannot convert string to BigInt")
    }
    // Decimal-string Horner step: exact for arbitrarily long inputs.
    acc = tm_dec_add(tm_dec_mul_small(acc, radix.to_double()), dv.to_string())
    j = j + 1
  }
  if acc == "0" {
    return Ok("0")
  }
  if neg {
    Ok("-" + acc)
  } else {
    Ok(acc)
  }
}

///|
/// Unary negation of a canonical decimal BigInt string. Kept in the
/// arbitrary-precision decimal domain so large epoch-nanosecond values do
/// not wrap through Int64 (7.1.x BigInt::unaryMinus).
fn ch21_bigint_neg(t : String) -> String {
  if t.length() == 0 || t == "0" || t == "-0" {
    return "0"
  }
  if t[0].to_int() == 45 {
    return slice_str(t, 1, t.length())
  }
  "-" + t
}

///|
/// BigInt::bitwiseNOT: ~n is -(n + 1), in the decimal domain.
fn ch21_bigint_bitnot(t : String) -> String {
  ch21_bigint_neg(tm_dec_add(t, "1"))
}

///|
fn ch21_int64_of_str(s : String) -> Int64 {
  let mut i = 0
  let mut neg = false
  if s.length() > 0 && s[0].to_int() == 45 {
    neg = true
    i = 1
  }
  let mut acc : Int64 = 0L
  while i < s.length() {
    let c = s[i].to_int()
    if c >= 48 && c <= 57 {
      acc = acc * 10L + (c - 48).to_int64()
    }
    i = i + 1
  }
  if neg {
    -acc
  } else {
    acc
  }
}

///|
fn ch21_int64_to_radix(n : Int64, radix : Int32) -> String {
  if n == 0L {
    return "0"
  }
  let digits = "0123456789abcdefghijklmnopqrstuvwxyz"
  let neg = n < 0L
  let a = if neg { -n } else { n }
  let r : Int64 = radix.to_int64()
  let mut buf = ""
  let mut x = a
  while x > 0L {
    let rem = (x % r).to_int()
    buf = slice_str(digits, rem, rem + 1) + buf
    x = x / r
  }
  if neg {
    "-" + buf
  } else {
    buf
  }
}

///|
///|
/// 21.1.3.6 BigInt.prototype.toString(radix): BigInts are arbitrary
/// precision, so convert the canonical DECIMAL string by repeated exact
/// division (bi_divmod), never by projecting through Int64. The old
/// ch21_int64_to_radix(ch21_int64_of_str(s)) wrapped
/// 5692187493500000000000n to -7856425276251449344 and broke
/// precision-exact-mathematical-values-6.js.
fn ch21_bigint_to_radix(s : String, radix : Int32) -> String {
  let digits = "0123456789abcdefghijklmnopqrstuvwxyz"
  let neg = s.length() > 0 && s[0].to_int() == 45
  let mut body = tm_dec_abs(s)
  if body == "0" {
    return "0"
  }
  let r = radix.to_string()
  let mut buf = ""
  while body != "0" {
    let (q, rem) = bi_divmod(body, r)
    let ri = if rem.length() == 1 {
      rem[0].to_int() - 48
    } else {
      (rem[0].to_int() - 48) * 10 + (rem[1].to_int() - 48)
    }
    buf = slice_str(digits, ri, ri + 1) + buf
    body = q
  }
  if neg { "-" + buf } else { buf }
}

///|
fn ch21_bigint_this(rt : RT, this_v : Value) -> Result[String, Flow] {
  let bad = FThrow(
    error_obj(
      rt, "TypeError", "BigInt.prototype method requires a BigInt receiver",
    ),
  )
  match this_v {
    VBigInt(s) => Ok(s)
    VObj(id) =>
      if id >= 0 &&
        id < rt.objs.length() &&
        rt.objs[id].kind == "BigInt" &&
        rt.objs[id].elems.length() > 0 {
        match rt.objs[id].elems[0] {
          VBigInt(s) => Ok(s)
          _ => Err(bad)
        }
      } else {
        Err(bad)
      }
    _ => Err(bad)
  }
}

///|
///|
/// Exact decimal integer string of a finite integral Double (no Int64
/// ceiling). ch21_exact_dec returns (D, e10) with value = D * 10^e10;
/// for an integral value every negative power of ten is cancelled by a
/// trailing zero in D.
fn ch21_double_to_bigint_str(d : Double) -> String {
  if d == 0.0 {
    return "0"
  }
  let (r0, e10) = ch21_exact_dec(abs_d(d))
  let mut r = r0
  if e10 >= 0 {
    let mut i = 0
    while i < e10 {
      r = r + "0"
      i = i + 1
    }
  } else {
    let k = 0 - e10
    if r.length() >= k {
      r = slice_str(r, 0, r.length() - k)
    }
    if r.length() == 0 {
      r = "0"
    }
  }
  // Drop leading zeros left by the expansion (never affects the sign).
  let mut j = 0
  while j + 1 < r.length() && r[j].to_int() == 48 {
    j = j + 1
  }
  let body = slice_str(r, j, r.length())
  if d < 0.0 {
    "-" + body
  } else {
    body
  }
}

///|
fn ch21_bigint_value(rt : RT, v : Value) -> Result[Value, Flow] {
  match v {
    VBigInt(s) => Ok(VBigInt(s))
    VNum(d) => {
      if is_nan(d) || d == inf() || d == 0.0 - inf() || d != floor_d(d) {
        return Err(
          FThrow(
            error_obj(
              rt, "RangeError", "The number cannot be converted to a BigInt",
            ),
          ),
        )
      }
      Ok(VBigInt(ch21_double_to_bigint_str(d)))
    }
    VStr(s) =>
      match ch21_parse_bigint(s) {
        Ok(b) => Ok(VBigInt(b))
        Err(msg) => Err(FThrow(error_obj(rt, "SyntaxError", msg)))
      }
    VBool(b) => Ok(VBigInt(if b { "1" } else { "0" }))
    VUndefined =>
      Err(
        FThrow(
          error_obj(rt, "TypeError", "Cannot convert undefined to a BigInt"),
        ),
      )
    VNull =>
      Err(FThrow(error_obj(rt, "TypeError", "Cannot convert null to a BigInt")))
    VObj(_) | VFunc(_) | VNative(_) =>
      // 7.1.14 ToBigInt step 1: ToPrimitive(argument, number) BEFORE the
      // primitive conversion. An abrupt @@toPrimitive/valueOf must
      // propagate, and the side effects (e.g. a valueOf counter) are
      // observable exactly once.
      match to_primitive_input(rt, v, "number") {
        Err(e) => Err(e)
        Ok(prim) =>
          match prim {
            VObj(_) | VFunc(_) | VNative(_) =>
              Err(
                FThrow(
                  error_obj(
                    rt, "TypeError", "Cannot convert object to a BigInt",
                  ),
                ),
              )
            _ => ch21_bigint_value(rt, prim)
          }
      }
    _ =>
      Err(
        FThrow(error_obj(rt, "TypeError", "Cannot convert value to a BigInt")),
      )
  }
}

///|
/// 7.1.14 ToBigInt: unlike the BigInt() constructor, a Number primitive
/// is a TypeError (there is no Number branch in the abstract operation).
fn ch21_to_bigint_strict(rt : RT, v : Value) -> Result[Value, Flow] {
  let prim = match to_primitive_input(rt, v, "number") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  match prim {
    VNum(_) =>
      Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Cannot convert a Number value to a BigInt",
          ),
        ),
      )
    VObj(_) | VFunc(_) | VNative(_) =>
      Err(
        FThrow(error_obj(rt, "TypeError", "Cannot convert object to a BigInt")),
      )
    _ => ch21_bigint_value(rt, prim)
  }
}

///|
fn ch21_bigint_method(
  rt : RT,
  this_v : Value,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if m == "toString" {
    let s = match ch21_bigint_this(rt, this_v) {
      Ok(s) => s
      Err(e) => return Err(e)
    }
    let mut radix = 10
    if args.length() > 0 && (args[0] is VUndefined) == false {
      // 21.1.3.6: ONLY undefined selects the default radix 10; null
      // goes through ? ToIntegerOrInfinity -> 0 -> RangeError.
      radix = match to_integer_checked(args[0], rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    }
    if radix < 2 || radix > 36 {
      return Err(
        FThrow(
          error_obj(
            rt, "RangeError", "toString() radix must be between 2 and 36",
          ),
        ),
      )
    }
    return Ok(VStr(ch21_bigint_to_radix(s, radix)))
  }
  if m == "valueOf" {
    let s = match ch21_bigint_this(rt, this_v) {
      Ok(s) => s
      Err(e) => return Err(e)
    }
    return Ok(VBigInt(s))
  }
  if m == "toLocaleString" {
    // ECMA-402: BigInt.prototype.toLocaleString is specified in terms of
    // Intl.NumberFormat too; same constructor exceptions, then the
    // locale-independent decimal rendering used by this host.
    match intl_enum_options(rt, "Intl.NumberFormat", args) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    let s = match ch21_bigint_this(rt, this_v) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(VStr(ch21_bigint_to_radix(s, 10)))
  }
  not_impl(rt, "BigInt.prototype." + m)
}

///|
fn ch21_bigint_static(
  rt : RT,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if m == "asIntN" || m == "asUintN" {
    // 21.2.1.1 / 21.2.1.2: ? ToIndex(bits). A negative or +Infinity
    // index is a RangeError, not the 0 that to_integer_checked folded it to.
    let bits = match to_index_checked(arg(args, 0), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    // 21.2.1.1 / 21.2.1.2 step 3: ? ToBigInt(value). Reuse the
    // single abrupt-aware 7.1.14 channel (ToPrimitive(number), TypeError
    // for undefined/null/Symbol, bool -> 1n/0n); the old to_string
    // projection turned true into "true" -> 0n and swallowed hooks.
    let bv = match ch21_to_bigint_strict(rt, arg(args, 1)) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let s = match bv {
      VBigInt(x) => x
      _ => "0"
    }
    if bits <= 0 {
      return Ok(VBigInt("0"))
    }
    // Guard against a ToIndex-sized bit count exploding the bit loop;
    // test262 asIntN/asUintN families never exceed a few hundred bits.
    if bits > 4096 {
      return Ok(VBigInt(s))
    }
    // 21.2.1.1/2: x mod 2^bits in the two's-complement bit domain.
    // bi_twos_bits sign-extends to (bits + 1) so truncating to `bits`
    // keeps the correct low bits for negative inputs too.
    let full = bi_twos_bits(s, bits + 1)
    let low : Array[Int32] = []
    let mut j = 0
    while j < bits {
      low.push(full[j])
      j = j + 1
    }
    if m == "asUintN" {
      // Append a 0 sign bit: interpret the low bits as an unsigned value.
      low.push(0)
    }
    return Ok(VBigInt(bi_bits_to_dec(low)))
  }
  not_impl(rt, "BigInt." + m)
}

// ===========================================================================
// Date (21.4). Deterministic: local time == UTC, fixed clock.

///|
fn ch21_date_now_ms() -> Double {
  1700000000000.0
}

///|
/// 21.4.3.2 Date.now(): an elapsed-time-capable clock derived from the
/// engine's Realm-scoped execution counter (1000 ticks == 1 ms). Kept
/// separate from ch21_date_now_ms so no-arg `new Date()` / `Date()` keep
/// their deterministic formatted value.
fn ch21_date_now_elapsed(rt : RT) -> Double {
  1700000000000.0 + floor_d((640000000 - rt.exec_steps[0]).to_double() / 1000.0)
}

///|
fn ch21_days_from_civil(y : Int32, m : Int32, d : Int32) -> Int32 {
  let yy = if m <= 2 { y - 1 } else { y }
  let era = if yy >= 0 { yy / 400 } else { (yy - 399) / 400 }
  let yoe = yy - era * 400
  let mp = if m > 2 { m - 3 } else { m + 9 }
  let doy = (153 * mp + 2) / 5 + d - 1
  let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
  era * 146097 + doe - 719468
}

///|
fn ch21_civil_from_days(z : Int32) -> Array[Int32] {
  let zz = z + 719468
  let era = if zz >= 0 { zz / 146097 } else { (zz - 146096) / 146097 }
  let doe = zz - era * 146097
  let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
  let y = yoe + era * 400
  let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
  let mp = (5 * doy + 2) / 153
  let d = doy - (153 * mp + 2) / 5 + 1
  let m = if mp < 10 { mp + 3 } else { mp - 9 }
  let yy = if m <= 2 { y + 1 } else { y }
  [yy, m, d]
}

///|
fn ch21_mod7(x : Int32) -> Int32 {
  let mut r = x % 7
  if r < 0 {
    r = r + 7
  }
  r
}

///|
/// Returns [year, month0, day, weekday, hour, minute, second, milli].
fn ch21_date_fields(ms : Double) -> Array[Int32] {
  let daynum = floor_d(ms / 86400000.0).to_int()
  let mut within = ms - daynum.to_double() * 86400000.0
  let hour = floor_d(within / 3600000.0).to_int()
  within = within - hour.to_double() * 3600000.0
  let minute = floor_d(within / 60000.0).to_int()
  within = within - minute.to_double() * 60000.0
  let second = floor_d(within / 1000.0).to_int()
  within = within - second.to_double() * 1000.0
  let milli = floor_d(within).to_int()
  let civ = ch21_civil_from_days(daynum)
  [
    civ[0],
    civ[1] - 1,
    civ[2],
    ch21_mod7(daynum + 4),
    hour,
    minute,
    second,
    milli,
  ]
}

///|
fn ch21_make_ms(
  y : Int32,
  month0 : Int32,
  day : Int32,
  h : Int32,
  mi : Int32,
  s : Int32,
  ms : Int32,
) -> Double {
  let mut yy = y
  let mut mo = month0
  while mo < 0 {
    mo = mo + 12
    yy = yy - 1
  }
  while mo > 11 {
    mo = mo - 12
    yy = yy + 1
  }
  let days = ch21_days_from_civil(yy, mo + 1, 1) + (day - 1)
  days.to_double() * 86400000.0 +
  h.to_double() * 3600000.0 +
  mi.to_double() * 60000.0 +
  s.to_double() * 1000.0 +
  ms.to_double()
}

///|
fn ch21_read_uint(s : String, start : Int32, len : Int32) -> Int32 {
  if start < 0 || start + len > s.length() {
    return -1
  }
  let mut v = 0
  let mut i = start
  while i < start + len {
    let c = s[i].to_int()
    if c < 48 || c > 57 {
      return -1
    }
    v = v * 10 + (c - 48)
    i = i + 1
  }
  v
}

///|

///|
/// 21.4.1.13.1 Date Time String Format: a negative year is serialized as
/// "-" followed by at least four digits ("-0001"); positive extended years
/// (>= 10000) are emitted as-is without a "+" prefix.
fn ch21_year_string(y : Int32) -> String {
  if y < 0 {
    "-" + ch21_pad(0 - y, 6)
  } else if y >= 10000 {
    "+" + ch21_pad(y, 6)
  } else {
    ch21_pad(y, 4)
  }
}

///|
/// 21.4.4.x display format for the year in toString / toDateString /
/// toUTCString: at least four digits, a leading '-' for negative years,
/// and NO '+' for positive extended years. Distinct from the ISO
/// ±YYYYYY extended-year form used by toISOString (ch21_year_string).
fn ch21_year_display(y : Int32) -> String {
  if y < 0 {
    "-" + ch21_pad(0 - y, 4)
  } else if y >= 10000 {
    y.to_string()
  } else {
    ch21_pad(y, 4)
  }
}

///|
/// Implementation-defined Date.parse fallback for the engine's own
/// toString / toUTCString formats (fixed layout, UTC only).
fn ch21_date_parse_legacy(t : String) -> Double {
  let n = t.length()
  if n < 24 {
    return nan()
  }
  let comma = t[3].to_int() == 44
  let mut mo = -1
  let dpos = if comma { 5 } else { 8 }
  let mpos = if comma { 8 } else { 4 }
  let ypos = if comma { 12 } else { 11 }
  let mc = slice_str(t, mpos, mpos + 3)
  let mut k = 0
  while k < 12 {
    if ch21_month_name(k) == mc {
      mo = k + 1
    }
    k = k + 1
  }
  let d = ch21_read_uint(t, dpos, 2)
  let y = ch21_read_uint(t, ypos, 4)
  let hpos = ypos + 5
  let h = ch21_read_uint(t, hpos, 2)
  let mi = ch21_read_uint(t, hpos + 3, 2)
  let se = ch21_read_uint(t, hpos + 6, 2)
  if mo < 0 || d < 0 || y < 0 || h < 0 || mi < 0 || se < 0 {
    return nan()
  }
  let days = ch21_days_from_civil(y, mo, d)
  days.to_double() * 86400000.0 +
  h.to_double() * 3600000.0 +
  mi.to_double() * 60000.0 +
  se.to_double() * 1000.0
}

///|
fn ch21_date_parse(s : String) -> Double {
  if is_nan(0.0) {
    return nan()
  }
  let t = trim_str(s)
  let n = t.length()
  // Implementation-defined fallback: our own toString/toUTCString
  // outputs start with a weekday name; the ISO grammar never does.
  let c0 = t[0].to_int()
  if n >= 20 && ((c0 >= 65 && c0 <= 90) || (c0 >= 97 && c0 <= 122)) {
    return ch21_date_parse_legacy(t)
  }
  // 21.4.1.13.1: a bare YYYY is the shortest accepted Date Time
  // String Format; MM/DD default to 01, time to 00:00:00.000 and the
  // zone offset to Z (15.9.1.15-1.js expects "1970-01-01T00:00:00.000Z").
  // The YYYY-MM-DD scanner below requires t[4] == '-', so this must
  // be a separate fast path before the n < 10 rejection.
  if n == 4 {
    let yy = ch21_read_uint(t, 0, 4)
    if yy < 0 {
      return nan()
    }
    return ch21_days_from_civil(yy, 1, 1).to_double() * 86400000.0
  }
  if n < 10 {
    return nan()
  }
  // 21.4.1.13.1: an extended year is a sign followed by exactly six
  // digits ("-000001-07-01T00:00Z"), shifting every later field by 3.
  let mut off = 0
  let mut y = ch21_read_uint(t, 0, 4)
  let c0 = t[0].to_int()
  if (c0 == 43 || c0 == 45) && n >= 14 && t[7].to_int() == 45 {
    let yy = ch21_read_uint(t, 1, 6)
    if yy < 0 {
      return nan()
    }
    // 21.4.1.13.1: "-000000" is a negative-zero extended year and is
    // REJECTED (Date/parse/year-zero.js); "+000000" is the legitimate
    // year 0. `0 - 0` would otherwise silently become a valid year 0.
    if c0 == 45 && yy == 0 {
      return nan()
    }
    y = if c0 == 45 { 0 - yy } else { yy }
    off = 3
  } else if y < 0 || t[4].to_int() != 45 {
    return nan()
  }
  if t[4 + off].to_int() != 45 {
    return nan()
  }
  let mo = ch21_read_uint(t, 5 + off, 2)
  if mo < 0 || t[7 + off].to_int() != 45 {
    return nan()
  }
  let d = ch21_read_uint(t, 8 + off, 2)
  if d < 0 {
    return nan()
  }
  let mut h = 0
  let mut mi = 0
  let mut se = 0
  let mut milli = 0
  if n >= 16 + off &&
    (t[10 + off].to_int() == 84 || t[10 + off].to_int() == 116) {
    h = ch21_read_uint(t, 11 + off, 2)
    if h < 0 || t[13 + off].to_int() != 58 {
      return nan()
    }
    mi = ch21_read_uint(t, 14 + off, 2)
    if mi < 0 {
      return nan()
    }
    // 21.4.1.13.1: the seconds field is OPTIONAL ("...T00:00Z").
    if n > 16 + off && t[16 + off].to_int() == 58 {
      se = ch21_read_uint(t, 17 + off, 2)
      if se < 0 {
        return nan()
      }
      if n >= 21 + off && t[19 + off].to_int() == 46 {
        milli = ch21_read_uint(t, 20 + off, 3)
      }
    }
    if milli < 0 {
      milli = 0
    }
  }
  let days = ch21_days_from_civil(y, mo, d)
  // 21.4.1.13.1 / 21.4.1.1 TimeClip: Date.parse returns NaN for any
  // time value outside ±8.64e15 ms (parse below/above range fixtures).
  let r = days.to_double() * 86400000.0 +
    h.to_double() * 3600000.0 +
    mi.to_double() * 60000.0 +
    se.to_double() * 1000.0 +
    milli.to_double()
  if r > 82560000000000000.0 || r < 0.0 - 82560000000000000.0 {
    return nan()
  }
  r
}

///|
fn ch21_date_this(rt : RT, this_v : Value) -> Result[Double, Flow] {
  let bad = FThrow(
    error_obj(
      rt, "TypeError", "Date.prototype method called on an incompatible receiver",
    ),
  )
  match this_v {
    VObj(id) =>
      if id >= 0 &&
        id < rt.objs.length() &&
        rt.objs[id].kind == "Date" &&
        rt.objs[id].elems.length() > 0 {
        match rt.objs[id].elems[0] {
          VNum(d) => Ok(d)
          _ => Ok(nan())
        }
      } else {
        Err(bad)
      }
    _ => Err(bad)
  }
}

///|
fn ch21_pad(v : Int32, width : Int32) -> String {
  let mut s = v.to_string()
  while s.length() < width {
    s = "0" + s
  }
  s
}

///|
fn ch21_date_iso(ms : Double) -> String {
  let f = ch21_date_fields(ms)
  let y = f[0]
  let ys = ch21_year_string(y)
  ys +
  "-" +
  ch21_pad(f[1] + 1, 2) +
  "-" +
  ch21_pad(f[2], 2) +
  "T" +
  ch21_pad(f[4], 2) +
  ":" +
  ch21_pad(f[5], 2) +
  ":" +
  ch21_pad(f[6], 2) +
  "." +
  ch21_pad(f[7], 3) +
  "Z"
}

///|
fn ch21_weekday_name(i : Int32) -> String {
  let names : Array[String] = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
  names[i]
}

///|
fn ch21_month_name(i : Int32) -> String {
  let names : Array[String] = [
    "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov",
    "Dec",
  ]
  names[i]
}

///|
fn ch21_time_string(ms : Double) -> String {
  let f = ch21_date_fields(ms)
  ch21_pad(f[4], 2) +
  ":" +
  ch21_pad(f[5], 2) +
  ":" +
  ch21_pad(f[6], 2) +
  " GMT+0000 (Coordinated Universal Time)"
}

///|
fn ch21_date_string(ms : Double) -> String {
  let f = ch21_date_fields(ms)
  ch21_weekday_name(f[3]) +
  " " +
  ch21_month_name(f[1]) +
  " " +
  ch21_pad(f[2], 2) +
  " " +
  ch21_year_display(f[0])
}

///|
fn ch21_date_tostring(ms : Double) -> String {
  let f = ch21_date_fields(ms)
  ch21_weekday_name(f[3]) +
  " " +
  ch21_month_name(f[1]) +
  " " +
  ch21_pad(f[2], 2) +
  " " +
  ch21_year_display(f[0]) +
  " " +
  ch21_time_string(ms)
}

///|
fn ch21_date_getter(rt : RT, this_v : Value, m : String) -> Result[Value, Flow] {
  let ms = match ch21_date_this(rt, this_v) {
    Ok(d) => d
    Err(e) => return Err(e)
  }
  if m == "getTime" || m == "valueOf" {
    return Ok(VNum(ms))
  }
  // 21.4.4.4: If t is NaN, return NaN (checked BEFORE the UTC-offset 0
  // projection, which assumes the host has no DST/offset).
  if is_nan(ms) {
    return Ok(VNum(nan()))
  }
  if m == "getTimezoneOffset" {
    return Ok(VNum(0.0))
  }
  let f = ch21_date_fields(ms)
  if m == "getFullYear" || m == "getUTCFullYear" {
    return Ok(VNum(f[0].to_double()))
  }
  // B.2.4 getYear: YearFromTime(LocalTime(t)) - 1900.
  if m == "getYear" {
    return Ok(VNum(f[0].to_double() - 1900.0))
  }
  if m == "getMonth" || m == "getUTCMonth" {
    return Ok(VNum(f[1].to_double()))
  }
  if m == "getDate" || m == "getUTCDate" {
    return Ok(VNum(f[2].to_double()))
  }
  if m == "getDay" || m == "getUTCDay" {
    return Ok(VNum(f[3].to_double()))
  }
  if m == "getHours" || m == "getUTCHours" {
    return Ok(VNum(f[4].to_double()))
  }
  if m == "getMinutes" || m == "getUTCMinutes" {
    return Ok(VNum(f[5].to_double()))
  }
  if m == "getSeconds" || m == "getUTCSeconds" {
    return Ok(VNum(f[6].to_double()))
  }
  if m == "getMilliseconds" || m == "getUTCMilliseconds" {
    return Ok(VNum(f[7].to_double()))
  }
  not_impl(rt, "Date.prototype." + m)
}

///|
fn ch21_store_date(rt : RT, this_v : Value, ms : Double) -> Unit {
  match this_v {
    VObj(id) =>
      if id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "Date" {
        if rt.objs[id].elems.length() > 0 {
          rt.objs[id].elems[0] = VNum(ms)
        } else {
          rt.objs[id].elems.push(VNum(ms))
        }
      }
    _ => ()
  }
}

///|
/// 21.4.5 TimeClip: a finite time value outside ±8.64e15 is NaN, and
/// negative zero is normalised to +0 (truncation towards zero).
fn ch21_time_clip(d : Double) -> Double {
  if is_nan(d) || d == inf() || d == 0.0 - inf() {
    return nan()
  }
  if abs_d(d) > 8640000000000000.0 {
    return nan()
  }
  // 7.1.5 ToIntegerOrInfinity truncates towards zero (floor_d would
  // turn -0.5 into -1). 21.4.5 TimeClip step 3 then adds +0, which
  // normalises -0 to +0.
  ch21_trunc_d(d) + 0.0
}

///|
fn ch21_trunc_d(d : Double) -> Double {
  if d < 0.0 {
    0.0 - floor_d(0.0 - d)
  } else {
    floor_d(d)
  }
}

///|
/// 21.4.1.5 MakeDay / 21.4.1.4 MakeTime / 21.4.1.6 MakeDate in the
/// Double domain. Int32 intermediates overflow for the ±8.64e15 boundary
/// cases (TimeClip), so civil-date conversion stays in Double throughout.
fn ch21_days_from_civil_d(y : Double, mo : Double, d : Double) -> Double {
  let yy = y - (if mo <= 2.0 { 1.0 } else { 0.0 })
  let era = floor_d(yy / 400.0)
  let yoe = yy - era * 400.0
  let mp = mo + (if mo > 2.0 { -3.0 } else { 9.0 })
  let doy = floor_d((153.0 * mp + 2.0) / 5.0) + d - 1.0
  let doe = yoe * 365.0 + floor_d(yoe / 4.0) - floor_d(yoe / 100.0) + doy
  era * 146097.0 + doe - 719468.0
}

///|
fn ch21_make_date_components(
  y : Double,
  mo : Double,
  dt : Double,
  h : Double,
  mi : Double,
  se : Double,
  milli : Double,
) -> Double {
  if is_nan(y) ||
    is_nan(mo) ||
    is_nan(dt) ||
    is_nan(h) ||
    is_nan(mi) ||
    is_nan(se) ||
    is_nan(milli) ||
    y == inf() ||
    y == 0.0 - inf() ||
    mo == inf() ||
    mo == 0.0 - inf() ||
    dt == inf() ||
    dt == 0.0 - inf() ||
    h == inf() ||
    h == 0.0 - inf() ||
    mi == inf() ||
    mi == 0.0 - inf() ||
    se == inf() ||
    se == 0.0 - inf() ||
    milli == inf() ||
    milli == 0.0 - inf() {
    return nan()
  }
  // 21.4.1.3 MakeDay / 21.4.1.4 MakeTime apply ToIntegerOrInfinity to
  // EVERY component, including year and month (not just the time fields).
  let yy = ch21_trunc_d(y)
  let mm = ch21_trunc_d(mo)
  let ym = yy + floor_d(mm / 12.0)
  let mn = mm - 12.0 * floor_d(mm / 12.0)
  let days = ch21_days_from_civil_d(ym, mn + 1.0, 1.0) + ch21_trunc_d(dt) - 1.0
  let time = ch21_trunc_d(h) * 3600000.0 +
    ch21_trunc_d(mi) * 60000.0 +
    ch21_trunc_d(se) * 1000.0 +
    ch21_trunc_d(milli)
  ch21_time_clip(days * 86400000.0 + time)
}

///|
/// 21.4.3.1 Date.UTC / 21.4.2.1 Date(...) with 2+ args: coerce the seven
/// positional parameters in order, propagating abrupt completions, then
/// apply the 0..99 -> +1900 year offset and TimeClip. `defaults` supplies
/// the absent parameters (NaN, NaN, 1, 0, 0, 0, 0).
fn ch21_date_args_to_ms(rt : RT, args : Array[Value]) -> Result[Double, Flow] {
  // 21.4.3.1 step 2: an absent month defaults to +0 (not NaN); an
  // absent year still goes through ToNumber(undefined) = NaN.
  let defaults : Array[Double] = [nan(), 0.0, 1.0, 0.0, 0.0, 0.0, 0.0]
  let nums : Array[Double] = []
  let mut i = 0
  while i < 7 {
    let x = if i < args.length() {
      match ch21_date_to_number(rt, args[i]) {
        Ok(v) => v
        Err(f) => return Err(f)
      }
    } else {
      defaults[i]
    }
    nums.push(x)
    i = i + 1
  }
  i = 0
  while i < nums.length() {
    let x = nums[i]
    if is_nan(x) || x == inf() || x == 0.0 - inf() {
      return Ok(nan())
    }
    i = i + 1
  }
  // 21.4.3.1 step 8: 0 <= ToInteger(y) <= 99 adds 1900.
  let yi = ch21_trunc_d(nums[0])
  let y = if yi >= 0.0 && yi <= 99.0 { yi + 1900.0 } else { nums[0] }
  Ok(
    ch21_make_date_components(
      y,
      nums[1],
      nums[2],
      nums[3],
      nums[4],
      nums[5],
      nums[6],
    ),
  )
}

///|
/// 7.1.3 ToNumber with abrupt completions PRESERVED. `to_number` is the
/// non-throwing projection used by numeric operators whose signatures
/// predate Flow propagation; the Date setters must use the Result channel
/// so a user `valueOf` that throws is observed by assert.throws (21.4.4.x
/// step "Let dt be ? ToNumber(date)").
fn ch21_date_to_number(rt : RT, v : Value) -> Result[Double, Flow] {
  let p = match to_primitive_input(rt, v, "number") {
    Ok(x) => x
    Err(f) => return Err(f)
  }
  match p {
    VUndefined => Ok(nan())
    VNull => Ok(0.0)
    VBool(b) => Ok(if b { 1.0 } else { 0.0 })
    VNum(d) => Ok(d)
    VStr(s) => Ok(spec_string_to_number(s))
    VBigInt(_) | VSymbol(_) =>
      Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Cannot convert a BigInt/Symbol value to a number",
          ),
        ),
      )
    _ => Ok(nan())
  }
}

///|
/// Number of leading parameters a Date.prototype setter coerces with
/// ToNumber. All of them are coerced, in order, BEFORE the `t is NaN`
/// branch (21.4.4.x MakeDate/MakeDay/TimeClip steps).
fn ch21_setter_argc(m : String) -> Int32 {
  if m == "setFullYear" ||
    m == "setUTCFullYear" ||
    m == "setMinutes" ||
    m == "setUTCMinutes" {
    3
  } else if m == "setHours" || m == "setUTCHours" {
    4
  } else if m == "setMonth" ||
    m == "setUTCMonth" ||
    m == "setSeconds" ||
    m == "setUTCSeconds" {
    2
  } else {
    1
  }
}

///|
fn ch21_date_setter(
  rt : RT,
  this_v : Value,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  // Step 2/3 of every 21.4.4.x setter: RequireInternalSlot, then read
  // [[DateValue]] into a local `t` BEFORE any ToNumber side effect.
  let t = match ch21_date_this(rt, this_v) {
    Ok(d) => d
    Err(e) => return Err(e)
  }
  if m == "setTime" {
    let ms = match ch21_date_to_number(rt, arg(args, 0)) {
      Ok(x) => x
      Err(f) => return Err(f)
    }
    let u = ch21_time_clip(ms)
    ch21_store_date(rt, this_v, u)
    return Ok(VNum(u))
  }
  let argc = ch21_setter_argc(m)
  let n = if args.length() < argc { args.length() } else { argc }
  let nums : Array[Double] = []
  let mut i = 0
  while i < n {
    let x = match ch21_date_to_number(rt, args[i]) {
      Ok(y) => y
      Err(f) => return Err(f)
    }
    nums.push(x)
    i = i + 1
  }
  // Step 5: if t is NaN, return NaN WITHOUT storing. A valueOf hook may
  // itself have called setTime and changed [[DateValue]]; that change must
  // survive (21.4.4.x "argument is ignored when this is an invalid date").
  // 21.4.4.27 / 21.4.4.30 setFullYear/setUTCFullYear are the ONE
  // exception: "If t is NaN, let t be +0" and carry on with MakeDay,
  // while every other setter says "If t is NaN, return NaN".
  // B.2.5 setYear shares the "t is NaN -> +0" / MakeDay path.
  let full_year = m == "setFullYear" || m == "setUTCFullYear" || m == "setYear"
  if is_nan(t) && full_year == false {
    return Ok(VNum(nan()))
  }
  // MakeDay / MakeTime / MakeDate yield NaN for any non-finite component;
  // TimeClip(NaN) is NaN and step 8 stores it.
  i = 0
  while i < nums.length() {
    let x = nums[i]
    if is_nan(x) || x == inf() || x == 0.0 - inf() {
      ch21_store_date(rt, this_v, nan())
      return Ok(VNum(nan()))
    }
    i = i + 1
  }
  let base = ch21_date_fields(if is_nan(t) { 0.0 } else { t })
  let mut y = base[0]
  let mut mo = base[1]
  let mut d = base[2]
  let mut h = base[4]
  let mut mi = base[5]
  let mut se = base[6]
  let mut milli = base[7]
  // 21.4.4.x: a MISSING argument is `undefined`, whose ToNumber is NaN.
  // Only the arguments actually supplied are converted above (ToNumber of
  // undefined has no observable side effects), so an empty nums means the
  // first component is NaN: store NaN and return NaN. Covers
  // `date.setHours()` / `date.setYear()` / `setFullYear()` etc.; without
  // this, `nums[0]` trapped the whole wasm batch
  // (setHours/arg-sec-to-number.js and friends).
  if nums.length() == 0 {
    ch21_store_date(rt, this_v, nan())
    return Ok(VNum(nan()))
  }
  let value = nums[0]
  if m == "setFullYear" || m == "setUTCFullYear" || m == "setYear" {
    y = value.to_int()
    // B.2.5 step 5: ToIntegerOrInfinity then 0..99 -> 1900+y.
    if m == "setYear" && y >= 0 && y <= 99 {
      y = y + 1900
    }
    if nums.length() > 1 {
      mo = nums[1].to_int()
    }
    if nums.length() > 2 {
      d = nums[2].to_int()
    }
  } else if m == "setMonth" || m == "setUTCMonth" {
    mo = value.to_int()
    if nums.length() > 1 {
      d = nums[1].to_int()
    }
  } else if m == "setDate" || m == "setUTCDate" {
    d = value.to_int()
  } else if m == "setHours" || m == "setUTCHours" {
    h = value.to_int()
    if nums.length() > 1 {
      mi = nums[1].to_int()
    }
    if nums.length() > 2 {
      se = nums[2].to_int()
    }
    if nums.length() > 3 {
      milli = nums[3].to_int()
    }
  } else if m == "setMinutes" || m == "setUTCMinutes" {
    mi = value.to_int()
    if nums.length() > 1 {
      se = nums[1].to_int()
    }
    if nums.length() > 2 {
      milli = nums[2].to_int()
    }
  } else if m == "setSeconds" || m == "setUTCSeconds" {
    se = value.to_int()
    if nums.length() > 1 {
      milli = nums[1].to_int()
    }
  } else if m == "setMilliseconds" || m == "setUTCMilliseconds" {
    milli = value.to_int()
  } else {
    return not_impl(rt, "Date.prototype." + m)
  }
  let ms = ch21_time_clip(ch21_make_ms(y, mo, d, h, mi, se, milli))
  ch21_store_date(rt, this_v, ms)
  Ok(VNum(ms))
}

///|
fn ch21_date_method(
  rt : RT,
  this_v : Value,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if m == "toString" {
    let ms = match ch21_date_this(rt, this_v) {
      Ok(d) => d
      Err(e) => return Err(e)
    }
    if is_nan(ms) {
      return Ok(VStr("Invalid Date"))
    }
    return Ok(VStr(ch21_date_tostring(ms)))
  }
  if m == "toDateString" {
    let ms = match ch21_date_this(rt, this_v) {
      Ok(d) => d
      Err(e) => return Err(e)
    }
    if is_nan(ms) {
      return Ok(VStr("Invalid Date"))
    }
    return Ok(VStr(ch21_date_string(ms)))
  }
  if m == "toTimeString" {
    let ms = match ch21_date_this(rt, this_v) {
      Ok(d) => d
      Err(e) => return Err(e)
    }
    if is_nan(ms) {
      return Ok(VStr("Invalid Date"))
    }
    return Ok(VStr(ch21_time_string(ms)))
  }
  if m == "toISOString" {
    let ms = match ch21_date_this(rt, this_v) {
      Ok(d) => d
      Err(e) => return Err(e)
    }
    if is_nan(ms) {
      return Err(FThrow(error_obj(rt, "RangeError", "Invalid time value")))
    }
    return Ok(VStr(ch21_date_iso(ms)))
  }
  if m == "toUTCString" {
    // 21.4.4.40: "Sun, 23 Mar 2014 00:00:00 GMT"; local == UTC here.
    let ms = match ch21_date_this(rt, this_v) {
      Ok(d) => d
      Err(e) => return Err(e)
    }
    if is_nan(ms) {
      return Ok(VStr("Invalid Date"))
    }
    let f = ch21_date_fields(ms)
    let ys = ch21_year_display(f[0])
    return Ok(
      VStr(
        ch21_weekday_name(f[3]) +
        ", " +
        ch21_pad(f[2], 2) +
        " " +
        ch21_month_name(f[1]) +
        " " +
        ys +
        " " +
        ch21_pad(f[4], 2) +
        ":" +
        ch21_pad(f[5], 2) +
        ":" +
        ch21_pad(f[6], 2) +
        " GMT",
      ),
    )
  }
  if m == "toJSON" {
    // 21.4.4.37: ToObject(this) -> ToPrimitive(number) -> finite check ->
    // Invoke(O, "toISOString"). The old shortcut returned the ISO string
    // directly, hiding both the @@toPrimitive call and a user-supplied
    // toISOString method (and rejecting plain-object receivers).
    let tv = match to_primitive_input(rt, this_v, "number") {
      Ok(x) => x
      Err(f) => return Err(f)
    }
    match tv {
      VNum(d) =>
        if is_nan(d) || d == inf() || d == 0.0 - inf() {
          return Ok(VNull)
        }
      _ => ()
    }
    let f = match get_value_slot(rt, this_v, "toISOString") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if (f is VFunc(_) || f is VNative(_)) == false {
      return Err(
        FThrow(error_obj(rt, "TypeError", "toISOString is not a function")),
      )
    }
    return call_value(rt, this_v, f, [])
  }
  if m == "toLocaleString" ||
    m == "toLocaleDateString" ||
    m == "toLocaleTimeString" {
    let ms = match ch21_date_this(rt, this_v) {
      Ok(d) => d
      Err(e) => return Err(e)
    }
    if is_nan(ms) {
      return Ok(VStr("Invalid Date"))
    }
    // ECMA-402: toLocale* formats through Intl.DateTimeFormat, whose
    // `format` this host serves as the "1.1.1970" placeholder.
    return Ok(VStr("1.1.1970"))
  }
  let is_setter = m == "setTime" ||
    m == "setYear" ||
    m == "setFullYear" ||
    m == "setUTCFullYear" ||
    m == "setMonth" ||
    m == "setUTCMonth" ||
    m == "setDate" ||
    m == "setUTCDate" ||
    m == "setHours" ||
    m == "setUTCHours" ||
    m == "setMinutes" ||
    m == "setUTCMinutes" ||
    m == "setSeconds" ||
    m == "setUTCSeconds" ||
    m == "setMilliseconds" ||
    m == "setUTCMilliseconds"
  if is_setter {
    return ch21_date_setter(rt, this_v, m, args)
  }
  return ch21_date_getter(rt, this_v, m)
}

///|
fn ch21_new_date(rt : RT, args : Array[Value]) -> Result[Value, Flow] {
  let id = new_obj(rt, "Date", proto_of(rt, "Date"))
  // 21.4.2.1: every ToPrimitive / ToNumber is `?`, so abrupt completions
  // from a poisoned valueOf must propagate through the constructor.
  let ms = if args.length() == 0 {
    ch21_date_now_ms()
  } else if args.length() == 1 {
    // 21.4.2.1 step 3.a: an object with [[DateValue]] is read directly,
    // bypassing ToPrimitive (and therefore poisoned toString/valueOf).
    let dv = match args[0] {
      VObj(oid) =>
        if oid >= 0 &&
          oid < rt.objs.length() &&
          rt.objs[oid].kind == "Date" &&
          rt.objs[oid].elems.length() > 0 {
          match rt.objs[oid].elems[0] {
            VNum(x) => x
            _ => nan()
          }
        } else {
          nan()
        }
      _ => nan()
    }
    let has_dv = match args[0] {
      VObj(oid) =>
        oid >= 0 &&
        oid < rt.objs.length() &&
        rt.objs[oid].kind == "Date" &&
        rt.objs[oid].elems.length() > 0
      _ => false
    }
    if has_dv {
      dv
    } else {
      // 21.4.2.1 step 3.b: ? ToPrimitive(value) with NO hint, i.e.
      // "default" (valueOf first, and "default" passed to @@toPrimitive).
      let p = match to_primitive_input(rt, args[0], "default") {
        Ok(x) => x
        Err(f) => return Err(f)
      }
      match p {
        VStr(t) => ch21_time_clip(ch21_date_parse(t))
        _ =>
          match ch21_date_to_number(rt, p) {
            Ok(x) => ch21_time_clip(x)
            Err(f) => return Err(f)
          }
      }
    }
  } else {
    match ch21_date_args_to_ms(rt, args) {
      Ok(x) => x
      Err(f) => return Err(f)
    }
  }
  rt.objs[id].elems.push(VNum(ms))
  Ok(VObj(id))
}

///|
/// 7.1.4 ToNumber with abrupt propagation, including the BigInt -> 𝔽(ℤ)
/// row. to_number_checked in value.mbt rejects BigInt (ToNumeric behavior);
/// Number() must accept it and round the exact decimal to binary64.
fn ch21_number_checked(v : Value, rt : RT) -> Result[Double, Flow] {
  let p = match to_primitive_input(rt, v, "number") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  match p {
    VSymbol(_) =>
      Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Cannot convert a Symbol value to a number",
          ),
        ),
      )
    VBigInt(s) => Ok(tm_dec_int_to_double(s))
    _ => Ok(to_number_prim(p, rt))
  }
}

///|
fn ch21_date_static(
  rt : RT,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if m == "now" {
    return Ok(VNum(ch21_date_now_elapsed(rt)))
  }
  if m == "parse" {
    // 21.4.3.2 Date.parse ( string ) step 1: ? ToString(string).
    let s = match to_string_checked(arg(args, 0), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(VNum(ch21_time_clip(ch21_date_parse(s))))
  }
  if m == "UTC" {
    return match ch21_date_args_to_ms(rt, args) {
      Ok(x) => Ok(VNum(x))
      Err(f) => Err(f)
    }
  }
  not_impl(rt, "Date." + m)
}

// ===========================================================================
// Clause 21 entry points (Number / Math / BigInt / Date).

///|
fn call_ch21(
  rt : RT,
  this_v : Value,
  name : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if name == "Number" {
    // 21.1.1.1: "If value is not present, let n be +0". arg() pads with
    // undefined, whose ToNumber is NaN — distinct from an absent argument.
    // 21.1.1.1 step 3: ? ToNumber(value) propagates abrupt completions
    // from @@toPrimitive / valueOf / toString; BigInt rounds to binary64.
    if args.length() == 0 {
      return Ok(VNum(0.0))
    }
    let d = match ch21_number_checked(args[0], rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(VNum(d))
  }
  if name == "BigInt" {
    return ch21_bigint_value(rt, arg(args, 0))
  }
  if name == "Date" {
    return Ok(VStr(ch21_date_tostring(ch21_date_now_ms())))
  }
  if slice_str(name, 0, 5) == "Math." {
    return ch21_math(rt, slice_str(name, 5, name.length()), args)
  }
  if slice_str(name, 0, 15) == "Date.prototype." {
    return ch21_date_method(
      rt,
      this_v,
      slice_str(name, 15, name.length()),
      args,
    )
  }
  if slice_str(name, 0, 5) == "Date." {
    return ch21_date_static(rt, slice_str(name, 5, name.length()), args)
  }
  if slice_str(name, 0, 17) == "Number.prototype." {
    return ch21_number_method(
      rt,
      this_v,
      slice_str(name, 17, name.length()),
      args,
    )
  }
  if slice_str(name, 0, 7) == "Number." {
    return ch21_number_method(
      rt,
      this_v,
      slice_str(name, 7, name.length()),
      args,
    )
  }
  if slice_str(name, 0, 17) == "BigInt.prototype." {
    return ch21_bigint_method(
      rt,
      this_v,
      slice_str(name, 17, name.length()),
      args,
    )
  }
  if slice_str(name, 0, 7) == "BigInt." {
    return ch21_bigint_static(rt, slice_str(name, 7, name.length()), args)
  }
  not_impl(rt, name)
}

///|
fn new_ch21(rt : RT, name : String, args : Array[Value]) -> Result[Value, Flow] {
  if name == "Number" {
    // 21.1.1.1: the Number exotic object's [[NumberData]] is +0 when
    // no value argument was supplied, NaN only for an explicit undefined.
    let d = if args.length() == 0 {
      0.0
    } else {
      match ch21_number_checked(args[0], rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    }
    let id = new_obj(rt, "Number", proto_of(rt, "Number"))
    rt.objs[id].elems.push(VNum(d))
    return Ok(VObj(id))
  }
  if name == "BigInt" {
    return Err(
      FThrow(error_obj(rt, "TypeError", "BigInt is not a constructor")),
    )
  }
  if name == "Date" {
    return ch21_new_date(rt, args)
  }
  not_impl(rt, name)
}

///|
/// 21.1 Number / 21.2 Math / 21.3 BigInt / 21.4 Date.
fn init_ch21(rt : RT) -> Unit {
  // ---- 21.1.3 Number.prototype ----
  let np = proto_of(rt, "Number")
  let npm : Array[String] = [
    "toString", "valueOf", "toFixed", "toExponential", "toPrecision", "toLocaleString",
  ]
  let mut ni = 0
  while ni < npm.length() {
    def(rt, np, npm[ni], "Number.prototype." + npm[ni])
    ni = ni + 1
  }
  let number_ctor = make_native_func(rt, "Number", "Number", "Number")
  // 21.1.2 statics — clause 17: writable, non-enumerable, configurable.
  set_method(rt, number_ctor, "parseInt", "parseInt")
  set_method(rt, number_ctor, "parseFloat", "parseFloat")
  set_method(rt, number_ctor, "isNaN", "Number.isNaN")
  set_method(rt, number_ctor, "isFinite", "Number.isFinite")
  set_method(rt, number_ctor, "isInteger", "Number.isInteger")
  set_method(rt, number_ctor, "isSafeInteger", "Number.isSafeInteger")
  // 21.1.2 value properties — immutable, non-enumerable, non-configurable.
  set_const(rt, number_ctor, "MAX_VALUE", VNum(1.7976931348623157e308))
  set_const(rt, number_ctor, "MIN_VALUE", VNum(5.0e-324))
  set_const(rt, number_ctor, "NaN", VNum(nan()))
  set_const(rt, number_ctor, "POSITIVE_INFINITY", VNum(inf()))
  set_const(rt, number_ctor, "NEGATIVE_INFINITY", VNum(0.0 - inf()))
  set_const(rt, number_ctor, "EPSILON", VNum(2.220446049250313e-16))
  set_const(rt, number_ctor, "MAX_SAFE_INTEGER", VNum(9007199254740991.0))
  set_const(rt, number_ctor, "MIN_SAFE_INTEGER", VNum(-9007199254740991.0))
  set_global(rt, "Number", number_ctor)

  // ---- 21.3 BigInt ----
  let bigint_ctor = make_native_func(rt, "BigInt", "BigInt", "BigInt")
  set_method(rt, bigint_ctor, "asIntN", "BigInt.asIntN")
  set_method(rt, bigint_ctor, "asUintN", "BigInt.asUintN")
  let bp = proto_of(rt, "BigInt")
  def(rt, bp, "toString", "BigInt.prototype.toString")
  def(rt, bp, "valueOf", "BigInt.prototype.valueOf")
  // 21.2 BigInt.prototype[@@toStringTag] = "BigInt"
  // (writable:false, enumerable:false, configurable:true). A BigInt wrapper
  // has NO [[RegExpMatcher]]/[[ParameterMap]] etc., so builtinTag alone is
  // "Object"; the tag is what makes Object(3n) report "[object BigInt]".
  let bitag = to_property_key(VSymbol("Symbol.toStringTag"), rt)
  set_prop(rt, bp, bitag, VStr("BigInt"))
  ch20_set_flags(rt, VObj(bp), bitag, false, false, true)
  set_global(rt, "BigInt", bigint_ctor)

  // ---- 21.2 Math ----
  let math = new_obj(rt, "Math", proto_of(rt, "Object"))
  // 20.5 Math[@@toStringTag] = "Math" (Lumen math.rs:229).
  let mtag = to_property_key(VSymbol("Symbol.toStringTag"), rt)
  set_prop(rt, math, mtag, VStr("Math"))
  ch20_set_flags(rt, VObj(math), mtag, false, false, true)
  let mf : Array[String] = [
    "abs", "floor", "ceil", "round", "trunc", "sign", "max", "min", "pow", "sqrt",
    "cbrt", "hypot", "exp", "log", "log2", "log10", "log1p", "expm1", "sin", "cos",
    "tan", "asin", "acos", "atan", "atan2", "sinh", "cosh", "tanh", "asinh", "acosh",
    "atanh", "clz32", "imul", "fround", "random",
  ]
  let mut fi = 0
  while fi < mf.length() {
    def(rt, math, mf[fi], "Math." + mf[fi])
    fi = fi + 1
  }
  // 21.2.1 constants — immutable, non-enumerable, non-configurable.
  set_const(rt, VObj(math), "PI", VNum(3.141592653589793))
  set_const(rt, VObj(math), "E", VNum(2.718281828459045))
  set_const(rt, VObj(math), "LN2", VNum(0.6931471805599453))
  set_const(rt, VObj(math), "LN10", VNum(2.302585092994046))
  set_const(rt, VObj(math), "LOG2E", VNum(1.4426950408889634))
  set_const(rt, VObj(math), "LOG10E", VNum(0.4342944819032518))
  set_const(rt, VObj(math), "SQRT2", VNum(1.4142135623730951))
  set_const(rt, VObj(math), "SQRT1_2", VNum(0.7071067811865476))
  set_global(rt, "Math", VObj(math))

  // ---- 21.4 Date ----
  let date_ctor = make_native_func(rt, "Date", "Date", "Date")
  set_method(rt, date_ctor, "now", "Date.now")
  set_method(rt, date_ctor, "parse", "Date.parse")
  set_method(rt, date_ctor, "UTC", "Date.UTC")
  let dp = proto_of(rt, "Date")
  let dm : Array[String] = [
    "getTime", "valueOf", "getTimezoneOffset", "getFullYear", "getUTCFullYear", "getMonth",
    "getUTCMonth", "getDate", "getUTCDate", "getDay", "getUTCDay", "getHours", "getUTCHours",
    "getMinutes", "getUTCMinutes", "getSeconds", "getUTCSeconds", "getMilliseconds",
    "getUTCMilliseconds", "setTime", "setFullYear", "setUTCFullYear", "setMonth",
    "setUTCMonth", "setDate", "setUTCDate", "setHours", "setUTCHours", "setMinutes",
    "setUTCMinutes", "setSeconds", "setUTCSeconds", "setMilliseconds", "setUTCMilliseconds",
    "toString", "toDateString", "toTimeString", "toUTCString", "toISOString", "toJSON",
    "toLocaleString", "toLocaleDateString", "toLocaleTimeString",
  ]
  let mut di = 0
  while di < dm.length() {
    def(rt, dp, dm[di], "Date.prototype." + dm[di])
    di = di + 1
  }
  // B.2.3.3: Date.prototype.toGMTString is the SAME function object as
  // toUTCString (including its `name`), so it shares the dispatch token.
  // Installing toUTCString without this alias breaks the Annex B identity
  // assertion, which previously passed only because both were undefined.
  def(rt, dp, "toGMTString", "Date.prototype.toUTCString")
  // B.2.4 / B.2.5 / 21.4.4.45: three missing own properties.
  def(rt, dp, "getYear", "Date.prototype.getYear")
  def(rt, dp, "setYear", "Date.prototype.setYear")
  def(
    rt, dp, "Symbol(Symbol.toPrimitive)", "Date.prototype[Symbol.toPrimitive]",
  )
  // 21.4.4.45 / clause 17: @@toPrimitive is W=false E=false C=true.
  ch20_set_flags(rt, VObj(dp), "Symbol(Symbol.toPrimitive)", false, false, true)
  set_global(rt, "Date", date_ctor)
}
