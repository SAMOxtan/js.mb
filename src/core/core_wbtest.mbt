///|
fn ev(src : String) -> String {
  match eval(src) {
    Ok(s) => s
    Err(e) => "ERR:" + e
  }
}

///|
fn evout(src : String) -> String {
  match eval_with_output(src) {
    Ok(s) => s
    Err(e) => "ERR:" + e
  }
}

///|
test "engine: arithmetic and precedence" {
  assert_eq(ev("1 + 2 * 3"), "7")
  assert_eq(ev("(1 + 2) * 3"), "9")
  assert_eq(ev("2 ** 3 ** 2"), "512")
  assert_eq(ev("10 % 3"), "1")
  assert_eq(ev("1 / 0"), "Infinity")
}

///|
test "engine: string concatenation and coercion" {
  assert_eq(ev("'a' + 1"), "a1")
  assert_eq(ev("'5' - 2"), "3")
  assert_eq(ev("1 == '1'"), "true")
  assert_eq(ev("1 === '1'"), "false")
  assert_eq(ev("null == undefined"), "true")
}

///|
test "engine: var let const" {
  assert_eq(ev("var a = 1; let b = 2; const c = 3; a + b + c"), "6")
  assert_eq(ev("let x = 1; x += 4; x *= 2; x"), "10")
  assert_eq(ev("let n = 0; n++; ++n; n"), "2")
}

///|
test "engine: functions closures and recursion" {
  assert_eq(ev("function add(a, b) { return a + b } add(2, 3)"), "5")
  assert_eq(
    ev(
      "function fact(n) { if (n <= 1) return 1; return n * fact(n - 1) } fact(6)",
    ),
    "720",
  )
  assert_eq(
    ev(
      "function outer() { let x = 10; return function inner(y) { return x + y } } outer()(5)",
    ),
    "15",
  )
  assert_eq(
    ev("function f(a, b = 5, ...rest) { return a + b + rest.length } f(1)"),
    "6",
  )
}

///|
test "engine: arrow functions and this" {
  assert_eq(ev("const f = x => x * 2; f(21)"), "42")
  assert_eq(ev("const g = (a, b) => { return a - b }; g(9, 4)"), "5")
  assert_eq(ev("const obj = { v: 7, get() { return this.v } }; obj.get()"), "7")
  assert_eq(ev("const obj = { v: 7, f: () => 1 }; obj.f()"), "1")
}

///|
test "engine: control flow" {
  assert_eq(ev("let s = 0; for (let i = 0; i < 5; i++) s += i; s"), "10")
  assert_eq(
    ev(
      "let i = 0, s = 0; while (i < 4) { i++; if (i == 2) continue; s += i } s",
    ),
    "8",
  )
  assert_eq(ev("let s = 0; for (const x of [1,2,3]) s += x; s"), "6")
  assert_eq(
    ev(
      "let r = 0; switch (2) { case 1: r = 1; break; case 2: r = 2; break; default: r = 9 } r",
    ),
    "2",
  )
  assert_eq(ev("let r = 0; do { r++ } while (r < 3); r"), "3")
}

///|
test "engine: exceptions" {
  assert_eq(
    ev(
      "let m = ''; try { throw new Error('boom') } catch (e) { m = e.message } m",
    ),
    "boom",
  )
  assert_eq(
    ev("let x = 0; try { throw 1 } catch (e) { x = 2 } finally { x += 3 } x"),
    "5",
  )
  assert_eq(ev("typeof undeclared_name"), "undefined")
}

///|
test "engine: arrays" {
  assert_eq(ev("[1,2,3].length"), "3")
  assert_eq(ev("const a = [1,2]; a.push(3); a.join('-')"), "1-2-3")
  assert_eq(ev("[1,2,3].map(x => x * 2).join(',')"), "2,4,6")
  assert_eq(ev("[1,2,3,4].filter(x => x % 2 === 0).join(',')"), "2,4")
  assert_eq(ev("[1,2,3].reduce((a,b) => a+b, 0)"), "6")
  assert_eq(ev("[1,2,3].at(-1)"), "3")
  assert_eq(ev("[1,[2,3]].flat().join(',')"), "1,2,3")
  assert_eq(ev("Array.isArray([1])"), "true")
  assert_eq(ev("[...[1,2], 3].join(',')"), "1,2,3")
}

///|
test "engine: objects prototypes and new" {
  assert_eq(ev("const o = { a: 1, b: 2 }; Object.keys(o).join(',')"), "a,b")
  assert_eq(ev("const o = { a: 1 }; o.a = 5; o.a"), "5")
  assert_eq(ev("const o = { a: 1 }; 'a' in o"), "true")
  assert_eq(ev("const o = { a: 1 }; delete o.a; typeof o.a"), "undefined")
  assert_eq(ev("function P(n) { this.n = n } const p = new P(9); p.n"), "9")
  assert_eq(ev("function P() {} const p = new P(); p instanceof P"), "true")
  assert_eq(ev("JSON.stringify({a:1,b:[2,3]})"), "{\"a\":1,\"b\":[2,3]}")
  assert_eq(ev("JSON.parse('{\"x\":7}').x"), "7")
}

