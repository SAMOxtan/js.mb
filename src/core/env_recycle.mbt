///|
/// 10.2.1 OrdinaryCallEvaluateBody — call-frame Environment Record recycling.
///
/// `new_env_kind` is append-only: every user function call pushes one (or
/// two) Env records holding six Maps each, and NOTHING ever pops them.
/// test262 stress cases that make millions of calls therefore die from the
/// wasm heap (~1.4GB / SIGTRAP) long before the host's step budget is
/// reachable. Batch-293 trace on decodeURI/S15.1.3.1_A2.5_T1.js:
///   TR_ENV n=600000 steps=23825 objs=132 funcs=280
/// i.e. 16M ticks -> 600K leaked Env records, with the object arena flat.
///
/// This is the same "versioned state / frame stack" idea the engine already
/// uses for CEK continuations: a frame that provably cannot escape may be
/// returned to a free list and rebuilt on the next call. The analysis is
/// deliberately CONSERVATIVE and strictly opt-in — functions that are not
/// marked keep the exact append-only behaviour, so no existing path changes.
///
/// An Environment Record escapes (=> NOT recyclable) when the body can:
///   * create a function/class object that captures it (closures, methods,
///     class elements, field initializers),
///   * hand it to `arguments` (the ParameterMap stores an env id),
///   * run direct eval, yield/await, import, or `new.target`/super,
///   * create loop / block / catch / with / switch environments that this
///     frame does not own.
/// The walk mirrors gen_expr_has_yield / gen_stmt_has_yield in
/// gen_machine.mbt: nested function contexts are NOT descended into.

///|
fn er_key() -> String {
  char_of(0) + "env_recycle"
}

///|
fn er_exprs(xs : Array[Expr]) -> Bool {
  let mut i = 0
  while i < xs.length() {
    if er_expr(xs[i]) {
      return true
    }
    i = i + 1
  }
  false
}

///|
fn er_opt_expr(x : Expr?) -> Bool {
  match x {
    Some(e) => er_expr(e)
    None => false
  }
}

///|
fn er_stmts(ss : Array[Stmt]) -> Bool {
  let mut i = 0
  while i < ss.length() {
    if er_stmt(ss[i]) {
      return true
    }
    i = i + 1
  }
  false
}

///|
fn er_pat(p : Pat) -> Bool {
  match p {
    PatIdent(_) => false
    PatDefault(ip, e) => er_pat(ip) || er_expr(e)
    PatArray(xs, rest) => {
      let mut i = 0
      while i < xs.length() {
        if er_pat(xs[i]) {
          return true
        }
        i = i + 1
      }
      match rest {
        Some(r) => er_pat(r)
        None => false
      }
    }
    PatObject(xs, rest) => {
      let mut i = 0
      while i < xs.length() {
        let (k, ip) = xs[i]
        match k {
          PKComputed(e) => if er_expr(e) { return true }
          _ => ()
        }
        if er_pat(ip) {
          return true
        }
        i = i + 1
      }
      match rest {
        Some(r) => er_pat(r)
        None => false
      }
    }
  }
}

///|
fn er_params(ps : Array[Param]) -> Bool {
  let mut i = 0
  while i < ps.length() {
    let hit = match ps[i] {
      PSimple(_) | PRest(_) | PRestPattern(_) => false
      PDefault(_, e) | PPatternDefault(_, e) => er_expr(e)
      PPattern(p) => er_pat(p)
    }
    if hit {
      return true
    }
    i = i + 1
  }
  false
}

///|
fn er_props(ps : Array[Prop]) -> Bool {
  let mut i = 0
  while i < ps.length() {
    let hit = match ps[i] {
      PropKV(_, v) | PropSpread(v) => er_expr(v)
      PropComputed(k, v) => er_expr(k) || er_expr(v)
      // A method/accessor body is a nested function context, but the
      // function object itself is created HERE and captures this env.
      PropMethod(_, _, _, _) | PropAccessor(_, _, _, _) |
        PropComputedAccessor(_, _, _, _) | PropComputedMethod(_, _, _, _) =>
        true
    }
    if hit {
      return true
    }
    i = i + 1
  }
  false
}

///|
fn er_class_elems(es : Array[ClassElem]) -> Bool {
  // Any class element can create a function object / implicit function
  // context bound to the enclosing environment. Conservatively escape.
  es.length() > 0
}

///|
fn er_expr(e : Expr) -> Bool {
  match e {
    ELit(_) | EThis | EHole | EImportMeta => false
    // 10.4.4.2 CreateMappedArgumentsObject stores the parameter env id on
    // the arguments object, so any `arguments` reference makes it escape.
    EIdent(n) => n == "arguments"
    EFieldInit(_, _) | EFunc(_, _, _, _, _) | EArrow(_, _, _) |
      EClass(_, _, _) | ENewTarget | EYield(_) | EYieldStar(_) |
      EAwait(_) | EImportCall(_, _, _) => true
    ETemplate(_, xs) | ESeq(xs) | EArray(xs) => er_exprs(xs)
    ETaggedTemplate(t, _, _, xs, _) => er_expr(t) || er_exprs(xs)
    EObject(ps) => er_props(ps)
    EUnary(_, x) | EUpdate(_, x, _) | ESpread(x) | EMember(x, _) |
      EOptMember(x, _) => er_expr(x)
    EBinary(_, a, b) | EAssign(_, a, b) | EIndex(a, b) | EOptIndex(a, b) =>
      er_expr(a) || er_expr(b)
    ECond(c, a, b) => er_expr(c) || er_expr(a) || er_expr(b)
    // 18.2.1: direct eval inherits the caller's environment.
    ECall(EIdent("eval"), _, _) => true
    ECall(c, xs, _) | ENew(c, xs) => er_expr(c) || er_exprs(xs)
  }
}

