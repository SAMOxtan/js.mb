///|
/// ECMA-262 17th edition (ES2026) 27.4.1 / 27.4.2 / 27.4.3: Generator
/// objects, GeneratorStart, GeneratorResume and GeneratorValidate.
///
/// The generator's execution context lives in `gen_machine.mbt` as a data
/// stack (`rt.gen_frames`). This file owns the object-level contract only:
/// [[GeneratorState]], the `next` / `return` / `throw` built-ins, the
/// @@iterator self-returning method, and the [[Prototype]] chain. This keeps
/// the CEK machine, the evaluator and the built-in dispatch layer separated
/// by public interfaces.

///|
/// 27.4.1.1 GeneratorStart: create the Generator object WITHOUT executing
/// the body. Its function environment is created lazily on the first `next`
/// (`gen_start`), as required by 27.4.1.3.
fn gen_create(
  rt : RT,
  fid : Int32,
  this_v : Value,
  fargs : Array[Value],
  async_gen : Bool,
) -> Result[Value, Flow] {
  if fid < 0 || fid >= rt.funcs.length() {
    return Err(FThrow(error_obj(rt, "TypeError", "invalid generator function")))
  }
  let f = rt.funcs[fid]
  // 15.5 EvaluateGeneratorBody / 9.2.12: FunctionDeclarationInstantiation
  // (var hoisting, arguments object and parameter binding initialization)
  // runs WHEN THE GENERATOR FUNCTION IS CALLED, not on the first `next`.
  // GeneratorStart only suspends the BODY. test262's dflt-params-abrupt /
  // *-init-throws / *-init-unresolvable clusters assert.throws around the
  // call itself, so an abrupt default-value expression must propagate here.
  let env = new_env_kind(rt, f.env, "function")
  // 10.2.1.1: same parameterEnv / varEnv split for generators.
  let venv = if has_non_simple_params(f.params) {
    let ve = new_env_kind(rt, env, "function")
    rt.envs[env].vars["_var_env"] = VNum(ve.to_double())
    ve
  } else {
    env
  }
  // 9.1.1.3.5 GetSuperBase: a GeneratorMethod carries the same
  // [[HomeObject]] as an ordinary MethodDefinition (interp.mbt installs
  // `_home_obj` on both). call_value copies it into the function env as
  // `_super_home`; EvaluateGeneratorBody creates its own suspended env
  // here, so it must do the same or `super.x` inside the generator body
  // resolves home=VUndefined and throws TypeError
  // (generator-super-prop-body.js / -param.js).
  if f.props.contains("_home_obj") {
    rt.envs[env].vars["_super_home"] = f.props["_home_obj"]
    rt.envs[venv].vars["_super_home"] = f.props["_home_obj"]
  }
  // 19.2.1.3: the CEK machine executes `let`/`const` declarations
  // directly in the body varEnv (unlike ordinary function bodies, which
  // get a separate lexical env). Pre-record the TOP-LEVEL lexical names
  // so a direct eval's `var x` can detect the conflict even when the
  // declaration statement has not been stepped yet
  // (scope-gen-meth-body-lex-distinct.js).
  let lex_names : Array[String] = []
  let fn_names : Array[String] = []
  spec_lexically_declared_names(f.body, lex_names, fn_names, true)
  let mut packed = ""
  let mut li = 0
  while li < lex_names.length() {
    packed = packed + char_of(1) + lex_names[li] + char_of(1)
    li = li + 1
  }
  let mut fi = 0
  while fi < fn_names.length() {
    packed = packed + char_of(1) + fn_names[fi] + char_of(1)
    fi = fi + 1
  }
  rt.envs[venv].vars["_gen_lex_names"] = VStr(packed)
  let vnames : Array[String] = []
  spec_var_declared_names_stmts(f.body, vnames)
  let mut hi = 0
  while hi < vnames.length() {
    rt.envs[venv].vars[vnames[hi]] = VUndefined
    hi = hi + 1
  }
  // 9.2.12 FunctionDeclarationInstantiation: HoistableDeclarations in a
  // FunctionBody are lexically scoped and instantiated (as function
  // objects) at CALL time, not when the suspended body first runs. The
  // generator CEK machine walks f.body statement-by-statement without
  // eval_stmt_list_comp's hoist_func_decls, so a `function f(){}` inside
  // a generator was invisible to the body (param-dflt-yield-non-strict.js
  // reported "ReferenceError: f is not defined"). SFunc evaluates to the
  // empty Completion in the CEK machine, so this is the only binding site.
  hoist_func_decls(rt, venv, f.body)
  let arguments_obj = make_array(rt, fargs)
  // 10.2.1.1 / 10.4.4.2: a non-strict generator with a SIMPLE parameter
  // list gets the same [[ParameterMap]] as an ordinary function
  // (interp.mbt call_function path). Copy of that construction, on `env`
  // (the parameter environment bind_params uses, and the parent of the
  // body's venv). Without it `arguments[0] = 32` inside a generator body
  // left the formal `a` at 23 (formal-parameters-after-reassignment-*).
  let sloppy = f.strict == false && body_is_strict(f.body) == false &&
    f.props.contains("_class_strict") == false
  let mut simple = true
  let mut pj = 0
  while pj < f.params.length() {
    match f.params[pj] {
      PSimple(_) => ()
      _ => simple = false
    }
    pj = pj + 1
  }
  if sloppy && simple {
    let aid = obj_id_of(arguments_obj)
    let seen : Array[String] = []
    let mut mi = 0
    while mi < f.params.length() && mi < fargs.length() && mi < 8 {
      match f.params[mi] {
        PSimple(nm) => {
          let mut dup = false
          let mut sj = 0
          while sj < seen.length() {
            if seen[sj] == nm {
              dup = true
            }
            sj = sj + 1
          }
          if dup == false {
            seen.push(nm)
            rt.objs[aid].props[args_pmap_key(mi.to_string())] = VStr(nm)
          }
        }
        _ => ()
      }
      mi = mi + 1
    }
    rt.objs[aid].props[char_of(0) + "pmap_env"] = VNum(env.to_double())
    rt.envs[env].vars[char_of(0) + "arguments_obj"] = VNum(aid.to_double())
  }
  // 10.2.1.1: bind `arguments` on the PARAMETER environment so default
  // value expressions (evaluated by bind_params(rt, env, ...)) can see it.
  // Here venv is a CHILD of env, and the body runs with _active_env=venv,
  // so the binding stays reachable through the parent chain. Binding on
  // venv instead made `x = arguments[2]` a ReferenceError.
  rt.envs[env].vars["arguments"] = arguments_obj
  let saved_eval_env = rt.eval_env[0]
  let saved_strict = rt.strict[0]
  rt.eval_env[0] = env
  rt.strict[0] = f.strict || body_is_strict(f.body)
  // 10.4.4.2: strict arguments objects install %ThrowTypeError% accessors.
  if rt.strict[0] && rt.throw_type_error[0] >= 0 {
    let aid = obj_id_of(arguments_obj)
    define_accessor(
      rt,
      aid,
      "callee",
      rt.throw_type_error[0],
      rt.throw_type_error[0],
    )
    // ES2017+: ONLY `callee` is a poison pill; an own "caller" was
    // removed (arguments-caller.js [strict]).
    ch20_set_flags(rt, arguments_obj, "callee", false, false, false)
  } else {
    // 10.4.4.2 step 12 (generator start path, symmetric with interp.mbt):
    // non-strict generator arguments.callee is the generator function.
    let aid = obj_id_of(arguments_obj)
    set_prop(rt, aid, "callee", VFunc(fid))
    ch20_set_flags(rt, arguments_obj, "callee", true, false, true)
  }
  rt.envs[env].vars["_in_param_binding"] = VBool(true)
  let r0 = bind_params(rt, env, f.params, fargs)
  let _ = rt.envs[env].vars.remove("_in_param_binding")
  rt.strict[0] = saved_strict
  rt.eval_env[0] = saved_eval_env
  match r0 {
    Err(e) => return Err(e)
    Ok(_) => ()
  }
  // 27.6.1.1: an AsyncGenerator is a distinct brand with its own
  // [[Prototype]]; the suspended CEK state slots are identical, so the
  // same object-level creation path serves both kinds.
  let kind = if async_gen { "AsyncGenerator" } else { "Generator" }
  // 27.4.1.1 / 27.6.1.1: GetPrototypeFromConstructor is NOT involved;
  // the generator object's [[Prototype]] is the generator FUNCTION's
  // `.prototype` (which itself inherits the intrinsic prototype, carrying
  // next/return/throw). `g() instanceof g` depends on this link.
  // 9.1.14 / 7.3.22 GetFunctionRealm(functionObject): a non-Object
  // `prototype` falls back to the FUNCTION's realm intrinsic, not the
  // main realm's (eval-body-proto-realm.js). The realm marker is installed
  // by make_func / realm_stamped_func and carries the cloned prototypes.
  let rp = realm_marked_id(rt, fid, char_of(0) + "realm_proto_" + kind)
  let mut base = if rp >= 0 { rp } else { proto_of(rt, kind) }
  match f.props.get("prototype") {
    Some(VObj(pid)) => if pid >= 0 && pid < rt.objs.length() { base = pid }
    _ => ()
  }
  let id = new_obj(rt, kind, base)
  set_prop(rt, id, "_fid", VNum(fid.to_double()))
  set_prop(rt, id, "_this", this_v)
  set_prop(rt, id, "_args", make_array(rt, fargs))
  set_prop(rt, id, "_state", VStr("suspendedStart"))
  set_prop(rt, id, "_active_env", VNum(venv.to_double()))
  set_prop(rt, id, "_strict", VBool(f.strict || body_is_strict(f.body)))
  rt.gen_frames[id] = []
  Ok(VObj(id))
}

