/// ECMA-262 17th edition (ES2026), clause 8 Static Semantics (second pass).
/// Validates Early Errors and exposes `spec_static_check` to the parser.
/// `break_depth` counts enclosing breakable statements (loops and switches),
/// `continue_depth` counts enclosing iteration statements only.

fn spec_valid_target(t : Expr) -> Bool {
  match t {
    EIdent(_) => true
    EMember(_, _) => true
    EIndex(_, _) => true
    _ => false
  }
}

fn spec_expr_children(e : Expr) -> Array[Expr] {
  match e {
    ELit(_) | EIdent(_) | EThis | EHole => []
    ETemplate(_, parts) => parts
    EArray(items) => items
    ESpread(x) => [x]
    EObject(props) => {
      let out : Array[Expr] = []
      let mut i = 0
      while i < props.length() {
        match props[i] {
          PropKV(_, v) => out.push(v)
          PropComputed(k, v) => {
            out.push(k)
            out.push(v)
          }
          PropMethod(_, _, _) => ()
          PropAccessor(_, _, _, _) => ()
          PropSpread(x) => out.push(x)
        }
        i = i + 1
      }
      out
    }
    EFunc(_, _, _, _) => []
    EArrow(_, ABExpr(x), _) => [x]
    EArrow(_, ABBlock(_), _) => []
    EClass(_, super_e, elems) => {
      let out : Array[Expr] = []
      match super_e {
        Some(x) => out.push(x)
        None => ()
      }
      let mut i = 0
      while i < elems.length() {
        match elems[i] {
          CEMethod(_, _, _, _) => ()
          CEField(_, init, _) => {
            match init {
              Some(x) => out.push(x)
              None => ()
            }
          }
          CEStaticBlock(_) => ()
        }
        i = i + 1
      }
      out
    }
    EUnary(_, x) => [x]
    EUpdate(_, x, _) => [x]
    EBinary(_, a, b) => [a, b]
    EAssign(_, a, b) => [a, b]
    ECond(a, b, c) => [a, b, c]
    ECall(f, args, _) => {
      let out : Array[Expr] = [f]
      let mut i = 0
      while i < args.length() { out.push(args[i]); i = i + 1 }
      out
    }
    ENew(f, args) => {
      let out : Array[Expr] = [f]
      let mut i = 0
      while i < args.length() { out.push(args[i]); i = i + 1 }
      out
    }
    EMember(o, _) => [o]
    EIndex(o, i) => [o, i]
    EOptMember(o, _) => [o]
    EOptIndex(o, i) => [o, i]
    EYield(x) => {
      match x {
        Some(v) => [v]
        None => []
      }
    }
    EAwait(x) => [x]
    ESeq(xs) => xs
  }
}

fn spec_expr_bodies(e : Expr) -> Array[Array[Stmt]] {
  match e {
    EFunc(_, _, body, _) => [body]
    EArrow(_, ABBlock(body), _) => [body]
    EObject(props) => {
      let out : Array[Array[Stmt]] = []
      let mut i = 0
      while i < props.length() {
        match props[i] {
          PropMethod(_, _, body) => out.push(body)
          PropAccessor(_, _, _, body) => out.push(body)
          _ => ()
        }
        i = i + 1
      }
      out
    }
    EClass(_, _, elems) => {
      let out : Array[Array[Stmt]] = []
      let mut i = 0
      while i < elems.length() {
        match elems[i] {
          CEMethod(_, _, body, _) => out.push(body)
          CEStaticBlock(body) => out.push(body)
          _ => ()
        }
        i = i + 1
      }
      out
    }
    _ => []
  }
}

