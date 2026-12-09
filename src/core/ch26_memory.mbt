///|
/// ECMA-262 17th edition (ES2026) clause 26: Managing Memory.
///
/// WeakRef (26.1) and FinalizationRegistry (26.2). The arena holds strong
/// references only, so "weakness" cannot be modelled faithfully; the spec
/// semantics are honoured except for target collection: deref() keeps
/// returning the target, and cleanup callbacks are never auto-invoked (no GC).
/// Registration bookkeeping (register / unregister / heldValue / token) is
/// implemented exactly, which is what callers can observe deterministically.
fn ch26_callable(v : Value) -> Bool {
  match v {
    VFunc(_) => true
    VNative(_) => true
    _ => false
  }
}

///|
fn ch26_is_object(v : Value) -> Bool {
  match v {
    VObj(_) => true
    VFunc(_) => true
    _ => false
  }
}

///|
fn ch26_this_id(
  rt : RT,
  v : Value,
  kind : String,
  mname : String,
) -> Result[Int32, Flow] {
  match v {
    VObj(id) =>
      if id >= 0 && id < rt.objs.length() && rt.objs[id].kind == kind {
        Ok(id)
      } else {
        Err(
          FThrow(
            error_obj(
              rt,
              "TypeError",
              mname + " called on incompatible receiver",
            ),
          ),
        )
      }
    _ =>
      Err(
        FThrow(
          error_obj(rt, "TypeError", mname + " called on incompatible receiver"),
        ),
      )
  }
}

///|
/// Clause 26 entry: fully-qualified names ("WeakRef.prototype.deref", …).
fn call_ch26(
  rt : RT,
  this_v : Value,
  name : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if name == "WeakRef.prototype.deref" {
    let id = match
      ch26_this_id(rt, this_v, "WeakRef", "WeakRef.prototype.deref") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(get_prop(rt, id, "_target"))
  }
  if name == "FinalizationRegistry.prototype.register" {
    let id = match
      ch26_this_id(
        rt, this_v, "FinalizationRegistry", "FinalizationRegistry.prototype.register",
      ) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return ch26_register(rt, id, args)
  }
  if name == "FinalizationRegistry.prototype.unregister" {
    let id = match
      ch26_this_id(
        rt, this_v, "FinalizationRegistry", "FinalizationRegistry.prototype.unregister",
      ) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return ch26_unregister(rt, id, args)
  }
  not_impl(rt, name)
}

///|
/// 26.2.3.1 FinalizationRegistry.prototype.register(target, heldValue[, token]).
fn ch26_register(
  rt : RT,
  id : Int32,
  args : Array[Value],
) -> Result[Value, Flow] {
  let target = arg(args, 0)
  if ch26_is_object(target) == false {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "FinalizationRegistry.prototype.register target must be an object",
        ),
      ),
    )
  }
  let held = arg(args, 1)
  let token = arg(args, 2)
  let has_token = match token {
    VUndefined => false
    _ => true
  }
  if has_token && ch26_is_object(token) == false {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "FinalizationRegistry unregister token must be an object",
        ),
      ),
    )
  }
  let records = get_prop(rt, id, "_records")
  let rid = obj_id_of(records)
  // 26.2.3.1 step 7: refuse a token that is already in use.
  if has_token && rid >= 0 {
    let elems = rt.objs[rid].elems
    let mut i = 0
    while i < elems.length() {
      let rec_id = obj_id_of(elems[i])
      if rec_id >= 0 {
        let t = get_prop(rt, rec_id, "_token")
        if spec_is_strictly_equal(t, token) {
          return Err(
            FThrow(
              error_obj(
                rt, "TypeError", "cannot register with the same unregister token",
              ),
            ),
          )
        }
      }
      i = i + 1
    }
  }
  let rec = new_obj(rt, "FinalizationRecord", -1)
  set_prop(rt, rec, "_target", target)
  set_prop(rt, rec, "_held", held)
  set_prop(rt, rec, "_token", token)
  if rid >= 0 {
    rt.objs[rid].elems.push(VObj(rec))
  }
  Ok(VUndefined)
}

///|
/// 26.2.3.2 FinalizationRegistry.prototype.unregister(token) -> Boolean.
fn ch26_unregister(
  rt : RT,
  id : Int32,
  args : Array[Value],
) -> Result[Value, Flow] {
  let token = arg(args, 0)
  if ch26_is_object(token) == false {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "FinalizationRegistry unregister token must be an object",
        ),
      ),
    )
  }
  let records = get_prop(rt, id, "_records")
  let rid = obj_id_of(records)
  if rid < 0 {
    return Ok(VBool(false))
  }
  let elems = rt.objs[rid].elems
  let mut found = false
  let mut i = 0
  while i < elems.length() {
    let rec_id = obj_id_of(elems[i])
    if rec_id >= 0 &&
      spec_is_strictly_equal(get_prop(rt, rec_id, "_token"), token) {
      found = true
      let mut j = i
      while j < elems.length() - 1 {
        elems[j] = elems[j + 1]
        j = j + 1
      }
      let _ = elems.pop()
    } else {
      i = i + 1
    }
  }
  Ok(VBool(found))
}

///|
/// `new WeakRef(...)` / `new FinalizationRegistry(...)`.
fn new_ch26(rt : RT, name : String, args : Array[Value]) -> Result[Value, Flow] {
  if name == "WeakRef" {
    let target = arg(args, 0)
    if ch26_is_object(target) == false {
      return Err(
        FThrow(error_obj(rt, "TypeError", "WeakRef target must be an object")),
      )
    }
    let id = new_obj(rt, "WeakRef", proto_of(rt, "WeakRef"))
    set_prop(rt, id, "_target", target)
    return Ok(VObj(id))
  }
  if name == "FinalizationRegistry" {
    let cleanup = arg(args, 0)
    if ch26_callable(cleanup) == false {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "FinalizationRegistry cleanup must be a function",
          ),
        ),
      )
    }
    let id = new_obj(
      rt,
      "FinalizationRegistry",
      proto_of(rt, "FinalizationRegistry"),
    )
    set_prop(rt, id, "_cleanup", cleanup)
    set_prop(rt, id, "_records", make_array(rt, []))
    return Ok(VObj(id))
  }
  not_impl(rt, name)
}

///|
/// 26.1 / 26.2 prototype and constructor registration.
fn init_ch26(rt : RT) -> Unit {
  let wrp = proto_of(rt, "WeakRef")
  def(rt, wrp, "deref", "WeakRef.prototype.deref")
  set_global(
    rt,
    "WeakRef",
    make_native_func(rt, "WeakRef", "WeakRef", "WeakRef"),
  )
  let frp = proto_of(rt, "FinalizationRegistry")
  def(rt, frp, "register", "FinalizationRegistry.prototype.register")
  def(rt, frp, "unregister", "FinalizationRegistry.prototype.unregister")
  set_global(
    rt,
    "FinalizationRegistry",
    make_native_func(
      rt, "FinalizationRegistry", "FinalizationRegistry", "FinalizationRegistry",
    ),
  )
}
