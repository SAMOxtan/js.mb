///|
/// Clause 27 white-box tests: Promise (27.1) + Iterator Helpers (27.2).
/// Async effects are observed through `eval_with_output`, which drains the
/// microtask job queue before assembling output (output lines, then completion
/// value). So `console.log(...)` inside a `.then` shows up in the string.
fn ev27(src : String) -> String {
  match eval(src) {
    Ok(s) => s
    Err(e) => "ERR:" + e
  }
}

///|
fn evout27(src : String) -> String {
  match eval_with_output(src) {
    Ok(s) => s
    Err(e) => "ERR:" + e
  }
}

// ---------------------------------------------------------------------------
// 27.1 Promise: construction, state, then / catch / finally.

///|
test "ch27(Promise): executor resolve then chain" {
  assert_eq(
    evout27("new Promise(r => r(1)).then(v => console.log(v + 1)); 0"),
    "2\n0",
  )
}

///|
test "ch27(Promise): resolve timing is a microtask (queue drains after sync)" {
  assert_eq(
    evout27(
      "console.log('a'); Promise.resolve().then(() => console.log('b')); console.log('c'); 0",
    ),
    "a\nc\nb\n0",
  )
}

///|
test "ch27(Promise): then returns a new promise that chains" {
  assert_eq(
    evout27(
      "Promise.resolve(1).then(v => v + 1).then(v => v * 10).then(v => console.log(v)); 0",
    ),
    "20\n0",
  )
}

///|
test "ch27(Promise): catch handles rejection" {
  assert_eq(
    evout27("Promise.reject('e').catch(e => console.log('caught ' + e)); 0"),
    "caught e\n0",
  )
}

///|
test "ch27(Promise): then rejection handler is the second argument" {
  assert_eq(
    evout27(
      "Promise.reject('x').then(v => console.log('ok'), e => console.log('rej ' + e)); 0",
    ),
    "rej x\n0",
  )
}

///|
test "ch27(Promise): throwing handler rejects the derived promise" {
  assert_eq(
    evout27(
      "Promise.resolve(1).then(() => { throw 'boom' }).catch(e => console.log(e)); 0",
    ),
    "boom\n0",
  )
}

///|
test "ch27(Promise): executor throw rejects the promise" {
  assert_eq(
    evout27(
      "new Promise(() => { throw 'bad' }).catch(e => console.log('c ' + e)); 0",
    ),
    "c bad\n0",
  )
}

///|
test "ch27(Promise): finally runs and passes through" {
  assert_eq(
    evout27(
      "Promise.resolve(7).finally(() => console.log('fin')).then(v => console.log('v' + v)); 0",
    ),
    "fin\nv7\n0",
  )
}

///|
test "ch27(Promise): resolve of a promise returns it unchanged" {
  assert_eq(
    ev27("let p = Promise.resolve(1); Promise.resolve(p) === p"),
    "true",
  )
}

// ---------------------------------------------------------------------------
// 27.1.5 Promise combinators.

///|
test "ch27(Promise.all): collects values in order" {
  assert_eq(
    evout27(
      "Promise.all([Promise.resolve(1), Promise.resolve(2), 3]).then(a => console.log(a.join(','))); 0",
    ),
    "1,2,3\n0",
  )
}

///|
test "ch27(Promise.all): rejects on first rejection" {
  assert_eq(
    evout27(
      "Promise.all([Promise.resolve(1), Promise.reject('bad')]).catch(e => console.log('err ' + e)); 0",
    ),
    "err bad\n0",
  )
}

///|
test "ch27(Promise.allSettled): records status of each" {
  assert_eq(
    evout27(
      "Promise.allSettled([Promise.resolve(1), Promise.reject('x')]).then(a => console.log(a.map(r => r.status).join(','))); 0",
    ),
    "fulfilled,rejected\n0",
  )
}

///|
test "ch27(Promise.race): first settled wins" {
  assert_eq(
    evout27(
      "Promise.race([Promise.resolve('fast'), new Promise(r => r('slow'))]).then(v => console.log(v)); 0",
    ),
    "fast\n0",
  )
}

///|
test "ch27(Promise.any): first fulfillment wins" {
  assert_eq(
    evout27(
      "Promise.any([Promise.reject('a'), Promise.resolve('ok')]).then(v => console.log(v)); 0",
    ),
    "ok\n0",
  )
}

///|
test "ch27(Promise.any): all rejected -> AggregateError with errors" {
  assert_eq(
    evout27(
      "Promise.any([Promise.reject('a'), Promise.reject('b')]).catch(e => console.log(e.errors.length)); 0",
    ),
    "2\n0",
  )
}

// ---------------------------------------------------------------------------
// 27.2 Iterator Helpers.

///|
test "ch27(Iterator.from + map): doubles and toArray" {
  assert_eq(
    ev27("Iterator.from([1,2,3]).map(x => x * 2).toArray().join(',')"),
    "2,4,6",
  )
}

///|
test "ch27(Iterator.filter): keeps matching" {
  assert_eq(
    ev27(
      "Iterator.from([1,2,3,4]).filter(x => x % 2 === 0).toArray().join(',')",
    ),
    "2,4",
  )
}

///|
test "ch27(Iterator.take): first n" {
  assert_eq(
    ev27("Iterator.from([1,2,3,4,5]).take(2).toArray().join(',')"),
    "1,2",
  )
}

///|
test "ch27(Iterator.drop): skips n" {
  assert_eq(
    ev27("Iterator.from([1,2,3,4,5]).drop(3).toArray().join(',')"),
    "4,5",
  )
}

///|
test "ch27(Iterator.flatMap): flattens mapped arrays" {
  assert_eq(
    ev27("Iterator.from([1,2,3]).flatMap(x => [x, x * 10]).toArray().join(',')"),
    "1,10,2,20,3,30",
  )
}

///|
test "ch27(Iterator.reduce): with and without initial value" {
  assert_eq(ev27("Iterator.from([1,2,3,4]).reduce((a, b) => a + b, 0)"), "10")
  assert_eq(ev27("Iterator.from([1,2,3,4]).reduce((a, b) => a + b)"), "10")
}

///|
test "ch27(Iterator.forEach): visits each element" {
  assert_eq(
    evout27("Iterator.from([1,2]).forEach(x => console.log(x)); 0"),
    "1\n2\n0",
  )
}

///|
test "ch27(Iterator.some/every/find): predicates and lookup" {
  assert_eq(ev27("Iterator.from([1,2,3]).some(x => x > 2)"), "true")
  assert_eq(ev27("Iterator.from([1,2,3]).every(x => x > 0)"), "true")
  assert_eq(ev27("Iterator.from([1,2,3]).find(x => x > 1)"), "2")
}

///|
test "ch27(Iterator.from): accepts a string source" {
  assert_eq(ev27("Iterator.from('abc').toArray().join('-')"), "a-b-c")
}
