/// 9.3 Realm Records / INTERPRETING.md $262.createRealm host contract.
///
/// The engine keeps ONE RT with ONE global object, but test262's
/// `$262.createRealm()` must return a global whose intrinsics are genuinely
/// distinct from the caller's: `assert.throws` compares `thrown.constructor`
/// by identity, and brand-checking getters compare `this` against THEIR OWN
/// realm's %X.prototype%. Aliasing every intrinsic except TypeError (the old
/// shim) collapsed those identities and made ~30 cross-realm cases fail.
///
/// `host.makeRealm` builds a fresh global object `g` with a small, FIXED set
/// of cloned intrinsics. Each cloned built-in is a distinct VFunc wrapping
/// the same native dispatch name, stamped with that realm's TypeError
/// constructor (`\0realm_err_ctor`) and, for accessors, its home intrinsic
/// prototype (`\0realm_home_proto`). call_value publishes both into
/// call-scoped cells so error_obj and the brand checks see the right realm.
/// This is injected uniformly by the runner shim, never per test case.

///|
fn realm_stamped_func(
  rt : RT,
  native : String,
  label : String,
  err : Value,
  home : Int32,
) -> Value {
  let f = make_func(rt, label, [], [], 0, false, false, VUndefined, native)
  let fid = func_id_of(f)
  rt.funcs[fid].props[char_of(0) + "realm_err_ctor"] = err
  rt.funcs[fid].props[char_of(0) + "realm_home_proto"] = VNum(home.to_double())
  // 9.3.3: built-in functions own non-writable, non-enumerable,
  // configurable `name` and `length` data properties.
  set_func_prop(rt, fid, "name", VStr(label))
  set_func_prop(rt, fid, "length", VNum(0.0))
  ch20_set_flags(rt, f, "name", false, false, true)
  ch20_set_flags(rt, f, "length", false, false, true)
  f
}

///|
/// Clone one intrinsic prototype: own data properties keep their values,
/// but VNative method values and accessor functions become FRESH stamped
/// VFuncs so `getA !== getB` and a realm-owned method throws that realm's
/// TypeError. Hidden attribute records are copied verbatim.
fn realm_clone_proto(rt : RT, orig : Int32, err : Value) -> Int32 {
  if orig < 0 || orig >= rt.objs.length() {
    return -1
  }
  let o = rt.objs[orig]
  let id = new_obj(rt, o.kind, o.proto[0])
  // Data properties (including the NUL-prefixed attribute records).
  let keys = o.keys
  let mut i = 0
  while i < keys.length() {
    let k = keys[i]
    match o.props.get(k) {
      Some(v) => {
        let cv = match v {
          VNative(n) => realm_stamped_func(rt, n, "", err, id)
          _ => v
        }
        set_prop(rt, id, k, cv)
      }
      None => ()
    }
    i = i + 1
  }
  // Hidden descriptors are stored under NUL keys that are not in `keys`.
  let hidden = o.props
  // Map iteration is not ordered here; copying every NUL-prefixed entry is
  // enough to preserve writable/enumerable/configurable flags.
  for k, v in hidden {
    if slice_str(k, 0, 1) == char_of(0) {
      rt.objs[id].props[k] = v
    }
  }
  // Accessor pairs: fresh getter/setter functions for THIS realm.
  let getters = o.getters
  let setters = o.setters
  let seen : Array[String] = []
  for k, gid in getters {
    if realm_has_str(seen, k) == false {
      seen.push(k)
    }
    let gf = realm_clone_accessor_fn(rt, gid, err, id)
    let sid = match setters.get(k) {
      Some(x) => func_id_of(realm_clone_accessor_fn(rt, x, err, id))
      None => -1
    }
    define_accessor(rt, id, k, func_id_of(gf), sid)
  }
  for k, sid in setters {
    if realm_has_str(seen, k) {
      continue
    }
    let sf = realm_clone_accessor_fn(rt, sid, err, id)
    define_accessor(rt, id, k, -1, func_id_of(sf))
  }
  rt.objs[id].extensible[0] = o.extensible[0]
  id
}

///|
fn realm_has_str(xs : Array[String], s : String) -> Bool {
  let mut i = 0
  while i < xs.length() {
    if xs[i] == s {
      return true
    }
    i = i + 1
  }
  false
}

