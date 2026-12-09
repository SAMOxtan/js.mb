/// 22.2 RegExp tests (ECMA-262 17th ed.). JS-level behaviour is exercised
/// through `ev` (core_wbtest.mbt); the engine/contract surfaces are tested
/// directly. Test names use the `ch22r(...)` prefix.
///
/// NOTE: regex *literals* reconstruct their pattern through parser.mbt
/// (read-only): the lexer has no `\` punctuation and numeric tokens lose
/// their text, so literal patterns here are digit- and backslash-free; escape
/// and flag behaviour goes through `new RegExp(p, f)`.

///|
/// Direct engine probe: returns `text@start` plus one entry per capture group
/// (`-` = unmatched), or "null" when there is no match.
fn ch22r_t_exec(
  pattern : String,
  flags : String,
  s : String,
  from : Int32,
  sticky : Bool,
) -> String {
  let prog = match ch22r_compile_prog(pattern, flags) {
    Ok(v) => v
    Err(e) => return "ERR:" + e
  }
  let out : Array[Int32] = []
  let out_caps : Array[Int32] = []
  if ch22r_exec_prog(prog, s, from, sticky, out, out_caps) == false {
    return "null"
  }
  let mut res = slice_str(s, out[0], out[1]) + "@" + out[0].to_string()
  let mut g = 0
  while g < prog.ngroup {
    let cs = out_caps[2 * g]
    let ce = out_caps[2 * g + 1]
    if cs < 0 || ce < 0 {
      res = res + " -"
    } else {
      res = res + " " + slice_str(s, cs, ce)
    }
    g = g + 1
  }
  res
}

///|
/// 22.2.3.3 RegExp.prototype.exec: match array shape.
test "ch22r(literal): exec reports whole match, index and input" {
  assert_eq(
    ev("var m = /ab+c/.exec('xabbbcy'); m[0] + ' ' + m.index + ' ' + m.input"),
    "abbbc 1 xabbbcy",
  )
}

///|
test "ch22r(literal): no match is null" {
  assert_eq(ev("/zz/.exec('abc') === null"), "true")
}

///|
/// 22.2.2.1 greedy quantifiers prefer the longest repetition.
test "ch22r(greedy): a+ takes as many as possible" {
  assert_eq(ev("/a+/.exec('baaa')[0]"), "aaa")
}

///|
/// 22.2.2.1 the `?` suffix makes a quantifier lazy.
test "ch22r(lazy): a+? stops at the first match" {
  assert_eq(ev("/a+?/.exec('baaa')[0]"), "a")
}

///|
/// 22.2.2.3 AtomQuantifier {n} / {n,} / {n,m}.
test "ch22r(quantifier): braced min max greedy and lazy" {
  assert_eq(ev("new RegExp('a{2,3}').exec('aaaa')[0]"), "aaa")
  assert_eq(ev("new RegExp('a{2,3}?').exec('aaaa')[0]"), "aa")
  assert_eq(ev("new RegExp('a{3}').exec('aaaa')[0]"), "aaa")
  assert_eq(ev("new RegExp('a{2,}').exec('baaaaa')[0]"), "aaaaa")
}

///|
test "ch22r(quantifier): ? makes an atom optional" {
  assert_eq(ev("/colou?r/.test('color')"), "true")
  assert_eq(ev("/colou?r/.test('colour')"), "true")
}

///|
/// 22.2.2.2 capturing groups populate the exec array; unmatched = undefined.
test "ch22r(group): captures and unmatched group undefined" {
  assert_eq(
    ev(
      "var m = /(a)(b)?c/.exec('ac'); m[0] + ' ' + m[1] + ' ' + (m[2] === undefined)",
    ),
    "ac a true",
  )
}

///|
/// 22.2.2.2 (?:… ) does not allocate a capture slot.
test "ch22r(group): non-capturing group leaves slots empty" {
  assert_eq(
    ev("var m = /(?:ab)+/.exec('abab'); m[0] + ' ' + (m[1] === undefined)"),
    "abab true",
  )
}

///|
test "ch22r(group): nested groups keep the last iteration" {
  assert_eq(
    ev(
      "var m = /((a)(b))+/.exec('abab'); m[0] + ' ' + m[1] + ' ' + m[2] + ' ' + m[3]",
    ),
    "abab ab a b",
  )
}

///|
/// 22.2.2.1 alternation is ordered: the left alternative is preferred.
test "ch22r(alternation): alternatives are tried left to right" {
  assert_eq(ev("/a|ab/.exec('ab')[0]"), "a")
  assert_eq(ev("/ab|a/.exec('ab')[0]"), "ab")
}

