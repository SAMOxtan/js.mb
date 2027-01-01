/// ---------------------------------------------------------------------------
/// 22.2 RegExp — self-contained backtracking engine (ECMA-262 17th ed.).
///
/// A pattern is parsed into a `Ch22rNode` tree and matched by a recursive
/// continuation-passing backtracking matcher. Zero third-party dependencies:
/// the engine only uses Int/String and the shared helpers of the value layer.
///
/// Covered pattern syntax (brief section 9, ch22r): literals, `.`, character
/// classes `[a-z^…]`, escapes `\d \D \w \W \s \S \b \B \n \r \t \f \v \0
/// \xHH \uHHHH`, anchors `^` `$`, capturing / non-capturing groups `(?:…)`,
/// alternation `|`, quantifiers `* + ? {n} {n,} {n,m}` (greedy and lazy),
/// lookahead `(?=…)` `(?!…)` plus the lookbehind variants `(?<=…)` `(?<!…)`,
/// backreferences `\1..\9`, named groups `(?<name>…)` (as capturing groups),
/// and flags `d g i m s u y`.
///
/// The matcher is leftmost-first (backtracking order): the first success found
/// in quantifier preference order wins, which reproduces the ECMAScript
/// `RegExpMatcher` observable ordering (greedy before lazy, `|` left to right).

///|
/// 22.2 pattern node.
priv enum Ch22rNode {
  Ch22rNEps // empty alternative
  Ch22rNChar(Int32) // single code point literal
  Ch22rNAny // `.` (22.2.1.3 CharacterSetMatcher)
  // inclusive code point ranges + negated + "canonical" (u+i property
  // escape: membership is decided on Canonicalize(c), not on c itself)
  Ch22rNClass(Array[(Int32, Int32)], Bool, Bool)
  Ch22rNBound(Int32) // zero-width: 0 `^`, 1 `$`, 2 `\b`, 3 `\B`
  Ch22rNBack(Int32) // backreference to capture group number
  Ch22rNBackName(Array[Int32]) // \k<Name>: ALL capture indices of a duplicate name
  Ch22rNConcat(Array[Ch22rNode])
  Ch22rNAlt(Array[Ch22rNode])
  Ch22rNGroup(Int32, Ch22rNode) // capture index, -1 = non-capturing `(?:…)`
  Ch22rNRepeat(Ch22rNode, Int32, Int32, Bool) // body, min, max (-1 = unbounded), greedy
  Ch22rNLook(Ch22rNode, Int32) // body; 0 `(?=`, 1 `(?!`, 2 `(?<=`, 3 `(?<!`
  Ch22rNModifiers(Ch22rNode, Int32, Int32) // body, enable mask, disable mask
  Ch22rNSet(Array[(Int32, Int32)], Array[String], Bool) // v-mode ClassSet: cps, strings, negated
}

///|
/// Match-time context: flag snapshot plus a shared step budget so that
/// pathological patterns (catastrophic backtracking) terminate.
priv struct Ch22rCtx {
  fold : Bool // `i`
  dotall : Bool // `s`
  multiline : Bool // `m`
  unicode : Bool // `u` / `v`: match by code point, not UTF-16 code unit
  fuel : Array[Int32]
  // O(1) UTF-16 code-unit view. MoonBit `s.at(i)` walks from the string
  // start (O(i)); a linear chain over a million-code-unit generated string
  // would degrade to O(n^2). Built once per exec. `len` is cached for the
  // same reason: the matcher must NEVER call `s.length()` / `s.at(i)` on
  // the hot per-code-unit path.
  units : ArrayView[UInt16]
  len : Int32
  // 22.2.2.4 backward matching: assertions are evaluated on the ORIGINAL
  // input at index (orig_pos - mirrored_index), not on the mirrored prefix.
  backward : Bool
  orig_units : ArrayView[UInt16]
  orig_pos : Int32
}

///|
/// A compiled program: the pattern tree plus the flag-derived match modes.
priv struct Ch22rProg {
  node : Ch22rNode
  ngroup : Int32
  fold : Bool
  dotall : Bool
  multiline : Bool
  unicode : Bool
  anchored : Bool
}

// ---------------------------------------------------------------------------
// Character-class helpers.

///|
fn ch22r_lower(c : Int32) -> Int32 {
  if c >= 65 && c <= 90 {
    c + 32
  } else if c == 383 {
    // U+017F LATIN SMALL LETTER LONG S: SimpleCaseFolding -> "s".
    115
  } else if c == 8490 {
    // U+212A KELVIN SIGN: SimpleCaseFolding -> "k".
    107
  } else if c == 8147 {
    // Full case folding equivalence classes (22.2.2.9 +UnicodeMode
    // +IgnoreCase): U+1FD3 folds to U+0390, U+1FE3 to U+03B0.
    912
  } else if c == 8163 {
    944
  } else if c == 64262 {
    // U+FB06 LATIN SMALL LIGATURE ST folds to U+FB05 (long s t).
    64261
  } else {
    c
  }
}

///|
fn ch22r_upper(c : Int32) -> Int32 {
  if c >= 97 && c <= 122 {
    c - 32
  } else if c == 383 {
    // Canonicalize's uppercase twin; WordCharacters in /iu includes
    // U+017F and U+212A, so \w / \b must see them as word chars.
    83
  } else if c == 8490 {
    75
  } else if c == 912 {
    // Inverse twin: U+0390 <-> U+1FD3 for ch22r_range_has' CaseClosure.
    8147
  } else if c == 944 {
    8163
  } else if c == 64261 {
    64262
  } else {
    c
  }
}

///|
/// 22.2.2.8 Canonicalize: Unicode SimpleCaseFolding applies ONLY with the
/// u/v flag. Without it the fold is ASCII-only (u-case-mapping.js:
/// /\u212a/i must NOT match "k"), while /iu still uses full folding.
fn ch22r_canonical(c : Int32, uni : Bool) -> Int32 {
  if uni {
    ch22r_lower(c)
  } else if c >= 65 && c <= 90 {
    c + 32
  } else {
    c
  }
}

///|
fn ch22r_canonical_up(c : Int32, uni : Bool) -> Int32 {
  if uni {
    ch22r_upper(c)
  } else if c >= 97 && c <= 122 {
    c - 32
  } else {
    c
  }
}

///|
fn ch22r_is_line_terminator(c : Int32) -> Bool {
  c == 10 || c == 13 || c == 8232 || c == 8233
}

///|
/// 22.2.1.1 SyntaxCharacter: ^ $ \ . * + ? ( ) [ ] { } |
fn ch22r_is_syntax_char(c : Int32) -> Bool {
  c == 94 ||
  c == 36 ||
  c == 92 ||
  c == 46 ||
  c == 42 ||
  c == 43 ||
  c == 63 ||
  c == 40 ||
  c == 41 ||
  c == 91 ||
  c == 93 ||
  c == 123 ||
  c == 125 ||
  c == 124
}

///|
fn ch22r_is_digit(c : Int32) -> Bool {
  c >= 48 && c <= 57
}

///|
fn ch22r_is_word(c : Int32) -> Bool {
  (c >= 48 && c <= 57) ||
  (c >= 65 && c <= 90) ||
  (c >= 97 && c <= 122) ||
  c == 95
}

///|
fn ch22r_is_hex(c : Int32) -> Bool {
  (c >= 48 && c <= 57) || (c >= 65 && c <= 70) || (c >= 97 && c <= 102)
}

///|
fn ch22r_hex_val(c : Int32) -> Int32 {
  if c >= 48 && c <= 57 {
    c - 48
  } else if c >= 65 && c <= 70 {
    c - 55
  } else {
    c - 87
  }
}

///|
/// Case-aware equality of two code points (flag `i`, ASCII folding).
fn ch22r_char_eq(a : Int32, b : Int32, fold : Bool, uni : Bool) -> Bool {
  a == b || (fold && ch22r_canonical(a, uni) == ch22r_canonical(b, uni))
}

///|
/// O(log n) membership over sorted inclusive ranges. UCD property sets can
/// hold thousands of ranges while a generated test string holds a million
/// code points; the old linear scan made those cases quadratic.
fn ch22r_in_ranges(rs : Array[(Int32, Int32)], c : Int32) -> Bool {
  let mut lo = 0
  let mut hi = rs.length() - 1
  while lo <= hi {
    let mid = (lo + hi) / 2
    if c < rs[mid].0 {
      hi = mid - 1
    } else if c > rs[mid].1 {
      lo = mid + 1
    } else {
      return true
    }
  }
  false
}

///|
fn ch22r_range_has(
  rs : Array[(Int32, Int32)],
  c : Int32,
  fold : Bool,
  uni : Bool,
) -> Bool {
  if ch22r_in_ranges(rs, c) {
    return true
  }
  if fold == false {
    return false
  }
  if ch22r_in_ranges(rs, ch22r_canonical(c, uni)) {
    return true
  }
  ch22r_in_ranges(rs, ch22r_canonical_up(c, uni))
}

///|
fn ch22r_class_has(
  rs : Array[(Int32, Int32)],
  negated : Bool,
  c : Int32,
  fold : Bool,
  canonical : Bool,
  uni : Bool,
) -> Bool {
  // 22.2.1.1 CompileToCharSet [+UnicodeMode][+IgnoreCase]: a Unicode
  // property escape's CharSet is { c : Canonicalize(rer, c) is in A }.
  // Fold ONLY the subject (SimpleCaseFolding via ch22r_lower); expanding
  // the pattern's ranges with upper(c) would put "A" back into Lu.
  // Ordinary classes keep ch22r_range_has' CaseClosure behaviour, which
  // is what makes \W/iu reject U+017F and U+212A.
  let hit = if canonical && fold && negated == false {
    ch22r_range_has(rs, c, fold, uni)
  } else if canonical && fold {
    ch22r_in_ranges(rs, ch22r_canonical(c, uni))
  } else {
    ch22r_range_has(rs, c, fold, uni)
  }
  if negated {
    hit == false
  } else {
    hit
  }
}

///|
fn ch22r_digit_ranges() -> Array[(Int32, Int32)] {
  [(48, 57)]
}

///|
fn ch22r_word_ranges() -> Array[(Int32, Int32)] {
  [(48, 57), (65, 90), (95, 95), (97, 122)]
}

///|
/// \s WhiteSpace + LineTerminator (7.2.3).
fn ch22r_space_ranges() -> Array[(Int32, Int32)] {
  [
    (9, 13),
    (32, 32),
    (160, 160),
    (5760, 5760),
    (8192, 8202),
    (8232, 8233),
    (8239, 8239),
    (8287, 8287),
    (12288, 12288),
    (65279, 65279),
  ]
}

