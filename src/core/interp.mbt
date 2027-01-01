///|
/// Evaluator: expressions, statements, calls, classes and control flow.
/// All non-local control flow travels as Err(Flow) through explicit Result matches.
fn lit_value(l : Lit) -> Value {
  match l {
    LNull => VNull
    LBool(b) => VBool(b)
    LNum(d) => VNum(d)
    LBigInt(s) => VBigInt(s)
    LStr(s) => VStr(s)
    LRegex(p, _) => VStr(p)
  }
}

///|
fn array_has(a : Array[String], s : String) -> Bool {
  let mut i = 0
  while i < a.length() {
    if a[i] == s {
      return true
    }
    i = i + 1
  }
  false
}

///|
fn str_lt(a : String, b : String) -> Bool {
  let mut i = 0
  while i < a.length() && i < b.length() {
    let x = a[i].to_int()
    let y = b[i].to_int()
    if x != y {
      return x < y
    }
    i = i + 1
  }
  a.length() < b.length()
}

///|
/// 7.1.1.1 OrdinaryToPrimitive / 7.1.1 ToPrimitive (preferredType number).
/// The previous implementation collapsed EVERY object to the string
/// "[object Object]", ignoring user-supplied valueOf/toString. That single
/// omission accounted for the compound-assignment, unsigned-right-shift and
/// modulus clusters in the full test262 gap: `{valueOf: () => -4} >>> 1`
/// became `NaN >>> 0` instead of 2147483646.
/// Lookup goes through get_prop_accessor so methods on the prototype chain
/// (Boolean.prototype.valueOf, Date.prototype.toString, …) are found, and
/// an abrupt completion from a method is propagated instead of swallowed.
fn ordinary_to_primitive(
  rt : RT,
  v : Value,
  string_hint : Bool,
) -> Result[Value, Flow] {
  match v {
    VObj(_) | VFunc(_) | VNative(_) => ()
    _ => return Ok(v)
  }
  let order : Array[String] = if string_hint {
    ["toString", "valueOf"]
  } else {
    ["valueOf", "toString"]
  }
  let mut i = 0
  while i < order.length() {
    let f = match get_prop_accessor(rt, v, order[i]) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let callable = match f {
      VFunc(_) | VNative(_) => true
      _ => false
    }
    if callable {
      let r = match call_value(rt, v, f, []) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      match r {
        VObj(_) | VFunc(_) | VNative(_) => ()
        _ => return Ok(r)
      }
    }
    i = i + 1
  }
  Err(
    FThrow(
      error_obj(rt, "TypeError", "Cannot convert object to primitive value"),
    ),
  )
}

///|
/// 7.1.1 ToPrimitive ( input, hint ). The spec first looks up
/// @@Symbol.toPrimitive; when callable it is called with "default" / "number"
/// / "string" and an Object result is a TypeError (no fallback). Only when
/// the method is absent does OrdinaryToPrimitive run valueOf→toString.
fn to_primitive_input(rt : RT, v : Value, hint : String) -> Result[Value, Flow] {
  match v {
    VObj(_) | VFunc(_) | VNative(_) => ()
    _ => return Ok(v)
  }
  let exotic = match
    get_prop_accessor(rt, v, to_property_key(VSymbol("Symbol.toPrimitive"), rt)) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // 7.3.11 GetMethod: a present-but-non-callable @@toPrimitive (anything
  // other than undefined/null) is a TypeError, NOT a silent fallback to
  // OrdinaryToPrimitive. Mirrors the reference engine's GetMethod check.
  if is_nullish(exotic) == false &&
    (exotic is VFunc(_) || exotic is VNative(_)) == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "@@toPrimitive is not callable")),
    )
  }
  let callable = match exotic {
    VFunc(_) | VNative(_) => true
    _ => false
  }
  if callable {
    let r = match call_value(rt, v, exotic, [VStr(hint)]) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    match r {
      VObj(_) | VFunc(_) | VNative(_) =>
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "Cannot convert object to primitive value",
            ),
          ),
        )
      _ => return Ok(r)
    }
  }
  ordinary_to_primitive(rt, v, hint == "string")
}

///|
/// Non-throwing projection used by the abstract-relation helpers whose
/// signatures predate Flow propagation (loose_eq, to_number). Every numeric
/// operator goes through this, so an object operand is coerced exactly once.
fn to_primitive(v : Value, rt : RT) -> Value {
  match to_primitive_input(rt, v, "number") {
    Ok(x) => x
    Err(_) => VStr(to_string(v, rt))
  }
}

///|

///|
/// 15.7 PrivateGet: an accessor PrivateElement with no [[Get]] throws a
/// TypeError. Ordinary accessor descriptors (10.1.8.1) return undefined
/// instead, so the check is gated on the private-name key.
fn private_accessor_no_getter(rt : RT, ov : Value, key : String) -> Bool {
  // 15.7 PrivateGet: PrivateElements for accessors are installed on the
  // class PROTOTYPE under the brand-encoded key (CEAccessor -> define_accessor),
  // not on the instance. Walk [[Prototype]] like OrdinaryGet to find the
  // record. Only private keys reach here (callers gate on
  // is_private_prop_key), so a setter-only record is a TypeError instead
  // of the ordinary 10.1.8.1 undefined return.
  let mut cur = ov
  let mut hops = 0
  while hops < 32 {
    let (has_acc, has_get, has_data) = match cur {
      VFunc(fid) =>
        if fid >= 0 && fid < rt.funcs.length() {
          let f = rt.funcs[fid]
          (
            f.getters.contains(key) || f.setters.contains(key),
            f.getters.contains(key),
            f.props.contains(key),
          )
        } else {
          (false, false, false)
        }
      VObj(id) =>
        if id >= 0 && id < rt.objs.length() {
          let o = rt.objs[id]
          (
            o.getters.contains(key) || o.setters.contains(key),
            o.getters.contains(key),
            o.props.contains(key),
          )
        } else {
          (false, false, false)
        }
      _ => (false, false, false)
    }
    if has_acc {
      return has_get == false
    }
    if has_data {
      return false
    }
    cur = spec_get_prototype_of(rt, cur)
    hops = hops + 1
    match cur {
      VObj(id) if id >= 0 && id < rt.objs.length() => ()
      VFunc(fid) if fid >= 0 && fid < rt.funcs.length() => ()
      _ => return false
    }
  }
  false
}

///|
/// 13.3.8 OptionalChain short-circuit marker. A CNormal completion whose
/// target is this sentinel skips the remaining . / [] nodes of the chain.
fn opt_chain_c() -> Comp {
  abrupt_c(CNormal, VUndefined, "__yb_opt_chain__")
}

///|
fn is_opt_chain_c(c : Comp) -> Bool {
  c.kind is CNormal && c.target == "__yb_opt_chain__"
}

///|
/// 10.1.8 [[Get]] / 10.1.9 [[Set]] for accessor properties. Dispatch lives
/// here (not in `get_prop`) so an abrupt completion from the accessor body is
/// propagated as a Flow instead of being swallowed into a plain Value.

///|
/// 15.7 PrivateElementFind over the receiver and its prototype chain.
/// Ordinary [[Get]] semantics (Proxy traps, module namespace resolution)
/// do not apply; the brand check has already run in get_prop_accessor.
fn private_element_get(
  rt : RT,
  ov : Value,
  key : String,
) -> Result[Value, Flow] {
  let mut cur = ov
  let mut hops = 0
  while hops < 64 {
    match cur {
      VObj(id) =>
        if id >= 0 && id < rt.objs.length() {
          let o = rt.objs[id]
          if o.getters.contains(key) || o.setters.contains(key) {
            if o.getters.contains(key) {
              let g = o.getters[key]
              if g >= 0 {
                return call_value(rt, ov, VFunc(g), [])
              }
            }
            return Ok(VUndefined)
          }
          if o.props.contains(key) {
            return Ok(o.props[key])
          }
        } else {
          return Ok(VUndefined)
        }
      VFunc(fid) =>
        if fid >= 0 && fid < rt.funcs.length() {
          let f = rt.funcs[fid]
          if f.getters.contains(key) || f.setters.contains(key) {
            if f.getters.contains(key) {
              let g = f.getters[key]
              if g >= 0 {
                return call_value(rt, ov, VFunc(g), [])
              }
            }
            return Ok(VUndefined)
          }
          if f.props.contains(key) {
            return Ok(f.props[key])
          }
        } else {
          return Ok(VUndefined)
        }
      // 15.7 PrivateFieldGet: reaching the end of the private-element chain
      // without finding an installed element is a TypeError. A Private Name
      // read before its ClassFieldDefinition runs (`y = this.#x; #x;`) lands
      // here with the brand already installed but no field yet.
      _ =>
        if is_private_prop_key(key) {
          return Err(
            FThrow(
              error_obj(
                rt, "TypeError", "Cannot read private member before initialization",
              ),
            ),
          )
        } else {
          return Ok(VUndefined)
        }
    }
    // 10.5: a Proxy has no own [[Prototype]] internal slot; its chain
    // continues at the (trap-free) [[ProxyTarget]]'s prototype.
    cur = match cur {
      VObj(pid) =>
        if pid >= 0 && pid < rt.objs.length() && rt.objs[pid].kind == "Proxy" {
          spec_get_prototype_of(rt, proxy_target(rt, pid))
        } else {
          spec_get_prototype_of(rt, cur)
        }
      _ => spec_get_prototype_of(rt, cur)
    }
    hops = hops + 1
  }
  // 15.7 PrivateFieldGet: a Private Name with NO installed element on the
  // object is a TypeError, not undefined. `y = this.#x; #x;` reads the
  // field before its ClassFieldDefinition runs (privatefieldget-typeerror-1).
  if is_private_prop_key(key) {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "Cannot read private member before initialization",
        ),
      ),
    )
  }
  Ok(VUndefined)
}

///|
fn get_prop_accessor(rt : RT, ov : Value, key : String) -> Result[Value, Flow] {
  // Annex B.3.7: accessors installed on $262.IsHTMLDDA via
  // Object.defineProperty live on the Realm, not in an arena object.
  if is_html_dda_value(ov) {
    let gk = "g:" + key
    if rt.html_dda_acc.contains(gk) {
      return call_value(rt, ov, VFunc(rt.html_dda_acc[gk]), [])
    }
    if rt.html_dda_acc.contains("s:" + key) {
      return Ok(VUndefined)
    }
  }
  // 10.4.5.6 [[Get]]: canonical integer indices bypass the ordinary
  // accessor resolution, so an inherited getter on the same key is never
  // called ("OrdinaryGet was called!" sentinel family).
  let (g_handled, g_val) = ta_exotic_get(rt, obj_id_of(ov), key)
  if g_handled {
    return Ok(g_val)
  }
  // 15.7 PrivateFieldGet: a private name resolves only on an object that
  // carries the class's brand. Anything else is a TypeError, not a
  // prototype-chain lookup returning undefined.
  if is_private_prop_key(key) &&
    object_has_private_brand(rt, ov, key_private_brand(key)) == false {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "Cannot read private member from a foreign object",
        ),
      ),
    )
  }
  if is_private_prop_key(key) && private_accessor_no_getter(rt, ov, key) {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "Cannot read private accessor without getter",
        ),
      ),
    )
  }
  // 15.7 / 10.1.8: accessor descriptors on a function object (static
  // private getters/setters live on the class constructor).
  match ov {
    VFunc(fid) =>
      if fid >= 0 && fid < rt.funcs.length() {
        let f = rt.funcs[fid]
        // 10.2.4 / Annex B legacy function reflection: only a SLOPPY
        // ordinary function may expose (or decline to expose) `caller`.
        // Declining is explicitly allowed by 10.6-13-a-2/3.js ("Extension
        // not supported - fake it"); inheriting %ThrowTypeError% is not.
        // Keep every newer-type function on the accessor path (the
        // forbidden-ext and staging newer-type-functions families assert
        // TypeError), and keep own properties authoritative.
        if key == "caller" && f.props.contains(key) == false &&
          f.getters.contains(key) == false &&
          f.setters.contains(key) == false &&
          f.strict == false && body_is_strict(f.body) == false &&
          f.is_arrow == false && f.is_async == false &&
          f.is_generator == false && f.native.length() == 0 &&
          f.props.contains("_class_strict") == false &&
          f.props.contains("_is_bound") == false &&
          f.props.contains("_is_method") == false &&
          f.props.contains("_is_generator") == false &&
          f.props.contains("_is_async_generator") == false &&
          gen_stmts_has_yield(f.body) == false {
          return Ok(VUndefined)
        }
        if f.getters.contains(key) || f.setters.contains(key) {
          if f.getters.contains(key) {
            let g = f.getters[key]
            if g >= 0 {
              return call_value(rt, ov, VFunc(g), [])
            }
          }
          return Ok(VUndefined)
        }
        // 10.1.8.1: an own DATA descriptor shadows every inherited
        // accessor. get_func_prop already starts with f.props; the
        // OrdinaryGet path must do the same for VFunc receivers
        // (15.3.4.5-6-4.js defines an own "property" on a bound function
        // while Function.prototype carries a getter of the same name).
        if f.props.contains(key) {
          return Ok(f.props[key])
        }
        // 23.2.2 / 10.1.8: concrete TypedArray constructors inherit from
        // %TypedArray% (a function object), so an inherited accessor such
        // as get @@species must resolve through the [[Prototype]] chain
        // while the getter still runs with the ORIGINAL receiver.
        let mut cur = spec_get_prototype_of(rt, ov)
        let mut hops = 0
        while hops < 16 {
          match cur {
            VFunc(pid) =>
              if pid >= 0 && pid < rt.funcs.length() {
                let p = rt.funcs[pid]
                if p.getters.contains(key) || p.setters.contains(key) {
                  if p.getters.contains(key) {
                    let g = p.getters[key]
                    if g >= 0 {
                      return call_value(rt, ov, VFunc(g), [])
                    }
                  }
                  return Ok(VUndefined)
                }
              } else {
                break
              }
            // 20.2.4.1/2: %Function.prototype% is a VObj arena object,
            // not a VFunc. Its shared %ThrowTypeError% accessor for
            // `caller` / `arguments` must still resolve for EVERY function
            // (strict functions, class methods, bound functions). Keep the
            // ORIGINAL receiver ov so the getter's `this` is correct.
            VObj(pid) =>
              if pid >= 0 && pid < rt.objs.length() {
                let o = rt.objs[pid]
                if o.getters.contains(key) || o.setters.contains(key) {
                  if o.getters.contains(key) {
                    let g = o.getters[key]
                    if g >= 0 {
                      return call_value(rt, ov, VFunc(g), [])
                    }
                  }
                  return Ok(VUndefined)
                }
                // 10.1.8.1: an own data property shadows inherited accessors.
                if o.props.contains(key) {
                  break
                }
              } else {
                break
              }
            _ => break
          }
          cur = spec_get_prototype_of(rt, cur)
          hops = hops + 1
        }
      }
    _ => ()
  }
  let oid = obj_id_of(ov)
  // 10.4.3.5 / 10.4.3.1: a primitive String's own "length" is derived
  // from [[StringData]] and shadows EVERY inherited property (including
  // %String.prototype%'s own length = 0). Without this early return the
  // prototype-chain walk below resolves length to 0 for every string.
  match ov {
    VStr(s) if key == "length" => return Ok(VNum(s.length().to_double()))
    _ => ()
  }
  // 15.7 PrivateFieldGet: Private Names live in [[PrivateElements]], not
  // in ordinary properties. Their lookup MUST NOT go through [[Get]] —
  // a Proxy receiver's "get" trap must never observe the encoded key
  // (privatefield-on-proxy.js expects the log to contain only "method").
  // Walk the arena records directly, with the ORIGINAL receiver for
  // private accessors.
  if is_private_prop_key(key) {
    return private_element_get(rt, ov, key)
  }
  // 10.5.8.1 [[Get]] ( P, Receiver ): a Proxy redirects the read to
  // the handler's "get" trap with (target, P, Receiver). Absent traps
  // fall back to the target's ordinary [[Get]] with the ORIGINAL
  // receiver, so getters on the target still see the Proxy.
  if oid >= 0 && oid < rt.objs.length() && rt.objs[oid].kind == "Proxy" {
    // 10.5.8.1: delegate to the receiver-aware variant, which owns BOTH
    // the absent-trap forward (target.[[Get]](P, Receiver)) and the
    // 10.5.8 step 13 invariants for a truish trap result. Returning the
    // raw trap result here skipped the "non-configurable accessor with an
    // undefined [[Get]]" TypeError (accessor-get-is-undefined-throws.js)
    // that Reflect.get already enforced.
    return get_prop_accessor_receiver(rt, ov, key, ov)
  }
  // 10.4.6.5 [[Get]] on a module namespace: resolve the export live, with
  // a real Result channel so an uninitialized cyclic binding raises
  // ReferenceError instead of silently yielding undefined.
  if oid >= 0 && oid < rt.objs.length() && rt.objs[oid].ns_module.length() > 0 {
    return module_ns_get(rt, rt.objs[oid].ns_module[0], key)
  }
  // 10.1.8 [[Get]]: an accessor descriptor may live on any prototype in the
  // chain, and its getter must run with the ORIGINAL receiver. Looking only
  // at the receiver's own `getters` silently reduced inherited accessors
  // (DataView.prototype.buffer, %TypedArray%.prototype.byteLength, …) to
  // undefined — the exact failure behind whole test262 descriptor clusters.
  // 10.1.8.1: an own data property shadows an inherited accessor.
  // 10.1.8.1: an OWN accessor descriptor shadows every inherited
  // property. A setter-only own accessor makes Get return undefined; it
  // must NOT fall through to a getter on the prototype chain (that would
  // turn `Object.defineProperty(child, "value", {set(){}})` into a value
  // descriptor when the prototype happens to define a `value` getter).
  let own_is_accessor = oid >= 0 &&
    oid < rt.objs.length() &&
    (rt.objs[oid].getters.contains(key) || rt.objs[oid].setters.contains(key))
  if own_is_accessor {
    let o = rt.objs[oid]
    if o.getters.contains(key) {
      let g = o.getters[key]
      if g >= 0 {
        return call_value(rt, ov, VFunc(g), [])
      }
    }
    return Ok(VUndefined)
  }
  // 10.1.8.1: Array's `length` is a VIRTUAL own data property derived from
  // the dense store + hidden length slot (array_length_of), so it never
  // appears in `props`. Counting it as own data is what stops OrdinaryGet
  // from walking into an inherited accessor when an Array's [[Prototype]]
  // is set to a TypedArray (whose %TypedArray%.prototype owns a `length`
  // getter that rightly rejects non-TypedArray receivers).
  let own_has_length = oid >= 0 &&
    oid < rt.objs.length() &&
    rt.objs[oid].kind == "Array" &&
    key == "length"
  let own_has_data = own_has_length ||
    (
      oid >= 0 &&
      oid < rt.objs.length() &&
      (rt.objs[oid].props.contains(key) || own_has_index_data(rt, ov, key))
    )
  if own_has_data == false {
    // 7.3.1 / 10.1.8.1: a primitive receiver has no own object record;
    // OrdinaryGet starts at its intrinsic prototype. Otherwise an
    // inherited getter such as get Symbol.prototype.description is
    // invisible and the read silently returns undefined.
    let mut cur = if oid < 0 {
      // 9.3 / 10.1.8.1: a primitive's intrinsic prototype belongs to
      // the RUNNING realm's Realm Record, not the main realm's.
      let kind = match ov {
        VSymbol(_) => "Symbol"
        VStr(_) => "String"
        VNum(_) => "Number"
        VBool(_) => "Boolean"
        VBigInt(_) => "BigInt"
        _ => ""
      }
      let rp = active_realm_proto(rt, kind)
      if rp >= 0 { rp } else { proto_of(rt, kind) }
    } else {
      oid
    }
    let mut hops = 0
    while cur >= 0 && cur < rt.objs.length() && hops < 64 {
      let o = rt.objs[cur]
      // FunctionShadow: [[Get]] continues on the function object with the
      // ORIGINAL receiver, so inherited getters still see the instance.
      // 10.4.6.5 / Import Defer: a module namespace in the PROTOTYPE
      // chain still owns [[Get]], so `Object.create(ns)[key]` must call
      // GetModuleExportsList and trigger EvaluateSync
      // (evaluation-triggers/*-in-prototype.js).
      if o.ns_module.length() > 0 {
        return module_ns_get(rt, o.ns_module[0], key)
      }
      if o.kind == "FunctionShadow" {
        let sf = shadow_func_of(rt, cur)
        if sf >= 0 {
          return get_prop_accessor_receiver(rt, VFunc(sf), key, ov)
        }
      }
      // 10.1.8.1 + 10.5.8: an inherited accessor may live behind a
      // Proxy in the chain; entering its [[Get]] resolves the getter on
      // the leaf target (get-next / plainObjectProxy[0] families).
      if o.kind == "Proxy" {
        // 10.1.8.1 + 10.5.8: enter the Proxy's [[Get]] internal
        // method so an INNER Proxy's `get` trap is observed; flattening
        // to the leaf skipped it (get/trap-is-null-target-is-proxy.js
        // "Object.create(proxy).foo"). The Receiver stays the ORIGINAL
        // object (ov), otherwise an inherited getter behind a trap-less
        // Proxy sees `this === Proxy` (trap-is-undefined-receiver.js).
        return get_prop_accessor_receiver(rt, VObj(cur), key, ov)
      }
      if o.getters.contains(key) {
        let g = o.getters[key]
        if g >= 0 {
          return call_value(rt, ov, VFunc(g), [])
        }
        return Ok(VUndefined)
      }
      // 10.1.8.1: [[GetOwnProperty]] also returns DATA descriptors.
      // Stopping at the first own data property on the chain is what
      // makes %ArrayIteratorPrototype%[@@toStringTag] =
      // "Array Iterator" win over %Iterator.prototype%[@@toStringTag]
      // = "Iterator" (symbol-tag-*-builtin.js, 12 cases).
      match o.props.get(key) {
        Some(v) => return Ok(v)
        None => ()
      }
      cur = o.proto[0]
      hops = hops + 1
    }
  }
  Ok(get_value_prop(rt, ov, key))
}

///|
fn get_prop_accessor_receiver(
  rt : RT,
  ov : Value,
  key : String,
  receiver : Value,
) -> Result[Value, Flow] {
  // 10.4.5.6 [[Get]]: canonical integer indices bypass the ordinary
  // accessor resolution, so an inherited getter on the same key is never
  // called ("OrdinaryGet was called!" sentinel family).
  let (g_handled, g_val) = ta_exotic_get(rt, obj_id_of(ov), key)
  if g_handled {
    return Ok(g_val)
  }
  // 15.7 PrivateFieldGet: a private name resolves only on an object that
  // carries the class's brand. Anything else is a TypeError, not a
  // prototype-chain lookup returning undefined.
  if is_private_prop_key(key) &&
    object_has_private_brand(rt, ov, key_private_brand(key)) == false {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "Cannot read private member from a foreign object",
        ),
      ),
    )
  }
  if is_private_prop_key(key) && private_accessor_no_getter(rt, ov, key) {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "Cannot read private accessor without getter",
        ),
      ),
    )
  }
  // 15.7 / 10.1.8: accessor descriptors on a function object (static
  // private getters/setters live on the class constructor).
  match ov {
    VFunc(fid) =>
      if fid >= 0 && fid < rt.funcs.length() {
        let f = rt.funcs[fid]
        if f.getters.contains(key) || f.setters.contains(key) {
          if f.getters.contains(key) {
            let g = f.getters[key]
            if g >= 0 {
              return call_value(rt, receiver, VFunc(g), [])
            }
          }
          return Ok(VUndefined)
        }
        // 23.2.2 / 10.1.8: concrete TypedArray constructors inherit from
        // %TypedArray% (a function object), so an inherited accessor such
        // as get @@species must resolve through the [[Prototype]] chain
        // while the getter still runs with the ORIGINAL receiver.
        let mut cur = spec_get_prototype_of(rt, ov)
        let mut hops = 0
        while hops < 16 {
          match cur {
            VFunc(pid) =>
              if pid >= 0 && pid < rt.funcs.length() {
                let p = rt.funcs[pid]
                if p.getters.contains(key) || p.setters.contains(key) {
                  if p.getters.contains(key) {
                    let g = p.getters[key]
                    if g >= 0 {
                      return call_value(rt, receiver, VFunc(g), [])
                    }
                  }
                  return Ok(VUndefined)
                }
              } else {
                break
              }
            // 20.2.4.1/2: %Function.prototype% is a VObj arena object,
            // not a VFunc. Its shared %ThrowTypeError% accessor for
            // `caller` / `arguments` must still resolve for EVERY function
            // (strict functions, class methods, bound functions). Keep the
            // ORIGINAL receiver ov so the getter's `this` is correct.
            VObj(pid) =>
              if pid >= 0 && pid < rt.objs.length() {
                let o = rt.objs[pid]
                // 10.5.8.1: a Proxy anywhere on a function object's
                // [[Prototype]] chain still runs its "get" trap with the
                // ORIGINAL receiver (static super.prop lookups in
                // superPropProxies.js).
                if o.kind == "Proxy" {
                  return get_prop_accessor_receiver(rt, VObj(pid), key, receiver)
                }
                if o.getters.contains(key) || o.setters.contains(key) {
                  if o.getters.contains(key) {
                    let g = o.getters[key]
                    if g >= 0 {
                      return call_value(rt, receiver, VFunc(g), [])
                    }
                  }
                  return Ok(VUndefined)
                }
                // 10.1.8.1: an own data property shadows inherited accessors.
                if o.props.contains(key) {
                  break
                }
              } else {
                break
              }
            _ => break
          }
          cur = spec_get_prototype_of(rt, cur)
          hops = hops + 1
        }
      }
    _ => ()
  }
  let oid = obj_id_of(ov)
  // 10.5.8.1 [[Get]] ( P, Receiver ): a Proxy redirects the read to
  // the handler's "get" trap with (target, P, Receiver). Absent traps
  // fall back to the target's ordinary [[Get]] with the ORIGINAL
  // receiver, so getters on the target still see the Proxy.
  if oid >= 0 && oid < rt.objs.length() && rt.objs[oid].kind == "Proxy" {
    let target = proxy_target(rt, oid)
    match proxy_trap(rt, oid, "get") {
      Ok(Some(t)) => {
        let trap_result = match
          call_value(rt, proxy_handler(rt, oid), t, [
            target,
            proxy_key_value(key),
            receiver,
          ]) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        // 10.5.8 [[Get]] step 13: targetDesc =
        // ? target.[[GetOwnProperty]](P). Only an explicitly
        // non-configurable own descriptor can raise an invariant; using
        // the hidden flag record avoids allocating a descriptor object
        // on every Proxy get-trap read.
        let tid = obj_id_of(target)
        if spec_has_own_prop(rt, target, key) &&
          ch20_flag_at(ch20_flags_of(rt, target, key), 2) == false {
          let is_acc = ch20_is_accessor_mark(rt, target, key) ||
            (
              tid >= 0 &&
              tid < rt.objs.length() &&
              (
                rt.objs[tid].getters.contains(key) ||
                rt.objs[tid].setters.contains(key)
              )
            )
          if is_acc {
            // 13.b: non-configurable accessor with undefined [[Get]]
            // forces the trap result to be undefined.
            let g = if tid >= 0 &&
              tid < rt.objs.length() &&
              rt.objs[tid].getters.contains(key) {
              VFunc(rt.objs[tid].getters[key])
            } else {
              VUndefined
            }
            if g is VUndefined && (trap_result is VUndefined) == false {
              return Err(
                FThrow(
                  error_obj(
                    rt, "TypeError", "proxy get trap must report undefined for a non-configurable accessor with undefined getter",
                  ),
                ),
              )
            }
          } else if ch20_flag_at(ch20_flags_of(rt, target, key), 0) == false {
            // 13.a: non-configurable, non-writable data property.
            let v = get_value_prop(rt, target, key)
            if spec_same_value(trap_result, v) == false {
              return Err(
                FThrow(
                  error_obj(
                    rt, "TypeError", "proxy get trap must report the same value for a non-writable non-configurable data property",
                  ),
                ),
              )
            }
          }
        }
        return Ok(trap_result)
      }
      // 10.5.8.1 step 6.a: target.[[Get]](P, Receiver). Recurse through
      // get_prop_accessor so a Proxy target re-enters its own get-trap
      // lookup; a plain arena read (get_value_prop) only sees the Proxy
      // object's %Object.prototype% chain and loses Function.prototype
      // members such as `call` / `apply` / `bind`.
      Ok(None) => return get_prop_accessor_receiver(rt, target, key, receiver)
      Err(e) => return Err(e)
    }
  }
  // 10.4.6.5 [[Get]] on a module namespace: resolve the export live, with
  // a real Result channel so an uninitialized cyclic binding raises
  // ReferenceError instead of silently yielding undefined.
  if oid >= 0 && oid < rt.objs.length() && rt.objs[oid].ns_module.length() > 0 {
    return module_ns_get(rt, rt.objs[oid].ns_module[0], key)
  }
  // 10.1.8 [[Get]]: an accessor descriptor may live on any prototype in the
  // chain, and its getter must run with the ORIGINAL receiver. Looking only
  // at the receiver's own `getters` silently reduced inherited accessors
  // (DataView.prototype.buffer, %TypedArray%.prototype.byteLength, …) to
  // undefined — the exact failure behind whole test262 descriptor clusters.
  // 10.1.8.1: an own data property shadows an inherited accessor.
  // 10.1.8.1: an OWN accessor descriptor shadows every inherited
  // property. A setter-only own accessor makes Get return undefined; it
  // must NOT fall through to a getter on the prototype chain (that would
  // turn `Object.defineProperty(child, "value", {set(){}})` into a value
  // descriptor when the prototype happens to define a `value` getter).
  let own_is_accessor = oid >= 0 &&
    oid < rt.objs.length() &&
    (rt.objs[oid].getters.contains(key) || rt.objs[oid].setters.contains(key))
  if own_is_accessor {
    let o = rt.objs[oid]
    if o.getters.contains(key) {
      let g = o.getters[key]
      if g >= 0 {
        return call_value(rt, receiver, VFunc(g), [])
      }
    }
    return Ok(VUndefined)
  }
  // 10.1.8.1: Array's `length` is a VIRTUAL own data property derived from
  // the dense store + hidden length slot (array_length_of), so it never
  // appears in `props`. Counting it as own data is what stops OrdinaryGet
  // from walking into an inherited accessor when an Array's [[Prototype]]
  // is set to a TypedArray (whose %TypedArray%.prototype owns a `length`
  // getter that rightly rejects non-TypedArray receivers).
  let own_has_length = oid >= 0 &&
    oid < rt.objs.length() &&
    rt.objs[oid].kind == "Array" &&
    key == "length"
  let own_has_data = own_has_length ||
    (
      oid >= 0 &&
      oid < rt.objs.length() &&
      (rt.objs[oid].props.contains(key) || own_has_index_data(rt, ov, key))
    )
  if own_has_data == false {
    // 7.3.1 / 10.1.8.1: a primitive receiver has no own object record;
    // OrdinaryGet starts at its intrinsic prototype. Otherwise an
    // inherited getter such as get Symbol.prototype.description is
    // invisible and the read silently returns undefined.
    let mut cur = if oid < 0 {
      // 9.3 / 10.1.8.1: a primitive's intrinsic prototype belongs to
      // the RUNNING realm's Realm Record, not the main realm's.
      let kind = match ov {
        VSymbol(_) => "Symbol"
        VStr(_) => "String"
        VNum(_) => "Number"
        VBool(_) => "Boolean"
        VBigInt(_) => "BigInt"
        _ => ""
      }
      let rp = active_realm_proto(rt, kind)
      if rp >= 0 { rp } else { proto_of(rt, kind) }
    } else {
      oid
    }
    let mut hops = 0
    while cur >= 0 && cur < rt.objs.length() && hops < 64 {
      let o = rt.objs[cur]
      if o.kind == "FunctionShadow" {
        let sf = shadow_func_of(rt, cur)
        if sf >= 0 {
          return get_prop_accessor_receiver(rt, VFunc(sf), key, receiver)
        }
      }
      // 10.1.8.1 + 10.5.8: an inherited accessor may live behind a
      // Proxy in the chain; entering its [[Get]] resolves the getter on
      // the leaf target (get-next / plainObjectProxy[0] families).
      if o.kind == "Proxy" {
        // 10.1.8.1 + 10.5.8: enter the Proxy's [[Get]] internal
        // method so an INNER Proxy's `get` trap is observed; flattening
        // to the leaf skipped it (get/trap-is-null-target-is-proxy.js
        // "Object.create(proxy).foo").
        return get_prop_accessor_receiver(rt, VObj(cur), key, receiver)
      }
      if o.getters.contains(key) {
        let g = o.getters[key]
        if g >= 0 {
          return call_value(rt, receiver, VFunc(g), [])
        }
        return Ok(VUndefined)
      }
      // 10.1.8.1: [[GetOwnProperty]] also returns DATA descriptors.
      // Stopping at the first own data property on the chain is what
      // makes %ArrayIteratorPrototype%[@@toStringTag] =
      // "Array Iterator" win over %Iterator.prototype%[@@toStringTag]
      // = "Iterator" (symbol-tag-*-builtin.js, 12 cases).
      match o.props.get(key) {
        Some(v) => return Ok(v)
        None => ()
      }
      cur = o.proto[0]
      hops = hops + 1
    }
  }
  Ok(get_value_prop(rt, ov, key))
}

