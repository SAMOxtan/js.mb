// ---------------------------------------------------------------------------
// 28.x Duration relative-date axis (ToRelativeTemporalObject,
// AddDurationToDate / AddDurationToDateTime, DifferenceISODate,
// RoundDuration and TotalDuration with a relativeTo).
//
// Calendar units have no fixed length. The epoch-nanosecond axis used by
// the time-unit path is therefore not a valid truth source once years,
// months, weeks or days must be balanced against a civil date. This layer
// owns the single civil-axis derivation; the rest of clause 28 keeps its
// exact epoch axis for time units.
//
// Zero third-party dependencies: no time-zone database. A ZonedDateTime
// relativeTo is resolved with its exact UTC / fixed-offset semantics;
// named IANA zones never fabricate DST transitions.

///|
/// The resolved relative axis: an ISO civil date plus the time-of-day
/// fields of a PlainDateTime / ZonedDateTime relativeTo.
priv struct TMRel {
  year : Int32
  month : Int32
  day : Int32
  hour : Int32
  minute : Int32
  second : Int32
  millisecond : Int32
  microsecond : Int32
  nanosecond : Int32
  // Exact [[EpochNanoseconds]] of the resolved relative object (zoned),
  // or its local-axis nanosecond position (plain). Used by
  // IsValidEpochNanoseconds checks in RoundDuration / NudgeToCalendarUnit.
  epoch_ns : String
  // True when the relative object is a ZonedDateTime (epoch axis);
  // PlainDate / PlainDateTime use the civil ISO-date axis instead.
  zoned : Bool
}

