///|
/// 16.2 module-graph state-machine tests. These live in the CORE package so
/// they can assert the internal slots directly ([[Status]],
/// [[EvaluationError]], [[Exports]]) rather than inferring them from a
/// four-tuple projection. The host-level corpus covers observable behaviour;
/// this file covers the invariants that make the algorithm correct.

///|
fn mg_rt(sources : Array[(String, String)]) -> RT {
  let rt = new_rt()
  init_runtime(rt)
  // 16.2: all Module code is strict mode code.
  rt.strict[0] = true
  let mut i = 0
  while i < sources.length() {
    let (spec, src) = sources[i]
    rt.module_sources[spec] = src
    i = i + 1
  }
  rt
}

///|
/// 16.2.1.5.2 Link step 4: linking is side-effect-free. A failed load must
/// roll EVERY module in the DFS stack back to `unlinked`, and a later Link
/// (after the host supplies the missing source) must succeed.
test "module(16.2.1.5.2): failed Link rolls back to unlinked and is retryable" {
  let rt = mg_rt([("main.js", "import {x} from 'a.js'; export const y = x;")])
  let mid = module_resolve(rt, "main.js").unwrap()
  let first = module_link(rt, mid)
  assert_true(first is Err(_))
  assert_eq(rt.modules[mid].status, "unlinked")
  rt.module_sources["a.js"] = "export const x = 1;"
  let second = module_link(rt, mid)
  assert_true(second is Ok(_))
  assert_eq(rt.modules[mid].status, "linked")
  let aid = module_resolve(rt, "a.js").unwrap()
  assert_eq(rt.modules[aid].status, "linked")
}

///|
/// 16.2.1.6.3 Evaluate step 2 / InnerModuleEvaluation step 2: evaluation has
/// side effects and must never be retried. A second Evaluate re-throws the
/// SAME error object and returns the SAME capability.
test "module(16.2.1.6.3): evaluation failure is cached and re-thrown" {
  let rt = mg_rt([
    ("main.js", "import 'a.js'; throw new Error('boom');"),
    ("a.js", "export const x = 1;"),
  ])
  let mid = module_resolve(rt, "main.js").unwrap()
  let _ = module_link(rt, mid).unwrap()
  let r1 = module_evaluate(rt, mid)
  assert_true(r1 is Err(_))
  let v1 = match r1 {
    Err(FThrow(v)) => v
    _ => VUndefined
  }
  assert_eq(rt.modules[mid].status, "evaluated")
  assert_true(rt.modules[mid].has_eval_error)
  let r2 = module_evaluate(rt, mid)
  assert_true(r2 is Err(_))
  let v2 = match r2 {
    Err(FThrow(v)) => v
    _ => VUndefined
  }
  assert_true(strict_eq(v1, v2))
  assert_true(strict_eq(v1, rt.modules[mid].eval_error))
}

///|
/// 16.2.1.6.1 ResolveExport: an explicit frame stack keeps a maliciously
/// deep star chain from growing the call stack. 40 modules is well beyond
/// any plausible hand-written barrel file.
test "module(16.2.1.6.1): ResolveExport is iterative over a 40-star chain" {
  let rt = mg_rt([])
  let mut i = 0
  while i < 40 {
    let spec = "m" + i.to_string() + ".js"
    if i == 39 {
      rt.module_sources[spec] = "export const deep = 40;"
    } else {
      rt.module_sources[spec] = "export * from 'm" +
        (i + 1).to_string() +
        ".js';"
    }
    i = i + 1
  }
  let mid = module_resolve(rt, "m0.js").unwrap()
  let r = module_resolve_export(rt, mid, "deep")
  match r {
    Ok(RBinding(tm, bn)) => {
      assert_eq(bn, "deep")
      assert_eq(rt.modules[tm].spec, "m39.js")
    }
    _ => assert_true(false)
  }
}

///|
/// 16.2.1.6.1 step 8.d: two star exports resolving the same name to
/// DIFFERENT bindings produce "ambiguous", which InitializeEnvironment turns
/// into a link-time SyntaxError. `null` and `ambiguous` must stay distinct.
test "module(16.2.1.6.1): ambiguous star exports are not silently resolved" {
  let rt = mg_rt([
    ("main.js", "export * from 'a.js'; export * from 'b.js';"),
    ("a.js", "export const dup = 1;"),
    ("b.js", "export const dup = 2;"),
  ])
  let mid = module_resolve(rt, "main.js").unwrap()
  let r = module_resolve_export(rt, mid, "dup")
  let ambiguous = match r {
    Ok(RAmbiguous) => true
    _ => false
  }
  assert_true(ambiguous)
}

///|
/// 10.4.6: [[OwnPropertyKeys]] is UTF-16 code-unit sorted (not insertion
/// order), and every Get re-reads the binding — no cached values.
test "module(10.4.6): namespace keys are sorted and bindings stay live" {
  let rt = mg_rt([
    ("main.js", "import * as ns from 'a.js'; ns.inc();"),
    ("a.js", "export let n = 0; export function inc() { n = n + 1; }"),
  ])
  let mid = module_resolve(rt, "main.js").unwrap()
  let _ = module_link(rt, mid).unwrap()
  let _ = module_evaluate(rt, mid).unwrap()
  let aid = module_resolve(rt, "a.js").unwrap()
  let _ = module_get_namespace(rt, aid, false).unwrap()
  let keys = module_ns_keys(rt, aid)
  assert_eq(keys.length(), 2)
  assert_eq(keys[0], "inc")
  assert_eq(keys[1], "n")
  assert_eq(to_string(module_ns_value(rt, aid, "n"), rt), "1")
}

///|
/// 12.3.1 / 16.2.1.9: HostGetImportMetaProperties runs once. The object is
/// cached on the Module Record, so `import.meta === import.meta` holds.
test "module(16.2.1.9): import.meta is created once and cached" {
  let rt = mg_rt([("main.js", "export const q = import.meta === import.meta;")])
  let mid = module_resolve(rt, "main.js").unwrap()
  let _ = module_link(rt, mid).unwrap()
  let _ = module_evaluate(rt, mid).unwrap()
  let a = module_import_meta(rt, mid)
  let b = module_import_meta(rt, mid)
  assert_true(strict_eq(a, b))
  assert_eq(to_string(get_prop(rt, obj_id_of(a), "url"), rt), "main.js")
}

///|
/// 9.1.1.5: an import binding is an immutable INDIRECT binding. Every read
/// forwards to the target module's Environment Record; assignment is a
/// TypeError. Linked (not yet evaluated) indirect reads hit the TDZ.
test "module(9.1.1.5): import bindings are indirect and immutable" {
  let rt = mg_rt([
    ("main.js", "import {x} from 'a.js'; export const y = x;"),
    ("a.js", "export let x = 1;"),
  ])
  let mid = module_resolve(rt, "main.js").unwrap()
  let _ = module_link(rt, mid).unwrap()
  let env = rt.modules[mid].env
  assert_true(rt.envs[env].import_mod.contains("x"))
  assert_eq(rt.envs[env].import_name["x"], "x")
  let aid = module_resolve(rt, "a.js").unwrap()
  let _ = module_evaluate(rt, mid).unwrap()
  // The parent read now resolves through the target environment.
  let aenv = rt.modules[aid].env
  rt.envs[aenv].vars["x"] = VNum(9.0)
  assert_eq(to_string(env_get_binding_value(rt, env, "x").unwrap(), rt), "9")
  let w = env_set_mutable_binding(rt, env, "x", VNum(2.0), true)
  assert_true(w is Err(_))
}