///|
/// Sort + coalesce a range set so `ch22r_in_ranges` can binary search it.
/// Character classes merge items from several sources in insertion order,
/// so the invariant is enforced exactly once at class construction.
fn max_i(a : Int32, b : Int32) -> Int32 {
  if a > b {
    a
  } else {
    b
  }
}

///|
fn ch22r_normalize_ranges(rs : Array[(Int32, Int32)]) -> Array[(Int32, Int32)] {
  let a = ch22r_copy_ranges(rs)
  let mut i = 1
  while i < a.length() {
    let v = a[i]
    let mut j = i - 1
    while j >= 0 && a[j].0 > v.0 {
      a[j + 1] = a[j]
      j = j - 1
    }
    a[j + 1] = v
    i = i + 1
  }
  let out : Array[(Int32, Int32)] = []
  let mut k = 0
  while k < a.length() {
    if out.length() > 0 && a[k].0 <= out[out.length() - 1].1 + 1 {
      let last = out[out.length() - 1]
      out[out.length() - 1] = (last.0, max_i(last.1, a[k].1))
    } else {
      out.push(a[k])
    }
    k = k + 1
  }
  out
}

///|
fn ch22r_copy_ranges(rs : Array[(Int32, Int32)]) -> Array[(Int32, Int32)] {
  let out : Array[(Int32, Int32)] = []
  let mut i = 0
  while i < rs.length() {
    out.push(rs[i])
    i = i + 1
  }
  out
}

///|
/// Complement of a range set over 0..0x10FFFF (for `\D \W \S` inside a class).
fn ch22r_neg_ranges(rs : Array[(Int32, Int32)]) -> Array[(Int32, Int32)] {
  let sorted = ch22r_copy_ranges(rs)
  let mut i = 1
  while i < sorted.length() {
    let mut j = i
    while j > 0 && sorted[j - 1].0 > sorted[j].0 {
      let t = sorted[j - 1]
      sorted[j - 1] = sorted[j]
      sorted[j] = t
      j = j - 1
    }
    i = i + 1
  }
  let out : Array[(Int32, Int32)] = []
  let mut cur = 0
  let mut k = 0
  while k < sorted.length() {
    let a = sorted[k].0
    let b = sorted[k].1
    if a > cur {
      out.push((cur, a - 1))
    }
    if b >= cur {
      cur = b + 1
    }
    k = k + 1
  }
  if cur <= 1114111 {
    out.push((cur, 1114111))
  }
  out
}

///|
fn ch22r_copy_caps(caps : Array[Int32]) -> Array[Int32] {
  let out : Array[Int32] = []
  let mut i = 0
  while i < caps.length() {
    out.push(caps[i])
    i = i + 1
  }
  out
}

///|
/// Capture slot array: two Ints per group (start, end), -1 = unmatched.
fn ch22r_new_caps(ngroup : Int32) -> Array[Int32] {
  let out : Array[Int32] = []
  let mut i = 0
  while i < ngroup * 2 {
    out.push(-1)
    i = i + 1
  }
  out
}

// ---------------------------------------------------------------------------
// 22.2.1 Pattern grammar: recursive-descent parser producing Ch22rNode.

///|
priv struct Ch22rParser {
  mut pos : Int32
  mut ngroup : Int32
  // NCapturingParens: total capturing parens in the WHOLE pattern,
  // pre-scanned so a forward DecimalEscape can be a backreference.
  total_groups : Int32
  src : String
  unicode : Bool
  vmode : Bool
  // GroupName -> capturing-paren index, pre-scanned so a \k<name>
  // forward reference resolves to the group declared later in the pattern.
  names : Array[(String, Int32)]
}

///|
fn ch22r_peek(p : Ch22rParser) -> Int32 {
  if p.pos >= 0 && p.pos < p.src.length() {
    p.src.at(p.pos).to_int()
  } else {
    -1
  }
}

///|
fn ch22r_peek_at(p : Ch22rParser, off : Int32) -> Int32 {
  let i = p.pos + off
  if i >= 0 && i < p.src.length() {
    p.src.at(i).to_int()
  } else {
    -1
  }
}

///|
fn ch22r_adv(p : Ch22rParser) -> Int32 {
  let c = ch22r_peek(p)
  p.pos = p.pos + 1
  c
}

///|
/// 22.2.1 ParsePattern with the [+U] grammar parameter: SourceCharacter is
/// a Unicode code point, so an astral character in the pattern (or in a
/// CharacterClass) is ONE class item / atom, not two surrogate code units.
fn ch22r_peek_cp(p : Ch22rParser) -> Int32 {
  let c = ch22r_peek(p)
  if p.unicode && c >= 55296 && c <= 56319 {
    let lo = ch22r_peek_at(p, 1)
    if lo >= 56320 && lo <= 57343 {
      return 65536 + (c - 55296) * 1024 + (lo - 56320)
    }
  }
  c
}

///|
fn ch22r_adv_cp(p : Ch22rParser) -> Int32 {
  let cp = ch22r_peek_cp(p)
  p.pos = p.pos + (if cp > 65535 { 2 } else { 1 })
  cp
}

///|
/// Disjunction :: Alternative ('|' Alternative)*
fn ch22r_parse_alt(p : Ch22rParser) -> Result[Ch22rNode, String] {
  let branches : Array[Ch22rNode] = []
  let first = match ch22r_parse_seq(p) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  branches.push(first)
  while ch22r_peek(p) == 124 {
    p.pos = p.pos + 1
    let b = match ch22r_parse_seq(p) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    branches.push(b)
  }
  if branches.length() == 1 {
    return Ok(branches[0])
  }
  Ok(Ch22rNAlt(branches))
}

///|
/// Alternative :: Term*
fn ch22r_parse_seq(p : Ch22rParser) -> Result[Ch22rNode, String] {
  let items : Array[Ch22rNode] = []
  let mut c = ch22r_peek(p)
  while c >= 0 && c != 124 && c != 41 {
    let node = match ch22r_parse_piece(p) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    items.push(node)
    c = ch22r_peek(p)
  }
  if items.length() == 0 {
    return Ok(Ch22rNEps)
  }
  if items.length() == 1 {
    return Ok(items[0])
  }
  Ok(Ch22rNConcat(items))
}

///|
/// Quantifier :: * + ? {n} {n,} {n,m} (Annex B: a malformed `{…}` is literal).
fn ch22r_read_quant(p : Ch22rParser) -> Result[(Int32, Int32)?, String] {
  let c = ch22r_peek(p)
  if c == 42 {
    p.pos = p.pos + 1
    return Ok(Some((0, -1)))
  }
  if c == 43 {
    p.pos = p.pos + 1
    return Ok(Some((1, -1)))
  }
  if c == 63 {
    p.pos = p.pos + 1
    return Ok(Some((0, 1)))
  }
  if c != 123 {
    return Ok(None)
  }
  let save = p.pos
  p.pos = p.pos + 1
  // 11.8.3.1: the MV of DecimalDigits is a mathematical value (2**53-1
  // in quantifier-integer-limit.js), NOT an Int32. Accumulating in Int32
  // wraps a 16-digit prefix into a small/negative bound, turning b{2**53-1}
  // into b{0} (empty-string match) or a bogus out-of-order SyntaxError.
  let mut n1 = 0.0
  let mut d1 = 0
  while ch22r_is_digit(ch22r_peek(p)) {
    n1 = n1 * 10.0 + (ch22r_adv(p) - 48).to_double()
    d1 = d1 + 1
  }
  if d1 == 0 {
    if p.unicode && p.vmode == false {
      return Err("Incomplete quantifier")
    }
    p.pos = save
    return Ok(None)
  }
  let mut n2 = 0.0
  let mut d2 = 0
  let mut open_end = true
  if ch22r_peek(p) == 44 {
    p.pos = p.pos + 1
    open_end = false
    while ch22r_is_digit(ch22r_peek(p)) {
      n2 = n2 * 10.0 + (ch22r_adv(p) - 48).to_double()
      d2 = d2 + 1
    }
  }
  if ch22r_peek(p) != 125 {
    if p.unicode && p.vmode == false {
      return Err("Incomplete quantifier")
    }
    p.pos = save
    return Ok(None)
  }
  p.pos = p.pos + 1
  // Check ordering in the exact Double domain BEFORE clamping, so a
  // genuine `{big,small}` still throws even when both exceed Int32.
  if open_end == false && d2 > 0 && n2 < n1 {
    return Err("Numbers out of order in {} quantifier")
  }
  let i1 = if n1 > 2147483647.0 { 2147483647 } else { n1.to_int() }
  let i2 = if n2 > 2147483647.0 { 2147483647 } else { n2.to_int() }
  let max = if open_end { i1 } else if d2 == 0 { -1 } else { i2 }
  Ok(Some((i1, max)))
}

///|
/// Term :: Atom Quantifier?
fn ch22r_parse_piece(p : Ch22rParser) -> Result[Ch22rNode, String] {
  let atom = match ch22r_parse_atom(p) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let q = match ch22r_read_quant(p) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  // 22.2.1.1 [+U]: B.1.4's "ExtendedTerm :: QuantifiableAssertion
  // Quantifier" is [~U] only, so a lookahead/lookbehind cannot carry a
  // quantifier in u mode.
  if p.unicode && p.vmode == false && q is Some(_) {
    match atom {
      Ch22rNLook(_, _) => return Err("Nothing to repeat")
      _ => ()
    }
  }
  match q {
    None => Ok(atom)
    Some(pair) => {
      let mut greedy = true
      if ch22r_peek(p) == 63 {
        p.pos = p.pos + 1
        greedy = false
      }
      // `a**` / `a*+` quantify a quantifier — 22.2.1 "Nothing to repeat".
      let qc = ch22r_peek(p)
      if qc == 42 || qc == 43 || qc == 63 {
        return Err("Nothing to repeat")
      }
      // 22.2.1.1 / S15.10.1_A1_T13..T16: a SECOND quantifier in {...}
      // form (x{1}{1,}) is also "Nothing to repeat", not an Annex B
      // literal "{". Only a COMPLETE QuantifierPrefix counts: an
      // incomplete "{1", a bare "{" or "{}" stays a PatternCharacter,
      // so the [~U] literal-bracket behaviour is untouched.
      if qc == 123 {
        let qsave = p.pos
        let q2 = match ch22r_read_quant(p) {
          Ok(x) => x
          Err(_) => None
        }
        if q2 is Some(_) {
          return Err("Nothing to repeat")
        }
        p.pos = qsave
      }
      Ok(Ch22rNRepeat(atom, pair.0, pair.1, greedy))
    }
  }
}

