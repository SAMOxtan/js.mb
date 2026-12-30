///|
/// ECMA-262 27.6 AsyncGenerator Objects.
///
/// An AsyncGeneratorMethod's [[Call]] returns an AsyncGenerator object (not a
/// Promise of one); each `next` / `return` / `throw` returns a Promise for an
/// IteratorResult. The body itself is still suspended by the same CEK machine
/// used for synchronous generators (gen_machine.mbt), so this layer owns only
/// the object brand, the promise-capability wrapper and the job that drives
/// one resume step. Layer boundary: ch27_control.mbt owns `rt.jobs` and
/// `ch27_settle`; gen_runtime.mbt owns the resume step; this file composes
/// the two without reaching into either one's internals.

///|
/// 27.6.1.1: create the AsyncGenerator object. FunctionDeclaration-
/// Instantiation and parameter binding already ran in gen_create, so the
/// first `_state` is "suspendedStart" and no body code has executed.
fn agen_validate(rt : RT, v : Value) -> Result[Int32, Flow] {
  let id = obj_id_of(v)
  if id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "AsyncGenerator" {
    return Ok(id)
  }
  Err(
    FThrow(
      error_obj(
        rt, "TypeError", "AsyncGenerator method called on incompatible receiver",
      ),
    ),
  )
}

///|
/// 27.6.1.3 AsyncGeneratorEnqueue: enqueue one resume job and return the
/// freshly created Promise (NewPromiseCapability(%Promise%) semantics). The
/// job is a normal PromiseJob record so `run_pending_jobs` drains it in the
/// same FIFO as every other microtask (9.5 / 27.2.1.2).
fn agen_enqueue(rt : RT, gid : Int32, action : String, arg : Value) -> Value {
  let p = ch27_new_pending_promise(rt)
  // 27.6.1.3: the FIRST resume starts the body synchronously up to its
  // first Await. test262's generated async-generator templates assert
  // `callCount === 1` immediately after iter.next(); deferring the whole
  // body to a PromiseJob made that synchronous assertion fail even though
  // $DONE was eventually called with OK. Later steps keep the job channel.
  let state = match get_prop(rt, gid, "_state") {
    VStr(x) => x
    _ => ""
  }
  if state == "suspendedStart" {
    let pid = obj_id_of(p)
    if action == "return" {
      agen_return_completion(rt, gid, arg, pid)
      return p
    }
    let body = match gen_next(rt, gid, action, arg) {
      Ok(v) => v
      Err(FThrow(e)) => {
        ch27_settle(rt, pid, "rejected", e)
        return p
      }
      Err(_) => return p
    }
    // 27.6.3.5: the first resume may suspend at an Await. gen_resume then
    // returns an intermediate value, NOT the completed IteratorResult; the
    // af_await_step reaction resumes the CEK and af_resume settles _result.
    let st = match get_prop(rt, gid, "_state") {
      VStr(x) => x
      _ => ""
    }
    if st == "suspendedAwait" {
      // 27.6.1.3: while the body's first Await is outstanding, later
      // next()/return()/throw() jobs stay in [[AsyncGeneratorQueue]].
      set_prop(rt, gid, "_agen_await", VBool(true))
      set_prop(rt, gid, "_result", p)
      return p
    }
    match agen_yield_await(rt, gid, body, pid, false, true) {
      Ok(Some(v)) => {
        // 27.6.1.3: the FIRST resume runs synchronously up to its first
        // Await, so AsyncGeneratorResolve settles the capability in this
        // same turn. Queuing an extra "async-generator-settle" job here
        // delayed g1/g2 (implicit return) behind one extra microtask in
        // return-undefined-implicit-and-explicit.js.
        ch27_settle(rt, pid, "fulfilled", v)
      }
      Ok(None) => ()
      Err(FThrow(e)) => ch27_settle(rt, pid, "rejected", e)
      Err(_) => ()
    }
    return p
  }
  let job = new_obj(rt, "PromiseJob", -1)
  set_prop(rt, job, "_kind", VStr("async-generator"))
  set_prop(rt, job, "_gid", VNum(gid.to_double()))
  set_prop(rt, job, "_action", VStr(action))
  set_prop(rt, job, "_arg", arg)
  set_prop(rt, job, "_result", p)
  rt.jobs.push(VObj(job))
  p
}

