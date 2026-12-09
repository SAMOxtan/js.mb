/// Runtime values.
/// Objects, functions and environments live in an arena and are referenced by
/// integer ids; all mutable state sits inside Map/Array references, so copying a
/// struct never breaks sharing. This avoids mutable-struct aliasing pitfalls.
pub(all) enum Value {
  VUndefined
  VNull
  VBool(Bool)
  VNum(Double)
  VBigInt(String)
  VStr(String)
  VSymbol(String)
  VObj(Int)
  VFunc(Int)
  VNative(String)
}

pub(all) struct Obj {
  props : Map[String, Value]
  keys : Array[String]
  proto : Array[Int]
  /// 10.1.3 [[IsExtensible]] / 10.1.4 [[PreventExtensions]] internal slot.
  /// Held in a one-element Array so struct copies share the same cell.
  extensible : Array[Bool]
  kind : String
  elems : Array[Value]
  /// 10.1.5 accessor descriptors: property key -> getter/setter function id.
  getters : Map[String, Int]
  setters : Map[String, Int]
}

pub(all) struct Func {
  name : String
  params : Array[Param]
  body : Array[Stmt]
  env : Int
  is_arrow : Bool
  is_async : Bool
  is_generator : Bool
  bound_this : Array[Value]
  native : String
  /// 10.2.1: strictness inherited from the code where the function was
  /// created (a Function constructor body always starts non-strict).
  strict : Bool
  props : Map[String, Value]
  keys : Array[String]
}

/// 9.1 Environment Records. `kind` is one of
/// "declarative" / "global" / "function" / "module"; `consts` records
/// CreateImmutableBinding (9.1.1.1.3) names so SetMutableBinding (9.1.1.1.5)
/// can reject assignment to a constant binding.
pub(all) struct Env {
  vars : Map[String, Value]
  parent : Array[Int]
  kind : String
  consts : Map[String, Bool]
  /// 9.1.1.1 TDZ slot: names whose CreateMutable/ImmutableBinding has run
  /// but whose InitializeBinding has not. GetBindingValue / SetMutableBinding
  /// must throw ReferenceError for these, even when an outer `var` of the
  /// same name exists.
  uninit : Map[String, Bool]
}

pub(all) struct RT {
  objs : Array[Obj]
  funcs : Array[Func]
  envs : Array[Env]
  global : Array[Int]
  output : Array[String]
  protos : Map[String, Int]
  // Execution-context state (9.4). A direct eval inherits both the caller's
  // strictness (11.2.2 / 18.2.1) and its variable environment (18.2.1.1);
  // a FunctionBody with its own Use Strict Directive sets strictness for the
  // duration of the call.
  strict : Array[Bool]
  eval_env : Array[Int]
  // 27.2.1.2 Promise EnqueueJob: FIFO queue of opaque job values drained at
  // microtask checkpoints by `run_pending_jobs` (9.5 Jobs).
  jobs : Array[Value]
}

/// Non-local control flow. Err(Flow) propagates through explicit Result matches.
pub(all) enum Flow {
  FThrow(Value)
  FReturn(Value)
  FBreak(String)
  FContinue(String)
  FError(String)
}

fn nan() -> Double { 0.0 / 0.0 }
fn inf() -> Double { 1.0 / 0.0 }
fn is_nan(d : Double) -> Bool { d != d }

/// Pure code-point helper used by generated conformance sources. It carries
/// no engine state, so publishing it does not widen the runtime boundary.
pub fn char_of(code : Int) -> String {
  Int::unsafe_to_char(code).to_string()
}

fn slice_str(s : String, start : Int, end : Int) -> String {
  let mut out = ""
  let mut i = start
  while i < end && i < s.length() {
    out = out + char_of(s[i].to_int())
    i = i + 1
  }
  out
}

/// 6.1.6.1.20 Number::toString: NaN, the two zeros and the two infinities
/// have fixed String representations before the general radix algorithm.
fn format_num(d : Double) -> String {
  if is_nan(d) { return "NaN" }
  if d == inf() { return "Infinity" }
  if d == 0.0 - inf() { return "-Infinity" }
  if d == 0.0 { return "0" }
  let s = d.to_string()
  if s.length() >= 2 && slice_str(s, s.length() - 2, s.length()) == ".0" {
    return slice_str(s, 0, s.length() - 2)
  }
  s
}