///|
/// Atom: group / class / `.` / anchors / escapes / literal.
fn ch22r_parse_atom(p : Ch22rParser) -> Result[Ch22rNode, String] {
  let c = ch22r_peek(p)
  if c < 0 {
    return Err("Unexpected end of pattern")
  }
  if c == 40 {
    p.pos = p.pos + 1
    let mut capture = true
    let mut look = -1
    if ch22r_peek(p) == 63 {
      p.pos = p.pos + 1
      let c2 = ch22r_peek(p)
      if c2 == 58 {
        p.pos = p.pos + 1
        capture = false
      } else if c2 == 61 {
        p.pos = p.pos + 1
        look = 0
      } else if c2 == 33 {
        p.pos = p.pos + 1
        look = 1
      } else if c2 == 60 {
        let c3 = ch22r_peek_at(p, 1)
        if c3 == 61 {
          p.pos = p.pos + 2
          look = 2
        } else if c3 == 33 {
          p.pos = p.pos + 2
          look = 3
        } else {
          // `(?<name>…)` — treated as a capturing group (names unused).
          p.pos = p.pos + 1
          while ch22r_peek(p) >= 0 && ch22r_peek(p) != 62 {
            p.pos = p.pos + 1
          }
          if ch22r_peek(p) != 62 {
            return Err("Unterminated group name")
          }
          p.pos = p.pos + 1
        }
      } else if c2 == 105 || c2 == 109 || c2 == 115 || c2 == 45 {
        // 22.2.1.1 GroupSpecifier ::= Modifiers — `(?ims-ims:Disjunction)`.
        // Only the enable/disable MASKS are stored; the effective flags are
        // resolved against the immediately enclosing modifier scope at
        // match time (a nested modifier group may already have changed i/m/s).
        let mut add = 0
        let mut rem = 0
        let mut dash = false
        let mut colon = false
        while ch22r_peek(p) >= 0 && colon == false {
          let mc = ch22r_peek(p)
          if mc == 58 {
            p.pos = p.pos + 1
            colon = true
          } else if mc == 45 {
            if dash {
              return Err("Invalid group modifiers")
            }
            dash = true
            p.pos = p.pos + 1
          } else {
            let bit = if mc == 105 {
              1
            } else if mc == 109 {
              2
            } else if mc == 115 {
              4
            } else {
              0
            }
            if bit == 0 || (add & bit) != 0 || (rem & bit) != 0 {
              return Err("Invalid group modifiers")
            }
            if dash {
              rem = rem | bit
            } else {
              add = add | bit
            }
            p.pos = p.pos + 1
          }
        }
        if colon == false || (add | rem) == 0 {
          // 22.2.1.1: Modifiers must contain at least one [ims] letter.
          // `(?-:a)` is a SyntaxError (not an empty modifier group).
          return Err("Invalid group modifiers")
        }
        capture = false
        let inner = match ch22r_parse_alt(p) {
          Ok(v) => v
          Err(e) => return Err(e)
        }
        if ch22r_peek(p) != 41 {
          return Err("Unterminated group")
        }
        p.pos = p.pos + 1
        return Ok(Ch22rNModifiers(inner, add, rem))
      } else {
        return Err("Invalid group")
      }
    }
    let mut g = -1
    if capture && look < 0 {
      p.ngroup = p.ngroup + 1
      g = p.ngroup
    }
    let inner = match ch22r_parse_alt(p) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    if ch22r_peek(p) != 41 {
      return Err("Unterminated group")
    }
    p.pos = p.pos + 1
    if look >= 0 {
      return Ok(Ch22rNLook(inner, look))
    }
    return Ok(Ch22rNGroup(g, inner))
  }
  if c == 91 {
    return ch22r_parse_class(p)
  }
  if c == 46 {
    p.pos = p.pos + 1
    return Ok(Ch22rNAny)
  }
  if c == 94 {
    p.pos = p.pos + 1
    return Ok(Ch22rNBound(0))
  }
  if c == 36 {
    p.pos = p.pos + 1
    return Ok(Ch22rNBound(1))
  }
  if c == 92 {
    return ch22r_parse_escape(p, false)
  }
  if c == 42 || c == 43 || c == 63 {
    return Err("Nothing to repeat")
  }
  if c == 41 {
    return Err("Unmatched ')'")
  }
  // 22.2.1.1 PatternCharacter[+U] :: SourceCharacter but not
  // SyntaxCharacter. B.1.4's "Atom[U] :: PatternCharacter" extension is
  // [~U] only, so a standalone `]`, `{` or `}` is a SyntaxError under u.
  if p.unicode && p.vmode == false && (c == 93 || c == 123 || c == 125) {
    return Err("Lone quantifier bracket")
  }
  Ok(Ch22rNChar(ch22r_adv_cp(p)))
}

