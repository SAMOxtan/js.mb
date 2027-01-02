///|
/// Temporal constructor and method dispatch (ECMA-262 Temporal).
///
/// Routing contract: `native_dispatch.mbt` maps every `Temporal.*` name to
/// `tm_dispatch` (call) or `tm_construct` ([[Construct]]). Name grammar:
///   Temporal.<Type>                       constructor
///   Temporal.<Type>.<static>              static method
///   Temporal.<Type>.prototype.<method>    prototype method
///   Temporal.<Type>.prototype.get.<key>   intrinsic getter
///   Temporal.Now.<method>                 namespace method
///
/// Validation order follows the spec algorithms: options normalisation and
/// ToIntegerWithTruncation happen before calendar/arithmetic work, so the
/// generated `options-*`, `argument-*` and `order-of-operations` test
/// families observe the right exception type and the right read order.

///|
fn tm_split(name : String) -> (String, String) {
  let rest = slice_str(name, 9, name.length())
  let mut i = 0
  while i < rest.length() {
    if rest[i].to_int() == 46 {
      return (slice_str(rest, 0, i), slice_str(rest, i + 1, rest.length()))
    }
    i = i + 1
  }
  (rest, "")
}

///|
fn tm_arg(args : Array[Value], i : Int32) -> Value {
  if i < args.length() {
    args[i]
  } else {
    VUndefined
  }
}

///|
fn tm_opt_type(rt : RT, options : Value) -> Result[Unit, Flow] {
  // 28.x GetOptionsObject: undefined means "no options", but null is a
  // primitive and must throw TypeError (options-wrong-type.js).
  if options is VUndefined {
    return Ok(())
  }
  if options is VNull {
    return Err(
      FThrow(error_obj(rt, "TypeError", "options argument must be an object")),
    )
  }
  match options {
    VObj(_) | VFunc(_) | VNative(_) => Ok(())
    _ =>
      Err(
        FThrow(error_obj(rt, "TypeError", "options argument must be an object")),
      )
  }
}

///|
fn tm_iso_range(rt : RT, y : Int32, m : Int32, d : Int32) -> Result[Unit, Flow] {
  // 28.x ISO date limits: ±100,000,000 days from the epoch are
  // -271821-04-19 and +275760-09-13. A year-only comparison is not enough:
  // the boundary years admit only part of their first / last month.
  if y > 275760 || y < -271821 {
    return Err(FThrow(error_obj(rt, "RangeError", "ISO year out of range")))
  }
  if m < 1 || m > 12 {
    return Err(FThrow(error_obj(rt, "RangeError", "ISO month out of range")))
  }
  if y == 275760 && (m > 9 || (m == 9 && d > 13)) {
    let at = " (" + y.to_string() + "-" + m.to_string() + "-" + d.to_string() + ")"
    return Err(
      FThrow(error_obj(rt, "RangeError", "ISO date beyond maximum" + at)),
    )
  }
  if y == -271821 && (m < 4 || (m == 4 && d < 19)) {
    let at = " (" + y.to_string() + "-" + m.to_string() + "-" + d.to_string() + ")"
    return Err(
      FThrow(error_obj(rt, "RangeError", "ISO date before minimum" + at)),
    )
  }
  if d < 1 || d > tm_days_in_month(y, m) {
    return Err(FThrow(error_obj(rt, "RangeError", "ISO day out of range")))
  }
  Ok(())
}

///|
///|
/// CLDR calendar identifiers recognized by ECMA-402 Temporal. Any other
/// identifier keeps the ISO-8601-only behaviour (ToTemporalCalendarIdentifier
/// raises RangeError), so existing "unsupported calendar" cases stay intact.
fn tm_cldr_calendars() -> Array[String] {
  [
    "buddhist", "chinese", "coptic", "dangi", "ethioaa", "ethiopic",
    "gregory", "hebrew", "indian", "islamic-civil", "islamic-tbla",
    "islamic-umalqura", "japanese", "persian", "roc",
  ]
}

