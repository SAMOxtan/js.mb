///|
/// 23.2.x Uint8Array base64 / hex codecs (ES2026).
///
/// These are PURE value-level operations over a TypedArray's dense element
/// store, so they live in their own module and talk to the runtime only
/// through `ta_make`, `get_value_prop`, `set_prop` and `error_obj`. No new
/// public symbols are added to the core facade.

///|
fn c23_hex_val(c : Int32) -> Int32 {
  if c >= 48 && c <= 57 {
    c - 48
  } else if c >= 97 && c <= 102 {
    c - 87
  } else if c >= 65 && c <= 70 {
    c - 55
  } else {
    -1
  }
}

///|
fn c23_hex_digit(v : Int32) -> String {
  if v < 10 {
    char_of(48 + v)
  } else {
    char_of(87 + v)
  }
}

///|
fn c23_hex_byte(s : String, i : Int32) -> Int32 {
  c23_hex_val(s[i].to_int()) * 16 + c23_hex_val(s[i + 1].to_int())
}

///|
/// 23.2.3.x: RequireInternalSlot(this, [[TypedArrayName]] == "Uint8Array").
fn c23_u8_store(rt : RT, v : Value) -> Result[Int32, Flow] {
  let id = obj_id_of(v)
  if id < 0 || id >= rt.objs.length() || rt.objs[id].kind != "Uint8Array" {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "Uint8Array method called on incompatible receiver",
        ),
      ),
    )
  }
  // 23.2.6.1: a view backed by a detached buffer is out of bounds; codec
  // methods must throw TypeError rather than read a stale dense snapshot.
  match get_prop(rt, id, "_buf") {
    VNum(d) =>
      if ab_is_detached(rt, d.to_int()) {
        return Err(FThrow(error_obj(rt, "TypeError", "Detached ArrayBuffer")))
      }
    _ => ()
  }
  Ok(id)
}

///|
fn c23_u8_str_arg(rt : RT, v : Value) -> Result[String, Flow] {
  match v {
    VStr(s) => Ok(s)
    _ => Err(FThrow(error_obj(rt, "TypeError", "Argument must be a String")))
  }
}

///|
fn c23_u8_syntax(rt : RT, msg : String) -> Result[Value, Flow] {
  Err(FThrow(error_obj(rt, "SyntaxError", msg)))
}

///|
fn c23_u8_option(rt : RT, v : Value, key : String) -> Result[String, Flow] {
  // 13.46 GetOptionsObject: every Get is a real [[Get]] with the original
  // receiver, so an accessor installed by detached-buffer.js actually runs
  // (and may detach the buffer) before ValidateTypedArray.
  if v is VUndefined || v is VNull {
    return Ok("")
  }
  let o = match get_prop_accessor(rt, v, key) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if o is VUndefined {
    return Ok("")
  }
  // 7.1.x GetOption with type=string: a non-String value is a TypeError
  // and ToString must NOT be called (option-coercion.js asserts 0
  // toStringCalls). String objects / throwy toString objects are rejected.
  match o {
    VStr(x) => Ok(x)
    _ => Err(FThrow(error_obj(rt, "TypeError", key + " must be a string")))
  }
}

///|
fn c23_u8_result_obj(rt : RT, read : Int32, written : Int32) -> Value {
  let id = new_obj(rt, "Object", proto_of(rt, "Object"))
  set_prop(rt, id, "read", VNum(read.to_double()))
  set_prop(rt, id, "written", VNum(written.to_double()))
  VObj(id)
}

///|
fn c23_b64_val(c : Int32, url : Bool) -> Int32 {
  if c >= 65 && c <= 90 {
    c - 65
  } else if c >= 97 && c <= 122 {
    c - 71
  } else if c >= 48 && c <= 57 {
    c + 4
  } else if c == 43 && url == false {
    62
  } else if c == 47 && url == false {
    63
  } else if c == 45 && url {
    62
  } else if c == 95 && url {
    63
  } else {
    -1
  }
}

///|
fn c23_b64_char(v : Int32, url : Bool) -> String {
  if v < 26 {
    char_of(65 + v)
  } else if v < 52 {
    char_of(71 + v)
  } else if v < 62 {
    char_of(v - 4)
  } else if v == 62 {
    if url {
      "-"
    } else {
      "+"
    }
  } else if url {
    "_"
  } else {
    "/"
  }
}

