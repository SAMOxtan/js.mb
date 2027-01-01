///|
/// Built-in intrinsics: prototypes, global constructors and native dispatch.
/// No third-party packages are used; all collection/string helpers are local.
fn make_func(
  rt : RT,
  name : String,
  params : Array[Param],
  body : Array[Stmt],
  env : Int32,
  is_arrow : Bool,
  is_async : Bool,
  bound_this : Value,
  native : String,
) -> Value {
  let props : Map[String, Value] = Map::from_array([])
  let f : Func = {
    name,
    params,
    body,
    env,
    is_arrow,
    is_async,
    is_generator: false,
    bound_this: [bound_this],
    native,
    // 10.2.1: strictness inherited from the code where the function was created.
    strict: rt.strict.length() > 0 && rt.strict[0],
    props,
    keys: [],
    getters: Map::from_array([]),
    setters: Map::from_array([]),
    private_names: copy_private_frames(rt),
    private_env_brands: copy_private_brands(rt),
    private_brand: [rt.private_brand[0]],
    new_target: env_new_target(rt, env),
    extensible: [true],
  }
  let id = new_func(rt, f)
  // 10.2.1.1 argumentsObjectNeeded (lazy form): cache whether this body can
  // EVER resolve `arguments`. A hidden prop (char_of(0) prefix) stays out of
  // [[OwnPropertyKeys]] / Object.getOwnPropertyNames.
  if native.length() == 0 &&
    is_arrow == false &&
    func_needs_arguments(body, params) {
    rt.funcs[id].props[na_key()] = VBool(true)
  }
  // Strictly opt-in: unmarked functions keep append-only env semantics.
  if native.length() == 0 && is_arrow == false && is_async == false &&
    func_env_recyclable(body, params) {
    rt.funcs[id].props[er_key()] = VBool(true)
  }
  // 10.2.4 / 15.9: `length` is the number of formal parameters before the
  // first default or rest parameter. `name` is installed here for EVERY
  // user function (14.1.19 step 4 SetFunctionName for a declaration,
  // "" for an anonymous arrow/expression); NamedEvaluation may later
  // overwrite it with the binding name, but it must be an OWN property
  // from creation on, with W=false E=false C=true (8.4.5 / 9.3.3).
  if native.length() == 0 {
    set_func_prop(rt, id, "length", VNum(param_length(params).to_double()))
    ch20_set_flags(rt, VFunc(id), "length", false, false, true)
    set_func_prop(rt, id, "name", VStr(name))
    ch20_set_flags(rt, VFunc(id), "name", false, false, true)
  }
  // ECMAScript: every non-arrow user function gets a .prototype object whose
  // objects created by `new` inherit from. Native constructors set their own.
  if is_arrow == false && native.length() == 0 {
    // 27.6: an AsyncGeneratorFunction's .prototype inherits from
    // %AsyncGenerator.prototype% (whose own parent is
    // %AsyncIteratorPrototype%), NOT from %Object.prototype%. Two
    // getPrototypeOf calls in AsyncIteratorPrototype/*/prop-desc.js
    // must land on that intrinsic layer.
    // 27.4 / 27.6: a GeneratorFunction's .prototype object inherits
    // %Generator.prototype% (and an AsyncGeneratorFunction's from
    // %AsyncGenerator.prototype%), so the shared next/return/throw
    // methods are visible on Object.getPrototypeOf(g.prototype)
    // (GeneratorPrototype/*/not-a-constructor.js).
    // 9.3: MakeConstructor / OrdinaryObjectCreate use the CURRENT realm's
    // intrinsic prototype. active_realm_proto returns -1 for the main
    // realm, so this is a no-op outside a realm-specific call.
    let pkind = if is_async && gen_stmts_has_yield(body) {
      "AsyncGenerator"
    } else if gen_stmts_has_yield(body) {
      "Generator"
    } else {
      "Object"
    }
    let rp = active_realm_proto(rt, pkind)
    let parent = if rp >= 0 { rp } else { proto_of(rt, pkind) }
    let pid = new_obj(rt, "Object", parent)
    set_func_prop(rt, id, "prototype", VObj(pid))
    // 27.4.3.1 / 27.6.3.1: a GeneratorFunction's (or
    // AsyncGeneratorFunction's) `prototype` is
    // OrdinaryObjectCreate(%Generator.prototype%) with NO `constructor`
    // own property. Only ordinary functions get the MakeConstructor
    // backlink (10.2.4). instance-prototype.js asserts this on a
    // dynamically created `new GeneratorFunction(...)`.
    // A realm's cloned %Object.prototype% has a different id, so derive
    // the MakeConstructor backlink from the FUNCTION shape, not from
    // parent identity.
    let ordinary_fn = gen_stmts_has_yield(body) == false
    if ordinary_fn {
      set_prop(rt, pid, "constructor", VFunc(id))
    }
    // 10.2.2 / 20.2.4: a user function's prototype is writable,
    // non-enumerable, configurable; the backlink on that prototype is too.
    // 10.2.4 MakeConstructor: `prototype` is W=true E=false C=false
    // (the old C=true failed test/built-ins/Function/prototype descriptors).
    ch20_set_flags(rt, VFunc(id), "prototype", true, false, false)
    if ordinary_fn {
      ch20_set_flags(rt, VObj(pid), "constructor", true, false, true)
    }
  }
  // 9.3 / 7.3.22: functions created while a realm-specific built-in is
  // executing (for example `$262.createRealm().global.eval(classSource)`)
  // belong to THAT realm, so their private-brand TypeErrors must use its
  // constructor. Inherit the call-scoped realm marker onto the new function.
  // Include built-in-like functions (notably %WrappedFunction%): a wrapper
  // created inside another realm's ShadowRealm.evaluate must throw THAT
  // realm's TypeError when an argument/result is not wrappable
  // (wrapped-function-throws-typeerror-from-caller-realm.js).
  // realm_stamped_func overwrites this marker with its explicit `err`
  // right after make_func returns, so cloning is unaffected.
  if rt.active_realm_err.length() > 0 &&
    (rt.active_realm_err[0] is VFunc(_) || rt.active_realm_err[0] is VObj(_)) {
    rt.funcs[id].props[char_of(0) + "realm_err_ctor"] = rt.active_realm_err[0]
  }
  VFunc(id)
}

///|
/// 27.6: an async generator function's `prototype` object inherits from
/// %AsyncGenerator.prototype% (installed by init_async_gen), whose own
/// parent is %AsyncIteratorPrototype%. make_func cannot see `is_gen`, so
/// the two creation sites that know it call this right after branding.
///|
/// Remove the `constructor` own property (and its attribute record) that
/// MakeConstructor installed on a generator function's fresh prototype.
fn ch27_drop_proto_ctor(rt : RT, pid : Int32) -> Unit {
  if pid < 0 || pid >= rt.objs.length() {
    return
  }
  let o = rt.objs[pid]
  let _ = o.props.remove("constructor")
  let _ = o.props.remove(ch20_desc_key("constructor"))
  let mut i = 0
  while i < o.keys.length() {
    if o.keys[i] == "constructor" {
      let _ = o.keys.remove(i)
      return
    }
    i = i + 1
  }
}

///|
fn ch27_fix_async_gen_proto(rt : RT, f : Value) -> Unit {
  let fid = func_id_of(f)
  if fid < 0 || fid >= rt.funcs.length() {
    return
  }
  // 9.3: %AsyncGenerator.prototype% of the RUNNING realm.
  let arp = active_realm_proto(rt, "AsyncGenerator")
  let ap = if arp >= 0 { arp } else { proto_of(rt, "AsyncGenerator") }
  if ap < 0 {
    return
  }
  match rt.funcs[fid].props.get("prototype") {
    Some(VObj(pid)) =>
      if pid >= 0 && pid < rt.objs.length() {
        rt.objs[pid].proto[0] = ap
        // 27.4.3.1 / 27.6.3.1: the fresh prototype object has NO own
        // `constructor`. make_func cannot see is_gen for an empty body,
        // so remove the MakeConstructor backlink here.
        ch27_drop_proto_ctor(rt, pid)
      }
    _ => ()
  }
}

///|
/// 27.4: a GeneratorFunction's .prototype object inherits
/// %Generator.prototype%. Unlike the async variant this must be set
/// from the is_gen marker sites, because make_func cannot see the
/// generator flag and `gen_stmts_has_yield` is false for an EMPTY body
/// (`function* g() {}` in GeneratorPrototype/*/not-a-constructor.js).
fn ch27_fix_gen_proto(rt : RT, f : Value) -> Unit {
  let fid = func_id_of(f)
  if fid < 0 || fid >= rt.funcs.length() {
    return
  }
  // 9.3: %Generator.prototype% of the RUNNING realm; the clone's own
  // [[Prototype]] is that realm's %Object.prototype%, which is what
  // `gen instanceof other.Object` observes.
  let grp = active_realm_proto(rt, "Generator")
  let gp = if grp >= 0 { grp } else { proto_of(rt, "Generator") }
  if gp < 0 {
    return
  }
  match rt.funcs[fid].props.get("prototype") {
    Some(VObj(pid)) =>
      if pid >= 0 && pid < rt.objs.length() {
        rt.objs[pid].proto[0] = gp
        ch27_drop_proto_ctor(rt, pid)
      }
    _ => ()
  }
}

