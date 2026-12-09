/// Built-in intrinsics: prototypes, global constructors and native dispatch.
/// No third-party packages are used; all collection/string helpers are local.

fn make_func(
  rt : RT,
  name : String,
  params : Array[Param],
  body : Array[Stmt],
  env : Int,
  is_arrow : Bool,
  is_async : Bool,
  bound_this : Value,
  native : String,
) -> Value {
  let props : Map[String, Value] = Map::from_array([])
  let f : Func = {
    name: name,
    params: params,
    body: body,
    env: env,
    is_arrow: is_arrow,
    is_async: is_async,
    is_generator: false,
    bound_this: [bound_this],
    native: native,
    props: props,
    keys: [],
  }
  let id = new_func(rt, f)
  // ECMAScript: every non-arrow user function gets a .prototype object whose
  // objects created by `new` inherit from. Native constructors set their own.
  if is_arrow == false && native.length() == 0 {
    let pid = new_obj(rt, "Object", proto_of(rt, "Object"))
    set_func_prop(rt, id, "prototype", VObj(pid))
    set_prop(rt, pid, "constructor", VFunc(id))
  }
  VFunc(id)
}

fn func_id_of(v : Value) -> Int {
  match v {
    VFunc(i) => i
    _ => -1
  }
}

fn make_native_func(rt : RT, name : String, native : String, proto_name : String) -> Value {
  let v = make_func(rt, name, [], [], 0, false, false, VUndefined, native)
  let fid = func_id_of(v)
  set_func_prop(rt, fid, "name", VStr(name))
  set_func_prop(rt, fid, "length", VNum(0.0))
  let pid = proto_of(rt, proto_name)
  if pid >= 0 { set_func_prop(rt, fid, "prototype", VObj(pid)) }
  v
}

fn def(rt : RT, id : Int, key : String, native : String) -> Unit {
  set_prop(rt, id, key, VNative(native))
}

fn set_global(rt : RT, key : String, v : Value) -> Unit {
  rt.envs[0].vars[key] = v
  let g = rt.global[0]
  if g >= 0 { set_prop(rt, g, key, v) }
}

fn arg(args : Array[Value], i : Int) -> Value {
  if i >= 0 && i < args.length() { args[i] } else { VUndefined }
}

fn make_array(rt : RT, elems : Array[Value]) -> Value {
  let id = new_obj(rt, "Array", proto_of(rt, "Array"))
  let mut i = 0
  while i < elems.length() {
    rt.objs[id].elems.push(elems[i])
    i = i + 1
  }
  VObj(id)
}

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

fn error_obj(rt : RT, kind : String, msg : String) -> Value {
  // 20.5.1.1 Error: the instance takes the prototype of its error type when
  // one is registered, so `new TypeError() instanceof TypeError` holds.
  let mut p = proto_of(rt, "Error")
  let kp = proto_of(rt, kind)
  if kp >= 0 { p = kp }
  let id = new_obj(rt, "Error", p)
  set_prop(rt, id, "message", VStr(msg))
  set_prop(rt, id, "name", VStr(kind))
  VObj(id)
}

fn make_promise(rt : RT, v : Value) -> Value {
  let id = new_obj(rt, "Promise", proto_of(rt, "Promise"))
  set_prop(rt, id, "_state", VStr("fulfilled"))
  set_prop(rt, id, "_value", v)
  VObj(id)
}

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

fn str_contains(hay : String, needle : String) -> Bool {
  if needle.length() == 0 { return true }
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
    if ok { return true }
    i = i + 1
  }
  false
}

fn str_index_of(hay : String, needle : String, from : Int) -> Int {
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
    if ok { return i }
    i = i + 1
  }
  -1
}

fn to_upper(s : String) -> String {
  let mut out = ""
  let mut i = 0
  while i < s.length() {
    let c = s[i].to_int()
    if c >= 97 && c <= 122 { out = out + char_of(c - 32) } else { out = out + char_of(c) }
    i = i + 1
  }
  out
}

fn to_lower(s : String) -> String {
  let mut out = ""
  let mut i = 0
  while i < s.length() {
    let c = s[i].to_int()
    if c >= 65 && c <= 90 { out = out + char_of(c + 32) } else { out = out + char_of(c) }
    i = i + 1
  }
  out
}