///|

///|
/// 15.7 PrivateFieldAdd / PrivateSet over the receiver's arena record.
/// Setter-kind private elements live on the prototype (or constructor for
/// static elements); field-kind elements live on the receiver itself.
/// Ordinary [[Set]] semantics (Proxy "set" traps, chain projection,
/// non-writable descriptor checks) do not apply.
/// 15.7 PrivateSet: assignment to a Private Name writes an EXISTING
/// element. Unlike PrivateFieldAdd it never installs a new field or
/// accessor, and a missing element is a TypeError. Distinguishing the two
/// is what makes `y = this.#x = 1; #x;` throw before `#x` is defined
/// (privatefieldset-typeerror-1.js) while `this.#x = 1` after the field
/// definition still writes normally.
fn private_element_assign(
  rt : RT,
  ov : Value,
  key : String,
  v : Value,
) -> Result[Unit, Flow] {
  if object_has_private_brand(rt, ov, key_private_brand(key)) == false {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "Cannot write private member on a foreign object",
        ),
      ),
    )
  }
  // 15.7 PrivateSet: PrivateElementFind walks the receiver's private-element
  // chain. Field-kind elements live on the receiver itself; accessor-kind
  // elements (private setters/getters) are installed on the class prototype
  // or the constructor for static ones. Only the existing element is used —
  // unlike PrivateFieldAdd, a missing element is a TypeError.
  let mut cur = ov
  let mut hops = 0
  let mut is_first = true
  while hops < 64 {
    match cur {
      VObj(id) =>
        if id >= 0 && id < rt.objs.length() {
          let o = rt.objs[id]
          if o.setters.contains(key) {
            let sid = o.setters[key]
            if sid >= 0 {
              let _ = match call_value(rt, ov, VFunc(sid), [v]) {
                Ok(x) => x
                Err(e) => return Err(e)
              }
            }
            return Ok(())
          }
          if o.getters.contains(key) {
            return Err(
              FThrow(
                error_obj(
                  rt, "TypeError", "Cannot set a getter-only private accessor",
                ),
              ),
            )
          }
          if is_first && o.props.contains(key) {
            // 15.7 PrivateSet: a ~method~ private element is
            // non-writable; writing it is a TypeError even in sloppy
            // code. Mirror the VFunc (static private method) branch.
            if ch20_flag_at(ch20_flags_of(rt, VObj(id), key), 0) == false {
              return Err(
                FThrow(
                  error_obj(rt, "TypeError", "private method is not writable"),
                ),
              )
            }
            o.props[key] = v
            return Ok(())
          }
        } else {
          break
        }
      VFunc(fid) =>
        if fid >= 0 && fid < rt.funcs.length() {
          let f = rt.funcs[fid]
          if f.setters.contains(key) {
            let sid = f.setters[key]
            if sid >= 0 {
              let _ = match call_value(rt, ov, VFunc(sid), [v]) {
                Ok(x) => x
                Err(e) => return Err(e)
              }
            }
            return Ok(())
          }
          if f.getters.contains(key) {
            return Err(
              FThrow(
                error_obj(
                  rt, "TypeError", "Cannot set a getter-only private accessor",
                ),
              ),
            )
          }
          if is_first && f.props.contains(key) {
            // 15.7 PrivateSet / lumen set_private_member: a ~method~
            // private element is non-writable; writing it is a TypeError
            // even in sloppy code (never a silent no-op).
            if ch20_flag_at(ch20_flags_of(rt, VFunc(fid), key), 0) == false {
              return Err(
                FThrow(
                  error_obj(rt, "TypeError", "private method is not writable"),
                ),
              )
            }
            f.props[key] = v
            return Ok(())
          }
        } else {
          break
        }
      _ => break
    }
    cur = match cur {
      VObj(pid) =>
        if pid >= 0 && pid < rt.objs.length() && rt.objs[pid].kind == "Proxy" {
          spec_get_prototype_of(rt, proxy_target(rt, pid))
        } else {
          spec_get_prototype_of(rt, cur)
        }
      _ => spec_get_prototype_of(rt, cur)
    }
    hops = hops + 1
    is_first = false
  }
  Err(
    FThrow(
      error_obj(
        rt, "TypeError", "Cannot write private member before initialization",
      ),
    ),
  )
}

///|
fn private_element_set(
  rt : RT,
  ov : Value,
  key : String,
  v : Value,
) -> Result[Unit, Flow] {
  // 15.7.14 / PrivateFieldAdd step 1: installing a private element on a
  // non-extensible receiver is a TypeError, even though the object already
  // carries the class's brand (private-class-field-on-nonextensible-objects).
  let nonext = match ov {
    VObj(id) =>
      id >= 0 && id < rt.objs.length() && rt.objs[id].extensible[0] == false
    VFunc(fid) =>
      fid >= 0 && fid < rt.funcs.length() &&
      rt.funcs[fid].extensible[0] == false
    _ => false
  }
  if nonext {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "Cannot add private field to a non-extensible object",
        ),
      ),
    )
  }
  let mut cur = ov
  let mut hops = 0
  let mut is_first = true
  while hops < 64 {
    match cur {
      VObj(id) =>
        if id >= 0 && id < rt.objs.length() {
          let o = rt.objs[id]
          if o.setters.contains(key) {
            let s = o.setters[key]
            if s >= 0 {
              let _ = match call_value(rt, ov, VFunc(s), [v]) {
                Ok(__jsmb_x) => __jsmb_x
                Err(__jsmb_e) => return Err(__jsmb_e)
              }
            }
            return Ok(())
          }
          if o.getters.contains(key) {
            return Err(
              FThrow(
                error_obj(
                  rt, "TypeError", "Cannot set a getter-only private accessor",
                ),
              ),
            )
          }
          if is_first && o.props.contains(key) {
            o.props[key] = v
            return Ok(())
          }
        } else {
          break
        }
      VFunc(fid) =>
        if fid >= 0 && fid < rt.funcs.length() {
          let f = rt.funcs[fid]
          if f.setters.contains(key) {
            let s = f.setters[key]
            if s >= 0 {
              let _ = match call_value(rt, ov, VFunc(s), [v]) {
                Ok(__jsmb_x) => __jsmb_x
                Err(__jsmb_e) => return Err(__jsmb_e)
              }
            }
            return Ok(())
          }
          if f.getters.contains(key) {
            return Err(
              FThrow(
                error_obj(
                  rt, "TypeError", "Cannot set a getter-only private accessor",
                ),
              ),
            )
          }
          if is_first && f.props.contains(key) {
            f.props[key] = v
            return Ok(())
          }
        } else {
          break
        }
      _ => break
    }
    cur = match cur {
      VObj(pid) =>
        if pid >= 0 && pid < rt.objs.length() && rt.objs[pid].kind == "Proxy" {
          spec_get_prototype_of(rt, proxy_target(rt, pid))
        } else {
          spec_get_prototype_of(rt, cur)
        }
      _ => spec_get_prototype_of(rt, cur)
    }
    hops = hops + 1
    is_first = false
  }
  // PrivateFieldAdd: install the field-kind element on the receiver.
  match ov {
    VObj(id) =>
      if id >= 0 && id < rt.objs.length() {
        rt.objs[id].props[key] = v
      }
    VFunc(fid) =>
      if fid >= 0 && fid < rt.funcs.length() {
        rt.funcs[fid].props[key] = v
      }
    _ => ()
  }
  Ok(())
}

///|
/// 15.7.14 ClassFieldDefinitionEvaluation: an instance field is
/// installed with DefinePropertyOrThrow(receiver, key, { value,
/// writable:true, enumerable:true, configurable:true }). It is NOT an
/// OrdinarySet, so an inherited setter does not run
/// (public-class-field-initialization-on-super-class-with-setter.js),
/// while a Proxy receiver still observes its defineProperty trap
/// (class-field-is-observable-by-proxy.js).
fn define_field_prop(
  rt : RT,
  recv : Value,
  key : String,
  v : Value,
) -> Result[Value, Flow] {
  let oid = obj_id_of(recv)
  if oid >= 0 && oid < rt.objs.length() && rt.objs[oid].kind == "Proxy" {
    let did = new_obj(rt, "Object", proto_of(rt, "Object"))
    set_prop(rt, did, "value", v)
    set_prop(rt, did, "writable", VBool(true))
    set_prop(rt, did, "enumerable", VBool(true))
    set_prop(rt, did, "configurable", VBool(true))
    match proxy_reflect_dispatch(
      rt, "defineProperty", recv, key, [
        recv, proxy_key_value(key), VObj(did),
      ],
    ) {
      Ok(Some(VBool(b))) =>
        if b {
          return Ok(v)
        } else {
          return Err(
            FThrow(
              error_obj(
                rt, "TypeError", "proxy defineProperty trap returned false",
              ),
            ),
          )
        }
      Ok(Some(_)) => return Ok(v)
      Ok(None) => ()
      Err(e) => return Err(e)
    }
  }
  let d = ch20_make_desc(rt, v, true, true, true)
  let target = if oid >= 0 &&
    oid < rt.objs.length() &&
    rt.objs[oid].kind == "Proxy" {
    proxy_chain_leaf(rt, oid)
  } else {
    recv
  }
  match ch20_define_prop(rt, target, key, d, false) {
    Ok(_) => Ok(v)
    Err(e) => Err(e)
  }
}

///|
fn set_prop_accessor(
  rt : RT,
  ov : Value,
  key : String,
  v : Value,
) -> Result[Unit, Flow] {
  // 10.4.6.6 [[Set]]: a Module Namespace Exotic Object returns false
  // immediately. Import Defer's GetModuleExportsList is reached through
  // `spec_has_own_prop` -> module_ns_has below, so an ordinary walk here
  // would EVALUATE the deferred module on `ns.x = ...`
  // (evaluation-triggers/ignore-set-string-*). Strict PutValue surfaces
  // the false as a TypeError; non-strict silently ignores it.
  let ns_id = obj_id_of(ov)
  if ns_id >= 0 && ns_id < rt.objs.length() &&
    rt.objs[ns_id].ns_module.length() > 0 {
    if is_strict(rt) {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Cannot assign to read only property '" + key + "'",
          ),
        ),
      )
    }
    return Ok(())
  }
  // 10.1.9 [[Set]] fast path for the hot dense-array index write
  // (`a[i] = v` inside a generated conformance loop). The general path
  // resolves the prototype chain and property flags on EVERY write; when
  // the receiver is an ordinary Array whose own and inherited slots have
  // no accessor for this index, all of that resolves to an ordinary
  // DefineOwnProperty, which `set_prop` already implements.
  let fast_id = obj_id_of(ov)
  // 10.4.2.2 ArraySetLength at the PutValue -> [[Set]] boundary.
  // value.mbt::set_prop validates "length" with the non-checked
  // spec_to_integer_or_infinity projection and silently RETURNS on an
  // invalid length, so `[].length = 4294967296` threw nothing and a
  // throwing valueOf was swallowed (15.4.5.1-3.d-*.js,
  // S15.4.5.1_A1.1_T*.js, S15.4.5.1_A1.3_T2.js).
  // Steps 3-4 are TWO observable ToPrimitive(number) conversions; step 5
  // SameValueZero(ToUint32(v), ToNumber(v)) false -> RangeError.
  if key == "length" &&
    fast_id >= 0 &&
    fast_id < rt.objs.length() &&
    rt.objs[fast_id].kind == "Array" &&
    rt.objs[fast_id].props.contains(char_of(0) + "arguments") == false {
    let n1 = match to_number_checked(v, rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let u = binop_uint32(n1)
    let n2 = match to_number_checked(v, rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if u != n2 {
      return Err(FThrow(error_obj(rt, "RangeError", "Invalid array length")))
    }
    // OrdinarySetWithOwnDescriptor: an own non-writable "length"
    // rejects the write; strict PutValue surfaces TypeError.
    if ch20_flag_at(ch20_flags_of(rt, ov, "length"), 0) == false {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Cannot assign to read only property 'length'",
          ),
        ),
      )
    }
    // VNum(u) has no hooks, so set_prop's own ToNumber pass is
    // unobservable and the conversion count stays at two.
    set_prop(rt, fast_id, "length", VNum(u))
    return Ok(())
  }
  // 10.4.5.5 [[Set]]: for an Integer-Indexed exotic object a canonical
  // numeric index goes straight to IntegerIndexedElementSet and returns
  // true, regardless of any accessor with the same key on the prototype
  // chain. The ordinary [[Set]] resolution below would observe that setter
  // (e.g. Object.defineProperty(TypedArray.prototype, "0", {set}) and
  // testTypedArray.js's internal Uint8Array copies would call it).
  let (s_handled, s_ok) = match ta_exotic_set(rt, fast_id, key, v) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if s_handled {
    // A soft failure (canonical key out of bounds, or a canonical index
    // over an immutable ArrayBuffer) is a silent no-op in sloppy
    // assignment code; strict-mode PutValue must surface TypeError.
    // put_value's non-proxy branch calls this function directly and has
    // no Bool channel, so consult the interpreter's strict state here.
    if s_ok == false {
      if rt.strict.length() > 0 && rt.strict[0] {
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "Cannot assign to read only property '" + key + "'",
            ),
          ),
        )
      }
      return Ok(())
    }
    return Ok(())
  }
  // 10.4.5.5: an Integer-Indexed exotic object IN THE PROTOTYPE CHAIN is
  // reached by OrdinarySet's `parent.[[Set]](P, V, Receiver)` step, with
  // the ORIGINAL receiver still `ov`. The ordinary walk below would instead
  // observe an accessor with the same key on %TypedArray%.prototype and
  // call it ("<n> setter should be unreachable!").
  // 10.1.9 OrdinarySet: the RECEIVER's own descriptor wins before any
  // parent.[[Set]] is reached. A receiver created with
  // Object.create(ta, { "2": {writable:true}, "3": {writable:true} })
  // must accept writes to those own indices even though `ta` (an
  // immutable-backed TypedArray) sits on its prototype chain
  // (immutable-buffer-key-is-canonical-prototype-chain-strict.js
  // "overrideEntries"). Only an ABSENT own descriptor reaches the
  // integer-indexed parent below.
  if fast_id >= 0 &&
    fast_id < rt.objs.length() &&
    spec_has_own_prop(rt, ov, key) == false {
    let mut cur0 = rt.objs[fast_id].proto[0]
    let mut h0 = 0
    while cur0 >= 0 && cur0 < rt.objs.length() && h0 < 64 {
      if ta_is_instance(rt, cur0) {
        let (canon0, idx0) = ta_canonical_index(key)
        if canon0 {
          // 10.4.5.5 step 1.b.ii (Immutable-ArrayBuffer proposal):
          // a canonical numeric string key returns FALSE immediately
          // when the viewed buffer is immutable — BEFORE the
          // IsValidIntegerIndex / SameValue branches. The TA here sits
          // in the receiver's prototype chain (Object.create(ta)),
          // so ta_internal_set's own check is not reached
          // (immutable-buffer-key-is-canonical-prototype-chain-strict.js).
          let bid0 = match get_prop(rt, cur0, "_buf") {
            VNum(d) => d.to_int()
            _ => -1
          }
          if ab_is_immutable(rt, bid0) {
            if is_strict(rt) {
              return Err(
                FThrow(
                  error_obj(
                    rt,
                    "TypeError",
                    "Cannot assign to read only property '" + key + "'",
                  ),
                ),
              )
            }
            return Ok(())
          }
          // step 2.b.ii: out-of-range canonical index is a successful
          // no-op; value must NOT be coerced.
          if ta_valid_index(rt, cur0, idx0) == false {
            return Ok(())
          }
          // step 3: OrdinarySet(O, P, V, Receiver=ov).
          let ok0 = match ta_ordinary_set(rt, VObj(cur0), key, v, ov) {
            Ok(x) => x
            Err(e) => return Err(e)
          }
          if ok0 == false && is_strict(rt) {
            return Err(
              FThrow(
                error_obj(
                  rt,
                  "TypeError",
                  "Cannot assign to read only property '" + key + "'",
                ),
              ),
            )
          }
          return Ok(())
        }
        h0 = 64
      } else {
        cur0 = rt.objs[cur0].proto[0]
        h0 = h0 + 1
      }
    }
  }
  if fast_id >= 0 &&
    fast_id < rt.objs.length() &&
    rt.objs[fast_id].kind == "Array" &&
    is_index_key(key) >= 0 {
    let fo = rt.objs[fast_id]
    let proto_id = fo.proto[0]
    // 10.1.9 OrdinarySet walks the WHOLE prototype chain; a setter (or a
    // Proxy internal method, or a non-writable data property) on
    // Object.prototype is just as observable as one on Array.prototype.
    // Checking only the immediate prototype let the dense fast path
    // bypass the inherited '2' setter in
    // Array/prototype/sort/precise-prototype-accessors.js.
    let mut proto_clean = true
    let mut cur = proto_id
    let mut hops = 0
    while cur >= 0 &&
      cur < rt.objs.length() &&
      hops < 64 &&
      proto_clean {
      let po = rt.objs[cur]
      if po.kind == "Proxy" ||
        po.getters.contains(key) ||
        po.setters.contains(key) {
        proto_clean = false
      } else if po.props.contains(key) &&
        ch20_flag_at(ch20_flags_of(rt, VObj(cur), key), 0) == false {
        proto_clean = false
      }
      cur = po.proto[0]
      hops = hops + 1
    }
    // 10.1.9 [[Set]]: the receiver's own non-writable data property
    // rejects the write (strict: TypeError, sloppy: silent). The fast path
    // must mirror that invariant instead of calling set_prop directly.
    let own_writable = ch20_flag_at(ch20_flags_of(rt, ov, key), 0)
    // 10.1.9.2 OrdinarySetWithOwnDescriptor step 2.e: an ABSENT own
    // descriptor on a non-extensible receiver makes CreateDataProperty
    // return false (strict: TypeError). The fast path must not bypass
    // that check — set-index-non-extensible-strict.js freezes the array
    // with Object.preventExtensions and assigns a fresh index.
    let extensible_ok = spec_is_extensible(rt, ov) ||
      spec_has_own_prop(rt, ov, key)
    if fo.getters.contains(key) == false &&
      fo.setters.contains(key) == false &&
      proto_clean &&
      own_writable &&
      extensible_ok {
      set_prop(rt, fast_id, key, v)
      return Ok(())
    }
  }
  // 15.7 PrivateFieldSet: same brand check as PrivateFieldGet; field
  // initializers run on a freshly branded instance, so they pass.
  if is_private_prop_key(key) &&
    object_has_private_brand(rt, ov, key_private_brand(key)) == false {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "Cannot write private member on a foreign object",
        ),
      ),
    )
  }
  // 15.7 PrivateFieldAdd / PrivateSet: a Private Name is never an
  // ordinary [[Set]]. Writing through a Proxy receiver must not project
  // onto [[ProxyTarget]] or invoke a "set" trap; the element belongs to
  // the receiver's own [[PrivateElements]].
  if is_private_prop_key(key) {
    return private_element_set(rt, ov, key, v)
  }
  // 15.7: static private setters (and getter-only rejection) on a
  // function object.
  match ov {
    VFunc(fid) =>
      if fid >= 0 && fid < rt.funcs.length() {
        let f = rt.funcs[fid]
        if f.setters.contains(key) {
          let s = f.setters[key]
          if s >= 0 {
            let _ = match call_value(rt, ov, VFunc(s), [v]) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
          }
          return Ok(())
        }
        if f.getters.contains(key) {
          return Err(
            FThrow(
              error_obj(
                rt, "TypeError", "Cannot set a getter-only private accessor",
              ),
            ),
          )
        }
      }
    _ => ()
  }
  // 10.1.9 [[Set]] / 20.2.4.1/2: a VFunc receiver's [[Prototype]] is
  // %Function.prototype% (a VObj arena object). The generic chain walk
  // below starts at obj_id_of(ov) == -1 for a VFunc and never reaches the
  // shared %ThrowTypeError% setter for `caller` / `arguments`, so
  // `strictFn.caller = 41` silently created an own property instead of
  // throwing. Mirror get_prop_accessor's VFunc/VObj chain handling.
  match ov {
    VFunc(fid) =>
      if fid >= 0 && fid < rt.funcs.length() {
        let f = rt.funcs[fid]
        if f.props.contains(key) == false {
          let mut cur = spec_get_prototype_of(rt, ov)
          let mut hops = 0
          while hops < 16 {
            match cur {
              VFunc(pid) =>
                if pid >= 0 && pid < rt.funcs.length() {
                  let p = rt.funcs[pid]
                  if p.setters.contains(key) {
                    let s = p.setters[key]
                    if s >= 0 {
                      let _ = match call_value(rt, ov, VFunc(s), [v]) {
                        Ok(__jsmb_v) => __jsmb_v
                        Err(__jsmb_e) => return Err(__jsmb_e)
                      }
                    }
                    return Ok(())
                  }
                  if p.getters.contains(key) {
                    break
                  }
                } else {
                  break
                }
              VObj(pid) =>
                if pid >= 0 && pid < rt.objs.length() {
                  let o = rt.objs[pid]
                  if o.setters.contains(key) {
                    let s = o.setters[key]
                    if s >= 0 {
                      let _ = match call_value(rt, ov, VFunc(s), [v]) {
                        Ok(__jsmb_v) => __jsmb_v
                        Err(__jsmb_e) => return Err(__jsmb_e)
                      }
                    }
                    return Ok(())
                  }
                  if o.getters.contains(key) {
                    if is_strict(rt) {
                      return Err(
                        FThrow(
                          error_obj(
                            rt,
                            "TypeError",
                            "Cannot set property " +
                            key +
                            " of #<Object> which has only a getter",
                          ),
                        ),
                      )
                    }
                    return Ok(())
                  }
                  if o.props.contains(key) {
                    break
                  }
                } else {
                  break
                }
              _ => break
            }
            cur = spec_get_prototype_of(rt, cur)
            hops = hops + 1
          }
        }
      }
    _ => ()
  }
  let oid = obj_id_of(ov)
  // 10.5.9 / 10.1.9: when the Receiver is a Proxy whose whole chain has
  // no `set` trap, OrdinarySet's O is the innermost leaf while Receiver
  // stays `ov`. Only the LOOKUP origin changes; setter `this`, the
  // write projection (proxy_chain_leaf at the tail) and strictness keep
  // the original receiver.
  let is_proxy_receiver = oid >= 0 &&
    oid < rt.objs.length() &&
    rt.objs[oid].kind == "Proxy"
  let leaf_v = if is_proxy_receiver { proxy_chain_leaf(rt, oid) } else { ov }
  let lookup_id = obj_id_of(leaf_v)
  // 10.4.6.6 [[Set]]: a namespace's [[Set]] returns false. PutValue then
  // converts that false into a TypeError ONLY in strict code; sloppy script
  // assignments silently fail (await-ns-set-no-strict.js).
  if oid >= 0 && oid < rt.objs.length() && rt.objs[oid].ns_module.length() > 0 {
    if is_strict(rt) {
      return Err(
        FThrow(
          error_obj(
            rt,
            "TypeError",
            "Cannot assign to read only property '" +
            key +
            "' of module namespace",
          ),
        ),
      )
    }
    return Ok(())
  }
  // 10.1.9 [[Set]]: an inherited accessor's setter is invoked with the
  // original receiver. Own data properties still take precedence: only walk
  // the chain when the receiver has no own property of this key.
  let own_has_data = lookup_id >= 0 &&
    lookup_id < rt.objs.length() &&
    (
      rt.objs[lookup_id].props.contains(key) ||
      own_has_index_data(rt, leaf_v, key) ||
      // 10.4.4: an arguments exotic owns an ordinary "length" data
      // property (stored in a hidden slot by set_prop). Without this the
      // chain walk reaches an inherited Object.prototype.length setter
      // (10.6-7-1.js "data" must stay "data").
      (key == "length" &&
        rt.objs[lookup_id].props.contains(char_of(0) + "arguments") &&
        rt.objs[lookup_id].props.contains(char_of(0) + "args_len_deleted") ==
          false)
    ) &&
    rt.objs[lookup_id].getters.contains(key) == false &&
    rt.objs[lookup_id].setters.contains(key) == false
  if own_has_data == false {
    let mut cur = lookup_id
    let mut hops = 0
    while cur >= 0 && cur < rt.objs.length() && hops < 64 {
      let o = rt.objs[cur]
      // 10.1.9.2 step 2.b.i -> 10.5.9 [[Set]]: a Proxy on the
      // prototype chain owns a set trap that must run with the ORIGINAL
      // receiver (ov), not with the parent. proxy_reflect_trap is the
      // checked boundary (handler as `this`, Err propagation, ToBoolean).
      if o.kind == "Proxy" {
        let pargs : Array[Value] = [VObj(cur), VUndefined, v, ov]
        match proxy_reflect_trap(rt, cur, "set", VObj(cur), key, pargs) {
          Ok(Some(r3)) => {
            if to_boolean(r3, rt) == false && is_strict(rt) {
              return Err(
                FThrow(
                  error_obj(
                    rt,
                    "TypeError",
                    "Cannot assign to read only property '" + key + "'",
                  ),
                ),
              )
            }
            return Ok(())
          }
          Ok(None) => {
            // 10.5.9 step 7: NO `set` trap anywhere in the Proxy chain
            // -> target.[[Set]](P, V, Receiver=ov). proxy_reflect_trap
            // replaced pargs[0] with the innermost leaf; ta_internal_set
            // continues OrdinarySet from there with the ORIGINAL receiver,
            // so an inherited setter sees `ov` as this
            // (Proxy/set/trap-is-null-receiver.js second assertion).
            // Falling through to `cur = o.proto` instead walked the
            // Proxy's (usually empty) prototype and created a stray own
            // data property on the receiver.
            let ok = match ta_internal_set(rt, pargs[0], key, v, ov) {
              Ok(x) => x
              Err(e) => return Err(e)
            }
            if ok == false && is_strict(rt) {
              return Err(
                FThrow(
                  error_obj(
                    rt,
                    "TypeError",
                    "Cannot assign to read only property '" + key + "'",
                  ),
                ),
              )
            }
            return Ok(())
          }
          Err(e) => return Err(e)
        }
      }
      if o.setters.contains(key) {
        let s = o.setters[key]
        if s >= 0 {
          let _ = match call_value(rt, ov, VFunc(s), [v]) {
            Ok(__jsmb_v) => __jsmb_v
            Err(__jsmb_e) => return Err(__jsmb_e)
          }
        }
        return Ok(())
      }
      // 10.1.9.2 OrdinarySetWithOwnDescriptor step 4.d: an accessor
      // descriptor whose [[Set]] is undefined REJECTS the write; it must
      // not fall through to the receiver's [[DefineOwnProperty]]. Otherwise
      // `verifyNotWritable(/x/, "global", ...)` succeeds in writing an own
      // data property over the inherited non-writable RegExp accessor.
      if o.getters.contains(key) {
        if is_strict(rt) {
          return Err(
            FThrow(
              error_obj(
                rt,
                "TypeError",
                "Cannot set property " +
                key +
                " of #<Object> which has only a getter",
              ),
            ),
          )
        }
        return Ok(())
      }
      cur = o.proto[0]
      hops = hops + 1
    }
  }
  // 10.1.9 [[Set]]: a non-writable data property on the receiver or on
  // its prototype chain rejects the write. Strict code raises TypeError,
  // sloppy PutValue silently ignores it. propertyHelper.js isWritable()
  // deliberately probes this with an assignment and a revert, so the old
  // unconditional `set_value_prop` invalidated every descriptor assertion
  // on a built-in function's `length` / `name`.
  let mut non_writable = false
  if spec_has_own_prop(rt, leaf_v, key) {
    non_writable = ch20_flag_at(ch20_flags_of(rt, leaf_v, key), 0) == false
  } else {
    let mut cur2 = lookup_id
    let mut hops2 = 0
    while cur2 >= 0 &&
          cur2 < rt.objs.length() &&
          hops2 < 64 &&
          non_writable == false {
      let o2 = rt.objs[cur2]
      if o2.props.contains(key) &&
        o2.getters.contains(key) == false &&
        o2.setters.contains(key) == false {
        non_writable = ch20_flag_at(ch20_flags_of(rt, VObj(cur2), key), 0) ==
          false
      }
      cur2 = o2.proto[0]
      hops2 = hops2 + 1
    }
  }
  if non_writable {
    if is_strict(rt) {
      return Err(
        FThrow(
          error_obj(
            rt,
            "TypeError",
            "Cannot assign to read only property '" + key + "'",
          ),
        ),
      )
    }
    return Ok(())
  }
  // 10.5.9 step 3 / 10.5.6: when target.[[Set]] reaches the Receiver's
  // [[DefineOwnProperty]] and the Receiver is a Proxy, the write projects
  // onto [[ProxyTarget]] (the absent defineProperty trap fallback).
  // 10.5.9 [[Set]] / 10.1.9.2: OrdinarySet's final step is
  // Receiver.[[DefineOwnProperty]]. When the Receiver is a Proxy that
  // owns a defineProperty trap, it MUST observe the descriptor — field
  // initializers on a Proxy-returning base constructor rely on it
  // (class-field-is-observable-by-proxy.js). Without this the write was
  // flattened onto [[ProxyTarget]] and the trap log stayed empty.
  if is_proxy_receiver {
    let did = new_obj(rt, "Object", proto_of(rt, "Object"))
    set_prop(rt, did, "value", v)
    if own_has_data == false {
      set_prop(rt, did, "writable", VBool(true))
      set_prop(rt, did, "enumerable", VBool(true))
      set_prop(rt, did, "configurable", VBool(true))
    }
    match proxy_reflect_dispatch(
      rt, "defineProperty", ov, key, [
        ov, proxy_key_value(key), VObj(did),
      ],
    ) {
      Ok(Some(VBool(b))) => {
        if b == false && is_strict(rt) {
          return Err(
            FThrow(
              error_obj(
                rt, "TypeError", "proxy defineProperty trap returned false",
              ),
            ),
          )
        }
        return Ok(())
      }
      Ok(Some(_)) => return Ok(())
      Ok(None) => ()
      Err(e) => return Err(e)
    }
  }
  let write_v = if oid >= 0 &&
    oid < rt.objs.length() &&
    rt.objs[oid].kind == "Proxy" {
    proxy_chain_leaf(rt, oid)
  } else {
    ov
  }
  // 10.1.9.2 last step: CreateDataProperty(Receiver, P, V) returns false
  // for a non-extensible receiver. Strict PutValue must surface TypeError
  // (11.13.2-45-s.js .. 11.13.2-55-s.js [strict]); sloppy silently ignores.
  let receiver_has_slot = match write_v {
    VFunc(_) => true
    _ => obj_id_of(write_v) >= 0
  }
  if receiver_has_slot &&
    spec_has_own_prop(rt, write_v, key) == false &&
    spec_is_extensible(rt, write_v) == false {
    if is_strict(rt) {
      return Err(
        FThrow(
          error_obj(
            rt,
            "TypeError",
            "Cannot add property " + key + ", object is not extensible",
          ),
        ),
      )
    }
    return Ok(())
  }
  set_value_prop(rt, write_v, key, v)
  Ok(())
}

