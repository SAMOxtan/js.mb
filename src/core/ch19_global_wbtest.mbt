/// Clause 19 tests — ECMA-262 17th edition (ES2026).
/// Test helper `ev` is defined once in core_wbtest.mbt and reused here.

///|
/// 19.1.1 undefined / 19.1.2 Infinity / 19.1.3 NaN (globalThis is clause 9,
/// registered in builtins.mbt and covered by spec_wbtest.mbt).
test "ch19(19.1): value properties of the global object" {
  assert_eq(ev("undefined"), "undefined")
  assert_eq(ev("NaN"), "NaN")
  assert_eq(ev("Infinity"), "Infinity")
  assert_eq(ev("typeof NaN"), "number")
  assert_eq(ev("typeof Infinity"), "number")
  assert_eq(ev("NaN == NaN"), "false")
  assert_eq(ev("-Infinity < 0"), "true")
}

///|
/// 19.2.1 eval ( x ) — direct eval, simplified to program evaluation.
test "ch19(19.2.1 eval): evaluates its argument" {
  assert_eq(ev("eval('1 + 2')"), "3")
  assert_eq(ev("eval('40 + 2')"), "42")
  assert_eq(ev("typeof eval"), "function")
}

///|
/// 19.2.2 isFinite ( value ): "Let number be ? ToNumber(value). If number is
/// a finite Number, return true. Return false."
test "ch19(19.2.2 isFinite): coerces with ToNumber first" {
  assert_eq(ev("isFinite(1)"), "true")
  assert_eq(ev("isFinite(-3.5)"), "true")
  assert_eq(ev("isFinite('1e3')"), "true")
  assert_eq(ev("isFinite(null)"), "true")
  assert_eq(ev("isFinite(Infinity)"), "false")
  assert_eq(ev("isFinite(-Infinity)"), "false")
  assert_eq(ev("isFinite(NaN)"), "false")
  assert_eq(ev("isFinite('abc')"), "false")
}

///|
/// 19.2.3 isNaN ( value ): "Let number be ? ToNumber(value). If number is
/// NaN, return true. Return false."
/// NOTE (19.2.3): "A reliable way for ECMAScript code to test if a value X is
/// NaN is an expression of the form X !== X. The result will be true if and
/// only if X is NaN."
test "ch19(19.2.3 isNaN): coerces with ToNumber first" {
  assert_eq(ev("isNaN(NaN)"), "true")
  assert_eq(ev("isNaN('abc')"), "true")
  assert_eq(ev("isNaN()"), "true")
  assert_eq(ev("isNaN('1e3')"), "false")
  assert_eq(ev("isNaN(true)"), "false")
  assert_eq(ev("isNaN(' ')"), "false")
  assert_eq(ev("isNaN(Infinity)"), "false")
  assert_eq(ev("var X = 1; X !== X"), "false")
}

///|
/// 19.2.4 parseFloat ( string ): "Let trimmedPrefix be the longest prefix of
/// trimmed that satisfies the syntax of a StrDecimalLiteral … Return the
/// StringNumericValue of parsedNumber."
/// NOTE (19.2.4): "This function may interpret only a leading portion of
/// string as a Number value; it ignores any code units that cannot be
/// interpreted as part of the notation of a decimal literal…".
test "ch19(19.2.4 parseFloat): StrDecimalLiteral prefix" {
  assert_eq(ev("parseFloat('3.14')"), "3.14")
  assert_eq(ev("parseFloat('3.14abc')"), "3.14")
  assert_eq(ev("parseFloat('0.29')"), "0.29")
  assert_eq(ev("parseFloat('.5')"), "0.5")
  assert_eq(ev("parseFloat('5.')"), "5")
  assert_eq(ev("parseFloat('  -2.5e3')"), "-2500")
  assert_eq(ev("parseFloat('5.e3')"), "5000")
  assert_eq(ev("parseFloat('1.5e')"), "1.5")
  assert_eq(ev("parseFloat('0x10')"), "0")
}

///|
/// 19.2.4: Infinity is part of StrUnsignedDecimalLiteral, but only with the
/// exact spelling; anything without digits is NaN.
test "ch19(19.2.4 parseFloat): Infinity and NaN results" {
  assert_eq(ev("parseFloat('Infinity')"), "Infinity")
  assert_eq(ev("parseFloat('-Infinity')"), "-Infinity")
  assert_eq(ev("parseFloat('infinity')"), "NaN")
  assert_eq(ev("parseFloat('abc')"), "NaN")
  assert_eq(ev("parseFloat('')"), "NaN")
  assert_eq(ev("parseFloat('.e3')"), "NaN")
}

