///|
/// 15.6 Method Definitions / 15.7 Class Definitions — Static Semantics:
/// Early Errors for MethodDefinition, GeneratorMethod, AsyncMethod,
/// AsyncGeneratorMethod and ClassElement.
///
/// Normative wording verified against tc39/ecma262 `main` spec.html:
///  * UniqueFormalParameters: "It is a Syntax Error if the BoundNames of
///    |FormalParameters| contains any duplicate elements."
///  * MethodDefinition: "It is a Syntax Error if FunctionBodyContainsUseStrict
///    of |FunctionBody| is *true* and IsSimpleParameterList of
///    |UniqueFormalParameters| is *false*."
///  * GeneratorMethod / AsyncGeneratorMethod: params may not Contain
///    YieldExpression / AwaitExpression; those words are not identifiers in
///    GeneratorBody / AsyncGeneratorBody.
///  * ClassBody: duplicate "constructor", duplicate PrivateBoundIdentifiers.
///  * 12.2.6 PropertyDefinition: HasDirectSuper of MethodDefinition is EE.
///  * ClassElementName : PrivateIdentifier — #constructor is a Syntax Error.
///
/// The parser records MethodKind in the AST; THIS file is the only place
/// where method-level Early Errors are enforced.

///|
priv struct MethodForm {
  kind : MethodKind
  params : Array[Param]
  body : Array[Stmt]
  name : String
  is_static : Bool
  is_private : Bool
  is_accessor : Bool
  is_get : Bool
}

///|
priv struct EarlyCtx {
  forbid : Array[String]
  want_yield : Bool
  want_await : Bool
  want_super : Bool
  want_delete_private : Bool
}

///|
/// Expressions owned by a statement WITHOUT descending into nested
/// function/class bodies (those get their own EarlyCtx).
fn spec_stmts_exprs(stmts : Array[Stmt], out : Array[Expr]) -> Unit {
  let mut i = 0
  while i < stmts.length() {
    spec_stmt_exprs(stmts[i], out)
    i = i + 1
  }
}

///|
fn spec_stmt_exprs(s : Stmt, out : Array[Expr]) -> Unit {
  match s {
    SExpr(e) => out.push(e)
    SVar(_, decls) => {
      let mut i = 0
      while i < decls.length() {
        let (_, init) = decls[i]
        match init {
          Some(e) => out.push(e)
          None => ()
        }
        i = i + 1
      }
    }
    SBlock(body) => spec_stmts_exprs(body, out)
    SIf(c, t, f) => {
      out.push(c)
      spec_stmt_exprs(t, out)
      match f {
        Some(x) => spec_stmt_exprs(x, out)
        None => ()
      }
    }
    SWhile(c, b) => {
      out.push(c)
      spec_stmt_exprs(b, out)
    }
    SDoWhile(b, c) => {
      spec_stmt_exprs(b, out)
      out.push(c)
    }
    SFor(init, c, u, b) => {
      match init {
        Some(x) => spec_stmt_exprs(x, out)
        None => ()
      }
      match c {
        Some(x) => out.push(x)
        None => ()
      }
      match u {
        Some(x) => out.push(x)
        None => ()
      }
      spec_stmt_exprs(b, out)
    }
    SForIn(_, _, e, b, _) | SForAwaitOf(_, _, e, b) => {
      out.push(e)
      spec_stmt_exprs(b, out)
    }
    SForAwaitAssign(lhs, e, b) | SForInAssign(lhs, e, b, _) => {
      out.push(lhs)
      out.push(e)
      spec_stmt_exprs(b, out)
    }
    SReturn(e) =>
      match e {
        Some(x) => out.push(x)
        None => ()
      }
    SThrow(e) => out.push(e)
    SWith(e, b) => {
      out.push(e)
      spec_stmt_exprs(b, out)
    }
    STry(body, catch_cl, finally_cl) => {
      spec_stmts_exprs(body, out)
      match catch_cl {
        Some((_, cb)) => spec_stmts_exprs(cb, out)
        None => ()
      }
      match finally_cl {
        Some(fb) => spec_stmts_exprs(fb, out)
        None => ()
      }
    }
    SSwitch(e, cases) => {
      out.push(e)
      let mut i = 0
      while i < cases.length() {
        let (ce, stmts) = cases[i]
        match ce {
          Some(x) => out.push(x)
          None => ()
        }
        spec_stmts_exprs(stmts, out)
        i = i + 1
      }
    }
    SLabel(_, b) => spec_stmt_exprs(b, out)
    SFunc(_, _, _, _, _) => ()
    SClass(_, _, _) => ()
    SBreak(_) | SContinue(_) | SEmpty | SDebugger | SUsing(_, _) => ()
  }
}

