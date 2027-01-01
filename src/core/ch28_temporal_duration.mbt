///|
/// ECMA-262 clause 28 — exact Duration arithmetic primitives.
///
/// Temporal instants live at ±8.64e21 epoch nanoseconds, which no 32- or
/// 64-bit integer (and no Double at nanosecond resolution) can hold. This
/// module keeps every intermediate quantity as a canonical signed decimal
/// STRING and implements long division / multiplication by small integer
/// factors with exact Double arithmetic (all intermediate values stay
/// below 2^53). No BigInt library and no third-party dependency is used.
///
/// Module boundary: this file owns arithmetic only. It never reads a
/// runtime object, an internal slot, or an options bag; callers pass plain
/// numbers/strings. The operation layer (ch28_temporal_round.mbt) owns
/// option parsing and object construction.

///|
/// Negate a canonical decimal string. Zero has no sign.
fn tm_dec_neg(s : String) -> String {
  if s == "0" || s.length() == 0 {
    return "0"
  }
  if s[0].to_int() == 45 {
    slice_str(s, 1, s.length())
  } else {
    "-" + s
  }
}

///|
/// Subtract two canonical decimals.
fn tm_dec_sub(a : String, b : String) -> String {
  tm_dec_add(a, tm_dec_neg(b))
}

///|
/// Absolute value of a canonical decimal string.
fn tm_dec_abs(s : String) -> String {
  if s.length() > 0 && s[0].to_int() == 45 {
    slice_str(s, 1, s.length())
  } else {
    s
  }
}

///|
/// Exact division of a canonical signed decimal by a positive integral
/// factor `d` (d ≤ 8.64e14, so every step is exact in Double). Returns the
/// truncated-toward-zero quotient as a canonical decimal string and the
/// signed remainder. This is the workhorse behind RoundDuration: the
/// remainder decides ceil/floor/half* rounding without ever materialising
/// a 22-digit nanosecond value in a lossy numeric type.
fn tm_dec_div_small(s : String, d : Double) -> (String, Double) {
  let neg = s.length() > 0 && s[0].to_int() == 45
  let body = tm_dec_abs(s)
  let mut rem = 0.0
  let mut out = ""
  let mut i = 0
  while i < body.length() {
    let cur = rem * 10.0 + (body[i].to_int() - 48).to_double()
    let qd = floor_d(cur / d)
    rem = cur - qd * d
    out = out + char_of(48 + qd.to_int())
    i = i + 1
  }
  let q = tm_norm_dec(out)
  let qs = if neg && q != "0" { "-" + q } else { q }
  let r = if neg { 0.0 - rem } else { rem }
  (qs, r)
}

///|
/// Exact multiplication of a canonical signed decimal by a small positive
/// integral factor. Used to rescale a rounded quotient back from
/// `smallestUnit × roundingIncrement` units to `smallestUnit` units.
fn tm_dec_mul_small(s : String, d : Double) -> String {
  let neg = s.length() > 0 && s[0].to_int() == 45
  let body = tm_dec_abs(s)
  let mut out = ""
  let mut carry = 0.0
  let mut i = body.length() - 1
  while i >= 0 {
    let cur = (body[i].to_int() - 48).to_double() * d + carry
    let low = cur - floor_d(cur / 10.0) * 10.0
    out = low.to_int().to_string() + out
    carry = floor_d(cur / 10.0)
    i = i - 1
  }
  while carry >= 1.0 {
    let low = carry - floor_d(carry / 10.0) * 10.0
    out = low.to_int().to_string() + out
    carry = floor_d(carry / 10.0)
  }
  let q = tm_norm_dec(out)
  if neg && q != "0" {
    "-" + q
  } else {
    q
  }
}

///|
/// Exact signed decimal integer -> nearest IEEE-754 binary64 (ties to
/// even), i.e. 𝔽 of a mathematical value. 28.x CreateTemporalDuration
/// stores each balanced Duration field as a Double, so an exact decimal
/// quotient must be rounded like the spec, not accumulated digit by digit
/// (that gives ...556 for 18446744073709553). bi_twos_bits gives the exact
/// bit array; the top 53 bits are the significand, bit shift-1 is guard,
/// the rest is sticky.
fn tm_dec_int_to_double(s : String) -> Double {
  let neg = s.length() > 0 && s[0].to_int() == 45
  let body = tm_dec_abs(s)
  if body == "0" {
    return 0.0
  }
  let bits = bi_twos_bits(body, 0)
  let n = bits.length()
  let mut m = 0.0
  let mut shift = 0
  let mut i = n - 1
  if n > 53 {
    shift = n - 53
    while i >= shift {
      m = m * 2.0 + bits[i].to_double()
      i = i - 1
    }
    let gbit = bits[i]
    let mut sticky = false
    i = i - 1
    while i >= 0 {
      if bits[i] != 0 {
        sticky = true
      }
      i = i - 1
    }
    let odd = m - floor_d(m / 2.0) * 2.0 == 1.0
    if gbit == 1 && (sticky || odd) {
      m = m + 1.0
    }
    if m >= 9007199254740992.0 {
      m = m / 2.0
      shift = shift + 1
    }
  } else {
    while i >= 0 {
      m = m * 2.0 + bits[i].to_double()
      i = i - 1
    }
  }
  let mut r = m
  let mut j = 0
  while j < shift {
    r = r * 2.0
    j = j + 1
  }
  if neg {
    0.0 - r
  } else {
    r
  }
}

