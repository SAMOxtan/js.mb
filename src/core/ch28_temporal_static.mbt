///|
/// Temporal static methods and the Temporal.Now namespace.
///
/// Static `from` / `compare` / `fromEpoch*` are the entry points that most
/// test262 generated cases use before touching any instance method, so they
/// own the ISO-string and property-bag conversions.

///|
fn tm_static(
  rt : RT,
  cname : String,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if m == "compare" {
    // 28.x GetOptionsObject on the third argument: null, primitives and
    // symbols are TypeError; unknown unit/rounding/overflow values are
    // RangeError (compare/options-wrong-type.js and the generated families).
    match tm_options_check(rt, "compare", tm_arg(args, 2)) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    let ai = match tm_to_temporal(rt, cname, tm_arg(args, 0)) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let bi = match tm_to_temporal(rt, cname, tm_arg(args, 1)) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    // 28.x: calendar units cannot be compared without a relativeTo, so
    // Duration.compare(1y, 0) throws RangeError (options-undefined.js).
    if cname == "Duration" {
      let rel = get_value_prop(rt, tm_arg(args, 2), "relativeTo")
      let has_cal = tm_num_field(rt, ai, "years") != 0 ||
        tm_num_field(rt, ai, "months") != 0 ||
        tm_num_field(rt, ai, "weeks") != 0 ||
        tm_num_field(rt, bi, "years") != 0 ||
        tm_num_field(rt, bi, "months") != 0 ||
        tm_num_field(rt, bi, "weeks") != 0
      if has_cal && rel is VUndefined {
        return Err(
          FThrow(
            error_obj(
              rt, "RangeError", "a starting point is required for balancing calendar units",
            ),
          ),
        )
      }
    }
    return Ok(VNum(tm_cmp_records(rt, ai, bi, cname).to_double()))
  }
  if m == "from" {
    // `from(item, options)` observes the overflow option before the
    // algorithmic conversion (from/overflow-invalid-string.js).
    match tm_options_check(rt, "from", tm_arg(args, 1)) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    let id = match tm_to_temporal(rt, cname, tm_arg(args, 0)) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(VObj(id))
  }
  if m == "fromEpochNanoseconds" ||
    m == "fromEpochMicroseconds" ||
    m == "fromEpochMilliseconds" ||
    m == "fromEpochSeconds" {
    let v = tm_arg(args, 0)
    if m == "fromEpochNanoseconds" {
      // 28.x: fromEpochNanoseconds goes through ToBigInt, so ONLY a BigInt
      // is accepted (undefined / null / Number / Symbol are TypeError).
      match v {
        VBigInt(_) => ()
        _ =>
          return Err(
            FThrow(
              error_obj(
                rt, "TypeError", "fromEpochNanoseconds requires a BigInt",
              ),
            ),
          )
      }
    } else {
      // 28.x: fromEpochSeconds / Milliseconds / Microseconds go through
      // ToNumber: a Number (or undefined, which becomes NaN -> RangeError)
      // is allowed, but BigInt, Symbol, Boolean, String and objects are
      // TypeError (fromEpochMilliseconds/argument.js, non-integer.js).
      match v {
        VNum(_) => ()
        VUndefined =>
          return Err(
            FThrow(
              error_obj(rt, "RangeError", "epoch value is not a finite integer"),
            ),
          )
        _ =>
          return Err(
            FThrow(error_obj(rt, "TypeError", "epoch value must be a Number")),
          )
      }
    }
    let k = if m == "fromEpochNanoseconds" {
      0
    } else if m == "fromEpochMicroseconds" {
      3
    } else if m == "fromEpochMilliseconds" {
      6
    } else {
      9
    }
    let base = match tm_ns_string(rt, v) {
      Ok(s) => s
      Err(e) => return Err(e)
    }
    let ns = tm_dec_mul_pow10(base, k)
    match tm_check_instant_range(rt, ns) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    let id = obj_id_of(tm_new(rt, "Instant"))
    tm_set(rt, id, "_ns", VStr(ns))
    return Ok(VObj(id))
  }
  if m == "toJSON" || m == "toString" {
    return Ok(VStr(tm_to_string_value(rt, obj_id_of(tm_new(rt, cname)), cname)))
  }
  tm_static_generic(rt, cname, m)
}

///|
fn tm_dec_mul_pow10(s : String, k : Int32) -> String {
  if k == 0 {
    return s
  }
  let neg = s.length() > 0 && s[0].to_int() == 45
  let body = if neg { slice_str(s, 1, s.length()) } else { s }
  if body == "0" {
    return "0"
  }
  let mut out = body
  let mut i = 0
  while i < k {
    out = out + "0"
    i = i + 1
  }
  if neg {
    "-" + out
  } else {
    out
  }
}

///|
/// ToTemporalX(argument): an object that already has the exact brand is
/// returned unchanged; a string is parsed as ISO 8601; a property bag is
/// converted through the constructor's field list.

///|
/// Parse the subset of TemporalInstantString used by `from`: an ISO date-time
/// with optional fractional seconds and a required Z / numeric offset.
/// Returns the epoch-nanoseconds string.

