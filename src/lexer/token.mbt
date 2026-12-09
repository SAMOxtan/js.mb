///|
/// Token kinds produced by the lexer.
/// The lexer is deliberately context free: everything that needs parser context
/// (regexp literals, template substitutions) is handed to the parser as raw text.
pub(all) enum Token {
  Eof
  Ident(String)
  Keyword(String)
  Num(Double)
  BigIntLit(String)
  Str(String)
  Template(String)
  Regex(String, String)
  Punct(String)
  BoolLit(Bool)
  NullLit
}
