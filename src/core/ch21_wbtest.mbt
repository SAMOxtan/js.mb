// White-box tests for clause 21 — Number / Math / BigInt / Date.

///|
test "ch21: Number statics and prototype methods" {
  assert_eq(ev("Number.isInteger(5)"), "true")
  assert_eq(ev("Number.isInteger(5.5)"), "false")
  assert_eq(ev("Number.isSafeInteger(9007199254740991)"), "true")
  assert_eq(ev("Number.isSafeInteger(9007199254740992)"), "false")
  assert_eq(ev("Number.isFinite(1)"), "true")
  assert_eq(ev("Number.isFinite(Infinity)"), "false")
  assert_eq(ev("Number.isNaN(NaN)"), "true")
  assert_eq(ev("Number.parseInt('42px')"), "42")
  assert_eq(ev("Number.parseFloat('3.14abc')"), "3.14")
  assert_eq(ev("(255).toString(16)"), "ff")
  assert_eq(ev("(255).toString(2)"), "11111111")
  assert_eq(ev("(3.14159).toFixed(2)"), "3.14")
  assert_eq(ev("(5).toFixed(1)"), "5.0")
  assert_eq(ev("Number('12')"), "12")
  assert_eq(ev("Number.MAX_SAFE_INTEGER"), "9007199254740991")
}

///|
test "ch21: Number wrapper stores primitive" {
  assert_eq(ev("new Number(5).valueOf()"), "5")
  assert_eq(ev("new Number(5).toString()"), "5")
  assert_eq(ev("new Number(2).valueOf() + 3"), "5")
}

///|
test "ch21: Math numeric boundaries" {
  assert_eq(ev("Math.abs(-7)"), "7")
  assert_eq(ev("Math.floor(3.7)"), "3")
  assert_eq(ev("Math.ceil(3.2)"), "4")
  assert_eq(ev("Math.trunc(-4.7)"), "-4")
  assert_eq(ev("Math.round(2.5)"), "3")
  assert_eq(ev("Math.sign(-3)"), "-1")
  assert_eq(ev("Math.max(1,2,3)"), "3")
  assert_eq(ev("Math.min(1,2,3)"), "1")
  assert_eq(ev("Math.pow(2,10)"), "1024")
  assert_eq(ev("Math.floor(Math.sqrt(16))"), "4")
  assert_eq(ev("Math.clz32(1)"), "31")
  assert_eq(ev("Math.clz32(0)"), "32")
  assert_eq(ev("Math.imul(3,4)"), "12")
  assert_eq(ev("Math.fround(1.5)"), "1.5")
}

///|
test "ch21: BigInt constructor and radix toString" {
  assert_eq(ev("BigInt(42)"), "42")
  assert_eq(ev("BigInt('123')"), "123")
  assert_eq(ev("BigInt(255).toString(16)"), "ff")
  assert_eq(ev("typeof BigInt(1)"), "bigint")
}

///|
test "ch21: Date fixed-input formatting" {
  assert_eq(ev("Date.now()"), "1700000000000")
  assert_eq(ev("new Date(0).toISOString()"), "1970-01-01T00:00:00.000Z")
  assert_eq(ev("new Date(0).getUTCFullYear()"), "1970")
  assert_eq(ev("new Date('2020-01-15T00:00:00').getFullYear()"), "2020")
  assert_eq(ev("new Date('2020-01-15T00:00:00').getMonth()"), "0")
  assert_eq(ev("new Date('2020-01-15T00:00:00').getDate()"), "15")
  assert_eq(ev("new Date(2020, 0, 15).getFullYear()"), "2020")
}
