/// ECMA-262 17th edition (ES2026), 16.2.1.6 Link / ResolveExport /
/// GetModuleNamespace and 10.4.6 Module Namespace Exotic Objects.
///
/// Link is spec-side-effect-free and therefore RETRYABLE: on failure every
/// module in the DFS stack is rolled back from `linking` to `unlinked`.
/// ResolveExport is iterative (explicit frame stack + monotonic resolveSet)
/// rather than recursive: a maliciously deep re-export chain must not exhaust
/// the wasm-gc call stack. Everything here is package-private.

///|
/// 16.2.1.6.1 ResolveExport value domain. `null` and `ambiguous` must stay
/// distinct: a star-export cycle returns null (transparent), while two star
/// exports resolving the same name to different bindings is a link error.
priv enum Resolution {
  RNull
  RAmbiguous
  RBinding(Int32, String)
}

///|
priv struct RxFrame {
  mid : Int32
  name : String
  mut phase : Int32
  mut idx : Int32
  mut star : Resolution
  mut pending_kind : Int32
}

///|
fn rx_seen(seen : Array[(Int32, String)], mid : Int32, name : String) -> Bool {
  let mut i = 0
  while i < seen.length() {
    let (m, n) = seen[i]
    if m == mid && n == name {
      return true
    }
    i = i + 1
  }
  false
}

///|
/// Pop one frame and deliver its result to the parent. Returns true when the
/// whole search finished (no parent left). `last` is a one-cell Array so the
/// helper can write the result across the loop boundary.
fn rx_pop(
  frames : Array[RxFrame],
  last : Array[Resolution],
  result : Resolution,
) -> Bool {
  let _ = frames.pop()
  last[0] = result
  if frames.length() == 0 {
    return true
  }
  let top = frames.length() - 1
  let p = frames[top]
  p.phase = 4
  frames[top] = p
  false
}

///|
/// 16.2.1.5 [[ModuleSource]] accessor. VUndefined means empty.
fn module_source_of(rt : RT, mid : Int32) -> Value {
  if mid >= 0 && mid < rt.modules.length() {
    rt.modules[mid].module_source
  } else {
    VUndefined
  }
}

///|
/// Is this the host's ModuleSource object ([[ModuleSourceClassName]])?
fn is_module_source_value(rt : RT, v : Value) -> Bool {
  let id = obj_id_of(v)
  id >= 0 && id < rt.objs.length() &&
    rt.objs[id].props.contains(char_of(0) + "ModuleSourceClassName")
}

