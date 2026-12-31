///|
/// Temporal intrinsic getters and constructors (ECMA-262 Temporal).
///
/// This file keeps the registration tables and constructor algorithms
/// separate from `ch28_temporal_impl.mbt` (shared primitives) and
/// `ch28_temporal_methods.mbt` (method dispatch), so each unit stays
/// focused and well under the file-size budget.

///|
/// Getter names installed on each Temporal prototype by
/// `init_ch28_temporal`. Order is irrelevant: they are non-enumerable,
/// configurable, and their descriptor is observable via
/// Object.getOwnPropertyDescriptor (test262 `*/prop-desc.js`).
fn tm_getter_names(cname : String) -> Array[String] {
  match cname {
    "Instant" =>
      [
        "epochNanoseconds", "epochMicroseconds", "epochMilliseconds", "epochSeconds",
      ]
    "Duration" =>
      [
        "years", "months", "weeks", "days", "hours", "minutes", "seconds", "milliseconds",
        "microseconds", "nanoseconds", "sign", "blank",
      ]
    "PlainDate" =>
      [
        "year", "month", "monthCode", "day", "calendarId", "dayOfWeek", "dayOfYear",
        "daysInMonth", "daysInYear", "daysInWeek", "weekOfYear", "yearOfWeek", "era",
        "eraYear", "inLeapYear", "monthsInYear",
      ]
    "PlainDateTime" =>
      [
        "year", "month", "monthCode", "day", "hour", "minute", "second", "millisecond",
        "microsecond", "nanosecond", "calendarId", "dayOfWeek", "dayOfYear", "daysInMonth",
        "daysInYear", "daysInWeek", "weekOfYear", "yearOfWeek", "era", "eraYear",
        "inLeapYear", "monthsInYear",
      ]
    "PlainTime" =>
      ["hour", "minute", "second", "millisecond", "microsecond", "nanosecond"]
    "PlainYearMonth" =>
      [
        "year", "month", "monthCode", "calendarId", "daysInMonth", "daysInYear",
        "monthsInYear", "inLeapYear", "era", "eraYear",
      ]
    "PlainMonthDay" => ["monthCode", "day", "calendarId"]
    "ZonedDateTime" =>
      [
        "epochNanoseconds", "epochMicroseconds", "epochMilliseconds", "epochSeconds",
        "year", "month", "monthCode", "day", "hour", "minute", "second", "millisecond",
        "microsecond", "nanosecond", "calendarId", "timeZoneId", "offset", "offsetNanoseconds",
        "hoursInDay", "dayOfWeek", "dayOfYear", "daysInMonth", "daysInYear", "daysInWeek",
        "weekOfYear", "yearOfWeek", "era", "eraYear", "inLeapYear", "monthsInYear",
      ]
    _ => []
  }
}

///|
fn tm_is_leap(y : Int32) -> Bool {
  y % 4 == 0 && (y % 100 != 0 || y % 400 == 0)
}

///|
fn tm_days_in_month(y : Int32, m : Int32) -> Int32 {
  match m {
    1 | 3 | 5 | 7 | 8 | 10 | 12 => 31
    4 | 6 | 9 | 11 => 30
    2 => if tm_is_leap(y) { 29 } else { 28 }
    _ => 0
  }
}

///|
/// Days from 1970-01-01 to the given proleptic Gregorian date (Howard
/// Hinnant's civil_from_days inverse, integer-only). Valid for the whole
/// ±275760 ISO year range required by Temporal.
fn tm_days_from_civil(y : Int32, m : Int32, d : Int32) -> Int32 {
  let yy = y - (if m <= 2 { 1 } else { 0 })
  let era = (if yy >= 0 { yy } else { yy - 399 }) / 400
  let yoe = yy - era * 400
  let doy = (153 * (m + (if m > 2 { -3 } else { 9 })) + 2) / 5 + d - 1
  let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
  era * 146097 + doe - 719468
}

///|
fn tm_day_of_week(y : Int32, m : Int32, d : Int32) -> Int32 {
  let n = tm_days_from_civil(y, m, d)
  // 1970-01-01 (day 0) is a THURSDAY, i.e. ISO dayOfWeek 4. The week
  // number / yearOfWeek algorithms downstream consume 1=Monday..7=Sunday,
  // so a +3 phase shift is required. Without it 1976-11-15 (Monday)
  // returned 5 and all ISO week-date getters were off by 3 days
  // (dayOfWeek/weekOfYear/yearOfWeek basic.js across 8 directories).
  let r = (n + 3) % 7
  (if r < 0 { r + 7 } else { r }) + 1
}

///|
fn tm_day_of_year(y : Int32, m : Int32, d : Int32) -> Int32 {
  let mut out = d
  let mut i = 1
  while i < m {
    out = out + tm_days_in_month(y, i)
    i = i + 1
  }
  out
}

