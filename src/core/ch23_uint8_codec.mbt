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
  max_bytes : Int32,
  target_id : Int32,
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
  // 23.2.6.x setFromBase64: an options getter (read above) may detach
  // the target's Data Block. Re-validate before ANY chunk is written —
  // detached-buffer.js asserts TypeError with getterCalls === 1.
  // fromBase64 has target_id = -1 and skips this.
  if target_id >= 0 {
    match ta_validate_typed_array(rt, target_id, true) {
      Ok(_) => ()
      Err(f) => return Err(f)
    }
  }
  let out : Array[Int32] = []
  let mut read = 0
  let mut i = 0
  let n = s.length()
  let mut running = true
  while running {
    // 13.47 FromBase64: once the target is full, no further characters
    // (not even ASCII whitespace or a trailing '#') are consumed.
    if max_bytes >= 0 && out.length() >= max_bytes {
      running = false
      continue
    }
    let chunk_read = read
    let chunk : Array[Int32] = []
    let mut padded = false
    let mut bad = false
    // True when the final chunk has FEWER '=' than its length requires
    // (partial padding, e.g. "Zg=" where "Zg==" is needed).
    let mut pad_short = false
    // Gather ONE 4-character chunk; ASCII whitespace is skipped but
    // counted in `read`. An illegal character is NOT consumed.
    while chunk.length() < 4 && i < n && bad == false {
      let c = s[i].to_int()
      if c == 32 || c == 9 || c == 10 || c == 13 || c == 12 {
        i = i + 1
        read = read + 1
        continue
      }
      if c == 61 {
        // Padding is legal only as the chunk's 3rd/4th character and
        // must run to the end of the string: a 2-char chunk takes "==",
        // a 3-char chunk takes "=". "MjYyZg===" / "Zg==&" are errors.
        let want = 4 - chunk.length()
        let mut ok = want == 1 || want == 2
        let mut j = i
        while j < n && ok {
          if s[j].to_int() != 61 {
            ok = false
          }
          j = j + 1
        }
        if ok == false || n - i != want {
          if ok && n - i < want {
            pad_short = true
          }
          bad = true
          continue
        }
        padded = true
        // `read` counts every consumed character INCLUDING padding
        // ("Zg==" reports 4, not 2).
        read = read + (n - i)
        i = n
        continue
      }
      let d = c23_b64_val(c, url)
      if d < 0 {
        bad = true
      } else {
        chunk.push(d)
        i = i + 1
        read = read + 1
      }
    }
    // Decode this chunk into its own byte list before committing it, so
    // a capacity overflow / partial-chunk rejection can roll it back.
    let cb : Array[Int32] = []
    let mut acc = 0
    let mut k = 0
    while k < chunk.length() {
      acc = acc * 64 + chunk[k]
      k = k + 1
    }
    let total_bits = chunk.length() * 6
    let nb = total_bits / 8
    let leftover = total_bits - nb * 8
    let partial = acc % (1 << leftover)
    let shifted = acc >> leftover
    k = 0
    while k < nb {
      cb.push((shifted >> (8 * (nb - 1 - k))) % 256)
      k = k + 1
    }
    // Roll back the WHOLE chunk when the target cannot hold its bytes.
    // This is what makes cap=5 + "Zm9vYmFy" report read 4 while
    // cap=5 + "Zm9vYmE" (2-byte last chunk) reports read 7.
    if max_bytes >= 0 && out.length() + cb.length() > max_bytes {
      read = chunk_read
      running = false
      continue
    }
    // An illegal character reached before the target was full is a
    // SyntaxError — but every earlier accepted chunk is already written.
    // This must precede the lastChunkHandling branch, otherwise
    // "a#" with stop-before-partial would be silently skipped.
    // stop-before-partial rolls back ANY incomplete final chunk, including
    // one with too few '='. Excess padding and illegal characters still
    // throw for every lastChunkHandling mode.
    if bad && pad_short && lch == "stop-before-partial" {
      read = chunk_read
      running = false
      continue
    }
    if bad {
      return c23_u8_syntax_bad(rt, "Invalid base64 character")
    }
    // A NON-EMPTY partial final chunk is governed by lastChunkHandling.
    // An empty chunk just means end-of-input ("" and exact-length strings).
    if chunk.length() > 0 && chunk.length() < 4 {
      if lch == "strict" && padded == false {
        return c23_u8_syntax_bad(rt, "Partial base64 chunk")
      }
      // Only strict checks non-zero padding bits on a padded chunk
      // ("ZXhhZh==" is accepted by default/loose/stop-before-partial).
      if lch == "strict" && padded && partial != 0 {
        return c23_u8_syntax_bad(rt, "Non-zero base64 padding bits")
      }
      if lch == "stop-before-partial" && padded == false {
        read = chunk_read
        running = false
        continue
      }
      if chunk.length() == 1 && padded == false {
        return c23_u8_syntax_bad(rt, "Partial base64 chunk")
      }
    }
    let base = out.length()
    k = 0
    while k < cb.length() {
      out.push(cb[k])
      if target_id >= 0 {
        rt.objs[target_id].elems[base + k] = VNum(cb[k].to_double())
        // Write through to the Data Block so another view on the same
        // buffer (subarray.js) observes it.
        ta_sync_elem(rt, target_id, base + k)
      }
      k = k + 1
    }
    if i >= n {
      running = false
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
    // 23.2.6.x: ValidateUint8Array(O, write) precedes ToString; an
    // immutable Data Block is rejected even for an empty hex string.
    let id = match c23_u8_store(rt, this_v) {
      Ok(x) => x
      Err(f) => return Err(f)
    }
    match ta_validate_typed_array(rt, id, true) {
      Ok(_) => ()
      Err(f) => return Err(f)
    }
    let s = match c23_u8_str_arg(rt, arg(args, 0)) {
      Ok(x) => x
      Err(f) => return Err(f)
    }
    if s.length() % 2 != 0 {
      // No data is written when the length is odd.
      return c23_u8_syntax(rt, "Odd-length hex string")
    }
    let cap = c23_u8_cap(rt, id)
    let count = s.length() / 2
    let limit = if count < cap { count } else { cap }
    let mut written = 0
    while written < limit {
      let hi = c23_hex_val(s[written * 2].to_int())
      let lo = c23_hex_val(s[written * 2 + 1].to_int())
      // Partial writes up to the error MUST be retained
      // (writes-up-to-error.js: decoding from "aaa "/"aaag").
      if hi < 0 || lo < 0 {
        return c23_u8_syntax(rt, "Invalid hex character")
      }
      rt.objs[id].elems[written] = VNum((hi * 16 + lo).to_double())
      // IntegerIndexedElementSet: write through to the Data Block so
      // another view on the same buffer observes it (subarray.js).
      ta_sync_elem(rt, id, written)
      written = written + 1
    }
    return Ok(c23_u8_result_obj(rt, written * 2, written))
  }
  if m == "toBase64" {
    // 23.2.6.x step 2: ValidateUint8Array(O) precedes ANY options Get.
    // A non-Uint8Array receiver must raise TypeError without touching
    // the `alphabet` getter (receiver-not-uint8array.js). Detached views
    // are NOT rejected here: detached-buffer.js requires getterCalls===1
    // on them, so the detached check stays inside c23_u8_store below.
    let rid = obj_id_of(this_v)
    if rid < 0 || rid >= rt.objs.length() || rt.objs[rid].kind != "Uint8Array" {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Uint8Array method called on incompatible receiver",
          ),
        ),
      )
    }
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
    // 23.2.6.x: ? ToBoolean(? Get(options, "omitPadding")). The plain
    // value-slot read skipped getters and only accepted a VBool, so
    // `omitPadding: 1` was treated as false (omit-padding.js).
    let omit_v = match get_prop_accessor(rt, options, "omitPadding") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let omit = to_boolean(omit_v, rt)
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
    // 23.2.6.x setFromBase64: ValidateTypedArray(accessMode=write) must
    // happen BEFORE the string argument and any options Get. An immutable
    // Data Block is rejected with zero `calls` on the options getters.
    let mut sid = -1
    let mut cap = -1
    if m == "setFromBase64" {
      sid = match c23_u8_store(rt, this_v) {
        Ok(x) => x
        Err(f) => return Err(f)
      }
      match ta_validate_typed_array(rt, sid, true) {
        Ok(_) => ()
        Err(f) => return Err(f)
      }
      cap = c23_u8_cap(rt, sid)
    }
    let options = arg(args, 1)
    let decoded = match c23_b64_decode(rt, s, options, cap, sid) {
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
    return Ok(c23_u8_result_obj(rt, read, bytes.length()))
  }
  not_impl(rt, name)
}

///|
fn c23_u8_cap(rt : RT, id : Int32) -> Int32 {
  rt.objs[id].elems.length()
}
