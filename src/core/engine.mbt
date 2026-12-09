/// Public facade. Everything above this layer sees only Strings and a small
/// value struct: no `RT`, `Env`, `Value` or `Flow` ever crosses the boundary.
///
/// Two consumers depend on this file: the CLI (`src/cli`) and the host layer
/// (`src/host`, which owns the test262 protocol and the microtask policy).
/// Keeping protocol translation out of the core is what makes the boundary
/// checkable — a host change cannot silently alter language semantics.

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
}

fn outcome_normal(rt : RT, v : Value) -> EvalOutcome {
  {
    kind: "normal", value: to_string(v, rt), error_name: "", phase: "",
    message: "", output: rt.output,
  }
}

fn outcome_throw(rt : RT, name : String, phase : String, message : String) -> EvalOutcome {
  {
    kind: "throw", value: "", error_name: name, phase: phase,
    message: message, output: rt.output,
  }
}

fn err_name(rt : RT, v : Value) -> String {
  match v {
    VObj(id) => {
      if id >= 0 && id < rt.objs.length() {
        match get_prop(rt, id, "name") {
          VStr(s) => s
          _ => "Error"
        }
      } else { "Error" }
    }
    _ => "Error"
  }
}

/// Evaluate a Script and report a structured Completion Record.
///
/// `checkpoint` is the host-defined microtask policy (9.5 / 27.2.1.2): the
/// standalone `eval` facade drains the Promise job queue before observing
/// output, while the test262 protocol observes the raw completion. The core
/// owns the *mechanism* (`run_pending_jobs`); the caller owns the *policy*.
pub fn evaluate(src : String, checkpoint : Bool) -> EvalOutcome {
  match parse_program(src) {
    Err(msg) => {
      let empty : Array[String] = []
      {
        kind: "throw", value: "", error_name: "SyntaxError", phase: "parse",
        message: "Uncaught SyntaxError: " + msg, output: empty,
      }
    }
    Ok(_) => {
      let rt = new_rt()
      init_runtime(rt)
      rt.strict[0] = source_is_strict_mode(src)
      // P2-S1: the evaluator still returns Result[Value, Flow]. Upgrade it
      // to a 6.2.4 Completion Record before projection, then project back.
      // This makes the Completion Record the single semantic carrier at the
      // embedding boundary while the interpreter migration proceeds in
      // independently verifiable steps (no behavioural change here).
      match result_of_comp(comp_of_result(exec_program(rt, src))) {
        Ok(v) => {
          if checkpoint { run_pending_jobs(rt) }
          outcome_normal(rt, v)
        }
        Err(FReturn(v)) => {
          if checkpoint { run_pending_jobs(rt) }
          outcome_normal(rt, v)
        }
        Err(FThrow(v)) => outcome_throw(rt, err_name(rt, v), "runtime",
                                        "Uncaught " + to_string(v, rt))
        Err(FBreak(_)) => outcome_throw(rt, "SyntaxError", "runtime",
                                        "SyntaxError: Illegal break statement")
        Err(FContinue(_)) => outcome_throw(rt, "SyntaxError", "runtime",
                                           "SyntaxError: Illegal continue statement")
        Err(FError(msg)) => {
          let o = outcome_throw(rt, "InternalError", "runtime", "InternalError: " + msg)
          { ..o, kind: "internal" }
        }
      }
    }
  }
}

fn join_output(lines : Array[String]) -> String {
  let mut out = ""
  let mut i = 0
  while i < lines.length() {
    out = out + lines[i] + "\n"
    i = i + 1
  }
  out
}

/// Evaluate source and return the completion value as a string.
pub fn eval(src : String) -> Result[String, String] {
  let o = evaluate(src, true)
  if o.kind == "normal" { Ok(o.value) } else { Err(o.message) }
}

/// Same as eval, but prefixes console output lines.
pub fn eval_with_output(src : String) -> Result[String, String] {
  let o = evaluate(src, true)
  if o.kind == "normal" { Ok(join_output(o.output) + o.value) } else { Err(o.message) }
}

pub fn version() -> String {
  "js.mb 0.5.0 — ECMA-262 17th edition (ES2026), clauses 1–27 + host/core separation"
}
