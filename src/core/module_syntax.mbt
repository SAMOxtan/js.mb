/// ECMA-262 17th edition (ES2026), 16.2.1.1 Module Early Errors and
/// 16.2.1.6 ParseModule. This file owns ONLY the static semantics of a
/// Module; the grammar lives in parser.mbt, the record types in ast.mbt,
/// and the four-phase linker / evaluator (P3-S2..S5) will consume the very
/// same records without re-walking the syntax tree.

///|
fn ms_contains(xs : Array[String], s : String) -> Bool {
  let mut i = 0
  while i < xs.length() {
    if xs[i] == s {
      return true
    }
    i = i + 1
  }
  false
}

///|
/// Insertion sort on a copy — the summary must be deterministic, and source
/// order is not an invariant of the module graph.
fn ms_sorted(xs : Array[String]) -> Array[String] {
  let out : Array[String] = []
  let mut i = 0
  while i < xs.length() {
    out.push(xs[i])
    i = i + 1
  }
  let mut k = 1
  while k < out.length() {
    let key = out[k]
    let mut j = k - 1
    while j >= 0 && str_lt(key, out[j]) {
      out[j + 1] = out[j]
      j = j - 1
    }
    out[j + 1] = key
    k = k + 1
  }
  out
}

///|
fn ms_join(xs : Array[String], sep : String) -> String {
  let mut out = ""
  let mut i = 0
  while i < xs.length() {
    if i > 0 {
      out = out + sep
    }
    out = out + xs[i]
    i = i + 1
  }
  out
}

///|
/// BoundNames of ModuleItemList (8.2.1) plus the local names introduced by
/// import declarations. ParseModule step 8 checks local export entries
/// against exactly this set, so a re-export of an import binding is legal.
fn ms_bound_names(syn : ModuleSyntax) -> Array[String] {
  let out : Array[String] = []
  let lex : Array[String] = []
  let fnames : Array[String] = []
  // 16.2 ModuleItemList: a top-level HoistableDeclaration is a LEXICAL
  // declaration (unlike Script top level, where it is var-scoped).
  spec_lexically_declared_names(syn.body, lex, fnames, true)
  let mut i = 0
  while i < lex.length() {
    out.push(lex[i])
    i = i + 1
  }
  i = 0
  while i < fnames.length() {
    out.push(fnames[i])
    i = i + 1
  }
  spec_var_declared_names_stmts(syn.body, out)
  // 14.3.1 / 16.2.1: a UsingDeclaration binds lexical names too.
  // Neither spec_lexically_declared_names nor
  // spec_var_declared_names_stmts walks SUsing, so `export { resource }`
  // after a top-level `using resource = ...` was rejected as undefined.
  let mut ui = 0
  while ui < syn.body.length() {
    match syn.body[ui] {
      SUsing(_, decls) => {
        let mut di = 0
        while di < decls.length() {
          let (n, _) = decls[di]
          if n.length() > 0 && ms_contains(out, n) == false {
            out.push(n)
          }
          di = di + 1
        }
      }
      _ => ()
    }
    ui = ui + 1
  }
  i = 0
  while i < syn.import_entries.length() {
    let n = syn.import_entries[i].local_name
    if n.length() > 0 && ms_contains(out, n) == false {
      out.push(n)
    }
    i = i + 1
  }
  match syn.default_export {
    Some(DEDeclaration(n)) =>
      if n.length() > 0 && ms_contains(out, n) == false {
        out.push(n)
      }
    // 16.2.1.4 `export default AssignmentExpression` creates the synthetic
    // immutable `*default*` binding in ParseModule, so step 8 must see it.
    Some(DEExpression(_)) =>
      if ms_contains(out, "*default*") == false {
        out.push("*default*")
      }
    None => ()
  }
  out
}

