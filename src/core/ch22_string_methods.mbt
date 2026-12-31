// ---------------------------------------------------------------------------
// Clause 22.1.3: String.prototype spec-algorithm layer.
//
// Design discipline (mirrors the reference engine's "one interpreter, checked
// helpers" rule): fast projections such as to_string / to_integer swallow
// user-observable abrupt completions, so every method's observable steps go
// through the checked abstract-operation entry points here. The symbol-method
// protocol (@@split / @@match / @@replace / @@search) resolves through one
// GetMethod boundary before any built-in branch is taken.

///|
/// 6.1.6.1 WhiteSpace + LineTerminator: TrimString's character set.
/// <USP> is the whole Unicode Space_Separator category (Zs), not just U+205F.
fn sp_trim_ws(c : Int32) -> Bool {
  c == 9 ||
  c == 11 ||
  c == 12 ||
  c == 32 ||
  c == 160 ||
  c == 65279 ||
  c == 10 ||
  c == 13 ||
  c == 8232 ||
  c == 8233 ||
  c == 5760 ||
  (c >= 8192 && c <= 8202) ||
  c == 8239 ||
  c == 8287 ||
  c == 12288
}

///|
/// 22.1.3.29 TrimString ( S, whereStart, whereEnd ).
fn sp_trim(s : String, mode : String) -> String {
  let mut a = 0
  let mut b = s.length()
  if mode != "trimEnd" {
    while a < b && sp_trim_ws(s[a].to_int()) {
      a = a + 1
    }
  }
  if mode != "trimStart" {
    while b > a && sp_trim_ws(s[b - 1].to_int()) {
      b = b - 1
    }
  }
  slice_str(s, a, b)
}

///|
/// 7.3.11 GetMethod through one ordinary [[Get]] boundary.
fn sp_get_method(rt : RT, v : Value, name : String) -> Result[Value, Flow] {
  let key = to_property_key(VSymbol(name), rt)
  let m = match get_prop_accessor(rt, v, key) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // 7.3.11 step 2: "If func is either undefined or null" is a TYPE
  // check. is_nullish() special-cases [[IsHTMLDDA]] for the loose-equality
  // / coalesce semantics; using it here made GetMethod discard a callable
  // IsHTMLDDA returned from @@match/@@search/@@replace/@@split getters.
  match m {
    VUndefined | VNull => return Ok(VUndefined)
    _ => ()
  }
  if is_callable(m) == false {
    return Err(FThrow(error_obj(rt, "TypeError", name + " is not callable")))
  }
  Ok(m)
}

///|
/// 7.2.8 IsRegExp: @@match is a Boolean-valued override; when @@match is
/// true the argument is a RegExp for String method purposes. When the symbol
/// is absent, fall back to the engine's internal RegExp brand.
fn sp_is_reg_exp(rt : RT, v : Value) -> Result[Bool, Flow] {
  // 7.2.8 step 1: If Type(argument) is not Object, return false.
  // Without this, RegExpCreate(1) inside String.prototype.match reached
  // Number.prototype[Symbol.match] and fired a throwing getter
  // (cstm-matcher-on-*-primitive.js).
  if ch27_is_object(v) == false {
    return Ok(false)
  }
  let key = to_property_key(VSymbol("Symbol.match"), rt)
  let m = match get_prop_accessor(rt, v, key) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if m is VUndefined {
    return Ok(ch22_is_regexp(rt, v))
  }
  // 7.2.8 step 2: when @@match is present, the result is
  // ToBoolean(matcher), NOT the inverse of IsCallable(matcher). The
  // built-in RegExp.prototype[Symbol.match] is a function (truthy), so
  // a RegExp must be reported as a RegExp here.
  Ok(to_boolean(m, rt))
}

