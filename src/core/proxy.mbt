/// 10.5 Proxy Objects (ES2026). The engine stores a proxy as an ordinary
/// arena object with kind "Proxy" plus two hidden slots; internal methods
/// that the clause redirects to traps consult those slots at their
/// projection boundary instead of reading the arena directly.

///|
/// 10.5.1.1 ProxyCreate ( target, handler ).
fn proxy_create(rt : RT, args : Array[Value]) -> Result[Value, Flow] {
  let target = arg(args, 0)
  let handler = arg(args, 1)
  if ch27_is_object(target) == false || ch27_is_object(handler) == false {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "Cannot create proxy with a non-object as target or handler",
        ),
      ),
    )
  }
  let id = new_obj(rt, "Proxy", proto_of(rt, "Object"))
  set_prop(rt, id, "_proxy_target", target)
  set_prop(rt, id, "_proxy_handler", handler)
  // 10.5.15 ProxyCreate: IsCallable(target) is evaluated HERE and
  // installs [[Call]] on P. 10.5.16 revocation only nulls the two
  // slots, it does NOT remove that internal method, so a revoked
  // function proxy (and a new Proxy built on it) is still callable.
  // jillclimb/runtime/constructor_prototype/lib.rs keeps the target
  // identity in Selection even after a getter revokes it; this hidden
  // slot is the MoonBit equivalent of that retained verdict.
  set_prop(rt, id, "_proxy_callable", VBool(proxy_is_callable(rt, target)))
  Ok(VObj(id))
}

///|
/// IsCallable for a Proxy target AT CREATION TIME. A revoked Proxy has
/// [[ProxyTarget]] == null, so the recorded verdict is consulted before
/// recursing; that is exactly the information 10.5.16 must not erase.
fn proxy_is_callable(rt : RT, v : Value) -> Bool {
  match v {
    VFunc(_) | VNative(_) => true
    VObj(id) =>
      if id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "Proxy" {
        if rt.objs[id].props.contains("_proxy_callable") {
          ch20_hidden_get(rt, id, "_proxy_callable") is VBool(true)
        } else {
          proxy_is_callable(rt, proxy_target(rt, id))
        }
      } else {
        false
      }
    _ => false
  }
}

///|
/// 28.2.2.1.1 Proxy.revocable ( target, handler ): create the proxy plus
/// an explicit revocation function whose [[ProxyTarget]] / [[ProxyHandler]]
/// are both set to null when called (10.5.16 ProxyRevocationFunctions).
fn proxy_revocable(rt : RT, args : Array[Value]) -> Result[Value, Flow] {
  let p = match proxy_create(rt, args) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let rec = new_obj(rt, "ProxyRevocationRecord", -1)
  set_prop(rt, rec, "_proxy", p)
  set_prop(rt, rec, "_revoked", VBool(false))
  let revoke = make_func(
    rt,
    "",
    [],
    [],
    0,
    false,
    false,
    VObj(rec),
    "Proxy.revoke.fn",
  )
  let rid = func_id_of(revoke)
  set_func_prop(rt, rid, "length", VNum(0.0))
  set_func_prop(rt, rid, "name", VStr(""))
  let out = new_obj(rt, "Object", proto_of(rt, "Object"))
  set_prop(rt, out, "proxy", p)
  set_prop(rt, out, "revoke", revoke)
  Ok(VObj(out))
}

///|
/// 10.5.16 step 2-4: the record is bound as `this` of the native-backed
/// function; a second call is a no-op.
fn proxy_run_revoke(rt : RT, this_v : Value) -> Result[Value, Flow] {
  let rid = obj_id_of(this_v)
  if rid < 0 || rid >= rt.objs.length() {
    return Ok(VUndefined)
  }
  if get_prop(rt, rid, "_revoked") is VBool(true) {
    return Ok(VUndefined)
  }
  let pid = match get_prop(rt, rid, "_proxy") {
    VObj(x) => x
    _ => -1
  }
  if pid >= 0 && pid < rt.objs.length() && rt.objs[pid].kind == "Proxy" {
    let o = rt.objs[pid]
    o.props["_proxy_target"] = VNull
    o.props["_proxy_handler"] = VNull
  }
  set_prop(rt, rid, "_revoked", VBool(true))
  Ok(VUndefined)
}

///|
fn proxy_target(rt : RT, id : Int32) -> Value {
  if id < 0 || id >= rt.objs.length() || rt.objs[id].kind != "Proxy" {
    return VUndefined
  }
  rt.objs[id].props["_proxy_target"]
}

///|
fn proxy_handler(rt : RT, id : Int32) -> Value {
  if id < 0 || id >= rt.objs.length() || rt.objs[id].kind != "Proxy" {
    return VUndefined
  }
  rt.objs[id].props["_proxy_handler"]
}

///|
/// 10.5.5.1 GetMethod on the handler for `name`; None means the trap is
/// absent or not callable, in which case the internal method falls back to
/// the target's ordinary behaviour.
fn proxy_trap(rt : RT, id : Int32, name : String) -> Result[Value?, Flow] {
  let h = proxy_handler(rt, id)
  // 10.5.16 ProxyRevocationFunctions / 10.5.5.1: [[ProxyHandler]] is null
  // after revoke, so every internal method throws TypeError.
  if ch27_is_object(h) == false {
    return Err(
      FThrow(
        error_obj(
          rt,
          "TypeError",
          "Cannot perform '" + name + "' on a proxy that has been revoked",
        ),
      ),
    )
  }
  let t = match get_prop_accessor(rt, h, name) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  match t {
    VUndefined | VNull => Ok(None)
    _ =>
      if is_callable(t) {
        Ok(Some(t))
      } else {
        Err(
          FThrow(
            error_obj(
              rt,
              "TypeError",
              "Proxy handler '" + name + "' is not callable",
            ),
          ),
        )
      }
  }
}