///|
/// ClassAtom escape handling shared by class ranges and Atom.
fn ch22r_parse_escape(
  p : Ch22rParser,
  in_class : Bool,
) -> Result[Ch22rNode, String] {
  p.pos = p.pos + 1 // '\'
  let c = ch22r_adv(p)
  if c < 0 {
    return Err("Trailing backslash")
  }
  if in_class && ch22r_is_digit(c) {
    // Legacy octal inside a class: `[\1]` is code point 1 ([~U] only).
    // ClassEscape[+U] has no DecimalEscape alternative; `\0` (NUL) is
    // still legal as CharacterEscape[+U].
    if p.unicode && p.vmode == false && c != 48 {
      return Err("Invalid decimal escape")
    }
    // CharacterEscape[+U] :: `0` [lookahead ∉ DecimalDigit]; `[\00]`
    // is a legacy octal sequence, not a NUL followed by a literal `0`.
    if p.unicode && p.vmode == false && ch22r_is_digit(ch22r_peek(p)) {
      return Err("Invalid decimal escape")
    }
    // B.1.4 LegacyOctalEscapeSequence inside a class is a LONGEST
    // match (3 digits for a 0-3 lead, 2 for a 4-7 lead), capped at 255.
    // Taking only one digit left the '2' of `\12` as a separate atom and
    // turned `[\12-\14]` into a reversed range. `\8`/`\9` are not
    // octal: IdentityEscape[~U] keeps the literal character.
    if p.unicode == false {
      if c >= 56 {
        return Ok(Ch22rNChar(c))
      }
      let mut v = c - 48
      let mut used = 1
      let max_used = if c <= 51 { 3 } else { 2 }
      while used < max_used && ch22r_peek(p) >= 48 && ch22r_peek(p) <= 55 {
        let nv = v * 8 + (ch22r_peek(p) - 48)
        if nv > 255 {
          break
        }
        v = nv
        p.pos = p.pos + 1
        used = used + 1
      }
      return Ok(Ch22rNChar(v))
    }
    return Ok(Ch22rNChar(c - 48))
  }
  if ch22r_is_digit(c) && c != 48 {
    // \1..\9 backreference (multi-digit while the group exists).
    let mut g = c - 48
    while ch22r_is_digit(ch22r_peek(p)) {
      let nv = g * 10 + ch22r_peek(p) - 48
      if nv > p.total_groups {
        break
      }
      p.pos = p.pos + 1
      g = nv
    }
    // 22.2.1.1 [+U] DecimalEscape: the value must not exceed
    // NCapturingParens. Without this, `\9` with no groups silently
    // becomes a never-matching backreference instead of a SyntaxError.
    if p.unicode && p.vmode == false && g > p.total_groups {
      return Err("Invalid backreference")
    }
    if g > p.total_groups {
      // B.1.4: no NCapturingParens for this DecimalEscape, so it is not
      // a backreference. [~U] takes LegacyOctalEscapeSequence (longest
      // match: 3 digits for a 0-3 lead, 2 for a 4-7 lead); \8 / \9
      // fall through to IdentityEscape, i.e. their own literal char.
      if p.unicode == false && c <= 55 {
        let mut v = c - 48
        let mut used = 1
        let max_used = if c <= 51 { 3 } else { 2 }
        while used < max_used && ch22r_peek(p) >= 48 && ch22r_peek(p) <= 55 {
          let nv = v * 8 + (ch22r_peek(p) - 48)
          if nv > 255 {
            break
          }
          v = nv
          p.pos = p.pos + 1
          used = used + 1
        }
        return Ok(Ch22rNChar(v))
      }
      return Ok(Ch22rNChar(c))
    }
    return Ok(Ch22rNBack(g))
  }
  if c == 100 {
    return Ok(Ch22rNClass(ch22r_digit_ranges(), false, false))
  }
  if c == 68 {
    return Ok(Ch22rNClass(ch22r_digit_ranges(), true, false))
  }
  if c == 119 {
    return Ok(Ch22rNClass(ch22r_word_ranges(), false, false))
  }
  if c == 87 {
    return Ok(Ch22rNClass(ch22r_word_ranges(), true, false))
  }
  if c == 115 {
    return Ok(Ch22rNClass(ch22r_space_ranges(), false, false))
  }
  if c == 83 {
    return Ok(Ch22rNClass(ch22r_space_ranges(), true, false))
  }
  if c == 98 {
    if in_class {
      return Ok(Ch22rNChar(8)) // backspace inside a class
    }
    return Ok(Ch22rNBound(2))
  }
  if c == 66 {
    if in_class {
      return Err("Invalid escape")
    }
    return Ok(Ch22rNBound(3))
  }
  if c == 110 {
    return Ok(Ch22rNChar(10))
  }
  if c == 114 {
    return Ok(Ch22rNChar(13))
  }
  if c == 116 {
    return Ok(Ch22rNChar(9))
  }
  if c == 102 {
    return Ok(Ch22rNChar(12))
  }
  if c == 118 {
    return Ok(Ch22rNChar(11))
  }
  if c == 48 {
    // 22.2.1.1 [+U] CharacterEscape :: `0` [lookahead ∉ DecimalDigit].
    // `\00` under u is an Annex B legacy octal escape, thus SyntaxError.
    if p.unicode && p.vmode == false && ch22r_is_digit(ch22r_peek(p)) {
      return Err("Invalid decimal escape")
    }
    // B.1.4 LegacyOctalEscapeSequence with a leading 0: `	1` is
    // 011 (tab) + "1", not NUL + "111". Longest 3-digit match, [~U].
    if p.unicode == false && ch22r_peek(p) >= 48 && ch22r_peek(p) <= 55 {
      let mut v = 0
      let mut used = 1
      while used < 3 && ch22r_peek(p) >= 48 && ch22r_peek(p) <= 55 {
        v = v * 8 + (ch22r_peek(p) - 48)
        p.pos = p.pos + 1
        used = used + 1
      }
      return Ok(Ch22rNChar(v))
    }
    return Ok(Ch22rNChar(0))
  }
  if c == 120 {
    // \xHH; a malformed pair degrades to IdentityEscape `x` (Annex B).
    let h1 = ch22r_peek(p)
    let h2 = ch22r_peek_at(p, 1)
    if ch22r_is_hex(h1) && ch22r_is_hex(h2) {
      let v = ch22r_hex_val(h1) * 16 + ch22r_hex_val(h2)
      p.pos = p.pos + 2
      return Ok(Ch22rNChar(v))
    }
    if p.unicode && p.vmode == false {
      return Err("Invalid hex escape")
    }
    return Ok(Ch22rNChar(120))
  }
  if c == 117 {
    if ch22r_peek(p) == 123 {
      p.pos = p.pos + 1
      let mut v = 0
      let mut d = 0
      while ch22r_is_hex(ch22r_peek(p)) {
        v = v * 16 + ch22r_hex_val(ch22r_adv(p))
        d = d + 1
      }
      if ch22r_peek(p) != 125 || d == 0 || v > 1114111 {
        return Err("Invalid Unicode escape")
      }
      p.pos = p.pos + 1
      return Ok(Ch22rNChar(v))
    }
    let mut v = 0
    let mut ok = true
    let mut i = 0
    while i < 4 {
      let h = ch22r_peek_at(p, i)
      if ch22r_is_hex(h) == false {
        ok = false
      } else {
        v = v * 16 + ch22r_hex_val(h)
      }
      i = i + 1
    }
    if ok {
      p.pos = p.pos + 4
      // 22.2.1.1 [+U]: two consecutive `\u` surrogate escapes denote ONE
      // code point, exactly like an astral SourceCharacter.
      if p.unicode &&
        v >= 55296 &&
        v <= 56319 &&
        ch22r_peek(p) == 92 &&
        ch22r_peek_at(p, 1) == 117 {
        p.pos = p.pos + 2
        let mut lo = 0
        let mut lok = true
        let mut j = 0
        while j < 4 {
          let h = ch22r_peek_at(p, j)
          if ch22r_is_hex(h) == false {
            lok = false
          } else {
            lo = lo * 16 + ch22r_hex_val(h)
          }
          j = j + 1
        }
        if lok && lo >= 56320 && lo <= 57343 {
          p.pos = p.pos + 4
          return Ok(Ch22rNChar(65536 + (v - 55296) * 1024 + (lo - 56320)))
        }
        p.pos = p.pos - 2
      }
      return Ok(Ch22rNChar(v))
    }
    if p.unicode && p.vmode == false {
      return Err("Invalid Unicode escape")
    }
    return Ok(Ch22rNChar(117))
  }
  if c == 99 {
    // \cX control escape.
    let c2 = ch22r_peek(p)
    if (c2 >= 65 && c2 <= 90) || (c2 >= 97 && c2 <= 122) {
      p.pos = p.pos + 1
      return Ok(Ch22rNChar(ch22r_lower(c2) - 96))
    }
    // B.1.4 ClassEscape :: c ClassControlLetter (DecimalDigit | _).
    // The matched code point is i % 32 (e.g. \c0 -> 0x10, \c_ -> 0x1f).
    if in_class && p.unicode == false && (ch22r_is_digit(c2) || c2 == 95) {
      p.pos = p.pos + 1
      return Ok(Ch22rNChar(c2 % 32))
    }
    if p.unicode && p.vmode == false {
      return Err("Invalid control escape")
    }
    // B.1.4 Annex B: in [~U] code a `\c` NOT followed by a
    // ControlLetter (or, in a class, a ClassControlLetter) is an
    // IdentityEscape matching the literal `\` followed by the
    // PatternCharacter / ClassAtom `c`. Returning only Ch22rNChar(99)
    // dropped the backslash, so `\cА` matched "cА" instead of "\\cА"
    // (RegExp-control-escape-russian-letter.js) and `[\cА]` lacked
    // both `\` and the following letter
    // (RegExp-invalid-control-escape-character-class.js).
    if p.unicode == false && p.vmode == false {
      if in_class {
        return Ok(Ch22rNClass([(92, 92), (99, 99)], false, false))
      }
      // Rewind past the `c`: the `\` is an Annex B IdentityEscape Atom,
      // while `c` must be parsed as a SEPARATE PatternCharacter by the
      // enclosing seq, so a following quantifier binds to `c` only
      // (`\c*` == literal `\` + `c*`, NOT (`\c`)*). Returning a
      // Concat made the whole pair quantifiable and matched the empty
      // string everywhere (RegExp-control-escape-russian-letter.js).
      p.pos = p.pos - 1
      return Ok(Ch22rNChar(92))
    }
    return Ok(Ch22rNChar(99))
  }
  if c == 107 &&
    in_class == false &&
    ch22r_peek(p) == 60 &&
    (p.unicode || p.names.length() > 0) {
    // B.1.4 / 22.2.1.1: `\k<Name>` is a named backreference ONLY when
    // the pattern has named capturing groups (or is +U, where a bare \k
    // is an invalid IdentityEscape anyway). In a [~U] pattern without
    // any group name, `\k` is an Annex B IdentityEscape: the literal
    // character "k" followed by ordinary `<...>` pattern text
    // (String/prototype/split/separator-regexp.js, /\k<x>/).
    // 22.2.1.1 AtomEscape :: `\k` GroupName. The name-to-index table
    // was pre-scanned, so forward references resolve as well. An unset
    // group backreference matches the empty string (Ch22rNBack), which
    // is exactly the spec behaviour of \k<a> before (?<a>...).
    p.pos = p.pos + 1
    let mut nm = ""
    while ch22r_peek(p) >= 0 && ch22r_peek(p) != 62 {
      nm = nm + char_of(ch22r_adv(p))
    }
    if ch22r_peek(p) != 62 || nm.length() == 0 {
      return Err("Invalid named backreference")
    }
    p.pos = p.pos + 1
    // 22.2.2.1: a name may be defined by several disjoint capturing
    // groups (duplicate named groups). Collect EVERY index in source
    // order; resolving only the first makes an unset group win.
    let gs : Array[Int32] = []
    let mut nj = 0
    while nj < p.names.length() {
      if p.names[nj].0 == ch22r_group_name_value(nm) {
        gs.push(p.names[nj].1)
      }
      nj = nj + 1
    }
    if gs.length() == 0 {
      return Err("Invalid named backreference")
    }
    if gs.length() == 1 {
      return Ok(Ch22rNBack(gs[0]))
    }
    return Ok(Ch22rNBackName(gs))
  }
  if c == 112 || c == 80 {
    // 22.2.1.1: without u/v, `\p` / `\P` are Annex B IdentityEscapes
    // (the following `{` is then ordinary pattern text). With u/v they
    // are Unicode property escapes resolved through the UCD data layer.
    if p.unicode == false || ch22r_peek(p) != 123 {
      if p.unicode && p.vmode == false {
        return Err("Invalid Unicode property escape")
      }
      return Ok(Ch22rNChar(c))
    }
    p.pos = p.pos + 1
    let mut name = ""
    while ch22r_peek(p) >= 0 && ch22r_peek(p) != 125 {
      name = name + char_of(ch22r_adv(p))
    }
    if ch22r_peek(p) != 125 {
      return Err("Invalid Unicode property escape")
    }
    p.pos = p.pos + 1
    // 22.2.1.1 / 22.2.1.3: in +UnicodeSets mode a property of STRINGS
    // carries a set of strings, not code points. The v-mode class parser
    // already owns that data layer, so reuse it here for the class-external
    // `\p{Basic_Emoji}` form instead of falling through to the code-point
    // UCD lookup (which would either reject the name or match wrong chars).
    if p.vmode && c == 112 {
      match ch22r_v_string_prop(name) {
        Some(v) => return Ok(Ch22rNSet(v.cps, v.strs, false))
        None => ()
      }
    }
    let id = ch22_unicode_prop_lookup(name)
    if id < 0 {
      return Err("Invalid Unicode property escape")
    }
    let rs : Array[(Int32, Int32)] = []
    ch22_unicode_decode_set(id, rs)
    return Ok(Ch22rNClass(rs, c == 80, p.unicode && p.vmode == false))
  }
  // 22.2.1.1 IdentityEscape[+U] :: SyntaxCharacter | `/`.
  // SyntaxCharacter is one of ^ $ \ . * + ? ( ) [ ] { } |.
  // B.1.4's "SourceCharacter but not c" is [~U] only.
  if p.unicode &&
    p.vmode == false &&
    ch22r_is_syntax_char(c) == false &&
    c != 47 {
    return Err("Invalid identity escape")
  }
  Ok(Ch22rNChar(c))
}

///|
/// ClassRanges: `[` `^`? (item (`-` item)?)* `]` (strict `]` closing; use
/// `\]` for a literal right bracket).
fn ch22r_parse_class(p : Ch22rParser) -> Result[Ch22rNode, String] {
  if p.vmode {
    // 22.2.1.1 [+UnicodeSets]: the whole class is a ClassSetExpression,
    // compiled by the dedicated algebra layer.
    return ch22r_parse_v_class(p)
  }
  p.pos = p.pos + 1 // '['
  let mut negated = false
  if ch22r_peek(p) == 94 {
    negated = true
    p.pos = p.pos + 1
  }
  let ranges : Array[(Int32, Int32)] = []
  let mut done = false
  while done == false {
    let c = ch22r_peek(p)
    if c < 0 {
      return Err("Unterminated character class")
    }
    if c == 93 {
      p.pos = p.pos + 1
      done = true
    } else {
      let item = match ch22r_parse_class_item(p) {
        Ok(v) => v
        Err(e) => return Err(e)
      }
      match item {
        Ch22rNChar(c1) =>
          if ch22r_peek(p) == 45 &&
            ch22r_peek_at(p, 1) != 93 &&
            ch22r_peek_at(p, 1) >= 0 {
            p.pos = p.pos + 1
            let item2 = match ch22r_parse_class_item(p) {
              Ok(v) => v
              Err(e) => return Err(e)
            }
            match item2 {
              Ch22rNChar(c2) => {
                if c1 > c2 {
                  return Err("Range out of order in character class")
                }
                ranges.push((c1, c2))
              }
              Ch22rNClass(rs2, neg2, _) => {
                // B.1.4.1.1 CharacterRangeOrUnion. jillclimb
                // runtime/builtins/regexp/lib.rs::range:
                //   if flags.full_unicode() { Err(Pattern) }
                //   Union(Union(left, dash), right)
                // i.e. [~U] A union {-} union B; [+U] is a SyntaxError.
                if p.unicode || p.vmode {
                  return Err("Invalid character class range")
                }
                ranges.push((c1, c1))
                ranges.push((45, 45))
                let add_rs = if neg2 { ch22r_neg_ranges(rs2) } else { rs2 }
                let mut j = 0
                while j < add_rs.length() {
                  ranges.push(add_rs[j])
                  j = j + 1
                }
              }
              _ => return Err("Invalid character class range")
            }
          } else {
            ranges.push((c1, c1))
          }
        Ch22rNClass(rs2, neg2, _) => {
          // 22.2.1.1 [+U]: B.1.4's ClassAtomNoDashInRange extension
          // ("\ ClassEscape ... exactly one character") is [~U] only;
          // `[\d-a]` must be a SyntaxError under u.
          if p.unicode &&
            p.vmode == false &&
            ch22r_peek(p) == 45 &&
            ch22r_peek_at(p, 1) != 93 &&
            ch22r_peek_at(p, 1) >= 0 {
            return Err("Invalid character class range")
          }
          let add = if neg2 { ch22r_neg_ranges(rs2) } else { rs2 }
          let mut i = 0
          while i < add.length() {
            ranges.push(add[i])
            i = i + 1
          }
        }
        _ => return Err("Invalid character class item")
      }
    }
  }
  Ok(Ch22rNClass(ch22r_normalize_ranges(ranges), negated, false))
}

