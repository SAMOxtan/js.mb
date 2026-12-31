///|
/// ECMA-262 17th edition (ES2026) 27.4 Generator Functions.
///
/// Zero FFI / stackful coroutines are available under the wasm-gc target, so
/// [[GeneratorContext]] is reified as a DATA stack of `GK` continuation
/// frames owned by the Realm (`rt.gen_frames`). `gen_resume` is a CEK machine
/// (Control / Environment / Continuation): each iteration performs exactly one
/// semantic step, and `CYield` stores the live stack back on the generator
/// object before returning an IteratorResult. This is the MoonBit re-design of
/// lumen's "async bodies suspend on the VM itself" idea, NOT a translation of
/// its Rust coroutine or bytecode crates.
///
/// Layering: expression and statement subtrees that cannot contain `yield` are
/// delegated to the ordinary tree-walking evaluator (`eval_expr` /
/// `eval_stmt_comp`), so generator and non-generator code share ONE semantic
/// implementation for every operator. Only the control skeleton around a
/// `yield` is reified here. Nested function bodies are never descended into.

///|
/// A continuation frame: "the evaluation is waiting for one Value, then do
/// this". Keeping it as plain data (no closures capturing the MoonBit stack)
/// is what makes suspension and resumption possible.
pub(all) enum GK {
  KSeq(Array[Stmt], Int32, Int32, Value)
  /// 14.11 / 27.4: `with` statement reified — waiting for ToObject(objExpr),
  /// then run body in a fresh Object Environment Record.
  KWithObj(Stmt, Int32, Value)
  KBinA(String, Expr, Int32, Value)
  KBinB(String, Value)
  KUnary(String)
  KCond(Expr, Expr, Int32, Value)
  KCallCallee(Expr, Array[Expr], Bool, Int32, Value)
  KCallArg(Value, Value, Array[Expr], Int32, Array[Value], Bool, Bool, Int32, Value)
  KNewArg(Value, Array[Expr], Int32, Array[Value], Int32, Value)
  KNewCallee(Array[Expr], Int32, Value)
  KCallSpread(
    Value,
    Value,
    Array[Expr],
    Int32,
    Array[Value],
    Bool,
    Bool,
    Int32,
    Value,
  )
  KArrayItem(Array[Expr], Int32, Array[Value], Int32, Value)
  /// 13.2.3.6 / 27.4: template substitution accumulation inside a
  /// generator, so a YieldExpression in `${...}` is a real suspension.
  KTemplateItem(Array[String], Array[Expr], Int32, Array[Value], Int32, Value)
  /// 13.2.4.1: object-literal property accumulation inside a generator,
  /// reified so a YieldExpression in a spread / value can suspend.
  KObjProp(Array[Prop], Int32, Int32, Int32, Value)
  /// 13.2.4.1 / 27.4: a computed property key containing a YieldExpression
  /// (`{ get [yield]() {} }`) is a suspension point. The evaluated key is
  /// parked in a hidden binding and substituted back into the property.
  KObjComputedKey(Array[Prop], Int32, Int32, Int32, Value)
  /// 15.7: a computed ClassElementName containing a YieldExpression is a
  /// suspension point. The key is parked in an index-scoped hidden binding
  /// and substituted back before the class definition is evaluated.
  KClassKey(Array[ClassElem], Int32, String?, Expr?, Bool, Int32, Value)
  /// 13.16 CommaOperator: value of the LAST expression; every operand is
  /// evaluated in order and each may suspend at a YieldExpression.
  KSeqItem(Array[Expr], Int32, Int32, Value)
  KReturnVal
  /// 13.10.1: an async generator's explicit return expression has been
  /// Awaited; now complete with CReturn, without Awaiting a second time.
  KReturnAwaited
  /// 6.2.3.1 / 27.7: waiting for the operand of `await`, then suspend.
  KAwait
  KThrowVal
  KIf(Stmt, Stmt?, Int32, Value)
  KWhileCond(Expr, Stmt, Int32, Value)
  KWhileTest(Expr, Stmt, Int32, Value)
  /// 14.7.4 / 27.4: `for(init; test; update)` decomposed for the
  /// generator CEK so a YieldExpression in init / test / update / body
  /// becomes a real suspension point. KForBody is the loop boundary
  /// (the counterpart of KWhileCond) for break / continue unwinding.
  KForInit(Expr?, Expr?, Stmt, Int32, Value)
  KForTest(Expr?, Expr?, Stmt, Int32, Value)
  KForBody(Expr?, Expr?, Stmt, Int32, Value)
  KForUpdate(Expr?, Expr?, Stmt, Int32, Value)
  KVarNext(VarKind, Array[(Pat, Expr?)], Int32, Int32, Value)
  KVarInit(VarKind, Pat, Array[(Pat, Expr?)], Int32, Int32, Value)
  KTry((Pat, Array[Stmt])?, Array[Stmt]?, Int32, Value)
  KFinally(Array[Stmt], Int32, Value, String, Value, String, Bool)
  KCatchDone(Array[Stmt]?, Int32, Value)
  KYieldVal
  KYieldStarOperand(Int32, Value)
  KYieldStar(Value, Value)
  KAssignPut(Ref, Expr, Int32, Value)
  /// 27.4 / 13.15.1: a destructuring assignment whose pattern contains
  /// YieldExpressions. `pending` holds the yield sub-expressions in
  /// evaluation order; `names` holds the hidden bindings that receive the
  /// resume values; `idx` is the next one to evaluate.
  KAssignPatternYield(
    Expr,
    Value,
    Array[Expr],
    Array[String],
    Int32,
    Int32,
    Value,
  )
  /// 27.4 / 13.15.1: a generator suspended inside a destructuring
  /// assignment keeps the pattern's iterator here so an abrupt generator
  /// completion can IteratorClose it. `active` is cleared once the
  /// assignment resumes (the iterator is then consumed synchronously).
  KDstrIter(Value, Bool)
  /// 27.4 / 14.7.5.4: wait for the for-of head's RHS value.
  KForOfRhs(Expr, Stmt, Int32, Value, String)
  /// Loop boundary AND IteratorClose barrier. A generator suspended inside
  /// the loop body (or inside a yield in the LHS) keeps this frame on the
  /// CEK stack, so `iter.return()` / `iter.throw()` can run IteratorClose
  /// on the live iterator before the completion escapes.
  KForOfIter(Value, Expr, Stmt, Int32, Int32, Value, String)
  /// 14.7.5.6 / 27.6: assignment-form `for await (LHS of rhs)` whose
  /// head or body contains a YieldExpression. Reified so the LHS's
  /// initializers suspend at each yield instead of the whole loop
  /// running inside one next() (async-gen-decl-dstr-*-yield-expr family).
  /// Bool = @@asyncIterator was callable (async iterator record).
  KForAwaitRhs(Expr, Stmt, Int32, Value, String)
  KForAwaitIter(Value, Bool, Expr, Stmt, Int32, Int32, Value, String)
  /// 14.7.5.5 / 27.7: the two Awaits of one for-await-of turn, reified.
  /// stage 1 = Await(nextResult), stage 2 = Await(nextResult.value).
  KForAwaitCont(Value, Bool, Expr, Stmt, Int32, Int32, Value, String, Int32)
  /// 14.7.5.4 / 27.4: declaration-form for-of (`for (var x of ...)`)
  /// reified into the CEK. The binding uses BindPattern semantics on a
  /// per-iteration environment, not PutValue on an existing reference.
  KForOfDeclRhs(VarKind, Pat, Stmt, Int32, Value, String)
  KForOfDeclIter(Value, VarKind, Pat, Stmt, Int32, Int32, Value, String)
  /// YieldExpressions inside the assignment-form LHS of a for-of head.
  KForOfYields(
    Value,
    Expr,
    Value,
    Array[Expr],
    Array[String],
    Int32,
    Int32,
    Value,
    Stmt,
    String,
  )
  KLabel(String)
  /// 13.3.10.2 / 27.4: `import(specifier, options)` inside a generator.
  /// The specifier and the options expression are evaluated in source
  /// order; a YieldExpression in either one is a real suspension point.
  /// The arrived value is parked in a hidden binding and the whole call is
  /// handed back to the ordinary evaluator once no yield remains.
  KImportSpec(Expr?, String, Int32, Value)
  KImportOpt(Expr, String, Int32, Value)
}

///|
/// Control of one CEK step.
priv enum GC {
  CNext(Array[Stmt], Int32, Int32, Value)
  CExec(Stmt, Int32, Value)
  CEval(Expr, Int32, Value)
  CValue(Value)
  /// 6.2.3.1: AsyncFunctionStart's Await suspension. Like CYield it stores
  /// the live stack back, but the resumption value comes from a Promise
  /// reaction job rather than from `next(arg)`.
  CAwait(Value)
  CYield(Value)
  CYieldStarValue(Value) // yield* delegation: Await without rewriting result.value
  /// 14.4.14 step 5.a.vii / 27.6.3 GeneratorYield: `yield*` forwards the
  /// inner IteratorResult OBJECT itself, so `Get(innerResult, "value")` is
  /// NOT performed while the delegated iteration is incomplete
  /// (star-rhs-iter-*-res-done-no-value.js).
  CYieldResult(Value)
  CYieldStar(Value, Value)
  CReturn(Value)
  CThrow(Value)
  CBreak(String)
  CContinue(String)
}

///|
/// 15.5 / 27.4: does this expression contain a YieldExpression in ITS OWN
/// evaluation (not inside a nested function/class body)?
fn gen_expr_has_yield(e : Expr) -> Bool {
  match e {
    ELit(_) | EIdent(_) | EThis | EHole | EImportMeta | ENewTarget => false
    EFieldInit(x, _) => gen_expr_has_yield(x)
    EYield(_) | EYieldStar(_) => true
    ETemplate(_, xs) | ESeq(xs) | EArray(xs) => gen_exprs_has_yield(xs)
    ETaggedTemplate(t, _, _, xs, _) =>
      gen_expr_has_yield(t) || gen_exprs_has_yield(xs)
    EFunc(_, _, _, _, _) | EArrow(_, _, _) => false
    EClass(_, _, elems) => gen_class_elems_have_yield(elems)
    EObject(ps) => gen_props_has_yield(ps)
    EUnary(_, x)
    | EUpdate(_, x, _)
    | ESpread(x)
    | EAwait(x)
    | EMember(x, _)
    | EOptMember(x, _) => gen_expr_has_yield(x)
    EImportCall(x, opts, _) =>
      match opts {
        Some(o) => gen_expr_has_yield(x) || gen_expr_has_yield(o)
        None => gen_expr_has_yield(x)
      }
    EBinary(_, a, b) | EAssign(_, a, b) | EIndex(a, b) | EOptIndex(a, b) =>
      gen_expr_has_yield(a) || gen_expr_has_yield(b)
    ECond(c, a, b) =>
      gen_expr_has_yield(c) || gen_expr_has_yield(a) || gen_expr_has_yield(b)
    ECall(c, xs, _) | ENew(c, xs) =>
      gen_expr_has_yield(c) || gen_exprs_has_yield(xs)
  }
}

///|

///|
/// 15.7 ClassElementName computed keys are evaluated at class-definition
/// time (unlike method bodies / field initializers, which are nested
/// function contexts). Only those keys make an EClass a suspension site.
fn gen_class_elems_have_yield(elems : Array[ClassElem]) -> Bool {
  let mut i = 0
  while i < elems.length() {
    let k = match elems[i] {
      CEMethod(key, _, _, _, _) => Some(key)
      CEField(key, _, _) => Some(key)
      CEAccessor(key, _, _, _, _) => Some(key)
      _ => None
    }
    match k {
      Some(CKComputed(x)) => if gen_expr_has_yield(x) { return true }
      _ => ()
    }
    i = i + 1
  }
  false
}

///|
fn gen_exprs_has_yield(xs : Array[Expr]) -> Bool {
  let mut i = 0
  while i < xs.length() {
    if gen_expr_has_yield(xs[i]) {
      return true
    }
    i = i + 1
  }
  false
}

///|
fn gen_props_has_yield(ps : Array[Prop]) -> Bool {
  let mut i = 0
  while i < ps.length() {
    let hit = match ps[i] {
      PropKV(_, x) | PropComputedMethod(x, _, _, _) => gen_expr_has_yield(x)
      PropComputed(k, v) => gen_expr_has_yield(k) || gen_expr_has_yield(v)
      PropSpread(k) => gen_expr_has_yield(k)
      PropMethod(_, _, _, _) | PropAccessor(_, _, _, _) => false
      PropComputedAccessor(k, _, _, _) => gen_expr_has_yield(k)
    }
    if hit {
      return true
    }
    i = i + 1
  }
  false
}

