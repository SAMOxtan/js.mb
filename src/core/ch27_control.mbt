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
      id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "Promise" &&
      // 25.4.1.6 IsPromise: %Promise.prototype% is an intrinsic
      // prototype with NO [[PromiseState]] internal slot, even though its
      // arena kind matches instances (same guard as Error.isError).
      intrinsic_proto_name(rt, id) == ""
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
fn ch27_is_object(v : Value) -> Bool {
  match v {
    VObj(_) | VFunc(_) | VNative(_) => true
    _ => false
  }
}

///|
fn ch27_is_constructor(v : Value) -> Bool {
  match v {
    VFunc(_) | VNative(_) => true
    _ => false
  }
}

///|
/// 27.2.1.3.1 / 27.2.1.3.2 CreateResolvingFunctions. The resolve/reject pair
/// shares one `alreadyResolved` record; every NewPromiseResolveThenableJob
/// creates a FRESH pair, which is why the guard lives on a record object and
/// not on the promise itself.
fn ch27_make_resolving_functions(rt : RT, pid : Int32) -> (Value, Value, Int32) {
  let rec = new_obj(rt, "PromiseResolvingRecord", -1)
  set_prop(rt, rec, "_promise", VObj(pid))
  set_prop(rt, rec, "_used", VBool(false))
  let resolve = make_func(
    rt,
    "",
    [],
    [],
    0,
    false,
    false,
    VObj(rec),
    "Promise.resolve.fn",
  )
  let reject = make_func(
    rt,
    "",
    [],
    [],
    0,
    false,
    false,
    VObj(rec),
    "Promise.reject.fn",
  )
  // 27.2.1.3.2 steps 3/7: both are anonymous BUILT-IN functions with
  // [[Length]] 1 and no [[Construct]]. make_func skips `length`/`name` for
  // native-backed functions, so they would otherwise inherit 0 from
  // Function.prototype (create-resolving-functions-*.js).
  let rid = func_id_of(resolve)
  set_func_prop(rt, rid, "length", VNum(1.0))
  set_func_prop(rt, rid, "name", VStr(""))
  let jid = func_id_of(reject)
  set_func_prop(rt, jid, "length", VNum(1.0))
  set_func_prop(rt, jid, "name", VStr(""))
  (resolve, reject, rec)
}

///|
/// 7.3.20 SpeciesConstructor(O, defaultConstructor) with %Promise% as the
/// fallback. `Get(O, "constructor")` must go through get_prop_accessor so a
/// user-defined accessor is observed exactly once (test262 ctor-access-count).
fn ch27_species_constructor(rt : RT, o : Value) -> Result[Value, Flow] {
  let fallback = get_prop(rt, rt.global[0], "Promise")
  let c = match get_prop_accessor(rt, o, "constructor") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  // SpeciesConstructor step 2: only `undefined` selects the default;
  // `null` reaches step 3 IsConstructor(C) and must throw TypeError.
  if c is VUndefined {
    return Ok(fallback)
  }
  if ch27_is_object(c) == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "constructor is not an object")),
    )
  }
  // @@species is a well-known symbol: its property key is
  // to_property_key(VSymbol("Symbol.species")) = "Symbol(Symbol.species)",
  // NOT the bare string "Symbol.species".
  let species_key = to_property_key(VSymbol("Symbol.species"), rt)
  let species = match get_prop_accessor(rt, c, species_key) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  if is_nullish(species) {
    return Ok(fallback)
  }
  if ch27_is_constructor(species) == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "@@species is not a constructor")),
    )
  }
  Ok(species)
}

///|
/// 27.2.1.5 NewPromiseCapability(C). `Construct(C, « executor »)` is the
/// load-bearing step: a subclass that returns its own promise, or an executor
/// that replaces resolve/reject, determines the observable behaviour.
fn ch27_new_promise_capability(rt : RT, c : Value) -> Result[Value, Flow] {
  if ch27_is_constructor(c) == false {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "Promise capability receiver is not a constructor",
        ),
      ),
    )
  }
  let cap = new_obj(rt, "PromiseCapability", -1)
  set_prop(rt, cap, "_called", VBool(false))
  set_prop(rt, cap, "_resolve", VUndefined)
  set_prop(rt, cap, "_reject", VUndefined)
  set_prop(rt, cap, "_promise", VUndefined)
  let executor = make_func(
    rt,
    "",
    [],
    [],
    0,
    false,
    false,
    VObj(cap),
    "Promise.capability.executor",
  )
  // 27.2.1.5 step 3: `executor` is an anonymous built-in function with
  // [[Length]] 2.
  let eid = func_id_of(executor)
  set_func_prop(rt, eid, "length", VNum(2.0))
  set_func_prop(rt, eid, "name", VStr(""))
  let promise = match construct(rt, c, [executor]) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  set_prop(rt, cap, "_promise", promise)
  if ch27_callable(get_prop(rt, cap, "_resolve")) == false ||
    ch27_callable(get_prop(rt, cap, "_reject")) == false {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "Promise resolve or reject function is not callable",
        ),
      ),
    )
  }
  Ok(VObj(cap))
}

