/// ECMA-262 17th edition, clauses 13-14: Runtime Semantics for Statements.
///
/// This is the SINGLE owner of statement semantics. Every statement returns
/// a 6.2.4 Completion Record. There is no second Result-shaped statement
/// evaluator: expression evaluation lives in interp.mbt, binding operations
/// in envrec.mbt, Reference operations in reference.mbt, and descriptor
/// conversion in descriptor.mbt. The only recursion between the two files
/// is the intentional statement/expression mutual call (function bodies,
/// class static blocks), which is a call, not a duplicate implementation.

///|
/// 14.2.1 / 16.1.4: FunctionDeclarations are instantiated in the current
/// Environment Record before the StatementList is evaluated.
fn annexb_excl_pack(names : Array[String]) -> String {
  let mut out = "\u{1}"
  let mut i = 0
  while i < names.length() {
    out = out + names[i] + "\u{1}"
    i = i + 1
  }
  out
}

///|
/// Set visible to THIS StatementList's hoist: only the ENCLOSING
/// StatementLists' lexical names (B.3.3.4 step 1.a.ii). A block's own
/// LexicallyDeclaredNames must not suppress its own FunctionDeclarations.
fn annexb_excl_read(rt : RT, env : Int32) -> String {
  match rt.envs[env].vars.get("_b33_annexb_excl") {
    Some(VStr(x)) => x
    _ => "\u{1}"
  }
}

///|
/// Set handed to nested blocks: ancestors + this StatementList's names.
fn annexb_excl_child(rt : RT, env : Int32) -> String {
  match rt.envs[env].vars.get("_b33_annexb_excl_next") {
    Some(VStr(x)) => x
    _ => annexb_excl_read(rt, env)
  }
}

///|
fn hoist_func_decls(rt : RT, env : Int32, stmts : Array[Stmt]) -> Unit {
  let mut i = 0
  while i < stmts.length() {
    match stmts[i] {
      SFunc(n, params, body, is_async, is_gen) => {
        // 16.2.1.4: SFunc("", ...) is an anonymous `export default`
        // function. Its binding is "*default*" but its function name is
        // "default" (SetFunctionName). Only modules can produce it.
        let bind_name = if n.length() == 0 { "*default*" } else { n }
        let func_name = if n.length() == 0 { "default" } else { n }
        let f = make_func(
          rt,
          func_name,
          params,
          body,
          env,
          false,
          is_async,
          VUndefined,
          "",
        )
        if is_gen {
          // 27.6: `async function*` is an AsyncGeneratorFunction, a
          // distinct brand from GeneratorFunction. Its [[Call]] must
          // return an AsyncGenerator, not a plain IteratorResult.
          let brand = if is_async {
            "_is_async_generator"
          } else {
            "_is_generator"
          }
          rt.funcs[func_id_of(f)].props[brand] = VBool(true)
          if is_async {
            ch27_fix_async_gen_proto(rt, f)
          } else {
            ch27_fix_gen_proto(rt, f)
          }
        }
        // 27.7 / 10.2.4: hoisting is the THIRD creation site where
        // is_gen is known (yb2088 covered EFunc and the executed SFunc).
        // An AsyncFunction is not a constructor, so MakeConstructor never
        // ran; make_func cannot see is_gen and installed "prototype".
        if is_async && is_gen == false {
          let hfid = func_id_of(f)
          let _ = rt.funcs[hfid].props.remove("prototype")
          let _ = rt.funcs[hfid].props.remove(ch20_desc_key("prototype"))
        }
        rt.envs[env].vars[bind_name] = f
        // 9.1.1.4.17 CreateGlobalFunctionBinding / 19.2.1.3 step 7.b:
        // when the global object already owns a CONFIGURABLE property with
        // that name, DefinePropertyOrThrow applies the full descriptor
        // {value: V, writable: true, enumerable: true, configurable: true}.
        // The plain env.vars write above leaves the old attribute record
        // (enumerable:false / writable:false) and the stale value on the
        // global object (var-env-func-init-global-update-configurable.js).
        // Only the eval channel has this _b33_eval marker, so ordinary
        // Script hoisting and non-configurable properties are untouched.
        // 16.1.5 GlobalDeclarationInstantiation step 12 / 9.1.1.4.17
        // CreateGlobalFunctionBinding(N, V, D=false). hoist_func_decls
        // writes the function into the Script's DeclarativeRecord (env 0's
        // child), and annexb_eval_publish used to be the ONLY channel that
        // mirrored it onto the global OBJECT — sloppy-only Annex B code.
        // A `"use strict"` harness therefore left `globalThis.assert`
        // undefined while bare `assert` resolved fine, and createRealm's
        // global-copy loop exported that undefined (Reflect/set.js strict).
        // CreateGlobalFunctionBinding applies the FULL descriptor when the
        // property is absent or configurable, and only {value: V} otherwise.
        // 16.2: a Module's env is ALSO a child of env 0 (new_env_kind
        // parent=0 kind="module"), but module declarations must NEVER be
        // published on the global object
        // (instn-local-bndng-export-fun/gen.js, instn-local-bndng-fun/gen.js:
        // getOwnPropertyDescriptor(global, name) === undefined).
        if rt.envs[env].kind == "declarative" &&
          rt.envs[env].parent.length() > 0 &&
          rt.envs[env].parent[0] == 0 &&
          rt.envs[env].vars.contains(char_of(0) + "script_top_env") &&
          rt.envs[0].kind == "global" {
          let g = rt.global[0]
          let go = VObj(g)
          let fl = ch20_flags_of(rt, go, bind_name)
          if spec_has_own_prop(rt, go, bind_name) == false ||
            ch20_flag_at(fl, 2) {
            set_prop(rt, g, bind_name, f)
            ch20_set_flags(rt, go, bind_name, true, true, false)
          } else {
            set_prop(rt, g, bind_name, f)
          }
        }
        if rt.envs[env].kind == "global" &&
          rt.envs[env].vars.contains("_b33_eval") {
          let go = VObj(rt.global[0])
          if spec_has_own_prop(rt, go, bind_name) &&
            ch20_flag_at(ch20_flags_of(rt, go, bind_name), 2) {
            set_prop(rt, rt.global[0], bind_name, f)
            ch20_set_flags(rt, go, bind_name, true, true, true)
          }
        }
        // B.3.4: only an ordinary FunctionDeclaration is published to
        // the Annex B var-scoped shadow binding.
        // B.3.3.4 step 1.a.ii: an inner Block's FunctionDeclaration is
        // NOT applicable for Annex B semantics when replacing it with
        // `var f` would collide with an enclosing StatementList's
        // LexicallyDeclaredNames. Skip the var-scoped publication.
        if is_async == false &&
          is_gen == false &&
          str_contains(annexb_excl_read(rt, env), "\u{1}" + bind_name + "\u{1}") ==
          false {
          annexb_eval_publish(rt, env, bind_name, f)
        }
      }
      _ => ()
    }
    i = i + 1
  }
}

