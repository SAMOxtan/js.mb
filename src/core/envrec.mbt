/// ECMA-262 17th edition, 9.1 Environment Records / 16.1.5 GDI.
///
/// Reuses the clause 8 static semantics in spec_semantics.mbt for
/// BoundNames, LexicallyDeclaredNames and TopLevelVarDeclaredNames, so the
/// declaration-instantiation pass and the early-error pass cannot diverge.

///|
/// 13.2.13 / 14.2.1 BlockDeclarationInstantiation (lexical subset):
/// create `let` / `const` / class bindings as *uninitialized* TDZ slots in
/// the Environment Record before evaluating the StatementList.
fn create_lexical_bindings(rt : RT, env : Int32, stmts : Array[Stmt]) -> Unit {
  let lex : Array[String] = []
  let fnames : Array[String] = []
  spec_lexically_declared_names(stmts, lex, fnames, false)
  let mut i = 0
  while i < lex.length() {
    if rt.envs[env].uninit.contains(lex[i]) == false {
      rt.envs[env].uninit[lex[i]] = true
    }
    i = i + 1
  }
}

///|
/// 9.1.1.1.4 InitializeBinding: clear the TDZ slot and write the value.
fn env_initialize_binding(
  rt : RT,
  env : Int32,
  name : String,
  v : Value,
) -> Unit {
  let e = rt.envs[env]
  if e.uninit.contains(name) {
    let _ = e.uninit.remove(name)
  }
  e.vars[name] = v
}

///|
fn env_clear_tdz_name(rt : RT, env : Int32, name : String) -> Unit {
  if rt.envs[env].uninit.contains(name) {
    let _ = rt.envs[env].uninit.remove(name)
  }
}

///|
fn tdz_error(rt : RT, name : String) -> Flow {
  FThrow(
    error_obj(
      rt,
      "ReferenceError",
      "Cannot access '" + name + "' before initialization",
    ),
  )
}

///|
/// 9.1.1.4.1 HasBinding for the Global Environment Record's object record.
/// Walk the global object's prototype chain (Object.prototype etc.), not
/// just its own properties. The value `undefined` of a present property is
/// still a binding, so this must be an existence check, not a value read.
/// 9.1.1.4 / 9.3: the object record of the RUNNING realm's Global
/// Environment Record. A realm-specific built-in (other.eval,
/// other.Function) publishes its realm global through call_value; reads
/// of global bindings inside that code must see THAT realm's intrinsics
/// (get-value-prop-base-primitive-realm.js,
/// wrapped-function-proto-from-caller-realm.js).
fn current_global(rt : RT) -> Int32 {
  if rt.active_realm_global.length() > 0 && rt.active_realm_global[0] >= 0 {
    rt.active_realm_global[0]
  } else {
    rt.global[0]
  }
}

///|
fn global_has_binding(rt : RT, name : String) -> Bool {
  // 9.1.1.4.1: HasBinding MUST match set_mutable_binding's object record,
  // which is still rt.global[0]. Using current_global here made a realm
  // global property look bound while the assignment went to the main
  // global (splitter-proto-from-ctor-realm.js).
  let g = rt.global[0]
  if g < 0 || g >= rt.objs.length() {
    return false
  }
  let mut cur = g
  let mut hops = 0
  while cur >= 0 && cur < rt.objs.length() && hops < 64 {
    let o = rt.objs[cur]
    if o.props.contains(name) {
      return true
    }
    cur = o.proto[0]
    hops = hops + 1
  }
  false
}

///|
/// 9.1.1.4: the object record of a Global Environment Record is the global
/// object bound to THAT env (fix28b stamps it under `\0realm_global`).
/// Reading it from the call stack's active realm redirected main-realm
/// identifier reads into another realm after `other.eval(...)`.
fn global_obj_of_env(rt : RT, env : Int32) -> Int32 {
  if env >= 0 && env < rt.envs.length() {
    match rt.envs[env].vars.get(char_of(0) + "realm_global") {
      Some(VNum(d)) => d.to_int()
      _ => rt.global[0]
    }
  } else {
    rt.global[0]
  }
}