///|
/// 16.2.1.1 Early Errors, then ParseModule step 8. Everything here is a
/// *static* SyntaxError (phase=parse); no runtime behaviour is decided.
fn module_early_check(syn : ModuleSyntax) -> Result[Unit, String] {
  // 1. "It is a Syntax Error if the BoundNames of ImportDeclaration
  //    contains any duplicate entries." Applies across the whole module.
  let imports : Array[String] = []
  let mut i = 0
  while i < syn.import_entries.length() {
    let n = syn.import_entries[i].local_name
    if n.length() > 0 {
      if ms_contains(imports, n) {
        return Err("duplicate import binding '" + n + "'")
      }
      imports.push(n)
    }
    i = i + 1
  }

  // 2. "It is a Syntax Error if the ExportedNames of ExportClause contains
  //    any duplicate entries." `export *` contributes no exported name.
  //    `export default` contributes the name "default", so two defaults are
  //    caught by the same check.
  let exported : Array[String] = []
  i = 0
  while i < syn.local_export_entries.length() {
    let n = syn.local_export_entries[i].export_name
    if ms_contains(exported, n) {
      return Err("duplicate export of '" + n + "'")
    }
    exported.push(n)
    i = i + 1
  }
  i = 0
  while i < syn.indirect_export_entries.length() {
    let n = syn.indirect_export_entries[i].export_name
    if ms_contains(exported, n) {
      return Err("duplicate export of '" + n + "'")
    }
    exported.push(n)
    i = i + 1
  }

  // 3. "It is a Syntax Error if any element of the BoundNames of
  //    ImportDeclaration also occurs in the LexicallyDeclaredNames of
  //    ModuleItemList."
  let lex : Array[String] = []
  let fnames : Array[String] = []
  spec_lexically_declared_names(syn.body, lex, fnames, true)
  // 16.2.1.4: LexicallyDeclaredNames of ModuleItemList must contain no
  // duplicates. At module top level HoistableDeclarations are lexical
  // too, so their names join `lex` for this check (fnames is the parallel
  // list used by step 3 below).
  let lex_all : Array[String] = []
  let mut li = 0
  while li < lex.length() {
    if ms_contains(lex_all, lex[li]) {
      return Err("duplicate lexical declaration '" + lex[li] + "'")
    }
    lex_all.push(lex[li])
    li = li + 1
  }
  li = 0
  while li < fnames.length() {
    if ms_contains(lex_all, fnames[li]) {
      return Err("duplicate lexical declaration '" + fnames[li] + "'")
    }
    lex_all.push(fnames[li])
    li = li + 1
  }
  // 16.2.1.1: no LexicallyDeclaredName may also occur in
  // VarDeclaredNames of ModuleItemList. Module-level HoistableDeclarations
  // are lexical (already in lex_all), while `var` contributes only here.
  let vnames : Array[String] = []
  spec_var_declared_names_stmts(syn.body, vnames)
  let mut vi = 0
  while vi < vnames.length() {
    if ms_contains(lex_all, vnames[vi]) {
      return Err("var/lexical declaration conflict '" + vnames[vi] + "'")
    }
    vi = vi + 1
  }
  i = 0
  while i < imports.length() {
    if ms_contains(lex, imports[i]) || ms_contains(fnames, imports[i]) {
      return Err(
        "import binding '" +
        imports[i] +
        "' conflicts with a lexical declaration",
      )
    }
    i = i + 1
  }

  // 4. ParseModule step 8: a *local* export entry must name a binding that
  //    actually exists in this module (or was imported). Indirect entries
  //    resolve against the other module at link time, not here.
  let bound = ms_bound_names(syn)
  i = 0
  while i < syn.local_export_entries.length() {
    let e = syn.local_export_entries[i]
    if e.module_request.length() == 0 &&
      e.local_name.length() > 0 &&
      ms_contains(bound, e.local_name) == false {
      return Err("export '" + e.local_name + "' is not defined in module")
    }
    i = i + 1
  }
  Ok(())
}