///|
/// 27.2.4.1.1 GetPromiseResolve / 27.2.1.4 PromiseResolve(C, x).
fn ch27_promise_resolve(rt : RT, c : Value, x : Value) -> Result[Value, Flow] {
  if ch27_is_promise(rt, x) {
    let xc = match get_prop_accessor(rt, x, "constructor") {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    if strict_eq(xc, c) {
      return Ok(x)
    }
  }
  let cap = match ch27_new_promise_capability(rt, c) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let cid = obj_id_of(cap)
  let resolve_fn = get_prop(rt, cid, "_resolve")
  match call_value(rt, VUndefined, resolve_fn, [x]) {
    Ok(_) => ()
    // 27.2.1.4 step 4 is `Perform ? Call(...)`: the abrupt completion
    // PROPAGATES to the caller (IfAbruptCloseIterator /
    // IfAbruptRejectPromise), it does not silently reject `cap`.
    Err(FThrow(e)) => return Err(FThrow(e))
    Err(f) => return Err(f)
  }
  Ok(get_prop(rt, cid, "_promise"))
}

///|
/// Call one of a PromiseCapability's resolving functions. An abrupt call is
/// converted into a rejection through the other function (IfAbruptRejectPromise),
/// never propagated out of an abstract operation's job.
fn ch27_cap_direct(rt : RT, cap : Value, state : String, v : Value) -> Unit {
  let cid = obj_id_of(cap)
  if cid >= 0 &&
    cid < rt.objs.length() &&
    rt.objs[cid].kind == "PromiseCapability" {
    let key = if state == "fulfilled" { "_resolve" } else { "_reject" }
    let other = if state == "fulfilled" { "_reject" } else { "_resolve" }
    let resolve_fn = get_prop(rt, cid, key)
    let ofn = get_prop(rt, cid, other)
    match call_value(rt, VUndefined, resolve_fn, [v]) {
      Ok(_) => ()
      Err(FThrow(e)) => {
        let _ = call_value(rt, VUndefined, ofn, [e])
      }
      Err(_) => ()
    }
    return
  }
  // Internal reactions created without a capability settle the built-in
  // result promise directly (kept for the combine fast paths).
  let pid = obj_id_of(cap)
  if state == "fulfilled" {
    ch27_resolve(rt, pid, v)
  } else {
    ch27_reject(rt, pid, v)
  }
}

///|
fn ch27_cap_settle(rt : RT, rid : Int32, state : String, v : Value) -> Unit {
  ch27_cap_direct(rt, get_prop(rt, rid, "_cap"), state, v)
}

///|
/// 27.2.4.1.2 / 27.2.4.2.1 / 27.2.4.3.1 / 27.2.4.5.1: the per-element
/// `onFulfilled` / `onRejected` built-in function records for Promise.all /
/// allSettled / any. Each owns [[AlreadyCalled]], [[Index]], and a reference
/// to the shared element-state record. These functions are passed to
/// `Invoke(nextPromise, "then", ...)`, so a user-overridden `then` is
/// observable — an internal reaction list would bypass it.
fn ch27_make_step_fn(
  rt : RT,
  st_id : Int32,
  idx : Int32,
  mode : String,
) -> Value {
  let step = new_obj(rt, "PromiseStep", -1)
  set_prop(rt, step, "_state", VObj(st_id))
  set_prop(rt, step, "_index", VNum(idx.to_double()))
  set_prop(rt, step, "_mode", VStr(mode))
  set_prop(rt, step, "_used", VBool(false))
  let step_fn = make_func(
    rt,
    "",
    [],
    [],
    0,
    false,
    false,
    VObj(step),
    "Promise.step.fn",
  )
  // 9.3.3 / 17: these per-element handlers are ANONYMOUS built-in
  // functions with [[Length]] 1. make_func skips own name/length for
  // native-backed functions, but verifyProperty(...element-function-name)
  // requires them to be own properties (W=false E=false C=true via
  // ch20_flags_of's is_native_own_key branch).
  let fid = func_id_of(step_fn)
  // 9.3.3 CreateBuiltinFunction: SetFunctionLength BEFORE
  // SetFunctionName ("Set order: "length", "name"").
  // The resolving-function pair and the capability executor above
  // already use this order; the per-element handler factory did not.
  set_func_prop(rt, fid, "length", VNum(1.0))
  set_func_prop(rt, fid, "name", VStr(""))
  step_fn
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
/// 27.2.1.3.2 Promise Resolve Functions (steps 2-12).
///   * SameValue(resolution, promise) -> RejectPromise(TypeError).
///   * non-Object resolution -> FulfillPromise.
///   * Get(resolution, "then") abrupt -> RejectPromise with the thrown value.
///   * "then" not callable -> FulfillPromise(resolution).
///   * otherwise -> HostEnqueuePromiseJob(NewPromiseResolveThenableJob).
/// The `alreadyResolved` guard lives on the built-in resolve/reject functions
/// (call_ch27), not here; internal callers invoke this exactly once per job.
fn ch27_resolve(rt : RT, pid : Int32, v : Value) -> Unit {
  if ch27_promise_state(rt, pid) != "pending" {
    return
  }
  if obj_id_of(v) == pid {
    ch27_reject(
      rt,
      pid,
      error_obj(rt, "TypeError", "Chaining cycle detected for promise"),
    )
    return
  }
  if ch27_is_object(v) == false {
    ch27_settle(rt, pid, "fulfilled", v)
    return
  }
  let then = match get_prop_accessor(rt, v, "then") {
    Ok(t) => t
    Err(FThrow(e)) => {
      ch27_reject(rt, pid, e)
      return
    }
    Err(_) => return
  }
  if ch27_callable(then) == false {
    ch27_settle(rt, pid, "fulfilled", v)
    return
  }
  let (resolve_fn, reject_fn, rec) = ch27_make_resolving_functions(rt, pid)
  let job = new_obj(rt, "PromiseJob", -1)
  set_prop(rt, job, "_kind", VStr("thenable"))
  set_prop(rt, job, "_then", then)
  set_prop(rt, job, "_resolution", v)
  set_prop(rt, job, "_resolve", resolve_fn)
  set_prop(rt, job, "_reject", reject_fn)
  set_prop(rt, job, "_record", VObj(rec))
  rt.jobs.push(VObj(job))
}

// ---------------------------------------------------------------------------
// Job execution. `run_pending_jobs` (public, called by engine.mbt) drains
// `rt.jobs` FIFO and dispatches each job through `ch27_run_job`.

///|
/// Run every queued Promise job (27.2.1.2 Promise EnqueueJob). The engine
/// facade calls this at microtask checkpoints (after each program evaluation).
pub fn run_pending_jobs(rt : RT) -> Unit {
  // FIFO without shifting the backing array: jobs enqueued by a job are
  // appended and consumed in the same drain pass (27.2.1.2). The cursor is
  // SHARED on the Realm, so a nested drain (async_await_value calls this
  // from inside a job) keeps consuming from the current position rather
  // than replaying index 0 and recursing forever.
  let outermost = rt.jobs_draining[0] == false
  if outermost {
    rt.jobs_draining[0] = true
  }
  while rt.jobs_head[0] < rt.jobs.length() {
    let job = rt.jobs[rt.jobs_head[0]]
    rt.jobs_head[0] = rt.jobs_head[0] + 1
    let _ = ch27_run_job(rt, job)
  }
  // Only the outermost drain may tear down the queue. A nested drain that
  // cleared it here would delete undispatched jobs and end the checkpoint
  // early (fromAsync / CEK Await interleaving).
  if outermost {
    while rt.jobs.length() > 0 {
      let _ = rt.jobs.pop()
    }
    rt.jobs_head[0] = 0
    rt.jobs_draining[0] = false
  }
}

///|
fn ch27_run_job(rt : RT, job : Value) -> Result[Value, Flow] {
  let id = obj_id_of(job)
  if id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "PromiseJob" {
    let job_kind = match get_prop(rt, id, "_kind") {
      VStr(x) => x
      _ => ""
    }
    if job_kind == "thenable" {
      return ch27_run_thenable_job(rt, id)
    }
    // 27.6.1.3 AsyncGeneratorEnqueue: resume one CEK step as a microtask.
    if job_kind == "async-generator" {
      return agen_run_job(rt, id)
    }
    // 23.1.2.x Array.fromAsync: the loop starts after the caller returns.
    if job_kind == "array-from-async" {
      return ch29_run_from_async_start(rt, id)
    }
    // 27.6.1.3: a suspendedStart request's AsyncGeneratorResolve is
    // enqueued one job later so its first Await has the same phase as
    // every later iteration.
    if job_kind == "async-generator-settle" {
      let pid = match get_prop(rt, id, "_pid") {
        VNum(d) => d.to_int()
        _ => -1
      }
      if pid >= 0 {
        ch27_settle(rt, pid, "fulfilled", get_prop(rt, id, "_value"))
      }
      return Ok(VUndefined)
    }
    // 27.4.3.x: the explicit Await(undefined) at the end of
    // DisposeResources settles the capability promise one job later.
    if job_kind == "dispose-async-settle" {
      let pid = match get_prop(rt, id, "_pid") {
        VNum(d) => d.to_int()
        _ => -1
      }
      if pid >= 0 {
        ch27_settle(rt, pid, "fulfilled", VUndefined)
      }
      return Ok(VUndefined)
    }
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
/// 27.2.1.3.3 NewPromiseResolveThenableJob: call `then` with a fresh pair of
/// resolving functions. If the call is abrupt and neither function was
/// invoked, reject with the thrown value; otherwise the alreadyResolved guard
/// makes the original settlement win.
fn ch27_run_thenable_job(rt : RT, jid : Int32) -> Result[Value, Flow] {
  let then = get_prop(rt, jid, "_then")
  let resolution = get_prop(rt, jid, "_resolution")
  let resolve_fn = get_prop(rt, jid, "_resolve")
  let reject_fn = get_prop(rt, jid, "_reject")
  let rec = obj_id_of(get_prop(rt, jid, "_record"))
  match call_value(rt, resolution, then, [resolve_fn, reject_fn]) {
    Ok(_) => ()
    Err(FThrow(e)) => {
      let used = match get_prop(rt, rec, "_used") {
        VBool(b) => b
        _ => false
      }
      if used == false {
        let _ = call_value(rt, VUndefined, reject_fn, [e])
      }
    }
    Err(_) => ()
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
  if kind == "async-function" {
    return af_run_reaction(rt, rid, mode, argv)
  }
  if kind == "dynamic-import-continuation" {
    // 13.3.10 ContinueDynamicImport, CEK-driven module evaluation.
    let pid = match get_prop(rt, rid, "_pid") {
      VNum(d) => d.to_int()
      _ => -1
    }
    let mid = match get_prop(rt, rid, "_mid") {
      VNum(d) => d.to_int()
      _ => -1
    }
    if pid >= 0 {
      if mode == "rejected" {
        ch27_reject(rt, pid, argv)
      } else {
        match module_get_namespace(rt, mid, false) {
          Ok(ns) => ch27_resolve(rt, pid, ns)
          Err(f) => ch27_reject(rt, pid, me_flow_value(rt, f))
        }
      }
    }
    return Ok(VUndefined)
  }
  if kind == "module-async-body" {
    // 16.2.1.6.3.3/4/5: the CEK-driven module body finished. Feed the
    // SAME top-level-await state machine used by the queue-based form.
    let mid = match get_prop(rt, rid, "_mid") {
      VNum(d) => d.to_int()
      _ => -1
    }
    if mid >= 0 {
      if mode == "fulfilled" {
        module_async_fulfilled(rt, mid)
      } else {
        let visited : Array[Int32] = []
        module_async_rejected(rt, mid, argv, visited)
      }
      // 16.2.1.6.3.4/5 enqueue newly-available ancestors; this reaction
      // runs as a PromiseJob, outside module_drain's own loop, so it owns
      // the next drain turn.
      module_drain(rt)
    }
    return Ok(VUndefined)
  }
  if kind == "async-generator-return" {
    return agen_run_return_reaction(rt, rid, mode, argv)
  }
  if kind == "async-generator-yield" {
    return agen_run_yield_reaction(rt, rid, mode, argv)
  }
  if kind == "async-from-sync" {
    // 27.1.5.2 AsyncFromSyncIteratorContinuation's onFulfilled:
    // resolve the capability with CreateIterResultObject(value, done).
    // Kept as a reaction kind so the job goes through the SAME rt.jobs
    // FIFO as every other microtask (no inline drain).
    let cap = get_prop(rt, rid, "_result")
    if mode == "fulfilled" {
      let done = match get_prop(rt, rid, "_afs_done") {
        VBool(b) => b
        _ => false
      }
      ch27_cap_direct(rt, cap, "fulfilled", iter_result(rt, argv, done))
    } else {
      ch27_cap_direct(rt, cap, "rejected", argv)
    }
    return Ok(VUndefined)
  }
  if kind == "finally" {
    let cb = get_prop(rt, rid, "_cb")
    if ch27_callable(cb) {
      match call_value(rt, VUndefined, cb, []) {
        Ok(_) => ()
        Err(FThrow(e)) => {
          ch27_cap_settle(rt, rid, "rejected", e)
          return Ok(VUndefined)
        }
        Err(flow) => return Err(flow)
      }
    }
    if mode == "fulfilled" {
      ch27_cap_settle(rt, rid, "fulfilled", argv)
    } else {
      ch27_cap_settle(rt, rid, "rejected", argv)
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
      Ok(r) => ch27_cap_settle(rt, rid, "fulfilled", r)
      Err(FThrow(e)) => ch27_cap_settle(rt, rid, "rejected", e)
      Err(flow) => return Err(flow)
    }
  } else if mode == "fulfilled" {
    ch27_cap_settle(rt, rid, "fulfilled", argv)
  } else {
    ch27_cap_settle(rt, rid, "rejected", argv)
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
  let cap = get_prop(rt, st_id, "_cap")
  if mode == "rejected" {
    set_prop(rt, st_id, "_settled", VBool(true))
    ch27_cap_direct(rt, cap, "rejected", argv)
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
  // 27.2.4.1: remainingElementsCount starts at 1 for the iterator
  // itself; settling before IteratorStepValue reports DONE is premature.
  if rem == 0 && ch27_iter_done(rt, st_id) {
    ch27_cap_direct(rt, cap, "fulfilled", results)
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
  let cap = get_prop(rt, st_id, "_cap")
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
  if rem == 0 && ch27_iter_done(rt, st_id) {
    ch27_cap_direct(rt, cap, "fulfilled", results)
  }
  Ok(VUndefined)
}

///|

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
  let cap = get_prop(rt, st_id, "_cap")
  if mode == "fulfilled" {
    set_prop(rt, st_id, "_settled", VBool(true))
    ch27_cap_direct(rt, cap, "fulfilled", argv)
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
  if rem == 0 && ch27_iter_done(rt, st_id) {
    set_prop(rt, st_id, "_settled", VBool(true))
    let agg = error_obj(rt, "AggregateError", "All promises were rejected")
    set_prop(rt, obj_id_of(agg), "errors", errors)
    ch27_cap_direct(rt, cap, "rejected", agg)
  }
  Ok(VUndefined)
}

///|
fn ch27_iter_done(rt : RT, st_id : Int32) -> Bool {
  match get_prop(rt, st_id, "_iter_done") {
    VBool(b) => b
    _ => false
  }
}

///|
/// IfAbruptCloseIterator: an abrupt completion inside the combine loop
/// closes the iterator FIRST (7.4.6), then rejects the result capability
/// with the ORIGINAL abrupt value; a throwing `return` is not swallowed.
fn ch27_combine_close_reject(
  rt : RT,
  it : Value,
  cap : Value,
  reason : Value,
) -> Unit {
  let _ = iter_close(rt, it)
  ch27_cap_direct(rt, cap, "rejected", reason)
}

///|
fn ch27_promise_combine(
  rt : RT,
  c : Value,
  iterable : Value,
  kind : String,
) -> Result[Value, Flow] {
  // 27.2.4.1 step 2: NewPromiseCapability(C) BEFORE touching the iterable.
  let cap = match ch27_new_promise_capability(rt, c) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let cid = obj_id_of(cap)
  let result = get_prop(rt, cid, "_promise")
  let cap_resolve = get_prop(rt, cid, "_resolve")
  let cap_reject = get_prop(rt, cid, "_reject")
  // 27.2.4.1.1 GetPromiseResolve: an abrupt Get(C, "resolve") rejects the
  // result capability instead of throwing out of Promise.all/race/any.
  let promise_resolve = match get_prop_accessor(rt, c, "resolve") {
    Ok(v) => {
      // 27.2.4.1.1: IsCallable(promiseResolve) false -> TypeError. The
      // abrupt completion is IfAbruptRejectPromise'd through the capability,
      // so GetIterator is never reached (and poisoned @@iterator getters
      // stay unobserved).
      if ch27_callable(v) == false {
        ch27_cap_direct(
          rt, cap, "rejected",
          error_obj(rt, "TypeError", "Promise.resolve is not callable"),
        )
        return Ok(result)
      }
      v
    }
    Err(FThrow(e)) => {
      ch27_cap_direct(rt, cap, "rejected", e)
      return Ok(result)
    }
    Err(f) => return Err(f)
  }
  // 27.2.4.1 step 3: GetIterator(iterable, sync) happens AFTER
  // NewPromiseCapability and GetPromiseResolve; its own abrupt completion
  // rejects the capability without closing anything (no iterator exists).
  let iterator = match iter_get(rt, iterable) {
    Ok(x) => x
    Err(FThrow(e)) => {
      ch27_cap_direct(rt, cap, "rejected", e)
      return Ok(result)
    }
    Err(f) => return Err(f)
  }
  let results = make_array(rt, [])
  let st_id = new_obj(rt, "PromiseState", -1)
  set_prop(rt, st_id, "_cap", cap)
  set_prop(rt, st_id, "_results", results)
  // remainingElementsCount starts at 1 for the iterator itself.
  set_prop(rt, st_id, "_remaining", VNum(1.0))
  set_prop(rt, st_id, "_settled", VBool(false))
  set_prop(rt, st_id, "_kind", VStr(kind))
  set_prop(rt, st_id, "_iter_done", VBool(false))
  let mut i = 0
  let mut done = false
  while done == false {
    // 27.2.4.1 step 4: IteratorStepValue, not a whole-iterable snapshot.
    let value = match iter_step_value(rt, iterator) {
      Ok(Some(v)) => v
      Ok(None) => {
        done = true
        continue
      }
      Err(FThrow(e)) => {
        // 27.2.4.1 step 4: an abrupt IteratorStepValue only sets
        // [[Done]] and rejects the capability; it does NOT close the
        // iterator (iter-step-err-no-close.js). IfAbruptCloseIterator
        // applies to the steps AFTER a value has been obtained.
        ch27_cap_direct(rt, cap, "rejected", e)
        return Ok(result)
      }
      Err(f) => return Err(f)
    }
    let rem0 = to_integer(get_prop(rt, st_id, "_remaining"), rt)
    set_prop(rt, st_id, "_remaining", VNum((rem0 + 1).to_double()))
    // 27.2.4.1: `Call(promiseResolve, C, « nextValue »)` turns every
    // element (including thenables and foreign promises) into a promise.
    let next = match call_value(rt, c, promise_resolve, [value]) {
      Ok(v) => v
      Err(FThrow(e)) => {
        ch27_combine_close_reject(rt, iterator, cap, e)
        return Ok(result)
      }
      Err(f) => return Err(f)
    }
    // 27.2.4.1 / 27.2.4.2 / 27.2.4.3 / 27.2.4.5 all use
    // `Invoke(nextPromise, "then", « onFulfilled, onRejected »)` rather
    // than PerformPromiseThen: an own `then` on a promise instance must be
    // called (test/built-ins/Promise/race/resolve-prms-cstm-then.js).
    let on_fulfilled = if kind == "race" || kind == "any" {
      // 27.2.4.5: ANY's onFulfilled is capability.[[Resolve]] itself, NOT
      // a resolve-element function with [[AlreadyCalled]].
      cap_resolve
    } else {
      ch27_make_step_fn(rt, st_id, i, "fulfilled")
    }
    let on_rejected = if kind == "all" || kind == "race" {
      cap_reject
    } else {
      ch27_make_step_fn(rt, st_id, i, "rejected")
    }
    let then = match get_prop_accessor(rt, next, "then") {
      Ok(v) => v
      Err(FThrow(e)) => {
        ch27_combine_close_reject(rt, iterator, cap, e)
        return Ok(result)
      }
      Err(f) => return Err(f)
    }
    match call_value(rt, next, then, [on_fulfilled, on_rejected]) {
      Ok(_) => ()
      Err(FThrow(e)) => {
        // IfAbruptCloseIterator: close before rejecting the capability.
        ch27_combine_close_reject(rt, iterator, cap, e)
        return Ok(result)
      }
      Err(f) => return Err(f)
    }
    i = i + 1
  }
  // 27.2.4.1 step 4.a.vi: the iterator's own 1 is subtracted only once
  // IteratorStepValue reports DONE; then rem==0 settles the capability.
  set_prop(rt, st_id, "_iter_done", VBool(true))
  let rem = to_integer(get_prop(rt, st_id, "_remaining"), rt) - 1
  set_prop(rt, st_id, "_remaining", VNum(rem.to_double()))
  if rem == 0 && kind != "race" {
    if kind == "any" {
      let agg = error_obj(rt, "AggregateError", "All promises were rejected")
      set_prop(rt, obj_id_of(agg), "errors", results)
      ch27_cap_direct(rt, cap, "rejected", agg)
    } else {
      ch27_cap_direct(rt, cap, "fulfilled", results)
    }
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
/// 27.1.2 / 24.1.3 / 24.2.3: build an Iterator object from a snapshot list.
/// This is the shared public constructor used by Map/Set/Array iterators and
/// by the Iterator Helpers; `next()` consumes the `_index` cursor.
pub fn ch27_make_iterator(rt : RT, values : Array[Value]) -> Value {
  ch27_make_iterator_spec(rt, values, "")
}

///|
/// 27.1.3 / 23.1.5 / 24.1.5 / 24.2.5: an Iterator instance's
/// [[Prototype]] is the matching %*IteratorPrototype% specialization,
/// which itself chains to %IteratorPrototype%. The object's `kind`
/// stays "Iterator" because call_iterator_method gates its fast path
/// on that brand, not on the prototype.
pub fn ch27_make_iterator_spec(
  rt : RT,
  values : Array[Value],
  spec : String,
) -> Value {
  let sp = proto_of(rt, spec)
  let proto = if sp >= 0 { sp } else { proto_of(rt, "Iterator") }
  let id = new_obj(rt, "Iterator", proto)
  set_prop(rt, id, "_values", make_array(rt, values))
  set_prop(rt, id, "_index", VNum(0.0))
  VObj(id)
}

///|
/// 23.1.3.x / 24.1.3.x / 24.2.3.x: %ArrayIteratorPrototype%,
/// %MapIteratorPrototype% and %SetIteratorPrototype% keep a live
/// [[IteratedObject]] / [[MapNextIndex]] cursor, NOT a snapshot.
/// `mode` encodes the source shape and the iteration kind.
pub fn ch27_make_live_iterator(
  rt : RT,
  values : Array[Value],
  src : Int32,
  mode : String,
  spec : String,
) -> Value {
  let v = ch27_make_iterator_spec(rt, values, spec)
  let id = obj_id_of(v)
  set_prop(rt, id, "_src", VObj(src))
  set_prop(rt, id, "_mode", VStr(mode))
  set_prop(rt, id, "_closed", VBool(false))
  v
}

///|
/// Rebuild the result sequence from the CURRENT state of the source
/// object. Array length comes from `array_length_of` (push is visible),
/// Map/Set from the pair/single element store, TypedArray from elems.
/// 23.1.5.2.1 step 9: the array-like branch performs
/// `? LengthOfArrayLike(array)` (a real [[Get]]), so the helper can now
/// carry an abrupt completion from a `length` getter out to next().
fn ch27_live_values(
  rt : RT,
  src : Int32,
  mode : String,
) -> Result[Array[Value], Flow] {
  let out : Array[Value] = []
  if src < 0 || src >= rt.objs.length() {
    return Ok(out)
  }
  let o = rt.objs[src]
  if mode == "array:keys" ||
    mode == "array:values" ||
    mode == "array:entries" ||
    mode == "ta:keys" ||
    mode == "ta:values" ||
    mode == "ta:entries" {
    let is_array_mode = mode == "array:keys" ||
      mode == "array:values" ||
      mode == "array:entries"
    let ta_src = is_ta_kind(o.kind) && o.kind != "TypedArray"
    // 23.2.5.1.3 / 10.4.5: a length-tracking view derives its length
    // from the CURRENT Data Block, so a resize between next() calls is
    // observable (resizable-buffer-grow-mid-iteration.js). The element
    // cache alone is the construction-time length.
    let n = if is_array_mode && ta_src == false {
      // A length getter can re-enter next(); reading the arena slot
      // would skip it entirely (next-reads-index-before-length.js).
      match array_like_len_full(rt, VObj(src)) {
        Ok(x) => x.to_int()
        Err(e) => return Err(e)
      }
    } else {
      ta_resync_view(rt, src)
      ta_view_len(rt, src)
    }
    let mut k = 0
    while k < n {
      let v = if is_array_mode && ta_src == false {
        // 23.1.5.2.1 step 10: `Let elementValue be ? Get(array, indexName)`.
        // A throwing index getter MUST propagate out of next(); swallowing
        // it as undefined let the for-of body run with a phantom element
        // (array-key-get-error.js).
        match array_like_get(rt, VObj(src), k.to_string()) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
      } else {
        ta_elem_at(rt, src, k)
      }
      if mode == "array:keys" || mode == "ta:keys" {
        out.push(VNum(k.to_double()))
      } else if mode == "array:values" || mode == "ta:values" {
        out.push(v)
      } else {
        let pair : Array[Value] = [VNum(k.to_double()), v]
        out.push(make_array(rt, pair))
      }
      k = k + 1
    }
  } else if mode == "map:keys" || mode == "map:values" || mode == "map:entries" {
    let e = o.elems
    let mut i = 0
    while i + 1 < e.length() {
      if mode == "map:keys" {
        out.push(e[i])
      } else if mode == "map:values" {
        out.push(e[i + 1])
      } else {
        let pair : Array[Value] = [e[i], e[i + 1]]
        out.push(make_array(rt, pair))
      }
      i = i + 2
    }
  } else if mode == "set:values" || mode == "set:entries" {
    let e = o.elems
    let mut i = 0
    while i < e.length() {
      if mode == "set:values" {
        out.push(e[i])
      } else {
        let pair : Array[Value] = [e[i], e[i]]
        out.push(make_array(rt, pair))
      }
      i = i + 1
    }
  }
  Ok(out)
}

///|
fn call_iterator_method(
  rt : RT,
  this_v : Value,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  // sec-iterator.prototype.chunks / windows: real GetIteratorDirect
  // semantics, so this must precede the snapshot-iterator fast path.
  if m == "chunks" || m == "windows" {
    return chunk_construct(rt, this_v, m, args)
  }
  let is_iter = match this_v {
    VObj(id) =>
      id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "Iterator"
    _ => false
  }
  // 27.1.2: a snapshot Iterator (created by ch27_make_iterator) uses its
  // `_values` cursor. A GENERIC iterator (subclass of %Iterator%) must be
  // driven by the real IteratorStepValue / IteratorClose protocol, and
  // iterator-valued helpers are LAZY — never drained into an array.
  if is_iter == false {
    // 27.1.2.x: argument validation (IsCallable / ToIntegerOrInfinity)
    // happens BEFORE GetIteratorDirect's `Get(O, "next")`. Do not read
    // [[NextMethod]] here: `argument-effect-order.js` asserts the receiver's
    // `get next` is untouched when the argument is invalid. iter_step_value
    // reaches iter_record_next only after the arguments are accepted.
    if m == "next" {
      let next_m = match iter_record_next(rt, this_v) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if ch27_callable(next_m) == false {
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "Iterator helper called on incompatible receiver",
            ),
          ),
        )
      }
      // 21.1.5.3 / 27.1.2.1: an object that merely INHERITS the intrinsic
      // iterator's `next` does not own its internal slots. Re-entering the
      // same native through call_value would recurse forever, so brand-check
      // the receiver here and throw TypeError as the spec requires.
      if next_m is VNative("Iterator.prototype.next") {
        let oid = obj_id_of(this_v)
        if oid >= 0 &&
          oid < rt.objs.length() &&
          rt.objs[oid].props.contains("_values") &&
          rt.objs[oid].props.contains("_index") {
          let vals = array_elems(rt, get_prop(rt, oid, "_values"))
          let idx = to_integer(get_prop(rt, oid, "_index"), rt)
          let res = new_obj(rt, "Object", proto_of(rt, "Object"))
          if idx < 0 || idx >= vals.length() {
            set_prop(rt, res, "done", VBool(true))
            set_prop(rt, res, "value", VUndefined)
          } else {
            set_prop(rt, res, "done", VBool(false))
            set_prop(rt, res, "value", vals[idx])
            set_prop(rt, oid, "_index", VNum((idx + 1).to_double()))
          }
          return Ok(VObj(res))
        }
        return Err(
          FThrow(
            error_obj(rt, "TypeError", "next called on incompatible receiver"),
          ),
        )
      }
      return call_value(rt, this_v, next_m, [])
    }
    let h = match ch27_generic_helper(rt, this_v, m, args) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    match h {
      Some(v) => return Ok(v)
      None => ()
    }
    return ch27_generic_consume(rt, this_v, m, args)
  }
  // 27.1.2.1 IteratorResult: { value, done }. This MUST run before
  // ch27_iter_snapshot(), which consumes the WHOLE list and advances the
  // cursor — putting next() after it returned done:true on the first call.
  if m == "next" {
    let id = obj_id_of(this_v)
    // 22.2.7.2.1: a RegExpStringIterator is LAZY — RegExpExec (and its
    // observable Get(R, "exec")) happens on EVERY next(), not at
    // @@matchAll time. This must precede the snapshot fast path.
    if id >= 0 && id < rt.objs.length() &&
      rt.objs[id].props.contains("_rs_iter") {
      return rs_iter_next(rt, id)
    }
    let mut vals = array_elems(rt, get_prop(rt, id, "_values"))
    // Live collection iterators rebuild their sequence on every next(),
    // so a push/add AFTER iterator creation is visible (iteration-mutable.js).
    let live_src = match get_prop(rt, id, "_src") {
      VObj(x) => x
      _ => -1
    }
    let live_mode = match get_prop(rt, id, "_mode") {
      VStr(x) => x
      _ => ""
    }
    let closed = match get_prop(rt, id, "_closed") {
      VBool(b) => b
      _ => false
    }
    // 23.1.5.2.1 %ArrayIteratorPrototype%.next: an iterated TypedArray
    // that is out of bounds (RAB shrunk below the view) makes next()
    // throw TypeError instead of quietly finishing the iteration.
    if live_src >= 0 &&
      closed == false &&
      live_src < rt.objs.length() &&
      is_ta_kind(rt.objs[live_src].kind) &&
      rt.objs[live_src].kind != "TypedArray" &&
      ta_view_oob(rt, live_src) {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Cannot operate on an out-of-bounds TypedArray",
          ),
        ),
      )
    }
    // 23.1.5.2.1 step 6 reads [[ArrayLikeNextIndex]] BEFORE step 9
    // LengthOfArrayLike. A length getter can call next() reentrantly;
    // reading `_index` afterwards made the outer call use the nested
    // call's advanced index (next-reads-index-before-length.js).
    let idx = to_integer(get_prop(rt, id, "_index"), rt)
    if live_src >= 0 && closed == false {
      vals = match ch27_live_values(rt, live_src, live_mode) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    }
    let res = new_obj(rt, "Object", proto_of(rt, "Object"))
    if closed || idx < 0 || idx >= vals.length() {
      set_prop(rt, res, "done", VBool(true))
      set_prop(rt, res, "value", VUndefined)
      // 23.1.3.x / 24.1.3.x: once exhausted, %Iterator% stays
      // exhausted even if the source grows again.
      if live_src >= 0 && closed == false {
        set_prop(rt, id, "_closed", VBool(true))
      }
    } else {
      set_prop(rt, res, "done", VBool(false))
      set_prop(rt, res, "value", vals[idx])
      set_prop(rt, id, "_index", VNum((idx + 1).to_double()))
    }
    return Ok(VObj(res))
  }
  // 27.1.2.12 includes / 27.1.2.13 join: a live ArrayIterator keeps its
  // sequence in `_src`/`_mode`, not in the empty `_values` slot. Both must
  // use the real IteratorStepValue channel (jillclimb iterator_visit::begin
  // / iterator_join::begin), exactly like every/some/find below.
  // 27.1.2.x: iterator-valued helpers on a snapshot Iterator must still
  // produce a %IteratorHelperPrototype% instance, not a plain Iterator
  // from ch27_make_iterator. wellKnownIntrinsicObjects.js obtains that
  // intrinsic via Object.getPrototypeOf(Iterator.from([]).drop(0)); the
  // snapshot fast path returned %Iterator.prototype% instead, breaking
  // result-is-iterator.js / result-is-iterator-helper.js across concat,
  // zip, zipKeyed and the helper families. Route construction through the
  // same lazy helper channel used for generic receivers.
  if m == "map" || m == "filter" || m == "flatMap" || m == "take" ||
    m == "drop" {
    let h = match ch27_generic_helper(rt, this_v, m, args) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    match h {
      Some(v) => return Ok(v)
      None => ()
    }
  }
  // 27.1.2.x consuming helpers are LAZY even on a snapshot Iterator:
  // ch27_iter_snapshot drains the whole cursor, so an early exit would
  // leave next() done:true instead of the remaining value
  // (iterator-has-no-return.js in every/find/some). Same reasoning as the
  // `includes` branch above, but routed through the shared consume channel.
  if m == "every" ||
    m == "some" ||
    m == "find" ||
    m == "forEach" ||
    m == "includes" ||
    m == "join" {
    return ch27_generic_consume(rt, this_v, m, args)
  }
  // 27.1.2.x: reduce is a consuming helper, so it must use the real
  // IteratorStepValue channel like every/some/find/includes/join.
  // jillclimb iterator_visit::begin puts IteratorMethod::Reduce in the
  // same Visit arm; a live ArrayIterator keeps its sequence in
  // `_src`/`_mode`, not in the empty `_values` snapshot slot.
  if m == "reduce" {
    return ch27_generic_consume(rt, this_v, m, args)
  }
  // 27.1.2.x: iterator-valued helpers return a %IteratorHelperPrototype%
  // instance, even when the receiver is one of our snapshot Iterators.
  // Draining into a new snapshot Iterator made
  // Object.getPrototypeOf(Iterator.from([]).drop(0)) equal
  // %Iterator.prototype% instead of %IteratorHelperPrototype%
  // (wellKnownIntrinsicObjects.js / zip/result-is-iterator.js), and lost
  // laziness / per-step abrupt-completion ordering.
  if m == "map" ||
    m == "filter" ||
    m == "flatMap" ||
    m == "take" ||
    m == "drop" {
    let h = match ch27_generic_helper(rt, this_v, m, args) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    match h {
      Some(v) => return Ok(v)
      None => ()
    }
  }
  let src = ch27_iter_snapshot(rt, this_v)
  if m == "toArray" {
    return Ok(make_array(rt, src))
  }
  if m == "map" {
    let cb = arg(args, 0)
    if ch27_callable(cb) == false {
      return Err(FThrow(error_obj(rt, "TypeError", "mapper is not callable")))
    }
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
    if ch27_callable(cb) == false {
      return Err(FThrow(error_obj(rt, "TypeError", "mapper is not callable")))
    }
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
    if ch27_callable(cb) == false {
      return Err(FThrow(error_obj(rt, "TypeError", "mapper is not callable")))
    }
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
    // 27.1.3.x: If IsCallable(callbackfn) is false, throw a TypeError.
    // check happens BEFORE GetIterator / iteration, so even an empty
    // iterator with no callback throws (error-from-correct-realm.js).
    if ch27_callable(cb) == false {
      return Err(
        FThrow(error_obj(rt, "TypeError", "callback is not callable")),
      )
    }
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
  if m == "join" {
    // 27.1.2.13: separator defaults to ","; undefined/null stringify as "".
    let sep = arg(args, 0)
    // 27.1.2.13 step 2: ? ToString(separator) — a throwing / coercible
    // separator must go through ToPrimitive, not the projection to_string.
    let sp = if sep is VUndefined {
      ","
    } else {
      match to_string_checked(sep, rt) {
        Ok(t) => t
        Err(e) => {
          // jillclimb iterator_join::Join::text: close on abrupt separator
          // conversion even when GetIteratorDirect has not run yet.
          // Same IfAbruptCloseIterator rule: keep the original abrupt
          // completion, ignore a fresh close error (jillclimb Closing::failed).
          let _ = iter_close(rt, this_v)
          return Err(e)
        }
      }
    }
    let mut out = ""
    let mut i = 0
    while i < src.length() {
      if i > 0 {
        out = out + sp
      }
      match src[i] {
        VUndefined | VNull => ()
        x =>
          match to_string_checked(x, rt) {
            Ok(t) => out = out + t
            Err(e) => return Err(e)
          }
      }
      i = i + 1
    }
    return Ok(VStr(out))
  }
  not_impl(rt, "Iterator.prototype." + m)
}

// ---------------------------------------------------------------------------
// Promise prototype methods.

///|
/// 27.2.5.3 steps 5.b/6: an anonymous built-in thunk carrying the
/// species constructor C and onFinally closure (length 1, name "").
/// Bound to a state object via make_func's bound_this (same pattern as
/// "Promise.step.fn").
fn ch27_finally_fn(rt : RT, c : Value, on : Value, mode : String) -> Value {
  let st = new_obj(rt, "PromiseFinally", -1)
  set_prop(rt, st, "_C", c)
  set_prop(rt, st, "_on_finally", on)
  set_prop(rt, st, "_mode", VStr(mode))
  let f = make_func(
    rt,
    "",
    [],
    [],
    0,
    false,
    false,
    VObj(st),
    "Promise.finally.fn",
  )
  let fid = func_id_of(f)
  set_func_prop(rt, fid, "name", VStr(""))
  set_func_prop(rt, fid, "length", VNum(1.0))
  f
}

///|
/// valueThunk / thrower of 27.2.5.3 step 5.b.iv / 6.b.iv: an anonymous
/// built-in function of length 0 that returns the original value, or
/// throws the original reason.
fn ch27_finally_thunk(rt : RT, v : Value, mode : String) -> Value {
  let st = new_obj(rt, "PromiseFinally", -1)
  set_prop(rt, st, "_value", v)
  set_prop(rt, st, "_mode", VStr(mode))
  let f = make_func(
    rt,
    "",
    [],
    [],
    0,
    false,
    false,
    VObj(st),
    "Promise.finally.thunk",
  )
  let fid = func_id_of(f)
  set_func_prop(rt, fid, "name", VStr(""))
  set_func_prop(rt, fid, "length", VNum(0.0))
  f
}

///|
/// 27.2.5.3 Promise.prototype.finally: SpeciesConstructor + thenFinally /
/// catchFinally + Invoke(promise, "then", ...). No [[PromiseState]] brand
/// check: any Object receiver is valid and its own "then" is observable.
fn ch27_promise_finally(
  rt : RT,
  this_v : Value,
  args : Array[Value],
) -> Result[Value, Flow] {
  if ch27_is_object(this_v) == false {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "Promise.prototype.finally called on non-object",
        ),
      ),
    )
  }
  let c = match ch27_species_constructor(rt, this_v) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let on_finally = arg(args, 0)
  let mut then_f = on_finally
  let mut catch_f = on_finally
  if ch27_callable(on_finally) {
    then_f = ch27_finally_fn(rt, c, on_finally, "then")
    catch_f = ch27_finally_fn(rt, c, on_finally, "catch")
  }
  let then = match get_prop_accessor(rt, this_v, "then") {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  if ch27_callable(then) == false {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "Promise.prototype.finally: then is not callable",
        ),
      ),
    )
  }
  call_value(rt, this_v, then, [then_f, catch_f])
}

