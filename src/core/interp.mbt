/// Evaluator: expressions, statements, calls, classes and control flow.
/// All non-local control flow travels as Err(Flow) through explicit Result matches.

fn lit_value(l : Lit) -> Value {
  match l {
    LNull => VNull
    LBool(b) => VBool(b)
    LNum(d) => VNum(d)
    LBigInt(s) => VBigInt(s)
    LStr(s) => VStr(s)
    LRegex(p, _) => VStr(p)
  }
}

fn array_has(a : Array[String], s : String) -> Bool {
  let mut i = 0
  while i < a.length() {
    if a[i] == s { return true }
    i = i + 1
  }
  false
}

fn str_lt(a : String, b : String) -> Bool {
  let mut i = 0
  while i < a.length() && i < b.length() {
    let x = a[i].to_int()
    let y = b[i].to_int()
    if x != y { return x < y }
    i = i + 1
  }
  a.length() < b.length()
}

fn to_primitive(v : Value, rt : RT) -> Value {
  match v {
    VObj(_) | VFunc(_) | VNative(_) => VStr(to_string(v, rt))
    _ => v
  }
}

/// 9.4.2 ResolveBinding / 6.2.5 IsUnresolvableReference. Unlike lookup_var,
/// this distinguishes "declared but undefined" from "not declared at all".
fn binding_exists(rt : RT, env : Int, name : String) -> Bool {
  let mut cur = env
  let mut hops = 0
  while cur >= 0 && cur < rt.envs.length() && hops < 64 {
    let e = rt.envs[cur]
    if e.vars.contains(name) { return true }
    cur = e.parent[0]
    hops = hops + 1
  }
  let g = rt.global[0]
  if g >= 0 && g < rt.objs.length() {
    let mut cur = g
    let mut h = 0
    while cur >= 0 && cur < rt.objs.length() && h < 64 {
      let o = rt.objs[cur]
      if o.props.contains(name) { return true }
      cur = o.proto[0]
      h = h + 1
    }
  }
  false
}

/// 10.1.8 [[Get]] / 10.1.9 [[Set]] for accessor properties. Dispatch lives
/// here (not in `get_prop`) so an abrupt completion from the accessor body is
/// propagated as a Flow instead of being swallowed into a plain Value.
fn get_prop_accessor(rt : RT, ov : Value, key : String) -> Result[Value, Flow] {
  let oid = obj_id_of(ov)
  if oid >= 0 && oid < rt.objs.length() {
    let o = rt.objs[oid]
    if o.getters.contains(key) {
      let g = o.getters[key]
      if g >= 0 { return call_value(rt, ov, VFunc(g), []) }
    }
  }
  Ok(get_value_prop(rt, ov, key))
}

fn set_prop_accessor(rt : RT, ov : Value, key : String, v : Value) -> Result[Unit, Flow] {
  let oid = obj_id_of(ov)
  if oid >= 0 && oid < rt.objs.length() {
    let o = rt.objs[oid]
    if o.setters.contains(key) {
      let s = o.setters[key]
      if s >= 0 {
        let _ = match call_value(rt, ov, VFunc(s), [v]) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
        return Ok(())
      }
    }
  }
  set_value_prop(rt, ov, key, v)
  Ok(())
}

fn lookup_var(rt : RT, env : Int, name : String) -> Value {
  let mut cur = env
  let mut hops = 0
  while cur >= 0 && cur < rt.envs.length() && hops < 64 {
    let e = rt.envs[cur]
    if e.vars.contains(name) { return e.vars[name] }
    cur = e.parent[0]
    hops = hops + 1
  }
  let g = rt.global[0]
  if g >= 0 { return get_prop(rt, g, name) }
  VUndefined
}

fn assign_var(rt : RT, env : Int, name : String, v : Value) -> Unit {
  let mut cur = env
  let mut hops = 0
  while cur >= 0 && cur < rt.envs.length() && hops < 64 {
    let e = rt.envs[cur]
    if e.vars.contains(name) {
      e.vars[name] = v
      return
    }
    cur = e.parent[0]
    hops = hops + 1
  }
  let g = rt.global[0]
  if g >= 0 { set_prop(rt, g, name, v) }
}

fn bind_params(rt : RT, env : Int, params : Array[Param], args : Array[Value]) -> Result[Unit, Flow] {
  let mut ai = 0
  let mut i = 0
  while i < params.length() {
    match params[i] {
      PSimple(n) => {
        let v = if ai < args.length() { args[ai] } else { VUndefined }
        rt.envs[env].vars[n] = v
        ai = ai + 1
      }
      PDefault(n, d) => {
        let mut v = if ai < args.length() { args[ai] } else { VUndefined }
        if v is VUndefined { v = match eval_expr(rt, env, VUndefined, d) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) } }
        rt.envs[env].vars[n] = v
        ai = ai + 1
      }
      PRest(n) => {
        let tail : Array[Value] = []
        let mut j = ai
        while j < args.length() {
          tail.push(args[j])
          j = j + 1
        }
        rt.envs[env].vars[n] = make_array(rt, tail)
        ai = args.length()
      }
    }
    i = i + 1
  }
  Ok(())
}

