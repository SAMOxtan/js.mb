///|
/// NudgeToCalendarUnit, anchored at the RECEIVER (this), mirroring
/// lumen temporal.rs::pd_until_since / diff_pdt_rounded /
/// nudge_calendar_unit. The old tm_calendar_nudge anchored at `lo`, which
/// is NOT the receiver for `since` (or for a swapped `until`): calendar
/// units have irregular lengths, so rounding the same span from the wrong
/// end gives a different answer
/// (PlainDateTime/prototype/since/round-relative-to-receiver.js,
/// PlainDate/prototype/since/rounding-relative.js, ...).
///
/// Inputs are the "this -> other" direction: the caller negates the
/// rounding mode for `since` (negate_mode) and negates the resulting
/// fields afterwards, exactly like lumen's `neg_duration`.

fn tm_nudge_negate_mode(mode : String) -> String {
  match mode {
    "ceil" => "floor"
    "floor" => "ceil"
    "halfCeil" => "halfFloor"
    "halfFloor" => "halfCeil"
    other => other
  }
}

///|
fn tm_nudge_ns(days : Int32, t : String) -> String {
  tm_dec_add(
    tm_dec_mul_small(tm_norm_dec(days.to_string()), 86400000000000.0),
    t,
  )
}

///|
/// Truncate towards zero (lumen `trunc_to` uses an i64 cast).
fn tm_nudge_trunc(v : Double) -> Double {
  if v >= 0.0 {
    floor_d(v)
  } else {
    0.0 - floor_d(0.0 - v)
  }
}

///|
/// lumen diff_pdt's date part: `diff_date_cal(cal, anchor, adjusted, largest)`
/// with direction-correct decomposition. tm_calendar_ymd_since(lo, hi)
/// returns the NEGATION of the backward decomposition from hi to lo, so
/// negating it again yields the signed (negative) decomposition we need.
fn tm_nudge_pdt_diff(
  anchor : (Int32, Int32, Int32),
  adjusted : (Int32, Int32, Int32),
) -> (Int32, Int32, Int32) {
  if tm_date_cmp(adjusted, anchor) >= 0 {
    tm_calendar_ymd(anchor, adjusted)
  } else {
    let (y, m, d) = tm_calendar_ymd_since(adjusted, anchor)
    (0 - y, 0 - m, 0 - d)
  }
}

///|
/// lumen nudge_calendar_unit `bounds(r1, r2)`: a "month" smallestUnit
/// keeps the duration's year component, a "year" smallestUnit replaces
/// it outright.
fn tm_nudge_bound(
  anchor : (Int32, Int32, Int32),
  sr : Int32,
  years : Int32,
  count : Double,
) -> (Int32, Int32, Int32) {
  if sr == 0 {
    tm_add_ym(anchor.0, anchor.1, anchor.2, count.to_int(), 0)
  } else {
    tm_add_ym(anchor.0, anchor.1, anchor.2, years, count.to_int())
  }
}

///|
/// lumen round_up_rational's exact half comparison: 2*|num| vs |den|.
fn tm_nudge_up_half(twice : String, den : String, half_up : Bool) -> Bool {
  let c = tm_dec_cmp(twice, den)
  if c < 0 {
    false
  } else if c > 0 {
    true
  } else {
    half_up
  }
}

///|
fn tm_nudge_round_up(
  mode : String,
  is_neg : Bool,
  num : String,
  den : String,
  j1_even : Bool,
) -> Bool {
  if tm_dec_cmp(num, "0") == 0 {
    return false
  }
  let twice = tm_dec_mul_small(num, 2.0)
  let neg = is_neg
  match mode {
    "ceil" => neg == false
    "floor" => neg
    "expand" => true
    "trunc" => false
    "halfCeil" => tm_nudge_up_half(twice, den, neg == false)
    "halfFloor" => tm_nudge_up_half(twice, den, neg)
    "halfExpand" => tm_nudge_up_half(twice, den, true)
    "halfTrunc" => tm_nudge_up_half(twice, den, false)
    _ => tm_nudge_up_half(twice, den, j1_even == false)
  }
}