///|
/// Restore the ECMAScript property-key VALUE from its arena String form
/// (symbols are encoded as `Symbol(<description>)`).
fn proxy_key_value(k : String) -> Value {
  if ch20_is_symbol_key(k) {
    ch20_symbol_of_key(k)
  } else {
    VStr(k)
  }
}

///|
/// 10.5.4.1 [[OwnPropertyKeys]] (). The trap result is a List of property
/// keys; engine arrays of Value are converted with ToPropertyKey. When the
/// trap is absent the target's ordinary keys are used.
fn proxy_own_keys(rt : RT, id : Int32) -> Array[String] {
  let owner : Array[Int32] = []
  match proxy_chain_trap(rt, id, "ownKeys", owner) {
    Ok(None) => own_keys(rt, obj_id_of(proxy_chain_leaf(rt, id)))
    Ok(Some(t)) =>
      match
        call_value(rt, proxy_handler(rt, owner[0]), t, [
          proxy_target(rt, owner[0]),
        ]) {
        Ok(v) => {
          let out : Array[String] = []
          let xs = array_elems(rt, v)
          let mut i = 0
          while i < xs.length() {
            out.push(to_property_key(xs[i], rt))
            i = i + 1
          }
          out
        }
        Err(_) => []
      }
    Err(_) => []
  }
}

///|
/// 10.5.4.4 [[GetOwnProperty]] ( P ) routed through the
/// getOwnPropertyDescriptor trap. Returns true when CopyDataProperties
/// should continue with Get() for this key. Non-proxy receivers delegate
/// to the ordinary path.
fn proxy_should_copy_key(rt : RT, id : Int32, k : String) -> Result[Bool, Flow] {
  if id < 0 || id >= rt.objs.length() || rt.objs[id].kind != "Proxy" {
    return Ok(true)
  }
  let owner : Array[Int32] = []
  match proxy_chain_trap(rt, id, "getOwnPropertyDescriptor", owner) {
    Ok(None) | Err(_) => Ok(true)
    Ok(Some(t)) => {
      let target = proxy_target(rt, owner[0])
      let desc = match
        call_value(rt, proxy_handler(rt, owner[0]), t, [
          target,
          proxy_key_value(k),
        ]) {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      // 7.3.17 CopyDataProperties: only enumerable own properties are
      // copied. A trap returning undefined yields no descriptor at all.
      if ch27_is_object(desc) == false {
        return Ok(false)
      }
      let en = get_value_prop(rt, desc, "enumerable")
      Ok(to_boolean(en, rt))
    }
  }
}

///|
/// 10.5.6.1 [[SetPrototypeOf]] ( V ). A `false` result is returned as
/// Ok(false); abrupt completions (non-callable trap, trap throw, invariant
/// violation) propagate as Err(FThrow) so each caller applies its own
/// clause-level mapping.
fn proxy_set_prototype_of(rt : RT, id : Int32, v : Value) -> Result[Bool, Flow] {
  let target = proxy_target(rt, id)
  let handler = proxy_handler(rt, id)
  // 10.5.5.1 GetMethod: an absent trap falls back to the target; a
  // present but non-callable trap is a TypeError.
  let t = match get_prop_accessor(rt, handler, "setPrototypeOf") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  match t {
    VUndefined | VNull => {
      // 10.5.6 step 5: target.[[SetPrototypeOf]](V). When target is
      // ITSELF a Proxy, enter its internal method (and any inner
      // setPrototypeOf trap) instead of flattening onto the arena slot.
      let tid = obj_id_of(target)
      if tid >= 0 && tid < rt.objs.length() && rt.objs[tid].kind == "Proxy" {
        return proxy_set_prototype_of(rt, tid, v)
      }
      return Ok(spec_set_prototype_of(rt, target, v))
    }
    _ =>
      if is_callable(t) == false {
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "Proxy setPrototypeOf trap is not callable",
            ),
          ),
        )
      }
  }
  let r = match call_value(rt, handler, t, [target, v]) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if to_boolean(r, rt) == false {
    return Ok(false)
  }
  // 10.5.2 step 10 / 12: ? IsExtensible(target) and
  // ? target.[[GetPrototypeOf]](). The Bool/Value projections swallow an
  // inner Proxy trap's abrupt completion
  // (return-abrupt-from-isextensible-target.js /
  //  return-abrupt-from-target-getprototypeof.js). proxy_reflect_dispatch
  // already runs the exact 10.5.3 / 10.5.1 trap + invariant checks with a
  // Result channel (signature is rt, m, target, key:String, args);
  // key is unused for these two methods, args[0] is overwritten on Ok(None).
  // Ok(None) (non-Proxy or no trap) keeps the old path.
  let extensible_target = match
    proxy_reflect_dispatch(rt, "isExtensible", target, "", [target]) {
    Ok(Some(VBool(bxxx))) => bxxx
    Ok(Some(_)) => true
    Ok(None) => spec_is_extensible(rt, target)
    Err(e) => return Err(e)
  }
  if extensible_target {
    return Ok(true)
  }
  let target_proto = match
    proxy_reflect_dispatch(rt, "getPrototypeOf", target, "", [target]) {
    Ok(Some(vxxx)) => vxxx
    Ok(None) => spec_get_prototype_of(rt, target)
    Err(e) => return Err(e)
  }
  if spec_same_value(v, target_proto) == false {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "Proxy setPrototypeOf: non-extensible target prototype mismatch",
        ),
      ),
    )
  }
  Ok(true)
}
