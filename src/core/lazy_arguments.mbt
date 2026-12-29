///|
/// 10.2.1.1 argumentsObjectNeeded — host-side liveness analysis for the
/// `arguments` exotic object.
///
/// An arguments object is observable ONLY when the function can resolve the
/// identifier `arguments`: in its body, in a parameter initializer, in a
/// nested ARROW body (arrows inherit the binding lexically), or through a
/// direct `eval`. The old implementation materialized one Array object for
/// EVERY non-arrow call, and the append-only object arena hit its 100000
/// entry cap on test262 stress cases before the script finished:
///   built-ins/decodeURI/S15.1.3.1_A2.5_T1.js
///   built-ins/decodeURIComponent/S15.1.3.2_A2.5_T1.js
///   built-ins/TypedArrayConstructors/internals/DefineOwnProperty/immutable-buffer.js
/// The host reported that as "host execution budget exceeded" even though
/// exec_steps still had ~8M / ~1.3M ticks left and str_bytes was under 2MB.
///
/// This is lazy materialization, NOT a semantic change: an unreferenced
/// arguments object has no observable identity, and `f_params` still appends
/// "arguments" for Annex B skip-param exactly as 10.2.1.1 step 22 requires.

///|
fn na_key() -> String {
  char_of(0) + "needs_arguments"
}

///|
fn na_exprs(xs : Array[Expr]) -> Bool {
  let mut i = 0
  while i < xs.length() {
    if na_expr(xs[i]) {
      return true
    }
    i = i + 1
  }
  false
}

///|
fn na_opt_expr(x : Expr?) -> Bool {
  match x {
    Some(e) => na_expr(e)
    None => false
  }
}

///|
fn na_stmts(ss : Array[Stmt]) -> Bool {
  let mut i = 0
  while i < ss.length() {
    if na_stmt(ss[i]) {
      return true
    }
    i = i + 1
  }
  false
}

///|
fn na_pat(p : Pat) -> Bool {
  match p {
    PatIdent(_) => false
    PatDefault(ip, e) => na_pat(ip) || na_expr(e)
    PatArray(xs, rest) => {
      let mut i = 0
      while i < xs.length() {
        if na_pat(xs[i]) {
          return true
        }
        i = i + 1
      }
      match rest {
        Some(r) => na_pat(r)
        None => false
      }
    }
    PatObject(xs, rest) => {
      let mut i = 0
      while i < xs.length() {
        let (k, ip) = xs[i]
        match k {
          PKComputed(e) => if na_expr(e) { return true }
          _ => ()
        }
        if na_pat(ip) {
          return true
        }
        i = i + 1
      }
      match rest {
        Some(r) => na_pat(r)
        None => false
      }
    }
  }
}

///|
fn na_params(ps : Array[Param]) -> Bool {
  let mut i = 0
  while i < ps.length() {
    let hit = match ps[i] {
      PSimple(_) | PRest(_) | PRestPattern(_) => false
      PDefault(_, e) | PPatternDefault(_, e) => na_expr(e)
      PPattern(p) => na_pat(p)
    }
    if hit {
      return true
    }
    i = i + 1
  }
  false
}

///|
fn na_props(ps : Array[Prop]) -> Bool {
  let mut i = 0
  while i < ps.length() {
    let hit = match ps[i] {
      PropKV(_, v) | PropSpread(v) => na_expr(v)
      PropComputed(k, v) => na_expr(k) || na_expr(v)
      // Method / accessor bodies are nested function contexts with their OWN
      // arguments binding; only the COMPUTED key runs in the enclosing one.
      PropMethod(_, _, _, _) | PropAccessor(_, _, _, _) => false
      PropComputedAccessor(k, _, _, _) | PropComputedMethod(k, _, _, _) =>
        na_expr(k)
    }
    if hit {
      return true
    }
    i = i + 1
  }
  false
}

///|
fn na_class_elems(es : Array[ClassElem]) -> Bool {
  let mut i = 0
  while i < es.length() {
    let hit = match es[i] {
      // Computed keys and field initializers run in the enclosing context;
      // method / accessor bodies are nested function contexts.
      CEMethod(k, _, _, _, _) | CEAccessor(k, _, _, _, _) =>
        match k {
          CKComputed(e) => na_expr(e)
          _ => false
        }
      CEField(k, init, _) => {
        let kh = match k {
          CKComputed(e) => na_expr(e)
          _ => false
        }
        kh || na_opt_expr(init)
      }
      CEStaticBlock(ss) => na_stmts(ss)
      CEDecoratorList(xs) => na_exprs(xs)
    }
    if hit {
      return true
    }
    i = i + 1
  }
  false
}

