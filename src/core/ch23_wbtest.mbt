///|
/// 23 Indexed Collections — Array extension methods and TypedArray.
/// Behaviour is exercised at the JS level through `ev` (core_wbtest.mbt).

// ---------------------------------------------------------------------------
// 23.1.3 Array.prototype extension methods.

test "ch23a: reduceRight folds right-to-left" {
  assert_eq(ev("[1,2,3,4].reduceRight((a,b)=>a-b)"), "-2")
  assert_eq(ev("[1,2,3].reduceRight((a,b)=>a+''+b)"), "321")
  assert_eq(ev("[].reduceRight((a,b)=>a+b, 10)"), "10")
}

///|
test "ch23a: findLast and findLastIndex" {
  assert_eq(ev("[1,2,3,4,5].findLast(x=>x<4)"), "3")
  assert_eq(ev("[1,2,3,4,5].findLastIndex(x=>x<4)"), "2")
  assert_eq(ev("[].findLast(x=>true)"), "undefined")
  assert_eq(ev("[].findLastIndex(x=>true)"), "-1")
}

///|
test "ch23a: flatMap maps then flattens one level" {
  assert_eq(ev("[1,2,3].flatMap(x=>[x,x*2]).join(',')"), "1,2,2,4,3,6")
  assert_eq(ev("[1,2,3].flatMap(x=>x*10).join(',')"), "10,20,30")
}

///|
test "ch23a: copyWithin copies a range in place" {
  assert_eq(ev("[1,2,3,4,5].copyWithin(0,3).join(',')"), "4,5,3,4,5")
  assert_eq(
    ev("let a=[1,2,3,4,5]; a.copyWithin(1,0,2); a.join(',')"),
    "1,1,2,4,5",
  )
}

///|
test "ch23a: splice mutates and returns removed" {
  assert_eq(
    ev("let a=[1,2,3,4,5]; let r=a.splice(1,2,'x','y','z'); a.join(',')"),
    "1,x,y,z,4,5",
  )
  assert_eq(ev("let a=[1,2,3,4,5]; a.splice(1,2,'x','y','z').join(',')"), "2,3")
  assert_eq(ev("let a=[1,2,3]; a.splice(1).join(',')"), "2,3")
}

///|
test "ch23a: toReversed / toSorted / toSpliced / with are non-mutating" {
  assert_eq(
    ev("let a=[1,2,3]; let b=a.toReversed(); a.join(',')+'|'+b.join(',')"),
    "1,2,3|3,2,1",
  )
  assert_eq(
    ev("let a=[3,1,2]; let b=a.toSorted(); a.join(',')+'|'+b.join(',')"),
    "3,1,2|1,2,3",
  )
  assert_eq(
    ev("let a=[1,2,3]; let b=a.toSpliced(1,1,'x'); a.join(',')+'|'+b.join(',')"),
    "1,2,3|1,x,3",
  )
  assert_eq(
    ev("let a=[1,2,3]; let b=a.with(1,9); a.join(',')+'|'+b.join(',')"),
    "1,2,3|1,9,3",
  )
}

///|
test "ch23a: sort honours comparator" {
  assert_eq(ev("[3,1,2].sort((a,b)=>a-b).join(',')"), "1,2,3")
  assert_eq(ev("[3,1,2].sort((a,b)=>b-a).join(',')"), "3,2,1")
  assert_eq(ev("[10,9,1,100].sort().join(',')"), "1,10,100,9")
}

///|
test "ch23a: indexOf / lastIndexOf honour fromIndex" {
  assert_eq(ev("[1,2,3,2,1].indexOf(2)"), "1")
  assert_eq(ev("[1,2,3,2,1].indexOf(2,2)"), "3")
  assert_eq(ev("[1,2,3,2,1].lastIndexOf(2)"), "3")
  assert_eq(ev("[1,2,3,2,1].lastIndexOf(2,2)"), "1")
  assert_eq(ev("[1,2,3].indexOf(9)"), "-1")
}

