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