///|
/// 13.1.7 StatementList : StatementList StatementListItem
///   3. If s is an abrupt completion, return Completion(s).
///   4. Return Completion(UpdateEmpty(s, sl.[[Value]])).
/// The *previous* value fills an empty current record, so `1; var q = 9;`
/// evaluates to 1, while `1; while(false){}` evaluates to undefined
/// (a loop returns its accumulated V, which is a non-empty value).
fn eval_stmt_list_comp(
  rt : RT,
  env : Int32,
  hoist_env : Int32,
  this_v : Value,
  stmts : Array[Stmt],
) -> Comp {
  // 13.2.13 BlockDeclarationInstantiation before hoisting/evaluation.
  // For eval, `env` is the fresh lexEnv while var-scoped FunctionDeclarations
  // are hoisted into `hoist_env` (the varEnv). For every other caller both
  // are the same environment, so the signature change is behaviour-neutral.
  create_lexical_bindings(rt, env, stmts)
  hoist_func_decls(rt, hoist_env, stmts)
  let mut sl = empty_c(CNormal, "")
  let mut i = 0
  while i < stmts.length() {
    // 16.1.5 GlobalDeclarationInstantiation / 13.2.13
    // BlockDeclarationInstantiation already instantiated every
    // FunctionDeclaration in this StatementList via hoist_func_decls.
    // 15.2.4 Runtime Semantics: Evaluation of a FunctionDeclaration
    // returns the empty Completion, so re-creating the function here
    // would discard properties written to the hoisted object before the
    // declaration's source position. A FunctionDeclaration reached through
    // eval_stmt_comp is a *Statement*, not a StatementListItem: only
    // Annex B.3.3 `if (...) function f(){}` has that shape, and B.3.3.2
    // requires it to create and assign a fresh function on execution.
    let s = match stmts[i] {
      SFunc(_, _, _, _, _) => empty_c(CNormal, "")
      _ => eval_stmt_comp(rt, env, this_v, stmts[i])
    }
    // 13.1.7 step 3 applies UpdateEmpty to ABRUPT completions too: a
    // `break` after a valued statement carries the StatementList's value
    // onward (6.2.4.4 has no [[Type]] special case). This is what makes
    // `L: for (...) { i; break L; }` evaluate to the last loop value.
    // 13.1.7: sl.[[Value]] may itself be EMPTY (the innermost
    // StatementList : StatementListItem production returns s directly).
    // EMPTY is NOT the JS value undefined, so comp_value(sl)'s projection
    // must not be fed to update_empty here: that would turn an empty
    // `break;` / empty case body into a non-empty undefined and make
    // 14.12.2 CaseBlockEvaluation lose the accumulated V (switch/cptn-*).
    let filled = if is_empty_value(sl) {
      s
    } else {
      update_empty(s, comp_value(sl))
    }
    if is_abrupt(filled) {
      return filled
    }
    sl = filled
    i = i + 1
  }
  sl
}

///|
/// 13.2.13 Block : { StatementList } -- a new Declarative Environment Record
/// is created for the block; its completion is the StatementList's.
fn eval_block_comp(
  rt : RT,
  env : Int32,
  this_v : Value,
  stmts : Array[Stmt],
) -> Comp {
  // Frame-scoped recycling: every env created while this block runs is
  // registered under this mark. env_frame_end returns them together when
  // nothing in the block can capture an env id (batch 298).
  let block_mark = env_frame_mark(rt)
  let block_recyclable = block_env_recyclable(env, stmts)
  let child = new_env(rt, env)
  // 9.1.1.4 Global Environment Record: its DeclarativeRecord (top-level
  // let/const/class) is modelled as the child of env 0's ObjectRecord.
  // 18.2.1.1 step 11: an INDIRECT eval uses the WHOLE global Environment
  // Record as lexEnv, so it must see that declarative part too
  // (eval-code/indirect/lex-env-heritage.js). Record the child on env 0.
  let gk = char_of(0) + "global_lex_env"
  if env == 0 {
    rt.envs[0].vars[gk] = VNum(child.to_double())
    // This child MAY hold the SCRIPT's top-level StatementList. A
    // $262.evalScript block also calls with env == 0, so consult the
    // one-shot flag installed by exec_program_stmts. Only that child's
    // FunctionDeclarations go through CreateGlobalFunctionBinding; a
    // nested Block/CaseBlock publishes through SetMutableBinding.
    if rt.envs[0].vars.contains(char_of(0) + "script_top_pending") {
      let _ = rt.envs[0].vars.remove(char_of(0) + "script_top_pending")
      rt.envs[child].vars[char_of(0) + "script_top_env"] = VBool(true)
    }
  }
  // 9.1.1.4: ONLY the Script's own top-level StatementList gets the
  // global DeclarativeRecord child. Re-pointing `gk` at the first nested
  // block (an old runner-try/catch workaround) made that block's `let`
  // visible to indirect eval as if it were global: the outer
  // `let x = 'outside'` was shadowed by `{ let x = 'inside' }`
  // (lex-env-heritage.js), and `var x` in indirect eval collided with a
  // block-level let (var-env-lower-lex-non-strict.js). The generated
  // runner path does NOT wrap cases in try/catch, so the workaround was
  // both unnecessary and actively wrong.
  // Publish the exclusion set for the CURRENT StatementList's hoist:
  // ancestors' lexical names (packed on the parent env) are visible here.
  rt.envs[child].vars["_b33_annexb_excl"] = VStr(annexb_excl_child(rt, env))
  // Then extend it with THIS StatementList's lexical names for child blocks.
  let lex : Array[String] = []
  let fnames : Array[String] = []
  // 8.2.10 / B.3.3.4: at the Script's top level (env == 0)
  // FunctionDeclarations are VAR-scoped, so they are not an Annex B
  // lexical blocker. Inside a Block they ARE lexically declared.
  spec_lexically_declared_names(stmts, lex, fnames, env != 0)
  let ex : Array[String] = []
  let mut ei = 0
  while ei < lex.length() {
    ex.push(lex[ei])
    ei = ei + 1
  }
  ei = 0
  while ei < fnames.length() {
    ex.push(fnames[ei])
    ei = ei + 1
  }
  let packed = annexb_excl_pack(ex)
  let base = annexb_excl_read(rt, child)
  rt.envs[child].vars["_b33_annexb_excl_next"] = VStr(
    if base == "\u{1}" {
      packed
    } else {
      base + slice_str(packed, 1, packed.length())
    },
  )
  let out = eval_stmt_list_comp(rt, child, child, this_v, stmts)
  env_frame_end(rt, block_mark, block_recyclable)
  out
}

///|
/// 13.15.2 TryStatement : try Block Catch Finally
/// A normal `finally` does NOT override the try/catch value; only an abrupt
/// finally completion does (Node-verified).
///|
/// Recognize the finally produced by desugar_using: a single expression
/// statement disposing the hidden stack (optionally awaited).
fn is_using_dispose_fin(fbody : Array[Stmt]) -> Bool {
  if fbody.length() != 1 {
    return false
  }
  let e = match fbody[0] {
    SExpr(x) => x
    _ => return false
  }
  let e = match e {
    EAwait(x) => x
    _ => e
  }
  match e {
    ECall(EMember(EIdent(n), k), args, _) =>
      n == "__jsmb_using_stack" &&
      (k == "dispose" || k == "disposeAsync") &&
      args.length() == 0
    _ => false
  }
}

fn eval_try_comp(
  rt : RT,
  env : Int32,
  this_v : Value,
  body : Array[Stmt],
  catch_clause : (Pat, Array[Stmt])?,
  fin : Array[Stmt]?,
) -> Comp {
  let b = eval_block_comp(rt, env, this_v, body)
  let mut c = b
  match b.kind {
    CThrow =>
      match catch_clause {
        Some((pat, cbody)) => {
          let cenv = new_env(rt, env)
          // Annex B.3.5 / sec-variablestatements-in-catch-blocks: the
          // environment record for a Catch clause is exempt from
          // EvalDeclarationInstantiation's step 5.d.ii.2.a.i SyntaxError.
          rt.envs[cenv].vars[char_of(0) + "catch_env"] = VBool(true)
          match bind_pattern(rt, cenv, cenv, pat, comp_value(b)) {
            Ok(_) => c = eval_block_comp(rt, cenv, this_v, cbody)
            Err(f) => return comp_of_flow(f)
          }
        }
        None => ()
      }
    _ => ()
  }
  let mut f = empty_c(CNormal, "")
  match fin {
    Some(fbody) =>
      // 14.3.1.2 / 27.4.1.8 IfAbruptDisposeResources: the try body's
      // throw completion is the INITIAL completion of DisposeResources,
      // so a dispose error becomes SuppressedError(disposeError, bodyError)
      // (throws-suppressederror-if-multiple-errors-during-disposal.js).
      // desugar_using generates exactly this finally shape.
      if is_using_dispose_fin(fbody) {
        let body_err = match c.kind {
          CThrow => comp_value(c)
          _ => VUndefined
        }
        rt.pending_dispose_err.push(body_err)
        f = eval_block_comp(rt, env, this_v, fbody)
        let _ = rt.pending_dispose_err.pop()
      } else {
        f = eval_block_comp(rt, env, this_v, fbody)
      }
    None => ()
  }
  // 14.15.2/14.15.3: `Return ? UpdateEmpty(F, undefined)` belongs to
  // the TryStatement ITSELF, not to the enclosing StatementList. Leaving
  // the completion EMPTY let StatementList's UpdateEmpty(s, V) backfill
  // the previous statement's value (`1; try{}finally{}` -> 1).
  // Exception: desugar_using's synthetic try/finally must stay empty so
  // `4; { using x = null; }` still yields 4 (using/cptn-value.js).
  let using_desugar = match fin {
    Some(fbody) => is_using_dispose_fin(fbody)
    None => false
  }
  // Step 5 is UNCONDITIONAL: `Return ? UpdateEmpty(F, undefined)` applies
  // to abrupt F too (e.g. a `break` inside Finally). Filling an empty
  // break completion here is what stops the enclosing Block's
  // StatementList from backfilling its own V into the break value
  // (cptn-finally-wo-catch / completion-values.js).
  let result = match f.kind {
    CNormal => c
    _ => f
  }
  if using_desugar { result } else { update_empty(result, VUndefined) }
}