///|
fn tm_month_code(m : Int32) -> String {
  if m < 10 {
    "M0" + m.to_string()
  } else {
    "M" + m.to_string()
  }
}

///|
/// Read a Temporal getter. `cname`/`key` come from the dispatch name;
/// `tm_require` guarantees the receiver has the correct internal slots.
///|
/// CLDR era codes per calendar (harness/temporalHelpers.js CalendarEras).
/// Calendars without eras (chinese, dangi) and iso8601 return undefined.
fn tm_calendar_era(cal : String, y : Int32) -> String {
  if cal == "gregory" || cal == "japanese" {
    if y >= 1 { "ce" } else { "bce" }
  } else if cal == "islamic-civil" || cal == "islamic-tbla" ||
    cal == "islamic-umalqura" {
    if y >= 1 { "ah" } else { "bh" }
  } else if cal == "roc" {
    if y >= 1 { "roc" } else { "broc" }
  } else if cal == "ethiopic" {
    if y >= 1 { "am" } else { "aa" }
  } else if cal == "buddhist" {
    "be"
  } else if cal == "ethioaa" {
    "aa"
  } else if cal == "coptic" || cal == "hebrew" {
    "am"
  } else if cal == "indian" {
    "shaka"
  } else if cal == "persian" {
    "ap"
  } else {
    ""
  }
}

///|
fn tm_calendar_era_year(cal : String, y : Int32) -> Int32 {
  if cal == "ethiopic" {
    if y >= 1 { y } else { y + 5500 }
  } else if cal == "buddhist" {
    y - 543
  } else if (cal == "gregory" || cal == "japanese" || cal == "roc" ||
    cal == "islamic-civil" || cal == "islamic-tbla" ||
    cal == "islamic-umalqura") && y <= 0 {
    1 - y
  } else {
    y
  }
}

///|
///|
fn tm_cal_iso_year(cal : String, y : Int32) -> Int32 {
  if cal == "roc" {
    y + 1911
  } else if cal == "buddhist" {
    y - 543
  } else {
    y
  }
}

///|
fn tm_cal_is_leap(cal : String, y : Int32) -> Bool {
  tm_is_leap(tm_cal_iso_year(cal, y))
}

///|
fn tm_cal_days_in_month(cal : String, y : Int32, m : Int32) -> Int32 {
  if cal == "islamic-civil" || cal == "islamic-tbla" ||
    cal == "islamic-umalqura" {
    if m % 2 == 1 {
      30
    } else if m == 12 {
      if (y * 11 + 14) % 30 < 11 {
        30
      } else {
        29
      }
    } else {
      29
    }
  } else {
    tm_days_in_month(tm_cal_iso_year(cal, y), m)
  }
}