///|
/// 12.7.2 / 16.2.1.1: `await` is a reserved word in Module code. It may
/// appear as the AwaitExpression keyword (EAwait), but never as an
/// IdentifierReference or a BindingIdentifier. Node's vm.SourceTextModule
/// rejects `var await;` at parse time; so must ParseModule.
fn ms_expr_has_await_ident(e : Expr) -> Bool {
  match e {
    EIdent(n) => n == "await"
    _ => {
      let kids = spec_expr_children(e)
      let mut i = 0
      while i < kids.length() {
        if ms_expr_has_await_ident(kids[i]) {
          return true
        }
        i = i + 1
      }
      false
    }
  }
}

///|
fn ms_pats_have_await(pats : Array[Pat]) -> Bool {
  let mut i = 0
  while i < pats.length() {
    let names = spec_bound_names(pats[i])
    let mut j = 0
    while j < names.length() {
      if names[j] == "await" {
        return true
      }
      j = j + 1
    }
    i = i + 1
  }
  false
}

///|
fn ms_stmt_has_await_ident(s : Stmt) -> Bool {
  match s {
    SExpr(e) => ms_expr_has_await_ident(e)
    SVar(_, decls) => {
      let mut i = 0
      while i < decls.length() {
        let (pat, init) = decls[i]
        let pats : Array[Pat] = [pat]
        if ms_pats_have_await(pats) {
          return true
        }
        match init {
          Some(e) => if ms_expr_has_await_ident(e) { return true }
          None => ()
        }
        i = i + 1
      }
      false
    }
    SBlock(xs) => ms_stmts_have_await_ident(xs)
    STry(xs, catch_clause, fin) => {
      if ms_stmts_have_await_ident(xs) {
        return true
      }
      match catch_clause {
        Some((pat, block)) => {
          let pats : Array[Pat] = [pat]
          if ms_pats_have_await(pats) || ms_stmts_have_await_ident(block) {
            return true
          }
        }
        None => ()
      }
      match fin {
        Some(x) => ms_stmts_have_await_ident(x)
        None => false
      }
    }
    SIf(c, a, b) => {
      if ms_expr_has_await_ident(c) || ms_stmt_has_await_ident(a) {
        return true
      }
      match b {
        Some(x) => ms_stmt_has_await_ident(x)
        None => false
      }
    }
    SWhile(c, body) =>
      ms_expr_has_await_ident(c) || ms_stmt_has_await_ident(body)
    SDoWhile(body, c) =>
      ms_expr_has_await_ident(c) || ms_stmt_has_await_ident(body)
    SFor(init, cond, update, body) => {
      match init {
        Some(x) => if ms_stmt_has_await_ident(x) { return true }
        None => ()
      }
      match cond {
        Some(x) => if ms_expr_has_await_ident(x) { return true }
        None => ()
      }
      match update {
        Some(x) => if ms_expr_has_await_ident(x) { return true }
        None => ()
      }
      ms_stmt_has_await_ident(body)
    }
    SForIn(_, pat, rhs, body, _) | SForAwaitOf(_, pat, rhs, body) => {
      let pats : Array[Pat] = [pat]
      ms_pats_have_await(pats) ||
      ms_expr_has_await_ident(rhs) ||
      ms_stmt_has_await_ident(body)
    }
    SForAwaitAssign(lhs, rhs, body) | SForInAssign(lhs, rhs, body, _) =>
      ms_expr_has_await_ident(lhs) ||
      ms_expr_has_await_ident(rhs) ||
      ms_stmt_has_await_ident(body)
    SReturn(x) =>
      match x {
        Some(e) => ms_expr_has_await_ident(e)
        None => false
      }
    SThrow(e) => ms_expr_has_await_ident(e)
    SWith(obj, body) =>
      ms_expr_has_await_ident(obj) || ms_stmt_has_await_ident(body)
    SSwitch(disc, cases) => {
      if ms_expr_has_await_ident(disc) {
        return true
      }
      let mut i = 0
      while i < cases.length() {
        let (case_test, body) = cases[i]
        match case_test {
          Some(e) => if ms_expr_has_await_ident(e) { return true }
          None => ()
        }
        if ms_stmts_have_await_ident(body) {
          return true
        }
        i = i + 1
      }
      false
    }
    SLabel(_, body) => ms_stmt_has_await_ident(body)
    // Function / class bodies are Function code, but `await` is still a
    // reserved word in a non-async nested function. Nested expressions are
    // checked; nested declaration names are covered by spec_static_check.
    SFunc(_, _, body, _, _) => ms_stmts_have_await_ident(body)
    SClass(_, _, _) => false
    SUsing(_, _) | SEmpty | SDebugger | SBreak(_) | SContinue(_) => false
  }
}

