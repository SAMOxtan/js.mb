fn call_object_method(rt : RT, this_v : Value, m : String, args : Array[Value]) -> Result[Value, Flow] {
  if m == "keys" || m == "values" || m == "entries" || m == "getOwnPropertyNames" {
    let target = arg(args, 0)
    let ks = spec_own_property_keys(rt, target)
    let out : Array[Value] = []
    let mut i = 0
    while i < ks.length() {
      // 10.4.2 / 10.4.3: "length" is non-enumerable on arrays and strings.
      if ks[i] == "length" && m != "getOwnPropertyNames" {
        i = i + 1
        continue
      }
      if m == "keys" || m == "getOwnPropertyNames" { out.push(VStr(ks[i])) }
      else if m == "values" { out.push(get_value_prop(rt, target, ks[i])) }
      else {
        let pair : Array[Value] = [VStr(ks[i]), get_value_prop(rt, target, ks[i])]
        out.push(make_array(rt, pair))
      }
      i = i + 1
    }
    return Ok(make_array(rt, out))
  }
  if m == "hasOwn" || m == "hasOwnProperty" {
    let target = if m == "hasOwn" { arg(args, 0) } else { this_v }
    let key = to_string(if m == "hasOwn" { arg(args, 1) } else { arg(args, 0) }, rt)
    // 7.3.12 HasOwnProperty (own properties only, not the prototype chain).
    return Ok(VBool(spec_has_own_prop(rt, target, key)))
  }
  if m == "is" {
    // 7.2.9 SameValue.
    return Ok(VBool(spec_same_value(arg(args, 0), arg(args, 1))))
  }
  if m == "isExtensible" {
    // 10.1.3 OrdinaryIsExtensible.
    return Ok(VBool(spec_is_extensible(rt, arg(args, 0))))
  }
  if m == "preventExtensions" {
    // 10.1.4 OrdinaryPreventExtensions.
    let _ = spec_prevent_extensions(rt, arg(args, 0))
    return Ok(arg(args, 0))
  }
  if m == "assign" {
    let target = arg(args, 0)
    let mut i = 1
    while i < args.length() {
      let sid = obj_id_of(args[i])
      if sid >= 0 {
        let ks = own_keys(rt, sid)
        let mut j = 0
        while j < ks.length() {
          set_value_prop(rt, target, ks[j], get_prop(rt, sid, ks[j]))
          j = j + 1
        }
      }
      i = i + 1
    }
    return Ok(target)
  }
  if m == "create" {
    let pid = obj_id_of(arg(args, 0))
    let nid = new_obj(rt, "Object", pid)
    return Ok(VObj(nid))
  }
  if m == "getPrototypeOf" {
    // 10.1.1 OrdinaryGetPrototypeOf.
    return Ok(spec_get_prototype_of(rt, arg(args, 0)))
  }
  if m == "setPrototypeOf" {
    // 10.1.2 OrdinarySetPrototypeOf.
    if spec_set_prototype_of(rt, arg(args, 0), arg(args, 1)) == false {
      return Err(FThrow(error_obj(rt, "TypeError", "Cannot set prototype")))
    }
    return Ok(arg(args, 0))
  }
  if m == "freeze" { return Ok(arg(args, 0)) }
  if m == "toString" {
    let target = if obj_id_of(this_v) >= 0 { this_v } else { arg(args, 0) }
    return Ok(VStr("[object " + to_string(target, rt) + "]"))
  }
  if m == "valueOf" { return Ok(this_v) }
  if m == "isPrototypeOf" {
    return Ok(VBool(false))
  }
  if m == "defineProperty" { return Ok(arg(args, 0)) }
  not_impl(rt, "Object." + m)
}


