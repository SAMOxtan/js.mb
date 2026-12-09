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

pub(all) enum Param {
  PSimple(String)
  PDefault(String, Expr)
  PRest(String)
}

pub(all) enum Pat {
  PatIdent(String)
  PatDefault(Pat, Expr)
  PatArray(Array[Pat], Option[Pat])
  PatObject(Array[(String, Pat)], Option[Pat])
}

pub(all) enum Prop {
  PropKV(String, Expr)
  PropComputed(Expr, Expr)
  PropMethod(String, Array[Param], Array[Stmt])
  /// 12.2.6 PropertyDefinition :: get/set PropertyName ( FormalParameters ) { FunctionBody }
  /// Bool is true for a getter, false for a setter.
  PropAccessor(String, Bool, Array[Param], Array[Stmt])
  PropSpread(Expr)
}

pub(all) enum ArrowBody {
  ABExpr(Expr)
  ABBlock(Array[Stmt])
}

pub(all) enum ClassElem {
  CEMethod(String, Array[Param], Array[Stmt], Bool)
  CEField(String, Option[Expr], Bool)
  CEStaticBlock(Array[Stmt])
}

pub(all) enum Expr {
  ELit(Lit)
  ETemplate(Array[String], Array[Expr])
  EIdent(String)
  EThis
  EArray(Array[Expr])
  EHole
  ESpread(Expr)
  EObject(Array[Prop])
  EFunc(Option[String], Array[Param], Array[Stmt], Bool)
  EArrow(Array[Param], ArrowBody, Bool)
  EClass(Option[String], Option[Expr], Array[ClassElem])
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
  EYield(Option[Expr])
  EAwait(Expr)
  ESeq(Array[Expr])
}

pub(all) enum VarKind {
  KVar
  KLet
  KConst
}

pub(all) enum Stmt {
  SExpr(Expr)
  SVar(VarKind, Array[(Pat, Option[Expr])])
  SBlock(Array[Stmt])
  SIf(Expr, Stmt, Option[Stmt])
  SWhile(Expr, Stmt)
  SDoWhile(Stmt, Expr)
  SFor(Option[Stmt], Option[Expr], Option[Expr], Stmt)
  SForIn(VarKind, Pat, Expr, Stmt, Bool)
  SReturn(Option[Expr])
  SBreak(Option[String])
  SContinue(Option[String])
  SThrow(Expr)
  STry(Array[Stmt], Option[(Pat, Array[Stmt])], Option[Array[Stmt]])
  SSwitch(Expr, Array[(Option[Expr], Array[Stmt])])
  SFunc(String, Array[Param], Array[Stmt], Bool)
  SClass(String, Option[Expr], Array[ClassElem])
  SLabel(String, Stmt)
  SEmpty
  SDebugger
}