///|
fn spec_expr_private_key(e : Expr) -> Bool {
  match e {
    EMember(_, k) => k.length() > 0 && k[0].to_int() == 35
    EOptMember(_, k) => k.length() > 0 && k[0].to_int() == 35
    _ => {
      let cs = spec_expr_children(e)
      let mut i = 0
      while i < cs.length() {
        if spec_expr_private_key(cs[i]) {
          return true
        }
        i = i + 1
      }
      false
    }
  }
}

///|

///|
/// 12.2.6 / 15.7 HasDirectSuper is defined over |SuperCall| ONLY:
/// `super()` is a SuperCall; `super.x`, `super[x]`, `delete super.x` and
/// `super.method()` are |SuperProperty| and remain legal in a method (the
/// object literal / class supplies the home object). R2's first pass treated
/// ANY `EIdent("super")` as a violation and wrongly rejected 10 real test262
/// cases (super-property-method.js, prop-expr-*-unresolvable.js,
/// in-static-setter.js).
fn spec_is_super_call(e : Expr) -> Bool {
  match e {
    ECall(callee, _, _) =>
      match callee {
        EIdent(n) => n == "super"
        _ => false
      }
    _ => false
  }
}

///|
fn spec_expr_violation(e : Expr, ctx : EarlyCtx) -> Bool {
  if ctx.want_super && spec_is_super_call(e) {
    return true
  }
  match e {
    EIdent(n) => array_has(ctx.forbid, n)
    // `want_yield` / `want_await` say the enclosing body IS a
    // GeneratorBody / AsyncFunctionBody, so the corresponding expression is
    // LEGAL there and ILLEGAL everywhere else. The old code returned
    // `ctx.want_yield` / `ctx.want_await` directly, i.e. it rejected every
    // `await` inside an async method and accepted them in plain methods --
    // exactly backwards. `forbid` still rejects the *identifier* spellings.
    EYield(_) => ctx.want_yield == false
    EYieldStar(_) => ctx.want_yield == false
    EAwait(_) => ctx.want_await == false
    EUnary(op, x) =>
      if op == "delete" && ctx.want_delete_private && spec_expr_private_key(x) {
        true
      } else {
        spec_expr_violation(x, ctx)
      }
    _ => {
      let cs = spec_expr_children(e)
      let mut i = 0
      while i < cs.length() {
        if spec_expr_violation(cs[i], ctx) {
          return true
        }
        i = i + 1
      }
      false
    }
  }
}

///|
fn spec_pat_has_forbidden(pat : Pat, forbid : Array[String]) -> Bool {
  let ns : Array[String] = []
  spec_pat_names(pat, ns)
  let mut i = 0
  while i < ns.length() {
    if array_has(forbid, ns[i]) {
      return true
    }
    i = i + 1
  }
  false
}

///|
fn spec_body_violation(body : Array[Stmt], ctx : EarlyCtx) -> Bool {
  let exprs : Array[Expr] = []
  spec_stmts_exprs(body, exprs)
  let mut i = 0
  while i < exprs.length() {
    if spec_expr_violation(exprs[i], ctx) {
      return true
    }
    i = i + 1
  }
  let mut j = 0
  while j < body.length() {
    match body[j] {
      SVar(_, decls) => {
        let mut k = 0
        while k < decls.length() {
          let (pat, _) = decls[k]
          if spec_pat_has_forbidden(pat, ctx.forbid) {
            return true
          }
          k = k + 1
        }
      }
      STry(_, catch_cl, _) =>
        match catch_cl {
          Some((pat, _)) =>
            if spec_pat_has_forbidden(pat, ctx.forbid) {
              return true
            }
          None => ()
        }
      _ => ()
    }
    j = j + 1
  }
  false
}

///|
fn spec_params_simple(params : Array[Param]) -> Bool {
  let mut i = 0
  while i < params.length() {
    match params[i] {
      PSimple(_) => ()
      _ => return false
    }
    i = i + 1
  }
  true
}

///|