///|
fn call_promise_method(
  rt : RT,
  this_v : Value,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if m == "finally" {
    // 27.2.5.3 has no [[PromiseState]] brand check and is observable
    // through SpeciesConstructor / Invoke(promise, "then", ...).
    return ch27_promise_finally(rt, this_v, args)
  }
  if m == "catch" {
    // 27.2.5.1 Promise.prototype.catch: no [[PromiseState]] brand check.
    // Return ? Invoke(promise, "then", « undefined, onRejected »).
    let then = match get_prop_accessor(rt, this_v, "then") {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    if ch27_callable(then) == false {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Promise.prototype.catch: then is not callable",
          ),
        ),
      )
    }
    return call_value(rt, this_v, then, [VUndefined, arg(args, 0)])
  }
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
  // 27.2.5.4: SpeciesConstructor(promise, %Promise%) then
  // NewPromiseCapability(C). PerformPromiseThen is driven through that
  // capability, so a subclass that supplies its own resolve/reject is
  // observable exactly as the specification requires.
  let c = match ch27_species_constructor(rt, this_v) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let cap = match ch27_new_promise_capability(rt, c) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let result = get_prop(rt, obj_id_of(cap), "_promise")
  let kind = if m == "then" || m == "catch" { "then" } else { "finally" }
  let onF = if m == "then" { arg(args, 0) } else { VUndefined }
  let onR = if m == "then" { arg(args, 1) } else { arg(args, 0) }
  let reaction = ch27_make_reaction(rt, kind, onF, onR, result)
  set_prop(rt, reaction, "_cap", cap)
  if m == "finally" {
    set_prop(rt, reaction, "_cb", arg(args, 0))
  }
  ch27_attach_to(rt, pid, VObj(reaction))
  return Ok(result)
}

