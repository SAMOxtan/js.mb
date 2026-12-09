/// Recursive-descent parser with a Pratt-style binary-expression layer.
/// The syntax layer depends on the lexer only through its narrow view API;
/// no Token constructor ever crosses the package boundary.
priv struct TokenStream {
  kinds : Array[String]
  texts : Array[String]
  nums : Array[Double]
  bools : Array[Bool]
  len : Int
}

priv struct Parser {
  mut pos : Int
  s : TokenStream
}

fn make_stream(src : String) -> Result[TokenStream, String] {
  match @lexer.tokenize(src) {
    Ok(ts) => {
      let kinds : Array[String] = []
      let texts : Array[String] = []
      let nums : Array[Double] = []
      let bools : Array[Bool] = []
      let mut i = 0
      while i < ts.length() {
        let t = ts[i]
        kinds.push(@lexer.token_kind(t))
        texts.push(@lexer.token_text(t))
        nums.push(@lexer.token_number(t))
        bools.push(@lexer.token_bool(t))
        i = i + 1
      }
      Ok({ kinds, texts, nums, bools, len: ts.length() })
    }
    Err(e) => Err(e)
  }
}

fn kind(p : Parser, off : Int) -> String {
  let i = p.pos + off
  if i >= p.s.len || i < 0 { "eof" } else { p.s.kinds[i] }
}

fn text(p : Parser, off : Int) -> String {
  let i = p.pos + off
  if i >= p.s.len || i < 0 { "" } else { p.s.texts[i] }
}

fn num_at(p : Parser, off : Int) -> Double {
  let i = p.pos + off
  if i >= p.s.len || i < 0 { 0.0 } else { p.s.nums[i] }
}

fn bool_at(p : Parser, off : Int) -> Bool {
  let i = p.pos + off
  if i >= p.s.len || i < 0 { false } else { p.s.bools[i] }
}

fn next(p : Parser) -> Unit {
  p.pos = p.pos + 1
}

fn is_p(p : Parser, s : String) -> Bool {
  kind(p, 0) == "punct" && text(p, 0) == s
}

fn is_kw(p : Parser, s : String) -> Bool {
  kind(p, 0) == "keyword" && text(p, 0) == s
}

fn eat_p(p : Parser, s : String) -> Bool {
  if is_p(p, s) {
    next(p)
    true
  } else {
    false
  }
}

fn eat_kw(p : Parser, s : String) -> Bool {
  if is_kw(p, s) {
    next(p)
    true
  } else {
    false
  }
}

fn expect_p(p : Parser, s : String) -> Result[Unit, String] {
  if eat_p(p, s) {
    Ok(())
  } else {
    Err("expected '" + s + "' but found '" + text(p, 0) + "'")
  }
}

fn skip_semi(p : Parser) -> Unit {
  if is_p(p, ";") { next(p) }
}

fn is_end_of_expr(p : Parser) -> Bool {
  let t = text(p, 0)
  kind(p, 0) == "eof" || t == ";" || t == ")" || t == "]" || t == "}" || t == ","
}

fn is_assign_op(t : String) -> Bool {
  t == "=" || t == "+=" || t == "-=" || t == "*=" || t == "/=" || t == "%=" ||
  t == "**=" || t == "<<=" || t == ">>=" || t == ">>>=" || t == "&=" ||
  t == "|=" || t == "^=" || t == "&&=" || t == "||=" || t == "??="
}

fn bin_prec(op : String) -> Int {
  if op == "??" { 1 }
  else if op == "||" { 2 }
  else if op == "&&" { 3 }
  else if op == "|" { 4 }
  else if op == "^" { 5 }
  else if op == "&" { 6 }
  else if op == "==" || op == "!=" || op == "===" || op == "!==" { 7 }
  else if op == "<" || op == ">" || op == "<=" || op == ">=" || op == "instanceof" || op == "in" { 8 }
  else if op == "<<" || op == ">>" || op == ">>>" { 9 }
  else if op == "+" || op == "-" { 10 }
  else if op == "*" || op == "/" || op == "%" { 11 }
  else if op == "**" { 12 }
  else { 0 }
}

