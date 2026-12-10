///|
/// Native function dispatch — pure routing layer.
///
/// Every built-in is registered under a fully-qualified native name
/// ("Array.prototype.push", "Math.abs", "parseInt", "Map", …). This file maps
/// a name to exactly one clause-isolated handler (ECMA-262 17th edition
/// clauses 19–27; clause 28 Reflection has a small local shim). Handler files
/// never import each other; shared operations live in builtins.mbt,
/// spec_ops.mbt and value.mbt.
fn not_impl(rt : RT, name : String) -> Result[Value, Flow] {
  Err(
    FThrow(
      error_obj(rt, "TypeError", "builtin '" + name + "' is not implemented"),
    ),
  )
}

///|
/// Head of a fully-qualified native name: the text before the first ".".
fn native_head(name : String) -> String {
  let mut i = 0
  while i < name.length() {
    if name[i].to_int() == 46 {
      return slice_str(name, 0, i)
    }
    i = i + 1
  }
  name
}

///|
fn call_native(
  rt : RT,
  this_v : Value,
  name : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  let head = native_head(name)
  // 10.2.4 %ThrowTypeError% (): always throws a TypeError. Every strict
  // `arguments.caller` / `.callee` access routes here through the accessor
  // dispatch, so this must be the first check in the routing layer.
  if name == "%ThrowTypeError%" {
    return Err(FThrow(error_obj(rt, "TypeError", "")))
  }
  // Host console facility (not part of ECMA-262).
  if head == "console" {
    return call_console(rt, args)
  }
  // 28.1 Reflect: a narrow shim over the ordinary object internal methods.
  if head == "Reflect" {
    return call_reflect(rt, slice_str(name, 8, name.length()), args)
  }
  // Clause 19: the global object's functions.
  if head == "eval" ||
    head == "parseInt" ||
    head == "parseFloat" ||
    head == "isFinite" ||
    head == "isNaN" ||
    head == "decodeURI" ||
    head == "decodeURIComponent" ||
    head == "encodeURI" ||
    head == "encodeURIComponent" ||
    head == "escape" ||
    head == "unescape" {
    return call_ch19(rt, this_v, name, args)
  }
  // Clause 20: Fundamental Objects.
  if head == "Object" ||
    head == "Function" ||
    head == "Boolean" ||
    head == "Symbol" ||
    head == "Error" ||
    head == "EvalError" ||
    head == "RangeError" ||
    head == "ReferenceError" ||
    head == "SyntaxError" ||
    head == "TypeError" ||
    head == "URIError" ||
    head == "AggregateError" {
    return call_ch20(rt, this_v, name, args)
  }
  // Clause 21: Numbers and Dates.
  if head == "Number" || head == "Math" || head == "BigInt" || head == "Date" {
    return call_ch21(rt, this_v, name, args)
  }
  // Clause 22: Text Processing.
  if head == "String" {
    return call_ch22_text(rt, this_v, name, args)
  }
  if head == "RegExp" {
    return call_ch22_regexp(rt, this_v, name, args)
  }
  // Clause 23: Indexed Collections.
  if head == "Array" ||
    head == "TypedArray" ||
    head == "Int8Array" ||
    head == "Uint8Array" ||
    head == "Uint8ClampedArray" ||
    head == "Int16Array" ||
    head == "Uint16Array" ||
    head == "Int32Array" ||
    head == "Uint32Array" ||
    head == "Float32Array" ||
    head == "Float64Array" ||
    head == "BigInt64Array" ||
    head == "BigUint64Array" {
    return call_ch23(rt, this_v, name, args)
  }
  // Clause 24: Keyed Collections.
  if head == "Map" || head == "Set" || head == "WeakMap" || head == "WeakSet" {
    return call_ch24(rt, this_v, name, args)
  }
  // Clause 25: Structured Data.
  if head == "JSON" ||
    head == "ArrayBuffer" ||
    head == "SharedArrayBuffer" ||
    head == "DataView" ||
    head == "Atomics" {
    return call_ch25(rt, this_v, name, args)
  }
  // Clause 26: Managing Memory.
  if head == "WeakRef" || head == "FinalizationRegistry" {
    return call_ch26(rt, this_v, name, args)
  }
  // Clause 27: Control Abstraction Objects.
  if head == "Promise" ||
    head == "Iterator" ||
    head == "GeneratorFunction" ||
    head == "AsyncFunction" ||
    head == "AsyncGeneratorFunction" {
    return call_ch27(rt, this_v, name, args)
  }
  not_impl(rt, name)
}

