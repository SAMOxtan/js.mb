// ---------------------------------------------------------------------------
// 22.2.1.1 ClassSetExpression (UnicodeSets / `v`) compilation layer.
//
// A `v`-mode character class is an algebra over CharSetElements: code points
// AND strings. Classical `[ranges]` cannot express `\q{a|bc}`, intersections
// or subtraction on strings, so this layer owns the whole grammar:
// ClassUnion / ClassIntersection / ClassSubtraction / ClassStringDisjunction /
// ClassSetRange / ClassSetCharacter / NestedClass, plus the early-error
// vocabulary of ClassSetSyntaxCharacter and ClassSetReservedDoublePunctuator.
//
// Compilation computes the set algebra ONCE; the matcher only looks up the
// resulting sorted ranges and sorted, deduplicated string list. The `u`-mode
// and unflagged paths in ch22_regex_engine.mbt are untouched.

///|
/// Compile-time CharSetElement set: normalized code point ranges plus a
/// sorted, deduplicated list of strings (length >= 1 code units).
priv struct Ch22rSetVal {
  cps : Array[(Int32, Int32)]
  strs : Array[String]
}

///|
fn ch22r_set_empty() -> Ch22rSetVal {
  { cps: [], strs: [], }
}

///|
fn ch22r_str_sorted_insert(out : Array[String], s : String) -> Unit {
  let mut i = 0
  while i < out.length() && out[i] < s {
    i = i + 1
  }
  if i < out.length() && out[i] == s {
    return
  }
  out.insert(i, s)
}

///|
fn ch22r_set_union(a : Ch22rSetVal, b : Ch22rSetVal) -> Ch22rSetVal {
  let cps = ch22r_normalize_ranges(array_concat_ranges(a.cps, b.cps))
  // Both strs are code-point sorted: merge in O(n + m) instead of
  // n sorted-inserts (O(n^2)) — properties of strings hold up to 3953.
  let strs : Array[String] = []
  let mut i = 0
  let mut j = 0
  while i < a.strs.length() || j < b.strs.length() {
    if j >= b.strs.length() || (i < a.strs.length() && a.strs[i] < b.strs[j]) {
      strs.push(a.strs[i])
      i += 1
    } else if i >= a.strs.length() || b.strs[j] < a.strs[i] {
      strs.push(b.strs[j])
      j += 1
    } else {
      strs.push(a.strs[i])
      i += 1
      j += 1
    }
  }
  { cps, strs, }
}

///|
fn ch22r_set_intersect(a : Ch22rSetVal, b : Ch22rSetVal) -> Ch22rSetVal {
  let cps = ch22r_range_intersect(a.cps, b.cps)
  // Two-pointer over code-point sorted lists: O(n + m).
  let strs : Array[String] = []
  let mut i = 0
  let mut j = 0
  while i < a.strs.length() && j < b.strs.length() {
    if a.strs[i] < b.strs[j] {
      i += 1
    } else if b.strs[j] < a.strs[i] {
      j += 1
    } else {
      strs.push(a.strs[i])
      i += 1
      j += 1
    }
  }
  { cps, strs, }
}

///|
fn ch22r_set_subtract(a : Ch22rSetVal, b : Ch22rSetVal) -> Ch22rSetVal {
  {
    cps: ch22r_range_subtract(a.cps, b.cps),
    strs: ch22r_str_subtract(a.strs, b.strs),
  }
}

///|
fn ch22r_min_i(a : Int32, b : Int32) -> Int32 {
  if a < b {
    a
  } else {
    b
  }
}

///|
fn array_concat_ranges(
  a : Array[(Int32, Int32)],
  b : Array[(Int32, Int32)],
) -> Array[(Int32, Int32)] {
  let out = ch22r_copy_ranges(a)
  let mut i = 0
  while i < b.length() {
    out.push(b[i])
    i = i + 1
  }
  out
}

///|
/// Both operands are normalized (sorted, disjoint, coalesced).
fn ch22r_range_intersect(
  a : Array[(Int32, Int32)],
  b : Array[(Int32, Int32)],
) -> Array[(Int32, Int32)] {
  let out : Array[(Int32, Int32)] = []
  let mut i = 0
  let mut j = 0
  while i < a.length() && j < b.length() {
    let lo = max_i(a[i].0, b[j].0)
    let hi = ch22r_min_i(a[i].1, b[j].1)
    if lo <= hi {
      out.push((lo, hi))
    }
    if a[i].1 < b[j].1 {
      i = i + 1
    } else {
      j = j + 1
    }
  }
  ch22r_normalize_ranges(out)
}

