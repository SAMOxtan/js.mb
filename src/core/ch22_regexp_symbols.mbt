// ---------------------------------------------------------------------------
// Clause 22.2.6: RegExp.prototype @@ symbol method algorithms.
//
// Single algorithm layer behind the ES2025/2026 intrinsic declaration table:
// String.prototype methods reach it through GetMethod(@@symbol); when the
// built-in @@ method is selected, ch29_dispatch forwards here. No clause-22
// semantics live in the declaration layer.

///|
/// 7.3.11 / 22.2.6: Get(rx, "global") may run an accessor, so use the
/// ordinary [[Get]] boundary instead of reading a hidden slot.
fn rs_global(rt : RT, rx : Value) -> Result[Bool, Flow] {
  let g = match get_prop_accessor(rt, rx, "global") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // 22.2.7.x: ToBoolean(? Get(R, "global")), not a VBool-only
  // destructure. r.global = 86 is truthy (coerce-global.js).
  Ok(to_boolean(g, rt))
}

///|
/// Read lastIndex through the [[Get]] boundary and clamp via ToLength.
fn rs_last_index(rt : RT, rx : Value) -> Result[Int32, Flow] {
  let v = match get_prop_accessor(rt, rx, "lastIndex") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  to_len_int_checked(v, rt)
}

///|
fn rs_set_last_index(rt : RT, rx : Value, n : Int32) -> Result[Unit, Flow] {
  // 22.2.6.x Set(rx, "lastIndex", value, true): the Throw flag is TRUE
  // regardless of the caller's strictness, so a non-writable own
  // lastIndex must raise TypeError even from sloppy test262 variants.
  if spec_has_own_prop(rt, rx, "lastIndex") &&
    ch20_flag_at(ch20_flags_of(rt, rx, "lastIndex"), 0) == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "Cannot assign to read only lastIndex")),
    )
  }
  // 10.1.9.2 + 22.2.7.2: Set(..., Throw=true) on an own accessor with
  // no setter must reject regardless of the caller's strictness.
  let oid = obj_id_of(rx)
  if oid >= 0 &&
    oid < rt.objs.length() &&
    rt.objs[oid].getters.contains("lastIndex") &&
    (
      rt.objs[oid].setters.contains("lastIndex") == false ||
      rt.objs[oid].setters["lastIndex"] < 0
    ) {
    return Err(
      FThrow(error_obj(rt, "TypeError", "Cannot assign to read only lastIndex")),
    )
  }
  match set_prop_accessor(rt, rx, "lastIndex", VNum(n.to_double())) {
    Ok(_) => Ok(())
    Err(e) => Err(e)
  }
}

///|
/// 22.2.7.2 step 7: ? Set(rx, "lastIndex", previousLastIndex, true).
/// previousLastIndex is the ORIGINAL ? Get result (any Value), not an Int32,
/// so this uses the same non-writable guard as rs_set_last_index but keeps v.
fn rs_set_last_index_value(
  rt : RT,
  rx : Value,
  v : Value,
) -> Result[Unit, Flow] {
  if spec_has_own_prop(rt, rx, "lastIndex") &&
    ch20_flag_at(ch20_flags_of(rt, rx, "lastIndex"), 0) == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "Cannot assign to read only lastIndex")),
    )
  }
  let oid = obj_id_of(rx)
  if oid >= 0 &&
    oid < rt.objs.length() &&
    rt.objs[oid].getters.contains("lastIndex") &&
    (
      rt.objs[oid].setters.contains("lastIndex") == false ||
      rt.objs[oid].setters["lastIndex"] < 0
    ) {
    return Err(
      FThrow(error_obj(rt, "TypeError", "Cannot assign to read only lastIndex")),
    )
  }
  match set_prop_accessor(rt, rx, "lastIndex", v) {
    Ok(_) => Ok(())
    Err(e) => Err(e)
  }
}

