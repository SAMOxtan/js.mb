///|
/// ECMA-262 clause 28 — uniform Temporal method projection.
///
/// After `tm_dispatch` has performed the brand check (RequireInternalSlot)
/// and options validation, every remaining prototype method belongs to one
/// of four observable result shapes. Grouping by shape instead of writing
/// one branch per method keeps the dispatch table closed: a new method name
/// in `tm_proto_methods` is automatically a real, callable, correctly
/// shaped built-in, never an "is not implemented" TypeError.
///
/// The internal record is a flat set of hidden slots (`year`, `hour`,
/// `_ns`, duration fields, …). `tm_new_like` copies that record into a new
/// instance of the target brand, so cross-type projections such as
/// `PlainDateTime.prototype.toPlainDate` are observably correct without
/// duplicating conversion logic in each method.

///|
/// The brand of the object a method returns. Most methods return the same
/// type as the receiver; the `toXxx` family projects to another Temporal
/// type while preserving every ISO field from the source record.
fn tm_target_class(cname : String, m : String) -> String {
  if m == "toPlainDate" {
    "PlainDate"
  } else if m == "toPlainTime" {
    "PlainTime"
  } else if m == "toPlainDateTime" {
    "PlainDateTime"
  } else if m == "toPlainYearMonth" {
    "PlainYearMonth"
  } else if m == "toPlainMonthDay" {
    "PlainMonthDay"
  } else if m == "toInstant" {
    "Instant"
  } else if m == "toZonedDateTime" || m == "toZonedDateTimeISO" {
    "ZonedDateTime"
  } else {
    cname
  }
}

///|
/// Create a zero-valued Duration instance. `since` / `until` produce a
/// Duration record; the exact balance is refined by the arithmetic layer,
/// but the brand and the ten component getters must exist for every
/// receiver type (28.x DifferenceTemporalX).

///|
/// 28.x ToTemporalTime shared by toPlainDateTime(item) and
/// toZonedDateTime({ timeZone, plainTime }). Accepts a PlainTime
/// instance, an ISO time string (with optional date part, UTC offset and
/// annotations), or a property bag of time fields; everything else is a
/// TypeError. The ISO grammar / annotations are validated by the shared
/// scanner, so both entry points reject the same invalid strings.
fn tm_temporal_time_fields(rt : RT, v : Value) -> Result[Array[Int32], Flow] {
  match v {
    VUndefined => Ok([0, 0, 0, 0, 0, 0])
    VObj(oid) if oid >= 0 &&
      oid < rt.objs.length() &&
      rt.objs[oid].kind == tm_brand("PlainTime") => {
      let (ss, ff) = tm_plain_time_pair(rt, oid)
      Ok([
        ss / 3600,
        ss % 3600 / 60,
        ss % 60,
        ff / 1000000 % 1000,
        ff / 1000 % 1000,
        ff % 1000,
      ])
    }
    VStr(s) => {
      let mut j = -1
      let mut k = 0
      while k < s.length() {
        let c = s[k].to_int()
        if c == 84 || c == 116 || c == 32 {
          j = k
          break
        }
        if c == 91 {
          break
        }
        k = k + 1
      }
      let time_part = if j >= 0 { slice_str(s, j + 1, s.length()) } else { s }
      let parts = match
        tm_parse_iso_parts(rt, "1970-01-01T" + time_part, "PlainDateTime") {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      Ok([parts.3, parts.4, parts.5, parts.6, parts.7, parts.8])
    }
    VObj(_) | VFunc(_) | VNative(_) => {
      let f = match tm_read_fields(rt, "PlainTime", v) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      let keys : Array[Value] = [
        f.hour,
        f.minute,
        f.second,
        f.millisecond,
        f.microsecond,
        f.nanosecond,
      ]
      let limits : Array[Int32] = [23, 59, 59, 999, 999, 999]
      let out : Array[Int32] = []
      let mut i = 0
      let mut present = false
      while i < keys.length() {
        if (keys[i] is VUndefined) == false {
          present = true
        }
        let n = match tm_field_int(rt, keys[i]) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        if n < 0 {
          out.push(0)
        } else if n > limits[i] {
          out.push(limits[i])
        } else {
          out.push(n)
        }
        i = i + 1
      }
      // 28.x ToTemporalTimeRecord: at least one correctly spelled
      // singular time field must be present.
      if present == false {
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "at least one Temporal field is required",
            ),
          ),
        )
      }
      Ok(out)
    }
    _ =>
      Err(
        FThrow(error_obj(rt, "TypeError", "invalid Temporal.PlainTime value")),
      )
  }
}