///|
fn call_promise_static(
  rt : RT,
  this_v : Value,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if m == "resolve" {
    // 27.2.4.5 step 1-2: IsObject(C) is checked BEFORE x is inspected,
    // so `Promise.resolve.call(undefined, promise)` must throw TypeError
    // even when promise.constructor was poisoned to a non-object.
    if ch27_is_object(this_v) == false {
      return Err(
        FThrow(
          error_obj(rt, "TypeError", "Promise.resolve called on non-object"),
        ),
      )
    }
    // 27.2.4.5: PromiseResolve(C, x), not "return x if IsPromise(x)".
    return ch27_promise_resolve(rt, this_v, arg(args, 0))
  }
  if m == "reject" {
    let cap = match ch27_new_promise_capability(rt, this_v) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let cid = obj_id_of(cap)
    // 27.2.4.7 step 4: Perform ? Call(capability.[[Reject]], undefined, «r»).
    // ch27_cap_direct swallows the abrupt into the other capability function
    // (correct for 27.2.4.1 combine executors, wrong here): the executor's
    // reject function throws Test262Error and assert.throws must see it
    // (capability-invocation-error.js).
    match
      call_value(rt, VUndefined, get_prop(rt, cid, "_reject"), [arg(args, 0)]) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    return Ok(get_prop(rt, cid, "_promise"))
  }
  if m == "all" || m == "allSettled" || m == "race" || m == "any" {
    return ch27_promise_combine(rt, this_v, arg(args, 0), m)
  }
  if m == "withResolvers" {
    // 27.2.4.8 Promise.withResolvers (): NewPromiseCapability(C), then
    // OrdinaryObjectCreate(%Object.prototype%) with three
    // CreateDataPropertyOrThrow calls. set_prop writes straight into the
    // arena, which is exactly Define (an inherited setter must not run).
    let cap = match ch27_new_promise_capability(rt, this_v) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let cid = obj_id_of(cap)
    let oid = new_obj(rt, "Object", proto_of(rt, "Object"))
    set_prop(rt, oid, "promise", get_prop(rt, cid, "_promise"))
    set_prop(rt, oid, "resolve", get_prop(rt, cid, "_resolve"))
    set_prop(rt, oid, "reject", get_prop(rt, cid, "_reject"))
    return Ok(VObj(oid))
  }
  not_impl(rt, "Promise." + m)
}

