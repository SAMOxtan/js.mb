///|
/// Host layer: everything ECMAScript leaves to the embedding environment.
///
/// The core exposes a structured Completion Record (`@jsmb.evaluate`) and no
/// test262-specific strings. This package owns:
///   * the test262 conformance protocol (`eval_t262`),
///   * the microtask policy (passed as `checkpoint` to the core),
///   * a small, stable `HostResult` for future REPL / event-loop consumers.
///
/// It never imports lexer, parser, value or interpreter internals. The
/// generated conformance suites live in this package for the same reason.
pub(all) struct HostResult {
  ok : Bool
  value : String
  output : Array[String]
  error : String
}

///|
/// Run one Script with the standalone host policy: drain the microtask queue
/// before observing the completion value and console trace.
pub fn run_host(src : String) -> HostResult {
  let o = @jsmb.evaluate(src, true)
  if o.kind == "normal" {
    { ok: true, value: o.value, output: o.output, error: "", }
  } else {
    { ok: false, value: "", output: o.output, error: o.message, }
  }
}

///|
/// test262 conformance protocol (INTERPRETING.md negative.phase).
/// Returns "OK" for a normal completion, or
/// "THROW:<ConstructorName>:<parse|runtime>" for an abrupt completion.
/// The parse/runtime distinction is produced by the core's Early Error pass
/// (clause 8 / clause 12), not guessed here from the error text.
pub fn eval_t262(src : String) -> String {
  let o = @jsmb.evaluate(src, false)
  if o.kind == "normal" {
    return "OK"
  }
  if o.kind == "throw" {
    return "THROW:" + o.error_name + ":" + o.phase
  }
  "THROW:InternalError:runtime"
}

///|
/// test262 `flags: [async]` completion protocol (INTERPRETING.md).
///
/// The runner injects a global `$DONE` (see full_gap.py ASYNC_DONE_SHIM);
/// async cases settle by calling it from a Promise reaction / async body,
/// which only runs once the microtask queue is drained. Plain `eval_t262`
/// deliberately uses checkpoint=false, so it cannot observe `$DONE` at all —
/// that missing runner contract is a REAL failure per charter rule 5.
///
/// Observation, in priority order:
///   * parse-phase throw stays `THROW:<name>:parse` (async negative templates
///     must keep their SyntaxError expectation);
///   * multiple settles / explicit `$DONE(err)` are failures;
///   * a synchronous runtime throw is a failure even if `$DONE()` also ran;
///   * exactly one `$DONE()` with a normal completion is `OK`;
///   * never settled is a genuine failure (no silent drop).
pub fn eval_t262_async(src : String) -> String {
  let o = @jsmb.evaluate(src, true)
  if o.kind == "throw" && o.phase == "parse" {
    return "THROW:" + o.error_name + ":" + o.phase
  }
  let mut pass = false
  let mut multiple = false
  let mut failed = false
  let mut i = 0
  while i < o.output.length() {
    let line = o.output[i]
    if line == "__T262_DONE_PASS__" {
      pass = true
    } else if line == "__T262_DONE_MULTIPLE__" {
      multiple = true
    } else if line == "__T262_DONE_FAIL__" {
      failed = true
    }
    i = i + 1
  }
  if multiple || failed {
    return "THROW:Test262Error:runtime"
  }
  if o.kind == "throw" {
    return "THROW:" + o.error_name + ":" + o.phase
  }
  if pass {
    return "OK"
  }
  // `$DONE` never called: the async test did not settle. Count it as a
  // failure, never as a pass and never as an exclusion from the denominator.
  "THROW:Test262Error:runtime"
}

///|
/// 16.2.1.7 with a REAL fixture registry for Script-goal `flags: [async]`
/// cases. sources[0] is the Script source; the remaining pairs are the
/// case's recursive relative-import graph. The $DONE observation protocol
/// is identical to eval_t262_async (no second evaluation, no new outcome).
pub fn eval_t262_async_registry(sources : Array[(String, String)]) -> String {
  let main = if sources.length() > 0 { sources[0].1 } else { "" }
  let o = @jsmb.evaluate_with_modules(main, sources, true)
  if o.kind == "throw" && o.phase == "parse" {
    return "THROW:" + o.error_name + ":" + o.phase
  }
  let mut pass = false
  let mut multiple = false
  let mut failed = false
  let mut i = 0
  while i < o.output.length() {
    let line = o.output[i]
    if line == "__T262_DONE_PASS__" {
      pass = true
    } else if line == "__T262_DONE_MULTIPLE__" {
      multiple = true
    } else if line == "__T262_DONE_FAIL__" {
      failed = true
    }
    i = i + 1
  }
  if multiple || failed {
    return "THROW:Test262Error:runtime"
  }
  if o.kind == "throw" {
    return "THROW:" + o.error_name + ":" + o.phase
  }
  if pass {
    return "OK"
  }
  "THROW:Test262Error:runtime"
}

///|
pub fn version() -> String {
  @jsmb.version()
}