///|
/// 13.7.1.7 / 14.12.2: apply one iteration's statement completion to the
/// loop's accumulated value V. `Ok(newV)` means the loop continues;
/// `Err(completion)` means the statement was abrupt and the caller must
/// return that completion (already UpdateEmpty-filled with V).
fn loop_iter(
  rt : RT,
  c : Comp,
  v : Value,
  label : String,
  in_switch : Bool,
) -> Result[Value, Comp] {
  // 14.13: consecutive labels share their statement. A `continue` naming
  // any label in THIS loop's label set belongs here; a jump to an outer
  // label must propagate outward to that loop instead of being swallowed.
  // `rt.loop_labels[0]` holds the label set of the ENCLOSING labelled
  // statement, not of this loop. An unlabelled loop nested inside
  // `outer: while (...)` must NOT claim `continue outer` as its own: doing
  // so swallowed the jump, closed the iterator and let execution fall
  // through to the statement after the inner for-of
  // (for-of/continue-label*.js). Only a loop that was actually called
  // with a label (SLabel's `label` argument) may consume the label set.
  let own = c.target.length() > 0 &&
    (
      c.target == label ||
      (label != "" && array_has(rt.loop_labels[0], c.target))
    )
  let next = if is_empty_value(c) { v } else { comp_value(c) }
  match c.kind {
    CNormal => Ok(next)
    CContinue => if c.target.length() == 0 || own { Ok(next) } else { Err(c) }
    CBreak =>
      // 14.7.1 BreakableStatement: a break completion with an empty
      // [[Value]] becomes NormalCompletion(undefined). Only Switch's
      // 14.12.2 CaseBlockEvaluation keeps the accumulated V (`{ 8; break; }`).
      // Iteration statements must NOT backfill with the loop's V; that
      // leaked -99 out of `finally { break; }` in the cptn-* suite.
      if c.target.length() == 0 || own {
        if in_switch {
          if c.target.length() == 0 {
            Err(normal_c(next))
          } else {
            Err(update_empty(c, next))
          }
        } else {
          let filled = update_empty(c, VUndefined)
          Err({ ..filled, kind: CNormal, })
        }
      } else {
        Err(c)
      }
    _ => Err(c)
  }
}

///|
/// Project an expression Completion to just its value for loop conditions
/// and other consumers that need a value, not a Completion. An abrupt
/// Completion is returned whole so no label / target / error identity is
/// lost. This is a projection at the statement boundary, not a second
/// semantic carrier.
/// 14.x HasCallInTailPosition, restricted to the AST forms test262's
/// TCO probes use. Only the RIGHT operand of && / || / ?? and BOTH
/// branches of ?: are tail positions; the condition / left operand is not.
fn expr_has_call_in_tail(e : Expr) -> Bool {
  match e {
    ECall(_, _, opt) => opt == false
    ETaggedTemplate(_, _, _, _, _) => true
    ECond(_, a, b) => expr_has_call_in_tail(a) || expr_has_call_in_tail(b)
    EBinary(op, _, b) =>
      if op == "&&" || op == "||" || op == "??" {
        expr_has_call_in_tail(b)
      } else {
        false
      }
    // 13.16 CommaOperator: only the LAST operand inherits the tail call.
    ESeq(items) =>
      items.length() > 0 && expr_has_call_in_tail(items[items.length() - 1])
    _ => false
  }
}

///|
fn expr_comp(
  rt : RT,
  env : Int32,
  this_v : Value,
  e : Expr,
) -> Result[Value, Comp] {
  let c = eval_expr(rt, env, this_v, e)
  if is_abrupt(c) {
    Err(c)
  } else {
    Ok(comp_value(c))
  }
}

///|
/// 14.7.3.2 WhileLoopEvaluation.
fn eval_while_comp(
  rt : RT,
  env : Int32,
  this_v : Value,
  c : Expr,
  body : Stmt,
  label : String,
) -> Comp {
  let mut v = VUndefined
  let mut hops = 0
  while hops < 100000 {
    let cv = match expr_comp(rt, env, this_v, c) {
      Ok(x) => x
      Err(out) => return out
    }
    if to_boolean(cv, rt) == false {
      return normal_c(v)
    }
    let s = eval_stmt_comp(rt, env, this_v, body)
    match loop_iter(rt, s, v, label, false) {
      Ok(nv) => v = nv
      Err(out) => return out
    }
    hops = hops + 1
  }
  normal_c(v)
}

///|
/// 14.7.2.2 DoWhileLoopEvaluation.
fn eval_do_while_comp(
  rt : RT,
  env : Int32,
  this_v : Value,
  body : Stmt,
  c : Expr,
  label : String,
) -> Comp {
  let mut v = VUndefined
  let mut hops = 0
  while hops < 100000 {
    let s = eval_stmt_comp(rt, env, this_v, body)
    match loop_iter(rt, s, v, label, false) {
      Ok(nv) => v = nv
      Err(out) => return out
    }
    let cv = match expr_comp(rt, env, this_v, c) {
      Ok(x) => x
      Err(out) => return out
    }
    if to_boolean(cv, rt) == false {
      return normal_c(v)
    }
    hops = hops + 1
  }
  normal_c(v)
}

///|
/// 8.2.1 BoundNames for the `for (let ...)` head. Only a `let` head gets a
/// per-iteration Environment Record; `var` and expression heads do not.
fn for_let_names(init : Stmt?) -> Array[String] {
  let out : Array[String] = []
  match init {
    Some(SVar(k, decls)) =>
      if k is KLet {
        let mut i = 0
        while i < decls.length() {
          let (pat, _) = decls[i]
          let ns = spec_bound_names(pat)
          let mut j = 0
          while j < ns.length() {
            out.push(ns[j])
            j = j + 1
          }
          i = i + 1
        }
      }
    _ => ()
  }
  out
}

///|
/// 14.7.4.2 CreatePerIterationEnvironment: copy the current values of the
/// loop's lexical bindings into a fresh Environment Record. Values are
/// copied, not aliased, so a closure created in iteration N captures the
/// binding state of iteration N (the classic `for (let i ...) fns.push(()=>i)`
/// case). `consts` is carried over so a re-assignment still throws.
fn new_iter_env(
  rt : RT,
  outer : Int32,
  from : Int32,
  names : Array[String],
) -> Int32 {
  let next = new_env(rt, outer)
  let mut i = 0
  while i < names.length() {
    let n = names[i]
    if rt.envs[from].vars.contains(n) {
      rt.envs[next].vars[n] = rt.envs[from].vars[n]
    }
    if rt.envs[from].consts.contains(n) {
      rt.envs[next].consts[n] = true
    }
    i = i + 1
  }
  next
}

///|
/// 14.7.4.2: CreatePerIterationEnvironment is observable only when a
/// per-iteration lexical binding is captured by a closure (function,
/// arrow, class, generator or `eval`). A loop body that creates no such
/// construct cannot distinguish N fresh Records from one shared Record,
/// so the allocation of one Environment Record PER ITERATION is skipped.
/// This is a semantic no-op, not an approximation: the language provides
/// no other way to observe the identity of an Environment Record.
fn for_stmts_can_capture(xs : Array[Stmt]) -> Bool {
  let mut hit = false
  let mut i = 0
  while i < xs.length() && hit == false {
    hit = for_body_can_capture(xs[i])
    i = i + 1
  }
  hit
}

