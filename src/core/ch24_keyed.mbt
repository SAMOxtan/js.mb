///|
/// Clause 24 — Map (24.1), Set (24.2), WeakMap (24.3), WeakSet (24.4).
///
/// Key equality uses SameValueZero (`spec_same_value_zero`), so object keys are
/// matched by *identity* (arena id), never by their debug string. Stored entries
/// live in the (otherwise unused for non-indexed kinds) `Obj.elems` array:
///   * Map / WeakMap  : [k0, v0, k1, v1, ...]  (insertion order)
///   * Set / WeakSet  : [e0, e1, ...]
/// Map/Set keep a real own `"size"` property in sync with the entry count, since
/// the engine has no property getters.
///
/// Documented limitations: WeakMap/WeakSet enforce object keys but do NOT
/// implement real weak reclamation (entries are strong until deleted); iteration
/// helpers return plain Array values (matching ch23, since for-of only handles
/// Array/String in this engine).

// ---------------------------------------------------------------------------
// Shared entry storage helpers.

fn ch24_valid_obj(rt : RT, id : Int32, kind : String) -> Bool {
  id >= 0 && id < rt.objs.length() && rt.objs[id].kind == kind
}

///|
fn ch24_pair_find(rt : RT, id : Int32, key : Value) -> Int32 {
  let e = rt.objs[id].elems
  let mut i = 0
  while i + 1 < e.length() {
    if spec_same_value_zero(e[i], key) {
      return i
    }
    i = i + 2
  }
  -1
}

///|
fn ch24_single_find(rt : RT, id : Int32, key : Value) -> Int32 {
  let e = rt.objs[id].elems
  let mut i = 0
  while i < e.length() {
    if spec_same_value_zero(e[i], key) {
      return i
    }
    i = i + 1
  }
  -1
}

///|
fn ch24_sync_size(rt : RT, id : Int32, pair : Bool) -> Unit {
  let n = if pair {
    rt.objs[id].elems.length() / 2
  } else {
    rt.objs[id].elems.length()
  }
  set_prop(rt, id, "size", VNum(n.to_double()))
}

///|
fn ch24_pair_delete(rt : RT, id : Int32, idx : Int32) -> Unit {
  let e = rt.objs[id].elems
  let mut j = idx
  while j + 2 < e.length() {
    e[j] = e[j + 2]
    e[j + 1] = e[j + 3]
    j = j + 2
  }
  let _ = e.pop()
  let _ = e.pop()
}

///|
fn ch24_single_delete(rt : RT, id : Int32, idx : Int32) -> Unit {
  let e = rt.objs[id].elems
  let mut j = idx
  while j + 1 < e.length() {
    e[j] = e[j + 1]
    j = j + 1
  }
  let _ = e.pop()
}

// ---------------------------------------------------------------------------
// Map.prototype