/// Parse a complete program.
pub fn parse_program(src : String) -> Result[Array[Stmt], String] {
  let s = make_stream(src)?
  let p : Parser = { pos: 0, s }
  let stmts : Array[Stmt] = []
  while kind(p, 0) != "eof" {
    let st = parse_stmt(p)?
    stmts.push(st)
  }
  Ok(stmts)
}

/// Parse one standalone expression (used by template substitutions, JSON.parse,
/// and the public eval facade).
pub fn parse_expression_source(src : String) -> Result[Expr, String] {
  let s = make_stream(src)?
  let p : Parser = { pos: 0, s }
  parse_expr(p)
}

fn parse_stmt(p : Parser) -> Result[Stmt, String] {
  let k = kind(p, 0)
  let t = text(p, 0)
  if is_p(p, "{") { return parse_block(p) }
  if is_p(p, ";") {
    next(p)
    return Ok(SEmpty)
  }
  if k == "keyword" {
    if t == "var" || t == "let" || t == "const" { return parse_var(p) }
    if t == "if" { return parse_if(p) }
    if t == "while" { return parse_while(p) }
    if t == "do" { return parse_do(p) }
    if t == "for" { return parse_for(p) }
    if t == "return" { return parse_return(p) }
    if t == "break" { return parse_break_cont(p, true) }
    if t == "continue" { return parse_break_cont(p, false) }
    if t == "throw" { return parse_throw(p) }
    if t == "try" { return parse_try(p) }
    if t == "switch" { return parse_switch(p) }
    if t == "function" { return parse_function_decl(p) }
    if t == "async" && kind(p, 1) == "keyword" && text(p, 1) == "function" {
      return parse_function_decl(p)
    }
    if t == "class" { return parse_class_decl(p) }
    if t == "debugger" {
      next(p)
      skip_semi(p)
      return Ok(SDebugger)
    }
  }
  if k == "ident" && kind(p, 1) == "punct" && text(p, 1) == ":" {
    let label = text(p, 0)
    next(p)
    next(p)
    let st = parse_stmt(p)?
    return Ok(SLabel(label, st))
  }
  let e = parse_expr(p)?
  skip_semi(p)
  Ok(SExpr(e))
}

fn parse_block(p : Parser) -> Result[Stmt, String] {
  expect_p(p, "{")?
  let stmts : Array[Stmt] = []
  while kind(p, 0) != "eof" && is_p(p, "}") == false {
    let st = parse_stmt(p)?
    stmts.push(st)
  }
  expect_p(p, "}")?
  Ok(SBlock(stmts))
}

fn var_kind_of(t : String) -> VarKind {
  if t == "var" { KVar } else if t == "let" { KLet } else { KConst }
}

fn parse_var(p : Parser) -> Result[Stmt, String] {
  let vk = var_kind_of(text(p, 0))
  next(p)
  let decls : Array[(Pat, Option[Expr])] = []
  while true {
    let pat = parse_pattern(p)?
    let mut init : Option[Expr] = None
    if eat_p(p, "=") {
      let e = parse_assign(p)?
      init = Some(e)
    }
    decls.push((pat, init))
    if eat_p(p, ",") == false { break }
  }
  skip_semi(p)
  Ok(SVar(vk, decls))
}

fn parse_prop_key(p : Parser) -> Result[String, String] {
  let k = kind(p, 0)
  if k == "ident" || k == "keyword" || k == "str" || k == "num" || k == "bigint" {
    let s = text(p, 0)
    next(p)
    return Ok(s)
  }
  if is_p(p, "#") {
    next(p)
    let s = "#" + text(p, 0)
    next(p)
    return Ok(s)
  }
  Err("invalid property name '" + text(p, 0) + "'")
}