///|
fn gen_stmt_has_yield(s : Stmt) -> Bool {
  match s {
    SEmpty
    | SDebugger
    | SFunc(_, _, _, _, _)
    | SUsing(_, _) => false
    // 15.7: computed ClassElementNames are evaluated at class-definition
    // time in the ENCLOSING context, so a YieldExpression in one of them
    // is a suspension point of the generator that contains the class
    // declaration (accessor-name-*-computed-yield-expr.js). Method bodies
    // are nested function contexts and must not be counted.
    SClass(_, _, elems) => gen_class_elems_have_yield(elems)
    SExpr(e) | SReturn(Some(e)) | SThrow(e) => gen_expr_has_yield(e)
    // 27.4: a YieldExpression INSIDE the with body is just as much a
    // suspension point; looking at the object expression alone sent
    // `with (...) { yield x }` to the ordinary evaluator (from-with.js).
    SWith(e, b) => gen_expr_has_yield(e) || gen_stmt_has_yield(b)
    SReturn(None) | SBreak(_) | SContinue(_) => false
    SVar(_, ds) => {
      let mut i = 0
      while i < ds.length() {
        match ds[i] {
          (_, Some(e)) => if gen_expr_has_yield(e) { return true }
          _ => ()
        }
        i = i + 1
      }
      false
    }
    SBlock(ss) => gen_stmts_has_yield(ss)
    STry(ss, cc, fin) => {
      // 27.4: a YieldExpression in the CATCH or FINALLY block is just as
      // much a suspension point as one in the try body. Checking only the
      // try body sent the whole STry to the ordinary evaluator, which
      // swallowed the yield and ran the enclosing for-of to completion on
      // the first next() (for-of/yield-from-catch.js, yield-from-finally.js).
      let catch_has = match cc {
        Some((_, cs)) => gen_stmts_has_yield(cs)
        None => false
      }
      let fin_has = match fin {
        Some(fs) => gen_stmts_has_yield(fs)
        None => false
      }
      gen_stmts_has_yield(ss) || catch_has || fin_has
    }
    SIf(c, t, f) => {
      if gen_expr_has_yield(c) || gen_stmt_has_yield(t) {
        return true
      }
      match f {
        Some(x) => gen_stmt_has_yield(x)
        None => false
      }
    }
    SWhile(c, b) | SDoWhile(b, c) =>
      gen_expr_has_yield(c) || gen_stmt_has_yield(b)
    SFor(init, cond, upd, body) => {
      let h = match init {
        Some(x) => gen_stmt_has_yield(x)
        None => false
      }
      if h {
        return true
      }
      let t = match cond {
        Some(x) => gen_expr_has_yield(x)
        None => false
      }
      let u = match upd {
        Some(x) => gen_expr_has_yield(x)
        None => false
      }
      t || u || gen_stmt_has_yield(body)
    }
    SForIn(_, _, rhs, body, _) | SForAwaitOf(_, _, rhs, body) =>
      gen_expr_has_yield(rhs) || gen_stmt_has_yield(body)
    SForAwaitAssign(t, rhs, body) | SForInAssign(t, rhs, body, _) =>
      // 13.7.5.13: the LHS may itself be an AssignmentPattern containing
      // a YieldExpression (`for ([ {} = yield ] of [it])`), which is a
      // suspension point before the loop body is entered.
      gen_expr_has_yield(t) ||
      gen_expr_has_yield(rhs) ||
      gen_stmt_has_yield(body)
    SSwitch(d, cs) => {
      if gen_expr_has_yield(d) {
        return true
      }
      let mut i = 0
      while i < cs.length() {
        match cs[i] {
          (Some(x), ss) =>
            if gen_expr_has_yield(x) || gen_stmts_has_yield(ss) {
              return true
            }
          (None, ss) => if gen_stmts_has_yield(ss) { return true }
        }
        i = i + 1
      }
      false
    }
    SLabel(_, b) => gen_stmt_has_yield(b)
  }
}

///|
fn gen_stmts_has_yield(ss : Array[Stmt]) -> Bool {
  let mut i = 0
  while i < ss.length() {
    if gen_stmt_has_yield(ss[i]) {
      return true
    }
    i = i + 1
  }
  false
}

///|
/// Map an ordinary Completion Record into CEK control. Single boundary where
/// the shared tree-walking evaluator hands a value back to the reified
/// continuation, so no completion kind/value/target is lost.
fn gen_ctrl_of_comp(rt : RT, c : Comp) -> GC {
  match c.kind {
    CNormal => CValue(comp_value(c))
    CThrow => CThrow(comp_value(c))
    CReturn => CReturn(comp_value(c))
    CBreak => CBreak(c.target)
    CContinue => CContinue(c.target)
    CInternal => {
      let m = match comp_value(c) {
        VStr(s) => s
        _ => "internal error"
      }
      CThrow(error_obj(rt, "InternalError", m))
    }
  }
}

///|
fn gen_unary(rt : RT, op : String, v : Value) -> Value {
  if op == "typeof" {
    return VStr(js_typeof(v, rt))
  }
  if op == "void" {
    return VUndefined
  }
  if op == "!" {
    return VBool(to_boolean(v, rt) == false)
  }
  if op == "+" {
    return VNum(to_number(v, rt))
  }
  if op == "-" {
    return VNum(-to_number(v, rt))
  }
  if op == "~" {
    return VNum((-to_integer(v, rt) - 1).to_double())
  }
  VUndefined
}

///|
/// 10.1.6.6 CreateIterResultObject (shared iterator layer).
fn gen_iter_result(rt : RT, value : Value, done : Bool) -> Value {
  iter_result(rt, value, done)
}

///|
/// 27.4.1.4: mark a generator completed and drop its context.
fn gen_complete(rt : RT, gid : Int32) -> Unit {
  set_prop(rt, gid, "_state", VStr("completed"))
  rt.gen_frames[gid] = []
}

///|
/// 7.4.2 IteratorStepValue for `yield*`.
fn gen_next_call(rt : RT, iter : Value, arg : Value) -> Result[Value, Flow] {
  // 7.4.1 GetIteratorFromMethod captured [[NextMethod]] exactly once via
  // iter_record_next (which goes through get_prop_accessor). Re-reading
  // Get(iterator, "next") here would be a SECOND observable Get and would
  // bypass an accessor getter / its abrupt completion.
  let f = match iter_record_next(rt, iter) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if ch27_callable(f) == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "iterator.next is not callable")),
    )
  }
  match call_value(rt, iter, f, [arg]) {
    Ok(res) =>
      // 7.4.2 IteratorNext step 3 / 7.4.3 IteratorStep: a non-object
      // IteratorResult is a TypeError, not an endless `done: undefined`.
      // iter_step (for-of / destructuring) already enforces this; yield*
      // drives its delegated iterator through this private entry instead.
      if iter_is_object(res) == false {
        Err(
          FThrow(error_obj(rt, "TypeError", "IteratorResult is not an object")),
        )
      } else {
        Ok(res)
      }
    Err(e) => Err(e)
  }
}

///|
/// 7.4.3 / 27.4.3.2: bind the caught value to the catch pattern.
fn gen_bind_catch(
  rt : RT,
  pat : Pat,
  v : Value,
  env : Int32,
  ss : Array[Stmt],
  tv : Value,
) -> GC {
  let cenv = new_env_kind(rt, env, "declarative")
  rt.envs[cenv].vars[char_of(0) + "catch_env"] = VBool(true)
  match bind_pattern(rt, cenv, cenv, pat, v) {
    Ok(_) => CNext(ss, 0, cenv, tv)
    Err(f) => gen_ctrl_of_comp(rt, comp_of_flow(f))
  }
}

///|
/// Collect YieldExpressions inside an AssignmentPattern in evaluation order.
/// The pattern's own AST is rebuilt by gen_subst_yields with the SAME walk.
fn gen_yield_pending(e : Expr, out : Array[Expr]) -> Unit {
  match e {
    EYield(_) => out.push(e)
    EYieldStar(x) => gen_yield_pending(x, out)
    EArray(xs) => {
      let mut i = 0
      while i < xs.length() {
        gen_yield_pending(xs[i], out)
        i = i + 1
      }
    }
    ESpread(x) => gen_yield_pending(x, out)
    EObject(ps) => {
      let mut i = 0
      while i < ps.length() {
        match ps[i] {
          PropKV(_, v) | PropSpread(v) => gen_yield_pending(v, out)
          PropComputed(k, v) => {
            gen_yield_pending(k, out)
            gen_yield_pending(v, out)
          }
          _ => ()
        }
        i = i + 1
      }
    }
    EAssign(_, a, b) => {
      gen_yield_pending(a, out)
      gen_yield_pending(b, out)
    }
    EUnary(_, x) | EMember(x, _) | EOptMember(x, _) => gen_yield_pending(x, out)
    EUpdate(_, x, _) => gen_yield_pending(x, out)
    EBinary(_, a, b) | EIndex(a, b) | EOptIndex(a, b) => {
      gen_yield_pending(a, out)
      gen_yield_pending(b, out)
    }
    ECond(c, a, b) => {
      gen_yield_pending(c, out)
      gen_yield_pending(a, out)
      gen_yield_pending(b, out)
    }
    ECall(ce, xs, _) | ENew(ce, xs) => {
      gen_yield_pending(ce, out)
      let mut i = 0
      while i < xs.length() {
        gen_yield_pending(xs[i], out)
        i = i + 1
      }
    }
    _ => ()
  }
}

///|
fn gen_yield_names(n : Int32) -> Array[String] {
  let out : Array[String] = []
  let mut i = 0
  while i < n {
    out.push("_bgen_y" + i.to_string())
    i = i + 1
  }
  out
}

///|
/// Replace each YieldExpression with an identifier bound to its resume value.
/// `cur` is a one-element mutable cursor, shared across the recursive walk.
fn gen_subst_yields(
  e : Expr,
  names : Array[String],
  cur : Array[Int32],
) -> Expr {
  match e {
    EYield(_) => {
      let i = cur[0]
      cur[0] = i + 1
      EIdent(names[i])
    }
    EYieldStar(x) => EYieldStar(gen_subst_yields(x, names, cur))
    EArray(xs) => {
      let ys : Array[Expr] = []
      let mut i = 0
      while i < xs.length() {
        ys.push(gen_subst_yields(xs[i], names, cur))
        i = i + 1
      }
      EArray(ys)
    }
    ESpread(x) => ESpread(gen_subst_yields(x, names, cur))
    EObject(ps) => {
      let qs : Array[Prop] = []
      let mut i = 0
      while i < ps.length() {
        match ps[i] {
          PropKV(k, v) => qs.push(PropKV(k, gen_subst_yields(v, names, cur)))
          PropSpread(v) => qs.push(PropSpread(gen_subst_yields(v, names, cur)))
          PropComputed(k, v) =>
            qs.push(
              PropComputed(
                gen_subst_yields(k, names, cur),
                gen_subst_yields(v, names, cur),
              ),
            )
          x => qs.push(x)
        }
        i = i + 1
      }
      EObject(qs)
    }
    EAssign(op, a, b) =>
      EAssign(
        op,
        gen_subst_yields(a, names, cur),
        gen_subst_yields(b, names, cur),
      )
    EUnary(op, x) => EUnary(op, gen_subst_yields(x, names, cur))
    EUpdate(op, x, pre) => EUpdate(op, gen_subst_yields(x, names, cur), pre)
    EMember(x, k) => EMember(gen_subst_yields(x, names, cur), k)
    EOptMember(x, k) => EOptMember(gen_subst_yields(x, names, cur), k)
    EBinary(op, a, b) =>
      EBinary(
        op,
        gen_subst_yields(a, names, cur),
        gen_subst_yields(b, names, cur),
      )
    EIndex(a, b) =>
      EIndex(gen_subst_yields(a, names, cur), gen_subst_yields(b, names, cur))
    EOptIndex(a, b) =>
      EOptIndex(
        gen_subst_yields(a, names, cur),
        gen_subst_yields(b, names, cur),
      )
    ECond(c, a, b) =>
      ECond(
        gen_subst_yields(c, names, cur),
        gen_subst_yields(a, names, cur),
        gen_subst_yields(b, names, cur),
      )
    ECall(ce, xs, opt) => {
      let ys : Array[Expr] = []
      let mut i = 0
      while i < xs.length() {
        ys.push(gen_subst_yields(xs[i], names, cur))
        i = i + 1
      }
      ECall(gen_subst_yields(ce, names, cur), ys, opt)
    }
    ENew(ce, xs) => {
      let ys : Array[Expr] = []
      let mut i = 0
      while i < xs.length() {
        ys.push(gen_subst_yields(xs[i], names, cur))
        i = i + 1
      }
      ENew(gen_subst_yields(ce, names, cur), ys)
    }
    _ => e
  }
}


///|
///|
/// 13.3.9 / 27.7.5.1: is this expression a CONTINUATION of an optional
/// chain, i.e. a node whose evaluation is gated by a preceding `?.`
/// short-circuit? Awaits inside such a tree must stay with the chain's
/// evaluator instead of being hoisted into hidden bindings.
fn gen_opt_chain_tail(e : Expr) -> Bool {
  match e {
    EOptMember(_, _) | EOptIndex(_, _) => true
    EMember(x, _) | EUnary(_, x) | EUpdate(_, x, _) | ESpread(x) |
    EIndex(x, _) | EAssign(_, x, _) | EBinary(_, x, _) =>
      gen_opt_chain_tail(x)
    ECall(ce, _, _) | ENew(ce, _) => gen_opt_chain_tail(ce)
    _ => false
  }
}

///|
fn gen_await_pending(e : Expr, out : Array[Expr]) -> Unit {
  if gen_opt_chain_tail(e) {
    return ()
  }
  match e {
    EAwait(_) => out.push(e)
    EYieldStar(x) => gen_await_pending(x, out)
    EArray(xs) => {
      let mut i = 0
      while i < xs.length() {
        gen_await_pending(xs[i], out)
        i = i + 1
      }
    }
    ESpread(x) => gen_await_pending(x, out)
    EObject(ps) => {
      let mut i = 0
      while i < ps.length() {
        match ps[i] {
          PropKV(_, v) | PropSpread(v) => gen_await_pending(v, out)
          PropComputed(k, v) => {
            gen_await_pending(k, out)
            gen_await_pending(v, out)
          }
          _ => ()
        }
        i = i + 1
      }
    }
    EAssign(_, a, b) => {
      gen_await_pending(a, out)
      gen_await_pending(b, out)
    }
    EUnary(_, x) | EMember(x, _) | EOptMember(x, _) => gen_await_pending(x, out)
    EUpdate(_, x, _) => gen_await_pending(x, out)
    EBinary(_, a, b) | EIndex(a, b) | EOptIndex(a, b) => {
      gen_await_pending(a, out)
      gen_await_pending(b, out)
    }
    ECond(c, a, b) => {
      gen_await_pending(c, out)
      gen_await_pending(a, out)
      gen_await_pending(b, out)
    }
    ECall(ce, xs, _) | ENew(ce, xs) => {
      gen_await_pending(ce, out)
      let mut i = 0
      while i < xs.length() {
        gen_await_pending(xs[i], out)
        i = i + 1
      }
    }
    _ => ()
  }
}


