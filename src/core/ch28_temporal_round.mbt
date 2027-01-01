///|
/// ECMA-262 clause 28 — DifferenceTemporalX, RoundDuration and
/// TotalDuration.
///
/// This is the operation layer: it reads options bags, converts the other
/// operand through ToTemporalX, calls the exact arithmetic primitives in
/// ch28_temporal_duration.mbt, and materialises the resulting Duration.
/// No arithmetic is implemented here, and no arithmetic primitive knows
/// about objects or options.
///
/// The three entry points cover the shared root cause of the remaining
/// I-002 cluster: `since` / `until` (28.x DifferenceTemporalPlainDate,
/// DifferenceTemporalInstant, DifferenceTemporalZonedDateTime),
/// `Duration.prototype.round` and `Duration.prototype.total`.

///|
fn tm_opt_string(
  options : Value,
  key : String,
  rt : RT,
) -> Result[String, Flow] {
  // 13.43 GetOption: ToString is observable (`get <key>.toString`,
  // `call <key>.toString`) and abrupt completions must propagate.
  let v = match tm_get_value(rt, options, key) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  match v {
    VUndefined => Ok("")
    VStr(x) => Ok(x)
    VSymbol(_) =>
      Err(FThrow(error_obj(rt, "TypeError", key + " cannot be a Symbol")))
    _ => Ok(to_string(v, rt))
  }
}

