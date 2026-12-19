/// 10.5 Proxy internal methods at the Object.* boundary.
///
/// `call_object_method` already returns Result[Value, Flow], so revoked /
/// non-callable trap / abrupt / invariant TypeErrors propagate without
/// changing any signature in spec_ops.mbt or ch20_fundamental.mbt's hot
/// projections (ch20_own_desc / ch20_own_keys / spec_is_extensible).
/// A missing trap returns None and the ordinary algorithm is used.

///|
fn proxy_object_dispatch(
  rt : RT,
  m : String,
  this_v : Value,
  args : Array[Value],
) -> Result[Value?, Flow] {
  let target = match m {
    "hasOwnProperty" | "propertyIsEnumerable" => this_v
    _ => arg(args, 0)
  }
  let id = obj_id_of(target)
  if id < 0 || id >= rt.objs.length() || rt.objs[id].kind != "Proxy" {
    return Ok(None)
  }
  let mut trap = m
  let mut extra : Array[Value] = []
  if m == "defineProperty" {
    extra = [proxy_key_value(to_property_key(arg(args, 1), rt)), arg(args, 2)]
  } else if m == "getOwnPropertyDescriptor" ||
    m == "hasOwnProperty" ||
    m == "propertyIsEnumerable" {
    trap = "getOwnPropertyDescriptor"
    let k = if m == "getOwnPropertyDescriptor" {
      arg(args, 1)
    } else {
      arg(args, 0)
    }
    extra = [proxy_key_value(to_property_key(k, rt))]
  } else if m == "getPrototypeOf" {
    trap = "getPrototypeOf"
  } else if m == "isExtensible" {
    trap = "isExtensible"
  } else if m == "preventExtensions" {
    trap = "preventExtensions"
  } else {
    return Ok(None)
  }
  let owner : Array[Int32] = []
  let t = match proxy_chain_trap(rt, id, trap, owner) {
    Ok(None) => {
      // 全链无 trap：普通算法落到最内层 target（call_object_method 用
      // arg(args, 0)，就地替换保持分发边界签名不变）。
      if m != "hasOwnProperty" && m != "propertyIsEnumerable" {
        args[0] = proxy_chain_leaf(rt, id)
      }
      return Ok(None)
    }
    Ok(Some(x)) => x
    Err(e) => return Err(e)
  }
  let oid = owner[0]
  let ps : Array[Value] = [proxy_target(rt, oid)]
  let mut j = 0
  while j < extra.length() {
    ps.push(extra[j])
    j = j + 1
  }
  let r = match call_value(rt, proxy_handler(rt, oid), t, ps) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let tgt = proxy_chain_leaf(rt, id)
  if m == "getOwnPropertyDescriptor" ||
    m == "hasOwnProperty" ||
    m == "propertyIsEnumerable" {
    // 10.5.5 [[GetOwnProperty]]: the trap result must be an Object or
    // undefined. FromPropertyDescriptor then yields the descriptor object.
    if ch27_is_object(r) == false && (r is VUndefined) == false {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "proxy getOwnPropertyDescriptor trap returned an invalid descriptor",
          ),
        ),
      )
    }
    if m == "getOwnPropertyDescriptor" {
      return Ok(Some(r))
    }
    let present = ch27_is_object(r)
    if m == "hasOwnProperty" {
      return Ok(Some(VBool(present)))
    }
    let en = if present {
      to_boolean(get_value_prop(rt, r, "enumerable"), rt)
    } else {
      false
    }
    return Ok(Some(VBool(en)))
  }
  if m == "getPrototypeOf" {
    // 10.5.1: result must be Object or null; a non-extensible target
    // requires SameValue with the target's own prototype.
    match r {
      VObj(_) | VFunc(_) | VNative(_) | VNull => ()
      _ =>
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "proxy getPrototypeOf trap returned a non-object",
            ),
          ),
        )
    }
    if spec_is_extensible(rt, tgt) == false &&
      spec_same_value(r, spec_get_prototype_of(rt, tgt)) == false {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "proxy getPrototypeOf trap result differs from non-extensible target",
          ),
        ),
      )
    }
    return Ok(Some(r))
  }
  let b = to_boolean(r, rt)
  if m == "isExtensible" {
    // 10.5.3: the trap result must agree with the target.
    if b != spec_is_extensible(rt, tgt) {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "proxy isExtensible trap result differs from target",
          ),
        ),
      )
    }
    return Ok(Some(VBool(b)))
  }
  if m == "preventExtensions" {
    // 10.5.4: true requires the target to be non-extensible afterwards.
    if b && spec_is_extensible(rt, tgt) {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "proxy preventExtensions trap returned true on extensible target",
          ),
        ),
      )
    }
    return Ok(Some(target))
  }
  // 10.5.6 / 20.1.2.4: a false [[DefineOwnProperty]] result is a TypeError.
  if b == false {
    return Err(
      FThrow(
        error_obj(rt, "TypeError", "proxy defineProperty trap returned false"),
      ),
    )
  }
  Ok(Some(target))
}

