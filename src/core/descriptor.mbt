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
  // 6.2.6.5 / jillclimb descriptor_read::Field::name: the SIX field
  // lookups happen in this exact order. A getter on an earlier field can
  // change a later field or its prototype chain, so reordering is
  // observable ("Only fields already observed are retained").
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
  // "Even when get conflicts with a data field, set must still be
  // observed" (AccessorField::Mixed): read BOTH fields first, and only
  // then apply the step 12/13 IsCallable checks.
  if spec_has_prop(rt, obj, "get") {
    let g = match descriptor_get(rt, obj, "get") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    d = { ..d, has_get: true, get: g, }
  }
  if spec_has_prop(rt, obj, "set") {
    let s = match descriptor_get(rt, obj, "set") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    d = { ..d, has_set: true, set: s, }
  }
  if d.has_get && is_callable(d.get) == false && (d.get is VUndefined) == false {
    return Err(desc_type_error(rt, "Getter must be a function"))
  }
  if d.has_set && is_callable(d.set) == false && (d.set is VUndefined) == false {
    return Err(desc_type_error(rt, "Setter must be a function"))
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
  current_enumerable : Bool,
  current_writable : Bool,
  current_is_accessor : Bool,
  current_value : Value,
  current_get : Value,
  current_set : Value,
  d : Desc,
) -> Bool {
  // 10.1.6.3 ValidateAndApplyPropertyDescriptor, steps 2-4.
  if current_configurable {
    return true
  }
  // 2.a: cannot make a non-configurable property configurable.
  if d.has_configurable && d.configurable {
    return false
  }
  // 2.b: cannot change [[Enumerable]].
  if d.has_enumerable && d.enumerable != current_enumerable {
    return false
  }
  // 2.c: cannot switch between data and accessor descriptors.
  if is_generic_descriptor(d) == false &&
    is_accessor_descriptor(d) != current_is_accessor {
    return false
  }
  if current_is_accessor {
    // 2.d: accessor halves must compare with SameValue (function identity).
    if d.has_get && spec_same_value(d.get, current_get) == false {
      return false
    }
    if d.has_set && spec_same_value(d.set, current_set) == false {
      return false
    }
    return true
  }
  if current_writable == false {
    // 2.e: a non-writable data property cannot become writable, and its
    // value can only be redefined with the SameValue. strict_eq is ===
    // (NaN !== NaN, -0 === +0); the spec uses 7.2.11 SameValue.
    if d.has_writable && d.writable {
      return false
    }
    if d.has_value && spec_same_value(current_value, d.value) == false {
      return false
    }
  }
  true
}