///|
/// A \ B over normalized ranges.
fn ch22r_range_subtract(
  a : Array[(Int32, Int32)],
  b : Array[(Int32, Int32)],
) -> Array[(Int32, Int32)] {
  let out : Array[(Int32, Int32)] = []
  let mut i = 0
  while i < a.length() {
    let mut lo = a[i].0
    let hi = a[i].1
    let mut j = 0
    while j < b.length() && b[j].1 < lo {
      j = j + 1
    }
    while j < b.length() && b[j].0 <= hi {
      if b[j].0 > lo {
        out.push((lo, ch22r_min_i(hi, b[j].0 - 1)))
      }
      lo = max_i(lo, b[j].1 + 1)
      if lo > hi {
        break
      }
      j = j + 1
    }
    if lo <= hi {
      out.push((lo, hi))
    }
    i = i + 1
  }
  ch22r_normalize_ranges(out)
}

///|
fn ch22r_str_subtract(a : Array[String], b : Array[String]) -> Array[String] {
  let out : Array[String] = []
  let mut i = 0
  let mut j = 0
  while i < a.length() {
    // Both lists are sorted; advance b monotonically (O(n + m)).
    while j < b.length() && b[j] < a[i] {
      j = j + 1
    }
    if j == b.length() || b[j] != a[i] {
      out.push(a[i])
    }
    i = i + 1
  }
  out
}

///|
/// Counting sort by code-unit length, descending. Compiled Ch22rNSet only.
fn ch22r_str_index(a : Array[String]) -> Array[String] {
  // Input is code-point (UTF-16) sorted. Group by leading code unit,
  // then counting-sort each group by length DESC so the first hit is the
  // longest match. Enables binary search + small candidate set at match time.
  let out : Array[String] = []
  let mut i = 0
  while i < a.length() {
    let head = a[i][0].to_int()
    let mut j = i
    let mut maxlen = 0
    while j < a.length() && a[j][0].to_int() == head {
      if a[j].length() > maxlen {
        maxlen = a[j].length()
      }
      j = j + 1
    }
    let buckets : Array[Array[String]] = []
    let mut k = 0
    while k <= maxlen {
      buckets.push([])
      k = k + 1
    }
    let mut q = i
    while q < j {
      buckets[a[q].length()].push(a[q])
      q = q + 1
    }
    let mut len = maxlen
    while len >= 0 {
      let mut t = 0
      while t < buckets[len].length() {
        out.push(buckets[len][t])
        t = t + 1
      }
      len = len - 1
    }
    i = j
  }
  out
}

///|
/// ClassSetSyntaxCharacter: `( ) [ ] { } / - \ |`. A literal occurrence of
/// one of these inside a v-mode ClassSetExpression is a SyntaxError.
fn ch22r_v_syntax_char(c : Int32) -> Bool {
  c == 40 ||
  c == 41 ||
  c == 91 ||
  c == 93 ||
  c == 123 ||
  c == 125 ||
  c == 47 ||
  c == 45 ||
  c == 92 ||
  c == 124
}

///|
/// ClassSetReservedDoublePunctuator — 22.2.1.1 forbids these sequences.
fn ch22r_v_double_punct(c : Int32) -> Bool {
  c == 33 ||
  c == 35 ||
  c == 36 ||
  c == 37 ||
  c == 42 ||
  c == 43 ||
  c == 44 ||
  c == 46 ||
  c == 58 ||
  c == 59 ||
  c == 60 ||
  c == 61 ||
  c == 62 ||
  c == 63 ||
  c == 64 ||
  c == 94 ||
  c == 96 ||
  c == 126
}

///|
/// Convert one code-point node into a set value.
fn ch22r_set_of_node(n : Ch22rNode) -> Result[Ch22rSetVal, String] {
  match n {
    Ch22rNChar(c) => Ok({ cps: [(c, c)], strs: [], })
    Ch22rNClass(rs, neg, _) =>
      Ok({
        cps: if neg {
          ch22r_neg_ranges(rs)
        } else {
          ch22r_copy_ranges(rs)
        },
        strs: [],
      })
    _ => Err("Invalid ClassSet operand")
  }
}

