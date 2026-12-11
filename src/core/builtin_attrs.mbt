///|
/// 9.3.3 CreateBuiltinFunction and clause 17 (ECMAScript Standard Built-in
/// Objects). This module is the SINGLE source of truth for intrinsic property
/// attributes; installers (def / set_global / make_func) and readers
/// (spec_has_own_prop / get_value_prop / ch20_flags_of) both consult it.
///
/// Three canonical attribute records:
///   - a built-in function's own `length` / `name`:  W=false E=false C=true
///   - the property HOLDING a built-in method/constructor: W=true E=false C=true
///   - global value properties and Math/Number constants: W=false E=false C=false
///
/// Keeping the declarations here (instead of scattering `set_prop` calls)
/// means a new intrinsic cannot be installed without its attributes, and the
/// descriptor APIs never have to guess.

///|
/// Canonical `length` of a native function, by dispatch name. The table is
/// keyed by the last segment (the method name), with a small prefix override
/// table for homonyms that differ by receiver (e.g. String#indexOf vs
/// Array#indexOf have the same length, but Date.UTC does not).
///
/// This is declaration data, not test data: each entry is the number of named
/// parameters in the corresponding ECMA-262 subclause heading. Rest params
/// are excluded, per clause 17.
fn builtin_length_of(dispatch : String) -> Double {
  let tail = ch20_tail_name(dispatch)
  // Prefix-specific overrides (checked first, O(1) on the common path).
  if dispatch == "Date.UTC" {
    return 7.0
  }
  if dispatch == "Date.now" || dispatch == "Math.random" {
    return 0.0
  }
  if dispatch == "eval" {
    return 1.0
  }
  if dispatch == "parseInt" {
    return 2.0
  }
  if dispatch == "JSON.parse" {
    return 2.0
  }
  if dispatch == "JSON.stringify" {
    return 3.0
  }
  // 20.1.2.3 defineProperties ( O, Properties ) has length 2;
  // 20.1.2.4 defineProperty ( O, P, Attributes ) has length 3. The two
  // were previously conflated to 3, which failed the intrinsic `.length`
  // assertions in test/built-ins/Object/defineProperties.
  if dispatch == "Object.defineProperty" {
    return 3.0
  }
  if dispatch == "Object.defineProperties" {
    return 2.0
  }
  if dispatch == "Function.prototype.bind" {
    return 1.0
  }
  if dispatch == "Function.prototype.apply" {
    return 2.0
  }
  if dispatch == "Function.prototype.call" {
    return 1.0
  }
  // proposal-temporal: constructor `length` values (28.x headings).
  let t_ctors : Array[(String, Double)] = [
    ("Temporal.Instant", 1.0),
    ("Temporal.PlainDate", 3.0),
    ("Temporal.PlainDateTime", 3.0),
    ("Temporal.PlainMonthDay", 2.0),
    ("Temporal.PlainTime", 0.0),
    ("Temporal.PlainYearMonth", 2.0),
    ("Temporal.Duration", 0.0),
    ("Temporal.ZonedDateTime", 2.0),
  ]
  let mut ti = 0
  while ti < t_ctors.length() {
    if t_ctors[ti].0 == dispatch {
      return t_ctors[ti].1
    }
    ti = ti + 1
  }
  // Methods whose `length` is 0 (all other Temporal methods have 1).
  if str_contains(dispatch, "Temporal.") {
    let zero_tails : Array[String] = [
      "toString", "toJSON", "valueOf", "getISOFields", "abs", "negated", "startOfDay",
      "hoursInDay", "offsetNanoseconds", "epochSeconds", "epochMicroseconds", "weekOfYear",
      "yearOfWeek", "getCalendar", "getTimeZone", "toLocaleString",
    ]
    let mut zi = 0
    while zi < zero_tails.length() {
      if tail == zero_tails[zi] {
        return 0.0
      }
      zi = zi + 1
    }
    let two_tails : Array[String] = ["until", "since"]
    let mut wi = 0
    while wi < two_tails.length() {
      if tail == two_tails[wi] {
        return 2.0
      }
      wi = wi + 1
    }
    return 1.0
  }
  // Clause 17 constructor headings. A constructor dispatch name has no ".",
  // so this short table is consulted before the method-name table; every
  // other constructor defaults to 1 (one required parameter).
  let ctors : Array[(String, Double)] = [
    ("Map", 0.0),
    ("Set", 0.0),
    ("WeakMap", 0.0),
    ("WeakSet", 0.0),
    ("Symbol", 0.0),
    ("RegExp", 2.0),
    ("Date", 7.0),
    ("AggregateError", 2.0),
  ]
  let mut ci = 0
  while ci < ctors.length() {
    if ctors[ci].0 == dispatch {
      return ctors[ci].1
    }
    ci = ci + 1
  }
  // Method-name table. Kept as a flat array of pairs: it is consulted once at
  // install time (the value is cached in the owner's hidden attribute record)
  // and once per `getOwnPropertyDescriptor` on a VNative — never in a hot
  // property-read loop.
  let table : Array[(String, Double)] = [
    ("getPrototypeOf", 1.0),
    ("setPrototypeOf", 2.0),
    ("getOwnPropertyDescriptor", 2.0),
    ("getOwnPropertyDescriptors", 1.0),
    ("getOwnPropertyNames", 1.0),
    ("getOwnPropertySymbols", 1.0),
    ("preventExtensions", 1.0),
    ("isExtensible", 1.0),
    ("isFrozen", 1.0),
    ("isSealed", 1.0),
    ("freeze", 1.0),
    ("seal", 1.0),
    ("isPrototypeOf", 1.0),
    ("hasOwnProperty", 1.0),
    ("propertyIsEnumerable", 1.0),
    ("toLocaleString", 0.0),
    ("keys", 1.0),
    ("values", 1.0),
    ("entries", 1.0),
    ("assign", 2.0),
    ("is", 2.0),
    ("create", 2.0),
    ("fromEntries", 1.0),
    ("from", 1.0),
    ("of", 0.0),
    ("parse", 1.0),
    ("stringify", 3.0),
    ("abs", 1.0),
    ("acos", 1.0),
    ("acosh", 1.0),
    ("asin", 1.0),
    ("asinh", 1.0),
    ("atan", 1.0),
    ("atanh", 1.0),
    ("cbrt", 1.0),
    ("ceil", 1.0),
    ("clz32", 1.0),
    ("cos", 1.0),
    ("cosh", 1.0),
    ("exp", 1.0),
    ("expm1", 1.0),
    ("floor", 1.0),
    ("fround", 1.0),
    ("log", 1.0),
    ("log1p", 1.0),
    ("log10", 1.0),
    ("log2", 1.0),
    ("round", 1.0),
    ("sign", 1.0),
    ("sin", 1.0),
    ("sinh", 1.0),
    ("sqrt", 1.0),
    ("tan", 1.0),
    ("tanh", 1.0),
    ("trunc", 1.0),
    ("imul", 2.0),
    ("atan2", 2.0),
    ("pow", 2.0),
    ("hypot", 2.0),
    ("max", 2.0),
    ("min", 2.0),
    ("sumPrecise", 1.0),
    ("isNaN", 1.0),
    ("isFinite", 1.0),
    ("isInteger", 1.0),
    ("isSafeInteger", 1.0),
    ("parseFloat", 1.0),
    ("asIntN", 2.0),
    ("asUintN", 2.0),
    ("resolve", 1.0),
    ("reject", 1.0),
    ("all", 1.0),
    ("race", 1.0),
    ("allSettled", 1.0),
    ("any", 1.0),
    ("withResolvers", 0.0),
    ("concat", 1.0),
    ("copyWithin", 2.0),
    ("fill", 1.0),
    ("filter", 1.0),
    ("find", 1.0),
    ("findIndex", 1.0),
    ("findLast", 1.0),
    ("findLastIndex", 1.0),
    ("flat", 0.0),
    ("flatMap", 1.0),
    ("forEach", 1.0),
    ("includes", 1.0),
    ("indexOf", 1.0),
    ("lastIndexOf", 1.0),
    ("join", 1.0),
    ("map", 1.0),
    ("pop", 0.0),
    ("push", 1.0),
    ("reduce", 1.0),
    ("reduceRight", 1.0),
    ("reverse", 0.0),
    ("shift", 0.0),
    ("slice", 2.0),
    ("some", 1.0),
    ("sort", 1.0),
    ("splice", 2.0),
    ("unshift", 1.0),
    ("every", 1.0),
    ("at", 1.0),
    ("charAt", 1.0),
    ("charCodeAt", 1.0),
    ("codePointAt", 1.0),
    ("endsWith", 1.0),
    ("localeCompare", 1.0),
    ("match", 1.0),
    ("matchAll", 1.0),
    ("normalize", 0.0),
    ("padEnd", 1.0),
    ("padStart", 1.0),
    ("repeat", 1.0),
    ("replace", 2.0),
    ("replaceAll", 2.0),
    ("search", 1.0),
    ("split", 2.0),
    ("startsWith", 1.0),
    ("substring", 2.0),
    ("toLowerCase", 0.0),
    ("toUpperCase", 0.0),
    ("trim", 0.0),
    ("trimEnd", 0.0),
    ("trimStart", 0.0),
    ("toString", 0.0),
    ("valueOf", 0.0),
    ("test", 1.0),
    ("exec", 1.0),
    ("compile", 1.0),
    ("has", 1.0),
    ("add", 1.0),
    ("delete", 1.0),
    ("clear", 0.0),
    ("get", 1.0),
    ("set", 2.0),
    ("deref", 0.0),
    ("unregister", 1.0),
    ("register", 3.0),
    ("next", 0.0),
    ("return", 1.0),
    ("throw", 1.0),
    ("then", 2.0),
    ("catch", 1.0),
    ("finally", 1.0),
    ("decodeURI", 1.0),
    ("decodeURIComponent", 1.0),
    ("encodeURI", 1.0),
    ("encodeURIComponent", 1.0),
    ("escape", 1.0),
    ("unescape", 1.0),
    ("apply", 2.0),
    ("call", 1.0),
    ("bind", 1.0),
    ("now", 0.0),
    ("UTC", 7.0),
    ("revocable", 2.0),
    ("ownKeys", 1.0),
  ]
  let mut i = 0
  while i < table.length() {
    if table[i].0 == tail {
      return table[i].1
    }
    i = i + 1
  }
  1.0
}

///|
/// Own `name` of a native function. `Object.getPrototypeOf` -> "getPrototypeOf".
fn builtin_name_of(dispatch : String) -> String {
  ch20_tail_name(dispatch)
}

///|
/// `VNative` has no per-instance storage (it is a dispatch token), so its two
/// own properties are derived from the dispatch name. Every reader must use
/// these three functions rather than reaching into `props` directly.
fn is_native_own_key(key : String) -> Bool {
  key == "length" || key == "name"
}

///|
/// Realm-scoped key for a deleted derived property of a `VNative` token.
/// NUL cannot appear in a fully-qualified built-in dispatch name, so the
/// concatenation is unambiguous without a nested map.
fn native_deleted_key(dispatch : String, key : String) -> String {
  dispatch + char_of(0) + key
}

///|
fn native_own_value(dispatch : String, key : String) -> Value {
  if key == "length" {
    VNum(builtin_length_of(dispatch))
  } else if key == "name" {
    VStr(builtin_name_of(dispatch))
  } else {
    VUndefined
  }
}
