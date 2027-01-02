/// ECMA-262 17th edition (ES2026) clause 20: Fundamental Objects.
///
/// Covers 20.1 Object (constructor, prototype methods, all static methods),
/// 20.2 Function (constructor from source text, prototype apply/bind/call/
/// toString), 20.3 Boolean, 20.4 Symbol (registry, well-known symbols,
/// prototype) and 20.5 the Error family including URIError and AggregateError.
///
/// Clause-wide limitations (documented, not silently wrong):
/// * The arena stores no property attribute bits, so 6.2.6 Property Descriptor
///   records are approximated, not modelled. writable/enumerable/configurable
///   are tracked by a hidden per-key flag record written
///   straight into the object's props map (see ch20_desc_key) which `own_keys`
///   never lists. Object.defineProperty / defineProperties / freeze / seal
///   maintain the record so getOwnPropertyDescriptor(s) and isFrozen/isSealed
///   report consistent values, but [[Set]]-level enforcement is out of reach:
///   assignment still writes non-writable data properties and `delete` still
///   removes non-configurable ones (set_prop/delete_prop live in value.mbt and
///   only enforce [[Extensible]]).
/// * Accessor descriptors are registered with `define_accessor` (6.2.6) and
///   dispatched by the evaluator's `[[Get]]`/`[[Set]]` paths (10.1.8/10.1.9),
///   so getters/setters really run; property-attribute bits remain approximate.
/// * Value.VSymbol stores `description NUL uniqueTag` for user-created
///   symbols, so every Symbol(desc) call yields a distinct symbol while
///   Symbol.for / well-known symbols stay singletons. symbol_description()
///   in value.mbt recovers the spec-shaped description.
/// * Symbol.prototype.description is registered as a zero-argument method
///   (`sym.description()`) rather than a value getter.
/// * Object.prototype.toString reads @@toStringTag as a plain value property.

// ---------------------------------------------------------------------------
// Hidden property-attribute records (6.2.6 approximation).

///|
/// Key prefix of hidden per-object state. Values below this prefix are written
/// straight into `props` without being pushed onto `keys`, so `own_keys` (and
/// therefore keys/values/entries/JSON/for-in) never exposes them.
fn ch20_hidden(key : String) -> String {
  char_of(0) + key
}

///|
fn ch20_hidden_set(rt : RT, id : Int32, key : String, v : Value) -> Unit {
  if id < 0 || id >= rt.objs.length() {
    return
  }
  rt.objs[id].props[key] = v
}

///|
fn ch20_hidden_get(rt : RT, id : Int32, key : String) -> Value {
  if id < 0 || id >= rt.objs.length() {
    return VUndefined
  }
  let o = rt.objs[id]
  if o.props.contains(key) {
    o.props[key]
  } else {
    VUndefined
  }
}

///|
fn ch20_desc_key(key : String) -> String {
  ch20_hidden("desc:" + key)
}

///|
/// Hidden attribute records live in the owner's own `props` map, under a
/// NUL-prefixed key that is never pushed onto `keys`. Both Obj and Func have
/// such a map, so a built-in function (VFunc with a `native` dispatch token)
/// carries its attributes exactly like an ordinary object — no new state on
/// RT and no change to the Value representation.
fn ch20_attr_get(rt : RT, v : Value, key : String) -> Value {
  match v {
    VObj(id) => ch20_hidden_get(rt, id, key)
    VFunc(fid) => {
      if fid < 0 || fid >= rt.funcs.length() {
        return VUndefined
      }
      let f = rt.funcs[fid]
      if f.props.contains(key) {
        f.props[key]
      } else {
        VUndefined
      }
    }
    _ => VUndefined
  }
}

///|
fn ch20_attr_set(rt : RT, v : Value, key : String, val : Value) -> Unit {
  match v {
    VObj(id) => ch20_hidden_set(rt, id, key, val)
    VFunc(fid) =>
      if fid >= 0 && fid < rt.funcs.length() {
        rt.funcs[fid].props[key] = val
      }
    _ => ()
  }
}

///|
/// An accessor descriptor whose [[Get]] and [[Set]] are BOTH undefined
/// leaves no entry in the object's getter/setter maps, so the descriptor
/// kind must be recorded separately (6.2.6 / 10.1.6.3).
fn ch20_is_accessor_mark(rt : RT, v : Value, key : String) -> Bool {
  match ch20_attr_get(rt, v, ch20_hidden("acc:" + key)) {
    VBool(true) => true
    _ => false
  }
}

///|
/// Attribute record for an own key: three flag characters
/// (writable, enumerable, configurable), each "1" or "0".
fn ch20_flags_of(rt : RT, v : Value, key : String) -> String {
  match v {
    VObj(id) =>
      match ch20_hidden_get(rt, id, ch20_desc_key(key)) {
        VStr(s) => s
        _ =>
          // 10.4.6.3 [[GetOwnProperty]]: an exported name's descriptor is
          // { writable: true, enumerable: true, configurable: false };
          // @@toStringTag is { writable: false, enumerable: false,
          // configurable: false }. No explicit attribute record is ever
          // installed on a namespace ([[DefineOwnProperty]] rejects every
          // change), so derive both from the exotic object itself.
          if id >= 0 && id < rt.objs.length() &&
            rt.objs[id].ns_module.length() > 0 {
            if key == "Symbol(Symbol.toStringTag)" {
              "000"
            } else {
              "110"
            }
          } else
          // Exotic defaults: 10.4.2 ArraySetLength leaves "length" writable,
          // non-enumerable and non-configurable.
          if is_indexed_kind(rt.objs[id].kind) && key == "length" {
            // 10.4.4 CreateUnmappedArgumentsObject / CreateMappedArguments-
            // Object define "length" with [[Configurable]]: true. The
            // arguments exotic keeps the Array arena kind for dense elems,
            // so its descriptor must NOT inherit ArraySetLength's non-
            // configurable default (arguments-object/10.6-6-2.js, 10.6-7-1.js).
            if rt.objs[id].props.contains(char_of(0) + "arguments") {
              "101"
            } else {
              "100"
            }
          } else {
            "111"
          }
      }
    VFunc(fid) =>
      // An explicitly installed attribute record always wins (defineProperty).
      match ch20_attr_get(rt, v, ch20_desc_key(key)) {
        VStr(s) => s
        _ => {
          // 9.3.3 CreateBuiltinFunction: a built-in function's own length/name
          // are non-writable, non-enumerable, configurable. A user function's
          // ordinary properties keep the default "111".
          let is_builtin = fid >= 0 &&
            fid < rt.funcs.length() &&
            rt.funcs[fid].native.length() > 0
          if is_builtin {
            // 10.2.4 %ThrowTypeError%: unlike ordinary built-in
            // functions, its length and name are non-configurable
            // (ThrowTypeError/length.js).
            if rt.funcs[fid].native == "%ThrowTypeError%" &&
              is_native_own_key(key) {
              return "000"
            }
            // 9.3.3 CreateBuiltinFunction: `length` / `name` are
            // W=false E=false C=true. Every other intrinsic property
            // installed on a built-in function object (Number.parseInt,
            // Object.getPrototypeOf, Promise.resolve, ...) is
            // W=true E=false C=true. An explicitly installed attribute
            // record (defineProperty / set_const) always wins above.
            if is_native_own_key(key) {
              "001"
            } else {
              "101"
            }
            // 10.2.4 / 20.2.4.2: EVERY function (user or built-in) owns
            // `length` and `name` as W=false E=false C=true. The old "111"
            // default made `f.name = x` succeed in sloppy code and failed
            // every verifyProperty(fn, "name", ...) descriptor assertion.
          } else if is_native_own_key(key) {
            "001"
          } else {
            "111"
          }
        }
      }
    VNative(_) =>
      // VNative is a dispatch token with no per-instance storage; its two own
      // properties are derived. See builtin_attrs.mbt.
      if is_native_own_key(key) {
        "001"
      } else {
        "111"
      }
    VStr(_) =>
      // 10.4.3 String exotic objects: index properties are writable-false,
      // enumerable and non-configurable; "length" is non-writable/-enumerable.
      if key == "length" {
        "000"
      } else if is_index_key(key) >= 0 {
        "010"
      } else {
        "111"
      }
    _ => "111"
  }
}

///|
fn ch20_flag_at(f : String, i : Int32) -> Bool {
  i < f.length() && f[i].to_int() == 49
}

///|
fn ch20_set_flags(
  rt : RT,
  v : Value,
  key : String,
  w : Bool,
  e : Bool,
  c : Bool,
) -> Unit {
  let ws = if w { "1" } else { "0" }
  let es = if e { "1" } else { "0" }
  let cs = if c { "1" } else { "0" }
  ch20_attr_set(rt, v, ch20_desc_key(key), VStr(ws + es + cs))
}

///|
/// Enumerable flag of an own key (used by keys/values/entries/assign).
fn ch20_is_enumerable(rt : RT, v : Value, key : String) -> Bool {
  ch20_flag_at(ch20_flags_of(rt, v, key), 1)
}

// ---------------------------------------------------------------------------
// Own key collection.

///|
/// Symbol keys are stored under their to_property_key form "Symbol(desc)".
fn ch20_is_symbol_key(k : String) -> Bool {
  k.length() >= 8 &&
  slice_str(k, 0, 7) == "Symbol(" &&
  k[k.length() - 1].to_int() == 41
}

///|
fn ch20_symbol_of_key(k : String) -> Value {
  VSymbol(slice_str(k, 7, k.length() - 1))
}

///|
/// 7.3.22 OwnPropertyKeys widened to receivers the shared helper does not
/// cover (function objects), with hidden state filtered out.
fn ch20_own_keys(rt : RT, v : Value) -> Array[String] {
  let out : Array[String] = []
  match v {
    VFunc(fid) => {
      // 10.1.11.1 OrdinaryOwnPropertyKeys: array-index keys in ascending
      // numeric order, then other string keys in creation order, then
      // symbol keys in creation order. `rt.funcs[fid].keys` is creation
      // order only; a static computed [1]/[2] on a class constructor used
      // to appear between 'a' and 'c' (method-number-order.js).
      let int_keys : Array[String] = []
      let str_keys : Array[String] = []
      let sym_keys : Array[String] = []
      let ks = rt.funcs[fid].keys
      let mut i = 0
      while i < ks.length() {
        let k = ks[i]
        if slice_str(k, 0, 1) != char_of(0) && rt.funcs[fid].props.contains(k) {
          if ch20_is_symbol_key(k) {
            sym_keys.push(k)
          } else if ch20_array_index_d(rt, k) >= 0.0 {
            int_keys.push(k)
          } else {
            str_keys.push(k)
          }
        }
        i = i + 1
      }
      let mut a = 1
      while a < int_keys.length() {
        let key = int_keys[a]
        let n = ch20_array_index_d(rt, key)
        let mut b = a - 1
        while b >= 0 && ch20_array_index_d(rt, int_keys[b]) > n {
          int_keys[b + 1] = int_keys[b]
          b = b - 1
        }
        int_keys[b + 1] = key
        a = a + 1
      }
      let mut m = 0
      while m < int_keys.length() {
        out.push(int_keys[m])
        m = m + 1
      }
      let mut s = 0
      while s < str_keys.length() {
        out.push(str_keys[s])
        s = s + 1
      }
      let mut y = 0
      while y < sym_keys.length() {
        out.push(sym_keys[y])
        y = y + 1
      }
    }
    _ => {
      let ks = spec_own_property_keys(rt, v)
      let mut i = 0
      while i < ks.length() {
        if slice_str(ks[i], 0, 1) != char_of(0) {
          out.push(ks[i])
        }
        i = i + 1
      }
    }
  }
  out
}

///|
/// Enumerable own string keys — the key list of keys/values/entries and of
/// Object.defineProperties.
fn ch20_enum_keys(rt : RT, v : Value) -> Array[String] {
  let out : Array[String] = []
  let ks = ch20_own_keys(rt, v)
  let mut i = 0
  while i < ks.length() {
    let k = ks[i]
    if ch20_is_symbol_key(k) == false && ch20_is_enumerable(rt, v, k) {
      out.push(k)
    }
    i = i + 1
  }
  out
}

// ---------------------------------------------------------------------------
// Property descriptors (20.1.2.8 shape: {value, writable, enumerable,
// configurable}).

///|
fn ch20_make_desc(
  rt : RT,
  value : Value,
  w : Bool,
  e : Bool,
  c : Bool,
) -> Value {
  let id = new_obj(rt, "Object", proto_of(rt, "Object"))
  set_prop(rt, id, "value", value)
  set_prop(rt, id, "writable", VBool(w))
  set_prop(rt, id, "enumerable", VBool(e))
  set_prop(rt, id, "configurable", VBool(c))
  VObj(id)
}

///|
/// 6.2.6.4 FromPropertyDescriptor for an accessor descriptor.
fn ch20_make_accessor_desc(
  rt : RT,
  get : Value,
  set : Value,
  e : Bool,
  c : Bool,
) -> Value {
  let id = new_obj(rt, "Object", proto_of(rt, "Object"))
  set_prop(rt, id, "get", get)
  set_prop(rt, id, "set", set)
  set_prop(rt, id, "enumerable", VBool(e))
  set_prop(rt, id, "configurable", VBool(c))
  VObj(id)
}

///|
/// 20.1.2.8 Object.getOwnPropertyDescriptor. Accessor descriptors are
/// projected from the object's getter/setter tables, not from the plain value
/// slot (which is VUndefined for an accessor).
fn ch20_own_desc(rt : RT, target : Value, key : String) -> Value {
  // 10.4.5.1 [[GetOwnProperty]] for a canonical TypedArray index.
  let (ta_handled, ta_desc) = ta_exotic_own_desc(rt, obj_id_of(target), key)
  if ta_handled {
    return ta_desc
  }
  if spec_has_own_prop(rt, target, key) == false {
    return VUndefined
  }
  if ch20_is_accessor_mark(rt, target, key) {
    let fl = ch20_flags_of(rt, target, key)
    return ch20_make_accessor_desc(
      rt,
      VUndefined,
      VUndefined,
      ch20_flag_at(fl, 1),
      ch20_flag_at(fl, 2),
    )
  }
  // 9.3.3 / 15.7: accessor descriptors on a FUNCTION object (get
  // @@species on %TypedArray% / ArrayBuffer) live in the Func record,
  // not in rt.objs. `get_prop_accessor` already routes reads through
  // them; Object.getOwnPropertyDescriptor must describe the same slot.
  match target {
    VFunc(fid) if fid >= 0 && fid < rt.funcs.length() => {
      let f = rt.funcs[fid]
      if f.getters.contains(key) || f.setters.contains(key) {
        let g = if f.getters.contains(key) {
          VFunc(f.getters[key])
        } else {
          VUndefined
        }
        let s = if f.setters.contains(key) {
          VFunc(f.setters[key])
        } else {
          VUndefined
        }
        let fl = ch20_flags_of(rt, target, key)
        return ch20_make_accessor_desc(
          rt,
          g,
          s,
          ch20_flag_at(fl, 1),
          ch20_flag_at(fl, 2),
        )
      }
    }
    _ => ()
  }
  let oid = obj_id_of(target)
  if oid >= 0 && oid < rt.objs.length() {
    let o = rt.objs[oid]
    if o.getters.contains(key) || o.setters.contains(key) {
      let g = if o.getters.contains(key) {
        VFunc(o.getters[key])
      } else {
        VUndefined
      }
      let s = if o.setters.contains(key) {
        VFunc(o.setters[key])
      } else {
        VUndefined
      }
      let f = ch20_flags_of(rt, target, key)
      return ch20_make_accessor_desc(
        rt,
        g,
        s,
        ch20_flag_at(f, 1),
        ch20_flag_at(f, 2),
      )
    }
  }
  let f = ch20_flags_of(rt, target, key)
  ch20_make_desc(
    rt,
    get_value_prop(rt, target, key),
    ch20_flag_at(f, 0),
    ch20_flag_at(f, 1),
    ch20_flag_at(f, 2),
  )
}

///|
/// 10.5.5.1 / 20.1.2.x: [[GetOwnProperty]] routed through the Proxy
/// getOwnPropertyDescriptor trap. Non-proxy receivers keep the ordinary
/// (non-abrupt) descriptor projection.
fn ch20_get_own_desc_trap(
  rt : RT,
  target : Value,
  key : String,
) -> Result[Value, Flow] {
  // 10.4.6.3 [[GetOwnProperty]]: for an exported name the descriptor's
  // [[Value]] is obtained by `? O.[[Get]](P, O)`, which resolves the live
  // binding. An uninitialized cyclic binding therefore throws
  // ReferenceError from Object.keys / getOwnPropertyDescriptor /
  // OrdinarySet's receiver.[[GetOwnProperty]] BEFORE any descriptor is
  // produced (the namespace/internals *-uninit.js family).
  match ch20_ns_desc_check(rt, target, key) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  let id = obj_id_of(target)
  if id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "Proxy" {
    return proxy_desc_of(rt, id, key)
  }
  Ok(ch20_own_desc(rt, target, key))
}