///|
/// 10.2.4: count leading simple parameters. The first PDefault / PRest stops
/// the count, exactly as the subclause headings in clause 17 do.
fn param_length(params : Array[Param]) -> Int32 {
  let mut n = 0
  while n < params.length() {
    match params[n] {
      PSimple(_) => n = n + 1
      // 10.2.4 / ExpectedArgumentCount: HasInitializer of a
      // BindingElement : BindingPattern is FALSE, so a destructuring
      // parameter still contributes 1. Only PDefault / PRest /
      // PPatternDefault / PRestPattern stop the count
      // (destructuring-*-parameters-function-arguments-length.js).
      PPattern(_) => n = n + 1
      _ => return n
    }
  }
  n
}

///|
/// 10.2.1.1: a "simple" parameter list is all PSimple; any default,
/// rest or pattern makes the list non-simple and forces a separate
/// parameterEnv / varEnv.
fn has_non_simple_params(params : Array[Param]) -> Bool {
  let mut i = 0
  while i < params.length() {
    match params[i] {
      PSimple(_) => ()
      _ => return true
    }
    i = i + 1
  }
  false
}

///|
fn func_id_of(v : Value) -> Int32 {
  match v {
    VFunc(i) => i
    _ => -1
  }
}

///|
fn make_native_func(
  rt : RT,
  name : String,
  native : String,
  proto_name : String,
) -> Value {
  let v = make_func(rt, name, [], [], 0, false, false, VUndefined, native)
  let fid = func_id_of(v)
  // 17 / 9.3.3: a built-in function's own property ORDER is
  // `length` then `name`; set_func_prop appends to f.keys on first
  // insertion, so this order is observable via getOwnPropertyNames
  // (property-order.js). make_func does the same for user functions.
  set_func_prop(rt, fid, "length", VNum(builtin_length_of(native)))
  set_func_prop(rt, fid, "name", VStr(name))
  let pid = proto_of(rt, proto_name)
  if pid >= 0 {
    set_func_prop(rt, fid, "prototype", VObj(pid))
    // 9.3.3 / clause 17: a built-in constructor's prototype property is
    // non-writable, non-enumerable, non-configurable.
    ch20_set_flags(rt, v, "prototype", false, false, false)
    // 20.x / 17: the prototype's own `constructor` points back at the
    // constructor and is writable, non-enumerable, configurable. Installing
    // it here (rather than in each chapter's init) is the single point that
    // makes Object.getOwnPropertyDescriptor(Date.prototype, "constructor"),
    // Array.prototype.constructor === Array, String.prototype.constructor…
    // all agree with the spec.
    set_prop(rt, pid, "constructor", v)
    ch20_set_flags(rt, VObj(pid), "constructor", true, false, true)
  }
  v
}

///|
fn def(rt : RT, id : Int32, key : String, native : String) -> Unit {
  set_prop(rt, id, key, VNative(native))
  // Clause 17: a built-in method installed on an intrinsic object is
  // writable, non-enumerable, configurable.
  ch20_set_flags(rt, VObj(id), key, true, false, true)
}

///|
/// Install a non-enumerable, configurable accessor getter on an intrinsic
/// prototype. Getters are real built-in function objects (9.3.3): their
/// dispatch name routes through `call_native` with the original receiver,
/// so `Object.getOwnPropertyDescriptor(Proto, key).get` is callable and
/// `instance.key` runs the getter with `this` bound to the instance.
fn def_getter(rt : RT, owner : Int32, key : String, native : String) -> Unit {
  // A @@well-known-symbol accessor is read by JS through the projected
  // descriptive key (to_property_key), not the bare intrinsic label.
  let label = if slice_str(key, 0, 7) == "Symbol." {
    "get [" + key + "]"
  } else {
    "get " + key
  }
  let key = if slice_str(key, 0, 7) == "Symbol." {
    to_property_key(VSymbol(key), rt)
  } else {
    key
  }
  let f = make_func(rt, label, [], [], 0, false, false, VUndefined, native)
  let fid = func_id_of(f)
  // 9.3.3: an accessor function is itself a built-in Function object, so
  // its `name` ("get <key>") and `length` (0) are own, non-enumerable,
  // non-writable, configurable properties. `make_func` stores the name in
  // the Func record only; property readers go through `props`.
  // `key` is rewritten above to the projected "Symbol(...)" form for
  // well-known-symbol accessors; `label` already holds the spec name
  // ("get [Symbol.toStringTag]" / "get <key>"). Using the rewritten key
  // produced "get Symbol(Symbol.toStringTag)" and failed the
  // Symbol.toStringTag/name.js fixtures.
  set_func_prop(rt, fid, "name", VStr(label))
  set_func_prop(rt, fid, "length", VNum(0.0))
  ch20_set_flags(rt, VFunc(fid), "name", false, false, true)
  ch20_set_flags(rt, VFunc(fid), "length", false, false, true)
  define_accessor(rt, owner, key, fid, -1)
  ch20_set_flags(rt, VObj(owner), key, false, false, true)
}

///|
/// Install a full accessor PAIR (getter + setter) on an intrinsic
/// prototype. 20.5.5.1/20.5.5.2 Error.prototype.stack is the only
/// clause-17 "accessor" row that has a setter; both functions are real
/// built-in function objects with the required `name`/`length` own
/// properties. The setter's dispatch name is suffixed with ".set" so the
/// declaration layer can route it without an argument-count hack.
fn def_getter_setter(
  rt : RT,
  owner : Int32,
  key : String,
  native : String,
) -> Unit {
  let g = make_func(
    rt,
    "get " + key,
    [],
    [],
    0,
    false,
    false,
    VUndefined,
    native,
  )
  let gid = func_id_of(g)
  set_func_prop(rt, gid, "name", VStr("get " + key))
  set_func_prop(rt, gid, "length", VNum(0.0))
  ch20_set_flags(rt, VFunc(gid), "name", false, false, true)
  ch20_set_flags(rt, VFunc(gid), "length", false, false, true)
  let sf = make_func(
    rt,
    "set " + key,
    [],
    [],
    1,
    false,
    false,
    VUndefined,
    native + ".set",
  )
  let sid = func_id_of(sf)
  set_func_prop(rt, sid, "name", VStr("set " + key))
  set_func_prop(rt, sid, "length", VNum(1.0))
  ch20_set_flags(rt, VFunc(sid), "name", false, false, true)
  ch20_set_flags(rt, VFunc(sid), "length", false, false, true)
  define_accessor(rt, owner, key, gid, sid)
  ch20_set_flags(rt, VObj(owner), key, false, false, true)
}

///|
/// Install an accessor getter on a FUNCTION object (9.3.3 / 15.7). Function
/// values are not Obj ids, so `def_getter`'s owner (an rt.objs index) cannot
/// be used: `get @@species` on %TypedArray% / ArrayBuffer must live in the
/// Func record's getters map, which `get_prop_accessor` already consults.
fn def_getter_func(rt : RT, fid : Int32, key : String, native : String) -> Unit {
  if fid < 0 || fid >= rt.funcs.length() {
    return
  }
  // JS computed access `C[Symbol.species]` projects to a descriptive
  // String key; intrinsic registration must use the SAME key or the
  // accessor is invisible to user code and Object.getOwnPropertyDescriptor.
  let label = "get [" + key + "]"
  let key = to_property_key(VSymbol(key), rt)
  let f = make_func(rt, label, [], [], 0, false, false, VUndefined, native)
  let gid = func_id_of(f)
  set_func_prop(rt, gid, "name", VStr(label))
  set_func_prop(rt, gid, "length", VNum(0.0))
  ch20_set_flags(rt, VFunc(gid), "name", false, false, true)
  ch20_set_flags(rt, VFunc(gid), "length", false, false, true)
  rt.funcs[fid].getters[key] = gid
  // 10.1.11.1 / 20.1.2.8: an accessor installed on a built-in function
  // must also appear in [[OwnPropertyKeys]] and hasOwnProperty, which
  // project from f.keys / f.props. define_func_accessor does this; the
  // intrinsic getter path must too or getOwnPropertyDescriptor(C, @@species)
  // returns undefined and `descriptor.get` throws.
  let owner = rt.funcs[fid]
  if owner.props.contains(key) == false {
    owner.keys.push(key)
    owner.props[key] = VUndefined
  }
  ch20_set_flags(rt, VFunc(fid), key, false, false, true)
}

///|
/// Same attribute record as `def`, for an owner that is a function object
/// (Number.parseInt, Date.now, BigInt.asIntN, ...).
fn set_method(rt : RT, owner : Value, key : String, native : String) -> Unit {
  ch20_store(rt, owner, key, VNative(native))
  ch20_set_flags(rt, owner, key, true, false, true)
}

///|
/// 21.2.1 / 21.1.2 constants: immutable, non-enumerable, non-configurable.
fn set_const(rt : RT, owner : Value, key : String, v : Value) -> Unit {
  ch20_store(rt, owner, key, v)
  ch20_set_flags(rt, owner, key, false, false, false)
}

