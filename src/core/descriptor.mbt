///|
/// ECMA-262 17th edition, 6.2.6 The Property Descriptor Specification Type.
///
/// A Descriptor is a *specification* record, not a JS object. 6.2.6.5
/// ToPropertyDescriptor converts an ECMAScript object into one, rejecting
/// non-callable getter/setter values and data/accessor mixtures. 10.1.6.3
/// ValidateAndApplyPropertyDescriptor then checks the essential invariants.
priv struct Desc {
  has_value : Bool
  value : Value
  has_writable : Bool
  writable : Bool
  has_get : Bool
  get : Value
  has_set : Bool
  set : Value
  has_enumerable : Bool
  enumerable : Bool
  has_configurable : Bool
  configurable : Bool
}

///|
/// 6.2.6.1 IsAccessorDescriptor.
fn is_accessor_descriptor(d : Desc) -> Bool {
  d.has_get || d.has_set
}

///|
/// 6.2.6.2 IsDataDescriptor.
fn is_data_descriptor(d : Desc) -> Bool {
  d.has_value || d.has_writable
}

///|
/// 6.2.6.3 IsGenericDescriptor.
fn is_generic_descriptor(d : Desc) -> Bool {
  is_accessor_descriptor(d) == false && is_data_descriptor(d) == false
}

///|
fn is_callable(v : Value) -> Bool {
  match v {
    VFunc(_) | VNative(_) => true
    _ => false
  }
}

///|
fn desc_type_error(rt : RT, msg : String) -> Flow {
  FThrow(error_obj(rt, "TypeError", msg))
}

///|
/// 6.2.6.5 reads each field with Get(Obj, key), not a raw own-property
/// lookup: the field may be an inherited data property or an accessor whose
/// getter must run (and whose abrupt completion must propagate). Reusing the
/// evaluator's [[Get]] keeps one implementation of OrdinaryGet.
fn descriptor_get(rt : RT, obj : Value, key : String) -> Result[Value, Flow] {
  get_prop_accessor(rt, obj, key)
}

///|
/// 6.2.6.5 ToPropertyDescriptor ( Obj ). All six fields are optional; a
/// present getter/setter must be callable or `undefined`. A Descriptor that
/// is both a data and an accessor descriptor is invalid (6.2.6.5 step 9).
fn to_property_descriptor(rt : RT, obj : Value) -> Result[Desc, Flow] {
  match obj {
    VObj(_) | VFunc(_) | VNative(_) => ()
    _ =>
      return Err(desc_type_error(rt, "Property description must be an object"))
  }
  let mut d : Desc = {
    has_value: false,
    value: VUndefined,
    has_writable: false,
    writable: false,
    has_get: false,
    get: VUndefined,
    has_set: false,
    set: VUndefined,
    has_enumerable: false,
    enumerable: false,
    has_configurable: false,
    configurable: false,
  }
  if spec_has_prop(rt, obj, "value") {
    let v = match descriptor_get(rt, obj, "value") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    d = { ..d, has_value: true, value: v, }
  }
  if spec_has_prop(rt, obj, "writable") {
    let v = match descriptor_get(rt, obj, "writable") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    d = { ..d, has_writable: true, writable: to_boolean(v, rt), }
  }
  if spec_has_prop(rt, obj, "get") {
    let g = match descriptor_get(rt, obj, "get") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if is_callable(g) == false && (g is VUndefined) == false {
      return Err(desc_type_error(rt, "Getter must be a function"))
    }
    d = { ..d, has_get: true, get: g, }
  }
  if spec_has_prop(rt, obj, "set") {
    let s = match descriptor_get(rt, obj, "set") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if is_callable(s) == false && (s is VUndefined) == false {
      return Err(desc_type_error(rt, "Setter must be a function"))
    }
    d = { ..d, has_set: true, set: s, }
  }
  if spec_has_prop(rt, obj, "enumerable") {
    let v = match descriptor_get(rt, obj, "enumerable") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    d = { ..d, has_enumerable: true, enumerable: to_boolean(v, rt), }
  }
  if spec_has_prop(rt, obj, "configurable") {
    let v = match descriptor_get(rt, obj, "configurable") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    d = { ..d, has_configurable: true, configurable: to_boolean(v, rt), }
  }
  // 6.2.6.5 step 9: a Descriptor may not be both data and accessor.
  if is_data_descriptor(d) && is_accessor_descriptor(d) {
    return Err(
      desc_type_error(
        rt, "Invalid property descriptor. Cannot both specify accessors and a value or writable attribute",
      ),
    )
  }
  Ok(d)
}

///|
/// 10.1.6.3 ValidateAndApplyPropertyDescriptor (invariant subset):
/// a non-configurable, non-writable data property cannot be redefined; a
/// non-configurable accessor cannot be converted to a data property (or vice
/// versa). Returns false when the change must be rejected.
fn descriptor_invariants_hold(
  current_configurable : Bool,
  current_writable : Bool,
  current_is_accessor : Bool,
  current_value : Value,
  d : Desc,
) -> Bool {
  if current_configurable {
    return true
  }
  if d.has_configurable && d.configurable {
    return false
  }
  if current_is_accessor {
    if is_data_descriptor(d) {
      return false
    }
  } else if current_writable == false {
    if is_accessor_descriptor(d) {
      return false
    }
    // 10.1.6.3: redefining with the SameValue is permitted even on a
    // non-writable, non-configurable data property.
    if d.has_value && strict_eq(current_value, d.value) == false {
      return false
    }
    if d.has_writable && d.writable {
      return false
    }
  }
  true
}