///|
/// 28.x GetRoundingIncrementOption: a Number, integral, ≥ 1 and at most
/// the unit's maximum increment. Anything else (NaN, Infinity, 0,
/// fractional, non-number) is a RangeError.
fn tm_rounding_increment(
  rt : RT,
  options : Value,
  smallest : String,
) -> Result[Double, Flow] {
  let v = match tm_get_value(rt, options, "roundingIncrement") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if v is VUndefined {
    return Ok(1.0)
  }
  let d = match to_number_checked(v, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  tm_check_increment_value(rt, d, smallest, false)
}

///|
/// 28.x time-point round() (Instant / PlainTime / PlainDateTime /
/// ZonedDateTime): ONE observable options pass in GetRoundingIncrementOption
/// -> GetRoundingModeOption -> GetSmallestUnitOption order. The old code ran
/// `tm_options_check("roundPoint")` (which reads and discards these three)
/// and then read them again with `tm_opt_string` / `tm_rounding_increment`;
/// the duplicate `get smallestUnit` broke every round/options-read-before-
/// algorithmic-validation.js fixture, and plain `to_string` never called
/// an object's toString, so smallestunit-wrong-type.js observers saw
/// "[object Object]" -> "calendar units are not allowed here".
fn tm_read_round_point_opts(
  rt : RT,
  options : Value,
) -> Result[(Double, String, String), Flow] {
  match tm_opt_type(rt, options) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  if options is VUndefined {
    return Ok((1.0, "", ""))
  }
  let mut inc = 1.0
  let v = match tm_get_value(rt, options, "roundingIncrement") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if (v is VUndefined) == false {
    inc = match to_number_checked(v, rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  }
  let mode = match tm_opt_read(rt, options, "roundingMode", false) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let smallest = match tm_opt_read(rt, options, "smallestUnit", false) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  Ok((inc, mode, smallest))
}

///|

///|
/// 13.4x ToTemporalRoundingOptions: the admissible unit group for a
/// time-point round. Instant / PlainTime take "time" (hour..nanosecond),
/// PlainDateTime / ZonedDateTime take "day" (day..nanosecond). Singular
/// and plural forms are both allowed by GetTemporalUnitValuedOption.
fn tm_round_smallest_ok(cname : String, s : String) -> Bool {
  if tm_time_unit_valid(s) {
    return true
  }
  let day_group = cname == "PlainDateTime" || cname == "ZonedDateTime"
  day_group && (s == "day" || s == "days")
}

///|
/// Validate an ALREADY READ roundingIncrement value. The single options
/// pass uses this so that no property is read twice (13.46 requires one
/// observable Get per key).
fn tm_check_increment_value(
  rt : RT,
  d0 : Double,
  smallest : String,
  allow_solar : Bool,
) -> Result[Double, Flow] {
  // 28.x GetRoundingIncrementOption: ToIntegerWithTruncation happens
  // BEFORE the range check, so 2.5 -> 2 and 1e9+0.5 -> 1e9 are valid.
  let d = if is_nan(d0) || d0 == inf() || d0 == 0.0 - inf() {
    d0
  } else {
    floor_d(d0)
  }
  if is_nan(d) || d == inf() || d == 0.0 - inf() || d < 1.0 {
    return Err(FThrow(error_obj(rt, "RangeError", "invalid roundingIncrement")))
  }
  // 28.x GetRoundingIncrementOption: the increment must divide the
  // amount of `smallest` in the next coarser unit and be strictly less
  // than it. Calendar units have no coarser unit, so the absolute
  // maximum of 1e9 applies.
  if d > 1000000000.0 {
    return Err(
      FThrow(error_obj(rt, "RangeError", "roundingIncrement out of range")),
    )
  }
  // 28.x GetRoundingIncrementOption / ToTemporalRoundingOptions:
  //   maximum  = the amount of `smallest` in the next coarser unit
  //   solar    = the amount of `smallest` in one solar day
  // An increment is legal iff (a) it is strictly below `solar`, (b) it
  // is NOT exactly `maximum` (that is the next coarser unit), and
  // (c) it divides `maximum` when below it, or divides `solar` when
  // above it ("allow increments that divide evenly into solar days").
  // Calendar units have no coarser unit: only the 1e9 cap applies.
  let maximum = match smallest {
    "hour" | "hours" => 24.0
    "minute" | "minutes" | "second" | "seconds" => 60.0
    "millisecond"
    | "milliseconds"
    | "microsecond"
    | "microseconds"
    | "nanosecond"
    | "nanoseconds" => 1000.0
    _ => 1000000000.0
  }
  let solar = match smallest {
    "hour" | "hours" => 24.0
    "minute" | "minutes" => 1440.0
    "second" | "seconds" => 86400.0
    "millisecond" | "milliseconds" => 86400000.0
    "microsecond" | "microseconds" => 86400000000.0
    "nanosecond" | "nanoseconds" => 86400000000000.0
    _ => 1000000000.0
  }
  let time_unit = smallest == "hour" ||
    smallest == "hours" ||
    smallest == "minute" ||
    smallest == "minutes" ||
    smallest == "second" ||
    smallest == "seconds" ||
    smallest == "millisecond" ||
    smallest == "milliseconds" ||
    smallest == "microsecond" ||
    smallest == "microseconds" ||
    smallest == "nanosecond" ||
    smallest == "nanoseconds"
  if time_unit {
    // 28.x: Instant.round admits increments that divide evenly into a
    // solar day, including the solar-day-sized increment itself; the
    // point-rounding types (PlainTime et al.) still reject an increment
    // equal to the next coarser unit.
    let bad = if d > solar ||
      (allow_solar == false && (d == solar || d == maximum)) {
      true
    } else if allow_solar {
      // "allow increments that divide evenly into solar days" applies to
      // EVERY time unit, not only increments above maximum: e.g. minute
      // 40 (60 % 40 != 0 but 1440 % 40 == 0), second 25/50, ms/µs/ns 30.
      maximum % d != 0.0 && solar % d != 0.0
    } else if d > maximum {
      solar % d != 0.0
    } else {
      maximum % d != 0.0
    }
    if bad {
      return Err(
        FThrow(error_obj(rt, "RangeError", "roundingIncrement out of range")),
      )
    }
  }
  Ok(d)
}

///|
/// 28.x GetDifferenceSettings: resolve largest/smallest/roundingMode and
/// reject a `largestUnit` finer than `smallestUnit`. `default_mode` is
/// "trunc" for differences and "halfExpand" for explicit round/total.

///|
/// 13.46 GetDifferenceSettings / 13.4x ToTemporalRoundingOptions, as ONE
/// observable pass. The official `propertyBagObserver` fixtures assert the
/// exact order `largestUnit -> relativeTo -> roundingIncrement ->
/// roundingMode -> smallestUnit`, and `options-read-before-algorithmic-
/// validation` asserts that every key is read BEFORE any algorithmic
/// validation throws. Reading the same bag again in a different order
/// (or discarding the values) fails both families, so this is the only
/// entry that consumes a difference/round options bag.
priv struct TMDiffOpts {
  rel_value : Value
  rel_axis : TMRel?
  largest : String
  smallest_explicit : Bool
  mode : String
  increment : Double
  lr : Int32
  sr : Int32
}

///|
fn tm_read_diff_settings(
  rt : RT,
  cname : String,
  options : Value,
  for_difference : Bool,
  with_relative_to : Bool,
) -> Result[TMDiffOpts, Flow] {
  match tm_opt_type(rt, options) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  let keys : Array[String] = if with_relative_to {
    [
      "largestUnit", "relativeTo", "roundingIncrement", "roundingMode", "smallestUnit",
    ]
  } else {
    ["largestUnit", "roundingIncrement", "roundingMode", "smallestUnit"]
  }
  let vals : Array[String] = ["", "", "", "", ""]
  let mut inc_v = 1.0
  let mut rel_v : Value = VUndefined
  let mut rel_axis : TMRel? = None
  let mut i = 0
  while i < keys.length() {
    let k = keys[i]
    if k == "roundingIncrement" {
      let v = match tm_get_value(rt, options, k) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if (v is VUndefined) == false {
        inc_v = match to_number_checked(v, rt) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
      }
    } else if k == "relativeTo" {
      // 28.x GetDifferenceSettings (round/order-of-operations.js): the
      // relativeTo property is read AND ToRelativeTemporalObject runs
      // IMMEDIATELY, before roundingIncrement / roundingMode /
      // smallestUnit are read. Deferring the conversion until after all
      // options produced the wrong observable Get sequence. Keep both
      // the value (read once) and the resolved axis.
      rel_v = match tm_get_value(rt, options, k) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      rel_axis = match tm_resolve_relative(rt, rel_v) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    } else {
      vals[i] = match tm_opt_read(rt, options, k, false) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    }
    i = i + 1
  }
  let li = if with_relative_to { 0 } else { 0 }
  let ri = if with_relative_to { 3 } else { 2 }
  let si = if with_relative_to { 4 } else { 3 }
  let mi = if with_relative_to { 3 } else { 2 }
  let mut largest = vals[li]
  let mut smallest = vals[si]
  let smallest_explicit = smallest != ""
  if smallest == "" && for_difference {
    smallest = match cname {
      "PlainDate" | "PlainMonthDay" => "day"
      "PlainYearMonth" => "month"
      _ => "nanosecond"
    }
  }
  if largest == "" || largest == "auto" {
    // 13.46 GetDifferenceSettings promotes an auto largestUnit to the
    // smallestUnit, but 13.4x ToTemporalRoundingOptions (the
    // with_relative_to=true pass used by Duration.round/total) keeps
    // "auto": RoundDuration chooses the largest non-zero source field.
    largest = if with_relative_to {
      // Keep "" (absent) distinct from an explicit "auto": the caller
      // rejects a missing smallestUnit + missing largestUnit but must
      // accept an explicit largestUnit: "auto".
      largest
    } else {
      // 13.46 GetDifferenceSettings: auto largestUnit becomes
      // LargerOfTwoTemporalUnits(defaultLargestUnit, smallestUnit).
      // Taking the plain default alone made 72 since/until cases throw
      // "smallestUnit must be smaller than largestUnit" when the
      // requested smallestUnit is COARSER than the type's default
      // (ZonedDateTime/PlainDateTime with smallestUnit "day"/"hour");
      // collapsing to `smallest` alone (the old behaviour) instead
      // flattened every difference into one field.
      let dl = tm_default_largest(cname)
      if smallest == "" || tm_unit_rank(dl) <= tm_unit_rank(smallest) {
        dl
      } else {
        smallest
      }
    }
  }
  // "auto" has no rank; its lr/sr relation is checked by the caller
  // after the source duration is known.
  let lr = if largest == "auto" || largest == "" {
    0
  } else {
    tm_unit_rank(largest)
  }
  let mut sr = if smallest == "" { 10 } else { tm_unit_rank(smallest) }
  if largest != "auto" && lr > sr {
    return Err(
      FThrow(
        error_obj(
          rt, "RangeError", "smallestUnit must be smaller than largestUnit",
        ),
      ),
    )
  }
  let min_rank = if cname == "Instant" || cname == "PlainTime" { 4 } else { 0 }
  let max_rank = if cname == "PlainDate" {
    3
  } else if cname == "PlainYearMonth" {
    1
  } else {
    9
  }
  if lr < min_rank ||
    lr > max_rank ||
    (sr <= 9 && (sr < min_rank || sr > max_rank)) {
    return Err(
      FThrow(
        error_obj(rt, "RangeError", "unit is not valid for this Temporal type"),
      ),
    )
  }
  let mut mode = vals[mi]
  if mode == "" {
    mode = if for_difference { "trunc" } else { "halfExpand" }
  }
  if smallest == "" {
    smallest = "nanosecond"
    sr = 9
  }
  // Validate the already-read number in place; reading the property a
  // second time would duplicate the observable Get.
  let inc = match tm_check_increment_value(rt, inc_v, smallest, false) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let _ = ri
  Ok({
    rel_value: rel_v,
    rel_axis,
    largest,
    smallest_explicit,
    mode,
    increment: inc,
    lr,
    sr,
  })
}

///|

///|
/// Add whole years/months to an ISO date with "constrain" day clamping
/// (28.x AddISODate). Used by the relative calendar difference algorithm.
fn tm_add_ym(
  y : Int32,
  m : Int32,
  d : Int32,
  years : Int32,
  months : Int32,
) -> (Int32, Int32, Int32) {
  let total = (y + years) * 12 + (m - 1) + months
  let ry = tm_floor_div(total, 12)
  let rm = total - ry * 12 + 1
  let maxd = tm_days_in_month(ry, rm)
  (ry, rm, if d > maxd { maxd } else { d })
}

///|
/// Compare ISO dates lexicographically.
fn tm_date_cmp(a : (Int32, Int32, Int32), b : (Int32, Int32, Int32)) -> Int32 {
  let (ay, am, ad) = a
  let (by, bm, bd) = b
  if ay != by {
    return if ay > by { 1 } else { -1 }
  }
  if am != bm {
    return if am > bm { 1 } else { -1 }
  }
  if ad != bd {
    return if ad > bd { 1 } else { -1 }
  }
  0
}

///|
/// 28.x DifferenceISODate: the exact (years, months, days) between two
/// ISO dates, with sign-normalised monotonic decomposition.
fn tm_calendar_ymd(
  a : (Int32, Int32, Int32),
  b : (Int32, Int32, Int32),
) -> (Int32, Int32, Int32) {
  let (ay, am, ad) = a
  let (by, bm, bd) = b
  let mut years = by - ay
  let mut mid = tm_add_ym(ay, am, ad, years, 0)
  // 28.x DifferenceISODateTime: the trial quotient is decremented
  // UNCONDITIONALLY while the candidate is past the upper bound. The
  // `years > 0` guard made negative differences and month-end clamps
  // stop early instead of falling back below zero.
  while tm_date_cmp(mid, b) > 0 {
    years = years - 1
    mid = tm_add_ym(ay, am, ad, years, 0)
  }
  let mut months = (by - mid.0) * 12 + (bm - mid.1)
  let mut mid2 = tm_add_ym(mid.0, mid.1, mid.2, 0, months)
  while tm_date_cmp(mid2, b) > 0 {
    months = months - 1
    mid2 = tm_add_ym(mid.0, mid.1, mid.2, 0, months)
  }
  let days = tm_days_from_civil(by, bm, bd) -
    tm_days_from_civil(mid2.0, mid2.1, mid2.2)
  (years, months, days)
}

///|
/// 28.x DifferenceTemporalX with operation "since": the duration is
/// -(DifferenceISODate(start = this, end = other)), NOT
/// DifferenceISODate(start = other, end = this). The two are equal for
/// ordinary dates but DIFFER when adding calendar units to `this` requires
/// constraining a month-end day (2020-02-29 vs 2021-02-28):
///   later.until(earlier)  = 1 year
///   later.since(earlier)  = 11 months 28 days
/// (PlainDate/prototype/since/largestunit-higher-units.js,
/// PlainDateTime/prototype/since/no-unnecessary-units.js,
/// ZonedDateTime/prototype/since/can-return-lower-or-higher-units.js).
/// We compute the NEGATIVE-direction DifferenceISODate from `hi` to `lo`
/// with "constrain" and negate its fields; the caller keeps its existing
/// sign handling for the (rare) swapped case.
fn tm_calendar_ymd_since(
  lo : (Int32, Int32, Int32),
  hi : (Int32, Int32, Int32),
) -> (Int32, Int32, Int32) {
  let start = hi
  let end = lo
  let sign = -1
  let mut years = end.0 - start.0
  let mut mid = tm_add_ym(start.0, start.1, start.2, years, 0)
  if tm_date_cmp(mid, end) * sign > 0 {
    years = years - sign
    mid = tm_add_ym(start.0, start.1, start.2, years, 0)
  }
  let mut months = (end.0 - mid.0) * 12 + (end.1 - mid.1)
  let mut mid2 = tm_add_ym(start.0, start.1, start.2, years, months)
  if tm_date_cmp(mid2, end) * sign > 0 {
    months = months - sign
    mid2 = tm_add_ym(start.0, start.1, start.2, years, months)
  }
  let days = tm_days_from_civil(end.0, end.1, end.2) -
    tm_days_from_civil(mid2.0, mid2.1, mid2.2)
  (0 - years, 0 - months, 0 - days)
}

///|
/// Select the direction-correct calendar decomposition. `since_mode` is
/// true only for a non-swapped "since" call (this >= other).
fn tm_calendar_ymd_diff(
  lo : (Int32, Int32, Int32),
  hi : (Int32, Int32, Int32),
  since_mode : Bool,
) -> (Int32, Int32, Int32) {
  if since_mode {
    tm_calendar_ymd_since(lo, hi)
  } else {
    tm_calendar_ymd(lo, hi)
  }
}

///|
/// Build the exact nanosecond remainder (days × 86400e9 + time-of-day
/// difference) of a difference, as a signed canonical decimal.
///|
/// Calendar-aware DifferenceISODate (forward direction), anchored at lo.
fn tm_cal_ymd_fwd(
  cal : String,
  a : (Int32, Int32, Int32),
  b : (Int32, Int32, Int32),
) -> (Int32, Int32, Int32) {
  let (ay, am, ad) = a
  let (by, bm, bd) = b
  let mut years = by - ay
  let mut mid = tm_cal_add_ym(cal, ay, am, ad, years, 0)
  while tm_date_cmp(mid, b) > 0 {
    years = years - 1
    mid = tm_cal_add_ym(cal, ay, am, ad, years, 0)
  }
  let mut months = tm_cal_month_index(cal, by, bm) -
    tm_cal_month_index(cal, mid.0, mid.1)
  let mut mid2 = tm_cal_add_ym(cal, mid.0, mid.1, mid.2, 0, months)
  while tm_date_cmp(mid2, b) > 0 {
    months = months - 1
    mid2 = tm_cal_add_ym(cal, mid.0, mid.1, mid.2, 0, months)
  }
  // If the whole-month candidate reached the endpoint only because the
  // start day was clamped (e.g. 1/29 + 1m -> 2/28), it is NOT a whole
  // month: back off one month and let the axis produce the exact days.
  if months > 0 && tm_date_cmp(mid2, b) == 0 && mid2.2 < mid.2 {
    months = months - 1
    mid2 = tm_cal_add_ym(cal, mid.0, mid.1, mid.2, 0, months)
  }
  let days = tm_cal_days_from_civil(cal, by, bm, bd) -
    tm_cal_days_from_civil(cal, mid2.0, mid2.1, mid2.2)
  (years, months, days)
}

///|
/// Backward ("since") calendar decomposition, anchored at hi.
fn tm_cal_ymd_since(
  cal : String,
  lo : (Int32, Int32, Int32),
  hi : (Int32, Int32, Int32),
) -> (Int32, Int32, Int32) {
  let start = hi
  let end = lo
  let sign = -1
  let mut years = end.0 - start.0
  let mut mid = tm_cal_add_ym(cal, start.0, start.1, start.2, years, 0)
  if tm_date_cmp(mid, end) * sign > 0 {
    years = years - sign
    mid = tm_cal_add_ym(cal, start.0, start.1, start.2, years, 0)
  }
  let mut months = tm_cal_month_index(cal, end.0, end.1) -
    tm_cal_month_index(cal, mid.0, mid.1)
  let mut mid2 = tm_cal_add_ym(cal, start.0, start.1, start.2, years, months)
  if tm_date_cmp(mid2, end) * sign > 0 {
    months = months - sign
    mid2 = tm_cal_add_ym(cal, start.0, start.1, start.2, years, months)
  }
  let days = tm_cal_days_from_civil(cal, end.0, end.1, end.2) -
    tm_cal_days_from_civil(cal, mid2.0, mid2.1, mid2.2)
  (0 - years, 0 - months, 0 - days)
}

///|
///|
/// Backward DifferenceISODate on a calendar axis: start at hi, walk down to
/// lo with "constrain" month steps, and return the POSITIVE (years, months,
/// days) spans (the caller applies the since sign).
fn tm_cal_ymd_back(
  cal : String,
  lo : (Int32, Int32, Int32),
  hi : (Int32, Int32, Int32),
) -> (Int32, Int32, Int32) {
  let (by, bm, bd) = lo
  let (ay, am, ad) = hi
  let sign = -1
  let mut years = by - ay
  let mut mid = tm_cal_add_ym(cal, ay, am, ad, years, 0)
  if tm_date_cmp(mid, lo) * sign > 0 {
    years = years - sign
    mid = tm_cal_add_ym(cal, ay, am, ad, years, 0)
  }
  let mut months = tm_cal_month_index(cal, by, bm) -
    tm_cal_month_index(cal, mid.0, mid.1)
  let mut mid2 = tm_cal_add_ym(cal, mid.0, mid.1, mid.2, 0, months)
  if tm_date_cmp(mid2, lo) * sign > 0 {
    months = months - sign
    mid2 = tm_cal_add_ym(cal, mid.0, mid.1, mid.2, 0, months)
  }
  let days = sign *
    (tm_cal_days_from_civil(cal, by, bm, bd) -
     tm_cal_days_from_civil(cal, mid2.0, mid2.1, mid2.2))
  (0 - years, 0 - months, days)
}

///|
///|
/// 1-based cumulative month serial on the calendar's OWN axis. Same
/// 19-year residue set as tm_cal_leap_base(hebrew), but the partial
/// cycle counts j = 1..rem only (residue 0 never occurs there).
fn tm_cal_serial_month(cal : String, y : Int32, m : Int32) -> Int32 {
  let lb = if cal == "hebrew" {
    let cycles = tm_floor_div(y - 1, 19)
    let rem = y - 1 - cycles * 19
    let rs : Array[Int32] = [3, 6, 8, 11, 14, 17]
    let mut c = cycles * 7
    let mut i = 0
    while i < rs.length() {
      if rs[i] <= rem {
        c = c + 1
      }
      i = i + 1
    }
    c
  } else {
    tm_cal_leaps_before(cal, y)
  }
  (y - 1) * tm_cal_base_mpy(cal) + lb + m
}

///|
/// Inverse of tm_cal_serial_month (bounded convergence, like
/// tm_cal_from_month_index but on the corrected axis).
fn tm_cal_serial_from(cal : String, serial : Int32) -> (Int32, Int32) {
  let mut ry = tm_floor_div(serial, 12) + 1
  let mut steps = 0
  while steps < 100000 && tm_cal_serial_month(cal, ry, 1) > serial {
    ry = ry - 1
    steps = steps + 1
  }
  while steps < 100000 && tm_cal_serial_month(cal, ry + 1, 1) <= serial {
    ry = ry + 1
    steps = steps + 1
  }
  (ry, serial - tm_cal_serial_month(cal, ry, 1) + 1)
}

///|
/// 28.x CalendarDateUntil for non-ISO calendars, copied from jillclimb
/// runtime/builtins/calendar_math/lib.rs::DateDuration::until. The
/// receiver is `start`, the operand is `end`; `backward` flips them.
/// `largest_year` corresponds to largestUnit "year" (else "month").
fn tm_cal_date_until(
  cal : String,
  lo : (Int32, Int32, Int32),
  hi : (Int32, Int32, Int32),
  backward : Bool,
  largest_year : Bool,
) -> (Int32, Int32, Int32) {
  let start = if backward { hi } else { lo }
  let end = if backward { lo } else { hi }
  let direction = tm_date_cmp(end, start)
  let sign = direction
  let days_total = tm_cal_days_from_civil(cal, end.0, end.1, end.2) -
    tm_cal_days_from_civil(cal, start.0, start.1, start.2)
  if days_total == 0 {
    return (0, 0, 0)
  }
  // NonISODateSurpasses first compares the ORIGINAL month code, then the
  // ordinal after substituting for a missing leap month.
  let a_code = tm_cal_ordinal_code(cal, start.0, start.1)
  let b_code = tm_cal_ordinal_code(cal, end.0, end.1)
  let day_sign = fn(x : Int32, y : Int32) {
    if x > y { 1 } else if x < y { -1 } else { 0 }
  }
  let cmp_code = c23_str_compare(a_code, b_code)
  let tuple_code = if cmp_code != 0 {
    cmp_code
  } else {
    day_sign(start.2, end.2)
  }
  let mut year = start.0
  let mut replaced_ord = 0
  if largest_year && start.0 != end.0 {
    let o = tm_cal_month_ordinal(cal, end.0, a_code)
    replaced_ord = if o > 0 {
      o
    } else if a_code.length() == 4 {
      let plain = if cal == "hebrew" {
        "M06"
      } else {
        slice_str(a_code, 0, 3)
      }
      tm_cal_month_ordinal(cal, end.0, plain)
    } else {
      0
    }
    year = end.0
    let cmp_ord = day_sign(replaced_ord, end.1)
    let tuple_ord = if cmp_ord != 0 {
      cmp_ord
    } else {
      day_sign(start.2, end.2)
    }
    if tuple_code == direction || tuple_ord == direction {
      year = year - sign
    }
  }
  let from_ord = tm_cal_month_ordinal(cal, year, a_code)
  let from_ord2 = if from_ord > 0 {
    from_ord
  } else if a_code.length() == 4 {
    let plain2 = if cal == "hebrew" {
      "M06"
    } else {
      slice_str(a_code, 0, 3)
    }
    tm_cal_month_ordinal(cal, year, plain2)
  } else {
    0
  }
  let mut ty = end.0
  let mut tm = end.1
  if day_sign(start.2, end.2) == direction {
    // Month::shift(-sign): serial is the 1-based cumulative month.
    let serial = tm_cal_serial_month(cal, ty, tm) - sign
    let (ny2, nm2) = tm_cal_serial_from(cal, serial)
    ty = ny2
    tm = nm2
  }
  let last = tm_cal_days_in_month(cal, ty, tm)
  let base_day = if start.2 > last { last } else { start.2 }
  let base_epoch = tm_cal_days_from_civil(cal, ty, tm, base_day)
  let end_epoch = tm_cal_days_from_civil(cal, end.0, end.1, end.2)
  let months = tm_cal_serial_month(cal, ty, tm) -
    tm_cal_serial_month(cal, year, from_ord2)
  (year - start.0, months, end_epoch - base_epoch)
}

///|
/// Calendars whose year axis contains leap MONTHS (13-month years). Their
/// `since` differences exhibit calendar-specific constraining.
fn tm_cal_has_leap_months(cal : String) -> Bool {
  cal == "hebrew" || cal == "dangi" || cal == "chinese"
}

///|
fn tm_cal_ymd_diff(
  cal : String,
  lo : (Int32, Int32, Int32),
  hi : (Int32, Int32, Int32),
  since_mode : Bool,
) -> (Int32, Int32, Int32) {
  if since_mode {
    tm_cal_ymd_since(cal, lo, hi)
  } else {
    tm_cal_ymd_fwd(cal, lo, hi)
  }
}

///|
fn tm_remainder_ns(
  rt : RT,
  id_a : Int32,
  id_b : Int32,
  _cname : String,
  days : Int32,
) -> String {
  let (sa, na) = tm_plain_time_pair(rt, id_a)
  let (sb, nb) = tm_plain_time_pair(rt, id_b)
  let ta = sa.to_double() * 1000000000.0 + na.to_double()
  let tb = sb.to_double() * 1000000000.0 + nb.to_double()
  let time_ns = tm_int_dec(tb - ta)
  tm_dec_add(
    tm_dec_mul_small(tm_norm_dec(days.to_string()), 86400000000000.0),
    time_ns,
  )
}

///|
/// Round an exact signed nanosecond quantity to `smallestUnit`, then
/// decompose it from `largest_rank` down to nanoseconds. Returns the ten
/// Duration fields with a single shared sign.
fn tm_round_and_decompose(
  diff_ns : String,
  largest_rank : Int32,
  smallest_rank : Int32,
  mode : String,
  inc : Double,
  basic : Array[Double],
) -> Array[Double] {
  let smallest_ns = tm_unit_ns(tm_unit_at(smallest_rank))
  let unit_ns = if smallest_ns < 0.0 { 86400000000000.0 } else { smallest_ns }
  let div = unit_ns * inc
  let sign = if diff_ns.length() > 0 && diff_ns[0].to_int() == 45 {
    -1.0
  } else {
    1.0
  }
  let (q, r) = tm_dec_div_small(diff_ns, div)
  let q2 = tm_apply_rounding(q, r, div, mode, sign)
  let q_smallest = tm_dec_mul_small(q2, inc)
  let fields = tm_decompose(q_smallest, largest_rank, smallest_rank, sign)
  let out : Array[Double] = []
  let mut i = 0
  while i < fields.length() {
    out.push(fields[i] + basic[i])
    i = i + 1
  }
  out
}

///|
/// 28.x DifferenceTemporalX for `since` / `until`.
///
/// `since(other)` = this − other, `until(other)` = other − this. Options
/// are resolved by GetDifferenceSettings; the exact epoch-nanosecond or
/// calendar difference is rounded once and then balanced into the ten
/// Duration fields, all sharing one sign.
fn tm_difference(
  rt : RT,
  id : Int32,
  cname : String,
  operation : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  let options = tm_arg(args, 1)
  // 28.x DifferenceTemporalX: ToTemporalX(other) happens BEFORE
  // GetOptionsObject / GetDifferenceSettings reads the options bag.
  // The official order-of-operations fixtures observe exactly this order.
  let oid = match tm_to_temporal(rt, cname, tm_arg(args, 0), VUndefined, false) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // 28.x DifferenceTemporalX: CalendarEquals(this.[[Calendar]],
  // other.[[Calendar]]) — a mismatch is a RangeError, not a silent ISO
  // subtraction. The calendar slot is canonicalized by
  // ToTemporalCalendarSlotValue (aliases included), so string equality is
  // exactly CalendarEquals here.
  let cal_this = match tm_get(rt, id, "calendarId") {
    VStr(x) => tm_cldr_cal_alias(x)
    _ => "iso8601"
  }
  let cal_other = match tm_get(rt, oid, "calendarId") {
    VStr(x) => tm_cldr_cal_alias(x)
    _ => "iso8601"
  }
  if cal_this != cal_other {
    return Err(
      FThrow(error_obj(rt, "RangeError", "cannot compare different calendars")),
    )
  }
  let (lr, sr, mode, inc) = match
    tm_read_diff_settings(rt, cname, options, true, false) {
    Ok(o) => (o.lr, o.sr, o.mode, o.increment)
    Err(e) => return Err(e)
  }
  // 28.x DifferenceZonedDateTime / lumen diff_zdt: TimeZoneEquals is
  // required ONLY for a calendar/date-unit largestUnit. Time-unit
  // largestUnits subtract exact epoch instants across any zones.
  // Same tm_tz_equal exit as equals() in ch28_temporal_dispatch.mbt
  // (Asia/Calcutta == Asia/Kolkata, Asia/Colombo != Asia/Calcutta).
  if cname == "ZonedDateTime" && lr <= 3 &&
    tm_tz_equal(tm_zdt_tzid(rt, id), tm_zdt_tzid(rt, oid)) == false {
    return Err(
      FThrow(error_obj(rt, "RangeError", "cannot compare different time zones")),
    )
  }
  // Calendar-unit differences need the relative ISO dates, not just an
  // absolute epoch difference.
  if lr <= 1 {
    let (a_date, b_date) = if operation == "since" {
      (tm_point_date(rt, oid, cname), tm_point_date(rt, id, cname))
    } else {
      (tm_point_date(rt, id, cname), tm_point_date(rt, oid, cname))
    }
    let swapped = tm_date_cmp(b_date, a_date) < 0
    let (lo, hi) = if swapped { (b_date, a_date) } else { (a_date, b_date) }
    let since_mode = operation == "since" && swapped == false
    // The calendar decomposition is anchored at the RECEIVER (this), not
    // at `lo`: when this > other the decomposition must be the BACKWARD
    // one (tm_calendar_ymd_since), otherwise month-end constraining
    // differs by one day (PlainDate/prototype/until/basic-arithmetic.js
    // "negative 23 years, 11 months and 30 days"). This happens for
    // `since` with no swap and `until` WITH a swap: in both cases this=hi.
    // lumen pd_until_since always calls diff_pdt_rounded(d=this, o=other),
    // so its calendar diff is direction-correct by construction.
    let anchor_is_hi = if operation == "since" {
      swapped == false
    } else {
      swapped
    }
    let (id_a, id_b) = if operation == "since" { (oid, id) } else { (id, oid) }
    // lumen diff_pdt: when the wall-clock delta opposes the date-span
    // direction, the END date is backed up by one day before
    // DifferenceISODate, and the time remainder gains one day. Anchoring
    // the decomposition at the unadjusted end date gave 41 months
    // instead of 40 months 27 days for
    // PlainDateTime/prototype/until/balance.js.
    let (ta_s, ta_n) = tm_plain_time_pair(rt, id)
    let (tb_s, tb_n) = tm_plain_time_pair(rt, oid)
    let wall = (tb_s - ta_s).to_double() * 1000000000.0 +
      (tb_n - ta_n).to_double()
    let date_sign = tm_date_cmp(
      tm_point_date(rt, oid, cname), tm_point_date(rt, id, cname),
    )
    let crossed = date_sign != 0 &&
      (wall < 0.0 && date_sign > 0 || wall > 0.0 && date_sign < 0)
    let other_is_hi = if operation == "since" {
      swapped
    } else {
      swapped == false
    }
    let (dlo, dhi) = if crossed {
      if other_is_hi {
        (
          lo,
          tm_civil_from_days(
            tm_days_from_civil(hi.0, hi.1, hi.2) - date_sign,
          ),
        )
      } else {
        (
          tm_civil_from_days(
            tm_days_from_civil(lo.0, lo.1, lo.2) - date_sign,
          ),
          hi,
        )
      }
    } else {
      (lo, hi)
    }
    let diff_cal = match tm_get(rt, id, "calendarId") {
      VStr(c) => c
      _ => "iso8601"
    }
    let (years, months, days) = if diff_cal == "iso8601" {
      tm_calendar_ymd_diff(dlo, dhi, anchor_is_hi)
    } else {
      // lumen pd_until_since / jillclimb calendar_math::DateDuration::until:
      // the calendar decomposition ALWAYS runs on the (this -> other) axis;
      // `since` only negates the resulting duration. Normalise the signed
      // span to the unsigned (lo,hi) contract the caller's `sign`
      // multiplication expects (the three fields share one sign).
      let (t_date, o_date) = if operation == "until" {
        (a_date, b_date)
      } else {
        (b_date, a_date)
      }
      let (uy, um, ud) = tm_cal_date_until(
        diff_cal, t_date, o_date, false, lr == 0,
      )
      let dir = tm_date_cmp(o_date, t_date)
      if dir < 0 { (0 - uy, 0 - um, 0 - ud) } else { (uy, um, ud) }
    }
    let sign = if swapped { -1.0 } else { 1.0 }
    let basic : Array[Double] = [
      years.to_double() * sign,
      months.to_double() * sign,
      0.0,
      0.0,
      0.0,
      0.0,
      0.0,
      0.0,
      0.0,
      0.0,
    ]
    // 28.x DifferenceISODateTime: the sub-day remainder is always
    // oriented from the earlier ISO date to the later one; tm_remainder_ns
    // computes t_b - t_a and adds the positive calendar day remainder.
    // "since" passes (hi, lo), which reversed the time difference while
    // days stayed positive, so expand produced -1µs instead of -2Y.
    let (rid_a, rid_b) = if swapped { (id_b, id_a) } else { (id_a, id_b) }
    let rem = tm_remainder_ns(rt, rid_a, rid_b, cname, days)
    let rem_signed0 = if swapped { tm_dec_neg(rem) } else { rem }
    // lumen diff_pdt: `time += date_sign * NS_PER_DAY` in the
    // this -> other direction; rem_signed is that direction for `until`
    // and its negation for `since`.
    let bonus = tm_dec_mul_small(
      tm_int_dec(
        (if operation == "until" { 1.0 } else { -1.0 }) *
        date_sign.to_double(),
      ),
      86400000000000.0,
    )
    let rem_signed = if crossed {
      tm_dec_add(rem_signed0, bonus)
    } else {
      rem_signed0
    }
    // jillclimb temporal_span::difference: "Both plain algorithms handle
    // equal endpoints before checking their ranges." NudgeToCalendarUnit
    // would otherwise probe AddISODate candidates from an endpoint whose
    // own ISO date sits outside ISODateWithinLimits — e.g. the minimum
    // PlainYearMonth (-271821-04) has ISO date (-271821, 4, 1), so
    // minYearMonth.since(minYearMonth) threw "ISO date before minimum"
    // (throws-if-year-outside-valid-iso-range.js).
    if years == 0 && months == 0 && days == 0 &&
      tm_dec_cmp(rem_signed, "0") == 0 {
      let zero : Array[Double] = [
        0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
      ]
      return Ok(tm_make_duration(rt, zero))
    }
    // jillclimb temporal_relative / 28.x DifferenceISODate: after the
    // equal-endpoint fast return, BOTH endpoints must satisfy
    // ISODateWithinLimits ("Midnight on the first legal date is out of
    // range"). A minimum PlainYearMonth's first day (-271821, 4, 1) is
    // outside the ±100000000-day limit, so minYearMonth.since(epoch)
    // and .until(epoch) must throw RangeError
    // (throws-if-year-outside-valid-iso-range.js), while a boundary-month
    // first day inside the limit (275760, 9, 1) stays legal.
    if diff_cal == "iso8601" {
      match tm_iso_range(rt, lo.0, lo.1, lo.2) {
        Ok(_) => ()
        Err(_) =>
          return Err(
            FThrow(error_obj(rt, "RangeError", "relative date out of range")),
          )
      }
      match tm_iso_range(rt, hi.0, hi.1, hi.2) {
        Ok(_) => ()
        Err(_) =>
          return Err(
            FThrow(error_obj(rt, "RangeError", "relative date out of range")),
          )
      }
    } else {
      match tm_cal_range(rt, lo.0, lo.1, lo.2, diff_cal) {
        Ok(_) => ()
        Err(_) =>
          return Err(
            FThrow(error_obj(rt, "RangeError", "relative date out of range")),
          )
      }
      match tm_cal_range(rt, hi.0, hi.1, hi.2, diff_cal) {
        Ok(_) => ()
        Err(_) =>
          return Err(
            FThrow(error_obj(rt, "RangeError", "relative date out of range")),
          )
      }
    }
    // Rounding to a calendar unit requires NudgeToCalendarUnit, not a
    // fixed-nanosecond division (until/roundingmode-* with smallestUnit
    // "years" / "months"). lumen pd_until_since / diff_pdt_rounded: the
    // nudge is anchored at the RECEIVER (this), `since` negates the
    // rounding mode and then negates the resulting duration. Anchoring
    // at `lo` was wrong for since / swapped-until because calendar units
    // have irregular lengths (round-relative-to-receiver.js).
    if sr <= 1 {
      // lumen pd_until_since: negate_mode is applied ONLY for `since`
      // (the caller negates the resulting duration afterwards). The
      // receiver nudge already resolves GetUnsignedRoundingMode through
      // sign0 inside tm_nudge_round_up, so negating here for `until` was
      // a SECOND negation that swapped every floor/ceil pair
      // (roundingmode-half-boundary.js at the exact 1.5-year tie).
      let neg_mode = if operation == "since" {
        tm_nudge_negate_mode(mode)
      } else {
        mode
      }
      let f = match
        tm_nudge_receiver(rt, id, oid, cname, lr, sr, neg_mode, inc) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if operation == "since" {
        let mut k = 0
        while k < f.length() {
          f[k] = 0.0 - f[k]
          k = k + 1
        }
      }
      return Ok(tm_make_duration(rt, f))
    }
    // Once years/months are extracted, the remaining quantity is balanced
    // from `day` downward: weeks are produced only when largestUnit is
    // "week", which routes through the absolute-epoch path below.
    let f = if lr == 1 {
      let ay = if basic[0] < 0.0 { 0.0 - basic[0] } else { basic[0] }
      let am = if basic[1] < 0.0 { 0.0 - basic[1] } else { basic[1] }
      let fold_ty = lo.0 + ay.to_int()
      let fold_tm = tm_cal_same_code_ordinal(
        diff_cal, lo.0, lo.1, fold_ty,
      )
      let fold_span = if diff_cal != "iso8601" {
        // lumen diff_pdt_rounded / jillclimb DateDuration::until with
        // largest=Month already produced the absolute month span in
        // basic[1] (years == 0 there). Recomputing it from the linear
        // month axis double-counts a leap month.
        am
      } else {
        tm_cal_month_index(
          diff_cal, fold_ty, fold_tm,
        ).to_double() - tm_cal_month_index(diff_cal, lo.0, lo.1).to_double() +
          am
      }
      let folded : Array[Double] = [
        0.0,
        if tm_cal_has_leap_months(diff_cal) {
          fold_span * sign
        } else if basic[0] < 0.0 || basic[1] < 0.0 {
          0.0 - fold_span
        } else {
          fold_span
        },
        0.0,
        0.0,
        0.0,
        0.0,
        0.0,
        0.0,
        0.0,
        0.0,
      ]
      tm_round_and_decompose(rem_signed, 3, sr, mode, inc, folded)
    } else {
      tm_round_and_decompose(rem_signed, 3, sr, mode, inc, basic)
    }
    // 28.x DifferenceTemporalX / BalanceDateDurationRelative: rounding a
    // time-only remainder up to whole days must be re-balanced against the
    // relative ISO date into years/months (round-cross-unit-boundary.js
    // "rounding up 1 ns balances to 2 years"): 1Y11M31D -> 2Y.
    // Only a real rounding (explicit smallestUnit or a non-unit increment)
    // can push the time remainder across a day boundary and require
    // BalanceDateDurationRelative. With the exact default (nanosecond,
    // increment 1, trunc) the calendar decomposition above is already
    // anchored at the receiver, so re-balancing from `lo` would wrongly
    // turn 11 months 28 days into 11 months 26 days
    // (ZonedDateTime/prototype/since/does-not-include-higher-units-than-
    // necessary.js).
    if lr <= 1 && sr > 3 && (sr < 9 || inc != 1.0) {
      let ay = if f[0] < 0.0 { 0.0 - f[0] } else { f[0] }
      let am = if f[1] < 0.0 { 0.0 - f[1] } else { f[1] }
      let ad = if f[3] < 0.0 { 0.0 - f[3] } else { f[3] }
      let (ly, lm, ld) = lo
      let tot_m = ay * 12.0 + am
      let ny = (tot_m / 12.0).to_int()
      let nm = (tot_m - ny.to_double() * 12.0).to_int()
      let (cy, cm, cd) = tm_add_ym(ly, lm, ld, ny, nm)
      let end_days = tm_days_from_civil(cy, cm, cd) + ad.to_int()
      let (ry, rm, rd) = tm_calendar_ymd_diff(
        lo, tm_civil_from_days(end_days), since_mode,
      )
      f[0] = ry.to_double() * sign
      f[1] = rm.to_double() * sign
      f[3] = rd.to_double() * sign
      // 28.x BalanceDateDurationRelative re-balances ONLY up to
      // largestUnit. With largestUnit "month" the calendar years must
      // stay folded into months (35 years 2 months -> 422 months),
      // otherwise the re-balance above undoes the folding in
      // tm_round_and_decompose and emits years again
      // (ZonedDateTime/prototype/since/largestunit.js,
      // PlainDateTime/prototype/since/no-unnecessary-units.js,
      // until/units-changed.js "does not include higher units").
      if lr == 1 {
        f[1] = f[0] * 12.0 + f[1]
        f[0] = 0.0
      }
    }
    return Ok(tm_make_duration(rt, f))
  }
  let a = tm_point_ns(rt, id, cname)
  let b = tm_point_ns(rt, oid, cname)
  let epoch_cal = match tm_get(rt, id, "_axisCal") {
    VStr(c) => c
    _ =>
      match tm_get(rt, id, "calendarId") {
        VStr(c2) => c2
        _ => "iso8601"
      }
  }
  let diff = if epoch_cal != "iso8601" {
    let pa = tm_point_date(rt, id, cname)
    let pb = tm_point_date(rt, oid, cname)
    let dd = tm_cal_days_from_civil(epoch_cal, pb.0, pb.1, pb.2) -
      tm_cal_days_from_civil(epoch_cal, pa.0, pa.1, pa.2)
    let span = tm_remainder_ns(rt, id, oid, cname, dd)
    if operation == "since" {
      tm_dec_neg(span)
    } else {
      span
    }
  } else if operation == "since" {
    tm_dec_sub(a, b)
  } else {
    tm_dec_sub(b, a)
  }
  // lumen diff_zdt_rounded / round_relative_dur: with a ZonedDateTime
  // origin and a date-unit largestUnit the rounding goes through
  // NudgeToZonedTime (for time smallestUnits) or NudgeToCalendarUnit
  // (smallestUnit "day"), both of which call epoch_for / add_zoned on a
  // neighbouring day and therefore check the epoch-nanosecond limits.
  // A fixed-ns division misses that RangeError entirely
  // (ZonedDateTime/prototype/{since,until}/rounding-at-limits.js,
  // roundingincrement-addition-out-of-range.js).
  if cname == "ZonedDateTime" && lr <= 3 && (sr != 9 || inc != 1.0) {
    let s = if tm_dec_cmp(tm_dec_sub(b, a), "0") < 0 { -1.0 } else { 1.0 }
    // NudgeToCalendarUnit's end bound is origin + sign*increment days;
    // NudgeToZonedTime's end instant is the following/preceding day.
    let days = if sr == 3 { inc } else { 1.0 }
    let bound = tm_dec_add(
      a, tm_dec_mul_small(tm_int_dec(s * days), 86400000000000.0),
    )
    match tm_check_instant_range(rt, bound) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
  }
  let zero : Array[Double] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
  let f = tm_round_and_decompose(diff, lr, sr, mode, inc, zero)
  Ok(tm_make_duration(rt, f))
}

///|
/// Convert a Duration object's ten fields into an exact signed nanosecond
/// quantity. Calendar units are resolved against `relativeTo` when it is
/// present; without it they use the ISO 8601 convention of a 365.2425-day
/// year and 30-day month only as a last resort — the spec requires a
/// relativeTo for calendar units, which `tm_options_check` enforces at the
/// operation boundary.
fn tm_duration_ns(rt : RT, id : Int32, relative_ns : String) -> String {
  let keys = tm_dur_keys()
  let factors : Array[Double] = [
    -1.0, -1.0, 604800000000000.0, 86400000000000.0, 3600000000000.0, 60000000000.0,
    1000000000.0, 1000000.0, 1000.0, 1.0,
  ]
  let mut total = relative_ns
  let mut i = 0
  while i < keys.length() {
    // 28.x: duration fields are mathematical integers up to 2**53-1.
    // tm_num_field truncates via Double.to_int() BEFORE the decimal
    // domain is reached, wrapping the max-value fixtures
    // (Duration/from/argument-duration-max.js). Read the exact Double
    // and format it as a canonical decimal string first.
    let v = tm_int_dec(tm_dur_double_field(rt, id, keys[i]))
    if v != "0" && factors[i] > 0.0 {
      // A Double product v*factor overflows the 2^53 exact-integer range
      // (4000 hours = 1.44e16 ns), so accumulate in the decimal-string
      // domain and only project to Number at the total() exit.
      total = tm_dec_add(total, tm_dec_mul_small(v, factors[i]))
    }
    i = i + 1
  }
  total
}

///|
/// 28.x Duration.prototype.round / total. The options bag is mandatory
/// for `smallestUnit` (or `largestUnit`); `total` returns a Number, `round`
/// returns a balanced Duration.
fn tm_duration_round_total(
  rt : RT,
  id : Int32,
  args : Array[Value],
  is_total : Bool,
) -> Result[Value, Flow] {
  let arg0 = tm_arg(args, 0)
  // 28.x ToTemporalDurationTotalOptions: a missing options argument is
  // a TypeError (total's unit is mandatory). The string shorthand and
  // an options bag with `unit` remain legal.
  if is_total && arg0 is VUndefined {
    return Err(
      FThrow(error_obj(rt, "TypeError", "total requires a unit or options")),
    )
  }
  // 28.x ToTemporalDurationTotalOptions: GetOptionsObject rejects a
  // primitive (null / true / 1 / 2n / Symbol()) with TypeError. Only a
  // String shorthand or an options object is admissible.
  if is_total &&
    (arg0 is VStr(_)) == false &&
    (arg0 is VObj(_) || arg0 is VFunc(_) || arg0 is VNative(_)) == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "total options must be an object")),
    )
  }
  // 28.x ToTemporalDurationTotalOptions: `total("hours")` and
  // `total({ unit: "hours" })` are both legal; a bare string is NOT an
  // options object and must not be rejected by GetOptionsObject.
  let options = if arg0 is VStr(_) { VUndefined } else { arg0 }
  // 28.x ToTemporalDurationTotalOptions reads `unit` only for total().
  // Duration.round takes GetDifferenceSettings options (largestUnit,
  // relativeTo, roundingIncrement, roundingMode, smallestUnit), so an
  // options object must NOT be observed with `get options.unit`
  // (Duration/prototype/round/options-read-before-algorithmic-validation.js).
  // 28.x TemporalDurationPrototypeTotal: ToRelativeTemporalObject
  // reads "relativeTo" FIRST, then GetOption "unit"; no other option
  // key is observable. The shared GetDifferenceSettings pass used to
  // read 5 keys and put "unit" at the head, so total/order-of-
  // operations.js saw a long spurious "actual" array.
  let mut total_unit = if arg0 is VStr(_) {
    match arg0 {
      VStr(t) => t
      _ => ""
    }
  } else {
    ""
  }
  let mut total_rel : Value = VUndefined
  if is_total {
    if (options is VUndefined) == false {
      total_rel = match tm_get_value(rt, options, "relativeTo") {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    }
  }
  // 28.x ToTemporalDurationTotalOptions: `unit` must be a valid
  // TemporalUnit ("auto", "era", "eras", "nonsense", … are disallowed),
  // and a missing unit ("") is a RangeError too. The round shorthand
  // path below already uses this channel; total never did, so illegal
  // units fell through tm_unit_rank/tm_unit_ns fallbacks silently.
  // Value-only check: no extra observable Get.
  // Duration.round("hours") is the same shorthand as total("hours").
  let round_shorthand = if is_total == false && total_unit != "" {
    total_unit
  } else {
    ""
  }
  let opts : TMDiffOpts = if is_total {
    {
      rel_value: total_rel,
      rel_axis: match tm_resolve_relative(rt, total_rel) {
        Ok(x) => x
        Err(e) => return Err(e)
      },
      largest: "",
      smallest_explicit: false,
      mode: "halfExpand",
      increment: 1.0,
      lr: 0,
      sr: 9,
    }
  } else {
    match tm_read_diff_settings(rt, "Duration", options, false, true) {
      Ok(o) => o
      Err(e) => return Err(e)
    }
  }
  // 28.x TotalDuration: year/month/week need a starting point. "day" is
  // a fixed 24 hours when years/months/weeks are all zero, so it needs no
  // relativeTo EVEN IF the days field itself is non-zero:
  //   5d+5h .total("days") === 5.2..   (total-of-each-unit.js)
  //   -60h  .total("days") === -2.5    (balance-negative-result.js)
  //   1y+24h.total("days") → RangeError (relativeto-wrong-type.js)
  // This check runs AFTER the two observable Gets, so options-read-before-
  // algorithmic-validation.js still sees them all.
  let has_calendar_above_days = tm_num_field(rt, id, "years") != 0 ||
    tm_num_field(rt, id, "months") != 0 ||
    tm_num_field(rt, id, "weeks") != 0
  // 28.x TotalDurationNanoseconds: without a relativeTo, a Duration
  // carrying years/months/weeks cannot be resolved on the epoch axis
  // for ANY unit, not just calendar ones
  // (rounds-durations-with-calendar-units.js expects RangeError for
  // d.total("nanoseconds") too). A year/month/week UNIT likewise needs a
  // starting point; "day" with only time fields stays fixed 24 hours.
  let has_smallest = opts.smallest_explicit || round_shorthand != ""
  let has_largest = opts.largest != ""
  if is_total == false && has_smallest == false && has_largest == false {
    return Err(
      FThrow(
        error_obj(
          rt,
          if arg0 is VUndefined {
            "TypeError"
          } else {
            "RangeError"
          },
          "either smallestUnit or largestUnit is required",
        ),
      ),
    )
  }
  let lr0 = opts.lr
  let sr0 = opts.sr
  let mode0 = opts.mode
  let inc = opts.increment
  // 28.x: for Duration.round an "auto" largestUnit means the largest
  // non-zero field of the SOURCE duration, not the smallestUnit. Otherwise
  // `P40D.round({smallestUnit:"seconds"})` would collapse into seconds.
  let explicit_largest = opts.largest != "" && opts.largest != "auto"
  let auto_lr = {
    let keys = tm_dur_keys()
    let mut r = 0
    let mut k = 0
    while k < keys.length() {
      if tm_num_field(rt, id, keys[k]) != 0 {
        r = k
        break
      }
      k = k + 1
    }
    r
  }
  // 28.x: the string shorthand is exactly { smallestUnit: u }, so a
  // non-TemporalUnit such as "era" / "eraYear" / "auto" must be a
  // RangeError. tm_unit_rank's fallback (9) used to let them through.
  if round_shorthand != "" && tm_unit_valid(round_shorthand, false) == false {
    return Err(
      FThrow(error_obj(rt, "RangeError", "invalid smallestUnit for round")),
    )
  }
  let (lr, sr, mode) = if round_shorthand != "" {
    let r = tm_unit_rank(round_shorthand)
    // 28.x: the string shorthand is exactly { smallestUnit: u }, so the
    // largestUnit stays "auto" (largest non-zero field of the SOURCE).
    // Using sr collapsed P4DT5H6M... into PT101H for round("hour").
    (if auto_lr > r { r } else { auto_lr }, r, "halfExpand")
  } else if explicit_largest == false && is_total == false {
    // 28.x: an auto largestUnit can never be FINER than smallestUnit;
    // clamp it to the smallest unit so BalanceTimeDuration has a valid
    // coarse -> fine range to decompose into.
    (if auto_lr > sr0 { sr0 } else { auto_lr }, sr0, mode0)
  } else {
    (lr0, sr0, mode0)
  }
  // 28.x RoundDuration: without a relativeTo, balancing calendar units
  // has no starting point. Mirrors the TotalDuration check above (which
  // only covered is_total): a year/month/week smallest or largest unit,
  // or a duration carrying years/months/weeks, is a RangeError.
  if is_total == false &&
    opts.rel_value is VUndefined &&
    (sr <= 2 || (explicit_largest && lr <= 2) || has_calendar_above_days) {
    return Err(
      FThrow(
        error_obj(
          rt, "RangeError", "a starting point is required for balancing calendar units",
        ),
      ),
    )
  }
  // 28.x ToTemporalRoundingOptions / round: rounding a calendar unit to
  // an increment other than 1 is only allowed when the resolved largest
  // unit is NOT coarser than smallestUnit (no balancing across a rounded
  // calendar increment). lr/sr/inc are all values already read by the
  // single options pass; this adds NO observable Get.
  //   weeks + 99, auto largest -> months/weeks or years/weeks: RangeError
  //   weeks + 99, largestUnit weeks -> legal
  //   months + 8, largestUnit years -> RangeError ; months + 8, auto -> legal
  //   days + 1e7, auto largest clamped to days -> legal
  if sr >= 0 && sr <= 3 && inc != 1.0 && lr < sr {
    return Err(
      FThrow(
        error_obj(
          rt, "RangeError", "cannot balance with a calendar rounding increment",
        ),
      ),
    )
  }
  // 28.x ToRelativeTemporalObject -> RoundDuration / TotalDuration on
  // the civil axis. Calendar units are only resolvable when a relativeTo
  // was supplied; the epoch-nanosecond axis below stays authoritative for
  // purely time-based durations.
  // 28.x TemporalDurationPrototypeTotal (total/order-of-operations.js):
  // ToRelativeTemporalObject runs BEFORE GetTemporalUnit("unit"), so the
  // observable order is relativeTo + its property-bag fields, then
  // get options.unit / .toString / call . The axis was resolved by
  // tm_read_diff_settings (or the total opts above) at the right point.
  if is_total && total_unit == "" {
    total_unit = match tm_opt_read(rt, options, "unit", false) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  }
  if is_total && tm_unit_valid(total_unit, false) == false {
    return Err(
      FThrow(error_obj(rt, "RangeError", "invalid unit for Duration.total")),
    )
  }
  if is_total &&
    opts.rel_value is VUndefined &&
    total_unit != "" &&
    (has_calendar_above_days || tm_unit_rank(total_unit) < 3) {
    return Err(
      FThrow(
        error_obj(
          rt, "RangeError", "a starting point is required for balancing calendar units",
        ),
      ),
    )
  }
  let rel = opts.rel_axis
  match rel {
    Some(r) => {
      // 28.x TotalDurationNanoseconds with a relativeTo: the intermediate
      // target (relativeTo's epoch nanoseconds + the exact total time
      // duration) must satisfy IsValidEpochNanoseconds / ISODateWithinLimits.
      // TotalDuration computes this target even when the requested unit is
      // a calendar one, so a huge TIME component must throw before any
      // calendar walking (relativeto-*-large-time-component-out-of-range.js,
      // throws-if-date-time-invalid-with-*-relative.js). RoundDuration's
      // civil-axis nudge is a different operation and is not checked here.
      // lumen temporal.rs::total on a PLAIN relative axis uses
      // TotalRelativeDuration (ISODateWithinLimits at noon), not the
      // epoch-instant limit: "+275760-09-13" + 5 minutes is a legal
      // total even though the civil wall clock crosses the max instant.
      if is_total && r.zoned {
        let dns = tm_duration_ns(rt, id, "0")
        let target = tm_dec_add(r.epoch_ns, dns)
        let elim = "8640000000000000000000"
        if tm_dec_cmp(target, elim) > 0 || tm_dec_cmp(target, "-" + elim) < 0 {
          return Err(
            FThrow(error_obj(rt, "RangeError", "relative date out of range")),
          )
        }
      }
      // lumen temporal.rs::diff_pdt_{rounded,total}: on a PLAIN axis the
      // starting date at MIDNIGHT and the target date + wall time must
      // both satisfy ISODateTimeWithinLimits, UNLESS the difference is
      // date-only (empty duration takes the early return above the check).
      // This is the "outside the representable range for a relativeTo
      // parameter after conversion to DateTime" gate in
      // round/total/relativeto-string-limits.js for "-271821-04-19" and
      // "-271821-04-19T01:00" with a 5-minute duration.
      if r.zoned == false {
        let dns = tm_duration_ns(rt, id, "0")
        if dns != "0" {
          let lim_dt = "8640000086400000000000"
          let d1 = tm_dec_mul_small(
            tm_norm_dec(
              tm_days_from_civil(r.year, r.month, r.day).to_string(),
            ),
            86400000000000.0,
          )
          let d2 = tm_dec_add(d1, dns)
          if tm_dec_cmp(tm_dec_abs(d1), lim_dt) >= 0 ||
            tm_dec_cmp(tm_dec_abs(d2), lim_dt) >= 0 {
            return Err(
              FThrow(error_obj(rt, "RangeError", "relative date out of range")),
            )
          }
        }
      }
      let v = match
        tm_rel_round_or_total(
          rt, id, r, lr, sr, mode, inc, is_total, total_unit,
        ) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      match v {
        Some(x) => return Ok(x)
        None => ()
      }
    }
    None => ()
  }
  let ns = tm_duration_ns(rt, id, "0")
  let smallest_ns = tm_unit_ns(tm_unit_at(sr))
  let unit_ns = if smallest_ns < 0.0 { 86400000000000.0 } else { smallest_ns }
  let div = unit_ns * inc
  let sign = if ns.length() > 0 && ns[0].to_int() == 45 { -1.0 } else { 1.0 }
  let (q, r) = tm_dec_div_small(ns, div)
  let q2 = tm_apply_rounding(q, r, div, mode, sign)
  if is_total {
    // 28.x TotalDuration: the whole Duration expressed in `unit`, with
    // the exact fractional remainder (no roundingIncrement applied).
    let tns = if total_unit != "" {
      let u = tm_unit_ns(total_unit)
      if u > 0.0 {
        u
      } else {
        unit_ns
      }
    } else {
      unit_ns
    }
    return Ok(VNum(tm_ratio_to_f64(ns, tns)))
  }
  // 28.x RoundDuration with a relativeTo and a calendar smallestUnit must
  // keep the duration's calendar fields: a pure epoch-nanosecond division
  // would silently discard 11 months (end-of-month-round-up.js). When the
  // non-calendar part is exactly zero there is no remainder to nudge, so
  // the calendar fields are returned unchanged for every rounding mode.
  if sr <= 1 && ns == "0" && inc == 1.0 {
    let keys = tm_dur_keys()
    let f : Array[Double] = []
    let mut k = 0
    while k < keys.length() {
      let v = tm_num_field(rt, id, keys[k]).to_double()
      f.push(if v == 0.0 { 0.0 } else { v })
      k = k + 1
    }
    return Ok(tm_make_duration(rt, f))
  }
  let q_smallest = tm_dec_mul_small(q2, inc)
  // 28.x RoundDuration / BalanceTimeDuration: the balanced result's
  // TotalDurationNanoseconds must stay within +/-(2**53 s - 1 ns).
  // q_smallest is the rounded count of smallestUnits; multiplying by
  // unit_ns gives the exact nanosecond total of the returned Duration.
  // An exact decimal comparison is required: a Double loses the 1 ns
  // difference at 9007199254740992 s.
  let total_ns = tm_dec_mul_small(q_smallest, unit_ns)
  let lim = "9007199254740991999999999"
  if tm_dec_cmp(total_ns, lim) > 0 || tm_dec_cmp(total_ns, "-" + lim) < 0 {
    return Err(
      FThrow(error_obj(rt, "RangeError", "rounded duration out of range")),
    )
  }
  // 28.x IsValidDuration: the fields are float64, so the limit is on
  // 𝔽(total_ns), the nearest Double to the EXACT total, not on the exact
  // total itself. At ~9e24 the ULP is 2**30; ties-to-even makes
  // 9007199254740991463129088 round to exactly 2**53 × 1e9, whose
  // value in seconds is 2**53 and therefore out of range.
  let f_total_s = tm_dec_int_to_double(total_ns) / 1000000000.0
  let max_s = 9007199254740992.0
  if f_total_s >= max_s || f_total_s <= 0.0 - max_s {
    return Err(
      FThrow(error_obj(rt, "RangeError", "rounded duration out of range")),
    )
  }
  let zero : Array[Double] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
  let f = tm_decompose(q_smallest, lr, sr, sign)
  // 28.x BalanceTimeDuration: each balanced field must be a
  // float64-representable INTEGER. "Representable" does NOT mean
  // <= 2**53: e.g. 18014398509481980 microseconds is exactly
  // representable as a Double and is the prescribed result of
  // round(float64-representable-integer.js); 8692288669465520513
  // milliseconds likewise (precision-exact-in-balance-time-duration.js).
  // A field with a fractional part is the only non-integer case here;
  // the true magnitude ceiling is TotalDurationNanoseconds, already
  // checked against the exact decimal limit above
  // (out-of-range-when-converting-from-normalized-duration.js).
  let mut fi = 0
  while fi < f.length() {
    if f[fi] != floor_d(f[fi]) {
      return Err(
        FThrow(
          error_obj(rt, "RangeError", "balanced duration field out of range"),
        ),
      )
    }
    fi = fi + 1
  }
  let out : Array[Double] = []
  let mut i = 0
  while i < f.length() {
    out.push(f[i] + zero[i])
    i = i + 1
  }
  Ok(tm_make_duration(rt, out))
}

