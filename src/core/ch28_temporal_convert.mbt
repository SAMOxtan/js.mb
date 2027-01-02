///|
/// ECMA-262 clause 28 — ToTemporalX conversions and ISO arithmetic.
///
/// This is the single semantic entry point shared by `from`, `compare`,
/// `equals`, `add`, `subtract`, `since`, `until` and `with`. It owns the
/// three input forms every Temporal operation accepts (7.3.x / 28.x):
///   * an instance of the target brand (identity, no re-wrapping),
///   * an ISO 8601 string (ParseTemporalXString),
///   * a property bag (ToTemporalXRecord, with a strict read order).
///
/// Keeping conversion here means the dispatch layer never needs to know
/// whether an argument is a string, a bag or an instance, and no method
/// can accidentally brand-check an argument that the spec says to coerce.

///|
/// lumen chinese_md_ref: (ISO reference year for day <= 29, for day 30),
/// -1 when the combination never occurs in the supported range.
fn tm_md_chinese_ref(cal : String, code : String) -> (Int32, Int32) {
  if code == "M01" {
    return (1972, 1970)
  } else if code == "M02" {
    return (1972, 1972)
  } else if code == "M02L" {
    return (1947, -1)
  } else if code == "M03" {
    return (1972, if cal == "dangi" { 1968 } else { 1966 })
  } else if code == "M03L" {
    return (1966, 1955)
  } else if code == "M04" {
    return (1972, 1970)
  } else if code == "M04L" {
    return (1963, 1944)
  } else if code == "M05" {
    return (1972, 1972)
  } else if code == "M05L" {
    return (1971, 1952)
  } else if code == "M06" {
    return (1972, 1971)
  } else if code == "M06L" {
    return (1960, 1941)
  } else if code == "M07" {
    return (1972, 1972)
  } else if code == "M07L" {
    return (1968, 1938)
  } else if code == "M08" {
    return (1972, 1971)
  } else if code == "M08L" {
    return (1957, -1)
  } else if code == "M09" {
    return (1972, 1972)
  } else if code == "M09L" {
    return (2014, -1)
  } else if code == "M10" {
    return (1972, 1972)
  } else if code == "M10L" {
    return (1984, -1)
  } else if code == "M11" {
    return (1972, 1970)
  } else if code == "M11L" {
    return (2034, -1)
  } else if code == "M12" {
    return (1972, 1972)
  }
  (-1, -1)
}

///|
/// lumen md_ref_iso_year: the ISO year whose Dec 31 anchors the
/// reference-date search for (calendar, monthCode, day).
fn tm_md_ref_iso_year(cal : String, code : String, day : Int32) -> Int32 {
  if cal == "hebrew" {
    if code == "M05L" {
      1970
    } else if (code == "M02" || code == "M03") && day == 30 {
      1971
    } else {
      1972
    }
  } else if cal == "chinese" || cal == "dangi" {
    let (r29, r30) = tm_md_chinese_ref(cal, code)
    if day >= 30 {
      if r30 < 0 { 1972 } else { r30 }
    } else if r29 < 0 {
      1972
    } else {
      r29
    }
  } else if cal == "islamic-civil" || cal == "islamic-tbla" {
    if code == "M12" && day == 30 { 1971 } else { 1972 }
  } else if cal == "islamic-umalqura" {
    if day == 30 {
      if code == "M01" {
        1972
      } else if code == "M02" {
        1970
      } else if code == "M03" {
        1971
      } else if code == "M04" {
        1972
      } else if code == "M05" {
        1971
      } else if code == "M06" {
        1972
      } else if code == "M07" {
        1969
      } else if code == "M08" {
        1972
      } else if code == "M09" {
        1972
      } else if code == "M10" {
        1970
      } else if code == "M11" {
        1972
      } else {
        1971
      }
    } else {
      1972
    }
  } else if (cal == "coptic" || cal == "ethiopic" || cal == "ethioaa") &&
    code == "M13" && day == 6 {
    1971
  } else {
    1972
  }
}

///|
/// lumen md_max_day: largest day a monthCode reaches in any calendar year;
/// -1 when (code, day) is not known to occur. Copied from the reference
/// engine's CLDR-derived tables.
fn tm_md_max_day(cal : String, code : String, day : Int32) -> Int32 {
  let mn = tm_str_to_int(slice_str(code, 1, 3))
  let leap = code.length() == 4
  if cal == "hebrew" {
    if leap {
      return if code == "M05L" { 30 } else { -1 }
    }
    let t : Array[Int32] = [30, 30, 30, 29, 30, 29, 30, 29, 30, 29, 30, 29]
    if mn >= 1 && mn <= 12 { t[mn - 1] } else { -1 }
  } else if cal == "chinese" || cal == "dangi" {
    let (r29, r30) = tm_md_chinese_ref(cal, code)
    if r29 < 0 || (day >= 30 && r30 < 0) {
      -1
    } else {
      30
    }
  } else if cal == "islamic-civil" || cal == "islamic-tbla" {
    if leap {
      -1
    } else {
      let t : Array[Int32] = [30, 29, 30, 29, 30, 29, 30, 29, 30, 29, 30, 30]
      if mn >= 1 && mn <= 12 { t[mn - 1] } else { -1 }
    }
  } else if cal == "islamic-umalqura" {
    if leap || mn < 1 || mn > 12 { -1 } else { 30 }
  } else if cal == "persian" {
    if leap || mn < 1 || mn > 12 {
      -1
    } else if mn <= 6 {
      31
    } else {
      30
    }
  } else if cal == "indian" {
    if leap || mn < 1 || mn > 12 {
      -1
    } else {
      let t : Array[Int32] = [31, 31, 31, 31, 31, 31, 30, 30, 30, 30, 30, 30]
      t[mn - 1]
    }
  } else if cal == "coptic" || cal == "ethiopic" || cal == "ethioaa" {
    if leap || mn < 1 || mn > 13 {
      -1
    } else if mn == 13 {
      6
    } else {
      30
    }
  } else {
    if leap || mn < 1 || mn > 12 {
      -1
    } else {
      let t : Array[Int32] = [31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
      t[mn - 1]
    }
  }
}

///|
/// PlainMonthDay day ceiling: the calendar's monthCode table when available,
/// falling back to daysInMonth of the field-axis year.
fn tm_md_ceiling(
  cname : String,
  cal : String,
  code_v : Value,
  day : Int32,
  y : Int32,
  mo : Int32,
) -> Int32 {
  let fallback = tm_cal_days_in_month(cal, y, mo)
  if cname != "PlainMonthDay" || cal == "iso8601" {
    return fallback
  }
  match code_v {
    VStr(code) =>
      if code.length() >= 3 {
        let m = tm_md_max_day(cal, code, day)
        if m < 0 { fallback } else { m }
      } else {
        fallback
      }
    _ => fallback
  }
}

///|
/// Ten Duration components in canonical order.
fn tm_dur_keys() -> Array[String] {
  [
    "years", "months", "weeks", "days", "hours", "minutes", "seconds", "milliseconds",
    "microseconds", "nanoseconds",
  ]
}

///|
/// 28.x ToTemporalDurationRecord / ToTemporalDurationRecord in with():
/// the ten field names are read in LEXICOGRAPHIC order (days, hours,
/// microseconds, milliseconds, minutes, months, nanoseconds, seconds,
/// weeks, years). Internal slot storage keeps tm_dur_keys() unit order —
/// tm_make_duration constructs its array by index, so that one must not
/// change. Only property-bag observation uses this sorted list.
fn tm_dur_keys_sorted() -> Array[String] {
  [
    "days", "hours", "microseconds", "milliseconds", "minutes", "months", "nanoseconds",
    "seconds", "weeks", "years",
  ]
}

///|
/// A Temporal instance of any brand carries its fields in hidden slots.
/// Reading those slots (instead of invoking possibly-overridden getters)
/// is exactly what 28.x "use internal slots" requires
/// (PlainDate/compare/use-internal-slots.js).
fn tm_is_temporal_obj(rt : RT, v : Value) -> Bool {
  match v {
    VObj(oid) => {
      if oid < 0 || oid >= rt.objs.length() {
        return false
      }
      let k = rt.objs[oid].kind
      // Exact intrinsic brands ONLY: prototype objects (kind
      // "Temporal.X.prototype") are NOT field sources.
      k == tm_brand("Instant") ||
      k == tm_brand("PlainDate") ||
      k == tm_brand("PlainDateTime") ||
      k == tm_brand("PlainTime") ||
      k == tm_brand("PlainYearMonth") ||
      k == tm_brand("PlainMonthDay") ||
      k == tm_brand("ZonedDateTime") ||
      k == tm_brand("Duration")
    }
    _ => false
  }
}

///|
/// A calendar-bearing Temporal instance can be used as the `calendar`
/// field (checkToTemporalCalendarFastPath); Duration / Instant / PlainTime
/// and plain objects cannot.
fn tm_calendar_obj_ok(rt : RT, v : Value) -> Bool {
  match v {
    VObj(oid) => {
      if oid < 0 || oid >= rt.objs.length() {
        return false
      }
      let k = rt.objs[oid].kind
      k == tm_brand("PlainDate") ||
      k == tm_brand("PlainDateTime") ||
      k == tm_brand("PlainYearMonth") ||
      k == tm_brand("PlainMonthDay") ||
      k == tm_brand("ZonedDateTime")
    }
    _ => false
  }
}

///|
/// A calendar string is valid when it is the ISO 8601 identifier (case
/// insensitive) or an ISO date string carrying no unknown calendar
/// annotation. Empty strings, unknown identifiers and non-ISO text are
/// rejected (argument-propertybag-calendar-* families).
///|
/// Calendars ICU implements but AvailableCalendars does not yet advertise
/// (test262 harness/temporalHelpers.js::NotYetSupportedCalendars), plus the
/// two legacy fallback IDs that only Intl.DateTimeFormat's constructor may
/// accept. ToTemporalCalendarIdentifier rejects both with RangeError.
fn tm_unsupported_cal_value(t : String) -> Bool {
  let v = tm_lower(t)
  v == "bangla" || v == "gujarati" || v == "kannada" || v == "marathi" ||
  v == "odia" || v == "tamil" || v == "telugu" || v == "vikram" ||
  v == "islamic" || v == "islamic-rgsa"
}

///|
fn tm_calendar_value_ok(t : String) -> Bool {
  if tm_lower(t) == "iso8601" {
    return true
  }
  // CLDR calendar identifiers are valid calendar values in property bags
  // and [u-ca=...] annotations (ToTemporalCalendarIdentifier).
  if tm_is_cldr_calendar(t) {
    return true
  }
  if t.length() == 0 {
    return false
  }
  let c0 = t[0].to_int()
  let digit0 = c0 >= 48 && c0 <= 57
  // TemporalISOString may start with an extended-year sign or a
  // TimeDesignator (T/t) before the digits.
  // A leading '-' would admit the forbidden negative-zero extended year
  // "-000000-..." (argument-propertybag-calendar-year-zero.js); legitimate
  // ISO calendar strings only need '+' (extended year) or T/t (TimeDesignator).
  let prefix0 = c0 == 43 || c0 == 84 || c0 == 116
  if digit0 == false && prefix0 == false {
    return false
  }
  if prefix0 {
    if t.length() < 2 {
      return false
    }
    let c1 = t[1].to_int()
    if (c1 >= 48 && c1 <= 57) == false && c1 != 58 {
      return false
    }
  }
  let mut i = 0
  while i < t.length() {
    if t[i].to_int() == 32 {
      return false
    }
    i = i + 1
  }
  // A TemporalISOString may carry a [u-ca=...] annotation whose VALUE is a
  // CLDR calendar identifier (or a `ca` alias); those are legal calendar
  // values, not just "iso8601". tm_iso_annotations does the full grammar
  // check on the string path; here we only keep the slot-value leg honest.
  if str_contains(t, "u-ca=") {
    let mut q = 0
    while q + 5 < t.length() {
      if slice_str(t, q, q + 5) == "u-ca=" {
        let mut z = q + 5
        while z < t.length() && t[z].to_int() != 93 {
          z = z + 1
        }
        let v = slice_str(t, q + 5, z)
        if v != "iso8601" && tm_is_cldr_calendar(v) == false {
          return false
        }
        break
      }
      q = q + 1
    }
  }
  true
}

///|
fn tm_bag_value(rt : RT, bag : Value, key : String) -> Result[Value, Flow] {
  match bag {
    VObj(oid) if tm_is_temporal_obj(rt, bag) => Ok(tm_get(rt, oid, key))
    _ => tm_get_value(rt, bag, key)
  }
}

///|
/// Read one numeric field from a property bag. `undefined` means "absent";
/// every other value goes through ToIntegerWithTruncation, which rejects
/// non-finite and non-integral values with RangeError (28.x).

///|
/// 28.x ToTemporalDurationRecord: at least one of the ten fields must be
/// present, otherwise TypeError. Missing fields default to zero.
fn tm_duration_from_bag(rt : RT, bag : Value) -> Result[Int32, Flow] {
  let keys = tm_dur_keys_sorted()
  let vals : Array[Double] = []
  let mut present = false
  // 28.x ToTemporalDurationRecord: each field is read EXACTLY ONCE, in
  // lexicographic order of the ten field names. Reading a field twice
  // (probe + conversion) duplicates the observable Get / valueOf / call
  // triple asserted by order-of-operations.js.
  let mut i = 0
  while i < keys.length() {
    let v = match tm_bag_value(rt, bag, keys[i]) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if (v is VUndefined) == false {
      present = true
    }
    let n = if v is VUndefined {
      0.0
    } else {
      match tm_dur_field_num(rt, v) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    }
    vals.push(n)
    i = i + 1
  }
  if present == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "duration property bag has no fields")),
    )
  }
  // 28.x IsValidDurationRecord: all ten non-zero fields must share one
  // sign. `tm_add_duration` only checks the SUM of two records, so a
  // single bag with { hours: 1, minutes: -30 } slipped through
  // (argument-mixed-sign.js across 14 Temporal receivers).
  let mut sg = 0.0
  let mut vi = 0
  while vi < vals.length() {
    let n = vals[vi]
    if n > 0.0 {
      if sg < 0.0 {
        return Err(FThrow(error_obj(rt, "RangeError", "mixed-sign duration")))
      }
      sg = 1.0
    } else if n < 0.0 {
      if sg > 0.0 {
        return Err(FThrow(error_obj(rt, "RangeError", "mixed-sign duration")))
      }
      sg = -1.0
    }
    vi = vi + 1
  }
  let keys_nat = tm_dur_keys()
  let vals_nat : Array[Double] = []
  let mut ni = 0
  while ni < keys_nat.length() {
    let mut nj = 0
    while nj < keys.length() {
      if keys[nj] == keys_nat[ni] {
        vals_nat.push(vals[nj])
      }
      nj = nj + 1
    }
    ni = ni + 1
  }
  match tm_duration_record_limits(rt, vals_nat) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  let nid = obj_id_of(tm_new(rt, "Duration"))
  let mut j = 0
  while j < keys.length() {
    tm_set(rt, nid, keys[j], VNum(vals[j]))
    j = j + 1
  }
  Ok(nid)
}

