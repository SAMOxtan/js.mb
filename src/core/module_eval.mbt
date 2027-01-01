/// ECMA-262 17th edition (ES2026), 16.2.1.6 Evaluation and the top-level
/// await state machine, plus 13.3.10 ImportCall evaluation.
///
/// InnerModuleEvaluation is iterative (explicit DFS frames), matching the
/// iterative InnerModuleLinking in module_link.mbt. Async modules are driven
/// by a ready queue + drain_lock: the queue is drained once, DFSIndex-ordered,
/// and a re-entrant import() during a drain only enqueues. This is the
/// queue-based equivalent of GatherAvailableAncestors / AsyncModuleExecution*
/// (see COMPAT.md for the exact engineering correspondence).
///
/// Everything here is package-private. The only public capability is the
/// facade in engine.mbt.

///|
priv struct EvalFrame {
  mid : Int32
  mut idx : Int32
  /// Children visited by step 8, in source order. Step 8.c is applied when
  /// the frame exits, i.e. after each child's whole subtree was processed —
  /// exactly the ordering the normative recursive algorithm specifies.
  children : Array[Int32]
}

///|
fn me_flow_value(rt : RT, f : Flow) -> Value {
  match f {
    FThrow(v) => v
    FError(s) => error_obj(rt, "InternalError", s)
    FReturn(v) => v
    FBreak(_) => error_obj(rt, "SyntaxError", "Illegal break statement")
    FContinue(_) => error_obj(rt, "SyntaxError", "Illegal continue statement")
  }
}

///|
fn me_promise_id(cap : Value) -> Int32 {
  obj_id_of(cap)
}

///|
/// 16.2.1.6.3 InnerModuleEvaluation step 3-7: enter a linked module.
fn me_enter(
  rt : RT,
  mid : Int32,
  stack : Array[Int32],
  entered : Array[Int32],
  index : Int32,
) -> Int32 {
  let m = mr_mut(rt, mid)
  m.status = "evaluating"
  m.dfs_index = index
  m.dfs_ancestor_index = index
  // 16.2.1.6.3.1 step 4: [[AsyncEvaluation]] starts FALSE. Setting it
  // here made a self-requesting module count ITSELF in step 8.c and
  // deadlock its own SCC (body never executed).
  m.async_eval = false
  m.pending_async_deps = 0
  if m.syn.has_top_level_await {
    m.async_flag = true
    m.cycle_root = mid
  }
  mr_save(rt, mid, m)
  stack.push(mid)
  entered.push(mid)
  index + 1
}

///|
/// 16.2.1.6.3 Evaluate(): create [[TopLevelCapability]], run the iterative
/// DFS, drain the async ready queue, and cache failures forever.
fn module_evaluate(rt : RT, entry : Int32) -> Result[Value, Flow] {
  // Step 2-3: an already-evaluated module (or any module in its cycle) must
  // return the SAME capability, and re-throw the SAME error object.
  let root = if mr_is(rt, entry, "evaluating-async") ||
    mr_is(rt, entry, "evaluated") {
    let cr = rt.modules[entry].cycle_root
    if cr >= 0 && cr < rt.modules.length() {
      cr
    } else {
      entry
    }
  } else {
    entry
  }
  let existing = rt.modules[root].top_level_capability
  if existing is VObj(_) {
    if rt.modules[root].has_eval_error {
      return Err(FThrow(rt.modules[root].eval_error))
    }
    return Ok(existing)
  }

  let cap = ch27_new_pending_promise(rt)
  let saved_cap = rt.module_capability[0]
  let saved_entry = rt.module_entry[0]
  rt.module_capability[0] = cap
  rt.module_entry[0] = entry
  let e = mr_mut(rt, entry)
  e.top_level_capability = cap
  mr_save(rt, entry, e)

  let stack : Array[Int32] = []
  let entered : Array[Int32] = []
  let inner = module_evaluate_inner(rt, entry, stack, entered)
  match inner {
    Err(f) => {
      // Step 6: every module that entered `evaluating` is now evaluated
      // and carries the SAME abrupt completion. Evaluation is NOT retryable.
      let v = me_flow_value(rt, f)
      let mut i = 0
      while i < entered.length() {
        let m = mr_mut(rt, entered[i])
        m.status = "evaluated"
        m.has_eval_error = true
        m.eval_error = v
        m.async_eval = false
        mr_save(rt, entered[i], m)
        i = i + 1
      }
      ch27_reject(rt, me_promise_id(cap), v)
      rt.module_capability[0] = saved_cap
      rt.module_entry[0] = saved_entry
      return Err(f)
    }
    Ok(_) => ()
  }

  module_drain(rt)
  // Step 7.b: the entry finished synchronously → resolve the capability.
  if mr_is(rt, entry, "evaluated") && rt.modules[entry].has_eval_error == false {
    ch27_resolve(rt, me_promise_id(cap), VUndefined)
  }
  rt.module_capability[0] = saved_cap
  rt.module_entry[0] = saved_entry
  Ok(cap)
}

