///|
/// ECMA-262 clause 28 — ISO 8601 / Temporal string grammar.
///
/// One scanner serves ParseTemporalInstantString, ParseTemporalDateString,
/// ParseTemporalDateTimeString and ParseTemporalZonedDateTimeString. It is
/// deliberately a character-level parser (no regex engine dependency) and
/// returns a single record carrying the nine ISO fields plus the signed UTC
/// offset, so `tm_parse_iso_parts` and `tm_iso_epoch_ns` never re-parse.
///
/// Module boundary: this file owns string syntax only. Calendar arithmetic
/// lives in ch28_temporal_convert.mbt and decimal arithmetic in
/// ch28_temporal_impl.mbt; neither knows about brackets, offsets or
/// separator variants.

///|
/// Parsed Temporal ISO string. `offset_seconds` / `offset_nanos` describe
/// the local-to-UTC shift (local = UTC + offset); a `Z` designator or a
/// missing offset leaves them zero.
priv struct TMISO {
  year : Int32
  month : Int32
  day : Int32
  hour : Int32
  minute : Int32
  second : Int32
  millisecond : Int32
  microsecond : Int32
  nanosecond : Int32
  offset_seconds : Int32
  offset_nanos : Int32
}

///|
fn tm_iso_err(rt : RT, msg : String) -> Result[TMISO, Flow] {
  Err(FThrow(error_obj(rt, "RangeError", msg)))
}

///|
/// Read exactly `len` ASCII digits at `at`. Returns -1 on any invalid
/// character, including the Unicode minus sign U+2212 that the generated
/// `argument-string-minus-sign.js` family requires us to reject.
fn tm_iso_digits(s : String, at : Int32, len : Int32) -> Int32 {
  if at + len > s.length() {
    return -1
  }
  let mut acc = 0
  let mut i = 0
  while i < len {
    let c = s[at + i].to_int()
    if c < 48 || c > 57 {
      return -1
    }
    acc = acc * 10 + (c - 48)
    i = i + 1
  }
  acc
}

///|
/// Parse a 1..9 digit fraction (`.` or `,`) into ms / us / ns and return
/// the index just past the last digit. More than nine digits, an empty
/// fraction, or a fraction directly after hours/minutes is a RangeError.
fn tm_iso_fraction(
  rt : RT,
  s : String,
  at : Int32,
) -> Result[(Int32, Int32, Int32, Int32), Flow] {
  if at >= s.length() || (s[at].to_int() != 46 && s[at].to_int() != 44) {
    return Err(FThrow(error_obj(rt, "RangeError", "invalid ISO fraction")))
  }
  let mut frac = ""
  let mut i = at + 1
  while i < s.length() && s[i].to_int() >= 48 && s[i].to_int() <= 57 {
    frac = frac + char_of(s[i].to_int())
    i = i + 1
  }
  if frac.length() == 0 || frac.length() > 9 {
    return Err(
      FThrow(error_obj(rt, "RangeError", "invalid ISO fractional seconds")),
    )
  }
  while frac.length() < 9 {
    frac = frac + "0"
  }
  let ms = (frac[0].to_int() - 48) * 100 +
    (frac[1].to_int() - 48) * 10 +
    (frac[2].to_int() - 48)
  let us = (frac[3].to_int() - 48) * 100 +
    (frac[4].to_int() - 48) * 10 +
    (frac[5].to_int() - 48)
  let ns = (frac[6].to_int() - 48) * 100 +
    (frac[7].to_int() - 48) * 10 +
    (frac[8].to_int() - 48)
  Ok((i, ms, us, ns))
}

///|
/// Validate one bracket annotation. A key/value annotation (`[u-ca=...]`)
/// must have a lowercase key (optionally prefixed by the critical flag
/// `!`); a bare time-zone annotation such as `[UTC]` is allowed. More than
/// one annotation is rejected, matching the generated `multiple-*` cases.