///|
fn set_global(rt : RT, key : String, v : Value) -> Unit {
  rt.envs[0].vars[key] = v
  let g = rt.global[0]
  if g >= 0 {
    set_prop(rt, g, key, v)
    // 19.1.1–19.1.3: undefined / NaN / Infinity are immutable,
    // non-enumerable, non-configurable. Every other global binding
    // (constructors, namespace objects, functions) is writable,
    // non-enumerable, configurable.
    if key == "undefined" || key == "NaN" || key == "Infinity" {
      ch20_set_flags(rt, VObj(g), key, false, false, false)
    } else {
      ch20_set_flags(rt, VObj(g), key, true, false, true)
      // 9.1.1.4.6: the declarative record mirrors the object record.
      // Configurable intrinsics are deletable through that mirror too,
      // otherwise `delete JSON` hit the RBEnv path and returned false.
      if rt.envs.length() > 0 && rt.envs[0].kind == "global" {
        rt.envs[0].deletable[key] = true
      }
    }
  }
}

///|
/// 10.2.4: each Realm owns ONE %ThrowTypeError% intrinsic (non-extensible,
/// length 0, name ""). The $262.createRealm host shim produces a `global`
/// object with a distinct TypeError constructor; cache its intrinsic on
/// that object so two `new <realm>.Function(...)` calls share identity
/// (distinct-cross-realm.js) while the main realm's is untouched.
/// Derive one of the realm-level ids recorded on `te` (the TypeError
/// constructor) from a function's `\0realm_err_ctor` marker. Returns -1 for
/// main-realm functions and for malformed markers.
fn realm_marked_id(rt : RT, fid : Int32, key : String) -> Int32 {
  if fid < 0 || fid >= rt.funcs.length() {
    return -1
  }
  match rt.funcs[fid].props.get(char_of(0) + "realm_err_ctor") {
    Some(VFunc(eid)) =>
      if eid >= 0 && eid < rt.funcs.length() {
        match rt.funcs[eid].props.get(key) {
          Some(VNum(d)) => d.to_int()
          _ => -1
        }
      } else {
        -1
      }
    _ => -1
  }
}

///|
/// 9.1.1.3.3: for a NEW TARGET belonging to another realm, return that
/// realm's cloned `%<name>.prototype%`; -1 for the main realm (callers
/// then fall back to proto_of(rt, name)).
fn realm_proto_for(rt : RT, v : Value, name : String) -> Int32 {
  // 7.3.22 GetFunctionRealm: a bound function's realm is its
  // [[BoundTargetFunction]]'s realm, and a Proxy's realm is its
  // [[ProxyTarget]]'s realm (recursively). Bound/Proxy chains of realm
  // constructors are exercised by get-fn-realm-recursive.js.
  let key = char_of(0) + "realm_proto_" + name
  let mut cur = v
  let mut hops = 0
  while hops < 64 {
    match cur {
      VFunc(fid) => {
        // 7.3.22 GetFunctionRealm: a BOUND function's realm is its
        // [[BoundTargetFunction]]'s realm, NOT the realm where bind()
        // ran. Recurse into the bound target before consulting the
        // realm marker (bind/get-fn-realm-recursive.js).
        match rt.funcs[fid].props.get("_bound_target") {
          Some(t) => {
            cur = t
            hops = hops + 1
            continue
          }
          _ => ()
        }
        return realm_marked_id(rt, fid, key)
      }
      VObj(id) =>
        if id >= 0 && id < rt.objs.length() {
          let o = rt.objs[id]
          if o.kind == "Proxy" && ch27_is_object(o.props["_proxy_handler"]) {
            cur = o.props["_proxy_target"]
            hops = hops + 1
            continue
          }
          return -1
        } else {
          return -1
        }
      _ => return -1
    }
  }
  -1
}

/// 9.3.1 / 7.1.18 ToObject: primitive boxing uses the CURRENT Realm
/// Record's %<kind>.prototype%. Returns -1 for the main realm so callers
/// keep using proto_of(rt, kind).
fn active_realm_proto(rt : RT, kind : String) -> Int32 {
  if rt.active_realm_global.length() == 0 || rt.active_realm_global[0] < 0 {
    return -1
  }
  let g = rt.active_realm_global[0]
  if g >= rt.objs.length() {
    return -1
  }
  match rt.objs[g].props.get(char_of(0) + "realm_err_fid") {
    Some(VNum(d)) => realm_marked_id(
      rt, d.to_int(), char_of(0) + "realm_proto_" + kind,
    )
    _ => -1
  }
}

///|
fn realm_global_of_func(rt : RT, fid : Int32) -> Int32 {
  realm_marked_id(rt, fid, char_of(0) + "realm_global")
}

///|
fn realm_obj_proto_of_func(rt : RT, fid : Int32) -> Int32 {
  realm_marked_id(rt, fid, char_of(0) + "realm_obj_proto")
}

///|
fn realm_throw_type_error(rt : RT, g : Value) -> Int32 {
  let gid = obj_id_of(g)
  if gid < 0 || gid >= rt.objs.length() {
    return rt.throw_type_error[0]
  }
  let key = char_of(0) + "realm_tte"
  match rt.objs[gid].props.get(key) {
    Some(VNum(d)) => d.to_int()
    _ => {
      let ec = get_prop(rt, gid, "TypeError")
      let tte = make_func(
        rt,
        "",
        [],
        [],
        0,
        false,
        false,
        VUndefined,
        "%ThrowTypeError%",
      )
      let tid = func_id_of(tte)
      set_func_prop(rt, tid, "length", VNum(0.0))
      set_func_prop(rt, tid, "name", VStr(""))
      rt.funcs[tid].extensible[0] = false
      rt.funcs[tid].props[char_of(0) + "realm_err_ctor"] = ec
      rt.objs[gid].props[key] = VNum(tid.to_double())
      tid
    }
  }
}

///|
fn arg(args : Array[Value], i : Int32) -> Value {
  if i >= 0 && i < args.length() {
    args[i]
  } else {
    VUndefined
  }
}

///|
fn make_array(rt : RT, elems : Array[Value]) -> Value {
  // 9.3 / 7.3.20: ArrayCreate uses the current Realm Record's
  // %Array.prototype% (create-in-current-realm.js,
  // change-array-by-copy-cross-compartment-create.js).
  let ap = active_realm_proto(rt, "Array")
  let id = new_obj(rt, "Array", if ap >= 0 { ap } else { proto_of(rt, "Array") })
  let mut i = 0
  while i < elems.length() {
    rt.objs[id].elems.push(elems[i])
    i = i + 1
  }
  VObj(id)
}

///|
fn array_elems(rt : RT, v : Value) -> Array[Value] {
  match v {
    VObj(id) => {
      if id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "Array" {
        return rt.objs[id].elems
      }
      []
    }
    _ => []
  }
}

///|
fn error_obj(rt : RT, kind : String, msg : String) -> Value {
  // 20.5.1.1 Error: the instance takes the prototype of its error type when
  // one is registered, so `new TypeError() instanceof TypeError` holds.
  // 9.3 / 20.5.1.1: the instance takes the prototype of its error type
  // in the RUNNING REALM's Realm Record, not the main realm's.
  let ep = active_realm_proto(rt, "Error")
  let mut p = if ep >= 0 { ep } else { proto_of(rt, "Error") }
  let kp2 = active_realm_proto(rt, kind)
  let kp = if kp2 >= 0 { kp2 } else { proto_of(rt, kind) }
  if kp >= 0 {
    p = kp
  }
  let id = new_obj(rt, "Error", p)
  // 20.5.1.1 / 20.5.8: `message` is the ONLY own data property installed
  // by the Error constructor (W=true, E=false, C=true). `name` and
  // `constructor` are inherited from <kind>.prototype, so setting them as
  // own enumerable props made JSON.stringify(err) emit {"name":...} and
  // Object.keys(err) include "name" (stack/instance-not-enumerable.js).
  set_prop(rt, id, "message", VStr(msg))
  ch20_set_flags(rt, VObj(id), "message", true, false, true)
  // 20.5: an Error instance inherits `constructor` from its realm's
  // <kind>.prototype; expose it directly so assert.throws(K, ...) and
  // `err instanceof K` can identify the error constructor, but keep the
  // same non-enumerable attribute record as the inherited property.
  // 9.3 / 7.3.22: a built-in belonging to another Realm throws THAT
  // realm's TypeError. call_value publishes the realm's constructor into
  // active_realm_err for the duration of the built-in call; the main
  // realm has VUndefined there and keeps using its own global binding.
  // 9.3: GetFunctionRealm(builtin) determines WHICH realm's error
  // constructor is used. The realm marker only carries the TypeError
  // constructor; every other kind must be read from that realm's global
  // object (where host_make_realm installed its own clone). Reading the
  // main realm's env here made `assert.throws(OtherSyntaxError, ...)` see
  // a different constructor with the same name.
  let rg = if rt.active_realm_global.length() > 0 {
    rt.active_realm_global[0]
  } else {
    -1
  }
  let realm_ctor = if rg >= 0 && rg < rt.objs.length() &&
    rt.objs[rg].props.contains(kind) {
    rt.objs[rg].props[kind]
  } else {
    VUndefined
  }
  let ctor = if kind == "TypeError" &&
    rt.active_realm_err.length() > 0 &&
    (rt.active_realm_err[0] is VFunc(_) || rt.active_realm_err[0] is VObj(_)) {
    rt.active_realm_err[0]
  } else if (realm_ctor is VUndefined) == false {
    realm_ctor
  } else if rt.envs.length() > 0 && rt.envs[0].vars.contains(kind) {
    rt.envs[0].vars[kind]
  } else {
    VUndefined
  }
  if ctor is VUndefined {
    ()
  } else {
    set_prop(rt, id, "constructor", ctor)
    ch20_set_flags(rt, VObj(id), "constructor", true, false, true)
  }
  VObj(id)
}