///|
/// 9.1.1.1.6 GetBindingValue ( N, S ), with the TDZ invariant.
/// `env` is the *owning* Environment Record produced by resolve_binding
/// (reference.mbt); no second chain walk is performed here.
fn env_get_binding_value(
  rt : RT,
  env : Int32,
  name : String,
) -> Result[Value, Flow] {
  // 9.1.1.5.1 GetBindingValue: an indirect (import) binding is resolved
  // against the TARGET module's Environment Record on EVERY read. This is
  // the whole live-binding mechanism. The loop (not recursion) keeps long
  // re-export chains from overflowing the wasm-gc stack; `resolveSet` at
  // link time already proved the graph acyclic for each resolution.
  let mut cur_env = env
  let mut cur_name = name
  let mut hops = 0
  while cur_env >= 0 && cur_env < rt.envs.length() && hops < 64 {
    let e = rt.envs[cur_env]
    if e.import_mod.contains(cur_name) {
      let tm = e.import_mod[cur_name]
      let tn = e.import_name[cur_name]
      if tm < 0 || tm >= rt.modules.length() {
        return Err(
          FThrow(
            error_obj(
              rt,
              "ReferenceError",
              "Cannot access '" + cur_name + "' before initialization",
            ),
          ),
        )
      }
      let target_env = rt.modules[tm].env
      if target_env < 0 || target_env >= rt.envs.length() {
        return Err(
          FThrow(
            error_obj(
              rt,
              "ReferenceError",
              "Cannot access '" + cur_name + "' before initialization",
            ),
          ),
        )
      }
      cur_env = target_env
      cur_name = tn
      hops = hops + 1
      continue
    }
    if e.uninit.contains(cur_name) {
      return Err(tdz_error(rt, cur_name))
    }
    if e.vars.contains(cur_name) {
      return Ok(e.vars[cur_name])
    }
    return Ok(get_prop(rt, global_obj_of_env(rt, cur_env), cur_name))
  }
  Err(
    FThrow(
      error_obj(
        rt,
        "ReferenceError",
        "Cannot access '" + name + "' before initialization",
      ),
    ),
  )
}

///|
/// 9.1.1.1.5 SetMutableBinding ( N, V, S ), with TDZ + const invariants.
fn env_set_mutable_binding(
  rt : RT,
  env : Int32,
  name : String,
  v : Value,
  strict : Bool,
) -> Result[Unit, Flow] {
  let e = rt.envs[env]
  // 9.1.1.5.1: an import binding is immutable. Module code is always
  // strict, so assignment to it is a TypeError (not a silent no-op).
  if e.import_mod.contains(name) {
    return Err(
      FThrow(error_obj(rt, "TypeError", "Assignment to constant variable.")),
    )
  }
  // 16.2.1.4: the synthetic `*default*` binding is initialized by the
  // parser-emitted assignment for `export default AssignmentExpression`.
  // It is immutable afterwards, but its FIRST write is InitializeBinding,
  // not SetMutableBinding (otherwise the TDZ check below rejects it).
  if name == "*default*" && e.uninit.contains(name) {
    let _ = e.uninit.remove(name)
    e.vars[name] = v
    e.consts[name] = true
    return Ok(())
  }
  if e.uninit.contains(name) {
    return Err(tdz_error(rt, name))
  }
  // `consts[N]` records whether the immutable binding is a STRICT binding.
  // A `const` declaration creates one with S=true (9.1.1.1.5 step 2 forces
  // S to true even in sloppy code). A named function expression's own name
  // is CreateImmutableBinding(name, false): assignment is a silent no-op in
  // sloppy code and a TypeError in strict code (15.2.5 / 9.2.10).
  match e.consts.get(name) {
    Some(is_strict_binding) =>
      if is_strict_binding || strict {
        return Err(
          FThrow(error_obj(rt, "TypeError", "Assignment to constant variable.")),
        )
      } else {
        return Ok(())
      }
    None => ()
  }
  if e.vars.contains(name) {
    // 9.1.1.4.6 SetMutableBinding (Object Environment Record) is
    // ? Set(bindingObject, N, V, S): a non-writable own data property
    // rejects the write. The global object's undefined / NaN / Infinity
    // are W=false E=false C=false (19.1.1-19.1.3), so strict `NaN = 12`
    // must throw TypeError rather than mutate the declarative mirror.
    if e.kind == "global" {
      let g = match e.vars.get(char_of(0) + "realm_global") {
        Some(VNum(d)) => d.to_int()
        _ => rt.global[0]
      }
      if spec_has_own_prop(rt, VObj(g), name) &&
        ch20_flag_at(ch20_flags_of(rt, VObj(g), name), 0) == false {
        if strict {
          return Err(
            FThrow(
              error_obj(
                rt, "TypeError",
                "Cannot assign to read only property '" + name + "'",
              ),
            ),
          )
        }
        return Ok(())
      }
    }
    e.vars[name] = v
    // 10.4.4.2 [[ParameterMap]]: a mapped formal parameter writes through
    // to arguments[i] (mapped-arguments-* / nonconfigurable-* families).
    args_sync_from_param(rt, env, name, v)
    // 9.1.1.4.6 SetMutableBinding on the Global Environment Record:
    // the declarative record mirrors the global OBJECT's property
    // (CreateGlobalVarBinding installed it). Without this sync a
    // top-level `var v = 1` left globalThis.v undefined while plain
    // `v` read 1 (unscopables-with*.js final assertion).
    // annexb_eval_publish uses the same channel; the own-prop guard
    // keeps internal _b33_* markers out of the global object.
    if e.kind == "global" {
      let g = match e.vars.get(char_of(0) + "realm_global") {
        Some(VNum(d)) => d.to_int()
        _ => rt.global[0]
      }
      if spec_has_own_prop(rt, VObj(g), name) {
        set_prop(rt, g, name, v)
      }
    }
    return Ok(())
  }
  if strict {
    return Err(
      FThrow(error_obj(rt, "ReferenceError", name + " is not defined")),
    )
  }
  set_prop(rt, rt.global[0], name, v)
  Ok(())
}

