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
  "js.mb 0.4.0 — ECMA-262 17th edition (ES2026), clauses 1–27 + test262 runner"
}

/// test262 conformance protocol (INTERPRETING.md negative.phase).
/// Returns "OK" for a normal completion, or
/// "THROW:<ConstructorName>:<parse|runtime>" for an abrupt completion.
/// The parse phase is decided *before* any evaluation: `parse_program` also
/// runs the clause 8 / clause 12 Early Error checks, so a SyntaxError raised
/// there is reported as phase `parse` exactly as test262 requires.
pub fn eval_t262(src : String) -> String {
  match parse_program(src) {
    Err(_) => "THROW:SyntaxError:parse"
    Ok(_) => {
      let rt = new_rt()
      init_runtime(rt)
      rt.strict[0] = source_is_strict_mode(src)
      match exec_program(rt, src) {
        Ok(_) => "OK"
        Err(FReturn(_)) => "OK"
        Err(FThrow(v)) => "THROW:" + t262_error_name(rt, v) + ":runtime"
        Err(FBreak(_)) => "THROW:SyntaxError:runtime"
        Err(FContinue(_)) => "THROW:SyntaxError:runtime"
        Err(FError(_)) => "THROW:InternalError:runtime"
      }
    }
  }
}

fn t262_error_name(rt : RT, v : Value) -> String {
  match v {
    VObj(id) => {
      if id >= 0 && id < rt.objs.length() {
        match get_prop(rt, id, "name") {
          VStr(s) => s
          _ => "Error"
        }
      } else {
        "Error"
      }
    }
    _ => "Error"
  }
}