///|
/// 22.2.2.4 Assertion ^ $ without the `m` flag.
test "ch22r(anchor): caret and dollar anchor the whole input" {
  assert_eq(ev("/^b/.test('ab')"), "false")
  assert_eq(ev("/^b/.test('ba')"), "true")
  assert_eq(ev("/a$/.test('ab')"), "false")
  assert_eq(ev("/a$/.test('ba')"), "true")
}

///|
/// 22.2.3.13 get RegExp.prototype.multiline: `m` lets ^/$ match line breaks.
test "ch22r(anchor): m flag makes anchors match after line breaks" {
  assert_eq(ev("new RegExp('^b','m').test('a\\nb')"), "true")
  assert_eq(ev("new RegExp('^b').test('a\\nb')"), "false")
  assert_eq(ev("new RegExp('a$','m').test('a\\nb')"), "true")
}

///|
/// 22.2.3.16 get RegExp.prototype.dotAll: `s` lets `.` match line terminators.
test "ch22r(dot): dot excludes line terminators unless s flag" {
  assert_eq(ev("/a.b/.test('axb')"), "true")
  assert_eq(ev("/a.b/.test('a\\nb')"), "false")
  assert_eq(ev("new RegExp('a.b','s').test('a\\nb')"), "true")
}

///|
/// 22.2.3.7 get RegExp.prototype.ignoreCase.
test "ch22r(ignoreCase): i flag folds literals and classes" {
  assert_eq(ev("new RegExp('abc','i').test('ABC')"), "true")
  assert_eq(ev("new RegExp('abc').test('ABC')"), "false")
  assert_eq(ev("new RegExp('[a-z]+','i').exec('ABC')[0]"), "ABC")
}

///|
/// 22.2.1.3 CharacterRange and CharacterClass negation.
test "ch22r(class): ranges negation and literal dashes" {
  assert_eq(ev("/[a-c]+/.exec('abcde')[0]"), "abc")
  assert_eq(ev("/[^a-z]+/.exec('ab12cd')[0]"), "12")
  assert_eq(ev("/[a-]+/.exec('x--y')[0]"), "--")
}

///|
/// 22.2.1.3 CharacterClassEscape \d \D \w \W \s \S.
test "ch22r(escape): class escapes and negations" {
  assert_eq(ev("new RegExp('\\\\d+').exec('ab123')[0]"), "123")
  assert_eq(ev("new RegExp('\\\\D+').exec('12ab34')[0]"), "ab")
  assert_eq(ev("new RegExp('\\\\w+').exec('!!ab_1')[0]"), "ab_1")
  assert_eq(ev("new RegExp('\\\\W+').exec('ab!!cd')[0]"), "!!")
  assert_eq(ev("new RegExp('\\\\s+').exec('a  b')[0]"), "  ")
}

///|
/// 22.2.1.7 ControlEscape and \xHH / \uHHHH / \u{H…} / \0.
test "ch22r(escape): control hex unicode and nul" {
  assert_eq(ev("new RegExp('a\\\\nb').test('a\\nb')"), "true")
  assert_eq(ev("new RegExp('a\\\\tb').test('a\\tb')"), "true")
  assert_eq(ev("new RegExp('a\\\\rb').test('a\\rb')"), "true")
  assert_eq(ev("new RegExp('a\\\\vb').test('a\\vb')"), "true")
  assert_eq(ev("new RegExp('\\\\x41').test('A')"), "true")
  assert_eq(ev("new RegExp('\\\\u0041').test('A')"), "true")
  assert_eq(ev("new RegExp('\\\\0').test('a\\0b')"), "true")
}

///|
/// 22.2.2.4 WordBoundary / NonWordBoundary \b \B.
test "ch22r(boundary): word boundary assertions" {
  assert_eq(ev("new RegExp('\\\\bcat\\\\b').test('a cat!')"), "true")
  assert_eq(ev("new RegExp('\\\\bcat\\\\b').test('cats')"), "false")
  assert_eq(ev("new RegExp('\\\\Bcat').test('scat')"), "true")
}

///|
/// 22.2.2.5 Assertion (?=… ) (?!… ).
test "ch22r(lookahead): positive and negative lookahead" {
  assert_eq(ev("/a(?=b)/.exec('ab')[0]"), "a")
  assert_eq(ev("/a(?=b)/.exec('ac') === null"), "true")
  assert_eq(ev("/a(?!b)/.exec('ac')[0]"), "a")
  assert_eq(ev("/a(?!b)/.exec('ab') === null"), "true")
  assert_eq(ev("/(?=(a))a/.exec('a')[1]"), "a")
}

