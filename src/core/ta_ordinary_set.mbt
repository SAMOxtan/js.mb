///|
/// 10.1.9 / 10.4.5.5: full [[Set]] projection used only when an
/// Integer-Indexed exotic object is the target or appears in the chain.
/// Kept separate from the hot `set_prop_accessor` approximation so the
/// ordinary-object path keeps its fast array-index shortcut.
fn ta_desc_is_accessor(rt : RT, d : Value) -> Bool {
  spec_has_own_prop(rt, d, "get") || spec_has_own_prop(rt, d, "set")
}

///|
/// [[DefineOwnProperty]] on the Receiver of OrdinarySet. `creating` is
/// true for CreateDataProperty (step 3.d.i), false for the partial
/// { [[Value]]: V } descriptor (step 3.d.ii).
fn ta_receiver_define(
  rt : RT,
  receiver : Value,
  key : String,
  desc : Value,
  creating : Bool,
) -> Result[Bool, Flow] {
  // 10.4.2.1: Reflect.set(array,"length",v) reaches the receiver's
  // [[DefineOwnProperty]] here; its Boolean soft-failure must not be
  // converted into a TypeError by ch20_define_prop.
  match ch20_array_define_entry(rt, receiver, key, desc) {
    Ok(Some(v)) => return Ok(v is VBool(true))
    Ok(None) => ()
    Err(e) => return Err(e)
  }
  let oid = obj_id_of(receiver)
  // 10.5.6: when Receiver is a Proxy, its [[DefineOwnProperty]] internal
  // method runs BEFORE any [[IsExtensible]] short-circuit (which belongs
  // to OrdinarySet's ordinary-object path only). spec_is_extensible's
  // Bool channel swallows an abrupt isExtensible trap and reports false,
  // which turned `Set(proxy, hugeIndex, v)` into a TypeError instead of
  // the expected defineProperty trap
  // (reverse/length-exceeding-integer-limit-with-proxy.js).
  if oid >= 0 && oid < rt.objs.length() && rt.objs[oid].kind == "Proxy" {
    let ps : Array[Value] = [receiver, proxy_key_value(key), desc]
    match proxy_reflect_dispatch(rt, "defineProperty", receiver, key, ps) {
      Ok(Some(VBool(b))) => return Ok(b)
      Ok(Some(_)) => return Ok(true)
      Ok(None) => {
        let leaf = proxy_chain_leaf(rt, oid)
        match ch20_define_prop(rt, leaf, key, desc, false) {
          Ok(_) => return Ok(true)
          Err(e) => return Err(e)
        }
      }
      Err(e) => return Err(e)
    }
  }
  // 7.3.5 CreateDataPropertyOrThrow on a non-extensible receiver returns
  // false here (OrdinarySet maps it to false), it does not throw.
  if creating && spec_is_extensible(rt, receiver) == false {
    return Ok(false)
  }
  // 10.4.5.3: an out-of-range canonical index must report false, not the
  // DefinePropertyOrThrow TypeError that ch20_define_prop surfaces.
  if ta_is_instance(rt, oid) {
    let (canon, idx) = ta_canonical_index(key)
    if canon && ta_valid_index(rt, oid, idx) == false {
      return Ok(false)
    }
  }
  match ch20_define_prop(rt, receiver, key, desc, false) {
    Ok(_) => Ok(true)
    Err(e) => Err(e)
  }
}

