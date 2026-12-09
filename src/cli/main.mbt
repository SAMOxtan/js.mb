fn main {
  let r = @lexer.tokenize("const answer = 6 * 7; // jsmb lexer smoke test")
  match r {
    Ok(ts) => println("tokens: " + ts.length().to_string())
    Err(e) => println("lexer error: " + e)
  }
}
