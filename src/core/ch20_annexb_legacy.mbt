// ---------------------------------------------------------------------------
// Annex B.2.2: legacy Object.prototype accessors.
//
// These intrinsics are installed on %Object.prototype% but have no clause-20
// dispatch body. The whole family lives in this single algorithm layer:
// ToObject / ToPropertyKey / GetOwnProperty / DefinePropertyOrThrow each go
// through the engine's one checked abstract-operation entry, so coercion
// order and abrupt completions stay observable exactly as the spec requires.

///|
/// B.2.2.x ToPropertyKey ( argument ) with the 7.1.1 abrupt channel.
/// Unlike ToString, a Symbol key survives as the engine's projected key.
fn anxb_to_property_key(rt : RT, v : Value) -> Result[String, Flow] {
  let p = match to_primitive_input(rt, v, "string") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  Ok(to_property_key(p, rt))
}

///|
/// Own accessor field of `o` for `key`: -1 when absent (or when the own
/// property is a data property). Both ordinary objects and function objects
/// carry getters/setters maps, so one helper covers every receiver kind.
fn anxb_own_accessor_field(
  rt : RT,
  o : Value,
  key : String,
  get_field : Bool,
) -> Int32 {
  match o {
    VObj(id) =>
      if id >= 0 && id < rt.objs.length() {
        let rec = rt.objs[id]
        if get_field {
          if rec.getters.contains(key) {
            rec.getters[key]
          } else {
            -1
          }
        } else if rec.setters.contains(key) {
          rec.setters[key]
        } else {
          -1
        }
      } else {
        -1
      }
    VFunc(fid) =>
      if fid >= 0 && fid < rt.funcs.length() {
        let rec = rt.funcs[fid]
        if get_field {
          if rec.getters.contains(key) {
            rec.getters[key]
          } else {
            -1
          }
        } else if rec.setters.contains(key) {
          rec.setters[key]
        } else {
          -1
        }
      } else {
        -1
      }
    _ => -1
  }
}

///|
/// Build a Property Descriptor record object for DefinePropertyOrThrow.
fn anxb_desc_object(
  rt : RT,
  getter : Value,
  setter : Value,
  have_getter : Bool,
  have_setter : Bool,
) -> Value {
  let id = new_obj(rt, "Object", proto_of(rt, "Object"))
  if have_getter {
    set_prop(rt, id, "get", getter)
  }
  if have_setter {
    set_prop(rt, id, "set", setter)
  }
  set_prop(rt, id, "enumerable", VBool(true))
  set_prop(rt, id, "configurable", VBool(true))
  VObj(id)
}

///|
/// B.2.2.1 Object.prototype.__defineGetter__ ( P, getter ) and
/// B.2.2.2 Object.prototype.__defineSetter__ ( P, setter ).
fn anxb_define(
  rt : RT,
  this_v : Value,
  args : Array[Value],
  is_getter : Bool,
) -> Result[Value, Flow] {
  // B.2.2.1 step 1: ToObject(this value) — null / undefined throw first.
  let o = match ch20_require_object(rt, this_v) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // B.2.2.1 step 2 / B.2.2.2 step 2: IsCallable(accessor) is checked
  // BEFORE ToPropertyKey(P), so a non-callable accessor never triggers the
  // key's valueOf / toString (getter-non-callable.js asserts count 0).
  let accessor = arg(args, 1)
  if is_callable(accessor) == false {
    return Err(
      FThrow(
        error_obj(
          rt,
          "TypeError",
          "Object.prototype.__define" +
          (if is_getter { "Getter__" } else { "Setter__" }) +
          ": accessor must be callable",
        ),
      ),
    )
  }
  let key = match anxb_to_property_key(rt, arg(args, 0)) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // step 6: an existing accessor keeps its opposite field; a data property
  // contributes nothing. Only the field being defined is supplied.
  let opposite = anxb_own_accessor_field(rt, o, key, is_getter == false)
  let desc = if is_getter {
    anxb_desc_object(
      rt,
      accessor,
      if opposite >= 0 {
        VFunc(opposite)
      } else {
        VUndefined
      },
      true,
      opposite >= 0,
    )
  } else {
    anxb_desc_object(
      rt,
      if opposite >= 0 {
        VFunc(opposite)
      } else {
        VUndefined
      },
      accessor,
      opposite >= 0,
      true,
    )
  }
  // B.2.2.1 step 5 / B.2.2.2 step 5: ? DefinePropertyOrThrow(O, key,
  // desc) invokes O.[[DefineOwnProperty]], which for a Proxy is 10.5.6
  // and MUST run the defineProperty trap. ch20_define_prop only knows
  // ordinary / TA / Array objects, so define-abrupt.js saw no trap.
  let pid = obj_id_of(o)
  if pid >= 0 && pid < rt.objs.length() && rt.objs[pid].kind == "Proxy" {
    match
      proxy_reflect_trap(rt, pid, "defineProperty", o, key, [
        o,
        proxy_key_value(key),
        desc,
      ]) {
      Ok(Some(v)) =>
        if to_boolean(v, rt) == false {
          return Err(
            FThrow(
              error_obj(
                rt, "TypeError", "Proxy defineProperty trap returned false",
              ),
            ),
          )
        }
      Ok(None) => ()
      Err(e) => return Err(e)
    }
  }
  match ch20_define_prop(rt, o, key, desc, false) {
    Ok(_) => Ok(VUndefined)
    Err(e) => Err(e)
  }
}