///|
fn bind_params(
  rt : RT,
  env : Int32,
  params : Array[Param],
  args : Array[Value],
) -> Result[Unit, Flow] {
  // 9.2.12 FunctionDeclarationInstantiation step 27-28: when the
  // formal list contains parameter expressions, every BoundName is
  // created (uninitialized) in the parameter environment BEFORE any
  // IteratorBindingInitialization, so `(x = x) => ...` hits the TDZ.
  let mut has_expr = false
  let mut pi = 0
  while pi < params.length() {
    match params[pi] {
      PSimple(_) | PRest(_) => ()
      _ => has_expr = true
    }
    pi = pi + 1
  }
  let tdz_names : Array[String] = []
  if has_expr {
    let mut q = 0
    while q < params.length() {
      match params[q] {
        PSimple(n) | PDefault(n, _) | PRest(n) => tdz_names.push(n)
        PPattern(pat) | PPatternDefault(pat, _) | PRestPattern(pat) => {
          let ns = spec_bound_names(pat)
          let mut z = 0
          while z < ns.length() {
            tdz_names.push(ns[z])
            z = z + 1
          }
        }
      }
      q = q + 1
    }
    let mut t = 0
    while t < tdz_names.length() {
      rt.envs[env].uninit[tdz_names[t]] = true
      t = t + 1
    }
  }
  let mut ai = 0
  let mut i = 0
  while i < params.length() {
    // Names bound by THIS formal leave the TDZ as soon as its
    // BindingInitialization completes.
    let now_names : Array[String] = []
    match params[i] {
      PSimple(n) | PDefault(n, _) | PRest(n) => now_names.push(n)
      PPattern(pat) | PPatternDefault(pat, _) | PRestPattern(pat) => {
        let ns = spec_bound_names(pat)
        let mut z = 0
        while z < ns.length() {
          now_names.push(ns[z])
          z = z + 1
        }
      }
    }
    match params[i] {
      PSimple(n) => {
        let v = if ai < args.length() { args[ai] } else { VUndefined }
        env_initialize_binding(rt, env, n, v)
        ai = ai + 1
      }
      PDefault(n, d) => {
        let mut v = if ai < args.length() { args[ai] } else { VUndefined }
        if v is VUndefined {
          v = match result_of_comp(eval_expr(rt, env, VUndefined, d)) {
            Ok(__jsmb_v) => __jsmb_v
            Err(__jsmb_e) => return Err(__jsmb_e)
          }
        }
        env_initialize_binding(rt, env, n, v)
        ai = ai + 1
      }
      PRest(n) => {
        let tail : Array[Value] = []
        let mut j = ai
        while j < args.length() {
          tail.push(args[j])
          j = j + 1
        }
        env_initialize_binding(rt, env, n, make_array(rt, tail))
        ai = args.length()
      }
      // 8.6.2 BindingInitialization: a destructuring formal parameter binds
      // the corresponding argument through the SAME bind_pattern used by
      // let/const declarations, so iterators, defaults, holes and rest
      // patterns behave identically in both positions.
      PPattern(pat) => {
        let v = if ai < args.length() { args[ai] } else { VUndefined }
        let _ = match bind_pattern(rt, env, env, pat, v) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        ai = ai + 1
      }
      PPatternDefault(pat, d) => {
        let mut v = if ai < args.length() { args[ai] } else { VUndefined }
        if v is VUndefined {
          v = match result_of_comp(eval_expr(rt, env, VUndefined, d)) {
            Ok(__jsmb_v) => __jsmb_v
            Err(__jsmb_e) => return Err(__jsmb_e)
          }
        }
        let _ = match bind_pattern(rt, env, env, pat, v) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        ai = ai + 1
      }
      PRestPattern(pat) => {
        let tail : Array[Value] = []
        let mut j = ai
        while j < args.length() {
          tail.push(args[j])
          j = j + 1
        }
        let _ = match bind_pattern(rt, env, env, pat, make_array(rt, tail)) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        ai = args.length()
      }
    }
    if has_expr {
      let mut c = 0
      while c < now_names.length() {
        env_clear_tdz_name(rt, env, now_names[c])
        c = c + 1
      }
    }
    i = i + 1
  }
  Ok(())
}

///|
/// 8.6.2.1 / 9.4.2: for a VAR-scoped BindingPattern every BindingIdentifier
/// is resolved with ResolveBinding from the RUNNING execution context's
/// LexicalEnvironment before the property Get / default Initializer. A
/// `with` object's `has` trap is therefore observable (keyed-destructuring-
/// property-reference-target-evaluation-order-with-bindings.js).
fn bind_pattern_resolve_names(rt : RT, eval_env : Int32, pat : Pat) -> Unit {
  match pat {
    PatIdent(n) =>
      if n != "_hole" {
        let _ = resolve_binding(rt, eval_env, n)
      }
    PatDefault(p, _) => bind_pattern_resolve_names(rt, eval_env, p)
    PatArray(items, rest) => {
      let mut i = 0
      while i < items.length() {
        bind_pattern_resolve_names(rt, eval_env, items[i])
        i = i + 1
      }
      match rest {
        Some(r) => bind_pattern_resolve_names(rt, eval_env, r)
        None => ()
      }
    }
    PatObject(fields, rest) => {
      let mut i = 0
      while i < fields.length() {
        let (_, p) = fields[i]
        bind_pattern_resolve_names(rt, eval_env, p)
        i = i + 1
      }
      match rest {
        Some(r) => bind_pattern_resolve_names(rt, eval_env, r)
        None => ()
      }
    }
  }
}

///|
///|
fn bind_pattern(
  rt : RT,
  env : Int32,
  /// Environment in which a BindingElement's default Initializer runs.
  /// Distinct from `env` (the binding target) for `var` declarations:
  /// the binding lands in var_target_env, while the expression must see
  /// the current statement's scope chain (8.6.2 / 13.3.3).
  eval_env : Int32,
  pat : Pat,
  v : Value,
) -> Result[Unit, Flow] {
  match pat {
    PatIdent(n) => {
      // 8.6.2.1 InitializeBoundName / 9.1.1.1.4 InitializeBinding: this is
      // the single point where a lexical binding leaves its TDZ.
      if n != "_hole" {
        let r = ref_env(env, n, is_strict(rt))
        let _ = match initialize_referenced_binding(rt, r, v) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
      }
      Ok(())
    }
    PatDefault(p, d) =>
      if v is VUndefined {
        let dv = match result_of_comp(eval_expr(rt, eval_env, VUndefined, d)) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        // 8.4.5 NamedEvaluation: `let [fn = function(){}] = []` gives the
        // anonymous function the binding's name ("fn", "gen", "arrow",
        // "cover", …). test262's dstr name-inference cluster checks exactly
        // this via assert.sameValue(fn.name, "fn").
        let nm = match p {
          PatIdent(n) => n
          _ => ""
        }
        let out = if spec_is_anonymous_function_definition(d) {
          named_evaluation(rt, dv, nm)
        } else {
          dv
        }
        bind_pattern(rt, env, eval_env, p, out)
      } else {
        bind_pattern(rt, env, eval_env, p, v)
      }
    PatArray(items, rest) => {
      // 8.6.2.2 IteratorBindingInitialization: GetIterator, IteratorStep
      // per element, collect the rest, and IteratorClose on abrupt binding
      // initializers. A nullish RHS is a TypeError (never a silent []).
      let has_rest = match rest {
        Some(_) => true
        None => false
      }
      let c = match iter_collect(rt, v, items.length(), has_rest) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      let mut i = 0
      while i < items.length() {
        match bind_pattern(rt, env, eval_env, items[i], c.items[i]) {
          Ok(_) => ()
          Err(e) => {
            if c.needs_close {
              let _ = iter_close(rt, c.iterator)
            }
            return Err(e)
          }
        }
        i = i + 1
      }
      let r = match rest {
        Some(r) => bind_pattern(rt, env, eval_env, r, make_array(rt, c.rest))
        None => Ok(())
      }
      // 8.6.2.2 IteratorBindingInitialization: when there is no rest
      // binding and the iterator was NOT exhausted, IteratorClose runs on
      // successful completion too (ary-ptrn-elision-iter-close family).
      // iter_collect reports this via needs_close.
      match r {
        Err(e) => {
          if c.needs_close {
            let _ = iter_close(rt, c.iterator)
          }
          Err(e)
        }
        Ok(_) =>
          if c.needs_close {
            match iter_close(rt, c.iterator) {
              Err(e) => Err(e)
              Ok(_) => Ok(())
            }
          } else {
            Ok(())
          }
      }
    }
    PatObject(fields, rest) => {
      // `const {} = null` has no fields, so the per-field RequireObject-
      // Coercible check below never fires. Do it once up front (7.2.1).
      // 7.2.1 RequireObjectCoercible: only null/undefined throw. Going
      // through ref_prop(v, "") would invoke a Proxy's `get` trap with an
      // empty key (object-rest-proxy-get-not-called-on-dontenum-keys.js
      // asserts the get trap sees ONLY the enumerable keys).
      if is_nullish(v) {
        return Err(
          FThrow(
            error_obj(rt, "TypeError", "Cannot destructure null or undefined"),
          ),
        )
      }
      let used : Array[String] = []
      let mut i = 0
      while i < fields.length() {
        let (fk, p) = fields[i]
        // 8.6.2.3 / 13.3.3.1: ComputedPropertyName's Expression is
        // evaluated, then ToPropertyKey, in BindingProperty source order —
        // BEFORE the Get on the RHS object. An abrupt completion here must
        // propagate (obj-ptrn-prop-eval-err family).
        let k = match fk {
          PKName(n) => n
          PKComputed(e) => {
            let kv = match result_of_comp(
              eval_expr(rt, eval_env, VUndefined, e),
            ) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
            to_property_key(kv, rt)
          }
        }
        used.push(k)
        // 8.6.2.1: the BindingElement's lhs is resolved BEFORE Get(value, P)
        // for a var-scoped pattern, so a with-object has trap is observable
        // between the computed key and the RHS get.
        if env != eval_env {
          bind_pattern_resolve_names(rt, eval_env, p)
        }
        // 7.2.1 RequireObjectCoercible: `const {} = null` must throw
        // TypeError, not silently bind undefined (obj-init-null family).
        let pv = match get_value(rt, ref_prop(v, k, is_strict(rt))) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        let _ = match bind_pattern(rt, env, eval_env, p, pv) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        i = i + 1
      }
      match rest {
        Some(r) => {
          let id = new_obj(rt, "Object", proto_of(rt, "Object"))
          let ks = own_keys(rt, obj_id_of(v))
          let mut j = 0
          while j < ks.length() {
            let k = ks[j]
            // 7.3.17 CopyDataProperties: only enumerable own properties are
            // copied; char_of(0)-prefixed keys are hidden internal slots.
            let hidden = k.length() > 0 && k[0].to_int() == 0
            let vid = obj_id_of(v)
            let v_is_proxy = vid >= 0 &&
              vid < rt.objs.length() &&
              rt.objs[vid].kind == "Proxy"
            if hidden == false &&
              array_has(used, k) == false &&
              (v_is_proxy || ch20_is_enumerable(rt, v, k)) {
              // GetOwnProperty before Get. A Proxy's
              // getOwnPropertyDescriptor trap must see ONLY the keys not
              // already consumed by the BindingPattern.
              let copy = match proxy_should_copy_key(rt, obj_id_of(v), k) {
                Ok(b) => b
                Err(e) => return Err(e)
              }
              if copy == false {
                j = j + 1
                continue
              }
              let rv = match get_value(rt, ref_prop(v, k, is_strict(rt))) {
                Ok(x) => x
                Err(e) => return Err(e)
              }
              set_prop(rt, id, k, rv)
            }
            j = j + 1
          }
          bind_pattern(rt, env, eval_env, r, VObj(id))
        }
        None => Ok(())
      }
    }
  }
}

///|
/// 6.2.5.5 GetValue for compound assignments / updates. Non-referenceable
/// targets are evaluated as ordinary expressions (legacy behaviour).
fn read_target(
  rt : RT,
  env : Int32,
  this_v : Value,
  t : Expr,
) -> Result[Value, Flow] {
  match t {
    EIdent(_) | EMember(_, _) | EIndex(_, _) =>
      match make_ref_from_expr(rt, env, this_v, t) {
        Ok(r) => get_value(rt, r)
        Err(e) => Err(e)
      }
    _ => result_of_comp(eval_expr(rt, env, this_v, t))
  }
}

///|
/// 6.2.5.6 PutValue: resolve the assignment target into a Reference Record
/// exactly once (base expressions must not be re-evaluated), then delegate
/// to the shared algorithm in reference.mbt.
fn assign_target(
  rt : RT,
  env : Int32,
  this_v : Value,
  t : Expr,
  v : Value,
) -> Result[Unit, Flow] {
  if spec_simple_target(t) {
    match make_ref_from_expr(rt, env, this_v, t) {
      Ok(r) => put_value(rt, r, v)
      Err(e) => Err(e)
    }
  } else {
    // 13.15.1 / 8.6.2: an AssignmentPattern (ArrayLiteral / ObjectLiteral)
    // is valid only as the LHS of `=`, validated by clause 8 already.
    assign_pattern(rt, env, this_v, t, v)
  }
}

///|
fn instance_of(rt : RT, a : Value, b : Value) -> Bool {
  let pid = obj_id_of(get_value_prop(rt, b, "prototype"))
  if pid < 0 {
    return false
  }
  // 7.3.19 OrdinaryHasInstance walks [[GetPrototypeOf]]. A FUNCTION
  // object's prototype is projected by spec_get_prototype_of (generator
  // functions -> %GeneratorFunction.prototype%), so obj_id_of(a) == -1
  // must not end the walk (GeneratorFunction/has-instance.js).
  let mut cur_v : Value = a
  let mut hops = 0
  while hops < 64 {
    let next : Value = match cur_v {
      VObj(id) => {
        if id == pid {
          return true
        }
        let p = rt.objs[id].proto[0]
        if p < 0 {
          return false
        }
        VObj(p)
      }
      VFunc(_) => spec_get_prototype_of(rt, cur_v)
      VNative(_) => spec_get_prototype_of(rt, cur_v)
      _ => return false
    }
    match next {
      VObj(_) => cur_v = next
      VFunc(_) => cur_v = next
      VNative(_) => cur_v = next
      _ => return false
    }
    hops = hops + 1
  }
  false
}

///|
/// 7.3.19 OrdinaryHasInstance with abrupt [[GetPrototypeOf]] propagation.
fn instance_of_checked(rt : RT, a : Value, b : Value) -> Result[Bool, Flow] {
  // 7.3.19 step 4-5: `Let P be Get(C,"prototype")` is a `?` step. The
  // plain get_value_prop projection swallowed a throwing accessor into
  // VUndefined and returned false (prototype-getter-with-object-*.js).
  let pv = match get_prop_accessor(rt, b, "prototype") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let pid = if is_html_dda_value(pv) {
    html_dda_shadow_id(rt)
  } else {
    obj_id_of(pv)
  }
  if pid < 0 {
    return Ok(false)
  }
  // %AbstractModuleSource%: the test262 host exposes the intrinsic as
  // $262.AbstractModuleSource, a fresh function object in EACH module's
  // harness copy, so the ModuleSource object's prototype chain cannot be
  // attached to the right `C.prototype` at Link time. Recognise the
  // intrinsic by its name plus the object's [[ModuleSourceClassName]].
  if is_module_source_value(rt, a) {
    let nm = match get_prop_accessor(rt, b, "name") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    match nm {
      VStr("AbstractModuleSource") => return Ok(true)
      _ => ()
    }
  }
  instance_of_pid(rt, a, pid)
}

///|
/// 7.3.19 steps 7-8: walk [[GetPrototypeOf]] from a pre-resolved
/// `C.prototype`. The intrinsic @@hasInstance already performed the single
/// `? Get(C,"prototype")`, so it calls this directly instead of doing a
/// second observable Get through instance_of_checked.
fn instance_of_pid(rt : RT, a : Value, pid : Int32) -> Result[Bool, Flow] {
  let mut cur_v : Value = a
  let mut hops = 0
  while hops < 64 {
    let next : Value = match cur_v {
      VObj(id) => {
        if id == pid {
          return Ok(true)
        }
        if id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "Proxy" {
          // 10.5.1: the Proxy [[GetPrototypeOf]] internal method runs
          // the trap; a throwing trap must propagate (value-get-
          // prototype-of-err.js).
          match call_object_method(rt, cur_v, "getPrototypeOf", [cur_v]) {
            Ok(x) => x
            Err(e) => return Err(e)
          }
        } else {
          let p = rt.objs[id].proto[0]
          if p < 0 {
            return Ok(false)
          }
          VObj(p)
        }
      }
      VFunc(_) => spec_get_prototype_of(rt, cur_v)
      VNative(_) => spec_get_prototype_of(rt, cur_v)
      _ => return Ok(false)
    }
    match next {
      VObj(_) => cur_v = next
      VFunc(_) => cur_v = next
      VNative(_) => cur_v = next
      _ => return Ok(false)
    }
    hops = hops + 1
  }
  Ok(false)
}

///|
/// Host memory budget for string concatenation. `s = s + s` doubles the
/// string on every step, so the step counter (`tick`) cannot prevent the wasm
/// heap from reaching ~1.4 GB and killing the entire `moon test` process with
/// SIGTRAP — which discards every other result in the batch. Both caps are
/// host policy, not ECMAScript semantics (COMPAT.md); exceeding them yields a
/// reportable InternalError completion, one failing case, and a live batch.
fn budget_concat(rt : RT, a : String, b : String) -> Result[String, Flow] {
  let n = a.length() + b.length()
  if n > 8388608 || rt.str_bytes[0] + n > 134217728 {
    return Err(FError("host string memory budget exceeded"))
  }
  rt.str_bytes[0] = rt.str_bytes[0] + n
  Ok(a + b)
}

///|
fn apply_binop(
  rt : RT,
  op : String,
  a : Value,
  b : Value,
) -> Result[Value, Flow] {
  // 6.1.6.2: when BOTH operands are BigInts the exact decimal-string
  // arithmetic layer owns the result. A mixed Number/BigInt arithmetic
  // operand is a TypeError (13.x), never an implicit ToNumber conversion.
  let arith = op == "+" ||
    op == "-" ||
    op == "*" ||
    op == "/" ||
    op == "%" ||
    op == "**"
  // 13.8.1 ApplyStringOrNumericBinaryOperator runs ToPrimitive FIRST.
  // An object whose @@toPrimitive / valueOf yields a BigInt must take
  // part in BigInt arithmetic (bigint-toprimitive.js / bigint-wrapped-
  // values.js), so every type check below uses the CONVERTED operands.
  // Non-arithmetic operators keep the raw operands (equality must not
  // fire user hooks; relational has its own Result-carrying pass).
  let to_numeric_pass = arith ||
    op == "&" ||
    op == "|" ||
    op == "^" ||
    op == "<<" ||
    op == ">>" ||
    op == ">>>"
  let pa = if to_numeric_pass {
    match
      to_primitive_input(rt, a, if op == "+" { "default" } else { "number" }) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  } else {
    a
  }
  // 13.15 / 13.8: for every operator except `+`, ToNumeric(lval)
  // (which includes ToPrimitive(lval)) completes BEFORE ToNumeric(rval)
  // begins. A Symbol from lhs's valueOf must throw TypeError now, so
  // rhs's valueOf is never evaluated (?ToNumeric(lhs) throws in
  // order-of-evaluation.js). `+` is the exception: 13.8.1 first does
  // ToPrimitive on BOTH sides to decide string concatenation.
  if to_numeric_pass && op != "+" && pa is VSymbol(_) {
    return Err(
      FThrow(error_obj(rt, "TypeError", "Cannot convert a Symbol to a number")),
    )
  }
  let pb = if to_numeric_pass {
    match
      to_primitive_input(rt, b, if op == "+" { "default" } else { "number" }) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  } else {
    b
  }
  // 7.1.4 ToNumber(Symbol) / 7.1.18 ToString(Symbol) are abrupt
  // TypeErrors, but the non-Flow projections to_number_prim / to_string
  // silently yield NaN / "Symbol(...)". Every operator reaching the
  // numeric/string part below performs ToNumeric (or ToString) on its
  // operands, so a Symbol anywhere in the converted pair must throw.
  // order-of-evaluation.js asserts this for all 12 operator directories.
  if to_numeric_pass && (pa is VSymbol(_) || pb is VSymbol(_)) {
    return Err(
      FThrow(error_obj(rt, "TypeError", "Cannot convert a Symbol to a number")),
    )
  }
  let big_pair = match (pa, pb) {
    (VBigInt(x), VBigInt(y)) => Some((x, y))
    _ => None
  }
  // 6.1.6.2: BigInt::bitwiseAND / leftShift et al. require BOTH
  // operands to be BigInt after ToNumeric. The `arith` branch below
  // only guards + - * / % **, so &, |, ^, <<, >>, >>> used to fall
  // through to to_number_prim and silently coerce the BigInt
  // (bigint-and-number.js across 6 operator directories).
  if op == "&" ||
    op == "|" ||
    op == "^" ||
    op == "<<" ||
    op == ">>" ||
    op == ">>>" {
    if (pa is VBigInt(_)) != (pb is VBigInt(_)) {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Cannot mix BigInt and other types in bitwise operations",
          ),
        ),
      )
    }
    // 6.1.6.2: BOTH BigInts -> the exact decimal/bit-array layer owns
    // the result. Falling through to the Int32 Number path produced
    // VNum(0) for `0n << 0n` and silently ignored >>>'s TypeError.
    match big_pair {
      Some((x, y)) =>
        match bigint_binop(rt, op, x, y) {
          Ok(Some(r)) => return Ok(VBigInt(r))
          Ok(None) => ()
          Err(e) => return Err(e)
        }
      None => ()
    }
  }
  if arith {
    match big_pair {
      Some((x, y)) =>
        match bigint_binop(rt, op, x, y) {
          Ok(Some(r)) => return Ok(VBigInt(r))
          Ok(None) => ()
          Err(e) => return Err(e)
        }
      None =>
        if op != "+" {
          // 13.x / 6.1.6.2: for every arithmetic operator other than +
          // the ToNumeric step rejects a mixed BigInt/Number pair (and a
          // Symbol operand reached through ToBigInt/ToNumber) BEFORE any
          // non-checked ToNumber projection can swallow the TypeError.
          match (pa, pb) {
            (VBigInt(_), _) | (_, VBigInt(_)) =>
              return Err(
                FThrow(
                  error_obj(
                    rt, "TypeError", "Cannot mix BigInt and other types in arithmetic",
                  ),
                ),
              )
            _ => ()
          }
        }
    }
  }
  // 13.8.1: ApplyStringOrNumericBinaryOperator runs ToPrimitive FIRST.
  // A BigInt + String is a string concatenation, not a mixed-type
  // arithmetic TypeError; the type check belongs after ToNumeric.
  if op == "+" {
    // 13.8.1: only a MIXED BigInt/Number pair is a TypeError. The old
    // "(VBigInt(_), _)" arm also rejected BigInt + BigInt, and the two
    // separate ToPrimitive passes above observed the hooks twice.
    if (pa is VStr(_)) == false &&
      (pb is VStr(_)) == false &&
      (pa is VBigInt(_)) != (pb is VBigInt(_)) {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Cannot mix BigInt and other types in arithmetic",
          ),
        ),
      )
    }
    match (pa, pb) {
      (VStr(x), _) => {
        let s = match budget_concat(rt, x, to_string(pb, rt)) {
          Ok(v) => v
          Err(f) => return Err(f)
        }
        return Ok(VStr(s))
      }
      (_, VStr(y)) => {
        let s = match budget_concat(rt, to_string(pa, rt), y) {
          Ok(v) => v
          Err(f) => return Err(f)
        }
        return Ok(VStr(s))
      }
      _ => ()
    }
    return Ok(VNum(to_number(pa, rt) + to_number(pb, rt)))
  }
  // 7.2.14 IsStrictlyEqual / 7.2.13 IsLooselyEqual must run BEFORE the
  // unconditional ToNumeric below: `a === b` performs NO conversion at
  // all, and `a == b` applies its own type-directed coercion. Converting
  // both operands up front made user valueOf/@@toPrimitive hooks fire on
  // equality comparisons (assert._isSameValue included).
  if op == "==" {
    let eq = match spec_is_loosely_equal_checked(a, b, rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(VBool(eq))
  }
  if op == "!=" {
    let eq = match spec_is_loosely_equal_checked(a, b, rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(VBool(eq == false))
  }
  if op == "===" {
    return Ok(VBool(strict_eq(a, b)))
  }
  if op == "!==" {
    return Ok(VBool(strict_eq(a, b) == false))
  }
  if op == "<" || op == ">" || op == "<=" || op == ">=" {
    // 7.2.12 Abstract Relational Comparison: ToPrimitive(hint number)
    // is an abrupt-capable step. The x/y projection above (and the one
    // below) swallows a throwing valueOf / @@toPrimitive into NaN, so a
    // Temporal object's deliberately-throwing valueOf made `d < d`
    // return false instead of propagating TypeError. Use the Result
    // channel here and derive the operands from pa/pb exactly once.
    let pa = match to_primitive_input(rt, a, "number") {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let pb = match to_primitive_input(rt, b, "number") {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let rx = to_number_prim(pa, rt)
    let ry = to_number_prim(pb, rt)
    // 7.2.12: ToNumeric on a Symbol is an abrupt TypeError; the
    // non-Flow to_number_prim projection would otherwise swallow it
    // into NaN (bigint-and-symbol.js).
    if pa is VSymbol(_) || pb is VSymbol(_) {
      return Err(
        FThrow(
          error_obj(rt, "TypeError", "Cannot convert a Symbol to a number"),
        ),
      )
    }
    let mut cmp = 0
    let mut undef = false
    match (pa, pb) {
      (VStr(sa), VStr(sb)) =>
        if str_lt(sa, sb) {
          cmp = -1
        } else if str_lt(sb, sa) {
          cmp = 1
        }
      (VBigInt(x), VBigInt(y)) => cmp = tm_dec_cmp(x, y)
      (VBigInt(x), VNum(y)) => {
        if is_nan(y) {
          undef = true
        }
        cmp = bi_cmp_bigint_number(x, y)
      }
      (VNum(y), VBigInt(x)) => {
        if is_nan(y) {
          undef = true
        }
        cmp = 0 - bi_cmp_bigint_number(x, y)
      }
      // 7.2.12 step 3/4: StringToBigInt failure is `undefined`,
      // NOT a Number fallback ("0." / "Infinity" / "0e0").
      (VBigInt(x), VStr(sb)) =>
        match bi_string_to_bigint(sb) {
          Some(y) => cmp = tm_dec_cmp(x, y)
          None => undef = true
        }
      (VStr(sa), VBigInt(y)) =>
        match bi_string_to_bigint(sa) {
          Some(x) => cmp = tm_dec_cmp(x, y)
          None => undef = true
        }
      _ =>
        // 7.2.12: if either numeric operand is NaN, Abstract Relational
        // Comparison returns `undefined` and all four operators are false.
        // The three-state `cmp` cannot express that (0 reads as "equal",
        // making <= and >= true), so mark undef explicitly.
        if is_nan(rx) || is_nan(ry) {
          undef = true
        } else if rx < ry {
          cmp = -1
        } else if rx > ry {
          cmp = 1
        }
    }
    if undef {
      return Ok(VBool(false))
    }
    if op == "<" {
      return Ok(VBool(cmp < 0))
    }
    if op == ">" {
      return Ok(VBool(cmp > 0))
    }
    if op == "<=" {
      return Ok(VBool(cmp <= 0))
    }
    return Ok(VBool(cmp >= 0))
  }
  // pa/pb are already ToPrimitive results when this operator performs
  // ToNumeric; to_number_prim is side-effect-free on primitives, so the
  // observable hooks fire exactly once (in the Result pass above).
  let x = to_number_prim(pa, rt)
  let y = to_number_prim(pb, rt)
  if op == "-" {
    return Ok(VNum(x - y))
  }
  if op == "*" {
    return Ok(VNum(x * y))
  }
  if op == "/" {
    return Ok(VNum(x / y))
  }
  if op == "%" {
    // 6.1.6.1.6 Number::remainder: q = truncate(x / y), NOT floor(x / y).
    // The old fmod-style expression returned +1 for `-1 % 2`; the spec
    // requires -1 (the remainder takes the sign of the dividend).
    // Special cases per 6.1.6.1.6, in order.
    if is_nan(x) || is_nan(y) || y == 0.0 || x == inf() || x == 0.0 - inf() {
      return Ok(VNum(nan()))
    }
    if y == inf() || y == 0.0 - inf() {
      return Ok(VNum(x))
    }
    if x == 0.0 {
      return Ok(VNum(x))
    }
    let z = x / y
    // For |z| >= 2^53 the IEEE-754 double is already an integer, so
    // truncate(z) == z and we avoid overflowing the Int64 conversion used
    // by floor_d/ceil_d.
    let q = if z >= 9007199254740992.0 || z <= 0.0 - 9007199254740992.0 {
      z
    } else if z < 0.0 {
      ceil_d(z)
    } else {
      floor_d(z)
    }
    let rem = x - q * y
    // 6.1.6.1.6: a zero remainder takes the SIGN of the dividend.
    // `-1 % -1` is -0, not +0 (mod-whitespace.js).
    if rem == 0.0 && x < 0.0 {
      return Ok(VNum(1.0 / (0.0 - inf())))
    }
    return Ok(VNum(rem))
  }
  if op == "**" {
    // 6.1.6.1.3 / 13.4: `**` and Math.pow share the SAME abstract operation.
    // Routing through ch21_pow() keeps the non-finite special cases in one
    // place; calling pow_d() directly used to truncate fractional exponents
    // and hang on an infinite one.
    return Ok(VNum(ch21_pow(x, y)))
  }
  if op == "#in" {
    // 13.10.1 / 7.4.14 PrivateElementFind. The RHS must be an Object; unlike
    // `#x` member access, a receiver that does not carry the declaring brand
    // yields false rather than a TypeError. Private methods are installed on
    // the prototype, so the lookup walks the whole prototype chain.
    if ch27_is_object(b) == false {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Cannot use 'in' operator: right-hand side is not an object",
          ),
        ),
      )
    }
    let nm = match a {
      VStr(s) => s
      _ => ""
    }
    let mut key = private_brand_key(rt, nm)
    if is_private_prop_key(key) == false {
      // A generator/async resume can lose the lexical private environment
      // frame. In this arena a private element is keyed "#<brand>:#name"
      // and an object only owns elements stamped with its own brand, so
      // recover the brand from the RHS. A foreign receiver has no such key
      // and yields false, matching PrivateElementFind.
      let br = object_private_brand(rt, b)
      if br >= 0 {
        key = "#" + br.to_string() + ":" + nm
      }
    }
    if is_private_prop_key(key) == false ||
      object_has_private_brand(rt, b, key_private_brand(key)) == false {
      return Ok(VBool(false))
    }
    // PrivateElementFind is NOT [[HasProperty]]: has_prop deliberately hides
    // private keys, so an ordinary `in` lookup always reports false. Private
    // fields live on the instance, methods/accessors on the class prototype
    // (or on the constructor for static ones); walk the arena slots directly.
    let mut found = false
    match b {
      VObj(id) => {
        let mut cur = id
        let mut hops = 0
        while cur >= 0 && cur < rt.objs.length() && hops < 64 && found == false {
          let o = rt.objs[cur]
          found = o.props.contains(key) ||
            o.getters.contains(key) ||
            o.setters.contains(key)
          cur = if o.proto.length() > 0 { o.proto[0] } else { -1 }
          hops = hops + 1
        }
      }
      VFunc(fid) =>
        if fid >= 0 && fid < rt.funcs.length() {
          let f = rt.funcs[fid]
          found = f.props.contains(key) ||
            f.getters.contains(key) ||
            f.setters.contains(key)
        }
      _ => ()
    }
    return Ok(VBool(found))
  }
  if op == "in" {
    // 13.10.1 step 5: if rval is not an Object, throw a TypeError. This
    // MUST precede ToPropertyKey(lval) (step 6), otherwise a lhs toString
    // hook is observable even though the operator is invalid.
    match b {
      VObj(_) | VFunc(_) | VNative(_) => ()
      _ =>
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "Cannot use 'in' operator: right-hand side is not an object",
            ),
          ),
        )
    }
    let key = to_property_key(a, rt)
    // 10.5.7: the `in` operator invokes [[HasProperty]], which for a Proxy
    // is the "has" trap (including its false-result invariants).
    let hb = match proxy_has(rt, b, key) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(VBool(hb))
  }
  if op == "instanceof" {
    // 13.10.2 InstanceofOperator(V, target). The old shim called
    // OrdinaryHasInstance directly, which skipped the whole @@hasInstance
    // protocol (and therefore the bound-target / prototype-getter paths
    // implemented by the native intrinsic).
    if ch27_is_object(b) == false {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Right-hand side of 'instanceof' is not an object",
          ),
        ),
      )
    }
    let hi_key = to_property_key(VSymbol("Symbol.hasInstance"), rt)
    let hi = match get_value_slot(rt, b, hi_key) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if is_nullish(hi) == false {
      if is_callable(hi) == false {
        return Err(
          FThrow(error_obj(rt, "TypeError", "@@hasInstance is not callable")),
        )
      }
      let r = match call_value(rt, b, hi, [a]) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      return Ok(VBool(to_boolean(r, rt)))
    }
    if is_callable(b) == false {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Right-hand side of 'instanceof' is not callable",
          ),
        ),
      )
    }
    let hit = match instance_of_checked(rt, a, b) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(VBool(hit))
  }
  // 13.15: ToInt32 via the already-converted operands. The old
  // to_integer(a, rt) re-ran ToPrimitive a THIRD time and swallowed a
  // throwing valueOf into NaN (order-of-evaluation.js).
  let nx = to_number_prim(pa, rt)
  let ny = to_number_prim(pb, rt)
  // 13.15 / 6.1.6.1.x: ToInt32 of the ALREADY converted operands.
  // nx.to_int() was a Double->Int32 truncation that saturated outside
  // the Int32 range instead of wrapping modulo 2**32
  // (S9.5_A2.* ToInt32 boundary fixtures).
  let ia = binop_int32(nx)
  let ib = binop_int32(ny)
  if op == "&" {
    return Ok(VNum((ia & ib).to_double()))
  }
  if op == "|" {
    return Ok(VNum((ia | ib).to_double()))
  }
  if op == "^" {
    return Ok(VNum((ia ^ ib).to_double()))
  }
  if op == "<<" {
    return Ok(VNum((ia << ib).to_double()))
  }
  if op == ">>" {
    return Ok(VNum((ia >> ib).to_double()))
  }
  if op == ">>>" {
    // 6.1.6.1.11 Number::unsignedRightShift: ToUint32(lhs) logically
    // shifted by ToUint32(rhs) modulo 32. The result is an exact integer in
    // [0, 2^32); dividing a non-negative Double by an exact power of two
    // and truncating is bit-identical to a logical shift and avoids relying
    // on platform-specific Int32 shift semantics for the sign bit.
    // 6.1.6.1.11 ToUint32 on the converted operands, not the raw
    // values (would re-trigger valueOf and swallow its exception).
    let ua = binop_uint32(nx)
    let shift = mod_u(binop_uint32(ny), 32.0)
    return Ok(VNum(floor_d(ua / pow_d(2.0, shift))))
  }
  Err(FError("unsupported binary operator " + op))
}