///|
/// 15.6 / 15.8 Early Error: `It is a Syntax Error if FormalParameters
/// Contains YieldExpression is true` (GeneratorMethod) / `Contains
/// AwaitExpression` (AsyncMethod, AsyncArrowFunction). R5 made EYield legal
/// in a generator BODY, but it is still forbidden in the parameter defaults.
/// `spec_expr_violation` cannot express this because its `want_*` flags mean
/// "the expression is legal in this body", so this walk is parameter-scoped.
fn spec_param_expr_has_forbidden_expr(
  e : Expr,
  want_yield : Bool,
  want_await : Bool,
) -> Bool {
  match e {
    EYield(_) => want_yield
    EYieldStar(_) => want_yield
    EAwait(_) => want_await
    _ => {
      let cs = spec_expr_children(e)
      let mut i = 0
      while i < cs.length() {
        if spec_param_expr_has_forbidden_expr(cs[i], want_yield, want_await) {
          return true
        }
        i = i + 1
      }
      false
    }
  }
}

///|
fn spec_params_violation(params : Array[Param], ctx : EarlyCtx) -> Bool {
  let mut i = 0
  while i < params.length() {
    match params[i] {
      PDefault(n, d) =>
        if array_has(ctx.forbid, n) ||
          spec_expr_violation(d, ctx) ||
          spec_param_expr_has_forbidden_expr(d, ctx.want_yield, ctx.want_await) {
          return true
        }
      PPatternDefault(_, d) =>
        if spec_expr_violation(d, ctx) ||
          spec_param_expr_has_forbidden_expr(d, ctx.want_yield, ctx.want_await) {
          return true
        }
      _ => ()
    }
    i = i + 1
  }
  false
}

///|
pub fn spec_body_has_use_strict(body : Array[Stmt]) -> Bool {
  // 11.2.1 Directive Prologue = the LONGEST leading sequence of
  // ExpressionStatement(StringLiteral). A stray "use strict" later in the
  // body is an ordinary expression, not a directive.
  let mut i = 0
  while i < body.length() {
    match body[i] {
      SExpr(ELit(LStr(s))) => if s == "use strict" { return true }
      _ => return false
    }
    i = i + 1
  }
  false
}

///|
/// 15.x FunctionDeclaration / FunctionExpression / GeneratorDeclaration /
/// GeneratorExpression / AsyncFunction / AsyncGenerator / ArrowFunction all
/// carry: "It is a Syntax Error if FunctionBodyContainsUseStrict of
/// |FunctionBody| is true and IsSimpleParameterList of |FormalParameters|
/// is false." R2 implemented this only for methods, leaving 40
/// `*-destructuring-param-strict-body.js` negative-parse cases accepted at
/// parse time (they then threw at runtime via $DONOTEVALUATE).
pub fn spec_check_strict_directive(
  params : Array[Param],
  body : Array[Stmt],
) -> Result[Unit, String] {
  if spec_body_has_use_strict(body) && spec_params_simple(params) == false {
    return Err("SyntaxError: illegal 'use strict' with non-simple parameters")
  }
  // 15.x Early Errors: when FunctionBodyContainsStrict is true,
  // BoundNames(FormalParameters) must not contain "eval" or "arguments"
  // (setter-param-eval-strict-inside.js / -arguments-strict-inside.js).
  if spec_body_has_use_strict(body) {
    let pn : Array[String] = []
    spec_param_names(params, pn)
    let mut qi = 0
    while qi < pn.length() {
      if pn[qi] == "eval" || pn[qi] == "arguments" {
        return Err("SyntaxError: strict formal parameter name")
      }
      qi = qi + 1
    }
  }
  Ok(())
}

///|
fn spec_class_key_name(k : ClassKey) -> String {
  match k {
    CKName(n) => n
    CKComputed(_) => ""
  }
}

///|
fn spec_class_key_is_private(k : ClassKey) -> Bool {
  match k {
    CKName(n) => n.length() > 0 && n[0].to_int() == 35
    CKComputed(_) => false
  }
}

///|
fn spec_class_forms(elems : Array[ClassElem]) -> Array[MethodForm] {
  let out : Array[MethodForm] = []
  let mut i = 0
  while i < elems.length() {
    match elems[i] {
      CEMethod(k, params, body, st, kind) =>
        out.push({
          kind,
          params,
          body,
          name: spec_class_key_name(k),
          is_static: st,
          is_private: spec_class_key_is_private(k),
          is_accessor: false,
          is_get: false,
        })
      CEAccessor(k, is_get, params, body, st) =>
        out.push({
          kind: MKPlain,
          params,
          body,
          name: spec_class_key_name(k),
          is_static: st,
          is_private: spec_class_key_is_private(k),
          is_accessor: true,
          is_get,
        })
      _ => ()
    }
    i = i + 1
  }
  out
}

