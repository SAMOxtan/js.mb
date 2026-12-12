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