///|
fn ms_stmts_have_await_ident(stmts : Array[Stmt]) -> Bool {
  let mut i = 0
  while i < stmts.length() {
    if ms_stmt_has_await_ident(stmts[i]) {
      return true
    }
    i = i + 1
  }
  false
}

///|
fn ms_check_module_reserved(syn : ModuleSyntax) -> Result[Unit, String] {
  let mut i = 0
  while i < syn.import_entries.length() {
    if syn.import_entries[i].local_name == "await" {
      return Err("'await' is a reserved identifier in module code")
    }
    i = i + 1
  }
  i = 0
  while i < syn.local_export_entries.length() {
    if syn.local_export_entries[i].local_name == "await" {
      return Err("'await' is a reserved identifier in module code")
    }
    i = i + 1
  }
  if ms_stmts_have_await_ident(syn.body) {
    return Err("'await' is a reserved identifier in module code")
  }
  Ok(())
}

///|
/// [[HasTopLevelAwait]] (16.2.1.6 step 5). Descend through expressions but
/// NEVER into function / arrow / class bodies: `await` there belongs to an
/// async context, not to the module's top level.
fn ms_expr_has_tla(e : Expr) -> Bool {
  match e {
    EAwait(_) => true
    EFunc(_, _, _, _, _) | EArrow(_, _, _) | EClass(_, _, _) => false
    _ => {
      let kids = spec_expr_children(e)
      let mut i = 0
      while i < kids.length() {
        if ms_expr_has_tla(kids[i]) {
          return true
        }
        i = i + 1
      }
      false
    }
  }
}

///|
fn ms_stmts_have_tla(stmts : Array[Stmt]) -> Bool {
  let mut i = 0
  while i < stmts.length() {
    if ms_stmt_has_tla(stmts[i]) {
      return true
    }
    i = i + 1
  }
  false
}

///|
/// Option projections kept as separate total functions: a nested `match`
/// used as an expression inside another `match` arm is fragile in moonc
/// v1.0.0-rc2, and a flat statement layer is easier to audit anyway.
fn ms_opt_expr_has_tla(o : Expr?) -> Bool {
  match o {
    Some(e) => ms_expr_has_tla(e)
    None => false
  }
}

///|
fn ms_opt_stmt_has_tla(o : Stmt?) -> Bool {
  match o {
    Some(x) => ms_stmt_has_tla(x)
    None => false
  }
}

///|
fn ms_opt_stmts_have_tla(o : Array[Stmt]?) -> Bool {
  match o {
    Some(x) => ms_stmts_have_tla(x)
    None => false
  }
}

///|
fn ms_catch_has_tla(o : (Pat, Array[Stmt])?) -> Bool {
  match o {
    Some((_, block)) => ms_stmts_have_tla(block)
    None => false
  }
}

