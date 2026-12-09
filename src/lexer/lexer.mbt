/// Character-level scanner.
/// MoonBit String is UTF-16, so positions map 1:1 onto JavaScript string indices.
/// The lexer is context free: regexp substitutions and template expressions are
/// passed to the parser as raw text (see README, layering).
priv struct Lexer {
  mut pos : Int
  src : String
  len : Int
  out : Array[Token]
}

fn peek(l : Lexer, off : Int) -> Int {
  let i = l.pos + off
  if i >= l.len || i < 0 { -1 } else { l.src[i].to_int() }
}

/// Consume one code unit. Returns Unit so callers can use it as a statement.
fn advance(l : Lexer) -> Unit {
  if peek(l, 0) >= 0 { l.pos = l.pos + 1 }
}

fn char_of(code : Int) -> String {
  Int::unsafe_to_char(code).to_string()
}

fn slice(src : String, start : Int, end : Int) -> String {
  let mut out = ""
  let mut i = start
  while i < end && i < src.length() {
    out = out + char_of(src[i].to_int())
    i = i + 1
  }
  out
}

fn is_digit(c : Int) -> Bool {
  c >= 48 && c <= 57
}

fn is_hex(c : Int) -> Int {
  if c >= 48 && c <= 57 { c - 48 }
  else if c >= 97 && c <= 102 { c - 87 }
  else if c >= 65 && c <= 70 { c - 55 }
  else { -1 }
}

/// 12.3 LineTerminator: LF, CR, U+2028 LINE SEPARATOR, U+2029 PARAGRAPH
/// SEPARATOR. A MultiLineComment containing one of these is itself treated as
/// a LineTerminator by the syntactic grammar (12.4).
fn is_line_terminator(c : Int) -> Bool {
  c == 10 || c == 13 || c == 8232 || c == 8233
}

/// 12.1 WhiteSpace: <TAB>/<VT>/<FF>/<SP>/<NBSP>/<ZWNBSP>/<USP>, plus the
/// Unicode Format-Control characters (U+200B, U+200C, U+200D, U+2060,
/// U+FEFF) which are treated as WhiteSpace outside IdentifierName, comments,
/// string/template literals and regular expression literals.
fn is_whitespace(c : Int) -> Bool {
  c == 32 || c == 9 || c == 11 || c == 12 || c == 160 || c == 65279 ||
  (c >= 8192 && c <= 8202) || c == 8203 || c == 8204 || c == 8205 ||
  c == 8232 || c == 8233 || c == 8239 || c == 8287 || c == 12288 ||
  c == 5760 || is_line_terminator(c)
}