///|
/// 28.x ToRelativeTemporalObject. `undefined` yields no axis; primitives
/// that cannot denote an ISO date-time are TypeError; a property bag goes
/// through the shared ToTemporalX conversion. A ZonedDateTime annotation
/// selects the zoned axis; calendar annotations other than iso8601 are
/// RangeError in the shared scanner.
fn tm_resolve_relative(rt : RT, v : Value) -> Result[TMRel?, Flow] {
  if v is VUndefined {
    return Ok(None)
  }
  match v {
    VNum(_) | VBigInt(_) | VBool(_) | VSymbol(_) | VNull =>
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "relativeTo must be a Temporal object or string",
          ),
        ),
      )
    _ => ()
  }
  // 28.x ParseTemporalRelativeToString: a UTC designator is only legal
  // inside a TemporalZonedDateTimeString, which REQUIRES a [time-zone]
  // annotation. `2019-11-01T00:00Z` alone must be a RangeError rather
  // than being resolved as a UTC ZonedDateTime (relativeto-string-invalid).
  match v {
    VStr(s) if tm_iso_zone_annotation(s).length() == 0 && tm_tz_string_has_z(s) =>
      return Err(
        FThrow(
          error_obj(
            rt, "RangeError", "date-time + Z without an IANA annotation",
          ),
        ),
      )
    _ => ()
  }
  let is_zdt = match v {
    VStr(s) => tm_iso_zone_annotation(s).length() > 0
    VObj(oid) if oid >= 0 && oid < rt.objs.length() =>
      // 28.x ToRelativeTemporalObject: a property bag carrying a
      // `timeZone` field is resolved as a ZonedDateTime, which runs the
      // existing offset validation in tm_to_temporal.
      rt.objs[oid].kind == tm_brand("ZonedDateTime") ||
      (
        rt.objs[oid].kind == "Object" &&
        (get_value_prop(rt, v, "timeZone") is VUndefined) == false
      )
    _ => false
  }
  let cname = if is_zdt { "ZonedDateTime" } else { "PlainDateTime" }
  // 28.x ToRelativeTemporalObject: InterpretISODateTimeOffset uses the
  // default offset option "reject", so a ±HH:MM body offset that disagrees
  // with the bracketed zone throws RangeError (relativeto-string-wrong-
  // offset.js). A UTC designator `Z` is exempt by tm_iso_body_offset_present,
  // so "1970-01-01T00:00Z[+01:00]" still resolves as an exact time.
  // 28.x ToRelativeTemporalObject (lumen temporal.rs::read_relative_to2):
  // an object that already carries a Temporal internal slot is returned
  // AS IS. Running it through ToTemporalX / PrepareTemporalFields would
  // observe Get(value, "calendar"), "day", "month", ... on a
  // PlainDate / ZonedDateTime / PlainDateTime instance, which the
  // order-of-operations fixtures explicitly forbid ("should not get
  // <property>"). Build the axis from the internal fields instead.
  let tid = match v {
    VObj(oid) => oid
    _ => -1
  }
  if tid >= 0 && tid < rt.objs.length() {
    let k = rt.objs[tid].kind
    let is_temporal = k == tm_brand("PlainDate") ||
      k == tm_brand("PlainDateTime") ||
      k == tm_brand("ZonedDateTime") ||
      k == tm_brand("PlainTime") ||
      k == tm_brand("PlainYearMonth") ||
      k == tm_brand("PlainMonthDay")
    if is_temporal {
      let r0 : TMRel = {
        year: tm_num_field(rt, tid, "year"),
        month: tm_num_field(rt, tid, "month"),
        day: tm_num_field(rt, tid, "day"),
        hour: tm_num_field(rt, tid, "hour"),
        minute: tm_num_field(rt, tid, "minute"),
        second: tm_num_field(rt, tid, "second"),
        millisecond: tm_num_field(rt, tid, "millisecond"),
        microsecond: tm_num_field(rt, tid, "microsecond"),
        nanosecond: tm_num_field(rt, tid, "nanosecond"),
        epoch_ns: "",
        zoned: k == tm_brand("ZonedDateTime"),
      }
      let en = if r0.zoned {
        match tm_get(rt, tid, "_ns") {
          VStr(x) => x
          _ => "0"
        }
      } else {
        tm_rel_local_ns(r0, (r0.year, r0.month, r0.day))
      }
      return Ok(Some({ ..r0, epoch_ns: en, }))
    }
  }
  let id = match tm_to_temporal(rt, cname, v, VUndefined, true) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // 28.x ToRelativeTemporalObject: after PrepareTemporalFields, read
  // Get(value, "timeZone") and ToTemporalTimeZoneSlotValue it. A bare
  // date-time string, an empty string or a sub-minute offset is a
  // RangeError; a non-String non-object primitive is a TypeError.
  // tm_parse_time_zone_identifier is the engine's existing checked channel.
  match v {
    VObj(oid) if oid >= 0 &&
      oid < rt.objs.length() &&
      rt.objs[oid].kind == "Object" => {
      let tz = match tm_get_value(rt, v, "timeZone") {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if (tz is VUndefined) == false {
        let _ = match tm_parse_time_zone_identifier(rt, tz) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
      }
    }
    _ => ()
  }
  let rel : TMRel = {
    year: tm_num_field(rt, id, "year"),
    month: tm_num_field(rt, id, "month"),
    day: tm_num_field(rt, id, "day"),
    hour: tm_num_field(rt, id, "hour"),
    minute: tm_num_field(rt, id, "minute"),
    second: tm_num_field(rt, id, "second"),
    millisecond: tm_num_field(rt, id, "millisecond"),
    microsecond: tm_num_field(rt, id, "microsecond"),
    nanosecond: tm_num_field(rt, id, "nanosecond"),
    epoch_ns: "",
    zoned: is_zdt,
  }
  // lumen temporal.rs::read_relative_to2 (Some(tzname) / property-bag
  // Some(tz) branches): a ZONED relativeTo must additionally satisfy
  // |epochDays(date)| <= 100000000, even when the resulting epoch
  // instant happens to stay within +-8.64e21 ns. Without it
  // "-271821-04-19T23:00-01:00[-01:00]" (date = -100000001 days) is
  // wrongly accepted by Duration.compare/relativeto-string-limits.js.
  if is_zdt {
    let day_n = tm_days_from_civil(rel.year, rel.month, rel.day)
    if day_n > 100000000 || day_n < 0 - 100000000 {
      return Err(
        FThrow(error_obj(rt, "RangeError", "relative date out of range")),
      )
    }
  }
  // 28.x ToRelativeTemporalObject: the zoned axis carries an exact
  // [[EpochNanoseconds]], which differs from the civil local axis by the
  // zone's fixed offset (up to +/-24h). Reading it here avoids a
  // one-day error at the +/-8.64e21 boundary for "+23:59" / "-23:59"
  // zones (relativeto-zoneddatetime-at-limits.js).
  let epoch_ns = if is_zdt {
    match tm_get(rt, id, "_ns") {
      VStr(x) => x
      _ => "0"
    }
  } else {
    tm_rel_local_ns(rel, (rel.year, rel.month, rel.day))
  }
  Ok(Some({ ..rel, epoch_ns, }))
}

