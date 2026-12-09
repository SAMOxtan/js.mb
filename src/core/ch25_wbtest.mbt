///|
/// 25 Structured Data — JSON parse/stringify, ArrayBuffer, DataView, Atomics.
/// Behaviour is exercised at the JS level through `ev` (core_wbtest.mbt).

// ---------------------------------------------------------------------------
// 25.1 JSON.parse — real recursive-descent parser.

test "ch25j: parse scalars" {
  assert_eq(ev("JSON.parse('123')"), "123")
  assert_eq(ev("JSON.parse('-1.5')"), "-1.5")
  assert_eq(ev("JSON.parse('1e3')"), "1000")
  assert_eq(ev("JSON.parse('true')"), "true")
  assert_eq(ev("JSON.parse('false')"), "false")
  assert_eq(ev("JSON.parse('null')"), "null")
  assert_eq(ev("JSON.parse('\"hi\"')"), "hi")
}

///|
test "ch25j: parse arrays and objects" {
  assert_eq(ev("JSON.parse('[1,2,3]').join(',')"), "1,2,3")
  assert_eq(ev("JSON.parse('{\"a\":1,\"b\":[2,3]}').b[1]"), "3")
  assert_eq(ev("JSON.parse('{\"x\":{\"y\":9}}').x.y"), "9")
  assert_eq(ev("JSON.parse('[]').length"), "0")
  assert_eq(ev("JSON.parse('{}').toString()"), "[object Object]")
}

///|
test "ch25j: parse rejects invalid input with SyntaxError" {
  assert_eq(
    ev("JSON.parse('nul')"),
    "ERR:Uncaught SyntaxError: Unexpected token in JSON",
  )
  assert_eq(
    ev("JSON.parse('123abc')"),
    "ERR:Uncaught SyntaxError: Unexpected non-whitespace character after JSON at position 3",
  )
}

// ---------------------------------------------------------------------------
// 25.1 JSON.stringify — replacer / space / toJSON / circular.

///|
test "ch25j: stringify basics" {
  assert_eq(ev("JSON.stringify({a:1,b:[2,3]})"), "{\"a\":1,\"b\":[2,3]}")
  assert_eq(ev("JSON.stringify([1,'x',true,null])"), "[1,\"x\",true,null]")
  assert_eq(ev("JSON.stringify(42)"), "42")
  assert_eq(ev("JSON.stringify('hi')"), "\"hi\"")
  assert_eq(ev("JSON.stringify(undefined)"), "undefined")
}

///|
test "ch25j: stringify replacer function and array" {
  assert_eq(
    ev("JSON.stringify({a:1,b:2}, (k,v)=> k==='b' ? undefined : v)"),
    "{\"a\":1}",
  )
  assert_eq(ev("JSON.stringify({a:1,b:2,c:3}, ['a','c'])"), "{\"a\":1,\"c\":3}")
}

///|
test "ch25j: stringify space indentation" {
  assert_eq(ev("JSON.stringify({a:1}, null, 2)"), "{\n  \"a\": 1\n}")
}

///|
test "ch25j: stringify honours toJSON" {
  assert_eq(ev("JSON.stringify({x:1, toJSON(){ return 'hi' }})"), "\"hi\"")
}

///|
test "ch25j: stringify throws on circular structure" {
  assert_eq(
    ev("let a={}; a.self=a; JSON.stringify(a)"),
    "ERR:Uncaught TypeError: Converting circular structure to JSON",
  )
}

///|
test "ch25j: stringify escapes and round-trips" {
  assert_eq(ev("JSON.stringify('a\\nb').length"), "6")
  assert_eq(ev("JSON.parse(JSON.stringify({a:[1,2],b:'x'})).b"), "x")
  assert_eq(ev("JSON.parse(JSON.stringify([1,2,3])).join(',')"), "1,2,3")
}

// ---------------------------------------------------------------------------
// 25.2 ArrayBuffer.

///|
test "ch25b: ArrayBuffer length, slice, isView" {
  assert_eq(ev("new ArrayBuffer(8).byteLength"), "8")
  assert_eq(ev("new ArrayBuffer(8).slice(2,5).byteLength"), "3")
  assert_eq(ev("ArrayBuffer.isView(new Int8Array(2))"), "true")
  assert_eq(ev("ArrayBuffer.isView(new DataView(new ArrayBuffer(4)))"), "true")
  assert_eq(ev("ArrayBuffer.isView({})"), "false")
}

// ---------------------------------------------------------------------------
// 25.4 DataView.

