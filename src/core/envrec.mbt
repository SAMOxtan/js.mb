/// ECMA-262 17th edition, 9.1 Environment Records / 16.1.5 GDI.
///
/// Reuses the clause 8 static semantics in spec_semantics.mbt for
/// BoundNames, LexicallyDeclaredNames and TopLevelVarDeclaredNames, so the
/// declaration-instantiation pass and the early-error pass cannot diverge.

/// 13.2.13 / 14.2.1 BlockDeclarationInstantiation (lexical subset):
/// create `let` / `const` / class bindings as *uninitialized* TDZ slots in
/// the Environment Record before evaluating the StatementList.
fn create_lexical_bindings(rt : RT, env : Int, stmts : Array[Stmt]) -> Unit {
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

/// 9.1.1.1.4 InitializeBinding: clear the TDZ slot and write the value.
fn env_initialize_binding(rt : RT, env : Int, name : String, v : Value) -> Unit {
  let e = rt.envs[env]
  if e.uninit.contains(name) { let _ = e.uninit.remove(name) }
  e.vars[name] = v
}

/// Clear the TDZ slot for every name bound by a declaration pattern. Called
/// after bind_pattern has written the values (8.6.2.1 InitializeBoundName).
fn env_clear_tdz(rt : RT, env : Int, pat : Pat) -> Unit {
  let names = spec_bound_names(pat)
  let mut i = 0
  while i < names.length() {
    if rt.envs[env].uninit.contains(names[i]) {
      let _ = rt.envs[env].uninit.remove(names[i])
    }
    i = i + 1
  }
}

fn env_clear_tdz_name(rt : RT, env : Int, name : String) -> Unit {
  if rt.envs[env].uninit.contains(name) {
    let _ = rt.envs[env].uninit.remove(name)
  }
}

/// True when the nearest binding for `name` is still in its TDZ.
fn binding_has_tdz(rt : RT, env : Int, name : String) -> Bool {
  let mut cur = env
  let mut hops = 0
  while cur >= 0 && cur < rt.envs.length() && hops < 64 {
    let e = rt.envs[cur]
    if e.vars.contains(name) { return false }
    if e.uninit.contains(name) { return true }
    cur = e.parent[0]
    hops = hops + 1
  }
  false
}

fn tdz_error(rt : RT, name : String) -> Flow {
  FThrow(error_obj(rt, "ReferenceError",
                   "Cannot access '" + name + "' before initialization"))
}

/// 9.1.1.1.6 GetBindingValue ( N, S ), with the TDZ invariant.
fn env_get_binding_value(rt : RT, env : Int, name : String) -> Result[Value, Flow] {
  let mut cur = env
  let mut hops = 0
  while cur >= 0 && cur < rt.envs.length() && hops < 64 {
    let e = rt.envs[cur]
    if e.uninit.contains(name) { return Err(tdz_error(rt, name)) }
    if e.vars.contains(name) { return Ok(e.vars[name]) }
    cur = e.parent[0]
    hops = hops + 1
  }
  // No declarative binding: fall back to the Global Environment Record's
  // object record (9.1.1.4.6), which lookup_var models via the global object.
  Ok(lookup_var(rt, env, name))
}

/// 9.1.1.1.5 SetMutableBinding ( N, V, S ), with TDZ + const invariants.
fn env_set_mutable_binding(rt : RT, env : Int, name : String, v : Value,
                           strict : Bool) -> Result[Unit, Flow] {
  let mut cur = env
  let mut hops = 0
  while cur >= 0 && cur < rt.envs.length() && hops < 64 {
    let e = rt.envs[cur]
    if e.uninit.contains(name) { return Err(tdz_error(rt, name)) }
    if e.consts.contains(name) {
      return Err(FThrow(error_obj(rt, "TypeError",
                                 "Assignment to constant variable.")))
    }
    if e.vars.contains(name) {
      e.vars[name] = v
      return Ok(())
    }
    cur = e.parent[0]
    hops = hops + 1
  }
  if strict {
    return Err(FThrow(error_obj(rt, "ReferenceError", name + " is not defined")))
  }
  set_prop(rt, rt.global[0], name, v)
  Ok(())
}

/// `var` is function/global scoped, never block scoped (8.2.6). Walk out of
/// declarative block environments to the nearest Function / Global / Module
/// Environment Record.
fn var_target_env(rt : RT, env : Int) -> Int {
  let mut cur = env
  let mut hops = 0
  while cur >= 0 && cur < rt.envs.length() && hops < 64 {
    let k = rt.envs[cur].kind
    if k == "function" || k == "global" || k == "module" { return cur }
    cur = rt.envs[cur].parent[0]
    hops = hops + 1
  }
  0
}

/// 16.1.5 GlobalDeclarationInstantiation (Script subset): hoist
/// TopLevelVarDeclaredNames into the Global Environment Record as
/// `undefined` before ScriptEvaluation. Function declarations are already
/// instantiated by hoist_func_decls; here we only pre-create their names.
fn global_decl_instantiation(rt : RT, stmts : Array[Stmt]) -> Unit {
  let names : Array[String] = []
  spec_top_level_var_declared_names(stmts, names)
  let mut i = 0
  while i < names.length() {
    let n = names[i]
    if rt.envs[0].vars.contains(n) == false {
      rt.envs[0].vars[n] = VUndefined
    }
    i = i + 1
  }
}
