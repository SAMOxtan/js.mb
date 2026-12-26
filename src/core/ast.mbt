///|
/// ECMAScript syntax tree: ES5 core plus ES2015..ES2022 syntax forms.
/// Each layer of the engine talks to the next one only through these nodes and
/// the small set of functions exposed in parser / engine.
pub(all) enum Lit {
  LNull
  LBool(Bool)
  LNum(Double)
  LBigInt(String)
  LStr(String)
  LRegex(String, String)
}

///|

///|
/// 15.6 UniqueFormalParameters / 8.6.2 BindingElement — a formal parameter is
/// NOT just a BindingIdentifier: it may be an ArrayBindingPattern or
/// ObjectBindingPattern, with an optional Initializer and a rest pattern.
/// The old three-variant form rejected every destructuring parameter with
/// `expected ')' but found '['`, which is the single largest parse failure
/// cluster in the CI manifest (class/object function-forms templates).
pub(all) enum Param {
  PSimple(String)
  PDefault(String, Expr)
  PRest(String)
  PPattern(Pat)
  PPatternDefault(Pat, Expr)
  PRestPattern(Pat)
}

///|
pub(all) enum Pat {
  PatIdent(String)
  PatDefault(Pat, Expr)
  PatArray(Array[Pat], Pat?)
  PatObject(Array[(PatKey, Pat)], Pat?)
}

///|
/// 13.3.3 / 8.6.2: a BindingProperty's PropertyName may be a
/// ComputedPropertyName, whose Expression is evaluated (then ToPropertyKey)
/// during BindingInitialization / DestructuringAssignmentEvaluation. Keeping
/// the Expr in the AST — rather than folding it into a String — preserves
/// that observable evaluation order (including abrupt completions).
pub(all) enum PatKey {
  PKName(String)
  PKComputed(Expr)
}

///|

///|
/// 15.6 Method Definitions. The four productions differ in the function
/// object they create (10.2 / 27.4 / 27.5); the parser records the kind here
/// instead of silently dropping `async` / `*` prefixes, so the evaluator can
/// supply the right creation algorithm as each tier is implemented.
pub(all) enum MethodKind {
  MKPlain
  MKGenerator
  MKAsync
  MKAsyncGenerator
}

///|
pub(all) enum Prop {
  PropKV(String, Expr)
  PropComputed(Expr, Expr)
  PropMethod(String, Array[Param], Array[Stmt], MethodKind)
  /// 12.2.6 PropertyDefinition :: get/set PropertyName ( FormalParameters ) { FunctionBody }
  /// Bool is true for a getter, false for a setter.
  PropAccessor(String, Bool, Array[Param], Array[Stmt])
  /// 12.2.6: `get [ AssignmentExpression ] ( ... ) { ... }`. The key is an
  /// expression, not a string, because ToPropertyKey happens once at object
  /// creation (and the expression may have side effects / throw).
  PropComputedAccessor(Expr, Bool, Array[Param], Array[Stmt])
  /// 12.2.6 / 15.6: `[ AssignmentExpression ] ( UniqueFormalParameters ) { FunctionBody }`
  /// — a computed MethodDefinition, distinct from a computed data property
  /// (which requires `:`) and from a computed accessor (get/set prefix).
  PropComputedMethod(Expr, Array[Param], Array[Stmt], MethodKind)
  PropSpread(Expr)
}

///|
pub(all) enum ArrowBody {
  ABExpr(Expr)
  ABBlock(Array[Stmt])
}

///|
/// 15.8 ClassElementName: a literal PropertyName or a computed
/// `[ AssignmentExpression ]`. Keeping the expression (rather than a
/// pre-stringified key) preserves per-class-evaluation ToPropertyKey
/// semantics and lets clause 8 walk the key expression for early errors.
pub(all) enum ClassKey {
  CKName(String)
  CKComputed(Expr)
}

///|
pub(all) enum ClassElem {
  /// CEMethod(key, params, body, is_static, method_kind)
  CEMethod(ClassKey, Array[Param], Array[Stmt], Bool, MethodKind)
  CEField(ClassKey, Expr?, Bool)
  /// CEAccessor(key, is_get, params, body, is_static). 15.7: getters and
  /// setters are accessor descriptors on the prototype, not methods.
  CEAccessor(ClassKey, Bool, Array[Param], Array[Stmt], Bool)
  CEStaticBlock(Array[Stmt])
  /// Decorators (ES2026). A DecoratorList precedes a ClassDeclaration /
  /// ClassExpression or a ClassElement; its expressions are evaluated once
  /// at class-definition evaluation time, in source order, before the
  /// corresponding element is installed. Carried as a ClassElem so keys[],
  /// the early-error walkers and the evaluator all see one ordered stream.
  CEDecoratorList(Array[Expr])
}

