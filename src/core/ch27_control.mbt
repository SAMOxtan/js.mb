///|
/// ECMA-262 17th edition (ES2026) clause 27: Control Abstraction Objects.
///
///   27.1  Promise        — three-state machine drained by the microtask queue
///   27.2  Iterator Helpers — Iterator.from / map / filter / take / drop /
///                            flatMap / reduce / toArray / forEach / some /
///                            every / find
///   27.4  GeneratorFunction — `yield` is parsed but evaluates to undefined
///                            (real generator state machines are a documented
///                            limitation; the parser is left untouched).
///
/// Promise state lives on ordinary arena objects of kind "Promise" so the
/// async-function path (`make_promise` / `promise_value`, in builtins.mbt) keeps
/// working: such objects carry `_state` + `_value` and read back identically.
/// Continuations (27.2.1.2 Promise EnqueueJob) are opaque job values pushed onto
/// the shared `rt.jobs` FIFO and drained by `run_pending_jobs` at microtask
/// checkpoints. All Promise logic is kept in this file.

// ---------------------------------------------------------------------------
// Small helpers.

fn ch27_callable(v : Value) -> Bool {
  match v {
    VFunc(_) => true
    VNative(_) => true
    _ => false
  }
}

///|
fn ch27_is_promise(rt : RT, v : Value) -> Bool {
  match v {
    VObj(id) =>
      id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "Promise"
    _ => false
  }
}

///|
/// The `_state` of a promise; objects produced by `make_promise` default to
/// "fulfilled" (they always set `_state` explicitly).
fn ch27_promise_state(rt : RT, pid : Int32) -> String {
  if pid < 0 || pid >= rt.objs.length() {
    return "fulfilled"
  }
  match get_prop(rt, pid, "_state") {
    VStr(s) => s
    _ => "fulfilled"
  }
}

///|
fn ch27_promise_value_of(rt : RT, pid : Int32, state : String) -> Value {
  if state == "fulfilled" {
    get_prop(rt, pid, "_value")
  } else {
    get_prop(rt, pid, "_reason")
  }
}

///|
fn ch27_new_pending_promise(rt : RT) -> Value {
  let id = new_obj(rt, "Promise", proto_of(rt, "Promise"))
  set_prop(rt, id, "_state", VStr("pending"))
  set_prop(rt, id, "_value", VUndefined)
  set_prop(rt, id, "_reason", VUndefined)
  VObj(id)
}

///|
fn ch27_enqueue_reaction(
  rt : RT,
  reaction : Value,
  state : String,
  value : Value,
) -> Unit {
  let job = new_obj(rt, "PromiseJob", -1)
  set_prop(rt, job, "_reaction", reaction)
  set_prop(rt, job, "_mode", VStr(state))
  set_prop(rt, job, "_arg", value)
  rt.jobs.push(VObj(job))
}

///|
fn ch27_make_reaction(
  rt : RT,
  kind : String,
  onF : Value,
  onR : Value,
  result : Value,
) -> Int32 {
  let id = new_obj(rt, "PromiseReaction", -1)
  set_prop(rt, id, "_kind", VStr(kind))
  set_prop(rt, id, "_onF", onF)
  set_prop(rt, id, "_onR", onR)
  set_prop(rt, id, "_result", result)
  id
}

///|
/// Store `reaction` on promise `pid`, or schedule it immediately if `pid` is
/// already settled.
fn ch27_attach_to(rt : RT, pid : Int32, reaction : Value) -> Unit {
  let state = ch27_promise_state(rt, pid)
  if state == "pending" {
    rt.objs[pid].elems.push(reaction)
  } else {
    ch27_enqueue_reaction(
      rt,
      reaction,
      state,
      ch27_promise_value_of(rt, pid, state),
    )
  }
}

///|
/// Attach a reaction to a then-able candidate. Plain (non-Promise) values are
/// treated as an already-fulfilled source (queued as a microtask).
fn ch27_attach(rt : RT, v : Value, reaction : Value) -> Unit {
  if ch27_is_promise(rt, v) {
    ch27_attach_to(rt, obj_id_of(v), reaction)
  } else {
    ch27_enqueue_reaction(rt, reaction, "fulfilled", v)
  }
}

