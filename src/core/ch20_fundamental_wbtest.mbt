///|
/// Clause 20 tests: Fundamental Objects (ECMA-262 17th edition).
/// Test names carry the clause number they exercise.

// ---------------------------------------------------------------------------
// 20.1 Object.

test "ch20(Object.keys): 20.1.2.19 enumerable own string keys" {
  assert_eq(ev("Object.keys({a:1,b:2}).join()"), "a,b")
  // 10.4.2: "length" is non-enumerable on arrays.
  assert_eq(ev("Object.keys([7,8]).join()"), "0,1")
  // 10.4.3: string exotic index keys.
  assert_eq(ev("Object.keys('ab').join()"), "0,1")
}

///|
test "ch20(Object.values): 20.1.2.23" {
  assert_eq(ev("Object.values({a:1,b:2}).join()"), "1,2")
  assert_eq(ev("Object.values([7,8]).join()"), "7,8")
}

///|
test "ch20(Object.entries): 20.1.2.5" {
  assert_eq(
    ev("Object.entries({a:1,b:2}).map(x => x.join(':')).join()"),
    "a:1,b:2",
  )
  assert_eq(ev("Object.entries([7]).map(x => x.join(':')).join()"), "0:7")
}

///|
test "ch20(Object.assign): 20.1.2.1 copies enumerable own properties" {
  assert_eq(
    ev("let o = Object.assign({}, {a:1}, {b:2}); o.a + ',' + o.b"),
    "1,2",
  )
  assert_eq(ev("let t = {}; Object.assign(t, {x:9}) === t"), "true")
  // Symbol keys travel under their key form; string sources contribute indexes.
  assert_eq(
    ev("let s = Symbol('k'); let o = {}; Object.assign(o, {[s]: 3}); o[s]"),
    "3",
  )
  assert_eq(ev("Object.assign({}, 'ab').hasOwnProperty('1')"), "true")
}

///|
test "ch20(Object.create): 20.1.2.2 prototype and property descriptors" {
  assert_eq(ev("Object.create({a:1}).a"), "1")
  assert_eq(ev("Object.getPrototypeOf(Object.create(null))"), "null")
  assert_eq(ev("Object.create({}, {x: {value: 5}}).x"), "5")
  assert_eq(
    ev("Object.create(5)"),
    "ERR:Uncaught TypeError: Object.create prototype must be an object or null",
  )
}

///|
test "ch20(Object.defineProperty): 20.1.2.4 data descriptor" {
  assert_eq(
    ev(
      "let o = {}; Object.defineProperty(o, 'x', {value: 1, enumerable: false}).x",
    ),
    "1",
  )
  assert_eq(
    ev(
      "let o = {}; Object.defineProperty(o, 'x', {value: 1, enumerable: false}); Object.keys(o).length",
    ),
    "0",
  )
  assert_eq(
    ev("Object.defineProperty({}, 'x', 1)"),
    "ERR:Uncaught TypeError: Property description must be an object",
  )
}

///|
test "ch20(Object.defineProperties): 20.1.2.3" {
  assert_eq(
    ev(
      "let o = {}; Object.defineProperties(o, {a: {value: 1}, b: {value: 2}}); o.a + o.b",
    ),
    "3",
  )
}

///|
test "ch20(Object.getOwnPropertyDescriptor): 20.1.2.8 shape {value,writable,enumerable,configurable}" {
  assert_eq(ev("Object.getOwnPropertyDescriptor({x:1}, 'x').value"), "1")
  assert_eq(
    ev("Object.getOwnPropertyDescriptor({x:1}, 'x').enumerable"),
    "true",
  )
  assert_eq(ev("Object.getOwnPropertyDescriptor({x:1}, 'x').writable"), "true")
  assert_eq(ev("Object.getOwnPropertyDescriptor({x:1}, 'y')"), "undefined")
  // 10.4.2: array "length" is writable but non-enumerable/-configurable.
  assert_eq(
    ev(
      "let d = Object.getOwnPropertyDescriptor([1], 'length'); d.enumerable + ',' + d.configurable",
    ),
    "false,false",
  )
}