///|
/// 10.4.6.3: the namespace [[GetOwnProperty]] read, with its Result channel.
fn ch20_ns_desc_check(rt : RT, target : Value, key : String) -> Result[Unit, Flow] {
  let id = obj_id_of(target)
  if id >= 0 && id < rt.objs.length() && rt.objs[id].ns_module.length() > 0 {
    let mid = rt.objs[id].ns_module[0]
    if key != "Symbol(Symbol.toStringTag)" && module_ns_has(rt, mid, key) {
      let _ = match module_ns_get(rt, mid, key) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    }
  }
  Ok(())
}

///|
/// 20.1.2.1 step 5.b.ii: `from.[[OwnPropertyKeys]]()` must go through the
/// Proxy ownKeys trap. proxy_reflect_trap's mode=2 already implements
/// CreateListFromArrayLike + the duplicate-entry check, and propagates an
/// abrupt trap result as an Err. Ok(None) means no trap anywhere on the
/// chain: fall back to the ordinary keys of the innermost leaf.
fn ch20_assign_own_keys(rt : RT, src : Value) -> Result[Array[String], Flow] {
  let id = obj_id_of(src)
  if id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "Proxy" {
    match proxy_reflect_trap(rt, id, "ownKeys", src, "", [src]) {
      Ok(Some(v)) => {
        let out : Array[String] = []
        let xs = array_elems(rt, v)
        let mut i = 0
        while i < xs.length() {
          out.push(to_property_key(xs[i], rt))
          i = i + 1
        }
        return Ok(out)
      }
      Ok(None) => return Ok(ch20_own_keys(rt, proxy_chain_leaf(rt, id)))
      Err(e) => return Err(e)
    }
  }
  Ok(ch20_own_keys(rt, src))
}

///|
fn ch20_store(rt : RT, target : Value, key : String, v : Value) -> Unit {
  match target {
    VObj(id) =>
      // 10.4.5.3: only canonical integer indices are exotic; "length"
      // uses OrdinaryDefineOwnProperty. set_prop rejects TA "length"
      // writes to model the ASSIGNMENT path (getter-only on the
      // prototype), but defineProperty must be able to install an own
      // data property that shadows it (concat fake-length cases).
      if id >= 0 &&
        id < rt.objs.length() &&
        key == "length" &&
        is_ta_kind(rt.objs[id].kind) {
        rt.objs[id].props[key] = v
      } else {
        set_prop(rt, id, key, v)
      }
    VFunc(fid) => set_func_prop(rt, fid, key, v)
    _ => ()
  }
}

///|
/// 20.1.2.4 Object.defineProperty. Data descriptors and attribute flags use
/// the approximation described in the file header; accessor descriptors are
/// registered as real accessor properties below.

///|
/// 10.4.2.2 ArraySetLength ( A, Desc ). Returns the Boolean result of
/// [[DefineOwnProperty]]; DefinePropertyOrThrow maps false to TypeError
/// only at the Object.defineProperty boundary.
fn ch20_array_set_length(
  rt : RT,
  target : Value,
  d : Desc,
) -> Result[Bool, Flow] {
  let oid = obj_id_of(target)
  let cur = ch20_flags_of(rt, target, "length")
  let cur_w = ch20_flag_at(cur, 0)
  let cur_len = to_number(get_value_prop(rt, target, "length"), rt)
  // step 1: no [[Value]] -> OrdinaryDefineOwnProperty on a
  // non-configurable, non-enumerable data descriptor.
  if d.has_value == false {
    if is_accessor_descriptor(d) ||
      (d.has_enumerable && d.enumerable) ||
      (d.has_configurable && d.configurable) ||
      (d.has_writable && d.writable && cur_w == false) {
      return Ok(false)
    }
    let nw = if d.has_writable { d.writable } else { cur_w }
    ch20_set_flags(rt, target, "length", nw, false, false)
    return Ok(true)
  }
  // steps 3-5: TWO observable ToPrimitive(number) conversions, then
  // SameValueZero(ToUint32(v), ToNumber(v)) -> RangeError.
  let n1 = match to_number_checked(d.value, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let new_len = binop_uint32(n1)
  let n2 = match to_number_checked(d.value, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if new_len != n2 {
    return Err(FThrow(error_obj(rt, "RangeError", "Invalid array length")))
  }
  // 10.4.2.2 step 10: `currentDesc` is re-read AFTER the two observable
  // ToPrimitive(number) conversions. The second valueOf can make "length"
  // non-writable (define-own-prop-length-coercion-order.js), and the
  // descriptor invariants below must see that NEW state — using the
  // cached cur_w silently restored writable:true and no TypeError was
  // thrown.
  let cur_w2 = ch20_flag_at(ch20_flags_of(rt, target, "length"), 0)
  let cur_len2 = to_number(get_value_prop(rt, target, "length"), rt)
  // steps 11/15: OrdinaryDefineOwnProperty's descriptor invariants.
  if is_accessor_descriptor(d) ||
    (d.has_writable && d.writable && cur_w2 == false) ||
    (d.has_enumerable && d.enumerable) ||
    (d.has_configurable && d.configurable) {
    return Ok(false)
  }
  let new_w = if d.has_writable { d.writable } else { cur_w2 }
  if new_len >= cur_len2 {
    // 10.4.2.2 step 15 -> OrdinaryDefineOwnProperty -> 10.1.6.3
    // step 2.e: a non-writable data property can only be
    // redefined with a SameValue value. Growing length past 0 on a
    // non-writable "length" must therefore return false, which
    // DefinePropertyOrThrow turns into TypeError (15.2.3.6-4-162.js).
    if cur_w2 == false && new_len != cur_len2 {
      return Ok(false)
    }
    set_prop(rt, oid, "length", VNum(new_len))
    ch20_set_flags(rt, target, "length", new_w, false, false)
    return Ok(true)
  }
  // step 12: shrinking a non-writable length returns false.
  if cur_w2 == false {
    return Ok(false)
  }
  // step 17: delete elements from the end. A non-configurable element
  // stops the loop, sets length to index+1 and returns false.
  let mut k = cur_len2 - 1.0
  while k >= new_len && k >= 0.0 {
    let ks = k.to_int().to_string()
    if spec_has_own_prop(rt, target, ks) &&
      ch20_flag_at(ch20_flags_of(rt, target, ks), 2) == false {
      set_prop(rt, oid, "length", VNum(k + 1.0))
      ch20_set_flags(rt, target, "length", new_w, false, false)
      return Ok(false)
    }
    k = k - 1.0
  }
  set_prop(rt, oid, "length", VNum(new_len))
  ch20_set_flags(rt, target, "length", new_w, false, false)
  Ok(true)
}

///|
/// 10.4.2.1 [[DefineOwnProperty]] on an Array at a boundary that must see
/// a Boolean instead of a TypeError. Ok(None) -> ordinary path.
fn ch20_array_define_entry(
  rt : RT,
  target : Value,
  key : String,
  desc : Value,
) -> Result[Value?, Flow] {
  let oid = obj_id_of(target)
  if oid < 0 || oid >= rt.objs.length() || rt.objs[oid].kind != "Array" {
    return Ok(None)
  }
  if key == "length" {
    let d = match to_property_descriptor(rt, desc) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let b = match ch20_array_set_length(rt, target, d) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(Some(VBool(b)))
  }
  if is_index_key(key) >= 0 {
    // 10.4.2.1 step 2.e / 2.g. The descriptor is NOT read here so
    // the ordinary path below still performs ToPropertyDescriptor once.
    let cur_len = to_number(get_value_prop(rt, target, "length"), rt)
    if is_index_key(key).to_double() >= cur_len &&
      ch20_flag_at(ch20_flags_of(rt, target, "length"), 0) == false {
      return Ok(Some(VBool(false)))
    }
    if spec_has_own_prop(rt, target, key) == false &&
      spec_is_extensible(rt, target) == false {
      return Ok(Some(VBool(false)))
    }
  }
  Ok(None)
}

///|
/// 28.1.5 Reflect.defineProperty on an Integer-Indexed exotic object:
/// [[DefineOwnProperty]] returns a Boolean, so invariant failures must
/// come back as `false` instead of the TypeError that
/// Object.defineProperty (DefinePropertyOrThrow) throws. Desc is read
/// exactly once here and the ordinary ch20_define_prop is skipped for
/// canonical indices, so attribute getters are not observed twice.
fn ch20_ta_define_entry(
  rt : RT,
  target : Value,
  key : String,
  desc : Value,
) -> Result[Value?, Flow] {
  let oid = obj_id_of(target)
  if oid < 0 || oid >= rt.objs.length() || ta_is_instance(rt, oid) == false {
    return Ok(None)
  }
  let (canon, _) = ta_canonical_index(key)
  if canon == false {
    // 10.4.5.3 step 4 -> OrdinaryDefineOwnProperty. 10.1.6.3 step 2
    // returns false for a NON-EXTENSIBLE object with no own property;
    // Reflect.defineProperty must surface that Boolean (28.1.5), not
    // the TypeError used by Object.defineProperty's
    // DefinePropertyOrThrow. ToPropertyDescriptor still runs ONCE
    // here so attribute getters stay observable before
    // [[DefineOwnProperty]]; the None path lets the ordinary
    // algorithm do its own single conversion.
    if spec_has_own_prop(rt, target, key) == false &&
      spec_is_extensible(rt, target) == false {
      let _ = match to_property_descriptor(rt, desc) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      return Ok(Some(VBool(false)))
    }
    return Ok(None)
  }
  let d = match to_property_descriptor(rt, desc) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  match ta_exotic_define(rt, oid, key, d) {
    Ok(Some(b)) => Ok(Some(VBool(b)))
    Ok(None) => Ok(None)
    Err(e) => Err(e)
  }
}

///|
/// 10.1.6.3 ValidateAndApplyPropertyDescriptor (invariant subset).
/// 28.1.4 step 6 returns the Boolean from target.[[DefineOwnProperty]];
/// Object.defineProperty instead uses DefinePropertyOrThrow, which turns
/// a false result into a TypeError. Only the Reflect boundary opts in.
fn ch20_define_reject(
  rt : RT,
  reflect_mode : Bool,
  msg : String,
) -> Result[Bool, Flow] {
  if reflect_mode {
    Ok(false)
  } else {
    Err(FThrow(error_obj(rt, "TypeError", msg)))
  }
}

///|
fn ch20_define_prop(
  rt : RT,
  target : Value,
  key : String,
  desc : Value,
  reflect_mode : Bool,
) -> Result[Bool, Flow] {
  match target {
    VObj(_) | VFunc(_) | VNative(_) => ()
    _ =>
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Object.defineProperty called on non-object",
          ),
        ),
      )
  }
  // 6.2.6.5 ToPropertyDescriptor: one conversion + validation for the whole
  // engine. The data/accessor split below is then purely application logic.
  let d = match to_property_descriptor(rt, desc) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  // 10.4.6.7 [[DefineOwnProperty]]: a namespace has no writable/own
  // property storage. Only a descriptor that requests NO change (or exactly
  // the current attributes/value) succeeds; everything else is false
  // (Reflect) / TypeError (Object.defineProperty).
  let doid = obj_id_of(target)
  if doid >= 0 && doid < rt.objs.length() &&
    rt.objs[doid].ns_module.length() > 0 {
    if module_ns_has(rt, rt.objs[doid].ns_module[0], key) == false {
      return ch20_define_reject(
        rt, reflect_mode, "Cannot define property on module namespace",
      )
    }
    let is_tag = key == "Symbol(Symbol.toStringTag)"
    let cur_val = if is_tag {
      VStr("Module")
    } else {
      module_ns_value(rt, rt.objs[doid].ns_module[0], key)
    }
    let cur_w = is_tag == false
    let cur_e = is_tag == false
    if (d.has_configurable && d.configurable) ||
      (d.has_enumerable && d.enumerable != cur_e) ||
      (d.has_writable && d.writable != cur_w) ||
      d.has_get || d.has_set ||
      (d.has_value && strict_eq(d.value, cur_val) == false) {
      return ch20_define_reject(
        rt, reflect_mode, "Cannot redefine module namespace property",
      )
    }
    return Ok(true)
  }
  // 10.4.5.3 [[DefineOwnProperty]] is decided by IsValidIntegerIndex and
  // the descriptor invariants, NOT by ordinary ValidateAndApply.
  match ta_exotic_define(rt, obj_id_of(target), key, d) {
    Ok(Some(b)) => {
      if b {
        return Ok(true)
      }
      // 10.4.5.3 invariant failure. Object.defineProperty is
      // DefinePropertyOrThrow, so `false` becomes a TypeError here;
      // the Reflect boundary uses ch20_ta_define_entry to return the
      // Boolean directly (28.1.5).
      return ch20_define_reject(
        rt, reflect_mode, "Cannot define a TypedArray index property",
      )
    }
    Ok(None) => ()
    Err(e) => return Err(e)
  }
  // 10.4.2.1 Array [[DefineOwnProperty]] (P = "length"):
  // the length property is a non-enumerable, non-configurable data property
  // and its value goes through ArraySetLength, not ordinary ValidateAndApply.
  let oid = obj_id_of(target)
  let is_array = oid >= 0 &&
    oid < rt.objs.length() &&
    rt.objs[oid].kind == "Array"
  // 10.4.2.1 ArrayDefineOwnProperty step 3-4: when P is an array index
  // at or beyond the current length, a non-writable "length" rejects the
  // definition (15.2.3.6-4-188.js / -189.js). Object.defineProperty turns
  // that `false` into a TypeError; Reflect.defineProperty returns false.
  if is_array && key != "length" && is_index_key(key) >= 0 {
    let cur_len = to_number(get_value_prop(rt, target, "length"), rt)
    if is_index_key(key).to_double() >= cur_len &&
      ch20_flag_at(ch20_flags_of(rt, target, "length"), 0) == false {
      return ch20_define_reject(
        rt, reflect_mode, "Cannot define array index past non-writable length",
      )
    }
  }
  if is_array && key == "length" {
    // 10.4.2.1 step 2: the result is the Boolean from ArraySetLength.
    // DefinePropertyOrThrow turns false into a TypeError; the Reflect
    // boundary uses ch20_array_define_entry to return false directly.
    let ok = match ch20_array_set_length(rt, target, d) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if ok {
      return Ok(true)
    }
    return ch20_define_reject(rt, reflect_mode, "Cannot define array length")
  }
  // 10.1.6.3 ValidateAndApplyPropertyDescriptor (invariant subset).
  if spec_has_own_prop(rt, target, key) {
    let cur = ch20_flags_of(rt, target, key)
    let mut is_acc = false
    let mut cur_get : Value = VUndefined
    let mut cur_set : Value = VUndefined
    let oid = obj_id_of(target)
    if oid >= 0 && oid < rt.objs.length() {
      let o = rt.objs[oid]
      is_acc = ch20_is_accessor_mark(rt, target, key) ||
        o.getters.contains(key) ||
        o.setters.contains(key)
      if o.getters.contains(key) {
        cur_get = VFunc(o.getters[key])
      }
      if o.setters.contains(key) {
        cur_set = VFunc(o.setters[key])
      }
    } else {
      // 10.1.6.3 on a function object: rt.funcs owns the accessor maps.
      // obj_id_of returns -1 for VFunc, so without this branch a second
      // defineProperty on the same accessor looks like a data→accessor
      // switch on a non-configurable property (2.c) and throws TypeError.
      match target {
        VFunc(fid) =>
          if fid >= 0 && fid < rt.funcs.length() {
            let f = rt.funcs[fid]
            is_acc = ch20_is_accessor_mark(rt, target, key) ||
              f.getters.contains(key) ||
              f.setters.contains(key)
            if f.getters.contains(key) {
              cur_get = VFunc(f.getters[key])
            }
            if f.setters.contains(key) {
              cur_set = VFunc(f.setters[key])
            }
          }
        _ => ()
      }
    }
    if descriptor_invariants_hold(
        ch20_flag_at(cur, 2),
        ch20_flag_at(cur, 1),
        ch20_flag_at(cur, 0),
        is_acc,
        get_value_prop(rt, target, key),
        cur_get,
        cur_set,
        d,
      ) ==
      false {
      return ch20_define_reject(
        rt,
        reflect_mode,
        "Cannot redefine property: " + key,
      )
    }
  }
  // 10.4.4.2 [[DefineOwnProperty]] on a mapped arguments object: an
  // accessor descriptor or an explicit `writable: false` deletes the
  // [[ParameterMap]] entry BEFORE the value is written, so that write no
  // longer reaches the formal parameter. A generic descriptor such as
  // {configurable:false} keeps the mapping.
  let d_oid = obj_id_of(target)
  if d_oid >= 0 &&
    d_oid < rt.objs.length() &&
    rt.objs[d_oid].props.contains(char_of(0) + "arguments") {
    let drop_map = d.has_get ||
      d.has_set ||
      (d.has_writable && d.writable == false)
    if drop_map {
      // 10.4.4.2 step 7.b.i: Set(map, P, Desc.[[Value]], false) runs
      // BEFORE step 7.b.ii deletes the [[ParameterMap]] entry. A data
      // descriptor with {value: 20, writable: false} therefore still
      // updates the formal parameter `a` even though later writes no
      // longer reach it (15.2.3.6-4-292-1.js and the -293/-294/-295/-
      // 296 family). set_prop cannot do this after the map is dropped.
      if d.has_value && rt.objs[d_oid].props.contains(args_pmap_key(key)) {
        args_sync_to_param(rt, d_oid, key, d.value)
      }
      let _ = rt.objs[d_oid].props.remove(args_pmap_key(key))
    }
  }
  let has_value = d.has_value
  let has_w = d.has_writable
  let has_get = d.has_get
  let has_set = d.has_set
  let has_e = d.has_enumerable
  let has_c = d.has_configurable
  // 10.1.6.3 ValidateAndApplyPropertyDescriptor: for an EXISTING property,
  // every field absent from Desc keeps `current`'s value. Only a NEW
  // property defaults all absent fields to false. The old code forced
  // `has_x && d.x`, which silently made `Object.defineProperty(arr,"length",
  // {value:1})` non-writable and dropped unrelated attributes.
  let exists = spec_has_own_prop(rt, target, key)
  // 10.1.6.3 ValidateAndApplyPropertyDescriptor step 2: when `current`
  // is undefined and O is NOT extensible, the descriptor is rejected.
  // Reflect.defineProperty maps this abrupt completion to `false`;
  // Object.defineProperty propagates the TypeError.
  // `spec_is_extensible` reports false for any Value whose obj_id_of is
  // < 0 (VFunc / VNative), but function objects ARE extensible; a
  // BoundFunction in particular has no own "prototype" and MUST allow
  // Object.defineProperty(newTarget, "prototype", { get }) — see
  // DataView/custom-proto-access-throws.js and the TypedArray ctors
  // family. Restrict the rejection to real arena objects.
  if exists == false &&
    obj_id_of(target) >= 0 &&
    spec_is_extensible(rt, target) == false {
    return ch20_define_reject(
      rt, reflect_mode, "Cannot define property on a non-extensible object",
    )
  }
  let cur = if exists { ch20_flags_of(rt, target, key) } else { "000" }
  let w_flag = if has_w { d.writable } else { ch20_flag_at(cur, 0) }
  let e_flag = if has_e { d.enumerable } else { ch20_flag_at(cur, 1) }
  let c_flag = if has_c { d.configurable } else { ch20_flag_at(cur, 2) }
  if has_value || has_w {
    let v = if has_value {
      d.value
    } else if exists {
      get_value_prop(rt, target, key)
    } else {
      VUndefined
    }
    // 10.1.6.3: converting an accessor descriptor to a data descriptor
    // DELETES both existing accessor functions. define_accessor only ever
    // adds; leaving stale entries made get_prop_accessor / ch20_own_desc
    // keep reporting get/set after a data redefinition.
    let oid = obj_id_of(target)
    if oid >= 0 && oid < rt.objs.length() {
      let o = rt.objs[oid]
      let _ = o.getters.remove(key)
      let _ = o.setters.remove(key)
    }
    // jillclimb descriptor_value::apply: one heap.define for every
    // object kind, so a Change::Data conversion must also clear the
    // accessor halves on a FUNCTION object (obj_id_of(VFunc) == -1).
    // ch20_own_desc's VFunc branch consults rt.funcs[fid].getters;
    // leaving them made a non-writable, non-configurable property
    // still report as an accessor (consistent-writable-regexp-dollar1.js).
    match target {
      VFunc(fid) if fid >= 0 && fid < rt.funcs.length() => {
        let f = rt.funcs[fid]
        let _ = f.getters.remove(key)
        let _ = f.setters.remove(key)
      }
      _ => ()
    }
    ch20_store(rt, target, key, v)
    ch20_attr_set(rt, target, ch20_hidden("acc:" + key), VBool(false))
    ch20_set_flags(rt, target, key, w_flag, e_flag, c_flag)
  } else if has_get || has_set {
    // 6.2.6 / 10.1.5: register a real accessor descriptor. The evaluator's
    // get_prop_accessor / set_prop_accessor dispatch the getter/setter and
    // propagate abrupt completions as a Flow; storing the function as a plain
    // value would silently skip the call.
    let oid = obj_id_of(target)
    let mut g = if has_get { func_id_of(d.get) } else { -1 }
    let mut s = if has_set { func_id_of(d.set) } else { -1 }
    // An absent get/set field keeps the existing accessor half.
    if exists && oid >= 0 && oid < rt.objs.length() {
      let o = rt.objs[oid]
      if has_get == false && o.getters.contains(key) {
        g = o.getters[key]
      }
      if has_set == false && o.setters.contains(key) {
        s = o.setters[key]
      }
    }
    // 10.1.6.3: an explicitly present `get: undefined` / `set: undefined`
    // removes that half; an ABSENT field keeps the existing half (handled
    // above). Remove first, then register the surviving halves.
    if oid >= 0 && oid < rt.objs.length() {
      let o = rt.objs[oid]
      if has_get && g < 0 {
        let _ = o.getters.remove(key)
      }
      if has_set && s < 0 {
        let _ = o.setters.remove(key)
      }
    }
    match target {
      VFunc(fid) =>
        // 10.1.6.3 on a function object: rt.funcs has its own accessor
        // maps. obj_id_of returns -1 for VFunc, so the generic path above
        // silently dropped the descriptor; use the existing helper.
        if fid >= 0 && fid < rt.funcs.length() {
          let f = rt.funcs[fid]
          if exists {
            if has_get == false && f.getters.contains(key) {
              g = f.getters[key]
            }
            if has_set == false && f.setters.contains(key) {
              s = f.setters[key]
            }
          }
          if has_get && g < 0 {
            let _ = f.getters.remove(key)
          }
          if has_set && s < 0 {
            let _ = f.setters.remove(key)
          }
          define_func_accessor(rt, fid, key, g, s)
        }
      VNative(d) if d == "host.IsHTMLDDA" => {
        // This dispatch token has no arena object; keep its accessor
        // halves on the Realm so OrdinaryGet can dispatch them.
        if has_get && g < 0 {
          let _ = rt.html_dda_acc.remove("g:" + key)
        } else if g >= 0 {
          rt.html_dda_acc["g:" + key] = g
        }
        if has_set && s < 0 {
          let _ = rt.html_dda_acc.remove("s:" + key)
        } else if s >= 0 {
          rt.html_dda_acc["s:" + key] = s
        }
      }
      _ => define_accessor(rt, oid, key, g, s)
    }
    if g < 0 && s < 0 {
      ch20_store(rt, target, key, VUndefined)
      ch20_attr_set(rt, target, ch20_hidden("acc:" + key), VBool(true))
    } else {
      ch20_attr_set(rt, target, ch20_hidden("acc:" + key), VBool(false))
    }
    ch20_set_flags(rt, target, key, false, e_flag, c_flag)
  } else if is_generic_descriptor(d) {
    // 10.1.6.3 ValidateAndApplyPropertyDescriptor: when `current` is
    // undefined and O is extensible, a NEW data property is created with
    // every absent field defaulting to false — { value: undefined,
    // writable: false, enumerable: false, configurable: false }.
    // The previous implementation only wrote the hidden flag record, so
    // `Object.defineProperty(o, 'x', {})` left `hasOwnProperty('x')` false
    // and `getOwnPropertyDescriptor` undefined: the root cause of ~1.1k
    // Object/defineProperty failures.
    if exists == false {
      ch20_store(rt, target, key, VUndefined)
    }
    // A generic descriptor never carries `writable`, so the existing flag
    // is preserved (false for a freshly created property).
    ch20_set_flags(rt, target, key, ch20_flag_at(cur, 0), e_flag, c_flag)
  } else {
    // Unreachable by construction (the three classifications are
    // exhaustive), but a total function must not swallow an impossible
    // descriptor shape silently.
    return Err(FError("invalid property descriptor shape"))
  }
  Ok(true)
}