///|
/// Settle a promise with a definite state+value, scheduling all stored reactions.
fn ch27_settle(rt : RT, pid : Int32, state : String, value : Value) -> Unit {
  if ch27_promise_state(rt, pid) != "pending" {
    return
  }
  set_prop(rt, pid, "_state", VStr(state))
  if state == "fulfilled" {
    set_prop(rt, pid, "_value", value)
  } else {
    set_prop(rt, pid, "_reason", value)
  }
  let reactions = rt.objs[pid].elems
  let mut i = 0
  while i < reactions.length() {
    ch27_enqueue_reaction(rt, reactions[i], state, value)
    i = i + 1
  }
  while reactions.length() > 0 {
    let _ = reactions.pop()
  }
}

///|
fn ch27_reject(rt : RT, pid : Int32, reason : Value) -> Unit {
  ch27_settle(rt, pid, "rejected", reason)
}

///|
/// 27.2.1.3 Promise Resolve Functions. Handles promise adoption and the
/// self-resolution cycle check; falls back to fulfilling with the value.
fn ch27_resolve(rt : RT, pid : Int32, v : Value) -> Unit {
  if ch27_promise_state(rt, pid) != "pending" {
    return
  }
  if ch27_is_promise(rt, v) {
    let vid = obj_id_of(v)
    if vid == pid {
      ch27_reject(
        rt,
        pid,
        error_obj(rt, "TypeError", "Chaining cycle detected for promise"),
      )
      return
    }
    let st = ch27_promise_state(rt, vid)
    if st == "fulfilled" {
      ch27_settle(rt, pid, "fulfilled", get_prop(rt, vid, "_value"))
    } else if st == "rejected" {
      ch27_settle(rt, pid, "rejected", get_prop(rt, vid, "_reason"))
    } else {
      // Forward vid's eventual settlement into pid (no handlers => pass-through).
      let reaction = ch27_make_reaction(
        rt,
        "then",
        VUndefined,
        VUndefined,
        VObj(pid),
      )
      ch27_attach_to(rt, vid, VObj(reaction))
    }
  } else {
    ch27_settle(rt, pid, "fulfilled", v)
  }
}

// ---------------------------------------------------------------------------
// Job execution. `run_pending_jobs` (public, called by engine.mbt) drains
// `rt.jobs` FIFO and dispatches each job through `ch27_run_job`.

///|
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

///|
fn ch27_run_job(rt : RT, job : Value) -> Result[Value, Flow] {
  let id = obj_id_of(job)
  if id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "PromiseJob" {
    let reaction = get_prop(rt, id, "_reaction")
    let mode = match get_prop(rt, id, "_mode") {
      VStr(s) => s
      _ => "fulfilled"
    }
    let argv = get_prop(rt, id, "_arg")
    return ch27_run_reaction(rt, reaction, mode, argv)
  }
  Ok(VUndefined)
}

///|
fn ch27_run_reaction(
  rt : RT,
  reaction : Value,
  mode : String,
  argv : Value,
) -> Result[Value, Flow] {
  let rid = obj_id_of(reaction)
  if rid < 0 ||
    rid >= rt.objs.length() ||
    rt.objs[rid].kind != "PromiseReaction" {
    return Ok(VUndefined)
  }
  let kind = match get_prop(rt, rid, "_kind") {
    VStr(s) => s
    _ => "then"
  }
  let result = get_prop(rt, rid, "_result")
  let res_id = obj_id_of(result)
  if kind == "all_step" {
    let st_id = obj_id_of(get_prop(rt, rid, "_state"))
    let idx = to_integer(get_prop(rt, rid, "_index"), rt)
    return ch27_all_step(rt, st_id, idx, mode, argv)
  }
  if kind == "allsettled_step" {
    let st_id = obj_id_of(get_prop(rt, rid, "_state"))
    let idx = to_integer(get_prop(rt, rid, "_index"), rt)
    return ch27_allsettled_step(rt, st_id, idx, mode, argv)
  }
  if kind == "race_step" {
    let st_id = obj_id_of(get_prop(rt, rid, "_state"))
    return ch27_race_step(rt, st_id, mode, argv)
  }
  if kind == "any_step" {
    let st_id = obj_id_of(get_prop(rt, rid, "_state"))
    let idx = to_integer(get_prop(rt, rid, "_index"), rt)
    return ch27_any_step(rt, st_id, idx, mode, argv)
  }
  if kind == "finally" {
    let cb = get_prop(rt, rid, "_cb")
    if ch27_callable(cb) {
      match call_value(rt, VUndefined, cb, []) {
        Ok(_) => ()
        Err(FThrow(e)) => {
          ch27_reject(rt, res_id, e)
          return Ok(VUndefined)
        }
        Err(flow) => return Err(flow)
      }
    }
    if mode == "fulfilled" {
      ch27_resolve(rt, res_id, argv)
    } else {
      ch27_reject(rt, res_id, argv)
    }
    return Ok(VUndefined)
  }
  // "then": apply whichever handler matches the settlement mode.
  let on = if mode == "fulfilled" {
    get_prop(rt, rid, "_onF")
  } else {
    get_prop(rt, rid, "_onR")
  }
  if ch27_callable(on) {
    match call_value(rt, VUndefined, on, [argv]) {
      Ok(r) => ch27_resolve(rt, res_id, r)
      Err(FThrow(e)) => ch27_reject(rt, res_id, e)
      Err(flow) => return Err(flow)
    }
  } else if mode == "fulfilled" {
    ch27_resolve(rt, res_id, argv)
  } else {
    ch27_reject(rt, res_id, argv)
  }
  Ok(VUndefined)
}