///|
fn for_body_can_capture(s : Stmt) -> Bool {
  match s {
    SFunc(_, _, _, _, _) | SClass(_, _, _) | SWith(_, _) => true
    SBlock(xs) => for_stmts_can_capture(xs)
    SExpr(e) | SThrow(e) => for_expr_can_capture(e)
    SReturn(x) =>
      match x {
        Some(e) => for_expr_can_capture(e)
        None => false
      }
    SVar(_, ds) => {
      let mut hit = false
      let mut i = 0
      while i < ds.length() && hit == false {
        match ds[i].1 {
          Some(e) => hit = for_expr_can_capture(e)
          None => ()
        }
        i = i + 1
      }
      hit
    }
    SIf(c, a, b) => {
      let ok_b = match b {
        Some(x) => for_body_can_capture(x)
        None => false
      }
      for_expr_can_capture(c) || for_body_can_capture(a) || ok_b
    }
    SWhile(c, b) => for_expr_can_capture(c) || for_body_can_capture(b)
    SDoWhile(b, c) => for_expr_can_capture(c) || for_body_can_capture(b)
    SLabel(_, b) => for_body_can_capture(b)
    STry(b, _, f) => {
      let ok_f = match f {
        Some(xs) => for_stmts_can_capture(xs)
        None => false
      }
      for_stmts_can_capture(b) || ok_f
    }
    _ => true
  }
}

///|
/// Conservative expression walk: only constructs proven to contain no
/// closure/capture return false; everything else keeps the per-iteration
/// Environment Records. `eval` is treated as a capture because direct eval
/// can introduce a closure into the loop's lexical scope.
fn for_expr_can_capture(e : Expr) -> Bool {
  match e {
    ELit(_) | EThis | EHole | EImportMeta | ENewTarget => false
    EIdent(n) => n == "eval"
    EUnary(_, x)
    | ESpread(x)
    | EUpdate(_, x, _)
    | EAwait(x)
    | EFieldInit(x, _)
    | EYieldStar(x) => for_expr_can_capture(x)
    EImportCall(x, opts, _) =>
      if for_expr_can_capture(x) {
        true
      } else {
        match opts {
          Some(o) => for_expr_can_capture(o)
          None => false
        }
      }
    EYield(x) =>
      match x {
        Some(y) => for_expr_can_capture(y)
        None => false
      }
    EBinary(_, a, b) | EAssign(_, a, b) | EIndex(a, b) | EOptIndex(a, b) =>
      for_expr_can_capture(a) || for_expr_can_capture(b)
    ECond(a, b, c) =>
      for_expr_can_capture(a) ||
      for_expr_can_capture(b) ||
      for_expr_can_capture(c)
    EMember(x, _) | EOptMember(x, _) => for_expr_can_capture(x)
    ENew(f, args) => for_expr_can_capture(f) || for_exprs_can_capture(args)
    ECall(f, args, _) => for_expr_can_capture(f) || for_exprs_can_capture(args)
    EArray(xs) | ESeq(xs) => for_exprs_can_capture(xs)
    ETemplate(_, xs) => for_exprs_can_capture(xs)
    ETaggedTemplate(f, _, _, xs, _) =>
      for_expr_can_capture(f) || for_exprs_can_capture(xs)
    _ => true
  }
}

///|
fn for_optional_stmt_can_capture(x : Stmt?) -> Bool {
  match x {
    Some(s) => for_body_can_capture(s)
    None => false
  }
}

///|
fn for_optional_expr_can_capture(x : Expr?) -> Bool {
  match x {
    Some(e) => for_expr_can_capture(e)
    None => false
  }
}

///|
fn for_exprs_can_capture(xs : Array[Expr]) -> Bool {
  let mut hit = false
  let mut i = 0
  while i < xs.length() && hit == false {
    hit = for_expr_can_capture(xs[i])
    i = i + 1
  }
  hit
}

///|
/// 14.7.4.2 ForLoopEvaluation with CreatePerIterationEnvironment for `let`
/// heads. The fresh Record is created AFTER the body and BEFORE the
/// increment: body closures keep the pre-increment value, while `i++` writes
/// into the NEXT iteration's Record. Verified against Node: `for (let i=0;
/// i<3; i++) fns.push(()=>i)` yields 0,1,2, not 1,2,3.
fn eval_for_comp(
  rt : RT,
  env : Int32,
  this_v : Value,
  init : Stmt?,
  test_expr : Expr?,
  update : Expr?,
  body : Stmt,
  label : String,
) -> Comp {
  let loop_env = new_env(rt, env)
  match init {
    Some(x) => {
      let c = eval_stmt_comp(rt, loop_env, this_v, x)
      if is_abrupt(c) {
        return c
      }
    }
    None => ()
  }
  let names = for_let_names(init)
  // 14.7.4.2: a closure in the TEST or UPDATE expression also captures the
  // per-iteration binding (`let-closure-inside-condition.js`,
  // `let-closure-inside-next-expression.js`). The predicate must cover all
  // three expression positions, not only the loop body.
  let captures = names.length() > 0 &&
    (
      for_body_can_capture(body) ||
      for_optional_expr_can_capture(test_expr) ||
      for_optional_expr_can_capture(update) ||
      for_optional_stmt_can_capture(init)
    )
  let mut active = loop_env
  // 14.7.4.3 step 2: the FIRST per-iteration environment exists before
  // the first test, so closures from the initializer keep the initial
  // binding values while the test/increment mutate the next Record.
  if names.length() > 0 && captures {
    active = new_iter_env(rt, env, active, names)
  }
  let mut v = VUndefined
  let mut hops = 0
  while hops < 100000 {
    match test_expr {
      Some(t) => {
        let tv = match expr_comp(rt, active, this_v, t) {
          Ok(x) => x
          Err(out) => return out
        }
        if to_boolean(tv, rt) == false {
          return normal_c(v)
        }
      }
      None => ()
    }
    let s = eval_stmt_comp(rt, active, this_v, body)
    match loop_iter(rt, s, v, label, false) {
      Ok(nv) => v = nv
      Err(out) => return out
    }
    // Snapshot the current bindings into a fresh Record for the NEXT turn.
    // `outer` is the real outer scope, so lexical lookups do not accumulate
    // one extra Environment Record per loop turn.
    if names.length() > 0 && captures {
      active = new_iter_env(rt, env, active, names)
    }
    // 14.7.4.2: the increment runs in the (new) per-iteration environment,
    // leaving the body's closure Record at its pre-increment value.
    match update {
      Some(u) =>
        match expr_comp(rt, active, this_v, u) {
          Ok(_) => ()
          Err(out) => return out
        }
      None => ()
    }
    hops = hops + 1
  }
  normal_c(v)
}

///|
fn for_in_seen(seen : Array[String], k : String) -> Bool {
  let mut i = 0
  while i < seen.length() {
    if seen[i] == k {
      return true
    }
    i = i + 1
  }
  false
}

