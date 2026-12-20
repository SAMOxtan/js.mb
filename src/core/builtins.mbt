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
  }
  let id = new_func(rt, f)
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
    let parent = if is_async && gen_stmts_has_yield(body) {
      proto_of(rt, "AsyncGenerator")
    } else if gen_stmts_has_yield(body) {
      proto_of(rt, "Generator")
    } else {
      proto_of(rt, "Object")
    }
    let pid = new_obj(rt, "Object", parent)
    set_func_prop(rt, id, "prototype", VObj(pid))
    set_prop(rt, pid, "constructor", VFunc(id))
    // 10.2.2 / 20.2.4: a user function's prototype is writable,
    // non-enumerable, configurable; the backlink on that prototype is too.
    // 10.2.4 MakeConstructor: `prototype` is W=true E=false C=false
    // (the old C=true failed test/built-ins/Function/prototype descriptors).
    ch20_set_flags(rt, VFunc(id), "prototype", true, false, false)
    ch20_set_flags(rt, VObj(pid), "constructor", true, false, true)
  }
  VFunc(id)
}

///|
/// 27.6: an async generator function's `prototype` object inherits from
/// %AsyncGenerator.prototype% (installed by init_async_gen), whose own
/// parent is %AsyncIteratorPrototype%. make_func cannot see `is_gen`, so
/// the two creation sites that know it call this right after branding.
fn ch27_fix_async_gen_proto(rt : RT, f : Value) -> Unit {
  let fid = func_id_of(f)
  if fid < 0 || fid >= rt.funcs.length() {
    return
  }
  let ap = proto_of(rt, "AsyncGenerator")
  if ap < 0 {
    return
  }
  match rt.funcs[fid].props.get("prototype") {
    Some(VObj(pid)) =>
      if pid >= 0 && pid < rt.objs.length() {
        rt.objs[pid].proto[0] = ap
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
  let gp = proto_of(rt, "Generator")
  if gp < 0 {
    return
  }
  match rt.funcs[fid].props.get("prototype") {
    Some(VObj(pid)) =>
      if pid >= 0 && pid < rt.objs.length() {
        rt.objs[pid].proto[0] = gp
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
  let id = new_obj(rt, "Array", proto_of(rt, "Array"))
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
  let mut p = proto_of(rt, "Error")
  let kp = proto_of(rt, kind)
  if kp >= 0 {
    p = kp
  }
  let id = new_obj(rt, "Error", p)
  set_prop(rt, id, "message", VStr(msg))
  set_prop(rt, id, "name", VStr(kind))
  // 20.5: an Error instance inherits `constructor` from its realm's
  // <kind>.prototype; expose it directly so assert.throws(K, ...) and
  // `err instanceof K` can identify the error constructor.
  if rt.envs.length() > 0 && rt.envs[0].vars.contains(kind) {
    set_prop(rt, id, "constructor", rt.envs[0].vars[kind])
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
fn to_upper(s : String) -> String {
  let mut out = ""
  let mut i = 0
  while i < s.length() {
    let c = s[i].to_int()
    if c >= 97 && c <= 122 {
      out = out + char_of(c - 32)
    } else {
      out = out + char_of(c)
    }
    i = i + 1
  }
  out
}

///|
fn to_lower(s : String) -> String {
  let mut out = ""
  let mut i = 0
  while i < s.length() {
    let c = s[i].to_int()
    if c >= 65 && c <= 90 {
      out = out + char_of(c + 32)
    } else {
      out = out + char_of(c)
    }
    i = i + 1
  }
  out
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
  if d < 0.0 {
    return nan()
  }
  if d == 0.0 {
    return 0.0
  }
  let mut x = d
  let mut i = 0
  while i < 60 {
    x = (x + d / x) / 2.0
    i = i + 1
  }
  x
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
    "Int32Array", "Uint32Array", "Float32Array", "Float64Array", "BigInt64Array",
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
  let id = new_obj(rt, kind, proto_of(rt, kind))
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
  rt.throw_type_error[0] = tid

  // 9.3 Realms / 9.4 Execution Contexts: the outer environment of a Script
  // is a Global Environment Record, and `globalThis` denotes its global object.
  let genv = new_env_kind(rt, -1, "global")
  let g = new_obj(rt, "global", proto_of(rt, "Object"))
  rt.global[0] = g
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
  let intl_members : Array[String] = [
    "Collator", "DateTimeFormat", "DisplayNames", "DurationFormat", "ListFormat",
    "Locale", "NumberFormat", "PluralRules", "RelativeTimeFormat", "Segmenter", "getCanonicalLocales",
    "supportedValuesOf",
  ]
  let mut ii = 0
  while ii < intl_members.length() {
    set_method(rt, VObj(intl_id), intl_members[ii], "Intl." + intl_members[ii])
    ii = ii + 1
  }
  set_global(rt, "Intl", VObj(intl_id))
  set_global(rt, "__detachArrayBuffer", VNative("host.detachArrayBuffer"))
  set_global(rt, "__setCanBlock", VNative("host.setCanBlock"))
  // Annex B.3.7 / test262 $262 host contract: the IsHTMLDDA value has an
  // [[IsHTMLDDA]] internal slot. It is callable, but typeof is "undefined",
  // ToBoolean is false and it compares as nullish.
  set_global(rt, "__IsHTMLDDA", VNative("host.IsHTMLDDA"))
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