///|
fn call_map_method(
  rt : RT,
  this_v : Value,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  let id = obj_id_of(this_v)
  if ch24_valid_obj(rt, id, "Map") == false {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "Map.prototype method called on incompatible receiver",
        ),
      ),
    )
  }
  if m == "set" {
    let key = arg(args, 0)
    let val = arg(args, 1)
    let idx = ch24_pair_find(rt, id, key)
    if idx >= 0 {
      rt.objs[id].elems[idx + 1] = val
    } else {
      rt.objs[id].elems.push(key)
      rt.objs[id].elems.push(val)
    }
    ch24_sync_size(rt, id, true)
    return Ok(this_v)
  }
  if m == "get" {
    let idx = ch24_pair_find(rt, id, arg(args, 0))
    if idx >= 0 {
      return Ok(rt.objs[id].elems[idx + 1])
    }
    return Ok(VUndefined)
  }
  if m == "has" {
    return Ok(VBool(ch24_pair_find(rt, id, arg(args, 0)) >= 0))
  }
  if m == "delete" {
    let idx = ch24_pair_find(rt, id, arg(args, 0))
    if idx >= 0 {
      ch24_pair_delete(rt, id, idx)
      ch24_sync_size(rt, id, true)
      return Ok(VBool(true))
    }
    return Ok(VBool(false))
  }
  if m == "clear" {
    let e = rt.objs[id].elems
    while e.length() > 0 {
      let _ = e.pop()
    }
    ch24_sync_size(rt, id, true)
    return Ok(VUndefined)
  }
  if m == "forEach" {
    let cb = arg(args, 0)
    if is_nullish(cb) {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Map.prototype.forEach callback is not a function",
          ),
        ),
      )
    }
    let this_arg = arg(args, 1)
    let e = rt.objs[id].elems
    // 24.1.3.5: the callback may delete entries, shrinking [[MapData]].
    // Re-check the live length each iteration instead of caching n; an
    // out-of-range index would trap in WASM.
    let mut i = 0
    while i + 1 < e.length() {
      let k = e[i]
      let v = e[i + 1]
      let call_args : Array[Value] = [v, k, this_v]
      let _ = match call_value(rt, this_arg, cb, call_args) {
        Ok(x) => x
        Err(err) => return Err(err)
      }
      i = i + 2
    }
    return Ok(VUndefined)
  }
  if m == "keys" {
    let e = rt.objs[id].elems
    let out : Array[Value] = []
    let mut i = 0
    while i + 1 < e.length() {
      out.push(e[i])
      i = i + 2
    }
    return Ok(ch27_make_iterator(rt, out))
  }
  if m == "values" {
    let e = rt.objs[id].elems
    let out : Array[Value] = []
    let mut i = 0
    while i + 1 < e.length() {
      out.push(e[i + 1])
      i = i + 2
    }
    return Ok(ch27_make_iterator(rt, out))
  }
  if m == "entries" {
    let e = rt.objs[id].elems
    let out : Array[Value] = []
    let mut i = 0
    while i + 1 < e.length() {
      let pair : Array[Value] = [e[i], e[i + 1]]
      out.push(make_array(rt, pair))
      i = i + 2
    }
    return Ok(ch27_make_iterator(rt, out))
  }
  not_impl(rt, "Map.prototype." + m)
}

// ---------------------------------------------------------------------------
// Set.prototype

///|
fn call_set_method(
  rt : RT,
  this_v : Value,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  let id = obj_id_of(this_v)
  if ch24_valid_obj(rt, id, "Set") == false {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "Set.prototype method called on incompatible receiver",
        ),
      ),
    )
  }
  if m == "add" {
    let key = arg(args, 0)
    let idx = ch24_single_find(rt, id, key)
    if idx < 0 {
      rt.objs[id].elems.push(key)
    }
    ch24_sync_size(rt, id, false)
    return Ok(this_v)
  }
  if m == "has" {
    return Ok(VBool(ch24_single_find(rt, id, arg(args, 0)) >= 0))
  }
  if m == "delete" {
    let idx = ch24_single_find(rt, id, arg(args, 0))
    if idx >= 0 {
      ch24_single_delete(rt, id, idx)
      ch24_sync_size(rt, id, false)
      return Ok(VBool(true))
    }
    return Ok(VBool(false))
  }
  if m == "clear" {
    let e = rt.objs[id].elems
    while e.length() > 0 {
      let _ = e.pop()
    }
    ch24_sync_size(rt, id, false)
    return Ok(VUndefined)
  }
  if m == "forEach" {
    let cb = arg(args, 0)
    if is_nullish(cb) {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Set.prototype.forEach callback is not a function",
          ),
        ),
      )
    }
    let this_arg = arg(args, 1)
    let e = rt.objs[id].elems
    // 24.2.3.6: same live-length rule as Map.prototype.forEach.
    let mut i = 0
    while i < e.length() {
      let v = e[i]
      let call_args : Array[Value] = [v, v, this_v]
      let _ = match call_value(rt, this_arg, cb, call_args) {
        Ok(x) => x
        Err(err) => return Err(err)
      }
      i = i + 1
    }
    return Ok(VUndefined)
  }
  if m == "values" || m == "keys" {
    let e = rt.objs[id].elems
    let out : Array[Value] = []
    let mut i = 0
    while i < e.length() {
      out.push(e[i])
      i = i + 1
    }
    return Ok(ch27_make_iterator(rt, out))
  }
  if m == "entries" {
    let e = rt.objs[id].elems
    let out : Array[Value] = []
    let mut i = 0
    while i < e.length() {
      let pair : Array[Value] = [e[i], e[i]]
      out.push(make_array(rt, pair))
      i = i + 1
    }
    return Ok(ch27_make_iterator(rt, out))
  }
  not_impl(rt, "Set.prototype." + m)
}

