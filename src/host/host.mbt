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

/// Run one Script with the standalone host policy: drain the microtask queue
/// before observing the completion value and console trace.
pub fn run_host(src : String) -> HostResult {
  let o = @jsmb.evaluate(src, true)
  if o.kind == "normal" {
    { ok: true, value: o.value, output: o.output, error: "" }
  } else {
    { ok: false, value: "", output: o.output, error: o.message }
  }
}

/// test262 conformance protocol (INTERPRETING.md negative.phase).
/// Returns "OK" for a normal completion, or
/// "THROW:<ConstructorName>:<parse|runtime>" for an abrupt completion.
/// The parse/runtime distinction is produced by the core's Early Error pass
/// (clause 8 / clause 12), not guessed here from the error text.
pub fn eval_t262(src : String) -> String {
  let o = @jsmb.evaluate(src, false)
  if o.kind == "normal" { return "OK" }
  if o.kind == "throw" { return "THROW:" + o.error_name + ":" + o.phase }
  "THROW:InternalError:runtime"
}

pub fn version() -> String { @jsmb.version() }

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
    if i > 0 { out = out + "\n" }
    out = out + lines[i]
    i = i + 1
  }
  out
}

fn join_keys(keys : Array[String]) -> String {
  let mut out = ""
  let mut i = 0
  while i < keys.length() {
    if i > 0 { out = out + "," }
    out = out + keys[i]
    i = i + 1
  }
  out
}

pub fn observe(src : String) -> String {
  let o = @jsmb.evaluate(src, true)
  let completion = if o.kind == "normal" { "OK:" + o.value } else { "ERR" }
  let error = if o.kind == "normal" { "" } else { o.error_name + ":" + o.phase }
  completion + "|" + error + "|" + join_lines(o.output) + "|" +
  join_keys(o.global_keys)
}