///|
/// 28.x AddISODate: add years / months / weeks / days to an ISO date,
/// clamping the day into the target month ("constrain").
fn tm_add_iso_date(
  y0 : Int32,
  m0 : Int32,
  d0 : Int32,
  years : Int32,
  months : Int32,
  weeks : Int32,
  days : Int32,
) -> (Int32, Int32, Int32) {
  let total = (y0 + years) * 12 + (m0 - 1) + months
  let y = tm_floor_div(total, 12)
  let m = total - y * 12 + 1
  let maxd = tm_days_in_month(y, m)
  let d = if d0 > maxd { maxd } else { d0 }
  let daynum = tm_days_from_civil(y, m, d) + weeks * 7 + days
  tm_civil_from_days(daynum)
}

///|
/// Local civil fields of a relative axis as an exact nanosecond value on
/// the ISO day axis (no epoch offset applied).
fn tm_rel_local_ns(rel : TMRel, date : (Int32, Int32, Int32)) -> String {
  let day = tm_days_from_civil(date.0, date.1, date.2)
  let sod = rel.hour * 3600 + rel.minute * 60 + rel.second
  tm_dec_add(
    tm_dec_mul_small(tm_norm_dec(day.to_string()), 86400000000000.0),
    tm_int_dec(
      sod.to_double() * 1000000000.0 +
      (rel.millisecond * 1000000 + rel.microsecond * 1000 + rel.nanosecond).to_double(),
    ),
  )
}

///|
/// 28.x DifferenceISODate for the requested largestUnit, returning the
/// ten Duration fields (only calendar fields are populated).
fn tm_rel_date_diff(
  lo : (Int32, Int32, Int32),
  hi : (Int32, Int32, Int32),
  largest : Int32,
  smallest : Int32,
  since_mode : Bool,
) -> Array[Double] {
  // lumen temporal.rs::diff_date is `a`-anchored and SIGNED: a backward
  // difference borrows month lengths near the ANCHOR, so
  // -diff_date(anchor, end) != diff_date(end, anchor). RoundDuration on
  // a negative duration must use the "since" decomposition anchored at
  // the relativeTo date (round/relativeto-balances-up-differently-
  // depending-on-relative-date.js: -40d from 2020-03-01 is -1mo -11d).
  let (y, m, d) = if since_mode {
    tm_calendar_ymd_since(lo, hi)
  } else {
    tm_calendar_ymd(lo, hi)
  }
  let out : Array[Double] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
  if largest == 0 {
    out[0] = y.to_double()
    out[1] = m.to_double()
    out[3] = d.to_double()
  } else if largest == 1 {
    out[1] = (y * 12 + m).to_double()
    out[3] = d.to_double()
  } else if largest == 2 {
    let mut days = tm_days_from_civil(hi.0, hi.1, hi.2) -
      tm_days_from_civil(lo.0, lo.1, lo.2)
    if since_mode {
      days = 0 - days
    }
    out[2] = (days / 7).to_double()
    out[3] = (days % 7).to_double()
  } else {
    let mut days = tm_days_from_civil(hi.0, hi.1, hi.2) -
      tm_days_from_civil(lo.0, lo.1, lo.2)
    if since_mode {
      days = 0 - days
    }
    out[3] = days.to_double()
  }
  // 28.x DifferenceISODate / RoundDuration: when the smallest unit is
  // `week`, the calendar remainder stays in WEEKS rather than being
  // emitted as days. The nudge above already aligned the target to a
  // whole number of weeks, so d is a multiple of 7; emitting `days`
  // instead made `round({smallestUnit:"weeks"})` return weeks=0 and
  // pushed the surplus into months (roundingmode-* "rounds to weeks").
  if smallest == 2 && largest <= 1 {
    let w = out[3] / 7.0
    let whole = w.to_int().to_double()
    out[2] = out[2] + whole
    out[3] = out[3] - whole * 7.0
  }
  out
}