///|
/// CLDR Unicode locale extension type aliases for the `ca` key, copied
/// from native_dispatch.mbt::intl_u_aliases (calendar.xml). CanonicalizeUValue
/// runs in ToTemporalCalendarIdentifier before the identifier grammar, so a
/// property bag {calendar:"islamicc"} or a [u-ca=islamicc] annotation must
/// land in the "islamic-civil" calendar slot.
fn tm_cldr_cal_alias(t : String) -> String {
  let l = tm_lower(t)
  if l == "islamicc" {
    "islamic-civil"
  } else if l == "ethiopic-amete-alem" {
    "ethioaa"
  } else {
    l
  }
}

///|
fn tm_is_cldr_calendar(t : String) -> Bool {
  let mut i = 0
  let names = tm_cldr_calendars()
  while i < names.length() {
    if names[i] == tm_cldr_cal_alias(t) {
      return true
    }
    i = i + 1
  }
  false
}

///|
/// ISO range check with CALENDAR month lengths (same bounds as
/// tm_iso_range, but the day legality is decided by the calendar).
fn tm_cal_range(
  rt : RT,
  y : Int32,
  m : Int32,
  d : Int32,
  cal : String,
) -> Result[Unit, Flow] {
  // The ISO year/month/day boundary applies to ISO-axis DATE fields, not
  // to a non-ISO calendar's own field year (lumen iso_date_within_limits).
  if cal != "iso8601" {
    if d < 1 || d > tm_cal_days_in_month(cal, y, m) {
      return Err(FThrow(error_obj(rt, "RangeError", "ISO day out of range")))
    }
    return Ok(())
  }
  if y > 275760 || y < -271821 {
    return Err(
      FThrow(error_obj(rt, "RangeError", "ISO date out of range")),
    )
  }
  if y == 275760 && (m > 9 || (m == 9 && d > 13)) {
    return Err(
      FThrow(error_obj(rt, "RangeError", "ISO date beyond maximum")),
    )
  }
  if y == -271821 && (m < 4 || (m == 4 && d < 19)) {
    return Err(
      FThrow(error_obj(rt, "RangeError", "ISO date before minimum")),
    )
  }
  if d < 1 || d > tm_cal_days_in_month(cal, y, m) {
    return Err(FThrow(error_obj(rt, "RangeError", "ISO day out of range")))
  }
  Ok(())
}

///|
///|
///|
fn tm_calendar(rt : RT, v : Value) -> Result[String, Flow] {
  if v is VUndefined {
    return Ok("iso8601")
  }
  // 28.x ToTemporalCalendarSlotValue: only a String (or an object with
  // a calendar slot) is admissible. Projecting null / true / 1 / 1n /
  // Symbol() through ToString made them strings that hit the
  // identifier grammar's RangeError (calendar-wrong-type.js expects
  // TypeError). A String with an unknown identifier stays RangeError.
  match v {
    VStr(s) =>
      // A CLDR calendar identifier is canonicalized to lower case and
      // carried in the calendar slot (calendarId / toString annotation).
      // 28.x ParseTemporalCalendarString: a Temporal ISO string (optionally
      // with a [u-ca=...] annotation) carries its calendar in the
      // annotation, defaulting to iso8601. tm_calendar_value_ok is the
      // shared ISO-string / annotation check used by property bags.
      // 28.x ToTemporalCalendarSlotValue: a bare identifier must also pass
      // the calendar-ID grammar (tm_calendar_id_ok), not just the loose
      // Temporal-ISO-string check used by property bags. Rejects
      // "11111111" / "1111-11-11" / "1997-12-04[u-ca=iso8601]" / "notacal".
      if tm_is_cldr_calendar(s) && tm_calendar_id_ok(s) {
        Ok(tm_cldr_cal_alias(s))
      } else if tm_lower(s) == "iso8601" ||
        (tm_calendar_value_ok(s) && tm_calendar_id_ok(s)) {
        Ok("iso8601")
      } else {
        Err(
          FThrow(error_obj(rt, "RangeError", "unsupported calendar: " + s)),
        )
      }
    // Only the five Temporal brands carry the calendar slot.
    VObj(oid) if tm_calendar_obj_ok(rt, VObj(oid)) => return Ok("iso8601")
    _ =>
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "calendar must be a string or Temporal object",
          ),
        ),
      )
  }
}

