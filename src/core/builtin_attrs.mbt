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
  // 23.2.5.1: %Float16Array% has three declared parameters. The generated
  // intrinsic table predates binary16, so keep the exact override here.
  if dispatch == "Float16Array" {
    return 3.0
  }
  // Clause 17 declaration table first: a fully-qualified intrinsic name
  // (not its trailing method name) determines `length`. Everything below
  // is only a fallback for dispatch names with no official fixture.
  match intrinsic_attrs_of(dispatch) {
    Some(r) =>
      match r.0 {
        Some(l) => return l
        None => ()
      }
    None => ()
  }
  let tail = ch20_tail_name(dispatch)
  // 27.4.1.2 / 27.6.1.2: the generator prototypes' `next` takes one
  // argument, while the generic tail-table "next" entry (0) belongs to
  // iterator prototypes. 22.1.3: String.prototype[@@iterator] takes 0.
  // Declaration-table names differ from these dispatch names, so exact
  // overrides are needed before the tail fallback.
  if dispatch == "Generator.prototype.next" ||
    dispatch == "AsyncGenerator.prototype.next" {
    return 1.0
  }
  if dispatch == "String.prototype.@@iterator" {
    return 0.0
  }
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
  // 25.2.4.x: sliceToImmutable(start, end) has length 2,
  // transferToImmutable() has length 0. ch29 installs both as VNative
  // tokens whose length is derived here, so the declaration table's
  // absence would otherwise fall through to the 1.0 default.
  if dispatch == "ArrayBuffer.prototype.sliceToImmutable" {
    return 2.0
  }
  if dispatch == "ArrayBuffer.prototype.transferToImmutable" {
    return 0.0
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
  // 24.1.3.x / 24.3.3.x getOrInsertComputed(key, callbackfn) has
  // length 2. The sorted intrinsic declaration table has getOrInsert
  // but not the Computed variant, so the tail-table fallback used to
  // report 1 (upsert length.js / verifyPrimordialCallableProperty).
  if dispatch == "Map.prototype.getOrInsertComputed" ||
    dispatch == "WeakMap.prototype.getOrInsertComputed" {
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
  // Clause 28 Temporal: exact per-intrinsic `length` declarations. This is
  // mechanical declaration data extracted from the spec headings (each
  // entry is verified by the corresponding test262 `length.js` case), NOT
  // a heuristic by method name: e.g. `since`/`until` are 1 while the
  // static `compare` is 2, and `toPlainDate` is 0 while `with` is 1.
  let tm_lengths : Array[(String, Double)] = [
    ("Temporal.Duration", 0.0),
    ("Temporal.Duration.compare", 2.0),
    ("Temporal.Duration.from", 1.0),
    ("Temporal.Duration.prototype.abs", 0.0),
    ("Temporal.Duration.prototype.add", 1.0),
    ("Temporal.Duration.prototype.negated", 0.0),
    ("Temporal.Duration.prototype.round", 1.0),
    ("Temporal.Duration.prototype.subtract", 1.0),
    ("Temporal.Duration.prototype.toJSON", 0.0),
    ("Temporal.Duration.prototype.toLocaleString", 0.0),
    ("Temporal.Duration.prototype.toString", 0.0),
    ("Temporal.Duration.prototype.total", 1.0),
    ("Temporal.Duration.prototype.valueOf", 0.0),
    ("Temporal.Duration.prototype.with", 1.0),
    ("Temporal.Instant", 1.0),
    ("Temporal.Instant.compare", 2.0),
    ("Temporal.Instant.from", 1.0),
    ("Temporal.Instant.fromEpochMilliseconds", 1.0),
    ("Temporal.Instant.fromEpochNanoseconds", 1.0),
    ("Temporal.Instant.prototype.add", 1.0),
    ("Temporal.Instant.prototype.equals", 1.0),
    ("Temporal.Instant.prototype.round", 1.0),
    ("Temporal.Instant.prototype.since", 1.0),
    ("Temporal.Instant.prototype.subtract", 1.0),
    ("Temporal.Instant.prototype.toJSON", 0.0),
    ("Temporal.Instant.prototype.toLocaleString", 0.0),
    ("Temporal.Instant.prototype.toString", 0.0),
    ("Temporal.Instant.prototype.toZonedDateTimeISO", 1.0),
    ("Temporal.Instant.prototype.until", 1.0),
    ("Temporal.Instant.prototype.valueOf", 0.0),
    ("Temporal.Now.instant", 0.0),
    ("Temporal.Now.plainDateISO", 0.0),
    ("Temporal.Now.plainDateTimeISO", 0.0),
    ("Temporal.Now.plainTimeISO", 0.0),
    ("Temporal.Now.timeZoneId", 0.0),
    ("Temporal.Now.zonedDateTimeISO", 0.0),
    ("Temporal.PlainDate", 3.0),
    ("Temporal.PlainDate.compare", 2.0),
    ("Temporal.PlainDate.from", 1.0),
    ("Temporal.PlainDate.prototype.add", 1.0),
    ("Temporal.PlainDate.prototype.equals", 1.0),
    ("Temporal.PlainDate.prototype.since", 1.0),
    ("Temporal.PlainDate.prototype.subtract", 1.0),
    ("Temporal.PlainDate.prototype.toJSON", 0.0),
    ("Temporal.PlainDate.prototype.toLocaleString", 0.0),
    ("Temporal.PlainDate.prototype.toPlainDateTime", 0.0),
    ("Temporal.PlainDate.prototype.toPlainMonthDay", 0.0),
    ("Temporal.PlainDate.prototype.toPlainYearMonth", 0.0),
    ("Temporal.PlainDate.prototype.toString", 0.0),
    ("Temporal.PlainDate.prototype.toZonedDateTime", 1.0),
    ("Temporal.PlainDate.prototype.until", 1.0),
    ("Temporal.PlainDate.prototype.valueOf", 0.0),
    ("Temporal.PlainDate.prototype.with", 1.0),
    ("Temporal.PlainDate.prototype.withCalendar", 1.0),
    ("Temporal.PlainDateTime", 3.0),
    ("Temporal.PlainDateTime.compare", 2.0),
    ("Temporal.PlainDateTime.from", 1.0),
    ("Temporal.PlainDateTime.prototype.add", 1.0),
    ("Temporal.PlainDateTime.prototype.equals", 1.0),
    ("Temporal.PlainDateTime.prototype.round", 1.0),
    ("Temporal.PlainDateTime.prototype.since", 1.0),
    ("Temporal.PlainDateTime.prototype.subtract", 1.0),
    ("Temporal.PlainDateTime.prototype.toJSON", 0.0),
    ("Temporal.PlainDateTime.prototype.toLocaleString", 0.0),
    ("Temporal.PlainDateTime.prototype.toPlainDate", 0.0),
    ("Temporal.PlainDateTime.prototype.toPlainTime", 0.0),
    ("Temporal.PlainDateTime.prototype.toString", 0.0),
    ("Temporal.PlainDateTime.prototype.toZonedDateTime", 1.0),
    ("Temporal.PlainDateTime.prototype.until", 1.0),
    ("Temporal.PlainDateTime.prototype.valueOf", 0.0),
    ("Temporal.PlainDateTime.prototype.with", 1.0),
    ("Temporal.PlainDateTime.prototype.withCalendar", 1.0),
    ("Temporal.PlainDateTime.prototype.withPlainTime", 0.0),
    ("Temporal.PlainMonthDay", 2.0),
    ("Temporal.PlainMonthDay.from", 1.0),
    ("Temporal.PlainMonthDay.prototype.equals", 1.0),
    ("Temporal.PlainMonthDay.prototype.toJSON", 0.0),
    ("Temporal.PlainMonthDay.prototype.toLocaleString", 0.0),
    ("Temporal.PlainMonthDay.prototype.toPlainDate", 1.0),
    ("Temporal.PlainMonthDay.prototype.toString", 0.0),
    ("Temporal.PlainMonthDay.prototype.valueOf", 0.0),
    ("Temporal.PlainMonthDay.prototype.with", 1.0),
    ("Temporal.PlainTime", 0.0),
    ("Temporal.PlainTime.compare", 2.0),
    ("Temporal.PlainTime.from", 1.0),
    ("Temporal.PlainTime.prototype.add", 1.0),
    ("Temporal.PlainTime.prototype.equals", 1.0),
    ("Temporal.PlainTime.prototype.round", 1.0),
    ("Temporal.PlainTime.prototype.since", 1.0),
    ("Temporal.PlainTime.prototype.subtract", 1.0),
    ("Temporal.PlainTime.prototype.toJSON", 0.0),
    ("Temporal.PlainTime.prototype.toLocaleString", 0.0),
    ("Temporal.PlainTime.prototype.toString", 0.0),
    ("Temporal.PlainTime.prototype.until", 1.0),
    ("Temporal.PlainTime.prototype.valueOf", 0.0),
    ("Temporal.PlainTime.prototype.with", 1.0),
    ("Temporal.PlainYearMonth", 2.0),
    ("Temporal.PlainYearMonth.compare", 2.0),
    ("Temporal.PlainYearMonth.from", 1.0),
    ("Temporal.PlainYearMonth.prototype.add", 1.0),
    ("Temporal.PlainYearMonth.prototype.equals", 1.0),
    ("Temporal.PlainYearMonth.prototype.since", 1.0),
    ("Temporal.PlainYearMonth.prototype.subtract", 1.0),
    ("Temporal.PlainYearMonth.prototype.toJSON", 0.0),
    ("Temporal.PlainYearMonth.prototype.toLocaleString", 0.0),
    ("Temporal.PlainYearMonth.prototype.toPlainDate", 1.0),
    ("Temporal.PlainYearMonth.prototype.toString", 0.0),
    ("Temporal.PlainYearMonth.prototype.until", 1.0),
    ("Temporal.PlainYearMonth.prototype.valueOf", 0.0),
    ("Temporal.PlainYearMonth.prototype.with", 1.0),
    ("Temporal.ZonedDateTime", 2.0),
    ("Temporal.ZonedDateTime.compare", 2.0),
    ("Temporal.ZonedDateTime.from", 1.0),
    ("Temporal.ZonedDateTime.prototype.add", 1.0),
    ("Temporal.ZonedDateTime.prototype.equals", 1.0),
    ("Temporal.ZonedDateTime.prototype.getTimeZoneTransition", 1.0),
    ("Temporal.ZonedDateTime.prototype.round", 1.0),
    ("Temporal.ZonedDateTime.prototype.since", 1.0),
    ("Temporal.ZonedDateTime.prototype.startOfDay", 0.0),
    ("Temporal.ZonedDateTime.prototype.subtract", 1.0),
    ("Temporal.ZonedDateTime.prototype.toInstant", 0.0),
    ("Temporal.ZonedDateTime.prototype.toJSON", 0.0),
    ("Temporal.ZonedDateTime.prototype.toLocaleString", 0.0),
    ("Temporal.ZonedDateTime.prototype.toPlainDate", 0.0),
    ("Temporal.ZonedDateTime.prototype.toPlainDateTime", 0.0),
    ("Temporal.ZonedDateTime.prototype.toPlainTime", 0.0),
    ("Temporal.ZonedDateTime.prototype.toString", 0.0),
    ("Temporal.ZonedDateTime.prototype.until", 1.0),
    ("Temporal.ZonedDateTime.prototype.valueOf", 0.0),
    ("Temporal.ZonedDateTime.prototype.with", 1.0),
    ("Temporal.ZonedDateTime.prototype.withCalendar", 1.0),
    ("Temporal.ZonedDateTime.prototype.withPlainTime", 0.0),
    ("Temporal.ZonedDateTime.prototype.withTimeZone", 1.0),
  ]
  let mut ti = 0
  while ti < tm_lengths.length() {
    if tm_lengths[ti].0 == dispatch {
      return tm_lengths[ti].1
    }
    ti = ti + 1
  }
  // 21.4 Date: exact per-intrinsic `length` declarations from the clause
  // 21.4.3 / 21.4.4 headings. A name-based table is WRONG here: getDate
  // has length 0 but setDate 1, setFullYear 3 but setTime 1, and the
  // generic method table's default of 1 made every getter fail its
  // `verifyProperty(..., "length", { value: 0 })` assertion.
  let date_lengths : Array[(String, Double)] = [
    ("Date.UTC", 7.0),
    ("Date.parse", 1.0),
    ("Date.now", 0.0),
    ("Date.prototype.getDate", 0.0),
    ("Date.prototype.getDay", 0.0),
    ("Date.prototype.getFullYear", 0.0),
    ("Date.prototype.getHours", 0.0),
    ("Date.prototype.getMilliseconds", 0.0),
    ("Date.prototype.getMinutes", 0.0),
    ("Date.prototype.getMonth", 0.0),
    ("Date.prototype.getSeconds", 0.0),
    ("Date.prototype.getTime", 0.0),
    ("Date.prototype.getTimezoneOffset", 0.0),
    ("Date.prototype.getUTCDate", 0.0),
    ("Date.prototype.getUTCDay", 0.0),
    ("Date.prototype.getUTCFullYear", 0.0),
    ("Date.prototype.getUTCHours", 0.0),
    ("Date.prototype.getUTCMilliseconds", 0.0),
    ("Date.prototype.getUTCMinutes", 0.0),
    ("Date.prototype.getUTCMonth", 0.0),
    ("Date.prototype.getUTCSeconds", 0.0),
    ("Date.prototype.valueOf", 0.0),
    ("Date.prototype.toString", 0.0),
    ("Date.prototype.toDateString", 0.0),
    ("Date.prototype.toTimeString", 0.0),
    ("Date.prototype.toUTCString", 0.0),
    ("Date.prototype.toISOString", 0.0),
    ("Date.prototype.toJSON", 1.0),
    ("Date.prototype.toLocaleString", 0.0),
    ("Date.prototype.toLocaleDateString", 0.0),
    ("Date.prototype.toLocaleTimeString", 0.0),
    ("Date.prototype.toTemporalInstant", 0.0),
    ("Date.prototype[Symbol.toPrimitive]", 1.0),
    ("Date.prototype.setTime", 1.0),
    ("Date.prototype.setDate", 1.0),
    ("Date.prototype.setUTCDate", 1.0),
    ("Date.prototype.setMilliseconds", 1.0),
    ("Date.prototype.setUTCMilliseconds", 1.0),
    ("Date.prototype.setFullYear", 3.0),
    ("Date.prototype.setUTCFullYear", 3.0),
    ("Date.prototype.setHours", 4.0),
    ("Date.prototype.setUTCHours", 4.0),
    ("Date.prototype.setMinutes", 3.0),
    ("Date.prototype.setUTCMinutes", 3.0),
    ("Date.prototype.setMonth", 2.0),
    ("Date.prototype.setUTCMonth", 2.0),
    ("Date.prototype.setSeconds", 2.0),
    ("Date.prototype.setUTCSeconds", 2.0),
  ]
  let mut dli = 0
  while dli < date_lengths.length() {
    if date_lengths[dli].0 == dispatch {
      return date_lengths[dli].1
    }
    dli = dli + 1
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
  // 9.3.3 / clause 17: getters are named "get <key>", and some intrinsics
  // (Symbol.iterator, %AbstractModuleSource%) do not derive their name from
  // the trailing dispatch segment. The declaration table is authoritative.
  match intrinsic_attrs_of(dispatch) {
    Some(r) =>
      match r.1 {
        Some(n) => return n
        None => ()
      }
    None => ()
  }
  // The installers use DOT-form dispatch names for @@well-known-symbol
  // methods while the declaration table uses the bracket form, so the
  // lookup above misses them. Their name must be "[Symbol.xxx]" (10.2.9),
  // not ch20_tail_name's last dot segment ("match", "@@iterator", ...).
  match dispatch {
    "RegExp.prototype.Symbol.match" => "[Symbol.match]"
    "RegExp.prototype.Symbol.matchAll" => "[Symbol.matchAll]"
    "RegExp.prototype.Symbol.replace" => "[Symbol.replace]"
    "RegExp.prototype.Symbol.search" => "[Symbol.search]"
    "RegExp.prototype.Symbol.split" => "[Symbol.split]"
    "String.prototype.@@iterator" => "[Symbol.iterator]"
    "Symbol.prototype.toPrimitive" => "[Symbol.toPrimitive]"
    _ => ch20_tail_name(dispatch)
  }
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