///|
/// Import Defer, GatherAsynchronousTransitiveDependencies(m, seen):
/// a deferred request contributes ONLY the async (TLA) transitive
/// dependencies of its target to the evaluation list — the deferred
/// module itself stays deferred. Modules already evaluating/evaluated
/// contribute nothing; a module with [[HasTLA]] contributes itself and
/// stops descending.
fn gather_async_transitive_deps(
  rt : RT,
  mid : Int32,
  seen : Array[Int32],
  out : Array[Int32],
) -> Unit {
  if ml_contains_int(seen, mid) {
    return
  }
  seen.push(mid)
  if mid < 0 || mid >= rt.modules.length() {
    return
  }
  let m = rt.modules[mid]
  // GatherAsynchronousTransitiveDependencies step 4: skip only when the
  // module is EVALUATING or IsModuleSCCEvaluated(module). A module whose
  // own status is EVALUATED but whose [[CycleRoot]] is still
  // EVALUATING-ASYNC must NOT be skipped: descending into it finds the
  // TLA-bearing cycle root, so the importer waits for the WHOLE cycle
  // (async-cycle-dependency-of-deferred-module/main.js).
  if m.status == "evaluating" || is_module_scc_evaluated(rt, mid) {
    return
  }
  if m.syn.has_top_level_await {
    out.push(mid)
    return
  }
  let mut i = 0
  while i < m.syn.requests.length() {
    let ch = match module_resolve(rt, m.syn.requests[i]) {
      Ok(x) => x
      Err(_) => -1
    }
    if ch >= 0 {
      gather_async_transitive_deps(rt, ch, seen, out)
    }
    i = i + 1
  }
}