fn new_rt() -> RT {
  let protos : Map[String, Int] = Map::from_array([])
  {
    objs: [], funcs: [], envs: [], global: [-1], output: [], protos: protos,
    strict: [false], eval_env: [0], jobs: [],
  }
}

fn new_obj(rt : RT, kind : String, proto : Int) -> Int {
  let props : Map[String, Value] = Map::from_array([])
  let o : Obj = {
    props,
    keys: [],
    proto: [proto],
    extensible: [true],
    kind,
    elems: [],
    getters: Map::from_array([]),
    setters: Map::from_array([]),
  }
  rt.objs.push(o)
  rt.objs.length() - 1
}

/// 10.1.5 / 10.1.6: define an accessor property. The key is also recorded in
/// the ordinary property map so HasOwnProperty and own-property enumeration
/// see it; get/set dispatch happens in the evaluator, which can propagate
/// abrupt completions from the accessor function.
fn define_accessor(rt : RT, id : Int, key : String, getter : Int, setter : Int) -> Unit {
  if id < 0 || id >= rt.objs.length() { return }
  let o = rt.objs[id]
  if getter >= 0 { o.getters[key] = getter }
  if setter >= 0 { o.setters[key] = setter }
  if o.props.contains(key) == false {
    o.keys.push(key)
    o.props[key] = VUndefined
  }
}

fn new_env_kind(rt : RT, parent : Int, kind : String) -> Int {
  let vars : Map[String, Value] = Map::from_array([])
  let consts : Map[String, Bool] = Map::from_array([])
  let uninit : Map[String, Bool] = Map::from_array([])
  let e : Env = { vars, parent: [parent], kind, consts, uninit }
  rt.envs.push(e)
  rt.envs.length() - 1
}

fn new_env(rt : RT, parent : Int) -> Int {
  new_env_kind(rt, parent, "declarative")
}

/// 9.1.1.1.5 SetMutableBinding: an immutable binding rejects assignment.
fn binding_is_const(rt : RT, env : Int, name : String) -> Bool {
  let mut cur = env
  let mut hops = 0
  while cur >= 0 && cur < rt.envs.length() && hops < 64 {
    let e = rt.envs[cur]
    if e.consts.contains(name) { return true }
    cur = e.parent[0]
    hops = hops + 1
  }
  false
}

fn new_func(rt : RT, f : Func) -> Int {
  rt.funcs.push(f)
  rt.funcs.length() - 1
}

fn is_index_key(key : String) -> Int {
  if key.length() == 0 { return -1 }
  let mut i = 0
  let mut n = 0
  while i < key.length() {
    let c = key[i].to_int()
    if c < 48 || c > 57 { return -1 }
    n = n * 10 + (c - 48)
    i = i + 1
  }
  if n.to_string() != key { return -1 }
  n
}

/// 23.2 TypedArray exotic objects: element kinds whose names end in "Array"
/// but are not the plain Array kind. Their elements live in `elems`.
fn is_ta_kind(kind : String) -> Bool {
  if kind == "Array" || kind.length() < 6 { return false }
  slice_str(kind, kind.length() - 5, kind.length()) == "Array"
}

/// Kinds whose indexed elements live in the `elems` field (Array + TypedArrays).
fn is_indexed_kind(kind : String) -> Bool {
  kind == "Array" || is_ta_kind(kind)
}

fn get_prop(rt : RT, id : Int, key : String) -> Value {
  let mut cur = id
  let mut hops = 0
  while cur >= 0 && cur < rt.objs.length() && hops < 64 {
    let o = rt.objs[cur]
    if is_indexed_kind(o.kind) {
      if key == "length" { return VNum(o.elems.length().to_double()) }
      let idx = is_index_key(key)
      if idx >= 0 {
        if idx < o.elems.length() { return o.elems[idx] }
        return VUndefined
      }
    }
    if o.props.contains(key) { return o.props[key] }
    cur = o.proto[0]
    hops = hops + 1
  }
  VUndefined
}