///|
/// 28.x Temporal round() on a TIME POINT (PlainDateTime / PlainTime /
/// Instant / ZonedDateTime): round the instant to `smallestUnit` and return
/// an object of the SAME brand. This is a different algorithm from
/// Duration.prototype.round, which balances a duration record.
fn tm_round_time_point(
  rt : RT,
  id : Int32,
  cname : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  let arg0 = tm_arg(args, 0)
  // 28.x ToTemporalRoundingOptions: `round("hours")` is shorthand for
  // `round({ smallestUnit: "hours" })` (smallestunit-string-shorthand.js).
  let shorthand = match arg0 {
    VStr(t) => t
    _ => ""
  }
  let options = if shorthand != "" { VUndefined } else { arg0 }
  let (inc_v, mode_v, smallest_v) = match
    tm_read_round_point_opts(rt, options) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // 13.4x: the string shorthand is exactly { smallestUnit: u } and
  // must satisfy the SAME "time" unit group as the options path.
  // tm_unit_ns("week") is a valid nanosecond count, so without this
  // gate the shorthand silently accepted calendar units
  // (roundto-invalid-string.js "week").
  // 13.4x ToTemporalRoundingOptions: Instant / PlainTime pass the
  // "time" unit group (hour..nanosecond), while PlainDateTime and
  // ZonedDateTime pass the "day" group (day..nanosecond). Rejecting
  // "day" for the latter broke smallestunit-string-shorthand.js.
  let shorthand_ok = tm_round_smallest_ok(cname, shorthand)
  if shorthand != "" && shorthand_ok == false {
    return Err(
      FThrow(error_obj(rt, "RangeError", "invalid smallestUnit for round")),
    )
  }
  let smallest = if shorthand != "" { shorthand } else { smallest_v }
  if smallest == "" {
    return Err(
      FThrow(
        error_obj(
          rt,
          if arg0 is VUndefined {
            "TypeError"
          } else {
            "RangeError"
          },
          "smallestUnit is required",
        ),
      ),
    )
  }
  // 13.4x ToTemporalRoundingOptions: smallestUnit must belong to the
  // "time" group (Instant / PlainTime) or the "day" group (PlainDateTime
  // / ZonedDateTime). tm_unit_ns("week") is a positive nanosecond count,
  // so the old < 0 test silently accepted calendar units and every
  // misspelled / case-changed / suffixed string
  // (smallestunit-invalid-string.js).
  if tm_round_smallest_ok(cname, smallest) == false {
    return Err(
      FThrow(error_obj(rt, "RangeError", "invalid smallestUnit for round")),
    )
  }
  let unit_ns = tm_unit_ns(smallest)
  let mode = if mode_v == "" { "halfExpand" } else { mode_v }
  let inc = match
    tm_check_increment_value(rt, inc_v, smallest, cname == "Instant") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // 13.4x ToTemporalRoundingOptions: in the time-point round() group the
  // "day" unit has no coarser unit, so 1 is the ONLY allowed increment.
  // The shared helper skips its divisibility block for day (maximum=1e9,
  // time_unit=false) because since/until legitimately allow any increment
  // up to 1e9 there (MaximumTemporalDurationRoundingIncrement = unset).
  if (smallest == "day" || smallest == "days") && inc != 1.0 {
    return Err(
      FThrow(error_obj(rt, "RangeError", "roundingIncrement out of range")),
    )
  }
  // 28.x TemporalZonedDateTimeRoundTo: the day branch calls
  // GetStartOfDay on dateStart/dateEnd BEFORE any rounding, so a
  // boundary outside the representable range is a RangeError
  // (round/day-rounding-out-of-range.js, get-start-of-day-throws.js).
  if cname == "ZonedDateTime" && (smallest == "day" || smallest == "days") {
    match tm_zdt_day_bounds_check(rt, id) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
  }
  let ns = tm_point_ns(rt, id, cname)
  // 28.x TemporalZonedDateTimeRoundTo: rounding happens on the LOCAL
  // time axis (epochNs + offset(tz)), then the offset is subtracted
  // back. Rounding the absolute epoch instead and storing the result as
  // local civil fields applied the offset TWICE, shifting every sub-day
  // unit by -offset (roundingmode-*.js "rounds to minute").
  let off = if cname == "ZonedDateTime" {
    tm_int_dec(tm_fixed_offset_ns(tm_zdt_tzid(rt, id)))
  } else {
    "0"
  }
  let axis = if cname == "ZonedDateTime" { tm_dec_add(ns, off) } else { ns }
  let div = unit_ns * inc
  let sign = if axis.length() > 0 && axis[0].to_int() == 45 {
    -1.0
  } else {
    1.0
  }
  let (q, r) = tm_dec_div_small(axis, div)
  // 28.x exact-time rounding: directional modes are relative to the
  // timeline, not to zero (see tm_apply_rounding_exact).
  let q2 = tm_apply_rounding_exact(q, r, div, mode)
  let rounded_axis = tm_dec_mul_small(q2, div)
  let rounded = if cname == "ZonedDateTime" {
    tm_dec_sub(rounded_axis, off)
  } else {
    rounded_axis
  }
  // 28.x CreateTemporalDateTime / ISODateTimeWithinLimits on the ROUNDED
  // time point: floor/ceil can cross the representable boundary even when
  // the receiver is legal (prototype/round/limits.js). Exact decimal
  // comparison, same lim_dt as the ISO-string / property-bag / arithmetic
  // paths.
  if cname == "PlainDateTime" {
    let lim_dt = "8640000086400000000000"
    if tm_dec_cmp(rounded, lim_dt) >= 0 ||
      tm_dec_cmp(rounded, "-" + lim_dt) <= 0 {
      return Err(
        FThrow(error_obj(rt, "RangeError", "ISO date-time out of range")),
      )
    }
  }
  if cname == "Instant" {
    match tm_check_instant_range(rt, rounded) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    let nid = obj_id_of(tm_new(rt, "Instant"))
    tm_set(rt, nid, "_ns", VStr(rounded))
    return Ok(VObj(nid))
  }
  // Split the rounded epoch back into a civil day and a time-of-day.
  let (qd, rd0) = tm_dec_div_small(rounded_axis, 86400000000000.0)
  let (days_str, rd) = if rd0 < 0.0 {
    (tm_dec_add(qd, "-1"), rd0 + 86400000000000.0)
  } else {
    (qd, rd0)
  }
  let days = tm_dec_number(days_str).to_int()
  let (y, mo, d) = tm_civil_from_days(days)
  let (qs, rs) = tm_dec_div_small(tm_int_dec(rd), 1000000000.0)
  let sec = tm_dec_number(qs).to_int()
  let nanos = rs.to_int()
  let fields : Array[Int32] = [
    sec / 3600,
    sec % 3600 / 60,
    sec % 60,
    nanos / 1000000 % 1000,
    nanos / 1000 % 1000,
    nanos % 1000,
  ]
  let v = tm_new_like(rt, id, cname)
  let nid = obj_id_of(v)
  tm_set_date(rt, nid, y, mo, d)
  tm_set_time(rt, nid, fields)
  // 28.x TemporalZonedDateTimeRoundTo: the result is a NEW record whose
  // [[EpochNanoseconds]] must be derived from the just-written civil
  // fields. tm_new_like copied the old `_ns` slot, so without this the
  // epochNanoseconds getter and toString() (via tm_zdt_local_ns) both
  // reported the un-rounded original (roundingmode-*.js / smallestunit-
  // wrong-type.js). This is the ONE derivation exit used by convert.mbt
  // and dispatch.mbt; round() was the missing caller.
  if cname == "ZonedDateTime" {
    match tm_zdt_recompute_epoch_ns(rt, nid) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
  }
  Ok(v)
}

