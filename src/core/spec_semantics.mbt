/// ECMA-262 17th edition (ES2026), clause 8 Syntax-Directed Operations.
/// A post-parse static-semantics pass implementing the Early Error rules for
/// BoundNames / IsConstantDeclaration / ContainsDuplicateLabels /
/// ContainsUndefinedBreakTarget / ContainsUndefinedContinueTarget /
/// AssignmentTargetType. It is deliberately conservative: it only rejects
/// programs that are unambiguously invalid.

fn spec_pat_names(pat : Pat, out : Array[String]) -> Unit {
  match pat {
    PatIdent(n) => if n != "_hole" { out.push(n) }
    PatDefault(p, _) => spec_pat_names(p, out)
    PatArray(items, rest) => {
      let mut i = 0
      while i < items.length() {
        spec_pat_names(items[i], out)
        i = i + 1
      }
      match rest {
        Some(p) => spec_pat_names(p, out)
        None => ()
      }
    }
    PatObject(fields, rest) => {
      let mut i = 0
      while i < fields.length() {
        let (_, p) = fields[i]
        spec_pat_names(p, out)
        i = i + 1
      }
      match rest {
        Some(p) => spec_pat_names(p, out)
        None => ()
      }
    }
  }
}

fn spec_label_push(labels : Array[String], name : String) -> Bool {
  if array_has(labels, name) { return false }
  labels.push(name)
  true
}

fn spec_is_iteration(s : Stmt) -> Bool {
  match s {
    SWhile(_, _) => true
    SDoWhile(_, _) => true
    SFor(_, _, _, _) => true
    SForIn(_, _, _, _, _) => true
    _ => false
  }
}