///|
/// 14.7.5.2 ForIn/OfHeadEvaluation is reduced to Array/String/own-keys
/// enumeration (see COMPAT.md); V accumulation follows 13.7.1.7.
fn eval_for_in_comp(
  rt : RT,
  env : Int32,
  this_v : Value,
  _k : VarKind,
  pat : Pat,
  pat_expr : Expr?,
  rhs : Expr,
  body : Stmt,
  is_of : Bool,
  label : String,
) -> Comp {
  // 13.7.5.12 ForIn/OfHeadEvaluation step 2: for a `let`/`const`
  // ForDeclaration the BoundNames live in a fresh TDZ environment while
  // the RHS AssignmentExpression is evaluated, so `[x]` in
  // `for (let x of [x])` throws ReferenceError instead of reading the
  // outer `x`. `var` ForBinding and assignment-form heads pass an empty
  // TDZnames list and keep the old environment.
  let head_env = match (_k, pat_expr) {
    (KLet, None) | (KConst, None) => {
      let td = new_env(rt, env)
      let ns = spec_bound_names(pat)
      let mut ni = 0
      while ni < ns.length() {
        rt.envs[td].uninit[ns[ni]] = true
        ni = ni + 1
      }
      td
    }
    _ => env
  }
  let rv = match expr_comp(rt, head_env, this_v, rhs) {
    Ok(x) => x
    Err(out) => return out
  }
  // Annex B.3.9 / §14.7.5.7: a non-strict CallExpression LHS is
  // ~web-compat~. jillclimb lower_iteration emits
  // Instruction::InvalidAssignmentTarget in the loop's value region
  // ("replaces every guest completion of the call with ReferenceError
  // before IteratorClose, even a generator return"), and lower_ref
  // orders it "after the call and before GetValue or RHS evaluation".
  // Evaluate f() once, discard the result (no ToPrimitive), then
  // Step::Error(Reference). Covers both the for-in and for-of paths.
  let b39_head = match pat_expr {
    Some(t) =>
      match t {
        ECall(_, _, _) => true
        _ => false
      }
    None => false
  }
  if b39_head {
    let t = match pat_expr {
      Some(x) => x
      None => EIdent("_hole")
    }
    let _ = match expr_comp(rt, head_env, this_v, t) {
      Ok(_) => ()
      Err(out) => return out
    }
    return comp_of_flow(
      FThrow(
        error_obj(
          rt, "ReferenceError", "Invalid assignment target (function call in for-in/of head)",
        ),
      ),
    )
  }
  if is_of == false {
    let keys : Array[Value] = []
    let key_owner : Array[Value] = []
    // 13.7.5.15 EnumerateObjectProperties: visit own + prototype-chain
    // enumerable String keys. `visited` records EVERY own key we encounter
    // (including non-enumerable ones) so a prototype key shadowed by an
    // own property of the same name is never enumerated twice.
    let visited : Array[String] = []
    let mut cur = rv
    let mut walking = true
    while walking {
      let ks = ch20_own_keys(rt, cur)
      let mut i = 0
      while i < ks.length() {
        let k = ks[i]
        if for_in_seen(visited, k) == false {
          visited.push(k)
          if ch20_is_symbol_key(k) == false {
            // 14.7.5.6 EnumerateObjectProperties calls
            // [[GetOwnProperty]] on each key. A module namespace's
            // [[GetOwnProperty]] resolves the live binding, so an
            // uninitialized cyclic export throws ReferenceError before
            // any loop body runs (enumerate-binding-uninit.js).
            let enumerable = match ch20_get_own_desc_trap(rt, cur, k) {
              Ok(d) =>
                if d is VUndefined {
                  false
                } else {
                  to_boolean(get_value_prop(rt, d, "enumerable"), rt)
                }
              Err(e) => return comp_of_flow(e)
            }
            if enumerable {
              keys.push(VStr(k))
              key_owner.push(cur)
            }
          }
        }
        i = i + 1
      }
      let proto = spec_get_prototype_of(rt, cur)
      match proto {
        VNull => walking = false
        _ => cur = proto
      }
    }
    let loop_env = new_env(rt, env)
    // 8.2.3 / 9.1.1.1.3: a `const` ForDeclaration creates an immutable
    // binding. bind_pattern only writes e.vars; without e.consts the
    // x++ in const-invalid-assignment-statement-body-for-in.js never
    // hits env_set_mutable_binding's TypeError branch. SVar uses the
    // same spec_mark_const channel after its bind_pattern.
    if _k is KConst && pat_expr is None {
      spec_mark_const(rt, loop_env, pat)
    }
    let mut v = VUndefined
    let mut j = 0
    while j < keys.length() {
      // 13.7.5.15 EnumerateObjectProperties: "a property that is deleted
      // before it is processed by the iterator's next method is ignored".
      // The snapshot alone kept deleted keys, so erasator_T_1000(__obj,"b")
      // still visited "ba" with value undefined (S12.6.4_A7_T2).
      let kname = match keys[j] {
        VStr(s) => s
        _ => ""
      }
      let owner = key_owner[j]
      let still = match ch20_get_own_desc_trap(rt, owner, kname) {
        Ok(d) =>
          if d is VUndefined {
            false
          } else {
            to_boolean(get_value_prop(rt, d, "enumerable"), rt)
          }
        Err(e) => return comp_of_flow(e)
      }
      if still == false {
        j = j + 1
        continue
      }
      // 13.7.5.13 step 6.d: a lexical ForDeclaration gets a FRESH
      // declarative environment each iteration, parented at `env` (the
      // loop-entry environment). Closures created in the body therefore
      // capture their own key instead of the last one.
      let lexical = match (_k, pat_expr) {
        (KLet, None) | (KConst, None) => true
        _ => false
      }
      let iter_env = if lexical {
        let e = new_env(rt, env)
        if _k is KConst {
          spec_mark_const(rt, e, pat)
        }
        e
      } else {
        loop_env
      }
      let bound = match pat_expr {
        Some(t) => assign_pattern(rt, loop_env, this_v, t, keys[j])
        None =>
          match pat {
            PatIdent(n) =>
              if _k is KVar {
                // 14.7.5.5 (lhsKind = varBinding): ResolveBinding on
                // the current scope chain, then PutValue. B.3.5 makes
                // `for (var err in ...)` inside catch(err) write the
                // catch parameter, not a fresh per-loop environment
                // (catch-redeclared-for-in-var.js).
                put_value(rt, resolve_binding(rt, env, n), keys[j])
              } else {
                bind_pattern(rt, iter_env, iter_env, pat, keys[j])
              }
            _ => bind_pattern(rt, iter_env, iter_env, pat, keys[j])
          }
      }
      let _ = match bound {
        Ok(_) => ()
        Err(f) => return comp_of_flow(f)
      }
      let s = eval_stmt_comp(rt, iter_env, this_v, body)
      match loop_iter(rt, s, v, label, false) {
        Ok(nv) => v = nv
        Err(out) => return out
      }
      j = j + 1
    }
    return normal_c(v)
  }
  // 14.7.5.4 ForIn/OfBodyEvaluation: GetIterator once, then IteratorStep
  // per turn. No snapshot: side effects, exhaustion and IteratorClose are
  // observable by the loop body (test262's iter-close / iter-step-err set).
  let it = match iter_get(rt, rv) {
    Ok(x) => x
    Err(f) => return comp_of_flow(f)
  }
  let loop_env = new_env(rt, env)
  // 8.2.3 / 9.1.1.1.3: immutable binding for `for (const x of ...)`;
  // see the for-in branch above (const-invalid-assignment-...-for-of.js).
  if _k is KConst && pat_expr is None {
    spec_mark_const(rt, loop_env, pat)
  }
  // 13.7.5.13 step 5.h (CreatePerIterationEnvironment): a lexical
  // ForDeclaration gets a FRESH DeclarativeEnvironment on EVERY turn,
  // with the previous turn's bindings copied in. Sharing one loop_env
  // made body closures all capture the last value
  // (head-let/const/using-fresh-binding-per-iteration.js,
  // scope-body-lex-boundary.js).
  let need_per_iter = pat_expr is None && (_k is KLet || _k is KConst)
  let mut iter_env = loop_env
  let mut first_iter = true
  let mut v = VUndefined
  let mut result = normal_c(VUndefined)
  let mut running = true
  while running {
    running = false
    match iter_step_value(rt, it) {
      Ok(None) => result = normal_c(v)
      Ok(Some(kv)) => {
        if need_per_iter && first_iter == false {
          let ne = new_env(rt, env)
          if _k is KConst {
            spec_mark_const(rt, ne, pat)
          }
          let ns = spec_bound_names(pat)
          let mut ci = 0
          while ci < ns.length() {
            if rt.envs[iter_env].vars.contains(ns[ci]) {
              rt.envs[ne].vars[ns[ci]] = rt.envs[iter_env].vars[ns[ci]]
            }
            ci = ci + 1
          }
          iter_env = ne
        }
        first_iter = false
        let bound_env = if need_per_iter { iter_env } else { loop_env }
        let bound = match pat_expr {
          Some(t) => assign_pattern(rt, bound_env, this_v, t, kv)
          None =>
            match pat {
              PatIdent(n) =>
                if _k is KVar {
                  // 14.7.5.5 (lhsKind = varBinding), B.3.5 catch
                  // forwarding: see the for-in branch above.
                  put_value(rt, resolve_binding(rt, env, n), kv)
                } else {
                  bind_pattern(rt, bound_env, bound_env, pat, kv)
                }
              _ => bind_pattern(rt, bound_env, bound_env, pat, kv)
            }
        }
        match bound {
          Ok(_) => {
            let s = eval_stmt_comp(rt, bound_env, this_v, body)
            match loop_iter(rt, s, v, label, false) {
              Ok(nv) => {
                v = nv
                running = true
              }
              Err(out) =>
                // 7.4.6 IteratorClose steps 6-7: when the completion is a
                // THROW, an abrupt GetMethod(iterator, "return") (including
                // a non-callable `return` value) is suppressed; only a
                // break/return/normal completion is replaced by the close
                // error. `iterator-close-throw-get-method-non-callable.js`
                // asserts the original Test262Error survives.
                match iter_close(rt, it) {
                  Err(f) =>
                    result = match out.kind {
                      CThrow => out
                      _ => comp_of_flow(f)
                    }
                  Ok(_) => result = out
                }
            }
          }
          Err(f) =>
            match iter_close(rt, it) {
              Err(e) =>
                result = if f is FThrow(_) {
                  comp_of_flow(f)
                } else {
                  comp_of_flow(e)
                }
              Ok(_) => result = comp_of_flow(f)
            }
        }
      }
      // 7.4.3 / 14.7.5.4: an abrupt IteratorStepValue (a throwing
      // `next()` or a throwing `done`/`value` getter) propagates directly;
      // IteratorClose is NOT run — the abrupt `?` exits ForIn/OfBody-
      // Evaluation before its close step. Closing here called `return()`
      // and broke iterator-next-error.js / iterator-next-result-value-
      // attr-error.js ("Iterator is not closed").
      Err(f) => result = comp_of_flow(f)
    }
  }
  result
}

