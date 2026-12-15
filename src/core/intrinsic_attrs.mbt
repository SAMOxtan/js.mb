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
fn intrinsic_attrs_row(i : Int32) -> (String, Double, String?) {
  match i {
    0 => ("$262.AbstractModuleSource", 0.0, Some("AbstractModuleSource"))
    1 => ("AggregateError", 2.0, Some("AggregateError"))
    2 => ("AggregateError.prototype", 0.0, Some("AggregateError"))
    3 => ("Array", 1.0, Some("Array"))
    4 => ("Array.fromAsync", 1.0, Some("fromAsync"))
    5 => ("Array.isArray", 0.0, Some("isArray"))
    6 => ("Array.of", 0.0, Some("of"))
    7 => ("Array.prototype.at", 1.0, None)
    8 => ("Array.prototype.concat", 1.0, Some("concat"))
    9 => ("Array.prototype.copyWithin", 2.0, Some("copyWithin"))
    10 => ("Array.prototype.entries", 0.0, Some("entries"))
    11 => ("Array.prototype.every", 1.0, Some("every"))
    12 => ("Array.prototype.fill", 1.0, Some("fill"))
    13 => ("Array.prototype.filter", 1.0, Some("filter"))
    14 => ("Array.prototype.find", 1.0, Some("find"))
    15 => ("Array.prototype.findIndex", 1.0, Some("findIndex"))
    16 => ("Array.prototype.forEach", 1.0, Some("forEach"))
    17 => ("Array.prototype.includes", 1.0, Some("includes"))
    18 => ("Array.prototype.indexOf", 1.0, Some("indexOf"))
    19 => ("Array.prototype.join", 1.0, Some("join"))
    20 => ("Array.prototype.keys", 0.0, Some("keys"))
    21 => ("Array.prototype.lastIndexOf", 1.0, Some("lastIndexOf"))
    22 => ("Array.prototype.map", 1.0, Some("map"))
    23 => ("Array.prototype.pop", 0.0, Some("pop"))
    24 => ("Array.prototype.push", 1.0, Some("push"))
    25 => ("Array.prototype.reduce", 1.0, Some("reduce"))
    26 => ("Array.prototype.reduceRight", 1.0, Some("reduceRight"))
    27 => ("Array.prototype.reverse", 0.0, Some("reverse"))
    28 => ("Array.prototype.shift", 0.0, Some("shift"))
    29 => ("Array.prototype.slice", 2.0, Some("slice"))
    30 => ("Array.prototype.some", 1.0, Some("some"))
    31 => ("Array.prototype.sort", 1.0, Some("sort"))
    32 => ("Array.prototype.splice", 2.0, Some("splice"))
    33 => ("Array.prototype.toLocaleString", 0.0, Some("toLocaleString"))
    34 => ("Array.prototype.toReversed", 0.0, Some("toReversed"))
    35 => ("Array.prototype.toSorted", 1.0, Some("toSorted"))
    36 => ("Array.prototype.toSpliced", 2.0, Some("toSpliced"))
    37 => ("Array.prototype.toString", 0.0, Some("toString"))
    38 => ("Array.prototype.unshift", 1.0, Some("unshift"))
    39 => ("Array.prototype.values", 0.0, Some("values"))
    40 => ("Array.prototype.with", 2.0, Some("with"))
    41 => ("ArrayBuffer", 1.0, None)
    42 => ("ArrayBuffer.isView", 1.0, Some("isView"))
    43 => ("ArrayBuffer.prototype.resize", 1.0, Some("resize"))
    44 => ("ArrayBuffer.prototype.slice", 2.0, Some("slice"))
    45 => ("ArrayBuffer.prototype.transfer", 0.0, Some("transfer"))
    46 =>
      (
        "ArrayBuffer.prototype.transferToFixedLength",
        0.0,
        Some("transferToFixedLength"),
      )
    47 => ("ArrayIteratorProto.next", 0.0, Some("next"))
    48 => ("AsyncDisposableStack", 0.0, Some("AsyncDisposableStack"))
    49 => ("AsyncDisposableStack.prototype.adopt", 2.0, Some("adopt"))
    50 => ("AsyncDisposableStack.prototype.defer", 1.0, Some("defer"))
    51 =>
      ("AsyncDisposableStack.prototype.disposeAsync", 0.0, Some("disposeAsync"))
    52 => ("AsyncDisposableStack.prototype.move", 0.0, Some("move"))
    53 => ("AsyncDisposableStack.prototype.use", 1.0, Some("use"))
    54 => ("AsyncGeneratorFunction", 1.0, Some("AsyncGeneratorFunction"))
    55 => ("AsyncGeneratorPrototype.next", 1.0, Some("next"))
    56 => ("AsyncGeneratorPrototype.return", 1.0, Some("return"))
    57 => ("AsyncGeneratorPrototype.throw", 1.0, Some("throw"))
    58 =>
      (
        "AsyncIteratorPrototype[Symbol.asyncDispose]",
        0.0,
        Some("[Symbol.asyncDispose]"),
      )
    59 =>
      (
        "AsyncIteratorPrototype[Symbol.asyncIterator]",
        0.0,
        Some("[Symbol.asyncIterator]"),
      )
    60 => ("Atomics.add", 3.0, Some("add"))
    61 => ("Atomics.and", 3.0, Some("and"))
    62 => ("Atomics.compareExchange", 4.0, Some("compareExchange"))
    63 => ("Atomics.exchange", 3.0, Some("exchange"))
    64 => ("Atomics.isLockFree", 1.0, Some("isLockFree"))
    65 => ("Atomics.load", 2.0, Some("load"))
    66 => ("Atomics.notify", 3.0, Some("notify"))
    67 => ("Atomics.or", 3.0, Some("or"))
    68 => ("Atomics.pause", 0.0, Some("pause"))
    69 => ("Atomics.store", 3.0, Some("store"))
    70 => ("Atomics.sub", 3.0, Some("sub"))
    71 => ("Atomics.wait", 4.0, Some("wait"))
    72 => ("Atomics.waitAsync", 4.0, Some("waitAsync"))
    73 => ("Atomics.xor", 3.0, Some("xor"))
    74 => ("BigInt", 1.0, Some("BigInt"))
    75 => ("BigInt.asIntN", 2.0, Some("asIntN"))
    76 => ("BigInt.asUintN", 2.0, Some("asUintN"))
    77 => ("BigInt.prototype.toLocaleString", 0.0, Some("toLocaleString"))
    78 => ("BigInt.prototype.toString", 0.0, Some("toString"))
    79 => ("BigInt.prototype.valueOf", 0.0, Some("valueOf"))
    80 => ("BigInt64Array", 3.0, Some("BigInt64Array"))
    81 => ("BigUint64Array", 3.0, Some("BigUint64Array"))
    82 => ("Boolean.prototype.toString", 0.0, Some("toString"))
    83 => ("Boolean.prototype.valueOf", 0.0, Some("valueOf"))
    84 => ("DataView", 1.0, Some("DataView"))
    85 => ("DataView.prototype.getBigInt64", 1.0, Some("getBigInt64"))
    86 => ("DataView.prototype.getBigUint64", 1.0, Some("getBigUint64"))
    87 => ("DataView.prototype.getFloat16", 1.0, Some("getFloat16"))
    88 => ("DataView.prototype.getFloat32", 1.0, Some("getFloat32"))
    89 => ("DataView.prototype.getFloat64", 1.0, Some("getFloat64"))
    90 => ("DataView.prototype.getInt16", 0.0, Some("getInt16"))
    91 => ("DataView.prototype.getInt32", 1.0, Some("getInt32"))
    92 => ("DataView.prototype.getInt8", 1.0, Some("getInt8"))
    93 => ("DataView.prototype.getUint16", 1.0, Some("getUint16"))
    94 => ("DataView.prototype.getUint32", 1.0, Some("getUint32"))
    95 => ("DataView.prototype.getUint8", 1.0, Some("getUint8"))
    96 => ("DataView.prototype.setBigInt64", 2.0, Some("setBigInt64"))
    97 => ("DataView.prototype.setFloat16", 2.0, Some("setFloat16"))
    98 => ("DataView.prototype.setFloat32", 2.0, Some("setFloat32"))
    99 => ("DataView.prototype.setFloat64", 2.0, Some("setFloat64"))
    100 => ("DataView.prototype.setInt16", 2.0, Some("setInt16"))
    101 => ("DataView.prototype.setInt32", 2.0, Some("setInt32"))
    102 => ("DataView.prototype.setInt8", 2.0, Some("setInt8"))
    103 => ("DataView.prototype.setUint16", 2.0, Some("setUint16"))
    104 => ("DataView.prototype.setUint32", 2.0, Some("setUint32"))
    105 => ("DataView.prototype.setUint8", 2.0, Some("setUint8"))
    106 => ("Date", 7.0, Some("Date"))
    107 => ("Date.UTC", 7.0, Some("UTC"))
    108 => ("Date.now", 0.0, Some("now"))
    109 => ("Date.parse", 1.0, Some("parse"))
    110 => ("Date.prototype.getDate", 0.0, Some("getDate"))
    111 => ("Date.prototype.getDay", 0.0, Some("getDay"))
    112 => ("Date.prototype.getFullYear", 0.0, Some("getFullYear"))
    113 => ("Date.prototype.getHours", 0.0, Some("getHours"))
    114 => ("Date.prototype.getMilliseconds", 0.0, Some("getMilliseconds"))
    115 => ("Date.prototype.getMinutes", 0.0, Some("getMinutes"))
    116 => ("Date.prototype.getMonth", 0.0, Some("getMonth"))
    117 => ("Date.prototype.getSeconds", 0.0, Some("getSeconds"))
    118 => ("Date.prototype.getTime", 0.0, Some("getTime"))
    119 => ("Date.prototype.getTimezoneOffset", 0.0, Some("getTimezoneOffset"))
    120 => ("Date.prototype.getUTCDate", 0.0, Some("getUTCDate"))
    121 => ("Date.prototype.getUTCDay", 0.0, Some("getUTCDay"))
    122 => ("Date.prototype.getUTCFullYear", 0.0, Some("getUTCFullYear"))
    123 => ("Date.prototype.getUTCHours", 0.0, Some("getUTCHours"))
    124 =>
      ("Date.prototype.getUTCMilliseconds", 0.0, Some("getUTCMilliseconds"))
    125 => ("Date.prototype.getUTCMinutes", 0.0, Some("getUTCMinutes"))
    126 => ("Date.prototype.getUTCMonth", 0.0, Some("getUTCMonth"))
    127 => ("Date.prototype.getUTCSeconds", 0.0, Some("getUTCSeconds"))
    128 => ("Date.prototype.getYear", 0.0, Some("getYear"))
    129 => ("Date.prototype.setDate", 1.0, Some("setDate"))
    130 => ("Date.prototype.setFullYear", 3.0, Some("setFullYear"))
    131 => ("Date.prototype.setHours", 4.0, Some("setHours"))
    132 => ("Date.prototype.setMilliseconds", 1.0, Some("setMilliseconds"))
    133 => ("Date.prototype.setMinutes", 3.0, Some("setMinutes"))
    134 => ("Date.prototype.setMonth", 2.0, Some("setMonth"))
    135 => ("Date.prototype.setSeconds", 2.0, Some("setSeconds"))
    136 => ("Date.prototype.setTime", 1.0, Some("setTime"))
    137 => ("Date.prototype.setUTCDate", 1.0, Some("setUTCDate"))
    138 => ("Date.prototype.setUTCFullYear", 3.0, Some("setUTCFullYear"))
    139 => ("Date.prototype.setUTCHours", 4.0, Some("setUTCHours"))
    140 =>
      ("Date.prototype.setUTCMilliseconds", 1.0, Some("setUTCMilliseconds"))
    141 => ("Date.prototype.setUTCMinutes", 3.0, Some("setUTCMinutes"))
    142 => ("Date.prototype.setUTCMonth", 2.0, Some("setUTCMonth"))
    143 => ("Date.prototype.setUTCSeconds", 2.0, Some("setUTCSeconds"))
    144 => ("Date.prototype.setYear", 1.0, Some("setYear"))
    145 => ("Date.prototype.toDateString", 0.0, Some("toDateString"))
    146 => ("Date.prototype.toISOString", 0.0, Some("toISOString"))
    147 => ("Date.prototype.toJSON", 1.0, Some("toJSON"))
    148 =>
      ("Date.prototype.toLocaleDateString", 0.0, Some("toLocaleDateString"))
    149 => ("Date.prototype.toLocaleString", 0.0, Some("toLocaleString"))
    150 =>
      ("Date.prototype.toLocaleTimeString", 0.0, Some("toLocaleTimeString"))
    151 => ("Date.prototype.toString", 0.0, Some("toString"))
    152 => ("Date.prototype.toTemporalInstant", 0.0, Some("toTemporalInstant"))
    153 => ("Date.prototype.toTimeString", 0.0, Some("toTimeString"))
    154 => ("Date.prototype.toUTCString", 0.0, Some("toUTCString"))
    155 => ("Date.prototype.valueOf", 0.0, Some("valueOf"))
    156 =>
      ("Date.prototype[Symbol.toPrimitive]", 1.0, Some("[Symbol.toPrimitive]"))
    157 => ("DisposableStack", 0.0, Some("DisposableStack"))
    158 => ("DisposableStack.prototype.adopt", 2.0, Some("adopt"))
    159 => ("DisposableStack.prototype.defer", 1.0, Some("defer"))
    160 => ("DisposableStack.prototype.dispose", 0.0, Some("dispose"))
    161 => ("DisposableStack.prototype.move", 0.0, Some("move"))
    162 => ("DisposableStack.prototype.use", 1.0, Some("use"))
    163 => ("Error.prototype.toString", 0.0, Some("toString"))
    164 => ("EvalError", 1.0, Some("EvalError"))
    165 => ("EvalError.prototype", 0.0, Some("EvalError"))
    166 => ("FinalizationRegistry", 1.0, Some("FinalizationRegistry"))
    167 => ("FinalizationRegistry.prototype.register", 2.0, Some("register"))
    168 =>
      ("FinalizationRegistry.prototype.unregister", 1.0, Some("unregister"))
    169 => ("Float32Array", 3.0, Some("Float32Array"))
    170 => ("Float64Array", 3.0, Some("Float64Array"))
    171 => ("Function.prototype", 0.0, None)
    172 => ("Function.prototype.apply", 2.0, Some("apply"))
    173 => ("Function.prototype.bind", 1.0, Some("bind"))
    174 => ("Function.prototype.call", 0.0, Some("call"))
    175 => ("Function.prototype.toString", 0.0, Some("toString"))
    176 =>
      (
        "Function.prototype[Symbol.hasInstance]",
        1.0,
        Some("[Symbol.hasInstance]"),
      )
    177 => ("GeneratorFunction", 1.0, Some("GeneratorFunction"))
    178 => ("GeneratorPrototype.next", 1.0, Some("next"))
    179 => ("GeneratorPrototype.return", 1.0, Some("return"))
    180 => ("GeneratorPrototype.throw", 1.0, Some("throw"))
    181 => ("Int16Array", 3.0, Some("Int16Array"))
    182 => ("Int32Array", 3.0, Some("Int32Array"))
    183 => ("Int8Array", 3.0, Some("Int8Array"))
    184 => ("Intl.Collator", 0.0, Some("Collator"))
    185 =>
      ("Intl.Collator.prototype.resolvedOptions", 0.0, Some("resolvedOptions"))
    186 => ("Intl.Collator.supportedLocalesOf", 1.0, Some("supportedLocalesOf"))
    187 => ("Intl.DateTimeFormat", 0.0, Some("DateTimeFormat"))
    188 =>
      ("Intl.DateTimeFormat.prototype.formatRange", 2.0, Some("formatRange"))
    189 =>
      (
        "Intl.DateTimeFormat.prototype.formatRangeToParts",
        2.0,
        Some("formatRangeToParts"),
      )
    190 =>
      (
        "Intl.DateTimeFormat.prototype.formatToParts",
        1.0,
        Some("formatToParts"),
      )
    191 =>
      (
        "Intl.DateTimeFormat.prototype.resolvedOptions",
        0.0,
        Some("resolvedOptions"),
      )
    192 =>
      (
        "Intl.DateTimeFormat.supportedLocalesOf",
        1.0,
        Some("supportedLocalesOf"),
      )
    193 => ("Intl.DisplayNames", 2.0, Some("DisplayNames"))
    194 =>
      (
        "Intl.DisplayNames.prototype.resolvedOptions",
        0.0,
        Some("resolvedOptions"),
      )
    195 => ("Intl.DurationFormat", 0.0, Some("DurationFormat"))
    196 => ("Intl.DurationFormat.prototype.format", 1.0, Some("format"))
    197 =>
      (
        "Intl.DurationFormat.prototype.formatToParts",
        1.0,
        Some("formatToParts"),
      )
    198 =>
      (
        "Intl.DurationFormat.prototype.resolvedOptions",
        0.0,
        Some("resolvedOptions"),
      )
    199 =>
      (
        "Intl.DurationFormat.supportedLocalesOf",
        1.0,
        Some("supportedLocalesOf"),
      )
    200 => ("Intl.ListFormat", 0.0, Some("ListFormat"))
    201 => ("Intl.ListFormat.prototype.format", 1.0, Some("format"))
    202 =>
      ("Intl.ListFormat.prototype.formatToParts", 1.0, Some("formatToParts"))
    203 =>
      (
        "Intl.ListFormat.prototype.resolvedOptions",
        0.0,
        Some("resolvedOptions"),
      )
    204 =>
      ("Intl.ListFormat.supportedLocalesOf", 1.0, Some("supportedLocalesOf"))
    205 => ("Intl.Locale", 1.0, Some("Locale"))
    206 => ("Intl.Locale.prototype.getCalendars", 0.0, Some("getCalendars"))
    207 => ("Intl.Locale.prototype.getCollations", 0.0, Some("getCollations"))
    208 => ("Intl.Locale.prototype.getHourCycles", 0.0, Some("getHourCycles"))
    209 =>
      (
        "Intl.Locale.prototype.getNumberingSystems",
        0.0,
        Some("getNumberingSystems"),
      )
    210 => ("Intl.Locale.prototype.getTextInfo", 0.0, Some("getTextInfo"))
    211 => ("Intl.Locale.prototype.getTimeZones", 0.0, Some("getTimeZones"))
    212 => ("Intl.Locale.prototype.getWeekInfo", 0.0, Some("getWeekInfo"))
    213 => ("Intl.Locale.prototype.maximize", 0.0, Some("maximize"))
    214 => ("Intl.Locale.prototype.minimize", 0.0, Some("minimize"))
    215 => ("Intl.NumberFormat", 0.0, Some("NumberFormat"))
    216 => ("Intl.NumberFormat.prototype.formatRange", 2.0, Some("formatRange"))
    217 =>
      (
        "Intl.NumberFormat.prototype.formatRangeToParts",
        2.0,
        Some("formatRangeToParts"),
      )
    218 =>
      ("Intl.NumberFormat.prototype.formatToParts", 1.0, Some("formatToParts"))
    219 =>
      (
        "Intl.NumberFormat.prototype.resolvedOptions",
        0.0,
        Some("resolvedOptions"),
      )
    220 =>
      ("Intl.NumberFormat.supportedLocalesOf", 1.0, Some("supportedLocalesOf"))
    221 => ("Intl.PluralRules", 0.0, Some("PluralRules"))
    222 =>
      (
        "Intl.PluralRules.prototype.resolvedOptions",
        0.0,
        Some("resolvedOptions"),
      )
    223 => ("Intl.PluralRules.prototype.select", 1.0, Some("select"))
    224 => ("Intl.PluralRules.prototype.selectRange", 2.0, Some("selectRange"))
    225 =>
      ("Intl.PluralRules.supportedLocalesOf", 1.0, Some("supportedLocalesOf"))
    226 => ("Intl.RelativeTimeFormat", 0.0, Some("RelativeTimeFormat"))
    227 => ("Intl.RelativeTimeFormat.prototype.format", 2.0, Some("format"))
    228 =>
      (
        "Intl.RelativeTimeFormat.prototype.formatToParts",
        2.0,
        Some("formatToParts"),
      )
    229 =>
      (
        "Intl.RelativeTimeFormat.prototype.resolvedOptions",
        0.0,
        Some("resolvedOptions"),
      )
    230 =>
      (
        "Intl.RelativeTimeFormat.supportedLocalesOf",
        1.0,
        Some("supportedLocalesOf"),
      )
    231 => ("Intl.Segmenter", 0.0, Some("Segmenter"))
    232 =>
      ("Intl.Segmenter.prototype.resolvedOptions", 0.0, Some("resolvedOptions"))
    233 => ("Intl.Segmenter.prototype.segment", 1.0, Some("segment"))
    234 =>
      ("Intl.Segmenter.supportedLocalesOf", 1.0, Some("supportedLocalesOf"))
    235 => ("Intl.getCanonicalLocales", 1.0, Some("getCanonicalLocales"))
    236 => ("Intl.supportedValuesOf", 1.0, Some("supportedValuesOf"))
    237 => ("Iterator", 0.0, Some("Iterator"))
    238 => ("Iterator.concat", 0.0, Some("concat"))
    239 => ("Iterator.from", 1.0, Some("from"))
    240 => ("Iterator.prototype.chunks", 1.0, Some("chunks"))
    241 => ("Iterator.prototype.drop", 1.0, Some("drop"))
    242 => ("Iterator.prototype.every", 1.0, Some("every"))
    243 => ("Iterator.prototype.filter", 1.0, Some("filter"))
    244 => ("Iterator.prototype.find", 1.0, Some("find"))
    245 => ("Iterator.prototype.flatMap", 1.0, Some("flatMap"))
    246 => ("Iterator.prototype.forEach", 1.0, Some("forEach"))
    247 => ("Iterator.prototype.includes", 1.0, Some("includes"))
    248 => ("Iterator.prototype.join", 1.0, Some("join"))
    249 => ("Iterator.prototype.map", 1.0, Some("map"))
    250 => ("Iterator.prototype.reduce", 1.0, Some("reduce"))
    251 => ("Iterator.prototype.some", 1.0, Some("some"))
    252 => ("Iterator.prototype.take", 1.0, Some("take"))
    253 => ("Iterator.prototype.toArray", 0.0, Some("toArray"))
    254 => ("Iterator.prototype.windows", 1.0, Some("windows"))
    255 => ("Iterator.zip", 1.0, Some("zip"))
    256 => ("Iterator.zipKeyed", 1.0, Some("zipKeyed"))
    257 => ("IteratorPrototype[Symbol.dispose]", 0.0, Some("[Symbol.dispose]"))
    258 =>
      ("IteratorPrototype[Symbol.iterator]", 0.0, Some("[Symbol.iterator]"))
    259 => ("JSON.isRawJSON", 1.0, Some("isRawJSON"))
    260 => ("JSON.parse", 2.0, Some("parse"))
    261 => ("JSON.rawJSON", 1.0, Some("rawJSON"))
    262 => ("JSON.stringify", 3.0, Some("stringify"))
    263 => ("Map", 0.0, Some("Map"))
    264 => ("Map.groupBy", 2.0, Some("groupBy"))
    265 => ("Map.prototype.clear", 0.0, Some("clear"))
    266 => ("Map.prototype.delete", 1.0, Some("delete"))
    267 => ("Map.prototype.entries", 0.0, Some("entries"))
    268 => ("Map.prototype.forEach", 1.0, Some("forEach"))
    269 => ("Map.prototype.get", 1.0, Some("get"))
    270 => ("Map.prototype.getOrInsert", 2.0, Some("getOrInsert"))
    271 => ("Map.prototype.has", 1.0, Some("has"))
    272 => ("Map.prototype.keys", 0.0, Some("keys"))
    273 => ("Map.prototype.set", 2.0, Some("set"))
    274 => ("Map.prototype.values", 0.0, Some("values"))
    275 => ("MapIteratorProto.next", 0.0, Some("next"))
    276 => ("Math.abs", 1.0, Some("abs"))
    277 => ("Math.acos", 1.0, Some("acos"))
    278 => ("Math.acosh", 1.0, Some("acosh"))
    279 => ("Math.asin", 1.0, Some("asin"))
    280 => ("Math.asinh", 1.0, Some("asinh"))
    281 => ("Math.atan", 1.0, Some("atan"))
    282 => ("Math.atan2", 2.0, Some("atan2"))
    283 => ("Math.atanh", 1.0, Some("atanh"))
    284 => ("Math.cbrt", 1.0, Some("cbrt"))
    285 => ("Math.ceil", 1.0, Some("ceil"))
    286 => ("Math.clz32", 1.0, Some("clz32"))
    287 => ("Math.cos", 1.0, Some("cos"))
    288 => ("Math.cosh", 1.0, Some("cosh"))
    289 => ("Math.exp", 1.0, Some("exp"))
    290 => ("Math.expm1", 1.0, Some("expm1"))
    291 => ("Math.f16round", 1.0, Some("f16round"))
    292 => ("Math.floor", 1.0, Some("floor"))
    293 => ("Math.fround", 1.0, Some("fround"))
    294 => ("Math.hypot", 2.0, Some("hypot"))
    295 => ("Math.imul", 2.0, Some("imul"))
    296 => ("Math.log", 1.0, Some("log"))
    297 => ("Math.log10", 1.0, Some("log10"))
    298 => ("Math.log1p", 1.0, Some("log1p"))
    299 => ("Math.log2", 1.0, Some("log2"))
    300 => ("Math.max", 2.0, Some("max"))
    301 => ("Math.min", 2.0, Some("min"))
    302 => ("Math.pow", 2.0, Some("pow"))
    303 => ("Math.random", 0.0, Some("random"))
    304 => ("Math.round", 1.0, Some("round"))
    305 => ("Math.sign", 1.0, Some("sign"))
    306 => ("Math.sin", 1.0, Some("sin"))
    307 => ("Math.sinh", 1.0, Some("sinh"))
    308 => ("Math.sqrt", 1.0, Some("sqrt"))
    309 => ("Math.sumPrecise", 1.0, Some("sumPrecise"))
    310 => ("Math.tan", 1.0, Some("tan"))
    311 => ("Math.tanh", 1.0, Some("tanh"))
    312 => ("Math.trunc", 1.0, Some("trunc"))
    313 => ("Number.isFinite", 1.0, Some("isFinite"))
    314 => ("Number.isInteger", 1.0, Some("isInteger"))
    315 => ("Number.isNaN", 1.0, Some("isNaN"))
    316 => ("Number.isSafeInteger", 1.0, Some("isSafeInteger"))
    317 => ("Number.prototype.toExponential", 1.0, Some("toExponential"))
    318 => ("Number.prototype.toFixed", 1.0, Some("toFixed"))
    319 => ("Number.prototype.toLocaleString", 0.0, Some("toLocaleString"))
    320 => ("Number.prototype.toPrecision", 1.0, Some("toPrecision"))
    321 => ("Number.prototype.toString", 1.0, Some("toString"))
    322 => ("Number.prototype.valueOf", 0.0, Some("valueOf"))
    323 => ("Object.assign", 0.0, Some("assign"))
    324 => ("Object.create", 0.0, Some("create"))
    325 => ("Object.defineProperties", 0.0, Some("defineProperties"))
    326 => ("Object.defineProperty", 0.0, Some("defineProperty"))
    327 => ("Object.freeze", 0.0, Some("freeze"))
    328 => ("Object.fromEntries", 1.0, Some("fromEntries"))
    329 =>
      ("Object.getOwnPropertyDescriptor", 2.0, Some("getOwnPropertyDescriptor"))
    330 => ("Object.getOwnPropertyNames", 0.0, Some("getOwnPropertyNames"))
    331 => ("Object.getOwnPropertySymbols", 1.0, Some("getOwnPropertySymbols"))
    332 => ("Object.getPrototypeOf", 0.0, Some("getPrototypeOf"))
    333 => ("Object.groupBy", 2.0, Some("groupBy"))
    334 => ("Object.hasOwn", 2.0, Some("hasOwn"))
    335 => ("Object.is", 2.0, Some("is"))
    336 => ("Object.isExtensible", 0.0, Some("isExtensible"))
    337 => ("Object.isFrozen", 0.0, Some("isFrozen"))
    338 => ("Object.isSealed", 0.0, Some("isSealed"))
    339 => ("Object.keys", 0.0, Some("keys"))
    340 => ("Object.preventExtensions", 0.0, Some("preventExtensions"))
    341 => ("Object.prototype.__defineGetter__", 2.0, Some("__defineGetter__"))
    342 => ("Object.prototype.__defineSetter__", 2.0, Some("__defineSetter__"))
    343 => ("Object.prototype.__lookupGetter__", 1.0, Some("__lookupGetter__"))
    344 => ("Object.prototype.__lookupSetter__", 1.0, Some("__lookupSetter__"))
    345 => ("Object.prototype.hasOwnProperty", 1.0, Some("hasOwnProperty"))
    346 => ("Object.prototype.isPrototypeOf", 1.0, Some("isPrototypeOf"))
    347 =>
      (
        "Object.prototype.propertyIsEnumerable",
        0.0,
        Some("propertyIsEnumerable"),
      )
    348 => ("Object.prototype.toLocaleString", 0.0, Some("toLocaleString"))
    349 => ("Object.prototype.toString", 0.0, Some("toString"))
    350 => ("Object.prototype.valueOf", 0.0, Some("valueOf"))
    351 => ("Object.seal", 1.0, Some("seal"))
    352 => ("Object.setPrototypeOf", 2.0, Some("setPrototypeOf"))
    353 => ("Promise", 1.0, Some("Promise"))
    354 => ("Promise.all", 1.0, Some("all"))
    355 => ("Promise.allKeyed", 1.0, Some("allKeyed"))
    356 => ("Promise.allSettled", 1.0, Some("allSettled"))
    357 => ("Promise.allSettledKeyed", 1.0, Some("allSettledKeyed"))
    358 => ("Promise.any", 1.0, Some("any"))
    359 => ("Promise.prototype.catch", 1.0, Some("catch"))
    360 => ("Promise.prototype.finally", 1.0, Some("finally"))
    361 => ("Promise.prototype.then", 2.0, Some("then"))
    362 => ("Promise.race", 1.0, Some("race"))
    363 => ("Promise.reject", 1.0, Some("reject"))
    364 => ("Promise.resolve", 1.0, Some("resolve"))
    365 => ("Promise.try", 1.0, Some("try"))
    366 => ("Proxy", 2.0, Some("Proxy"))
    367 => ("Proxy.revocable", 2.0, Some("revocable"))
    368 => ("RangeError", 1.0, Some("RangeError"))
    369 => ("RangeError.prototype", 0.0, Some("RangeError"))
    370 => ("ReferenceError", 1.0, Some("ReferenceError"))
    371 => ("ReferenceError.prototype", 0.0, Some("ReferenceError"))
    372 => ("Reflect.apply", 3.0, Some("apply"))
    373 => ("Reflect.construct", 2.0, Some("construct"))
    374 => ("Reflect.defineProperty", 3.0, Some("defineProperty"))
    375 => ("Reflect.deleteProperty", 2.0, Some("deleteProperty"))
    376 => ("Reflect.get", 2.0, Some("get"))
    377 =>
      (
        "Reflect.getOwnPropertyDescriptor",
        2.0,
        Some("getOwnPropertyDescriptor"),
      )
    378 => ("Reflect.getPrototypeOf", 1.0, Some("getPrototypeOf"))
    379 => ("Reflect.has", 2.0, Some("has"))
    380 => ("Reflect.isExtensible", 1.0, Some("isExtensible"))
    381 => ("Reflect.ownKeys", 1.0, Some("ownKeys"))
    382 => ("Reflect.preventExtensions", 1.0, Some("preventExtensions"))
    383 => ("Reflect.set", 3.0, Some("set"))
    384 => ("Reflect.setPrototypeOf", 2.0, Some("setPrototypeOf"))
    385 => ("RegExp.escape", 1.0, Some("escape"))
    386 => ("RegExp.prototype.compile", 2.0, Some("compile"))
    387 => ("RegExp.prototype.exec", 0.0, Some("exec"))
    388 => ("RegExp.prototype.test", 0.0, Some("test"))
    389 => ("RegExp.prototype.toString", 0.0, Some("toString"))
    390 => ("RegExp.prototype[Symbol.matchAll]", 1.0, Some("[Symbol.matchAll]"))
    391 => ("RegExp.prototype[Symbol.match]", 1.0, Some("[Symbol.match]"))
    392 => ("RegExp.prototype[Symbol.replace]", 2.0, Some("[Symbol.replace]"))
    393 => ("RegExp.prototype[Symbol.search]", 1.0, Some("[Symbol.search]"))
    394 => ("RegExp.prototype[Symbol.split]", 2.0, Some("[Symbol.split]"))
    395 => ("RegExpStringIteratorProto.next", 0.0, Some("next"))
    396 => ("Set", 0.0, Some("Set"))
    397 => ("Set.prototype.add", 1.0, Some("add"))
    398 => ("Set.prototype.clear", 0.0, Some("clear"))
    399 => ("Set.prototype.delete", 1.0, Some("delete"))
    400 => ("Set.prototype.difference", 1.0, Some("difference"))
    401 => ("Set.prototype.entries", 0.0, Some("entries"))
    402 => ("Set.prototype.forEach", 1.0, Some("forEach"))
    403 => ("Set.prototype.has", 1.0, Some("has"))
    404 => ("Set.prototype.intersection", 1.0, Some("intersection"))
    405 => ("Set.prototype.isDisjointFrom", 1.0, Some("isDisjointFrom"))
    406 => ("Set.prototype.isSubsetOf", 1.0, Some("isSubsetOf"))
    407 => ("Set.prototype.isSupersetOf", 1.0, Some("isSupersetOf"))
    408 =>
      ("Set.prototype.symmetricDifference", 1.0, Some("symmetricDifference"))
    409 => ("Set.prototype.union", 1.0, Some("union"))
    410 => ("Set.prototype.values", 0.0, Some("values"))
    411 => ("SetIteratorProto.next", 0.0, Some("next"))
    412 => ("ShadowRealm", 0.0, Some("ShadowRealm"))
    413 => ("ShadowRealm.prototype.evaluate", 1.0, Some("evaluate"))
    414 => ("ShadowRealm.prototype.importValue", 2.0, Some("importValue"))
    415 => ("SharedArrayBuffer", 1.0, None)
    416 => ("SharedArrayBuffer.prototype.grow", 1.0, Some("grow"))
    417 => ("SharedArrayBuffer.prototype.slice", 2.0, Some("slice"))
    418 => ("String.fromCharCode", 0.0, Some("fromCharCode"))
    419 => ("String.fromCodePoint", 1.0, Some("fromCodePoint"))
    420 => ("String.prototype.anchor", 1.0, Some("anchor"))
    421 => ("String.prototype.at", 1.0, None)
    422 => ("String.prototype.big", 0.0, Some("big"))
    423 => ("String.prototype.blink", 0.0, Some("blink"))
    424 => ("String.prototype.bold", 0.0, Some("bold"))
    425 => ("String.prototype.charAt", 0.0, Some("charAt"))
    426 => ("String.prototype.charCodeAt", 0.0, Some("charCodeAt"))
    427 => ("String.prototype.codePointAt", 1.0, Some("codePointAt"))
    428 => ("String.prototype.concat", 0.0, Some("concat"))
    429 => ("String.prototype.endsWith", 1.0, Some("endsWith"))
    430 => ("String.prototype.fixed", 0.0, Some("fixed"))
    431 => ("String.prototype.fontcolor", 1.0, Some("fontcolor"))
    432 => ("String.prototype.fontsize", 1.0, Some("fontsize"))
    433 => ("String.prototype.includes", 1.0, Some("includes"))
    434 => ("String.prototype.indexOf", 0.0, Some("indexOf"))
    435 => ("String.prototype.isWellFormed", 0.0, Some("isWellFormed"))
    436 => ("String.prototype.italics", 0.0, Some("italics"))
    437 => ("String.prototype.lastIndexOf", 0.0, Some("lastIndexOf"))
    438 => ("String.prototype.link", 1.0, Some("link"))
    439 => ("String.prototype.localeCompare", 1.0, Some("localeCompare"))
    440 => ("String.prototype.match", 0.0, Some("match"))
    441 => ("String.prototype.matchAll", 1.0, Some("matchAll"))
    442 => ("String.prototype.normalize", 0.0, Some("normalize"))
    443 => ("String.prototype.repeat", 1.0, Some("repeat"))
    444 => ("String.prototype.replace", 2.0, Some("replace"))
    445 => ("String.prototype.replaceAll", 2.0, Some("replaceAll"))
    446 => ("String.prototype.search", 0.0, Some("search"))
    447 => ("String.prototype.slice", 0.0, Some("slice"))
    448 => ("String.prototype.small", 0.0, Some("small"))
    449 => ("String.prototype.split", 0.0, Some("split"))
    450 => ("String.prototype.startsWith", 1.0, Some("startsWith"))
    451 => ("String.prototype.strike", 0.0, Some("strike"))
    452 => ("String.prototype.sub", 0.0, Some("sub"))
    453 => ("String.prototype.substr", 2.0, Some("substr"))
    454 => ("String.prototype.substring", 0.0, Some("substring"))
    455 => ("String.prototype.sup", 0.0, Some("sup"))
    456 =>
      ("String.prototype.toLocaleLowerCase", 0.0, Some("toLocaleLowerCase"))
    457 =>
      ("String.prototype.toLocaleUpperCase", 0.0, Some("toLocaleUpperCase"))
    458 => ("String.prototype.toLowerCase", 0.0, Some("toLowerCase"))
    459 => ("String.prototype.toString", 0.0, Some("toString"))
    460 => ("String.prototype.toUpperCase", 0.0, Some("toUpperCase"))
    461 => ("String.prototype.toWellFormed", 0.0, Some("toWellFormed"))
    462 => ("String.prototype.trim", 0.0, Some("trim"))
    463 => ("String.prototype.trimEnd", 0.0, Some("trimEnd"))
    464 => ("String.prototype.trimLeft", 0.0, Some("trimStart"))
    465 => ("String.prototype.trimRight", 0.0, Some("trimEnd"))
    466 => ("String.prototype.trimStart", 0.0, Some("trimStart"))
    467 => ("String.prototype.valueOf", 0.0, Some("valueOf"))
    468 => ("String.prototype[Symbol.iterator]", 0.0, Some("[Symbol.iterator]"))
    469 => ("String.raw", 1.0, Some("raw"))
    470 => ("StringIteratorProto.next", 0.0, Some("next"))
    471 => ("SuppressedError", 3.0, Some("SuppressedError"))
    472 => ("SuppressedError.prototype", 0.0, Some("SuppressedError"))
    473 => ("Symbol", 0.0, Some("Symbol"))
    474 => ("Symbol.for", 1.0, Some("for"))
    475 => ("Symbol.keyFor", 1.0, Some("keyFor"))
    476 => ("Symbol.prototype.toString", 0.0, Some("toString"))
    477 => ("Symbol.prototype.valueOf", 0.0, Some("valueOf"))
    478 =>
      (
        "Symbol.prototype[Symbol.toPrimitive]",
        1.0,
        Some("[Symbol.toPrimitive]"),
      )
    479 => ("SyntaxError", 1.0, Some("SyntaxError"))
    480 => ("SyntaxError.prototype", 0.0, Some("SyntaxError"))
    481 => ("Temporal.Duration", 0.0, Some("Duration"))
    482 => ("Temporal.Duration.compare", 2.0, Some("compare"))
    483 => ("Temporal.Duration.from", 1.0, Some("from"))
    484 => ("Temporal.Duration.prototype.abs", 0.0, Some("abs"))
    485 => ("Temporal.Duration.prototype.add", 1.0, Some("add"))
    486 => ("Temporal.Duration.prototype.negated", 0.0, Some("negated"))
    487 => ("Temporal.Duration.prototype.round", 1.0, Some("round"))
    488 => ("Temporal.Duration.prototype.subtract", 1.0, Some("subtract"))
    489 => ("Temporal.Duration.prototype.toJSON", 0.0, Some("toJSON"))
    490 =>
      (
        "Temporal.Duration.prototype.toLocaleString",
        0.0,
        Some("toLocaleString"),
      )
    491 => ("Temporal.Duration.prototype.toString", 0.0, Some("toString"))
    492 => ("Temporal.Duration.prototype.total", 1.0, Some("total"))
    493 => ("Temporal.Duration.prototype.valueOf", 0.0, Some("valueOf"))
    494 => ("Temporal.Duration.prototype.with", 1.0, Some("with"))
    495 => ("Temporal.Instant", 1.0, Some("Instant"))
    496 => ("Temporal.Instant.compare", 2.0, Some("compare"))
    497 => ("Temporal.Instant.from", 1.0, Some("from"))
    498 =>
      (
        "Temporal.Instant.fromEpochMilliseconds",
        1.0,
        Some("fromEpochMilliseconds"),
      )
    499 =>
      (
        "Temporal.Instant.fromEpochNanoseconds",
        1.0,
        Some("fromEpochNanoseconds"),
      )
    500 => ("Temporal.Instant.prototype.add", 1.0, Some("add"))
    501 => ("Temporal.Instant.prototype.equals", 1.0, Some("equals"))
    502 => ("Temporal.Instant.prototype.round", 1.0, Some("round"))
    503 => ("Temporal.Instant.prototype.since", 1.0, Some("since"))
    504 => ("Temporal.Instant.prototype.subtract", 1.0, Some("subtract"))
    505 => ("Temporal.Instant.prototype.toJSON", 0.0, Some("toJSON"))
    506 =>
      ("Temporal.Instant.prototype.toLocaleString", 0.0, Some("toLocaleString"))
    507 => ("Temporal.Instant.prototype.toString", 0.0, Some("toString"))
    508 =>
      (
        "Temporal.Instant.prototype.toZonedDateTimeISO",
        1.0,
        Some("toZonedDateTimeISO"),
      )
    509 => ("Temporal.Instant.prototype.until", 1.0, Some("until"))
    510 => ("Temporal.Instant.prototype.valueOf", 0.0, Some("valueOf"))
    511 => ("Temporal.Now.instant", 0.0, None)
    512 => ("Temporal.Now.plainDateISO", 0.0, None)
    513 => ("Temporal.Now.plainDateTimeISO", 0.0, None)
    514 => ("Temporal.Now.plainTimeISO", 0.0, None)
    515 => ("Temporal.Now.timeZoneId", 0.0, None)
    516 => ("Temporal.Now.zonedDateTimeISO", 0.0, None)
    517 => ("Temporal.PlainDate", 3.0, Some("PlainDate"))
    518 => ("Temporal.PlainDate.compare", 2.0, Some("compare"))
    519 => ("Temporal.PlainDate.from", 1.0, Some("from"))
    520 => ("Temporal.PlainDate.prototype.add", 1.0, Some("add"))
    521 => ("Temporal.PlainDate.prototype.equals", 1.0, Some("equals"))
    522 => ("Temporal.PlainDate.prototype.since", 1.0, Some("since"))
    523 => ("Temporal.PlainDate.prototype.subtract", 1.0, Some("subtract"))
    524 => ("Temporal.PlainDate.prototype.toJSON", 0.0, Some("toJSON"))
    525 =>
      (
        "Temporal.PlainDate.prototype.toLocaleString",
        0.0,
        Some("toLocaleString"),
      )
    526 =>
      (
        "Temporal.PlainDate.prototype.toPlainDateTime",
        0.0,
        Some("toPlainDateTime"),
      )
    527 =>
      (
        "Temporal.PlainDate.prototype.toPlainMonthDay",
        0.0,
        Some("toPlainMonthDay"),
      )
    528 =>
      (
        "Temporal.PlainDate.prototype.toPlainYearMonth",
        0.0,
        Some("toPlainYearMonth"),
      )
    529 => ("Temporal.PlainDate.prototype.toString", 0.0, Some("toString"))
    530 =>
      (
        "Temporal.PlainDate.prototype.toZonedDateTime",
        1.0,
        Some("toZonedDateTime"),
      )
    531 => ("Temporal.PlainDate.prototype.until", 1.0, Some("until"))
    532 => ("Temporal.PlainDate.prototype.valueOf", 0.0, Some("valueOf"))
    533 => ("Temporal.PlainDate.prototype.with", 1.0, Some("with"))
    534 =>
      ("Temporal.PlainDate.prototype.withCalendar", 1.0, Some("withCalendar"))
    535 => ("Temporal.PlainDateTime", 3.0, Some("PlainDateTime"))
    536 => ("Temporal.PlainDateTime.compare", 2.0, Some("compare"))
    537 => ("Temporal.PlainDateTime.from", 1.0, Some("from"))
    538 => ("Temporal.PlainDateTime.prototype.add", 1.0, Some("add"))
    539 => ("Temporal.PlainDateTime.prototype.equals", 1.0, Some("equals"))
    540 => ("Temporal.PlainDateTime.prototype.round", 1.0, Some("round"))
    541 => ("Temporal.PlainDateTime.prototype.since", 1.0, Some("since"))
    542 => ("Temporal.PlainDateTime.prototype.subtract", 1.0, Some("subtract"))
    543 => ("Temporal.PlainDateTime.prototype.toJSON", 0.0, Some("toJSON"))
    544 =>
      (
        "Temporal.PlainDateTime.prototype.toLocaleString",
        0.0,
        Some("toLocaleString"),
      )
    545 =>
      ("Temporal.PlainDateTime.prototype.toPlainDate", 0.0, Some("toPlainDate"))
    546 =>
      ("Temporal.PlainDateTime.prototype.toPlainTime", 0.0, Some("toPlainTime"))
    547 => ("Temporal.PlainDateTime.prototype.toString", 0.0, Some("toString"))
    548 =>
      (
        "Temporal.PlainDateTime.prototype.toZonedDateTime",
        1.0,
        Some("toZonedDateTime"),
      )
    549 => ("Temporal.PlainDateTime.prototype.until", 1.0, Some("until"))
    550 => ("Temporal.PlainDateTime.prototype.valueOf", 0.0, Some("valueOf"))
    551 => ("Temporal.PlainDateTime.prototype.with", 1.0, Some("with"))
    552 =>
      (
        "Temporal.PlainDateTime.prototype.withCalendar",
        1.0,
        Some("withCalendar"),
      )
    553 =>
      (
        "Temporal.PlainDateTime.prototype.withPlainTime",
        0.0,
        Some("withPlainTime"),
      )
    554 => ("Temporal.PlainMonthDay", 2.0, Some("PlainMonthDay"))
    555 => ("Temporal.PlainMonthDay.from", 1.0, Some("from"))
    556 => ("Temporal.PlainMonthDay.prototype.equals", 1.0, Some("equals"))
    557 => ("Temporal.PlainMonthDay.prototype.toJSON", 0.0, Some("toJSON"))
    558 =>
      (
        "Temporal.PlainMonthDay.prototype.toLocaleString",
        0.0,
        Some("toLocaleString"),
      )
    559 =>
      ("Temporal.PlainMonthDay.prototype.toPlainDate", 1.0, Some("toPlainDate"))
    560 => ("Temporal.PlainMonthDay.prototype.toString", 0.0, Some("toString"))
    561 => ("Temporal.PlainMonthDay.prototype.valueOf", 0.0, Some("valueOf"))
    562 => ("Temporal.PlainMonthDay.prototype.with", 1.0, Some("with"))
    563 => ("Temporal.PlainTime", 0.0, Some("PlainTime"))
    564 => ("Temporal.PlainTime.compare", 2.0, Some("compare"))
    565 => ("Temporal.PlainTime.from", 1.0, Some("from"))
    566 => ("Temporal.PlainTime.prototype.add", 1.0, Some("add"))
    567 => ("Temporal.PlainTime.prototype.equals", 1.0, Some("equals"))
    568 => ("Temporal.PlainTime.prototype.round", 1.0, Some("round"))
    569 => ("Temporal.PlainTime.prototype.since", 1.0, Some("since"))
    570 => ("Temporal.PlainTime.prototype.subtract", 1.0, Some("subtract"))
    571 => ("Temporal.PlainTime.prototype.toJSON", 0.0, Some("toJSON"))
    572 =>
      (
        "Temporal.PlainTime.prototype.toLocaleString",
        0.0,
        Some("toLocaleString"),
      )
    573 => ("Temporal.PlainTime.prototype.toString", 0.0, Some("toString"))
    574 => ("Temporal.PlainTime.prototype.until", 1.0, Some("until"))
    575 => ("Temporal.PlainTime.prototype.valueOf", 0.0, Some("valueOf"))
    576 => ("Temporal.PlainTime.prototype.with", 1.0, Some("with"))
    577 => ("Temporal.PlainYearMonth", 2.0, Some("PlainYearMonth"))
    578 => ("Temporal.PlainYearMonth.compare", 2.0, Some("compare"))
    579 => ("Temporal.PlainYearMonth.from", 1.0, Some("from"))
    580 => ("Temporal.PlainYearMonth.prototype.add", 1.0, Some("add"))
    581 => ("Temporal.PlainYearMonth.prototype.equals", 1.0, Some("equals"))
    582 => ("Temporal.PlainYearMonth.prototype.since", 1.0, Some("since"))
    583 => ("Temporal.PlainYearMonth.prototype.subtract", 1.0, Some("subtract"))
    584 => ("Temporal.PlainYearMonth.prototype.toJSON", 0.0, Some("toJSON"))
    585 =>
      (
        "Temporal.PlainYearMonth.prototype.toLocaleString",
        0.0,
        Some("toLocaleString"),
      )
    586 =>
      (
        "Temporal.PlainYearMonth.prototype.toPlainDate",
        1.0,
        Some("toPlainDate"),
      )
    587 => ("Temporal.PlainYearMonth.prototype.toString", 0.0, Some("toString"))
    588 => ("Temporal.PlainYearMonth.prototype.until", 1.0, Some("until"))
    589 => ("Temporal.PlainYearMonth.prototype.valueOf", 0.0, Some("valueOf"))
    590 => ("Temporal.PlainYearMonth.prototype.with", 1.0, Some("with"))
    591 => ("Temporal.ZonedDateTime", 2.0, Some("ZonedDateTime"))
    592 => ("Temporal.ZonedDateTime.compare", 2.0, Some("compare"))
    593 => ("Temporal.ZonedDateTime.from", 1.0, Some("from"))
    594 => ("Temporal.ZonedDateTime.prototype.add", 1.0, Some("add"))
    595 => ("Temporal.ZonedDateTime.prototype.equals", 1.0, Some("equals"))
    596 =>
      (
        "Temporal.ZonedDateTime.prototype.getTimeZoneTransition",
        1.0,
        Some("getTimeZoneTransition"),
      )
    597 => ("Temporal.ZonedDateTime.prototype.round", 1.0, Some("round"))
    598 => ("Temporal.ZonedDateTime.prototype.since", 1.0, Some("since"))
    599 =>
      ("Temporal.ZonedDateTime.prototype.startOfDay", 0.0, Some("startOfDay"))
    600 => ("Temporal.ZonedDateTime.prototype.subtract", 1.0, Some("subtract"))
    601 =>
      ("Temporal.ZonedDateTime.prototype.toInstant", 0.0, Some("toInstant"))
    602 => ("Temporal.ZonedDateTime.prototype.toJSON", 0.0, Some("toJSON"))
    603 =>
      (
        "Temporal.ZonedDateTime.prototype.toLocaleString",
        0.0,
        Some("toLocaleString"),
      )
    604 =>
      ("Temporal.ZonedDateTime.prototype.toPlainDate", 0.0, Some("toPlainDate"))
    605 =>
      (
        "Temporal.ZonedDateTime.prototype.toPlainDateTime",
        0.0,
        Some("toPlainDateTime"),
      )
    606 =>
      ("Temporal.ZonedDateTime.prototype.toPlainTime", 0.0, Some("toPlainTime"))
    607 => ("Temporal.ZonedDateTime.prototype.toString", 0.0, Some("toString"))
    608 => ("Temporal.ZonedDateTime.prototype.until", 1.0, Some("until"))
    609 => ("Temporal.ZonedDateTime.prototype.valueOf", 0.0, Some("valueOf"))
    610 => ("Temporal.ZonedDateTime.prototype.with", 1.0, Some("with"))
    611 =>
      (
        "Temporal.ZonedDateTime.prototype.withCalendar",
        1.0,
        Some("withCalendar"),
      )
    612 =>
      (
        "Temporal.ZonedDateTime.prototype.withPlainTime",
        0.0,
        Some("withPlainTime"),
      )
    613 =>
      (
        "Temporal.ZonedDateTime.prototype.withTimeZone",
        1.0,
        Some("withTimeZone"),
      )
    614 => ("Test262", 0.0, Some("Test262"))
    615 => ("ThrowTypeError", 0.0, None)
    616 => ("TypeError", 1.0, Some("TypeError"))
    617 => ("TypeError.prototype", 0.0, Some("TypeError"))
    618 => ("TypedArray", 0.0, Some("TypedArray"))
    619 => ("TypedArray.from", 1.0, Some("from"))
    620 => ("TypedArray.of", 0.0, Some("of"))
    621 => ("TypedArray.prototype.at", 1.0, None)
    622 => ("TypedArray.prototype.copyWithin", 2.0, Some("copyWithin"))
    623 => ("TypedArray.prototype.entries", 0.0, Some("entries"))
    624 => ("TypedArray.prototype.every", 1.0, Some("every"))
    625 => ("TypedArray.prototype.fill", 1.0, Some("fill"))
    626 => ("TypedArray.prototype.filter", 1.0, Some("filter"))
    627 => ("TypedArray.prototype.find", 1.0, Some("find"))
    628 => ("TypedArray.prototype.findIndex", 1.0, Some("findIndex"))
    629 => ("TypedArray.prototype.forEach", 1.0, Some("forEach"))
    630 => ("TypedArray.prototype.includes", 1.0, Some("includes"))
    631 => ("TypedArray.prototype.indexOf", 1.0, Some("indexOf"))
    632 => ("TypedArray.prototype.join", 1.0, Some("join"))
    633 => ("TypedArray.prototype.keys", 0.0, Some("keys"))
    634 => ("TypedArray.prototype.lastIndexOf", 1.0, Some("lastIndexOf"))
    635 => ("TypedArray.prototype.map", 1.0, Some("map"))
    636 => ("TypedArray.prototype.reduce", 1.0, Some("reduce"))
    637 => ("TypedArray.prototype.reduceRight", 1.0, Some("reduceRight"))
    638 => ("TypedArray.prototype.reverse", 0.0, Some("reverse"))
    639 => ("TypedArray.prototype.set", 1.0, Some("set"))
    640 => ("TypedArray.prototype.slice", 2.0, Some("slice"))
    641 => ("TypedArray.prototype.some", 1.0, Some("some"))
    642 => ("TypedArray.prototype.sort", 1.0, Some("sort"))
    643 => ("TypedArray.prototype.subarray", 2.0, Some("subarray"))
    644 => ("TypedArray.prototype.toLocaleString", 0.0, Some("toLocaleString"))
    645 => ("TypedArray.prototype.toReversed", 0.0, Some("toReversed"))
    646 => ("TypedArray.prototype.toSorted", 1.0, Some("toSorted"))
    647 => ("TypedArray.prototype.values", 0.0, Some("values"))
    648 => ("TypedArray.prototype.with", 2.0, Some("with"))
    649 => ("URIError", 1.0, Some("URIError"))
    650 => ("URIError.prototype", 0.0, Some("URIError"))
    651 => ("Uint16Array", 3.0, Some("Uint16Array"))
    652 => ("Uint32Array", 3.0, Some("Uint32Array"))
    653 => ("Uint8Array", 3.0, Some("Uint8Array"))
    654 => ("Uint8Array.fromBase64", 1.0, Some("fromBase64"))
    655 => ("Uint8Array.fromHex", 1.0, Some("fromHex"))
    656 => ("Uint8Array.prototype.setFromBase64", 1.0, Some("setFromBase64"))
    657 => ("Uint8Array.prototype.setFromHex", 1.0, Some("setFromHex"))
    658 => ("Uint8Array.prototype.toBase64", 0.0, Some("toBase64"))
    659 => ("Uint8Array.prototype.toHex", 0.0, Some("toHex"))
    660 => ("Uint8ClampedArray", 3.0, Some("Uint8ClampedArray"))
    661 => ("WeakMap", 0.0, Some("WeakMap"))
    662 => ("WeakMap.prototype.delete", 1.0, Some("delete"))
    663 => ("WeakMap.prototype.get", 1.0, Some("get"))
    664 => ("WeakMap.prototype.getOrInsert", 2.0, Some("getOrInsert"))
    665 => ("WeakMap.prototype.has", 1.0, Some("has"))
    666 => ("WeakMap.prototype.set", 2.0, Some("set"))
    667 => ("WeakRef", 1.0, Some("WeakRef"))
    668 => ("WeakRef.prototype.deref", 0.0, Some("deref"))
    669 => ("WeakSet", 0.0, Some("WeakSet"))
    670 => ("WeakSet.prototype.add", 1.0, Some("add"))
    671 => ("WeakSet.prototype.delete", 1.0, Some("delete"))
    672 => ("WeakSet.prototype.has", 1.0, Some("has"))
    _ => ("", 0.0, None)
  }
}

///|
/// O(log n) lookup by full dispatch name; None lets the caller fall
/// back to the clause-derived default when no fixture exists.
fn intrinsic_attrs_of(dispatch : String) -> (Double, String?)? {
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