fn call_function_method(rt : RT, this_v : Value, m : String, args : Array[Value]) -> Result[Value, Flow] {
  if m == "call" {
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
    let t = arg(args, 0)
    let rest = array_elems(rt, arg(args, 1))
    return call_value(rt, t, this_v, rest)
  }
  if m == "bind" {
    let t = arg(args, 0)
    match this_v {
      VFunc(fid) => {
        let f = rt.funcs[fid]
        let bound = make_func(rt, f.name, f.params, f.body, f.env, false, f.is_async, t, f.native)
        return Ok(bound)
      }
      _ => return Ok(this_v)
    }
  }
  if m == "toString" { return Ok(VStr("function")) }
  not_impl(rt, "Function.prototype." + m)
}


fn call_symbol_static(rt : RT, m : String, args : Array[Value]) -> Result[Value, Flow] {
  if m == "for" { return Ok(VSymbol(to_string(arg(args, 0), rt))) }
  not_impl(rt, "Symbol." + m)
}


// ---------------------------------------------------------------------------
// Clause 20 entry points (Object / Function / Boolean / Symbol / Error family).

fn ch20_error_method(rt : RT, this_v : Value, m : String, args : Array[Value]) -> Result[Value, Flow] {
  let _ = args
  if m == "toString" {
    let nm = match get_value_prop(rt, this_v, "name") { VStr(s) => s; _ => "Error" }
    let msg = match get_value_prop(rt, this_v, "message") { VStr(s) => s; _ => "" }
    if msg == "" { return Ok(VStr(nm)) }
    return Ok(VStr(nm + ": " + msg))
  }
  if m == "valueOf" { return Ok(this_v) }
  not_impl(rt, "Error.prototype." + m)
}

fn call_ch20(rt : RT, this_v : Value, name : String, args : Array[Value]) -> Result[Value, Flow] {
  if name == "Object" {
    let v = arg(args, 0)
    match v {
      VObj(_) | VFunc(_) | VNative(_) => return Ok(v)
      _ => return Ok(VObj(new_obj(rt, "Object", proto_of(rt, "Object"))))
    }
  }
  if name == "Function" { return new_ch20(rt, "Function", args) }
  if name == "Boolean" { return Ok(VBool(to_boolean(arg(args, 0), rt))) }
  if name == "Symbol" { return Ok(VSymbol(to_string(arg(args, 0), rt))) }
  if name == "Error" || name == "EvalError" || name == "RangeError" ||
     name == "ReferenceError" || name == "SyntaxError" || name == "TypeError" ||
     name == "URIError" || name == "AggregateError" {
    return Ok(error_obj(rt, name, to_string(arg(args, 0), rt)))
  }
  if slice_str(name, 0, 17) == "Object.prototype." {
    return call_object_method(rt, this_v, slice_str(name, 17, name.length()), args)
  }
  if slice_str(name, 0, 7) == "Object." {
    return call_object_method(rt, this_v, slice_str(name, 7, name.length()), args)
  }
  if slice_str(name, 0, 19) == "Function.prototype." {
    return call_function_method(rt, this_v, slice_str(name, 19, name.length()), args)
  }
  if slice_str(name, 0, 9) == "Function." {
    return call_function_method(rt, this_v, slice_str(name, 9, name.length()), args)
  }
  if slice_str(name, 0, 7) == "Symbol." {
    return call_symbol_static(rt, slice_str(name, 7, name.length()), args)
  }
  if name == "Boolean.prototype.toString" {
    return Ok(VStr(to_string(this_v, rt)))
  }
  if name == "Boolean.prototype.valueOf" { return Ok(this_v) }
  let ek : Array[String] = [
    "Error.prototype.", "EvalError.prototype.", "RangeError.prototype.",
    "ReferenceError.prototype.", "SyntaxError.prototype.", "TypeError.prototype.",
    "URIError.prototype.", "AggregateError.prototype.",
  ]
  let mut ei = 0
  while ei < ek.length() {
    if slice_str(name, 0, ek[ei].length()) == ek[ei] {
      return ch20_error_method(rt, this_v, slice_str(name, ek[ei].length(), name.length()), args)
    }
    ei = ei + 1
  }
  not_impl(rt, name)
}