///|
fn tm_nudge_receiver(
  rt : RT,
  id : Int32,
  oid : Int32,
  cname : String,
  lr : Int32,
  sr : Int32,
  mode : String,
  inc : Double,
) -> Result[Array[Double], Flow] {
  let anchor = tm_point_date(rt, id, cname)
  let dest = tm_point_date(rt, oid, cname)
  let (sa, na) = tm_plain_time_pair(rt, id)
  let (sb, nb) = tm_plain_time_pair(rt, oid)
  let t_anchor = tm_int_dec(sa.to_double() * 1000000000.0 + na.to_double())
  let t_dest = tm_int_dec(sb.to_double() * 1000000000.0 + nb.to_double())
  let d_anchor = tm_days_from_civil(anchor.0, anchor.1, anchor.2)
  let d_dest = tm_days_from_civil(dest.0, dest.1, dest.2)
  let dest_ns = tm_nudge_ns(d_dest, t_dest)
  // lumen diff_pdt: when the time part opposes the date part, borrow one
  // day from the destination before running the calendar difference.
  let date_sign = tm_date_cmp(dest, anchor)
  let time_diff = tm_dec_sub(t_dest, t_anchor)
  let time_sign = tm_dec_cmp(time_diff, "0")
  let adjusted = if date_sign != 0 && time_sign == 0 - date_sign {
    tm_civil_from_days(d_dest - date_sign)
  } else {
    dest
  }
  let dd0 = tm_nudge_pdt_diff(anchor, adjusted)
  // lumen diff_pdt: `date_largest` is `sing(largest)` for date units and
  // "day" otherwise, and diff_date_cal balances ONLY up to that unit.
  // With largestUnit "months" the years must already be folded into the
  // months component: NudgeToCalendarUnit's `dur.months` is then the full
  // month count, and its bounds keep dur.years = 0. Failing to fold gave
  // 24 instead of 30 months for
  // PlainYearMonth/prototype/since/roundingincrement-as-expected.js
  // ("rounds to an increment of pure months").
  let dd = if lr == 1 {
    (0, dd0.0 * 12 + dd0.1, dd0.2)
  } else {
    dd0
  }
  // lumen internal_sign: first non-zero of years, months, weeks, days, time.
  let mut sign0 = 0.0
  if dd.0 != 0 {
    sign0 = if dd.0 < 0 { -1.0 } else { 1.0 }
  } else if dd.1 != 0 {
    sign0 = if dd.1 < 0 { -1.0 } else { 1.0 }
  } else if dd.2 != 0 {
    sign0 = if dd.2 < 0 { -1.0 } else { 1.0 }
  } else {
    sign0 = time_sign.to_double()
  }
  let fields : Array[Double] = [
    0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
  ]
  // Calendar-month axis for the PlainYearMonth default. Must precede the
  // sign0 fast return: tm_nudge_pdt_diff's ISO axis has already collapsed
  // both endpoints by then (dd0 == 0, time_sign == 0).
  if cname == "PlainYearMonth" && sr == 1 && inc == 1.0 {
    let pym_cal = match tm_get(rt, id, "calendarId") {
      VStr(c) => c
      _ => "iso8601"
    }
    if pym_cal != "iso8601" {
      let sm = tm_cal_serial_month(pym_cal, dest.0, dest.1) -
        tm_cal_serial_month(pym_cal, anchor.0, anchor.1)
      if lr == 0 {
        let (dy, dm, _) = tm_cal_date_until(
          pym_cal, anchor, dest, false, true,
        )
        fields[0] = dy.to_double()
        fields[1] = dm.to_double()
      } else {
        fields[1] = sm.to_double()
      }
      return Ok(fields)
    }
  }
  if sign0 == 0.0 {
    return Ok(fields)
  }
  // lumen pym_until_since: "The month/increment-1 default skips rounding
  // entirely (so extreme year-months never compute an out-of-range
  // rounding boundary)". PlainYearMonth since/until anchors at the first
  // day of each month, so the exact difference IS an integral month count.
  if cname == "PlainYearMonth" && sr == 1 && inc == 1.0 {
    if lr == 0 {
      fields[0] = dd.0.to_double()
      fields[1] = dd.1.to_double()
    } else {
      fields[1] = (dd.0 * 12 + dd.1).to_double()
    }
    return Ok(fields)
  }
  let raw0 = if sr == 0 { dd.0.to_double() } else { dd.1.to_double() }
  let base = tm_nudge_trunc(raw0 / inc) * inc
  let mut r1 = base
  let mut r2 = 0.0
  let mut win_guard = 0
  let mut start_ns = ""
  let mut end_ns = ""
  while true {
    r2 = r1 + inc * sign0
    let bd1 = tm_nudge_bound(anchor, sr, dd.0, r1)
    let bd2 = tm_nudge_bound(anchor, sr, dd.0, r2)
    // 13.46 NudgeToCalendarUnit / AddISODate: both candidate dates must
    // satisfy ISODateWithinLimits (throws-if-rounded-date-outside-valid-
    // iso-range.js), and add_to_date's check_date is what lumen relies on.
    match tm_iso_range(rt, bd1.0, bd1.1, bd1.2) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    match tm_iso_range(rt, bd2.0, bd2.1, bd2.2) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    start_ns = tm_nudge_ns(
      tm_days_from_civil(bd1.0, bd1.1, bd1.2), t_anchor,
    )
    end_ns = tm_nudge_ns(
      tm_days_from_civil(bd2.0, bd2.1, bd2.2), t_anchor,
    )
    let beyond = tm_dec_sub(dest_ns, end_ns)
    if tm_dec_cmp(beyond, "0") == sign0.to_int() && win_guard < 8 {
      win_guard = win_guard + 1
      r1 = r2
      continue
    }
    break
  }
  let num = tm_dec_sub(dest_ns, start_ns)
  let den = tm_dec_sub(end_ns, start_ns)
  let (num_a, den_a) = if tm_dec_cmp(den, "0") < 0 {
    (tm_dec_neg(num), tm_dec_neg(den))
  } else {
    (num, den)
  }
  let j1_even = (r1 / inc).to_int() % 2 == 0
  let up = tm_dec_cmp(den_a, "0") != 0 &&
    (
      tm_dec_cmp(num_a, den_a) == 0 ||
      tm_nudge_round_up(mode, sign0 < 0.0, num_a, den_a, j1_even)
    )
  let chosen = if up { r2 } else { r1 }
  if sr == 0 {
    fields[0] = chosen
  } else {
    fields[0] = dd.0.to_double()
    fields[1] = chosen
  }
  // lumen round_relative_dur -> bubble_relative(starting = "month"):
  // when the nudged instant has crossed a whole-year boundary, months
  // bubble into years (months component collapses to zero).
  if sr == 1 && up && lr == 0 {
    let by_date = tm_add_ym(
      anchor.0, anchor.1, anchor.2, dd.0 + sign0.to_int(), 0,
    )
    let by_ns = tm_nudge_ns(
      tm_days_from_civil(by_date.0, by_date.1, by_date.2), t_anchor,
    )
    let beyond_year = tm_dec_sub(end_ns, by_ns)
    if tm_dec_cmp(beyond_year, "0") != (0.0 - sign0).to_int() {
      fields[0] = (dd.0 + sign0.to_int()).to_double()
      fields[1] = 0.0
    }
  }
  // largestUnit "month": fold calendar years into months.
  if lr == 1 && sr == 1 {
    fields[1] = fields[1] + fields[0] * 12.0
    fields[0] = 0.0
  }
  Ok(fields)
}