fn bind_pattern(rt : RT, env : Int, pat : Pat, v : Value) -> Result[Unit, Flow] {
  match pat {
    PatIdent(n) => {
      if n != "_hole" { rt.envs[env].vars[n] = v }
      Ok(())
    }
    PatDefault(p, d) => {
      if v is VUndefined {
        let dv = match eval_expr(rt, env, VUndefined, d) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
        bind_pattern(rt, env, p, dv)
      } else {
        bind_pattern(rt, env, p, v)
      }
    }
    PatArray(items, rest) => {
      let elems = array_elems(rt, v)
      let mut i = 0
      while i < items.length() {
        let x = if i < elems.length() { elems[i] } else { VUndefined }
        let _ = match bind_pattern(rt, env, items[i], x) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
        i = i + 1
      }
      match rest {
        Some(r) => {
          let tail : Array[Value] = []
          let mut j = items.length()
          while j < elems.length() {
            tail.push(elems[j])
            j = j + 1
          }
          bind_pattern(rt, env, r, make_array(rt, tail))
        }
        None => Ok(())
      }
    }
    PatObject(fields, rest) => {
      let used : Array[String] = []
      let mut i = 0
      while i < fields.length() {
        let (k, p) = fields[i]
        used.push(k)
        let _ = match bind_pattern(rt, env, p, get_value_prop(rt, v, k)) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
        i = i + 1
      }
      match rest {
        Some(r) => {
          let id = new_obj(rt, "Object", proto_of(rt, "Object"))
          let ks = own_keys(rt, obj_id_of(v))
          let mut j = 0
          while j < ks.length() {
            if array_has(used, ks[j]) == false {
              set_prop(rt, id, ks[j], get_value_prop(rt, v, ks[j]))
            }
            j = j + 1
          }
          bind_pattern(rt, env, r, VObj(id))
        }
        None => Ok(())
      }
    }
  }
}

fn read_target(rt : RT, env : Int, this_v : Value, t : Expr) -> Result[Value, Flow] {
  match t {
    EIdent(n) => Ok(lookup_var(rt, env, n))
    EMember(o, k) => {
      let ov = match eval_expr(rt, env, this_v, o) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      get_prop_accessor(rt, ov, k)
    }
    EIndex(o, i) => {
      let ov = match eval_expr(rt, env, this_v, o) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      let kv = match eval_expr(rt, env, this_v, i) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      get_prop_accessor(rt, ov, to_string(kv, rt))
    }
    _ => eval_expr(rt, env, this_v, t)
  }
}

fn assign_target(rt : RT, env : Int, this_v : Value, t : Expr, v : Value) -> Result[Unit, Flow] {
  match t {
    EIdent(n) => {
      // 9.1.1.1.5 SetMutableBinding: an immutable binding rejects assignment.
      if binding_is_const(rt, env, n) {
        return Err(FThrow(error_obj(rt, "TypeError", "Assignment to constant variable.")))
      }
      // 6.2.5.6 PutValue: in strict mode an unresolvable Reference throws
      // ReferenceError instead of creating a property on the global object.
      if rt.strict.length() > 0 && rt.strict[0] && binding_exists(rt, env, n) == false {
        return Err(FThrow(error_obj(rt, "ReferenceError", n + " is not defined")))
      }
      assign_var(rt, env, n, v)
      Ok(())
    }
    EMember(o, k) => {
      let ov = match eval_expr(rt, env, this_v, o) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      set_prop_accessor(rt, ov, k, v)
    }
    EIndex(o, i) => {
      let ov = match eval_expr(rt, env, this_v, o) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      let kv = match eval_expr(rt, env, this_v, i) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      set_prop_accessor(rt, ov, to_string(kv, rt), v)
    }
    _ => Err(FThrow(error_obj(rt, "ReferenceError", "invalid assignment target")))
  }
}

fn instance_of(rt : RT, a : Value, b : Value) -> Bool {
  let pid = obj_id_of(get_value_prop(rt, b, "prototype"))
  if pid < 0 { return false }
  let mut cur = obj_id_of(a)
  let mut hops = 0
  while cur >= 0 && hops < 64 {
    if cur == pid { return true }
    cur = rt.objs[cur].proto[0]
    hops = hops + 1
  }
  false
}