///|
/// 28.x Temporal toString options (GetTemporalToStringOptions):
/// `smallestUnit` accepts ONLY the five singular sub-minute units; plural
/// forms, date units and "hour" are RangeError. `fractionalSecondDigits`
/// is "auto" or an integer 0..9. The two are mutually exclusive.
/// Returns (digits, unit_ns, mode): digits = -2 for "auto", -1 for
/// "minute" (seconds omitted), 0..9 for a fixed fractional width.
fn tm_to_string_order(cname : String) -> Array[String] {
  // 28.x Temporal.prototype.toString: GetOption calls in the exact order
  // asserted by the official order-of-operations fixtures. Keys with no
  // value grammar are still read so their observable getter order holds.
  if cname == "Duration" {
    return ["fractionalSecondDigits", "roundingMode", "smallestUnit"]
  }
  if cname == "ZonedDateTime" {
    return [
      "calendarName", "fractionalSecondDigits", "offset", "roundingMode", "smallestUnit",
      "timeZoneName",
    ]
  }
  if cname == "Instant" {
    return [
      "fractionalSecondDigits", "roundingMode", "smallestUnit", "timeZone",
    ]
  }
  // 28.x: PlainDate / PlainYearMonth / PlainMonthDay.toString only
  // call GetTemporalShowCalendarNameOption. Reading the precision
  // options produced three spurious observable `get` events in
  // toString/order-of-operations.js. PlainDateTime does read all four.
  if cname == "PlainDate" ||
    cname == "PlainYearMonth" ||
    cname == "PlainMonthDay" {
    return ["calendarName"]
  }
  if cname == "PlainDateTime" {
    return [
      "calendarName", "fractionalSecondDigits", "roundingMode", "smallestUnit",
    ]
  }
  ["fractionalSecondDigits", "roundingMode", "smallestUnit"]
}