///|
/// 10.1.9.2 OrdinarySetWithOwnDescriptor with `ownDesc` resolved from O.
fn ta_ordinary_set(
  rt : RT,
  o : Value,
  key : String,
  v : Value,
  receiver : Value,
) -> Result[Bool, Flow] {
  // 10.1.9 step 1: `? O.[[GetOwnProperty]](P)` — a Proxy O must run
  // its getOwnPropertyDescriptor trap (ch20_get_own_desc_trap is the
  // checked wrapper around ch20_own_desc / proxy_desc_of).
  let mut own = match ch20_get_own_desc_trap(rt, o, key) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if own is VUndefined {
    let parent = spec_get_prototype_of(rt, o)
    if ch27_is_object(parent) {
      return ta_internal_set(rt, parent, key, v, receiver)
    }
    own = ch20_make_desc(rt, VUndefined, true, true, true)
  }
  if ta_desc_is_accessor(rt, own) {
    let setter = get_value_prop(rt, own, "set")
    if setter is VUndefined {
      return Ok(false)
    }
    let _ = match call_value(rt, receiver, setter, [v]) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(true)
  }
  if to_boolean(get_value_prop(rt, own, "writable"), rt) == false {
    return Ok(false)
  }
  // 10.1.9.2 step 3.c: Type(Receiver) is not Object => false.
  if ch27_is_object(receiver) == false {
    return Ok(false)
  }
  // 10.1.9.2 step 3.c: `? Receiver.[[GetOwnProperty]](P)`. When the
  // Receiver is itself a Proxy, this is the getOwnPropertyDescriptor
  // trap; a plain arena read made the trap unobservable
  // (trap-is-missing-receiver-multiple-calls*.js).
  let existing = match ch20_get_own_desc_trap(rt, receiver, key) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if existing is VUndefined {
    return ta_receiver_define(
      rt,
      receiver,
      key,
      ch20_make_desc(rt, v, true, true, true),
      true,
    )
  }
  if ta_desc_is_accessor(rt, existing) {
    return Ok(false)
  }
  if to_boolean(get_value_prop(rt, existing, "writable"), rt) == false {
    return Ok(false)
  }
  // Partial PropertyDescriptor { [[Value]]: V }.
  let did = new_obj(rt, "Object", proto_of(rt, "Object"))
  set_prop(rt, did, "value", v)
  ta_receiver_define(rt, receiver, key, VObj(did), false)
}

///|
/// 10.4.5.5 [[Set]] ( P, V, Receiver ) for an Integer-Indexed exotic O,
/// otherwise OrdinarySet. `receiver` is the ORIGINAL receiver of the
/// whole [[Set]] chain (PutValue's base), never the chain object.
fn ta_chain_has_instance(rt : RT, o : Value) -> Bool {
  let mut cur = obj_id_of(o)
  let mut hops = 0
  while cur >= 0 && cur < rt.objs.length() && hops < 64 {
    if ta_is_instance(rt, cur) {
      return true
    }
    cur = rt.objs[cur].proto[0]
    hops = hops + 1
  }
  false
}

///|
fn ta_internal_set(
  rt : RT,
  o : Value,
  key : String,
  v : Value,
  receiver : Value,
) -> Result[Bool, Flow] {
  let oid = obj_id_of(o)
  // 10.4.6.6 [[Set]]: a module namespace exotic object always returns
  // false; it never reaches OrdinarySet / [[DefineOwnProperty]].
  if oid >= 0 && oid < rt.objs.length() &&
    rt.objs[oid].ns_module.length() > 0 {
    return Ok(false)
  }
  // 10.5.9 [[Set]] ( P, V, Receiver ): a Proxy anywhere in the
  // prototype chain owns the "set" trap dispatch. ta_ordinary_set
  // recurses through ta_internal_set, so this is the single place to
  // route it (previously only the Reflect.set top-level boundary did).
  if oid >= 0 && oid < rt.objs.length() && rt.objs[oid].kind == "Proxy" {
    let ps : Array[Value] = [o, VUndefined, v, receiver]
    match proxy_reflect_dispatch(rt, "set", o, key, ps) {
      Ok(Some(VBool(b))) => return Ok(b)
      Ok(Some(_)) => return Ok(true)
      Ok(None) =>
        // step 7: trap absent -> target.[[Set]](P, V, Receiver).
        // The dispatcher replaced ps[0] with proxy_chain_leaf.
        return ta_internal_set(rt, ps[0], key, v, receiver)
      Err(e) => return Err(e)
    }
  }
  if ta_is_instance(rt, oid) {
    let (canon, idx) = ta_canonical_index(key)
    if canon {
      // 10.4.5.5 step 1.b.ii: IsImmutableBuffer(O.[[ViewedArrayBuffer]])
      // means a canonical numeric string key returns false BEFORE the
      // SameValue(O, Receiver) branch and before any ToNumber/ToBigInt.
      // immutable-buffer-key-is-canonical-*.js observes exactly this order.
      let bid = match get_prop(rt, oid, "_buf") {
        VNum(d) => d.to_int()
        _ => -1
      }
      if ab_is_immutable(rt, bid) {
        return Ok(false)
      }
      // step 2.b.i: SameValue(O, Receiver) -> TypedArraySetElement.
      if strict_eq(o, receiver) {
        let (handled, ok) = match ta_exotic_set(rt, oid, key, v) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        if handled {
          return Ok(ok)
        }
      }
      // step 2.b.ii: invalid index with an altered receiver is a
      // successful no-op (value is NOT coerced).
      if ta_valid_index(rt, oid, idx) == false {
        return Ok(true)
      }
    }
  }
  // step 3: OrdinarySet(O, P, V, Receiver).
  ta_ordinary_set(rt, o, key, v, receiver)
}
