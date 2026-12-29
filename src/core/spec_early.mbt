///|
/// R5b Early Errors for the async / generator / private-name grammar family.
/// Widening `yield *`, AsyncArrowFunction and `MemberExpression .
/// PrivateIdentifier` in R5 made ~500 negative-parse templates reachable,
/// so this module implements the static semantics that MUST accompany the
/// syntax. Normative source: tc39/ecma262 main spec.html
///   - 15.5 / 15.6 YieldExpression & GeneratorBody Early Errors
///   - 15.7 ClassElementName / PrivateIdentifier & delete Early Errors
///   - 15.8 AsyncArrowFunction Early Errors
///   - 13.5.3 `delete` UnaryExpression, 13.3.7 MemberExpression
///   - AllPrivateIdentifiersValid (16.2.1.11 / 20.2.1.1)
/// One entry point (`spec_check_async_private_ee`) is called from
/// `spec_check_expr` for every expression, so parser lookahead stays clean.

///|
fn spec_ee_children(e : Expr) -> Array[Expr] {
  spec_expr_children(e)
}

///|
fn spec_ee_mentions_private(e : Expr) -> Bool {
  match e {
    EMember(_, k) => k.length() > 0 && k[0].to_int() == 35
    EOptMember(_, k) => k.length() > 0 && k[0].to_int() == 35
    EIdent(k) => k.length() > 0 && k[0].to_int() == 35
    _ => {
      let cs = spec_ee_children(e)
      let mut i = 0
      while i < cs.length() {
        if spec_ee_mentions_private(cs[i]) {
          return true
        }
        i = i + 1
      }
      false
    }
  }
}

///|
/// 15.7 Early Error: `delete` applied to a private member reference is a
/// SyntaxError (also when the reference is wrapped in a call / parens).
fn spec_ee_delete_private(e : Expr) -> Bool {
  match e {
    EUnary(op, x) => op == "delete" && spec_ee_mentions_private(x)
    _ => false
  }
}

///|
/// YieldExpression is an AssignmentExpression, not a UnaryExpression.
/// `void yield`, `typeof yield`, `delete yield`, `++yield` have no grammar
/// production; before R5b the parser built EYield(None) inside EUnary and
/// the negative-parse templates reached $DONOTEVALUATE().
fn spec_ee_yield_as_unary_operand(e : Expr) -> Bool {
  match e {
    EUnary(_, x) =>
      match x {
        EYield(_) => true
        EYieldStar(_) => true
        // `void yield` / `typeof yield` etc. are still Syntax Errors in
        // the templates: `yield` is an AssignmentExpression, never a
        // UnaryExpression operand. When [Yield] is absent the parser now
        // emits EIdent("yield"), so cover that spelling too.
        EIdent(n) => n == "yield"
        _ => false
      }
    EUpdate(_, x, _) =>
      match x {
        EYield(_) => true
        EYieldStar(_) => true
        _ => false
      }
    _ => false
  }
}

///|
fn spec_ee_has_ident(e : Expr, name : String) -> Bool {
  match e {
    EIdent(n) => n == name
    _ => {
      let cs = spec_ee_children(e)
      let mut i = 0
      while i < cs.length() {
        if spec_ee_has_ident(cs[i], name) {
          return true
        }
        i = i + 1
      }
      false
    }
  }
}

///|
fn spec_ee_pattern_names(stmts : Array[Stmt], out : Array[String]) -> Unit {
  let mut i = 0
  while i < stmts.length() {
    match stmts[i] {
      SVar(_, decls) => {
        let mut k = 0
        while k < decls.length() {
          let (pat, _) = decls[k]
          spec_pat_names(pat, out)
          k = k + 1
        }
      }
      _ => ()
    }
    i = i + 1
  }
}

///|
/// Walk the ENTIRE subtree of an async arrow: expressions, nested function
/// bodies, parameter / declaration binding names. spec_check_expr recurses
/// without an async context, so the forbid check must be rooted here.
fn spec_ee_param_default_exprs(params : Array[Param]) -> Array[Expr] {
  let out : Array[Expr] = []
  let mut i = 0
  while i < params.length() {
    match params[i] {
      PDefault(_, d) => out.push(d)
      PPatternDefault(_, d) => out.push(d)
      _ => ()
    }
    i = i + 1
  }
  out
}