///|
/// 20.1.2.3 Object.defineProperties.
fn ch20_define_properties(
  rt : RT,
  target : Value,
  props : Value,
) -> Result[Unit, Flow] {
  // 20.1.2.3 ObjectDefineProperties step 2: ToObject(Properties). Primitives
  // are boxed; undefined/null throw TypeError. This is distinct from
  // Object(value) semantics, so nullish is rejected before the boxer.
  if is_nullish(props) {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "Object.defineProperties called on null or undefined",
        ),
      ),
    )
  }
  let obj = ch20_to_object_value(rt, props)
  // Steps 3–6: [[OwnPropertyKeys]] order, collect ALL enumerable keys'
  // descriptor objects with Get FIRST, then DefinePropertyOrThrow each.
  // The two-phase order is observable (a getter may mutate `target`); a
  // single interleaved loop was the root cause of the defineProperties
  // cluster. Mirrors the reference engine's ObjectDefineProperties.
  let ks = ch20_own_keys(rt, obj)
  let pending : Array[String] = []
  let descs : Array[Value] = []
  let mut i = 0
  while i < ks.length() {
    let k = ks[i]
    // 20.1.2.3 step 4: ? props.[[GetOwnProperty]](nextKey) is a real
    // internal-method call, so a Proxy's getOwnPropertyDescriptor trap
    // must run for EVERY own key before any descriptor is collected
    // (proxy-no-ownkeys-returned-keys-order.js).
    let own = match ch20_get_own_desc_trap(rt, obj, k) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if (own is VUndefined) == false && ch20_is_enumerable(rt, obj, k) {
      let desc = match get_prop_accessor(rt, obj, k) {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      pending.push(k)
      descs.push(desc)
    }
    i = i + 1
  }
  let mut j = 0
  while j < pending.length() {
    let _ = match ch20_define_prop(rt, target, pending[j], descs[j], false) {
      Ok(u) => u
      Err(e) => return Err(e)
    }
    j = j + 1
  }
  Ok(())
}

// ---------------------------------------------------------------------------
// Integrity levels (23.1.3.1 SetIntegrityLevel reduced to the arena's powers).

///|
fn ch20_set_integrity(rt : RT, v : Value, frozen : Bool) -> Unit {
  let _ = spec_prevent_extensions(rt, v)
  let ks = ch20_own_keys(rt, v)
  let mut i = 0
  while i < ks.length() {
    let f = ch20_flags_of(rt, v, ks[i])
    let w = if frozen { false } else { ch20_flag_at(f, 0) }
    ch20_set_flags(rt, v, ks[i], w, ch20_flag_at(f, 1), false)
    i = i + 1
  }
}

///|
/// 20.1.2.17 Object.isFrozen (integrity inspection; primitives are frozen).
fn ch20_is_frozen_val(rt : RT, v : Value) -> Bool {
  match v {
    VObj(_) | VFunc(_) => {
      if spec_is_extensible(rt, v) {
        return false
      }
      let ks = ch20_own_keys(rt, v)
      let mut i = 0
      while i < ks.length() {
        let f = ch20_integrity_flags(rt, v, ks[i])
        if ch20_flag_at(f, 0) || ch20_flag_at(f, 2) {
          return false
        }
        i = i + 1
      }
      true
    }
    _ => true
  }
}

///|
/// 10.5.5.1 / 20.1.2.17-18: integrity checks read descriptors through
/// [[GetOwnProperty]], so a Proxy's getOwnPropertyDescriptor trap must
/// run for every own key (proxy-no-ownkeys-returned-keys-order.js).
fn ch20_integrity_flags(rt : RT, v : Value, k : String) -> String {
  let id = obj_id_of(v)
  if id < 0 || id >= rt.objs.length() || rt.objs[id].kind != "Proxy" {
    return ch20_flags_of(rt, v, k)
  }
  let d = match proxy_desc_of(rt, id, k) {
    Ok(x) => x
    Err(_) => return "111"
  }
  match d {
    VUndefined => "111"
    _ => {
      let w = to_boolean(get_value_prop(rt, d, "writable"), rt)
      let e = to_boolean(get_value_prop(rt, d, "enumerable"), rt)
      let c = to_boolean(get_value_prop(rt, d, "configurable"), rt)
      (if w { "1" } else { "0" }) +
      (if e { "1" } else { "0" }) +
      (if c { "1" } else { "0" })
    }
  }
}

///|
/// 20.1.2.18 Object.isSealed.
fn ch20_is_sealed_val(rt : RT, v : Value) -> Bool {
  match v {
    VObj(_) | VFunc(_) => {
      if spec_is_extensible(rt, v) {
        return false
      }
      let ks = ch20_own_keys(rt, v)
      let mut i = 0
      while i < ks.length() {
        if ch20_flag_at(ch20_integrity_flags(rt, v, ks[i]), 2) {
          return false
        }
        i = i + 1
      }
      true
    }
    _ => true
  }
}

// ---------------------------------------------------------------------------
// Small shared helpers.

///|
fn ch20_callable(v : Value) -> Bool {
  match v {
    VFunc(_) | VNative(_) => true
    _ => false
  }
}

///|
/// RequireObjectCoercible: nullish receivers throw; primitives are returned
/// as-is because the shared key/prototype helpers handle their exotics.
fn ch20_require_object(rt : RT, v : Value) -> Result[Value, Flow] {
  if is_nullish(v) {
    return Err(
      FThrow(
        error_obj(rt, "TypeError", "Cannot convert undefined or null to object"),
      ),
    )
  }
  Ok(v)
}

///|
/// 20.1.2.3 / 20.1.2.4: these two algorithms require `Type(O) is Object`
/// and throw TypeError for primitives. Other Object static methods
/// (`keys`, `getOwnPropertyDescriptor`, `assign`, …) instead apply
/// ToObject(O), which boxes primitives. Keeping the two behaviours separate
/// is what makes `Object.keys("abc")` legal while
/// `Object.defineProperties(true, {})` throws.
fn ch20_require_object_strict(rt : RT, v : Value) -> Result[Value, Flow] {
  match v {
    VObj(_) | VFunc(_) | VNative(_) => Ok(v)
    _ =>
      Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Object.defineProperty called on non-object",
          ),
        ),
      )
  }
}

///|
fn ch20_wrap_primitive(rt : RT, v : Value) -> Value {
  let kind = match v {
    VBool(_) => "Boolean"
    VNum(_) => "Number"
    VStr(_) => "String"
    VBigInt(_) => "BigInt"
    _ => "Symbol"
  }
  // 9.3.1 ToObject / 10.2.1 OrdinaryCallBindThis: the wrapper inherits
  // the CURRENT realm's %<kind>.prototype%, which may be a cloned realm
  // intrinsic when a realm-created function is executing
  // (call-bind-this-realm-value.js, put-value-prop-base-primitive-realm.js).
  let rp = active_realm_proto(rt, kind)
  let wp = if rp >= 0 { rp } else { proto_of(rt, kind) }
  let id = new_obj(rt, kind, wp)
  // Hidden primitive slot: `elems` is invisible for non-indexed kinds.
  rt.objs[id].elems.push(v)
  // 10.4.3 String Exotic Objects: a boxed String owns `length`
  // (W=false E=false C=false) and one single-character property per index
  // (W=false E=true C=false), discovered via [[GetOwnProperty]]. Without
  // materialising them here, generic array-like receivers such as
  // `Array.prototype.every.call("abc", cb)` saw length undefined and zero
  // elements — the whole generic-String cluster of test262.
  match v {
    VStr(s) => {
      let ov = VObj(id)
      set_prop(rt, id, "length", VNum(s.length().to_double()))
      ch20_set_flags(rt, ov, "length", false, false, false)
      let mut i = 0
      while i < s.length() {
        let key = i.to_string()
        set_prop(rt, id, key, VStr(slice_str(s, i, i + 1)))
        ch20_set_flags(rt, ov, key, false, true, false)
        i = i + 1
      }
    }
    _ => ()
  }
  VObj(id)
}

///|
/// 20.1.1.1 Object ( value ): objects are returned unchanged, primitives are
/// boxed into their wrapper object.
fn ch20_to_object_value(rt : RT, v : Value) -> Value {
  match v {
    VObj(_) | VFunc(_) | VNative(_) => v
    VUndefined | VNull => {
      let rp = active_realm_proto(rt, "Object")
      let op = if rp >= 0 { rp } else { proto_of(rt, "Object") }
      VObj(new_obj(rt, "Object", op))
    }
    _ => ch20_wrap_primitive(rt, v)
  }
}

///|
/// 20.1.3.6 steps 5-16: builtinTag is one of Array, Arguments, Function,
/// Error, Boolean, Number, String, Date, RegExp — everything else is
/// "Object". Labels such as "Map", "WeakMap", "Promise" come ONLY from the
/// @@toStringTag value property installed on their prototypes, so deleting
/// it must fall back to "Object" rather than the internal arena kind.
fn ch20_builtin_tag(kind : String) -> String {
  if kind == "Array" || kind == "Arguments" {
    kind
  } else if kind == "Error" ||
    kind == "Function" ||
    kind == "Boolean" ||
    kind == "Number" ||
    kind == "String" ||
    kind == "Date" ||
    kind == "RegExp" {
    kind
  } else {
    "Object"
  }
}

///|
/// 20.1.3.6 Object.prototype.toString tag: type-based built-in tag with the
/// @@toStringTag value property taking precedence for objects.
/// 20.1.3.6 step 12 consults the [[ParameterMap]] internal slot, NOT
/// IsArray. The engine models arguments as an "Array" arena object with
/// a hidden NUL-prefixed marker; yb2054 correctly made IsArray reject it,
/// so this separate predicate keeps the "Arguments" builtinTag.
fn ch20_is_arguments_exotic(rt : RT, v : Value) -> Bool {
  match v {
    VObj(id) =>
      id >= 0 &&
      id < rt.objs.length() &&
      rt.objs[id].kind == "Array" &&
      get_prop(rt, id, char_of(0) + "arguments") is VBool(true)
    _ => false
  }
}