fn apply_binop(rt : RT, op : String, a : Value, b : Value) -> Result[Value, Flow] {
  if op == "+" {
    let av = to_primitive(a, rt)
    let bv = to_primitive(b, rt)
    match (av, bv) {
      (VStr(x), _) => return Ok(VStr(x + to_string(bv, rt)))
      (_, VStr(y)) => return Ok(VStr(to_string(av, rt) + y))
      _ => ()
    }
    return Ok(VNum(to_number(av, rt) + to_number(bv, rt)))
  }
  let x = to_number(a, rt)
  let y = to_number(b, rt)
  if op == "-" { return Ok(VNum(x - y)) }
  if op == "*" { return Ok(VNum(x * y)) }
  if op == "/" { return Ok(VNum(x / y)) }
  if op == "%" {
    if y == 0.0 { return Ok(VNum(nan())) }
    return Ok(VNum(x - floor_d(x / y) * y))
  }
  if op == "**" { return Ok(VNum(pow_d(x, y))) }
  if op == "==" { return Ok(VBool(loose_eq(a, b, rt))) }
  if op == "!=" { return Ok(VBool(loose_eq(a, b, rt) == false)) }
  if op == "===" { return Ok(VBool(strict_eq(a, b))) }
  if op == "!==" { return Ok(VBool(strict_eq(a, b) == false)) }
  if op == "<" || op == ">" || op == "<=" || op == ">=" {
    let mut cmp = 0
    match (a, b) {
      (VStr(sa), VStr(sb)) => {
        if str_lt(sa, sb) { cmp = -1 }
        else if str_lt(sb, sa) { cmp = 1 }
      }
      _ => {
        if x < y { cmp = -1 }
        else if x > y { cmp = 1 }
      }
    }
    if op == "<" { return Ok(VBool(cmp < 0)) }
    if op == ">" { return Ok(VBool(cmp > 0)) }
    if op == "<=" { return Ok(VBool(cmp <= 0)) }
    return Ok(VBool(cmp >= 0))
  }
  if op == "in" { return Ok(VBool(has_prop(rt, obj_id_of(b), to_string(a, rt)))) }
  if op == "instanceof" { return Ok(VBool(instance_of(rt, a, b))) }
  let ia = to_integer(a, rt)
  let ib = to_integer(b, rt)
  if op == "&" { return Ok(VNum((ia & ib).to_double())) }
  if op == "|" { return Ok(VNum((ia | ib).to_double())) }
  if op == "^" { return Ok(VNum((ia ^ ib).to_double())) }
  if op == "<<" { return Ok(VNum((ia << ib).to_double())) }
  if op == ">>" || op == ">>>" { return Ok(VNum((ia >> ib).to_double())) }
  Err(FError("unsupported binary operator " + op))
}

fn eval_args(rt : RT, env : Int, this_v : Value, exprs : Array[Expr]) -> Result[Array[Value], Flow] {
  let out : Array[Value] = []
  let mut i = 0
  while i < exprs.length() {
    match exprs[i] {
      ESpread(x) => {
        let v = match eval_expr(rt, env, this_v, x) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
        let ae = array_elems(rt, v)
        let mut j = 0
        while j < ae.length() {
          out.push(ae[j])
          j = j + 1
        }
      }
      x => {
        let v = match eval_expr(rt, env, this_v, x) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
        out.push(v)
      }
    }
    i = i + 1
  }
  Ok(out)
}