///|
test "ch22r(lookbehind): positive and negative lookbehind" {
  assert_eq(ev("new RegExp('(?<=a)b').exec('ab')[0]"), "b")
  assert_eq(ev("new RegExp('(?<=a)b').exec('xb') === null"), "true")
  assert_eq(ev("new RegExp('(?<!a)b').exec('xb')[0]"), "b")
}

///|
/// 22.2.2.9 Backreference: `\1` repeats the capture; unset matches empty.
test "ch22r(backref): backreferences replay capture groups" {
  assert_eq(ev("new RegExp('(a)\\\\1').exec('aa')[0]"), "aa")
  assert_eq(ev("new RegExp('(a)(b)\\\\2\\\\1').exec('abba')[0]"), "abba")
  assert_eq(ev("new RegExp('(a)\\\\1','i').test('aA')"), "true")
}

///|
/// 22.2.5.2 lastIndex is advanced by g/y exec and reset to 0 on failure.
test "ch22r(lastIndex): g exec advances and resets lastIndex" {
  assert_eq(ev("var r = new RegExp('a','g'); r.exec('ba'); r.lastIndex"), "2")
  assert_eq(
    ev("var r = new RegExp('a','g'); r.exec('baa'); r.exec('baa').index"),
    "2",
  )
  assert_eq(
    ev("var r = new RegExp('a','g'); r.exec('ba'); r.exec('ba'); r.lastIndex"),
    "0",
  )
}

///|
/// 22.2.3.3: without g/y lastIndex is neither consulted nor updated.
test "ch22r(lastIndex): non-global exec ignores lastIndex" {
  assert_eq(
    ev("var r = new RegExp('a'); r.lastIndex = 3; r.exec('ba').index"),
    "1",
  )
  assert_eq(
    ev("var r = new RegExp('a'); r.lastIndex = 3; r.exec('ba'); r.lastIndex"),
    "3",
  )
}

///|
/// 22.2.3.15 get RegExp.prototype.sticky: `y` anchors at lastIndex only.
test "ch22r(sticky): y flag matches exactly at lastIndex" {
  assert_eq(
    ev("var r = new RegExp('a','y'); r.lastIndex = 1; r.exec('ba')[0]"),
    "a",
  )
  assert_eq(ev("var r = new RegExp('a','y'); r.exec('ba') === null"), "true")
  assert_eq(ev("var r = new RegExp('a','y'); r.exec('ba'); r.lastIndex"), "0")
}

///|
/// 22.2.3.4 get RegExp.prototype.flags returns them in `dgimsuy` order.
test "ch22r(flags): canonical order and boolean getters" {
  assert_eq(ev("new RegExp('a','ig').flags"), "gi")
  assert_eq(ev("new RegExp('a','ymsugid').flags"), "dgimsuy")
  assert_eq(ev("new RegExp('a').flags"), "")
  assert_eq(
    ev(
      "var r = new RegExp('a','gi'); r.global + ' ' + r.ignoreCase + ' ' + r.multiline + ' ' + r.dotAll + ' ' + r.sticky + ' ' + r.unicode + ' ' + r.hasIndices",
    ),
    "true true false false false false false",
  )
}

///|
/// 22.2.3.14 source / 22.2.6.1 toString.
test "ch22r(source): source escaping and toString" {
  assert_eq(ev("new RegExp('').source"), "(?:)")
  assert_eq(ev("new RegExp('a').source"), "a")
  assert_eq(ev("new RegExp('a/b').source"), "a\\/b")
  assert_eq(ev("new RegExp('a/b','gi').toString()"), "/a\\/b/gi")
}

///|
/// 22.2.1.1 RegExp(pattern, flags): copies and bare-call identity.
test "ch22r(ctor): regexp argument copies or returns the same object" {
  assert_eq(
    ev(
      "var r = new RegExp('ab','g'); var q = new RegExp(r); q.source + ' ' + q.flags",
    ),
    "ab g",
  )
  assert_eq(ev("var r = new RegExp('ab'); RegExp(r) === r"), "true")
  assert_eq(ev("RegExp('a','i').ignoreCase"), "true")
  assert_eq(ev("new RegExp(undefined).source"), "(?:)")
}

///|
/// 22.2.3.20 RegExp.prototype.test.
test "ch22r(test): test returns a boolean" {
  assert_eq(ev("new RegExp('ell').test('hello')"), "true")
  assert_eq(ev("new RegExp('z').test('hello')"), "false")
}