///|
fn tm_to_string_settings(
  rt : RT,
  options : Value,
  cname : String,
) -> Result[(Int32, Double, String, String, String, String, String), Flow] {
  let keys = tm_to_string_order(cname)
  let mut su = ""
  let mut fd = ""
  let mut mode = ""
  let mut cal_name = ""
  let mut offset_opt = ""
  let mut tzname = ""
  // 28.x Instant.prototype.toString: the resolved time-zone identifier
  // determines the output offset string. "" means no timeZone option.
  let mut tz_id = ""
  // 28.x ToTemporalDurationToStringPrecision: only a Number value takes
  // the ToIntegerOrInfinity path. A non-Number is ToString'd and can ONLY
  // be the string "auto"; "2" produced by 2n is a RangeError
  // (fractionalseconddigits-wrong-type.js).
  let mut fd_is_number = false
  let mut i = 0
  while i < keys.length() {
    let k = keys[i]
    // 28.x GetTemporalShowOffsetOption / ToTemporalToStringPrecision:
    // fractionalSecondDigits is ToString'd (Symbol TypeError) but then
    // interpreted as a NUMBER and floored; "2.5" -> 2, "-0.6" -> -1
    // (RangeError). The other keys keep the string-enum GetOption path.
    if k == "fractionalSecondDigits" {
      let raw = match tm_get_value(rt, options, k) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if (raw is VUndefined) == false {
        fd_is_number = raw is VNum(_)
        fd = match raw {
          VSymbol(_) =>
            return Err(
              FThrow(
                error_obj(
                  rt, "TypeError", "fractionalSecondDigits cannot be a Symbol",
                ),
              ),
            )
          VStr(x) => x
          // 28.x ToTemporalDurationToStringPrecision: the value is
          // ToString'd (13.43 GetOption-observable), so use the
          // Result-carrying primitive channel just like tm_opt_read.
          // The plain `to_string` projection swallowed the
          // get/call .toString pair that propertyBagObserver asserts.
          _ =>
            match to_string_checked(raw, rt) {
              Ok(x) => x
              Err(e) => return Err(e)
            }
        }
      }
    } else if k == "timeZone" {
      // 28.x Instant.prototype.toString passes options.timeZone through
      // ToTemporalTimeZone: only a String (or undefined) is admissible.
      // tm_option_valid has no `timeZone` grammar, so tm_opt_read silently
      // accepted "null" / "1" / "true" and the option was then ignored.
      let v = match tm_get_value(rt, options, k) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if (v is VUndefined) == false && (v is VStr(_)) == false {
        return Err(
          FThrow(error_obj(rt, "TypeError", "time zone must be a string")),
        )
      }
      // A STRING time zone still has to be a valid identifier: "" is a
      // RangeError (timezone-wrong-type.js "empty string"). Use the same
      // grammar as the ZonedDateTime constructor so "UTC" / named zones
      // stay admissible and no extra observable get is introduced.
      match v {
        VStr(s) =>
          // 28.x ToTemporalTimeZoneIdentifier: EVERY string option goes
          // through ParseTimeZoneIdentifier, including "UTC" and bare
          // offsets. tm_time_zone_name_ok only validates the NAME grammar,
          // so short-circuiting on it left tz_id empty: the resolved
          // offset never replaced Instant's UTC designator, and
          // unavailable named zones never raised RangeError.
          // tm_parse_time_zone_identifier is the engine's existing
          // checked channel (pure string parse, no extra observable Get).
          match tm_parse_time_zone_identifier(rt, VStr(s)) {
            Ok(id) => tz_id = id
            Err(e) => return Err(e)
          }
        _ => ()
      }
    } else {
      let v = match tm_opt_read(rt, options, k, true) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if k == "smallestUnit" {
        su = v
      } else if k == "roundingMode" {
        mode = v
      } else if k == "calendarName" {
        cal_name = v
      } else if k == "offset" {
        offset_opt = v
      } else if k == "timeZoneName" {
        tzname = v
      }
    }
    i = i + 1
  }
  let has_fd = fd != ""
  // 28.x ToTemporalDurationToStringPrecision: smallestUnit WINS over
  // fractionalSecondDigits (it is still validated, so an invalid
  // smallestUnit such as "hour" is a RangeError). `has_fd` is only used
  // when no smallestUnit was given.
  if mode == "" {
    mode = "trunc"
  } else if tm_rounding_mode_valid(mode) == false {
    return Err(FThrow(error_obj(rt, "RangeError", "invalid roundingMode")))
  }
  let mut digits = -2
  let mut unit_ns = 1.0
  if su != "" {
    // smallestUnit-plurals-accepted.js: the plural forms of the five
    // sub-minute units are accepted by toString as well.
    if su == "minute" || su == "minutes" {
      // ToTemporalDurationToStringPrecision accepts ONLY second and
      // finer; smallestunit-valid-units.js lists "minute" as notValid.
      // Other prototypes (Instant.toString) DO allow minute, and this
      // settings reader is shared across every cname.
      if cname == "Duration" {
        return Err(
          FThrow(
            error_obj(rt, "RangeError", "invalid smallestUnit for toString"),
          ),
        )
      }
      digits = -1
      unit_ns = 60000000000.0
    } else if su == "second" || su == "seconds" {
      digits = 0
      unit_ns = 1000000000.0
    } else if su == "millisecond" || su == "milliseconds" {
      digits = 3
      unit_ns = 1000000.0
    } else if su == "microsecond" || su == "microseconds" {
      digits = 6
      unit_ns = 1000.0
    } else if su == "nanosecond" || su == "nanoseconds" {
      digits = 9
    } else {
      return Err(
        FThrow(error_obj(rt, "RangeError", "invalid smallestUnit for toString")),
      )
    }
  } else if has_fd {
    if fd == "auto" {
      digits = -2
    } else if fd_is_number == false {
      return Err(
        FThrow(
          error_obj(
            rt, "RangeError", "fractionalSecondDigits must be auto or an integer 0..9",
          ),
        ),
      )
    } else {
      // ToIntegerOrInfinity on the (stringified) number: floor toward
      // -inf, so "-0.6" becomes -1 and is out of range.
      let dnum = match tm_parse_fd_number(fd) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      let d = floor_d(dnum).to_int()
      if is_nan(dnum) || d < 0 || d > 9 {
        return Err(
          FThrow(
            error_obj(rt, "RangeError", "fractionalSecondDigits must be 0..9"),
          ),
        )
      }
      digits = d
      let mut k = 9 - digits
      unit_ns = 1.0
      while k > 0 {
        unit_ns = unit_ns * 10.0
        k = k - 1
      }
    }
  }
  Ok((digits, unit_ns, mode, cal_name, offset_opt, tzname, tz_id))
}