///|
pub(all) enum Expr {
  ELit(Lit)
  /// Untagged TemplateLiteral: cooked quasis + substitution expressions.
  ETemplate(Array[String], Array[Expr])
  /// 13.3.11 TaggedTemplate: tag expression, cooked quasis, raw quasis and
  /// substitution expressions. The evaluator builds a TemplateStringsArray
  /// (with its own `raw`) and calls the tag with it as the first argument.
  /// 13.3.11.2 [[Site]]: parse-node identity for the realm TemplateMap.
  ETaggedTemplate(Expr, Array[String], Array[String], Array[Expr], Int32)
  EIdent(String)
  EThis
  EArray(Array[Expr])
  EHole
  ESpread(Expr)
  EObject(Array[Prop])
  EFunc(String?, Array[Param], Array[Stmt], Bool, Bool)
  EArrow(Array[Param], ArrowBody, Bool)
  EClass(String?, Expr?, Array[ClassElem])
  EUnary(String, Expr)
  EUpdate(String, Expr, Bool)
  EBinary(String, Expr, Expr)
  EAssign(String, Expr, Expr)
  ECond(Expr, Expr, Expr)
  ECall(Expr, Array[Expr], Bool)
  ENew(Expr, Array[Expr])
  EMember(Expr, String)
  EIndex(Expr, Expr)
  EOptMember(Expr, String)
  EOptIndex(Expr, Expr)
  EYield(Expr?)
  /// 15.5 `yield * AssignmentExpression` (YieldExpression with delegate).
  /// Kept distinct from EYield so the evaluator / early-error walker can
  /// tell delegation apart; generator iteration is an open capability but
  /// the syntax must parse and be statically checked.
  EYieldStar(Expr)
  EAwait(Expr)
  /// 13.3.10 ImportCall: `import ( AssignmentExpression [, AssignmentExpression] )`
  /// and `import . source ( ... )`. Legal in BOTH Script and Module goals.
  /// Fields: specifier expression, optional options expression, and the
  /// import phase ("evaluation" or "source") of 13.3.10.1 / 13.3.10.2.
  EImportCall(Expr, Expr?, String)
  /// 13.3.9 / 16.2.1.9 `import.meta` MetaProperty. Legal only in Module
  /// code; the host supplies the URL through a hook (P3-S6).
  EImportMeta
  /// 13.3.8 `new.target` MetaProperty: reads [[NewTarget]] from the nearest
  /// function environment record. Legal only in function code (or a direct
  /// eval inheriting such a context); enforced by the parser's function
  /// depth counter, not by a post-hoc string check.
  ENewTarget
  /// 15.7 ClassFieldDefinition initializer: evaluated in an implicit
  /// function whose [[NewTarget]] is undefined. The engine inlines field
  /// initializers into the constructor body, so this wrapper establishes
  /// that distinct execution context for `new.target`, arrow functions
  /// created there, and direct eval.
  EFieldInit(Expr, Array[String])
  ESeq(Array[Expr])
}

/// 16.2.1.5 Source Text Module Record — the *syntactic* product of
/// ParseModule (16.2.1.6). Each field maps 1:1 onto a record the linker
/// consumes in P3-S2; the parser emits no temporary "syntax sugar" form that
/// would have to be re-walked later. Keeping the record here (next to the
/// other AST types) is what stops module knowledge leaking into the runtime.

///|
/// ImportEntry Record: [[ModuleRequest]], [[ImportName]], [[LocalName]].
/// `import_name` is "*" for a namespace import and "default" for a default
/// import; an empty `local_name` marks a side-effect-only import.
pub(all) struct ImportEntry {
  module_request : String
  import_name : String
  local_name : String
  /// Import Defer proposal: this namespace import is `import defer * as ns`.
  deferred : Bool
}

///|
/// ExportEntry Record: [[ExportName]], [[ModuleRequest]], [[ImportName]],
/// [[LocalName]]. Empty `module_request` == a local export; `import_name`
/// "*" with a non-empty request == `export * as ns from "mod"`.
pub(all) struct ExportEntry {
  export_name : String
  module_request : String
  import_name : String
  local_name : String
}

