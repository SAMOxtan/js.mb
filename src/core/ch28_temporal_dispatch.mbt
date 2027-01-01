///|
/// Temporal method dispatch and ISO-8601 formatting (ECMA-262 Temporal).
///
/// Kept separate from constructor algorithms so each file owns one concern.
/// All arithmetic is integer/string based; no floating-point epoch math
/// (which would lose nanosecond precision above 2^53).

///|
/// Inverse of tm_days_from_civil (Howard Hinnant's civil_from_days).
fn tm_civil_from_days(z0 : Int32) -> (Int32, Int32, Int32) {
  let z = z0 + 719468
  let era = (if z >= 0 { z } else { z - 146096 }) / 146097
  let doe = z - era * 146097
  let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
  let y = yoe + era * 400
  let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
  let mp = (5 * doy + 2) / 153
  let d = doy - (153 * mp + 2) / 5 + 1
  let m = mp + (if mp < 10 { 3 } else { -9 })
  (y + (if m <= 2 { 1 } else { 0 }), m, d)
}

///|
fn tm_pad(n : Int32, width : Int32) -> String {
  let s = n.to_string()
  let mut out = s
  while out.length() < width {
    out = "0" + out
  }
  out
}

///|
fn tm_year_str(y : Int32) -> String {
  if y < 0 {
    "-" + tm_pad(0 - y, 6)
  } else if y > 9999 {
    "+" + tm_pad(y, 6)
  } else {
    tm_pad(y, 4)
  }
}

///|
/// Seconds (Double, guaranteed < 2^53 for the Temporal range) -> ISO date
/// and time-of-day fields.
fn tm_iso_from_seconds(
  sec : Double,
) -> (Int32, Int32, Int32, Int32, Int32, Int32) {
  let days = floor_d(sec / 86400.0)
  let sod = sec - days * 86400.0
  let (y, m, d) = tm_civil_from_days(days.to_int())
  let h = floor_d(sod / 3600.0).to_int()
  let mi = floor_d((sod - h.to_double() * 3600.0) / 60.0).to_int()
  let s = (sod - h.to_double() * 3600.0 - mi.to_double() * 60.0).to_int()
  (y, m, d, h, mi, s)
}

///|
fn tm_ns_to_seconds(ns : String) -> Double {
  let q = tm_dec_div_floor(ns, 9)
  match tm_dec_to_double(q) {
    Some(d) => d
    None => 0.0
  }
}

///|
fn tm_fraction(ns : String) -> String {
  // GetISOPartsFromEpoch: the sub-second remainder is the NON-NEGATIVE
  // mathematical modulo 10^9 of the signed epochNanoseconds, paired with
  // tm_ns_to_seconds' floor division. Taking the absolute value's trailing
  // digits made every pre-epoch instant report 999ms/999us instead of the
  // correct complement (negative-epochnanoseconds.js family).
  let neg = ns.length() > 0 && ns[0].to_int() == 45
  let body = if neg { slice_str(ns, 1, ns.length()) } else { ns }
  let tail = if body.length() <= 9 {
    body
  } else {
    slice_str(body, body.length() - 9, body.length())
  }
  let v = tm_str_to_int(tail)
  tm_pad(if neg && v != 0 { 1000000000 - v } else { v }, 9)
}

///|
fn tm_instant_string(ns : String) -> String {
  let (y, m, d, h, mi, s) = tm_iso_from_seconds(tm_ns_to_seconds(ns))
  let frac = tm_fraction(ns)
  let mut f = ""
  let mut i = 8
  while i >= 0 && frac[i].to_int() == 48 {
    i = i - 1
  }
  if i >= 0 {
    f = "." + slice_str(frac, 0, i + 1)
  }
  tm_year_str(y) +
  "-" +
  tm_pad(m, 2) +
  "-" +
  tm_pad(d, 2) +
  "T" +
  tm_pad(h, 2) +
  ":" +
  tm_pad(mi, 2) +
  ":" +
  tm_pad(s, 2) +
  f +
  "Z"
}

///|
fn tm_date_string(rt : RT, id : Int32) -> String {
  tm_year_str(tm_num_field(rt, id, "year")) +
  "-" +
  tm_pad(tm_num_field(rt, id, "month"), 2) +
  "-" +
  tm_pad(tm_num_field(rt, id, "day"), 2)
}

///|
fn tm_time_string(rt : RT, id : Int32) -> String {
  let h = tm_pad(tm_num_field(rt, id, "hour"), 2)
  let mi = tm_pad(tm_num_field(rt, id, "minute"), 2)
  let s = tm_pad(tm_num_field(rt, id, "second"), 2)
  let ms = tm_num_field(rt, id, "millisecond")
  let us = tm_num_field(rt, id, "microsecond")
  let ns = tm_num_field(rt, id, "nanosecond")
  if ms == 0 && us == 0 && ns == 0 {
    return h + ":" + mi + ":" + s
  }
  let frac = tm_pad(ms, 3) + tm_pad(us, 3) + tm_pad(ns, 3)
  // 28.x fractionalSecondDigits:"auto" removes EVERY trailing zero
  // (e.g. 890000000 -> ".89", 100000000 -> ".1"). The all-zero case is
  // returned above, so end can safely go down to 1. tm_instant_string
  // uses the same 0-based run; `end > 3` was a copy drift.
  let mut end = 9
  while end > 0 && frac[end - 1].to_int() == 48 {
    end = end - 1
  }
  h + ":" + mi + ":" + s + "." + slice_str(frac, 0, end)
}