///|
test "ch20(Object.getOwnPropertyDescriptors): 20.1.2.9" {
  assert_eq(ev("Object.getOwnPropertyDescriptors({a:1}).a.value"), "1")
  assert_eq(ev("Object.getOwnPropertyDescriptors({a:1}).b"), "undefined")
}

///|
test "ch20(Object.getOwnPropertyNames): 20.1.2.10 string keys incl. non-enumerable" {
  assert_eq(ev("Object.getOwnPropertyNames({a:1,b:2}).join()"), "a,b")
  assert_eq(ev("Object.getOwnPropertyNames([1]).join()"), "0,length")
  assert_eq(
    ev("let s = Symbol('k'); Object.getOwnPropertyNames({[s]: 1}).length"),
    "0",
  )
}

///|
test "ch20(Object.getOwnPropertySymbols): 20.1.2.11" {
  assert_eq(
    ev("let s = Symbol('k'); Object.getOwnPropertySymbols({[s]: 1}).length"),
    "1",
  )
  assert_eq(
    ev(
      "let s = Symbol('k'); Object.getOwnPropertySymbols({[s]: 1})[0].toString()",
    ),
    "Symbol(k)",
  )
  assert_eq(ev("Object.getOwnPropertySymbols({a:1}).length"), "0")
}

///|
test "ch20(Object.getPrototypeOf): 20.1.2.12" {
  assert_eq(ev("Object.getPrototypeOf([]) === Array.prototype"), "true")
  assert_eq(ev("Object.getPrototypeOf({}) === Object.prototype"), "true")
  assert_eq(ev("Object.getPrototypeOf(5) === Number.prototype"), "true")
}

///|
test "ch20(Object.setPrototypeOf): 20.1.2.22" {
  assert_eq(
    ev("let o = {}; Object.setPrototypeOf(o, null); Object.getPrototypeOf(o)"),
    "null",
  )
  assert_eq(ev("let o = {}; Object.setPrototypeOf(o, null) === o"), "true")
  assert_eq(
    ev("Object.setPrototypeOf({}, 5)"),
    "ERR:Uncaught TypeError: Object.setPrototypeOf: prototype must be an Object or null",
  )
}

///|
test "ch20(Object.hasOwn): 20.1.2.14 own property check" {
  assert_eq(ev("Object.hasOwn({a:1}, 'a')"), "true")
  assert_eq(ev("let o = Object.create({a:1}); Object.hasOwn(o, 'a')"), "false")
  assert_eq(ev("Object.hasOwn('ab', '1')"), "true")
}

///|
test "ch20(Object.is): 20.1.2.15 SameValue" {
  assert_eq(ev("Object.is(NaN, NaN)"), "true")
  assert_eq(ev("Object.is(2, 2)"), "true")
  assert_eq(ev("Object.is(2, 3)"), "false")
  assert_eq(ev("Object.is('a', 'a')"), "true")
}

///|
test "ch20(Object.isExtensible): 20.1.2.16" {
  assert_eq(ev("Object.isExtensible({})"), "true")
  assert_eq(ev("Object.isExtensible(Object.preventExtensions({}))"), "false")
  assert_eq(ev("Object.isExtensible(5)"), "false")
}

///|
test "ch20(Object.preventExtensions): 20.1.2.20 blocks new properties" {
  assert_eq(
    ev("let o = Object.preventExtensions({}); o.x = 1; o.x"),
    "undefined",
  )
  assert_eq(ev("let o = Object.preventExtensions({}); o === o"), "true")
}

///|
test "ch20(Object.freeze): 20.1.2.6 + isFrozen 20.1.2.17" {
  assert_eq(ev("Object.isFrozen(Object.freeze({a:1}))"), "true")
  assert_eq(ev("Object.isFrozen({})"), "false")
  // 20.1.2.17: a non-extensible object without own data properties is frozen.
  assert_eq(ev("Object.isFrozen(Object.preventExtensions({}))"), "true")
  assert_eq(ev("Object.freeze([1,2]).length"), "2")
  assert_eq(ev("Object.isFrozen(5)"), "true")
}