///|
/// Decode a base64 string into bytes, honouring ASCII whitespace and the
/// `lastChunkHandling` option. Returns (bytes, chars-consumed).
fn c23_b64_decode(
  rt : RT,
  s : String,
  options : Value,
) -> Result[(Array[Int32], Int32), Flow] {
  let alpha = match c23_u8_option(rt, options, "alphabet") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let url = if alpha == "base64url" {
    true
  } else if alpha == "" || alpha == "base64" {
    false
  } else {
    return Err(FThrow(error_obj(rt, "TypeError", "Invalid base64 alphabet")))
  }
  let lch = match c23_u8_option(rt, options, "lastChunkHandling") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if lch != "" &&
    lch != "loose" &&
    lch != "strict" &&
    lch != "stop-before-partial" {
    return Err(FThrow(error_obj(rt, "TypeError", "Invalid lastChunkHandling")))
  }
  let out : Array[Int32] = []
  let mut acc = 0
  let mut bits = 0
  let mut read = 0
  let mut i = 0
  let mut padded = false
  let n = s.length()
  while i < n {
    let c = s[i].to_int()
    if c == 32 || c == 9 || c == 10 || c == 13 || c == 12 {
      i = i + 1
      read = read + 1
      continue
    }
    if c == 61 {
      padded = true
      // 13.47 FromBase64: `read` counts every consumed character,
      // INCLUDING the padding characters. "Zg==" must report 4, not 2.
      read = read + (n - i)
      break
    }
    let d = c23_b64_val(c, url)
    if d < 0 {
      return c23_u8_syntax_bad(rt, "Invalid base64 character")
    }
    acc = acc * 64 + d
    bits = bits + 6
    if bits >= 8 {
      bits = bits - 8
      out.push((acc >> bits) % 256)
    }
    i = i + 1
    read = read + 1
  }
  if bits > 0 {
    let partial = acc % (1 << bits)
    // 13.47: a `=`-padded final chunk is complete, so strict /
    // stop-before-partial never applies to its leftover padding bits.
    if lch == "strict" && padded == false {
      return c23_u8_syntax_bad(rt, "Partial base64 chunk")
    }
    if lch == "loose" && lch != "stop-before-partial" {
      if partial != 0 {
        return c23_u8_syntax_bad(rt, "Non-zero base64 padding bits")
      }
      let _ = partial
    }
  }
  Ok((out, read))
}

///|
fn c23_u8_syntax_bad(
  rt : RT,
  msg : String,
) -> Result[(Array[Int32], Int32), Flow] {
  Err(FThrow(error_obj(rt, "SyntaxError", msg)))
}