fn spec_check_exprs(
  xs : Array[Expr],
  break_depth : Int,
  continue_depth : Int,
  labels : Array[String],
  iters : Array[String],
) -> Result[Unit, String] {
  let mut i = 0
  while i < xs.length() {
    let _ = match spec_check_expr(xs[i], break_depth, continue_depth, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
    i = i + 1
  }
  Ok(())
}

fn spec_check_expr(
  e : Expr,
  break_depth : Int,
  continue_depth : Int,
  labels : Array[String],
  iters : Array[String],
) -> Result[Unit, String] {
  // 8.6.4 AssignmentTargetType: only simple references are valid targets.
  match e {
    EAssign(_, left, _) => {
      if spec_valid_target(left) == false {
        return Err("SyntaxError: Invalid assignment target")
      }
    }
    EUpdate(_, t, _) => {
      if spec_valid_target(t) == false {
        return Err("SyntaxError: Invalid assignment target")
      }
    }
    _ => ()
  }
  let _ = match spec_check_exprs(spec_expr_children(e), break_depth, continue_depth, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
  let bodies = spec_expr_bodies(e)
  let mut i = 0
  while i < bodies.length() {
    let _ = match spec_check_stmts(bodies[i], 0, 0, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
    i = i + 1
  }
  Ok(())
}

fn spec_check_label(
  label : Option[String],
  is_continue : Bool,
  break_depth : Int,
  continue_depth : Int,
  labels : Array[String],
  iters : Array[String],
) -> Result[Unit, String] {
  match label {
    Some(n) => {
      if array_has(labels, n) == false {
        return Err("SyntaxError: Undefined label " + n)
      }
      if is_continue && array_has(iters, n) == false {
        return Err("SyntaxError: Illegal continue target " + n)
      }
      Ok(())
    }
    None => {
      let d = if is_continue { continue_depth } else { break_depth }
      if d == 0 {
        return Err("SyntaxError: Illegal break/continue statement")
      }
      Ok(())
    }
  }
}

fn spec_check_stmt(
  s : Stmt,
  break_depth : Int,
  continue_depth : Int,
  labels : Array[String],
  iters : Array[String],
) -> Result[Unit, String] {
  spec_check_stmts([s], break_depth, continue_depth, labels, iters)
}

fn spec_check_stmts(
  stmts : Array[Stmt],
  break_depth : Int,
  continue_depth : Int,
  labels : Array[String],
  iters : Array[String],
) -> Result[Unit, String] {
  // 8.2.4 LexicallyDeclaredNames: duplicate lexical declarations in one
  // statement list are an Early Error.
  let declared : Array[String] = []
  let mut i = 0
  while i < stmts.length() {
    match stmts[i] {
      SEmpty | SDebugger => ()
      SExpr(e) => {
        let _ = match spec_check_expr(e, break_depth, continue_depth, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      }
      SVar(k, decls) => {
        let is_lexical = match k {
          KVar => false
          KLet => true
          KConst => true
        }
        let mut j = 0
        while j < decls.length() {
          let (pat, init) = decls[j]
          // 8.2.3 IsConstantDeclaration / const declarations require an init.
          match k {
            KConst => {
              match init {
                Some(_) => ()
                None => return Err("SyntaxError: Missing initializer in const declaration")
              }
            }
            _ => ()
          }
          if is_lexical {
            let names : Array[String] = []
            spec_pat_names(pat, names)
            let mut n = 0
            while n < names.length() {
              if array_has(declared, names[n]) {
                return Err("SyntaxError: Identifier " + names[n] + " has already been declared")
              }
              declared.push(names[n])
              n = n + 1
            }
          }
          match init {
            Some(x) => {
              let _ = match spec_check_expr(x, break_depth, continue_depth, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
            }
            None => ()
          }
          j = j + 1
        }
      }
      SBlock(body) => {
        let _ = match spec_check_stmts(body, break_depth, continue_depth, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      }
      SIf(c, a, b) => {
        let _ = match spec_check_expr(c, break_depth, continue_depth, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
        let _ = match spec_check_stmt(a, break_depth, continue_depth, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
        match b {
          Some(x) => {
            let _ = match spec_check_stmt(x, break_depth, continue_depth, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
          }
          None => ()
        }
      }
      SWhile(c, body) => {
        let _ = match spec_check_expr(c, break_depth, continue_depth, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
        let _ = match spec_check_stmt(body, break_depth + 1, continue_depth + 1, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      }
      SDoWhile(body, c) => {
        let _ = match spec_check_stmt(body, break_depth + 1, continue_depth + 1, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
        let _ = match spec_check_expr(c, break_depth, continue_depth, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      }
      SFor(init, test_expr, update, body) => {
        match init {
          Some(x) => {
            let _ = match spec_check_stmt(x, break_depth, continue_depth, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
          }
          None => ()
        }
        match test_expr {
          Some(x) => {
            let _ = match spec_check_expr(x, break_depth, continue_depth, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
          }
          None => ()
        }
        match update {
          Some(x) => {
            let _ = match spec_check_expr(x, break_depth, continue_depth, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
          }
          None => ()
        }
        let _ = match spec_check_stmt(body, break_depth + 1, continue_depth + 1, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      }
      SForIn(_, _, rhs, body, _) => {
        let _ = match spec_check_expr(rhs, break_depth, continue_depth, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
        let _ = match spec_check_stmt(body, break_depth + 1, continue_depth + 1, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      }
      SReturn(x) => {
        match x {
          Some(v) => {
            let _ = match spec_check_expr(v, break_depth, continue_depth, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
          }
          None => ()
        }
      }
      SThrow(x) => {
        let _ = match spec_check_expr(x, break_depth, continue_depth, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      }
      SBreak(label) => {
        let _ = match spec_check_label(label, false, break_depth, continue_depth, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      }
      SContinue(label) => {
        let _ = match spec_check_label(label, true, break_depth, continue_depth, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      }
      STry(body, catch_clause, fin) => {
        let _ = match spec_check_stmts(body, break_depth, continue_depth, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
        match catch_clause {
          Some((_, cbody)) => {
            let _ = match spec_check_stmts(cbody, break_depth, continue_depth, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
          }
          None => ()
        }
        match fin {
          Some(fbody) => {
            let _ = match spec_check_stmts(fbody, break_depth, continue_depth, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
          }
          None => ()
        }
      }
      SSwitch(disc, cases) => {
        let _ = match spec_check_expr(disc, break_depth, continue_depth, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
        let mut c = 0
        while c < cases.length() {
          let (case_test, body) = cases[c]
          match case_test {
            Some(x) => {
              let _ = match spec_check_expr(x, break_depth + 1, continue_depth, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
            }
            None => ()
          }
          // A switch is breakable but not an iteration statement.
          let _ = match spec_check_stmts(body, break_depth + 1, continue_depth, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
          c = c + 1
        }
      }
      SFunc(_, _, body, _) => {
        let _ = match spec_check_stmts(body, 0, 0, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      }
      SClass(name, super_e, elems) => {
        if array_has(declared, name) {
          return Err("SyntaxError: Identifier " + name + " has already been declared")
        }
        declared.push(name)
        let _ = match spec_check_expr(EClass(Some(name), super_e, elems), 0, 0, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      }
      SLabel(_, body) => {
        let _ = match spec_check_stmt(body, break_depth, continue_depth, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      }
    }
    i = i + 1
  }
  Ok(())
}

/// Clause 8 entry point, called by `parse_program` after the parse tree is built.
pub fn spec_static_check(stmts : Array[Stmt]) -> Result[Unit, String] {
  let labels : Array[String] = []
  let iters : Array[String] = []
  let _ = match spec_collect_labels_from_stmts(stmts, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
  spec_check_stmts(stmts, 0, 0, labels, iters)
}
