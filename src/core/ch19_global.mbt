/// ECMA-262 17th edition (ES2026) clause 19: The Global Object.
///
/// Value properties (undefined / NaN / Infinity) and the global functions
/// (eval, isFinite, isNaN, parseFloat, parseInt, URI handling) live here.
/// Clause 21's Number.parseInt / Number.parseFloat share the same built-in
/// function objects, so both are registered under the same native name and
/// routed into this file.
///
/// Strings are handled as sequences of UTF-16 code units (`s[i].to_int()`
/// yields one code unit), which matches the code-unit walks of 19.2.6.5
/// Encode and 19.2.6.6 Decode exactly; surrogate pairs are combined via
/// CodePointAt before UTF-8 transformation.

///|
/// Uppercase hexadecimal digit as a one-character String ("0".."F").
fn ch19_hex_digit_char(d : Int32) -> String {
  if d < 10 {
    char_of(48 + d)
  } else {
    char_of(65 + d - 10)
  }
}

///|
/// "%XX": percent-escape one octet with uppercase hex (19.2.6.5 step 5.e.iii).
fn ch19_pct2(byte : Int32) -> String {
  "%" + ch19_hex_digit_char(byte / 16) + ch19_hex_digit_char(byte % 16)
}

///|
/// "%uXXXX": Annex B.2.1 escape format for one UTF-16 code unit.
fn ch19_pct4(unit : Int32) -> String {
  "%u" +
  ch19_hex_digit_char(unit / 4096 % 16) +
  ch19_hex_digit_char(unit / 256 % 16) +
  ch19_hex_digit_char(unit / 16 % 16) +
  ch19_hex_digit_char(unit % 16)
}

///|
/// Number of leading 1 bits in the binary representation of an octet
/// (19.2.6.6 step 5.f.ii: "Let n be the number of leading 1 bits").
fn ch19_leading_ones(b : Int32) -> Int32 {
  let mut n = 0
  let mut x = b
  let mut bit = 128
  while bit > 0 && x >= bit {
    n = n + 1
    x = x - bit
    bit = bit / 2
  }
  n
}

///|
/// UTF-8 transformation of one code point into its percent-escaped octets
/// (19.2.6.5 step 5.d–e). All arithmetic stays on Int (`/` and `%` replace
/// shift/mask; the engine avoids bitwise operators throughout).
fn ch19_utf8_escape(cp : Int32) -> String {
  if cp < 0x80 {
    ch19_pct2(cp)
  } else if cp < 0x800 {
    ch19_pct2(192 + cp / 64) + ch19_pct2(128 + cp % 64)
  } else if cp < 0x10000 {
    ch19_pct2(224 + cp / 4096) +
    ch19_pct2(128 + cp / 64 % 64) +
    ch19_pct2(128 + cp % 64)
  } else {
    ch19_pct2(240 + cp / 262144) +
    ch19_pct2(128 + cp / 4096 % 64) +
    ch19_pct2(128 + cp / 64 % 64) +
    ch19_pct2(128 + cp % 64)
  }
}

///|
/// UTF-8 transformation in the decoding direction (19.2.6.6 step 5.h:
/// "If octets does not contain a valid UTF-8 encoding of a Unicode code
/// point, throw a URIError"). Returns -1 for invalid sequences: overlong
/// forms (C0/C1, E0 80..9F, F0 80..8F), surrogates (ED A0..BF), bytes above
/// U+10FFFF (F4 90..FF) and malformed continuations.
fn ch19_utf8_code_point(octets : Array[Int32]) -> Int32 {
  let n = octets.length()
  if n == 1 {
    return octets[0]
  }
  if n == 2 {
    let b0 = octets[0]
    let b1 = octets[1]
    if b0 < 0xC2 || b0 > 0xDF {
      return -1
    }
    if b1 < 0x80 || b1 > 0xBF {
      return -1
    }
    return b0 % 32 * 64 + b1 % 64
  }
  if n == 3 {
    let b0 = octets[0]
    let b1 = octets[1]
    let b2 = octets[2]
    if b0 < 0xE0 || b0 > 0xEF {
      return -1
    }
    if b1 < 0x80 || b1 > 0xBF {
      return -1
    }
    if b2 < 0x80 || b2 > 0xBF {
      return -1
    }
    if b0 == 0xE0 && b1 < 0xA0 {
      return -1
    }
    if b0 == 0xED && b1 > 0x9F {
      return -1
    }
    return b0 % 16 * 4096 + b1 % 64 * 64 + b2 % 64
  }
  if n == 4 {
    let b0 = octets[0]
    let b1 = octets[1]
    let b2 = octets[2]
    let b3 = octets[3]
    if b0 < 0xF0 || b0 > 0xF4 {
      return -1
    }
    if b1 < 0x80 || b1 > 0xBF {
      return -1
    }
    if b2 < 0x80 || b2 > 0xBF {
      return -1
    }
    if b3 < 0x80 || b3 > 0xBF {
      return -1
    }
    if b0 == 0xF0 && b1 < 0x90 {
      return -1
    }
    if b0 == 0xF4 && b1 > 0x8F {
      return -1
    }
    return b0 % 8 * 262144 + b1 % 64 * 4096 + b2 % 64 * 64 + b3 % 64
  }
  -1
}