///|
fn ch20_to_string_tag(rt : RT, this_v : Value) -> Result[String, Flow] {
  match this_v {
    VUndefined => Ok("Undefined")
    VNull => Ok("Null")
    _ => {
      // 20.1.3.6 steps 3-16: for every other this value, Get(O,
      // @@toStringTag) is evaluated with O = ToObject(this) (Get on a
      // primitive wraps implicitly). Only steps 1-2 short-circuit the
      // tag lookup; returning the primitive's type name here skipped
      // `Boolean.prototype[@@toStringTag] = 'test262'` style overrides.
      // Lumen's Object.prototype.toString likewise calls get_member on
      // the receiver before consulting builtin_tag.
      let ov = ch20_to_object_value(rt, this_v)
      let tag_key = to_property_key(VSymbol("Symbol.toStringTag"), rt)
      // 20.1.3.6: builtinTag (step 4-15) MUST be computed BEFORE
      // ? Get(O, @@toStringTag) (step 16). A get trap that revokes the
      // proxy clears [[ProxyTarget]], so evaluating builtinTag after
      // the Get loses "Array"/"Function" (proxy-revoked-during-get-call).
      let leaf = match ov {
        VObj(id) =>
          if id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "Proxy" {
            proxy_chain_leaf(rt, id)
          } else {
            ov
          }
        _ => ov
      }
      // 20.1.3.6: a Proxy exotic object owns NONE of the internal slots
      // the builtinTag steps inspect. IsArray still recurses through
      // [[ProxyTarget]], and a callable proxy is still "Function", but
      // every other VObj-kind tag belongs to the TARGET, not the proxy.
      let proxy_receiver = match ov {
        VObj(id) =>
          id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "Proxy"
        _ => false
      }
      let builtin_tag = if is_array(rt, leaf) ||
        ch20_is_arguments_exotic(rt, leaf) {
        // 20.1.3.6 step 12: builtinTag is "Arguments" for an arguments
        // exotic object. The engine models it as an Array with a hidden
        // internal-slot marker (own_keys hides NUL-prefixed keys).
        match leaf {
          VObj(id) =>
            if id >= 0 &&
              id < rt.objs.length() &&
              get_prop(rt, id, char_of(0) + "arguments") is VBool(true) {
              "Arguments"
            } else {
              "Array"
            }
          _ => "Array"
        }
      } else {
        match leaf {
          VFunc(_) | VNative(_) => "Function"
          VObj(id) =>
            if id >= 0 && id < rt.objs.length() {
              // 20.5.2: %Error.prototype% has NO [[ErrorData]] internal
              // slot even though bootstrap reuses the "Error" object kind
              // for it (same carve-out as the stack getter). step 8 of
              // Object.prototype.toString must see builtinTag "Object".
              // 22.2.6: %RegExp.prototype% is an ORDINARY object with no
              // [[RegExpMatcher]] internal slot, so builtinTag is
              // "Object" (15.10.6.js / Object.prototype.toString.call).
              // Its arena kind is still "RegExp" because prototypes are
              // registered by intrinsic name.
              let pn = intrinsic_proto_name(rt, id)
              if pn == "Error" || pn == "RegExp" {
                "Object"
              } else if proxy_receiver {
                "Object"
              } else {
                ch20_builtin_tag(rt.objs[id].kind)
              }
            } else {
              "Object"
            }
          _ => "Object"
        }
      }
      match get_value_slot(rt, ov, tag_key) {
        Ok(VStr(x)) => Ok(x)
        Ok(_) => Ok(builtin_tag)
        Err(e) => Err(e)
      }
    }
  }
}

///|
/// 10.5.1: a Proxy's [[GetPrototypeOf]] runs the trap through the object
/// method channel; every other value uses the ordinary internal method.
fn ch20_proto_step(rt : RT, v : Value) -> Result[Value, Flow] {
  match v {
    VObj(id) =>
      if id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "Proxy" {
        call_object_method(rt, v, "getPrototypeOf", [v])
      } else {
        Ok(spec_get_prototype_of(rt, v))
      }
    _ => Ok(spec_get_prototype_of(rt, v))
  }
}

///|
/// 20.1.3.3 Object.prototype.isPrototypeOf: ? V.[[GetPrototypeOf]] chain.
fn ch20_is_proto_of(rt : RT, proto_v : Value, v : Value) -> Result[Bool, Flow] {
  match v {
    VObj(_) | VFunc(_) | VNative(_) => ()
    _ => return Ok(false)
  }
  let mut cur = match ch20_proto_step(rt, v) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let mut hops = 0
  while hops < 64 {
    match cur {
      VNull => return Ok(false)
      _ => ()
    }
    if strict_eq(cur, proto_v) {
      return Ok(true)
    }
    cur = match ch20_proto_step(rt, cur) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    hops = hops + 1
  }
  Ok(false)
}

///|
/// The property key the evaluator computes for obj[Symbol.iterator] (both
/// EIndex's to_string and to_property_key render VSymbol(s) as "Symbol(s)").
fn ch20_iterator_key(rt : RT) -> String {
  to_property_key(VSymbol("Symbol.iterator"), rt)
}

///|
/// Collect a sequence value into a list: arrays and strings directly, other
/// objects through their @@iterator protocol.
fn ch20_collect_iterable(rt : RT, v : Value) -> Result[Array[Value], Flow] {
  let out : Array[Value] = []
  match v {
    VObj(id) =>
      if id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "Array" {
        // 7.4.1 GetIterator: the dense fast path is only sound when the
        // object's @@iterator IS %Array.prototype%.values. An arguments
        // exotic (kind="Array") with an own Symbol.iterator generator, or
        // an Array whose @@iterator was overridden, must go through
        // GetMethod/IteratorStep below (arguments-iterator.js).
        let ik = ch20_iterator_key(rt)
        let meth = match get_prop_accessor(rt, v, ik) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        let def = get_prop(rt, proto_of(rt, "Array"), ik)
        if strict_eq(meth, def) == false {
          let generic = ch20_collect_iterable_generic(rt, v, meth)
          return generic
        }
        // 7.4.2 IteratorStep calls [[NextMethod]], captured from the
        // ITERATOR object via Get(iterator, "next"). A user override of
        // %ArrayIteratorPrototype%.next must be observable even though
        // @@iterator itself is still the intrinsic values method.
        let aip = proto_of(rt, "ArrayIterator")
        let nx = if aip >= 0 { get_prop(rt, aip, "next") } else { VUndefined }
        if (nx is VNative(name_) && name_ == "Iterator.prototype.next") ==
          false {
          let generic = ch20_collect_iterable_generic(rt, v, meth)
          return generic
        }
        let ae = rt.objs[id].elems
        let mut i = 0
        while i < ae.length() {
          out.push(ae[i])
          i = i + 1
        }
        return Ok(out)
      }
    VStr(s) => {
      // 7.4.1 GetIterator -> %StringIteratorPrototype%.next iterates by
      // CODE POINT, not code unit. jillclimb utf16::CodePoint::at:
      // "Decodes at a code unit index. Starting on a trailing surrogate
      // returns it alone." ch22_cp_at returns (point, next index) with
      // exactly that rule, so an astral character stays one item.
      let mut i = 0
      while i < s.length() {
        let (_, next) = ch22_cp_at(s, i)
        out.push(VStr(slice_str(s, i, next)))
        i = next
      }
      return Ok(out)
    }
    _ => ()
  }
  // 7.4.x GetIterator / GetMethod(obj, @@iterator): `? Get` is abrupt-
  // capable. get_value_slot swallowed a throwing @@iterator getter into
  // "value is not iterable" (errors-iterabletolist-failures.js).
  ch20_collect_iterable_generic(rt, v, VUndefined)
}

///|
/// 7.4.x GetIterator / IteratorStep on the generic (non-dense) path.
/// `meth` is VUndefined when the caller did not pre-read @@iterator.
fn ch20_collect_iterable_generic(
  rt : RT,
  v : Value,
  meth_hint : Value,
) -> Result[Array[Value], Flow] {
  let out : Array[Value] = []
  let meth = if meth_hint is VUndefined {
    match get_prop_accessor(rt, v, ch20_iterator_key(rt)) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  } else {
    meth_hint
  }
  if ch20_callable(meth) == false {
    return Err(FThrow(error_obj(rt, "TypeError", "value is not iterable")))
  }
  let iter = match call_value(rt, v, meth, []) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let next_m = match iter_record_next(rt, iter) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if ch20_callable(next_m) == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "iterator has no next method")),
    )
  }
  let mut hops = 0
  while hops < 100000 {
    let res = match call_value(rt, iter, next_m, []) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    // 7.4.2 IteratorStep: `If Type(result) is not Object, throw a
    // TypeError exception`. get_prop_accessor would otherwise box a
    // primitive result and silently walk its prototype chain
    // (errors-iterabletolist-failures.js case9/case10).
    if ch27_is_object(res) == false {
      return Err(
        FThrow(
          error_obj(rt, "TypeError", "IteratorStep result is not an object"),
        ),
      )
    }
    // 7.4.2 / 7.4.3: `done` and `value` may be throwing accessors; a
    // plain Value-returning read swallowed the abrupt completion and
    // could turn a poisoned iterator into an infinite loop.
    let done_v = match get_prop_accessor(rt, res, "done") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if to_boolean(done_v, rt) {
      break
    }
    let val = match get_prop_accessor(rt, res, "value") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    out.push(val)
    hops = hops + 1
  }
  Ok(out)
}

///|
/// 7.3.24 CreateListFromArrayLike (used by Function.prototype.apply).
fn ch20_array_like_list(rt : RT, v : Value) -> Result[Array[Value], Flow] {
  let out : Array[Value] = []
  match v {
    VObj(_) | VFunc(_) | VNative(_) => ()
    _ =>
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "CreateListFromArrayLike called on non-object",
          ),
        ),
      )
  }
  match v {
    VObj(id) =>
      if id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "Array" {
        let ae = rt.objs[id].elems
        let mut i = 0
        while i < ae.length() {
          out.push(ae[i])
          i = i + 1
        }
        return Ok(out)
      }
    _ => ()
  }
  // 7.3.24 CreateListFromArrayLike on a TypedArray must observe the
  // CURRENT Data Block: get_prop's indexed fast path returns the
  // construction-time element cache, which is stale after another view
  // wrote the RAB (Function/prototype/apply/resizable-buffer.js).
  match v {
    VObj(id) =>
      if id >= 0 &&
        id < rt.objs.length() &&
        is_ta_kind(rt.objs[id].kind) &&
        rt.objs[id].kind != "TypedArray" {
        ta_resync_view(rt, id)
        let tn = ta_view_len(rt, id)
        let mut k = 0
        while k < tn {
          out.push(ta_elem_at(rt, id, k))
          k = k + 1
        }
        return Ok(out)
      }
    _ => ()
  }
  // 7.3.24: ? Get(obj,"length") then ? Get(obj,indexName). The non-checked
  // get_value_prop swallowed getters that throw (get-length-abrupt.js /
  // get-index-abrupt.js) and bypassed ToNumber/ToLength side effects.
  let lv = match get_prop_accessor(rt, v, "length") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let n = match to_len_int_checked(lv, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let mut i = 0
  while i < n {
    let iv = match get_prop_accessor(rt, v, i.to_string()) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    out.push(iv)
    i = i + 1
  }
  Ok(out)
}

///|

///|
/// 20.2.4.3 / nativeFunctionMatcher.js: the optional IdentifierName in a
/// NativeFunction string must be a real IdentifierName. Internal names such
/// as "#f" (private methods) or "hasInstance]" (ch20_tail_name of a
/// Symbol-keyed intrinsic) are not, so omit the name entirely —
/// "function () { [native code] }" is valid NativeFunction syntax.
fn ch20_native_fn_name(s : String) -> String {
  if s.length() == 0 {
    return ""
  }
  let c0 = s[0].to_int()
  let head_ok = (c0 >= 65 && c0 <= 90) ||
    (c0 >= 97 && c0 <= 122) ||
    c0 == 95 ||
    c0 == 36 ||
    c0 >= 128
  if head_ok == false {
    return ""
  }
  let mut i = 1
  while i < s.length() {
    let c = s[i].to_int()
    if (c >= 65 && c <= 90) ||
      (c >= 97 && c <= 122) ||
      (c >= 48 && c <= 57) ||
      c == 95 ||
      c == 36 ||
      c >= 128 {
      i = i + 1
    } else {
      return ""
    }
  }
  s
}

///|
fn ch20_tail_name(name : String) -> String {
  let mut i = name.length() - 1
  while i >= 0 {
    if name[i].to_int() == 46 {
      return slice_str(name, i + 1, name.length())
    }
    i = i - 1
  }
  name
}

///|
fn ch20_param_name(p : Param) -> String {
  match p {
    PSimple(n) => n
    PDefault(n, _) => n
    PRest(n) => "..." + n
    // 10.2.4 / 20.2.3: a BindingPattern parameter is not a simple name.
    // Function.prototype.toString's parameter list is approximated here;
    // the binding itself is performed by bind_params -> bind_pattern.
    PPattern(_) => "[]"
    PPatternDefault(_, _) => "[] = ..."
    PRestPattern(_) => "...[]"
  }
}

///|
/// 20.2.3.2 Function.prototype.bind's "name" of the underlying target.
fn ch20_func_name(rt : RT, v : Value) -> String {
  match v {
    VFunc(fid) =>
      match get_func_prop(rt, fid, "name") {
        VStr(s) => s
        _ => rt.funcs[fid].name
      }
    VNative(n) => ch20_tail_name(n)
    _ => ""
  }
}

// ---------------------------------------------------------------------------
// 20.1.2 Object static methods + 20.1.3 Object.prototype methods.

