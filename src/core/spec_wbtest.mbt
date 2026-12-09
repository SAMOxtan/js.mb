/// ES2026 alignment tests for ECMA-262 17th edition, clauses 1–10.
/// Every assertion traces to an official clause; the verbatim official
/// EXAMPLE/NOTE text is quoted above the tests that exercise it.
/// Source: https://262.ecma-international.org/17.0/ (normative HTML edition),
/// with the ES2026 snapshot at https://tc39.es/ecma262/2026/multipage/ for
/// per-clause reading.

fn sev(src : String) -> String {
  match eval(src) {
    Ok(s) => s
    Err(e) => "ERR:" + e
  }
}

// 5.1.1 Note 1 (verbatim, ECMA-262 17th ed.):
//   "Parsing the same String multiple times will lead to different Parse
//    Nodes. For example, consider:
//       let str = "1 + 1;";
//       eval(str);
//       eval(str);
//    Each call to eval converts the value of str into ECMAScript source text
//    and performs an independent parse that creates its own separate tree of
//    Parse Nodes."
test "spec 5.1.1: independent parses of the same source (official example)" {
  assert_eq(sev("let str = '1 + 1;'; eval(str) + eval(str)"), "4")
}

// 5.2.4.3 Shorthands for Unwrapping Completion Records (verbatim):
//   "Let result be ? record. is equivalent to Assert: record is a Completion
//    Record. If record is an abrupt completion, return record. Let result be
//    record.[[Value]]. Likewise, the step Let result be ! record. is
//    equivalent to Assert: record is a normal completion. Let result be
//    record.[[Value]]."
// The engine models this with `Ok(v)` (normal) and `Err(Flow)` (abrupt).
test "spec 5.2.4: completion records and the ? shorthand" {
  let normal : Result[Value, Flow] = Ok(VNum(1.0))
  let abrupt : Result[Value, Flow] = Err(FBreak(""))
  assert_eq(spec_is_abrupt_completion(normal), false)
  assert_eq(spec_is_abrupt_completion(abrupt), true)
}

// 5.2.6 Mathematical Operations (verbatim NOTE): "floor(x) = x - (x modulo 1)."
test "spec 5.2.6: floor for negative values" {
  assert_eq(sev("Math.floor(-3.2)"), "-4")
  assert_eq(sev("Math.floor(3.2)"), "3")
}

// 6.1.6.1 The Number Type (verbatim):
//   "There are two other special values, called positive Infinity and
//    negative Infinity." and "Note that there is both a positive zero and a
//    negative zero."
// 6.1.6.1.20 Number::toString (verbatim): "If x is NaN, return "NaN". If x
// is either +0 or -0, return "0"."
test "spec 6.1.6.1: Number values and Number::toString" {
  assert_eq(sev("String(NaN)"), "NaN")
  assert_eq(sev("String(1/0)"), "Infinity")
  assert_eq(sev("String(Number('-0'))"), "0")
  assert_eq(sev("String(-0)"), "0")
  assert_eq(sev("typeof NaN"), "number")
}

// 6.1.6.1.14 Number::sameValue / 7.2.9 SameValue.
test "spec 7.2.9: SameValue" {
  assert_eq(sev("Object.is(NaN, NaN)"), "true")
  assert_eq(sev("Object.is(0, Number('-0'))"), "false")
  assert_eq(sev("Object.is(1, '1')"), "false")
}

// 7.2.10 SameValueZero NOTE (verbatim): "SameValueZero differs from SameValue
// only in its treatment of +0 and -0." NaN compares equal to NaN.
test "spec 7.2.10: SameValueZero via Array.prototype.includes" {
  assert_eq(sev("[NaN].includes(NaN)"), "true")
  assert_eq(sev("[NaN].indexOf(NaN)"), "0")
  assert_eq(sev("[1,2].includes(3)"), "false")
}

// 7.1.4.1 ToNumber Applied to the String Type (StringNumericLiteral):
// empty/whitespace-only String -> +0; hex, Infinity and exponent forms are
// accepted; a String that is not a StringNumericLiteral -> NaN.
test "spec 7.1.4.1: ToNumber on String" {
  assert_eq(sev("Number('')"), "0")
  assert_eq(sev("Number('   ')"), "0")
  assert_eq(sev("Number('0x10')"), "16")
  assert_eq(sev("Number('Infinity')"), "Infinity")
  assert_eq(sev("Number('1e3')"), "1000")
  assert_eq(sev("Number('12px')"), "NaN")
}

