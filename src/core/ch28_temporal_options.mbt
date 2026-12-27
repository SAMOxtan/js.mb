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
///
/// 13.42 GetOptionsObject / 13.43 GetOption: each option is read exactly
/// once, in the order mandated by the calling abstract operation, and
/// ToString is applied to every non-undefined value (Symbol throws
/// TypeError first). `TemporalHelpers.checkStringOptionWrongType` asserts
/// precisely this: null / Boolean / Number / BigInt / plain object become
/// strings that fail the enum check (RangeError), Symbol is TypeError.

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
/// 13.4x GetTemporalUnitValuedOption's "time" unit group: the six
/// sub-day units (singular + plural). ToTemporalRoundingOptions passes
/// this group for smallestUnit, so `round("week")` / `round("day")`
/// are RangeErrors even though tm_unit_valid accepts them as general
/// TemporalUnits. Mirrors the `time_unit` predicate in
/// tm_check_increment_value (ch28_temporal_round.mbt).
fn tm_time_unit_valid(s : String) -> Bool {
  s == "hour" ||
  s == "hours" ||
  s == "minute" ||
  s == "minutes" ||
  s == "second" ||
  s == "seconds" ||
  s == "millisecond" ||
  s == "milliseconds" ||
  s == "microsecond" ||
  s == "microseconds" ||
  s == "nanosecond" ||
  s == "nanoseconds"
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
/// 13.43 GetOption enum grammar for a key. Keys with no value grammar
/// (`relativeTo`, `roundingIncrement`, `timeZone`, …) are read for their
/// observable order but never range-checked here; their own abstract
/// operation performs the conversion.
fn tm_option_valid(key : String, s : String, for_to_string : Bool) -> Bool {
  if key == "largestUnit" {
    return tm_unit_valid(s, true)
  }
  if key == "smallestUnit" {
    return tm_unit_valid(s, false)
  }
  if key == "roundingMode" {
    return tm_rounding_mode_valid(s)
  }
  if key == "overflow" {
    return s == "constrain" || s == "reject"
  }
  if key == "disambiguation" {
    return s == "compatible" || s == "earlier" || s == "later" || s == "reject"
  }
  if key == "offset" {
    // 28.x GetTemporalOffsetOption (from/with) accepts four values, while
    // 28.x TemporalZonedDateTimeString's GetTemporalShowOffsetOption accepts
    // only "auto" / "never". The same property key has two grammars.
    return if for_to_string {
      s == "auto" || s == "never"
    } else {
      s == "prefer" || s == "use" || s == "ignore" || s == "reject"
    }
  }
  if key == "calendarName" {
    return s == "auto" || s == "always" || s == "never" || s == "critical"
  }
  if key == "timeZoneName" {
    return s == "auto" || s == "never" || s == "critical"
  }
  if key == "fractionalSecondDigits" {
    return s == "auto" ||
      s == "0" ||
      s == "1" ||
      s == "2" ||
      s == "3" ||
      s == "4" ||
      s == "5" ||
      s == "6" ||
      s == "7" ||
      s == "8" ||
      s == "9"
  }
  true
}

///|
/// 10.1.8 [[Get]] for every Temporal-observable property read. The plain
/// `get_value_prop` fast path inspects data properties only; official
/// `propertyBagObserver` / `toPrimitiveObserver` fixtures install accessor
/// descriptors, so option bags and field bags MUST go through the accessor
/// channel (getter runs with the original receiver, abrupt completions
/// propagate). This is the single boundary between the Temporal algorithm
/// layer and the object internal methods.
fn tm_get_value(rt : RT, v : Value, key : String) -> Result[Value, Flow] {
  get_prop_accessor(rt, v, key)
}

///|
/// 13.43 GetOption: read one property, apply ToString, and validate the
/// enum. Returns the converted String (empty when the option is absent).
/// `get_value_prop` observes `get <key>`, `get <key>.toString`,
/// `call <key>.toString` in that order, matching the official
/// order-of-operations fixtures.
fn tm_opt_read(
  rt : RT,
  options : Value,
  key : String,
  for_to_string : Bool,
) -> Result[String, Flow] {
  let v = match tm_get_value(rt, options, key) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if v is VUndefined {
    return Ok("")
  }
  let s = match v {
    VSymbol(_) =>
      return Err(
        FThrow(error_obj(rt, "TypeError", key + " cannot be a Symbol")),
      )
    VStr(x) => x
    _ =>
      match to_string_checked(v, rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
  }
  if tm_option_valid(key, s, for_to_string) {
    Ok(s)
  } else {
    Err(FThrow(error_obj(rt, "RangeError", "invalid " + key + " option")))
  }
}

///|
/// 13.43 GetTemporalOverflowOption, invoked ONLY after the field bag has
/// been read (order-of-operations.js / options-read-before-algorithmic-
/// validation.js). VUndefined means the caller has no options object, so
/// the default "constrain" applies without any observable Get.
fn tm_overflow_of(rt : RT, options : Value) -> Result[String, Flow] {
  if options is VUndefined {
    return Ok("constrain")
  }
  // 13.46 GetOptionsObject: a primitive options argument is a
  // TypeError, but only AFTER the caller has observed the item's
  // fields (from/order-of-operations.js). Every call site of this
  // helper is already past PrepareTemporalFields / ToTemporalDurationRecord.
  match tm_opt_type(rt, options) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  match tm_opt_read(rt, options, "overflow", false) {
    Ok(x) => Ok(if x == "" { "constrain" } else { x })
    Err(e) => Err(e)
  }
}

///|
/// Validate the observable options grammar of one Temporal call.
/// `tm_opt_type` handles the primitive-options TypeError first, then each
/// key is read in the order of the calling abstract operation. A missing
/// key keeps its default, so an empty object or function object stays
/// valid (`compare/options-object.js`).
fn tm_options_check(rt : RT, m : String, options : Value) -> Result[Unit, Flow] {
  let sink : Array[String] = []
  tm_options_check_capture(rt, m, options, sink)
}

///|
/// Same observable option-read order as tm_options_check, but KEEPS the
/// resolved string values so the operation layer can act on an option that
/// was already read once (ToTemporalZonedDateTimeRecord reads `offset`
/// before overflow; reading it again would double the getter sequence in
/// from/order-of-operations.js).
fn tm_options_check_capture(
  rt : RT,
  m : String,
  options : Value,
  out : Array[String],
) -> Result[Unit, Flow] {
  match tm_opt_type(rt, options) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  if options is VUndefined {
    return Ok(())
  }
  // 13.46 GetDifferenceSettings and 13.47/13.48 read options in a fixed
  // order (largestUnit, roundingIncrement, roundingMode, smallestUnit);
  // Duration.prototype.round additionally reads relativeTo through
  // ToRelativeTemporalObject before GetDifferenceSettings. The remaining
  // operations expose only `overflow` (from) or `relativeTo` (compare).
  let keys : Array[String] = if m == "since" ||
    m == "until" ||
    m == "difference" {
    ["largestUnit", "roundingIncrement", "roundingMode", "smallestUnit"]
  } else if m == "round" {
    [
      "largestUnit", "relativeTo", "roundingIncrement", "roundingMode", "smallestUnit",
    ]
  } else if m == "roundPoint" {
    // 28.x time-point round() (Instant / PlainTime / PlainDateTime / ZDT)
    // reads only these three options. Duration.round's largestUnit /
    // relativeTo are read through GetDifferenceSettings instead.
    ["roundingIncrement", "roundingMode", "smallestUnit"]
  } else if m == "withZDT" {
    // 28.x ZonedDateTime.prototype.with: disambiguation then offset;
    // GetTemporalOverflowOption is read LAST by tm_with's ZDT branch via
    // tm_overflow_of (which also supplies the value), so reading it here
    // would duplicate the observable get/call toString sequence.
    ["disambiguation", "offset"]
  } else if m == "fromZDT" {
    // 28.x ZonedDateTime.from: disambiguation / offset are read BEFORE
    // algorithmic validation; overflow is read by tm_plain_from_bag's
    // tm_overflow_of (after PrepareTemporalFields), so the full observed
    // order is disambiguation -> offset -> overflow with no duplicate.
    ["disambiguation", "offset"]
  } else if m == "from" {
    // 28.x GetTemporalOverflowOption: from() reads it in the static layer.
    ["overflow"]
  } else if m == "add" || m == "subtract" || m == "with" {
    // The dispatch entry already reads overflow once in its has_ov arm to
    // obtain the value. Reading it here as well doubles the observable
    // get/call toString sequence (checkStringOptionWrongType's
    // "order of operations" assertion). Keep tm_opt_type above, skip
    // GetOption here.
    []
  } else if m == "compare" {
    ["relativeTo"]
  } else {
    []
  }
  let mut i = 0
  while i < keys.length() {
    // 28.x ToRelativeTemporalObject: `relativeTo` is a plain Get, NOT
    // a GetOption (GetOption would ToString the object, adding
    // @@toPrimitive / toString / @@toStringTag observations that
    // Duration/compare/order-of-operations.js forbids).
    if keys[i] == "relativeTo" {
      match tm_get_value(rt, options, keys[i]) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
      out.push("")
    } else if keys[i] == "roundingIncrement" {
      match tm_opt_read_with_conversion(rt, options, keys[i]) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
      out.push("")
    } else {
      match tm_opt_read(rt, options, keys[i], false) {
        Ok(x) => out.push(x)
        Err(e) => return Err(e)
      }
    }
    i = i + 1
  }
  Ok(())
}

///|
/// `roundingIncrement` is a GetRoundingIncrementOption (ToNumber), not a
/// string enum. Read it for observable order and let the operation layer
/// perform the numeric validation, so an abrupt `valueOf` propagates in
/// the same position as the official fixture expects.
fn tm_opt_read_with_conversion(
  rt : RT,
  options : Value,
  key : String,
) -> Result[Unit, Flow] {
  if key == "roundingIncrement" {
    let v = match tm_get_value(rt, options, key) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if v is VUndefined {
      return Ok(())
    }
    let _ = match to_number_checked(v, rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(())
  }
  match tm_opt_read(rt, options, key, false) {
    Ok(_) => Ok(())
    Err(e) => Err(e)
  }
}