///|
fn gen_subst_awaits(
  e : Expr,
  names : Array[String],
  cur : Array[Int32],
) -> Expr {
  // Keep gen_await_pending's skip set in lockstep: an optional-chain
  // continuation owns its Awaits (and their short-circuit) itself.
  if gen_opt_chain_tail(e) {
    return e
  }
  match e {
    EAwait(_) => {
      let i = cur[0]
      cur[0] = i + 1
      EIdent(names[i])
    }
    EYieldStar(x) => EYieldStar(gen_subst_awaits(x, names, cur))
    EArray(xs) => {
      let ys : Array[Expr] = []
      let mut i = 0
      while i < xs.length() {
        ys.push(gen_subst_awaits(xs[i], names, cur))
        i = i + 1
      }
      EArray(ys)
    }
    ESpread(x) => ESpread(gen_subst_awaits(x, names, cur))
    EObject(ps) => {
      let qs : Array[Prop] = []
      let mut i = 0
      while i < ps.length() {
        match ps[i] {
          PropKV(k, v) => qs.push(PropKV(k, gen_subst_awaits(v, names, cur)))
          PropSpread(v) => qs.push(PropSpread(gen_subst_awaits(v, names, cur)))
          PropComputed(k, v) =>
            qs.push(
              PropComputed(
                gen_subst_awaits(k, names, cur),
                gen_subst_awaits(v, names, cur),
              ),
            )
          x => qs.push(x)
        }
        i = i + 1
      }
      EObject(qs)
    }
    EAssign(op, a, b) =>
      EAssign(
        op,
        gen_subst_awaits(a, names, cur),
        gen_subst_awaits(b, names, cur),
      )
    EUnary(op, x) => EUnary(op, gen_subst_awaits(x, names, cur))
    EUpdate(op, x, pre) => EUpdate(op, gen_subst_awaits(x, names, cur), pre)
    EMember(x, k) => EMember(gen_subst_awaits(x, names, cur), k)
    EOptMember(x, k) => EOptMember(gen_subst_awaits(x, names, cur), k)
    EBinary(op, a, b) =>
      EBinary(
        op,
        gen_subst_awaits(a, names, cur),
        gen_subst_awaits(b, names, cur),
      )
    EIndex(a, b) =>
      EIndex(gen_subst_awaits(a, names, cur), gen_subst_awaits(b, names, cur))
    EOptIndex(a, b) =>
      EOptIndex(
        gen_subst_awaits(a, names, cur),
        gen_subst_awaits(b, names, cur),
      )
    ECond(c, a, b) =>
      ECond(
        gen_subst_awaits(c, names, cur),
        gen_subst_awaits(a, names, cur),
        gen_subst_awaits(b, names, cur),
      )
    ECall(ce, xs, opt) => {
      let ys : Array[Expr] = []
      let mut i = 0
      while i < xs.length() {
        ys.push(gen_subst_awaits(xs[i], names, cur))
        i = i + 1
      }
      ECall(gen_subst_awaits(ce, names, cur), ys, opt)
    }
    ENew(ce, xs) => {
      let ys : Array[Expr] = []
      let mut i = 0
      while i < xs.length() {
        ys.push(gen_subst_awaits(xs[i], names, cur))
        i = i + 1
      }
      ENew(gen_subst_awaits(ce, names, cur), ys)
    }
    _ => e
  }
}


///|
///|
/// One CEK step. `stack` is the live continuation; the function returns the
/// next control. Suspension/termination is handled by the driver.
///|
/// 13.3.6.2: evaluate an EMember callee's base exactly ONCE. The hidden
/// binding keeps GetThisValue(ref) correct while KCallCallee's
/// make_ref_from_expr re-resolution becomes side-effect free. Bases with
/// Yield/Await are left alone: those belong to the CEK's own step frames.
fn gen_cache_call_base(rt : RT, env : Int32, tv : Value, ce : Expr) -> Expr {
  match ce {
    EMember(o, k) =>
      if (o is EIdent(_)) || gen_expr_has_yield(o) {
        ce
      } else {
        match result_of_comp(eval_expr(rt, env, tv, o)) {
          Ok(ov) => {
            let nm = char_of(0) + "bgen_cta" +
              next_tmpl_site_base().to_string()
            rt.envs[env].vars[nm] = ov
            EMember(EIdent(nm), k)
          }
          Err(_) => ce
        }
      }
    _ => ce
  }
}

///|
fn gen_step_expr(
  rt : RT,
  e : Expr,
  env : Int32,
  tv : Value,
  stack : Array[GK],
) -> GC {
  if rt.async_cek[0] == false && gen_expr_has_yield(e) == false {
    return gen_ctrl_of_comp(rt, eval_expr(rt, env, tv, e))
  }
  match e {
    EYield(None) => CYield(VUndefined)
    EYield(Some(x)) => {
      stack.push(KYieldVal)
      CEval(x, env, tv)
    }
    EYieldStar(x) => {
      stack.push(KYieldStarOperand(env, tv))
      CEval(x, env, tv)
    }
    EAwait(x) =>
      if rt.async_cek[0] {
        // 6.2.3.1 Await: evaluate the operand, then hand the value to
        // KAwait which produces CAwait(v) and suspends the CEK. The
        // PromiseResolve + reaction job is registered by af_await_step.
        stack.push(KAwait)
        CEval(x, env, tv)
      } else {
        gen_ctrl_of_comp(rt, eval_expr(rt, env, tv, e))
      }
    EBinary(op, a, b) => {
      stack.push(KBinA(op, b, env, tv))
      CEval(a, env, tv)
    }
    EUnary(op, x) => {
      // 13.5.1.2: `delete` consumes a Reference, not a Value. KUnary's
      // gen_unary fallback returned VUndefined and lost the whole
      // delete_ref protocol (nullish base, strict TypeError, namespace
      // [[Delete]] -> false). Evaluate the expression as a whole.
      if op == "delete" {
        gen_ctrl_of_comp(rt, eval_expr(rt, env, tv, e))
      } else {
        stack.push(KUnary(op))
        CEval(x, env, tv)
      }
    }
    ECond(c, a, b) => {
      stack.push(KCond(a, b, env, tv))
      CEval(c, env, tv)
    }
    ECall(ce, xs, opt) => {
      // 13.3.6.2: KCallCallee re-resolves `ce` through
      // make_ref_from_expr to get GetThisValue(ref). Re-evaluating the
      // whole callee expression ran its side effects TWICE (a Promise
      // chain inside an async body registered two sets of reactions ->
      // $DONE called twice). Park a side-effectful EMember base in a
      // hidden binding first; re-resolving an EIdent is inert and yields
      // the same this value (with-bases keep their own EIdent path).
      let ce2 = gen_cache_call_base(rt, env, tv, ce)
      stack.push(KCallCallee(ce2, xs, opt, env, tv))
      CEval(ce2, env, tv)
    }
    ENew(ce, xs) => {
      stack.push(KNewCallee(xs, env, tv))
      CEval(ce, env, tv)
    }
    EArray(xs) => {
      // 13.2.3.4: an EMPTY array has no items to deliver, so there is no
      // KArrayItem continuation to install (gen_apply_frame would read
      // xs[0] of an empty list). This became reachable once the async CEK
      // owns every variable initializer (asyncitems-*-fromAsync.js).
      if xs.length() == 0 {
        CValue(make_array(rt, []))
      } else {
        stack.push(KArrayItem(xs, 0, [], env, tv))
        CEval(xs[0], env, tv)
      }
    }
    ETemplate(quasis, xs) =>
      if xs.length() == 0 {
        gen_ctrl_of_comp(rt, eval_expr(rt, env, tv, e))
      } else {
        stack.push(KTemplateItem(quasis, xs, 0, [], env, tv))
        CEval(xs[0], env, tv)
      }
    ESeq(xs) =>
      if xs.length() == 0 {
        CValue(VUndefined)
      } else {
        stack.push(KSeqItem(xs, 0, env, tv))
        CEval(xs[0], env, tv)
      }
    EObject(ps) => {
      let id = new_obj(rt, "Object", proto_of(rt, "Object"))
      gen_obj_prop_step(rt, ps, 0, id, env, tv, stack)
    }
    EClass(name, parent, elems) =>
      gen_class_key_step(rt, name, parent, elems, 0, env, tv, stack, false)
    EAssign(op, target, ve) =>
      if op == "=" &&
        gen_expr_has_yield(target) &&
        gen_expr_has_yield(ve) == false {
        // 27.4 / 13.15.1: the RHS is evaluated first, then each YieldExpression
        // in the pattern suspends before its value is put through PutValue.
        let rv = match result_of_comp(eval_expr(rt, env, tv, ve)) {
          Ok(x) => x
          Err(f) => return gen_ctrl_of_comp(rt, comp_of_flow(f))
        }
        let pending : Array[Expr] = []
        gen_yield_pending(target, pending)
        if pending.length() == 0 {
          return gen_ctrl_of_comp(rt, eval_expr(rt, env, tv, e))
        }
        let names = gen_yield_names(pending.length())
        // Only ArrayAssignmentPattern owns an iterator record (13.15.1).
        // ObjectAssignmentPattern reads properties synchronously and has
        // nothing for IteratorClose to close.
        match target {
          EArray(_) =>
            match
              gen_dstr_iter_open(rt, rv, gen_dstr_need_step(target), stack) {
              Ok(_) => ()
              Err(c) => return c
            }
          _ => ()
        }
        stack.push(KAssignPatternYield(target, rv, pending, names, 0, env, tv))
        CEval(pending[0], env, tv)
      } else if op == "=" &&
        spec_simple_target(target) &&
        gen_expr_has_yield(target) == false {
        match make_ref_from_expr(rt, env, tv, target) {
          Ok(r) => {
            stack.push(KAssignPut(r, ve, env, tv))
            CEval(ve, env, tv)
          }
          Err(f) => gen_ctrl_of_comp(rt, comp_of_flow(f))
        }
      } else {
        gen_ctrl_of_comp(rt, eval_expr(rt, env, tv, e))
      }
    // 27.4 CEK: a SpreadElement inside an array/argument list may itself
    // contain a YieldExpression (yield [...yield]). Delegating the whole
    // ESpread to eval_expr would swallow that yield as VUndefined; evaluate
    // its operand through the CEK so the suspension point is reified. The
    // parent frame sees the original ESpread in `xs[idx]` and performs
    // GetIterator/collection on the resumed value.
    ESpread(x) => CEval(x, env, tv)
    EImportCall(x, opts, phase) =>
      if gen_expr_has_yield(x) {
        stack.push(KImportSpec(opts, phase, env, tv))
        CEval(x, env, tv)
      } else {
        match opts {
          Some(o) if gen_expr_has_yield(o) => {
            stack.push(KImportOpt(x, phase, env, tv))
            CEval(o, env, tv)
          }
          _ => gen_ctrl_of_comp(rt, eval_expr(rt, env, tv, e))
        }
      }
    _ => {
      // 27.7.5.1: an async function's CEK must own EVERY Await, even one
      // nested in an expression shape CEval does not decompose (EMember,
      // EIndex, EUpdate, ETaggedTemplate, ...). Park each awaited value in
      // a hidden binding and evaluate the substituted expression last.
      if rt.async_cek[0] {
        let pend : Array[Expr] = []
        gen_await_pending(e, pend)
        if pend.length() > 0 {
          let names = gen_yield_names(pend.length())
          let items : Array[Expr] = []
          let mut ci = 0
          while ci < pend.length() {
            items.push(EAssign("=", EIdent(names[ci]), pend[ci]))
            ci = ci + 1
          }
          // 10.2.1.1 / 16.2.1.1: the parking slots are hidden BINDINGS,
          // not undeclared identifiers. Strict code (module top-level
          // await, e.g. `new (await Number)`) rejects a write to an
          // unbound name with ReferenceError: _bgen_y0 is not defined.
          let mut bi = 0
          while bi < names.length() {
            rt.envs[env].vars[names[bi]] = VUndefined
            bi = bi + 1
          }
          let cur : Array[Int32] = [0]
          items.push(gen_subst_awaits(e, names, cur))
          return CEval(ESeq(items), env, tv)
        }
      }
      gen_ctrl_of_comp(rt, eval_expr(rt, env, tv, e))
    }
  }
}

