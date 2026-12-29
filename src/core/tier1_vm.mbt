///|
/// Tier-1 bytecode JIT — the dispatch half.
///
/// A direct-threaded instruction loop over T1Code. There is no generated
/// machine code (wasm-gc has no executable memory and the charter forbids
/// FFI): the tier is real runtime compilation, with the flat instruction
/// stream replacing recursive Expr/Stmt pattern matching. Every value-level
/// operation delegates to the same evaluator primitives as the AST tier, so
/// ToNumber/-0/NaN, ToPropertyKey, Reference resolution, Completion Records
/// and the host execution budget cannot diverge.

///|
fn t1_pop(stack : Array[Value]) -> Value {
  match stack.pop() {
    Some(v) => v
    None => VUndefined
  }
}

///|
/// 9.5 / 27.2.1.2: the VM never drains the microtask queue. PromiseJobs are
/// observed only by the host policy in engine.mbt after the Script completes,
/// exactly as on the AST tier. No I/O and no job dispatch is reachable from
/// this loop.
fn tier1_run(rt : RT, env : Int32, this_v : Value, code : T1Code) -> Comp {
  let stack : Array[Value] = []
  let refs : Array[Ref] = []
  let n = code.ops.length()
  let mut pc = 0
  let mut hops = 0
  while pc < n {
    if tick(rt) == false {
      return internal_c("host execution budget exceeded")
    }
    t1_ops[0] = t1_ops[0] + 1
    let op = code.ops[pc]
    let arg = code.args[pc]
    let mut next = pc + 1
    match op {
      LDK => stack.push(code.kpool[arg])
      LDU => stack.push(VUndefined)
      IDENT => {
        let name = code.npool[arg]
        if name == "undefined" {
          stack.push(VUndefined)
        } else {
          // 9.4.2 ResolveBinding is a `?` step; @@unscopables getters and
          // Proxy has traps on a with environment must be able to throw.
          match resolve_binding_checked(rt, env, name) {
            Ok(r) =>
              match get_value(rt, r) {
                Ok(v) => stack.push(v)
                Err(f) => return comp_of_flow(f)
              }
            Err(f) => return comp_of_flow(f)
          }
        }
      }
      BIN => {
        let b = t1_pop(stack)
        let a = t1_pop(stack)
        let c = comp_of_result(apply_binop(rt, code.npool[arg], a, b))
        if is_abrupt(c) {
          return c
        }
        stack.push(comp_value(c))
      }
      PUSHREF =>
        match resolve_binding_checked(rt, env, code.npool[arg]) {
          Ok(r) => refs.push(r)
          Err(f) => return comp_of_flow(f)
        }
      PUTREF => {
        let v = t1_pop(stack)
        match refs.pop() {
          Some(r) =>
            match put_value(rt, r, v) {
              Ok(_) => stack.push(v)
              Err(f) => return comp_of_flow(f)
            }
          None => return internal_c("tier1: missing reference")
        }
      }
      POP => {
        let _ = t1_pop(stack)
      }
      JMP => next = arg
      JZ => if to_boolean(t1_pop(stack), rt) == false { next = arg }
      RET => return return_c(t1_pop(stack))
      HALT => return normal_c(VUndefined)
      SLOW => {
        t1_slow[0] = t1_slow[0] + 1
        let c = eval_expr(rt, env, this_v, code.epool[arg])
        if is_abrupt(c) {
          return c
        }
        stack.push(comp_value(c))
      }
      SLOW_STMT => {
        t1_slow[0] = t1_slow[0] + 1
        let c = eval_stmt_comp(rt, env, this_v, code.spool[arg])
        if is_abrupt(c) {
          return c
        }
      }
      LOOPINIT => hops = 0
      // 14.7.2.2: eval_while_comp caps a loop at 100000 body evaluations.
      // The back edge mirrors that cap so an infinite loop exits with the
      // same normal completion instead of only hitting the host budget.
      LOOPBACK => {
        hops = hops + 1
        if hops < 100000 {
          next = arg
        }
      }
    }
    pc = next
  }
  normal_c(VUndefined)
}