///|
/// 10.5.7 [[HasProperty]] ( P ) for a Proxy, at the `in` operator's
/// Result-valued call site. Non-proxy values use the ordinary chain walk.
fn proxy_has(rt : RT, v : Value, key : String) -> Result[Bool, Flow] {
  let id = obj_id_of(v)
  if id < 0 || id >= rt.objs.length() || rt.objs[id].kind != "Proxy" {
    return Ok(has_prop(rt, id, key))
  }
  let owner : Array[Int32] = []
  let t = match proxy_chain_trap(rt, id, "has", owner) {
    Ok(None) =>
      return Ok(has_prop(rt, obj_id_of(proxy_chain_leaf(rt, id)), key))
    Ok(Some(x)) => x
    Err(e) => return Err(e)
  }
  let oid = owner[0]
  let r = match
    call_value(rt, proxy_handler(rt, oid), t, [
      proxy_target(rt, oid),
      proxy_key_value(key),
    ]) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let b = to_boolean(r, rt)
  if b == false {
    let tgt = proxy_target(rt, oid)
    let desc = ch20_own_desc(rt, tgt, key)
    if (desc is VUndefined) == false {
      let configurable = to_boolean(
        get_value_prop(rt, desc, "configurable"),
        rt,
      )
      if configurable == false {
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "proxy has trap returned false for a non-configurable property",
            ),
          ),
        )
      }
      if spec_is_extensible(rt, tgt) == false {
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "proxy has trap returned false for a non-extensible target property",
            ),
          ),
        )
      }
    }
  }
  Ok(b)
}

///|
/// 10.5.5 [[GetOwnProperty]] through the trap (or the ordinary descriptor
/// when the trap is absent). Used by the ownKeys-driven Object methods.
fn proxy_desc_of(rt : RT, id : Int32, k : String) -> Result[Value, Flow] {
  let owner : Array[Int32] = []
  let t = match proxy_chain_trap(rt, id, "getOwnPropertyDescriptor", owner) {
    // 10.5.5.1 step 7.a: target.[[GetOwnProperty]](P). Recurse so an
    // inner Proxy's own getOwnPropertyDescriptor trap is not skipped.
    Ok(None) => {
      let tgt = proxy_target(rt, id)
      let tid = obj_id_of(tgt)
      if tid >= 0 && tid < rt.objs.length() && rt.objs[tid].kind == "Proxy" {
        return proxy_desc_of(rt, tid, k)
      }
      return Ok(ch20_own_desc(rt, tgt, k))
    }
    Ok(Some(x)) => x
    Err(e) => return Err(e)
  }
  let oid = owner[0]
  let r = match
    call_value(rt, proxy_handler(rt, oid), t, [
      proxy_target(rt, oid),
      proxy_key_value(k),
    ]) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if ch27_is_object(r) == false && (r is VUndefined) == false {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "proxy getOwnPropertyDescriptor trap returned an invalid descriptor",
        ),
      ),
    )
  }
  Ok(r)
}

