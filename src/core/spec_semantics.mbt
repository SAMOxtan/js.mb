///|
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

///|
/// 14.5: a duplicate label is an Early Error only when the two
/// LabeledStatements are NESTED. Sibling labels with the same name are
/// legal. `labels` is a flat set of ALL labels in the program (used later
/// by spec_check_stmts to validate break/continue targets), so the
/// nesting relationship needs its own stack.
let spec_label_nest_stack : Array[String] = []

///|
fn spec_is_iteration(s : Stmt) -> Bool {
  match s {
    // 14.13: consecutive labels share their statement, so `a: b: for(...)`
    // makes BOTH names valid iteration targets for `continue`.
    SLabel(_, body) => spec_is_iteration(body)
    SWhile(_, _) => true
    SDoWhile(_, _) => true
    SFor(_, _, _, _) => true
    SForIn(_, _, _, _, _)
    | SForAwaitOf(_, _, _, _)
    | SForAwaitAssign(_, _, _)
    | SForInAssign(_, _, _, _) => true
    _ => false
  }
}

///|
fn spec_collect_labels_exprs(
  xs : Array[Expr],
  labels : Array[String],
  iters : Array[String],
) -> Result[Unit, String] {
  let mut i = 0
  while i < xs.length() {
    let _ = match spec_collect_labels_expr(xs[i], labels, iters) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    i = i + 1
  }
  Ok(())
}

///|
fn spec_collect_labels_from_stmts(
  stmts : Array[Stmt],
  labels : Array[String],
  iters : Array[String],
) -> Result[Unit, String] {
  let mut i = 0
  while i < stmts.length() {
    let _ = match spec_collect_labels_stmt(stmts[i], labels, iters) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    i = i + 1
  }
  Ok(())
}