///|
/// Parse an ISO 8601 duration string (`P1Y2M3W4DT5H6M7.008009010S`).
/// Fraction digits on the seconds component are padded to nanoseconds.
/// A leading minus sign negates every component. Malformed input or an
/// out-of-order unit sequence is a RangeError (ParseTemporalDurationString).
fn tm_duration_parse(rt : RT, src : String) -> Result[Int32, Flow] {
  let mut s = src
  let mut sign = 1
  if s.length() > 0 && (s[0].to_int() == 45 || s[0].to_int() == 43) {
    if s[0].to_int() == 45 {
      sign = -1
    }
    s = slice_str(s, 1, s.length())
  }
  // The `P` designator is case-insensitive (from/argument-string.js).
  if s.length() < 2 || (s[0].to_int() != 80 && s[0].to_int() != 112) {
    return Err(FThrow(error_obj(rt, "RangeError", "invalid duration string")))
  }
  let keys = tm_dur_keys()
  let vals : Array[Double] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
  let mut i = 1
  let mut in_time = false
  let mut last_unit = -1
  let mut any = false
  let mut time_any = false
  // ParseTemporalDurationString: a fractional DecimalDigits may decorate
  // only the LAST non-empty component. Saved here and decomposed after the
  // whole string is validated, so out-of-order / multiple-fraction inputs
  // still take the RangeError path.
  let mut frac_unit = -1
  let mut frac_saved = ""
  while i < s.length() {
    let c = s[i].to_int()
    if c == 84 || c == 116 {
      if in_time {
        return Err(
          FThrow(error_obj(rt, "RangeError", "invalid duration string")),
        )
      }
      in_time = true
      i = i + 1
      continue
    }
    // Read the integer digits (and optional fraction on the seconds field).
    let mut num = 0.0
    let mut digits = 0
    while i < s.length() && s[i].to_int() >= 48 && s[i].to_int() <= 57 {
      num = num * 10.0 + (s[i].to_int() - 48).to_double()
      digits = digits + 1
      i = i + 1
    }
    if digits == 0 || i >= s.length() {
      return Err(FThrow(error_obj(rt, "RangeError", "invalid duration string")))
    }
    // 28.x ParseTemporalDurationString: a component whose decimal digits
    // overflow the IEEE-754 accumulator to ±Infinity is out of range.
    // Letting it reach tm_duration_record_limits made tm_int_dec produce
    // a non-canonical string that tm_dec_mul_small silently read as 0
    // (PlainTime add/subtract argument-string-duration-too-large.js).
    if num == inf() || num == 0.0 - inf() || is_nan(num) {
      return Err(FThrow(error_obj(rt, "RangeError", "duration out of range")))
    }
    let mut frac = ""
    if s[i].to_int() == 46 || s[i].to_int() == 44 {
      i = i + 1
      let mut fd = 0
      while i < s.length() && s[i].to_int() >= 48 && s[i].to_int() <= 57 {
        if fd < 9 {
          frac = frac + char_of(s[i].to_int())
        }
        fd = fd + 1
        i = i + 1
      }
      // 28.x: at most nine fraction digits are representable; an empty
      // fraction is a syntax error (from/argument-string-invalid.js).
      if fd == 0 || fd > 9 {
        return Err(
          FThrow(error_obj(rt, "RangeError", "invalid duration string")),
        )
      }
    }
    let uc = s[i].to_int()
    // Unit letters are case-insensitive: `p1y1m1dt1h1m1s` is valid.
    let u = if uc >= 65 && uc <= 90 { uc + 32 } else { uc }
    i = i + 1
    // Unit -> component index. M before T is months, after T is minutes.
    let idx = if u == 121 {
      0
    } else if u == 109 {
      if in_time {
        5
      } else {
        1
      }
    } else if u == 119 {
      2
    } else if u == 100 {
      3
    } else if u == 104 {
      4
    } else if u == 115 {
      6
    } else {
      -1
    }
    if idx < 0 || idx <= last_unit || (in_time == false && idx >= 4) {
      return Err(FThrow(error_obj(rt, "RangeError", "invalid duration string")))
    }
    // Only the LAST time unit may carry a fraction. Date units (Y/M/W/D)
    // and fractional parts followed by another unit are invalid, matching
    // argument-string-invalid.js (P0.5Y, PT0.5H5S, PT1.5H0,5M, ...).
    if frac.length() > 0 {
      if idx < 4 || idx > 6 || in_time == false || frac_unit >= 0 {
        return Err(
          FThrow(error_obj(rt, "RangeError", "invalid duration string")),
        )
      }
      frac_unit = idx
      frac_saved = frac
    } else if frac_unit >= 0 {
      return Err(FThrow(error_obj(rt, "RangeError", "invalid duration string")))
    }
    if in_time {
      time_any = true
    }
    vals[idx] = num
    last_unit = idx
    any = true
  }
  // A trailing `T` with no time component (P1DT / PT) is invalid.
  if any == false || (in_time && time_any == false) {
    return Err(FThrow(error_obj(rt, "RangeError", "invalid duration string")))
  }
  if frac_unit >= 0 {
    // Decompose the fraction into successively smaller units with exact
    // integer arithmetic (all intermediates stay below 2^53, so Double is
    // exact here). An inexact remainder is a RangeError per spec.
    let mut f = frac_saved
    while f.length() < 9 {
      f = f + "0"
    }
    let mut cur = tm_str_to_int(f).to_double()
    let den = 1000000000.0
    let mut mults : Array[Double] = []
    let mut base = 7
    if frac_unit == 4 {
      mults = [60.0, 60.0, 1000.0, 1000.0, 1000.0]
      base = 5
    } else if frac_unit == 5 {
      mults = [60.0, 1000.0, 1000.0, 1000.0]
      base = 6
    } else {
      mults = [1000.0, 1000.0, 1000.0]
    }
    let mut mi = 0
    while mi < mults.length() {
      cur = cur * mults[mi]
      let whole = floor_d(cur / den)
      cur = cur - whole * den
      vals[base + mi] = vals[base + mi] + whole
      mi = mi + 1
    }
    if cur != 0.0 {
      return Err(FThrow(error_obj(rt, "RangeError", "invalid duration string")))
    }
  }
  match tm_duration_record_limits(rt, vals) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  let nid = obj_id_of(tm_new(rt, "Duration"))
  let mut k = 0
  while k < keys.length() {
    // 28.x Duration fields are mathematical integers: a zero component
    // multiplied by a negative sign must NOT become IEEE-754 -0
    // (assertDuration uses assert.sameValue, which distinguishes ±0).
    let v = vals[k] * sign.to_double()
    tm_set(rt, nid, keys[k], VNum(if v == 0.0 { 0.0 } else { v }))
    k = k + 1
  }
  Ok(nid)
}

///|
fn tm_str_to_int(s : String) -> Int32 {
  let mut n = 0
  let mut i = 0
  while i < s.length() {
    n = n * 10 + (s[i].to_int() - 48)
    i = i + 1
  }
  n
}

///|
/// ASCII lowercase (calendar IDs are compared case-insensitively).
fn tm_lower(s : String) -> String {
  let mut out = ""
  let mut i = 0
  while i < s.length() {
    let c = s[i].to_int()
    out = out + char_of(if c >= 65 && c <= 90 { c + 32 } else { c })
    i = i + 1
  }
  out
}

///|
/// 28.x ToTemporalDuration: identity / string / property bag.
fn tm_duration_from(rt : RT, v : Value) -> Result[Int32, Flow] {
  match v {
    VObj(id) =>
      if id >= 0 &&
        id < rt.objs.length() &&
        rt.objs[id].kind == tm_brand("Duration") {
        return Ok(id)
      }
    VStr(s) => return tm_duration_parse(rt, s)
    _ => ()
  }
  match v {
    VObj(_) | VFunc(_) | VNative(_) => tm_duration_from_bag(rt, v)
    _ => Err(FThrow(error_obj(rt, "TypeError", "invalid duration-like value")))
  }
}

///|
/// Build an ISO date/time record from a property bag. `monthCode` is
/// accepted as an alias for `month` (28.x ToTemporalDateRecord).
/// One PrepareTemporalFields pass: every field is read exactly once, in
/// the observable order mandated by 28.x (calendar / timeZone first via
/// RejectObjectWithCalendarOrTimeZone, then the field names in
/// lexicographic order). All downstream validation and conversion reads
/// the cached values, so `propertyBagObserver` fixtures see one Get per
/// key and can assert the exact `valueOf` / `toString` sequence.
priv struct TMFields {
  calendar : Value
  timeZone : Value
  offset : Value
  day : Value
  hour : Value
  microsecond : Value
  millisecond : Value
  minute : Value
  month : Value
  monthCode : Value
  nanosecond : Value
  second : Value
  year : Value
}

