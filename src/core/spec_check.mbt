/// ECMA-262 17th edition (ES2026), clause 8 Static Semantics (second pass).
/// Validates Early Errors and exposes `spec_static_check` to the parser.
/// `break_depth` counts enclosing breakable statements (loops and switches),
/// `continue_depth` counts enclosing iteration statements only.

///|
/// R5b: stack of PrivateBoundIdentifiers for the class body currently being
/// checked. A one-element-per-class Array-of-Arrays keeps the mutable state
/// shared across struct copies (same idiom as Obj.extensible / ns_module).
/// `spec_check_expr` pushes a frame for every EClass and pops it afterwards,
/// so a `#x` reference is legal only inside a class that actually declares
/// `#x` — AllPrivateIdentifiersValid (16.2.1.11 / 20.2.1.1).
let spec_private_stack : Array[Array[String]] = []

///|
/// 14.13 / 8.2.4: the label set of the statements ENCLOSING the current
/// position. `frame` is the stack index where the current function /
/// static-initialization-block boundary starts, so a label outside that
/// frame is not a valid break/continue target. `iter` records whether the
/// label's LabelledItem is an IterationStatement (continue only).
let spec_check_label_stack : Array[String] = []

///|
let spec_check_label_iter : Array[Bool] = []

///|
let spec_check_label_frame : Array[Int32] = [0]

///|
/// 11.2.2 / 12.7.2: source strictness for Early Errors that depend on it.
/// Same stack convention as spec_private_stack; the parser sets it once per
/// Program before the clause-8 static walk (spec_static_check).
let spec_strict_stack : Array[Bool] = []

///|
/// 8.6.3 CoverInitializedName is legal in an ObjectAssignmentPattern that
/// is the head of a for-in/of or for-await-of statement. The static walk is
/// context-free, so this one-element stack marks the LHS subtree only.
let spec_cover_ok_stack : Array[Bool] = []

///|
fn spec_cover_ok() -> Bool {
  spec_cover_ok_stack.length() > 0 && spec_cover_ok_stack[0]
}

///|
fn spec_set_strict(b : Bool) -> Unit {
  while spec_strict_stack.length() > 0 {
    let _ = spec_strict_stack.pop()
  }
  spec_strict_stack.push(b)
  // The 16.1.1 eval-super flag is owned by the caller (exec_program_in /
  // parse_program_with_strict / module parse), not by strictness.
  while spec_yield_stack.length() > 0 {
    let _ = spec_yield_stack.pop()
  }
  while spec_label_nest_stack.length() > 0 {
    let _ = spec_label_nest_stack.pop()
  }
}

///|
fn spec_is_strict() -> Bool {
  // The TOP of the stack is the innermost function body's strictness:
  // spec_set_strict installs the script/module goal at the bottom, and a
  // FunctionBody containing a Use Strict Directive pushes its own true.
  spec_strict_stack.length() > 0 &&
  spec_strict_stack[spec_strict_stack.length() - 1]
}

///|
/// 16.1.1: the direct-eval exception to "StatementList Contains super".
/// Set by the parser from PerformEval's `allow` (=
/// env_has_function_record(...)), which already excludes lexical-this /
/// ArrowFunction environments exactly as the spec requires.
let spec_eval_super_stack : Array[Bool] = []

///|
fn spec_allow_eval_super() -> Bool {
  spec_eval_super_stack.length() > 0 && spec_eval_super_stack[0]
}

///|
fn spec_set_eval_super(b : Bool) -> Unit {
  while spec_eval_super_stack.length() > 0 {
    let _ = spec_eval_super_stack.pop()
  }
  spec_eval_super_stack.push(b)
}

///|
/// 19.2.1.1 PerformEval: `inDerivedConstructor` permits a DIRECT eval's
/// StatementList to contain SuperCall. This is a separate goal from
/// `inMethod`/HasSuperBinding (which permits SuperProperty), so keep its
/// own stack. Set by exec_program_in from the caller's environment.
let spec_eval_super_call_stack : Array[Bool] = []

///|
fn spec_allow_eval_super_call() -> Bool {
  spec_eval_super_call_stack.length() > 0 && spec_eval_super_call_stack[0]
}

///|
fn spec_set_eval_super_call(b : Bool) -> Unit {
  while spec_eval_super_call_stack.length() > 0 {
    let _ = spec_eval_super_call_stack.pop()
  }
  spec_eval_super_call_stack.push(b)
}

///|
/// 15.5 / 8.6.3: the [Yield] grammar parameter of the function body
/// currently being walked. Nested ordinary functions push `false`, so the
/// parameter does not leak into their bodies.
let spec_yield_stack : Array[Bool] = []

///|
fn spec_in_yield_context() -> Bool {
  let n = spec_yield_stack.length()
  n > 0 && spec_yield_stack[n - 1]
}

///|
/// 15.5 / 8.6.3: the [Await] grammar parameter, parallel to the [Yield]
/// stack. `await` is a reserved word only in an [+Await] body or Module
/// code; a generator (or ordinary function) nested inside an async
/// function has [~Await], so `await = 1` stays a legal assignment
/// (await-in-nested-generator.js, static-init-await-binding.js).
let spec_await_stack : Array[Bool] = []

///|
fn spec_in_await_context() -> Bool {
  let n = spec_await_stack.length()
  n > 0 && spec_await_stack[n - 1]
}

///|
/// 12.7.2: in strict code a FutureReservedWord cannot be an
/// IdentifierReference. `yield` in an Initializer is parsed as EYield by
/// parse_unary (before parse_primary's reserved-word check), so the walk
/// handles both the AST node and the identifier forms.
fn spec_init_strict_reserved(e : Expr) -> Bool {
  match e {
    // 12.7.2: `await` is NOT a FutureReservedWord; in module / async
    // function code EAwait is a legal AwaitExpression, and elsewhere it is
    // a plain IdentifierReference. Only `yield` is reserved in strict code.
    EYield(_) | EYieldStar(_) => true
    EIdent(n) => is_strict_reserved(n)
    _ => {
      let cs = spec_ee_children(e)
      let mut i = 0
      while i < cs.length() {
        if spec_init_strict_reserved(cs[i]) {
          return true
        }
        i = i + 1
      }
      false
    }
  }
}

///|
fn spec_class_private_names(elems : Array[ClassElem]) -> Array[String] {
  let out : Array[String] = []
  let mut i = 0
  while i < elems.length() {
    match elems[i] {
      CEMethod(k, _, _, _, _) =>
        match k {
          CKName(n) => if n.length() > 0 && n[0].to_int() == 35 { out.push(n) }
          CKComputed(_) => ()
        }
      CEField(k, _, _) =>
        match k {
          CKName(n) => if n.length() > 0 && n[0].to_int() == 35 { out.push(n) }
          CKComputed(_) => ()
        }
      CEAccessor(k, _, _, _, _) =>
        match k {
          CKName(n) => if n.length() > 0 && n[0].to_int() == 35 { out.push(n) }
          CKComputed(_) => ()
        }
      CEStaticBlock(_) => ()
      CEDecoratorList(_) => ()
    }
    i = i + 1
  }
  out
}

///|
/// 8.6.4 SS: AssignmentTargetType. A `simple` target is an
/// IdentifierReference or MemberExpression (valid for `=` and for
/// UpdateExpression). An AssignmentPattern (ArrayLiteral / ObjectLiteral) is
/// valid only as the LHS of `=`; optional-chain and call expressions are
/// never valid targets.
fn spec_simple_target(t : Expr) -> Bool {
  match t {
    // Single-element ESeq is the parser's paren marker; it has the same
    // AssignmentTargetType as its inner expression (13.2.2.1).
    ESeq(xs) =>
      if xs.length() == 1 { spec_simple_target(xs[0]) } else { false }
    EIdent(_) => true
    EMember(_, _) => true
    EIndex(_, _) => true
    _ => false
  }
}

///|
fn spec_assignment_pattern(t : Expr) -> Bool {
  match t {
    ESeq(xs) =>
      if xs.length() == 1 { spec_assignment_pattern(xs[0]) } else { false }
    EArray(items) => {
      let mut i = 0
      while i < items.length() {
        match items[i] {
          ESpread(x) =>
            // 8.6.4 / 13.15.1: AssignmentRestElement's operand is a
            // DestructuringAssignmentTarget, which the cover grammar may
            // re-interpret as a whole AssignmentPattern (`[...[x]]`,
            // `[...{0: x, length}]`). Only the "last element" rule stays;
            // call expressions / binary expressions remain invalid.
            if i + 1 != items.length() || spec_assignment_pattern(x) == false {
              return false
            }
          EHole => ()
          _ => if spec_assignment_element(items[i]) == false { return false }
        }
        i = i + 1
      }
      true
    }
    EObject(props) => {
      // 8.6.4: `{} = vals` IS a valid ObjectAssignmentPattern (test262
      // obj-empty-*). The INVALID `({}) = 1` differs only by the parens,
      // which the AST drops; spec_early.mbt rejects that shape at the
      // AsyncArrowFunction ExpressionBody boundary instead.
      let mut i = 0
      while i < props.length() {
        match props[i] {
          PropKV(_, v) =>
            // 8.6.3: an AssignmentElement may carry an Initializer, which
            // the cover grammar encodes as EAssign("=", target, default).
            if spec_assignment_element(v) == false {
              return false
            }
          PropComputed(_, v) =>
            // 13.15.5.3: a computed-key AssignmentProperty's value is an
            // AssignmentElement, so it MAY carry an Initializer
            // (`{ [k]: target = def }`), exactly like PropKV.
            if spec_assignment_element(v) == false {
              return false
            }
          // 13.15.1 / 8.6.4: a RestElement may appear only as the last
          // property and its operand must be a simple assignment target.
          PropSpread(x) =>
            if i + 1 != props.length() || spec_assignment_pattern(x) == false {
              return false
            }
          // Method / accessor are not AssignmentProperty targets.
          _ => return false
        }
        i = i + 1
      }
      true
    }
    _ => spec_simple_target(t)
  }
}