///|
fn spec_collect_labels_expr(
  e : Expr,
  labels : Array[String],
  iters : Array[String],
) -> Result[Unit, String] {
  match e {
    ELit(_) | EIdent(_) | EThis | EHole => Ok(())
    ETemplate(_, parts) => spec_collect_labels_exprs(parts, labels, iters)
    ETaggedTemplate(tag, _, _, parts, _) => {
      let _ = match spec_collect_labels_expr(tag, labels, iters) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      spec_collect_labels_exprs(parts, labels, iters)
    }
    EArray(items) => spec_collect_labels_exprs(items, labels, iters)
    ESpread(x) => spec_collect_labels_expr(x, labels, iters)
    EObject(props) => {
      let mut i = 0
      while i < props.length() {
        match props[i] {
          PropKV(_, v) => {
            let _ = match spec_collect_labels_expr(v, labels, iters) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
          }
          PropComputed(k, v) => {
            let _ = match spec_collect_labels_expr(k, labels, iters) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
            let _ = match spec_collect_labels_expr(v, labels, iters) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
          }
          PropMethod(_, _, body, _) => {
            let _ = match spec_collect_labels_from_stmts(body, labels, iters) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
          }
          PropAccessor(_, _, _, body) => {
            let _ = match spec_collect_labels_from_stmts(body, labels, iters) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
          }
          PropComputedAccessor(_, _, _, body) => {
            let _ = match spec_collect_labels_from_stmts(body, labels, iters) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
          }
          PropComputedMethod(_, _, body, _) => {
            let _ = match spec_collect_labels_from_stmts(body, labels, iters) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
          }
          PropSpread(x) => {
            let _ = match spec_collect_labels_expr(x, labels, iters) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
          }
        }
        i = i + 1
      }
      Ok(())
    }
    EFunc(_, _, body, _, _) =>
      spec_collect_labels_from_stmts(body, labels, iters)
    EArrow(_, body, _) =>
      match body {
        ABExpr(x) => spec_collect_labels_expr(x, labels, iters)
        ABBlock(stmts) => spec_collect_labels_from_stmts(stmts, labels, iters)
      }
    EClass(_, super_e, elems) => {
      match super_e {
        Some(x) => {
          let _ = match spec_collect_labels_expr(x, labels, iters) {
            Ok(__jsmb_v) => __jsmb_v
            Err(__jsmb_e) => return Err(__jsmb_e)
          }
        }
        None => ()
      }
      let mut i = 0
      while i < elems.length() {
        match elems[i] {
          CEMethod(_, _, body, _, _) => {
            let _ = match spec_collect_labels_from_stmts(body, labels, iters) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
          }
          CEAccessor(_, _, _, body, _) => {
            let _ = match spec_collect_labels_from_stmts(body, labels, iters) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
          }
          CEField(_, init, _) =>
            match init {
              Some(x) => {
                let _ = match spec_collect_labels_expr(x, labels, iters) {
                  Ok(__jsmb_v) => __jsmb_v
                  Err(__jsmb_e) => return Err(__jsmb_e)
                }
              }
              None => ()
            }
          CEStaticBlock(body) => {
            let _ = match spec_collect_labels_from_stmts(body, labels, iters) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
          }
          CEDecoratorList(ds) => {
            let _ = match spec_collect_labels_exprs(ds, labels, iters) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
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
    EImportCall(x, opts, _) =>
      match opts {
        Some(o) => spec_collect_labels_exprs([x, o], labels, iters)
        None => spec_collect_labels_expr(x, labels, iters)
      }
    EImportMeta => Ok(())
    ENewTarget => Ok(())
    EFieldInit(x, _) => spec_collect_labels_expr(x, labels, iters)
    EYieldStar(x) => spec_collect_labels_expr(x, labels, iters)
    EYield(x) =>
      match x {
        Some(v) => spec_collect_labels_expr(v, labels, iters)
        None => Ok(())
      }
    EAwait(x) => spec_collect_labels_expr(x, labels, iters)
    ESeq(xs) => spec_collect_labels_exprs(xs, labels, iters)
  }
}

///|
fn spec_collect_labels_stmt(
  s : Stmt,
  labels : Array[String],
  iters : Array[String],
) -> Result[Unit, String] {
  match s {
    SEmpty | SDebugger | SBreak(_) | SContinue(_) | SUsing(_, _) => Ok(())
    SExpr(e) => spec_collect_labels_expr(e, labels, iters)
    SVar(_, decls) => {
      let mut i = 0
      while i < decls.length() {
        let (_, init) = decls[i]
        match init {
          Some(x) => {
            let _ = match spec_collect_labels_expr(x, labels, iters) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
          }
          None => ()
        }
        i = i + 1
      }
      Ok(())
    }
    SBlock(stmts) => spec_collect_labels_from_stmts(stmts, labels, iters)
    SIf(c, a, b) => {
      let _ = match spec_collect_labels_expr(c, labels, iters) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      let _ = match spec_collect_labels_stmt(a, labels, iters) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      match b {
        Some(x) => spec_collect_labels_stmt(x, labels, iters)
        None => Ok(())
      }
    }
    SWhile(c, body) => {
      let _ = match spec_collect_labels_expr(c, labels, iters) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      spec_collect_labels_stmt(body, labels, iters)
    }
    SDoWhile(body, c) => {
      let _ = match spec_collect_labels_stmt(body, labels, iters) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      spec_collect_labels_expr(c, labels, iters)
    }
    SFor(init, test_expr, update, body) => {
      match init {
        Some(x) => {
          let _ = match spec_collect_labels_stmt(x, labels, iters) {
            Ok(__jsmb_v) => __jsmb_v
            Err(__jsmb_e) => return Err(__jsmb_e)
          }
        }
        None => ()
      }
      match test_expr {
        Some(x) => {
          let _ = match spec_collect_labels_expr(x, labels, iters) {
            Ok(__jsmb_v) => __jsmb_v
            Err(__jsmb_e) => return Err(__jsmb_e)
          }
        }
        None => ()
      }
      match update {
        Some(x) => {
          let _ = match spec_collect_labels_expr(x, labels, iters) {
            Ok(__jsmb_v) => __jsmb_v
            Err(__jsmb_e) => return Err(__jsmb_e)
          }
        }
        None => ()
      }
      spec_collect_labels_stmt(body, labels, iters)
    }
    SForAwaitAssign(lhs, rhs, body) => {
      let _ = match spec_collect_labels_expr(lhs, labels, iters) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      let _ = match spec_collect_labels_expr(rhs, labels, iters) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      spec_collect_labels_stmt(body, labels, iters)
    }
    SForIn(_, _, rhs, body, _) | SForAwaitOf(_, _, rhs, body) => {
      let _ = match spec_collect_labels_expr(rhs, labels, iters) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      spec_collect_labels_stmt(body, labels, iters)
    }
    SForInAssign(lhs, rhs, body, _) => {
      let _ = match spec_collect_labels_expr(lhs, labels, iters) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      let _ = match spec_collect_labels_expr(rhs, labels, iters) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      spec_collect_labels_stmt(body, labels, iters)
    }
    SReturn(x) =>
      match x {
        Some(v) => spec_collect_labels_expr(v, labels, iters)
        None => Ok(())
      }
    SThrow(x) => spec_collect_labels_expr(x, labels, iters)
    SWith(obj, body) => {
      let _ = match spec_collect_labels_expr(obj, labels, iters) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      spec_collect_labels_stmt(body, labels, iters)
    }
    STry(body, catch_clause, fin) => {
      let _ = match spec_collect_labels_from_stmts(body, labels, iters) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      match catch_clause {
        Some((_, cbody)) => {
          let _ = match spec_collect_labels_from_stmts(cbody, labels, iters) {
            Ok(__jsmb_v) => __jsmb_v
            Err(__jsmb_e) => return Err(__jsmb_e)
          }
        }
        None => ()
      }
      match fin {
        Some(fbody) => spec_collect_labels_from_stmts(fbody, labels, iters)
        None => Ok(())
      }
    }
    SSwitch(disc, cases) => {
      let _ = match spec_collect_labels_expr(disc, labels, iters) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      let mut i = 0
      while i < cases.length() {
        let (c, body) = cases[i]
        match c {
          Some(x) => {
            let _ = match spec_collect_labels_expr(x, labels, iters) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
          }
          None => ()
        }
        let _ = match spec_collect_labels_from_stmts(body, labels, iters) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        i = i + 1
      }
      Ok(())
    }
    SFunc(_, _, body, _, _) =>
      spec_collect_labels_from_stmts(body, labels, iters)
    SClass(_, super_e, elems) => {
      match super_e {
        Some(x) => {
          let _ = match spec_collect_labels_expr(x, labels, iters) {
            Ok(__jsmb_v) => __jsmb_v
            Err(__jsmb_e) => return Err(__jsmb_e)
          }
        }
        None => ()
      }
      let mut i = 0
      while i < elems.length() {
        match elems[i] {
          CEMethod(_, _, body, _, _) => {
            let _ = match spec_collect_labels_from_stmts(body, labels, iters) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
          }
          CEAccessor(_, _, _, body, _) => {
            let _ = match spec_collect_labels_from_stmts(body, labels, iters) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
          }
          CEField(_, init, _) =>
            match init {
              Some(x) => {
                let _ = match spec_collect_labels_expr(x, labels, iters) {
                  Ok(__jsmb_v) => __jsmb_v
                  Err(__jsmb_e) => return Err(__jsmb_e)
                }
              }
              None => ()
            }
          CEStaticBlock(body) => {
            let _ = match spec_collect_labels_from_stmts(body, labels, iters) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
          }
          CEDecoratorList(ds) => {
            let _ = match spec_collect_labels_exprs(ds, labels, iters) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
          }
        }
        i = i + 1
      }
      Ok(())
    }
    SLabel(name, body) => {
      if array_has(spec_label_nest_stack, name) {
        return Err("SyntaxError: Duplicate label " + name)
      }
      if array_has(labels, name) == false {
        labels.push(name)
      }
      spec_label_nest_stack.push(name)
      if spec_is_iteration(body) {
        iters.push(name)
      }
      let r = spec_collect_labels_stmt(body, labels, iters)
      let _ = spec_label_nest_stack.pop()
      r
    }
  }
}

// ---- ECMA-262 17th ed. 8.2 Scope Analysis --------------------------------
// Normative text (tc39.es/ecma262/2026/multipage/, clause 8.2):
//   "VarDeclaredNames of StatementList" recurses into Block, Catch and
//   Finally; "TopLevelVarDeclaredNames of StatementList" handles a
//   Declaration : HoistableDeclaration at Script level; neither crosses into
//   a function body. "LexicallyDeclaredNames of StatementList" collects the
//   declarations of that statement list only — a nested Block has its own
//   StatementList and is not traversed here.

///|
/// 8.2.1 SS: BoundNames of a BindingPattern.
fn spec_bound_names(pat : Pat) -> Array[String] {
  let out : Array[String] = []
  spec_pat_names(pat, out)
  out
}

///|
/// 8.2.6 SS: VarDeclaredNames. `var` is function/global scoped, so this
/// recurses through Block / If / loops / Try / Catch / Finally / Switch /
/// LabelledItem, but stops at HoistableDeclaration and ClassDeclaration.
fn spec_var_declared_names_stmts(
  stmts : Array[Stmt],
  out : Array[String],
) -> Unit {
  let mut i = 0
  while i < stmts.length() {
    spec_var_declared_names_stmt(stmts[i], out)
    i = i + 1
  }
}

///|
fn spec_var_declared_names_stmt(s : Stmt, out : Array[String]) -> Unit {
  match s {
    SVar(k, decls) =>
      if k is KVar {
        let mut j = 0
        while j < decls.length() {
          let (pat, _) = decls[j]
          spec_pat_names(pat, out)
          j = j + 1
        }
      }
    SBlock(xs) => spec_var_declared_names_stmts(xs, out)
    SIf(_, a, b) => {
      spec_var_declared_names_stmt(a, out)
      match b {
        Some(x) => spec_var_declared_names_stmt(x, out)
        None => ()
      }
    }
    SWhile(_, b) => spec_var_declared_names_stmt(b, out)
    SDoWhile(b, _) => spec_var_declared_names_stmt(b, out)
    // 8.2.6: `with ( Expression ) Statement` contributes the Statement's
    // VarDeclaredNames; the object expression declares nothing.
    SWith(_, b) => spec_var_declared_names_stmt(b, out)
    SFor(init, _, _, b) => {
      match init {
        Some(x) => spec_var_declared_names_stmt(x, out)
        None => ()
      }
      spec_var_declared_names_stmt(b, out)
    }
    SForIn(k, pat, _, b, _) | SForAwaitOf(k, pat, _, b) => {
      if k is KVar {
        spec_pat_names(pat, out)
      }
      spec_var_declared_names_stmt(b, out)
    }
    SForAwaitAssign(_, _, b) | SForInAssign(_, _, b, _) =>
      spec_var_declared_names_stmt(b, out)
    STry(body, catch_clause, fin) => {
      spec_var_declared_names_stmts(body, out)
      match catch_clause {
        Some((_, cbody)) => spec_var_declared_names_stmts(cbody, out)
        None => ()
      }
      match fin {
        Some(fbody) => spec_var_declared_names_stmts(fbody, out)
        None => ()
      }
    }
    SSwitch(_, cases) => {
      let mut i = 0
      while i < cases.length() {
        let (_, body) = cases[i]
        spec_var_declared_names_stmts(body, out)
        i = i + 1
      }
    }
    SLabel(_, body) => spec_var_declared_names_stmt(body, out)
    _ => ()
  }
}

///|
/// 8.2.4 SS: LexicallyDeclaredNames of a StatementList. `funcs_are_lexical`
/// distinguishes Script top level (8.2.11 TopLevelVarScopedDeclarations —
/// a HoistableDeclaration is var-scoped) from Block / FunctionBody (8.2.5 —
/// a HoistableDeclaration is lexically scoped). Function names are returned
/// separately so duplicate *function* declarations stay conservative.
fn spec_lexically_declared_names(
  stmts : Array[Stmt],
  lex : Array[String],
  func_names : Array[String],
  funcs_are_lexical : Bool,
) -> Unit {
  let mut i = 0
  while i < stmts.length() {
    match stmts[i] {
      SVar(k, decls) =>
        if k is KVar {
          ()
        } else {
          let mut j = 0
          while j < decls.length() {
            let (pat, _) = decls[j]
            spec_pat_names(pat, lex)
            j = j + 1
          }
        }
      SClass(name, _, _) => lex.push(name)
      SFunc(name, _, _, _, _) => if funcs_are_lexical { func_names.push(name) }
      _ => ()
    }
    i = i + 1
  }
}

///|
/// 8.2.10 SS: TopLevelVarDeclaredNames (Script level). A
/// HoistableDeclaration contributes its BoundNames; every other Statement
/// contributes its VarDeclaredNames. A labelled function declaration is
/// covered by 8.2.10's LabelledItem rule.
fn spec_top_level_var_declared_names(
  stmts : Array[Stmt],
  out : Array[String],
) -> Unit {
  let mut i = 0
  while i < stmts.length() {
    match stmts[i] {
      SFunc(name, _, _, _, _) => out.push(name)
      SLabel(_, body) =>
        match body {
          SFunc(name, _, _, _, _) => out.push(name)
          _ => spec_var_declared_names_stmt(body, out)
        }
      _ => spec_var_declared_names_stmt(stmts[i], out)
    }
    i = i + 1
  }
}

///|
/// B.3.3.3 step 1.a.ii / B.3.3.5: collect every LEXICALLY declared name in
/// a Script (let / const / class, catch parameters, for-in/of lexical
/// bindings). If one of these shadows an "anonymous" function declaration,
/// replacing it with a VariableStatement would be an Early Error, so no
/// var-scoped shadow binding is created.
fn spec_eval_lexical_blockers(stmts : Array[Stmt], out : Array[String]) -> Unit {
  let mut i = 0
  while i < stmts.length() {
    let s = stmts[i]
    match s {
      SVar(k, decls) =>
        if k is KVar {
          ()
        } else {
          let mut j = 0
          while j < decls.length() {
            let (pat, _) = decls[j]
            spec_pat_names(pat, out)
            j = j + 1
          }
        }
      SClass(n, _, _) => out.push(n)
      SBlock(xs) => spec_eval_lexical_blockers(xs, out)
      SIf(_, a, b) => {
        spec_eval_lexical_blockers([a], out)
        match b {
          Some(x) => spec_eval_lexical_blockers([x], out)
          None => ()
        }
      }
      SWhile(_, b) | SDoWhile(b, _) | SWith(_, b) =>
        spec_eval_lexical_blockers([b], out)
      SFor(init, _, _, b) => {
        match init {
          Some(x) => spec_eval_lexical_blockers([x], out)
          None => ()
        }
        spec_eval_lexical_blockers([b], out)
      }
      SForIn(_, pat, _, b, _) | SForAwaitOf(_, pat, _, b) => {
        spec_pat_names(pat, out)
        spec_eval_lexical_blockers([b], out)
      }
      SForAwaitAssign(_, _, b) | SForInAssign(_, _, b, _) =>
        spec_eval_lexical_blockers([b], out)
      STry(body, cc, fin) => {
        spec_eval_lexical_blockers(body, out)
        match cc {
          Some((pat, cbody)) => {
            // B.3.5: the exception applies ONLY when CatchParameter is
            // `CatchParameter : BindingIdentifier` (PatIdent). A destructuring
            // catch pattern (`catch ({ f })`) colliding with `var f` IS an
            // Early Error, so it must keep blocking the Annex B shadow
            // binding (*-skip-early-err-try.js family).
            match pat {
              PatIdent(_) => ()
              _ => spec_pat_names(pat, out)
            }
            spec_eval_lexical_blockers(cbody, out)
          }
          None => ()
        }
        match fin {
          Some(x) => spec_eval_lexical_blockers(x, out)
          None => ()
        }
      }
      SSwitch(_, cases) => {
        let mut j = 0
        while j < cases.length() {
          let (_, body) = cases[j]
          spec_eval_lexical_blockers(body, out)
          j = j + 1
        }
      }
      SLabel(_, b) => spec_eval_lexical_blockers([b], out)
      _ => ()
    }
    i = i + 1
  }
}

///|
/// 8.2.3 SS: IsConstantDeclaration.
fn spec_is_constant_declaration(s : Stmt) -> Bool {
  match s {
    SVar(k, _) => if k is KConst { true } else { false }
    _ => false
  }
}

// ---- 8.4 Function Name Inference -----------------------------------------

///|
/// 8.4.2 SS: IsFunctionDefinition. Parenthesised expressions are erased by
/// this parser, so no unwrapping is needed.
fn spec_is_function_definition(e : Expr) -> Bool {
  match e {
    EFunc(_, _, _, _, _) => true
    EArrow(_, _, _) => true
    EClass(_, _, _) => true
    _ => false
  }
}

///|
/// 8.4.1 SS: HasName.
fn spec_has_name(e : Expr) -> Bool {
  match e {
    EFunc(name, _, _, _, _) =>
      match name {
        Some(_) => true
        None => false
      }
    EClass(name, _, _) =>
      match name {
        Some(_) => true
        None => false
      }
    _ => false
  }
}

///|
/// 8.4.3 SS: IsAnonymousFunctionDefinition (verbatim algorithm):
///   "If IsFunctionDefinition of expr is false, return false.
///    Let hasName be HasName of expr.
///    If hasName is true, return false.
///    Return true."
fn spec_is_anonymous_function_definition(e : Expr) -> Bool {
  if spec_is_function_definition(e) == false {
    return false
  }
  if spec_has_name(e) {
    return false
  }
  true
}

///|
/// 8.2.1 SS: BoundNames of FormalParameters. Used by the FunctionBody and
/// Catch Early Errors: a parameter name may collide with a lexical
/// declaration of the body, but NOT with a `var` declaration.
fn spec_param_names(params : Array[Param], out : Array[String]) -> Unit {
  let mut i = 0
  while i < params.length() {
    match params[i] {
      PSimple(n) => out.push(n)
      PDefault(n, _) => out.push(n)
      PRest(n) => out.push(n)
      PPattern(pat) => spec_pat_names(pat, out)
      PPatternDefault(pat, _) => spec_pat_names(pat, out)
      PRestPattern(pat) => spec_pat_names(pat, out)
    }
    i = i + 1
  }
}

///|
/// B.3.3.2 / B.3.3.4: collect the BoundNames of every ordinary
/// FunctionDeclaration that sits in a Block / CaseClause / Statement
/// position (Annex B.3.2 grammar extension), so script and function
/// declaration instantiation can pre-create the var-scoped shadow
/// binding. Never descends into an SFunc body (a nested function has its
/// own variable environment).
fn spec_annexb_block_func_names(
  stmts : Array[Stmt],
  out : Array[String],
) -> Unit {
  spec_annexb_block_func_names_ex(stmts, out, [])
}

///|
/// `excl` holds the lexically declared names of every ENCLOSING
/// Block / CaseBlock / FunctionBody StatementList. B.3.3.4 step 1.a.ii:
/// replacing an inner block's `function f` with `var f` would make
/// VarDeclaredNames reach an enclosing StatementList whose
/// LexicallyDeclaredNames already contain f, producing an Early Error —
/// so that inner declaration must NOT get the var-scoped shadow binding.
fn spec_annexb_block_func_names_ex(
  stmts : Array[Stmt],
  out : Array[String],
  excl : Array[String],
) -> Unit {
  let lex : Array[String] = []
  let fnames : Array[String] = []
  spec_lexically_declared_names(stmts, lex, fnames, true)
  let child : Array[String] = []
  let mut k = 0
  while k < excl.length() {
    child.push(excl[k])
    k = k + 1
  }
  k = 0
  while k < lex.length() {
    child.push(lex[k])
    k = k + 1
  }
  k = 0
  while k < fnames.length() {
    child.push(fnames[k])
    k = k + 1
  }
  let mut i = 0
  while i < stmts.length() {
    spec_annexb_stmt_func_names_ex(stmts[i], out, excl, child)
    i = i + 1
  }
}

///|
fn spec_annexb_stmt_func_names_ex(
  s : Stmt,
  out : Array[String],
  excl : Array[String],
  child : Array[String],
) -> Unit {
  match s {
    // B.3.4: GeneratorDeclaration / AsyncFunctionDeclaration are
    // EXCLUDED from the Annex B.3.2/3.3 grammar extension; only an
    // ordinary FunctionDeclaration gets the var-scoped shadow binding.
    SFunc(n, _, _, is_async, is_gen) =>
      if is_async == false && is_gen == false && array_has(excl, n) == false {
        out.push(n)
      }
    SBlock(xs) => spec_annexb_block_func_names_ex(xs, out, child)
    SIf(_, a, b) => {
      spec_annexb_stmt_func_names_ex(a, out, excl, child)
      match b {
        Some(x) => spec_annexb_stmt_func_names_ex(x, out, excl, child)
        None => ()
      }
    }
    SWhile(_, b) | SDoWhile(b, _) | SWith(_, b) =>
      spec_annexb_stmt_func_names_ex(b, out, excl, child)
    SFor(init, _, _, b) => {
      match init {
        Some(x) => spec_annexb_stmt_func_names_ex(x, out, excl, child)
        None => ()
      }
      spec_annexb_stmt_func_names_ex(b, out, excl, child)
    }
    SForIn(_, _, _, b, _)
    | SForAwaitOf(_, _, _, b)
    | SForAwaitAssign(_, _, b)
    | SForInAssign(_, _, b, _) =>
      spec_annexb_stmt_func_names_ex(b, out, excl, child)
    SLabel(_, body) => spec_annexb_stmt_func_names_ex(body, out, excl, child)
    STry(body, c, fin) => {
      spec_annexb_block_func_names_ex(body, out, child)
      match c {
        Some((_, xs)) => spec_annexb_block_func_names_ex(xs, out, child)
        None => ()
      }
      match fin {
        Some(xs) => spec_annexb_block_func_names_ex(xs, out, child)
        None => ()
      }
    }
    SSwitch(_, cases) => {
      let mut j = 0
      while j < cases.length() {
        let (_, xs) = cases[j]
        spec_annexb_block_func_names_ex(xs, out, child)
        j = j + 1
      }
    }
    _ => ()
  }
}