// 7.2.13 IsLooselyEqual / 7.2.14 IsStrictlyEqual.
test "spec 7.2.13-14: loose and strict equality" {
  assert_eq(sev("[] == false"), "true")
  assert_eq(sev("[1] == 1"), "true")
  assert_eq(sev("null == 0"), "false")
  assert_eq(sev("NaN == NaN"), "false")
  assert_eq(sev("0 == -0"), "true")
  assert_eq(sev("1 === '1'"), "false")
}

// 7.3.12 HasOwnProperty: own properties only, never the prototype chain.
test "spec 7.3.12: HasOwnProperty" {
  assert_eq(sev("Object.hasOwn({}, 'toString')"), "false")
  assert_eq(sev("'toString' in {}"), "true")
  assert_eq(sev("Object.hasOwn({a:1}, 'a')"), "true")
}

// 8.2 / 8.3 / 8.6.4 Early Errors (official clause titles, ECMA-262 17th ed.
// TOC): "SS: ContainsDuplicateLabels", "SS: ContainsUndefinedBreakTarget",
// "SS: ContainsUndefinedContinueTarget", "SS: AssignmentTargetType",
// "SS: IsConstantDeclaration".
test "spec 8: static semantics early errors" {
  assert_eq(str_contains(sev("const x;"), "SyntaxError"), true)
  assert_eq(str_contains(sev("let a; let a;"), "SyntaxError"), true)
  assert_eq(str_contains(sev("l: l: 1;"), "SyntaxError"), true)
  assert_eq(str_contains(sev("break nowhere;"), "SyntaxError"), true)
  assert_eq(str_contains(sev("continue;"), "SyntaxError"), true)
  assert_eq(str_contains(sev("1 = 2;"), "SyntaxError"), true)
  // A labelled loop with a valid labelled break is accepted.
  assert_eq(sev("let r = 0; outer: for (let i = 0; i < 3; i++) { if (i == 1) break outer; r = i } r"), "0")
}

// 9.1 Environment Records / 9.3 Realms / 9.4 Execution Contexts.
// Official example quoted verbatim (9.1, DeleteBinding discussion):
//   function f() { eval("var x; x = (delete x, 0);"); }
// It illustrates that `delete` of a declarative binding is false; this engine
// keeps declarative bindings in `Env.vars` and marks `const` immutables.
test "spec 9.1 / 9.3 / 9.4: environment records, realm and globalThis" {
  assert_eq(sev("typeof globalThis"), "object")
  assert_eq(sev("globalThis === globalThis"), "true")
  assert_eq(str_contains(sev("const x = 1; x = 2"), "TypeError"), true)
  assert_eq(sev("let x = 1; x = 2; x"), "2")
  assert_eq(sev("var x; (typeof x)"), "undefined")
}

// 10.1.1 / 10.1.2 / 10.1.3 / 10.1.4 ordinary object internal methods.
test "spec 10.1: ordinary object internal methods" {
  assert_eq(sev("Object.getPrototypeOf(Object.create(null)) === null"), "true")
  assert_eq(sev("const o = {}; Object.setPrototypeOf(o, null); Object.getPrototypeOf(o) === null"), "true")
  assert_eq(sev("Object.isExtensible({})"), "true")
  assert_eq(sev("const o = {}; Object.preventExtensions(o); Object.isExtensible(o)"), "false")
  assert_eq(sev("const o = {}; Object.preventExtensions(o); o.x = 1; o.x"), "undefined")
}

// 10.4.2 Array Exotic Objects and 10.4.3 String Exotic Objects.
// 10.4.3 NOTE (verbatim): "A String object is an exotic object that
// encapsulates a String value and exposes virtual integer-indexed data
// properties corresponding to the individual code unit elements of the
// String value. String exotic objects always have a data property named
// "length" whose value is the number of code unit elements..."
test "spec 10.4.2-10.4.3: array and string exotic own property keys" {
  assert_eq(sev("Object.getOwnPropertyNames([1,2]).join(',')"), "0,1,length")
  assert_eq(sev("Object.keys([1,2]).join(',')"), "0,1")
  assert_eq(sev("Object.getOwnPropertyNames('abc').join(',')"), "0,1,2,length")
  assert_eq(sev("'abc'[1]"), "b")
  assert_eq(sev("'abc'.length"), "3")
}

// 1 Scope / 2 Conformance / 3 Normative References / 4 Overview.
test "spec 1-4: declares the ES2026 (17th edition) alignment target" {
  assert_eq(str_contains(version(), "ES2026"), true)
  assert_eq(str_contains(version(), "17th edition"), true)
}
