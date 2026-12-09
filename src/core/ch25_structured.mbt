fn call_json(rt : RT, m : String, args : Array[Value]) -> Result[Value, Flow] {
  if m == "stringify" { return Ok(VStr(json_stringify(rt, arg(args, 0), 0))) }
  if m == "parse" {
    let src = to_string(arg(args, 0), rt)
    match parse_expression_source(src) {
      Ok(e) => {
        let v = match eval_expr(rt, 0, VUndefined, e) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
        return Ok(v)
      }
      Err(msg) => return Err(FThrow(error_obj(rt, "SyntaxError", msg)))
    }
  }
  not_impl(rt, "JSON." + m)
}


// ---------------------------------------------------------------------------
// Clause 25 entry points (JSON / ArrayBuffer / SharedArrayBuffer / DataView /
// Atomics).

fn call_ch25(rt : RT, this_v : Value, name : String, args : Array[Value]) -> Result[Value, Flow] {
  let _ = this_v
  if slice_str(name, 0, 5) == "JSON." {
    return call_json(rt, slice_str(name, 5, name.length()), args)
  }
  not_impl(rt, name)
}

fn new_ch25(rt : RT, name : String, _args : Array[Value]) -> Result[Value, Flow] {
  not_impl(rt, name)
}

/// 25.1 JSON / 25.2 ArrayBuffer / 25.3 SharedArrayBuffer / 25.4 DataView /
/// 25.5 Atomics.
fn init_ch25(rt : RT) -> Unit {
  let json = new_obj(rt, "JSON", proto_of(rt, "Object"))
  def(rt, json, "stringify", "JSON.stringify")
  def(rt, json, "parse", "JSON.parse")
  set_global(rt, "JSON", VObj(json))

  set_global(rt, "ArrayBuffer", make_native_func(rt, "ArrayBuffer", "ArrayBuffer", "ArrayBuffer"))
  set_global(rt, "SharedArrayBuffer", make_native_func(rt, "SharedArrayBuffer", "SharedArrayBuffer", "SharedArrayBuffer"))
  set_global(rt, "DataView", make_native_func(rt, "DataView", "DataView", "DataView"))
  let atomics = new_obj(rt, "Atomics", proto_of(rt, "Object"))
  set_global(rt, "Atomics", VObj(atomics))
}