///|
/// 16.2.1.6.1 ResolveExport(exportName, resolveSet), iterative.
///
/// Loop invariants (asserted by the corpus):
///  I1 resolveSet is monotonic — it is the unique (module, name) path from
///     the start to the current top frame; never popped.
///  I2 any cycle re-hits a (module, name) pair and returns RNull.
///  I3 a star-export cycle yields RNull, which is SKIPPED (not an error);
///     only a named indirect-export cycle is a link-time SyntaxError.
///  I4 RAmbiguous propagates straight out, never merged.
fn module_resolve_export(
  rt : RT,
  mid : Int32,
  name : String,
) -> Result[Resolution, Flow] {
  let seen : Array[(Int32, String)] = []
  let frames : Array[RxFrame] = [
    { mid, name, phase: 0, idx: 0, star: RNull, pending_kind: 0, },
  ]
  let last : Array[Resolution] = [RNull]
  let mut steps = 0
  while frames.length() > 0 {
    steps = steps + 1
    if steps > 200000 {
      return Err(
        FThrow(error_obj(rt, "InternalError", "ResolveExport work limit")),
      )
    }
    let top = frames.length() - 1
    let f = frames[top]
    let m = mr_mut(rt, f.mid)
    if f.phase == 0 {
      // Steps 2-3: resolveSet membership check, then append (monotonic).
      if rx_seen(seen, f.mid, f.name) {
        if rx_pop(frames, last, RNull) {
          return Ok(last[0])
        }
        continue
      }
      seen.push((f.mid, f.name))
      f.phase = 1
      f.idx = 0
      frames[top] = f
      continue
    }
    if f.phase == 1 {
      // Step 4: LocalExportEntries.
      let entries = m.syn.local_export_entries
      let mut hit : Resolution? = None
      while f.idx < entries.length() {
        let e = entries[f.idx]
        f.idx = f.idx + 1
        if e.export_name == f.name {
          hit = Some(RBinding(f.mid, e.local_name))
          break
        }
      }
      match hit {
        Some(r) => {
          if rx_pop(frames, last, r) {
            return Ok(last[0])
          }
          continue
        }
        None => {
          f.phase = 2
          f.idx = 0
          frames[top] = f
          continue
        }
      }
    }
    if f.phase == 2 {
      // Step 5: IndirectExportEntries. A hit returns the child result as
      // the FINAL answer (no further local/star processing).
      let entries = m.syn.indirect_export_entries
      let mut pushed = false
      while f.idx < entries.length() {
        let e = entries[f.idx]
        f.idx = f.idx + 1
        if e.export_name == f.name {
          let child = match module_resolve(rt, e.module_request) {
            Ok(x) => x
            Err(err) => return Err(err)
          }
          if e.import_name == "*" {
            f.pending_kind = 0
            frames[top] = f
            if rx_pop(frames, last, RBinding(child, "namespace")) {
              return Ok(last[0])
            }
            pushed = true
            break
          }
          // 16.2.1.6.2 ResolveExport step 5.a.iv: an indirect export
          // whose [[ImportName]] is ~source~ returns the target Module
          // Record's [[ModuleSource]] binding WITHOUT recursing.
          if e.import_name == "source" {
            f.pending_kind = 0
            frames[top] = f
            if rx_pop(frames, last, RBinding(child, "source")) {
              return Ok(last[0])
            }
            pushed = true
            break
          }
          f.pending_kind = 1
          frames[top] = f
          frames.push({
            mid: child,
            name: e.import_name,
            phase: 0,
            idx: 0,
            star: RNull,
            pending_kind: 0,
          })
          pushed = true
          break
        }
      }
      if pushed {
        continue
      }
      if f.name == "default" {
        // Step 6: a default export NEVER comes from `export *`.
        if rx_pop(frames, last, RNull) {
          return Ok(last[0])
        }
        continue
      }
      f.phase = 3
      f.idx = 0
      f.star = RNull
      frames[top] = f
      continue
    }
    if f.phase == 3 {
      // Steps 7-9: StarExportEntries, one child frame at a time.
      let stars = m.syn.star_export_entries
      if f.idx < stars.length() {
        let spec = stars[f.idx]
        f.idx = f.idx + 1
        let child = match module_resolve(rt, spec) {
          Ok(x) => x
          Err(err) => return Err(err)
        }
        f.pending_kind = 2
        frames[top] = f
        frames.push({
          mid: child,
          name: f.name,
          phase: 0,
          idx: 0,
          star: RNull,
          pending_kind: 0,
        })
        continue
      }
      if rx_pop(frames, last, f.star) {
        return Ok(last[0])
      }
      continue
    }
    // Phase 4: a child frame delivered `last[0]` into its parent.
    if f.pending_kind == 1 {
      if rx_pop(frames, last, last[0]) {
        return Ok(last[0])
      }
      continue
    }
    let r = last[0]
    match r {
      RAmbiguous => {
        if rx_pop(frames, last, RAmbiguous) {
          return Ok(last[0])
        }
        continue
      }
      RBinding(cm, cn) => {
        // I3: a star-cycle RNull is transparent; only a genuine second
        // distinct binding makes the name ambiguous.
        let mut ambiguous = false
        match f.star {
          RNull => f.star = RBinding(cm, cn)
          RBinding(sm, sn) => if sm != cm || sn != cn { ambiguous = true }
          RAmbiguous => ambiguous = true
        }
        if ambiguous {
          if rx_pop(frames, last, RAmbiguous) {
            return Ok(last[0])
          }
          continue
        }
        f.phase = 3
        frames[top] = f
        continue
      }
      RNull => {
        f.phase = 3
        frames[top] = f
        continue
      }
    }
  }
  Ok(last[0])
}