///|
/// 19.2.5 parseInt ( string [ , radix ] ): sign, StrWhiteSpace, the 0x/0X
/// prefix, radix 2–36 digits (a–z = 10–35), trailing junk ignored.
/// NOTE (19.2.5): "This function may interpret only a leading portion of
/// string as an integer value; it ignores any code units that cannot be
/// interpreted as part of the notation of an integer…".
test "ch19(19.2.5 parseInt): signs, radix and prefixes" {
  assert_eq(ev("parseInt('42px')"), "42")
  assert_eq(ev("parseInt('  -12.95')"), "-12")
  assert_eq(ev("parseInt('+10')"), "10")
  assert_eq(ev("parseInt('0xF')"), "15")
  assert_eq(ev("parseInt('0Xf')"), "15")
  assert_eq(ev("parseInt('-0x10')"), "-16")
  assert_eq(ev("parseInt('0xF', 16)"), "15")
  assert_eq(ev("parseInt('0x10', 10)"), "0")
  assert_eq(ev("parseInt('10', 2)"), "2")
  assert_eq(ev("parseInt('11', 2.9)"), "3")
  assert_eq(ev("parseInt('zz', 36)"), "1295")
  assert_eq(ev("parseInt('123abc', 5)"), "38")
  assert_eq(ev("parseInt('08')"), "8")
}

///|
/// 19.2.5: no digits → NaN; an out-of-range radix returns NaN (19.2.5 step 3).
test "ch19(19.2.5 parseInt): invalid input and radix bounds" {
  assert_eq(ev("parseInt('hello')"), "NaN")
  assert_eq(ev("parseInt('0x')"), "NaN")
  assert_eq(ev("parseInt()"), "NaN")
  assert_eq(ev("parseInt('1', 1)"), "NaN")
  assert_eq(ev("parseInt('1', 37)"), "NaN")
}

///|
/// 21.1.2 contract: Number.parseInt / Number.parseFloat are the clause-19
/// functions and are registered under the same native names.
test "ch19(21.1.2 contract): Number.parseInt and Number.parseFloat share natives" {
  assert_eq(ev("Number.parseInt('0xF')"), "15")
  assert_eq(ev("Number.parseFloat('2.5')"), "2.5")
}

///|
/// 19.2.6.5 Encode: unescapedSet = ASCII word characters and "-.!~*'()";
/// encodeURI adds ";/?:@&=+$,#" (19.2.6.3) while encodeURIComponent (19.2.6.4)
/// does not. Everything else becomes uppercase "%XX" UTF-8 octets.
/// NOTE (19.2.6.5): "Because percent-encoding is used to represent individual
/// octets, a single code point may be expressed as multiple consecutive
/// escape sequences (one for each of its 8-bit UTF-8 code units)."
test "ch19(19.2.6.3/4 encodeURI): reserved sets and percent-encoding" {
  assert_eq(
    ev("encodeURI('https://a.b/c?d=e&f=g#h')"),
    "https://a.b/c?d=e&f=g#h",
  )
  assert_eq(ev("encodeURI(';/?:@&=+$,#')"), ";/?:@&=+$,#")
  assert_eq(
    ev("encodeURIComponent(';/?:@&=+$,#')"),
    "%3B%2F%3F%3A%40%26%3D%2B%24%2C%23",
  )
  assert_eq(ev("encodeURI('a b')"), "a%20b")
  assert_eq(ev("encodeURIComponent('a b')"), "a%20b")
  assert_eq(ev("encodeURI('a\\x22b')"), "a%22b")
  assert_eq(ev("encodeURI(\"!~*'()-._\")"), "!~*'()-._")
  assert_eq(ev("encodeURI('\\u4e2d')"), "%E4%B8%AD")
  assert_eq(ev("encodeURIComponent('\\u4e2d')"), "%E4%B8%AD")
  assert_eq(ev("encodeURI('\\u{1F600}')"), "%F0%9F%98%80")
  assert_eq(ev("encodeURIComponent('\\u{1F600}')"), "%F0%9F%98%80")
}

///|
/// 19.2.6.5 step 5.b.ii: an unpaired surrogate throws a URIError.
test "ch19(19.2.6.5 Encode): unpaired surrogates throw URIError" {
  assert_eq(
    ev("encodeURI(unescape('%uD800'))"),
    "ERR:Uncaught URIError: URI malformed",
  )
  assert_eq(
    ev("encodeURIComponent(unescape('%uD800%uD800'))"),
    "ERR:Uncaught URIError: URI malformed",
  )
}