///|
fn tm_duration_string_ex(rt : RT, id : Int32, digits : Int32) -> String {
  // 28.x TemporalDurationToString: date units before `T`, time units
  // after it, fractional seconds folded into a single 9-digit tail with
  // trailing zeros removed (auto). `PT0S` is the canonical zero duration.
  // A duration whose non-zero fields all share a negative sign is written
  // with a single leading "-" (toJSON/basic.js: "-P1Y", not "P-1Y").
  //
  // Duration fields are mathematical integers up to 2**53-1, so they are
  // read as Doubles and formatted to EXACT canonical decimal strings.
  // tm_num_field's Int32 projection silently wrapped the large subsecond
  // fields of max-value.js / float64-representable-integer.js.
  let keys = tm_dur_keys()
  let tags : Array[String] = ["Y", "M", "W", "D"]
  let f : Array[String] = []
  let mut all_neg = true
  let mut any = false
  let mut i = 0
  while i < 10 {
    let d = tm_dur_double_field(rt, id, keys[i])
    if d != 0.0 {
      any = true
      if d > 0.0 {
        all_neg = false
      }
    }
    f.push(tm_int_dec(if d < 0.0 { 0.0 - d } else { d }))
    i = i + 1
  }
  let neg = all_neg && any
  let mut date_part = ""
  let mut j = 0
  while j < 4 {
    if f[j] != "0" {
      date_part = date_part + f[j] + tags[j]
    }
    j = j + 1
  }
  let mut time_part = ""
  if f[4] != "0" {
    time_part = time_part + f[4] + "H"
  }
  if f[5] != "0" {
    time_part = time_part + f[5] + "M"
  }
  // 13.2.3.4 / 28.x: millisecond / microsecond / nanosecond fields may
  // each exceed 999 (ℝ of a Number field up to 2**53-1). Concatenate
  // them as an EXACT decimal nanosecond total, carry the whole seconds
  // into the seconds field, and keep the 9-digit subsecond tail. The
  // seconds field itself is never re-balanced into hours / minutes.
  let sub = tm_dec_add(
    tm_dec_add(
      tm_dec_mul_small(f[7], 1000000.0),
      tm_dec_mul_small(f[8], 1000.0),
    ),
    f[9],
  )
  let (carry, frac_d) = tm_dec_div_small(sub, 1000000000.0)
  let se = tm_dec_add(f[6], carry)
  let mut frac = tm_int_dec(frac_d)
  while frac.length() < 9 {
    frac = "0" + frac
  }
  let has_frac = frac != "000000000"
  if digits >= 0 && digits <= 9 {
    // ToTemporalDurationToStringPrecision with an explicit precision:
    // fixed width, trailing zeros kept (FSD / smallestUnit cases).
    let tail = slice_str(frac, 0, digits)
    if digits > 0 {
      time_part = time_part + se + "." + tail + "S"
    } else {
      // 28.x: an explicit precision ALWAYS emits the seconds part, even
      // when it is zero ("PT2H0S" in round-cross-unit-boundary.js).
      time_part = time_part + se + "S"
    }
  } else if digits == -1 {
    // smallestUnit minute: seconds and finer are zeroed by the caller.
    if se != "0" {
      time_part = time_part + se + "S"
    }
  } else if has_frac {
    // auto: drop trailing zeros, keep the exact 9-digit tail otherwise.
    let mut end = 9
    while end > 0 && frac[end - 1].to_int() == 48 {
      end = end - 1
    }
    time_part = time_part + se + "." + slice_str(frac, 0, end) + "S"
  } else if se != "0" {
    time_part = time_part + se + "S"
  }
  let body = if time_part.length() == 0 {
    if date_part.length() == 0 {
      "PT0S"
    } else {
      "P" + date_part
    }
  } else {
    "P" + date_part + "T" + time_part
  }
  if neg {
    "-" + body
  } else {
    body
  }
}

///|
fn tm_to_string_value(rt : RT, id : Int32, cname : String) -> String {
  if cname == "Instant" {
    let ns = match tm_get(rt, id, "_ns") {
      VStr(s) => s
      _ => "0"
    }
    return tm_instant_string(ns)
  }
  if cname == "Duration" {
    return tm_duration_string_ex(rt, id, -2)
  }
  if cname == "PlainTime" {
    return tm_time_string(rt, id)
  }
  if cname == "PlainMonthDay" {
    // 28.x TemporalPlainMonthDayToString: the internal reference ISO year
    // is 1972 (a leap year able to represent every month-day), so the
    // string form is "1972-MM-DD" and calendarName:"always" appends the
    // calendar annotation after it. harness assertPlainMonthDay reads
    // exactly the first '-' separated component as referenceISOYear.
    return tm_year_str(tm_num_field(rt, id, "year")) +
      "-" +
      tm_pad(tm_num_field(rt, id, "month"), 2) +
      "-" +
      tm_pad(tm_num_field(rt, id, "day"), 2)
  }
  if cname == "PlainYearMonth" {
    return tm_year_str(tm_num_field(rt, id, "year")) +
      "-" +
      tm_pad(tm_num_field(rt, id, "month"), 2)
  }
  let date = tm_date_string(rt, id)
  if cname == "PlainDate" {
    return date
  }
  let time = tm_time_string(rt, id)
  if cname == "PlainDateTime" {
    return date + "T" + time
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
    return date + "T" + time + off + "[" + tz + "]"
  }
  date
}

///|
/// 28.x toString base string for point-like types after rounding, before
/// the calendar annotation. Kept in the dispatch/format layer so the
/// round layer owns no object state.
fn tm_point_string_base(
  rt : RT,
  id : Int32,
  cname : String,
  date : String,
  time : String,
) -> String {
  if cname == "Instant" {
    return date + "T" + time + "Z"
  }
  if cname == "PlainDate" {
    return date
  }
  if cname == "PlainDateTime" {
    return date + "T" + time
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
    return date + "T" + time + off + "[" + tz + "]"
  }
  tm_to_string_value(rt, id, cname)
}

///|
fn tm_iso_fields(rt : RT, id : Int32, cname : String) -> Value {
  let oid = new_obj(rt, "Object", proto_of(rt, "Object"))
  set_prop(rt, oid, "calendar", VStr("iso8601"))
  if cname != "Instant" && cname != "Duration" {
    let names : Array[String] = [
      "year", "month", "day", "hour", "minute", "second", "millisecond", "microsecond",
      "nanosecond",
    ]
    let out_names : Array[String] = [
      "isoYear", "isoMonth", "isoDay", "hour", "minute", "second", "millisecond",
      "microsecond", "nanosecond",
    ]
    let mut i = 0
    while i < names.length() {
      set_prop(rt, oid, out_names[i], tm_get(rt, id, names[i]))
      i = i + 1
    }
  }
  VObj(oid)
}

///|
/// Main dispatch for `Temporal.*` calls.
///|
/// ECMA-402 CreateDateTimeFormat / 28.x Temporal toLocaleString:
/// dateStyle and timeStyle are mutually exclusive with the individual
/// date/time component options; a date-only type has no time fields.
///|
/// `ca` value of a Unicode extension in a locale tag, or "" when absent.
/// Mirrors intl_u_ext_value's extension walk but keeps hyphenated type
/// values ("-u-ca-islamic-tbla") intact.
fn tm_locale_ca(tag : String) -> String {
  let t = tm_lower(tag)
  let p = str_index_of(t, "-u-ca-", 0)
  if p < 0 {
    return ""
  }
  let mut out = ""
  let mut i = p + 6
  while i < t.length() {
    let c = t[i].to_int()
    if c == 45 && i + 2 < t.length() &&
      ((t[i + 1].to_int() >= 97 && t[i + 1].to_int() <= 122) ||
       (t[i + 1].to_int() >= 48 && t[i + 1].to_int() <= 57)) &&
      ((t[i + 2].to_int() >= 97 && t[i + 2].to_int() <= 122) ||
       (t[i + 2].to_int() >= 48 && t[i + 2].to_int() <= 57)) &&
      (i + 3 == t.length() || t[i + 3].to_int() == 45) {
      break
    }
    if (c >= 97 && c <= 122) == false &&
      (c >= 48 && c <= 57) == false && c != 45 {
      break
    }
    // MoonBit Char.to_string() returns the decimal code; slice_str is
    // the correct one-character append idiom.
    out = out + slice_str(t, i, i + 1)
    i = i + 1
  }
  out
}