///|
fn ch22r_parse_class_item(p : Ch22rParser) -> Result[Ch22rNode, String] {
  let c = ch22r_peek(p)
  if c == 92 {
    return ch22r_parse_escape(p, true)
  }
  if c < 0 {
    return Err("Unterminated character class")
  }
  Ok(Ch22rNChar(ch22r_adv_cp(p)))
}

///|
/// NCapturingParens of the whole Pattern (22.2.1.1 / B.1.4). Same
/// escape / class skipping as ch22r_scan_group_names; a named `(?<name>`
/// is a capturing paren too. Used ONLY by the DecimalEscape decision.
fn ch22r_total_groups(src : String) -> Int32 {
  let n = src.length()
  let mut i = 0
  let mut g = 0
  let mut in_class = false
  while i < n {
    let c = src.at(i).to_int()
    if c == 92 {
      i = i + 2
      continue
    }
    if c == 91 {
      in_class = true
      i = i + 1
      continue
    }
    if c == 93 {
      in_class = false
      i = i + 1
      continue
    }
    if c == 40 && in_class == false {
      if i + 1 < n && src.at(i + 1).to_int() == 63 {
        // (?: / (?= / (?! / (?<= / (?<! / (?<name> / (?i:...
        if i + 2 < n && src.at(i + 2).to_int() == 60 &&
          i + 3 < n && src.at(i + 3).to_int() != 61 &&
          src.at(i + 3).to_int() != 33 {
          g = g + 1
        }
      } else {
        g = g + 1
      }
    }
    i = i + 1
  }
  g
}

///|
/// 22.2.1 ParsePattern: parse a pattern; Err carries the SyntaxError reason.
fn ch22r_scan_group_names(src : String) -> Array[(String, Int32)] {
  let out : Array[(String, Int32)] = []
  let n = src.length()
  let mut i = 0
  let mut g = 0
  let mut in_class = false
  while i < n {
    let c = src.at(i).to_int()
    if c == 92 {
      i = i + 2
      continue
    }
    if c == 91 {
      in_class = true
      i = i + 1
      continue
    }
    if c == 93 {
      in_class = false
      i = i + 1
      continue
    }
    if c == 40 && in_class == false {
      if i + 3 < n &&
        src.at(i + 1).to_int() == 63 &&
        src.at(i + 2).to_int() == 60 &&
        src.at(i + 3).to_int() != 61 &&
        src.at(i + 3).to_int() != 33 {
        let mut j = i + 3
        while j < n && src.at(j).to_int() != 62 {
          j = j + 1
        }
        if j < n {
          g = g + 1
          out.push((ch22r_group_name_value(slice_str(src, i + 3, j)), g))
          i = j + 1
          continue
        }
      } else if i + 1 < n && src.at(i + 1).to_int() == 63 {
        // (?: / (?= / (?! / (?<= / (?<! : non-capturing
      } else {
        g = g + 1
      }
    }
    i = i + 1
  }
  out
}

///|
/// 22.2.1.1 / ES2025 duplicate named capturing groups: a GroupName may
/// repeat only across DIFFERENT alternatives of a Disjunction. Walk the
/// pattern with a per-branch name set; `|` clears the innermost branch,
/// `)` merges its names into the enclosing branch (a merge collision means
/// the two names lie on the same alternative path), and a named `(` adds
/// its name to the enclosing branch. This rejects `(?<x>a)(?<x>b)` while
/// accepting `(?<x>a)|(?<x>b)`
/// (annexB/.../duplicate-named-capturing-groups-syntax.js).
fn ch22r_check_dup_names(src : String) -> Result[Unit, String] {
  let stack : Array[Array[String]] = [[]]
  let n = src.length()
  let mut i = 0
  let mut in_class = false
  while i < n {
    let c = src.at(i).to_int()
    if c == 92 {
      i = i + 2
      continue
    }
    if in_class {
      if c == 93 {
        in_class = false
      }
      i = i + 1
      continue
    }
    if c == 91 {
      in_class = true
      i = i + 1
      continue
    }
    if c == 124 {
      let top = stack.length() - 1
      stack[top] = []
      i = i + 1
      continue
    }
    if c == 40 {
      let named = i + 3 < n &&
        src.at(i + 1).to_int() == 63 &&
        src.at(i + 2).to_int() == 60 &&
        src.at(i + 3).to_int() != 61 &&
        src.at(i + 3).to_int() != 33
      if named {
        let mut j = i + 3
        while j < n && src.at(j).to_int() != 62 {
          j = j + 1
        }
        if j < n {
          let nm = ch22r_group_name_value(slice_str(src, i + 3, j))
          let top = stack.length() - 1
          let mut dup = false
          let mut z = 0
          while z < stack[top].length() {
            if stack[top][z] == nm {
              dup = true
            }
            z = z + 1
          }
          if dup {
            return Err("Duplicate capture group name")
          }
          stack[top].push(nm)
          stack.push([])
          i = j + 1
          continue
        }
      }
      stack.push([])
      i = i + 1
      continue
    }
    if c == 41 {
      if stack.length() > 1 {
        match stack.pop() {
          Some(names) => {
            let top = stack.length() - 1
            let mut z = 0
            while z < names.length() {
              let nm = names[z]
              let mut dup = false
              let mut q = 0
              while q < stack[top].length() {
                if stack[top][q] == nm {
                  dup = true
                }
                q = q + 1
              }
              if dup {
                return Err("Duplicate capture group name")
              }
              stack[top].push(nm)
              z = z + 1
            }
          }
          None => ()
        }
      }
      i = i + 1
      continue
    }
    i = i + 1
  }
  Ok(())
}

///|
fn ch22r_parse(
  pattern : String,
  unicode : Bool,
  vmode : Bool,
) -> Result[(Ch22rNode, Int32), String] {
  let p : Ch22rParser = {
    pos: 0,
    ngroup: 0,
    total_groups: ch22r_total_groups(pattern),
    src: pattern,
    unicode,
    vmode,
    names: ch22r_scan_group_names(pattern),
  }
  let _ = match ch22r_check_dup_names(pattern) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  // 22.2.1.1 GroupSpecifier :: (?<RegExpIdentifierName> — the same
  // grammar the literal path applies via regex_static_error. Without this
  // the `new RegExp(string, "u")` constructor accepted emoji / digit
  // group names that must be SyntaxErrors
  // (named-groups/unicode-property-names-invalid.js).
  let mut ni = 0
  while ni < p.names.length() {
    if regex_group_name_ok(p.names[ni].0) == false {
      return Err("Invalid capture group name")
    }
    ni = ni + 1
  }
  let node = match ch22r_parse_alt(p) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  if ch22r_peek(p) >= 0 {
    return Err("Unmatched ')'")
  }
  Ok((node, p.ngroup))
}

// ---------------------------------------------------------------------------
// 22.2.1.2/22.2.1.3 flags validation.

///|
fn ch22r_flag_index(c : Int32) -> Int32 {
  if c == 100 {
    return 0
  }
  if c == 103 {
    return 1
  }
  if c == 105 {
    return 2
  }
  if c == 109 {
    return 3
  }
  if c == 115 {
    return 4
  }
  if c == 117 {
    return 5
  }
  if c == 118 {
    return 6
  }
  if c == 121 {
    return 7
  }
  -1
}

///|
/// Validate a flags string and return it in canonical `dgimsuvy` order.
/// Duplicates, unknown letters, and the mutually exclusive `u`/`v` pair
/// (22.2.1.1 / 22.2.3.5) are SyntaxError conditions.
fn ch22r_norm_flags(flags : String) -> Result[String, String] {
  let seen : Array[Bool] = [
    false, false, false, false, false, false, false, false,
  ]
  let mut i = 0
  while i < flags.length() {
    let idx = ch22r_flag_index(flags.at(i).to_int())
    if idx < 0 {
      return Err("Invalid regular expression flags: " + flags)
    }
    if seen[idx] {
      return Err("Invalid regular expression flags: " + flags)
    }
    seen[idx] = true
    i = i + 1
  }
  if seen[5] && seen[6] {
    return Err("Invalid regular expression flags: " + flags)
  }
  let order = "dgimsuvy"
  let mut out = ""
  let mut j = 0
  while j < 8 {
    if seen[j] {
      out = out + slice_str(order, j, j + 1)
    }
    j = j + 1
  }
  Ok(out)
}

///|
/// 12.9.5 / 22.2.1.1: a RegularExpressionLiteral is compiled (and its
/// Pattern validated) during PARSING, not at execution. Returns a non-empty
/// SyntaxError reason when the pattern or flags are invalid; the parser
/// turns that into a parse-phase error. This is the single shared grammar
/// between the parse-phase early error and the runtime RegExp compiler,
/// so the two can never disagree about which patterns are legal.
fn regex_engine_static_error(pattern : String, flags : String) -> String {
  let norm = match ch22r_norm_flags(flags) {
    Ok(v) => v
    Err(_) => return "Invalid regular expression flags"
  }
  let unicode = str_contains(norm, "u") || str_contains(norm, "v")
  let vmode = str_contains(norm, "v")
  match ch22r_parse(pattern, unicode, vmode) {
    Ok(_) => ""
    Err(_) => "Invalid regular expression"
  }
}

///|
/// Compile pattern + flags into a program (flags must already be normalized).
fn ch22r_compile_prog(
  pattern : String,
  flags : String,
) -> Result[Ch22rProg, String] {
  let norm = match ch22r_norm_flags(flags) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let unicode = str_contains(norm, "u") || str_contains(norm, "v")
  let vmode = str_contains(norm, "v")
  let pair = match ch22r_parse(pattern, unicode, vmode) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let node = pair.0
  let multiline = str_contains(norm, "m")
  // 22.2.2.1: `^` (without m) succeeds only at position 0. Avoid trying
  // every one of the ~1.1M start offsets of the generated property-escape
  // strings, each of which allocated three arrays and a closure.
  let anchored_base = match node {
    Ch22rNBound(0) => true
    Ch22rNConcat(ns) =>
      if ns.length() > 0 {
        match ns[0] {
          Ch22rNBound(0) => true
          _ => false
        }
      } else {
        false
      }
    _ => false
  }
  let anchored = multiline == false && anchored_base
  Ok({
    node,
    ngroup: pair.1,
    fold: str_contains(norm, "i"),
    dotall: str_contains(norm, "s"),
    multiline,
    unicode,
    anchored,
  })
}

