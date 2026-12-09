fn call_map_method(rt : RT, this_v : Value, m : String, args : Array[Value]) -> Result[Value, Flow] {
  let id = obj_id_of(this_v)
  if id < 0 { return Ok(VUndefined) }
  if m == "set" {
    set_prop(rt, id, "_" + to_string(arg(args, 0), rt), arg(args, 1))
    return Ok(this_v)
  }
  if m == "get" { return Ok(get_prop(rt, id, "_" + to_string(arg(args, 0), rt))) }
  if m == "has" { return Ok(VBool(has_prop(rt, id, "_" + to_string(arg(args, 0), rt)))) }
  if m == "delete" { return Ok(VBool(delete_prop(rt, id, "_" + to_string(arg(args, 0), rt)))) }
  if m == "clear" { return Ok(VUndefined) }
  not_impl(rt, "Map.prototype." + m)
}

fn call_set_method(rt : RT, this_v : Value, m : String, args : Array[Value]) -> Result[Value, Flow] {
  let id = obj_id_of(this_v)
  if id < 0 { return Ok(VUndefined) }
  let key = "_" + to_string(arg(args, 0), rt)
  if m == "add" {
    set_prop(rt, id, key, arg(args, 0))
    return Ok(this_v)
  }
  if m == "has" { return Ok(VBool(has_prop(rt, id, key))) }
  if m == "delete" { return Ok(VBool(delete_prop(rt, id, key))) }
  not_impl(rt, "Set.prototype." + m)
}


// ---------------------------------------------------------------------------
// Clause 24 entry points (Map / Set / WeakMap / WeakSet).

fn call_ch24(rt : RT, this_v : Value, name : String, args : Array[Value]) -> Result[Value, Flow] {
  if name == "Map" || name == "Set" || name == "WeakMap" || name == "WeakSet" {
    return new_ch24(rt, name, args)
  }
  if slice_str(name, 0, 14) == "Map.prototype." {
    return call_map_method(rt, this_v, slice_str(name, 14, name.length()), args)
  }
  if slice_str(name, 0, 14) == "Set.prototype." {
    return call_set_method(rt, this_v, slice_str(name, 14, name.length()), args)
  }
  not_impl(rt, name)
}

fn new_ch24(rt : RT, name : String, _args : Array[Value]) -> Result[Value, Flow] {
  if name == "Map" { return Ok(VObj(new_obj(rt, "Map", proto_of(rt, "Map")))) }
  if name == "Set" { return Ok(VObj(new_obj(rt, "Set", proto_of(rt, "Set")))) }
  if name == "WeakMap" { return Ok(VObj(new_obj(rt, "WeakMap", proto_of(rt, "WeakMap")))) }
  if name == "WeakSet" { return Ok(VObj(new_obj(rt, "WeakSet", proto_of(rt, "WeakSet")))) }
  not_impl(rt, name)
}

/// 24.1 Map / 24.2 Set / 24.3 WeakMap / 24.4 WeakSet.
fn init_ch24(rt : RT) -> Unit {
  let mp = proto_of(rt, "Map")
  let mm : Array[String] = ["set", "get", "has", "delete", "clear", "forEach", "keys", "values", "entries"]
  let mut mi = 0
  while mi < mm.length() {
    def(rt, mp, mm[mi], "Map.prototype." + mm[mi])
    mi = mi + 1
  }
  set_global(rt, "Map", make_native_func(rt, "Map", "Map", "Map"))
  let stp = proto_of(rt, "Set")
  let stm : Array[String] = ["add", "has", "delete", "clear", "forEach", "values", "entries"]
  let mut sti = 0
  while sti < stm.length() {
    def(rt, stp, stm[sti], "Set.prototype." + stm[sti])
    sti = sti + 1
  }
  set_global(rt, "Set", make_native_func(rt, "Set", "Set", "Set"))

  let wmp = proto_of(rt, "WeakMap")
  def(rt, wmp, "get", "WeakMap.prototype.get")
  def(rt, wmp, "set", "WeakMap.prototype.set")
  def(rt, wmp, "has", "WeakMap.prototype.has")
  def(rt, wmp, "delete", "WeakMap.prototype.delete")
  set_global(rt, "WeakMap", make_native_func(rt, "WeakMap", "WeakMap", "WeakMap"))
  let wsp = proto_of(rt, "WeakSet")
  def(rt, wsp, "add", "WeakSet.prototype.add")
  def(rt, wsp, "has", "WeakSet.prototype.has")
  def(rt, wsp, "delete", "WeakSet.prototype.delete")
  set_global(rt, "WeakSet", make_native_func(rt, "WeakSet", "WeakSet", "WeakSet"))
}