///|
test "ch23a: includes honours fromIndex" {
  assert_eq(ev("[1,2,3].includes(2)"), "true")
  assert_eq(ev("[1,2,3].includes(1,1)"), "false")
  assert_eq(ev("[1,2,3].includes(4)"), "false")
}

///|
test "ch23a: Array.of builds from arguments" {
  assert_eq(ev("Array.of(1,2,3).join(',')"), "1,2,3")
  assert_eq(ev("Array.of(7).join(',')"), "7")
  assert_eq(ev("Array.of().length"), "0")
}

///|
test "ch23a: Array.from with iterable and mapFn and arraylike" {
  assert_eq(ev("Array.from([1,2,3]).join(',')"), "1,2,3")
  assert_eq(ev("Array.from([1,2,3], x=>x*x).join(',')"), "1,4,9")
  assert_eq(ev("Array.from({length:3}, (v,i)=>i*2).join(',')"), "0,2,4")
  assert_eq(
    ev("let o={length:2}; o[0]='a'; o[1]='b'; Array.from(o).join(',')"),
    "a,b",
  )
}

// ---------------------------------------------------------------------------
// 23.2 TypedArray.

///|
test "ch23t: constructors from length, array, buffer" {
  assert_eq(ev("new Int8Array(3).length"), "3")
  assert_eq(ev("new Int8Array([1,2,3]).join(',')"), "1,2,3")
  assert_eq(ev("new Int32Array(new ArrayBuffer(16)).length"), "4")
  assert_eq(ev("new Int32Array(new ArrayBuffer(16), 8).length"), "2")
}

///|
test "ch23t: numeric element conversion on construction" {
  // Int8 wraps to signed 8-bit.
  assert_eq(ev("new Int8Array([1,2,300,-1]).join(',')"), "1,2,44,-1")
  // Uint8 wraps modulo 256.
  assert_eq(ev("new Uint8Array([1,-1,256,300]).join(',')"), "1,255,0,44")
  // Uint8Clamped clamps.
  assert_eq(ev("new Uint8ClampedArray([-5,300]).join(',')"), "0,255")
  // Float keeps fractional values.
  assert_eq(ev("new Float64Array([1.5,2.5]).join(',')"), "1.5,2.5")
  assert_eq(ev("new Int16Array([70000]).join(',')"), "4464")
}

///|
test "ch23t: byteLength / byteOffset / BYTES_PER_ELEMENT" {
  assert_eq(ev("new Int8Array(4).byteLength"), "4")
  assert_eq(ev("new Int32Array(4).byteLength"), "16")
  assert_eq(ev("new Float64Array(2).byteLength"), "16")
  assert_eq(ev("new Int32Array(4).byteOffset"), "0")
  assert_eq(ev("Int8Array.BYTES_PER_ELEMENT"), "1")
  assert_eq(ev("Int16Array.BYTES_PER_ELEMENT"), "2")
  assert_eq(ev("Int32Array.BYTES_PER_ELEMENT"), "4")
  assert_eq(ev("Float64Array.BYTES_PER_ELEMENT"), "8")
}

///|
test "ch23t: element read/write through get/set" {
  assert_eq(ev("let a=new Int8Array(3); a[0]=5; a[1]=-3; a[0]+a[1]"), "2")
  assert_eq(ev("let a=new Float64Array(1); a[0]=3.25; a[0]"), "3.25")
}

///|
test "ch23t: subarray and slice copy ranges" {
  assert_eq(ev("new Int8Array([1,2,3,4]).subarray(1,3).join(',')"), "2,3")
  assert_eq(ev("new Int8Array([1,2,3,4]).slice(1,3).join(',')"), "2,3")
  assert_eq(ev("new Int8Array([1,2,3,4]).slice(-2).join(',')"), "3,4")
}