// ---------------------------------------------------------------------------
// WeakMap / WeakSet (object keys only).

///|
fn ch24_is_object_key(v : Value) -> Bool {
  match v {
    VObj(_) => true
    VFunc(_) => true
    VNative(_) => true
    _ => false
  }
}

///|
fn call_weakmap_method(
  rt : RT,
  this_v : Value,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  let id = obj_id_of(this_v)
  if ch24_valid_obj(rt, id, "WeakMap") == false {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "WeakMap.prototype method called on incompatible receiver",
        ),
      ),
    )
  }
  if m == "set" {
    let key = arg(args, 0)
    if ch24_is_object_key(key) == false {
      return Err(
        FThrow(error_obj(rt, "TypeError", "Invalid value used as weak map key")),
      )
    }
    let val = arg(args, 1)
    let idx = ch24_pair_find(rt, id, key)
    if idx >= 0 {
      rt.objs[id].elems[idx + 1] = val
    } else {
      rt.objs[id].elems.push(key)
      rt.objs[id].elems.push(val)
    }
    return Ok(this_v)
  }
  if m == "get" {
    let key = arg(args, 0)
    if ch24_is_object_key(key) == false {
      return Ok(VUndefined)
    }
    let idx = ch24_pair_find(rt, id, key)
    if idx >= 0 {
      return Ok(rt.objs[id].elems[idx + 1])
    }
    return Ok(VUndefined)
  }
  if m == "has" {
    let key = arg(args, 0)
    if ch24_is_object_key(key) == false {
      return Ok(VBool(false))
    }
    return Ok(VBool(ch24_pair_find(rt, id, key) >= 0))
  }
  if m == "delete" {
    let key = arg(args, 0)
    if ch24_is_object_key(key) == false {
      return Ok(VBool(false))
    }
    let idx = ch24_pair_find(rt, id, key)
    if idx >= 0 {
      ch24_pair_delete(rt, id, idx)
      return Ok(VBool(true))
    }
    return Ok(VBool(false))
  }
  not_impl(rt, "WeakMap.prototype." + m)
}

///|
fn call_weakset_method(
  rt : RT,
  this_v : Value,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  let id = obj_id_of(this_v)
  if ch24_valid_obj(rt, id, "WeakSet") == false {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "WeakSet.prototype method called on incompatible receiver",
        ),
      ),
    )
  }
  if m == "add" {
    let key = arg(args, 0)
    if ch24_is_object_key(key) == false {
      return Err(
        FThrow(error_obj(rt, "TypeError", "Invalid value used in weak set")),
      )
    }
    let idx = ch24_single_find(rt, id, key)
    if idx < 0 {
      rt.objs[id].elems.push(key)
    }
    return Ok(this_v)
  }
  if m == "has" {
    let key = arg(args, 0)
    if ch24_is_object_key(key) == false {
      return Ok(VBool(false))
    }
    return Ok(VBool(ch24_single_find(rt, id, key) >= 0))
  }
  if m == "delete" {
    let key = arg(args, 0)
    if ch24_is_object_key(key) == false {
      return Ok(VBool(false))
    }
    let idx = ch24_single_find(rt, id, key)
    if idx >= 0 {
      ch24_single_delete(rt, id, idx)
      return Ok(VBool(true))
    }
    return Ok(VBool(false))
  }
  not_impl(rt, "WeakSet.prototype." + m)
}

