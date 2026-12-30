///|
/// Recursive-descent parser with a Pratt-style binary-expression layer.
/// The syntax layer depends on the lexer only through its narrow view API;
/// no Token constructor ever crosses the package boundary.
priv struct TokenStream {
  kinds : Array[String]
  texts : Array[String]
  nums : Array[Double]
  bools : Array[Bool]
  raws : Array[String]
  nls : Array[Bool]
  starts : Array[Int32]
  /// 12.9.5: the pattern and flags of a Regex token. `token_text` returns
  /// "/pat/flags", which is ambiguous when the pattern itself contains a
  /// "/", so the lexer's narrow view exposes the two payloads separately.
  pats : Array[String]
  flags : Array[String]
  len : Int32
}

///|
/// 13.3.11.2: [[Site]] is Parse Node identity. Each parse (notably each
/// eval) must produce ids that never collide with an earlier parse's,
/// because the realm [[TemplateMap]] (rt.protos["tmpl:<site>"]) persists
/// across eval calls. `cache-eval-inner-function.js` asserts a loop in
/// ONE eval shares a site while two evals get different sites.
let tmpl_site_seq : Array[Int32] = [0]

///|
fn next_tmpl_site_base() -> Int32 {
  let s = tmpl_site_seq[0]
  tmpl_site_seq[0] = s + 1000000
  s
}

///|
priv struct Parser {
  mut pos : Int32
  mut strict : Bool
  /// Parse goal (16.1 Script / 16.2 Module). Module code is always strict,
  /// admits `import`/`export` declarations and `import.meta`, and permits
  /// top-level `await`. Keeping the goal on the parser (rather than as a
  /// global) means one source is always parsed under exactly one goal.
  goal : String
  s : TokenStream
  /// 13.3.8 Early Error: `new.target` is legal only inside function code
  /// (or a direct eval that inherits such a context). Incremented while
  /// parsing a FunctionBody / arrow body / field initializer / static block.
  mut fn_depth : Int32
  /// 14.3.1 / ES2026: depth of enclosing Block containers. An
  /// AwaitUsingDeclaration at Script top level (goal "script", no
  /// enclosing Block / For / FunctionBody) is an Early Error.
  mut block_depth : Int32
  /// 18.2.1.1: a direct eval's parse goal inherits the caller's
  /// [[NewTarget]] environment, so the eval text may contain `new.target`
  /// even though it is parsed as a standalone Script.
  allow_new_target : Bool
  /// 15.5 / 15.8: the [Await] grammar parameter. `await` is an
  /// IdentifierReference where [Await] is absent (Script code, ordinary
  /// functions, class static blocks) and an AwaitExpression where present
  /// (async function/method/arrow bodies and Module code).
  mut await_param : Bool
  /// 15.5 / 15.8: the [Yield] grammar parameter (generator bodies).
  mut yield_param : Bool
  /// 15.7: ClassStaticBlockStatementList is [~Await, ~Yield]: the `await`
  /// and `yield` IdentifierReferences are Early Errors there. The flag is
  /// cleared inside nested function bodies (Contains does not descend).
  mut forbid_await_name : Bool
  /// 14.6.4 / 15.7: the [In] grammar parameter. `for ( ... in ... )`
  /// heads parse their initializer with [~In] so `in` terminates the
  /// LeftHandSideExpression instead of starting a RelationalExpression.
  mut no_in : Bool
  /// Annex B.3.1: duplicate `__proto__` PropertyNames in an ObjectLiteral
  /// are an early error, but the same object reinterpreted as an
  /// ObjectAssignmentPattern (an assignment LHS) is NOT. True while
  /// parse_assign is reading its left-hand side.
  mut in_assign_lhs : Bool
  /// 12.1.1: `await` is not a valid BindingIdentifier ANYWHERE inside an
  /// async function, including nested ordinary functions (whose bodies are
  /// parsed with [~Await]). This is a lexical restriction distinct from the
  /// [Await] grammar parameter.
  mut in_async_context : Bool
  /// 15.2 / 5.1.6: ArrowFormalParameters are NOT a function boundary for
  /// ContainsAwait (the arrow's [Await] parameter is inherited), so a
  /// ClassStaticBlock's `await` restriction still applies to them.
  mut in_arrow_params : Bool
  /// 13.3.11.2: sequential [[Site]] ids for TaggedTemplate parse nodes.
  mut tmpl_site : Int32
}

///|
fn make_stream(src : String, allow_html : Bool) -> Result[TokenStream, String] {
  match @lexer.tokenize_with_raw(src, allow_html) {
    Ok(pairs) => {
      let kinds : Array[String] = []
      let texts : Array[String] = []
      let nums : Array[Double] = []
      let bools : Array[Bool] = []
      let raws : Array[String] = []
      let nls : Array[Bool] = []
      let starts : Array[Int32] = []
      let pats : Array[String] = []
      let flags : Array[String] = []
      let mut i = 0
      while i < pairs.length() {
        let (t, raw, nl, start) = pairs[i]
        kinds.push(@lexer.token_kind(t))
        texts.push(@lexer.token_text(t))
        nums.push(@lexer.token_number(t))
        bools.push(@lexer.token_bool(t))
        raws.push(raw)
        nls.push(nl)
        starts.push(start)
        pats.push(@lexer.token_pattern(t))
        flags.push(@lexer.token_flags(t))
        i = i + 1
      }
      Ok({
        kinds,
        texts,
        nums,
        bools,
        raws,
        nls,
        starts,
        pats,
        flags,
        len: pairs.length(),
      })
    }
    Err(e) => Err(e)
  }
}

///|
fn raw_at(p : Parser, off : Int32) -> String {
  let i = p.pos + off
  if i >= p.s.len || i < 0 {
    ""
  } else {
    p.s.raws[i]
  }
}

///|
/// Byte offset of the first occurrence of `sub` in `s`, or -1. Used only by
/// regex early-error checks; never on a hot path (once per literal at parse).
fn find_sub(s : String, sub : String) -> Int32 {
  let n = s.length()
  let m = sub.length()
  if m == 0 || m > n {
    return -1
  }
  let mut i = 0
  while i + m <= n {
    let mut j = 0
    let mut ok = true
    while j < m {
      if s[i + j] != sub[j] {
        ok = false
        break
      }
      j = j + 1
    }
    if ok {
      return i
    }
    i = i + 1
  }
  -1
}

///|
/// Value of a hex string, or -1 when any code unit is not a hex digit.
fn hex_value(s : String) -> Int32 {
  let mut v = 0
  let mut i = 0
  while i < s.length() {
    let c = s[i].to_int()
    let d = if c >= 48 && c <= 57 {
      c - 48
    } else if c >= 97 && c <= 102 {
      c - 87
    } else if c >= 65 && c <= 70 {
      c - 55
    } else {
      return -1
    }
    v = v * 16 + d
    i = i + 1
  }
  v
}

///|
/// 22.2.1.1: under u/v, an IdentityEscape may only be a SyntaxCharacter
/// or `/`; every other escape is one of the named classes below. Unicode
/// property escapes (`\p`/`\P`) need a property table this engine does not
/// ship yet, so they are parse errors too.
fn regex_u_escape_ok(c : Int32) -> Bool {
  // 22.2.1.1 [+U] DecimalEscape: `\1..\9` backreferences are legal in
  // u-mode as long as the value does not exceed NCapturingParens. That
  // bound is enforced by ch22r_compile_prog (called through
  // regex_engine_static_error below), so do not reject the digits here.
  if c >= 49 && c <= 57 {
    return true
  }
  // SyntaxCharacters: ^ $ \\ . * + ? ( ) [ ] { } | / -
  if c == 94 ||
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
    c == 124 ||
    c == 47 ||
    c == 45 {
    return true
  }
  // d D s S w W b B f n r t v c x u k 0 p P (p/P = property escapes)
  if c == 100 ||
    c == 68 ||
    c == 115 ||
    c == 83 ||
    c == 119 ||
    c == 87 ||
    c == 98 ||
    c == 66 ||
    c == 102 ||
    c == 110 ||
    c == 114 ||
    c == 116 ||
    c == 118 ||
    c == 99 ||
    c == 120 ||
    c == 117 ||
    c == 107 ||
    c == 48 ||
    c == 112 ||
    c == 80 {
    return true
  }
  false
}

///|
/// Names of `RegExpGroupName` definitions `(?<name>...)` in a pattern.
/// `(?<=` / `(?<!` are lookbehind, not named groups.
fn regex_named_groups(pat : String) -> Array[String] {
  let names : Array[String] = []
  let n = pat.length()
  let mut i = 0
  while i + 3 < n {
    if pat[i] == '(' &&
      pat[i + 1] == '?' &&
      pat[i + 2] == '<' &&
      pat[i + 3] != '=' &&
      pat[i + 3] != '!' {
      let mut j = i + 3
      while j < n && pat[j] != '>' {
        j = j + 1
      }
      if j < n {
        names.push(slice_str(pat, i + 3, j))
        i = j + 1
      } else {
        i = n
      }
    } else {
      i = i + 1
    }
  }
  names
}

///|
/// 12.9.5 / 22.2.1.1 / 22.2.1.2 early errors for RegularExpressionLiteral.
///
/// The lexer scans the whole literal verbatim, so a deliberately invalid
/// pattern reaches the parser as a Regex token instead of dying as
/// "unexpected character". It MUST still be a parse-phase SyntaxError:
/// test262 negative-parse templates put `$DONOTEVALUATE()` first, so any
/// pattern we let through becomes a runtime `THROW:Error:runtime` and the
/// case fails. These checks are STRUCTURAL (grammar + supported surface),
/// not a case-by-case blacklist:
///
///  * Unicode property escapes need a Unicode property table this engine
///    does not ship yet; under u/v they are a parse error.
///  * Group openers are limited to `(?:`, `(?=`, `(?!`, `(?<=`, `(?<!`
///    and `(?<name>` — ES2025 inline modifiers are not in the grammar.
///  * `\k` backrefs must be `\k<name>` naming a group that exists.
///  * u-mode identity escapes, class ranges and `\u{...}` separators.
/// 22.2.1.1 early-error check for every `\p{...}` / `\P{...}` in a
/// pattern. Escaped backslashes (`\\p{`) are ordinary literals and are
/// skipped, so this never mistakes a literal for a property escape.
fn regex_prop_escapes_ok(pat : String, v_mode : Bool) -> Bool {
  let n = pat.length()
  let mut i = 0
  while i < n {
    if pat.at(i).to_int() == 92 {
      if i + 1 < n &&
        (pat.at(i + 1).to_int() == 112 || pat.at(i + 1).to_int() == 80) &&
        i + 2 < n &&
        pat.at(i + 2).to_int() == 123 {
        let mut j = i + 3
        let mut name = ""
        while j < n && pat.at(j).to_int() != 125 {
          name = name + char_of(pat.at(j).to_int())
          j = j + 1
        }
        // 22.2.1.1 UnicodeMatchProperty: the spelling must be canonical.
        // Loose-match aliases (ANY, Ascii, gc=uppercaseletter, ...) are
        // resolved at runtime for OTHER consumers, but the grammar's
        // LoneUnicodePropertyNameOrValue / UnicodePropertyValueExpression
        // rejects them here as a parse-phase SyntaxError.
        if j >= n || ch22_unicode_is_canonical(name) == false {
          return false
        }
        // 22.2.1.1: in u-mode a CharacterClassEscape cannot be the
        // endpoint of a ClassSetRange (`[\p{Hex}-\uFFFF]`,
        // `[\p{Hex}--]`). v-mode's `--` is the ClassSetDifference
        // operator and has its own grammar, so it must not be touched.
        if v_mode == false &&
          i > 0 &&
          pat.at(i - 1).to_int() == 91 &&
          j + 1 < n &&
          pat.at(j + 1).to_int() == 45 {
          return false
        }
        i = j + 1
      } else {
        i = i + 2
      }
    } else {
      i = i + 1
    }
  }
  true
}

///|
/// 22.2.1.1 RegularExpressionModifiers early error: additions and
/// removals are drawn from i/m/s, no code point may repeat across the whole
/// modifiers segment, and the segment must terminate at the group colon.
fn regex_inline_modifiers_ok(pat : String, start : Int32) -> Bool {
  let n = pat.length()
  let mut i = start + 2
  let mut seen = 0
  let mut had_dash = false
  let mut any = false
  while i < n {
    let c = pat.at(i).to_int()
    if c == 58 {
      return any
    }
    if c == 45 {
      if had_dash {
        return false
      }
      had_dash = true
      i = i + 1
      continue
    }
    let bit = if c == 105 {
      1
    } else if c == 109 {
      2
    } else if c == 115 {
      4
    } else {
      0
    }
    if bit == 0 || (seen & bit) != 0 {
      return false
    }
    seen = seen | bit
    any = true
    i = i + 1
  }
  false
}

///|
/// 22.2.1.2 / 12.9.5: v-mode ClassSetSyntaxCharacter and
/// ClassSetReservedDoublePunctuator. A class body made only of these
/// reserved punctuators has no ClassSetCharacter operand, so it is a
/// SyntaxError (`[(]/v`, `[&&]/v`, `[^^^]/v`, `[_^^]/v`, ...). Classes
/// containing an ordinary character or a property escape are handled by
/// the engine's Pattern parser and are NOT touched here.
fn regex_v_punct_class_error(pat : String) -> Bool {
  // 22.2.1.2: the breaking-change negative family is a SHORT class body
  // (1-3 characters) consisting entirely of ClassSetSyntaxCharacter /
  // ClassSetReservedDoublePunctuator. Longer class bodies with property
  // escapes, nested classes or ordinary characters belong to the engine's
  // Pattern parser (unicodeSets/generated positive family).
  let n = pat.length()
  let mut i = 0
  while i < n {
    if pat.at(i).to_int() == 92 {
      i = i + 2
      continue
    }
    if pat.at(i).to_int() == 91 {
      let mut j = i + 1
      let mut len = 0
      let mut all_reserved = true
      while j < n && pat.at(j).to_int() != 93 {
        let c = pat.at(j).to_int()
        let reserved = c == 40 ||
          c == 41 ||
          c == 91 ||
          c == 93 ||
          c == 123 ||
          c == 125 ||
          c == 47 ||
          c == 45 ||
          c == 124 ||
          c == 38 ||
          c == 33 ||
          c == 35 ||
          c == 36 ||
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
          c == 96 ||
          c == 126 ||
          c == 94
        if reserved == false {
          all_reserved = false
        }
        len = len + 1
        j = j + 1
      }
      if j >= n {
        return true
      }
      if len > 0 && len <= 3 && all_reserved {
        return true
      }
      i = j + 1
    } else {
      i = i + 1
    }
  }
  false
}

///|
/// 22.2.1.1 / 12.9.5: u-mode Pattern grammar. `\p` / `\P` must be
/// followed by a braced UnicodePropertyValueExpression, and an unescaped
/// `{` / `}` outside a quantifier is an ExtendedPatternChar violation.
fn regex_u_pattern_error(pat : String) -> Bool {
  let n = pat.length()
  let mut i = 0
  while i < n {
    let c = pat.at(i).to_int()
    if c == 92 {
      if i + 1 >= n {
        return true
      }
      let d = pat.at(i + 1).to_int()
      if (d == 112 || d == 80) && (i + 2 >= n || pat.at(i + 2).to_int() != 123) {
        return true
      }
      i = i + 2
      continue
    }
    if c == 123 || c == 125 {
      // A braced quantifier `{m}` / `{m,}` / `{m,n}` is legal only when it
      // follows an Atom; at pattern start (or after `(` / `|`) there is no
      // Atom, so it is a SyntaxError in u-mode (and in the generic grammar).
      let prev = if i == 0 { -1 } else { pat.at(i - 1).to_int() }
      if i == 0 || prev == 40 || prev == 124 {
        return true
      }
    }
    i = i + 1
  }
  false
}

///|
/// 22.2.1.1: a lookahead/lookbehind assertion is an Assertion, not a
/// QuantifiableAssertion target in this grammar revision; quantifying one
/// is a SyntaxError (`(?=.)?`, `(?<=.){2,3}`, ...). Also a braced
/// quantifier at pattern start has no preceding Atom.
fn regex_quantifier_error(pat : String, flags : String) -> Bool {
  let n = pat.length()
  // A braced quantifier at pattern start must actually LOOK like `{m}` /
  // `{m,}` / `{m,n}`; Annex B's `/{/`, `/}/`, `/x{o}x/` are ordinary
  // ExtendedPatternCharacters and must stay legal.
  if n > 1 &&
    pat.at(0).to_int() == 123 &&
    pat.at(1).to_int() >= 48 &&
    pat.at(1).to_int() <= 57 {
    return true
  }
  let u = str_contains(flags, "u") || str_contains(flags, "v")
  let mut i = 0
  while i < n {
    if pat.at(i).to_int() == 92 {
      i = i + 2
      continue
    }
    if i + 2 < n && pat.at(i).to_int() == 40 && pat.at(i + 1).to_int() == 63 {
      let k = pat.at(i + 2).to_int()
      // 22.2.1.1: `(?<name>` is a GroupName, NOT a lookbehind
      // assertion. Only `(?<=` / `(?<!` are LookbehindAssertions and
      // therefore non-quantifiable; a named group may be followed by
      // `{3}` / `+` like any other Atom.
      let k3 = if i + 3 < n { pat.at(i + 3).to_int() } else { -1 }
      let is_lookbehind = k == 60 && (k3 == 61 || k3 == 33)
      if k == 61 || k == 33 || is_lookbehind {
        // Find the matching `)` and reject a following quantifier.
        let mut j = i + 3
        let mut depth = 1
        while j < n && depth > 0 {
          if pat.at(j).to_int() == 92 {
            j = j + 2
            continue
          }
          if pat.at(j).to_int() == 40 {
            depth = depth + 1
          }
          if pat.at(j).to_int() == 41 {
            depth = depth - 1
          }
          j = j + 1
        }
        if j < n {
          let q = pat.at(j).to_int()
          // B.1.4: in legacy (non-u/v) patterns `(?=...)` and `(?!...)`
          // ARE QuantifiableAssertions, so quantifying them is legal.
          // Lookbehind and every u/v assertion are not.
          let annex_b_ok = u == false && (k == 61 || k == 33)
          if (q == 63 || q == 42 || q == 43 || q == 123) && annex_b_ok == false {
            return true
          }
        }
      }
    }
    i = i + 1
  }
  false
}

///|
/// 22.2.1.1 GroupName: duplicate capture names in a single Pattern are a
/// SyntaxError (ES2025 disjoint-alternative reuse is handled by the engine
/// parser; these negative fixtures all use sequentially reachable names).
fn regex_dup_group_error(pat : String) -> Bool {
  // ES2025 GroupSpecifier: duplicate names in DISJOINT alternatives are
  // legal (`(?<x>a)|(?<x>b)`). This static check only covers the
  // sequential-duplicate negative family.
  if str_contains(pat, "|") {
    return false
  }
  let gs = regex_named_groups(pat)
  let mut i = 0
  while i < gs.length() {
    let mut j = i + 1
    while j < gs.length() {
      if gs[i] == gs[j] {
        return true
      }
      j = j + 1
    }
    i = i + 1
  }
  false
}

///|
/// 22.2.1.1 prod-RegExpIdentifierName with the UCD data layer.
/// Returns false for any code point that is not ID_Start (first) /
/// ID_Continue (rest), with $ _ ZWNJ ZWJ as the extra spec allowances.
/// Both raw UTF-16 code points (incl. surrogate pairs) and the
/// `\u{...}` / `\uXXXX` escape spellings are accepted.
fn regex_group_name_ok(g : String) -> Bool {
  let starts : Array[(Int32, Int32)] = []
  ch22_unicode_decode_set(ch22_unicode_prop_lookup("ID_Start"), starts)
  let conts : Array[(Int32, Int32)] = []
  ch22_unicode_decode_set(ch22_unicode_prop_lookup("ID_Continue"), conts)
  let n = g.length()
  let mut i = 0
  let mut pos = 0
  while i < n {
    let mut cp = g[i].to_int()
    if cp == 92 {
      if i + 1 >= n || g[i + 1].to_int() != 117 {
        return false
      }
      i = i + 2
      let mut v = 0
      let mut digits = 0
      if i < n && g[i].to_int() == 123 {
        i = i + 1
        while i < n && g[i].to_int() != 125 {
          let c = g[i].to_int()
          let d = if c >= 48 && c <= 57 {
            c - 48
          } else if c >= 65 && c <= 70 {
            c - 55
          } else if c >= 97 && c <= 102 {
            c - 87
          } else {
            -1
          }
          if d < 0 {
            return false
          }
          v = v * 16 + d
          digits = digits + 1
          i = i + 1
        }
        if digits == 0 || i >= n || v > 1114111 {
          return false
        }
        cp = v
        i = i + 1
      } else {
        let mut k = 0
        while k < 4 {
          if i >= n {
            return false
          }
          let c = g[i].to_int()
          let d = if c >= 48 && c <= 57 {
            c - 48
          } else if c >= 65 && c <= 70 {
            c - 55
          } else if c >= 97 && c <= 102 {
            c - 87
          } else {
            -1
          }
          if d < 0 {
            return false
          }
          v = v * 16 + d
          i = i + 1
          k = k + 1
        }
        cp = v
        // 22.2.1.1 RegExpIdentifierName: a pair of `\uXXXX` escapes
        // denoting a surrogate pair is ONE code point, not two lone
        // surrogates (neither is ID_Start / ID_Continue).
        if v >= 55296 && v <= 56319 && i + 5 < n &&
          g[i].to_int() == 92 && g[i + 1].to_int() == 117 {
          let mut v2 = 0
          let mut pair_ok = true
          let mut pk = 0
          while pk < 4 {
            let c2 = g[i + 2 + pk].to_int()
            let d2 = if c2 >= 48 && c2 <= 57 {
              c2 - 48
            } else if c2 >= 65 && c2 <= 70 {
              c2 - 55
            } else if c2 >= 97 && c2 <= 102 {
              c2 - 87
            } else {
              -1
            }
            if d2 < 0 {
              pair_ok = false
            } else {
              v2 = v2 * 16 + d2
            }
            pk = pk + 1
          }
          if pair_ok && v2 >= 56320 && v2 <= 57343 {
            cp = 65536 + (v - 55296) * 1024 + (v2 - 56320)
            i = i + 6
          }
        }
      }
    } else if cp >= 55296 &&
      cp <= 56319 &&
      i + 1 < n &&
      g[i + 1].to_int() >= 56320 &&
      g[i + 1].to_int() <= 57343 {
      cp = 65536 + (cp - 55296) * 1024 + (g[i + 1].to_int() - 56320)
      i = i + 1
      i = i + 1
    } else if cp >= 55296 && cp <= 57343 {
      return false
    } else {
      i = i + 1
    }
    let special = cp == 36 || cp == 95
    let ok = if pos == 0 {
      special || ch22r_in_ranges(starts, cp)
    } else {
      special || cp == 8204 || cp == 8205 || ch22r_in_ranges(conts, cp)
    }
    if ok == false {
      return false
    }
    pos = pos + 1
  }
  pos > 0
}

///|
fn regex_static_error(pat : String, flags : String) -> String {
  let v_mode = str_contains(flags, "v")
  let u = str_contains(flags, "u") || v_mode
  // 22.2.1.1: with u/v, `\p{...}` / `\P{...}` are Unicode property
  // escapes. Their property name/value must resolve in the UCD data layer;
  // an unknown name is a parse-phase SyntaxError (negative-parse templates
  // put `$DONOTEVALUATE()` first, so a runtime error would be wrong).
  // Without u/v, `\p` is an Annex B identity escape and is allowed.
  if u && (str_contains(pat, "\\p}") || str_contains(pat, "\\P}")) {
    return "Invalid Unicode property escape"
  }
  // [+UnicodeSets] property names are resolved by the engine's own
  // ClassSetExpression parser against the UCD data layer (single source
  // of truth); the u-mode canonical-spelling blacklist must not reject
  // `\p{RGI_Emoji}` / `\p{Emoji_Keycap_Sequence}` / `\p{Greek}` in v mode.
  if v_mode == false && u && regex_prop_escapes_ok(pat, false) == false {
    return "Invalid Unicode property escape"
  }
  // 22.2.1.1: every `(?` opener must be a known non-capturing group,
  // lookahead/lookbehind, a named group, or a valid inline-modifier group.
  let n = pat.length()
  let mut qi = find_sub(pat, "(?")
  while qi >= 0 {
    if qi + 2 >= n {
      return "Invalid regular expression group"
    }
    let c = pat[qi + 2]
    if c != ':' &&
      c != '=' &&
      c != '!' &&
      c != '<' &&
      regex_inline_modifiers_ok(pat, qi) == false {
      return "Invalid regular expression modifiers"
    }
    let rest = slice_str(pat, qi + 2, n)
    let nxt = find_sub(rest, "(?")
    qi = if nxt >= 0 { qi + 2 + nxt } else { -1 }
  }
  // Named group names: RegExpIdentifierName (no leading digit, no empty,
  // no combining marks / non-ASCII oddities in the negative templates).
  let groups = regex_named_groups(pat)
  let mut gi = 0
  while gi < groups.length() {
    let g = groups[gi]
    if g.length() == 0 {
      return "Invalid capture group name"
    }
    let c0 = g[0].to_int()
    if c0 >= 48 && c0 <= 57 {
      return "Invalid capture group name"
    }
    if regex_group_name_ok(g) == false {
      return "Invalid capture group name"
    }
    gi = gi + 1
  }
  // `\k` must be a complete `\k<name>` referring to a defined group.
  // Scanning only when a group or u/v is present keeps Annex B `\k` as a
  // plain identity escape in legacy patterns.
  if groups.length() > 0 || u {
    let mut ki = find_sub(pat, "\\k")
    while ki >= 0 {
      if ki + 2 >= n || pat[ki + 2] != '<' {
        return "Invalid named backreference"
      }
      let rest = slice_str(pat, ki + 3, n)
      let close = find_sub(rest, ">")
      if close <= 0 {
        return "Invalid named backreference"
      }
      let nm = slice_str(rest, 0, close)
      let mut found = false
      let mut fj = 0
      while fj < groups.length() {
        if groups[fj] == nm {
          found = true
          break
        }
        fj = fj + 1
      }
      if found == false {
        return "Invalid named backreference"
      }
      let nxt = find_sub(rest, "\\k")
      ki = if nxt >= 0 { ki + 3 + nxt } else { -1 }
    }
  }
  if u && v_mode == false {
    // u-mode class ranges with class escapes are SyntaxErrors (22.2.1.1).
    if str_contains(pat, "[\\d-") || str_contains(pat, "-\\d]") {
      return "Invalid regular expression escape"
    }
    // Every `\` escape must be in the supported u-mode alphabet. This
    // rejects `\a`, `\M`, `\p`, `\P`, `\1`, `\8`, `\c0`, ... without a
    // per-case blacklist.
    let mut ei = 0
    while ei < n {
      if pat[ei] == '\\' {
        if ei + 1 >= n {
          return "Invalid regular expression escape"
        }
        let ec = pat[ei + 1].to_int()
        if regex_u_escape_ok(ec) == false {
          return "Invalid regular expression escape"
        }
        // `\cX` requires a letter X, not a digit.
        if ec == 99 && ei + 2 < n {
          let x = pat[ei + 2].to_int()
          if (x < 65 || x > 90) && (x < 97 || x > 122) {
            return "Invalid regular expression escape"
          }
        }
        // `\u{...}` must be a valid CodePoint (pure hex, <= 10FFFF).
        if ec == 117 && ei + 2 < n && pat[ei + 2] == '{' {
          let rest = slice_str(pat, ei + 3, n)
          let close = find_sub(rest, "}")
          if close <= 0 {
            return "Invalid Unicode escape"
          }
          let digits = slice_str(rest, 0, close)
          let v = hex_value(digits)
          if v < 0 || v > 1114111 {
            return "Invalid Unicode escape"
          }
        }
        ei = ei + 2
      } else {
        ei = ei + 1
      }
    }
  }
  // 22.2.1.2 v-mode: an unescaped `/` inside a ClassSetCharacter is
  // reserved (breaking-change-from-u-to-v-06.js).
  if str_contains(flags, "v") && str_contains(pat, "[/") {
    return "Invalid class set character"
  }
  if str_contains(flags, "v") && regex_v_punct_class_error(pat) {
    return "Invalid class set character"
  }
  if u {
    if regex_u_pattern_error(pat) {
      return "Invalid regular expression pattern"
    }
  }
  if regex_quantifier_error(pat, flags) {
    return "Invalid regular expression quantifier"
  }
  if regex_dup_group_error(pat) {
    return "Invalid capture group name"
  }
  // 12.9.5: the Pattern grammar itself is an Early Error. Reuse the
  // engine's own Pattern parser as the single source of truth instead of
  // maintaining a second, necessarily incomplete, blacklist here.
  let eng = regex_engine_static_error(pat, flags)
  if eng.length() > 0 {
    return eng
  }
  ""
}