///|
fn spec_ee_param_names(params : Array[Param]) -> Array[String] {
  let out : Array[String] = []
  spec_param_names(params, out)
  out
}

///|
fn spec_ee_subtree_has_await(e : Expr, forbid_await_expr : Bool) -> Bool {
  if spec_ee_has_ident(e, "await") {
    return true
  }
  // Inside FORMAL PARAMETERS `await` is also illegal as an AwaitExpression
  // (`async(a = await/r/g) => {}`); inside the BODY `await 1` is legal.
  if forbid_await_expr {
    match e {
      EAwait(_) => return true
      _ => ()
    }
  }
  // Formal parameter names and their default expressions are NOT part of
  // spec_expr_children(EArrow/EFunc); walk them explicitly so nested
  // `(await) => {}` / `async(a = (await) => {}) => {}` are caught.
  match e {
    EArrow(params, _, _) | EFunc(_, params, _, _, _) => {
      let mut k = 0
      while k < spec_ee_param_names(params).length() {
        if spec_ee_param_names(params)[k] == "await" {
          return true
        }
        k = k + 1
      }
      let pds = spec_ee_param_default_exprs(params)
      let mut q = 0
      while q < pds.length() {
        if spec_ee_subtree_has_await(pds[q], true) {
          return true
        }
        q = q + 1
      }
    }
    _ => ()
  }
  let cs = spec_ee_children(e)
  let mut i = 0
  while i < cs.length() {
    if spec_ee_subtree_has_await(cs[i], forbid_await_expr) {
      return true
    }
    i = i + 1
  }
  let bodies = spec_expr_bodies(e)
  let mut j = 0
  while j < bodies.length() {
    let names : Array[String] = []
    spec_ee_pattern_names(bodies[j], names)
    let mut k = 0
    while k < names.length() {
      if names[k] == "await" {
        return true
      }
      k = k + 1
    }
    let exprs : Array[Expr] = []
    spec_stmts_exprs(bodies[j], exprs)
    let mut q = 0
    while q < exprs.length() {
      if spec_ee_subtree_has_await(exprs[q], false) {
        return true
      }
      q = q + 1
    }
    j = j + 1
  }
  false
}

///|
/// 15.8 AsyncArrowFunction: `await` is the AwaitExpression terminal inside
/// the body and formal-parameter default expressions, never a
/// BindingIdentifier / IdentifierReference. The lexer decodes `\u0061wait`
/// into "await", so one check covers escaped and unescaped templates.
fn spec_ee_async_arrow_await(e : Expr) -> Bool {
  match e {
    EArrow(params, _, is_async) =>
      if is_async {
        let pn : Array[String] = []
        spec_param_names(params, pn)
        let mut i = 0
        while i < pn.length() {
          if pn[i] == "await" {
            return true
          }
          i = i + 1
        }
        // Also inspect nested Param defaults' own parameter names.
        let mut j = 0
        while j < params.length() {
          match params[j] {
            PDefault(_, d) =>
              if spec_ee_subtree_has_await(d, true) {
                return true
              }
            PPatternDefault(_, d) =>
              if spec_ee_subtree_has_await(d, true) {
                return true
              }
            _ => ()
          }
          j = j + 1
        }
        spec_ee_subtree_has_await(e, false)
      } else {
        false
      }
    _ => false
  }
}

///|
fn spec_ee_is_super_ref(e : Expr) -> Bool {
  match e {
    EMember(base, _) =>
      match base {
        EIdent(n) => n == "super"
        _ => false
      }
    EIndex(base, _) =>
      match base {
        EIdent(n) => n == "super"
        _ => false
      }
    _ => spec_is_super_call(e)
  }
}