///|
/// 19.2.6.5 Encode step 5.a: unescapedSet is the ASCII word characters
/// (a–z A–Z 0–9 _) plus "-.!~*'()" plus the per-function extraUnescaped.
fn ch19_uri_unescaped(c : Int32, extra : String) -> Bool {
  let is_word = (c >= 48 && c <= 57) ||
    (c >= 65 && c <= 90) ||
    (c >= 97 && c <= 122) ||
    c == 95
  if is_word {
    return true
  }
  if c == 45 ||
    c == 46 ||
    c == 33 ||
    c == 126 ||
    c == 42 ||
    c == 39 ||
    c == 40 ||
    c == 41 {
    return true
  }
  c < 128 && str_contains(extra, char_of(c))
}

///|
/// 10^n by repeated multiplication (exact for n ≤ 22; adequate scaling
/// elsewhere). Used by ch19_parse_float.
fn ch19_pow10(n : Int32) -> Double {
  let mut f = 1.0
  let mut i = 0
  while i < n {
    f = f * 10.0
    i = i + 1
  }
  f
}

///|
/// 19.2.5 parseInt ( string [ , radix ] ). The ch19_* helpers below are the
/// shared contract used by the clause-21 Number statics.
/// NOTE (19.2.5): "This function may interpret only a leading portion of
/// string as an integer value; it ignores any code units that cannot be
/// interpreted as part of the notation of an integer…".
/// Aligned to spec: 19.2.5 step 3 returns NaN when R is outside 2-36.
fn ch19_parse_int(rt : RT, args : Array[Value]) -> Result[Value, Flow] {
  // 19.2.x step 1: ? ToString(string).
  let sv = match to_string_checked(arg(args, 0), rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let s = spec_trim_ws(sv)
  // 19.2.5 step 2: Let R be ? ToInt32(radix). The old `to_integer`
  // skipped the abrupt check (a throwing valueOf was swallowed) and had
  // no modulo-2^32 wraparound (4294967298 must behave like radix 2).
  let mut radix = if args.length() > 1 {
    let u = match sp_to_uint32_checked(args[1], rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if u >= 2147483648.0 {
      (u - 4294967296.0).to_int()
    } else {
      u.to_int()
    }
  } else {
    0
  }
  // 19.2.5 step 3: if R < 2 or R > 36, return NaN.
  if radix != 0 && (radix < 2 || radix > 36) {
    return Ok(VNum(nan()))
  }
  let mut i = 0
  let mut neg = false
  if i < s.length() && (s[i].to_int() == 43 || s[i].to_int() == 45) {
    neg = s[i].to_int() == 45
    i = i + 1
  }
  // StrNumericLiteral: 0x / 0X prefix selects radix 16 when radix is 0/absent.
  if radix == 0 || radix == 16 {
    if i + 2 <= s.length() &&
      s[i].to_int() == 48 &&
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
    if c >= 48 && c <= 57 {
      d = c - 48
    } else if c >= 97 && c <= 122 {
      d = c - 87
    } else if c >= 65 && c <= 90 {
      d = c - 55
    }
    if d < 0 || d >= radix {
      break
    }
    acc = acc * radix.to_double() + d.to_double()
    any = true
    i = i + 1
  }
  if any == false {
    return Ok(VNum(nan()))
  }
  Ok(VNum(if neg { -acc } else { acc }))
}

///|
/// 19.2.4 parseFloat ( string ): "Let trimmedPrefix be the longest prefix of
/// trimmed that satisfies the syntax of a StrDecimalLiteral … Return the
/// StringNumericValue of parsedNumber." The StrDecimalLiteral grammar is
/// sign? ( Infinity | DecimalDigits . DecimalDigits_opt ExponentPart_opt |
/// . DecimalDigits ExponentPart_opt | DecimalDigits ExponentPart_opt ); an
/// incomplete ExponentPart ("1e", "1e+") is not part of any match and is
/// therefore ignored. The value is computed as an integer mantissa scaled by
/// a single power of ten, which rounds like StringNumericValue for all
/// ordinary inputs.
/// NOTE (19.2.4): "This function may interpret only a leading portion of
/// string as a Number value; it ignores any code units that cannot be
/// interpreted as part of the notation of a decimal literal…".
fn ch19_parse_float(rt : RT, args : Array[Value]) -> Result[Value, Flow] {
  // 19.2.x step 1: ? ToString(string).
  let sv = match to_string_checked(arg(args, 0), rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let s = spec_trim_ws(sv)
  let n = s.length()
  let mut i = 0
  let mut neg = false
  if i < n && (s[i].to_int() == 43 || s[i].to_int() == 45) {
    neg = s[i].to_int() == 45
    i = i + 1
  }
  // StrUnsignedDecimalLiteral : Infinity (case-sensitive, not "infinity").
  if i + 8 <= n && slice_str(s, i, i + 8) == "Infinity" {
    return Ok(VNum(if neg { 0.0 - inf() } else { inf() }))
  }
  // All significant digits go into one integer mantissa; `frac` counts the
  // digits that came from the fraction part.
  let mut mant = 0.0
  let mut digits = 0
  let mut frac = 0
  while i < n {
    let c = s[i].to_int()
    if c < 48 || c > 57 {
      break
    }
    mant = mant * 10.0 + (c - 48).to_double()
    digits = digits + 1
    i = i + 1
  }
  if i < n && s[i].to_int() == 46 {
    i = i + 1
    while i < n {
      let c = s[i].to_int()
      if c < 48 || c > 57 {
        break
      }
      mant = mant * 10.0 + (c - 48).to_double()
      digits = digits + 1
      frac = frac + 1
      i = i + 1
    }
  }
  if digits == 0 {
    return Ok(VNum(nan()))
  }
  // ExponentPart : ExponentIndicator SignedInteger. "1e" / "1e+" do not
  // satisfy the grammar, so the exponent is ignored: only a complete run of
  // digits after the optional sign changes the scaling.
  let mut expo = 0
  if i < n && (s[i].to_int() == 101 || s[i].to_int() == 69) {
    i = i + 1
    let mut eneg = false
    if i < n && (s[i].to_int() == 43 || s[i].to_int() == 45) {
      eneg = s[i].to_int() == 45
      i = i + 1
    }
    let mut expv = 0
    let mut edigits = 0
    while i < n {
      let c = s[i].to_int()
      if c < 48 || c > 57 {
        break
      }
      if expv < 100000 {
        expv = expv * 10 + (c - 48)
      }
      edigits = edigits + 1
      i = i + 1
    }
    if edigits > 0 {
      expo = if eneg { 0 - expv } else { expv }
    }
  }
  let adj = expo - frac
  let value = if adj >= 0 {
    mant * ch19_pow10(adj)
  } else {
    mant / ch19_pow10(0 - adj)
  }
  Ok(VNum(if neg { 0.0 - value } else { value }))
}

///|
/// 19.2.3 isNaN ( value ): coerces with ToNumber first.
/// NOTE (19.2.3): "A reliable way for ECMAScript code to test if a value X is
/// NaN is an expression of the form X !== X. The result will be true if and
/// only if X is NaN." (Number.isNaN, clause 21, deliberately does not coerce.)
fn ch19_is_nan(rt : RT, args : Array[Value]) -> Result[Value, Flow] {
  let d = match to_number_checked(arg(args, 0), rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  Ok(VBool(is_nan(d)))
}

///|
/// 19.2.2 isFinite ( value ): "Let number be ? ToNumber(value). If number is
/// a finite Number, return true. Return false."
fn ch19_is_finite(rt : RT, args : Array[Value]) -> Result[Value, Flow] {
  let d = match to_number_checked(arg(args, 0), rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  Ok(VBool(is_nan(d) == false && d < inf() && d > 0.0 - inf()))
}

///|
/// 19.2.1 eval ( x ): direct eval. The source is parsed as a Script and
/// evaluated in the caller's variable environment (18.2.1.1), inheriting the
/// caller's strictness even without its own Use Strict Directive (11.2.2).
fn call_eval(rt : RT, args : Array[Value]) -> Result[Value, Flow] {
  // 19.2.1 step 2 / 18.2.1.1 PerformEval step 1: if x is NOT a String,
  // return x UNCHANGED. ToString here would turn objects into source text
  // (non-string-object.js: ordinary / Number / Boolean / String wrappers).
  let x = arg(args, 0)
  let src = match x {
    VStr(s) => s
    _ => return Ok(x)
  }
  // 18.2.1.1 PerformEval: an INDIRECT eval is evaluated as global code in
  // the REALM's global environment, with no inherited strictness, no
  // [[NewTarget]] function record and no PrivateEnvironment. A direct eval
  // inherits all three from the caller (11.2.2).
  if rt.eval_direct.length() > 0 && rt.eval_direct[0] {
    let call_env = if rt.eval_env.length() > 0 { rt.eval_env[0] } else { 0 }
    exec_program_in(
      rt,
      src,
      call_env,
      rt.private_env,
      env_has_function_record(rt, call_env),
    )
  } else {
    // The global environment record is the root of the caller's
    // environment chain; resolving bindings from it keeps harness-supplied
    // globals visible while no PrivateEnvironment or strictness leaks in.
    // 18.2.1.1 step 11: an indirect eval is GLOBAL code — lexEnv, varEnv
    // and thisEnv are the Realm's global Environment Record, privateEnv is
    // null and strictness comes ONLY from its own Directive Prologue.
    // `rt.eval_env[0]` describes the CURRENT caller: EFieldInit sets it to
    // the field-initializer function env, so `(0,eval)('arguments;')`
    // inside a class field resolved the wrong binding (indirect-eval-
    // contains-arguments.js). Save/restore so the caller is untouched.
    let saved_env = if rt.eval_env.length() > 0 { rt.eval_env[0] } else { 0 }
    let saved_this = rt.eval_this[0]
    let saved_strict = if rt.strict.length() > 0 { rt.strict[0] } else { false }
    // 9.1.1.4: the global Environment Record has BOTH an ObjectRecord and
    // a DeclarativeRecord. This engine models the latter as a child env of
    // env 0 (see exec_program_stmts -> eval_block_comp), so an indirect
    // eval's lexEnv must start at that child; starting at env 0 made a
    // top-level `let x` invisible to `(0, eval)('x')`.
    let realm_g = if rt.active_realm_global.length() > 0 &&
      rt.active_realm_global[0] >= 0 {
      rt.active_realm_global[0]
    } else {
      -1
    }
    // 18.2.1.1 / 9.3: `other.eval(...)` is INDIRECT global code in
    // other's realm. Its global env is the realm's own kind="global"
    // record (var_target_env stops there), and rt.global[0] is swapped
    // for the duration so global object-record writes go to `other`.
    let ge = if realm_g >= 0 {
      match rt.objs[realm_g].props.get(char_of(0) + "realm_global_env") {
        Some(VNum(d)) => d.to_int()
        // 9.1.1.4: never fall back to env 0 (the MAIN realm's global
        // environment). Writing a `var` there leaked the binding into the
        // caller's global object (eval-realm-indirect.js).
        _ => {
          let e = new_env_kind(rt, -1, "global")
          // 9.1.1.4: remember the Realm's global OBJECT on the record.
          // rt.global[0] is restored to the main global as soon as this
          // eval returns, so a function born here still needs to sync
          // `var` writes to the right object.
          rt.envs[e].vars[char_of(0) + "realm_global"] = VNum(
            realm_g.to_double(),
          )
          rt.objs[realm_g].props[char_of(0) + "realm_global_env"] = VNum(
            e.to_double(),
          )
          e
        }
      }
    } else {
      match rt.envs[0].vars.get(char_of(0) + "global_lex_env") {
        Some(VNum(d)) => d.to_int()
        _ => 0
      }
    }
    let saved_global = rt.global[0]
    let saved_ag = if rt.active_realm_global.length() > 0 {
      rt.active_realm_global[0]
    } else {
      -1
    }
    if realm_g >= 0 {
      rt.global[0] = realm_g
    }
    rt.eval_env[0] = ge
    rt.eval_this[0] = VUndefined
    rt.strict[0] = false
    // parse goal is Script (no inherited [[NewTarget]] / function-record
    // goal), so `new.target` in the eval string is a Syntax Error.
    let r = exec_program_in(rt, src, ge, [], false)
    rt.global[0] = saved_global
    if rt.active_realm_global.length() > 0 {
      rt.active_realm_global[0] = saved_ag
    }
    rt.eval_env[0] = saved_env
    rt.eval_this[0] = saved_this
    rt.strict[0] = saved_strict
    r
  }
}

///|
/// 19.2.6.5 Encode ( string, extraUnescaped ) — shared body of 19.2.6.3
/// encodeURI (extraUnescaped = ";/?:@&=+$,#") and 19.2.6.4 encodeURIComponent
/// (extraUnescaped = "").
/// NOTE (19.2.6.5): "Because percent-encoding is used to represent individual
/// octets, a single code point may be expressed as multiple consecutive
/// escape sequences (one for each of its 8-bit UTF-8 code units)."
fn ch19_encode_uri(
  rt : RT,
  args : Array[Value],
  extra : String,
) -> Result[Value, Flow] {
  // 19.2.x step 1: ? ToString(x). The plain to_string projection
  // skipped ToPrimitive(hint=string) and swallowed abrupt completions.
  let s = match to_string_checked(arg(args, 0), rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let len = s.length()
  let mut out = ""
  let mut k = 0
  while k < len {
    let c = s[k].to_int()
    if ch19_uri_unescaped(c, extra) {
      out = out + char_of(c)
      k = k + 1
    } else {
      // CodePointAt(string, k): combine a surrogate pair, reject an unpaired
      // surrogate with URIError (19.2.6.5 step 5.b.ii).
      let mut cp = c
      let mut step = 1
      if c >= 0xD800 && c <= 0xDBFF {
        if k + 1 < len {
          let c2 = s[k + 1].to_int()
          if c2 >= 0xDC00 && c2 <= 0xDFFF {
            cp = 0x10000 + (c - 0xD800) * 1024 + (c2 - 0xDC00)
            step = 2
          } else {
            return Err(FThrow(error_obj(rt, "URIError", "URI malformed")))
          }
        } else {
          return Err(FThrow(error_obj(rt, "URIError", "URI malformed")))
        }
      } else if c >= 0xDC00 && c <= 0xDFFF {
        return Err(FThrow(error_obj(rt, "URIError", "URI malformed")))
      }
      out = out + ch19_utf8_escape(cp)
      k = k + step
    }
  }
  Ok(VStr(out))
}

///|
/// 19.2.6.6 Decode ( string, preserveEscapeSet ) — shared body of 19.2.6.1
/// decodeURI (preserveEscapeSet = ";/?:@&=+$,#") and 19.2.6.2
/// decodeURIComponent (preserveEscapeSet = "").
/// NOTE (19.2.6.6): "RFC 3629 prohibits the decoding of invalid UTF-8 octet
/// sequences. For example, the invalid sequence 0xC0 0x80 must not decode
/// into the code unit 0x0000. Implementations of the Decode algorithm are
/// required to throw a URIError when encountering such invalid sequences."
fn ch19_decode_uri(
  rt : RT,
  args : Array[Value],
  preserve : String,
) -> Result[Value, Flow] {
  // 19.2.x step 1: ? ToString(x). The plain to_string projection
  // skipped ToPrimitive(hint=string) and swallowed abrupt completions.
  let s = match to_string_checked(arg(args, 0), rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let len = s.length()
  let mut out = ""
  let mut k = 0
  while k < len {
    let c = s[k].to_int()
    let mut seg = char_of(c)
    if c == 37 {
      // ParseHexOctet (19.2.6.7): exactly two hex digits after '%'.
      if k + 3 > len {
        return Err(FThrow(error_obj(rt, "URIError", "URI malformed")))
      }
      let escape = slice_str(s, k, k + 3)
      let h1 = spec_hex_digit(s[k + 1].to_int())
      let h2 = spec_hex_digit(s[k + 2].to_int())
      if h1 < 0 || h2 < 0 {
        return Err(FThrow(error_obj(rt, "URIError", "URI malformed")))
      }
      let first = h1 * 16 + h2
      k = k + 2
      let n = ch19_leading_ones(first)
      if n == 0 {
        // ASCII octet: preserve the original "%XX" text when the character is
        // in preserveEscapeSet (decodeURI keeps ";/?:@&=+$,#" escaped).
        seg = if str_contains(preserve, char_of(first)) {
          escape
        } else {
          char_of(first)
        }
      } else {
        if n == 1 || n > 4 {
          return Err(FThrow(error_obj(rt, "URIError", "URI malformed")))
        }
        let octets : Array[Int32] = []
        octets.push(first)
        let mut j = 1
        while j < n {
          k = k + 1
          if k + 3 > len {
            return Err(FThrow(error_obj(rt, "URIError", "URI malformed")))
          }
          if s[k].to_int() != 37 {
            return Err(FThrow(error_obj(rt, "URIError", "URI malformed")))
          }
          let b1 = spec_hex_digit(s[k + 1].to_int())
          let b2 = spec_hex_digit(s[k + 2].to_int())
          if b1 < 0 || b2 < 0 {
            return Err(FThrow(error_obj(rt, "URIError", "URI malformed")))
          }
          octets.push(b1 * 16 + b2)
          k = k + 2
          j = j + 1
        }
        let cp = ch19_utf8_code_point(octets)
        if cp < 0 {
          return Err(FThrow(error_obj(rt, "URIError", "URI malformed")))
        }
        // UTF16EncodeCodePoint: char_of yields the 1–2 code units of cp.
        seg = char_of(cp)
      }
    }
    out = out + seg
    k = k + 1
  }
  Ok(VStr(out))
}

///|
/// Annex B.2.1 escape ( string ): unreserved set is the ASCII word characters
/// plus "@*_+-./"; code units ≤ 0xFF become "%XX", larger ones "%uXXXX"
/// (per UTF-16 code unit, so a non-BMP character is two escapes).
fn ch19_escape(rt : RT, args : Array[Value]) -> Result[Value, Flow] {
  // 19.2.x step 1: ? ToString(x). The plain to_string projection
  // skipped ToPrimitive(hint=string) and swallowed abrupt completions.
  let s = match to_string_checked(arg(args, 0), rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let mut out = ""
  let mut k = 0
  while k < s.length() {
    let c = s[k].to_int()
    let is_word = (c >= 48 && c <= 57) ||
      (c >= 65 && c <= 90) ||
      (c >= 97 && c <= 122)
    let is_punct = c == 64 ||
      c == 42 ||
      c == 95 ||
      c == 43 ||
      c == 45 ||
      c == 46 ||
      c == 47
    if is_word || is_punct {
      out = out + char_of(c)
    } else if c <= 0xFF {
      out = out + ch19_pct2(c)
    } else {
      out = out + ch19_pct4(c)
    }
    k = k + 1
  }
  Ok(VStr(out))
}

///|
/// Annex B.2.2 unescape ( string ): "%uXXXX" / "%XX" are replaced by their
/// code units; malformed sequences are copied verbatim and never throw.
fn ch19_unescape(rt : RT, args : Array[Value]) -> Result[Value, Flow] {
  // 19.2.x step 1: ? ToString(x). The plain to_string projection
  // skipped ToPrimitive(hint=string) and swallowed abrupt completions.
  let s = match to_string_checked(arg(args, 0), rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let len = s.length()
  let mut out = ""
  let mut k = 0
  while k < len {
    let c = s[k].to_int()
    if c == 37 && k + 5 < len && s[k + 1].to_int() == 117 {
      // "%u" + 4 hex digits.
      let h1 = spec_hex_digit(s[k + 2].to_int())
      let h2 = spec_hex_digit(s[k + 3].to_int())
      let h3 = spec_hex_digit(s[k + 4].to_int())
      let h4 = spec_hex_digit(s[k + 5].to_int())
      if h1 >= 0 && h2 >= 0 && h3 >= 0 && h4 >= 0 {
        let unit = ((h1 * 16 + h2) * 16 + h3) * 16 + h4
        out = out + char_of(unit)
        k = k + 6
      } else {
        out = out + char_of(c)
        k = k + 1
      }
    } else if c == 37 && k + 2 < len {
      // "%" + 2 hex digits.
      let h1 = spec_hex_digit(s[k + 1].to_int())
      let h2 = spec_hex_digit(s[k + 2].to_int())
      if h1 >= 0 && h2 >= 0 {
        out = out + char_of(h1 * 16 + h2)
        k = k + 3
      } else {
        out = out + char_of(c)
        k = k + 1
      }
    } else {
      out = out + char_of(c)
      k = k + 1
    }
  }
  Ok(VStr(out))
}

///|
/// Clause 19 entry: every fully-qualified name owned by this clause arrives
/// here with its full name ("eval", "parseInt", "decodeURI", …).
fn call_ch19(
  rt : RT,
  _this_v : Value,
  name : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if name == "eval" {
    return call_eval(rt, args)
  }
  if name == "parseInt" {
    return ch19_parse_int(rt, args)
  }
  if name == "parseFloat" {
    return ch19_parse_float(rt, args)
  }
  if name == "isNaN" {
    return ch19_is_nan(rt, args)
  }
  if name == "isFinite" {
    return ch19_is_finite(rt, args)
  }
  // 19.2.6.3 / 19.2.6.4: extraUnescaped = ";/?:@&=+$,#" for encodeURI only.
  if name == "encodeURI" {
    return ch19_encode_uri(rt, args, ";/?:@&=+$,#")
  }
  if name == "encodeURIComponent" {
    return ch19_encode_uri(rt, args, "")
  }
  // 19.2.6.1 / 19.2.6.2: preserveEscapeSet = ";/?:@&=+$,#" for decodeURI only.
  if name == "decodeURI" {
    return ch19_decode_uri(rt, args, ";/?:@&=+$,#")
  }
  if name == "decodeURIComponent" {
    return ch19_decode_uri(rt, args, "")
  }
  if name == "escape" {
    return ch19_escape(rt, args)
  }
  if name == "unescape" {
    return ch19_unescape(rt, args)
  }
  not_impl(rt, name)
}

///|
/// 19.1 Value Properties of the Global Object + 19.2 Function Properties.
/// (19.1.1 undefined / 19.1.2 Infinity / 19.1.3 NaN are immutable bindings in
/// the spec; this engine stores them as ordinary global values. globalThis is
/// created by the clause-9 global environment in builtins.mbt.)
fn init_ch19(rt : RT) -> Unit {
  set_global(rt, "undefined", VUndefined)
  set_global(rt, "NaN", VNum(nan()))
  set_global(rt, "Infinity", VNum(inf()))
  set_global(rt, "parseInt", VNative("parseInt"))
  set_global(rt, "parseFloat", VNative("parseFloat"))
  set_global(rt, "isNaN", VNative("isNaN"))
  set_global(rt, "isFinite", VNative("isFinite"))
  set_global(rt, "eval", VNative("eval"))
  set_global(rt, "decodeURI", VNative("decodeURI"))
  set_global(rt, "decodeURIComponent", VNative("decodeURIComponent"))
  set_global(rt, "encodeURI", VNative("encodeURI"))
  set_global(rt, "encodeURIComponent", VNative("encodeURIComponent"))
  set_global(rt, "escape", VNative("escape"))
  set_global(rt, "unescape", VNative("unescape"))
}
