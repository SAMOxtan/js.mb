/// ECMA-262 17th edition, clauses 13-14: Runtime Semantics for Statements.
///
/// This is the SINGLE owner of statement semantics. Every statement returns
/// a 6.2.4 Completion Record. There is no second Result-shaped statement
/// evaluator: expression evaluation lives in interp.mbt, binding operations
/// in envrec.mbt, Reference operations in reference.mbt, and descriptor
/// conversion in descriptor.mbt. The only recursion between the two files
/// is the intentional statement/expression mutual call (function bodies,
/// class static blocks), which is a call, not a duplicate implementation.

/// 14.2.1 / 16.1.4: FunctionDeclarations are instantiated in the current
/// Environment Record before the StatementList is evaluated.
fn hoist_func_decls(rt : RT, env : Int, stmts : Array[Stmt]) -> Unit {
  let mut i = 0
  while i < stmts.length() {
    match stmts[i] {
      SFunc(n, params, body, is_async) => {
        let f = make_func(rt, n, params, body, env, false, is_async, VUndefined, "")
        rt.envs[env].vars[n] = f
      }
      _ => ()
    }
    i = i + 1
  }
}

/// 13.1.7 StatementList : StatementList StatementListItem
///   3. If s is an abrupt completion, return Completion(s).
///   4. Return Completion(UpdateEmpty(s, sl.[[Value]])).
/// The *previous* value fills an empty current record, so `1; var q = 9;`
/// evaluates to 1, while `1; while(false){}` evaluates to undefined
/// (a loop returns its accumulated V, which is a non-empty value).
fn eval_stmt_list_comp(rt : RT, env : Int, this_v : Value, stmts : Array[Stmt]) -> Comp {
  // 13.2.13 BlockDeclarationInstantiation before hoisting/evaluation.
  create_lexical_bindings(rt, env, stmts)
  hoist_func_decls(rt, env, stmts)
  let mut sl = empty_c(CNormal, "")
  let mut i = 0
  while i < stmts.length() {
    let s = eval_stmt_comp(rt, env, this_v, stmts[i])
    // 13.1.7 step 3 applies UpdateEmpty to ABRUPT completions too: a
    // `break` after a valued statement carries the StatementList's value
    // onward (6.2.4.4 has no [[Type]] special case). This is what makes
    // `L: for (...) { i; break L; }` evaluate to the last loop value.
    let filled = update_empty(s, comp_value(sl))
    if is_abrupt(filled) { return filled }
    sl = filled
    i = i + 1
  }
  sl
}

/// 13.2.13 Block : { StatementList } -- a new Declarative Environment Record
/// is created for the block; its completion is the StatementList's.
fn eval_block_comp(rt : RT, env : Int, this_v : Value, stmts : Array[Stmt]) -> Comp {
  let child = new_env(rt, env)
  eval_stmt_list_comp(rt, child, this_v, stmts)
}

/// 13.15.2 TryStatement : try Block Catch Finally
/// A normal `finally` does NOT override the try/catch value; only an abrupt
/// finally completion does (Node-verified).
fn eval_try_comp(rt : RT, env : Int, this_v : Value, body : Array[Stmt],
                 catch_clause : Option[(Pat, Array[Stmt])],
                 fin : Option[Array[Stmt]]) -> Comp {
  let b = eval_block_comp(rt, env, this_v, body)
  let mut c = b
  match b.kind {
    CThrow => {
      match catch_clause {
        Some((pat, cbody)) => {
          let cenv = new_env(rt, env)
          match bind_pattern(rt, cenv, pat, comp_value(b)) {
            Ok(_) => { c = eval_block_comp(rt, cenv, this_v, cbody) }
            Err(f) => return comp_of_flow(f)
          }
        }
        None => ()
      }
    }
    _ => ()
  }
  let mut f = empty_c(CNormal, "")
  match fin {
    Some(fbody) => { f = eval_block_comp(rt, env, this_v, fbody) }
    None => ()
  }
  let res = match f.kind {
    CNormal => c
    _ => f
  }
  update_empty(res, VUndefined)
}

