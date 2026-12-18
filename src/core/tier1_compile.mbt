///|
/// Tier-1 bytecode JIT — the compile half.
///
/// ECMA-262 leaves the execution strategy to the implementation (clause 17
/// is silent on it), so a FunctionBody may be lowered to a flat instruction
/// stream at first call and dispatched by tier1_vm.mbt instead of being
/// walked by the tree interpreter. This is the tier-1 "compile at runtime"
/// layer of the lumen-style three-tier design, expressed with MoonBit
/// standard-library types only: no executable memory, no FFI, no generated
/// source text.
///
/// Semantic rule: every opcode maps to an existing evaluator operation, and
/// every construct whose semantics is not a literal 1:1 mapping is emitted
/// as SLOW / SLOW_STMT, which delegates to `eval_expr` / `eval_stmt_comp`.
/// That slow path is the same guard-failure-to-runtime-slow-path mechanism
/// the machine-code tier uses, so equivalence is structural rather than
/// asserted by hand.

///|
/// Flat opcode alphabet. Parameter-free constructors compile to integers on
/// wasm-gc; operands live in the parallel `args` array.
priv enum T1Op {
  LDK
  LDU
  IDENT
  BIN
  PUSHREF
  PUTREF
  POP
  JMP
  JZ
  RET
  HALT
  SLOW
  SLOW_STMT
  LOOPINIT
  LOOPBACK
}

///|
/// A compiled FunctionBody. `ops[i]` takes `args[i]`; jump operands are
/// absolute instruction indices. Pools hold the values, names and AST nodes
/// that cannot live in an Int operand.
priv struct T1Code {
  ops : Array[T1Op]
  args : Array[Int32]
  kpool : Array[Value]
  npool : Array[String]
  epool : Array[Expr]
  spool : Array[Stmt]
}

///|
/// Deterministic observability counters. A bytecode tier that never runs its
/// dispatcher is indistinguishable from a no-op, so these are checked by the
/// package tests and recorded in the round retrospective.
let t1_units : Array[Int32] = [0]

///|
let t1_ops : Array[Int32] = [0]

///|
let t1_slow : Array[Int32] = [0]

///|
let t1_enabled : Array[Bool] = [true]

///|
/// Compile cache keyed by (Realm generation, function id), plus the set of
/// bodies already proven uncompilable so the predicate is paid for once per
/// function. Function ids restart at zero for every Script, so the generation
/// tag is required to keep two evaluations from sharing a compiled body.
let t1_cache : Map[String, T1Code] = Map::from_array([])

///|
let t1_rejected : Map[String, Bool] = Map::from_array([])

///|
let t1_generation : Array[Int32] = [0]

///|
fn t1_next_gen() -> Int32 {
  t1_generation[0] = t1_generation[0] + 1
  t1_generation[0]
}

///|
fn t1_key(rt : RT, fid : Int32) -> String {
  rt.t1_gen[0].to_string() + ":" + fid.to_string()
}

///|
fn t1_emit(c : T1Code, op : T1Op, arg : Int32) -> Unit {
  c.ops.push(op)
  c.args.push(arg)
}

///|
fn t1_here(c : T1Code) -> Int32 {
  c.ops.length()
}

///|
fn t1_patch(c : T1Code, at : Int32, target : Int32) -> Unit {
  c.args[at] = target
}

///|
fn t1_k(c : T1Code, v : Value) -> Int32 {
  c.kpool.push(v)
  c.kpool.length() - 1
}

///|
fn t1_n(c : T1Code, s : String) -> Int32 {
  c.npool.push(s)
  c.npool.length() - 1
}

///|
fn t1_e(c : T1Code, e : Expr) -> Int32 {
  c.epool.push(e)
  c.epool.length() - 1
}

///|
fn t1_s(c : T1Code, s : Stmt) -> Int32 {
  c.spool.push(s)
  c.spool.length() - 1
}