///|
fn spec_ee_subtree_has_super_call(e : Expr) -> Bool {
  if spec_ee_is_super_ref(e) {
    return true
  }
  match e {
    EArrow(params, _, _) | EFunc(_, params, _, _, _) => {
      let pds = spec_ee_param_default_exprs(params)
      let mut k = 0
      while k < pds.length() {
        if spec_ee_subtree_has_super_call(pds[k]) {
          return true
        }
        k = k + 1
      }
    }
    _ => ()
  }
  let cs = spec_ee_children(e)
  let mut i = 0
  while i < cs.length() {
    if spec_ee_subtree_has_super_call(cs[i]) {
      return true
    }
    i = i + 1
  }
  let bodies = spec_expr_bodies(e)
  let mut j = 0
  while j < bodies.length() {
    let exprs : Array[Expr] = []
    spec_stmts_exprs(bodies[j], exprs)
    let mut q = 0
    while q < exprs.length() {
      if spec_ee_subtree_has_super_call(exprs[q]) {
        return true
      }
      q = q + 1
    }
    j = j + 1
  }
  false
}

///|
/// 15.7 AllPrivateIdentifiersValid: a PrivateIdentifier reference must be
/// in the private environment of a class that declares it. `(() => {})().#x`,
/// `obj().#x`, `[].#x`, `{}.#x`, `new C().#x` have a Call / Array / Object /
/// New / Arrow / Function expression as base and no enclosing private name
/// declaration; test262's `invalid-names-*` /
/// `grammar-private-environment-*` / `field-init-*` templates are all
/// parse-phase SyntaxErrors. `this.#x` and `id.#x` (another instance of the
/// same class) stay legal.
fn spec_ee_private_bad_base(base : Expr) -> Bool {
  match base {
    EThis => false
    EIdent(_) => false
    EMember(_, _) => false
    EIndex(_, _) => false
    EOptMember(_, _) => false
    EOptIndex(_, _) => false
    _ => true
  }
}

///|
fn spec_ee_private_out_of_scope(e : Expr) -> Bool {
  // The base-shape heuristic applies ONLY when #k is not in the private
  // environment. AllPrivateIdentifiersValid is defined by the *lexical*
  // private environment; once #k is declared by an enclosing class, any
  // MemberExpression base is legal (`(() => this)().#m`,
  // prod-private-async-generator.js). Negative templates use an undeclared
  // #x, which the environment check above already rejects.
  match e {
    EMember(base, k) =>
      k.length() > 0 &&
      k[0].to_int() == 35 &&
      spec_ee_private_in_environment(k) == false &&
      spec_ee_private_bad_base(base)
    EOptMember(base, k) =>
      k.length() > 0 &&
      k[0].to_int() == 35 &&
      spec_ee_private_in_environment(k) == false &&
      spec_ee_private_bad_base(base)
    _ => false
  }
}

///|
/// A `#k` reference is legal only when the innermost class frame actually
/// declares k. This subsumes AllPrivateIdentifiersValid for both static
/// class bodies and dynamic eval / Function constructor sources (whose
/// stack is empty). The class-heritage expression is checked by the
/// spec_check_expr wrapper with an explicitly empty frame.
fn spec_ee_private_in_environment(k : String) -> Bool {
  if k.length() == 0 || k[0].to_int() != 35 {
    return true
  }
  if spec_private_stack.length() == 0 {
    return false
  }
  // Private names are lexically inherited: a nested class body may reference
  // an OUTER class's private name (test262 private-*-on-nested-class.js).
  // Any frame on the stack declaring k makes the reference valid.
  let mut i = 0
  while i < spec_private_stack.length() {
    if array_has(spec_private_stack[i], k) {
      return true
    }
    i = i + 1
  }
  false
}