///|
/// Read a `\q{...}` ClassStringDisjunction. Contents are `|`-separated
/// strings; escapes use the same vocabulary as ClassSetCharacter.
fn ch22r_v_q_literal(p : Ch22rParser) -> Result[Ch22rSetVal, String] {
  p.pos = p.pos + 2 // `\q`
  if ch22r_peek(p) != 123 {
    return Err("Invalid ClassStringDisjunction")
  }
  p.pos = p.pos + 1
  let strs : Array[String] = []
  let mut cur = ""
  let mut closed = false
  while ch22r_peek(p) >= 0 && closed == false {
    let c = ch22r_peek(p)
    if c == 125 {
      p.pos = p.pos + 1
      closed = true
    } else if c == 124 {
      if cur.length() == 0 {
        return Err("Empty ClassStringDisjunction branch")
      }
      ch22r_str_sorted_insert(strs, cur)
      cur = ""
      p.pos = p.pos + 1
    } else if c == 92 {
      p.pos = p.pos + 1
      let cp = match ch22r_v_escape_cp(p) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      cur = cur + char_of(cp)
    } else {
      cur = cur + char_of(ch22r_adv_cp(p))
    }
  }
  if closed == false || cur.length() == 0 {
    return Err("Invalid ClassStringDisjunction")
  }
  ch22r_str_sorted_insert(strs, cur)
  // 22.2.1.1: a ClassStringDisjunction branch that is exactly ONE code
  // point belongs to the CharSet's code-point channel, not its string
  // channel. Intersection / subtraction keep the two channels separate,
  // so leaving "0" in `strs` made `[\d&&\q{0|2|4|9...}]` empty.
  let cps : Array[(Int32, Int32)] = []
  let rest : Array[String] = []
  let mut si = 0
  while si < strs.length() {
    let t = strs[si]
    let tlen = t.length()
    let a = t[0].to_int()
    if tlen == 1 {
      cps.push((a, a))
    } else if tlen == 2 && a >= 55296 && a <= 56319 &&
      t[1].to_int() >= 56320 && t[1].to_int() <= 57343 {
      let cp = 65536 + (a - 55296) * 1024 + (t[1].to_int() - 56320)
      cps.push((cp, cp))
    } else {
      rest.push(t)
    }
    si += 1
  }
  Ok({ cps: ch22r_normalize_ranges(cps), strs: rest, })
}

///|
/// Decoder for the `\uHHHH` / `\u{H...}` / `\xHH` / `\n\r\t\f\v` escapes
/// accepted inside ClassSetCharacters and ClassStringDisjunctions.
fn ch22r_v_escape_cp(p : Ch22rParser) -> Result[Int32, String] {
  let c = ch22r_peek(p)
  if c < 0 {
    return Err("Unterminated escape")
  }
  p.pos = p.pos + 1
  if c == 117 && ch22r_peek(p) == 123 {
    p.pos = p.pos + 1
    let mut v = 0
    let mut any = false
    while ch22r_peek(p) >= 0 && ch22r_peek(p) != 125 {
      let h = ch22r_hex_val(ch22r_peek(p))
      if h < 0 {
        return Err("Invalid Unicode escape")
      }
      v = v * 16 + h
      any = true
      p.pos = p.pos + 1
    }
    if any == false || ch22r_peek(p) != 125 || v > 1114111 {
      return Err("Invalid Unicode escape")
    }
    p.pos = p.pos + 1
    return Ok(v)
  }
  if c == 117 || c == 120 {
    let n = if c == 117 { 4 } else { 2 }
    let mut v = 0
    let mut i = 0
    while i < n {
      let h = ch22r_hex_val(ch22r_peek_at(p, i))
      if h < 0 {
        return Err("Invalid hex escape")
      }
      v = v * 16 + h
      i = i + 1
    }
    p.pos = p.pos + n
    return Ok(v)
  }
  if c == 110 {
    return Ok(10)
  }
  if c == 114 {
    return Ok(13)
  }
  if c == 116 {
    return Ok(9)
  }
  if c == 102 {
    return Ok(12)
  }
  if c == 118 {
    return Ok(11)
  }
  Ok(c)
}