///|
fn er_stmt(s : Stmt) -> Bool {
  match s {
    SEmpty | SDebugger | SBreak(_) | SContinue(_) => false
    // Nested function/class declarations create capturing objects; block,
    // try, with, using, switch, and every loop form create their OWN
    // Environment Records that this frame does not own.
    SFunc(_, _, _, _, _) | SClass(_, _, _) | SBlock(_) | SWith(_, _) |
      STry(_, _, _) | SUsing(_, _) | SSwitch(_, _) | SWhile(_, _) |
      SDoWhile(_, _) | SFor(_, _, _, _) | SForIn(_, _, _, _, _) |
      SForAwaitOf(_, _, _, _) | SForAwaitAssign(_, _, _) |
      SForInAssign(_, _, _, _) => true
    SExpr(e) | SThrow(e) => er_expr(e)
    SReturn(e) => er_opt_expr(e)
    SVar(_, ds) => {
      let mut i = 0
      while i < ds.length() {
        let (p, e) = ds[i]
        if er_pat(p) || er_opt_expr(e) {
          return true
        }
        i = i + 1
      }
      false
    }
    SLabel(_, b) => er_stmt(b)
    SIf(c, t, f) => {
      if er_expr(c) || er_stmt(t) {
        return true
      }
      match f {
        Some(x) => er_stmt(x)
        None => false
      }
    }
  }
}

///|
fn func_env_recyclable(body : Array[Stmt], params : Array[Param]) -> Bool {
  er_params(params) == false && br_stmts(body) == false
}

///|
/// Block-level recyclability. Unlike func_env_recyclable, nested blocks and
/// loops are FINE here: every env they create is registered in env_temps
/// under this block's mark and is returned together. Only syntax that can
/// hand an env id to a function object / eval / arguments makes it escape.
fn br_stmts(ss : Array[Stmt]) -> Bool {
  let mut i = 0
  while i < ss.length() {
    if br_stmt(ss[i]) {
      return true
    }
    i = i + 1
  }
  false
}

///|
fn br_stmt(s : Stmt) -> Bool {
  match s {
    SEmpty | SDebugger | SBreak(_) | SContinue(_) => false
    SFunc(_, _, _, _, _) | SClass(_, _, _) | SWith(_, _) | SUsing(_, _) =>
      true
    SExpr(e) | SThrow(e) => er_expr(e)
    SReturn(e) => er_opt_expr(e)
    SVar(_, ds) => {
      let mut i = 0
      while i < ds.length() {
        let (p, e) = ds[i]
        if er_pat(p) || er_opt_expr(e) {
          return true
        }
        i = i + 1
      }
      false
    }
    SBlock(ss) => br_stmts(ss)
    SIf(c, t, f) => {
      if er_expr(c) || br_stmt(t) {
        return true
      }
      match f {
        Some(x) => br_stmt(x)
        None => false
      }
    }
    SWhile(c, b) | SDoWhile(b, c) => er_expr(c) || br_stmt(b)
    SFor(init, cond, upd, body) => {
      let h = match init {
        Some(x) => br_stmt(x)
        None => false
      }
      h || er_opt_expr(cond) || er_opt_expr(upd) || br_stmt(body)
    }
    SForIn(_, p, rhs, body, _) | SForAwaitOf(_, p, rhs, body) =>
      er_pat(p) || er_expr(rhs) || br_stmt(body)
    SForAwaitAssign(lhs, rhs, body) | SForInAssign(lhs, rhs, body, _) =>
      er_expr(lhs) || er_expr(rhs) || br_stmt(body)
    STry(ss, cc, fin) => {
      if br_stmts(ss) {
        return true
      }
      match cc {
        Some((p, cs)) => if er_pat(p) || br_stmts(cs) { return true }
        None => ()
      }
      match fin {
        Some(fs) => br_stmts(fs)
        None => false
      }
    }
    SSwitch(d, cs) => {
      if er_expr(d) {
        return true
      }
      let mut i = 0
      while i < cs.length() {
        let (k, ss) = cs[i]
        if er_opt_expr(k) || br_stmts(ss) {
          return true
        }
        i = i + 1
      }
      false
    }
    SLabel(_, b) => br_stmt(b)
  }
}

///|
/// env == 0 is the global DeclarativeRecord; rt.envs[0].vars stores its id
/// for indirect eval, so it must never be recycled.
fn block_env_recyclable(env : Int32, stmts : Array[Stmt]) -> Bool {
  env != 0 && br_stmts(stmts) == false
}