///|
fn eval_args(
  rt : RT,
  env : Int32,
  this_v : Value,
  exprs : Array[Expr],
) -> Result[Array[Value], Flow] {
  let out : Array[Value] = []
  let mut i = 0
  while i < exprs.length() {
    match exprs[i] {
      ESpread(x) => {
        let v = match result_of_comp(eval_expr(rt, env, this_v, x)) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        // 13.3.6 / 7.4.1: SpreadElement uses GetIterator, not dense
        // array elements. A generator or user iterable must be stepped
        // (and its abrupt `next` propagated) here.
        let ae = match ch20_collect_iterable(rt, v) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        let mut j = 0
        while j < ae.length() {
          out.push(ae[j])
          j = j + 1
        }
      }
      x => {
        let v = match result_of_comp(eval_expr(rt, env, this_v, x)) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        out.push(v)
      }
    }
    i = i + 1
  }
  Ok(out)
}

///|
/// 13–15 Expression evaluation. Every expression produces a 6.2.4
/// Completion Record now; the statement layer, `evaluate` and this function
/// share ONE semantic carrier, so no completion value or abrupt label can be
/// lost at a delegation boundary.
///
/// Boundary note: `Result[_, Flow]` remains ONLY for operations whose success
/// value is a *specification type* rather than an ECMAScript value —
/// `Ref` (6.2.5), `Array[Value]` (argument lists) and `Unit` (PutValue).
/// That is a type boundary between 6.2.4 and the other spec types, not a
/// leftover migration bridge; `comp_of_result` / `result_of_comp` project
/// across it in one place each.

///|
/// 15.6: AsyncMethod / AsyncGeneratorMethod create an AsyncFunction (27.5)
/// whose call returns a promise. GeneratorMethod / AsyncGeneratorMethod need a
/// stackful coroutine (27.4) which this tree-walking evaluator does not yet
/// provide; the MethodKind is kept in the AST so that tier can be wired in
/// without re-parsing. Plain methods stay synchronous functions.
fn method_is_async(kind : MethodKind) -> Bool {
  match kind {
    MKAsync => true
    MKAsyncGenerator => true
    _ => false
  }
}

///|
/// 15.5: a GeneratorMethod's [[Call]] returns a generator object WITHOUT
/// evaluating the body (27.4.1.1), so the MethodKind must be projected onto
/// the function object that `call_value` inspects. Otherwise
/// `*method([pattern]) {}` behaved as an ordinary method and `.next()`
/// failed on undefined. AsyncGeneratorMethod (15.6 / 27.6) carries its own
/// `_is_async_generator` brand installed by `mark_gen_method`, so it never
/// reaches the synchronous Generator object path.
fn method_is_generator(kind : MethodKind) -> Bool {
  match kind {
    MKGenerator => true
    _ => false
  }
}

///|
/// 15.4.1 / 15.7.14: a MethodDefinition does NOT run MakeConstructor, so
/// the function has no own "prototype" (methods are not constructors).
/// make_func installs one for every non-arrow user function; the
/// object-literal accessor branch already removed it inline. Generator
/// methods DO have a prototype object (15.5 / 27.4), so keep theirs.
fn drop_method_prototype(rt : RT, f : Value) -> Unit {
  let fid = func_id_of(f)
  if fid < 0 || fid >= rt.funcs.length() {
    return
  }
  let gf = rt.funcs[fid]
  if gf.props.contains("_is_generator") ||
    gf.props.contains("_is_async_generator") {
    return
  }
  // 10.2.1 / 14.3.8: a MethodDefinition does NOT run MakeConstructor,
  // so [[Construct]] is absent. Hidden props (not `keys`) keep this out
  // of OrdinaryOwnPropertyKeys, exactly like _is_generator.
  gf.props["_is_method"] = VBool(true)
  let _ = gf.props.remove("prototype")
  let _ = gf.props.remove(ch20_desc_key("prototype"))
  let mut gki = 0
  while gki < gf.keys.length() {
    if gf.keys[gki] == "prototype" {
      let _ = gf.keys.remove(gki)
    } else {
      gki = gki + 1
    }
  }
}

///|
fn mark_gen_method(rt : RT, f : Value, kind : MethodKind) -> Unit {
  let fid = func_id_of(f)
  if fid < 0 || fid >= rt.funcs.length() {
    return
  }
  // `Func.is_generator` is immutable, so the runtime flags live in the
  // function's hidden props map, exactly like the EFunc/SFunc path. The two
  // generator kinds are disjoint brands; only one is ever installed.
  if method_is_generator(kind) {
    rt.funcs[fid].props["_is_generator"] = VBool(true)
    // 15.5 / 27.4: MakeConstructor's prototype object for a
    // GeneratorMethod must inherit %Generator.prototype%. make_func can
    // only guess from `yield` in the body, so a method whose body has no
    // yield got %Object.prototype% and gen_create produced a generator
    // object with no next/return/throw (28 dstr cases).
    ch27_fix_gen_proto(rt, f)
  } else if kind is MKAsyncGenerator {
    rt.funcs[fid].props["_is_async_generator"] = VBool(true)
    ch27_fix_async_gen_proto(rt, f)
  }
}

///|
/// 8.1.1.3.3 GetSuperConstructor: walk to the nearest derived
/// constructor's Function Environment Record (marked `_derived_ctor` by
/// call_value) and read F.[[Prototype]] dynamically. VUndefined means no
/// super binding is in scope.
fn resolve_super_ctor(rt : RT, env : Int32) -> Value {
  let mut cur = env
  let mut hops = 0
  while cur >= 0 && cur < rt.envs.length() && hops < 64 {
    let e = rt.envs[cur]
    match e.vars.get("_derived_ctor") {
      Some(VFunc(fid)) =>
        if fid >= 0 && fid < rt.funcs.length() {
          return spec_get_prototype_of(rt, VFunc(fid))
        }
      _ => ()
    }
    if e.vars.contains("_super_ctor") {
      return e.vars["_super_ctor"]
    }
    cur = e.parent[0]
    hops = hops + 1
  }
  VUndefined
}

///|
/// 7.3.22 GetFunctionRealm: recognize `new <otherRealm>.Function(...)`
/// (and the other CreateDynamicFunction constructors) so the new function
/// carries that realm's intrinsics. Only bare IdentifierName / Member
/// chains are inspected as the BASE, so no expression is evaluated a second
/// time; `new (realm.global.Function)(...)` is the nested-chain form used
/// by the private-brand cross-realm tests.
fn host_realm_base(rt : RT, env : Int32, e : Expr) -> Value {
  match e {
    EIdent(n) =>
      match get_value(rt, resolve_binding(rt, env, n)) {
        Ok(v) => v
        Err(_) => VUndefined
      }
    EMember(base, k) =>
      match host_realm_base(rt, env, base) {
        VObj(id) => get_prop(rt, id, k)
        _ => VUndefined
      }
    _ => VUndefined
  }
}

///|
fn host_realm_callee(rt : RT, env : Int32, e : Expr) -> Value {
  match e {
    EMember(base, k) =>
      if k == "Function" ||
        k == "GeneratorFunction" ||
        k == "AsyncFunction" ||
        k == "AsyncGeneratorFunction" {
        match host_realm_base(rt, env, base) {
          VObj(gid) =>
            if gid >= 0 && gid < rt.objs.length() {
              let ec = get_prop(rt, gid, "TypeError")
              let local = match rt.envs[0].vars.get("TypeError") {
                Some(x) => x
                None => VUndefined
              }
              if (ec is VFunc(_) || ec is VObj(_)) &&
                strict_eq(ec, local) == false {
                return VObj(gid)
              }
            }
          _ => ()
        }
      }
    _ => ()
  }
  VUndefined
}