///|
test "ch20(Object.seal): 20.1.2.21 + isSealed 20.1.2.18" {
  assert_eq(ev("Object.isSealed(Object.seal({a:1}))"), "true")
  assert_eq(ev("Object.isSealed({})"), "false")
  assert_eq(ev("Object.isFrozen(Object.seal({a:1}))"), "false")
  assert_eq(ev("Object.isSealed(5)"), "true")
}

///|
test "ch20(Object.groupBy): 20.1.2.13 null-prototype result" {
  assert_eq(
    ev(
      "let g = Object.groupBy([1,2,3,4], x => x % 2 ? 'odd' : 'even'); g.odd.join() + '/' + g.even.join()",
    ),
    "1,3/2,4",
  )
  assert_eq(ev("Object.getPrototypeOf(Object.groupBy([], x => 'k'))"), "null")
}

///|
test "ch20(Object.fromEntries): 20.1.2.7" {
  assert_eq(ev("Object.fromEntries([['a',1],['b',2]]).b"), "2")
  assert_eq(ev("JSON.stringify(Object.fromEntries([['a',1]]))"), "{\"a\":1}")
  // A non-entry iterator value throws TypeError (20.1.2.7 step 6.c).
  assert_eq(
    ev("Object.fromEntries([1])"),
    "ERR:Uncaught TypeError: Iterator value is not an entry object",
  )
}

// ---------------------------------------------------------------------------
// 20.1.3 Object.prototype.

///|
test "ch20(Object.prototype.toString): 20.1.3.6 built-in tags" {
  assert_eq(ev("({}).toString()"), "[object Object]")
  assert_eq(ev("Object.prototype.toString.call([])"), "[object Array]")
  assert_eq(ev("Object.prototype.toString.call(null)"), "[object Null]")
  assert_eq(
    ev("Object.prototype.toString.call(undefined)"),
    "[object Undefined]",
  )
  assert_eq(ev("Object.prototype.toString.call(true)"), "[object Boolean]")
  assert_eq(ev("Object.prototype.toString.call(5)"), "[object Number]")
  assert_eq(ev("Object.prototype.toString.call('s')"), "[object String]")
  assert_eq(
    ev("Object.prototype.toString.call(Symbol('x'))"),
    "[object Symbol]",
  )
  assert_eq(
    ev("Object.prototype.toString.call(new Error('x'))"),
    "[object Error]",
  )
  assert_eq(
    ev("Object.prototype.toString.call(function(){})"),
    "[object Function]",
  )
}

///|
test "ch20(Object.prototype.toStringTag): 20.1.3.6 @@toStringTag value property" {
  assert_eq(
    ev(
      "let o = {}; o[Symbol.toStringTag] = 'Cool'; Object.prototype.toString.call(o)",
    ),
    "[object Cool]",
  )
}

///|
test "ch20(Object.prototype.hasOwnProperty): 20.1.3.2" {
  assert_eq(ev("({a:1}).hasOwnProperty('a')"), "true")
  assert_eq(
    ev("Object.prototype.hasOwnProperty.call(Object.create({a:1}), 'a')"),
    "false",
  )
  assert_eq(ev("'abc'.hasOwnProperty('1')"), "true")
}

///|
test "ch20(Object.prototype.isPrototypeOf): 20.1.3.3 walks [[Prototype]]" {
  assert_eq(ev("Array.prototype.isPrototypeOf([])"), "true")
  assert_eq(ev("Array.prototype.isPrototypeOf({})"), "false")
  assert_eq(ev("Object.prototype.isPrototypeOf([])"), "true")
}

