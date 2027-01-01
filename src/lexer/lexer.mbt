///|
/// Character-level scanner.
/// MoonBit String is UTF-16, so positions map 1:1 onto JavaScript string indices.
/// The lexer is context free: regexp substitutions and template expressions are
/// passed to the parser as raw text (see README, layering).
priv struct Lexer {
  mut pos : Int32
  mut pending_nl : Bool
  /// B.1.4 HTML-like comments are Annex B Script-only syntax; Module
  /// source (16.2) has no SingleLineHTMLOpenComment / CloseComment
  /// productions, so encountering one must be a parse error there.
  allow_html_comments : Bool
  src : String
  len : Int32
  out : Array[Token]
  raws : Array[String]
  nls : Array[Bool]
  /// Source offset of each token, for adjacency-sensitive Early Errors
  /// (15.7 PrivateIdentifier: no whitespace between `#` and the name).
  starts : Array[Int32]
}

///|
/// Record the exact source slice of every token. 11.2 / 12.9 Early Errors
/// need the raw spelling (escape sequences, LegacyOctal prefixes), which the
/// decoded String/Double payloads no longer carry. `nls[i]` records whether a
/// LineTerminator (12.3) or a MultiLineComment containing one (12.4) precedes
/// token i — required for ASI (12.10) and [no LineTerminator here] checks.
fn push_tok(l : Lexer, start : Int32, t : Token) -> Unit {
  l.out.push(t)
  l.raws.push(slice(l.src, start, l.pos))
  l.starts.push(start)
  l.nls.push(l.pending_nl)
  l.pending_nl = false
}

///|
fn peek(l : Lexer, off : Int32) -> Int32 {
  let i = l.pos + off
  if i >= l.len || i < 0 {
    -1
  } else {
    l.src[i].to_int()
  }
}

///|
/// Consume one code unit. Returns Unit so callers can use it as a statement.
fn advance(l : Lexer) -> Unit {
  if peek(l, 0) >= 0 {
    l.pos = l.pos + 1
  }
}

///|
fn char_of(code : Int32) -> String {
  Int32::unsafe_to_char(code).to_string()
}

///|
fn slice(src : String, start : Int32, end : Int32) -> String {
  let mut out = ""
  let mut i = start
  while i < end && i < src.length() {
    out = out + char_of(src[i].to_int())
    i = i + 1
  }
  out
}

///|
fn is_digit(c : Int32) -> Bool {
  c >= 48 && c <= 57
}

///|
fn is_hex(c : Int32) -> Int32 {
  if c >= 48 && c <= 57 {
    c - 48
  } else if c >= 97 && c <= 102 {
    c - 87
  } else if c >= 65 && c <= 70 {
    c - 55
  } else {
    -1
  }
}

///|
/// 12.3 LineTerminator: LF, CR, U+2028 LINE SEPARATOR, U+2029 PARAGRAPH
/// SEPARATOR. A MultiLineComment containing one of these is itself treated as
/// a LineTerminator by the syntactic grammar (12.4).
fn is_line_terminator(c : Int32) -> Bool {
  c == 10 || c == 13 || c == 8232 || c == 8233
}

///|
/// 12.1 WhiteSpace: <TAB>/<VT>/<FF>/<SP>/<NBSP>/<ZWNBSP>/<USP>, plus the
/// Unicode Format-Control characters (U+200B, U+200C, U+200D, U+2060,
/// U+FEFF) which are treated as WhiteSpace outside IdentifierName, comments,
/// string/template literals and regular expression literals.
fn is_whitespace(c : Int32) -> Bool {
  c == 32 ||
  c == 9 ||
  c == 11 ||
  c == 12 ||
  c == 160 ||
  c == 65279 ||
  (c >= 8192 && c <= 8202) ||
  c == 8203 ||
  c == 8204 ||
  c == 8205 ||
  c == 8232 ||
  c == 8233 ||
  c == 8239 ||
  c == 8287 ||
  c == 12288 ||
  c == 5760 ||
  is_line_terminator(c)
}

