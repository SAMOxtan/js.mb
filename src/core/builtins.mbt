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
    strict: rt.strict.length() > 0 && rt.strict[0],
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
  let id = new_obj(rt, "Error", proto_of(rt, "Error"))
  set_prop(rt, id, "message", VStr(msg))
  set_prop(rt, id, "name", VStr(kind))
  // 20.5: an Error instance inherits `constructor` from its realm's
  // <kind>.prototype. Expose it directly so `assert.throws(K, ...)` and
  // `err instanceof K` can identify the error constructor.
  if rt.envs.length() > 0 && rt.envs[0].vars.contains(kind) {
    set_prop(rt, id, "constructor", rt.envs[0].vars[kind])
  }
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
  let i = d.to_int()
  let f = i.to_double()
  if d < f { f - 1.0 } else { f }
}

fn ceil_d(d : Double) -> Double {
  let i = d.to_int()
  let f = i.to_double()
  if d > f { f + 1.0 } else { f }
}

/// Register prototypes and the global object. Called once per evaluation.
fn init_runtime(rt : RT) -> Unit {
  let op = new_obj(rt, "Object", -1)
  set_proto(rt, "Object", op)
  let ap = new_obj(rt, "Array", op)
  set_proto(rt, "Array", ap)
  let sp = new_obj(rt, "String", op)
  set_proto(rt, "String", sp)
  let np = new_obj(rt, "Number", op)
  set_proto(rt, "Number", np)
  let bp = new_obj(rt, "Boolean", op)
  set_proto(rt, "Boolean", bp)
  let fp = new_obj(rt, "Function", op)
  set_proto(rt, "Function", fp)
  let ep = new_obj(rt, "Error", op)
  set_proto(rt, "Error", ep)
  let bip = new_obj(rt, "BigInt", op)
  set_proto(rt, "BigInt", bip)
  let syp = new_obj(rt, "Symbol", op)
  set_proto(rt, "Symbol", syp)
  let mp = new_obj(rt, "Map", op)
  set_proto(rt, "Map", mp)
  let stp = new_obj(rt, "Set", op)
  set_proto(rt, "Set", stp)
  let pp = new_obj(rt, "Promise", op)
  set_proto(rt, "Promise", pp)
  let rp = new_obj(rt, "RegExp", op)
  set_proto(rt, "RegExp", rp)

  // 9.3 Realms / 9.4 Execution Contexts: the outer environment of a Script
  // is a Global Environment Record, and `globalThis` denotes its global object.
  let genv = new_env_kind(rt, -1, "global")
  let g = new_obj(rt, "global", op)
  rt.global[0] = g
  rt.envs[genv].vars["globalThis"] = VObj(g)

  // Object.prototype / Object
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
  set_func_prop(rt, oid, "defineProperty", VNative("Object.defineProperty"))
  // 7.2.9 SameValue and 10.1.3 / 10.1.4 ordinary object internal methods.
  set_func_prop(rt, oid, "is", VNative("Object.is"))
  set_func_prop(rt, oid, "isExtensible", VNative("Object.isExtensible"))
  set_func_prop(rt, oid, "preventExtensions", VNative("Object.preventExtensions"))
  set_func_prop(rt, oid, "freeze", VNative("Object.freeze"))
  set_global(rt, "Object", object_ctor)

  // Array.prototype / Array
  let am : Array[String] = [
    "push", "pop", "shift", "unshift", "join", "slice", "concat", "indexOf",
    "lastIndexOf", "includes", "reverse", "sort", "forEach", "map", "filter",
    "reduce", "find", "findIndex", "some", "every", "at", "fill", "flat",
    "toString", "keys", "values", "entries",
  ]
  let mut ai = 0
  while ai < am.length() {
    def(rt, ap, am[ai], "Array.prototype." + am[ai])
    ai = ai + 1
  }
  let array_ctor = make_native_func(rt, "Array", "Array", "Array")
  let aid = func_id_of(array_ctor)
  set_func_prop(rt, aid, "isArray", VNative("Array.isArray"))
  set_func_prop(rt, aid, "from", VNative("Array.from"))
  set_func_prop(rt, aid, "of", VNative("Array.of"))
  set_global(rt, "Array", array_ctor)

  // String.prototype / String
  let sm : Array[String] = [
    "charAt", "at", "charCodeAt", "indexOf", "lastIndexOf", "includes",
    "startsWith", "endsWith", "slice", "substring", "substr", "toUpperCase",
    "toLowerCase", "trim", "trimStart", "trimEnd", "split", "repeat",
    "padStart", "padEnd", "replace", "replaceAll", "concat", "toString",
    "valueOf", "match",
  ]
  let mut si = 0
  while si < sm.length() {
    def(rt, sp, sm[si], "String.prototype." + sm[si])
    si = si + 1
  }
  let string_ctor = make_native_func(rt, "String", "String", "String")
  let sid = func_id_of(string_ctor)
  set_func_prop(rt, sid, "fromCharCode", VNative("String.fromCharCode"))
  set_global(rt, "String", string_ctor)

  // Number.prototype / Number
  def(rt, np, "toFixed", "Number.prototype.toFixed")
  def(rt, np, "toString", "Number.prototype.toString")
  def(rt, np, "valueOf", "Number.prototype.valueOf")
  let number_ctor = make_native_func(rt, "Number", "Number", "Number")
  let nid = func_id_of(number_ctor)
  set_func_prop(rt, nid, "parseInt", VNative("parseInt"))
  set_func_prop(rt, nid, "parseFloat", VNative("parseFloat"))
  set_func_prop(rt, nid, "isNaN", VNative("isNaN"))
  set_func_prop(rt, nid, "isFinite", VNative("isFinite"))
  set_func_prop(rt, nid, "isInteger", VNative("Number.isInteger"))
  set_func_prop(rt, nid, "MAX_VALUE", VNum(1.7976931348623157e308))
  set_func_prop(rt, nid, "MIN_VALUE", VNum(5.0e-324))
  set_func_prop(rt, nid, "NaN", VNum(nan()))
  set_func_prop(rt, nid, "POSITIVE_INFINITY", VNum(inf()))
  set_func_prop(rt, nid, "NEGATIVE_INFINITY", VNum(-inf()))
  set_func_prop(rt, nid, "EPSILON", VNum(2.220446049250313e-16))
  set_global(rt, "Number", number_ctor)

  // Boolean / Function / BigInt / Symbol / Error family
  set_global(rt, "Boolean", make_native_func(rt, "Boolean", "Boolean", "Boolean"))
  let func_ctor = make_native_func(rt, "Function", "Function", "Function")
  set_global(rt, "Function", func_ctor)
  def(rt, fp, "call", "Function.prototype.call")
  def(rt, fp, "apply", "Function.prototype.apply")
  def(rt, fp, "bind", "Function.prototype.bind")
  def(rt, fp, "toString", "Function.prototype.toString")
  set_global(rt, "BigInt", make_native_func(rt, "BigInt", "BigInt", "BigInt"))
  let symbol_ctor = make_native_func(rt, "Symbol", "Symbol", "Symbol")
  set_func_prop(rt, func_id_of(symbol_ctor), "iterator", VSymbol("Symbol.iterator"))
  set_func_prop(rt, func_id_of(symbol_ctor), "toStringTag", VSymbol("Symbol.toStringTag"))
  set_func_prop(rt, func_id_of(symbol_ctor), "for", VNative("Symbol.for"))
  set_global(rt, "Symbol", symbol_ctor)

  let ek : Array[String] = ["Error", "TypeError", "RangeError", "SyntaxError", "EvalError", "ReferenceError"]
  let mut ei = 0
  while ei < ek.length() {
    let c = make_native_func(rt, ek[ei], ek[ei], "Error")
    set_global(rt, ek[ei], c)
    ei = ei + 1
  }

  // Map / Set
  let mm : Array[String] = ["set", "get", "has", "delete", "clear", "forEach", "keys", "values", "entries"]
  let mut mi = 0
  while mi < mm.length() {
    def(rt, mp, mm[mi], "Map.prototype." + mm[mi])
    mi = mi + 1
  }
  set_global(rt, "Map", make_native_func(rt, "Map", "Map", "Map"))
  let stm : Array[String] = ["add", "has", "delete", "clear", "forEach", "values", "entries"]
  let mut sti = 0
  while sti < stm.length() {
    def(rt, stp, stm[sti], "Set.prototype." + stm[sti])
    sti = sti + 1
  }
  set_global(rt, "Set", make_native_func(rt, "Set", "Set", "Set"))

  // Promise
  let promise_ctor = make_native_func(rt, "Promise", "Promise", "Promise")
  set_func_prop(rt, func_id_of(promise_ctor), "resolve", VNative("Promise.resolve"))
  set_func_prop(rt, func_id_of(promise_ctor), "reject", VNative("Promise.reject"))
  set_func_prop(rt, func_id_of(promise_ctor), "all", VNative("Promise.all"))
  def(rt, pp, "then", "Promise.prototype.then")
  def(rt, pp, "catch", "Promise.prototype.catch")
  def(rt, pp, "finally", "Promise.prototype.finally")
  set_global(rt, "Promise", promise_ctor)

  // RegExp
  def(rt, rp, "test", "RegExp.prototype.test")
  def(rt, rp, "exec", "RegExp.prototype.exec")
  def(rt, rp, "toString", "RegExp.prototype.toString")
  set_global(rt, "RegExp", make_native_func(rt, "RegExp", "RegExp", "RegExp"))

  // Math
  let math = new_obj(rt, "Math", op)
  let mf : Array[String] = [
    "abs", "floor", "ceil", "round", "trunc", "sign", "max", "min", "pow",
    "sqrt", "hypot", "random",
  ]
  let mut fi = 0
  while fi < mf.length() {
    def(rt, math, mf[fi], "Math." + mf[fi])
    fi = fi + 1
  }
  set_prop(rt, math, "PI", VNum(3.141592653589793))
  set_prop(rt, math, "E", VNum(2.718281828459045))
  set_prop(rt, math, "LN2", VNum(0.6931471805599453))
  set_prop(rt, math, "LN10", VNum(2.302585092994046))
  set_prop(rt, math, "SQRT2", VNum(1.4142135623730951))
  set_global(rt, "Math", VObj(math))

  // JSON
  let json = new_obj(rt, "JSON", op)
  def(rt, json, "stringify", "JSON.stringify")
  def(rt, json, "parse", "JSON.parse")
  set_global(rt, "JSON", VObj(json))

  // Reflect
  let reflect = new_obj(rt, "Reflect", op)
  let rm : Array[String] = ["get", "set", "has", "deleteProperty", "ownKeys"]
  let mut ri = 0
  while ri < rm.length() {
    def(rt, reflect, rm[ri], "Reflect." + rm[ri])
    ri = ri + 1
  }
  set_global(rt, "Reflect", VObj(reflect))

  // console
  let console = new_obj(rt, "console", op)
  def(rt, console, "log", "console.log")
  def(rt, console, "warn", "console.warn")
  def(rt, console, "error", "console.error")
  set_global(rt, "console", VObj(console))

  // global functions / constants
  set_global(rt, "parseInt", VNative("parseInt"))
  set_global(rt, "parseFloat", VNative("parseFloat"))
  set_global(rt, "isNaN", VNative("isNaN"))
  set_global(rt, "isFinite", VNative("isFinite"))
  set_global(rt, "eval", VNative("eval"))
  set_global(rt, "undefined", VUndefined)
  set_global(rt, "NaN", VNum(nan()))
  set_global(rt, "Infinity", VNum(inf()))
  set_global(rt, "globalThis", VObj(g))
}

fn is_array(rt : RT, v : Value) -> Bool {
  match v {
    VObj(id) => id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "Array"
    _ => false
  }
}
