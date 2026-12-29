///|
/// R9 regression suite: the ordinary object internal methods from 10.1 and
/// the Property Descriptor specification type from 6.2.6. Each test pins a
/// root cause that a whole cluster of test262 cases depended on; they are
/// deliberately small enough to fail fast when any one internal method is
/// bypassed by a built-in fast path again.

///|
/// 10.1.10 [[Delete]] / 9.3.3: `length` and `name` of a built-in function
/// are configurable. Deleting them must remove the own derived property and
/// let the lookup continue on Function.prototype (not silently no-op).
/// 20.2.4.1/20.2.4.2 put length = 0 and name = "" ON Function.prototype,
/// so the post-delete read is 0 / "" rather than undefined (Node 24).
test "R9(delete): built-in function derived length/name are removable" {
  assert_eq(
    ev(
      "var d=Object.keys; delete d.length; String(Object.hasOwn(d,'length'))+'|'+String(d.length)",
    ),
    "false|0",
  )
  assert_eq(
    ev(
      "var d=Object.keys; delete d.name; String(Object.hasOwn(d,'name'))+'|'+String(d.name)",
    ),
    "false|",
  )
  assert_eq(
    ev(
      "String(Reflect.deleteProperty(Object.keys,'length'))+'|'+String(Object.hasOwn(Object.keys,'length'))",
    ),
    "true|false",
  )
}

///|
/// 10.1.10: the same operation on an ordinary function is a REAL Map
/// deletion. The pre-R9 `delete_prop(rt, obj_id_of(v), ...)` received -1
/// for every VFunc and returned true without removing anything.
test "R9(delete): user function and plain object own properties" {
  assert_eq(
    ev(
      "var f=function(a,b){}; delete f.length; String(Object.hasOwn(f,'length'))+'|'+String(f.length)",
    ),
    "false|0",
  )
  assert_eq(
    ev("var f=function g(){}; delete f.name; String(Object.hasOwn(f,'name'))"),
    "false",
  )
  assert_eq(
    ev("var o={a:1}; delete o.a; String(Object.hasOwn(o,'a'))"),
    "false",
  )
}

///|
/// 10.1.6.3: a non-configurable property cannot be deleted; the hidden
/// attribute record must not be dropped along with the value.
test "R9(delete): non-configurable property is retained" {
  assert_eq(
    ev(
      "var o={}; Object.defineProperty(o,'x',{value:1,configurable:false}); String(delete o.x)+'|'+String(o.x)",
    ),
    "false|1",
  )
  assert_eq(
    ev(
      "String(delete RegExp.prototype.global)+'|'+String(Object.hasOwn(RegExp.prototype,'global'))",
    ),
    "true|false",
  )
}

///|
/// 10.1.9 [[Set]]: a non-writable data property rejects the write.
/// propertyHelper.js `isWritable()` probes exactly this with an assignment
/// followed by a revert; the old unconditional set_value_prop made every
/// verifyProperty(..., 'length', ...) assertion fail.
test "R9(set): non-writable data property ignores the write" {
  assert_eq(
    ev(
      "var f=function g(){}; var x=f.name; f.name='z'; String(f.name)+'|'+String(x)",
    ),
    "g|g",
  )
  assert_eq(
    ev(
      "var o={}; Object.defineProperty(o,'x',{value:1,writable:false}); o.x=9; String(o.x)",
    ),
    "1",
  )
}

///|
/// 6.2.6.5 ToPropertyDescriptor uses HasProperty (prototype chain) and Get
/// (accessors), not [[HasOwnProperty]] plus a raw own-value read.
test "R9(ToPropertyDescriptor): inherited and getter-backed fields" {
  assert_eq(
    ev(
      "var proto={writable:true}; var C=function(){}; C.prototype=proto; var d=new C(); var o={}; Object.defineProperty(o,'p',d); o.p=9; String(o.p)",
    ),
    "9",
  )
  assert_eq(
    ev(
      "var proto={}; Object.defineProperty(proto,'value',{get:function(){return 'inherited'}}); var C=function(){}; C.prototype=proto; var child=new C(); var o={}; Object.defineProperty(o,'p',child); String(o.p)",
    ),
    "inherited",
  )
}

///|
/// 10.1.8.1 OrdinaryGet: an OWN setter-only accessor returns undefined and
/// shadows any getter further up the prototype chain.
test "R9(get): own setter-only accessor shadows an inherited getter" {
  assert_eq(
    ev(
      "var proto={}; Object.defineProperty(proto,'value',{get:function(){return 'inherited'}}); var C=function(){}; C.prototype=proto; var child=new C(); Object.defineProperty(child,'value',{set:function(){}}); var o={}; Object.defineProperty(o,'p',child); String(o.p)",
    ),
    "undefined",
  )
}

///|
/// 10.1.6.3 ValidateAndApplyPropertyDescriptor: an absent field keeps the
/// current value for an EXISTING property. Redefining only `writable` must
/// preserve `value`, `enumerable` and `configurable`.
test "R9(define): absent descriptor fields preserve current attributes" {
  assert_eq(
    ev(
      "var a=[0,1]; Object.defineProperty(a,'length',{value:1}); a.length=10; String(a.length)",
    ),
    "10",
  )
  assert_eq(
    ev(
      "var o={}; Object.defineProperty(o,'x',{value:1,enumerable:true,configurable:true}); Object.defineProperty(o,'x',{writable:false}); var d=Object.getOwnPropertyDescriptor(o,'x'); String(d.value)+','+d.writable+','+d.enumerable+','+d.configurable",
    ),
    "1,false,true,true",
  )
}

///|
/// 23.2.5.1.3: a 2**53 `length` must raise RangeError rather than overflow
/// an Int32 materialisation loop and trap the WASM process.
test "R9(boundary): oversized typed-array length raises RangeError" {
  assert_eq(
    ev(
      "try { new Uint8Array({length: Math.pow(2,53)}); 'no throw' } catch(e) { e.name }",
    ),
    "RangeError",
  )
}