///|
/// Single entry point called from spec_check_expr for every expression.
fn spec_check_async_private_ee(e : Expr) -> Result[Unit, String] {
  match e {
    // 13.10.1 / 16.2.1.11 AllPrivateIdentifiersValid: a bare
    // PrivateIdentifier is only legal as the LHS of `#x in y`, a position
    // spec_check_expr_inner consumes without recursing into. Every other
    // EIdent("#x") is an Early Error (expressions/in/*-invalid-*.js).
    EIdent(k) =>
      if k.length() > 0 && k[0].to_int() == 35 {
        return Err(
          "SyntaxError: private identifier outside a private-in expression",
        )
      }
    EMember(_, k) =>
      if spec_ee_private_in_environment(k) == false {
        return Err(
          "SyntaxError: private name reference outside a private environment",
        )
      }
    EOptMember(_, k) =>
      if spec_ee_private_in_environment(k) == false {
        return Err(
          "SyntaxError: private name reference outside a private environment",
        )
      }
    _ => ()
  }
  if spec_ee_delete_private(e) {
    return Err("SyntaxError: delete of a private member expression")
  }
  if spec_ee_yield_as_unary_operand(e) {
    return Err(
      "SyntaxError: YieldExpression is not a valid UnaryExpression operand",
    )
  }
  if spec_ee_async_arrow_await(e) {
    return Err(
      "SyntaxError: await may not be used as an identifier in an async arrow",
    )
  }
  if spec_ee_private_out_of_scope(e) {
    return Err(
      "SyntaxError: private name reference outside a private environment",
    )
  }
  if spec_ee_yield_as_arith_operand(e) {
    return Err("SyntaxError: YieldExpression is not a valid arithmetic operand")
  }
  if spec_ee_arrow_empty_object_target(e) {
    return Err("SyntaxError: invalid assignment target in arrow ExpressionBody")
  }
  // 15.8 AsyncArrowFunction: a SuperCall has no grammar production inside
  // an arrow body (arrows have no [[HomeObject]]).
  match e {
    EArrow(_, _, true) =>
      if spec_ee_subtree_has_super_call(e) {
        return Err(
          "SyntaxError: super call is not allowed in an async arrow function",
        )
      }
    _ => ()
  }
  Ok(())
}

///|
/// 15.5: YieldExpression is an AssignmentExpression, never a
/// UnaryExpression / AdditiveExpression operand. `yield 3 + yield 4` is a
/// SyntaxError; `yield (yield 1)` is legal and is NOT matched here because
/// its operand is a YieldExpression, not an arithmetic node's child.
fn spec_ee_yield_as_arith_operand(e : Expr) -> Bool {
  // 15.5: `yield` binds weakly. `yield 3 + yield 4` parses as
  // EYield(EBinary("+", 3, EYield(4))) and is a Syntax Error, while
  // `(yield 3) + (yield 4)` is EBinary(EYield(3), EYield(4)) with NO
  // enclosing YieldExpression and is legal. Inspect the operand of the
  // YieldExpression rather than the arithmetic node itself: the AST drops
  // parentheses, so only the enclosing EYield distinguishes the two.
  match e {
    EYield(x) =>
      match x {
        Some(v) => spec_ee_yield_in_arith_operand(v)
        None => false
      }
    EYieldStar(x) => spec_ee_yield_in_arith_operand(x)
    _ => false
  }
}

///|
fn spec_ee_yield_in_arith_operand(x : Expr) -> Bool {
  match x {
    EBinary(_, a, b) => spec_ee_has_yield(a) || spec_ee_has_yield(b)
    _ => {
      let cs = spec_ee_children(x)
      let mut i = 0
      while i < cs.length() {
        if spec_ee_yield_in_arith_operand(cs[i]) {
          return true
        }
        i = i + 1
      }
      false
    }
  }
}

///|
fn spec_ee_has_yield(e : Expr) -> Bool {
  match e {
    EYield(_) => true
    EYieldStar(_) => true
    _ => {
      let cs = spec_ee_children(e)
      let mut i = 0
      while i < cs.length() {
        if spec_ee_has_yield(cs[i]) {
          return true
        }
        i = i + 1
      }
      false
    }
  }
}

///|
/// Only a TOP-LEVEL `in` binary is invalid in a for initializer. `in` inside
/// a computed class key or a conditional branch
/// (`for (C = class { get ['x' in o]() {} }; ; )`) is perfectly legal.
fn spec_ee_for_init_bad(e : Expr) -> Bool {
  match e {
    EBinary(op, _, _) if op == "in" => true
    _ => spec_ee_has_yield(e)
  }
}

///|
/// 8.6.4: `async () => ({}) = 1` — the parenthesised empty ObjectLiteral
/// is a PrimaryExpression with an invalid AssignmentTargetType. The bare
/// `{} = vals` used by obj-empty-* is a valid ObjectAssignmentPattern and
/// is NOT matched here (it is not an arrow ExpressionBody).
fn spec_ee_arrow_empty_object_target(e : Expr) -> Bool {
  match e {
    EArrow(_, ABExpr(body), _) =>
      match body {
        EAssign(_, left, _) =>
          match left {
            EObject(props) => props.length() == 0
            _ => false
          }
        _ => false
      }
    _ => false
  }
}