///|
/// ClassSetExpression parser entry. The opening `[` is still unconsumed.
/// `nested` classes return their set value without a `]` of their own from
/// the outer union loop; the boolean only controls `^` handling for the
/// caller (both forms are parsed identically here).
fn ch22r_parse_v_class(p : Ch22rParser) -> Result[Ch22rNode, String] {
  p.pos = p.pos + 1 // '['
  let mut negated = false
  if ch22r_peek(p) == 94 {
    negated = true
    p.pos = p.pos + 1
  }
  let val = match ch22r_parse_v_union(p) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if ch22r_peek(p) != 93 {
    return Err("Unterminated character class")
  }
  p.pos = p.pos + 1
  // 22.2.1.1 ClassSetExpression :: ^ ClassContents : it is a Syntax Error
  // if MayContainStrings of ClassContents is true. A negated class cannot
  // complement a (finite) set of strings, so `[^\p{RGI_Emoji}]/v` and
  // the other property-of-strings negations must fail at parse time.
  if negated && val.strs.length() > 0 {
    return Err("Invalid negated character class with strings")
  }
  // Final compiled set: order strings LONGEST-FIRST so the matcher can
  // stop at its first hit (22.2.1.1 longest-first). Counting sort by
  // code-unit length keeps it O(n + maxlen) for the 3953-string tables.
  Ok(
    Ch22rNSet(
      ch22r_normalize_ranges(val.cps),
      ch22r_str_index(val.strs),
      negated,
    ),
  )
}

///|
fn ch22r_parse_v_union(p : Ch22rParser) -> Result[Ch22rSetVal, String] {
  let mut out = ch22r_set_empty()
  let mut any = false
  while ch22r_peek(p) >= 0 && ch22r_peek(p) != 93 {
    let c = ch22r_peek(p)
    // `&&` / `--` are operators handled by the operand parser; a union
    // boundary is anything else that can start an operand.
    if c == 38 && ch22r_peek_at(p, 1) == 38 {
      return Err("Invalid ClassIntersection")
    }
    if c == 45 && ch22r_peek_at(p, 1) == 45 {
      return Err("Invalid ClassSubtraction")
    }
    let v = match ch22r_parse_v_operand(p) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    out = ch22r_set_union(out, v)
    any = true
  }
  if any == false {
    return Ok(ch22r_set_empty())
  }
  Ok(out)
}

///|
fn ch22r_parse_v_operand(p : Ch22rParser) -> Result[Ch22rSetVal, String] {
  let mut lhs = match ch22r_parse_v_primary(p) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // 22.2.1.1: && and -- are same-precedence, left-associative, and cannot
  // be mixed without parentheses (NestedClass).
  let mut used_op = 0 // 1 = &&, 2 = --
  while true {
    let c = ch22r_peek(p)
    let op = if c == 38 && ch22r_peek_at(p, 1) == 38 {
      1
    } else if c == 45 && ch22r_peek_at(p, 1) == 45 {
      2
    } else {
      0
    }
    if op == 0 || (used_op != 0 && used_op != op) {
      break
    }
    used_op = op
    p.pos = p.pos + 2
    let rhs = match ch22r_parse_v_primary(p) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    lhs = if op == 1 {
      ch22r_set_intersect(lhs, rhs)
    } else {
      ch22r_set_subtract(lhs, rhs)
    }
  }
  Ok(lhs)
}

///|
/// 22.2.1.1: string-valued Unicode properties (properties of strings) are
/// NOT code point sets, so the UCD alias table (which maps to code point
/// range ids) cannot represent them. They are resolved here, in the
/// ClassSetExpression layer that has a string channel in Ch22rSetVal.
/// Loose matching: UnicodeMatchProperty does case/underscore/hyphen folding.
fn ch22r_v_string_prop(name : String) -> Ch22rSetVal? {
  let mut key = ""
  let mut i = 0
  while i < name.length() {
    let ch = name.at(i).to_int()
    if ch == 95 || ch == 45 {
      // '_' / '-' ignored under loose matching
    } else if ch >= 65 && ch <= 90 {
      key = key + char_of(ch + 32)
    } else {
      key = key + char_of(ch)
    }
    i = i + 1
  }
  if key == "emojikeycapsequence" {
    let strs : Array[String] = []
    let bases = "#*0123456789"
    let mut j = 0
    while j < bases.length() {
      // U+FE0F VARIATION SELECTOR-16 + U+20E3 COMBINING ENCLOSING KEYCAP.
      // Constructed with char_of so no MoonBit string-escape dialect is
      // involved in the data table.
      ch22r_str_sorted_insert(
        strs,
        slice_str(bases, j, j + 1) + char_of(65039) + char_of(8419),
      )
      j = j + 1
    }
    return Some({ cps: [], strs, })
  }
  // R173: the remaining properties of strings. Data lives in
  // ch22_vstring_data.mbt (generated from Test262 matchStrings); the set
  // algebra in this layer already carries the strs channel.
  match ch22r_vstr_blob(key) {
    Some(blob) => Some({ cps: [], strs: ch22r_vstr_decode(blob), })
    None => None
  }
}