///|
fn tm_time_fields(
  rt : RT,
  args : Array[Value],
  off : Int32,
) -> Result[Array[Int32], Flow] {
  let fields : Array[Int32] = []
  let mut i = 0
  while i < 6 {
    let v = tm_arg(args, off + i)
    let n = if v is VUndefined {
      0
    } else {
      match tm_to_int(rt, v) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    }
    fields.push(n)
    i = i + 1
  }
  let limits : Array[Int32] = [23, 59, 59, 999, 999, 999]
  let mut k = 0
  while k < 6 {
    if fields[k] < 0 || fields[k] > limits[k] {
      return Err(FThrow(error_obj(rt, "RangeError", "time field out of range")))
    }
    k = k + 1
  }
  Ok(fields)
}

///|
fn tm_set_time(rt : RT, id : Int32, fields : Array[Int32]) -> Unit {
  let names : Array[String] = [
    "hour", "minute", "second", "millisecond", "microsecond", "nanosecond",
  ]
  let mut i = 0
  while i < 6 {
    tm_set(rt, id, names[i], VNum(fields[i].to_double()))
    i = i + 1
  }
}

///|
fn tm_set_date(rt : RT, id : Int32, y : Int32, m : Int32, d : Int32) -> Unit {
  tm_set(rt, id, "year", VNum(y.to_double()))
  tm_set(rt, id, "month", VNum(m.to_double()))
  tm_set(rt, id, "day", VNum(d.to_double()))
}

///|
/// 28.x constructors. Every one throws TypeError when called without `new`
/// (they are not callable without [[Construct]]), which is enforced by
/// routing only through `call_native_new`.
/// 9.1.?? / 10.2.2 OrdinaryCreateFromConstructor: when a Temporal
/// intrinsic constructor is reached through `super()` of a derived class,
/// the new object's [[Prototype]] comes from newTarget.prototype while its
/// internal brand remains the intrinsic one. This is what makes subclass
/// instances valid receivers for every 28.x method.
fn tm_new_from_constructor(
  rt : RT,
  cname : String,
  new_target : Value,
) -> Result[Value, Flow] {
  let default_proto = proto_of(rt, tm_brand(cname) + ".prototype")
  let nid = func_id_of(new_target)
  // 10.2.2 / 9.1.??: GetPrototypeFromConstructor is a 10.1.8 [[Get]]
  // through the constructor object. A throwing `prototype` accessor is an
  // abrupt completion and must be propagated, not collapsed to VUndefined.
  let pid = if nid >= 0 && nid < rt.funcs.length() {
    match get_prop_accessor(rt, VFunc(nid), "prototype") {
      Ok(p) =>
        match p {
          VObj(i) => i
          _ => default_proto
        }
      Err(e) => return Err(e)
    }
  } else {
    default_proto
  }
  Ok(VObj(new_obj(rt, tm_brand(cname), pid)))
}