///|
fn gen_step_stmt(
  rt : RT,
  s : Stmt,
  env : Int32,
  tv : Value,
  stack : Array[GK],
) -> GC {
  if rt.async_cek[0] == false && gen_stmt_has_yield(s) == false {
    return gen_ctrl_of_comp(rt, eval_stmt_comp(rt, env, tv, s))
  }
  match s {
    SExpr(e) => CEval(e, env, tv)
    SClass(name, parent, elems) =>
      gen_class_key_step(rt, Some(name), parent, elems, 0, env, tv, stack, true)
    SReturn(Some(e)) => {
      stack.push(KReturnVal)
      CEval(e, env, tv)
    }
    SThrow(e) => {
      stack.push(KThrowVal)
      CEval(e, env, tv)
    }
    SVar(k, ds) => {
      stack.push(KVarNext(k, ds, 0, env, tv))
      CValue(VUndefined)
    }
    SBlock(ss) => CNext(ss, 0, gen_cek_block_env(rt, env, ss), tv)
    SWith(e, body) => {
      stack.push(KWithObj(body, env, tv))
      CEval(e, env, tv)
    }
    SIf(c, a, b) => {
      stack.push(KIf(a, b, env, tv))
      CEval(c, env, tv)
    }
    SWhile(c, b) => {
      stack.push(KWhileTest(c, b, env, tv))
      CEval(c, env, tv)
    }
    SFor(init, cond, upd, body) => {
      // 27.4: a for loop containing a YieldExpression must be reified into
      // the CEK. Falling through to eval_stmt_comp swallowed the yield and
      // ended the generator on the very first next() (get-next-method-
      // only-once.js across 8 Iterator helper directories).
      stack.push(KForInit(cond, upd, body, env, tv))
      match init {
        Some(x) => CExec(x, env, tv)
        None => CValue(VUndefined)
      }
    }
    STry(body, cc, fin) => {
      stack.push(KTry(cc, fin, env, tv))
      CNext(body, 0, gen_cek_block_env(rt, env, body), tv)
    }
    SLabel(n, b) => {
      stack.push(KLabel(n))
      CExec(b, env, tv)
    }
    SForIn(k, pat, rhs, body, true) =>
      // 27.4: a declaration-form for-of whose RHS or body contains a
      // YieldExpression must be reified too. Falling through to
      // eval_stmt_comp ran the whole loop in one next() (for-of/yield.js,
      // yield-star.js, yield-from-try/catch/finally.js).
      if gen_expr_has_yield(rhs) || gen_stmt_has_yield(body) {
        stack.push(KForOfDeclRhs(k, pat, body, env, tv, ""))
        CEval(rhs, env, tv)
      } else {
        gen_ctrl_of_comp(rt, eval_stmt_comp(rt, env, tv, s))
      }
    SForInAssign(lhs, rhs, body, is_of) =>
      if is_of {
        // 14.7.5.4 ForIn/OfBodyEvaluation reified: GetIterator once, then
        // one IteratorStepValue per turn, with the iterator record on the
        // stack for IteratorClose during abrupt unwinding.
        stack.push(KForOfRhs(lhs, body, env, tv, ""))
        CEval(rhs, env, tv)
      } else {
        gen_ctrl_of_comp(rt, eval_stmt_comp(rt, env, tv, s))
      }
    SForAwaitOf(_k, pat, rhs, body) =>
      if rt.async_cek[0] {
        // 14.7.5.6 declaration form: without this branch the whole
        // statement fell through to eval_stmt_comp's inline-drain
        // eval_for_await_comp, so no microtask tick was consumed.
        stack.push(KForAwaitRhs(pat_to_expr(pat), body, env, tv, ""))
        CEval(rhs, env, tv)
      } else {
        gen_ctrl_of_comp(rt, eval_stmt_comp(rt, env, tv, s))
      }
    SForAwaitAssign(lhs, rhs, body) => {
      // 14.7.5.6: an assignment-form for-await-of head is a real
      // suspension site when its LHS initializer (or RHS / body) has
      // yield. Hand the RHS to the CEK, then open the async iterator.
      stack.push(KForAwaitRhs(lhs, body, env, tv, ""))
      CEval(rhs, env, tv)
    }
    _ => gen_ctrl_of_comp(rt, eval_stmt_comp(rt, env, tv, s))
  }
}

///|
/// 15.7: replace a computed ClassElementName expression with the hidden
/// binding holding its already-evaluated value (keeping ToPropertyKey
/// semantics of CKComputed rather than flattening it to CKName).
fn gen_class_key_subst(e : ClassElem, nm : String) -> ClassElem {
  match e {
    CEMethod(CKComputed(_), a, b, c, d) =>
      CEMethod(CKComputed(EIdent(nm)), a, b, c, d)
    CEField(CKComputed(_), a, b) => CEField(CKComputed(EIdent(nm)), a, b)
    CEAccessor(CKComputed(_), a, b, c, d) =>
      CEAccessor(CKComputed(EIdent(nm)), a, b, c, d)
    x => x
  }
}

///|
/// 15.7 / 27.4: computed ClassElementNames are evaluated in source order
/// at class-definition time, so a YieldExpression in one of them is a real
/// suspension point (accessor-name-*-computed-yield-expr.js). Park each
/// evaluated key in an index-scoped hidden binding, then hand the whole
/// class definition to the ordinary evaluator once no yield remains.
fn gen_class_key_step(
  rt : RT,
  name : String?,
  parent : Expr?,
  elems : Array[ClassElem],
  idx : Int32,
  env : Int32,
  tv : Value,
  stack : Array[GK],
  stmt_form : Bool,
) -> GC {
  let mut i = idx
  while i < elems.length() {
    let key = match elems[i] {
      CEMethod(k, _, _, _, _) => Some(k)
      CEField(k, _, _) => Some(k)
      CEAccessor(k, _, _, _, _) => Some(k)
      _ => None
    }
    match key {
      Some(CKComputed(k)) =>
        if gen_expr_has_yield(k) {
          stack.push(KClassKey(elems, i, name, parent, stmt_form, env, tv))
          return CEval(k, env, tv)
        }
      _ => ()
    }
    i = i + 1
  }
  if stmt_form {
    let cn = match name {
      Some(n) => n
      None => ""
    }
    gen_ctrl_of_comp(rt, eval_stmt_comp(rt, env, tv, SClass(cn, parent, elems)))
  } else {
    gen_ctrl_of_comp(rt, eval_expr(rt, env, tv, EClass(name, parent, elems)))
  }
}

///|
/// 13.2.4.1 / 27.4: accumulate object-literal properties in a generator.
/// Properties WITHOUT a nested yield are delegated to the ordinary
/// evaluator (one EObject containing just that property), so every
/// __proto__ / computed-key / method / accessor semantic stays shared.
/// A property WITH a nested yield is handed to the CEK (KObjProp frame).
fn gen_copy_obj_props(
  rt : RT,
  dst : Int32,
  src_v : Value,
) -> Result[Unit, Flow] {
  let src = obj_id_of(src_v)
  if src >= 0 {
    let ks = own_keys(rt, src)
    let mut j = 0
    while j < ks.length() {
      let k = ks[j]
      let hidden = k.length() > 0 && k[0].to_int() == 0
      if hidden == false && ch20_is_enumerable(rt, VObj(src), k) {
        // 12.2.6 PropertyDefinitionEvaluation installs accessors as
        // descriptor pairs. Reading them back through [[Get]] would invoke
        // the getter and store only its result, so a computed `get [yield]`
        // / `set [yield]` pair lost both accessors
        // (accessor-name-computed-yield-expr.js).
        let so = rt.objs[src]
        let g = match so.getters.get(k) {
          Some(x) => x
          _ => -1
        }
        let s = match so.setters.get(k) {
          Some(x) => x
          _ => -1
        }
        if g >= 0 || s >= 0 {
          define_accessor(rt, dst, k, g, s)
          let fl = ch20_flags_of(rt, VObj(src), k)
          ch20_set_flags(
            rt,
            VObj(dst),
            k,
            ch20_flag_at(fl, 0),
            ch20_flag_at(fl, 1),
            ch20_flag_at(fl, 2),
          )
        } else {
          match get_prop_accessor(rt, VObj(src), k) {
            Ok(v) => set_prop(rt, dst, k, v)
            Err(f) => return Err(f)
          }
        }
      }
      j = j + 1
    }
  }
  Ok(())
}

///|
fn gen_obj_prop_step(
  rt : RT,
  ps : Array[Prop],
  idx : Int32,
  id : Int32,
  env : Int32,
  tv : Value,
  stack : Array[GK],
) -> GC {
  let mut i = idx
  while i < ps.length() {
    match ps[i] {
      PropSpread(x) =>
        if gen_expr_has_yield(x) {
          stack.push(KObjProp(ps, i, id, env, tv))
          return CEval(x, env, tv)
        }
      PropKV(_, ve) =>
        if gen_expr_has_yield(ve) {
          stack.push(KObjProp(ps, i, id, env, tv))
          return CEval(ve, env, tv)
        }
      PropComputed(k, _)
      | PropComputedAccessor(k, _, _, _)
      | PropComputedMethod(k, _, _, _) =>
        if gen_expr_has_yield(k) {
          stack.push(KObjComputedKey(ps, i, id, env, tv))
          return CEval(k, env, tv)
        }
      _ => ()
    }
    // No yield in this property: reuse the ordinary evaluator wholesale.
    let c = eval_expr(rt, env, tv, EObject([ps[i]]))
    if is_abrupt(c) {
      return gen_ctrl_of_comp(rt, c)
    }
    match gen_copy_obj_props(rt, id, comp_value(c)) {
      Ok(_) => ()
      Err(f) => return gen_ctrl_of_comp(rt, comp_of_flow(f))
    }
    i = i + 1
  }
  CValue(VObj(id))
}

///|
/// 14.7.4 ForLoopEvaluation: after init (or update), evaluate `test`
/// through the CEK; an absent test goes straight to the body.
fn gen_for_test(
  cond : Expr?,
  upd : Expr?,
  body : Stmt,
  env : Int32,
  tv : Value,
  stack : Array[GK],
) -> GC {
  match cond {
    Some(c) => {
      stack.push(KForTest(cond, upd, body, env, tv))
      CEval(c, env, tv)
    }
    None => {
      stack.push(KForBody(cond, upd, body, env, tv))
      CExec(body, env, tv)
    }
  }
}

///|
/// Assign one for-of value to a yield-free LHS and enter the loop body.
fn gen_forof_body(
  rt : RT,
  lhs : Expr,
  kv : Value,
  body : Stmt,
  loop_env : Int32,
  tv : Value,
) -> GC {
  match assign_pattern(rt, loop_env, tv, lhs, kv) {
    Ok(_) => CExec(body, loop_env, tv)
    Err(f) => gen_ctrl_of_comp(rt, comp_of_flow(f))
  }
}

///|
fn gen_dstr_need_step(t : Expr) -> Bool {
  // 13.15.1: an element's lRef (and a rest target) is evaluated BEFORE
  // IteratorStepValue, while its Initializer is evaluated AFTER. Only a
  // yield in an Initializer means next() must have been called already at
  // the suspension point.
  match t {
    EArray(items) => {
      let mut i = 0
      while i < items.length() {
        match items[i] {
          EAssign("=", _, d) => if gen_expr_has_yield(d) { return true }
          EArray(_) => if gen_dstr_need_step(items[i]) { return true }
          ESpread(_) => {
            // A leading element list (without its own yield) has already
            // consumed one IteratorStepValue before the rest target's
            // computed-key yield suspends.
            let mut j = 0
            let mut clean = true
            while j < i {
              if gen_expr_has_yield(items[j]) {
                clean = false
              }
              j = j + 1
            }
            if i > 0 && clean {
              return true
            }
          }
          _ => ()
        }
        i = i + 1
      }
      false
    }
    _ => false
  }
}

///|
/// Prepare a destructuring pattern's iterator before its first yield
/// suspension, and leave an IteratorClose barrier on the CEK stack.
fn gen_dstr_iter_open(
  rt : RT,
  rv : Value,
  step : Bool,
  stack : Array[GK],
) -> Result[Unit, GC] {
  let it = match iter_get(rt, rv) {
    Ok(x) => x
    Err(f) => return Err(gen_ctrl_of_comp(rt, comp_of_flow(f)))
  }
  if step {
    match iter_step_value(rt, it) {
      Ok(_) => ()
      Err(f) => return Err(gen_ctrl_of_comp(rt, comp_of_flow(f)))
    }
  }
  stack.push(KDstrIter(it, true))
  Ok(())
}

///|
/// The assignment resumed: the barrier must no longer close an iterator
/// that the synchronous assign_pattern is about to consume again.
fn gen_dstr_iter_close_barrier(stack : Array[GK]) -> Unit {
  let mut i = stack.length() - 1
  while i >= 0 {
    match stack[i] {
      KDstrIter(it, _) => stack[i] = KDstrIter(it, false)
      _ => ()
    }
    i = i - 1
  }
}

///|
/// Apply a Value to the top continuation frame (already popped).
///|
/// 14.7.5.5: one IteratorStep, reified as a CEK Await suspension. Only the
/// ordinary-async-function CEK (rt.async_cek) uses this; every other path
/// keeps async_iter_next_value's inline drain.
fn gen_for_await_cek_step(
  rt : RT,
  it : Value,
  is_async : Bool,
  lhs : Expr,
  body : Stmt,
  loop_env : Int32,
  env : Int32,
  tv : Value,
  label : String,
  stack : Array[GK],
) -> GC {
  let next = match iter_record_next(rt, it) {
    Ok(x) => x
    Err(e) => return gen_ctrl_of_comp(rt, comp_of_flow(e))
  }
  if ch27_callable(next) == false {
    return gen_ctrl_of_comp(
      rt,
      comp_of_flow(FThrow(error_obj(rt, "TypeError", "iterator.next is not callable"))),
    )
  }
  let raw = match call_value(rt, it, next, []) {
    Ok(x) => x
    Err(e) => return gen_ctrl_of_comp(rt, comp_of_flow(e))
  }
  let awaited = if is_async {
    raw
  } else {
    // 27.1.5.2 AsyncFromSyncIteratorContinuation. A genuine
    // @@asyncIterator already returned Promise-of-IteratorResult, so only
    // the CreateAsyncFromSyncIterator fallback takes this path.
    let done_v = match get_prop_accessor(rt, raw, "done") {
      Ok(x) => x
      Err(e) => return gen_ctrl_of_comp(rt, comp_of_flow(e))
    }
    let done = to_boolean(done_v, rt)
    let value = if done {
      VUndefined
    } else {
      match get_prop_accessor(rt, raw, "value") {
        Ok(x) => x
        Err(e) => return gen_ctrl_of_comp(rt, comp_of_flow(e))
      }
    }
    let ctor = get_prop(rt, rt.global[0], "Promise")
    let cap = match ch27_new_promise_capability(rt, ctor) {
      Ok(x) => x
      Err(e) => return gen_ctrl_of_comp(rt, comp_of_flow(e))
    }
    // PromiseResolve(%Promise%, value) is the observable "constructor"
    // lookup on an already-resolved Promise yielded by a sync iterator.
    let mut abrupt = false
    let unwrap = match ch27_promise_resolve(rt, ctor, value) {
      Ok(x) => x
      Err(FThrow(v)) => {
        // 27.1.5.2 step 4: IfAbruptRejectPromise(valueWrapper,
        // promiseCapability). The Await(nextResult) boundary below then
        // observes the rejection one microtask turn later, instead of the
        // getter's abrupt completion short-circuiting the CEK.
        let cp = get_prop(rt, obj_id_of(cap), "_promise")
        ch27_settle(rt, obj_id_of(cp), "rejected", v)
        abrupt = true
        cp
      }
      Err(e) => return gen_ctrl_of_comp(rt, comp_of_flow(e))
    }
    if abrupt == false {
      let rid = ch27_make_reaction(
        rt, "async-from-sync", VUndefined, VUndefined, cap,
      )
      set_prop(rt, rid, "_afs_done", VBool(done))
      ch27_attach_to(rt, obj_id_of(unwrap), VObj(rid))
    }
    get_prop(rt, obj_id_of(cap), "_promise")
  }
  stack.push(KForAwaitCont(it, is_async, lhs, body, loop_env, env, tv, label, 1))
  CAwait(awaited)
}