///|
/// 16.2.1.6.1 GetExportedNames(exportStarSet). Star-export cycles are cut
/// with a visited set; "default" never propagates through a star export.
fn module_exported_names(
  rt : RT,
  mid : Int32,
  visited : Array[Int32],
  depth : Int32,
) -> Result[Array[String], Flow] {
  let out : Array[String] = []
  if depth > 64 || mid < 0 || mid >= rt.modules.length() {
    return Ok(out)
  }
  let mut i = 0
  while i < visited.length() {
    if visited[i] == mid {
      return Ok(out)
    }
    i = i + 1
  }
  visited.push(mid)
  let m = rt.modules[mid]
  i = 0
  while i < m.syn.local_export_entries.length() {
    let n = m.syn.local_export_entries[i].export_name
    if ml_contains(out, n) == false {
      out.push(n)
    }
    i = i + 1
  }
  i = 0
  while i < m.syn.indirect_export_entries.length() {
    let n = m.syn.indirect_export_entries[i].export_name
    if ml_contains(out, n) == false {
      out.push(n)
    }
    i = i + 1
  }
  i = 0
  while i < m.syn.star_export_entries.length() {
    let spec = m.syn.star_export_entries[i]
    let child = match module_resolve(rt, spec) {
      Ok(x) => x
      Err(err) => return Err(err)
    }
    let names = match module_exported_names(rt, child, visited, depth + 1) {
      Ok(x) => x
      Err(err) => return Err(err)
    }
    let mut j = 0
    while j < names.length() {
      let n = names[j]
      if n != "default" && ml_contains(out, n) == false {
        out.push(n)
      }
      j = j + 1
    }
    i = i + 1
  }
  Ok(out)
}