///|
/// Parse a canonical numeric string produced by ToString of a Number.
/// Returns NaN for anything else (null / true / BigInt / plain object
/// stringify to non-numeric text and become RangeError downstream).
fn tm_parse_fd_number(s : String) -> Result[Double, Flow] {
  if s.length() == 0 {
    return Ok(nan())
  }
  let mut i = 0
  let mut neg = false
  if s[0].to_int() == 45 {
    neg = true
    i = 1
  } else if s[0].to_int() == 43 {
    i = 1
  }
  let mut v = 0.0
  let mut seen = false
  let mut frac = 0.0
  let mut scale = 1.0
  while i < s.length() {
    let c = s[i].to_int()
    if c == 46 {
      frac = 1.0
      i = i + 1
      continue
    }
    if c < 48 || c > 57 {
      return Ok(nan())
    }
    let d = (c - 48).to_double()
    if frac == 0.0 {
      v = v * 10.0 + d
    } else {
      scale = scale * 10.0
      v = v + d / scale
    }
    seen = true
    i = i + 1
  }
  if seen == false {
    return Ok(nan())
  }
  Ok(if neg { 0.0 - v } else { v })
}

///|
/// 28.x TemporalYearMonthString / TemporalZonedDateTimeString: the
/// calendar annotation is emitted for calendarName "always" / "critical",
/// and PlainYearMonth additionally carries its referenceISODay.
fn tm_calendar_annotation(
  rt : RT,
  id : Int32,
  base : String,
  cname : String,
  cal_name : String,
) -> String {
  let cid = match tm_get(rt, id, "calendarId") {
    VStr(c) => c
    _ => "iso8601"
  }
  // 28.x GetTemporalShowCalendarNameOption: "auto" shows the calendar
  // whenever it is NOT iso8601. PlainYearMonth additionally emits its
  // referenceISODay with the annotation ("2000-05-01[u-ca=gregory]").
  let ann = if cal_name == "critical" {
    "[!u-ca=" + cid + "]"
  } else if cal_name == "always" {
    "[u-ca=" + cid + "]"
  } else if cal_name != "never" && cid != "iso8601" {
    "[u-ca=" + cid + "]"
  } else {
    ""
  }
  if ann == "" && (cname != "PlainYearMonth" || cid == "iso8601") {
    return base
  }
  if cname == "PlainYearMonth" {
    // 28.x TemporalPlainYearMonthToString: the referenceISODay of
    // [[ISODate]] is appended whenever the calendar is shown. The "day"
    // slot is written by the 4-arg constructor and copied by from().
    return base + "-" + tm_pad(tm_num_field(rt, id, "day"), 2) + ann
  }
  if cname == "ZonedDateTime" {
    // 28.x TemporalZonedDateTimeString: the calendar annotation is a
    // SEPARATE bracket after the time-zone annotation
    // (calendarname-always.js / calendarname-critical.js).
    return base + ann
  }
  base + ann
}

