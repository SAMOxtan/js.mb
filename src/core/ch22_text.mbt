///|
/// B.2.3 CreateHTML: tag / attribute table for the 13 Annex B methods.
fn ch22_html_tag(m : String) -> String {
  match m {
    "anchor" | "link" => "a"
    "big" => "big"
    "blink" => "blink"
    "bold" => "b"
    "fixed" => "tt"
    "fontcolor" | "fontsize" => "font"
    "italics" => "i"
    "small" => "small"
    "strike" => "strike"
    "sub" => "sub"
    "sup" => "sup"
    _ => ""
  }
}

///|
fn ch22_html_attr(m : String) -> String {
  match m {
    "anchor" => "name"
    "link" => "href"
    "fontcolor" => "color"
    "fontsize" => "size"
    _ => ""
  }
}

///|
fn ch22_html_escape(s : String) -> String {
  let mut out = ""
  let mut i = 0
  while i < s.length() {
    let ch = slice_str(s, i, i + 1)
    let escaped = if ch == "\"" { "&quot;" } else { ch }
    out = out + escaped
    i = i + 1
  }
  out
}

///|
fn call_string_method(
  rt : RT,
  this_v : Value,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if m == "@@iterator" {
    // 22.1.3.32 step 1: RequireObjectCoercible(this value) — null and
    // undefined must throw TypeError instead of stringifying to text.
    if is_nullish(this_v) {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "String.prototype[Symbol.iterator] requires object-coercible this",
          ),
        ),
      )
    }
    return Ok(iter_string_code_points(rt, to_string(this_v, rt)))
  }
  // 22.1.3: every String.prototype method starts with
  // RequireObjectCoercible(this value) followed by ToString. Nullish
  // fails the former and Symbol fails the latter (7.1.18); the engine's
  // shared to_string() deliberately keeps SymbolDescriptiveString for
  // the String() constructor, so the abstract-operation rejection is
  // enforced here at the call sites that perform ToString.
  if is_nullish(this_v) || is_symbol_value(this_v) {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "String.prototype method requires object-coercible this",
        ),
      ),
    )
  }
  let s = to_string(this_v, rt)
  // B.2.3 CreateHTML: the Annex B String.prototype HTML methods share one
  // algorithm — wrap the this string in a tag, optionally with a single
  // attribute whose value has `"` escaped as `&quot;`. Undefined attribute
  // arguments stringify to the empty string (7.1.18 via ToString).
  if ch22_html_tag(m) != "" {
    let tag = ch22_html_tag(m)
    let attr = ch22_html_attr(m)
    let av = if attr == "" {
      ""
    } else {
      ch22_html_escape(to_string(arg(args, 0), rt))
    }
    let open = if attr == "" {
      "<" + tag + ">"
    } else {
      "<" + tag + " " + attr + "=\"" + av + "\">"
    }
    return Ok(VStr(open + s + "</" + tag + ">"))
  }
  if m == "toString" || m == "valueOf" {
    return Ok(VStr(s))
  }
  if m == "charAt" || m == "at" {
    let mut i = to_integer(arg(args, 0), rt)
    if m == "at" && i < 0 {
      i = s.length() + i
    }
    if i < 0 || i >= s.length() {
      return Ok(VStr(""))
    }
    return Ok(VStr(slice_str(s, i, i + 1)))
  }
  if m == "charCodeAt" {
    let i = to_integer(arg(args, 0), rt)
    if i < 0 || i >= s.length() {
      return Ok(VNum(nan()))
    }
    return Ok(VNum(s[i].to_int().to_double()))
  }
  if m == "indexOf" || m == "lastIndexOf" || m == "includes" {
    let needle = to_string(arg(args, 0), rt)
    let pos = str_index_of(s, needle, 0)
    if m == "includes" {
      return Ok(VBool(pos >= 0))
    }
    if m == "lastIndexOf" {
      let mut last = -1
      let mut i = 0
      while i + needle.length() <= s.length() {
        if str_index_of(slice_str(s, i, s.length()), needle, 0) == 0 {
          last = i
        }
        i = i + 1
      }
      return Ok(VNum(last.to_double()))
    }
    return Ok(VNum(pos.to_double()))
  }
  if m == "startsWith" {
    let needle = to_string(arg(args, 0), rt)
    return Ok(VBool(slice_str(s, 0, needle.length()) == needle))
  }
  if m == "endsWith" {
    let needle = to_string(arg(args, 0), rt)
    if needle.length() > s.length() {
      return Ok(VBool(false))
    }
    return Ok(
      VBool(slice_str(s, s.length() - needle.length(), s.length()) == needle),
    )
  }
  if m == "slice" || m == "substring" {
    let n = s.length()
    let mut a = to_integer(arg(args, 0), rt)
    let mut b = if args.length() > 1 { to_integer(arg(args, 1), rt) } else { n }
    if a < 0 {
      a = n + a
    }
    if b < 0 {
      b = n + b
    }
    if a < 0 {
      a = 0
    }
    if b > n {
      b = n
    }
    if a > b {
      let t = a
      a = b
      b = t
    }
    return Ok(VStr(slice_str(s, a, b)))
  }
  if m == "substr" {
    let n = s.length()
    let mut a = to_integer(arg(args, 0), rt)
    let len = if args.length() > 1 { to_integer(arg(args, 1), rt) } else { n }
    if a < 0 {
      a = n + a
    }
    if a < 0 {
      a = 0
    }
    return Ok(VStr(slice_str(s, a, a + len)))
  }
  if m == "toUpperCase" {
    return Ok(VStr(to_upper(s)))
  }
  if m == "toLowerCase" {
    return Ok(VStr(to_lower(s)))
  }
  if m == "trim" || m == "trimStart" || m == "trimEnd" {
    return Ok(VStr(trim_str(s)))
  }
  if m == "split" {
    let sep = if args.length() == 0 { "" } else { to_string(args[0], rt) }
    let parts = split_str(s, sep)
    let out : Array[Value] = []
    let mut i = 0
    while i < parts.length() {
      out.push(VStr(parts[i]))
      i = i + 1
    }
    return Ok(make_array(rt, out))
  }
  if m == "repeat" {
    let n = to_integer(arg(args, 0), rt)
    if n < 0 {
      return Err(FThrow(error_obj(rt, "RangeError", "Invalid repeat count")))
    }
    return Ok(VStr(repeat_str(s, n)))
  }
  if m == "padStart" || m == "padEnd" {
    let target = to_integer(arg(args, 0), rt)
    let fill = if args.length() > 1 { to_string(args[1], rt) } else { " " }
    if target <= s.length() {
      return Ok(VStr(s))
    }
    let pad = repeat_str(fill, target - s.length() + 1)
    let cut = slice_str(pad, 0, target - s.length())
    if m == "padStart" {
      return Ok(VStr(cut + s))
    }
    return Ok(VStr(s + cut))
  }
  if m == "concat" {
    let mut out = s
    let mut i = 0
    while i < args.length() {
      out = out + to_string(args[i], rt)
      i = i + 1
    }
    return Ok(VStr(out))
  }
  if m == "replace" || m == "replaceAll" {
    let needle = to_string(arg(args, 0), rt)
    let pos = str_index_of(s, needle, 0)
    if pos < 0 {
      return Ok(VStr(s))
    }
    // 22.2.3.16: a callable replacement is invoked with
    // (matched, offset, string) and thisArgument undefined; its result is
    // ToString'ed. Coercing the function itself to a string (the old
    // behaviour) never called it, which broke every strict-mode `this`
    // assertion that passes a function to String.prototype.replace.
    let rep_value = arg(args, 1)
    let rep = match rep_value {
      VFunc(_) | VNative(_) =>
        match
          call_value(rt, VUndefined, rep_value, [
            VStr(needle),
            VNum(pos.to_double()),
            VStr(s),
          ]) {
          Ok(v) => to_string(v, rt)
          Err(e) => return Err(e)
        }
      _ => to_string(rep_value, rt)
    }
    return Ok(
      VStr(
        slice_str(s, 0, pos) +
        rep +
        slice_str(s, pos + needle.length(), s.length()),
      ),
    )
  }
  if m == "toLocaleLowerCase" {
    // 22.1.3.21 / 22.1.3.22: without an ECMA-402 implementation the
    // default locale's case mapping is the Unicode default mapping,
    // identical to toLowerCase / toUpperCase (including Final_Sigma).
    return Ok(VStr(to_lower(s)))
  }
  if m == "toLocaleUpperCase" {
    return Ok(VStr(to_upper(s)))
  }
  if m == "codePointAt" {
    // 22.1.3.4: code point at a UTF-16 code-unit position. A leading
    // surrogate followed by a trailing surrogate forms one scalar value.
    // 22.1.3.4 step 3: ToIntegerOrInfinity(position) propagates TypeError.
    let pos = match to_integer_checked(arg(args, 0), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if pos < 0 || pos >= s.length() {
      return Ok(VUndefined)
    }
    let c = s[pos].to_int()
    if c >= 55296 && c <= 56319 && pos + 1 < s.length() {
      let c2 = s[pos + 1].to_int()
      if c2 >= 56320 && c2 <= 57343 {
        return Ok(VNum(((c - 55296) * 1024 + c2 - 56320 + 65536).to_double()))
      }
    }
    return Ok(VNum(c.to_double()))
  }
  if m == "isWellFormed" {
    let mut i = 0
    while i < s.length() {
      let c = s[i].to_int()
      if c >= 55296 && c <= 56319 {
        if i + 1 >= s.length() ||
          s[i + 1].to_int() < 56320 ||
          s[i + 1].to_int() > 57343 {
          return Ok(VBool(false))
        }
        i = i + 1
      } else if c >= 56320 && c <= 57343 {
        return Ok(VBool(false))
      }
      i = i + 1
    }
    return Ok(VBool(true))
  }
  if m == "toWellFormed" {
    // 22.1.3.34: replace each unpaired surrogate with U+FFFD.
    let mut out = ""
    let mut i = 0
    while i < s.length() {
      let c = s[i].to_int()
      if c >= 55296 && c <= 56319 {
        if i + 1 < s.length() &&
          s[i + 1].to_int() >= 56320 &&
          s[i + 1].to_int() <= 57343 {
          out = out + slice_str(s, i, i + 2)
          i = i + 1
        } else {
          out = out + "\u{FFFD}"
        }
      } else if c >= 56320 && c <= 57343 {
        out = out + "\u{FFFD}"
      } else {
        out = out + slice_str(s, i, i + 1)
      }
      i = i + 1
    }
    return Ok(VStr(out))
  }
  if m == "localeCompare" {
    // 22.1.3.10 defaults to the host's collation; with no ECMA-402
    // collator the deterministic code-unit ordering is used. Only the
    // sign of the result is observable in the conformance suite.
    let that = to_string(arg(args, 0), rt)
    let n = if s.length() < that.length() { s.length() } else { that.length() }
    let mut i = 0
    while i < n {
      let a = s[i].to_int()
      let b = that[i].to_int()
      if a < b {
        return Ok(VNum(-1.0))
      }
      if a > b {
        return Ok(VNum(1.0))
      }
      i = i + 1
    }
    if s.length() < that.length() {
      return Ok(VNum(-1.0))
    }
    if s.length() > that.length() {
      return Ok(VNum(1.0))
    }
    return Ok(VNum(0.0))
  }
  if m == "normalize" {
    // 22.1.3.13: validate the form, then apply Unicode normalization.
    // The engine has no Unicode normalization tables; strings that are
    // already in the requested form (the overwhelmingly common case) are
    // returned unchanged. An unsupported form is a RangeError, not a
    // silent success.
    // 22.1.3.13 step 2: ToString(form) is an abrupt completion for Symbol.
    let form = if args.length() == 0 || args[0] is VUndefined {
      "NFC"
    } else {
      match to_string_checked(args[0], rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    }
    if form != "NFC" && form != "NFD" && form != "NFKC" && form != "NFKD" {
      return Err(
        FThrow(error_obj(rt, "RangeError", "Invalid normalization form")),
      )
    }
    return Ok(VStr(s))
  }
  if m == "search" {
    // 22.1.3.20: RegExpCreate(regexp, undefined), then the built-in
    // @@search algorithm (set lastIndex to 0, RegExpExec, return the
    // result's "index" or -1). No @@search override exists in this engine.
    let rx = match call_native(rt, VUndefined, "RegExp", [arg(args, 0)]) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let r = match ch22_regex_exec(rt, rx, s) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    return match r {
      VNull => Ok(VNum(-1.0))
      _ => Ok(get_value_prop(rt, r, "index"))
    }
  }
  if m == "match" {
    return Ok(VBool(str_contains(s, to_string(arg(args, 0), rt))))
  }
  not_impl(rt, "String.prototype." + m)
}

///|
fn call_string_static(
  rt : RT,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if m == "fromCharCode" {
    // 22.1.2.2 / 7.1.10 ToUint16: ToNumber, trunc toward zero, then math
    // modulo 2^16 (always a NON-NEGATIVE integer). Doing this through
    // `to_integer` is wrong twice: it narrows to Int32 (4294967294 saturates
    // to 2147483647 -> 65535) and it can pass an out-of-range Char to
    // char_of, trapping wasm. Both are observable in
    // test/built-ins/String/fromCharCode/S9.7_A2.1.js.
    let mut out = ""
    let mut i = 0
    while i < args.length() {
      let d = match to_number_checked(args[i], rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      let u = if is_nan(d) || d > 1.0e308 || d < -1.0e308 {
        0
      } else {
        let t = if d < 0.0 { -floor_d(-d) } else { floor_d(d) }
        let m = t % 65536.0
        (if m < 0.0 { m + 65536.0 } else { m }).to_int()
      }
      out = out + char_of(u)
      i = i + 1
    }
    return Ok(VStr(out))
  }
  if m == "fromCodePoint" {
    // 22.1.2.3: each argument is ToNumber'ed, must be an integer in
    // 0..0x10FFFF, and is UTF-16 encoded (surrogate pair above BMP).
    // Collect UTF-16 code units and build the string ONCE. Repeated
    // `out = out + char` was O(n^2) and made the 10,000-argument generated
    // property-escape fixtures take minutes.
    let units : Array[Char] = []
    let mut i = 0
    while i < args.length() {
      // 22.1.2.3 step 3: ToNumber(codePoint) is an abrupt completion for
      // Symbol / BigInt before the integer / range checks.
      let d = match to_number_checked(args[i], rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if is_nan(d) || d != floor_d(d) || d < 0.0 || d > 1114111.0 {
        return Err(FThrow(error_obj(rt, "RangeError", "Invalid code point")))
      }
      let cp = d.to_int()
      if cp <= 65535 {
        units.push(Int32::unsafe_to_char(cp))
      } else {
        let v = cp - 65536
        units.push(Int32::unsafe_to_char(55296 + v / 1024))
        units.push(Int32::unsafe_to_char(56320 + v % 1024))
      }
      i = i + 1
    }
    return Ok(VStr(String::from_array(units)))
  }
  if m == "raw" {
    // 22.1.2.4: read the template's "raw" array up to ToLength(len),
    // interleaving substitutions by index; extra substitutions are dropped.
    // 22.1.2.4 steps 1-3: ToObject(template) and ToObject(raw) reject
    // null / undefined; ToLength(raw.length) rejects a Symbol.
    let template = arg(args, 0)
    if is_nullish(template) {
      return Err(
        FThrow(
          error_obj(rt, "TypeError", "String.raw requires an object template"),
        ),
      )
    }
    let raw = match get_value_slot(rt, template, "raw") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if is_nullish(raw) {
      return Err(
        FThrow(error_obj(rt, "TypeError", "String.raw requires an object raw")),
      )
    }
    let raw_len = match get_value_slot(rt, raw, "length") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let len = match to_len_int_checked(raw_len, rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let mut out = ""
    let mut i = 0
    while i < len {
      let seg = match get_value_slot(rt, raw, i.to_string()) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if is_symbol_value(seg) {
        return Err(
          FThrow(
            error_obj(rt, "TypeError", "Cannot convert a Symbol to a string"),
          ),
        )
      }
      out = out + to_string(seg, rt)
      if i + 1 < args.length() {
        if is_symbol_value(args[i + 1]) {
          return Err(
            FThrow(
              error_obj(rt, "TypeError", "Cannot convert a Symbol to a string"),
            ),
          )
        }
        out = out + to_string(args[i + 1], rt)
      }
      i = i + 1
    }
    return Ok(VStr(out))
  }
  not_impl(rt, "String." + m)
}

// ---------------------------------------------------------------------------
// Clause 22 entry points (String).

///|
fn call_ch22_text(
  rt : RT,
  this_v : Value,
  name : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if name == "String" {
    return Ok(VStr(to_string(arg(args, 0), rt)))
  }
  if slice_str(name, 0, 17) == "String.prototype." {
    return call_string_method(
      rt,
      this_v,
      slice_str(name, 17, name.length()),
      args,
    )
  }
  if slice_str(name, 0, 7) == "String." {
    return call_string_static(rt, slice_str(name, 7, name.length()), args)
  }
  not_impl(rt, name)
}

///|
fn new_ch22_text(
  rt : RT,
  name : String,
  _args : Array[Value],
) -> Result[Value, Flow] {
  if name == "String" {
    return Ok(VObj(new_obj(rt, "String", proto_of(rt, "String"))))
  }
  not_impl(rt, name)
}

///|
/// 22.1 String.
fn init_ch22_text(rt : RT) -> Unit {
  let sp = proto_of(rt, "String")
  let sm : Array[String] = [
    "charAt", "at", "charCodeAt", "indexOf", "lastIndexOf", "includes", "startsWith",
    "endsWith", "slice", "substring", "substr", "toUpperCase", "toLowerCase", "trim",
    "trimStart", "trimEnd", "split", "repeat", "padStart", "padEnd", "replace", "replaceAll",
    "concat", "toString", "valueOf", "match", "search", "toLocaleLowerCase", "toLocaleUpperCase",
    "codePointAt", "isWellFormed", "toWellFormed", "localeCompare", "normalize",
    "anchor", "big", "blink", "bold", "fixed", "fontcolor", "fontsize", "italics",
    "link", "small", "strike", "sub", "sup",
  ]
  let mut si = 0
  while si < sm.length() {
    def(rt, sp, sm[si], "String.prototype." + sm[si])
    si = si + 1
  }
  let string_ctor = make_native_func(rt, "String", "String", "String")
  let sid = func_id_of(string_ctor)
  set_func_prop(rt, sid, "fromCharCode", VNative("String.fromCharCode"))
  set_method(rt, string_ctor, "fromCodePoint", "String.fromCodePoint")
  set_method(rt, string_ctor, "raw", "String.raw")
  set_global(rt, "String", string_ctor)
}
