/// Public facade. Everything above this layer sees only Strings and a small
/// value struct: no `RT`, `Env`, `Value` or `Flow` ever crosses the boundary.
///
/// Two consumers depend on this file: the CLI (`src/cli`) and the host layer
/// (`src/host`, which owns the test262 protocol and the microtask policy).
/// Keeping protocol translation out of the core is what makes the boundary
/// checkable — a host change cannot silently alter language semantics.

///|
/// 6.2.4 Completion Record, projected onto the embedding boundary.
/// `kind` is one of "normal" / "throw" / "internal"; `phase` is "parse" or
/// "runtime" for a throw, and empty otherwise. `output` is the host console
/// trace collected during evaluation. `message` is the legacy error string
/// surfaced by `eval` (it is deliberately not used by the conformance
/// protocol, which observes `error_name` + `phase` only).
pub(all) struct EvalOutcome {
  kind : String
  value : String
  error_name : String
  phase : String
  message : String
  output : Array[String]
  /// Final global state, as a sorted own-key inventory of the global object.
  /// This is the fourth observable of the differential corpus (completion,
  /// errors, side-effect trace, global state). It is a *name* inventory, not
  /// a value dump: `var x` and `undeclared = 1` must be visible here even
  /// when the completion value is unchanged.
  global_keys : Array[String]
  /// 16.2 module graph state (sorted `spec.name=value` inventory). Empty for
  /// Script evaluations; the P3 four-tuple differential corpus uses it as
  /// the fourth observable instead of the global key inventory.
  module_state : String
}

///|
/// Deterministic key ordering. `own_keys` follows insertion order, which is
/// not stable across equivalent programs that declare bindings in different
/// orders; a pure insertion sort makes the snapshot a real invariant.
fn sorted_global_keys(rt : RT) -> Array[String] {
  let g = rt.global[0]
  let xs = own_keys(rt, g)
  let mut i = 1
  while i < xs.length() {
    let key = xs[i]
    let mut j = i - 1
    while j >= 0 && str_lt(key, xs[j]) {
      xs[j + 1] = xs[j]
      j = j - 1
    }
    xs[j + 1] = key
    i = i + 1
  }
  xs
}

///|
fn outcome_normal(rt : RT, v : Value) -> EvalOutcome {
  {
    kind: "normal",
    value: to_string(v, rt),
    error_name: "",
    phase: "",
    message: "",
    output: rt.output,
    global_keys: sorted_global_keys(rt),
    module_state: "",
  }
}

///|
fn outcome_throw(
  rt : RT,
  name : String,
  phase : String,
  message : String,
) -> EvalOutcome {
  {
    kind: "throw",
    value: "",
    error_name: name,
    phase,
    message,
    output: rt.output,
    global_keys: sorted_global_keys(rt),
    module_state: "",
  }
}

///|
fn err_name(rt : RT, v : Value) -> String {
  match v {
    VObj(id) =>
      if id >= 0 && id < rt.objs.length() {
        match get_prop(rt, id, "name") {
          VStr(s) => s
          _ => "Error"
        }
      } else {
        "Error"
      }
    _ => "Error"
  }
}

///|
/// Evaluate a Script and report a structured Completion Record.
///
/// `checkpoint` is the host-defined microtask policy (9.5 / 27.2.1.2): the
/// standalone `eval` facade drains the Promise job queue before observing
/// output, while the test262 protocol observes the raw completion. The core
/// owns the *mechanism* (`run_pending_jobs`); the caller owns the *policy*.
pub fn evaluate(src : String, checkpoint : Bool) -> EvalOutcome {
  let no_sources : Array[(String, String)] = []
  evaluate_script(src, no_sources, checkpoint)
}

///|
/// 16.2.1.7: HostResolveImportedModule registry for Script-goal source.
/// `import()` inside a Script must resolve relative specifiers through the
/// same (specifier, source) table as a module graph, WITHOUT switching the
/// ParseGoal of the top-level source.
fn evaluate_script(
  src : String,
  sources : Array[(String, String)],
  checkpoint : Bool,
) -> EvalOutcome {
  match parse_program_with_strict(src) {
    Err(msg) => {
      let empty : Array[String] = []
      {
        kind: "throw",
        value: "",
        error_name: "SyntaxError",
        phase: "parse",
        message: "Uncaught SyntaxError: " + msg,
        output: empty,
        global_keys: empty,
        module_state: "",
      }
    }
    Ok((stmts, strict)) => {
      let rt = new_rt()
      init_runtime(rt)
      rt.strict[0] = strict
      let mut mi = 0
      while mi < sources.length() {
        let (sp, ssrc) = sources[mi]
        rt.module_sources[sp] = ssrc
        mi = mi + 1
      }
      // Reuse the validated tree: one lex, one early-error walk, one
      // evaluation. The facade consumes the 6.2.4 Completion Record
      // directly; no Result-shaped projection is involved any more.
      let c = exec_program_stmts(rt, stmts)
      match c.kind {
        CThrow => {
          let v = comp_value(c)
          outcome_throw(
            rt,
            err_name(rt, v),
            "runtime",
            "Uncaught " + to_string(v, rt),
          )
        }
        CBreak =>
          outcome_throw(
            rt, "SyntaxError", "runtime", "SyntaxError: Illegal break statement",
          )
        CContinue =>
          outcome_throw(
            rt, "SyntaxError", "runtime", "SyntaxError: Illegal continue statement",
          )
        CInternal => {
          let msg = match comp_value(c) {
            VStr(s) => s
            _ => "internal error"
          }
          let o = outcome_throw(
            rt,
            "InternalError",
            "runtime",
            "InternalError: " + msg,
          )
          { ..o, kind: "internal", }
        }
        _ => {
          // CNormal and CReturn both surface [[Value]] as the Script's value.
          let v = comp_value(c)
          if checkpoint {
            run_pending_jobs(rt)
          }
          outcome_normal(rt, v)
        }
      }
    }
  }
}