///|
fn make_promise(rt : RT, v : Value) -> Value {
  let id = new_obj(rt, "Promise", proto_of(rt, "Promise"))
  set_prop(rt, id, "_state", VStr("pending"))
  // 27.7.5.1 AsyncFunctionStart / 27.2.1.3: the returned promise resolves
  // the completion value through PromiseCapability Resolve, which ADOPTS
  // thenables and inner promises. `async m(){ return this.#m(); }` must
  // resolve to the inner async method's value, not to the promise object.
  ch27_resolve(rt, id, v)
  VObj(id)
}

///|
/// 27.2.1.3: the promise returned by an async function whose body throws is
/// already rejected. Unlike `ch27_reject` this needs no pending state or
/// reaction queue — the promise is created settled, so any `.then` attached
/// afterwards is enqueued by the normal reaction path.
fn make_rejected_promise(rt : RT, reason : Value) -> Value {
  let id = new_obj(rt, "Promise", proto_of(rt, "Promise"))
  set_prop(rt, id, "_state", VStr("rejected"))
  set_prop(rt, id, "_value", VUndefined)
  set_prop(rt, id, "_reason", reason)
  VObj(id)
}

///|
fn promise_value(rt : RT, v : Value) -> Value {
  match v {
    VObj(id) => {
      if id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "Promise" {
        return get_prop(rt, id, "_value")
      }
      v
    }
    _ => v
  }
}

///|
fn str_contains(hay : String, needle : String) -> Bool {
  if needle.length() == 0 {
    return true
  }
  let mut i = 0
  while i + needle.length() <= hay.length() {
    let mut j = 0
    let mut ok = true
    while j < needle.length() {
      if hay[i + j] != needle[j] {
        ok = false
        break
      }
      j = j + 1
    }
    if ok {
      return true
    }
    i = i + 1
  }
  false
}

///|
fn str_index_of(hay : String, needle : String, from : Int32) -> Int32 {
  let mut i = if from < 0 { 0 } else { from }
  while i + needle.length() <= hay.length() {
    let mut j = 0
    let mut ok = true
    while j < needle.length() {
      if hay[i + j] != needle[j] {
        ok = false
        break
      }
      j = j + 1
    }
    if ok {
      return i
    }
    i = i + 1
  }
  -1
}

///|

///|
let case_upper_map : Array[(Int32, Array[Int32])] = [
  (223, [83, 83]),
  (304, [304]),
  (329, [700, 78]),
  (496, [74, 780]),
  (912, [921, 776, 769]),
  (944, [933, 776, 769]),
  (1415, [1333, 1362]),
  (7830, [72, 817]),
  (7831, [84, 776]),
  (7832, [87, 778]),
  (7833, [89, 778]),
  (7834, [65, 702]),
  (8016, [933, 787]),
  (8018, [933, 787, 768]),
  (8020, [933, 787, 769]),
  (8022, [933, 787, 834]),
  (8064, [7944, 921]),
  (8065, [7945, 921]),
  (8066, [7946, 921]),
  (8067, [7947, 921]),
  (8068, [7948, 921]),
  (8069, [7949, 921]),
  (8070, [7950, 921]),
  (8071, [7951, 921]),
  (8072, [7944, 921]),
  (8073, [7945, 921]),
  (8074, [7946, 921]),
  (8075, [7947, 921]),
  (8076, [7948, 921]),
  (8077, [7949, 921]),
  (8078, [7950, 921]),
  (8079, [7951, 921]),
  (8080, [7976, 921]),
  (8081, [7977, 921]),
  (8082, [7978, 921]),
  (8083, [7979, 921]),
  (8084, [7980, 921]),
  (8085, [7981, 921]),
  (8086, [7982, 921]),
  (8087, [7983, 921]),
  (8088, [7976, 921]),
  (8089, [7977, 921]),
  (8090, [7978, 921]),
  (8091, [7979, 921]),
  (8092, [7980, 921]),
  (8093, [7981, 921]),
  (8094, [7982, 921]),
  (8095, [7983, 921]),
  (8096, [8040, 921]),
  (8097, [8041, 921]),
  (8098, [8042, 921]),
  (8099, [8043, 921]),
  (8100, [8044, 921]),
  (8101, [8045, 921]),
  (8102, [8046, 921]),
  (8103, [8047, 921]),
  (8104, [8040, 921]),
  (8105, [8041, 921]),
  (8106, [8042, 921]),
  (8107, [8043, 921]),
  (8108, [8044, 921]),
  (8109, [8045, 921]),
  (8110, [8046, 921]),
  (8111, [8047, 921]),
  (8114, [8122, 921]),
  (8115, [913, 921]),
  (8116, [902, 921]),
  (8118, [913, 834]),
  (8119, [913, 834, 921]),
  (8124, [913, 921]),
  (8130, [8138, 921]),
  (8131, [919, 921]),
  (8132, [905, 921]),
  (8134, [919, 834]),
  (8135, [919, 834, 921]),
  (8140, [919, 921]),
  (8146, [921, 776, 768]),
  (8147, [921, 776, 769]),
  (8150, [921, 834]),
  (8151, [921, 776, 834]),
  (8162, [933, 776, 768]),
  (8163, [933, 776, 769]),
  (8164, [929, 787]),
  (8166, [933, 834]),
  (8167, [933, 776, 834]),
  (8178, [8186, 921]),
  (8179, [937, 921]),
  (8180, [911, 921]),
  (8182, [937, 834]),
  (8183, [937, 834, 921]),
  (8188, [937, 921]),
  (64256, [70, 70]),
  (64257, [70, 73]),
  (64258, [70, 76]),
  (64259, [70, 70, 73]),
  (64260, [70, 70, 76]),
  (64261, [83, 84]),
  (64262, [83, 84]),
  (64275, [1348, 1350]),
  (64276, [1348, 1333]),
  (64277, [1348, 1339]),
  (64278, [1358, 1350]),
  (64279, [1348, 1341]),
  (66600, [55297, 56320]),
  (66601, [55297, 56321]),
  (66602, [55297, 56322]),
  (66603, [55297, 56323]),
  (66604, [55297, 56324]),
  (66605, [55297, 56325]),
  (66606, [55297, 56326]),
  (66607, [55297, 56327]),
  (66608, [55297, 56328]),
  (66609, [55297, 56329]),
  (66610, [55297, 56330]),
  (66611, [55297, 56331]),
  (66612, [55297, 56332]),
  (66613, [55297, 56333]),
  (66614, [55297, 56334]),
  (66615, [55297, 56335]),
  (66616, [55297, 56336]),
  (66617, [55297, 56337]),
  (66618, [55297, 56338]),
  (66619, [55297, 56339]),
  (66620, [55297, 56340]),
  (66621, [55297, 56341]),
  (66622, [55297, 56342]),
  (66623, [55297, 56343]),
  (66624, [55297, 56344]),
  (66625, [55297, 56345]),
  (66626, [55297, 56346]),
  (66627, [55297, 56347]),
  (66628, [55297, 56348]),
  (66629, [55297, 56349]),
  (66630, [55297, 56350]),
  (66631, [55297, 56351]),
  (66632, [55297, 56352]),
  (66633, [55297, 56353]),
  (66634, [55297, 56354]),
  (66635, [55297, 56355]),
  (66636, [55297, 56356]),
  (66637, [55297, 56357]),
  (66638, [55297, 56358]),
  (66639, [55297, 56359]),
]