fn parse_pattern(p : Parser) -> Result[Pat, String] {
  if is_p(p, "[") {
    next(p)
    let items : Array[Pat] = []
    let mut rest : Option[Pat] = None
    while is_p(p, "]") == false && kind(p, 0) != "eof" {
      if eat_p(p, "...") {
        rest = Some(parse_pattern(p)?)
        break
      }
      if is_p(p, ",") {
        next(p)
        items.push(PatIdent("_hole"))
        continue
      }
      let it = parse_pattern(p)?
      items.push(it)
      if eat_p(p, ",") == false { break }
    }
    expect_p(p, "]")?
    return Ok(PatArray(items, rest))
  }
  if is_p(p, "{") {
    next(p)
    let fields : Array[(String, Pat)] = []
    let mut rest : Option[Pat] = None
    while is_p(p, "}") == false && kind(p, 0) != "eof" {
      if eat_p(p, "...") {
        rest = Some(parse_pattern(p)?)
        break
      }
      let key = parse_prop_key(p)?
      let mut pat : Pat = PatIdent(key)
      if eat_p(p, ":") { pat = parse_pattern(p)? }
      if eat_p(p, "=") {
        let d = parse_assign(p)?
        pat = PatDefault(pat, d)
      }
      fields.push((key, pat))
      if eat_p(p, ",") == false { break }
    }
    expect_p(p, "}")?
    return Ok(PatObject(fields, rest))
  }
  if kind(p, 0) == "ident" {
    let name = text(p, 0)
    next(p)
    return Ok(PatIdent(name))
  }
  Err("invalid binding pattern at '" + text(p, 0) + "'")
}

fn parse_if(p : Parser) -> Result[Stmt, String] {
  next(p)
  expect_p(p, "(")?
  let c = parse_expr(p)?
  expect_p(p, ")")?
  let a = parse_stmt(p)?
  let mut b : Option[Stmt] = None
  if eat_kw(p, "else") { b = Some(parse_stmt(p)?) }
  Ok(SIf(c, a, b))
}

fn parse_while(p : Parser) -> Result[Stmt, String] {
  next(p)
  expect_p(p, "(")?
  let c = parse_expr(p)?
  expect_p(p, ")")?
  let b = parse_stmt(p)?
  Ok(SWhile(c, b))
}

fn parse_do(p : Parser) -> Result[Stmt, String] {
  next(p)
  let b = parse_stmt(p)?
  if eat_kw(p, "while") == false { return Err("expected while after do") }
  expect_p(p, "(")?
  let c = parse_expr(p)?
  expect_p(p, ")")?
  skip_semi(p)
  Ok(SDoWhile(b, c))
}

fn parse_for(p : Parser) -> Result[Stmt, String] {
  next(p)
  expect_p(p, "(")?
  let is_decl = is_kw(p, "var") || is_kw(p, "let") || is_kw(p, "const")
  let vk = var_kind_of(text(p, 0))
  if is_decl { next(p) }
  if is_decl {
    let pat = parse_pattern(p)?
    if is_kw(p, "of") || is_kw(p, "in") {
      let is_of = is_kw(p, "of")
      next(p)
      let rhs = parse_expr(p)?
      expect_p(p, ")")?
      let body = parse_stmt(p)?
      return Ok(SForIn(vk, pat, rhs, body, is_of))
    }
    let decls : Array[(Pat, Option[Expr])] = []
    let mut init_e : Option[Expr] = None
    if eat_p(p, "=") { init_e = Some(parse_assign(p)?) }
    decls.push((pat, init_e))
    while eat_p(p, ",") {
      let p2 = parse_pattern(p)?
      let mut i2 : Option[Expr] = None
      if eat_p(p, "=") { i2 = Some(parse_assign(p)?) }
      decls.push((p2, i2))
    }
    expect_p(p, ";")?
    let mut test : Option[Expr] = None
    if is_p(p, ";") == false { test = Some(parse_expr(p)?) }
    expect_p(p, ";")?
    let mut update : Option[Expr] = None
    if is_p(p, ")") == false { update = Some(parse_expr(p)?) }
    expect_p(p, ")")?
    let body = parse_stmt(p)?
    return Ok(SFor(Some(SVar(vk, decls)), test, update, body))
  }
  let mut init : Option[Stmt] = None
  if is_p(p, ";") == false {
    let e = parse_expr(p)?
    init = Some(SExpr(e))
  }
  expect_p(p, ";")?
  let mut test : Option[Expr] = None
  if is_p(p, ";") == false { test = Some(parse_expr(p)?) }
  expect_p(p, ";")?
  let mut update : Option[Expr] = None
  if is_p(p, ")") == false { update = Some(parse_expr(p)?) }
  expect_p(p, ")")?
  let body = parse_stmt(p)?
  Ok(SFor(init, test, update, body))
}

