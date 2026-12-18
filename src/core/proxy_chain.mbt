/// 10.5.x: trap 缺失时执行 target.[[X]]; when the target is itself a
/// Proxy the internal method recursively enters the inner Proxy. Walk the
/// [[ProxyTarget]] chain once for trap lookup and once for the ordinary
/// fallback landing point.

///|
fn proxy_chain_trap(
  rt : RT,
  id : Int32,
  name : String,
  owner_out : Array[Int32],
) -> Result[Value?, Flow] {
  let mut cur = id
  let mut hops = 0
  while cur >= 0 &&
        cur < rt.objs.length() &&
        rt.objs[cur].kind == "Proxy" &&
        hops < 32 {
    match proxy_trap(rt, cur, name) {
      Ok(Some(t)) => {
        owner_out.push(cur)
        return Ok(Some(t))
      }
      Ok(None) => ()
      Err(e) => return Err(e)
    }
    match proxy_target(rt, cur) {
      VObj(nxt) => cur = nxt
      _ => return Ok(None)
    }
    hops += 1
  }
  Ok(None)
}

///|
/// The innermost non-Proxy target: the landing point of the ordinary
/// algorithm after every trap in the chain is absent (10.5.x fallback).
fn proxy_chain_leaf(rt : RT, id : Int32) -> Value {
  let mut v : Value = VObj(id)
  let mut hops = 0
  while hops < 32 {
    let oid = obj_id_of(v)
    if oid < 0 || oid >= rt.objs.length() || rt.objs[oid].kind != "Proxy" {
      return v
    }
    v = proxy_target(rt, oid)
    hops += 1
  }
  v
}