///|
/// 10.5.11: CreateListFromArrayLike + duplicate/invariant checks, then the
/// Object method's own filtering/Get steps. None => ordinary path.
fn proxy_object_own_keys_dispatch(
  rt : RT,
  m : String,
  args : Array[Value],
) -> Result[Value?, Flow] {
  let supported = m == "getOwnPropertyNames" ||
    m == "getOwnPropertySymbols" ||
    m == "keys" ||
    m == "entries" ||
    m == "values"
  if supported == false {
    return Ok(None)
  }
  let target = arg(args, 0)
  let id = obj_id_of(target)
  if id < 0 || id >= rt.objs.length() || rt.objs[id].kind != "Proxy" {
    return Ok(None)
  }
  let owner : Array[Int32] = []
  let t = match proxy_chain_trap(rt, id, "ownKeys", owner) {
    Ok(None) => {
      args[0] = proxy_chain_leaf(rt, id)
      return Ok(None)
    }
    Ok(Some(x)) => x
    Err(e) => return Err(e)
  }
  let oid = owner[0]
  let r = match
    call_value(rt, proxy_handler(rt, oid), t, [proxy_target(rt, oid)]) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let xs = array_elems(rt, r)
  let ks : Array[String] = []
  let mut i = 0
  while i < xs.length() {
    let k = to_property_key(xs[i], rt)
    let mut d = 0
    while d < ks.length() {
      if ks[d] == k {
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "proxy ownKeys trap returned duplicate entries",
            ),
          ),
        )
      }
      d = d + 1
    }
    ks.push(k)
    i = i + 1
  }
  // 10.5.11 step 12-17: a non-extensible target must have exactly the
  // same key set, and every non-configurable own key must be present.
  let tgt = proxy_target(rt, oid)
  if spec_is_extensible(rt, tgt) == false {
    let actual = ch20_own_keys(rt, tgt)
    if actual.length() != ks.length() {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "proxy ownKeys trap returned a different key set for non-extensible target",
          ),
        ),
      )
    }
    let mut a = 0
    while a < actual.length() {
      let mut found = false
      let mut b = 0
      while b < ks.length() {
        if ks[b] == actual[a] {
          found = true
        }
        b = b + 1
      }
      if found == false {
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "proxy ownKeys trap is missing a required key",
            ),
          ),
        )
      }
      a = a + 1
    }
  }
  let out : Array[Value] = []
  let mut q = 0
  while q < ks.length() {
    let k = ks[q]
    let is_sym = ch20_is_symbol_key(k)
    if m == "getOwnPropertyNames" {
      if is_sym == false {
        out.push(VStr(k))
      }
    } else if m == "getOwnPropertySymbols" {
      if is_sym {
        out.push(ch20_symbol_of_key(k))
      }
    } else {
      let d = match proxy_desc_of(rt, id, k) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      let en = if d is VUndefined {
        false
      } else {
        to_boolean(get_value_prop(rt, d, "enumerable"), rt)
      }
      if en && is_sym == false {
        if m == "keys" {
          out.push(VStr(k))
        } else {
          let v = match get_value_slot(rt, target, k) {
            Ok(x) => x
            Err(e) => return Err(e)
          }
          if m == "values" {
            out.push(v)
          } else {
            let pair : Array[Value] = [VStr(k), v]
            out.push(make_array(rt, pair))
          }
        }
      }
    }
    q = q + 1
  }
  Ok(Some(make_array(rt, out)))
}

///|
/// 10.5.10 [[Delete]] ( P ) for a Proxy, at delete_ref's Result-valued
/// call site. Non-proxy values use the ordinary delete.
fn proxy_delete(rt : RT, v : Value, key : String) -> Result[Bool, Flow] {
  let id = obj_id_of(v)
  if id < 0 || id >= rt.objs.length() || rt.objs[id].kind != "Proxy" {
    return Ok(spec_delete_prop(rt, v, key))
  }
  let owner : Array[Int32] = []
  let t = match proxy_chain_trap(rt, id, "deleteProperty", owner) {
    Ok(None) => return Ok(spec_delete_prop(rt, proxy_chain_leaf(rt, id), key))
    Ok(Some(x)) => x
    Err(e) => return Err(e)
  }
  let oid = owner[0]
  let r = match
    call_value(rt, proxy_handler(rt, oid), t, [
      proxy_target(rt, oid),
      proxy_key_value(key),
    ]) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let b = to_boolean(r, rt)
  if b {
    let tgt = proxy_target(rt, oid)
    let desc = ch20_own_desc(rt, tgt, key)
    if (desc is VUndefined) == false {
      let configurable = to_boolean(
        get_value_prop(rt, desc, "configurable"),
        rt,
      )
      if configurable == false {
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "proxy deleteProperty trap returned true for a non-configurable property",
            ),
          ),
        )
      }
      if spec_is_extensible(rt, tgt) == false {
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "proxy deleteProperty trap returned true for a non-extensible target property",
            ),
          ),
        )
      }
    }
  }
  Ok(b)
}