///|
/// Round an exact epoch-ns decimal to a toString unit. Unlike
/// RoundDuration this applies neither an increment nor a calendar.
fn tm_round_ns_for_string(
  ns : String,
  unit_ns : Double,
  mode : String,
  duration_mode : Bool,
) -> String {
  let sign = if ns.length() > 0 && ns[0].to_int() == 45 { -1.0 } else { 1.0 }
  let (q, r) = tm_dec_div_small(ns, unit_ns)
  // Duration.toString rounds the MATHEMATICAL duration value away from
  // zero (RoundNumberToIncrement); the other toString paths round on the
  // exact-time axis (YB555, proposal-temporal#2423).
  let q2 = if duration_mode {
    tm_apply_rounding(q, r, unit_ns, mode, sign)
  } else {
    tm_apply_rounding_exact(q, r, unit_ns, mode)
  }
  tm_dec_mul_small(q2, unit_ns)
}

///|
/// Format an exact epoch-ns decimal as a Temporal time string with a
/// fixed fractional width. `digits` follows tm_to_string_settings.
fn tm_time_from_ns(ns : String, digits : Int32) -> String {
  let (days0, rd0) = tm_dec_div_small(ns, 86400000000000.0)
  let rd = if rd0 < 0.0 {
    let _ = days0
    tm_int_dec(rd0 + 86400000000000.0)
  } else {
    let _ = days0
    tm_int_dec(rd0)
  }
  let (qsec, nanos) = tm_dec_div_small(rd, 1000000000.0)
  let sec = tm_dec_number(qsec).to_int()
  let h = tm_pad(sec / 3600, 2)
  let mi = tm_pad(sec % 3600 / 60, 2)
  let se = tm_pad(sec % 60, 2)
  if digits == -1 {
    return h + ":" + mi
  }
  let n9 = nanos.to_int()
  let frac = tm_pad(n9, 9)
  if digits == -2 {
    let mut end = 9
    while end > 0 && frac[end - 1].to_int() == 48 {
      end = end - 1
    }
    if end == 0 {
      return h + ":" + mi + ":" + se
    }
    return h + ":" + mi + ":" + se + "." + slice_str(frac, 0, end)
  }
  if digits == 0 {
    return h + ":" + mi + ":" + se
  }
  h + ":" + mi + ":" + se + "." + slice_str(frac, 0, digits)
}

///|
/// Format an exact epoch-ns decimal as a full ISO date + time string.
fn tm_date_from_ns(ns : String) -> String {
  let (days0, rd0) = tm_dec_div_small(ns, 86400000000000.0)
  let days_str = if rd0 < 0.0 { tm_dec_add(days0, "-1") } else { days0 }
  let (y, mo, d) = tm_civil_from_days(tm_dec_number(days_str).to_int())
  tm_year_str(y) + "-" + tm_pad(mo, 2) + "-" + tm_pad(d, 2)
}