fn new_ch20(rt : RT, name : String, args : Array[Value]) -> Result[Value, Flow] {
  if name == "Object" { return Ok(VObj(new_obj(rt, "Object", proto_of(rt, "Object")))) }
  if name == "Function" { return Ok(VObj(new_obj(rt, "Function", proto_of(rt, "Function")))) }
  if name == "Boolean" { return Ok(VObj(new_obj(rt, "Boolean", proto_of(rt, "Boolean")))) }
  if name == "Symbol" {
    return Err(FThrow(error_obj(rt, "TypeError", "Symbol is not a constructor")))
  }
  if name == "Error" || name == "EvalError" || name == "RangeError" ||
     name == "ReferenceError" || name == "SyntaxError" || name == "TypeError" ||
     name == "URIError" || name == "AggregateError" {
    return Ok(error_obj(rt, name, to_string(arg(args, 0), rt)))
  }
  not_impl(rt, name)
}

/// 20.1 Object / 20.2 Function / 20.3 Boolean / 20.4 Symbol / 20.5 Error.
fn init_ch20(rt : RT) -> Unit {
  let op = proto_of(rt, "Object")
  let fp = proto_of(rt, "Function")
  def(rt, op, "hasOwnProperty", "Object.prototype.hasOwnProperty")
  def(rt, op, "toString", "Object.prototype.toString")
  def(rt, op, "valueOf", "Object.prototype.valueOf")
  def(rt, op, "isPrototypeOf", "Object.prototype.isPrototypeOf")

  let object_ctor = make_native_func(rt, "Object", "Object", "Object")
  let oid = func_id_of(object_ctor)
  set_func_prop(rt, oid, "keys", VNative("Object.keys"))
  set_func_prop(rt, oid, "values", VNative("Object.values"))
  set_func_prop(rt, oid, "entries", VNative("Object.entries"))
  set_func_prop(rt, oid, "assign", VNative("Object.assign"))
  set_func_prop(rt, oid, "create", VNative("Object.create"))
  set_func_prop(rt, oid, "hasOwn", VNative("Object.hasOwn"))
  set_func_prop(rt, oid, "getPrototypeOf", VNative("Object.getPrototypeOf"))
  set_func_prop(rt, oid, "setPrototypeOf", VNative("Object.setPrototypeOf"))
  set_func_prop(rt, oid, "getOwnPropertyNames", VNative("Object.getOwnPropertyNames"))
  set_func_prop(rt, oid, "is", VNative("Object.is"))
  set_func_prop(rt, oid, "isExtensible", VNative("Object.isExtensible"))
  set_func_prop(rt, oid, "preventExtensions", VNative("Object.preventExtensions"))
  set_func_prop(rt, oid, "freeze", VNative("Object.freeze"))
  set_global(rt, "Object", object_ctor)

  set_global(rt, "Boolean", make_native_func(rt, "Boolean", "Boolean", "Boolean"))
  let func_ctor = make_native_func(rt, "Function", "Function", "Function")
  set_global(rt, "Function", func_ctor)
  def(rt, fp, "call", "Function.prototype.call")
  def(rt, fp, "apply", "Function.prototype.apply")
  def(rt, fp, "bind", "Function.prototype.bind")
  def(rt, fp, "toString", "Function.prototype.toString")

  let symbol_ctor = make_native_func(rt, "Symbol", "Symbol", "Symbol")
  let syid = func_id_of(symbol_ctor)
  set_func_prop(rt, syid, "iterator", VSymbol("Symbol.iterator"))
  set_func_prop(rt, syid, "toStringTag", VSymbol("Symbol.toStringTag"))
  set_func_prop(rt, syid, "for", VNative("Symbol.for"))
  set_global(rt, "Symbol", symbol_ctor)

  let ek : Array[String] = [
    "Error", "TypeError", "RangeError", "SyntaxError", "EvalError",
    "ReferenceError", "URIError", "AggregateError",
  ]
  let mut ei = 0
  while ei < ek.length() {
    let c = make_native_func(rt, ek[ei], ek[ei], ek[ei])
    set_global(rt, ek[ei], c)
    ei = ei + 1
  }
}