///|
let case_lower_map : Array[(Int32, Array[Int32])] = [
  (223, [223]),
  (304, [105, 775]),
  (329, [329]),
  (496, [496]),
  (912, [912]),
  (944, [944]),
  (1415, [1415]),
  (7830, [7830]),
  (7831, [7831]),
  (7832, [7832]),
  (7833, [7833]),
  (7834, [7834]),
  (8016, [8016]),
  (8018, [8018]),
  (8020, [8020]),
  (8022, [8022]),
  (8064, [8064]),
  (8065, [8065]),
  (8066, [8066]),
  (8067, [8067]),
  (8068, [8068]),
  (8069, [8069]),
  (8070, [8070]),
  (8071, [8071]),
  (8072, [8064]),
  (8073, [8065]),
  (8074, [8066]),
  (8075, [8067]),
  (8076, [8068]),
  (8077, [8069]),
  (8078, [8070]),
  (8079, [8071]),
  (8080, [8080]),
  (8081, [8081]),
  (8082, [8082]),
  (8083, [8083]),
  (8084, [8084]),
  (8085, [8085]),
  (8086, [8086]),
  (8087, [8087]),
  (8088, [8080]),
  (8089, [8081]),
  (8090, [8082]),
  (8091, [8083]),
  (8092, [8084]),
  (8093, [8085]),
  (8094, [8086]),
  (8095, [8087]),
  (8096, [8096]),
  (8097, [8097]),
  (8098, [8098]),
  (8099, [8099]),
  (8100, [8100]),
  (8101, [8101]),
  (8102, [8102]),
  (8103, [8103]),
  (8104, [8096]),
  (8105, [8097]),
  (8106, [8098]),
  (8107, [8099]),
  (8108, [8100]),
  (8109, [8101]),
  (8110, [8102]),
  (8111, [8103]),
  (8114, [8114]),
  (8115, [8115]),
  (8116, [8116]),
  (8118, [8118]),
  (8119, [8119]),
  (8124, [8115]),
  (8130, [8130]),
  (8131, [8131]),
  (8132, [8132]),
  (8134, [8134]),
  (8135, [8135]),
  (8140, [8131]),
  (8146, [8146]),
  (8147, [8147]),
  (8150, [8150]),
  (8151, [8151]),
  (8162, [8162]),
  (8163, [8163]),
  (8164, [8164]),
  (8166, [8166]),
  (8167, [8167]),
  (8178, [8178]),
  (8179, [8179]),
  (8180, [8180]),
  (8182, [8182]),
  (8183, [8183]),
  (8188, [8179]),
  (64256, [64256]),
  (64257, [64257]),
  (64258, [64258]),
  (64259, [64259]),
  (64260, [64260]),
  (64261, [64261]),
  (64262, [64262]),
  (64275, [64275]),
  (64276, [64276]),
  (64277, [64277]),
  (64278, [64278]),
  (64279, [64279]),
  (66560, [55297, 56360]),
  (66561, [55297, 56361]),
  (66562, [55297, 56362]),
  (66563, [55297, 56363]),
  (66564, [55297, 56364]),
  (66565, [55297, 56365]),
  (66566, [55297, 56366]),
  (66567, [55297, 56367]),
  (66568, [55297, 56368]),
  (66569, [55297, 56369]),
  (66570, [55297, 56370]),
  (66571, [55297, 56371]),
  (66572, [55297, 56372]),
  (66573, [55297, 56373]),
  (66574, [55297, 56374]),
  (66575, [55297, 56375]),
  (66576, [55297, 56376]),
  (66577, [55297, 56377]),
  (66578, [55297, 56378]),
  (66579, [55297, 56379]),
  (66580, [55297, 56380]),
  (66581, [55297, 56381]),
  (66582, [55297, 56382]),
  (66583, [55297, 56383]),
  (66584, [55297, 56384]),
  (66585, [55297, 56385]),
  (66586, [55297, 56386]),
  (66587, [55297, 56387]),
  (66588, [55297, 56388]),
  (66589, [55297, 56389]),
  (66590, [55297, 56390]),
  (66591, [55297, 56391]),
  (66592, [55297, 56392]),
  (66593, [55297, 56393]),
  (66594, [55297, 56394]),
  (66595, [55297, 56395]),
  (66596, [55297, 56396]),
  (66597, [55297, 56397]),
  (66598, [55297, 56398]),
  (66599, [55297, 56399]),
]

///|
/// 22.1.3.29 / .30: Unicode Default Case Conversion. `s` is a UTF-16
/// code-unit sequence; a surrogate pair is decoded to its code point
/// before the map lookup, and the mapping (which may be multi-character
/// or a surrogate pair) is emitted as code units.
fn case_map_lookup(cp : Int32, upper : Bool) -> Array[Int32] {
  let t = if upper { case_upper_map } else { case_lower_map }
  let mut i = 0
  while i < t.length() {
    if t[i].0 == cp {
      return t[i].1
    }
    i = i + 1
  }
  []
}

///|
fn ch22_cp_at(s : String, i : Int32) -> (Int32, Int32) {
  let c = s[i].to_int()
  if c >= 55296 && c <= 56319 && i + 1 < s.length() {
    let lo = s[i + 1].to_int()
    if lo >= 56320 && lo <= 57343 {
      return ((c - 55296) * 1024 + (lo - 56320) + 65536, i + 2)
    }
  }
  (c, i + 1)
}

///|
/// `ch22_unicode_prop_lookup` + `ch22_unicode_decode_set` are the same
/// UCD binary-property tables used by RegExp \p{...}. Reuse them for
/// the Cased / Case_Ignorable predicates of Final_Sigma.
fn ch22_case_prop(cp : Int32, name : String) -> Bool {
  // UCD PropList: U+0300..U+036F (Combining Diacritical Marks) are
  // Case_Ignorable, including U+0345 COMBINING GREEK YPOGEGRAMMENI --
  // which is ALSO Cased. Final_Sigma must skip it on both sides
  // (special_casing_conditional.js). The compressed \p{...} table
  // omits part of this block.
  if name == "caseignorable" && cp >= 768 && cp <= 879 {
    return true
  }
  // UCD PropList Cased also covers the Greek block, which the compressed
  // \p{...} table omits. Final_Sigma's before/after checks need 0391
  // (GREEK CAPITAL LETTER ALPHA) to count as Cased.
  if name == "cased" {
    if (cp >= 65 && cp <= 90) ||
      (cp >= 97 && cp <= 122) ||
      (cp >= 913 && cp <= 937 && cp != 930) ||
      (cp >= 945 && cp <= 969) {
      return true
    }
  }
  let id = ch22_unicode_prop_lookup(name)
  if id < 0 {
    return false
  }
  let rs : Array[(Int32, Int32)] = []
  ch22_unicode_decode_set(id, rs)
  let mut k = 0
  while k < rs.length() {
    if cp >= rs[k].0 && cp <= rs[k].1 {
      return true
    }
    k = k + 1
  }
  false
}

///|
fn ch22_final_sigma(s : String, sigma_at : Int32, sigma_end : Int32) -> Bool {
  // Before: the nearest non-Case_Ignorable character must be Cased.
  let mut j = 0
  let mut before = false
  while j < sigma_at {
    let pp = ch22_cp_at(s, j)
    if ch22_case_prop(pp.0, "caseignorable") == false {
      before = ch22_case_prop(pp.0, "cased")
    }
    j = pp.1
  }
  if before == false {
    return false
  }
  // After: no Cased character may follow (skipping Case_Ignorable).
  let mut k = sigma_end
  while k < s.length() {
    let pp = ch22_cp_at(s, k)
    if ch22_case_prop(pp.0, "caseignorable") == false {
      return ch22_case_prop(pp.0, "cased") == false
    }
    k = pp.1
  }
  true
}

///|
fn case_convert(s : String, upper : Bool) -> String {
  let mut out = ""
  let mut i = 0
  while i < s.length() {
    let start = i
    let c = s[i].to_int()
    let mut cp = c
    if c >= 55296 && c <= 56319 && i + 1 < s.length() {
      let lo = s[i + 1].to_int()
      if lo >= 56320 && lo <= 57343 {
        cp = (c - 55296) * 1024 + (lo - 56320) + 65536
        i = i + 1
      }
    }
    // 22.1.3.22 / SpecialCasing.txt Final_Sigma: 03A3 lowercases to
    // 03C2 only when preceded by Cased (Case_Ignorable in between) and
    // NOT followed by Cased. case_lower_map has no 03A3 entry at all,
    // so the flat lookup left the capital sigma unchanged.
    if upper == false && cp == 931 {
      let is_final = ch22_final_sigma(s, start, i + 1)
      let sigma = if is_final { 962 } else { 963 }
      out = out + char_of(sigma)
      i = i + 1
      continue
    }
    let m = case_map_lookup(cp, upper)
    if m.length() > 0 {
      let mut j = 0
      while j < m.length() {
        out = out + char_of(m[j])
        j = j + 1
      }
    } else if upper && cp >= 97 && cp <= 122 {
      out = out + char_of(cp - 32)
    } else if upper == false && cp >= 65 && cp <= 90 {
      out = out + char_of(cp + 32)
    } else if upper == false && cp >= 913 && cp <= 937 && cp != 930 {
      // Greek capital letters (except the unassigned 03A2) lowercase by
      // +32; 03A3 is handled by Final_Sigma above.
      out = out + char_of(cp + 32)
    } else if upper && cp >= 945 && cp <= 969 && cp != 962 {
      out = out + char_of(cp - 32)
    } else if upper && cp == 962 {
      out = out + char_of(931)
    } else if cp > 65535 {
      let v = cp - 65536
      out = out + char_of(v / 1024 + 55296)
      out = out + char_of(v % 1024 + 56320)
    } else {
      out = out + char_of(cp)
    }
    i = i + 1
  }
  out
}

///|
fn to_upper(s : String) -> String {
  case_convert(s, true)
}

///|
fn to_lower(s : String) -> String {
  case_convert(s, false)
}

///|
fn trim_str(s : String) -> String {
  let mut a = 0
  let mut b = s.length()
  while a < b {
    let c = s[a].to_int()
    if c == 32 || c == 9 || c == 10 || c == 13 {
      a = a + 1
    } else {
      break
    }
  }
  while b > a {
    let c = s[b - 1].to_int()
    if c == 32 || c == 9 || c == 10 || c == 13 {
      b = b - 1
    } else {
      break
    }
  }
  slice_str(s, a, b)
}

///|
fn repeat_str(s : String, n : Int32) -> String {
  let mut out = ""
  let mut i = 0
  while i < n {
    out = out + s
    i = i + 1
  }
  out
}

///|
fn sqrt_d(d : Double) -> Double {
  // IEEE-754 f64.sqrt via MoonBit's intrinsic: correctly rounded (6.1.6.1.3).
  // The old Newton loop was 1 ulp off on ~1% of the 1000 official
  // Math.sqrt/results.js doubles (and lost the sign of -0).
  d.sqrt()
}

