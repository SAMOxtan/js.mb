///|
/// ECMA-262 clause 28 — GetOption / GetTemporalUnit validation.
///
/// Every Temporal operation that accepts an options bag must reject an
/// unknown `smallestUnit` / `largestUnit` / `roundingMode` / `overflow`
/// with RangeError, and a non-string (non-undefined) option value with
/// TypeError. Centralising that grammar here keeps `tm_dispatch` free of
/// option-string tables and makes the generated `roundingmode-*`,
/// `smallestunit-*`, `overflow-*` and `options-wrong-type` families
/// observable without per-method duplication.

///|
/// 28.x TemporalUnit names accepted by smallestUnit. `largestUnit` adds
/// "auto"; "era"/"eraYear" are deliberately NOT valid units.
fn tm_unit_valid(s : String, allow_auto : Bool) -> Bool {
  let units : Array[String] = [
    "year", "years", "month", "months", "week", "weeks", "day", "days", "hour", "hours",
    "minute", "minutes", "second", "seconds", "millisecond", "milliseconds", "microsecond",
    "microseconds", "nanosecond", "nanoseconds",
  ]
  let mut i = 0
  while i < units.length() {
    if units[i] == s {
      return true
    }
    i = i + 1
  }
  allow_auto && s == "auto"
}

///|
/// 28.x GetRoundingModeOption: exactly nine case-sensitive names.
fn tm_rounding_mode_valid(s : String) -> Bool {
  let modes : Array[String] = [
    "ceil", "floor", "expand", "trunc", "halfCeil", "halfFloor", "halfExpand", "halfTrunc",
    "halfEven",
  ]
  let mut i = 0
  while i < modes.length() {
    if modes[i] == s {
      return true
    }
    i = i + 1
  }
  false
}

///|
fn tm_opt_str_check(
  rt : RT,
  options : Value,
  key : String,
  valid : (String) -> Bool,
) -> Result[Unit, Flow] {
  let v = get_value_prop(rt, options, key)
  if v is VUndefined {
    return Ok(())
  }
  // 7.1.17 ToString is applied to every option value. A Symbol cannot be
  // converted (TypeError); every other primitive becomes a string that
  // fails the enum check (RangeError). TemporalHelpers.
  // checkStringOptionWrongType asserts exactly this for null, Boolean,
  // Number, BigInt and plain objects.
  let s = match v {
    VSymbol(_) =>
      return Err(
        FThrow(error_obj(rt, "TypeError", key + " cannot be a Symbol")),
      )
    VStr(x) => x
    _ => to_string(v, rt)
  }
  if valid(s) {
    Ok(())
  } else {
    Err(FThrow(error_obj(rt, "RangeError", "invalid " + key + " option")))
  }
}

///|
/// Validate the observable options grammar of one Temporal call.
/// `tm_opt_type` handles the primitive-options TypeError first, then each
/// present key is read (in spec order) and validated. A missing key keeps
/// its default, so an empty object or function object stays valid
/// (`compare/options-object.js`).
fn tm_options_check(
  rt : RT,
  _m : String,
  options : Value,
) -> Result[Unit, Flow] {
  match tm_opt_type(rt, options) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  if options is VUndefined {
    return Ok(())
  }
  match
    tm_opt_str_check(rt, options, "largestUnit", fn(s) {
      tm_unit_valid(s, true)
    }) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  match
    tm_opt_str_check(rt, options, "smallestUnit", fn(s) {
      tm_unit_valid(s, false)
    }) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  match tm_opt_str_check(rt, options, "roundingMode", tm_rounding_mode_valid) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  match
    tm_opt_str_check(rt, options, "overflow", fn(s) {
      s == "constrain" || s == "reject"
    }) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  // `relativeTo` has no value grammar beyond object/string coercion; its
  // presence is still observable (order-of-operations.js), so read it.
  let _ = get_value_prop(rt, options, "relativeTo")
  Ok(())
}