///|
/// 6.2.3.1 Await(value) on the engine's microtask checkpoint. A pending
/// promise is drained by the ordinary job queue; a rejected one propagates
/// its reason as a throw completion; a non-promise value passes through
/// PromiseResolve's plain-value path.
fn async_await_value(rt : RT, v : Value) -> Result[Value, Flow] {
  if ch27_is_promise(rt, v) {
    let pid = obj_id_of(v)
    if ch27_promise_state(rt, pid) == "pending" {
      run_pending_jobs(rt)
    }
    let st = ch27_promise_state(rt, pid)
    if st == "rejected" {
      return Err(FThrow(get_prop(rt, pid, "_reason")))
    }
    if st == "fulfilled" {
      return Ok(get_prop(rt, pid, "_value"))
    }
  }
  // 6.2.3.1 / 27.2.1.4: Await is PromiseResolve(%Promise%, value). For a
  // user thenable, NewPromiseResolveThenableJob performs
  // Get(value,"then") + Call(then, value, <<resolvingFunctions>>). The
  // engine drives its CEK machine synchronously, so run the job inline
  // instead of draining the GLOBAL job queue (which would interleave
  // AsyncGeneratorEnqueue jobs and break the observable order).
  if ch27_is_object(v) {
    let then = match get_prop_accessor(rt, v, "then") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if ch27_callable(then) {
      let p = ch27_new_pending_promise(rt)
      let pid = obj_id_of(p)
      let (resolve_fn, reject_fn, _) = ch27_make_resolving_functions(rt, pid)
      match call_value(rt, v, then, [resolve_fn, reject_fn]) {
        Ok(_) => ()
        Err(FThrow(e)) => {
          // IfAbruptRejectPromise: only when neither function was invoked.
          let _ = ch27_reject(rt, pid, e)
        }
        Err(f) => return Err(f)
      }
      let st = ch27_promise_state(rt, pid)
      if st == "rejected" {
        return Err(FThrow(get_prop(rt, pid, "_reason")))
      }
      if st == "fulfilled" {
        return Ok(get_prop(rt, pid, "_value"))
      }
    }
  }
  Ok(promise_value(rt, v))
}

///|
/// 14.7.5.5 ForIn/OfBodyEvaluation (async): one IteratorStep followed by
/// Await(nextResult) and Await(value). `is_async` distinguishes an
/// @@asyncIterator iterator (next returns a Promise of IteratorResult)
/// from the CreateAsyncFromSyncIterator fallback (next returns the
/// IteratorResult directly, but its value is still awaited).
fn async_iter_next_value(
  rt : RT,
  it : Value,
  is_async : Bool,
) -> Result[Value?, Flow] {
  // 7.4.1: [[NextMethod]] is captured once by GetIteratorFromMethod.
  let next = match iter_record_next(rt, it) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if ch27_callable(next) == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "iterator.next is not callable")),
    )
  }
  let raw = match call_value(rt, it, next, []) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let res = if is_async {
    match async_await_value(rt, raw) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  } else {
    raw
  }
  if iter_is_object(res) == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "IteratorResult is not an object")),
    )
  }
  let done_v = match get_prop_accessor(rt, res, "done") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if to_boolean(done_v, rt) {
    return Ok(None)
  }
  let v = match get_prop_accessor(rt, res, "value") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // Await(nextResult.value) belongs ONLY to AsyncFromSyncIteratorContinuation
  // (the CreateAsyncFromSyncIterator fallback). A genuine @@asyncIterator
  // already awaited `next()`'s Promise-of-IteratorResult; awaiting the value
  // again would flatten a yielded Promise (7.4.x IteratorStepValue).
  if is_async {
    return Ok(Some(v))
  }
  let awaited = match async_await_value(rt, v) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  Ok(Some(awaited))
}

///|
/// 14.7.5.7 ForIn/OfHeadEvaluation (async) + 14.7.5.5 ForIn/OfBodyEvaluation.
/// GetMethod(obj, @@asyncIterator) is preferred; when absent, a synchronous
/// iterator is wrapped by the CreateAsyncFromSyncIterator fallback.
fn eval_for_await_comp(
  rt : RT,
  env : Int32,
  this_v : Value,
  _k : VarKind,
  pat : Pat,
  pat_expr : Expr?,
  rhs : Expr,
  body : Stmt,
  label : String,
) -> Comp {
  let rv = match expr_comp(rt, env, this_v, rhs) {
    Ok(x) => x
    Err(out) => return out
  }
  let key = to_property_key(VSymbol("Symbol.asyncIterator"), rt)
  // 7.3.1 GetMethod: an ordinary [[Get]] whose accessor may throw.
  let amethod = match get_prop_accessor(rt, rv, key) {
    Ok(x) => x
    Err(e) => return comp_of_flow(e)
  }
  let is_async = ch27_callable(amethod)
  if is_async == false && is_nullish(amethod) == false {
    return comp_of_flow(
      FThrow(error_obj(rt, "TypeError", "@@asyncIterator is not callable")),
    )
  }
  let it = if is_async {
    match call_value(rt, rv, amethod, []) {
      Ok(x) =>
        if iter_is_object(x) {
          x
        } else {
          return comp_of_flow(
            FThrow(
              error_obj(
                rt, "TypeError", "@@asyncIterator did not return an object",
              ),
            ),
          )
        }
      Err(e) => return comp_of_flow(e)
    }
  } else {
    match iter_get(rt, rv) {
      Ok(x) => x
      Err(e) => return comp_of_flow(e)
    }
  }
  let loop_env = new_env(rt, env)
  let mut v = VUndefined
  let mut result = normal_c(VUndefined)
  let mut running = true
  while running {
    running = false
    match async_iter_next_value(rt, it, is_async) {
      Ok(None) => result = normal_c(v)
      Err(f) =>
        match iter_close(rt, it) {
          Err(e) =>
            result = if f is FThrow(_) {
              comp_of_flow(f)
            } else {
              comp_of_flow(e)
            }
          Ok(_) => result = comp_of_flow(f)
        }
      Ok(Some(kv)) => {
        // 14.7.5.6: a non-declaration head is an AssignmentPattern, so
        // values are PutValue'd through destructure.mbt, NOT bound as fresh
        // lexical names in loop_env.
        let bound = match pat_expr {
          Some(t) => assign_pattern(rt, loop_env, this_v, t, kv)
          None => bind_pattern(rt, loop_env, loop_env, pat, kv)
        }
        match bound {
          Err(f) =>
            match iter_close(rt, it) {
              Err(e) =>
                result = if f is FThrow(_) {
                  comp_of_flow(f)
                } else {
                  comp_of_flow(e)
                }
              Ok(_) => result = comp_of_flow(f)
            }
          Ok(_) => {
            let s = eval_stmt_comp(rt, loop_env, this_v, body)
            match loop_iter(rt, s, v, label, false) {
              Ok(nv) => {
                v = nv
                running = true
              }
              Err(out) =>
                match iter_close(rt, it) {
                  Err(f) =>
                    result = match out.kind {
                      CThrow => out
                      _ => comp_of_flow(f)
                    }
                  Ok(_) => result = out
                }
            }
          }
        }
      }
    }
  }
  result
}