fn eval_expr(rt : RT, env : Int, this_v : Value, e : Expr) -> Result[Value, Flow] {
  match e {
    ELit(l) => {
      match l {
        LRegex(p, _) => {
          let id = new_obj(rt, "RegExp", proto_of(rt, "RegExp"))
          set_prop(rt, id, "_pattern", VStr(p))
          Ok(VObj(id))
        }
        _ => Ok(lit_value(l))
      }
    }
    EIdent(n) => {
      if n == "undefined" { return Ok(VUndefined) }
      // 9.4.2: an unresolvable Reference throws ReferenceError on GetValue.
      // `typeof` is the one exception (13.5.3) and is handled above.
      if binding_exists(rt, env, n) == false {
        return Err(FThrow(error_obj(rt, "ReferenceError", n + " is not defined")))
      }
      Ok(lookup_var(rt, env, n))
    }
    EThis => Ok(this_v)
    ETemplate(quasis, exprs) => {
      let mut out = ""
      let mut i = 0
      while i < exprs.length() {
        if i < quasis.length() { out = out + quasis[i] }
        let v = match eval_expr(rt, env, this_v, exprs[i]) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
        out = out + to_string(v, rt)
        i = i + 1
      }
      if quasis.length() > exprs.length() { out = out + quasis[quasis.length() - 1] }
      Ok(VStr(out))
    }
    EHole => Ok(VUndefined)
    ESpread(x) => eval_expr(rt, env, this_v, x)
    EArray(items) => {
      let id = new_obj(rt, "Array", proto_of(rt, "Array"))
      let mut i = 0
      while i < items.length() {
        match items[i] {
          EHole => rt.objs[id].elems.push(VUndefined)
          ESpread(x) => {
            let v = match eval_expr(rt, env, this_v, x) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
            let ae = array_elems(rt, v)
            let mut j = 0
            while j < ae.length() {
              rt.objs[id].elems.push(ae[j])
              j = j + 1
            }
          }
          x => {
            let v = match eval_expr(rt, env, this_v, x) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
            rt.objs[id].elems.push(v)
          }
        }
        i = i + 1
      }
      Ok(VObj(id))
    }
    EObject(props) => {
      let id = new_obj(rt, "Object", proto_of(rt, "Object"))
      let mut i = 0
      while i < props.length() {
        match props[i] {
          PropKV(k, ve) => {
            let v = match eval_expr(rt, env, this_v, ve) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
            set_prop(rt, id, k, v)
          }
          PropComputed(ke, ve) => {
            let kv = match eval_expr(rt, env, this_v, ke) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
            let v = match eval_expr(rt, env, this_v, ve) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
            set_prop(rt, id, to_string(kv, rt), v)
          }
          PropMethod(k, params, body) => {
            let f = make_func(rt, k, params, body, env, false, false, VUndefined, "")
            set_prop(rt, id, k, f)
          }
          PropAccessor(k, is_get, params, body) => {
            let f = make_func(rt, k, params, body, env, false, false, VUndefined, "")
            let fid = func_id_of(f)
            if is_get {
              define_accessor(rt, id, k, fid, -1)
            } else {
              define_accessor(rt, id, k, -1, fid)
            }
          }
          PropSpread(x) => {
            let v = match eval_expr(rt, env, this_v, x) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
            let sid = obj_id_of(v)
            if sid >= 0 {
              let ks = own_keys(rt, sid)
              let mut j = 0
              while j < ks.length() {
                set_prop(rt, id, ks[j], get_prop(rt, sid, ks[j]))
                j = j + 1
              }
            }
          }
        }
        i = i + 1
      }
      Ok(VObj(id))
    }
    EFunc(name, params, body, is_async) => {
      let n = match name { Some(x) => x; None => "" }
      Ok(make_func(rt, n, params, body, env, false, is_async, VUndefined, ""))
    }
    EArrow(params, body, is_async) => {
      let b = match body {
        ABExpr(x) => [SReturn(Some(x))]
        ABBlock(s) => s
      }
      Ok(make_func(rt, "", params, b, env, true, is_async, this_v, ""))
    }
    EClass(name, parent, elems) => make_class(rt, env, this_v, name, parent, elems)
    EUnary(op, x) => {
      if op == "typeof" {
        match x {
          EIdent(n) => return Ok(VStr(js_typeof(lookup_var(rt, env, n), rt)))
          _ => ()
        }
      }
      if op == "delete" {
        match x {
          EMember(o, k) => {
            let ov = match eval_expr(rt, env, this_v, o) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
            return Ok(VBool(delete_prop(rt, obj_id_of(ov), k)))
          }
          EIndex(o, i) => {
            let ov = match eval_expr(rt, env, this_v, o) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
            let kv = match eval_expr(rt, env, this_v, i) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
            return Ok(VBool(delete_prop(rt, obj_id_of(ov), to_string(kv, rt))))
          }
          _ => return Ok(VBool(true))
        }
      }
      let v = match eval_expr(rt, env, this_v, x) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      if op == "typeof" { return Ok(VStr(js_typeof(v, rt))) }
      if op == "void" { return Ok(VUndefined) }
      if op == "!" { return Ok(VBool(to_boolean(v, rt) == false)) }
      if op == "+" { return Ok(VNum(to_number(v, rt))) }
      if op == "-" { return Ok(VNum(-to_number(v, rt))) }
      if op == "~" { return Ok(VNum((-to_integer(v, rt) - 1).to_double())) }
      Err(FError("unsupported unary operator " + op))
    }
    EUpdate(op, x, prefix) => {
      let old = match read_target(rt, env, this_v, x) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      let d = to_number(old, rt)
      let nv = VNum(if op == "++" { d + 1.0 } else { d - 1.0 })
      let _ = match assign_target(rt, env, this_v, x, nv) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      Ok(if prefix { nv } else { old })
    }
    EBinary(op, a, b) => {
      if op == "&&" || op == "||" || op == "??" {
        let av = match eval_expr(rt, env, this_v, a) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
        if op == "&&" && to_boolean(av, rt) == false { return Ok(av) }
        if op == "||" && to_boolean(av, rt) { return Ok(av) }
        if op == "??" && is_nullish(av) == false { return Ok(av) }
        return eval_expr(rt, env, this_v, b)
      }
      let av = match eval_expr(rt, env, this_v, a) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      let bv = match eval_expr(rt, env, this_v, b) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      apply_binop(rt, op, av, bv)
    }
    EAssign(op, target, ve) => {
      if op == "=" {
        let v = match eval_expr(rt, env, this_v, ve) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
        let _ = match assign_target(rt, env, this_v, target, v) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
        return Ok(v)
      }
      if op == "&&=" || op == "||=" || op == "??=" {
        let old = match read_target(rt, env, this_v, target) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
        let proceed = if op == "&&=" {
          to_boolean(old, rt)
        } else if op == "||=" {
          to_boolean(old, rt) == false
        } else {
          is_nullish(old)
        }
        if proceed == false { return Ok(old) }
        let v = match eval_expr(rt, env, this_v, ve) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
        let _ = match assign_target(rt, env, this_v, target, v) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
        return Ok(v)
      }
      let old = match read_target(rt, env, this_v, target) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      let rhs = match eval_expr(rt, env, this_v, ve) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      let binop = slice_str(op, 0, op.length() - 1)
      let v = match apply_binop(rt, binop, old, rhs) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      let _ = match assign_target(rt, env, this_v, target, v) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      Ok(v)
    }
    ECond(c, a, b) => {
      let cv = match eval_expr(rt, env, this_v, c) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      if to_boolean(cv, rt) { eval_expr(rt, env, this_v, a) }
      else { eval_expr(rt, env, this_v, b) }
    }
    EMember(o, k) => {
      let ov = match eval_expr(rt, env, this_v, o) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      get_prop_accessor(rt, ov, k)
    }
    EIndex(o, i) => {
      let ov = match eval_expr(rt, env, this_v, o) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      let kv = match eval_expr(rt, env, this_v, i) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      get_prop_accessor(rt, ov, to_string(kv, rt))
    }
    EOptMember(o, k) => {
      let ov = match eval_expr(rt, env, this_v, o) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      if is_nullish(ov) { Ok(VUndefined) } else { get_prop_accessor(rt, ov, k) }
    }
    EOptIndex(o, i) => {
      let ov = match eval_expr(rt, env, this_v, o) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      if is_nullish(ov) { return Ok(VUndefined) }
      let kv = match eval_expr(rt, env, this_v, i) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      get_prop_accessor(rt, ov, to_string(kv, rt))
    }
    ECall(callee_expr, arg_exprs, optional) => {
      let mut tv = this_v
      let callee = match callee_expr {
        EMember(o, k) => {
          let ov = match eval_expr(rt, env, this_v, o) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
          if optional && is_nullish(ov) { return Ok(VUndefined) }
          tv = ov
          get_value_prop(rt, ov, k)
        }
        EIndex(o, i) => {
          let ov = match eval_expr(rt, env, this_v, o) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
          if optional && is_nullish(ov) { return Ok(VUndefined) }
          let kv = match eval_expr(rt, env, this_v, i) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
          tv = ov
          get_value_prop(rt, ov, to_string(kv, rt))
        }
        EOptMember(o, k) => {
          let ov = match eval_expr(rt, env, this_v, o) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
          if is_nullish(ov) { return Ok(VUndefined) }
          tv = ov
          get_value_prop(rt, ov, k)
        }
        EOptIndex(o, i) => {
          let ov = match eval_expr(rt, env, this_v, o) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
          if is_nullish(ov) { return Ok(VUndefined) }
          let kv = match eval_expr(rt, env, this_v, i) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
          tv = ov
          get_value_prop(rt, ov, to_string(kv, rt))
        }
        _ => match eval_expr(rt, env, this_v, callee_expr) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      }
      if optional && is_nullish(callee) { return Ok(VUndefined) }
      let argv = match eval_args(rt, env, this_v, arg_exprs) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      let saved_eval_env = rt.eval_env[0]
      rt.eval_env[0] = env
      let call_result = call_value(rt, tv, callee, argv)
      rt.eval_env[0] = saved_eval_env
      call_result
    }
    ENew(callee_expr, arg_exprs) => {
      let callee = match eval_expr(rt, env, this_v, callee_expr) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      let argv = match eval_args(rt, env, this_v, arg_exprs) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      construct(rt, callee, argv)
    }
    EYield(_) => Ok(VUndefined)
    EAwait(x) => {
      let v = match eval_expr(rt, env, this_v, x) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      Ok(promise_value(rt, v))
    }
    ESeq(items) => {
      let mut last = VUndefined
      let mut i = 0
      while i < items.length() {
        last = match eval_expr(rt, env, this_v, items[i]) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
        i = i + 1
      }
      Ok(last)
    }
  }
}

