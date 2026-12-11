///|
fn count(src : String) -> Int32 {
  match tokenize(src) {
    Ok(ts) => ts.length()
    Err(_) => -1
  }
}

///|
test "lexer: declarations and arithmetic" {
  assert_eq(count("let x = 1 + 2;"), 8)
}

///|
test "lexer: keywords are distinct from identifiers" {
  let ts = tokenize("class A extends B { get x() { return this.y } }").unwrap()
  assert_eq(ts.length(), 17)
  match ts[0] {
    Keyword(k) => assert_eq(k, "class")
    _ => assert_eq(1, 0)
  }
  match ts[1] {
    Ident(s) => assert_eq(s, "A")
    _ => assert_eq(1, 0)
  }
}

///|
test "lexer: string escapes" {
  let ts = tokenize("'a\\n\\u0041\\x42'").unwrap()
  match ts[0] {
    Str(s) => assert_eq(s, "a\nAB")
    _ => assert_eq(1, 0)
  }
}

///|
test "lexer: numeric literal forms" {
  let ts = tokenize("0xff 1_000 1.5e2 42n").unwrap()
  assert_eq(ts.length(), 5)
  match ts[0] {
    Num(v) => assert_eq(v, 255.0)
    _ => assert_eq(1, 0)
  }
  match ts[3] {
    BigIntLit(s) => assert_eq(s, "42")
    _ => assert_eq(1, 0)
  }
}

///|
test "lexer: template literal keeps raw substitutions" {
  let ts = tokenize("`hi ${name}`").unwrap()
  match ts[0] {
    Template(s) => assert_eq(s, "hi ${name}")
    _ => assert_eq(1, 0)
  }
}

///|
test "lexer: nested template literal stays one token" {
  let ts = tokenize("`a${`b${1}c`}d`").unwrap()
  match ts[0] {
    Template(s) => assert_eq(s, "a${`b${1}c`}d")
    _ => assert_eq(1, 0)
  }
}

///|
test "lexer: comments are skipped" {
  assert_eq(count("/* block */ let x=1 // line"), 5)
}

///|
test "lexer: ES2022 punctuators are longest-match" {
  let ts = tokenize("a ??= b?.c ?? d === e").unwrap()
  assert_eq(ts.length(), 10)
  match ts[1] {
    Punct(p) => assert_eq(p, "??=")
    _ => assert_eq(1, 0)
  }
  match ts[3] {
    Punct(p) => assert_eq(p, "?.")
    _ => assert_eq(1, 0)
  }
}

///|
test "lexer: unterminated string is an error" {
  match tokenize("'oops") {
    Err(_) => ()
    Ok(_) => assert_eq(1, 0)
  }
}

///|
test "lexer: boolean and null literals" {
  let ts = tokenize("true false null").unwrap()
  assert_eq(ts.length(), 4)
  match ts[0] {
    BoolLit(b) => assert_eq(b, true)
    _ => assert_eq(1, 0)
  }
  match ts[2] {
    NullLit => ()
    _ => assert_eq(1, 0)
  }
}