///|
/// 14.6.1: the init of a plain `for` is `Expression[~In]` and cannot be a
/// YieldExpression (`for (yield * '' in {}; ; ) ;` in a generator body is a
/// SyntaxError). Called from spec_check_stmt's SFor arm.
fn spec_check_for_init_ee(e : Expr) -> Result[Unit, String] {
  if spec_ee_for_init_bad(e) {
    return Err(
      "SyntaxError: invalid for-loop initializer (in / YieldExpression)",
    )
  }
  Ok(())
}

///|
/// 15.7 Static Semantics: ContainsArguments.
///
/// `IdentifierReference : arguments` is true. A FunctionExpression /
/// FunctionDeclaration / method body creates its own `arguments` binding,
/// so Contains does NOT descend into it. An ArrowFunction has lexical
/// `arguments`, so its body IS part of the enclosing Contains walk.
/// ClassHeritage and computed ClassElementNames are expressions in the
/// enclosing scope and therefore descend normally.
fn spec_ee_contains_arguments(e : Expr) -> Bool {
  match e {
    EIdent(n) => n == "arguments"
    EFunc(_, _, _, _, _) => false
    EArrow(_, body, _) =>
      match body {
        ABExpr(x) => spec_ee_contains_arguments(x)
        ABBlock(stmts) => spec_ee_contains_arguments_stmts(stmts)
      }
    _ => {
      let cs = spec_ee_children(e)
      let mut i = 0
      while i < cs.length() {
        if spec_ee_contains_arguments(cs[i]) {
          return true
        }
        i = i + 1
      }
      false
    }
  }
}

///|
/// Contains over a FunctionBody / ConciseBody statement list. Only
/// expressions can contain IdentifierReferences; declarations' names are
/// BindingIdentifiers, not references.
fn spec_ee_contains_arguments_stmts(stmts : Array[Stmt]) -> Bool {
  let out : Array[Expr] = []
  spec_stmts_exprs(stmts, out)
  let mut i = 0
  while i < out.length() {
    if spec_ee_contains_arguments(out[i]) {
      return true
    }
    i = i + 1
  }
  false
}

///|
/// 16.2.1.7 / 16.2.1.9 / 16.2.1.10 / 16.2.1.11: Additional Early Error
/// Rules for Eval. These are applied to the parsed Script of an eval call,
/// NOT to the surrounding source (which already went through the ordinary
/// static semantics). `super.x` / `super["x"]` are EMember/EIndex whose
/// object is the `super` identifier; `super()` is ECall(EIdent("super")).
fn spec_eval_has_super_property(e : Expr) -> Bool {
  match e {
    // 16.1.1 / 14.2.3 Contains: a ClassBody is a NEW context for
    // SuperProperty, so Script-level `Contains` must not descend into
    // field initializers. A field initializer's arrow function may
    // legitimately use `super.prop` (super-access-from-arrow-func-on-
    // field.js); the ClassBody's own Early Errors are checked separately
    // by spec_check_field_definition_ee / spec_check_one_form.
    EClass(_, _, _) => false
    EMember(EIdent(n), _) if n == "super" => true
    EIndex(EIdent(n), _) if n == "super" => true
    EOptMember(EIdent(n), _) if n == "super" => true
    EOptIndex(EIdent(n), _) if n == "super" => true
    EFunc(_, _, _, _, _) => false
    // 14.2.3 Contains: ArrowFunction DOES descend into its ConciseBody
    // for super/new.target/this, unlike ordinary function bodies. A
    // block-bodied arrow in global code therefore makes
    // `StatementList Contains SuperProperty` true
    // (global-code/super-prop-arrow.js).
    EArrow(_, ABBlock(b), _) => {
      let es : Array[Expr] = []
      spec_stmts_exprs(b, es)
      let mut k = 0
      while k < es.length() {
        if spec_eval_has_super_property(es[k]) {
          return true
        }
        k = k + 1
      }
      false
    }
    _ => {
      let cs = spec_ee_children(e)
      let mut i = 0
      while i < cs.length() {
        if spec_eval_has_super_property(cs[i]) {
          return true
        }
        i = i + 1
      }
      false
    }
  }
}

