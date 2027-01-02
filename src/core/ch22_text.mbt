///|
/// SpecialCasing.txt Turkish (tr/az), After_I / BeforeDot conditions.
/// A U+0307 is dropped when the preceding character, after skipping
/// combining-class-220 marks (U+0323, U+101FD), is an ASCII "I"; that I
/// then lowercases to plain "i" instead of dotless i.
fn ch22_tr_lower(s : String) -> String {
  let n = s.length()
  let dotted : Array[Bool] = []
  let drop : Array[Bool] = []
  let mut di = 0
  while di < n {
    dotted.push(false)
    drop.push(false)
    di = di + 1
  }
  let mut i = 0
  while i < n {
    if s[i].to_int() == 775 {
      let mut k = i - 1
      let mut found = -1
      while k >= 0 {
        let q = s[k].to_int()
        if q == 803 {
          k = k - 1
          continue
        }
        if q == 56829 && k >= 1 && s[k - 1].to_int() == 55296 {
          k = k - 2
          continue
        }
        if q == 73 {
          found = k
        }
        k = -1
      }
      if found >= 0 {
        dotted[found] = true
        drop[i] = true
      }
    }
    i = i + 1
  }
  let mut out = ""
  let mut j = 0
  while j < n {
    let c = s[j].to_int()
    if drop[j] {
      ()
    } else if c == 73 {
      out = out + char_of(if dotted[j] { 105 } else { 305 })
    } else if c == 304 {
      out = out + char_of(105)
    } else {
      out = out + to_lower(slice_str(s, j, j + 1))
    }
    j = j + 1
  }
  out
}

///|
/// SpecialCasing.txt Turkish (tr/az) uppercase mapping.
fn ch22_tr_upper(s : String) -> String {
  let mut out = ""
  let mut i = 0
  while i < s.length() {
    let c = s[i].to_int()
    if c == 105 {
      out = out + char_of(304)
    } else if c == 305 {
      out = out + char_of(73)
    } else {
      out = out + to_upper(slice_str(s, i, i + 1))
    }
    i = i + 1
  }
  out
}

///|
///|
fn ch22_soft_dotted(cp : Int32) -> Bool {
  let pts : Array[Int32] = [105, 106, 303, 585, 616, 669, 690, 1011, 1110, 1112, 7522, 7574, 7588, 7592, 7725, 7883, 8305, 8520, 8521, 11388, 119842, 119843, 119894, 119895, 119946, 119947, 119998, 119999, 120050, 120051, 120102, 120103, 120154, 120155, 120206, 120207, 120258, 120259, 120310, 120311, 120362, 120363, 120414, 120415, 120466, 120467]
  let mut i = 0
  while i < pts.length() {
    if pts[i] == cp {
      return true
    }
    i = i + 1
  }
  false
}

///|
/// SpecialCasing.txt Lithuanian: U+0307 is dropped when the last
/// non-combining-class-220 character before it has Soft_Dotted=Yes.
fn ch22_lt_remove_dot(s : String) -> String {
  let mut out = ""
  let mut i = 0
  while i < s.length() {
    let c = s[i].to_int()
    if c == 775 {
      // Walk back over combining-class-220 marks (U+0323, U+101FD).
      let mut k = out.length()
      let mut found = false
      while k > 0 {
        let q = out[k - 1].to_int()
        if q == 803 {
          k = k - 1
          continue
        }
        if q == 56829 && k >= 2 && out[k - 2].to_int() == 55296 {
          k = k - 2
          continue
        }
        let cp = if q >= 56320 && q <= 57343 && k >= 2 {
          let h = out[k - 2].to_int()
          if h >= 55296 && h <= 56319 {
            (h - 55296) * 1024 + (q - 56320) + 65536
          } else {
            q
          }
        } else {
          q
        }
        found = ch22_soft_dotted(cp)
        k = 0
      }
      if found {
        i = i + 1
        continue
      }
    }
    out = out + slice_str(s, i, i + 1)
    i = i + 1
  }
  out
}

