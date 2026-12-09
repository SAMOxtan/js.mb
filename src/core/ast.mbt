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
pub(all) enum Param {
  PSimple(String)
  PDefault(String, Expr)
  PRest(String)
}

///|
pub(all) enum Pat {
  PatIdent(String)
  PatDefault(Pat, Expr)
  PatArray(Array[Pat], Pat?)
  PatObject(Array[(String, Pat)], Pat?)
}

///|
pub(all) enum Prop {
  PropKV(String, Expr)
  PropComputed(Expr, Expr)
  PropMethod(String, Array[Param], Array[Stmt])
  /// 12.2.6 PropertyDefinition :: get/set PropertyName ( FormalParameters ) { FunctionBody }
  /// Bool is true for a getter, false for a setter.
  PropAccessor(String, Bool, Array[Param], Array[Stmt])
  PropSpread(Expr)
}

///|
pub(all) enum ArrowBody {
  ABExpr(Expr)
  ABBlock(Array[Stmt])
}

///|
pub(all) enum ClassElem {
  CEMethod(String, Array[Param], Array[Stmt], Bool)
  CEField(String, Expr?, Bool)
  CEStaticBlock(Array[Stmt])
}

///|
pub(all) enum Expr {
  ELit(Lit)
  ETemplate(Array[String], Array[Expr])
  EIdent(String)
  EThis
  EArray(Array[Expr])
  EHole
  ESpread(Expr)
  EObject(Array[Prop])
  EFunc(String?, Array[Param], Array[Stmt], Bool)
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
  EAwait(Expr)
  /// 13.3.10 ImportCall: `import ( AssignmentExpression )`. Legal in BOTH
  /// Script and Module goals; the second (options) argument is not part of
  /// the 17th-edition core grammar and is rejected as an import attribute.
  EImportCall(Expr)
  /// 13.3.9 / 16.2.1.9 `import.meta` MetaProperty. Legal only in Module
  /// code; the host supplies the URL through a hook (P3-S6).
  EImportMeta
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
  SReturn(Expr?)
  SBreak(String?)
  SContinue(String?)
  SThrow(Expr)
  STry(Array[Stmt], (Pat, Array[Stmt])?, Array[Stmt]?)
  SSwitch(Expr, Array[(Expr?, Array[Stmt])])
  SFunc(String, Array[Param], Array[Stmt], Bool)
  SClass(String, Expr?, Array[ClassElem])
  SLabel(String, Stmt)
  SEmpty
  SDebugger
}