/// 13.7.1.7 / 14.12.2: apply one iteration's statement completion to the
/// loop's accumulated value V. `Ok(newV)` means the loop continues;
/// `Err(completion)` means the statement was abrupt and the caller must
/// return that completion (already UpdateEmpty-filled with V).
fn loop_iter(c : Comp, v : Value, label : String) -> Result[Value, Comp] {
  let next = if is_empty_value(c) { v } else { comp_value(c) }
  match c.kind {
    CNormal => Ok(next)
    CContinue => {
      if c.target.length() == 0 || c.target == label { Ok(next) }
      else { Err(c) }
    }
    CBreak => {
      // `next` includes the current statement's accumulated value; using
      // the loop's older `v` here would drop `{ 8; break; }` down to
      // undefined (14.12.2 CaseBlockEvaluation).
      if c.target.length() == 0 { Err(normal_c(next)) }
      else if c.target == label { Err(update_empty(c, next)) }
      else { Err(c) }
    }
    _ => Err(c)
  }
}

fn expr_comp(rt : RT, env : Int, this_v : Value, e : Expr) -> Result[Value, Comp] {
  match eval_expr(rt, env, this_v, e) {
    Ok(v) => Ok(v)
    Err(f) => Err(comp_of_flow(f))
  }
}

/// 14.7.3.2 WhileLoopEvaluation.
fn eval_while_comp(rt : RT, env : Int, this_v : Value, c : Expr,
                   body : Stmt, label : String) -> Comp {
  let mut v = VUndefined
  let mut hops = 0
  while hops < 100000 {
    let cv = match expr_comp(rt, env, this_v, c) { Ok(x) => x; Err(out) => return out }
    if to_boolean(cv, rt) == false { return normal_c(v) }
    let s = eval_stmt_comp(rt, env, this_v, body)
    match loop_iter(s, v, label) {
      Ok(nv) => v = nv
      Err(out) => return out
    }
    hops = hops + 1
  }
  normal_c(v)
}

/// 14.7.2.2 DoWhileLoopEvaluation.
fn eval_do_while_comp(rt : RT, env : Int, this_v : Value, body : Stmt,
                      c : Expr, label : String) -> Comp {
  let mut v = VUndefined
  let mut hops = 0
  while hops < 100000 {
    let s = eval_stmt_comp(rt, env, this_v, body)
    match loop_iter(s, v, label) {
      Ok(nv) => v = nv
      Err(out) => return out
    }
    let cv = match expr_comp(rt, env, this_v, c) { Ok(x) => x; Err(out) => return out }
    if to_boolean(cv, rt) == false { return normal_c(v) }
    hops = hops + 1
  }
  normal_c(v)
}

/// 14.7.4.2 ForLoopEvaluation. The loop environment is created once; the
/// per-iteration CreatePerIterationEnvironment for `let` bindings is a
/// documented limitation (COMPAT.md).
fn eval_for_comp(rt : RT, env : Int, this_v : Value,
                 init : Option[Stmt], test_expr : Option[Expr], update : Option[Expr],
                 body : Stmt, label : String) -> Comp {
  let loop_env = new_env(rt, env)
  match init {
    Some(x) => {
      let c = eval_stmt_comp(rt, loop_env, this_v, x)
      if is_abrupt(c) { return c }
    }
    None => ()
  }
  let mut v = VUndefined
  let mut hops = 0
  while hops < 100000 {
    match test_expr {
      Some(t) => {
        let tv = match expr_comp(rt, loop_env, this_v, t) { Ok(x) => x; Err(out) => return out }
        if to_boolean(tv, rt) == false { return normal_c(v) }
      }
      None => ()
    }
    let s = eval_stmt_comp(rt, loop_env, this_v, body)
    match loop_iter(s, v, label) {
      Ok(nv) => v = nv
      Err(out) => return out
    }
    match update {
      Some(u) => {
        match expr_comp(rt, loop_env, this_v, u) { Ok(_) => (); Err(out) => return out }
      }
      None => ()
    }
    hops = hops + 1
  }
  normal_c(v)
}