///|
/// Convert a canonical decimal to a JS Number, matching the spec's
/// "mathematical value rounded to the nearest Double" for Duration fields.
fn tm_dec_number(s : String) -> Double {
  match tm_dec_to_double(s) {
    Some(d) => d
    None => 0.0
  }
}

///|
/// Nanoseconds in one TemporalUnit. Calendar units (year/month) have no
/// fixed length and are reported as -1.0 so the operation layer can route
/// them through the relative calendar algorithm instead.
fn tm_unit_ns(u : String) -> Double {
  match u {
    "nanosecond" | "nanoseconds" => 1.0
    "microsecond" | "microseconds" => 1000.0
    "millisecond" | "milliseconds" => 1000000.0
    "second" | "seconds" => 1000000000.0
    "minute" | "minutes" => 60000000000.0
    "hour" | "hours" => 3600000000000.0
    "day" | "days" => 86400000000000.0
    "week" | "weeks" => 604800000000000.0
    _ => -1.0
  }
}

///|
/// Ordinal of a TemporalUnit, coarse → fine. Used to enforce that
/// `largestUnit` is never finer than `smallestUnit` (28.x GetDifferenceSettings).
fn tm_unit_rank(u : String) -> Int32 {
  match u {
    "year" | "years" => 0
    "month" | "months" => 1
    "week" | "weeks" => 2
    "day" | "days" => 3
    "hour" | "hours" => 4
    "minute" | "minutes" => 5
    "second" | "seconds" => 6
    "millisecond" | "milliseconds" => 7
    "microsecond" | "microseconds" => 8
    _ => 9
  }
}

///|
/// Canonical name of a unit at a given rank (coarse → fine).
fn tm_unit_at(r : Int32) -> String {
  let names : Array[String] = [
    "year", "month", "week", "day", "hour", "minute", "second", "millisecond", "microsecond",
    "nanosecond",
  ]
  if r >= 0 && r < names.length() {
    names[r]
  } else {
    "nanosecond"
  }
}

///|
/// 28.x default `largestUnit` when the option is "auto"/undefined.
fn tm_default_largest(cname : String) -> String {
  match cname {
    "PlainTime" | "ZonedDateTime" => "hour"
    "Instant" => "second"
    "PlainYearMonth" => "year"
    _ => "day"
  }
}

///|
/// Convert a Double that is an exact integer below 2^53 to a canonical
/// decimal string (used for time-of-day nanoseconds, which never exceed
/// 8.64e13).
fn tm_int_dec(d : Double) -> String {
  // 7.1.12.1 Number::toString emits the SHORTEST decimal that round-trips,
  // which for integral Doubles >= 2**53 need not equal the Double's exact
  // mathematical value (9007199254740990976 prints as ...991000, off by
  // 24). Duration fields must use ℝ(𝔽(x)), so take the exact integer.
  match bi_double_exact_dec(d) {
    Some(x) => x
    None => tm_norm_dec(format_num(d))
  }
}

///|
/// Nanoseconds of a fixed UTC offset time-zone identifier ("+01:00",
/// "-02:30"). Named zones (no host time-zone database in a zero-dependency
/// engine) are treated as UTC.
fn tm_fixed_offset_ns(tz : String) -> Double {
  if tz.length() == 3 && (tz[0].to_int() == 43 || tz[0].to_int() == 45) {
    let h = (tz[1].to_int() - 48) * 10 + (tz[2].to_int() - 48)
    if tz[1].to_int() < 48 || tz[2].to_int() > 57 || h > 23 {
      return 0.0
    }
    let v = (h * 3600).to_double() * 1000000000.0
    return if tz[0].to_int() == 45 { 0.0 - v } else { v }
  }
  if tz.length() != 6 ||
    (tz[0].to_int() != 43 && tz[0].to_int() != 45) ||
    tz[3].to_int() != 58 {
    return 0.0
  }
  let h = (tz[1].to_int() - 48) * 10 + (tz[2].to_int() - 48)
  let mi = (tz[4].to_int() - 48) * 10 + (tz[5].to_int() - 48)
  if h > 23 ||
    mi > 59 ||
    tz[1].to_int() < 48 ||
    tz[2].to_int() > 57 ||
    tz[4].to_int() < 48 ||
    tz[5].to_int() > 57 {
    return 0.0
  }
  let v = (h * 3600 + mi * 60).to_double() * 1000000000.0
  if tz[0].to_int() == 45 {
    0.0 - v
  } else {
    v
  }
}