///|
fn c23_u8_codec(
  rt : RT,
  this_v : Value,
  name : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  let m = ch20_tail_name(name)
  if m == "toHex" {
    let id = match c23_u8_store(rt, this_v) {
      Ok(x) => x
      Err(f) => return Err(f)
    }
    let mut out = ""
    let e = rt.objs[id].elems
    let mut i = 0
    while i < e.length() {
      let b = to_integer(e[i], rt) % 256
      out = out + c23_hex_digit(b / 16) + c23_hex_digit(b % 16)
      i = i + 1
    }
    return Ok(VStr(out))
  }
  if m == "fromHex" {
    let s = match c23_u8_str_arg(rt, arg(args, 0)) {
      Ok(x) => x
      Err(f) => return Err(f)
    }
    if s.length() % 2 != 0 {
      return c23_u8_syntax(rt, "Odd-length hex string")
    }
    let mut i = 0
    while i < s.length() {
      if c23_hex_val(s[i].to_int()) < 0 || c23_hex_val(s[i + 1].to_int()) < 0 {
        return c23_u8_syntax(rt, "Invalid hex character")
      }
      i = i + 2
    }
    let vals : Array[Value] = []
    i = 0
    while i < s.length() {
      vals.push(VNum(c23_hex_byte(s, i).to_double()))
      i = i + 2
    }
    return Ok(ta_make(rt, "Uint8Array", vals))
  }
  if m == "setFromHex" {
    let id = match c23_u8_store(rt, this_v) {
      Ok(x) => x
      Err(f) => return Err(f)
    }
    let s = match c23_u8_str_arg(rt, arg(args, 0)) {
      Ok(x) => x
      Err(f) => return Err(f)
    }
    if s.length() % 2 != 0 {
      return c23_u8_syntax(rt, "Odd-length hex string")
    }
    let mut i = 0
    while i < s.length() {
      if c23_hex_val(s[i].to_int()) < 0 || c23_hex_val(s[i + 1].to_int()) < 0 {
        return c23_u8_syntax(rt, "Invalid hex character")
      }
      i = i + 2
    }
    let count = s.length() / 2
    let cap = c23_u8_cap(rt, id)
    let written = if count < cap { count } else { cap }
    i = 0
    while i < written {
      rt.objs[id].elems[i] = VNum(c23_hex_byte(s, i * 2).to_double())
      i = i + 1
    }
    return Ok(c23_u8_result_obj(rt, s.length(), written))
  }
  if m == "toBase64" {
    // 23.2.6.x: the options Gets happen BEFORE ValidateTypedArray, so an
    // alphabet getter is observed even on an already-detached view
    // (toBase64/detached-buffer.js asserts getterCalls === 1).
    let options = arg(args, 0)
    let alpha = match c23_u8_option(rt, options, "alphabet") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let url = alpha == "base64url"
    if alpha != "" && alpha != "base64" && alpha != "base64url" {
      return Err(FThrow(error_obj(rt, "TypeError", "Invalid base64 alphabet")))
    }
    let omit = match get_value_prop(rt, options, "omitPadding") {
      VBool(b) => b
      _ => false
    }
    // ValidateTypedArray, after the observable option Gets. A getter may
    // detach the buffer here, and an already-detached view is rejected.
    let id = match c23_u8_store(rt, this_v) {
      Ok(x) => x
      Err(f) => return Err(f)
    }
    let e = rt.objs[id].elems
    let mut out = ""
    let mut i = 0
    while i + 2 < e.length() {
      let a = to_integer(e[i], rt) % 256
      let b = to_integer(e[i + 1], rt) % 256
      let c = to_integer(e[i + 2], rt) % 256
      out = out +
        c23_b64_char(a / 4, url) +
        c23_b64_char(a % 4 * 16 + b / 16, url) +
        c23_b64_char(b % 16 * 4 + c / 64, url) +
        c23_b64_char(c % 64, url)
      i = i + 3
    }
    let rem = e.length() - i
    if rem == 1 {
      let a = to_integer(e[i], rt) % 256
      out = out + c23_b64_char(a / 4, url) + c23_b64_char(a % 4 * 16, url)
      if omit == false {
        out = out + "=="
      }
    } else if rem == 2 {
      let a = to_integer(e[i], rt) % 256
      let b = to_integer(e[i + 1], rt) % 256
      out = out +
        c23_b64_char(a / 4, url) +
        c23_b64_char(a % 4 * 16 + b / 16, url) +
        c23_b64_char(b % 16 * 4, url)
      if omit == false {
        out = out + "="
      }
    }
    return Ok(VStr(out))
  }
  if m == "fromBase64" || m == "setFromBase64" {
    let s = match c23_u8_str_arg(rt, arg(args, 0)) {
      Ok(x) => x
      Err(f) => return Err(f)
    }
    let options = arg(args, 1)
    let decoded = match c23_b64_decode(rt, s, options) {
      Ok(x) => x
      Err(f) => return Err(f)
    }
    let bytes = decoded.0
    let read = decoded.1
    if m == "fromBase64" {
      let vals : Array[Value] = []
      let mut i = 0
      while i < bytes.length() {
        vals.push(VNum(bytes[i].to_double()))
        i = i + 1
      }
      return Ok(ta_make(rt, "Uint8Array", vals))
    }
    let id = match c23_u8_store(rt, this_v) {
      Ok(x) => x
      Err(f) => return Err(f)
    }
    let cap = c23_u8_cap(rt, id)
    let written = if bytes.length() < cap { bytes.length() } else { cap }
    let mut i = 0
    while i < written {
      rt.objs[id].elems[i] = VNum(bytes[i].to_double())
      i = i + 1
    }
    return Ok(c23_u8_result_obj(rt, read, written))
  }
  not_impl(rt, name)
}

///|
fn c23_u8_cap(rt : RT, id : Int32) -> Int32 {
  rt.objs[id].elems.length()
}