///|
fn eval_expr(rt : RT, env : Int32, this_v : Value, e : Expr) -> Comp {
  // Host execution budget (see RT.exec_steps): terminate runaway scripts with
  // a reportable completion rather than letting the wasm heap grow until the
  // test host exits with SIGTRAP and takes the whole batch's results with it.
  if tick(rt) == false {
    return internal_c("host execution budget exceeded")
  }
  match e {
    ELit(l) =>
      match l {
        LRegex(p, f) => {
          // 12.9.5 / 22.2.3: a RegExp literal carries BOTH its source
          // pattern and its flags into the created object. Dropping `f`
          // made every `/.../u`, `/.../i`, `/.../g` literal behave like
          // a flagless pattern (e.g. `\p{...}` degraded to an identity
          // escape), a whole-family conformance gap.
          // 9.3 / 12.9.5: a literal's [[Prototype]] is the RUNNING
          // realm's %RegExp.prototype%, exactly like ch22r_make_re. Using
          // the main intrinsic made `other.eval('/foo/').constructor` be
          // the main RegExp, so RegExp(otherRegexp) returned it verbatim
          // (RegExp/constructor-constructor.js).
          let rrp = active_realm_proto(rt, "RegExp")
          let id = new_obj(
            rt,
            "RegExp",
            if rrp >= 0 { rrp } else { proto_of(rt, "RegExp") },
          )
          // 22.2.6.1: toString reads ? Get(R,"flags"), whose getter emits
          // letters in "dgimsuvy" order. new RegExp normalizes via
          // ch22r_validate; the literal path stored the raw "ig" and
          // produced "/abcd/ig" instead of "/abcd/gi".
          let nf = match ch22r_norm_flags(f) {
            Ok(x) => x
            Err(_) => f
          }
          ch22r_set_meta(rt, id, p, nf)
          normal_c(VObj(id))
        }
        _ => normal_c(lit_value(l))
      }
    ETaggedTemplate(tag_expr, cooked, raws, parts, site) => {
      // 13.3.11.2 GetTemplateObject: the realm TemplateMap is keyed by
      // the TemplateLiteral Parse Node (the parser-assigned site id).
      let mut tv = this_v
      let callee = match tag_expr {
        EIdent(_) | EMember(_, _) | EIndex(_, _) => {
          let r = match make_ref_from_expr(rt, env, this_v, tag_expr) {
            Ok(__jsmb_v) => __jsmb_v
            Err(f) => return comp_of_flow(f)
          }
          tv = get_this_value(r)
          match get_value(rt, r) {
            Ok(v) => v
            Err(f) => return comp_of_flow(f)
          }
        }
        _ => {
          let __c = eval_expr(rt, env, this_v, tag_expr)
          if is_abrupt(__c) {
            return __c
          }
          // 13.3.11.1 / 6.2.5.6: a tag expression that is NOT a
          // Reference has NO [[Base]], so GetThisValue is undefined.
          // Leaving tv = this_v made `fn()`...`` call the tag with the
          // global object in strict code
          // (call-expression-context-strict.js).
          tv = VUndefined
          comp_value(__c)
        }
      }
      let cache_key = "tmpl:" + site.to_string()
      let strings = if rt.protos.contains(cache_key) {
        VObj(rt.protos[cache_key])
      } else {
        let cooked_vals : Array[Value] = []
        let mut qi = 0
        while qi < cooked.length() {
          // 12.9.6 tagged template with a NotEscapeSequence: TV is
          // undefined (parser.mbt's "__tpl_undefined__" sentinel), while
          // TRV keeps the raw spelling.
          cooked_vals.push(
            if cooked[qi] == "__tpl_undefined__" {
              VUndefined
            } else {
              VStr(cooked[qi])
            },
          )
          qi = qi + 1
        }
        let tpl = make_array(rt, cooked_vals)
        let raw_vals : Array[Value] = []
        let mut ri = 0
        while ri < raws.length() {
          raw_vals.push(VStr(raws[ri]))
          ri = ri + 1
        }
        let raw_arr = make_array(rt, raw_vals)
        // step 7: SetIntegrityLevel(rawObj, frozen) — elements stay
        // enumerable, all W/C flags false, object non-extensible.
        ch20_set_integrity(rt, raw_arr, true)
        // step 8: non-writable, non-enumerable, non-configurable "raw".
        set_prop(rt, obj_id_of(tpl), "raw", raw_arr)
        ch20_set_flags(rt, tpl, "raw", false, false, false)
        // step 9: SetIntegrityLevel(template, frozen).
        ch20_set_integrity(rt, tpl, true)
        rt.protos[cache_key] = obj_id_of(tpl)
        tpl
      }
      let argv : Array[Value] = [strings]
      // Evaluating substitutions is NOT a tail position; suppress the flag
      // so a nested call cannot be mistaken for this function's tail call.
      let saved_tp = rt.tail_pos[0]
      rt.tail_pos[0] = false
      let mut pi = 0
      while pi < parts.length() {
        let __c = eval_expr(rt, env, this_v, parts[pi])
        if is_abrupt(__c) {
          rt.tail_pos[0] = saved_tp
          return __c
        }
        argv.push(comp_value(__c))
        pi = pi + 1
      }
      rt.tail_pos[0] = saved_tp
      // 14.x Proper Tail Call for tagged templates: `return f\`...\`` is
      // the canonical test262 TCO probe (tco-member.js, 100000 iterations).
      if saved_tp && tail_self_callee(rt, callee) {
        return normal_c(make_tail_sentinel(rt, argv))
      }
      let saved_eval_env = rt.eval_env[0]
      rt.eval_env[0] = env
      let res = comp_of_result(call_value(rt, tv, callee, argv))
      rt.eval_env[0] = saved_eval_env
      res
    }
    EIdent(n) => {
      if n == "undefined" {
        return normal_c(VUndefined)
      }
      // 9.4.2 ResolveBinding is a `?` step; @@unscopables getters on a
      // with environment must be able to throw through an identifier read.
      match resolve_binding_checked(rt, env, n) {
        Ok(r) => comp_of_result(get_value(rt, r))
        Err(f) => comp_of_flow(f)
      }
    }
    EThis => {
      // 9.1.1.3.4: reading `this` before SuperCall in a derived class
      // constructor throws ReferenceError (private field resolution order
      // self-tests rely on this happening before any getter runs).
      // 9.1.1.3.4: find the nearest function environment's this-binding
      // status. A derived constructor's own env (or a block/arrow env
      // chained to it) is `uninitialized` until SuperCall; once the
      // implicit/explicit super has run the flag is false, so ordinary
      // methods called later are unaffected.
      let mut cur = env
      let mut hops = 0
      let mut uninit = false
      while cur >= 0 && cur < rt.envs.length() && hops < 64 {
        let e = rt.envs[cur]
        if e.vars.contains("_this_uninit") {
          match e.vars["_this_uninit"] {
            VBool(b) => uninit = b
            _ => ()
          }
          if uninit == false && e.vars.contains("_this_binding") {
            return normal_c(e.vars["_this_binding"])
          }
          break
        }
        cur = e.parent[0]
        hops = hops + 1
      }
      if uninit {
        return throw_c(
          error_obj(
            rt, "ReferenceError", "Must call super() before accessing this",
          ),
        )
      }
      normal_c(this_v)
    }
    ETemplate(quasis, exprs) => {
      let mut out = ""
      let mut i = 0
      while i < exprs.length() {
        if i < quasis.length() {
          out = out + quasis[i]
        }
        let __c = eval_expr(rt, env, this_v, exprs[i])
        if is_abrupt(__c) {
          return __c
        }
        // 13.2.3.7: ? ToString(value) — to_string() is a non-throwing
        // projection that bypasses ToPrimitive (a Symbol wrapper would
        // stringify to its [[SymbolData]] slot). Propagate abrupt flows.
        let part = match to_string_checked(comp_value(__c), rt) {
          Ok(x) => x
          Err(f) => return comp_of_flow(f)
        }
        out = out + part
        i = i + 1
      }
      if quasis.length() > exprs.length() {
        out = out + quasis[quasis.length() - 1]
      }
      normal_c(VStr(out))
    }
    EHole => normal_c(VUndefined)
    ESpread(x) => eval_expr(rt, env, this_v, x)
    EArray(items) => {
      // 13.2.3.4 / 9.3: an array literal belongs to the RUNNING realm.
      // g.eval("[1,2,3]") must inherit g's cloned %Array.prototype% so
      // `g.a.concat()` resolves the realm-stamped method (Array/species.js).
      let arp = active_realm_proto(rt, "Array")
      let id = new_obj(
        rt,
        "Array",
        if arp >= 0 { arp } else { proto_of(rt, "Array") },
      )
      let mut i = 0
      while i < items.length() {
        match items[i] {
          EHole => {
            // 13.2.3.4 ArrayAccumulation: an elision creates NO own
            // property, only a hole in the dense store. Without the hole
            // mark `[,,,]` looked like three own `undefined` properties,
            // which shadows an inherited accessor on Array.prototype and
            // makes HasProperty/Get/callback counts wrong across 23.1.3.
            rt.objs[id].elems.push(VUndefined)
            obj_mark_hole(rt, id, (rt.objs[id].elems.length() - 1).to_string())
          }
          ESpread(x) => {
            let __c = eval_expr(rt, env, this_v, x)
            if is_abrupt(__c) {
              return __c
            }
            let ae = match ch20_collect_iterable(rt, comp_value(__c)) {
              Ok(x) => x
              Err(e) => return comp_of_flow(e)
            }
            let mut j = 0
            while j < ae.length() {
              rt.objs[id].elems.push(ae[j])
              j = j + 1
            }
          }
          x => {
            let __c = eval_expr(rt, env, this_v, x)
            if is_abrupt(__c) {
              return __c
            }
            rt.objs[id].elems.push(comp_value(__c))
          }
        }
        i = i + 1
      }
      normal_c(VObj(id))
    }
    EObject(props) => {
      let id = new_obj(rt, "Object", proto_of(rt, "Object"))
      let mut i = 0
      while i < props.length() {
        match props[i] {
          PropKV(k, ve) => {
            let __c = eval_expr(rt, env, this_v, ve)
            if is_abrupt(__c) {
              return __c
            }
            // 13.2.5.5 step 3: NamedEvaluation only when
            // IsAnonymousFunctionDefinition(AssignmentExpression). A comma
            // expression `(0, function(){})` is NOT one, so its value must
            // keep the empty name (fn-name-cover.js).
            let __v = if spec_is_anonymous_function_definition(ve) {
              named_evaluation(rt, comp_value(__c), sfn_name_key(k))
            } else {
              comp_value(__c)
            }
            // 12.2.6.x: the non-computed `__proto__` PropertyDefinition is a
            // SetPrototypeOf, NOT a data property. A non-object/non-null
            // value falls through to CreateDataProperty as usual. Computed
            // ["__proto__"] and shorthand/method/accessor forms are ordinary.
            if k == "__proto__" {
              // 14.3.6: a non-object/non-null __proto__ value is silently
              // ignored — no prototype change AND no own property.
              match __v {
                VObj(_) | VNull => {
                  let _ = spec_set_prototype_of(rt, VObj(id), __v)
                }
                _ => ()
              }
            } else {
              set_prop(rt, id, k, __v)
            }
          }
          PropComputed(ke, ve) => {
            let __kc = eval_expr(rt, env, this_v, ke)
            if is_abrupt(__kc) {
              return __kc
            }
            // 13.2.5.5 step 1 precedes step 6: `? ToPropertyKey` must run
            // BEFORE evaluating the value expression, and its abrupt
            // completion must propagate (computed-property-name-
            // topropertykey-before-value-evaluation.js).
            let ck = match to_property_key_checked(comp_value(__kc), rt) {
              Ok(x) => x
              Err(e) => return comp_of_flow(e)
            }
            let __c = eval_expr(rt, env, this_v, ve)
            if is_abrupt(__c) {
              return __c
            }
            let pv = if spec_is_anonymous_function_definition(ve) {
              named_evaluation(rt, comp_value(__c), sfn_name_key(ck))
            } else {
              comp_value(__c)
            }
            set_prop(rt, id, ck, pv)
          }
          PropComputedMethod(ke, params, body, kind) => {
            let __kc = eval_expr(rt, env, this_v, ke)
            if is_abrupt(__kc) {
              return __kc
            }
            let k = match to_property_key_checked(comp_value(__kc), rt) {
              Ok(x) => x
              Err(e) => return comp_of_flow(e)
            }
            let f = make_func(
              rt,
              sfn_name_key(k),
              params,
              body,
              env,
              false,
              method_is_async(kind),
              VUndefined,
              "",
            )
            mark_gen_method(rt, f, kind)
            // 15.4.1: an object-literal MethodDefinition's [[HomeObject]]
            // is the literal itself, so `super.x` resolves through
            // GetPrototypeOf(home). call_value copies `_home_obj` into the
            // environment's `_super_home` for arrows/direct eval.
            rt.funcs[func_id_of(f)].props["_home_obj"] = VObj(id)
            // A computed MethodDefinition's sourceText begins with `[`,
            // so the compact `name(){}` rendering used for ordinary
            // shorthand methods is NOT applicable (it must keep the
            // NativeFunction-syntax fallback of toString).
            rt.funcs[func_id_of(f)].props["_computed_method"] = VBool(true)
            drop_method_prototype(rt, f)
            set_prop(rt, id, k, f)
          }
          PropMethod(k, params, body, kind) => {
            let f = make_func(
              rt,
              sfn_name_key(k),
              params,
              body,
              env,
              false,
              method_is_async(kind),
              VUndefined,
              "",
            )
            mark_gen_method(rt, f, kind)
            // 15.4.1: an object-literal MethodDefinition's [[HomeObject]]
            // is the literal itself, so `super.x` resolves through
            // GetPrototypeOf(home). call_value copies `_home_obj` into the
            // environment's `_super_home` for arrows/direct eval.
            rt.funcs[func_id_of(f)].props["_home_obj"] = VObj(id)
            drop_method_prototype(rt, f)
            set_prop(rt, id, k, f)
          }
          PropAccessor(k, is_get, params, body) => {
            let prefix = if is_get { "get " } else { "set " }
            let f = make_func(
              rt,
              prefix + sfn_name_key(k),
              params,
              body,
              env,
              false,
              false,
              VUndefined,
              "",
            )
            let fid = func_id_of(f)
            // 15.4.1: object-literal accessors are non-constructors and
            // have NO own "prototype" (no MakeConstructor), so defining
            // an accessor there must not hit the C=false invariant.
            let gf = rt.funcs[fid]
            let _ = gf.props.remove("prototype")
            let _ = gf.props.remove(ch20_desc_key("prototype"))
            let mut gki = 0
            while gki < gf.keys.length() {
              if gf.keys[gki] == "prototype" {
                let _ = gf.keys.remove(gki)
              } else {
                gki = gki + 1
              }
            }
            // 15.4.1: getter/setter defined in an object literal also
            // carries [[HomeObject]] = the literal (super.x in a getter).
            rt.funcs[fid].props["_home_obj"] = VObj(id)
            if is_get {
              define_accessor(rt, id, k, fid, -1)
            } else {
              define_accessor(rt, id, k, -1, fid)
            }
          }
          PropComputedAccessor(ke, is_get, params, body) => {
            let __kc = eval_expr(rt, env, this_v, ke)
            if is_abrupt(__kc) {
              return __kc
            }
            let k = match to_property_key_checked(comp_value(__kc), rt) {
              Ok(x) => x
              Err(e) => return comp_of_flow(e)
            }
            let prefix = if is_get { "get " } else { "set " }
            let f = make_func(
              rt,
              prefix + sfn_name_key(k),
              params,
              body,
              env,
              false,
              false,
              VUndefined,
              "",
            )
            let fid = func_id_of(f)
            // 15.4.1: object-literal accessors are non-constructors and
            // have NO own "prototype" (no MakeConstructor), so defining
            // an accessor there must not hit the C=false invariant.
            let gf = rt.funcs[fid]
            let _ = gf.props.remove("prototype")
            let _ = gf.props.remove(ch20_desc_key("prototype"))
            let mut gki = 0
            while gki < gf.keys.length() {
              if gf.keys[gki] == "prototype" {
                let _ = gf.keys.remove(gki)
              } else {
                gki = gki + 1
              }
            }
            // 15.4.1: getter/setter defined in an object literal also
            // carries [[HomeObject]] = the literal (super.x in a getter).
            rt.funcs[fid].props["_home_obj"] = VObj(id)
            if is_get {
              define_accessor(rt, id, k, fid, -1)
            } else {
              define_accessor(rt, id, k, -1, fid)
            }
          }
          PropSpread(x) => {
            let __c = eval_expr(rt, env, this_v, x)
            if is_abrupt(__c) {
              return __c
            }
            let sid = obj_id_of(comp_value(__c))
            if sid >= 0 {
              let ks = own_keys(rt, sid)
              let mut j = 0
              while j < ks.length() {
                // 7.3.17 / 13.2.4.1: object spread copies enumerable own
                // properties only; hidden internal slots are never copied.
                let k = ks[j]
                let hidden = k.length() > 0 && k[0].to_int() == 0
                // 7.3.17 step 6.c: `? from.[[GetOwnProperty]](nextKey)`.
                // A Proxy's [[GetOwnProperty]] runs the
                // getOwnPropertyDescriptor trap (10.5.5), so the arena
                // flags projection ch20_is_enumerable must not be used
                // for it (object-spread-proxy-* families).
                let enumerable = if hidden {
                  false
                } else if sid < rt.objs.length() && rt.objs[sid].kind == "Proxy" {
                  let desc = match proxy_desc_of(rt, sid, k) {
                    Ok(x) => x
                    Err(f) => return comp_of_flow(f)
                  }
                  if desc is VUndefined {
                    false
                  } else {
                    to_boolean(get_value_prop(rt, desc, "enumerable"), rt)
                  }
                } else {
                  ch20_is_enumerable(rt, VObj(sid), k)
                }
                if enumerable {
                  // 7.3.17: [[Get]] on the SOURCE, so getters are observable
                  // (spread-obj-spread-order / mult-spread-getter families).
                  match get_prop_accessor(rt, VObj(sid), k) {
                    Ok(v) => set_prop(rt, id, k, v)
                    Err(f) => return comp_of_flow(f)
                  }
                }
                j = j + 1
              }
            }
          }
        }
        i = i + 1
      }
      normal_c(VObj(id))
    }
    EFunc(name, params, body, is_async, is_gen) => {
      let n = match name {
        Some(x) => x
        None => ""
      }
      // 15.2.5 / 8.4.5 NamedEvaluation: a named function expression gets a
      // fresh declarative Environment Record whose immutable binding holds
      // the function object itself. The body resolves `n` through that
      // record; assignment to it is a silent no-op in sloppy code and a
      // TypeError in strict code (CreateImmutableBinding(n, false)).
      let fenv = if n.length() > 0 { new_env(rt, env) } else { env }
      let v = make_func(
        rt,
        n,
        params,
        body,
        fenv,
        false,
        is_async,
        VUndefined,
        "",
      )
      if n.length() > 0 {
        rt.envs[fenv].vars[n] = v
        rt.envs[fenv].consts[n] = false
      }
      set_func_prop(rt, func_id_of(v), "name", VStr(n))
      // 27.7 / 10.2.4: a plain AsyncFunction is not a constructor, so
      // MakeConstructor never ran. make_func installs a prototype for
      // every non-arrow user function and cannot see is_gen; at this
      // site is_gen IS known, so remove it exactly here instead of
      // guessing from yield in the body (AsyncGeneratorFunction()
      // with an empty body must KEEP its prototype).
      if is_async && is_gen == false {
        let pfid = func_id_of(v)
        let _ = rt.funcs[pfid].props.remove("prototype")
        let _ = rt.funcs[pfid].props.remove(ch20_desc_key("prototype"))
      }
      // 15.5 / 27.4: a GeneratorFunction has NO [[Construct]] method.
      // The flag is kept in the function object's hidden props so
      // is_constructor_value (28.1.2 Reflect.construct) can see it.
      if is_gen {
        let brand = if is_async {
          "_is_async_generator"
        } else {
          "_is_generator"
        }
        rt.funcs[func_id_of(v)].props[brand] = VBool(true)
        if is_async {
          ch27_fix_async_gen_proto(rt, v)
        } else {
          ch27_fix_gen_proto(rt, v)
        }
      }
      normal_c(v)
    }
    EArrow(params, body, is_async) => {
      let b = match body {
        ABExpr(x) => [SReturn(Some(x))]
        ABBlock(s) => s
      }
      normal_c(make_func(rt, "", params, b, env, true, is_async, this_v, ""))
    }
    EClass(name, parent, elems) =>
      comp_of_result(make_class(rt, env, this_v, name, parent, elems))
    EUnary(op, x) => {
      if op == "typeof" {
        match x {
          EIdent(n) => {
            let r = resolve_binding(rt, env, n)
            if is_unresolvable_reference(r) {
              return normal_c(VStr("undefined"))
            }
            let v = match get_value(rt, r) {
              Ok(x) => x
              Err(f) => return comp_of_flow(f)
            }
            return normal_c(VStr(js_typeof(v, rt)))
          }
          _ => ()
        }
      }
      if op == "delete" {
        // 13.5.1.2 / 6.2.5: resolve through the Reference layer so a
        // nullish property base throws TypeError (RequireObjectCoercible)
        // instead of silently returning true.
        match x {
          EMember(_, _) | EIndex(_, _) => {
            let rc = match make_ref_from_expr(rt, env, this_v, x) {
              Ok(r) => delete_ref(rt, r)
              Err(f) => Err(f)
            }
            return comp_of_result(rc)
          }
          // 13.5.1.2: resolve the Reference through the normal binding
          // channel (with @@unscopables, object/global records all handled
          // by resolve_binding), then delegate to delete_ref. RBEnv gives
          // false; RBUnresolvable gives true.
          _ =>
            match x {
              EIdent(name) => {
                let r = resolve_binding(rt, env, name)
                return comp_of_result(delete_ref(rt, r))
              }
              // step 1: the operand is STILL evaluated. A non-Reference
              // result returns true, but `delete foo()` must call foo and
              // propagate its abrupt completion.
              _ => {
                let __c = eval_expr(rt, env, this_v, x)
                if is_abrupt(__c) {
                  return __c
                }
                return normal_c(VBool(true))
              }
            }
        }
      }
      let __c = eval_expr(rt, env, this_v, x)
      if is_abrupt(__c) {
        return __c
      }
      let v = comp_value(__c)
      if op == "typeof" {
        return normal_c(VStr(js_typeof(v, rt)))
      }
      if op == "void" {
        return normal_c(VUndefined)
      }
      if op == "!" {
        return normal_c(VBool(to_boolean(v, rt) == false))
      }
      // 6.1.6.1 ToNumeric: unary + / - / ~ first ToPrimitive(number),
      // then dispatch on the Number or BigInt type. BigInt object wrappers
      // and @@toPrimitive hooks returning a BigInt land here; the old
      // VBigInt-only match routed them through ToNumber and lost the type.
      if op == "+" || op == "-" || op == "~" {
        let prim = match to_primitive_input(rt, v, "number") {
          Ok(x) => x
          Err(e) => return comp_of_flow(e)
        }
        match prim {
          VBigInt(t) => {
            if op == "+" {
              return comp_of_result(
                Err(
                  FThrow(
                    error_obj(
                      rt, "TypeError", "Cannot convert a BigInt value to a number",
                    ),
                  ),
                ),
              )
            }
            if op == "-" {
              return normal_c(VBigInt(ch21_bigint_neg(t)))
            }
            return normal_c(VBigInt(ch21_bigint_bitnot(t)))
          }
          VSymbol(_) =>
            return comp_of_result(
              Err(
                FThrow(
                  error_obj(
                    rt, "TypeError", "Cannot convert a Symbol value to a number",
                  ),
                ),
              ),
            )
          _ => {
            let d = to_number(prim, rt)
            if op == "+" {
              return normal_c(VNum(d))
            }
            if op == "-" {
              return normal_c(VNum(-d))
            }
            // 6.1.6.1.2 Number::bitwiseNOT = -ToInt32(x) - 1.
            // to_integer is an Int32 projection, not ToInt32.
            // Double domain avoids the -(-2**31) Int32 overflow.
            return normal_c(VNum(0.0 - binop_int32(d).to_double() - 1.0))
          }
        }
      }
      internal_c("unsupported unary operator " + op)
    }
    EUpdate(op, x, prefix) => {
      if annexb_call_target(x, is_strict(rt)) {
        let _ = match result_of_comp(eval_expr(rt, env, this_v, x)) {
          Ok(_) => ()
          Err(f) => return comp_of_flow(f)
        }
        return comp_of_flow(
          FThrow(
            error_obj(
              rt, "ReferenceError", "Invalid assignment target (function call)",
            ),
          ),
        )
      }
      // 13.4.1 step 1: `Let lhs be ? Evaluation of UnaryExpression`.
      // GetValue(lhs) and PutValue(lhs, newValue) must use THE SAME
      // Reference; read_target + assign_target each called
      // make_ref_from_expr, so a getter that deletes its own binding
      // made the second resolve_binding fall out of the with
      // environment (S11.3.1_A5_T*, S11.4.4_A5_T*, S11.4.5_A5_T*).
      let upd_ref : Ref? = if spec_simple_target(x) {
        match make_ref_from_expr(rt, env, this_v, x) {
          Ok(r) => {
            // 13.3.1.1 / 13.4.1: a computed reference keeps its RAW
            // key value so ToPropertyKey can happen after both sides
            // are evaluated. But the SAME Reference is used for
            // GetValue AND PutValue, so resolve it exactly ONCE here —
            // otherwise the key's `toString` runs twice
            // (S11.3.*/S11.4.*_A6_T3.js assert !propKeyEvaluated).
            // RequireObjectCoercible stays BEFORE ToPropertyKey.
            match ref_require_coercible(rt, r, false) {
              Ok(_) => ()
              Err(f) => return comp_of_flow(f)
            }
            match resolve_deferred_key(rt, r) {
              Ok(rr) => Some(rr)
              Err(f) => return comp_of_flow(f)
            }
          }
          Err(f) => return comp_of_flow(f)
        }
      } else {
        None
      }
      let old = match upd_ref {
        Some(r) =>
          match get_value(rt, r) {
            Ok(v) => v
            Err(f) => return comp_of_flow(f)
          }
        None =>
          match read_target(rt, env, this_v, x) {
            Ok(v) => v
            Err(f) => return comp_of_flow(f)
          }
      }
      // 13.4.1 / 13.4.2 step 2: Let oldValue be
      // ? ToNumeric(? GetValue(lhs)). The plain `to_number` projection
      // re-ran ToPrimitive with no abrupt channel, and the postfix branch
      // returned the UNCONVERTED `old` (var x=false; var y=x++ gives
      // false instead of 0 -- S11.3.1_A4_T*.js).
      let prim = match to_primitive_input(rt, old, "number") {
        Ok(v) => v
        Err(f) => return comp_of_flow(f)
      }
      if prim is VSymbol(_) {
        return comp_of_result(
          Err(
            FThrow(
              error_obj(rt, "TypeError", "Cannot convert a Symbol to a number"),
            ),
          ),
        )
      }
      let old_num = match prim {
        VBigInt(s) => VBigInt(s)
        _ => VNum(to_number_prim(prim, rt))
      }
      // 13.4.1 step 3: +1n for a BigInt, +1 (Number) otherwise.
      let nv = match old_num {
        VBigInt(s) =>
          VBigInt(tm_dec_add(s, if op == "++" { "1" } else { "-1" }))
        VNum(d) => VNum(if op == "++" { d + 1.0 } else { d - 1.0 })
        _ => VNum(nan())
      }
      let _ = match upd_ref {
        Some(r) =>
          match put_value(rt, r, nv) {
            Ok(v) => v
            Err(f) => return comp_of_flow(f)
          }
        None =>
          match assign_target(rt, env, this_v, x, nv) {
            Ok(v) => v
            Err(f) => return comp_of_flow(f)
          }
      }
      normal_c(if prefix { nv } else { old_num })
    }
    EBinary(op, a, b) => {
      if op == "&&" || op == "||" || op == "??" {
        // 14.x: only the RIGHT operand is a tail position. Suppress the
        // flag while evaluating the left one, then restore it for b.
        let saved_tp = rt.tail_pos[0]
        rt.tail_pos[0] = false
        let __c = eval_expr(rt, env, this_v, a)
        rt.tail_pos[0] = saved_tp
        if is_abrupt(__c) {
          return __c
        }
        let av = comp_value(__c)
        if op == "&&" && to_boolean(av, rt) == false {
          return normal_c(av)
        }
        if op == "||" && to_boolean(av, rt) {
          return normal_c(av)
        }
        if op == "??" && is_undef_or_null(av) == false {
          return normal_c(av)
        }
        return eval_expr(rt, env, this_v, b)
      }
      let __ac = eval_expr(rt, env, this_v, a)
      if is_abrupt(__ac) {
        return __ac
      }
      let __bc = eval_expr(rt, env, this_v, b)
      if is_abrupt(__bc) {
        return __bc
      }
      comp_of_result(apply_binop(rt, op, comp_value(__ac), comp_value(__bc)))
    }
    EAssign(op, target, ve) => {
      if annexb_call_target(target, is_strict(rt)) {
        let _ = match result_of_comp(eval_expr(rt, env, this_v, target)) {
          Ok(_) => ()
          Err(f) => return comp_of_flow(f)
        }
        return comp_of_flow(
          FThrow(
            error_obj(
              rt, "ReferenceError", "Invalid assignment target (function call)",
            ),
          ),
        )
      }
      if op == "=" {
        // 13.15.2: evaluate the LeftHandSideExpression to a Reference FIRST,
        // then the RHS, then PutValue. Re-resolving after the RHS is not
        // equivalent: `undeclared = (this.undeclared = 5)` in strict code must
        // still throw ReferenceError even though the RHS created a global
        // property, and `with (o) { x = f() }` must keep o as the reference
        // base even if f() mutates the object.
        if spec_simple_target(target) {
          let r = match make_ref_from_expr(rt, env, this_v, target) {
            Ok(x) => x
            Err(f) => return comp_of_flow(f)
          }
          // 8.4.5: NamedEvaluation is part of evaluating the RHS, so a
          // static field initializer sees the binding name on `this`.
          let saved_cn = rt.pending_class_name[0]
          // 15.2.3.11: the synthetic binding is "*default*", but an
          // anonymous default export's SetFunctionName uses "default".
          let named_key = match target {
            EIdent(n) => if n == "*default*" { "default" } else { n }
            _ => ""
          }
          if ve is EClass(None, _, _) && named_key.length() > 0 {
            rt.pending_class_name[0] = named_key
          }
          let __c = eval_expr(rt, env, this_v, ve)
          rt.pending_class_name[0] = saved_cn
          if is_abrupt(__c) {
            return __c
          }
          let raw = comp_value(__c)
          let v = match target {
            EIdent(_) =>
              if spec_is_anonymous_function_definition(ve) {
                named_evaluation(rt, raw, named_key)
              } else {
                raw
              }
            _ => raw
          }
          // 15.7.14: a ClassFieldDefinition installs with
          // CreateDataPropertyOrThrow, not [[Set]]. Flag the single
          // PutValue so the Reference layer bypasses inherited setters
          // while keeping normal LHS resolution (derived `this`).
          let is_fd = match ve {
            EFieldInit(_, _) => true
            _ => false
          }
          let saved_fd = rt.field_define[0]
          rt.field_define[0] = is_fd
          let pr = put_value(rt, r, v)
          rt.field_define[0] = saved_fd
          let _ = match pr {
            Ok(x) => x
            Err(f) => return comp_of_flow(f)
          }
          return normal_c(v)
        }
        // 13.15.1: an AssignmentPattern is not a Reference; its RHS is
        // evaluated first and then destructured.
        let __c = eval_expr(rt, env, this_v, ve)
        if is_abrupt(__c) {
          return __c
        }
        let raw = comp_value(__c)
        let _ = match assign_pattern(rt, env, this_v, target, raw) {
          Ok(x) => x
          Err(f) => return comp_of_flow(f)
        }
        return normal_c(raw)
      }
      if op == "&&=" || op == "||=" || op == "??=" {
        // 13.15.2 / 13.15.3: evaluate the LHS to a Reference EXACTLY
        // ONCE, GetValue it, then either short-circuit or evaluate the
        // RHS and PutValue on the SAME ref. read_target + assign_target
        // resolved the computed key twice and skipped NamedEvaluation.
        if spec_simple_target(target) {
          let r = match make_ref_from_expr_compound(rt, env, this_v, target) {
            Ok(x) => x
            Err(f) => return comp_of_flow(f)
          }
          let old = match get_value(rt, r) {
            Ok(x) => x
            Err(f) => return comp_of_flow(f)
          }
          let proceed = if op == "&&=" {
            to_boolean(old, rt)
          } else if op == "||=" {
            to_boolean(old, rt) == false
          } else {
            is_undef_or_null(old)
          }
          if proceed == false {
            return normal_c(old)
          }
          let __c = eval_expr(rt, env, this_v, ve)
          if is_abrupt(__c) {
            return __c
          }
          let raw = comp_value(__c)
          let v = match target {
            EIdent(n) =>
              if spec_is_anonymous_function_definition(ve) {
                named_evaluation(rt, raw, n)
              } else {
                raw
              }
            _ => raw
          }
          let _ = match put_value(rt, r, v) {
            Ok(x) => x
            Err(f) => return comp_of_flow(f)
          }
          return normal_c(v)
        }
        let old = match read_target(rt, env, this_v, target) {
          Ok(v) => v
          Err(f) => return comp_of_flow(f)
        }
        let proceed = if op == "&&=" {
          to_boolean(old, rt)
        } else if op == "||=" {
          to_boolean(old, rt) == false
        } else {
          is_undef_or_null(old)
        }
        if proceed == false {
          return normal_c(old)
        }
        let __c = eval_expr(rt, env, this_v, ve)
        if is_abrupt(__c) {
          return __c
        }
        let v = comp_value(__c)
        let _ = match assign_target(rt, env, this_v, target, v) {
          Ok(x) => x
          Err(f) => return comp_of_flow(f)
        }
        return normal_c(v)
      }
      // 13.15.2: the LeftHandSideExpression is evaluated to a Reference
      // EXACTLY ONCE, before the RHS. read_target + assign_target used to
      // resolve it twice, doubling ToPropertyKey on computed keys and
      // re-reading base objects after the RHS (left-hand-side-property-
      // reference-topropertykey-once-*.js, S11.13.2_A7.*_T3.js).
      if spec_simple_target(target) {
        let r = match make_ref_from_expr_compound(rt, env, this_v, target) {
          Ok(x) => x
          Err(f) => return comp_of_flow(f)
        }
        let old = match get_value(rt, r) {
          Ok(x) => x
          Err(f) => return comp_of_flow(f)
        }
        let __c = eval_expr(rt, env, this_v, ve)
        if is_abrupt(__c) {
          return __c
        }
        let rhs = comp_value(__c)
        let binop = slice_str(op, 0, op.length() - 1)
        let v = match apply_binop(rt, binop, old, rhs) {
          Ok(x) => x
          Err(f) => return comp_of_flow(f)
        }
        // PutValue on the SAME ref carries the strict flag, so writing to
        // a non-extensible object / setter-less property throws TypeError.
        let _ = match put_value(rt, r, v) {
          Ok(x) => x
          Err(f) => return comp_of_flow(f)
        }
        return normal_c(v)
      }
      let old = match read_target(rt, env, this_v, target) {
        Ok(v) => v
        Err(f) => return comp_of_flow(f)
      }
      let __c = eval_expr(rt, env, this_v, ve)
      if is_abrupt(__c) {
        return __c
      }
      let rhs = comp_value(__c)
      let binop = slice_str(op, 0, op.length() - 1)
      let v = match apply_binop(rt, binop, old, rhs) {
        Ok(x) => x
        Err(f) => return comp_of_flow(f)
      }
      let _ = match assign_target(rt, env, this_v, target, v) {
        Ok(x) => x
        Err(f) => return comp_of_flow(f)
      }
      normal_c(v)
    }
    ECond(c, a, b) => {
      // 14.x: the condition is NOT a tail position, but both branches
      // inherit the caller's tail_pos (HasCallInTailPosition of each
      // AssignmentExpression). Suppress while evaluating c so a call
      // inside the condition cannot be mistaken for a tail call.
      let saved_tp = rt.tail_pos[0]
      rt.tail_pos[0] = false
      let __c = eval_expr(rt, env, this_v, c)
      rt.tail_pos[0] = saved_tp
      if is_abrupt(__c) {
        return __c
      }
      if to_boolean(comp_value(__c), rt) {
        eval_expr(rt, env, this_v, a)
      } else {
        eval_expr(rt, env, this_v, b)
      }
    }
    EMember(o, k) => {
      if o is EIdent("super") {
        return comp_of_result(
          get_value(rt, ref_super_property(rt, env, this_v, k, is_strict(rt))),
        )
      }
      let __c = eval_expr(rt, env, this_v, o)
      if is_abrupt(__c) {
        return __c
      }
      if is_opt_chain_c(__c) {
        return __c
      }
      comp_of_result(get_value(rt, ref_prop(comp_value(__c), k, is_strict(rt))))
    }
    EIndex(o, i) => {
      // 13.3.7.2 SuperProperty : super [ Expression ]. The computed form
      // is an EIndex, not an EMember; without this branch the parser's
      // EIdent("super") is evaluated as an ordinary identifier reference
      // and throws "ReferenceError: super is not defined".
      if o is EIdent("super") {
        // 13.3.7.2 step 2: GetThisBinding BEFORE evaluating the
        // computed key (which may itself contain a SuperCall).
        let chk = ref_super_property(rt, env, this_v, "", is_strict(rt))
        match check_super_this(rt, chk) {
          Ok(_) => ()
          Err(f) => return comp_of_flow(f)
        }
        let __ic = eval_expr(rt, env, this_v, i)
        if is_abrupt(__ic) {
          return __ic
        }
        let r = match super_computed_ref(rt, chk, comp_value(__ic)) {
          Ok(x) => x
          Err(f) => return comp_of_flow(f)
        }
        return comp_of_result(get_value(rt, r))
      }
      let __c = eval_expr(rt, env, this_v, o)
      if is_abrupt(__c) {
        return __c
      }
      if is_opt_chain_c(__c) {
        return __c
      }
      let __ic = eval_expr(rt, env, this_v, i)
      if is_abrupt(__ic) {
        return __ic
      }
      // 13.3.1.1 EvaluatePropertyAccessWithExpressionKey: GetValue(base)
      // and GetValue(propertyName) run first, then RequireObjectCoercible,
      // and ONLY THEN ToPropertyKey. When base is null/undefined the key's
      // throwing `toString` must never be observed
      // (postfix/prefix-increment/decrement S11.3.*_A6_T* families).
      let bv = comp_value(__c)
      if is_nullish(bv) {
        return throw_c(
          error_obj(
            rt,
            "TypeError",
            "Cannot read properties of " +
            (if bv is VNull { "null" } else { "undefined" }),
          ),
        )
      }
      let key = match to_property_key_checked(comp_value(__ic), rt) {
        Ok(k) => k
        Err(f) => return comp_of_flow(f)
      }
      comp_of_result(get_value(rt, ref_prop_runtime(bv, key, is_strict(rt))))
    }
    EOptMember(o, k) => {
      let __c = eval_expr(rt, env, this_v, o)
      if is_abrupt(__c) {
        return __c
      }
      if is_nullish(comp_value(__c)) {
        opt_chain_c()
      } else {
        comp_of_result(
          get_value(rt, ref_prop(comp_value(__c), k, is_strict(rt))),
        )
      }
    }
    EOptIndex(o, i) => {
      let __c = eval_expr(rt, env, this_v, o)
      if is_abrupt(__c) {
        return __c
      }
      if is_nullish(comp_value(__c)) {
        return opt_chain_c()
      }
      let __ic = eval_expr(rt, env, this_v, i)
      if is_abrupt(__ic) {
        return __ic
      }
      let key = match to_property_key_checked(comp_value(__ic), rt) {
        Ok(k) => k
        Err(f) => return comp_of_flow(f)
      }
      comp_of_result(
        get_value(
          rt,
          ref_prop_runtime(comp_value(__c), key, is_strict(rt)),
        ),
      )
    }
    ECall(callee_expr, arg_exprs, optional) => {
      // 13.3.7.1 SuperCall. Recognised syntactically so `super.x` keeps
      // resolving through the ordinary binding path.
      if callee_expr is EIdent("super") {
        // 13.3.7.1 step 2: GetSuperConstructor() reads F.[[Prototype]]
        // BEFORE step 3 ArgumentListEvaluation. Snapshot it in a
        // call-scoped cell; the arguments may re-point F's [[Prototype]]
        // (superCallOrder.js) without changing which constructor runs.
        let saved_sc = rt.pending_super_ctor[0]
        rt.pending_super_ctor[0] = resolve_super_ctor(rt, env)
        // 13.3.7.1 step 7 / 9.1.1.3.1: the frame whose this binding this
        // SuperCall will initialize. `super(super())` binds it during step 3
        // (ArgumentListEvaluation), so BindThisValue must then reject.
        let mut sc_fid = -1
        let mut ec0 = env
        let mut eh0 = 0
        while ec0 >= 0 && ec0 < rt.envs.length() && eh0 < 64 {
          if rt.envs[ec0].vars.contains("_derived_ctor") {
            sc_fid = func_id_of(rt.envs[ec0].vars["_derived_ctor"])
            break
          }
          if rt.envs[ec0].parent.length() == 0 {
            break
          }
          ec0 = rt.envs[ec0].parent[0]
          eh0 = eh0 + 1
        }
        let sc_frame = if sc_fid >= 0 {
          derived_uninit_env_for(rt, sc_fid)
        } else {
          derived_uninit_env_any(rt)
        }
        let argv = match eval_args(rt, env, this_v, arg_exprs) {
          Ok(v) => v
          Err(f) => {
            rt.pending_super_ctor[0] = saved_sc
            return comp_of_flow(f)
          }
        }
        let rebound = sc_frame >= 0 &&
          rt.envs[sc_frame].vars.contains("_this_uninit") &&
          (rt.envs[sc_frame].vars["_this_uninit"] is VBool(false))
        let sr = call_native(rt, this_v, "super.constructor", argv)
        rt.pending_super_ctor[0] = saved_sc
        let out = comp_of_result(sr)
        if is_abrupt(out) {
          return out
        }
        if rebound {
          return throw_c(
            error_obj(rt, "ReferenceError", "Super constructor may only be called once"),
          )
        }
        // 13.3.7.1 step 11 / 15.7.14: InitializeInstanceFields(result, F)
        // runs right after BindThisValue, before the SuperCall expression
        // produces its value. Locate the derived constructor's function id
        // from the lexical environment (an arrow may encloses the call).
        let mut fid = -1
        let mut ec = env
        let mut eh = 0
        while ec >= 0 && ec < rt.envs.length() && eh < 64 {
          if rt.envs[ec].vars.contains("_derived_ctor") {
            fid = func_id_of(rt.envs[ec].vars["_derived_ctor"])
            break
          }
          if rt.envs[ec].parent.length() == 0 {
            break
          }
          ec = rt.envs[ec].parent[0]
          eh = eh + 1
        }
        if fid >= 0 && rt.field_init_stmts.contains(fid) {
          let fs = rt.field_init_stmts[fid]
          let _ = rt.field_init_stmts.remove(fid)
          let mut fi = 0
          while fi < fs.length() {
            let fc = eval_stmt_comp(rt, env, this_v, fs[fi])
            match result_of_comp(fc) {
              Err(f) => return comp_of_flow(f)
              Ok(_) => ()
            }
            fi = fi + 1
          }
        }
        return out
      }
      // 13.3.6.2: when the callee is NOT a Reference Record (an anonymous
      // FunctionExpression / ArrowFunction / parenthesised / assignment
      // expression used directly as `f()`), EvaluateCall passes undefined
      // as thisArgument. Inheriting the current context's this_v made a
      // strict `(function(){ return this; })()` at Script top level see
      // globalThis instead of undefined (callbackfn-this.js [strict]).
      // Every Reference-bearing arm below overwrites tv via get_this_value.
      let mut tv = VUndefined
      let callee = match callee_expr {
        EMember(o, k) =>
          if o is EIdent("super") {
            let r = ref_super_property(rt, env, this_v, k, is_strict(rt))
            tv = get_this_value(r)
            match get_value(rt, r) {
              Ok(v) => v
              Err(f) => return comp_of_flow(f)
            }
          } else {
            let __c = eval_expr(rt, env, this_v, o)
            if is_abrupt(__c) {
              return __c
            }
            // 13.3.9: the short-circuit marker is a NORMAL completion,
            // so is_abrupt() does not catch it. Propagate before using
            // comp_value() as a property base.
            if is_opt_chain_c(__c) {
              return __c
            }
            let ov = comp_value(__c)
            if optional && is_nullish(ov) {
              return opt_chain_c()
            }
            let r = ref_prop(ov, k, is_strict(rt))
            tv = get_this_value(r)
            match get_value(rt, r) {
              Ok(v) => v
              Err(f) => return comp_of_flow(f)
            }
          }
        EIndex(o, i) =>
          // 13.3.7.2: super["m"](...) must resolve through the
          // [[HomeObject]] super reference AND use its thisValue as the
          // call receiver, exactly like the EMember branch above.
          if o is EIdent("super") {
            // 13.3.7.2 step 2: GetThisBinding BEFORE evaluating the
            // computed key (which may itself contain a SuperCall).
            let chk = ref_super_property(rt, env, this_v, "", is_strict(rt))
            match check_super_this(rt, chk) {
              Ok(_) => ()
              Err(f) => return comp_of_flow(f)
            }
            let __ic = eval_expr(rt, env, this_v, i)
            if is_abrupt(__ic) {
              return __ic
            }
            let r = match super_computed_ref(rt, chk, comp_value(__ic)) {
              Ok(x) => x
              Err(f) => return comp_of_flow(f)
            }
            tv = get_this_value(r)
            match get_value(rt, r) {
              Ok(v) => v
              Err(f) => return comp_of_flow(f)
            }
          } else {
            let __c = eval_expr(rt, env, this_v, o)
            if is_abrupt(__c) {
              return __c
            }
            // 13.3.9: the short-circuit marker is a NORMAL completion,
            // so is_abrupt() does not catch it. Propagate before using
            // comp_value() as a property base.
            if is_opt_chain_c(__c) {
              return __c
            }
            let ov = comp_value(__c)
            if optional && is_nullish(ov) {
              return opt_chain_c()
            }
            let __ic = eval_expr(rt, env, this_v, i)
            if is_abrupt(__ic) {
              return __ic
            }
            let key = match to_property_key_checked(comp_value(__ic), rt) {
              Ok(k) => k
              Err(f) => return comp_of_flow(f)
            }
            let r = ref_prop(ov, key, is_strict(rt))
            tv = get_this_value(r)
            match get_value(rt, r) {
              Ok(v) => v
              Err(f) => return comp_of_flow(f)
            }
          }
        EOptMember(o, k) => {
          let __c = eval_expr(rt, env, this_v, o)
          if is_abrupt(__c) {
            return __c
          }
          if is_opt_chain_c(__c) {
            return __c
          }
          let ov = comp_value(__c)
          if is_nullish(ov) {
            return opt_chain_c()
          }
          let r = ref_prop(ov, k, is_strict(rt))
          tv = get_this_value(r)
          match get_value(rt, r) {
            Ok(v) => v
            Err(f) => return comp_of_flow(f)
          }
        }
        EOptIndex(o, i) => {
          let __c = eval_expr(rt, env, this_v, o)
          if is_abrupt(__c) {
            return __c
          }
          if is_opt_chain_c(__c) {
            return __c
          }
          let ov = comp_value(__c)
          if is_nullish(ov) {
            return opt_chain_c()
          }
          let __ic = eval_expr(rt, env, this_v, i)
          if is_abrupt(__ic) {
            return __ic
          }
          let key = match to_property_key_checked(comp_value(__ic), rt) {
            Ok(k) => k
            Err(f) => return comp_of_flow(f)
          }
          let r = ref_prop(ov, key, is_strict(rt))
          tv = get_this_value(r)
          match get_value(rt, r) {
            Ok(v) => v
            Err(f) => return comp_of_flow(f)
          }
        }
        // 13.3.6.2 / 6.2.5.7: for an IdentifierReference the call's
        // thisValue is GetThisValue(ref). A Declarative/Global Environment
        // Record has WithBaseObject() = undefined (the global branch of
        // resolve_binding already stores VUndefined); an Object Environment
        // Record from `with (o)` returns o, so `with (o) { f() }` calls f
        // with o. Re-evaluating the callee expression here would lose that.
        EIdent(n) => {
          let r = resolve_binding(rt, env, n)
          tv = get_this_value(r)
          match get_value(rt, r) {
            Ok(v) => v
            Err(f) => return comp_of_flow(f)
          }
        }
        _ => {
          let __c = eval_expr(rt, env, this_v, callee_expr)
          if is_abrupt(__c) {
            return __c
          }
          if is_opt_chain_c(__c) {
            return __c
          }
          comp_value(__c)
        }
      }
      if optional && is_nullish(callee) {
        return opt_chain_c()
      }
      // 14.x Proper Tail Call. Argument evaluation is never itself a tail
      // position, so suppress the flag while walking arg_exprs; only the
      // call as a whole may be eliminated.
      let saved_tp = rt.tail_pos[0]
      rt.tail_pos[0] = false
      let argv = match eval_args(rt, env, this_v, arg_exprs) {
        Ok(v) => v
        Err(f) => {
          rt.tail_pos[0] = saved_tp
          return comp_of_flow(f)
        }
      }
      rt.tail_pos[0] = saved_tp
      if saved_tp && tail_self_callee(rt, callee) {
        return normal_c(make_tail_sentinel(rt, argv))
      }
      let saved_eval_env = rt.eval_env[0]
      // 18.2.1.1: direct eval requires a CallExpression whose callee is
      // an IdentifierReference resolving to the %eval% intrinsic. Every
      // other form ((0, eval)(...), member calls, aliases) is indirect.
      let saved_direct = rt.eval_direct[0]
      // 13.3.9: `eval?.()` goes through OptionalChain's ChainEvaluation,
      // whose EvaluateCall calls PerformEval with direct=false. Only the
      // ordinary CallExpression form is a direct eval.
      // 9.3 / 18.2.1.1: SameValue(func, %eval%) compares against the
      // CURRENT realm's intrinsic. A realm-stamped `eval` (another Realm's
      // %eval%) is a DIRECT eval only while executing INSIDE that realm;
      // reached from the main realm it is an indirect eval, so its `var`
      // declarations land on the other realm's global object.
      let cur_realm = if rt.active_realm_global.length() > 0 {
        rt.active_realm_global[0]
      } else {
        -1
      }
      let eval_vfunc = match callee {
        VFunc(fid) =>
          fid >= 0 && fid < rt.funcs.length() &&
          rt.funcs[fid].native == "eval" &&
          realm_global_of_func(rt, fid) == cur_realm
        _ => false
      }
      let is_eval_intrinsic = callee is VNative("eval") || eval_vfunc
      rt.eval_direct[0] = optional == false &&
        callee_expr is EIdent("eval") &&
        is_eval_intrinsic
      rt.eval_env[0] = env
      let call_result = comp_of_result(call_value(rt, tv, callee, argv))
      rt.eval_env[0] = saved_eval_env
      rt.eval_direct[0] = saved_direct
      call_result
    }
    ENew(callee_expr, arg_exprs) => {
      // 7.3.22 GetFunctionRealm: `new <otherRealm>.Function(...)` creates a
      // function belonging to that realm. Detect the realm through the
      // callee Reference's base WITHOUT re-evaluating any expression (only
      // a bare IdentifierName base is inspected), then pass it to
      // CreateDynamicFunction through a call-scoped cell.
      let saved_realm = rt.pending_realm[0]
      rt.pending_realm[0] = host_realm_callee(rt, env, callee_expr)
      let __c = eval_expr(rt, env, this_v, callee_expr)
      if is_abrupt(__c) {
        rt.pending_realm[0] = saved_realm
        return __c
      }
      let callee = comp_value(__c)
      let argv = match eval_args(rt, env, this_v, arg_exprs) {
        Ok(v) => v
        Err(f) => {
          rt.pending_realm[0] = saved_realm
          return comp_of_flow(f)
        }
      }
      // 12.3.3.1.1 step 2: IsConstructor is checked BEFORE [[Construct]],
      // so the TypeError is created in the caller's realm (not the callee's
      // realm marker that construct() publishes around the whole call).
      let out = comp_of_result(
        if is_constructor_value(rt, callee) == false {
          not_a_constructor(rt, callee)
        } else {
          construct(rt, callee, argv)
        },
      )
      rt.pending_realm[0] = saved_realm
      out
    }
    // 13.3.10 ImportCall: evaluate the specifier, ToString, then hand off
    // to the module loader. ImportCall never throws synchronously (all
    // failures become a rejected Promise), so this arm always produces a
    // normal Completion containing a Promise.
    EImportCall(spec_expr, options_expr, phase) => {
      // 13.3.10.2 EvaluateImportCall steps 3-5: `? Evaluation` /
      // `? GetValue` of BOTH the specifier and the options expression
      // propagate their abrupt completions SYNCHRONOUSLY with the original
      // thrown value (assign-expr-get-value-abrupt-throws.js, 2nd-param-*).
      let c = eval_expr(rt, env, this_v, spec_expr)
      if is_abrupt(c) {
        return c
      }
      let mut options : Value = VUndefined
      match options_expr {
        None => ()
        Some(oe) => {
          let oc = eval_expr(rt, env, this_v, oe)
          if is_abrupt(oc) {
            return oc
          }
          options = comp_value(oc)
        }
      }
      // step 7: NewPromiseCapability(%Promise%).
      let cap = ch27_new_pending_promise(rt)
      let pid = me_promise_id(cap)
      // steps 8-9: Completion(ToString(specifier)) + IfAbruptRejectPromise.
      let spec = match to_string_checked(comp_value(c), rt) {
        Ok(x) => x
        Err(f) => {
          ch27_reject(rt, pid, me_flow_value(rt, f))
          return normal_c(cap)
        }
      }
      // step 11: options is not undefined → Get(options, "with"),
      // EnumerableOwnProperties(attrsObj, key+value), attribute validation.
      // Every abrupt goes through IfAbruptRejectPromise (reject, not throw).
      if (options is VUndefined) == false {
        if ch27_is_object(options) == false {
          ch27_reject(
            rt,
            pid,
            error_obj(rt, "TypeError", "import() options is not an object"),
          )
          return normal_c(cap)
        }
        let attrs_obj = match get_value_slot(rt, options, "with") {
          Ok(x) => x
          Err(f) => {
            ch27_reject(rt, pid, me_flow_value(rt, f))
            return normal_c(cap)
          }
        }
        if (attrs_obj is VUndefined) == false {
          if ch27_is_object(attrs_obj) == false {
            ch27_reject(
              rt,
              pid,
              error_obj(rt, "TypeError", "import() with is not an object"),
            )
            return normal_c(cap)
          }
          let ks = match proxy_enumerable_own_keys(rt, attrs_obj) {
            Ok(x) => x
            Err(f) => {
              ch27_reject(rt, pid, me_flow_value(rt, f))
              return normal_c(cap)
            }
          }
          let mut ai = 0
          while ai < ks.length() {
            // EnumerableOwnProperties(key+value) reads each value with Get;
            // an accessor that throws must reject the capability.
            let av = match get_value_slot(rt, attrs_obj, ks[ai]) {
              Ok(x) => x
              Err(f) => {
                ch27_reject(rt, pid, me_flow_value(rt, f))
                return normal_c(cap)
              }
            }
            // 13.3.10.2 EvaluateImportCall step 11.d.v.3: ImportAttribute
            // [[Value]] must be a String. The older import ASSERTIONS
            // proposal allowed Boolean, but import attributes do not
            // (2nd-param-with-value-non-string.js includes `false`).
            match av {
              VStr(av_s) => {
                // 16.2.1.8.x CreateTextModule: `type: "text"` selects a
                // Synthetic Module Record whose default export is the raw
                // source text. Record the hint BEFORE HostResolveImported-
                // Module so module_resolve builds the right record.
                if ks[ai] == "type" && av_s == "text" {
                  rt.module_text_specs[spec] = true
                }
              }
              _ => {
                ch27_reject(
                  rt,
                  pid,
                  error_obj(
                    rt, "TypeError", "import attribute value is not a string or boolean",
                  ),
                )
                return normal_c(cap)
              }
            }
            ai = ai + 1
          }
        }
      }
      // 13.3.10.2.1 ContinueDynamicImport with phase=source: a Source Text
      // Module Record has an empty [[ModuleSource]] slot, so the promise is
      // rejected with a newly created SyntaxError. Dependencies are NOT
      // loaded and the module is NOT linked/evaluated (MDN import.source()).
      if phase == "source" {
        match module_resolve(rt, spec) {
          Ok(_) =>
            ch27_reject(
              rt,
              pid,
              error_obj(
                rt, "SyntaxError", "module does not support source phase import",
              ),
            )
          Err(f) => ch27_reject(rt, pid, me_flow_value(rt, f))
        }
        return normal_c(cap)
      }
      // Import Defer proposal, `import.defer(specifier)`: resolves to the
      // module's DEFERRED namespace object WITHOUT evaluating it. It is
      // the same cached object a static `import defer * as ns` of that
      // module receives (identity.js).
      if phase == "defer" {
        let mid = match module_resolve(rt, spec) {
          Ok(x) => x
          Err(f) => {
            ch27_reject(rt, pid, me_flow_value(rt, f))
            return normal_c(cap)
          }
        }
        if mr_is(rt, mid, "unlinked") {
          match module_link(rt, mid) {
            Ok(_) => ()
            Err(f) => {
              ch27_reject(rt, pid, me_flow_value(rt, f))
              return normal_c(cap)
            }
          }
        }
        let ns = match module_get_namespace(rt, mid, true) {
          Ok(x) => x
          Err(f) => {
            ch27_reject(rt, pid, me_flow_value(rt, f))
            return normal_c(cap)
          }
        }
        ch27_resolve(rt, pid, ns)
        return normal_c(cap)
      }
      normal_c(module_dynamic_import(rt, spec))
    }
    // 12.3.1 / 16.2.1.9: import.meta is cached per module. Script-goal
    // sources are rejected at parse time, so active is always valid here.
    ENewTarget => normal_c(env_new_target(rt, env))
    EFieldInit(x, names) => {
      // 15.7: a ClassFieldDefinition initializer runs in an implicit
      // function with [[NewTarget]] = undefined. A fresh function
      // environment record (parented to the defining lexical environment)
      // gives `new.target`, nested arrows and direct eval the correct
      // context without leaking into the constructor body.
      let fe = new_env_kind(rt, env, "function")
      rt.envs[fe].new_target = VUndefined
      // 16.2.1.7: mark the evaluation context so PerformEval can apply the
      // "eval inside an initializer" early errors to the eval Script.
      rt.envs[fe].vars["_in_field_init"] = VBool(true)
      // 15.7.14 / 9.2.1.1: a field initializer is evaluated with the
      // class's [[HomeObject]] (proto for instance fields, ctor for static
      // fields) as its home object, so `super.x` in a direct eval resolves.
      // The home is already registered on the nearest class constructor
      // environment as `_home_obj`; walk the chain rather than create one.
      let mut eh = env
      // 15.7.14: ClassFieldDefinitionEvaluation passes the class's
      // [[HomeObject]] explicitly. Static elements use F, instance fields
      // use F.prototype; a nested class definition saves/restores the cell.
      let mut home = rt.field_home[0]
      let mut hops = 0
      while home is VUndefined && eh >= 0 && eh < rt.envs.length() && hops < 64 {
        if rt.envs[eh].vars.contains("_home_obj") {
          home = rt.envs[eh].vars["_home_obj"]
        } else if rt.envs[eh].parent.length() == 0 {
          hops = 64
        } else {
          eh = rt.envs[eh].parent[0]
          hops += 1
        }
      }
      if (home is VUndefined) == false {
        rt.envs[fe].vars["_super_home"] = home
      }
      let saved_eval_env = rt.eval_env[0]
      let saved_eval_this = rt.eval_this[0]
      rt.eval_env[0] = fe
      // 15.7.14 ClassFieldDefinitionEvaluation: the initializer runs with
      // `this` = the instance (or the constructor for static fields). A
      // DIRECT eval inside it must see the same ThisBinding; leaving
      // eval_this undefined made exec_program_in substitute the global
      // object, so `static h = eval('this.g')` read undefined
      // (static-field-init-with-this.js).
      rt.eval_this[0] = this_v
      push_private_frame(rt, names, rt.private_brand[0])
      let c = eval_expr(rt, fe, this_v, x)
      pop_private_frame(rt)
      rt.eval_env[0] = saved_eval_env
      rt.eval_this[0] = saved_eval_this
      c
    }
    EImportMeta => {
      // 12.3.1 / 16.2.1.9: the [[ImportMeta]] comes from the LEXICALLY
      // enclosing Module Record (the one that created this function), not
      // from whichever module is currently on the execution stack.
      let mut mid = -1
      let mut e = env
      let mut hops = 0
      while e >= 0 && e < rt.envs.length() && hops < 1024 {
        match rt.envs[e].vars.get(char_of(0) + "module_mid") {
          Some(VNum(d)) => {
            mid = d.to_int()
            break
          }
          _ => ()
        }
        if rt.envs[e].parent.length() == 0 {
          break
        }
        e = rt.envs[e].parent[0]
        hops += 1
      }
      let active = if mid >= 0 { mid } else { rt.module_active[0] }
      if active < 0 || active >= rt.modules.length() {
        internal_c("import.meta requires an active Module Record")
      } else {
        normal_c(module_import_meta(rt, active))
      }
    }
    EYield(_) => normal_c(VUndefined)
    EYieldStar(_) => normal_c(VUndefined)
    EAwait(x) => {
      let __c = eval_expr(rt, env, this_v, x)
      if is_abrupt(__c) {
        return __c
      }
      let v = comp_value(__c)
      // 13.7.8.1 / 6.2.3.1: reuse the engine's full Await algorithm
      // (Promise + user thenable via PromiseResolve + abrupt propagation).
      // The old promise-only shortcut ignored a thenable's `then` method,
      // which top-level-await/await-awaits-thenables.js observes.
      match async_await_value(rt, v) {
        Ok(x) => normal_c(x)
        Err(f) => comp_of_flow(f)
      }
    }
    ESeq(items) => {
      let saved_tp = rt.tail_pos[0]
      let mut last = VUndefined
      let mut i = 0
      while i < items.length() {
        // 13.16 / 14.x HasCallInTailPosition: prefix operands of the
        // CommaOperator are NOT in tail position; only the final one is.
        rt.tail_pos[0] = if i == items.length() - 1 { saved_tp } else { false }
        let __c = eval_expr(rt, env, this_v, items[i])
        if is_abrupt(__c) {
          rt.tail_pos[0] = saved_tp
          return __c
        }
        last = comp_value(__c)
        i = i + 1
      }
      rt.tail_pos[0] = saved_tp
      normal_c(last)
    }
  }
}