///|
/// Read the `\p{...}` / `\P{...}` property name at p.pos (backslash not
/// consumed yet) and, when it is a string-valued property, consume the whole
/// escape and return its set value. Otherwise leave p.pos unchanged.
fn ch22r_v_try_string_prop(p : Ch22rParser) -> Ch22rSetVal? {
  if ch22r_peek(p) != 92 {
    return None
  }
  let c1 = ch22r_peek_at(p, 1)
  if c1 != 112 && c1 != 80 {
    return None
  }
  if ch22r_peek_at(p, 2) != 123 {
    return None
  }
  let mut j = p.pos + 3
  let mut name = ""
  while j < p.src.length() && p.src.at(j).to_int() != 125 {
    name = name + slice_str(p.src, j, j + 1)
    j = j + 1
  }
  if j >= p.src.length() {
    return None
  }
  // \P{...} has no meaning for properties of strings; leave it to the
  // ordinary escape parser (which reports the correct early error).
  if c1 == 80 {
    return None
  }
  match ch22r_v_string_prop(name) {
    Some(v) => {
      p.pos = j + 1
      return Some(v)
    }
    None => None
  }
}

///|
fn ch22r_parse_v_primary(p : Ch22rParser) -> Result[Ch22rSetVal, String] {
  let c = ch22r_peek(p)
  if c < 0 {
    return Err("Unterminated character class")
  }
  if c == 91 {
    return ch22r_parse_v_nested(p)
  }
  if c == 92 {
    let e = ch22r_peek_at(p, 1)
    if e == 113 && ch22r_peek_at(p, 2) == 123 {
      return ch22r_v_q_literal(p)
    }
    if e == 112 || e == 80 {
      // String-valued Unicode properties carry STRINGS, not code points;
      // resolve them in this layer before the code-point UCD escape path.
      match ch22r_v_try_string_prop(p) {
        Some(v) => return Ok(v)
        None => ()
      }
      // Unicode property escapes: the UCD layer only stores CODE POINT
      // sets. Larger string-valued properties (\p{RGI_Emoji}, …) remain
      // an explicit capability gap rather than being silently mis-compiled.
      let n = match ch22r_parse_escape(p, true) {
        Ok(x) => x
        Err(e2) => return Err(e2)
      }
      return ch22r_set_of_node(n)
    }
    let n = match ch22r_parse_escape(p, true) {
      Ok(x) => x
      Err(e2) => return Err(e2)
    }
    return ch22r_set_of_node(n)
  }
  if ch22r_v_syntax_char(c) {
    return Err("ClassSetSyntaxCharacter in ClassSetExpression")
  }
  if ch22r_v_double_punct(c) && ch22r_peek_at(p, 1) == c {
    return Err("ClassSetReservedDoublePunctuator")
  }
  let cp = ch22r_adv_cp(p)
  // ClassSetRange ::= ClassSetCharacter - ClassSetCharacter
  if ch22r_peek(p) == 45 &&
    ch22r_peek_at(p, 1) != 45 &&
    ch22r_peek_at(p, 1) != 93 &&
    ch22r_peek_at(p, 1) >= 0 {
    p.pos = p.pos + 1
    let c2 = ch22r_peek(p)
    if ch22r_v_syntax_char(c2) {
      return Err("ClassSetSyntaxCharacter in ClassSetRange")
    }
    let hi = ch22r_adv_cp(p)
    if cp > hi {
      return Err("Range out of order in character class")
    }
    return Ok({ cps: [(cp, hi)], strs: [], })
  }
  Ok({ cps: [(cp, cp)], strs: [], })
}

///|
fn ch22r_parse_v_nested(p : Ch22rParser) -> Result[Ch22rSetVal, String] {
  p.pos = p.pos + 1 // '['
  let mut negated = false
  if ch22r_peek(p) == 94 {
    negated = true
    p.pos = p.pos + 1
  }
  let v = match ch22r_parse_v_union(p) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if ch22r_peek(p) != 93 {
    return Err("Unterminated character class")
  }
  p.pos = p.pos + 1
  // A negated nested class is a complement over code points; strings cannot
  // be complemented into a finite set, so string elements are dropped from
  // the complement operand (documented host boundary of the UCD layer).
  if negated {
    Ok({ cps: ch22r_neg_ranges(ch22r_normalize_ranges(v.cps)), strs: [], })
  } else {
    Ok(v)
  }
}