fn make_class(
  rt : RT,
  env : Int,
  this_v : Value,
  name : Option[String],
  parent : Option[Expr],
  elems : Array[ClassElem],
) -> Result[Value, Flow] {
  let parent_proto = match parent {
    Some(pe) => {
      let pv = match eval_expr(rt, env, this_v, pe) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      let pp = get_value_prop(rt, pv, "prototype")
      match pp {
        VObj(i) => i
        _ => proto_of(rt, "Object")
      }
    }
    None => proto_of(rt, "Object")
  }
  let proto = new_obj(rt, "Object", parent_proto)
  let field_stmts : Array[Stmt] = []
  let ctor_params : Array[Param] = []
  let ctor_body : Array[Stmt] = []
  let mut i = 0
  while i < elems.length() {
    match elems[i] {
      CEField(k, init, st) => {
        if st == false {
          let ve = match init {
            Some(x) => x
            None => EIdent("undefined")
          }
          field_stmts.push(SExpr(EAssign("=", EMember(EThis, k), ve)))
        }
      }
      CEMethod(k, params, body, st) => {
        if k == "constructor" && st == false {
          let mut j = 0
          while j < params.length() {
            ctor_params.push(params[j])
            j = j + 1
          }
          let mut j2 = 0
          while j2 < body.length() {
            ctor_body.push(body[j2])
            j2 = j2 + 1
          }
        } else if st == false {
          let f = make_func(rt, k, params, body, env, false, false, VUndefined, "")
          set_prop(rt, proto, k, f)
        }
      }
      CEStaticBlock(stmts) => {
        let _ = match exec_block(rt, env, this_v, stmts) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      }
    }
    i = i + 1
  }
  let body : Array[Stmt] = []
  let mut j3 = 0
  while j3 < field_stmts.length() {
    body.push(field_stmts[j3])
    j3 = j3 + 1
  }
  let mut j4 = 0
  while j4 < ctor_body.length() {
    body.push(ctor_body[j4])
    j4 = j4 + 1
  }
  let cname = match name { Some(n) => n; None => "" }
  let ctor = make_func(rt, cname, ctor_params, body, env, false, false, VUndefined, "")
  let cid = func_id_of(ctor)
  set_func_prop(rt, cid, "prototype", VObj(proto))
  set_func_prop(rt, cid, "name", VStr(cname))
  let mut i2 = 0
  while i2 < elems.length() {
    match elems[i2] {
      CEMethod(k, params, b, st) => {
        if st && k != "constructor" {
          let f = make_func(rt, k, params, b, env, false, false, VUndefined, "")
          set_func_prop(rt, cid, k, f)
        }
      }
      CEField(k, init, st) => {
        if st {
          let v = match init {
            Some(x) => match eval_expr(rt, env, this_v, x) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
            None => VUndefined
          }
          set_func_prop(rt, cid, k, v)
        }
      }
      _ => ()
    }
    i2 = i2 + 1
  }
  Ok(ctor)
}