///|
/// `var` is function/global scoped, never block scoped (8.2.6). Walk out of
/// declarative block environments to the nearest Function / Global / Module
/// Environment Record.
fn var_target_env(rt : RT, env : Int32) -> Int32 {
  // 10.2.1.1: a non-simple parameter list has a separate varEnv; the
  // parameterEnv records it under `_var_env` so eval / var declarations
  // starting from a default-expression environment land on the right
  // Environment Record instead of the parameterEnv itself.
  if env >= 0 && env < rt.envs.length() {
    match rt.envs[env].vars.get("_var_env") {
      Some(VNum(d)) => {
        let ve = d.to_int()
        if ve >= 0 && ve < rt.envs.length() {
          return ve
        }
      }
      _ => ()
    }
  }
  let mut cur = env
  let mut hops = 0
  while cur >= 0 && cur < rt.envs.length() && hops < 64 {
    // 19.2.1.3 / 18.2.1.1: a STRICT direct eval owns its varEnv == its
    // own new lexEnv, so a `var` inside the eval (even in a nested block)
    // must never walk past that record into the caller's function env.
    // The marker is installed only on that strict-eval lexEnv and points
    // at ITSELF, so ordinary FunctionBody / parameterEnv chains are
    // untouched (var-env-var-strict-caller / -source families).
    if rt.envs[cur].vars.contains("_own_var_env") {
      return cur
    }
    let k = rt.envs[cur].kind
    if k == "function" || k == "global" || k == "module" {
      return cur
    }
    cur = rt.envs[cur].parent[0]
    hops = hops + 1
  }
  0
}

///|
/// B.3.3.3 Changes to EvalDeclarationInstantiation: a FunctionDeclaration
/// in a Block / If / Switch / labelled / loop Statement position gets a
/// var-scoped shadow binding in eval's target variable environment. The
/// marker is installed on that environment for the duration of one eval
/// call, so the ordinary declaration-instantiation paths stay untouched.
fn annexb_eval_active(rt : RT, env : Int32) -> Bool {
  let ve = var_target_env(rt, env)
  rt.envs[ve].vars.contains("_b33_eval") ||
  rt.envs[ve].vars.contains("_b33_annexb")
}

///|
fn annexb_eval_blocked(rt : RT, env : Int32, name : String) -> Bool {
  let ve = var_target_env(rt, env)
  // B.3.3.2/3.3.4 step 1.a.ii: the Script/FunctionBody channel keeps its
  // own lexical-blocker set, independent of eval's _b33_blockers so a
  // stale eval blocker cannot suppress an ordinary script publication.
  // This set is populated by GlobalDeclarationInstantiation / FunctionBody
  // BEFORE the _b33_annexb marker exists, so it must be read
  // unconditionally; binding its read to that marker made every
  // skip-early-err / skip-param case lose its blocker.
  match rt.envs[ve].vars.get("_b33_annexb_blockers") {
    Some(VStr(x)) =>
      if str_contains(x, "\u{1}" + name + "\u{1}") {
        return true
      }
    _ => ()
  }
  // EvalDeclarationInstantiation owns _b33_blockers; only consult it while
  // the eval marker is active on this var env.
  if rt.envs[ve].vars.contains("_b33_eval") == false {
    return false
  }
  match rt.envs[ve].vars.get("_b33_blockers") {
    Some(VStr(x)) => str_contains(x, "\u{1}" + name + "\u{1}")
    _ => false
  }
}