///|
/// 7.1.7 ToUint32 with the 7.1.4 abrupt check (ToNumber on a Symbol or
/// BigInt primitive must propagate, not be swallowed by to_uint32).
fn sp_to_uint32_checked(v : Value, rt : RT) -> Result[Double, Flow] {
  let d = match to_number_checked(v, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if is_nan(d) || d == inf() || d == 0.0 - inf() || d == 0.0 {
    return Ok(0.0)
  }
  let i = if d < 0.0 { 0.0 - floor_d(0.0 - d) } else { floor_d(d) }
  Ok(mod_u(i, 4294967296.0))
}

///|
/// 22.1.3.x: position = ToIntegerOrInfinity, clamped to [0, len].
fn sp_position(rt : RT, v : Value, len : Int32) -> Result[Int32, Flow] {
  // 22.1.3.x: position = min(max(ToIntegerOrInfinity(pos), 0), len).
  // to_integer_checked folds |d|>1e308 (incl. ±Infinity) to 0 for ToIndex
  // callers, so `str.includes('!', Infinity)` used to start at 0 and
  // return true. sp_int_or_inf_checked keeps infinity alive and
  // sp_clamp_bound does the clamp with IEEE comparisons (+inf -> len,
  // -inf / NaN -> 0), exactly like the slice/substring family.
  let d = match sp_int_or_inf_checked(v, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  Ok(sp_clamp_bound(d, len))
}

///|
/// 7.1.5 ToIntegerOrInfinity with an abrupt channel, then clamp negatives to
/// zero (the String.prototype.slice/substring family). Infinity is clamped to
/// the string's length by the callers.
fn sp_integer_checked(v : Value, rt : RT) -> Result[Int32, Flow] {
  to_integer_checked(v, rt)
}

///|
/// 7.1.5 ToIntegerOrInfinity WITHOUT folding ±Infinity to zero
/// (to_integer_checked does that for ToIndex callers). String.prototype
/// slice/substring need the infinity to survive until the [0, len] clamp.
fn sp_int_or_inf_checked(v : Value, rt : RT) -> Result[Double, Flow] {
  let d = match to_number_checked(v, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if is_nan(d) {
    return Ok(0.0)
  }
  Ok(d)
}

///|
/// min(max(ToIntegerOrInfinity(d), 0), n). IEEE comparisons make
/// +Infinity -> n and -Infinity -> 0 fall out naturally; d.to_int()
/// is only reached for 0 < d < n so it can never overflow Int32.
fn sp_clamp_bound(d : Double, n : Int32) -> Int32 {
  if is_nan(d) || d <= 0.0 {
    0
  } else if d >= n.to_double() {
    n
  } else {
    d.to_int()
  }
}

///|
/// 22.2.6.x RegExp.prototype[@@split] reached as a checked helper when the
/// RegExp prototype has no @@split method registered yet. Iterates
/// RegExpExec on a sticky clone, preserving captures and the limit, then
/// restores the receiver's lastIndex.
/// 22.2.6.13 RegExp.prototype [ @@split ] ( string, limit ).
/// One algorithm layer shared by String.prototype.split's RegExp branch and
/// the RegExp.prototype[@@split] intrinsic. SpeciesConstructor, flags Get,
/// Construct, Set(lastIndex, q, true), RegExpExec and the result Get order
/// all go through the engine's checked abstract-operation channels.
fn sp_regexp_split(
  rt : RT,
  rx : Value,
  s : String,
  limit : Value,
) -> Result[Value, Flow] {
  let out : Array[Value] = []
  // 7.3.20: Get(rx,"constructor") → Get(C,@@species) → IsConstructor.
  // 7.3.20 defaultConstructor is the %RegExp% intrinsic itself, not the
  // result of calling it. The global environment holds the constructor.
  let default_ctor = rt.envs[0].vars["RegExp"]
  let c = match ab_species_constructor(rt, rx, default_ctor, "RegExp") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let flags_v = match get_prop_accessor(rt, rx, "flags") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let flags = match to_string_checked(flags_v, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let new_flags = if str_contains(flags, "y") { flags } else { flags + "y" }
  let splitter = match construct(rt, c, [rx, VStr(new_flags)]) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // 22.2.7.8 step 11: ToUint32(limit) happens AFTER the splitter is
  // constructed. A valueOf hook that calls re.compile() must not change
  // the pattern the already-built splitter uses
  // (toint32-limit-recompiles-source.js).
  let lim = match sp_limit(limit, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if lim == 0.0 {
    return Ok(make_array(rt, out))
  }
  let size = s.length()
  let unicode = str_contains(flags, "u") || str_contains(flags, "v")
  // 22.2.6.13 step 15: size 0 does ONE RegExpExec before appending S.
  if size == 0 {
    let z0 = match rs_exec(rt, splitter, s) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if (z0 is VNull) == false {
      return Ok(make_array(rt, out))
    }
    out.push(VStr(s))
    return Ok(make_array(rt, out))
  }
  let mut q = 0
  let mut p = 0
  while q < size {
    // step 17.a: Set(splitter, "lastIndex", q, true) — Throw is TRUE.
    match rs_set_last_index(rt, splitter, q) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    // step 17.b: RegExpExec is Get(exec) + Call, not a fast projection.
    let z = match rs_exec(rt, splitter, s) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if z is VNull {
      q = rs_advance(s, q, unicode)
      continue
    }
    let e_slot = match get_value_slot(rt, splitter, "lastIndex") {
      Ok(x) => x
      Err(f) => return Err(f)
    }
    let e_len = match to_len_int_checked(e_slot, rt) {
      Ok(x) => x
      Err(f) => return Err(f)
    }
    let end = if e_len > size { size } else { e_len }
    if end == p {
      q = rs_advance(s, q, unicode)
      continue
    }
    // 22.2.7.8 step 19.d.iii.1: T is the substring from p to q, where q
    // is the lastIndex value set on the splitter before RegExpExec.
    // Reading result.index here broke custom-exec results (split-trace.js).
    let t = if q > size { size } else { q }
    out.push(VStr(slice_str(s, p, t)))
    if out.length().to_double() == lim {
      return Ok(make_array(rt, out))
    }
    let zn = match rs_result_len(rt, z) {
      Ok(x) => x
      Err(f) => return Err(f)
    }
    let ncap = zn - 1
    let mut ci = 1
    while ci <= ncap {
      let ev = match rs_result_elem(rt, z, ci) {
        Ok(x) => x
        Err(f) => return Err(f)
      }
      out.push(ev)
      if out.length().to_double() == lim {
        return Ok(make_array(rt, out))
      }
      ci = ci + 1
    }
    q = end
    p = end
  }
  if out.length().to_double() < lim {
    out.push(VStr(slice_str(s, p, size)))
  }
  Ok(make_array(rt, out))
}

///|

///|
/// limit = 2^32−1 when undefined, otherwise ToUint32(limit).
fn sp_limit(limit : Value, rt : RT) -> Result[Double, Flow] {
  if limit is VUndefined {
    Ok(4294967295.0)
  } else {
    sp_to_uint32_checked(limit, rt)
  }
}

///|
/// 22.1.3.24 String.prototype.split ( separator, limit ).
/// Observable order: GetMethod(separator, @@split) → ToUint32(limit) →
/// ToString(separator) → SplitMatch. The @@split branch is the only entry for
/// custom splitters; the built-in string/RegExp branches are checked helpers.
fn sp_split(
  rt : RT,
  this_v : Value,
  args : Array[Value],
) -> Result[Value, Flow] {
  let separator = arg(args, 0)
  let limit = arg(args, 1)
  // 22.1.3.x step 2: only an Object separator gets the @@split lookup.
  let splitter = if ch27_is_object(separator) == false {
    VUndefined
  } else {
    match sp_get_method(rt, separator, "Symbol.split") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  }
  let custom = match splitter {
    VUndefined => false
    _ => true
  }
  if custom {
    // step 3: Call(splitter, separator, « O, limit ») — ORIGINAL receiver.
    return call_value(rt, separator, splitter, [this_v, limit])
  }
  // step 4: ? ToString(O), only after the whole @@split protocol.
  let s = match to_string_checked(this_v, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if ch22_is_regexp(rt, separator) {
    return sp_regexp_split(rt, separator, s, limit)
  }
  let lim = match sp_limit(limit, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let r = match to_string_checked(separator, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let out : Array[Value] = []
  if lim == 0.0 {
    return Ok(make_array(rt, out))
  }
  if separator is VUndefined {
    out.push(VStr(s))
    return Ok(make_array(rt, out))
  }
  let size = s.length()
  if r.length() == 0 {
    let mut i = 0
    while i < size && out.length().to_double() < lim {
      out.push(VStr(slice_str(s, i, i + 1)))
      i = i + 1
    }
    return Ok(make_array(rt, out))
  }
  let mut p = 0
  let mut q = 0
  while q <= size {
    if str_index_of(s, r, q) == q {
      if out.length().to_double() == lim {
        return Ok(make_array(rt, out))
      }
      out.push(VStr(slice_str(s, p, q)))
      q = q + r.length()
      p = q
    } else {
      q = q + 1
    }
  }
  if out.length().to_double() < lim {
    out.push(VStr(slice_str(s, p, size)))
  }
  Ok(make_array(rt, out))
}

///|
/// 22.1.3.x RegExpCreate: the base RegExp constructor is the single entry
/// for creating the built-in matcher when @@match/@@replace/@@search is
/// absent on the argument.
fn sp_regexp_create(rt : RT, pattern : Value) -> Result[Value, Flow] {
  call_native(rt, VUndefined, "RegExp", [pattern])
}

///|
/// 22.1.3.16 String.prototype.matchAll ( regexp ). The @@matchAll method
/// lookup is the SINGLE protocol boundary; an absent method goes through
/// RegExpCreate(regexp, "g") and re-reads @@matchAll on the new regexp.
fn sp_match_all(
  rt : RT,
  this_v : Value,
  args : Array[Value],
) -> Result[Value, Flow] {
  if is_nullish(this_v) {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "String.prototype.matchAll called on null or undefined",
        ),
      ),
    )
  }
  let sv = match to_string_checked(this_v, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let regexp = arg(args, 0)
  // 22.1.3.16 step 2: IsRegExp / Get(flags) / RequireObjectCoercible /
  // ToString(flags) contains "g" are ALL observed BEFORE GetMethod of
  // @@matchAll. A RegExp with a nullish or non-global flags value is a
  // TypeError even when a custom @@matchAll method is installed.
  if is_nullish(regexp) == false {
    let is_rx = match sp_is_reg_exp(rt, regexp) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if is_rx {
      let fl = match get_prop_accessor(rt, regexp, "flags") {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if is_nullish(fl) {
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "String.prototype.matchAll: flags is nullish",
            ),
          ),
        )
      }
      let fs = match to_string_checked(fl, rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if str_contains(fs, "g") == false {
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "String.prototype.matchAll requires a global RegExp",
            ),
          ),
        )
      }
    }
  }
  // 22.1.3.16 step 2: a non-Object regexp goes straight to
  // RegExpCreate(regexp, "g") — NO @@matchAll [[Get]] on the primitive's
  // prototype (cstm-matchall-on-bigint/string-primitive.js install a
  // throwing getter there). sp_match already has this exact guard.
  let m = if ch27_is_object(regexp) == false {
    VUndefined
  } else {
    match sp_get_method(rt, regexp, "Symbol.matchAll") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  }
  if (m is VUndefined) == false {
    return call_value(rt, regexp, m, [VStr(sv)])
  }
  let rx = match call_native(rt, VUndefined, "RegExp", [regexp, VStr("g")]) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let mm = match sp_get_method(rt, rx, "Symbol.matchAll") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  call_value(rt, rx, mm, [VStr(sv)])
}

///|
/// 22.1.3.?? String.prototype.match ( regexp ): GetMethod(@@match) is the
/// only protocol entry; an absent method falls back to the built-in @@match
/// algorithm on a freshly constructed RegExp.
fn sp_match(
  rt : RT,
  this_v : Value,
  args : Array[Value],
) -> Result[Value, Flow] {
  let regexp = arg(args, 0)
  // 22.1.3.x step 2: only an Object regexp gets the @@match lookup.
  let m = if ch27_is_object(regexp) == false {
    VUndefined
  } else {
    match sp_get_method(rt, regexp, "Symbol.match") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  }
  let custom = match m {
    VUndefined => false
    _ => true
  }
  if custom {
    return call_value(rt, regexp, m, [this_v])
  }
  // step 4: ? ToString(O), only after the @@match protocol.
  let s = match to_string_checked(this_v, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let rx = match sp_regexp_create(rt, regexp) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // 22.1.3.12 step 5.b: Invoke(rx, @@match, « S »). The Get on the
  // freshly created rx is observable — RegExp.prototype[@@match] may
  // be a user override (invoke-builtin-match.js).
  let mm = match sp_get_method(rt, rx, "Symbol.match") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  call_value(rt, rx, mm, [VStr(s)])
}

///|
/// 22.1.3.?? String.prototype.search ( regexp ).
fn sp_search(
  rt : RT,
  this_v : Value,
  args : Array[Value],
) -> Result[Value, Flow] {
  let regexp = arg(args, 0)
  // 22.1.3.x step 2: only an Object regexp gets the @@search lookup.
  let m = if ch27_is_object(regexp) == false {
    VUndefined
  } else {
    match sp_get_method(rt, regexp, "Symbol.search") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  }
  let custom = match m {
    VUndefined => false
    _ => true
  }
  if custom {
    return call_value(rt, regexp, m, [this_v])
  }
  // step 4: ? ToString(O), only after the @@search protocol.
  let s = match to_string_checked(this_v, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let rx = match sp_regexp_create(rt, regexp) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // 22.1.3.15 step 4.b: Invoke(rx, @@search, « S »).
  let sm = match sp_get_method(rt, rx, "Symbol.search") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  call_value(rt, rx, sm, [VStr(s)])
}

///|
/// 22.1.3.x String.prototype.replace / replaceAll. The @@replace protocol
/// is reached first; the string branch implements GetSubstitution and a
/// functional replacer through the same checked abstract operations.
fn sp_replace(
  rt : RT,
  this_v : Value,
  args : Array[Value],
  replace_all : Bool,
) -> Result[Value, Flow] {
  let search = arg(args, 0)
  let rep = arg(args, 1)
  // replaceAll with a RegExp searchValue requires the global flag BEFORE
  // GetMethod(@@replace) (22.1.3.?), observable through the flags getter.
  if replace_all {
    let isre = match sp_is_reg_exp(rt, search) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if isre {
      // RegExp.prototype.flags is an accessor; get_value_prop bypasses
      // getters, so a RegExp whose @@match forces the IsRegExp path here
      // used to read "undefined" as flags and wrongly reject replaceAll.
      let fv = match get_prop_accessor(rt, search, "flags") {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      let flags = match to_string_checked(fv, rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if str_contains(flags, "g") == false {
        return Err(
          FThrow(
            error_obj(rt, "TypeError", "replaceAll requires a global RegExp"),
          ),
        )
      }
    }
  }
  // 22.1.3.x step 2: If searchValue is not Object, skip the
  // @@replace protocol lookup entirely. Reading Number.prototype /
  // String.prototype [@@replace] on a primitive is not observable
  // (cstm-replace*-on-*-primitive.js, 16 cases), while an Object
  // searchValue still goes through GetMethod (cstm-replace-get-err.js).
  let m = if ch27_is_object(search) == false {
    VUndefined
  } else {
    match sp_get_method(rt, search, "Symbol.replace") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  }
  let custom = match m {
    VUndefined => false
    _ => true
  }
  if custom {
    // step 4: Call(replacer, searchValue, « O, replaceValue ») — the
    // ORIGINAL receiver, not its ToString result.
    return call_value(rt, search, m, [this_v, rep])
  }
  // step 5: ? ToString(O) — only now, after the whole @@replace protocol.
  let s = match to_string_checked(this_v, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let needle = match to_string_checked(search, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let functional = is_callable(rep)
  let template = if functional {
    ""
  } else {
    match to_string_checked(rep, rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  }
  let mut out = ""
  let mut next = 0
  let mut pos = str_index_of(s, needle, next)
  while pos >= 0 {
    out = out + slice_str(s, next, pos)
    let replacement = if functional {
      let rv = match
        call_value(rt, VUndefined, rep, [
          VStr(needle),
          VNum(pos.to_double()),
          VStr(s),
        ]) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      match to_string_checked(rv, rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    } else {
      // 22.1.3.17: no namedCaptures on the String path, so $<...>
      // stays literal, exactly as GetSubstitution specifies.
      match rs_get_substitution(rt, needle, s, pos, [], VUndefined, template) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    }
    out = out + replacement
    next = pos + needle.length()
    if replace_all == false {
      break
    }
    // 22.1.3.17: for an EMPTY searchString the next match position is
    // found from `next + advanceBy`, while nextSourcePosition stays at
    // `pos + 0`. Moving `next` forward first made the substring between
    // the two insertion points empty, dropping every original character
    // (searchValue-empty-string.js: "__________" instead of "_a_a_...").
    pos = if needle.length() == 0 {
      str_index_of(s, needle, next + 1)
    } else {
      str_index_of(s, needle, next)
    }
  }
  Ok(VStr(out + slice_str(s, next, s.length())))
}