///|
/// 16.2.1.6.3.1 InnerModuleEvaluation, iterative DFS (SCC via DFSIndex /
/// DFSAncestorIndex). Children are processed depth-first; step 8.c is
/// applied on frame exit so a child's [[Async]] flag is already final.
fn module_evaluate_inner(
  rt : RT,
  entry : Int32,
  stack : Array[Int32],
  entered : Array[Int32],
) -> Result[Unit, Flow] {
  if mr_is(rt, entry, "evaluated") || mr_is(rt, entry, "evaluating-async") {
    if rt.modules[entry].has_eval_error {
      return Err(FThrow(rt.modules[entry].eval_error))
    }
    return Ok(())
  }
  let frames : Array[EvalFrame] = []
  let mut index = me_enter(rt, entry, stack, entered, 0)
  frames.push({ mid: entry, idx: 0, children: [], })

  while frames.length() > 0 {
    let top = frames.length() - 1
    let f = frames[top]
    let m = rt.modules[f.mid]
    if f.idx < m.syn.requests.length() {
      let spec = m.syn.requests[f.idx]
      f.idx = f.idx + 1
      // Import Defer proposal: a deferred request is still LINKED (its
      // exports are known), but EvaluateSync is only run when a real
      // namespace operation needs GetModuleExportsList. Leaving it in the
      // DFS evaluated every `import defer` dependency eagerly and broke
      // the whole evaluation-triggers/ignore-* family.
      // Use the PER-REQUEST flag, not a specifier membership test: the
      // same module can be imported both `defer` and eagerly, and the
      // eager occurrence must join the synchronous evaluation graph in
      // source order (evaluation-sync/module-imported-defer-and-eager.js).
      let ri = f.idx - 1
      let is_deferred = ri >= 0 &&
        ri < m.syn.deferred_request_flags.length() &&
        m.syn.deferred_request_flags[ri]
      let child = match module_resolve(rt, spec) {
        Ok(x) => x
        Err(err) => return Err(err)
      }
      // Import Defer proposal, InnerModuleEvaluation step 8.b: for a
      // ~defer~ ModuleRequest, append
      // GatherAsynchronousTransitiveDependencies(requiredModule) to the
      // evaluation list INSTEAD OF requiredModule itself. The deferred
      // module stays deferred while its TLA-bearing transitive deps are
      // evaluated eagerly (evaluation-top-level-await/* family).
      if is_deferred {
        let deps : Array[Int32] = []
        let seen : Array[Int32] = []
        gather_async_transitive_deps(rt, child, seen, deps)
        let mut di = deps.length() - 1
        // LIFO frames: push in reverse so deps are evaluated in list
        // order. Each dep is a real child for step 8.c's async flag.
        while di >= 0 {
          let d = deps[di]
          f.children.push(d)
          let ds = rt.modules[d].status
          if ds == "linked" {
            index = me_enter(rt, d, stack, entered, index)
            frames.push({ mid: d, idx: 0, children: [], })
          } else if ds == "evaluating" {
            let p = mr_mut(rt, f.mid)
            let ca = rt.modules[d].dfs_ancestor_index
            if ca < p.dfs_ancestor_index {
              p.dfs_ancestor_index = ca
            }
            mr_save(rt, f.mid, p)
          }
          di = di - 1
        }
        frames[top] = f
        continue
      }
      f.children.push(child)
      frames[top] = f
      let cs = rt.modules[child].status
      if cs == "evaluated" || cs == "evaluating-async" {
        if rt.modules[child].has_eval_error {
          return Err(FThrow(rt.modules[child].eval_error))
        }
      } else if cs == "linked" {
        index = me_enter(rt, child, stack, entered, index)
        frames.push({ mid: child, idx: 0, children: [], })
      } else if cs == "evaluating" {
        // Back edge: SCC ancestor index.
        let p = mr_mut(rt, f.mid)
        let ca = rt.modules[child].dfs_ancestor_index
        if ca < p.dfs_ancestor_index {
          p.dfs_ancestor_index = ca
        }
        mr_save(rt, f.mid, p)
      }
      continue
    }

    // ---- Frame exit: steps 8.c / 9 / 10 / 11 / 12 ----
    let me = mr_mut(rt, f.mid)
    let mut pending = 0
    let mut i = 0
    while i < f.children.length() {
      let child = f.children[i]
      if child >= 0 && child < rt.modules.length() {
        let cm = rt.modules[child]
        // 16.2.1.6.3.1 step 8.c: the parent's [[Async]] /
        // [[PendingAsyncDependencies]] follow the CHILD's
        // [[AsyncEvaluation]], not its [[Async]] flag. [[Async]] stays true
        // forever once a module has TLA, but [[AsyncEvaluation]] is cleared
        // on fulfilment. Using async_flag made a later synchronous
        // evaluation of a deferred module (whose TLA dependency had
        // already settled) look async, so its body was queued and never
        // executed (evaluation-top-level-await/*).
        if cm.async_eval {
          pending = pending + 1
          // 16.2.1.6.3.1 step 17: [[CycleRoot]] is owned by the SCC pop.
          // Propagating a dependency's root here made a module outside that
          // SCC inherit it, merging two independent wait groups.
          if me.cycle_root < 0 && me.dfs_ancestor_index < me.dfs_index {
            me.cycle_root = cm.cycle_root
          }
          // 16.2.1.6.3.1 step 11.c.iv.1.b: the parent edge belongs to
          // requiredModule.[[CycleRoot]], NOT to requiredModule itself.
          // Every importer of a TLA cycle leaf must wait for the ROOT's
          // completion, not for the leaf's own settle.
          let mut root_id = cm.cycle_root
          if root_id < 0 || root_id >= rt.modules.length() {
            root_id = child
          }
          if root_id == child {
            cm.async_parent_modules.push(f.mid)
          } else {
            let rm = mr_mut(rt, root_id)
            rm.async_parent_modules.push(f.mid)
            mr_save(rt, root_id, rm)
          }
        }
      }
      i = i + 1
    }
    me.pending_async_deps = pending
    if pending > 0 {
      me.async_flag = true
    }
    if me.syn.has_top_level_await {
      me.async_flag = true
    }
    mr_save(rt, f.mid, me)

    let is_async = pending > 0 || me.syn.has_top_level_await
    if is_async {
      // Step 9: an async module with no pending dependency is ready NOW;
      // one with pending dependencies is queued later by
      // GatherAvailableAncestors after its children settle.
      let q = mr_mut(rt, f.mid)
      // step 9: [[AsyncEvaluation]] becomes true ONLY on this branch.
      q.async_eval = true
      q.status = "evaluating-async"
      mr_save(rt, f.mid, q)
      if pending == 0 {
        // 16.2.1.6.3.1 step 9: ExecuteAsyncModule starts the body NOW
        // (synchronously up to the first Await), in requested-module
        // order. Only modules whose async-ness comes from pending deps
        // keep the deferred queue form.
        if rt.modules[f.mid].syn.has_top_level_await {
          module_start_async_body(rt, f.mid)
        } else {
          module_enqueue_async(rt, f.mid)
        }
      }
    } else {
      // Step 9 else-branch: synchronous ExecuteModule.
      let c = module_execute_body(rt, f.mid)
      if is_abrupt(c) {
        return Err(unit_flow_of_comp(c))
      }
      // Step 10: a non-TLA module resets [[AsyncEvaluation]] and becomes
      // evaluated. The SCC pop is performed once, by step 12 below — doing
      // it here too would pop ancestors that still have work pending.
      let q = mr_mut(rt, f.mid)
      q.async_eval = false
      q.status = "evaluated"
      mr_save(rt, f.mid, q)
    }

    // Step 8.c.ii (iterative DFS): after a child frame returns, its
    // [[DFSAncestorIndex]] merges into the parent, exactly like the
    // recursive algorithm. Checking only at first encounter loses back
    // edges through nested frames and splits one SCC into several roots.
    let mut anc = rt.modules[f.mid].dfs_ancestor_index
    let mut ci = 0
    while ci < f.children.length() {
      let ch = f.children[ci]
      if ch >= 0 && ch < rt.modules.length() &&
        rt.modules[ch].dfs_ancestor_index < anc {
        anc = rt.modules[ch].dfs_ancestor_index
      }
      ci = ci + 1
    }
    if anc < rt.modules[f.mid].dfs_ancestor_index {
      let mm = mr_mut(rt, f.mid)
      mm.dfs_ancestor_index = anc
      mr_save(rt, f.mid, mm)
    }
    // Step 12: SCC root unifies CycleRoot for the async members.
    let me2 = rt.modules[f.mid]
    if me2.dfs_ancestor_index == me2.dfs_index {
      me_pop_scc(rt, stack, f.mid, "evaluating-async")
    }
    let _ = frames.pop()
  }
  Ok(())
}

