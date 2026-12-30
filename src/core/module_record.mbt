/// ECMA-262 17th edition (ES2026), 16.2.1.5 Source Text Module Record.
///
/// This file owns ONLY the record, the realm-level registry and the
/// ModuleDeclarationInstantiation / ExecuteModule body mechanics. The four
/// link phases live in module_link.mbt, the evaluation / async state machine
/// in module_eval.mbt. Everything here is package-private: the embedding
/// surface is widened by exactly one facade in engine.mbt, never here.

///|
/// 16.2.1.5 [[Status]]: new / unlinked / linking / linked / evaluating /
/// evaluating-async / evaluated. [[EvaluationError]] is stored separately
/// (has_eval_error + eval_error) because a failed evaluation stays evaluated
/// and must re-throw the SAME object forever.
/// `pub(all)` is a MoonBit type-system requirement: `RT` is public and
/// holds `Array[ModuleRecord]`, so the element type must be public too.
/// This is a TYPE declaration only — no constructor, field accessor or
/// function is exported from the module layer, and host/cli still see
/// exactly the curated facade. `tools/p2/verify.py` asserts that.
pub(all) struct ModuleRecord {
  /// [[URL]] — also the key used by HostResolveImportedModule.
  spec : String
  /// ParseModule output: body + the four 16.2.1.5 entry lists.
  syn : ModuleSyntax
  mut status : String
  /// [[Environment]], -1 until InitializeEnvironment.
  mut env : Int32
  /// [[Namespace]], VUndefined until GetModuleNamespace.
  mut ns_obj : Value
  /// Import Defer: a module has TWO distinct namespace objects — the
  /// ordinary [[Namespace]] and the [[DeferredNamespace]] created by
  /// GetModuleNamespace with deferred=true. identity.js asserts they are
  /// NOT the same object while multiple deferred imports share one.
  mut ns_deferred_obj : Value
  /// [[Deferred]] of that (single, cached) namespace exotic object.
  mut ns_deferred : Bool
  mut has_eval_error : Bool
  mut eval_error : Value
  mut dfs_index : Int32
  mut dfs_ancestor_index : Int32
  /// [[CycleRoot]], -1 until InnerModuleEvaluation.
  mut cycle_root : Int32
  /// [[Async]] — true if HasTLA or any dependency is async.
  mut async_flag : Bool
  mut async_eval : Bool
  /// [[TopLevelCapability]], VUndefined when empty (only the cycle root owns
  /// one in a graph; the entry always owns the facade-visible one).
  mut top_level_capability : Value
  mut pending_async_deps : Int32
  /// [[AsyncParentModules]] — parents that may not execute before this one.
  async_parent_modules : Array[Int32]
  /// 16.2.1.5 / Source Phase Imports: [[ModuleSource]] slot. Empty unless
  /// the host provides a module source object for this record.
  module_source : Value
  /// [[ImportMeta]] cache (created once, on first evaluation).
  mut import_meta : Value
  mut import_meta_ready : Bool
  /// Guard: a module body has side effects and must run exactly once.
  mut body_done : Bool
  /// 10.4.6 [[Exports]] and the link-time resolution of each export. The
  /// resolution graph is fixed by Link, so caching it here makes a live
  /// namespace read O(1) instead of a full graph walk on every property Get.
  ns_exports : Array[String]
  ns_bind_mod : Map[String, Int32]
  ns_bind_name : Map[String, String]
}

///|
fn mr_is(rt : RT, mid : Int32, s : String) -> Bool {
  mid >= 0 && mid < rt.modules.length() && rt.modules[mid].status == s
}

///|
fn mr_set_status(rt : RT, mid : Int32, s : String) -> Unit {
  let m = rt.modules[mid]
  m.status = s
  rt.modules[mid] = m
}

///|
fn mr_mut(rt : RT, mid : Int32) -> ModuleRecord {
  rt.modules[mid]
}

///|
/// Mutating helper: every scalar write goes through this explicit write-back.
/// MoonBit array indexing yields a value copy for structs with mutable fields,
/// so `rt.modules[mid] = m` is required; the Array/Map fields are shared.
fn mr_save(rt : RT, mid : Int32, m : ModuleRecord) -> Unit {
  rt.modules[mid] = m
}

