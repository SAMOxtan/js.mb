///|
/// Temporal static methods and the Temporal.Now namespace.
///
/// Static `from` / `compare` / `fromEpoch*` are the entry points that most
/// test262 generated cases use before touching any instance method, so they
/// own the ISO-string and property-bag conversions.

///|
///|
/// 28.x Duration.compare: an end point (starting point + duration) must
/// stay inside the valid epoch / ISO range.
fn tm_compare_end_out_of_range(r : TMRel, v : String, need : Bool) -> Bool {
  if need == false {
    return false
  }
  let lim = "8640000000000000000000"
  if r.zoned {
    let t = tm_dec_add(r.epoch_ns, v)
    tm_dec_cmp(t, lim) > 0 || tm_dec_cmp(t, "-" + lim) < 0
  } else {
    // lumen temporal.rs::compare checks the plain-axis span against
    // MAX_TIME_NS (2**53 s in ns), not the epoch-instant limit.
    tm_dec_cmp(tm_dec_abs(v), "9007199254740992000000000") >= 0
  }
}

///|
fn tm_static(
  rt : RT,
  cname : String,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if m == "compare" {
    // Hoisted: the relative axis is resolved in the Duration branch but
    // the endpoint comparison happens after the "identical" early return.
    let mut rel_axis : TMRel? = None
    // 28.x: ToTemporalX on both arguments happens BEFORE
    // GetOptionsObject reads the third argument (order-of-operations.js).
    let ai = match tm_to_temporal(rt, cname, tm_arg(args, 0), VUndefined, false) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let bi = match tm_to_temporal(rt, cname, tm_arg(args, 1), VUndefined, false) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    match tm_options_check(rt, "compare", tm_arg(args, 2)) {
      Ok(_) => ()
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
      // 28.x Duration.compare step 4: ? ToRelativeTemporalObject(options)
      // is UNCONDITIONAL. An invalid relativeTo (bad ISO string, bare Z,
      // offset/zone mismatch) must throw even when both durations are
      // identical and no calendar unit needs balancing.
      rel_axis = match tm_resolve_relative(rt, rel) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      // 28.x Duration.compare: "If one and two are identical, return 0"
      // comes AFTER ToRelativeTemporalObject, so an invalid relativeTo
      // still throws (relativeto-string-invalid.js) while two identical
      // calendar-unit durations need no starting point.
      let dkeys = tm_dur_keys()
      let mut same = true
      let mut ki = 0
      while ki < dkeys.length() {
        if tm_dur_double_field(rt, ai, dkeys[ki]) !=
          tm_dur_double_field(rt, bi, dkeys[ki]) {
          same = false
        }
        ki = ki + 1
      }
      if same {
        return Ok(VNum(0.0))
      }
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
    // 28.x Duration.compare: with a relativeTo, both durations are
    // ADDED to the same starting point and the two end points are
    // compared — calendar months/years therefore carry the length of
    // THAT month, not a field-wise "months > days" ordering. From
    // 2019-11-01, 31 days (2019-12-02) is greater than 1 month
    // (2019-12-01), whereas a plain field comparison returned -1
    // (Duration/compare/relativeto-string.js "bare datetime string is a
    // plain relativeTo"). tm_rel_duration_ns resolves the calendar part
    // on the relative axis and keeps the six time fields exact.
    if cname == "Duration" {
      match rel_axis {
        Some(r) => {
          let ad = tm_rel_duration_ns(rt, ai, r)
          let bd = tm_rel_duration_ns(rt, bi, r)
          // 28.x Duration.compare (lumen temporal.rs::compare): both
          // durations are added to the SAME starting point, and each
          // resulting end point must be within the valid epoch/ISO
          // range. A zoned relativeTo checks epochNs + total; a plain
          // one checks the absolute span against MAX_TIME_NS
          // (relativeto-plaindate-add24hourdaystonormalizedtimeduration-
          // out-of-range.js, throws-when-target-zoned-date-time-
          // outside-valid-limits.js).
          // lumen temporal.rs::compare: the end points are computed
          // (and range-checked) ONLY when a calendar unit or `days` is
          // present. Pure time-unit durations compare their exact totals
          // directly, so a relativeTo sitting exactly at the maximum
          // instant is still legal (compare/relativeto-string-limits.js
          // validStrings) while the out-of-range strings are rejected
          // during ToRelativeTemporalObject.
          let need_endpoints = {
            let ks = ["years", "months", "weeks", "days"]
            let mut hit = false
            let mut z = 0
            while z < ks.length() {
              if tm_dur_double_field(rt, ai, ks[z]) != 0.0 ||
                tm_dur_double_field(rt, bi, ks[z]) != 0.0 {
                hit = true
              }
              z = z + 1
            }
            hit
          }
          if tm_compare_end_out_of_range(r, ad, need_endpoints) ||
            tm_compare_end_out_of_range(r, bd, need_endpoints) {
            return Err(
              FThrow(
                error_obj(rt, "RangeError", "duration is outside the valid range"),
              ),
            )
          }
          return Ok(VNum(tm_dec_cmp(ad, bd).to_double()))
        }
        None => ()
      }
    }
    return Ok(VNum(tm_cmp_records(rt, ai, bi, cname).to_double()))
  }
  if m == "from" {
    // 28.x ToTemporalX: an ISO string argument is parsed BEFORE the
    // overflow option is observed (observable-get-overflow-argument-
    // string-invalid.js asserts the options getter never runs when the
    // string itself is out of range). Property-bag arguments keep the
    // original order (from/overflow-invalid-string.js).
    let item = tm_arg(args, 0)
    if item is VStr(_) {
      // ZonedDateTime.from: the string is parsed BEFORE any option Get,
      // but InterpretISODateTimeOffset still needs the `offset` option on a
      // mismatch. tm_to_temporal only reads it in that branch.
      let str_opts = if cname == "ZonedDateTime" {
        tm_arg(args, 1)
      } else {
        VUndefined
      }
      let id = match tm_to_temporal(rt, cname, item, str_opts, false) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      // 28.x ZonedDateTime.from: ToTemporalZonedDateTime on a STRING still
      // reads disambiguation / offset (GetTemporalDisambiguationOption,
      // GetTemporalOffsetOption) BEFORE algorithmic validation; the plain
      // types read only overflow here (bad-disambiguation.js).
      let opt_kind = if cname == "ZonedDateTime" { "fromZDT" } else { "from" }
      match tm_options_check(rt, opt_kind, tm_arg(args, 1)) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
      // 28.x ZonedDateTime.from: GetTemporalOverflowOption is observable
      // for the STRING path too (from/overflow-invalid-string.js,
      // from/overflow-wrong-type.js). It runs AFTER the string was parsed
      // and disambiguation/offset were read, so an out-of-range string
      // still never touches options
      // (observable-get-overflow-argument-string-invalid.js).
      // "fromZDT" cannot include "overflow": the property-bag path reads
      // it later via tm_plain_from_bag/tm_overflow_of, and reading it
      // here as well would duplicate the observable Get/toString triple.
      if cname == "ZonedDateTime" &&
        (tm_arg(args, 1) is VUndefined) == false {
        match tm_opt_read(rt, tm_arg(args, 1), "overflow", false) {
          Ok(_) => ()
          Err(e) => return Err(e)
        }
      }
      return Ok(VObj(id))
    }
    // 28.x ToTemporalX: the item's fields are observed BEFORE
    // GetOptionsObject rejects a primitive options value
    // ("item fields are read before TypeError is thrown for primitive
    // options"). The primitive-options check now lives in
    // tm_overflow_of, which tm_plain_from_bag calls after
    // PrepareTemporalFields. Keeping tm_opt_type here threw first and
    // left `actual` empty. The overflow option is likewise read by
    // tm_plain_from_bag AFTER
    // PrepareTemporalFields; reading it here put the observable
    // get/call toString triple at the front of order-of-operations.js.
    // 28.x ZonedDateTime.from: disambiguation / offset must be observed
    // before the property bag's algorithmic validation (monthCode).
    // overflow is read downstream by tm_plain_from_bag, so no double Get.
    // 28.x ToTemporalZonedDateTime: for a PROPERTY BAG the
    // disambiguation / offset options are read AFTER PrepareTemporalFields
    // (from/order-of-operations.js), and for an invalid primitive item the
    // TypeError must happen BEFORE any option Get at all
    // (observable-get-overflow-argument-primitive.js "Failing call before
    // options is processed"). tm_plain_from_bag now owns that read. Only a
    // same-brand instance (which has no field bag) keeps the static-layer
    // order, so ZonedDateTime.from(zdt, options) still observes
    // disambiguation -> offset -> overflow.
    let zdt_same_brand = match item {
      VObj(oid) =>
        oid >= 0 &&
        oid < rt.objs.length() &&
        rt.objs[oid].kind == tm_brand("ZonedDateTime")
      _ => false
    }
    if cname == "ZonedDateTime" && zdt_same_brand {
      match tm_options_check(rt, "fromZDT", tm_arg(args, 1)) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
    }
    let id = match tm_to_temporal(rt, cname, item, tm_arg(args, 1), false) {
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
fn tm_parse_year_month(
  rt : RT,
  s : String,
) -> Result[(Int32, Int32, Int32), Flow] {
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
  Ok((y, mo, i + 2))
}

///|
/// 28.x ParseTemporalMonthDayString: DateMonthDay is `MM-DD`, `--MM-DD`
/// or the compact `MMDD` / `--MMDD` form, with no year component. A full
/// Date (YYYY-MM-DD...) is handled by tm_scan_iso above. Returns
/// (month, day, end-index) so the suffix can be re-validated canonically.
fn tm_parse_month_day(
  rt : RT,
  s : String,
) -> Result[(Int32, Int32, Int32), Flow] {
  let mut i = 0
  if s.length() >= 2 && s[0].to_int() == 45 && s[1].to_int() == 45 {
    i = 2
  }
  // 13.35 ParseTemporalMonthDayString: a full Date with a six-digit
  // extended year ("±YYYYYY-MM-DD") is a valid month-day source. The year
  // does NOT go through ISODateWithinLimits here (it only drives overflow),
  // so tm_scan_iso's ±275760 year limit must not reject ±999999. Skip the
  // "±YYYYYY-" prefix and parse the month-day as usual.
  if i == 0 &&
    s.length() >= 8 &&
    (s[0].to_int() == 43 || s[0].to_int() == 45) &&
    tm_iso_digits(s, 1, 6) >= 0 &&
    s[7].to_int() == 45 {
    // 13.35 / ParseISODateTime: "-000000" is a negative-zero extended
    // year and MUST be a RangeError (year-zero.js in 4 PlainMonthDay dirs).
    if s[0].to_int() == 45 && tm_iso_digits(s, 1, 6) == 0 {
      return Err(
        FThrow(error_obj(rt, "RangeError", "invalid extended ISO year")),
      )
    }
    i = 8
  }
  if i + 2 > s.length() {
    return Err(FThrow(error_obj(rt, "RangeError", "invalid ISO month")))
  }
  let mo = tm_iso_digits(s, i, 2)
  if mo < 0 || mo < 1 || mo > 12 {
    return Err(FThrow(error_obj(rt, "RangeError", "invalid ISO month")))
  }
  let di = if i + 2 < s.length() && s[i + 2].to_int() == 45 {
    i + 3
  } else {
    i + 2
  }
  let d = tm_iso_digits(s, di, 2)
  if d < 0 || d < 1 || d > 31 {
    return Err(FThrow(error_obj(rt, "RangeError", "invalid ISO day")))
  }
  Ok((mo, d, di + 2))
}

///|
/// First bare (non-key) ISO annotation value, i.e. the time zone
/// annotation of a Temporal string. Returns "" when absent.
fn tm_iso_zone_annotation(s : String) -> String {
  let mut i = 0
  while i < s.length() {
    if s[i].to_int() == 91 {
      let mut j = i + 1
      if j < s.length() && s[j].to_int() == 33 {
        j = j + 1
      }
      let start = j
      while j < s.length() && s[j].to_int() != 93 && s[j].to_int() != 61 {
        j = j + 1
      }
      if j < s.length() && s[j].to_int() == 93 && j > start {
        return slice_str(s, start, j)
      }
    }
    i = i + 1
  }
  ""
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
  rel_string : Bool,
) -> Result[
  (Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32, Int32),
  Flow,
] {
  // 13.38 ParseTemporalZonedDateTimeString REQUIRES a [time-zone]
  // annotation; a bare date-time (with or without Z / offset) is not a
  // ZonedDateTimeString. tm_iso_zone_annotation skips [u-ca=...].
  if cname == "ZonedDateTime" && tm_iso_zone_annotation(s).length() == 0 {
    return Err(
      FThrow(
        error_obj(
          rt, "RangeError", "ZonedDateTime string needs a time zone annotation",
        ),
      ),
    )
  }
  let r = match tm_scan_iso(rt, s, cname == "ZonedDateTime") {
    Ok(x) => x
    Err(e) => {
      // ParseTemporalYearMonthString accepts a year-month-only form
      // ("1976-11", "+002020-01") with optional annotations and time
      // fields that are ignored; the general date parser requires a day.
      if cname == "PlainMonthDay" {
        // ParseTemporalMonthDayString accepts the year-less DateMonthDay
        // form; the internal reference ISO year is 1972 (a leap year able
        // to represent every month-day). Suffix validation is delegated
        // to the shared scanner via a canonical full-date probe, exactly
        // as ParseTemporalYearMonthString does.
        let (mo, d, end) = match tm_parse_month_day(rt, s) {
          Ok(t) => t
          Err(e2) => return Err(e2)
        }
        let rest = slice_str(s, end, s.length())
        if rest.length() > 0 {
          let c0 = rest[0].to_int()
          if c0 == 91 {
            // ParseTemporalMonthDayString admits only the ISO 8601
            // calendar: "[u-ca=gregory]" / "[u-ca=hebrew]" are rejected
            // (plainMonthDayStringsInvalid), same rule as YearMonth.
            // Calendar NAME is case-insensitive ("[u-ca=ISO8601]" is
            // valid, argument-string-calendar-case-insensitive.js); the
            // key itself must stay lowercase (tm_iso_annotations checks).
            if str_contains(rest, "u-ca=") &&
              str_contains(to_lower(rest), "u-ca=iso8601") == false {
              return Err(
                FThrow(
                  error_obj(rt, "RangeError", "non-ISO calendar annotation"),
                ),
              )
            }
            match tm_iso_annotations(rt, s, end) {
              Ok(_) => ()
              Err(e2) => return Err(e2)
            }
          } else if c0 == 84 ||
            c0 == 116 ||
            c0 == 32 ||
            c0 == 43 ||
            c0 == 45 ||
            (c0 >= 48 && c0 <= 57) {
            let mut tail = rest
            // Compact time HHMMSS[.fraction] -> extended HH:MM:SS.
            if tail.length() >= 7 &&
              (
                tail[0].to_int() == 84 ||
                tail[0].to_int() == 116 ||
                tail[0].to_int() == 32
              ) &&
              tm_iso_digits(tail, 1, 6) >= 0 {
              tail = slice_str(tail, 0, 3) +
                ":" +
                slice_str(tail, 3, 5) +
                ":" +
                slice_str(tail, 5, tail.length())
            }
            let probe = tm_year_str(1972) +
              "-" +
              tm_pad(mo, 2) +
              "-" +
              tm_pad(d, 2) +
              tail
            match tm_scan_iso(rt, probe, false) {
              Ok(_) => ()
              Err(e2) => return Err(e2)
            }
          } else {
            return Err(
              FThrow(error_obj(rt, "RangeError", "invalid month-day string")),
            )
          }
        }
        return Ok((1972, mo, d, 0, 0, 0, 0, 0, 0))
      }
      if cname != "PlainYearMonth" {
        return Err(e)
      }
      let (y, mo, end) = match tm_parse_year_month(rt, s) {
        Ok(t) => t
        Err(e2) => return Err(e2)
      }
      // The Temporal ISO year range is ±275760 (tm_iso_range). Six-digit
      // extended years outside it ("+999999-01") must be rejected.
      // ParseTemporalYearMonthString is MONTH-granularity: the boundary
      // year -271821 admits month 04 (its referenceISODay is a separate
      // field). tm_iso_range's `-271821-04-19` lower bound is a DATE
      // limit, so probing with day 1 wrongly rejects "-271821-04".
      let probe_day = if y == -271821 && mo == 4 { 19 } else { 1 }
      match tm_iso_range(rt, y, mo, probe_day) {
        Ok(_) => ()
        Err(e2) => return Err(e2)
      }
      let rest = slice_str(s, end, s.length())
      if rest.length() > 0 {
        let c0 = rest[0].to_int()
        if c0 == 91 {
          // ParseTemporalYearMonthString admits only the ISO 8601
          // calendar: "[u-ca=gregory]" / "[u-ca=hebrew]" are rejected.
          if str_contains(rest, "u-ca=") &&
            str_contains(to_lower(rest), "u-ca=iso8601") == false {
            return Err(
              FThrow(error_obj(rt, "RangeError", "non-ISO calendar annotation")),
            )
          }
          // Trailing annotations must obey the ISO annotation grammar
          // (critical-unknown / invalid-calendar families).
          match tm_iso_annotations(rt, s, end) {
            Ok(_) => ()
            Err(e2) => return Err(e2)
          }
        } else if c0 == 84 ||
          c0 == 116 ||
          c0 == 43 ||
          c0 == 45 ||
          (c0 >= 48 && c0 <= 57) {
          // A day / time / UTC-offset suffix is validated by re-scanning a
          // canonical full-date string. This rejects trailing junk,
          // fractional hours/minutes, >9 decimal places and variant
          // minus signs without duplicating the ISO grammar.
          let j = if c0 == 45 { 1 } else { 0 }
          let mut base = tm_year_str(y) + "-" + tm_pad(mo, 2)
          let dv = tm_iso_digits(rest, j, 2)
          let mut tail = rest
          // 28.x ParseTemporalYearMonthString is MONTH-granularity: the
          // suffix is validated by re-scanning a canonical full-date
          // string, so its day must be clamped into the representable
          // date range of the BOUNDARY months. Probing with "-01" /
          // "-30" made validStrings like "-271821-04-01" and
          // "+275760-09-30T23:59:59.999999999" throw a spurious
          // "ISO date before/beyond ..." RangeError
          // (argument-string-limits.js across 5 PlainYearMonth dirs).
          let mut pd = if y == -271821 && mo == 4 { 19 } else { 1 }
          if dv >= 0 && dv >= 1 && dv <= 31 {
            pd = dv
            if y == -271821 && mo == 4 && pd < 19 {
              pd = 19
            }
            if y == 275760 && mo == 9 && pd > 13 {
              pd = 13
            }
            base = base + "-" + tm_pad(pd, 2)
            tail = slice_str(rest, j + 2, rest.length())
          } else {
            base = base + "-" + tm_pad(pd, 2)
          }
          // Compact time HHMMSS[.fraction] is canonicalised to the
          // extended HH:MM:SS form understood by the shared scanner.
          if tail.length() >= 7 &&
            (
              tail[0].to_int() == 84 ||
              tail[0].to_int() == 116 ||
              tail[0].to_int() == 32
            ) &&
            tm_iso_digits(tail, 1, 6) >= 0 {
            tail = slice_str(tail, 0, 3) +
              ":" +
              slice_str(tail, 3, 5) +
              ":" +
              slice_str(tail, 5, tail.length())
          }
          let probe = base + tail
          match tm_scan_iso(rt, probe, false) {
            Ok(_) => ()
            Err(e2) => return Err(e2)
          }
        } else {
          return Err(
            FThrow(error_obj(rt, "RangeError", "invalid year-month string")),
          )
        }
      }
      return Ok((y, mo, 1, 0, 0, 0, 0, 0, 0))
    }
  }
  // 28.x ISODateTimeWithinLimits: returns false iff
  // ns <= -nsMaxInstant - nsPerDay OR ns >= nsMaxInstant + nsPerDay,
  // i.e. the two boundary DAYS of wall-clock time are allowed in full;
  // only their exact outer edge is excluded. nsMaxInstant = 8.64e21 ns,
  // nsPerDay = 8.64e13 ns. The old check used == ±nsMaxInstant and
  // therefore rejected the two legal boundary dates
  // ("-271821-04-20", "+275760-09-13") while letting the two illegal
  // boundary start-of-days ("-271821-04-19", "+275760-09-14T00:00")
  // through. tm_iso_range / tm_days_from_civil stay untouched.
  // lumen temporal.rs::read_relative_to2 (Value::Str branch): a
  // relativeTo STRING without a zone annotation is checked with
  // ISODateWithinLimits (the date only, at noon), NOT
  // ISODateTimeWithinLimits. tm_iso_range above already does exactly
  // that, so the strict date-time check below would wrongly reject the
  // minimum date "-271821-04-19" as a relativeTo while still admitting
  // the same date with a time ("-271821-04-19T01:00").
  if cname == "PlainDateTime" && rel_string == false {
    let ns_dt = tm_iso_epoch_ns(rt, r)
    let lim_dt = "8640000086400000000000"
    if tm_dec_cmp(ns_dt, lim_dt) >= 0 || tm_dec_cmp(ns_dt, "-" + lim_dt) <= 0 {
      return Err(
        FThrow(error_obj(rt, "RangeError", "ISO date-time out of range")),
      )
    }
  }
  // 28.x InterpretISODateTimeOffset / GetStartOfDay: the resulting
  // epochNanoseconds must be within ±8.64e21 even when the ISO date
  // itself is inside the ±275760-year ISO range. A date-only string with
  // a fixed offset is a start-of-day whose instant can fall just outside.
  if cname == "ZonedDateTime" {
    let ns0 = tm_iso_epoch_ns(rt, r)
    match tm_check_instant_range(rt, ns0) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    // InterpretISODateTimeOffset step 1: a date-only string is a
    // start-of-day. With a bracketed UTC-offset time zone annotation the
    // instant is (local start-of-day - offset), which can fall outside the
    // 8.64e21 ns limit even though the ISO date itself is in range.
    let off = tm_fixed_offset_ns(tm_iso_zone_annotation(s))
    if off != 0.0 {
      let d = match tm_dec_to_double(ns0) {
        Some(x) => x
        None => 0.0
      }
      let e = d - off
      if e > 8640000000000000000000.0 || e < 0.0 - 8640000000000000000000.0 {
        return Err(
          FThrow(
            error_obj(
              rt, "RangeError", "start-of-day epochNanoseconds out of range",
            ),
          ),
        )
      }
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

///|
/// 13.37 ParseTemporalInstantString: the body (before the first
/// annotation) must carry a UTC designator or a UTC offset AFTER the
/// TimeDesignator. tm_scan_iso cannot express this because a zero
/// offset, `Z` and a missing offset all yield offset_seconds == 0.
fn tm_instant_string_form_ok(s : String) -> Bool {
  let mut body_end = s.length()
  let mut i = 0
  while i < s.length() {
    if s[i].to_int() == 91 {
      body_end = i
      break
    }
    i = i + 1
  }
  let mut j = 0
  let mut tpos = -1
  // 13.37: the date/time separator may be T, t, or a space
  // ("1970-01-01 00:00Z" in argument-string-time-separators.js).
  while j < body_end {
    let c = s[j].to_int()
    if c == 84 || c == 116 || c == 32 {
      tpos = j
      break
    }
    j = j + 1
  }
  if tpos < 0 {
    return false
  }
  let mut k = tpos + 1
  while k < body_end {
    let c = s[k].to_int()
    if c == 90 || c == 122 {
      return true
    }
    if c == 43 || c == 45 {
      return k + 2 < body_end &&
        s[k + 1].to_int() >= 48 &&
        s[k + 1].to_int() <= 57 &&
        s[k + 2].to_int() >= 48 &&
        s[k + 2].to_int() <= 57
    }
    k = k + 1
  }
  false
}

///|

///|
/// 13.38 InterpretISODateTimeOffset: only an explicit ±HH:MM
/// TimeZoneOffset in the body takes part in the offset-consistency check.
/// A UTC designator `Z` supplies an exact time and must NOT be compared
/// against the annotation's time zone (1970-01-01T00:00Z[+01:00] has
/// epochNanoseconds 0n). The date part's `-` separators are excluded by
/// starting the scan at the date/time separator.
fn tm_iso_body_offset_present(s : String) -> Bool {
  let mut body_end = s.length()
  let mut i = 0
  while i < s.length() {
    if s[i].to_int() == 91 {
      body_end = i
      break
    }
    i = i + 1
  }
  let mut j = 0
  let mut tpos = -1
  while j < body_end {
    let c = s[j].to_int()
    if c == 84 || c == 116 || c == 32 {
      tpos = j
      break
    }
    j = j + 1
  }
  if tpos < 0 {
    return false
  }
  let mut k = tpos + 1
  while k < body_end {
    let c = s[k].to_int()
    if c == 43 || c == 45 {
      return k + 2 < body_end &&
        s[k + 1].to_int() >= 48 &&
        s[k + 1].to_int() <= 57 &&
        s[k + 2].to_int() >= 48 &&
        s[k + 2].to_int() <= 57
    }
    k = k + 1
  }
  false
}

///|
/// Whether the string's UTC offset carries an explicit seconds (or
/// fractional) component. InterpretISODateTimeOffset's whole-minute
/// rounding tolerance applies only to HH:MM offsets, not to HH:MM:SS.
/// Same body/annotation scan as tm_iso_body_offset_present above.
fn tm_iso_offset_has_seconds(s : String) -> Bool {
  let mut body_end = s.length()
  let mut i = 0
  while i < s.length() {
    if s[i].to_int() == 91 {
      body_end = i
      break
    }
    i = i + 1
  }
  let mut j = 0
  let mut tpos = -1
  while j < body_end {
    let c = s[j].to_int()
    if c == 84 || c == 116 || c == 32 {
      tpos = j
      break
    }
    j = j + 1
  }
  if tpos < 0 {
    return false
  }
  let mut k = tpos + 1
  while k < body_end {
    let c = s[k].to_int()
    if (c == 43 || c == 45) && k + 2 < body_end &&
      s[k + 1].to_int() >= 48 && s[k + 1].to_int() <= 57 &&
      s[k + 2].to_int() >= 48 && s[k + 2].to_int() <= 57 {
      let mut q = k + 1
      let mut digits = 0
      let mut frac = false
      while q < body_end {
        let cc = s[q].to_int()
        if cc >= 48 && cc <= 57 {
          digits = digits + 1
        } else if cc == 46 || cc == 44 {
          frac = true
        }
        q = q + 1
      }
      return frac || digits > 4
    }
    k = k + 1
  }
  false
}

///|
fn tm_parse_instant_string(rt : RT, s : String) -> Result[String, Flow] {
  if tm_instant_string_form_ok(s) == false {
    return Err(
      FThrow(error_obj(rt, "RangeError", "not a valid TemporalInstantString")),
    )
  }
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
  args : Array[Value],
) -> Result[Value, Flow] {
  if m == "timeZoneId" {
    return Ok(VStr("UTC"))
  }
  // 28.x Temporal.Now.*(temporalTimeZoneLike): the ISO convenience
  // methods take the time zone as their first argument. With no host
  // clock the instant is deterministic; the identifier is still fully
  // validated (wrong-type / sub-minute / bare-datetime families).
  let tzid = if m == "plainDateISO" ||
    m == "plainDateTimeISO" ||
    m == "plainTimeISO" ||
    m == "zonedDateTimeISO" {
    let a = tm_arg(args, 0)
    if a is VUndefined {
      "UTC"
    } else {
      match tm_parse_time_zone_identifier(rt, a) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    }
  } else {
    "UTC"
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
  // 28.x Now.instant: SystemUTCEpochNanoSeconds comes from the SAME host
  // clock as Date.now(). Work in the decimal-string domain (the _ns slot
  // is a canonical decimal string, not a Double) to keep the 1e6 scale
  // exact. Other Now.* methods keep their deterministic "0" projection.
  let ns = if cname == "Instant" {
    tm_dec_mul_small(tm_int_dec(ch21_date_now_elapsed(rt)), 1000000.0)
  } else {
    "0"
  }
  tm_set(rt, id, "_ns", VStr(ns))
  tm_set_date(rt, id, 1970, 1, 1)
  tm_set_time(rt, id, [0, 0, 0, 0, 0, 0])
  tm_set(rt, id, "calendarId", VStr("iso8601"))
  tm_set(rt, id, "timeZoneId", VStr(tm_normalize_tzid(tzid)))
  if cname == "ZonedDateTime" {
    tm_zdt_localize(rt, id, "0", tzid)
  }
  Ok(VObj(id))
}
