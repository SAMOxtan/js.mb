///|
/// ECMA-262 17th edition, 6.2.5 The Reference Record Specification Type.
///
/// A Reference Record is a *resolved name* before GetValue / PutValue: it
/// carries [[Base]] (an Environment Record, an ECMAScript value for a
/// property reference, or `unresolvable`), [[ReferencedName]], [[Strict]],
/// and [[ThisValue]]. Keeping this as a real type (instead of pattern-matching
/// Expr nodes ad hoc) is what makes the 6.2.5 algorithms shareable between
/// identifier reads, member reads, assignments, calls and destructuring.
/// 6.2.5 [[Base]] of a Reference Record: Environment Record, property
/// base ECMAScript value, or `unresolvable`.
pub(all) enum RefBase {
  RBEnv(Int32)
  RBProp(Value)
  RBUnresolvable
}

///|
/// 6.2.5 The Reference Record Specification Type. Public because the
/// generator CEK machine reifies continuations containing References.
pub(all) struct Ref {
  base : RefBase
  name : String
  strict : Bool
  this_value : Value
  /// 6.2.5 Reference Record: [[Base]] contains a Super Reference's
  /// [[HomeObject]]-derived prototype. 13.5.1.2 `delete super.x` throws
  /// ReferenceError; 13.3.6.2 also requires GetThisBinding, which throws
  /// when a derived constructor's this is still uninitialized.
  super_ref : Bool
  this_uninit : Bool
  /// 6.2.5: [[ReferencedName]] came from a runtime ToPropertyKey
  /// (EIndex / computed key), so it must NOT be re-resolved as a
  /// PrivateIdentifier even when it spells "#x" and an active
  /// PrivateEnvironment declares that name. Only a syntactically
  /// PrivateIdentifier member reference is encoded as a private key.
  runtime_key : Bool
  /// 13.3.7.2 / ES2026: MakeSuperPropertyReference keeps the computed
  /// key VALUE; ToPropertyKey runs only in GetValue / PutValue, never in
  /// the delete operator. Assignment operators therefore evaluate both
  /// operands BEFORE ToPropertyKey (target-super-computed-reference.js).
  deferred_key : Bool
  deferred_val : Value
}

///|
fn is_strict(rt : RT) -> Bool {
  rt.strict.length() > 0 && rt.strict[0]
}

///|
fn ref_env(env : Int32, name : String, strict : Bool) -> Ref {
  {
    base: RBEnv(env),
    name,
    strict,
    this_value: VUndefined,
    super_ref: false,
    this_uninit: false,
    runtime_key: false,
    deferred_key: false,
    deferred_val: VUndefined,
  }
}

///|
fn ref_prop(base : Value, name : String, strict : Bool) -> Ref {
  {
    base: RBProp(base),
    name,
    strict,
    this_value: base,
    super_ref: false,
    this_uninit: false,
    runtime_key: false,
    deferred_key: false,
    deferred_val: VUndefined,
  }
}

///|

///|
/// 13.3.7.2 / 13.3.1.1: a computed (EIndex) property key is an ordinary
/// property key. Mark the Reference so GetValue / PutValue never resolve
/// it through the PrivateEnvironment.
fn ref_prop_runtime(base : Value, name : String, strict : Bool) -> Ref {
  {
    base: RBProp(base),
    name,
    strict,
    this_value: base,
    super_ref: false,
    this_uninit: false,
    runtime_key: true,
    deferred_key: false,
    deferred_val: VUndefined,
  }
}

///|
/// 13.3.1.1 / sec-assignment-operators: ToPropertyKey occurs AFTER both
/// sides of the assignment are evaluated. A computed MemberExpression
/// therefore evaluates its base and key expressions but stores the raw key
/// VALUE, resolving it at GetValue / PutValue time. Destructuring relies on
/// this exact interleaving (iterator-destructuring-property-reference-
/// target-evaluation-order.js).
fn ref_prop_deferred(base : Value, kv : Value, strict : Bool) -> Ref {
  {
    base: RBProp(base),
    name: "",
    strict,
    this_value: base,
    super_ref: false,
    this_uninit: false,
    runtime_key: true,
    deferred_key: true,
    deferred_val: kv,
  }
}

///|
fn ref_unresolvable(name : String, strict : Bool) -> Ref {
  {
    base: RBUnresolvable,
    name,
    strict,
    this_value: VUndefined,
    super_ref: false,
    this_uninit: false,
    runtime_key: false,
    deferred_key: false,
    deferred_val: VUndefined,
  }
}

///|
/// 6.2.5.2 IsUnresolvableReference.
fn is_unresolvable_reference(r : Ref) -> Bool {
  match r.base {
    RBUnresolvable => true
    _ => false
  }
}

