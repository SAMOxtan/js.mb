/// ECMA-262 17th edition, 6.2.5 The Reference Record Specification Type.
///
/// A Reference Record is a *resolved name* before GetValue / PutValue: it
/// carries [[Base]] (an Environment Record, an ECMAScript value for a
/// property reference, or `unresolvable`), [[ReferencedName]], [[Strict]],
/// and [[ThisValue]]. Keeping this as a real type (instead of pattern-matching
/// Expr nodes ad hoc) is what makes the 6.2.5 algorithms shareable between
/// identifier reads, member reads, assignments, calls and destructuring.

enum RefBase {
  RBEnv(Int)
  RBProp(Value)
  RBUnresolvable
}

struct Ref {
  base : RefBase
  name : String
  strict : Bool
  this_value : Value
}

fn is_strict(rt : RT) -> Bool {
  rt.strict.length() > 0 && rt.strict[0]
}

fn ref_env(env : Int, name : String, strict : Bool) -> Ref {
  { base: RBEnv(env), name, strict, this_value: VUndefined }
}

fn ref_prop(base : Value, name : String, strict : Bool) -> Ref {
  { base: RBProp(base), name, strict, this_value: base }
}

fn ref_unresolvable(name : String, strict : Bool) -> Ref {
  { base: RBUnresolvable, name, strict, this_value: VUndefined }
}

/// 6.2.5.2 IsUnresolvableReference.
fn is_unresolvable_reference(r : Ref) -> Bool {
  match r.base {
    RBUnresolvable => true
    _ => false
  }
}

/// 6.2.5.1 IsPropertyReference.
fn is_property_reference(r : Ref) -> Bool {
  match r.base {
    RBProp(_) => true
    _ => false
  }
}

/// 6.2.5.7 GetThisValue: for a property reference the base is the receiver;
/// an Environment Record has WithBaseObject() == undefined.
fn get_this_value(r : Ref) -> Value {
  match r.base {
    RBProp(v) => v
    _ => VUndefined
  }
}

fn nullish_type_error(rt : RT, r : Ref, writing : Bool) -> Flow {
  let base = match r.base {
    RBProp(v) => {
      match v {
        VNull => "null"
        _ => "undefined"
      }
    }
    _ => "undefined"
  }
  let verb = if writing { "set" } else { "read" }
  FThrow(error_obj(rt, "TypeError",
                   "Cannot " + verb + " properties of " + base + " (reading '" + r.name + "')"))
}

/// 6.2.5.5 GetValue ( V ).
fn get_value(rt : RT, r : Ref) -> Result[Value, Flow] {
  match r.base {
    RBUnresolvable => Err(FThrow(error_obj(rt, "ReferenceError",
                                           r.name + " is not defined")))
    RBEnv(env) => {
      // 9.1.2.1 GetIdentifierReference / 9.4.2 ResolveBinding.
      if binding_exists(rt, env, r.name) == false {
        return Err(FThrow(error_obj(rt, "ReferenceError",
                                   r.name + " is not defined")))
      }
      Ok(lookup_var(rt, env, r.name))
    }
    RBProp(v) => {
      // 7.2.1 RequireObjectCoercible: null/undefined bases are not objects.
      if is_nullish(v) { return Err(nullish_type_error(rt, r, false)) }
      get_prop_accessor(rt, v, r.name)
    }
  }
}

/// 6.2.5.6 PutValue ( V, W ).
fn put_value(rt : RT, r : Ref, w : Value) -> Result[Unit, Flow] {
  match r.base {
    RBUnresolvable => {
      if r.strict {
        Err(FThrow(error_obj(rt, "ReferenceError", r.name + " is not defined")))
      } else {
        // 9.1.1.4.5 / 7.3.4 Set: an unresolvable reference in non-strict
        // code creates a property on the global object.
        assign_var(rt, 0, r.name, w)
        Ok(())
      }
    }
    RBEnv(env) => {
      // 9.1.1.1.5 SetMutableBinding: immutable binding rejects assignment.
      if binding_is_const(rt, env, r.name) {
        return Err(FThrow(error_obj(rt, "TypeError",
                                   "Assignment to constant variable.")))
      }
      assign_var(rt, env, r.name, w)
      Ok(())
    }
    RBProp(v) => {
      if is_nullish(v) { return Err(nullish_type_error(rt, r, true)) }
      set_prop_accessor(rt, v, r.name, w)
    }
  }
}

/// 6.2.5.8 InitializeReferencedBinding ( V, W ): used by lexical
/// declarations (let / const) after the TDZ slot has been allocated.
fn initialize_referenced_binding(rt : RT, r : Ref, w : Value) -> Result[Unit, Flow] {
  match r.base {
    RBEnv(env) => {
      rt.envs[env].vars[r.name] = w
      Ok(())
    }
    _ => Err(FError("InitializeReferencedBinding on a non-environment reference"))
  }
}

/// Resolve an expression that is a valid *simple* assignment target
/// (8.6.4 AssignmentTargetType: simple / assignment-pattern) into a
/// Reference Record. Base expressions are evaluated exactly once.
fn make_ref_from_expr(rt : RT, env : Int, this_v : Value, t : Expr) -> Result[Ref, Flow] {
  match t {
    EIdent(n) => {
      let r = if binding_exists(rt, env, n) {
        ref_env(env, n, is_strict(rt))
      } else {
        ref_unresolvable(n, is_strict(rt))
      }
      Ok(r)
    }
    EMember(o, k) => {
      let ov = match eval_expr(rt, env, this_v, o) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      Ok(ref_prop(ov, k, is_strict(rt)))
    }
    EIndex(o, i) => {
      let ov = match eval_expr(rt, env, this_v, o) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      let kv = match eval_expr(rt, env, this_v, i) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      Ok(ref_prop(ov, to_string(kv, rt), is_strict(rt)))
    }
    _ => Err(FThrow(error_obj(rt, "ReferenceError", "invalid assignment target")))
  }
}
