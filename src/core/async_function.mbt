///|
/// ECMA-262 27.7 Async Functions, CEK-driven.
///
/// An ordinary async function's body runs on the SAME reified CEK machine
/// used by generators (gen_machine.mbt). `GC::CAwait` stores the live
/// continuation stack on the frame object; 6.2.3.1 Await is then
/// PromiseResolve(%Promise%, value) plus a PromiseReaction that resumes
/// the machine with CValue / CThrow. The result promise is settled only
/// when the body completes, exactly like AsyncFunctionStart.
///
/// This file owns the async-function boundary only: ch27_control.mbt owns
/// PromiseResolve / reactions / jobs, gen_machine.mbt owns the resume step.

///|
/// 27.7.5.1 AsyncFunctionStart: FunctionDeclarationInstantiation has
/// ALREADY run in call_value (parameters are bound in `env`), so we create
/// a bare frame object and start the body at pc 0 synchronously. The
/// returned promise stays pending until the CEK completes.
fn af_start(
  rt : RT,
  fid : Int32,
  env : Int32,
  tv : Value,
  body : Array[Stmt],
) -> Result[Value, Flow] {
  let gid = new_obj(rt, "AsyncFunctionFrame", -1)
  set_prop(rt, gid, "_state", VStr("suspendedStart"))
  set_prop(rt, gid, "_fid", VNum(fid.to_double()))
  set_prop(rt, gid, "_active_env", VNum(env.to_double()))
  set_prop(rt, gid, "_this", tv)
  let cap = ch27_new_pending_promise(rt)
  set_prop(rt, gid, "_result", cap)
  set_prop(rt, gid, "_strict", VBool(rt.strict[0]))
  rt.gen_frames[gid] = []
  // 10.2.1.1 / eval_stmt_list_comp: FunctionDeclarations in the body are
  // instantiated BEFORE the first statement. The CEK's CNext does NOT do
  // this (gen_create does it on its own), so `async function f(){}` inside
  // an async body was invisible to earlier statements (`f is not defined`).
  hoist_func_decls(rt, env, body)
  af_resume(rt, gid, GC::CNext(body, 0, env, tv))
  Ok(cap)
}

///|
/// One resume turn. `initial` is CNext for the start, CValue(arg) for a
/// fulfilled Await, CThrow(reason) for a rejected one.
fn af_resume(rt : RT, gid : Int32, initial : GC) -> Unit {
  let saved = rt.async_cek[0]
  let saved_strict = rt.strict[0]
  let saved_eval_env = rt.eval_env[0]
  let aenv = gen_num_prop(rt, gid, "_active_env")
  rt.async_cek[0] = true
  rt.eval_env[0] = aenv
  match get_prop(rt, gid, "_strict") {
    VBool(b) => rt.strict[0] = b
    _ => ()
  }
  let r = gen_resume(rt, gid, initial)
  rt.async_cek[0] = saved
  rt.strict[0] = saved_strict
  rt.eval_env[0] = saved_eval_env
  let state = match get_prop(rt, gid, "_state") {
    VStr(s) => s
    _ => ""
  }
  if state == "suspendedAwait" {
    if gen_is_async_frame(rt, gid) {
      af_await_step(rt, gid, get_prop(rt, gid, "_await_value"))
    }
  } else if gen_is_async_frame(rt, gid) ||
    (gid >= 0 && gid < rt.objs.length() &&
      rt.objs[gid].kind == "AsyncGenerator") {
    let pid = obj_id_of(get_prop(rt, gid, "_result"))
    // 27.6.3.5: gen_resume's CReturn branch already produces the correct
    // final value for each brand — a bare value for AsyncFunctionFrame and
    // CreateIterResultObject(value, true) for an AsyncGenerator. af_resume
    // must NOT wrap it a second time (that made result.value an object).
    match r {
      Ok(v) => ch27_resolve(rt, pid, v)
      Err(FThrow(e)) => ch27_reject(rt, pid, e)
      Err(_) => ()
    }
    // 27.6.1.3: the first resume's Await is done — settle the queued
    // requests so agen_run_job can resume the CEK (one at a FIFO time).
    if get_prop(rt, gid, "_agen_await") is VBool(true) {
      set_prop(rt, gid, "_agen_await", VBool(false))
      agen_release_jobs(rt, gid)
    }
  }
}

///|
/// 6.2.3.1 Await(value):
///   promise = ? PromiseResolve(%Promise%, value);
///   perform a reaction whose job resumes the async function.
/// ch27_promise_resolve's `Get(x, "constructor")` is the observable
/// "constructor" lookup the ticks-with-*-constructor-lookup tests log.
fn af_await_step(rt : RT, gid : Int32, v : Value) -> Unit {
  let ctor = get_prop(rt, rt.global[0], "Promise")
  let p = match ch27_promise_resolve(rt, ctor, v) {
    Ok(x) => x
    Err(FThrow(e)) => {
      af_resume(rt, gid, GC::CThrow(e))
      return
    }
    Err(_) => return
  }
  let pid = obj_id_of(p)
  let rid = ch27_make_reaction(
    rt, "async-function", VUndefined, VUndefined, VUndefined,
  )
  set_prop(rt, rid, "_gid", VNum(gid.to_double()))
  ch27_attach_to(rt, pid, VObj(rid))
}

///|
/// 27.2.1.3.2 reaction handler: resume one CEK turn as a microtask.
fn af_run_reaction(
  rt : RT,
  rid : Int32,
  mode : String,
  argv : Value,
) -> Result[Value, Flow] {
  let gid = match get_prop(rt, rid, "_gid") {
    VNum(d) => d.to_int()
    _ => -1
  }
  if gid < 0 || gid >= rt.objs.length() {
    return Ok(VUndefined)
  }
  let ctrl = if mode == "fulfilled" { GC::CValue(argv) } else { GC::CThrow(argv) }
  af_resume(rt, gid, ctrl)
  Ok(VUndefined)
}