fn parse_return(p : Parser) -> Result[Stmt, String] {
  next(p)
  if kind(p, 0) == "eof" || is_p(p, ";") || is_p(p, "}") {
    skip_semi(p)
    return Ok(SReturn(None))
  }
  let e = parse_expr(p)?
  skip_semi(p)
  Ok(SReturn(Some(e)))
}

fn parse_break_cont(p : Parser, is_break : Bool) -> Result[Stmt, String] {
  next(p)
  let mut label : Option[String] = None
  if kind(p, 0) == "ident" && is_p(p, ";") == false {
    label = Some(text(p, 0))
    next(p)
  }
  skip_semi(p)
  if is_break { Ok(SBreak(label)) } else { Ok(SContinue(label)) }
}

fn parse_throw(p : Parser) -> Result[Stmt, String] {
  next(p)
  let e = parse_expr(p)?
  skip_semi(p)
  Ok(SThrow(e))
}

fn block_stmts(s : Stmt) -> Array[Stmt] {
  match s {
    SBlock(xs) => xs
    _ => []
  }
}

fn parse_try(p : Parser) -> Result[Stmt, String] {
  next(p)
  let body = parse_block(p)?
  let mut catch : Option[(Pat, Array[Stmt])] = None
  if eat_kw(p, "catch") {
    let mut pat : Pat = PatIdent("_e")
    if eat_p(p, "(") {
      pat = parse_pattern(p)?
      expect_p(p, ")")?
    }
    let b = parse_block(p)?
    catch = Some((pat, block_stmts(b)))
  }
  let mut fin : Option[Array[Stmt]] = None
  if eat_kw(p, "finally") {
    let b = parse_block(p)?
    fin = Some(block_stmts(b))
  }
  Ok(STry(block_stmts(body), catch, fin))
}

fn has_case(c : Option[Expr], b : Array[Stmt]) -> Bool {
  match c {
    Some(_) => true
    None => b.length() > 0
  }
}

fn parse_switch(p : Parser) -> Result[Stmt, String] {
  next(p)
  expect_p(p, "(")?
  let e = parse_expr(p)?
  expect_p(p, ")")?
  expect_p(p, "{")?
  let cases : Array[(Option[Expr], Array[Stmt])] = []
  let mut current : Option[Expr] = None
  let mut body : Array[Stmt] = []
  while is_p(p, "}") == false && kind(p, 0) != "eof" {
    if eat_kw(p, "case") {
      if has_case(current, body) {
        cases.push((current, body))
        body = []
      }
      current = Some(parse_expr(p)?)
      expect_p(p, ":")?
      continue
    }
    if eat_kw(p, "default") {
      if has_case(current, body) {
        cases.push((current, body))
        body = []
      }
      current = None
      expect_p(p, ":")?
      continue
    }
    let st = parse_stmt(p)?
    body.push(st)
  }
  if has_case(current, body) { cases.push((current, body)) }
  expect_p(p, "}")?
  Ok(SSwitch(e, cases))
}