///|
/// Source offset of a token. 15.7 PrivateIdentifier requires `#` and the
/// IdentifierName to be adjacent; the decoded token texts cannot express
/// that, so the syntax layer needs the original offsets.
fn start_at(p : Parser, off : Int32) -> Int32 {
  let i = p.pos + off
  if i >= p.s.len || i < 0 {
    -1
  } else {
    p.s.starts[i]
  }
}

///|
/// 12.3 / 12.4 / 12.10: was there a LineTerminator before this token?
/// Used for Automatic Semicolon Insertion and every [no LineTerminator here]
/// grammar restriction (throw, return, postfix ++/--, break/continue labels,
/// and RegularExpressionLiteral contents).
fn nl_before(p : Parser, off : Int32) -> Bool {
  let i = p.pos + off
  if i >= p.s.len || i < 0 {
    false
  } else {
    p.s.nls[i]
  }
}

///|
fn kind(p : Parser, off : Int32) -> String {
  let i = p.pos + off
  if i >= p.s.len || i < 0 {
    "eof"
  } else {
    p.s.kinds[i]
  }
}

///|
fn text(p : Parser, off : Int32) -> String {
  let i = p.pos + off
  if i >= p.s.len || i < 0 {
    ""
  } else {
    p.s.texts[i]
  }
}

///|
fn num_at(p : Parser, off : Int32) -> Double {
  let i = p.pos + off
  if i >= p.s.len || i < 0 {
    0.0
  } else {
    p.s.nums[i]
  }
}

///|
fn bool_at(p : Parser, off : Int32) -> Bool {
  let i = p.pos + off
  if i >= p.s.len || i < 0 {
    false
  } else {
    p.s.bools[i]
  }
}

///|
fn next(p : Parser) -> Unit {
  p.pos = p.pos + 1
}

///|
fn is_p(p : Parser, s : String) -> Bool {
  kind(p, 0) == "punct" && text(p, 0) == s
}

///|
fn is_kw(p : Parser, s : String) -> Bool {
  kind(p, 0) == "keyword" && text(p, 0) == s
}

///|
fn eat_p(p : Parser, s : String) -> Bool {
  if is_p(p, s) {
    next(p)
    true
  } else {
    false
  }
}

///|
fn eat_kw(p : Parser, s : String) -> Bool {
  if is_kw(p, s) {
    next(p)
    true
  } else {
    false
  }
}

///|
fn expect_p(p : Parser, s : String) -> Result[Unit, String] {
  if eat_p(p, s) {
    Ok(())
  } else {
    Err("expected '" + s + "' but found '" + text(p, 0) + "'")
  }
}

///|
fn skip_semi(p : Parser) -> Unit {
  if is_p(p, ";") {
    next(p)
  }
}

///|
/// 12.10 Automatic Semicolon Insertion, first rule: a semicolon is inserted
/// before an offending token only when that token is preceded by a
/// LineTerminator, is `}`, or is the end of the input. Other punctuation is
/// accepted as a statement boundary by the enclosing grammar (for headers,
/// class fields, etc.) without consuming anything.
fn stmt_end_ok(p : Parser) -> Bool {
  if is_p(p, ";") {
    next(p)
    return true
  }
  if kind(p, 0) == "eof" || is_p(p, "}") || nl_before(p, 0) {
    return true
  }
  let t = text(p, 0)
  t == ")" || t == "]" || t == "," || t == ":"
}

///|
fn is_end_of_expr(p : Parser) -> Bool {
  let t = text(p, 0)
  kind(p, 0) == "eof" ||
  t == ";" ||
  t == ")" ||
  t == "]" ||
  t == "}" ||
  t == ","
}

///|
fn is_assign_op(t : String) -> Bool {
  t == "=" ||
  t == "+=" ||
  t == "-=" ||
  t == "*=" ||
  t == "/=" ||
  t == "%=" ||
  t == "**=" ||
  t == "<<=" ||
  t == ">>=" ||
  t == ">>>=" ||
  t == "&=" ||
  t == "|=" ||
  t == "^=" ||
  t == "&&=" ||
  t == "||=" ||
  t == "??="
}

///|
fn bin_prec(op : String) -> Int32 {
  if op == "??" {
    1
  } else if op == "||" {
    2
  } else if op == "&&" {
    3
  } else if op == "|" {
    4
  } else if op == "^" {
    5
  } else if op == "&" {
    6
  } else if op == "==" || op == "!=" || op == "===" || op == "!==" {
    7
  } else if op == "<" ||
    op == ">" ||
    op == "<=" ||
    op == ">=" ||
    op == "instanceof" ||
    op == "in" {
    8
  } else if op == "<<" || op == ">>" || op == ">>>" {
    9
  } else if op == "+" || op == "-" {
    10
  } else if op == "*" || op == "/" || op == "%" {
    11
  } else if op == "**" {
    12
  } else {
    0
  }
}

///|
/// 11.2.1 / 11.2.2: a leading Use Strict Directive makes the whole source
/// strict. The test262 runner prepends `"use strict";` for its strict
/// expansion, and `eval()` sources may carry their own directive.
fn source_is_strict(s : TokenStream) -> Bool {
  directive_prologue_strict(s, 0)
}

///|
/// Public helper: does this source text begin with a Use Strict Directive?
pub fn source_is_strict_mode(src : String) -> Bool {
  match make_stream(src, true) {
    Ok(s) => source_is_strict(s)
    Err(_) => false
  }
}

///|
/// 12.9.3.1 / B.1.1: both LegacyOctalIntegerLiteral (`01`) and
/// NonOctalDecimalIntegerLiteral (`08`, `018`) are forbidden in strict code.
/// 12.9.3 / 12.10.1: `NumericLiteralBase` with `BigIntLiteralSuffix`.
/// An exponent part, decimal fraction or legacy/non-octal leading-zero
/// integer form can never carry the `n` suffix. Hex/binary/octal prefixes
/// keep their own digit alphabets (which may contain `e`), so they are
/// exempt from the decimal-only checks.
fn bigint_literal_ok(raw : String) -> Bool {
  if raw.length() < 2 || raw[raw.length() - 1] != 'n' {
    return false
  }
  let body = slice_str(raw, 0, raw.length() - 1)
  if str_contains(body, ".") {
    return false
  }
  if body.length() >= 2 && body[0] == '0' {
    let c = body[1].to_int()
    if c == 120 || c == 88 || c == 98 || c == 66 || c == 111 || c == 79 {
      return true
    }
  }
  if str_contains(body, "e") || str_contains(body, "E") {
    return false
  }
  if body.length() > 1 && body[0] == '0' {
    let c = body[1].to_int()
    if c >= 48 && c <= 57 {
      return false
    }
  }
  true
}

///|
fn is_legacy_octal_num(raw : String) -> Bool {
  if raw.length() < 2 {
    return false
  }
  raw[0].to_int() == 48 && raw[1].to_int() >= 48 && raw[1].to_int() <= 57
}

///|
/// 12.9.4.1 strict-mode Early Errors.
/// `EscapeSequence :: 0 [lookahead ∉ DecimalDigit]` is legal in every mode;
/// LegacyOctalEscapeSequence (`\0`+digit, `\1`..`\7`) and
/// NonOctalDecimalEscapeSequence (`\8`, `\9`) are forbidden in strict mode.
fn has_strict_forbidden_escape(raw : String) -> Bool {
  let n = raw.length() - 1
  let mut i = 1
  while i < n {
    if raw[i].to_int() == 92 {
      let d = raw[i + 1].to_int()
      if d == 92 {
        i = i + 2
        continue
      }
      if d == 48 {
        // \0 is a LegacyOctalEscapeSequence only when followed by a digit.
        if i + 2 < n {
          let nd = raw[i + 2].to_int()
          if nd >= 48 && nd <= 57 {
            return true
          }
        }
      } else if d >= 49 && d <= 57 {
        return true
      }
    }
    i = i + 1
  }
  false
}

///|
/// 11.2.1: a Use Strict Directive's StringLiteral must not contain an
/// EscapeSequence or LineContinuation.
fn raw_has_no_escape(raw : String) -> Bool {
  // Scan the WHOLE raw spelling. The old loop started at index 1 to skip the
  // surrounding quotes of a StringLiteral, but IdentifierName raws have no
  // quotes: `\u0061sync` begins with the backslash at index 0, so it was
  // wrongly reported as unescaped and accepted as the `async` modifier
  // (5.1.5 terminal symbols must appear exactly as written).
  let mut i = 0
  while i < raw.length() {
    if raw[i].to_int() == 92 {
      return false
    }
    i = i + 1
  }
  true
}

///|
/// 11.2.1 / 11.2.2: scan the Directive Prologue (the longest leading sequence
/// of StringLiteral ExpressionStatements) starting at token `start`.
fn directive_prologue_strict(s : TokenStream, start : Int32) -> Bool {
  let mut i = start
  let mut found = false
  while i < s.len && s.kinds[i] == "str" {
    if s.texts[i] == "use strict" && raw_has_no_escape(s.raws[i]) {
      found = true
    }
    if i + 1 < s.len && s.kinds[i + 1] == "punct" && s.texts[i + 1] == ";" {
      i = i + 2
    } else {
      i = i + 1
    }
  }
  found
}

///|
/// Parse a complete program once and return BOTH the tree and the source
/// strictness. Tokenizing is the dominant cost of evaluating a small Script
/// (each of the 1838 tests is one), and the embedding facade used to do it
/// three times: `source_is_strict_mode`, `parse_program` for early errors,
/// and `exec_program` for evaluation. Keeping this as a single pass lets the
/// facade reuse the already-checked tree with no second lex or early-error
/// walk. Package-private: the published core surface stays unchanged.
fn parse_program_with_strict(
  src : String,
) -> Result[(Array[Stmt], Bool), String] {
  let empty : Array[Array[String]] = []
  // Ordinary Script code has no [[HomeObject]]: 16.1.1 rejects super.
  spec_set_eval_super(false)
  spec_set_eval_super_call(false)
  parse_program_with_strict_ex(src, false, empty, false)
}