///|
pub fn evaluate_with_modules(
  src : String,
  sources : Array[(String, String)],
  checkpoint : Bool,
) -> EvalOutcome {
  evaluate_script(src, sources, checkpoint)
}

///|
/// 16.1 / 16.2 ParseGoal report. This is a *syntax* capability, deliberately
/// NOT an evaluation entry point: P3-S1 delivers ParseModule, while
/// ModuleEvaluation is P3-S3. Exposing a goal-aware `evaluate` before the
/// module graph exists would let a module-goal case fake a passing run.
/// The host prefixes its result with "SYNTAX:" so it can never be confused
/// with the test262 "OK" completion protocol.
pub(all) struct GoalReport {
  ok : Bool
  goal : String
  summary : String
  error_name : String
  phase : String
  message : String
}

///|
fn goal_syntax_error(goal : String, msg : String) -> GoalReport {
  {
    ok: false,
    goal,
    summary: "",
    error_name: "SyntaxError",
    phase: "parse",
    message: msg,
  }
}

///|
/// Parse one source under an explicit ParseGoal. One tokenization per goal,
/// one early-error pass, no evaluation and no Realm creation.
pub fn parse_goal_report(src : String, goal : String) -> GoalReport {
  if goal == "script" {
    match parse_program_with_strict(src) {
      Ok((stmts, strict)) => {
        let n = stmts.length().to_string()
        let s = if strict { "1" } else { "0" }
        {
          ok: true,
          goal,
          summary: "stmts=" + n + "|strict=" + s,
          error_name: "",
          phase: "",
          message: "",
        }
      }
      Err(msg) => goal_syntax_error(goal, msg)
    }
  } else if goal == "module" {
    match parse_module(src) {
      Ok(syn) =>
        {
          ok: true,
          goal,
          summary: module_summary(syn),
          error_name: "",
          phase: "",
          message: "",
        }
      Err(msg) => goal_syntax_error(goal, msg)
    }
  } else {
    goal_syntax_error(goal, "unknown parse goal '" + goal + "'")
  }
}

///|
/// 16.2 module graph state: a sorted `spec.name=value` inventory over every
/// loaded module. This is the fourth observable of the P3 differential
/// corpus. Values are read THROUGH the live bindings (never cached), so a
/// let-bound counter incremented after evaluation is observable here.
fn module_state_string(rt : RT) -> String {
  let specs : Array[String] = []
  let mut i = 0
  while i < rt.modules.length() {
    let _ = match module_get_namespace(rt, i, false) {
      Ok(_) => ()
      Err(_) => ()
    }
    let m = rt.modules[i]
    let mut j = 0
    while j < m.ns_exports.length() {
      let v = module_ns_value(rt, i, m.ns_exports[j])
      specs.push(m.spec + "." + m.ns_exports[j] + "=" + to_string(v, rt))
      j = j + 1
    }
    i = i + 1
  }
  ml_sort(specs)
  let mut out = ""
  i = 0
  while i < specs.length() {
    if i > 0 {
      out = out + ";"
    }
    out = out + specs[i]
    i = i + 1
  }
  out
}

///|
fn module_error_outcome(rt : RT, f : Flow, phase : String) -> EvalOutcome {
  let v = match f {
    FThrow(x) => x
    FError(msg) => error_obj(rt, "InternalError", msg)
    FReturn(x) => x
    FBreak(_) => error_obj(rt, "SyntaxError", "Illegal break statement")
    FContinue(_) => error_obj(rt, "SyntaxError", "Illegal continue statement")
  }
  let o = outcome_throw(
    rt,
    err_name(rt, v),
    phase,
    "Uncaught " + to_string(v, rt),
  )
  // A graph that aborted has no well-defined final state. The independent
  // Node oracle leaves the fourth observable empty on error; keep the two
  // projections identical rather than reporting a half-initialized graph.
  { ..o, module_state: "", }
}