///|
fn call_object_method(
  rt : RT,
  this_v : Value,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  // 10.5.x: route the five Proxy internal methods at this single
  // Result-valued boundary. None => ordinary algorithm unchanged.
  match proxy_object_dispatch(rt, m, this_v, args) {
    Ok(None) => ()
    Ok(Some(v)) => {
      // 20.1.2.20 step 3: Object.preventExtensions maps a false
      // [[PreventExtensions]] (an inner Proxy's trap in
      // trap-is-missing-target-is-proxy.js) to a TypeError. The
      // ordinary 20.1.2.20 branch below is unreachable for a Proxy
      // because this boundary already returned the trap result.
      if m == "preventExtensions" && to_boolean(v, rt) == false {
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "Object.preventExtensions: proxy trap returned false",
            ),
          ),
        )
      }
      return Ok(v)
    }
    Err(e) => return Err(e)
  }
  match proxy_object_own_keys_dispatch(rt, m, args) {
    Ok(None) => ()
    Ok(Some(v)) => return Ok(v)
    Err(e) => return Err(e)
  }
  // ---- 20.1.3 Object.prototype methods (receiver-based) ----
  if m == "toString" {
    // 20.1.3.6.
    let tag = match ch20_to_string_tag(rt, this_v) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(VStr("[object " + tag + "]"))
  }
  if m == "toLocaleString" {
    if this_v is VBigInt(bs) {
      match intl_enum_options(rt, "Intl.NumberFormat", args) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
      let raw = ch21_bigint_to_radix(bs, 10)
      let loc = match arg(args, 0) {
        VStr(ls) => tm_lower(ls)
        _ => "en-us"
      }
      return Ok(VStr(intl_nf_group(raw, loc, false)))
    }
    // 20.1.3.5: call the receiver's own toString method.
    let ts = match get_value_slot(rt, this_v, "toString") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if ch20_callable(ts) {
      return call_value(rt, this_v, ts, [])
    }
    return Err(
      FThrow(
        error_obj(rt, "TypeError", "toLocaleString: toString is not callable"),
      ),
    )
  }
  if m == "valueOf" {
    // 20.1.3.7: ? ToObject(this value). Boxing a primitive is
    // observable (typeof ... === "object"), and null/undefined must
    // throw TypeError; returning this_v verbatim broke both
    // (15.2.4.4-1/2.js, S15.2.4.4_A12..A15.js).
    return match this_v {
      VObj(_) | VFunc(_) | VNative(_) => Ok(this_v)
      VUndefined | VNull =>
        Err(
          FThrow(
            error_obj(
              rt, "TypeError", "Object.prototype.valueOf called on null or undefined",
            ),
          ),
        )
      _ => Ok(ch20_wrap_primitive(rt, this_v))
    }
  }
  if m == "hasOwnProperty" {
    // 20.1.3.2 steps 1-2: ? ToPropertyKey(V) BEFORE ? ToObject(this).
    // A throwing toString / @@toPrimitive must surface as Test262Error
    // with hint "string", not be masked by a null receiver's TypeError.
    let key = match to_property_key_checked(arg(args, 0), rt) {
      Ok(k) => k
      Err(e) => return Err(e)
    }
    let t = match ch20_require_object(rt, this_v) {
      Ok(t) => t
      Err(e) => return Err(e)
    }
    match ch20_ns_desc_check(rt, t, key) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    return Ok(VBool(spec_has_own_prop(rt, t, key)))
  }
  if m == "isPrototypeOf" {
    // 20.1.3.3 step 1 comes BEFORE step 2: a non-Object V returns false
    // without ever calling ToObject(this value). This is why
    // isPrototypeOf.call(null, Symbol()) is false, not a TypeError
    // (null-this-and-primitive-arg-returns-false.js).
    match arg(args, 0) {
      VObj(_) | VFunc(_) | VNative(_) => ()
      _ => return Ok(VBool(false))
    }
    // 20.1.3.3 step 2: ? ToObject(this value).
    let o = match ch20_require_object(rt, this_v) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let r = match ch20_is_proto_of(rt, o, arg(args, 0)) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(VBool(r))
  }
  if m == "propertyIsEnumerable" {
    // 20.1.3.4: ? ToPropertyKey(V) precedes ? ToObject(this).
    let key = match to_property_key_checked(arg(args, 0), rt) {
      Ok(k) => k
      Err(e) => return Err(e)
    }
    let t = match ch20_require_object(rt, this_v) {
      Ok(t) => t
      Err(e) => return Err(e)
    }
    // 20.1.3.4 step 3: ? O.[[GetOwnProperty]](key). A Module Namespace
    // with an uninitialized binding throws ReferenceError here, exactly
    // as hasOwnProperty above already does.
    match ch20_ns_desc_check(rt, t, key) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    return Ok(
      VBool(spec_has_own_prop(rt, t, key) && ch20_is_enumerable(rt, t, key)),
    )
  }

  // ---- B.2.2 legacy Object.prototype accessors ----
  if m == "__defineGetter__" {
    return anxb_define(rt, this_v, args, true)
  }
  if m == "__defineSetter__" {
    return anxb_define(rt, this_v, args, false)
  }
  if m == "__lookupGetter__" {
    return anxb_lookup(rt, this_v, args, true)
  }
  if m == "__lookupSetter__" {
    return anxb_lookup(rt, this_v, args, false)
  }
  if m == "get __proto__" {
    return anxb_proto_get(rt, this_v)
  }
  if m == "set __proto__" {
    return anxb_proto_set(rt, this_v, arg(args, 0))
  }

  // ---- 20.1.2 Object static methods (argument-based) ----
  if m == "assign" {
    // 20.1.2.1 step 1: `Let to be ? ToObject(target)`. nullish must throw,
    // every other primitive is boxed (ch20_wrap_primitive). The previous
    // shim returned the primitive verbatim and ch20_store silently dropped
    // the writes, so `Object.assign("test", {...})` returned a string.
    let target0 = arg(args, 0)
    match target0 {
      VUndefined | VNull =>
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "Cannot convert undefined or null to object",
            ),
          ),
        )
      _ => ()
    }
    let to = ch20_to_object_value(rt, target0)
    // step 2: If only one argument was passed, return to.
    if args.length() <= 1 {
      return Ok(to)
    }
    let mut i = 1
    while i < args.length() {
      if is_nullish(args[i]) == false {
        let src = args[i]
        let ks = match ch20_assign_own_keys(rt, src) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        let mut j = 0
        while j < ks.length() {
          // 20.1.2.1 step 5.c.i-iii: `? from.[[GetOwnProperty]](nextKey)`,
          // then `desc.[[Enumerable]]`. ch20_get_own_desc_trap routes a
          // Proxy through proxy_desc_of (invariants included) and returns
          // VUndefined for an absent descriptor; an abrupt trap propagates.
          let desc = match ch20_get_own_desc_trap(rt, src, ks[j]) {
            Ok(x) => x
            Err(e) => return Err(e)
          }
          // jillclimb copy_properties::Cursor::next reads desc.enumerable
          // straight from the internal descriptor; descriptor_value::stage
          // uses Exposure::Internal (prototype: None) so internal
          // descriptors "must not pick up inherited fields during its
          // ToPropertyDescriptor step". A guest-style [[Get]] here would
          // observe Object.prototype.enumerable or a getter.
          let enumerable = if desc is VUndefined {
            false
          } else {
            to_boolean(get_value_prop(rt, desc, "enumerable"), rt)
          }
          if enumerable {
            // 20.1.2.1: `? Get(from, nextKey)` — an accessor getter that
            // throws must abort the assign, not write `undefined`.
            let v = match get_value_slot(rt, src, ks[j]) {
              Ok(x) => x
              Err(e) => return Err(e)
            }
            // step 5.c.iii.3: `Perform ? Set(to, nextKey, propValue, true)`.
            // ta_internal_set is to.[[Set]](P, V, O): it calls an own
            // accessor's setter with `to` as this, returns false for a
            // non-writable data property, and ch20_define_prop rejects a
            // sealed target. Set(..., Throw=true) turns false into TypeError.
            let ok = match ta_internal_set(rt, to, ks[j], v, to) {
              Ok(x) => x
              Err(e) => return Err(e)
            }
            if ok == false {
              return Err(
                FThrow(
                  error_obj(
                    rt,
                    "TypeError",
                    "Cannot assign to read only property '" +
                    ks[j] +
                    "' in Object.assign",
                  ),
                ),
              )
            }
          }
          j = j + 1
        }
      }
      i = i + 1
    }
    return Ok(to)
  }
  if m == "create" {
    // 20.1.2.2 Object.create ( proto [ , propertiesObject ] ).
    let pid = match arg(args, 0) {
      VObj(i) => i
      VNull => -1
      _ =>
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "Object.create prototype must be an object or null",
            ),
          ),
        )
    }
    let nid = new_obj(rt, "Object", pid)
    if args.length() > 1 && (arg(args, 1) is VUndefined) == false {
      let _ = match ch20_define_properties(rt, VObj(nid), arg(args, 1)) {
        Ok(u) => u
        Err(e) => return Err(e)
      }
    }
    return Ok(VObj(nid))
  }
  if m == "defineProperties" {
    // 20.1.2.3: Type(O) is Object (strict, no boxing).
    let target = match ch20_require_object_strict(rt, arg(args, 0)) {
      Ok(t) => t
      Err(e) => return Err(e)
    }
    let _ = match ch20_define_properties(rt, target, arg(args, 1)) {
      Ok(u) => u
      Err(e) => return Err(e)
    }
    return Ok(target)
  }
  if m == "defineProperty" {
    // 20.1.2.4: Type(O) is Object (strict, no boxing).
    let target = match ch20_require_object_strict(rt, arg(args, 0)) {
      Ok(t) => t
      Err(e) => return Err(e)
    }
    // 20.1.2.4 step 2: ToPropertyKey is abrupt-capable. A key whose
    // toString / valueOf both return objects must surface the TypeError
    // instead of being projected to "[object Object]" (15.2.3.6-2-47.js).
    let key = match to_property_key_checked(arg(args, 1), rt) {
      Ok(k) => k
      Err(e) => return Err(e)
    }
    let _ = match ch20_define_prop(rt, target, key, arg(args, 2), false) {
      Ok(u) => u
      Err(e) => return Err(e)
    }
    return Ok(target)
  }
  if m == "entries" || m == "values" || m == "keys" {
    // 20.1.2.5 / 20.1.2.23 / 20.1.2.19: enumerable own string keys.
    let target = match ch20_require_object(rt, arg(args, 0)) {
      Ok(t) => t
      Err(e) => return Err(e)
    }
    // 20.1.2.5 step 4: for EACH key, ? O.[[GetOwnProperty]](key) then
    // Get(O, key). A pre-filtered ch20_enum_keys snapshot missed a getter
    // that removes a later key or turns it non-enumerable
    // (getter-removing-future-key.js / getter-making-future-key-*.js).
    let ks = ch20_own_keys(rt, target)
    let out : Array[Value] = []
    let mut i = 0
    while i < ks.length() {
      let k = ks[i]
      // 7.3.21 step 4.a.i: `? O.[[GetOwnProperty]](key)`. Reading the
      // arena flags directly cannot see a getter that deleted a later
      // key, and skips a Proxy's getOwnPropertyDescriptor trap.
      let enumerable = if ch20_is_symbol_key(k) {
        false
      } else {
        let desc = match ch20_get_own_desc_trap(rt, target, k) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        if desc is VUndefined {
          false
        } else {
          to_boolean(get_value_prop(rt, desc, "enumerable"), rt)
        }
      }
      if enumerable {
        if m == "keys" {
          out.push(VStr(k))
        } else if m == "values" {
          let v = match get_value_slot(rt, target, k) {
            Ok(x) => x
            Err(e) => return Err(e)
          }
          out.push(v)
        } else {
          let v = match get_value_slot(rt, target, k) {
            Ok(x) => x
            Err(e) => return Err(e)
          }
          let pair : Array[Value] = [VStr(k), v]
          out.push(make_array(rt, pair))
        }
      }
      i = i + 1
    }
    return Ok(make_array(rt, out))
  }
  if m == "freeze" || m == "seal" {
    // 10.4.6.8 [[PreventExtensions]]: a module namespace exotic returns
    // false unconditionally, so SetIntegrityLevel's step 4 throws TypeError
    // (define-own-property.js "Indirect change requested through
    // Object.freeze"). It is already non-extensible, but SetIntegrityLevel
    // still calls the internal method.
    let fid = obj_id_of(arg(args, 0))
    if fid >= 0 && fid < rt.objs.length() &&
      rt.objs[fid].ns_module.length() > 0 {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Cannot prevent extensions of a module namespace",
          ),
        ),
      )
    }
    // 7.3.15 SetIntegrityLevel step 4: `? O.[[PreventExtensions]]()`.
    // jillclimb object_integrity routes Prevent | Set(_) through the
    // SAME Reflect::PreventExtensions internal-method dispatch, and
    // heap::prevent_typed_extensions resolves the view's own store
    // ("Even an explicit element count can go out of bounds on a
    // resizable buffer"). A TypedArray backed by a resizable
    // ArrayBuffer always rejects, regardless of its current length;
    // ch20_set_integrity only flips the ordinary arena slot.
    let tid = obj_id_of(arg(args, 0))
    if tid >= 0 && tid < rt.objs.length() && is_ta_kind(rt.objs[tid].kind) {
      match get_prop(rt, tid, "_buf") {
        VNum(d) =>
          if get_prop(rt, d.to_int(), "_maxByteLength") is VNum(_) {
            return Err(
              FThrow(
                error_obj(
                  rt, "TypeError", "Cannot freeze a TypedArray backed by a resizable ArrayBuffer",
                ),
              ),
            )
          }
        _ => ()
      }
    }
    ch20_set_integrity(rt, arg(args, 0), m == "freeze")
    return Ok(arg(args, 0))
  }
  if m == "fromEntries" {
    // 20.1.2.7: GetIterator + IteratorStepValue + ? Get(entry, "0"/"1")
    // + ? ToPropertyKey(k), with IteratorClose on every abrupt completion.
    // A pre-drained list (ch20_collect_iterable) cannot satisfy
    // evaluation-order.js, and get_value_prop skips throwing accessors.
    let it = match iter_get(rt, arg(args, 0)) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let oid = new_obj(rt, "Object", proto_of(rt, "Object"))
    let mut hops = 0
    while hops < 100000 {
      let item = match iter_step_value(rt, it) {
        Ok(None) => break
        Ok(Some(x)) => x
        Err(e) => {
          let _ = iter_close(rt, it)
          return Err(e)
        }
      }
      match item {
        VObj(_) | VFunc(_) | VNative(_) => ()
        _ => {
          let _ = iter_close(rt, it)
          return Err(
            FThrow(
              error_obj(
                rt, "TypeError", "Iterator value is not an entry object",
              ),
            ),
          )
        }
      }
      let k = match get_prop_accessor(rt, item, "0") {
        Ok(x) => x
        Err(e) => {
          let _ = iter_close(rt, it)
          return Err(e)
        }
      }
      let v = match get_prop_accessor(rt, item, "1") {
        Ok(x) => x
        Err(e) => {
          let _ = iter_close(rt, it)
          return Err(e)
        }
      }
      let key = match to_property_key_checked(k, rt) {
        Ok(x) => x
        Err(e) => {
          let _ = iter_close(rt, it)
          return Err(e)
        }
      }
      set_prop(rt, oid, key, v)
      hops = hops + 1
    }
    return Ok(VObj(oid))
  }
  if m == "getOwnPropertyDescriptor" {
    // 20.1.2.8.
    let target = match ch20_require_object(rt, arg(args, 0)) {
      Ok(t) => t
      Err(e) => return Err(e)
    }
    // 20.1.2.8 step 2: ? ToPropertyKey(P) is abrupt-capable.
    let key = match to_property_key_checked(arg(args, 1), rt) {
      Ok(k) => k
      Err(e) => return Err(e)
    }
    return ch20_get_own_desc_trap(rt, target, key)
  }
  if m == "getOwnPropertyDescriptors" {
    // 20.1.2.9.
    let target = match ch20_require_object(rt, arg(args, 0)) {
      Ok(t) => t
      Err(e) => return Err(e)
    }
    let out_id = new_obj(rt, "Object", proto_of(rt, "Object"))
    let ks = ch20_own_keys(rt, target)
    let mut i = 0
    while i < ks.length() {
      let d = match ch20_get_own_desc_trap(rt, target, ks[i]) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      match d {
        VUndefined => ()
        _ => set_prop(rt, out_id, ks[i], d)
      }
      i = i + 1
    }
    return Ok(VObj(out_id))
  }
  if m == "getOwnPropertyNames" {
    // 20.1.2.10: string keys only, any enumerability.
    let target = match ch20_require_object(rt, arg(args, 0)) {
      Ok(t) => t
      Err(e) => return Err(e)
    }
    let ks = ch20_own_keys(rt, target)
    let out : Array[Value] = []
    let mut i = 0
    while i < ks.length() {
      if ch20_is_symbol_key(ks[i]) == false {
        out.push(VStr(ks[i]))
      }
      i = i + 1
    }
    return Ok(make_array(rt, out))
  }
  if m == "getOwnPropertySymbols" {
    // 20.1.2.11: symbol keys are recovered from their key form "Symbol(desc)".
    let target = match ch20_require_object(rt, arg(args, 0)) {
      Ok(t) => t
      Err(e) => return Err(e)
    }
    let ks = ch20_own_keys(rt, target)
    let out : Array[Value] = []
    let mut i = 0
    while i < ks.length() {
      if ch20_is_symbol_key(ks[i]) {
        out.push(ch20_symbol_of_key(ks[i]))
      }
      i = i + 1
    }
    return Ok(make_array(rt, out))
  }
  if m == "getPrototypeOf" {
    // 20.1.2.12.
    let target = match ch20_require_object(rt, arg(args, 0)) {
      Ok(t) => t
      Err(e) => return Err(e)
    }
    return Ok(spec_get_prototype_of(rt, target))
  }
  if m == "setPrototypeOf" {
    // 20.1.2.22.
    let o = arg(args, 0)
    if is_nullish(o) {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Object.setPrototypeOf called on null or undefined",
          ),
        ),
      )
    }
    match o {
      VObj(_) | VFunc(_) => ()
      _ => return Ok(o)
    }
    let proto = arg(args, 1)
    // 20.1.2.22 step 2: Type(proto) must be Object or Null. Function
    // objects (VFunc / VNative) are Objects too — a derived class
    // constructor's [[Prototype]] IS a function object and may be
    // re-pointed with setPrototypeOf (superCallProperBase.js,
    // call-proto-not-ctor.js).
    match proto {
      VObj(_) | VFunc(_) | VNative(_) | VNull => ()
      _ =>
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "Object.setPrototypeOf: prototype must be an Object or null",
            ),
          ),
        )
    }
    let ok = match o {
      VObj(id) if id >= 0 &&
        id < rt.objs.length() &&
        rt.objs[id].kind == "Proxy" =>
        match proxy_set_prototype_of(rt, id, proto) {
          Ok(b) => b
          Err(e) => return Err(e)
        }
      _ => spec_set_prototype_of(rt, o, proto)
    }
    if ok == false {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Object.setPrototypeOf: prototype chain cycle or non-extensible object",
          ),
        ),
      )
    }
    return Ok(o)
  }
  if m == "groupBy" {
    // 20.1.2.13 Object.groupBy ( items, callback ): the result object has a
    // null prototype and maps each callback key to an array of members.
    // GroupBy step 1: If IsCallable(callbackfn) is false, throw TypeError.
    let cb = arg(args, 1)
    if is_callable(cb) == false {
      return Err(
        FThrow(
          error_obj(rt, "TypeError", "Object.groupBy callback is not callable"),
        ),
      )
    }
    let items = match ch20_collect_iterable(rt, arg(args, 0)) {
      Ok(xs) => xs
      Err(e) => return Err(e)
    }
    let gid = new_obj(rt, "Object", -1)
    let mut i = 0
    while i < items.length() {
      let key_v = match
        call_value(rt, VUndefined, cb, [items[i], VNum(i.to_double())]) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      // 20.1.2.13 GroupBy: AddValueToKeyedGroup needs
      // ? ToPropertyKey(key); a throwing toString must propagate.
      let key = match to_property_key_checked(key_v, rt) {
        Ok(k) => k
        Err(e) => return Err(e)
      }
      let found = match get_prop(rt, gid, key) {
        VObj(b) => b
        _ => -1
      }
      let bid = if found >= 0 {
        found
      } else {
        let b = new_obj(rt, "Array", proto_of(rt, "Array"))
        set_prop(rt, gid, key, VObj(b))
        b
      }
      rt.objs[bid].elems.push(items[i])
      i = i + 1
    }
    return Ok(VObj(gid))
  }
  if m == "hasOwn" {
    // 20.1.2.14 Object.hasOwn ( O, P ).
    let target = match ch20_require_object(rt, arg(args, 0)) {
      Ok(t) => t
      Err(e) => return Err(e)
    }
    // 20.1.2.14: ? ToObject(O) first, then ? ToPropertyKey(P).
    let key = match to_property_key_checked(arg(args, 1), rt) {
      Ok(k) => k
      Err(e) => return Err(e)
    }
    return Ok(VBool(spec_has_own_prop(rt, target, key)))
  }
  if m == "is" {
    // 20.1.2.15: 7.2.9 SameValue.
    return Ok(VBool(spec_same_value(arg(args, 0), arg(args, 1))))
  }
  if m == "isExtensible" {
    // 20.1.2.16: non-objects are not extensible. Function objects are
    // extensible by default; the single exception is %ThrowTypeError%,
    // whose [[Extensible]] is false (10.2.4 / 10.4.4.2).
    match arg(args, 0) {
      VObj(_) => return Ok(VBool(spec_is_extensible(rt, arg(args, 0))))
      VFunc(fid) =>
        // 20.1.2.16 step 2: the real [[Extensible]] slot. The old
        // ThrowTypeError fid special case reported every other function
        // as extensible even after Object.preventExtensions.
        return Ok(
          VBool(
            fid < 0 || fid >= rt.funcs.length() || rt.funcs[fid].extensible[0],
          ),
        )
      VNative(_) => return Ok(VBool(true))
      _ => return Ok(VBool(false))
    }
  }
  if m == "isFrozen" {
    // 20.1.2.17.
    return Ok(VBool(ch20_is_frozen_val(rt, arg(args, 0))))
  }
  if m == "isSealed" {
    // 20.1.2.18.
    return Ok(VBool(ch20_is_sealed_val(rt, arg(args, 0))))
  }
  if m == "preventExtensions" {
    // 20.1.2.20: non-objects are returned unchanged.
    let v = arg(args, 0)
    // 10.4.6.8 [[PreventExtensions]]: "Return true." The namespace is
    // already non-extensible; Object.preventExtensions(ns) must NOT throw
    // (await-ns-prevent-extensions-object.js). Reflect.preventExtensions
    // goes through spec_prevent_extensions and already returns VBool(true).
    let pid0 = obj_id_of(v)
    if pid0 >= 0 && pid0 < rt.objs.length() &&
      rt.objs[pid0].ns_module.length() > 0 {
      rt.objs[pid0].extensible[0] = false
      return Ok(v)
    }
    match v {
      VObj(id) =>
        // step 2: ? O.[[PreventExtensions]](). For a Proxy that is
        // 10.5.4, whose false trap result raises TypeError (step 3).
        // spec_prevent_extensions only flips the arena slot and never
        // sees the trap: throws-when-false.js.
        if id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "Proxy" {
          let pargs : Array[Value] = [v]
          match proxy_object_dispatch(rt, "preventExtensions", v, pargs) {
            // 20.1.2.20 step 3: a false [[PreventExtensions]] (possibly
            // from an INNER Proxy's trap reached through the chain) is a
            // TypeError, not a silent no-op
            // (trap-is-missing-target-is-proxy.js).
            Ok(Some(status)) =>
              if to_boolean(status, rt) == false {
                return Err(
                  FThrow(
                    error_obj(
                      rt, "TypeError", "Object.preventExtensions: proxy trap returned false",
                    ),
                  ),
                )
              }
            Ok(None) => {
              let _ = spec_prevent_extensions(rt, v)
            }
            Err(e) => return Err(e)
          }
        } else {
          let _ = spec_prevent_extensions(rt, v)
        }
      VFunc(_) => {
        let _ = spec_prevent_extensions(rt, v)
      }
      _ => ()
    }
    return Ok(v)
  }
  not_impl(rt, "Object." + m)
}

