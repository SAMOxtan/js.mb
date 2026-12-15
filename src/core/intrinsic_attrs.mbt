///|
/// Clause 17 / 9.3.3 CreateBuiltinFunction: intrinsic Function
/// objects' own `length` and `name` values, derived mechanically
/// from the official test262 length.js / name.js fixtures by
/// tools/t262/emit_intrinsic_attrs.py. Keyed by full dispatch name
/// (never by the trailing method name), sorted for binary search.
/// `name` is optional: fixtures only assert it where it exists.
/// The row accessor is a pure match (no per-lookup allocation).
fn intrinsic_attrs_count() -> Int32 {
  673
}

///|
fn intrinsic_attrs_row(i : Int32) -> (String, Double?, String?) {
  match i {
    0 => ("$262.AbstractModuleSource", Some(0.0), Some("AbstractModuleSource"))
    1 => ("AggregateError", Some(2.0), Some("AggregateError"))
    2 => ("AggregateError.prototype", None, Some("AggregateError"))
    3 => ("Array", Some(1.0), Some("Array"))
    4 => ("Array.fromAsync", Some(1.0), Some("fromAsync"))
    5 => ("Array.isArray", None, Some("isArray"))
    6 => ("Array.of", Some(0.0), Some("of"))
    7 => ("Array.prototype.at", Some(1.0), None)
    8 => ("Array.prototype.concat", Some(1.0), Some("concat"))
    9 => ("Array.prototype.copyWithin", Some(2.0), Some("copyWithin"))
    10 => ("Array.prototype.entries", Some(0.0), Some("entries"))
    11 => ("Array.prototype.every", Some(1.0), Some("every"))
    12 => ("Array.prototype.fill", Some(1.0), Some("fill"))
    13 => ("Array.prototype.filter", Some(1.0), Some("filter"))
    14 => ("Array.prototype.find", Some(1.0), Some("find"))
    15 => ("Array.prototype.findIndex", Some(1.0), Some("findIndex"))
    16 => ("Array.prototype.forEach", Some(1.0), Some("forEach"))
    17 => ("Array.prototype.includes", Some(1.0), Some("includes"))
    18 => ("Array.prototype.indexOf", Some(1.0), Some("indexOf"))
    19 => ("Array.prototype.join", Some(1.0), Some("join"))
    20 => ("Array.prototype.keys", Some(0.0), Some("keys"))
    21 => ("Array.prototype.lastIndexOf", Some(1.0), Some("lastIndexOf"))
    22 => ("Array.prototype.map", Some(1.0), Some("map"))
    23 => ("Array.prototype.pop", Some(0.0), Some("pop"))
    24 => ("Array.prototype.push", Some(1.0), Some("push"))
    25 => ("Array.prototype.reduce", Some(1.0), Some("reduce"))
    26 => ("Array.prototype.reduceRight", Some(1.0), Some("reduceRight"))
    27 => ("Array.prototype.reverse", Some(0.0), Some("reverse"))
    28 => ("Array.prototype.shift", Some(0.0), Some("shift"))
    29 => ("Array.prototype.slice", Some(2.0), Some("slice"))
    30 => ("Array.prototype.some", Some(1.0), Some("some"))
    31 => ("Array.prototype.sort", Some(1.0), Some("sort"))
    32 => ("Array.prototype.splice", Some(2.0), Some("splice"))
    33 => ("Array.prototype.toLocaleString", Some(0.0), Some("toLocaleString"))
    34 => ("Array.prototype.toReversed", Some(0.0), Some("toReversed"))
    35 => ("Array.prototype.toSorted", Some(1.0), Some("toSorted"))
    36 => ("Array.prototype.toSpliced", Some(2.0), Some("toSpliced"))
    37 => ("Array.prototype.toString", Some(0.0), Some("toString"))
    38 => ("Array.prototype.unshift", Some(1.0), Some("unshift"))
    39 => ("Array.prototype.values", Some(0.0), Some("values"))
    40 => ("Array.prototype.with", Some(2.0), Some("with"))
    41 => ("ArrayBuffer", Some(1.0), None)
    42 => ("ArrayBuffer.isView", Some(1.0), Some("isView"))
    43 => ("ArrayBuffer.prototype.resize", Some(1.0), Some("resize"))
    44 => ("ArrayBuffer.prototype.slice", Some(2.0), Some("slice"))
    45 => ("ArrayBuffer.prototype.transfer", Some(0.0), Some("transfer"))
    46 =>
      (
        "ArrayBuffer.prototype.transferToFixedLength",
        Some(0.0),
        Some("transferToFixedLength"),
      )
    47 => ("ArrayIteratorProto.next", Some(0.0), Some("next"))
    48 => ("AsyncDisposableStack", Some(0.0), Some("AsyncDisposableStack"))
    49 => ("AsyncDisposableStack.prototype.adopt", Some(2.0), Some("adopt"))
    50 => ("AsyncDisposableStack.prototype.defer", Some(1.0), Some("defer"))
    51 =>
      (
        "AsyncDisposableStack.prototype.disposeAsync",
        Some(0.0),
        Some("disposeAsync"),
      )
    52 => ("AsyncDisposableStack.prototype.move", Some(0.0), Some("move"))
    53 => ("AsyncDisposableStack.prototype.use", Some(1.0), Some("use"))
    54 => ("AsyncGeneratorFunction", Some(1.0), Some("AsyncGeneratorFunction"))
    55 => ("AsyncGeneratorPrototype.next", Some(1.0), Some("next"))
    56 => ("AsyncGeneratorPrototype.return", Some(1.0), Some("return"))
    57 => ("AsyncGeneratorPrototype.throw", Some(1.0), Some("throw"))
    58 =>
      (
        "AsyncIteratorPrototype[Symbol.asyncDispose]",
        Some(0.0),
        Some("[Symbol.asyncDispose]"),
      )
    59 =>
      (
        "AsyncIteratorPrototype[Symbol.asyncIterator]",
        Some(0.0),
        Some("[Symbol.asyncIterator]"),
      )
    60 => ("Atomics.add", Some(3.0), Some("add"))
    61 => ("Atomics.and", Some(3.0), Some("and"))
    62 => ("Atomics.compareExchange", Some(4.0), Some("compareExchange"))
    63 => ("Atomics.exchange", Some(3.0), Some("exchange"))
    64 => ("Atomics.isLockFree", Some(1.0), Some("isLockFree"))
    65 => ("Atomics.load", Some(2.0), Some("load"))
    66 => ("Atomics.notify", Some(3.0), Some("notify"))
    67 => ("Atomics.or", Some(3.0), Some("or"))
    68 => ("Atomics.pause", Some(0.0), Some("pause"))
    69 => ("Atomics.store", Some(3.0), Some("store"))
    70 => ("Atomics.sub", Some(3.0), Some("sub"))
    71 => ("Atomics.wait", Some(4.0), Some("wait"))
    72 => ("Atomics.waitAsync", Some(4.0), Some("waitAsync"))
    73 => ("Atomics.xor", Some(3.0), Some("xor"))
    74 => ("BigInt", Some(1.0), Some("BigInt"))
    75 => ("BigInt.asIntN", Some(2.0), Some("asIntN"))
    76 => ("BigInt.asUintN", Some(2.0), Some("asUintN"))
    77 => ("BigInt.prototype.toLocaleString", Some(0.0), Some("toLocaleString"))
    78 => ("BigInt.prototype.toString", Some(0.0), Some("toString"))
    79 => ("BigInt.prototype.valueOf", Some(0.0), Some("valueOf"))
    80 => ("BigInt64Array", Some(3.0), Some("BigInt64Array"))
    81 => ("BigUint64Array", Some(3.0), Some("BigUint64Array"))
    82 => ("Boolean.prototype.toString", Some(0.0), Some("toString"))
    83 => ("Boolean.prototype.valueOf", Some(0.0), Some("valueOf"))
    84 => ("DataView", Some(1.0), Some("DataView"))
    85 => ("DataView.prototype.getBigInt64", Some(1.0), Some("getBigInt64"))
    86 => ("DataView.prototype.getBigUint64", Some(1.0), Some("getBigUint64"))
    87 => ("DataView.prototype.getFloat16", Some(1.0), Some("getFloat16"))
    88 => ("DataView.prototype.getFloat32", Some(1.0), Some("getFloat32"))
    89 => ("DataView.prototype.getFloat64", Some(1.0), Some("getFloat64"))
    90 => ("DataView.prototype.getInt16", None, Some("getInt16"))
    91 => ("DataView.prototype.getInt32", Some(1.0), Some("getInt32"))
    92 => ("DataView.prototype.getInt8", Some(1.0), Some("getInt8"))
    93 => ("DataView.prototype.getUint16", Some(1.0), Some("getUint16"))
    94 => ("DataView.prototype.getUint32", Some(1.0), Some("getUint32"))
    95 => ("DataView.prototype.getUint8", Some(1.0), Some("getUint8"))
    96 => ("DataView.prototype.setBigInt64", Some(2.0), Some("setBigInt64"))
    97 => ("DataView.prototype.setFloat16", Some(2.0), Some("setFloat16"))
    98 => ("DataView.prototype.setFloat32", Some(2.0), Some("setFloat32"))
    99 => ("DataView.prototype.setFloat64", Some(2.0), Some("setFloat64"))
    100 => ("DataView.prototype.setInt16", Some(2.0), Some("setInt16"))
    101 => ("DataView.prototype.setInt32", Some(2.0), Some("setInt32"))
    102 => ("DataView.prototype.setInt8", Some(2.0), Some("setInt8"))
    103 => ("DataView.prototype.setUint16", Some(2.0), Some("setUint16"))
    104 => ("DataView.prototype.setUint32", Some(2.0), Some("setUint32"))
    105 => ("DataView.prototype.setUint8", Some(2.0), Some("setUint8"))
    106 => ("Date", Some(7.0), Some("Date"))
    107 => ("Date.UTC", Some(7.0), Some("UTC"))
    108 => ("Date.now", None, Some("now"))
    109 => ("Date.parse", Some(1.0), Some("parse"))
    110 => ("Date.prototype.getDate", Some(0.0), Some("getDate"))
    111 => ("Date.prototype.getDay", Some(0.0), Some("getDay"))
    112 => ("Date.prototype.getFullYear", Some(0.0), Some("getFullYear"))
    113 => ("Date.prototype.getHours", Some(0.0), Some("getHours"))
    114 =>
      ("Date.prototype.getMilliseconds", Some(0.0), Some("getMilliseconds"))
    115 => ("Date.prototype.getMinutes", Some(0.0), Some("getMinutes"))
    116 => ("Date.prototype.getMonth", Some(0.0), Some("getMonth"))
    117 => ("Date.prototype.getSeconds", Some(0.0), Some("getSeconds"))
    118 => ("Date.prototype.getTime", Some(0.0), Some("getTime"))
    119 =>
      ("Date.prototype.getTimezoneOffset", Some(0.0), Some("getTimezoneOffset"))
    120 => ("Date.prototype.getUTCDate", Some(0.0), Some("getUTCDate"))
    121 => ("Date.prototype.getUTCDay", Some(0.0), Some("getUTCDay"))
    122 => ("Date.prototype.getUTCFullYear", Some(0.0), Some("getUTCFullYear"))
    123 => ("Date.prototype.getUTCHours", Some(0.0), Some("getUTCHours"))
    124 =>
      (
        "Date.prototype.getUTCMilliseconds",
        Some(0.0),
        Some("getUTCMilliseconds"),
      )
    125 => ("Date.prototype.getUTCMinutes", Some(0.0), Some("getUTCMinutes"))
    126 => ("Date.prototype.getUTCMonth", Some(0.0), Some("getUTCMonth"))
    127 => ("Date.prototype.getUTCSeconds", Some(0.0), Some("getUTCSeconds"))
    128 => ("Date.prototype.getYear", Some(0.0), Some("getYear"))
    129 => ("Date.prototype.setDate", Some(1.0), Some("setDate"))
    130 => ("Date.prototype.setFullYear", Some(3.0), Some("setFullYear"))
    131 => ("Date.prototype.setHours", Some(4.0), Some("setHours"))
    132 =>
      ("Date.prototype.setMilliseconds", Some(1.0), Some("setMilliseconds"))
    133 => ("Date.prototype.setMinutes", Some(3.0), Some("setMinutes"))
    134 => ("Date.prototype.setMonth", Some(2.0), Some("setMonth"))
    135 => ("Date.prototype.setSeconds", Some(2.0), Some("setSeconds"))
    136 => ("Date.prototype.setTime", Some(1.0), Some("setTime"))
    137 => ("Date.prototype.setUTCDate", Some(1.0), Some("setUTCDate"))
    138 => ("Date.prototype.setUTCFullYear", Some(3.0), Some("setUTCFullYear"))
    139 => ("Date.prototype.setUTCHours", Some(4.0), Some("setUTCHours"))
    140 =>
      (
        "Date.prototype.setUTCMilliseconds",
        Some(1.0),
        Some("setUTCMilliseconds"),
      )
    141 => ("Date.prototype.setUTCMinutes", Some(3.0), Some("setUTCMinutes"))
    142 => ("Date.prototype.setUTCMonth", Some(2.0), Some("setUTCMonth"))
    143 => ("Date.prototype.setUTCSeconds", Some(2.0), Some("setUTCSeconds"))
    144 => ("Date.prototype.setYear", Some(1.0), Some("setYear"))
    145 => ("Date.prototype.toDateString", Some(0.0), Some("toDateString"))
    146 => ("Date.prototype.toISOString", None, Some("toISOString"))
    147 => ("Date.prototype.toJSON", Some(1.0), Some("toJSON"))
    148 =>
      (
        "Date.prototype.toLocaleDateString",
        Some(0.0),
        Some("toLocaleDateString"),
      )
    149 => ("Date.prototype.toLocaleString", Some(0.0), Some("toLocaleString"))
    150 =>
      (
        "Date.prototype.toLocaleTimeString",
        Some(0.0),
        Some("toLocaleTimeString"),
      )
    151 => ("Date.prototype.toString", Some(0.0), Some("toString"))
    152 =>
      ("Date.prototype.toTemporalInstant", Some(0.0), Some("toTemporalInstant"))
    153 => ("Date.prototype.toTimeString", Some(0.0), Some("toTimeString"))
    154 => ("Date.prototype.toUTCString", Some(0.0), Some("toUTCString"))
    155 => ("Date.prototype.valueOf", Some(0.0), Some("valueOf"))
    156 =>
      (
        "Date.prototype[Symbol.toPrimitive]",
        Some(1.0),
        Some("[Symbol.toPrimitive]"),
      )
    157 => ("DisposableStack", Some(0.0), Some("DisposableStack"))
    158 => ("DisposableStack.prototype.adopt", Some(2.0), Some("adopt"))
    159 => ("DisposableStack.prototype.defer", Some(1.0), Some("defer"))
    160 => ("DisposableStack.prototype.dispose", Some(0.0), Some("dispose"))
    161 => ("DisposableStack.prototype.move", Some(0.0), Some("move"))
    162 => ("DisposableStack.prototype.use", Some(1.0), Some("use"))
    163 => ("Error.prototype.toString", Some(0.0), Some("toString"))
    164 => ("EvalError", Some(1.0), Some("EvalError"))
    165 => ("EvalError.prototype", None, Some("EvalError"))
    166 => ("FinalizationRegistry", Some(1.0), Some("FinalizationRegistry"))
    167 =>
      ("FinalizationRegistry.prototype.register", Some(2.0), Some("register"))
    168 =>
      (
        "FinalizationRegistry.prototype.unregister",
        Some(1.0),
        Some("unregister"),
      )
    169 => ("Float32Array", Some(3.0), Some("Float32Array"))
    170 => ("Float64Array", Some(3.0), Some("Float64Array"))
    171 => ("Function.prototype", Some(0.0), None)
    172 => ("Function.prototype.apply", Some(2.0), Some("apply"))
    173 => ("Function.prototype.bind", Some(1.0), Some("bind"))
    174 => ("Function.prototype.call", None, Some("call"))
    175 => ("Function.prototype.toString", None, Some("toString"))
    176 =>
      (
        "Function.prototype[Symbol.hasInstance]",
        Some(1.0),
        Some("[Symbol.hasInstance]"),
      )
    177 => ("GeneratorFunction", Some(1.0), Some("GeneratorFunction"))
    178 => ("GeneratorPrototype.next", Some(1.0), Some("next"))
    179 => ("GeneratorPrototype.return", Some(1.0), Some("return"))
    180 => ("GeneratorPrototype.throw", Some(1.0), Some("throw"))
    181 => ("Int16Array", Some(3.0), Some("Int16Array"))
    182 => ("Int32Array", Some(3.0), Some("Int32Array"))
    183 => ("Int8Array", Some(3.0), Some("Int8Array"))
    184 => ("Intl.Collator", Some(0.0), Some("Collator"))
    185 =>
      (
        "Intl.Collator.prototype.resolvedOptions",
        Some(0.0),
        Some("resolvedOptions"),
      )
    186 =>
      (
        "Intl.Collator.supportedLocalesOf",
        Some(1.0),
        Some("supportedLocalesOf"),
      )
    187 => ("Intl.DateTimeFormat", Some(0.0), Some("DateTimeFormat"))
    188 =>
      (
        "Intl.DateTimeFormat.prototype.formatRange",
        Some(2.0),
        Some("formatRange"),
      )
    189 =>
      (
        "Intl.DateTimeFormat.prototype.formatRangeToParts",
        Some(2.0),
        Some("formatRangeToParts"),
      )
    190 =>
      (
        "Intl.DateTimeFormat.prototype.formatToParts",
        Some(1.0),
        Some("formatToParts"),
      )
    191 =>
      (
        "Intl.DateTimeFormat.prototype.resolvedOptions",
        Some(0.0),
        Some("resolvedOptions"),
      )
    192 =>
      (
        "Intl.DateTimeFormat.supportedLocalesOf",
        Some(1.0),
        Some("supportedLocalesOf"),
      )
    193 => ("Intl.DisplayNames", Some(2.0), Some("DisplayNames"))
    194 =>
      (
        "Intl.DisplayNames.prototype.resolvedOptions",
        Some(0.0),
        Some("resolvedOptions"),
      )
    195 => ("Intl.DurationFormat", Some(0.0), Some("DurationFormat"))
    196 => ("Intl.DurationFormat.prototype.format", Some(1.0), Some("format"))
    197 =>
      (
        "Intl.DurationFormat.prototype.formatToParts",
        Some(1.0),
        Some("formatToParts"),
      )
    198 =>
      (
        "Intl.DurationFormat.prototype.resolvedOptions",
        Some(0.0),
        Some("resolvedOptions"),
      )
    199 =>
      (
        "Intl.DurationFormat.supportedLocalesOf",
        Some(1.0),
        Some("supportedLocalesOf"),
      )
    200 => ("Intl.ListFormat", Some(0.0), Some("ListFormat"))
    201 => ("Intl.ListFormat.prototype.format", Some(1.0), Some("format"))
    202 =>
      (
        "Intl.ListFormat.prototype.formatToParts",
        Some(1.0),
        Some("formatToParts"),
      )
    203 =>
      (
        "Intl.ListFormat.prototype.resolvedOptions",
        Some(0.0),
        Some("resolvedOptions"),
      )
    204 =>
      (
        "Intl.ListFormat.supportedLocalesOf",
        Some(1.0),
        Some("supportedLocalesOf"),
      )
    205 => ("Intl.Locale", Some(1.0), Some("Locale"))
    206 => ("Intl.Locale.prototype.getCalendars", None, Some("getCalendars"))
    207 => ("Intl.Locale.prototype.getCollations", None, Some("getCollations"))
    208 => ("Intl.Locale.prototype.getHourCycles", None, Some("getHourCycles"))
    209 =>
      (
        "Intl.Locale.prototype.getNumberingSystems",
        None,
        Some("getNumberingSystems"),
      )
    210 => ("Intl.Locale.prototype.getTextInfo", None, Some("getTextInfo"))
    211 => ("Intl.Locale.prototype.getTimeZones", None, Some("getTimeZones"))
    212 => ("Intl.Locale.prototype.getWeekInfo", None, Some("getWeekInfo"))
    213 => ("Intl.Locale.prototype.maximize", Some(0.0), Some("maximize"))
    214 => ("Intl.Locale.prototype.minimize", Some(0.0), Some("minimize"))
    215 => ("Intl.NumberFormat", Some(0.0), Some("NumberFormat"))
    216 =>
      (
        "Intl.NumberFormat.prototype.formatRange",
        Some(2.0),
        Some("formatRange"),
      )
    217 =>
      (
        "Intl.NumberFormat.prototype.formatRangeToParts",
        Some(2.0),
        Some("formatRangeToParts"),
      )
    218 =>
      (
        "Intl.NumberFormat.prototype.formatToParts",
        Some(1.0),
        Some("formatToParts"),
      )
    219 =>
      (
        "Intl.NumberFormat.prototype.resolvedOptions",
        Some(0.0),
        Some("resolvedOptions"),
      )
    220 =>
      (
        "Intl.NumberFormat.supportedLocalesOf",
        Some(1.0),
        Some("supportedLocalesOf"),
      )
    221 => ("Intl.PluralRules", Some(0.0), Some("PluralRules"))
    222 =>
      (
        "Intl.PluralRules.prototype.resolvedOptions",
        Some(0.0),
        Some("resolvedOptions"),
      )
    223 => ("Intl.PluralRules.prototype.select", Some(1.0), Some("select"))
    224 =>
      ("Intl.PluralRules.prototype.selectRange", Some(2.0), Some("selectRange"))
    225 =>
      (
        "Intl.PluralRules.supportedLocalesOf",
        Some(1.0),
        Some("supportedLocalesOf"),
      )
    226 => ("Intl.RelativeTimeFormat", Some(0.0), Some("RelativeTimeFormat"))
    227 =>
      ("Intl.RelativeTimeFormat.prototype.format", Some(2.0), Some("format"))
    228 =>
      (
        "Intl.RelativeTimeFormat.prototype.formatToParts",
        Some(2.0),
        Some("formatToParts"),
      )
    229 =>
      (
        "Intl.RelativeTimeFormat.prototype.resolvedOptions",
        Some(0.0),
        Some("resolvedOptions"),
      )
    230 =>
      (
        "Intl.RelativeTimeFormat.supportedLocalesOf",
        Some(1.0),
        Some("supportedLocalesOf"),
      )
    231 => ("Intl.Segmenter", Some(0.0), Some("Segmenter"))
    232 =>
      (
        "Intl.Segmenter.prototype.resolvedOptions",
        Some(0.0),
        Some("resolvedOptions"),
      )
    233 => ("Intl.Segmenter.prototype.segment", Some(1.0), Some("segment"))
    234 =>
      (
        "Intl.Segmenter.supportedLocalesOf",
        Some(1.0),
        Some("supportedLocalesOf"),
      )
    235 => ("Intl.getCanonicalLocales", Some(1.0), Some("getCanonicalLocales"))
    236 => ("Intl.supportedValuesOf", Some(1.0), Some("supportedValuesOf"))
    237 => ("Iterator", Some(0.0), Some("Iterator"))
    238 => ("Iterator.concat", Some(0.0), Some("concat"))
    239 => ("Iterator.from", Some(1.0), Some("from"))
    240 => ("Iterator.prototype.chunks", Some(1.0), Some("chunks"))
    241 => ("Iterator.prototype.drop", Some(1.0), Some("drop"))
    242 => ("Iterator.prototype.every", Some(1.0), Some("every"))
    243 => ("Iterator.prototype.filter", Some(1.0), Some("filter"))
    244 => ("Iterator.prototype.find", Some(1.0), Some("find"))
    245 => ("Iterator.prototype.flatMap", Some(1.0), Some("flatMap"))
    246 => ("Iterator.prototype.forEach", Some(1.0), Some("forEach"))
    247 => ("Iterator.prototype.includes", Some(1.0), Some("includes"))
    248 => ("Iterator.prototype.join", Some(1.0), Some("join"))
    249 => ("Iterator.prototype.map", Some(1.0), Some("map"))
    250 => ("Iterator.prototype.reduce", Some(1.0), Some("reduce"))
    251 => ("Iterator.prototype.some", Some(1.0), Some("some"))
    252 => ("Iterator.prototype.take", Some(1.0), Some("take"))
    253 => ("Iterator.prototype.toArray", Some(0.0), Some("toArray"))
    254 => ("Iterator.prototype.windows", Some(1.0), Some("windows"))
    255 => ("Iterator.zip", Some(1.0), Some("zip"))
    256 => ("Iterator.zipKeyed", Some(1.0), Some("zipKeyed"))
    257 =>
      ("IteratorPrototype[Symbol.dispose]", Some(0.0), Some("[Symbol.dispose]"))
    258 =>
      (
        "IteratorPrototype[Symbol.iterator]",
        Some(0.0),
        Some("[Symbol.iterator]"),
      )
    259 => ("JSON.isRawJSON", Some(1.0), Some("isRawJSON"))
    260 => ("JSON.parse", Some(2.0), Some("parse"))
    261 => ("JSON.rawJSON", Some(1.0), Some("rawJSON"))
    262 => ("JSON.stringify", Some(3.0), Some("stringify"))
    263 => ("Map", Some(0.0), Some("Map"))
    264 => ("Map.groupBy", Some(2.0), Some("groupBy"))
    265 => ("Map.prototype.clear", Some(0.0), Some("clear"))
    266 => ("Map.prototype.delete", Some(1.0), Some("delete"))
    267 => ("Map.prototype.entries", Some(0.0), Some("entries"))
    268 => ("Map.prototype.forEach", Some(1.0), Some("forEach"))
    269 => ("Map.prototype.get", Some(1.0), Some("get"))
    270 => ("Map.prototype.getOrInsert", Some(2.0), Some("getOrInsert"))
    271 => ("Map.prototype.has", Some(1.0), Some("has"))
    272 => ("Map.prototype.keys", Some(0.0), Some("keys"))
    273 => ("Map.prototype.set", Some(2.0), Some("set"))
    274 => ("Map.prototype.values", Some(0.0), Some("values"))
    275 => ("MapIteratorProto.next", Some(0.0), Some("next"))
    276 => ("Math.abs", Some(1.0), Some("abs"))
    277 => ("Math.acos", Some(1.0), Some("acos"))
    278 => ("Math.acosh", Some(1.0), Some("acosh"))
    279 => ("Math.asin", Some(1.0), Some("asin"))
    280 => ("Math.asinh", Some(1.0), Some("asinh"))
    281 => ("Math.atan", Some(1.0), Some("atan"))
    282 => ("Math.atan2", Some(2.0), Some("atan2"))
    283 => ("Math.atanh", Some(1.0), Some("atanh"))
    284 => ("Math.cbrt", Some(1.0), Some("cbrt"))
    285 => ("Math.ceil", Some(1.0), Some("ceil"))
    286 => ("Math.clz32", Some(1.0), Some("clz32"))
    287 => ("Math.cos", Some(1.0), Some("cos"))
    288 => ("Math.cosh", Some(1.0), Some("cosh"))
    289 => ("Math.exp", Some(1.0), Some("exp"))
    290 => ("Math.expm1", Some(1.0), Some("expm1"))
    291 => ("Math.f16round", Some(1.0), Some("f16round"))
    292 => ("Math.floor", Some(1.0), Some("floor"))
    293 => ("Math.fround", Some(1.0), Some("fround"))
    294 => ("Math.hypot", Some(2.0), Some("hypot"))
    295 => ("Math.imul", Some(2.0), Some("imul"))
    296 => ("Math.log", Some(1.0), Some("log"))
    297 => ("Math.log10", Some(1.0), Some("log10"))
    298 => ("Math.log1p", Some(1.0), Some("log1p"))
    299 => ("Math.log2", Some(1.0), Some("log2"))
    300 => ("Math.max", Some(2.0), Some("max"))
    301 => ("Math.min", Some(2.0), Some("min"))
    302 => ("Math.pow", Some(2.0), Some("pow"))
    303 => ("Math.random", Some(0.0), Some("random"))
    304 => ("Math.round", Some(1.0), Some("round"))
    305 => ("Math.sign", Some(1.0), Some("sign"))
    306 => ("Math.sin", Some(1.0), Some("sin"))
    307 => ("Math.sinh", Some(1.0), Some("sinh"))
    308 => ("Math.sqrt", Some(1.0), Some("sqrt"))
    309 => ("Math.sumPrecise", Some(1.0), Some("sumPrecise"))
    310 => ("Math.tan", Some(1.0), Some("tan"))
    311 => ("Math.tanh", Some(1.0), Some("tanh"))
    312 => ("Math.trunc", Some(1.0), Some("trunc"))
    313 => ("Number.isFinite", Some(1.0), Some("isFinite"))
    314 => ("Number.isInteger", Some(1.0), Some("isInteger"))
    315 => ("Number.isNaN", Some(1.0), Some("isNaN"))
    316 => ("Number.isSafeInteger", Some(1.0), Some("isSafeInteger"))
    317 => ("Number.prototype.toExponential", Some(1.0), Some("toExponential"))
    318 => ("Number.prototype.toFixed", Some(1.0), Some("toFixed"))
    319 =>
      ("Number.prototype.toLocaleString", Some(0.0), Some("toLocaleString"))
    320 => ("Number.prototype.toPrecision", Some(1.0), Some("toPrecision"))
    321 => ("Number.prototype.toString", Some(1.0), Some("toString"))
    322 => ("Number.prototype.valueOf", Some(0.0), Some("valueOf"))
    323 => ("Object.assign", None, Some("assign"))
    324 => ("Object.create", None, Some("create"))
    325 => ("Object.defineProperties", None, Some("defineProperties"))
    326 => ("Object.defineProperty", None, Some("defineProperty"))
    327 => ("Object.freeze", None, Some("freeze"))
    328 => ("Object.fromEntries", Some(1.0), Some("fromEntries"))
    329 =>
      (
        "Object.getOwnPropertyDescriptor",
        Some(2.0),
        Some("getOwnPropertyDescriptor"),
      )
    330 => ("Object.getOwnPropertyNames", None, Some("getOwnPropertyNames"))
    331 =>
      ("Object.getOwnPropertySymbols", Some(1.0), Some("getOwnPropertySymbols"))
    332 => ("Object.getPrototypeOf", None, Some("getPrototypeOf"))
    333 => ("Object.groupBy", Some(2.0), Some("groupBy"))
    334 => ("Object.hasOwn", Some(2.0), Some("hasOwn"))
    335 => ("Object.is", Some(2.0), Some("is"))
    336 => ("Object.isExtensible", None, Some("isExtensible"))
    337 => ("Object.isFrozen", None, Some("isFrozen"))
    338 => ("Object.isSealed", None, Some("isSealed"))
    339 => ("Object.keys", None, Some("keys"))
    340 => ("Object.preventExtensions", None, Some("preventExtensions"))
    341 =>
      ("Object.prototype.__defineGetter__", Some(2.0), Some("__defineGetter__"))
    342 =>
      ("Object.prototype.__defineSetter__", Some(2.0), Some("__defineSetter__"))
    343 =>
      ("Object.prototype.__lookupGetter__", Some(1.0), Some("__lookupGetter__"))
    344 =>
      ("Object.prototype.__lookupSetter__", Some(1.0), Some("__lookupSetter__"))
    345 =>
      ("Object.prototype.hasOwnProperty", Some(1.0), Some("hasOwnProperty"))
    346 => ("Object.prototype.isPrototypeOf", Some(1.0), Some("isPrototypeOf"))
    347 =>
      (
        "Object.prototype.propertyIsEnumerable",
        None,
        Some("propertyIsEnumerable"),
      )
    348 => ("Object.prototype.toLocaleString", None, Some("toLocaleString"))
    349 => ("Object.prototype.toString", Some(0.0), Some("toString"))
    350 => ("Object.prototype.valueOf", None, Some("valueOf"))
    351 => ("Object.seal", Some(1.0), Some("seal"))
    352 => ("Object.setPrototypeOf", Some(2.0), Some("setPrototypeOf"))
    353 => ("Promise", Some(1.0), Some("Promise"))
    354 => ("Promise.all", Some(1.0), Some("all"))
    355 => ("Promise.allKeyed", Some(1.0), Some("allKeyed"))
    356 => ("Promise.allSettled", Some(1.0), Some("allSettled"))
    357 => ("Promise.allSettledKeyed", Some(1.0), Some("allSettledKeyed"))
    358 => ("Promise.any", Some(1.0), Some("any"))
    359 => ("Promise.prototype.catch", Some(1.0), Some("catch"))
    360 => ("Promise.prototype.finally", Some(1.0), Some("finally"))
    361 => ("Promise.prototype.then", Some(2.0), Some("then"))
    362 => ("Promise.race", Some(1.0), Some("race"))
    363 => ("Promise.reject", Some(1.0), Some("reject"))
    364 => ("Promise.resolve", Some(1.0), Some("resolve"))
    365 => ("Promise.try", Some(1.0), Some("try"))
    366 => ("Proxy", Some(2.0), Some("Proxy"))
    367 => ("Proxy.revocable", Some(2.0), Some("revocable"))
    368 => ("RangeError", Some(1.0), Some("RangeError"))
    369 => ("RangeError.prototype", None, Some("RangeError"))
    370 => ("ReferenceError", Some(1.0), Some("ReferenceError"))
    371 => ("ReferenceError.prototype", None, Some("ReferenceError"))
    372 => ("Reflect.apply", Some(3.0), Some("apply"))
    373 => ("Reflect.construct", Some(2.0), Some("construct"))
    374 => ("Reflect.defineProperty", Some(3.0), Some("defineProperty"))
    375 => ("Reflect.deleteProperty", Some(2.0), Some("deleteProperty"))
    376 => ("Reflect.get", Some(2.0), Some("get"))
    377 =>
      (
        "Reflect.getOwnPropertyDescriptor",
        Some(2.0),
        Some("getOwnPropertyDescriptor"),
      )
    378 => ("Reflect.getPrototypeOf", Some(1.0), Some("getPrototypeOf"))
    379 => ("Reflect.has", Some(2.0), Some("has"))
    380 => ("Reflect.isExtensible", Some(1.0), Some("isExtensible"))
    381 => ("Reflect.ownKeys", Some(1.0), Some("ownKeys"))
    382 => ("Reflect.preventExtensions", Some(1.0), Some("preventExtensions"))
    383 => ("Reflect.set", Some(3.0), Some("set"))
    384 => ("Reflect.setPrototypeOf", Some(2.0), Some("setPrototypeOf"))
    385 => ("RegExp.escape", Some(1.0), Some("escape"))
    386 => ("RegExp.prototype.compile", Some(2.0), Some("compile"))
    387 => ("RegExp.prototype.exec", None, Some("exec"))
    388 => ("RegExp.prototype.test", None, Some("test"))
    389 => ("RegExp.prototype.toString", None, Some("toString"))
    390 =>
      (
        "RegExp.prototype[Symbol.matchAll]",
        Some(1.0),
        Some("[Symbol.matchAll]"),
      )
    391 => ("RegExp.prototype[Symbol.match]", Some(1.0), Some("[Symbol.match]"))
    392 =>
      ("RegExp.prototype[Symbol.replace]", Some(2.0), Some("[Symbol.replace]"))
    393 =>
      ("RegExp.prototype[Symbol.search]", Some(1.0), Some("[Symbol.search]"))
    394 => ("RegExp.prototype[Symbol.split]", Some(2.0), Some("[Symbol.split]"))
    395 => ("RegExpStringIteratorProto.next", Some(0.0), Some("next"))
    396 => ("Set", Some(0.0), Some("Set"))
    397 => ("Set.prototype.add", Some(1.0), Some("add"))
    398 => ("Set.prototype.clear", Some(0.0), Some("clear"))
    399 => ("Set.prototype.delete", Some(1.0), Some("delete"))
    400 => ("Set.prototype.difference", Some(1.0), Some("difference"))
    401 => ("Set.prototype.entries", Some(0.0), Some("entries"))
    402 => ("Set.prototype.forEach", Some(1.0), Some("forEach"))
    403 => ("Set.prototype.has", Some(1.0), Some("has"))
    404 => ("Set.prototype.intersection", Some(1.0), Some("intersection"))
    405 => ("Set.prototype.isDisjointFrom", Some(1.0), Some("isDisjointFrom"))
    406 => ("Set.prototype.isSubsetOf", Some(1.0), Some("isSubsetOf"))
    407 => ("Set.prototype.isSupersetOf", Some(1.0), Some("isSupersetOf"))
    408 =>
      (
        "Set.prototype.symmetricDifference",
        Some(1.0),
        Some("symmetricDifference"),
      )
    409 => ("Set.prototype.union", Some(1.0), Some("union"))
    410 => ("Set.prototype.values", Some(0.0), Some("values"))
    411 => ("SetIteratorProto.next", Some(0.0), Some("next"))
    412 => ("ShadowRealm", Some(0.0), Some("ShadowRealm"))
    413 => ("ShadowRealm.prototype.evaluate", Some(1.0), Some("evaluate"))
    414 => ("ShadowRealm.prototype.importValue", Some(2.0), Some("importValue"))
    415 => ("SharedArrayBuffer", Some(1.0), None)
    416 => ("SharedArrayBuffer.prototype.grow", Some(1.0), Some("grow"))
    417 => ("SharedArrayBuffer.prototype.slice", Some(2.0), Some("slice"))
    418 => ("String.fromCharCode", Some(1.0), Some("fromCharCode"))
    419 => ("String.fromCodePoint", Some(1.0), Some("fromCodePoint"))
    420 => ("String.prototype.anchor", Some(1.0), Some("anchor"))
    421 => ("String.prototype.at", Some(1.0), None)
    422 => ("String.prototype.big", Some(0.0), Some("big"))
    423 => ("String.prototype.blink", Some(0.0), Some("blink"))
    424 => ("String.prototype.bold", Some(0.0), Some("bold"))
    425 => ("String.prototype.charAt", Some(1.0), Some("charAt"))
    426 => ("String.prototype.charCodeAt", Some(1.0), Some("charCodeAt"))
    427 => ("String.prototype.codePointAt", Some(1.0), Some("codePointAt"))
    428 => ("String.prototype.concat", Some(1.0), Some("concat"))
    429 => ("String.prototype.endsWith", Some(1.0), Some("endsWith"))
    430 => ("String.prototype.fixed", Some(0.0), Some("fixed"))
    431 => ("String.prototype.fontcolor", Some(1.0), Some("fontcolor"))
    432 => ("String.prototype.fontsize", Some(1.0), Some("fontsize"))
    433 => ("String.prototype.includes", Some(1.0), Some("includes"))
    434 => ("String.prototype.indexOf", Some(1.0), Some("indexOf"))
    435 => ("String.prototype.isWellFormed", Some(0.0), Some("isWellFormed"))
    436 => ("String.prototype.italics", Some(0.0), Some("italics"))
    437 => ("String.prototype.lastIndexOf", Some(1.0), Some("lastIndexOf"))
    438 => ("String.prototype.link", Some(1.0), Some("link"))
    439 => ("String.prototype.localeCompare", Some(1.0), Some("localeCompare"))
    440 => ("String.prototype.match", Some(1.0), Some("match"))
    441 => ("String.prototype.matchAll", Some(1.0), Some("matchAll"))
    442 => ("String.prototype.normalize", Some(0.0), Some("normalize"))
    443 => ("String.prototype.repeat", Some(1.0), Some("repeat"))
    444 => ("String.prototype.replace", Some(2.0), Some("replace"))
    445 => ("String.prototype.replaceAll", Some(2.0), Some("replaceAll"))
    446 => ("String.prototype.search", Some(1.0), Some("search"))
    447 => ("String.prototype.slice", Some(2.0), Some("slice"))
    448 => ("String.prototype.small", Some(0.0), Some("small"))
    449 => ("String.prototype.split", None, Some("split"))
    450 => ("String.prototype.startsWith", Some(1.0), Some("startsWith"))
    451 => ("String.prototype.strike", Some(0.0), Some("strike"))
    452 => ("String.prototype.sub", Some(0.0), Some("sub"))
    453 => ("String.prototype.substr", Some(2.0), Some("substr"))
    454 => ("String.prototype.substring", Some(2.0), Some("substring"))
    455 => ("String.prototype.sup", Some(0.0), Some("sup"))
    456 =>
      (
        "String.prototype.toLocaleLowerCase",
        Some(0.0),
        Some("toLocaleLowerCase"),
      )
    457 =>
      (
        "String.prototype.toLocaleUpperCase",
        Some(0.0),
        Some("toLocaleUpperCase"),
      )
    458 => ("String.prototype.toLowerCase", Some(0.0), Some("toLowerCase"))
    459 => ("String.prototype.toString", Some(0.0), Some("toString"))
    460 => ("String.prototype.toUpperCase", Some(0.0), Some("toUpperCase"))
    461 => ("String.prototype.toWellFormed", Some(0.0), Some("toWellFormed"))
    462 => ("String.prototype.trim", None, Some("trim"))
    463 => ("String.prototype.trimEnd", Some(0.0), Some("trimEnd"))
    464 => ("String.prototype.trimLeft", Some(0.0), Some("trimStart"))
    465 => ("String.prototype.trimRight", Some(0.0), Some("trimEnd"))
    466 => ("String.prototype.trimStart", Some(0.0), Some("trimStart"))
    467 => ("String.prototype.valueOf", Some(0.0), Some("valueOf"))
    468 =>
      (
        "String.prototype[Symbol.iterator]",
        Some(0.0),
        Some("[Symbol.iterator]"),
      )
    469 => ("String.raw", Some(1.0), Some("raw"))
    470 => ("StringIteratorProto.next", Some(0.0), Some("next"))
    471 => ("SuppressedError", Some(3.0), Some("SuppressedError"))
    472 => ("SuppressedError.prototype", None, Some("SuppressedError"))
    473 => ("Symbol", Some(0.0), Some("Symbol"))
    474 => ("Symbol.for", Some(1.0), Some("for"))
    475 => ("Symbol.keyFor", Some(1.0), Some("keyFor"))
    476 => ("Symbol.prototype.toString", Some(0.0), Some("toString"))
    477 => ("Symbol.prototype.valueOf", Some(0.0), Some("valueOf"))
    478 =>
      (
        "Symbol.prototype[Symbol.toPrimitive]",
        Some(1.0),
        Some("[Symbol.toPrimitive]"),
      )
    479 => ("SyntaxError", Some(1.0), Some("SyntaxError"))
    480 => ("SyntaxError.prototype", None, Some("SyntaxError"))
    481 => ("Temporal.Duration", Some(0.0), Some("Duration"))
    482 => ("Temporal.Duration.compare", Some(2.0), Some("compare"))
    483 => ("Temporal.Duration.from", Some(1.0), Some("from"))
    484 => ("Temporal.Duration.prototype.abs", Some(0.0), Some("abs"))
    485 => ("Temporal.Duration.prototype.add", Some(1.0), Some("add"))
    486 => ("Temporal.Duration.prototype.negated", Some(0.0), Some("negated"))
    487 => ("Temporal.Duration.prototype.round", Some(1.0), Some("round"))
    488 => ("Temporal.Duration.prototype.subtract", Some(1.0), Some("subtract"))
    489 => ("Temporal.Duration.prototype.toJSON", Some(0.0), Some("toJSON"))
    490 =>
      (
        "Temporal.Duration.prototype.toLocaleString",
        Some(0.0),
        Some("toLocaleString"),
      )
    491 => ("Temporal.Duration.prototype.toString", Some(0.0), Some("toString"))
    492 => ("Temporal.Duration.prototype.total", Some(1.0), Some("total"))
    493 => ("Temporal.Duration.prototype.valueOf", Some(0.0), Some("valueOf"))
    494 => ("Temporal.Duration.prototype.with", Some(1.0), Some("with"))
    495 => ("Temporal.Instant", Some(1.0), Some("Instant"))
    496 => ("Temporal.Instant.compare", Some(2.0), Some("compare"))
    497 => ("Temporal.Instant.from", Some(1.0), Some("from"))
    498 =>
      (
        "Temporal.Instant.fromEpochMilliseconds",
        Some(1.0),
        Some("fromEpochMilliseconds"),
      )
    499 =>
      (
        "Temporal.Instant.fromEpochNanoseconds",
        Some(1.0),
        Some("fromEpochNanoseconds"),
      )
    500 => ("Temporal.Instant.prototype.add", Some(1.0), Some("add"))
    501 => ("Temporal.Instant.prototype.equals", Some(1.0), Some("equals"))
    502 => ("Temporal.Instant.prototype.round", Some(1.0), Some("round"))
    503 => ("Temporal.Instant.prototype.since", Some(1.0), Some("since"))
    504 => ("Temporal.Instant.prototype.subtract", Some(1.0), Some("subtract"))
    505 => ("Temporal.Instant.prototype.toJSON", Some(0.0), Some("toJSON"))
    506 =>
      (
        "Temporal.Instant.prototype.toLocaleString",
        Some(0.0),
        Some("toLocaleString"),
      )
    507 => ("Temporal.Instant.prototype.toString", Some(0.0), Some("toString"))
    508 =>
      (
        "Temporal.Instant.prototype.toZonedDateTimeISO",
        Some(1.0),
        Some("toZonedDateTimeISO"),
      )
    509 => ("Temporal.Instant.prototype.until", Some(1.0), Some("until"))
    510 => ("Temporal.Instant.prototype.valueOf", Some(0.0), Some("valueOf"))
    511 => ("Temporal.Now.instant", Some(0.0), None)
    512 => ("Temporal.Now.plainDateISO", Some(0.0), None)
    513 => ("Temporal.Now.plainDateTimeISO", Some(0.0), None)
    514 => ("Temporal.Now.plainTimeISO", Some(0.0), None)
    515 => ("Temporal.Now.timeZoneId", Some(0.0), None)
    516 => ("Temporal.Now.zonedDateTimeISO", Some(0.0), None)
    517 => ("Temporal.PlainDate", Some(3.0), Some("PlainDate"))
    518 => ("Temporal.PlainDate.compare", Some(2.0), Some("compare"))
    519 => ("Temporal.PlainDate.from", Some(1.0), Some("from"))
    520 => ("Temporal.PlainDate.prototype.add", Some(1.0), Some("add"))
    521 => ("Temporal.PlainDate.prototype.equals", Some(1.0), Some("equals"))
    522 => ("Temporal.PlainDate.prototype.since", Some(1.0), Some("since"))
    523 =>
      ("Temporal.PlainDate.prototype.subtract", Some(1.0), Some("subtract"))
    524 => ("Temporal.PlainDate.prototype.toJSON", Some(0.0), Some("toJSON"))
    525 =>
      (
        "Temporal.PlainDate.prototype.toLocaleString",
        Some(0.0),
        Some("toLocaleString"),
      )
    526 =>
      (
        "Temporal.PlainDate.prototype.toPlainDateTime",
        Some(0.0),
        Some("toPlainDateTime"),
      )
    527 =>
      (
        "Temporal.PlainDate.prototype.toPlainMonthDay",
        Some(0.0),
        Some("toPlainMonthDay"),
      )
    528 =>
      (
        "Temporal.PlainDate.prototype.toPlainYearMonth",
        Some(0.0),
        Some("toPlainYearMonth"),
      )
    529 =>
      ("Temporal.PlainDate.prototype.toString", Some(0.0), Some("toString"))
    530 =>
      (
        "Temporal.PlainDate.prototype.toZonedDateTime",
        Some(1.0),
        Some("toZonedDateTime"),
      )
    531 => ("Temporal.PlainDate.prototype.until", Some(1.0), Some("until"))
    532 => ("Temporal.PlainDate.prototype.valueOf", Some(0.0), Some("valueOf"))
    533 => ("Temporal.PlainDate.prototype.with", Some(1.0), Some("with"))
    534 =>
      (
        "Temporal.PlainDate.prototype.withCalendar",
        Some(1.0),
        Some("withCalendar"),
      )
    535 => ("Temporal.PlainDateTime", Some(3.0), Some("PlainDateTime"))
    536 => ("Temporal.PlainDateTime.compare", Some(2.0), Some("compare"))
    537 => ("Temporal.PlainDateTime.from", Some(1.0), Some("from"))
    538 => ("Temporal.PlainDateTime.prototype.add", Some(1.0), Some("add"))
    539 =>
      ("Temporal.PlainDateTime.prototype.equals", Some(1.0), Some("equals"))
    540 => ("Temporal.PlainDateTime.prototype.round", Some(1.0), Some("round"))
    541 => ("Temporal.PlainDateTime.prototype.since", Some(1.0), Some("since"))
    542 =>
      ("Temporal.PlainDateTime.prototype.subtract", Some(1.0), Some("subtract"))
    543 =>
      ("Temporal.PlainDateTime.prototype.toJSON", Some(0.0), Some("toJSON"))
    544 =>
      (
        "Temporal.PlainDateTime.prototype.toLocaleString",
        Some(0.0),
        Some("toLocaleString"),
      )
    545 =>
      (
        "Temporal.PlainDateTime.prototype.toPlainDate",
        Some(0.0),
        Some("toPlainDate"),
      )
    546 =>
      (
        "Temporal.PlainDateTime.prototype.toPlainTime",
        Some(0.0),
        Some("toPlainTime"),
      )
    547 =>
      ("Temporal.PlainDateTime.prototype.toString", Some(0.0), Some("toString"))
    548 =>
      (
        "Temporal.PlainDateTime.prototype.toZonedDateTime",
        Some(1.0),
        Some("toZonedDateTime"),
      )
    549 => ("Temporal.PlainDateTime.prototype.until", Some(1.0), Some("until"))
    550 =>
      ("Temporal.PlainDateTime.prototype.valueOf", Some(0.0), Some("valueOf"))
    551 => ("Temporal.PlainDateTime.prototype.with", Some(1.0), Some("with"))
    552 =>
      (
        "Temporal.PlainDateTime.prototype.withCalendar",
        Some(1.0),
        Some("withCalendar"),
      )
    553 =>
      (
        "Temporal.PlainDateTime.prototype.withPlainTime",
        Some(0.0),
        Some("withPlainTime"),
      )
    554 => ("Temporal.PlainMonthDay", Some(2.0), Some("PlainMonthDay"))
    555 => ("Temporal.PlainMonthDay.from", Some(1.0), Some("from"))
    556 =>
      ("Temporal.PlainMonthDay.prototype.equals", Some(1.0), Some("equals"))
    557 =>
      ("Temporal.PlainMonthDay.prototype.toJSON", Some(0.0), Some("toJSON"))
    558 =>
      (
        "Temporal.PlainMonthDay.prototype.toLocaleString",
        Some(0.0),
        Some("toLocaleString"),
      )
    559 =>
      (
        "Temporal.PlainMonthDay.prototype.toPlainDate",
        Some(1.0),
        Some("toPlainDate"),
      )
    560 =>
      ("Temporal.PlainMonthDay.prototype.toString", Some(0.0), Some("toString"))
    561 =>
      ("Temporal.PlainMonthDay.prototype.valueOf", Some(0.0), Some("valueOf"))
    562 => ("Temporal.PlainMonthDay.prototype.with", Some(1.0), Some("with"))
    563 => ("Temporal.PlainTime", Some(0.0), Some("PlainTime"))
    564 => ("Temporal.PlainTime.compare", Some(2.0), Some("compare"))
    565 => ("Temporal.PlainTime.from", Some(1.0), Some("from"))
    566 => ("Temporal.PlainTime.prototype.add", Some(1.0), Some("add"))
    567 => ("Temporal.PlainTime.prototype.equals", Some(1.0), Some("equals"))
    568 => ("Temporal.PlainTime.prototype.round", Some(1.0), Some("round"))
    569 => ("Temporal.PlainTime.prototype.since", Some(1.0), Some("since"))
    570 =>
      ("Temporal.PlainTime.prototype.subtract", Some(1.0), Some("subtract"))
    571 => ("Temporal.PlainTime.prototype.toJSON", Some(0.0), Some("toJSON"))
    572 =>
      (
        "Temporal.PlainTime.prototype.toLocaleString",
        Some(0.0),
        Some("toLocaleString"),
      )
    573 =>
      ("Temporal.PlainTime.prototype.toString", Some(0.0), Some("toString"))
    574 => ("Temporal.PlainTime.prototype.until", Some(1.0), Some("until"))
    575 => ("Temporal.PlainTime.prototype.valueOf", Some(0.0), Some("valueOf"))
    576 => ("Temporal.PlainTime.prototype.with", Some(1.0), Some("with"))
    577 => ("Temporal.PlainYearMonth", Some(2.0), Some("PlainYearMonth"))
    578 => ("Temporal.PlainYearMonth.compare", Some(2.0), Some("compare"))
    579 => ("Temporal.PlainYearMonth.from", Some(1.0), Some("from"))
    580 => ("Temporal.PlainYearMonth.prototype.add", Some(1.0), Some("add"))
    581 =>
      ("Temporal.PlainYearMonth.prototype.equals", Some(1.0), Some("equals"))
    582 => ("Temporal.PlainYearMonth.prototype.since", Some(1.0), Some("since"))
    583 =>
      (
        "Temporal.PlainYearMonth.prototype.subtract",
        Some(1.0),
        Some("subtract"),
      )
    584 =>
      ("Temporal.PlainYearMonth.prototype.toJSON", Some(0.0), Some("toJSON"))
    585 =>
      (
        "Temporal.PlainYearMonth.prototype.toLocaleString",
        Some(0.0),
        Some("toLocaleString"),
      )
    586 =>
      (
        "Temporal.PlainYearMonth.prototype.toPlainDate",
        Some(1.0),
        Some("toPlainDate"),
      )
    587 =>
      (
        "Temporal.PlainYearMonth.prototype.toString",
        Some(0.0),
        Some("toString"),
      )
    588 => ("Temporal.PlainYearMonth.prototype.until", Some(1.0), Some("until"))
    589 =>
      ("Temporal.PlainYearMonth.prototype.valueOf", Some(0.0), Some("valueOf"))
    590 => ("Temporal.PlainYearMonth.prototype.with", Some(1.0), Some("with"))
    591 => ("Temporal.ZonedDateTime", Some(2.0), Some("ZonedDateTime"))
    592 => ("Temporal.ZonedDateTime.compare", Some(2.0), Some("compare"))
    593 => ("Temporal.ZonedDateTime.from", Some(1.0), Some("from"))
    594 => ("Temporal.ZonedDateTime.prototype.add", Some(1.0), Some("add"))
    595 =>
      ("Temporal.ZonedDateTime.prototype.equals", Some(1.0), Some("equals"))
    596 =>
      (
        "Temporal.ZonedDateTime.prototype.getTimeZoneTransition",
        Some(1.0),
        Some("getTimeZoneTransition"),
      )
    597 => ("Temporal.ZonedDateTime.prototype.round", Some(1.0), Some("round"))
    598 => ("Temporal.ZonedDateTime.prototype.since", Some(1.0), Some("since"))
    599 =>
      (
        "Temporal.ZonedDateTime.prototype.startOfDay",
        Some(0.0),
        Some("startOfDay"),
      )
    600 =>
      ("Temporal.ZonedDateTime.prototype.subtract", Some(1.0), Some("subtract"))
    601 =>
      (
        "Temporal.ZonedDateTime.prototype.toInstant",
        Some(0.0),
        Some("toInstant"),
      )
    602 =>
      ("Temporal.ZonedDateTime.prototype.toJSON", Some(0.0), Some("toJSON"))
    603 =>
      (
        "Temporal.ZonedDateTime.prototype.toLocaleString",
        Some(0.0),
        Some("toLocaleString"),
      )
    604 =>
      (
        "Temporal.ZonedDateTime.prototype.toPlainDate",
        Some(0.0),
        Some("toPlainDate"),
      )
    605 =>
      (
        "Temporal.ZonedDateTime.prototype.toPlainDateTime",
        Some(0.0),
        Some("toPlainDateTime"),
      )
    606 =>
      (
        "Temporal.ZonedDateTime.prototype.toPlainTime",
        Some(0.0),
        Some("toPlainTime"),
      )
    607 =>
      ("Temporal.ZonedDateTime.prototype.toString", Some(0.0), Some("toString"))
    608 => ("Temporal.ZonedDateTime.prototype.until", Some(1.0), Some("until"))
    609 =>
      ("Temporal.ZonedDateTime.prototype.valueOf", Some(0.0), Some("valueOf"))
    610 => ("Temporal.ZonedDateTime.prototype.with", Some(1.0), Some("with"))
    611 =>
      (
        "Temporal.ZonedDateTime.prototype.withCalendar",
        Some(1.0),
        Some("withCalendar"),
      )
    612 =>
      (
        "Temporal.ZonedDateTime.prototype.withPlainTime",
        Some(0.0),
        Some("withPlainTime"),
      )
    613 =>
      (
        "Temporal.ZonedDateTime.prototype.withTimeZone",
        Some(1.0),
        Some("withTimeZone"),
      )
    614 => ("Test262", None, Some("Test262"))
    615 => ("ThrowTypeError", Some(0.0), None)
    616 => ("TypeError", Some(1.0), Some("TypeError"))
    617 => ("TypeError.prototype", None, Some("TypeError"))
    618 => ("TypedArray", Some(0.0), Some("TypedArray"))
    619 => ("TypedArray.from", Some(1.0), Some("from"))
    620 => ("TypedArray.of", Some(0.0), Some("of"))
    621 => ("TypedArray.prototype.at", Some(1.0), None)
    622 => ("TypedArray.prototype.copyWithin", Some(2.0), Some("copyWithin"))
    623 => ("TypedArray.prototype.entries", Some(0.0), Some("entries"))
    624 => ("TypedArray.prototype.every", Some(1.0), Some("every"))
    625 => ("TypedArray.prototype.fill", Some(1.0), Some("fill"))
    626 => ("TypedArray.prototype.filter", Some(1.0), Some("filter"))
    627 => ("TypedArray.prototype.find", Some(1.0), Some("find"))
    628 => ("TypedArray.prototype.findIndex", Some(1.0), Some("findIndex"))
    629 => ("TypedArray.prototype.forEach", Some(1.0), Some("forEach"))
    630 => ("TypedArray.prototype.includes", Some(1.0), Some("includes"))
    631 => ("TypedArray.prototype.indexOf", Some(1.0), Some("indexOf"))
    632 => ("TypedArray.prototype.join", Some(1.0), Some("join"))
    633 => ("TypedArray.prototype.keys", Some(0.0), Some("keys"))
    634 => ("TypedArray.prototype.lastIndexOf", Some(1.0), Some("lastIndexOf"))
    635 => ("TypedArray.prototype.map", Some(1.0), Some("map"))
    636 => ("TypedArray.prototype.reduce", Some(1.0), Some("reduce"))
    637 => ("TypedArray.prototype.reduceRight", Some(1.0), Some("reduceRight"))
    638 => ("TypedArray.prototype.reverse", Some(0.0), Some("reverse"))
    639 => ("TypedArray.prototype.set", Some(1.0), Some("set"))
    640 => ("TypedArray.prototype.slice", Some(2.0), Some("slice"))
    641 => ("TypedArray.prototype.some", Some(1.0), Some("some"))
    642 => ("TypedArray.prototype.sort", Some(1.0), Some("sort"))
    643 => ("TypedArray.prototype.subarray", Some(2.0), Some("subarray"))
    644 =>
      ("TypedArray.prototype.toLocaleString", Some(0.0), Some("toLocaleString"))
    645 => ("TypedArray.prototype.toReversed", Some(0.0), Some("toReversed"))
    646 => ("TypedArray.prototype.toSorted", Some(1.0), Some("toSorted"))
    647 => ("TypedArray.prototype.values", Some(0.0), Some("values"))
    648 => ("TypedArray.prototype.with", Some(2.0), Some("with"))
    649 => ("URIError", Some(1.0), Some("URIError"))
    650 => ("URIError.prototype", None, Some("URIError"))
    651 => ("Uint16Array", Some(3.0), Some("Uint16Array"))
    652 => ("Uint32Array", Some(3.0), Some("Uint32Array"))
    653 => ("Uint8Array", Some(3.0), Some("Uint8Array"))
    654 => ("Uint8Array.fromBase64", Some(1.0), Some("fromBase64"))
    655 => ("Uint8Array.fromHex", Some(1.0), Some("fromHex"))
    656 =>
      ("Uint8Array.prototype.setFromBase64", Some(1.0), Some("setFromBase64"))
    657 => ("Uint8Array.prototype.setFromHex", Some(1.0), Some("setFromHex"))
    658 => ("Uint8Array.prototype.toBase64", Some(0.0), Some("toBase64"))
    659 => ("Uint8Array.prototype.toHex", Some(0.0), Some("toHex"))
    660 => ("Uint8ClampedArray", Some(3.0), Some("Uint8ClampedArray"))
    661 => ("WeakMap", Some(0.0), Some("WeakMap"))
    662 => ("WeakMap.prototype.delete", Some(1.0), Some("delete"))
    663 => ("WeakMap.prototype.get", Some(1.0), Some("get"))
    664 => ("WeakMap.prototype.getOrInsert", Some(2.0), Some("getOrInsert"))
    665 => ("WeakMap.prototype.has", Some(1.0), Some("has"))
    666 => ("WeakMap.prototype.set", Some(2.0), Some("set"))
    667 => ("WeakRef", Some(1.0), Some("WeakRef"))
    668 => ("WeakRef.prototype.deref", Some(0.0), Some("deref"))
    669 => ("WeakSet", Some(0.0), Some("WeakSet"))
    670 => ("WeakSet.prototype.add", Some(1.0), Some("add"))
    671 => ("WeakSet.prototype.delete", Some(1.0), Some("delete"))
    672 => ("WeakSet.prototype.has", Some(1.0), Some("has"))
    _ => ("", None, None)
  }
}

///|
/// O(log n) lookup by full dispatch name; None lets the caller fall
/// back to the clause-derived default when no fixture exists.
fn intrinsic_attrs_of(dispatch : String) -> (Double?, String?)? {
  let mut lo = 0
  let mut hi = intrinsic_attrs_count() - 1
  while lo <= hi {
    let mid = (lo + hi) / 2
    let r = intrinsic_attrs_row(mid)
    if str_lt(dispatch, r.0) {
      hi = mid - 1
    } else if str_lt(r.0, dispatch) {
      lo = mid + 1
    } else {
      return Some((r.1, r.2))
    }
  }
  None
}