///|
/// The exact local-axis nanosecond distance between the relative anchor
/// and `anchor + duration`. Calendar fields are resolved with AddISODate
/// against the anchor's civil date; time fields use fixed rates.
fn tm_rel_duration_ns(rt : RT, id : Int32, rel : TMRel) -> String {
  let f = tm_dur_keys()
  // 28.x: Duration fields are mathematical integers up to 2**53-1.
  // tm_num_field / tm_duration_time_pair project through Int32 and wrap
  // MAX_SAFE_INTEGER seconds to 2147483647, which made the relative-axis
  // total small enough to dodge the epoch-range check and silently return
  // a bogus Duration (total-duration-nanoseconds-too-large-*.js).
  // Calendar fields are added through tm_add_iso_date (Int32 days); a
  // value beyond that domain must not wrap into a near-anchor date
  // (duration-out-of-range-added-to-relativeto.js). Let the existing
  // exact-decimal range gates reject it.
  let mut ci = 0
  while ci < 4 {
    let cv = tm_dur_double_field(rt, id, f[ci])
    if cv > 100000000.0 || cv < 0.0 - 100000000.0 {
      return "99999999999999999999999999999999999"
    }
    ci = ci + 1
  }
  let years = tm_dur_double_field(rt, id, f[0]).to_int()
  let months = tm_dur_double_field(rt, id, f[1]).to_int()
  let weeks = tm_dur_double_field(rt, id, f[2]).to_int()
  let days = tm_dur_double_field(rt, id, f[3]).to_int()
  let end_date = tm_add_iso_date(
    rel.year,
    rel.month,
    rel.day,
    years,
    months,
    weeks,
    days,
  )
  // Exact decimal total of the six time fields (no Int32 projection).
  let time_ns = tm_duration_time_ns_dec(rt, id)
  tm_dec_sub(
    tm_dec_add(tm_rel_local_ns(rel, end_date), time_ns),
    tm_rel_local_ns(rel, (rel.year, rel.month, rel.day)),
  )
}

///|
/// NudgeToCalendarUnit: round a local-axis duration to `smallestUnit`
/// (year / month / week / day) by comparing the two adjacent unit
/// boundaries of the relative calendar axis. `inc` multiplies the unit.
fn tm_rel_nudge(
  rt : RT,
  id : Int32,
  rel : TMRel,
  smallest : Int32,
  largest : Int32,
  mode : String,
  inc : Double,
) -> Result[String, Flow] {
  let ns = tm_rel_duration_ns(rt, id, rel)
  let anchor = (rel.year, rel.month, rel.day)
  let sign = if tm_dec_cmp(ns, "0") < 0 { 0.0 - 1.0 } else { 1.0 }
  if smallest <= 3 {
    // 28.x NudgeToCalendarUnit: calendar units are NOT fixed-length.
    // Compare the exact local-axis duration against the two neighbouring
    // AddISODate boundaries of `inc` smallestUnits; the spec rounding
    // mode decides which boundary wins. A month of 31 days followed by
    // a month of 30 days must not be rounded with the anchor month's
    // length (end-of-month-round-up.js).
    let origin_ns = tm_rel_local_ns(rel, anchor)
    let backward = sign < 0.0
    let dir = if backward { -1 } else { 1 }
    let end_ns = if backward {
      tm_dec_sub(origin_ns, tm_dec_abs(ns))
    } else {
      tm_dec_add(origin_ns, tm_dec_abs(ns))
    }
    // 28.x: the boundaries are computed with CalendarDateAdd starting
    // from the calendar date produced by the DifferenceISODate
    // decomposition (whole years + whole months), NOT from the bare
    // relativeTo anchor. For week/day the two differ whenever the
    // whole-month span is not a multiple of the unit length, which made
    // `round({smallestUnit:"weeks"})` land several days late and emit
    // the surplus in months/days instead of weeks. A NEGATIVE duration
    // walks the same boundaries BACKWARD from that month endpoint;
    // using the absolute value on the forward axis gave the wrong
    // negative-case results even after the rounding mode was negated.
    let (whole_days, _) = tm_dec_div_small(tm_dec_abs(ns), 86400000000000.0)
    let day_count = tm_dec_number(whole_days).to_int() * dir
    let approx_end = tm_civil_from_days(
      tm_days_from_civil(anchor.0, anchor.1, anchor.2) + day_count,
    )
    let (cy, cm, _) = if backward {
      tm_calendar_ymd(approx_end, anchor)
    } else {
      tm_calendar_ymd(anchor, approx_end)
    }
    // The nudge grid starts at the calendar date obtained after the
    // DifferenceISODate decomposition down to `largest`. Only when
    // largestUnit is year/month are whole years and months extracted,
    // so only then does the grid shift by (cy, cm); with largestUnit
    // week/day the grid must stay on the plain relativeTo anchor or a
    // large roundingIncrement (1e7 days, 99 weeks) is measured from
    // the wrong origin.
    let base = if smallest >= 2 && largest <= 1 {
      tm_add_iso_date(anchor.0, anchor.1, anchor.2, cy * dir, cm * dir, 0, 0)
    } else {
      anchor
    }
    let inc_i = inc.to_int()
    let mut n = 0
    let mut stepping = true
    while stepping {
      let pos = tm_rel_local_ns(
        rel,
        tm_rel_add_units(base, smallest, dir * (n + 1) * inc_i),
      )
      let cmp = tm_dec_cmp(pos, end_ns)
      stepping = if backward { cmp >= 0 } else { cmp <= 0 }
      if stepping {
        n = n + 1
      }
    }
    let lo = tm_rel_local_ns(
      rel,
      tm_rel_add_units(base, smallest, dir * n * inc_i),
    )
    let hi = tm_rel_local_ns(
      rel,
      tm_rel_add_units(base, smallest, dir * (n + 1) * inc_i),
    )
    let r = tm_dec_number(tm_dec_abs(tm_dec_sub(end_ns, lo)))
    let div = tm_dec_number(tm_dec_abs(tm_dec_sub(hi, lo)))
    // 28.x NudgeToCalendarUnit works on the absolute progress and
    // negates the rounding mode for a negative duration: floor/ceil
    // (and halfFloor/halfCeil) swap, the symmetric modes stay.
    let eff_mode = tm_unsigned_round_mode(mode, sign < 0.0)
    let q2 = tm_apply_rounding("0", r, div, eff_mode, 1.0)
    return Ok(tm_dec_sub(if q2 == "0" { lo } else { hi }, origin_ns))
  }
  let unit_ns = 86400000000000.0
  let div = unit_ns * inc
  let (q, r) = tm_dec_div_small(ns, div)
  Ok(tm_dec_mul_small(tm_apply_rounding(q, r, div, mode, sign), div))
}