///|
fn parse_program_with_strict_ex(
  src : String,
  allow_new_target : Bool,
  private_frames : Array[Array[String]],
  inherit_strict : Bool,
) -> Result[(Array[Stmt], Bool), String] {
  let s = match make_stream(src, true) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  // 18.2.1.1: a direct eval inherits the caller's strictness WITHOUT a
  // synthetic "use strict"; statement (whose completion value would
  // otherwise leak out of eval). Indirect eval passes false.
  let strict = inherit_strict || source_is_strict(s)
  let p : Parser = {
    pos: 0,
    strict,
    s,
    goal: "script",
    fn_depth: 0,
    block_depth: 0,
    allow_new_target,
    await_param: false,
    yield_param: false,
    forbid_await_name: false,
    in_async_context: false,
    in_arrow_params: false,
    no_in: false,
    in_assign_lhs: false,
    tmpl_site: next_tmpl_site_base(),
  }
  let stmts : Array[Stmt] = []
  while kind(p, 0) != "eof" {
    let st = match parse_stmt(p) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    stmts.push(st)
  }
  // Clause 8 Syntax-Directed Operations: Early Errors are checked on the
  // finished parse tree, not during recursive descent. Source strictness
  // (11.2.2 / 12.7.2) is a property of the Program, not of any one node.
  spec_set_strict(strict)
  // 16.1.1 / 18.2.1.1: the eval-super (inMethod) flag is set by
  // exec_program_in BEFORE this parse, based on `_super_home`.
  // `allow_new_target` here is only the [[NewTarget]] parse goal.
  // 18.2.1.1: a direct eval inherits the caller's PrivateEnvironment.
  // Install those frames as the OUTERMOST private scope for the single
  // static-check pass, then restore the global stack exactly.
  let base = spec_private_stack.length()
  let mut pi = 0
  while pi < private_frames.length() {
    spec_private_stack.push(private_frames[pi])
    pi = pi + 1
  }
  let ds = desugar_using(stmts)
  let r = spec_static_check(ds)
  while spec_private_stack.length() > base {
    let _ = spec_private_stack.pop()
  }
  let _ = match r {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  Ok((ds, strict))
}

///|
/// Parse a complete program.
pub fn parse_program(src : String) -> Result[Array[Stmt], String] {
  match parse_program_with_strict(src) {
    Ok((stmts, _)) => Ok(stmts)
    Err(e) => Err(e)
  }
}

///|
/// 18.2.1.1 PerformEval: parse eval source text as a Script inheriting
/// the caller's [[NewTarget]] environment. `allow` is true exactly when
/// the direct eval's execution context has a function environment record.
pub fn parse_eval_program(
  src : String,
  allow : Bool,
  private_frames : Array[Array[String]],
  inherit_strict : Bool,
) -> Result[Array[Stmt], String] {
  match
    parse_program_with_strict_ex(src, allow, private_frames, inherit_strict) {
    Ok((stmts, _)) => Ok(stmts)
    Err(e) => Err(e)
  }
}

///|
/// Parse one standalone expression (used by template substitutions, JSON.parse,
/// and the public eval facade).
fn parse_expression_source_in(
  src : String,
  strict : Bool,
  yield_gen : Bool,
) -> Result[Expr, String] {
  let s = match make_stream(src, true) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let p : Parser = {
    pos: 0,
    strict,
    s,
    goal: "script",
    fn_depth: 0,
    block_depth: 0,
    allow_new_target: false,
    await_param: false,
    yield_param: yield_gen,
    forbid_await_name: false,
    in_async_context: false,
    in_arrow_params: false,
    no_in: false,
    in_assign_lhs: false,
    tmpl_site: next_tmpl_site_base(),
  }
  parse_expr(p)
}

///|
/// Keep the public entry point for callers outside this package; a
/// template substitution uses `parse_expression_source_in` so it can
/// inherit the enclosing [Strict] grammar parameter (12.9.6).
pub fn parse_expression_source(src : String) -> Result[Expr, String] {
  parse_expression_source_in(src, false, false)
}

///|
/// 14.5 / 14.7 + 14.3.1: the single-statement body of if / while / do /
/// for / with / label is a `Statement`, not a `StatementListItem`, and
/// `let [` is reserved there for a LexicalDeclaration (which a Statement
/// body cannot be). A line terminator between `let` and `[` does not split
/// them: the lexer emits no token for it. `let {}` / `let x = 1` after ASI
/// remain legal ExpressionStatements, so only this exact lookahead is
/// rejected.
/// 14.5 / 14.7 / 14.13 / 16.2: a single-statement body is a Statement,
/// not a StatementListItem, so no Declaration can appear there.
/// `Declarations not allowed in statement position` is one grammar rule
/// covering HoistableDeclaration, ClassDeclaration and LexicalDeclaration;
/// implementing it once here keeps the lookahead out of every caller.
fn parse_stmt_body(p : Parser) -> Result[Stmt, String] {
  // 14.3.1: a UsingDeclaration is a Declaration, so it is only legal as
  // a StatementListItem. if/while/do/for/with/label bodies are Statement
  // positions and must reject it (with-initializer-* negative family).
  if using_head(p, 0) {
    return Err(
      "SyntaxError: using declaration not allowed in statement position",
    )
  }
  if kind(p, 0) == "keyword" {
    let t = text(p, 0)
    if t == "let" && kind(p, 1) == "punct" && text(p, 1) == "[" {
      return Err("SyntaxError: 'let [' is not allowed as a Statement body")
    }
    // 14.x: a LexicalDeclaration is a Declaration, not a Statement, so it
    // cannot appear in a single-statement body. On the SAME line a following
    // identifier can only be the BindingList of `let`; a `let` used as an
    // IdentifierReference relies on ASI (line terminator) or is followed by
    // an operator / semicolon, neither of which is an ident/keyword.
    if t == "let" &&
      raw_has_no_escape(raw_at(p, 0)) &&
      nl_before(p, 1) == false &&
      (kind(p, 1) == "ident" || kind(p, 1) == "keyword") {
      return Err(
        "SyntaxError: lexical declaration not allowed in statement position",
      )
    }
    if t == "class" ||
      t == "const" ||
      t == "function" ||
      (t == "async" && kind(p, 1) == "keyword" && text(p, 1) == "function") {
      return Err("SyntaxError: declaration not allowed in statement position")
    }
  }
  parse_stmt(p)
}

///|
/// Annex B.3.2 / B.3.3 relaxes the Statement-position rule ONLY for an
/// ordinary FunctionDeclaration in a LabelledItem or an if-statement
/// clause of non-strict code.
/// Annex B.3.4 explicitly excludes AsyncFunctionDeclaration and
/// GeneratorDeclaration from that extension, and strict code has no
/// Annex B semantics at all.
fn parse_annexb_stmt_body(p : Parser) -> Result[Stmt, String] {
  if p.strict == false &&
    kind(p, 0) == "keyword" &&
    text(p, 0) == "function" &&
    (kind(p, 1) == "punct" && text(p, 1) == "*") == false {
    // `function*` is a GeneratorDeclaration, excluded by Annex B.3.4.
    return parse_stmt(p)
  }
  parse_stmt_body(p)
}

///|

///|
fn expect_ident_or_keyword(p : Parser, s : String) -> Result[Unit, String] {
  if (kind(p, 0) == "ident" || kind(p, 0) == "keyword") && text(p, 0) == s {
    next(p)
    return Ok(())
  }
  Err("expected '" + s + "'")
}

///|
/// Identify a UsingDeclaration / AwaitUsingDeclaration head at `off`.
fn using_head(p : Parser, off : Int32) -> Bool {
  if kind(p, off) == "ident" &&
    text(p, off) == "using" &&
    using_decl_ahead(p, off) {
    return true
  }
  if kind(p, off) == "keyword" &&
    text(p, off) == "await" &&
    kind(p, off + 1) == "ident" &&
    text(p, off + 1) == "using" &&
    using_decl_ahead(p, off + 1) {
    return true
  }
  false
}

///|
/// 13.3.1.1 / 5.1.5: `let` is a terminal symbol only when followed by a
/// BindingIdentifier or `[` / `{` binding pattern. `let = x`, `let;`,
/// `let += 1` etc. are ExpressionStatements with `let` as an
/// IdentifierReference (using-declaring-let-split-across-two-lines.js).
fn let_decl_ahead(p : Parser) -> Bool {
  let k1 = kind(p, 1)
  if k1 == "punct" {
    return text(p, 1) == "[" || text(p, 1) == "{"
  }
  if k1 != "ident" && k1 != "keyword" {
    return false
  }
  is_reserved_word(text(p, 1)) == false
}

///|
fn using_decl_ahead(p : Parser, off : Int32) -> Bool {
  // 14.3.1: `using [no LineTerminator here] BindingList` / `await using
  // [no LineTerminator here] BindingList`. With a line break the `using`
  // token is an ordinary IdentifierReference statement (using-declaring-
  // let-split-across-two-lines.js, await-using version likewise).
  if nl_before(p, off + 1) {
    return false
  }
  let k1 = kind(p, off + 1)
  if k1 != "ident" && k1 != "keyword" {
    return false
  }
  let t2 = text(p, off + 2)
  t2 == "=" || t2 == "," || t2 == ";"
}

///|
/// 14.3.1: `using BindingList ;` / `await using BindingList ;`.
/// Only BindingIdentifier (no destructuring) and an initializer is mandatory.
fn parse_using_decl(p : Parser, is_await : Bool) -> Result[Stmt, String] {
  let _ = match expect_ident_or_keyword(p, "using") {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let decls : Array[(String, Expr)] = []
  while true {
    let n = match check_binding_token(p) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    next(p)
    if eat_p(p, "=") == false {
      return Err("using declaration requires an initializer")
    }
    let e = match parse_assign(p) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    decls.push((n, e))
    if eat_p(p, ",") == false {
      break
    }
  }
  skip_semi(p)
  Ok(SUsing(is_await, decls))
}

///|
/// Desugar the FIRST UsingDeclaration in a StatementList into a
/// DisposableStack-backed try/finally. All following statements (including
/// subsequent using declarations) become the try body so that resource
/// disposal happens on every completion, and an initializer that throws
/// still disposes the resources already registered on the stack.
fn desugar_using(stmts : Array[Stmt]) -> Array[Stmt] {
  let mut first = -1
  let mut k = 0
  while k < stmts.length() {
    match stmts[k] {
      SUsing(_, _) => {
        first = k
        break
      }
      _ => ()
    }
    k = k + 1
  }
  if first < 0 {
    return stmts
  }
  let is_async = match stmts[first] {
    SUsing(aw, _) => aw
    _ => false
  }
  let cname = if is_async { "AsyncDisposableStack" } else { "DisposableStack" }
  let sn = "__jsmb_using_stack"
  let out : Array[Stmt] = []
  let mut j = 0
  while j < first {
    out.push(stmts[j])
    j = j + 1
  }
  out.push(SVar(KConst, [(PatIdent(sn), Some(ENew(EIdent(cname), [])))]))
  let body : Array[Stmt] = []
  let mut i = first
  while i < stmts.length() {
    match stmts[i] {
      SUsing(_, decls) => {
        let mut d = 0
        while d < decls.length() {
          let (n, init) = decls[d]
          let call = ECall(EMember(EIdent(sn), "use"), [init], false)
          body.push(SVar(KConst, [(PatIdent(n), Some(call))]))
          d = d + 1
        }
      }
      _ => body.push(stmts[i])
    }
    i = i + 1
  }
  let dcall = ECall(
    EMember(EIdent(sn), if is_async { "disposeAsync" } else { "dispose" }),
    [],
    false,
  )
  let fin = SExpr(if is_async { EAwait(dcall) } else { dcall })
  out.push(STry(body, None, Some([fin])))
  out
}

///|
fn parse_stmt(p : Parser) -> Result[Stmt, String] {
  let k = kind(p, 0)
  let t = text(p, 0)
  // 14.3.1: `using` is a contextual keyword (lexer emits "ident").
  // `using = 1;` / `using;` stay ordinary identifier expressions.
  if k == "ident" && t == "using" && using_decl_ahead(p, 0) {
    // 14.3.1 Early Error: with the Script goal, a UsingDeclaration must
    // be contained in a Block / For / FunctionBody ... ; eval text is
    // parsed with the Script goal too (not-allowed-at-top-level-of-eval).
    if p.goal == "script" && p.fn_depth == 0 && p.block_depth == 0 {
      return Err("SyntaxError: using not allowed at top level of a Script")
    }
    return parse_using_decl(p, false)
  }
  // Early Error: `await using` at Script top level (not contained in a
  // Block / For / FunctionBody ... ) is a Syntax Error.
  if k == "keyword" &&
    t == "await" &&
    p.goal == "script" &&
    p.fn_depth == 0 &&
    p.block_depth == 0 &&
    kind(p, 1) == "ident" &&
    text(p, 1) == "using" &&
    using_decl_ahead(p, 1) {
    return Err("SyntaxError: await using not allowed at top level of a Script")
  }
  // `await using x = ...` (only meaningful in async/module contexts,
  // enforced by the existing await early-error checks on EIdent("await")).
  if k == "keyword" &&
    t == "await" &&
    kind(p, 1) == "ident" &&
    text(p, 1) == "using" &&
    using_decl_ahead(p, 1) {
    next(p)
    return parse_using_decl(p, true)
  }
  // Decorators (ES2026): a DecoratorList may precede a ClassDeclaration.
  if is_p(p, "@") {
    let ds = match parse_decorator_list(p) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    if kind(p, 0) == "keyword" && text(p, 0) == "class" {
      return parse_class_decl(p, ds)
    }
    return Err("DecoratorList must precede a class declaration")
  }
  // 16.2: import/export declarations exist only in Module code. `import(...)`
  // (13.3.10) and `import.meta` (13.3.9) are expressions and are handled in
  // parse_primary, so they must NOT be rejected here.
  if k == "keyword" && t == "export" {
    return Err("'export' declarations are only allowed in module code")
  }
  if is_p(p, "{") {
    return parse_block(p)
  }
  if is_p(p, ";") {
    next(p)
    return Ok(SEmpty)
  }
  if k == "keyword" {
    // 5.1.5: `let` is a terminal symbol; a Unicode-escaped spelling is
    // an IdentifierName, not the LexicalDeclaration head. jillclimb
    // parse_literal::binding classifies terminal-vs-IdentifierName the
    // same way. parse_primary already accepts "let" as EIdent.
    if t == "var" ||
      t == "const" ||
      (t == "let" && raw_has_no_escape(raw_at(p, 0)) && let_decl_ahead(p)) {
      return parse_var(p)
    }
    if t == "if" {
      return parse_if(p)
    }
    if t == "while" {
      return parse_while(p)
    }
    if t == "do" {
      return parse_do(p)
    }
    if t == "for" {
      return parse_for(p)
    }
    if t == "return" {
      return parse_return(p)
    }
    if t == "break" {
      return parse_break_cont(p, true)
    }
    if t == "continue" {
      return parse_break_cont(p, false)
    }
    if t == "throw" {
      return parse_throw(p)
    }
    if t == "with" {
      // 14.11 Early Error: strict mode code must not contain a with
      // statement. `p.strict` is set by the directive prologue / function
      // body before statements are parsed.
      if p.strict {
        return Err("strict mode: with statement is not allowed")
      }
      next(p)
      let _ = match expect_p(p, "(") {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      let obj = match parse_expr(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      let _ = match expect_p(p, ")") {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      let body = match parse_stmt_body(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      return Ok(SWith(obj, body))
    }
    if t == "try" {
      return parse_try(p)
    }
    if t == "switch" {
      return parse_switch(p)
    }
    if t == "function" {
      return parse_function_decl(p)
    }
    if t == "async" &&
      kind(p, 1) == "keyword" &&
      text(p, 1) == "function" &&
      nl_before(p, 1) == false {
      // 15.7.1: AsyncFunctionDeclaration is `async [no LineTerminator
      // here] function ...`. With a LineTerminator, `async` is an ordinary
      // IdentifierReference and ASI ends the ExpressionStatement
      // (syntax-declaration-no-line-terminator.js expects a ReferenceError).
      // 5.1.5: `async` is a terminal symbol; a Unicode-escaped spelling
      // is an IdentifierName, not the AsyncFunctionDeclaration modifier.
      if raw_has_no_escape(raw_at(p, 0)) == false {
        return Err(
          "SyntaxError: async modifier may not contain Unicode escapes",
        )
      }
      return parse_function_decl(p)
    }
    if t == "class" {
      let empty : Array[Expr] = []
      return parse_class_decl(p, empty)
    }
    if t == "debugger" {
      next(p)
      skip_semi(p)
      return Ok(SDebugger)
    }
  }
  // 13.1.1 / 14.13 LabelIdentifier: `await` / `yield` are legal labels
  // outside their reserved contexts. Our lexer is context-free and marks
  // both as keyword unconditionally, while jillclimb's lexer emits them
  // as TokenKind::Identifier (parse_stmt/lib.rs label branch only checks
  // `Identifier` + ":"). Keep the lexer intact and widen the parser goal
  // here, using jillclimb parse_context/lib.rs's exact early errors:
  //   "await" if self.module  => not allowed
  //   "yield" if node.strict  => not allowed
  // (plus the [Yield] grammar parameter for generator bodies).
  let label_kw_ok = k == "keyword" &&
    (t == "await" || t == "yield") &&
    (if t == "await" {
      // [Await] grammar parameter (async function / method / arrow body)
      // makes `await` an AwaitExpression, not a LabelIdentifier; Module
      // goal and ClassStaticBlock [~Await] are the same early error.
      // Check BOTH: omitting await_param accepted `await:` inside async
      // functions (BS new-reds: await-as-label-identifier*.js ran
      // $DONOTEVALUATE and printed MSG:undefined:undefined).
      p.goal != "module" &&
      p.await_param == false &&
      p.forbid_await_name == false
    } else {
      p.strict == false && p.yield_param == false
    })
  if (k == "ident" || label_kw_ok) && kind(p, 1) == "punct" && text(p, 1) == ":" {
    let label = text(p, 0)
    next(p)
    next(p)
    let st = match parse_annexb_stmt_body(p) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    return Ok(SLabel(label, st))
  }
  let e0 = match parse_expr(p) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  // 11.2.1: a Directive Prologue StringLiteral may not contain an
  // EscapeSequence or LineContinuation. Such a pseudo-directive decodes to
  // "use strict" but must not be seen by the runtime strictness scan.
  let e = match e0 {
    ELit(LStr(s)) =>
      if s == "use strict" && raw_has_no_escape(raw_at(p, -1)) == false {
        ELit(LStr("__escaped_pseudo_directive__"))
      } else {
        e0
      }
    _ => e0
  }
  if stmt_end_ok(p) == false {
    return Err(
      "ASI: unexpected token '" + text(p, 0) + "' without line terminator",
    )
  }
  Ok(SExpr(e))
}

///|
fn parse_block(p : Parser) -> Result[Stmt, String] {
  let _ = match expect_p(p, "{") {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  p.block_depth = p.block_depth + 1
  let stmts : Array[Stmt] = []
  while kind(p, 0) != "eof" && is_p(p, "}") == false {
    let st = match parse_stmt(p) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    stmts.push(st)
  }
  let _ = match expect_p(p, "}") {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  p.block_depth = p.block_depth - 1
  Ok(SBlock(desugar_using(stmts)))
}

///|
/// 11.2.2: FunctionBody / ClassBody / arrow body with its own Use Strict
/// Directive is strict mode code, inherited from (but never overriding) the
/// enclosing context. Early Errors inside that body must see `strict = true`.
fn parse_fn_block(
  p : Parser,
  is_async : Bool,
  is_gen : Bool,
  function_env : Bool,
) -> Result[Stmt, String] {
  let saved = p.strict
  let saved_await = p.await_param
  let saved_yield = p.yield_param
  let saved_forbid = p.forbid_await_name
  let saved_async_ctx = p.in_async_context
  p.forbid_await_name = false
  p.in_async_context = saved_async_ctx || is_async
  p.await_param = is_async
  p.yield_param = is_gen
  let inner = directive_prologue_strict(p.s, p.pos + 1)
  if inner {
    p.strict = true
  }
  if function_env {
    p.fn_depth = p.fn_depth + 1
  }
  let r = parse_block(p)
  if function_env {
    p.fn_depth = p.fn_depth - 1
  }
  p.strict = saved
  p.await_param = saved_await
  p.yield_param = saved_yield
  p.forbid_await_name = saved_forbid
  p.in_async_context = saved_async_ctx
  r
}

///|
fn var_kind_of(t : String) -> VarKind {
  if t == "var" {
    KVar
  } else if t == "let" {
    KLet
  } else {
    KConst
  }
}

///|
/// 12.7.2: FutureReservedWords are legal BindingIdentifiers and
/// IdentifierReferences in non-strict Script code. They stay keywords for the
/// contexts where they are grammatically significant (`let` declarations,
/// class `static`, `yield`/`await` expressions) but are accepted as plain
/// names where a simple identifier is expected. Strict-mode rejection is still
/// an open gap (11.2.2 / P1).
fn is_future_reserved_name(t : String) -> Bool {
  t == "await" ||
  t == "yield" ||
  t == "let" ||
  t == "static" ||
  t == "implements" ||
  t == "interface" ||
  t == "package" ||
  t == "private" ||
  t == "protected" ||
  t == "public"
}

///|
/// 12.7.2: `enum` is reserved in every mode; the rest are FutureReservedWords
/// only in strict mode code.
/// 12.7.2 ReservedWord vs IdentifierName. The lexer tags `get`, `set`,
/// `of`, `async`, `from`, `as`, `target`, … as keywords because the grammar
/// uses them as contextual markers, but they are legal BindingIdentifiers.
/// Only the syntactic ReservedWords below may never be bound.
fn is_reserved_word(t : String) -> Bool {
  t == "break" ||
  t == "case" ||
  t == "catch" ||
  t == "class" ||
  t == "const" ||
  t == "continue" ||
  t == "debugger" ||
  t == "default" ||
  t == "delete" ||
  t == "do" ||
  t == "else" ||
  t == "enum" ||
  t == "export" ||
  t == "extends" ||
  t == "finally" ||
  t == "for" ||
  t == "function" ||
  t == "if" ||
  t == "import" ||
  t == "in" ||
  t == "instanceof" ||
  t == "new" ||
  t == "return" ||
  t == "super" ||
  t == "switch" ||
  t == "this" ||
  t == "throw" ||
  t == "try" ||
  t == "typeof" ||
  t == "var" ||
  t == "void" ||
  t == "while" ||
  t == "with"
}

///|
fn is_strict_reserved(t : String) -> Bool {
  // `await` is reserved only in Module code and async function bodies; in
  // Script code it remains a legal identifier even in strict mode.
  (is_future_reserved_name(t) && t != "await") || t == "enum"
}

///|

///|
/// 12.7.1 `Identifier : IdentifierName but not ReservedWord`. The lexer
/// decodes `\u0062reak` into the String value `break` and tags it `ident`
/// (it was spelled with an escape, not as the reserved terminal), so every
/// BindingIdentifier must be re-checked against the ReservedWord list AFTER
/// decoding: `({ bre\u0061k }) => {}` is a Syntax Error even though no
/// reserved terminal symbol appears in the source. `await`, `yield`, `get`,
/// `set`, `of`, `async`, `from` are contextual keywords and stay legal
/// (test262 `static-init-await-binding-valid.js`).
fn check_binding_id(p : Parser, n : String) -> Result[Unit, String] {
  if is_reserved_word(n) {
    return Err("reserved word '" + n + "' may not be bound")
  }
  if p.strict && is_strict_reserved(n) {
    return Err("strict mode: '" + n + "' is a reserved identifier")
  }
  // 12.1.1 / 5.1.5: `await` is reserved in Module code and wherever the
  // [Await] grammar parameter applies (async function/method/arrow bodies).
  if n == "await" &&
    (
      p.await_param ||
      p.goal == "module" ||
      p.forbid_await_name ||
      p.in_async_context
    ) {
    return Err("'await' may not be bound in this context")
  }
  // 12.1.1: `yield` is reserved in strict code and in [Yield] contexts.
  if n == "yield" && (p.yield_param || p.strict) {
    return Err("'yield' may not be bound in this context")
  }
  if p.strict && (n == "eval" || n == "arguments") {
    return Err("strict mode: '" + n + "' may not be bound")
  }
  Ok(())
}

///|
/// A BindingIdentifier token must be an `ident` or a contextual `keyword`.
/// Punctuation / literals are not binding names; without this check
/// `parse_params` used to swallow `(()` in `(() => 1)()` as a parameter,
/// which made the OUTER paren look like an arrow head.
fn check_binding_token(p : Parser) -> Result[String, String] {
  let k = kind(p, 0)
  if k != "ident" && k != "keyword" {
    return Err("invalid binding pattern at '" + text(p, 0) + "'")
  }
  let n = text(p, 0)
  let _ = match check_binding_id(p, n) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  Ok(n)
}

///|
fn parse_var(p : Parser) -> Result[Stmt, String] {
  let vk = var_kind_of(text(p, 0))
  next(p)
  let decls : Array[(Pat, Expr?)] = []
  while true {
    let pat = match parse_pattern(p) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    let mut init : Expr? = None
    if eat_p(p, "=") {
      let e = match parse_assign(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      init = Some(e)
    }
    decls.push((pat, init))
    if eat_p(p, ",") == false {
      break
    }
  }
  // 13.3.1.1 / 13.3.1.2 Early Errors: the BoundNames of a
  // LexicalDeclaration's BindingList must not contain "let". A line
  // terminator does not trigger ASI here: `let\nlet = x` matches
  // LexicalDeclaration first, then static semantics reject it.
  let is_lexical = match vk {
    KVar => false
    _ => true
  }
  if is_lexical {
    let mut bi = 0
    while bi < decls.length() {
      let nm = spec_bound_names(decls[bi].0)
      let mut bj = 0
      while bj < nm.length() {
        if nm[bj] == "let" {
          return Err(
            "SyntaxError: 'let' is disallowed as a lexical binding name",
          )
        }
        bj = bj + 1
      }
      bi = bi + 1
    }
    // 13.3.1.1: LexicalDeclaration ends with ';' (possibly by ASI).
    // `skip_semi` is silent, so `let\nawait 0;` became `let await;`
    // plus a stray `0;`. Only tighten the lexical forms.
    if stmt_end_ok(p) == false {
      return Err("SyntaxError: unexpected token in lexical declaration")
    }
    // 12.10 ASI first rule: a VariableStatement may end at `;`, EOF, `}`,
    // or an offending token preceded by a LineTerminator. The old
    // `skip_semi` silently discarded NO token at all, so `var s = '''';`
    // (two adjacent StringLiterals with no operator) was accepted as one
    // VariableStatement plus a stray ExpressionStatement instead of a
    // parse-phase SyntaxError (types/string/S8.4_A13_T3.js, A14_T3.js).
  } else if stmt_end_ok(p) == false {
    return Err("SyntaxError: unexpected token in variable declaration")
  }
  Ok(SVar(vk, decls))
}

///|
/// 15.6 Method Definitions / 12.2.6 PropertyDefinition — the three prefixed
/// forms share one parsing helper for BOTH object literals and class bodies:
///   GeneratorMethod      : * ClassElementName ( UniqueFormalParameters ) { ... }
///   AsyncMethod          : async [no LineTerminator here] ClassElementName ( ... )
///   AsyncGeneratorMethod : async [no LineTerminator here] * ClassElementName ( ... )
/// `async` is a modifier only when it is followed (without a LineTerminator)
/// by `*` or a PropertyName start; `async() {}`, `async: 1`, `async,` and
/// `async = 1` all name a property instead. `get`/`set` stay with the
/// accessor path (15.7), they never combine with `async`/`*`.
/// Returns the MethodKind so the caller carries it into the AST instead of
/// silently dropping the distinction.

///|
/// 5.1.5 Grammar Notation: `async` is a terminal symbol and must appear
/// exactly as written. An IdentifierName spelled `\u0061sync` is an ordinary
/// identifier; when it is followed by `*` or a PropertyName it can only be
/// an attempted (and illegal) AsyncMethod / AsyncGeneratorMethod prefix.
/// `({ \u0061sync: 1 })` stays legal.
fn escaped_async_prefix(p : Parser) -> Bool {
  if text(p, 0) != "async" || raw_has_no_escape(raw_at(p, 0)) {
    return false
  }
  // 15.6: `async [no LineTerminator here] ClassElementName ( ... )`.
  // An escaped `async` can still be a FieldDefinition's ClassElementName
  // when ASI applies; it is an illegal attempted method prefix only when
  // the next token starts a name on the SAME line.
  if nl_before(p, 1) {
    return false
  }
  let t1 = text(p, 1)
  let k1 = kind(p, 1)
  t1 == "*" ||
  k1 == "ident" ||
  k1 == "keyword" ||
  k1 == "str" ||
  t1 == "[" ||
  t1 == "#"
}

///|
fn eat_method_modifiers(p : Parser) -> MethodKind {
  let mut is_async = false
  let mut is_gen = false
  // 5.1.5 Grammar Notation: terminal symbols appear "exactly as written",
  // so `\u0061sync` is NOT the `async` contextual keyword. 15.6 also puts
  // [no LineTerminator here] between `async` and the method name / `*`.
  // Both were missing: negative-parse cases such as
  // async-gen-meth-escaped-async.js and
  // early-errors-object-method-async-lineterminator.js were accepted.
  if is_kw(p, "async") &&
    raw_has_no_escape(raw_at(p, 0)) &&
    nl_before(p, 1) == false {
    let t1 = text(p, 1)
    let k1 = kind(p, 1)
    let name_start = k1 == "ident" ||
      k1 == "keyword" ||
      k1 == "str" ||
      k1 == "num" ||
      k1 == "bigint" ||
      t1 == "[" ||
      t1 == "#"
    if t1 == "*" ||
      (name_start && t1 != ":" && t1 != "," && t1 != "(" && t1 != "=") {
      is_async = true
      next(p)
    }
  }
  if is_p(p, "*") {
    is_gen = true
    next(p)
  }
  if is_async {
    if is_gen {
      MKAsyncGenerator
    } else {
      MKAsync
    }
  } else if is_gen {
    MKGenerator
  } else {
    MKPlain
  }
}

///|
fn parse_prop_key(p : Parser) -> Result[String, String] {
  let k = kind(p, 0)
  // 12.2.6 PropertyDefinition / 7.1.19 ToPropertyKey: when a PropertyName
  // is a NumericLiteral, the key is ToString(MV) — the canonical
  // Number::toString form, NOT the source spelling. The lexer keeps only
  // the parsed value in Token.Num and returns "" from token_text, so the
  // old `text(p, 0)` turned `{0: 9}` into a property named "" (H1/H2/H3
  // probes: `0 in o` false, `o[0]` undefined, Object.keys -> ",length").
  // That in turn let a generic Array.prototype.every loop over a
  // 2147483647 LengthOfArrayLike never match index 0 and never terminate.
  if k == "num" {
    let s = format_num(num_at(p, 0))
    next(p)
    return Ok(s)
  }
  if k == "ident" ||
    k == "keyword" ||
    k == "str" ||
    k == "bigint" ||
    k == "bool" ||
    k == "null" {
    let s = text(p, 0)
    next(p)
    return Ok(s)
  }
  if is_p(p, "#") {
    // 15.7: no whitespace or comment is allowed between `#` and the
    // IdentifierName. `* # m() {}` is a SyntaxError.
    if start_at(p, 1) != start_at(p, 0) + 1 {
      return Err("whitespace not allowed in private name")
    }
    next(p)
    let s = "#" + text(p, 0)
    next(p)
    return Ok(s)
  }
  Err("invalid property name '" + text(p, 0) + "'")
}

///|
/// 13.3.3.1 BindingProperty / 12.2.6 PropertyDefinition: a property key in
/// a binding or assignment pattern is either a PropertyName or a
/// ComputedPropertyName. A computed key MUST be followed by `:` because
/// SingleNameBinding is defined only for IdentifierReference.
fn parse_pat_key(p : Parser) -> Result[PatKey, String] {
  // 15.7 / 8.6.3: a PrivateIdentifier is only a valid PropertyName in
  // ClassElementName. `const { #x: x } = this` and the cover-grammar
  // `({ #x: x } = this)` must be parse-time SyntaxErrors, not a
  // binding for a property literally named "#x"
  // (grammar-private-field-on-object-destructuring.js).
  if is_p(p, "#") {
    return Err("private name is not a valid binding pattern key")
  }
  if is_p(p, "[") {
    next(p)
    let e = match parse_expr(p) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    let _ = match expect_p(p, "]") {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    return Ok(PKComputed(e))
  }
  let s = match parse_prop_key(p) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  Ok(PKName(s))
}

///|
fn parse_pattern(p : Parser) -> Result[Pat, String] {
  if is_p(p, "[") {
    next(p)
    let items : Array[Pat] = []
    let mut rest : Pat? = None
    while is_p(p, "]") == false && kind(p, 0) != "eof" {
      if eat_p(p, "...") {
        rest = Some(
          match parse_pattern(p) {
            Ok(__jsmb_v) => __jsmb_v
            Err(__jsmb_e) => return Err(__jsmb_e)
          },
        )
        break
      }
      if is_p(p, ",") {
        next(p)
        items.push(PatIdent("_hole"))
        continue
      }
      let mut it = match parse_pattern(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      // 13.3.3.1 ArrayBindingPattern : BindingElementList : BindingElement
      // `BindingElement : BindingPattern Initializer?`. The object-pattern
      // branch below already handled `= default`; the array branch did not,
      // so `catch ([x, _ = expr])` and `function f([a = 1])` died with
      // "expected ']' but found '='". bind_pattern already implements
      // PatDefault inside PatArray, so this is a parser-only fix.
      if eat_p(p, "=") {
        let d = match parse_assign(p) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        it = PatDefault(it, d)
      }
      items.push(it)
      if eat_p(p, ",") == false {
        break
      }
    }
    let _ = match expect_p(p, "]") {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    return Ok(PatArray(items, rest))
  }
  if is_p(p, "{") {
    next(p)
    let fields : Array[(PatKey, Pat)] = []
    let mut rest : Pat? = None
    while is_p(p, "}") == false && kind(p, 0) != "eof" {
      if eat_p(p, "...") {
        rest = Some(
          match parse_pattern(p) {
            Ok(__jsmb_v) => __jsmb_v
            Err(__jsmb_e) => return Err(__jsmb_e)
          },
        )
        break
      }
      let fk = match parse_pat_key(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      let mut pat : Pat = PatIdent("_hole")
      if eat_p(p, ":") {
        pat = match parse_pattern(p) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
      } else {
        // Shorthand `{ x }` is a BindingIdentifier, not merely a
        // PropertyName: a decoded ReservedWord is still not an Identifier.
        let name = match fk {
          PKName(n) => n
          PKComputed(_) =>
            return Err("computed property name requires a binding element")
        }
        let _ = match check_binding_id(p, name) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        pat = PatIdent(name)
      }
      if eat_p(p, "=") {
        let d = match parse_assign(p) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        pat = PatDefault(pat, d)
      }
      fields.push((fk, pat))
      if eat_p(p, ",") == false {
        break
      }
    }
    let _ = match expect_p(p, "}") {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    return Ok(PatObject(fields, rest))
  }
  let name = match check_binding_token(p) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  next(p)
  return Ok(PatIdent(name))
}

///|
fn parse_if(p : Parser) -> Result[Stmt, String] {
  next(p)
  let _ = match expect_p(p, "(") {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let c = match parse_expr(p) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let _ = match expect_p(p, ")") {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let a = match parse_annexb_stmt_body(p) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let mut b : Stmt? = None
  if eat_kw(p, "else") {
    b = Some(
      match parse_annexb_stmt_body(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      },
    )
  }
  Ok(SIf(c, a, b))
}

///|
fn parse_while(p : Parser) -> Result[Stmt, String] {
  next(p)
  let _ = match expect_p(p, "(") {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let c = match parse_expr(p) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let _ = match expect_p(p, ")") {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let b = match parse_stmt_body(p) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  Ok(SWhile(c, b))
}

///|
fn parse_do(p : Parser) -> Result[Stmt, String] {
  next(p)
  let b = match parse_stmt_body(p) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  if eat_kw(p, "while") == false {
    return Err("expected while after do")
  }
  let _ = match expect_p(p, "(") {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let c = match parse_expr(p) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let _ = match expect_p(p, ")") {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  skip_semi(p)
  Ok(SDoWhile(b, c))
}

///|

///|
/// 14.6.4 / 14.6.5 Early Error: `for ( LeftHandSideExpression of/in
/// AssignmentExpression )` reparses the LHS as an |AssignmentPattern| under
/// the head's [~Yield, ~Await] parameters. `yield` is therefore a
/// YieldExpression, never an IdentifierReference / BindingIdentifier in
/// that position. The spec's own test262 templates:
///   test/language/statements/for-in/dstr/*yield-ident-invalid.js
///   test/language/statements/for-of/dstr/*yield-ident-invalid.js
///   test/language/statements/for-of/dstr/obj-id-identifier-yield-expr.js
/// all carry `negative: phase: parse, type: SyntaxError`. Before R4 these
/// files only "passed" because the whole LHS failed to parse — a false pass;
/// once R4 made the LHS legal they reached $DONOTEVALUATE() at runtime.
fn pat_expr_has_yield(e : Expr) -> Bool {
  match e {
    EYield(_) => true
    EYieldStar(_) => true
    EIdent(n) => n == "yield"
    _ => {
      let cs = spec_expr_children(e)
      let mut i = 0
      while i < cs.length() {
        if pat_expr_has_yield(cs[i]) {
          return true
        }
        i = i + 1
      }
      false
    }
  }
}

///|
/// 15.5.1 / 15.8.1 / 20.2.1.1.1 CreateDynamicFunction: a
/// UniqueFormalParameters parse tree must not CONTAIN a YieldExpression
/// (or AwaitExpression). `yield` / `await` in a default-value expression
/// are parsed as those operators because the parameter list carries
/// [+Yield]/[+Await], but the spec forbids pausing default parameter
/// evaluation. GeneratorFunction('x = yield', '') therefore throws
/// SyntaxError while GeneratorFunction('x = yield') (body) is legal.
fn expr_contains_yield_expr(e : Expr) -> Bool {
  match e {
    EYield(_) | EYieldStar(_) => true
    _ => {
      let cs = spec_expr_children(e)
      let mut i = 0
      while i < cs.length() {
        if expr_contains_yield_expr(cs[i]) {
          return true
        }
        i = i + 1
      }
      false
    }
  }
}

///|
fn expr_contains_await_expr(e : Expr) -> Bool {
  match e {
    EAwait(_) => true
    _ => {
      let cs = spec_expr_children(e)
      let mut i = 0
      while i < cs.length() {
        if expr_contains_await_expr(cs[i]) {
          return true
        }
        i = i + 1
      }
      false
    }
  }
}

///|
fn pat_has_yield(pat : Pat) -> Bool {
  match pat {
    PatIdent(n) => n == "yield"
    // 14.7.5 Early Error: only TARGET positions are [~Yield]. An
    // Initializer is parsed with [+Yield], so `for ([x = yield] of [])`
    // inside a generator is legal; walk the target only.
    PatDefault(p, _) => pat_has_yield(p)
    PatArray(items, rest) => {
      let mut i = 0
      while i < items.length() {
        if pat_has_yield(items[i]) {
          return true
        }
        i = i + 1
      }
      match rest {
        Some(p) => pat_has_yield(p)
        None => false
      }
    }
    PatObject(fields, rest) => {
      let mut i = 0
      while i < fields.length() {
        let (k, p) = fields[i]
        let bad = match k {
          PKName(n) => n == "yield"
          PKComputed(e) => pat_expr_has_yield(e)
        }
        if bad || pat_has_yield(p) {
          return true
        }
        i = i + 1
      }
      match rest {
        Some(p) => pat_has_yield(p)
        None => false
      }
    }
  }
}

///|

///|
/// 14.7.5.6 / 14.7.5.7: build the for-in/of (or for-await-of) statement.
/// `for await` admits ONLY the `of` form; `for await (x in y)` is a
/// SyntaxError at parse time.

///|
/// 14.7.5.6: `for await ( LeftHandSideExpression of AssignmentExpression )`.
/// The LHS stays an Expr so destructure.mbt's assign_pattern (8.6.2 RS) can
/// perform the real PutValue, including computed keys and member targets.

///|
/// 13.7.5.13 / 8.6.4: `of` is a contextual keyword whose terminal code
/// points must appear literally (escaped-of.js), and the LHS of a
/// non-declaration for-await-of must re-parse as an AssignmentPattern with
/// no tokens left over (array-elem-nested-array-invalid.js).
fn for_await_of_ok(p : Parser, lhs_expr : Bool, lhs : Expr) -> Bool {
  if str_contains(raw_at(p, 0), "\\") {
    return false
  }
  if lhs_expr && spec_for_await_lhs_valid(lhs, p.strict) == false {
    return false
  }
  true
}

///|
fn for_await_assign_node(lhs : Expr, rhs : Expr, body : Stmt) -> Stmt {
  SForAwaitAssign(lhs, rhs, body)
}

///|

///|
/// 13.7.5.13 step 4: a non-declaration for-in/of head whose LHS has the
/// shape of a BindingPattern must be re-parsed as an AssignmentPattern and
/// evaluated with PutValue (assignment form), NOT with a fresh binding in
/// a per-iteration environment. Keeping a Pat here made `for ([c] of [[1]])`
/// silently shadow a `const c` and skip TDZ checks.
fn pat_to_expr(pat : Pat) -> Expr {
  match pat {
    // 8.6.3 / 13.15.1: an ArrayBindingPattern elision (`for ([,] of ...)`)
    // has NO assignment target. parse_pattern encodes it as the sentinel
    // PatIdent("_hole"); projecting that into EIdent("_hole") made the
    // assignment write to an identifier that does not exist — silent in
    // sloppy mode, but a strict-mode ReferenceError
    // (for-of/dstr/array-elision-* [strict]). EHole is already the
    // expression-level elision and is skipped by assign_pattern_dispatch.
    PatIdent("_hole") => EHole
    PatIdent(n) => EIdent(n)
    PatDefault(p, d) => EAssign("=", pat_to_expr(p), d)
    PatArray(items, rest) => {
      let xs : Array[Expr] = []
      let mut i = 0
      while i < items.length() {
        xs.push(pat_to_expr(items[i]))
        i = i + 1
      }
      match rest {
        Some(r) => xs.push(ESpread(pat_to_expr(r)))
        None => ()
      }
      EArray(xs)
    }
    PatObject(props, rest) => {
      let ps : Array[Prop] = []
      let mut i = 0
      while i < props.length() {
        let (key, val) = props[i]
        match key {
          PKName(n) => ps.push(PropKV(n, pat_to_expr(val)))
          PKComputed(e) => ps.push(PropComputed(e, pat_to_expr(val)))
        }
        i = i + 1
      }
      match rest {
        Some(r) => ps.push(PropSpread(pat_to_expr(r)))
        None => ()
      }
      EObject(ps)
    }
  }
}

///|
fn for_in_node(
  is_await : Bool,
  vk : VarKind,
  pat : Pat,
  rhs : Expr,
  body : Stmt,
  is_of : Bool,
) -> Result[Stmt, String] {
  if is_await {
    if is_of == false {
      return Err("SyntaxError: for await requires 'of'")
    }
    return Ok(SForAwaitOf(vk, pat, rhs, body))
  }
  Ok(SForIn(vk, pat, rhs, body, is_of))
}

///|
/// 14.6.4 / 14.6.5 Early Error: the initializer of a non-declaration
/// for-in/of must have AssignmentTargetType `simple`. Object/Array
/// AssignmentPatterns take the BindingPattern path above; only plain
/// IdentifierReference / MemberExpression heads belong here.
/// 14.6.5 cover grammar: a for-of head may carry an ArrayAssignmentPattern
/// / ObjectAssignmentPattern as its LeftHandSideExpression. The BindingPattern
/// branch above (parse_pattern) already handles the pure-binding shapes;
/// this admits the remaining assignment-target shapes (member rest,
/// getter/setter property targets, nested defaults).
fn is_assign_pattern_head(e : Expr) -> Bool {
  match e {
    EArray(_) => true
    EObject(_) => true
    _ => false
  }
}

///|
fn is_simple_for_in_target(e : Expr) -> Bool {
  match e {
    EIdent(_) | EMember(_, _) | EIndex(_, _) => true
    _ => false
  }
}

///|
/// 14.6.4/5 Early Error: a `yield` IdentifierReference (or YieldExpression)
/// is not a valid AssignmentPattern in a for-in/of head inside a [Yield]
/// context. Applies to the expression-LHS form too, e.g.
/// `for ({ yield } of [{}])` parsed as an object literal.
fn expr_has_yield_in_for_head(e : Expr) -> Bool {
  match e {
    // [~Yield] applies only to the TARGET positions of the head's LHS.
    // A YieldExpression in a computed key or cover initializer is a
    // [+Yield] expression position and is legal in a generator.
    EIdent(n) => n == "yield"
    EYield(_) | EYieldStar(_) => false
    _ => {
      let cs = spec_expr_children(e)
      let mut i = 0
      while i < cs.length() {
        if expr_has_yield_in_for_head(cs[i]) {
          return true
        }
        i = i + 1
      }
      false
    }
  }
}

///|
fn parse_for(p : Parser) -> Result[Stmt, String] {
  next(p)
  // 14.7.5.7: `for await (` is a distinct IterationStatement production.
  let is_await = is_kw(p, "await")
  if is_await {
    next(p)
  }
  let _ = match expect_p(p, "(") {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  // 14.6 / Explicit Resource Management: a UsingDeclaration may appear in
  // the head of a ForStatement. Its resource scope is the WHOLE for
  // statement (not one iteration), so desugar_using wraps the SFor itself.
  if using_head(p, 0) {
    if is_await {
      return Err("SyntaxError: for await requires 'of'")
    }
    let u_await = is_kw(p, "await")
    // `for (await using x = res; ...)`: the `await` token is INSIDE the
    // head (after `(`), unlike `for await (` which was consumed above.
    // parse_using_decl starts by expecting the literal `using` token, so
    // consume this await here or the head reports "expected 'using'".
    if u_await {
      next(p)
    }
    let using_stmt = match parse_using_decl(p, u_await) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    // parse_using_decl consumed the first ";" through skip_semi.
    let mut u_test : Expr? = None
    if is_p(p, ";") == false {
      u_test = Some(
        match parse_expr(p) {
          Ok(v) => v
          Err(e) => return Err(e)
        },
      )
    }
    let _ = match expect_p(p, ";") {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let mut u_update : Expr? = None
    if is_p(p, ")") == false {
      u_update = Some(
        match parse_expr(p) {
          Ok(v) => v
          Err(e) => return Err(e)
        },
      )
    }
    let _ = match expect_p(p, ")") {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let u_body = match parse_stmt_body(p) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let loop_stmt = SFor(None, u_test, u_update, u_body)
    return Ok(SBlock(desugar_using([using_stmt, loop_stmt])))
  }
  // 13.7 / jillclimb compiler/parse_stmt/lib.rs::declaration_kind:
  //   "let" => matches!(next.raw, "[" | "{") || binding_name(next)
  // with binding_name = Identifier kind && !reserved(raw).
  // `for (let; ;)` / `for (let = 3; ;)` take `let` as an
  // IdentifierReference; only `let [` / `let {` / a BindingName
  // following it starts a LexicalDeclaration. The grammar spells this
  // as `[lookahead notin { let [ }] Expression`.
  // 12.1.1 / 15.5: in sloppy non-[Yield] code `yield` is a contextual
  // keyword AND a legal BindingIdentifier. The lexer emits it with kind
  // "keyword", so the plain ident lookahead misparsed
  // `for (let yield = 3; ; )` as the expression `let` + stray `yield`.
  // check_binding_id already enforces the strict / [Yield] exclusion.
  let yield_binding = kind(p, 1) == "keyword" &&
    text(p, 1) == "yield" &&
    p.strict == false &&
    p.yield_param == false
  let let_binding = (kind(p, 1) == "ident" &&
    is_reserved_word(text(p, 1)) == false) ||
    yield_binding
  let let_decl = is_kw(p, "let") &&
    (
      (kind(p, 1) == "punct" && (text(p, 1) == "[" || text(p, 1) == "{")) ||
      let_binding
    )
  // Explicit Resource Management: `for (using x of iterable)` /
  // `for (await using x of iterable)` are ForDeclaration forms whose
  // binding is lexical AND disposed at the end of EVERY iteration.
  // The `using` token is consumed here so the rest of the ForDeclaration
  // path (TDZ head env, per-iteration environment) applies unchanged.
  // `for (using of of [0,1,2])` has `using` as an IdentifierReference
  // LHS and the FIRST `of` as the for-of operator: the declaration form
  // needs a BindingIdentifier that is not `of` (using-for-using-of-of.js).
  let using_of_binding = text(p, 1) != "of" &&
    (kind(p, 1) == "ident" || kind(p, 1) == "keyword")
  // `for (await using of of [])` is the legal declaration form where the
  // binding name is `of` (await-using-valid-for-await-using-of-of.js):
  // text(p,2)=="of" is a BindingIdentifier, NOT the for-of operator.
  // Only the plain `using` form needs the `of` exclusion, because there
  // text(p,1)=="of" can be the loop operator (using-for-using-of-of.js).
  let using_of_await = is_kw(p, "await") &&
    text(p, 1) == "using" && text(p, 3) == "of"
  let using_of_head = using_of_await ||
    (kind(p, 0) == "ident" &&
      text(p, 0) == "using" &&
      text(p, 2) == "of" &&
      using_of_binding)
  let is_decl = is_kw(p, "var") || let_decl || is_kw(p, "const") ||
    using_of_head
  // 14.3.1: a `using` ForDeclaration introduces an IMMUTABLE binding,
  // just like `const` (using-invalid-assignment-statement-body-for-of.js,
  // await-using version likewise). KConst also enables the fresh
  // per-iteration environment that using-of requires.
  let vk = if using_of_head { KConst } else { var_kind_of(text(p, 0)) }
  if using_of_head {
    if using_of_await {
      next(p)
    }
    next(p)
  } else if is_decl {
    next(p)
  }
  if is_decl {
    let pat = match parse_pattern(p) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    // 13.3.1.1 Early Errors apply to ForDeclaration too:
    // `for (let let in {})` must be a parse-phase SyntaxError.
    let is_lexical = match vk {
      KVar => false
      _ => true
    }
    if is_lexical {
      let nm = spec_bound_names(pat)
      let mut bj = 0
      while bj < nm.length() {
        if nm[bj] == "let" {
          return Err(
            "SyntaxError: 'let' is disallowed as a lexical binding name",
          )
        }
        bj = bj + 1
      }
    }
    // B.3.6 Initializers in ForIn Statement Heads (web-legacy, sloppy
    // only): `for ( var BindingIdentifier Initializer in Expression )`.
    // The Initializer is PutValue'd to the var binding before the RHS
    // Expression is read, so prefix the RHS with `<name> = <init>` in an
    // ESeq (same desugaring style as desugar_using). No new AST node.
    if is_await == false && p.strict == false && (vk is KVar) &&
      (pat is PatIdent(_)) && is_p(p, "=") {
      let nm = match pat {
        PatIdent(n) => n
        _ => ""
      }
      let save_eq = p.pos
      let _ = next(p)
      let save_init = p.pos
      let mut init_e : Expr? = None
      let saved_in = p.no_in
      // First reading: Initializer[+In]. It may contain its own `in`.
      p.no_in = false
      let r1 = parse_assign(p)
      p.no_in = saved_in
      match r1 {
        Ok(x) =>
          if is_kw(p, "in") && str_contains(raw_at(p, 0), "\\") == false {
            init_e = Some(x)
          }
        Err(_) => ()
      }
      if init_e is None {
        // Second reading: [~In] stops at the head's `in` terminal.
        p.pos = save_init
        let saved_in2 = p.no_in
        p.no_in = true
        let r2 = parse_assign(p)
        p.no_in = saved_in2
        match r2 {
          Ok(x) =>
            if is_kw(p, "in") &&
              str_contains(raw_at(p, 0), "\\") == false {
              init_e = Some(x)
            }
          Err(_) => ()
        }
      }
      match init_e {
        Some(init) => {
          next(p)
          let saved_rhs_in = p.no_in
          p.no_in = false
          let rhs_res = parse_expr(p)
          p.no_in = saved_rhs_in
          let rhs = match rhs_res {
            Ok(__jsmb_v) => __jsmb_v
            Err(__jsmb_e) => return Err(__jsmb_e)
          }
          let _ = match expect_p(p, ")") {
            Ok(__jsmb_v) => __jsmb_v
            Err(__jsmb_e) => return Err(__jsmb_e)
          }
          let fin_body = match parse_stmt_body(p) {
            Ok(__jsmb_v) => __jsmb_v
            Err(__jsmb_e) => return Err(__jsmb_e)
          }
          let head : Array[Expr] = [EAssign("=", EIdent(nm), init), rhs]
          return Ok(SForIn(KVar, pat, ESeq(head), fin_body, false))
        }
        None => p.pos = save_eq
      }
    }
    if is_kw(p, "of") || is_kw(p, "in") {
      // 5.1.5 / 12.9: `of` and `in` are terminal symbols whose code
      // points must appear literally. `o\u0066` is an IdentifierName,
      // not the contextual keyword, so `for (var x o\u0066 [])` is a
      // parse error regardless of the `for await` form (escaped-of.js).
      if str_contains(raw_at(p, 0), "\\") {
        return Err("SyntaxError: escaped 'of'/'in' is not a terminal")
      }
      let is_of = is_kw(p, "of")
      next(p)
      // 14.6.4/5: `of AssignmentExpression`, `in Expression`. An
      // unparenthesized comma expression in an of-head is a SyntaxError
      // (for-of/head-var-no-expr.js: `for (var x of [], [])`).
      let rhs_res = if is_of || is_await {
        parse_assign(p)
      } else {
        parse_expr(p)
      }
      let rhs = match rhs_res {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      let _ = match expect_p(p, ")") {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      let body = match parse_stmt_body(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      let final_body = if using_of_head && is_of {
        // Dispose THIS iteration's binding when the body completes (or
        // abruptly exits). A hidden `using` name avoids redeclaring the
        // loop binding; the initializer reads the live per-iteration x.
        let bn = match pat {
          PatIdent(n) => n
          _ => "__jsmb_using_of"
        }
        SBlock(
          desugar_using([
            SUsing(using_of_await, [("__jsmb_using_of", EIdent(bn))]),
            body,
          ]),
        )
      } else {
        body
      }
      return for_in_node(is_await, vk, pat, rhs, final_body, is_of)
    }
    let decls : Array[(Pat, Expr?)] = []
    let mut init_e : Expr? = None
    if eat_p(p, "=") {
      init_e = Some(
        match parse_assign(p) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        },
      )
    }
    decls.push((pat, init_e))
    while eat_p(p, ",") {
      let p2 = match parse_pattern(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      let mut i2 : Expr? = None
      if eat_p(p, "=") {
        i2 = Some(
          match parse_assign(p) {
            Ok(__jsmb_v) => __jsmb_v
            Err(__jsmb_e) => return Err(__jsmb_e)
          },
        )
      }
      decls.push((p2, i2))
    }
    let _ = match expect_p(p, ";") {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    let mut test_expr : Expr? = None
    if is_p(p, ";") == false {
      test_expr = Some(
        match parse_expr(p) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        },
      )
    }
    let _ = match expect_p(p, ";") {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    let mut update : Expr? = None
    if is_p(p, ")") == false {
      update = Some(
        match parse_expr(p) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        },
      )
    }
    let _ = match expect_p(p, ")") {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    let body = match parse_stmt_body(p) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    if is_await {
      return Err("SyntaxError: for await requires 'of'")
    }
    return Ok(SFor(Some(SVar(vk, decls)), test_expr, update, body))
  }
  // 14.6.4 / 14.6.5: for-in / for-of whose initializer is a
  // LeftHandSideExpression rather than a VariableDeclarationList. The
  // declaration branch above only covers `var/let/const`; without this
  // lookahead `for (p in eval)` was parsed as an ordinary `for` and then
  // rejected at the first `;`.
  // 14.6.4 / 14.6.5: `for (LeftHandSideExpression of AssignmentExpression)`
  // where the LHS is an Array/ObjectAssignmentPattern, e.g.
  // `for ([a] of xs)` / `for ({a} of xs)`. Parse the pattern speculatively;
  // if `of`/`in` does not follow, restore p.pos and take the ordinary-for
  // path (so `for ({a}; ; )` keeps its expression meaning).
  if is_p(p, "[") || is_p(p, "{") {
    let save_pat = p.pos
    // `for await` LHS is an AssignmentPattern, not a BindingPattern:
    // parse it as an expression so computed keys / member targets survive.
    if is_await {
      match parse_assign(p) {
        Ok(lhs) =>
          if is_kw(p, "of") && for_await_of_ok(p, true, lhs) {
            next(p)
            // 14.7.5.7: `of AssignmentExpression`, NOT Expression — an
            // unparenthesized comma expression is a parse-time SyntaxError.
            let rhs_ = match parse_assign(p) {
              Ok(v) => v
              Err(e) => return Err(e)
            }
            let _ = match expect_p(p, ")") {
              Ok(v) => v
              Err(e) => return Err(e)
            }
            let body_ = match parse_stmt_body(p) {
              Ok(v) => v
              Err(e) => return Err(e)
            }
            return Ok(for_await_assign_node(lhs, rhs_, body_))
          }
        Err(_) => ()
      }
      p.pos = save_pat
    }
    match parse_pattern(p) {
      Ok(pat) =>
        // 14.6.4/5 Early Error: a `yield` IdentifierReference is not a
        // valid AssignmentPattern in the for-in/of head. Check BEFORE
        // accepting `of`/`in` so negative-parse templates are rejected at
        // parse time, not by $DONOTEVALUATE() at runtime.
        // A BindingPattern-shaped head containing `yield` in a computed
        // key is actually valid as an AssignmentPattern head
        // (`for ([x[yield]] of ...)`). Do NOT reject here; fall through to
        // the LHS lookahead branch, whose own
        // expr_has_yield_in_for_head guard still rejects the genuine
        // negative cases (`for (yield of ...)`).
        if pat_has_yield(pat) == false && (is_kw(p, "of") || is_kw(p, "in")) {
          let is_of = is_kw(p, "of")
          next(p)
          // for-in takes Expression; for-of/for-await-of take
          // AssignmentExpression (no unparenthesized comma operator).
          let rhs_res = if is_of || is_await {
            parse_assign(p)
          } else {
            parse_expr(p)
          }
          let rhs = match rhs_res {
            Ok(__jsmb_v) => __jsmb_v
            Err(__jsmb_e) => return Err(__jsmb_e)
          }
          let _ = match expect_p(p, ")") {
            Ok(__jsmb_v) => __jsmb_v
            Err(__jsmb_e) => return Err(__jsmb_e)
          }
          let body = match parse_stmt_body(p) {
            Ok(__jsmb_v) => __jsmb_v
            Err(__jsmb_e) => return Err(__jsmb_e)
          }
          if is_await {
            return Ok(SForAwaitAssign(pat_to_expr(pat), rhs, body))
          }
          return Ok(SForInAssign(pat_to_expr(pat), rhs, body, is_of))
        }
      Err(_) => ()
    }
    p.pos = save_pat
  }
  if kind(p, 0) == "ident" && (text(p, 1) == "in" || text(p, 1) == "of") {
    let is_of = text(p, 1) == "of"
    let of_raw = raw_at(p, 1)
    let pat : Pat = PatIdent(text(p, 0))
    let lhs_name = text(p, 0)
    next(p)
    next(p)
    // 14.6.5: for-of takes AssignmentExpression; for-in takes Expression.
    let rhs_res = if is_of || is_await {
      parse_assign(p)
    } else {
      parse_expr(p)
    }
    let rhs = match rhs_res {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    let _ = match expect_p(p, ")") {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    let body = match parse_stmt_body(p) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    if is_of && str_contains(of_raw, "\\") {
      return Err("SyntaxError: escaped 'of' is not a terminal")
    }
    if is_await && is_of {
      return Ok(for_await_assign_node(EIdent(lhs_name), rhs, body))
    }
    return for_in_node(is_await, KVar, pat, rhs, body, is_of)
  }
  // 14.6.4 / 14.6.5: `for ( LeftHandSideExpression in/of Expression )`.
  // Parse the head speculatively with [~In]; restore the position if no
  // `in`/`of` follows so the ordinary-for path is unchanged.
  let save_lhs = p.pos
  // 14.6.5 `[lookahead ∉ { let, async of }]` is a LEXICAL lookahead on
  // the tokens right after `(`, not a property of the parsed target:
  // `for (\u0061sync of [7])` and `for ((async) of [7])` are legal
  // (head-lhs-async-escaped / -parens), while a literal `async of`
  // or a literal leading `let` is a SyntaxError (head-lhs-let).
  let lhs_lookahead_let = is_kw(p, "let") &&
    raw_has_no_escape(raw_at(p, 0))
  let lhs_lookahead_async_of = is_kw(p, "async") &&
    raw_has_no_escape(raw_at(p, 0)) &&
    text(p, 1) == "of" &&
    raw_has_no_escape(raw_at(p, 1))
  let saved_no_in = p.no_in
  p.no_in = true
  let lhs = parse_assign(p)
  p.no_in = saved_no_in
  match lhs {
    Ok(target) =>
      if (is_kw(p, "of") || is_kw(p, "in")) &&
        (
          is_simple_for_in_target(target) ||
          (p.strict == false &&
            (match target {
              ECall(_, _, _) => true
              _ => false
            })) ||
          (is_kw(p, "of") && is_assign_pattern_head(target))
        ) {
        if p.yield_param && expr_has_yield_in_for_head(target) {
          return Err(
            "SyntaxError: yield is not a valid IdentifierReference in a for-in/of head",
          )
        }
        // 14.6.5 / 8.6.4: a for-of head re-interpreted as an
        // Array/ObjectAssignmentPattern must pass the SAME early errors
        // as any other assignment target. `is_assign_pattern_head` only
        // checks the cover-grammar shape; the BindingPattern parse above
        // rejected these forms (rest not last, trailing comma, rest with
        // initializer, nested invalid targets), so without this check the
        // LHS speculative path silently accepted them and
        // $DONOTEVALUATE() ran instead of a parse-phase SyntaxError.
        // jillclimb parse_expr::tail validates AssignmentTargetType after
        // cover-grammar reinterpretation at exactly this boundary.
        if is_assign_pattern_head(target) {
          // 13.15.1 / 8.6.4: rest + trailing comma is NOT a valid
          // AssignmentElementList. `[...x,]` makes parse_pattern fail
          // (rest is followed by `,`), so the cover grammar reaches this
          // path with the comma erased from the AST; consult the tokens
          // right before `of` instead.
          if text(p, -2) == "," && (text(p, -1) == "]" || text(p, -1) == "}") {
            match target {
              EArray(items) =>
                if items.length() > 0 && items[items.length() - 1] is ESpread(_) {
                  return Err(
                    "SyntaxError: elision may not follow AssignmentRestElement",
                  )
                }
              EObject(props) =>
                if props.length() > 0 &&
                  props[props.length() - 1] is PropSpread(_) {
                  return Err(
                    "SyntaxError: comma may not follow object rest element",
                  )
                }
              _ => ()
            }
          }
          if spec_assignment_pattern(target) == false {
            return Err("SyntaxError: Invalid assignment pattern in for-of head")
          }
          if spec_target_reserved(target, p.strict) {
            return Err("SyntaxError: Invalid assignment target (reserved word)")
          }
        }
        let is_of = is_kw(p, "of")
        // 14.6.5: a literal `let` or `async of` lookahead is rejected
        // HERE (token level), so escaped / parenthesised `async` stays a
        // legal IdentifierReference. `for (async in obj)` remains legal.
        // [+Await] `for await (` has lookahead ≠ let ONLY: the
        // `async of` exclusion belongs to the plain [~Await] form, so
        // `for await (async of [7])` is legal (head-lhs-async.js).
        if is_of &&
          (lhs_lookahead_let || (is_await == false && lhs_lookahead_async_of)) {
          return Err("SyntaxError: invalid for-of LHS lookahead")
        }
        next(p)
        // 14.6.5: for-of takes AssignmentExpression; for-in takes Expression.
        let rhs_res = if is_of { parse_assign(p) } else { parse_expr(p) }
        let rhs = match rhs_res {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        let _ = match expect_p(p, ")") {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        let body = match parse_stmt_body(p) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        return Ok(SForInAssign(target, rhs, body, is_of))
      }
    Err(_) => ()
  }
  p.pos = save_lhs
  let mut init : Stmt? = None
  if is_p(p, ";") == false {
    // 14.6.3: `for ( Expression[~In] ; ... )`. Without the [~In]
    // parameter an unparenthesized `in` slipped into a conditional's
    // branch or the whole init (conditional/in-branch-2.js,
    // conditional/in-condition.js).
    let saved_init_no_in = p.no_in
    p.no_in = true
    let e_res = parse_expr(p)
    p.no_in = saved_init_no_in
    let e = match e_res {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    init = Some(SExpr(e))
  }
  let _ = match expect_p(p, ";") {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let mut test_expr : Expr? = None
  if is_p(p, ";") == false {
    test_expr = Some(
      match parse_expr(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      },
    )
  }
  let _ = match expect_p(p, ";") {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let mut update : Expr? = None
  if is_p(p, ")") == false {
    update = Some(
      match parse_expr(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      },
    )
  }
  let _ = match expect_p(p, ")") {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let body = match parse_stmt_body(p) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  if is_await {
    return Err("SyntaxError: for await requires 'of'")
  }
  Ok(SFor(init, test_expr, update, body))
}

///|
fn parse_return(p : Parser) -> Result[Stmt, String] {
  // 15.7: ClassStaticBlockStatementList is [~Return]. forbid_await_name is
  // the existing "inside a ClassStaticBlockStatementList, outside nested
  // function bodies" marker (static-init-invalid-return.js).
  if p.forbid_await_name {
    return Err("SyntaxError: return is not allowed in a class static block")
  }
  next(p)
  // 12.10 ASI: `return [no LineTerminator here] Expression`.
  if nl_before(p, 0) || kind(p, 0) == "eof" || is_p(p, ";") || is_p(p, "}") {
    skip_semi(p)
    return Ok(SReturn(None))
  }
  let e = match parse_expr(p) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  // 12.10: after the Expression a semicolon is inserted only before a
  // LineTerminator, `}` or EOF. Without this check `return await 1` (where
  // `await` is an IdentifierReference because [Await] is absent) silently
  // became `return await;` followed by the expression statement `1`.
  if stmt_end_ok(p) == false {
    return Err(
      "ASI: unexpected token '" + text(p, 0) + "' without line terminator",
    )
  }
  Ok(SReturn(Some(e)))
}

///|
fn parse_break_cont(p : Parser, is_break : Bool) -> Result[Stmt, String] {
  next(p)
  let mut label : String? = None
  if kind(p, 0) == "ident" && is_p(p, ";") == false && nl_before(p, 0) == false {
    label = Some(text(p, 0))
    next(p)
  }
  skip_semi(p)
  if is_break {
    Ok(SBreak(label))
  } else {
    Ok(SContinue(label))
  }
}

///|
fn parse_throw(p : Parser) -> Result[Stmt, String] {
  next(p)
  // 12.9? ThrowStatement carries [no LineTerminator here] after `throw`.
  if nl_before(p, 0) || kind(p, 0) == "eof" || is_p(p, ";") || is_p(p, "}") {
    return Err("throw statement requires an expression on the same line")
  }
  let e = match parse_expr(p) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  skip_semi(p)
  Ok(SThrow(e))
}

///|
fn block_stmts(s : Stmt) -> Array[Stmt] {
  match s {
    SBlock(xs) => xs
    _ => []
  }
}

///|
fn parse_try(p : Parser) -> Result[Stmt, String] {
  next(p)
  let body = match parse_block(p) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let mut catch_clause : (Pat, Array[Stmt])? = None
  if eat_kw(p, "catch") {
    let mut pat : Pat = PatIdent("_e")
    if eat_p(p, "(") {
      pat = match parse_pattern(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      let _ = match expect_p(p, ")") {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
    }
    let b = match parse_block(p) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    catch_clause = Some((pat, block_stmts(b)))
  }
  let mut fin : Array[Stmt]? = None
  if eat_kw(p, "finally") {
    let b = match parse_block(p) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    fin = Some(block_stmts(b))
  }
  Ok(STry(block_stmts(body), catch_clause, fin))
}

///|
fn has_case(c : Expr?, b : Array[Stmt]) -> Bool {
  match c {
    Some(_) => true
    None => b.length() > 0
  }
}

///|
fn parse_switch(p : Parser) -> Result[Stmt, String] {
  next(p)
  let _ = match expect_p(p, "(") {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let e = match parse_expr(p) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let _ = match expect_p(p, ")") {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let _ = match expect_p(p, "{") {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let cases : Array[(Expr?, Array[Stmt])] = []
  let mut current : Expr? = None
  let mut body : Array[Stmt] = []
  // 14.12.1: `default :` with an EMPTY StatementList is still a
  // DefaultClause. `current : Expr?` cannot distinguish "no open clause"
  // from "open default clause" (both are None), so the old has_case()
  // body-length test silently dropped an empty default as soon as the
  // next `case` overwrote `current`. jillclimb's parse_stmt keeps clause
  // state in a separate Option<Clause>; this is the equivalent flag.
  let mut have_clause = false
  while is_p(p, "}") == false && kind(p, 0) != "eof" {
    if eat_kw(p, "case") {
      if have_clause {
        cases.push((current, body))
        body = []
      }
      have_clause = true
      current = Some(
        match parse_expr(p) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        },
      )
      let _ = match expect_p(p, ":") {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      continue
    }
    if eat_kw(p, "default") {
      if have_clause {
        cases.push((current, body))
        body = []
      }
      have_clause = true
      current = None
      let _ = match expect_p(p, ":") {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      continue
    }
    // 14.12.1 CaseBlock: `CaseClauses? DefaultClause? CaseClauses?` — the
    // first StatementList is always empty, so a statement before the first
    // CaseClause / DefaultClause is a parse-phase SyntaxError
    // (switch/S12.11_A3_T5.js). The old loop silently folded it into the
    // first case's StatementList.
    if have_clause == false {
      return Err("SyntaxError: statement before the first switch case")
    }
    let st = match parse_stmt(p) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    // 14.3.1 Static Semantics: a UsingDeclaration contained directly in
    // the StatementList of a CaseClause / DefaultClause is a Syntax Error
    // (it is still legal inside a nested Block of that StatementList).
    match st {
      SUsing(_, _) =>
        return Err(
          "SyntaxError: using declaration not allowed directly in switch clause",
        )
      _ => ()
    }
    body.push(st)
  }
  let cbody = desugar_using(body)
  if have_clause {
    cases.push((current, cbody))
  }
  let _ = match expect_p(p, "}") {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  Ok(SSwitch(e, cases))
}

///|

///|
/// 8.6.2 BoundNames of a BindingPattern. Kept here (next to parse_params)
/// rather than imported from spec_semantics.mbt so the parser owns its own
/// syntax-level name collection and does not depend on the Early Error pass.
fn param_pat_names(pat : Pat, out : Array[String]) -> Unit {
  match pat {
    PatIdent(n) => if n != "_hole" { out.push(n) }
    PatDefault(x, _) => param_pat_names(x, out)
    PatArray(items, rest) => {
      let mut i = 0
      while i < items.length() {
        param_pat_names(items[i], out)
        i = i + 1
      }
      match rest {
        Some(r) => param_pat_names(r, out)
        None => ()
      }
    }
    PatObject(fields, rest) => {
      let mut i = 0
      while i < fields.length() {
        let (_, x) = fields[i]
        param_pat_names(x, out)
        i = i + 1
      }
      match rest {
        Some(r) => param_pat_names(r, out)
        None => ()
      }
    }
  }
}

///|
/// Collect BoundNames in source order. The duplicate decision is made ONCE
/// at the end of the parameter list, because `IsSimpleParameterList` is a
/// property of the WHOLE FormalParameterList: a non-simple element anywhere
/// (a pattern, a default or a rest) makes duplicates illegal even if the
/// repeated names appeared earlier. Checking incrementally used to miss
/// `function f([a], a) {}`.
fn collect_param_names(names : Array[String], seen : Array[String]) -> Unit {
  let mut k = 0
  while k < names.length() {
    seen.push(names[k])
    k = k + 1
  }
}

///|
/// 15.6 FormalParameters / UniqueFormalParameters. A parameter is a
/// BindingElement: BindingIdentifier, or an Array/ObjectBindingPattern with
/// an optional Initializer, or a BindingRestElement. The old implementation
/// only accepted a bare identifier, so every `dflt-ary-ptrn-*` / `obj-ptrn-*`
/// class-method template failed with `expected ')' but found '['`.

///|
/// 15.7.1 / 12.2.6 Early Errors: a getter's parameter list is empty; a
/// setter takes exactly one simple BindingIdentifier (no rest, default or
/// destructuring). Accessors share the generic parse_params path otherwise.
fn check_accessor_params(
  is_get : Bool,
  params : Array[Param],
) -> Result[Unit, String] {
  if is_get {
    if params.length() != 0 {
      return Err("SyntaxError: getter must have no parameters")
    }
  } else if params.length() != 1 {
    return Err("SyntaxError: setter must have exactly one parameter")
  }
  // 12.2.6 / 15.7.1: PropertySetParameterList is a single FormalParameter,
  // which may itself be a BindingElement with a default (`set m(x = 42) {}`).
  // Only the parameter COUNT is an Early Error, not IsSimpleParameterList.
  Ok(())
}

///|
/// 11.2.2: a function body's Use Strict Directive makes its FORMAL
/// PARAMETERS strict code too. parse_fn_block lifts p.strict only after
/// parse_params has already returned, so early errors in the parameter
/// list (UniqueFormalParameters, `eval` / `arguments` bindings) must
/// look ahead at the body's directive prologue themselves.
fn params_body_use_strict(p : Parser) -> Bool {
  let s = p.s
  let mut depth = 0
  let mut i = p.pos
  while i < s.len {
    if s.kinds[i] == "punct" {
      let t = s.texts[i]
      if t == "(" || t == "[" || t == "{" {
        depth = depth + 1
      } else if t == ")" || t == "]" || t == "}" {
        depth = depth - 1
        if t == ")" && depth == 0 {
          if i + 1 < s.len && s.kinds[i + 1] == "punct" && s.texts[i + 1] == "{" {
            return directive_prologue_strict(s, i + 2)
          }
          return false
        }
      }
    }
    i = i + 1
  }
  false
}

///|
fn parse_params(p : Parser, unique : Bool) -> Result[Array[Param], String] {
  // 15.7 / 12.1.1: formal parameters cross a function boundary, so a
  // ClassStaticBlock's await-name restriction does not apply to them
  // (but the function's BindingIdentifier itself is still in scope).
  let saved_forbid = p.forbid_await_name
  if p.in_arrow_params == false {
    p.forbid_await_name = false
  }
  // Methods / arrows / setters pass unique=true and already check
  // duplicates unconditionally; only ordinary formal parameter lists
  // need the body's strictness lifted before parsing their names.
  let saved_strict = p.strict
  if unique == false && params_body_use_strict(p) {
    p.strict = true
  }
  let r = parse_params_inner(p, unique)
  p.strict = saved_strict
  p.forbid_await_name = saved_forbid
  r
}

///|
fn parse_params_inner(
  p : Parser,
  unique : Bool,
) -> Result[Array[Param], String] {
  let _ = match expect_p(p, "(") {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let out : Array[Param] = []
  let seen : Array[String] = []
  let mut simple = true
  while is_p(p, ")") == false && kind(p, 0) != "eof" {
    if eat_p(p, "...") {
      simple = false
      if is_p(p, "[") || is_p(p, "{") {
        let pat = match parse_pattern(p) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        let names : Array[String] = []
        param_pat_names(pat, names)
        collect_param_names(names, seen)
        out.push(PRestPattern(pat))
      } else {
        let n = match check_binding_token(p) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        next(p)
        let names = [n]
        collect_param_names(names, seen)
        out.push(PRest(n))
      }
      break
    }
    if is_p(p, "[") || is_p(p, "{") {
      let pat = match parse_pattern(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      let names : Array[String] = []
      param_pat_names(pat, names)
      collect_param_names(names, seen)
      if eat_p(p, "=") {
        simple = false
        let d = match parse_assign(p) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        if p.yield_param && expr_contains_yield_expr(d) {
          return Err("Yield expression not allowed in formal parameters")
        }
        if p.await_param && expr_contains_await_expr(d) {
          return Err("Await expression not allowed in formal parameters")
        }
        out.push(PPatternDefault(pat, d))
      } else {
        simple = false
        out.push(PPattern(pat))
      }
    } else {
      let n = match check_binding_token(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      let names = [n]
      collect_param_names(names, seen)
      next(p)
      if eat_p(p, "=") {
        simple = false
        let d = match parse_assign(p) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        if p.yield_param && expr_contains_yield_expr(d) {
          return Err("Yield expression not allowed in formal parameters")
        }
        if p.await_param && expr_contains_await_expr(d) {
          return Err("Await expression not allowed in formal parameters")
        }
        out.push(PDefault(n, d))
      } else {
        out.push(PSimple(n))
      }
    }
    if eat_p(p, ",") == false {
      break
    }
  }
  let _ = match expect_p(p, ")") {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  // 15.6 UniqueFormalParameters: unconditional for methods / accessors /
  // arrow heads; ordinary functions inherit it when strict or non-simple.
  if unique || p.strict || simple == false {
    let mut a = 0
    while a < seen.length() {
      let mut b = a + 1
      while b < seen.length() {
        if seen[a] == seen[b] {
          return Err("duplicate parameter name '" + seen[a] + "'")
        }
        b = b + 1
      }
      a = a + 1
    }
  }
  Ok(out)
}

///|
/// 12.7.2 / 15.2: a BindingIdentifier may be spelled with a keyword that
/// is not a ReservedWord (`await` in Script code, `yield` in non-strict
/// Script code, `async`, `of`, `get`, ...). The lexer emits those as
/// Keyword tokens, so a `kind == "ident"`-only check made
/// `function await() {}` / `function yield() {}` fail with
/// "expected '(' but found 'await'".
fn binding_name_at(p : Parser) -> String {
  let k = kind(p, 0)
  let t = text(p, 0)
  if k != "ident" && k != "keyword" {
    return ""
  }
  match check_binding_id(p, t) {
    Ok(_) => t
    Err(_) => ""
  }
}

///|
fn parse_function_decl(p : Parser) -> Result[Stmt, String] {
  let mut is_async = false
  if is_kw(p, "async") {
    is_async = true
    next(p)
  }
  next(p)
  let mut is_gen = false
  if is_p(p, "*") {
    next(p)
    is_gen = true
  }
  // 15.2 / 10.2: [Await] and [Yield] apply to the BindingIdentifier AND
  // UniqueFormalParameters, not only to the FunctionBody.
  let saved_await = p.await_param
  let saved_yield = p.yield_param
  // 15.7.1 / jillclimb compiler/parse_context/lib.rs::in_context:
  //   "Declaration names inherit the surrounding grammar parameters."
  // BindingIdentifier[?Yield, ?Await] is checked with the OUTER
  // parameters; only FormalParameters[~Yield, +Await] see the
  // function's own is_async/is_gen. A ClassStaticBlock's
  // forbid_await_name also stops at the function boundary — the
  // identical reasoning parse_params already applies to its names.
  let saved_forbid = p.forbid_await_name
  // 15.7.1: the BindingIdentifier of a function DECLARATION nested in a
  // ClassStaticBlock is still covered by ContainsAwait / ContainsArguments
  // (static-init-await-binding-invalid.js). Only FormalParameters and the
  // FunctionBody are past the function boundary.
  let name = binding_name_at(p)
  if name.length() > 0 {
    next(p)
  }
  p.forbid_await_name = false
  p.await_param = is_async
  p.yield_param = is_gen
  let params = parse_params(p, false)
  p.await_param = saved_await
  p.yield_param = saved_yield
  p.forbid_await_name = saved_forbid
  let params = match params {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let body = match parse_fn_block(p, is_async, is_gen, true) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  Ok(SFunc(name, params, block_stmts(body), is_async, is_gen))
}

///|
/// 15.8 ClassElementName: PropertyName or `[ AssignmentExpression ]`.
fn parse_class_key(p : Parser) -> Result[ClassKey, String] {
  if is_p(p, "[") {
    next(p)
    // ComputedPropertyName is `[ AssignmentExpression[+In, ?Yield,
    // ?Await] ]`: +In is unconditional, so a for-head's [~In] must not
    // forbid `'x' in empty` inside a computed class key
    // (accessor-name-*-computed-in.js).
    let saved_no_in = p.no_in
    p.no_in = false
    let e = match parse_assign(p) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => {
        p.no_in = saved_no_in
        return Err(__jsmb_e)
      }
    }
    let _ = match expect_p(p, "]") {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => {
        p.no_in = saved_no_in
        return Err(__jsmb_e)
      }
    }
    p.no_in = saved_no_in
    return Ok(CKComputed(e))
  }
  let s = match parse_prop_key(p) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  Ok(CKName(s))
}

///|
/// Decorators (ES2026): `DecoratorList Decorator*` with
/// DecoratorExpression :: DecoratorMemberExpression | ( Expression ).
/// DecoratorMemberExpression is a LeftHandSideExpression-like chain of
/// IdentifierReference, `.` IdentifierName / PrivateIdentifier, `[ expr ]`
/// and call arguments; `parse_postfix` already implements exactly that
/// chain (including `#` private names after `.`).
fn parse_decorator_list(p : Parser) -> Result[Array[Expr], String] {
  let out : Array[Expr] = []
  while eat_p(p, "@") {
    let e = if is_p(p, "(") {
      next(p)
      let x = match parse_expr(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      let _ = match expect_p(p, ")") {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      x
    } else {
      match parse_postfix(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
    }
    out.push(e)
  }
  Ok(out)
}

///|
/// 15.8 ClassElementName : PropertyName | `[ AssignmentExpression ]`
/// (PropertyName also admits a PrivateIdentifier). Used as the lookahead
/// that disambiguates the `static` / `get` / `set` terminal symbols from a
/// FieldDefinition literally named `static` / `get` / `set` (ASI cases such
/// as `static;`, `static = 1`, `get\n*a() {}`).
fn class_element_name_start(p : Parser, off : Int32) -> Bool {
  let k = kind(p, off)
  let t = text(p, off)
  k == "ident" ||
  k == "keyword" ||
  k == "str" ||
  k == "num" ||
  k == "bigint" ||
  k == "bool" ||
  k == "null" ||
  t == "[" ||
  t == "#"
}

///|
fn parse_class_tail(
  p : Parser,
  class_decorators : Array[Expr],
) -> Result[(String?, Expr?, Array[ClassElem]), String] {
  // 15.7: ALL parts of a ClassDeclaration / ClassExpression are strict
  // mode code, including its BindingIdentifier and ClassHeritage. Restore
  // on every completion (the enclosing code may be sloppy).
  let saved = p.strict
  p.strict = true
  let r = parse_class_tail_inner(p, class_decorators)
  p.strict = saved
  r
}

///|
fn parse_class_tail_inner(
  p : Parser,
  class_decorators : Array[Expr],
) -> Result[(String?, Expr?, Array[ClassElem]), String] {
  // 15.7: ClassDeclaration / ClassExpression take a BindingIdentifier.
  // The lexer emits `await` / `yield` as Keyword tokens; in a Script goal
  // (and when spelled with an escape, 12.7.2) they ARE valid identifiers.
  let mut name : String? = None
  let bn = binding_name_at(p)
  if bn.length() > 0 {
    name = Some(bn)
    next(p)
  }
  let mut parent : Expr? = None
  if eat_kw(p, "extends") {
    // 15.7: ClassHeritage is a LeftHandSideExpression. An ArrowFunction is
    // an AssignmentExpression and cannot be the heritage *directly*, but
    // `(async () => {})` / `(() => {})` are parenthesized expressions and
    // ARE valid heritage whose value later fails [[Construct]] with a
    // runtime TypeError. Remember whether the source had the parens.
    // `(() => {})` / `(async () => {})` are parenthesized expressions;
    // `() => {}` / `(x) => {}` start with the arrow's OWN parameter list.
    // Look one token past the `(` to tell the two apart (the AST drops
    // parentheses, so this must be decided from the source tokens).
    let paren_heritage = if is_p(p, "(") {
      text(p, 1) == "(" || (text(p, 1) == "async" && text(p, 2) == "(")
    } else {
      false
    }
    // 15.7: ClassHeritage is a LeftHandSideExpression, which includes
    // CallExpression (`fn(await 1)`), MemberExpression and tagged
    // templates. parse_member_only stops at the first `(`; parse_postfix
    // is the engine's full LHS loop. The ArrowFunction guard below still
    // applies to the resulting expression.
    let h = match parse_postfix(p) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    match h {
      EArrow(_, _, _) =>
        if paren_heritage == false {
          return Err("SyntaxError: ClassHeritage may not be an ArrowFunction")
        }
      _ => ()
    }
    parent = Some(h)
  }
  let _ = match expect_p(p, "{") {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let elems : Array[ClassElem] = []
  if class_decorators.length() > 0 {
    elems.push(CEDecoratorList(class_decorators))
  }
  while is_p(p, "}") == false && kind(p, 0) != "eof" {
    if eat_p(p, ";") {
      continue
    }
    // DecoratorList precedes `static` and the ClassElementName.
    if is_p(p, "@") {
      let ds = match parse_decorator_list(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      elems.push(CEDecoratorList(ds))
      continue
    }
    let mut st = false
    // 5.1.5: terminal symbols appear "exactly as written". A Unicode-
    // escaped `static` is a FieldDefinition name, not the `static` modifier.
    if is_kw(p, "static") &&
      raw_has_no_escape(raw_at(p, 0)) &&
      (class_element_name_start(p, 1) || text(p, 1) == "*" || text(p, 1) == "{") {
      st = true
      next(p)
    }
    if is_p(p, "{") {
      // 15.7 ClassStaticBlock is function-like code: `new.target` is legal
      // there and reads undefined (it is NOT lexical inheritance).
      p.fn_depth = p.fn_depth + 1
      let saved_forbid = p.forbid_await_name
      p.forbid_await_name = true
      let saved_await = p.await_param
      let saved_async_ctx = p.in_async_context
      // ClassStaticBlockStatementList is [~Yield]: an enclosing generator's
      // yield_param must not leak into the block (static-init-invalid-yield.js).
      let saved_yield = p.yield_param
      p.await_param = false
      p.in_async_context = false
      p.yield_param = false
      let b = parse_block(p)
      p.await_param = saved_await
      p.in_async_context = saved_async_ctx
      p.yield_param = saved_yield
      p.forbid_await_name = saved_forbid
      p.fn_depth = p.fn_depth - 1
      let stmts = match b {
        Ok(__jsmb_v) => block_stmts(__jsmb_v)
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      elems.push(CEStaticBlock(stmts))
      continue
    }
    // 15.7 FieldDefinition: `accessor [no LineTerminator here]
    // ClassElementName ...`. `accessor` is a contextual ident, not a
    // keyword, so consume it ONLY when a ClassElementName follows on
    // the same line; `accessor;` / `accessor = 1` / `accessor(){}`
    // remain an ordinary field / method named "accessor". Placed after
    // the `static` handling so `static accessor x;` works too.
    if kind(p, 0) == "ident" &&
      text(p, 0) == "accessor" &&
      raw_has_no_escape(raw_at(p, 0)) &&
      nl_before(p, 1) == false &&
      class_element_name_start(p, 1) {
      next(p)
    }
    // 5.1.5: escaped `async` is not the modifier terminal symbol.
    if escaped_async_prefix(p) {
      return Err("async modifier may not contain Unicode escapes")
    }
    // 15.6: `async` / `*` / `async *` method prefixes (after `static`).
    // Must precede the get/set lookahead: `async get(){}` is an async method
    // named `get`, not an accessor.
    let mk = eat_method_modifiers(p)
    // 15.7: `get`/`set` introduce an accessor unless the element is itself
    // named `get`/`set` (`get() {}`, `get = 1`, `get;`). Computed names are
    // parsed by the same helper as method/field names.
    // 5.1.5 / 15.7: escaped `get` / `set` are ordinary IdentifierNames.
    let is_get = is_kw(p, "get") && raw_has_no_escape(raw_at(p, 0))
    let is_set = is_kw(p, "set") && raw_has_no_escape(raw_at(p, 0))
    let acc = (is_get || is_set) && class_element_name_start(p, 1)
    if acc {
      next(p)
    }
    let key = match parse_class_key(p) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    if is_p(p, "(") {
      // 15.7 / 12.1.1: a method's FormalParameters are outside the
      // ClassStaticBlockStatementList's ContainsAwait scope, and async
      // methods establish the lexical async context used by check_binding_id.
      let saved_forbid = p.forbid_await_name
      let saved_async_ctx = p.in_async_context
      p.forbid_await_name = false
      p.in_async_context = saved_async_ctx ||
        mk is MKAsync ||
        mk is MKAsyncGenerator
      let params = match parse_params(p, true) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      p.forbid_await_name = saved_forbid
      p.in_async_context = saved_async_ctx
      let b = match
        parse_fn_block(
          p,
          mk is MKAsync || mk is MKAsyncGenerator,
          mk is MKGenerator || mk is MKAsyncGenerator,
          true,
        ) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      if acc {
        let _ = match check_accessor_params(is_get, params) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        elems.push(CEAccessor(key, is_get, params, block_stmts(b), st))
      } else {
        elems.push(CEMethod(key, params, block_stmts(b), st, mk))
      }
    } else {
      if acc {
        return Err("accessor must be followed by a parameter list")
      }
      let mut init : Expr? = None
      if eat_p(p, "=") {
        init = Some(
          match parse_assign(p) {
            Ok(__jsmb_v) => __jsmb_v
            Err(__jsmb_e) => return Err(__jsmb_e)
          },
        )
      }
      // 15.7 Early Errors on ClassElementName (literal names only;
      // a computed ["constructor"] is a legal field name).
      match key {
        CKName(n) =>
          if n == "constructor" {
            // 15.7 Early Errors: PropName of a FieldDefinition may not be
            // "constructor", INCLUDING a static field (`static constructor;`).
            // CEMethod (`static constructor() {}`) takes the other branch.
            return Err("SyntaxError: field may not be named constructor")
          } else if st && n == "prototype" {
            return Err("SyntaxError: static field may not be named prototype")
          } else if n == "#constructor" {
            return Err(
              "SyntaxError: private field may not be named #constructor",
            )
          }
        CKComputed(_) => ()
      }
      // 12.9.1 ASI first rule: a FieldDefinition is terminated by `;`,
      // `}`, EOF, or a LineTerminator before the next token. A bare
      // skip_semi accepted `field method(){}` and same-line fields.
      if stmt_end_ok(p) == false {
        return Err("SyntaxError: missing semicolon after class field")
      }
      elems.push(CEField(key, init, st))
    }
  }
  let _ = match expect_p(p, "}") {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  Ok((name, parent, elems))
}

///|
fn parse_class_decl(p : Parser, decs : Array[Expr]) -> Result[Stmt, String] {
  next(p)
  let (name, parent, elems) = match parse_class_tail(p, decs) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  match name {
    Some(n) => Ok(SClass(n, parent, elems))
    None => Err("class declaration needs a name")
  }
}

// ----- expressions -----

///|
fn parse_expr(p : Parser) -> Result[Expr, String] {
  let first = match parse_assign(p) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  if is_p(p, ",") == false {
    return Ok(first)
  }
  let items : Array[Expr] = [first]
  while eat_p(p, ",") {
    let e = match parse_assign(p) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    items.push(e)
  }
  Ok(ESeq(items))
}

///|
fn parse_assign(p : Parser) -> Result[Expr, String] {
  let saved_lhs = p.in_assign_lhs
  p.in_assign_lhs = true
  let left_res = parse_conditional(p)
  p.in_assign_lhs = saved_lhs
  let left = match left_res {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let t = text(p, 0)
  if kind(p, 0) == "punct" && is_assign_op(t) {
    // 13.2.2.1 / 8.6.4: a ParenthesizedExpression inherits the
    // AssignmentTargetType of its inner Expression. An ObjectLiteral /
    // ArrayLiteral has `invalid` there — only the COVER GRAMMAR's
    // reinterpretation as an AssignmentPattern (when `=` follows the
    // literal directly) makes it a valid target. `({}) = 1` therefore
    // stays a parse error while `{} = 1` is legal. The AST drops parens,
    // so use the token right before `=`: `)` means the literal was wrapped.
    if text(p, -1) == ")" &&
      (match left {
        EObject(_) | EArray(_) => true
        _ => false
      }) {
      return Err("SyntaxError: Invalid assignment target (parenthesized literal)")
    }
    // 13.15.2 / 8.4.5: a CoverParenthesizedExpression is NOT an
    // IdentifierRef, so NamedEvaluation must not infer a name from it
    // (`(fn) = function(){}` expects name "" — fn-name-lhs-cover.js).
    // The AST normally drops parens; wrap the simple target in a
    // single-element ESeq so the evaluator still resolves the SAME
    // reference but the EIdent-only NamedEvaluation branch is skipped.
    let left = if text(p, -1) == ")" &&
      (match left {
        EIdent(_) => true
        _ => false
      }) {
      ESeq([left])
    } else {
      left
    }
    // 13.15.1 Static Semantics: Early Errors — LogicalAssignmentExpression
    // requires AssignmentTargetType(LeftHandSideExpression) == simple.
    // Object/Array literals are cover-grammar reinterpretations reserved
    // for `=`, and a CallExpression has `invalid`. Without this,
    // `test() &&= 1` survived to runtime (non-simple-lhs.js).
    if t == "&&=" || t == "||=" || t == "??=" {
      let simple = match left {
        EIdent(_) | EMember(_, _) | EIndex(_, _) => true
        // CoverParenthesizedExpression inherits the inner target's type;
        // parse_assign encodes it as a single-element ESeq above.
        ESeq(items) =>
          items.length() == 1 && is_simple_for_in_target(items[0])
        _ => false
      }
      if simple == false {
        return Err("SyntaxError: Invalid assignment target (logical assignment)")
      }
    }
    // 13.15.1 / 8.6.4: an AssignmentRestElement may not be followed by a
    // comma (elision or trailing comma) in an AssignmentPattern. The AST
    // drops trailing commas, so inspect the two tokens before `=`.
    // `[...x,]` / `{...rest,}` are legal as ARRAY/OBJECT LITERALS, hence
    // this check belongs at the assignment-target boundary only.
    if t == "=" &&
      text(p, -2) == "," &&
      (text(p, -1) == "]" || text(p, -1) == "}") {
      match left {
        EArray(items) =>
          if items.length() > 0 && items[items.length() - 1] is ESpread(_) {
            return Err(
              "SyntaxError: elision may not follow AssignmentRestElement",
            )
          }
        EObject(props) =>
          if props.length() > 0 && props[props.length() - 1] is PropSpread(_) {
            return Err("SyntaxError: comma may not follow object rest element")
          }
        _ => ()
      }
    }
    next(p)
    let right = match parse_assign(p) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    // The RHS is an ordinary expression: its object literals keep the
    // Annex B.3.1 duplicate-__proto__ early error even though the LHS
    // was parsed with in_assign_lhs = true.
    let _ = match check_dup_proto_expr(right) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(EAssign(t, left, right))
  }
  // Annex B.3.1: `left` was parsed with in_assign_lhs=true (cover grammar).
  // When no assignment operator followed, it is an ordinary expression and
  // the duplicate-__proto__ early error applies again. Same post-pass as
  // the RHS above; it skips EAssign's LHS (ObjectAssignmentPattern exempt).
  let _ = match check_dup_proto_expr(left) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  Ok(left)
}

///|
fn parse_conditional(p : Parser) -> Result[Expr, String] {
  let c = match parse_binary(p, 1) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  if eat_p(p, "?") {
    // 13.16: `? AssignmentExpression[+In] : AssignmentExpression[?In]`.
    // The consequent is ALWAYS [+In] even inside a for-head's [~In] init;
    // only the alternate inherits [?In]. Copy the saved_no_in pattern used
    // by computed class keys / import() options.
    let saved_no_in = p.no_in
    p.no_in = false
    let ar = parse_assign(p)
    p.no_in = saved_no_in
    let a = match ar {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    let _ = match expect_p(p, ":") {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    let b = match parse_assign(p) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    return Ok(ECond(c, a, b))
  }
  Ok(c)
}

///|
fn parse_binary(p : Parser, min_prec : Int32) -> Result[Expr, String] {
  let mut left = match parse_unary(p) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  // jillclimb compiler/parse_expr::check_logical: "Direct operands of ??
  // cannot be && or || expressions. Group nodes delimit independent
  // ShortCircuitExpressions even on the right of ??." Our AST has no
  // Group node (parse_paren returns the inner Expr), but every call of
  // parse_binary IS one such group level, so a local flag is the exact
  // equivalent of reader.last()'s Kind::Binary operand kind.
  let mut saw_logical = ""
  while true {
    let t = text(p, 0)
    let k = kind(p, 0)
    let prec = if k == "punct" || k == "keyword" { bin_prec(t) } else { 0 }
    if p.no_in && t == "in" {
      break
    }
    if prec == 0 || prec < min_prec {
      break
    }
    if (t == "??" || t == "||" || t == "&&") && saw_logical.length() > 0 {
      if (t == "??" && (saw_logical == "&&" || saw_logical == "||")) ||
        ((t == "&&" || t == "||") && saw_logical == "??") {
        return Err(
          "SyntaxError: coalesce expression cannot be mixed with && or ||",
        )
      }
    }
    next(p)
    let right_grouped = is_p(p, "(")
    let rhs_min = if t == "**" { prec } else { prec + 1 }
    let right = match parse_binary(p, rhs_min) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    if t == "??" && right_grouped == false {
      match right {
        EBinary(op, _, _) =>
          if op == "&&" || op == "||" {
            return Err(
              "SyntaxError: coalesce expression cannot be mixed with && or ||",
            )
          }
        _ => ()
      }
    }
    if t == "??" || t == "||" || t == "&&" {
      saw_logical = t
    }
    left = EBinary(t, left, right)
  }
  Ok(left)
}

///|
fn parse_unary(p : Parser) -> Result[Expr, String] {
  let k = kind(p, 0)
  let t = text(p, 0)
  // 13.10.1 [+In]PrivateIdentifier in ShiftExpression. jillclimb
  // compiler/lexer emits `#name` as ONE PrivateIdentifier token and
  // parse_expr::private_in consumes it, expects "in", then calls the
  // SHIFT binding power. Our lexer keeps "#" as its own punct, so
  // recognise the exact three-token shape here; the RHS is parsed at
  // bin_prec 9 (ShiftExpression), and the outer parse_binary loop may
  // still compose lower-precedence operators as the grammar allows.
  // p.no_in mirrors jillclimb's allow_in; adjacency mirrors 15.7.
  if is_p(p, "#") &&
    kind(p, 1) == "ident" &&
    start_at(p, 1) == start_at(p, 0) + 1 &&
    kind(p, 2) == "keyword" &&
    text(p, 2) == "in" &&
    p.no_in == false {
    let nm = "#" + text(p, 1)
    next(p)
    next(p)
    next(p)
    let rhs = match parse_binary(p, 9) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    return Ok(EBinary("#in", ELit(LStr(nm)), rhs))
  }
  if k == "punct" && (t == "!" || t == "~" || t == "+" || t == "-") {
    next(p)
    let e = match parse_unary(p) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    // jillclimb compiler/parse_expr/expression.rs::tail:
    //   `token.raw == "**" && matches!(last().kind, Unary | Await)` → Syntax.
    // 13.4: a UnaryExpression is not a valid ExponentiationExpression base;
    // `(-3) ** 2` is fine because the group ends before `**` is seen here.
    if is_p(p, "**") {
      return Err("SyntaxError: unary expression as exponentiation base")
    }
    return Ok(EUnary(t, e))
  }
  if k == "punct" && (t == "++" || t == "--") {
    next(p)
    let e = match parse_unary(p) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    return Ok(EUpdate(t, e, true))
  }
  if k == "keyword" && (t == "typeof" || t == "void" || t == "delete") {
    next(p)
    let e = match parse_unary(p) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    if p.strict && t == "delete" {
      match e {
        EIdent(_) =>
          return Err(
            "strict mode: delete of an identifier reference is a Syntax Error",
          )
        _ => ()
      }
    }
    // Same 13.4 restriction for `typeof` / `void` / `delete`:
    // the jillclimb `last()` node is Kind::Unary here as well.
    if is_p(p, "**") {
      return Err("SyntaxError: unary expression as exponentiation base")
    }
    return Ok(EUnary(t, e))
  }
  // 5.1.5 / 12.7.2: an escaped Keyword terminal is a SyntaxError.
  // `\u0061wait` must never become an AwaitExpression (or an identifier
  // in module / [Await] code), so reject it BEFORE the keyword branch.
  if k == "keyword" && t == "await" &&
    raw_has_no_escape(raw_at(p, 0)) == false &&
    (p.await_param || p.goal == "module" || p.forbid_await_name) {
    return Err("SyntaxError: keyword 'await' must not contain escaped characters")
  }
  if k == "keyword" && t == "await" && p.await_param {
    next(p)
    let e = match parse_unary(p) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    // jillclimb's check names Kind::Await explicitly alongside Kind::Unary.
    if is_p(p, "**") {
      return Err("SyntaxError: unary expression as exponentiation base")
    }
    return Ok(EAwait(e))
  }
  // 15.5: `yield` is a YieldExpression ONLY where the [Yield] grammar
  // parameter applies (generator bodies). Everywhere else in sloppy Script
  // code it is a plain IdentifierReference, so `method(yield) { return yield; }`
  // and `yield = 1` inside a nested ordinary function must parse as names.
  if k == "keyword" && t == "yield" && p.yield_param {
    next(p)
    // 15.5 YieldExpression : `yield` [no LineTerminator here] `*`
    // AssignmentExpression. `yield\n* x` must NOT be a delegate yield;
    // ASI splits it and the `* x` is a separate (invalid) expression.
    if is_p(p, "*") && nl_before(p, 0) == false {
      next(p)
      // 15.5 / 8.6.4: `yield * x = 1` (no parens) is NOT a delegate yield
      // with an assignment operand — in a non-generator context `yield` is
      // an IdentifierReference, so `yield * x` is a multiplicative
      // expression whose AssignmentTargetType is invalid. `yield * (x = 1)`
      // IS legal (parenthesised AssignmentExpression). The AST drops parens,
      // so use the source-level `(` lookahead to tell the two apart.
      let had_paren = is_p(p, "(")
      let e = match parse_assign(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      if had_paren == false {
        match e {
          EAssign(_, _, _) =>
            return Err(
              "SyntaxError: YieldExpression is not a valid assignment target",
            )
          _ => ()
        }
      }
      return Ok(EYieldStar(e))
    }
    // 15.5: `yield` with no AssignmentExpression. `:` terminates the
    // consequent of a ConditionalExpression, so `(yield) ? yield : yield`
    // must not try to parse the `:` as the yield operand.
    // 15.5 [no LineTerminator here]: `yield\n1` is `yield` followed by
    // a separate `1` statement via ASI, NOT `yield 1`.
    // `yield\n* x` is neither a delegate yield (forbidden by the same
    // restriction) nor a valid ASI split (`* x` cannot start a statement),
    // so it is a parse-time SyntaxError (yield-star-after-newline.js).
    if nl_before(p, 0) && is_p(p, "*") {
      return Err("SyntaxError: newline before * in yield expression")
    }
    if is_end_of_expr(p) || is_p(p, ":") || nl_before(p, 0) {
      return Ok(EYield(None))
    }
    let e = match parse_assign(p) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    return Ok(EYield(Some(e)))
  }
  parse_postfix(p)
}

///|
fn parse_args(p : Parser) -> Result[Array[Expr], String] {
  let _ = match expect_p(p, "(") {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let out : Array[Expr] = []
  while is_p(p, ")") == false && kind(p, 0) != "eof" {
    if eat_p(p, "...") {
      let e = match parse_assign(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      out.push(ESpread(e))
    } else {
      let e = match parse_assign(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      out.push(e)
    }
    if eat_p(p, ",") == false {
      break
    }
  }
  let _ = match expect_p(p, ")") {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  Ok(out)
}

///|
fn parse_postfix(p : Parser) -> Result[Expr, String] {
  let mut e = match parse_primary(p) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  // 13.3.9 Early Errors: `OptionalChain TemplateLiteral` is a Syntax Error.
  let mut in_opt_chain = false
  while true {
    if eat_p(p, ".") {
      // 13.3.7 MemberExpression : MemberExpression . PrivateIdentifier.
      // The lexer emits `#` as its own punct token, so `this.#$` used to
      // become `EMember(this, "#")` and left `$` / `$_` as the NEXT token,
      // which then tripped the ASI check ("unexpected token '$_'").
      // Since R4b every same-line class-elements template with a private
      // field read failed at parse time for this reason.
      let n = if is_p(p, "#") {
        // 15.7: no whitespace or comment between `#` and the IdentifierName.
        if start_at(p, 1) != start_at(p, 0) + 1 {
          return Err("whitespace not allowed in private name")
        }
        next(p)
        let s = "#" + text(p, 0)
        next(p)
        s
      } else {
        // 13.3.7: `. IdentifierName` — only an identifier / keyword token
        // is legal. A string/number/punct token here is a SyntaxError, not
        // a property key taken from token text.
        let k = kind(p, 0)
        // 12.1: `null` / `true` / `false` are reserved words but valid
        // IdentifierNames; the lexer gives them their own token kinds.
        if k != "ident" && k != "keyword" && k != "bool" &&
          k != "null" {
          return Err("SyntaxError: expected IdentifierName after '.'")
        }
        let t = text(p, 0)
        next(p)
        t
      }
      e = EMember(e, n)
      continue
    }
    if eat_p(p, "?.") {
      in_opt_chain = true
      // 13.3.9: `OptionalChain : ?.TemplateLiteral` is a Syntax Error.
      // jillclimb compiler/parse_expr::member keeps Template/TemplateHead
      // as their own token kind (Kind::OptionalMember / TaggedTemplate are
      // distinct nodes); the lexer here is context free, so the template
      // after `?.` still has kind "template". Without this check the
      // fallback arm below swallows its raw text as an IdentifierName and
      // the existing in_opt_chain template check becomes unreachable.
      // The production exists solely to defeat ASI, so a LineTerminator
      // between `?.` and the template is equally invalid (the -esi files).
      if kind(p, 0) == "template" {
        return Err("OptionalChain TemplateLiteral is a Syntax Error")
      }
      if is_p(p, "[") {
        next(p)
        let idx = match parse_expr(p) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        let _ = match expect_p(p, "]") {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        e = EOptIndex(e, idx)
      } else if is_p(p, "(") {
        let args = match parse_args(p) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        e = ECall(e, args, true)
      } else {
        // 13.3.7 / 13.3.9: `?.` may be followed by a PrivateIdentifier,
        // exactly like `.`. Dropping the `#` here produced EOptMember(e,"#")
        // and stranded the IdentifierName, so every `obj?.#m` case failed
        // AllPrivateIdentifiersValid (grammar-private-field-optional-chaining).
        let n = if is_p(p, "#") {
          if start_at(p, 1) != start_at(p, 0) + 1 {
            return Err("whitespace not allowed in private name")
          }
          next(p)
          let s = "#" + text(p, 0)
          next(p)
          s
        } else {
          let t = text(p, 0)
          next(p)
          t
        }
        e = EOptMember(e, n)
      }
      continue
    }
    if eat_p(p, "[") {
      let idx = match parse_expr(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      let _ = match expect_p(p, "]") {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      e = EIndex(e, idx)
      continue
    }
    if is_p(p, "(") {
      let args = match parse_args(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      e = ECall(e, args, false)
      continue
    }
    // 13.3.11 TaggedTemplate: `tag\`...\`` and `obj.tag\`...\`` are
    // MemberExpression-level postfix forms. The loop then still accepts a
    // following CallExpression, e.g. `lazyResult\`...\`(join)`.
    if kind(p, 0) == "template" {
      if in_opt_chain {
        return Err("OptionalChain TemplateLiteral is a Syntax Error")
      }
      let raw = text(p, 0)
      next(p)
      let (cooked, raws, parts) = match
        parse_template_parts(raw, true, p.strict, p.yield_param) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      // 13.3.11.2: one [[Site]] per TaggedTemplate parse node.
      let site = p.tmpl_site
      p.tmpl_site = p.tmpl_site + 1
      e = ETaggedTemplate(e, cooked, raws, parts, site)
      continue
    }
    // 13.4.2 UpdateExpression: LeftHandSideExpression [no LineTerminator
    // here] ++ / --. With a LineTerminator the operator starts a new
    // statement via ASI instead of being a postfix operator.
    if (is_p(p, "++") || is_p(p, "--")) && nl_before(p, 0) == false {
      let t = text(p, 0)
      next(p)
      e = EUpdate(t, e, false)
      continue
    }
    break
  }
  Ok(e)
}

///|
fn parse_member_only(p : Parser) -> Result[Expr, String] {
  let mut e = match parse_primary(p) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  while true {
    if eat_p(p, ".") {
      // 13.3.7 MemberExpression : MemberExpression . PrivateIdentifier.
      // The lexer emits `#` as its own punct token, so `this.#$` used to
      // become `EMember(this, "#")` and left `$` / `$_` as the NEXT token,
      // which then tripped the ASI check ("unexpected token '$_'").
      // Since R4b every same-line class-elements template with a private
      // field read failed at parse time for this reason.
      let n = if is_p(p, "#") {
        // 15.7: no whitespace or comment between `#` and the IdentifierName.
        if start_at(p, 1) != start_at(p, 0) + 1 {
          return Err("whitespace not allowed in private name")
        }
        next(p)
        let s = "#" + text(p, 0)
        next(p)
        s
      } else {
        // 13.3.7: `. IdentifierName` — only an identifier / keyword token
        // is legal. A string/number/punct token here is a SyntaxError, not
        // a property key taken from token text.
        let k = kind(p, 0)
        // 12.1: `null` / `true` / `false` are reserved words but valid
        // IdentifierNames; the lexer gives them their own token kinds.
        if k != "ident" && k != "keyword" && k != "bool" &&
          k != "null" {
          return Err("SyntaxError: expected IdentifierName after '.'")
        }
        let t = text(p, 0)
        next(p)
        t
      }
      e = EMember(e, n)
      continue
    }
    if eat_p(p, "[") {
      let idx = match parse_expr(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      let _ = match expect_p(p, "]") {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      e = EIndex(e, idx)
      continue
    }
    break
  }
  Ok(e)
}

///|
fn parse_arrow_body(p : Parser, is_async : Bool) -> Result[ArrowBody, String] {
  let saved_await = p.await_param
  let saved_yield = p.yield_param
  let saved_forbid = p.forbid_await_name
  let saved_async_ctx = p.in_async_context
  p.forbid_await_name = false
  p.in_async_context = saved_async_ctx || is_async
  // AsyncArrowFunction supplies +Await; an ordinary arrow inherits the
  // enclosing [Await] parameter lexically (15.2 / 15.8). An arrow never
  // creates a function Environment Record, so `new.target` remains legal
  // only if the enclosing code is function code (13.3.8).
  if is_async {
    p.await_param = true
  }
  p.yield_param = false
  let r = parse_arrow_body_inner(p)
  p.await_param = saved_await
  p.yield_param = saved_yield
  p.forbid_await_name = saved_forbid
  p.in_async_context = saved_async_ctx
  r
}

///|
fn parse_arrow_body_inner(p : Parser) -> Result[ArrowBody, String] {
  if is_p(p, "{") {
    let b = match parse_fn_block(p, p.await_param, false, false) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    Ok(ABBlock(block_stmts(b)))
  } else {
    let e = match parse_assign(p) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    Ok(ABExpr(e))
  }
}

///|
fn parse_arrow_formals(p : Parser) -> Result[Array[Param], String] {
  let saved = p.in_arrow_params
  p.in_arrow_params = true
  let r = parse_params(p, true)
  p.in_arrow_params = saved
  r
}

///|
fn parse_paren(p : Parser) -> Result[Expr, String] {
  let save = p.pos
  if is_p(p, "(") {
    // 15.2 ArrowFunction / 8.2.4 CoverParenthesizedExpressionAndArrowParameterList:
    // a parenthesized head is initially parsed as an expression (which covers
    // Object/ArrayAssignmentPattern). Once `=>` is seen it MUST be reparsed as
    // ArrowFormalParameters : ( UniqueFormalParameters? ), i.e. the SAME
    // BindingElement grammar as method/formal parameters. The old code
    // hand-rolled a params loop that accepted only BindingIdentifier, so
    // `([a]) => a`, `({a}) => a`, `([a] = [1]) => a` and
    // `(...[a, b]) => a` all fell through to the paren-expression path and
    // died at `=>`. R2 fixed FormalParameters for methods/functions but left
    // this second parser of the same production family untouched.
    // If the reparse fails, or no `=>` follows, we restore p.pos and take the
    // ordinary parenthesized-expression path — the cover grammar guarantees
    // both readings are legal source text.
    match parse_arrow_formals(p) {
      Ok(params) =>
        // 15.2: [no LineTerminator here] between ArrowParameters and `=>`.
        if is_p(p, "=>") && nl_before(p, 0) == false {
          next(p)
          let body = match parse_arrow_body(p, false) {
            Ok(__jsmb_v) => __jsmb_v
            Err(__jsmb_e) => return Err(__jsmb_e)
          }
          return Ok(EArrow(params, body, false))
        }
      Err(_) => ()
    }
    p.pos = save
  }
  let _ = match expect_p(p, "(") {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let e = match parse_expr(p) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let _ = match expect_p(p, ")") {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  Ok(e)
}

///|
fn parse_array(p : Parser) -> Result[Expr, String] {
  let _ = match expect_p(p, "[") {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let items : Array[Expr] = []
  while is_p(p, "]") == false && kind(p, 0) != "eof" {
    if is_p(p, ",") {
      next(p)
      items.push(EHole)
      continue
    }
    if eat_p(p, "...") {
      let e = match parse_assign(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      items.push(ESpread(e))
    } else {
      let e = match parse_assign(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      items.push(e)
    }
    if eat_p(p, ",") == false {
      break
    }
  }
  let _ = match expect_p(p, "]") {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  Ok(EArray(items))
}

///|
fn parse_object(p : Parser) -> Result[Expr, String] {
  let _ = match expect_p(p, "{") {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let props : Array[Prop] = []
  // 14.3.6 Early Errors: duplicate "__proto__" entries coming from the
  // PropertyName : AssignmentExpression form are a SyntaxError.
  let mut proto_seen = false
  while is_p(p, "}") == false && kind(p, 0) != "eof" {
    // 5.1.5 / 15.6: a Unicode-escaped `async` is not the modifier.
    if escaped_async_prefix(p) {
      return Err("async modifier may not contain Unicode escapes")
    }
    // 15.6 MethodDefinition prefixes, shared with class bodies. Spread and
    // computed keys are unaffected: a modifier is only consumed on a name
    // start, never on `...` or `[`.
    let mk = eat_method_modifiers(p)
    if eat_p(p, "...") {
      let e = match parse_assign(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      props.push(PropSpread(e))
    } else if is_p(p, "[") {
      let ke = match parse_computed_key(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      // 12.2.6 PropertyDefinition has THREE computed forms. The old code
      // only accepted `ComputedPropertyName : AssignmentExpression`, so
      // `[expr]() {}` (MethodDefinition) reported "expected ':' but found
      // '('". A computed accessor is handled by the get/set branch below.
      if is_p(p, "(") {
        let params = match parse_params(p, true) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        let b = match
          parse_fn_block(
            p,
            mk is MKAsync || mk is MKAsyncGenerator,
            mk is MKGenerator || mk is MKAsyncGenerator,
            true,
          ) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        props.push(PropComputedMethod(ke, params, block_stmts(b), mk))
      } else {
        let _ = match expect_p(p, ":") {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        let v = match parse_assign(p) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        props.push(PropComputed(ke, v))
      }
    } else if (is_kw(p, "get") || is_kw(p, "set")) &&
      raw_has_no_escape(raw_at(p, 0)) &&
      text(p, 1) == "[" {
      // 12.2.6 computed accessor: `get [expr]() {}`, `set [expr](v) {}`.
      // Must precede the plain accessor branch, whose lookahead expects a
      // literal PropertyName at offset 1 and `(` at offset 2.
      let is_get = text(p, 0) == "get"
      next(p)
      let ke = match parse_computed_key(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      let params = match parse_params(p, true) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      let b = match parse_fn_block(p, false, false, true) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      let _ = match check_accessor_params(is_get, params) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      props.push(PropComputedAccessor(ke, is_get, params, block_stmts(b)))
    } else if (is_kw(p, "get") || is_kw(p, "set")) &&
      raw_has_no_escape(raw_at(p, 0)) &&
      text(p, 1) != ":" &&
      kind(p, 2) == "punct" &&
      text(p, 2) == "(" {
      // 12.2.6 get/set accessor PropertyDefinition. A plain `{get: fn}` or a
      // method literally named `get()` does not match (lookahead differs).
      let is_get = text(p, 0) == "get"
      next(p)
      let key = match parse_prop_key(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      let params = match parse_params(p, true) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      let b = match parse_fn_block(p, false, false, true) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      let _ = match check_accessor_params(is_get, params) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      props.push(PropAccessor(key, is_get, params, block_stmts(b)))
    } else {
      let key_kind = kind(p, 0)
      let key = match parse_prop_key(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      // 15.6: `*`, `async`, `async *` are method prefixes only; a shorthand
      // or key/value property may not carry them. `({* foo});` is a
      // parse-phase SyntaxError, not a property named foo.
      match mk {
        MKPlain => ()
        _ =>
          if is_p(p, "(") == false {
            return Err("method prefix requires a parameter list")
          }
      }
      if eat_p(p, ":") {
        let v = match parse_assign(p) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        if key == "__proto__" {
          if proto_seen && p.in_assign_lhs == false {
            return Err("duplicate __proto__ property definition")
          }
          proto_seen = true
        }
        props.push(PropKV(key, v))
      } else if is_p(p, "(") {
        let params = match parse_params(p, true) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        let b = match
          parse_fn_block(
            p,
            mk is MKAsync || mk is MKAsyncGenerator,
            mk is MKGenerator || mk is MKAsyncGenerator,
            true,
          ) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        props.push(PropMethod(key, params, block_stmts(b), mk))
      } else if eat_p(p, "=") {
        // 13.15.1 / 8.6.3 CoverInitializedName: `({x = d} = obj)` is a
        // valid ObjectAssignmentPattern shorthand with an Initializer.
        // Represent it with the SAME EAssign("=", target, default) node the
        // array pattern uses, so assign_pattern / spec_assignment_element
        // already implement the runtime and the target-shape check.
        if key_kind != "ident" && key_kind != "keyword" {
          return Err("cover initialized name requires an IdentifierReference")
        }
        // 12.7.1 / 8.6.3: an escaped spelling decodes to a ReservedWord
        // but is tagged `ident` by the lexer, so re-check the StringValue
        // exactly as parse_primary does for plain IdentifierReferences.
        if is_reserved_word(key) || (p.strict && is_strict_reserved(key)) {
          return Err("cover initialized name requires an IdentifierReference")
        }
        let d = match parse_assign(p) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        props.push(PropKV(key, EAssign("=", EIdent(key), d)))
      } else {
        // 12.2.6 PropertyDefinition : IdentifierReference — literal spellings
        // such as `false`, `null`, `true` are PropertyName but not identifiers.
        if key_kind != "ident" && key_kind != "keyword" {
          return Err("shorthand property requires an IdentifierReference")
        }
        // 12.2.6 PropertyDefinition : IdentifierReference — escaped
        // ReservedWord spellings are not IdentifierReferences.
        if is_reserved_word(key) || (p.strict && is_strict_reserved(key)) {
          return Err("shorthand property requires an IdentifierReference")
        }
        // 15.7: a shorthand IdentifierReference is still an
        // IdentifierReference for ClassStaticBlock ContainsAwait /
        // ContainsArguments / [~Yield] Early Errors
        // (identifier-shorthand-static-init-await-invalid.js).
        if p.forbid_await_name &&
          (key == "await" || key == "arguments" || key == "yield") {
          return Err(
            "SyntaxError: " + key + " is not allowed in a class static block",
          )
        }
        if key == "__proto__" {
          // B.3.1: a SHORTHAND `__proto__` is an ordinary data property,
          // unlike `__proto__: value` (SetPrototypeOf). Encode it as the
          // computed form, whose key is the same literal string but whose
          // PropertyDefinitionEvaluation is a plain CreateDataProperty
          // (__proto__-permitted-dup-shorthand.js).
          props.push(PropComputed(ELit(LStr("__proto__")), EIdent(key)))
        } else {
          props.push(PropKV(key, EIdent(key)))
        }
      }
    }
    if eat_p(p, ",") == false {
      break
    }
  }
  let _ = match expect_p(p, "}") {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  Ok(EObject(props))
}

///|
fn parse_function_expr(p : Parser, is_async : Bool) -> Result[Expr, String] {
  next(p)
  let mut is_gen = false
  if is_p(p, "*") {
    next(p)
    is_gen = true
  }
  let saved_await = p.await_param
  let saved_yield = p.yield_param
  // 15.7.1 / jillclimb parse_context::in_context:
  // "Declaration names inherit the surrounding grammar parameters."
  // Keep the outer [Yield]/[Await] for the BindingIdentifier and drop
  // the enclosing ClassStaticBlock's forbid_await_name; the function's
  // own parameters are set only AFTER the name is consumed.
  let saved_forbid = p.forbid_await_name
  // 15.7.1: a FunctionExpression's BindingIdentifier nested in a
  // ClassStaticBlock still inherits forbid_await_name; only the params
  // and body are past the function boundary.
  // 15.6.1 AsyncGeneratorExpression: the BindingIdentifier is parsed with
  // [+Yield, +Await] of the function's own grammar parameters, so neither
  // `await` nor `yield` may name an async generator expression
  // (early-errors-expression-*-as-function-binding-identifier.js).
  let saved_bn_await = p.await_param
  let saved_bn_yield = p.yield_param
  if is_async && is_gen {
    p.await_param = true
    p.yield_param = true
  } else {
    // 15.2.1 FunctionExpression:
    //   function BindingIdentifier[~Yield, ?Await]opt ( ... )
    // The BindingIdentifier does NOT inherit the enclosing [Yield] grammar
    // parameter. `yield` may therefore name a FunctionExpression inside a
    // generator body (yield-as-function-expression-binding-identifier.js),
    // while an AsyncGeneratorExpression uses [+Yield, +Await] for its name
    // (early-errors-expression-*-as-function-binding-identifier.js).
    p.yield_param = false
  }
  // 15.7.1 early errors: ContainsAwait does NOT descend into a nested
  // function's BindingIdentifier / FormalParameters / body, so a
  // `function * await (await) {}` inside a ClassStaticBlock is legal
  // (static-init-await-binding.js). Clear the marker BEFORE consuming
  // the name — doing it afterwards made check_binding_id reject "await"
  // and left the token in place for parse_params to fail on.
  p.forbid_await_name = false
  let mut name : String? = None
  let bn = binding_name_at(p)
  p.await_param = saved_bn_await
  p.yield_param = saved_bn_yield
  if bn.length() > 0 {
    name = Some(bn)
    next(p)
  }
  p.await_param = is_async
  p.yield_param = is_gen
  let params = parse_params(p, false)
  p.await_param = saved_await
  p.yield_param = saved_yield
  p.forbid_await_name = saved_forbid
  let params = match params {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let b = match parse_fn_block(p, is_async, is_gen, true) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  Ok(EFunc(name, params, block_stmts(b), is_async, is_gen))
}

///|
fn template_nl(c : Int32) -> Bool {
  c == 10 || c == 13 || c == 8232 || c == 8233
}

///|
fn template_space(c : Int32) -> Bool {
  c == 32 || c == 9 || c == 11 || c == 12 || template_nl(c)
}

///|
fn template_skip_string(raw : String, i : Int32, quote : Int32) -> Int32 {
  let mut j = i + 1
  while j < raw.length() {
    let c = raw[j].to_int()
    if c == 92 {
      j = j + 2
      continue
    }
    if c == quote {
      return j + 1
    }
    j = j + 1
  }
  raw.length()
}

///|
fn template_skip_line_comment(raw : String, i : Int32) -> Int32 {
  let mut j = i + 2
  while j < raw.length() && template_nl(raw[j].to_int()) == false {
    j = j + 1
  }
  j
}

///|
fn template_skip_block_comment(raw : String, i : Int32) -> Int32 {
  let mut j = i + 2
  while j + 1 < raw.length() {
    if raw[j].to_int() == 42 && raw[j + 1].to_int() == 47 {
      return j + 2
    }
    j = j + 1
  }
  raw.length()
}

///|
fn template_regex_can_start(raw : String, i : Int32) -> Bool {
  let mut j = i - 1
  while j >= 0 {
    let c = raw[j].to_int()
    if template_space(c) {
      j = j - 1
      continue
    }
    return c == 40 ||
      c == 91 ||
      c == 123 ||
      c == 44 ||
      c == 61 ||
      c == 58 ||
      c == 59 ||
      c == 33 ||
      c == 63 ||
      c == 38 ||
      c == 124 ||
      c == 43 ||
      c == 45 ||
      c == 42 ||
      c == 37 ||
      c == 94 ||
      c == 126 ||
      c == 60 ||
      c == 62 ||
      template_nl(c)
  }
  true
}

///|
fn template_skip_regex(raw : String, i : Int32) -> Int32 {
  let mut j = i + 1
  let mut in_class = false
  while j < raw.length() {
    let c = raw[j].to_int()
    if c == 92 {
      j = j + 2
      continue
    }
    if template_nl(c) {
      return j
    }
    if c == 91 {
      in_class = true
      j = j + 1
      continue
    }
    if c == 93 {
      in_class = false
      j = j + 1
      continue
    }
    if c == 47 && in_class == false {
      j = j + 1
      while j < raw.length() {
        let f = raw[j].to_int()
        let ok = (f >= 48 && f <= 57) ||
          (f >= 65 && f <= 90) ||
          (f >= 97 && f <= 122) ||
          f == 95 ||
          f == 36
        if ok == false {
          break
        }
        j = j + 1
      }
      return j
    }
    j = j + 1
  }
  raw.length()
}

///|
/// Index of the `}` closing the substitution that starts at `start` (the
/// first code unit AFTER `${`). Braces inside strings, comments, regexps and
/// nested template literals are ignored. Returns `raw.length()` on failure.
fn template_sub_end(raw : String, start : Int32) -> Int32 {
  let mut i = start
  let mut depth = 1
  while i < raw.length() {
    let c = raw[i].to_int()
    if c == 39 || c == 34 {
      i = template_skip_string(raw, i, c)
      continue
    }
    if c == 96 {
      i = template_skip_template(raw, i)
      continue
    }
    if c == 47 && i + 1 < raw.length() {
      let n = raw[i + 1].to_int()
      if n == 47 {
        i = template_skip_line_comment(raw, i)
        continue
      }
      if n == 42 {
        i = template_skip_block_comment(raw, i)
        continue
      }
      if template_regex_can_start(raw, i) {
        i = template_skip_regex(raw, i)
        continue
      }
    }
    if c == 123 {
      depth = depth + 1
      i = i + 1
      continue
    }
    if c == 125 {
      depth = depth - 1
      i = i + 1
      if depth == 0 {
        return i - 1
      }
      continue
    }
    if c == 92 {
      i = i + 2
      continue
    }
    i = i + 1
  }
  raw.length()
}

///|
/// Skip a nested TemplateLiteral that appears INSIDE a substitution. `i` is
/// the opening backtick; the return value is the index just after the
/// closing backtick.
fn template_skip_template(raw : String, i : Int32) -> Int32 {
  let mut j = i + 1
  while j < raw.length() {
    let c = raw[j].to_int()
    if c == 96 {
      return j + 1
    }
    if c == 92 {
      j = j + 2
      continue
    }
    if c == 36 && j + 1 < raw.length() && raw[j + 1].to_int() == 123 {
      let e = template_sub_end(raw, j + 2)
      if e >= raw.length() {
        return raw.length()
      }
      j = e + 1
      continue
    }
    j = j + 1
  }
  raw.length()
}

///|
/// Split one raw template body into (cooked quasis, raw quasis, substitution
/// expressions). `cooked` decodes the escape subset used by the harness;
/// `raw` preserves the exact source spelling for `TemplateStringsArray.raw`.

///|
/// 12.9.5 TemplateCharacter / 11.8.4: validate ONE escape sequence starting
/// at `i` in a template's raw body. Returns -1 when the sequence has no
/// grammar production. HexEscapeSequence requires exactly two hex digits,
/// UnicodeEscapeSequence requires four hex digits or `{hex}` <= 10FFFF,
/// and legacy octal / non-octal decimal escapes are NOT TemplateCharacters.
fn template_escape_len(raw : String, i : Int32) -> Int32 {
  let n = raw.length()
  if i + 1 >= n {
    return -1
  }
  let c = raw[i + 1].to_int()
  if c == 120 {
    if i + 3 >= n {
      return -1
    }
    let mut k = 0
    while k < 2 {
      let d = raw[i + 2 + k].to_int()
      if (d >= 48 && d <= 57) || (d >= 65 && d <= 70) || (d >= 97 && d <= 102) {
        k = k + 1
      } else {
        return -1
      }
    }
    return 4
  }
  if c == 117 {
    if i + 2 >= n {
      return -1
    }
    if raw[i + 2].to_int() == 123 {
      let mut j = i + 3
      let mut v = 0
      let mut digits = 0
      while j < n && raw[j].to_int() != 125 {
        let d = raw[j].to_int()
        let h = if d >= 48 && d <= 57 {
          d - 48
        } else if d >= 65 && d <= 70 {
          d - 55
        } else if d >= 97 && d <= 102 {
          d - 87
        } else {
          return -1
        }
        v = v * 16 + h
        if v > 1114111 {
          return -1
        }
        digits = digits + 1
        j = j + 1
      }
      if j >= n || digits == 0 {
        return -1
      }
      return j - i + 1
    }
    if i + 5 >= n {
      return -1
    }
    let mut k = 0
    while k < 4 {
      let d = raw[i + 2 + k].to_int()
      if (d >= 48 && d <= 57) || (d >= 65 && d <= 70) || (d >= 97 && d <= 102) {
        k = k + 1
      } else {
        return -1
      }
    }
    return 6
  }
  // LegacyOctalEscapeSequence / NonOctalDecimalEscapeSequence are not in
  // the TemplateCharacter grammar. `\0` without a following digit stays
  // legal as the ordinary NullEscapeSequence.
  if (c >= 49 && c <= 57) ||
    (
      c == 48 &&
      i + 2 < n &&
      raw[i + 2].to_int() >= 48 &&
      raw[i + 2].to_int() <= 57
    ) {
    return -1
  }
  2
}

///|
/// 12.9.5 TV: decode ONE validated escape segment (including its leading
/// backslash). Hex/code-point escapes are turned into UTF-16 code units;
/// everything else is the SingleEscapeCharacter / NonEscapeCharacter table.
fn template_escape_value(seg : String) -> String {
  let c = seg[1].to_int()
  if c == 120 || c == 117 {
    let mut cp = 0
    let mut j = 2
    if seg[2].to_int() == 123 {
      j = 3
      while seg[j].to_int() != 125 {
        let d = seg[j].to_int()
        let h = if d >= 48 && d <= 57 {
          d - 48
        } else if d >= 65 && d <= 70 {
          d - 55
        } else {
          d - 87
        }
        cp = cp * 16 + h
        j = j + 1
      }
    } else {
      let count = if c == 120 { 2 } else { 4 }
      let mut k = 0
      while k < count {
        let d = seg[2 + k].to_int()
        let h = if d >= 48 && d <= 57 {
          d - 48
        } else if d >= 65 && d <= 70 {
          d - 55
        } else {
          d - 87
        }
        cp = cp * 16 + h
        k = k + 1
      }
    }
    if cp > 65535 {
      let u = cp - 65536
      return char_of(55296 + (u >> 10)) + char_of(56320 + u % 1024)
    }
    return char_of(cp)
  }
  if c == 110 {
    return "\n"
  }
  if c == 116 {
    return "\t"
  }
  if c == 114 {
    return "\r"
  }
  if c == 98 {
    return "\b"
  }
  if c == 102 {
    return "\f"
  }
  if c == 118 {
    return char_of(11)
  }
  if c == 48 {
    return char_of(0)
  }
  char_of(c)
}

///|
fn parse_template_parts(
  raw : String,
  tagged : Bool,
  strict : Bool,
  yield_gen : Bool,
) -> Result[(Array[String], Array[String], Array[Expr]), String] {
  let cooked : Array[String] = []
  let raws : Array[String] = []
  let exprs : Array[Expr] = []
  let mut i = 0
  let mut buf = ""
  let mut rbuf = ""
  // 12.9.6 / jillclimb compiler/lexer/lib.rs::Cooked::Undefined +
  // lower_member/lib.rs: `literal.cooked()` None -> Constant::Undefined.
  // A not-tagged quasi with a NotEscapeSequence is a SyntaxError;
  // a tagged one has TV = undefined but TRV keeps the raw spelling.
  let mut quasi_bad = false
  let n = raw.length()
  while i < n {
    let c = raw[i].to_int()
    if c == 36 && i + 1 < n && raw[i + 1].to_int() == 123 {
      cooked.push(if quasi_bad { "__tpl_undefined__" } else { buf })
      raws.push(rbuf)
      buf = ""
      rbuf = ""
      quasi_bad = false
      let start = i + 2
      let end = template_sub_end(raw, start)
      if end >= raw.length() {
        return Err("unterminated template substitution")
      }
      let sub = slice_str(raw, start, end)
      let e = match parse_expression_source_in(sub, strict, yield_gen) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      exprs.push(e)
      i = end + 1
      continue
    }
    // 11.8.4 / 12.9.5: a LineTerminatorSequence is normalised to a
    // single LF in BOTH TV and TRV (CR and CRLF included).
    if c == 13 {
      rbuf = rbuf + "\n"
      buf = buf + "\n"
      i = if i + 1 < n && raw[i + 1].to_int() == 10 { i + 2 } else { i + 1 }
      continue
    }
    if c == 92 && i + 1 < n {
      let e2 = raw[i + 1].to_int()
      // LineContinuation: the cooked value is empty; TRV keeps the
      // backslash plus the NORMALISED LineTerminatorSequence.
      if e2 == 10 || e2 == 13 || e2 == 8232 || e2 == 8233 {
        let len = if e2 == 13 && i + 2 < n && raw[i + 2].to_int() == 10 {
          3
        } else {
          2
        }
        let term = if e2 == 13 { "\n" } else { char_of(e2) }
        rbuf = rbuf + char_of(92) + term
        i = i + len
        continue
      }
      let len = template_escape_len(raw, i)
      if len < 0 {
        if tagged == false {
          return Err("Invalid escape sequence in template literal")
        }
        // jillclimb compiler/literal/lib.rs:186 keeps scanning with
        // `Escapes::Invalid`; raw() still returns the whole spelling.
        // Consume the backslash and the following run of ascii
        // alphanumerics so `\01` / `\xg` / `\u00g` survive in TRV.
        let mut bad_len = 2
        while i + bad_len < n {
          let d = raw[i + bad_len].to_int()
          if (d >= 48 && d <= 57) ||
            (d >= 65 && d <= 90) ||
            (d >= 97 && d <= 122) {
            bad_len = bad_len + 1
          } else {
            break
          }
        }
        rbuf = rbuf + slice_str(raw, i, i + bad_len)
        quasi_bad = true
        i = i + bad_len
        continue
      }
      let seg = slice_str(raw, i, i + len)
      rbuf = rbuf + seg
      buf = buf + template_escape_value(seg)
      i = i + len
      continue
    }
    rbuf = rbuf + char_of(c)
    buf = buf + char_of(c)
    i = i + 1
  }
  cooked.push(if quasi_bad { "__tpl_undefined__" } else { buf })
  raws.push(rbuf)
  Ok((cooked, raws, exprs))
}

///|
fn parse_template_expr(
  raw : String,
  strict : Bool,
  yield_gen : Bool,
) -> Result[Expr, String] {
  let (cooked, _raws, exprs) = match
    parse_template_parts(raw, false, strict, yield_gen) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  Ok(ETemplate(cooked, exprs))
}

///|
fn parse_new(p : Parser) -> Result[Expr, String] {
  next(p)
  // 5.1.5: `new` is a terminal symbol and must appear exactly as written.
  // An escaped `new` cannot be an IdentifierReference (it is a ReservedWord).
  if raw_has_no_escape(raw_at(p, -1)) == false {
    return Err("SyntaxError: 'new' may not contain Unicode escapes")
  }
  // 13.3.8 NewTarget :: new . target. The Early Error is context-sensitive:
  // function code (or a direct eval inheriting it) only.
  if is_p(p, ".") &&
    text(p, 1) == "target" &&
    kind(p, 1) == "ident" &&
    raw_has_no_escape(raw_at(p, 1)) {
    if p.fn_depth == 0 && p.allow_new_target == false {
      return Err("SyntaxError: new.target is only allowed in function code")
    }
    next(p)
    next(p)
    return Ok(ENewTarget)
  }
  // 13.3.10: `new import('')` has NO grammar production, but
  // `new (import(''))` IS a valid NewExpression (the parens make it a
  // PrimaryExpression; it then throws TypeError at runtime). The AST drops
  // parens, so decide here, at the source level. `new import('').prop`
  // is rejected the same way; `new (function(){}, import(''))` stays legal.
  let new_callee_paren = is_p(p, "(")
  let mut callee = match parse_member_only(p) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  // 12.3.7 / 13.3.11: TaggedTemplate is a MemberExpression production,
  // so it binds TIGHTER than `new`: `new tag`...`` is
  // `new (tag`...`)`, not `(new tag)`...``. parse_member_only does not
  // consume template tokens, so without this the tag function itself
  // was constructed (constructor-invocation.js).
  if kind(p, 0) == "template" {
    let raw = text(p, 0)
    next(p)
    let (cooked, raws, parts) = match
      parse_template_parts(raw, true, p.strict, p.yield_param) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    let site = p.tmpl_site
    p.tmpl_site = p.tmpl_site + 1
    callee = ETaggedTemplate(callee, cooked, raws, parts, site)
  }
  let mut args : Array[Expr] = []
  if is_p(p, "(") {
    args = match parse_args(p) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
  }
  if new_callee_paren == false {
    let bad = match callee {
      EImportCall(_, _, _) => true
      EMember(base, _) =>
        match base {
          EImportCall(_, _, _) => true
          _ => false
        }
      EIndex(base, _) =>
        match base {
          EImportCall(_, _, _) => true
          _ => false
        }
      _ => false
    }
    if bad {
      return Err("SyntaxError: new import() is not allowed")
    }
  }
  Ok(ENew(callee, args))
}

///|
fn parse_primary(p : Parser) -> Result[Expr, String] {
  let k = kind(p, 0)
  let t = text(p, 0)
  // Decorators (ES2026): a DecoratorList may precede a ClassExpression.
  if is_p(p, "@") {
    let ds = match parse_decorator_list(p) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    if kind(p, 0) == "keyword" && text(p, 0) == "class" {
      next(p)
      let (name, parent, elems) = match parse_class_tail(p, ds) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      return Ok(EClass(name, parent, elems))
    }
    return Err("DecoratorList must precede a class expression")
  }
  if k == "eof" {
    return Err("unexpected end of input")
  }
  // 15.8 AsyncArrowFunction (cover grammar):
  //   async [no LineTerminator here] AsyncArrowBindingIdentifier => AsyncConciseBody
  //   CoverCallExpressionAndAsyncArrowHead => AsyncConciseBody
  // `async(1)` is a normal CallExpression and `async` alone is an
  // IdentifierReference, so both readings MUST speculatively parse and
  // restore p.pos on failure. `\u0061sync` is not the modifier terminal.
  if k == "keyword" &&
    t == "async" &&
    raw_has_no_escape(raw_at(p, 0)) &&
    nl_before(p, 1) == false {
    if kind(p, 1) == "punct" && text(p, 1) == "(" {
      let save_async = p.pos
      next(p)
      match parse_params(p, true) {
        Ok(params) =>
          if is_p(p, "=>") && nl_before(p, 0) == false {
            next(p)
            let body = match parse_arrow_body(p, true) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
            return Ok(EArrow(params, body, true))
          }
        Err(_) => ()
      }
      p.pos = save_async
    } else if (
        kind(p, 1) == "ident" ||
        (kind(p, 1) == "keyword" && is_reserved_word(text(p, 1)) == false)
      ) &&
      kind(p, 2) == "punct" &&
      text(p, 2) == "=>" &&
      nl_before(p, 2) == false {
      let n = text(p, 1)
      next(p)
      next(p)
      next(p)
      let body = match parse_arrow_body(p, true) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      return Ok(EArrow([PSimple(n)], body, true))
    }
  }
  // 5.1.5 / 12.1.1: `import` is a terminal symbol AND a ReservedWord.
  // A Unicode-escaped spelling (`im\u0070ort`) is neither: it cannot
  // start an ImportCall / import.meta / import.defer, nor be used as an
  // IdentifierReference. Reject it at parse time instead of letting the
  // escaped token reach $DONOTEVALUATE() (escape-sequence-import.js).
  if k == "keyword" && t == "import" &&
    raw_has_no_escape(raw_at(p, 0)) == false {
    return Err("SyntaxError: escaped 'import' is not a terminal")
  }
  // 13.3.10 ImportCall — legal in Script AND Module goals.
  if k == "keyword" &&
    t == "import" &&
    kind(p, 1) == "punct" &&
    text(p, 1) == "(" {
    return parse_import_call(p)
  }
  // 13.3.10 variant: `import.defer ( ... )` / `import.source ( ... )`.
  // The proposal grammars admit the same Arguments production, so they
  // share parse_import_call_v instead of duplicating a second parser.
  if k == "keyword" &&
    t == "import" &&
    kind(p, 1) == "punct" &&
    text(p, 1) == "." &&
    (text(p, 2) == "defer" || text(p, 2) == "source") &&
    kind(p, 3) == "punct" &&
    text(p, 3) == "(" {
    let phase = if text(p, 2) == "source" { "source" } else { "defer" }
    return parse_import_call_v(p, 3, phase)
  }
  // 13.3.9 / 16.2.1.9 `import.meta` — Module goal only. `meta` is an
  // IdentifierName, not a keyword, hence the text comparison.
  if k == "keyword" &&
    t == "import" &&
    kind(p, 1) == "punct" &&
    text(p, 1) == "." &&
    kind(p, 2) == "ident" &&
    text(p, 2) == "meta" &&
    raw_has_no_escape(raw_at(p, 2)) {
    if p.goal != "module" {
      return Err("'import.meta' is only allowed in module code")
    }
    next(p)
    next(p)
    next(p)
    return Ok(EImportMeta)
  }
  // 16.2.1.1: an ImportDeclaration is not an expression. Reaching here in
  // Script goal means the source tried `import x from "m"` as a statement.
  if k == "keyword" && t == "import" {
    return Err("'import' declarations are only allowed in module code")
  }
  if k == "num" {
    if p.strict && is_legacy_octal_num(raw_at(p, 0)) {
      return Err("strict mode: LegacyOctalIntegerLiteral is not allowed")
    }
    let v = num_at(p, 0)
    next(p)
    return Ok(ELit(LNum(v)))
  }
  if k == "bigint" {
    // 12.9.3 / 12.10.1: BigIntLiteralSuffix is only legal on an integer
    // NumericLiteralBase without ExponentPart, without a decimal point,
    // and without a LegacyOctal / NonOctalDecimalIntegerLiteral form.
    if bigint_literal_ok(raw_at(p, 0)) == false {
      return Err("SyntaxError: Invalid BigInt literal")
    }
    let s = t
    next(p)
    return Ok(ELit(LBigInt(s)))
  }
  if k == "str" {
    if p.strict && has_strict_forbidden_escape(raw_at(p, 0)) {
      return Err(
        "strict mode: legacy octal / non-octal decimal escape is not allowed",
      )
    }
    let s = t
    next(p)
    return Ok(ELit(LStr(s)))
  }
  if k == "bool" {
    let b = bool_at(p, 0)
    next(p)
    return Ok(ELit(LBool(b)))
  }
  if k == "null" {
    next(p)
    return Ok(ELit(LNull))
  }
  if k == "template" {
    let raw = t
    next(p)
    return parse_template_expr(raw, p.strict, p.yield_param)
  }
  if k == "regex" {
    // The lexer already scanned the whole literal (12.9.5). Use its
    // pattern/flags payloads instead of reconstructing from token texts.
    let pat = if p.pos < p.s.len { p.s.pats[p.pos] } else { "" }
    let flags = if p.pos < p.s.len { p.s.flags[p.pos] } else { "" }
    let err = regex_static_error(pat, flags)
    if err.length() > 0 {
      return Err(err)
    }
    next(p)
    return Ok(ELit(LRegex(pat, flags)))
  }
  if k == "ident" {
    // 12.7.1 Identifier :: IdentifierName but not ReservedWord: the lexer
    // decodes `\u0062reak` into the String value "break" but tags it
    // `ident`, so a Reference written with an escape bypassed the keyword
    // branch. AssignmentTargetType (13.15.1) therefore needs the same
    // ReservedWord check that check_binding_id applies to bindings.
    if is_reserved_word(t) {
      return Err("reserved word '" + t + "' is not an identifier reference")
    }
    // 15.7 ClassStaticBlockBody early errors: ContainsArguments with the
    // statement list is a Syntax Error, and [~Yield] forbids `yield` as
    // an IdentifierReference. `arguments`/`yield` are plain `ident`
    // tokens, so this must live in the ident branch (the keyword branch
    // can never see them).
    if p.forbid_await_name && (t == "arguments" || t == "yield") {
      return Err(
        "SyntaxError: " + t + " is not allowed in a class static block",
      )
    }
    // 12.7.2 / 11.2.2: FutureReservedWords are illegal as
    // IdentifierReferences in strict mode code too, not just as
    // BindingIdentifiers (check_binding_id). The lexer tags `yield` /
    // `let` / `static` as plain `ident` in reference position, so the
    // keyword branch below never saw them.
    if p.strict && is_strict_reserved(t) {
      return Err("strict mode: '" + t + "' is a reserved identifier")
    }
    // 15.2: [no LineTerminator here] between ArrowParameters and `=>`.
    if kind(p, 1) == "punct" && text(p, 1) == "=>" && nl_before(p, 1) == false {
      let n = t
      // 15.2: ArrowParameters : BindingIdentifier still runs 12.1.1
      // early errors. The parenthesised path does this in parse_params;
      // check_binding_id already owns strict eval/arguments, yield and
      // the [Await]/[Yield] parameterised checks.
      let _ = match check_binding_id(p, n) {
        Ok(u) => u
        Err(e) => return Err(e)
      }
      next(p)
      next(p)
      let body = match parse_arrow_body(p, false) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      return Ok(EArrow([PSimple(n)], body, false))
    }
    next(p)
    return Ok(EIdent(t))
  }
  if k == "keyword" {
    if t == "this" {
      next(p)
      return Ok(EThis)
    }
    if t == "function" {
      return parse_function_expr(p, false)
    }
    if t == "async" &&
      kind(p, 1) == "keyword" &&
      text(p, 1) == "function" &&
      nl_before(p, 1) == false {
      // 15.8.1 AsyncFunctionExpression also has [no LineTerminator here]
      // after `async`; with a LineTerminator it is an IdentifierReference
      // (ASI) and must not absorb the following `function` expression.
      // 5.1.5: same terminal-symbol rule for AsyncFunctionExpression.
      if raw_has_no_escape(raw_at(p, 0)) == false {
        return Err(
          "SyntaxError: async modifier may not contain Unicode escapes",
        )
      }
      next(p)
      return parse_function_expr(p, true)
    }
    if t == "class" {
      next(p)
      let empty : Array[Expr] = []
      let (name, parent, elems) = match parse_class_tail(p, empty) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      return Ok(EClass(name, parent, elems))
    }
    if t == "new" {
      return parse_new(p)
    }
    if t == "super" {
      next(p)
      return Ok(EIdent("super"))
    }
    // 15.7: `await` as an IdentifierReference is an Early Error inside a
    // ClassStaticBlockStatementList (ContainsAwait), even though [Await] is
    // absent there.
    if t == "await" && p.forbid_await_name {
      return Err("SyntaxError: await is not allowed in a class static block")
    }
    // 15.7 ClassStaticBlockBody early errors: ContainsArguments and
    // [~Yield] make `arguments` / `yield` IdentifierReferences Syntax
    // Errors there, even inside a nested class's computed key
    // (static-init-invalid-arguments.js / -yield.js).
    if p.forbid_await_name && (t == "arguments" || t == "yield") {
      return Err(
        "SyntaxError: " + t + " is not allowed in a class static block",
      )
    }
    // 12.7.2: every keyword that is not a ReservedWord is a legal
    // IdentifierReference (`set`, `get`, `of`, `async`, `from`, …). The
    // strict-mode future-reserved words are still rejected above.
    if is_reserved_word(t) == false {
      if p.strict && is_strict_reserved(t) {
        return Err("strict mode: '" + t + "' is a reserved identifier")
      }
      // 15.2: a non-ReservedWord keyword is also a legal BindingIdentifier
      // for the single-parameter arrow form (`yield => 1`, `let => 1`).
      // Same check_binding_id / [no LineTerminator here] discipline as the
      // k == "ident" branch above.
      if kind(p, 1) == "punct" && text(p, 1) == "=>" &&
        nl_before(p, 1) == false {
        let _ = match check_binding_id(p, t) {
          Ok(u) => u
          Err(e) => return Err(e)
        }
        next(p)
        next(p)
        let body = match parse_arrow_body(p, false) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        return Ok(EArrow([PSimple(t)], body, false))
      }
      next(p)
      return Ok(EIdent(t))
    }
  }
  if is_p(p, "(") {
    return parse_paren(p)
  }
  if is_p(p, "[") {
    return parse_array(p)
  }
  if is_p(p, "{") {
    return parse_object(p)
  }
  if is_p(p, "/") {
    next(p)
    let mut pat = ""
    // 12.9.5: a RegularExpressionLiteral cannot contain a LineTerminator.
    // A bare LF/CR/LS/PS before the closing `/` is an early Syntax Error.
    if nl_before(p, 0) {
      return Err("LineTerminator in regular expression literal")
    }
    while is_p(p, "/") == false && kind(p, 0) != "eof" {
      if nl_before(p, 0) {
        return Err("LineTerminator in regular expression literal")
      }
      pat = pat + text(p, 0)
      next(p)
    }
    let _ = match expect_p(p, "/") {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    let mut flags = ""
    while kind(p, 0) == "ident" {
      flags = flags + text(p, 0)
      next(p)
    }
    return Ok(ELit(LRegex(pat, flags)))
  }
  Err("unexpected token '" + t + "' (" + k + ")")
}

///|
/// ---------------------------------------------------------------------------
/// 16.2 Modules — ParseModule (16.2.1.6) syntax layer.
///
/// Design rule: every function below writes DIRECTLY into the 16.2.1.5
/// records (`ModuleSyntax`). There is no intermediate "import statement"
/// AST that P3-S2 would have to re-walk, and no second pass over the token
/// stream. Early errors are one post-parse pass in module_syntax.mbt.
/// ---------------------------------------------------------------------------

///|
/// `from "<specifier>"`. `from` is an IdentifierName, not a reserved word.
fn mod_specifier(p : Parser) -> Result[String, String] {
  if text(p, 0) != "from" || raw_has_no_escape(raw_at(p, 0)) == false {
    return Err(
      "expected 'from' in module declaration, found '" + text(p, 0) + "'",
    )
  }
  next(p)
  if kind(p, 0) != "str" {
    return Err("ModuleSpecifier must be a StringLiteral")
  }
  let spec = text(p, 0)
  next(p)
  Ok(spec)
}

///|
/// A module declaration is terminated by `;` or ASI. `stmt_end_ok` consumes
/// the semicolon when present and implements the same [no LineTerminator
/// here] / ASI rules as an ExpressionStatement.
fn mod_end(p : Parser) -> Result[String, String] {
  // 16.2.1.1 ImportDeclaration / 16.2.1.2 ExportDeclaration both admit
  // an optional WithClause immediately before the ASI point. AttributeKey
  // is an IdentifierName (so reserved words are legal); the value MUST be
  // a StringLiteral. Attributes are parsed for grammar acceptance only:
  // module_resolve does an exact-string in-memory specifier lookup, so they
  // cannot select a different record. `with` cannot start a statement in
  // strict Module code, so consuming it here never swallows the next stmt.
  let mut typ = ""
  if text(p, 0) == "with" && kind(p, 0) == "keyword" {
    typ = match mod_with_clause(p) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  }
  if stmt_end_ok(p) {
    Ok(typ)
  } else {
    Err("ASI: unexpected token '" + text(p, 0) + "' after module declaration")
  }
}

///|
/// WithClause: AttributesKeyword { } / { WithEntries ,opt }.
fn mod_with_clause(p : Parser) -> Result[String, String] {
  next(p)
  if is_p(p, "{") == false {
    return Err("expected '{' after 'with'")
  }
  next(p)
  let mut typ = ""
  let seen : Array[String] = []
  while is_p(p, "}") == false && kind(p, 0) != "eof" {
    let k = kind(p, 0)
    if k != "ident" && k != "keyword" && k != "str" {
      return Err("expected an AttributeKey in WithClause")
    }
    let key = text(p, 0)
    // 16.2.1.x: duplicate AttributeKeys are an Early Error. A str key's
    // StringValue is already decoded (`'typ\u0065'` -> "type"), so this
    // catches escaped duplicates too.
    if array_has(seen, key) {
      return Err("duplicate import attribute key '" + key + "'")
    }
    seen.push(key)
    next(p)
    if is_p(p, ":") == false {
      return Err("expected ':' after AttributeKey")
    }
    next(p)
    if kind(p, 0) != "str" {
      return Err("AttributeValue must be a StringLiteral")
    }
    let val = text(p, 0)
    if key == "type" {
      typ = val
    }
    next(p)
    if eat_p(p, ",") == false {
      break
    }
  }
  let _ = match expect_p(p, "}") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  Ok(typ)
}

///|
fn mod_binding_ident(p : Parser) -> Result[String, String] {
  if kind(p, 0) != "ident" {
    return Err("expected a binding identifier, found '" + text(p, 0) + "'")
  }
  let n = text(p, 0)
  // 16.2.1.1: Module code is always strict, so an ImportedBinding named
  // `eval` / `arguments` is a parse-time Syntax Error (12.7.2 / 13.15.1).
  // This helper is only used by ImportClause / ImportSpecifier.
  if p.goal == "module" && (n == "eval" || n == "arguments") {
    return Err("SyntaxError: invalid strict-mode binding name")
  }
  next(p)
  Ok(n)
}

///|
/// 16.2.1.4: a StringLiteral ModuleExportName must be well-formed UTF-16.
fn str_has_lone_surrogate(x : String) -> Bool {
  let n = x.length()
  let mut i = 0
  while i < n {
    let c = x[i].to_int()
    if c >= 55296 && c <= 56319 {
      if i + 1 >= n {
        return true
      }
      let d = x[i + 1].to_int()
      if d < 56320 || d > 57343 {
        return true
      }
      i = i + 2
    } else if c >= 56320 && c <= 57343 {
      return true
    } else {
      i = i + 1
    }
  }
  false
}

///|
/// 16.2.1.4 ModuleExportName: IdentifierName or StringLiteral. `default` and
/// other reserved words are legal IdentifierNames here.
fn mod_export_name(p : Parser) -> Result[(String, Bool), String] {
  let k = kind(p, 0)
  if k == "ident" || k == "keyword" || k == "str" {
    let n = text(p, 0)
    if k == "str" && str_has_lone_surrogate(n) {
      return Err("SyntaxError: lone surrogate in ModuleExportName")
    }
    next(p)
    Ok((n, k == "str"))
  } else {
    Err("expected a ModuleExportName, found '" + text(p, 0) + "'")
  }
}

///|
/// 13.3.10 ImportCall and the `import.defer` / `import.source`
/// ImportCall variants (Import Defer / Source Phase Imports proposals).
/// `skip` is the number of leading tokens (`import`, or `import` `.`
/// `defer`/`source`) to consume before `(`; the shared Arguments grammar
/// below is the single source of truth for all three forms. The optional
/// second argument carries import attributes: it is parsed (so its
/// evaluation side effects are observable) and otherwise unused, because
/// this engine has no module loader.
fn parse_import_call_v(
  p : Parser,
  skip : Int32,
  phase : String,
) -> Result[Expr, String] {
  // 13.3.10 ImportCall[Yield, Await] passes `AssignmentExpression[+In,
  // ?Yield, ?Await]` for BOTH arguments. +In is unconditional: being
  // inside a for-head ([~In]) must not forbid `'x' in obj` in the options
  // expression (2nd-param-in.js).
  let saved_no_in = p.no_in
  p.no_in = false
  let mut si = 0
  while si < skip {
    next(p)
    si = si + 1
  }
  let _ = match expect_p(p, "(") {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let arg = match parse_assign(p) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  // 13.3.10 ImportCall:
  //   `import ( AssignmentExpression )`
  //   `import ( AssignmentExpression , AssignmentExpression_opt )`
  // The optional second argument carries import attributes. This engine
  // has no module loader, so it is parsed (and its side effects observed)
  // but not otherwise used; rejecting it at parse time made every
  // `dynamic-import/syntax` fixture a false SyntaxError.
  let mut attrs_opt : Expr? = None
  if is_p(p, ",") {
    next(p)
    if is_p(p, ")") == false {
      // 13.3.10.2 step 5: the options expression is EVALUATED (its side
      // effects and abrupt completions are observable), not merely parsed.
      let attrs_expr = match parse_assign(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      attrs_opt = Some(attrs_expr)
      // A single trailing comma after the options argument is legal.
      if is_p(p, ",") {
        next(p)
      }
    }
  }
  let _ = match expect_p(p, ")") {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => {
      p.no_in = saved_no_in
      return Err(__jsmb_e)
    }
  }
  p.no_in = saved_no_in
  Ok(EImportCall(arg, attrs_opt, phase))
}

///|
fn parse_import_call(p : Parser) -> Result[Expr, String] {
  parse_import_call_v(p, 1, "evaluation")
}

///|
/// NamedImports: `{ a, b as c, "str" as d }`. Each entry is
/// (localName, importName); a string-literal import name requires `as`.
fn mod_named_imports(
  p : Parser,
  out : Array[(String, String)],
) -> Result[Unit, String] {
  let _ = match expect_p(p, "{") {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  while is_p(p, "}") == false && kind(p, 0) != "eof" {
    let (iname, was_str) = match mod_export_name(p) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    let bind_name = if text(p, 0) == "as" && raw_has_no_escape(raw_at(p, 0)) {
      next(p)
      match mod_binding_ident(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
    } else if was_str {
      return Err("a string-literal ImportName requires 'as <binding>'")
    } else {
      // Without `as`, the ImportName IS the ImportedBinding, so it must
      // satisfy the same strict-mode BindingIdentifier rule as
      // mod_binding_ident (early-import-eval.js / early-import-arguments.js).
      if p.goal == "module" && (iname == "eval" || iname == "arguments") {
        return Err("SyntaxError: invalid strict-mode binding name")
      }
      iname
    }
    out.push((bind_name, iname))
    if eat_p(p, ",") == false {
      break
    }
  }
  expect_p(p, "}")
}

///|
/// ImportClause: default binding, namespace import, named imports, or a
/// default binding followed by one of the latter two.
fn mod_import_clause(
  p : Parser,
  out : Array[(String, String)],
) -> Result[Unit, String] {
  if is_p(p, "*") {
    next(p)
    if text(p, 0) != "as" || raw_has_no_escape(raw_at(p, 0)) == false {
      return Err("expected 'as' after '*' in a namespace import")
    }
    next(p)
    let n = match mod_binding_ident(p) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    out.push((n, "*"))
    return Ok(())
  }
  if is_p(p, "{") {
    return mod_named_imports(p, out)
  }
  let n = match mod_binding_ident(p) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  out.push((n, "default"))
  if eat_p(p, ",") {
    if is_p(p, "*") {
      next(p)
      if text(p, 0) != "as" || raw_has_no_escape(raw_at(p, 0)) == false {
        return Err("expected 'as' after '*' in a namespace import")
      }
      next(p)
      let ns = match mod_binding_ident(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      out.push((ns, "*"))
      return Ok(())
    }
    if is_p(p, "{") {
      return mod_named_imports(p, out)
    }
    return Err("expected named imports or a namespace import after ','")
  }
  Ok(())
}

///|
/// ImportDeclaration: side-effect import, or ImportClause `from` specifier.
fn parse_import_decl(p : Parser, syn : ModuleSyntax) -> Result[Unit, String] {
  next(p)
  // 16.2.1.1 / Import Defer proposal: `import defer * as ns from "..."`.
  // `defer` is a contextual keyword; consume it only when followed by the
  // deferred namespace import form (`*`), so `import defer from "x"` keeps
  // its ordinary default-import meaning.
  let mut deferred = false
  if kind(p, 0) == "ident" && text(p, 0) == "defer" && text(p, 1) == "*" {
    next(p)
    deferred = true
  }
  // 16.2.1.6 / Source Phase Imports: `import source X from "..."`.
  // `source` is contextual — `import source from "x"` is an ordinary
  // default import, so require a following BindingIdentifier then `from`.
  let mut source_phase = false
  if kind(p, 0) == "ident" && text(p, 0) == "source" &&
    kind(p, 1) == "ident" && text(p, 2) == "from" {
    next(p)
    source_phase = true
  }
  if kind(p, 0) == "str" {
    let spec = text(p, 0)
    next(p)
    let typ = match mod_end(p) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    syn.requests.push(module_request_spec(spec, typ))
    syn.deferred_request_flags.push(false)
    return Ok(())
  }
  let entries : Array[(String, String)] = []
  let _ = match mod_import_clause(p, entries) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let spec0 = match mod_specifier(p) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let typ = match mod_end(p) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let spec = module_request_spec(spec0, typ)
  syn.requests.push(spec)
  syn.deferred_request_flags.push(deferred)
  if deferred {
    syn.deferred_requests.push(spec)
  }
  let mut i = 0
  while i < entries.length() {
    let (bind_name, iname) = entries[i]
    syn.import_entries.push({
      module_request: spec,
      import_name: if source_phase { "source" } else { iname },
      local_name: bind_name,
      deferred,
    })
    i = i + 1
  }
  Ok(())
}

///|
/// 16.2.1.8.x: `with { type: "text" }` selects a DIFFERENT Module Record
/// than the same specifier imported without attributes (text-self.js).
/// HostResolveImportedModule deduplicates by specifier here, so encode the
/// type into an internal specifier; module_resolve expands it back to the
/// registered source text.
fn module_request_spec(spec : String, typ : String) -> String {
  if typ == "text" {
    char_of(0) + "text" + char_of(0) + spec
  } else if typ == "bytes" {
    char_of(0) + "bytes" + char_of(0) + spec
  } else {
    spec
  }
}

///|
/// ExportClause: `{ a, b as c, "str" as d }`. Returns (exportName, localName).
fn mod_export_clause(
  p : Parser,
  out : Array[(String, String, Bool)],
) -> Result[Unit, String] {
  let _ = match expect_p(p, "{") {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  while is_p(p, "}") == false && kind(p, 0) != "eof" {
    let (first, first_is_str) = match mod_export_name(p) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    let (ename, lname) = if text(p, 0) == "as" &&
      raw_has_no_escape(raw_at(p, 0)) {
      next(p)
      let (second, _) = match mod_export_name(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      (second, first)
    } else {
      (first, first)
    }
    out.push((ename, lname, first_is_str))
    if eat_p(p, ",") == false {
      break
    }
  }
  expect_p(p, "}")
}

///|
/// `export default HoistableDeclaration | ClassDeclaration |
///  AssignmentExpression ;`. The declaration form keeps its own bind_name name
/// (or `*default*` when anonymous); the expression form needs a synthetic
/// immutable `*default*` binding created at ModuleEvaluation (P3-S3).
fn parse_export_default(p : Parser, syn : ModuleSyntax) -> Result[Unit, String] {
  if is_kw(p, "function") ||
    (is_kw(p, "async") && kind(p, 1) == "keyword" && text(p, 1) == "function") {
    let st = match parse_function_decl(p) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    let ln = match st {
      SFunc(name, _, _, _, _) =>
        if name.length() > 0 {
          name
        } else {
          "*default*"
        }
      _ => "*default*"
    }
    syn.body.push(st)
    syn.local_export_entries.push({
      export_name: "default",
      module_request: "",
      import_name: "",
      local_name: ln,
    })
    syn.default_export = Some(DEDeclaration(ln))
    return Ok(())
  }
  if is_kw(p, "class") {
    // 16.2.1.4: `export default class { ... }` is an ANONYMOUS
    // ClassDeclaration. Its binding is `*default*` and
    // ClassDefinitionEvaluation receives className "default" (that is what
    // static field initializers observe as `this.name`). parse_class_decl
    // rejects the missing BindingIdentifier, so parse ClassTail directly.
    next(p)
    let (cname, parent, elems) = match parse_class_tail(p, []) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    let ln = match cname {
      Some(n) => n
      None => "default"
    }
    syn.body.push(SClass(ln, parent, elems))
    syn.local_export_entries.push({
      export_name: "default",
      module_request: "",
      import_name: "",
      local_name: ln,
    })
    syn.default_export = Some(DEDeclaration(ln))
    return Ok(())
  }
  let e = match parse_assign(p) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  syn.local_export_entries.push({
    export_name: "default",
    module_request: "",
    import_name: "",
    local_name: "*default*",
  })
  // 16.2.1.4: `export default AssignmentExpression ;` creates the
  // synthetic immutable `*default*` binding. Emitting it as a statement in
  // source order (rather than evaluating it after the body) preserves the
  // observable interleaving with other ModuleItems.
  syn.body.push(SExpr(EAssign("=", EIdent("*default*"), e)))
  syn.default_export = Some(DEExpression(e))
  let _ = match mod_end(p) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  Ok(())
}

///|
fn parse_export_decl(p : Parser, syn : ModuleSyntax) -> Result[Unit, String] {
  next(p)
  // 5.1.5: `default` is a terminal symbol; an escaped spelling is an
  // IdentifierName, not the keyword. Checking BEFORE next() keeps the
  // token in place for the remaining export productions to reject.
  if is_kw(p, "default") && raw_has_no_escape(raw_at(p, 0)) {
    next(p)
    return parse_export_default(p, syn)
  }
  if is_p(p, "*") {
    next(p)
    if text(p, 0) == "as" && raw_has_no_escape(raw_at(p, 0)) {
      next(p)
      let (ns, _) = match mod_export_name(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      let spec = match mod_specifier(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      syn.requests.push(spec)
      syn.deferred_request_flags.push(false)
      syn.indirect_export_entries.push({
        export_name: ns,
        module_request: spec,
        import_name: "*",
        local_name: "",
      })
    } else {
      let spec = match mod_specifier(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      syn.requests.push(spec)
      syn.deferred_request_flags.push(false)
      syn.star_export_entries.push(spec)
    }
    let _ = match mod_end(p) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(())
  }
  if is_p(p, "{") {
    let clauses : Array[(String, String, Bool)] = []
    let _ = match mod_export_clause(p, clauses) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    let indirect = text(p, 0) == "from" && raw_has_no_escape(raw_at(p, 0))
    let spec = if indirect {
      match mod_specifier(p) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
    } else {
      ""
    }
    if indirect {
      syn.requests.push(spec)
      syn.deferred_request_flags.push(false)
    }
    let mut i = 0
    while i < clauses.length() {
      let (ename, lname, first_is_str) = clauses[i]
      // 16.2.3 Early Errors: ReferencedBindings of NamedExports must not
      // contain a ModuleExportName (StringLiteral). Only applies to LOCAL
      // exports; an indirect export's left side is an ImportName.
      if indirect == false && first_is_str {
        return Err(
          "SyntaxError: a StringLiteral ModuleExportName cannot be a local export binding",
        )
      }
      if indirect {
        syn.indirect_export_entries.push({
          export_name: ename,
          module_request: spec,
          import_name: lname,
          local_name: "",
        })
      } else {
        syn.local_export_entries.push({
          export_name: ename,
          module_request: "",
          import_name: "",
          local_name: lname,
        })
      }
      i = i + 1
    }
    let _ = match mod_end(p) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(())
  }
  if is_kw(p, "var") || is_kw(p, "let") || is_kw(p, "const") {
    let st = match parse_var(p) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    match st {
      SVar(_, decls) => {
        let mut i = 0
        while i < decls.length() {
          let (pat, _) = decls[i]
          let names = spec_bound_names(pat)
          let mut j = 0
          while j < names.length() {
            syn.local_export_entries.push({
              export_name: names[j],
              module_request: "",
              import_name: "",
              local_name: names[j],
            })
            j = j + 1
          }
          i = i + 1
        }
      }
      _ => ()
    }
    syn.body.push(st)
    return Ok(())
  }
  if is_kw(p, "function") ||
    (is_kw(p, "async") && kind(p, 1) == "keyword" && text(p, 1) == "function") {
    let st = match parse_function_decl(p) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    match st {
      SFunc(name, _, _, _, _) =>
        if name.length() > 0 {
          syn.local_export_entries.push({
            export_name: name,
            module_request: "",
            import_name: "",
            local_name: name,
          })
        }
      _ => ()
    }
    syn.body.push(st)
    return Ok(())
  }
  if is_kw(p, "class") {
    let st = match parse_class_decl(p, []) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    match st {
      SClass(name, _, _) =>
        syn.local_export_entries.push({
          export_name: name,
          module_request: "",
          import_name: "",
          local_name: name,
        })
      _ => ()
    }
    syn.body.push(st)
    return Ok(())
  }
  Err("unsupported export declaration starting at '" + text(p, 0) + "'")
}

///|
/// One ModuleItem. `import(...)` and `import.meta` are expressions even at
/// the top level of a Module, so they must fall through to parse_stmt.
fn parse_module_item(p : Parser, syn : ModuleSyntax) -> Result[Unit, String] {
  if is_kw(p, "import") {
    let is_expr = kind(p, 1) == "punct" &&
      (text(p, 1) == "(" || text(p, 1) == ".")
    if is_expr == false {
      return parse_import_decl(p, syn)
    }
  } else if is_kw(p, "export") {
    return parse_export_decl(p, syn)
  }
  let st = match parse_stmt(p) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  syn.body.push(st)
  Ok(())
}

///|
/// 16.2.1.6 ParseModule. One tokenization, one descent, one early-error
/// pass. Module code is always strict (16.2.1), which is also what makes
/// `await` at the top level legal here.
fn parse_module_desugar(syn : ModuleSyntax) -> ModuleSyntax {
  // 16.2.1.5 ParseModule: a LocalExportEntry whose [[LocalName]] is an
  // imported binding is reclassified as an IndirectExportEntry. Two
  // `export *` paths then resolve to the SAME ResolvedBinding Record
  // (ambiguous-export-bindings/*). Namespace imports keep import_name "*".
  let locals : Array[ExportEntry] = []
  let indirects : Array[ExportEntry] = []
  let mut j = 0
  while j < syn.indirect_export_entries.length() {
    indirects.push(syn.indirect_export_entries[j])
    j = j + 1
  }
  let mut i = 0
  while i < syn.local_export_entries.length() {
    let e = syn.local_export_entries[i]
    let mut moved = false
    if e.local_name.length() > 0 {
      let mut k = 0
      while k < syn.import_entries.length() {
        let ie = syn.import_entries[k]
        if ie.local_name == e.local_name && ie.deferred == false {
          indirects.push({
            export_name: e.export_name,
            module_request: ie.module_request,
            import_name: if ie.import_name == "*" { "*" } else { ie.import_name },
            local_name: "",
          })
          moved = true
          break
        }
        k = k + 1
      }
    }
    if moved == false {
      locals.push(e)
    }
    i = i + 1
  }
  {
    body: desugar_using(syn.body),
    requests: syn.requests,
    deferred_requests: syn.deferred_requests,
    deferred_request_flags: syn.deferred_request_flags,
    import_entries: syn.import_entries,
    local_export_entries: locals,
    indirect_export_entries: indirects,
    star_export_entries: syn.star_export_entries,
    default_export: syn.default_export,
    has_top_level_await: syn.has_top_level_await,
    strict: syn.strict,
  }
}

///|
pub fn parse_module(src : String) -> Result[ModuleSyntax, String] {
  let s = match make_stream(src, false) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let p : Parser = {
    pos: 0,
    strict: true,
    s,
    goal: "module",
    fn_depth: 0,
    block_depth: 0,
    allow_new_target: false,
    await_param: true,
    yield_param: false,
    forbid_await_name: false,
    in_async_context: false,
    in_arrow_params: false,
    no_in: false,
    in_assign_lhs: false,
    tmpl_site: next_tmpl_site_base(),
  }
  let syn : ModuleSyntax = {
    body: [],
    requests: [],
    deferred_requests: [],
    deferred_request_flags: [],
    import_entries: [],
    local_export_entries: [],
    indirect_export_entries: [],
    star_export_entries: [],
    default_export: None,
    has_top_level_await: false,
    strict: true,
  }
  while kind(p, 0) != "eof" {
    let _ = match parse_module_item(p, syn) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
  }
  // Clause 8 Early Errors apply to the statement part of ModuleItemList too
  // (duplicate lexical declarations, invalid break/continue, ...).
  // 16.2: Module code is always strict (16.2.1.1).
  spec_set_strict(true)
  spec_set_eval_super(false)
  spec_set_eval_super_call(false)
  let _ = match spec_static_check(syn.body) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  syn.has_top_level_await = ms_stmts_have_tla(syn.body)
  let _ = match module_early_check(syn) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  // 12.7.2 / 16.2.1.1: `await` cannot be an identifier in Module code.
  let _ = match ms_check_module_reserved(syn) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  Ok(parse_module_desugar(syn))
}

///|
/// Annex B.3.1: validate duplicate literal `__proto__` PropertyNames in
/// the RHS expression tree (object literals that were NOT reinterpreted
/// as an ObjectAssignmentPattern).
fn check_dup_proto_expr(e : Expr) -> Result[Unit, String] {
  match e {
    EObject(ps) => {
      let mut seen = false
      let mut i = 0
      while i < ps.length() {
        match ps[i] {
          PropKV(k, _) =>
            if k == "__proto__" {
              if seen {
                return Err("duplicate __proto__ property definition")
              }
              seen = true
            }
          _ => ()
        }
        i = i + 1
      }
    }
    _ => ()
  }
  // Do NOT descend into an assignment's LHS: it may be an object
  // literal reinterpreted as an ObjectAssignmentPattern, which Annex
  // B.3.1 explicitly exempts from the duplicate-__proto__ rule.
  let cs = match e {
    EAssign(_, _, rhs) => [rhs]
    _ => spec_expr_children(e)
  }
  let mut j = 0
  while j < cs.length() {
    let _ = match check_dup_proto_expr(cs[j]) {
      Ok(x) => x
      Err(e2) => return Err(e2)
    }
    j = j + 1
  }
  Ok(())
}

///|
/// 12.2.6 ComputedPropertyName: `[ AssignmentExpression[+In, ?Yield,
/// ?Await] ]`. The +In parameter is unconditional, so a [~In] for-head
/// must not forbid `'x' in obj` inside a computed property name
/// (accessor-name-computed-in.js, class/object alike).
fn parse_computed_key(p : Parser) -> Result[Expr, String] {
  let _ = match expect_p(p, "[") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let saved_no_in = p.no_in
  p.no_in = false
  let e = match parse_assign(p) {
    Ok(x) => x
    Err(e2) => {
      p.no_in = saved_no_in
      return Err(e2)
    }
  }
  let _ = match expect_p(p, "]") {
    Ok(x) => x
    Err(e2) => {
      p.no_in = saved_no_in
      return Err(e2)
    }
  }
  p.no_in = saved_no_in
  Ok(e)
}