///|
/// 16.2.1.6.3.2 ExecuteAsyncModule, CEK-driven form. Runs the module body
/// SYNCHRONOUSLY up to its first Await; gen_resume's CAwait branch reifies
/// the continuation into rt.gen_frames and af_await_step registers the
/// PromiseReaction job that resumes it. The frame's result promise is
/// settled by af_resume's completion branch; our "module-async-body"
/// reaction then feeds the top-level-await state machine.
fn module_start_async_body(rt : RT, mid : Int32) -> Unit {
  let m = rt.modules[mid]
  let env = m.env
  // 16.2.1.9: import.meta falls back to the owning Module Record recorded
  // on the module Environment Record (same hidden slot as
  // module_execute_body installs).
  rt.envs[env].vars[char_of(0) + "module_mid"] = VNum(mid.to_double())
  let gid = new_obj(rt, "AsyncFunctionFrame", -1)
  set_prop(rt, gid, "_state", VStr("suspendedStart"))
  set_prop(rt, gid, "_active_env", VNum(env.to_double()))
  set_prop(rt, gid, "_this", VUndefined)
  // 16.2: all Module code is strict mode code.
  set_prop(rt, gid, "_strict", VBool(true))
  let p = ch27_new_pending_promise(rt)
  set_prop(rt, gid, "_result", p)
  rt.gen_frames[gid] = []
  let rid = ch27_make_reaction(
    rt, "module-async-body", VUndefined, VUndefined, VUndefined,
  )
  set_prop(rt, rid, "_mid", VNum(mid.to_double()))
  ch27_attach_to(rt, obj_id_of(p), VObj(rid))
  module_hoist_funcs_once(rt, mid)
  // module_drain / module_enqueue_async must not start this body again.
  let done = mr_mut(rt, mid)
  done.body_done = true
  mr_save(rt, mid, done)
  af_resume(rt, gid, GC::CNext(m.syn.body, 0, env, VUndefined))
}