///|
test "ch20(Object.prototype.propertyIsEnumerable): 20.1.3.4" {
  assert_eq(ev("({a:1}).propertyIsEnumerable('a')"), "true")
  assert_eq(ev("[1].propertyIsEnumerable('0')"), "true")
  assert_eq(ev("[1].propertyIsEnumerable('length')"), "false")
}

///|
test "ch20(Object.prototype.valueOf+toLocaleString): 20.1.3.7 / 20.1.3.5" {
  assert_eq(ev("({a:1}).valueOf().a"), "1")
  assert_eq(ev("({}).toLocaleString()"), "[object Object]")
  assert_eq(ev("({toString(){ return 'hi' }}).toLocaleString()"), "hi")
}

// ---------------------------------------------------------------------------
// 20.2 Function.

///|
test "ch20(Function constructor): 20.2.1.1 builds from source text" {
  assert_eq(ev("Function('return 7')()"), "7")
  assert_eq(ev("Function('a', 'b', 'return a + b')(1, 2)"), "3")
  assert_eq(ev("Function('a', 'b', 'return 0').length"), "2")
  assert_eq(ev("Function('return 1').name"), "anonymous")
  assert_eq(ev("Function()()"), "undefined")
  // Parse errors surface as SyntaxError from the ch19 evaluator.
  assert_eq(
    ev("Function('let = ;')"),
    "ERR:Uncaught SyntaxError: unexpected token ';' (punct)",
  )
}

///|
test "ch20(Function.prototype.call): 20.2.4.1" {
  assert_eq(
    ev("function f(a, b) { return this.x + a + b } f.call({x:1}, 2, 3)"),
    "6",
  )
  // 10.2.1 / 9.4.4: a non-strict function substitutes the global object for
  // a nullish `this`. Verified against a reference implementation:
  //   function f() { return this === undefined } f.call(undefined) -> false
  assert_eq(
    ev("function f() { return this === undefined } f.call(undefined)"),
    "false",
  )
}

///|
test "ch20(Function.prototype.apply): 20.2.4.2 array-like arguments" {
  assert_eq(
    ev("function f(a, b) { return this.x + a + b } f.apply({x:1}, [2, 3])"),
    "6",
  )
  assert_eq(
    ev(
      "function f() { return arguments.length } f.apply(null, {length: 2, 0: 'a', 1: 'b'})",
    ),
    "2",
  )
  assert_eq(
    ev("function f() { return arguments.length } f.apply(null, null)"),
    "0",
  )
}

///|
test "ch20(Function.prototype.bind): 20.2.3 bound this + partial args" {
  assert_eq(
    ev(
      "function f(a, b) { return this.x + a + b } var g = f.bind({x:10}, 1); g(2)",
    ),
    "13",
  )
  assert_eq(ev("function f() { return this.x } f.bind({x:5})()"), "5")
  // Re-binding prepends to the stored partials (20.2.3.1).
  assert_eq(
    ev(
      "function f(a,b,c) { return a + b + c } var g = f.bind(null, 1).bind(null, 2); g(3)",
    ),
    "6",
  )
  // Bound native: Function.prototype.bind works on VNative functions too.
  assert_eq(ev("Math.max.bind(null, 5)(3)"), "5")
}

///|
test "ch20(Function.prototype.bind name+length): 20.2.3.2 / 20.2.3.3" {
  assert_eq(
    ev("function f(a, b) {} var g = f.bind(null, 1); g.name"),
    "bound f",
  )
  assert_eq(ev("function f(a, b) {} var g = f.bind(null, 1); g.length"), "1")
  assert_eq(ev("function f(a, b) {} var g = f.bind(null); g.length"), "2")
  assert_eq(
    ev("Function.prototype.bind.call({}, {})"),
    "ERR:Uncaught TypeError: Function.prototype.bind must be called on a function",
  )
}