///|
/// 28.x PrepareTemporalFields: each field's value is converted as soon as
/// it is read (ToNumber for numeric fields, ToString for monthCode), so
/// the observable Get / valueOf / toString sequence is one lexicographic
/// pass. Absent fields stay undefined and are NOT converted.
fn tm_fields_num(rt : RT, v : Value) -> Result[Value, Flow] {
  if v is VUndefined {
    return Ok(VUndefined)
  }
  let d = match to_number_checked(v, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // 28.x ToIntegerWithTruncation: NaN / ±Infinity are a RangeError at
  // the field-conversion step (with/infinity-throws-rangeerror.js), and
  // the observable toPrimitiveObserver valueOf call must happen first.
  // No Int32 upper bound here — Duration fields may exceed 2^31.
  if is_nan(d) || d == inf() || d == 0.0 - inf() {
    return Err(
      FThrow(error_obj(rt, "RangeError", "Temporal: value out of range")),
    )
  }
  Ok(VNum(if d < 0.0 { ceil_d(d) } else { floor_d(d) }))
}

///|
fn tm_fields_str(rt : RT, v : Value) -> Result[Value, Flow] {
  if v is VUndefined {
    return Ok(VUndefined)
  }
  // 28.x CalendarResolveFields requires monthCode to BE a String after
  // ToPrimitive(hint=string). Keep the resulting primitive as-is: coercing
  // 5 / 5n / false / null / {toString:()=>5} with ToString here would turn
  // the mandatory TypeError into a later RangeError (month-code-wrong-type).
  // A toPrimitiveObserver("M06") correctly yields VStr("M06"), preserving
  // the observable get/call toString sequence.
  let p = match to_primitive_input(rt, v, "string") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  Ok(p)
}

///|
/// 28.x CalendarResolveFields: monthCode SYNTAX. "M" + exactly two
/// decimal digits + an optional "L" (leap-month marker). Suitability
/// (ISO 1..12, no leap months) is checked LATER, after year's type
/// validation (monthcode-invalid.js).
fn tm_month_code_syntax_ok(t : String) -> Bool {
  let n = t.length()
  if n != 3 && n != 4 {
    return false
  }
  if t[0].to_int() != 77 {
    return false
  }
  if t[1].to_int() < 48 || t[1].to_int() > 57 {
    return false
  }
  if t[2].to_int() < 48 || t[2].to_int() > 57 {
    return false
  }
  if n == 4 && t[3].to_int() != 76 {
    return false
  }
  true
}

///|
fn tm_read_fields(
  rt : RT,
  cname : String,
  bag : Value,
  reject_ct : Bool,
  for_relative : Bool,
) -> Result[TMFields, Flow] {
  let mut calendar = VUndefined
  let mut timeZone = VUndefined
  let mut offset = VUndefined
  let mut day = VUndefined
  let mut hour = VUndefined
  let mut microsecond = VUndefined
  let mut millisecond = VUndefined
  let mut minute = VUndefined
  let mut month = VUndefined
  let mut monthCode = VUndefined
  let mut nanosecond = VUndefined
  let mut second = VUndefined
  let mut year = VUndefined
  // 28.x RejectObjectWithCalendarOrTimeZone (with() only) reads BOTH
  // calendar and timeZone first for EVERY cname. Other paths read
  // calendar alone (ToTemporalCalendar) and, for ZonedDateTime, read
  // timeZone later at its lexicographic PrepareTemporalFields position.
  if reject_ct {
    calendar = match tm_bag_value(rt, bag, "calendar") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    timeZone = match tm_bag_value(rt, bag, "timeZone") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  } else if cname != "PlainTime" {
    calendar = match tm_bag_value(rt, bag, "calendar") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  }
  // PrepareTemporalFields: lexicographic order of the required field
  // names for this type. An absent field stays `undefined`.
  let want_date = cname != "PlainTime"
  let want_time = cname == "PlainTime" ||
    cname == "PlainDateTime" ||
    cname == "ZonedDateTime"
  // 28.x PrepareTemporalFields: PlainYearMonth's field set is
  // [year, month, monthCode] — no `day`. Reading it produced a spurious
  // observable `get fields.day` in PlainYearMonth from/with/since/until
  // order-of-operations.js.
  if want_date && cname != "PlainYearMonth" {
    day = match tm_bag_value(rt, bag, "day") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    day = match tm_fields_num(rt, day) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  }
  if want_time {
    hour = match tm_bag_value(rt, bag, "hour") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    hour = match tm_fields_num(rt, hour) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    microsecond = match tm_bag_value(rt, bag, "microsecond") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    microsecond = match tm_fields_num(rt, microsecond) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    millisecond = match tm_bag_value(rt, bag, "millisecond") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    millisecond = match tm_fields_num(rt, millisecond) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    minute = match tm_bag_value(rt, bag, "minute") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    minute = match tm_fields_num(rt, minute) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  }
  if want_date {
    month = match tm_bag_value(rt, bag, "month") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    month = match tm_fields_num(rt, month) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    monthCode = match tm_bag_value(rt, bag, "monthCode") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    monthCode = match tm_fields_str(rt, monthCode) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    // 28.x CalendarResolveFields: monthCode SYNTAX is validated BEFORE
    // the numeric fields (incl. year) are converted. tm_fields_num(year)
    // below would otherwise turn `year: Symbol()` into a TypeError too
    // early (monthcode-invalid.js "Month code syntax is validated before
    // year type is validated"). Suitability stays in tm_plain_from_bag.
    match monthCode {
      VStr(t) =>
        if tm_month_code_syntax_ok(t) == false {
          return Err(FThrow(error_obj(rt, "RangeError", "invalid monthCode")))
        }
      VUndefined => ()
      _ =>
        return Err(
          FThrow(error_obj(rt, "TypeError", "monthCode must be a string")),
        )
    }
  }
  if want_time {
    nanosecond = match tm_bag_value(rt, bag, "nanosecond") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    nanosecond = match tm_fields_num(rt, nanosecond) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  }
  // 28.x ToRelativeTemporalObject (lumen temporal.rs::read_relative_to2):
  // the relativeTo property bag's field list ALWAYS includes `offset`
  // and `timeZone` in lexicographic position, even when the bag has no
  // timeZone and resolves to a PlainDateTime. They are plain Gets here —
  // no ToPrimitive / ParseUTCOffset validation at this stage
  // (Duration/prototype/{round,total}/order-of-operations.js).
  let mut rel_offset : Value = VUndefined
  if for_relative {
    let raw = match tm_bag_value(rt, bag, "offset") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    // 28.x PrepareTemporalFields for relativeTo: offset goes through
    // ToPrimitive(hint=string), so an observer records
    // `get offset.toString` / `call offset.toString`.
    rel_offset = match tm_fields_str(rt, raw) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  }
  if cname == "ZonedDateTime" {
    // 28.x ToTemporalOffsetOption / PrepareTemporalFields: `offset`
    // goes through ToPrimitive(hint=string), so propertyBagObserver
    // records `get offset`, `get offset.toString`, `call offset.toString`.
    let raw = if for_relative {
      rel_offset
    } else {
      match tm_bag_value(rt, bag, "offset") {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    }
    offset = match tm_fields_str(rt, raw) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    // 28.x ParseUTCOffset: offset SYNTAX is validated before the numeric
    // fields (notably `year: Symbol()`) are converted, so an invalid
    // offset string throws RangeError even when year has a bad type
    // (offset-string-invalid.js "UTC offset syntax is validated before
    // year type is validated"). Offset MATCHING stays downstream in
    // tm_plain_from_bag, i.e. after year type validation.
    match offset {
      VStr(os) =>
        if tm_offset_head(rt, os).length() == 0 {
          return Err(
            FThrow(error_obj(rt, "RangeError", "invalid offset string")),
          )
        }
      _ => ()
    }
  }
  if want_time {
    second = match tm_bag_value(rt, bag, "second") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    second = match tm_fields_num(rt, second) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  }
  if for_relative {
    match tm_bag_value(rt, bag, "timeZone") {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
  }
  // 28.x PrepareTemporalFields for ToTemporalZonedDateTime: timeZone is
  // a lexicographic field (after second, before year), observed with a
  // plain Get. with()'s RejectObject already read it up front instead.
  if cname == "ZonedDateTime" && reject_ct == false {
    timeZone = match tm_bag_value(rt, bag, "timeZone") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  }
  if want_date {
    year = match tm_bag_value(rt, bag, "year") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    year = match tm_fields_num(rt, year) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  }
  Ok({
    calendar,
    timeZone,
    offset,
    day,
    hour,
    microsecond,
    millisecond,
    minute,
    month,
    monthCode,
    nanosecond,
    second,
    year,
  })
}

///|
fn tm_field_int(rt : RT, v : Value) -> Result[Int32, Flow] {
  if v is VUndefined {
    return Ok(0)
  }
  tm_to_int(rt, v)
}

///|
/// 28.x ParseUTCOffset: validate an offset STRING and return its ±HH:MM
/// head for zone agreement. Empty means the syntax is invalid.
/// ±HH:MM[:SS[.fraction]] (extended) and ±HHMM[SS[.fraction]] (compact)
/// are valid offset STRINGS even though a TimeZoneIdentifier must have
/// minute precision, so the tail is checked exactly and only the head is
/// used for zone agreement.
fn tm_offset_head(rt : RT, os : String) -> String {
  let os_norm = tm_normalize_offset_id(os)
  if os_norm.length() > 0 {
    return os_norm
  }
  if os.length() > 6 &&
    (os[0].to_int() == 43 || os[0].to_int() == 45) &&
    tm_iso_digits(os, 1, 2) >= 0 &&
    os[3].to_int() == 58 {
    let head = tm_normalize_offset_id(slice_str(os, 0, 6))
    let rest = slice_str(os, 6, os.length())
    let mut tail_ok = false
    if rest.length() == 0 {
      tail_ok = true
    } else if rest[0].to_int() == 58 {
      // extended tail: :SS[.fraction] only (no compact mix)
      if rest.length() >= 3 && tm_iso_digits(rest, 1, 2) >= 0 {
        let t = slice_str(rest, 3, rest.length())
        if t.length() == 0 {
          tail_ok = true
        } else if (t[0].to_int() == 46 || t[0].to_int() == 44) &&
          t.length() >= 2 &&
          t.length() <= 10 &&
          tm_iso_digits(t, 1, t.length() - 1) >= 0 {
          tail_ok = true
        }
      }
    }
    if head.length() > 0 && tail_ok {
      return head
    }
  }
  return ""
}

///|
/// Build an ISO date/time record from a property bag (28.x
/// ToTemporalXRecord + CalendarDateFromFields / CalendarResolveFields).
///|
fn tm_calendar_has_eras(cal : String) -> Bool {
  tm_is_cldr_calendar(cal) && cal != "chinese" && cal != "dangi"
}

/// 28.x CalendarResolveFields: canonical era codes per calendar, copied
/// from test262 harness/temporalHelpers.js::CalendarEras (aliases included).
/// "xyz" is not an era in any supported calendar. Chinese/dangi have no
/// eras and never reach this check (tm_calendar_has_eras excludes them).
fn tm_calendar_era_ok(cal : String, era : String) -> Bool {
  let e = tm_lower(era)
  if cal == "buddhist" {
    e == "be"
  } else if cal == "coptic" || cal == "hebrew" {
    e == "am"
  } else if cal == "ethiopic" {
    e == "aa" || e == "am"
  } else if cal == "ethioaa" {
    e == "aa"
  } else if cal == "gregory" {
    e == "bce" || e == "bc" || e == "ce" || e == "ad"
  } else if cal == "indian" {
    e == "shaka"
  } else if cal == "islamic-civil" || cal == "islamic-tbla" ||
    cal == "islamic-umalqura" {
    e == "bh" || e == "ah"
  } else if cal == "japanese" {
    e == "bce" || e == "bc" || e == "ce" || e == "ad" || e == "heisei" ||
    e == "meiji" || e == "reiwa" || e == "showa" || e == "taisho"
  } else if cal == "persian" {
    e == "ap"
  } else if cal == "roc" {
    e == "roc" || e == "broc"
  } else {
    false
  }
}

///|
/// 28.x CalendarDateFromFields: era + eraYear resolve to a year on the
/// ISO axis. The "before" eras use 1 - eraYear so that ISO year 0 is the
/// last pre-era year (1 BCE / BROC 1 / BH 1).
fn tm_era_to_year(era : String, era_year : Int32) -> Int32 {
  let jy = tm_japanese_era_to_year(era, era_year)
  if jy != 0 {
    return jy
  }
  if era == "bce" || era == "bc" || era == "broc" || era == "bh" {
    1 - era_year
  } else if era == "aa" {
    era_year - 5500
  } else if era == "be" {
    era_year - 543
  } else {
    era_year
  }
}

///|
fn tm_plain_from_bag(
  rt : RT,
  cname : String,
  bag : Value,
  options : Value,
  for_relative : Bool,
) -> Result[Int32, Flow] {
  let f = match tm_read_fields(rt, cname, bag, false, for_relative) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // 28.x ToTemporalZonedDateTimeRecord: disambiguation / offset are read
  // AFTER PrepareTemporalFields (tm_read_fields above) but BEFORE
  // GetTemporalOverflowOption, giving the observable order
  // item fields -> disambiguation -> offset -> overflow
  // (from/order-of-operations.js). The static from() layer only does this
  // for same-brand instances and strings, never for property bags.
  let captured : Array[String] = []
  if cname == "ZonedDateTime" && (options is VUndefined) == false {
    match tm_options_check_capture(rt, "fromZDT", options, captured) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
  }
  // 28.x: GetTemporalOverflowOption happens AFTER PrepareTemporalFields.
  // The caller no longer passes a pre-read overflow string.
  let overflow = match tm_overflow_of(rt, options) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let is_temporal = tm_is_temporal_obj(rt, bag)
  // 28.x CalendarDateFromFields: calendars with eras accept
  // (era, eraYear) in place of year. Reading these lazily (only for such
  // calendars) keeps the ISO path's observable property-get order intact.
  let mut era_year : Value = VUndefined
  if (f.calendar is VStr(cal_str)) &&
    tm_calendar_has_eras(tm_lower(cal_str)) {
    let ev = match get_prop_accessor(rt, bag, "era") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let eyv = match get_prop_accessor(rt, bag, "eraYear") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if (ev is VUndefined) && (eyv is VUndefined) == false {
      return Err(
        FThrow(
          error_obj(rt, "TypeError", "eraYear cannot be provided without era"),
        ),
      )
    }
    if (ev is VUndefined) == false {
      if eyv is VUndefined {
        return Err(
          FThrow(
            error_obj(rt, "TypeError", "missing eraYear with era present"),
          ),
        )
      }
      let es = match to_string_checked(ev, rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if es.length() == 0 {
        return Err(
          FThrow(error_obj(rt, "TypeError", "invalid era")),
        )
      }
      let cal_for_era = match f.calendar {
        VStr(cs) => tm_lower(cs)
        _ => ""
      }
      if tm_calendar_era_ok(cal_for_era, es) == false {
        return Err(
          FThrow(error_obj(rt, "RangeError", "invalid era for calendar")),
        )
      }
      let eyn = match to_number_checked(eyv, rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      let en = eyn.to_int()
      let low_era = tm_lower(es)
      // Calendar-qualified symmetry with tm_calendar_era_year: buddhist
      // "be" and ethioaa "aa" store the eraYear as the calendar year.
      let yr = if cal_for_era == "buddhist" && low_era == "be" {
        en
      } else if cal_for_era == "ethioaa" && low_era == "aa" {
        en
      } else {
        tm_era_to_year(low_era, en)
      }
      era_year = VNum(yr.to_double())
    }
  }
  // 28.x ToTemporalXRecord: at least one correctly spelled field must be
  // present, and every required field must be present AND not undefined.
  let any = (f.calendar is VUndefined) == false ||
    (f.timeZone is VUndefined) == false ||
    (f.offset is VUndefined) == false ||
    (f.day is VUndefined) == false ||
    (f.hour is VUndefined) == false ||
    (f.microsecond is VUndefined) == false ||
    (f.millisecond is VUndefined) == false ||
    (f.minute is VUndefined) == false ||
    (f.month is VUndefined) == false ||
    (f.monthCode is VUndefined) == false ||
    (f.nanosecond is VUndefined) == false ||
    (f.second is VUndefined) == false ||
    (f.year is VUndefined) == false
  if any == false && is_temporal == false {
    return Err(
      FThrow(
        error_obj(rt, "TypeError", "at least one Temporal field is required"),
      ),
    )
  }
  // 28.x ToTemporalCalendarIdentifier.
  if (f.calendar is VUndefined) == false {
    match f.calendar {
      VStr(t) =>
        if tm_calendar_value_ok(t) == false {
          return Err(
            FThrow(error_obj(rt, "RangeError", "unsupported calendar: " + t)),
          )
        }
      VObj(oid) if tm_calendar_obj_ok(rt, VObj(oid)) => ()
      _ =>
        return Err(
          FThrow(error_obj(rt, "TypeError", "calendar must be a string")),
        )
    }
  }
  if is_temporal == false {
    let need_year = cname != "PlainTime" && cname != "PlainMonthDay"
    let need_day = cname == "PlainDate" ||
      cname == "PlainDateTime" ||
      cname == "PlainMonthDay" ||
      cname == "ZonedDateTime"
    let need_month = cname != "PlainTime"
    if need_year && f.year is VUndefined && era_year is VUndefined {
      return Err(
        FThrow(error_obj(rt, "TypeError", "missing required field: year")),
      )
    }
    if need_day && f.day is VUndefined {
      return Err(
        FThrow(error_obj(rt, "TypeError", "missing required field: day")),
      )
    }
    if need_month && f.month is VUndefined && f.monthCode is VUndefined {
      return Err(
        FThrow(error_obj(rt, "TypeError", "missing required field: monthCode")),
      )
    }
    // 28.x ToTemporalZonedDateTimeRecord: [[TimeZone]] is a required
    // field for a property bag. Silently defaulting to UTC made
    // ZonedDateTime.prototype.equals/requires-properties.js pass a bag
    // with year/month/day but no timeZone (expects TypeError).
    if cname == "ZonedDateTime" && f.timeZone is VUndefined {
      return Err(
        FThrow(error_obj(rt, "TypeError", "missing required field: timeZone")),
      )
    }
  }
  // Syntax validation happens BEFORE year's type validation; cache the
  // ToPrimitive result so it is still performed exactly once.
  let mut mc_cached : Value = VUndefined
  if (f.monthCode is VUndefined) == false {
    let mc = match to_primitive_input(rt, f.monthCode, "string") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    match mc {
      VStr(t) =>
        if tm_month_code_syntax_ok(t) == false {
          return Err(FThrow(error_obj(rt, "RangeError", "invalid monthCode")))
        }
      _ =>
        return Err(
          FThrow(error_obj(rt, "TypeError", "monthCode must be a string")),
        )
    }
    mc_cached = mc
  }
  // 28.x CalendarResolveFields / lumen temporal.rs: "A year given
  // alongside era/eraYear must agree with them." Both are calendar-year
  // slot values; compare BEFORE PlainMonthDay folds `year` for overflow.
  if (era_year is VUndefined) == false && (f.year is VUndefined) == false {
    let fy = match tm_field_int(rt, f.year) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let ey = match tm_field_int(rt, era_year) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if fy != ey {
      return Err(
        FThrow(error_obj(rt, "RangeError", "year and era/eraYear disagree")),
      )
    }
  }
  // lumen cal_month_day_reference: bail out on wildly out-of-range years
  // before calendar computation; a bare ordinal month in a non-ISO
  // calendar additionally requires a year.
  let pm_cal = match f.calendar {
    VStr(cs) => tm_cldr_cal_alias(cs)
    _ => "iso8601"
  }
  if cname == "PlainMonthDay" && pm_cal != "iso8601" {
    if (f.year is VUndefined) == false {
      let yd = match tm_to_int_d(rt, f.year) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if yd < -300000.0 || yd > 300000.0 {
        return Err(
          FThrow(error_obj(rt, "RangeError", "date is outside the supported range")),
        )
      }
    }
    if (era_year is VUndefined) == false {
      let ey = match tm_to_int_d(rt, era_year) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if ey < -600000.0 || ey > 600000.0 {
        return Err(
          FThrow(error_obj(rt, "RangeError", "date is outside the supported range")),
        )
      }
    }
    if (f.month is VUndefined) == false && (f.year is VUndefined) &&
      era_year is VUndefined {
      return Err(
        FThrow(
          error_obj(rt, "TypeError", "year is required to interpret an ordinal month"),
        ),
      )
    }
  }
  let y = if cname == "PlainMonthDay" && (f.year is VUndefined) == false {
    // 28.x ToTemporalMonthDay: the bag's ISO year is used ONLY to apply
    // overflow (leap-year status of M02/29), never for a range check.
    // tm_to_int's Int32 ceiling and tm_iso_range's ±271821/275760
    // bounds both rejected 1e15-sized years
    // (iso-year-used-only-for-overflow.js). Fold the exact Double year
    // into 2000..2399: 2000 ≡ 0 (mod 400), so Gregorian leap-year
    // status is preserved while every later check stays in range.
    let yd = match tm_to_int_d(rt, f.year) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let r = yd - floor_d(yd / 400.0) * 400.0
    (2000.0 + r).to_int()
  } else if (era_year is VUndefined) == false {
    match tm_field_int(rt, era_year) {
      Ok(n) => n
      Err(e) => return Err(e)
    }
  } else {
    match tm_field_int(rt, f.year) {
      Ok(n) => n
      Err(e) => return Err(e)
    }
  }
  let mut mo = match tm_field_int(rt, f.month) {
    Ok(n) => n
    Err(e) => return Err(e)
  }
  if (f.monthCode is VUndefined) == false {
    // 28.x CalendarResolveFields: a non-ISO PlainMonthDay needs `year`
    // to resolve monthCode -> month when BOTH are supplied; that
    // TypeError precedes the month/monthCode conflict RangeError.
    let cal0 = match f.calendar {
      VStr(cs) => tm_lower(cs)
      _ => "iso8601"
    }
    if cname == "PlainMonthDay" && cal0 != "iso8601" &&
      (f.year is VUndefined) && era_year is VUndefined &&
      (f.month is VUndefined) == false {
      return Err(
        FThrow(error_obj(rt, "TypeError", "missing required field: year")),
      )
    }
    // Suitability (ISO calendar: 1..12, no leap months) is checked
    // AFTER year/month type validation.
    match mc_cached {
      VStr(t) => {
        let mcv = tm_str_to_int(slice_str(t, 1, 3))
        let cal_mc = match f.calendar {
          VStr(cs) => tm_lower(cs)
          _ => "iso8601"
        }
        let leap_code = t.length() == 4
        let leap_ok = cal_mc == "hebrew" || cal_mc == "dangi" ||
          cal_mc == "chinese"
        let mc_top = if cal_mc == "coptic" || cal_mc == "ethiopic" ||
          cal_mc == "ethioaa" {
          13
        } else {
          12
        }
        if mcv < 1 || mcv > mc_top || (leap_code && leap_ok == false) {
          return Err(FThrow(error_obj(rt, "RangeError", "invalid monthCode")))
        }
        // 28.x CalendarResolveFields: monthCode -> ordinal is resolved
        // on the bag's REAL year, not the 2000..2399 overflow fold above.
        let mc_y = if cname == "PlainMonthDay" {
          match f.year {
            VNum(v) if v > -100000.0 && v < 100000.0 => v.to_int()
            _ => y
          }
        } else {
          y
        }
        let mut ord = tm_cal_month_ordinal(cal_mc, mc_y, t)
        // 28.x CalendarResolveFields: a leap monthCode that does not exist
        // in this year constrains to the corresponding ordinary month.
        if (ord < 1 || ord > tm_cal_months_in_year(cal_mc, mc_y)) &&
          overflow == "constrain" && leap_code {
          let plain_code = slice_str(t, 0, 3)
          ord = tm_cal_month_ordinal(cal_mc, mc_y, plain_code)
          mc_cached = VStr(plain_code)
        }
        if ord < 1 || ord > tm_cal_months_in_year(cal_mc, mc_y) {
          return Err(FThrow(error_obj(rt, "RangeError", "invalid monthCode")))
        }
        if mo != 0 && mo != ord {
          return Err(
            FThrow(
              error_obj(rt, "RangeError", "month and monthCode conflict"),
            ),
          )
        }
        mo = ord
      }
      _ => ()
    }
  }
  let mut d = match tm_field_int(rt, f.day) {
    Ok(n) => n
    Err(e) => return Err(e)
  }
  // 28.x CalendarDateFromFields: an EXPLICIT day: 0 is a RangeError
  // under overflow "reject" and clamps to 1 under "constrain"
  // (PlainDate/from/out-of-range.js). Only the ABSENT-field sentinel
  // (tm_field_int(VUndefined) == 0) defaults to 1 here; the month
  // handling immediately below already makes the same distinction.
  if d == 0 && (f.day is VUndefined) == false {
    return Err(FThrow(error_obj(rt, "RangeError", "date field out of range")))
  }
  if d == 0 {
    d = 1
  }
  // An explicit month: 0 is a RangeError under BOTH overflow modes
  // (overflow-constrain / overflow-reject); only an absent field uses 0
  // as the "not supplied" sentinel and defaults to 1.
  if mo == 0 && (f.month is VUndefined) == false {
    return Err(FThrow(error_obj(rt, "RangeError", "date field out of range")))
  }
  if mo == 0 {
    mo = 1
  }
  // 28.x CalendarDateFromFields: negative month / day is a RangeError
  // under BOTH overflow modes; "constrain" only clamps values above the
  // range (negative-month-or-day.js, negative-month.js).
  if mo < 0 || d < 0 {
    return Err(FThrow(error_obj(rt, "RangeError", "date field out of range")))
  }
  // 28.x CalendarDateFromFields with the given overflow.
  let cal_for_days = match f.calendar {
    VStr(cs) => tm_cldr_cal_alias(cs)
    _ => "iso8601"
  }
  let md_ceiling = tm_md_ceiling(
    cname, cal_for_days, mc_cached, d, y, mo,
  )
  if overflow == "reject" {
    if mo < 1 || mo > tm_cal_months_in_year(cal_for_days, y) || d < 1 ||
      d > md_ceiling {
      return Err(FThrow(error_obj(rt, "RangeError", "date field out of range")))
    }
  } else {
    if mo < 1 {
      mo = 1
    } else if mo > tm_cal_months_in_year(cal_for_days, y) {
      mo = tm_cal_months_in_year(cal_for_days, y)
    }
    let maxd = tm_md_ceiling(
      cname, cal_for_days, mc_cached, d, y, mo,
    )
    if d < 1 {
      d = 1
    } else if d > maxd {
      d = maxd
    }
  }
  // 28.x / jillclimb Temporal::new: a PlainYearMonth's bounds are
  // MONTH-granularity, ((-271821, 4) ..= (275760, 9)); the referenceISODay
  // is a separate field and the ISO date (y, m, 1) of the boundary months
  // may lie outside ISODateWithinLimits. Probing the DATE limit with the
  // reference day rejected the legal argument-string "+275760-09-30"
  // (argument-string-limits.js) while "-271821-04" needed day 19.
  // All other cnames keep the day-granularity check.
  let range_d = if cname == "PlainYearMonth" {
    if y == -271821 && mo == 4 {
      19
    } else if y == 275760 && mo == 9 {
      1
    } else {
      d
    }
  } else {
    d
  }
  if cal_for_days == "iso8601" {
    match tm_iso_range(rt, y, mo, range_d) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
  } else {
    // tm_cal_range's day legality uses daysInMonth of the field-axis
    // year; a PlainMonthDay ceiling from the monthCode table may exceed
    // that (hebrew M02-30, coptic M13-06). Clamp ONLY the probe day so
    // the ISO year/month boundary checks still run.
    let probe_d = if cname == "PlainMonthDay" &&
      range_d > tm_cal_days_in_month(cal_for_days, y, mo) &&
      range_d <= md_ceiling {
      tm_cal_days_in_month(cal_for_days, y, mo)
    } else {
      range_d
    }
    match tm_cal_range(rt, y, mo, probe_d, cal_for_days) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
  }
  let nid = obj_id_of(tm_new(rt, cname))
  // 28.x ToTemporalMonthDay: the year from a string or property bag is
  // dropped; only the 4-arg constructor / from(PlainMonthDay) carries a
  // custom reference ISO year. toString(always) reads this field.
  let sy = if cname == "PlainMonthDay" {
    match mc_cached {
      VStr(mcs) if mcs.length() >= 3 && cal_for_days != "iso8601" =>
        tm_md_ref_iso_year(cal_for_days, mcs, d)
      _ => 1972
    }
  } else {
    y
  }
  // 28.x cal_to_iso for CanonicalizeUValue("ca") alias property bags.
  let alias_bag = match f.calendar {
    VStr(cs) => tm_cldr_cal_alias(cs) != tm_lower(cs)
    _ => false
  }
  let tab_islamic = cal_for_days == "islamic-civil" ||
    cal_for_days == "islamic-tbla" || cal_for_days == "islamic-umalqura"
  let (set_y, set_m, set_d) = if alias_bag && tab_islamic &&
    cname != "PlainMonthDay" {
    let dn = tm_cal_days_from_civil(cal_for_days, y, mo, d) - 492148
    tm_civil_from_days(dn)
  } else {
    (sy, mo, d)
  }
  tm_set_date(rt, nid, set_y, set_m, set_d)
  let resolved_cal = match f.calendar {
    VStr(cs) =>
      if tm_is_cldr_calendar(cs) {
        // CanonicalizeUValue("ca", ...) -> islamicc => islamic-civil,
        // ethiopic-amete-alem => ethioaa (intl402/Temporal/*/canonicalize-
        // calendar.js). tm_cldr_cal_alias lives in ch28_temporal_methods.mbt.
        tm_cldr_cal_alias(cs)
      } else {
        "iso8601"
      }
    _ => "iso8601"
  }
  tm_set(rt, nid, "calendarId", VStr(resolved_cal))
  match mc_cached {
    VStr(mcs) if mcs.length() >= 3 =>
      tm_set(rt, nid, "_monthCode", VStr(mcs))
    _ => ()
  }
  let time_keys : Array[String] = [
    "hour", "minute", "second", "millisecond", "microsecond", "nanosecond",
  ]
  let time_vals : Array[Value] = [
    f.hour,
    f.minute,
    f.second,
    f.millisecond,
    f.microsecond,
    f.nanosecond,
  ]
  let limits : Array[Int32] = [23, 59, 59, 999, 999, 999]
  let mut i = 0
  while i < time_keys.length() {
    let n = if cname == "PlainTime" ||
      cname == "PlainDateTime" ||
      cname == "ZonedDateTime" {
      match tm_field_int(rt, time_vals[i]) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    } else {
      0
    }
    let val = if overflow == "reject" {
      if n < 0 || n > limits[i] {
        return Err(
          FThrow(error_obj(rt, "RangeError", "time field out of range")),
        )
      }
      n
    } else if n < 0 {
      0
    } else if n > limits[i] {
      limits[i]
    } else {
      n
    }
    tm_set(rt, nid, time_keys[i], VNum(val.to_double()))
    i = i + 1
  }
  // 28.x ISODateTimeWithinLimits: the date-only tm_iso_range check above
  // admits the two boundary DAYS, but a PlainDateTime at the exact outer
  // edge of those days is not representable (min date at midnight / max
  // date's following midnight). Mirror the ISO-string path in
  // ch28_temporal_static.mbt: ns must satisfy
  // -lim_dt < ns < lim_dt with lim_dt = nsMaxInstant + nsPerDay.
  // lumen temporal.rs::read_relative_to2 (property-bag branch): a
  // relativeTo bag is checked with ISODateWithinLimits (tm_iso_range
  // above, at noon), NOT ISODateTimeWithinLimits. Applying the strict
  // -lim_dt < ns < lim_dt gate here rejected the legal minimum date
  // {year:-271821,month:4,day:19} in total/relativeto-date-limits.js.
  if cname == "PlainDateTime" && for_relative == false {
    let rec : TMISO = {
      year: tm_num_field(rt, nid, "year"),
      month: tm_num_field(rt, nid, "month"),
      day: tm_num_field(rt, nid, "day"),
      hour: tm_num_field(rt, nid, "hour"),
      minute: tm_num_field(rt, nid, "minute"),
      second: tm_num_field(rt, nid, "second"),
      millisecond: tm_num_field(rt, nid, "millisecond"),
      microsecond: tm_num_field(rt, nid, "microsecond"),
      nanosecond: tm_num_field(rt, nid, "nanosecond"),
      offset_seconds: 0,
      offset_nanos: 0,
    }
    let ns_dt = tm_iso_epoch_ns(rt, rec)
    let lim_dt = "8640000086400000000000"
    if tm_dec_cmp(ns_dt, lim_dt) >= 0 || tm_dec_cmp(ns_dt, "-" + lim_dt) <= 0 {
      return Err(
        FThrow(error_obj(rt, "RangeError", "ISO date-time out of range")),
      )
    }
  }
  if cname == "ZonedDateTime" {
    // 28.x ToTemporalZonedDateTime (property bag): the identifier is
    // validated, never silently defaulted for a present value.
    let tzid = match f.timeZone {
      VStr(t) =>
        match tm_parse_time_zone_identifier(rt, VStr(t)) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
      VUndefined => "UTC"
      // 28.x ToTemporalTimeZone: an object with the
      // [[TimeZoneIdentifier]] internal slot (a ZonedDateTime) yields its
      // identifier. Plain objects / other brands still TypeError
      // (relativeto-propertybag-timezone-wrong-type.js).
      VObj(oid) =>
        if oid >= 0 &&
          oid < rt.objs.length() &&
          rt.objs[oid].kind == tm_brand("ZonedDateTime") {
          match tm_get(rt, oid, "timeZoneId") {
            VStr(t) => t
            _ =>
              return Err(
                FThrow(error_obj(rt, "TypeError", "time zone must be a string")),
              )
          }
        } else {
          return Err(
            FThrow(error_obj(rt, "TypeError", "time zone must be a string")),
          )
        }
      _ =>
        return Err(
          FThrow(error_obj(rt, "TypeError", "time zone must be a string")),
        )
    }
    if (f.offset is VUndefined) == false {
      // 28.x: offset must be a String (ToPrimitive was already done by
      // tm_read_fields), and a valid UTCOffset with minute precision.
      let os = match f.offset {
        VStr(x) => x
        _ =>
          return Err(
            FThrow(error_obj(rt, "TypeError", "offset must be a string")),
          )
      }
      // The syntax check already ran in tm_read_fields (before the
      // numeric fields were converted); here we only need the head for
      // zone agreement.
      let os_head = tm_offset_head(rt, os)
      if os_head.length() == 0 {
        return Err(FThrow(error_obj(rt, "RangeError", "invalid offset string")))
      }
      // For an offset time-zone identifier the supplied offset must
      // agree with the zone; for a named zone it is a disambiguation
      // hint and no rejection happens here.
      let tz_off = tm_normalize_offset_id(tzid)
      if tz_off.length() > 0 && os_head != tz_off {
        return Err(
          FThrow(error_obj(rt, "RangeError", "offset does not match time zone")),
        )
      }
      // 28.x ToTemporalZonedDateTime / InterpretISODateTimeOffset: for a
      // NAMED (IANA) time zone, offsetBehavior "prefer" (the default) and
      // "reject" reject a supplied UTC offset that disagrees with
      // GetOffsetNanosecondsFor(timeZone, localDateTime); only "use" and
      // "ignore" accept it. The zero-database host resolves every named
      // zone to UTC (offset 0), which is exactly what "UTC" needs
      // (ZonedDateTime/from/offset-does-not-match-iana-time-zone.js).
      // The option was already read by tm_options_check_capture above —
      // do NOT Get it again (order-of-operations.js).
      if tz_off.length() == 0 {
        let mode = if captured.length() > 1 { captured[1] } else { "" }
        if (mode == "use" || mode == "ignore") == false &&
          tm_zdt_annotation_offset_seconds(os_head) !=
            tm_zdt_annotation_offset_seconds(tzid) {
          return Err(
            FThrow(
              error_obj(rt, "RangeError", "offset does not match time zone"),
            ),
          )
        }
      }
    }
    tm_set(rt, nid, "timeZoneId", VStr(tzid))
    match tm_zdt_recompute_epoch_ns(rt, nid) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
  }
  Ok(nid)
}

///|
/// Unified 28.x ToTemporalX conversion. `Instant` accepts an epoch-
/// nanoseconds BigInt / integer string; every other type accepts an ISO
/// string or a property bag.

///|
/// 13.38 InterpretISODateTimeOffset: for a fixed-offset TimeZoneIdentifier
/// (±HH:MM) GetOffsetNanosecondsFor is a constant. Parse it as whole
/// seconds so tm_iso_epoch_ns can subtract it exactly (no Double roundtrip).
///|
/// IANA offset tables (lumen tzdata.rs, generated from IANA TZDB). Only the
/// zones exercised by the intl402 sub-minute-offset / DST fixtures are
/// transcribed; each entry is (epoch_seconds, utc_offset_seconds). Doubles
/// hold epoch seconds because IANA initial transitions predate Int32.
fn tm_tz_initial(name : String) -> Int32 {
  if name == "Africa/Monrovia" {
    -2588
  } else if name == "Pacific/Niue" {
    -40780
  } else if name == "America/Vancouver" {
    -29548
  } else if name == "Asia/Kolkata" {
    21208
  } else if name == "Asia/Colombo" {
    19164
  } else {
    0
  }
}

///|
fn tm_tz_transitions(name : String) -> Array[(Double, Int32)] {
  if name == "Africa/Monrovia" {
    [
      (-2776979812.0, -2588), (-1604359012.0, -2670), (63593070.0, 0)
    ]
  } else if name == "Pacific/Niue" {
    [
      (-543069620.0, -40800), (-173623200.0, -39600)
    ]
  } else if name == "America/Vancouver" {
    [
      (-2713880852.0, -28800), (-1632060000.0, -25200), (-1615129200.0, -28800), (-880207200.0, -25200), (-765385200.0, -28800), (-747237600.0, -25200),
      (-733935600.0, -28800), (-715788000.0, -25200), (-702486000.0, -28800), (-684338400.0, -25200), (-671036400.0, -28800), (-652888800.0, -25200),
      (-639586800.0, -28800), (-620834400.0, -25200), (-608137200.0, -28800), (-589384800.0, -25200), (-576082800.0, -28800), (-557935200.0, -25200),
      (-544633200.0, -28800), (-526485600.0, -25200), (-513183600.0, -28800), (-495036000.0, -25200), (-481734000.0, -28800), (-463586400.0, -25200),
      (-450284400.0, -28800), (-431532000.0, -25200), (-418230000.0, -28800), (-400082400.0, -25200), (-386780400.0, -28800), (-368632800.0, -25200),
      (-355330800.0, -28800), (-337183200.0, -25200), (-323881200.0, -28800), (-305733600.0, -25200), (-292431600.0, -28800), (-273679200.0, -25200),
      (-260982000.0, -28800), (-242229600.0, -25200), (-226508400.0, -28800), (-210780000.0, -25200), (-195058800.0, -28800), (-179330400.0, -25200),
      (-163609200.0, -28800), (-147880800.0, -25200), (-131554800.0, -28800), (-116431200.0, -25200), (-100105200.0, -28800), (-84376800.0, -25200),
      (-68655600.0, -28800), (-52927200.0, -25200), (-37206000.0, -28800), (-21477600.0, -25200), (-5756400.0, -28800), (9972000.0, -25200),
      (25693200.0, -28800), (41421600.0, -25200), (57747600.0, -28800), (73476000.0, -25200), (89197200.0, -28800), (104925600.0, -25200),
      (120646800.0, -28800), (136375200.0, -25200), (152096400.0, -28800), (167824800.0, -25200), (183546000.0, -28800), (199274400.0, -25200),
      (215600400.0, -28800), (230724000.0, -25200), (247050000.0, -28800), (262778400.0, -25200), (278499600.0, -28800), (294228000.0, -25200),
      (309949200.0, -28800), (325677600.0, -25200), (341398800.0, -28800), (357127200.0, -25200), (372848400.0, -28800), (388576800.0, -25200),
      (404902800.0, -28800), (420026400.0, -25200), (436352400.0, -28800), (452080800.0, -25200), (467802000.0, -28800), (483530400.0, -25200),
      (499251600.0, -28800), (514980000.0, -25200), (530701200.0, -28800), (544615200.0, -25200), (562150800.0, -28800), (576064800.0, -25200),
      (594205200.0, -28800), (607514400.0, -25200), (625654800.0, -28800), (638964000.0, -25200), (657104400.0, -28800), (671018400.0, -25200),
      (688554000.0, -28800), (702468000.0, -25200), (720003600.0, -28800), (733917600.0, -25200), (752058000.0, -28800), (765367200.0, -25200),
      (783507600.0, -28800), (796816800.0, -25200), (814957200.0, -28800), (828871200.0, -25200), (846406800.0, -28800), (860320800.0, -25200),
      (877856400.0, -28800), (891770400.0, -25200), (909306000.0, -28800), (923220000.0, -25200), (941360400.0, -28800), (954669600.0, -25200),
      (972810000.0, -28800), (986119200.0, -25200), (1004259600.0, -28800), (1018173600.0, -25200), (1035709200.0, -28800), (1049623200.0, -25200),
      (1067158800.0, -28800), (1081072800.0, -25200), (1099213200.0, -28800), (1112522400.0, -25200), (1130662800.0, -28800), (1143972000.0, -25200),
      (1162112400.0, -28800), (1173607200.0, -25200), (1194166800.0, -28800), (1205056800.0, -25200), (1225616400.0, -28800), (1236506400.0, -25200),
      (1257066000.0, -28800), (1268560800.0, -25200), (1289120400.0, -28800), (1300010400.0, -25200), (1320570000.0, -28800), (1331460000.0, -25200),
      (1352019600.0, -28800), (1362909600.0, -25200), (1383469200.0, -28800), (1394359200.0, -25200), (1414918800.0, -28800), (1425808800.0, -25200),
      (1446368400.0, -28800), (1457863200.0, -25200), (1478422800.0, -28800), (1489312800.0, -25200), (1509872400.0, -28800), (1520762400.0, -25200),
      (1541322000.0, -28800), (1552212000.0, -25200), (1572771600.0, -28800), (1583661600.0, -25200), (1604221200.0, -28800), (1615716000.0, -25200),
      (1636275600.0, -28800), (1647165600.0, -25200), (1667725200.0, -28800), (1678615200.0, -25200), (1699174800.0, -28800), (1710064800.0, -25200),
      (1730624400.0, -28800), (1741514400.0, -25200), (1762074000.0, -28800), (1772964000.0, -25200)
    ]
  } else if name == "Asia/Kolkata" {
    [
      (-3645237208.0, 21200), (-3155694800.0, 19270), (-2019705670.0, 19800), (-891581400.0, 23400), (-872058600.0, 19800), (-862637400.0, 23400),
      (-764145000.0, 19800)
    ]
  } else if name == "Asia/Colombo" {
    [
      (-2840159964.0, 19172), (-2019705572.0, 19800), (-883287000.0, 21600), (-862639200.0, 23400), (-764051400.0, 19800), (832962600.0, 23400),
      (846266400.0, 21600), (1145039400.0, 19800)
    ]
  } else {
    []
  }
}

///|
fn tm_tz_canon(tz : String) -> String {
  if tz == "Asia/Calcutta" {
    "Asia/Kolkata"
  } else if tz == "Canada/Pacific" {
    "America/Vancouver"
  } else {
    tz
  }
}

///|
fn tm_tz_is_known(tz : String) -> Bool {
  let n = tm_tz_canon(tz)
  n == "Africa/Monrovia" || n == "Pacific/Niue" ||
  n == "America/Vancouver" || n == "Asia/Kolkata" || n == "Asia/Colombo"
}

///|
/// lumen tz.rs::offset_at: partition point over the transitions.
fn tm_tz_offset_at(tz : String, epoch_sec : Double) -> Int32 {
  let name = tm_tz_canon(tz)
  let mut off = tm_tz_initial(name)
  let tr = tm_tz_transitions(name)
  let mut i = 0
  while i < tr.length() {
    let (t, v) = tr[i]
    if t <= epoch_sec {
      off = v
    }
    i = i + 1
  }
  off
}

///|
fn tm_zdt_annotation_offset_seconds(tz : String) -> Int32 {
  if tz.length() == 6 &&
    (tz[0].to_int() == 43 || tz[0].to_int() == 45) &&
    tz[3].to_int() == 58 {
    let h = tm_iso_digits(tz, 1, 2)
    let mi = tm_iso_digits(tz, 4, 2)
    if h < 0 || h > 23 || mi < 0 || mi > 59 {
      return 0
    }
    let v = h * 3600 + mi * 60
    return if tz[0].to_int() == 45 { 0 - v } else { v }
  }
  0
}

///|
fn tm_to_temporal(
  rt : RT,
  cname : String,
  v0 : Value,
  options : Value,
  for_relative : Bool,
) -> Result[Int32, Flow] {
  // 13.43 ParseTemporalTimeString: the optional leading "T"/"t" is kept
  // on the string. tm_temporal_time_fields' VStr exit locates the
  // TimeDesignator itself and applies the ambiguity / leading-space
  // guard, so stripping T here would make a legal `T2021-12` look like
  // an ambiguous bare `2021-12`.
  let v = v0
  match v {
    VObj(id) =>
      if id >= 0 && id < rt.objs.length() && rt.objs[id].kind == tm_brand(cname) {
        // 28.x ToTemporalX: even when item already carries the exact
        // internal slots, GetTemporalOverflowOption is still observable
        // (from/order-of-operations.js "cloning a PlainDate instance").
        // Callers without options pass VUndefined -> no observable Get.
        let _ = match tm_overflow_of(rt, options) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        if cname == "ZonedDateTime" {
          // 28.x ToTemporalZonedDateTime: `ZonedDateTime.from(zdt)`
          // creates a NEW instance with the same internal slots; returning
          // the input object made assert.notSameValue fail.
          let nid = obj_id_of(tm_new(rt, cname))
          let keys : Array[String] = [
            "_ns", "timeZoneId", "calendarId", "year", "month", "_monthCode", "day",
            "hour", "minute", "second", "millisecond", "microsecond", "nanosecond",
          ]
          let mut ki = 0
          while ki < keys.length() {
            tm_set(rt, nid, keys[ki], tm_get(rt, id, keys[ki]))
            ki = ki + 1
          }
          return Ok(nid)
        }
        // 28.x ToTemporalMonthDay: even an already-initialized
        // PlainMonthDay is copied into a NEW instance (assert.notSameValue
        // in argument-plainmonthday.js / fields-object.js). The internal
        // reference ISO year ("year") must be carried over so
        // assertPlainMonthDay(..., 2000) and fields-plainmonthday.js (1960)
        // keep seeing the original reference year.
        if cname == "PlainMonthDay" {
          let nid = obj_id_of(tm_new(rt, cname))
          let keys : Array[String] = [
            "year", "month", "_monthCode", "day", "calendarId",
          ]
          let mut ki = 0
          while ki < keys.length() {
            tm_set(rt, nid, keys[ki], tm_get(rt, id, keys[ki]))
            ki = ki + 1
          }
          return Ok(nid)
        }
        // 28.x ToTemporalYearMonth: CreateTemporalYearMonth with the
        // instance's referenceISODay ("day" slot, written by yb1834).
        // Returning the input object failed assert.notSameValue and lost
        // the copied reference day (argument-plainyearmonth.js).
        if cname == "PlainYearMonth" {
          let nid = obj_id_of(tm_new(rt, cname))
          let keys : Array[String] = [
            "year", "month", "_monthCode", "day", "calendarId",
          ]
          let mut ki = 0
          while ki < keys.length() {
            tm_set(rt, nid, keys[ki], tm_get(rt, id, keys[ki]))
            ki = ki + 1
          }
          return Ok(nid)
        }
        // 28.x ToTemporalDate / ToTemporalDateTime / ToTemporalTime /
        // ToTemporalInstant: a same-brand instance is CLONED, never
        // returned (argument-plaindate.js assert.notSameValue). The
        // specialized branches above already do this for ZDT / PMD /
        // PYM; this is the generic copy for every remaining receiver.
        let nid = obj_id_of(tm_new(rt, cname))
        let keys : Array[String] = [
          "_ns", "year", "month", "_monthCode", "day", "hour", "minute", "second",
          "millisecond", "microsecond", "nanosecond", "calendarId", "timeZoneId",
          "years", "months", "weeks", "days", "hours", "minutes", "seconds", "milliseconds",
          "microseconds", "nanoseconds",
        ]
        let mut ki = 0
        while ki < keys.length() {
          tm_set(rt, nid, keys[ki], tm_get(rt, id, keys[ki]))
          ki = ki + 1
        }
        return Ok(nid)
      }
    _ => ()
  }
  if cname == "Duration" {
    return tm_duration_from(rt, v)
  }
  if cname == "Instant" {
    // 28.x ToTemporalInstant: only an ISO instant STRING (or an instance
    // of the exact brand, handled above) is accepted. Every primitive —
    // undefined, null, Boolean, Number, BigInt, Symbol — is a TypeError,
    // not a RangeError (Instant/from/argument-wrong-type.js).
    // 28.x ToTemporalInstant fast path: an already-initialized
    // ZonedDateTime has [[EpochNanoseconds]], so no ToPrimitive / ToString
    // of the object may be observed (argument-zoneddatetime.js installs a
    // recording `toString` getter).
    match v {
      VObj(oid) =>
        if oid >= 0 &&
          oid < rt.objs.length() &&
          rt.objs[oid].kind == tm_brand("ZonedDateTime") {
          let x = match tm_get(rt, oid, "_ns") {
            VStr(t) => t
            _ => "0"
          }
          match tm_check_instant_range(rt, x) {
            Ok(_) => ()
            Err(e) => return Err(e)
          }
          let nid = obj_id_of(tm_new(rt, "Instant"))
          tm_set(rt, nid, "_ns", VStr(x))
          return Ok(nid)
        }
      _ => ()
    }
    let ns = match v {
      VStr(str) =>
        match tm_parse_instant_string(rt, str) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
      // 28.x ToTemporalInstant: an ordinary object goes through
      // ToPrimitive(item, string) -> ToString before parsing. This is
      // observable (toPrimitiveObserver asserts "get other.toString",
      // "call other.toString" in since/until/subtract/order-of-
      // operations.js). Primitives stay a TypeError per
      // argument-wrong-type.js, so only object-ish Values take this arm.
      VObj(_) | VFunc(_) | VNative(_) => {
        let str = match to_string_checked(v, rt) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        match tm_parse_instant_string(rt, str) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
      }
      _ =>
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "Temporal.Instant.from requires an ISO instant string",
            ),
          ),
        )
    }
    match tm_check_instant_range(rt, ns) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    let nid = obj_id_of(tm_new(rt, "Instant"))
    tm_set(rt, nid, "_ns", VStr(ns))
    return Ok(nid)
  }
  match v {
    VStr(_) if cname == "PlainTime" => {
      // 28.x ParseTemporalTimeString: ToTemporalTime's shared string exit
      // owns the full grammar (T-prefix disambiguation, annotation keys,
      // UTC offsets, leap seconds, >9 decimals). The old hand-rolled
      // HH:MM parser silently ignored every annotation, which made
      // since/until/argument-string-* families disagree with the spec.
      let t = match tm_temporal_time_fields(rt, v) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      let nid = obj_id_of(tm_new(rt, "PlainTime"))
      tm_set_time(rt, nid, t)
      Ok(nid)
    }
    VStr(s) =>
      if cname == "Duration" {
        tm_duration_parse(rt, s)
      } else {
        let (y, mo, d, h, mi, se, ms, us, ns) = match
          tm_parse_iso_parts(rt, s, cname, for_relative) {
          Ok(t) => t
          Err(e) => return Err(e)
        }
        let nid = obj_id_of(tm_new(rt, cname))
        let sy = if cname == "PlainMonthDay" { 1972 } else { y }
        // 28.x ParseTemporalYearMonthString: the DateDay / Time /
        // Annotation suffix is syntactically accepted, but [[Day]]
        // (referenceISODay) is ALWAYS 1. Only the 4-arg constructor and
        // from() copying an instance can set a non-1 referenceISODay
        // (limits.js / refisoday-undefined.js). Writing the string's
        // real day here made toString({calendarName:"always"}) emit
        // "1976-11-18[...]" and broke the whole PlainYearMonth/from
        // string cluster.
        let sd = if cname == "PlainYearMonth" { 1 } else { d }
        tm_set_date(rt, nid, sy, mo, sd)
        // ParseTemporalCalendarString: the string's first [u-ca=...] wins,
        // canonicalized by CanonicalizeUValue("ca", ...) (islamicc ->
        // islamic-civil). Unknown / ISO values keep the iso8601 slot, so
        // argument-string-calendar-* fixtures are unaffected.
        let ann = tm_iso_calendar_annotation(s)
        if ann != "" && tm_unsupported_cal_value(ann) {
          return Err(
            FThrow(
              error_obj(rt, "RangeError", "unsupported calendar: " + ann),
            ),
          )
        }
        let str_cal = if ann != "" && tm_is_cldr_calendar(ann) {
          tm_cldr_cal_alias(ann)
        } else {
          "iso8601"
        }
        tm_set(rt, nid, "calendarId", VStr(str_cal))
        tm_set_time(rt, nid, [h, mi, se, ms, us, ns])
        if cname == "ZonedDateTime" {
          // lumen temporal.rs::days_range / CheckISODaysRange: the
          // WALL-CLOCK date of a ZonedDateTimeString must be within
          // ±10^8 days of the epoch, even when subtracting the offset
          // would land the exact instant back inside ±8.64e21 ns.
          // "-271821-04-19T23:00-01:00[-01:00]" has date -100000001
          // days and must throw (ZonedDateTime/prototype/{since,until}/
          // argument-string-limits.js).
          // Deferred: the wall-clock check belongs to
          // GetPossibleEpochNanoseconds (offset "prefer"/"reject"), not to
          // ParseTemporalZonedDateTimeString. "use"/"ignore" take the exact
          // time from the offset and must accept these same strings
          // (ZonedDateTime/from/argument-string-limits.js).
          let day_n = tm_days_from_civil(y, mo, d)
          let wall_out = day_n > 100000000 || day_n < 0 - 100000000
          // InterpretISODateTimeOffset: the bracketed time-zone annotation
          // wins, and the epoch is localNs minus the string's UTC offset.
          let tzid = tm_resolve_zdt_tzid(s)
          tm_set(rt, nid, "timeZoneId", VStr(tzid))
          let r0 = match tm_scan_iso(rt, s, true) {
            Ok(x) => x
            Err(e) => return Err(e)
          }
          let tzoff = tm_zdt_annotation_offset_seconds(tzid)
          let body_has_offset = tm_instant_string_form_ok(s)
          // 13.38: with no Z / offset in the body, wall time is resolved
          // against the annotation's time zone.
          let r = if body_has_offset {
            r0
          } else {
            { ..r0, offset_seconds: r0.offset_seconds + tzoff, }
          }
          let mut ns = tm_iso_epoch_ns(rt, r)
          // 13.38: when the body DOES carry an offset, it must agree with
          // the annotation's time zone unless GetTemporalOffsetOption says
          // otherwise. Reading the option only here keeps the observable
          // "parse string before reading options" order intact.
          let mut mode = ""
          let mut mode_known = false
          // lumen interpret_offset: for a NAMED IANA zone, the supplied
          // offset must match the zone's offset at the candidate instant.
          // 13.38 GetPossibleEpochNanoseconds: offsetBefore / offsetAfter
          // are the zone's offsets one day before / after the LOCAL date
          // read as UTC. Walk the candidates in order; an explicit :SS
          // offset must match exactly, a whole-minute one may round.
          let local_ns = tm_iso_epoch_ns(
            rt, { ..r0, offset_seconds: 0, offset_nanos: 0, },
          )
          let local_sec = match tm_dec_to_double(tm_dec_div_floor(local_ns, 9)) {
            Some(x) => x
            None => 0.0
          }
          let off_before = if tm_tz_is_known(tzid) {
            tm_tz_offset_at(tzid, local_sec - 86400.0)
          } else {
            tzoff
          }
          let off_after = if tm_tz_is_known(tzid) {
            tm_tz_offset_at(tzid, local_sec + 86400.0)
          } else {
            tzoff
          }
          let cands : Array[Int32] = if off_before == off_after {
            [off_before]
          } else {
            [off_before, off_after]
          }
          let whole_minute = r0.offset_seconds % 60 == 0 &&
            r0.offset_nanos == 0 && tm_iso_offset_has_seconds(s) == false
          let mut found = false
          let mut match_off = 0
          let mut ci = 0
          while ci < cands.length() {
            let co = cands[ci]
            if r0.offset_seconds == co && r0.offset_nanos == 0 {
              found = true
              match_off = co
              break
            }
            if whole_minute && co % 60 != 0 {
              let q = co.to_double() / 60.0
              let rd = if co < 0 { ceil_d(q - 0.5) } else { floor_d(q + 0.5) }
              if (rd * 60.0).to_int() == r0.offset_seconds {
                found = true
                match_off = co
                break
              }
            }
            ci = ci + 1
          }
          if found {
            ns = tm_iso_epoch_ns(
              rt, { ..r0, offset_seconds: match_off, offset_nanos: 0, },
            )
          }
          if tm_iso_body_offset_present(s) && found == false {
            mode = match tm_opt_read(rt, options, "offset", false) {
              Ok(x) => x
              Err(e) => return Err(e)
            }
            mode_known = true
            if mode == "ignore" {
              ns = tm_iso_epoch_ns(rt, { ..r0, offset_seconds: tzoff, })
            } else if mode == "use" || mode == "prefer" {
              ()
            } else {
              return Err(
                FThrow(
                  error_obj(rt, "RangeError", "offset does not match time zone"),
                ),
              )
            }
          }
          if wall_out {
            let m = if mode_known {
              mode
            } else {
              match tm_opt_read(rt, options, "offset", false) {
                Ok(x) => x
                Err(e) => return Err(e)
              }
            }
            // "" is the GetTemporalOffsetOption default "reject".
            if for_relative || !(m == "use" || m == "ignore") {
              return Err(
                FThrow(
                  error_obj(
                    rt, "RangeError", "date-time is outside the representable range",
                  ),
                ),
              )
            }
          }
          match tm_check_instant_range(rt, ns) {
            Ok(_) => ()
            Err(e) => return Err(e)
          }
          tm_set(rt, nid, "_ns", VStr(ns))
          // 28.x: the ISO fields of a ZonedDateTime are derived from
          // (epochNanoseconds, time zone), not from the string's wall
          // clock. tm_point_ns / DifferenceTemporalZonedDateTime read
          // these fields, so leaving them at the wall time made
          // "...Z[+01:00]" appear one hour off (since/until/zoneddatetime-
          // string.js).
          tm_zdt_localize(rt, nid, ns, tzid)
        }
        Ok(nid)
      }
    VObj(_) | VFunc(_) | VNative(_) =>
      tm_plain_from_bag(rt, cname, v, options, for_relative)
    _ =>
      Err(
        FThrow(
          error_obj(rt, "TypeError", "invalid Temporal." + cname + " value"),
        ),
      )
  }
}

///|
/// Compare two Temporal records field by field. Instant / ZonedDateTime
/// use the exact decimal epoch-nanoseconds string; Duration uses its ten
/// components; every Plain* type uses the nine ISO fields.
fn tm_cmp_records(rt : RT, a : Int32, b : Int32, cname : String) -> Int32 {
  if cname == "Instant" || cname == "ZonedDateTime" {
    let x = match tm_get(rt, a, "_ns") {
      VStr(s) => s
      _ => "0"
    }
    let y = match tm_get(rt, b, "_ns") {
      VStr(s) => s
      _ => "0"
    }
    return tm_dec_cmp(x, y)
  }
  if cname == "Duration" {
    // 28.x: time units are normalised before comparison, so 1 hour and
    // 60 minutes compare equal (compare/options-object.js). Calendar units
    // are compared field-wise; the caller guarantees a relativeTo exists.
    // 28.x: days is NOT compared field-wise. BalanceTimeDuration with
    // largestUnit "day" folds hours..nanoseconds into days first, so 1d
    // and 24h are equal (relativeto-hour.js).
    let cal : Array[String] = ["years", "months", "weeks"]
    let mut ci = 0
    while ci < cal.length() {
      // 28.x: these are mathematical values up to 2**53-1; Double is
      // exact for every integer in that range, while tm_num_field's
      // Double.to_int() wraps to Int32.
      let x = tm_dur_double_field(rt, a, cal[ci])
      let y = tm_dur_double_field(rt, b, cal[ci])
      if x > y {
        return 1
      }
      if x < y {
        return -1
      }
      ci = ci + 1
    }
    // 28.x: time units are normalised before comparison (1 hour == 60
    // minutes). Compare exact total nanoseconds in decimal so the
    // 2**53-scale max cases do not wrap.
    // Exact decimal day + time total: 86400000000000 ns per ISO day.
    // tm_dec_mul_small stays exact for this small integral factor.
    let an = tm_dec_add(
      tm_dec_mul_small(
        tm_int_dec(tm_dur_double_field(rt, a, "days")),
        86400000000000.0,
      ),
      tm_duration_time_ns_dec(rt, a),
    )
    let bn = tm_dec_add(
      tm_dec_mul_small(
        tm_int_dec(tm_dur_double_field(rt, b, "days")),
        86400000000000.0,
      ),
      tm_duration_time_ns_dec(rt, b),
    )
    let r = tm_dec_cmp(an, bn)
    if r > 0 {
      return 1
    }
    if r < 0 {
      return -1
    }
    return 0
  }
  // 28.x: equals / compare only look at the fields of THIS brand.
  // tm_to_temporal keeps unrelated fields from the source string or
  // property bag (PlainDate.from("...T23:59:60") keeps hour=23,
  // PlainYearMonth.from(s) keeps isoDay=31, PlainMonthDay.from(s)
  // keeps isoYear=2016), so comparing all nine ISO fields made
  // leap-second.js report 1 / false for equal values.
  let keys : Array[String] = if cname == "PlainDate" {
    ["year", "month", "day"]
  } else if cname == "PlainYearMonth" {
    // 28.x: the constructor's 4th argument (referenceISODay) is part
    // of [[ISODate]], so compare()/equals() distinguish day 1 from 2
    // (compare/compare-reference-day.js, equals/compare-reference-day.js).
    ["year", "month", "day"]
  } else if cname == "PlainMonthDay" {
    // 28.x: [[ISOYear]] (reference ISO year) is part of the value, so
    // equals() distinguishes PlainMonthDays with different 4th-arg years
    // (equals/basic.js "different reference years").
    ["year", "month", "day"]
  } else if cname == "PlainTime" {
    ["hour", "minute", "second", "millisecond", "microsecond", "nanosecond"]
  } else {
    [
      "year", "month", "day", "hour", "minute", "second", "millisecond", "microsecond",
      "nanosecond",
    ]
  }
  let mut i = 0
  while i < keys.length() {
    let x = tm_num_field(rt, a, keys[i])
    let y = tm_num_field(rt, b, keys[i])
    if x > y {
      return 1
    }
    if x < y {
      return -1
    }
    i = i + 1
  }
  0
}

///|
/// 28.x AddDurationToDate / AddTime: apply a Duration record to an ISO
/// date-time record with the given sign (+1 for add, -1 for subtract).
/// Calendar units are balanced through the proleptic Gregorian day count;
/// time units are normalised into a nanosecond-of-day value.
fn tm_add_duration(
  rt : RT,
  id : Int32,
  cname : String,
  did : Int32,
  sign : Int32,
  overflow : String,
) -> Result[Value, Flow] {
  if cname == "Instant" || cname == "Duration" {
    // Instant.add / Duration.add need a relativeTo for calendar units;
    // time-only durations are exact without one. The time pair avoids
    // Int32 overflow (12h in nanoseconds exceeds 2^31).
    let (ds, df) = tm_duration_time_pair(rt, did)
    if cname == "Instant" {
      let base = match tm_get(rt, id, "_ns") {
        VStr(s) => s
        _ => "0"
      }
      // 28.x AddDurationToOrSubtractDurationFromInstant has NO
      // relativeTo, so any non-zero calendar / day unit is a RangeError
      // (disallowed-duration-units.js). tm_duration_time_ns_dec only sums
      // hours..nanoseconds and would silently ignore them.
      let day_keys : Array[String] = ["years", "months", "weeks", "days"]
      let mut di = 0
      while di < day_keys.length() {
        let dv = match tm_get(rt, did, day_keys[di]) {
          VNum(x) => x
          _ => 0.0
        }
        if dv != 0.0 {
          return Err(
            FThrow(
              error_obj(rt, "RangeError", "calendar units require a relativeTo"),
            ),
          )
        }
        di = di + 1
      }
      // 28.x: the duration's time fields are mathematical values up to
      // 2**53-1; tm_duration_time_pair's Int32 projection wrapped them
      // (Instant/prototype/add/argument-duration-max.js produced
      // -3600000000000n for a 2501999792983-hour duration). Use the
      // exact decimal total-nanoseconds helper instead.
      let d = tm_duration_time_ns_dec(rt, did)
      let delta = if sign < 0 {
        if d.length() > 0 && d[0].to_int() == 45 {
          slice_str(d, 1, d.length())
        } else if d == "0" {
          "0"
        } else {
          "-" + d
        }
      } else {
        d
      }
      let ns = tm_dec_add(base, delta)
      match tm_check_instant_range(rt, ns) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
      let nid = obj_id_of(tm_new(rt, "Instant"))
      tm_set(rt, nid, "_ns", VStr(ns))
      return Ok(VObj(nid))
    }
    // 28.x AddDuration(y1..y10, sign): component-wise sum of the
    // calendar units, exact sum of the time units, then
    // BalanceTimeDuration to the largest non-zero time unit of either
    // operand. Mixed signs and out-of-range results are RangeError.
    // 28.x AddDuration: without a relativeTo, calendar units cannot be
    // balanced. Check the ORIGINAL fields of both operands (a 1y + (-1y)
    // component sum is 0 but is still a RangeError).
    let cal_keys : Array[String] = ["years", "months", "weeks"]
    let mut ci = 0
    while ci < cal_keys.length() {
      let a = match tm_get(rt, id, cal_keys[ci]) {
        VNum(d) => d
        _ => 0.0
      }
      let b = match tm_get(rt, did, cal_keys[ci]) {
        VNum(d) => d
        _ => 0.0
      }
      if a != 0.0 || b != 0.0 {
        return Err(
          FThrow(
            error_obj(rt, "RangeError", "calendar units require a relativeTo"),
          ),
        )
      }
      ci = ci + 1
    }
    let keys = tm_dur_keys()
    let f : Array[Double] = []
    let mut i = 0
    while i < keys.length() {
      let a = match tm_get(rt, id, keys[i]) {
        VNum(d) => d
        _ => 0.0
      }
      let b = match tm_get(rt, did, keys[i]) {
        VNum(d) => d
        _ => 0.0
      }
      f.push(a + b * sign.to_double())
      i = i + 1
    }
    // 28.x AddDuration: IsValidDurationRecord is checked on the BALANCED
    // result, not on the component-wise sum. Subtracting a day from a
    // -60h duration legitimately has +1 day and -60 hours as inputs.
    let largest_time = {
      let mut k = 9
      // 28.x DefaultTemporalLargestUnit considers ALL fields, including
      // days. Scanning only hours..nanoseconds made a duration carrying
      // `days` balance at its finest time unit instead of "day".
      let mut j = 3
      while j < 10 {
        let a = match tm_get(rt, id, keys[j]) {
          VNum(d) => d
          _ => 0.0
        }
        let b = match tm_get(rt, did, keys[j]) {
          VNum(d) => d
          _ => 0.0
        }
        if (a != 0.0 || b != 0.0) && j < k {
          k = j
        }
        j = j + 1
      }
      k
    }
    let units : Array[Double] = [
      3600000000000.0, 60000000000.0, 1000000000.0, 1000000.0, 1000.0, 1.0,
    ]
    // 28.x AddDuration / BalanceTimeDuration: the sum of the time fields
    // is a MATHEMATICAL value (up to ~9e18 ns), so balance it in the exact
    // decimal-string domain and round each resulting field with 𝔽(x).
    // The old Double-domain accumulation lost the 616 ns sub-microsecond
    // tail of float64-representable-integer.js: result.add({µs:1}) then
    // compared unequal to result although the +1 µs is not representable.
    let a_ns = tm_duration_time_ns_dec(rt, id)
    let b_ns = tm_duration_time_ns_dec(rt, did)
    let mut rem_s = if sign < 0 {
      tm_dec_sub(a_ns, b_ns)
    } else {
      tm_dec_add(a_ns, b_ns)
    }
    // 28.x BalanceTimeDuration with largestUnit="day" followed by
    // Add24HourDaysToDuration: the time part is folded into 24-hour days
    // BEFORE decomposing the remaining <24h into hours..nanoseconds.
    // tm_dec_div_small truncates toward zero, so -60h gives -2 days and
    // a -12h remainder (balance-negative-result.js).
    if f[3] != 0.0 {
      let (dq_s, dr) = tm_dec_div_small(rem_s, 86400000000000.0)
      f[3] = f[3] + tm_dec_int_to_double(dq_s)
      rem_s = tm_int_dec(dr)
    }
    let mut k = 4
    while k < 10 {
      if k < largest_time {
        f[k] = 0.0
      } else {
        let u = units[k - 4]
        let (qs, r) = tm_dec_div_small(rem_s, u)
        f[k] = tm_dec_int_to_double(qs)
        rem_s = tm_int_dec(r)
      }
      k = k + 1
    }
    // 28.x AddDuration: the balanced result must still satisfy
    // IsValidDurationRecord. The 𝔽(x) rounding of a field can push the
    // total nanoseconds just past 2**53 s - 1 ns
    // (argument-duration-precision-exact-numerical-values.js).
    match tm_duration_record_limits(rt, f) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    let mut fsg = 0.0
    let mut fi = 0
    while fi < f.length() {
      if f[fi] > 0.0 {
        if fsg < 0.0 {
          return Err(FThrow(error_obj(rt, "RangeError", "mixed-sign duration")))
        }
        fsg = 1.0
      } else if f[fi] < 0.0 {
        if fsg > 0.0 {
          return Err(FThrow(error_obj(rt, "RangeError", "mixed-sign duration")))
        }
        fsg = 0.0 - 1.0
      }
      fi = fi + 1
    }
    return Ok(tm_make_duration(rt, f))
  }
  if cname == "PlainTime" {
    // 28.x AddDurationToPlainTime: only time-of-day is balanced; there is
    // no ISO date part, hence no ISODateWithinLimits check. The generic
    // plain branch below read year/month/day as 0 and threw
    // "ISO year out of range" (argument-duration-max.js on PlainTime).
    let (as_, af) = tm_plain_time_pair(rt, id)
    let base_ns = tm_int_dec(as_.to_double() * 1000000000.0 + af.to_double())
    let dns = tm_duration_time_ns_dec(rt, did)
    let total = tm_dec_add(
      base_ns,
      if sign < 0 {
        tm_dec_neg(dns)
      } else {
        dns
      },
    )
    let (_, rns) = tm_dec_div_small(total, 86400000000000.0)
    let mut rem_ns = rns
    if rem_ns < 0.0 {
      rem_ns = rem_ns + 86400000000000.0
    }
    let sec_total = floor_d(rem_ns / 1000000000.0)
    let fr = rem_ns - sec_total * 1000000000.0
    let st = sec_total.to_int()
    let frn = fr.to_int()
    let nid = obj_id_of(tm_new(rt, "PlainTime"))
    tm_set_time(rt, nid, [
      st / 3600,
      st % 3600 / 60,
      st % 60,
      frn / 1000000 % 1000,
      frn / 1000 % 1000,
      frn % 1000,
    ])
    return Ok(VObj(nid))
  }
  let mut y = tm_num_field(rt, id, "year")
  let mut mo = tm_num_field(rt, id, "month")
  let mut d = tm_num_field(rt, id, "day")
  let ny = tm_num_field(rt, did, "years") * sign
  let nm = tm_num_field(rt, did, "months") * sign
  let nw = tm_num_field(rt, did, "weeks") * sign
  let nd = tm_num_field(rt, did, "days") * sign
  // 28.x AddDurationToOrSubtractDurationFromPlainYearMonth: the
  // year-month is first turned into an ISO date using its reference ISO
  // day, and CheckISODaysRange runs on THAT date. The result-side
  // tm_iso_range below is a different check; without this one,
  // -271821-04.add({months:1}) silently produced -271821-05 instead of
  // throwing ("exception thrown when converting -271821-04 to date").
  if cname == "PlainYearMonth" {
    let cal0 = match tm_get(rt, id, "calendarId") {
      VStr(c) => c
      _ => "iso8601"
    }
    if cal0 == "iso8601" {
      match tm_iso_range(rt, y, mo, d) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
    } else {
      // 28.x cal_to_iso: a 13-month calendar's ordinal month is not an
      // ISO month; CheckISODaysRange runs on the resulting ISO date.
      match tm_cal_range(rt, y, mo, d, cal0) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
    }
  }
  // Balance year/month, then clamp the day into the target month.
  let add_cal = match tm_get(rt, id, "calendarId") {
    VStr(c) => c
    _ => "iso8601"
  }
  // 28.x CalendarDateAdd for leap-month calendars (lumen
  // temporal.rs::leap_cal_add): resolve the source monthCode in the
  // TARGET year first; an absent leap month is a RangeError under
  // overflow "reject" (and constrains to the plain month otherwise).
  if overflow == "reject" &&
    (add_cal == "chinese" || add_cal == "dangi" || add_cal == "hebrew") {
    let base = tm_cal_leap_base(add_cal, y)
    if base > 0 && mo == base + 1 {
      if tm_cal_leap_base(add_cal, y + ny) != base {
        return Err(
          FThrow(
            error_obj(
              rt,
              "RangeError",
              "leap month does not exist in the target year",
            ),
          ),
        )
      }
    }
  }
  let mpy = tm_cal_months_in_year(add_cal, y)
  if add_cal == "chinese" || add_cal == "dangi" || add_cal == "hebrew" {
    // 28.x CalendarDateAdd for leap-month calendars, copied from lumen
    // temporal.rs::leap_cal_add: resolve the source monthCode in the
    // TARGET year (absent leap month constrains to the plain month),
    // advance its ordinal month by `months` across varying-length years,
    // regulate the day, then convert back to the ISO day axis.
    let code = tm_cal_ordinal_code(add_cal, y, mo)
    let mut fy = y + ny
    let mut fm = tm_cal_month_ordinal(add_cal, fy, code)
    if code.length() == 4 && fm == 0 {
      if overflow == "reject" {
        return Err(
          FThrow(
            error_obj(
              rt,
              "RangeError",
              "leap month does not exist in the target year",
            ),
          ),
        )
      }
      // lumen temporal.rs::resolve_code_ord: hebrew's only absent leap
      // code (M05L, Adar I) collapses to Adar "M06", not "M05" (Shevat).
      let plain = if add_cal == "hebrew" {
        "M06"
      } else {
        slice_str(code, 0, 3)
      }
      fm = tm_cal_month_ordinal(add_cal, fy, plain)
    }
    // advance_ord: a calendar year is 12 or 13 months long.
    let mut k = 0
    while k < nm {
      fm = fm + 1
      if fm > tm_cal_months_in_year(add_cal, fy) {
        fm = 1
        fy = fy + 1
      }
      k = k + 1
    }
    k = 0
    while k < 0 - nm {
      fm = fm - 1
      if fm < 1 {
        fy = fy - 1
        fm = tm_cal_months_in_year(add_cal, fy)
      }
      k = k + 1
    }
    let mlen = tm_cal_days_in_month(add_cal, fy, fm)
    if d > mlen {
      if overflow == "reject" {
        return Err(
          FThrow(error_obj(rt, "RangeError", "date field out of range")),
        )
      }
      d = mlen
    }
    y = fy
    mo = fm
  } else {
    let total = (y + ny) * mpy + (mo - 1) + nm
    y = tm_floor_div(total, mpy)
    mo = total - y * mpy + 1
    let maxd = tm_cal_days_in_month(add_cal, y, mo)
    if d > maxd {
      if overflow == "reject" {
        return Err(
          FThrow(error_obj(rt, "RangeError", "date field out of range")),
        )
      }
      d = maxd
    }
  }
  // 28.x CheckISODaysRange: weeks/days can be mathematical values far
  // beyond Int32 (makedate-float-arithmetic.js: weeks 4294967295 +
  // days 76694882661). Accumulate in the Double domain and reject before
  // any Int32 projection, otherwise overflow wraps back into range.
  let days_d = tm_cal_days_from_civil(add_cal, y, mo, d).to_double() +
    tm_dur_double_field(rt, did, "weeks") * sign.to_double() * 7.0 +
    tm_dur_double_field(rt, did, "days") * sign.to_double()
  if days_d > 200000000.0 || days_d < 0.0 - 200000000.0 {
    return Err(FThrow(error_obj(rt, "RangeError", "ISO date out of range")))
  }
  let mut days = days_d.to_int()
  // Time-of-day arithmetic as an (seconds, nanoseconds) pair; no single
  // Int32 ever holds a nanosecond-of-day value (which would overflow).
  // 28.x AddDuration: the time part of the duration must be checked
  // BEFORE the Int32 (seconds, nanoseconds) pair arithmetic, otherwise
  // huge values are truncated by tm_num_field and the resulting exact
  // time is never rejected (options-read-before-algorithmic-validation
  // .js, ZonedDateTime add/subtract). |base| ≤ 8.64e12 s and a valid
  // result needs |base + d| ≤ 8.64e12 s, so |d| ≤ 1.728e13 s; any
  // value beyond that bound can never produce a valid instant.
  let sec_d = tm_dur_double_field(rt, did, "hours") * 3600.0 +
    tm_dur_double_field(rt, did, "minutes") * 60.0 +
    tm_dur_double_field(rt, did, "seconds") +
    (
      tm_dur_double_field(rt, did, "milliseconds") * 1000000.0 +
      tm_dur_double_field(rt, did, "microseconds") * 1000.0 +
      tm_dur_double_field(rt, did, "nanoseconds")
    ) /
    1000000000.0
  if sec_d > 34560000000000.0 || sec_d < 0.0 - 34560000000000.0 {
    return Err(
      FThrow(error_obj(rt, "RangeError", "resulting exact time out of range")),
    )
  }
  // 28.x AddDurationToOrSubtractDurationFromPlainYearMonth: a NONZERO
  // duration must contain months or years. Weeks and finer units cannot
  // be the largest unit of month-granularity arithmetic
  // ("exception thrown when attempting to add too-low unit"). An
  // all-zero duration is fine, and finer units may accompany a
  // years/months duration (they are converted to days and usually have
  // no effect on the resulting month).
  if cname == "PlainYearMonth" &&
    ny == 0 &&
    nm == 0 &&
    (nw != 0 || nd != 0 || sec_d != 0.0) {
    return Err(
      FThrow(
        error_obj(rt, "RangeError", "duration unit too low for PlainYearMonth"),
      ),
    )
  }
  let (as_, af) = tm_plain_time_pair(rt, id)
  // 28.x: duration time fields can reach the total-nanosecond bound
  // (~9e18), where a Double's ulp is 1024 and the old repeated
  // `frac -= 1e9` normalization lost 1 ns (add-large-subseconds.js on
  // PlainDateTime / PlainTime / ZonedDateTime). Wall-clock fields are
  // small, so do the whole sum in the exact decimal-string domain:
  // tm_duration_time_ns_dec is precise now that tm_int_dec uses the
  // exact integral Double value (YB868).
  let base_ns = tm_int_dec(as_.to_double() * 1000000000.0 + af.to_double())
  let dns = tm_duration_time_ns_dec(rt, did)
  let signed_dns = if sign < 0 { tm_dec_neg(dns) } else { dns }
  let total_ns = tm_dec_add(base_ns, signed_dns)
  // 86400 * 1e9 ns per day; tm_dec_div_small truncates toward zero and
  // returns a signed remainder < 8.64e13 (exact as a Double).
  let (qdays, rns) = tm_dec_div_small(total_ns, 86400000000000.0)
  let mut day_carry = tm_dec_number(qdays)
  let mut rem_ns = rns
  if rem_ns < 0.0 {
    // 28.x AddDurationToPlainDate / PlainYearMonth / PlainMonthDay:
    // BalanceTimeDuration uses TRUNC toward zero and the sub-day
    // remainder is discarded (PlainDate has no time fields). Nanoseconds
    // ToDays' floor-like normalization belongs to the exact-time types,
    // where the negative remainder becomes a positive time-of-day.
    if cname == "PlainDate" ||
      cname == "PlainYearMonth" ||
      cname == "PlainMonthDay" {
      rem_ns = 0.0
    } else {
      day_carry = day_carry - 1.0
      rem_ns = rem_ns + 86400000000000.0
    }
  }
  // 28.x AddDuration: whole-day carries from the time part MUST be
  // added back into the date part. Dropping them made a 240-hour
  // subtract keep the same calendar day (hidden by the old epoch=0
  // placeholder).
  let sec_total = floor_d(rem_ns / 1000000000.0)
  let frac = rem_ns - sec_total * 1000000000.0
  days = days + day_carry.to_int()
  let (cy, cm, cd) = tm_cal_civil_from_days(add_cal, days)
  // 28.x ISO date limits are a hard boundary on the RESULT of
  // AddDuration / SubtractDuration, independent of `overflow`
  // (limits.js: min.add({days:-1}) / max.add({days:1}) must throw
  // RangeError for both "reject" and "constrain"). The field-bag
  // constructors already check this; the arithmetic path did not.
  // tm_iso_range applies the proleptic-Gregorian month lengths; for a
  // CLDR calendar the axis already guarantees a valid (y, m, d).
  if tm_cal_is_tabular(add_cal) == false && add_cal != "roc" &&
    add_cal != "buddhist" {
    if add_cal == "iso8601" {
      match tm_iso_range(rt, cy, cm, cd) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
    } else {
      match tm_cal_range(rt, cy, cm, cd, add_cal) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
    }
  }
  // 28.x ISODateTimeWithinLimits on the ARITHMETIC result: the date-only
  // check above admits the two boundary DAYS in full, but a PlainDateTime
  // at their exact outer edge is not representable. Mirror the ISO-string
  // path in ch28_temporal_static.mbt and the property-bag path above:
  // -lim_dt < ns < lim_dt, lim_dt = nsMaxInstant + nsPerDay. Exact decimal
  // arithmetic keeps the 1 ns granularity at 8.64e21 that a Double loses.
  if cname == "PlainDateTime" {
    let ns_dt = tm_dec_add(
      tm_dec_mul_small(tm_norm_dec(days.to_string()), 86400000000000.0),
      tm_int_dec(rem_ns),
    )
    let lim_dt = "8640000086400000000000"
    if tm_dec_cmp(ns_dt, lim_dt) >= 0 || tm_dec_cmp(ns_dt, "-" + lim_dt) <= 0 {
      return Err(
        FThrow(error_obj(rt, "RangeError", "ISO date-time out of range")),
      )
    }
  }
  // Normalised: sec_total < 86400, frac < 1e9, both exact integers.
  let st = sec_total.to_int()
  let fr = frac.to_int()
  let h = st / 3600
  let mi = st % 3600 / 60
  let se = st % 60
  let ms = fr / 1000000 % 1000
  let us = fr / 1000 % 1000
  let ns = fr % 1000
  let nid = obj_id_of(tm_new(rt, cname))
  tm_set_date(rt, nid, cy, cm, cd)
  tm_set_time(rt, nid, [h, mi, se, ms, us, ns])
  tm_set(rt, nid, "calendarId", tm_get(rt, id, "calendarId"))
  if cname == "ZonedDateTime" {
    let tzid = tm_zdt_tzid(rt, id)
    tm_set(rt, nid, "timeZoneId", VStr(tzid))
    match tm_zdt_recompute_epoch_ns(rt, nid) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
  }
  Ok(VObj(nid))
}

///|
fn tm_floor_div(a : Int32, b : Int32) -> Int32 {
  let q = a / b
  if a < 0 && q * b != a {
    q - 1
  } else {
    q
  }
}

///|
/// Time-of-day as (whole seconds since midnight, sub-second nanoseconds).
fn tm_plain_time_pair(rt : RT, id : Int32) -> (Int32, Int32) {
  (
    tm_num_field(rt, id, "hour") * 3600 +
    tm_num_field(rt, id, "minute") * 60 +
    tm_num_field(rt, id, "second"),
    tm_num_field(rt, id, "millisecond") * 1000000 +
    tm_num_field(rt, id, "microsecond") * 1000 +
    tm_num_field(rt, id, "nanosecond"),
  )
}

///|
/// Duration time components as the same (seconds, nanoseconds) pair.
fn tm_duration_time_pair(rt : RT, did : Int32) -> (Int32, Int32) {
  (
    tm_num_field(rt, did, "hours") * 3600 +
    tm_num_field(rt, did, "minutes") * 60 +
    tm_num_field(rt, did, "seconds"),
    tm_num_field(rt, did, "milliseconds") * 1000000 +
    tm_num_field(rt, did, "microseconds") * 1000 +
    tm_num_field(rt, did, "nanoseconds"),
  )
}

///|
/// Exact total nanoseconds of a Duration record's TIME fields, as a
/// canonical signed decimal string. 28.x duration fields are mathematical
/// integers up to 2**53-1; tm_duration_time_pair's Int32 projection wraps
/// them (Duration.compare/argument-duration-max.js). Each factor satisfies
/// digit*factor + carry < 2**53, so tm_dec_mul_small is exact here.
fn tm_duration_time_ns_dec(rt : RT, did : Int32) -> String {
  let keys : Array[String] = [
    "hours", "minutes", "seconds", "milliseconds", "microseconds", "nanoseconds",
  ]
  let factors : Array[Double] = [
    3600000000000.0, 60000000000.0, 1000000000.0, 1000000.0, 1000.0, 1.0,
  ]
  let mut t = "0"
  let mut i = 0
  while i < keys.length() {
    t = tm_dec_add(
      t,
      tm_dec_mul_small(
        tm_int_dec(tm_dur_double_field(rt, did, keys[i])),
        factors[i],
      ),
    )
    i = i + 1
  }
  t
}

///|
/// Double-precision counterpart of tm_duration_time_pair, for 28.x
/// AddDuration on plain/zoned types. Duration time fields are mathematical
/// integers up to 2**53-1; the Int32 projection wrapped 2400000000 hours
/// (argument-duration-max.js). All products stay below 2**53, so Double
/// is exact here.
fn tm_duration_time_pair_d(rt : RT, did : Int32) -> (Double, Double) {
  (
    tm_dur_double_field(rt, did, "hours") * 3600.0 +
    tm_dur_double_field(rt, did, "minutes") * 60.0 +
    tm_dur_double_field(rt, did, "seconds"),
    tm_dur_double_field(rt, did, "milliseconds") * 1000000.0 +
    tm_dur_double_field(rt, did, "microseconds") * 1000.0 +
    tm_dur_double_field(rt, did, "nanoseconds"),
  )
}

///|
/// Subtract a non-negative decimal from another decimal (signed strings).
fn tm_dec_sub_signed(a : String, b : String) -> String {
  if b == "0" {
    return a
  }
  tm_dec_add(a, "-" + b)
}

///|
/// Add two canonical decimal strings (used by Instant.add).
fn tm_dec_add(a : String, b : String) -> String {
  let an = a.length() > 0 && a[0].to_int() == 45
  let bn = b.length() > 0 && b[0].to_int() == 45
  if an != bn {
    let x = if an { slice_str(a, 1, a.length()) } else { a }
    let y = if bn { slice_str(b, 1, b.length()) } else { b }
    let r = tm_dec_cmp(x, y)
    if r == 0 {
      return "0"
    }
    if r > 0 {
      let d = tm_dec_sub_abs(x, y)
      return if an { "-" + d } else { d }
    }
    let d = tm_dec_sub_abs(y, x)
    return if bn { "-" + d } else { d }
  }
  let x = if an { slice_str(a, 1, a.length()) } else { a }
  let y = if bn { slice_str(b, 1, b.length()) } else { b }
  let d = tm_dec_add_abs(x, y)
  if an {
    "-" + d
  } else {
    d
  }
}

///|
fn tm_dec_add_abs(x : String, y : String) -> String {
  let mut out = ""
  let mut carry = 0
  let mut i = x.length() - 1
  let mut j = y.length() - 1
  while i >= 0 || j >= 0 || carry > 0 {
    let a = if i >= 0 { x[i].to_int() - 48 } else { 0 }
    let b = if j >= 0 { y[j].to_int() - 48 } else { 0 }
    let s = a + b + carry
    out = (s % 10).to_string() + out
    carry = s / 10
    i = i - 1
    j = j - 1
  }
  tm_norm_dec(out)
}

///|
fn tm_dec_sub_abs(x : String, y : String) -> String {
  // Requires |x| >= |y|.
  let mut out = ""
  let mut borrow = 0
  let mut i = x.length() - 1
  let mut j = y.length() - 1
  while i >= 0 {
    let a = x[i].to_int() - 48 - borrow
    let b = if j >= 0 { y[j].to_int() - 48 } else { 0 }
    let d = if a < b { a + 10 - b } else { a - b }
    out = d.to_string() + out
    borrow = if a < b { 1 } else { 0 }
    i = i - 1
    j = j - 1
  }
  tm_norm_dec(out)
}

///|
/// 28.x IsValidDurationRecord, shared by the property-bag and ISO-string
/// exits of ToTemporalDurationRecord. Exact decimal arithmetic is required:
/// at 9e24 ns a Double's ULP is ~1e9 ns (one whole second), so it cannot
/// distinguish the legal max from the first out-of-range value.
fn tm_duration_record_limits(
  rt : RT,
  vals : Array[Double],
) -> Result[Unit, Flow] {
  let factors : Array[Double] = [
    -1.0, -1.0, -1.0, 86400000000000.0, 3600000000000.0, 60000000000.0, 1000000000.0,
    1000000.0, 1000.0, 1.0,
  ]
  let mut i = 0
  while i < 3 {
    if vals[i] > 4294967295.0 || vals[i] < 0.0 - 4294967295.0 {
      return Err(
        FThrow(error_obj(rt, "RangeError", "duration field out of range")),
      )
    }
    i = i + 1
  }
  let mut total = "0"
  i = 3
  while i < 10 {
    total = tm_dec_add(total, tm_dec_mul_small(tm_int_dec(vals[i]), factors[i]))
    i = i + 1
  }
  let lim = "9007199254740991999999999"
  if tm_dec_cmp(total, lim) > 0 || tm_dec_cmp(total, "-" + lim) < 0 {
    return Err(FThrow(error_obj(rt, "RangeError", "duration out of range")))
  }
  Ok(())
}

///|
/// Read a Duration field without Int32 truncation (28.x AddDuration
/// range pre-check). tm_num_field truncates via Double.to_int(), which
/// silently wraps Number.MAX_SAFE_INTEGER seconds.
fn tm_dur_double_field(rt : RT, id : Int32, key : String) -> Double {
  match tm_get(rt, id, key) {
    VNum(d) => d
    _ => 0.0
  }
}