///|
fn ml_contains(xs : Array[String], s : String) -> Bool {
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
/// ModuleNamespaceCreate (16.2.1.11): prototype null, non-extensible,
/// @@toStringTag = "Module" (configurable), exports sorted by UTF-16 code
/// unit. No property VALUES are cached: every read re-reads the binding.
/// The RESOLUTION graph is cached (it is fixed by Link), so a live read is
/// O(1) rather than a graph walk — this is the hot path for `ns.x` loops.
fn module_namespace_create(
  rt : RT,
  mid : Int32,
  deferred : Bool,
) -> Result[Value, Flow] {
  let m = rt.modules[mid]
  // 16.2.1.10 / Import Defer: the deferred namespace is a SECOND exotic
  // object with its own [[Deferred]] slot. Cache it separately so
  // `import * as e` and `import defer * as d` of the same module are
  // distinct while two deferred imports are identical.
  if deferred {
    if m.ns_deferred_obj is VObj(_) {
      return Ok(m.ns_deferred_obj)
    }
  } else if m.ns_obj is VObj(_) {
    return Ok(m.ns_obj)
  }
  let visited : Array[Int32] = []
  let names = match module_exported_names(rt, mid, visited, 0) {
    Ok(x) => x
    Err(err) => return Err(err)
  }
  let exports : Array[String] = []
  let rec = rt.modules[mid]
  let mut i = 0
  while i < names.length() {
    let r = match module_resolve_export(rt, mid, names[i]) {
      Ok(x) => x
      Err(err) => return Err(err)
    }
    match r {
      RBinding(tm, bn) => {
        exports.push(names[i])
        rec.ns_bind_mod[names[i]] = tm
        rec.ns_bind_name[names[i]] = bn
      }
      _ => ()
    }
    i = i + 1
  }
  ml_sort(exports)
  i = 0
  while i < exports.length() {
    rec.ns_exports.push(exports[i])
    i = i + 1
  }
  let id = new_obj(rt, "Module", -1)
  rt.objs[id].ns_module.push(ml_encode_mid(mid, deferred))
  rt.objs[id].extensible[0] = false
  let done = mr_mut(rt, mid)
  if deferred {
    done.ns_deferred_obj = VObj(id)
  } else {
    done.ns_obj = VObj(id)
  }
  done.ns_deferred = deferred
  mr_save(rt, mid, done)
  Ok(VObj(id))
}

///|
/// Insertion sort by UTF-16 code unit (`str_lt`), not localeCompare and not
/// insertion order. 10.4.6.10 is the one ordering in ECMAScript that is not
/// insertion order.
fn ml_sort(xs : Array[String]) -> Unit {
  let mut i = 1
  while i < xs.length() {
    let key = xs[i]
    let mut j = i - 1
    while j >= 0 && str_lt(key, xs[j]) {
      xs[j + 1] = xs[j]
      j = j - 1
    }
    xs[j + 1] = key
    i = i + 1
  }
}

///|
/// Import Defer: the deferred flag belongs to the NAMESPACE OBJECT, not to
/// the ModuleRecord. `Obj.ns_module[0]` carries the owning record id; a
/// negative value `-(rid+2)` marks the namespace as [[Deferred]]. Encoding
/// it in the existing Int32 slot keeps every one of the ~20 call sites of
/// module_ns_* unchanged; only the six functions below decode.
fn ml_is_deferred(mid : Int32) -> Bool {
  mid < 0
}

///|
fn ml_real_mid(mid : Int32) -> Int32 {
  if mid < 0 { -mid - 2 } else { mid }
}

///|
fn ml_encode_mid(rid : Int32, deferred : Bool) -> Int32 {
  if deferred { -rid - 2 } else { rid }
}

///|
///|
/// 10.4.6.10 [[OwnPropertyKeys]]: sorted exports + @@toStringTag.
fn module_ns_keys(rt : RT, mid : Int32) -> Array[String] {
  let out : Array[String] = []
  match module_ns_exports_list(rt, mid, "") {
    Ok(_) => ()
    Err(_) => return out
  }
  let rid = ml_real_mid(mid)
  if rid < 0 || rid >= rt.modules.length() {
    return out
  }
  let xs = rt.modules[rid].ns_exports
  let mut i = 0
  while i < xs.length() {
    out.push(xs[i])
    i = i + 1
  }
  // @@toStringTag is a Symbol key in ECMAScript. This engine represents
  // Symbol property keys as the String "Symbol(<desc>)"; the namespace
  // exotic `[[OwnPropertyKeys]]` includes it, but `Object.keys` filters
  // Symbol keys, so keeping it OUT of this list reproduces the observable
  // result. `module_ns_has` / `module_ns_get` still answer it.
  out
}

///|
/// Import Defer proposal, IsSymbolLikeNamespaceKey(_P_, _O_): Symbols and
/// (on a deferred namespace) the string "then" take the Ordinary* fast
/// path and never call GetModuleExportsList, so they cannot trigger the
/// evaluation of the deferred module (evaluation-triggers/ignore-*).
fn module_ns_symbol_like(rt : RT, mid : Int32, key : String) -> Bool {
  let is_sym = key.length() > 8 &&
    slice_str(key, 0, 7) == "Symbol(" &&
    slice_str(key, key.length() - 1, key.length()) == ")"
  is_sym || (ml_is_deferred(mid) && key == "then")
}

///|
///|
/// Import Defer proposal, IsModuleSCCEvaluated(_module_): a [[CycleRoot]]
/// overrides the module's own [[Status]], so a leaf that finished while its
/// SCC root is still EVALUATING-ASYNC does not count as evaluated.
fn is_module_scc_evaluated(rt : RT, mid : Int32) -> Bool {
  if mid < 0 || mid >= rt.modules.length() {
    return true
  }
  let m = rt.modules[mid]
  let root = m.cycle_root
  if root >= 0 && root < rt.modules.length() {
    rt.modules[root].status == "evaluated"
  } else {
    m.status == "evaluated"
  }
}

///|
/// Import Defer proposal, ReadyForSyncExecution(_module_, _seen_).
/// The old version returned false for ANY transitive [[HasTLA]] module,
/// even one already EVALUATED — so touching a deferred namespace after its
/// async dependencies had settled threw
/// "deferred module is not ready for synchronous execution"
/// (evaluation-top-level-await/*). Copy the spec order exactly:
///   IsModuleSCCEvaluated -> true (skip the subtree)
///   EVALUATING / EVALUATING-ASYNC -> false
///   [[HasTLA]] -> false
///   recurse over [[RequestedModules]].
fn module_sync_ready(rt : RT, mid : Int32) -> Bool {
  let seen : Array[Int32] = []
  let stack : Array[Int32] = [mid]
  while stack.length() > 0 {
    let cur = stack[stack.length() - 1]
    let _ = stack.pop()
    // step 3: "If seen contains module, return true" — a cycle is benign.
    if ml_contains_int(seen, cur) {
      continue
    }
    seen.push(cur)
    // step 1: a non-Cyclic-Module-Record is always ready.
    if cur < 0 || cur >= rt.modules.length() {
      continue
    }
    let m = rt.modules[cur]
    // IsModuleSCCEvaluated: a [[CycleRoot]] wins over the module's own
    // [[Status]] (async-cycle-dependency-of-deferred-module/main.js).
    if is_module_scc_evaluated(rt, cur) {
      continue
    }
    if m.status == "evaluating" || m.status == "evaluating-async" {
      return false
    }
    // step 7 asserts LINKED; step 8 is the ONLY place [[HasTLA]] matters.
    if m.syn.has_top_level_await {
      // An EVALUATED TLA module already finished its await; only a module
      // still EVALUATING / EVALUATING-ASYNC must block synchronous
      // execution of a deferred namespace. The [[CycleRoot]] may still be
      // the entry whose body is running right now, so step 5 above cannot
      // short-circuit it in this engine's single-SCC DFS.
      if m.status == "evaluated" {
        continue
      }
      return false
    }
    let mut i = 0
    while i < m.syn.requests.length() {
      let child = match module_resolve(rt, m.syn.requests[i]) {
        Ok(x) => x
        Err(_) => -1
      }
      if child >= 0 {
        stack.push(child)
      }
      i = i + 1
    }
  }
  true
}

///|
fn ml_contains_int(xs : Array[Int32], v : Int32) -> Bool {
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
/// Import Defer proposal, GetModuleExportsList(_O_): every ordinary
/// namespace operation on a deferred namespace first evaluates its module
/// synchronously, then clears [[Deferred]]. Errors propagate through the
/// namespace's Result channel (TypeError for an async graph).
fn module_ns_exports_list(
  rt : RT,
  mid : Int32,
  key : String,
) -> Result[Unit, Flow] {
  let rid = ml_real_mid(mid)
  if rid < 0 || rid >= rt.modules.length() {
    return Ok(())
  }
  if ml_is_deferred(mid) == false || module_ns_symbol_like(rt, mid, key) {
    return Ok(())
  }
  let m = rt.modules[rid]
  // Import Defer: a namespace operation on a module that is currently
  // evaluating (or suspended on top-level await) is a TypeError, not a
  // recursive evaluation (get-self-while-evaluating.js,
  // evaluating-async/*).
  if m.status == "evaluating" || m.status == "evaluating-async" ||
    m.status == "evaluating-async" {
    return Err(
      FThrow(
        error_obj(rt, "TypeError", "deferred namespace accessed while evaluating"),
      ),
    )
  }
  // A failed evaluation stays evaluated and rethrows the SAME error object
  // forever (trigger-evaluation.js asserts err1 === err2).
  if m.has_eval_error {
    return Err(FThrow(m.eval_error))
  }
  if m.status != "evaluated" {
    if module_sync_ready(rt, rid) == false {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "deferred module is not ready for synchronous execution",
          ),
        ),
      )
    }
    if m.status == "unlinked" {
      match module_link(rt, rid) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
    }
    match module_evaluate(rt, rid) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
  }
  // Clear [[Deferred]] on THIS namespace object only; the ordinary
  // namespace of the same module is unaffected.
  match rt.modules[rid].ns_deferred_obj {
    VObj(oid) =>
      if oid >= 0 && oid < rt.objs.length() &&
        rt.objs[oid].ns_module.length() > 0 {
        rt.objs[oid].ns_module[0] = rid
      }
    _ => ()
  }
  Ok(())
}

