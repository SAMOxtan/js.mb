///|
/// Narrow public view of Token for the syntax layer.
/// Upper layers never pattern-match lexer constructors; they only ask for the
/// kind and payload through these accessors. This keeps the package boundary
/// small and makes the token representation replaceable.
pub fn token_kind(t : Token) -> String {
  match t {
    Eof => "eof"
    Ident(_) => "ident"
    Keyword(_) => "keyword"
    Num(_) => "num"
    BigIntLit(_) => "bigint"
    Str(_) => "str"
    Template(_) => "template"
    Regex(_, _) => "regex"
    Punct(_) => "punct"
    BoolLit(_) => "bool"
    NullLit => "null"
  }
}

///|
pub fn token_text(t : Token) -> String {
  match t {
    Ident(s) => s
    Keyword(s) => s
    BigIntLit(s) => s
    Str(s) => s
    Template(s) => s
    Regex(p, f) => "/" + p + "/" + f
    Punct(s) => s
    BoolLit(b) => if b { "true" } else { "false" }
    NullLit => "null"
    Num(_) => ""
    Eof => ""
  }
}

///|
pub fn token_number(t : Token) -> Double {
  match t {
    Num(v) => v
    _ => 0.0
  }
}

///|
pub fn token_bool(t : Token) -> Bool {
  match t {
    BoolLit(b) => b
    _ => false
  }
}

///|
pub fn token_pattern(t : Token) -> String {
  match t {
    Regex(p, _) => p
    _ => ""
  }
}

///|
pub fn token_flags(t : Token) -> String {
  match t {
    Regex(_, f) => f
    _ => ""
  }
}

///|
/// Correctly-rounded decimal-string -> binary64, exposed for the
/// 7.1.4.1 StringNumericLiteral path in core. `digits` is the full
/// mantissa (integer + fraction digits), `exp10` is the decimal exponent
/// already adjusted for the fraction length. Shares the exact MV algorithm
/// used for NumericLiteral in source text so a literal and its string
/// conversion always agree.
pub fn dec_to_double(digits : String, exp10 : Int32) -> Double {
  dec_str_to_double(digits, exp10)
}