///|
test "ch23t: set copies source into range" {
  assert_eq(
    ev("let a=new Int8Array(4); a.set([7,8],1); a.join(',')"),
    "0,7,8,0",
  )
}

///|
test "ch23t: fill fills range" {
  assert_eq(ev("new Int8Array(3).fill(9).join(',')"), "9,9,9")
  assert_eq(ev("new Int8Array([1,2,3,4]).fill(0,1,3).join(',')"), "1,0,0,4")
}

///|
test "ch23t: forEach / map / filter / reduce" {
  assert_eq(ev("let s=0; new Int8Array([1,2,3]).forEach(x=>{s+=x}); s"), "6")
  assert_eq(ev("new Int8Array([1,2,3]).map(x=>x*2).join(',')"), "2,4,6")
  assert_eq(ev("new Int8Array([1,2,3,4]).filter(x=>x%2==0).join(',')"), "2,4")
  assert_eq(ev("new Int8Array([1,2,3,4]).reduce((a,b)=>a+b)"), "10")
  assert_eq(ev("new Int8Array([1,2,3]).reduce((a,b)=>a+b, 100)"), "106")
}

///|
test "ch23t: join / indexOf / includes" {
  assert_eq(ev("new Int8Array([1,2,3]).join('-')"), "1-2-3")
  assert_eq(ev("new Int8Array([1,2,3]).indexOf(2)"), "1")
  assert_eq(ev("new Int8Array([1,2,3]).indexOf(9)"), "-1")
  assert_eq(ev("new Int8Array([1,2,3]).includes(3)"), "true")
  assert_eq(ev("new Int8Array([1,2,3]).includes(9)"), "false")
}

///|
test "ch23t: TypedArray.from and TypedArray.of" {
  assert_eq(ev("Int8Array.from([1,2,3]).join(',')"), "1,2,3")
  assert_eq(ev("Int8Array.of(4,5,6).join(',')"), "4,5,6")
  assert_eq(ev("Float64Array.from([1,2], x=>x/2).join(',')"), "0.5,1")
}

// Regression: full 32-bit range (not truncated at 2^31 by 32-bit Int paths).

///|
test "ch23t: Int32/Uint32 full-range conversion" {
  assert_eq(ev("new Uint32Array([4294967295]).join(',')"), "4294967295")
  assert_eq(ev("new Int32Array([4294967295]).join(',')"), "-1")
  assert_eq(ev("new Uint32Array([-1]).join(',')"), "4294967295")
  assert_eq(ev("new Int32Array([-1]).join(',')"), "-1")
  assert_eq(ev("new Uint16Array([70000]).join(',')"), "4464")
  assert_eq(ev("new Int16Array([70000]).join(',')"), "4464")
}

// Buffer-backed construction reads initial bytes (little-endian) correctly.

///|
test "ch23t: buffer-backed construction read" {
  assert_eq(
    ev(
      "let b=new ArrayBuffer(8); let dv=new DataView(b); dv.setFloat64(0,1.5,true); new Float64Array(b)[0]",
    ),
    "1.5",
  )
  assert_eq(
    ev(
      "let b=new ArrayBuffer(4); let dv=new DataView(b); dv.setInt32(0,123456,true); new Int32Array(b)[0]",
    ),
    "123456",
  )
}

///|
test "ch23a: reduce re-reads length when a callback truncates the array" {
  assert_eq(
    ev(
      "var arr = [1,2,3,4,5];\n" +
      "arr.reduce(function(prev, cur) { arr.length = 2; return prev + cur; })",
    ),
    "3",
  )
}

///|
test "ch23a: reduceRight skips indices removed by a truncating callback" {
  assert_eq(
    ev(
      "var arr = [1,2,3,4,5];\n" +
      "arr.reduceRight(function(prev, cur) { arr.length = 2; return prev + cur; })",
    ),
    "12",
  )
}