///|
/// 27.6.3.8 AsyncGeneratorYield: `Await(value)` happens BEFORE the
/// AsyncGeneratorResolve that settles the `next()` capability with the
/// IteratorResult. The CEK machine yields raw values, so this boundary owns
/// the Await. A non-object result or a `done: true` result passes through;
/// an abrupt Await becomes a rejection of the capability (the generator
/// itself is NOT completed here -- that is AsyncGeneratorReject's job).
fn agen_yield_await(
  rt : RT,
  gid : Int32,
  res : Value,
  pid : Int32,
  already_awaited : Bool,
  first_resume : Bool,
) -> Result[Value?, Flow] {
  // 27.6.3.5 step 8: a queued return() already performed
  // Await(resumptionValue.[[Value]]) in agen_return_completion. Doing it a
  // second time here reads a thenable's `then` getter twice.
  if already_awaited {
    return Ok(Some(res))
  }
  match res {
    VObj(id) => {
      let done = match get_prop_accessor(rt, VObj(id), "done") {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      let v = match get_prop_accessor(rt, VObj(id), "value") {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      // 27.6.3.8: Await(value) applies to AsyncGeneratorResolve with
      // done=true too — `it.return(promise)` must deliver the unwrapped
      // value. Only the abrupt-Await RESUME-with-throw path is specific to
      // a suspended yield (done=false).
      // 27.6.3.8 / 27.2.1.4: Await(value) starts with
      // PromiseResolve(%Promise%, value), which reads x.constructor for a
      // Promise x. A poisoned getter is an abrupt completion BEFORE the
      // capability is settled (IfAbruptCloseIterator), so it must resume
      // the generator with a throw completion exactly like a rejected Await.
      if ch27_is_promise(rt, v) {
        let ctor = get_prop(rt, rt.global[0], "Promise")
        match get_prop_accessor(rt, v, "constructor") {
          Ok(_) => ()
          Err(FThrow(e)) => {
            if to_boolean(done, rt) == false {
              let _ = match gen_next(rt, gid, "throw", e) {
                Ok(_) => ()
                Err(_) => ()
              }
            }
            return Err(FThrow(e))
          }
          Err(f) => return Err(f)
        }
      }
      // 27.6.3.8 / 27.6.1.3: the request is NOT settled until Await(value)
      // completes. A pending promise keeps the generator suspended, so
      // later next() requests must not resume the body (their jobs are
      // deferred by agen_run_job). Settle through a reaction exactly like
      // agen_return_completion does for a queued return(value).
      let delegated = match get_prop(rt, id, char_of(0) + "agen_delegated") {
        VBool(true) => true
        _ => false
      }
      // 27.6.3.8 Await(value) ALWAYS goes through a PromiseReaction job,
      // even for an already-settled promise (27.2.1.4 / 9.5). Unwrapping a
      // fulfilled value in place made AsyncGeneratorResolve one microtask
      // early (for-await-of-interleaved). Delegated yield* results keep
      // their Promise value and must stay on the synchronous channel.
      if to_boolean(done, rt) == false && ch27_is_promise(rt, v) &&
        (ch27_promise_state(rt, obj_id_of(v)) == "pending" ||
          (first_resume && delegated == false)) {
        set_prop(rt, gid, "_agen_await", VBool(true))
        let rid = ch27_make_reaction(
          rt, "async-generator-yield", VUndefined, VUndefined, VUndefined,
        )
        set_prop(rt, rid, "_gid", VNum(gid.to_double()))
        set_prop(rt, rid, "_res", VObj(id))
        set_prop(rt, rid, "_cap", VObj(pid))
        ch27_attach_to(rt, obj_id_of(v), VObj(rid))
        return Ok(None)
      }
      let awaited = match async_await_value(rt, v) {
        Ok(x) => x
        Err(FThrow(e)) => {
          if to_boolean(done, rt) == false {
            // 27.6.3.8 / 27.6.3.13 AsyncGeneratorUnwrapYieldResumption:
            // an abrupt Await resumes the generator with a throw
            // completion BEFORE the capability is rejected. Without this
            // the body keeps running after `yield Promise.reject(error)`
            // and the next `next()` yields "unreachable" instead of done.
            let _ = match gen_next(rt, gid, "throw", e) {
              Ok(_) => ()
              Err(_) => ()
            }
          }
          return Err(FThrow(e))
        }
        Err(e) => return Err(e)
      }
      // 27.6.3.8: Await(value) is observable for rejection / suspension,
      // but AsyncGeneratorResolve uses the ORIGINAL value. Only a plain
      // yield / return(promise) replaces it; a yield* delegation result
      // carries the hidden marker and keeps its Promise value intact.
      if get_prop(rt, id, char_of(0) + "agen_delegated") is VBool(true) {
        ()
      } else {
        set_prop(rt, id, "value", awaited)
      }
      Ok(Some(res))
    }
    _ => Ok(Some(res))
  }
}

///|
/// 27.6.1.3 [[AsyncGeneratorQueue]]: while a yield's Await is outstanding,
/// later requests stay queued on the generator. Hidden slots (never pushed
/// into `keys`) keep them out of [[OwnPropertyKeys]].
fn agen_defer_job(rt : RT, gid : Int32, jid : Int32) -> Unit {
  let nk = char_of(0) + "agen_qn"
  let n = match rt.objs[gid].props.get(nk) {
    Some(VNum(d)) => d.to_int()
    _ => 0
  }
  rt.objs[gid].props[char_of(0) + "agen_q" + n.to_string()] = VObj(jid)
  rt.objs[gid].props[nk] = VNum((n + 1).to_double())
}

///|
fn agen_release_jobs(rt : RT, gid : Int32) -> Unit {
  let nk = char_of(0) + "agen_qn"
  let n = match rt.objs[gid].props.get(nk) {
    Some(VNum(d)) => d.to_int()
    _ => 0
  }
  let mut i = 0
  while i < n {
    let k = char_of(0) + "agen_q" + i.to_string()
    match rt.objs[gid].props.get(k) {
      Some(j) => {
        let _ = rt.objs[gid].props.remove(k)
        rt.jobs.push(j)
      }
      None => ()
    }
    i = i + 1
  }
  rt.objs[gid].props[nk] = VNum(0.0)
}

///|
/// 27.6.3.8 AsyncGeneratorResolve (after Await): deliver the awaited value,
/// settle the capability, then let the next queued request resume the body.
fn agen_run_yield_reaction(
  rt : RT,
  rid : Int32,
  mode : String,
  argv : Value,
) -> Result[Value, Flow] {
  let gid = match get_prop(rt, rid, "_gid") {
    VNum(d) => d.to_int()
    _ => -1
  }
  let cap = obj_id_of(get_prop(rt, rid, "_cap"))
  if gid < 0 || cap < 0 {
    return Ok(VUndefined)
  }
  set_prop(rt, gid, "_agen_await", VBool(false))
  if mode == "rejected" {
    // 27.6.3.13 AsyncGeneratorUnwrapYieldResumption: an abrupt Await
    // resumes the generator with a throw completion BEFORE the capability
    // is rejected, so the body's finally / iterator return() still runs.
    let _ = match gen_next(rt, gid, "throw", argv) {
      Ok(_) => ()
      Err(_) => ()
    }
    ch27_settle(rt, cap, "rejected", argv)
    agen_release_jobs(rt, gid)
    return Ok(VUndefined)
  }
  let res = get_prop(rt, rid, "_res")
  set_prop(rt, obj_id_of(res), "value", argv)
  ch27_settle(rt, cap, "fulfilled", res)
  agen_release_jobs(rt, gid)
  Ok(VUndefined)
}

///|
/// 27.6.3.5 step 8: a queued RETURN completion is awaited BEFORE the
/// generator is resumed, and a suspendedStart/completed generator is not
/// resumed at all. Settles the request capability with the IteratorResult.
fn agen_return_completion(
  rt : RT,
  gid : Int32,
  arg : Value,
  pid : Int32,
) -> Unit {
  let state = match get_prop(rt, gid, "_state") {
    VStr(x) => x
    _ => ""
  }
  // 27.6.3.5 step 8.a: PromiseResolve(%Promise%, completion.[[Value]]).
  let ctor = get_prop(rt, rt.global[0], "Promise")
  let p = match ch27_promise_resolve(rt, ctor, arg) {
    Ok(x) => x
    Err(FThrow(e)) => {
      // 27.6.3.4 AsyncGeneratorReject: the abrupt completion resumes the
      // generator with a throw completion (body try/catch can observe it).
      if state == "suspendedYield" {
        let res = match gen_next(rt, gid, "throw", e) {
          Ok(v) => v
          Err(FThrow(e2)) => {
            ch27_settle(rt, pid, "rejected", e2)
            return
          }
          Err(_) => return
        }
        // 27.7.5.1 / af_resume: an explicit `return expr` inside the
        // resumed body suspends at Await (KReturnVal -> CAwait), so
        // gen_resume handed back a placeholder, NOT the IteratorResult.
        // The CEK continuation settles `_result` when it completes.
        if get_prop(rt, gid, "_state") is VStr("suspendedAwait") {
          set_prop(rt, gid, "_result", VObj(pid))
          set_prop(rt, gid, "_agen_await", VBool(true))
          return
        }
        match agen_yield_await(rt, gid, res, pid, false, false) {
          Ok(Some(v)) => ch27_settle(rt, pid, "fulfilled", v)
          Ok(None) => ()
          Err(FThrow(e2)) => ch27_settle(rt, pid, "rejected", e2)
          Err(_) => ()
        }
      } else {
        ch27_settle(rt, pid, "rejected", e)
      }
      return
    }
    Err(_) => return
  }
  // 27.6.3.5 steps 8.b-d: a reaction on the shared job FIFO, so a promise
  // resolved later in the same script turn is still observed.
  let rid = ch27_make_reaction(
    rt, "async-generator-return", VUndefined, VUndefined, VUndefined,
  )
  set_prop(rt, rid, "_gid", VNum(gid.to_double()))
  set_prop(rt, rid, "_cap", VObj(pid))
  set_prop(rt, rid, "_resume", VBool(state == "suspendedYield"))
  ch27_attach_to(rt, obj_id_of(p), VObj(rid))
}

///|
/// 27.6.3.6 / 27.6.3.7 AsyncGeneratorReturnOnFulfilled/OnRejected: settle
/// the request capability with the AWAITED value. A suspendedYield generator
/// is resumed with a return completion so its finally blocks still run.
fn agen_run_return_reaction(
  rt : RT,
  rid : Int32,
  mode : String,
  argv : Value,
) -> Result[Value, Flow] {
  let gid = match get_prop(rt, rid, "_gid") {
    VNum(d) => d.to_int()
    _ => -1
  }
  let pid = obj_id_of(get_prop(rt, rid, "_cap"))
  if gid < 0 || pid < 0 {
    return Ok(VUndefined)
  }
  let resume = match get_prop(rt, rid, "_resume") {
    VBool(b) => b
    _ => false
  }
  if mode == "rejected" {
    set_prop(rt, gid, "_state", VStr("completed"))
    ch27_settle(rt, pid, "rejected", argv)
    return Ok(VUndefined)
  }
  if resume == false {
    // suspendedStart / completed: the body is never resumed.
    set_prop(rt, gid, "_state", VStr("completed"))
    ch27_settle(rt, pid, "fulfilled", iter_result(rt, argv, true))
    return Ok(VUndefined)
  }
  let resume_res = match gen_next(rt, gid, "return", argv) {
    Ok(v) => v
    Err(FThrow(e)) => {
      ch27_settle(rt, pid, "rejected", e)
      return Ok(VUndefined)
    }
    Err(f) => return Err(f)
  }
  // 27.7.5.1 / af_resume: an explicit `return expr` (or a yield*
  // delegation throwing through its IteratorValue) inside the resumed body
  // suspends at Await, so gen_resume handed back a placeholder, NOT the
  // IteratorResult. The CEK continuation settles `_result` when it
  // completes — same channel as agen_return_completion's abrupt resume.
  if get_prop(rt, gid, "_state") is VStr("suspendedAwait") {
    set_prop(rt, gid, "_result", VObj(pid))
    set_prop(rt, gid, "_agen_await", VBool(true))
    return Ok(VUndefined)
  }
  // 27.6.3.5 step 8 Awaited the REQUEST argument. Only skip the second
  // Await when the CEK handed back that SAME value; a yield* delegation
  // returns a fresh IteratorResult whose value must still be Awaited
  // (iterator-result-unwrap-promise / yield-star-return-then-getter-ticks).
  let already = match resume_res {
    VObj(id) => strict_eq(get_prop(rt, id, "value"), argv)
    _ => false
  }
  match agen_yield_await(rt, gid, resume_res, pid, already, false) {
    Ok(Some(v)) => ch27_settle(rt, pid, "fulfilled", v)
    Ok(None) => ()
    Err(FThrow(e)) => ch27_settle(rt, pid, "rejected", e)
    Err(f) => return Err(f)
  }
  Ok(VUndefined)
}

///|
/// The job body: resume the CEK machine exactly once, then settle the
/// capability with the IteratorResult (or reject with the abrupt value).
/// AsyncGeneratorResolve/Reject are modelled by ch27_settle because the
/// IteratorResult is a plain object and cannot be a thenable.
fn agen_run_job(rt : RT, jid : Int32) -> Result[Value, Flow] {
  let gid = match get_prop(rt, jid, "_gid") {
    VNum(d) => d.to_int()
    _ => -1
  }
  let action = match get_prop(rt, jid, "_action") {
    VStr(s) => s
    _ => "next"
  }
  let arg = get_prop(rt, jid, "_arg")
  let pid = obj_id_of(get_prop(rt, jid, "_result"))
  if gid < 0 || pid < 0 {
    return Ok(VUndefined)
  }
  // 27.6.1.3: AsyncGeneratorResolve has not run yet, so this request stays
  // in [[AsyncGeneratorQueue]] instead of resuming the body.
  if get_prop(rt, gid, "_agen_await") is VBool(true) {
    agen_defer_job(rt, gid, jid)
    return Ok(VUndefined)
  }
  if action == "return" {
    agen_return_completion(rt, gid, arg, pid)
    return Ok(VUndefined)
  }
  // 27.6.1.3: THIS request's capability is the CEK's settlement target.
  // af_resume (driven by the Await reaction registered in gen_resume's
  // CAwait branch) resolves gid._result with the eventual IteratorResult.
  set_prop(rt, gid, "_result", VObj(pid))
  let body = match gen_next(rt, gid, action, arg) {
    Ok(v) => v
    Err(FThrow(e)) => {
      ch27_settle(rt, pid, "rejected", e)
      return Ok(VUndefined)
    }
    Err(_) => return Ok(VUndefined)
  }
  // A body suspended at Await returns a placeholder, not an
  // IteratorResult. Later requests must stay in [[AsyncGeneratorQueue]];
  // af_resume clears this flag and releases them when it next settles.
  let st = get_prop(rt, gid, "_state")
  if st is VStr("suspendedAwait") {
    set_prop(rt, gid, "_agen_await", VBool(true))
    return Ok(VUndefined)
  }
  match agen_yield_await(rt, gid, body, pid, false, false) {
    Ok(Some(v)) => ch27_settle(rt, pid, "fulfilled", v)
    Ok(None) => ()
    Err(FThrow(e)) => ch27_settle(rt, pid, "rejected", e)
    Err(_) => ()
  }
  Ok(VUndefined)
}

///|
/// Dispatch for %AsyncGenerator.prototype%.next / return / throw /
/// @@asyncIterator. `@@iterator` is absent on async generators by design
/// (27.6.1.4); only @@asyncIterator returns the receiver.
fn call_async_generator(
  rt : RT,
  this_v : Value,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  let gid = match agen_validate(rt, this_v) {
    Ok(x) => x
    Err(_) => {
      // 27.6.1.3 AsyncGeneratorEnqueue step 3: a bad generator is
      // reported by REJECTING the fresh promise capability, not by a
      // synchronous TypeError. jillclimb promise_aggregate::settle
      // keeps the identical capability/abrupt split; agen_enqueue
      // already uses this exact channel for its first-step abrupt.
      let p = ch27_new_pending_promise(rt)
      ch27_settle(rt, obj_id_of(p), "rejected", error_obj(rt, "TypeError", ""))
      return Ok(p)
    }
  }
  if m == "@@asyncIterator" {
    return Ok(this_v)
  }
  let action = if m == "return" {
    "return"
  } else if m == "throw" {
    "throw"
  } else {
    "next"
  }
  Ok(agen_enqueue(rt, gid, action, arg(args, 0)))
}

///|
/// Install %AsyncGenerator.prototype% (27.6.1.4) and its intrinsic
/// constructor link. The prototype is an ordinary extensible object whose
/// @@asyncIterator is the self-returning method required by 27.6.1.4.
fn init_async_gen(rt : RT) -> Unit {
  // 27.6.1.4: %AsyncGenerator.prototype% inherits from
  // %AsyncIteratorPrototype%, which owns @@asyncIterator and
  // @@asyncDispose and itself inherits from %Object.prototype%.
  // Skipping that layer made
  // Object.getPrototypeOf(Object.getPrototypeOf(gen.prototype)) === null
  // (AsyncIteratorPrototype/*/prop-desc.js).
  let aip = new_obj(rt, "AsyncIteratorPrototype", proto_of(rt, "Object"))
  let ai_key = to_property_key(VSymbol("Symbol.asyncIterator"), rt)
  set_prop(
    rt,
    aip,
    ai_key,
    VNative("AsyncIteratorPrototype[Symbol.asyncIterator]"),
  )
  ch20_set_flags(rt, VObj(aip), ai_key, true, false, true)
  let ad_key = to_property_key(VSymbol("Symbol.asyncDispose"), rt)
  set_prop(
    rt,
    aip,
    ad_key,
    VNative("AsyncIteratorPrototype[Symbol.asyncDispose]"),
  )
  ch20_set_flags(rt, VObj(aip), ad_key, true, false, true)
  let ap = new_obj(rt, "AsyncGenerator.prototype", aip)
  set_proto(rt, "AsyncGenerator", ap)
  def(rt, ap, "next", "AsyncGenerator.prototype.next")
  def(rt, ap, "return", "AsyncGenerator.prototype.return")
  def(rt, ap, "throw", "AsyncGenerator.prototype.throw")
  let key = to_property_key(VSymbol("Symbol.asyncIterator"), rt)
  set_prop(rt, ap, key, VNative("AsyncGenerator.prototype.@@asyncIterator"))
  ch20_set_flags(rt, VObj(ap), key, true, false, true)
  // 27.6.1: %AsyncGenerator.prototype% owns @@toStringTag =
  // "AsyncGenerator" with { W:false, E:false, C:true }. Same shape as
  // %Promise.prototype%'s "Promise" tag in init_ch27.
  let ag_tag = to_property_key(VSymbol("Symbol.toStringTag"), rt)
  set_prop(rt, ap, ag_tag, VStr("AsyncGenerator"))
  ch20_set_flags(rt, VObj(ap), ag_tag, false, false, true)
  let gfp = proto_of(rt, "AsyncGeneratorFunction")
  if gfp >= 0 {
    set_prop(rt, ap, "constructor", VObj(gfp))
    ch20_set_flags(rt, VObj(ap), "constructor", true, false, true)
    set_prop(rt, gfp, "prototype", VObj(ap))
    ch20_set_flags(rt, VObj(gfp), "prototype", false, false, true)
    // 27.6.2: %AsyncGeneratorFunction.prototype%.constructor is the real
    // %AsyncGeneratorFunction% constructor (CreateDynamicFunction with
    // kind "asyncGenerator"). Without it, `async function*(){}.constructor`
    // resolves up to Object.prototype.constructor and the Function-style
    // body SyntaxError checks (import.meta / FormalParameters) are lost.
    let agf = make_native_func(
      rt, "AsyncGeneratorFunction", "AsyncGeneratorFunction", "AsyncGenerator",
    )
    // 27.6.2.2: %AsyncGeneratorFunction%.prototype is
    // %AsyncGeneratorFunction.prototype% (gfp), not %AsyncGenerator.prototype%.
    set_func_prop(rt, func_id_of(agf), "prototype", VObj(gfp))
    ch20_set_flags(rt, agf, "prototype", false, false, false)
    set_prop(rt, gfp, "constructor", agf)
    ch20_set_flags(rt, VObj(gfp), "constructor", false, false, true)
    // make_native_func(..., "AsyncGenerator") re-installed
    // ap.constructor as agf. Restore %AsyncGeneratorFunction.prototype%.
    set_prop(rt, ap, "constructor", VObj(gfp))
    ch20_set_flags(rt, VObj(ap), "constructor", false, false, true)
  }
}