/// 14.7.5.2 ForIn/OfHeadEvaluation is reduced to Array/String/own-keys
/// enumeration (see COMPAT.md); V accumulation follows 13.7.1.7.
fn eval_for_in_comp(rt : RT, env : Int, this_v : Value,
                    _k : VarKind, pat : Pat, rhs : Expr, body : Stmt,
                    is_of : Bool, label : String) -> Comp {
  let rv = match expr_comp(rt, env, this_v, rhs) { Ok(x) => x; Err(out) => return out }
  let keys : Array[Value] = []
  if is_of {
    if is_array(rt, rv) {
      let ae = array_elems(rt, rv)
      let mut i = 0
      while i < ae.length() {
        keys.push(ae[i])
        i = i + 1
      }
    } else {
      let s = to_string(rv, rt)
      let mut i = 0
      while i < s.length() {
        keys.push(VStr(slice_str(s, i, i + 1)))
        i = i + 1
      }
    }
  } else {
    let ks = own_keys(rt, obj_id_of(rv))
    let mut i = 0
    while i < ks.length() {
      keys.push(VStr(ks[i]))
      i = i + 1
    }
  }
  let loop_env = new_env(rt, env)
  let mut v = VUndefined
  let mut j = 0
  while j < keys.length() {
    match bind_pattern(rt, loop_env, pat, keys[j]) {
      Ok(_) => ()
      Err(f) => return comp_of_flow(f)
    }
    let s = eval_stmt_comp(rt, loop_env, this_v, body)
    match loop_iter(s, v, label) {
      Ok(nv) => v = nv
      Err(out) => return out
    }
    j = j + 1
  }
  normal_c(v)
}

/// 14.12.2 CaseBlockEvaluation with V accumulation; 14.12.3 returns
/// UpdateEmpty(blockResult, undefined), i.e. a non-empty undefined when no
/// case body produced a value.
fn eval_switch_comp(rt : RT, env : Int, this_v : Value, disc : Expr,
                    cases : Array[(Option[Expr], Array[Stmt])],
                    label : String) -> Comp {
  let dv = match expr_comp(rt, env, this_v, disc) { Ok(x) => x; Err(out) => return out }
  let mut start = -1
  let mut i = 0
  while i < cases.length() {
    let (ce, _) = cases[i]
    match ce {
      Some(x) => {
        let cv = match expr_comp(rt, env, this_v, x) { Ok(y) => y; Err(out) => return out }
        if strict_eq(dv, cv) {
          start = i
          break
        }
      }
      None => ()
    }
    i = i + 1
  }
  if start < 0 {
    let mut d = 0
    while d < cases.length() {
      let (ce, _) = cases[d]
      match ce {
        None => {
          start = d
          break
        }
        Some(_) => ()
      }
      d = d + 1
    }
  }
  if start < 0 { return normal_c(VUndefined) }
  let switch_env = new_env(rt, env)
  let mut v = VUndefined
  let mut j = start
  while j < cases.length() {
    let (_, body) = cases[j]
    let s = eval_block_comp(rt, switch_env, this_v, body)
    match loop_iter(s, v, label) {
      Ok(nv) => v = nv
      Err(out) => return out
    }
    j = j + 1
  }
  normal_c(v)
}