///|
/// 16.2.1.7 HostResolveImportedModule (synchronous in-memory loader).
/// Idempotent: the same specifier always yields the same ModuleRecord id.
/// The host supplies source text through `rt.module_sources`; no filesystem
/// or FFI is involved (COMPAT.md hard constraint). A missing specifier is a
/// TypeError that must propagate through Link so the whole graph rolls back
/// to `unlinked` — it is never swallowed into `null`.
fn module_resolve(rt : RT, spec : String) -> Result[Int32, Flow] {
  // 16.2.1.8.x: expand the internal `type: "text"` request specifier to
  // its registered source. Keeping it as a DISTINCT key in module_by_spec
  // is what makes a self-referential text import produce a second Module
  // Record instead of aliasing the JavaScript entry module.
  let tprefix = char_of(0) + "text" + char_of(0)
  let bprefix = char_of(0) + "bytes" + char_of(0)
  let is_bytes = spec.length() > bprefix.length() &&
    slice_str(spec, 0, bprefix.length()) == bprefix
  let is_text = spec.length() > tprefix.length() &&
    slice_str(spec, 0, tprefix.length()) == tprefix
  if is_text || is_bytes {
    let plen = if is_bytes { bprefix.length() } else { tprefix.length() }
    let orig = slice_str(spec, plen, spec.length())
    if rt.module_sources.contains(spec) == false &&
      rt.module_sources.contains(orig) {
      rt.module_sources[spec] = rt.module_sources[orig]
    }
    if is_bytes {
      rt.module_bytes_specs[spec] = true
    } else {
      rt.module_text_specs[spec] = true
    }
  }
  if rt.module_by_spec.contains(spec) {
    return Ok(rt.module_by_spec[spec])
  }
  if spec == "<module source>" {
    // Host-provided [[ModuleSource]]: a Source Text Module Record with no
    // exports and a non-empty [[ModuleSource]] slot. Distinct from any
    // registry entry, and idempotent through module_by_spec.
    let ms = new_obj(rt, "ModuleSource", proto_of(rt, "Object"))
    set_prop(rt, ms, char_of(0) + "ModuleSourceClassName", VStr("Module Source"))
    let empty : ModuleSyntax = {
      body: [],
      requests: [],
      deferred_requests: [],
      deferred_request_flags: [],
      import_entries: [],
      local_export_entries: [],
      indirect_export_entries: [],
      star_export_entries: [],
      default_export: None,
      has_top_level_await: false,
      strict: true,
    }
    let rec : ModuleRecord = {
      spec,
      syn: empty,
      status: "unlinked",
      env: -1,
      ns_obj: VUndefined,
      ns_deferred_obj: VUndefined,
      ns_deferred: false,
      has_eval_error: false,
      eval_error: VUndefined,
      dfs_index: -1,
      dfs_ancestor_index: -1,
      cycle_root: -1,
      async_flag: false,
      async_eval: false,
      top_level_capability: VUndefined,
      pending_async_deps: 0,
      async_parent_modules: [],
      module_source: VObj(ms),
      import_meta: VUndefined,
      import_meta_ready: false,
      body_done: false,
      ns_exports: [],
      ns_bind_mod: Map::from_array([]),
      ns_bind_name: Map::from_array([]),
    }
    let sid = rt.modules.length()
    rt.modules.push(rec)
    rt.module_by_spec[spec] = sid
    return Ok(sid)
  }
  if rt.module_sources.contains(spec) == false {
    return Err(
      FThrow(
        error_obj(
          rt,
          "TypeError",
          "Failed to resolve module specifier '" + spec + "'",
        ),
      ),
    )
  }
  // ParseJSONModule (proposal-json-modules): a `.json` request is a
  // Synthetic Module Record whose source text is NOT JavaScript, so it
  // must never reach parse_module. It owns exactly one "default" export;
  // the value is installed into the module env at InitializeEnvironment.
  let syn = if rt.module_text_specs.contains(spec) {
    // 16.2.1.8.x CreateTextModule -> CreateDefaultExportSyntheticModule.
    let je : ExportEntry = {
      export_name: "default",
      module_request: "",
      import_name: "",
      local_name: "*text*",
    }
    {
      body: [],
      requests: [],
      deferred_requests: [],
      deferred_request_flags: [],
      import_entries: [],
      local_export_entries: [je],
      indirect_export_entries: [],
      star_export_entries: [],
      default_export: None,
      has_top_level_await: false,
      strict: true,
    }
  } else if c23_ends_with(spec, ".json") &&
    rt.module_bytes_specs.contains(spec) == false {
    let je : ExportEntry = {
      export_name: "default",
      module_request: "",
      import_name: "",
      local_name: "*json*",
    }
    {
      body: [],
      requests: [],
      deferred_requests: [],
      deferred_request_flags: [],
      import_entries: [],
      local_export_entries: [je],
      indirect_export_entries: [],
      star_export_entries: [],
      default_export: None,
      has_top_level_await: false,
      strict: true,
    }
  } else if rt.module_parsed.contains(spec) {
    rt.module_parsed[spec]
  } else {
    match parse_module(rt.module_sources[spec]) {
      Ok(x) => x
      Err(msg) =>
        return Err(
          FThrow(
            error_obj(
              rt,
              "SyntaxError",
              "Cannot parse module '" + spec + "': " + msg,
            ),
          ),
        )
    }
  }
  let m : ModuleRecord = {
    spec,
    syn,
    status: "unlinked",
    env: -1,
    ns_obj: VUndefined,
    ns_deferred_obj: VUndefined,
    ns_deferred: false,
    has_eval_error: false,
    eval_error: VUndefined,
    dfs_index: -1,
    dfs_ancestor_index: -1,
    cycle_root: -1,
    async_flag: false,
    async_eval: false,
    top_level_capability: VUndefined,
    pending_async_deps: 0,
    async_parent_modules: [],
    module_source: VUndefined,
    import_meta: VUndefined,
    import_meta_ready: false,
    body_done: false,
    ns_exports: [],
    ns_bind_mod: Map::from_array([]),
    ns_bind_name: Map::from_array([]),
  }
  let mid = rt.modules.length()
  rt.modules.push(m)
  rt.module_by_spec[spec] = mid
  Ok(mid)
}