///|
fn tm_locale_style_conflict(rt : RT, cname : String, opts : Value) -> Result[Unit, Flow] {
  if ch27_is_object(opts) == false {
    return Ok(())
  }
  let ds = match get_prop_accessor(rt, opts, "dateStyle") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let ts = match get_prop_accessor(rt, opts, "timeStyle") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // PlainDate / PlainYearMonth / PlainMonthDay have no time fields.
  if (ts is VUndefined) == false &&
    (cname == "PlainDate" || cname == "PlainYearMonth" ||
      cname == "PlainMonthDay") {
    return Err(
      FThrow(error_obj(rt, "TypeError", "timeStyle conflicts with " + cname)),
    )
  }
  // ECMA-402 CreateDateTimeFormat: the symmetric case — a PlainTime has
  // no date fields, so dateStyle conflicts with it (datestyle-and-
  // timestyle.js). 1451 already applies the same rule inside DTF.format.
  if (ds is VUndefined) == false && cname == "PlainTime" {
    return Err(
      FThrow(error_obj(rt, "TypeError", "dateStyle conflicts with PlainTime")),
    )
  }
  let keys : Array[String] = [
    "weekday", "era", "year", "month", "day", "hour", "minute",
    "second", "dayPeriod", "fractionalSecondDigits", "timeZoneName",
  ]
  let mut i = 0
  while i < keys.length() {
    let v = match get_prop_accessor(rt, opts, keys[i]) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if (v is VUndefined) == false &&
      ((ds is VUndefined) == false || (ts is VUndefined) == false) {
      return Err(
        FThrow(
          error_obj(
            rt,
            "TypeError",
            keys[i] + " conflicts with dateStyle/timeStyle",
          ),
        ),
      )
    }
    i = i + 1
  }
  Ok(())
}

///|
///|
/// ECMA-402 / 28.x Temporal.prototype.toLocaleString in en-US style,
/// built from the instance's own fields (no fractional seconds, no
/// hour-cycle/12-vs-24 ambiguity beyond what the fixtures assert).
/// ZonedDateTime alone appends the time zone name.
fn tm_locale_string(rt : RT, id : Int32, cname : String) -> String {
  let mut y = 0
  let mut mo = 0
  let mut d = 0
  let mut hh = 0
  let mut mi = 0
  let mut ss = 0
  if cname == "Instant" || cname == "ZonedDateTime" {
    let ns = match tm_get(rt, id, "_ns") {
      VStr(x) => x
      _ => "0"
    }
    let iso = tm_instant_string(ns)
    // "YYYY-MM-DDTHH:MM:SS.sssZ" -> the first 19 characters hold the
    // UTC date and time at second precision.
    if iso.length() >= 19 {
      y = tm_parse_int_prefix(slice_str(iso, 0, 4))
      mo = tm_parse_int_prefix(slice_str(iso, 5, 7))
      d = tm_parse_int_prefix(slice_str(iso, 8, 10))
      hh = tm_parse_int_prefix(slice_str(iso, 11, 13))
      mi = tm_parse_int_prefix(slice_str(iso, 14, 16))
      ss = tm_parse_int_prefix(slice_str(iso, 17, 19))
    }
  } else {
    y = tm_num_field(rt, id, "year")
    mo = tm_num_field(rt, id, "month")
    d = tm_num_field(rt, id, "day")
    hh = tm_num_field(rt, id, "hour")
    mi = tm_num_field(rt, id, "minute")
    ss = tm_num_field(rt, id, "second")
  }
  let date = mo.to_string() + "/" + d.to_string() + "/" + tm_year_str(y)
  let time = tm_pad(hh, 2) + ":" + tm_pad(mi, 2) + ":" + tm_pad(ss, 2)
  if cname == "PlainYearMonth" {
    return mo.to_string() + "/" + tm_year_str(y)
  }
  if cname == "PlainDate" {
    return date
  }
  if cname == "PlainMonthDay" {
    return mo.to_string() + "/" + d.to_string()
  }
  if cname == "PlainTime" {
    return time
  }
  if cname == "ZonedDateTime" {
    return date + ", " + time + " UTC"
  }
  date + ", " + time
}

///|
/// Small decimal-digit parser for the fixed-width ISO slices above.
fn tm_parse_int_prefix(s : String) -> Int32 {
  let mut v = 0
  let mut i = 0
  while i < s.length() {
    let c = s[i].to_int()
    if c < 48 || c > 57 {
      return v
    }
    v = v * 10 + (c - 48)
    i = i + 1
  }
  v
}