///|
/// Exact "epoch nanoseconds" of a Temporal object. Date-based types use
/// the proleptic Gregorian day count × 86400e9 plus their time-of-day;
/// Instant / ZonedDateTime use their stored [[EpochNanoseconds]] decimal;
/// PlainTime uses a synthetic same-day epoch (differences are still exact).
fn tm_point_ns(rt : RT, id : Int32, cname : String) -> String {
  // Only Instant is a pure absolute time. ZonedDateTime instances created
  // from an ISO string carry their local fields plus a fixed offset; using
  // the local fields keeps differences exact for fixed-offset zones and
  // avoids the placeholder epoch slot used by the conversion layer.
  if cname == "Instant" {
    return match tm_get(rt, id, "_ns") {
      VStr(s) => s
      _ => "0"
    }
  }
  let (secs, nanos) = tm_plain_time_pair(rt, id)
  let time_ns = tm_dec_add(
    tm_dec_mul_pow10(tm_int_dec(secs.to_double()), 9),
    tm_norm_dec(nanos.to_string()),
  )
  if cname == "PlainTime" {
    return time_ns
  }
  let y = tm_num_field(rt, id, "year")
  let mo = tm_num_field(rt, id, "month")
  let d = tm_num_field(rt, id, "day")
  let day = if mo == 0 || d == 0 { 0 } else { tm_days_from_civil(y, mo, d) }
  let local_ns = tm_dec_add(
    tm_dec_mul_small(tm_norm_dec(day.to_string()), 86400000000000.0),
    time_ns,
  )
  if cname == "ZonedDateTime" {
    // local = epoch + offset, hence epoch = local - offset.
    let tz = match tm_get(rt, id, "timeZoneId") {
      VStr(t) => t
      _ => "UTC"
    }
    return tm_dec_sub(local_ns, tm_int_dec(tm_fixed_offset_ns(tz)))
  }
  local_ns
}

///|
/// Exact (year, month, day) of a Temporal object for relative calendar
/// differences. Instant / ZonedDateTime fall back to the ISO fields of
/// their epoch instant; PlainTime has no date so a fixed epoch is used.
fn tm_point_date(rt : RT, id : Int32, cname : String) -> (Int32, Int32, Int32) {
  if cname == "PlainTime" {
    return (1970, 1, 1)
  }
  let y = tm_num_field(rt, id, "year")
  let mo = tm_num_field(rt, id, "month")
  let d = tm_num_field(rt, id, "day")
  // 28.x / test262 argument-string-limits.js: a PlainYearMonth difference
  // is taken between the FIRST DAYS of the two months. The "day" slot is
  // the referenceISODay (which a string like "+275760-09-30" sets to 30)
  // and must not drive the ISODateWithinLimits check of the endpoint.
  let point_cal = match tm_get(rt, id, "calendarId") {
    VStr(c) => c
    _ => "iso8601"
  }
  // A 13-month calendar's last month is ordinal 13 (coptic M13, hebrew
  // leap-year M12); the ISO 12-month bound dropped it to the (1970,1,1)
  // fallback and made both endpoints of the difference equal.
  if cname == "PlainYearMonth" && mo >= 1 &&
    mo <= tm_cal_months_in_year(point_cal, y) {
    return (y, mo, 1)
  }
  if mo >= 1 && mo <= tm_cal_months_in_year(point_cal, y) && d >= 1 {
    return (y, mo, d)
  }
  if cname == "Instant" || cname == "ZonedDateTime" {
    let ns = match tm_get(rt, id, "_ns") {
      VStr(s) => s
      _ => "0"
    }
    // lumen zoned_local(ns, zone_offset(tz, ns)): a ZonedDateTime's ISO
    // date is the LOCAL date, i.e. epoch + fixed-offset. Using the raw
    // UTC civil date made a +01:00 ZDT difference lose two days
    // (ZonedDateTime/prototype/since/does-not-include-higher-units-than-
    // necessary.js).
    let off = if cname == "ZonedDateTime" {
      tm_zdt_annotation_offset_seconds(tm_zdt_tzid(rt, id)).to_double()
    } else {
      0.0
    }
    let (q, _) = tm_dec_div_small(ns, 1000000000.0)
    let sec = tm_dec_number(q) + off
    let days = floor_d(sec / 86400.0).to_int()
    return tm_civil_from_days(days)
  }
  (1970, 1, 1)
}