///|
fn spec_object_forms(props : Array[Prop]) -> Array[MethodForm] {
  let out : Array[MethodForm] = []
  let mut i = 0
  while i < props.length() {
    match props[i] {
      PropMethod(k, params, body, kind) =>
        out.push({
          kind,
          params,
          body,
          name: k,
          is_static: false,
          is_private: false,
          is_accessor: false,
          is_get: false,
        })
      PropAccessor(k, is_get, params, body) =>
        out.push({
          kind: MKPlain,
          params,
          body,
          name: k,
          is_static: false,
          is_private: false,
          is_accessor: true,
          is_get,
        })
      _ => ()
    }
    i = i + 1
  }
  out
}

///|
fn spec_check_one_form(f : MethodForm, is_class : Bool) -> Result[Unit, String] {
  let gen = match f.kind {
    MKGenerator => true
    MKAsyncGenerator => true
    _ => false
  }
  let async_kind = match f.kind {
    MKAsync => true
    MKAsyncGenerator => true
    _ => false
  }
  let special = match f.kind {
    MKPlain => false
    _ => true
  }
  // 15.6: in an AsyncGeneratorBody BOTH `yield` and `await` are reserved;
  // GeneratorBody reserves `yield`, AsyncFunctionBody reserves `await`.
  let forbid : Array[String] = []
  if gen {
    forbid.push("yield")
  }
  if async_kind {
    forbid.push("await")
  }
  let ctx : EarlyCtx = {
    forbid,
    want_yield: gen,
    want_await: async_kind,
    // 12.2.6 / 15.7 HasDirectSuper: only a non-static `constructor` may
    // contain a SuperCall; every other method/accessor body is an EE.
    want_super: f.name != "constructor" || f.is_static,
    want_delete_private: false,
  }
  if spec_body_violation(f.body, ctx) {
    return Err("SyntaxError: invalid yield/await/super in method body")
  }
  if spec_params_violation(f.params, ctx) {
    return Err("SyntaxError: yield/await/super in formal parameters")
  }
  // 15.6: BoundNames(UniqueFormalParameters) vs LexicallyDeclaredNames of
  // the FunctionBody — `*foo(a) { let a = 3; }` is an Early Error.
  let pnames : Array[String] = []
  spec_param_names(f.params, pnames)
  // 15.6: a formal parameter BindingIdentifier may not be `yield` /
  // `await` in the corresponding generator / async body.
  let mut fi = 0
  while fi < pnames.length() {
    if array_has(ctx.forbid, pnames[fi]) {
      return Err("SyntaxError: reserved word in formal parameters")
    }
    fi = fi + 1
  }
  let _ = match spec_check_bound_vs_lexical(pnames, f.body, false) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  if spec_body_has_use_strict(f.body) && spec_params_simple(f.params) == false {
    return Err("SyntaxError: illegal 'use strict' with non-simple parameters")
  }
  // 15.6: FunctionBodyContainsStrict forbids eval/arguments in
  // BoundNames(UniqueFormalParameters) for methods and accessors too.
  if spec_body_has_use_strict(f.body) {
    let mut qi = 0
    while qi < pnames.length() {
      if pnames[qi] == "eval" || pnames[qi] == "arguments" {
        return Err("SyntaxError: strict formal parameter name")
      }
      qi = qi + 1
    }
  }
  if is_class {
    // 15.7 SpecialMethod: constructor may not be a generator / async /
    // async-generator / getter / setter.
    if f.name == "constructor" &&
      f.is_static == false &&
      (special || f.is_accessor) {
      return Err("SyntaxError: constructor cannot be a special method")
    }
    if f.is_static && f.name == "prototype" {
      return Err("SyntaxError: static method may not be named 'prototype'")
    }
    if f.name == "#constructor" {
      return Err("SyntaxError: #constructor is not a valid private name")
    }
  }
  Ok(())
}

