// White-box tests for clause 24 — Map / Set / WeakMap / WeakSet.

///|
test "ch24: Map basics and size" {
  assert_eq(
    ev("const m = new Map(); m.set('a', 1); m.set('b', 2); m.size"),
    "2",
  )
  assert_eq(ev("const m = new Map(); m.set('a', 1); m.get('a')"), "1")
  assert_eq(ev("const m = new Map(); m.set('a', 1); m.has('a')"), "true")
  assert_eq(
    ev("const m = new Map(); m.set('a', 1); m.delete('a'); m.size"),
    "0",
  )
  assert_eq(ev("const m = new Map(); m.set('a', 1); m.delete('b')"), "false")
  assert_eq(
    ev("const m = new Map(); m.set('a', 1); m.set('a', 9); m.get('a')"),
    "9",
  )
  assert_eq(
    ev("const m = new Map(); m.set('a',1); m.set('b',2); m.clear(); m.size"),
    "0",
  )
  assert_eq(ev("const m = new Map(); m.get('missing')"), "undefined")
}

///|
test "ch24: Map object-key identity regression" {
  assert_eq(
    ev(
      "const a = {}; const b = {}; const m = new Map(); m.set(a, 1); m.set(b, 2); m.size",
    ),
    "2",
  )
  assert_eq(
    ev(
      "const a = {}; const b = {}; const m = new Map(); m.set(a, 1); m.set(b, 2); m.get(a) + m.get(b)",
    ),
    "3",
  )
  assert_eq(
    ev("const a = {}; const m = new Map(); m.set(a, 1); m.get({})"),
    "undefined",
  )
  assert_eq(
    ev("const a = {}; const m = new Map(); m.set(a, 1); m.has(a)"),
    "true",
  )
  assert_eq(
    ev("const a = {}; const m = new Map(); m.set(a, 1); m.has({})"),
    "false",
  )
}

///|
test "ch24: Map constructor and iteration helpers" {
  assert_eq(
    ev("const m = new Map([['a',1],['b',2]]); m.get('a') + m.get('b')"),
    "3",
  )
  assert_eq(
    ev(
      "const m = new Map(); m.set('a',1); m.set('b',2); m.keys().toArray().length",
    ),
    "2",
  )
  assert_eq(
    ev(
      "const m = new Map(); m.set('a',1); m.set('b',2); m.values().toArray().length",
    ),
    "2",
  )
  assert_eq(ev("const m = new Map(); m.set('a',1); m.keys().next().value"), "a")
  assert_eq(
    ev(
      "const m = new Map(); m.set('a',1); m.set('b',2); let s = 0; m.forEach(function(v){ s = s + v }); s",
    ),
    "3",
  )
}

///|
test "ch24: Set dedup, size, iteration and forEach" {
  assert_eq(
    ev("const s = new Set(); s.add(1); s.add(2); s.add(1); s.size"),
    "2",
  )
  assert_eq(ev("const s = new Set(); s.add(1); s.has(1)"), "true")
  assert_eq(ev("const s = new Set(); s.add(1); s.has(2)"), "false")
  assert_eq(ev("const s = new Set(); s.add(1); s.delete(1); s.size"), "0")
  assert_eq(ev("const s = new Set([1,2,2,3]); s.size"), "3")
  assert_eq(ev("const s = new Set([1,2,3]); s.values().toArray().length"), "3")
  assert_eq(
    ev(
      "const s = new Set([1,2,3]); let t = 0; s.forEach(function(v){ t = t + v }); t",
    ),
    "6",
  )
}

///|
test "ch24: WeakMap object keys" {
  assert_eq(
    ev("const k = {}; const wm = new WeakMap(); wm.set(k, 5); wm.get(k)"),
    "5",
  )
  assert_eq(
    ev("const k = {}; const wm = new WeakMap(); wm.set(k, 5); wm.has(k)"),
    "true",
  )
  assert_eq(
    ev(
      "const k = {}; const wm = new WeakMap(); wm.set(k,5); wm.delete(k); wm.has(k)",
    ),
    "false",
  )
  assert_eq(
    ev("const k = {}; const wm = new WeakMap(); wm.set(k, 5); wm.get({})"),
    "undefined",
  )
}

///|
test "ch24: WeakSet object keys" {
  assert_eq(
    ev("const k = {}; const ws = new WeakSet(); ws.add(k); ws.has(k)"),
    "true",
  )
  assert_eq(
    ev(
      "const k = {}; const ws = new WeakSet(); ws.add(k); ws.delete(k); ws.has(k)",
    ),
    "false",
  )
  assert_eq(
    ev(
      "const a = {}; const b = {}; const ws = new WeakSet(); ws.add(a); ws.add(b); ws.has(a)",
    ),
    "true",
  )
}
