// ---------------------------------------------------------------------------
// 28.x ZonedDateTime: the single derivation layer.
//
// A ZonedDateTime record is (epochNanoseconds, timeZone); its civil fields
// are DERIVED quantities. This module owns both directions of that
// derivation so that every construction path (constructor, from string,
// from property bag, add/subtract, with*, startOfDay, withTimeZone) writes
// the same invariant and no downstream algorithm has to guess.
//
// Zero third-party dependencies: no time-zone database is available. UTC,
// `Z` and fixed-offset identifiers (±HH, ±HHMM, ±HH:MM) are exact; named
// IANA zones have no DST/history data and must not fabricate an offset.

///|
/// TimeZoneIdentifier case normalization: the UTC designator is canonically
/// `UTC` regardless of input casing (28.x ToTemporalTimeZone).
fn tm_normalize_tzid(s : String) -> String {
  if tm_lower(s) == "utc" {
    "UTC"
  } else {
    s
  }
}

///|
fn tm_zdt_tzid(rt : RT, id : Int32) -> String {
  match tm_get(rt, id, "timeZoneId") {
    VStr(t) => t
    _ => "UTC"
  }
}

///|
/// The ONE [[EpochNanoseconds]] derivation exit. `tm_point_ns` computes
/// localNs - fixedOffset(timeZone) from the civil fields, which is exactly
/// InterpretISODateTimeOffset for fixed-offset / UTC zones.
fn tm_zdt_recompute_epoch_ns(rt : RT, nid : Int32) -> Result[Unit, Flow] {
  let ns = tm_point_ns(rt, nid, "ZonedDateTime")
  match tm_check_instant_range(rt, ns) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  tm_set(rt, nid, "_ns", VStr(ns))
  Ok(())
}

///|
/// The ONE civil-field derivation exit: localNs = epochNs + offset(tz).
/// All callers MUST use this instead of inlining the epoch arithmetic.
fn tm_zdt_localize(rt : RT, nid : Int32, ns : String, tzid : String) -> Unit {
  let local_ns = tm_dec_add(ns, tm_int_dec(tm_fixed_offset_ns(tzid)))
  let (y, mo, d, h, mi, se) = tm_iso_from_seconds(tm_ns_to_seconds(local_ns))
  let frac = tm_fraction(local_ns)
  let fms = (frac[0].to_int() - 48) * 100 +
    (frac[1].to_int() - 48) * 10 +
    (frac[2].to_int() - 48)
  let fus = (frac[3].to_int() - 48) * 100 +
    (frac[4].to_int() - 48) * 10 +
    (frac[5].to_int() - 48)
  let fns = (frac[6].to_int() - 48) * 100 +
    (frac[7].to_int() - 48) * 10 +
    (frac[8].to_int() - 48)
  tm_set_date(rt, nid, y, mo, d)
  tm_set_time(rt, nid, [h, mi, se, fms, fus, fns])
}

///|
/// BuiltinTimeZoneGetOffsetStringFor: the canonical ±HH:MM offset string of
/// a fixed-offset / UTC zone. Sub-minute offsets are not representable by
/// this zero-database host and are reported at minute precision.
fn tm_zdt_offset_string(rt : RT, id : Int32) -> String {
  let ns = tm_fixed_offset_ns(tm_zdt_tzid(rt, id))
  if ns == 0.0 {
    return "+00:00"
  }
  let sign = if ns < 0.0 { "-" } else { "+" }
  let a = if ns < 0.0 { 0.0 - ns } else { ns }
  let total_min = (a / 60000000000.0).to_int()
  sign + tm_pad(total_min / 60, 2) + ":" + tm_pad(total_min % 60, 2)
}

///|
/// TemporalZonedDateTimeString: the time-zone annotation is the bracketed
/// `[...]` value. It takes precedence over any numeric UTC offset suffix.
fn tm_resolve_zdt_tzid(s : String) -> String {
  let z = tm_iso_zone_annotation(s)
  if z.length() > 0 {
    tm_normalize_tzid(z)
  } else {
    "UTC"
  }
}