fn parse_params(p : Parser) -> Result[Array[Param], String] {
  expect_p(p, "(")?
  let out : Array[Param] = []
  while is_p(p, ")") == false && kind(p, 0) != "eof" {
    if eat_p(p, "...") {
      let n = text(p, 0)
      next(p)
      out.push(PRest(n))
      break
    }
    let n = text(p, 0)
    next(p)
    if eat_p(p, "=") {
      let d = parse_assign(p)?
      out.push(PDefault(n, d))
    } else {
      out.push(PSimple(n))
    }
    if eat_p(p, ",") == false { break }
  }
  expect_p(p, ")")?
  Ok(out)
}

fn parse_function_decl(p : Parser) -> Result[Stmt, String] {
  let mut is_async = false
  if is_kw(p, "async") {
    is_async = true
    next(p)
  }
  next(p)
  if is_p(p, "*") { next(p) }
  let name = if kind(p, 0) == "ident" { text(p, 0) } else { "" }
  if name.length() > 0 { next(p) }
  let params = parse_params(p)?
  let body = parse_block(p)?
  Ok(SFunc(name, params, block_stmts(body), is_async))
}

fn parse_class_tail(p : Parser) -> Result[(Option[String], Option[Expr], Array[ClassElem]), String] {
  let mut name : Option[String] = None
  if kind(p, 0) == "ident" {
    name = Some(text(p, 0))
    next(p)
  }
  let mut parent : Option[Expr] = None
  if eat_kw(p, "extends") {
    parent = Some(parse_member_only(p)?)
  }
  expect_p(p, "{")?
  let elems : Array[ClassElem] = []
  while is_p(p, "}") == false && kind(p, 0) != "eof" {
    if eat_p(p, ";") { continue }
    let mut st = false
    if is_kw(p, "static") {
      st = true
      next(p)
    }
    if is_p(p, "{") {
      let b = parse_block(p)?
      elems.push(CEStaticBlock(block_stmts(b)))
      continue
    }
    if (is_kw(p, "get") || is_kw(p, "set")) &&
       (kind(p, 1) == "punct" && text(p, 1) == "(") == false {
      next(p)
    }
    let key = parse_prop_key(p)?
    if is_p(p, "(") {
      let params = parse_params(p)?
      let b = parse_block(p)?
      elems.push(CEMethod(key, params, block_stmts(b), st))
    } else {
      let mut init : Option[Expr] = None
      if eat_p(p, "=") { init = Some(parse_assign(p)?) }
      skip_semi(p)
      elems.push(CEField(key, init, st))
    }
  }
  expect_p(p, "}")?
  Ok((name, parent, elems))
}

fn parse_class_decl(p : Parser) -> Result[Stmt, String] {
  next(p)
  let (name, parent, elems) = parse_class_tail(p)?
  match name {
    Some(n) => Ok(SClass(n, parent, elems))
    None => Err("class declaration needs a name")
  }
}

// ----- expressions -----

fn parse_expr(p : Parser) -> Result[Expr, String] {
  let first = parse_assign(p)?
  if is_p(p, ",") == false { return Ok(first) }
  let items : Array[Expr] = [first]
  while eat_p(p, ",") {
    let e = parse_assign(p)?
    items.push(e)
  }
  Ok(ESeq(items))
}

fn parse_assign(p : Parser) -> Result[Expr, String] {
  let left = parse_conditional(p)?
  let t = text(p, 0)
  if kind(p, 0) == "punct" && is_assign_op(t) {
    next(p)
    let right = parse_assign(p)?
    return Ok(EAssign(t, left, right))
  }
  Ok(left)
}