/// 11.2.1: the longest leading sequence of StringLiteral ExpressionStatements
/// is the Directive Prologue; a "use strict" member makes the function strict.
fn body_is_strict(body : Array[Stmt]) -> Bool {
  let mut i = 0
  while i < body.length() {
    match body[i] {
      SExpr(ELit(LStr(s))) => {
        if s == "use strict" { return true }
        i = i + 1
      }
      _ => return false
    }
  }
  false
}

fn call_value(rt : RT, this_v : Value, callee : Value, args : Array[Value]) -> Result[Value, Flow] {
  match callee {
    VNative(name) => call_native(rt, this_v, name, args)
    VFunc(fid) => {
      if fid < 0 || fid >= rt.funcs.length() {
        return Err(FThrow(error_obj(rt, "TypeError", "invalid function")))
      }
      let f = rt.funcs[fid]
      // 20.2.3 bound functions: a bound `this` overrides the call-site
      // receiver and `_bound_args` prepends partial arguments. The is_nullish
      // fallback is the non-strict `this` substitution (10.2.1 / 9.4.4).
      let tv = if f.is_arrow && f.bound_this.length() > 0 {
        f.bound_this[0]
      } else if f.bound_this.length() > 0 && (f.bound_this[0] is VUndefined) == false {
        f.bound_this[0]
      } else if is_nullish(this_v) && body_is_strict(f.body) == false {
        VObj(rt.global[0])
      } else {
        this_v
      }
      let fargs : Array[Value] = []
      if f.props.contains("_bound_args") {
        let bel = array_elems(rt, f.props["_bound_args"])
        let mut bi = 0
        while bi < bel.length() {
          fargs.push(bel[bi])
          bi = bi + 1
        }
      }
      let mut ai = 0
      while ai < args.length() {
        fargs.push(args[ai])
        ai = ai + 1
      }
      if f.native.length() > 0 { return call_native(rt, tv, f.native, fargs) }
      let env = new_env(rt, f.env)
      // 11.2.2 / 18.2.1: direct eval inherits the caller's environment and
      // strictness; a FunctionBody with its own directive sets it for the call.
      let saved_eval_env = rt.eval_env[0]
      rt.eval_env[0] = env
      rt.envs[env].vars["arguments"] = make_array(rt, fargs)
      let _ = match bind_params(rt, env, f.params, fargs) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      let saved = rt.strict[0]
      rt.strict[0] = f.strict || body_is_strict(f.body)
      let r = match exec_block(rt, env, tv, f.body) {
        Ok(_) => if f.is_async { Ok(make_promise(rt, VUndefined)) } else { Ok(VUndefined) }
        Err(FReturn(v)) => if f.is_async { Ok(make_promise(rt, v)) } else { Ok(v) }
        Err(e) => Err(e)
      }
      rt.strict[0] = saved
      rt.eval_env[0] = saved_eval_env
      r
    }
    _ => Err(FThrow(error_obj(rt, "TypeError", to_string(callee, rt) + " is not a function")))
  }
}

fn construct(rt : RT, callee : Value, args : Array[Value]) -> Result[Value, Flow] {
  match callee {
    VFunc(fid) => {
      let f = rt.funcs[fid]
      if f.native.length() > 0 { return call_native_new(rt, f.native, args) }
      let pv = get_func_prop(rt, fid, "prototype")
      let pid = match pv {
        VObj(i) => i
        _ => proto_of(rt, "Object")
      }
      let obj = new_obj(rt, "Object", pid)
      let r = match call_value(rt, VObj(obj), callee, args) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      match r {
        VObj(_) | VFunc(_) => Ok(r)
        _ => Ok(VObj(obj))
      }
    }
    VNative(n) => call_native_new(rt, n, args)
    _ => Err(FThrow(error_obj(rt, "TypeError", to_string(callee, rt) + " is not a constructor")))
  }
}

fn exec_block(rt : RT, env : Int, this_v : Value, stmts : Array[Stmt]) -> Result[Unit, Flow] {
  let child = new_env(rt, env)
  let mut h = 0
  while h < stmts.length() {
    match stmts[h] {
      SFunc(n, params, body, is_async) => {
        let f = make_func(rt, n, params, body, child, false, is_async, VUndefined, "")
        rt.envs[child].vars[n] = f
      }
      _ => ()
    }
    h = h + 1
  }
  let mut i = 0
  while i < stmts.length() {
    let _ = match exec_stmt(rt, child, this_v, stmts[i]) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
    i = i + 1
  }
  Ok(())
}