///|
/// B.2.2.3 Object.prototype.__lookupGetter__ ( P ) and
/// B.2.2.4 Object.prototype.__lookupSetter__ ( P ): walk [[GetPrototypeOf]]
/// until the first own property, then return the accessor field or undefined.
fn anxb_lookup(
  rt : RT,
  this_v : Value,
  args : Array[Value],
  want_getter : Bool,
) -> Result[Value, Flow] {
  let mut o = match ch20_require_object(rt, this_v) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let key = match anxb_to_property_key(rt, arg(args, 0)) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let mut hops = 0
  while hops < 64 {
    // B.2.2.1.x: ? O.[[GetOwnProperty]](P). A Proxy trap that throws
    // must propagate (lookup-own-get-err / lookup-proto-get-err).
    match o {
      VObj(id) =>
        if id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "Proxy" {
          let _ = match
            call_object_method(rt, o, "getOwnPropertyDescriptor", [o, VStr(key)]) {
            Ok(_) => ()
            Err(e) => return Err(e)
          }
        }
      _ => ()
    }
    let is_accessor = anxb_own_accessor_field(rt, o, key, true) >= 0 ||
      anxb_own_accessor_field(rt, o, key, false) >= 0
    if spec_has_own_prop(rt, o, key) {
      if is_accessor {
        let fid = anxb_own_accessor_field(rt, o, key, want_getter)
        if fid >= 0 {
          return Ok(VFunc(fid))
        }
      }
      return Ok(VUndefined)
    }
    // B.2.2.1.x: ? O.[[GetPrototypeOf]]() — Proxy trap channel.
    o = match o {
      VObj(id) =>
        if id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "Proxy" {
          match call_object_method(rt, o, "getPrototypeOf", [o]) {
            Ok(x) => x
            Err(e) => return Err(e)
          }
        } else {
          spec_get_prototype_of(rt, o)
        }
      _ => spec_get_prototype_of(rt, o)
    }
    if o is VNull {
      return Ok(VUndefined)
    }
    hops = hops + 1
  }
  Ok(VUndefined)
}

///|
/// B.2.2.1.1 get Object.prototype.__proto__.
fn anxb_proto_get(rt : RT, this_v : Value) -> Result[Value, Flow] {
  let o = match ch20_require_object(rt, this_v) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // B.2.2.1.1 step 2: `Return ? O.[[GetPrototypeOf]]()`. A Proxy
  // receiver must go through the 10.5.1 trap (and its essential
  // invariants), exactly as anxb_lookup's prototype-chain loop and
  // jillclimb view_reflect::Method::GetPrototypeOf already do.
  // Reading the arena proto slot here silently skipped the trap, so
  // get-abrupt.js saw no Test262Error at all.
  match o {
    VObj(id) =>
      if id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "Proxy" {
        return call_object_method(rt, o, "getPrototypeOf", [o])
      }
    _ => ()
  }
  Ok(spec_get_prototype_of(rt, o))
}

///|
/// B.2.2.1.2 set Object.prototype.__proto__ ( proto ). Non-object values
/// and non-object/non-null prototypes are silent no-ops; a cycle or a
/// non-extensible receiver raises TypeError (Throw = true).
fn anxb_proto_set(
  rt : RT,
  this_v : Value,
  proto : Value,
) -> Result[Value, Flow] {
  if is_nullish(this_v) {
    return Err(
      FThrow(error_obj(rt, "TypeError", "__proto__ setter requires an object")),
    )
  }
  match this_v {
    VObj(_) | VFunc(_) => ()
    _ => return Ok(VUndefined)
  }
  match proto {
    VObj(_) | VNull => ()
    _ => return Ok(VUndefined)
  }
  let ok = match this_v {
    VObj(id) if id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "Proxy" =>
      match proxy_set_prototype_of(rt, id, proto) {
        Ok(b) => b
        Err(e) => return Err(e)
      }
    _ => spec_set_prototype_of(rt, this_v, proto)
  }
  if ok == false {
    return Err(
      FThrow(
        error_obj(rt, "TypeError", "__proto__ cycle or non-extensible object"),
      ),
    )
  }
  Ok(VUndefined)
}

///|
/// Install the accessor pair for `__proto__`. The getter and setter are real
/// built-in function objects with the clause-17 name/length attributes, so
/// Object.getOwnPropertyDescriptor(%Object.prototype%, "__proto__") is
/// shaped exactly like any other built-in accessor.
fn anxb_install_proto_accessor(rt : RT, op : Int32) -> Unit {
  let g = make_func(
    rt,
    "get __proto__",
    [],
    [],
    0,
    false,
    false,
    VUndefined,
    "Object.prototype.get __proto__",
  )
  let s = make_func(
    rt,
    "set __proto__",
    [],
    [],
    0,
    false,
    false,
    VUndefined,
    "Object.prototype.set __proto__",
  )
  let gid = func_id_of(g)
  let sid = func_id_of(s)
  set_func_prop(rt, gid, "name", VStr("get __proto__"))
  set_func_prop(rt, sid, "name", VStr("set __proto__"))
  set_func_prop(rt, gid, "length", VNum(0.0))
  set_func_prop(rt, sid, "length", VNum(1.0))
  ch20_set_flags(rt, VFunc(gid), "name", false, false, true)
  ch20_set_flags(rt, VFunc(gid), "length", false, false, true)
  ch20_set_flags(rt, VFunc(sid), "name", false, false, true)
  ch20_set_flags(rt, VFunc(sid), "length", false, false, true)
  define_accessor(rt, op, "__proto__", gid, sid)
  ch20_set_flags(rt, VObj(op), "__proto__", false, false, true)
}