///|
/// 13.15.1 / 8.6.4: statements whose completion can be consumed by an
/// enclosing loop (break / continue / labelled statements) cannot be
/// lowered into plain jumps without reproducing loop_iter's UpdateEmpty
/// rules. Rejecting the whole body keeps the AST interpreter as the single
/// owner of those semantics.
fn t1_no_loop_control(s : Stmt) -> Bool {
  match s {
    SBreak(_)
    | SContinue(_)
    | SLabel(_, _)
    | SWith(_, _)
    | STry(_, _, _)
    | SForIn(_, _, _, _, _)
    | SForAwaitOf(_, _, _, _)
    | SForAwaitAssign(_, _, _)
    | SForInAssign(_, _, _, _) => false
    SIf(_, a, b) => {
      let ok_b = match b {
        Some(x) => t1_no_loop_control(x)
        None => true
      }
      t1_no_loop_control(a) && ok_b
    }
    SWhile(_, b) => t1_no_loop_control(b)
    SDoWhile(b, _) => t1_no_loop_control(b)
    SFor(init, _, _, b) => {
      let ok_i = match init {
        Some(x) => t1_no_loop_control(x)
        None => true
      }
      t1_no_loop_control(b) && ok_i
    }
    SBlock(xs) => t1_no_loop_controls(xs)
    _ => true
  }
}

///|
fn t1_no_loop_controls(xs : Array[Stmt]) -> Bool {
  let mut i = 0
  while i < xs.length() {
    if t1_no_loop_control(xs[i]) == false {
      return false
    }
    i = i + 1
  }
  true
}

///|
/// 14.7.4.2: `for (let …)` needs CreatePerIterationEnvironment. A lexical
/// declaration in a loop head is delegated to the AST statement evaluator,
/// so refuse to lower the head itself.
fn t1_head_ok(s : Stmt) -> Bool {
  match s {
    SVar(KLet, _) | SVar(KConst, _) => false
    _ => true
  }
}

///|
/// 13.15.2: an IdentifierReference target is resolved to a Reference BEFORE
/// the right-hand side is evaluated. PUSHREF / PUTREF preserve that order;
/// every other assignment shape goes through SLOW.
fn t1_simple_ident_target(e : Expr) -> Bool {
  match e {
    EIdent(_) => true
    _ => false
  }
}

///|
fn t1_expr(c : T1Code, e : Expr) -> Unit {
  match e {
    ELit(LRegex(_, _)) => t1_emit(c, SLOW, t1_e(c, e))
    ELit(l) => t1_emit(c, LDK, t1_k(c, lit_value(l)))
    EIdent(n) => t1_emit(c, IDENT, t1_n(c, n))
    EBinary(op, a, b) =>
      if op == "&&" || op == "||" || op == "??" {
        t1_emit(c, SLOW, t1_e(c, e))
      } else {
        t1_expr(c, a)
        t1_expr(c, b)
        t1_emit(c, BIN, t1_n(c, op))
      }
    EAssign("=", target, ve) =>
      if t1_simple_ident_target(target) &&
        spec_is_anonymous_function_definition(ve) == false {
        match target {
          EIdent(n) => {
            t1_emit(c, PUSHREF, t1_n(c, n))
            t1_expr(c, ve)
            t1_emit(c, PUTREF, 0)
          }
          _ => t1_emit(c, SLOW, t1_e(c, e))
        }
      } else {
        t1_emit(c, SLOW, t1_e(c, e))
      }
    ESeq(xs) =>
      if xs.length() == 0 {
        t1_emit(c, LDU, 0)
      } else {
        let mut i = 0
        while i < xs.length() {
          t1_expr(c, xs[i])
          if i + 1 < xs.length() {
            t1_emit(c, POP, 0)
          }
          i = i + 1
        }
      }
    ECond(cond, a, b) => {
      t1_expr(c, cond)
      let to_else = t1_here(c)
      t1_emit(c, JZ, 0)
      t1_expr(c, a)
      let to_end = t1_here(c)
      t1_emit(c, JMP, 0)
      t1_patch(c, to_else, t1_here(c))
      t1_expr(c, b)
      t1_patch(c, to_end, t1_here(c))
    }
    _ => t1_emit(c, SLOW, t1_e(c, e))
  }
}