///|
test "ch20(Function.prototype.toString): 20.2.4.3" {
  assert_eq(ev("typeof (function f(){}).toString()"), "string")
  assert_eq(
    ev(
      "Function.prototype.toString.call(function f(a){}).indexOf('function f')",
    ),
    "0",
  )
  assert_eq(
    ev(
      "Function.prototype.toString.call(Math.max).indexOf('[native code]') > 0",
    ),
    "true",
  )
  assert_eq(
    ev("Function.prototype.toString.call(5)"),
    "ERR:Uncaught TypeError: Function.prototype.toString requires a function receiver",
  )
}

// ---------------------------------------------------------------------------
// 20.3 Boolean.

///|
test "ch20(Boolean call): 20.3.1.1 coerces without wrapper" {
  assert_eq(ev("Boolean(1)"), "true")
  assert_eq(ev("Boolean(0)"), "false")
  assert_eq(ev("Boolean('')"), "false")
  assert_eq(ev("typeof Boolean(1)"), "boolean")
}

///|
test "ch20(Boolean constructor): 20.3.1.1 new wraps the primitive" {
  assert_eq(ev("typeof new Boolean(1)"), "object")
  assert_eq(ev("new Boolean(0).valueOf()"), "false")
  assert_eq(ev("new Boolean(7).toString()"), "true")
}

///|
test "ch20(Boolean.prototype.valueOf+toString): 20.3.3.2 / 20.3.3.3" {
  assert_eq(ev("(true).valueOf()"), "true")
  assert_eq(ev("(false).toString()"), "false")
  assert_eq(
    ev("Boolean.prototype.valueOf.call(5)"),
    "ERR:Uncaught TypeError: Boolean.prototype method requires a boolean receiver",
  )
  assert_eq(ev("Boolean.prototype.toString.call(new Boolean(0))"), "false")
}

// ---------------------------------------------------------------------------
// 20.4 Symbol.

///|
test "ch20(Symbol call): 20.4.1.1 unique symbols, not a constructor" {
  assert_eq(ev("typeof Symbol('x')"), "symbol")
  assert_eq(ev("Symbol('x').toString()"), "Symbol(x)")
  assert_eq(ev("Symbol().toString()"), "Symbol()")
  assert_eq(
    ev("new Symbol('x')"),
    "ERR:Uncaught TypeError: Symbol is not a constructor",
  )
}

///|
test "ch20(Symbol.for+keyFor): 20.4.2.1 / 20.4.2.2 global registry" {
  assert_eq(ev("Symbol.for('s') === Symbol.for('s')"), "true")
  assert_eq(ev("typeof Symbol.for('s')"), "symbol")
  assert_eq(ev("Symbol.keyFor(Symbol.for('s'))"), "s")
  assert_eq(ev("Symbol.keyFor(Symbol('q'))"), "undefined")
  assert_eq(
    ev("Symbol.keyFor(5)"),
    "ERR:Uncaught TypeError: Symbol.keyFor requires a symbol",
  )
}

///|
test "ch20(Symbol well-knowns): 20.4.2 table exists and is stable" {
  assert_eq(ev("Symbol.iterator.toString()"), "Symbol(Symbol.iterator)")
  assert_eq(ev("Symbol.iterator === Symbol.iterator"), "true")
  assert_eq(ev("Symbol.iterator === Symbol.asyncIterator"), "false")
  assert_eq(
    ev(
      "typeof Symbol.asyncIterator + typeof Symbol.hasInstance + typeof Symbol.isConcatSpreadable + typeof Symbol.iterator + typeof Symbol.match + typeof Symbol.matchAll + typeof Symbol.replace + typeof Symbol.search + typeof Symbol.species + typeof Symbol.split + typeof Symbol.toPrimitive + typeof Symbol.toStringTag + typeof Symbol.unscopables",
    ),
    "symbolsymbolsymbolsymbolsymbolsymbolsymbolsymbolsymbolsymbolsymbolsymbolsymbol",
  )
}