///|
/// 15.8: ToPropertyKey of a ClassElementName. Computed names are evaluated
/// exactly once, in source order, when the class definition is evaluated —
/// never once per method installation and never once per instance.
fn class_key_value(
  rt : RT,
  env : Int32,
  this_v : Value,
  k : ClassKey,
) -> Result[String, Flow] {
  match k {
    CKName(n) => Ok(n)
    CKComputed(e) =>
      match result_of_comp(eval_expr(rt, env, this_v, e)) {
        // 15.8 / 7.1.19: ToPropertyKey on a computed ClassElementName
        // is abrupt-aware. A null-prototype object has no
        // toString/valueOf, so ToPrimitive throws TypeError
        // (computed-err-to-prop-key.js).
        Ok(v) => to_property_key_checked(v, rt)
        Err(f) => Err(f)
      }
  }
}

///|
fn make_class(
  rt : RT,
  env : Int32,
  this_v : Value,
  name : String?,
  parent : Expr?,
  elems : Array[ClassElem],
) -> Result[Value, Flow] {
  // 15.7 / 18.2.1.1: ClassDefinitionEvaluation installs a new
  // PrivateEnvironment for the whole class body (including computed keys,
  // field initializers, static blocks and methods created here). Restore
  // it on EVERY completion, abrupt or normal, so eval inside a method
  // created by this class can resolve its private names.
  let priv_names = spec_class_private_names(elems)
  // 15.7: every ClassDefinitionEvaluation allocates fresh Private Names.
  let brand = rt.private_brand_seq[0] + 1
  rt.private_brand_seq[0] = brand
  let saved_brand = rt.private_brand[0]
  rt.private_brand[0] = brand
  push_private_frame(rt, priv_names, brand)
  // 15.7.14: ClassDefinitionEvaluation creates a class scope whose
  // className binding is initialized to F BEFORE static blocks and
  // decorator expressions run (`@C.#$` inside a static block).
  let class_env = new_env_kind(rt, env, "declarative")
  let r = make_class_inner(
    rt, env, class_env, saved_brand, this_v, name, parent, elems, priv_names,
  )
  pop_private_frame(rt)
  rt.private_brand[0] = saved_brand
  r
}