///|
/// 14.12.2 CaseBlockEvaluation with V accumulation; 14.12.3 returns
/// UpdateEmpty(blockResult, undefined), i.e. a non-empty undefined when no
/// case body produced a value.
fn eval_switch_comp(
  rt : RT,
  env : Int32,
  this_v : Value,
  disc : Expr,
  cases : Array[(Expr?, Array[Stmt])],
  label : String,
) -> Comp {
  let dv = match expr_comp(rt, env, this_v, disc) {
    Ok(x) => x
    Err(out) => return out
  }
  // 14.12.1 / 14.12.2: the whole CaseBlock gets ONE blockEnv. Its
  // lexical declarations are instantiated BEFORE any CaseClause selector
  // is evaluated, and every clause's StatementList shares that env. The
  // old code evaluated selectors in the outer env and gave each clause a
  // fresh child env (eval_block_comp), so a `let` in the first clause was
  // invisible to the second (scope-lex-close-*.js) and a selector could
  // not see the block's TDZ binding (scope-lex-open-case.js).
  let switch_env = new_env(rt, env)
  let all_bodies : Array[Stmt] = []
  let mut ai = 0
  while ai < cases.length() {
    let (_, abody) = cases[ai]
    let mut aj = 0
    while aj < abody.length() {
      all_bodies.push(abody[aj])
      aj = aj + 1
    }
    ai = ai + 1
  }
  create_lexical_bindings(rt, switch_env, all_bodies)
  let mut start = -1
  let mut i = 0
  while i < cases.length() {
    let (ce, _) = cases[i]
    match ce {
      Some(x) => {
        let cv = match expr_comp(rt, switch_env, this_v, x) {
          Ok(y) => y
          Err(out) => return out
        }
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
  if start < 0 {
    return normal_c(VUndefined)
  }
  let mut v = VUndefined
  let mut j = start
  while j < cases.length() {
    let (_, body) = cases[j]
    let s = eval_stmt_list_comp(rt, switch_env, switch_env, this_v, body)
    // 14.12.2 CaseBlockEvaluation step 3: an abrupt completion is
    // returned as ? UpdateEmpty(R, V) instead of falling through to the
    // next CaseClause. loop_iter treats an unlabelled CContinue as "next
    // iteration" (correct for loops, wrong for switch), so short-circuit
    // it here; CBreak keeps loop_iter's established normal_c(next).
    match s.kind {
      CContinue => return update_empty(s, v)
      _ => ()
    }
    match loop_iter(rt, s, v, label, true) {
      Ok(nv) => v = nv
      Err(out) => return out
    }
    j = j + 1
  }
  normal_c(v)
}

///|
/// 14.3.1.1 / 8.4.5: desugar_using wraps a UsingDeclaration initializer as
/// `__jsmb_using_stack.use(<init>)`. The SVar NamedEvaluation gate sees an
/// ECall instead of the anonymous function definition, so
/// `await using fn = function(){}` lost its inferred name. Recognise only
/// this exact wrapper; ds_use returns the ORIGINAL value (Ok(v)), so
/// naming the ECall result is equivalent to naming <init>.
fn using_stack_init_anon(x : Expr) -> Bool {
  match x {
    ECall(EMember(EIdent(sn), "use"), args, false) =>
      sn == "__jsmb_using_stack" &&
      args.length() == 1 &&
      spec_is_anonymous_function_definition(args[0])
    _ => false
  }
}

///|
/// Statement evaluation. Every arm produces a Completion Record; there is no
/// delegation to a second statement evaluator.
fn eval_stmt_comp(rt : RT, env : Int32, this_v : Value, s : Stmt) -> Comp {
  if tick(rt) == false {
    return internal_c("host execution budget exceeded")
  }
  match s {
    SEmpty | SDebugger | SUsing(_, _) => empty_c(CNormal, "")
    SExpr(e) => eval_expr(rt, env, this_v, e)
    SVar(k, decls) => {
      // 8.2.6: `var` binds in the nearest Function/Global Environment;
      // `let`/`const` stay in the current (block) environment.
      let target = if k is KVar { var_target_env(rt, env) } else { env }
      let mut i = 0
      while i < decls.length() {
        let (pat, init) = decls[i]
        // 14.11 with: `var x = v` creates the binding in the function/global
        // record, but the ASSIGNMENT is a PutValue on an IdentifierReference
        // resolved from the CURRENT environment. Inside `with (o)` that
        // reference resolves to o.x, so o receives the value. Binding the
        // initializer directly into `target` (the old behaviour) skipped
        // the object environment entirely and failed the whole with cluster.
        let ident_name = match pat {
          PatIdent(n) => n
          _ => ""
        }
        if k is KVar && ident_name != "" && ident_name != "_hole" {
          // B.3.5 / 8.2.6: a `var` declaration statement only CREATES a
          // missing binding in the variable environment; it must NOT
          // re-initialize an existing one. bind_pattern ->
          // env_initialize_binding assigns VUndefined unconditionally,
          // which wiped the outer `foo` ("prior to throw") when a catch
          // block contained `var foo = ...` (B.3.5 catch-redeclared-*).
          // The initializer's PutValue below still resolves from the
          // current scope chain, so it correctly targets the catch
          // parameter; only the hoisting half needs the guard.
          let had_binding = rt.envs[target].vars.contains(ident_name) ||
            rt.envs[target].uninit.contains(ident_name) ||
            // 19.2.1.3: a deleted eval var binding keeps a tombstone so
            // a later `var x;` in the same eval does not resurrect it
            // (var-env-var-init-local-new-delete.js).
            rt.envs[target].deletable.contains(ident_name)
          if had_binding == false {
            let _ = match bind_pattern(rt, target, env, pat, VUndefined) {
              Ok(__jsmb_v) => __jsmb_v
              Err(f) => return comp_of_flow(f)
            }
          }
          match init {
            Some(x) => {
              // 13.3.3.2 step 2: ResolveBinding happens BEFORE the
              // Initializer is evaluated. A with-object property deleted by
              // the initializer must still receive the PutValue through the
              // already-created property Reference.
              let r = resolve_binding(rt, env, ident_name)
              // 8.4.5: an anonymous class on a declaration initializer
              // gets its binding name BEFORE static field initializers run.
              let saved_cn = rt.pending_class_name[0]
              if x is EClass(None, _, _) {
                rt.pending_class_name[0] = ident_name
              }
              let raw = match expr_comp(rt, env, this_v, x) {
                Ok(y) => {
                  rt.pending_class_name[0] = saved_cn
                  y
                }
                Err(out) => {
                  rt.pending_class_name[0] = saved_cn
                  return out
                }
              }
              let v = if spec_is_anonymous_function_definition(x) ||
                using_stack_init_anon(x) {
                named_evaluation(rt, raw, ident_name)
              } else {
                raw
              }
              let _ = match put_value(rt, r, v) {
                Ok(__jsmb_v) => __jsmb_v
                Err(f) => return comp_of_flow(f)
              }
            }
            None => ()
          }
        } else {
          let v = match init {
            Some(x) => {
              let saved_cn = rt.pending_class_name[0]
              if x is EClass(None, _, _) {
                rt.pending_class_name[0] = ident_name
              }
              let raw = match expr_comp(rt, env, this_v, x) {
                Ok(y) => {
                  rt.pending_class_name[0] = saved_cn
                  y
                }
                Err(out) => {
                  rt.pending_class_name[0] = saved_cn
                  return out
                }
              }
              // 8.4.5 NamedEvaluation for `let/const f = function(){}`,
              // and for the desugared `using f = function(){}` wrapper.
              if spec_is_anonymous_function_definition(x) ||
                using_stack_init_anon(x) {
                let nm = match pat {
                  PatIdent(n) => n
                  _ => ""
                }
                named_evaluation(rt, raw, nm)
              } else {
                raw
              }
            }
            None => VUndefined
          }
          match bind_pattern(rt, target, env, pat, v) {
            Ok(_) => ()
            Err(f) => return comp_of_flow(f)
          }
          // 8.2.3 IsConstantDeclaration / 9.1.1.1.3 CreateImmutableBinding.
          if spec_is_constant_declaration(s) {
            spec_mark_const(rt, target, pat)
          }
        }
        i = i + 1
      }
      empty_c(CNormal, "")
    }
    SBlock(stmts) => eval_block_comp(rt, env, this_v, stmts)
    SIf(c, a, b) => {
      let cv = match expr_comp(rt, env, this_v, c) {
        Ok(x) => x
        Err(out) => return out
      }
      // 14.3.3 step 5: Return Completion(UpdateEmpty(stmtCompletion,
      // undefined)). An empty body must NOT inherit the StatementList's
      // previous value via 13.1.7 step 4 — the no-else branch below
      // already returns a non-empty undefined for exactly this reason.
      if to_boolean(cv, rt) {
        update_empty(eval_stmt_comp(rt, env, this_v, a), VUndefined)
      } else {
        match b {
          Some(x) =>
            update_empty(eval_stmt_comp(rt, env, this_v, x), VUndefined)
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
      eval_for_in_comp(rt, env, this_v, k, pat, None, rhs, body, is_of, "")
    SForInAssign(lhs, rhs, body, is_of) =>
      eval_for_in_comp(
        rt,
        env,
        this_v,
        KVar,
        PatIdent("_hole"),
        Some(lhs),
        rhs,
        body,
        is_of,
        "",
      )
    SForAwaitOf(k, pat, rhs, body) =>
      eval_for_await_comp(rt, env, this_v, k, pat, None, rhs, body, "")
    SForAwaitAssign(lhs, rhs, body) =>
      eval_for_await_comp(
        rt,
        env,
        this_v,
        KVar,
        PatIdent("_hole"),
        Some(lhs),
        rhs,
        body,
        "",
      )
    SReturn(e) =>
      match e {
        Some(x) => {
          // 14.x: a call is in tail position ONLY when it IS the whole
          // return operand. `return n * f(n-1)` must NOT tag f(n-1) as a
          // tail call (fact(6) would become NaN); only `return f(...)` and
          // `return f\`...\`` qualify. The flag is saved/restored so nested
          // function bodies see their own.
          // 14.x: HasCallInTailPosition with argument `call`. The
          // previous projection only tagged a bare ECall / tagged
          // template, so `return null ?? f(n-1)` and friends fell back
          // to nested frames and hit max_call_depth at 100000 iterations.
          let direct = expr_has_call_in_tail(x)
          let saved_tp = rt.tail_pos[0]
          rt.tail_pos[0] = direct
          let c = expr_comp(rt, env, this_v, x)
          rt.tail_pos[0] = saved_tp
          match c {
            Ok(v) => return_c(v)
            Err(out) => out
          }
        }
        None => return_c(VUndefined)
      }
    SBreak(l) =>
      break_c(
        match l {
          Some(x) => x
          None => ""
        },
      )
    SContinue(l) =>
      continue_c(
        match l {
          Some(x) => x
          None => ""
        },
      )
    SThrow(e) =>
      match expr_comp(rt, env, this_v, e) {
        Ok(v) => throw_c(v)
        Err(out) => out
      }
    // 14.11 with Statement: ToObject(expr) becomes a fresh Object
    // Environment Record. The body keeps its own lexical `this` (a with
    // environment has no this binding), and `var` declarations still target
    // the nearest function/global record via var_target_env.
    SWith(obj_expr, body) =>
      match expr_comp(rt, env, this_v, obj_expr) {
        Err(out) => out
        Ok(ov0) => {
          // 7.1.18 ToObject(undefined|null) throws TypeError. This is NOT
          // Object(value) (20.1.1.1), which would create a fresh object.
          if is_nullish(ov0) {
            return throw_c(
              error_obj(
                rt, "TypeError", "Cannot convert undefined or null to object",
              ),
            )
          }
          let ov = ch20_to_object_value(rt, ov0)
          let oid = obj_id_of(ov)
          if oid < 0 {
            throw_c(
              error_obj(
                rt, "TypeError", "with: cannot convert object expression",
              ),
            )
          } else {
            let with_env = new_object_env(rt, env, oid)
            // 13.11.7 step 10: a normal EMPTY body completion becomes
            // NormalCompletion(undefined), a NON-empty undefined that
            // replaces the StatementList's previous value. step 11
            // returns every other completion unchanged.
            let c = eval_stmt_comp(rt, with_env, this_v, body)
            // 13.11.7 step 9: `Return Completion(UpdateEmpty(C, undefined))`
            // has NO [[Type]] special case. yb1760 covered only CNormal;
            // an abrupt EMPTY CBreak/CContinue was left for the enclosing
            // StatementList to fill with its previous value (6), so
            // with/cptn-abrupt-empty.js got 6 instead of undefined.
            if is_empty_value(c) {
              update_empty(c, VUndefined)
            } else {
              c
            }
          }
        }
      }
    STry(body, cc, fin) => eval_try_comp(rt, env, this_v, body, cc, fin)
    SSwitch(disc, cases) => eval_switch_comp(rt, env, this_v, disc, cases, "")
    SFunc(n, params, body, is_async, is_gen) => {
      // Annex B.3.3: this branch is reached only for a FunctionDeclaration
      // in Statement position (an if-clause / labelled item / loop body),
      // never for a StatementListItem (handled by eval_stmt_list_comp).
      // B.3.3.2 binds a fresh function on each execution.
      // B.3.3.2: the declaration creates a fresh declarative environment
      // holding a mutable binding `f`, and InstantiateFunctionObject closes
      // over THAT environment. The function body's `f = 123` therefore
      // updates the block-scoped binding while the var-scoped shadow
      // binding (published below) stays a callable function.
      let fenv = new_env(rt, env)
      let f = make_func(
        rt,
        n,
        params,
        body,
        fenv,
        false,
        is_async,
        VUndefined,
        "",
      )
      if is_gen {
        let brand = if is_async {
          "_is_async_generator"
        } else {
          "_is_generator"
        }
        rt.funcs[func_id_of(f)].props[brand] = VBool(true)
        if is_async {
          ch27_fix_async_gen_proto(rt, f)
        } else {
          ch27_fix_gen_proto(rt, f)
        }
      }
      // 27.7 / 10.2.4: same cleanup for AsyncFunction declarations.
      if is_async && is_gen == false {
        let pfid = func_id_of(f)
        let _ = rt.funcs[pfid].props.remove("prototype")
        let _ = rt.funcs[pfid].props.remove(ch20_desc_key("prototype"))
      }
      rt.envs[fenv].vars[n] = f
      // B.3.3.3/3.3.4: publish the same function object to the var-scoped
      // shadow binding (global object property / eval varEnv / FunctionBody).
      annexb_eval_publish(rt, env, n, f)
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
      // Consecutive labels share one statement, so collect the whole chain
      // into the current loop's label set (an inner loop swaps and restores
      // the cell, keeping the outer set intact across its body).
      let lset : Array[String] = []
      lset.push(label)
      let mut cur = inner
      let mut walking = true
      while walking {
        match cur {
          SLabel(n, b) => {
            lset.push(n)
            cur = b
          }
          _ => walking = false
        }
      }
      let saved_lset = rt.loop_labels[0]
      rt.loop_labels[0] = lset
      let r = match cur {
        SWhile(c, body) => eval_while_comp(rt, env, this_v, c, body, label)
        SDoWhile(body, c) => eval_do_while_comp(rt, env, this_v, body, c, label)
        SFor(init, test_expr, update, body) =>
          eval_for_comp(rt, env, this_v, init, test_expr, update, body, label)
        SForIn(k, pat, rhs, body, is_of) =>
          eval_for_in_comp(
            rt,
            env,
            this_v,
            k,
            pat,
            None,
            rhs,
            body,
            is_of,
            label,
          )
        SForInAssign(lhs, rhs, body, is_of) =>
          eval_for_in_comp(
            rt,
            env,
            this_v,
            KVar,
            PatIdent("_hole"),
            Some(lhs),
            rhs,
            body,
            is_of,
            label,
          )
        SForAwaitOf(k, pat, rhs, body) =>
          eval_for_await_comp(rt, env, this_v, k, pat, None, rhs, body, label)
        SForAwaitAssign(lhs, rhs, body) =>
          eval_for_await_comp(
            rt,
            env,
            this_v,
            KVar,
            PatIdent("_hole"),
            Some(lhs),
            rhs,
            body,
            label,
          )
        SSwitch(disc, cases) =>
          eval_switch_comp(rt, env, this_v, disc, cases, label)
        _ => eval_stmt_comp(rt, env, this_v, inner)
      }
      rt.loop_labels[0] = saved_lset
      match r.kind {
        CBreak =>
          if array_has(lset, r.target) {
            normal_c(comp_value(r))
          } else {
            r
          }
        CContinue =>
          if array_has(lset, r.target) {
            normal_c(comp_value(r))
          } else {
            r
          }
        _ => r
      }
    }
  }
}
