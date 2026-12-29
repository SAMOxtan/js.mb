/// ECMA-262 17th edition, 8.6.2 RS: BindingInitialization, applied to
/// *assignment* patterns (13.15.1 Destructuring Assignment).
///
/// The clause 8 static pass (spec_assignment_pattern) has already validated
/// the shape of the LHS; this module performs the runtime PutValue for each
/// target through reference.mbt, so destructuring and simple assignment
/// share exactly one PutValue / GetValue implementation.

///|
/// 8.4.5 RS: NamedEvaluation. An anonymous function/class expression that
/// is the RHS of an assignment to an IdentifierReference receives the
/// identifier as its "name" property. Member-expression assignment targets
/// do NOT trigger it (verified against Node: `o.m = function(){}` has
/// name ""), so callers only invoke this for EIdent targets.
fn named_evaluation(rt : RT, v : Value, name : String) -> Value {
  match v {
    VFunc(fid) => {
      // 15.7.14 / 8.4.5: a class that defines its OWN static `name`
      // member (`class { static name() {} }`) already has a name property,
      // so NamedEvaluation must NOT overwrite it with the binding name.
      // That property lives in the function object's hidden props map.
      let owns_name = if fid >= 0 &&
        fid < rt.funcs.length() &&
        rt.funcs[fid].props.contains("name") {
        // A class's OWN static `name` member is a function/object value,
        // while ordinary functions carry their (possibly empty) name as a
        // String in props. Only the former suppresses NamedEvaluation.
        match rt.funcs[fid].props["name"] {
          VStr(_) => false
          _ => true
        }
      } else {
        false
      }
      if fid >= 0 &&
        fid < rt.funcs.length() &&
        rt.funcs[fid].name == "" &&
        owns_name == false {
        set_func_prop(rt, fid, "name", VStr(name))
      }
      v
    }
    _ => v
  }
}

///|
/// Destructuring assignment. `t` is an AssignmentPattern (EArray / EObject)
/// or a simple target; `v` is the RHS value. Nested patterns recurse.
fn assign_pattern(
  rt : RT,
  env : Int32,
  this_v : Value,
  t : Expr,
  v : Value,
) -> Result[Unit, Flow] {
  if spec_simple_target(t) {
    return match make_ref_from_expr(rt, env, this_v, t) {
      Ok(r) => put_value(rt, r, v)
      Err(e) => Err(e)
    }
  }
  // 13.15.1 AssignmentElement with an Initializer: `x = default` is parsed
  // as EAssign("=", target, default) in expression grammar. Only the
  // undefined value triggers the initializer (8.6.2 RS).
  match t {
    EAssign("=", target, d) if v is VUndefined =>
      match result_of_comp(eval_expr(rt, env, this_v, d)) {
        Ok(dv) => {
          let out = if spec_is_anonymous_function_definition(d) {
            match target {
              EIdent(n) => named_evaluation(rt, dv, n)
              _ => dv
            }
          } else {
            dv
          }
          assign_pattern(rt, env, this_v, target, out)
        }
        Err(e) => Err(e)
      }
    EAssign("=", target, _) => assign_pattern(rt, env, this_v, target, v)
    _ => assign_pattern_dispatch(rt, env, this_v, t, v)
  }
}

///|
/// 13.15.1 AssignmentElement: put through an already-evaluated lRef,
/// applying the Initializer (and NamedEvaluation) on that same reference.
fn dstr_put(
  rt : RT,
  env : Int32,
  this_v : Value,
  t : Expr,
  lr : Ref?,
  v : Value,
) -> Result[Unit, Flow] {
  match lr {
    Some(r) => {
      let out = match t {
        EAssign("=", tgt, d) if v is VUndefined =>
          match result_of_comp(eval_expr(rt, env, this_v, d)) {
            Ok(dv) =>
              if spec_is_anonymous_function_definition(d) {
                match tgt {
                  EIdent(n) => named_evaluation(rt, dv, n)
                  _ => dv
                }
              } else {
                dv
              }
            Err(e) => return Err(e)
          }
        _ => v
      }
      put_value(rt, r, out)
    }
    None => assign_pattern(rt, env, this_v, t, v)
  }
}

///|
/// 12.15.5.4 KeyedDestructuringAssignmentEvaluation step 1: evaluate the
/// DestructuringAssignmentTarget's lRef BEFORE step 2's GetV. A simple
/// target (or the target inside an Initializer) yields a Reference; nested
/// patterns are handled by assign_pattern at PutValue time.
fn dstr_lref(
  rt : RT,
  env : Int32,
  this_v : Value,
  t : Expr,
) -> Result[Ref?, Flow] {
  let tgt = match t {
    EAssign("=", x, _) => x
    x => x
  }
  if spec_simple_target(tgt) {
    match make_ref_from_expr(rt, env, this_v, tgt) {
      Ok(r) => Ok(Some(r))
      Err(e) => Err(e)
    }
  } else {
    Ok(None)
  }
}