///|
/// The single relative-axis exit for RoundDuration / TotalDuration.
/// Returns `None` when the caller's unit set is purely time-based and the
/// exact epoch axis remains authoritative.

///|
/// Add `n` calendar units of rank `rank` to an ISO date (28.x
/// AddISODate with "constrain"). rank: 0=year, 1=month, 2=week, 3=day.
fn tm_rel_add_units(
  d : (Int32, Int32, Int32),
  rank : Int32,
  n : Int32,
) -> (Int32, Int32, Int32) {
  if rank == 0 {
    tm_add_iso_date(d.0, d.1, d.2, n, 0, 0, 0)
  } else if rank == 1 {
    tm_add_iso_date(d.0, d.1, d.2, 0, n, 0, 0)
  } else if rank == 2 {
    tm_add_iso_date(d.0, d.1, d.2, 0, 0, n, 0)
  } else {
    tm_add_iso_date(d.0, d.1, d.2, 0, 0, 0, n)
  }
}

///|
/// 28.x TotalDuration with a calendar `unit`: whole units are counted by
/// walking the relative calendar axis (so a year may be 365 or 366 days),
/// and the remainder is a fraction of the NEXT unit's exact local length.
fn tm_rel_total_units(
  rel : TMRel,
  anchor : (Int32, Int32, Int32),
  end_date : (Int32, Int32, Int32),
  rem_ns : String,
  rank : Int32,
  neg : Bool,
) -> Double {
  // 28.x TotalRelativeDuration: a NEGATIVE duration walks the calendar
  // axis BACKWARD from the anchor. The old forward-only loop kept n = 0
  // and let a signed fraction do the work, then negated again — so
  // -11mo -396d total("years") came out +2.0027 instead of -2
  // (total/balances-days-up-to-both-years-and-months.js).
  let dir = if neg { 0 - 1 } else { 1 }
  let mut n = 0
  while true {
    let d = tm_rel_add_units(anchor, rank, dir * (n + 1))
    let ok = if neg {
      tm_date_cmp(d, end_date) >= 0
    } else {
      tm_date_cmp(d, end_date) <= 0
    }
    if ok == false {
      break
    }
    n = n + 1
  }
  let base_date = tm_rel_add_units(anchor, rank, dir * n)
  let next_date = tm_rel_add_units(anchor, rank, dir * (n + 1))
  let base_ns = tm_rel_local_ns(rel, base_date)
  let unit_ns = tm_dec_abs(
    tm_dec_sub(tm_rel_local_ns(rel, next_date), base_ns),
  )
  let end_ns = if neg {
    tm_dec_sub(tm_rel_local_ns(rel, end_date), rem_ns)
  } else {
    tm_dec_add(tm_rel_local_ns(rel, end_date), rem_ns)
  }
  // lumen temporal.rs::nudge_calendar_unit: total is 𝔽 of ONE exact
  // rational (r1*den + progress*incr*sign)/den, not
  // 𝔽(n) + 𝔽(num)/𝔽(den). The two-rounding version returned
  // 1.3548387096774195 instead of 1.3548387096774193 for
  // total/precision-exact-mathematical-values-5.js.
  let frac_num = tm_dec_abs(tm_dec_sub(end_ns, base_ns))
  let den = tm_dec_number(unit_ns)
  let num = tm_dec_add(
    tm_dec_mul_small(tm_norm_dec(n.to_string()), den),
    frac_num,
  )
  let v = tm_ratio_to_f64(num, den)
  if neg {
    0.0 - v
  } else {
    v
  }
}

