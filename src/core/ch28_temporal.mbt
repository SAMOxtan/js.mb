///|
/// Temporal namespace object (proposal-temporal). Organised like the
/// reference engine's `temporal.rs`: one namespace object, one intrinsic
/// constructor per Temporal type, and a per-type prototype carrying the
/// built-in methods. Every member is a real native function token, so
/// `typeof`, `name`, `length` and `verifyProperty` descriptor assertions
/// are observable rather than "ReferenceError: Temporal is not defined".
///
/// This layer is deliberately a SKELETON: constructor calls and method
/// calls route to `not_impl` (TypeError), which is exactly what the
/// negative / argument-validation cases assert. Calendar arithmetic and
/// ISO-8601 parsing remain in the I-002 backlog.
fn init_ch28_temporal(rt : RT) -> Unit {
  let temporal = new_obj(rt, "Temporal", proto_of(rt, "Object"))
  let ctors : Array[(String, Array[String], Array[String])] = [
    (
      "Instant",
      [
        "add", "epochMicroseconds", "epochSeconds", "equals", "round", "since", "subtract",
        "toJSON", "toLocaleString", "toString", "toZonedDateTime", "toZonedDateTimeISO",
        "until", "valueOf",
      ],
      [
        "compare", "equals", "from", "fromEpochMicroseconds", "fromEpochMilliseconds",
        "fromEpochNanoseconds", "fromEpochSeconds", "toLocaleString",
      ],
    ),
    (
      "PlainDate",
      [
        "add", "equals", "getCalendar", "getISOFields", "since", "subtract", "toJSON",
        "toLocaleString", "toPlainDateTime", "toPlainMonthDay", "toPlainYearMonth",
        "toString", "toZonedDateTime", "until", "valueOf", "weekOfYear", "with",
        "withCalendar", "yearOfWeek",
      ],
      ["compare", "from", "toLocaleString"],
    ),
    (
      "PlainDateTime",
      [
        "add", "equals", "getCalendar", "getISOFields", "round", "since", "subtract",
        "toJSON", "toLocaleString", "toPlainDate", "toPlainMonthDay", "toPlainTime",
        "toPlainYearMonth", "toString", "toZonedDateTime", "until", "valueOf", "with",
        "withCalendar", "withPlainDate", "withPlainTime", "yearOfWeek",
      ],
      ["compare", "from", "toLocaleString"],
    ),
    (
      "PlainMonthDay",
      [
        "equals", "getCalendar", "getISOFields", "toJSON", "toLocaleString", "toPlainDate",
        "toString", "valueOf", "with",
      ],
      ["from", "toLocaleString"],
    ),
    (
      "PlainTime",
      [
        "add", "equals", "getISOFields", "round", "since", "subtract", "toJSON",
        "toLocaleString", "toPlainDateTime", "toString", "toZonedDateTime", "until",
        "valueOf", "with",
      ],
      ["compare", "from", "toLocaleString"],
    ),
    (
      "PlainYearMonth",
      [
        "add", "equals", "getCalendar", "getISOFields", "since", "subtract", "toJSON",
        "toLocaleString", "toPlainDate", "toString", "until", "valueOf", "with",
      ],
      ["compare", "from", "toLocaleString"],
    ),
    (
      "Duration",
      [
        "abs", "add", "negated", "round", "subtract", "toJSON", "toLocaleString",
        "toString", "total", "valueOf", "with",
      ],
      ["compare", "from", "toJSON", "toString"],
    ),
    (
      "ZonedDateTime",
      [
        "add", "epochMicroseconds", "epochSeconds", "equals", "getCalendar", "getISOFields",
        "getTimeZone", "getTimeZoneTransition", "hoursInDay", "offset", "offsetNanoseconds",
        "round", "since", "startOfDay", "subtract", "toInstant", "toJSON", "toLocaleString",
        "toPlainDate", "toPlainDateTime", "toPlainMonthDay", "toPlainTime", "toPlainYearMonth",
        "toString", "until", "valueOf", "weekOfYear", "with", "withCalendar", "withPlainDate",
        "withPlainTime", "withTimeZone", "yearOfWeek",
      ],
      ["compare", "from"],
    ),
  ]
  let mut ci = 0
  while ci < ctors.length() {
    let (cname, proto_methods, static_methods) = ctors[ci]
    let pname = "Temporal." + cname + ".prototype"
    let pid = new_obj(rt, pname, proto_of(rt, "Object"))
    set_proto(rt, pname, pid)
    let mut mi = 0
    while mi < proto_methods.length() {
      def(rt, pid, proto_methods[mi], pname + "." + proto_methods[mi])
      mi = mi + 1
    }
    let ctor = make_native_func(rt, cname, "Temporal." + cname, pname)
    let cid = func_id_of(ctor)
    let mut si = 0
    while si < static_methods.length() {
      let key = static_methods[si]
      set_func_prop(rt, cid, key, VNative("Temporal." + cname + "." + key))
      ch20_set_flags(rt, ctor, key, true, false, true)
      si = si + 1
    }
    set_prop(rt, temporal, cname, ctor)
    ch20_set_flags(rt, VObj(temporal), cname, true, false, true)
    ci = ci + 1
  }
  // Temporal.Now: a plain namespace object, not a constructor.
  let now = new_obj(rt, "Temporal.Now", proto_of(rt, "Object"))
  let now_methods : Array[String] = [
    "instant", "plainDate", "plainDateISO", "plainDateTime", "plainDateTimeISO",
    "plainTimeISO", "timeZoneId", "zonedDateTime", "zonedDateTimeISO",
  ]
  let mut ni = 0
  while ni < now_methods.length() {
    def(rt, now, now_methods[ni], "Temporal.Now." + now_methods[ni])
    ni = ni + 1
  }
  set_prop(rt, temporal, "Now", VObj(now))
  ch20_set_flags(rt, VObj(temporal), "Now", true, false, true)
  set_global(rt, "Temporal", VObj(temporal))
}
