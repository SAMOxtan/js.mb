///|
/// 7.3.20 SpeciesConstructor / 25.2.3.13 ArrayBuffer.prototype.slice /
/// 25.3.3.4 SharedArrayBuffer.prototype.slice.
///
/// One channel shared by both intrinsic slice implementations, with the
/// 2026 immutable / resizable / detached result checks in a single exit.

///|
/// 7.3.20 SpeciesConstructor(O, defaultConstructor): Get(O,"constructor")
/// → Get(C,@@species) → IsConstructor, each Get exactly once.
fn ab_species_constructor(
  rt : RT,
  o : Value,
  default_ctor : Value,
) -> Result[Value, Flow] {
  let c = match get_prop_accessor(rt, o, "constructor") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if c is VUndefined {
    return Ok(default_ctor)
  }
  let is_obj = match c {
    VObj(_) | VFunc(_) | VNative(_) => true
    _ => false
  }
  if is_obj == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "constructor is not an object")),
    )
  }
  let key = to_property_key(VSymbol("Symbol.species"), rt)
  let s = match get_prop_accessor(rt, c, key) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if is_nullish(s) {
    return Ok(default_ctor)
  }
  if is_constructor_value(rt, s) == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "@@species is not a constructor")),
    )
  }
  Ok(s)
}

///|
/// 25.2.3.13 steps 17-25: validate the Construct result before the copy.
/// Requires [[ArrayBufferData]], non-detached, non-immutable, enough bytes,
/// and (for a resizable result) a consistent max byte length.
fn ab_validate_slice_result(
  rt : RT,
  v : Value,
  newlen : Int32,
) -> Result[Int32, Flow] {
  let id = obj_id_of(v)
  let ok = id >= 0 &&
    id < rt.objs.length() &&
    get_prop(rt, id, "_abData") is VBool(true) &&
    (
      rt.objs[id].kind == "ArrayBuffer" ||
      rt.objs[id].kind == "SharedArrayBuffer"
    )
  if ok == false {
    return Err(
      FThrow(
        error_obj(rt, "TypeError", "species did not return an ArrayBuffer"),
      ),
    )
  }
  if ab_is_detached(rt, id) {
    return Err(FThrow(error_obj(rt, "TypeError", "Detached ArrayBuffer")))
  }
  if ab_is_immutable(rt, id) {
    return Err(FThrow(error_obj(rt, "TypeError", "Immutable ArrayBuffer")))
  }
  if ab_size(rt, id) < newlen {
    return Err(
      FThrow(error_obj(rt, "TypeError", "species result is too short")),
    )
  }
  // A resizable result is created with its max byte length and then
  // re-lengthened to newLen (SetArrayBufferLength), leaving its id stable.
  match get_prop(rt, id, "_maxByteLength") {
    VNum(_) => {
      while ab_size(rt, id) > newlen {
        let _ = rt.objs[id].elems.pop()
      }
      set_prop(rt, id, "byteLength", VNum(newlen.to_double()))
    }
    _ => ()
  }
  Ok(id)
}

///|
/// 25.2.3.13 / 25.3.3.4: species-aware byte slice for both ArrayBuffer
/// kinds. `start` and `newlen` are already computed by the caller in
/// ToIntegerOrInfinity order.
fn ab_species_slice(
  rt : RT,
  this_v : Value,
  src_id : Int32,
  start : Int32,
  newlen : Int32,
) -> Result[Value, Flow] {
  let kind = rt.objs[src_id].kind
  let default_ctor = get_prop(
    rt,
    rt.global[0],
    if kind == "SharedArrayBuffer" {
      "SharedArrayBuffer"
    } else {
      "ArrayBuffer"
    },
  )
  let ctor = match ab_species_constructor(rt, this_v, default_ctor) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let new_v = match construct(rt, ctor, [VNum(newlen.to_double())]) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // 25.2.3.13 step 19 / 25.3.3.4: SameValue(new, O) is a TypeError.
  // A @@species constructor returning the receiver itself otherwise
  // passed validation and copied the buffer in place.
  if strict_eq(new_v, this_v) {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "species constructor returned the same ArrayBuffer",
        ),
      ),
    )
  }
  let nid = match ab_validate_slice_result(rt, new_v, newlen) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let mut i = 0
  while i < newlen {
    ab_set_byte(rt, nid, i, ab_get_byte(rt, src_id, start + i))
    i = i + 1
  }
  Ok(VObj(nid))
}