// ---------------------------------------------------------------------------
// Continuation-passing backtracking matcher.
//
// `k(end, caps)` is the rest of the match: it returns true when the overall
// match succeeds. Alternatives are explored in preference order and the first
// continuation success wins, which is exactly the RegExpMatcher ordering.

///|
/// Zero-width assertions: 0 `^`, 1 `$`, 2 `\b`, 3 `\B`.
fn ch22r_is_word_cp(c : Int32, fold : Bool, uni : Bool) -> Bool {
  if ch22r_is_word(c) {
    return true
  }
  if fold == false {
    return false
  }
  // 22.2.2.8 WordCharacters(ignoreCase, unicode): c is a word character
  // when Canonicalize(c) is in [0-9A-Z_a-z]. ch22r_lower is the engine's
  // SimpleCaseFolding projection (U+017F -> s, U+212A -> k); the upper
  // twin keeps the inverse direction of an ASCII fold observable.
  ch22r_is_word(ch22r_canonical(c, uni)) ||
  ch22r_is_word(ch22r_canonical_up(c, uni))
}

///|
fn ch22r_bound_ok(
  kind : Int32,
  pos : Int32,
  multiline : Bool,
  fold : Bool,
  units : ArrayView[UInt16],
  uni : Bool,
) -> Bool {
  let len = units.length()
  if kind == 0 {
    return pos == 0 || (multiline && pos > 0 && units[pos - 1].to_int() == 10)
  }
  if kind == 1 {
    return pos == len || (multiline && pos < len && units[pos].to_int() == 10)
  }
  let before = pos > 0 &&
    ch22r_is_word_cp(units[pos - 1].to_int(), fold, uni)
  let after = pos < len && ch22r_is_word_cp(units[pos].to_int(), fold, uni)
  if kind == 2 {
    return before != after
  }
  before == after
}

///|
/// 22.2.1.3: with the `u`/`v` flag the matcher traverses CODE POINTS, so a
/// surrogate pair is one character consuming two UTF-16 code units. Without
/// the flag (or for an unpaired surrogate) one code unit is one character.
/// Returns (code point, units consumed).
fn ch22r_read_cp(
  pos : Int32,
  unicode : Bool,
  units : ArrayView[UInt16],
) -> (Int32, Int32) {
  let c = units[pos].to_int()
  if unicode == false {
    return (c, 1)
  }
  if c >= 55296 && c <= 56319 && pos + 1 < units.length() {
    let lo = units[pos + 1].to_int()
    if lo >= 56320 && lo <= 57343 {
      return (65536 + (c - 55296) * 1024 + (lo - 56320), 2)
    }
  }
  (c, 1)
}

///|
fn ch22r_match_node(
  n : Ch22rNode,
  s : String,
  pos : Int32,
  caps : Array[Int32],
  ctx : Ch22rCtx,
  k : (Int32, Array[Int32]) -> Bool,
) -> Bool {
  if ctx.fuel[0] <= 0 {
    return false
  }
  ctx.fuel[0] = ctx.fuel[0] - 1
  let len = ctx.len
  match n {
    Ch22rNEps => k(pos, caps)
    Ch22rNChar(c) =>
      if pos >= len {
        false
      } else {
        let (cp, w) = ch22r_read_cp(pos, ctx.unicode, ctx.units)
        if ch22r_char_eq(cp, c, ctx.fold, ctx.unicode) {
          k(pos + w, caps)
        } else {
          false
        }
      }
    Ch22rNAny =>
      if pos >= len {
        false
      } else {
        let (cp, w) = ch22r_read_cp(pos, ctx.unicode, ctx.units)
        // 22.2.2.8: without `s`, `.` excludes every LineTerminator
        // (LF, CR, LS, PS), not just LF. Modifier groups can turn `s` off,
        // which makes this visible even when the global flags have `s`.
        if ctx.dotall || ch22r_is_line_terminator(cp) == false {
          k(pos + w, caps)
        } else {
          false
        }
      }
    Ch22rNClass(rs, negated, canonical) =>
      if pos >= len {
        false
      } else {
        let (cp, w) = ch22r_read_cp(pos, ctx.unicode, ctx.units)
        if ch22r_class_has(rs, negated, cp, ctx.fold, canonical, ctx.unicode) {
          k(pos + w, caps)
        } else {
          false
        }
      }
    Ch22rNBound(kind) => {
      // 22.2.2.4: with direction=backward, `^` / `$` / `\b` / `\B` read
      // the ORIGINAL Input at the mirrored-back index. The mirrored prefix
      // has a different start-of-input, end-of-input and word context, so
      // evaluating the assertion there breaks every lookbehind assertion
      // case (word-boundary.js, misc.js, captures-negative.js).
      let ok = if ctx.backward {
        ch22r_bound_ok(
          kind, ctx.orig_pos - pos, ctx.multiline, ctx.fold, ctx.orig_units,
          ctx.unicode,
        )
      } else {
        ch22r_bound_ok(kind, pos, ctx.multiline, ctx.fold, ctx.units, ctx.unicode)
      }
      if ok { k(pos, caps) } else { false }
    }
    Ch22rNBack(g) => {
      let s0 = 2 * (g - 1)
      // 22.2.2.4: in backward matching the capture pairs are mirrored
      // into the reversed-prefix space. Project them back to the ORIGINAL
      // Input before reading: a group captured by a preceding lookahead
      // lies at/after the lookbehind's start and mirrors to a NEGATIVE
      // coordinate ([-1,0]), which must still be readable. Backward
      // matching consumes the captured text in REVERSE order.
      let bcaps = if ctx.backward {
        ch22r_mirror_caps(caps, ctx.orig_pos)
      } else {
        caps
      }
      let has = g >= 1 &&
        s0 + 1 < bcaps.length() &&
        bcaps[s0] >= 0 &&
        bcaps[s0 + 1] >= 0
      if has == false {
        // An unset group's backreference matches the empty string.
        return k(pos, caps)
      }
      let st = bcaps[s0]
      let en = bcaps[s0 + 1]
      let n2 = en - st
      if pos + n2 > len {
        return false
      }
      let mut i = 0
      let mut ok = true
      while i < n2 {
        let cap_ch = if ctx.backward {
          ctx.orig_units[en - 1 - i].to_int()
        } else {
          s.at(st + i).to_int()
        }
        if ch22r_char_eq(cap_ch, s.at(pos + i).to_int(), ctx.fold, ctx.unicode) ==
          false {
          ok = false
        }
        i = i + 1
      }
      if ok {
        k(pos + n2, caps)
      } else {
        false
      }
    }
    Ch22rNBackName(gs) => {
      // "For each integer k of indexes, if cap[k] is not undefined,
      //  set s to cap[k]" — the LAST participating group wins.
      let mut sel = -1
      let mut gi = 0
      while gi < gs.length() {
        let g = gs[gi]
        let s0 = 2 * (g - 1)
        if g >= 1 &&
          s0 + 1 < caps.length() &&
          caps[s0] >= 0 &&
          caps[s0 + 1] >= 0 {
          sel = g
        }
        gi = gi + 1
      }
      if sel < 0 {
        return k(pos, caps)
      }
      let st = caps[2 * (sel - 1)]
      let en = caps[2 * (sel - 1) + 1]
      let n2 = en - st
      if pos + n2 > len {
        return false
      }
      let mut i = 0
      let mut ok = true
      while i < n2 {
        if ch22r_char_eq(
            s.at(st + i).to_int(),
            s.at(pos + i).to_int(),
            ctx.fold,
            ctx.unicode,
          ) ==
          false {
          ok = false
        }
        i = i + 1
      }
      if ok {
        k(pos + n2, caps)
      } else {
        false
      }
    }
    Ch22rNConcat(ns) => ch22r_match_seq(ns, 0, s, pos, caps, ctx, k)
    Ch22rNAlt(bs) => {
      let mut i = 0
      let mut found = false
      while i < bs.length() && found == false {
        found = ch22r_match_node(bs[i], s, pos, caps, ctx, k)
        i = i + 1
      }
      found
    }
    Ch22rNGroup(g, inner) => {
      if g < 0 {
        return ch22r_match_node(inner, s, pos, caps, ctx, k)
      }
      ch22r_match_node(inner, s, pos, caps, ctx, fn(e, c2) {
        let c3 = ch22r_copy_caps(c2)
        let s0 = 2 * (g - 1)
        if s0 + 1 < c3.length() {
          c3[s0] = pos
          c3[s0 + 1] = e
        }
        k(e, c3)
      })
    }
    Ch22rNRepeat(body, min, max, greedy) =>
      ch22r_match_rep(body, min, max, greedy, 0, s, pos, caps, ctx, k)
    Ch22rNLook(inner, kind) =>
      ch22r_match_look(inner, kind, s, pos, caps, ctx, k)
    Ch22rNSet(cps, strs, neg) => {
      // 22.2.1.1: CharSetElement is a code point OR a string. String
      // elements are tried longest-first before a single code point; a
      // negated set never consumes a string and fails when one starts here.
      // strs is grouped by leading code unit (ascending) with each group
      // length-descending: binary-search the group, then the first hit IS
      // the longest match. Avoids scanning all 3953 strings at every pos.
      let mut best = 0
      let head = if pos < len { ctx.units[pos].to_int() } else { -1 }
      let mut lo = 0
      let mut hi = strs.length()
      while lo < hi {
        let mid = (lo + hi) / 2
        if strs[mid][0].to_int() < head {
          lo = mid + 1
        } else {
          hi = mid
        }
      }
      let mut si = lo
      while si < strs.length() && strs[si][0].to_int() == head {
        let sl = strs[si].length()
        if sl <= best {
          break
        }
        if sl <= len - pos {
          let mut ok = true
          let mut j = 0
          while j < sl {
            if ctx.units[pos + j].to_int() != strs[si][j].to_int() {
              ok = false
            }
            j = j + 1
          }
          if ok {
            best = sl
            break
          }
        }
        si = si + 1
      }
      if neg {
        if best > 0 {
          return false
        }
        if pos >= len {
          return false
        }
        let (cp2, w2) = ch22r_read_cp(pos, ctx.unicode, ctx.units)
        if ch22r_class_has(cps, false, cp2, ctx.fold, false, ctx.unicode) {
          return false
        }
        return k(pos + w2, caps)
      }
      if best > 0 {
        return k(pos + best, caps)
      }
      if pos >= len {
        return false
      }
      let (cp3, w3) = ch22r_read_cp(pos, ctx.unicode, ctx.units)
      if ch22r_class_has(cps, false, cp3, ctx.fold, false, ctx.unicode) {
        k(pos + w3, caps)
      } else {
        false
      }
    }
    Ch22rNModifiers(inner, add, rem) => {
      // 22.2.1.1 Modifiers change i/m/s for the group's Disjunction only.
      // fuel / units are shared references; continuation k is owned by the
      // enclosing scope, so it keeps seeing the outer flags unchanged.
      let fold = if (add & 1) != 0 {
        true
      } else if (rem & 1) != 0 {
        false
      } else {
        ctx.fold
      }
      let multiline = if (add & 2) != 0 {
        true
      } else if (rem & 2) != 0 {
        false
      } else {
        ctx.multiline
      }
      let dotall = if (add & 4) != 0 {
        true
      } else if (rem & 4) != 0 {
        false
      } else {
        ctx.dotall
      }
      let inner_ctx : Ch22rCtx = {
        fold,
        dotall,
        multiline,
        unicode: ctx.unicode,
        fuel: ctx.fuel,
        units: ctx.units,
        len: ctx.len,
        backward: ctx.backward,
        orig_units: ctx.orig_units,
        orig_pos: ctx.orig_pos,
      }
      ch22r_match_node(inner, s, pos, caps, inner_ctx, k)
    }
  }
}

