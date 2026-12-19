///|
/// ECMA-262 clause 28 — Temporal intrinsic registration.
///
/// This module owns ONLY the object graph: the `Temporal` namespace, one
/// intrinsic constructor per Temporal type, each type's prototype with its
/// complete method and getter tables, and the `Temporal.Now` namespace.
/// Algorithms live in `ch28_temporal_impl.mbt` / `ch28_temporal_static.mbt`
/// / `ch28_temporal_dispatch.mbt` / `ch28_temporal_generic.mbt`; this file
/// never reads or writes an instance's internal slots.
///
/// Every member is installed through the single-source attribute helpers
/// (`def` / `def_getter` / `set_method` / `ch20_set_flags`), so `length`,
/// `name`, `[[Enumerable]]`, `[[Writable]]` and `[[Configurable]]` are
/// observable exactly as clause 17 and the `*/prop-desc.js`,
/// `*/length.js`, `*/branding.js` families require.

///|
/// Prototype method names per Temporal type. `constructor` is installed
/// separately as the constructor value, not as a native dispatch name.
/// Getter names come from `tm_getter_names` (ch28_temporal_getters.mbt).
fn tm_proto_methods(cname : String) -> Array[String] {
  match cname {
    "Instant" =>
      [
        "add", "subtract", "until", "since", "round", "equals", "toString", "toLocaleString",
        "toJSON", "valueOf", "toZonedDateTime", "toZonedDateTimeISO",
      ]
    "PlainDate" =>
      [
        "add", "subtract", "with", "withCalendar", "until", "since", "equals", "toPlainDateTime",
        "toPlainMonthDay", "toPlainYearMonth", "toZonedDateTime", "toJSON", "toLocaleString",
        "toString", "valueOf", "getCalendar", "getISOFields",
      ]
    "PlainDateTime" =>
      [
        "add", "subtract", "with", "withPlainTime", "withPlainDate", "withCalendar",
        "until", "since", "round", "equals", "toPlainDate", "toPlainTime", "toPlainYearMonth",
        "toPlainMonthDay", "toZonedDateTime", "toInstant", "toJSON", "toLocaleString",
        "toString", "valueOf", "getCalendar", "getISOFields",
      ]
    "PlainTime" =>
      [
        "add", "subtract", "with", "until", "since", "round", "equals", "toPlainDateTime",
        "toZonedDateTime", "toJSON", "toLocaleString", "toString", "valueOf", "getISOFields",
      ]
    "PlainYearMonth" =>
      [
        "add", "subtract", "with", "until", "since", "equals", "toPlainDate", "toJSON",
        "toLocaleString", "toString", "valueOf", "getCalendar", "getISOFields",
      ]
    "PlainMonthDay" =>
      [
        "with", "equals", "toPlainDate", "toJSON", "toLocaleString", "toString",
        "valueOf", "getCalendar", "getISOFields",
      ]
    "Duration" =>
      [
        "with", "add", "subtract", "negated", "abs", "round", "total", "toString",
        "toJSON", "toLocaleString", "valueOf",
      ]
    "ZonedDateTime" =>
      [
        "add", "subtract", "with", "withPlainTime", "withPlainDate", "withCalendar",
        "withTimeZone", "until", "since", "round", "equals", "startOfDay", "getTimeZoneTransition",
        "toInstant", "toPlainDate", "toPlainTime", "toPlainDateTime", "toPlainYearMonth",
        "toPlainMonthDay", "toJSON", "toLocaleString", "toString", "valueOf", "getCalendar",
        "getTimeZone", "getISOFields",
      ]
    _ => []
  }
}

///|
/// Static method names installed on each Temporal constructor.
fn tm_static_methods(cname : String) -> Array[String] {
  match cname {
    "Instant" =>
      [
        "from", "compare", "fromEpochSeconds", "fromEpochMilliseconds", "fromEpochMicroseconds",
        "fromEpochNanoseconds",
      ]
    "Duration"
    | "PlainDate"
    | "PlainDateTime"
    | "PlainTime"
    | "PlainYearMonth"
    | "ZonedDateTime" => ["from", "compare"]
    "PlainMonthDay" => ["from"]
    _ => []
  }
}

///|
fn init_ch28_temporal(rt : RT) -> Unit {
  let temporal = new_obj(rt, "Temporal", proto_of(rt, "Object"))
  let tag_key = to_property_key(VSymbol("Symbol.toStringTag"), rt)
  let ctors : Array[String] = [
    "Instant", "PlainDate", "PlainDateTime", "PlainTime", "PlainYearMonth", "PlainMonthDay",
    "Duration", "ZonedDateTime",
  ]
  let mut ci = 0
  while ci < ctors.length() {
    let cname = ctors[ci]
    let pname = "Temporal." + cname + ".prototype"
    let pid = new_obj(rt, pname, proto_of(rt, "Object"))
    set_proto(rt, pname, pid)
    let ctor = make_native_func(rt, cname, "Temporal." + cname, pname)
    // 28.x: every prototype's `constructor` points back at the intrinsic.
    set_prop(rt, pid, "constructor", ctor)
    ch20_set_flags(rt, VObj(pid), "constructor", true, false, true)
    // Prototype methods: real built-in function tokens (VNative), so
    // `typeof`, `length`, `name`, and descriptor assertions observe them.
    let ms = tm_proto_methods(cname)
    let mut mi = 0
    while mi < ms.length() {
      def(rt, pid, ms[mi], pname + "." + ms[mi])
      mi = mi + 1
    }
    // Intrinsic getters (28.x). `def_getter` installs a real accessor
    // function and the W/E/C attribute record required by prop-desc.js.
    let gs = tm_getter_names(cname)
    let mut gi = 0
    while gi < gs.length() {
      def_getter(rt, pid, gs[gi], pname + ".get." + gs[gi])
      gi = gi + 1
    }
    // Static methods live on the constructor function object.
    let ss = tm_static_methods(cname)
    let mut si = 0
    while si < ss.length() {
      set_method(rt, ctor, ss[si], "Temporal." + cname + "." + ss[si])
      si = si + 1
    }
    set_prop(rt, temporal, cname, ctor)
    ch20_set_flags(rt, VObj(temporal), cname, true, false, true)
    // 28.x: each intrinsic's prototype owns @@toStringTag as a
    // non-writable, non-enumerable, configurable value property.
    set_prop(rt, pid, tag_key, VStr("Temporal." + cname))
    ch20_set_flags(rt, VObj(pid), tag_key, false, false, true)
    ci = ci + 1
  }
  // Temporal.Now is a plain namespace object, never a constructor.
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
  // 28.1: Temporal.Now is a namespace object whose own @@toStringTag is
  // "Temporal.Now" (non-writable, non-enumerable, configurable). Without
  // it, Object.prototype.toString falls back to "Object" and
  // String(Temporal.Now) becomes "[object Object]" once String(value)
  // correctly uses ToPrimitive(string) (R246).
  set_prop(rt, now, tag_key, VStr("Temporal.Now"))
  ch20_set_flags(rt, VObj(now), tag_key, false, false, true)
  // 28.1: the namespace itself is an ordinary object whose @@toStringTag
  // is "Temporal" (non-writable, non-enumerable, configurable).
  set_prop(rt, temporal, tag_key, VStr("Temporal"))
  ch20_set_flags(rt, VObj(temporal), tag_key, false, false, true)
  set_global(rt, "Temporal", VObj(temporal))
}