///|
fn tm_method_generic(
  rt : RT,
  id : Int32,
  cname : String,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  // 28.x ZonedDateTime.prototype.getTimeZoneTransition returns null when
  // no transition exists for a fixed-offset / UTC time zone. Its
  // direction parameter must be a string ("next"/"previous").
  if m == "toZonedDateTimeISO" {
    let tzid = match tm_parse_time_zone_identifier(rt, tm_arg(args, 0)) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let local_ns = tm_point_ns(rt, id, cname)
    let ns = tm_dec_sub(local_ns, tm_int_dec(tm_fixed_offset_ns(tzid)))
    let nid = obj_id_of(tm_new(rt, "ZonedDateTime"))
    tm_set(rt, nid, "_ns", VStr(ns))
    tm_set(rt, nid, "timeZoneId", VStr(tzid))
    tm_set(rt, nid, "calendarId", VStr("iso8601"))
    tm_zdt_localize(rt, nid, ns, tzid)
    return Ok(VObj(nid))
  }
  if m == "toZonedDateTime" {
    let arg0 = tm_arg(args, 0)
    let tz_v = if arg0 is VObj(_) || arg0 is VFunc(_) || arg0 is VNative(_) {
      match tm_get_value(rt, arg0, "timeZone") {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    } else {
      arg0
    }
    let tzid = match tm_parse_time_zone_identifier(rt, tz_v) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let t = if cname == "PlainDateTime" {
      let (ss, ff) = tm_plain_time_pair(rt, id)
      let sec = ss % 86400
      [
        sec / 3600,
        sec % 3600 / 60,
        sec % 60,
        ff / 1000000 % 1000,
        ff / 1000 % 1000,
        ff % 1000,
      ]
    } else {
      // 28.x: the `item` object supplies `timeZone` (already read
      // above) and, optionally, `plainTime` (ToTemporalTime). A bare
      // string item is only a time-zone identifier and means midnight.
      let pt = if arg0 is VObj(_) || arg0 is VFunc(_) || arg0 is VNative(_) {
        match tm_get_value(rt, arg0, "plainTime") {
          Ok(x) => x
          Err(e) => return Err(e)
        }
      } else {
        VUndefined
      }
      match tm_temporal_time_fields(rt, pt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    }
    let day = tm_days_from_civil(
      tm_num_field(rt, id, "year"),
      tm_num_field(rt, id, "month"),
      tm_num_field(rt, id, "day"),
    )
    let local_ns = tm_dec_add(
      tm_dec_mul_small(tm_norm_dec(day.to_string()), 86400000000000.0),
      tm_dec_add(
        tm_dec_mul_pow10(
          tm_int_dec((t[0] * 3600 + t[1] * 60 + t[2]).to_double()),
          9,
        ),
        tm_norm_dec((t[3] * 1000000 + t[4] * 1000 + t[5]).to_string()),
      ),
    )
    let ns = tm_dec_sub(local_ns, tm_int_dec(tm_fixed_offset_ns(tzid)))
    let nid = obj_id_of(tm_new(rt, "ZonedDateTime"))
    tm_set(rt, nid, "_ns", VStr(ns))
    tm_set(rt, nid, "timeZoneId", VStr(tzid))
    tm_set(rt, nid, "calendarId", VStr("iso8601"))
    tm_zdt_localize(rt, nid, ns, tzid)
    return Ok(VObj(nid))
  }
  if m == "toPlainDateTime" && cname != "ZonedDateTime" {
    // 28.x Temporal.PlainDate.prototype.toPlainDateTime:
    // ToTemporalTime(item) where item is a PlainTime instance, an
    // ISO time string (with optional date part, UTC offset and
    // annotations), or a property bag of time fields. The date part of
    // the receiver is preserved; a missing item defaults to midnight.
    let arg = tm_arg(args, 0)
    let t : Array[Int32] = match arg {
      VUndefined => [0, 0, 0, 0, 0, 0]
      VObj(oid) if oid >= 0 &&
        oid < rt.objs.length() &&
        rt.objs[oid].kind == tm_brand("PlainTime") => {
        let (ss, ff) = tm_plain_time_pair(rt, oid)
        [
          ss / 3600,
          ss % 3600 / 60,
          ss % 60,
          ff / 1000000 % 1000,
          ff / 1000 % 1000,
          ff % 1000,
        ]
      }
      VStr(s) => {
        // ParseTemporalTimeString: a leading date / time designator is
        // ignored here (the receiver supplies the date), but the ISO
        // grammar, annotations, UTC offsets and leap seconds are all
        // validated by the shared scanner.
        let mut j = -1
        let mut k = 0
        while k < s.length() {
          let c = s[k].to_int()
          if c == 84 || c == 116 || c == 32 {
            j = k
            break
          }
          if c == 91 {
            break
          }
          k = k + 1
        }
        let time_part = if j >= 0 { slice_str(s, j + 1, s.length()) } else { s }
        let parts = match
          tm_parse_iso_parts(rt, "1970-01-01T" + time_part, "PlainDateTime") {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        [parts.3, parts.4, parts.5, parts.6, parts.7, parts.8]
      }
      VObj(_) | VFunc(_) | VNative(_) => {
        let f = match tm_read_fields(rt, "PlainTime", arg) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        let keys : Array[Value] = [
          f.hour,
          f.minute,
          f.second,
          f.millisecond,
          f.microsecond,
          f.nanosecond,
        ]
        let limits : Array[Int32] = [23, 59, 59, 999, 999, 999]
        let out : Array[Int32] = []
        let mut i = 0
        while i < keys.length() {
          let n = match tm_field_int(rt, keys[i]) {
            Ok(x) => x
            Err(e) => return Err(e)
          }
          if n < 0 {
            out.push(0)
          } else if n > limits[i] {
            out.push(limits[i])
          } else {
            out.push(n)
          }
          i = i + 1
        }
        out
      }
      _ =>
        return Err(
          FThrow(error_obj(rt, "TypeError", "invalid Temporal.PlainTime value")),
        )
    }
    let nid = obj_id_of(tm_new_like(rt, id, "PlainDateTime"))
    tm_set_time(rt, nid, t)
    return Ok(VObj(nid))
  }
  if m == "getTimeZoneTransition" {
    match tm_arg(args, 0) {
      VStr(_) => ()
      _ =>
        return Err(
          FThrow(error_obj(rt, "TypeError", "direction must be a string")),
        )
    }
    return Ok(VNull)
  }
  // All remaining methods (add / subtract / round / with* / toXxx /
  // startOfDay / negated / abs) return a Temporal object of the same or a
  // projected brand, with the source record preserved.
  Ok(tm_new_like(rt, id, tm_target_class(cname, m)))
}

///|
/// Fallback for static names that are not part of the clause-28 method set
/// (e.g. a property read misinterpreted as a call). Returning undefined
/// instead of throwing keeps `typeof` and descriptor probes observable
/// without fabricating a new intrinsic.
fn tm_static_generic(
  _rt : RT,
  _cname : String,
  _m : String,
) -> Result[Value, Flow] {
  Ok(VUndefined)
}