fn trim_str(s : String) -> String {
  let mut a = 0
  let mut b = s.length()
  while a < b {
    let c = s[a].to_int()
    if c == 32 || c == 9 || c == 10 || c == 13 { a = a + 1 } else { break }
  }
  while b > a {
    let c = s[b - 1].to_int()
    if c == 32 || c == 9 || c == 10 || c == 13 { b = b - 1 } else { break }
  }
  slice_str(s, a, b)
}

fn split_str(s : String, sep : String) -> Array[String] {
  let out : Array[String] = []
  if sep.length() == 0 {
    let mut i = 0
    while i < s.length() {
      out.push(slice_str(s, i, i + 1))
      i = i + 1
    }
    return out
  }
  let mut start = 0
  let mut i = 0
  while i + sep.length() <= s.length() {
    let mut j = 0
    let mut ok = true
    while j < sep.length() {
      if s[i + j] != sep[j] {
        ok = false
        break
      }
      j = j + 1
    }
    if ok {
      out.push(slice_str(s, start, i))
      i = i + sep.length()
      start = i
    } else {
      i = i + 1
    }
  }
  out.push(slice_str(s, start, s.length()))
  out
}

fn repeat_str(s : String, n : Int) -> String {
  let mut out = ""
  let mut i = 0
  while i < n {
    out = out + s
    i = i + 1
  }
  out
}

fn json_escape(s : String) -> String {
  let mut out = ""
  let mut i = 0
  while i < s.length() {
    let c = s[i].to_int()
    if c == 34 { out = out + "\\\"" }
    else if c == 92 { out = out + "\\\\" }
    else if c == 10 { out = out + "\\n" }
    else if c == 13 { out = out + "\\r" }
    else if c == 9 { out = out + "\\t" }
    else if c < 32 { out = out + " " }
    else { out = out + char_of(c) }
    i = i + 1
  }
  out
}

fn json_stringify(rt : RT, v : Value, depth : Int) -> String {
  if depth > 32 { return "null" }
  match v {
    VUndefined | VFunc(_) | VNative(_) | VSymbol(_) => "null"
    VNull => "null"
    VBool(b) => if b { "true" } else { "false" }
    VNum(d) => if is_nan(d) || d > 1.0e308 || d < -1.0e308 { "null" } else { format_num(d) }
    VBigInt(s) => s
    VStr(s) => "\"" + json_escape(s) + "\""
    VObj(id) => {
      if id < 0 || id >= rt.objs.length() { return "null" }
      let o = rt.objs[id]
      if o.kind == "Array" {
        let mut out = "["
        let mut i = 0
        while i < o.elems.length() {
          if i > 0 { out = out + "," }
          out = out + json_stringify(rt, o.elems[i], depth + 1)
          i = i + 1
        }
        out + "]"
      } else {
        let mut out = "{"
        let ks = own_keys(rt, id)
        let mut first = true
        let mut j = 0
        while j < ks.length() {
          let k = ks[j]
          let val = get_prop(rt, id, k)
          match val {
            VUndefined | VFunc(_) | VNative(_) | VSymbol(_) => ()
            _ => {
              if first == false { out = out + "," }
              first = false
              out = out + "\"" + json_escape(k) + "\":" + json_stringify(rt, val, depth + 1)
            }
          }
          j = j + 1
        }
        out + "}"
      }
    }
  }
}

fn sqrt_d(d : Double) -> Double {
  if d < 0.0 { return nan() }
  if d == 0.0 { return 0.0 }
  let mut x = d
  let mut i = 0
  while i < 60 {
    x = (x + d / x) / 2.0
    i = i + 1
  }
  x
}

fn pow_d(a : Double, b : Double) -> Double {
  if is_nan(a) || is_nan(b) { return nan() }
  if b == 0.0 { return 1.0 }
  if b < 0.0 { return 1.0 / pow_d(a, -b) }
  let mut r = 1.0
  let mut e = b
  while e >= 1.0 {
    r = r * a
    e = e - 1.0
  }
  r
}

fn abs_d(d : Double) -> Double {
  if d < 0.0 { -d } else { d }
}

fn floor_d(d : Double) -> Double {
  let i = d.to_int64()
  let f = i.to_double()
  if d < f { f - 1.0 } else { f }
}