///|
/// 20.4.3.1: `get Symbol.prototype.description` is an ACCESSOR, not a
/// method form. Node 24 exposes `get description` on the prototype and
/// undefined for a non-Symbol receiver; the engine matches that shape.
test "ch20(Symbol.prototype description): 20.4.3.1 (accessor)" {
  assert_eq(ev("Symbol('x').description"), "x")
  assert_eq(ev("Symbol().description"), "undefined")
  assert_eq(ev("Symbol.iterator.description"), "Symbol.iterator")
  assert_eq(
    ev("Object.getOwnPropertyDescriptor(Symbol.prototype, 'description').get.name"),
    "get description",
  )
}

///|
test "ch20(Symbol.prototype toString+valueOf): 20.4.3.3 / 20.4.3.4" {
  assert_eq(ev("typeof Symbol('x').valueOf()"), "symbol")
  assert_eq(ev("Symbol('x').valueOf().toString()"), "Symbol(x)")
  assert_eq(
    ev("Symbol.prototype.toString.call({})"),
    "ERR:Uncaught TypeError: Symbol.prototype.toString requires a symbol receiver",
  )
}

///|
test "ch20(Symbol.prototype @@toPrimitive): 20.4.3.5 hint is ignored" {
  assert_eq(
    ev("Symbol.prototype[Symbol.toPrimitive].call(Symbol('x'), 'default')"),
    "Symbol(x)",
  )
  assert_eq(
    ev(
      "Symbol.prototype[Symbol.toPrimitive].call(Symbol('x'), 'number').toString()",
    ),
    "Symbol(x)",
  )
}

// ---------------------------------------------------------------------------
// 20.5 Error family.

///|
test "ch20(Error constructor): 20.5.1.1 message + options.cause" {
  assert_eq(ev("new Error('boom').message"), "boom")
  assert_eq(ev("new Error().message"), "")
  assert_eq(ev("new Error('boom').toString()"), "Error: boom")
  assert_eq(ev("new Error().toString()"), "Error")
  assert_eq(ev("new Error('m', {cause: 42}).cause"), "42")
  assert_eq(ev("new Error(42).message"), "42")
}

///|
test "ch20(Error.prototype): 20.5.2 name/message/toString" {
  assert_eq(ev("Error.prototype.name"), "Error")
  assert_eq(ev("Error.prototype.message"), "")
  assert_eq(
    ev("Error.prototype.toString.call({name:'X', message:'y'})"),
    "X: y",
  )
}

///|
test "ch20(TypeError family): 20.5.3-20.5.7 per-type names" {
  assert_eq(ev("new TypeError('t').name"), "TypeError")
  assert_eq(ev("new TypeError('t').toString()"), "TypeError: t")
  assert_eq(ev("new RangeError('r').name"), "RangeError")
  assert_eq(ev("new URIError('u').name"), "URIError")
  assert_eq(ev("new EvalError('e').toString()"), "EvalError: e")
  assert_eq(ev("new SyntaxError('s').toString()"), "SyntaxError: s")
  assert_eq(ev("new ReferenceError('f').toString()"), "ReferenceError: f")
  assert_eq(ev("TypeError.prototype.name"), "TypeError")
}

///|
test "ch20(AggregateError): 20.5.8 errors + message + cause" {
  assert_eq(ev("new AggregateError([1,2], 'many').errors.join()"), "1,2")
  assert_eq(ev("new AggregateError([1], 'm').toString()"), "AggregateError: m")
  assert_eq(ev("new AggregateError([1], 'm', {cause: 9}).cause"), "9")
  assert_eq(ev("new AggregateError([], 'm').errors.length"), "0")
}

///|
test "ch20(Error instances): prototype chain and throwing" {
  assert_eq(ev("new TypeError() instanceof TypeError"), "true")
  assert_eq(ev("new RangeError() instanceof Error"), "true")
  assert_eq(ev("throw new RangeError('r')"), "ERR:Uncaught RangeError: r")
  // The engine does not propagate nested block completions, so read through a
  // variable (core limitation, see README "Completion values").
  assert_eq(
    ev(
      "let n = ''; try { throw new RangeError('r') } catch (e) { n = e.name } n",
    ),
    "RangeError",
  )
  assert_eq(ev("typeof new Error()"), "object")
}