///|
fn annexb_eval_publish(rt : RT, env : Int32, name : String, v : Value) -> Unit {
  if annexb_eval_active(rt, env) == false {
    return
  }
  // B.3.3.3 step 1.a.ii: a lexical declaration of the same name in the
  // current environment suppresses the var-scoped shadow binding.
  if rt.envs[env].uninit.contains(name) || rt.envs[env].consts.contains(name) {
    return
  }
  // B.3.3.3 step 1.a.ii: a same-named lexical declaration in the eval
  // Script suppresses the shadow binding (skip-early-err family).
  if annexb_eval_blocked(rt, env, name) {
    return
  }
  let ve = var_target_env(rt, env)
  // B.3.3.4 skip-param: a parameter name suppresses the FunctionBody
  // channel's shadow binding. The eval channel has its own blocker set
  // and must NOT consult this one (no-skip-param family).
  if rt.envs[ve].vars.contains("_b33_eval") == false {
    match rt.envs[ve].vars.get("_b33_param_blockers") {
      Some(VStr(x)) => if str_contains(x, "\u{1}" + name + "\u{1}") { return }
      _ => ()
    }
  }
  // B.3.3.2/3.3.3/3.3.4: the block's publication is
  // SetMutableBinding(F, f, false), so EVERY execution of the block
  // updates the var-scoped shadow binding, even when an earlier block
  // already gave it a function value (global-*-existing-block-fn-update).
  // For a Global Environment Record the binding IS the global object's
  // property (8.1.1.4 / B.3.3.3 CreateGlobalVarBinding), and reads go
  // through get_prop(rt.global[0]). set_prop on an existing key only
  // replaces o.props[key], leaving the attribute record (and therefore
  // enumerable:false from Object.defineProperty) intact.
  rt.envs[ve].vars[name] = v
  // FunctionBody hoisting installs var-scoped FunctionDeclarations in the
  // body's lexical env (a child of varEnv), not in varEnv itself. Updating
  // only varEnv therefore leaves `f` in the body env pointing at the outer
  // declaration after a block-level `function f` was published
  // (*-existing-fn-update.js, 6 cases). Mirror the value into every
  // intermediate record that already owns an initialized binding of that
  // name; TDZ/const bindings live in uninit/consts and are left alone.
  let mut c = env
  let mut ch = 0
  while c != ve && ch < 64 {
    if rt.envs[c].vars.contains(name) &&
      rt.envs[c].uninit.contains(name) == false {
      rt.envs[c].vars[name] = v
    }
    if rt.envs[c].parent.length() == 0 {
      break
    }
    c = rt.envs[c].parent[0]
    ch = ch + 1
  }
  // B.3.3.1 step 3.f: the running execution context's environment also
  // observes the published function. This stays INSIDE the guard, so a
  // lexical blocker (skip-early-err family) suppresses both writes.
  rt.envs[env].vars[name] = v
  // Both channels matter: the var-scoped shadow binding is what the
  // *-global-update / *-global-block-scoping families observe, while a
  // pre-existing global object property is what GetValue resolves through.
  if rt.envs[ve].kind == "global" &&
    spec_has_own_prop(rt, VObj(rt.global[0]), name) {
    set_prop(rt, rt.global[0], name, v)
  }
}

///|
/// 19.2.1.3 EvalDeclarationInstantiation step 8: pre-create every
/// VarDeclaredName in the target variable environment as undefined.
/// 19.2.1.3 step 7.b: the names whose bindings are installed by
/// CreateGlobalFunctionBinding (rather than CreateGlobalVarBinding).
/// Only top-level FunctionDeclarations; Annex B block functions take the
/// B.3.3.3 channel and have their own publication rules.
fn spec_eval_func_decl_names(stmts : Array[Stmt], out : Array[String]) -> Unit {
  let mut i = 0
  while i < stmts.length() {
    match stmts[i] {
      SFunc(n, _, _, _, _) => out.push(n)
      SLabel(_, body) =>
        match body {
          SFunc(n, _, _, _, _) => out.push(n)
          _ => ()
        }
      _ => ()
    }
    i = i + 1
  }
}

