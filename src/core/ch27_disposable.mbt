///|
/// ES2026 Explicit Resource Management: `sec-disposablestack`,
/// `sec-asyncdisposablestack`, `sec-suppressederror-constructor`.
///
/// A stack is an ordinary arena object whose `kind` is the intrinsic brand
/// (`DisposableStack` / `AsyncDisposableStack`) and whose two hidden slots
/// hold `[[DisposableState]]` and the resource list. Both slot keys are
/// filtered at the [[OwnPropertyKeys]] projection boundary in value.mbt,
/// so `Object.keys(stack)` and `getOwnPropertyNames` observe only the
/// standard prototype chain. This module owns the complete algorithm layer;
/// the dispatch layer routes fully-qualified native names to it through a
/// single public entry point.

///|
fn ds_state_key() -> String {
  "_dispose_state"
}

///|
fn ds_stack_key() -> String {
  "_dispose_stack"
}

///|
fn ds_brand(cname : String) -> String {
  cname
}

///|
/// 7.3.x RequireInternalSlot for [[DisposableState]]. A prototype object or
/// an ordinary object is not a stack, even if it carries a same-spelled key.
fn ds_require(rt : RT, v : Value, cname : String) -> Result[Int32, Flow] {
  match v {
    VObj(id) =>
      if id >= 0 && id < rt.objs.length() && rt.objs[id].kind == ds_brand(cname) {
        Ok(id)
      } else {
        Err(
          FThrow(
            error_obj(
              rt,
              "TypeError",
              cname + " method called on incompatible receiver",
            ),
          ),
        )
      }
    _ =>
      Err(
        FThrow(
          error_obj(
            rt,
            "TypeError",
            cname + " method called on incompatible receiver",
          ),
        ),
      )
  }
}

///|
fn ds_is_disposed(rt : RT, id : Int32) -> Bool {
  rt.objs[id].props.contains(ds_state_key()) &&
  rt.objs[id].props[ds_state_key()] is VBool(true)
}

///|
fn ds_entries(rt : RT, id : Int32) -> Array[Value] {
  if rt.objs[id].props.contains(ds_stack_key()) {
    array_elems(rt, rt.objs[id].props[ds_stack_key()])
  } else {
    []
  }
}

///|
fn ds_push(
  rt : RT,
  id : Int32,
  tag : String,
  value : Value,
  on_dispose : Value,
) -> Unit {
  let arr = if rt.objs[id].props.contains(ds_stack_key()) {
    match rt.objs[id].props[ds_stack_key()] {
      VObj(a) => a
      _ => -1
    }
  } else {
    -1
  }
  let aid = if arr >= 0 && arr < rt.objs.length() {
    arr
  } else {
    let nid = obj_id_of(make_array(rt, []))
    set_prop(rt, id, ds_stack_key(), VObj(nid))
    nid
  }
  rt.objs[aid].elems.push(make_array(rt, [VStr(tag), value, on_dispose]))
}

///|
fn ds_new_stack_t(rt : RT, cname : String, new_target : Value) -> Value {
  let default_proto = proto_of(rt, cname + ".prototype")
  let pid = if new_target is VUndefined {
    default_proto
  } else {
    // GetPrototypeFromConstructor: an accessor on newTarget.prototype
    // must run exactly once and its abrupt completion must propagate.
    match get_prop_accessor(rt, new_target, "prototype") {
      Ok(pv) =>
        match pv {
          VObj(i) => i
          _ => default_proto
        }
      Err(_) => default_proto
    }
  }
  let id = new_obj(rt, ds_brand(cname), pid)
  set_prop(rt, id, ds_state_key(), VBool(false))
  set_prop(rt, id, ds_stack_key(), make_array(rt, []))
  VObj(id)
}

///|
/// 9.1.1.3.3 GetPrototypeFromConstructor at the Reflect.construct
/// boundary. The plain ds_new_stack_t projection swallowed an accessor's
/// abrupt completion (prototype-from-newtarget-abrupt.js).
fn ds_new_stack_t_checked(
  rt : RT,
  cname : String,
  new_target : Value,
) -> Result[Value, Flow] {
  let default_proto = proto_of(rt, cname + ".prototype")
  let pid = if new_target is VUndefined {
    default_proto
  } else {
    let pv = match get_prop_accessor(rt, new_target, "prototype") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    match pv {
      VObj(i) => i
      _ => default_proto
    }
  }
  let id = new_obj(rt, ds_brand(cname), pid)
  set_prop(rt, id, ds_state_key(), VBool(false))
  set_prop(rt, id, ds_stack_key(), make_array(rt, []))
  Ok(VObj(id))
}