///|
fn spec_check_class_body(
  elems : Array[ClassElem],
  forms : Array[MethodForm],
) -> Result[Unit, String] {
  let mut ctors = 0
  let mut i = 0
  while i < forms.length() {
    let f = forms[i]
    if f.name == "constructor" && f.is_static == false && f.is_accessor == false {
      ctors = ctors + 1
    }
    let _ = match spec_check_one_form(f, true) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    i = i + 1
  }
  if ctors > 1 {
    return Err("SyntaxError: duplicate constructor")
  }
  // PrivateBoundIdentifiers over ALL class elements, including plain fields.
  // tc39/ecma262 ClassBody Early Errors allow one getter + one setter of the
  // same private name (both static or both non-static) and nothing else.
  let pnames : Array[String] = []
  let pkinds : Array[String] = []
  let pstatic : Array[Bool] = []
  let mut q = 0
  while q < forms.length() {
    let f = forms[q]
    if f.is_private {
      pnames.push(f.name)
      pkinds.push(
        if f.is_accessor {
          if f.is_get {
            "get"
          } else {
            "set"
          }
        } else {
          "other"
        },
      )
      pstatic.push(f.is_static)
    }
    q = q + 1
  }
  let mut j = 0
  while j < elems.length() {
    match elems[j] {
      CEField(key, _, st) =>
        if spec_class_key_is_private(key) {
          pnames.push(spec_class_key_name(key))
          pkinds.push("other")
          pstatic.push(st)
        }
      _ => ()
    }
    j = j + 1
  }
  let mut a = 0
  while a < pnames.length() {
    let mut b = a + 1
    while b < pnames.length() {
      if pnames[a] == pnames[b] {
        let pair = (pkinds[a] == "get" && pkinds[b] == "set") ||
          (pkinds[a] == "set" && pkinds[b] == "get")
        if pair == false || pstatic[a] != pstatic[b] {
          return Err("SyntaxError: duplicate private name " + pnames[a])
        }
      }
      b = b + 1
    }
    a = a + 1
  }
  // 15.7 field initializer: `delete this.#x` is an Early Error.
  let mut m = 0
  while m < elems.length() {
    match elems[m] {
      CEField(_, Some(init), _) =>
        if spec_expr_violation(init, {
            forbid: [],
            want_yield: false,
            want_await: false,
            want_super: false,
            want_delete_private: true,
          }) {
          return Err("SyntaxError: delete of a private member expression")
        }
      _ => ()
    }
    m = m + 1
  }
  Ok(())
}

///|
/// Called once per EObject / EClass node from spec_check_expr.
pub fn spec_check_method_forms(e : Expr) -> Result[Unit, String] {
  match e {
    EObject(props) => {
      // 12.2.6: PrivateBoundIdentifiers of a MethodDefinition inside an
      // ObjectLiteral must be empty. `* #m() {}` in an object literal is a
      // parse-phase SyntaxError.
      let mut pi = 0
      while pi < props.length() {
        let nm = match props[pi] {
          PropMethod(k, _, _, _) => k
          PropAccessor(k, _, _, _) => k
          PropKV(k, _) => k
          _ => ""
        }
        if nm.length() > 0 && nm[0].to_int() == 35 {
          return Err("SyntaxError: private name in object literal")
        }
        pi = pi + 1
      }
      let forms = spec_object_forms(props)
      let mut i = 0
      while i < forms.length() {
        let _ = match spec_check_one_form(forms[i], false) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        i = i + 1
      }
      Ok(())
    }
    EClass(_, super_e, elems) => {
      // prod-ClassElement / ClassTail Early Errors: when ClassHeritage is
      // absent, it is a Syntax Error if ConstructorMethod's body Contains
      // SuperCall. A derived class keeps super() legal, so only the
      // no-heritage case is checked here.
      match super_e {
        None => {
          let forms = spec_class_forms(elems)
          let mut ci = 0
          while ci < forms.length() {
            let f = forms[ci]
            if f.name == "constructor" &&
              f.is_static == false &&
              f.is_accessor == false &&
              spec_eval_script_pred(f.body, 1) {
              return Err("SyntaxError: super() in constructor of base class")
            }
            ci = ci + 1
          }
        }
        Some(_) => ()
      }
      let mut si = 0
      while si < elems.length() {
        match elems[si] {
          CEStaticBlock(body) =>
            if spec_eval_script_pred(body, 1) {
              return Err("SyntaxError: super() in static initialization block")
            }
          _ => ()
        }
        si = si + 1
      }
      let forms = spec_class_forms(elems)
      spec_check_class_body(elems, forms)
    }
    _ => Ok(())
  }
}