///|
fn module_ns_has(rt : RT, mid : Int32, key : String) -> Bool {
  match module_ns_exports_list(rt, mid, key) {
    Ok(_) => ()
    Err(_) => return false
  }
  if key == "Symbol(Symbol.toStringTag)" {
    return true
  }
  let rid = ml_real_mid(mid)
  if rid < 0 || rid >= rt.modules.length() {
    return false
  }
  let xs = rt.modules[rid].ns_exports
  ml_contains(xs, key)
}

///|
/// Live read with a Result channel (10.4.6.5 [[Get]]). An uninitialized
/// cyclic binding raises ReferenceError rather than yielding undefined.
fn module_ns_get(rt : RT, mid : Int32, key : String) -> Result[Value, Flow] {
  match module_ns_exports_list(rt, mid, key) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  if key == "Symbol(Symbol.toStringTag)" {
    // Import Defer: [[Deferred]] namespaces report "Deferred Module".
    // The value is read through GetModuleExportsList? No — @@toStringTag
    // is symbol-like, so it never triggers evaluation (to-string-tag.js).
    return Ok(VStr(if ml_is_deferred(mid) { "Deferred Module" } else { "Module" }))
  }
  let rid = ml_real_mid(mid)
  if rid < 0 || rid >= rt.modules.length() {
    return Ok(VUndefined)
  }
  let rec = rt.modules[rid]
  if rec.ns_bind_mod.contains(key) == false {
    return Ok(VUndefined)
  }
  let tm = rec.ns_bind_mod[key]
  let bn = rec.ns_bind_name[key]
  if bn == "source" {
    // 10.4.6.5 [[Get]] step 8: ~source~ resolves to the target
    // module's [[ModuleSource]] object; empty -> ReferenceError.
    let ms = module_source_of(rt, tm)
    if ms is VObj(_) {
      return Ok(ms)
    }
    return Err(
      FThrow(
        error_obj(rt, "ReferenceError", "module source object is empty"),
      ),
    )
  }
  if bn == "namespace" {
    // An indirect `export { ns }` of a deferred namespace must keep the
    // deferred identity (reexport-deferred-ns-evaluation.js). The binding
    // recorded at Link time points at the target module; consult its
    // cached deferred namespace to decide which object to hand back.
    let is_defer = ml_is_deferred(mid) ||
      (match rt.modules[tm].ns_deferred_obj {
        VObj(_) => true
        _ => false
      })
    return module_namespace_create(rt, tm, is_defer)
  }
  if tm < 0 || tm >= rt.modules.length() {
    return Ok(VUndefined)
  }
  let tenv = rt.modules[tm].env
  if tenv < 0 || tenv >= rt.envs.length() {
    return Err(
      FThrow(
        error_obj(
          rt,
          "ReferenceError",
          "Cannot access '" + key + "' before initialization",
        ),
      ),
    )
  }
  env_get_binding_value(rt, tenv, bn)
}