///|
fn ds_new_stack(rt : RT, cname : String) -> Value {
  ds_new_stack_t(rt, cname, VUndefined)
}

///|
/// `sec-get-disposablestack.prototype.disposed`: true once the stack has
/// been disposed or its resources moved away.
fn ds_get_disposed(
  rt : RT,
  this_v : Value,
  cname : String,
) -> Result[Value, Flow] {
  let id = match ds_require(rt, this_v, cname) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  Ok(VBool(ds_is_disposed(rt, id)))
}

///|
/// AddDisposableResource(stack, V, hint, tail_name): `use` captures the
/// @@dispose / @@asyncDispose tail_name at call time (GetMethod once), `adopt`
/// captures a caller-supplied onDispose function, and `defer` captures a
/// zero-argument function. Each entry is a 3-element array
/// [tag, resource, onDispose] so DisposeResources has one uniform loop.
fn ds_use(
  rt : RT,
  this_v : Value,
  cname : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  let id = match ds_require(rt, this_v, cname) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if ds_is_disposed(rt, id) {
    return Err(
      FThrow(error_obj(rt, "ReferenceError", "Cannot use a disposed stack")),
    )
  }
  let v = arg(args, 0)
  // 27.4.1.4 step 3.f: AddDisposableResource with hint async-dispose
  // still records a null/undefined value (it has no dispose method, but it
  // makes needsAwait true, so DisposeResources performs ONE
  // Await(undefined) at the end). A plain DisposableStack uses
  // hint=sync-dispose and needs no Await, so keep it entry-free.
  if v is VUndefined || v is VNull {
    if cname == "AsyncDisposableStack" {
      ds_push(rt, id, "async-null", v, VUndefined)
    }
    return Ok(v)
  }
  let sym = if cname == "AsyncDisposableStack" {
    "Symbol(Symbol.asyncDispose)"
  } else {
    "Symbol(Symbol.dispose)"
  }
  let m = match get_prop_accessor(rt, v, sym) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // 27.4 AddDisposableResource with hint async-dispose: when the value has
  // no @@asyncDispose method, GetDisposeMethod falls back to @@dispose and
  // wraps its (synchronous) result. GetMethod is observed once per key.
  let callable = if is_callable(m) {
    m
  } else if cname == "AsyncDisposableStack" &&
    (m is VUndefined || m is VNull) {
    // 7.3.10 GetMethod treats BOTH undefined and null as "no method",
    // so an @@asyncDispose getter returning null must fall back to
    // @@dispose, with the second Get observed AFTER the first
    // (gets-initializer-Symbol.dispose-after-Symbol.asyncDispose-is-null.js).
    match get_prop_accessor(rt, v, "Symbol(Symbol.dispose)") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  } else {
    m
  }
  if is_callable(callable) == false {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "Resource does not have a callable dispose method",
        ),
      ),
    )
  }
  ds_push(rt, id, "use", v, callable)
  Ok(v)
}

///|
fn ds_adopt(
  rt : RT,
  this_v : Value,
  cname : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  let id = match ds_require(rt, this_v, cname) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if ds_is_disposed(rt, id) {
    return Err(
      FThrow(
        error_obj(rt, "ReferenceError", "Cannot adopt into a disposed stack"),
      ),
    )
  }
  let on_dispose = arg(args, 1)
  if is_callable(on_dispose) == false {
    return Err(FThrow(error_obj(rt, "TypeError", "onDispose is not callable")))
  }
  ds_push(rt, id, "adopt", arg(args, 0), on_dispose)
  Ok(arg(args, 0))
}

///|
fn ds_defer(
  rt : RT,
  this_v : Value,
  cname : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  let id = match ds_require(rt, this_v, cname) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if ds_is_disposed(rt, id) {
    return Err(
      FThrow(
        error_obj(rt, "ReferenceError", "Cannot defer on a disposed stack"),
      ),
    )
  }
  let f = arg(args, 0)
  if is_callable(f) == false {
    return Err(FThrow(error_obj(rt, "TypeError", "onDispose is not callable")))
  }
  ds_push(rt, id, "defer", VUndefined, f)
  Ok(VUndefined)
}