///|
fn assign_pattern_dispatch(
  rt : RT,
  env : Int32,
  this_v : Value,
  t : Expr,
  v : Value,
) -> Result[Unit, Flow] {
  match t {
    EArray(items) => {
      // 8.6.3 / 13.15.1: the assignment pattern uses the SAME iterator
      // protocol as binding patterns (GetIterator / IteratorStep /
      // IteratorClose), not array element access.
      // 13.15.1 / 8.6.2.2: the AssignmentRestElement does NOT consume an
      // IteratorStep of its own. `count` is the number of elements BEFORE
      // the rest; counting the spread itself stole one value from the rest
      // array (`[a, ...b] = [1,2,3]` produced b=[3] instead of [2,3]).
      let mut has_rest = false
      let mut count = items.length()
      let mut k = 0
      while k < items.length() {
        match items[k] {
          ESpread(_) if has_rest == false => {
            has_rest = true
            count = k
          }
          _ => ()
        }
        k = k + 1
      }
      // 13.15.1: GetIterator first, then each AssignmentElement evaluates
      // its lRef BEFORE the matching IteratorStepValue. A throwing computed
      // key must therefore IteratorClose without ever calling next().
      let it = match iter_get(rt, v) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      // 13.15.1 DestructuringAssignmentEvaluation: for EACH element the
      // lRef is evaluated BEFORE that element's IteratorStepValue. A
      // throwing computed key in element 2 must therefore see exactly one
      // next() call (element 1's step), then IteratorClose without any
      // further step. Collecting all lRefs up front (or all steps up front)
      // loses this interleaving.
      let refs : Array[Ref?] = []
      let vals : Array[Value] = []
      let rest_vals : Array[Value] = []
      let mut done = false
      let mut ri = 0
      while ri < count {
        let tgt = match items[ri] {
          EAssign("=", t, _) => t
          x => x
        }
        if spec_simple_target(tgt) {
          let r = match make_ref_from_expr(rt, env, this_v, tgt) {
            Ok(x) => x
            Err(e) => {
              let _ = iter_close(rt, it)
              return Err(e)
            }
          }
          refs.push(Some(r))
        } else {
          refs.push(None)
        }
        if done {
          vals.push(VUndefined)
        } else {
          match iter_step_value(rt, it) {
            Ok(None) => {
              done = true
              vals.push(VUndefined)
            }
            Ok(Some(x)) => vals.push(x)
            // 7.4.3: an abrupt IteratorStepValue does NOT IteratorClose.
            Err(e) => return Err(e)
          }
        }
        ri = ri + 1
      }
      if has_rest {
        // AssignmentRestElement: its lRef is evaluated BEFORE the
        // remaining IteratorStepValues are collected into the rest array.
        let tgt = match items[count] {
          ESpread(x) => x
          x => x
        }
        if spec_simple_target(tgt) {
          let r = match make_ref_from_expr(rt, env, this_v, tgt) {
            Ok(x) => x
            Err(e) => {
              let _ = iter_close(rt, it)
              return Err(e)
            }
          }
          refs.push(Some(r))
        } else {
          refs.push(None)
        }
        let mut stepping = done == false
        while stepping {
          match iter_step_value(rt, it) {
            Ok(None) => stepping = false
            Ok(Some(x)) => rest_vals.push(x)
            Err(e) => return Err(e)
          }
        }
      }
      let c : IterCollect = {
        items: vals,
        rest: rest_vals,
        iterator: it,
        needs_close: done == false && has_rest == false,
      }
      let mut i = 0
      while i < items.length() {
        let r = match items[i] {
          EHole => Ok(())
          ESpread(x) =>
            dstr_put(rt, env, this_v, x, refs[i], make_array(rt, c.rest))
          x =>
            if i < c.items.length() {
              dstr_put(rt, env, this_v, x, refs[i], c.items[i])
            } else {
              dstr_put(rt, env, this_v, x, refs[i], VUndefined)
            }
        }
        match r {
          Ok(_) => ()
          Err(e) => {
            if c.needs_close {
              let _ = iter_close(rt, c.iterator)
            }
            return Err(e)
          }
        }
        i = i + 1
      }
      if c.needs_close {
        match iter_close(rt, c.iterator) {
          Err(e) => return Err(e)
          Ok(_) => ()
        }
      }
      Ok(())
    }
    EObject(props) => {
      // 7.2.1 RequireObjectCoercible: only null/undefined throw. Going
      // through ref_prop(v, "") would invoke a Proxy's `get` trap with an
      // empty key (object-rest-proxy-get-not-called-on-dontenum-keys.js
      // asserts the get trap sees ONLY the enumerable keys).
      if is_nullish(v) {
        return Err(
          FThrow(
            error_obj(rt, "TypeError", "Cannot destructure null or undefined"),
          ),
        )
      }
      // 13.15.1 ObjectAssignmentPattern: evaluate every named property
      // exactly once (computed keys may have side effects), then build the
      // RestElement's object from the REMAINING own keys. One pass keeps
      // Get/GetValue order and never re-reads a getter.
      let used : Array[String] = []
      let mut rest_target : Expr? = None
      let mut i = 0
      while i < props.length() {
        match props[i] {
          PropKV(k, val) => {
            // 12.15.5.4: lRef BEFORE GetV, same channel as PropComputed.
            // A member target with an uninitialized `this` must throw its
            // ReferenceError before the RHS getter is ever called.
            let lr = match dstr_lref(rt, env, this_v, val) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
            let pv = match get_value(rt, ref_prop(v, k, is_strict(rt))) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
            used.push(k)
            let _ = match dstr_put(rt, env, this_v, val, lr, pv) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
          }
          PropComputed(ke, ve) => {
            let kv = match result_of_comp(eval_expr(rt, env, this_v, ke)) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
            // 13.15.5.2: `name` is the result of ToPropertyKey, which for
            // an object key runs its user-defined toString/@@toPrimitive.
            // The internal to_string() projection returns "[object Object]"
            // and skips those observable side effects, so the subsequent
            // GetV reads the wrong property entirely.
            let k = match to_property_key_checked(kv, rt) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
            // 12.15.5.4: lRef is evaluated BEFORE GetV(value, propertyName).
            // Computing the target's computed key is observable (targetKey()
            // and the base's getters), so doing GetV first inverted the log.
            let lr = match dstr_lref(rt, env, this_v, ve) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
            let pv = match get_value(rt, ref_prop(v, k, is_strict(rt))) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
            used.push(k)
            let _ = match dstr_put(rt, env, this_v, ve, lr, pv) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
          }
          PropSpread(x) => rest_target = Some(x)
          _ =>
            return Err(
              FThrow(
                error_obj(rt, "ReferenceError", "invalid assignment target"),
              ),
            )
        }
        i = i + 1
      }
      match rest_target {
        Some(x) => {
          let rest = new_obj(rt, "Object", proto_of(rt, "Object"))
          // 7.3.17 CopyDataProperties / 13.15.1: a String RHS is coerced
          // to a String exotic object, whose enumerable own index
          // properties are the individual UTF-16 code units. The runtime
          // keeps string primitives as VStr, so materialize the wrapper.
          let src_v = match v {
            VStr(s) => {
              let id = new_obj(rt, "Object", proto_of(rt, "Object"))
              let mut ci = 0
              while ci < s.length() {
                set_prop(rt, id, ci.to_string(), VStr(char_of(s[ci].to_int())))
                ci = ci + 1
              }
              VObj(id)
            }
            _ => v
          }
          let ks = own_keys(rt, obj_id_of(src_v))
          let mut j = 0
          while j < ks.length() {
            let k = ks[j]
            // `char_of(0)`-prefixed keys are hidden non-enumerable slots;
            // ObjectRest must never copy them.
            let hidden = k.length() > 0 && k[0].to_int() == 0
            if hidden == false && array_has(used, k) == false {
              // 7.3.17 CopyDataProperties: only enumerable own properties
              // are copied. The attribute record decides for ordinary
              // objects (and array-exotic "length"); a Proxy's
              // [[GetOwnProperty]] is the getOwnPropertyDescriptor trap
              // invoked just below, and EVERY key from the ownKeys trap
              // must reach it (object-rest-proxy-get-not-called-on-
              // dontenum-keys.js asserts getOwnKeys == ownKeysResult).
              // Pre-filtering with the target's attribute record skips
              // those trap calls for keys the trap itself marks
              // non-enumerable.
              let sid = obj_id_of(src_v)
              let src_is_proxy = sid >= 0 &&
                sid < rt.objs.length() &&
                rt.objs[sid].kind == "Proxy"
              if src_is_proxy == false &&
                ch20_is_enumerable(rt, src_v, k) == false {
                j = j + 1
                continue
              }
              // GetOwnProperty before Get. For a Proxy this invokes
              // getOwnPropertyDescriptor; excluded keys must never reach
              // the trap.
              let copy = match proxy_should_copy_key(rt, obj_id_of(src_v), k) {
                Ok(b) => b
                Err(e) => return Err(e)
              }
              if copy == false {
                j = j + 1
                continue
              }
              let pv = match get_value(rt, ref_prop(src_v, k, is_strict(rt))) {
                Ok(__jsmb_v) => __jsmb_v
                Err(__jsmb_e) => return Err(__jsmb_e)
              }
              set_prop(rt, rest, k, pv)
            }
            j = j + 1
          }
          let _ = match assign_pattern(rt, env, this_v, x, VObj(rest)) {
            Ok(__jsmb_v) => __jsmb_v
            Err(__jsmb_e) => return Err(__jsmb_e)
          }
        }
        None => ()
      }
      Ok(())
    }
    _ =>
      Err(FThrow(error_obj(rt, "ReferenceError", "invalid assignment target")))
  }
}