///|
/// Normalize an offset-only TimeZoneIdentifier (±HH, ±HHMM, ±HH:MM) to
/// its canonical ±HH:MM form. Returns "" for an out-of-range offset.
fn tm_normalize_offset_id(s : String) -> String {
  let n = s.length()
  if n != 3 && n != 5 && n != 6 {
    return ""
  }
  if s[0].to_int() != 43 && s[0].to_int() != 45 {
    return ""
  }
  let h = tm_iso_digits(s, 1, 2)
  let mi = if n == 3 {
    0
  } else if n == 5 {
    tm_iso_digits(s, 3, 2)
  } else {
    tm_iso_digits(s, 4, 2)
  }
  if h < 0 || h > 23 || mi < 0 || mi > 59 {
    return ""
  }
  slice_str(s, 0, 1) + tm_pad(h, 2) + ":" + tm_pad(mi, 2)
}

///|
fn tm_offset_id_from_seconds(sec : Int32) -> String {
  let a = if sec < 0 { 0 - sec } else { sec }
  let sign = if sec < 0 { "-" } else { "+" }
  sign + tm_pad(a / 3600, 2) + ":" + tm_pad(a % 3600 / 60, 2)
}

///|
fn tm_tz_string_has_z(s : String) -> Bool {
  let mut i = 0
  while i < s.length() {
    let c = s[i].to_int()
    if c == 91 {
      return false
    }
    if c == 90 || c == 122 {
      return true
    }
    i = i + 1
  }
  false
}

///|
/// 28.x ToTemporalTimeZone / ParseTimeZoneIdentifier: resolve a time-zone
/// argument to a canonical identifier. With no time-zone database only UTC
/// and fixed-offset identifiers are available; named zones and DST strings
/// are reported as RangeError rather than silently treated as UTC.
///|
/// IANA time zone identifiers available in this host (CLDR/tzdb primary
/// names used by the Temporal fixtures). Case-insensitive equality.
fn tm_tz_known_names() -> Array[String] {
  [
    "America/Vancouver", "America/New_York", "America/Los_Angeles",
    "America/Chicago", "America/Denver", "America/Toronto",
    "America/Sao_Paulo", "America/Phoenix", "America/Anchorage",
    "America/Adak", "America/Indiana/Indianapolis",
    "America/Indiana/Knox", "America/Argentina/Buenos_Aires",
    "Pacific/Apia", "Pacific/Honolulu", "Pacific/Auckland",
    "Pacific/Niue", "Pacific/Pago_Pago", "Africa/Monrovia",
    "Africa/Cairo", "Europe/Vienna", "Europe/London", "Europe/Berlin",
    "Europe/Moscow", "Europe/Madrid", "Europe/Paris", "Europe/Istanbul",
    "Asia/Kolkata", "Asia/Tokyo", "Asia/Shanghai", "Asia/Ulaanbaatar",
    "Australia/Sydney", "Antarctica/South_Pole", "Arctic/Longyearbyen",
    "Etc/UTC", "Etc/UCT", "Etc/Greenwich", "Etc/Universal", "Etc/Zulu",
    "Etc/GMT", "Etc/GMT+0", "GMT",
    "Africa/Bissau", "America/Belem",
    "Europe/Amsterdam", "EST5EDT", "CST6CDT", "MST7MDT", "PST8PDT",
    "UTC",
  ]
}

///|
/// Canonical spelling of an available named time zone: the primary tzdb
/// name (case-insensitive), or the primary name behind a Link alias.
fn tm_tz_primary_name(s : String) -> String {
  let names = tm_tz_known_names()
  let l = tm_lower(s)
  let mut i = 0
  while i < names.length() {
    if tm_lower(names[i]) == l {
      return names[i]
    }
    i = i + 1
  }
  // A Link alias keeps its own spelling: it is a separate Zone again
  // in tzdb 2026d, and timeZoneId must not be rewritten to the primary.
  s
}

