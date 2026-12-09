/// Public facade. Everything above this layer only sees String in / String out,
/// which keeps the embedding surface tiny.

fn finish(rt : RT, last : String, with_output : Bool) -> String {
  if with_output == false { return last }
  let mut out = ""
  let mut i = 0
  while i < rt.output.length() {
    out = out + rt.output[i] + "\n"
    i = i + 1
  }
  out + last
}

fn run(src : String, with_output : Bool) -> Result[String, String] {
  let rt = new_rt()
  init_runtime(rt)
  match exec_program(rt, src) {
    Ok(v) => {
      // Microtask checkpoint: drain the Promise job queue before observing
      // output and the completion value (host-defined ordering hook).
      run_pending_jobs(rt)
      Ok(finish(rt, to_string(v, rt), with_output))
    }
    Err(FThrow(v)) => Err("Uncaught " + to_string(v, rt))
    Err(FReturn(v)) => Ok(finish(rt, to_string(v, rt), with_output))
    Err(FBreak(_)) => Err("SyntaxError: Illegal break statement")
    Err(FContinue(_)) => Err("SyntaxError: Illegal continue statement")
    Err(FError(msg)) => Err("InternalError: " + msg)
  }
}

/// Evaluate source and return the completion value as a string.
pub fn eval(src : String) -> Result[String, String] {
  run(src, false)
}

/// Same as eval, but prefixes console output lines.
pub fn eval_with_output(src : String) -> Result[String, String] {
  run(src, true)
}

pub fn version() -> String {
  "js.mb 0.2.0 — ECMA-262 17th edition (ES2026), clauses 1–10 alignment"
}