fn ceil_d(d : Double) -> Double {
  let i = d.to_int64()
  let f = i.to_double()
  if d > f { f + 1.0 } else { f }
}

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
    "EvalError", "RangeError", "ReferenceError", "SyntaxError", "TypeError",
    "URIError", "AggregateError",
  ]
  let mut ei = 0
  while ei < ek.length() {
    let p = new_obj(rt, ek[ei], ep)
    set_proto(rt, ek[ei], p)
    ei = ei + 1
  }

  // Ordinary prototypes chained to Object.prototype.
  let simple : Array[String] = [
    "Array", "String", "Number", "Boolean", "Function", "BigInt", "Symbol",
    "Date", "RegExp", "Map", "Set", "WeakMap", "WeakSet", "WeakRef",
    "FinalizationRegistry", "Promise", "ArrayBuffer", "SharedArrayBuffer",
    "DataView", "Iterator", "GeneratorFunction", "AsyncFunction",
    "AsyncGeneratorFunction",
  ]
  let mut si = 0
  while si < simple.length() {
    let p = new_obj(rt, simple[si], op)
    set_proto(rt, simple[si], p)
    si = si + 1
  }

  // %Iterator% specializations chain to Iterator.prototype.
  let ip = proto_of(rt, "Iterator")
  let its : Array[String] = ["ArrayIterator", "StringIterator", "MapIterator", "SetIterator"]
  let mut ii = 0
  while ii < its.length() {
    let p = new_obj(rt, its[ii], ip)
    set_proto(rt, its[ii], p)
    ii = ii + 1
  }

  // %TypedArray% and the concrete TypedArray prototypes (23.2).
  let tp = new_obj(rt, "TypedArray", op)
  set_proto(rt, "TypedArray", tp)
  let tas : Array[String] = [
    "Int8Array", "Uint8Array", "Uint8ClampedArray", "Int16Array", "Uint16Array",
    "Int32Array", "Uint32Array", "Float32Array", "Float64Array",
    "BigInt64Array", "BigUint64Array",
  ]
  let mut ti = 0
  while ti < tas.length() {
    let p = new_obj(rt, tas[ti], tp)
    set_proto(rt, tas[ti], p)
    ti = ti + 1
  }
}

/// 6.2.9 Data Blocks. A byte Data Block is stored in the arena object’s
/// `elems` field as one VNum per byte. Shared by clauses 23 and 25.
fn ab_new(rt : RT, size : Int) -> Int {
  let id = new_obj(rt, "ArrayBuffer", proto_of(rt, "ArrayBuffer"))
  let mut i = 0
  while i < size {
    rt.objs[id].elems.push(VNum(0.0))
    i = i + 1
  }
  id
}

fn ab_size(rt : RT, id : Int) -> Int {
  if id >= 0 && id < rt.objs.length() { rt.objs[id].elems.length() } else { 0 }
}

fn ab_get_byte(rt : RT, id : Int, off : Int) -> Int {
  if id < 0 || id >= rt.objs.length() { return 0 }
  let e = rt.objs[id].elems
  if off < 0 || off >= e.length() { return 0 }
  match e[off] {
    VNum(d) => d.to_int()
    _ => 0
  }
}

fn ab_set_byte(rt : RT, id : Int, off : Int, b : Int) -> Unit {
  if id < 0 || id >= rt.objs.length() { return }
  let e = rt.objs[id].elems
  if off < 0 || off >= e.length() { return }
  e[off] = VNum(b.to_double())
}

/// Register prototypes and the global object. Called once per evaluation.
fn init_runtime(rt : RT) -> Unit {
  bootstrap_protos(rt)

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

  // Host console facility (not ECMA-262).
  let console = new_obj(rt, "console", proto_of(rt, "Object"))
  def(rt, console, "log", "console.log")
  def(rt, console, "warn", "console.warn")
  def(rt, console, "error", "console.error")
  set_global(rt, "console", VObj(console))

  // Clause 28 Reflection shim (outside the 18-27 scope, kept as-is).
  let reflect = new_obj(rt, "Reflect", proto_of(rt, "Object"))
  let rm : Array[String] = ["get", "set", "has", "deleteProperty", "ownKeys"]
  let mut ri = 0
  while ri < rm.length() {
    def(rt, reflect, rm[ri], "Reflect." + rm[ri])
    ri = ri + 1
  }
  set_global(rt, "Reflect", VObj(reflect))
  set_global(rt, "globalThis", VObj(g))
}

fn is_array(rt : RT, v : Value) -> Bool {
  match v {
    VObj(id) => id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "Array"
    _ => false
  }
}