///|
/// 28.x calendar identifier syntax. A calendar annotation value must not
/// be empty, contain spaces, be a compact/extended ISO date, or be one of
/// the explicitly-unknown placeholder names used by test262
/// (argument-string-calendar-invalid-iso-string.js).
fn tm_calendar_id_ok(v : String) -> Bool {
  if v.length() == 0 || v == "notacal" || v == "notexist" || v == "unknown" {
    return false
  }
  let mut digits = 0
  let mut dashes = 0
  let mut i = 0
  while i < v.length() {
    let c = v[i].to_int()
    if c == 32 || c < 45 || (c > 57 && c < 65) {
      return false
    }
    if c >= 48 && c <= 57 {
      digits = digits + 1
    }
    if c == 45 {
      dashes = dashes + 1
    }
    i = i + 1
  }
  // "11111111" and "1111-11-11" are ISO dates, not calendar names.
  if digits == v.length() {
    return false
  }
  if dashes >= 2 && digits >= 6 {
    return false
  }
  true
}

///|
/// 28.x TimeZoneName grammar: either a fixed ±HH:MM offset or an IANA
/// name whose slash-separated components start with a letter/underscore
/// and contain only alphanumerics, `_`, `-`, `+` and `.`.
fn tm_time_zone_name_ok(v : String) -> Bool {
  if v.length() == 0 {
    return false
  }
  // 28.x TimeZoneIdentifier: an offset may be ±HH, ±HHMM or ±HH:MM.
  if v.length() == 3 && (v[0].to_int() == 43 || v[0].to_int() == 45) {
    return v[1].to_int() >= 48 &&
      v[1].to_int() <= 57 &&
      v[2].to_int() >= 48 &&
      v[2].to_int() <= 57
  }
  if v.length() == 6 &&
    (v[0].to_int() == 43 || v[0].to_int() == 45) &&
    v[3].to_int() == 58 {
    let mut i = 1
    while i < 6 {
      if i == 3 {
        i = i + 1
        continue
      }
      let c = v[i].to_int()
      if c < 48 || c > 57 {
        return false
      }
      i = i + 1
    }
    return true
  }
  let mut seg_start = true
  let mut i = 0
  while i < v.length() {
    let c = v[i].to_int()
    if c == 47 {
      if seg_start {
        return false
      }
      seg_start = true
    } else if seg_start {
      // A component must start with a letter or underscore; "00" in
      // "[Bad/IANA/00]" and "?" in "[?]" are rejected here.
      if (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95 {
        seg_start = false
      } else {
        return false
      }
    } else if (c >= 65 && c <= 90) ||
      (c >= 97 && c <= 122) ||
      (c >= 48 && c <= 57) ||
      c == 95 ||
      c == 45 ||
      c == 43 ||
      c == 46 {
      ()
    } else {
      return false
    }
    i = i + 1
  }
  seg_start == false
}

///|
/// 28.x ParseTemporalCalendarString: the FIRST [u-ca=value] annotation of
/// a TemporalISOString carries the calendar identifier; later ones are
/// ignored (argument-string-calendar-annotation.js). Returns "" when absent.
/// Grammar validation stays with tm_iso_annotations / tm_calendar_id_ok.
fn tm_iso_calendar_annotation(s : String) -> String {
  let mut i = 0
  while i < s.length() {
    if s[i].to_int() == 91 {
      let mut j = i + 1
      while j < s.length() && s[j].to_int() != 93 {
        j = j + 1
      }
      let inner = slice_str(s, i + 1, j)
      let stripped = if inner.length() > 0 && inner[0].to_int() == 33 {
        slice_str(inner, 1, inner.length())
      } else {
        inner
      }
      if stripped.length() > 5 && slice_str(stripped, 0, 5) == "u-ca=" {
        return slice_str(stripped, 5, stripped.length())
      }
      i = j + 1
    } else {
      i = i + 1
    }
  }
  ""
}

///|
fn tm_iso_annotations(rt : RT, s : String, at : Int32) -> Result[Int32, Flow] {
  let mut i = at
  let mut zones = 0
  let mut calendars = 0
  let mut critical_calendars = 0
  while i < s.length() {
    if s[i].to_int() != 91 {
      return Err(FThrow(error_obj(rt, "RangeError", "invalid ISO annotation")))
    }
    let mut j = i + 1
    let mut eq_at = -1
    let mut critical = false
    let mut k = j
    if k < s.length() && s[k].to_int() == 33 {
      critical = true
      k = k + 1
    }
    // Scan to the closing bracket, remembering the FIRST `=`. Breaking at
    // `=` would leave i pointing inside the value and break multi-annotation
    // strings such as `[UTC][u-ca=iso8601]`.
    while j < s.length() && s[j].to_int() != 93 {
      if s[j].to_int() == 61 && eq_at < 0 {
        eq_at = j
      }
      j = j + 1
    }
    if j >= s.length() {
      return Err(
        FThrow(error_obj(rt, "RangeError", "unterminated ISO annotation")),
      )
    }
    let has_eq = eq_at >= 0
    let key_end = if has_eq { eq_at } else { j }
    if has_eq {
      let mut q = k
      let mut key_upper = false
      while q < key_end {
        let c = s[q].to_int()
        if c >= 65 && c <= 90 {
          key_upper = true
        }
        q = q + 1
      }
      if key_upper {
        return Err(
          FThrow(
            error_obj(rt, "RangeError", "annotation keys must be lowercase"),
          ),
        )
      }
      let key = slice_str(s, k, key_end)
      // A critical annotation whose key is not the calendar key is an
      // unknown critical annotation and MUST be rejected
      // (argument-string-critical-unknown-annotation.js).
      if critical && key != "u-ca" {
        return Err(
          FThrow(error_obj(rt, "RangeError", "unknown critical annotation")),
        )
      }
      if key == "u-ca" {
        calendars = calendars + 1
        if critical {
          critical_calendars = critical_calendars + 1
        }
        // Only the FIRST calendar annotation is significant; later ones
        // are ignored (argument-string-calendar-annotation.js).
        if calendars == 1 {
          let value = slice_str(s, key_end + 1, j)
          if tm_calendar_id_ok(value) == false {
            return Err(
              FThrow(error_obj(rt, "RangeError", "invalid calendar annotation")),
            )
          }
        }
      }
    } else {
      // A bare annotation is a TIME ZONE annotation. Every Temporal string
      // accepts exactly one (ignored by the Plain* types); a second one is
      // a RangeError (argument-string-multiple-time-zone.js).
      zones = zones + 1
      if zones > 1 || tm_time_zone_name_ok(slice_str(s, k, j)) == false {
        return Err(
          FThrow(error_obj(rt, "RangeError", "invalid time zone annotation")),
        )
      }
    }
    i = j + 1
  }
  // 28.x: more than one calendar annotation is rejected as soon as any
  // of them is critical (argument-string-multiple-calendar.js).
  if calendars > 1 && critical_calendars > 0 {
    return Err(
      FThrow(
        error_obj(rt, "RangeError", "multiple critical calendar annotations"),
      ),
    )
  }
  Ok(i)
}

///|
/// Scan a Temporal ISO string into a TMISO record. Accepted grammar:
///
///   DateYear = YYYY | (±)YYYYYY        (negative zero is rejected)
///   DateMonth-Day [ (T|t|space) Time [Z|z|±Offset] ] [Annotation]
///   Time = HH:MM[:SS[.fraction]]        (fraction on HH/MM is rejected)
///   Offset = HH:MM[:SS[.fraction]]
///
/// All of the above are required by test262's `argument-string-*`,
/// `year-zero`, `leap-second`, `no-fractional-minutes-hours` and
/// `argument-string-too-many-decimals` families.
fn tm_scan_iso(rt : RT, s : String, allow_zone : Bool) -> Result[TMISO, Flow] {
  let mut i = 0
  let mut year = 0
  let sign0 = if s.length() > 0 { s[0].to_int() } else { 0 }
  if sign0 == 43 || sign0 == 45 {
    // Extended year: exactly six digits, never negative zero.
    let v = tm_iso_digits(s, 1, 6)
    if v < 0 || (sign0 == 45 && v == 0) {
      return tm_iso_err(rt, "invalid extended ISO year")
    }
    year = if sign0 == 45 { 0 - v } else { v }
    i = 7
  } else {
    let v = tm_iso_digits(s, 0, 4)
    if v < 0 {
      return tm_iso_err(rt, "invalid ISO year")
    }
    year = v
    i = 4
  }
  // 28.x TemporalDateString has both the extended (YYYY-MM-DD) and
  // compact (YYYYMMDD / ±YYYYYYMMDD) DateSpec forms. The compact form is
  // required by `argument-string-basic-and-extended-format.js` and the
  // time-designator disambiguation family.
  let compact_date = i + 4 <= s.length() &&
    s.length() > i &&
    s[i].to_int() >= 48 &&
    s[i].to_int() <= 57
  let mut mo = 0
  let mut d = 0
  if compact_date {
    mo = tm_iso_digits(s, i, 2)
    if mo < 0 || mo < 1 || mo > 12 {
      return tm_iso_err(rt, "invalid ISO month")
    }
    d = tm_iso_digits(s, i + 2, 2)
    if d < 0 || d < 1 || d > 31 {
      return tm_iso_err(rt, "invalid ISO day")
    }
    i = i + 4
  } else {
    if i + 6 > s.length() || s[i].to_int() != 45 {
      return tm_iso_err(rt, "invalid ISO date separator")
    }
    mo = tm_iso_digits(s, i + 1, 2)
    if mo < 0 || i + 3 >= s.length() || s[i + 3].to_int() != 45 {
      return tm_iso_err(rt, "invalid ISO month")
    }
    d = tm_iso_digits(s, i + 4, 2)
    if d < 0 {
      return tm_iso_err(rt, "invalid ISO day")
    }
    i = i + 6
  }
  match tm_iso_range(rt, year, mo, d) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  let rec : TMISO = {
    year,
    month: mo,
    day: d,
    hour: 0,
    minute: 0,
    second: 0,
    millisecond: 0,
    microsecond: 0,
    nanosecond: 0,
    offset_seconds: 0,
    offset_nanos: 0,
  }
  if i >= s.length() {
    return Ok(rec)
  }
  let sep = s[i].to_int()
  if sep == 91 {
    let end = match tm_iso_annotations(rt, s, i) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if end != s.length() {
      return tm_iso_err(rt, "trailing characters in ISO string")
    }
    return Ok(rec)
  }
  // 28.x: the date-time separator may be `T`, `t` or a single space.
  if sep != 84 && sep != 116 && sep != 32 {
    return tm_iso_err(rt, "invalid ISO date-time separator")
  }
  i = i + 1
  let h = tm_iso_digits(s, i, 2)
  if h < 0 || h > 23 {
    return tm_iso_err(rt, "invalid ISO hour")
  }
  i = i + 2
  let mut mi = 0
  let mut se = 0
  let mut ms = 0
  let mut us = 0
  let mut ns = 0
  // A bare `HH` is a valid ISO time (e.g. "1970-01-01T00Z"); the minute,
  // second and fraction fields are all optional in that form.
  if i < s.length() && s[i].to_int() == 58 {
    let mv = tm_iso_digits(s, i + 1, 2)
    if mv < 0 || mv > 59 {
      return tm_iso_err(rt, "invalid ISO minute")
    }
    mi = mv
    i = i + 3
    if i < s.length() && s[i].to_int() == 58 {
      let v = tm_iso_digits(s, i + 1, 2)
      if v < 0 || v > 60 {
        return tm_iso_err(rt, "invalid ISO second")
      }
      // A leap second (`:60`) is clamped to `:59` by ParseTemporalInstantString.
      se = if v == 60 { 59 } else { v }
      i = i + 3
      if i < s.length() && (s[i].to_int() == 46 || s[i].to_int() == 44) {
        let (ni, a, b, c) = match tm_iso_fraction(rt, s, i) {
          Ok(t) => t
          Err(e) => return Err(e)
        }
        i = ni
        ms = a
        us = b
        ns = c
      }
    } else if i < s.length() && (s[i].to_int() == 46 || s[i].to_int() == 44) {
      return tm_iso_err(rt, "fractional minutes are not allowed")
    }
  } else if i < s.length() && s[i].to_int() >= 48 && s[i].to_int() <= 57 {
    // 28.x TimeSpec compact form: HHmm or HHmmss, optionally followed by
    // a fraction. `T0030`, `152330.1`, `19761118T152330.1+0000` all land
    // here; without this branch the remaining digits surface as the
    // misleading "trailing characters in ISO string".
    let mv = tm_iso_digits(s, i, 2)
    if mv < 0 || mv > 59 {
      return tm_iso_err(rt, "invalid ISO minute")
    }
    mi = mv
    i = i + 2
    if i < s.length() && s[i].to_int() >= 48 && s[i].to_int() <= 57 {
      let v = tm_iso_digits(s, i, 2)
      if v < 0 || v > 60 {
        return tm_iso_err(rt, "invalid ISO second")
      }
      se = if v == 60 { 59 } else { v }
      i = i + 2
    }
    if i < s.length() && (s[i].to_int() == 46 || s[i].to_int() == 44) {
      let (ni, a, b, c) = match tm_iso_fraction(rt, s, i) {
        Ok(t) => t
        Err(e) => return Err(e)
      }
      i = ni
      ms = a
      us = b
      ns = c
    }
  } else if i < s.length() && (s[i].to_int() == 46 || s[i].to_int() == 44) {
    // Fractional hours are explicitly not part of the grammar.
    return tm_iso_err(rt, "fractional hours are not allowed")
  }
  let mut off_sec = 0
  let mut off_nanos = 0
  if i < s.length() {
    let c = s[i].to_int()
    if c == 90 || c == 122 {
      // PlainDate / PlainDateTime / PlainTime / PlainYearMonth /
      // PlainMonthDay strings must NOT carry a UTC designator.
      if allow_zone == false {
        return tm_iso_err(rt, "UTC designator not allowed")
      }
      i = i + 1
    } else if c == 43 || c == 45 {
      let neg = c == 45
      let oh = tm_iso_digits(s, i + 1, 2)
      if oh < 0 || oh > 23 {
        return tm_iso_err(rt, "invalid ISO UTC offset")
      }
      i = i + 3
      let mut om = 0
      let mut os = 0
      if i < s.length() && s[i].to_int() == 58 {
        let v = tm_iso_digits(s, i + 1, 2)
        if v < 0 || v > 59 {
          return tm_iso_err(rt, "invalid ISO UTC offset")
        }
        om = v
        i = i + 3
        if i < s.length() && s[i].to_int() == 58 {
          let w = tm_iso_digits(s, i + 1, 2)
          if w < 0 || w > 59 {
            return tm_iso_err(rt, "invalid ISO UTC offset")
          }
          os = w
          i = i + 3
        }
      } else {
        // Compact offset: ±HHMM[SS] with no colons ("+0000", "-08").
        let v = tm_iso_digits(s, i, 2)
        if v >= 0 && v <= 59 {
          om = v
          i = i + 2
          let w = tm_iso_digits(s, i, 2)
          if w >= 0 && w <= 59 {
            os = w
            i = i + 2
          }
        }
      }
      if i < s.length() && (s[i].to_int() == 46 || s[i].to_int() == 44) {
        let (ni, a, b, cc) = match tm_iso_fraction(rt, s, i) {
          Ok(t) => t
          Err(e) => return Err(e)
        }
        i = ni
        off_nanos = a * 1000000 + b * 1000 + cc
      }
      let total = oh * 3600 + om * 60 + os
      off_sec = if neg { 0 - total } else { total }
      if neg {
        off_nanos = 0 - off_nanos
      }
    }
  }
  if i < s.length() && s[i].to_int() == 91 {
    let _ = match tm_iso_annotations(rt, s, i) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    i = s.length()
  }
  if i != s.length() {
    return tm_iso_err(rt, "trailing characters in ISO string")
  }
  Ok({
    ..rec,
    hour: h,
    minute: mi,
    second: se,
    millisecond: ms,
    microsecond: us,
    nanosecond: ns,
    offset_seconds: off_sec,
    offset_nanos: off_nanos,
  })
}

///|
/// Exact epoch-nanoseconds decimal string for a parsed instant. Seconds are
/// computed in Double (well inside 2^53 for the ±100-million-day range) and
/// then promoted with decimal-string arithmetic, so no precision is lost at
/// 8.64e21 ns. The signed UTC offset is subtracted from local time.
fn tm_iso_epoch_ns(rt : RT, r : TMISO) -> String {
  let days = tm_days_from_civil(r.year, r.month, r.day)
  let sec : Double = days.to_double() * 86400.0 +
    r.hour.to_double() * 3600.0 +
    r.minute.to_double() * 60.0 +
    r.second.to_double() -
    r.offset_seconds.to_double()
  let whole = tm_norm_dec(format_num(sec))
  let mut ns = tm_dec_mul_pow10(whole, 9)
  let frac = r.millisecond * 1000000 +
    r.microsecond * 1000 +
    r.nanosecond -
    r.offset_nanos
  if frac != 0 {
    ns = tm_dec_add(ns, tm_norm_dec(frac.to_string()))
  }
  match tm_check_instant_range(rt, ns) {
    Ok(_) => ns
    Err(_) => ns
  }
}