// ---------------------------------------------------------------------------
// Constructors.

///|
fn ch24_map_from_entries(
  rt : RT,
  id : Int32,
  iterable : Value,
) -> Result[Unit, Flow] {
  if is_array(rt, iterable) == false {
    return Ok(())
  }
  let els = array_elems(rt, iterable)
  let mut i = 0
  while i < els.length() {
    let entry = els[i]
    if is_array(rt, entry) == false {
      return Err(
        FThrow(
          error_obj(rt, "TypeError", "Iterator value is not an entry object"),
        ),
      )
    }
    let pair = array_elems(rt, entry)
    let k = if pair.length() > 0 { pair[0] } else { VUndefined }
    let v = if pair.length() > 1 { pair[1] } else { VUndefined }
    let idx = ch24_pair_find(rt, id, k)
    if idx >= 0 {
      rt.objs[id].elems[idx + 1] = v
    } else {
      rt.objs[id].elems.push(k)
      rt.objs[id].elems.push(v)
    }
    i = i + 1
  }
  Ok(())
}

///|
fn ch24_set_from_values(
  rt : RT,
  id : Int32,
  iterable : Value,
) -> Result[Unit, Flow] {
  if is_array(rt, iterable) == false {
    return Ok(())
  }
  let els = array_elems(rt, iterable)
  let mut i = 0
  while i < els.length() {
    let v = els[i]
    if ch24_single_find(rt, id, v) < 0 {
      rt.objs[id].elems.push(v)
    }
    i = i + 1
  }
  Ok(())
}

///|
fn ch24_new_map(rt : RT, args : Array[Value]) -> Result[Value, Flow] {
  let id = new_obj(rt, "Map", proto_of(rt, "Map"))
  set_prop(rt, id, "size", VNum(0.0))
  if args.length() > 0 && is_nullish(args[0]) == false {
    let _ = match ch24_map_from_entries(rt, id, args[0]) {
      Ok(u) => u
      Err(e) => return Err(e)
    }
  }
  ch24_sync_size(rt, id, true)
  Ok(VObj(id))
}

///|
fn ch24_new_set(rt : RT, args : Array[Value]) -> Result[Value, Flow] {
  let id = new_obj(rt, "Set", proto_of(rt, "Set"))
  set_prop(rt, id, "size", VNum(0.0))
  if args.length() > 0 && is_nullish(args[0]) == false {
    let _ = match ch24_set_from_values(rt, id, args[0]) {
      Ok(u) => u
      Err(e) => return Err(e)
    }
  }
  ch24_sync_size(rt, id, false)
  Ok(VObj(id))
}

///|
fn ch24_new_weakmap(rt : RT, args : Array[Value]) -> Result[Value, Flow] {
  let id = new_obj(rt, "WeakMap", proto_of(rt, "WeakMap"))
  if args.length() > 0 && is_nullish(args[0]) == false && is_array(rt, args[0]) {
    let _ = match ch24_map_from_entries(rt, id, args[0]) {
      Ok(u) => u
      Err(e) => return Err(e)
    }
  }
  Ok(VObj(id))
}

///|
fn ch24_new_weakset(rt : RT, args : Array[Value]) -> Result[Value, Flow] {
  let id = new_obj(rt, "WeakSet", proto_of(rt, "WeakSet"))
  if args.length() > 0 && is_nullish(args[0]) == false && is_array(rt, args[0]) {
    let els = array_elems(rt, args[0])
    let mut i = 0
    while i < els.length() {
      if ch24_is_object_key(els[i]) == false {
        return Err(
          FThrow(error_obj(rt, "TypeError", "Invalid value used in weak set")),
        )
      }
      if ch24_single_find(rt, id, els[i]) < 0 {
        rt.objs[id].elems.push(els[i])
      }
      i = i + 1
    }
  }
  Ok(VObj(id))
}

// ---------------------------------------------------------------------------
// Clause 24 entry points.