///|
/// 19.2.6.6 Decode: "%XX" runs form UTF-8 octet sequences; invalid UTF-8
/// (RFC 3629) throws URIError. decodeURI preserves the escapes of the
/// preserveEscapeSet ";/?:@&=+$,#" verbatim (including their hex casing);
/// decodeURIComponent decodes them.
test "ch19(19.2.6.1/2 decodeURI): UTF-8 and preserveEscapeSet" {
  assert_eq(ev("decodeURI('%E4%B8%AD')"), "中")
  assert_eq(ev("decodeURIComponent('%E4%B8%AD')"), "中")
  assert_eq(ev("decodeURI('a%20b')"), "a b")
  assert_eq(ev("decodeURI('%3B%2F%3F')"), "%3B%2F%3F")
  assert_eq(ev("decodeURI('%3b%3B')"), "%3b%3B")
  assert_eq(ev("decodeURIComponent('%3B%2F%3F')"), ";/?")
  assert_eq(ev("decodeURI('%F0%9F%98%80')"), "😀")
}

///|
/// NOTE (19.2.6.6): "RFC 3629 prohibits the decoding of invalid UTF-8 octet
/// sequences. For example, the invalid sequence 0xC0 0x80 must not decode
/// into the code unit 0x0000. Implementations of the Decode algorithm are
/// required to throw a URIError when encountering such invalid sequences."
test "ch19(19.2.6.6 Decode): malformed escapes throw URIError" {
  assert_eq(ev("decodeURI('100%')"), "ERR:Uncaught URIError: URI malformed")
  assert_eq(ev("decodeURI('%')"), "ERR:Uncaught URIError: URI malformed")
  assert_eq(ev("decodeURI('%zz')"), "ERR:Uncaught URIError: URI malformed")
  assert_eq(ev("decodeURI('%%41')"), "ERR:Uncaught URIError: URI malformed")
  assert_eq(ev("decodeURI('%E4%B8')"), "ERR:Uncaught URIError: URI malformed")
  assert_eq(ev("decodeURI('%C0%80')"), "ERR:Uncaught URIError: URI malformed")
  assert_eq(
    ev("decodeURI('%ED%A0%80')"),
    "ERR:Uncaught URIError: URI malformed",
  )
  assert_eq(ev("decodeURI('%80')"), "ERR:Uncaught URIError: URI malformed")
  assert_eq(ev("decodeURI('%FF')"), "ERR:Uncaught URIError: URI malformed")
  assert_eq(
    ev("decodeURI('%F4%90%80%80')"),
    "ERR:Uncaught URIError: URI malformed",
  )
}

///|
/// 19.2.6.3–19.2.6.6: round trips. decodeURI keeps reserved characters
/// escaped even when they were produced by encodeURIComponent.
test "ch19(19.2.6): encode/decode round trips" {
  assert_eq(ev("decodeURI(encodeURI('\\u4e2d'))"), "中")
  assert_eq(
    ev("decodeURIComponent(encodeURIComponent('\\u{1F600} a/?'))"),
    "😀 a/?",
  )
  assert_eq(ev("decodeURI(encodeURIComponent('a/b'))"), "a%2Fb")
}

///|
/// Annex B.2.1 escape: ASCII word characters and "@*_+-./" pass through,
/// code units ≤ 0xFF become "%XX", the rest "%uXXXX" per UTF-16 code unit.
test "ch19(B.2.1 escape): legacy percent and %u escapes" {
  assert_eq(ev("escape('abc123')"), "abc123")
  assert_eq(ev("escape('a b')"), "a%20b")
  assert_eq(ev("escape('@*_+-./')"), "@*_+-./")
  assert_eq(ev("escape('\\u4e2d')"), "%u4E2D")
  assert_eq(ev("escape('\\xA9')"), "%A9")
  assert_eq(ev("escape('\\u{1F600}')"), "%uD83D%uDE00")
}

///|
/// Annex B.2.2 unescape: "%uXXXX" and "%XX" are decoded; malformed sequences
/// are copied verbatim and never throw.
test "ch19(B.2.2 unescape): legacy unescaping without errors" {
  assert_eq(ev("unescape('a%20b')"), "a b")
  assert_eq(ev("unescape('%u4E2D')"), "中")
  assert_eq(ev("unescape('%uD83D%uDE00')"), "😀")
  assert_eq(ev("unescape('%zz')"), "%zz")
  assert_eq(ev("unescape('%')"), "%")
  assert_eq(ev("unescape('100%')"), "100%")
  assert_eq(ev("escape(unescape('%uD83D%uDE00'))"), "%uD83D%uDE00")
}
