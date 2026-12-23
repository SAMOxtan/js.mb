/// 10.5 Proxy internal methods at the Reflect.* boundary.
///
/// One dispatcher owns the trap table so revoked / non-callable / abrupt /
/// missing states are handled by exactly one call to `proxy_trap`. Missing
/// traps fall back to the ordinary algorithm in call_reflect; present traps
/// are called with (target, ...) and their result is converted with
/// ToBoolean / ToPropertyDescriptor / CreateListFromArrayLike as the clause
/// requires. Invariant violations throw TypeError (10.5.3-10.5.11).

///|
fn proxy_reflect_trap(
  rt : RT,
  id : Int32,
  m : String,
  target : Value,
  key : String,
  args : Array[Value],
) -> Result[Value?, Flow] {
  let mut trap = m
  let mut extra : Array[Value] = []
  let mut mode = 0 // 0 bool, 1 raw object/undefined, 2 ownKeys
  if m == "get" {
    trap = "get"
    let receiver = if args.length() > 2 { arg(args, 2) } else { target }
    extra = [proxy_key_value(key), receiver]
    mode = 1
  } else if m == "set" {
    trap = "set"
    let receiver = if args.length() > 3 { arg(args, 3) } else { target }
    extra = [proxy_key_value(key), arg(args, 2), receiver]
  } else if m == "has" || m == "deleteProperty" {
    extra = [proxy_key_value(key)]
  } else if m == "defineProperty" {
    extra = [proxy_key_value(key), arg(args, 2)]
  } else if m == "getOwnPropertyDescriptor" {
    extra = [proxy_key_value(key)]
    mode = 1
  } else if m == "getPrototypeOf" {
    mode = 1
  } else if m == "isExtensible" || m == "preventExtensions" {

  } else if m == "ownKeys" {
    mode = 2
  } else {
    return Ok(None)
  }
  let owner : Array[Int32] = []
  let t = match proxy_chain_trap(rt, id, trap, owner) {
    Ok(None) => {
      args[0] = proxy_chain_leaf(rt, id)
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
  if mode == 0 {
    let b = to_boolean(r, rt)
    // 10.5.3 [[IsExtensible]]: the trap result must equal the target's.
    if m == "isExtensible" &&
      b != spec_is_extensible(rt, proxy_chain_leaf(rt, id)) {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "proxy isExtensible trap result differs from target",
          ),
        ),
      )
    }
    // 10.5.4 step 2: a false booleanTrapResult RETURNS false; only step 4
    // (true + still-extensible target) throws. A throw here made
    // Reflect.preventExtensions(proxyWithFalseTrap) a TypeError instead of
    // false (return-boolean-from-proxy-object.js).
    // 10.5.4 [[PreventExtensions]]: true requires a non-extensible target.
    if m == "preventExtensions" &&
      b &&
      spec_is_extensible(rt, proxy_chain_leaf(rt, id)) {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "proxy preventExtensions trap returned true on extensible target",
          ),
        ),
      )
    }
    return Ok(Some(VBool(b)))
  }
  if mode == 1 {
    // 10.5.8 [[Get]] step 13: targetDesc = ? target.[[GetOwnProperty]](P).
    // A non-configurable accessor with an undefined [[Get]] forbids a
    // non-undefined trap result (accessor-get-is-undefined-throws.js).
    // ch20_get_own_desc_trap is the already-existing `?` channel that
    // recurses through an inner Proxy's own descriptor trap.
    if m == "get" && (r is VUndefined) == false {
      let td = match ch20_get_own_desc_trap(rt, proxy_target(rt, oid), key) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if ch27_is_object(td) {
        let is_acc = spec_has_own_prop(rt, td, "get") ||
          spec_has_own_prop(rt, td, "set")
        let conf = get_prop(rt, obj_id_of(td), "configurable")
        let g = get_prop(rt, obj_id_of(td), "get")
        // Bind the Bool explicitly: `is VBool(false)` as a constant
        // pattern has no precedent in this tree (unlike `is VBool(true)`).
        let conf_false = match conf {
          VBool(c) => c == false
          _ => false
        }
        if is_acc && conf_false && g is VUndefined {
          return Err(
            FThrow(
              error_obj(
                rt, "TypeError", "proxy get trap must report undefined for a non-configurable accessor with undefined getter",
              ),
            ),
          )
        }
      }
    }
    return Ok(Some(r))
  }
  // 10.5.11 [[OwnPropertyKeys]]: CreateListFromArrayLike + duplicate check.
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
  let out : Array[Value] = []
  let mut q = 0
  while q < ks.length() {
    out.push(proxy_key_value(ks[q]))
    q = q + 1
  }
  Ok(Some(make_array(rt, out)))
}

///|
/// Entry from call_reflect: only a live Proxy object with a mapped method
/// goes through the dispatcher; everything else keeps the ordinary path.
fn proxy_reflect_dispatch(
  rt : RT,
  m : String,
  target : Value,
  key : String,
  args : Array[Value],
) -> Result[Value?, Flow] {
  let id = obj_id_of(target)
  if id < 0 || id >= rt.objs.length() || rt.objs[id].kind != "Proxy" {
    return Ok(None)
  }
  proxy_reflect_trap(rt, id, m, target, key, args)
}