///|
/// 28.x GetTemporalShowOffsetOption / GetTemporalShowTimeZoneNameOption:
/// `offset: "never"` drops the numeric UTC offset, `timeZoneName: "never"`
/// drops the bracketed zone annotation. Applied AFTER formatting so the
/// canonical auto string stays the single source of the base.
fn tm_zdt_show_options(
  base : String,
  cname : String,
  offset_opt : String,
  tzname : String,
) -> String {
  if cname != "ZonedDateTime" {
    return base
  }
  let mut out = base
  if tzname == "never" {
    let mut i = out.length() - 1
    while i >= 0 {
      if out[i].to_int() == 91 {
        out = slice_str(out, 0, i)
        break
      }
      i = i - 1
    }
  }
  // 28.x TemporalZonedDateTimeToString: showTimeZoneName="critical"
  // prefixes the bracketed annotation with `!` ("[!UTC]").
  if tzname == "critical" {
    let mut ci = out.length() - 1
    while ci >= 0 {
      if out[ci].to_int() == 91 {
        out = slice_str(out, 0, ci + 1) +
          "!" +
          slice_str(out, ci + 1, out.length())
        break
      }
      ci = ci - 1
    }
  }
  if offset_opt == "never" {
    // The offset immediately precedes the zone bracket: search for its
    // sign backwards, but never inside the bracketed zone annotation.
    // showOffset="never" removes ONLY the offset — the time-zone
    // annotation is controlled by showTimeZoneName and must survive
    // (toString/offset-never.js expects "...T15:23:00[UTC]").
    let mut limit = out.length()
    let mut k = out.length() - 1
    while k >= 0 {
      if out[k].to_int() == 91 {
        limit = k
        break
      }
      k = k - 1
    }
    let mut j = limit - 1
    while j >= 0 {
      let c = out[j].to_int()
      if c == 43 || c == 45 {
        out = slice_str(out, 0, j) + slice_str(out, limit, out.length())
        break
      }
      j = j - 1
    }
  }
  out
}

///|
/// 28.x Temporal.prototype.toString with options. `toJSON` and
/// `toLocaleString` keep the canonical auto formatting (no options).
fn tm_to_string_with_options(
  rt : RT,
  id : Int32,
  cname : String,
  options : Value,
  has_options : Bool,
) -> Result[String, Flow] {
  if cname == "Duration" && has_options {
    // 28.x TemporalDurationToString with ToTemporalDurationToStringPrecision:
    // only the TIME part is rounded; calendar fields are emitted unchanged.
    let (digits, unit_ns, mode, _, _, _, _) = match
      tm_to_string_settings(rt, options, cname) {
      Ok(t) => t
      Err(e) => return Err(e)
    }
    // 28.x TemporalDurationToString with auto precision: no rounding and
    // no re-balancing, so format the ORIGINAL fields. Re-decomposing the
    // exact nanosecond total into Double fields would introduce a second
    // 𝔽(x) rounding on a value > 2**53
    // (argument-duration-precision-exact-numerical-values.js).
    if digits == -2 {
      return Ok(tm_duration_string_ex(rt, id, -2))
    }
    let tkeys : Array[String] = [
      "hours", "minutes", "seconds", "milliseconds", "microseconds", "nanoseconds",
    ]
    let factors : Array[Double] = [
      3600000000000.0, 60000000000.0, 1000000000.0, 1000000.0, 1000.0, 1.0,
    ]
    let mut ns = "0"
    let mut ti = 0
    while ti < tkeys.length() {
      // 28.x: duration fields are mathematical values up to 2**53-1;
      // tm_num_field truncates via Double.to_int() and silently loses
      // MAX_SAFE_INTEGER seconds. Read the exact Double and turn it into
      // a canonical decimal string before the per-digit multiply (which
      // stays exact: digit*factor + carry < 2**53 for all six factors).
      let v = tm_int_dec(tm_dur_double_field(rt, id, tkeys[ti]))
      if v != "0" {
        ns = tm_dec_add(ns, tm_dec_mul_small(v, factors[ti]))
      }
      ti = ti + 1
    }
    let sign = if ns.length() > 0 && ns[0].to_int() == 45 { -1.0 } else { 1.0 }
    let rounded = tm_round_ns_for_string(ns, unit_ns, mode, true)
    // 28.x TemporalDurationToString: the ROUNDED exact time must remain
    // inside the valid duration range (+/-(2**53 s - 1 ns)). Rounding
    // 9007199254740991.000000001 s up with "expand" to whole seconds
    // yields 2**53 s = 9007199254740992000000000 ns, one ns past the
    // bound (toString/options-read-before-algorithmic-validation.js).
    // Exact decimal comparison: a Double would lose the 1 ns difference.
    let lim = "9007199254740991999999999"
    // 28.x TotalDurationNanoseconds includes the days field. The six
    // time keys above are the only ones re-formatted (days stays a
    // calendar field in the output string), so compute a separate
    // exact total for the range check only.
    let days_v = tm_int_dec(tm_dur_double_field(rt, id, "days"))
    let total_with_days = if days_v == "0" {
      ns
    } else {
      tm_dec_add(ns, tm_dec_mul_small(days_v, 86400000000000.0))
    }
    let rounded_total = if days_v == "0" {
      rounded
    } else {
      tm_round_ns_for_string(total_with_days, unit_ns, mode, true)
    }
    if tm_dec_cmp(rounded_total, lim) > 0 ||
      tm_dec_cmp(rounded_total, "-" + lim) < 0 {
      return Err(FThrow(error_obj(rt, "RangeError", "duration out of range")))
    }
    // 28.x: `rounded` is an EXACT decimal NANOSECOND total, already
    // rounded to unit_ns (so its low digits are zero). Feeding
    // rounded/unit_ns to tm_decompose was wrong: decompose's smallest_ns
    // comes from the rank (1 ns, 1e3 ns, 1e6 ns, 1e9 ns), and the
    // fractionalSecondDigits 1/2/4/5/7/8 unit_ns values have NO rank,
    // so q was silently rescaled and the H/M/S fields disappeared.
    // Pass the nanosecond total directly with smallest_rank 9 instead.
    let q = rounded
    // 28.x BalanceTimeDuration: the largest unit of the result is the
    // largest NON-ZERO time unit of the duration itself, clamped to the
    // precision's smallestUnit. Hard-coding 4 (hour) re-balanced a
    // microseconds-only duration into "PT5003999H35M9.48198S" instead of
    // the spec's "PT18014398509.48198S" (float64-representable-integer.js).
    let lr = {
      let ks = tm_dur_keys()
      let mut r = 9
      let mut k = 4
      while k < 10 {
        if tm_dur_double_field(rt, id, ks[k]) != 0.0 {
          r = k
          break
        }
        k = k + 1
      }
      r
    }
    // 28.x TemporalDurationToString: a rounded time part reaching one
    // whole day is balanced INTO dateDuration.days, and never further
    // into months/years ("units balance only up to days"). tm_decompose
    // only emits time fields, so 86400e9 ns otherwise shows as "T24H".
    // DefaultTemporalLargestUnit: only a NON-ZERO dateDuration makes
    // "day" the largest balancing unit of the time part. A pure time
    // duration keeps its own largest non-zero time unit (hours), so
    // 18446744073 s stays "PT18446744073.709552616S" and never becomes
    // "P213503DT...".
    let has_date = tm_dur_double_field(rt, id, "years") != 0.0 ||
      tm_dur_double_field(rt, id, "months") != 0.0 ||
      tm_dur_double_field(rt, id, "weeks") != 0.0 ||
      tm_dur_double_field(rt, id, "days") != 0.0
    let mut day_carry = 0.0
    let mut day_rem = q
    if has_date {
      let (ds, dr) = tm_dec_div_small(q, 86400000000000.0)
      day_carry = tm_dec_number(ds)
      day_rem = tm_int_dec(dr)
    }
    let tf = tm_decompose(day_rem, lr, 9, sign)
    let keys = tm_dur_keys()
    let out : Array[Double] = []
    let mut k = 0
    while k < 10 {
      if k < 4 {
        let v = tm_dur_double_field(rt, id, keys[k])
        out.push(if k == 3 { v + day_carry } else { v })
      } else {
        out.push(tf[k])
      }
      k = k + 1
    }
    let tmp = obj_id_of(tm_make_duration(rt, out))
    return Ok(tm_duration_string_ex(rt, tmp, digits))
  }
  let mut digits = -2
  // ZonedDateTime's [[EpochNanoseconds]] is the UTC axis; the ISO string
  // must show the LOCAL axis (epoch + offset), via the single derivation
  // exit's inverse.
  let mut ns = if cname == "ZonedDateTime" {
    tm_zdt_local_ns(rt, id)
  } else {
    tm_point_ns(rt, id, cname)
  }
  if has_options {
    let (d, unit_ns, mode, cal_name, offset_opt, tzname, tz_id) = match
      tm_to_string_settings(rt, options, cname) {
      Ok(t) => t
      Err(e) => return Err(e)
    }
    digits = d
    if d != -2 {
      ns = tm_round_ns_for_string(ns, unit_ns, mode, false)
      // 28.x ISODateTimeWithinLimits on the ROUNDED exact time: rounding
      // can cross the representable boundary even when the receiver is
      // legal (toString/rounding-edge-of-range.js). Mirror the ISO-string
      // path in ch28_temporal_static.mbt and the property-bag path:
      // -lim_dt < ns < lim_dt, lim_dt = nsMaxInstant + nsPerDay.
      // Exact decimal: a Double loses the 1 ns granularity at 8.64e21.
      if cname == "PlainDateTime" ||
        cname == "Instant" ||
        cname == "ZonedDateTime" {
        let lim_dt = "8640000086400000000000"
        if tm_dec_cmp(ns, lim_dt) >= 0 || tm_dec_cmp(ns, "-" + lim_dt) <= 0 {
          return Err(
            FThrow(error_obj(rt, "RangeError", "ISO date-time out of range")),
          )
        }
      }
    }
    let base = if cname == "PlainTime" {
      tm_time_from_ns(ns, digits)
    } else if cname == "PlainYearMonth" || cname == "PlainMonthDay" {
      let raw = tm_to_string_value(rt, id, cname)
      let md_cid = match tm_get(rt, id, "calendarId") {
        VStr(c) => c
        _ => "iso8601"
      }
      if cname == "PlainMonthDay" && md_cid == "iso8601" &&
        cal_name != "always" &&
        cal_name != "critical" {
        slice_str(raw, 5, raw.length())
      } else {
        raw
      }
    } else {
      let date = tm_date_from_ns(ns)
      let time = tm_time_from_ns(ns, digits)
      tm_point_string_base(rt, id, cname, date, time)
    }
    // 28.x: an explicit timeZone replaces Instant's UTC designator with
    // the resolved offset string (+00:00 for UTC / Z / annotation).
    let base2 = if cname == "Instant" && tz_id != "" {
      let off = if tz_id == "UTC" || tz_id == "+00:00" {
        "+00:00"
      } else if tz_id.length() == 6 &&
        (tz_id[0].to_int() == 43 || tz_id[0].to_int() == 45) {
        tz_id
      } else {
        "+00:00"
      }
      if off == tz_id && off != "+00:00" {
        // 28.x GetOffsetNanosecondsFor: an offset time zone's local
        // date-time is epoch + offset (not the UTC axis with a new
        // designator). tm_dec_add keeps the exact-ns decimal string;
        // (mins*60).to_string() + "000000000" is the ns magnitude.
        let hh = (tz_id[1].to_int() - 48) * 10 +
          (tz_id[2].to_int() - 48)
        let mm = (tz_id[4].to_int() - 48) * 10 +
          (tz_id[5].to_int() - 48)
        let mag = ((hh * 60 + mm) * 60).to_string() + "000000000"
        let shift = if tz_id[0].to_int() == 45 {
          "-" + mag
        } else {
          mag
        }
        let lns = tm_dec_add(ns, shift)
        tm_date_from_ns(lns) + "T" + tm_time_from_ns(lns, digits) + off
      } else {
        slice_str(base, 0, base.length() - 1) + off
      }
    } else {
      base
    }
    let shown = tm_zdt_show_options(base2, cname, offset_opt, tzname)
    return Ok(tm_calendar_annotation(rt, id, shown, cname, cal_name))
  }
  let time = tm_time_from_ns(ns, digits)
  if cname == "PlainTime" {
    return Ok(time)
  }
  let date = tm_date_from_ns(ns)
  if cname == "Instant" {
    return Ok(date + "T" + time + "Z")
  }
  if cname == "PlainDateTime" {
    return Ok(date + "T" + time)
  }
  if cname == "ZonedDateTime" {
    let tz = match tm_get(rt, id, "timeZoneId") {
      VStr(t) => t
      _ => "UTC"
    }
    let off = if tz == "UTC" || tz == "+00:00" || tz == "Z" {
      "+00:00"
    } else if tz.length() == 6 && (tz[0].to_int() == 43 || tz[0].to_int() == 45) {
      tz
    } else {
      "+00:00"
    }
    return Ok(date + "T" + time + off + "[" + tz + "]")
  }
  Ok(tm_to_string_value(rt, id, cname))
}