///|
/// 28.x exact-time rounding: "up" is towards the END of time and "down"
/// towards the BEGINNING of time, never towards the Unix epoch or ISO
/// year 0 (tc39/proposal-temporal #2423). Unlike Duration.round, `floor`
/// and `trunc` coincide here, and so do `ceil` and `expand`.
/// `q` is the truncated-towards-zero quotient and `r` the SIGNED
/// remainder, so delta -1 / +1 are absolute timeline directions.
fn tm_apply_rounding_exact(
  q : String,
  r : Double,
  div : Double,
  mode : String,
) -> String {
  let ar = if r < 0.0 { 0.0 - r } else { r }
  let twice = 2.0 * ar
  let mut delta = 0
  if mode == "floor" || mode == "trunc" {
    if r < 0.0 {
      delta = -1
    }
  } else if mode == "ceil" || mode == "expand" {
    if r > 0.0 {
      delta = 1
    }
  } else if twice > div {
    if r > 0.0 {
      delta = 1
    } else if r < 0.0 {
      delta = -1
    }
  } else if twice == div {
    if mode == "halfFloor" || mode == "halfTrunc" {
      if r < 0.0 {
        delta = -1
      }
    } else if mode == "halfCeil" || mode == "halfExpand" {
      if r > 0.0 {
        delta = 1
      }
    } else {
      // halfEven: ties go to the even neighbour.
      let n = tm_dec_number(q)
      if n - floor_d(n / 2.0) * 2.0 != 0.0 {
        if r > 0.0 {
          delta = 1
        } else if r < 0.0 {
          delta = -1
        }
      }
    }
  }
  if delta == 0 {
    return q
  }
  let d = if delta > 0 { "1" } else { "-1" }
  tm_dec_add(q, d)
}

///|
/// Apply a spec rounding mode to a truncated quotient `q` with signed
/// remainder `r` over divisor `div`. The result is `q` ± 1 (or `q`) as a
/// canonical decimal. `sign` is the sign of the original difference.
///|
/// 28.x GetUnsignedRoundingMode (lumen temporal.rs::round_up_rational):
/// when the quantity being rounded is an ABSOLUTE progress along a
/// negative duration, ceils/floors swap relative to the number line.
/// The engine's tm_apply_rounding works on a signed quotient with a
/// signed remainder, so on the absolute axis the mode must be negated
/// first. Symmetric modes (expand / trunc / halfExpand / halfTrunc /
/// halfEven) are unchanged.
fn tm_unsigned_round_mode(mode : String, is_negative : Bool) -> String {
  if is_negative == false {
    return mode
  }
  match mode {
    "floor" => "ceil"
    "ceil" => "floor"
    "halfFloor" => "halfCeil"
    "halfCeil" => "halfFloor"
    _ => mode
  }
}

///|
///|
/// 28.x TotalDuration: the result is 𝔽(rational), i.e. the NEAREST Double
/// to the exact quotient num/den, with ties to even. lumen's
/// temporal.rs::ratio_to_f64 scales by powers of two until the integer
/// quotient sits in [2**52, 2**53), then rounds once. Doing
/// `tm_dec_number(q) + r/den` instead rounds TWICE and loses an ulp
/// (Duration/prototype/total/precision-exact-mathematical-values-*).
fn tm_ratio_to_f64(num : String, den : Double) -> Double {
  if num == "0" {
    return 0.0
  }
  let neg = num[0].to_int() == 45
  let mut n = tm_dec_abs(num)
  // den is always an exact integral Double (a Temporal unit length).
  // Work ENTIRELY in the exact decimal-string domain: tm_dec_div_small
  // used a Double-domain long division whose `rem * 10 + digit` exceeds
  // 2**53 for unit lengths near 2.7e15, costing one ulp in
  // total/precision-exact-mathematical-values-5.js (42/31 gave
  // 1.3548387096774195 instead of 1.3548387096774193).
  let mut d = tm_int_dec(den)
  let mut exp = 0
  let lo = "4503599627370496"
  let hi = "9007199254740992"
  let (q0, r0) = bi_divmod(n, d)
  let mut q = q0
  let mut r = r0
  while tm_dec_cmp(q, lo) < 0 {
    n = tm_dec_mul_small(n, 2.0)
    exp = exp - 1
    let (a, b) = bi_divmod(n, d)
    q = a
    r = b
  }
  while tm_dec_cmp(q, hi) >= 0 {
    d = tm_dec_mul_small(d, 2.0)
    exp = exp + 1
    let (a, b) = bi_divmod(n, d)
    q = a
    r = b
  }
  let two_r = tm_dec_mul_small(r, 2.0)
  let cmp = tm_dec_cmp(two_r, d)
  let odd = (q[q.length() - 1].to_int() - 48) % 2 == 1
  let m = tm_dec_number(q) +
    (if cmp > 0 || (cmp == 0 && odd) { 1.0 } else { 0.0 })
  let mut val = m
  while exp > 0 {
    val = val * 2.0
    exp = exp - 1
  }
  while exp < 0 {
    val = val / 2.0
    exp = exp + 1
  }
  if neg { 0.0 - val } else { val }
}