///|
/// 13.2.13 / 10.2.1: the VM body is entered with the same child environment,
/// lexical bindings and hoisted declarations as eval_block_comp. Statement
/// values are irrelevant to call_value, which converts the body's Completion
/// with unit_of_comp; only abrupt completions are propagated verbatim.
fn t1_stmt(c : T1Code, s : Stmt) -> Unit {
  match s {
    SEmpty => ()
    SExpr(e) => {
      t1_expr(c, e)
      t1_emit(c, POP, 0)
    }
    SReturn(None) => {
      t1_emit(c, LDU, 0)
      t1_emit(c, RET, 0)
    }
    SReturn(_)
    | SThrow(_)
    | SVar(_, _)
    | SBlock(_)
    | SFunc(_, _, _, _, _)
    | SClass(_, _, _)
    | SFor(_, _, _, _)
    | SDoWhile(_, _)
    | SSwitch(_, _)
    | SDebugger
    | SUsing(_, _) => t1_emit(c, SLOW_STMT, t1_s(c, s))
    SIf(cond, a, b) => {
      t1_expr(c, cond)
      let to_else = t1_here(c)
      t1_emit(c, JZ, 0)
      t1_stmt(c, a)
      let to_end = t1_here(c)
      t1_emit(c, JMP, 0)
      t1_patch(c, to_else, t1_here(c))
      match b {
        Some(x) => t1_stmt(c, x)
        None => ()
      }
      t1_patch(c, to_end, t1_here(c))
    }
    SWhile(cond, body) => {
      t1_emit(c, LOOPINIT, 0)
      let start = t1_here(c)
      t1_expr(c, cond)
      let to_end = t1_here(c)
      t1_emit(c, JZ, 0)
      t1_stmt(c, body)
      t1_emit(c, LOOPBACK, start)
      t1_patch(c, to_end, t1_here(c))
    }
    _ => t1_emit(c, SLOW_STMT, t1_s(c, s))
  }
}

///|
/// Compile one FunctionBody. Returns None when the body contains loop-control
/// completions or a lexical loop head; the caller then stays on the AST tier.
fn t1_compile(body : Array[Stmt]) -> T1Code? {
  if t1_no_loop_controls(body) == false {
    return None
  }
  let mut i = 0
  while i < body.length() {
    if t1_head_ok(body[i]) == false {
      return None
    }
    i = i + 1
  }
  let c : T1Code = {
    ops: [],
    args: [],
    kpool: [],
    npool: [],
    epool: [],
    spool: [],
  }
  i = 0
  while i < body.length() {
    t1_stmt(c, body[i])
    i = i + 1
  }
  t1_emit(c, HALT, 0)
  Some(c)
}

///|
/// Tier entry used by call_value. Compilation happens once per function id;
/// a rejected body is remembered so the predicate is not paid again.
fn tier1_body(
  rt : RT,
  fid : Int32,
  env : Int32,
  this_v : Value,
  body : Array[Stmt],
) -> Comp {
  if t1_enabled[0] == false {
    return eval_block_comp(rt, env, this_v, body)
  }
  let key = t1_key(rt, fid)
  if t1_rejected.contains(key) {
    return eval_block_comp(rt, env, this_v, body)
  }
  let code = match t1_cache.get(key) {
    Some(x) => x
    None =>
      match t1_compile(body) {
        Some(x) => {
          t1_cache[key] = x
          t1_units[0] = t1_units[0] + 1
          x
        }
        None => {
          t1_rejected[key] = true
          return eval_block_comp(rt, env, this_v, body)
        }
      }
  }
  let child = new_env(rt, env)
  create_lexical_bindings(rt, child, body)
  hoist_func_decls(rt, child, body)
  tier1_run(rt, child, this_v, code)
}