fn parse_conditional(p : Parser) -> Result[Expr, String] {
  let c = parse_binary(p, 1)?
  if eat_p(p, "?") {
    let a = parse_assign(p)?
    expect_p(p, ":")?
    let b = parse_assign(p)?
    return Ok(ECond(c, a, b))
  }
  Ok(c)
}

fn parse_binary(p : Parser, min_prec : Int) -> Result[Expr, String] {
  let mut left = parse_unary(p)?
  while true {
    let t = text(p, 0)
    let k = kind(p, 0)
    let prec = if k == "punct" || k == "keyword" { bin_prec(t) } else { 0 }
    if prec == 0 || prec < min_prec { break }
    next(p)
    let rhs_min = if t == "**" { prec } else { prec + 1 }
    let right = parse_binary(p, rhs_min)?
    left = EBinary(t, left, right)
  }
  Ok(left)
}

fn parse_unary(p : Parser) -> Result[Expr, String] {
  let k = kind(p, 0)
  let t = text(p, 0)
  if k == "punct" && (t == "!" || t == "~" || t == "+" || t == "-") {
    next(p)
    let e = parse_unary(p)?
    return Ok(EUnary(t, e))
  }
  if k == "punct" && (t == "++" || t == "--") {
    next(p)
    let e = parse_unary(p)?
    return Ok(EUpdate(t, e, true))
  }
  if k == "keyword" && (t == "typeof" || t == "void" || t == "delete") {
    next(p)
    let e = parse_unary(p)?
    return Ok(EUnary(t, e))
  }
  if k == "keyword" && t == "await" {
    next(p)
    let e = parse_unary(p)?
    return Ok(EAwait(e))
  }
  if k == "keyword" && t == "yield" {
    next(p)
    if is_end_of_expr(p) { return Ok(EYield(None)) }
    let e = parse_assign(p)?
    return Ok(EYield(Some(e)))
  }
  parse_postfix(p)
}

fn parse_args(p : Parser) -> Result[Array[Expr], String] {
  expect_p(p, "(")?
  let out : Array[Expr] = []
  while is_p(p, ")") == false && kind(p, 0) != "eof" {
    if eat_p(p, "...") {
      let e = parse_assign(p)?
      out.push(ESpread(e))
    } else {
      let e = parse_assign(p)?
      out.push(e)
    }
    if eat_p(p, ",") == false { break }
  }
  expect_p(p, ")")?
  Ok(out)
}

fn parse_postfix(p : Parser) -> Result[Expr, String] {
  let mut e = parse_primary(p)?
  while true {
    if eat_p(p, ".") {
      let n = text(p, 0)
      next(p)
      e = EMember(e, n)
      continue
    }
    if eat_p(p, "?.") {
      if is_p(p, "[") {
        next(p)
        let idx = parse_expr(p)?
        expect_p(p, "]")?
        e = EOptIndex(e, idx)
      } else if is_p(p, "(") {
        let args = parse_args(p)?
        e = ECall(e, args, true)
      } else {
        let n = text(p, 0)
        next(p)
        e = EOptMember(e, n)
      }
      continue
    }
    if eat_p(p, "[") {
      let idx = parse_expr(p)?
      expect_p(p, "]")?
      e = EIndex(e, idx)
      continue
    }
    if is_p(p, "(") {
      let args = parse_args(p)?
      e = ECall(e, args, false)
      continue
    }
    if is_p(p, "++") || is_p(p, "--") {
      let t = text(p, 0)
      next(p)
      e = EUpdate(t, e, false)
      continue
    }
    break
  }
  Ok(e)
}

fn parse_member_only(p : Parser) -> Result[Expr, String] {
  let mut e = parse_primary(p)?
  while true {
    if eat_p(p, ".") {
      let n = text(p, 0)
      next(p)
      e = EMember(e, n)
      continue
    }
    if eat_p(p, "[") {
      let idx = parse_expr(p)?
      expect_p(p, "]")?
      e = EIndex(e, idx)
      continue
    }
    break
  }
  Ok(e)
}