///|
/// 6.2.5.1 IsPropertyReference.
fn is_property_reference(r : Ref) -> Bool {
  match r.base {
    RBProp(_) => true
    _ => false
  }
}

///|
/// 6.2.5.7 GetThisValue: for a property reference the base is the receiver;
/// an Environment Record has WithBaseObject() == undefined.
fn get_this_value(r : Ref) -> Value {
  // [[ThisValue]] is only meaningful for a property reference; an
  // Environment Record's WithBaseObject() is always undefined.
  if is_property_reference(r) {
    r.this_value
  } else {
    VUndefined
  }
}

///|
fn nullish_type_error(rt : RT, r : Ref, writing : Bool) -> Flow {
  let base = match r.base {
    RBProp(v) =>
      match v {
        VNull => "null"
        _ => "undefined"
      }
    _ => "undefined"
  }
  let verb = if writing { "set" } else { "read" }
  FThrow(
    error_obj(
      rt,
      "TypeError",
      "Cannot " +
      verb +
      " properties of " +
      base +
      " (reading '" +
      r.name +
      "')",
    ),
  )
}

///|
/// 13.3.6 MakeSuperPropertyReference: the base is
/// [[GetPrototypeOf]] of the method's [[HomeObject]], while [[ThisValue]]
/// stays the ACTUAL this (so `super.method()` calls with the derived
/// receiver). 8.3.2 GetThisEnvironment finds the home through the
/// lexical environment chain, which arrows inherit.
fn ref_super_property(
  rt : RT,
  env : Int32,
  this_v : Value,
  key : String,
  strict : Bool,
) -> Ref {
  let mut cur = env
  let mut home : Value = VUndefined
  let mut hops = 0
  while cur >= 0 && cur < rt.envs.length() && hops < 64 {
    let e = rt.envs[cur]
    if e.vars.contains("_super_home") {
      home = e.vars["_super_home"]
      break
    }
    cur = e.parent[0]
    hops = hops + 1
  }
  // 9.1.1.3.4 GetThisBinding via 8.3.2 GetThisEnvironment: a derived
  // constructor's this binding is uninitialized until SuperCall runs.
  let mut uninit = false
  let mut actual_this : Value = this_v
  let mut te = env
  let mut th = 0
  while te >= 0 && te < rt.envs.length() && th < 64 {
    let e = rt.envs[te]
    if e.vars.contains("_this_uninit") {
      match e.vars["_this_uninit"] {
        VBool(b) => uninit = b
        _ => ()
      }
      // 13.3.7.2 MakeSuperPropertyReference step 3: `? env.GetThisBinding()`.
      // A derived constructor's [[ThisValue]] is the object returned by
      // Construct(superConstructor, ...) (SuperCall's BindThisValue), NOT
      // the evaluator's `this_v` argument. Using this_v made `super.foo = x`
      // inside `class B extends A` write to the provisional instance while
      // `this` itself was the base constructor's returned object
      // (super-access-to-tdz-binding.js and the whole derived-super-* family).
      if uninit == false && e.vars.contains("_this_binding") {
        actual_this = e.vars["_this_binding"]
      }
      break
    }
    te = e.parent[0]
    th = th + 1
  }
  let base = spec_get_prototype_of(rt, home)
  {
    base: RBProp(base),
    name: key,
    strict,
    this_value: actual_this,
    super_ref: true,
    this_uninit: uninit,
    runtime_key: false,
    deferred_key: false,
    deferred_val: VUndefined,
  }
}

///|
/// 13.3.6.2 MakeSuperPropertyReference / 9.1.1.3.4 GetThisBinding:
/// a Super Reference cannot be read or written before SuperCall binds
/// the derived constructor's this.
fn check_super_this(rt : RT, r : Ref) -> Result[Unit, Flow] {
  if r.super_ref && r.this_uninit {
    Err(
      FThrow(
        error_obj(
          rt, "ReferenceError", "Must call super() before accessing this",
        ),
      ),
    )
  } else {
    Ok(())
  }
}

///|
/// 13.3.7.3 MakeSuperPropertyReference with the base captured BEFORE
/// ToPropertyKey. `chk` is the Ref returned by ref_super_property during
/// the step-2 GetThisBinding check; its [[Base]] already holds
/// ? env.GetSuperBase(). A computed key's toString may change the home
/// object's prototype, but this Reference must keep the earlier base.
fn super_computed_ref(rt : RT, chk : Ref, kv : Value) -> Result[Ref, Flow] {
  // 13.3.7.2: the computed key VALUE is captured here; ToPropertyKey is
  // deferred to GetValue / PutValue (sec-assignment-operators: "ToPropertyKey
  // occurs after both sides are evaluated"). The delete operator rejects
  // the Super Reference before any key conversion.
  Ok({
    base: chk.base,
    name: "",
    strict: chk.strict,
    this_value: chk.this_value,
    super_ref: chk.super_ref,
    runtime_key: false,
    deferred_key: true,
    deferred_val: kv,
    this_uninit: chk.this_uninit,
  })
}