// ---------------------------------------------------------------------------
// 20.2 Function objects.

///|
/// 20.2.1.1 Function ( ...parameterArgs, bodyArg ): the arguments are joined
/// into one anonymous function source and parsed through the ch19 evaluator,
/// so the constructed function closes over the global scope like the spec.
fn ch20_function_ctor(rt : RT, args : Array[Value]) -> Result[Value, Flow] {
  let n = args.length()
  let mut ps = ""
  let mut i = 0
  while i + 1 < n {
    if i > 0 {
      ps = ps + ","
    }
    // 20.2.1.1: ? ToString(parameter). The plain to_string projection
    // turned {toString(){return "a"}} into "[object Object]" and made
    // the parser report `expected ']' but found 'Object'`.
    let pv = match to_string_checked(args[i], rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    ps = ps + pv
    i = i + 1
  }
  // 20.2.1.1: ? ToString(bodyArg), same abrupt rule.
  let body = if n > 0 {
    match to_string_checked(args[n - 1], rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  } else {
    ""
  }
  let src = "(function(" + ps + "\n) {\n" + body + "\n})"
  // 20.2.1.1: unlike direct eval (18.2.1.1), the Function constructor always
  // creates non-strict code evaluated in the global environment. Save and
  // restore the caller's execution-context state around the parse.
  let saved_strict = if rt.strict.length() > 0 { rt.strict[0] } else { false }
  let saved_env = if rt.eval_env.length() > 0 { rt.eval_env[0] } else { 0 }
  if rt.strict.length() > 0 {
    rt.strict[0] = false
  }
  if rt.eval_env.length() > 0 {
    rt.eval_env[0] = 0
  }
  let v = match call_eval(rt, [VStr(src)]) {
    Ok(x) => x
    Err(e) => {
      if rt.strict.length() > 0 {
        rt.strict[0] = saved_strict
      }
      if rt.eval_env.length() > 0 {
        rt.eval_env[0] = saved_env
      }
      return Err(e)
    }
  }
  if rt.strict.length() > 0 {
    rt.strict[0] = saved_strict
  }
  if rt.eval_env.length() > 0 {
    rt.eval_env[0] = saved_env
  }
  match v {
    VFunc(fid) => {
      set_func_prop(rt, fid, "name", VStr("anonymous"))
      // 20.2.1.1.1 / 27.6.2 CreateDynamicFunction: length comes from
      // the PARSED FormalParameters, not the number of argument strings
      // (instance-length.js "x, y").
      let ln = param_length(rt.funcs[fid].params).to_double()
      set_func_prop(rt, fid, "length", VNum(ln))
      // 7.3.22 / 10.2.4: a function created through
      // `new <otherRealm>.Function(...)` belongs to that realm, so its
      // strict `arguments` poison pills must use that realm's own
      // %ThrowTypeError% (distinct-cross-realm.js).
      if rt.pending_realm.length() > 0 && rt.pending_realm[0] is VObj(_) {
        // 9.3 / 7.3.22: the whole function chain born here belongs to that
        // realm. Stamping the realm's TypeError lets make_func propagate it
        // to class methods / private accessors created when the factory
        // body runs, so their brand-check failures throw the RIGHT realm's
        // TypeError (private-*-multiple-evaluations-of-class-realm-function-ctor.js).
        let gid = obj_id_of(rt.pending_realm[0])
        let ec = get_prop(rt, gid, "TypeError")
        if ec is VFunc(_) || ec is VObj(_) {
          rt.funcs[fid].props[char_of(0) + "realm_err_ctor"] = ec
        }
        let tid = realm_throw_type_error(rt, rt.pending_realm[0])
        if tid >= 0 && tid != rt.throw_type_error[0] {
          set_func_prop(rt, fid, "_realm_tte", VNum(tid.to_double()))
        }
      }
    }
    _ => ()
  }
  Ok(v)
}

///|
/// 20.2.1.1.1 CreateDynamicFunction(C, NewTarget, "generator", args).
/// Same param/body assembly as %Function%, but the created function is a
/// GeneratorFunction: SetFunctionName(F, "anonymous") and length = n-1.

///|
/// 27.5.2 / 20.2.1.1.1 CreateDynamicFunction(C, NewTarget, "async", args):
/// same param/body assembly as %GeneratorFunction%, but the resulting
/// function is an AsyncFunction (is_async = true) and therefore has no
/// [[Construct]] (instance-construct-throws.js).
fn ch20_async_function_ctor(
  rt : RT,
  args : Array[Value],
) -> Result[Value, Flow] {
  let n = args.length()
  let mut ps = ""
  let mut i = 0
  while i + 1 < n {
    if i > 0 {
      ps = ps + ","
    }
    // 20.2.1.1: ? ToString(parameter). The plain to_string projection
    // turned {toString(){return "a"}} into "[object Object]" and made
    // the parser report `expected ']' but found 'Object'`.
    let pv = match to_string_checked(args[i], rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    ps = ps + pv
    i = i + 1
  }
  // 20.2.1.1: ? ToString(bodyArg), same abrupt rule.
  let body = if n > 0 {
    match to_string_checked(args[n - 1], rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  } else {
    ""
  }
  let src = "(async function(" + ps + "\n) {\n" + body + "\n})"
  let saved_strict = if rt.strict.length() > 0 { rt.strict[0] } else { false }
  let saved_env = if rt.eval_env.length() > 0 { rt.eval_env[0] } else { 0 }
  if rt.strict.length() > 0 {
    rt.strict[0] = false
  }
  if rt.eval_env.length() > 0 {
    rt.eval_env[0] = 0
  }
  let v = call_eval(rt, [VStr(src)])
  if rt.strict.length() > 0 {
    rt.strict[0] = saved_strict
  }
  if rt.eval_env.length() > 0 {
    rt.eval_env[0] = saved_env
  }
  let out = match v {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  match out {
    VFunc(fid) => {
      set_func_prop(rt, fid, "name", VStr("anonymous"))
      ch20_set_flags(rt, out, "name", false, false, true)
      let ln = param_length(rt.funcs[fid].params).to_double()
      set_func_prop(rt, fid, "length", VNum(ln))
      ch20_set_flags(rt, out, "length", false, false, true)
    }
    _ => ()
  }
  Ok(out)
}

///|
fn ch20_generator_function_ctor(
  rt : RT,
  args : Array[Value],
) -> Result[Value, Flow] {
  let n = args.length()
  let mut ps = ""
  let mut i = 0
  while i + 1 < n {
    if i > 0 {
      ps = ps + ","
    }
    // 20.2.1.1: ? ToString(parameter). The plain to_string projection
    // turned {toString(){return "a"}} into "[object Object]" and made
    // the parser report `expected ']' but found 'Object'`.
    let pv = match to_string_checked(args[i], rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    ps = ps + pv
    i = i + 1
  }
  // 20.2.1.1: ? ToString(bodyArg), same abrupt rule.
  let body = if n > 0 {
    match to_string_checked(args[n - 1], rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  } else {
    ""
  }
  let src = "(function*(" + ps + "\n) {\n" + body + "\n})"
  let saved_strict = if rt.strict.length() > 0 { rt.strict[0] } else { false }
  let saved_env = if rt.eval_env.length() > 0 { rt.eval_env[0] } else { 0 }
  if rt.strict.length() > 0 {
    rt.strict[0] = false
  }
  if rt.eval_env.length() > 0 {
    rt.eval_env[0] = 0
  }
  let v = call_eval(rt, [VStr(src)])
  if rt.strict.length() > 0 {
    rt.strict[0] = saved_strict
  }
  if rt.eval_env.length() > 0 {
    rt.eval_env[0] = saved_env
  }
  let out = match v {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  match out {
    VFunc(fid) => {
      set_func_prop(rt, fid, "name", VStr("anonymous"))
      ch20_set_flags(rt, out, "name", false, false, true)
      // 20.2.1.1.1 / 27.6.2 CreateDynamicFunction: length comes from
      // the PARSED FormalParameters, not the number of argument strings
      // (instance-length.js "x, y").
      let ln = param_length(rt.funcs[fid].params).to_double()
      set_func_prop(rt, fid, "length", VNum(ln))
      ch20_set_flags(rt, out, "length", false, false, true)
    }
    _ => ()
  }
  Ok(out)
}

///|
/// 20.2.1.1.1 / 27.6.2 CreateDynamicFunction(C, NewTarget, "asyncGenerator",
/// args): same param/body assembly as %GeneratorFunction%, but the created
/// function is an AsyncGeneratorFunction. Parsing the assembled source under
/// the Script goal gives the same SyntaxError surface as %Function% /
/// %GeneratorFunction% (import.meta, FormalParameters early errors).
fn ch20_async_generator_function_ctor(
  rt : RT,
  args : Array[Value],
) -> Result[Value, Flow] {
  let n = args.length()
  let mut ps = ""
  let mut i = 0
  while i + 1 < n {
    if i > 0 {
      ps = ps + ","
    }
    // 20.2.1.1: ? ToString(parameter). The plain to_string projection
    // turned {toString(){return "a"}} into "[object Object]" and made
    // the parser report `expected ']' but found 'Object'`.
    let pv = match to_string_checked(args[i], rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    ps = ps + pv
    i = i + 1
  }
  // 20.2.1.1: ? ToString(bodyArg), same abrupt rule.
  let body = if n > 0 {
    match to_string_checked(args[n - 1], rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  } else {
    ""
  }
  let src = "(async function*(" + ps + "\n) {\n" + body + "\n})"
  let saved_strict = if rt.strict.length() > 0 { rt.strict[0] } else { false }
  let saved_env = if rt.eval_env.length() > 0 { rt.eval_env[0] } else { 0 }
  if rt.strict.length() > 0 {
    rt.strict[0] = false
  }
  if rt.eval_env.length() > 0 {
    rt.eval_env[0] = 0
  }
  let v = call_eval(rt, [VStr(src)])
  if rt.strict.length() > 0 {
    rt.strict[0] = saved_strict
  }
  if rt.eval_env.length() > 0 {
    rt.eval_env[0] = saved_env
  }
  let out = match v {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  match out {
    VFunc(fid) => {
      set_func_prop(rt, fid, "name", VStr("anonymous"))
      ch20_set_flags(rt, out, "name", false, false, true)
      // 20.2.1.1.1 / 27.6.2 CreateDynamicFunction: length comes from
      // the PARSED FormalParameters, not the number of argument strings
      // (instance-length.js "x, y").
      let ln = param_length(rt.funcs[fid].params).to_double()
      set_func_prop(rt, fid, "length", VNum(ln))
      ch20_set_flags(rt, out, "length", false, false, true)
    }
    _ => ()
  }
  Ok(out)
}

///|
fn call_function_method(
  rt : RT,
  this_v : Value,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if m == "call" {
    // 20.2.4.1 Function.prototype.call ( thisArg, ...args ).
    let t = arg(args, 0)
    let rest : Array[Value] = []
    let mut i = 1
    while i < args.length() {
      rest.push(args[i])
      i = i + 1
    }
    return call_value(rt, t, this_v, rest)
  }
  if m == "apply" {
    // 20.2.4.2 Function.prototype.apply ( thisArg, argArray ): a nullish
    // argArray yields an empty list, otherwise CreateListFromArrayLike.
    let t = arg(args, 0)
    let a1 = arg(args, 1)
    let rest = if is_nullish(a1) {
      let empty : Array[Value] = []
      empty
    } else {
      match ch20_array_like_list(rt, a1) {
        Ok(xs) => xs
        Err(e) => return Err(e)
      }
    }
    return call_value(rt, t, this_v, rest)
  }
  if m == "bind" {
    // 20.2.3 Function.prototype.bind ( thisArg, ...args ): a bound clone of
    // the target with bound this and prepended partial arguments
    // (`_bound_args`, the interp.mbt convention). Re-binding prepends to the
    // already bound arguments and keeps the outermost thisArg.
    match this_v {
      VFunc(_) | VNative(_) => ()
      _ =>
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "Function.prototype.bind must be called on a function",
            ),
          ),
        )
    }
    let t = arg(args, 0)
    let merged : Array[Value] = []
    let mut target_len = 0
    let mut arrow_this = VUndefined
    // 10.4.1.1: a BoundFunction forwards [[Call]] to its target, so it
    // must restore the target's whole PrivateEnvironment chain (frames,
    // brands and current brand); otherwise `C.method.bind(C)()` cannot
    // resolve `this.#method` inside the body.
    let mut target_brand = 0
    let mut target_frames : Array[Array[String]] = []
    let mut target_frame_brands : Array[Int32] = []
    match this_v {
      VFunc(fid) => {
        let f = rt.funcs[fid]
        if f.props.contains("_bound_args") {
          let old = array_elems(rt, f.props["_bound_args"])
          let mut i = 0
          while i < old.length() {
            merged.push(old[i])
            i = i + 1
          }
        }
        target_len = f.params.length()
        target_brand = f.private_brand[0]
        target_frames = f.private_names
        target_frame_brands = f.private_env_brands
        if f.is_arrow && f.bound_this.length() > 0 {
          arrow_this = f.bound_this[0]
        }
      }
      _ => ()
    }
    let mut i = 1
    while i < args.length() {
      merged.push(args[i])
      i = i + 1
    }
    let bound = match this_v {
      VFunc(fid) => {
        let f = rt.funcs[fid]
        // Arrows keep their lexical this; ordinary functions take thisArg.
        let bt = if f.is_arrow { arrow_this } else { t }
        make_func(
          rt,
          f.name,
          f.params,
          f.body,
          f.env,
          f.is_arrow,
          f.is_async,
          bt,
          f.native,
        )
      }
      VNative(n) =>
        make_func(rt, ch20_tail_name(n), [], [], 0, false, false, t, n)
      _ => VUndefined
    }
    let bid = func_id_of(bound)
    // 10.4.1.1 BoundFunction [[Call]] forwards to the TARGET's body.
    // make_func stamped `strict` from the creation context (rt.strict),
    // which is wrong for a bound wrapper: calling `f.bind()()` inside a
    // strict function must still bind sloppy f's `this` to globalThis.
    // The body is copied verbatim, so copying the target's strict flag is
    // sufficient (body_is_strict(f.body) is checked at call time anyway).
    match this_v {
      VFunc(fid) =>
        if fid >= 0 && fid < rt.funcs.length() {
          let bf = rt.funcs[bid]
          rt.funcs[bid] = { ..bf, strict: rt.funcs[fid].strict }
        }
      _ => ()
    }
    // 10.4.1.2 [[Construct]] exists only when [[BoundTargetFunction]]
    // has one. make_func defaults is_generator to false, so binding a
    // generator function produced a "constructor" and `class extends
    // (function*(){}).bind() {}` no longer threw TypeError
    // (superclass-generator-function.js). Carry the generator flags.
    match this_v {
      VFunc(fid) =>
        if fid >= 0 && fid < rt.funcs.length() {
          if rt.funcs[fid].is_generator {
            rt.funcs[bid].props["_is_generator"] = VBool(true)
          }
          match rt.funcs[fid].props.get("_is_generator") {
            Some(x) => rt.funcs[bid].props["_is_generator"] = x
            None => ()
          }
          match rt.funcs[fid].props.get("_is_method") {
            Some(x) => rt.funcs[bid].props["_is_method"] = x
            None => ()
          }
        }
      _ => ()
    }
    // 10.4.1: a BoundFunction has NO own "prototype" property. Mark it
    // explicitly so [[Construct]] / GetPrototypeFromConstructor can tell
    // a bound newTarget from an ordinary constructor.
    set_func_prop(rt, bid, "_is_bound", VBool(true))
    // 7.3.22 / 9.3: GetFunctionRealm(boundFn) is the TARGET's realm,
    // not the realm where bind() ran. make_func inherits the call-scoped
    // marker, which is the main realm when `%Function.prototype.bind%`
    // (a shared VNative) creates the wrapper. Copy the target's realm
    // marker so a realm-owned method's TypeError survives .bind().
    match this_v {
      VFunc(tid) =>
        if tid >= 0 && tid < rt.funcs.length() {
          for k, v in rt.funcs[tid].props {
            if slice_str(k, 0, 1) == char_of(0) && k.contains("realm_") {
              rt.funcs[bid].props[k] = v
            }
          }
        }
      _ => ()
    }
    // 10.4.1.2 [[Construct]] needs [[BoundTargetFunction]]: boundThis is
    // deliberately ignored and newTarget may be replaced by the target.
    set_func_prop(rt, bid, "_bound_target", this_v)
    // 10.4.1.1: BoundFunction [[Call]] forwards to the target's body, so
    // the derived-class markers must travel with it. Without them a bound
    // Subclass loses its `super` binding and `f(1,2)` reports
    // "super is not defined" (ReferenceError) instead of TypeError.
    match this_v {
      VFunc(fid) =>
        if fid >= 0 && fid < rt.funcs.length() {
          let tf = rt.funcs[fid]
          match tf.props.get("_super_ctor") {
            Some(x) => rt.funcs[bid].props["_super_ctor"] = x
            None => ()
          }
          match tf.props.get("_implicit_super") {
            Some(x) => rt.funcs[bid].props["_implicit_super"] = x
            None => ()
          }
        }
      _ => ()
    }
    // 10.4.1: a BoundFunction exotic object has NO own "prototype"
    // property. make_func installs one for every non-arrow user function;
    // remove it here so defining an accessor on "prototype" is legal
    // (10.1.6.3 step 2.c only applies to an EXISTING non-configurable
    // property). [[Construct]] already uses _is_bound, not this slot.
    let bf = rt.funcs[bid]
    let _ = bf.props.remove("prototype")
    let mut bki = 0
    while bki < bf.keys.length() {
      if bf.keys[bki] == "prototype" {
        let _ = bf.keys.remove(bki)
      } else {
        bki = bki + 1
      }
    }
    rt.funcs[bid] = {
      ..rt.funcs[bid],
      private_names: target_frames,
      private_env_brands: target_frame_brands,
    }
    rt.funcs[bid].private_brand[0] = target_brand
    if merged.length() > 0 {
      set_func_prop(rt, bid, "_bound_args", make_array(rt, merged))
    }
    // 20.2.3.2/20.2.3.3: name is "bound <target>", length drops by the number
    // of prepended arguments (floored at 0).
    // 20.2.3.2 step 3-4: ? Get(Target,"name") is OBSERVABLE — a getter
    // that throws must abort bind (instance-name-error.js). ch20_func_name
    // only reads the prop slot and could never trigger it.
    let tname = match get_prop_accessor(rt, this_v, "name") {
      Ok(VStr(x)) => x
      Ok(_) => ""
      Err(e) => return Err(e)
    }
    set_func_prop(rt, bid, "name", VStr("bound " + tname))
    // 20.2.3.2 step 5-9: lval is the OWN "length" of Target, Number-only.
    // ToIntegerOrInfinity keeps ±Infinity; max(lval - argCount, 0). Working
    // in the Double domain is essential: f.params.length() folded
    // 2147483648 / MAX_SAFE_INTEGER / Infinity to an Int32 count
    // (instance-length-exceeds-int32 / instance-length-tointeger).
    let mut lval = 0.0
    if spec_has_own_prop(rt, this_v, "length") {
      match get_prop_accessor(rt, this_v, "length") {
        Ok(VNum(d)) => lval = d
        Ok(_) => ()
        Err(e) => return Err(e)
      }
    }
    if is_nan(lval) || lval <= 0.0 {
      lval = 0.0
    } else {
      lval = floor_d(lval)
    }
    let mut blen = lval - merged.length().to_double()
    if is_nan(blen) || blen < 0.0 {
      blen = 0.0
    }
    set_func_prop(rt, bid, "length", VNum(blen))
    return Ok(bound)
  }
  if m == "toString" {
    // 20.2.4.3: the spec returns the source text; the arena keeps only the
    // AST, so user functions render their parameter list with an elided body
    // and natives keep the "[native code]" form.
    match this_v {
      VFunc(fid) => {
        let f = rt.funcs[fid]
        if f.native.length() > 0 {
          return Ok(
            VStr(
              "function " +
              ch20_native_fn_name(ch20_func_name(rt, this_v)) +
              "() { [native code] }",
            ),
          )
        }
        // 20.2.4.3: when [[SourceText]] is not retained, toString must
        // return an implementation-defined NativeFunction-syntax string.
        // The old `_is_method` pseudo-exact "f(){}" shorthand was neither
        // the test's (comment-filled) exact sourceText nor NativeFunction
        // syntax, so assertToStringOrNativeFunction's fallback rejected it
        // (27 Function/prototype/toString cases). The computed-key use of
        // `{ a(){} }.a` is preserved by spec_ops.mbt's narrow bypass.
        let mut ps = ""
        let mut i = 0
        while i < f.params.length() {
          if i > 0 {
            ps = ps + ", "
          }
          ps = ps + ch20_param_name(f.params[i])
          i = i + 1
        }
        // 20.2.4: an implementation-dependent NativeFunction-syntax
        // representation is explicitly allowed. "{ ... }" satisfied
        // neither assertToStringOrNativeFunction's exact-source branch
        // nor validateNativeFunctionSource's `{ [native code] }` branch.
        return Ok(
          VStr(
            "function " +
            ch20_native_fn_name(f.name) +
            "(" +
            ps +
            ") { [native code] }",
          ),
        )
      }
      VNative(n) =>
        return Ok(
          VStr(
            "function " +
            ch20_native_fn_name(ch20_tail_name(n)) +
            "() { [native code] }",
          ),
        )
      // 20.2.4.3 step 3: a callable Proxy is an Object without
      // [[ECMAScriptCode]], so toString must return a NativeFunction-
      // syntax string instead of throwing (proxy-*-function.js family).
      // proxy_target returns VNull after revocation, so a revoked Proxy
      // still falls through to the TypeError branch.
      VObj(fid) if fid == proto_of(rt, "Function") =>
        // 20.2.2: %Function.prototype% is itself a built-in Function
        // object (typeof === "function"), so WellKnownIntrinsicObjects'
        // visit() calls assertNativeFunction on it. It has no
        // [[ECMAScriptCode]], so toString must return NativeFunction
        // syntax, not the "requires a function receiver" TypeError
        // (built-in-function-object.js).
        return Ok(VStr("function () { [native code] }"))
      VObj(id) if id >= 0 &&
        id < rt.objs.length() &&
        rt.objs[id].kind == "Proxy" &&
        ch20_callable(proxy_target(rt, id)) =>
        return Ok(VStr("function () { [native code] }"))
      _ =>
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "Function.prototype.toString requires a function receiver",
            ),
          ),
        )
    }
  }
  not_impl(rt, "Function.prototype." + m)
}

// ---------------------------------------------------------------------------
// 20.3 Boolean.

///|
/// Unwrap the boolean receiver of the Boolean.prototype methods.
fn ch20_boolean_this(rt : RT, this_v : Value) -> Result[Bool, Flow] {
  let bad = FThrow(
    error_obj(
      rt, "TypeError", "Boolean.prototype method requires a boolean receiver",
    ),
  )
  match this_v {
    VBool(b) => Ok(b)
    VObj(id) =>
      if id >= 0 &&
        id < rt.objs.length() &&
        rt.objs[id].kind == "Boolean" &&
        rt.objs[id].elems.length() > 0 {
        match rt.objs[id].elems[0] {
          VBool(b) => Ok(b)
          _ => Err(bad)
        }
      } else {
        Err(bad)
      }
    _ => Err(bad)
  }
}

///|
fn ch20_boolean_method(
  rt : RT,
  this_v : Value,
  m : String,
) -> Result[Value, Flow] {
  if m == "toString" {
    // 20.3.3.2 Boolean.prototype.toString.
    let b = match ch20_boolean_this(rt, this_v) {
      Ok(b) => b
      Err(e) => return Err(e)
    }
    return Ok(VStr(if b { "true" } else { "false" }))
  }
  if m == "valueOf" {
    // 20.3.3.3 Boolean.prototype.valueOf.
    let b = match ch20_boolean_this(rt, this_v) {
      Ok(b) => b
      Err(e) => return Err(e)
    }
    return Ok(VBool(b))
  }
  not_impl(rt, "Boolean.prototype." + m)
}

// ---------------------------------------------------------------------------
// 20.4 Symbol.

///|
/// 20.4.1.1 Symbol ( [ description ] ). Each call creates a UNIQUE symbol:
/// the description is followed by a NUL separator and a Realm-wide monotonic
/// counter. Well-known and Symbol.for-registered symbols keep a plain
/// identity so they remain singletons. symbol_description() strips the tag.
fn ch20_symbol_value(rt : RT, v : Value) -> Result[Value, Flow] {
  // 20.4.1.1 step 2: if description is not undefined,
  // set desc to ? ToString(description).
  let has_desc = (v is VUndefined) == false
  let desc = if has_desc {
    match to_string_checked(v, rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  } else {
    ""
  }
  rt.sym_counter[0] = rt.sym_counter[0] + 1
  // 20.4.1.1: Symbol() has NO [[Description]] while Symbol("") has the
  // empty string. Keep a 'u'/'s' tag after the NUL separator so the
  // description getter can tell them apart; symbol_description() still
  // truncates at the first NUL, so all other projections are unchanged.
  let id = desc +
    char_of(0) +
    (if has_desc { "s" } else { "u" }) +
    char_of(0) +
    rt.sym_counter[0].to_string()
  Ok(VSymbol(id))
}

///|
/// 20.4.2.1's global symbol registry: an unexposed arena object whose
/// properties map the registered key to the symbol. rt.protos is a plain
/// name→arena-id table, so "SymbolRegistry" hides the id from all JS paths.
fn ch20_symbol_registry(rt : RT) -> Int32 {
  proto_of(rt, "SymbolRegistry")
}

///|
fn call_symbol_static(
  rt : RT,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if m == "for" {
    // 20.4.2.1 Symbol.for ( key ) step 1: ? ToString(key).
    let key = match to_string_checked(arg(args, 0), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let reg = ch20_symbol_registry(rt)
    let existing = get_prop(rt, reg, key)
    match existing {
      VSymbol(_) => return Ok(existing)
      _ => ()
    }
    // 20.4.2: a registered symbol is NOT a well-known symbol. VSymbol's
    // identity is its String, so a plain VSymbol("Symbol.iterator") would
    // compare equal to the well-known one and make
    // `Symbol.iterator !== Symbol.for("Symbol.iterator")` false. The NUL
    // tag is stripped by symbol_description and round-trips through
    // to_property_key / ch20_symbol_of_key, so the registry stays a
    // singleton table while well-known symbols stay OUT of it.
    let sym = VSymbol(key + char_of(0) + "f")
    set_prop(rt, reg, key, sym)
    return Ok(sym)
  }
  if m == "keyFor" {
    // 20.4.2.2 Symbol.keyFor ( sym ).
    let sym = arg(args, 0)
    match sym {
      VSymbol(_) => ()
      _ =>
        return Err(
          FThrow(error_obj(rt, "TypeError", "Symbol.keyFor requires a symbol")),
        )
    }
    let reg = ch20_symbol_registry(rt)
    let ks = own_keys(rt, reg)
    let mut i = 0
    while i < ks.length() {
      if strict_eq(get_prop(rt, reg, ks[i]), sym) {
        return Ok(VStr(ks[i]))
      }
      i = i + 1
    }
    return Ok(VUndefined)
  }
  not_impl(rt, "Symbol." + m)
}

///|
fn ch20_symbol_proto_method(
  rt : RT,
  this_v : Value,
  m : String,
  _args : Array[Value],
) -> Result[Value, Flow] {
  let bad = FThrow(
    error_obj(
      rt,
      "TypeError",
      "Symbol.prototype." + m + " requires a symbol receiver",
    ),
  )
  // 20.4.3: accept both a primitive symbol and an Object(symbol) wrapper.
  // The wrapper stores the primitive in its hidden elems slot (see
  // ch20_wrap_primitive), which is what Object(s1) needs for valueOf().
  let sym = match this_v {
    VSymbol(_) => this_v
    VObj(id) =>
      if id >= 0 &&
        id < rt.objs.length() &&
        rt.objs[id].kind == "Symbol" &&
        rt.objs[id].elems.length() > 0 {
        rt.objs[id].elems[0]
      } else {
        VUndefined
      }
    _ => VUndefined
  }
  if m == "toString" {
    // 20.4.3.3 Symbol.prototype.toString.
    match sym {
      VSymbol(s) => return Ok(VStr("Symbol(" + symbol_description(s) + ")"))
      _ => return Err(bad)
    }
  }
  if m == "valueOf" {
    // 20.4.3.4 Symbol.prototype.valueOf.
    match sym {
      VSymbol(_) => return Ok(sym)
      _ => return Err(bad)
    }
  }
  if m == "description" {
    // 20.4.3.1 get Symbol.prototype.description: return the optional
    // [[Description]] (undefined when absent, "" for Symbol("")).
    match sym {
      VSymbol(s) => {
        let d = symbol_description(s)
        let tag_pos = d.length() + 1
        if s.length() > tag_pos + 1 &&
          slice_str(s, tag_pos, tag_pos + 1) == "u" &&
          slice_str(s, d.length(), d.length() + 1) == char_of(0) {
          return Ok(VUndefined)
        }
        return Ok(VStr(d))
      }
      _ => return Err(bad)
    }
  }
  if m == "toPrimitive" {
    // 20.4.3.5 %Symbol.prototype% [ @@toPrimitive ] ( hint ): returns the
    // symbol itself whatever the hint is.
    match sym {
      VSymbol(_) => return Ok(sym)
      _ => return Err(bad)
    }
  }
  not_impl(rt, "Symbol.prototype." + m)
}

// ---------------------------------------------------------------------------
// 20.5 Error family.

///|
/// 20.5.1.1 Error ( message [ , options ] ), shared by every error type.
/// AggregateError ( 20.5.8.1 ) takes ( errors, message, options ) instead.
fn ch20_error_ctor(
  rt : RT,
  kind : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  let msg_v = if kind == "AggregateError" { arg(args, 1) } else { arg(args, 0) }
  let opt_v = if kind == "AggregateError" { arg(args, 2) } else { arg(args, 1) }
  let has_msg = (msg_v is VUndefined) == false
  // 20.5.1.1: ToString(message) is observable (Error/constructor.js
  // expects ["toString", "cause"]). The plain to_string projection
  // skipped a throwing / recording toString on an object message.
  let msg = if has_msg {
    match to_string_checked(msg_v, rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  } else {
    ""
  }
  let ev = error_obj(rt, kind, msg)
  let id = obj_id_of(ev)
  // 20.5.1.1 / 20.5.8.1: message is installed ONLY when the argument is
  // not undefined, via CreateNonEnumerableDataPropertyOrThrow
  // (writable:true, enumerable:false, configurable:true).
  if has_msg {
    ch20_set_flags(rt, ev, "message", true, false, true)
  } else {
    let _ = rt.objs[id].props.remove("message")
    let mut mi = rt.objs[id].keys.length() - 1
    while mi >= 0 {
      if rt.objs[id].keys[mi] == "message" {
        let _ = rt.objs[id].keys.remove(mi)
      }
      mi = mi - 1
    }
  }
  // 20.5.8.1 InstallErrorCause ( O, options ):
  //   1. If Type(options) is Object and ? HasProperty(options, "cause") ...
  //      a. Let cause be ? Get(options, "cause").
  //      b. Perform ! CreateNonEnumerableDataPropertyOrThrow(O, "cause", cause).
  // has_prop is a Bool projection that swallowed a Proxy `has` trap's
  // abrupt completion (cause_abrupt.js); set_prop alone left "cause"
  // enumerable (cause_property.js's verifyProperty).
  if ch27_is_object(opt_v) {
    let present = match spec_has_prop_checked(rt, opt_v, "cause") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if present {
      let cv = match get_prop_accessor(rt, opt_v, "cause") {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      set_prop(rt, id, "cause", cv)
      ch20_set_flags(rt, ev, "cause", true, false, true)
    }
  }
  if kind == "AggregateError" {
    let items = match ch20_collect_iterable(rt, arg(args, 0)) {
      Ok(xs) => xs
      Err(e) => return Err(e)
    }
    set_prop(rt, id, "errors", make_array(rt, items))
    // 20.5.8.1: CreateDataPropertyOrThrow + non-enumerable attribute
    // record (W=true, E=false, C=true).
    ch20_set_flags(rt, VObj(id), "errors", true, false, true)
  }
  Ok(ev)
}

///|
fn ch20_error_method(
  rt : RT,
  this_v : Value,
  m : String,
  _args : Array[Value],
) -> Result[Value, Flow] {
  if m == "toString" {
    // 20.5.3.4 Error.prototype.toString.
    // 20.5.3.4 step 2: Type(O) is not Object -> TypeError.
    if ch27_is_object(this_v) == false {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Error.prototype.toString called on incompatible receiver",
          ),
        ),
      )
    }
    // steps 3-6: Get then ? ToString; only undefined gets the default.
    // to_string_checked propagates Symbol TypeErrors and abrupt ToPrimitive.
    let nmv = match get_value_slot(rt, this_v, "name") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let nm = if nmv is VUndefined {
      "Error"
    } else {
      match to_string_checked(nmv, rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    }
    let msgv = match get_value_slot(rt, this_v, "message") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let msg = if msgv is VUndefined {
      ""
    } else {
      match to_string_checked(msgv, rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    }
    if nm == "" {
      return Ok(VStr(msg))
    }
    if msg == "" {
      return Ok(VStr(nm))
    }
    return Ok(VStr(nm + ": " + msg))
  }
  not_impl(rt, "Error.prototype." + m)
}

// ---------------------------------------------------------------------------
// Clause 20 entry points.

///|
fn call_ch20(
  rt : RT,
  this_v : Value,
  name : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if name == "Error.isError" {
    // ES2026 Error.isError: true only for an object carrying the
    // [[ErrorData]] internal slot (modelled by the "Error" object kind),
    // NOT for an object merely inheriting from Error.prototype or a Proxy.
    return Ok(
      VBool(
        match arg(args, 0) {
          VObj(id) =>
            id >= 0 && id < rt.objs.length() &&
            rt.objs[id].kind == "Error" &&
            intrinsic_proto_name(rt, id) == ""
          _ => false
        },
      ),
    )
  }
  if name == "Object" {
    return Ok(ch20_to_object_value(rt, arg(args, 0)))
  }
  if name == "Function" {
    return ch20_function_ctor(rt, args)
  }
  if name == "Boolean" {
    return Ok(VBool(to_boolean(arg(args, 0), rt)))
  }
  if name == "Symbol" {
    return ch20_symbol_value(rt, arg(args, 0))
  }
  if name == "Error" ||
    name == "EvalError" ||
    name == "RangeError" ||
    name == "ReferenceError" ||
    name == "SyntaxError" ||
    name == "TypeError" ||
    name == "URIError" ||
    name == "AggregateError" {
    return ch20_error_ctor(rt, name, args)
  }
  if slice_str(name, 0, 17) == "Object.prototype." {
    return call_object_method(
      rt,
      this_v,
      slice_str(name, 17, name.length()),
      args,
    )
  }
  if slice_str(name, 0, 7) == "Object." {
    return call_object_method(
      rt,
      this_v,
      slice_str(name, 7, name.length()),
      args,
    )
  }
  if slice_str(name, 0, 19) == "Function.prototype." {
    return call_function_method(
      rt,
      this_v,
      slice_str(name, 19, name.length()),
      args,
    )
  }
  if slice_str(name, 0, 9) == "Function." {
    return call_function_method(
      rt,
      this_v,
      slice_str(name, 9, name.length()),
      args,
    )
  }
  if slice_str(name, 0, 17) == "Symbol.prototype." {
    return ch20_symbol_proto_method(
      rt,
      this_v,
      slice_str(name, 17, name.length()),
      args,
    )
  }
  if slice_str(name, 0, 7) == "Symbol." {
    return call_symbol_static(rt, slice_str(name, 7, name.length()), args)
  }
  if slice_str(name, 0, 18) == "Boolean.prototype." {
    return ch20_boolean_method(rt, this_v, slice_str(name, 18, name.length()))
  }
  let ek : Array[String] = [
    "Error.prototype.", "EvalError.prototype.", "RangeError.prototype.", "ReferenceError.prototype.",
    "SyntaxError.prototype.", "TypeError.prototype.", "URIError.prototype.", "AggregateError.prototype.",
  ]
  let mut ei = 0
  while ei < ek.length() {
    if slice_str(name, 0, ek[ei].length()) == ek[ei] {
      return ch20_error_method(
        rt,
        this_v,
        slice_str(name, ek[ei].length(), name.length()),
        args,
      )
    }
    ei = ei + 1
  }
  not_impl(rt, name)
}

///|
fn new_ch20(rt : RT, name : String, args : Array[Value]) -> Result[Value, Flow] {
  if name == "Object" {
    return Ok(ch20_to_object_value(rt, arg(args, 0)))
  }
  if name == "Function" {
    return ch20_function_ctor(rt, args)
  }
  if name == "Boolean" {
    // 20.3.1.1 new Boolean ( value ): a wrapper whose primitive lives in the
    // hidden elems slot (elems is invisible for non-indexed kinds).
    let b = to_boolean(arg(args, 0), rt)
    let id = new_obj(rt, "Boolean", proto_of(rt, "Boolean"))
    rt.objs[id].elems.push(VBool(b))
    return Ok(VObj(id))
  }
  if name == "Symbol" {
    // 20.4.1.1: Symbol is not a constructor.
    return Err(
      FThrow(error_obj(rt, "TypeError", "Symbol is not a constructor")),
    )
  }
  if name == "Error" ||
    name == "EvalError" ||
    name == "RangeError" ||
    name == "ReferenceError" ||
    name == "SyntaxError" ||
    name == "TypeError" ||
    name == "URIError" ||
    name == "AggregateError" {
    return ch20_error_ctor(rt, name, args)
  }
  not_impl(rt, name)
}

///|
/// 20.1 Object / 20.2 Function / 20.3 Boolean / 20.4 Symbol / 20.5 Error.
fn init_ch20(rt : RT) -> Unit {
  // ---- 20.1.3 Object.prototype ----
  let op = proto_of(rt, "Object")
  def(rt, op, "hasOwnProperty", "Object.prototype.hasOwnProperty")
  def(rt, op, "isPrototypeOf", "Object.prototype.isPrototypeOf")
  def(rt, op, "propertyIsEnumerable", "Object.prototype.propertyIsEnumerable")
  def(rt, op, "toLocaleString", "Object.prototype.toLocaleString")
  def(rt, op, "toString", "Object.prototype.toString")
  def(rt, op, "valueOf", "Object.prototype.valueOf")
  // B.2.2: the five legacy accessor intrinsics. They were present in the
  // clause-17 declaration table but had no dispatch body, so every
  // Object.prototype.__* fixture failed with "is not a function".
  def(rt, op, "__defineGetter__", "Object.prototype.__defineGetter__")
  def(rt, op, "__defineSetter__", "Object.prototype.__defineSetter__")
  def(rt, op, "__lookupGetter__", "Object.prototype.__lookupGetter__")
  def(rt, op, "__lookupSetter__", "Object.prototype.__lookupSetter__")
  anxb_install_proto_accessor(rt, op)

  // ---- 20.1.2 Object constructor + statics ----
  let object_ctor = make_native_func(rt, "Object", "Object", "Object")
  let oid = func_id_of(object_ctor)
  set_func_prop(rt, oid, "length", VNum(1.0))
  set_prop(rt, op, "constructor", object_ctor)
  let os : Array[String] = [
    "assign", "create", "defineProperties", "defineProperty", "entries", "freeze",
    "fromEntries", "getOwnPropertyDescriptor", "getOwnPropertyDescriptors", "getOwnPropertyNames",
    "getOwnPropertySymbols", "getPrototypeOf", "groupBy", "hasOwn", "is", "isExtensible",
    "isFrozen", "isSealed", "keys", "preventExtensions", "seal", "setPrototypeOf",
    "values",
  ]
  let mut oi = 0
  while oi < os.length() {
    set_func_prop(rt, oid, os[oi], VNative("Object." + os[oi]))
    oi = oi + 1
  }
  set_global(rt, "Object", object_ctor)

  // ---- 20.2 Function ----
  let func_ctor = make_native_func(rt, "Function", "Function", "Function")
  let fid2 = func_id_of(func_ctor)
  set_func_prop(rt, fid2, "length", VNum(1.0))
  let fp = proto_of(rt, "Function")
  // 20.2.4: %Function.prototype% is itself an anonymous built-in
  // function: own `length` (0) then `name` ("") in that ORDER, both
  // non-writable, non-enumerable, configurable. getOwnPropertyNames
  // must see lengthIndex + 1 == nameIndex (property-order.js).
  set_prop(rt, fp, "length", VNum(0.0))
  ch20_set_flags(rt, VObj(fp), "length", false, false, true)
  set_prop(rt, fp, "name", VStr(""))
  ch20_set_flags(rt, VObj(fp), "name", false, false, true)
  set_prop(rt, fp, "constructor", func_ctor)
  def(rt, fp, "apply", "Function.prototype.apply")
  def(rt, fp, "bind", "Function.prototype.bind")
  def(rt, fp, "call", "Function.prototype.call")
  def(rt, fp, "toString", "Function.prototype.toString")
  // 20.2.4.3 Function.prototype[@@hasInstance]. Non-writable,
  // non-enumerable, non-configurable (prop-desc.js).
  let hi_key = to_property_key(VSymbol("Symbol.hasInstance"), rt)
  set_prop(rt, fp, hi_key, VNative("Function.prototype[Symbol.hasInstance]"))
  ch20_set_flags(rt, VObj(fp), hi_key, false, false, false)
  // 20.2.4.1/2: caller / arguments share the SAME %ThrowTypeError% for
  // both getter and setter; non-enumerable, CONFIGURABLE.
  let tte = rt.throw_type_error[0]
  define_accessor(rt, fp, "caller", tte, tte)
  ch20_set_flags(rt, VObj(fp), "caller", false, false, true)
  define_accessor(rt, fp, "arguments", tte, tte)
  ch20_set_flags(rt, VObj(fp), "arguments", false, false, true)
  set_global(rt, "Function", func_ctor)

  // ---- 20.3 Boolean ----
  let bool_ctor = make_native_func(rt, "Boolean", "Boolean", "Boolean")
  set_func_prop(rt, func_id_of(bool_ctor), "length", VNum(1.0))
  let bp = proto_of(rt, "Boolean")
  set_prop(rt, bp, "constructor", bool_ctor)
  def(rt, bp, "toString", "Boolean.prototype.toString")
  def(rt, bp, "valueOf", "Boolean.prototype.valueOf")
  set_global(rt, "Boolean", bool_ctor)

  // ---- 20.4 Symbol ----
  let symbol_ctor = make_native_func(rt, "Symbol", "Symbol", "Symbol")
  let syid = func_id_of(symbol_ctor)
  // 20.4.2 well-known symbols: their descriptive Strings are exactly
  // "Symbol.<name>" per 20.4.2's table.
  let wk : Array[String] = [
    "asyncDispose", "asyncIterator", "dispose", "hasInstance", "isConcatSpreadable",
    "iterator", "match", "matchAll", "replace", "search", "species", "split", "toPrimitive",
    "toStringTag", "unscopables",
  ]
  let mut wi = 0
  while wi < wk.length() {
    set_func_prop(rt, syid, wk[wi], VSymbol("Symbol." + wk[wi]))
    // 20.4.2: well-known symbol properties are non-writable,
    // non-enumerable, non-configurable. Without this record
    // verifyProperty(Symbol, 'hasInstance', {...}) sees the default 111.
    ch20_set_flags(rt, VFunc(syid), wk[wi], false, false, false)
    wi = wi + 1
  }
  set_func_prop(rt, syid, "for", VNative("Symbol.for"))
  set_func_prop(rt, syid, "keyFor", VNative("Symbol.keyFor"))
  let sp = proto_of(rt, "Symbol")
  // 20.4.3.4 Symbol.prototype[@@toStringTag] = "Symbol"
  // (Lumen primitives.rs:463). Deleting it makes
  // Object.prototype.toString.call(Symbol('d')) report "[object Object]".
  let stag = to_property_key(VSymbol("Symbol.toStringTag"), rt)
  set_prop(rt, sp, stag, VStr("Symbol"))
  ch20_set_flags(rt, VObj(sp), stag, false, false, true)
  set_prop(rt, sp, "constructor", symbol_ctor)
  def(rt, sp, "toString", "Symbol.prototype.toString")
  def(rt, sp, "valueOf", "Symbol.prototype.valueOf")
  // 20.4.3.1: an accessor getter, NOT a method. def() installed it as
  // a data property, so `symbol.description` returned the function
  // object itself (description.js).
  def_getter(rt, sp, "description", "Symbol.prototype.description")
  def(
    rt,
    sp,
    to_property_key(VSymbol("Symbol.toPrimitive"), rt),
    "Symbol.prototype.toPrimitive",
  )
  // Clause 17: @@well-known-symbol method properties are W=false.
  ch20_set_flags(
    rt,
    VObj(sp),
    to_property_key(VSymbol("Symbol.toPrimitive"), rt),
    false,
    false,
    true,
  )
  set_global(rt, "Symbol", symbol_ctor)

  // 20.4.2.1's global symbol registry (hidden from every JS path).
  let reg = new_obj(rt, "SymbolRegistry", -1)
  set_proto(rt, "SymbolRegistry", reg)

  // ---- 20.5 Error family ----
  let ek : Array[String] = [
    "Error", "EvalError", "RangeError", "ReferenceError", "SyntaxError", "TypeError",
    "URIError", "AggregateError",
  ]
  let mut ei = 0
  let mut error_ctor = VUndefined
  while ei < ek.length() {
    let c = make_native_func(rt, ek[ei], ek[ei], ek[ei])
    // 20.5.8.1: AggregateError(errors, message, options) has length 2.
    // The old unconditional 1.0 overwrote make_native_func's
    // table-derived value (AggregateError/length.js).
    set_func_prop(rt, func_id_of(c), "length", VNum(builtin_length_of(ek[ei])))
    // 20.5.x: every NativeError / AggregateError constructor's
    // [[Prototype]] is %Error% itself, not %Function.prototype%.
    // func_prototypes is the projection table consulted by
    // spec_get_prototype_of for VFunc values.
    if ei == 0 {
      error_ctor = c
    } else {
      rt.func_prototypes[func_id_of(c)] = error_ctor
    }
    let pid = proto_of(rt, ek[ei])
    // 20.5.2/20.5.3.x: name and message live on the prototype; instances get
    // their own copies from error_obj.
    set_prop(rt, pid, "name", VStr(ek[ei]))
    // 20.5.6.2 / 20.5.7.2: the prototype's own `name` is
    // W=true E=false C=true. Without the attribute record
    // ch20_flags_of returns the ordinary "111" default and
    // verifyProperty(*.prototype, "name", ...) reports
    // "name descriptor should not be enumerable".
    ch20_set_flags(rt, VObj(pid), "name", true, false, true)
    set_prop(rt, pid, "message", VStr(""))
    // 20.5.6.3 / 20.5.7.3: `message` is likewise W=true E=false C=true.
    ch20_set_flags(rt, VObj(pid), "message", true, false, true)
    set_prop(rt, pid, "constructor", c)
    if ei == 0 {
      def(rt, pid, "toString", "Error.prototype.toString")
      set_method(rt, c, "isError", "Error.isError")
    }
    set_global(rt, ek[ei], c)
    ei = ei + 1
  }

  // ---- ShadowRealm (ES2026) ----
  // intrinsic_attrs.mbt already declares the constructor and both prototype
  // methods; connect them to a real proto object and global binding.
  let sr_ctor = make_native_func(
    rt, "ShadowRealm", "ShadowRealm", "ShadowRealm",
  )
  let srp = proto_of(rt, "ShadowRealm")
  set_prop(rt, srp, "constructor", sr_ctor)
  def(rt, srp, "evaluate", "ShadowRealm.prototype.evaluate")
  def(rt, srp, "importValue", "ShadowRealm.prototype.importValue")
  set_global(rt, "ShadowRealm", sr_ctor)
}