// ---------------------------------------------------------------------------
// Constructors and clause entry points.

///|

///|
fn call_ch27(
  rt : RT,
  this_v : Value,
  name : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  // 27.1.1.1: %Iterator% is not callable without a derived NewTarget.
  if name == "Iterator" {
    return Err(
      FThrow(error_obj(rt, "TypeError", "Iterator is not directly callable")),
    )
  }
  if name == "Iterator.prototype.@@iterator" {
    return Ok(this_v)
  }
  if name == "Promise" {
    return new_ch27(rt, name, args)
  }
  if name == "Promise.finally.fn" {
    let st = obj_id_of(this_v)
    if st < 0 || st >= rt.objs.length() {
      return Ok(VUndefined)
    }
    let c = get_prop(rt, st, "_C")
    let on = get_prop(rt, st, "_on_finally")
    let mode = match get_prop(rt, st, "_mode") {
      VStr(x) => x
      _ => "then"
    }
    let v = arg(args, 0)
    // step i: ? Call(onFinally, undefined)
    let result = match call_value(rt, VUndefined, on, []) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    // step ii: ? PromiseResolve(C, result)
    let pr = match ch27_promise_resolve(rt, c, result) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    // step iii: valueThunk / thrower (length 0)
    let thunk_mode = if mode == "then" { "value" } else { "throw" }
    let thunk = ch27_finally_thunk(rt, v, thunk_mode)
    // step iv: ? Invoke(P, "then", « thunk »)
    let t = match get_prop_accessor(rt, pr, "then") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if ch27_callable(t) == false {
      return Err(
        FThrow(error_obj(rt, "TypeError", "finally: then is not callable")),
      )
    }
    return call_value(rt, pr, t, [thunk])
  }
  if name == "Promise.finally.thunk" {
    let st = obj_id_of(this_v)
    if st < 0 || st >= rt.objs.length() {
      return Ok(VUndefined)
    }
    let v = get_prop(rt, st, "_value")
    let mode = match get_prop(rt, st, "_mode") {
      VStr(x) => x
      _ => "value"
    }
    if mode == "throw" {
      return Err(FThrow(v))
    }
    return Ok(v)
  }
  if name == "Promise.step.fn" {
    let step = obj_id_of(this_v)
    if step < 0 || step >= rt.objs.length() {
      return Ok(VUndefined)
    }
    // [[AlreadyCalled]]: a hostile thenable may invoke the per-element
    // handler twice; only the first call may decrement [[RemainingElements]].
    let used = match get_prop(rt, step, "_used") {
      VBool(b) => b
      _ => false
    }
    if used {
      return Ok(VUndefined)
    }
    set_prop(rt, step, "_used", VBool(true))
    let st = obj_id_of(get_prop(rt, step, "_state"))
    let idx = to_integer(get_prop(rt, step, "_index"), rt)
    let mode = match get_prop(rt, step, "_mode") {
      VStr(x) => x
      _ => "fulfilled"
    }
    let kind = match get_prop(rt, st, "_kind") {
      VStr(x) => x
      _ => "all"
    }
    let v = arg(args, 0)
    if kind == "all" {
      return ch27_all_step(rt, st, idx, mode, v)
    }
    if kind == "allSettled" {
      return ch27_allsettled_step(rt, st, idx, mode, v)
    }
    if kind == "any" {
      return ch27_any_step(rt, st, idx, mode, v)
    }
    if kind == "allKeyed" || kind == "allSettledKeyed" {
      return ch27_keyed_step(rt, st, idx, mode, v)
    }
    return Ok(VUndefined)
  }
  if name == "Promise.capability.executor" {
    // 27.2.1.5.1 GetCapabilitiesExecutor Functions: the guard is on the
    // [[Resolve]] / [[Reject]] SLOTS being undefined, NOT on a "called
    // once" flag. `executor()` sets both slots to undefined, so a second
    // call is legal and checkPoint reaches "abc"; `executor(undefined,
    // fn)` leaves [[Reject]] set and the second call throws TypeError.
    let cap = obj_id_of(this_v)
    if cap < 0 || cap >= rt.objs.length() {
      return Ok(VUndefined)
    }
    let cur_resolve = get_prop(rt, cap, "_resolve")
    let cur_reject = get_prop(rt, cap, "_reject")
    if (cur_resolve is VUndefined) == false ||
      (cur_reject is VUndefined) == false {
      return Err(
        FThrow(
          error_obj(rt, "TypeError", "Promise capability executor called twice"),
        ),
      )
    }
    set_prop(rt, cap, "_resolve", arg(args, 0))
    set_prop(rt, cap, "_reject", arg(args, 1))
    return Ok(VUndefined)
  }
  if name == "Promise.resolve.fn" || name == "Promise.reject.fn" {
    let rec = obj_id_of(this_v)
    let pid = if rec >= 0 &&
      rec < rt.objs.length() &&
      rt.objs[rec].kind == "PromiseResolvingRecord" {
      // 27.2.1.3.1 / 27.2.1.3.2 step 1: one-shot alreadyResolved guard.
      let used = match get_prop(rt, rec, "_used") {
        VBool(b) => b
        _ => false
      }
      if used {
        return Ok(VUndefined)
      }
      set_prop(rt, rec, "_used", VBool(true))
      obj_id_of(get_prop(rt, rec, "_promise"))
    } else {
      rec
    }
    if pid >= 0 {
      if name == "Promise.resolve.fn" {
        ch27_resolve(rt, pid, arg(args, 0))
      } else {
        ch27_reject(rt, pid, arg(args, 0))
      }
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
  if name == "Iterator.from" ||
    name == "Iterator.concat" ||
    name == "Iterator.zip" ||
    name == "Iterator.zipKeyed" {
    return ch27_iterator_static(rt, name, args)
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
    let (resolve_fn, reject_fn, _) = ch27_make_resolving_functions(rt, pid)
    match call_value(rt, VUndefined, executor, [resolve_fn, reject_fn]) {
      Ok(_) => ()
      // 27.2.4.1 step 10.a: Call(resolvingFunctions.[[Reject]], ...).
      // The resolving functions share one alreadyResolved record, so a
      // reject AFTER resolve is a no-op and the exception is ignored —
      // unlike a direct ch27_reject state write, which clobbered it.
      Err(FThrow(e)) => {
        let _ = call_value(rt, VUndefined, reject_fn, [e])
      }
      Err(flow) => return Err(flow)
    }
    return Ok(p)
  }
  if name == "Iterator" {
    // 27.1.1.1: "If NewTarget is undefined or the active function object,
    // throw a TypeError". A direct `new Iterator()` reaches here; a
    // derived `super()` is handled by the SuperCall path in
    // native_dispatch.mbt, which supplies the derived newTarget.
    return Err(
      FThrow(
        error_obj(rt, "TypeError", "Iterator is not directly constructable"),
      ),
    )
  }
  not_impl(rt, name)
}

///|
/// 27.1 Promise / 27.2 Iterator Helpers / 27.4 GeneratorFunction /
/// 27.5 AsyncFunction / 27.6 AsyncGeneratorFunction registration.
fn init_ch27(rt : RT) -> Unit {
  init_disposable(rt)
  let pp = proto_of(rt, "Promise")
  // 27.2.5.5 Promise.prototype[@@toStringTag] = "Promise":
  // symbol-tag-promise-builtin.js deletes it and expects "[object Object]".
  let ptag = to_property_key(VSymbol("Symbol.toStringTag"), rt)
  set_prop(rt, pp, ptag, VStr("Promise"))
  ch20_set_flags(rt, VObj(pp), ptag, false, false, true)
  let promise_ctor = make_native_func(rt, "Promise", "Promise", "Promise")
  let pid = func_id_of(promise_ctor)
  set_func_prop(rt, pid, "resolve", VNative("Promise.resolve"))
  set_func_prop(rt, pid, "reject", VNative("Promise.reject"))
  set_func_prop(rt, pid, "all", VNative("Promise.all"))
  set_func_prop(rt, pid, "allSettled", VNative("Promise.allSettled"))
  set_func_prop(rt, pid, "race", VNative("Promise.race"))
  set_func_prop(rt, pid, "any", VNative("Promise.any"))
  set_func_prop(rt, pid, "withResolvers", VNative("Promise.withResolvers"))
  def(rt, pp, "then", "Promise.prototype.then")
  def(rt, pp, "catch", "Promise.prototype.catch")
  def(rt, pp, "finally", "Promise.prototype.finally")
  set_global(rt, "Promise", promise_ctor)

  // 27.2 Iterator Helpers.
  let ip = proto_of(rt, "Iterator")
  let iterator_ctor = make_native_func(rt, "Iterator", "Iterator", "Iterator")
  let iid = func_id_of(iterator_ctor)
  set_func_prop(rt, iid, "from", VNative("Iterator.from"))
  set_func_prop(rt, iid, "concat", VNative("Iterator.concat"))
  set_func_prop(rt, iid, "zip", VNative("Iterator.zip"))
  set_func_prop(rt, iid, "zipKeyed", VNative("Iterator.zipKeyed"))
  def(rt, ip, "next", "Iterator.prototype.next")
  def(rt, ip, "map", "Iterator.prototype.map")
  def(rt, ip, "filter", "Iterator.prototype.filter")
  def(rt, ip, "take", "Iterator.prototype.take")
  def(rt, ip, "drop", "Iterator.prototype.drop")
  def(rt, ip, "chunks", "Iterator.prototype.chunks")
  def(rt, ip, "windows", "Iterator.prototype.windows")
  def(rt, ip, "flatMap", "Iterator.prototype.flatMap")
  def(rt, ip, "reduce", "Iterator.prototype.reduce")
  def(rt, ip, "toArray", "Iterator.prototype.toArray")
  def(rt, ip, "forEach", "Iterator.prototype.forEach")
  def(rt, ip, "some", "Iterator.prototype.some")
  def(rt, ip, "every", "Iterator.prototype.every")
  def(rt, ip, "find", "Iterator.prototype.find")
  def(rt, ip, "includes", "Iterator.prototype.includes")
  def(rt, ip, "join", "Iterator.prototype.join")
  // 27.1.3: %Iterator.prototype% own properties. The dispatch names are
  // exactly the intrinsic_attrs keys (rows 257/258), so length/name project
  // to 0 / "[Symbol.iterator]" / "[Symbol.dispose]" without a fixture table.
  // 27.1.3: `constructor` and @@toStringTag are ACCESSORS, not data
  // properties (prop-desc.js asserts typeof desc.get/desc.set === "function"
  // and desc.value === undefined). def_getter_setter installs a getter and
  // a setter Function object with the right name/length/attributes.
  def_getter_setter(rt, ip, "constructor", "Iterator.prototype.constructor")
  let tag = to_property_key(VSymbol("Symbol.toStringTag"), rt)
  def_getter_setter(rt, ip, tag, "Iterator.prototype[Symbol.toStringTag]")
  def(
    rt,
    ip,
    to_property_key(VSymbol("Symbol.iterator"), rt),
    "IteratorPrototype[Symbol.iterator]",
  )
  def(
    rt,
    ip,
    to_property_key(VSymbol("Symbol.dispose"), rt),
    "IteratorPrototype[Symbol.dispose]",
  )
  set_global(rt, "Iterator", iterator_ctor)

  // 27.5: %AsyncFunction% is a real constructor whose `prototype` is
  // %AsyncFunction.prototype%; make_native_func installs both directions.
  // It is NOT a global object (spec has no `AsyncFunction` binding), so no
  // set_global here — the constructor is reachable via
  // Object.getPrototypeOf(async function(){}).constructor.
  let afp = proto_of(rt, "AsyncFunction")
  if afp >= 0 {
    let af_ctor = make_native_func(
      rt, "AsyncFunction", "AsyncFunction", "AsyncFunction",
    )
    // 27.5.2: %AsyncFunction%'s [[Prototype]] is the %Function%
    // constructor itself, not %Function.prototype%. func_prototypes is
    // the projection already honoured first by spec_get_prototype_of.
    rt.func_prototypes[func_id_of(af_ctor)] = get_prop(
      rt,
      rt.global[0],
      "Function",
    )
    ch20_set_flags(rt, VObj(afp), "constructor", false, false, true)
  }
}

///|
/// 10.5.4.1 [[OwnPropertyKeys]] with its Result channel. The ordinary
/// `proxy_own_keys` projection swallows an ownKeys trap's exception (it is
/// used by [[OwnPropertyKeys]] callers that cannot carry a Flow), but
/// Promise.allKeyed step 3 is a `?` step and must reject the capability.
fn ch27_keyed_own_keys(rt : RT, input : Value) -> Result[Array[String], Flow] {
  let id = obj_id_of(input)
  if id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "Proxy" {
    let owner : Array[Int32] = []
    let t = match proxy_chain_trap(rt, id, "ownKeys", owner) {
      Ok(None) => return Ok(own_keys(rt, obj_id_of(proxy_chain_leaf(rt, id))))
      Ok(Some(x)) => x
      Err(e) => return Err(e)
    }
    let r = match
      call_value(rt, proxy_handler(rt, owner[0]), t, [
        proxy_target(rt, owner[0]),
      ]) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let out : Array[String] = []
    let xs = array_elems(rt, r)
    let mut i = 0
    while i < xs.length() {
      out.push(to_property_key(xs[i], rt))
      i = i + 1
    }
    return Ok(out)
  }
  Ok(ch20_own_keys(rt, input))
}

///|
/// 27.2.4.x Promise.allKeyed / Promise.allSettledKeyed: the keyed
/// counterpart of ch27_promise_combine. NewPromiseCapability(C) happens
/// BEFORE the input is inspected; a non-Object input rejects the capability
/// (assert.throwsAsync(TypeError, ...)) rather than throwing synchronously.
fn ch27_keyed_combine(
  rt : RT,
  c : Value,
  input : Value,
  kind : String,
) -> Result[Value, Flow] {
  let cap = match ch27_new_promise_capability(rt, c) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let cid = obj_id_of(cap)
  let result = get_prop(rt, cid, "_promise")
  if ch27_is_object(input) == false {
    ch27_cap_direct(
      rt,
      cap,
      "rejected",
      error_obj(rt, "TypeError", "Promise.allKeyed argument is not an object"),
    )
    return Ok(result)
  }
  // GetPromiseResolve(C): one observable Get(C, "resolve").
  let promise_resolve = match get_prop_accessor(rt, c, "resolve") {
    Ok(v) =>
      if ch27_callable(v) {
        v
      } else {
        ch27_cap_direct(
          rt,
          cap,
          "rejected",
          error_obj(rt, "TypeError", "Promise resolve is not callable"),
        )
        return Ok(result)
      }
    Err(FThrow(e)) => {
      ch27_cap_direct(rt, cap, "rejected", e)
      return Ok(result)
    }
    Err(f) => return Err(f)
  }
  // 27.2.4.x step 3-6: allKeys = ? promises.[[OwnPropertyKeys]](); for
  // each, desc = ? promises.[[GetOwnProperty]](key). Both are `?` steps,
  // so a throwing trap rejects the capability; a descriptor of undefined
  // (or a non-enumerable one) means the key is NOT appended. Symbol keys
  // are kept — [[OwnPropertyKeys]] returns them too (symbol-keys.js).
  let ks : Array[String] = []
  let all = match ch27_keyed_own_keys(rt, input) {
    Ok(x) => x
    Err(FThrow(e)) => {
      ch27_cap_direct(rt, cap, "rejected", e)
      return Ok(result)
    }
    Err(f) => return Err(f)
  }
  let mut ai = 0
  while ai < all.length() {
    let d = match ch20_get_own_desc_trap(rt, input, all[ai]) {
      Ok(x) => x
      Err(FThrow(e)) => {
        ch27_cap_direct(rt, cap, "rejected", e)
        return Ok(result)
      }
      Err(f) => return Err(f)
    }
    if (d is VUndefined) == false &&
      to_boolean(get_value_prop(rt, d, "enumerable"), rt) {
      ks.push(all[ai])
    }
    ai = ai + 1
  }
  let n = ks.length()
  let res_obj = new_obj(rt, "Object", -1)
  let key_vals : Array[Value] = []
  let mut ki = 0
  while ki < n {
    key_vals.push(VStr(ks[ki]))
    ki = ki + 1
  }
  let st_id = new_obj(rt, "PromiseState", -1)
  set_prop(rt, st_id, "_cap", cap)
  set_prop(rt, st_id, "_results", VObj(res_obj))
  let val_init : Array[Value] = []
  let mut vi = 0
  while vi < n {
    val_init.push(VUndefined)
    vi = vi + 1
  }
  set_prop(rt, st_id, "_values", make_array(rt, val_init))
  set_prop(rt, st_id, "_keys", make_array(rt, key_vals))
  set_prop(rt, st_id, "_remaining", VNum(n.to_double()))
  set_prop(rt, st_id, "_settled", VBool(false))
  set_prop(rt, st_id, "_kind", VStr(kind))
  if n == 0 {
    ch27_cap_direct(rt, cap, "fulfilled", VObj(res_obj))
    return Ok(result)
  }
  let mut i = 0
  while i < n {
    let v = match get_prop_accessor(rt, input, ks[i]) {
      Ok(x) => x
      Err(FThrow(e)) => {
        ch27_cap_direct(rt, cap, "rejected", e)
        return Ok(result)
      }
      Err(f) => return Err(f)
    }
    let next = match call_value(rt, c, promise_resolve, [v]) {
      Ok(x) => x
      Err(FThrow(e)) => {
        ch27_cap_direct(rt, cap, "rejected", e)
        return Ok(result)
      }
      Err(f) => return Err(f)
    }
    let then = match get_prop_accessor(rt, next, "then") {
      Ok(x) => x
      Err(FThrow(e)) => {
        ch27_cap_direct(rt, cap, "rejected", e)
        return Ok(result)
      }
      Err(f) => return Err(f)
    }
    if ch27_callable(then) == false {
      ch27_cap_direct(
        rt,
        cap,
        "rejected",
        error_obj(rt, "TypeError", "Promise then is not callable"),
      )
      return Ok(result)
    }
    let on_fulfilled = ch27_make_step_fn(rt, st_id, i, "fulfilled")
    let on_rejected = ch27_make_step_fn(rt, st_id, i, "rejected")
    match call_value(rt, next, then, [on_fulfilled, on_rejected]) {
      Ok(_) => ()
      Err(FThrow(e)) => {
        ch27_cap_direct(rt, cap, "rejected", e)
        return Ok(result)
      }
      Err(f) => return Err(f)
    }
    i = i + 1
  }
  Ok(result)
}

///|
/// Per-key reaction: write into the null-prototype result object under the
/// ORIGINAL key (symbol keys stay in their engine-encoded string form), then
/// settle the capability when every key has reported.
fn ch27_keyed_step(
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
  let kind = match get_prop(rt, st_id, "_kind") {
    VStr(x) => x
    _ => "allKeyed"
  }
  let cap = get_prop(rt, st_id, "_cap")
  if kind == "allKeyed" && mode == "rejected" {
    set_prop(rt, st_id, "_settled", VBool(true))
    ch27_cap_direct(rt, cap, "rejected", argv)
    return Ok(VUndefined)
  }
  let keys = array_elems(rt, get_prop(rt, st_id, "_keys"))
  let key = if idx >= 0 && idx < keys.length() {
    to_string(keys[idx], rt)
  } else {
    ""
  }
  let results = get_prop(rt, st_id, "_results")
  let mut written = VUndefined
  if kind == "allSettledKeyed" {
    let rec = new_obj(rt, "Object", proto_of(rt, "Object"))
    if mode == "fulfilled" {
      set_prop(rt, rec, "status", VStr("fulfilled"))
      set_prop(rt, rec, "value", argv)
    } else {
      set_prop(rt, rec, "status", VStr("rejected"))
      set_prop(rt, rec, "reason", argv)
    }
    written = VObj(rec)
  } else {
    written = argv
  }
  // Park the settled value at its ORIGINAL key index. The result object
  // is only assembled once every key has reported
  // (CreateKeyedPromiseCombinatorResultObject), so Object.keys(result)
  // follows the input key order rather than promise-settlement order.
  let vals = array_elems(rt, get_prop(rt, st_id, "_values"))
  if idx >= 0 && idx < vals.length() {
    vals[idx] = written
  }
  let rem = to_integer(get_prop(rt, st_id, "_remaining"), rt) - 1
  set_prop(rt, st_id, "_remaining", VNum(rem.to_double()))
  if rem == 0 {
    let keys = array_elems(rt, get_prop(rt, st_id, "_keys"))
    let out = new_obj(rt, "Object", -1)
    let mut wi = 0
    while wi < keys.length() {
      let k = to_string(keys[wi], rt)
      let wv = if wi < vals.length() { vals[wi] } else { VUndefined }
      set_prop(rt, out, k, wv)
      ch20_set_flags(rt, VObj(out), k, true, true, true)
      wi = wi + 1
    }
    ch27_cap_direct(rt, cap, "fulfilled", VObj(out))
  }
  Ok(VUndefined)
}