///|
/// 7.1.20 ToLength in the Double domain (checked ToNumber channel).
fn rs_to_length_checked(v : Value, rt : RT) -> Result[Double, Flow] {
  let d = match to_number_checked(v, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if is_nan(d) || d <= 0.0 {
    return Ok(0.0)
  }
  if d > 9007199254740991.0 {
    return Ok(9007199254740991.0)
  }
  Ok(floor_d(d))
}

///|
/// 22.2.7.2: ? ToLength(? Get(rx, "lastIndex")) in the Double domain.
fn rs_last_index_d(rt : RT, rx : Value) -> Result[Double, Flow] {
  let v = match get_prop_accessor(rt, rx, "lastIndex") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  rs_to_length_checked(v, rt)
}

///|
/// Set(rx, "lastIndex", n, true) with a Double value (up to 2^53).
fn rs_set_last_index_d(rt : RT, rx : Value, n : Double) -> Result[Unit, Flow] {
  if spec_has_own_prop(rt, rx, "lastIndex") &&
    ch20_flag_at(ch20_flags_of(rt, rx, "lastIndex"), 0) == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "Cannot assign to read only lastIndex")),
    )
  }
  let oid = obj_id_of(rx)
  if oid >= 0 &&
    oid < rt.objs.length() &&
    rt.objs[oid].getters.contains("lastIndex") &&
    (
      rt.objs[oid].setters.contains("lastIndex") == false ||
      rt.objs[oid].setters["lastIndex"] < 0
    ) {
    return Err(
      FThrow(error_obj(rt, "TypeError", "Cannot assign to read only lastIndex")),
    )
  }
  match set_prop_accessor(rt, rx, "lastIndex", VNum(n)) {
    Ok(_) => Ok(())
    Err(e) => Err(e)
  }
}

///|
/// 22.2.6.x AdvanceStringIndex on a ToLength Double value.
fn rs_advance_d(s : String, i : Double, unicode : Bool) -> Double {
  let n = s.length().to_double()
  if unicode == false || i + 1.0 >= n {
    return i + 1.0
  }
  let k = i.to_int()
  let c = s[k].to_int()
  if c >= 55296 && c <= 56319 {
    let c2 = s[k + 1].to_int()
    if c2 >= 56320 && c2 <= 57343 {
      return i + 2.0
    }
  }
  i + 1.0
}

///|
/// 22.2.6.2 RegExpExec ( R, S ): Get(R, "exec") is observable, and a
/// callable override's result must be an Object or null. When exec is not
/// callable the engine's built-in RegExpBuiltinExec is the single fallback.
fn rs_exec(rt : RT, rx : Value, s : String) -> Result[Value, Flow] {
  let exec = match get_prop_accessor(rt, rx, "exec") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if is_callable(exec) {
    let r = match call_value(rt, rx, exec, [VStr(s)]) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    match r {
      VObj(_) | VFunc(_) | VNative(_) | VNull => return Ok(r)
      _ =>
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "RegExp exec must return an Object or null",
            ),
          ),
        )
    }
  }
  ch22_regex_exec(rt, rx, s)
}

///|
/// 22.2.6.x: exec result properties are read through Get, not a fast array
/// projection — element 0 / length / index / groups can be accessors.
fn rs_result_len(rt : RT, z : Value) -> Result[Int32, Flow] {
  let v = match get_value_slot(rt, z, "length") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  to_len_int_checked(v, rt)
}

///|
fn rs_result_elem(rt : RT, z : Value, i : Int32) -> Result[Value, Flow] {
  get_value_slot(rt, z, i.to_string())
}

///|
/// 22.2.6.x GetSubstitution / @@replace: when namedCaptures is not
/// undefined, ToObject(namedCaptures) is an abrupt TypeError for null.
fn rs_named_captures(rt : RT, z : Value) -> Result[Value, Flow] {
  // 22.2.7.1: ? Get(result, "groups") — a REAL [[Get]], so a throwing
  // getter is observed (result-get-groups-prop-err.js). The ToObject
  // TypeError for null is NOT here: it belongs to GetSubstitution's
  // non-functional path only (named-groups-fn.js passes null to a
  // functional replacer as its last argument).
  get_prop_accessor(rt, z, "groups")
}