///|
/// Parse "YYYY-MM-DD" / "YYYY-MM-DDTHH:MM:SS[.fff...][Z|±HH:MM][...]"
/// into its nine numeric components. Rejects malformed forms with RangeError,
/// matching the `argument-string-*` generated families.

///|
/// Parse the leading year-month of a PlainYearMonth string. The remaining
/// characters (time, UTC designator, annotations) belong to the
/// ParseTemporalYearMonthString grammar and are ignored here.
fn tm_parse_year_month(rt : RT, s : String) -> Result[(Int32, Int32), Flow] {
  let mut i = 0
  let sign0 = if s.length() > 0 { s[0].to_int() } else { 0 }
  let mut y = 0
  if sign0 == 43 || sign0 == 45 {
    let v = tm_iso_digits(s, 1, 6)
    if v < 0 || (sign0 == 45 && v == 0) {
      return Err(FThrow(error_obj(rt, "RangeError", "invalid ISO year")))
    }
    y = if sign0 == 45 { 0 - v } else { v }
    i = 7
  } else {
    let v = tm_iso_digits(s, 0, 4)
    if v < 0 {
      return Err(FThrow(error_obj(rt, "RangeError", "invalid ISO year")))
    }
    y = v
    i = 4
  }
  // The month separator "-" is OPTIONAL in the compact grammar
  // ("197611", "+00197611", "-009999-11").
  if i < s.length() && s[i].to_int() == 45 {
    i = i + 1
  }
  if i + 2 > s.length() {
    return Err(FThrow(error_obj(rt, "RangeError", "invalid ISO month")))
  }
  let mo = tm_iso_digits(s, i, 2)
  if mo < 0 || mo < 1 || mo > 12 {
    return Err(FThrow(error_obj(rt, "RangeError", "invalid ISO month")))
  }
  Ok((y, mo))
}

///|
/// Parse a Temporal ISO date-time string into its nine numeric components.
/// The full grammar (extended years, separator variants, annotations, UTC
/// offsets and leap seconds) lives in ch28_temporal_iso.mbt; this wrapper
/// keeps the 9-tuple contract expected by the conversion layer.
fn tm_parse_iso_parts(
  rt : RT,
  s : String,
  cname : String,
) -> Result[
  (Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32),
  Flow,
] {
  let r = match tm_scan_iso(rt, s, cname == "ZonedDateTime") {
    Ok(x) => x
    Err(e) => {
      // ParseTemporalYearMonthString accepts a year-month-only form
      // ("1976-11", "+002020-01") with optional annotations and time
      // fields that are ignored; the general date parser requires a day.
      if cname != "PlainYearMonth" {
        return Err(e)
      }
      let (y, mo) = match tm_parse_year_month(rt, s) {
        Ok(t) => t
        Err(e2) => return Err(e2)
      }
      // The trailing annotations must still obey the ISO annotation
      // grammar (critical-unknown / invalid-calendar families).
      let mut k = 0
      while k < s.length() && s[k].to_int() != 91 {
        k = k + 1
      }
      if k < s.length() {
        match tm_iso_annotations(rt, s, k) {
          Ok(_) => ()
          Err(e2) => return Err(e2)
        }
      }
      return Ok((y, mo, 1, 0, 0, 0, 0, 0, 0))
    }
  }
  Ok(
    (
      r.year,
      r.month,
      r.day,
      r.hour,
      r.minute,
      r.second,
      r.millisecond,
      r.microsecond,
      r.nanosecond,
    ),
  )
}

///|
/// ParseTemporalInstantString: full ISO scan plus exact epoch-nanoseconds
/// conversion including the signed UTC offset.
fn tm_parse_instant_string(rt : RT, s : String) -> Result[String, Flow] {
  let r = match tm_scan_iso(rt, s, true) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  Ok(tm_iso_epoch_ns(rt, r))
}

///|
/// Temporal.Now.* namespace methods. The engine has no wall clock / host
/// time-zone database (zero-dependency constraint), so these return the
/// deterministic ISO epoch object. test262 uses these mostly for brand and
/// return-shape assertions; agent/timezone-dependent cases remain in I-002.
fn tm_now_method(
  rt : RT,
  m : String,
  _args : Array[Value],
) -> Result[Value, Flow] {
  if m == "timeZoneId" {
    return Ok(VStr("UTC"))
  }
  let cname = if m == "instant" {
    "Instant"
  } else if m == "plainDate" || m == "plainDateISO" {
    "PlainDate"
  } else if m == "plainDateTime" || m == "plainDateTimeISO" {
    "PlainDateTime"
  } else if m == "plainTimeISO" {
    "PlainTime"
  } else if m == "zonedDateTime" || m == "zonedDateTimeISO" {
    "ZonedDateTime"
  } else {
    return Ok(VUndefined)
  }
  let id = obj_id_of(tm_new(rt, cname))
  tm_set(rt, id, "_ns", VStr("0"))
  tm_set_date(rt, id, 1970, 1, 1)
  tm_set_time(rt, id, [0, 0, 0, 0, 0, 0])
  tm_set(rt, id, "calendarId", VStr("iso8601"))
  tm_set(rt, id, "timeZoneId", VStr("UTC"))
  Ok(VObj(id))
}