///|
/// 9.1.1.5 / 16.2.1.6.2 InitializeEnvironment, step 3 + step 5: create the
/// Module Environment Record and instantiate every declaration so that a
/// cyclic import can already see its binding at link time.
fn module_decl_instantiation(rt : RT, mid : Int32) -> Unit {
  let m = rt.modules[mid]
  let env = new_env_kind(rt, 0, "module")
  m.env = env
  rt.modules[mid] = m
  let e = rt.envs[env]

  // Var-scoped declarations (var) and hoistable declarations (function) are
  // initialized to undefined; the evaluator re-hoists function objects.
  let vars : Array[String] = []
  spec_var_declared_names_stmts(m.syn.body, vars)
  let fnames : Array[String] = []
  let lex : Array[String] = []
  spec_lexically_declared_names(m.syn.body, lex, fnames, true)
  let mut i = 0
  while i < vars.length() {
    let n = vars[i]
    if e.vars.contains(n) == false {
      e.vars[n] = VUndefined
    }
    i = i + 1
  }
  i = 0
  while i < fnames.length() {
    // 16.2.1.4: an anonymous `export default function() {}` is
    // SFunc("", ...), whose [[LocalName]] is the synthetic "*default*".
    let n = if fnames[i].length() == 0 { "*default*" } else { fnames[i] }
    if e.vars.contains(n) == false {
      e.vars[n] = VUndefined
    }
    i = i + 1
  }

  // 9.1.1.1.3 CreateImmutableBinding + TDZ for let / const / class.
  i = 0
  while i < lex.length() {
    let n = lex[i]
    if e.vars.contains(n) == false && e.uninit.contains(n) == false {
      e.uninit[n] = true
    }
    i = i + 1
  }
  // consts must be rejected by SetMutableBinding.
  i = 0
  while i < m.syn.body.length() {
    match m.syn.body[i] {
      SVar(KConst, decls) => {
        let mut j = 0
        while j < decls.length() {
          let (pat, _) = decls[j]
          let ns = spec_bound_names(pat)
          let mut k = 0
          while k < ns.length() {
            e.consts[ns[k]] = true
            k = k + 1
          }
          j = j + 1
        }
      }
      _ => ()
    }
    i = i + 1
  }

  // 16.2.1.4: `export default AssignmentExpression` owns the synthetic
  // `*default*` binding. It is not a valid IdentifierName so user code can
  // never rebind it; the parser emits an assignment to it in source order.
  // 16.2.1.6.3 / 16.2.1.4: that binding is UNINITIALIZED until the
  // `export default` statement's AssignmentExpression is evaluated, so a
  // cyclic namespace read of `ns.default` before then is a ReferenceError
  // (namespace/internals/*-uninit.js). Initializing it at link time made
  // those reads silently yield undefined.
  match m.syn.default_export {
    Some(DEExpression(_)) =>
      if e.vars.contains("*default*") == false {
        e.uninit["*default*"] = true
      }
    _ => ()
  }
}

