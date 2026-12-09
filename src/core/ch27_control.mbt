fn call_promise_method(rt : RT, this_v : Value, m : String, args : Array[Value]) -> Result[Value, Flow] {
  let v = promise_value(rt, this_v)
  if m == "then" {
    let cb = arg(args, 0)
    let r = match call_value(rt, VUndefined, cb, [v]) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
    return Ok(make_promise(rt, r))
  }
  if m == "catch" { return Ok(make_promise(rt, v)) }
  if m == "finally" {
    let cb = arg(args, 0)
    let _ = match call_value(rt, VUndefined, cb, []) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
    return Ok(make_promise(rt, v))
  }
  not_impl(rt, "Promise.prototype." + m)
}

fn call_promise_static(rt : RT, m : String, args : Array[Value]) -> Result[Value, Flow] {
  if m == "resolve" { return Ok(make_promise(rt, arg(args, 0))) }
  if m == "reject" { return Ok(make_promise(rt, arg(args, 0))) }
  if m == "all" {
    let elems = array_elems(rt, arg(args, 0))
    let out : Array[Value] = []
    let mut i = 0
    while i < elems.length() {
      out.push(promise_value(rt, elems[i]))
      i = i + 1
    }
    return Ok(make_promise(rt, make_array(rt, out)))
  }
  not_impl(rt, "Promise." + m)
}


// ---------------------------------------------------------------------------
// Clause 27 entry points (Promise / %Iterator% / GeneratorFunction /
// AsyncFunction / AsyncGeneratorFunction) and the Promise job queue.

/// Run every queued Promise job (27.2.1.2 Promise EnqueueJob). The engine
/// facade calls this at microtask checkpoints (after each program evaluation).
pub fn run_pending_jobs(rt : RT) -> Unit {
  while rt.jobs.length() > 0 {
    let job = rt.jobs[0]
    let mut i = 0
    while i < rt.jobs.length() - 1 {
      rt.jobs[i] = rt.jobs[i + 1]
      i = i + 1
    }
    let _ = rt.jobs.pop()
    let _ = ch27_run_job(rt, job)
  }
}

/// Execute one queued job value. Job payloads are opaque VObj values created
/// by this clause; unknown shapes are dropped.
fn ch27_run_job(rt : RT, job : Value) -> Result[Value, Flow] {
  let id = obj_id_of(job)
  if id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "PromiseJob" {
    let cb = get_prop(rt, id, "_callback")
    let arg0 = get_prop(rt, id, "_arg")
    return call_value(rt, VUndefined, cb, [arg0])
  }
  Ok(VUndefined)
}

fn call_ch27(rt : RT, this_v : Value, name : String, args : Array[Value]) -> Result[Value, Flow] {
  if name == "Promise" { return new_ch27(rt, name, args) }
  if slice_str(name, 0, 18) == "Promise.prototype." {
    return call_promise_method(rt, this_v, slice_str(name, 18, name.length()), args)
  }
  if slice_str(name, 0, 8) == "Promise." {
    return call_promise_static(rt, slice_str(name, 8, name.length()), args)
  }
  not_impl(rt, name)
}

fn new_ch27(rt : RT, name : String, args : Array[Value]) -> Result[Value, Flow] {
  if name == "Promise" {
    let executor = arg(args, 0)
    let mut result = VUndefined
    if executor is VFunc(_) || executor is VNative(_) {
      let resolve = VNative("Promise.resolve")
      let r = match call_value(rt, VUndefined, executor, [resolve, VNative("Promise.reject")]) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      result = r
    }
    return Ok(make_promise(rt, result))
  }
  not_impl(rt, name)
}

/// 27.1 Promise / 27.2 Iterator Helpers / 27.4 GeneratorFunction /
/// 27.5 AsyncFunction / 27.6 AsyncGeneratorFunction.
fn init_ch27(rt : RT) -> Unit {
  let pp = proto_of(rt, "Promise")
  let promise_ctor = make_native_func(rt, "Promise", "Promise", "Promise")
  let pid = func_id_of(promise_ctor)
  set_func_prop(rt, pid, "resolve", VNative("Promise.resolve"))
  set_func_prop(rt, pid, "reject", VNative("Promise.reject"))
  set_func_prop(rt, pid, "all", VNative("Promise.all"))
  def(rt, pp, "then", "Promise.prototype.then")
  def(rt, pp, "catch", "Promise.prototype.catch")
  def(rt, pp, "finally", "Promise.prototype.finally")
  set_global(rt, "Promise", promise_ctor)
}