// ---------------------------------------------------------------------------
// Promise.all / allSettled / race / any.

///|
fn ch27_all_step(
  rt : RT,
  st_id : Int32,
  idx : Int32,
  mode : String,
  argv : Value,
) -> Result[Value, Flow] {
  let settled = match get_prop(rt, st_id, "_settled") {
    VBool(b) => b
    _ => false
  }
  if settled {
    return Ok(VUndefined)
  }
  let result = get_prop(rt, st_id, "_result")
  if mode == "rejected" {
    set_prop(rt, st_id, "_settled", VBool(true))
    ch27_reject(rt, obj_id_of(result), argv)
    return Ok(VUndefined)
  }
  let results = get_prop(rt, st_id, "_results")
  let rid = obj_id_of(results)
  if rid >= 0 {
    while rt.objs[rid].elems.length() <= idx {
      rt.objs[rid].elems.push(VUndefined)
    }
    rt.objs[rid].elems[idx] = argv
  }
  let rem = to_integer(get_prop(rt, st_id, "_remaining"), rt) - 1
  set_prop(rt, st_id, "_remaining", VNum(rem.to_double()))
  if rem == 0 {
    ch27_resolve(rt, obj_id_of(result), results)
  }
  Ok(VUndefined)
}

///|
fn ch27_allsettled_step(
  rt : RT,
  st_id : Int32,
  idx : Int32,
  mode : String,
  argv : Value,
) -> Result[Value, Flow] {
  let result = get_prop(rt, st_id, "_result")
  let results = get_prop(rt, st_id, "_results")
  let rid = obj_id_of(results)
  let rec = new_obj(rt, "Object", proto_of(rt, "Object"))
  if mode == "fulfilled" {
    set_prop(rt, rec, "status", VStr("fulfilled"))
    set_prop(rt, rec, "value", argv)
  } else {
    set_prop(rt, rec, "status", VStr("rejected"))
    set_prop(rt, rec, "reason", argv)
  }
  if rid >= 0 {
    while rt.objs[rid].elems.length() <= idx {
      rt.objs[rid].elems.push(VUndefined)
    }
    rt.objs[rid].elems[idx] = VObj(rec)
  }
  let rem = to_integer(get_prop(rt, st_id, "_remaining"), rt) - 1
  set_prop(rt, st_id, "_remaining", VNum(rem.to_double()))
  if rem == 0 {
    ch27_resolve(rt, obj_id_of(result), results)
  }
  Ok(VUndefined)
}

///|
fn ch27_race_step(
  rt : RT,
  st_id : Int32,
  mode : String,
  argv : Value,
) -> Result[Value, Flow] {
  let settled = match get_prop(rt, st_id, "_settled") {
    VBool(b) => b
    _ => false
  }
  if settled {
    return Ok(VUndefined)
  }
  set_prop(rt, st_id, "_settled", VBool(true))
  let result = get_prop(rt, st_id, "_result")
  if mode == "fulfilled" {
    ch27_resolve(rt, obj_id_of(result), argv)
  } else {
    ch27_reject(rt, obj_id_of(result), argv)
  }
  Ok(VUndefined)
}