///|
/// 16.2.1.6.3 ExecuteModule body. Unlike ScriptEvaluation this does NOT
/// create a child Block environment and does NOT re-run
/// create_lexical_bindings: InitializeEnvironment already established the
/// bindings at link time, and re-marking them uninitialized would resurrect
/// the TDZ on every export. Function declarations are hoisted here.
///|
/// 16.2.1.6.2: function objects were already instantiated at Link time.
/// Re-hoisting at Evaluate would replace them with NEW objects and lose
/// state a cyclic importer stored on the original (verify-dfs.js's
/// `evaluated.order`). Only hoist when no function declaration has a value.
fn module_hoist_funcs_once(rt : RT, mid : Int32) -> Unit {
  let m = rt.modules[mid]
  let env = m.env
  if env < 0 || env >= rt.envs.length() {
    return
  }
  let mut i = 0
  while i < m.syn.body.length() {
    match m.syn.body[i] {
      SFunc(n, _, _, _, _) => {
        let bn = if n.length() == 0 { "*default*" } else { n }
        if rt.envs[env].vars[bn] is VFunc(_) {
          return
        }
      }
      _ => ()
    }
    i = i + 1
  }
  hoist_func_decls(rt, env, m.syn.body)
}

fn module_execute_body(rt : RT, mid : Int32) -> Comp {
  let m = rt.modules[mid]
  let env = m.env
  let saved_active = rt.module_active[0]
  let saved_strict = rt.strict[0]
  // 16.2.1.9: record the owning Module Record on its Environment Record
  // (hidden slot, invisible to [[OwnPropertyKeys]] / binding lookups).
  // Functions created in this body resolve import.meta through their
  // lexical env chain even when called from another module.
  rt.envs[env].vars[char_of(0) + "module_mid"] = VNum(mid.to_double())
  rt.module_active[0] = mid
  // 16.2: all Module code is strict mode code.
  rt.strict[0] = true
  rt.module_exec_seq[0] = rt.module_exec_seq[0] + 1
  let done = mr_mut(rt, mid)
  done.body_done = true
  mr_save(rt, mid, done)
  module_hoist_funcs_once(rt, mid)
  let mut sl = empty_c(CNormal, "")
  let mut i = 0
  while i < m.syn.body.length() {
    let s = eval_stmt_comp(rt, env, VUndefined, m.syn.body[i])
    let filled = update_empty(s, comp_value(sl))
    if is_abrupt(filled) {
      rt.strict[0] = saved_strict
      rt.module_active[0] = saved_active
      return filled
    }
    sl = filled
    i = i + 1
  }
  rt.strict[0] = saved_strict
  rt.module_active[0] = saved_active
  sl
}

///|
/// 12.3.1 / 16.2.1.9 import.meta. The host hook here supplies `url` from the
/// specifier; the object is created once per module and cached, so
/// `import.meta === import.meta` holds even if the host later mutates the
/// registry.
fn module_import_meta(rt : RT, mid : Int32) -> Value {
  let m = rt.modules[mid]
  if m.import_meta_ready {
    return m.import_meta
  }
  let id = new_obj(rt, "Object", -1)
  set_prop(rt, id, "url", VStr(m.spec))
  let done = mr_mut(rt, mid)
  done.import_meta = VObj(id)
  done.import_meta_ready = true
  mr_save(rt, mid, done)
  VObj(id)
}

///|
/// 9.1.1.5 CreateImportBinding: an immutable indirect binding pointing at a
/// resolved (module, bindingName) pair. Reading it forwards through
/// env_get_binding_value; writing it is a TypeError.
fn module_create_import_binding(
  rt : RT,
  env : Int32,
  name : String,
  target_mid : Int32,
  target_name : String,
) -> Unit {
  let e = rt.envs[env]
  e.import_mod[name] = target_mid
  e.import_name[name] = target_name
}

///|
fn module_has_binding(rt : RT, env : Int32, name : String) -> Bool {
  if env < 0 || env >= rt.envs.length() {
    return false
  }
  let e = rt.envs[env]
  e.vars.contains(name) ||
  e.uninit.contains(name) ||
  e.import_mod.contains(name)
}

///|
/// 9.1.1.1.4 InitializeBinding on a module env (used for namespace imports).
fn module_init_binding(rt : RT, env : Int32, name : String, v : Value) -> Unit {
  let e = rt.envs[env]
  if e.uninit.contains(name) {
    let _ = e.uninit.remove(name)
  }
  e.vars[name] = v
  e.consts[name] = true
}
