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
  match g {
    VBool(b) => Ok(b)
    _ => Ok(false)
  }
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
  let id = obj_id_of(rx)
  if id < 0 || id >= rt.objs.length() {
    return Err(
      FThrow(error_obj(rt, "TypeError", "RegExp lastIndex requires a RegExp")),
    )
  }
  set_prop(rt, id, "lastIndex", VNum(n.to_double()))
  Ok(())
}

///|
/// 22.2.6.x RegExpExec is the engine's single checked exec entry; grants the
/// same abrupt channel as a user-visible @@exec override would.
fn rs_exec(rt : RT, rx : Value, s : String) -> Result[Value, Flow] {
  ch22_regex_exec(rt, rx, s)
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
  let g = match rs_global(rt, rx) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if g == false {
    return rs_exec(rt, rx, s)
  }
  let flags = match to_string_checked(get_value_prop(rt, rx, "flags"), rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let unicode = str_contains(flags, "u") || str_contains(flags, "v")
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
    let e = array_elems(rt, z)
    let matched = if e.length() > 0 {
      match to_string_checked(e[0], rt) {
        Ok(x) => x
        Err(f) => return Err(f)
      }
    } else {
      ""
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
  Ok(make_array(rt, out))
}

///|
/// 22.2.6.x RegExp.prototype[@@search] ( string ).
fn rs_search(rt : RT, rx : Value, args : Array[Value]) -> Result[Value, Flow] {
  let s = match to_string_checked(arg(args, 0), rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let previous = match rs_last_index(rt, rx) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  match rs_set_last_index(rt, rx, 0) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  let z = match rs_exec(rt, rx, s) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  match rs_set_last_index(rt, rx, previous) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  if z is VNull {
    return Ok(VNum(-1.0))
  }
  Ok(get_value_prop(rt, z, "index"))
}

///|
/// 22.2.6.x GetSubstitution ( matched, str, position, captures,
/// namedCaptures, replacementTemplate ). Named captures are unsupported by
/// the engine's compile layer; $<name> expands to the empty string.
fn rs_get_substitution(
  matched : String,
  str : String,
  position : Int32,
  captures : Array[String],
  template : String,
) -> String {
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
    } else if next == "<" {
      // Skip to the closing '>' (named capture groups are unavailable).
      let mut j = i + 2
      while j < m && slice_str(template, j, j + 1) != ">" {
        j = j + 1
      }
      if j < m {
        i = j + 1
      } else {
        out = out + "$<"
        i = i + 2
      }
    } else if next >= "0" && next <= "9" {
      let d1 = next
      let d2 = if i + 2 < m { slice_str(template, i + 2, i + 3) } else { "" }
      let d1v = d1[0].to_int() - 48
      let d2v = if d2 >= "0" && d2 <= "9" { d2[0].to_int() - 48 } else { -1 }
      let two = if d2v >= 0 { d1v * 10 + d2v } else { 0 }
      let cap_len = captures.length()
      if two >= 10 && two <= 99 && two <= cap_len {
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
  out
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
  let g = match rs_global(rt, rx) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let flags = match to_string_checked(get_value_prop(rt, rx, "flags"), rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let unicode = str_contains(flags, "u") || str_contains(flags, "v")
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
      let e = array_elems(rt, z)
      let matched = if e.length() > 0 {
        match to_string_checked(e[0], rt) {
          Ok(x) => x
          Err(f) => return Err(f)
        }
      } else {
        ""
      }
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
    let e = array_elems(rt, z)
    let matched = if e.length() > 0 {
      match to_string_checked(e[0], rt) {
        Ok(x) => x
        Err(f) => return Err(f)
      }
    } else {
      ""
    }
    let position = match
      to_integer_checked(get_value_prop(rt, z, "index"), rt) {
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
    let ncap = e.length() - 1
    let caps : Array[String] = []
    let mut ci = 1
    while ci <= ncap {
      let cv = if e[ci] is VUndefined {
        ""
      } else {
        match to_string_checked(e[ci], rt) {
          Ok(x) => x
          Err(f) => return Err(f)
        }
      }
      caps.push(cv)
      ci = ci + 1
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
      let rv = match call_value(rt, VUndefined, rep, fargs) {
        Ok(x) => x
        Err(f) => return Err(f)
      }
      match to_string_checked(rv, rt) {
        Ok(x) => x
        Err(f) => return Err(f)
      }
    } else {
      rs_get_substitution(matched, s, pos, caps, template)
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
  if ch22_is_regexp(rt, this_v) == false {
    return Err(
      FThrow(
        error_obj(
          rt,
          "TypeError",
          "RegExp.prototype." + tail + " requires a RegExp",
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
  not_impl(rt, "RegExp.prototype." + tail)
}