///|
fn na_expr(e : Expr) -> Bool {
  match e {
    ELit(_) | EThis | EHole | EImportMeta | ENewTarget => false
    EIdent(n) => n == "arguments"
    EFieldInit(x, _) | EUnary(_, x) | EUpdate(_, x, _) | ESpread(x) |
      EAwait(x) | EMember(x, _) | EOptMember(x, _) | EYieldStar(x) =>
      na_expr(x)
    EYield(x) => na_opt_expr(x)
    ETemplate(_, xs) | ESeq(xs) | EArray(xs) => na_exprs(xs)
    ETaggedTemplate(t, _, _, xs, _) => na_expr(t) || na_exprs(xs)
    // Nested function expressions have their own `arguments`; an ARROW
    // inherits the enclosing binding, so its body must be inspected.
    EFunc(_, _, _, _, _) => false
    EArrow(ps, b, _) => {
      if na_params(ps) {
        return true
      }
      match b {
        ABExpr(x) => na_expr(x)
        ABBlock(ss) => na_stmts(ss)
      }
    }
    EClass(_, parent, elems) =>
      na_opt_expr(parent) || na_class_elems(elems)
    EObject(ps) => na_props(ps)
    EBinary(_, a, b) | EAssign(_, a, b) | EIndex(a, b) |
      EOptIndex(a, b) => na_expr(a) || na_expr(b)
    ECond(c, a, b) => na_expr(c) || na_expr(a) || na_expr(b)
    // 18.2.1: direct eval inherits the caller's environment, so it can
    // observe `arguments` even without a literal identifier reference.
    ECall(EIdent("eval"), _, _) => true
    ECall(c, xs, _) | ENew(c, xs) => na_expr(c) || na_exprs(xs)
    EImportCall(x, opts, _) => na_expr(x) || na_opt_expr(opts)
  }
}

///|
fn na_stmt(s : Stmt) -> Bool {
  match s {
    SEmpty | SDebugger | SBreak(_) | SContinue(_) => false
    // A nested function declaration has its OWN arguments binding.
    SFunc(_, _, _, _, _) => false
    SExpr(e) | SThrow(e) => na_expr(e)
    SReturn(e) => na_opt_expr(e)
    SVar(_, ds) => {
      let mut i = 0
      while i < ds.length() {
        let (p, e) = ds[i]
        if na_pat(p) || na_opt_expr(e) {
          return true
        }
        i = i + 1
      }
      false
    }
    SUsing(_, ds) => {
      let mut i = 0
      while i < ds.length() {
        let (_, e) = ds[i]
        if na_expr(e) {
          return true
        }
        i = i + 1
      }
      false
    }
    SBlock(ss) => na_stmts(ss)
    SWith(e, b) => na_expr(e) || na_stmt(b)
    SIf(c, t, f) => {
      if na_expr(c) || na_stmt(t) {
        return true
      }
      match f {
        Some(x) => na_stmt(x)
        None => false
      }
    }
    SWhile(c, b) | SDoWhile(b, c) => na_expr(c) || na_stmt(b)
    SFor(init, cond, upd, body) => {
      let h = match init {
        Some(x) => na_stmt(x)
        None => false
      }
      h || na_opt_expr(cond) || na_opt_expr(upd) || na_stmt(body)
    }
    SForIn(_, p, rhs, body, _) | SForAwaitOf(_, p, rhs, body) =>
      na_pat(p) || na_expr(rhs) || na_stmt(body)
    SForAwaitAssign(lhs, rhs, body) | SForInAssign(lhs, rhs, body, _) =>
      na_expr(lhs) || na_expr(rhs) || na_stmt(body)
    STry(ss, cc, fin) => {
      if na_stmts(ss) {
        return true
      }
      match cc {
        Some((p, cs)) => if na_pat(p) || na_stmts(cs) { return true }
        None => ()
      }
      match fin {
        Some(fs) => na_stmts(fs)
        None => false
      }
    }
    SSwitch(d, cs) => {
      if na_expr(d) {
        return true
      }
      let mut i = 0
      while i < cs.length() {
        let (k, ss) = cs[i]
        if na_opt_expr(k) || na_stmts(ss) {
          return true
        }
        i = i + 1
      }
      false
    }
    SClass(_, parent, elems) => na_opt_expr(parent) || na_class_elems(elems)
    SLabel(_, b) => na_stmt(b)
  }
}

///|
fn func_needs_arguments(body : Array[Stmt], params : Array[Param]) -> Bool {
  na_params(params) || na_stmts(body)
}
