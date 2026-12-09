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
      }
    }
    Ok((stmts, strict)) => {
      let rt = new_rt()
      init_runtime(rt)
      rt.strict[0] = strict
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