///|
fn ch22r_match_seq(
  ns : Array[Ch22rNode],
  i : Int32,
  s : String,
  pos : Int32,
  caps : Array[Int32],
  ctx : Ch22rCtx,
  k : (Int32, Array[Int32]) -> Bool,
) -> Bool {
  if i >= ns.length() {
    return k(pos, caps)
  }
  ch22r_match_node(ns[i], s, pos, caps, ctx, fn(e, c2) {
    ch22r_match_seq(ns, i + 1, s, e, c2, ctx, k)
  })
}

///|
/// Explicit backtracking frames for the quantifier matcher.
///
/// 22.2.2.1 RepeatMatcher is specified recursively, but the recursion depth
/// is proportional to the SUBJECT LENGTH (`/^\\D+$/` on a two-million-code-unit
/// string), not to the pattern size. Hosting that recursion on the wasm call
/// stack overflows it and aborts the whole test process. A backtracking VM
/// keeps its state on an explicit heap stack instead, so the only host-stack
/// depth left is the bounded nesting depth of the pattern tree.
priv enum Ch22rRepFrame {
  /// Continue the repetition at (count, pos, caps).
  Ch22rFIter(Int32, Int32, Array[Int32])
  /// Try the enclosing continuation at (pos, caps).
  Ch22rFAccept(Int32, Array[Int32])
}

///|
/// 22.2.2.1: a single-character consuming body needs no continuation
/// enumeration and cannot write capture groups. Recognising this shape lets
/// the quantifier matcher run one iteration with ZERO heap allocation.
fn ch22r_is_simple_consuming(body : Ch22rNode) -> Bool {
  match body {
    Ch22rNChar(_) | Ch22rNAny | Ch22rNClass(_, _, _) => true
    _ => false
  }
}

///|
/// Advance one simple iteration; -1 means this iteration cannot match.
fn ch22r_simple_step(
  body : Ch22rNode,
  _s : String,
  pos : Int32,
  ctx : Ch22rCtx,
) -> Int32 {
  if pos >= ctx.len {
    return -1
  }
  let (c, w) = ch22r_read_cp(pos, ctx.unicode, ctx.units)
  match body {
    Ch22rNChar(x) => if ch22r_char_eq(c, x, ctx.fold, ctx.unicode) { pos + w } else { -1 }
    Ch22rNAny =>
      if ctx.dotall || ch22r_is_line_terminator(c) == false {
        pos + w
      } else {
        -1
      }
    Ch22rNClass(rs, negated, canonical) =>
      if ch22r_class_has(rs, negated, c, ctx.fold, canonical, ctx.unicode) {
        pos + w
      } else {
        -1
      }
    _ => -1
  }
}

///|
/// 22.2.2.1 quantifier evaluation with a zero-width loop guard.
/// A body continuation returning false makes the body enumerate ALL its
/// alternative matches; the resulting states are pushed in reverse priority
/// order (LIFO), reproducing the CPS order exactly:
///   greedy: body candidates (in order) > trailing accept
///   non-greedy: leading accept > body candidates (in order)
/// An iteration that consumes nothing cannot progress, so it stops there
/// (it still counts toward `min`, which is what `/(a?){3}/.exec("")` sees).
/// 22.2.2.1 RepeatMatcher steps 3-6: before EACH iteration of a
/// quantifier, the capture groups inside its atom are reset to undefined
/// (a fresh copy of the incoming captures with parenIndex+1..parenCount
/// cleared). Without this, a duplicate named group's backreference keeps
/// the PREVIOUS repetition's value: /(?:(?:(?<x>a)|(?<x>b)|c)\k<x>){2}/
/// on "aac" tried to match "a" after the `c` branch and returned null
/// (duplicate-named-groups-properties.js). Group indices are assigned in
/// source order by the parser, so the atom's groups form one contiguous
/// range and a (lo, hi) span is sufficient.
fn ch22r_group_span(n : Ch22rNode) -> (Int32, Int32) {
  match n {
    Ch22rNGroup(g, inner) => {
      let (a, b) = ch22r_group_span(inner)
      let lo = if g >= 0 && (a < 0 || g < a) { g } else { a }
      let hi = if g > b { g } else { b }
      (lo, hi)
    }
    Ch22rNConcat(ns) => ch22r_span_seq(ns)
    Ch22rNAlt(bs) => ch22r_span_seq(bs)
    Ch22rNRepeat(body, _, _, _) => ch22r_group_span(body)
    Ch22rNLook(inner, _) => ch22r_group_span(inner)
    Ch22rNModifiers(inner, _, _) => ch22r_group_span(inner)
    _ => (-1, -1)
  }
}

///|
fn ch22r_span_seq(ns : Array[Ch22rNode]) -> (Int32, Int32) {
  let mut lo = -1
  let mut hi = -1
  let mut i = 0
  while i < ns.length() {
    let (a, b) = ch22r_group_span(ns[i])
    if a >= 0 && (lo < 0 || a < lo) {
      lo = a
    }
    if b > hi {
      hi = b
    }
    i = i + 1
  }
  (lo, hi)
}

///|
fn ch22r_reset_body_caps(
  lo : Int32,
  hi : Int32,
  caps : Array[Int32],
) -> Array[Int32] {
  if lo < 0 {
    return caps
  }
  let out = ch22r_copy_caps(caps)
  let mut g = lo
  while g <= hi {
    let s0 = 2 * (g - 1)
    if s0 + 1 < out.length() {
      out[s0] = -1
      out[s0 + 1] = -1
    }
    g = g + 1
  }
  out
}

///|
fn ch22r_match_rep(
  body : Ch22rNode,
  min : Int32,
  max : Int32,
  greedy : Bool,
  count : Int32,
  s : String,
  pos : Int32,
  caps : Array[Int32],
  ctx : Ch22rCtx,
  k : (Int32, Array[Int32]) -> Bool,
) -> Bool {
  let (g_lo, g_hi) = ch22r_group_span(body)
  let stack : Array[Ch22rRepFrame] = [Ch22rFIter(count, pos, caps)]
  while stack.length() > 0 {
    match stack.pop() {
      Some(Ch22rFAccept(p, cps)) => if k(p, cps) { return true }
      Some(Ch22rFIter(c, p, cps)) => {
        // Deterministic fast path: an unbounded greedy quantifier over a
        // single-character body is a linear chain. The old implementation
        // allocated two Arrays plus one backtracking Frame PER character,
        // which on test262's two-million-code-unit generated strings used
        // ~800 MB and pushed a CI batch past its wall-clock limit. Here each
        // iteration is an O(1) check, and the backtrack points are stored as
        // bare Int32 positions (8 bytes each) instead of heap Frames.
        // Preference order is still longest-first, then zero iterations.
        if greedy && max < 0 && ch22r_is_simple_consuming(body) {
          let mut fp = p
          let accepts : Array[Int32] = []
          let mut loop_done = false
          while loop_done == false {
            if ctx.fuel[0] <= 0 {
              return false
            }
            ctx.fuel[0] = ctx.fuel[0] - 1
            let e = ch22r_simple_step(body, s, fp, ctx)
            if e < 0 {
              loop_done = true
            } else {
              fp = e
              accepts.push(fp)
            }
          }
          let mut ri = accepts.length() - 1
          while ri >= 0 {
            if c + ri + 1 < min {
              break
            }
            if k(accepts[ri], cps) {
              return true
            }
            ri = ri - 1
          }
          if c >= min && k(p, cps) {
            return true
          }
          continue
        }
        // Fast path: a greedy body with exactly one consuming candidate
        // is a linear chain, not a search tree. Advancing it in a loop
        // keeps one Accept frame per backtrack point instead of two
        // frames per character, which is the difference between a few
        // megabytes and nearly a gigabyte on million-character subjects.
        let mut fc = c
        let mut fp = p
        let mut fcaps = cps
        let mut chaining = greedy
        while chaining {
          if ctx.fuel[0] <= 0 {
            return false
          }
          ctx.fuel[0] = ctx.fuel[0] - 1
          if max >= 0 && fc >= max {
            if k(fp, fcaps) {
              return true
            }
            chaining = false
            continue
          }
          let ce : Array[Int32] = []
          let cc : Array[Array[Int32]] = []
          let _ = ch22r_match_node(
            body, s, fp, ch22r_reset_body_caps(g_lo, g_hi, fcaps), ctx,
            fn(e, c2) {
              ce.push(e)
              cc.push(c2)
              false
            },
          )
          if ce.length() == 1 && ce[0] != fp {
            if fc >= min {
              stack.push(Ch22rFAccept(fp, fcaps))
            }
            fc = fc + 1
            fp = ce[0]
            fcaps = cc[0]
            continue
          }
          // General (branching or zero-width) case: reproduce CPS order.
          let can_accept = fc >= min
          if greedy && can_accept {
            stack.push(Ch22rFAccept(fp, fcaps))
          }
          let mut ci = ce.length() - 1
          while ci >= 0 {
            let e = ce[ci]
            let c2 = cc[ci]
            // 22.2.2.1 step 2.b: once the minimum is satisfied, a
            // zero-width iteration is a FAILURE — its captures must not
            // leak into the result. Before the minimum, it still counts
            // as an iteration (/(a?){3}/ on "").
            if e == fp && can_accept {
              ()
            } else {
              stack.push(Ch22rFIter(fc + 1, e, c2))
            }
            ci = ci - 1
          }
          chaining = false
        }
        // Non-greedy: the leading accept has priority over body candidates.
        if greedy == false {
          if ctx.fuel[0] <= 0 {
            return false
          }
          ctx.fuel[0] = ctx.fuel[0] - 1
          if max >= 0 && c >= max {
            if k(p, cps) {
              return true
            }
            continue
          }
          let can_accept = c >= min
          if can_accept && k(p, cps) {
            return true
          }
          let ce : Array[Int32] = []
          let cc : Array[Array[Int32]] = []
          let _ = ch22r_match_node(
            body, s, p, ch22r_reset_body_caps(g_lo, g_hi, cps), ctx,
            fn(e, c2) {
              ce.push(e)
              cc.push(c2)
              false
            },
          )
          let mut ci = ce.length() - 1
          while ci >= 0 {
            let e = ce[ci]
            let c2 = cc[ci]
            if e == p && can_accept {
              // zero-width iteration after the minimum: failure.
              ()
            } else {
              stack.push(Ch22rFIter(c + 1, e, c2))
            }
            ci = ci - 1
          }
        }
      }
      None => return false
    }
  }
  false
}