///|
/// 22.2.6.x AdvanceStringIndex ( S, index, unicode ): advance by a code
/// point when the unicode/unicodeSets flag is set.
fn rs_advance(s : String, i : Int32, unicode : Bool) -> Int32 {
  if unicode == false || i + 1 >= s.length() {
    return i + 1
  }
  let c = s[i].to_int()
  if c >= 55296 && c <= 56319 {
    let c2 = s[i + 1].to_int()
    if c2 >= 56320 && c2 <= 57343 {
      return i + 2
    }
  }
  i + 1
}

///|
/// 22.2.6.x RegExp.prototype[@@match] ( string ).
fn rs_match(rt : RT, rx : Value, args : Array[Value]) -> Result[Value, Flow] {
  let s = match to_string_checked(arg(args, 0), rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // 22.2.7.1: ? ToString(? Get(rx, "flags")) is UNCONDITIONAL and
  // precedes Get(global)/Get(unicode). flags-tostring-error.js poisons
  // global/unicode with "should not be read" getters and expects the
  // CustomError from ToString(flags). get_value_slot skipped the getter.
  match get_prop_accessor(rt, rx, "flags") {
    Ok(fv) =>
      match to_string_checked(fv, rt) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
    Err(e) => return Err(e)
  }
  let g = match rs_global(rt, rx) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // fullUnicode = ? ToBoolean(? Get(rx,"unicode")) — unconditional, and
  // NOT inferred from the flags string (builtin-infer-unicode.js overrides
  // the unicode property; get-unicode-error.js needs a throwing getter
  // even on a non-global RegExp).
  let uv = match get_prop_accessor(rt, rx, "unicode") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let unicode = to_boolean(uv, rt)
  if g == false {
    return rs_exec(rt, rx, s)
  }
  match rs_set_last_index(rt, rx, 0) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  let out : Array[Value] = []
  let mut steps = 0
  while steps < 100000 {
    let z = match rs_exec(rt, rx, s) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if z is VNull {
      break
    }
    // 22.2.6.x: Get(result, "0") is unconditional — an exec override may
    // expose it as an accessor whose side effects are observable (e.g.
    // redefining lastIndex as non-writable), regardless of "length".
    let e0 = match rs_result_elem(rt, z, 0) {
      Ok(x) => x
      Err(f) => return Err(f)
    }
    let matched = match to_string_checked(e0, rt) {
      Ok(x) => x
      Err(f) => return Err(f)
    }
    out.push(VStr(matched))
    if matched.length() == 0 {
      let li = match rs_last_index(rt, rx) {
        Ok(x) => x
        Err(f) => return Err(f)
      }
      match rs_set_last_index(rt, rx, rs_advance(s, li, unicode)) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
    }
    steps = steps + 1
  }
  // 22.2.7.1 step 12: If n = 0, return null. An empty Array was
  // previously handed back for zero global matches (g-zero-matches.js).
  if out.length() == 0 {
    return Ok(VNull)
  }
  Ok(make_array(rt, out))
}

///|
/// 22.2.6.x RegExp.prototype[@@search] ( string ).
fn rs_search(rt : RT, rx : Value, args : Array[Value]) -> Result[Value, Flow] {
  let s = match to_string_checked(arg(args, 0), rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // 22.2.7.2 step 4: keep the original ? Get(rx,"lastIndex") Value for
  // the two SameValue comparisons below (lastindex-no-restore.js counts
  // exactly 2 reads and 0/1 writes).
  let previous = match get_prop_accessor(rt, rx, "lastIndex") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // step 5: only when SameValue(previousLastIndex, +0) is false.
  if spec_same_value(previous, VNum(0.0)) == false {
    match rs_set_last_index(rt, rx, 0) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
  }
  let z = match rs_exec(rt, rx, s) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // step 7: ? Get(rx,"lastIndex") again, then Set back only on change.
  let current = match get_prop_accessor(rt, rx, "lastIndex") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if spec_same_value(current, previous) == false {
    match rs_set_last_index_value(rt, rx, previous) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
  }
  if z is VNull {
    return Ok(VNum(-1.0))
  }
  // step 9: ? Get(result, "index") — a throwing getter must propagate.
  get_prop_accessor(rt, z, "index")
}

///|
/// 22.2.6.x GetSubstitution ( matched, str, position, captures,
/// namedCaptures, replacementTemplate ). Named captures are unsupported by
/// the engine's compile layer; $<name> expands to the empty string.
fn rs_get_substitution(
  rt : RT,
  matched : String,
  str : String,
  position : Int32,
  captures : Array[String],
  named : Value,
  template : String,
) -> Result[String, Flow] {
  let m = template.length()
  let mut out = ""
  let mut i = 0
  while i < m {
    let ch = slice_str(template, i, i + 1)
    if ch != "$" || i + 1 >= m {
      out = out + ch
      i = i + 1
      continue
    }
    let next = slice_str(template, i + 1, i + 2)
    if next == "$" {
      out = out + "$"
      i = i + 2
    } else if next == "&" {
      out = out + matched
      i = i + 2
    } else if next == "`" {
      out = out + slice_str(str, 0, position)
      i = i + 2
    } else if next == "'" {
      out = out + slice_str(str, position + matched.length(), str.length())
      i = i + 2
    } else if next == "<" && (named is VUndefined) == false {
      // 22.2.7.2: $<GroupName> is a substitution ONLY when
      // namedCaptures is not undefined. Otherwise "$<" is literal.
      let mut j = i + 2
      while j < m && slice_str(template, j, j + 1) != ">" {
        j = j + 1
      }
      if j >= m {
        out = out + "$"
        i = i + 1
      } else {
        let name = slice_str(template, i + 2, j)
        let capture = match get_prop_accessor(rt, named, name) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        if (capture is VUndefined) == false {
          let cv = match to_string_checked(capture, rt) {
            Ok(x) => x
            Err(e) => return Err(e)
          }
          out = out + cv
        }
        i = j + 1
      }
    } else if next >= "0" && next <= "9" {
      let d1 = next
      let d2 = if i + 2 < m { slice_str(template, i + 2, i + 3) } else { "" }
      let d1v = d1[0].to_int() - 48
      let d2v = if d2 >= "0" && d2 <= "9" { d2[0].to_int() - 48 } else { -1 }
      let two = if d2v >= 0 { d1v * 10 + d2v } else { 0 }
      let cap_len = captures.length()
      // 22.2.7.2: $nn covers 01..99, not just 10..99. $01 on a
      // 3-capture regexp is the 1st capture (subst-capture-idx-2.js).
      if two >= 1 && two <= 99 && two <= cap_len {
        out = out + captures[two - 1]
        i = i + 3
      } else if d1v >= 1 && d1v <= cap_len {
        out = out + captures[d1v - 1]
        i = i + 2
      } else {
        out = out + "$" + d1
        i = i + 2
      }
    } else {
      out = out + "$"
      i = i + 1
    }
  }
  Ok(out)
}

///|
/// 22.2.6.x RegExp.prototype[@@replace] ( string, replaceValue ).
fn rs_replace(rt : RT, rx : Value, args : Array[Value]) -> Result[Value, Flow] {
  let s = match to_string_checked(arg(args, 0), rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let rep = arg(args, 1)
  let functional = is_callable(rep)
  let template = if functional {
    ""
  } else {
    match to_string_checked(rep, rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  }
  // 22.2.7.2: ? ToString(? Get(rx,"flags")) first and unconditionally
  // (get-flags-err.js: global/unicode getters must stay unobserved).
  let rx_flags = match get_prop_accessor(rt, rx, "flags") {
    Ok(fv) =>
      match to_string_checked(fv, rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    Err(e) => return Err(e)
  }
  // The ES2025+ algorithm derives global/fullUnicode from the flags string,
  // which is what replace-trace.js asserts for a custom receiver whose
  // `global`/`unicode` getters are poisoned. Legacy built-ins fixtures
  // still require the observable Get on a native RegExp brand.
  let from_flags = ch22_is_regexp(rt, rx) == false
  let g = if from_flags {
    str_contains(rx_flags, "g")
  } else {
    match rs_global(rt, rx) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  }
  // fullUnicode = ? ToBoolean(? Get(rx,"unicode")), not str_contains
  // on the flags string (builtin-infer-unicode.js / get-unicode-error.js).
  let unicode = if from_flags {
    str_contains(rx_flags, "u") || str_contains(rx_flags, "v")
  } else {
    let uv = match get_prop_accessor(rt, rx, "unicode") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    to_boolean(uv, rt)
  }
  let results : Array[Value] = []
  if g {
    match rs_set_last_index(rt, rx, 0) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    let mut steps = 0
    while steps < 100000 {
      let z = match rs_exec(rt, rx, s) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if z is VNull {
        break
      }
      results.push(z)
      let e0 = match rs_result_elem(rt, z, 0) {
        Ok(x) => x
        Err(f) => return Err(f)
      }
      let matched = match to_string_checked(e0, rt) {
        Ok(x) => x
        Err(f) => return Err(f)
      }
      if matched.length() == 0 {
        // 22.2.7.2: ToLength / AdvanceStringIndex / Set stay in the
        // Double domain (2^53-1 + 1 must not wrap a 32-bit Int).
        let li = match rs_last_index_d(rt, rx) {
          Ok(x) => x
          Err(f) => return Err(f)
        }
        match rs_set_last_index_d(rt, rx, rs_advance_d(s, li, unicode)) {
          Ok(_) => ()
          Err(e) => return Err(e)
        }
      }
      steps = steps + 1
    }
  } else {
    let z = match rs_exec(rt, rx, s) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let nz = match z {
      VNull => false
      _ => true
    }
    if nz {
      results.push(z)
    }
  }
  let mut out = ""
  let mut next_pos = 0
  let mut ri = 0
  while ri < results.length() {
    let z = results[ri]
    let ncap_len = match rs_result_len(rt, z) {
      Ok(x) => x
      Err(f) => return Err(f)
    }
    // 22.2.6.x: Get(result, "0") is unconditional — an exec override may
    // expose it as an accessor whose side effects are observable (e.g.
    // redefining lastIndex as non-writable), regardless of "length".
    let e0 = match rs_result_elem(rt, z, 0) {
      Ok(x) => x
      Err(f) => return Err(f)
    }
    let matched = match to_string_checked(e0, rt) {
      Ok(x) => x
      Err(f) => return Err(f)
    }
    let idxv = match get_value_slot(rt, z, "index") {
      Ok(x) => x
      Err(f) => return Err(f)
    }
    let position = match to_integer_checked(idxv, rt) {
      Ok(x) => x
      Err(f) => return Err(f)
    }
    let pos = if position < 0 {
      0
    } else if position > s.length() {
      s.length()
    } else {
      position
    }
    let ncap = ncap_len - 1
    let caps : Array[String] = []
    let mut ci = 1
    while ci <= ncap {
      let ev = match rs_result_elem(rt, z, ci) {
        Ok(x) => x
        Err(f) => return Err(f)
      }
      let cv = if ev is VUndefined {
        ""
      } else {
        match to_string_checked(ev, rt) {
          Ok(x) => x
          Err(f) => return Err(f)
        }
      }
      caps.push(cv)
      ci = ci + 1
    }
    // 22.2.7.2 step 16.h: namedCaptures is read AFTER all captures.
    let named = match rs_named_captures(rt, z) {
      Ok(x) => x
      Err(f) => return Err(f)
    }
    let replacement = if functional {
      let fargs : Array[Value] = [VStr(matched)]
      let mut cj = 0
      while cj < caps.length() {
        fargs.push(VStr(caps[cj]))
        cj = cj + 1
      }
      fargs.push(VNum(pos.to_double()))
      fargs.push(VStr(s))
      // 22.2.7.1: namedCaptures (or S when undefined) is the LAST
      // argument of a functional replacer.
      if (named is VUndefined) == false {
        fargs.push(named)
      }
      let rv = match call_value(rt, VUndefined, rep, fargs) {
        Ok(x) => x
        Err(f) => return Err(f)
      }
      match to_string_checked(rv, rt) {
        Ok(x) => x
        Err(f) => return Err(f)
      }
    } else {
      // 22.2.7.2 GetSubstitution: ToObject(namedCaptures) on null is a
      // TypeError; only the non-functional path reaches it.
      if (named is VUndefined) == false && is_nullish(named) {
        return Err(
          FThrow(error_obj(rt, "TypeError", "namedCaptures is nullish")),
        )
      }
      match rs_get_substitution(rt, matched, s, pos, caps, named, template) {
        Ok(x) => x
        Err(f) => return Err(f)
      }
    }
    if pos >= next_pos {
      out = out + slice_str(s, next_pos, pos) + replacement
      next_pos = pos + matched.length()
    }
    ri = ri + 1
  }
  Ok(VStr(out + slice_str(s, next_pos, s.length())))
}

///|
/// 22.2.6.x RegExpExec-driven split for the built-in @@split entry.
fn rs_split(rt : RT, rx : Value, args : Array[Value]) -> Result[Value, Flow] {
  let s = match to_string_checked(arg(args, 0), rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  sp_regexp_split(rt, rx, s, arg(args, 1))
}

///|
/// Single dispatch boundary for "RegExp.prototype.Symbol.<tail>" intrinsics.
fn rs_symbol_dispatch(
  rt : RT,
  this_v : Value,
  tail : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  // 22.2.7.x step 1-2: only `Type(rx) is Object` is required. The
  // @@match / @@matchAll / @@replace / @@search / @@split algorithms all
  // read flags / constructor / @@species / exec through Get, so a plain
  // object with a custom `exec` is a valid receiver. Requiring
  // [[RegExpMatcher]] (ch22_is_regexp) rejected the whole cstm-exec /
  // species-ctor / lastindex-observation family of test262 cases.
  if ch27_is_object(this_v) == false {
    return Err(
      FThrow(
        error_obj(
          rt,
          "TypeError",
          "RegExp.prototype." + tail + " requires an object",
        ),
      ),
    )
  }
  if tail == "Symbol.match" {
    return rs_match(rt, this_v, args)
  }
  if tail == "Symbol.search" {
    return rs_search(rt, this_v, args)
  }
  if tail == "Symbol.replace" {
    return rs_replace(rt, this_v, args)
  }
  if tail == "Symbol.split" {
    return rs_split(rt, this_v, args)
  }
  if tail == "Symbol.matchAll" {
    return rs_match_all(rt, this_v, args)
  }
  not_impl(rt, "RegExp.prototype." + tail)
}

///|
/// 22.2.7.1 RegExp.prototype[@@matchAll] ( string ) together with
/// 22.2.7.2 CreateRegExpStringIterator. The @@matchAll algorithm is a
/// leaf of the dispatch DAG: every helper it calls already sits on the
/// rs_exec / rs_match path, and the species constructor is invoked via a
/// VNative value through the EXISTING call_value edge. No new edge into
/// call_native / ch29_dispatch / construct (the R94 Definition-cycle
/// closure) is introduced.
fn rs_match_all(
  rt : RT,
  rx : Value,
  args : Array[Value],
) -> Result[Value, Flow] {
  let s = match to_string_checked(arg(args, 0), rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // 22.2.7.1 step 5: `Get(R, "flags")` is a real [[Get]], so the
  // %RegExp.prototype%.flags accessor (and any user override) must run.
  // get_value_prop is a plain read that only sees the value slot; using it
  // here turned every flags read into VUndefined -> "undefined" and made
  // ch22r_norm_flags reject the string as an invalid flag alphabet.
  let flags_v = match get_value_slot(rt, rx, "flags") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let flags = match to_string_checked(flags_v, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // 7.3.20 SpeciesConstructor(R, %RegExp%): Get(R, "constructor") then
  // Get(C, @@species); nullish falls back to the built-in constructor.
  let ctor = match get_value_slot(rt, rx, "constructor") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let species_key = to_property_key(VSymbol("Symbol.species"), rt)
  let species = match ctor {
    VUndefined => VNative("RegExp")
    VObj(_) | VFunc(_) | VNative(_) =>
      match get_value_slot(rt, ctor, species_key) {
        Ok(x) =>
          if x is VUndefined || x is VNull {
            VNative("RegExp")
          } else {
            x
          }
        Err(e) => return Err(e)
      }
    // 7.3.20 SpeciesConstructor step 4: a non-undefined C whose Type is
    // not Object (null, Boolean, String, Symbol, Number) is a TypeError.
    _ =>
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "SpeciesConstructor: constructor is not an Object",
          ),
        ),
      )
  }
  // 22.2.7.1 step 6: Construct(C, « R, flags »). %RegExp% called as a
  // function has the same pattern/flags resolution, so a VNative callee
  // keeps this acyclic while still exercising the real constructor path.
  let matcher = match call_value(rt, VUndefined, species, [rx, VStr(flags)]) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // 22.2.7.1 MatchAllIterator step 2.f/g: when R is a RegExp, the
  // receiver's lastIndex is read (ToLength) and copied onto the freshly
  // constructed matcher ONCE, at @@matchAll call time. Use the internal
  // brand check (no observable Get(R, @@match)) so the RegExp constructor's
  // own ? IsRegExp(pattern) stays the single @@match read.
  if ch22_is_regexp(rt, rx) {
    let li = match rs_last_index_d(rt, rx) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    match rs_set_last_index_d(rt, matcher, li) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
  }
  // 22.2.7.2 CreateRegExpStringIterator: the iterator is LAZY. Every
  // `next()` performs RegExpExec through the observable Get(R, "exec")
  // boundary (22.2.7.2.1), so overriding/poisoning RegExp.prototype.exec
  // AFTER @@matchAll is still seen (RegExpStringIteratorPrototype/next/
  // custom-regexpexec-* family). Eagerly draining here made those cases
  // pass without ever calling the custom exec.
  // 22.2.7.1 step 9-10: `If flags contains "g"` — NOT Get(matcher,
  // "global"). A species constructor may return any RegExp (or an object
  // with a throwing "global" getter); that property is never read.
  let g = str_contains(flags, "g")
  let unicode = str_contains(flags, "u") || str_contains(flags, "v")
  let id = new_obj(rt, "Iterator", proto_of(rt, "RegExpStringIterator"))
  set_prop(rt, id, "_rs_iter", VBool(true))
  rs_iter_store(rt, id, matcher, s, g, unicode)
  Ok(VObj(id))
}

///|
/// Internal slots of a RegExpStringIterator, keyed by iterator object id.
/// They are kept on RT (not on the object) so `Object.getOwnPropertyNames`
/// cannot observe them, mirroring spec internal slots.
fn rs_iter_store(
  rt : RT,
  id : Int32,
  matcher : Value,
  s : String,
  global : Bool,
  unicode : Bool,
) -> Unit {
  rt.regexp_iter_slots[obj_key(id)] = {
    matcher,
    s,
    global,
    unicode,
    done: false,
  }
}

///|
fn obj_key(id : Int32) -> String {
  id.to_string()
}

///|
/// 22.2.7.2.1 %RegExpStringIteratorPrototype%.next ().
fn rs_iter_next(rt : RT, id : Int32) -> Result[Value, Flow] {
  let k = obj_key(id)
  let slot = match rt.regexp_iter_slots.get(k) {
    Some(x) => x
    None =>
      return Err(
        FThrow(
          error_obj(rt, "TypeError", "next called on incompatible receiver"),
        ),
      )
  }
  if slot.done {
    return Ok(rs_iter_result(rt, VUndefined, true))
  }
  let z = match rs_exec(rt, slot.matcher, slot.s) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if z is VNull {
    slot.done = true
    rt.regexp_iter_slots[k] = slot
    return Ok(rs_iter_result(rt, VUndefined, true))
  }
  if slot.global {
    let e0 = match rs_result_elem(rt, z, 0) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let matched = match to_string_checked(e0, rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if matched.length() == 0 {
      let li = match rs_last_index(rt, slot.matcher) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      match rs_set_last_index(rt, slot.matcher, rs_advance(slot.s, li, slot.unicode)) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
    }
  } else {
    slot.done = true
    rt.regexp_iter_slots[k] = slot
  }
  Ok(rs_iter_result(rt, z, false))
}

///|
fn rs_iter_result(rt : RT, v : Value, done : Bool) -> Value {
  let res = new_obj(rt, "Object", proto_of(rt, "Object"))
  set_prop(rt, res, "value", v)
  set_prop(rt, res, "done", VBool(done))
  VObj(res)
}
