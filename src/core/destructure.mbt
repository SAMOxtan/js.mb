/// ECMA-262 17th edition, 8.6.2 RS: BindingInitialization, applied to
/// *assignment* patterns (13.15.1 Destructuring Assignment).
///
/// The clause 8 static pass (spec_assignment_pattern) has already validated
/// the shape of the LHS; this module performs the runtime PutValue for each
/// target through reference.mbt, so destructuring and simple assignment
/// share exactly one PutValue / GetValue implementation.

/// 8.4.5 RS: NamedEvaluation. An anonymous function/class expression that
/// is the RHS of an assignment to an IdentifierReference receives the
/// identifier as its "name" property. Member-expression assignment targets
/// do NOT trigger it (verified against Node: `o.m = function(){}` has
/// name ""), so callers only invoke this for EIdent targets.
fn named_evaluation(rt : RT, v : Value, name : String) -> Value {
  match v {
    VFunc(fid) => {
      if fid >= 0 && fid < rt.funcs.length() && rt.funcs[fid].name == "" {
        set_func_prop(rt, fid, "name", VStr(name))
      }
      v
    }
    _ => v
  }
}

/// Destructuring assignment. `t` is an AssignmentPattern (EArray / EObject)
/// or a simple target; `v` is the RHS value. Nested patterns recurse.
fn assign_pattern(rt : RT, env : Int, this_v : Value, t : Expr, v : Value) -> Result[Unit, Flow] {
  if spec_simple_target(t) {
    return match make_ref_from_expr(rt, env, this_v, t) {
      Ok(r) => put_value(rt, r, v)
      Err(e) => Err(e)
    }
  }
  match t {
    EArray(items) => {
      // 8.6.3 IteratorBindingInitialization is simplified to Array/String
      // element access (see README); the full iterator protocol is a
      // documented limitation.
      let elems = array_elems(rt, v)
      let mut i = 0
      let mut j = 0
      while i < items.length() {
        match items[i] {
          EHole => { if j < elems.length() { j = j + 1 } }
          ESpread(x) => {
            let tail : Array[Value] = []
            while j < elems.length() {
              tail.push(elems[j])
              j = j + 1
            }
            let arr = make_array(rt, tail)
            let _ = match assign_pattern(rt, env, this_v, x, arr) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
          }
          x => {
            let xval = if j < elems.length() { elems[j] } else { VUndefined }
            j = j + 1
            let _ = match assign_pattern(rt, env, this_v, x, xval) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
          }
        }
        i = i + 1
      }
      Ok(())
    }
    EObject(props) => {
      let mut i = 0
      while i < props.length() {
        match props[i] {
          PropKV(k, val) => {
            // 7.3.2 Get / 6.2.5.5 GetValue: a getter may run, and a nullish
            // base must throw TypeError rather than yield undefined.
            let pv = match get_value(rt, ref_prop(v, k, is_strict(rt))) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
            let _ = match assign_pattern(rt, env, this_v, val, pv) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
          }
          PropComputed(ke, ve) => {
            let kv = match eval_expr(rt, env, this_v, ke) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
            let pv = match get_value(rt, ref_prop(v, to_string(kv, rt), is_strict(rt))) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
            let _ = match assign_pattern(rt, env, this_v, ve, pv) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
          }
          _ => return Err(FThrow(error_obj(rt, "ReferenceError",
                                          "invalid assignment target")))
        }
        i = i + 1
      }
      Ok(())
    }
    _ => Err(FThrow(error_obj(rt, "ReferenceError", "invalid assignment target")))
  }
}