///|
/// The single relative-axis exit for RoundDuration / TotalDuration.
/// Returns `None` when neither the smallest / total unit nor the largest
/// unit is a calendar unit: then the exact epoch-nanosecond axis is
/// authoritative. Otherwise the civil axis supplies the calendar fields
/// and the fixed-rate axis supplies the time fields.
fn tm_rel_round_or_total(
  rt : RT,
  id : Int32,
  rel : TMRel,
  lr : Int32,
  sr : Int32,
  mode : String,
  inc : Double,
  is_total : Bool,
  total_unit : String,
) -> Result[Value?, Flow] {
  let total_rank = if total_unit != "" { tm_unit_rank(total_unit) } else { sr }
  let cal_smallest = sr <= 3
  let cal_total = total_rank <= 3
  let cal_largest = lr <= 3
  // lumen temporal.rs::round_relative_dur (nudge_day_time vs
  // nudge_zoned_time): only a ZONED relativeTo keeps days separate from
  // the fixed-length time units. On a PLAIN axis days are exactly 24h, so
  // even with largestUnit "auto"/"day" the whole duration is rounded as
  // one exact time span (case-where-relativeto-affects-rounding-mode-
  // half-even.js: 3d12h / 8h = 10.5 -> halfEven 10 -> 3d8h).
  // Only when the LARGEST unit is day-or-finer may the whole span be
  // balanced on the fixed axis; year/month/week largestUnit must keep
  // the calendar walk (roundingmode-floor / -halfCeil / -halfFloor).
  if cal_smallest == false && cal_total == false &&
    (cal_largest == false || (rel.zoned == false && lr >= 3)) {
    // lumen temporal.rs::round_relative_dur / nudge_day_time: with a
    // relativeTo, even a purely time-based smallestUnit must FIRST expand
    // the duration's calendar fields (years/months/weeks/days) on the
    // relative date axis. The epoch-axis path in the caller drops them
    // (tm_duration_ns has no factors for calendar units), so
    // P5Y6M7W8DT40H.round({largestUnit:"hours",smallestUnit:"hours",
    // relativeTo:"2000-01-01"}) returned 965 instead of 48437 hours.
    let ns = tm_rel_duration_ns(rt, id, rel)
    // Same epoch/ISO range gate as the calendar-axis path: a huge pure
    // time component on a zoned relativeTo must throw before any fixed
    // unit rounding (relativeto-propertybag-timezone-large-time-
    // component-out-of-range.js) and boundary relativeTo strings must
    // still reject the 5-minute duration after the early return.
    let target_ns = tm_dec_add(rel.epoch_ns, ns)
    let epoch_lim = "8640000000000000000000"
    let over = if rel.zoned {
      tm_dec_cmp(target_ns, epoch_lim) > 0 ||
      tm_dec_cmp(target_ns, "-" + epoch_lim) < 0
    } else {
      tm_dec_cmp(tm_dec_abs(ns), epoch_lim) > 0
    }
    if over {
      return Err(
        FThrow(error_obj(rt, "RangeError", "relative date out of range")),
      )
    }
    let neg = tm_dec_cmp(ns, "0") < 0
    let sign = if neg { 0.0 - 1.0 } else { 1.0 }
    let smallest_ns = tm_unit_ns(tm_unit_at(sr))
    let unit_ns = if smallest_ns < 0.0 {
      86400000000000.0
    } else {
      smallest_ns
    }
    let div = unit_ns * inc
    if is_total {
      let u = if total_unit != "" {
        let tu = tm_unit_ns(total_unit)
        if tu > 0.0 { tu } else { unit_ns }
      } else {
        unit_ns
      }
      let v = tm_ratio_to_f64(tm_dec_abs(ns), u)
      return Ok(Some(VNum(if neg { 0.0 - v } else { v })))
    }
    let (q, r) = tm_dec_div_small(ns, div)
    let q2 = tm_apply_rounding(q, r, div, mode, sign)
    let q_smallest = tm_dec_mul_small(q2, inc)
    let fields = tm_decompose(q_smallest, lr, sr, sign)
    return Ok(Some(tm_make_duration(rt, fields)))
  }
  let ns = tm_rel_duration_ns(rt, id, rel)
  let neg = tm_dec_cmp(ns, "0") < 0
  let abs_ns = if neg { tm_dec_neg(ns) } else { ns }
  // 28.x NudgeToCalendarUnit / RoundDuration with a relativeTo: the target
  // instant (relativeTo's epoch nanoseconds + the exact total duration)
  // must satisfy IsValidEpochNanoseconds (+/-8.64e21). Without this the
  // calendar-axis walk below silently overflows Int32 day counts and
  // returns a bogus Duration instead of a RangeError
  // (total-duration-nanoseconds-too-large-with-zoned-datetime.js,
  // next-day-out-of-range.js and the *-large-time-component-* family).
  // Exact decimal comparison: a Double loses 1 ns at 8.64e21.
  let target_ns = tm_dec_add(rel.epoch_ns, ns)
  let epoch_lim = "8640000000000000000000"
  // On the epoch axis the TARGET (relativeTo + total) must satisfy
  // IsValidEpochNanoseconds. On the civil axis the relative date's local
  // position may already BE the +/-8.64e21 boundary, so only the exact
  // INCREMENT is checked: a huge day/time component is out of range
  // (relativeto-duration-out-of-range-added-to-relative-date.js), while
  // a 1 ns increment nudged by a 1e9-day roundingIncrement is legal
  // (out-of-range-nudged-epochns.js).
  let over = if rel.zoned {
    tm_dec_cmp(target_ns, epoch_lim) > 0 ||
    tm_dec_cmp(target_ns, "-" + epoch_lim) < 0
  } else {
    tm_dec_cmp(abs_ns, epoch_lim) > 0
  }
  if over {
    return Err(
      FThrow(error_obj(rt, "RangeError", "relative date out of range")),
    )
  }
  // 28.x NudgeToZonedTime: the adjacent LOCAL DAY boundary (in the
  // duration's sign direction) must itself be a valid epoch instant.
  // At the maximum instant a forward day is out of range even for an
  // empty duration (Duration/prototype/round/next-day-out-of-range.js),
  // while a negative duration walks backward and stays legal
  // (relativeto-zoneddatetime-at-limits.js).
  // A calendar-unit total() likewise nudges across a LOCAL unit boundary
  // (unit "years" at the maximum instant - 1ns must throw:
  // total/throws-if-date-time-invalid-with-zoneddatetime-relative.js).
  if rel.zoned && sr > 3 && (lr == 3 || cal_total) {
    let day_ns = "86400000000000"
    let edge = if neg {
      tm_dec_sub(rel.epoch_ns, day_ns)
    } else {
      tm_dec_add(rel.epoch_ns, day_ns)
    }
    if tm_dec_cmp(edge, epoch_lim) > 0 ||
      tm_dec_cmp(edge, "-" + epoch_lim) < 0 {
      return Err(
        FThrow(error_obj(rt, "RangeError", "relative date out of range")),
      )
    }
  }
  // Calendar smallestUnit: nudge to the nearest calendar-unit boundary
  // on the local axis before balancing back to largestUnit.
  let eff_ns = if cal_smallest {
    match tm_rel_nudge(rt, id, rel, sr, lr, mode, inc) {
      Ok(x) => tm_dec_abs(x)
      Err(e) => return Err(e)
    }
  } else {
    abs_ns
  }
  let (whole_days, rem_d) = tm_dec_div_small(eff_ns, 86400000000000.0)
  // 28.x: a negative duration walks the calendar axis BACKWARD from the
  // relativeTo anchor. eff_ns is an absolute distance, so the sign must
  // be applied here; otherwise DifferenceISODate is fed a forward date
  // and emits a spurious -1 day for `smallestUnit: "years"`.
  let day_count = tm_dec_number(whole_days).to_int() *
    (if neg { -1 } else { 1 })
  let rem_ns = tm_int_dec(rem_d)
  let anchor = (rel.year, rel.month, rel.day)
  let anchor_day = tm_days_from_civil(rel.year, rel.month, rel.day)
  let end_date = tm_civil_from_days(anchor_day + day_count)
  if is_total && cal_total && rel.zoned == false && ns != "0" {
    // 28.x DifferencePlainDateTimeWithTotal: ISODateTimeWithinLimits is
    // asserted on the TARGET date-time. On the civil axis the anchor's
    // local position may already BE the ±8.64e21 boundary, so adding
    // even 1 ns leaves the representable instant range.
    let target = tm_dec_add(rel.epoch_ns, ns)
    let lim = "8640000000000000000000"
    if tm_dec_cmp(target, lim) > 0 || tm_dec_cmp(target, "-" + lim) < 0 {
      return Err(
        FThrow(error_obj(rt, "RangeError", "relative date out of range")),
      )
    }
  }
  if is_total {
    if cal_total {
      return Ok(
        Some(
          VNum(
            tm_rel_total_units(rel, anchor, end_date, rem_ns, total_rank, neg),
          ),
        ),
      )
    }
    let u = if total_unit != "" {
      tm_unit_ns(total_unit)
    } else {
      tm_unit_ns(tm_unit_at(sr))
    }
    let v = tm_ratio_to_f64(abs_ns, u)
    return Ok(Some(VNum(if neg { 0.0 - v } else { v })))
  }
  // ZONED axes resolve instants through add_zoned / diff_zdt_rounded,
  // whose negative-direction decomposition is not the plain "since"
  // one — keep the historical forward difference there
  // (round/relativeto-zoneddatetime-at-limits.js).
  let f = if neg && rel.zoned == false {
    tm_rel_date_diff(end_date, anchor, lr, sr, true)
  } else {
    tm_rel_date_diff(
      if neg { end_date } else { anchor },
      if neg { anchor } else { end_date },
      lr,
      sr,
      false,
    )
  }
  let folded = if cal_smallest {
    f
  } else {
    // eff_ns / rem_ns are ABSOLUTE progress along the duration, so a
    // negative duration needs GetUnsignedRoundingMode (floor<->ceil)
    // before the fixed-length time-unit rounding. Without it
    // `floor` on -16.5 hours returned -16h and halfCeil/halfFloor
    // ties were inverted (roundingmode-floor / -halfCeil / -halfFloor
    // negative-case families).
    tm_round_and_decompose(
      rem_ns, 3, sr, tm_unsigned_round_mode(mode, neg), inc, f,
    )
  }
  // 28.x: some decomposition exits are already signed (the "since"
  // calendar walk, out-of-range-nudged-epochns.js), while others return
  // absolute progress. Multiplying a signed result by -1 flipped -1e9
  // days into +1e9; NOT multiplying an unsigned one left negative
  // durations positive (roundingmode-* negative-case families). Decide
  // from the FIELDS instead of guessing the path: a negative duration
  // needs one negation unless the fields are already negative.
  let mut folded_neg = false
  let mut sn_i = 0
  while sn_i < folded.length() {
    if folded[sn_i] < 0.0 {
      folded_neg = true
    }
    sn_i = sn_i + 1
  }
  let sign_out = if neg && folded_neg == false {
    0.0 - 1.0
  } else {
    1.0
  }
  let out : Array[Double] = []
  let mut i = 0
  while i < folded.length() {
    out.push(folded[i] * sign_out)
    i = i + 1
  }
  Ok(Some(tm_make_duration(rt, out)))
}