///|
fn pow_d(a : Double, b : Double) -> Double {
  if is_nan(a) || is_nan(b) {
    return nan()
  }
  if b == 0.0 {
    return 1.0
  }
  // 6.1.6.1.3: non-finite operands are resolved by ch21_pow(), the single
  // semantic entry point. Returning NaN here keeps this low-level helper
  // total: the old `while e >= 1.0 { e = e - 1.0 }` never terminated for
  // e = +Infinity, which killed CI run 48521640333 batch 68 (431 s, no
  // `Total tests:` line) on
  // test/language/expressions/exponentiation/applying-the-exp-operator_A10.js.
  if a == inf() || a == 0.0 - inf() || b == inf() || b == 0.0 - inf() {
    return nan()
  }
  // Exponentiation by squaring: O(log |b|) instead of the old O(|b|) loop,
  // which also iterated 1e17 times for a large finite integer exponent.
  // `e` stays in the Double domain (exact for integers below 2^53), so no
  // Int32 overflow appears. Fractional exponents are handled by ch21_pow's
  // exp/ln path; keeping the same truncation here preserves behaviour for
  // internal callers such as ch25_structured.mbt.
  let mut base = a
  let mut e = abs_d(b)
  let mut r = 1.0
  while e >= 1.0 {
    if mod_u(e, 2.0) == 1.0 {
      r = r * base
    }
    base = base * base
    e = floor_d(e / 2.0)
  }
  if b < 0.0 {
    1.0 / r
  } else {
    r
  }
}

///|
fn abs_d(d : Double) -> Double {
  if d < 0.0 {
    -d
  } else {
    d
  }
}

///|
fn floor_d(d : Double) -> Double {
  // |d| >= 2**63 is always an integer in IEEE-754 (the ulp there is at
  // least 2048). to_int64() would saturate at 2**63 and turn every
  // large intermediate (ch21_pow10 scale products) into 9.223e18.
  if d >= 9223372036854775808.0 || d <= 0.0 - 9223372036854775808.0 {
    return d
  }
  let i = d.to_int64()
  let f = i.to_double()
  if d < f {
    f - 1.0
  } else {
    f
  }
}

///|
fn ceil_d(d : Double) -> Double {
  if d >= 9223372036854775808.0 || d <= 0.0 - 9223372036854775808.0 {
    return d
  }
  let i = d.to_int64()
  let f = i.to_double()
  if d > f {
    f + 1.0
  } else {
    f
  }
}

///|
/// Create every intrinsic prototype object (the 6.1.7.4 well-known intrinsic
/// table) and register it under its name. Per-clause registrations live in the
/// init_chNN functions of the clause files (ECMA-262 17th ed. clauses 19-27).
fn bootstrap_protos(rt : RT) -> Unit {
  let op = new_obj(rt, "Object", -1)
  set_proto(rt, "Object", op)

  // 20.5 Error family: each error type has its own prototype below Error.prototype.
  let ep = new_obj(rt, "Error", op)
  set_proto(rt, "Error", ep)
  let ek : Array[String] = [
    "EvalError", "RangeError", "ReferenceError", "SyntaxError", "TypeError", "URIError",
    "AggregateError",
  ]
  let mut ei = 0
  while ei < ek.length() {
    let p = new_obj(rt, ek[ei], ep)
    set_proto(rt, ek[ei], p)
    ei = ei + 1
  }

  // Ordinary prototypes chained to Object.prototype.
  let simple : Array[String] = [
    "Array", "String", "Number", "Boolean", "Function", "BigInt", "Symbol", "Date",
    "RegExp", "Map", "Set", "WeakMap", "WeakSet", "WeakRef", "FinalizationRegistry",
    "Promise", "ArrayBuffer", "SharedArrayBuffer", "DataView", "Iterator", "GeneratorFunction",
    "AsyncFunction", "AsyncGeneratorFunction", "ShadowRealm",
  ]
  let mut si = 0
  while si < simple.length() {
    let nm = simple[si]
    // 27.4.2 / 27.5.2 / 27.6.2: the three dynamic-function prototypes
    // inherit from %Function.prototype%, NOT %Object.prototype%. Otherwise
    // `(async function* () {}).bind` / .call / .apply resolve to undefined
    // ("undefined is not a function" in
    // superclass-async-generator-function.js). "Function" is created
    // earlier in `simple`, so proto_of("Function") is available here.
    let parent = if nm == "GeneratorFunction" ||
      nm == "AsyncFunction" ||
      nm == "AsyncGeneratorFunction" {
      proto_of(rt, "Function")
    } else {
      op
    }
    let p = new_obj(rt, nm, parent)
    set_proto(rt, nm, p)
    si = si + 1
  }
  // 28.1 / 27.x / 26.x: the ordinary prototypes of these intrinsics own
  // @@toStringTag as a non-writable, non-enumerable, configurable value
  // property. verifyProperty(*.prototype, Symbol.toStringTag, ...) asserts
  // both the own-property existence and the exact W/E/C flags.
  let otag = to_property_key(VSymbol("Symbol.toStringTag"), rt)
  let otags : Array[(String, String)] = [
    ("WeakRef", "WeakRef"),
    ("FinalizationRegistry", "FinalizationRegistry"),
    ("ShadowRealm", "ShadowRealm"),
    ("GeneratorFunction", "GeneratorFunction"),
    ("AsyncGeneratorFunction", "AsyncGeneratorFunction"),
    ("AsyncFunction", "AsyncFunction"),
    ("DataView", "DataView"),
    ("SharedArrayBuffer", "SharedArrayBuffer"),
    ("ArrayBuffer", "ArrayBuffer"),
  ]
  let mut oi = 0
  while oi < otags.length() {
    let (nm, tv) = otags[oi]
    let pid = proto_of(rt, nm)
    if pid >= 0 {
      set_prop(rt, pid, otag, VStr(tv))
      ch20_set_flags(rt, VObj(pid), otag, false, false, true)
    }
    oi = oi + 1
  }
  // 20.1.3 / 20.3.3: Number.prototype and Boolean.prototype are themselves
  // exotic objects holding [[NumberData]] = +0 and [[BooleanData]] = false.
  // Their methods use thisNumberValue / thisBooleanValue, so calling them
  // with the prototype as the receiver must succeed (e.g.
  // `Number.prototype.toString()` returns "0"), not throw a TypeError.
  // The hidden elems slot is invisible for these non-indexed kinds.
  let np = proto_of(rt, "Number")
  if np >= 0 {
    rt.objs[np].elems.push(VNum(0.0))
  }
  let bp = proto_of(rt, "Boolean")
  if bp >= 0 {
    rt.objs[bp].elems.push(VBool(false))
  }

  // %Iterator% specializations chain to Iterator.prototype.
  let ip = proto_of(rt, "Iterator")
  // 27.1.3: %Iterator.prototype%[@@toStringTag] = "Iterator"; each
  // specialization overrides it with its own brand name. These are
  // non-enumerable, configurable value properties (Lumen installs the
  // same set via set_to_string_tag). Object.prototype.toString reads them
  // through Get(), so a `delete` on the specialization falls back to the
  // inherited "Iterator" tag.
  let itag = to_property_key(VSymbol("Symbol.toStringTag"), rt)
  set_prop(rt, ip, itag, VStr("Iterator"))
  ch20_set_flags(rt, VObj(ip), itag, false, false, true)
  let its : Array[String] = [
    "ArrayIterator", "StringIterator", "MapIterator", "SetIterator", "Generator",
    "AsyncGenerator", "RegExpStringIterator",
  ]
  let itags : Array[String] = [
    "Array Iterator", "String Iterator", "Map Iterator", "Set Iterator", "Generator",
    "AsyncGenerator", "RegExp String Iterator",
  ]
  let mut ii = 0
  while ii < its.length() {
    let p = new_obj(rt, its[ii], ip)
    set_prop(rt, p, itag, VStr(itags[ii]))
    ch20_set_flags(rt, VObj(p), itag, false, false, true)
    // 23.1.5.2.2 / 24.1.5.2.2 / 24.2.5.2.2 / 22.1.5.2.2: each
    // %*IteratorPrototype% owns a `next` method. The 4 snapshot
    // specializations share the existing "Iterator.prototype.next"
    // cursor fast path; Generator / AsyncGenerator install their own
    // CEK-machine `next` in init_gen / init_async_gen.
    if its[ii] != "Generator" && its[ii] != "AsyncGenerator" {
      def(rt, p, "next", "Iterator.prototype.next")
    }
    set_proto(rt, its[ii], p)
    ii = ii + 1
  }

  // %TypedArray% and the concrete TypedArray prototypes (23.2).
  let tp = new_obj(rt, "TypedArray", op)
  set_proto(rt, "TypedArray", tp)
  let tas : Array[String] = [
    "Int8Array", "Uint8Array", "Uint8ClampedArray", "Int16Array", "Uint16Array",
    "Int32Array", "Uint32Array", "Float16Array", "Float32Array", "Float64Array", "BigInt64Array",
    "BigUint64Array",
  ]
  let mut ti = 0
  while ti < tas.length() {
    let p = new_obj(rt, tas[ti], tp)
    set_proto(rt, tas[ti], p)
    ti = ti + 1
  }
}

///|
/// 25.2.1.3 IsDetachedBuffer / 25.2.2.9 DetachArrayBuffer. The hidden
/// `_detached` slot is written by the $262 host shim's detachArrayBuffer;
/// ValidateTypedArray (23.2.5.1.1) and the view getters consult it.
fn ab_is_detached(rt : RT, id : Int32) -> Bool {
  id >= 0 && id < rt.objs.length() && rt.objs[id].props.contains("_detached")
}

