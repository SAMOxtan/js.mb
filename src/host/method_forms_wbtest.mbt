// Regression guard for I-001 (15.6 Method Definitions / 12.2.6
// PropertyDefinition / 15.7 ClassElement). These cases come directly
// from the CI failure manifest ci_failures_48525241131.json.gz and must
// stay green: the parser used to reject `*`, `async`, `async *` method
// prefixes and computed accessor names with `invalid property name '*'`.
// Generator/async runtime behaviour beyond function creation is a
// separate ledger item (COMPAT.md), deliberately not asserted here.

///|
test "method-forms: 15.6 object: four method forms parse and are functions" {
  assert_eq(
    eval_t262(
      "function __ck(c,m){if(!c)throw new Error(m||'method-forms regression')}\nvar o={ plain(){}, * g(){}, async a(){}, async * ag(){} };\n__ck(typeof o.plain==='function'&&typeof o.g==='function'&&typeof o.a==='function'&&typeof o.ag==='function');\n",
    ),
    "OK",
  )
}

///|
test "method-forms: 15.7 class: static async generator method with abrupt default parameter" {
  assert_eq(
    eval_t262(
      "function __ck(c,m){if(!c)throw new Error(m||'method-forms regression')}\nvar n=0;\nclass C { static async *m(_=(function(){throw new Test262ErrorT()})()) { n=n+1 } }\nfunction Test262ErrorT(){}\nvar threw=false;\ntry { C.m() } catch(e) { threw=true }\n__ck(threw,'default param did not throw'); __ck(n===0,'body ran');\n",
    ),
    "OK",
  )
}

///|
test "method-forms: 15.7 class: generator / async / async-generator methods" {
  assert_eq(
    eval_t262(
      "function __ck(c,m){if(!c)throw new Error(m||'method-forms regression')}\nclass K { * g(){} async a(){} async * ag(){} static * sg(){} static async sa(){} }\n__ck(typeof K.prototype.g==='function'&&typeof K.prototype.a==='function');\n__ck(typeof K.prototype.ag==='function'&&typeof K.sg==='function'&&typeof K.sa==='function');\n",
    ),
    "OK",
  )
}

///|
test "method-forms: 12.2.6 computed getter and setter" {
  assert_eq(
    eval_t262(
      "function __ck(c,m){if(!c)throw new Error(m||'method-forms regression')}\nvar k='x', calls=0;\nvar o={ get [k](){ return 7 }, set [k](v){ calls=v } };\n__ck(o.x===7,'computed getter'); o.x=3; __ck(calls===3,'computed setter');\n",
    ),
    "OK",
  )
}

///|
test "method-forms: 12.2.6 computed accessor key evaluated once" {
  assert_eq(
    eval_t262(
      "function __ck(c,m){if(!c)throw new Error(m||'method-forms regression')}\nvar hits=0; function key(){ hits=hits+1; return 'a' }\nvar o={ get [key()](){ return 1 } };\n__ck(o.a===1); __ck(hits===1,'key evaluated more than once');\n",
    ),
    "OK",
  )
}

///|
test "method-forms: 12.2.6 `async()` names a method, not a modifier" {
  assert_eq(
    eval_t262(
      "function __ck(c,m){if(!c)throw new Error(m||'method-forms regression')}\nvar o={ async(){ return 5 } };\n__ck(o.async()===5);\n",
    ),
    "OK",
  )
}

///|
test "method-forms: 12.2.6 `async: 1` / shorthand `async` are properties" {
  assert_eq(
    eval_t262(
      "function __ck(c,m){if(!c)throw new Error(m||'method-forms regression')}\nvar async=9; var o={ async: 1, async };\n__ck(o.async===9,'last shorthand wins');\n",
    ),
    "OK",
  )
}

///|
test "method-forms: 12.2.6 mixed __proto__ forms (permitted duplicates)" {
  assert_eq(
    eval_t262(
      "function __ck(c,m){if(!c)throw new Error(m||'method-forms regression')}\nvar o={ __proto__:null, ['__proto']:null, __proto__(){}, * __proto__(){}, async __proto__(){}, async * __proto__(){}, get __proto__(){return 33} };\n__ck(o.__proto__===33,'getter wins');\n",
    ),
    "OK",
  )
}

///|
test "method-forms: 15.6 async method returns a promise (is_async reaches Func)" {
  assert_eq(
    eval_t262(
      "function __ck(c,m){if(!c)throw new Error(m||'method-forms regression')}\nvar o={ async a(){ return 1 } };\nvar p=o.a();\n__ck(typeof p.then==='function','async method must return a promise');\n",
    ),
    "OK",
  )
}

///|
test "method-forms: 15.7 get/set after a modifier prefix is a named method" {
  assert_eq(
    eval_t262(
      "function __ck(c,m){if(!c)throw new Error(m||'method-forms regression')}\nclass A { async *get(){} }\n__ck(typeof A.prototype.get==='function');\n",
    ),
    "OK",
  )
}