///|
fn tm_apply_rounding(
  q : String,
  r : Double,
  div : Double,
  mode : String,
  sign : Double,
) -> String {
  let ar = if r < 0.0 { 0.0 - r } else { r }
  let twice = 2.0 * ar
  let up = if mode == "trunc" {
    false
  } else if mode == "floor" {
    r < 0.0
  } else if mode == "ceil" {
    r > 0.0
  } else if mode == "expand" {
    ar > 0.0
  } else if mode == "halfExpand" {
    twice >= div
  } else if mode == "halfTrunc" {
    twice > div
  } else if mode == "halfFloor" {
    if twice > div {
      true
    } else if twice == div {
      r < 0.0
    } else {
      false
    }
  } else if mode == "halfCeil" {
    if twice > div {
      true
    } else if twice == div {
      r > 0.0
    } else {
      false
    }
    // halfEven: ties go to the even neighbour.
  } else if twice > div {
    true
  } else if twice == div {
    let n = tm_dec_number(q)
    n - floor_d(n / 2.0) * 2.0 != 0.0
  } else {
    false
  }
  if up == false {
    return q
  }
  let delta = if sign >= 0.0 { "1" } else { "-1" }
  tm_dec_add(q, delta)
}

///|
/// Decompose a quantity expressed in `smallestUnit` units into the ten
/// Duration fields, from `largest_rank` down to `smallest_rank`. Every
/// field inherits the sign of the whole difference, as required by
/// 28.x (all Duration fields of a difference share one sign).
fn tm_decompose(
  q : String,
  largest_rank : Int32,
  smallest_rank : Int32,
  sign : Double,
) -> Array[Double] {
  let fields : Array[Double] = [
    0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
  ]
  let smallest_ns = tm_unit_ns(tm_unit_at(smallest_rank))
  let mut remaining = tm_dec_abs(q)
  let mut r = largest_rank
  // BalanceTimeDuration only balances down to `smallestUnit`; finer
  // units are exactly zero in the result. Iterating past smallest_rank
  // produced ratio < 1 and crashed the exact decimal long division.
  while r <= smallest_rank {
    let unit_ns = tm_unit_ns(tm_unit_at(r))
    if unit_ns < 0.0 || unit_ns < smallest_ns {
      // Calendar units are handled by the relative-date path; units
      // finer than smallestUnit cannot hold a balanced remainder.
      r = r + 1
      continue
    }
    let ratio = unit_ns / smallest_ns
    let (whole, rem) = tm_dec_div_small(remaining, ratio)
    fields[r] = tm_dec_number(whole) * sign
    remaining = tm_int_dec(rem)
    r = r + 1
  }
  fields
}

///|
/// Materialise a Duration object from its ten numeric fields. The caller
/// has already normalised signs; this function only creates the brand and
/// writes the hidden slots.
fn tm_make_duration(rt : RT, f : Array[Double]) -> Value {
  let nid = obj_id_of(tm_new(rt, "Duration"))
  let keys = tm_dur_keys()
  let mut i = 0
  while i < keys.length() {
    // 28.x: a difference of zero must produce +0, never -0. All fields
    // share the sign of the whole duration, so multiplying a zero field
    // by -1 would otherwise leak IEEE-754 negative zero and fail
    // assert.sameValue on "years result: Expected SameValue(-0, 0)".
    tm_set(rt, nid, keys[i], VNum(if f[i] == 0.0 { 0.0 } else { f[i] }))
    i = i + 1
  }
  VObj(nid)
}