fn set_prop(rt : RT, id : Int, key : String, v : Value) -> Unit {
  if id < 0 || id >= rt.objs.length() { return }
  let o = rt.objs[id]
  if is_indexed_kind(o.kind) {
    if key == "length" {
      // 23.2.4.1: TypedArray [[DefineOwnProperty]] rejects "length" writes.
      if is_ta_kind(o.kind) { return }
      // 10.4.2.2 ArraySetLength: ToUint32-like validation. Out-of-range,
      // non-integral, NaN and infinite values are rejected (RangeError is
      // reported by the assignment path in this simplified engine).
      let n = spec_to_integer_or_infinity(v, rt)
      if is_nan(n) || n < 0.0 || n != floor_d(n) || n >= 4294967296.0 { return }
      let target = n.to_int()
      while o.elems.length() > target {
        let _ = o.elems.pop()
      }
      while o.elems.length() < target { o.elems.push(VUndefined) }
      return
    }
    let idx = is_index_key(key)
    if idx >= 0 {
      // 10.1.4: a non-extensible object cannot gain new index properties.
      if o.extensible[0] == false && idx >= o.elems.length() { return }
      while o.elems.length() <= idx { o.elems.push(VUndefined) }
      o.elems[idx] = v
      return
    }
  }
  if o.props.contains(key) == false {
    // 10.1.4.1 OrdinaryPreventExtensions invariant.
    if o.extensible[0] == false { return }
    o.keys.push(key)
  }
  o.props[key] = v
}

fn has_prop(rt : RT, id : Int, key : String) -> Bool {
  let mut cur = id
  let mut hops = 0
  while cur >= 0 && cur < rt.objs.length() && hops < 64 {
    let o = rt.objs[cur]
    if is_indexed_kind(o.kind) {
      if key == "length" { return true }
      let idx = is_index_key(key)
      if idx >= 0 { return idx < o.elems.length() }
    }
    if o.props.contains(key) { return true }
    cur = o.proto[0]
    hops = hops + 1
  }
  false
}

fn delete_prop(rt : RT, id : Int, key : String) -> Bool {
  if id < 0 || id >= rt.objs.length() { return true }
  let o = rt.objs[id]
  if is_indexed_kind(o.kind) && key == "length" {
    // 10.4.2.1: the "length" property is non-configurable.
    return false
  }
  if is_indexed_kind(o.kind) && is_index_key(key) >= 0 {
    let idx = is_index_key(key)
    if idx < o.elems.length() { o.elems[idx] = VUndefined }
    return true
  }
  if o.props.contains(key) { let _ = o.props.remove(key) }
  true
}

fn own_keys(rt : RT, id : Int) -> Array[String] {
  let out : Array[String] = []
  if id < 0 || id >= rt.objs.length() { return out }
  let o = rt.objs[id]
  if is_indexed_kind(o.kind) {
    let mut i = 0
    while i < o.elems.length() {
      out.push(i.to_string())
      i = i + 1
    }
    // 10.4.2: array-exotic objects expose a non-enumerable "length" key.
    out.push("length")
  }
  let mut j = 0
  while j < o.keys.length() {
    let k = o.keys[j]
    if o.props.contains(k) { out.push(k) }
    j = j + 1
  }
  out
}

fn to_string(v : Value, rt : RT) -> String {
  match v {
    VUndefined => "undefined"
    VNull => "null"
    VBool(b) => if b { "true" } else { "false" }
    VNum(d) => format_num(d)
    VBigInt(s) => s
    VStr(s) => s
    VSymbol(s) => "Symbol(" + s + ")"
    VObj(id) => {
      if id < 0 || id >= rt.objs.length() { return "[object Object]" }
      let o = rt.objs[id]
      if is_indexed_kind(o.kind) {
        let mut out = ""
        let mut i = 0
        while i < o.elems.length() {
          if i > 0 { out = out + "," }
          match o.elems[i] {
            VUndefined | VNull => ()
            x => out = out + to_string(x, rt)
          }
          i = i + 1
        }
        out
      } else if o.kind == "Error" {
        let m = get_prop(rt, id, "message")
        let nm = get_prop(rt, id, "name")
        let prefix = match nm {
          VStr(s) => s
          _ => "Error"
        }
        if m is VStr(s) { prefix + ": " + s } else { prefix }
      } else {
        "[object " + o.kind + "]"
      }
    }
    VFunc(_) => "function"
    VNative(_) => "function"
  }
}

fn to_number(v : Value, _rt : RT) -> Double {
  match v {
    VUndefined => nan()
    VNull => 0.0
    VBool(b) => if b { 1.0 } else { 0.0 }
    VNum(d) => d
    // 7.1.4.1 ToNumber Applied to the String Type (StringNumericLiteral).
    VBigInt(s) => spec_string_to_number(s)
    VStr(s) => spec_string_to_number(s)
    _ => nan()
  }
}