///|
/// Turn an abrupt Completion back into a Flow so Evaluate step 6 can cache
/// the exact same error object across the whole graph.
fn unit_flow_of_comp(c : Comp) -> Flow {
  match c.kind {
    CThrow => FThrow(comp_value(c))
    CInternal =>
      FError(
        match comp_value(c) {
          VStr(s) => s
          _ => "internal error"
        },
      )
    _ => FThrow(comp_value(c))
  }
}

///|
fn me_pop_scc(
  rt : RT,
  stack : Array[Int32],
  until : Int32,
  async_status : String,
) -> Unit {
  while stack.length() > 0 {
    let popped = match stack.pop() {
      Some(x) => x
      None => break
    }
    let m = mr_mut(rt, popped)
    // 16.2.1.6.3.1 step 17: pop the whole SCC. An EVALUATED member is
    // still an SCC member and must be re-rooted; the old status guard
    // skipped it, leaving B's [[CycleRoot]] empty and stopping
    // GatherAsynchronousTransitiveDependencies before the async root A.
    if async_status == "evaluating-async" {
      if m.dfs_ancestor_index < m.dfs_index {
        m.cycle_root = until
      }
    } else if m.status == "evaluating" {
      m.status = "evaluated"
      m.async_eval = false
    }
    mr_save(rt, popped, m)
    if popped == until {
      break
    }
  }
}

///|
/// 16.2.1.6.3.2 ExecuteAsyncModule (queue-based form). A module is enqueued
/// exactly once; `body_done` is the idempotency gate that prevents a
/// re-entrant drain from executing the same body twice.
fn module_enqueue_async(rt : RT, mid : Int32) -> Unit {
  if rt.modules[mid].body_done {
    return
  }
  let mut i = 0
  while i < rt.module_ready.length() {
    if rt.module_ready[i] == mid {
      return
    }
    i = i + 1
  }
  rt.module_ready.push(mid)
}

///|
fn me_contains(xs : Array[Int32], v : Int32) -> Bool {
  let mut i = 0
  while i < xs.length() {
    if xs[i] == v {
      return true
    }
    i = i + 1
  }
  false
}

///|
fn me_dfs(rt : RT, mid : Int32) -> Int32 {
  if mid < 0 || mid >= rt.modules.length() {
    return 2147483647
  }
  rt.modules[mid].dfs_index
}

///|
/// Stable insertion sort by [[DFSIndex]] (16.2.1.6.3.4 step 8). This is
/// what makes the completion order of an async cycle deterministic.
fn me_sort_by_dfs(rt : RT, xs : Array[Int32]) -> Unit {
  let mut i = 1
  while i < xs.length() {
    let key = xs[i]
    let mut j = i - 1
    while j >= 0 && me_dfs(rt, key) < me_dfs(rt, xs[j]) {
      xs[j + 1] = xs[j]
      j = j - 1
    }
    xs[j + 1] = key
    i = i + 1
  }
}