///|
/// 22.2.2.4: reverse a subpattern for direction=backward. Concat order is
/// reversed; alternation priority, group indices and quantifier preference
/// are preserved (each alternative is itself reversed).
fn ch22r_reverse_node(n : Ch22rNode) -> Ch22rNode {
  match n {
    Ch22rNConcat(ns) => {
      let out : Array[Ch22rNode] = []
      let mut i = ns.length() - 1
      while i >= 0 {
        out.push(ch22r_reverse_node(ns[i]))
        i = i - 1
      }
      Ch22rNConcat(out)
    }
    Ch22rNAlt(bs) => {
      let out : Array[Ch22rNode] = []
      let mut i = 0
      while i < bs.length() {
        out.push(ch22r_reverse_node(bs[i]))
        i = i + 1
      }
      Ch22rNAlt(out)
    }
    Ch22rNGroup(g, inner) => Ch22rNGroup(g, ch22r_reverse_node(inner))
    Ch22rNRepeat(body, min, max, greedy) =>
      Ch22rNRepeat(ch22r_reverse_node(body), min, max, greedy)
    Ch22rNLook(inner, kind) =>
      // 22.2.2.4: direction flips for nested assertions. A lookbehind
      // inside backward matching becomes a FORWARD lookahead over the
      // mirrored prefix (don't reverse its body); a lookahead becomes a
      // backward lookbehind (reverse the body as usual).
      if kind == 2 {
        Ch22rNLook(inner, 0)
      } else if kind == 3 {
        Ch22rNLook(inner, 1)
      } else if kind == 0 {
        Ch22rNLook(ch22r_reverse_node(inner), 2)
      } else {
        Ch22rNLook(ch22r_reverse_node(inner), 3)
      }
    Ch22rNModifiers(inner, a, b) => Ch22rNModifiers(ch22r_reverse_node(inner), a, b)
    _ => n
  }
}

///|
/// Mirror the first `upto` UTF-16 code units of the input. With u/v the
/// reversal is at CODE POINT granularity (surrogate pairs stay in order).
fn ch22r_reverse_units(
  u : ArrayView[UInt16],
  upto : Int32,
  unicode : Bool,
) -> String {
  let mut out = ""
  let mut i = upto
  while i > 0 {
    let mut start = i - 1
    if unicode && i >= 2 {
      let last = u[i - 1].to_int()
      let prev = u[i - 2].to_int()
      if last >= 56320 && last <= 57343 && prev >= 55296 && prev <= 56319 {
        start = i - 2
      }
    }
    out = out + char_of(u[start].to_int())
    if i - start == 2 {
      out = out + char_of(u[start + 1].to_int())
    }
    i = start
  }
  out
}

///|
/// x -> pos - x, applied to capture pairs. An involution: mapping on the
/// way into backward matching and on the way out uses the SAME helper.
/// A backward-space [a, b] becomes forward-space [pos - b, pos - a].
fn ch22r_mirror_caps(caps : Array[Int32], pos : Int32) -> Array[Int32] {
  let out = ch22r_copy_caps(caps)
  let mut i = 0
  while i + 1 < out.length() {
    let a = out[i]
    let b = out[i + 1]
    // Only the genuinely-unset pair (-1, -1) is left alone. A pair whose
    // start mirrored to -1 (capture at/after the lookbehind start) is a
    // VALID backward-space interval and MUST be mapped back, otherwise the
    // involution breaks and the group is reported unset.
    if a >= 0 || b >= 0 {
      out[i] = pos - b
      out[i + 1] = pos - a
    }
    i = i + 2
  }
  out
}

///|
/// Lookaround assertion: 0 `(?=`, 1 `(?!`, 2 `(?<=`, 3 `(?<!`. Zero-width;
/// group writes inside the assertion stay visible after a positive match.
fn ch22r_units_string(u : ArrayView[UInt16]) -> String {
  let mut out = ""
  let mut i = 0
  while i < u.length() {
    out = out + char_of(u[i].to_int())
    i = i + 1
  }
  out
}

///|
fn ch22r_match_look(
  inner : Ch22rNode,
  kind : Int32,
  s : String,
  pos : Int32,
  caps : Array[Int32],
  ctx : Ch22rCtx,
  k : (Int32, Array[Int32]) -> Bool,
) -> Bool {
  let positive = kind == 0 || kind == 2
  let holder : Array[Array[Int32]] = []
  let mut ok = false
  if kind == 0 || kind == 1 {
    ok = ch22r_match_node(inner, s, pos, caps, ctx, fn(_e, c2) {
      holder.push(c2)
      true
    })
  } else if ctx.backward {
    // 22.2.2.4: a lookbehind assertion reached WITHIN backward matching
    // comes from a nested `(?=...)` / `(?!...)` mirrored by reverse_node.
    // A lookahead has a fixed direction — it inspects what follows the
    // current position in the ORIGINAL Input — so re-mirroring the mirrored
    // prefix at pos=0 (an empty string at the body's start) can never see
    // the right-hand side (nested-lookaround.js segment #4). Project the
    // mirrored index back to orig_pos - pos, map the body back to forward
    // space with the SAME involution, and evaluate in FORWARD direction.
    let fs = ch22r_units_string(ctx.orig_units)
    let fpos = ctx.orig_pos - pos
    let fctx : Ch22rCtx = {
      fold: ctx.fold,
      dotall: ctx.dotall,
      multiline: ctx.multiline,
      unicode: ctx.unicode,
      fuel: ctx.fuel,
      units: ctx.orig_units,
      len: ctx.orig_units.length(),
      backward: false,
      orig_units: ctx.orig_units,
      orig_pos: 0,
    }
    ok = ch22r_match_node(ch22r_reverse_node(inner), fs, fpos, caps, fctx, fn(
      _e,
      c2,
    ) {
      holder.push(c2)
      true
    })
  } else {
    // 22.2.2.4: direction=backward. Match the reversed node tree on the
    // mirrored input prefix s[0..pos], starting at mirrored index 0. The
    // reversed matcher's own backtracking picks the start position, so no
    // q-enumeration is needed; ending anywhere is a valid lookbehind.
    let rev = ch22r_reverse_units(ctx.units, pos, ctx.unicode)
    let rctx : Ch22rCtx = {
      fold: ctx.fold,
      dotall: ctx.dotall,
      multiline: ctx.multiline,
      unicode: ctx.unicode,
      fuel: ctx.fuel,
      units: rev.code_units(),
      len: rev.length(),
      backward: true,
      orig_units: ctx.units,
      orig_pos: pos,
    }
    let rnode = ch22r_reverse_node(inner)
    let rcaps = ch22r_mirror_caps(caps, pos)
    let found = ch22r_match_node(rnode, rev, 0, rcaps, rctx, fn(e, c2) {
      let _ = e
      holder.push(ch22r_mirror_caps(c2, pos))
      true
    })
    if found {
      ok = true
    }
  }
  if positive {
    if ok == false {
      return false
    }
    let merged = if holder.length() > 0 { holder[0] } else { caps }
    return k(pos, merged)
  }
  if ok {
    return false
  }
  k(pos, caps)
}

// ---------------------------------------------------------------------------
// Search driver.

///|
/// 22.2.3.3 RegExpBuiltinExec (engine half): search `s` from `from`. `sticky`
/// anchors the match at exactly `from`. On success `out` receives [start, end]
/// and `out_caps` receives the capture pairs (start/end, -1 = unmatched).
fn ch22r_exec_prog(
  prog : Ch22rProg,
  s : String,
  from : Int32,
  sticky : Bool,
  out : Array[Int32],
  out_caps : Array[Int32],
) -> Bool {
  // Int32 keeps the step counter unboxed (an Array[Double] read/write
  // per iteration costs far more than the match itself on long chains).
  // Clamp instead of wrapping: 2000 * length overflows Int32 past ~1.07M
  // code units, so cap the budget at 2e9 — still far beyond any realistic
  // backtracking search, and never negative (which would disable matches).
  let budget = 200000 + 2000 * s.length()
  let ctx : Ch22rCtx = {
    fold: prog.fold,
    dotall: prog.dotall,
    multiline: prog.multiline,
    unicode: prog.unicode,
    fuel: [if budget < 0 || budget > 2000000000 { 2000000000 } else { budget }],
    units: s.code_units(),
    len: s.length(),
    backward: false,
    orig_units: s.code_units(),
    orig_pos: 0,
  }
  let n = s.length()
  let mut p = if from < 0 { 0 } else { from }
  let mut tries = if prog.anchored && p > 0 {
    0
  } else if prog.anchored {
    1
  } else {
    n - p + 1
  }
  while tries > 0 {
    tries = tries - 1
    let caps = ch22r_new_caps(prog.ngroup)
    let res_end : Array[Int32] = []
    let res_caps : Array[Array[Int32]] = []
    let ok = ch22r_match_node(prog.node, s, p, caps, ctx, fn(e, c2) {
      res_end.push(e)
      res_caps.push(c2)
      true
    })
    if ok {
      out.push(p)
      out.push(res_end[0])
      let cs = res_caps[0]
      let mut i = 0
      while i < prog.ngroup * 2 {
        out_caps.push(if i < cs.length() { cs[i] } else { -1 })
        i = i + 1
      }
      return true
    }
    if sticky {
      return false
    }
    // 22.2.6.1: with the u/v flag, AdvanceStringIndex skips a whole
    // surrogate pair; stopping between its two units made a lone-surrogate
    // pattern match inside an astral character (u-lastindex-advance.js).
    if prog.unicode {
      if p >= n {
        return false
      }
      let (_, w) = ch22r_read_cp(p, true, ctx.units)
      p = p + w
    } else {
      p = p + 1
    }
  }
  false
}