///|
/// 10.5.9 [[Set]] ( P, V, Receiver ) for a Proxy, at put_value's
/// Result-valued call site. Non-proxy values and absent traps use the
/// ordinary set path unchanged.
fn proxy_set(
  rt : RT,
  v : Value,
  key : String,
  w : Value,
  strict : Bool,
) -> Result[Unit, Flow] {
  let id = obj_id_of(v)
  if id < 0 || id >= rt.objs.length() || rt.objs[id].kind != "Proxy" {
    return set_prop_accessor(rt, v, key, w)
  }
  let owner : Array[Int32] = []
  let t = match proxy_chain_trap(rt, id, "set", owner) {
    Ok(None) => return set_prop_accessor(rt, v, key, w)
    Ok(Some(x)) => x
    Err(e) => return Err(e)
  }
  let oid = owner[0]
  let r = match
    call_value(rt, proxy_handler(rt, oid), t, [
      proxy_target(rt, oid),
      proxy_key_value(key),
      w,
      v,
    ]) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let b = to_boolean(r, rt)
  if b == false {
    if strict {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "proxy set trap returned false in strict code",
          ),
        ),
      )
    }
    return Ok(())
  }
  // 10.5.9 invariant: a non-configurable, non-writable data property on
  // the target must not be reported as successfully set to a different V.
  let tgt = proxy_target(rt, oid)
  let desc = ch20_own_desc(rt, tgt, key)
  if (desc is VUndefined) == false {
    let configurable = to_boolean(get_value_prop(rt, desc, "configurable"), rt)
    let writable = to_boolean(get_value_prop(rt, desc, "writable"), rt)
    if configurable == false && writable == false {
      let cur = get_value_prop(rt, desc, "value")
      if spec_same_value(cur, w) == false {
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "proxy set trap violated a non-writable data property",
            ),
          ),
        )
      }
    }
  }
  Ok(())
}

///|
/// 13.3.10.2 step 11 / 7.3.23 EnumerableOwnProperties(key+value) for an
/// import-attributes `with` object that may be a Proxy. Unlike
/// `proxy_own_keys` (an Array[String] projection used by the ordinary
/// object layer), this Result-valued helper keeps the ownKeys trap's abrupt
/// completion so IfAbruptRejectPromise can reject the import capability.
fn proxy_enumerable_own_keys(rt : RT, v : Value) -> Result[Array[String], Flow] {
  let id = obj_id_of(v)
  if id < 0 || id >= rt.objs.length() || rt.objs[id].kind != "Proxy" {
    return Ok(ch20_enum_keys(rt, v))
  }
  let owner : Array[Int32] = []
  let t = match proxy_chain_trap(rt, id, "ownKeys", owner) {
    Ok(None) => return Ok(ch20_enum_keys(rt, proxy_chain_leaf(rt, id)))
    Ok(Some(x)) => x
    Err(e) => return Err(e)
  }
  let oid = owner[0]
  let r = match
    call_value(rt, proxy_handler(rt, oid), t, [proxy_target(rt, oid)]) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let xs = array_elems(rt, r)
  let out : Array[String] = []
  let mut i = 0
  while i < xs.length() {
    let k = to_property_key(xs[i], rt)
    if ch20_is_symbol_key(k) == false {
      // Re-check the descriptor (through the getOwnPropertyDescriptor
      // trap) before each Get, exactly as EnumerableOwnProperties does.
      // EnumerableOwnProperties reads the descriptor of the ORIGINAL
      // object `v` (the outermost Proxy), not of the trap's owner.
      let desc = match proxy_desc_of(rt, id, k) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if (desc is VUndefined) == false &&
        to_boolean(get_value_prop(rt, desc, "enumerable"), rt) {
        out.push(k)
      }
    }
    i = i + 1
  }
  Ok(out)
}