///|
/// 16.2.1.6.3.4 AsyncModuleExecutionFulfilled, queue-based form.
/// The one and only place where a settled child decrements its parents'
/// [[PendingAsyncDependencies]]. Transitive ancestors are picked up on the
/// next drain turn when that parent itself settles — semantically identical
/// to GatherAvailableAncestors' transitive closure, without double-decrement.
fn module_async_fulfilled(rt : RT, mid : Int32) -> Unit {
  if mr_is(rt, mid, "evaluating-async") == false {
    return
  }
  let m = rt.modules[mid]
  // 16.2.1.6.3.4 step 1: [[AsyncEvaluation]] must be true.
  if m.async_eval == false {
    return
  }
  if m.has_eval_error {
    return
  }
  // The cycle root owns the facade-visible capability: this is the single
  // settlement point for the whole graph.
  if m.top_level_capability is VObj(_) {
    ch27_resolve(rt, me_promise_id(m.top_level_capability), VUndefined)
  }
  let done = mr_mut(rt, mid)
  done.status = "evaluated"
  done.async_eval = false
  done.body_done = true
  mr_save(rt, mid, done)

  let exec_list : Array[Int32] = []
  let parents = m.async_parent_modules
  let root = m.cycle_root
  let mut i = 0
  while i < parents.length() {
    let p = parents[i]
    if p >= 0 && p < rt.modules.length() {
      let pm = mr_mut(rt, p)
      if pm.pending_async_deps > 0 {
        pm.pending_async_deps = pm.pending_async_deps - 1
      }
      mr_save(rt, p, pm)
      // GatherAvailableAncestors: every evaluating-async parent whose
      // [[PendingAsyncDependencies]] reached 0 is now Available. The
      // [[CycleRoot]] equality check deadlocked parents whose root was
      // assigned by a different SCC pop (import-fulfilled-member-of-
      // errored-cycle: B root=1 waiting on C root=2).
      if me_contains(exec_list, p) == false {
        exec_list.push(p)
      }
    }
    i = i + 1
  }
  me_sort_by_dfs(rt, exec_list)
  i = 0
  while i < exec_list.length() {
    let p = exec_list[i]
    let pm = rt.modules[p]
    if pm.has_eval_error == false &&
      pm.pending_async_deps == 0 &&
      pm.status == "evaluating-async" &&
      pm.body_done == false {
      module_enqueue_async(rt, p)
    }
    i = i + 1
  }
}

///|
/// 16.2.1.6.3.5 AsyncModuleExecutionRejected. The capability is rejected
/// BEFORE internal state is written; the SAME error object propagates to
/// every waiting parent. `visited` is the cycle guard: a module is marked
/// as handled before recursing, so A→B→A cannot loop forever.
fn module_async_rejected(
  rt : RT,
  mid : Int32,
  err : Value,
  visited : Array[Int32],
) -> Unit {
  if mid < 0 || mid >= rt.modules.length() {
    return
  }
  if me_contains(visited, mid) {
    return
  }
  visited.push(mid)
  let m = rt.modules[mid]
  if m.top_level_capability is VObj(_) {
    ch27_reject(rt, me_promise_id(m.top_level_capability), err)
  }
  let parents = m.async_parent_modules
  let mut i = 0
  while i < parents.length() {
    module_async_rejected(rt, parents[i], err, visited)
    i = i + 1
  }
  let done = mr_mut(rt, mid)
  done.has_eval_error = true
  done.eval_error = err
  done.status = "evaluated"
  done.async_eval = false
  done.body_done = true
  mr_save(rt, mid, done)
}

///|
/// Single drain for the whole agent. A nested import() during a drain only
/// enqueues; the outermost loop owns the lock and clears the queue. The
/// ready module with the smallest [[DFSIndex]] runs first.
fn module_drain(rt : RT) -> Unit {
  if rt.module_drain_lock[0] {
    return
  }
  rt.module_drain_lock[0] = true
  let mut spin = 0
  while rt.module_ready.length() > 0 && spin < 100000 {
    spin = spin + 1
    let mut bi = 0
    let mut i = 1
    while i < rt.module_ready.length() {
      if me_dfs(rt, rt.module_ready[i]) < me_dfs(rt, rt.module_ready[bi]) {
        bi = i
      }
      i = i + 1
    }
    let mid = rt.module_ready[bi]
    while bi < rt.module_ready.length() - 1 {
      rt.module_ready[bi] = rt.module_ready[bi + 1]
      bi = bi + 1
    }
    let _ = rt.module_ready.pop()
    if mr_is(rt, mid, "evaluating-async") == false {
      continue
    }
    // 16.2.1.6.3.2 / Table 3: [[Async]] is fixed at parse time. A module
    // WITH top-level await must ExecuteAsyncModule, even when pending async
    // dependencies deferred its start to this queue drain. Running it
    // through the synchronous body executor made EAwait a no-op and skipped
    // the microtask tick the Await is supposed to observe.
    if rt.modules[mid].syn.has_top_level_await {
      module_start_async_body(rt, mid)
      // The "module-async-body" reaction calls module_async_fulfilled /
      // module_async_rejected and owns the next drain turn.
      continue
    }
    let c = module_execute_body(rt, mid)
    if is_abrupt(c) {
      let visited : Array[Int32] = []
      module_async_rejected(
        rt,
        mid,
        me_flow_value(rt, unit_flow_of_comp(c)),
        visited,
      )
    } else {
      module_async_fulfilled(rt, mid)
    }
  }
  rt.module_drain_lock[0] = false
}