///|
/// ---------------------------------------------------------------------------
/// 16.1 / 16.2 ParseGoal bridge.
///
/// The host owns the goal decision (a test262 runner reads `flags: [module]`;
/// a REPL or loader decides from a file extension). The core owns the grammar
/// and Early Errors. The "SYNTAX:" prefix is a hard boundary: this is a
/// ParseModule / ParseScript result, NOT an execution completion, and must
/// never be fed into the "OK" / "THROW:" conformance protocol. Module
/// evaluation (P3-S3) will add a separate, explicitly absent capability.
pub fn goal_syntax(src : String, goal : String) -> String {
  let r = @jsmb.parse_goal_report(src, goal)
  if r.ok {
    "SYNTAX:OK:" + r.goal + ":" + r.summary
  } else {
    "SYNTAX:THROW:" + r.error_name + ":" + r.phase
  }
}

///|
/// ---------------------------------------------------------------------------
/// Four-tuple observation for the differential corpus.
///
/// One `evaluate` call yields every observable; no second evaluation means no
/// non-determinism window between the completion read and the state read.
/// The tuple is a stable, pipe-delimited String so generated tests can assert
/// on it without introducing new types into the published facade:
///
///   completion | error | side-effect trace | final global keys
///
/// `completion` is "OK:<value>" or "ERR"; `error` is "<name>:<phase>" or "";
/// the trace is the console output lines; global keys are sorted by the core.
/// Error message *text* is deliberately excluded (two equally invalid
/// programs may fail on different tokens); constructor name and phase are
/// spec-observable and retained.
fn join_lines(lines : Array[String]) -> String {
  let mut out = ""
  let mut i = 0
  while i < lines.length() {
    if i > 0 {
      out = out + "\n"
    }
    out = out + lines[i]
    i = i + 1
  }
  out
}

///|
fn join_keys(keys : Array[String]) -> String {
  let mut out = ""
  let mut i = 0
  while i < keys.length() {
    if i > 0 {
      out = out + ","
    }
    out = out + keys[i]
    i = i + 1
  }
  out
}

///|
/// 16.2 module-goal test262 protocol. Module cases are emitted by the
/// official runner with an explicit Module ParseGoal; they must NOT be fed
/// into `eval_t262` (Script goal). The core reports parse-phase SyntaxErrors
/// from ParseModule, and link/evaluate errors from the graph algorithms.

///|
/// 16.2.1.7 HostResolveImportedModule with a REAL fixture registry. The
/// runner supplies (specifier, source) pairs for the case's recursive
/// relative-import graph; the engine owns Link/Evaluate. A conforming
/// test262 host resolves `./x_FIXTURE.js` relative to the case, so this is
/// a missing runner capability, not a test or harness edit.
pub fn eval_t262_module_registry(sources : Array[(String, String)]) -> String {
  // 16.2.1.5: the entry specifier is supplied by the runner. A
  // self-importing module is registered under its own relative specifier,
  // so the graph has ONE record for it rather than two copies.
  let entry = if sources.length() > 0 { sources[0].0 } else { "t262:module" }
  let o = @jsmb.evaluate_module_graph(entry, sources, false)
  if o.kind == "normal" {
    return "OK"
  }
  if o.kind == "throw" {
    return "THROW:" + o.error_name + ":" + o.phase
  }
  "THROW:InternalError:runtime"
}

///|
pub fn eval_t262_module(src : String) -> String {
  let sources : Array[(String, String)] = [("t262:module", src)]
  let o = @jsmb.evaluate_module_graph("t262:module", sources, false)
  if o.kind == "normal" {
    return "OK"
  }
  if o.kind == "throw" {
    return "THROW:" + o.error_name + ":" + o.phase
  }
  "THROW:InternalError:runtime"
}

///|
/// Four-tuple observation for a MODULE GRAPH. Same shape as `observe`:
///   completion | error | side-effect trace | final graph state
/// `module_state` replaces `global_keys`: module bindings are not global
/// properties, and reading them live is the whole point of 9.1.1.5.
pub fn observe_module_graph(
  entry : String,
  sources : Array[(String, String)],
) -> String {
  let o = @jsmb.evaluate_module_graph(entry, sources, true)
  let completion = if o.kind == "normal" { "OK:" + o.value } else { "ERR" }
  // The Node four-tuple oracle observes thrown errors as a runtime
  // outcome regardless of the spec's internal phase; normalise here so the
  // two projections stay comparable. `eval_t262_module` keeps the exact
  // parse/resolution/runtime phase for test262's negative.phase protocol.
  let error = if o.kind == "normal" { "" } else { o.error_name + ":runtime" }
  completion + "|" + error + "|" + join_lines(o.output) + "|" + o.module_state
}

///|
pub fn observe(src : String) -> String {
  let o = @jsmb.evaluate(src, true)
  let completion = if o.kind == "normal" { "OK:" + o.value } else { "ERR" }
  let error = if o.kind == "normal" { "" } else { o.error_name + ":" + o.phase }
  completion +
  "|" +
  error +
  "|" +
  join_lines(o.output) +
  "|" +
  join_keys(o.global_keys)
}