///|
/// `new X(...)` for built-in constructors. Names route exactly like call_native.
fn call_native_new(
  rt : RT,
  name : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  let head = native_head(name)
  if head == "Object" ||
    head == "Function" ||
    head == "Boolean" ||
    head == "Symbol" ||
    head == "Error" ||
    head == "EvalError" ||
    head == "RangeError" ||
    head == "ReferenceError" ||
    head == "SyntaxError" ||
    head == "TypeError" ||
    head == "URIError" ||
    head == "AggregateError" {
    return new_ch20(rt, name, args)
  }
  if head == "Number" || head == "BigInt" || head == "Date" {
    return new_ch21(rt, name, args)
  }
  if head == "String" {
    return new_ch22_text(rt, name, args)
  }
  if head == "RegExp" {
    return new_ch22_regexp(rt, name, args)
  }
  if head == "Array" ||
    head == "TypedArray" ||
    head == "Int8Array" ||
    head == "Uint8Array" ||
    head == "Uint8ClampedArray" ||
    head == "Int16Array" ||
    head == "Uint16Array" ||
    head == "Int32Array" ||
    head == "Uint32Array" ||
    head == "Float32Array" ||
    head == "Float64Array" ||
    head == "BigInt64Array" ||
    head == "BigUint64Array" {
    return new_ch23(rt, name, args)
  }
  if head == "Map" || head == "Set" || head == "WeakMap" || head == "WeakSet" {
    return new_ch24(rt, name, args)
  }
  if head == "ArrayBuffer" || head == "SharedArrayBuffer" || head == "DataView" {
    return new_ch25(rt, name, args)
  }
  if head == "WeakRef" || head == "FinalizationRegistry" {
    return new_ch26(rt, name, args)
  }
  if head == "Promise" ||
    head == "Iterator" ||
    head == "GeneratorFunction" ||
    head == "AsyncFunction" ||
    head == "AsyncGeneratorFunction" {
    return new_ch27(rt, name, args)
  }
  not_impl(rt, name)
}

///|
fn call_console(rt : RT, args : Array[Value]) -> Result[Value, Flow] {
  let mut out = ""
  let mut i = 0
  while i < args.length() {
    if i > 0 {
      out = out + " "
    }
    out = out + to_string(args[i], rt)
    i = i + 1
  }
  rt.output.push(out)
  Ok(VUndefined)
}

///|
fn call_reflect(
  rt : RT,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  let target = arg(args, 0)
  let key = to_string(arg(args, 1), rt)
  if m == "get" {
    return Ok(get_value_prop(rt, target, key))
  }
  if m == "set" {
    set_value_prop(rt, target, key, arg(args, 2))
    return Ok(VBool(true))
  }
  if m == "has" {
    return Ok(VBool(has_prop(rt, obj_id_of(target), key)))
  }
  if m == "deleteProperty" {
    return Ok(VBool(delete_prop(rt, obj_id_of(target), key)))
  }
  if m == "ownKeys" {
    let id = obj_id_of(target)
    let ks = if id >= 0 { own_keys(rt, id) } else { [] }
    let out : Array[Value] = []
    let mut i = 0
    while i < ks.length() {
      out.push(VStr(ks[i]))
      i = i + 1
    }
    return Ok(make_array(rt, out))
  }
  not_impl(rt, "Reflect." + m)
}