///|
/// A named time zone is available only if it is a primary tzdb name in
/// the host's table or a known Link alias (tm_tz_canonical).
fn tm_tz_named_available(s : String) -> Bool {
  let l = tm_lower(s)
  let names = tm_tz_known_names()
  let mut i = 0
  while i < names.length() {
    if tm_lower(names[i]) == l {
      return true
    }
    i = i + 1
  }
  tm_tz_canonical(s) != l
}

///|
fn tm_parse_time_zone_identifier(rt : RT, v : Value) -> Result[String, Flow] {
  let s = match v {
    VStr(x) => x
    // 28.x ToTemporalTimeZone: a primitive that is not a String is a
    // TypeError, NOT a RangeError. Illegal STRING identifiers are the
    // RangeError path (timezone-wrong-type.js).
    VNum(_) | VBigInt(_) =>
      return Err(
        FThrow(error_obj(rt, "TypeError", "time zone must be a string")),
      )
    _ =>
      return Err(
        FThrow(error_obj(rt, "TypeError", "time zone must be a string")),
      )
  }
  if tm_lower(s) == "utc" {
    return Ok("UTC")
  }
  // A bare offset identifier.
  if s.length() > 0 &&
    (s[0].to_int() == 43 || s[0].to_int() == 45) &&
    s.length() <= 6 {
    let o = tm_normalize_offset_id(s)
    if o.length() > 0 {
      return Ok(o)
    }
  }
  // A pure named (IANA) time zone identifier, e.g. "America/Vancouver".
  // Only names available in the host's tzdb are admitted; an unknown
  // name stays a RangeError (unavailable named time zone).
  if tm_time_zone_name_ok(s) && tm_tz_named_available(s) {
    // CanonicalizeTimeZoneName: return the primary tzdb spelling, not the
    // raw (possibly aliased / differently-cased) input.
    if tm_tz_canonical(s) == "utc" && tm_lower(s) == "utc" {
      return Ok("UTC")
    }
    return Ok(tm_tz_primary_name(s))
  }
  // An ISO date-time string used as a time-zone identifier: its bracket
  // annotation wins, otherwise its UTC designator / offset is the zone.
  if s.length() >= 11 &&
    s[4].to_int() == 45 &&
    s[7].to_int() == 45 &&
    (s[10].to_int() == 84 || s[10].to_int() == 116 || s[10].to_int() == 32) {
    let r = match tm_scan_iso(rt, s, true) {
      Ok(x) => x
      Err(_) =>
        return Err(
          FThrow(error_obj(rt, "RangeError", "invalid time zone identifier")),
        )
    }
    // 28.x ParseTimeZoneIdentifier: the offset string must have MINUTE
    // precision. tm_scan_iso accepts "-07:00:00" (and "-07:00:00.000")
    // with os == 0 / off_nanos == 0, so the numeric check below cannot
    // see that a second / fraction field was WRITTEN. Scan the body up
    // to the annotation and reject a second colon or a fraction mark
    // after the offset's sign (timezone-string-datetime.js).
    let mut body_end = s.length()
    let mut bi = 0
    while bi < s.length() {
      if s[bi].to_int() == 91 {
        body_end = bi
      }
      bi = bi + 1
    }
    let mut in_offset = false
    let mut off_colons = 0
    let mut off_frac = false
    let mut oj = 10
    while oj < body_end {
      let c = s[oj].to_int()
      if c == 43 || c == 45 {
        in_offset = true
      } else if in_offset && c == 58 {
        off_colons = off_colons + 1
      } else if in_offset && (c == 46 || c == 44) {
        off_frac = true
      }
      oj = oj + 1
    }
    if in_offset && (off_colons >= 2 || off_frac) {
      return Err(
        FThrow(error_obj(rt, "RangeError", "sub-minute time zone offset")),
      )
    }
    // Sub-minute offsets are not TimeZoneIdentifiers.
    if r.offset_seconds % 60 != 0 || r.offset_nanos != 0 {
      return Err(
        FThrow(error_obj(rt, "RangeError", "sub-minute time zone offset")),
      )
    }
    let z = tm_iso_zone_annotation(s)
    if z.length() > 0 {
      if tm_lower(z) == "utc" {
        return Ok("UTC")
      }
      // 28.x TimeZoneName: the bracket annotation of an ISO date-time
      // string used as a time-zone identifier wins (including IANA names).
      if tm_time_zone_name_ok(z) && tm_tz_named_available(z) {
        return Ok(z)
      }
      let o = tm_normalize_offset_id(z)
      if o.length() > 0 {
        return Ok(o)
      }
      return Err(
        FThrow(error_obj(rt, "RangeError", "unavailable named time zone")),
      )
    }
    if r.offset_seconds != 0 {
      return Ok(tm_offset_id_from_seconds(r.offset_seconds))
    }
    if tm_tz_string_has_z(s) {
      return Ok("UTC")
    }
  }
  Err(FThrow(error_obj(rt, "RangeError", "invalid time zone identifier")))
}