///|
/// Resume after one of the two for-await Awaits, then run the loop body.
fn gen_for_await_cek_body(
  rt : RT,
  it : Value,
  is_async : Bool,
  lhs : Expr,
  kv : Value,
  body : Stmt,
  loop_env : Int32,
  env : Int32,
  tv : Value,
  label : String,
  stack : Array[GK],
) -> GC {
  // Keep the boundary frame below the body: a suspension inside the body
  // (or in an LHS initializer) must still see the iterator for
  // IteratorClose during unwinding.
  stack.push(KForAwaitIter(it, is_async, lhs, body, loop_env, env, tv, label))
  if gen_expr_has_yield(lhs) {
    let pending : Array[Expr] = []
    gen_yield_pending(lhs, pending)
    if pending.length() == 0 {
      gen_forof_body(rt, lhs, kv, body, loop_env, tv)
    } else {
      let names = gen_yield_names(pending.length())
      match lhs {
        EArray(_) =>
          match gen_dstr_iter_open(rt, kv, gen_dstr_need_step(lhs), stack) {
            Ok(_) => ()
            Err(c) => return c
          }
        _ => ()
      }
      stack.push(
        KForOfYields(
          it, lhs, kv, pending, names, 0, loop_env, tv, body, label,
        ),
      )
      CEval(pending[0], env, tv)
    }
  } else {
    gen_forof_body(rt, lhs, kv, body, loop_env, tv)
  }
}

///|
/// KForAwaitCont: stage 1 is the awaited IteratorResult, stage 2 the
/// awaited IteratorResult.value of AsyncFromSyncIteratorContinuation.
fn gen_for_await_cek_cont(
  rt : RT,
  it : Value,
  is_async : Bool,
  lhs : Expr,
  body : Stmt,
  loop_env : Int32,
  env : Int32,
  tv : Value,
  label : String,
  stage : Int32,
  v : Value,
  stack : Array[GK],
) -> GC {
  if stage == 2 {
    return gen_for_await_cek_body(
      rt, it, is_async, lhs, v, body, loop_env, env, tv, label, stack,
    )
  }
  if iter_is_object(v) == false {
    return gen_ctrl_of_comp(
      rt,
      comp_of_flow(FThrow(error_obj(rt, "TypeError", "IteratorResult is not an object"))),
    )
  }
  let done_v = match get_prop_accessor(rt, v, "done") {
    Ok(x) => x
    Err(e) => return gen_ctrl_of_comp(rt, comp_of_flow(e))
  }
  if to_boolean(done_v, rt) {
    return CValue(VUndefined)
  }
  let kv = match get_prop_accessor(rt, v, "value") {
    Ok(x) => x
    Err(e) => return gen_ctrl_of_comp(rt, comp_of_flow(e))
  }
  // The AsyncFromSyncIteratorContinuation reaction has already unwrapped
  // IteratorResult.value in a job, so kv is the loop binding's value;
  // awaiting it again would add a spurious tick and constructor lookup.
  gen_for_await_cek_body(
    rt, it, is_async, lhs, kv, body, loop_env, env, tv, label, stack,
  )
}