///|
fn make_class_inner(
  rt : RT,
  env : Int32,
  class_env : Int32,
  outer_brand : Int32,
  this_v : Value,
  name : String?,
  parent : Expr?,
  elems : Array[ClassElem],
  priv_names : Array[String],
) -> Result[Value, Flow] {
  // 15.7.14: ClassDefinitionEvaluation creates classScope and installs an
  // uninitialized immutable className binding. ClassHeritage and computed
  // ClassElementNames are evaluated WITH classScope as the running
  // LexicalEnvironment, so closures they create capture the inner binding
  // (scope-name-lex-open-heritage family).
  match name {
    Some(n) => if n.length() > 0 { rt.envs[class_env].uninit[n] = true }
    None => ()
  }
  // 15.7.14 / 8.1.1.3.3: a derived class constructor's function
  // environment exposes GetSuperConstructor(). Keep the parent constructor
  // value on the function object so SuperCall can delegate to it.
  let mut super_ctor : Value = VUndefined
  let parent_proto = match parent {
    Some(pe) => {
      // 15.7.14 / 11.2.2: ClassHeritage is evaluated as CLASS CODE,
      // which is always strict mode. A function expression created in the
      // heritage therefore has [[Strict]] = true, so its `caller` /
      // `arguments` poison accessors and a strict `arguments.callee` read
      // throw TypeError (class/strict-mode/arguments-callee.js).
      let saved_heritage_strict = rt.strict[0]
      rt.strict[0] = true
      let pv_res = result_of_comp(eval_expr(rt, class_env, this_v, pe))
      rt.strict[0] = saved_heritage_strict
      let pv = match pv_res {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      // 15.7.14 step 6.e: superclass === null → protoParent = null,
      // constructorParent = %Function.prototype%. There is NO
      // `? Get(superclass, "prototype")` in this case. F is STILL a derived
      // constructor whose [[Prototype]] is %Function.prototype%, so
      // GetSuperConstructor() yields a non-constructor and SuperCall
      // throws TypeError (superCallInvalidBase.js).
      if pv is VNull {
        super_ctor = VObj(proto_of(rt, "Function"))
        -1
      } else {
        super_ctor = pv
        // 15.7.14 ClassDefinitionEvaluation: a non-null superclass MUST be a
        // constructor. Arrow / async / generator functions have no
        // [[Construct]], so `class extends (() => {}) {}` fails here with a
        // runtime TypeError (the parenthesized heritage is valid syntax).
        match pv {
          VNull => ()
          _ =>
            if is_constructor_value(rt, pv) == false {
              return Err(
                FThrow(
                  error_obj(
                    rt, "TypeError", "Class extends value is not a constructor",
                  ),
                ),
              )
            }
        }
        // 15.7.14 step 6.f: ? Get(superclass, "prototype") runs accessors
        // and must yield an Object or null. A plain data-slot read silently
        // skipped poison getters and fell back to %Object.prototype%.
        let pp = match get_prop_accessor(rt, pv, "prototype") {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        match pp {
          VObj(i) => i
          VNull => -1
          // Annex B.3.7: $262.IsHTMLDDA is an Object (typeof "undefined"
          // with [[IsHTMLDDA]]) whose VNative token has no arena object.
          // It is a legal superclass prototype; project it onto a stable
          // stand-in object (superclass-prototype-emulates-undefined.js).
          _ if is_html_dda_value(pp) => html_dda_shadow_id(rt)
          _ =>
            return Err(
              FThrow(
                error_obj(
                  rt, "TypeError", "Class extends value has non-object prototype",
                ),
              ),
            )
        }
      }
    }
    None => proto_of(rt, "Object")
  }
  let proto = new_obj(rt, "Object", parent_proto)
  // 15.7.14: `constructor` is the FIRST own key of the class prototype.
  // Reserve the insertion-order slot now (the constructor function does
  // not exist until all elements have been walked), then fill in the value.
  set_prop(rt, proto, "constructor", VUndefined)
  // Evaluate every computed ClassElementName once, in source order.
  // `computed[i]` records whether keys[i] came from ToPropertyKey at
  // runtime: a computed ["#m"] is an ORDINARY property, while a literal
  // #m is a PrivateIdentifier. Collapsing the two made a computed key
  // clobber the class's private element
  // (private-*-is-not-clobbered-by-computed-property.js).
  let keys : Array[String] = []
  let computed : Array[Bool] = []
  let mut ki = 0
  while ki < elems.length() {
    let k = match elems[ki] {
      CEMethod(k, _, _, _, _) => k
      CEField(k, _, _) => k
      CEAccessor(k, _, _, _, _) => k
      CEStaticBlock(_) => CKName("")
      CEDecoratorList(_) => CKName("")
    }
    let is_computed = match k {
      CKComputed(_) => true
      _ => false
    }
    let name = match class_key_value(rt, class_env, this_v, k) {
      Ok(n) => n
      Err(e) => return Err(e)
    }
    keys.push(name)
    computed.push(is_computed)
    ki = ki + 1
  }
  let field_stmts : Array[Stmt] = []
  let ctor_params : Array[Param] = []
  let ctor_body : Array[Stmt] = []
  let mut has_explicit_ctor = false
  // 15.7: a COMPUTED ['constructor'] is a normal prototype method,
  // not the constructor ClassElement (computed-property-names/class/method/
  // constructor.js). Remember it so the final proto.constructor install
  // does not overwrite the method.
  let mut has_computed_ctor = false
  // 15.7.14: F (the constructor) exists and is bound in classScope
  // BEFORE ClassElement evaluation, so static blocks / decorator
  // expressions can reference the class name. `body` / `ctor_params`
  // are arrays shared by reference with F and filled below.
  let body : Array[Stmt] = []
  let cname = match name {
    Some(n) => n
    None =>
      if rt.pending_class_name.length() > 0 {
        rt.pending_class_name[0]
      } else {
        ""
      }
  }
  if name is None {
    rt.pending_class_name[0] = ""
  }
  let ctor = make_func(
    rt,
    cname,
    ctor_params,
    body,
    class_env,
    false,
    false,
    VUndefined,
    "",
  )
  let cid = func_id_of(ctor)
  rt.funcs[cid].props["_class_strict"] = VBool(true)
  // 10.2.1 [[Call]] step 2: EVERY classConstructor (base as well as
  // derived) has no [[Call]]. `_super_ctor` only marks derived ones,
  // so `class C {}; C()` used to run the constructor body normally.
  // Hidden like `_is_method`: never appears in rt.funcs.keys.
  rt.funcs[cid].props["_is_class_ctor"] = VBool(true)
  // 15.7.14: the constructor method's [[HomeObject]] is the class
  // prototype; static elements use F itself (set on their own functions).
  rt.funcs[cid].props["_home_obj"] = VObj(proto)
  // 15.7.14: remember whether this class declares private elements.
  // SuperCall's BindThisValue uses it to reject a second initialization
  // of the same external object (private-method-double-initialisation).
  rt.funcs[cid].props["_priv_elems"] = VNum(priv_names.length().to_double())
  stamp_private_brand(rt, ctor, rt.private_brand[0])
  if cname.length() > 0 {
    env_initialize_binding(rt, class_env, cname, ctor)
    rt.envs[class_env].consts[cname] = true
  }
  let mut i = 0
  while i < elems.length() {
    let k = keys[i]
    let bk = if computed[i] { k } else { private_brand_key(rt, k) }
    match elems[i] {
      CEDecoratorList(ds) => {
        // Decorators (ES2026): each DecoratorExpression is evaluated once,
        // in source order, at class-definition evaluation. Abrupt
        // completions propagate (ClassDefinitionEvaluation uses `?`).
        // ES2026 decorators: DecoratorExpressions are lexically in the
        // ENCLOSING code, not in the class's own PrivateEnvironment, so
        // `@C.#$` inside a static block resolves `#$` against the outer
        // class's brand, not the brand of the class being decorated.
        let db = rt.private_brand[0]
        rt.private_brand[0] = outer_brand
        let mut dj = 0
        while dj < ds.length() {
          let c = eval_expr(rt, class_env, this_v, ds[dj])
          let _ = match result_of_comp(c) {
            Ok(__jsmb_v) => __jsmb_v
            Err(__jsmb_e) => return Err(__jsmb_e)
          }
          dj = dj + 1
        }
        rt.private_brand[0] = db
      }
      CEField(_, init, st) =>
        if st == false {
          let ve = match init {
            Some(x) => x
            None => EIdent("undefined")
          }
          field_stmts.push(
            // 15.7.14: bk is already the final arena key. Use a
            // COMPUTED reference so a computed ["#m"] stays an ordinary
            // property; EMember would re-resolve it through the active
            // PrivateEnvironment and clobber the class's private element.
            SExpr(
              EAssign(
                "=",
                EIndex(EThis, ELit(LStr(bk))),
                EFieldInit(ve, priv_names),
              ),
            ),
          )
        }
      CEMethod(ck, params, body, st, kind) =>
        // Only a literal ClassElementName "constructor" defines the
        // constructor method; CKComputed(e) evaluating to "constructor"
        // is an ordinary method with that name.
        if k == "constructor" &&
          st == false &&
          (match ck {
            CKName(_) => true
            _ => false
          }) {
          has_explicit_ctor = true
          let mut j = 0
          while j < params.length() {
            ctor_params.push(params[j])
            j = j + 1
          }
          let mut j2 = 0
          while j2 < body.length() {
            ctor_body.push(body[j2])
            j2 = j2 + 1
          }
        } else if st == false {
          if k == "constructor" {
            has_computed_ctor = true
          }
          let f = make_func(
            rt,
            k,
            params,
            body,
            class_env,
            false,
            method_is_async(kind),
            VUndefined,
            "",
          )
          mark_gen_method(rt, f, kind)
          rt.funcs[func_id_of(f)].props["_class_strict"] = VBool(true)
          rt.funcs[func_id_of(f)].props["_home_obj"] = VObj(proto)
          drop_method_prototype(rt, f)
          // 15.7.14 / 10.2.4: ClassElement methods get SetFunctionName
          // with the ClassElementName, including PrivateIdentifiers
          // (`this.#m.name === "#m"`).
          set_func_prop(rt, func_id_of(f), "name", VStr(sfn_name_key(k)))
          set_prop(rt, proto, bk, f)
          // 15.7 ClassElement: methods are W=true E=false C=true.
          ch20_set_flags(rt, VObj(proto), bk, true, false, true)
        }
      CEAccessor(_, is_get, params, body, st) =>
        if st == false {
          let prefix = if is_get { "get " } else { "set " }
          let f = make_func(
            rt,
            prefix + sfn_name_key(k),
            params,
            body,
            class_env,
            false,
            false,
            VUndefined,
            "",
          )
          let fid = func_id_of(f)
          rt.funcs[fid].props["_class_strict"] = VBool(true)
          rt.funcs[fid].props["_home_obj"] = VObj(proto)
          drop_method_prototype(rt, f)
          if is_get {
            define_accessor(rt, proto, bk, fid, -1)
          } else {
            define_accessor(rt, proto, bk, -1, fid)
          }
          ch20_set_flags(rt, VObj(proto), bk, false, false, true)
        }
      CEStaticBlock(_) => ()
      // 15.7.14: ClassStaticBlock evaluation belongs to the STATIC element
      // pass, in source order together with static fields / methods /
      // accessors. Running it in the instance-element pass meant the block
      // saw an empty constructor object, which is the wrong order.
    }
    i = i + 1
  }
  // 15.7.14: for a base constructor (or an implicit-super derived one),
  // InitializeInstanceFields runs before the constructor body, so splicing
  // the field statements at the head of the body is correct. An EXPLICIT
  // derived constructor has an uninitialized this at that point; its fields
  // must run immediately after the SuperCall's BindThisValue (SuperCall
  // step 11), otherwise `EThis` throws "Must call super() before accessing
  // this" before the body ever reaches super(). Defer those statements to
  // the evaluator's SuperCall path instead.
  let defer_fields = (super_ctor is VUndefined) == false &&
    has_explicit_ctor && field_stmts.length() > 0
  if defer_fields {
    rt.field_init_stmts[cid] = field_stmts
  } else {
    let mut j3 = 0
    while j3 < field_stmts.length() {
      body.push(field_stmts[j3])
      j3 = j3 + 1
    }
  }
  let mut j4 = 0
  while j4 < ctor_body.length() {
    body.push(ctor_body[j4])
    j4 = j4 + 1
  }
  // 10.2.4: `length` was computed with the still-empty param array;
  // recompute now that ClassElement evaluation filled it.
  set_func_prop(rt, cid, "length", VNum(param_length(ctor_params).to_double()))
  // 10.2.1.1 argumentsObjectNeeded: make_func cached this flag when
  // `body`/`ctor_params` were STILL EMPTY (both are filled by reference
  // above), so a class constructor referencing `arguments` never got its
  // unmapped arguments object (call-spread-mult-empty.js,
  // Promise/prototype/then/ctor-custom.js). Recompute after the fill.
  if func_needs_arguments(rt.funcs[cid].body, rt.funcs[cid].params) {
    rt.funcs[cid].props[na_key()] = VBool(true)
  }
  if (super_ctor is VUndefined) == false {
    rt.funcs[cid].props["_super_ctor"] = super_ctor
    // 15.7.14: a derived class WITHOUT an explicit constructor gets the
    // implicit `constructor(...args) { super(...args); }`. Field
    // initializers then run on an initialized `this`.
    if has_explicit_ctor == false {
      rt.funcs[cid].props["_implicit_super"] = VBool(true)
    }
  }
  set_func_prop(rt, cid, "prototype", VObj(proto))
  // 15.7.14: the class prototype object owns `constructor` (W=true,
  // E=false, C=true) pointing back at the constructor function.
  if has_computed_ctor == false {
    set_prop(rt, proto, "constructor", ctor)
    ch20_set_flags(rt, VObj(proto), "constructor", true, false, true)
  }
  // 15.7.14: a class constructor's `prototype` is W=false E=false C=false.
  ch20_set_flags(rt, VFunc(cid), "prototype", false, false, false)
  set_func_prop(rt, cid, "name", VStr(cname))
  let mut i2 = 0
  while i2 < elems.length() {
    let k = keys[i2]
    let bk = if computed[i2] { k } else { private_brand_key(rt, k) }
    match elems[i2] {
      CEMethod(_, params, b, st, kind) =>
        // 15.7.14: only a NON-static literal "constructor" is the class
        // constructor. `static constructor` (and static ['constructor'])
        // is an ordinary MethodDefinition installed on F, so it must not
        // be skipped here (grammar-static-ctor-*-valid.js, 16 cases).
        if st {
          // 15.7.14: a static MethodDefinition whose propKey is
          // "prototype" must throw TypeError. set_func_prop bypasses
          // ValidateAndApply, unlike CEField's ch20_define_prop and the
          // explicit CEAccessor check above (getter/setter-prototype.js).
          if bk == "prototype" {
            return Err(
              FThrow(
                error_obj(
                  rt, "TypeError", "Cannot define static method prototype",
                ),
              ),
            )
          }
          let f = make_func(
            rt,
            k,
            params,
            b,
            class_env,
            false,
            method_is_async(kind),
            VUndefined,
            "",
          )
          mark_gen_method(rt, f, kind)
          rt.funcs[func_id_of(f)].props["_class_strict"] = VBool(true)
          rt.funcs[func_id_of(f)].props["_home_obj"] = VFunc(cid)
          drop_method_prototype(rt, f)
          set_func_prop(rt, func_id_of(f), "name", VStr(sfn_name_key(k)))
          set_func_prop(rt, cid, bk, f)
          // 15.7 / lumen eval.rs ClassElement: a private METHOD is
          // installed non-writable (Property::data(f, false, false, ...)),
          // unlike a private FIELD (W/E/C = true). PrivateSet on a method
          // must TypeError rather than overwrite the function
          // (private-static-method-not-writable.js).
          ch20_set_flags(
            rt, VFunc(cid), bk, is_private_prop_key(bk) == false, false, true,
          )
        }
      CEField(_, init, st) =>
        if st {
          let v = match init {
            Some(x) => {
              // 15.7.14: a static field initializer's [[HomeObject]] is
              // F (the class constructor), so `super.x` inside it (and
              // inside arrows/direct eval it creates) resolves through
              // GetPrototypeOf(F), not the enclosing lexical environment.
              let saved_fh = rt.field_home[0]
              rt.field_home[0] = ctor
              let raw = match
                result_of_comp(
                  eval_expr(rt, class_env, ctor, EFieldInit(x, priv_names)),
                ) {
                Ok(__jsmb_v) => {
                  rt.field_home[0] = saved_fh
                  __jsmb_v
                }
                Err(__jsmb_e) => {
                  rt.field_home[0] = saved_fh
                  return Err(__jsmb_e)
                }
              }
              // 15.7.14 / 8.4.5 NamedEvaluation: a ClassFieldDefinition
              // whose initializer is an anonymous function definition is
              // named after the field key. The instance-field path gets
              // this from EAssign; the static path installs with
              // DefinePropertyOrThrow directly and used to skip it
              // (static-field-anonymous-function-name.js: #field / field).
              if spec_is_anonymous_function_definition(x) {
                named_evaluation(rt, raw, sfn_name_key(k))
              } else {
                raw
              }
            }
            None => VUndefined
          }
          // 15.7.14: a static field is installed with
          // DefinePropertyOrThrow(F, name, { value, writable:true,
          // enumerable:true, configurable:true }). set_func_prop bypasses
          // ValidateAndApply: `static ['prototype']` would silently
          // overwrite the non-writable/non-configurable "prototype",
          // and ordinary static fields would miss their enumerable flag.
          // 15.7.14: a PRIVATE static field is installed with
          // PrivateFieldAdd(F, name), NOT DefinePropertyOrThrow. Going
          // through the ordinary property path skipped the
          // non-extensible check (TestNonExtensibleStaticData in
          // private-class-field-on-nonextensible-objects.js) and would
          // expose the encoded private key as an ordinary property.
          if is_private_prop_key(bk) {
            match private_element_set(rt, VFunc(cid), bk, v) {
              Ok(_) => ()
              Err(e) => return Err(e)
            }
          } else {
            let d = ch20_make_desc(rt, v, true, true, true)
            let _ = match ch20_define_prop(rt, VFunc(cid), bk, d, false) {
              Ok(__jsmb_u) => __jsmb_u
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
          }
        }
      CEDecoratorList(_) => ()
      CEStaticBlock(stmts) => {
        // 15.7: a class static block is an implicit function with
        // [[NewTarget]] = undefined, distinct from the enclosing context.
        // It runs HERE (static pass, source order) with `this` = F, after
        // already-installed static elements and before later ones.
        let se = new_env_kind(rt, class_env, "function")
        rt.envs[se].new_target = VUndefined
        // 15.7.14: the static block's [[HomeObject]] is F, so
        // `super.x` resolves through GetPrototypeOf(F) and `this` is F
        // (static-init-super-property.js).
        rt.envs[se].vars["_super_home"] = ctor
        let saved_eval_env = rt.eval_env[0]
        let saved_fh = rt.field_home[0]
        rt.field_home[0] = ctor
        rt.eval_env[0] = se
        let r = unit_of_comp(eval_block_comp(rt, se, ctor, stmts))
        rt.eval_env[0] = saved_eval_env
        rt.field_home[0] = saved_fh
        let _ = match r {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
      }
      CEAccessor(_, is_get, params, b, st) =>
        if st {
          // 15.7.14: F.prototype is non-configurable; defining a static
          // accessor named "prototype" violates the ValidateAndApply
          // invariants and must throw TypeError, like static fields do
          // via ch20_define_prop (getters-non-configurable-err.js).
          if bk == "prototype" {
            return Err(
              FThrow(
                error_obj(
                  rt, "TypeError", "Cannot define static accessor prototype",
                ),
              ),
            )
          }
          // Static accessors live on the constructor (a Func value, which has
          // no accessor table). Install the function value so the element is
          // at least addressable; prototype accessors are fully implemented.
          let prefix = if is_get { "get " } else { "set " }
          let f = make_func(
            rt,
            prefix + sfn_name_key(k),
            params,
            b,
            env,
            false,
            false,
            VUndefined,
            "",
          )
          let fid = func_id_of(f)
          rt.funcs[fid].props["_class_strict"] = VBool(true)
          rt.funcs[fid].props["_home_obj"] = VFunc(cid)
          drop_method_prototype(rt, f)
          if is_get {
            define_func_accessor(rt, cid, bk, fid, -1)
          } else {
            define_func_accessor(rt, cid, bk, -1, fid)
          }
          ch20_set_flags(rt, VFunc(cid), bk, false, false, true)
        }
    }
    i2 = i2 + 1
  }
  Ok(ctor)
}

///|
/// 14.x Proper Tail Calls. A self-tail-call is reported as a sentinel Value
/// instead of recursively entering call_value; call_value rebinds params and
/// re-executes the body in a loop, so the wasm stack depth stays at one frame.
fn make_tail_sentinel(rt : RT, argv : Array[Value]) -> Value {
  // 14.x: the sentinel lives only until the enclosing FReturn/trampoline
  // consumes it, so at most one is in flight. Reuse the object (and its
  // _args Array) rather than appending two arena objects per PTC turn:
  // 100000 self-tail-calls otherwise trip tick()'s 400000-object guard.
  let key = char_of(0) + "bgen_tail_sentinel"
  let mut id = -1
  if rt.envs.length() > 0 {
    match rt.envs[0].vars.get(key) {
      Some(VObj(x)) => id = x
      _ => ()
    }
  }
  if id < 0 || id >= rt.objs.length() ||
    rt.objs[id].kind != "TailCallSentinel" {
    id = new_obj(rt, "TailCallSentinel", -1)
    if rt.envs.length() > 0 {
      rt.envs[0].vars[key] = VObj(id)
    }
    set_prop(rt, id, "_args", make_array(rt, argv))
    return VObj(id)
  }
  let aid = obj_id_of(get_prop(rt, id, "_args"))
  if aid >= 0 && aid < rt.objs.length() && rt.objs[aid].kind == "Array" {
    let ae = rt.objs[aid].elems
    while ae.length() > 0 {
      let _ = ae.pop()
    }
    let mut i = 0
    while i < argv.length() {
      ae.push(argv[i])
      i = i + 1
    }
  } else {
    set_prop(rt, id, "_args", make_array(rt, argv))
  }
  VObj(id)
}

///|
fn is_tail_sentinel(rt : RT, v : Value) -> Bool {
  match v {
    VObj(id) =>
      id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "TailCallSentinel"
    _ => false
  }
}

///|
fn tail_sentinel_args(rt : RT, v : Value) -> Array[Value] {
  array_elems(rt, get_prop(rt, obj_id_of(v), "_args"))
}

///|
/// Restrict elimination to a plain (non-native, non-async, non-generator)
/// function tail-calling ITSELF. Mutual/other tail calls keep the ordinary
/// bounded call behaviour, which is honest and cannot over-claim TCO.
fn tail_self_callee(rt : RT, callee : Value) -> Bool {
  if rt.tail_fn[0] < 0 {
    return false
  }
  match callee {
    VFunc(fid) =>
      fid == rt.tail_fn[0] &&
      fid >= 0 &&
      fid < rt.funcs.length() &&
      rt.funcs[fid].native.length() == 0 &&
      rt.funcs[fid].is_async == false &&
      rt.funcs[fid].is_generator == false
    _ => false
  }
}

///|
/// 11.2.1: the longest leading sequence of StringLiteral ExpressionStatements
/// is the Directive Prologue; a "use strict" member makes the function strict.
fn body_is_strict(body : Array[Stmt]) -> Bool {
  let mut i = 0
  while i < body.length() {
    match body[i] {
      SExpr(ELit(LStr(s))) => {
        if s == "use strict" {
          return true
        }
        i = i + 1
      }
      _ => return false
    }
  }
  false
}

///|
/// 9.3 / 7.3.22: publish the callee's Realm into call-scoped cells before
/// dispatching, and restore on EVERY exit path (including recursion).
/// A realm-specific built-in is a VFunc carrying `\0realm_err_ctor` (the
/// realm's TypeError constructor) and `\0realm_home_proto` (its own
/// intrinsic prototype for brand checks).
fn call_value(
  rt : RT,
  this_v : Value,
  callee : Value,
  args : Array[Value],
) -> Result[Value, Flow] {
  let saved_err = rt.active_realm_err[0]
  let saved_home = rt.active_realm_home[0]
  let saved_g = rt.active_realm_global[0]
  match callee {
    VFunc(fid) =>
      if fid >= 0 && fid < rt.funcs.length() {
        match rt.funcs[fid].props.get(char_of(0) + "realm_err_ctor") {
          Some(ec) => rt.active_realm_err[0] = ec
          _ => ()
        }
        match rt.funcs[fid].props.get(char_of(0) + "realm_home_proto") {
          Some(VNum(d)) => rt.active_realm_home[0] = d.to_int()
          _ => ()
        }
        let rg = realm_global_of_func(rt, fid)
        if rg >= 0 {
          rt.active_realm_global[0] = rg
        }
      }
    _ => ()
  }
  let out = call_value_inner(rt, this_v, callee, args)
  rt.active_realm_err[0] = saved_err
  rt.active_realm_home[0] = saved_home
  rt.active_realm_global[0] = saved_g
  out
}

///|
fn call_value_inner(
  rt : RT,
  this_v : Value,
  callee : Value,
  args : Array[Value],
) -> Result[Value, Flow] {
  match callee {
    VNative(name) => call_native(rt, this_v, name, args)
    VFunc(fid) => {
      if fid < 0 || fid >= rt.funcs.length() {
        return Err(FThrow(error_obj(rt, "TypeError", "invalid function")))
      }
      let f = rt.funcs[fid]
      // 10.2.1 / 15.7.14: a derived class constructor has NO [[Call]].
      // `construct` sets `construct_target` before invoking call_value, so
      // an undefined target here means this is a plain call (including
      // .apply / .call / bound invocation) and must throw TypeError.
      if (f.props.contains("_super_ctor") || f.props.contains("_is_class_ctor")) &&
        rt.construct_target[0] is VUndefined {
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "Class constructor cannot be invoked without 'new'",
            ),
          ),
        )
      }
      // 20.2.3 bound functions: a bound `this` overrides the call-site
      // receiver and `_bound_args` prepends partial arguments.
      // 10.2.1 OrdinaryCallBindThis: strict functions receive the raw
      // thisArgument; non-strict functions substitute globalThis for
      // undefined/null and box every other primitive with ToObject.
      // `f.strict` (creation context) AND `body_is_strict` (Use Strict
      // Directive) must agree with the strictness used for the call below.
      // 9.3.1 [[Call]] for a built-in function passes thisArgument
      // straight through: OrdinaryCallBindThis (sloppy global substitution
      // / ToObject boxing) applies only to ECMAScript function objects.
      // A native getter such as "RegExp.prototype.flags" must therefore see
      // `get.call(undefined)` as undefined and throw its own TypeError.
      let strict_fn = f.strict ||
        body_is_strict(f.body) ||
        f.native.length() > 0
      let tv = if f.is_arrow && f.bound_this.length() > 0 {
        f.bound_this[0]
      } else if f.bound_this.length() > 0 &&
        (is_nullish(f.bound_this[0]) == false ||
          (strict_fn && (f.bound_this[0] is VUndefined) == false)) {
        // A strict target keeps VNull; a VUndefined boundThis on a
        // strict (native) built-in still uses the call-site receiver.
        f.bound_this[0]
      } else if f.bound_this.length() > 0 && strict_fn == false &&
        (f.bound_this[0] is VNull) {
        // 10.2.1 OrdinaryCallBindThis: a SLOPPY target of bind(null)
        // receives globalThis. Keep this narrow — bound_this also carries
        // captured lexical this for generators / async frames, where a
        // broad substitution recursed into the harness (batch 128
        // regression: "Maximum call stack size exceeded" in 15 fixtures).
        let g = if rt.active_realm_global.length() > 0 &&
          rt.active_realm_global[0] >= 0 {
          rt.active_realm_global[0]
        } else {
          rt.global[0]
        }
        VObj(g)
      } else if strict_fn {
        this_v
      } else if is_nullish(this_v) {
        // 10.2.1 OrdinaryCallBindThis: sloppy null/undefined `this`
        // becomes the CURRENT realm's globalThis, not the main realm's.
        let g = if rt.active_realm_global.length() > 0 &&
          rt.active_realm_global[0] >= 0 {
          rt.active_realm_global[0]
        } else {
          rt.global[0]
        }
        VObj(g)
      } else {
        ch20_to_object_value(rt, this_v)
      }
      let fargs : Array[Value] = []
      if f.props.contains("_bound_args") {
        let bel = array_elems(rt, f.props["_bound_args"])
        let mut bi = 0
        while bi < bel.length() {
          fargs.push(bel[bi])
          bi = bi + 1
        }
      }
      let mut ai = 0
      while ai < args.length() {
        fargs.push(args[ai])
        ai = ai + 1
      }
      if f.props.contains("_wrapped_target") {
        // 3.1.4 WrappedFunction exotic object [[Call]]: GetWrappedValue
        // each argument (primitives pass, callables become fresh wrappers,
        // other objects throw), Call the inner callable with undefined
        // `this`, then wrap the abrupt completion AND the result back
        // into the caller realm.
        let inner_args : Array[Value] = []
        let mut wi = 0
        while wi < fargs.length() {
          // 3.1.4 [[Call]] step: arguments are wrapped INTO the callee
          // (inner) realm, recovered from the wrapped target's realm
          // marker — NOT into the caller realm of this wrapper.
          let inner_realm = realm_marker_of(rt, f.props["_wrapped_target"])
          let a = match sr_get_wrapped_value(rt, fargs[wi], inner_realm) {
            Ok(x) => x
            Err(_) =>
              return Err(
                FThrow(
                  error_obj(rt, "TypeError", "WrappedFunction argument cannot be wrapped"),
                ),
              )
          }
          inner_args.push(a)
          wi = wi + 1
        }
        let target = f.props["_wrapped_target"]
        match call_value(rt, VUndefined, target, inner_args) {
          Err(_) =>
            return Err(
              FThrow(error_obj(rt, "TypeError", "WrappedFunction call failed")),
            )
          Ok(r) => {
            // 3.1.4: the result crosses back into this wrapper's own
            // (caller) realm, recorded at WrappedFunctionCreate time.
            let caller_err = match f.props.get(char_of(0) + "wf_caller_err") {
              Some(x) => x
              None => VUndefined
            }
            return sr_get_wrapped_value(rt, r, caller_err)
          }
        }
      }
      if f.native.length() > 0 {
        // 9.3 / 10.2.4: the realm context was published by call_value's
        // wrapper, so a realm-specific %ThrowTypeError% stamps its
        // TypeError with that realm's constructor.
        return call_native(rt, tv, f.native, fargs)
      }
      // 27.4.1.1: calling a GeneratorFunction does NOT execute the body;
      // it creates a Generator object whose context is started lazily by
      // the first `next` (gen_start in gen_runtime.mbt).
      // 27.6.1.1 AsyncGeneratorMethod / async function*: distinct object
      // brand, same suspended CEK state. Checked before the synchronous
      // generator branch so `async *m()` never produces a plain IteratorResult.
      if f.props.contains("_is_async_generator") {
        return gen_create(rt, fid, tv, fargs, true)
      }
      if f.props.contains("_is_generator") || gen_stmts_has_yield(f.body) {
        return gen_create(rt, fid, tv, fargs, false)
      }
      // 9.1.1.3 Function Environment Record: `var` declarations in the
      // body resolve here, not into a block or the global object.
      // A [[Construct]] call's function env is inspected after the body by
      // derived_this_uninit / derived_bound_this, so it must not be recycled.
      let recyclable = f.props.contains(er_key()) &&
        f.is_async == false &&
        f.props.contains("_home_obj") == false &&
        f.props.contains("_super_ctor") == false &&
        rt.construct_target[0] is VUndefined
      let env_mark = env_frame_mark(rt)
      let env = new_env_kind(rt, f.env, "function")
      // 10.2.1.1 FunctionDeclarationInstantiation: a NON-SIMPLE parameter
      // list gets a separate parameterEnv (here `env`) and varEnv (`venv`).
      // Default-value expressions evaluated by bind_params close over the
      // parameterEnv and therefore cannot see the body's `var` bindings
      // (scope-paramsbody-var-open.js). Simple lists keep one env.
      let venv = if has_non_simple_params(f.params) {
        let ve = new_env_kind(rt, env, "function")
        // 10.2.1.1 / 19.2.1.3: the running execution context's
        // VariableEnvironment is `ve`, while parameter expressions see
        // `env` as LexicalEnvironment. Record it so direct eval inside a
        // default expression resolves the correct varEnv.
        rt.envs[env].vars["_var_env"] = VNum(ve.to_double())
        ve
      } else {
        env
      }
      // 13.3.7.1: the object bound by SuperCall (may differ from tv when
      // the base constructor returned an object). [[Construct]] adopts it.
      let mut super_this : Value = VUndefined
      rt.envs[env].this_mode_lexical = f.is_arrow
      rt.envs[venv].this_mode_lexical = f.is_arrow
      // 19.2.1.3 EvalDeclarationInstantiation: a parameter named
      // `arguments` conflicts with a var-scoped `arguments` declared by a
      // direct eval in a default-parameter expression. The parameter list
      // is known BEFORE bind_params runs (the eval happens during binding),
      // so record the fact as an internal environment marker. It is not a
      // JS-visible property, and arrows (no arguments object) need it too.
      let mut pi0 = 0
      while pi0 < f.params.length() {
        let pn : Array[String] = []
        match f.params[pi0] {
          PSimple(n) | PDefault(n, _) | PRest(n) => pn.push(n)
          PPattern(pat) | PPatternDefault(pat, _) | PRestPattern(pat) =>
            spec_pat_names(pat, pn)
        }
        let mut ni = 0
        while ni < pn.length() {
          if pn[ni] == "arguments" {
            rt.envs[env].vars["_param_arguments"] = VBool(true)
            rt.envs[venv].vars["_param_arguments"] = VBool(true)
          }
          ni = ni + 1
        }
        pi0 = pi0 + 1
      }
      // 9.1.1.3.5 GetSuperBase: only methods defined in a class body
      // carry a [[HomeObject]]; the arrow-created lexical chain inherits it.
      if f.props.contains("_home_obj") {
        rt.envs[env].vars["_super_home"] = f.props["_home_obj"]
        rt.envs[venv].vars["_super_home"] = f.props["_home_obj"]
      }
      // 10.2.1 OrdinaryCallBindThis: consume the [[Construct]] newTarget
      // exactly once. Arrows inherit lexically from creation time.
      let nt = rt.construct_target[0]
      rt.construct_target[0] = VUndefined
      let ntv = if f.is_arrow { f.new_target } else { nt }
      rt.envs[env].new_target = ntv
      rt.envs[venv].new_target = ntv
      // 10.2.1 / 8.2.6: FunctionDeclarationInstantiation creates a mutable
      // binding for EVERY var-declared name before any body statement runs.
      let vnames : Array[String] = []
      spec_var_declared_names_stmts(f.body, vnames)
      // B.3.3.4 Changes to FunctionDeclarationInstantiation: Annex B
      // block-level FunctionDeclarations contribute a var-scoped shadow
      // binding here, published by hoist_func_decls when the block runs.
      let f_annex : Array[String] = []
      spec_annexb_block_func_names(f.body, f_annex)
      let f_blk : Array[String] = []
      spec_eval_lexical_blockers(f.body, f_blk)
      // B.3.3.4 / B.3.3.1 "skip-param": a parameter name is already a
      // var binding created by FunctionDeclarationInstantiation, so the
      // Annex B shadow binding must neither be created nor published.
      // R103 made publish a true SetMutableBinding; the blocker set is
      // now the ONLY correct place to express this suppression.
      // Parameter names belong to the FunctionBody channel ONLY; putting
      // them into _b33_annexb_blockers also suppresses the eval channel
      // (func-*-no-skip-param family). Keep them in their own key.
      let f_params : Array[String] = []
      spec_param_names(f.params, f_params)
      // 10.2.1.1 step 22: argumentsObjectNeeded appends "arguments" to
      // parameterNames for every non-arrow function. B.3.3.4's skip-param
      // check must see it too, otherwise an Annex B block function named
      // `arguments` is published over the arguments object.
      if f.is_arrow == false && array_has(f_params, "arguments") == false {
        f_params.push("arguments")
      }
      let mut f_ppacked = "\u{1}"
      let mut fpi = 0
      while fpi < f_params.length() {
        f_ppacked = f_ppacked + f_params[fpi] + "\u{1}"
        fpi = fpi + 1
      }
      rt.envs[venv].vars["_b33_param_blockers"] = VStr(f_ppacked)
      let mut f_packed = "\u{1}"
      let mut fbi = 0
      while fbi < f_blk.length() {
        f_packed = f_packed + f_blk[fbi] + "\u{1}"
        fbi = fbi + 1
      }
      rt.envs[venv].vars["_b33_annexb_blockers"] = VStr(f_packed)
      let f_sloppy = (f.strict || body_is_strict(f.body)) == false
      let f_had = rt.envs[venv].vars.contains("_b33_annexb")
      if f_sloppy && f_annex.length() > 0 {
        rt.envs[venv].vars["_b33_annexb"] = VBool(true)
      }
      let mut fi = 0
      while fi < f_annex.length() {
        // Annex B is web-legacy semantics: a strict FunctionBody never
        // creates the var-scoped shadow bindings (onlystrict family).
        // B.3.3.1 step 1.a.ii (skip-param): when F is a formal parameter
        // name, NO var-scoped shadow binding may be created at all. The
        // publication path already consults _b33_param_blockers, but the
        // FunctionBody hoisting loop used to create an `undefined` binding
        // in the separate varEnv anyway, shadowing the parameter's default
        // value (block-decl-func-skip-dft-param family, 8 cases).
        let is_param = str_contains(f_ppacked, "\u{1}" + f_annex[fi] + "\u{1}")
        if f_sloppy &&
          is_param == false &&
          annexb_eval_blocked(rt, venv, f_annex[fi]) == false {
          vnames.push(f_annex[fi])
        }
        fi = fi + 1
      }
      // 11.2.2 / 18.2.1: direct eval inherits the caller's environment.
      let saved_eval_env = rt.eval_env[0]
      let saved_eval_this = rt.eval_this[0]
      let saved_pb = rt.private_brand[0]
      rt.private_brand[0] = f.private_brand[0]
      rt.eval_env[0] = env
      rt.eval_this[0] = tv
      // 8.1.1.3.3 GetSuperConstructor: only derived (class) constructors
      // expose a `super` binding. Arrows created inside the constructor
      // resolve it lexically through this function environment, which is
      // what makes `() => super()` callable from an iterator return hook.
      if f.props.contains("_super_ctor") {
        // NOTE: no `super` binding is installed. Only SuperCall
        // (`super(...)`) is recognised syntactically by eval_expr; a
        // SuperProperty still resolves through the ordinary binding path,
        // preserving the established behaviour without fabricating a
        // [[HomeObject]]-less reference.
        rt.envs[env].vars["_super_ctor"] = f.props["_super_ctor"]
        rt.envs[env].vars["_super_this"] = tv
        rt.envs[env].vars["_derived_ctor"] = VFunc(fid)
        // 9.1.1.3.4 GetThisBinding: a derived constructor's
        // [[ThisBindingStatus]] is `uninitialized` until SuperCall runs.
        rt.envs[env].vars["_this_uninit"] = VBool(true)
        if f.props.contains("_implicit_super") {
          // 15.7.14: `constructor(...args) { super(...args); }`. This is a
          // SuperCall (Construct), NOT an ordinary [[Call]] of the parent
          // constructor — subclassing builtins depends on the distinction.
          // 13.3.7.1 step 2: GetSuperConstructor() is relative to THIS
          // constructor, not to an outer SuperCall that is still in flight
          // (an implicit-super class used as another class's superclass).
          // Mirror ECall's save / publish / restore around the call.
          let saved_sc_impl = rt.pending_super_ctor[0]
          rt.pending_super_ctor[0] = resolve_super_ctor(rt, env)
          let r = call_native(rt, tv, "super.constructor", fargs)
          rt.pending_super_ctor[0] = saved_sc_impl
          match r {
            Ok(v) => super_this = v
            Err(e) => {
              env_frame_end(rt, env_mark, recyclable)
              return Err(e)
            }
          }
        }
      }
      // 10.2.1 / 9.2.7: an ArrowFunction has NO own `arguments` binding;
      // it resolves lexically to the nearest non-arrow function.
      let needs_arguments = f.is_arrow == false && f.props.contains(na_key())
      let arguments_obj = if needs_arguments == false {
        VUndefined
      } else {
        let ao = make_array(rt, fargs)
        // 10.4.4 Arguments Exotic Objects: tag the hidden slot so
        // Object.prototype.toString's builtinTag can report "Arguments"
        // without changing the arena kind (Array fast paths stay intact).
        set_prop(rt, obj_id_of(ao), char_of(0) + "arguments", VBool(true))
        // 10.4.4: [[Prototype]] of an arguments exotic object is
        // %Object.prototype%, NOT %Array.prototype%. Keeping the Array
        // prototype made `Get(arguments, "join")` return the callable
        // Array.prototype.join, so Array.prototype.toString called it
        // and produced "" instead of "[object Arguments]"
        // (non-callable-join-string-tag.js). The arena kind stays
        // "Array" for dense elems / own length / builtinTag detection.
        rt.objs[obj_id_of(ao)].proto[0] = proto_of(rt, "Object")
        // 9.4.4.6/7 (S7/S22): arguments exotic owns @@iterator, the SAME
        // function object as Array.prototype.values. %Object.prototype%
        // has no such member (mapped/unmapped/Symbol.iterator.js use
        // verifyProperty, which reads the OWN descriptor).
        let a_it = to_property_key(VSymbol("Symbol.iterator"), rt)
        set_prop(rt, obj_id_of(ao), a_it, VNative("Array.prototype.values"))
        ch20_set_flags(rt, ao, a_it, true, false, true)
        ao
      }
      if needs_arguments {
        rt.envs[env].vars["arguments"] = arguments_obj
        // 10.4.4.2 CreateMappedArgumentsObject: only a sloppy function
        // with a SIMPLE parameter list gets a [[ParameterMap]]. Each
        // index below the actual argument count shares a cell with its
        // formal parameter; duplicate names keep only their first index.
        let sloppy = f.strict == false &&
          body_is_strict(f.body) == false &&
          f.props.contains("_class_strict") == false
        let mut simple = true
        let mut pj = 0
        while pj < f.params.length() {
          match f.params[pj] {
            PSimple(_) => ()
            _ => simple = false
          }
          pj = pj + 1
        }
        if sloppy && simple {
          let aid = obj_id_of(arguments_obj)
          let seen : Array[String] = []
          let mut mi = 0
          while mi < f.params.length() && mi < fargs.length() && mi < 8 {
            match f.params[mi] {
              PSimple(n) => {
                let mut dup = false
                let mut sj = 0
                while sj < seen.length() {
                  if seen[sj] == n {
                    dup = true
                  }
                  sj = sj + 1
                }
                if dup == false {
                  seen.push(n)
                  rt.objs[aid].props[args_pmap_key(mi.to_string())] = VStr(n)
                }
              }
              _ => ()
            }
            mi = mi + 1
          }
          rt.objs[aid].props[char_of(0) + "pmap_env"] = VNum(env.to_double())
          rt.envs[env].vars[char_of(0) + "arguments_obj"] = VNum(
            aid.to_double(),
          )
        }
      }
      let saved = rt.strict[0]
      rt.strict[0] = f.strict ||
        body_is_strict(f.body) ||
        f.props.contains("_class_strict")
      // 18.2.1.1: restore the function's captured PrivateEnvironment for
      // the duration of the call so direct eval inside the body inherits it.
      let pe_base = rt.private_env.length()
      let mut pi = 0
      while pi < f.private_names.length() {
        let pb = if pi < f.private_env_brands.length() {
          f.private_env_brands[pi]
        } else {
          f.private_brand[0]
        }
        push_private_frame(rt, f.private_names[pi], pb)
        pi = pi + 1
      }
      // 10.4.4.1 CreateUnmappedArgumentsObject also installs the
      // %ThrowTypeError% poison-pill accessors, for ANY function whose
      // parameter list is non-simple (not just strict code). The mapped
      // arguments object is the only one carrying a [[ParameterMap]] on
      // the function environment, so its absence identifies the unmapped
      // variant (unique-per-realm-non-simple.js).
      let unmapped = f.is_arrow == false &&
        obj_id_of(arguments_obj) >= 0 &&
        rt.envs[env].vars.contains(char_of(0) + "arguments_obj") == false
      // 10.2.4: use the %ThrowTypeError% of the function's OWN realm.
      let tte = match f.props.get("_realm_tte") {
        Some(VNum(d)) => d.to_int()
        _ => rt.throw_type_error[0]
      }
      // 10.4.4.2: strict arguments objects own poison-pill accessors.
      if f.is_arrow == false && (rt.strict[0] || unmapped) && tte >= 0 {
        let aid = obj_id_of(arguments_obj)
        // 10.4.4.1 / ES2017+: ONLY `callee` is a poison pill; an own
        // "caller" is absent (arguments-caller.js [strict]).
        define_accessor(rt, aid, "callee", tte, tte)
        ch20_set_flags(rt, arguments_obj, "callee", false, false, false)
      } else if f.is_arrow == false && unmapped == false {
        // 10.4.4.2 step 12: a non-strict (mapped) arguments object owns
        // a `callee` DATA property whose value is the executing function,
        // writable:true / enumerable:false / configurable:true. Only the
        // strict path above installs the %ThrowTypeError% accessors;
        // without this, `arguments.callee === f` was undefined
        // (arguments-object/S10.6_A4.js).
        let aid = obj_id_of(arguments_obj)
        set_prop(rt, aid, "callee", VFunc(fid))
        ch20_set_flags(rt, arguments_obj, "callee", true, false, true)
      }
      // 9.4 Execution Contexts: bound the JS call stack BEFORE entering a
      // FunctionBody. An unbounded recursion used to overflow the WASM host
      // stack and abort the entire test executable.
      if rt.call_depth[0] >= max_call_depth() {
        restore_private_env(rt, pe_base)
        rt.strict[0] = saved
        rt.eval_env[0] = saved_eval_env
        rt.eval_this[0] = saved_eval_this
        rt.private_brand[0] = saved_pb
        return Err(
          FThrow(
            error_obj(rt, "RangeError", "Maximum call stack size exceeded"),
          ),
        )
      }
      rt.call_depth[0] = rt.call_depth[0] + 1
      let saved_tail_fn = rt.tail_fn[0]
      rt.tail_fn[0] = fid
      // 14.x Proper Tail Call loop: a self-tail-call is a sentinel Value,
      // NOT another wasm frame. Re-running the body here keeps the JS stack
      // flat while still observing every iteration's side effects.
      let mut cur_args = fargs
      let mut result : Result[Value, Flow] = Ok(VUndefined)
      let mut looping = true
      while looping {
        looping = false
        let mut hi = 0
        while hi < vnames.length() {
          rt.envs[venv].vars[vnames[hi]] = VUndefined
          hi = hi + 1
        }
        // 10.2.1.1: a `var arguments` declaration does NOT erase the
        // arguments object — FunctionDeclarationInstantiation creates the
        // binding AFTER var hoisting. Re-install it on every loop iteration
        // (S13_A15_T4: `return typeof arguments; var arguments = ...`).
        if needs_arguments {
          rt.envs[venv].vars["arguments"] = arguments_obj
        }
        if needs_arguments {
          let aid = obj_id_of(arguments_obj)
          let ae = rt.objs[aid].elems
          while ae.length() > 0 {
            let _ = ae.pop()
          }
          let mut ki = 0
          while ki < cur_args.length() {
            ae.push(cur_args[ki])
            ki = ki + 1
          }
        }
        let mut proceed = true
        // 19.2.1.3: an arrow function has NO VariableEnvironment of its
        // own; a direct eval inside its parameter list declares vars in the
        // enclosing varEnv. Only non-lexical function environments guard
        // the `var arguments` conflict during parameter binding.
        if f.is_arrow == false {
          rt.envs[env].vars["_in_param_binding"] = VBool(true)
        }
        match bind_params(rt, env, f.params, cur_args) {
          Err(e) => {
            // 27.7.5.1 AsyncFunctionStart: an abrupt completion from
            // FunctionDeclarationInstantiation (including a default
            // parameter expression) rejects the async result promise;
            // it never surfaces synchronously to the caller.
            result = match e {
              FThrow(v) if f.is_async => Ok(make_rejected_promise(rt, v))
              _ => Err(e)
            }
            proceed = false
          }
          Ok(_) => ()
        }
        let _ = rt.envs[env].vars.remove("_in_param_binding")
        // Body statements (and direct eval inside them) run in varEnv.
        rt.eval_env[0] = venv
        if proceed {
          // Tier-1 bytecode JIT: compile the FunctionBody once per function
          // id and dispatch it in tier1_vm.mbt. Uncompilable bodies stay on
          // the AST tier; both tiers produce the same Completion Record.
          let r = if f.is_async && f.is_arrow == false {
            // 27.7.5.1 AsyncFunctionStart: run the body on the CEK
            // machine so Await is a REAL suspension and the result
            // promise settles from a microtask reaction job.
            af_start(rt, fid, venv, tv, f.body)
          } else {
            match unit_of_comp(tier1_body(rt, fid, venv, tv, f.body)) {
            Ok(_) =>
              if f.is_async {
                Ok(make_promise(rt, VUndefined))
              } else {
                Ok(VUndefined)
              }
            Err(FReturn(v)) =>
              if is_tail_sentinel(rt, v) && f.is_async == false {
                cur_args = tail_sentinel_args(rt, v)
                looping = true
                Ok(VUndefined)
              } else if f.is_async {
                Ok(make_promise(rt, v))
              } else {
                Ok(v)
              }
            // 27.2.1.3: an abrupt throw from an async body REJECTS its
            // result promise; it must never surface synchronously.
            Err(FThrow(v)) =>
              if f.is_async {
                Ok(make_rejected_promise(rt, v))
              } else {
                Err(FThrow(v))
              }
            Err(e) => Err(e)
          }
          }
          // [[Construct]] returns the SuperCall-bound this when the body
          // returns no object (15.7.14 / 10.2.2).
          let r = match super_this {
            VObj(_) | VFunc(_) =>
              match r {
                Ok(VUndefined) => Ok(super_this)
                _ => r
              }
            _ => r
          }
          if looping == false {
            result = r
          }
        }
      }
      rt.tail_fn[0] = saved_tail_fn
      if f_sloppy && f_had == false {
        let _ = rt.envs[venv].vars.remove("_b33_annexb")
        let _ = rt.envs[venv].vars.remove("_b33_annexb_blockers")
      }
      rt.call_depth[0] = rt.call_depth[0] - 1
      restore_private_env(rt, pe_base)
      rt.strict[0] = saved
      rt.eval_env[0] = saved_eval_env
      rt.eval_this[0] = saved_eval_this
      rt.private_brand[0] = saved_pb
      env_frame_end(rt, env_mark, recyclable)
      result
    }
    VObj(id) =>
      if id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "Proxy" {
        // 10.5.8.1 [[Call]] ( thisArgument, argumentsList ).
        // proxy_chain_trap is 10.5.5.1 GetMethod on the handler across the
        // whole [[ProxyTarget]] chain; None means no apply trap anywhere,
        // so the innermost leaf is the Call target.
        let owner : Array[Int32] = []
        match proxy_chain_trap(rt, id, "apply", owner) {
          Ok(Some(t)) => {
            let oid = owner[0]
            let arg_array = make_array(rt, args)
            call_value(rt, proxy_handler(rt, oid), t, [
              proxy_target(rt, oid),
              this_v,
              arg_array,
            ])
          }
          Ok(None) => call_value(rt, this_v, proxy_chain_leaf(rt, id), args)
          Err(e) => Err(e)
        }
      } else {
        // 20.2.2: %Function.prototype% accepts any arguments and
        // returns undefined; it has no [[Construct]].
        if id == proto_of(rt, "Function") {
          return Ok(VUndefined)
        }
        not_callable(rt, callee)
      }
    _ => not_callable(rt, callee)
  }
}

///|
/// 9.2.1 / 10.5.8.1: a non-callable callee. Factored so the Proxy branch
/// and the ordinary fallback report the same TypeError.
fn not_callable(rt : RT, callee : Value) -> Result[Value, Flow] {
  Err(
    FThrow(
      error_obj(rt, "TypeError", to_string(callee, rt) + " is not a function"),
    ),
  )
}

///|
/// 10.2.2 [[Construct]] / 13.3.7.1: recover BindThisValue's result for a
/// derived constructor. The function environment created by OrdinaryCall
/// stays in rt.envs after the body completes, so walk from the newest env
/// backwards and match the constructor id.
/// 10.2.2 step 10: before falling back to BindThisValue's result, detect
/// a derived constructor whose this is still uninitialized (no SuperCall).
/// GetThisBinding then throws ReferenceError instead of leaking the
/// provisional ordinary object as the instance.
fn derived_uninit_env_any(rt : RT) -> Int32 {
  let mut i = rt.envs.length() - 1
  let mut hops = 0
  while i >= 0 && hops < 1000000 {
    let e = rt.envs[i]
    match e.vars.get("_derived_ctor") {
      Some(VFunc(_)) =>
        match e.vars.get("_this_uninit") {
          Some(VBool(true)) => return i
          _ => ()
        }
      _ => ()
    }
    i = i - 1
    hops = hops + 1
  }
  -1
}

///|
/// 13.3.7.1: GetNewTarget()'s own derived frame, newest first.
fn derived_uninit_env_for(rt : RT, fid : Int32) -> Int32 {
  let mut i = rt.envs.length() - 1
  let mut hops = 0
  while i >= 0 && hops < 1000000 {
    let e = rt.envs[i]
    match e.vars.get("_derived_ctor") {
      Some(VFunc(x)) =>
        if x == fid {
          match e.vars.get("_this_uninit") {
            Some(VBool(true)) => return i
            _ => ()
          }
        }
      _ => ()
    }
    i = i - 1
    hops = hops + 1
  }
  -1
}

///|
/// 9.1.1.3.1 BindThisValue: the newest frame of `fid` whose this binding
/// is ALREADY initialized. `_this_binding_gen` (the monotonic arena length
/// at BindThisValue) disambiguates recycled Env slots; the largest stamp
/// is the current construction. Used only to reject a second SuperCall.
fn derived_bound_env_for(rt : RT, fid : Int32) -> Int32 {
  let mut best = 0 - 1
  let mut best_gen = 0.0 - 1.0
  let mut i = rt.envs.length() - 1
  while i >= 0 {
    let e = rt.envs[i]
    if e.vars.contains("_derived_ctor") {
      match e.vars["_derived_ctor"] {
        VFunc(x) =>
          if x == fid {
            match e.vars.get("_this_uninit") {
              Some(VBool(false)) =>
                match e.vars.get("_this_binding_gen") {
                  Some(VNum(d)) =>
                    if d > best_gen {
                      best_gen = d
                      best = i
                    }
                  _ => ()
                }
              _ => ()
            }
          }
        _ => ()
      }
    }
    i = i - 1
  }
  best
}

///|
/// `floor` is rt.objs.length() at the START of this [[Construct]].
/// BindThisValue stamps `_this_binding_gen` with the monotonic arena
/// length, so a frame bound during THIS construction has gen >= floor;
/// every recycled stale slot has gen < floor.
fn derived_this_uninit(rt : RT, fid : Int32, floor : Int32) -> Bool {
  let mut best = 0 - 1
  let mut best_gen = 0.0 - 1.0
  let mut i = rt.envs.length() - 1
  let mut hops = 0
  while i >= 0 && hops < 1000000 {
    let e = rt.envs[i]
    if e.vars.contains("_derived_ctor") && e.vars.contains("_this_uninit") {
      if e.vars["_derived_ctor"] is VFunc(x) && x == fid {
        let g = match e.vars.get("_this_binding_gen") {
          Some(VNum(d)) => d
          _ => 0.0 - 1.0
        }
        if g >= floor.to_double() && g > best_gen {
          best_gen = g
          best = i
        }
      }
    }
    i = i - 1
    hops = hops + 1
  }
  if best >= 0 {
    return rt.envs[best].vars["_this_uninit"] is VBool(true)
  }
  // No BindThisValue ran during this construction: fall back to the
  // ordinary newest-uninitialized walk (derived constructor returned
  // without calling super()).
  i = rt.envs.length() - 1
  hops = 0
  while i >= 0 && hops < 1000000 {
    let e = rt.envs[i]
    if e.vars.contains("_derived_ctor") && e.vars.contains("_this_uninit") {
      if e.vars["_derived_ctor"] is VFunc(x) && x == fid {
        match e.vars["_this_uninit"] {
          VBool(b) => return b
          _ => return false
        }
      }
    }
    i = i - 1
    hops = hops + 1
  }
  false
}

///|
/// 10.2.2 [[Construct]] step 12 returns ? GetThisBinding(), i.e. exactly
/// the [[ThisValue]] that 13.3.7.1 SuperCall's BindThisValue installed.
/// There is NO kind whitelist in the spec: every result of
/// Construct(superConstructor, argList, newTarget) is an Object and becomes
/// the instance. The old intrinsic-slot whitelist was a workaround for
/// `_this_binding` being bound to the provisional plain Object instead of
/// the SuperCall result; with BindThisValue fixed, returning the binding
/// directly preserves ordinary derived classes (subclass/binding.js) AND
/// intrinsic-backed ones alike.
fn derived_bound_this(rt : RT, fid : Int32, fallback : Value) -> Value {
  // 9.1.1.3.5 / 10.2.2: Env records are RECYCLED (env_free), so a higher
  // arena index does NOT mean a more recent [[Construct]]. Stale slots of
  // the same derived constructor keep an old `_this_binding` until their
  // slot is reused; selecting by index returned the PREVIOUS instance for
  // consecutive `new Sub(...)` calls (the whole resizable-buffer subclass
  // family). BindThisValue stamps a monotonic generation (rt.objs only
  // grows); pick the matching slot with the largest generation.
  let mut best = 0 - 1
  let mut best_gen = 0.0 - 1.0
  let mut i = rt.envs.length() - 1
  let mut hops = 0
  while i >= 0 && hops < 1000000 {
    let e = rt.envs[i]
    if e.vars.contains("_derived_ctor") && e.vars.contains("_this_binding") {
      if e.vars["_derived_ctor"] is VFunc(x) && x == fid {
        let g = match e.vars.get("_this_binding_gen") {
          Some(VNum(d)) => d
          _ => 0.0 - 1.0
        }
        if g > best_gen {
          best_gen = g
          best = i
        }
      }
    }
    i = i - 1
    hops = hops + 1
  }
  if best >= 0 {
    return rt.envs[best].vars["_this_binding"]
  }
  fallback
}
///|
/// 9.3 / 7.3.22: [[Construct]] bypasses call_value's realm publication,
/// so ArrayCreate / CreateDynamicFunction inside a realm-specific
/// constructor saw the MAIN realm's intrinsics. Mirror call_value's
/// save/publish/restore around the whole call so EVERY exit path (including
/// abrupt ones) is covered by the single restore below.
fn construct(
  rt : RT,
  callee : Value,
  args : Array[Value],
) -> Result[Value, Flow] {
  let arena_floor = rt.objs.length()
  let saved_err = rt.active_realm_err[0]
  let saved_home = rt.active_realm_home[0]
  let saved_g = rt.active_realm_global[0]
  match callee {
    VFunc(fid) =>
      // 10.2.2: only a realm-specific NATIVE intrinsic constructor needs
      // the constructor's Realm published around [[Construct]]. For a user
      // class born in another realm, the [[Construct]] algorithm's own
      // TypeError / ReferenceError belong to the CURRENT execution context
      // (the caller's realm), so publishing here made
      // assert.throws(TypeError, ...) see a different constructor with the
      // same name (derived-*-realm.js).
      if fid >= 0 && fid < rt.funcs.length() &&
        rt.funcs[fid].native.length() > 0 {
        match rt.funcs[fid].props.get(char_of(0) + "realm_err_ctor") {
          Some(ec) => rt.active_realm_err[0] = ec
          _ => ()
        }
        match rt.funcs[fid].props.get(char_of(0) + "realm_home_proto") {
          Some(VNum(d)) => rt.active_realm_home[0] = d.to_int()
          _ => ()
        }
        let rg = realm_global_of_func(rt, fid)
        if rg >= 0 {
          rt.active_realm_global[0] = rg
        }
      }
    _ => ()
  }
  let out = construct_inner(rt, callee, args)
  rt.active_realm_err[0] = saved_err
  rt.active_realm_home[0] = saved_home
  rt.active_realm_global[0] = saved_g
  out
}

///|
fn construct_inner(
  rt : RT,
  callee : Value,
  args : Array[Value],
) -> Result[Value, Flow] {
  let arena_floor = rt.objs.length()
  match callee {
    VFunc(fid) => {
      let f = rt.funcs[fid]
      // 15.5 / 15.8 / 27.4 / 27.6: GeneratorFunction,
      // AsyncGeneratorFunction and AsyncFunction have NO [[Construct]].
      // The dynamic-function constructors build them via eval, so both
      // the Func flags and the branded props are consulted.
      // 15.2: an ArrowFunction has NO [[Construct]]. is_constructor_value
      // already excludes it, but construct() is called directly by ENew,
      // so `new (() => {})` used to build an object instead of throwing.
      if f.is_arrow ||
        f.is_async ||
        f.is_generator ||
        f.props.contains("_is_generator") ||
        f.props.contains("_is_async_generator") ||
        // 14.3.8 / 10.2.1: MethodDefinition does not run MakeConstructor.
        // is_constructor_value already excludes it, but ENew calls
        // construct() directly (name-invoke-ctor.js).
        f.props.contains("_is_method") {
        return Err(
          FThrow(error_obj(rt, "TypeError", "function is not a constructor")),
        )
      }
      // 10.4.1.2 BoundFunction [[Construct]]: `new FB(...)` has
      // newTarget == FB, so SameValue(F, newTarget) replaces it with
      // the bound target. [[BoundThis]] is ignored; construct_newtarget
      // already implements the forwarding (YB524).
      if f.props.contains("_is_bound") {
        let tgt = match f.props.get("_bound_target") {
          Some(x) => x
          None => callee
        }
        let full : Array[Value] = []
        if f.props.contains("_bound_args") {
          let bel = array_elems(rt, f.props["_bound_args"])
          let mut bi = 0
          while bi < bel.length() {
            full.push(bel[bi])
            bi = bi + 1
          }
        }
        let mut ai = 0
        while ai < args.length() {
          full.push(args[ai])
          ai = ai + 1
        }
        return construct_newtarget(rt, tgt, full, tgt)
      }
      if f.native.length() > 0 {
        return call_native_new_t(rt, f.native, args, callee)
      }
      let pv = get_func_prop(rt, fid, "prototype")
      // 10.2.2 / 9.1.1.3.3: GetPrototypeFromConstructor's fallback
      // intrinsic is the realm of the CONSTRUCTOR, not the main realm.
      // Constructing a species constructor born in another realm with
      // `C.prototype = null` must give `this` that realm's
      // %Object.prototype% (splitter-proto-from-ctor-realm.js).
      let rp = realm_obj_proto_of_func(rt, fid)
      let fallback = if rp >= 0 { rp } else { proto_of(rt, "Object") }
      let pid = match pv {
        VObj(i) => i
        // 9.1.1.3.3: GetPrototypeFromConstructor accepts ANY object,
        // including a function object used as `C.prototype`
        // (S13.2.2_A1_T1/T2.js). The shadow arena entry keeps the
        // function's identity while fitting the Int32 [[Prototype]] slot.
        VFunc(fid) => func_shadow_id(rt, fid)
        _ => fallback
      }
      let obj = new_obj(rt, "Object", pid)
      // 15.7: [[Construct]] stamps the instance with the class brand so
      // field initializers / methods can resolve its private names.
      if f.private_brand[0] > 0 {
        stamp_private_brand(rt, VObj(obj), f.private_brand[0])
      }
      rt.construct_target[0] = callee
      let cr = call_value(rt, VObj(obj), callee, args)
      rt.construct_target[0] = VUndefined
      let r = match cr {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      match r {
        VObj(_) | VFunc(_) => Ok(r)
        _ =>
          // 10.2.2 [[Construct]] step 10: for a derived constructor the
          // result of SuperCall (BindThisValue) is the new object, even
          // though OrdinaryCallEvaluateBody returned undefined. Otherwise
          // the provisional plain Object leaks out as the instance.
          if f.props.contains("_super_ctor") {
            // 10.2.2 [[Construct]] step 13 is evaluated IMMEDIATELY after
            // OrdinaryCallEvaluateBody, BEFORE GetThisBinding(): step 13.c
            // (result [[Value]] is not undefined) throws TypeError even when
            // BindThisValue never ran. The old order ran the coarse
            // derived_this_uninit guard first, so `return null` in a
            // derived constructor reported ReferenceError
            // (derived-return-val*.js). Only the undefined result falls
            // through to GetThisBinding / the bound this value.
            if (r is VUndefined) == false {
              return Err(
                FThrow(
                  error_obj(
                    rt, "TypeError", "Derived constructor returned a non-object value",
                  ),
                ),
              )
            }
            if derived_this_uninit(rt, fid, arena_floor) {
              return Err(
                FThrow(
                  error_obj(
                    rt, "ReferenceError", "Must call super constructor in derived class before accessing 'this' or returning from derived constructor",
                  ),
                ),
              )
            }
            Ok(derived_bound_this(rt, fid, VObj(obj)))
          } else {
            Ok(VObj(obj))
          }
      }
    }
    VNative(n) => call_native_new(rt, n, args)
    VObj(id) =>
      if id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "Proxy" {
        // 10.5.9.1 ProxyCreate: [[Construct]] exists only when the
        // [[ProxyTarget]] is itself a constructor. is_constructor_value
        // already walks the Proxy target chain with the right result.
        if is_constructor_value(rt, callee) == false {
          return not_a_constructor(rt, callee)
        }
        proxy_construct(rt, id, args, callee)
      } else {
        not_a_constructor(rt, callee)
      }
    _ => not_a_constructor(rt, callee)
  }
}

///|
/// 10.5.9.1 / 10.2.2: a non-constructor callee.
fn not_a_constructor(rt : RT, callee : Value) -> Result[Value, Flow] {
  Err(
    FThrow(
      error_obj(
        rt,
        "TypeError",
        to_string(callee, rt) + " is not a constructor",
      ),
    ),
  )
}

///|
/// 10.5.9.1 [[Construct]] ( argumentsList, newTarget ) for a Proxy.
/// proxy_chain_trap is 10.5.5.1 GetMethod on the handler across the whole
/// [[ProxyTarget]] chain; None means no construct trap anywhere, so the
/// innermost leaf is the Construct target. Mirrors call_value's Proxy
/// [[Call]] branch (R198).
fn proxy_construct(
  rt : RT,
  id : Int32,
  args : Array[Value],
  new_target : Value,
) -> Result[Value, Flow] {
  let owner : Array[Int32] = []
  match proxy_chain_trap(rt, id, "construct", owner) {
    Ok(Some(t)) => {
      let oid = owner[0]
      let r = match
        call_value(rt, proxy_handler(rt, oid), t, [
          proxy_target(rt, oid),
          make_array(rt, args),
          new_target,
        ]) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      match r {
        VObj(_) | VFunc(_) => Ok(r)
        _ =>
          Err(
            FThrow(
              error_obj(
                rt, "TypeError", "proxy construct trap must return an object",
              ),
            ),
          )
      }
    }
    Ok(None) =>
      construct_newtarget(rt, proxy_chain_leaf(rt, id), args, new_target)
    Err(e) => Err(e)
  }
}

///|
/// 10.2.2 / 13.3.7.1: [[Construct]] with an explicit newTarget, so
/// GetPrototypeFromConstructor(newTarget, ...) produces the DERIVED
/// constructor's prototype instead of the parent's.
fn construct_newtarget(
  rt : RT,
  callee : Value,
  args : Array[Value],
  new_target : Value,
) -> Result[Value, Flow] {
  let nt_arena_floor = rt.objs.length()
  match callee {
    VFunc(fid) => {
      let f = rt.funcs[fid]
      // 14.3.8: Reflect.construct / SuperCall reach construct_newtarget
      // without going through is_constructor_value either.
      if f.props.contains("_is_method") {
        return Err(
          FThrow(error_obj(rt, "TypeError", "function is not a constructor")),
        )
      }
      // 10.4.1.2 BoundFunction [[Construct]]: forward to the bound
      // target with [[BoundArguments]] prepended; [[BoundThis]] is NOT
      // used. Calling `callee` through call_value below would apply
      // bound_this and write the constructor's `this` onto the wrong
      // object (construct/trap-is-undefined-target-is-proxy.js).
      if f.props.contains("_is_bound") {
        let tgt = match f.props.get("_bound_target") {
          Some(x) => x
          None => callee
        }
        let nt = if strict_eq(new_target, callee) { tgt } else { new_target }
        let full : Array[Value] = []
        if f.props.contains("_bound_args") {
          let bel = array_elems(rt, f.props["_bound_args"])
          let mut bi = 0
          while bi < bel.length() {
            full.push(bel[bi])
            bi = bi + 1
          }
        }
        let mut ai = 0
        while ai < args.length() {
          full.push(args[ai])
          ai = ai + 1
        }
        return construct_newtarget(rt, tgt, full, nt)
      }
      if f.native.length() > 0 {
        return call_native_new_t(rt, f.native, args, new_target)
      }
      let nid = func_id_of(new_target)
      // 9.1.1.3.3 GetPrototypeFromConstructor: Get(constructor,
      // "prototype") is an ordinary [[Get]] on NEWTARGET, not on the
      // callee. A Proxy newTarget's get trap (including revocation)
      // must be observable here (base-ctor-revoked-proxy.js).
      let pv = if nid >= 0 && nid < rt.funcs.length() {
        get_func_prop(rt, nid, "prototype")
      } else if new_target is VObj(_) {
        match get_prop_accessor(rt, new_target, "prototype") {
          Ok(x) => x
          Err(e) => return Err(e)
        }
      } else {
        get_func_prop(rt, fid, "prototype")
      }
      // 7.3.22 GetFunctionRealm step 4.a: when the
      // GetPrototypeFromConstructor read above yields a non-object and
      // newTarget is a Proxy whose [[ProxyHandler]] was nulled by revoke,
      // GetFunctionRealm must throw a TypeError instead of falling back
      // to %Object.prototype% (base-ctor-revoked-proxy.js).
      let ntid = obj_id_of(new_target)
      if (pv is VObj(_)) == false &&
        ntid >= 0 &&
        ntid < rt.objs.length() &&
        rt.objs[ntid].kind == "Proxy" &&
        rt.objs[ntid].props.contains("_proxy_handler") &&
        rt.objs[ntid].props["_proxy_handler"] is VNull {
        return Err(
          FThrow(
            error_obj(rt, "TypeError", "GetFunctionRealm on a revoked Proxy"),
          ),
        )
      }
      let pid = match pv {
        VObj(i) => i
        // 9.1.1.3.3: GetPrototypeFromConstructor accepts ANY object,
        // including a function object used as `C.prototype`
        // (S13.2.2_A1_T1/T2.js). The shadow arena entry keeps the
        // function's identity while fitting the Int32 [[Prototype]] slot.
        VFunc(fid) => func_shadow_id(rt, fid)
        _ => {
          // 9.1.1.3.3 / 7.3.22: a non-Object `prototype` falls back to
          // the intrinsic default of NEWTARGET's own realm.
          let rp = realm_proto_for(rt, new_target, "Object")
          if rp >= 0 { rp } else { proto_of(rt, "Object") }
        }
      }
      let obj = new_obj(rt, "Object", pid)
      // 15.7: a class instance carries the brand of the class whose
      // constructor created it, so PrivateFieldGet can reject a foreign
      // receiver even when it happens to own a same-spelled `#x`.
      if f.private_brand[0] > 0 {
        stamp_private_brand(rt, VObj(obj), f.private_brand[0])
      }
      // 10.2.2: mark this as [[Construct]] before the guarded call_value
      // (yb1188). `construct` does the same; construct_newtarget is the
      // SuperCall path used when the base is ITSELF a derived class, so
      // leaving construct_target undefined made the guard reject a
      // perfectly valid SuperCall (24 Iterator helper cases).
      let saved_ct = rt.construct_target[0]
      // 10.2.2 [[Construct]](argumentsList, newTarget): the function
      // environment's [[NewTarget]] is newTarget, not callee. They differ
      // for a derived class constructed as SuperCall's target.
      rt.construct_target[0] = new_target
      let cr = call_value(rt, VObj(obj), callee, args)
      rt.construct_target[0] = saved_ct
      let r = match cr {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      match r {
        VObj(_) | VFunc(_) => Ok(r)
        _ =>
          // 10.2.2 [[Construct]] step 10: for a derived constructor the
          // result of SuperCall (BindThisValue) is the new object, even
          // though OrdinaryCallEvaluateBody returned undefined. Otherwise
          // the provisional plain Object leaks out as the instance.
          if f.props.contains("_super_ctor") {
            // 10.2.2 [[Construct]] step 13 is evaluated IMMEDIATELY after
            // OrdinaryCallEvaluateBody, BEFORE GetThisBinding(): step 13.c
            // (result [[Value]] is not undefined) throws TypeError even when
            // BindThisValue never ran. The old order ran the coarse
            // derived_this_uninit guard first, so `return null` in a
            // derived constructor reported ReferenceError
            // (derived-return-val*.js). Only the undefined result falls
            // through to GetThisBinding / the bound this value.
            if (r is VUndefined) == false {
              return Err(
                FThrow(
                  error_obj(
                    rt, "TypeError", "Derived constructor returned a non-object value",
                  ),
                ),
              )
            }
            if derived_this_uninit(rt, fid, nt_arena_floor) {
              return Err(
                FThrow(
                  error_obj(
                    rt, "ReferenceError", "Must call super constructor in derived class before accessing 'this' or returning from derived constructor",
                  ),
                ),
              )
            }
            Ok(derived_bound_this(rt, fid, VObj(obj)))
          } else {
            Ok(VObj(obj))
          }
      }
    }
    VNative(n) => call_native_new(rt, n, args)
    VObj(id) =>
      if id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "Proxy" {
        if is_constructor_value(rt, callee) == false {
          return not_a_constructor(rt, callee)
        }
        proxy_construct(rt, id, args, new_target)
      } else {
        not_a_constructor(rt, callee)
      }
    _ => not_a_constructor(rt, callee)
  }
}

///|
/// 19.2.1.1 PerformEval / 19.2.1.3 EvalDeclarationInstantiation: a direct
/// eval whose body declares `arguments` as a var-scoped name conflicts with
/// an `arguments` binding already present in the caller's environment
/// chain (a parameter named `arguments`, or the function arguments object).
/// The conflict is a SyntaxError raised at declaration instantiation, before
/// any binding creation or body evaluation. Arrows have no such binding, so
/// their parameter-scope eval may declare a local `arguments`.
fn eval_arguments_conflict(rt : RT, stmts : Array[Stmt], env : Int32) -> Bool {
  let names : Array[String] = []
  spec_top_level_var_declared_names(stmts, names)
  let mut declares = false
  let mut i = 0
  while i < names.length() {
    if names[i] == "arguments" {
      declares = true
    }
    i = i + 1
  }
  if declares == false {
    return false
  }
  let mut e = env
  let mut hops = 0
  while e >= 0 && e < rt.envs.length() && hops < 10000 {
    let en = rt.envs[e]
    // A non-arrow function environment owns an `arguments` object, and a
    // parameter named `arguments` blocks the declaration in every function
    // environment (including arrows). A mere var-hoisted placeholder from
    // the function body is NOT such a binding: an arrow whose body declares
    // `var arguments` may still run `eval("var arguments")` in its params.
    if en.vars.contains("_in_param_binding") ||
      en.vars.contains("_param_arguments") {
      return true
    }
    if en.parent.length() == 0 {
      return false
    }
    e = en.parent[0]
    hops = hops + 1
  }
  false
}

///|

///|
/// 11.2.2: does the eval source begin with a Use Strict Directive? Called
/// with the exact source passed to exec_program_in (call_eval prepends the
/// directive for a strict caller, so both cases are covered by one check).
fn eval_source_is_strict(src : String) -> Bool {
  let mut i = 0
  while i < src.length() {
    let c = src[i].to_int()
    if c == 32 || c == 9 || c == 10 || c == 13 || c == 11 || c == 12 {
      i += 1
    } else {
      break
    }
  }
  let rest = slice_str(src, i, src.length())
  let n = rest.length()
  if n >= 12 && slice_str(rest, 0, 12) == "\"use strict\"" {
    return true
  }
  if n >= 12 && slice_str(rest, 0, 12) == "'use strict'" {
    return true
  }
  false
}

///|
fn exec_program_in(
  rt : RT,
  src : String,
  env : Int32,
  frames : Array[Array[String]],
  allow_fun : Bool,
) -> Result[Value, Flow] {
  // 18.2.1.1 step 4-7: only a direct eval whose thisEnvRec has a
  // [[HomeObject]] (i.e. inside a method / field initializer) may
  // contain SuperProperty. `allow_fun` is the separate [[NewTarget]]
  // goal and must NOT be reused for this.
  spec_set_eval_super(env_has_super_home(rt, env))
  let is_direct_eval = rt.eval_direct.length() > 0 && rt.eval_direct[0]
  spec_set_eval_super_call(is_direct_eval && env_in_derived_ctor(rt, env))
  match
    parse_eval_program(
      src,
      allow_fun,
      frames,
      rt.strict.length() > 0 && rt.strict[0],
    ) {
    Ok(stmts) => {
      // 19.2.1.3: the check is performed by eval, not by the Script
      // parser, so an indirect eval (which never inherits the caller's
      // function environment) must not see it.
      if rt.eval_direct.length() > 0 &&
        rt.eval_direct[0] &&
        eval_arguments_conflict(rt, stmts, env) {
        return Err(
          FThrow(
            error_obj(
              rt, "SyntaxError", "eval declaration of arguments conflicts with a binding",
            ),
          ),
        )
      }
      // 16.2.1.7 / 16.2.1.9 / 16.2.1.10 / 16.2.1.11 Additional Early
      // Error Rules for Eval. Detect "direct eval called from inside a
      // field initializer" by walking the caller's environment chain for
      // the marker installed by EFieldInit; an indirect eval inherits the
      // global env and therefore never sees it.
      let is_direct = rt.eval_direct.length() > 0 && rt.eval_direct[0]
      let mut ei = env
      let mut in_fi = false
      let mut hops = 0
      while in_fi == false && ei >= 0 && ei < rt.envs.length() && hops < 64 {
        if rt.envs[ei].vars.contains("_in_field_init") {
          in_fi = true
        } else if rt.envs[ei].parent.length() == 0 {
          hops = 64
        } else {
          ei = rt.envs[ei].parent[0]
          hops += 1
        }
      }
      let bad_args = in_fi && is_direct && spec_eval_script_pred(stmts, 0)
      let bad_scall = (in_fi || is_direct == false) &&
        spec_eval_script_pred(stmts, 1)
      let bad_sprop = is_direct == false && spec_eval_script_pred(stmts, 2)
      if bad_args || bad_scall || bad_sprop {
        return Err(
          FThrow(
            error_obj(
              rt, "SyntaxError", "eval code contains an illegal super or arguments reference",
            ),
          ),
        )
      }
      // 19.2.1.3 EvalDeclarationInstantiation: materialize var names in
      // the caller's variable environment before evaluation. B.3.3.3 only
      // applies to non-strict code (B.3.3 Changes to ... are Annex B web
      // legacy semantics), so the publication marker is strict-gated.
      let is_sloppy = (rt.strict.length() == 0 || rt.strict[0] == false) &&
        eval_source_is_strict(src) == false
      // 18.2.1.1: during evaluation of the eval code, the running
      // execution context's strictness is the EVAL CODE's own (inherited
      // OR directive-prologue), not the caller's. `make_func` snapshots
      // `rt.strict[0]` into [[Strict]], and a nested direct eval inherits
      // it, so leaving the caller's value here made functions created in
      // a strict eval loose their strictness (`eval('delete x')` returned
      // true instead of throwing SyntaxError: exhaustive-*-strictcode.js).
      let saved_eval_strict = rt.strict[0]
      rt.strict[0] = is_sloppy == false
      // 19.2.1.3 step 6 (jillclimb vm_dynamic::EvalScope): the eval's
      // lexical declarations live in a NEW Declarative Environment Record
      // whose outer is the caller's environment. A strict eval also owns
      // its varEnv; a sloppy eval's varEnv is the caller's variable env.
      let lex_env = new_env(rt, env)
      // 19.2.1.3: a strict eval's lexEnv IS its varEnv. Mark it so every
      // var declaration reached through this or a nested block stops here
      // instead of walking into the caller's Function Environment Record
      // (which both creates a stray undefined binding there and leaves
      // the eval's own binding unassigned).
      if is_sloppy == false {
        rt.envs[lex_env].vars["_own_var_env"] = VBool(true)
      }
      let ve = if is_sloppy { var_target_env(rt, lex_env) } else { lex_env }
      // Annex B is web-legacy semantics only. A strict eval must not see
      // ANY Annex B publication marker, including one left on the var env
      // by a sloppy Script whose channel had already been active. Save
      // and restore so the caller's channel state is untouched.
      let saved_eval = rt.envs[ve].vars.get("_b33_eval")
      let saved_annexb = rt.envs[ve].vars.get("_b33_annexb")
      // annexb_eval_active resolves its var env by walking UP from the
      // nested block. For a strict direct eval that walk lands on the
      // GLOBAL record (env 0), not on `ve` (the eval's own lexEnv), so a
      // marker left there by the enclosing sloppy Script would still make
      // a strict `{ function f(){} }` publish `f` globally. Hide that
      // record's markers too (block-decl-eval-source-is-strict-nostrict.js,
      // block-decl-strict.js family).
      let g0 = if ve == 0 { -1 } else { 0 }
      let saved_g_eval = if g0 >= 0 {
        rt.envs[0].vars.get("_b33_eval")
      } else {
        None
      }
      let saved_g_annexb = if g0 >= 0 {
        rt.envs[0].vars.get("_b33_annexb")
      } else {
        None
      }
      if is_sloppy == false {
        let _ = rt.envs[ve].vars.remove("_b33_eval")
        let _ = rt.envs[ve].vars.remove("_b33_annexb")
        if g0 >= 0 {
          let _ = rt.envs[0].vars.remove("_b33_eval")
          let _ = rt.envs[0].vars.remove("_b33_annexb")
        }
      }
      match eval_decl_instantiation(rt, stmts, lex_env, is_sloppy) {
        Ok(_) => ()
        Err(e) => {
          rt.strict[0] = saved_eval_strict
          return Err(e)
        }
      }
      let had_marker = rt.envs[ve].vars.contains("_b33_eval")
      if is_sloppy {
        rt.envs[ve].vars["_b33_eval"] = VBool(true)
      }
      // 18.2.1.1: a direct eval inherits the caller's ThisValue. Only
      // NON-strict eval code boxes undefined to the global object; strict
      // eval code must see `undefined`
      // (eval-code/direct/this-value-func-strict-caller.js). is_sloppy
      // is the eval code's OWN strictness (inherited or directive).
      // 18.2.1.1: a direct eval inherits the caller's ThisValue. Only
      // NON-strict eval code boxes undefined to the global object; strict
      // eval code must see `undefined`
      // (eval-code/direct/this-value-func-strict-caller.js). is_sloppy
      // is the eval code's OWN strictness (inherited or directive).
      // VUndefined is ALSO the "no function context" sentinel for global
      // code, whose ThisValue is globalThis
      // (this-value-global.js); GetThisEnvironment's inFunction test
      // (env_has_function_record) separates the two.
      let in_function = env_has_function_record(rt, env)
      let gv = match rt.eval_this[0] {
        VUndefined =>
          if is_sloppy || in_function == false {
            VObj(rt.global[0])
          } else {
            VUndefined
          }
        v => v
      }
      let c = eval_stmt_list_comp(rt, lex_env, ve, gv, stmts)
      if is_sloppy && had_marker == false {
        let _ = rt.envs[ve].vars.remove("_b33_eval")
      }
      if is_sloppy == false {
        match saved_eval {
          Some(v) => rt.envs[ve].vars["_b33_eval"] = v
          _ => ()
        }
        match saved_annexb {
          Some(v) => rt.envs[ve].vars["_b33_annexb"] = v
          _ => ()
        }
        if g0 >= 0 {
          match saved_g_eval {
            Some(v) => rt.envs[0].vars["_b33_eval"] = v
            _ => ()
          }
          match saved_g_annexb {
            Some(v) => rt.envs[0].vars["_b33_annexb"] = v
            _ => ()
          }
        }
      }
      // A direct eval body is a FunctionBody: a ReturnCompletion surfaces its
      // value instead of propagating as an abrupt completion (18.2.1.1).
      let out = match c.kind {
        CReturn => Ok(comp_value(c))
        _ => result_of_comp(c)
      }
      rt.strict[0] = saved_eval_strict
      out
    }
    Err(msg) => Err(FThrow(error_obj(rt, "SyntaxError", msg)))
  }
}

///|
/// 16.1 ScriptEvaluation over an ALREADY PARSED tree. The facade owns the
/// single lex / early-error pass; core never parses the same source twice.
fn exec_program_stmts(rt : RT, stmts : Array[Stmt]) -> Comp {
  let gv = VObj(rt.global[0])
  // 16.1.5: instantiate top-level var/function names in the Global
  // Environment Record before evaluating any statement.
  global_decl_instantiation(rt, stmts)
  // 16.1.5 GlobalDeclarationInstantiation step 5.c/d: for each name of
  // lexNames, `? envRec.HasRestrictedGlobalProperty(name)`; if true,
  // throw a SyntaxError (`let undefined;` on the global object, whose
  // `undefined` is a non-configurable, non-writable, non-enumerable data
  // property). 9.1.1.4.14: configurable → false; a data descriptor that
  // is both writable and enumerable → false; anything else → true.
  // Only step 5.c/d is added here: the duplicate-name checks of 5.a/b
  // are parse-time early errors handled by the facade. jillclimb's
  // conformance SKILL requires a `negative: phase: runtime` SyntaxError
  // to be a real abrupt completion, not a silently accepted Script.
  let lex : Array[String] = []
  let fnames : Array[String] = []
  spec_lexically_declared_names(stmts, lex, fnames, false)
  let mut li = 0
  while li < lex.length() {
    let n = lex[li]
    let fl = ch20_flags_of(rt, gv, n)
    if spec_has_own_prop(rt, gv, n) &&
      ch20_flag_at(fl, 2) == false &&
      (
        ch20_is_accessor_mark(rt, gv, n) ||
        (ch20_flag_at(fl, 0) && ch20_flag_at(fl, 1)) == false
      ) {
      return throw_c(
        error_obj(
          rt, "SyntaxError", "lexical declaration conflicts with a restricted global property",
        ),
      )
    }
    li = li + 1
  }
  // B.3.3.2: enable the Annex B publication channel for this Script
  // only when it actually contains such declarations and code is sloppy.
  let annex : Array[String] = []
  spec_annexb_block_func_names(stmts, annex)
  let sloppy = rt.strict.length() == 0 || rt.strict[0] == false
  let had = rt.envs[0].vars.contains("_b33_annexb")
  if sloppy && annex.length() > 0 {
    rt.envs[0].vars["_b33_annexb"] = VBool(true)
  }
  // One-shot marker: the NEXT eval_block_comp(rt, 0, ...) is the Script's
  // top-level StatementList, not a nested block of a $262.evalScript.
  rt.envs[0].vars[char_of(0) + "script_top_pending"] = VBool(true)
  let c = eval_block_comp(rt, 0, gv, stmts)
  let _ = rt.envs[0].vars.remove(char_of(0) + "script_top_pending")
  if sloppy && had == false {
    let _ = rt.envs[0].vars.remove("_b33_annexb")
    let _ = rt.envs[0].vars.remove("_b33_annexb_blockers")
  }
  // Legacy behaviour retained: a top-level ReturnCompletion surfaces the
  // Script's value through the embedding boundary.
  match c.kind {
    CReturn => normal_c(comp_value(c))
    _ => c
  }
}

///|
/// Annex B.3.9 Runtime Errors for Function Call Assignment Targets:
/// a non-strict CallExpression used as an assignment / update target has
/// AssignmentTargetType ~web-compat~. The call is evaluated ONCE (its
/// result is discarded without ToPrimitive), then a ReferenceError is
/// thrown before the RHS / ToNumeric is touched.
fn annexb_call_target(t : Expr, strict : Bool) -> Bool {
  if strict {
    false
  } else {
    match t {
      ECall(_, _, _) => true
      _ => false
    }
  }
}

///|