///|
/// 6.2.9 Data Blocks. A byte Data Block is stored in the arena object’s
/// `elems` field as one VNum per byte. Shared by clauses 23 and 25.
/// 6.2.9.1 CreateByteDataBlock / 25.3 SharedArrayBuffer: the Data Block
/// owner carries its own intrinsic kind so IsSharedArrayBuffer and
/// ValidateSharedIntegerTypedArray can observe it without a side table.
fn ab_new_kind(rt : RT, size : Int32, kind : String) -> Int32 {
  // 9.3 / 25.2.1.1: the Data Block owner belongs to the RUNNING realm.
  // A TypedArray built by another realm's constructor materialises its
  // `.buffer` here, so it must inherit THAT realm's %ArrayBuffer.prototype%
  // (not the main realm's). Same active_realm_proto pattern as regexp
  // literals and array literals.
  let arp = active_realm_proto(rt, kind)
  let id = new_obj(
    rt,
    kind,
    if arp >= 0 { arp } else { proto_of(rt, kind) },
  )
  let mut i = 0
  while i < size {
    rt.objs[id].elems.push(VNum(0.0))
    i = i + 1
  }
  // 25.1.4.1 / 25.3.4.1: EVERY Data Block owner — including the lazily
  // materialised `.buffer` of a TypedArray built from an iterable/length —
  // must expose byteLength. A missing slot made `new TA(arr).buffer` read
  // undefined, poisoning the testTypedArray.js resizable-buffer factories.
  set_prop(rt, id, "byteLength", VNum(size.to_double()))
  // 25.2.1.1: [[ArrayBufferData]] internal slot marker. An empty Data
  // Block owner is otherwise indistinguishable from ArrayBuffer.prototype
  // / Object.create(ArrayBuffer.prototype), which must fail
  // RequireInternalSlot in every getter's Early Error check.
  set_prop(rt, id, "_abData", VBool(true))
  id
}

///|
fn ab_new(rt : RT, size : Int32) -> Int32 {
  ab_new_kind(rt, size, "ArrayBuffer")
}

///|
fn ab_size(rt : RT, id : Int32) -> Int32 {
  if id >= 0 && id < rt.objs.length() {
    rt.objs[id].elems.length()
  } else {
    0
  }
}

///|
fn ab_get_byte(rt : RT, id : Int32, off : Int32) -> Int32 {
  if id < 0 || id >= rt.objs.length() {
    return 0
  }
  let e = rt.objs[id].elems
  if off < 0 || off >= e.length() {
    return 0
  }
  match e[off] {
    VNum(d) => d.to_int()
    _ => 0
  }
}

///|
fn ab_set_byte(rt : RT, id : Int32, off : Int32, b : Int32) -> Unit {
  if id < 0 || id >= rt.objs.length() {
    return
  }
  let e = rt.objs[id].elems
  if off < 0 || off >= e.length() {
    return
  }
  e[off] = VNum(b.to_double())
}