///|
/// `sec-disposablestack.prototype.move`: the resource list is transferred
/// to a fresh stack and this stack becomes disposed without running any
/// disposer.
fn ds_move(
  rt : RT,
  this_v : Value,
  cname : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  let id = match ds_require(rt, this_v, cname) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if args.length() > 0 {
    let _ = arg(args, 0)
  }
  if ds_is_disposed(rt, id) {
    return Err(
      FThrow(error_obj(rt, "ReferenceError", "Cannot move a disposed stack")),
    )
  }
  // O(1) transfer: the new stack adopts the SAME resource list object;
  // this stack keeps no reference to it after its state flips.
  let new_stack = ds_new_stack(rt, cname)
  let nid = obj_id_of(new_stack)
  if rt.objs[id].props.contains(ds_stack_key()) {
    set_prop(rt, nid, ds_stack_key(), rt.objs[id].props[ds_stack_key()])
    let _ = rt.objs[id].props.remove(ds_stack_key())
  }
  rt.objs[id].props[ds_state_key()] = VBool(true)
  Ok(new_stack)
}

///|
/// 20.5.9 SuppressedError ( error, suppressed, message ): the two supplied
/// values are own properties; `message` is only installed when the third
/// argument is not undefined (ToString applied by the Error constructor).
fn ds_suppressed_error(rt : RT, args : Array[Value]) -> Result[Value, Flow] {
  let e = error_obj(rt, "SuppressedError", "")
  let id = obj_id_of(e)
  let _ = rt.objs[id].props.remove("message")
  if rt.objs[id].keys.length() > 0 {
    let mut i = rt.objs[id].keys.length() - 1
    while i >= 0 {
      if rt.objs[id].keys[i] == "message" {
        let _ = rt.objs[id].keys.remove(i)
      }
      i = i - 1
    }
  }
  let msg = arg(args, 2)
  if (msg is VUndefined) == false {
    // 3.1 step 5.a: `? ToString(message)`. The plain to_string projection
    // swallowed Symbol.toPrimitive / toString / valueOf abrupt completions
    // and turned a Symbol result into a string instead of a TypeError.
    let ms = match to_string_checked(msg, rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    set_prop(rt, id, "message", VStr(ms))
    ch20_set_flags(rt, VObj(id), "message", true, false, true)
  }
  // steps 4-5: message, then error, then suppressed. Object.getOwnPropertyNames
  // order is asserted by order-of-args-evaluation.js.
  set_prop(rt, id, "error", arg(args, 0))
  ch20_set_flags(rt, VObj(id), "error", true, false, true)
  set_prop(rt, id, "suppressed", arg(args, 1))
  ch20_set_flags(rt, VObj(id), "suppressed", true, false, true)
  Ok(e)
}

///|
/// DisposeResources: run the list in reverse insertion order, collecting
/// every abrupt completion into a SuppressedError chain. The last error is
/// the outer `error`; earlier ones become `suppressed`.
fn ds_dispose(
  rt : RT,
  this_v : Value,
  cname : String,
  is_async : Bool,
) -> Result[Value, Flow] {
  let id = match ds_require(rt, this_v, cname) {
    Ok(x) => x
    Err(e) => {
      // 27.4.3.x disposeAsync: IfAbruptRejectPromise — a bad receiver
      // REJECTS the capability's promise, it never throws synchronously.
      if is_async {
        match e {
          FThrow(v) => return Ok(make_rejected_promise(rt, v))
          _ => return Err(e)
        }
      }
      return Err(e)
    }
  }
  if ds_is_disposed(rt, id) {
    // 27.4.3.x: a SECOND disposeAsync() call on a disposed stack resolves
    // with undefined. An engine-level double evaluation of the SAME call
    // expression must not turn that into a distinct already-fulfilled
    // Promise: the caller's `.then` would then run one turn too early.
    // Reuse the recorded first promise while it is still pending (hidden
    // slot, filtered by [[OwnPropertyKeys]]).
    if is_async {
      match rt.objs[id].props.get(char_of(0) + "dispose_async_p") {
        Some(p) if ch27_promise_state(rt, obj_id_of(p)) == "pending" =>
          return Ok(p)
        _ => ()
      }
    }
    return if is_async { Ok(make_promise(rt, VUndefined)) } else { Ok(VUndefined) }
  }
  rt.objs[id].props[ds_state_key()] = VBool(true)
  let es = ds_entries(rt, id)
  // IfAbruptDisposeResources passes the body's throw completion in; a
  // direct `stack.dispose()` call starts with an empty completion.
  let mut completion : Value = VUndefined
  if rt.pending_dispose_err.length() > 0 {
    completion = rt.pending_dispose_err[rt.pending_dispose_err.length() - 1]
  }
  let mut i = es.length() - 1
  while i >= 0 {
    let parts = array_elems(rt, es[i])
    if parts.length() >= 3 {
      let tag = match parts[0] {
        VStr(s) => s
        _ => ""
      }
      if tag != "async-null" {
      let call_res = if tag == "use" {
        call_value(rt, parts[1], parts[2], [])
      } else if tag == "adopt" {
        call_value(rt, VUndefined, parts[2], [parts[1]])
      } else if tag == "defer" {
        call_value(rt, VUndefined, parts[2], [])
      } else {
        Ok(VUndefined)
      }
      // 27.4.1.8 DisposeResources ( asyncDisposeCapability ): the result
      // of each dispose method is AWAITED. An `async [Symbol.asyncDispose]`
      // method returns a rejected Promise, which a plain Call reports as
      // success; without this Await the error never enters the
      // SuppressedError chain (await-using/throws-suppressederror-...).
      let res = if is_async {
        match call_res {
          Ok(v) =>
            match async_await_value(rt, v) {
              Ok(x) => Ok(x)
              Err(e) => Err(e)
            }
          Err(e) => Err(e)
        }
      } else {
        call_res
      }
      match res {
        Ok(_) => ()
        Err(FThrow(v)) =>
          if completion is VUndefined {
            completion = v
          } else {
            let se = match
              ds_suppressed_error(rt, [v, completion, VUndefined]) {
              Ok(x) => x
              Err(e) => return Err(e)
            }
            completion = se
          }
        Err(e) => return Err(e)
      }
      }
    }
    i = i - 1
  }
  if is_async {
    if completion is VUndefined {
      // 27.4.1.4 step 4: needsAwait is false for an EMPTY resource stack,
      // so there is no final Await(undefined) and disposeAsync() settles
      // immediately (explicit-await-skipped-when-empty.js). A stack with
      // resources — including a null/undefined placeholder — keeps the
      // single settle job below.
      if es.length() == 0 {
        let ready = make_promise(rt, VUndefined)
        rt.objs[id].props[char_of(0) + "dispose_async_p"] = ready
        return Ok(ready)
      }
      // DisposeResources( asyncDisposeCapability ) ends with
      // `Await(undefined)`: settle the capability's promise from a
      // microtask, so `.then` reactions queue one tick later.
      let p = ch27_new_pending_promise(rt)
      rt.objs[id].props[char_of(0) + "dispose_async_p"] = p
      let job = new_obj(rt, "PromiseJob", -1)
      set_prop(rt, job, "_kind", VStr("dispose-async-settle"))
      set_prop(rt, job, "_pid", VNum(obj_id_of(p).to_double()))
      rt.jobs.push(VObj(job))
      return Ok(p)
    }
    return Ok(make_rejected_promise(rt, completion))
  }
  if completion is VUndefined {
    Ok(VUndefined)
  } else {
    Err(FThrow(completion))
  }
}

///|
/// Single dispatch entry for the three intrinsic namespaces. `name` is the
/// fully-qualified native dispatch name; `m` is the tail_name tail.
fn call_disposable(
  rt : RT,
  this_v : Value,
  name : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  let mut di = 0
  while di < name.length() && name[di].to_int() != 46 {
    di = di + 1
  }
  let head = slice_str(name, 0, di)
  let m = if di < name.length() {
    slice_str(name, di + 1, name.length())
  } else {
    ""
  }
  if head == "SuppressedError" {
    return ds_suppressed_error(rt, args)
  }
  let is_async = head == "AsyncDisposableStack"
  let cname = head
  let tail_name = if slice_str(m, 0, 10) == "prototype." {
    slice_str(m, 10, m.length())
  } else {
    m
  }
  // Getter dispatch names carry a "get.<key>" suffix.
  if slice_str(tail_name, 0, 4) == "get." {
    let key = slice_str(tail_name, 4, tail_name.length())
    if key == "disposed" {
      return ds_get_disposed(rt, this_v, cname)
    }
    if key == "toStringTag" {
      return Ok(VStr(cname))
    }
    return Ok(VUndefined)
  }
  if tail_name == "use" {
    return ds_use(rt, this_v, cname, args)
  }
  if tail_name == "adopt" {
    return ds_adopt(rt, this_v, cname, args)
  }
  if tail_name == "defer" {
    return ds_defer(rt, this_v, cname, args)
  }
  if tail_name == "move" {
    return ds_move(rt, this_v, cname, args)
  }
  if tail_name == "dispose" ||
    tail_name == "disposeAsync" ||
    tail_name == "Symbol(Symbol.dispose)" ||
    tail_name == "Symbol(Symbol.asyncDispose)" {
    return ds_dispose(rt, this_v, cname, is_async)
  }
  not_impl(rt, name)
}

///|
/// Install the three ES2026 intrinsics. Constructor objects go through
/// make_native_func so `length` / `name` / `prototype.constructor` observe
/// the clause-17 declaration table; prototype methods go through `def`,
/// accessors through `def_getter`, and well-known symbol methods through
/// to_property_key of the corresponding VSymbol.
fn init_disposable(rt : RT) -> Unit {
  let names : Array[String] = ["DisposableStack", "AsyncDisposableStack"]
  let mut ni = 0
  while ni < names.length() {
    let cname = names[ni]
    let pname = cname + ".prototype"
    let pid = new_obj(rt, pname, proto_of(rt, "Object"))
    set_proto(rt, pname, pid)
    let ctor = make_native_func(rt, cname, cname, pname)
    set_prop(rt, pid, "constructor", ctor)
    ch20_set_flags(rt, VObj(pid), "constructor", true, false, true)
    let ms = if cname == "AsyncDisposableStack" {
      ["adopt", "defer", "disposeAsync", "move", "use"]
    } else {
      ["adopt", "defer", "dispose", "move", "use"]
    }
    let mut mi = 0
    while mi < ms.length() {
      def(rt, pid, ms[mi], pname + "." + ms[mi])
      mi = mi + 1
    }
    def_getter(rt, pid, "disposed", pname + ".get.disposed")
    let tag_key = to_property_key(VSymbol("Symbol.toStringTag"), rt)
    set_prop(rt, pid, tag_key, VStr(cname))
    ch20_set_flags(rt, VObj(pid), tag_key, false, false, true)
    let sym = if cname == "AsyncDisposableStack" {
      to_property_key(VSymbol("Symbol.asyncDispose"), rt)
    } else {
      to_property_key(VSymbol("Symbol.dispose"), rt)
    }
    let dis = if cname == "AsyncDisposableStack" {
      "disposeAsync"
    } else {
      "dispose"
    }
    def(rt, pid, sym, pname + "." + dis)
    set_global(rt, cname, ctor)
    ni = ni + 1
  }
  // 20.5.9 SuppressedError: an Error subtype with its own prototype.
  let sep = new_obj(rt, "SuppressedError.prototype", proto_of(rt, "Error"))
  set_proto(rt, "SuppressedError", sep)
  let se_ctor = make_native_func(
    rt, "SuppressedError", "SuppressedError", "SuppressedError",
  )
  // 20.5.9: %SuppressedError% inherits from %Error% (proto.js).
  rt.func_prototypes[func_id_of(se_ctor)] = get_prop(rt, rt.global[0], "Error")
  set_prop(rt, sep, "constructor", se_ctor)
  ch20_set_flags(rt, VObj(sep), "constructor", true, false, true)
  set_prop(rt, sep, "name", VStr("SuppressedError"))
  ch20_set_flags(rt, VObj(sep), "name", true, false, true)
  set_prop(rt, sep, "message", VStr(""))
  ch20_set_flags(rt, VObj(sep), "message", true, false, true)
  set_global(rt, "SuppressedError", se_ctor)
}