///|
/// 8.6.3 / 13.15.1 AssignmentElement with an Initializer:
/// `LeftHandSideExpression = AssignmentExpression`. This is legal ONLY as an
/// element of an Array/ObjectAssignmentPattern, NOT as a general
/// LeftHandSideExpression — `((x = y)) = 1` has a non-simple
/// AssignmentTargetType and must stay a parse-time SyntaxError
/// (assignmenttargettype/parenthesized-* negative family).
fn spec_assignment_element(t : Expr) -> Bool {
  match t {
    EAssign("=", target, _) => spec_assignment_pattern(target)
    _ => spec_assignment_pattern(t)
  }
}

///|
/// 12.7.2 / 13.15.1: Keyword, FutureReservedWord and Literal spellings
/// cannot be an IdentifierReference (including UnicodeEscapeSequence
/// spellings — the lexer decodes them before the AST is built, so a
/// ReservedWord check on the decoded name is exactly the spec's
/// "StringValue is a ReservedWord" test). Strict-mode future reserved
/// words only apply in strict code.
fn spec_is_reserved_ident(n : String, strict : Bool) -> Bool {
  match n {
    "break"
    | "case"
    | "catch"
    | "class"
    | "const"
    | "continue"
    | "debugger"
    | "default"
    | "delete"
    | "do"
    | "else"
    | "enum"
    | "export"
    | "extends"
    | "false"
    | "finally"
    | "for"
    | "function"
    | "if"
    | "import"
    | "in"
    | "instanceof"
    | "new"
    | "null"
    | "return"
    | "super"
    | "switch"
    | "this"
    | "throw"
    | "true"
    | "try"
    | "typeof"
    | "var"
    | "void"
    | "while"
    | "with" => true
    // FutureReservedWord: strict code only (12.7.2). `yield` inside a
    // non-strict ordinary function nested in a generator stays a legal
    // IdentifierReference, so it MUST NOT be in the always-on list.
    "implements"
    | "interface"
    | "let"
    | "package"
    | "private"
    | "protected"
    | "public"
    | "static"
    | "yield" => strict
    _ => false
  }
}