fn parse_arrow_body(p : Parser) -> Result[ArrowBody, String] {
  if is_p(p, "{") {
    let b = parse_block(p)?
    Ok(ABBlock(block_stmts(b)))
  } else {
    let e = parse_assign(p)?
    Ok(ABExpr(e))
  }
}

fn parse_paren(p : Parser) -> Result[Expr, String] {
  let save = p.pos
  if is_p(p, "(") {
    next(p)
    let params : Array[Param] = []
    let mut ok = true
    while is_p(p, ")") == false && kind(p, 0) != "eof" {
      if eat_p(p, "...") {
        let n = text(p, 0)
        next(p)
        params.push(PRest(n))
        break
      }
      if kind(p, 0) == "ident" || kind(p, 0) == "keyword" {
        let n = text(p, 0)
        next(p)
        if eat_p(p, "=") {
          let d = parse_assign(p)?
          params.push(PDefault(n, d))
        } else {
          params.push(PSimple(n))
        }
      } else {
        ok = false
        break
      }
      if eat_p(p, ",") == false { break }
    }
    if ok && eat_p(p, ")") && is_p(p, "=>") {
      next(p)
      let body = parse_arrow_body(p)?
      return Ok(EArrow(params, body, false))
    }
    p.pos = save
  }
  expect_p(p, "(")?
  let e = parse_expr(p)?
  expect_p(p, ")")?
  Ok(e)
}

fn parse_array(p : Parser) -> Result[Expr, String] {
  expect_p(p, "[")?
  let items : Array[Expr] = []
  while is_p(p, "]") == false && kind(p, 0) != "eof" {
    if is_p(p, ",") {
      next(p)
      items.push(EHole)
      continue
    }
    if eat_p(p, "...") {
      let e = parse_assign(p)?
      items.push(ESpread(e))
    } else {
      let e = parse_assign(p)?
      items.push(e)
    }
    if eat_p(p, ",") == false { break }
  }
  expect_p(p, "]")?
  Ok(EArray(items))
}

fn parse_object(p : Parser) -> Result[Expr, String] {
  expect_p(p, "{")?
  let props : Array[Prop] = []
  while is_p(p, "}") == false && kind(p, 0) != "eof" {
    if eat_p(p, "...") {
      let e = parse_assign(p)?
      props.push(PropSpread(e))
    } else if is_p(p, "[") {
      next(p)
      let ke = parse_expr(p)?
      expect_p(p, "]")?
      expect_p(p, ":")?
      let v = parse_assign(p)?
      props.push(PropComputed(ke, v))
    } else {
      let key = parse_prop_key(p)?
      if eat_p(p, ":") {
        let v = parse_assign(p)?
        props.push(PropKV(key, v))
      } else if is_p(p, "(") {
        let params = parse_params(p)?
        let b = parse_block(p)?
        props.push(PropMethod(key, params, block_stmts(b)))
      } else {
        props.push(PropKV(key, EIdent(key)))
      }
    }
    if eat_p(p, ",") == false { break }
  }
  expect_p(p, "}")?
  Ok(EObject(props))
}

fn parse_function_expr(p : Parser, is_async : Bool) -> Result[Expr, String] {
  next(p)
  if is_p(p, "*") { next(p) }
  let mut name : Option[String] = None
  if kind(p, 0) == "ident" {
    name = Some(text(p, 0))
    next(p)
  }
  let params = parse_params(p)?
  let b = parse_block(p)?
  Ok(EFunc(name, params, block_stmts(b), is_async))
}