///|
/// Plain internal read (get_prop / to_string). The Result-carrying path is
/// `module_ns_get` via `get_prop_accessor`.
fn module_ns_value(rt : RT, mid : Int32, key : String) -> Value {
  match module_ns_get(rt, mid, key) {
    Ok(v) => v
    Err(_) => VUndefined
  }
}

///|
/// 16.2.1.10 GetModuleNamespace.
fn module_get_namespace(
  rt : RT,
  mid : Int32,
  deferred : Bool,
) -> Result[Value, Flow] {
  module_namespace_create(rt, mid, deferred)
}

///|
/// 16.2.1.6.2 InitializeEnvironment. Indirect exports are validated FIRST
/// (before any binding is written), then declarations are instantiated, then
/// import bindings are created. Any failure is a SyntaxError and unwinds the
/// whole Link (which rolls every `linking` module back to `unlinked`).
fn module_initialize_environment(rt : RT, mid : Int32) -> Result[Unit, Flow] {
  let m = rt.modules[mid]
  let mut i = 0
  while i < m.syn.indirect_export_entries.length() {
    let e = m.syn.indirect_export_entries[i]
    let r = match module_resolve_export(rt, mid, e.export_name) {
      Ok(x) => x
      Err(err) => return Err(err)
    }
    match r {
      RBinding(_, _) => ()
      _ =>
        return Err(
          FThrow(
            error_obj(
              rt,
              "SyntaxError",
              "Requested module does not provide an export named '" +
              e.export_name +
              "'",
            ),
          ),
        )
    }
    i = i + 1
  }

  module_decl_instantiation(rt, mid)
  let env = rt.modules[mid].env
  // 16.2.1.6.2 step 4: InstantiateFunctionObject for every hoistable
  // declaration happens at LINK time, before any module body runs. A
  // cyclic import (verify-dfs.js <-> its a_FIXTURE) evaluates the
  // dependency FIRST and must already see `check` as a function.
  if rt.envs[env].kind == "module" {
    hoist_func_decls(rt, env, m.syn.body)
  }
  // ParseJSONModule step 1-2: ? Call(%JSON.parse%, undefined, « source »)
  // then CreateDefaultExportSyntheticModule(json). c25_json_parse already
  // validates the four JSON whitespace forms and rejects trailing junk.
  // A parse failure is a Link error => resolution-phase SyntaxError.
  let jspec = rt.modules[mid].spec
  if rt.module_text_specs.contains(jspec) {
    rt.envs[env].vars["*text*"] = VStr(rt.module_sources[jspec])
  } else if c23_ends_with(jspec, ".json") &&
    rt.module_bytes_specs.contains(jspec) == false {
    let jv = match c25_json_parse(rt, rt.module_sources[jspec]) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    rt.envs[env].vars["*json*"] = jv
  }

  i = 0
  while i < m.syn.import_entries.length() {
    let e = m.syn.import_entries[i]
    let child = match module_resolve(rt, e.module_request) {
      Ok(x) => x
      Err(err) => return Err(err)
    }
    if e.import_name == "source" {
      // 16.2.1.6.2 step 7.d.v: InitializeBinding to the target
      // module's [[ModuleSource]] object (not an indirect binding).
      let ms = module_source_of(rt, child)
      if ms is VObj(_) {
        module_init_binding(rt, env, e.local_name, ms)
      } else {
        return Err(
          FThrow(error_obj(rt, "SyntaxError", "module source object is empty")),
        )
      }
    } else if e.import_name == "*" {
      let ns = match module_get_namespace(rt, child, e.deferred) {
        Ok(x) => x
        Err(err) => return Err(err)
      }
      module_init_binding(rt, env, e.local_name, ns)
    } else {
      let r = match module_resolve_export(rt, child, e.import_name) {
        Ok(x) => x
        Err(err) => return Err(err)
      }
      match r {
        RBinding(tm, bn) =>
          if bn == "source" {
            let ms = module_source_of(rt, tm)
            if ms is VObj(_) {
              module_init_binding(rt, env, e.local_name, ms)
            } else {
              return Err(
                FThrow(
                  error_obj(rt, "SyntaxError", "module source object is empty"),
                ),
              )
            }
          } else if bn == "namespace" {
            let ns = match module_get_namespace(rt, tm, e.deferred) {
              Ok(x) => x
              Err(err) => return Err(err)
            }
            module_init_binding(rt, env, e.local_name, ns)
          } else {
            module_create_import_binding(rt, env, e.local_name, tm, bn)
          }
        _ =>
          return Err(
            FThrow(
              error_obj(
                rt,
                "SyntaxError",
                "Requested module '" +
                e.module_request +
                "' does not provide an export named '" +
                e.import_name +
                "'",
              ),
            ),
          )
      }
    }
    i = i + 1
  }

  // 16.2.1.6.2 step 5: a local export whose binding was not created by a
  // declaration or an import gets a fresh mutable binding.
  i = 0
  while i < m.syn.local_export_entries.length() {
    let e = m.syn.local_export_entries[i]
    if e.local_name.length() > 0 &&
      module_has_binding(rt, env, e.local_name) == false {
      rt.envs[env].vars[e.local_name] = VUndefined
    }
    i = i + 1
  }
  Ok(())
}