fn exec_stmt(rt : RT, env : Int, this_v : Value, s : Stmt) -> Result[Unit, Flow] {
  match s {
    SEmpty | SDebugger => Ok(())
    SExpr(e) => {
      let _ = match eval_expr(rt, env, this_v, e) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      Ok(())
    }
    SVar(k, decls) => {
      let mut i = 0
      while i < decls.length() {
        let (pat, init) = decls[i]
        let v = match init {
          Some(x) => match eval_expr(rt, env, this_v, x) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
          None => VUndefined
        }
        let _ = match bind_pattern(rt, env, pat, v) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
        // 9.1.1.1.3 CreateImmutableBinding for `const` declarations.
        if k is KConst { spec_mark_const(rt, env, pat) }
        i = i + 1
      }
      Ok(())
    }
    SBlock(stmts) => exec_block(rt, env, this_v, stmts)
    SIf(c, a, b) => {
      let cv = match eval_expr(rt, env, this_v, c) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      if to_boolean(cv, rt) {
        exec_stmt(rt, env, this_v, a)
      } else {
        match b {
          Some(x) => exec_stmt(rt, env, this_v, x)
          None => Ok(())
        }
      }
    }
    SWhile(c, body) => {
      let mut hops = 0
      while hops < 100000 {
        let cv = match eval_expr(rt, env, this_v, c) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
        if to_boolean(cv, rt) == false { break }
        match exec_stmt(rt, env, this_v, body) {
          Ok(_) => ()
          Err(FBreak(l)) => if l.length() == 0 { break } else { return Err(FBreak(l)) }
          Err(FContinue(l)) => if l.length() == 0 { () } else { return Err(FContinue(l)) }
          Err(e) => return Err(e)
        }
        hops = hops + 1
      }
      Ok(())
    }
    SDoWhile(body, c) => {
      let mut hops = 0
      while hops < 100000 {
        match exec_stmt(rt, env, this_v, body) {
          Ok(_) => ()
          Err(FBreak(l)) => if l.length() == 0 { break } else { return Err(FBreak(l)) }
          Err(FContinue(l)) => if l.length() == 0 { () } else { return Err(FContinue(l)) }
          Err(e) => return Err(e)
        }
        let cv = match eval_expr(rt, env, this_v, c) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
        if to_boolean(cv, rt) == false { break }
        hops = hops + 1
      }
      Ok(())
    }
    SFor(init, test_expr, update, body) => {
      let loop_env = new_env(rt, env)
      match init {
        Some(x) => {
          let _ = match exec_stmt(rt, loop_env, this_v, x) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
        }
        None => ()
      }
      let mut hops = 0
      while hops < 100000 {
        match test_expr {
          Some(t) => {
            let tv = match eval_expr(rt, loop_env, this_v, t) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
            if to_boolean(tv, rt) == false { break }
          }
          None => ()
        }
        match exec_stmt(rt, loop_env, this_v, body) {
          Ok(_) => ()
          Err(FBreak(l)) => if l.length() == 0 { break } else { return Err(FBreak(l)) }
          Err(FContinue(l)) => if l.length() == 0 { () } else { return Err(FContinue(l)) }
          Err(e) => return Err(e)
        }
        match update {
          Some(u) => {
            let _ = match eval_expr(rt, loop_env, this_v, u) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
          }
          None => ()
        }
        hops = hops + 1
      }
      Ok(())
    }
    SForIn(_, pat, rhs, body, is_of) => {
      let rv = match eval_expr(rt, env, this_v, rhs) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      let keys : Array[Value] = []
      if is_of {
        if is_array(rt, rv) {
          let ae = array_elems(rt, rv)
          let mut i = 0
          while i < ae.length() {
            keys.push(ae[i])
            i = i + 1
          }
        } else {
          let s = to_string(rv, rt)
          let mut i = 0
          while i < s.length() {
            keys.push(VStr(slice_str(s, i, i + 1)))
            i = i + 1
          }
        }
      } else {
        let ks = own_keys(rt, obj_id_of(rv))
        let mut i = 0
        while i < ks.length() {
          keys.push(VStr(ks[i]))
          i = i + 1
        }
      }
      let loop_env = new_env(rt, env)
      let mut j = 0
      while j < keys.length() {
        let _ = match bind_pattern(rt, loop_env, pat, keys[j]) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
        match exec_stmt(rt, loop_env, this_v, body) {
          Ok(_) => ()
          Err(FBreak(l)) => if l.length() == 0 { break } else { return Err(FBreak(l)) }
          Err(FContinue(l)) => if l.length() == 0 { () } else { return Err(FContinue(l)) }
          Err(e) => return Err(e)
        }
        j = j + 1
      }
      Ok(())
    }
    SReturn(e) => {
      let v = match e {
        Some(x) => match eval_expr(rt, env, this_v, x) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
        None => VUndefined
      }
      Err(FReturn(v))
    }
    SBreak(label) => {
      let l = match label { Some(x) => x; None => "" }
      Err(FBreak(l))
    }
    SContinue(label) => {
      let l = match label { Some(x) => x; None => "" }
      Err(FContinue(l))
    }
    SThrow(e) => {
      let v = match eval_expr(rt, env, this_v, e) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      Err(FThrow(v))
    }
    STry(body, catch_clause, fin) => {
      let mut flow : Option[Flow] = None
      match exec_block(rt, env, this_v, body) {
        Ok(_) => ()
        Err(FThrow(v)) => {
          match catch_clause {
            Some((pat, cbody)) => {
              let cenv = new_env(rt, env)
              let _ = match bind_pattern(rt, cenv, pat, v) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
              match exec_block(rt, cenv, this_v, cbody) {
                Ok(_) => ()
                Err(e) => flow = Some(e)
              }
            }
            None => flow = Some(FThrow(v))
          }
        }
        Err(e) => flow = Some(e)
      }
      match fin {
        Some(fbody) => {
          match exec_block(rt, env, this_v, fbody) {
            Ok(_) => ()
            Err(e) => flow = Some(e)
          }
        }
        None => ()
      }
      match flow {
        Some(e) => Err(e)
        None => Ok(())
      }
    }
    SSwitch(disc, cases) => {
      let dv = match eval_expr(rt, env, this_v, disc) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      let mut start = -1
      let mut i = 0
      while i < cases.length() {
        let (ce, _) = cases[i]
        match ce {
          Some(x) => {
            let cv = match eval_expr(rt, env, this_v, x) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
            if strict_eq(dv, cv) {
              start = i
              break
            }
          }
          None => ()
        }
        i = i + 1
      }
      if start < 0 {
        let mut d = 0
        while d < cases.length() {
          let (ce, _) = cases[d]
          match ce {
            None => {
              start = d
              break
            }
            Some(_) => ()
          }
          d = d + 1
        }
      }
      if start < 0 { return Ok(()) }
      let switch_env = new_env(rt, env)
      let mut j = start
      while j < cases.length() {
        let (_, body) = cases[j]
        match exec_block(rt, switch_env, this_v, body) {
          Ok(_) => ()
          Err(FBreak(l)) => if l.length() == 0 { return Ok(()) } else { return Err(FBreak(l)) }
          Err(e) => return Err(e)
        }
        j = j + 1
      }
      Ok(())
    }
    SFunc(n, params, body, is_async) => {
      let f = make_func(rt, n, params, body, env, false, is_async, VUndefined, "")
      rt.envs[env].vars[n] = f
      Ok(())
    }
    SClass(n, parent, elems) => {
      let c = match make_class(rt, env, this_v, Some(n), parent, elems) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      rt.envs[env].vars[n] = c
      Ok(())
    }
    SLabel(label, st) => {
      match exec_stmt(rt, env, this_v, st) {
        Ok(_) => Ok(())
        Err(FBreak(l)) => if l == label { Ok(()) } else { Err(FBreak(l)) }
        Err(FContinue(l)) => if l == label { Ok(()) } else { Err(FContinue(l)) }
        Err(e) => Err(e)
      }
    }
  }
}