fn parse_template_expr(raw : String) -> Result[Expr, String] {
  let quasis : Array[String] = []
  let exprs : Array[Expr] = []
  let mut i = 0
  let mut buf = ""
  while i < raw.length() {
    let c = raw[i].to_int()
    if c == 36 && i + 1 < raw.length() && raw[i + 1].to_int() == 123 {
      quasis.push(buf)
      buf = ""
      i = i + 2
      let start = i
      let mut depth = 1
      while i < raw.length() && depth > 0 {
        let ch = raw[i].to_int()
        if ch == 123 { depth = depth + 1 }
        else if ch == 125 { depth = depth - 1 }
        i = i + 1
      }
      let sub = slice_str(raw, start, i - 1)
      let e = parse_expression_source(sub)?
      exprs.push(e)
      continue
    }
    if c == 92 && i + 1 < raw.length() {
      let e2 = raw[i + 1].to_int()
      if e2 == 110 {
        buf = buf + "\n"
        i = i + 2
        continue
      }
      if e2 == 116 {
        buf = buf + "\t"
        i = i + 2
        continue
      }
      if e2 == 114 {
        buf = buf + "\r"
        i = i + 2
        continue
      }
      buf = buf + char_of(e2)
      i = i + 2
      continue
    }
    buf = buf + char_of(c)
    i = i + 1
  }
  quasis.push(buf)
  Ok(ETemplate(quasis, exprs))
}

fn parse_new(p : Parser) -> Result[Expr, String] {
  next(p)
  let callee = parse_member_only(p)?
  let mut args : Array[Expr] = []
  if is_p(p, "(") { args = parse_args(p)? }
  Ok(ENew(callee, args))
}

fn parse_primary(p : Parser) -> Result[Expr, String] {
  let k = kind(p, 0)
  let t = text(p, 0)
  if k == "eof" { return Err("unexpected end of input") }
  if k == "num" {
    let v = num_at(p, 0)
    next(p)
    return Ok(ELit(LNum(v)))
  }
  if k == "bigint" {
    let s = t
    next(p)
    return Ok(ELit(LBigInt(s)))
  }
  if k == "str" {
    let s = t
    next(p)
    return Ok(ELit(LStr(s)))
  }
  if k == "bool" {
    let b = bool_at(p, 0)
    next(p)
    return Ok(ELit(LBool(b)))
  }
  if k == "null" {
    next(p)
    return Ok(ELit(LNull))
  }
  if k == "template" {
    let raw = t
    next(p)
    return parse_template_expr(raw)
  }
  if k == "regex" {
    next(p)
    return Ok(ELit(LRegex(t, "")))
  }
  if k == "ident" {
    if kind(p, 1) == "punct" && text(p, 1) == "=>" {
      let n = t
      next(p)
      next(p)
      let body = parse_arrow_body(p)?
      return Ok(EArrow([PSimple(n)], body, false))
    }
    next(p)
    return Ok(EIdent(t))
  }
  if k == "keyword" {
    if t == "this" {
      next(p)
      return Ok(EThis)
    }
    if t == "function" { return parse_function_expr(p, false) }
    if t == "async" && kind(p, 1) == "keyword" && text(p, 1) == "function" {
      next(p)
      return parse_function_expr(p, true)
    }
    if t == "class" {
      next(p)
      let (name, parent, elems) = parse_class_tail(p)?
      return Ok(EClass(name, parent, elems))
    }
    if t == "new" { return parse_new(p) }
    if t == "super" {
      next(p)
      return Ok(EIdent("super"))
    }
  }
  if is_p(p, "(") { return parse_paren(p) }
  if is_p(p, "[") { return parse_array(p) }
  if is_p(p, "{") { return parse_object(p) }
  if is_p(p, "/") {
    next(p)
    let mut pat = ""
    while is_p(p, "/") == false && kind(p, 0) != "eof" {
      pat = pat + text(p, 0)
      next(p)
    }
    expect_p(p, "/")?
    let mut flags = ""
    while kind(p, 0) == "ident" {
      flags = flags + text(p, 0)
      next(p)
    }
    return Ok(ELit(LRegex(pat, flags)))
  }
  Err("unexpected token '" + t + "' (" + k + ")")
}