///|
/// 27.4.3.1 GeneratorValidate: a non-generator receiver is a TypeError.
fn gen_validate(rt : RT, v : Value) -> Result[Int32, Flow] {
  let id = obj_id_of(v)
  if id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "Generator" {
    return Ok(id)
  }
  Err(
    FThrow(
      error_obj(
        rt, "TypeError", "Generator method called on incompatible receiver",
      ),
    ),
  )
}

///|
fn gen_num_prop(rt : RT, gid : Int32, key : String) -> Int32 {
  match get_prop(rt, gid, key) {
    VNum(d) => d.to_int()
    _ => -1
  }
}

///|

///|
/// 27.4.1.3: first resume creates the function environment, hoists var
/// declarations, binds parameters/arguments, then starts the CEK machine.
/// The first `next(value)` argument is deliberately ignored.
fn gen_start(
  rt : RT,
  gid : Int32,
  action : String,
  arg : Value,
) -> Result[Value, Flow] {
  let fid = gen_num_prop(rt, gid, "_fid")
  if fid < 0 || fid >= rt.funcs.length() {
    gen_complete(rt, gid)
    return Err(FThrow(error_obj(rt, "TypeError", "invalid generator function")))
  }
  let f = rt.funcs[fid]
  // The function environment was created and its parameters bound by
  // gen_create at call time (15.5 EvaluateGeneratorBody); only the BODY is
  // suspended. Re-binding here would re-run every default initializer.
  let env = gen_num_prop(rt, gid, "_active_env")
  let saved_eval_env = rt.eval_env[0]
  let saved_strict = rt.strict[0]
  rt.eval_env[0] = env
  match get_prop(rt, gid, "_strict") {
    VBool(b) => rt.strict[0] = b
    _ => ()
  }
  if rt.call_depth[0] >= max_call_depth() {
    rt.strict[0] = saved_strict
    rt.eval_env[0] = saved_eval_env
    let e = Err(
      FThrow(error_obj(rt, "RangeError", "Maximum call stack size exceeded")),
    )
    gen_complete(rt, gid)
    return e
  }
  rt.call_depth[0] = rt.call_depth[0] + 1
  let tv = get_prop(rt, gid, "_this")
  let ctrl = if action == "throw" {
    GC::CThrow(arg)
  } else if action == "return" {
    GC::CReturn(arg)
  } else {
    GC::CNext(f.body, 0, env, tv)
  }
  let saved_async_cek = rt.async_cek[0]
  if gid >= 0 && gid < rt.objs.length() &&
    rt.objs[gid].kind == "AsyncGenerator" {
    rt.async_cek[0] = true
  }
  let r = gen_resume(rt, gid, ctrl)
  rt.async_cek[0] = saved_async_cek
  rt.call_depth[0] = rt.call_depth[0] - 1
  rt.strict[0] = saved_strict
  rt.eval_env[0] = saved_eval_env
  r
}