fn to_integer(v : Value, rt : RT) -> Int {
  let d = to_number(v, rt)
  if is_nan(d) { return 0 }
  if d > 1.0e308 { return 0 }
  if d < -1.0e308 { return 0 }
  d.to_int()
}

fn to_boolean(v : Value, _rt : RT) -> Bool {
  match v {
    VUndefined | VNull => false
    VBool(b) => b
    VNum(d) => d != 0.0 && is_nan(d) == false
    VBigInt(s) => s != "0"
    VStr(s) => s.length() > 0
    _ => true
  }
}

fn js_typeof(v : Value, _rt : RT) -> String {
  match v {
    VUndefined => "undefined"
    VNull => "object"
    VBool(_) => "boolean"
    VNum(_) => "number"
    VBigInt(_) => "bigint"
    VStr(_) => "string"
    VSymbol(_) => "symbol"
    VFunc(_) | VNative(_) => "function"
    VObj(_) => "object"
  }
}

fn strict_eq(a : Value, b : Value) -> Bool {
  match (a, b) {
    (VUndefined, VUndefined) => true
    (VNull, VNull) => true
    (VBool(x), VBool(y)) => x == y
    (VNum(x), VNum(y)) => x == y
    (VBigInt(x), VBigInt(y)) => x == y
    (VStr(x), VStr(y)) => x == y
    (VSymbol(x), VSymbol(y)) => x == y
    (VObj(x), VObj(y)) => x == y
    (VFunc(x), VFunc(y)) => x == y
    (VNative(x), VNative(y)) => x == y
    _ => false
  }
}

/// 7.2.13 IsLooselyEqual. Kept as a thin wrapper for any legacy callers;
/// the evaluator uses `spec_is_loosely_equal` directly.
fn loose_eq(a : Value, b : Value, rt : RT) -> Bool {
  spec_is_loosely_equal(a, b, rt)
}

fn proto_of(rt : RT, name : String) -> Int {
  if rt.protos.contains(name) { rt.protos[name] } else { -1 }
}

fn set_proto(rt : RT, name : String, id : Int) -> Unit {
  rt.protos[name] = id
}

fn get_func_prop(rt : RT, fid : Int, key : String) -> Value {
  if fid < 0 || fid >= rt.funcs.length() { return VUndefined }
  let f = rt.funcs[fid]
  if f.props.contains(key) { return f.props[key] }
  let fp = proto_of(rt, "Function")
  if fp >= 0 { return get_prop(rt, fp, key) }
  VUndefined
}

fn set_func_prop(rt : RT, fid : Int, key : String, v : Value) -> Unit {
  if fid < 0 || fid >= rt.funcs.length() { return }
  let f = rt.funcs[fid]
  if f.props.contains(key) == false { f.keys.push(key) }
  f.props[key] = v
}

fn get_value_prop(rt : RT, v : Value, key : String) -> Value {
  match v {
    VObj(id) => get_prop(rt, id, key)
    VFunc(fid) => get_func_prop(rt, fid, key)
    VNative(_) => get_prop(rt, proto_of(rt, "Function"), key)
    VStr(s) => {
      if key == "length" { return VNum(s.length().to_double()) }
      let idx = is_index_key(key)
      if idx >= 0 && idx < s.length() { return VStr(slice_str(s, idx, idx + 1)) }
      get_prop(rt, proto_of(rt, "String"), key)
    }
    VNum(_) => get_prop(rt, proto_of(rt, "Number"), key)
    VBool(_) => get_prop(rt, proto_of(rt, "Boolean"), key)
    VBigInt(_) => get_prop(rt, proto_of(rt, "BigInt"), key)
    VSymbol(_) => get_prop(rt, proto_of(rt, "Symbol"), key)
    _ => VUndefined
  }
}

fn set_value_prop(rt : RT, v : Value, key : String, val : Value) -> Unit {
  match v {
    VObj(id) => set_prop(rt, id, key, val)
    VFunc(fid) => set_func_prop(rt, fid, key, val)
    _ => ()
  }
}

fn is_nullish(v : Value) -> Bool {
  match v {
    VUndefined | VNull => true
    _ => false
  }
}

fn obj_id_of(v : Value) -> Int {
  match v {
    VObj(id) => id
    _ => -1
  }
}