///|
/// 13.3.10 EvaluateImportCall / ContinueDynamicImport. Dynamic import NEVER
/// throws synchronously: every failure — including Link / Evaluate errors —
/// is delivered as a rejected Promise (IfAbruptRejectPromise).
fn module_dynamic_import(rt : RT, spec : String) -> Value {
  let cap = ch27_new_pending_promise(rt)
  let pid = me_promise_id(cap)
  let mid = match module_resolve(rt, spec) {
    Ok(x) => x
    Err(f) => {
      ch27_reject(rt, pid, me_flow_value(rt, f))
      return cap
    }
  }
  if mr_is(rt, mid, "unlinked") {
    match module_link(rt, mid) {
      Err(f) => {
        ch27_reject(rt, pid, me_flow_value(rt, f))
        return cap
      }
      Ok(_) => ()
    }
  }
  if mr_is(rt, mid, "linked") {
    match module_evaluate(rt, mid) {
      Err(f) => {
        ch27_reject(rt, pid, me_flow_value(rt, f))
        return cap
      }
      Ok(_) => ()
    }
  }
  // 13.3.10 ContinueDynamicImport: the module must be EVALUATED before
  // its namespace is observable. A nested import() during the entry's
  // async module body cannot drain module_ready itself (the outermost
  // drain owns the lock), so release it just for this step and restore it
  // for the outer loop.
  if rt.module_drain_lock[0] && mr_is(rt, mid, "evaluating-async") {
    rt.module_drain_lock[0] = false
    module_drain(rt)
    rt.module_drain_lock[0] = true
  }
  // 16.2.1.5 Evaluate step 3 / 16.2.1.6.3.5: [[EvaluationError]] is
  // recorded on the [[CycleRoot]]; a later import of any member of that
  // cycle rethrows the SAME error object (import-fulfilled-member-of-
  // errored-cycle.js asserts errorFromC === errorFromMain).
  let mut err_mid = mid
  let cr = rt.modules[mid].cycle_root
  if cr >= 0 && cr < rt.modules.length() {
    err_mid = cr
  }
  if rt.modules[err_mid].has_eval_error {
    ch27_reject(rt, pid, rt.modules[err_mid].eval_error)
    return cap
  }
  // 13.3.10 ContinueDynamicImport: the capability is settled with the
  // namespace only AFTER Evaluate()'s [[TopLevelCapability]] fulfils, and
  // rejected with its error otherwise. CEK-driven TLA bodies settle that
  // capability in a later microtask, so observe it through a reaction.
  if mr_is(rt, mid, "evaluating-async") {
    // 16.2.1.5: Evaluate() installs [[TopLevelCapability]] on the ENTRY
    // (the imported module itself); [[CycleRoot]] only carries the error.
    let tcap = rt.modules[mid].top_level_capability
    if tcap is VObj(_) {
      let rid = ch27_make_reaction(
        rt, "dynamic-import-continuation", VUndefined, VUndefined, VUndefined,
      )
      set_prop(rt, rid, "_pid", VNum(pid.to_double()))
      set_prop(rt, rid, "_mid", VNum(mid.to_double()))
      ch27_attach_to(rt, obj_id_of(tcap), VObj(rid))
      return cap
    }
  }
  let ns = match module_get_namespace(rt, mid, false) {
    Ok(v) => v
    Err(f) => {
      ch27_reject(rt, pid, me_flow_value(rt, f))
      return cap
    }
  }
  ch27_resolve(rt, pid, ns)
  cap
}