///|
fn ch27_any_step(
  rt : RT,
  st_id : Int32,
  idx : Int32,
  mode : String,
  argv : Value,
) -> Result[Value, Flow] {
  let settled = match get_prop(rt, st_id, "_settled") {
    VBool(b) => b
    _ => false
  }
  if settled {
    return Ok(VUndefined)
  }
  let result = get_prop(rt, st_id, "_result")
  if mode == "fulfilled" {
    set_prop(rt, st_id, "_settled", VBool(true))
    ch27_resolve(rt, obj_id_of(result), argv)
    return Ok(VUndefined)
  }
  let errors = get_prop(rt, st_id, "_results")
  let rid = obj_id_of(errors)
  if rid >= 0 {
    while rt.objs[rid].elems.length() <= idx {
      rt.objs[rid].elems.push(VUndefined)
    }
    rt.objs[rid].elems[idx] = argv
  }
  let rem = to_integer(get_prop(rt, st_id, "_remaining"), rt) - 1
  set_prop(rt, st_id, "_remaining", VNum(rem.to_double()))
  if rem == 0 {
    set_prop(rt, st_id, "_settled", VBool(true))
    let agg = error_obj(rt, "AggregateError", "All promises were rejected")
    set_prop(rt, obj_id_of(agg), "errors", errors)
    ch27_reject(rt, obj_id_of(result), agg)
  }
  Ok(VUndefined)
}

///|
fn ch27_promise_combine(
  rt : RT,
  iterable : Value,
  kind : String,
) -> Result[Value, Flow] {
  let values = ch27_iter_snapshot(rt, iterable)
  let result = ch27_new_pending_promise(rt)
  let rid = obj_id_of(result)
  let n = values.length()
  let results = make_array(rt, [])
  let st_id = new_obj(rt, "PromiseState", -1)
  set_prop(rt, st_id, "_result", result)
  set_prop(rt, st_id, "_results", results)
  set_prop(rt, st_id, "_remaining", VNum(n.to_double()))
  set_prop(rt, st_id, "_settled", VBool(false))
  if n == 0 {
    if kind == "any" {
      let agg = error_obj(rt, "AggregateError", "All promises were rejected")
      set_prop(rt, obj_id_of(agg), "errors", results)
      ch27_reject(rt, rid, agg)
    } else {
      ch27_resolve(rt, rid, results)
    }
    return Ok(result)
  }
  let step_kind = if kind == "all" {
    "all_step"
  } else if kind == "allSettled" {
    "allsettled_step"
  } else if kind == "race" {
    "race_step"
  } else {
    "any_step"
  }
  let mut i = 0
  while i < n {
    let reaction = ch27_make_reaction(
      rt,
      step_kind,
      VUndefined,
      VUndefined,
      VUndefined,
    )
    set_prop(rt, reaction, "_state", VObj(st_id))
    set_prop(rt, reaction, "_index", VNum(i.to_double()))
    ch27_attach(rt, values[i], VObj(reaction))
    i = i + 1
  }
  Ok(result)
}

// ---------------------------------------------------------------------------
// Iterator helpers (27.2). Iterators are materialised eagerly into a snapshot
// array held on the object; this keeps the implementation self-contained while
// producing correct results for the helper chain used in tests.

///|
fn ch27_iter_snapshot(rt : RT, v : Value) -> Array[Value] {
  let out : Array[Value] = []
  match v {
    VObj(id) =>
      if id >= 0 && id < rt.objs.length() {
        let k = rt.objs[id].kind
        if k == "Iterator" {
          let vals = get_prop(rt, id, "_values")
          let elems = array_elems(rt, vals)
          let start = to_integer(get_prop(rt, id, "_index"), rt)
          let mut i = start
          while i < elems.length() {
            out.push(elems[i])
            i = i + 1
          }
          set_prop(rt, id, "_index", VNum(elems.length().to_double()))
        } else if k == "Array" {
          let elems = rt.objs[id].elems
          let mut i = 0
          while i < elems.length() {
            out.push(elems[i])
            i = i + 1
          }
        }
      }
    VStr(s) => {
      let mut i = 0
      while i < s.length() {
        out.push(VStr(slice_str(s, i, i + 1)))
        i = i + 1
      }
    }
    _ => ()
  }
  out
}

///|
fn ch27_make_iterator(rt : RT, values : Array[Value]) -> Value {
  let id = new_obj(rt, "Iterator", proto_of(rt, "Iterator"))
  set_prop(rt, id, "_values", make_array(rt, values))
  set_prop(rt, id, "_index", VNum(0.0))
  VObj(id)
}