///|
/// 27.4.1.4 GeneratorResume / 27.4.3.2 GeneratorResumeAbrupt.
fn gen_next(
  rt : RT,
  gid : Int32,
  action : String,
  arg : Value,
) -> Result[Value, Flow] {
  let state = match get_prop(rt, gid, "_state") {
    VStr(s) => s
    _ => "completed"
  }
  if state == "completed" {
    if action == "throw" {
      return Err(FThrow(arg))
    }
    // 27.5.1.4 step 4: a completed generator's return(value) yields
    // { value, done: true } with the ARGUMENT, unlike next().
    if action == "return" {
      return Ok(gen_iter_result(rt, arg, true))
    }
    return Ok(gen_iter_result(rt, VUndefined, true))
  }
  if state == "suspendedStart" {
    // 27.4.1.4 GeneratorResume step 4 / GeneratorStart: the state becomes
    // ~executing~ while the body runs. gen_resume rewrites it on yield /
    // completion, so re-entrant calls hit the TypeError branch below.
    set_prop(rt, gid, "_state", VStr("executing"))
    return gen_start(rt, gid, action, arg)
  }
  if state != "suspendedYield" {
    return Err(
      FThrow(error_obj(rt, "TypeError", "generator is already running")),
    )
  }
  set_prop(rt, gid, "_state", VStr("executing"))
  let saved_eval_env = rt.eval_env[0]
  let saved_strict = rt.strict[0]
  rt.eval_env[0] = gen_num_prop(rt, gid, "_active_env")
  match get_prop(rt, gid, "_strict") {
    VBool(b) => rt.strict[0] = b
    _ => ()
  }
  rt.call_depth[0] = rt.call_depth[0] + 1
  let ctrl = if action == "throw" {
    GC::CThrow(arg)
  } else if action == "return" {
    GC::CReturn(arg)
  } else {
    CValue(arg)
  }
  let saved_async_cek = rt.async_cek[0]
  if gid >= 0 && gid < rt.objs.length() &&
    rt.objs[gid].kind == "AsyncGenerator" {
    rt.async_cek[0] = true
  }
  let r = gen_resume(rt, gid, ctrl)
  rt.async_cek[0] = saved_async_cek
  rt.call_depth[0] = rt.call_depth[0] - 1
  rt.strict[0] = saved_strict
  rt.eval_env[0] = saved_eval_env
  r
}