///|
fn eval_decl_instantiation(
  rt : RT,
  stmts : Array[Stmt],
  env : Int32,
  is_sloppy : Bool,
) -> Result[Unit, Flow] {
  let names : Array[String] = []
  spec_top_level_var_declared_names(stmts, names)
  // Strict eval owns its varEnv == the new lexEnv; sloppy eval targets
  // the caller's variable environment (jillclimb EvalCaller.variables).
  let ve = if is_sloppy { var_target_env(rt, env) } else { env }
  // 19.2.1.3 step 5.a / 9.1.1.4.12 HasLexicalDeclaration: a sloppy eval
  // whose varEnv is the global Environment Record must NOT create a global
  // var declaration shadowed by a top-level let / const / class binding.
  // The global DeclarativeRecord is env 0's `global_lex_env` child, so the
  // ordinary step 5.d walk (lexEnv -> varEnv) cannot see it.
  // (var-env-global-lex-non-strict.js, var-env-gloabl-lex-strict-caller.js)
  if is_sloppy && ve >= 0 && ve < rt.envs.length() &&
    rt.envs[ve].kind == "global" {
    let mut gi = 0
    while gi < names.length() {
      if spec_global_has_lexical_declaration(rt, names[gi]) {
        return Err(
          FThrow(
            error_obj(
              rt, "SyntaxError",
              "eval var declaration conflicts with a global lexical binding",
            ),
          ),
        )
      }
      gi = gi + 1
    }
  }
  // 19.2.1.3 step 6.c (sloppy only): walk from lexEnv up to (but
  // excluding) varEnv. A non-object Environment Record that already
  // binds a VarDeclaredName makes `eval("var a = 42")` inside a default
  // parameter expression a SyntaxError (eval-var-scope-syntax-err.js).
  // 18.2.1.1 step 11: an INDIRECT eval is global code; lexEnv and
  // varEnv are the SAME Realm global Environment Record, so step 6.c's
  // lexEnv -> varEnv walk must not run at all. The engine splits the
  // global record into env 0 + a `global_lex_env` child, and walking
  // through that child made `var` collide with unrelated top-level
  // `let` bindings (var-env-lower-lex-non-strict.js).
  let is_direct_eval = rt.eval_direct.length() > 0 && rt.eval_direct[0]
  if is_sloppy && is_direct_eval && ve != env {
    // 19.2.1.3 step 5.d: the walk is lexEnv -> varEnv. A non-simple
    // parameter list stores its separate varEnv in `_var_env`, and that
    // env is a DESCENDANT of parameterEnv, not an ancestor. Walking up
    // from `env` then never reaches ve and falls through to the global
    // record, where an ordinary `var x` binding is mistaken for a
    // lexical conflict (scope-*-meth-param-*-var-* family).
    let mut stop = ve
    let mut probe = env
    let mut ph = 0
    let mut on_chain = false
    while probe >= 0 && probe < rt.envs.length() && ph < 64 {
      if probe == ve {
        on_chain = true
      }
      probe = rt.envs[probe].parent[0]
      ph = ph + 1
    }
    if on_chain == false && ve >= 0 && ve < rt.envs.length() {
      stop = rt.envs[ve].parent[0]
    }
    let mut cur = env
    let mut hops = 0
    while cur != ve && cur >= 0 && cur < rt.envs.length() && hops < 64 {
      if rt.envs[cur].kind != "object" &&
        rt.envs[cur].vars.contains(char_of(0) + "catch_env") == false {
        let mut vi = 0
        while vi < names.length() {
          let n = names[vi]
          if rt.envs[cur].vars.contains(n) ||
            rt.envs[cur].consts.contains(n) ||
            rt.envs[cur].uninit.contains(n) {
            return Err(
              FThrow(
                error_obj(
                  rt, "SyntaxError", "eval var declaration conflicts with a lexical binding",
                ),
              ),
            )
          }
          vi = vi + 1
        }
      }
      if on_chain == false && cur == stop {
        break
      }
      cur = rt.envs[cur].parent[0]
      hops = hops + 1
    }
    // 10.2.1.1: a non-simple parameter list gets a separate body varEnv
    // recorded on the parameterEnv under `_var_env`. A sloppy direct eval
    // invoked from a DEFAULT PARAMETER expression has that parameterEnv as
    // its varEnv, so in this engine's two-environment model the formal's
    // TDZ binding lives in varEnv itself rather than in a third record
    // between lexEnv and varEnv. The spec's step-5.d walk still sees that
    // binding and throws SyntaxError; without this extra check `var a` hits
    // the TDZ and surfaces as a ReferenceError
    // (eval-var-scope-syntax-err family, 11 cases). Only uninit/consts
    // bindings are checked, so ordinary hoisted var bindings in a body
    // varEnv (which has no `_var_env` marker) are untouched.
    // Generator CEK body: lexical names are bound in varEnv itself, so
    // the lexEnv -> varEnv walk above cannot see them. A sloppy direct
    // `eval("var x")` must still throw SyntaxError when `let x` exists
    // in the generator body (scope-gen-meth-body-lex-distinct.js).
    match rt.envs[ve].vars.get("_gen_lex_names") {
      Some(VStr(packed)) =>
        if is_sloppy {
          let mut vi = 0
          while vi < names.length() {
            if str_contains(packed, char_of(1) + names[vi] + char_of(1)) {
              return Err(
                FThrow(
                  error_obj(
                    rt, "SyntaxError",
                    "eval var declaration conflicts with a lexical binding",
                  ),
                ),
              )
            }
            vi = vi + 1
          }
        }
      _ => ()
    }
    if rt.envs[ve].vars.contains("_var_env") {
      let mut vi = 0
      while vi < names.length() {
        let n = names[vi]
        if rt.envs[ve].uninit.contains(n) || rt.envs[ve].consts.contains(n) {
          return Err(
            FThrow(
              error_obj(
                rt, "SyntaxError", "eval var declaration conflicts with a lexical binding",
              ),
            ),
          )
        }
        vi = vi + 1
      }
    }
  }
  // Publish the lexical blocker set for annexb_eval_publish (same Script).
  let blk : Array[String] = []
  spec_eval_lexical_blockers(stmts, blk)
  let mut packed = "\u{1}"
  let mut k = 0
  while k < blk.length() {
    packed = packed + blk[k] + "\u{1}"
    k = k + 1
  }
  rt.envs[ve].vars["_b33_blockers"] = VStr(packed)
  let mut i = 0
  while i < names.length() {
    let n = names[i]
    if rt.envs[ve].vars.contains(n) == false &&
      annexb_eval_blocked(rt, env, n) == false {
      // 19.2.1.3 step 16.b.i / step 15.d.ii: CreateMutableBinding(N, true)
      // + InitializeBinding(N, undefined). D=true makes this binding
      // deletable by a sloppy `delete N` inside the same eval.
      rt.envs[ve].vars[n] = VUndefined
      rt.envs[ve].deletable[n] = true
    }
    i = i + 1
  }
  // 19.2.1.3 step 7.a: for a Global Environment Record, the eval
  // var/function names become OWN properties of the global object with
  // CreateGlobalVarBinding / CreateGlobalFunctionBinding(D=true):
  // W=true, E=true, C=true. Writing only rt.envs[ve].vars left
  // `var-env-var-init-global-new` without the property and
  // `var-env-func-init-global-update-configurable` with the stale
  // non-enumerable/non-writable attribute record.
  if rt.envs[ve].kind == "global" {
    let go = VObj(rt.global[0])
    let fnames : Array[String] = []
    spec_eval_func_decl_names(stmts, fnames)
    // 19.2.1.3 steps 9/10: CanDeclareGlobalFunction and
    // CanDeclareGlobalVar are checked for EVERY name BEFORE any binding
    // is created. The creation loop below stops at the first offending
    // name, so `function NaN(){}` sandwiched between two var/function
    // declarations used to leave the earlier ones already installed
    // (non-definable-function-with-function / -with-variable.js).
    let g_ext = spec_is_extensible(rt, go)
    let mut cgi = 0
    while cgi < fnames.length() {
      let n = fnames[cgi]
      let fl = ch20_flags_of(rt, go, n)
      if spec_has_own_prop(rt, go, n) == false {
        if g_ext == false {
          return Err(
            FThrow(
              error_obj(rt, "TypeError", "Cannot declare global function " + n),
            ),
          )
        }
      } else if ch20_flag_at(fl, 2) == false &&
        (
          ch20_is_accessor_mark(rt, go, n) ||
          (ch20_flag_at(fl, 0) && ch20_flag_at(fl, 1)) == false
        ) {
        return Err(
          FThrow(
            error_obj(rt, "TypeError", "Cannot declare global function " + n),
          ),
        )
      }
      cgi = cgi + 1
    }
    cgi = 0
    while cgi < names.length() {
      if spec_has_own_prop(rt, go, names[cgi]) == false && g_ext == false {
        return Err(
          FThrow(
            error_obj(
              rt,
              "TypeError",
              "Cannot declare global variable " + names[cgi],
            ),
          ),
        )
      }
      cgi = cgi + 1
    }
    let mut gi = 0
    while gi < names.length() {
      let n = names[gi]
      if spec_has_own_prop(rt, go, n) == false {
        // 9.1.1.4.16 CreateGlobalVarBinding(N, D=true): a fresh
        // property is created with W/E/C = true, but a non-extensible
        // global object makes DefinePropertyOrThrow fail with TypeError
        // (non-definable-global-var.js). jillclimb's
        // create_global_var_binding checks has_own_property first.
        if spec_is_extensible(rt, go) == false {
          return Err(
            FThrow(
              error_obj(rt, "TypeError", "Cannot declare global variable " + n),
            ),
          )
        }
        set_prop(rt, rt.global[0], n, VUndefined)
        ch20_set_flags(rt, go, n, true, true, true)
      } else if array_has(fnames, n) {
        // 9.1.1.4.17 CreateGlobalFunctionBinding: when the existing
        // property is non-configurable, only {value: V} is applied by
        // DefinePropertyOrThrow, which fails on a non-writable data
        // property (or an accessor). `function NaN(){}` in eval must
        // throw TypeError (non-definable-global-function/generator.js).
        let fl = ch20_flags_of(rt, go, n)
        if ch20_flag_at(fl, 2) == false && ch20_flag_at(fl, 0) == false {
          return Err(
            FThrow(
              error_obj(
                rt,
                "TypeError",
                "Cannot create global function binding " + n,
              ),
            ),
          )
        }
      }
      // 9.1.1.4.16 step 5 is conditional: a PRE-EXISTING own property
      // keeps its own attributes (var-env-*-init-global-exstng and
      // var-env-func-init-global-update-non-configurable). The eval
      // channel writes the value through SetMutableBinding only.
      gi = gi + 1
    }
  }
  // B.3.3.3 Changes to EvalDeclarationInstantiation: a non-strict eval
  // with Annex B block-level FunctionDeclarations also gets a var-scoped
  // shadow binding (initially undefined), so reading `f` BEFORE the block
  // executes yields undefined instead of a ReferenceError
  // (global-switch-dflt-eval-global-init and the whole *-no-init family).
  // Strict eval has NO Annex B semantics (block-decl-strict / onlyStrict).
  if is_sloppy {
    let annex : Array[String] = []
    spec_annexb_block_func_names(stmts, annex)
    let mut ai = 0
    while ai < annex.length() {
      let n = annex[ai]
      // 1.a.ii: a lexical declaration of the same name in the eval Script
      // suppresses the shadow binding (skip-early-err family). `blk` is
      // this eval's own blocker set; annexb_eval_publish consults it too.
      if array_has(blk, n) == false {
        // B.3.3.3 step 1.a.ii: a Global Environment Record creates the
        // shadow binding ONLY when the global object has no own property F.
        // A pre-existing property (notably non-enumerable, installed by
        // Object.defineProperty) must keep both its value and attributes:
        // *-existing-non-enumerable-global-init asserts `f === "x"` with
        // "binding is not reinitialized" before the block executes.
        let absent = rt.envs[ve].kind != "global" ||
          spec_has_own_prop(rt, VObj(rt.global[0]), n) == false
        if absent && rt.envs[ve].vars.contains(n) == false {
          rt.envs[ve].vars[n] = VUndefined
        }
        if absent && rt.envs[ve].kind == "global" {
          set_prop(rt, rt.global[0], n, VUndefined)
        }
      }
      ai = ai + 1
    }
  }
  Ok(())
}