fn is_id_start(c : Int) -> Bool {
  (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 36 || c == 95 || c > 127
}

fn is_id_part(c : Int) -> Bool {
  is_id_start(c) || is_digit(c)
}

fn match_at(src : String, pos : Int, pat : String) -> Bool {
  if pos + pat.length() > src.length() { return false }
  let mut i = 0
  while i < pat.length() {
    if src[pos + i] != pat[i] { return false }
    i = i + 1
  }
  true
}

fn is_keyword(s : String) -> Bool {
  s == "await" || s == "async" || s == "break" || s == "case" || s == "catch" ||
  s == "class" || s == "const" || s == "continue" || s == "debugger" ||
  s == "default" || s == "delete" || s == "do" || s == "else" || s == "enum" ||
  s == "export" || s == "extends" || s == "finally" || s == "for" ||
  s == "function" || s == "get" || s == "if" || s == "implements" ||
  s == "import" || s == "in" || s == "instanceof" || s == "interface" ||
  s == "let" || s == "new" || s == "of" || s == "package" || s == "private" ||
  s == "protected" || s == "public" || s == "return" || s == "set" ||
  s == "static" || s == "super" || s == "switch" || s == "this" ||
  s == "throw" || s == "try" || s == "typeof" || s == "var" || s == "void" ||
  s == "while" || s == "with" || s == "yield"
}

/// Longest-first operator table, covering ES5 through ES2022 punctuators.
fn puncts() -> Array[String] {
  [
    ">>>=", "...", "===", "!==", "**=", "<<=", ">>=", "&&=", "||=", "??=",
    ">>>", "=>", "==", "!=", "<=", ">=", "&&", "||", "??", "?.", "++", "--",
    "+=", "-=", "*=", "/=", "%=", "**", "<<", ">>", "&=", "|=", "^=",
    "{", "}", "(", ")", "[", "]", ";", ",", ".", ":", "?", "+", "-", "*",
    "/", "%", "<", ">", "=", "!", "&", "|", "^", "~", "@", "#",
  ]
}

fn scale(v : Double, exp : Int) -> Double {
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

fn clean_number(raw : String) -> String {
  let mut out = ""
  let mut i = 0
  while i < raw.length() {
    let c = raw[i].to_int()
    if c != 95 && c != 110 { out = out + char_of(c) }
    i = i + 1
  }
  out
}

fn read_number(l : Lexer) -> Result[Token, String] {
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
      let mut acc = 0
      let mut any = false
      while true {
        let d = peek(l, 0)
        if d == 95 {
          advance(l)
          continue
        }
        let h = is_hex(d)
        if h < 0 || h >= base { break }
        acc = acc * base + h
        any = true
        advance(l)
      }
      if any == false { return Err("invalid radix literal") }
      if peek(l, 0) == 110 {
        advance(l)
        return Ok(BigIntLit(acc.to_string()))
      }
      return Ok(Num(acc.to_double()))
    }
  }
  let mut value = 0.0
  while true {
    let d = peek(l, 0)
    if d == 95 {
      advance(l)
      continue
    }
    if is_digit(d) == false { break }
    value = value * 10.0 + (d - 48).to_double()
    advance(l)
  }
  if peek(l, 0) == 46 {
    advance(l)
    let mut frac = 0.1
    while true {
      let d = peek(l, 0)
      if d == 95 {
        advance(l)
        continue
      }
      if is_digit(d) == false { break }
      value = value + (d - 48).to_double() * frac
      frac = frac / 10.0
      advance(l)
    }
  }
  if peek(l, 0) == 101 || peek(l, 0) == 69 {
    advance(l)
    let mut sign = 1
    if peek(l, 0) == 43 {
      advance(l)
    } else if peek(l, 0) == 45 {
      advance(l)
      sign = -1
    }
    let mut exp = 0
    while true {
      let d = peek(l, 0)
      if d == 95 {
        advance(l)
        continue
      }
      if is_digit(d) == false { break }
      exp = exp * 10 + (d - 48)
      advance(l)
    }
    value = scale(value, sign * exp)
  }
  if peek(l, 0) == 110 {
    advance(l)
    return Ok(BigIntLit(clean_number(slice(l.src, start, l.pos))))
  }
  Ok(Num(value))
}

/// 12.7.1 IdentifierName / UnicodeEscapeSequence. The backslash and the
/// leading `u` have already been consumed by the caller.
fn read_unicode_escape(l : Lexer) -> Result[Int, String] {
  if peek(l, 0) == 123 {
    advance(l)
    let mut code = 0
    let mut any = false
    while peek(l, 0) != 125 && peek(l, 0) != -1 {
      let h = is_hex(peek(l, 0))
      if h < 0 { return Err("invalid unicode codepoint escape") }
      code = code * 16 + h
      any = true
      advance(l)
    }
    if peek(l, 0) == 125 { advance(l) }
    if any == false || code > 1114111 { return Err("invalid unicode codepoint escape") }
    Ok(code)
  } else {
    read_hex_escape(l, 4)
  }
}

/// MoonBit String is UTF-16; code points above the BMP need a surrogate pair.
fn append_code_point(s : String, cp : Int) -> String {
  if cp <= 65535 { return s + char_of(cp) }
  let u = cp - 65536
  s + char_of(55296 + u / 1024) + char_of(56320 + u % 1024)
}

fn read_hex_escape(l : Lexer, n : Int) -> Result[Int, String] {
  let mut code = 0
  let mut i = 0
  while i < n {
    let h = is_hex(peek(l, 0))
    if h < 0 { return Err("invalid hex escape") }
    code = code * 16 + h
    advance(l)
    i = i + 1
  }
  Ok(code)
}