///|
fn gen_apply_frame(
  rt : RT,
  gid : Int32,
  k : GK,
  v : Value,
  stack : Array[GK],
) -> GC {
  match k {
    // A close barrier reached by ordinary completion is inert: the
    // assignment already resumed and consumed its iterator.
    KDstrIter(_, _) => CValue(v)
    KSeq(ss, pc, env, tv) => CNext(ss, pc, env, tv)
    KWithObj(body, env, tv) => {
      // 14.11 with Statement (copy of stmt_comp.mbt's SWith branch).
      if is_nullish(v) {
        CThrow(
          error_obj(rt, "TypeError", "Cannot convert undefined or null to object"),
        )
      } else {
        let ov = ch20_to_object_value(rt, v)
        let oid = obj_id_of(ov)
        if oid < 0 {
          CThrow(
            error_obj(rt, "TypeError", "with: cannot convert object expression"),
          )
        } else {
          let with_env = new_object_env(rt, env, oid)
          CExec(body, with_env, tv)
        }
      }
    }
    KBinA(op, b, env, tv) => {
      if op == "&&" && to_boolean(v, rt) == false {
        return CValue(v)
      }
      if op == "||" && to_boolean(v, rt) {
        return CValue(v)
      }
      if op == "??" && is_undef_or_null(v) == false {
        return CValue(v)
      }
      if op == "&&" || op == "||" || op == "??" {
        return CEval(b, env, tv)
      }
      stack.push(KBinB(op, v))
      CEval(b, env, tv)
    }
    KBinB(op, av) =>
      gen_ctrl_of_comp(rt, comp_of_result(apply_binop(rt, op, av, v)))
    KUnary(op) => CValue(gen_unary(rt, op, v))
    KCond(a, b, env, tv) =>
      CEval(if to_boolean(v, rt) { a } else { b }, env, tv)
    KYieldVal => CYield(v)
    KReturnVal =>
      // 13.10.1 ReturnStatement: in an async generator an EXPLICIT return
      // expression performs Await(expr) before completion; `return;` and
      // implicit fall-through do not. Park KReturnAwaited so the resumed
      // CValue(awaited) completes directly instead of Awaiting forever.
      if gid >= 0 && gid < rt.objs.length() &&
        rt.objs[gid].kind == "AsyncGenerator" {
        stack.push(KReturnAwaited)
        CAwait(v)
      } else {
        CReturn(v)
      }
    KReturnAwaited => CReturn(v)
    KAwait => CAwait(v)
    KThrowVal => CThrow(v)
    KCallCallee(ce, xs, opt, env, tv) => {
      if opt && is_nullish(v) {
        return CValue(VUndefined)
      }
      // 13.3.6.2: GetThisValue(ref) of the callee Reference. The callee
      // expression cannot contain yield here (the frame carries it), so
      // resolving it again is side-effect free and preserves `with` bases.
      let ta = match make_ref_from_expr(rt, env, tv, ce) {
        Ok(r) => get_this_value(r)
        Err(_) => VUndefined
      }
      // 18.2.1.1 / interp.mbt ECall: direct eval requires a CallExpression
      // whose callee is an IdentifierReference resolving to %eval%.
      // The CEK used to call call_value without this flag, so
      // `eval("Name = 1")` inside a strict async body became INDIRECT
      // (sloppy global) eval and the immutable-binding TypeError vanished.
      let eval_vfunc = match v {
        VFunc(fid) => fid >= 0 && fid < rt.funcs.length() &&
          rt.funcs[fid].native == "eval"
        _ => false
      }
      let is_eval_intrinsic = v is VNative("eval") || eval_vfunc
      let direct_eval = opt == false && ce is EIdent("eval") &&
        is_eval_intrinsic
      gen_call_args(rt, v, ta, xs, 0, [], opt, direct_eval, env, tv, stack)
    }
    KCallArg(callee, ta, xs, idx, acc, opt, direct_eval, env, tv) => {
      acc.push(v)
      gen_call_args(
        rt, callee, ta, xs, idx + 1, acc, opt, direct_eval, env, tv, stack,
      )
    }
    KNewCallee(xs, env, tv) => gen_new_args(rt, v, xs, 0, [], env, tv, stack)
    KNewArg(callee, xs, idx, acc, env, tv) => {
      acc.push(v)
      gen_new_args(rt, callee, xs, idx + 1, acc, env, tv, stack)
    }
    KCallSpread(callee, ta, xs, idx, acc, opt, direct_eval, env, tv) => {
      let vals = match ch20_collect_iterable(rt, v) {
        Ok(x) => x
        Err(e) => return gen_ctrl_of_comp(rt, comp_of_flow(e))
      }
      let mut j = 0
      while j < vals.length() {
        acc.push(vals[j])
        j = j + 1
      }
      gen_call_args(
        rt, callee, ta, xs, idx + 1, acc, opt, direct_eval, env, tv, stack,
      )
    }
    KSeqItem(xs, idx, env, tv) =>
      if idx + 1 < xs.length() {
        stack.push(KSeqItem(xs, idx + 1, env, tv))
        CEval(xs[idx + 1], env, tv)
      } else {
        CValue(v)
      }
    KArrayItem(xs, idx, acc, env, tv) => {
      // 13.2.3.4 / 7.4.1: a spread item collects the iterable into
      // individual elements; the CEK has already delivered its operand
      // value, which may be a resumed nested YieldExpression.
      match xs[idx] {
        ESpread(_) =>
          match ch20_collect_iterable(rt, v) {
            Ok(items) => {
              let mut j = 0
              while j < items.length() {
                acc.push(items[j])
                j = j + 1
              }
            }
            Err(e) => return gen_ctrl_of_comp(rt, comp_of_flow(e))
          }
        _ => acc.push(v)
      }
      if idx + 1 < xs.length() {
        stack.push(KArrayItem(xs, idx + 1, acc, env, tv))
        CEval(xs[idx + 1], env, tv)
      } else {
        CValue(make_array(rt, acc))
      }
    }
    KTemplateItem(quasis, xs, idx, acc, env, tv) => {
      acc.push(v)
      if idx + 1 < xs.length() {
        stack.push(KTemplateItem(quasis, xs, idx + 1, acc, env, tv))
        CEval(xs[idx + 1], env, tv)
      } else {
        // 13.2.3.6 SubstitutionTemplate / 13.2.3.7 ToString, copied from
        // interp.mbt's ETemplate evaluator.
        let mut out = ""
        let mut i = 0
        while i < acc.length() {
          if i < quasis.length() {
            out = out + quasis[i]
          }
          match to_string_checked(acc[i], rt) {
            Ok(s2) => out = out + s2
            Err(f) => return gen_ctrl_of_comp(rt, comp_of_flow(f))
          }
          i = i + 1
        }
        if quasis.length() > acc.length() {
          out = out + quasis[quasis.length() - 1]
        }
        CValue(VStr(out))
      }
    }
    KObjComputedKey(ps, idx, id, env, tv) => {
      // PropertyDefinitionEvaluation applies ToPropertyKey to the computed
      // key. Keeping it as an expression (rather than a synthesized String)
      // preserves Symbol keys and every coercion of the ordinary evaluator.
      let nm = "_bgen_ck"
      rt.envs[env].vars[nm] = v
      let np = match ps[idx] {
        PropComputed(_, x) => PropComputed(EIdent(nm), x)
        PropComputedAccessor(_, g, st, fl) =>
          PropComputedAccessor(EIdent(nm), g, st, fl)
        PropComputedMethod(_, a, b, c) =>
          PropComputedMethod(EIdent(nm), a, b, c)
        x => x
      }
      ps[idx] = np
      gen_obj_prop_step(rt, ps, idx, id, env, tv, stack)
    }
    KClassKey(elems, idx, name, parent, stmt_form, env, tv) => {
      let nm = "_bgen_cck" + idx.to_string()
      rt.envs[env].vars[nm] = v
      elems[idx] = gen_class_key_subst(elems[idx], nm)
      gen_class_key_step(rt, name, parent, elems, idx, env, tv, stack, stmt_form)
    }
    KObjProp(ps, idx, id, env, tv) => {
      match ps[idx] {
        PropSpread(_) =>
          match gen_copy_obj_props(rt, id, v) {
            Ok(_) => ()
            Err(f) => return gen_ctrl_of_comp(rt, comp_of_flow(f))
          }
        PropKV(k, _) => {
          let nv = named_evaluation(rt, v, sfn_name_key(k))
          if k == "__proto__" {
            match nv {
              VObj(_) | VNull => {
                let _ = spec_set_prototype_of(rt, VObj(id), nv)
              }
              _ => ()
            }
          } else {
            set_prop(rt, id, k, nv)
          }
        }
        _ => ()
      }
      gen_obj_prop_step(rt, ps, idx + 1, id, env, tv, stack)
    }
    KImportSpec(opts, phase, env, tv) => {
      let nm = "_bgen_ispec"
      rt.envs[env].vars[nm] = v
      let x2 = EIdent(nm)
      match opts {
        Some(o) if gen_expr_has_yield(o) => {
          stack.push(KImportOpt(x2, phase, env, tv))
          CEval(o, env, tv)
        }
        _ =>
          gen_ctrl_of_comp(
            rt, eval_expr(rt, env, tv, EImportCall(x2, opts, phase)),
          )
      }
    }
    KImportOpt(x, phase, env, tv) => {
      let nm = "_bgen_iopt"
      rt.envs[env].vars[nm] = v
      gen_ctrl_of_comp(
        rt,
        eval_expr(rt, env, tv, EImportCall(x, Some(EIdent(nm)), phase)),
      )
    }
    KIf(a, b, env, tv) =>
      if to_boolean(v, rt) {
        CExec(a, env, tv)
      } else {
        match b {
          Some(x) => CExec(x, env, tv)
          None => CValue(VUndefined)
        }
      }
    KWhileTest(c, b, env, tv) =>
      if to_boolean(v, rt) {
        stack.push(KWhileCond(c, b, env, tv))
        CExec(b, env, tv)
      } else {
        CValue(VUndefined)
      }
    KWhileCond(c, b, env, tv) => {
      stack.push(KWhileTest(c, b, env, tv))
      CEval(c, env, tv)
    }
    KForInit(cond, upd, body, env, tv) =>
      gen_for_test(cond, upd, body, env, tv, stack)
    KForTest(cond, upd, body, env, tv) =>
      if to_boolean(v, rt) {
        stack.push(KForBody(cond, upd, body, env, tv))
        CExec(body, env, tv)
      } else {
        CValue(VUndefined)
      }
    KForBody(cond, upd, body, env, tv) => {
      // Body finished: run `update` (also a CEK suspension point) then
      // re-check the test. The KForUpdate frame is the "waiting for the
      // update value" continuation.
      stack.push(KForUpdate(cond, upd, body, env, tv))
      match upd {
        Some(u) => CEval(u, env, tv)
        None => CValue(VUndefined)
      }
    }
    KForUpdate(cond, upd, body, env, tv) =>
      gen_for_test(cond, upd, body, env, tv, stack)
    KVarNext(k, ds, i, env, tv) => gen_var_step(rt, k, ds, i, env, tv, stack)
    KVarInit(k, pat, ds, i, env, tv) => {
      let _ = (env, tv)
      // 8.4.5 NamedEvaluation for the initializer value arriving from
      // CEval. KVarInit carries the NEXT decl index, so the expression that
      // produced `v` is ds[i-1].1; stmt_comp's SVar gate is reused verbatim.
      let init_expr = if i >= 1 && i - 1 < ds.length() {
        ds[i - 1].1
      } else {
        None
      }
      let nm = match pat {
        PatIdent(n) => n
        _ => ""
      }
      let out = match init_expr {
        Some(x) =>
          if spec_is_anonymous_function_definition(x) ||
            using_stack_init_anon(x) {
            named_evaluation(rt, v, nm)
          } else {
            v
          }
        None => v
      }
      match bind_pattern(rt, gen_var_target(rt, env, k), env, pat, out) {
        Ok(_) => {
          gen_cek_bind_const(rt, k, env, pat)
          CValue(VUndefined)
        }
        Err(f) => gen_ctrl_of_comp(rt, comp_of_flow(f))
      }
    }
    KTry(_, fin, env, tv) =>
      gen_after_try(rt, fin, env, tv, "normal", v, "", stack)
    KCatchDone(fin, env, tv) =>
      gen_after_try(rt, fin, env, tv, "normal", v, "", stack)
    KFinally(ss, env, tv, kind, val, target, has_dispose_err) => {
      let _ = (ss, env, tv)
      // 27.4.1.8: consumed the synthetic using-dispose finally, so the
      // body's throw completion is no longer the current DisposeResources
      // completion. Frame-scoped, so nested using blocks nest correctly.
      if has_dispose_err {
        let _ = rt.pending_dispose_err.pop()
      }
      if kind == "throw" {
        CThrow(val)
      } else if kind == "return" {
        CReturn(val)
      } else if kind == "break" {
        CBreak(target)
      } else if kind == "continue" {
        CContinue(target)
      } else {
        CValue(val)
      }
    }
    KYieldStarOperand(env, tv) => {
      let _ = (env, tv)
      // 14.5.5 / 27.6.3.9: `yield* AssignmentExpression` begins with
      // GetIterator(value, generatorKind), NOT with the operand itself as
      // the iterator. An AsyncGenerator uses hint=async, so
      // GetMethod(obj, @@asyncIterator) and its IsCallable check come
      // before any @@iterator observation.
      let is_agen = gid >= 0 &&
        gid < rt.objs.length() &&
        rt.objs[gid].kind == "AsyncGenerator"
      let got = if is_agen { iter_get_async(rt, v) } else { iter_get(rt, v) }
      match got {
        Ok(it) => CYieldStar(it, VUndefined)
        Err(f) => gen_ctrl_of_comp(rt, comp_of_flow(f))
      }
    }
    KYieldStar(iter, rval) => {
      let _ = rval
      if get_prop(rt, obj_id_of(iter), "_agen_yield_async") is VBool(_) {
        match gen_yield_star_next(rt, iter, v) {
          Ok(None) => CValue(get_prop(rt, obj_id_of(iter), "_agen_yield_value"))
          Ok(Some(yv)) => {
            stack.push(KYieldStar(iter, VUndefined))
            CYieldStarValue(yv)
          }
          Err(f) => gen_ctrl_of_comp(rt, comp_of_flow(f))
        }
      } else {
        match gen_next_call(rt, iter, v) {
          Ok(res) =>
            // 7.4.4 IteratorComplete only reads "done". 14.4.14 sends the
            // whole innerResult to GeneratorYield when it is NOT done, so a
            // `value` accessor on an incomplete IteratorResult is never
            // invoked. Only the done:true branch calls IteratorValue.
            match get_prop_accessor(rt, res, "done") {
              Ok(dv) =>
                if to_boolean(dv, rt) {
                  match get_prop_accessor(rt, res, "value") {
                    Ok(x) => CValue(x)
                    Err(e) => gen_ctrl_of_comp(rt, comp_of_flow(e))
                  }
                } else {
                  stack.push(KYieldStar(iter, VUndefined))
                  CYieldResult(res)
                }
              Err(e) => gen_ctrl_of_comp(rt, comp_of_flow(e))
            }
          Err(f) => gen_ctrl_of_comp(rt, comp_of_flow(f))
        }
      }
    }
    KForOfDeclRhs(k, pat, body, env, tv, label) => {
      let it = match iter_get(rt, v) {
        Ok(x) => x
        Err(f) => return gen_ctrl_of_comp(rt, comp_of_flow(f))
      }
      let loop_env = new_env(rt, env)
      stack.push(KForOfDeclIter(it, k, pat, body, loop_env, env, tv, label))
      CValue(VUndefined)
    }
    KForOfDeclIter(it, k, pat, body, loop_env, env, tv, label) => {
      let _ = v
      match iter_step_value(rt, it) {
        Ok(None) => CValue(VUndefined)
        Ok(Some(kv)) => {
          // Boundary frame stays below the body so a suspension inside
          // the body can still run IteratorClose on abrupt unwinding.
          stack.push(KForOfDeclIter(it, k, pat, body, loop_env, env, tv, label))
          let bound = match (k, pat) {
            (KVar, PatIdent(n)) =>
              match put_value(rt, resolve_binding(rt, env, n), kv) {
                Ok(_) => Ok(())
                Err(e) => Err(e)
              }
            _ => bind_pattern(rt, loop_env, loop_env, pat, kv)
          }
          match bound {
            Ok(_) => CExec(body, loop_env, tv)
            Err(f) => gen_ctrl_of_comp(rt, comp_of_flow(f))
          }
        }
        Err(f) => gen_ctrl_of_comp(rt, comp_of_flow(f))
      }
    }
    KForAwaitRhs(lhs, body, env, tv, label) => {
      // 14.7.5.6 step 2-4 (same as eval_for_await_comp): GetMethod with
      // @@asyncIterator, then GetIterator / GetIterator(async hint).
      let key = to_property_key(VSymbol("Symbol.asyncIterator"), rt)
      let amethod = match get_prop_accessor(rt, v, key) {
        Ok(x) => x
        Err(f) => return gen_ctrl_of_comp(rt, comp_of_flow(f))
      }
      let is_async = ch27_callable(amethod)
      if is_async == false && is_nullish(amethod) == false {
        return gen_ctrl_of_comp(
          rt,
          comp_of_flow(
            FThrow(
              error_obj(rt, "TypeError", "@@asyncIterator is not callable"),
            ),
          ),
        )
      }
      let it = if is_async {
        match call_value(rt, v, amethod, []) {
          Ok(x) =>
            if iter_is_object(x) {
              x
            } else {
              return gen_ctrl_of_comp(
                rt,
                comp_of_flow(
                  FThrow(
                    error_obj(
                      rt, "TypeError",
                      "@@asyncIterator did not return an object",
                    ),
                  ),
                ),
              )
            }
          Err(f) => return gen_ctrl_of_comp(rt, comp_of_flow(f))
        }
      } else {
        match iter_get(rt, v) {
          Ok(x) => x
          Err(f) => return gen_ctrl_of_comp(rt, comp_of_flow(f))
        }
      }
      let loop_env = new_env(rt, env)
      stack.push(
        KForAwaitIter(it, is_async, lhs, body, loop_env, env, tv, label),
      )
      CValue(VUndefined)
    }
    KForAwaitIter(it, is_async, lhs, body, loop_env, env, tv, label) => {
      let _ = v
      if rt.async_cek[0] {
        return gen_for_await_cek_step(
          rt, it, is_async, lhs, body, loop_env, env, tv, label, stack,
        )
      }
      match async_iter_next_value(rt, it, is_async) {
        Ok(None) => CValue(VUndefined)
        Ok(Some(kv)) => {
          // Keep the boundary frame below the body: a suspension inside
          // the body (or in an LHS initializer) must still see the
          // iterator for IteratorClose during unwinding.
          stack.push(
            KForAwaitIter(it, is_async, lhs, body, loop_env, env, tv, label),
          )
          if gen_expr_has_yield(lhs) {
            let pending : Array[Expr] = []
            gen_yield_pending(lhs, pending)
            if pending.length() == 0 {
              gen_forof_body(rt, lhs, kv, body, loop_env, tv)
            } else {
              let names = gen_yield_names(pending.length())
              match lhs {
                EArray(_) =>
                  match
                    gen_dstr_iter_open(rt, kv, gen_dstr_need_step(lhs), stack) {
                    Ok(_) => ()
                    Err(c) => return c
                  }
                _ => ()
              }
              stack.push(
                KForOfYields(
                  it, lhs, kv, pending, names, 0, loop_env, tv, body, label,
                ),
              )
              CEval(pending[0], env, tv)
            }
          } else {
            gen_forof_body(rt, lhs, kv, body, loop_env, tv)
          }
        }
        Err(f) => gen_ctrl_of_comp(rt, comp_of_flow(f))
      }
    }
    KForAwaitCont(it, is_async, lhs, body, loop_env, env, tv, label, stage) =>
      gen_for_await_cek_cont(
        rt, it, is_async, lhs, body, loop_env, env, tv, label, stage, v, stack,
      )
    KForOfRhs(lhs, body, env, tv, label) => {
      let it = match iter_get(rt, v) {
        Ok(x) => x
        Err(f) => return gen_ctrl_of_comp(rt, comp_of_flow(f))
      }
      let loop_env = new_env(rt, env)
      stack.push(KForOfIter(it, lhs, body, loop_env, env, tv, label))
      CValue(VUndefined)
    }
    KForOfIter(it, lhs, body, loop_env, env, tv, label) => {
      let _ = v
      match iter_step_value(rt, it) {
        Ok(None) => CValue(VUndefined)
        Ok(Some(kv)) => {
          // Keep the boundary frame below the body: a suspension inside
          // the body must still see the iterator for IteratorClose.
          stack.push(KForOfIter(it, lhs, body, loop_env, env, tv, label))
          if gen_expr_has_yield(lhs) {
            let pending : Array[Expr] = []
            gen_yield_pending(lhs, pending)
            if pending.length() == 0 {
              gen_forof_body(rt, lhs, kv, body, loop_env, tv)
            } else {
              let names = gen_yield_names(pending.length())
              match lhs {
                EArray(_) =>
                  match
                    gen_dstr_iter_open(rt, kv, gen_dstr_need_step(lhs), stack) {
                    Ok(_) => ()
                    Err(c) => return c
                  }
                _ => ()
              }
              stack.push(
                KForOfYields(
                  it, lhs, kv, pending, names, 0, loop_env, tv, body, label,
                ),
              )
              CEval(pending[0], env, tv)
            }
          } else {
            gen_forof_body(rt, lhs, kv, body, loop_env, tv)
          }
        }
        // 7.4.3 / 8.6.2.2: an abrupt IteratorStepValue does NOT run
        // IteratorClose (the iterator is already considered exhausted).
        Err(f) => gen_ctrl_of_comp(rt, comp_of_flow(f))
      }
    }
    KForOfYields(it, lhs, kv, pend, names, idx, loop_env, tv, body, label) => {
      let _ = it
      rt.envs[loop_env].vars[names[idx]] = v
      let ni = idx + 1
      if ni < pend.length() {
        stack.push(
          KForOfYields(it, lhs, kv, pend, names, ni, loop_env, tv, body, label),
        )
        CEval(pend[ni], loop_env, tv)
      } else {
        gen_dstr_iter_close_barrier(stack)
        let cur : Array[Int32] = [0]
        let t2 = gen_subst_yields(lhs, names, cur)
        match assign_pattern(rt, loop_env, tv, t2, kv) {
          Ok(_) => CExec(body, loop_env, tv)
          Err(f) => gen_ctrl_of_comp(rt, comp_of_flow(f))
        }
      }
    }
    KLabel(_) => CValue(v)
    KAssignPatternYield(t, rv, pend, names, idx, env, tv) => {
      rt.envs[env].vars[names[idx]] = v
      let ni = idx + 1
      if ni < pend.length() {
        stack.push(KAssignPatternYield(t, rv, pend, names, ni, env, tv))
        CEval(pend[ni], env, tv)
      } else {
        gen_dstr_iter_close_barrier(stack)
        let cur : Array[Int32] = [0]
        let t2 = gen_subst_yields(t, names, cur)
        match assign_pattern(rt, env, tv, t2, rv) {
          Ok(_) => CValue(rv)
          Err(f) => gen_ctrl_of_comp(rt, comp_of_flow(f))
        }
      }
    }
    KAssignPut(r, x, env, tv) => {
      let _ = (env, tv)
      let out = if spec_is_anonymous_function_definition(x) {
        match r.name {
          "" => v
          n => named_evaluation(rt, v, n)
        }
      } else {
        v
      }
      match put_value(rt, r, out) {
        Ok(_) => CValue(out)
        Err(f) => gen_ctrl_of_comp(rt, comp_of_flow(f))
      }
    }
  }
}

///|
///|
/// 13.2.13 / 9.1.1.1.3: a CEK Block (or Try body) gets the same fresh
/// declarative Environment Record and lexical hoist as eval_block_comp.
/// Without it every desugared `await using` (a KConst binding) landed in
/// the async function's own environment and clobbered outer bindings.
fn gen_cek_block_env(rt : RT, env : Int32, ss : Array[Stmt]) -> Int32 {
  let child = new_env(rt, env)
  create_lexical_bindings(rt, child, ss)
  child
}

///|
fn gen_cek_bind_const(rt : RT, k : VarKind, env : Int32, pat : Pat) -> Unit {
  if k is KConst {
    spec_mark_const(rt, gen_var_target(rt, env, k), pat)
  }
}