///|
/// 16.1.5 GlobalDeclarationInstantiation (Script subset): hoist
/// TopLevelVarDeclaredNames into the Global Environment Record as
/// `undefined` before ScriptEvaluation. Function declarations are already
/// instantiated by hoist_func_decls; here we only pre-create their names.
/// 9.1.1.4.11 HasVarDeclaration(N): the global Environment Record's
/// [[VarNames]] is modelled by the own properties installed by
/// CreateGlobalVarBinding / CreateGlobalFunctionBinding on the global
/// object (writable, enumerable, non-configurable data properties).
fn spec_global_has_var_declaration(rt : RT, n : String) -> Bool {
  let gv = VObj(rt.global[0])
  if spec_has_own_prop(rt, gv, n) == false {
    return false
  }
  let fl = ch20_flags_of(rt, gv, n)
  ch20_flag_at(fl, 0) && ch20_flag_at(fl, 1) && ch20_flag_at(fl, 2) == false
}

///|
/// 9.1.1.4.12 HasLexicalDeclaration(N): the global DeclarativeRecord is
/// the child env recorded on env 0 by eval_block_comp (a fresh env holding
/// the top-level let / const / class bindings of every executed Script).
fn spec_global_has_lexical_declaration(rt : RT, n : String) -> Bool {
  let gk = char_of(0) + "global_lex_env"
  match rt.envs[0].vars.get(gk) {
    Some(VNum(d)) => {
      let e = d.to_int()
      if e >= 0 && e < rt.envs.length() {
        rt.envs[e].vars.contains(n) || rt.envs[e].uninit.contains(n)
      } else {
        false
      }
    }
    _ => false
  }
}