fn read_string(l : Lexer, quote : Int) -> Result[String, String] {
  advance(l)
  let mut out = ""
  while true {
    let c = peek(l, 0)
    if c == -1 { return Err("unterminated string literal") }
    if c == quote {
      advance(l)
      return Ok(out)
    }
    if c == 92 {
      advance(l)
      let e = peek(l, 0)
      if e == -1 { return Err("unterminated escape") }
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
      } else if e == 48 {
        out = out + char_of(0)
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
            if h < 0 { return Err("invalid unicode codepoint escape") }
            code = code * 16 + h
            any = true
            advance(l)
          }
          if peek(l, 0) == 125 { advance(l) }
          if any == false { return Err("empty unicode codepoint escape") }
          out = out + char_of(code)
        } else {
          match read_hex_escape(l, 4) {
            Ok(code) => out = out + char_of(code)
            Err(msg) => return Err(msg)
          }
        }
      } else if e == 10 {
        ()
      } else if e == 13 {
        if peek(l, 0) == 10 { advance(l) }
      } else {
        out = out + char_of(e)
      }
    } else {
      // 12.9.4.1 Early Error: a LineTerminator cannot occur unescaped inside
      // a StringLiteral. A LineContinuation is consumed in the escape branch.
      if c == 10 || c == 13 || c == 8232 || c == 8233 {
        return Err("unterminated string literal")
      }
      advance(l)
      out = out + char_of(c)
    }
  }
  Err("unreachable")
}

fn read_template(l : Lexer) -> Result[String, String] {
  advance(l)
  let start = l.pos
  while true {
    let c = peek(l, 0)
    if c == -1 { return Err("unterminated template literal") }
    if c == 96 {
      let raw = slice(l.src, start, l.pos)
      advance(l)
      return Ok(raw)
    }
    if c == 92 {
      advance(l)
      if peek(l, 0) != -1 { advance(l) }
    } else {
      advance(l)
    }
  }
  Err("unreachable")
}

/// Scan ECMAScript source into tokens. The final token is always Eof.
pub fn tokenize(source : String) -> Result[Array[Token], String] {
  let l : Lexer = {
    src: source,
    len: source.length(),
    pos: 0,
    out: [],
  }
  while l.pos < l.len {
    let c = peek(l, 0)

    // whitespace (12.1) and line terminators (12.3)
    if is_whitespace(c) {
      advance(l)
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
        advance(l)
      }
      if closed == false { return Err("unterminated block comment") }
      continue
    }

    // identifiers / keywords / literals
    if is_id_start(c) || (c == 92 && peek(l, 1) == 117) {
      // 12.7.1: IdentifierStart / IdentifierPart may be written as a
      // UnicodeEscapeSequence. Decode it into the identifier's String value so
      // `var a\\u2118` and `a\\u2118` resolve to the same binding.
      let mut name = ""
      let mut valid = true
      while true {
        let d = peek(l, 0)
        if d == 92 && peek(l, 1) == 117 {
          advance(l)
          advance(l)
          match read_unicode_escape(l) {
            Ok(cp) => {
              let allowed = if name.length() == 0 { is_id_start(cp) } else { is_id_part(cp) }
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
          if name.length() == 0 && is_id_start(d) == false { break }
          name = name + char_of(d)
          advance(l)
          continue
        }
        break
      }
      if valid == false || name.length() == 0 { return Err("invalid identifier name") }
      if name == "true" {
        l.out.push(BoolLit(true))
      } else if name == "false" {
        l.out.push(BoolLit(false))
      } else if name == "null" {
        l.out.push(NullLit)
      } else if is_keyword(name) {
        l.out.push(Keyword(name))
      } else {
        l.out.push(Ident(name))
      }
      continue
    }

    if is_digit(c) || (c == 46 && is_digit(peek(l, 1))) {
      match read_number(l) {
        Ok(t) => l.out.push(t)
        Err(msg) => return Err(msg)
      }
      continue
    }

    if c == 34 || c == 39 {
      match read_string(l, c) {
        Ok(s) => l.out.push(Str(s))
        Err(msg) => return Err(msg)
      }
      continue
    }

    if c == 96 {
      match read_template(l) {
        Ok(s) => l.out.push(Template(s))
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
      if match_at(l.src, l.pos, p) {
        l.pos = l.pos + p.length()
        l.out.push(Punct(p))
        matched = true
      }
      pi = pi + 1
    }
    if matched { continue }
    return Err("unexpected character '" + char_of(c) + "' at " + l.pos.to_string())
  }
  l.out.push(Eof)
  Ok(l.out)
}