///|
fn gen_var_target(rt : RT, env : Int32, k : VarKind) -> Int32 {
  match k {
    KVar => var_target_env(rt, env)
    _ => env
  }
}

///|
/// 14.4.14 / 27.6.3.9 AsyncGeneratorYield delegation step: call the
/// captured [[NextMethod]] with the received value, Await the result when
/// the record came from @@asyncIterator, then Await the yielded value
/// (AsyncFromSyncIteratorContinuation). `None` means done; the completion
/// value is parked on the iterator record because the CEK frame carries
/// only one Value slot.
fn gen_yield_star_next(
  rt : RT,
  iter : Value,
  arg : Value,
) -> Result[Value?, Flow] {
  let async_next = match get_prop(rt, obj_id_of(iter), "_agen_yield_async") {
    VBool(b) => b
    _ => false
  }
  let next = match iter_record_next(rt, iter) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if ch27_callable(next) == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "iterator.next is not callable")),
    )
  }
  let raw = match call_value(rt, iter, next, [arg]) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let res = if async_next {
    match async_await_value(rt, raw) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  } else {
    raw
  }
  if iter_is_object(res) == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "IteratorResult is not an object")),
    )
  }
  let done_v = match get_prop_accessor(rt, res, "done") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let value = match get_prop_accessor(rt, res, "value") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // 27.1.5.2 AsyncFromSyncIteratorContinuation: `PromiseResolve(%Promise%,
  // value)` reads value.constructor for a Promise (a poisoned getter is
  // observable), then Await(value). An abrupt completion from either step
  // runs IfAbruptCloseIterator on the wrapped sync iterator BEFORE settling
  // the next() capability with the ORIGINAL abrupt value. The KYieldStar
  // frame was already popped by gen_apply_frame here, so gen_unwind cannot
  // do the close for us — do it at this boundary.
  let from_sync = get_prop(rt, obj_id_of(iter), "_agen_yield_async") is
    VBool(false)
  let awaited = if from_sync {
    let ctor = get_prop(rt, rt.global[0], "Promise")
    let ares = match ch27_promise_resolve(rt, ctor, value) {
      Ok(p) => async_await_value(rt, p)
      Err(e) => Err(e)
    }
    match ares {
      Ok(x) => x
      Err(FThrow(e)) => {
        let _ = iter_close(rt, iter)
        return Err(FThrow(e))
      }
      Err(e) => return Err(e)
    }
  } else {
    // 7.4.x IteratorStepValue / 14.5.5: a genuine @@asyncIterator has
    // already had its next() Promise awaited above. Await(nextResult.value)
    // belongs ONLY to AsyncFromSyncIteratorContinuation (the from_sync
    // branch), so a yielded Promise must cross unchanged. Mirrors the
    // identical rule in async_iter_next_value (stmt_comp.mbt).
    value
  }
  if to_boolean(done_v, rt) {
    set_prop(rt, obj_id_of(iter), "_agen_yield_value", awaited)
    return Ok(None)
  }
  Ok(Some(awaited))
}

///|
/// 8.2.6 VariableDeclarationInstantiation for one declarator at a time.
///|
fn gen_var_step(
  rt : RT,
  k : VarKind,
  ds : Array[(Pat, Expr?)],
  i : Int32,
  env : Int32,
  tv : Value,
  stack : Array[GK],
) -> GC {
  if i >= ds.length() {
    return CValue(VUndefined)
  }
  let (pat, init) = ds[i]
  match init {
    Some(x) =>
      // 27.7.5.1 / 6.2.3.1: an ordinary async function's CEK owns Await
      // suspension too. gen_expr_has_yield is false for `await p`, so the
      // fallback eval_expr used its synchronous Await projection (pending
      // promise -> undefined) and the body kept running in one turn.
      if rt.async_cek[0] || gen_expr_has_yield(x) {
        stack.push(KVarInit(k, pat, ds, i + 1, env, tv))
        CEval(x, env, tv)
      } else {
        let c = eval_expr(rt, env, tv, x)
        if is_abrupt(c) {
          gen_ctrl_of_comp(rt, c)
        } else {
          let raw = comp_value(c)
          let nm = match pat {
            PatIdent(n) => n
            _ => ""
          }
          let v = if spec_is_anonymous_function_definition(x) ||
            using_stack_init_anon(x) {
            named_evaluation(rt, raw, nm)
          } else {
            raw
          }
          match bind_pattern(rt, gen_var_target(rt, env, k), env, pat, v) {
            Ok(_) => {
              gen_cek_bind_const(rt, k, env, pat)
              gen_var_step(rt, k, ds, i + 1, env, tv, stack)
            }
            Err(f) => gen_ctrl_of_comp(rt, comp_of_flow(f))
          }
        }
      }
    None =>
      match bind_pattern(rt, gen_var_target(rt, env, k), env, pat, VUndefined) {
        Ok(_) => {
          gen_cek_bind_const(rt, k, env, pat)
          gen_var_step(rt, k, ds, i + 1, env, tv, stack)
        }
        Err(f) => gen_ctrl_of_comp(rt, comp_of_flow(f))
      }
  }
}

///|
/// Evaluate ECall's argument list one value at a time.
fn gen_call_args(
  rt : RT,
  callee : Value,
  ta : Value,
  xs : Array[Expr],
  idx : Int32,
  acc : Array[Value],
  opt : Bool,
  direct_eval : Bool,
  env : Int32,
  tv : Value,
  stack : Array[GK],
) -> GC {
  if idx < xs.length() {
    match xs[idx] {
      ESpread(y) =>
        if gen_expr_has_yield(y) == false {
          let c = eval_expr(rt, env, tv, y)
          if is_abrupt(c) {
            return gen_ctrl_of_comp(rt, c)
          }
          let vals = match ch20_collect_iterable(rt, comp_value(c)) {
            Ok(x) => x
            Err(e) => return gen_ctrl_of_comp(rt, comp_of_flow(e))
          }
          let mut j = 0
          while j < vals.length() {
            acc.push(vals[j])
            j = j + 1
          }
          gen_call_args(
            rt, callee, ta, xs, idx + 1, acc, opt, direct_eval, env, tv, stack,
          )
        } else {
          stack.push(
            KCallSpread(callee, ta, xs, idx, acc, opt, direct_eval, env, tv),
          )
          CEval(y, env, tv)
        }
      x => {
        stack.push(
          KCallArg(callee, ta, xs, idx, acc, opt, direct_eval, env, tv),
        )
        CEval(x, env, tv)
      }
    }
  } else {
    let saved_eval_env = rt.eval_env[0]
    let saved_direct = rt.eval_direct[0]
    rt.eval_env[0] = env
    rt.eval_direct[0] = direct_eval
    let c = comp_of_result(call_value(rt, ta, callee, acc))
    rt.eval_env[0] = saved_eval_env
    rt.eval_direct[0] = saved_direct
    gen_ctrl_of_comp(rt, c)
  }
}

///|
fn gen_new_args(
  rt : RT,
  callee : Value,
  xs : Array[Expr],
  idx : Int32,
  acc : Array[Value],
  env : Int32,
  tv : Value,
  stack : Array[GK],
) -> GC {
  if idx < xs.length() {
    stack.push(KNewArg(callee, xs, idx, acc, env, tv))
    CEval(xs[idx], env, tv)
  } else {
    gen_ctrl_of_comp(rt, comp_of_result(construct(rt, callee, acc)))
  }
}

///|
/// Install `finally` as the current continuation while preserving the pending
/// abrupt completion (14.15.3 / 27.4.3.4).
fn gen_after_try(
  rt : RT,
  fin : Array[Stmt]?,
  env : Int32,
  tv : Value,
  kind : String,
  val : Value,
  target : String,
  stack : Array[GK],
) -> GC {
  let _ = rt
  match fin {
    Some(ss) => {
      // 14.3.1.2 / 27.4.1.8: a desugar_using synthetic finally receives
      // the try body's abrupt throw as DisposeResources' initial
      // completion. VUndefined for a normal completion keeps the AST-tier
      // eval_try_comp behaviour (push once, pop after the frame).
      let has_dispose_err = is_using_dispose_fin(ss)
      if has_dispose_err {
        rt.pending_dispose_err.push(if kind == "throw" { val } else { VUndefined })
      }
      stack.push(KFinally(ss, env, tv, kind, val, target, has_dispose_err))
      CNext(ss, 0, env, tv)
    }
    None =>
      if kind == "throw" {
        CThrow(val)
      } else if kind == "return" {
        CReturn(val)
      } else if kind == "break" {
        CBreak(target)
      } else if kind == "continue" {
        CContinue(target)
      } else {
        CValue(val)
      }
  }
}

///|
/// 14.4.14 / 27.6.3.9: `throw` delegation through a yield* frame. Returns
/// the next CEK control and whether the delegation frame must be consumed:
/// an abrupt IteratorValue (or a missing `throw` method) ends delegation;
/// `done: false` keeps the frame so the next resume drives the iterator
/// again; `done: true` completes the yield* expression with the value.
fn gen_delegated_throw(rt : RT, iter : Value, val : Value) -> (GC, Bool) {
  // 27.6.3.9: GetMethod(iterator, "throw") is a real [[Get]]; an
  // accessor getter must run (and its completion propagate). The data-slot
  // fast path made yield-star-async-throw.js see no `throw` method.
  let m = match get_prop_accessor(rt, iter, "throw") {
    Ok(x) => x
    Err(f) => return (gen_ctrl_of_comp(rt, comp_of_flow(f)), true)
  }
  if ch27_callable(m) == false {
    match iter_close(rt, iter) {
      Err(FThrow(te)) => (CThrow(te), true)
      _ =>
        (
          CThrow(
            error_obj(
              rt, "TypeError", "delegated iterator does not have a throw method",
            ),
          ),
          true,
        )
    }
  } else {
    let res = match call_value(rt, iter, m, [val]) {
      Ok(x) => x
      Err(FThrow(e)) => return (CThrow(e), true)
      Err(_) =>
        return (
          CThrow(error_obj(rt, "TypeError", "delegated iterator throw failed")),
          true,
        )
    }
    let r = if get_prop(rt, obj_id_of(iter), "_agen_yield_async") is VBool(_) {
      match async_await_value(rt, res) {
        Ok(x) => x
        Err(FThrow(e)) => return (CThrow(e), true)
        Err(_) => return (CThrow(res), true)
      }
    } else {
      res
    }
    if iter_is_object(r) == false {
      return (
        CThrow(error_obj(rt, "TypeError", "IteratorResult is not an object")),
        true,
      )
    }
    // 7.4.3 IteratorStepValue: Get(done) BEFORE Get(value). The
    // generated yield-star-async-throw.js records both accessor reads
    // and asserts that exact order.
    let done = match get_prop_accessor(rt, r, "done") {
      Ok(x) => x
      Err(FThrow(e)) => return (CThrow(e), true)
      Err(_) => VUndefined
    }
    if to_boolean(done, rt) {
      // 27.6.3.9 step 6.b.v: innerResult done:true COMPLETES the yield*
      // expression with its value; the generator keeps running. Treating
      // it as a throw skipped "after yield*" and the final return.
      let value = match get_prop_accessor(rt, r, "value") {
        Ok(x) => x
        Err(FThrow(e)) => return (CThrow(e), true)
        Err(_) => VUndefined
      }
      (CValue(value), true)
      // 14.4.14: an incomplete IteratorResult is forwarded to
      // GeneratorYield as an OBJECT; IteratorValue is only called for the
      // done:true completion (star-rhs-iter-thrw-res-done-no-value.js).
    } else if get_prop(rt, obj_id_of(iter), "_agen_yield_async") is
      VBool(false) {
      // 27.1.5.2 AsyncFromSyncIteratorContinuation for the `throw` path.
      // PromiseResolve's Get(value,"constructor") is observable, and an
      // abrupt Await triggers IfAbruptCloseIterator on the wrapped sync
      // iterator before the capability is rejected with the original value.
      let ctor = get_prop(rt, rt.global[0], "Promise")
      let ares = match get_prop_accessor(rt, r, "value") {
        Ok(x) =>
          match ch27_promise_resolve(rt, ctor, x) {
            Ok(p) => async_await_value(rt, p)
            Err(e) => Err(e)
          }
        Err(e) => Err(e)
      }
      match ares {
        Ok(x) => (CYield(x), false)
        Err(FThrow(e)) => {
          let _ = iter_close(rt, iter)
          (CThrow(e), true)
        }
        Err(_) => (CThrow(r), true)
      }
    } else if get_prop(rt, obj_id_of(iter), "_agen_yield_async") is VBool(_) {
      let value = match get_prop_accessor(rt, r, "value") {
        Ok(x) => x
        Err(FThrow(e)) => return (CThrow(e), true)
        Err(_) => VUndefined
      }
      (CYieldStarValue(value), false)
    } else {
      (CYieldResult(r), false)
    }
  }
}