///|
fn ms_stmt_has_tla(s : Stmt) -> Bool {
  match s {
    SExpr(e) => ms_expr_has_tla(e)
    SVar(_, decls) => {
      let mut i = 0
      while i < decls.length() {
        let (_, init) = decls[i]
        if ms_opt_expr_has_tla(init) {
          return true
        }
        i = i + 1
      }
      false
    }
    SBlock(xs) => ms_stmts_have_tla(xs)
    STry(xs, catch_clause, fin) => {
      if ms_stmts_have_tla(xs) {
        return true
      }
      if ms_catch_has_tla(catch_clause) {
        return true
      }
      ms_opt_stmts_have_tla(fin)
    }
    SIf(c, a, b) => {
      if ms_expr_has_tla(c) {
        return true
      }
      if ms_stmt_has_tla(a) {
        return true
      }
      ms_opt_stmt_has_tla(b)
    }
    SWhile(c, body) => {
      if ms_expr_has_tla(c) {
        return true
      }
      ms_stmt_has_tla(body)
    }
    SDoWhile(body, c) => {
      if ms_expr_has_tla(c) {
        return true
      }
      ms_stmt_has_tla(body)
    }
    SFor(init, cond, update, body) => {
      if ms_opt_stmt_has_tla(init) {
        return true
      }
      if ms_opt_expr_has_tla(cond) {
        return true
      }
      if ms_opt_expr_has_tla(update) {
        return true
      }
      ms_stmt_has_tla(body)
    }
    SForIn(_, _, rhs, body, _) | SForAwaitOf(_, _, rhs, body) => {
      if ms_expr_has_tla(rhs) {
        return true
      }
      ms_stmt_has_tla(body)
    }
    SForAwaitAssign(lhs, rhs, body) | SForInAssign(lhs, rhs, body, _) =>
      ms_expr_has_tla(lhs) || ms_expr_has_tla(rhs) || ms_stmt_has_tla(body)
    SReturn(x) => ms_opt_expr_has_tla(x)
    SThrow(x) => ms_expr_has_tla(x)
    SWith(obj, body) => ms_expr_has_tla(obj) || ms_stmt_has_tla(body)
    SSwitch(disc, cases) => {
      if ms_expr_has_tla(disc) {
        return true
      }
      let mut i = 0
      while i < cases.length() {
        let (case_test, body) = cases[i]
        if ms_opt_expr_has_tla(case_test) {
          return true
        }
        if ms_stmts_have_tla(body) {
          return true
        }
        i = i + 1
      }
      false
    }
    SLabel(_, body) => ms_stmt_has_tla(body)
    // Function / class bodies are NOT module top-level evaluation.
    SFunc(_, _, _, _, _) => false
    SClass(_, _, _) => false
    SEmpty | SUsing(_, _) => false
    SDebugger => false
    SBreak(_) => false
    SContinue(_) => false
  }
}

///|
/// A deterministic, order-independent summary of the ParseModule records.
/// This is a *syntax* report, never an evaluation result: the host exposes it
/// through `goal_syntax` so a module-goal test can never be mistaken for a
/// passing execution while ModuleEvaluation is still absent (P3-S3).
fn module_summary(syn : ModuleSyntax) -> String {
  let reqs : Array[String] = []
  let mut i = 0
  while i < syn.requests.length() {
    reqs.push(syn.requests[i])
    i = i + 1
  }
  let imps : Array[String] = []
  i = 0
  while i < syn.import_entries.length() {
    let e = syn.import_entries[i]
    if e.local_name.length() > 0 {
      imps.push(e.local_name + "<-" + e.import_name + "@" + e.module_request)
    }
    i = i + 1
  }
  let exps : Array[String] = []
  i = 0
  while i < syn.local_export_entries.length() {
    exps.push(syn.local_export_entries[i].export_name)
    i = i + 1
  }
  i = 0
  while i < syn.indirect_export_entries.length() {
    let e = syn.indirect_export_entries[i]
    exps.push(e.export_name + "<-" + e.import_name + "@" + e.module_request)
    i = i + 1
  }
  let stars : Array[String] = []
  i = 0
  while i < syn.star_export_entries.length() {
    stars.push(syn.star_export_entries[i])
    i = i + 1
  }
  let def = match syn.default_export {
    Some(_) => "1"
    None => "0"
  }
  let tla = if syn.has_top_level_await { "1" } else { "0" }
  "req=" +
  ms_join(ms_sorted(reqs), ",") +
  "|import=" +
  ms_join(ms_sorted(imps), ",") +
  "|export=" +
  ms_join(ms_sorted(exps), ",") +
  "|star=" +
  ms_join(ms_sorted(stars), ",") +
  "|default=" +
  def +
  "|tla=" +
  tla
}
