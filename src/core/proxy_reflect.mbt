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
    // 10.5.9 [[Set]] steps 14-15: a TRUE trap result does NOT bypass the
    // target's own descriptor. Both branches mirror the exact
    // IsDataDescriptor / IsAccessorDescriptor tests used by the
    // defineProperty invariants below, with ch20_get_own_desc_trap's `?`
    // channel so an inner Proxy's getOwnPropertyDescriptor trap runs.
    if m == "set" && b {
      let real = proxy_target(rt, oid)
      let td = match ch20_get_own_desc_trap(rt, real, key) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if (td is VUndefined) == false {
        let tcfg = to_boolean(get_value_prop(rt, td, "configurable"), rt)
        let is_data = (get_value_prop(rt, td, "writable") is VUndefined) ==
          false || (get_value_prop(rt, td, "value") is VUndefined) == false
        if tcfg == false {
          if is_data {
            let tw = to_boolean(get_value_prop(rt, td, "writable"), rt)
            if tw == false &&
              spec_same_value(get_value_prop(rt, td, "value"), arg(args, 2)) ==
                false {
              return Err(
                FThrow(
                  error_obj(
                    rt,
                    "TypeError",
                    "proxy set trap violated a non-writable data property",
                  ),
                ),
              )
            }
          } else if get_value_prop(rt, td, "set") is VUndefined {
            // 10.5.9 step 15.b: a non-configurable ACCESSOR descriptor
            // WITHOUT a setter forbids a truish trap result (Node: "trap
            // returned truish ... non-configurable and non-writable accessor
            // property without a setter"). The [[Get]] check belongs to
            // 10.5.8 [[Get]], not here.
            return Err(
              FThrow(
                error_obj(
                  rt,
                  "TypeError",
                  "proxy set trap violated a non-configurable accessor without setter",
                ),
              ),
            )
          }
        }
      }
    }
    // 10.5.10 [[Delete]] steps 10-11: a true trap result is bound by
    // the target's own descriptor and extensibility. Reflect.deleteProperty
    // arrives here, NOT at proxy_delete (the `delete` statement path), so
    // the invariants must be enforced at this boundary too
    // (targetdesc-is-configurable-target-is-not-extensible.js).
    if m == "deleteProperty" && b {
      let real = proxy_target(rt, oid)
      let td = match ch20_get_own_desc_trap(rt, real, key) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if ch27_is_object(td) {
        if to_boolean(get_value_prop(rt, td, "configurable"), rt) == false {
          return Err(
            FThrow(
              error_obj(
                rt, "TypeError",
                "proxy deleteProperty trap returned true for a non-configurable property",
              ),
            ),
          )
        }
        if spec_is_extensible(rt, real) == false {
          return Err(
            FThrow(
              error_obj(
                rt, "TypeError",
                "proxy deleteProperty trap returned true for a non-extensible target property",
              ),
            ),
          )
        }
      }
    }
    // 10.5.6 [[DefineOwnProperty]] steps 12-20: a true trap result does
    // NOT bypass the target's descriptors / extensibility. Both the
    // Reflect boundary and OrdinarySet's Receiver path (ta_receiver_define)
    // arrive here, so `p.prop = v` is covered too.
    if m == "defineProperty" && b {
      let d = match to_property_descriptor(rt, arg(args, 2)) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      let real = proxy_target(rt, oid)
      let td = match ch20_get_own_desc_trap(rt, real, key) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      let ext = spec_is_extensible(rt, real)
      let scf = d.has_configurable && d.configurable == false
      if td is VUndefined {
        // 19.a / 19.b
        if ext == false || scf {
          return Err(
            FThrow(
              error_obj(
                rt, "TypeError", "proxy defineProperty trap reported a non-configurable property on a target without one",
              ),
            ),
          )
        }
      } else {
        let tcfg = to_boolean(get_value_prop(rt, td, "configurable"), rt)
        let tw = to_boolean(get_value_prop(rt, td, "writable"), rt)
        let is_data = (get_value_prop(rt, td, "writable") is VUndefined) ==
          false || (get_value_prop(rt, td, "value") is VUndefined) == false
        // 16.c.i: this invariant does NOT depend on settingConfigFalse.
        // A non-configurable writable data target plus a resultDesc with
        // writable:false is a TypeError even when Desc omits configurable
        // (targetdesc-not-configurable-writable-desc-not-writable.js).
        if tcfg == false && is_data && tw && d.has_writable &&
          d.writable == false {
          return Err(
            FThrow(
              error_obj(rt, "TypeError", "proxy defineProperty trap made a writable target property non-writable"),
            ),
          )
        }
        // 20.b
        if scf && tcfg {
          return Err(
            FThrow(
              error_obj(rt, "TypeError", "proxy defineProperty trap made a configurable target property non-configurable"),
            ),
          )
        }
        // 20.a: ValidateAndApplyPropertyDescriptor compatibility.
        let target_accessor = (get_value_prop(rt, td, "get") is VUndefined) ==
          false || (get_value_prop(rt, td, "set") is VUndefined) == false
        if descriptor_invariants_hold(
            tcfg,
            to_boolean(get_value_prop(rt, td, "enumerable"), rt),
            tw,
            target_accessor,
            get_value_prop(rt, td, "value"),
            get_value_prop(rt, td, "get"),
            get_value_prop(rt, td, "set"),
            d,
          ) ==
          false {
          return Err(
            FThrow(
              error_obj(rt, "TypeError", "proxy defineProperty trap result is incompatible with the target"),
            ),
          )
        }
      }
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
    // 10.5.5 [[GetOwnProperty]] steps 14-17 (Reflect path). The
    // Object.getOwnPropertyDescriptor channel enforces these in
    // proxy_desc_of; Reflect must apply the SAME invariants.
    if m == "getOwnPropertyDescriptor" {
      if ch27_is_object(r) == false && (r is VUndefined) == false {
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "proxy getOwnPropertyDescriptor trap returned an invalid descriptor",
            ),
          ),
        )
      }
      if ch27_is_object(r) {
        let result_desc = match to_property_descriptor(rt, r) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        let td = match ch20_get_own_desc_trap(rt, proxy_target(rt, oid), key) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        if ch27_is_object(td) {
          let tcfg = to_boolean(get_value_prop(rt, td, "configurable"), rt)
          let tw = to_boolean(get_value_prop(rt, td, "writable"), rt)
          let ten = to_boolean(get_value_prop(rt, td, "enumerable"), rt)
          let tacc = (get_value_prop(rt, td, "get") is VUndefined) == false ||
            (get_value_prop(rt, td, "set") is VUndefined) == false
          if descriptor_invariants_hold(
              tcfg,
              ten,
              tw,
              tacc,
              get_value_prop(rt, td, "value"),
              get_value_prop(rt, td, "get"),
              get_value_prop(rt, td, "set"),
              result_desc,
            ) == false {
            return Err(
              FThrow(
                error_obj(
                  rt, "TypeError", "proxy getOwnPropertyDescriptor trap result is incompatible with the target",
                ),
              ),
            )
          }
          // 10.5.5 step 16.b: a writable, non-configurable target
          // property must not be reported as non-writable.
          if tcfg == false && tw && result_desc.has_writable &&
            result_desc.writable == false {
            return Err(
              FThrow(
                error_obj(
                  rt, "TypeError", "proxy getOwnPropertyDescriptor trap reported a writable property as non-writable",
                ),
              ),
            )
          }
        } else if spec_is_extensible(rt, proxy_target(rt, oid)) == false {
          return Err(
            FThrow(
              error_obj(
                rt, "TypeError", "proxy getOwnPropertyDescriptor trap reported a new property on a non-extensible target",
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
  // 10.5.11 steps 12-16: the trap's key list is bound by the target's
  // own keys when the target is not extensible. A non-configurable
  // target key must also appear in the result.
  let real = proxy_target(rt, oid)
  let rid = obj_id_of(real)
  if spec_is_extensible(rt, real) == false && rid >= 0 &&
    rid < rt.objs.length() {
    let target_keys = if ta_is_instance(rt, rid) {
      ta_exotic_own_keys(rt, rid)
    } else {
      own_keys(rt, rid)
    }
    let mut ti = 0
    while ti < ks.length() {
      let mut seen = false
      let mut tj = 0
      while tj < target_keys.length() {
        if target_keys[tj] == ks[ti] {
          seen = true
        }
        tj = tj + 1
      }
      if seen == false {
        return Err(
          FThrow(
            error_obj(rt, "TypeError", "proxy ownKeys trap returned a new key on a non-extensible target"),
          ),
        )
      }
      ti = ti + 1
    }
    let mut ui = 0
    while ui < target_keys.length() {
      let tk = target_keys[ui]
      let dd = match ch20_get_own_desc_trap(rt, real, tk) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if ch27_is_object(dd) &&
        to_boolean(get_value_prop(rt, dd, "configurable"), rt) == false {
        let mut found = false
        let mut fi = 0
        while fi < ks.length() {
          if ks[fi] == tk {
            found = true
          }
          fi = fi + 1
        }
        if found == false {
          return Err(
            FThrow(
              error_obj(rt, "TypeError", "proxy ownKeys trap omitted a non-configurable target key"),
            ),
          )
        }
      }
      ui = ui + 1
    }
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
