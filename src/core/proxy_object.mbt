/// 10.5 Proxy internal methods at the Object.* boundary.
///
/// `call_object_method` already returns Result[Value, Flow], so revoked /
/// non-callable trap / abrupt / invariant TypeErrors propagate without
/// changing any signature in spec_ops.mbt or ch20_fundamental.mbt's hot
/// projections (ch20_own_desc / ch20_own_keys / spec_is_extensible).
/// A missing trap returns None and the ordinary algorithm is used.

///|
/// 7.3.15 SetIntegrityLevel ( O, level ) for a Proxy receiver.
/// Step 3-4 [[PreventExtensions]], step 5 [[OwnPropertyKeys]],
/// step 6/7 [[GetOwnProperty]] + DefinePropertyOrThrow with a PARTIAL
/// descriptor. Trap absent -> fall back to the innermost target's
/// ordinary algorithm, as proxy_chain_trap already models.
fn proxy_set_integrity_level(
  rt : RT,
  v : Value,
  frozen : Bool,
) -> Result[Value?, Flow] {
  let id = obj_id_of(v)
  let leaf = proxy_chain_leaf(rt, id)
  // ---- step 3: O.[[PreventExtensions]]() ----
  let owner_pe : Array[Int32] = []
  let pe = match proxy_chain_trap(rt, id, "preventExtensions", owner_pe) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  match pe {
    Some(t) => {
      let oid = owner_pe[0]
      let r = match
        call_value(rt, proxy_handler(rt, oid), t, [proxy_target(rt, oid)]) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      // step 4: false means Object.freeze/seal throws TypeError (20.1.2.6
      // step 3), distinct from a trap's own abrupt completion above.
      if to_boolean(r, rt) == false {
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "proxy preventExtensions trap returned false",
            ),
          ),
        )
      }
      // 10.5.4 [[PreventExtensions]] invariant: a true result requires
      // the target to actually be non-extensible.
      if spec_is_extensible(rt, leaf) {
        let _ = spec_prevent_extensions(rt, leaf)
      }
    }
    None => {
      let _ = spec_prevent_extensions(rt, leaf)
    }
  }
  // ---- step 5: keys = ? O.[[OwnPropertyKeys]]() ----
  let keys = proxy_own_keys(rt, id)
  let mut i = 0
  while i < keys.length() {
    let k = keys[i]
    let mut accessor = false
    let mut present = true
    if frozen {
      // step 7.b.i: currentDesc = ? O.[[GetOwnProperty]](k)
      let owner_gd : Array[Int32] = []
      let gd = match
        proxy_chain_trap(rt, id, "getOwnPropertyDescriptor", owner_gd) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      match gd {
        Some(t) => {
          let oid = owner_gd[0]
          let desc = match
            call_value(rt, proxy_handler(rt, oid), t, [
              proxy_target(rt, oid),
              proxy_key_value(k),
            ]) {
            Ok(x) => x
            Err(e) => return Err(e)
          }
          if ch27_is_object(desc) == false {
            present = false
          } else {
            accessor = spec_has_own_prop(rt, desc, "get") ||
              spec_has_own_prop(rt, desc, "set")
          }
        }
        None => {
          let d = ch20_own_desc(rt, leaf, k)
          if ch27_is_object(d) == false {
            present = false
          } else {
            accessor = spec_has_own_prop(rt, d, "get") ||
              spec_has_own_prop(rt, d, "set")
          }
        }
      }
    }
    if present {
      // Partial PropertyDescriptor: only [[Configurable]]: false, plus
      // [[Writable]]: false for frozen DATA properties.
      let did = new_obj(rt, "Object", proto_of(rt, "Object"))
      set_prop(rt, did, "configurable", VBool(false))
      if frozen && accessor == false {
        set_prop(rt, did, "writable", VBool(false))
      }
      let owner_df : Array[Int32] = []
      let df = match proxy_chain_trap(rt, id, "defineProperty", owner_df) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      match df {
        Some(t) => {
          let oid = owner_df[0]
          let r = match
            call_value(rt, proxy_handler(rt, oid), t, [
              proxy_target(rt, oid),
              proxy_key_value(k),
              VObj(did),
            ]) {
            Ok(x) => x
            Err(e) => return Err(e)
          }
          if to_boolean(r, rt) == false {
            return Err(
              FThrow(
                error_obj(
                  rt, "TypeError", "proxy defineProperty trap returned false",
                ),
              ),
            )
          }
        }
        None =>
          if spec_has_own_prop(rt, leaf, k) {
            let f = ch20_flags_of(rt, leaf, k)
            let w = if frozen && accessor == false {
              false
            } else {
              ch20_flag_at(f, 0)
            }
            ch20_set_flags(rt, leaf, k, w, ch20_flag_at(f, 1), false)
          }
      }
    }
    i = i + 1
  }
  Ok(Some(v))
}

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
  // 10.5.5 / jillclimb runtime/view_reflect/lib.rs: Object and Reflect
  // GetOwnPropertyDescriptor both map to Method::Describe (only Origin
  // differs), so the Proxy [[GetOwnProperty]] trap AND every essential
  // invariant in step 8-22 apply. Returning the raw trap result here
  // skipped proxy_desc_of entirely; delegate before the shared
  // call_value below so the trap runs exactly once.
  if m == "getOwnPropertyDescriptor" {
    let kd = match to_property_key_checked(arg(args, 1), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let d = match proxy_desc_of(rt, id, kd) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(Some(d))
  }
  // 20.1.2.6 / 20.1.2.21 -> 7.3.15 SetIntegrityLevel: a Proxy receiver
  // must go through four distinct internal methods, not one trap. Keep the
  // ordinary algorithm for every non-Proxy receiver.
  if m == "freeze" || m == "seal" {
    return proxy_set_integrity_level(rt, target, m == "freeze")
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
      } else {
        // 20.1.3.2 / 20.1.3.4 are receiver-based: call_object_method
        // uses `this_v` (the original Proxy), not arg(args, 0), so the
        // in-place replacement cannot reach them. Compute the ordinary
        // algorithm on the leaf here, exactly as those two branches do.
        // verifyProperty's "should be an own property" assertion depends
        // on this (getOwnPropertyDescriptor/trap-is-*-target-is-proxy.js).
        let leaf = proxy_chain_leaf(rt, id)
        let kk = if m == "getOwnPropertyDescriptor" {
          arg(args, 1)
        } else {
          arg(args, 0)
        }
        let pk = to_property_key(kk, rt)
        let has = spec_has_own_prop(rt, leaf, pk)
        if m == "hasOwnProperty" {
          return Ok(Some(VBool(has)))
        }
        return Ok(Some(VBool(has && ch20_is_enumerable(rt, leaf, pk))))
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
    // 28.1.15 / 10.5.4 step 11: return booleanTrapResult. This dispatcher
    // is the Reflect.* boundary only; 20.1.2.4 Object.preventExtensions
    // (which maps false to TypeError) runs via ch20_fundamental and is
    // unaffected. Reflect.preventExtensions must return the Bool itself.
    // 10.5.4 step 10.c: a true result requires a non-extensible target.
    if b && spec_is_extensible(rt, tgt) {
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
  // 10.5.6 / 20.1.2.4: a false [[DefineOwnProperty]] result is a TypeError.
  if b == false {
    return Err(
      FThrow(
        error_obj(rt, "TypeError", "proxy defineProperty trap returned false"),
      ),
    )
  }
  // 10.5.6 steps 12-20: a true trap result is still bound by the target's
  // descriptors and extensibility. These reads happen AFTER the trap call.
  let desc = match to_property_descriptor(rt, arg(args, 2)) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let k = to_property_key(arg(args, 1), rt)
  let real_target = proxy_target(rt, oid)
  let target_desc = match ch20_get_own_desc_trap(rt, real_target, k) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let extensible = spec_is_extensible(rt, real_target)
  let setting_config_false = desc.has_configurable && desc.configurable == false
  if target_desc is VUndefined {
    // 19.a / 19.b
    if extensible == false || setting_config_false {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "proxy defineProperty trap reported a non-configurable property on a target without one",
          ),
        ),
      )
    }
    return Ok(Some(target))
  }
  let tcfg = to_boolean(get_value_prop(rt, target_desc, "configurable"), rt)
  let twritable = to_boolean(get_value_prop(rt, target_desc, "writable"), rt)
  let is_data = (get_value_prop(rt, target_desc, "writable") is VUndefined) ==
    false ||
    (get_value_prop(rt, target_desc, "value") is VUndefined) == false
  // 16.c.i: non-configurable writable data target cannot be made
  // non-writable. The check is INDEPENDENT of settingConfigFalse.
  if tcfg == false &&
    is_data &&
    twritable &&
    desc.has_writable &&
    desc.writable == false {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "proxy defineProperty trap made a writable target property non-writable",
        ),
      ),
    )
  }
  // 20.b
  if setting_config_false && tcfg {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "proxy defineProperty trap made a configurable target property non-configurable",
        ),
      ),
    )
  }
  // 20.a: IsCompatiblePropertyDescriptor(extensibleTarget, Desc, targetDesc)
  let target_accessor = (get_value_prop(rt, target_desc, "get") is VUndefined) ==
    false ||
    (get_value_prop(rt, target_desc, "set") is VUndefined) == false
  if descriptor_invariants_hold(
      tcfg,
      to_boolean(get_value_prop(rt, target_desc, "enumerable"), rt),
      twritable,
      target_accessor,
      get_value_prop(rt, target_desc, "value"),
      get_value_prop(rt, target_desc, "get"),
      get_value_prop(rt, target_desc, "set"),
      desc,
    ) ==
    false {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "proxy defineProperty trap result is incompatible with the target",
        ),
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
    // 10.5.7 / 10.1.7: keep the Value-shaped receiver. A VFunc / VNative
    // leaf has obj_id_of == -1; reducing it to has_prop(rt, -1, key) made
    // `"MAX_VALUE" in Number` false. spec_has_prop delegates straight back
    // to has_prop for VObj and adds the Function.prototype fallback for
    // function-like leaves, mirroring the Proxy branch below.
    return spec_has_prop_checked(rt, v, key)
  }
  let owner : Array[Int32] = []
  let t = match proxy_chain_trap(rt, id, "has", owner) {
    Ok(None) =>
      // 10.5.7 step 6: target.[[HasProperty]](P). Use the Value-level
      // projection so a VFunc / VStr / BigInt leaf is not reduced to
      // obj_id_of == -1 (has/trap-is-*-target-is-proxy.js "name"/"length").
      return spec_has_prop_checked(rt, proxy_chain_leaf(rt, id), key)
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
  // 10.5.5 [[GetOwnProperty]] steps 8-22: essential invariants. The trap
  // result alone is not authoritative; targetDesc and extensibility decide
  // whether it may be reported.
  let tgt = proxy_target(rt, oid)
  let target_desc = match ch20_get_own_desc_trap(rt, tgt, k) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let has_target_desc = (target_desc is VUndefined) == false
  let target_cfg = if has_target_desc {
    to_boolean(get_value_prop(rt, target_desc, "configurable"), rt)
  } else {
    false
  }
  if r is VUndefined {
    // step 9.a: an absent target property with an undefined trap result
    // is simply absent, regardless of the target's extensibility.
    if has_target_desc {
      if target_cfg == false {
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "proxy getOwnPropertyDescriptor trap returned undefined for a non-configurable property",
            ),
          ),
        )
      }
      if spec_is_extensible(rt, tgt) == false {
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "proxy getOwnPropertyDescriptor trap returned undefined on a non-extensible target",
            ),
          ),
        )
      }
    }
    return Ok(r)
  }
  let result_desc = match to_property_descriptor(rt, r) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if has_target_desc {
    // IsCompatiblePropertyDescriptor(extensibleTarget, resultDesc, targetDesc)
    let target_writable = to_boolean(
      get_value_prop(rt, target_desc, "writable"),
      rt,
    )
    let target_enumerable = to_boolean(
      get_value_prop(rt, target_desc, "enumerable"),
      rt,
    )
    let target_accessor = (get_value_prop(rt, target_desc, "get") is VUndefined) ==
      false ||
      (get_value_prop(rt, target_desc, "set") is VUndefined) == false
    if descriptor_invariants_hold(
        target_cfg,
        target_enumerable,
        target_writable,
        target_accessor,
        get_value_prop(rt, target_desc, "value"),
        get_value_prop(rt, target_desc, "get"),
        get_value_prop(rt, target_desc, "set"),
        result_desc,
      ) ==
      false {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "proxy getOwnPropertyDescriptor trap result is incompatible with the target",
          ),
        ),
      )
    }
    // 10.5.5 step 16.b: the trap may not report a writable,
    // non-configurable target property as non-writable. The generic
    // ValidateAndApplyPropertyDescriptor invariant above permits
    // writable true -> false, so this check is trap-specific.
    if target_cfg == false && target_writable &&
      result_desc.has_writable && result_desc.writable == false {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "proxy getOwnPropertyDescriptor trap reported a writable property as non-writable",
          ),
        ),
      )
    }
  } else if spec_is_extensible(rt, tgt) == false {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "proxy getOwnPropertyDescriptor trap reported a new property on a non-extensible target",
        ),
      ),
    )
  }
  // step 17/22: a non-configurable result cannot appear from nowhere or
  // upgrade a configurable target property, nor downgrade a writable one.
  if result_desc.has_configurable && result_desc.configurable == false {
    if has_target_desc == false || target_cfg {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "proxy getOwnPropertyDescriptor trap reported a non-configurable property",
          ),
        ),
      )
    }
    if result_desc.has_writable &&
      result_desc.writable == false &&
      to_boolean(get_value_prop(rt, target_desc, "writable"), rt) {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "proxy getOwnPropertyDescriptor trap made a writable target property non-writable",
          ),
        ),
      )
    }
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
  // ONE trap-chain read: proxy_trap observes handler.get("ownKeys").
  let trap_val = match proxy_chain_trap(rt, id, "ownKeys", owner) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let ks : Array[String] = []
  match trap_val {
    None => {
      // 10.5.11 step 7.a: target.[[OwnPropertyKeys]] on the leaf.
      // Keep the ORIGINAL Proxy for the output loop: its
      // [[GetOwnProperty]] (getOwnPropertyDescriptor trap chain) must
      // still be observable (property-traps-order-with-proxied-array.js).
      let ordinary = ch20_own_keys(rt, proxy_chain_leaf(rt, id))
      let mut q = 0
      while q < ordinary.length() {
        ks.push(ordinary[q])
        q = q + 1
      }
    }
    Some(t) => {
      let oid = owner[0]
      let r = match
        call_value(rt, proxy_handler(rt, oid), t, [proxy_target(rt, oid)]) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      // 10.5.11 step 8: ? CreateListFromArrayLike(trapResultArray,
      // « String, Symbol »). array_elems silently returned [] for a
      // non-object trap result and to_property_key coerced numeric
      // elements into strings, swallowing both TypeError paths.
      let xs = match ch20_array_like_list(rt, r) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      let mut i = 0
      while i < xs.length() {
        let k = match xs[i] {
          VStr(_) | VSymbol(_) => to_property_key(xs[i], rt)
          _ =>
            return Err(
              FThrow(
                error_obj(
                  rt, "TypeError", "proxy ownKeys trap returned a non-property-key element",
                ),
              ),
            )
        }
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
      // 10.5.11 steps 15-17: ALL non-configurable own keys of the target
      // must be present in the result, even when the target is extensible.
      let req = ch20_own_keys(rt, tgt)
      let mut ri = 0
      while ri < req.length() {
        let d = ch20_own_desc(rt, tgt, req[ri])
        if (d is VUndefined) == false &&
          to_boolean(get_value_prop(rt, d, "configurable"), rt) == false {
          let mut present = false
          let mut ki = 0
          while ki < ks.length() {
            if ks[ki] == req[ri] {
              present = true
            }
            ki = ki + 1
          }
          if present == false {
            return Err(
              FThrow(
                error_obj(
                  rt, "TypeError", "proxy ownKeys trap is missing a non-configurable key",
                ),
              ),
            )
          }
        }
        ri = ri + 1
      }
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
    } else if is_sym == false {
      // 7.3.21 step 4.a: [[GetOwnProperty]] is called for STRING keys
      // only. A Symbol own key is skipped without observing the
      // getOwnPropertyDescriptor trap (proxy-keys.js log.length === 10).
      let d = match proxy_desc_of(rt, id, k) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      let en = if d is VUndefined {
        false
      } else {
        to_boolean(get_value_prop(rt, d, "enumerable"), rt)
      }
      if en {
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
    Ok(None) => {
      // 10.5.9 [[Set]] with no trap forwards to target.[[Set]](P, V,
      // Receiver), where Receiver stays the PROXY. When the leaf chain
      // contains an Integer-Indexed exotic object, OrdinarySet must reach
      // the receiver's own [[DefineOwnProperty]] (its defineProperty trap)
      // instead of projecting onto the leaf with set_value_prop.
      let leaf = proxy_chain_leaf(rt, id)
      if ta_chain_has_instance(rt, leaf) {
        let ok = match ta_internal_set(rt, leaf, key, w, v) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        if ok == false && strict {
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
      // 10.5.9 step 7: trap absent -> target.[[Set]](P, V, Receiver)
      // where Receiver stays the PROXY `v`. ta_internal_set routes the
      // whole Proxy chain and OrdinarySetWithOwnDescriptor, so the
      // receiver's getOwnPropertyDescriptor / defineProperty traps are
      // observable (trap-is-missing-receiver-multiple-calls*.js) and an
      // inherited setter receives the proxy as `this`
      // (trap-is-null-receiver.js). The old set_prop_accessor(v, ...)
      // flattened onto the leaf target and lost both.
      let ok = match ta_internal_set(rt, v, key, w, v) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if ok == false && strict {
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "proxy set returned false in strict code",
            ),
          ),
        )
      }
      return Ok(())
    }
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