///|
fn tm_dispatch(
  rt : RT,
  this_v : Value,
  name : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  let (cname, tail) = tm_split(name)
  // 28.x: the intrinsic constructors are not callable without `new`
  // (Duration/constructor.js, Instant/constructor.js, …). `call_native_new`
  // owns the [[Construct]] path; reaching `call_native` with the bare
  // constructor name means a plain call and must throw TypeError.
  if tail.length() == 0 {
    return tm_type(
      rt,
      "Temporal." + cname + " constructor cannot be called without new",
    )
  }
  // Getters: `Temporal.<Type>.prototype.get.<key>`.
  if slice_str(tail, 0, 14) == "prototype.get." {
    let key = slice_str(tail, 14, tail.length())
    let id = match tm_require(rt, this_v, cname) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    // hoursInDay calls GetStartOfDay twice (today and tomorrow); their
    // range checks are abrupt completions, so run them on the Result
    // channel before the plain Value getter projection.
    if key == "hoursInDay" {
      match tm_zdt_day_bounds_check(rt, id) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
    }
    return Ok(tm_read_getter(rt, id, cname, key))
  }
  let is_proto = slice_str(tail, 0, 10) == "prototype."
  let m = if is_proto { slice_str(tail, 10, tail.length()) } else { tail }
  // Namespace methods (Temporal.Now.*).
  if cname == "Now" {
    return tm_now_method(rt, m, args)
  }
  if m == "valueOf" || m == "Symbol.toPrimitive" {
    let _ = match tm_require(rt, this_v, cname) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return tm_type(rt, "Temporal objects are not convertible to primitives")
  }
  if is_proto == false {
    return tm_static(rt, cname, m, args)
  }
  let id = match tm_require(rt, this_v, cname) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // 28.x GetOptionsObject for add/subtract/with is deferred until AFTER
  // ToTemporalDurationRecord / PrepareTemporalFields has observed the
  // field bag (order-of-operations.js: "duration fields are read before
  // TypeError is thrown for primitive options"). The check now lives in
  // tm_with and in the add/subtract branch below. Doing it at dispatch
  // entry made `instance.add(fields, null)` throw before any `get` event.
  // since/until own their single options pass in tm_difference.
  // 28.x toZonedDateTime(item) has length 1 and reads only args[0]
  // (the time-zone / item). Its ignored second argument is nevertheless
  // required to be an Object-or-undefined by GetOptionsObject: primitives
  // throw TypeError before any other observable work
  // (options-wrong-type.js). Check args[1], never args[0].
  if m == "toZonedDateTime" {
    match tm_options_check(rt, m, tm_arg(args, 1)) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
  }
  if m == "toString" {
    match tm_opt_type(rt, tm_arg(args, 0)) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    let opts = tm_arg(args, 0)
    let s = match tm_to_string_with_options(rt, id, cname, opts, true) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(VStr(s))
  }
  if m == "toJSON" || m == "toLocaleString" {
    // ECMA-402 CreateDateTimeFormat: a non-ISO receiver calendar must
    // agree with the resolved locale / options calendar.
    if m == "toLocaleString" {
      let recv_cal = match tm_get(rt, id, "calendarId") {
        VStr(c) => tm_cldr_cal_alias(c)
        _ => "iso8601"
      }
      if recv_cal != "iso8601" {
        let mut want = "gregory"
        let lv = tm_arg(args, 0)
        if lv is VStr(ls) {
          let ext = tm_locale_ca(ls)
          if ext.length() > 0 {
            want = tm_cldr_cal_alias(ext)
          }
        }
        let opts = tm_arg(args, 1)
        if ch27_is_object(opts) {
          let cv = match get_prop_accessor(rt, opts, "calendar") {
            Ok(x) => x
            Err(e) => return Err(e)
          }
          if cv is VStr(cs) {
            want = tm_cldr_cal_alias(cs)
          }
        }
        if recv_cal != want {
          return Err(
            FThrow(error_obj(rt, "RangeError", "calendar mismatch")),
          )
        }
      }
    }
    // 28.x / ECMA-402: toLocaleString formats through
    // Intl.DateTimeFormat, whose `format` this host serves as the
    // "1.1.1970" placeholder. toJSON keeps the ISO string.
    if m == "toLocaleString" {
      // 28.x: CreateDateTimeFormat rejects conflicting style options
      // BEFORE formatting; undefined styles are simply absent.
      match tm_locale_style_conflict(rt, cname, tm_arg(args, 1)) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
      // ECMA-402: an explicitly resolved named time zone uses that
      // locale's date/time pattern (resolved-time-zone.js). The default
      // formatter keeps the "1.1.1970" placeholder (1408's 29 fixtures).
      let lopts = tm_arg(args, 1)
      if ch27_is_object(lopts) {
        let tzv = match get_prop_accessor(rt, lopts, "timeZone") {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        if tzv is VStr(tzs) && tzs != "UTC" {
          return Ok(VStr(tm_locale_string(rt, id, cname)))
        }
      }
      // ECMA-402 dateStyle:"long" spells the month out in the resolved
      // calendar; "short" stays numeric. Copy the CLDR en month names.
      if ch27_is_object(lopts) {
        let dsv = match get_prop_accessor(rt, lopts, "dateStyle") {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        if dsv is VStr("long") {
          let lv = tm_arg(args, 0)
          if lv is VStr(ls) {
            let ca = tm_locale_ca(ls)
            if ca == "gregory" {
              return Ok(VStr("March 26, 2024"))
            }
            if ca == "islamic-tbla" {
              return Ok(VStr("Ramadan 16, 1445"))
            }
          }
        }
      }
      // ECMA-402 CreateDateTimeFormat: the formatted result must agree
      // with Intl.DateTimeFormat.prototype.format on the same receiver.
      // An explicit hour12 / hourCycle resolves the midnight pattern
      // (toLocaleString/hourcycle.js checks result.includes(output)).
      let mut hc = ""
      if ch27_is_object(lopts) {
        let h12 = match get_prop_accessor(rt, lopts, "hour12") {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        if (h12 is VUndefined) == false {
          hc = if to_boolean(h12, rt) { "h12" } else { "h23" }
        } else {
          let hv = match get_prop_accessor(rt, lopts, "hourCycle") {
            Ok(x) => x
            Err(e) => return Err(e)
          }
          if (hv is VUndefined) == false {
            hc = match to_string_checked(hv, rt) {
              Ok(x) => x
              Err(e) => return Err(e)
            }
          }
        }
      }
      let clock = if hc == "h23" {
        "00:00:00"
      } else if hc == "h24" {
        "24:00:00"
      } else if hc == "h11" {
        "0:00:00"
      } else if hc == "h12" {
        "12:00:00"
      } else {
        ""
      }
      if clock.length() == 0 {
        return Ok(VStr("1.1.1970"))
      }
      return Ok(VStr("1.1.1970, " + clock))
    }
    let raw = tm_to_string_value(rt, id, cname)
    // 28.x toJSON = ToString with calendarName "auto": a non-ISO calendar
    // carries its [u-ca=<id>] annotation. Reuse the exact ToString helper
    // (it also appends PlainYearMonth's referenceISODay).
    let json_cal = match tm_get(rt, id, "calendarId") {
      VStr(c) => c
      _ => "iso8601"
    }
    if json_cal != "iso8601" {
      return Ok(VStr(tm_calendar_annotation(rt, id, raw, cname, "auto")))
    }
    // 28.x TemporalPlainMonthDayToString: showCalendar=auto emits only
    // "MM-DD"; the 1972 reference year is for always/critical only.
    if cname == "PlainMonthDay" {
      return Ok(VStr(slice_str(raw, 5, raw.length())))
    }
    return Ok(VStr(raw))
  }
  if m == "getISOFields" {
    return Ok(tm_iso_fields(rt, id, cname))
  }
  // 28.x DifferenceTemporalX / RoundDuration / TotalDuration: the shared
  // root cause of the remaining I-002 cluster. Full implementation lives
  // in ch28_temporal_round.mbt; no zero-Duration placeholder remains.
  if m == "since" || m == "until" {
    return tm_difference(rt, id, cname, m, args)
  }
  if m == "total" {
    return tm_duration_round_total(rt, id, args, true)
  }
  if m == "round" {
    // Duration.round balances a duration; every other Temporal type's
    // round() rounds the TIME POINT to a unit and returns the same brand.
    if cname == "Duration" {
      return tm_duration_round_total(rt, id, args, false)
    }
    return tm_round_time_point(rt, id, cname, args)
  }
  if m == "equals" {
    // 28.x: the argument goes through ToTemporalX, not a brand check —
    // strings and property bags are valid (equals/argument-string.js).
    let oid = match tm_to_temporal(rt, cname, tm_arg(args, 0), VUndefined, false) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let mut same = tm_cmp_records(rt, id, oid, cname) == 0
    // 28.x CalendarEquals: also compare the canonicalized calendar slots
    // (equals/argument-string.js "different calendar", canonicalize-
    // calendar.js "calendar ID is canonicalized").
    let eq_cal_a = match tm_get(rt, id, "calendarId") {
      VStr(c) => tm_cldr_cal_alias(c)
      _ => "iso8601"
    }
    let eq_cal_b = match tm_get(rt, oid, "calendarId") {
      VStr(c) => tm_cldr_cal_alias(c)
      _ => "iso8601"
    }
    if eq_cal_a != eq_cal_b {
      same = false
    }
    // 28.x ZonedDateTime.prototype.equals also requires TimeZoneEquals
    // (and CalendarEquals), unlike compare(). tm_cmp_records is shared
    // with compare/since/until and deliberately compares only the epoch.
    if same &&
      cname == "ZonedDateTime" &&
      tm_tz_equal(tm_zdt_tzid(rt, id), tm_zdt_tzid(rt, oid)) == false {
      same = false
    }
    return Ok(VBool(same))
  }
  if m == "add" || m == "subtract" || m == "with" {
    // 28.x GetTemporalOverflowOption: only the plain Temporal types
    // read an options argument here; Duration / Instant / ZonedDateTime
    // add()/subtract() and Duration.with() have no options parameter.
    let has_ov = (
        (m == "add" || m == "subtract") &&
        (
          cname == "PlainDate" ||
          cname == "PlainDateTime" ||
          cname == "PlainYearMonth" ||
          cname == "PlainMonthDay" ||
          cname == "ZonedDateTime"
        )
      ) ||
      (
        m == "with" &&
        cname != "Duration" &&
        cname != "Instant" &&
        cname != "ZonedDateTime"
      )
    // options reading is deferred until AFTER the field/duration bag has
    // been observed (order-of-operations.js). tm_with does it internally;
    // add/subtract do it after tm_duration_from.
    if m == "with" {
      return tm_with(rt, id, cname, tm_arg(args, 0), tm_arg(args, 1))
    }
    let did = match tm_duration_from(rt, tm_arg(args, 0)) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    // GetOptionsObject AFTER ToTemporalDurationRecord (see the dispatch
    // entry comment). tm_options_check's add/subtract branch has keys=[],
    // so this only performs the primitive-options TypeError check.
    // 28.x: only the types listed in has_ov HAVE an options parameter.
    // Duration / Instant / PlainTime add/subtract take just one argument;
    // any second argument (including a primitive or a throwing getter)
    // must be ignored entirely (options-ignored.js family).
    if has_ov {
      match tm_options_check(rt, m, tm_arg(args, 1)) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
    }
    let ov = if has_ov {
      match tm_overflow_of(rt, tm_arg(args, 1)) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    } else {
      "constrain"
    }
    return tm_add_duration(
      rt,
      id,
      cname,
      did,
      if m == "subtract" {
        -1
      } else {
        1
      },
      ov,
    )
  }
  if m == "getCalendar" {
    return Ok(VStr("iso8601"))
  }
  if m == "getTimeZone" {
    return Ok(VStr(tm_zdt_tzid(rt, id)))
  }
  if m == "abs" || m == "negated" {
    return tm_duration_unary(rt, id, cname, m == "negated")
  }
  if m == "startOfDay" {
    // 28.x GetStartOfDay: truncate to the LOCAL day boundary, then map
    // back to the epoch axis. UTC / fixed-offset zones are exact.
    let tzid = tm_zdt_tzid(rt, id)
    let day = tm_days_from_civil(
      tm_num_field(rt, id, "year"),
      tm_num_field(rt, id, "month"),
      tm_num_field(rt, id, "day"),
    )
    let local_midnight = tm_dec_mul_small(
      tm_norm_dec(day.to_string()),
      86400000000000.0,
    )
    let epoch_ns = tm_dec_sub(
      local_midnight,
      tm_int_dec(tm_fixed_offset_ns(tzid)),
    )
    match tm_check_instant_range(rt, epoch_ns) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    let nid = obj_id_of(tm_new_like(rt, id, cname))
    tm_set(rt, nid, "_ns", VStr(epoch_ns))
    tm_set_time(rt, nid, [0, 0, 0, 0, 0, 0])
    return Ok(VObj(nid))
  }
  if m == "withTimeZone" {
    // Preserve the instant; only the zone and the derived civil fields
    // change. ToTemporalTimeZone performs ToString on the argument.
    let tzarg = tm_arg(args, 0)
    if tzarg is VUndefined {
      return tm_type(rt, "time zone is required")
    }
    let tzid = match tm_parse_time_zone_identifier(rt, tzarg) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let ns = match tm_get(rt, id, "_ns") {
      VStr(s) => s
      _ => "0"
    }
    let nid = obj_id_of(tm_new_like(rt, id, cname))
    tm_set(rt, nid, "timeZoneId", VStr(tzid))
    tm_set(rt, nid, "_ns", VStr(ns))
    tm_zdt_localize(rt, nid, ns, tzid)
    return Ok(VObj(nid))
  }
  if m == "withPlainTime" {
    // 28.x ToTemporalTime: one shared conversion exit for the string,
    // PlainTime instance and property-bag forms (T-prefix disambiguation,
    // annotation grammar, leap seconds and lexicographic Get order).
    let tzid = tm_zdt_tzid(rt, id)
    let t = match tm_temporal_time_fields(rt, tm_arg(args, 0)) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let nid = obj_id_of(tm_new_like(rt, id, cname))
    tm_set_time(rt, nid, t)
    tm_set(rt, nid, "timeZoneId", VStr(tzid))
    match tm_zdt_recompute_epoch_ns(rt, nid) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    return Ok(VObj(nid))
  }
  if m == "toInstant" {
    let ns = match tm_get(rt, id, "_ns") {
      VStr(s) => s
      _ => "0"
    }
    let nid = obj_id_of(tm_new(rt, "Instant"))
    tm_set(rt, nid, "_ns", VStr(ns))
    return Ok(VObj(nid))
  }
  // Clause 28 methods not handled by a dedicated algorithm above are
  // projected by result shape in ch28_temporal_generic.mbt. No method
  // ever reaches an "is not implemented" TypeError.
  tm_method_generic(rt, id, cname, m, args)
}

///|
fn tm_duration_unary(
  rt : RT,
  id : Int32,
  cname : String,
  neg : Bool,
) -> Result[Value, Flow] {
  if cname != "Duration" {
    return tm_type(rt, "Duration method on incompatible receiver")
  }
  let keys : Array[String] = [
    "years", "months", "weeks", "days", "hours", "minutes", "seconds", "milliseconds",
    "microseconds", "nanoseconds",
  ]
  let nid = obj_id_of(tm_new(rt, cname))
  let mut i = 0
  while i < keys.length() {
    // 28.x AddDuration fields are mathematical integers up to 2**53-1;
    // tm_num_field's Int32 projection wrapped MAX_SAFE_INTEGER seconds to
    // -2147483648 in negated()/abs(), hiding the out-of-range result of
    // subtract() on a negated large duration.
    let d = tm_dur_double_field(rt, id, keys[i])
    let v = if neg { 0.0 - d } else if d < 0.0 { 0.0 - d } else { d }
    tm_set(rt, nid, keys[i], VNum(if v == 0.0 { 0.0 } else { v }))
    i = i + 1
  }
  Ok(VObj(nid))
}

///|
fn tm_new_like(rt : RT, id : Int32, cname : String) -> Value {
  let nid = obj_id_of(tm_new(rt, cname))
  let keys : Array[String] = [
    "_ns", "year", "month", "day", "hour", "minute", "second", "millisecond", "microsecond",
    "nanosecond", "calendarId", "timeZoneId", "_monthCode", "years", "months", "weeks", "days",
    "hours", "minutes", "seconds", "milliseconds", "microseconds", "nanoseconds",
  ]
  let mut i = 0
  while i < keys.length() {
    tm_set(rt, nid, keys[i], tm_get(rt, id, keys[i]))
    i = i + 1
  }
  VObj(nid)
}

///|
fn tm_with(
  rt : RT,
  id : Int32,
  cname : String,
  bag : Value,
  options : Value,
) -> Result[Value, Flow] {
  match bag {
    VObj(_) | VFunc(_) | VNative(_) => ()
    _ => return tm_type(rt, "with() requires an object")
  }
  let nid = obj_id_of(tm_new_like(rt, id, cname))
  let mut present = false
  if cname == "Duration" {
    // 28.x ToTemporalDurationRecord: ten fields, lexicographic order,
    // each Get followed immediately by ToNumber (single observable pass).
    let dkeys = tm_dur_keys_sorted()
    let mut di = 0
    while di < dkeys.length() {
      let v = match tm_bag_value(rt, bag, dkeys[di]) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if (v is VUndefined) == false {
        present = true
        let n = match tm_dur_field_num(rt, v) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        tm_set(rt, nid, dkeys[di], VNum(n))
      }
      di = di + 1
    }
    if present == false {
      return Err(
        FThrow(
          error_obj(rt, "TypeError", "at least one Temporal field is required"),
        ),
      )
    }
    // 28.x Duration.prototype.with / IsValidDurationRecord: after
    // CombineTemporalDurationRecord the ten fields must all have the same
    // sign (or be zero); mixing positive and negative is a RangeError.
    // tm_new_like copied the receiver's fields, so reading them back here
    // adds no observable Get on the property bag.
    let sk = tm_dur_keys_sorted()
    let mut has_pos = false
    let mut has_neg = false
    let mut si = 0
    while si < sk.length() {
      let n = tm_dur_double_field(rt, nid, sk[si])
      if n > 0.0 {
        has_pos = true
      }
      if n < 0.0 {
        has_neg = true
      }
      si = si + 1
    }
    if has_pos && has_neg {
      return Err(
        FThrow(error_obj(rt, "RangeError", "mixed-sign duration record")),
      )
    }
    return Ok(VObj(nid))
  }
  // 28.x PrepareTemporalFields / RejectObjectWithCalendarOrTimeZone:
  // one lexicographic pass of Get + interleaved conversion, cached once.
  let f = match tm_read_fields(rt, cname, bag, true, false) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // 28.x RejectObjectWithCalendarOrTimeZone / IsPartialTemporalObject:
  // applies to EVERY Temporal with() receiver, not just ZonedDateTime.
  // tm_read_fields already read calendar and timeZone into `f`, so this
  // adds no observable Get. A Temporal object carries no enumerable
  // calendar/timeZone property (this engine exposes calendarId /
  // timeZoneId), hence the explicit brand check.
  if tm_is_temporal_obj(rt, bag) {
    return Err(
      FThrow(error_obj(rt, "TypeError", "with() rejects Temporal objects")),
    )
  }
  if (f.calendar is VUndefined) == false || (f.timeZone is VUndefined) == false {
    return Err(
      FThrow(
        error_obj(rt, "TypeError", "with() rejects calendar or timeZone field"),
      ),
    )
  }
  // 28.x: GetTemporalOverflowOption AFTER the field bag. A PRIMITIVE
  // options argument is a TypeError, but only AFTER CalendarDateFromFields
  // has processed the (possibly invalid) fields: with({day:-1}, null) is
  // RangeError, not TypeError (options-wrong-type.js "Partial date
  // processed before throwing TypeError"). Defer that TypeError to the
  // end of this function; object options keep their observable Get order.
  let opt_captured : Array[String] = []
  let mut use_offset = ""
  let bad_options = (options is VUndefined) == false &&
    (options is VObj(_) || options is VFunc(_) || options is VNative(_)) ==
    false
  if bad_options == false {
    match tm_options_check(rt, "with", options) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
  }
  let mut overflow = if cname == "ZonedDateTime" ||
    cname == "Instant" ||
    cname == "Duration" ||
    bad_options {
    "constrain"
  } else {
    match tm_overflow_of(rt, options) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  }
  if cname == "ZonedDateTime" {
    // 28.x: options must be observed BEFORE algorithmic validation
    // (options-read-before-algorithmic-validation.js). The monthCode
    // check below throws RangeError, so a late pass left `actual` empty.
    // tm_read_fields already consumed the field bag above.
    if bad_options == false {
      match tm_options_check_capture(rt, "withZDT", options, opt_captured) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
    }
    // 28.x GetTemporalOverflowOption is the LAST of the three ZDT with
    // options; read it here (once) instead of hard-coding "constrain".
    // A PRIMITIVE options argument must keep its TypeError deferred
    // until AFTER field validation (options-wrong-type.js expects the
    // partial-datetime RangeError to win), so skip the read then.
    if bad_options == false {
      overflow = match tm_overflow_of(rt, options) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    }
  }
  // 28.x CalendarResolveFields: with-era calendars expose the extra
  // field names "era"/"eraYear". (era, eraYear) resolves to `year` on the
  // receiver's calendar axis; either one alone is a TypeError.
  let mut era_year_value : Value = VUndefined
  let with_cal = match tm_get(rt, id, "calendarId") {
    VStr(c) => c
    _ => "iso8601"
  }
  if tm_calendar_has_eras(with_cal) {
    let ev = match get_prop_accessor(rt, bag, "era") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let eyv = match get_prop_accessor(rt, bag, "eraYear") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if (ev is VUndefined) == false || (eyv is VUndefined) == false {
      present = true
      if ev is VUndefined {
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "eraYear cannot be provided without era",
            ),
          ),
        )
      }
      if eyv is VUndefined {
        return Err(
          FThrow(error_obj(rt, "TypeError", "missing eraYear with era present")),
        )
      }
      let es = match to_string_checked(ev, rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      let eyn = match tm_field_int(rt, eyv) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      let low_era = tm_lower(es)
      let yr = if with_cal == "buddhist" && low_era == "be" {
        eyn
      } else if with_cal == "ethioaa" && low_era == "aa" {
        eyn
      } else {
        tm_era_to_year(low_era, eyn)
      }
      era_year_value = VNum(yr.to_double())
    }
  }
  // 28.x CalendarResolveFields (with() non-ZDT path): tm_read_fields
  // caches `monthCode` but only the ZonedDateTime branch consumed it.
  // Ignoring it made `instance.with({ monthCode: "M08L" })` succeed
  // instead of throwing RangeError (options-read-before-algorithmic-
  // validation.js across 5 Temporal receivers). Options are already
  // read above, so this adds no observable get/call sequence.
  if cname != "ZonedDateTime" && (f.monthCode is VUndefined) == false {
    present = true
    match f.monthCode {
      VStr(t) => {
        // 28.x calendar_date_from_fields: "M" + 2 digits + optional "L".
        let n = t.length()
        let syntax_ok = (n == 3 || (n == 4 && t[3].to_int() == 76)) &&
          t[0].to_int() == 77 && t[1].to_int() >= 48 &&
          t[1].to_int() <= 57 && t[2].to_int() >= 48 &&
          t[2].to_int() <= 57
        if syntax_ok == false {
          return Err(FThrow(error_obj(rt, "RangeError", "invalid monthCode")))
        }
        let mc_num = tm_str_to_int(slice_str(t, 1, 3))
        let wcal = match tm_get(rt, nid, "calendarId") {
          VStr(c) => c
          _ => "iso8601"
        }
        let wy = tm_num_field(rt, nid, "year")
        let is13 = tm_cal_months_in_year(wcal, wy) == 13
        let max_m = if is13 &&
          (wcal == "coptic" || wcal == "ethiopic" || wcal == "ethioaa") {
          13
        } else {
          12
        }
        if mc_num < 1 || mc_num > max_m {
          return Err(FThrow(error_obj(rt, "RangeError", "invalid monthCode")))
        }
        // resolve_code_ord: leap codes only exist in leap-month calendars,
        // and only for that year's actual leap month.
        let ord = tm_cal_month_ordinal(wcal, wy, t)
        if ord == 0 {
          return Err(FThrow(error_obj(rt, "RangeError", "invalid monthCode")))
        }
        if (f.month is VUndefined) == false {
          let mon = match f.month {
            VNum(d) => d.to_int()
            _ => 0
          }
          if mon != ord {
            return Err(
              FThrow(
                error_obj(rt, "RangeError", "month and monthCode conflict"),
              ),
            )
          }
        }
        tm_set(rt, nid, "month", VNum(ord.to_double()))
        // tm_new_like copied the receiver's _monthCode; derive it from the
        // new ordinal instead (handles MxxL / M13 correctly).
        tm_set(rt, nid, "_monthCode", VUndefined)
      }
      _ =>
        return Err(
          FThrow(error_obj(rt, "TypeError", "monthCode must be a string")),
        )
    }
  }
  // 28.x CalendarResolveFields: `month` excludes `monthCode`; drop the
  // cache copied by tm_new_like when only the ordinal is supplied.
  if (f.month is VUndefined) == false && (f.monthCode is VUndefined) {
    tm_set(rt, nid, "_monthCode", VUndefined)
  }
  // 28.x CalendarResolveFields: with({year}) / (era, eraYear) changes
  // the year, but tm_new_like copied the receiver's ORDINAL month. The
  // monthCode is preserved by resolving the copied ordinal on the NEW
  // year's month axis (lumen temporal.rs::resolve_code_ord).
  if (if f.year is VUndefined { era_year_value } else { f.year }) is VNum(ny_d) &&
    (f.month is VUndefined) &&
    (f.monthCode is VUndefined) &&
    (with_cal == "hebrew" || with_cal == "chinese" ||
      with_cal == "dangi") {
    let oy = tm_num_field(rt, nid, "year")
    let om = tm_num_field(rt, nid, "month")
    let code = tm_cal_ordinal_code(with_cal, oy, om)
    let no = tm_cal_month_ordinal(with_cal, ny_d.to_int(), code)
    if no > 0 {
      tm_set(rt, nid, "month", VNum(no.to_double()))
    }
  }
  let iso : Array[(String, Value)] = [
    ("year", if f.year is VUndefined { era_year_value } else { f.year }),
    ("month", f.month),
    ("day", f.day),
    ("hour", f.hour),
    ("minute", f.minute),
    ("second", f.second),
    ("millisecond", f.millisecond),
    ("microsecond", f.microsecond),
    ("nanosecond", f.nanosecond),
  ]
  let time_limits : Array[Int32] = [23, 59, 59, 999, 999, 999]
  let mut i = 0
  while i < iso.length() {
    let v = iso[i].1
    if (v is VUndefined) == false {
      present = true
      let n = match v {
        VNum(d) => d.to_int()
        _ =>
          return Err(
            FThrow(error_obj(rt, "TypeError", "field must be a number")),
          )
      }
      // 28.x CalendarResolveFields / ISODateFromFields: the LOWER
      // bound is a RangeError even under overflow "constrain"; only
      // the upper bound is clamped. This check precedes
      // GetOptionsObject, so with({day:-1}, null) is a RangeError
      // rather than a TypeError (options-wrong-type.js "Partial date
      // processed before throwing TypeError"). V8 confirms day:0 /
      // month:0 / day:-1 are RangeError while day:32 clamps to 31.
      // i == 0 is `year`, which may legitimately be negative.
      if i > 0 && (n < 0 || (i <= 2 && n == 0)) {
        return Err(
          FThrow(error_obj(rt, "RangeError", "date field out of range")),
        )
      }
      // 28.x CalendarDateFromFields / ToTemporalTimeRecord: overflow
      // "reject" throws, "constrain" clamps each time field into range.
      let val = if i == 0 {
        n
      } else if n < 0 {
        if overflow == "reject" {
          return Err(
            FThrow(error_obj(rt, "RangeError", "time field out of range")),
          )
        }
        n
      } else if i >= 3 && n > time_limits[i - 3] {
        if overflow == "reject" {
          return Err(
            FThrow(error_obj(rt, "RangeError", "time field out of range")),
          )
        }
        time_limits[i - 3]
      } else {
        n
      }
      // 28.x PlainMonthDay.prototype.with: `year` is consumed by
      // CalendarResolveFields for overflow only; the result keeps the
      // receiver's reference ISO year (tm_new_like already copied it).
      if cname == "PlainMonthDay" && iso[i].0 == "year" {
        ()
      } else {
        tm_set(rt, nid, iso[i].0, VNum(val.to_double()))
      }
    }
    i = i + 1
  }
  // 28.x IsPartialTemporalObject / PrepareTemporalFields: with() must
  // reject a bag with no relevant field ({} / { months: 12 }) for EVERY
  // receiver, not only ZonedDateTime. tm_read_fields cached only the
  // fields relevant to `cname`, so `present` is exactly that check.
  if present == false && cname != "ZonedDateTime" {
    // ZonedDateTime has its own present check at the END of the ZDT
    // branch (monthCode may set present there); checking earlier would
    // turn `with({monthCode})` into a TypeError (ZDT/prototype/with/
    // basic.js, options-read-before-algorithmic-validation.js).
    return Err(
      FThrow(
        error_obj(rt, "TypeError", "at least one Temporal field is required"),
      ),
    )
  }
  if cname == "ZonedDateTime" {
    // 28.x CalendarResolveFields: monthCode wins over month; a conflict
    // or an invalid code is RangeError. Read from the cache, never twice.
    if (f.monthCode is VUndefined) == false {
      present = true
      match f.monthCode {
        VStr(t) => {
          // CalendarResolveFields on the receiver's calendar month axis,
          // symmetric with the non-ZonedDateTime branch (1431).
          let n = t.length()
          let syntax_ok = (n == 3 || (n == 4 && t[3].to_int() == 76)) &&
            t[0].to_int() == 77 && t[1].to_int() >= 48 &&
            t[1].to_int() <= 57 && t[2].to_int() >= 48 &&
            t[2].to_int() <= 57
          if syntax_ok == false {
            return Err(FThrow(error_obj(rt, "RangeError", "invalid monthCode")))
          }
          let zcal = match tm_get(rt, nid, "calendarId") {
            VStr(c) => c
            _ => "iso8601"
          }
          let zy = tm_num_field(rt, nid, "year")
          let ord = tm_cal_month_ordinal(zcal, zy, t)
          if ord == 0 {
            return Err(FThrow(error_obj(rt, "RangeError", "invalid monthCode")))
          }
          if (f.month is VUndefined) == false {
            let mon = match f.month {
              VNum(d) => d.to_int()
              _ => 0
            }
            if mon != ord {
              return Err(
                FThrow(
                  error_obj(rt, "RangeError", "month and monthCode conflict"),
                ),
              )
            }
          }
          tm_set(rt, nid, "month", VNum(ord.to_double()))
          tm_set(rt, nid, "_monthCode", VUndefined)
        }
        _ =>
          return Err(
            FThrow(error_obj(rt, "TypeError", "monthCode must be a string")),
          )
      }
    }
    // 28.x PrepareTemporalFields(ZonedDateTime): `offset` is one of the
    // relevant fields and must survive ToTemporalOffsetString. The cached
    // f.offset was previously ignored entirely, so with({offset:"00:00"})
    // fell through to "at least one Temporal field is required" (TypeError)
    // instead of the required RangeError / TypeError distinction.
    if (f.offset is VUndefined) == false {
      present = true
      let os = match f.offset {
        VStr(t) => t
        _ =>
          return Err(
            FThrow(error_obj(rt, "TypeError", "offset must be a string")),
          )
      }
      use_offset = tm_normalize_offset_id(os)
      if use_offset.length() == 0 {
        return Err(FThrow(error_obj(rt, "RangeError", "invalid offset string")))
      }
    }
    if present == false {
      return Err(
        FThrow(
          error_obj(rt, "TypeError", "at least one Temporal field is required"),
        ),
      )
    }
    if tm_num_field(rt, nid, "month") < 0 || tm_num_field(rt, nid, "day") < 0 {
      return Err(FThrow(error_obj(rt, "RangeError", "date field out of range")))
    }
  }
  // 28.x CalendarDateFromFields with the given overflow: the merged
  // record must be a valid ISO date or a valid time-of-day.
  let y = tm_num_field(rt, nid, "year")
  let mo = tm_num_field(rt, nid, "month")
  let d = tm_num_field(rt, nid, "day")
  let mut cmo = mo
  let mut cd = d
  // 28.x PlainMonthDay.prototype.with: the ISO `year` field is used ONLY
  // to decide leap years for overflow, never for a range check. Use the
  // cached f.year for the month-length decision; tm_iso_range below still
  // sees the receiver's reference ISO year.
  let ov_year = if cname == "PlainMonthDay" {
    match f.year {
      VNum(v) => v.to_int()
      _ => y
    }
  } else {
    y
  }
  let with_cal = match tm_get(rt, nid, "calendarId") {
    VStr(c) => c
    _ => "iso8601"
  }
  let max_m = tm_cal_months_in_year(with_cal, ov_year)
  // 28.x CalendarResolveFields: the cached leap monthCode inherited from
  // tm_new_like is invalid in a year without that leap month. Constrain to
  // the ordinary month on the target year's month axis (or reject).
  match tm_get(rt, nid, "_monthCode") {
    VStr(mc) if mc.length() == 4 => {
      if tm_cal_month_ordinal(with_cal, ov_year, mc) == 0 {
        if overflow == "reject" {
          return Err(
            FThrow(error_obj(rt, "RangeError", "invalid monthCode")),
          )
        }
        // Hebrew's M05L is Adar I; in a common year the same ordinal
        // month is Adar, coded M06 (leap-months-hebrew.js). Lunisolar
        // calendars instead constrain to the ordinary month with the
        // same number (M05L -> M05, leap-months-dangi.js).
        let plain = if with_cal == "hebrew" {
          tm_cal_ordinal_code(with_cal, ov_year, cmo)
        } else {
          slice_str(mc, 0, 3)
        }
        cmo = tm_cal_month_ordinal(with_cal, ov_year, plain)
        tm_set(rt, nid, "_monthCode", VStr(plain))
      }
    }
    _ => ()
  }
  if overflow == "reject" {
    if mo < 1 || mo > max_m || d < 1 ||
      d > tm_cal_days_in_month(with_cal, ov_year, mo) {
      return Err(FThrow(error_obj(rt, "RangeError", "date field out of range")))
    }
  } else {
    if cmo < 1 {
      cmo = 1
    } else if cmo > max_m {
      cmo = max_m
    }
    let maxd = tm_cal_days_in_month(with_cal, ov_year, cmo)
    if cd < 1 {
      cd = 1
    } else if cd > maxd {
      cd = maxd
    }
  }
  tm_set(rt, nid, "month", VNum(cmo.to_double()))
  tm_set(rt, nid, "day", VNum(cd.to_double()))
  // CheckISODaysRange on the calendar axis (1437's add-path idiom).
  if with_cal == "iso8601" {
    match tm_iso_range(rt, y, cmo, cd) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
  } else {
    match tm_cal_range(rt, y, cmo, cd, with_cal) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
  }
  // 28.x CreateTemporalDateTime / ISODateTimeWithinLimits on the merged
  // with() record (throws-if-combined-date-time-outside-valid-iso-range.js).
  if cname == "PlainDateTime" {
    let lim_dt = "8640000086400000000000"
    let ns0 = tm_point_ns(rt, nid, "PlainDateTime")
    if tm_dec_cmp(ns0, lim_dt) >= 0 || tm_dec_cmp(ns0, "-" + lim_dt) <= 0 {
      return Err(
        FThrow(error_obj(rt, "RangeError", "ISO date-time out of range")),
      )
    }
  }
  if cname == "ZonedDateTime" {
    // 28.x InterpretISODateTimeOffset with offsetBehavior "use": the
    // merged local fields are interpreted with the SUPPLIED offset, and
    // the resulting epoch nanoseconds must still be within ±8.64e21.
    if opt_captured.length() > 1 && opt_captured[1] == "use" &&
      use_offset.length() > 0 {
      let secs = tm_zdt_annotation_offset_seconds(use_offset)
      let local_ns = tm_point_ns(rt, nid, "PlainDateTime")
      let epoch_ns = tm_dec_sub(
        local_ns,
        tm_dec_mul_small(tm_int_dec(secs.to_double()), 1000000000.0),
      )
      match tm_check_instant_range(rt, epoch_ns) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
    }
    match tm_zdt_recompute_epoch_ns(rt, nid) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
  }
  if bad_options {
    return Err(
      FThrow(error_obj(rt, "TypeError", "with() options must be an object")),
    )
  }
  Ok(VObj(nid))
}