///|
fn spec_eval_super_call(e : Expr) -> Bool {
  match e {
    // 16.1.1 Contains (SuperCall): ClassBody is a new context too.
    EClass(_, _, _) => false
    ECall(EIdent(n), _, _) if n == "super" => true
    EFunc(_, _, _, _, _) => false
    // 14.2.3 Contains: see spec_eval_has_super_property — a block-bodied
    // arrow's ConciseBody is descended into (global-code/super-call-arrow.js).
    EArrow(_, ABBlock(b), _) => {
      let es : Array[Expr] = []
      spec_stmts_exprs(b, es)
      let mut k = 0
      while k < es.length() {
        if spec_eval_super_call(es[k]) {
          return true
        }
        k = k + 1
      }
      false
    }
    _ => {
      let cs = spec_ee_children(e)
      let mut i = 0
      while i < cs.length() {
        if spec_eval_super_call(cs[i]) {
          return true
        }
        i = i + 1
      }
      false
    }
  }
}

///|
/// Walk every expression in a parsed Script's statement list. Nested
/// ordinary FunctionBody is a new context and is not descended into by
/// the individual predicates above; arrow bodies ARE descended into
/// (Contains does not truncate ArrowFunction concise bodies).
fn spec_eval_script_pred(stmts : Array[Stmt], want : Int32) -> Bool {
  let es : Array[Expr] = []
  spec_stmts_exprs(stmts, es)
  let mut i = 0
  while i < es.length() {
    let e = es[i]
    let hit = match want {
      0 => spec_ee_contains_arguments(e)
      1 => spec_eval_super_call(e)
      3 =>
        match e {
          EIdent(n) => n == "super"
          _ => false
        }
      _ => spec_eval_has_super_property(e)
    }
    if hit {
      return true
    }
    i = i + 1
  }
  false
}

///|
/// 15.7 Static Semantics: Contains (SuperCall).
/// `super(...)` is represented as ECall whose callee is the `super`
/// identifier. It is a grammar-level symbol, unlike `super.x`, so only
/// the ECall form counts. A nested ordinary FunctionBody is a new
/// SuperCall-free context and is not descended into.
fn spec_ee_contains_super_call(e : Expr) -> Bool {
  match e {
    ECall(EIdent(n), _, _) if n == "super" => true
    EFunc(_, _, _, _, _) => false
    EArrow(_, ABBlock(b), _) => {
      let es : Array[Expr] = []
      spec_stmts_exprs(b, es)
      let mut k = 0
      while k < es.length() {
        if spec_ee_contains_super_call(es[k]) {
          return true
        }
        k = k + 1
      }
      false
    }
    _ => {
      let cs = spec_ee_children(e)
      let mut i = 0
      while i < cs.length() {
        if spec_ee_contains_super_call(cs[i]) {
          return true
        }
        i = i + 1
      }
      false
    }
  }
}

///|
/// 15.7 Early Errors for FieldDefinition:
///   FieldDefinition : ClassElementName Initializer[opt]
///     - It is a Syntax Error if Initializer is present and
///       ContainsArguments of Initializer is true.
///     - It is a Syntax Error if Initializer is present and
///       Initializer Contains SuperCall is true.
///
/// Field initializers run in an implicit function with no `arguments`
/// binding and no active SuperCall, so both are unresolvable at runtime.
/// Called once per EClass from the static-semantics layer.
pub fn spec_check_field_definition_ee(e : Expr) -> Result[Unit, String] {
  match e {
    EClass(_, _, elems) => {
      let mut i = 0
      while i < elems.length() {
        match elems[i] {
          CEField(_, Some(init), _) => {
            if spec_ee_contains_arguments(init) {
              return Err(
                "SyntaxError: arguments is not allowed in a class field initializer",
              )
            }
            if spec_ee_contains_super_call(init) {
              return Err(
                "SyntaxError: super() is not allowed in a class field initializer",
              )
            }
          }
          _ => ()
        }
        i = i + 1
      }
      Ok(())
    }
    _ => Ok(())
  }
}