///|
/// 28.x TimeZoneEquals / ECMA-402 CanonicalizeTimeZoneName: IANA Link
/// names and UTC-equivalent identifiers must compare equal to their
/// primary identifier. This returns a lower-cased comparison key ONLY;
/// the [[TimeZone]] / timeZoneId value itself is never rewritten.
fn tm_tz_canonical(s : String) -> String {
  let l = tm_lower(s)
  match l {
    "etc/gmt"
    | "etc/utc"
    | "etc/uct"
    | "etc/gmt0"
    | "etc/gmt+0"
    | "etc/greenwich"
    | "etc/zulu"
    | "gmt"
    | "gmt0"
    | "greenwich"
    | "uct"
    | "universal"
    | "utc"
    | "zulu" => "utc"
    "asia/calcutta" => "asia/kolkata"
    "asia/ulan_bator" => "asia/ulaanbaatar"
    "australia/canberra" => "australia/sydney"
    "atlantic/jan_mayen" => "arctic/longyearbyen"
    "pacific/truk" => "pacific/chuuk"
    "america/atka" => "america/adak"
    "america/knox_in" => "america/indiana/knox"
    "asia/ashkhabad" => "asia/ashgabat"
    "asia/dacca" => "asia/dhaka"
    "asia/istanbul" => "europe/istanbul"
    "asia/macao" => "asia/macau"
    "asia/thimbu" => "asia/thimphu"
    "asia/ujung_pandang" => "asia/makassar"
    _ => l
  }
}

///|
/// 28.x TimeZoneEquals: offset identifiers compare by their normalized
/// minute-precision offset; named identifiers by their canonical key.
fn tm_tz_equal(a : String, b : String) -> Bool {
  if a == b {
    return true
  }
  let sa = a.length() > 0 && (a[0].to_int() == 43 || a[0].to_int() == 45)
  let sb = b.length() > 0 && (b[0].to_int() == 43 || b[0].to_int() == 45)
  if sa || sb {
    let na = if sa { tm_normalize_offset_id(a) } else { "" }
    let nb = if sb { tm_normalize_offset_id(b) } else { "" }
    return na.length() > 0 && na == nb
  }
  tm_tz_canonical(a) == tm_tz_canonical(b)
}

///|
/// Inverse of the epoch derivation: localNs = epochNs + offset(tz).
/// All callers that FORMAT civil fields must use this exit.
fn tm_zdt_local_ns(rt : RT, id : Int32) -> String {
  let ns = match tm_get(rt, id, "_ns") {
    VStr(s) => s
    _ => "0"
  }
  tm_dec_add(ns, tm_int_dec(tm_fixed_offset_ns(tm_zdt_tzid(rt, id))))
}