/// Statement evaluation. Every arm produces a Completion Record; there is no
/// delegation to a second statement evaluator.
fn eval_stmt_comp(rt : RT, env : Int, this_v : Value, s : Stmt) -> Comp {
  match s {
    SEmpty | SDebugger => empty_c(CNormal, "")
    SExpr(e) => comp_of_result(eval_expr(rt, env, this_v, e))
    SVar(k, decls) => {
      // 8.2.6: `var` binds in the nearest Function/Global Environment;
      // `let`/`const` stay in the current (block) environment.
      let target = if k is KVar { var_target_env(rt, env) } else { env }
      let mut i = 0
      while i < decls.length() {
        let (pat, init) = decls[i]
        let v = match init {
          Some(x) => {
            let raw = match expr_comp(rt, env, this_v, x) { Ok(y) => y; Err(out) => return out }
            // 8.4.5 NamedEvaluation for `let/const/var f = function(){}`.
            if spec_is_anonymous_function_definition(x) {
              let nm = match pat {
                PatIdent(n) => n
                _ => ""
              }
              named_evaluation(rt, raw, nm)
            } else { raw }
          }
          None => VUndefined
        }
        match bind_pattern(rt, target, pat, v) {
          Ok(_) => ()
          Err(f) => return comp_of_flow(f)
        }
        // 8.2.3 IsConstantDeclaration / 9.1.1.1.3 CreateImmutableBinding.
        if spec_is_constant_declaration(s) { spec_mark_const(rt, target, pat) }
        i = i + 1
      }
      empty_c(CNormal, "")
    }
    SBlock(stmts) => eval_block_comp(rt, env, this_v, stmts)
    SIf(c, a, b) => {
      let cv = match expr_comp(rt, env, this_v, c) { Ok(x) => x; Err(out) => return out }
      if to_boolean(cv, rt) {
        eval_stmt_comp(rt, env, this_v, a)
      } else {
        match b {
          Some(x) => eval_stmt_comp(rt, env, this_v, x)
          // 14.3.3: the no-else branch is NormalCompletion(undefined),
          // a NON-empty value that replaces the previous statement's value.
          None => normal_c(VUndefined)
        }
      }
    }
    SWhile(c, body) => eval_while_comp(rt, env, this_v, c, body, "")
    SDoWhile(body, c) => eval_do_while_comp(rt, env, this_v, body, c, "")
    SFor(init, test_expr, update, body) =>
      eval_for_comp(rt, env, this_v, init, test_expr, update, body, "")
    SForIn(k, pat, rhs, body, is_of) =>
      eval_for_in_comp(rt, env, this_v, k, pat, rhs, body, is_of, "")
    SReturn(e) => {
      match e {
        Some(x) => match expr_comp(rt, env, this_v, x) {
          Ok(v) => return_c(v)
          Err(out) => out
        }
        None => return_c(VUndefined)
      }
    }
    SBreak(l) => break_c(match l { Some(x) => x; None => "" })
    SContinue(l) => continue_c(match l { Some(x) => x; None => "" })
    SThrow(e) => match expr_comp(rt, env, this_v, e) {
      Ok(v) => throw_c(v)
      Err(out) => out
    }
    STry(body, cc, fin) => eval_try_comp(rt, env, this_v, body, cc, fin)
    SSwitch(disc, cases) => eval_switch_comp(rt, env, this_v, disc, cases, "")
    SFunc(n, params, body, is_async) => {
      let f = make_func(rt, n, params, body, env, false, is_async, VUndefined, "")
      rt.envs[env].vars[n] = f
      empty_c(CNormal, "")
    }
    SClass(n, parent, elems) => {
      let c = match make_class(rt, env, this_v, Some(n), parent, elems) {
        Ok(v) => v
        Err(f) => return comp_of_flow(f)
      }
      rt.envs[env].vars[n] = c
      // 15.7: class bindings are lexically scoped and TDZ-protected.
      env_clear_tdz_name(rt, env, n)
      empty_c(CNormal, "")
    }
    SLabel(label, inner) => {
      // 14.13.13: pass the label set down to iteration statements so
      // `continue L` / `break L` are consumed by the loop, not by the label.
      let r = match inner {
        SWhile(c, body) => eval_while_comp(rt, env, this_v, c, body, label)
        SDoWhile(body, c) => eval_do_while_comp(rt, env, this_v, body, c, label)
        SFor(init, test_expr, update, body) =>
          eval_for_comp(rt, env, this_v, init, test_expr, update, body, label)
        SForIn(k, pat, rhs, body, is_of) =>
          eval_for_in_comp(rt, env, this_v, k, pat, rhs, body, is_of, label)
        SSwitch(disc, cases) => eval_switch_comp(rt, env, this_v, disc, cases, label)
        _ => eval_stmt_comp(rt, env, this_v, inner)
      }
      match r.kind {
        CBreak => if r.target == label { normal_c(comp_value(r)) } else { r }
        CContinue => if r.target == label { normal_c(comp_value(r)) } else { r }
        _ => r
      }
    }
  }
}