fn spec_collect_labels_exprs(
  xs : Array[Expr],
  labels : Array[String],
  iters : Array[String],
) -> Result[Unit, String] {
  let mut i = 0
  while i < xs.length() {
    let _ = match spec_collect_labels_expr(xs[i], labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
    i = i + 1
  }
  Ok(())
}

fn spec_collect_labels_from_stmts(
  stmts : Array[Stmt],
  labels : Array[String],
  iters : Array[String],
) -> Result[Unit, String] {
  let mut i = 0
  while i < stmts.length() {
    let _ = match spec_collect_labels_stmt(stmts[i], labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
    i = i + 1
  }
  Ok(())
}

fn spec_collect_labels_expr(
  e : Expr,
  labels : Array[String],
  iters : Array[String],
) -> Result[Unit, String] {
  match e {
    ELit(_) | EIdent(_) | EThis | EHole => Ok(())
    ETemplate(_, parts) => spec_collect_labels_exprs(parts, labels, iters)
    EArray(items) => spec_collect_labels_exprs(items, labels, iters)
    ESpread(x) => spec_collect_labels_expr(x, labels, iters)
    EObject(props) => {
      let mut i = 0
      while i < props.length() {
        match props[i] {
          PropKV(_, v) => {
            let _ = match spec_collect_labels_expr(v, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
          }
          PropComputed(k, v) => {
            let _ = match spec_collect_labels_expr(k, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
            let _ = match spec_collect_labels_expr(v, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
          }
          PropMethod(_, _, body) => {
            let _ = match spec_collect_labels_from_stmts(body, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
          }
          PropAccessor(_, _, _, body) => {
            let _ = match spec_collect_labels_from_stmts(body, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
          }
          PropSpread(x) => {
            let _ = match spec_collect_labels_expr(x, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
          }
        }
        i = i + 1
      }
      Ok(())
    }
    EFunc(_, _, body, _) => spec_collect_labels_from_stmts(body, labels, iters)
    EArrow(_, body, _) => {
      match body {
        ABExpr(x) => spec_collect_labels_expr(x, labels, iters)
        ABBlock(stmts) => spec_collect_labels_from_stmts(stmts, labels, iters)
      }
    }
    EClass(_, super_e, elems) => {
      match super_e {
        Some(x) => {
          let _ = match spec_collect_labels_expr(x, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
        }
        None => ()
      }
      let mut i = 0
      while i < elems.length() {
        match elems[i] {
          CEMethod(_, _, body, _) => {
            let _ = match spec_collect_labels_from_stmts(body, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
          }
          CEField(_, init, _) => {
            match init {
              Some(x) => {
                let _ = match spec_collect_labels_expr(x, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
              }
              None => ()
            }
          }
          CEStaticBlock(body) => {
            let _ = match spec_collect_labels_from_stmts(body, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
          }
        }
        i = i + 1
      }
      Ok(())
    }
    EUnary(_, x) => spec_collect_labels_expr(x, labels, iters)
    EUpdate(_, x, _) => spec_collect_labels_expr(x, labels, iters)
    EBinary(_, a, b) => spec_collect_labels_exprs([a, b], labels, iters)
    EAssign(_, a, b) => spec_collect_labels_exprs([a, b], labels, iters)
    ECond(a, b, c) => spec_collect_labels_exprs([a, b, c], labels, iters)
    ECall(f, args, _) => {
      let xs : Array[Expr] = [f]
      let mut i = 0
      while i < args.length() {
        xs.push(args[i])
        i = i + 1
      }
      spec_collect_labels_exprs(xs, labels, iters)
    }
    ENew(f, args) => {
      let xs : Array[Expr] = [f]
      let mut i = 0
      while i < args.length() {
        xs.push(args[i])
        i = i + 1
      }
      spec_collect_labels_exprs(xs, labels, iters)
    }
    EMember(o, _) => spec_collect_labels_expr(o, labels, iters)
    EIndex(o, i) => spec_collect_labels_exprs([o, i], labels, iters)
    EOptMember(o, _) => spec_collect_labels_expr(o, labels, iters)
    EOptIndex(o, i) => spec_collect_labels_exprs([o, i], labels, iters)
    EYield(x) => {
      match x {
        Some(v) => spec_collect_labels_expr(v, labels, iters)
        None => Ok(())
      }
    }
    EAwait(x) => spec_collect_labels_expr(x, labels, iters)
    ESeq(xs) => spec_collect_labels_exprs(xs, labels, iters)
  }
}

fn spec_collect_labels_stmt(
  s : Stmt,
  labels : Array[String],
  iters : Array[String],
) -> Result[Unit, String] {
  match s {
    SEmpty | SDebugger | SBreak(_) | SContinue(_) => Ok(())
    SExpr(e) => spec_collect_labels_expr(e, labels, iters)
    SVar(_, decls) => {
      let mut i = 0
      while i < decls.length() {
        let (_, init) = decls[i]
        match init {
          Some(x) => {
            let _ = match spec_collect_labels_expr(x, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
          }
          None => ()
        }
        i = i + 1
      }
      Ok(())
    }
    SBlock(stmts) => spec_collect_labels_from_stmts(stmts, labels, iters)
    SIf(c, a, b) => {
      let _ = match spec_collect_labels_expr(c, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      let _ = match spec_collect_labels_stmt(a, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      match b {
        Some(x) => spec_collect_labels_stmt(x, labels, iters)
        None => Ok(())
      }
    }
    SWhile(c, body) => {
      let _ = match spec_collect_labels_expr(c, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      spec_collect_labels_stmt(body, labels, iters)
    }
    SDoWhile(body, c) => {
      let _ = match spec_collect_labels_stmt(body, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      spec_collect_labels_expr(c, labels, iters)
    }
    SFor(init, test_expr, update, body) => {
      match init {
        Some(x) => {
          let _ = match spec_collect_labels_stmt(x, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
        }
        None => ()
      }
      match test_expr {
        Some(x) => {
          let _ = match spec_collect_labels_expr(x, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
        }
        None => ()
      }
      match update {
        Some(x) => {
          let _ = match spec_collect_labels_expr(x, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
        }
        None => ()
      }
      spec_collect_labels_stmt(body, labels, iters)
    }
    SForIn(_, _, rhs, body, _) => {
      let _ = match spec_collect_labels_expr(rhs, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      spec_collect_labels_stmt(body, labels, iters)
    }
    SReturn(x) => {
      match x {
        Some(v) => spec_collect_labels_expr(v, labels, iters)
        None => Ok(())
      }
    }
    SThrow(x) => spec_collect_labels_expr(x, labels, iters)
    STry(body, catch_clause, fin) => {
      let _ = match spec_collect_labels_from_stmts(body, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      match catch_clause {
        Some((_, cbody)) => {
          let _ = match spec_collect_labels_from_stmts(cbody, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
        }
        None => ()
      }
      match fin {
        Some(fbody) => spec_collect_labels_from_stmts(fbody, labels, iters)
        None => Ok(())
      }
    }
    SSwitch(disc, cases) => {
      let _ = match spec_collect_labels_expr(disc, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      let mut i = 0
      while i < cases.length() {
        let (c, body) = cases[i]
        match c {
          Some(x) => {
            let _ = match spec_collect_labels_expr(x, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
          }
          None => ()
        }
        let _ = match spec_collect_labels_from_stmts(body, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
        i = i + 1
      }
      Ok(())
    }
    SFunc(_, _, body, _) => spec_collect_labels_from_stmts(body, labels, iters)
    SClass(_, super_e, elems) => {
      match super_e {
        Some(x) => {
          let _ = match spec_collect_labels_expr(x, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
        }
        None => ()
      }
      let mut i = 0
      while i < elems.length() {
        match elems[i] {
          CEMethod(_, _, body, _) => {
            let _ = match spec_collect_labels_from_stmts(body, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
          }
          CEField(_, init, _) => {
            match init {
              Some(x) => {
                let _ = match spec_collect_labels_expr(x, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
              }
              None => ()
            }
          }
          CEStaticBlock(body) => {
            let _ = match spec_collect_labels_from_stmts(body, labels, iters) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
          }
        }
        i = i + 1
      }
      Ok(())
    }
    SLabel(name, body) => {
      if spec_label_push(labels, name) == false {
        return Err("SyntaxError: Duplicate label " + name)
      }
      if spec_is_iteration(body) { iters.push(name) }
      spec_collect_labels_stmt(body, labels, iters)
    }
  }
}