///|
/// `export default` needs one extra piece of runtime information beyond its
/// ExportEntry: an AssignmentExpression form must create a `*default*`
/// immutable binding, while a declaration form already has a local name.
pub(all) enum DefaultExport {
  DEExpression(Expr)
  DEDeclaration(String)
}

///|
pub(all) struct ModuleSyntax {
  /// ModuleItemList stripped of import/export declarations. These are the
  /// statements ModuleEvaluation (P3-S3) executes.
  body : Array[Stmt]
  /// [[RequestedModules]], in source order (duplicates are legal; resolution
  /// deduplicates by (referrer, specifier) in P3-S2).
  requests : Array[String]
  /// Specifiers requested through `import defer * as ns from "..."`. They
  /// are still LINKED, but must not join the synchronous evaluation graph.
  deferred_requests : Array[String]
  /// Parallel to `requests`: TRUE only for the request emitted by an
  /// `import defer` declaration. A specifier may appear BOTH deferred and
  /// eager, in which case only the eager occurrence joins evaluation.
  deferred_request_flags : Array[Bool]
  import_entries : Array[ImportEntry]
  local_export_entries : Array[ExportEntry]
  indirect_export_entries : Array[ExportEntry]
  /// specifiers for `export * from "mod"` ([[StarExportEntries]])
  star_export_entries : Array[String]
  mut default_export : DefaultExport?
  /// [[HasTopLevelAwait]] — computed without descending into function bodies.
  mut has_top_level_await : Bool
  /// 16.2.1: all Module code is strict mode code.
  strict : Bool
}

///|
pub(all) enum VarKind {
  KVar
  KLet
  KConst
}

///|
pub(all) enum Stmt {
  SExpr(Expr)
  SVar(VarKind, Array[(Pat, Expr?)])
  SBlock(Array[Stmt])
  SIf(Expr, Stmt, Stmt?)
  SWhile(Expr, Stmt)
  SDoWhile(Stmt, Expr)
  SFor(Stmt?, Expr?, Expr?, Stmt)
  SForIn(VarKind, Pat, Expr, Stmt, Bool)
  /// 14.7.5.7 `for await ( ForDeclaration of AssignmentExpression ) Statement`
  /// / 14.7.5.6 for-await-of whose initializer is a LeftHandSideExpression.
  /// Async iteration is driven by the @@asyncIterator method (or the
  /// CreateAsyncFromSyncIterator fallback) rather than @@iterator.
  SForAwaitOf(VarKind, Pat, Expr, Stmt)
  /// 14.7.5.6: for-await-of whose initializer is NOT a declaration. The
  /// head is a LeftHandSideExpression / AssignmentPattern, so it reuses the
  /// full Expr assignment-pattern semantics (computed keys, member targets,
  /// RestElement) instead of the binding-pattern Pat grammar.
  SForAwaitAssign(Expr, Expr, Stmt)
  /// 14.6.4 / 14.6.5: for-in/of whose initializer is a
  /// LeftHandSideExpression (e.g. `for (this.#field of [1])`). Values are
  /// PutValue'd through the expression reference, not bound as names.
  SForInAssign(Expr, Expr, Stmt, Bool)
  SReturn(Expr?)
  SBreak(String?)
  SContinue(String?)
  SThrow(Expr)
  /// 14.11 with Statement (non-strict only). The object expression is
  /// evaluated once and becomes an Object Environment Record's binding
  /// object for the body's identifier resolution.
  SWith(Expr, Stmt)
  STry(Array[Stmt], (Pat, Array[Stmt])?, Array[Stmt]?)
  SSwitch(Expr, Array[(Expr?, Array[Stmt])])
  SFunc(String, Array[Param], Array[Stmt], Bool, Bool)
  SClass(String, Expr?, Array[ClassElem])
  SLabel(String, Stmt)
  /// 14.3.1 UsingDeclaration / AwaitUsingDeclaration (ES2026).
  /// Parser-internal: desugared into a DisposableStack + try/finally at
  /// every StatementList exit, so no runtime layer ever sees this variant.
  /// Bool = `await using`; Array of (BindingIdentifier, initializer).
  SUsing(Bool, Array[(String, Expr)])
  SEmpty
  SDebugger
}
