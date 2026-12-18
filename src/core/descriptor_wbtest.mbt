///|
/// 6.2.6 Property Descriptor tests. Expectations recorded from Node v24.
fn dsc(src : String) -> String {
  match eval(src) {
    Ok(s) => s
    Err(e) => "ERR:" + e
  }
}

///|
test "desc 6.2.6.1-3: descriptor classification" {
  let base : Desc = {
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
  assert_eq(is_generic_descriptor(base), true)
  assert_eq(is_data_descriptor({ ..base, has_value: true, }), true)
  assert_eq(is_accessor_descriptor({ ..base, has_get: true, }), true)
  assert_eq(is_generic_descriptor({ ..base, has_get: true, }), false)
}

///|
test "desc 6.2.6.5: a non-callable getter is rejected" {
  assert_eq(
    str_contains(dsc("Object.defineProperty({}, 'x', {get: 1})"), "TypeError"),
    true,
  )
}

///|
test "desc 6.2.6.5: a non-callable setter is rejected" {
  assert_eq(
    str_contains(dsc("Object.defineProperty({}, 'x', {set: 2})"), "TypeError"),
    true,
  )
}

///|
test "desc 6.2.6.5: a data/accessor mixture is rejected" {
  assert_eq(
    str_contains(
      dsc("Object.defineProperty({}, 'x', {value: 1, get: function(){}})"),
      "TypeError",
    ),
    true,
  )
}

///|
test "desc 6.2.6.5: undefined getter and a real accessor are accepted" {
  assert_eq(
    str_contains(
      dsc("Object.defineProperty({}, 'x', {get: undefined})"),
      "TypeError",
    ),
    false,
  )
  assert_eq(
    str_contains(
      dsc(
        "Object.defineProperty({}, 'x', {get: function(){ return 7 }, configurable: true}); 'ok'",
      ),
      "ok",
    ),
    true,
  )
}

///|
test "desc 6.2.6.5: a non-object descriptor is rejected" {
  assert_eq(
    str_contains(dsc("Object.defineProperty({}, 'x', 1)"), "TypeError"),
    true,
  )
}

///|
test "desc 10.1.6.3: invariants on non-configurable properties" {
  let d : Desc = {
    has_value: true,
    value: VNum(2.0),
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
  // non-configurable + non-writable data property cannot change its value
  assert_eq(
    descriptor_invariants_hold(
      false,
      false,
      false,
      false,
      VNum(1.0),
      VUndefined,
      VUndefined,
      d,
    ),
    false,
  )
  // redefining with the SameValue is permitted (10.1.6.3)
  let same : Desc = { ..d, value: VNum(1.0), }
  assert_eq(
    descriptor_invariants_hold(
      false,
      false,
      false,
      false,
      VNum(1.0),
      VUndefined,
      VUndefined,
      same,
    ),
    true,
  )
  // a configurable property accepts the same descriptor
  assert_eq(
    descriptor_invariants_hold(
      true,
      false,
      false,
      false,
      VNum(1.0),
      VUndefined,
      VUndefined,
      d,
    ),
    true,
  )
}