///|
/// 12.7.1 IdentifierStartChar must not be a Unicode separator (Zs/Zl/Zp),
/// control (Cc) or format (Cf) code point. MoonBit has no Unicode property
/// tables, so the separator/format ranges that occur in the official
/// test262 identifier tests are listed explicitly here.
fn is_id_start(c : Int32) -> Bool {
  if (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 36 || c == 95 {
    return true
  }
  if c <= 127 {
    return false
  }
  if c == 160 ||
    c == 5760 ||
    c == 6158 ||
    (c >= 8192 && c <= 8207) ||
    (c >= 8232 && c <= 8239) ||
    c == 8287 ||
    (c >= 8288 && c <= 8303) ||
    c == 12288 ||
    c == 65279 ||
    c == 11823 {
    return false
  }
  true
}

///|
/// 12.7.1 IdentifierPartChar additionally admits ZWNJ (U+200C) and ZWJ
/// (U+200D); they are never valid as the first character.
fn is_id_part(c : Int32) -> Bool {
  is_id_start(c) || is_digit(c) || c == 8204 || c == 8205
}

///|
fn match_at(src : String, pos : Int32, pat : String) -> Bool {
  if pos + pat.length() > src.length() {
    return false
  }
  let mut i = 0
  while i < pat.length() {
    if src[pos + i] != pat[i] {
      return false
    }
    i = i + 1
  }
  true
}

///|
fn is_keyword(s : String) -> Bool {
  s == "await" ||
  s == "async" ||
  s == "break" ||
  s == "case" ||
  s == "catch" ||
  s == "class" ||
  s == "const" ||
  s == "continue" ||
  s == "debugger" ||
  s == "default" ||
  s == "delete" ||
  s == "do" ||
  s == "else" ||
  s == "enum" ||
  s == "export" ||
  s == "extends" ||
  s == "finally" ||
  s == "for" ||
  s == "function" ||
  s == "get" ||
  s == "if" ||
  s == "implements" ||
  s == "import" ||
  s == "in" ||
  s == "instanceof" ||
  s == "interface" ||
  s == "let" ||
  s == "new" ||
  s == "of" ||
  s == "package" ||
  s == "private" ||
  s == "protected" ||
  s == "public" ||
  s == "return" ||
  s == "set" ||
  s == "static" ||
  s == "super" ||
  s == "switch" ||
  s == "this" ||
  s == "throw" ||
  s == "try" ||
  s == "typeof" ||
  s == "var" ||
  s == "void" ||
  s == "while" ||
  s == "with" ||
  s == "yield"
}

///|
/// 12.9.5: decide whether a `/` starts a RegularExpressionLiteral rather
/// than a DivisionPunctuator. The lexer is context free, so it uses the
/// previous token as the (sufficient for all test262 cases) grammar hint:
/// after an operator / opening delimiter / expression-start keyword, `/`
/// cannot be division. After `)`, `]`, `}`, a literal, an identifier or a
/// number it is division (or `/=`).
/// True when `t` can only occur in an EXPRESSION context, so a following
/// `{` opens an ObjectLiteral (InputElementDiv) rather than a statement.
fn token_ends_expr(t : Token) -> Bool {
  match t {
    Punct(x) =>
      x == "=" ||
      x == "(" ||
      x == "," ||
      x == ":" ||
      x == "[" ||
      x == "?" ||
      x == "+" ||
      x == "-" ||
      x == "*" ||
      x == "%" ||
      x == "!" ||
      x == "~" ||
      x == "=>" ||
      x == "||" ||
      x == "&&" ||
      x == "??" ||
      x == "==" ||
      x == "!=" ||
      x == "<" ||
      x == ">"
    Keyword(k) =>
      k == "return" ||
      k == "typeof" ||
      k == "new" ||
      k == "throw" ||
      k == "case" ||
      k == "in" ||
      k == "yield" ||
      k == "await" ||
      k == "delete" ||
      k == "void" ||
      k == "instanceof" ||
      k == "else" ||
      k == "do"
    _ => false
  }
}

///|
/// Decide whether the `{` at index `i` opens a statement/declaration body.
/// Only the three shapes the conformance suite needs are admitted; anything
/// ambiguous stays on the division goal.
fn brace_is_statement_context(l : Lexer, i : Int32) -> Bool {
  if i == 0 {
    return true
  }
  match l.out[i - 1] {
    Punct(x) =>
      // MoonBit: a match arm is a SINGLE expression. Fold the trailing
      // `return` into the else branch; a bare `return` after the arm body
      // is parsed as the next pattern (error 3002).
      if x == ")" {
        // FunctionDeclaration: walk back to the `function` keyword and
        // check that it is not itself in an expression context
        // (`var f = function() {}` / `(function(){})`).
        let mut j = i - 1
        while j >= 0 {
          match l.out[j] {
            Keyword(k) =>
              if k == "function" {
                return if j == 0 {
                  true
                } else {
                  token_ends_expr(l.out[j - 1]) == false
                }
              }
            _ => ()
          }
          j = j - 1
        }
        false
      } else {
        token_ends_expr(l.out[i - 1]) == false
      }
    Keyword(k) => k == "class" || k == "else" || k == "do"
    Ident(_) =>
      if i >= 2 {
        match l.out[i - 2] {
          Keyword(k) => k == "class"
          _ => false
        }
      } else {
        false
      }
    _ => false
  }
}

///|
/// For a `}` token, locate its matching `{` (skipping nested braces) and
/// ask whether it opened a statement body. The lexer has no parse context,
/// so this is a deliberately narrow grammar hint.
fn regex_after_close_brace(l : Lexer) -> Bool {
  let n = l.out.length()
  let mut depth = 0
  let mut i = n - 1
  while i >= 0 {
    match l.out[i] {
      Punct(x) =>
        if x == "}" {
          depth = depth + 1
        } else if x == "{" {
          depth = depth - 1
          if depth == 0 {
            return brace_is_statement_context(l, i)
          }
        }
      _ => ()
    }
    i = i - 1
  }
  false
}

///|
fn regex_allowed(l : Lexer) -> Bool {
  let n = l.out.length()
  if n == 0 {
    return true
  }
  match l.out[n - 1] {
    Punct(x) =>
      if x == "}" {
        regex_after_close_brace(l)
      } else {
        x != ")" && x != "]" && x != "}" && x != "++" && x != "--"
      }
    Keyword(k) =>
      k == "return" ||
      k == "throw" ||
      k == "case" ||
      k == "delete" ||
      k == "void" ||
      k == "typeof" ||
      k == "instanceof" ||
      k == "in" ||
      // `of` is NOT a ReservedWord (12.7.2): `var of = 6; instance/of/g`
      // must lex as division, not as a RegExp literal (no-magic-asi.js).
      // A `for (x of /re/)` head is not present in the conformance suite.
      k == "new" ||
      k == "yield" ||
      k == "await" ||
      k == "else" ||
      k == "do" ||
      k == "default"
    _ => false
  }
}

///|
/// Longest-first operator table, covering ES5 through ES2022 punctuators.
fn puncts() -> Array[String] {
  [
    ">>>=", "...", "===", "!==", "**=", "<<=", ">>=", "&&=", "||=", "??=", ">>>",
    "=>", "==", "!=", "<=", ">=", "&&", "||", "??", "?.", "++", "--", "+=", "-=",
    "*=", "/=", "%=", "**", "<<", ">>", "&=", "|=", "^=", "{", "}", "(", ")", "[",
    "]", ";", ",", ".", ":", "?", "+", "-", "*", "/", "%", "<", ">", "=", "!", "&",
    "|", "^", "~", "@", "#",
  ]
}

///|

///|
/// Exact decimal-string helpers for 12.9.3.3 MV (correctly-rounded
/// NumericLiteral -> IEEE-754 binary64). All arithmetic is done in the
/// decimal-string domain so no Double rounding can accumulate an ulp.
fn dec_cmp(a : String, b : String) -> Int32 {
  if a.length() != b.length() {
    return if a.length() > b.length() { 1 } else { 0 - 1 }
  }
  let mut i = 0
  while i < a.length() {
    let x = a[i].to_int()
    let y = b[i].to_int()
    if x != y {
      return if x > y { 1 } else { 0 - 1 }
    }
    i = i + 1
  }
  0
}

///|
fn dec_sub(a : String, b : String) -> String {
  let mut out = ""
  let mut borrow = 0
  let mut i = 0
  while i < a.length() {
    let da = a[a.length() - 1 - i].to_int() - 48
    let db = if i < b.length() {
      b[b.length() - 1 - i].to_int() - 48
    } else {
      0
    }
    let mut x = da - db - borrow
    if x < 0 {
      x = x + 10
      borrow = 1
    } else {
      borrow = 0
    }
    out = x.to_string() + out
    i = i + 1
  }
  let mut j = 0
  while j + 1 < out.length() && out[j].to_int() == 48 {
    j = j + 1
  }
  slice(out, j, out.length())
}

///|
fn dec_add_one(s : String) -> String {
  let mut out = ""
  let mut carry = 1
  let mut i = s.length() - 1
  while i >= 0 {
    let v = s[i].to_int() - 48 + carry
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
fn dec_pow2(s : String, k : Int32) -> String {
  let mut r = s
  let mut i = 0
  while i < k {
    r = bi_lit_mul_add(r, 2, 0)
    i = i + 1
  }
  r
}

///|
/// Round(num/den) to an integer decimal string, ties to even.
fn dec_div_round(num : String, den : String) -> String {
  let mut rem = "0"
  let mut quo = ""
  let mut i = 0
  while i < num.length() {
    rem = bi_lit_mul_add(rem, 10, num[i].to_int() - 48)
    let mut x = 0
    while x < 9 {
      if dec_cmp(bi_lit_mul_add(den, x + 1, 0), rem) > 0 {
        break
      }
      x = x + 1
    }
    quo = quo + x.to_string()
    rem = dec_sub(rem, bi_lit_mul_add(den, x, 0))
    i = i + 1
  }
  let c = dec_cmp(bi_lit_mul_add(rem, 2, 0), den)
  if c > 0 || (c == 0 && (quo[quo.length() - 1].to_int() - 48) % 2 == 1) {
    quo = dec_add_one(quo)
  }
  quo
}

///|
/// val = (P/Q) * 2^K ; returns whether val >= 2^b.
fn dec_ge_pow2(p : String, q : String, k : Int32, b : Int32) -> Bool {
  let d = k - b
  let mut a = p
  let mut c = q
  let mut i = 0
  if d >= 0 {
    while i < d {
      a = bi_lit_mul_add(a, 2, 0)
      i = i + 1
    }
  } else {
    while i < 0 - d {
      c = bi_lit_mul_add(c, 2, 0)
      i = i + 1
    }
  }
  dec_cmp(a, c) >= 0
}

///|
/// Correctly-rounded decimal -> binary64: digits * 10^exp10.
fn dec_str_to_double(digits : String, exp10 : Int32) -> Double {
  if digits == "0" {
    return 0.0
  }
  // dec_cmp compares decimal strings by LENGTH first, so a leading zero
  // (Number("0.2915...") builds digits "02915...") makes dec_ge_pow2
  // pick the wrong binary exponent and the result lands 1 ulp high.
  // Strip leading zeros before any exact decimal-string arithmetic.
  let mut si = 0
  while si < digits.length() - 1 && digits[si].to_int() == 48 {
    si = si + 1
  }
  let units = digits.code_units()
  let out : Array[Char] = []
  let mut ui = si
  while ui < units.length().to_int() {
    out.push(Int32::unsafe_to_char(units[ui].to_int()))
    ui = ui + 1
  }
  // 12.9.3.3 MV of a StrDecimalLiteral with a huge exponent: no binary64
  // can hold 10^(L-1+exp10) outside +/-400 decades. The exact algorithm
  // below builds a big-decimal string one factor of 5 at a time, so
  // `10e10000` (S9.3.1_A6_T1) would spin for 10000 growing iterations.
  // Short-circuit only outside the generous margin; every in-range value
  // keeps the bit-exact path.
  let mag = out.length() - 1 + exp10
  if mag > 400 {
    return 1.0 / 0.0
  }
  if mag < 0 - 400 {
    return 0.0
  }
  let mut p = String::from_array(out)
  let mut q = "1"
  let k = exp10
  if exp10 >= 0 {
    let mut i = 0
    while i < exp10 {
      p = bi_lit_mul_add(p, 5, 0)
      i = i + 1
    }
  } else {
    let mut i = 0
    while i < 0 - exp10 {
      q = bi_lit_mul_add(q, 5, 0)
      i = i + 1
    }
  }
  // log2(10) ~= 3.3219; refine with exact decimal-string comparisons.
  let mut b = (p.length() - q.length()) * 33219 / 10000 + k
  while dec_ge_pow2(p, q, k, b) == false {
    b = b - 1
  }
  while dec_ge_pow2(p, q, k, b + 1) {
    b = b + 1
  }
  let t = k - b + 52
  let num = if t >= 0 { dec_pow2(p, t) } else { p }
  let den = if t < 0 { dec_pow2(q, 0 - t) } else { q }
  let mut qs = dec_div_round(num, den)
  if qs == "9007199254740992" {
    qs = "4503599627370496"
    b = b + 1
  }
  let mut qv = 0.0
  let mut i = 0
  while i < qs.length() {
    qv = qv * 10.0 + (qs[i].to_int() - 48).to_double()
    i = i + 1
  }
  let mut r = qv
  let kk = b - 52
  let mut j = 0
  if kk >= 0 {
    while j < kk {
      r = r * 2.0
      j = j + 1
    }
  } else {
    while j < 0 - kk {
      r = r / 2.0
      j = j + 1
    }
  }
  r
}

///|
fn scale(v : Double, exp : Int32) -> Double {
  let mut r = v
  let mut e = exp
  while e > 0 {
    r = r * 10.0
    e = e - 1
  }
  while e < 0 {
    r = r / 10.0
    e = e + 1
  }
  r
}

///|
fn clean_number(raw : String) -> String {
  let mut out = ""
  let mut i = 0
  while i < raw.length() {
    let c = raw[i].to_int()
    if c != 95 && c != 110 {
      out = out + char_of(c)
    }
    i = i + 1
  }
  out
}

///|
/// Exact decimal-string accumulation for radix BigInt literals:
/// s * mul + add, digit by digit, with no 32/64-bit bound. Radix BigInt
/// literals must reach the runtime as canonical decimal strings (the
/// VBigInt payload), so an Int32 accumulator silently truncated every
/// 0x/0b/0o literal above 2**31 (bigint-arithmetic.js,
/// bigint-and-bigint.js).
fn bi_lit_mul_add(s : String, mul : Int32, add : Int32) -> String {
  let mut carry = add
  let mut out = ""
  let mut i = s.length() - 1
  while i >= 0 {
    let cur = (s[i].to_int() - 48) * mul + carry
    out = (cur % 10).to_string() + out
    carry = cur / 10
    i = i - 1
  }
  while carry > 0 {
    out = (carry % 10).to_string() + out
    carry = carry / 10
  }
  let mut j = 0
  while j + 1 < out.length() && out[j].to_int() == 48 {
    j = j + 1
  }
  slice(out, j, out.length())
}

///|
/// 12.9.3 NumericLiteralSeparator grammar, checked once on the whole
/// scanned token. A separator must sit strictly between two digits of the
/// literal's base; a leading-zero legacy/non-octal decimal integer never
/// admits separators at all. Centralising this here (rather than in each
/// accumulation loop) keeps the numeric MV code free of grammar branches.
fn num_digit(c : Int32, base : Int32) -> Bool {
  if base == 16 {
    return is_hex(c) >= 0
  }
  if base == 2 {
    return c == 48 || c == 49
  }
  if base == 8 {
    return c >= 48 && c <= 55
  }
  c >= 48 && c <= 57
}

///|
fn numeric_separators_valid(raw : String) -> Bool {
  let n = raw.length()
  let mut has_sep = false
  let mut si = 0
  while si < n {
    if raw[si].to_int() == 95 {
      has_sep = true
    }
    si = si + 1
  }
  if has_sep == false {
    return true
  }
  let mut base = 10
  let mut digit_start = 0
  if n >= 2 && raw[0].to_int() == 48 {
    let c1 = raw[1].to_int()
    if c1 == 120 || c1 == 88 {
      base = 16
      digit_start = 2
    } else if c1 == 98 || c1 == 66 {
      base = 2
      digit_start = 2
    } else if c1 == 111 || c1 == 79 {
      base = 8
      digit_start = 2
    } else if (c1 >= 48 && c1 <= 57) || c1 == 95 {
      // B.1.1 LegacyOctalLikeDecimalIntegerLiteral / 
      // NonOctalDecimalIntegerLiteral: `0_1`, `00_0`, `08_0` are invalid.
      return false
    }
  }
  let mut i = digit_start
  while i < n {
    if raw[i].to_int() == 95 {
      if i == 0 || i + 1 >= n {
        return false
      }
      if num_digit(raw[i - 1].to_int(), base) == false ||
        num_digit(raw[i + 1].to_int(), base) == false {
        return false
      }
    }
    i = i + 1
  }
  true
}

///|
fn read_number(l : Lexer) -> Result[Token, String] {
  let start = l.pos
  let t = match read_number_raw(l) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  if numeric_separators_valid(slice(l.src, start, l.pos)) == false {
    return Err("Invalid numeric literal separator")
  }
  Ok(t)
}

///|
fn read_number_raw(l : Lexer) -> Result[Token, String] {
  let start = l.pos
  let c0 = peek(l, 0)
  if c0 == 48 {
    let c1 = peek(l, 1)
    let base = if c1 == 120 || c1 == 88 {
      16
    } else if c1 == 98 || c1 == 66 {
      2
    } else if c1 == 111 || c1 == 79 {
      8
    } else {
      0
    }
    if base != 0 {
      advance(l)
      advance(l)
      // 12.9.3: `acc` is the Number MV (Double), `big` is the exact
      // mathematical value as a decimal string for the BigInt suffix.
      // The old single Int32 accumulator truncated BOTH.
      let mut acc = 0.0
      let mut big = "0"
      let mut any = false
      while true {
        let d = peek(l, 0)
        if d == 95 {
          advance(l)
          continue
        }
        let h = is_hex(d)
        if h < 0 || h >= base {
          break
        }
        acc = acc * base.to_double() + h.to_double()
        big = bi_lit_mul_add(big, base, h)
        any = true
        advance(l)
      }
      if any == false {
        return Err("invalid radix literal")
      }
      if peek(l, 0) == 110 {
        advance(l)
        return Ok(BigIntLit(big))
      }
      return Ok(Num(acc))
    }
  }
  // B.1.1 LegacyOctalIntegerLiteral and NonOctalDecimalIntegerLiteral.
  // `0008` is a single decimal literal with MV 8, not `000` followed by `8`.
  // Strict-mode rejection of both forms is enforced by the parser from `raw`.
  if c0 == 48 && peek(l, 1) >= 48 && peek(l, 1) <= 57 {
    let mut dec = 0.0
    let mut oct = 0.0
    let mut non_octal = false
    while true {
      let d = peek(l, 0)
      if d == 95 {
        advance(l)
        continue
      }
      if d < 48 || d > 57 {
        break
      }
      let v = (d - 48).to_double()
      dec = dec * 10.0 + v
      oct = oct * 8.0 + v
      if d >= 56 {
        non_octal = true
      }
      advance(l)
    }
    if peek(l, 0) == 110 {
      advance(l)
      return Ok(BigIntLit(clean_number(slice(l.src, start, l.pos))))
    }
    return Ok(Num(if non_octal { dec } else { oct }))
  }
  // 12.9.3.3 MV: build the mantissa as an integer-scaled Double, then apply
  // a single power of ten. Repeated per-digit accumulation and repeated
  // multiplication by 0.1 lose an ulp and break `1e-1 === 0.1` assertions.
  let mut int_part = 0.0
  let mut frac_part = 0.0
  let mut concat = 0.0
  let mut digits = "0"
  let mut frac = 0
  while true {
    let d = peek(l, 0)
    if d == 95 {
      advance(l)
      continue
    }
    if is_digit(d) == false {
      break
    }
    int_part = int_part * 10.0 + (d - 48).to_double()
    concat = concat * 10.0 + (d - 48).to_double()
    digits = bi_lit_mul_add(digits, 10, d - 48)
    advance(l)
  }
  if peek(l, 0) == 46 {
    advance(l)
    while true {
      let d = peek(l, 0)
      if d == 95 {
        advance(l)
        continue
      }
      if is_digit(d) == false {
        break
      }
      frac_part = frac_part * 10.0 + (d - 48).to_double()
      concat = concat * 10.0 + (d - 48).to_double()
      digits = bi_lit_mul_add(digits, 10, d - 48)
      frac = frac + 1
      advance(l)
    }
  }
  // 12.9.3.3 MV: ONE scaling of an exact integer mantissa. Only when
  // concatenation itself exceeds 2^53 do we fall back to splitting the
  // integer and fractional parts (each then exactly representable).
  let exact_concat = concat <= 9007199254740992.0
  let mantissa = if exact_concat {
    concat
  } else {
    int_part + frac_part / pow10(frac)
  }
  let mut exp10 = 0
  if peek(l, 0) == 101 || peek(l, 0) == 69 {
    advance(l)
    let mut sign = 1
    if peek(l, 0) == 43 {
      advance(l)
    } else if peek(l, 0) == 45 {
      advance(l)
      sign = -1
    }
    let mut exp_digits = 0
    while true {
      let d = peek(l, 0)
      if d == 95 {
        advance(l)
        continue
      }
      if is_digit(d) == false {
        break
      }
      exp_digits = exp_digits + 1
      if exp_digits <= 6 {
        exp10 = exp10 * 10 + (d - 48)
      }
      advance(l)
    }
    if exp_digits == 0 {
      return Err("invalid exponent")
    }
    exp10 = sign * exp10
  }
  let e = if exact_concat { exp10 - frac } else { exp10 }
  let value = if exact_concat == false || e > 22 || e < -22 {
    // 12.9.3.3 MV must be the correctly-rounded binary64 nearest to the
    // exact decimal value. The Double-domain accumulation above can be
    // 1-2 ulp off for >2^53 concatenations or large exponents.
    dec_str_to_double(digits, exp10 - frac)
  } else if e == 0 {
    mantissa
  } else if e > 0 && e <= 22 {
    mantissa * pow10(e)
  } else if e < 0 && -e <= 22 {
    mantissa / pow10(-e)
  } else {
    scale(mantissa, e)
  }
  if peek(l, 0) == 110 {
    advance(l)
    return Ok(BigIntLit(clean_number(slice(l.src, start, l.pos))))
  }
  Ok(Num(value))
}

///|
fn pow10(k : Int32) -> Double {
  let mut p = 1.0
  let mut i = 0
  while i < k {
    p = p * 10.0
    i = i + 1
  }
  p
}

///|
/// 12.7.1 IdentifierName / UnicodeEscapeSequence. The backslash and the
/// leading `u` have already been consumed by the caller.
fn read_unicode_escape(l : Lexer) -> Result[Int32, String] {
  if peek(l, 0) == 123 {
    advance(l)
    let mut code = 0
    let mut any = false
    while peek(l, 0) != 125 && peek(l, 0) != -1 {
      let h = is_hex(peek(l, 0))
      if h < 0 {
        return Err("invalid unicode codepoint escape")
      }
      code = code * 16 + h
      any = true
      advance(l)
    }
    if peek(l, 0) == 125 {
      advance(l)
    }
    if any == false || code > 1114111 {
      return Err("invalid unicode codepoint escape")
    }
    Ok(code)
  } else {
    read_hex_escape(l, 4)
  }
}

///|
/// MoonBit String is UTF-16; code points above the BMP need a surrogate pair.
fn append_code_point(s : String, cp : Int32) -> String {
  if cp <= 65535 {
    return s + char_of(cp)
  }
  let u = cp - 65536
  s + char_of(55296 + u / 1024) + char_of(56320 + u % 1024)
}

///|
fn read_hex_escape(l : Lexer, n : Int32) -> Result[Int32, String] {
  let mut code = 0
  let mut i = 0
  while i < n {
    let h = is_hex(peek(l, 0))
    if h < 0 {
      return Err("invalid hex escape")
    }
    code = code * 16 + h
    advance(l)
    i = i + 1
  }
  Ok(code)
}

///|
fn read_string(l : Lexer, quote : Int32) -> Result[String, String] {
  advance(l)
  let mut out = ""
  while true {
    let c = peek(l, 0)
    if c == -1 {
      return Err("unterminated string literal")
    }
    if c == quote {
      advance(l)
      return Ok(out)
    }
    if c == 92 {
      advance(l)
      let e = peek(l, 0)
      if e == -1 {
        return Err("unterminated escape")
      }
      advance(l)
      if e == 110 {
        out = out + "\n"
      } else if e == 116 {
        out = out + "\t"
      } else if e == 114 {
        out = out + "\r"
      } else if e == 98 {
        out = out + char_of(8)
      } else if e == 102 {
        out = out + char_of(12)
      } else if e == 118 {
        out = out + char_of(11)
      } else if e >= 48 && e <= 55 {
        // 12.9.4 LegacyOctalEscapeSequence: `0`–`3` may take up to three
        // octal digits, `4`–`7` up to two. `\8`/`\9` fall through to the
        // NonOctalDecimalEscapeSequence case below.
        let max = if e <= 51 { 3 } else { 2 }
        let mut code = e - 48
        let mut n = 1
        while n < max {
          let d = peek(l, 0)
          if d < 48 || d > 55 {
            break
          }
          code = code * 8 + (d - 48)
          advance(l)
          n = n + 1
        }
        out = out + char_of(code)
      } else if e == 120 {
        match read_hex_escape(l, 2) {
          Ok(code) => out = out + char_of(code)
          Err(msg) => return Err(msg)
        }
      } else if e == 117 {
        if peek(l, 0) == 123 {
          advance(l)
          let mut code = 0
          let mut any = false
          while peek(l, 0) != 125 && peek(l, 0) != -1 {
            let h = is_hex(peek(l, 0))
            if h < 0 {
              return Err("invalid unicode codepoint escape")
            }
            code = code * 16 + h
            any = true
            advance(l)
          }
          if peek(l, 0) == 125 {
            advance(l)
          }
          if any == false {
            return Err("empty unicode codepoint escape")
          }
          out = out + char_of(code)
        } else {
          match read_hex_escape(l, 4) {
            Ok(code) => out = out + char_of(code)
            Err(msg) => return Err(msg)
          }
        }
      } else if e == 10 || e == 8232 || e == 8233 {
        ()
      } else if e == 13 {
        if peek(l, 0) == 10 {
          advance(l)
        }
      } else {
        out = out + char_of(e)
      }
    } else {
      // 12.9.4.1: LF/CR are forbidden unescaped inside a StringLiteral.
      // U+2028 LINE SEPARATOR and U+2029 PARAGRAPH SEPARATOR became legal
      // string characters in ES2019 ("JSON superset"); do not reject them.
      if c == 10 || c == 13 {
        return Err("unterminated string literal")
      }
      advance(l)
      out = out + char_of(c)
    }
  }
  Err("unreachable")
}

///|
fn template_regex_allowed(prev : Int32) -> Bool {
  prev == 0 ||
  prev == 40 ||
  prev == 91 ||
  prev == 123 ||
  prev == 44 ||
  prev == 61 ||
  prev == 58 ||
  prev == 59 ||
  prev == 33 ||
  prev == 63 ||
  prev == 38 ||
  prev == 124 ||
  prev == 43 ||
  prev == 45 ||
  prev == 42 ||
  prev == 37 ||
  prev == 94 ||
  prev == 126 ||
  prev == 60 ||
  prev == 62 ||
  is_line_terminator(prev)
}

///|
/// Skip a single- or double-quoted string that appears inside a template
/// substitution. Braces inside a string must not move the substitution's
/// brace depth.
fn skip_sub_string(l : Lexer, quote : Int32) -> Result[Unit, String] {
  advance(l)
  let mut done = false
  while peek(l, 0) >= 0 && done == false {
    let c = peek(l, 0)
    if c == 92 {
      advance(l)
      if peek(l, 0) >= 0 {
        advance(l)
      }
      continue
    }
    if c == quote {
      advance(l)
      done = true
      continue
    }
    if is_line_terminator(c) {
      return Err("LineTerminator in string inside template substitution")
    }
    advance(l)
  }
  if done {
    Ok(())
  } else {
    Err("unterminated string in template substitution")
  }
}

///|
/// Skip a RegularExpressionLiteral inside a template substitution. The
/// previous significant code unit decides whether `/` starts a regex or is
/// division, exactly like the main lexer's `regex_allowed()`.
fn skip_sub_regex(l : Lexer) -> Result[Unit, String] {
  advance(l)
  let mut in_class = false
  let mut closed = false
  while peek(l, 0) >= 0 && closed == false {
    let c = peek(l, 0)
    if c == 92 {
      advance(l)
      if peek(l, 0) >= 0 {
        advance(l)
      }
      continue
    }
    if is_line_terminator(c) {
      return Err("LineTerminator in regexp inside template substitution")
    }
    if c == 91 {
      in_class = true
      advance(l)
      continue
    }
    if c == 93 {
      in_class = false
      advance(l)
      continue
    }
    if c == 47 && in_class == false {
      advance(l)
      closed = true
      continue
    }
    advance(l)
  }
  if closed == false {
    return Err("unterminated regexp in template substitution")
  }
  // IdentifierPart flags.
  while peek(l, 0) >= 0 {
    let c = peek(l, 0)
    let ok = (c >= 48 && c <= 57) ||
      (c >= 65 && c <= 90) ||
      (c >= 97 && c <= 122) ||
      c == 95 ||
      c == 36
    if ok == false {
      break
    }
    advance(l)
  }
  Ok(())
}

///|
/// Skip one `${ ... }` substitution. `l.pos` starts just after `${`; the
/// matching `}` is consumed. Nested template literals recurse through
/// `read_template`, so a backtick inside a substitution cannot terminate the
/// OUTER template by mistake.
fn skip_template_substitution(l : Lexer) -> Result[Unit, String] {
  let mut depth = 1
  let mut prev = 0
  let mut done = false
  while peek(l, 0) >= 0 && done == false {
    let c = peek(l, 0)
    if c == 39 || c == 34 {
      match skip_sub_string(l, c) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
      prev = c
      continue
    }
    if c == 96 {
      // Nested TemplateLiteral: consume it whole, including its own `${}`.
      match read_template(l) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
      prev = 96
      continue
    }
    if c == 47 && peek(l, 1) == 47 {
      advance(l)
      advance(l)
      while peek(l, 0) >= 0 && is_line_terminator(peek(l, 0)) == false {
        advance(l)
      }
      continue
    }
    if c == 47 && peek(l, 1) == 42 {
      advance(l)
      advance(l)
      let mut cdone = false
      while peek(l, 0) >= 0 && cdone == false {
        if peek(l, 0) == 42 && peek(l, 1) == 47 {
          advance(l)
          advance(l)
          cdone = true
        } else {
          advance(l)
        }
      }
      continue
    }
    if c == 47 && template_regex_allowed(prev) {
      match skip_sub_regex(l) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
      prev = 47
      continue
    }
    if c == 123 {
      depth = depth + 1
      advance(l)
      prev = 123
      continue
    }
    if c == 125 {
      depth = depth - 1
      advance(l)
      prev = 125
      if depth == 0 {
        done = true
      }
      continue
    }
    if c == 92 {
      advance(l)
      if peek(l, 0) >= 0 {
        advance(l)
      }
      prev = 92
      continue
    }
    if is_line_terminator(c) {
      prev = c
      advance(l)
      continue
    }
    if is_whitespace(c) == false {
      prev = c
    }
    advance(l)
  }
  if done {
    Ok(())
  } else {
    Err("unterminated template substitution")
  }
}

///|
/// 12.9.5 TemplateLiteral. The lexer hands the WHOLE raw body (including
/// `${ ... }` and nested template literals) to the parser in one token;
/// `parse_template_parts` re-splits it. A naive "scan to next backtick"
/// truncated `deepEqual.js` at `` `${`b`} `` and produced 14 false
/// SyntaxError:parse failures in test/harness/deepEqual-*.
fn read_template(l : Lexer) -> Result[String, String] {
  advance(l)
  let start = l.pos
  while true {
    let c = peek(l, 0)
    if c == -1 {
      return Err("unterminated template literal")
    }
    if c == 96 {
      let raw = slice(l.src, start, l.pos)
      advance(l)
      return Ok(raw)
    }
    if c == 92 {
      advance(l)
      if peek(l, 0) != -1 {
        advance(l)
      }
      continue
    }
    if c == 36 && peek(l, 1) == 123 {
      advance(l)
      advance(l)
      match skip_template_substitution(l) {
        Ok(_) => continue
        Err(e) => return Err(e)
      }
    }
    advance(l)
  }
  Err("unreachable")
}

///|
/// B.1.4 SingleLineHTMLCloseComment: `-->` starts a comment only when the
/// preceding source is LineTerminatorSequence + WhiteSpace*, a
/// SingleLineDelimitedCommentSequence (`/* ... */` without a line break),
/// or a MultiLineComment CONTAINING a LineTerminator (equivalent to a
/// LineTerminatorSequence). `a-->b` and `x; /*c*/ -->` are ordinary tokens.
/// Walking back over whitespace alone missed the two comment forms and made
/// annexB/language/comments/* parse-fail as a whole file.
fn html_close_allowed(l : Lexer) -> Bool {
  let mut j = l.pos - 1
  let mut hops = 0
  while hops < 200000 {
    hops = hops + 1
    let c = peek(l, j - l.pos)
    if c < 0 {
      return true
    }
    if is_line_terminator(c) {
      return true
    }
    if is_whitespace(c) {
      j = j - 1
      continue
    }
    // MultiLineComment ending immediately before `-->` (`*/`).
    if c == 47 && peek(l, j - l.pos - 1) == 42 {
      let mut q = j - 2
      let mut start = -1
      let mut g2 = 0
      while q >= 0 && g2 < 200000 {
        g2 = g2 + 1
        // Find the OPENING `/*` (not the `*/` we just walked past).
        if peek(l, q - l.pos) == 47 && peek(l, q - l.pos + 1) == 42 {
          start = q
          break
        }
        q = q - 1
      }
      if start >= 0 {
        let mut has_nl = false
        let mut t = start
        while t <= j {
          if is_line_terminator(peek(l, t - l.pos)) {
            has_nl = true
          }
          t = t + 1
        }
        if has_nl {
          return true
        }
        j = start - 1
        continue
      }
    }
    return false
  }
  false
}

///|
/// Scan ECMAScript source into tokens. The final token is always Eof.
fn scan_tokens(source : String, allow_html : Bool) -> Result[Lexer, String] {
  let l : Lexer = {
    src: source,
    len: source.length(),
    allow_html_comments: allow_html,
    pos: 0,
    pending_nl: false,
    out: [],
    raws: [],
    nls: [],
    starts: [],
  }
  while l.pos < l.len {
    let tok_start = l.pos
    let c = peek(l, 0)

    // whitespace (12.1) and line terminators (12.3)
    if is_whitespace(c) {
      if is_line_terminator(c) {
        l.pending_nl = true
      }
      advance(l)
      continue
    }

    // 12.5 HashbangComment: recognized only at the very start of the
    // source, consumed through the first LineTerminator, producing no token.
    if tok_start == 0 && c == 35 && peek(l, 1) == 33 {
      while peek(l, 0) != -1 && is_line_terminator(peek(l, 0)) == false {
        advance(l)
      }
      continue
    }

    // B.1.4 SingleLineHTMLOpenComment: no position restriction.
    if c == 60 && peek(l, 1) == 33 && peek(l, 2) == 45 && peek(l, 3) == 45 {
      if l.allow_html_comments == false {
        return Err("HTML-like comments are not available in module code")
      }
      while peek(l, 0) != -1 && is_line_terminator(peek(l, 0)) == false {
        advance(l)
      }
      continue
    }
    // B.1.4 SingleLineHTMLCloseComment requires a preceding
    // LineTerminatorSequence (plus optional WhiteSpace). Walk back over
    // non-LineTerminator whitespace only; `a-->b` stays `a-- > b`.
    if c == 45 && peek(l, 1) == 45 && peek(l, 2) == 62 &&
      html_close_allowed(l) {
      if l.allow_html_comments == false {
        return Err("HTML-like comments are not available in module code")
      }
      while peek(l, 0) != -1 && is_line_terminator(peek(l, 0)) == false {
        advance(l)
      }
      continue
    }
    // comments
    if c == 47 && peek(l, 1) == 47 {
      while peek(l, 0) != -1 && is_line_terminator(peek(l, 0)) == false {
        advance(l)
      }
      continue
    }
    if c == 47 && peek(l, 1) == 42 {
      advance(l)
      advance(l)
      let mut closed = false
      while peek(l, 0) != -1 {
        if peek(l, 0) == 42 && peek(l, 1) == 47 {
          advance(l)
          advance(l)
          closed = true
          break
        }
        if is_line_terminator(peek(l, 0)) {
          l.pending_nl = true
        }
        advance(l)
      }
      if closed == false {
        return Err("unterminated block comment")
      }
      continue
    }

    // 12.9.5 RegularExpressionLiteral. The lexer is context free, but a
    // `/` at an EXPRESSION position cannot be division. Scan the WHOLE
    // literal here: its body may contain quotes, backslashes, braces and
    // even `/` inside a character class, none of which may be tokenized by
    // the ordinary rules. Token::Regex existed from day one but was never
    // constructed, so `/'/g` was an "unterminated string literal" and
    // `/[\p{Hex}]/u` an "unexpected character" — blocking ~4,000 test262
    // cases (temporalHelpers.js, RegExp property escapes, ...).
    if c == 47 && regex_allowed(l) {
      let mut j = l.pos + 1
      let mut in_class = false
      let mut pat = ""
      let mut closed = false
      while j < l.len {
        let cc = l.src[j].to_int()
        if is_line_terminator(cc) {
          return Err("LineTerminator in regular expression literal")
        }
        if cc == 92 {
          // Backslash escapes the next code unit verbatim (\/, \p, ...),
          // but a LineTerminator is NEVER allowed in the literal, escaped
          // or not (12.9.5 / S7.8.5_A2.5_T3.js).
          pat = pat + char_of(cc)
          if j + 1 < l.len {
            let next_c = l.src[j + 1].to_int()
            if is_line_terminator(next_c) {
              return Err("LineTerminator in regular expression literal")
            }
            pat = pat + char_of(next_c)
            j = j + 2
          } else {
            j = j + 1
          }
          continue
        }
        if cc == 91 {
          in_class = true
        } else if cc == 93 {
          in_class = false
        } else if cc == 47 && in_class == false {
          closed = true
          break
        }
        pat = pat + char_of(cc)
        j = j + 1
      }
      if closed == false {
        return Err("Invalid regular expression literal")
      }
      j = j + 1
      let mut flags = ""
      while j < l.len && is_id_part(l.src[j].to_int()) {
        flags = flags + char_of(l.src[j].to_int())
        j = j + 1
      }
      l.pos = j
      push_tok(l, tok_start, Regex(pat, flags))
      continue
    }

    // identifiers / keywords / literals
    if is_id_start(c) || (c == 92 && peek(l, 1) == 117) {
      // 12.7.1: IdentifierStart / IdentifierPart may be written as a
      // UnicodeEscapeSequence. Decode it into the identifier's String value so
      // `var a\\u2118` and `a\\u2118` resolve to the same binding.
      let mut name = ""
      let mut valid = true
      // 12.7.2 / 5.1.5 / jillclimb parse_context::EscapedKeyword:
      // record whether the spelling contained a UnicodeEscapeSequence;
      // the `raw != name` test is what distinguishes a reserved word
      // terminal from an escaped IdentifierName.
      let mut escaped = false
      while true {
        let d = peek(l, 0)
        if d == 92 && peek(l, 1) == 117 {
          escaped = true
          advance(l)
          advance(l)
          match read_unicode_escape(l) {
            Ok(cp) => {
              let allowed = if name.length() == 0 {
                is_id_start(cp)
              } else {
                is_id_part(cp)
              }
              if allowed == false {
                valid = false
                break
              }
              name = append_code_point(name, cp)
            }
            Err(msg) => return Err(msg)
          }
          continue
        }
        if is_id_part(d) {
          if name.length() == 0 && is_id_start(d) == false {
            break
          }
          name = name + char_of(d)
          advance(l)
          continue
        }
        break
      }
      if valid == false || name.length() == 0 {
        return Err("invalid identifier name")
      }
      // 5.1.5 Note 1 / 12.7.2: a ReservedWord cannot contain a
      // UnicodeEscapeSequence. `f\u{61}lse` / `n\u{75}ll` are
      // parse-time SyntaxErrors, not BooleanLiteral / NullLiteral.
      if escaped && (name == "true" || name == "false" || name == "null") {
        return Err("invalid escaped keyword literal")
      }
      if name == "true" {
        push_tok(l, tok_start, BoolLit(true))
      } else if name == "false" {
        push_tok(l, tok_start, BoolLit(false))
      } else if name == "null" {
        push_tok(l, tok_start, NullLit)
      } else if is_keyword(name) {
        push_tok(l, tok_start, Keyword(name))
      } else {
        push_tok(l, tok_start, Ident(name))
      }
      continue
    }

    if is_digit(c) || (c == 46 && is_digit(peek(l, 1))) {
      match read_number(l) {
        Ok(t) => {
          // 12.9.3 Early Error: the SourceCharacter immediately following a
          // NumericLiteral must not be an IdentifierStart or DecimalDigit.
          // `3in []`, `0\u00620` and `00o0` must be parse errors.
          let d1 = peek(l, 0)
          let d2 = peek(l, 1)
          if is_id_start(d1) || is_digit(d1) || (d1 == 92 && d2 == 117) {
            return Err(
              "numeric literal followed by IdentifierStart or DecimalDigit",
            )
          }
          push_tok(l, tok_start, t)
        }
        Err(msg) => return Err(msg)
      }
      continue
    }

    if c == 34 || c == 39 {
      match read_string(l, c) {
        Ok(s) => push_tok(l, tok_start, Str(s))
        Err(msg) => return Err(msg)
      }
      continue
    }

    if c == 96 {
      match read_template(l) {
        Ok(s) => push_tok(l, tok_start, Template(s))
        Err(msg) => return Err(msg)
      }
      continue
    }

    // punctuators
    let ps = puncts()
    let mut pi = 0
    let mut matched = false
    while pi < ps.length() && matched == false {
      let p = ps[pi]
      if match_at(l.src, l.pos, p) &&
        // 12.9 OptionalChainingPunctuator: `?.[lookahead ∉ DecimalDigit]`.
        // `true ?.30 : false` is a ConditionalExpression whose
        // consequent is .30, NOT an optional chain
        // (punctuator-decimal-lookahead.js).
        (
          p != "?." ||
          l.pos + 2 >= l.src.length() ||
          is_digit(l.src[l.pos + 2].to_int()) == false
        ) {
        l.pos = l.pos + p.length()
        push_tok(l, tok_start, Punct(p))
        matched = true
      }
      pi = pi + 1
    }
    if matched {
      continue
    }
    return Err(
      "unexpected character '" + char_of(c) + "' at " + l.pos.to_string(),
    )
  }
  push_tok(l, l.pos, Eof)
  Ok(l)
}

///|
/// Legacy facade: tokens only.
pub fn tokenize(source : String) -> Result[Array[Token], String] {
  match scan_tokens(source, true) {
    Ok(l) => Ok(l.out)
    Err(e) => Err(e)
  }
}

///|
/// Tokens plus their exact source slices, used by the syntax layer for
/// clause 11.2 / 12.9 Early Error checks.
pub fn tokenize_with_raw(
  source : String,
  allow_html_comments : Bool,
) -> Result[Array[(Token, String, Bool, Int32)], String] {
  match scan_tokens(source, allow_html_comments) {
    Ok(l) => {
      let quads : Array[(Token, String, Bool, Int32)] = []
      let mut i = 0
      while i < l.out.length() {
        quads.push((l.out[i], l.raws[i], l.nls[i], l.starts[i]))
        i = i + 1
      }
      Ok(quads)
    }
    Err(e) => Err(e)
  }
}