///|
/// Register prototypes and the global object. Called once per evaluation.
fn init_runtime(rt : RT) -> Unit {
  bootstrap_protos(rt)

  // 10.2.4 %ThrowTypeError%: a Realm-wide, non-extensible built-in function
  // with length 0 and name "". Calling it throws TypeError. Strict arguments
  // objects reference this SAME func id for both caller and callee, so
  // `Object.getOwnPropertyDescriptor(arguments, 'callee').get` is stable.
  // Hand-built rather than via make_native_func: that helper installs a
  // prototype and a table-derived length, neither of which applies here.
  let tte = make_func(
    rt,
    "",
    [],
    [],
    0,
    false,
    false,
    VUndefined,
    "%ThrowTypeError%",
  )
  let tid = func_id_of(tte)
  set_func_prop(rt, tid, "length", VNum(0.0))
  set_func_prop(rt, tid, "name", VStr(""))
  // 10.4.4.2: %ThrowTypeError% has [[Extensible]] = false.
  rt.funcs[tid].extensible[0] = false
  rt.throw_type_error[0] = tid

  // 9.3 Realms / 9.4 Execution Contexts: the outer environment of a Script
  // is a Global Environment Record, and `globalThis` denotes its global object.
  let genv = new_env_kind(rt, -1, "global")
  let g = new_obj(rt, "global", proto_of(rt, "Object"))
  rt.global[0] = g
  rt.envs[genv].vars[char_of(0) + "realm_global"] = VNum(g.to_double())
  rt.envs[genv].vars["globalThis"] = VObj(g)

  init_ch19(rt)
  init_ch20(rt)
  init_ch21(rt)
  init_ch22_text(rt)
  init_ch22_regexp(rt)
  init_ch23(rt)
  init_ch24(rt)
  init_ch25(rt)
  init_ch26(rt)
  init_ch27(rt)
  init_gen(rt)
  init_ch28_temporal(rt)
  init_ch29(rt)

  // Host console facility (not ECMA-262).
  let console = new_obj(rt, "console", proto_of(rt, "Object"))
  def(rt, console, "log", "console.log")
  def(rt, console, "warn", "console.warn")
  def(rt, console, "error", "console.error")
  set_global(rt, "console", VObj(console))
  // Legacy test262 host facility: `Array.print = print;` in
  // RegExp/prototype/Symbol.replace/coerce-global.js expects a global
  // `print` function. Reuse the already-registered console.log native.
  set_global(rt, "print", VNative("console.log"))

  // ---- 10.5 Proxy ----
  // Proxy is a constructor (unlike Symbol / BigInt, listed in
  // native_is_constructor's non_ctors): `new Proxy(target, handler)`.
  let proxy_ctor = make_native_func(rt, "Proxy", "Proxy", "Proxy")
  set_global(rt, "Proxy", proxy_ctor)
  // 28.2.2.1: Proxy.revocable is a static native with [[Length]] 2 and
  // [[Name]] "revocable" (supplied by intrinsic_attrs_of("Proxy.revocable")).
  let pcid = func_id_of(proxy_ctor)
  set_func_prop(rt, pcid, "revocable", VNative("Proxy.revocable"))
  ch20_set_flags(rt, proxy_ctor, "revocable", true, false, true)

  // Clause 28 Reflection shim (outside the 18-27 scope, kept as-is).
  let reflect = new_obj(rt, "Reflect", proto_of(rt, "Object"))
  // 28.1 Reflect[@@toStringTag] = "Reflect" (Lumen reflect.rs:288).
  let rtag = to_property_key(VSymbol("Symbol.toStringTag"), rt)
  set_prop(rt, reflect, rtag, VStr("Reflect"))
  ch20_set_flags(rt, VObj(reflect), rtag, false, false, true)
  // 28.1: the complete Reflect method set. Missing methods silently fell
  // through to not_impl, which made the whole `test/built-ins/Reflect`
  // subtree fail with TypeError instead of exercising the algorithms.
  let rm : Array[String] = [
    "apply", "construct", "defineProperty", "deleteProperty", "get", "getOwnPropertyDescriptor",
    "getPrototypeOf", "has", "isExtensible", "ownKeys", "preventExtensions", "set",
    "setPrototypeOf",
  ]
  let mut ri = 0
  while ri < rm.length() {
    def(rt, reflect, rm[ri], "Reflect." + rm[ri])
    ri = ri + 1
  }
  set_global(rt, "Reflect", VObj(reflect))
  // INTERPRETING.md: $262.detachArrayBuffer is a host hook. The runner shim
  // delegates to this non-enumerable-free, engine-owned native so a detached
  // Data Block is a real state change instead of a no-op.
  // ECMA-402 / 9.3.3: the Intl namespace owns 10 constructors and 2 static
  // methods. Their length/name fixtures already live in intrinsic_attrs.mbt;
  // set_method projects them through VNative::native_own_value, so no fake
  // localization behaviour is introduced here.
  let intl_id = new_obj(rt, "Intl", proto_of(rt, "Object"))
  // ECMA-402 / 9.3.3: each Intl constructor owns a real
  // %Intl.X.prototype% intrinsic object. Without them
  // `Intl.Segmenter.prototype` was undefined and Reflect.construct's
  // GetPrototypeFromConstructor fallback had nothing to fall back to
  // (intl402/*/proto-from-ctor-realm.js).
  let intl_ctors : Array[String] = [
    "Collator", "DateTimeFormat", "DisplayNames", "DurationFormat", "ListFormat",
    "Locale", "NumberFormat", "PluralRules", "RelativeTimeFormat", "Segmenter",
  ]
  let mut ip = 0
  while ip < intl_ctors.length() {
    let pn = "Intl." + intl_ctors[ip]
    let pid = new_obj(rt, pn + ".prototype", proto_of(rt, "Object"))
    set_proto(rt, pn, pid)
    ip = ip + 1
  }
  let intl_members : Array[String] = [
    "Collator", "DateTimeFormat", "DisplayNames", "DurationFormat", "ListFormat",
    "Locale", "NumberFormat", "PluralRules", "RelativeTimeFormat", "Segmenter", "getCanonicalLocales",
    "supportedValuesOf",
  ]
  let mut ii = 0
  while ii < intl_members.length() {
    let mn = intl_members[ii]
    let is_ctor = realm_has_str(intl_ctors, mn)
    if is_ctor {
      let c = make_native_func(rt, mn, "Intl." + mn, "Intl." + mn)
      ch20_store(rt, VObj(intl_id), mn, c)
      ch20_set_flags(rt, VObj(intl_id), mn, true, false, true)
      // ECMA-402: each Intl constructor owns a supportedLocalesOf static
      // method. Its length/name fixtures are intrinsic_attrs rows; VNative
      // projects them through native_own_value (no fake locale data here).
      if mn != "Locale" {
        let sl = "Intl." + mn + ".supportedLocalesOf"
        ch20_store(rt, c, "supportedLocalesOf", VNative(sl))
        ch20_set_flags(rt, c, "supportedLocalesOf", true, false, true)
      }
    } else {
      set_method(rt, VObj(intl_id), mn, "Intl." + mn)
    }
    ii = ii + 1
  }
  // 9.3.3 / ECMA-402: the prototype objects above own the methods whose
  // name+length fixtures are already registered in intrinsic_attrs.mbt.
  // set_method projects them through VNative::native_own_value, so the
  // function objects carry spec name/length and configurable descriptors
  // without inventing localization data (the dispatch names have no
  // call_native branch and report "not implemented" when invoked).
  let intl_proto_methods : Array[(String, String)] = [
    ("Collator", "resolvedOptions"),
    ("DateTimeFormat", "formatRange"),
    ("DateTimeFormat", "formatRangeToParts"),
    ("DateTimeFormat", "formatToParts"),
    ("DateTimeFormat", "resolvedOptions"),
    ("DisplayNames", "resolvedOptions"),
    ("DisplayNames", "of"),
    ("DurationFormat", "format"),
    ("DurationFormat", "formatToParts"),
    ("DurationFormat", "resolvedOptions"),
    ("ListFormat", "format"),
    ("ListFormat", "formatToParts"),
    ("ListFormat", "resolvedOptions"),
    ("Locale", "getCalendars"),
    ("Locale", "getCollations"),
    ("Locale", "getHourCycles"),
    ("Locale", "getNumberingSystems"),
    ("Locale", "getTextInfo"),
    ("Locale", "getTimeZones"),
    ("Locale", "getWeekInfo"),
    ("Locale", "toString"),
    ("Locale", "maximize"),
    ("Locale", "minimize"),
    ("NumberFormat", "formatRange"),
    ("NumberFormat", "formatRangeToParts"),
    ("NumberFormat", "formatToParts"),
    ("NumberFormat", "resolvedOptions"),
    ("PluralRules", "resolvedOptions"),
    ("PluralRules", "select"),
    ("PluralRules", "selectRange"),
    ("RelativeTimeFormat", "format"),
    ("RelativeTimeFormat", "formatToParts"),
    ("RelativeTimeFormat", "resolvedOptions"),
    ("Segmenter", "resolvedOptions"),
    ("Segmenter", "segment"),
  ]
  let mut im = 0
  while im < intl_proto_methods.length() {
    let (ctor, meth) = intl_proto_methods[im]
    set_method(
      rt,
      VObj(proto_of(rt, "Intl." + ctor)),
      meth,
      "Intl." + ctor + ".prototype." + meth,
    )
    im = im + 1
  }
  // Intl.Locale.prototype's 10 accessors: def_getter builds a real
  // built-in function with name "get <key>", length 0, writable:false,
  // enumerable:false, configurable:true — exactly verifyProperty's
  // expectation in hourCycle/name.js and the sibling name.js fixtures.
  let locale_getters : Array[String] = [
    "baseName", "calendar", "caseFirst", "collation", "firstDayOfWeek",
    "hourCycle", "language", "numberingSystem", "numeric", "region",
    "script", "variants",
  ]
  // ECMA-402: %Intl.Locale.prototype%[@@toStringTag] = "Intl.Locale"
  // (Intl.Locale/prototype/toStringTag/*). Object.prototype.toString
  // reads the @@toStringTag property through ch20_to_string_tag.
  let ltag = to_property_key(VSymbol("Symbol.toStringTag"), rt)
  set_prop(rt, proto_of(rt, "Intl.Locale"), ltag, VStr("Intl.Locale"))
  ch20_set_flags(rt, VObj(proto_of(rt, "Intl.Locale")), ltag, false, false, true)
  // ECMA-402 8.1: %Intl%[@@toStringTag] = "Intl"; 9.3.3: each service
  // constructor's prototype owns @@toStringTag = "Intl.<Name>" with the
  // same W/E/C flags (test262 intl402/*/prototype/toStringTag/*). Reuse
  // the otags loop's set_prop + ch20_set_flags pattern verbatim.
  set_prop(rt, intl_id, ltag, VStr("Intl"))
  ch20_set_flags(rt, VObj(intl_id), ltag, false, false, true)
  let intl_tags : Array[String] = [
    "Collator", "DateTimeFormat", "DisplayNames", "DurationFormat",
    "ListFormat", "NumberFormat", "PluralRules", "RelativeTimeFormat",
    "Segmenter",
  ]
  let mut ti = 0
  while ti < intl_tags.length() {
    let tn = "Intl." + intl_tags[ti]
    let tpid = proto_of(rt, tn)
    if tpid >= 0 {
      set_prop(rt, tpid, ltag, VStr(tn))
      ch20_set_flags(rt, VObj(tpid), ltag, false, false, true)
    }
    ti = ti + 1
  }
  let mut lg = 0
  while lg < locale_getters.length() {
    let k = locale_getters[lg]
    def_getter(
      rt,
      proto_of(rt, "Intl.Locale"),
      k,
      "Intl.Locale.prototype.get." + k,
    )
    lg = lg + 1
  }
  // ECMA-402: Intl.Collator.prototype.compare and
  // Intl.NumberFormat.prototype.format are ACCESSOR properties whose
  // getters return bound built-in functions. def_getter installs a real
  // built-in function with name "get <key>", length 0 and the spec
  // enumerable/configurable flags.
  def_getter(
    rt,
    proto_of(rt, "Intl.Collator"),
    "compare",
    "Intl.Collator.prototype.get.compare",
  )
  def_getter(
    rt,
    proto_of(rt, "Intl.NumberFormat"),
    "format",
    "Intl.NumberFormat.prototype.get.format",
  )
  // ECMA-402 11.3.3: Intl.DateTimeFormat.prototype.format is the same
  // accessor shape as NumberFormat's; GetFormatFunction returns a bound
  // built-in function with length 0.
  def_getter(
    rt,
    proto_of(rt, "Intl.DateTimeFormat"),
    "format",
    "Intl.DateTimeFormat.prototype.get.format",
  )
  set_global(rt, "Intl", VObj(intl_id))
  set_global(rt, "__detachArrayBuffer", VNative("host.detachArrayBuffer"))
  set_global(rt, "__setCanBlock", VNative("host.setCanBlock"))
  // Annex B.3.7 / test262 $262 host contract: the IsHTMLDDA value has an
  // [[IsHTMLDDA]] internal slot. It is callable, but typeof is "undefined",
  // ToBoolean is false and it compares as nullish.
  set_global(rt, "__IsHTMLDDA", VNative("host.IsHTMLDDA"))
  // $262.evalScript: a Script-goal evaluation in the SAME realm.
  set_global(rt, "__evalScript", VNative("host.evalScript"))
  // $262.createRealm: build a second Realm record with distinct
  // intrinsics, uniformly available to every test (INTERPRETING.md).
  set_global(rt, "__makeRealm", VNative("host.makeRealm"))
  // 9.3.3 / 23.x / 24.x / 27.x: C[@@species] accessor descriptors.
  // def_getter_func keeps the Func record's getters map, keys/props and
  // flags in sync, so Object.getOwnPropertyDescriptor(C, @@species)
  // projects a real accessor descriptor (get.name === "get [Symbol.species]").
  let species_owners : Array[String] = [
    "Array", "Map", "Set", "Promise", "RegExp",
  ]
  let mut soi = 0
  while soi < species_owners.length() {
    let owner = get_prop(rt, rt.global[0], species_owners[soi])
    match owner {
      VFunc(fid) =>
        def_getter_func(
          rt,
          fid,
          "Symbol.species",
          species_owners[soi] + ".Symbol.species",
        )
      _ => ()
    }
    soi = soi + 1
  }
  // 24.1.3.x / 24.2.3.x: `get Map.prototype.size` / `get Set.prototype.size`.
  def_getter(rt, proto_of(rt, "Map"), "size", "Map.prototype.get.size")
  def_getter(rt, proto_of(rt, "Set"), "size", "Set.prototype.get.size")
  set_global(rt, "globalThis", VObj(g))
}

///|
fn is_array(rt : RT, v : Value) -> Bool {
  // 7.2.2 IsArray: a Proxy's [[ProxyTarget]] is examined recursively.
  let mut cur = v
  let mut hops = 0
  while hops < 64 {
    match cur {
      VObj(id) =>
        if id >= 0 && id < rt.objs.length() {
          let o = rt.objs[id]
          if o.kind == "Array" {
            // 10.4.4 / 7.2.2: an arguments exotic object reuses the
            // dense-elems "Array" arena kind but is NOT an Array
            // exotic object. interp.mbt tags it with a hidden
            // "\0arguments" marker for ch20_to_string_tag; IsArray
            // must honour the same marker
            // (Array/isArray/15.4.3.2-1-13.js).
            if o.props.contains(char_of(0) + "arguments") {
              return false
            }
            return true
          }
          if o.kind == "Proxy" && ch27_is_object(o.props["_proxy_handler"]) {
            cur = o.props["_proxy_target"]
            hops = hops + 1
            continue
          }
        }
      _ => ()
    }
    return false
  }
  false
}