///|
fn global_decl_instantiation(rt : RT, stmts : Array[Stmt]) -> Unit {
  let names : Array[String] = []
  spec_top_level_var_declared_names(stmts, names)
  let mut i = 0
  while i < names.length() {
    let n = names[i]
    if rt.envs[0].vars.contains(n) == false {
      rt.envs[0].vars[n] = VUndefined
    }
    // 9.1.1.4.16 CreateGlobalVarBinding: a top-level `var` also becomes an
    // own property of the global object. Keeping both records in sync makes
    // the final global state observable through `global_keys`, and matches
    // `set_global`'s behaviour for built-in bindings.
    if spec_has_own_prop(rt, VObj(rt.global[0]), n) == false {
      set_prop(rt, rt.global[0], n, VUndefined)
      // 9.1.1.4.16 CreateGlobalVarBinding(N, D=false): the new global
      // object property is writable, enumerable, NON-configurable.
      // set_prop's default "111" made decl-var.js's
      // verifyProperty(..., configurable: false) fail. A pre-existing
      // property keeps its own attributes (step 5 is conditional).
      ch20_set_flags(rt, VObj(rt.global[0]), n, true, true, false)
    }
    i = i + 1
  }
  // B.3.3.2 Changes to GlobalDeclarationInstantiation: a NON-STRICT
  // Script with Annex B block-level FunctionDeclarations also gets a
  // var-scoped shadow binding (initially undefined); the block publishes
  // the function object through annexb_eval_publish when it executes.
  // Annex B is web-legacy semantics only: strict code has NO Annex B
  // semantics, so neither the shadow bindings nor the blocker set may
  // be installed for it (block-decl-strict / onlystrict families).
  let sloppy = rt.strict.length() == 0 || rt.strict[0] == false
  if sloppy {
    let annex : Array[String] = []
    spec_annexb_block_func_names(stmts, annex)
    let blk : Array[String] = []
    spec_eval_lexical_blockers(stmts, blk)
    let mut packed = "\u{1}"
    let mut bi = 0
    while bi < blk.length() {
      packed = packed + blk[bi] + "\u{1}"
      bi = bi + 1
    }
    rt.envs[0].vars["_b33_annexb_blockers"] = VStr(packed)
    let mut ai = 0
    while ai < annex.length() {
      let n = annex[ai]
      if annexb_eval_blocked(rt, 0, n) == false {
        if rt.envs[0].vars.contains(n) == false {
          rt.envs[0].vars[n] = VUndefined
        }
        if spec_has_own_prop(rt, VObj(rt.global[0]), n) == false {
          set_prop(rt, rt.global[0], n, VUndefined)
          // B.3.3.2 step 1.b.i: CreateGlobalFunctionBinding(F, undefined,
          // false) installs a writable, enumerable, NON-configurable own
          // property. set_prop defaults to configurable=true, which the
          // *-global-init family checks with verifyProperty.
          ch20_set_flags(rt, VObj(rt.global[0]), n, true, true, false)
        }
      }
      ai = ai + 1
    }
  }
}