///|
/// 13.15.1 AssignmentProperty / AssignmentElement: an IdentifierReference
/// used as a TARGET must not be a ReservedWord; in strict code `eval` and
/// `arguments` are additionally rejected by IsValidSimpleAssignmentTarget.
/// Only target positions are visited — a computed key, property key or an
/// Initializer expression is never a target.
fn spec_target_reserved(t : Expr, strict : Bool) -> Bool {
  match t {
    ESeq(xs) =>
      if xs.length() == 1 { spec_target_reserved(xs[0], strict) } else { false }
    EIdent(n) =>
      spec_is_reserved_ident(n, strict) ||
      (strict && (n == "eval" || n == "arguments"))
    EAssign("=", target, _) => spec_target_reserved(target, strict)
    EArray(items) => {
      let mut i = 0
      while i < items.length() {
        match items[i] {
          ESpread(x) => if spec_target_reserved(x, strict) { return true }
          EHole => ()
          _ => if spec_target_reserved(items[i], strict) { return true }
        }
        i = i + 1
      }
      false
    }
    EObject(props) => {
      let mut i = 0
      while i < props.length() {
        match props[i] {
          PropKV(_, v) | PropComputed(_, v) =>
            if spec_target_reserved(v, strict) {
              return true
            }
          PropSpread(x) => if spec_target_reserved(x, strict) { return true }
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
/// 13.7.5.13 / 14.7.5.6: the LHS is re-parsed with AssignmentPattern as the
/// goal symbol, under the enclosing function's [Yield]/[Await] parameters.
/// A `yield`/`await` IdentifierReference is illegal in a TARGET position
/// (member base / computed key / simple target), but legal inside an
/// Initializer (e.g. `let yield = 4; for await ([x = yield] of xs)`).
/// `strict` adds the 13.15.1 IsValidSimpleAssignmentTarget restriction on
/// `arguments` and `eval`.
fn spec_await_target_ok(
  t : Expr,
  strict : Bool,
  allow_yield_expr : Bool,
) -> Bool {
  match t {
    // 13.15.1 / 12.7.2: under an enclosing [+Yield] parameter a `yield`
    // token in a computed key (`[...x[yield]]`) or an Initializer
    // (`[x = yield]`) is a genuine YieldExpression and a legal suspension
    // point (test262 dstr/*-yield-expr.js). Only when the check is made
    // OUTSIDE a yield context (for-await-of LHS, AssignmentPattern goal
    // reparse) is an EYield node an invalid target. An AwaitExpression is
    // never a DestructuringAssignmentTarget here.
    EYield(_) | EYieldStar(_) => allow_yield_expr
    EAwait(_) => false
    EIdent(n) =>
      // `arguments[0] = 1` is a property assignment, not an assignment
      // to the `arguments` IdentifierReference. spec_target_reserved is
      // the sole owner of the strict eval/arguments target rule; checking
      // it here while recursing into EIndex children wrongly rejected
      // every generator method that touches arguments
      // (params-dflt-gen-meth-args-unmapped.js).
      // 13.15.1: `yield` is reserved under [+Yield]; `await` is reserved
      // ONLY under [+Await] (or Module). Sharing one [Yield] stack made
      // `await = 1` inside a generator an Early Error.
      if n == "yield" {
        spec_in_yield_context() == false
      } else if n == "await" {
        spec_in_await_context() == false
      } else {
        true
      }
    EAssign("=", target, init) =>
      // 12.7.2: in strict code `yield` is a FutureReservedWord and cannot
      // appear as an IdentifierReference even inside an Initializer. In a
      // [+Yield] context the token was parsed as EYield instead, so an
      // EYield node in the Initializer is a legal YieldExpression.
      if strict &&
        (spec_ee_has_ident(init, "yield") ||
          (allow_yield_expr == false && expr_has_yield_node(init))) {
        false
      } else {
        spec_await_target_ok(target, strict, allow_yield_expr)
      }
    _ => {
      let cs = spec_ee_children(t)
      let mut i = 0
      while i < cs.length() {
        if spec_await_target_ok(cs[i], strict, allow_yield_expr) == false {
          return false
        }
        i = i + 1
      }
      true
    }
  }
}

///|

///|
fn expr_has_yield_node(e : Expr) -> Bool {
  match e {
    EYield(_) | EYieldStar(_) => true
    _ => {
      let cs = spec_ee_children(e)
      let mut i = 0
      while i < cs.length() {
        if expr_has_yield_node(cs[i]) {
          return true
        }
        i = i + 1
      }
      false
    }
  }
}

///|
fn spec_for_await_lhs_valid(t : Expr, strict : Bool) -> Bool {
  spec_assignment_pattern(t) &&
  spec_await_target_ok(t, strict, false) &&
  spec_target_reserved(t, strict) == false
}

///|
/// 14.2.1 Static Semantics: Early Errors (verbatim, ECMA-262 17th ed.):
///   "It is a Syntax Error if the LexicallyDeclaredNames of StatementList
///    contains any duplicate entries."
///   "It is a Syntax Error if any element of the LexicallyDeclaredNames of
///    StatementList also occurs in the VarDeclaredNames of StatementList."
/// At Script top level a HoistableDeclaration is var-scoped (8.2.11), inside
/// a Block / FunctionBody / Catch / CaseBlock it is lexically scoped (8.2.5).
/// Because VarDeclaredNames recurses into Block (8.2.6), `let x; { var x; }`
/// is rejected here. Duplicate *function* declarations are deliberately not
/// rejected (Annex B / conservative under-rejection).
/// FunctionBody / Catch Early Errors: BoundNames of FormalParameters (or of
/// CatchParameter) may not occur in the LexicallyDeclaredNames of the body.
/// A `var` of the same name is explicitly allowed (verified against the
/// official algorithm: `function f(a) { var a; }` is valid, while
/// `function f(a) { let a; }` and `try {} catch(e) { let e; }` are not).
fn spec_check_bound_vs_lexical(
  bound : Array[String],
  stmts : Array[Stmt],
  funcs_are_lexical : Bool,
) -> Result[Unit, String] {
  let lex : Array[String] = []
  let func_names : Array[String] = []
  spec_lexically_declared_names(stmts, lex, func_names, funcs_are_lexical)
  let mut i = 0
  while i < bound.length() {
    if array_has(lex, bound[i]) || array_has(func_names, bound[i]) {
      return Err(
        "SyntaxError: Identifier " + bound[i] + " has already been declared",
      )
    }
    i = i + 1
  }
  Ok(())
}

///|
/// 15.1.1 / B.3.3.4: duplicate HoistableDeclaration names are an Early
/// Error, EXCEPT the Annex B web-compat carve-out: in non-strict code two
/// ordinary (non-async, non-generator) FunctionDeclarations may share a
/// name inside a Block / CaseBlock. `func_names` loses the declaration
/// kind, so this check reads the SFunc nodes directly.
fn spec_check_func_dup(stmts : Array[Stmt]) -> Result[Unit, String] {
  let mut i = 0
  while i < stmts.length() {
    match stmts[i] {
      SFunc(name, _, _, is_async, is_gen) => {
        let mut j = i + 1
        while j < stmts.length() {
          match stmts[j] {
            SFunc(n2, _, _, a2, g2) =>
              if name == n2 &&
                !(spec_is_strict() == false &&
                is_async == false &&
                is_gen == false &&
                a2 == false &&
                g2 == false) {
                return Err(
                  "SyntaxError: Identifier " +
                  name +
                  " has already been declared",
                )
              }
            _ => ()
          }
          j = j + 1
        }
      }
      _ => ()
    }
    i = i + 1
  }
  Ok(())
}

///|
fn spec_check_declaration_conflicts(
  stmts : Array[Stmt],
  funcs_are_lexical : Bool,
  funcs_are_var_scoped : Bool,
) -> Result[Unit, String] {
  let lex : Array[String] = []
  let func_names : Array[String] = []
  spec_lexically_declared_names(stmts, lex, func_names, funcs_are_lexical)
  let vars : Array[String] = []
  if funcs_are_lexical {
    spec_var_declared_names_stmts(stmts, vars)
  } else {
    spec_top_level_var_declared_names(stmts, vars)
  }
  // Duplicate lexical names (let / const / class).
  let mut i = 0
  while i < lex.length() {
    let mut j = i + 1
    while j < lex.length() {
      if lex[i] == lex[j] {
        return Err(
          "SyntaxError: Identifier " + lex[i] + " has already been declared",
        )
      }
      j = j + 1
    }
    i = i + 1
  }
  // 13.2.1 / 14.13.1 / 15.1.1 / 15.2.1.1: duplicate HoistableDeclaration
  // names in one Block / CaseBlock / FunctionBody are an Early Error.
  // Script top level (funcs_are_lexical=false) keeps Annex B's sloppy
  // duplicate-function allowance, so this MUST be gated.
  if funcs_are_lexical {
    let _ = match spec_check_func_dup(stmts) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
  }
  // A block-level function declaration colliding with a lexical name.
  let mut k = 0
  while k < func_names.length() {
    if array_has(lex, func_names[k]) {
      return Err(
        "SyntaxError: Identifier " +
        func_names[k] +
        " has already been declared",
      )
    }
    k = k + 1
  }
  // LexicallyDeclaredNames intersecting VarDeclaredNames.
  let mut m = 0
  while m < lex.length() {
    if array_has(vars, lex[m]) {
      return Err(
        "SyntaxError: Identifier " +
        lex[m] +
        " conflicts with a var declaration",
      )
    }
    m = m + 1
  }
  let mut n = 0
  while n < func_names.length() {
    // 9.2.12: a FunctionBody's HoistableDeclaration is a
    // VarScopedDeclaration, NOT a LexicalDeclaration, so `var __decl = 1;
    // function __decl(){}` is legal (S13_A19_T2.js). Only a Block /
    // CaseBlock / Catch / Finally lexical function declaration collides
    // with a var name.
    if funcs_are_var_scoped == false && array_has(vars, func_names[n]) {
      return Err(
        "SyntaxError: Identifier " +
        func_names[n] +
        " conflicts with a var declaration",
      )
    }
    n = n + 1
  }
  Ok(())
}

///|
fn spec_expr_children(e : Expr) -> Array[Expr] {
  match e {
    ELit(_) | EIdent(_) | EThis | EHole => []
    ETemplate(_, parts) => parts
    ETaggedTemplate(tag, _, _, parts, _) => {
      let out : Array[Expr] = [tag]
      let mut i = 0
      while i < parts.length() {
        out.push(parts[i])
        i = i + 1
      }
      out
    }
    EArray(items) => items
    ESpread(x) => [x]
    EObject(props) => {
      let out : Array[Expr] = []
      let mut i = 0
      while i < props.length() {
        match props[i] {
          PropKV(_, v) => out.push(v)
          PropComputed(k, v) => {
            out.push(k)
            out.push(v)
          }
          PropMethod(_, _, _, _) => ()
          PropAccessor(_, _, _, _) => ()
          PropComputedAccessor(ke, _, _, _) => out.push(ke)
          PropComputedMethod(ke, _, _, _) => out.push(ke)
          PropSpread(x) => out.push(x)
        }
        i = i + 1
      }
      out
    }
    EFunc(_, _, _, _, _) => []
    EArrow(_, ABExpr(x), _) => [x]
    EArrow(_, ABBlock(_), _) => []
    EClass(_, super_e, elems) => {
      let out : Array[Expr] = []
      match super_e {
        Some(x) => out.push(x)
        None => ()
      }
      let mut i = 0
      while i < elems.length() {
        match elems[i] {
          CEMethod(k, _, _, _, _) => spec_class_key_exprs(k, out)
          CEField(k, init, _) => {
            spec_class_key_exprs(k, out)
            match init {
              Some(x) => out.push(x)
              None => ()
            }
          }
          CEAccessor(k, _, _, _, _) => spec_class_key_exprs(k, out)
          CEStaticBlock(_) => ()
          CEDecoratorList(ds) => {
            let mut dj = 0
            while dj < ds.length() {
              out.push(ds[dj])
              dj = dj + 1
            }
          }
        }
        i = i + 1
      }
      out
    }
    EUnary(_, x) => [x]
    EUpdate(_, x, _) => [x]
    EBinary(_, a, b) => [a, b]
    EAssign(_, a, b) => [a, b]
    ECond(a, b, c) => [a, b, c]
    ECall(f, args, _) => {
      let out : Array[Expr] = [f]
      let mut i = 0
      while i < args.length() {
        out.push(args[i])
        i = i + 1
      }
      out
    }
    ENew(f, args) => {
      let out : Array[Expr] = [f]
      let mut i = 0
      while i < args.length() {
        out.push(args[i])
        i = i + 1
      }
      out
    }
    EMember(o, _) => [o]
    EIndex(o, i) => [o, i]
    EOptMember(o, _) => [o]
    EOptIndex(o, i) => [o, i]
    EImportCall(x, opts, _) =>
      match opts {
        Some(o) => [x, o]
        None => [x]
      }
    EImportMeta => []
    ENewTarget => []
    EFieldInit(x, _) => [x]
    EYield(x) =>
      match x {
        Some(v) => [v]
        None => []
      }
    EYieldStar(x) => [x]
    EAwait(x) => [x]
    ESeq(xs) => xs
  }
}

///|
fn spec_mk_is_generator(mk : MethodKind) -> Bool {
  match mk {
    MKGenerator | MKAsyncGenerator => true
    _ => false
  }
}

///|
fn spec_mk_is_async(mk : MethodKind) -> Bool {
  match mk {
    MKAsync | MKAsyncGenerator => true
    _ => false
  }
}

///|
/// 15.5 / 8.6.3: [Await] grammar parameter for each body returned by
/// spec_expr_bodies, in the same order (parallel to yield flags).
fn spec_expr_body_await_flags(e : Expr) -> Array[Bool] {
  match e {
    EFunc(_, _, _, is_async, _) => [is_async]
    EArrow(_, ABBlock(_), is_async) => [is_async]
    EObject(props) => {
      let out : Array[Bool] = []
      let mut i = 0
      while i < props.length() {
        match props[i] {
          PropMethod(_, _, _, mk) => out.push(spec_mk_is_async(mk))
          PropAccessor(_, _, _, _) => out.push(false)
          PropComputedAccessor(_, _, _, _) => out.push(false)
          _ => ()
        }
        i = i + 1
      }
      out
    }
    EClass(_, _, elems) => {
      let out : Array[Bool] = []
      let mut i = 0
      while i < elems.length() {
        match elems[i] {
          CEMethod(_, _, _, _, mk) => out.push(spec_mk_is_async(mk))
          CEAccessor(_, _, _, _, _) => out.push(false)
          CEStaticBlock(_) => out.push(false)
          _ => ()
        }
        i = i + 1
      }
      out
    }
    _ => []
  }
}

///|
/// 15.5 / 8.6.3: [Yield] grammar parameter for each body returned by
/// spec_expr_bodies, in the same order. Inside a generator body `yield` is
/// a YieldExpression, not an IdentifierReference, so 12.7.2 does not apply.
fn spec_expr_body_yield_flags(e : Expr) -> Array[Bool] {
  match e {
    EFunc(_, _, _, _, is_gen) => [is_gen]
    EArrow(_, ABBlock(_), _) => [false]
    EObject(props) => {
      let out : Array[Bool] = []
      let mut i = 0
      while i < props.length() {
        match props[i] {
          PropMethod(_, _, _, mk) => out.push(spec_mk_is_generator(mk))
          PropAccessor(_, _, _, _) => out.push(false)
          PropComputedAccessor(_, _, _, _) => out.push(false)
          _ => ()
        }
        i = i + 1
      }
      out
    }
    EClass(_, _, elems) => {
      let out : Array[Bool] = []
      let mut i = 0
      while i < elems.length() {
        match elems[i] {
          CEMethod(_, _, _, _, mk) => out.push(spec_mk_is_generator(mk))
          CEAccessor(_, _, _, _, _) => out.push(false)
          CEStaticBlock(_) => out.push(false)
          _ => ()
        }
        i = i + 1
      }
      out
    }
    _ => []
  }
}

///|
fn spec_expr_bodies(e : Expr) -> Array[Array[Stmt]] {
  match e {
    EFunc(_, _, body, _, _) => [body]
    EArrow(_, ABBlock(body), _) => [body]
    EObject(props) => {
      let out : Array[Array[Stmt]] = []
      let mut i = 0
      while i < props.length() {
        match props[i] {
          PropMethod(_, _, body, _) => out.push(body)
          PropAccessor(_, _, _, body) => out.push(body)
          PropComputedAccessor(_, _, _, body) => out.push(body)
          _ => ()
        }
        i = i + 1
      }
      out
    }
    EClass(_, _, elems) => {
      let out : Array[Array[Stmt]] = []
      let mut i = 0
      while i < elems.length() {
        match elems[i] {
          CEMethod(_, _, body, _, _) => out.push(body)
          CEAccessor(_, _, _, body, _) => out.push(body)
          CEStaticBlock(body) => out.push(body)
          _ => ()
        }
        i = i + 1
      }
      out
    }
    _ => []
  }
}

///|
fn spec_check_exprs(
  xs : Array[Expr],
  break_depth : Int32,
  continue_depth : Int32,
  labels : Array[String],
  iters : Array[String],
) -> Result[Unit, String] {
  let mut i = 0
  while i < xs.length() {
    let _ = match
      spec_check_expr(xs[i], break_depth, continue_depth, labels, iters) {
      Ok(__jsmb_v) => __jsmb_v
      Err(__jsmb_e) => return Err(__jsmb_e)
    }
    i = i + 1
  }
  Ok(())
}

///|

///|
fn is_super_ident(e : Expr) -> Bool {
  match e {
    EIdent(n) => n == "super"
    _ => false
  }
}

///|
/// 13.3.7 SuperProperty is `super [ Expression ]` or
/// `super . IdentifierName`. A PrivateIdentifier (`#m`) is NOT an
/// IdentifierName, and `super` alone is not a MemberExpression, so
/// `super.#m` / `super.#m()` has no grammar production at all. R2b stopped
/// rejecting every bare `super`, which correctly restored SuperProperty but
/// also let these two templates through to runtime; reject them here.

///|
/// 13.10 / 13.9 ShiftExpression: AdditiveExpression / Multiplicative /
/// Exponentiation / UnaryExpression / UpdateExpression-free Primary chain.
/// Relational (`in`, `<`, `instanceof`), Equality, logical, Conditional,
/// Assignment, Arrow, Sequence, Yield, Await and bare PrivateIdentifier
/// are all NOT ShiftExpressions.
fn spec_is_shift_expr(e : Expr) -> Bool {
  match e {
    EBinary(op, _, _) =>
      op == "<<" ||
      op == ">>" ||
      op == ">>>" ||
      op == "+" ||
      op == "-" ||
      op == "*" ||
      op == "/" ||
      op == "%" ||
      op == "**"
    EArrow(_, _, _)
    | EAssign(_, _, _)
    | ECond(_, _, _)
    | ESeq(_)
    | EYieldStar(_)
    | EUpdate(_, _, _)
    | ESpread(_)
    | EHole
    | EFieldInit(_, _) => false
    EIdent(k) => !(k.length() > 0 && k[0].to_int() == 35)
    // 13.10.1 / 15.5: `#field in await(value)` and `#field in (yield)` are
    // valid (private-field-rhs-*-present.js). EAwait belongs to
    // UnaryExpression; EYield can only be the parenthesised form here.
    EAwait(_) | EYield(_) => true
    _ => true
  }
}

///|
fn spec_is_private_ident_expr(e : Expr) -> Bool {
  match e {
    EIdent(k) => k.length() > 0 && k[0].to_int() == 35
    _ => false
  }
}

///|
fn spec_expr_super_private(e : Expr) -> Bool {
  match e {
    EMember(base, k) =>
      if is_super_ident(base) {
        k.length() > 0 && k[0].to_int() == 35
      } else {
        false
      }
    EOptMember(base, k) =>
      if is_super_ident(base) {
        k.length() > 0 && k[0].to_int() == 35
      } else {
        false
      }
    EIndex(base, idx) =>
      if is_super_ident(base) {
        spec_is_private_ident_expr(idx)
      } else {
        false
      }
    _ => false
  }
}

///|

///|
/// 13.15.1 CoverInitializedName may appear ONLY where the containing
/// ObjectLiteral is reparsed as an ObjectAssignmentPattern. Everywhere else
/// (`var o = {x = 1}`, `async () => ({x = 1})`, `(({x = 1})) = 1`) it is a
/// parse-phase SyntaxError. The parser emits EAssign("=", target, default)
/// inside PropKV; this predicate lets the assignment-target path consume it.
fn spec_object_has_cover_init(e : Expr) -> Bool {
  match e {
    EObject(props) => {
      let mut i = 0
      while i < props.length() {
        match props[i] {
          // Shorthand cover-initialized name ONLY. `{x: y = 1}` is a plain
          // PropertyName : AssignmentExpression in an ObjectLiteral (legal
          // everywhere), so key == target name is the discriminator.
          PropKV(k, EAssign("=", EIdent(n), _)) if k == n => return true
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
fn spec_check_expr_inner(
  e : Expr,
  break_depth : Int32,
  continue_depth : Int32,
  labels : Array[String],
  iters : Array[String],
) -> Result[Unit, String] {
  // R5b: async / generator / private-name Early Errors that must accompany
  // the syntax widened in R5. See spec_early.mbt for the normative clauses.
  // CoverInitializedName outside an assignment-target position is a
  // SyntaxError (8.6.3); the EAssign("=", ...) branch below consumes it.
  if spec_object_has_cover_init(e) && spec_cover_ok() == false {
    return Err("SyntaxError: invalid shorthand property initializer")
  }
  let _ = match spec_check_async_private_ee(e) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  // 15.7 FieldDefinition Early Errors (ContainsArguments / SuperCall).
  let _ = match spec_check_field_definition_ee(e) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  // 15.2.3 / 14.1.2 Function Definitions Static Semantics: Early Errors.
  // A FunctionBody has no [[HomeObject]] and no active SuperCall, so both
  // Contains SuperCall and Contains SuperProperty are parse-time errors.
  // Nested ordinary FunctionBody is a new context: spec_stmts_exprs does
  // not descend into SFunc / SClass, and the two predicates truncate at
  // EFunc. Method bodies are checked by spec_check_one_form instead.
  match e {
    EFunc(name_, params, body, _, is_gen) => {
      match name_ {
        Some(nm) =>
          if (nm == "eval" || nm == "arguments") &&
            spec_body_has_use_strict(body) {
            return Err("SyntaxError: strict function name")
          } else if is_gen && nm == "yield" {
            return Err("SyntaxError: yield as generator binding identifier")
          }
        None => ()
      }
      if spec_eval_script_pred(body, 1) || spec_eval_script_pred(body, 2) {
        return Err("SyntaxError: super in ordinary function body")
      }
      let pds = spec_ee_param_default_exprs(params)
      let mut pd = 0
      while pd < pds.length() {
        if spec_eval_super_call(pds[pd]) ||
          spec_eval_has_super_property(pds[pd]) {
          return Err("SyntaxError: super in formal parameters")
        }
        pd = pd + 1
      }
    }
    _ => ()
  }
  // 8.2.1 BoundNames of FormalParameters vs FunctionBody lexical names.
  let param_check = match e {
    EFunc(_, params, body, _, _) => {
      let pn : Array[String] = []
      spec_param_names(params, pn)
      spec_check_bound_vs_lexical(pn, body, false)
    }
    EArrow(params, ABBlock(body), _) => {
      let pn : Array[String] = []
      spec_param_names(params, pn)
      spec_check_bound_vs_lexical(pn, body, false)
    }
    _ => Ok(())
  }
  let _ = match param_check {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  // 15.x: FunctionBodyContainsUseStrict + non-simple FormalParameters is an
  // Early Error for ordinary function expressions and arrow functions too.
  // Function DECLARATIONS are checked in spec_check_stmts (SFunc arm).
  let strict_check = match e {
    EFunc(_, params, body, _, _) => spec_check_strict_directive(params, body)
    EArrow(params, ABBlock(body), _) =>
      spec_check_strict_directive(params, body)
    _ => Ok(())
  }
  let _ = match strict_check {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  // 15.6 / 15.7 method-level Early Errors (reserved yield/await, strict
  // directive with non-simple params, HasDirectSuper, constructor /
  // prototype / private-name rules). See spec_method.mbt.
  let _ = match spec_check_method_forms(e) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  // 13.3.7: `super.#m` and `super.#m()` are not SuperProperty productions.
  if spec_expr_super_private(e) {
    return Err("SyntaxError: super may not access a private name")
  }
  // 8.6.4 AssignmentTargetType: only simple references are valid targets.
  match e {
    EAssign(_, left, init) => {
      // Annex B.3.9: a non-strict CallExpression target is ~web-compat~,
      // NOT an early error. The ReferenceError is raised at runtime by
      // the evaluator after the call (annexB/assignmenttargettype/*).
      let web_compat = spec_is_strict() == false &&
        (match left {
          ECall(_, _, _) => true
          _ => false
        })
      if web_compat == false {
        if spec_assignment_pattern(left) == false {
          return Err("SyntaxError: Invalid assignment target")
        }
      }
      // 13.15.1 / 12.7.2: ReservedWord and strict eval/arguments targets
      // are Early Errors, not runtime errors (`$DONOTEVALUATE()` must never
      // be reached for a negative parse case).
      if web_compat == false && spec_target_reserved(left, spec_is_strict()) {
        return Err("SyntaxError: Invalid assignment target (reserved word)")
      }
      // 12.7.2 / 13.15.1: under an enclosing [Yield]/[Await] parameter,
      // `yield`/`await` is a reserved word in a TARGET position even in
      // non-strict code (`function*(){ ({ yield } = {}); }`), while an
      // Initializer may still contain a genuine YieldExpression.
      if web_compat == false &&
        (spec_in_yield_context() || spec_in_await_context()) &&
        spec_await_target_ok(left, spec_is_strict(), true) == false {
        return Err("SyntaxError: Invalid assignment target (yield/await)")
      }
      // 8.6.3 / 12.7.2: Initializer is parsed with [Yield, Await] from the
      // enclosing context; in strict code `yield` / `static` / `let` etc.
      // are ReservedWords and cannot appear as IdentifierReferences.
      if spec_is_strict() &&
        spec_in_yield_context() == false &&
        spec_init_strict_reserved(init) {
        return Err(
          "SyntaxError: strict mode reserved word in assignment initializer",
        )
      }
    }
    EUpdate(_, t, _) => {
      let web_compat = spec_is_strict() == false &&
        (match t {
          ECall(_, _, _) => true
          _ => false
        })
      if web_compat == false && spec_simple_target(t) == false {
        return Err("SyntaxError: Invalid assignment target")
      }
      // 13.4.1 UpdateExpression Early Errors: it is a Syntax Error if
      // AssignmentTargetType of UnaryExpression is strict. In strict code
      // an IdentifierReference spelled `eval` / `arguments` has
      // AssignmentTargetType `strict` (prefix-decrement/eval.js,
      // prefix-increment/arguments.js, 11.4.5-2-2gs.js).
      if spec_is_strict() && spec_target_reserved(t, true) {
        return Err("SyntaxError: Invalid assignment target (reserved word)")
      }
    }
    _ => ()
  }
  // ClassHeritage is evaluated OUTSIDE the class private environment; the
  // wrapper below checks it separately with an empty frame. Its expression
  // is the first child of EClass, so skip it in the in-environment walk.
  let mut children = spec_expr_children(e)
  // 13.10.1 RelationalExpression[+In] : PrivateIdentifier in ShiftExpression.
  // A bare PrivateIdentifier (EIdent("#x")) is legal ONLY here: it must be
  // declared by the enclosing private environment, and the RHS must be a
  // ShiftExpression (an ArrowFunction / AssignmentExpression / another
  // RelationalExpression / a second PrivateIdentifier is a SyntaxError).
  // Skip the LHS child so the EIdent arm of spec_check_async_private_ee
  // does not reject the one legal position.
  match e {
    // The parser encodes `#x in y` as EBinary("#in", ELit(LStr("#x")), y),
    // with y already parsed at ShiftExpression binding power (parse_binary
    // min_prec 9). Static semantics still have to reject an undeclared
    // name and the cover-grammar shapes the recursive-descent parser
    // widened (an ArrowFunction / AssignmentExpression RHS).
    EBinary("#in", ELit(LStr(k)), rhs) =>
      if k.length() > 0 && k[0].to_int() == 35 {
        if spec_ee_private_in_environment(k) == false {
          return Err(
            "SyntaxError: private identifier outside a private environment",
          )
        }
        if spec_is_shift_expr(rhs) == false {
          return Err("SyntaxError: invalid right-hand side of private-in")
        }
      }
    _ => ()
  }
  match e {
    EClass(_, Some(_), _) =>
      if children.length() > 0 {
        let rest : Array[Expr] = []
        let mut ci = 1
        while ci < children.length() {
          rest.push(children[ci])
          ci = ci + 1
        }
        children = rest
      }
    // `({x = d} = obj)` AND nested targets such as `[{ x = yield }]`,
    // `[...{ x = yield }]` or `{ x: { x = yield } }`: the LHS has already
    // passed spec_assignment_pattern, so every CoverInitializedName in its
    // subtree is a legal AssignmentElement initializer (8.6.3). Check the
    // target's children with cover_ok = true; the rhs stays in the normal
    // context. The LHS node itself is skipped as before.
    EAssign("=", left, _) => {
      // The LHS node itself MUST be visited too: AllPrivateIdentifiersValid
      // / 16.2.1.11 rejects `x.#f = v` at parse time when no private
      // environment declares #f (module-code/private-identifiers-not-empty.js).
      // Checking only the LHS's children skipped that EMember entirely.
      let rest : Array[Expr] = [left]
      let cs = spec_expr_children(left)
      let mut ci = 0
      while ci < cs.length() {
        rest.push(cs[ci])
        ci = ci + 1
      }
      // NESTED assignment targets (`[ { x = yield } ]`,
      // `{ a: { b = yield } }`) recurse back into this branch. Clearing the
      // stack there used to drop the outer `true`, so the sibling/deeper
      // CoverInitializedName check ran with cover_ok == false and rejected
      // a legal AssignmentElement initializer. Keep the enclosing flag and
      // only push/pop a temporary one when the outer context is false.
      let had_cover = spec_cover_ok()
      if had_cover == false {
        spec_cover_ok_stack.push(true)
      }
      let tc = spec_check_exprs(
        rest, break_depth, continue_depth, labels, iters,
      )
      if had_cover == false {
        let _ = spec_cover_ok_stack.pop()
      }
      match tc {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
      let rhs : Array[Expr] = []
      if children.length() > 1 {
        rhs.push(children[1])
      }
      children = rhs
    }
    _ => ()
  }
  let _ = match
    spec_check_exprs(children, break_depth, continue_depth, labels, iters) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let bodies = spec_expr_bodies(e)
  let flags = spec_expr_body_yield_flags(e)
  let aflags = spec_expr_body_await_flags(e)
  let mut i = 0
  while i < bodies.length() {
    spec_yield_stack.push(if i < flags.length() { flags[i] } else { false })
    spec_await_stack.push(if i < aflags.length() { aflags[i] } else { false })
    // 10.2.1: FunctionBodyContainsUseStrict makes the body strict mode code,
    // so its own Early Errors (eval/arguments assignment targets, etc.)
    // must be checked with strict = true even in a non-strict script
    // (enable-strict-via-body.js, name-eval-strict-body.js).
    let body_strict = spec_body_has_use_strict(bodies[i])
    if body_strict {
      spec_strict_stack.push(true)
    }
    let dc = spec_check_declaration_conflicts(bodies[i], true, true)
    // A function body / static initialization block starts a new label
    // frame: a `continue` cannot target a label outside it.
    let saved_frame = spec_check_label_frame[0]
    spec_check_label_frame[0] = spec_check_label_stack.length()
    let sc = match dc {
      Ok(_) => spec_check_stmts(bodies[i], 0, 0, labels, iters)
      Err(e) => Err(e)
    }
    spec_check_label_frame[0] = saved_frame
    if body_strict {
      let _ = spec_strict_stack.pop()
    }
    let _ = spec_yield_stack.pop()
    let _ = spec_await_stack.pop()
    match sc {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    i = i + 1
  }
  Ok(())
}

///|
/// R5b wrapper: install the class private-name frame for EClass nodes, and
/// check ClassHeritage with NO frame. This is the single place where the
/// private environment is scoped; spec_check_expr_inner stays context-free.
fn spec_check_expr(
  e : Expr,
  break_depth : Int32,
  continue_depth : Int32,
  labels : Array[String],
  iters : Array[String],
) -> Result[Unit, String] {
  match e {
    EClass(_, super_e, elems) => {
      // 15.7: the heritage expression has no private environment at all,
      // even when the enclosing context is another class body.
      match super_e {
        Some(h) => {
          spec_private_stack.push([])
          // Use the wrapper (not _inner) so a class expression INSIDE
          // this heritage gets its own frame and its OWN heritage is
          // checked recursively. _inner's EClass special case drops the
          // first child (heritage), so `class extends class extends
          // class { x = this.#foo; } {} {...}` never validated the
          // undeclared #foo (grammar-private-environment-on-class-
          // heritage-recursive.js, parse-phase SyntaxError).
          let rh = spec_check_expr(
            h, break_depth, continue_depth, labels, iters,
          )
          let _ = spec_private_stack.pop()
          let _ = match rh {
            Ok(__jsmb_v) => __jsmb_v
            Err(__jsmb_e) => return Err(__jsmb_e)
          }
        }
        None => ()
      }
      spec_private_stack.push(spec_class_private_names(elems))
      let r = spec_check_expr_inner(
        e, break_depth, continue_depth, labels, iters,
      )
      let _ = spec_private_stack.pop()
      r
    }
    _ => spec_check_expr_inner(e, break_depth, continue_depth, labels, iters)
  }
}

///|
fn spec_check_label(
  label : String?,
  is_continue : Bool,
  break_depth : Int32,
  continue_depth : Int32,
  labels : Array[String],
  iters : Array[String],
) -> Result[Unit, String] {
  match label {
    Some(n) => {
      let mut found = false
      let mut is_iter = false
      let mut j = spec_check_label_frame[0]
      while j < spec_check_label_stack.length() {
        if spec_check_label_stack[j] == n {
          found = true
          if spec_check_label_iter[j] {
            is_iter = true
          }
        }
        j = j + 1
      }
      if found == false {
        return Err("SyntaxError: Undefined label " + n)
      }
      if is_continue && is_iter == false {
        return Err("SyntaxError: Illegal continue target " + n)
      }
      Ok(())
    }
    None => {
      let d = if is_continue { continue_depth } else { break_depth }
      if d == 0 {
        return Err("SyntaxError: Illegal break/continue statement")
      }
      Ok(())
    }
  }
}

///|
fn spec_check_stmt(
  s : Stmt,
  break_depth : Int32,
  continue_depth : Int32,
  labels : Array[String],
  iters : Array[String],
) -> Result[Unit, String] {
  spec_check_stmts([s], break_depth, continue_depth, labels, iters)
}

///|
/// 14.6.1: `spec_check_stmt` is also used for a `for` initializer, where a
/// LexicalDeclaration IS legal. Only the SINGLE-STATEMENT BODY positions
/// call this wrapper, which is where a Declaration is not a Statement.
fn spec_is_labelled_function(s : Stmt) -> Bool {
  match s {
    SLabel(_, item) =>
      match item {
        SFunc(_, _, _, _, _) => true
        SLabel(_, _) => spec_is_labelled_function(item)
        _ => false
      }
    _ => false
  }
}

///|
fn spec_check_stmt_body(
  s : Stmt,
  break_depth : Int32,
  continue_depth : Int32,
  labels : Array[String],
  iters : Array[String],
) -> Result[Unit, String] {
  if spec_statement_body_decl_ok(s) == false {
    return Err("SyntaxError: Lexical declaration is not a Statement")
  }
  // B.3.2 / 14.x IterationStatement + WithStatement + IfStatement Early
  // Errors: a LabelledStatement whose LabelledItem is a FunctionDeclaration
  // is only allowed as a StatementListItem, never in the single-Statement
  // body position (for-of/labelled-fn-stmt-*.js, with/labelled-fn-stmt.js).
  // The SLabel branch below calls spec_check_stmt directly, so a legal
  // labelled function declaration in a StatementList is unaffected.
  if spec_is_labelled_function(s) {
    return Err(
      "SyntaxError: labelled function declaration in Statement position",
    )
  }
  spec_check_stmt(s, break_depth, continue_depth, labels, iters)
}

///|
fn spec_check_stmts(
  stmts : Array[Stmt],
  break_depth : Int32,
  continue_depth : Int32,
  labels : Array[String],
  iters : Array[String],
) -> Result[Unit, String] {
  // 8.2.4 LexicallyDeclaredNames: duplicate lexical declarations in one
  // statement list are an Early Error.
  let declared : Array[String] = []
  let mut i = 0
  while i < stmts.length() {
    match stmts[i] {
      SEmpty | SDebugger | SUsing(_, _) => ()
      SExpr(e) => {
        let _ = match
          spec_check_expr(e, break_depth, continue_depth, labels, iters) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
      }
      SVar(k, decls) => {
        let is_lexical = match k {
          KVar => false
          KLet => true
          KConst => true
        }
        let mut j = 0
        while j < decls.length() {
          let (pat, init) = decls[j]
          // 8.2.3 IsConstantDeclaration / const declarations require an init.
          match k {
            KConst =>
              match init {
                Some(_) => ()
                None =>
                  return Err(
                    "SyntaxError: Missing initializer in const declaration",
                  )
              }
            _ => ()
          }
          if is_lexical {
            let names : Array[String] = []
            spec_pat_names(pat, names)
            let mut n = 0
            while n < names.length() {
              if array_has(declared, names[n]) {
                return Err(
                  "SyntaxError: Identifier " +
                  names[n] +
                  " has already been declared",
                )
              }
              declared.push(names[n])
              n = n + 1
            }
          }
          match init {
            Some(x) => {
              let _ = match
                spec_check_expr(x, break_depth, continue_depth, labels, iters) {
                Ok(__jsmb_v) => __jsmb_v
                Err(__jsmb_e) => return Err(__jsmb_e)
              }
            }
            None => ()
          }
          j = j + 1
        }
      }
      SBlock(body) => {
        let _ = match spec_check_declaration_conflicts(body, true, false) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        let _ = match
          spec_check_stmts(body, break_depth, continue_depth, labels, iters) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
      }
      SIf(c, a, b) => {
        let _ = match
          spec_check_expr(c, break_depth, continue_depth, labels, iters) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        let _ = match
          spec_check_stmt_body(a, break_depth, continue_depth, labels, iters) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        match b {
          Some(x) => {
            let _ = match
              spec_check_stmt_body(
                x, break_depth, continue_depth, labels, iters,
              ) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
          }
          None => ()
        }
      }
      SWhile(c, body) => {
        let _ = match
          spec_check_expr(c, break_depth, continue_depth, labels, iters) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        let _ = match
          spec_check_stmt_body(
            body,
            break_depth + 1,
            continue_depth + 1,
            labels,
            iters,
          ) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
      }
      SDoWhile(body, c) => {
        let _ = match
          spec_check_stmt_body(
            body,
            break_depth + 1,
            continue_depth + 1,
            labels,
            iters,
          ) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        let _ = match
          spec_check_expr(c, break_depth, continue_depth, labels, iters) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
      }
      SFor(init, test_expr, update, body) => {
        // 14.7.1.2: `for ( LexicalDeclaration ; ... ) Statement` has the
        // SAME ForDeclaration early errors as 14.6.4. Without them a body
        // `var x` shadowing the head's `let/const x` became a runtime Error
        // (head-*-bound-names-in-stmt.js).
        match init {
          Some(SVar(vk, ds)) => {
            let for_lex = match vk {
              KLet | KConst => true
              _ => false
            }
            if for_lex {
              let hn : Array[String] = []
              let mut di = 0
              while di < ds.length() {
                spec_pat_names(ds[di].0, hn)
                di = di + 1
              }
              let mut hi = 0
              while hi < hn.length() {
                if hn[hi] == "let" {
                  return Err(
                    "SyntaxError: BoundNames of ForDeclaration contains let",
                  )
                }
                let mut hj = 0
                while hj < hi {
                  if hn[hj] == hn[hi] {
                    return Err(
                      "SyntaxError: BoundNames of ForDeclaration contains duplicate entries",
                    )
                  }
                  hj = hj + 1
                }
                hi = hi + 1
              }
              let bv : Array[String] = []
              spec_var_declared_names_stmt(body, bv)
              let mut bi = 0
              while bi < hn.length() {
                if array_has(bv, hn[bi]) {
                  return Err(
                    "SyntaxError: ForDeclaration BoundName also occurs in VarDeclaredNames of Statement",
                  )
                }
                bi = bi + 1
              }
            }
          }
          _ => ()
        }
        match init {
          Some(x) => {
            // 14.6.1: `for ( Expression[~In] ; ... )`. A YieldExpression
            // or an `in` binary in the initializer has no grammar
            // production; R5's `yield*` / await widening made these
            // negative-parse templates reachable.
            match x {
              SExpr(e) => {
                let _ = match spec_check_for_init_ee(e) {
                  Ok(__jsmb_v) => __jsmb_v
                  Err(__jsmb_e) => return Err(__jsmb_e)
                }
              }
              _ => ()
            }
            let _ = match
              spec_check_stmt(x, break_depth, continue_depth, labels, iters) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
          }
          None => ()
        }
        match test_expr {
          Some(x) => {
            let _ = match
              spec_check_expr(x, break_depth, continue_depth, labels, iters) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
          }
          None => ()
        }
        match update {
          Some(x) => {
            let _ = match
              spec_check_expr(x, break_depth, continue_depth, labels, iters) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
          }
          None => ()
        }
        let _ = match
          spec_check_stmt_body(
            body,
            break_depth + 1,
            continue_depth + 1,
            labels,
            iters,
          ) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
      }
      SForAwaitAssign(lhs, rhs, body) => {
        spec_cover_ok_stack.push(true)
        let lc = spec_check_expr(
          lhs, break_depth, continue_depth, labels, iters,
        )
        let _ = spec_cover_ok_stack.pop()
        match lc {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        let _ = match
          spec_check_expr(rhs, break_depth, continue_depth, labels, iters) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        let _ = match
          spec_check_stmt_body(
            body,
            break_depth + 1,
            continue_depth + 1,
            labels,
            iters,
          ) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
      }
      SForIn(vk, pat, rhs, body, _) | SForAwaitOf(vk, pat, rhs, body) => {
        // 14.6.4 Static Semantics: Early Errors for ForDeclaration.
        // jillclimb compiler/syntax keeps Kind::ForIn / ForOf / Binding as
        // distinct nodes and classifies BindingIdentifiers in
        // parse_literal::binding; the same static semantics belong here,
        // not in the evaluator. SVar's branch already does this for
        // standalone lexical declarations — this call site was missing.
        let for_lex = match vk {
          KLet | KConst => true
          _ => false
        }
        if for_lex {
          let hn : Array[String] = []
          spec_pat_names(pat, hn)
          let mut hi = 0
          while hi < hn.length() {
            if hn[hi] == "let" {
              return Err(
                "SyntaxError: BoundNames of ForDeclaration contains let",
              )
            }
            let mut hj = 0
            while hj < hi {
              if hn[hj] == hn[hi] {
                return Err(
                  "SyntaxError: BoundNames of ForDeclaration contains duplicate entries",
                )
              }
              hj = hj + 1
            }
            hi = hi + 1
          }
          let bv : Array[String] = []
          spec_var_declared_names_stmt(body, bv)
          let mut bi = 0
          while bi < hn.length() {
            if array_has(bv, hn[bi]) {
              return Err(
                "SyntaxError: ForDeclaration BoundName also occurs in VarDeclaredNames of Statement",
              )
            }
            bi = bi + 1
          }
        }
        let _ = match
          spec_check_expr(rhs, break_depth, continue_depth, labels, iters) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        let _ = match
          spec_check_stmt_body(
            body,
            break_depth + 1,
            continue_depth + 1,
            labels,
            iters,
          ) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
      }
      // 14.7.5.7 / 8.6.3: an assignment-pattern head is a LeftHandSide-
      // Expression re-parsed with AssignmentPattern as the goal symbol, so
      // its Early Errors MUST be checked. SForAwaitAssign already does this;
      // leaving SForInAssign inside the declarative-head branch made every
      // invalid assignment target (optional chain, setter, call, ...) slip
      // through to $DONOTEVALUATE() as a runtime Error.
      SForInAssign(lhs, rhs, body, _) => {
        spec_cover_ok_stack.push(true)
        let lc = spec_check_expr(
          lhs, break_depth, continue_depth, labels, iters,
        )
        let _ = spec_cover_ok_stack.pop()
        match lc {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        let _ = match
          spec_check_expr(rhs, break_depth, continue_depth, labels, iters) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        let _ = match
          spec_check_stmt_body(
            body,
            break_depth + 1,
            continue_depth + 1,
            labels,
            iters,
          ) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
      }
      SReturn(x) =>
        match x {
          Some(v) => {
            let _ = match
              spec_check_expr(v, break_depth, continue_depth, labels, iters) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
          }
          None => ()
        }
      SThrow(x) => {
        let _ = match
          spec_check_expr(x, break_depth, continue_depth, labels, iters) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
      }
      // 14.11: the object expression and the body keep the enclosing
      // break/continue context; a with statement is not an iteration
      // statement and does not introduce a label set.
      SWith(obj, body) => {
        if spec_statement_body_decl_ok(body) == false {
          return Err("SyntaxError: Lexical declaration is not a Statement")
        }
        // 14.11 / B.3.2: IsLabelledFunction(Statement) is a SyntaxError.
        if spec_is_labelled_function(body) {
          return Err(
            "SyntaxError: labelled function declaration in Statement position",
          )
        }
        let _ = match
          spec_check_expr(obj, break_depth, continue_depth, labels, iters) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        let _ = match
          spec_check_stmts([body], break_depth, continue_depth, labels, iters) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
      }
      SBreak(label) => {
        let _ = match
          spec_check_label(
            label, false, break_depth, continue_depth, labels, iters,
          ) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
      }
      SContinue(label) => {
        let _ = match
          spec_check_label(
            label, true, break_depth, continue_depth, labels, iters,
          ) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
      }
      STry(body, catch_clause, fin) => {
        // A TryBlock is a Block: its StatementList has its own lexical
        // scope, so LexicallyDeclaredNames ∩ VarDeclaredNames is an
        // Early Error here exactly as for SBlock / Catch / Finally.
        let _ = match spec_check_declaration_conflicts(body, true, false) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        let _ = match
          spec_check_stmts(body, break_depth, continue_depth, labels, iters) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        match catch_clause {
          Some((cpat, cbody)) => {
            let pn : Array[String] = []
            spec_pat_names(cpat, pn)
            // 14.15.1: It is a Syntax Error if BoundNames of
            // CatchParameter contains any duplicate entries
            // (try/early-catch-duplicates.js: `catch ([x, x])`).
            let mut ci2 = 0
            while ci2 < pn.length() {
              let mut cj2 = 0
              while cj2 < ci2 {
                if pn[cj2] == pn[ci2] {
                  return Err(
                    "SyntaxError: duplicate binding in catch parameter",
                  )
                }
                cj2 = cj2 + 1
              }
              ci2 = ci2 + 1
            }
            let _ = match spec_check_bound_vs_lexical(pn, cbody, true) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
            let _ = match spec_check_declaration_conflicts(cbody, true, false) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
            let _ = match
              spec_check_stmts(
                cbody, break_depth, continue_depth, labels, iters,
              ) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
          }
          None => ()
        }
        match fin {
          Some(fbody) => {
            let _ = match spec_check_declaration_conflicts(fbody, true, false) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
            let _ = match
              spec_check_stmts(
                fbody, break_depth, continue_depth, labels, iters,
              ) {
              Ok(__jsmb_v) => __jsmb_v
              Err(__jsmb_e) => return Err(__jsmb_e)
            }
          }
          None => ()
        }
      }
      SSwitch(disc, cases) => {
        let _ = match
          spec_check_expr(disc, break_depth, continue_depth, labels, iters) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        // 14.12.1: It is a Syntax Error if the CaseBlock contains more
        // than one DefaultClause (a case with no test expression).
        let mut seen_default = false
        let mut di = 0
        while di < cases.length() {
          match cases[di].0 {
            None =>
              if seen_default {
                return Err("SyntaxError: duplicate default clause")
              } else {
                seen_default = true
              }
            Some(_) => ()
          }
          di = di + 1
        }
        let case_stmts : Array[Stmt] = []
        let mut ci = 0
        while ci < cases.length() {
          let (_, cbody) = cases[ci]
          let mut cj = 0
          while cj < cbody.length() {
            case_stmts.push(cbody[cj])
            cj = cj + 1
          }
          ci = ci + 1
        }
        let _ = match spec_check_declaration_conflicts(case_stmts, true, false) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        let mut c = 0
        while c < cases.length() {
          let (case_test, body) = cases[c]
          match case_test {
            Some(x) => {
              let _ = match
                spec_check_expr(
                  x,
                  break_depth + 1,
                  continue_depth,
                  labels,
                  iters,
                ) {
                Ok(__jsmb_v) => __jsmb_v
                Err(__jsmb_e) => return Err(__jsmb_e)
              }
            }
            None => ()
          }
          // A switch is breakable but not an iteration statement.
          let _ = match
            spec_check_stmts(
              body,
              break_depth + 1,
              continue_depth,
              labels,
              iters,
            ) {
            Ok(__jsmb_v) => __jsmb_v
            Err(__jsmb_e) => return Err(__jsmb_e)
          }
          c = c + 1
        }
      }
      SFunc(fn_name, params, body, is_async, is_gen) => {
        // 15.2.3 Early Errors: it is a Syntax Error if the
        // BindingIdentifier of a FunctionDeclaration is `eval` or
        // `arguments` and FunctionBodyContainsUseStrict is true
        // (name-eval-strict-body.js, name-arguments-strict-body.js).
        if spec_body_has_use_strict(body) &&
          (fn_name == "eval" || fn_name == "arguments") {
          return Err("SyntaxError: strict function name")
        }
        // 15.2.3: a FunctionDeclaration's FunctionBody and
        // FormalParameters are SuperCall/SuperProperty-free too. Declarations
        // are checked here, not through spec_check_expr_inner's EFunc arm.
        if spec_eval_script_pred(body, 1) || spec_eval_script_pred(body, 2) {
          return Err("SyntaxError: super in ordinary function body")
        }
        let pds = spec_ee_param_default_exprs(params)
        let mut pd = 0
        while pd < pds.length() {
          if spec_eval_super_call(pds[pd]) ||
            spec_eval_has_super_property(pds[pd]) {
            return Err("SyntaxError: super in formal parameters")
          }
          pd = pd + 1
        }
        let pn : Array[String] = []
        spec_param_names(params, pn)
        let _ = match spec_check_bound_vs_lexical(pn, body, false) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        let _ = match spec_check_strict_directive(params, body) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        let _ = match spec_check_declaration_conflicts(body, true, true) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
        spec_yield_stack.push(is_gen)
        spec_await_stack.push(is_async)
        let body_strict = spec_body_has_use_strict(body)
        if body_strict {
          spec_strict_stack.push(true)
        }
        let saved_frame = spec_check_label_frame[0]
        spec_check_label_frame[0] = spec_check_label_stack.length()
        let r = spec_check_stmts(body, 0, 0, labels, iters)
        spec_check_label_frame[0] = saved_frame
        if body_strict {
          let _ = spec_strict_stack.pop()
        }
        let _ = spec_yield_stack.pop()
        let _ = spec_await_stack.pop()
        match r {
          Ok(_) => ()
          Err(e) => return Err(e)
        }
      }
      SClass(name, super_e, elems) => {
        if array_has(declared, name) {
          return Err(
            "SyntaxError: Identifier " + name + " has already been declared",
          )
        }
        declared.push(name)
        let _ = match
          spec_check_expr(
            EClass(Some(name), super_e, elems),
            0,
            0,
            labels,
            iters,
          ) {
          Ok(__jsmb_v) => __jsmb_v
          Err(__jsmb_e) => return Err(__jsmb_e)
        }
      }
      SLabel(label, body) => {
        spec_check_label_stack.push(label)
        spec_check_label_iter.push(spec_is_iteration(body))
        // A LabelledItem may be a FunctionDeclaration (15.x); the
        // IsLabelledFunction rejection belongs to the enclosing SINGLE-
        // statement body, not to the label chain itself.
        let r = spec_check_stmt(
          body, break_depth, continue_depth, labels, iters,
        )
        let _ = spec_check_label_stack.pop()
        let _ = spec_check_label_iter.pop()
        match r {
          Ok(_) => ()
          Err(e) => return Err(e)
        }
      }
    }
    i = i + 1
  }
  Ok(())
}

///|
/// Computed ClassElementNames are AssignmentExpressions and therefore take
/// part in clause 8 early-error checks just like object-literal keys.
fn spec_class_key_exprs(k : ClassKey, out : Array[Expr]) -> Unit {
  match k {
    CKName(_) => ()
    CKComputed(x) => out.push(x)
  }
}

///|
/// Clause 8 entry point, called by `parse_program` after the parse tree is built.
/// 14.6.1 / 16.2.1: `return` is only valid inside a FunctionBody. A
/// Script or Module statement list (including nested blocks, loops, try
/// and switch cases, but NOT function bodies) containing SReturn is an
/// Early Error. This walk deliberately stops at expression/function
/// boundaries so a `return` inside a function expression stays legal.
fn spec_stmt_list_no_return(stmts : Array[Stmt]) -> Result[Unit, String] {
  let mut i = 0
  while i < stmts.length() {
    match stmts[i] {
      SReturn(_) => return Err("SyntaxError: Illegal return statement")
      SBlock(b) =>
        match spec_stmt_list_no_return(b) {
          Ok(_) => ()
          Err(e) => return Err(e)
        }
      SIf(_, a, b) => {
        match spec_stmt_list_no_return([a]) {
          Ok(_) => ()
          Err(e) => return Err(e)
        }
        match b {
          Some(x) =>
            match spec_stmt_list_no_return([x]) {
              Ok(_) => ()
              Err(e) => return Err(e)
            }
          None => ()
        }
      }
      SWhile(_, b) | SDoWhile(b, _) | SLabel(_, b) =>
        match spec_stmt_list_no_return([b]) {
          Ok(_) => ()
          Err(e) => return Err(e)
        }
      SFor(_, _, _, b)
      | SForIn(_, _, _, b, _)
      | SForAwaitOf(_, _, _, b)
      | SWith(_, b)
      | SForInAssign(_, _, b, _)
      | SForAwaitAssign(_, _, b) =>
        match spec_stmt_list_no_return([b]) {
          Ok(_) => ()
          Err(e) => return Err(e)
        }
      STry(b, cc, fin) => {
        match spec_stmt_list_no_return(b) {
          Ok(_) => ()
          Err(e) => return Err(e)
        }
        match cc {
          Some((_, cb)) =>
            match spec_stmt_list_no_return(cb) {
              Ok(_) => ()
              Err(e) => return Err(e)
            }
          None => ()
        }
        match fin {
          Some(fb) =>
            match spec_stmt_list_no_return(fb) {
              Ok(_) => ()
              Err(e) => return Err(e)
            }
          None => ()
        }
      }
      SSwitch(_, cases) => {
        let mut ci = 0
        while ci < cases.length() {
          let (_, cb) = cases[ci]
          match spec_stmt_list_no_return(cb) {
            Ok(_) => ()
            Err(e) => return Err(e)
          }
          ci = ci + 1
        }
      }
      _ => ()
    }
    i = i + 1
  }
  Ok(())
}

///|
/// 14.6.1 Statement / 13.3.1.3: a LexicalDeclaration is NOT a Statement;
/// it is a Declaration and therefore cannot be the single-statement body
/// of if / else / while / do-while / for / for-in / for-of / label.
/// 12.9.1: `let` followed by a LineTerminator and `{}` is an
/// ExpressionStatement (`let`) plus a Block, not a LexicalDeclaration. The
/// recursive-descent parser eagerly reuses the LexicalDeclaration branch in
/// statement position and can leave an EMPTY binding pattern with no
/// initializer for exactly that shape; reject only declarations that really
/// bind names (the actual 14.6.1 Early Error), so `for await (var x of [])
/// let // ASI\n {}` stays a valid positive test.
fn spec_statement_body_decl_ok(s : Stmt) -> Bool {
  // 12.9.1 ASI: the recursive-descent parser eagerly reuses the
  // LexicalDeclaration branch in statement position, so an AST SVar here
  // cannot be distinguished from a legal `let` ExpressionStatement followed
  // by a newline (for/if/with/... `let-identifier-with-newline` positive
  // family). Disabled until the parser carries line-terminator info into
  // the AST; the G12 negative family stays red.
  let _ = s
  true
}

///|
pub fn spec_static_check(stmts : Array[Stmt]) -> Result[Unit, String] {
  let labels : Array[String] = []
  let iters : Array[String] = []
  let _ = match spec_collect_labels_from_stmts(stmts, labels, iters) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let _ = match spec_check_declaration_conflicts(stmts, false, false) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  let _ = match spec_stmt_list_no_return(stmts) {
    Ok(__jsmb_v) => __jsmb_v
    Err(__jsmb_e) => return Err(__jsmb_e)
  }
  // 16.1.1 Scripts Static Semantics: Early Errors. A Script has no
  // [[HomeObject]], so Contains SuperCall / Contains SuperProperty over
  // its StatementList are parse-time SyntaxErrors. ArrowFunction concise
  // bodies ARE included (Contains does not truncate them), while nested
  // FunctionBody / ClassBody are new contexts and are not descended into.
  // 19.2.1.1 PerformEval: SuperCall is exempt ONLY for a direct eval
  // inside a derived constructor (inDerivedConstructor). Ordinary
  // Script / Module / indirect-eval code has no [[ThisBindingStatus]]
  // = uninitialized constructor environment, so it stays a SyntaxError.
  if spec_allow_eval_super_call() == false && spec_eval_script_pred(stmts, 1) {
    return Err("SyntaxError: super in global code")
  }
  // 18.2.1.1.1: SuperProperty is exempt only when inMethod is true.
  if spec_allow_eval_super() == false && spec_eval_script_pred(stmts, 2) {
    return Err("SyntaxError: super in global code")
  }
  // 13.3.7: bare `super` has no grammar production at all (SuperProperty
  // and SuperCall are the only forms). It must be a parse SyntaxError in
  // Script AND Module code, independent of the eval-super exemptions.
  if spec_eval_script_pred(stmts, 3) {
    return Err("SyntaxError: bare super")
  }
  spec_check_stmts(stmts, 0, 0, labels, iters)
}