///|
/// 22.2.2.1 zero-width loop guard: `(a*)*` style loops must terminate, and an
/// empty pattern matches at index 0.
test "ch22r(zero-width): empty loop guard and empty pattern" {
  assert_eq(ev("new RegExp('').exec('ab').index"), "0")
  assert_eq(
    ev("var m = new RegExp('(?:a?)*').exec('b'); m[0] + '|' + m.index"),
    "|0",
  )
}

///|
/// 22.2.1.4/22.2.1.5 invalid patterns and flags throw SyntaxError.
test "ch22r(errors): invalid patterns and flags throw SyntaxError" {
  assert_eq(
    ev("new RegExp('(')"),
    "ERR:Uncaught SyntaxError: Invalid regular expression: /(/: Unterminated group",
  )
  assert_eq(
    ev("new RegExp('*a')"),
    "ERR:Uncaught SyntaxError: Invalid regular expression: /*a/: Nothing to repeat",
  )
  assert_eq(
    ev("new RegExp('a{3,2}')"),
    "ERR:Uncaught SyntaxError: Invalid regular expression: /a{3,2}/: Numbers out of order in {} quantifier",
  )
  assert_eq(
    ev("new RegExp('a','gg')"),
    "ERR:Uncaught SyntaxError: Invalid regular expression flags: gg",
  )
  assert_eq(
    ev("new RegExp('a','x')"),
    "ERR:Uncaught SyntaxError: Invalid regular expression flags: x",
  )
}

///|
/// 22.2.3.3: exec/test reject non-RegExp receivers.
test "ch22r(errors): prototype methods reject non-RegExp this" {
  assert_eq(
    ev("RegExp.prototype.exec.call({})"),
    "ERR:Uncaught TypeError: RegExp.prototype.exec requires a RegExp",
  )
  assert_eq(
    ev("RegExp.prototype.test.call(5)"),
    "ERR:Uncaught TypeError: RegExp.prototype.test requires a RegExp",
  )
}

///|
/// Annex B.2.5.1 RegExp.prototype.compile: re-initializes pattern, flags and
/// lastIndex in place.
test "ch22r(compile): reinitializes pattern flags and lastIndex" {
  assert_eq(
    ev(
      "var r = new RegExp('a','g'); r.exec('ba'); r.compile('b','g'); r.source + ' ' + r.flags + ' ' + r.global + ' ' + r.lastIndex",
    ),
    "b g true 0",
  )
}

///|
/// Engine-level: leftmost-first (backtracking) order and capture slot layout.
test "ch22r(engine): backtracking order and capture slots" {
  assert_eq(ch22r_t_exec("(a)|(b)", "", "xb", 0, false), "b@1 - b")
  assert_eq(ch22r_t_exec("a+", "", "baaa", 0, false), "aaa@1")
  assert_eq(ch22r_t_exec("a+?", "", "baaa", 0, false), "a@1")
  assert_eq(ch22r_t_exec("(a)?\\1", "", "", 0, false), "@0 -")
  assert_eq(ch22r_t_exec("a\\u{42}", "", "aB", 0, false), "aB@0")
  assert_eq(ch22r_t_exec("a", "", "ba", 1, true), "a@1")
  assert_eq(ch22r_t_exec("a", "", "ba", 0, true), "null")
}

///|
/// The ch22_text <-> ch22_regexp contract (brief section 3 signatures).
test "ch22r(contract): ch22_regex_exec and ch22_is_regexp" {
  let rt = new_rt()
  let re = match ch22r_make_re(rt, "a(b)", "") {
    Ok(v) => v
    Err(_) => VNull
  }
  assert_eq(ch22_is_regexp(rt, re), true)
  assert_eq(ch22_is_regexp(rt, VNull), false)
  let r = match ch22_regex_exec(rt, re, "zab") {
    Ok(v) => v
    Err(_) => VNull
  }
  let elems = array_elems(rt, r)
  assert_eq(to_string(elems[0], rt), "ab")
  assert_eq(to_string(elems[1], rt), "b")
  let aid = obj_id_of(r)
  assert_eq(to_string(get_prop(rt, aid, "index"), rt), "1")
  assert_eq(to_string(get_prop(rt, aid, "input"), rt), "zab")
  let none = match ch22_regex_exec(rt, re, "zzz") {
    Ok(v) => v
    Err(_) => VNull
  }
  assert_eq(none is VNull, true)
}
