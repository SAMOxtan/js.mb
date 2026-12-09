/// ECMA-262 17th edition, clauses 13.1.7 / 13.2.13 / 13.15.2 / 14.13.13.
///
/// Completion-aware statement evaluation. This is the single place where a
/// StatementList's completion value is computed: `exec_stmt` (interp.mbt)
/// delegates here for statements that carry a value, and `eval_stmt_comp`
/// delegates back to `exec_stmt` for pure control-flow statements. There is
/// exactly one implementation of each statement's control-flow semantics.

/// 14.2.1 / 16.1.4: FunctionDeclarations are instantiated in the current
/// Environment Record before the StatementList is evaluated. Shared by this
/// layer and `exec_block` so hoisting has one rule, not two.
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
/// Note the direction: the *previous* value fills an empty current record, so
/// `1; var q = 9;` evaluates to 1, not to undefined or 9.
fn eval_stmt_list_comp(rt : RT, env : Int, this_v : Value, stmts : Array[Stmt]) -> Comp {
  // 13.2.13 BlockDeclarationInstantiation before hoisting/evaluation.
  create_lexical_bindings(rt, env, stmts)
  hoist_func_decls(rt, env, stmts)
  let mut sl = empty_c(CNormal, "")
  let mut i = 0
  while i < stmts.length() {
    let s = eval_stmt_comp(rt, env, this_v, stmts[i])
    if is_abrupt(s) { return s }
    sl = update_empty(s, comp_value(sl))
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
///   1. Let B be Evaluation of Block.
///   2. If B.[[Type]] is throw, let C be CatchClauseEvaluation; else C = B.
///   3. Let F be Evaluation of Finally (empty normal if absent).
///   4. If F.[[Type]] is normal, set F to C.
///   5. Return UpdateEmpty(F, undefined).
/// A `finally` block with a value does NOT override the try/catch value;
/// only an abrupt finally completion does (verified against Node).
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

fn unit_result_to_comp(r : Result[Unit, Flow]) -> Comp {
  match r {
    Ok(_) => empty_c(CNormal, "")
    Err(f) => comp_of_flow(f)
  }
}

/// Statement evaluation with a Completion Record. Statements that carry a
/// completion value are implemented here; pure control-flow statements are
/// delegated to `exec_stmt` and produce an empty normal completion (their
/// value is deliberately empty, which UpdateEmpty fills from the previous
/// statement -- exactly the 13.1.7 rule).
fn eval_stmt_comp(rt : RT, env : Int, this_v : Value, s : Stmt) -> Comp {
  match s {
    SEmpty | SDebugger => empty_c(CNormal, "")
    SExpr(e) => comp_of_result(eval_expr(rt, env, this_v, e))
    SBlock(stmts) => eval_block_comp(rt, env, this_v, stmts)
    SIf(c, a, b) => {
      match eval_expr(rt, env, this_v, c) {
        Ok(cv) => {
          if to_boolean(cv, rt) {
            eval_stmt_comp(rt, env, this_v, a)
          } else {
            match b {
              Some(x) => eval_stmt_comp(rt, env, this_v, x)
              None => empty_c(CNormal, "")
            }
          }
        }
        Err(f) => comp_of_flow(f)
      }
    }
    STry(body, cc, fin) => eval_try_comp(rt, env, this_v, body, cc, fin)
    SLabel(label, inner) => {
      // 14.13.13 LabelledStatement Evaluation: a break/continue targeting
      // this label becomes a normal completion carrying its [[Value]].
      let r = eval_stmt_comp(rt, env, this_v, inner)
      match r.kind {
        CBreak => {
          if r.target == label { update_empty(normal_c(comp_value(r)), VUndefined) }
          else { r }
        }
        CContinue => {
          if r.target == label { update_empty(normal_c(comp_value(r)), VUndefined) }
          else { r }
        }
        _ => r
      }
    }
    _ => unit_result_to_comp(exec_stmt(rt, env, this_v, s))
  }
}