///|
fn realm_clone_accessor_fn(rt : RT, fid : Int32, err : Value, home : Int32) -> Value {
  if fid < 0 || fid >= rt.funcs.length() {
    return VUndefined
  }
  let f = rt.funcs[fid]
  let out = realm_stamped_func(rt, f.native, f.name, err, home)
  let oid = func_id_of(out)
  // Mirror the original's own `name` / `length` values when present.
  match f.props.get("name") {
    Some(v) => set_func_prop(rt, oid, "name", v)
    None => ()
  }
  match f.props.get("length") {
    Some(v) => set_func_prop(rt, oid, "length", v)
    None => ()
  }
  out
}

///|
///|
fn host_make_realm(rt : RT) -> Value {
  let gid = new_obj(rt, "Object", -1)
  // Distinct TypeError / Error constructors. They are ordinary VFuncs
  // wrapping the same native dispatch, so `new g.TypeError()` still creates
  // a real Error instance of this engine, while `constructor` identity
  // differs from the main realm's.
  let te = realm_stamped_func(rt, "TypeError", "TypeError", VUndefined, -1)
  let er = realm_stamped_func(rt, "Error", "Error", VUndefined, -1)
  rt.funcs[func_id_of(te)].props[char_of(0) + "realm_err_ctor"] = te
  rt.funcs[func_id_of(er)].props[char_of(0) + "realm_err_ctor"] = te
  // Every realm-stamped function carries `te` as its realm marker, so hang
  // the realm's global object off `te` once and let the call machinery
  // derive it from the marker instead of threading a new argument through
  // every clone / creation path.
  rt.funcs[func_id_of(te)].props[char_of(0) + "realm_global"] = VNum(
    gid.to_double(),
  )
  rt.objs[gid].props[char_of(0) + "realm_err_fid"] = VNum(
    func_id_of(te).to_double(),
  )
  // Clone prototypes first so constructors can point at the clones.
  let proto_names : Array[String] = [
    "Object", "Function", "Error", "TypeError", "RegExp", "String", "Array",
    "Number", "Boolean", "Symbol", "Promise", "Map", "Set", "ShadowRealm",
    "Iterator", "Generator", "AsyncGenerator", "GeneratorFunction",
    "Float16Array",
    "AsyncGeneratorFunction", "AsyncFunction", "IteratorHelper", "DataView",
    "ArrayBuffer", "SharedArrayBuffer", "TypedArray",
    "Int8Array", "Uint8Array", "Uint8ClampedArray", "Int16Array", "Uint16Array",
    "Int32Array", "Uint32Array", "Float32Array", "Float64Array",
    "BigInt64Array", "BigUint64Array",
    "EvalError", "RangeError", "ReferenceError", "SyntaxError", "URIError",
    "AggregateError",
  ]
  let clones : Map[String, Int32] = Map::from_array([])
  let mut i = 0
  while i < proto_names.length() {
    let n = proto_names[i]
    let orig = proto_of(rt, n)
    if orig >= 0 {
      clones[n] = realm_clone_proto(rt, orig, te)
    }
    i = i + 1
  }
  // 9.1.1.3.3 GetPrototypeFromConstructor(NewTarget, "%X.prototype%"):
  // when `newTarget.prototype` is not an Object, the fallback intrinsic
  // comes from NEWTARGET's realm. Record every cloned prototype on the
  // realm marker so call_native_new_t can look it up by name
  // (*/proto-from-ctor-realm*.js).
  for n, cid in clones {
    rt.funcs[func_id_of(te)].props[char_of(0) + "realm_proto_" + n] = VNum(
      cid.to_double(),
    )
  }
  // 9.3 / ECMA-402: the host shim shares the single %Intl% namespace
  // object across realms, so each realm's %Intl.X.prototype% intrinsic IS
  // the main realm's registered prototype. Record it under the exact key
  // realm_proto_for(newTarget, name) consults, so a non-Object
  // newTarget.prototype falls back to that realm's intrinsic
  // (intl402/*/proto-from-ctor-realm.js).
  let intl_proto_names : Array[String] = [
    "Collator", "DateTimeFormat", "DisplayNames", "DurationFormat", "ListFormat",
    "Locale", "NumberFormat", "PluralRules", "RelativeTimeFormat", "Segmenter",
  ]
  let mut iz = 0
  while iz < intl_proto_names.length() {
    let pn = "Intl." + intl_proto_names[iz]
    let pp = proto_of(rt, pn)
    if pp >= 0 {
      rt.funcs[func_id_of(te)].props[char_of(0) + "realm_proto_" + pn] = VNum(
        pp.to_double(),
      )
    }
    iz = iz + 1
  }
  // 9.3 / 9.1.1.4: each realm owns its own Global Environment Record.
  // Indirect eval through `other.eval` must declare vars/functions on
  // THAT realm's global object, not the main realm's (18.2.1.1 step 11).
  let realm_env = new_env_kind(rt, -1, "global")
  // 9.1.1.4: bind the record to ITS global object. call_eval restores
  // rt.global[0] right after the eval, so a function created here still
  // needs this marker to sync `var` writes (Reflect/set.js,
  // eval-realm-indirect.js).
  rt.envs[realm_env].vars[char_of(0) + "realm_global"] = VNum(
    gid.to_double(),
  )
  rt.objs[gid].props[char_of(0) + "realm_global_env"] = VNum(
    realm_env.to_double(),
  )
  // 3.1: a ShadowRealm constructed from THIS realm's constructor must
  // inherit the cloned `ShadowRealm.prototype` (whose evaluate method is
  // stamped with this realm's TypeError), not the main realm's.
  match clones.get("ShadowRealm") {
    Some(sp) =>
      rt.funcs[func_id_of(te)].props[char_of(0) + "realm_sr_proto"] = VNum(
        sp.to_double(),
      )
    None => ()
  }
  // 10.2.2 / 9.1.1.3.3 OrdinaryCreateFromConstructor falls back to the
  // realm's OWN %Object.prototype% when `C.prototype` is null. Expose it
  // through the same realm marker (splitter-proto-from-ctor-realm.js).
  match clones.get("Object") {
    Some(op) => {
      rt.funcs[func_id_of(te)].props[char_of(0) + "realm_obj_proto"] = VNum(
        op.to_double(),
      )
      // 9.3 / 3.1: the fresh realm's GLOBAL object is an ordinary object
      // whose [[Prototype]] is that realm's %Object.prototype%. Without
      // this link `getPrototypeOf(globalThis)` is null while the realm's
      // own `Object.prototype` is the clone, so
      // globalthis-ordinary-object.js compares false and every subsequent
      // __proto__ / Reflect.setPrototypeOf assertion collapses.
      rt.objs[gid].proto[0] = op
    }
    None => ()
  }
  // Built-in prototypes inherit from %Object.prototype% of THEIR realm.
  // 20.5: the error family's prototypes derive from %Error.prototype%
  // (of the SAME realm), not directly from %Object.prototype%.
  let err_family : Array[String] = [
    "EvalError", "RangeError", "ReferenceError", "SyntaxError", "TypeError",
    "URIError", "AggregateError",
  ]
  let ta_protos : Array[String] = [
    "Int8Array", "Uint8Array", "Uint8ClampedArray", "Int16Array", "Uint16Array",
    "Int32Array", "Uint32Array", "Float16Array", "Float32Array", "Float64Array",
    "BigInt64Array", "BigUint64Array",
  ]
  for n, cid in clones {
    if n != "Object" {
      let mut is_ta = false
      let mut ti2 = 0
      while ti2 < ta_protos.length() {
        if ta_protos[ti2] == n {
          is_ta = true
        }
        ti2 = ti2 + 1
      }
      let mut is_err = false
      let mut ei = 0
      while ei < err_family.length() {
        if err_family[ei] == n {
          is_err = true
        }
        ei = ei + 1
      }
      if is_err && n != "Error" {
        match clones.get("Error") {
          Some(ep) => rt.objs[cid].proto[0] = ep
          None => ()
        }
      } else if is_ta {
        match clones.get("TypedArray") {
          Some(tp) => rt.objs[cid].proto[0] = tp
          None => ()
        }
      } else {
        match clones.get("Object") {
          Some(op) => rt.objs[cid].proto[0] = op
          None => ()
        }
      }
    }
  }
  // Distinct constructors: VFunc wrappers over the same native token, with
  // their `prototype` pointing at the cloned intrinsic prototype.
  let ctor_names : Array[String] = [
    "Object", "Function", "Error", "TypeError", "RegExp", "String", "Array",
    "Number", "Boolean", "Symbol", "Promise", "Map", "Set", "ShadowRealm",
    "Iterator", "EvalError", "RangeError", "ReferenceError", "SyntaxError",
    "URIError", "AggregateError", "GeneratorFunction", "AsyncFunction",
    "AsyncGeneratorFunction", "DataView", "ArrayBuffer", "SharedArrayBuffer",
    "TypedArray",
    "Int8Array", "Uint8Array", "Uint8ClampedArray", "Int16Array", "Uint16Array",
    "Int32Array", "Uint32Array", "Float16Array", "Float32Array", "Float64Array",
    "BigInt64Array", "BigUint64Array",
  ]
  i = 0
  while i < ctor_names.length() {
    let n = ctor_names[i]
    // TypeError / Error MUST be the same VFunc that was stamped onto every
    // cloned built-in above: `assert.throws(other.TypeError, ...)` compares
    // constructor identity, so a second "TypeError" wrapper would throw a
    // TypeError whose constructor is a DIFFERENT function with the same name.
    let c = if n == "TypeError" {
      te
    } else if n == "Error" {
      er
    } else {
      realm_stamped_func(rt, n, n, te, -1)
    }
    let cid = func_id_of(c)
    // 6.1.5.1 / 9.3: well-known symbols and static members such as
    // @@species are REALM-INDEPENDENT (shared across all realms). Copy
    // them from the main realm's constructor before installing this
    // realm's own `prototype`, so `other.Symbol.iterator === Symbol.iterator`
    // and `other.Array[Symbol.species]` resolve (built-ins/Symbol/*/cross-realm.js).
    match rt.envs[0].vars.get(n) {
      Some(VFunc(orig)) =>
        if orig >= 0 && orig < rt.funcs.length() {
          for k, v in rt.funcs[orig].props {
            rt.funcs[cid].props[k] = v
          }
          for k, g in rt.funcs[orig].getters {
            rt.funcs[cid].getters[k] = g
          }
          for k, s in rt.funcs[orig].setters {
            rt.funcs[cid].setters[k] = s
          }
          let mut ki = 0
          while ki < rt.funcs[orig].keys.length() {
            rt.funcs[cid].keys.push(rt.funcs[orig].keys[ki])
            ki = ki + 1
          }
          // 9.3.3 / 20.4.2: static METHODS of intrinsic constructors are
          // per-realm function objects even though the state they consult
          // (e.g. the GlobalSymbolRegistry) is shared. Copying the main
          // realm's VNative token made Symbol.for === other.Symbol.for
          // (Symbol/for/cross-realm.js, Symbol/keyFor/cross-realm.js).
          let skeys : Array[String] = []
          let snames : Array[String] = []
          for k, v in rt.funcs[orig].props {
            match v {
              VNative(nm) => {
                skeys.push(k)
                snames.push(nm)
              }
              _ => ()
            }
          }
          let mut sj = 0
          while sj < skeys.length() {
            let sf = realm_stamped_func(rt, snames[sj], snames[sj], te, -1)
            let sfid = func_id_of(sf)
            match intrinsic_attrs_of(snames[sj]) {
              Some(row) => {
                match row.0 {
                  Some(l) => set_func_prop(rt, sfid, "length", VNum(l))
                  _ => ()
                }
                match row.1 {
                  Some(nm2) => set_func_prop(rt, sfid, "name", VStr(nm2))
                  _ => ()
                }
              }
              _ => ()
            }
            rt.funcs[cid].props[skeys[sj]] = sf
            sj = sj + 1
          }
        }
      _ => ()
    }
    // 9.4.2.3 ArraySpeciesCreate step 6.c.i: only a DIFFERENT realm's
    // %Array% constructor is replaced by undefined; any other realm
    // constructor (e.g. %Object%) still goes through Get(C, @@species)
    // (create-proto-from-ctor-realm-non-array.js).
    if n == "Array" {
      rt.funcs[cid].props[char_of(0) + "is_realm_array"] = VBool(true)
    }
    match clones.get(n) {
      Some(pid) => {
        set_func_prop(rt, cid, "prototype", VObj(pid))
        ch20_set_flags(rt, c, "prototype", false, false, false)
        set_prop(rt, pid, "constructor", c)
        ch20_set_flags(rt, VObj(pid), "constructor", true, false, true)
      }
      None => ()
    }
    set_prop(rt, gid, n, c)
    i = i + 1
  }
  // Realm-specific `eval` so functions created through it inherit the
  // realm's TypeError constructor (private-brand cross-realm cases).
  // 9.3 / 25.5: %JSON% is a per-realm namespace. The shim copies main
  // realm globals onto the new global unless it already owns the name, so
  // installing a stamped clone here keeps `g.JSON.rawJSON(...)` errors in
  // that realm (JSON/parse-with-source.js). realm_clone_proto turns every
  // VNative method into a realm-stamped VFunc.
  match rt.envs[0].vars.get("JSON") {
    Some(VObj(jid)) => {
      let jc = realm_clone_proto(rt, jid, te)
      if jc >= 0 {
        set_prop(rt, gid, "JSON", VObj(jc))
      }
    }
    _ => ()
  }
  let ev = realm_stamped_func(rt, "eval", "eval", te, -1)
  set_prop(rt, gid, "eval", ev)
  set_prop(rt, gid, "globalThis", VObj(gid))
  // 9.3 / 19.2: EVERY global intrinsic exists in each realm, not only the
  // constructor set installed above. The fixture
  // globalthis-available-properties.js filters `name in globalThis` in the
  // CALLER realm and then asks hasOwnProperty on the inner global, so a
  // missing isFinite / parseInt / Math / Reflect / Atomics / BigInt / Date /
  // Proxy / TypedArray / Weak* name is a hard failure. Stamp callables into
  // this realm and clone namespace objects (their VNative methods become
  // realm-stamped VFuncs inside realm_clone_proto); already-installed names
  // keep their cloned constructor identity.
  for k, v in rt.envs[0].vars {
    if k.length() > 0 && k[0].to_int() != 0 &&
      rt.objs[gid].props.contains(k) == false {
      let cv = match v {
        VNative(n) => realm_stamped_func(rt, n, n, te, -1)
        VObj(x) => VObj(realm_clone_proto(rt, x, te))
        VFunc(orig) => {
          // 9.3.3 / 19.2: per-realm constructors keep their STATIC
          // members. Proxy.revocable, BigInt.asUintN, Date.now etc. are
          // VNative values on the main realm's function object; a bare
          // stamped VFunc left them undefined inside the ShadowRealm
          // (throws-typeerror-on-revoked-proxy.js). Copy the property set
          // and stamp the native methods, mirroring ctor_names above.
          let c = realm_stamped_func(rt, k, k, te, -1)
          let cid = func_id_of(c)
          if orig >= 0 && orig < rt.funcs.length() {
            for kk, vv in rt.funcs[orig].props {
              match vv {
                VNative(nm) => {
                  let sf = realm_stamped_func(rt, nm, nm, te, -1)
                  rt.funcs[cid].props[kk] = sf
                }
                _ => rt.funcs[cid].props[kk] = vv
              }
            }
            for kk, g in rt.funcs[orig].getters {
              rt.funcs[cid].getters[kk] = g
            }
            for kk, st in rt.funcs[orig].setters {
              rt.funcs[cid].setters[kk] = st
            }
            let mut ki2 = 0
            while ki2 < rt.funcs[orig].keys.length() {
              rt.funcs[cid].keys.push(rt.funcs[orig].keys[ki2])
              ki2 = ki2 + 1
            }
          }
          c
        }
        _ => v
      }
      set_prop(rt, gid, k, cv)
    }
  }
  // ECMA-402 / 9.3: %Intl%.[[FallbackSymbol]] is per-Realm. Hidden key
  // (NUL prefix) keeps it out of own_keys / getOwnPropertyNames.
  rt.objs[gid].props[char_of(0) + "intl_fallback_symbol"] = VSymbol(
    "IntlLegacyConstructedSymbol" + char_of(0) + "s" + char_of(0) +
      gid.to_string(),
  )
  // 19.1 Value Properties of the Global Object are intrinsics of EVERY
  // realm. They are the ONLY non-configurable globals allowed by
  // globalthis-config-only-properties.js, so install them with the same
  // immutable attribute record set_global uses.
  set_prop(rt, gid, "undefined", VUndefined)
  set_prop(rt, gid, "NaN", VNum(nan()))
  set_prop(rt, gid, "Infinity", VNum(inf()))
  ch20_set_flags(rt, VObj(gid), "undefined", false, false, false)
  ch20_set_flags(rt, VObj(gid), "NaN", false, false, false)
  ch20_set_flags(rt, VObj(gid), "Infinity", false, false, false)
  // 9.1.1.4: the Global Environment Record has BOTH an ObjectRecord and a
  // DeclarativeRecord. Identifier resolution reads the declarative part,
  // so mirror every public intrinsic property of gid into realm_env.vars.
  // Otherwise `NaN`, `Object`, `Symbol`, ... are unresolvable when source
  // text is evaluated in this realm (WrappedFunction/name.js).
  for k, v in rt.objs[gid].props {
    if k.length() > 0 && k[0].to_int() != 0 {
      rt.envs[realm_env].vars[k] = v
      if k == "undefined" || k == "NaN" || k == "Infinity" {
        ()
      } else {
        ch20_set_flags(rt, VObj(gid), k, true, false, true)
        rt.envs[realm_env].deletable[k] = true
      }
    }
  }
  // The global object of a fresh realm has ONLY configurable intrinsic
  // properties (globalthis-config-only-properties.js), apart from the three
  // 19.1 value properties installed above.
  VObj(gid)
}