///|
/// Resolve a deferred super-property key at GetValue / PutValue time.
fn resolve_deferred_key(rt : RT, r : Ref) -> Result[Ref, Flow] {
  if r.deferred_key == false {
    return Ok(r)
  }
  let key = match to_property_key_checked(r.deferred_val, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  Ok({
    base: r.base,
    name: key,
    strict: r.strict,
    this_value: r.this_value,
    super_ref: r.super_ref,
    // A runtime ToPropertyKey result is an ordinary property key even if it
    // spells "#x"; super_computed_ref keeps its own (false) projection.
    runtime_key: r.runtime_key,
    deferred_key: false,
    deferred_val: VUndefined,
    this_uninit: r.this_uninit,
  })
}

///|
/// 15.7: encode [[ReferencedName]] as a Private Name ONLY for a
/// syntactically PrivateIdentifier member reference (EMember / super).
/// A runtime ToPropertyKey result that happens to spell "#x" is an
/// ordinary property (private-*-is-not-clobbered-by-computed-property.js).
fn ref_private_key(rt : RT, r : Ref) -> String {
  if r.runtime_key {
    r.name
  } else {
    private_brand_key(rt, r.name)
  }
}

///|
///|
/// 13.3.1.1 EvaluatePropertyAccessWithExpressionKey step 5:
/// RequireObjectCoercible(baseValue) runs BEFORE ToPropertyKey. A computed
/// MemberExpression evaluates its base and key expressions but stores the
/// RAW key value (ref_prop_deferred); get_value / put_value must therefore
/// reject a nullish base BEFORE resolve_deferred_key calls ToPropertyKey,
/// or a throwing key `toString` is wrongly observed
/// (postfix/prefix-increment/decrement S11.3.*_A6_T* families).
fn ref_require_coercible(rt : RT, r : Ref, writing : Bool) -> Result[Unit, Flow] {
  if r.deferred_key {
    match r.base {
      RBProp(v) =>
        if is_nullish(v) {
          return Err(nullish_type_error(rt, r, writing))
        }
      _ => ()
    }
  }
  Ok(())
}

fn get_value(rt : RT, r : Ref) -> Result[Value, Flow] {
  match ref_require_coercible(rt, r, false) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  let r = match resolve_deferred_key(rt, r) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  match check_super_this(rt, r) {
    Err(f) => return Err(f)
    Ok(_) => ()
  }
  match r.base {
    RBUnresolvable => {
      // 9.1.1.4.5: a global property created by a non-strict unresolvable
      // assignment inside another realm's function is readable by name
      // from that same realm, even though it is not in the main realm's
      // global Environment Record.
      if rt.active_realm_global.length() > 0 &&
        rt.active_realm_global[0] >= 0 {
        let v = get_prop(rt, rt.active_realm_global[0], r.name)
        if (v is VUndefined) == false {
          return Ok(v)
        }
      }
      Err(FThrow(error_obj(rt, "ReferenceError", r.name + " is not defined")))
    }
    RBEnv(env) =>
      // 9.1.1.1.6 GetBindingValue on the owning Environment Record.
      env_get_binding_value(rt, env, r.name)
    RBProp(v) => {
      // 7.2.1 RequireObjectCoercible: null/undefined bases are not objects.
      if is_nullish(v) {
        return Err(nullish_type_error(rt, r, false))
      }
      // 9.1.1.2.6 GetBindingValue step 2: ? HasProperty(bindingObject,N)
      // is a SECOND observable check after HasBinding. A getter installed
      // on @@unscopables may delete the binding in between
      // (get-mutable-binding-binding-deleted-in-get-unscopables-strict-mode.js),
      // and Proxy `has` traps are part of the expected trap sequence.
      if r.super_ref == false && ref_is_env_binding_object(rt, r) {
        let still = match spec_has_prop_checked(rt, v, r.name) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        if still == false {
          if r.strict {
            return Err(
              FThrow(
                error_obj(rt, "ReferenceError", r.name + " is not defined"),
              ),
            )
          }
          return Ok(VUndefined)
        }
      }
      // 6.2.5.5 step 4: baseObj.[[Get]](P, GetThisValue(V)).
      // For a Super Reference the [[Base]] is GetPrototypeOf(HomeObject)
      // while GetThisValue(V) is the ACTUAL this, so a getter must run
      // with that receiver (prop-*-ref-this.js "via MemberExpression").
      if r.super_ref {
        get_prop_accessor_receiver(rt, v, ref_private_key(rt, r), r.this_value)
      } else {
        get_prop_accessor(rt, v, ref_private_key(rt, r))
      }
    }
  }
}

///|
/// 6.2.5.6 PutValue ( V, W ).

///|
/// 15.7 PrivateSet: an accessor-kind private element with no setter lives
/// in the prototype's `getters` map (private methods live in `props`).
/// Writing to it must throw TypeError even in sloppy code.
fn private_accessor_without_setter(rt : RT, v : Value, key : String) -> Bool {
  let mut cur = spec_get_prototype_of(rt, v)
  let mut hops = 0
  while hops < 32 {
    match cur {
      VObj(id) =>
        if id >= 0 && id < rt.objs.length() {
          if rt.objs[id].getters.contains(key) {
            return rt.objs[id].setters.contains(key) == false
          }
          cur = spec_get_prototype_of(rt, cur)
        } else {
          return false
        }
      _ => return false
    }
    hops = hops + 1
  }
  false
}

///|

///|
/// 9.1.1.4.6 / 9.1.1.2.4: a property Reference produced by
/// ResolveBinding for the Global Environment Record's object record, or by
/// an Object Environment Record (`with`), is a *binding* whose
/// SetMutableBinding checks HasBinding before writing. Ordinary member
/// references (`obj.x`, `globalThis.x`) are not.
fn ref_is_env_binding_object(rt : RT, r : Ref) -> Bool {
  match r.base {
    RBProp(v) => {
      let id = obj_id_of(v)
      if id < 0 || id >= rt.objs.length() {
        return false
      }
      // resolve_binding's global-object-record branch sets [[ThisValue]]
      // to undefined (WithBaseObject is undefined for a Global Env Rec),
      // while ref_prop sets it to the base value.
      if r.this_value is VUndefined && id == rt.global[0] {
        return true
      }
      let mut i = 0
      while i < rt.envs.length() {
        if rt.envs[i].kind == "object" && rt.envs[i].obj_env[0] == id {
          return true
        }
        i = i + 1
      }
      false
    }
    _ => false
  }
}

///|
fn put_value(rt : RT, r : Ref, w : Value) -> Result[Unit, Flow] {
  match ref_require_coercible(rt, r, true) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  // Resolve a deferred computed key FIRST: the ClassFieldDefinition path
  // below reads r.name directly, and a field defined through a computed
  // member expression (class C { ["#m"] = 0 }) would otherwise install the
  // property under "" instead of the ToPropertyKey result.
  let r = match resolve_deferred_key(rt, r) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // 15.7.14 ClassFieldDefinitionEvaluation: DefinePropertyOrThrow on the
  // receiver instead of OrdinarySet. An inherited setter must not run, but
  // a Proxy receiver's defineProperty trap is still observable.
  let fd = rt.field_define.length() > 0 && rt.field_define[0]
  if fd {
    rt.field_define[0] = false
    // A Private Name is installed by PrivateFieldAdd, not by
    // [[DefineOwnProperty]]; leave it to the private element channel
    // (privatefield-on-proxy.js).
    if is_private_prop_key(r.name) == false {
      match r.base {
        RBProp(v) =>
          match define_field_prop(rt, v, r.name, w) {
            Ok(_) => return Ok(())
            Err(e) => return Err(e)
          }
        _ => ()
      }
    }
  }
  match check_super_this(rt, r) {
    Err(f) => return Err(f)
    Ok(_) => ()
  }
  // 15.7: a field DEFINITION is PrivateFieldAdd (installs the element);
  // every other write is PrivateSet (requires an existing element). The
  // Reference carries the SOURCE private name ("#x"); resolve it through the
  // PrivateEnvironment first, exactly as GetValue does, before deciding.
  let pk = ref_private_key(rt, r)
  if is_private_prop_key(pk) {
    match r.base {
      RBProp(ov) =>
        if fd {
          return private_element_set(rt, ov, pk, w)
        } else {
          return private_element_assign(rt, ov, pk, w)
        }
      _ => ()
    }
  }
  match r.base {
    RBUnresolvable =>
      if r.strict {
        Err(FThrow(error_obj(rt, "ReferenceError", r.name + " is not defined")))
      } else {
        // 9.1.1.4.5 / 7.3.4 Set: an unresolvable reference in non-strict
        // code creates a property on the RUNNING REALM's global object.
        // A function created through another realm's Function constructor
        // writes to that realm's global, not the main realm's.
        let g = if rt.active_realm_global.length() > 0 &&
          rt.active_realm_global[0] >= 0 {
          rt.active_realm_global[0]
        } else {
          rt.global[0]
        }
        set_prop(rt, g, r.name, w)
        Ok(())
      }
    RBEnv(env) =>
      // 9.1.1.1.5 SetMutableBinding (TDZ + const + strict invariants).
      env_set_mutable_binding(rt, env, r.name, w, r.strict)
    RBProp(v) => {
      if is_nullish(v) {
        return Err(nullish_type_error(rt, r, true))
      }
      // 9.1.1.4.6 / 9.1.1.2.4 SetMutableBinding: if the binding object
      // no longer HasBinding(N) (the getter deleted it during GetValue),
      // strict PutValue throws ReferenceError instead of recreating the
      // property via [[Set]] (compound-assignment-operator-calls-
      // putvalue-lref--v--*.js).
      // 9.1.1.2.5 SetMutableBinding step 2: ? HasProperty(bindingObject,N)
      // is observable in BOTH strict and non-strict code (the trap sequence
      // asserts "has:p" before "set:p"). Only step 3's ReferenceError is
      // strict-only. The old guard ran the check solely for r.strict and
      // used the Bool projection, swallowing Proxy `has` abrupt.
      if r.super_ref == false && ref_is_env_binding_object(rt, r) {
        let still = match spec_has_prop_checked(rt, v, r.name) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        if still == false && r.strict {
          return Err(
            FThrow(error_obj(rt, "ReferenceError", r.name + " is not defined")),
          )
        }
      }
      // 6.2.5.6 step 6.a.ii: HasPrimitiveBase(V) -> ToObject(base).
      // The ordinary [[Set]] walk starts at obj_id_of(receiver); a
      // primitive receiver has -1, so an inherited Proxy `set` trap on
      // Number.prototype / String.prototype / Boolean.prototype /
      // Symbol.prototype would never be reached.
      if r.super_ref == false &&
        (
          v is VNum(_) ||
          v is VStr(_) ||
          v is VBool(_) ||
          v is VSymbol(_) ||
          v is VBigInt(_)
        ) {
        let boxed = ch20_to_object_value(rt, v)
        if r.strict {
          // 6.2.5.6 step 6.a: [[Set]] runs on ToObject(base) but its
          // Receiver is GetThisValue(V), i.e. the PRIMITIVE. ta_internal_set
          // is the existing OrdinarySet implementation with an explicit
          // receiver; 10.1.9.2 step 3.c returns false for a non-Object
          // Receiver, which strict PutValue turns into a TypeError.
          let ok = match
            ta_internal_set(rt, boxed, ref_private_key(rt, r), w, v) {
            Ok(x) => x
            Err(e) => return Err(e)
          }
          if ok == false {
            return Err(
              FThrow(
                error_obj(
                  rt, "TypeError",
                  "Cannot assign to read only property '" + ref_private_key(rt, r) + "'",
                ),
              ),
            )
          }
          return Ok(())
        }
        return set_prop_accessor(rt, boxed, ref_private_key(rt, r), w)
      }
      let key = ref_private_key(rt, r)
      // 6.2.5.6 PutValue step 5.b -> 7.3.?? PrivateSet step 4:
      // an entry whose [[Kind]] is ~method~ cannot be written to.
      if is_private_prop_key(key) &&
        (
          private_method_kind(rt, v, key) ||
          private_accessor_without_setter(rt, v, key)
        ) {
        return Err(
          FThrow(
            error_obj(rt, "TypeError", "Private method cannot be written to"),
          ),
        )
      }
      // 6.2.5.6 step 5.b: a Super Reference invokes [[Set]] on
      // [[Base]] with GetThisValue(V) as the Receiver. OrdinarySet then
      // creates the property on the THIS object, so freezing the receiver
      // makes the next `super.y = ...` fail (prop-dot-*-ref-strict.js).
      // Merging O and Receiver into `v` polluted %Object.prototype%.
      if r.super_ref {
        let ok = match ta_internal_set(rt, v, key, w, r.this_value) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        if ok == false && r.strict {
          return Err(
            FThrow(
              error_obj(
                rt,
                "TypeError",
                "Cannot assign to read only property '" + key + "'",
              ),
            ),
          )
        }
        return Ok(())
      }
      // 10.5.9: a Proxy receiver redirects [[Set]] to the "set" trap.
      proxy_set(rt, v, key, w, r.strict)
    }
  }
}

///|
/// 15.7 / 7.3.?? PrivateSet: detect a ~method~-kind private entry.
/// Private FIELDS live as own properties of the instance; private METHODS
/// and ACCESSORS live on the class prototype (or, for static elements, on
/// the constructor). Start the walk at the receiver's [[Prototype]] so a
/// private field that happens to hold a function is never misclassified.
fn private_method_kind(rt : RT, v : Value, key : String) -> Bool {
  // 15.7: STATIC private elements are installed on the constructor
  // itself, and `this` inside a static method is that same constructor.
  // The prototype walk below would start at %Function.prototype% and
  // never see them. A static private method is a function-valued own
  // property with E=false (set_func_prop + W/E/C=true/false/true), while
  // a static private FIELD is W/E/C=true, so the enumerable flag keeps
  // writable fields assignable (private-static-method-not-writable.js).
  match v {
    VFunc(fid) =>
      if fid >= 0 && fid < rt.funcs.length() {
        let f = rt.funcs[fid]
        if f.props.contains(key) {
          match f.props[key] {
            VFunc(_) | VNative(_) =>
              if ch20_flag_at(ch20_flags_of(rt, v, key), 1) == false {
                return true
              }
            _ => return false
          }
          return false
        }
      }
    _ => ()
  }
  let mut cur = spec_get_prototype_of(rt, v)
  let mut hops = 0
  while hops < 32 {
    match cur {
      VObj(id) =>
        if id >= 0 && id < rt.objs.length() {
          if rt.objs[id].props.contains(key) {
            match rt.objs[id].props[key] {
              VFunc(_) | VNative(_) => return true
              _ => return false
            }
          }
          cur = spec_get_prototype_of(rt, cur)
        } else {
          return false
        }
      _ => return false
    }
    hops = hops + 1
  }
  false
}

///|
/// 13.5.1.2 / 6.2.5: `delete` applied to an already-resolved Reference.
/// A property Reference with a nullish base fails RequireObjectCoercible
/// (7.2.1) and throws TypeError — the exact gap previously recorded in
/// COMPAT.md for `delete null.x`. Declarative / unresolvable bindings keep
/// the non-strict no-op result (the strict form is an early error).
fn delete_ref(rt : RT, r : Ref) -> Result[Value, Flow] {
  // 13.5.1.2: "If IsPropertyReference(ref) is true and ref is a Super
  // Reference, throw a ReferenceError exception." This MUST precede any
  // ToPropertyKey conversion: a computed super property's key toString
  // is never observable on delete (super-property-topropertykey.js).
  if r.super_ref {
    return Err(
      FThrow(error_obj(rt, "ReferenceError", "cannot delete a super property")),
    )
  }
  // A property Reference may carry a deferred computed key (ToPropertyKey
  // is delayed until GetValue / PutValue). Delete must use the resolved
  // [[ReferencedName]] too, otherwise `delete obj[k]` removed the wrong
  // property and isConfigurable() in propertyHelper.js failed.
  let r = match resolve_deferred_key(rt, r) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  match r.base {
    RBProp(v) => {
      if is_nullish(v) {
        return Err(nullish_type_error(rt, r, false))
      }
      let ok = match proxy_delete(rt, v, r.name) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      // 9.1.1.4.6: the Global Environment Record's declarative record
      // (envs[0].vars) mirrors the global object's own properties.
      // 19.2.1.3 step 16.b.i creates an eval var with D=true, so
      // `delete y` must make the name UNRESOLVABLE — deleting only the
      // object property left the mirror binding readable
      // (exhaustive-*-normalcode.js `inner4` / `local4` assertions).
      if ok &&
        v is VObj(gid) &&
        gid == rt.global[0] &&
        rt.envs.length() > 0 &&
        rt.envs[0].deletable.contains(r.name) {
        let _ = rt.envs[0].vars.remove(r.name)
      }
      if ok == false && r.strict {
        return Err(
          FThrow(
            error_obj(
              rt,
              "TypeError",
              "Cannot delete property '" + r.name + "'",
            ),
          ),
        )
      }
      Ok(VBool(ok))
    }
    // 13.5.1.2 step 4.c: Environment Record DeleteBinding. Ordinary
    // var / function / lexical bindings are non-deletable (D=false), so
    // non-strict `delete` returns false. 19.2.1.3 step 16.b.i creates a
    // NEW eval var binding with CreateMutableBinding(vn, true): those are
    // deletable and must actually disappear, after which `x` is
    // unresolvable (var-env-*-init-local-new-delete.js).
    RBEnv(e) => {
      if e >= 0 && e < rt.envs.length() && rt.envs[e].deletable.contains(r.name) {
        let _ = rt.envs[e].vars.remove(r.name)
        // 9.1.1.4.6: the Global Environment Record's declarative record
        // mirrors the global object's own properties. ResolveBinding
        // checks the declarative record FIRST and falls back to
        // globalHasBinding, so removing only `vars` left `delete y`
        // reporting true while `y` still read 2 through the object
        // record (exhaustive-*-normalcode.js inner4/local4).
        if rt.envs[e].kind == "global" {
          match proxy_delete(rt, VObj(rt.global[0]), r.name) {
            Ok(_) => ()
            Err(er) => return Err(er)
          }
        }
        // Keep the deletable slot as a tombstone: the binding is gone for
        // ResolveBinding, but a later `var x;` in the same eval must not
        // re-create it (VariableDeclarationEvaluation does not create
        // bindings; that is EvalDeclarationInstantiation's job).
        return Ok(VBool(true))
      }
      Ok(VBool(false))
    }
    RBUnresolvable => Ok(VBool(true))
  }
}

///|
/// 6.2.5.8 InitializeReferencedBinding ( V, W ): used by lexical
/// declarations (let / const) after the TDZ slot has been allocated.
fn initialize_referenced_binding(
  rt : RT,
  r : Ref,
  w : Value,
) -> Result[Unit, Flow] {
  match r.base {
    RBEnv(env) => {
      env_initialize_binding(rt, env, r.name, w)
      Ok(())
    }
    _ =>
      Err(FError("InitializeReferencedBinding on a non-environment reference"))
  }
}

///|
/// 9.4.2 ResolveBinding / 9.1.2.1 GetIdentifierReference.
/// The ONLY environment-chain walk in the engine: it walks the lexical
/// chain once and produces a Reference whose [[Base]] is the owning
/// Environment Record, the global object record, or `unresolvable`.
/// GetValue / PutValue / typeof all consume this one result, so an
/// identifier read never walks the chain more than once.
fn resolve_binding(rt : RT, env : Int32, name : String) -> Ref {
  let strict = is_strict(rt)
  let mut cur = env
  let mut hops = 0
  while cur >= 0 && cur < rt.envs.length() && hops < 64 {
    let e = rt.envs[cur]
    if e.vars.contains(name) ||
      e.uninit.contains(name) ||
      e.import_mod.contains(name) {
      return ref_env(cur, name, strict)
    }
    // 9.1.1.2.1 HasBinding / 9.1.1.2.11 WithBaseObject: a with
    // environment delegates to HasProperty on its binding object. The
    // resulting property Reference carries that object as [[ThisValue]], so
    // `with (o) { f() }` calls f with o — not the outer this.
    if e.kind == "object" && e.obj_env[0] >= 0 {
      let oid = e.obj_env[0]
      if has_prop(rt, oid, name) {
        // 9.1.1.2.1 HasBinding steps 4-7: consult the binding
        // object's @@unscopables. A truthy entry means this name is
        // NOT bound by the with environment, so keep walking the chain
        // (unscopables-with*.js). Array.prototype[@@unscopables] is
        // installed in ch23_indexed.mbt; this is its consumer.
        let us_key = to_property_key(VSymbol("Symbol.unscopables"), rt)
        let blocked = match get_prop_accessor(rt, VObj(oid), us_key) {
          Ok(uv) =>
            if ch27_is_object(uv) {
              match get_prop_accessor(rt, uv, name) {
                Ok(bv) => to_boolean(bv, rt)
                Err(_) => false
              }
            } else {
              false
            }
          Err(_) => false
        }
        if blocked == false {
          return ref_prop(VObj(oid), name, strict)
        }
      }
    }
    cur = e.parent[0]
    hops = hops + 1
  }
  if global_has_binding(rt, name) {
    // Global Environment Record: the object record is the base, but
    // WithBaseObject() is undefined, so GetThisValue must be undefined.
    return {
      base: RBProp(VObj(rt.global[0])),
      name,
      strict,
      super_ref: false,
      this_uninit: false,
      this_value: VUndefined,
      runtime_key: false,
      deferred_key: false,
      deferred_val: VUndefined,
    }
  }
  ref_unresolvable(name, strict)
}

///|
/// 9.4.2 ResolveBinding / 9.1.1.2.1 HasBinding: the object-environment
/// @@unscopables reads are `? Get(...)` steps. This checked twin keeps the
/// SAME environment-chain walk as resolve_binding but propagates their
/// abrupt completions (unscopables-get-err.js /
/// unscopables-prop-get-err.js). Callers that cannot carry a Flow keep
/// using the projection version.
fn resolve_binding_checked(
  rt : RT,
  env : Int32,
  name : String,
) -> Result[Ref, Flow] {
  let strict = is_strict(rt)
  let mut cur = env
  let mut hops = 0
  while cur >= 0 && cur < rt.envs.length() && hops < 64 {
    let e = rt.envs[cur]
    if e.vars.contains(name) ||
      e.uninit.contains(name) ||
      e.import_mod.contains(name) {
      return Ok(ref_env(cur, name, strict))
    }
    if e.kind == "object" && e.obj_env[0] >= 0 {
      let oid = e.obj_env[0]
      // jillclimb runtime/vm_name: Lookup::Has delegates to
      // jillclimb_proxy_trap::has_key and `boolean(result)?` propagates
      // the trap's abrupt completion. 9.1.1.2.1 HasBinding step 3 is
      // `? HasProperty(bindingObject, N)`; has_prop is the lossy
      // projection (Err -> false) meant only for callers that cannot
      // carry a Flow. This checked twin must use the checked channel or
      // a `with` Proxy `has` trap's throw is silently swallowed.
      let hp = match has_prop_checked(rt, oid, name) {
        Ok(b) => b
        Err(f) => return Err(f)
      }
      if hp {
        let us_key = to_property_key(VSymbol("Symbol.unscopables"), rt)
        let blocked = match get_prop_accessor(rt, VObj(oid), us_key) {
          Ok(uv) =>
            if ch27_is_object(uv) {
              match get_prop_accessor(rt, uv, name) {
                Ok(bv) => to_boolean(bv, rt)
                Err(f) => return Err(f)
              }
            } else {
              false
            }
          Err(f) => return Err(f)
        }
        if blocked == false {
          return Ok(ref_prop(VObj(oid), name, strict))
        }
      }
    }
    cur = e.parent[0]
    hops = hops + 1
  }
  if global_has_binding(rt, name) {
    return Ok({
      base: RBProp(VObj(rt.global[0])),
      name,
      strict,
      super_ref: false,
      this_uninit: false,
      this_value: VUndefined,
      runtime_key: false,
      deferred_key: false,
      deferred_val: VUndefined,
    })
  }
  Ok(ref_unresolvable(name, strict))
}

///|
/// Resolve an expression that is a valid *simple* assignment target
/// (8.6.4 AssignmentTargetType: simple / assignment-pattern) into a
/// Reference Record. Base expressions are evaluated exactly once.

///|
/// 13.15.2 compound assignment: the LHS reference is built with an
/// abrupt-capable ToPropertyKey so a throwing toString / @@toPrimitive on
/// a computed key aborts BEFORE the RHS (S11.13.2_A7.*_T3.js). Kept
/// separate from make_ref_from_expr so ordinary `=` / update / delete
/// paths keep their established projection semantics.
fn make_ref_from_expr_compound(
  rt : RT,
  env : Int32,
  this_v : Value,
  t : Expr,
) -> Result[Ref, Flow] {
  match t {
    EIndex(o, i) =>
      if o is EIdent("super") {
        let chk = ref_super_property(rt, env, this_v, "", is_strict(rt))
        match check_super_this(rt, chk) {
          Ok(_) => ()
          Err(f) => return Err(f)
        }
        let kv = match result_of_comp(eval_expr(rt, env, this_v, i)) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        super_computed_ref(rt, chk, kv)
      } else {
        let ov = match result_of_comp(eval_expr(rt, env, this_v, o)) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        let kv = match result_of_comp(eval_expr(rt, env, this_v, i)) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        // 13.3.1.1: RequireObjectCoercible(base) precedes ToPropertyKey.
        // A null/undefined base must throw its TypeError BEFORE the key's
        // toString is consulted (S11.13.2_A7.*_T1/T2.js); the key
        // EXPRESSION itself has already been evaluated above, so its
        // side effects and abrupt completions still win.
        if is_nullish(ov) {
          return Ok(ref_prop(ov, "", is_strict(rt)))
        }
        let key = match to_property_key_checked(kv, rt) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        Ok(ref_prop_runtime(ov, key, is_strict(rt)))
      }
    _ => make_ref_from_expr(rt, env, this_v, t)
  }
}

///|
fn make_ref_from_expr(
  rt : RT,
  env : Int32,
  this_v : Value,
  t : Expr,
) -> Result[Ref, Flow] {
  match t {
    // Parser paren marker: resolve exactly the inner expression's Ref.
    ESeq(xs) =>
      if xs.length() == 1 {
        make_ref_from_expr(rt, env, this_v, xs[0])
      } else {
        Ok(ref_prop_runtime(VUndefined, "", is_strict(rt)))
      }
    EIdent(n) => resolve_binding_checked(rt, env, n)
    EMember(o, k) =>
      if o is EIdent("super") {
        Ok(ref_super_property(rt, env, this_v, k, is_strict(rt)))
      } else {
        let ov = match result_of_comp(eval_expr(rt, env, this_v, o)) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        Ok(ref_prop(ov, k, is_strict(rt)))
      }
    EIndex(o, i) => {
      // 13.3.7.2 SuperProperty : super [ Expression ] as a reference
      // (assignment / delete / update / for-of target).
      if o is EIdent("super") {
        // 13.3.7.2 step 2: GetThisBinding BEFORE the computed key.
        let chk = ref_super_property(rt, env, this_v, "", is_strict(rt))
        match check_super_this(rt, chk) {
          Ok(_) => ()
          Err(f) => return Err(f)
        }
        let kv = match result_of_comp(eval_expr(rt, env, this_v, i)) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        return super_computed_ref(rt, chk, kv)
      }
      let ov = match result_of_comp(eval_expr(rt, env, this_v, o)) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      let kv = match result_of_comp(eval_expr(rt, env, this_v, i)) {
        Ok(__jsmb_v) => __jsmb_v
        Err(__jsmb_e) => return Err(__jsmb_e)
      }
      Ok(ref_prop_deferred(ov, kv, is_strict(rt)))
    }
    _ =>
      Err(FThrow(error_obj(rt, "ReferenceError", "invalid assignment target")))
  }
}