///|
fn tm_read_getter(rt : RT, id : Int32, _cname : String, key : String) -> Value {
  // 28.x ZonedDateTime offset getters derive from (epoch, timeZone).
  // With no time-zone database, UTC / fixed-offset zones are exact.
  if key == "offset" {
    return VStr(tm_zdt_offset_string(rt, id))
  }
  if key == "offsetNanoseconds" {
    return VNum(tm_fixed_offset_ns(tm_zdt_tzid(rt, id)))
  }
  if key == "hoursInDay" {
    return VNum(24.0)
  }
  // Derived epoch getters share the _ns slot with Instant/ZonedDateTime.
  if key == "epochNanoseconds" {
    return VBigInt(
      match tm_get(rt, id, "_ns") {
        VStr(s) => s
        _ => "0"
      },
    )
  }
  let ns = match tm_get(rt, id, "_ns") {
    VStr(s) => s
    _ => "0"
  }
  if key == "epochMicroseconds" {
    return VBigInt(tm_dec_div_floor(ns, 3))
  }
  if key == "epochMilliseconds" || key == "epochSeconds" {
    let k = if key == "epochMilliseconds" { 6 } else { 9 }
    let q = tm_dec_div_floor(ns, k)
    let d = match tm_dec_to_double(q) {
      Some(x) => x
      None => 0.0
    }
    return VNum(d)
  }
  // ISO calendar derivations from the stored year/month/day.
  let y = tm_num_field(rt, id, "year")
  let cal = match tm_get(rt, id, "calendarId") {
    VStr(c) => c
    _ => "iso8601"
  }
  if key == "era" || key == "eraYear" {
    let e = tm_calendar_era(cal, y)
    if e.length() == 0 {
      return VUndefined
    }
    if key == "era" {
      return VStr(e)
    }
    return VNum(tm_calendar_era_year(cal, y).to_double())
  }
  let m = tm_num_field(rt, id, "month")
  let d = tm_num_field(rt, id, "day")
  if key == "monthCode" {
    return VStr(tm_month_code(m))
  }
  if key == "dayOfWeek" {
    return VNum(tm_day_of_week(y, m, d).to_double())
  }
  if key == "dayOfYear" {
    return VNum(tm_day_of_year(y, m, d).to_double())
  }
  if key == "daysInMonth" {
    return VNum(tm_cal_days_in_month(cal, y, m).to_double())
  }
  if key == "daysInYear" {
    return VNum((if tm_cal_is_leap(cal, y) { 366 } else { 365 }).to_double())
  }
  if key == "daysInWeek" {
    return VNum(7.0)
  }
  if key == "monthsInYear" {
    return VNum(12.0)
  }
  if key == "inLeapYear" {
    return VBool(tm_cal_is_leap(cal, y))
  }
  if key == "weekOfYear" || key == "yearOfWeek" {
    // ISO week date: week 1 is the week containing the first Thursday.
    let doy = tm_day_of_year(y, m, d)
    let dow = tm_day_of_week(y, m, d)
    let mut week = (doy - dow + 10) / 7
    if key == "weekOfYear" {
      if week < 1 {
        week = 53
      } else if week > 52 {
        let jan1 = tm_day_of_week(y, 1, 1)
        if jan1 != 5 && tm_day_of_week(y, 12, 31) != 5 {
          week = 1
        }
      }
      return VNum(week.to_double())
    }
    if week < 1 {
      return VNum((y - 1).to_double())
    }
    if week > 52 {
      let jan1 = tm_day_of_week(y, 1, 1)
      if jan1 == 5 || tm_day_of_week(y, 12, 31) == 5 {
        return VNum(y.to_double())
      }
      return VNum((y + 1).to_double())
    }
    return VNum(y.to_double())
  }
  if key == "sign" || key == "blank" {
    let base : Array[String] = [
      "years", "months", "weeks", "days", "hours", "minutes", "seconds", "milliseconds",
      "microseconds", "nanoseconds",
    ]
    let mut sign = 0
    let mut i = 0
    while i < base.length() {
      let x = tm_num_field(rt, id, base[i])
      if x > 0 {
        sign = 1
      } else if x < 0 && sign == 0 {
        sign = -1
      }
      i = i + 1
    }
    return if key == "blank" {
      VBool(sign == 0)
    } else {
      VNum(sign.to_double())
    }
  }
  // Data slots (year/month/day/hour/…/calendarId/timeZoneId/offset).
  match tm_get(rt, id, key) {
    VUndefined =>
      if key == "era" || key == "eraYear" || key == "offset" {
        VUndefined
      } else if key == "calendarId" {
        VStr("iso8601")
      } else if key == "offsetNanoseconds" || key == "hoursInDay" {
        VNum(0.0)
      } else {
        VNum(0.0)
      }
    v => v
  }
}

///|
fn tm_num_field(rt : RT, id : Int32, key : String) -> Int32 {
  match tm_get(rt, id, key) {
    VNum(d) => d.to_int()
    _ => 0
  }
}


///|
/// 28.x GetStartOfDay: the LOCAL midnights of the day and the following
/// day must satisfy ISODateTimeWithinLimits, and their epoch-axis maps
/// must stay inside ±nsMaxInstant. Used by hoursInDay and day rounding.
fn tm_zdt_day_bounds_check(rt : RT, id : Int32) -> Result[Unit, Flow] {
  let day = tm_days_from_civil(
    tm_num_field(rt, id, "year"),
    tm_num_field(rt, id, "month"),
    tm_num_field(rt, id, "day"),
  )
  let off = tm_int_dec(tm_fixed_offset_ns(tm_zdt_tzid(rt, id)))
  let lim_dt = "8640000086400000000000"
  let mut k = 0
  while k < 2 {
    let local = tm_dec_mul_small(
      tm_norm_dec((day + k).to_string()),
      86400000000000.0,
    )
    if tm_dec_cmp(local, lim_dt) >= 0 || tm_dec_cmp(local, "-" + lim_dt) <= 0 {
      return Err(
        FThrow(error_obj(rt, "RangeError", "start of day is out of range")),
      )
    }
    let ep = tm_dec_sub(local, off)
    match tm_check_instant_range(rt, ep) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    k = k + 1
  }
  Ok(())
}
///|
fn tm_dec_to_double(s : String) -> Double? {
  if s.length() == 0 {
    return None
  }
  let neg = s[0].to_int() == 45
  let body = if neg { slice_str(s, 1, s.length()) } else { s }
  let mut i = 0
  while i < body.length() {
    let c = body[i].to_int()
    if c < 48 || c > 57 {
      return None
    }
    i = i + 1
  }
  // 7.1.12.1 / 28.x: 𝔽 of an exact decimal INTEGER must be the NEAREST
  // Double. Horner in the Double domain loses one ulp for values above
  // 2**53 (8692288669465520373761 -> 8.69228866946552e+21 instead of
  // 8.692288669465521e+21), which broke BalanceTimeDuration fixtures.
  // Reuse the lexer's correctly-rounded decimal -> binary64 path.
  let v = @lexer.dec_to_double(body, 0)
  Some(if neg { 0.0 - v } else { v })
}