///|
/// 16.2 Evaluate a complete module graph in one fresh Realm.
///
/// The host owns the specifier policy: it supplies an in-memory registry of
/// (specifier, source text) pairs. The core owns loading
/// (HostResolveImportedModule), the four-phase Link, evaluation, the async
/// module state machine and the Promise capability. No filesystem / FFI /
/// global mutable state is involved, so two calls are fully independent.
///
/// `checkpoint` is the host microtask policy (9.5): the same boolean as the
/// Script facade. `module_state` carries the graph observable.
pub fn evaluate_module_graph(
  entry : String,
  sources : Array[(String, String)],
  checkpoint : Bool,
) -> EvalOutcome {
  let rt = new_rt()
  init_runtime(rt)
  // 16.2: all Module code is strict mode code.
  rt.strict[0] = true
  let mut i = 0
  while i < sources.length() {
    let (spec, src) = sources[i]
    rt.module_sources[spec] = src
    i = i + 1
  }
  // Single lex/early-error pass for the entry: a Module parse failure is a
  // parse-phase SyntaxError, and the tree is cached so the loader does not
  // lex the same source twice.
  if rt.module_sources.contains(entry) == false {
    return module_error_outcome(
      rt,
      FThrow(
        error_obj(
          rt,
          "TypeError",
          "Failed to resolve module specifier '" + entry + "'",
        ),
      ),
      "runtime",
    )
  }
  let syn = match parse_module(rt.module_sources[entry]) {
    Ok(x) => x
    Err(msg) =>
      return module_error_outcome(
        rt,
        FThrow(error_obj(rt, "SyntaxError", msg)),
        "parse",
      )
  }
  rt.module_parsed[entry] = syn
  let mid = match module_resolve(rt, entry) {
    Ok(x) => x
    Err(f) => return module_error_outcome(rt, f, "runtime")
  }
  let link = module_link(rt, mid)
  match link {
    // 16.2.1.5.2 Link failures are *resolution*-phase errors in test262's
    // negative.phase vocabulary (parse / resolution / runtime).
    Err(f) => return module_error_outcome(rt, f, "resolution")
    Ok(_) => ()
  }
  let eval_result = module_evaluate(rt, mid)
  match eval_result {
    Err(f) => return module_error_outcome(rt, f, "runtime")
    Ok(_) => ()
  }
  // 16.2.1.5: the host waits for the module's evaluation capability,
  // which for a CEK-driven TLA body settles in a PromiseReaction job.
  // checkpoint=false (module goal) must still drain that far.
  let mut cap_pending = false
  let early_cap = rt.modules[mid].top_level_capability
  if early_cap is VObj(_) {
    if ch27_promise_state(rt, obj_id_of(early_cap)) == "pending" {
      cap_pending = true
    }
  }
  if checkpoint || cap_pending {
    run_pending_jobs(rt)
  }
  // 16.2.1.6 Evaluate() step 9.d / 11: a rejected [[TopLevelCapability]]
  // IS the graph's abrupt completion. jillclimb vm_async chains the async
  // module's capability to the evaluation reaction in a separate job
  // ("ExecuteAsyncModule settles the top-level capability in a separate
  // reaction"), and module_jobs::deliver defers the host's resolution until
  // that reaction. Without this check a fixture that throws during the
  // async drain is invisible to eval_t262_module_registry (checkpoint=false
  // still settles the capability synchronously via ch27_reject).
  let cap = rt.modules[mid].top_level_capability
  if cap is VObj(_) {
    let pid = obj_id_of(cap)
    if ch27_promise_state(rt, pid) == "rejected" {
      let reason = ch27_promise_value_of(rt, pid, "rejected")
      return module_error_outcome(rt, FThrow(reason), "runtime")
    }
  }
  let state = module_state_string(rt)
  let o = outcome_normal(rt, VUndefined)
  { ..o, value: "undefined", module_state: state, }
}

///|
fn join_output(lines : Array[String]) -> String {
  let mut out = ""
  let mut i = 0
  while i < lines.length() {
    out = out + lines[i] + "\n"
    i = i + 1
  }
  out
}

///|
/// Evaluate source and return the completion value as a string.
pub fn eval(src : String) -> Result[String, String] {
  let o = evaluate(src, true)
  if o.kind == "normal" {
    Ok(o.value)
  } else {
    Err(o.message)
  }
}

///|
/// Same as eval, but prefixes console output lines.
pub fn eval_with_output(src : String) -> Result[String, String] {
  let o = evaluate(src, true)
  if o.kind == "normal" {
    Ok(join_output(o.output) + o.value)
  } else {
    Err(o.message)
  }
}

///|
pub fn version() -> String {
  "js.mb 0.6.0 — ECMA-262 17th edition (ES2026), clauses 1–27 + P3-S1 ParseModule syntax"
}