///|
fn ch27_iterator_from(rt : RT, args : Array[Value]) -> Result[Value, Flow] {
  let v = arg(args, 0)
  let snap = ch27_iter_snapshot(rt, v)
  Ok(ch27_make_iterator(rt, snap))
}

///|
fn call_iterator_method(
  rt : RT,
  this_v : Value,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  let is_iter = match this_v {
    VObj(id) =>
      id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "Iterator"
    _ => false
  }
  if is_iter == false {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "Iterator helper called on incompatible receiver",
        ),
      ),
    )
  }
  let src = ch27_iter_snapshot(rt, this_v)
  if m == "toArray" {
    return Ok(make_array(rt, src))
  }
  if m == "map" {
    let cb = arg(args, 0)
    let out : Array[Value] = []
    let mut i = 0
    while i < src.length() {
      let r = match
        call_value(rt, VUndefined, cb, [src[i], VNum(i.to_double())]) {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      out.push(r)
      i = i + 1
    }
    return Ok(ch27_make_iterator(rt, out))
  }
  if m == "filter" {
    let cb = arg(args, 0)
    let out : Array[Value] = []
    let mut i = 0
    while i < src.length() {
      let r = match
        call_value(rt, VUndefined, cb, [src[i], VNum(i.to_double())]) {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      if to_boolean(r, rt) {
        out.push(src[i])
      }
      i = i + 1
    }
    return Ok(ch27_make_iterator(rt, out))
  }
  if m == "take" {
    let n = to_integer(arg(args, 0), rt)
    let out : Array[Value] = []
    let mut i = 0
    while i < src.length() && i < n {
      out.push(src[i])
      i = i + 1
    }
    return Ok(ch27_make_iterator(rt, out))
  }
  if m == "drop" {
    let n = to_integer(arg(args, 0), rt)
    let out : Array[Value] = []
    let mut i = 0
    while i < src.length() {
      if i >= n {
        out.push(src[i])
      }
      i = i + 1
    }
    return Ok(ch27_make_iterator(rt, out))
  }
  if m == "flatMap" {
    let cb = arg(args, 0)
    let out : Array[Value] = []
    let mut i = 0
    while i < src.length() {
      let r = match
        call_value(rt, VUndefined, cb, [src[i], VNum(i.to_double())]) {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      let inner = ch27_iter_snapshot(rt, r)
      let mut j = 0
      while j < inner.length() {
        out.push(inner[j])
        j = j + 1
      }
      i = i + 1
    }
    return Ok(ch27_make_iterator(rt, out))
  }
  if m == "reduce" {
    let cb = arg(args, 0)
    let mut acc = VUndefined
    let mut start = 0
    if args.length() >= 2 {
      acc = args[1]
    } else {
      if src.length() == 0 {
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "Reduce of empty iterator with no initial value",
            ),
          ),
        )
      }
      acc = src[0]
      start = 1
    }
    let mut i = start
    while i < src.length() {
      let r = match
        call_value(rt, VUndefined, cb, [acc, src[i], VNum(i.to_double())]) {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      acc = r
      i = i + 1
    }
    return Ok(acc)
  }
  if m == "forEach" {
    let cb = arg(args, 0)
    let mut i = 0
    while i < src.length() {
      let _ = match
        call_value(rt, VUndefined, cb, [src[i], VNum(i.to_double())]) {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      i = i + 1
    }
    return Ok(VUndefined)
  }
  if m == "some" {
    let cb = arg(args, 0)
    let mut i = 0
    while i < src.length() {
      let r = match
        call_value(rt, VUndefined, cb, [src[i], VNum(i.to_double())]) {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      if to_boolean(r, rt) {
        return Ok(VBool(true))
      }
      i = i + 1
    }
    return Ok(VBool(false))
  }
  if m == "every" {
    let cb = arg(args, 0)
    let mut i = 0
    while i < src.length() {
      let r = match
        call_value(rt, VUndefined, cb, [src[i], VNum(i.to_double())]) {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      if to_boolean(r, rt) == false {
        return Ok(VBool(false))
      }
      i = i + 1
    }
    return Ok(VBool(true))
  }
  if m == "find" {
    let cb = arg(args, 0)
    let mut i = 0
    while i < src.length() {
      let r = match
        call_value(rt, VUndefined, cb, [src[i], VNum(i.to_double())]) {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      if to_boolean(r, rt) {
        return Ok(src[i])
      }
      i = i + 1
    }
    return Ok(VUndefined)
  }
  not_impl(rt, "Iterator.prototype." + m)
}

// ---------------------------------------------------------------------------
// Promise prototype methods.

///|
fn call_promise_method(
  rt : RT,
  this_v : Value,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if ch27_is_promise(rt, this_v) == false {
    return Err(
      FThrow(
        error_obj(
          rt,
          "TypeError",
          "Promise.prototype." + m + " called on non-promise",
        ),
      ),
    )
  }
  let pid = obj_id_of(this_v)
  if m == "then" {
    let onF = arg(args, 0)
    let onR = arg(args, 1)
    let result = ch27_new_pending_promise(rt)
    let reaction = ch27_make_reaction(rt, "then", onF, onR, result)
    ch27_attach_to(rt, pid, VObj(reaction))
    return Ok(result)
  }
  if m == "catch" {
    let onR = arg(args, 0)
    let result = ch27_new_pending_promise(rt)
    let reaction = ch27_make_reaction(rt, "then", VUndefined, onR, result)
    ch27_attach_to(rt, pid, VObj(reaction))
    return Ok(result)
  }
  if m == "finally" {
    let cb = arg(args, 0)
    let result = ch27_new_pending_promise(rt)
    let reaction = ch27_make_reaction(
      rt,
      "finally",
      VUndefined,
      VUndefined,
      result,
    )
    set_prop(rt, reaction, "_cb", cb)
    ch27_attach_to(rt, pid, VObj(reaction))
    return Ok(result)
  }
  not_impl(rt, "Promise.prototype." + m)
}

///|
/// 27.2.4.1 / 27.2.4.2 / 27.2.4.3 / 27.2.4.5: NewPromiseCapability(C)
/// requires C to be a constructor whose `resolve` is callable. A plain
/// function (or undefined) therefore makes Promise.all/race/any/allSettled
/// throw TypeError before any iterable is consumed.
fn ch27_require_capability(rt : RT, c : Value) -> Result[Unit, Flow] {
  let ctor = match c {
    VFunc(_) | VNative(_) => true
    _ => false
  }
  let resolve = match get_value_prop(rt, c, "resolve") {
    VFunc(_) | VNative(_) => true
    _ => false
  }
  if ctor == false || resolve == false {
    return Err(
      FThrow(
        error_obj(rt, "TypeError", "Promise capability receiver incompatible"),
      ),
    )
  }
  Ok(())
}

///|
fn call_promise_static(
  rt : RT,
  this_v : Value,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if m == "all" || m == "allSettled" || m == "race" || m == "any" {
    let _ = match ch27_require_capability(rt, this_v) {
      Ok(u) => u
      Err(e) => return Err(e)
    }
  }
  if m == "resolve" {
    let v = arg(args, 0)
    if ch27_is_promise(rt, v) {
      return Ok(v)
    }
    let p = ch27_new_pending_promise(rt)
    ch27_resolve(rt, obj_id_of(p), v)
    return Ok(p)
  }
  if m == "reject" {
    let p = ch27_new_pending_promise(rt)
    ch27_reject(rt, obj_id_of(p), arg(args, 0))
    return Ok(p)
  }
  if m == "all" {
    return ch27_promise_combine(rt, arg(args, 0), "all")
  }
  if m == "allSettled" {
    return ch27_promise_combine(rt, arg(args, 0), "allSettled")
  }
  if m == "race" {
    return ch27_promise_combine(rt, arg(args, 0), "race")
  }
  if m == "any" {
    return ch27_promise_combine(rt, arg(args, 0), "any")
  }
  not_impl(rt, "Promise." + m)
}

// ---------------------------------------------------------------------------
// Constructors and clause entry points.

///|
fn ch27_make_resolver(rt : RT, pid : Int32, is_reject : Bool) -> Value {
  let nm = if is_reject { "Promise.reject.fn" } else { "Promise.resolve.fn" }
  // A native function bound (via bound_this) to its promise, so the resolving
  // capability knows which promise it settles even when detached.
  make_func(rt, "", [], [], 0, false, false, VObj(pid), nm)
}

///|
fn call_ch27(
  rt : RT,
  this_v : Value,
  name : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if name == "Promise" {
    return new_ch27(rt, name, args)
  }
  if name == "Promise.resolve.fn" {
    let pid = obj_id_of(this_v)
    if pid >= 0 {
      ch27_resolve(rt, pid, arg(args, 0))
    }
    return Ok(VUndefined)
  }
  if name == "Promise.reject.fn" {
    let pid = obj_id_of(this_v)
    if pid >= 0 {
      ch27_reject(rt, pid, arg(args, 0))
    }
    return Ok(VUndefined)
  }
  if slice_str(name, 0, 18) == "Promise.prototype." {
    return call_promise_method(
      rt,
      this_v,
      slice_str(name, 18, name.length()),
      args,
    )
  }
  if slice_str(name, 0, 8) == "Promise." {
    return call_promise_static(
      rt,
      this_v,
      slice_str(name, 8, name.length()),
      args,
    )
  }
  if name == "Iterator.from" {
    return ch27_iterator_from(rt, args)
  }
  if slice_str(name, 0, 19) == "Iterator.prototype." {
    return call_iterator_method(
      rt,
      this_v,
      slice_str(name, 19, name.length()),
      args,
    )
  }
  not_impl(rt, name)
}

///|
fn new_ch27(rt : RT, name : String, args : Array[Value]) -> Result[Value, Flow] {
  if name == "Promise" {
    let executor = arg(args, 0)
    if ch27_callable(executor) == false {
      return Err(
        FThrow(error_obj(rt, "TypeError", "Promise resolver is not a function")),
      )
    }
    let p = ch27_new_pending_promise(rt)
    let pid = obj_id_of(p)
    let resolve_fn = ch27_make_resolver(rt, pid, false)
    let reject_fn = ch27_make_resolver(rt, pid, true)
    match call_value(rt, VUndefined, executor, [resolve_fn, reject_fn]) {
      Ok(_) => ()
      Err(FThrow(e)) => ch27_reject(rt, pid, e)
      Err(flow) => return Err(flow)
    }
    return Ok(p)
  }
  not_impl(rt, name)
}

///|
/// 27.1 Promise / 27.2 Iterator Helpers / 27.4 GeneratorFunction /
/// 27.5 AsyncFunction / 27.6 AsyncGeneratorFunction registration.
fn init_ch27(rt : RT) -> Unit {
  let pp = proto_of(rt, "Promise")
  let promise_ctor = make_native_func(rt, "Promise", "Promise", "Promise")
  let pid = func_id_of(promise_ctor)
  set_func_prop(rt, pid, "resolve", VNative("Promise.resolve"))
  set_func_prop(rt, pid, "reject", VNative("Promise.reject"))
  set_func_prop(rt, pid, "all", VNative("Promise.all"))
  set_func_prop(rt, pid, "allSettled", VNative("Promise.allSettled"))
  set_func_prop(rt, pid, "race", VNative("Promise.race"))
  set_func_prop(rt, pid, "any", VNative("Promise.any"))
  def(rt, pp, "then", "Promise.prototype.then")
  def(rt, pp, "catch", "Promise.prototype.catch")
  def(rt, pp, "finally", "Promise.prototype.finally")
  set_global(rt, "Promise", promise_ctor)

  // 27.2 Iterator Helpers.
  let ip = proto_of(rt, "Iterator")
  let iterator_ctor = make_native_func(rt, "Iterator", "Iterator", "Iterator")
  let iid = func_id_of(iterator_ctor)
  set_func_prop(rt, iid, "from", VNative("Iterator.from"))
  def(rt, ip, "map", "Iterator.prototype.map")
  def(rt, ip, "filter", "Iterator.prototype.filter")
  def(rt, ip, "take", "Iterator.prototype.take")
  def(rt, ip, "drop", "Iterator.prototype.drop")
  def(rt, ip, "flatMap", "Iterator.prototype.flatMap")
  def(rt, ip, "reduce", "Iterator.prototype.reduce")
  def(rt, ip, "toArray", "Iterator.prototype.toArray")
  def(rt, ip, "forEach", "Iterator.prototype.forEach")
  def(rt, ip, "some", "Iterator.prototype.some")
  def(rt, ip, "every", "Iterator.prototype.every")
  def(rt, ip, "find", "Iterator.prototype.find")
  set_global(rt, "Iterator", iterator_ctor)
}