///|
test "ch25d: integer read/write big-endian and little-endian" {
  assert_eq(
    ev(
      "let dv=new DataView(new ArrayBuffer(8)); dv.setInt32(0, 305419896); dv.getInt32(0)",
    ),
    "305419896",
  )
  assert_eq(
    ev(
      "let dv=new DataView(new ArrayBuffer(8)); dv.setInt16(0, 258, true); dv.getInt16(0, true)",
    ),
    "258",
  )
  // little-endian 0x0102 lays bytes 02 01, big-endian read gives 0x0201 = 513
  assert_eq(
    ev(
      "let dv=new DataView(new ArrayBuffer(8)); dv.setInt16(0, 258, true); dv.getUint16(0)",
    ),
    "513",
  )
  assert_eq(
    ev(
      "let dv=new DataView(new ArrayBuffer(8)); dv.setUint8(0, 200); dv.getUint8(0)",
    ),
    "200",
  )
  assert_eq(
    ev(
      "let dv=new DataView(new ArrayBuffer(8)); dv.setInt8(0, -1); dv.getInt8(0)",
    ),
    "-1",
  )
}

///|
test "ch25d: float read/write" {
  assert_eq(
    ev(
      "let dv=new DataView(new ArrayBuffer(8)); dv.setFloat64(0, 3.5); dv.getFloat64(0)",
    ),
    "3.5",
  )
  assert_eq(
    ev(
      "let dv=new DataView(new ArrayBuffer(8)); dv.setFloat32(0, 2.5); dv.getFloat32(0)",
    ),
    "2.5",
  )
}

///|
test "ch25d: byteOffset / byteLength and RangeError" {
  assert_eq(
    ev(
      "let dv=new DataView(new ArrayBuffer(8),2,4); dv.byteOffset+'/'+dv.byteLength",
    ),
    "2/4",
  )
  assert_eq(
    ev("let dv=new DataView(new ArrayBuffer(4)); dv.getInt32(2)"),
    "ERR:Uncaught RangeError: Offset is outside the bounds of the DataView",
  )
}

// ---------------------------------------------------------------------------
// 25.5 Atomics.

///|
test "ch25a: store / load round-trip" {
  assert_eq(
    ev("let a=new Int32Array(2); Atomics.store(a,0,42); Atomics.load(a,0)"),
    "42",
  )
}

///|
test "ch25a: add / sub return old value" {
  assert_eq(
    ev(
      "let a=new Int32Array(2); Atomics.store(a,0,10); let o=Atomics.add(a,0,5); o+','+Atomics.load(a,0)",
    ),
    "10,15",
  )
  assert_eq(
    ev(
      "let a=new Int32Array(2); Atomics.store(a,0,10); let o=Atomics.sub(a,0,3); o+','+Atomics.load(a,0)",
    ),
    "10,7",
  )
}

///|
test "ch25a: bitwise and / or / xor" {
  assert_eq(
    ev(
      "let a=new Int32Array(1); Atomics.store(a,0,6); Atomics.and(a,0,3); Atomics.load(a,0)",
    ),
    "2",
  )
  assert_eq(
    ev(
      "let a=new Int32Array(1); Atomics.store(a,0,6); Atomics.or(a,0,1); Atomics.load(a,0)",
    ),
    "7",
  )
  assert_eq(
    ev(
      "let a=new Int32Array(1); Atomics.store(a,0,6); Atomics.xor(a,0,3); Atomics.load(a,0)",
    ),
    "5",
  )
}

///|
test "ch25a: exchange and compareExchange" {
  assert_eq(
    ev(
      "let a=new Int32Array(1); Atomics.store(a,0,5); let o=Atomics.exchange(a,0,9); o+','+Atomics.load(a,0)",
    ),
    "5,9",
  )
  assert_eq(
    ev(
      "let a=new Int32Array(1); Atomics.store(a,0,7); let o=Atomics.compareExchange(a,0,7,9); o+','+Atomics.load(a,0)",
    ),
    "7,9",
  )
  assert_eq(
    ev(
      "let a=new Int32Array(1); Atomics.store(a,0,7); let o=Atomics.compareExchange(a,0,3,9); o+','+Atomics.load(a,0)",
    ),
    "7,7",
  )
}

///|
test "ch25a: isLockFree" {
  assert_eq(ev("Atomics.isLockFree(4)"), "true")
  assert_eq(ev("Atomics.isLockFree(8)"), "true")
  assert_eq(ev("Atomics.isLockFree(3)"), "false")
}

// Regression: DataView uint32/int32 full 32-bit range (both endiannesses).

///|
test "ch25d: DataView uint32/int32 full range" {
  assert_eq(
    ev(
      "let dv=new DataView(new ArrayBuffer(4)); dv.setUint32(0,4294967295); dv.getUint32(0)",
    ),
    "4294967295",
  )
  assert_eq(
    ev(
      "let dv=new DataView(new ArrayBuffer(4)); dv.setInt32(0,4294967295); dv.getInt32(0)",
    ),
    "-1",
  )
  assert_eq(
    ev(
      "let dv=new DataView(new ArrayBuffer(4)); dv.setInt32(0,-1,true); dv.getInt32(0,true)",
    ),
    "-1",
  )
  assert_eq(
    ev(
      "let dv=new DataView(new ArrayBuffer(4)); dv.setUint32(0,4294967295,true); dv.getUint32(0,true)",
    ),
    "4294967295",
  )
}