///|
/// Dispatch for %Generator.prototype%.next / return / throw / @@iterator.
fn call_generator(
  rt : RT,
  this_v : Value,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  let gid = match gen_validate(rt, this_v) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if m == "@@iterator" {
    return Ok(this_v)
  }
  let action = if m == "return" {
    "return"
  } else if m == "throw" {
    "throw"
  } else {
    "next"
  }
  gen_next(rt, gid, action, arg(args, 0))
}

///|
/// Install the %Generator.prototype% methods (27.4.1.2) and the
/// @@iterator self-returning method (27.4.1.3).
fn init_gen(rt : RT) -> Unit {
  init_async_gen(rt)
  let gp = proto_of(rt, "Generator")
  if gp < 0 {
    return
  }
  def(rt, gp, "next", "Generator.prototype.next")
  def(rt, gp, "return", "Generator.prototype.return")
  def(rt, gp, "throw", "Generator.prototype.throw")
  let iter_key = to_property_key(VSymbol("Symbol.iterator"), rt)
  set_prop(rt, gp, iter_key, VNative("Generator.prototype.@@iterator"))
  ch20_set_flags(rt, VObj(gp), iter_key, true, false, true)
  // 27.4.1.2: %Generator.prototype%.constructor is
  // %GeneratorFunction.prototype%, whose .prototype is %Generator.prototype%.
  let gfp = proto_of(rt, "GeneratorFunction")
  if gfp >= 0 {
    set_prop(rt, gp, "constructor", VObj(gfp))
    ch20_set_flags(rt, VObj(gp), "constructor", true, false, true)
    set_prop(rt, gfp, "prototype", VObj(gp))
    // 27.4.3.1: W=false E=false C=true, exactly like the
    // %AsyncGeneratorFunction.prototype% row in async_gen.mbt.
    ch20_set_flags(rt, VObj(gfp), "prototype", false, false, true)
    // 27.4.2: %GeneratorFunction% is a real constructor whose
    // `.prototype` is %Generator.prototype% (an extensible ordinary
    // object). %GeneratorFunction.prototype%.constructor points back.
    let gf = make_native_func(
      rt, "GeneratorFunction", "GeneratorFunction", "Generator",
    )
    // 27.4.2.2: %GeneratorFunction%.prototype is
    // %GeneratorFunction.prototype% (gfp), NOT %Generator.prototype%.
    // make_native_func's proto_name "Generator" installed the latter.
    set_func_prop(rt, func_id_of(gf), "prototype", VObj(gfp))
    ch20_set_flags(rt, gf, "prototype", false, false, false)
    set_prop(rt, gfp, "constructor", gf)
    ch20_set_flags(rt, VObj(gfp), "constructor", false, false, true)
    // make_native_func(..., "Generator") re-installed gp.constructor as
    // gf. Restore the spec value (%GeneratorFunction.prototype%) and
    // its W=false E=false C=true attributes.
    set_prop(rt, gp, "constructor", VObj(gfp))
    ch20_set_flags(rt, VObj(gp), "constructor", false, false, true)
    set_global(rt, "__GeneratorFunction", gf)
  }
  // 7.4.1: the @@iterator method of every intrinsic iterable prototype.
  // Strings iterate by code point; arrays / typed arrays delegate to their
  // values() iterator; %Iterator.prototype%[@@iterator] returns this.
  let ap = proto_of(rt, "Array")
  set_prop(rt, ap, iter_key, VNative("Array.prototype.values"))
  ch20_set_flags(rt, VObj(ap), iter_key, true, false, true)
  let sp = proto_of(rt, "String")
  set_prop(rt, sp, iter_key, VNative("String.prototype.@@iterator"))
  ch20_set_flags(rt, VObj(sp), iter_key, true, false, true)
  let tp = proto_of(rt, "TypedArray")
  set_prop(rt, tp, iter_key, VNative("TypedArray.prototype.values"))
  ch20_set_flags(rt, VObj(tp), iter_key, true, false, true)
  let ip = proto_of(rt, "Iterator")
  // init_gen runs AFTER init_ch27, so this overwrites the earlier
  // `def(ip, @@iterator, "IteratorPrototype[Symbol.iterator]")`.
  // Keep the clause-17 token: intrinsic_attrs row 258 gives length 0
  // and name "[Symbol.iterator]", which the 27.1.3 name/length/prop-desc
  // fixtures assert through `Iterator.prototype[Symbol.iterator]`.
  set_prop(rt, ip, iter_key, VNative("IteratorPrototype[Symbol.iterator]"))
  ch20_set_flags(rt, VObj(ip), iter_key, true, false, true)
}