///|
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
    // 22.1.3.32 step 2: `Let S be ? ToString(O)` — an abrupt completion
    // from ToPrimitive(string) MUST propagate (this-val-to-str-err.js).
    // Every other String.prototype method below uses this checked channel;
    // the plain to_string projection here swallowed the thrown error.
    let sv = match to_string_checked(this_v, rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(iter_string_code_points(rt, sv))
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
  // 22.1.3.28 / 22.1.3.33: toString / valueOf accept ONLY a string
  // primitive or a String exotic object. Handling them BEFORE ToString(O)
  // is essential: ToPrimitive(string) calls this very method as its
  // "toString" step, so any object whose toString is String.prototype.toString
  // would otherwise recurse forever. Here the StringData slot is read
  // directly, which is also the spec's [[StringData]] behaviour.
  if m == "toString" || m == "valueOf" {
    // 22.1.3: %String.prototype% IS a String exotic object with
    // [[StringData]] = "". jillclimb bootstrap installs it as
    // ObjectKind::String(self.empty). Our prototype is created by
    // new_obj(rt, "String", op) with an EMPTY elems store, so the
    // generic [[StringData]] read below would reject it.
    match this_v {
      VObj(id) => if id == proto_of(rt, "String") { return Ok(VStr("")) }
      _ => ()
    }
    match this_v {
      VStr(t) => return Ok(VStr(t))
      VObj(id) =>
        if id >= 0 &&
          id < rt.objs.length() &&
          rt.objs[id].kind == "String" &&
          rt.objs[id].elems.length() > 0 {
          return Ok(VStr(to_string(rt.objs[id].elems[0], rt)))
        }
      _ => ()
    }
    return Err(
      FThrow(
        error_obj(
          rt,
          "TypeError",
          "String.prototype." + m + " requires a String",
        ),
      ),
    )
  }
  // 22.1.3: ToString(O) is an abrupt completion for a Symbol-valued
  // primitive or an object whose ToPrimitive(string) throws. The checked
  // channel is the single entry for every method below.
  // 22.1.3.17 / 22.1.3.19: ToString(O) is step 5, AFTER the IsRegExp /
  // flags / GetMethod(@@replace) protocol. The shared entry below would
  // stringify a poisoned `this` first (searchValue-flags-no-g-throws.js
  // asserts poisoned === 0) and hand the custom @@replace a String
  // instead of the original object (searchValue-replacer-call.js).
  if m == "replace" || m == "replaceAll" {
    return sp_replace(rt, this_v, args, m == "replaceAll")
  }
  // 22.1.3.x: match / split / search reach the @@ protocol BEFORE
  // ToString(O), exactly as sp_replace already does. Hand the ORIGINAL
  // receiver so a poisoned toString is not observable on the custom path.
  if m == "split" {
    return sp_split(rt, this_v, args)
  }
  if m == "match" {
    return sp_match(rt, this_v, args)
  }
  if m == "search" {
    return sp_search(rt, this_v, args)
  }
  let s = match to_string_checked(this_v, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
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
      let raw = match sp_arg_string(rt, args, 0) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      ch22_html_escape(raw)
    }
    let open = if attr == "" {
      "<" + tag + ">"
    } else {
      "<" + tag + " " + attr + "=\"" + av + "\">"
    }
    return Ok(VStr(open + s + "</" + tag + ">"))
  }
  if m == "charAt" || m == "at" {
    let mut i = match sp_integer_checked(arg(args, 0), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if m == "at" && i < 0 {
      i = s.length() + i
    }
    if i < 0 || i >= s.length() {
      // 22.1.3.1 step 6: at returns undefined out of range, while
      // charAt returns the empty string.
      if m == "at" {
        return Ok(VUndefined)
      }
      return Ok(VStr(""))
    }
    return Ok(VStr(slice_str(s, i, i + 1)))
  }
  if m == "charCodeAt" {
    let i = match sp_integer_checked(arg(args, 0), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if i < 0 || i >= s.length() {
      return Ok(VNum(nan()))
    }
    return Ok(VNum(s[i].to_int().to_double()))
  }
  if m == "indexOf" || m == "lastIndexOf" || m == "includes" {
    // 22.1.3.7: IsRegExp(searchString) precedes ToString(searchString)
    // and ToIntegerOrInfinity(position); @@match is observable.
    if m == "includes" {
      let isre = match sp_is_reg_exp(rt, arg(args, 0)) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if isre {
        return Err(
          FThrow(
            error_obj(rt, "TypeError", "includes does not accept a RegExp"),
          ),
        )
      }
    }
    let needle = match sp_arg_string(rt, args, 0) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let posv = arg(args, 1)
    // 22.1.3.9 step 5: ToNumber(position) NaN -> +∞ for lastIndexOf,
    // the OPPOSITE of indexOf (NaN -> +0). jillclimb
    // string_builtin::Search uses `i64::MAX` for
    // `Search::LastIndexOf && number.is_nan()`, after ONE ToNumber.
    // sp_int_or_inf_checked folds NaN to 0.0 (see
    // ch22_string_methods.mbt), so `is_nan(d)` could never fire there
    // and `lastIndexOf(null)` lost the old undefined -> s.length()
    // special case (BS new-reds: S15.5.4.8_A1_T5.js got -1 instead of
    // 11). to_number_checked is the same ONE ToNumber call but keeps
    // NaN alive; sp_clamp_bound then truncates for the non-NaN case.
    let start = if m == "lastIndexOf" {
      let d = match to_number_checked(posv, rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if is_nan(d) {
        s.length()
      } else {
        sp_clamp_bound(d, s.length())
      }
    } else {
      match sp_position(rt, posv, s.length()) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    }
    if m == "includes" {
      return Ok(VBool(str_index_of(s, needle, start) >= 0))
    }
    if m == "lastIndexOf" {
      let lim = if start > s.length() - needle.length() {
        s.length() - needle.length()
      } else {
        start
      }
      let mut i = lim
      while i >= 0 {
        if str_index_of(s, needle, i) == i {
          return Ok(VNum(i.to_double()))
        }
        i = i - 1
      }
      return Ok(VNum(-1.0))
    }
    return Ok(VNum(str_index_of(s, needle, start).to_double()))
  }
  if m == "startsWith" || m == "endsWith" {
    // 22.1.3.x: IsRegExp(searchString) is checked before ToString and
    // before ToIntegerOrInfinity(position).
    let isre = match sp_is_reg_exp(rt, arg(args, 0)) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if isre {
      return Err(
        FThrow(error_obj(rt, "TypeError", m + " does not accept a RegExp")),
      )
    }
    let needle = match sp_arg_string(rt, args, 0) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let pos = match sp_position(rt, arg(args, 1), s.length()) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if m == "startsWith" {
      if pos + needle.length() > s.length() {
        return Ok(VBool(false))
      }
      return Ok(VBool(slice_str(s, pos, pos + needle.length()) == needle))
    }
    let end = if arg(args, 1) is VUndefined { s.length() } else { pos }
    if end < needle.length() {
      return Ok(VBool(false))
    }
    return Ok(VBool(slice_str(s, end - needle.length(), end) == needle))
  }
  if m == "slice" || m == "substring" {
    // 22.1.3.20 / 22.1.3.23: ToIntegerOrInfinity KEEPS ±Infinity, and
    // "If end is undefined, let intEnd be len" checks the VALUE, not
    // args.length(). to_integer_checked folded ±Infinity to 0, so
    // substring(NaN, Infinity), substring(Infinity, NaN) and the whole
    // S15.5.4.15_* family (explicit undefined end) were all wrong.
    // slice counts negative bounds from the end; substring clamps both
    // ends to [0, len] FIRST and only then swaps.
    let n = s.length()
    let nd = n.to_double()
    let da = match sp_int_or_inf_checked(arg(args, 0), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let db = if arg(args, 1) is VUndefined {
      nd
    } else {
      match sp_int_or_inf_checked(arg(args, 1), rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    }
    let mut lo = 0
    let mut hi = 0
    if m == "slice" {
      let from = if da < 0.0 { nd + da } else { da }
      let to = if db < 0.0 { nd + db } else { db }
      lo = sp_clamp_bound(from, n)
      hi = sp_clamp_bound(to, n)
    } else {
      let a = sp_clamp_bound(da, n)
      let b = sp_clamp_bound(db, n)
      if a > b {
        lo = b
        hi = a
      } else {
        lo = a
        hi = b
      }
    }
    return Ok(VStr(slice_str(s, lo, hi)))
  }
  if m == "substr" {
    let n = s.length()
    let nd = n.to_double()
    // B.2.2.1: both bounds go through ? ToIntegerOrInfinity, which must
    // KEEP ±Infinity (sp_integer_checked folds |d|>1e308 to 0).
    let da = match sp_int_or_inf_checked(arg(args, 0), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    // step 4: an explicit `undefined` length is +∞, exactly like an
    // absent one; only coerce it when it is NOT undefined.
    let dl = if args.length() > 1 && (arg(args, 1) is VUndefined) == false {
      match sp_int_or_inf_checked(arg(args, 1), rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    } else {
      inf()
    }
    // 7.1.5 truncates toward zero BEFORE the sign branch: -0.5 -> -0,
    // which is NOT < 0. floor/ceil on an infinity is avoided.
    let dat = if da == inf() || da == 0.0 - inf() {
      da
    } else if da < 0.0 {
      ceil_d(da)
    } else {
      floor_d(da)
    }
    let dlt = if dl == inf() || dl == 0.0 - inf() {
      dl
    } else if dl < 0.0 {
      ceil_d(dl)
    } else {
      floor_d(dl)
    }
    // step 5: -inf/<0 -> max(size+intStart,0); else min(intStart,size).
    let start = if dat < 0.0 {
      sp_clamp_bound(nd + dat, n)
    } else {
      sp_clamp_bound(dat, n)
    }
    // step 6/7: intLength=min(max(intLength,0),size), then
    // intEnd=min(intStart+intLength,size).
    let length = sp_clamp_bound(dlt, n)
    let int_end = sp_clamp_bound(start.to_double() + length.to_double(), n)
    return Ok(VStr(slice_str(s, start, int_end)))
  }
  if m == "toUpperCase" {
    return Ok(VStr(to_upper(s)))
  }
  if m == "toLowerCase" {
    return Ok(VStr(to_lower(s)))
  }
  if m == "trim" || m == "trimStart" || m == "trimEnd" {
    return Ok(VStr(sp_trim(s, m)))
  }
  if m == "repeat" {
    // 21.1.3.13: count goes through ? ToIntegerOrInfinity, which must
    // KEEP ±Infinity. sp_integer_checked is the ToIndex-style projection
    // that folds them to 0, so ''.repeat(Infinity) used to return "".
    let d = match sp_int_or_inf_checked(arg(args, 0), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    // 7.1.5 truncates toward zero BEFORE the sign branch: -0.5 -> -0 is
    // NOT < 0. floor/ceil on an infinity is avoided.
    let dt = if d == inf() || d == 0.0 - inf() {
      d
    } else if d < 0.0 {
      ceil_d(d)
    } else {
      floor_d(d)
    }
    // step 4 / step 5: negative or +infinity is a RangeError.
    if dt < 0.0 || dt == inf() {
      return Err(FThrow(error_obj(rt, "RangeError", "Invalid repeat count")))
    }
    // An empty S or a zero count yields "" without materializing T.
    if s.length() == 0 || dt == 0.0 {
      return Ok(VStr(""))
    }
    let total = dt * s.length().to_double()
    if total > 9007199254740991.0 {
      return Err(FThrow(error_obj(rt, "RangeError", "Invalid string length")))
    }
    // dt is finite and dt * len <= 2^53-1; len >= 1 so dt <= 2^53-1,
    // but repeat_str takes Int32, so clamp to the engine's string cap.
    let cap = 2147483647.0
    if dt > cap {
      return Err(FThrow(error_obj(rt, "RangeError", "Invalid string length")))
    }
    return Ok(VStr(repeat_str(s, dt.to_int())))
  }
  if m == "padStart" || m == "padEnd" {
    let target = match sp_integer_checked(arg(args, 0), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    // 22.1.3.x: an omitted OR explicitly undefined fillString defaults
    // to " ". arg() pads missing arguments with VUndefined, so a length
    // check alone is not enough (fill-string-omitted.js).
    let fill = if arg(args, 1) is VUndefined {
      " "
    } else {
      match sp_arg_string(rt, args, 1) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    }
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
      let part = match sp_arg_string(rt, args, i) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      out = out + part
      i = i + 1
    }
    return Ok(VStr(out))
  }
  let mut loc_lang = ""
  if m == "toLocaleLowerCase" || m == "toLocaleUpperCase" {
    // ECMA-402: CanonicalizeLocaleList validates EVERY requested locale
    // (IsStructurallyValidLanguageTag), even when the host has no
    // locale-dependent case mappings beyond the default.
    let ltags = match intl_locale_list(rt, arg(args, 0)) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let mut li = 0
    while li < ltags.length() {
      let _ = match intl_tag_canon_checked(rt, ltags[li]) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      li = li + 1
    }
    if ltags.length() > 0 && ltags[0].length() >= 2 {
      loc_lang = to_lower(slice_str(ltags[0], 0, 2))
    }
  }
  if m == "toLocaleLowerCase" {
    // 22.1.3.21 / 22.1.3.22: without an ECMA-402 implementation the
    // default locale's case mapping is the Unicode default mapping,
    // identical to toLowerCase / toUpperCase (including Final_Sigma).
    if loc_lang == "tr" || loc_lang == "az" {
      return Ok(VStr(ch22_tr_lower(s)))
    }
    return Ok(VStr(to_lower(s)))
  }
  if m == "toLocaleUpperCase" {
    if loc_lang == "tr" || loc_lang == "az" {
      return Ok(VStr(ch22_tr_upper(s)))
    }
    if loc_lang == "lt" {
      return Ok(VStr(to_upper(ch22_lt_remove_dot(s))))
    }
    return Ok(VStr(to_upper(s)))
  }
  if m == "codePointAt" {
    // 22.1.3.4: code point at a UTF-16 code-unit position. A leading
    // surrogate followed by a trailing surrogate forms one scalar value.
    // 22.1.3.4 step 3: ToIntegerOrInfinity(position) propagates TypeError.
    // 22.1.3.4 step 4: ToIntegerOrInfinity must keep ±Infinity alive.
    // to_integer_checked folds |d|>1e308 to 0 (ToIndex callers), which
    // made codePointAt(Infinity) return the code point at index 0.
    let d = match sp_int_or_inf_checked(arg(args, 0), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if d < 0.0 || d >= s.length().to_double() {
      return Ok(VUndefined)
    }
    let pos = d.to_int()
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
    let that = match sp_arg_string(rt, args, 0) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    // 15.5.4.9_CE: canonical-equivalent strings MUST compare equal.
    // With no ECMA-402 collator the deterministic NFD code-point
    // ordering is used; only the sign is observable.
    let s = ch22_norm_collate_key(s)
    let that = ch22_norm_collate_key(that)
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
    // 22.1.3.13: validate the form, then apply Unicode normalization
    // (UAX #15) via the self-contained UCD tables in ch22_unicode_norm.mbt.
    // An unsupported form is a RangeError, not a silent success.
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
    let compat = form == "NFKC" || form == "NFKD"
    let compose = form == "NFC" || form == "NFKC"
    return Ok(VStr(ch22_nf_normalize(s, compat, compose)))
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
      let seg_s = match to_string_checked(seg, rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      out = out + seg_s
      // 22.1.2.4 step 8.d: nextIndex + 1 == literalSegments returns the
      // accumulated string, so an EXTRA substitution is never observed.
      if i + 1 < len && i + 1 < args.length() {
        if is_symbol_value(args[i + 1]) {
          return Err(
            FThrow(
              error_obj(rt, "TypeError", "Cannot convert a Symbol to a string"),
            ),
          )
        }
        let sub_s = match to_string_checked(args[i + 1], rt) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        out = out + sub_s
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
    // 22.1.1.1 step 1: If value is not present, let s be "".
    // arg(args,0) returns VUndefined for an empty argument list, so
    // to_string_checked would yield "undefined" (S15.5.1.1_A2_T1.js).
    if args.length() == 0 {
      return Ok(VStr(""))
    }
    // 22.1.1.1: ToString(value) = 7.1.17 ToPrimitive(input, string).
    // Align with new_ch22_text's `new String(value)` path, which already
    // uses to_string_checked. Going through to_string(VObj) directly
    // skipped @@toPrimitive / toString / valueOf entirely
    // (S15.3.4.2_A16.js: String({toString: F.p.toString}) must throw).
    let v = arg(args, 0)
    // 22.1.1.1 step 2.a: without NewTarget, a Symbol argument returns
    // SymbolDescriptiveString instead of going through ToString
    // (ToString(Symbol) is a TypeError). to_string(VSymbol) already
    // renders exactly "Symbol(" + description + ")".
    if v is VSymbol(_) {
      return Ok(VStr(to_string(v, rt)))
    }
    return match to_string_checked(v, rt) {
      Ok(t) => Ok(VStr(t))
      Err(e) => Err(e)
    }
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
  args : Array[Value],
) -> Result[Value, Flow] {
  if name == "String" {
    // 22.1.1.1: String(value) with `new` creates a String exotic object
    // whose [[StringData]] is ToString(value) (or "" when absent). The
    // hidden primitive slot in elems[0] is the single source of truth for
    // both ToPrimitive(string) and the length/index exotic properties.
    let v = if args.length() == 0 {
      VStr("")
    } else {
      let x = match to_string_checked(args[0], rt) {
        Ok(t) => t
        Err(e) => return Err(e)
      }
      VStr(x)
    }
    return Ok(ch20_wrap_primitive(rt, v))
  }
  not_impl(rt, name)
}

///|
/// 22.1 String.
fn init_ch22_text(rt : RT) -> Unit {
  let sp = proto_of(rt, "String")
  // 22.1.3: %String.prototype% is a String exotic object whose
  // [[StringData]] is "", so it owns a non-writable, non-enumerable,
  // non-configurable `length` = 0.
  set_prop(rt, sp, "length", VNum(0.0))
  ch20_set_flags(rt, VObj(sp), "length", false, false, false)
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
  // Annex B B.2.3.8 / B.2.3.9: trimLeft / trimRight are the SAME function
  // objects as trimStart / trimEnd, so their intrinsic `name` fixture is
  // "trimStart" / "trimEnd" (intrinsic_attrs rows 464/465). Pointing at the
  // same VNative dispatch keeps identity and name/length projection exact.
  set_prop(rt, sp, "trimLeft", VNative("String.prototype.trimStart"))
  ch20_set_flags(rt, VObj(sp), "trimLeft", true, false, true)
  set_prop(rt, sp, "trimRight", VNative("String.prototype.trimEnd"))
  ch20_set_flags(rt, VObj(sp), "trimRight", true, false, true)
  let string_ctor = make_native_func(rt, "String", "String", "String")
  let sid = func_id_of(string_ctor)
  set_func_prop(rt, sid, "fromCharCode", VNative("String.fromCharCode"))
  set_method(rt, string_ctor, "fromCodePoint", "String.fromCodePoint")
  set_method(rt, string_ctor, "raw", "String.raw")
  set_global(rt, "String", string_ctor)
}

///|
/// 7.1.18 ToString(argument) with the abrupt channel, used by the
/// String.prototype methods whose arguments are stringified.
fn sp_arg_string(
  rt : RT,
  args : Array[Value],
  i : Int32,
) -> Result[String, Flow] {
  to_string_checked(arg(args, i), rt)
}