///|
fn call_ch24(
  rt : RT,
  this_v : Value,
  name : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if name == "Map" {
    return ch24_new_map(rt, args)
  }
  if name == "Set" {
    return ch24_new_set(rt, args)
  }
  if name == "WeakMap" {
    return ch24_new_weakmap(rt, args)
  }
  if name == "WeakSet" {
    return ch24_new_weakset(rt, args)
  }
  if slice_str(name, 0, 14) == "Map.prototype." {
    return call_map_method(rt, this_v, slice_str(name, 14, name.length()), args)
  }
  if slice_str(name, 0, 14) == "Set.prototype." {
    return call_set_method(rt, this_v, slice_str(name, 14, name.length()), args)
  }
  if slice_str(name, 0, 18) == "WeakMap.prototype." {
    return call_weakmap_method(
      rt,
      this_v,
      slice_str(name, 18, name.length()),
      args,
    )
  }
  if slice_str(name, 0, 18) == "WeakSet.prototype." {
    return call_weakset_method(
      rt,
      this_v,
      slice_str(name, 18, name.length()),
      args,
    )
  }
  not_impl(rt, name)
}

///|
fn new_ch24(rt : RT, name : String, args : Array[Value]) -> Result[Value, Flow] {
  if name == "Map" {
    return ch24_new_map(rt, args)
  }
  if name == "Set" {
    return ch24_new_set(rt, args)
  }
  if name == "WeakMap" {
    return ch24_new_weakmap(rt, args)
  }
  if name == "WeakSet" {
    return ch24_new_weakset(rt, args)
  }
  not_impl(rt, name)
}

///|
/// 24.1 Map / 24.2 Set / 24.3 WeakMap / 24.4 WeakSet.
fn init_ch24(rt : RT) -> Unit {
  let mp = proto_of(rt, "Map")
  let mm : Array[String] = [
    "set", "get", "has", "delete", "clear", "forEach", "keys", "values", "entries",
  ]
  let mut mi = 0
  while mi < mm.length() {
    def(rt, mp, mm[mi], "Map.prototype." + mm[mi])
    mi = mi + 1
  }
  // 24.1.3.9 / 24.2.3.10: @@iterator is the SAME function as entries/values.
  let iter_key = to_property_key(VSymbol("Symbol.iterator"), rt)
  set_prop(rt, mp, iter_key, VNative("Map.prototype.entries"))
  ch20_set_flags(rt, VObj(mp), iter_key, true, false, true)
  set_global(rt, "Map", make_native_func(rt, "Map", "Map", "Map"))

  let stp = proto_of(rt, "Set")
  let stm : Array[String] = [
    "add", "has", "delete", "clear", "forEach", "values", "keys", "entries",
  ]
  let mut sti = 0
  while sti < stm.length() {
    def(rt, stp, stm[sti], "Set.prototype." + stm[sti])
    sti = sti + 1
  }
  set_prop(rt, stp, iter_key, VNative("Set.prototype.values"))
  ch20_set_flags(rt, VObj(stp), iter_key, true, false, true)
  set_global(rt, "Set", make_native_func(rt, "Set", "Set", "Set"))

  let wmp = proto_of(rt, "WeakMap")
  def(rt, wmp, "get", "WeakMap.prototype.get")
  def(rt, wmp, "set", "WeakMap.prototype.set")
  def(rt, wmp, "has", "WeakMap.prototype.has")
  def(rt, wmp, "delete", "WeakMap.prototype.delete")
  set_global(
    rt,
    "WeakMap",
    make_native_func(rt, "WeakMap", "WeakMap", "WeakMap"),
  )

  let wsp = proto_of(rt, "WeakSet")
  def(rt, wsp, "add", "WeakSet.prototype.add")
  def(rt, wsp, "has", "WeakSet.prototype.has")
  def(rt, wsp, "delete", "WeakSet.prototype.delete")
  set_global(
    rt,
    "WeakSet",
    make_native_func(rt, "WeakSet", "WeakSet", "WeakSet"),
  )
}