///|
priv struct LinkFrame {
  mid : Int32
  mut idx : Int32
}

///|
/// 16.2.1.5.2 Link(). Iterative InnerModuleLinking with an explicit DFS
/// frame stack. On failure every module still in `stack` is rolled back from
/// `linking` to `unlinked` — linking is side-effect-free and retryable.
fn module_link(rt : RT, entry : Int32) -> Result[Unit, Flow] {
  if mr_is(rt, entry, "unlinked") == false {
    return Ok(())
  }
  let stack : Array[Int32] = []
  let frames : Array[LinkFrame] = []
  let mut index = 0
  let e0 = mr_mut(rt, entry)
  e0.status = "linking"
  e0.dfs_index = index
  e0.dfs_ancestor_index = index
  mr_save(rt, entry, e0)
  index = index + 1
  stack.push(entry)
  frames.push({ mid: entry, idx: 0, })

  while frames.length() > 0 {
    let top = frames.length() - 1
    let f = frames[top]
    let m = rt.modules[f.mid]
    if f.idx < m.syn.requests.length() {
      let spec = m.syn.requests[f.idx]
      f.idx = f.idx + 1
      frames[top] = f
      let child = match module_resolve(rt, spec) {
        Ok(x) => x
        Err(err) => {
          ml_rollback(rt, stack)
          return Err(err)
        }
      }
      if mr_is(rt, child, "unlinked") {
        let c = mr_mut(rt, child)
        c.status = "linking"
        c.dfs_index = index
        c.dfs_ancestor_index = index
        mr_save(rt, child, c)
        index = index + 1
        stack.push(child)
        frames.push({ mid: child, idx: 0, })
      } else if mr_is(rt, child, "linking") {
        let p = mr_mut(rt, f.mid)
        let ca = rt.modules[child].dfs_ancestor_index
        if ca < p.dfs_ancestor_index {
          p.dfs_ancestor_index = ca
        }
        mr_save(rt, f.mid, p)
      }
    } else {
      let init = module_initialize_environment(rt, f.mid)
      match init {
        Err(err) => {
          ml_rollback(rt, stack)
          return Err(err)
        }
        Ok(_) => ()
      }
      let me = rt.modules[f.mid]
      if me.dfs_ancestor_index == me.dfs_index {
        while stack.length() > 0 {
          let popped = match stack.pop() {
            Some(x) => x
            None => break
          }
          mr_set_status(rt, popped, "linked")
          if popped == f.mid {
            break
          }
        }
      }
      let _ = frames.pop()
    }
  }
  Ok(())
}

///|
fn ml_rollback(rt : RT, stack : Array[Int32]) -> Unit {
  let mut i = 0
  while i < stack.length() {
    mr_set_status(rt, stack[i], "unlinked")
    i = i + 1
  }
}