///|
/// 14.4.14 / 27.6.3.9: `return` delegation through a yield* frame.
/// IteratorClose is NOT enough: the completion value must be forwarded to
/// the delegated iterator's `return` method and its IteratorResult decides
/// whether the generator yields again (done:false, frame kept) or returns
/// (done:true, frame consumed). Async delegations Await the result first.
fn gen_delegated_return(rt : RT, iter : Value, val : Value) -> (GC, Bool) {
  let m = match get_prop_accessor(rt, iter, "return") {
    Ok(x) => x
    Err(f) => return (gen_ctrl_of_comp(rt, comp_of_flow(f)), true)
  }
  if m is VUndefined || m is VNull {
    // 27.6.3.9: even with no `return` method, the resumption value goes
    // through Await(received.[[Value]]) before the generator completes.
    // The thenable getter + its reaction job are observable
    // (yield-star-return-then-getter-ticks).
    if get_prop(rt, obj_id_of(iter), "_agen_yield_async") is VBool(_) {
      match async_await_value(rt, val) {
        Ok(x) => return (CReturn(x), true)
        Err(FThrow(e)) => return (CThrow(e), true)
        Err(_) => ()
      }
    }
    return (CReturn(val), true)
  }
  if ch27_callable(m) == false {
    return (
      CThrow(
        error_obj(rt, "TypeError", "delegated iterator return is not callable"),
      ),
      true,
    )
  }
  let res = match call_value(rt, iter, m, [val]) {
    Ok(x) => x
    Err(FThrow(e)) => return (CThrow(e), true)
    Err(_) =>
      return (
        CThrow(error_obj(rt, "TypeError", "delegated iterator return failed")),
        true,
      )
  }
  let r = if get_prop(rt, obj_id_of(iter), "_agen_yield_async") is VBool(_) {
    match async_await_value(rt, res) {
      Ok(x) => x
      Err(FThrow(e)) => return (CThrow(e), true)
      Err(_) => return (CThrow(res), true)
    }
  } else {
    res
  }
  if iter_is_object(r) == false {
    return (
      CThrow(error_obj(rt, "TypeError", "IteratorResult is not an object")),
      true,
    )
  }
  // 7.4.3 IteratorStepValue: Get(done) BEFORE Get(value).
  let done = match get_prop_accessor(rt, r, "done") {
    Ok(x) => x
    Err(FThrow(e)) => return (CThrow(e), true)
    Err(_) => VUndefined
  }
  if to_boolean(done, rt) {
    let value = match get_prop_accessor(rt, r, "value") {
      Ok(x) => x
      Err(FThrow(e)) => return (CThrow(e), true)
      Err(_) => VUndefined
    }
    (CReturn(value), true)
    // 14.4.14: only IteratorComplete reads "done" here; the incomplete
    // IteratorResult is forwarded to GeneratorYield as an OBJECT, so its
    // `value` getter must not run (star-rhs-iter-rtrn-res-done-no-value.js).
  } else if get_prop(rt, obj_id_of(iter), "_agen_yield_async") is VBool(_) {
    let value = match get_prop_accessor(rt, r, "value") {
      Ok(x) => x
      Err(FThrow(e)) => return (CThrow(e), true)
      Err(_) => VUndefined
    }
    (CYieldStarValue(value), false)
  } else {
    (CYieldResult(r), false)
  }
}

///|
/// 14.15.3 / 27.4.3.4: unwind the continuation stack for an abrupt
/// completion, executing `catch` / `finally` clauses and honouring loop and
/// label boundaries. `None` means no boundary remains: the driver terminates
/// the generator with the pending completion.
fn gen_unwind(
  rt : RT,
  stack : Array[GK],
  kind : String,
  val : Value,
  target : String,
) -> GC? {
  let mut searching = true
  let mut out : GC? = None
  while searching {
    let mut idx = stack.length() - 1
    let mut barrier = -1
    while idx >= 0 {
      match stack[idx] {
        KTry(_, _, _, _)
        | KWhileCond(_, _, _, _)
        | KForBody(_, _, _, _, _)
        | KLabel(_)
        | KForOfIter(_, _, _, _, _, _, _)
        | KForAwaitIter(_, _, _, _, _, _, _, _)
        | KForAwaitCont(_, _, _, _, _, _, _, _, _)
        | KForOfDeclIter(_, _, _, _, _, _, _, _)
        | KDstrIter(_, _)
        | KYieldStar(_, _) => if barrier < 0 { barrier = idx }
        _ => ()
      }
      idx = idx - 1
    }
    if barrier < 0 {
      searching = false
    } else {
      let frame = stack[barrier]
      while stack.length() > barrier {
        let _ = stack.pop()
      }
      match frame {
        KTry(cc, fin, env, tv) =>
          if kind == "throw" {
            match cc {
              Some((pat, ss)) => {
                match fin {
                  Some(fs) => stack.push(KCatchDone(Some(fs), env, tv))
                  None => ()
                }
                out = Some(gen_bind_catch(rt, pat, val, env, ss, tv))
                searching = false
              }
              None =>
                match fin {
                  Some(fs) => {
                    out = Some(
                      gen_after_try(
                        rt,
                        Some(fs),
                        env,
                        tv,
                        "throw",
                        val,
                        "",
                        stack,
                      ),
                    )
                    searching = false
                  }
                  None => ()
                }
            }
          } else {
            match fin {
              Some(fs) => {
                out = Some(
                  gen_after_try(rt, Some(fs), env, tv, kind, val, target, stack),
                )
                searching = false
              }
              None => ()
            }
          }
        KYieldStar(iter, _) =>
          // 14.4.5 Yield*: an abrupt completion through a delegation frame
          // must run the iterator protocol before reaching a user `try`.
          if kind == "return" {
            // 14.4.14 / 27.6.3.9: forward the return completion value to
            // the delegated iterator and honour its IteratorResult.
            let (next_ctrl, drop_frame) = gen_delegated_return(rt, iter, val)
            if drop_frame == false {
              stack.push(frame)
            }
            out = Some(next_ctrl)
            searching = false
          } else if kind == "throw" {
            // 14.4.14 step 7.b / 25.1.4.2: call the iterator's `throw`
            // method, Await the result for an async record, then propagate
            // an abrupt IteratorValue or resume the delegation.
            let (next_ctrl, drop_frame) = gen_delegated_throw(rt, iter, val)
            // gen_unwind already popped everything through `barrier`
            // above, so the delegation frame is GONE at this point.
            // drop_frame == false means the delegation keeps running
            // (CYield): put the frame back so the next resume sees it.
            // drop_frame == true means the yield* expression completed;
            // leaving the frame popped is exactly the "consume" case.
            if drop_frame == false {
              stack.push(frame)
            }
            out = Some(next_ctrl)
            searching = false
          }
        KDstrIter(it, active) =>
          if active {
            match iter_close(rt, it) {
              Ok(_) =>
                if kind == "break" {
                  out = Some(CValue(VUndefined))
                  searching = false
                }
              Err(FThrow(te)) =>
                if kind == "throw" {
                  out = Some(CThrow(val))
                  searching = false
                } else {
                  out = Some(CThrow(te))
                  searching = false
                }
              Err(_) => ()
            }
          }
        KForOfDeclIter(it, _, _, _, _, _, _, _) => {
          let closing = kind == "return" || kind == "throw" || kind == "break"
          if closing {
            match iter_close(rt, it) {
              Ok(_) =>
                if kind == "break" {
                  out = Some(CValue(VUndefined))
                  searching = false
                }
              Err(FThrow(te)) =>
                if kind == "throw" {
                  out = Some(CThrow(val))
                  searching = false
                } else {
                  out = Some(CThrow(te))
                  searching = false
                }
              Err(_) => ()
            }
          }
        }
        KForOfIter(it, _, _, _, _, _, _) => {
          // 7.4.6 IteratorClose: a break/return/throw (or a labelled
          // break targeting this loop) closes the live iterator. If the
          // close itself throws, a throw completion wins; otherwise the
          // close error replaces the original completion.
          let closing = kind == "return" || kind == "throw" || kind == "break"
          if closing {
            match iter_close(rt, it) {
              Ok(_) =>
                if kind == "break" {
                  out = Some(CValue(VUndefined))
                  searching = false
                }
              Err(FThrow(te)) =>
                if kind == "throw" {
                  // IteratorClose step 7: return Completion(completion).
                  out = Some(CThrow(val))
                  searching = false
                } else {
                  out = Some(CThrow(te))
                  searching = false
                }
              Err(_) => ()
            }
          } else {
            // `continue`: the loop keeps iterating with the SAME iterator.
            stack.push(frame)
            out = Some(CValue(VUndefined))
            searching = false
          }
        }
        KForAwaitIter(it, _, _, _, _, _, _, _) |
        KForAwaitCont(it, _, _, _, _, _, _, _, _) => {
          // 14.7.5.6 / 7.4.8 AsyncIteratorClose on break / return / throw.
          // These frames were already barriers but had no match arm, so a
          // `break` never read `return` and the promise was fulfilled.
          let closing = kind == "return" || kind == "throw" || kind == "break"
          if closing {
            match iter_close(rt, it) {
              Ok(_) =>
                if kind == "break" {
                  out = Some(CValue(VUndefined))
                  searching = false
                }
              Err(FThrow(te)) =>
                if kind == "throw" {
                  out = Some(CThrow(val))
                  searching = false
                } else {
                  out = Some(CThrow(te))
                  searching = false
                }
              Err(_) => ()
            }
          } else {
            stack.push(frame)
            out = Some(CValue(VUndefined))
            searching = false
          }
        }
        KWhileCond(_, _, _, _) | KForBody(_, _, _, _, _) | KLabel(_) => {
          let lbl = match frame {
            KLabel(n) => n
            _ => ""
          }
          let matches = target == "" || (lbl != "" && target == lbl)
          if kind == "break" && matches {
            out = Some(CValue(VUndefined))
            searching = false
          } else if kind == "continue" && matches {
            // Keep the boundary frame: its apply step re-checks the loop
            // condition (KWhileCond) or resumes the labelled statement.
            out = Some(CValue(VUndefined))
            searching = false
          }
        }
        _ => ()
      }
    }
  }
  out
}

///|
/// 27.4.1.3 GeneratorStart / 27.4.1.4 GeneratorResume: run the CEK machine
/// until the next suspension, a return, or an uncaught throw. The returned
/// Value is a fresh IteratorResult object (10.1.6.6).
///|
/// The completion SHAPE belongs to the frame, not to a global turn flag.
/// gen_resume can be re-entered while an async-function turn is active
/// (an Array.fromAsync job drains jobs, which may call generator.next()).
/// rt.async_cek[0] is still true there, so using it made a generator's
/// natural completion return VUndefined instead of an IteratorResult.
fn gen_is_async_frame(rt : RT, gid : Int32) -> Bool {
  gid >= 0 && gid < rt.objs.length() &&
  rt.objs[gid].kind == "AsyncFunctionFrame"
}

///|
fn gen_resume(rt : RT, gid : Int32, initial : GC) -> Result[Value, Flow] {
  let stack : Array[GK] = if rt.gen_frames.contains(gid) {
    rt.gen_frames[gid]
  } else {
    []
  }
  let mut ctrl = initial
  let mut out : Result[Value, Flow] = Ok(VUndefined)
  let mut running = true
  while running {
    if tick(rt) == false {
      gen_complete(rt, gid)
      out = Err(
        FThrow(error_obj(rt, "InternalError", "host execution budget exceeded")),
      )
      running = false
    } else {
      match ctrl {
        CNext(ss, pc, env, tv) =>
          if pc >= ss.length() {
            ctrl = CValue(VUndefined)
          } else {
            stack.push(KSeq(ss, pc + 1, env, tv))
            ctrl = CExec(ss[pc], env, tv)
          }
        CExec(s, env, tv) => ctrl = gen_step_stmt(rt, s, env, tv, stack)
        CEval(e, env, tv) => ctrl = gen_step_expr(rt, e, env, tv, stack)
        CValue(v) =>
          match stack.pop() {
            Some(k) => ctrl = gen_apply_frame(rt, gid, k, v, stack)
            None => {
              gen_complete(rt, gid)
              // 27.7.5.1: an async function's result is the RAW body
              // completion value, not an IteratorResult object.
              out = if gen_is_async_frame(rt, gid) {
                Ok(VUndefined)
              } else {
                Ok(gen_iter_result(rt, VUndefined, true))
              }
              running = false
            }
          }
        CAwait(v) => {
          rt.gen_frames[gid] = stack
          set_prop(rt, gid, "_state", VStr("suspendedAwait"))
          set_prop(rt, gid, "_await_value", v)
          // 6.2.3.1: Await registers PromiseResolve + ONE reaction job.
          // An AsyncFunctionFrame is continued by af_resume's
          // "suspendedAwait" check; an AsyncGenerator frame has no such
          // driver, so attach here through the shared af_await_step.
          if gid >= 0 && gid < rt.objs.length() &&
            rt.objs[gid].kind == "AsyncGenerator" {
            af_await_step(rt, gid, v)
          }
          out = Ok(VUndefined)
          running = false
        }
        CYield(v) => {
          rt.gen_frames[gid] = stack
          set_prop(rt, gid, "_state", VStr("suspendedYield"))
          out = Ok(gen_iter_result(rt, v, false))
          running = false
        }
        CYieldStarValue(v) => {
          rt.gen_frames[gid] = stack
          set_prop(rt, gid, "_state", VStr("suspendedYield"))
          let ir = gen_iter_result(rt, v, false)
          set_prop(
            rt, obj_id_of(ir), char_of(0) + "agen_delegated", VBool(true),
          )
          out = Ok(ir)
          running = false
        }
        CYieldResult(r) => {
          rt.gen_frames[gid] = stack
          set_prop(rt, gid, "_state", VStr("suspendedYield"))
          out = Ok(r)
          running = false
        }
        CYieldStar(iv, rval) => {
          stack.push(KYieldStar(iv, VUndefined))
          ctrl = CValue(rval)
        }
        CReturn(v) =>
          match gen_unwind(rt, stack, "return", v, "") {
            Some(c) => ctrl = c
            None => {
              gen_complete(rt, gid)
              out = if gen_is_async_frame(rt, gid) {
                Ok(v)
              } else {
                Ok(gen_iter_result(rt, v, true))
              }
              running = false
            }
          }
        CThrow(v) =>
          match gen_unwind(rt, stack, "throw", v, "") {
            Some(c) => ctrl = c
            None => {
              gen_complete(rt, gid)
              out = Err(FThrow(v))
              running = false
            }
          }
        CBreak(t) =>
          match gen_unwind(rt, stack, "break", VUndefined, t) {
            Some(c) => ctrl = c
            None => {
              gen_complete(rt, gid)
              out = Ok(gen_iter_result(rt, VUndefined, true))
              running = false
            }
          }
        CContinue(t) =>
          match gen_unwind(rt, stack, "continue", VUndefined, t) {
            Some(c) => ctrl = c
            None => {
              gen_complete(rt, gid)
              out = Ok(gen_iter_result(rt, VUndefined, true))
              running = false
            }
          }
      }
    }
  }
  out
}
