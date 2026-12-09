fn call_regexp_method(rt : RT, this_v : Value, m : String, args : Array[Value]) -> Result[Value, Flow] {
  let id = obj_id_of(this_v)
  let pat = if id >= 0 { to_string(get_prop(rt, id, "_pattern"), rt) } else { "" }
  let s = to_string(arg(args, 0), rt)
  if m == "test" { return Ok(VBool(str_contains(s, pat))) }
  if m == "exec" {
    if str_contains(s, pat) == false { return Ok(VNull) }
    let one : Array[Value] = [VStr(pat)]
    return Ok(make_array(rt, one))
  }
  if m == "toString" { return Ok(VStr("/" + pat + "/")) }
  not_impl(rt, "RegExp.prototype." + m)
}


// ---------------------------------------------------------------------------
// Clause 22 entry points (RegExp) and the ch22_text <-> ch22_regexp contract.

/// Contract for clause-22 text methods that accept a RegExp argument.
/// Returns VNull when there is no match, otherwise the exec result array.
pub fn ch22_regex_exec(rt : RT, re : Value, s : String) -> Result[Value, Flow] {
  call_regexp_method(rt, re, "exec", [VStr(s)])
}

/// Contract: is `v` a RegExp instance?
pub fn ch22_is_regexp(rt : RT, v : Value) -> Bool {
  let id = obj_id_of(v)
  id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "RegExp"
}

fn call_ch22_regexp(rt : RT, this_v : Value, name : String, args : Array[Value]) -> Result[Value, Flow] {
  if name == "RegExp" { return new_ch22_regexp(rt, name, args) }
  if slice_str(name, 0, 17) == "RegExp.prototype." {
    return call_regexp_method(rt, this_v, slice_str(name, 17, name.length()), args)
  }
  not_impl(rt, name)
}

fn new_ch22_regexp(rt : RT, name : String, args : Array[Value]) -> Result[Value, Flow] {
  if name == "RegExp" {
    let id = new_obj(rt, "RegExp", proto_of(rt, "RegExp"))
    set_prop(rt, id, "_pattern", VStr(to_string(arg(args, 0), rt)))
    return Ok(VObj(id))
  }
  not_impl(rt, name)
}

/// 22.2 RegExp.
fn init_ch22_regexp(rt : RT) -> Unit {
  let rp = proto_of(rt, "RegExp")
  def(rt, rp, "test", "RegExp.prototype.test")
  def(rt, rp, "exec", "RegExp.prototype.exec")
  def(rt, rp, "toString", "RegExp.prototype.toString")
  set_global(rt, "RegExp", make_native_func(rt, "RegExp", "RegExp", "RegExp"))
}