///|
fn tm_construct(
  rt : RT,
  name : String,
  args : Array[Value],
  new_target : Value,
) -> Result[Value, Flow] {
  let cname = slice_str(name, 9, name.length())
  // 28.x: only the eight intrinsic constructors are [[Construct]]-able.
  // A prototype method (Temporal.X.prototype.m) reached through `new`
  // must throw TypeError (every */not-a-constructor.js case).
  let mut ci = 0
  while ci < cname.length() {
    if cname[ci].to_int() == 46 {
      return tm_type(rt, "Temporal method is not a constructor")
    }
    ci = ci + 1
  }
  if cname == "Instant" {
    // 28.x: epochNanoseconds = ? ToBigInt(argument). A String is parsed
    // by StringToBigInt (basic.js "217175010123456789", bad strings are
    // SyntaxError), Bool is 1n/0n, but Number / undefined / null /
    // Symbol are TypeError (argument.js). ch21_to_bigint_strict is the
    // engine's existing ToBigInt channel with exactly that split.
    let ns = match ch21_to_bigint_strict(rt, tm_arg(args, 0)) {
      Ok(VBigInt(t)) => tm_norm_dec(t)
      Ok(_) => return tm_type(rt, "Instant requires a BigInt epochNanoseconds")
      Err(e) => return Err(e)
    }
    if ns.length() == 0 {
      return tm_type(rt, "Instant requires a BigInt epochNanoseconds")
    }
    match tm_check_instant_range(rt, ns) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    let id = obj_id_of(
      match tm_new_from_constructor(rt, cname, new_target) {
        Ok(o) => o
        Err(e) => return Err(e)
      },
    )
    tm_set(rt, id, "_ns", VStr(ns))
    return Ok(VObj(id))
  }
  if cname == "Duration" {
    let keys : Array[String] = [
      "years", "months", "weeks", "days", "hours", "minutes", "seconds", "milliseconds",
      "microseconds", "nanoseconds",
    ]
    let id = obj_id_of(
      match tm_new_from_constructor(rt, cname, new_target) {
        Ok(o) => o
        Err(e) => return Err(e)
      },
    )
    let mut sign = 0
    let mut i = 0
    // 28.x IsValidDurationRecord: years/months/weeks are bounded by 2^32-1;
    // the remaining fields must keep |TotalDurationNanoseconds| within
    // (2^53-1) seconds = 9007199254740991e9 ns. R170 removed the Int32
    // ceiling of tm_to_int_d but must replace it with THIS bound, otherwise
    // Number.MAX_VALUE / 2^32 are silently accepted (large-number.js,
    // out-of-range.js).
    let dur_factors : Array[Double] = [
      0.0, 0.0, 0.0, 86400000000000.0, 3600000000000.0, 60000000000.0, 1000000000.0,
      1000000.0, 1000.0, 1.0,
    ]
    // 28.x IsValidDurationRecord: maxTimeDuration =
    // 2**53 × 10**9 − 1 ns. Accumulate in the exact decimal-string domain
    // (a Double product n*1e9 loses the 1 ns boundary), matching
    // tm_duration_ns / tm_to_string_with_options' existing channel.
    let mut total_dec = "0"
    while i < 10 {
      let v = tm_arg(args, i)
      // 28.3.2.1 / 7.5.10 IsValidDurationRecord: each field must be an
      // integral Number; tm_to_int_d truncates 1.1 to 1, so
      // fractional-throws-rangeerror.js never saw its RangeError.
      // tm_dur_field_num is the existing ToNumber+require-integral
      // channel (also rejects NaN / +-Infinity).
      let n = if v is VUndefined {
        0.0
      } else {
        match tm_dur_field_num(rt, v) {
          // Duration fields are mathematical values: -0 normalizes to +0.
          // tm_dur_field_num preserves the Double -0 (ToNumber(-0) is -0),
          // which made Temporal.Duration/basic.js assertDuration(-0) fail
          // "Expected SameValue(-0, 0) to be true" (AO 2 new reds).
          Ok(x) => if x == 0.0 { 0.0 } else { x }
          Err(e) => return Err(e)
        }
      }
      if n > 0.0 {
        if sign < 0 {
          return Err(
            FThrow(
              error_obj(
                rt, "RangeError", "Duration fields must have the same sign",
              ),
            ),
          )
        }
        sign = 1
      } else if n < 0.0 {
        if sign > 0 {
          return Err(
            FThrow(
              error_obj(
                rt, "RangeError", "Duration fields must have the same sign",
              ),
            ),
          )
        }
        sign = -1
      }
      if i < 3 && (n > 4294967295.0 || n < 0.0 - 4294967295.0) {
        return Err(
          FThrow(error_obj(rt, "RangeError", "Temporal: value out of range")),
        )
      }
      let vs = tm_int_dec(n)
      if vs != "0" && dur_factors[i] > 0.0 {
        total_dec = tm_dec_add(total_dec, tm_dec_mul_small(vs, dur_factors[i]))
      }
      tm_set(rt, id, keys[i], VNum(n))
      i = i + 1
    }
    let lim = "9007199254740991999999999"
    if tm_dec_cmp(total_dec, lim) > 0 || tm_dec_cmp(total_dec, "-" + lim) < 0 {
      return Err(
        FThrow(error_obj(rt, "RangeError", "Temporal: value out of range")),
      )
    }
    return Ok(VObj(id))
  }
  if cname == "PlainDate" ||
    cname == "PlainDateTime" ||
    cname == "PlainYearMonth" ||
    cname == "PlainMonthDay" ||
    cname == "PlainTime" ||
    cname == "ZonedDateTime" {
    let id = obj_id_of(
      match tm_new_from_constructor(rt, cname, new_target) {
        Ok(o) => o
        Err(e) => return Err(e)
      },
    )
    tm_set(rt, id, "calendarId", VStr("iso8601"))
    if cname == "PlainTime" {
      let t = match tm_time_fields(rt, args, 0) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      tm_set_time(rt, id, t)
      return Ok(VObj(id))
    }
    if cname == "ZonedDateTime" {
      let ns = match tm_ns_string(rt, tm_arg(args, 0)) {
        Ok(s) => s
        Err(e) => return Err(e)
      }
      match tm_check_instant_range(rt, ns) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
      tm_set(rt, id, "_ns", VStr(ns))
      let tz = tm_arg(args, 1)
      if tz is VUndefined {
        return tm_type(rt, "time zone is required")
      }
      // 28.x ToTemporalTimeZoneIdentifier: a primitive that is not a
      // String is a TypeError. to_string_checked(null) would produce
      // "null", which passes the named-zone grammar and silently builds
      // a ZonedDateTime (ZonedDateTime/timezone-wrong-type.js).
      if (tz is VStr(_)) == false &&
        (tz is VObj(_) || tz is VFunc(_) || tz is VNative(_)) == false {
        return tm_type(rt, "time zone must be a string")
      }
      let tzid = match to_string_checked(tz, rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if tm_time_zone_name_ok(tzid) == false {
        return Err(
          FThrow(error_obj(rt, "RangeError", "invalid time zone identifier")),
        )
      }
      // Time Zone Identifiers are case-insensitive: [[TimeZone]]'s
      // identifier (and therefore the timeZoneId getter) is the
      // canonical "UTC", not the raw "uTc" passed to the constructor.
      tm_set(rt, id, "timeZoneId", VStr(tm_normalize_tzid(tzid)))
      let cal = match tm_calendar(rt, tm_arg(args, 2)) {
        Ok(s) => s
        Err(e) => return Err(e)
      }
      tm_set(rt, id, "calendarId", VStr(cal))
      // 28.x ZonedDateTime: civil fields derive from (epoch, timeZone)
      // through the single derivation exit.
      tm_zdt_localize(rt, id, ns, tm_normalize_tzid(tzid))
      return Ok(VObj(id))
    }
    // PlainDate / PlainDateTime / PlainYearMonth / PlainMonthDay
    let y = if cname == "PlainMonthDay" {
      1972
    } else {
      match tm_to_int(rt, tm_arg(args, 0)) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    }
    let m = match
      tm_to_int(rt, tm_arg(args, if cname == "PlainMonthDay" { 0 } else { 1 })) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let d = if cname == "PlainYearMonth" {
      1
    } else {
      match
        tm_to_int(
          rt,
          tm_arg(args, if cname == "PlainMonthDay" { 1 } else { 2 }),
        ) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    }
    // 28.x PlainYearMonth is MONTH-granularity: -271821-04 itself is
    // a valid year-month even though its reference ISO day (1) is before
    // the -271821-04-19 date lower bound. Mirror tm_plain_from_bag's
    // range_d clamp for the ISO limit check only; the stored day stays 1
    // so add/subtract still throw when converting to a concrete date
    // (options-read-before-algorithmic-validation.js).
    let range_d = if cname == "PlainYearMonth" && y == -271821 && m == 4 {
      19
    } else {
      d
    }
    match tm_iso_range(rt, y, m, range_d) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    tm_set_date(rt, id, y, m, d)
    if cname == "PlainDateTime" {
      let t = match tm_time_fields(rt, args, 3) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      tm_set_time(rt, id, t)
      // 28.x ISODateTimeWithinLimits: the combined date+time of the
      // constructed record must be strictly inside ±lim_dt.
      // tm_iso_range above only checks the ISO date.
      let lim_dt = "8640000086400000000000"
      let ns0 = tm_point_ns(rt, id, "PlainDateTime")
      if tm_dec_cmp(ns0, lim_dt) >= 0 || tm_dec_cmp(ns0, "-" + lim_dt) <= 0 {
        return Err(
          FThrow(error_obj(rt, "RangeError", "ISO date-time out of range")),
        )
      }
    }
    let cal_idx = if cname == "PlainDateTime" {
      9
    } else if cname == "PlainDate" {
      3
    } else if cname == "PlainYearMonth" || cname == "PlainMonthDay" {
      2
    } else {
      -1
    }
    if cal_idx >= 0 {
      let cal = match tm_calendar(rt, tm_arg(args, cal_idx)) {
        Ok(s) => s
        Err(e) => return Err(e)
      }
      tm_set(rt, id, "calendarId", VStr(cal))
    }
    // 28.x: the 4th argument (referenceISOYear) is observed AFTER the
    // calendar is validated (calendar-invalid.js asserts its valueOf is
    // never touched on the RangeError path), and its ISO range is checked
    // against the resolved month/day (refisoyear-out-of-range.js).
    if cname == "PlainMonthDay" {
      let ry = tm_arg(args, 3)
      if (ry is VUndefined) == false {
        let yr = match tm_to_int(rt, ry) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        match tm_iso_range(rt, yr, m, d) {
          Ok(_) => ()
          Err(e) => return Err(e)
        }
        tm_set(rt, id, "year", VNum(yr.to_double()))
      }
    }
    // 28.x PlainYearMonth constructor: the 4th argument is
    // referenceISODay. ToNumber it (default 1) and reject non-finite /
    // out-of-1..31 values. The old shim never consumed this argument, so
    // ±Infinity passed silently and the toPrimitiveObserver order tests
    // never saw "get day.valueOf" / "call day.valueOf".
    if cname == "PlainYearMonth" {
      let rd = tm_arg(args, 3)
      if (rd is VUndefined) == false {
        let ref_d = match tm_to_int(rt, rd) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        // 28.x CreateTemporalYearMonth step 3: IsValidISODate(y, m,
        // referenceISODay). Only the month's day count applies here; the
        // ±100,000,000-day DATE limit is checked month-granularity above
        // (and -271821-04 with referenceISODay 18 stays valid).
        if ref_d < 1 || ref_d > tm_days_in_month(y, m) {
          return Err(
            FThrow(error_obj(rt, "RangeError", "referenceISODay out of range")),
          )
        }
        // 28.x: [[ISODate]] of a PlainYearMonth carries referenceISODay.
        // tm_set_date above wrote day=1; getISOFields().isoDay and every
        // copy path (from / with / toPlainDate) read this slot.
        tm_set(rt, id, "day", VNum(ref_d.to_double()))
      }
    }
    return Ok(VObj(id))
  }
  Ok(VUndefined)
}