fn exec_block_with_value(rt : RT, env : Int, this_v : Value, stmts : Array[Stmt]) -> Result[Value, Flow] {
  let child = new_env(rt, env)
  let mut h = 0
  while h < stmts.length() {
    match stmts[h] {
      SFunc(n, params, body, is_async) => {
        let f = make_func(rt, n, params, body, child, false, is_async, VUndefined, "")
        rt.envs[child].vars[n] = f
      }
      _ => ()
    }
    h = h + 1
  }
  let mut last = VUndefined
  let mut i = 0
  while i < stmts.length() {
    match stmts[i] {
      SExpr(e) => {
        last = match eval_expr(rt, child, this_v, e) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      }
      _ => {
        let _ = match exec_stmt(rt, child, this_v, stmts[i]) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      }
    }
    i = i + 1
  }
  Ok(last)
}

fn exec_eval_stmts(rt : RT, env : Int, this_v : Value, stmts : Array[Stmt]) -> Result[Value, Flow] {
  let mut h = 0
  while h < stmts.length() {
    match stmts[h] {
      SFunc(n, params, body, is_async) => {
        let f = make_func(rt, n, params, body, env, false, is_async, VUndefined, "")
        rt.envs[env].vars[n] = f
      }
      _ => ()
    }
    h = h + 1
  }
  let mut last = VUndefined
  let mut i = 0
  while i < stmts.length() {
    match stmts[i] {
      SExpr(e) => {
        last = match eval_expr(rt, env, this_v, e) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      }
      _ => {
        let _ = match exec_stmt(rt, env, this_v, stmts[i]) { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
      }
    }
    i = i + 1
  }
  Ok(last)
}

fn exec_program_in(rt : RT, src : String, env : Int) -> Result[Value, Flow] {
  match parse_program(src) {
    Ok(stmts) => {
      let gv = VObj(rt.global[0])
      match exec_eval_stmts(rt, env, gv, stmts) {
        Ok(v) => Ok(v)
        Err(FReturn(v)) => Ok(v)
        Err(e) => Err(e)
      }
    }
    Err(msg) => Err(FThrow(error_obj(rt, "SyntaxError", msg)))
  }
}

/// 16.1 Script evaluation returns a Completion Record (6.2.4). The
/// statement layer still returns `Result[Value, Flow]`; the conversion is
/// deliberately concentrated at this program boundary so each subsequent
/// P2 step can migrate one function at a time without touching the facade.
fn exec_program(rt : RT, src : String) -> Comp {
  match parse_program(src) {
    Ok(stmts) => {
      let gv = VObj(rt.global[0])
      match exec_block_with_value(rt, 0, gv, stmts) {
        Ok(v) => normal_c(v)
        // A top-level ReturnCompletion surfaces the Script's value through
        // the embedding boundary (unchanged pre-P2 behaviour).
        Err(FReturn(v)) => normal_c(v)
        Err(e) => comp_of_result(Err(e))
      }
    }
    Err(msg) => throw_c(error_obj(rt, "SyntaxError", msg))
  }
}