///|
test "engine: classes" {
  assert_eq(
    ev(
      "class A { constructor(x) { this.x = x } get() { return this.x + 1 } } new A(4).get()",
    ),
    "5",
  )
  assert_eq(
    ev(
      "class A { m() { return 1 } } class B extends A { m() { return 2 } } new B().m()",
    ),
    "2",
  )
  assert_eq(ev("class A { static f() { return 3 } } A.f()"), "3")
  assert_eq(ev("class A { v = 5; } new A().v"), "5")
}

///|
test "engine: destructuring" {
  assert_eq(ev("const [a, b] = [1, 2]; a + b"), "3")
  assert_eq(ev("const {x, y} = {x: 3, y: 4}; x * y"), "12")
  assert_eq(ev("const [a, ...rest] = [1,2,3]; rest.join(',')"), "2,3")
  assert_eq(ev("const {a = 9} = {}; a"), "9")
}

///|
test "engine: template literals" {
  assert_eq(ev("`hello`"), "hello")
  assert_eq(ev("`a` + 'b'"), "ab")
  assert_eq(ev("const n = 3; `n=" + "$" + "{" + "n}`"), "n=3")
}

///|
test "engine: ES2020+ syntax" {
  assert_eq(ev("const o = { a: { b: 7 } }; o?.a?.b"), "7")
  assert_eq(ev("const o = null; o?.a"), "undefined")
  assert_eq(ev("null ?? 'fallback'"), "fallback")
  assert_eq(ev("0 || 3"), "3")
  assert_eq(ev("let x = 0; x ||= 5; x"), "5")
  assert_eq(ev("2 ** 8"), "256")
  assert_eq(ev("typeof 10n"), "bigint")
  assert_eq(ev("typeof Symbol('s')"), "symbol")
}

///|
test "engine: builtins" {
  assert_eq(ev("Math.max(1, 9, 3)"), "9")
  assert_eq(ev("Math.floor(3.9)"), "3")
  assert_eq(ev("Math.sqrt(16)"), "4")
  assert_eq(ev("'Hello'.toUpperCase()"), "HELLO")
  assert_eq(ev("'a,b,c'.split(',').join('-')"), "a-b-c")
  assert_eq(ev("'abc'.includes('b')"), "true")
  assert_eq(ev("parseInt('42px')"), "42")
  assert_eq(ev("Number.isNaN(NaN)"), "true")
  assert_eq(ev("Object.entries({a:1}).length"), "1")
}

///|
test "engine: promises and async settle via microtask queue" {
  // clause 27: `then` continuations run as microtasks drained by
  // run_pending_jobs, so the settled value is observed through console output
  // after the job queue is drained, not synchronously via `._value`.
  assert_eq(
    evout(
      "let p = Promise.resolve(7).then(x => x + 1).then(x => x * 2); p.then(v => console.log(v)); 0",
    ),
    "16\n0",
  )
  assert_eq(
    evout("async function f() { return 5 } f().then(v => console.log(v)); 0"),
    "5\n0",
  )
}

///|
test "engine: syntax errors are reported" {
  match eval("let = ;") {
    Err(_) => ()
    Ok(_) => assert_eq(1, 0)
  }
}

///|
test "engine: version" {
  assert_eq(version().length() > 0, true)
}

///|
test "engine: named function expression has an immutable self binding" {
  assert_eq(
    ev(
      "var f = function self() { return typeof self; };\n" +
      "f() + ',' + f.name",
    ),
    "function,self",
  )
}

///|
test "engine: sloppy assignment to a function name is a silent no-op" {
  assert_eq(
    ev("var f = function self() { self = 1; return self; }; typeof f()"),
    "function",
  )
}

///|
test "engine: strict assignment to a function name throws TypeError" {
  assert_eq(
    ev(
      "\"use strict\";\n" +
      "var f = function self() { self = 1; };\n" +
      "try { f(); 'no error' } catch (e) { e.constructor.name }",
    ),
    "TypeError",
  )
}

///|
test "engine: const assignment still throws TypeError in sloppy code" {
  assert_eq(
    ev(
      "const c = 1; try { c = 2; 'no error' } catch (e) { e.constructor.name }",
    ),
    "TypeError",
  )
}

///|
test "engine: String.fromCharCode applies ToUint16 to every argument" {
  assert_eq(ev("String.fromCharCode(-1).charCodeAt(0)"), "65535")
  assert_eq(ev("String.fromCharCode(65536).charCodeAt(0)"), "0")
  assert_eq(ev("String.fromCharCode(4294967295).charCodeAt(0)"), "65535")
  assert_eq(ev("String.fromCharCode(4294967294).charCodeAt(0)"), "65534")
  assert_eq(ev("String.fromCharCode(4294967296).charCodeAt(0)"), "0")
  assert_eq(
    ev("String.fromCharCode(65, 66, 67) + String.fromCharCode(65535).length"),
    "ABC1",
  )
}
