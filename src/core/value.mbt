///|
/// Runtime values.
/// Objects, functions and environments live in an arena and are referenced by
/// integer ids; all mutable state sits inside Map/Array references, so copying a
/// struct never breaks sharing. This avoids mutable-struct aliasing pitfalls.
pub(all) enum Value {
  VUndefined
  VNull
  VBool(Bool)
  VNum(Double)
  VBigInt(String)
  VStr(String)
  VSymbol(String)
  VObj(Int32)
  VFunc(Int32)
  VNative(String)
}

///|
pub(all) struct Obj {
  props : Map[String, Value]
  keys : Array[String]
  proto : Array[Int32]
  /// 10.1.3 [[IsExtensible]] / 10.1.4 [[PreventExtensions]] internal slot.
  /// Held in a one-element Array so struct copies share the same cell.
  extensible : Array[Bool]
  kind : String
  elems : Array[Value]
  /// 10.1.5 accessor descriptors: property key -> getter/setter function id.
  getters : Map[String, Int32]
  setters : Map[String, Int32]
  /// 10.4.2: dense `elems` slots that are HOLES — absent own index
  /// properties. A VUndefined in `elems` is ambiguous between "undefined
  /// value" and "no property", so this set is the single source of truth for
  // presence. It keeps [[Delete]], [[GetOwnProperty]], [[Get]] and
  /// [[OwnPropertyKeys]] in agreement.
  holes : Map[String, Bool]
  /// 10.4.6 Module Namespace Exotic Object. Empty for ordinary objects;
  /// one element holding the owning ModuleRecord id for a namespace. Held in
  /// an Array (not a scalar) so the value layer never needs mutable struct
  /// field write-back semantics. `[[Prototype]]` is null and the object is
  /// non-extensible; the exotic methods live in property access below.
  ns_module : Array[Int32]
}

///|
pub(all) struct Func {
  name : String
  params : Array[Param]
  body : Array[Stmt]
  env : Int32
  is_arrow : Bool
  is_async : Bool
  is_generator : Bool
  bound_this : Array[Value]
  native : String
  /// 10.2.1: strictness inherited from the code where the function was
  /// created (a Function constructor body always starts non-strict).
  strict : Bool
  props : Map[String, Value]
  keys : Array[String]
  /// 15.7: accessor descriptors installed on a function object (the class
  /// constructor for static private getters/setters). Function values are
  /// not Obj ids, so Obj.getters/setters cannot hold these.
  getters : Map[String, Int32]
  setters : Map[String, Int32]
  /// 15.7: PrivateEnvironment inherited at function CREATION. Restored on
  /// every ordinary call so a direct eval inside the body sees the class's
  /// private names (18.2.1.1 PerformEval).
  private_names : Array[Array[String]]
  /// 15.7: brands parallel to `private_names`, one per lexical frame.
  /// A nested class method resolves an OUTER `#x` against the outer
  /// frame's brand, not the brand of the innermost class.
  private_env_brands : Array[Int32]
  /// 15.7: the class private-name brand captured at function CREATION,
  /// restored on every ordinary call. Private fields/methods are stored
  /// under a brand-scoped key so two classes may declare the same `#x`
  /// without sharing a slot (Private Names are globally unique).
  private_brand : Array[Int32]
  /// 10.2.1 / 13.3.8: [[NewTarget]] captured at function CREATION for
  /// arrow functions (lexical inheritance). Ordinary functions obtain
  /// theirs from the [[Construct]] that entered the call.
  new_target : Value
  /// 10.1.3 / 10.1.4: ordinary function objects are extensible too.
  /// VFunc has no Obj arena id, so spec_is_extensible / spec_prevent_
  /// extensions used to short-circuit on obj_id_of(v) == -1 and
  /// Object.preventExtensions(function(){}) was a no-op.
  extensible : Array[Bool]
}

///|
/// 9.1 Environment Records. `kind` is one of
/// "declarative" / "global" / "function" / "module"; `consts` records
/// CreateImmutableBinding (9.1.1.1.3) names so SetMutableBinding (9.1.1.1.5)
/// can reject assignment to a constant binding.
pub(all) struct Env {
  vars : Map[String, Value]
  parent : Array[Int32]
  kind : String
  consts : Map[String, Bool]
  /// 9.1.1.1 TDZ slot: names whose CreateMutable/ImmutableBinding has run
  /// but whose InitializeBinding has not. GetBindingValue / SetMutableBinding
  /// must throw ReferenceError for these, even when an outer `var` of the
  /// same name exists.
  uninit : Map[String, Bool]
  /// 9.1.1.1.6 DeleteBinding: 19.2.1.3 EvalDeclarationInstantiation creates
  /// NEW var/function bindings with CreateMutableBinding(vn, true), i.e.
  /// deletable. Every other binding in this engine is non-deletable.
  deletable : Map[String, Bool]
  /// 9.1.1.5 Module Environment Record: indirect (import) bindings. A name
  /// in these two maps is NOT in `vars`; GetBindingValue forwards to the
  /// target module's Environment Record on EVERY read (live binding), and
  /// SetMutableBinding rejects the write (immutable binding).
  import_mod : Map[String, Int32]
  import_name : Map[String, String]
  /// 9.1.1.2 Object Environment Record: the binding object of a `with`
  /// statement. `kind == "object"` and obj_env[0] >= 0 means HasBinding(N)
  /// is delegated to HasProperty(obj, N) on EVERY lookup (including the
  /// prototype chain), and WithBaseObject() is obj. Non-object records hold
  /// -1. Kept as a one-element Array (like parent) for in-place updates.
  obj_env : Array[Int32]
  /// 9.1.1.3 Function Environment Record: [[NewTarget]] (10.2.1 /
  /// 13.3.8 MetaProperty). Arrow functions inherit the nearest enclosing
  /// function record's value; an ordinary [[Call]] stores undefined and a
  /// [[Construct]] stores the newTarget. Field initializers run with an
  /// implicit function record whose [[NewTarget]] is undefined.
  mut new_target : Value
  /// 9.1.1.1.4 HasThisBinding: an arrow function's function environment
  /// has [[ThisMode]] = lexical and NO this binding. GetThisEnvironment
  /// skips it (18.2.1.1 PerformEval uses the nearest env WITH a this
  /// binding to decide whether eval code is function code).
  mut this_mode_lexical : Bool
}

///|
/// 22.2.7.2: internal slots of a RegExpStringIterator instance.
struct RegExpIterSlot {
  matcher : Value
  s : String
  global : Bool
  unicode : Bool
  mut done : Bool
}

///|
pub(all) struct RT {
  objs : Array[Obj]
  funcs : Array[Func]
  envs : Array[Env]
  /// Free list of Env slots whose call frame has provably finished. A slot
  /// is rebuilt from scratch on reuse, so no stale binding survives.
  env_free : Array[Int32]
  /// Ids of Env records created since the innermost call frame's mark.
  env_temps : Array[Int32]
  /// Per-call-frame water marks into env_temps (stack).
  env_frame_marks : Array[Int32]
  global : Array[Int32]
  output : Array[String]
  protos : Map[String, Int32]
  /// 22.2.7.2 CreateRegExpStringIterator: lazy iterator slots keyed by
  /// object id. Kept off the object itself so ownKeys cannot observe them.
  regexp_iter_slots : Map[String, RegExpIterSlot]
  // Execution-context state (9.4). A direct eval inherits both the caller's
  // strictness (11.2.2 / 18.2.1) and its variable environment (18.2.1.1);
  // a FunctionBody with its own Use Strict Directive sets strictness for the
  // duration of the call.
  strict : Array[Bool]
  eval_env : Array[Int32]
  /// 18.2.1.1: direct-eval flag, set by the CallExpression evaluator.
  eval_direct : Array[Bool]
  /// 18.2.1.1 PerformEval: a direct eval inherits the caller's this
  /// binding as well as its variable environment. VUndefined means the
  /// global execution context (globalThis).
  eval_this : Array[Value]
  /// 15.7 / 18.2.1.1: the PrivateEnvironment frames of the executing
  /// code, inherited by a direct eval's parse goal. Frames are captured at
  /// function creation and restored on each ordinary call.
  private_env : Array[Array[String]]
  /// 15.7: brand per PrivateEnvironment frame, parallel to `private_env`.
  private_env_brands : Array[Int32]
  /// 14.13: label set of the CURRENT loop (one-element cell). Consecutive
  /// labels share one statement, so `a: b: for(...)` passes both names;
  /// an inner loop replaces the cell and restores it on exit, so a jump to
  /// an outer label propagates outward instead of being swallowed here.
  loop_labels : Array[Array[String]]
  /// 15.7: brand of the PrivateEnvironment of the executing code (0 = no
  /// class). A function restores its captured brand on entry; a direct eval
  /// inherits it. Class definition evaluation allocates a fresh brand.
  private_brand : Array[Int32]
  private_brand_seq : Array[Int32]
  /// newTarget of the [[Construct]] currently entering an OrdinaryCall.
  /// Set by construct() / construct_newtarget() and consumed exactly once
  /// by call_value() when it creates the function environment record.
  construct_target : Array[Value]
  // 27.2.1.2 Promise EnqueueJob: FIFO queue of opaque job values drained at
  // microtask checkpoints by `run_pending_jobs` (9.5 Jobs).
  jobs : Array[Value]
  // Shared FIFO cursor. `run_pending_jobs` may be re-entered from inside a
  // job (async_await_value), so the cursor must live on the Realm: every
  // nested drain continues from the same position instead of replaying
  // index 0 (which used to recurse forever).
  jobs_head : Array[Int32]
  // True while an outer drain owns the queue. Nested drains must NOT clear
  // `jobs` / reset `jobs_head`, or they truncate the checkpoint mid-flight.
  jobs_draining : Array[Bool]
  // 16.2 Module graph (P3). The whole graph is owned by the Realm: the host
  // supplies source text keyed by specifier, the core owns loading, the
  // four-phase link, evaluation and the async module state machine. Keeping
  // the registry on RT (rather than a global) makes two evaluations in the
  // same process fully independent and re-entrant.
  module_sources : Map[String, String]
  modules : Array[ModuleRecord]
  module_by_spec : Map[String, Int32]
  /// Module currently executing (for import.meta / import()); -1 in Script.
  module_active : Array[Int32]
  /// Entry module id of the current Evaluate() call.
  module_entry : Array[Int32]
  /// 16.2.1.6 drain_lock: guards against nested module drains.
  module_drain_lock : Array[Bool]
  /// Ready queue of async module ids, drained by the outer-most drain only.
  module_ready : Array[Int32]
  /// [[TopLevelCapability]] promise of the entry Evaluate() call.
  module_capability : Array[Value]
  /// 25.5 DoWait: AgentCanSuspend() is implementation-defined. The host
  /// shim sets it for `flags: [CanBlockIsFalse]` / [CanBlockIsTrue] cases.
  agent_can_block : Array[Bool]
  /// Monotonic execution counter, exposed as an observable in the P3 corpus.
  module_exec_seq : Array[Int32]
  /// ParseModule results cached by the facade so a source is lexed exactly
  /// once per evaluation (syntax pre-check + registry load share the tree).
  module_parsed : Map[String, ModuleSyntax]
  /// 16.2.1.8.x CreateTextModule: specifiers requested through
  /// `import(spec, { with: { type: "text" } })` (or a static WithClause)
  /// resolve to a Synthetic Module Record whose default export is the
  /// source text itself, not JSON/JavaScript. Keyed by specifier so a
  /// Module Record stays idempotent within one Realm.
  module_text_specs : Map[String, Bool]
  /// 16.2.1.8.x CreateBytesModule: specifiers requested through
  /// `with { type: "bytes" }` resolve to a Synthetic Module Record whose
  /// default export is a Uint8Array over an immutable ArrayBuffer.
  module_bytes_specs : Map[String, Bool]
  /// 10.2.4 / 10.4.4.2: the Realm's single %ThrowTypeError% intrinsic. Strict
  /// `arguments` objects install it as the getter AND setter of the poison-pill
  /// `caller` / `callee` properties. Held as a func id so every Realm has its
  /// own identity and no global mutable state leaks between evaluations.
  throw_type_error : Array[Int32]
  /// 23.2.2: %TypedArray% is the [[Prototype]] of every concrete TypedArray
  /// constructor, not %Function.prototype%. Keyed by func id so the override
  /// stays Realm-scoped and OrdinaryGetPrototypeOf needs no global state.
  func_prototypes : Map[Int32, Value]
  /// 20.4.1.1: each Symbol(description) call creates a globally UNIQUE
  /// symbol. The counter is Realm-scoped; the unique tag is encoded in the
  /// VSymbol identity string and stripped by symbol_description().
  sym_counter : Array[Int32]
  /// 14.x Proper Tail Calls: `tail_fn` is the func id of the user function
  /// whose body `call_value` is currently executing; `tail_pos` is true only
  /// while a `return` operand is being evaluated. A self-tail-call becomes
  /// a sentinel Value that `call_value` loops on instead of nesting another
  /// wasm frame (max_call_depth=64 would otherwise turn test262's 100000-
  /// iteration TCO self-tests into RangeError).
  tail_fn : Array[Int32]
  tail_pos : Array[Bool]
  /// 27.7.5.1: true only while a CEK-driven ordinary async function body
  /// is being resumed. In this mode `await` is a real suspension point
  /// (GC::CAwait) instead of an inline microtask drain.
  async_cek : Array[Bool]
  /// 27.4.1: reified [[GeneratorContext]] per Generator object id. The CEK
  /// machine's continuation stack is DATA owned by the Realm, so a suspended
  /// generator does not keep a MoonBit/wasm stack frame alive.
  /// 7.4.1 GetIteratorFromMethod: a Record carrying the iterator object and
  /// its [[NextMethod]], captured by exactly one `Get(iterator, "next")`.
  /// Keyed by the iterator object's arena id (objs is append-only, so ids
  /// are never reused). Without this cache every IteratorStep re-read
  /// "next", which both violates GetIterator's observable operation order
  /// and can restart a getter-produced closure indefinitely.
  iter_next_method : Map[Int32, Value]
  gen_frames : Map[Int32, Array[GK]]
  /// 9.3.3 CreateBuiltinFunction: a `VNative` is a dispatch token with no
  /// per-instance property storage, so its derived own `length`/`name`
  /// cannot be removed from a Map. [[Delete]] records the deleted
  /// (dispatch, key) pair here instead; [[HasOwnProperty]], [[Get]] and
  /// [[OwnPropertyKeys]] all consult it. Kept on the Realm so two
  /// evaluations never share deletion state.
  native_deleted : Map[String, Bool]
  /// Annex B.3.7 / $262.IsHTMLDDA: this one VNative token can carry
  /// user-defined accessor descriptors (custom-*-emulates-undefined.js).
  /// Key = "g:" / "s:" + property key, value = func id.
  html_dda_acc : Map[String, Int32]
  /// Host execution budget. Every evaluation gets a fresh Realm and a fresh
  /// budget; an unbounded script (or a test262 stress case with millions of
  /// iterations) terminates with an explicit InternalError completion instead
  /// of growing the wasm heap until the host process dies with SIGTRAP.
  /// This is host policy, not ECMAScript semantics — see COMPAT.md.
  exec_steps : Array[Int32]
  /// Cumulative string bytes allocated by `+` in this Realm. A step-count
  /// budget alone cannot stop `s = s + s`: each step only ticks once but
  /// doubles the allocation, so ~30 steps reach a 1 GB wasm heap. This is
  /// the memory half of the same host policy.
  str_bytes : Array[Int32]
  /// Tier-1 bytecode JIT: generation tag for this Realm. Function ids are
  /// assigned per evaluation, so the compile cache key must be Realm-scoped
  /// to keep two Scripts from sharing a compiled FunctionBody.
  t1_gen : Array[Int32]
  /// 10.2.1 / 9.4: JS call depth. ECMAScript leaves the stack limit
  /// implementation-defined, but an unbounded recursion in a tree-walking
  /// interpreter overflows the WASM host stack and kills the whole test
  /// process (RangeError: Maximum call stack size exceeded in c7_b42.log,
  /// test/language/expressions/call/tco-non-eval-function-dynamic.js).
  /// Reporting a JS-level RangeError is the spec-sanctioned behaviour and
  /// keeps every other case in the batch measurable.
  call_depth : Array[Int32]
  /// 7.3.22 GetFunctionRealm / 10.2.4: a host realm's `global` object
  /// carries its own TypeError constructor and therefore its own
  /// %ThrowTypeError% intrinsic. `pending_realm` records the base object
  /// of `new <realmGlobal>.Function(...)` so CreateDynamicFunction can
  /// attach that realm's intrinsic to the new function.
  pending_realm : Array[Value]
  /// Set by call_value for the duration of a realm-specific
  /// %ThrowTypeError% invocation; consumed by its native dispatch to stamp
  /// the thrown TypeError with the right realm's constructor.
  active_realm_err : Array[Value]
  /// 9.3.3 / 7.3.22: home intrinsic prototype of a realm-specific
  /// built-in accessor currently executing. Call-scoped like
  /// active_realm_err; -1 means the main realm's own intrinsic.
  active_realm_home : Array[Int32]
  /// Global object of the realm a built-in currently belongs to; -1 for
  /// the main realm. Unresolvable assignments inside a realm-created
  /// function land on THAT realm's global object (9.1.1.4.5).
  active_realm_global : Array[Int32]
  /// IfAbruptDisposeResources: the try-body's throw completion passed to
  /// DisposeResources as its initial completion (14.3.1.2 / 27.4.1.8).
  /// A stack, since nested using declarations produce nested try/finally.
  pending_dispose_err : Array[Value]
  /// 13.3.7.1 GetSuperConstructor() runs BEFORE ArgumentListEvaluation.
  /// The SuperCall evaluator snapshots F.[[Prototype]] into this call-scoped
  /// cell so `Object.setPrototypeOf(F, ...)` inside the argument list does
  /// not change the constructor that `super()` invokes
  /// (staging/sm/class/superCallOrder.js).
  pending_super_ctor : Array[Value]
  /// 15.7.14: the home object of a ClassFieldDefinition / ClassStaticBlock
  /// currently being evaluated — F (the constructor) for static elements,
  /// F.prototype for instance fields. Call-scoped so nested class
  /// definitions restore the outer value. EFieldInit installs it as
  /// `_super_home` on its implicit function environment.
  field_home : Array[Value]
  /// 15.7.14: set for the one PutValue that installs an instance field.
  field_define : Array[Bool]
  /// 15.7.14: field-definition statements deferred to SuperCall for a
  /// derived class with an explicit constructor. Keyed by constructor fid;
  /// removed after the first (and only) initialization.
  field_init_stmts : Map[Int32, Array[Stmt]]
  /// 8.4.5 NamedEvaluation: an anonymous class expression on the RHS of
  /// `x = class {...}` must receive x's name BEFORE ClassDefinitionEvaluation
  /// runs static field initializers (`this.name` is observable there).
  pending_class_name : Array[String]
}

///|
/// Maximum number of nested ECMAScript execution contexts (9.4). ECMA-262
/// leaves the exact stack limit implementation-defined; V8/Node report a
/// `RangeError: Maximum call stack size exceeded` when it is reached. Our
/// tree-walking interpreter uses one WASM host frame per JS call, so without
/// an explicit bound a deep recursion kills the whole `moon test` executable
/// (CI run 48508680499 batch 42, tco-non-eval-function-dynamic.js). The
/// guard must fire WELL BEFORE the WASM host stack is exhausted: each JS call
/// costs roughly ten nested WASM frames (call_value -> eval_block_comp ->
/// eval_stmt_list_comp -> eval_stmt_comp -> expr_comp -> eval_expr ->
/// eval_args -> ...), and 256/512 still overflowed before the check was
/// reached. 64 leaves ordinary recursion untouched and is measured below.
/// Raising this number does NOT implement proper tail calls.
fn max_call_depth() -> Int32 {
  64
}

///|
/// One evaluation step. Returns false once the budget is exhausted.
fn tick(rt : RT) -> Bool {
  // Both budgets are checked at the same point: a doubling string can exhaust
  // memory in ~30 steps, far before the 8M-step budget is reached. The
  // object arena is append-only, so a long loop that creates objects needs
  // its own bound: without it the wasm heap reaches ~1.4 GB and moonrun
  // dies with SIGTRAP, losing every result in the shard. Same host policy,
  // reportable InternalError completion.
  // 10.1.6 / 7.3.x: every Object.getOwnPropertyDescriptor and
  // Reflect.defineProperty call materializes a fresh descriptor Object in
  // the append-only arena. immutable-buffer.js iterates ~100K descriptors,
  // so a 100000 cap aborted it with "host execution budget exceeded" while
  // exec_steps still had 251M ticks left. 400000 is measured to keep the
  // wasm heap well below the ~1.4GB SIGTRAP limit (str_bytes stays capped).
  if rt.exec_steps[0] <= 0 || rt.str_bytes[0] > 134217728 ||
    rt.objs.length() > 400000 {
    false
  } else {
    rt.exec_steps[0] = rt.exec_steps[0] - 1
    true
  }
}

///|
/// Non-local control flow. Err(Flow) propagates through explicit Result matches.
pub(all) enum Flow {
  FThrow(Value)
  FReturn(Value)
  FBreak(String)
  FContinue(String)
  FError(String)
}

///|
fn nan() -> Double {
  0.0 / 0.0
}

///|
fn inf() -> Double {
  1.0 / 0.0
}

///|
fn is_nan(d : Double) -> Bool {
  d != d
}

///|
/// Pure code-point helper used by generated conformance sources. It carries
/// no engine state, so publishing it does not widen the runtime boundary.
pub fn char_of(code : Int32) -> String {
  Int32::unsafe_to_char(code).to_string()
}

///|
fn slice_str(s : String, start : Int32, end : Int32) -> String {
  // Build once with String::from_array. The old `out = out + char_of(...)`
  // was O(n^2): RegExp.prototype.exec slices the full 1.1M-code-unit match
  // of a generated property-escape subject, which took minutes per case.
  let units = s.code_units()
  let n = units.length().to_int()
  let lo = if start < 0 { 0 } else { start }
  let hi = if end > n { n } else { end }
  if lo >= hi {
    return ""
  }
  let out : Array[Char] = []
  let mut i = lo
  while i < hi {
    out.push(Int32::unsafe_to_char(units[i].to_int()))
    i = i + 1
  }
  String::from_array(out)
}

///|
/// 6.1.6.1.20 Number::toString: NaN, the two zeros and the two infinities
/// have fixed String representations before the general radix algorithm.
fn format_num(d : Double) -> String {
  if is_nan(d) {
    return "NaN"
  }
  if d == inf() {
    return "Infinity"
  }
  if d == 0.0 - inf() {
    return "-Infinity"
  }
  if d == 0.0 {
    return "0"
  }
  let s = d.to_string()
  if s.length() >= 2 && slice_str(s, s.length() - 2, s.length()) == ".0" {
    return slice_str(s, 0, s.length() - 2)
  }
  s
}

///|
fn new_rt() -> RT {
  let protos : Map[String, Int32] = Map::from_array([])
  let regexp_iter_slots : Map[String, RegExpIterSlot] = Map::from_array([])
  {
    objs: [],
    funcs: [],
    envs: [],
    global: [-1],
    output: [],
    protos,
    regexp_iter_slots,
    strict: [false],
    eval_env: [0],
    /// 18.2.1.1: true only while the callee is the %eval% intrinsic
    /// reached through an `eval(...)` CallExpression (direct eval).
    eval_direct: [false],
    eval_this: [VUndefined],
    private_env: [],
    private_env_brands: [],
    loop_labels: [[]],
    private_brand: [0],
    private_brand_seq: [0],
    construct_target: [VUndefined],
    jobs: [],
    jobs_head: [0],
    jobs_draining: [false],
    module_sources: Map::from_array([]),
    modules: [],
    module_by_spec: Map::from_array([]),
    module_active: [-1],
    module_entry: [-1],
    module_drain_lock: [false],
    module_ready: [],
    module_capability: [VUndefined],
    module_exec_seq: [0],
    module_parsed: Map::from_array([]),
    module_text_specs: Map::from_array([]),
    module_bytes_specs: Map::from_array([]),
    throw_type_error: [-1],
    pending_realm: [VUndefined],
    active_realm_err: [VUndefined],
    active_realm_global: [-1],
    /// 9.3.3 / 7.3.22: the [[HomeObject]]-equivalent intrinsic prototype
    /// of a realm-specific built-in accessor currently executing (e.g.
    /// `get RegExp.prototype.global` must compare `this` against ITS OWN
    /// realm's %RegExp.prototype%, not the main realm's). Call-scoped.
    active_realm_home: [-1],
    pending_dispose_err: [VUndefined],
    pending_super_ctor: [VUndefined],
    field_home: [VUndefined],
    field_define: [false],
    field_init_stmts: Map::from_array([]),
    pending_class_name: [""],
    func_prototypes: Map::from_array([]),
    sym_counter: [0],
    tail_fn: [-1],
    tail_pos: [false],
    async_cek: [false],
    iter_next_method: Map::from_array([]),
    gen_frames: Map::from_array([]),
    native_deleted: Map::from_array([]),
    html_dda_acc: Map::from_array([]),
    // 8M is the measured value with zero regressions in batch 0 (282 real
    // failures, 0 InternalError). Lowering it to 1M / 200K manufactured
    // 28 / 38 fake InternalError failures in the decodeURI stress cases.
    // Do NOT use this cap to make runaway scripts finish faster: the 850 s
    // batch timeouts came from constructor / built-in loops that never call
    // `tick` at all, so a smaller cap cannot stop them. Those loops are
    // fixed at their source instead.
    exec_steps: [640000000],
    str_bytes: [0],
    env_free: [],
    env_temps: [],
    env_frame_marks: [],
    // Every evaluation starts with an empty JS call stack. Checked in
    // call_value() before a FunctionBody is entered (9.4 Execution Contexts).
    call_depth: [0],
    t1_gen: [t1_next_gen()],
    agent_can_block: [true],
  }
}

///|
fn new_obj(rt : RT, kind : String, proto : Int32) -> Int32 {
  let props : Map[String, Value] = Map::from_array([])
  let o : Obj = {
    props,
    keys: [],
    proto: [proto],
    extensible: [true],
    kind,
    elems: [],
    getters: Map::from_array([]),
    setters: Map::from_array([]),
    holes: Map::from_array([]),
    ns_module: [],
  }
  rt.objs.push(o)
  rt.objs.length() - 1
}

///|
/// 10.1.5 / 10.1.6: define an accessor property. The key is also recorded in
/// the ordinary property map so HasOwnProperty and own-property enumeration
/// see it; get/set dispatch happens in the evaluator, which can propagate
/// abrupt completions from the accessor function.

///|
/// Install an accessor descriptor on a function object (static class
/// elements). Same insertion-order contract as define_accessor.
fn define_func_accessor(
  rt : RT,
  fid : Int32,
  key : String,
  getter : Int32,
  setter : Int32,
) -> Unit {
  if fid < 0 || fid >= rt.funcs.length() {
    return
  }
  let f = rt.funcs[fid]
  if getter >= 0 {
    f.getters[key] = getter
  }
  if setter >= 0 {
    f.setters[key] = setter
  }
  if f.props.contains(key) == false {
    f.keys.push(key)
    f.props[key] = VUndefined
  }
}

///|
fn define_accessor(
  rt : RT,
  id : Int32,
  key : String,
  getter : Int32,
  setter : Int32,
) -> Unit {
  if id < 0 || id >= rt.objs.length() {
    return
  }
  let o = rt.objs[id]
  if getter >= 0 {
    o.getters[key] = getter
  }
  if setter >= 0 {
    o.setters[key] = setter
  }
  if o.kind == "Array" {
    let idx = is_index_key(key)
    if idx >= 0 && idx < max_dense_elems() {
      // 10.4.2.1 [[DefineOwnProperty]] step 3: defining an array
      // index beyond the current length grows "length" to idx+1.
      // set_prop already does this for data properties; the accessor
      // path must too, or `Object.defineProperty(arr,"20",{get})`
      // leaves lastIndexOf blind to the getter's side effect
      // (15.4.4.15-8-a-14.js).
      while o.elems.length() <= idx {
        let k = o.elems.length()
        o.elems.push(VUndefined)
        obj_mark_hole(rt, id, k.to_string())
      }
    }
  }
  if o.props.contains(key) == false {
    o.keys.push(key)
    o.props[key] = VUndefined
  }
  // The key is now an own accessor property; it must no longer be
  // recorded as a hole of the dense element store.
  obj_unmark_hole(rt, id, key)
}

///|
/// 9.1.1.3: resolve [[NewTarget]] from the nearest function environment
/// record. Direct eval inherits this by using the caller's environment.
fn env_new_target(rt : RT, env : Int32) -> Value {
  let mut e = env
  let mut hops = 0
  while e >= 0 && e < rt.envs.length() && hops < 10000 {
    if rt.envs[e].kind == "function" {
      return rt.envs[e].new_target
    }
    if rt.envs[e].parent.length() == 0 {
      return VUndefined
    }
    e = rt.envs[e].parent[0]
    hops = hops + 1
  }
  VUndefined
}

///|
/// 18.2.1.1: does this execution context have a function environment
/// record, i.e. is `new.target` legal in a direct eval here?
fn env_has_function_record(rt : RT, env : Int32) -> Bool {
  let mut e = env
  let mut hops = 0
  while e >= 0 && e < rt.envs.length() && hops < 10000 {
    // 8.3.2 GetThisEnvironment: lexical-this (arrow) environments do not
    // provide the this binding used by PerformEval's inFunction test.
    if rt.envs[e].kind == "function" && rt.envs[e].this_mode_lexical == false {
      return true
    }
    if rt.envs[e].parent.length() == 0 {
      return false
    }
    e = rt.envs[e].parent[0]
    hops = hops + 1
  }
  false
}

///|
/// 18.2.1.1 PerformEval step 6: `inMethod` is true exactly when
/// thisEnvRec has a [[HomeObject]] field. The engine projects
/// [[HomeObject]] as `_super_home` on the function environment
/// (interp.mbt method call / field-initializer paths), and
/// ref_super_property walks the same chain, so mirror that walk here.
fn env_has_super_home(rt : RT, env : Int32) -> Bool {
  let mut e = env
  let mut hops = 0
  while e >= 0 && e < rt.envs.length() && hops < 64 {
    if rt.envs[e].vars.contains("_super_home") {
      return true
    }
    if rt.envs[e].parent.length() == 0 {
      return false
    }
    e = rt.envs[e].parent[0]
    hops = hops + 1
  }
  false
}

///|
/// 19.2.1.1 PerformEval: `inDerivedConstructor` is true when the caller's
/// thisEnv is the Function Environment Record of a DERIVED class
/// constructor (ConstructorKind = derived). call_value marks that record
/// with `_derived_ctor` alongside `_super_ctor`; an arrow / direct eval
/// inherits it through the parent chain. A direct eval from such a
/// context may contain `super()` (derivedConstructorArrowEvalSuperCall.js).
fn env_in_derived_ctor(rt : RT, env : Int32) -> Bool {
  let mut e = env
  let mut hops = 0
  while e >= 0 && e < rt.envs.length() && hops < 64 {
    if rt.envs[e].vars.contains("_derived_ctor") {
      return true
    }
    if rt.envs[e].parent.length() == 0 {
      return false
    }
    e = rt.envs[e].parent[0]
    hops = hops + 1
  }
  false
}

///|
/// Snapshot the PrivateEnvironment frames at function creation. The
/// runtime stack is mutable and grows/shrinks on every class evaluation and
/// ordinary call, so a function must own an immutable copy of the frame
/// list (10.2.1 [[Environment]] is fixed at creation).
fn copy_private_frames(rt : RT) -> Array[Array[String]] {
  let out : Array[Array[String]] = []
  let mut i = 0
  while i < rt.private_env.length() {
    out.push(rt.private_env[i])
    i = i + 1
  }
  out
}

///|
/// Restore the PrivateEnvironment stack to a saved length at the end of an
/// ordinary call (9.4 execution contexts are strictly nested).
fn restore_private_env(rt : RT, base : Int32) -> Unit {
  while rt.private_env.length() > base {
    let _ = rt.private_env.pop()
    let _ = rt.private_env_brands.pop()
  }
}

///|
/// 15.7.14: push one PrivateEnvironment frame with its ClassDefinition
/// brand. Frames and brands are kept in lockstep so private-name lookup
/// can walk the lexical chain.
fn push_private_frame(rt : RT, names : Array[String], brand : Int32) -> Unit {
  rt.private_env.push(names)
  rt.private_env_brands.push(brand)
}

///|
fn pop_private_frame(rt : RT) -> Unit {
  let _ = rt.private_env.pop()
  let _ = rt.private_env_brands.pop()
}

///|
fn copy_private_brands(rt : RT) -> Array[Int32] {
  let out : Array[Int32] = []
  let mut i = 0
  while i < rt.private_env_brands.length() {
    out.push(rt.private_env_brands[i])
    i = i + 1
  }
  out
}

///|
fn env_frame_mark(rt : RT) -> Int32 {
  let m = rt.env_temps.length()
  rt.env_frame_marks.push(m)
  m
}

///|
/// End a frame: recycle all envs created inside it when safe, otherwise
/// just isolate them so an outer recyclable frame cannot claim them.
fn env_frame_end(rt : RT, mark : Int32, recyclable : Bool) -> Unit {
  let top = rt.env_frame_marks.length() - 1
  let balanced = top >= 0 && rt.env_frame_marks[top] == mark
  if balanced {
    let _ = rt.env_frame_marks.pop()
  }
  while rt.env_temps.length() > mark {
    let idx = match rt.env_temps.pop() {
      Some(x) => x
      None => -1
    }
    // A mismatched mark means some nested frame leaked its mark; those
    // slots may still be reachable through a nested frame's own mark, so
    // never recycle them into the free list.
    if balanced && recyclable && idx >= 0 {
      rt.env_free.push(idx)
    }
  }
}

///|
fn new_env_kind(rt : RT, parent : Int32, kind : String) -> Int32 {
  let vars : Map[String, Value] = Map::from_array([])
  let consts : Map[String, Bool] = Map::from_array([])
  let uninit : Map[String, Bool] = Map::from_array([])
  let deletable : Map[String, Bool] = Map::from_array([])
  let import_mod : Map[String, Int32] = Map::from_array([])
  let import_name : Map[String, String] = Map::from_array([])
  let e : Env = {
    vars,
    parent: [parent],
    kind,
    consts,
    uninit,
    deletable,
    import_mod,
    import_name,
    obj_env: [-1],
    this_mode_lexical: false,
    new_target: VUndefined,
  }
  // Frame recycling (env_recycle.mbt): reuse a provably non-escaping slot
  // instead of growing the append-only arena forever.
  if rt.env_free.length() > 0 {
    let idx = match rt.env_free.pop() {
      Some(x) => x
      None => -1
    }
    if idx >= 0 && idx < rt.envs.length() {
      rt.envs[idx] = e
      if rt.env_frame_marks.length() > 0 {
        rt.env_temps.push(idx)
      }
      return idx
    }
  }
  rt.envs.push(e)
  let id = rt.envs.length() - 1
  if rt.env_frame_marks.length() > 0 {
    rt.env_temps.push(id)
  }
  id
}

///|
/// 9.1.1.2 / 14.11: NewObjectEnvironment(O, E, true). `with` needs a
/// withEnvironment whose HasBinding consults the object on every read, so a
/// property added to the object inside the body is visible immediately.
fn new_object_env(rt : RT, parent : Int32, obj_id : Int32) -> Int32 {
  let id = new_env_kind(rt, parent, "object")
  rt.envs[id].obj_env[0] = obj_id
  id
}

///|
fn new_env(rt : RT, parent : Int32) -> Int32 {
  new_env_kind(rt, parent, "declarative")
}

///|
fn new_func(rt : RT, f : Func) -> Int32 {
  rt.funcs.push(f)
  rt.funcs.length() - 1
}

///|
fn is_index_key(key : String) -> Int32 {
  if key.length() == 0 {
    return -1
  }
  let mut i = 0
  let mut n = 0
  while i < key.length() {
    let c = key[i].to_int()
    if c < 48 || c > 57 {
      return -1
    }
    n = n * 10 + (c - 48)
    i = i + 1
  }
  if n.to_string() != key {
    return -1
  }
  n
}

///|
/// 23.2 TypedArray exotic objects: element kinds whose names end in "Array"
/// but are not the plain Array kind. Their elements live in `elems`.
fn is_ta_kind(kind : String) -> Bool {
  if kind == "Array" || kind.length() < 6 {
    return false
  }
  slice_str(kind, kind.length() - 5, kind.length()) == "Array"
}

///|
/// Kinds whose indexed elements live in the `elems` field (Array + TypedArrays).
fn is_indexed_kind(kind : String) -> Bool {
  kind == "Array" || is_ta_kind(kind)
}

///|
/// 10.4.2.2 ArraySetLength: `length` is an own data property whose value can
/// be as large as 2^32-1; it is NOT the size of the dense element store.
/// Materialising `arr.length = 4294967295` as four billion VUndefined slots
/// grew the wasm heap until SIGTRAP killed the whole `moon test` process and
/// discarded the other 1199 results in that batch. Past this ceiling only the
/// logical length is recorded (in a hidden slot filtered out of
/// OwnPropertyKeys); indexed reads above the dense region stay undefined.
fn hidden_len_key() -> String {
  char_of(0) + "len"
}

///|
/// Canonical array-index key in the Double domain. is_index_key uses an
/// Int32 accumulator and overflows past 2^31, so a key like
/// "4294967294" falls through to the ordinary-property branch; the array
/// exotic object must still grow its `length` for it (10.4.2.2).
fn ch20_array_index_d(rt : RT, key : String) -> Double {
  if key.length() == 0 {
    return 0.0 - 1.0
  }
  let d = to_number(VStr(key), rt)
  if d != floor_d(d) || d < 0.0 || d >= 4294967295.0 {
    return 0.0 - 1.0
  }
  if d.to_int64().to_string() != key {
    return 0.0 - 1.0
  }
  d
}

///|
fn max_dense_elems() -> Int32 {
  100000
}

///|
/// Hole bookkeeping for the dense array store. All three live in value.mbt
/// so no clause file reaches into the arena's representation directly.
fn obj_is_hole(rt : RT, id : Int32, key : String) -> Bool {
  id >= 0 && id < rt.objs.length() && rt.objs[id].holes.contains(key)
}

///|
fn obj_mark_hole(rt : RT, id : Int32, key : String) -> Unit {
  if id >= 0 &&
    id < rt.objs.length() &&
    rt.objs[id].holes.contains(key) == false {
    rt.objs[id].holes[key] = true
  }
}

///|
fn obj_unmark_hole(rt : RT, id : Int32, key : String) -> Unit {
  if id >= 0 && id < rt.objs.length() && rt.objs[id].holes.contains(key) {
    let _ = rt.objs[id].holes.remove(key)
  }
}

///|
/// 10.1.8.1 / 10.1.9: an own data property in the dense store shadows an
/// inherited accessor. `props.contains` alone cannot see it.
fn own_has_index_data(rt : RT, ov : Value, key : String) -> Bool {
  let id = obj_id_of(ov)
  if id < 0 || id >= rt.objs.length() {
    return false
  }
  let o = rt.objs[id]
  if o.kind != "Array" {
    return false
  }
  let idx = is_index_key(key)
  idx >= 0 && idx < o.elems.length() && obj_is_hole(rt, id, key) == false
}

///|
/// The effective length is the larger of the physical dense store (which
/// Array.prototype.push et al. grow directly) and any sparse logical length
/// set through the `length` property.
fn array_length_of(rt : RT, id : Int32) -> Double {
  let o = rt.objs[id]
  let phys = o.elems.length().to_double()
  let lk = hidden_len_key()
  if o.props.contains(lk) {
    match o.props[lk] {
      VNum(d) => if d > phys { d } else { phys }
      _ => phys
    }
  } else {
    phys
  }
}

///|
/// 10.1.8 / 9.1.1.3.3: an ordinary object's [[Prototype]] is stored as an
/// Obj id. A FUNCTION may legally be used as `C.prototype` (S13.2.2_A1),
/// so represent that function by a stable "FunctionShadow" object in the
/// prototype arena; property reads on it forward to the function object.
fn shadow_key() -> String {
  char_of(0) + "shadow_func"
}

///|
fn shadow_func_of(rt : RT, id : Int32) -> Int32 {
  if id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "FunctionShadow" {
    match rt.objs[id].props.get(shadow_key()) {
      Some(VNum(d)) => d.to_int()
      _ => -1
    }
  } else {
    -1
  }
}

///|
fn func_shadow_id(rt : RT, fid : Int32) -> Int32 {
  if fid < 0 || fid >= rt.funcs.length() {
    return -1
  }
  let hk = char_of(0) + "shadow_obj"
  match rt.funcs[fid].props.get(hk) {
    Some(VNum(d)) => d.to_int()
    _ => {
      let id = new_obj(rt, "FunctionShadow", -1)
      rt.objs[id].props[shadow_key()] = VNum(fid.to_double())
      rt.funcs[fid].props[hk] = VNum(id.to_double())
      id
    }
  }
}

///|
fn get_prop(rt : RT, id : Int32, key : String) -> Value {
  // 10.4.6.5 [[Get]]: a module namespace ignores Receiver and resolves the
  // binding live on every read. The Result-carrying path is
  // `get_prop_accessor`; this plain read is used by internal helpers.
  if id >= 0 && id < rt.objs.length() && rt.objs[id].ns_module.length() > 0 {
    let mid = rt.objs[id].ns_module[0]
    return module_ns_value(rt, mid, key)
  }
  let mut cur = id
  let mut hops = 0
  while cur >= 0 && cur < rt.objs.length() && hops < 64 {
    let o = rt.objs[cur]
    // A function object used as [[Prototype]]: continue the [[Get]] on the
    // function object (own props, then %Function.prototype% chain).
    if o.kind == "FunctionShadow" {
      let sf = shadow_func_of(rt, cur)
      if sf >= 0 {
        return get_func_prop(rt, sf, key)
      }
    }
    // 10.5.8: same Proxy-in-prototype-chain landing as has_prop.
    if o.kind == "Proxy" {
      return get_value_prop(rt, proxy_chain_leaf(rt, cur), key)
    }
    if is_indexed_kind(o.kind) {
      // 10.4.5.3 [[GetOwnProperty]]: "length" is NOT a canonical
      // IntegerIndex, so it goes through OrdinaryGetOwnProperty. An
      // ordinary own data property installed by Object.defineProperty
      // therefore SHADOWS the virtual view length
      // (Array.prototype.concat_large-typed-array.js defines a fake
      // length=4000 on a 1-element TypedArray and expects concat to
      // advance n by 4000 with only index 0 present). The accessor-capable
      // path (get_prop_accessor) resolves own accessors before reaching
      // here, so only the data-property case needs this guard.
      if key == "length" &&
        (is_ta_kind(o.kind) && o.props.contains(key)) == false {
        if o.props.contains(char_of(0) + "arguments") &&
          o.props.contains(char_of(0) + "args_len_deleted") == false {
          match o.props.get(char_of(0) + "args_len_value") {
            Some(v) => return v
            None => ()
          }
        }
        return VNum(array_length_of(rt, cur))
      }
      let idx = is_index_key(key)
      if idx >= 0 {
        // An explicitly defined own property shadows the dense slot.
        let explicit = o.props.contains(key) ||
          o.getters.contains(key) ||
          o.setters.contains(key)
        if explicit == false &&
          idx < o.elems.length() &&
          obj_is_hole(rt, cur, key) == false {
          return o.elems[idx]
        }
        match o.props.get(key) {
          Some(v) => return v
          None => ()
        }
      }
    }
    // Lumen-style property fast path (value/props/access.rs `get`): one
    // hashing lookup instead of `contains` + `[]` (two probes). The Map is
    // the shape table of this engine; a miss falls through to the prototype
    // link, exactly like a shape/IC miss re-deriving the chain.
    match o.props.get(key) {
      Some(v) => return v
      None => ()
    }
    cur = o.proto[0]
    hops = hops + 1
  }
  VUndefined
}

///|
/// 10.4.4.2 CreateMappedArgumentsObject: [[ParameterMap]] entries live as
/// hidden (NUL-prefixed) arena properties so OwnPropertyKeys never sees
/// them. `pmap_<index>` holds the formal parameter's name, `pmap_env` the
/// function Environment Record that owns the binding.
fn args_pmap_key(key : String) -> String {
  char_of(0) + "pmap_" + key
}

///|
fn args_sync_to_param(rt : RT, id : Int32, key : String, v : Value) -> Unit {
  let o = rt.objs[id]
  match o.props.get(args_pmap_key(key)) {
    Some(VStr(n)) =>
      match o.props.get(char_of(0) + "pmap_env") {
        Some(VNum(d)) => {
          let e = d.to_int()
          if e >= 0 && e < rt.envs.length() {
            rt.envs[e].vars[n] = v
          }
        }
        _ => ()
      }
    _ => ()
  }
}

///|
/// 9.1.1.1.5 SetMutableBinding on a declarative record: a formal parameter
/// that shares a cell with `arguments[i]` writes through the [[ParameterMap]].
fn args_sync_from_param(rt : RT, env : Int32, name : String, v : Value) -> Unit {
  match rt.envs[env].vars.get(char_of(0) + "arguments_obj") {
    Some(VNum(d)) => {
      let aid = d.to_int()
      if aid >= 0 && aid < rt.objs.length() {
        let mut i = 0
        while i < 8 {
          let k = i.to_string()
          match rt.objs[aid].props.get(args_pmap_key(k)) {
            Some(VStr(n)) =>
              if n == name && ch20_flag_at(ch20_flags_of(rt, VObj(aid), k), 0) {
                set_prop(rt, aid, k, v)
                return
              }
            _ => ()
          }
          i = i + 1
        }
      }
    }
    _ => ()
  }
}

///|
fn set_prop(rt : RT, id : Int32, key : String, v : Value) -> Unit {
  if id < 0 || id >= rt.objs.length() {
    return
  }
  // 10.4.6.6 [[Set]] / 10.4.6.8 [[DefineOwnProperty]]: namespaces are
  // read-only views. The strict-mode TypeError is raised by the assignment
  // path (`set_prop_accessor`), which has a Result channel.
  if rt.objs[id].ns_module.length() > 0 {
    return
  }
  let o = rt.objs[id]
  // 25.5.1.1: a reviver's `context.source` describes a value that came
  // from the ORIGINAL JSON text. Any ordinary [[Set]] that replaces the
  // property invalidates that hidden source slot — a forward modification
  // (`this[1] = x`) must make the later reviver call see source undefined.
  // c25_set_source installs the slot AFTER the parse's initial set_prop,
  // so only reviver-side writes reach here.
  match ch20_hidden_get(rt, id, ch20_hidden("c25_sources")) {
    VObj(sid) =>
      if sid >= 0 && sid < rt.objs.length() {
        let _ = rt.objs[sid].props.remove(key)
      }
    _ => ()
  }
  if is_indexed_kind(o.kind) {
    if key == "length" {
      // 10.4.4: the arguments exotic owns an ORDINARY "length" data
      // property (W=true E=false C=true), not ArraySetLength. Keep the
      // exact assigned value in a hidden slot; ToNumber/ToUint32 coercion
      // here made `arguments.length = "something different"` a no-op.
      if o.props.contains(char_of(0) + "arguments") {
        if ch20_flag_at(ch20_flags_of(rt, VObj(id), key), 0) == false {
          return
        }
        o.props[char_of(0) + "args_len_value"] = v
        return
      }
      // 23.2.4.1: TypedArray [[DefineOwnProperty]] rejects "length" writes.
      if is_ta_kind(o.kind) {
        return
      }
      // 10.4.2.2 ArraySetLength: ToUint32-like validation. Out-of-range,
      // non-integral, NaN and infinite values are rejected (RangeError is
      // reported by the assignment path in this simplified engine).
      let n = spec_to_integer_or_infinity(v, rt)
      if is_nan(n) || n < 0.0 || n != floor_d(n) || n >= 4294967296.0 {
        return
      }
      let lk = hidden_len_key()
      // Compare in the Double domain BEFORE ToInt: 4294967295 is a legal
      // array length but overflows Int32 to -1, which would skip the sparse
      // path and leave `length` reporting -1.
      if n > max_dense_elems().to_double() {
        // Sparse length: record it, never materialise it.
        o.props[lk] = VNum(n)
        return
      }
      let target = n.to_int()
      // Back in the dense region: the physical store is authoritative again.
      o.props[lk] = VNum(target.to_double())
      while o.elems.length() > target {
        let _ = o.elems.pop()
        obj_unmark_hole(rt, id, o.elems.length().to_string())
      }
      // 23.1.4.1 step ...: shortening deletes EVERY own array-index
      // property with index >= new length, including the sparse ones
      // stored in props/keys beyond the dense ceiling
      // (S15.4.5.2_A3_T4.js: x[4294967294] = ...; x.length = 2).
      // ch20_array_index_d returns -1 for non-index / hidden keys.
      let mut sk = o.keys.length() - 1
      while sk >= 0 {
        let skey = o.keys[sk]
        if ch20_array_index_d(rt, skey) >= target.to_double() {
          let _ = o.props.remove(skey)
          let _ = o.keys.remove(sk)
        }
        sk = sk - 1
      }
      while o.elems.length() < target {
        let k = o.elems.length()
        o.elems.push(VUndefined)
        // 10.4.2.2 ArraySetLength grows the array WITHOUT creating own
        // index properties; the new slots are holes.
        obj_mark_hole(rt, id, k.to_string())
      }
      return
    }
    let idx = is_index_key(key)
    if idx >= 0 {
      // jillclimb runtime/arguments/lib.rs: only indices inside
      // [[ParameterMap]] share a cell with a formal parameter. An index
      // beyond the original argument count is an ORDINARY own data
      // property; it must NOT grow the dense elems store or `length`
      // (10.4.4 arguments exotic [[DefineOwnProperty]]).
      // 15.4.4.x-2-17.js: arguments[2] = 9; length must stay 2.
      if o.props.contains(char_of(0) + "arguments") && idx >= o.elems.length() {
        if o.extensible[0] == false {
          return
        }
        if o.props.contains(key) == false {
          o.keys.push(key)
        }
        o.props[key] = v
        return
      }
      // 10.1.4: a non-extensible object cannot gain new index properties.
      if o.extensible[0] == false && idx >= o.elems.length() {
        return
      }
      // `a[4294967294] = 1` must not push four billion VUndefined slots.
      // That while-loop never calls `tick`, so no execution/string budget can
      // stop it — it was the real reason nine batches ran past their timeout
      // with no `Total tests:` line. Beyond the dense ceiling the index lives
      // as an ordinary own property (still visible to OwnPropertyKeys).
      if idx >= max_dense_elems() {
        if o.props.contains(key) == false {
          if o.extensible[0] == false {
            return
          }
          o.keys.push(key)
        }
        o.props[key] = v
        // 10.4.2.2: an array-index write beyond the dense ceiling still
        // grows length; the hidden slot records it without materialising.
        let lk = hidden_len_key()
        let cur = if o.props.contains(lk) {
          match o.props[lk] {
            VNum(x) => x
            _ => o.elems.length().to_double()
          }
        } else {
          o.elems.length().to_double()
        }
        let nl = idx.to_double() + 1.0
        if nl > cur {
          o.props[lk] = VNum(nl)
        }
        return
      }
      while o.elems.length() <= idx {
        let k = o.elems.length()
        o.elems.push(VUndefined)
        obj_mark_hole(rt, id, k.to_string())
      }
      // define_accessor leaves `props[key] = VUndefined` as an own-
      // property marker; get_prop's `explicit` check would keep
      // shadowing the dense slot after an accessor->data conversion
      // (15.2.3.6-4-243.js). Below max_dense_elems the dense store is
      // authoritative, so drop only that stale marker; `keys` stays.
      if o.props.contains(key) {
        let _ = o.props.remove(key)
      }
      o.elems[idx] = v
      obj_unmark_hole(rt, id, key)
      // 10.4.4.2 [[DefineOwnProperty]]: a mapped index write also sets
      // the formal parameter's binding through [[ParameterMap]].
      args_sync_to_param(rt, id, key, v)
      // 10.4.5 [[DefineOwnProperty]]: a TypedArray index write goes
      // straight to the Data Block, so other views observe it.
      if is_ta_kind(o.kind) {
        ta_sync_elem(rt, id, idx)
      }
      return
    }
  }
  if o.props.contains(key) == false {
    // 10.1.4.1 OrdinaryPreventExtensions invariant.
    if o.extensible[0] == false {
      return
    }
    o.keys.push(key)
  }
  // A canonical array index whose Int32 parse overflowed still grows an
  // Array exotic object's length (10.4.2.2); TypedArrays own no "length".
  if is_indexed_kind(o.kind) && o.kind == "Array" {
    let d = ch20_array_index_d(rt, key)
    if d >= 0.0 {
      let lk = hidden_len_key()
      let cur = if o.props.contains(lk) {
        match o.props[lk] {
          VNum(x) => x
          _ => o.elems.length().to_double()
        }
      } else {
        o.elems.length().to_double()
      }
      let nl = d + 1.0
      if nl > cur {
        o.props[lk] = VNum(nl)
      }
    }
  }
  o.props[key] = v
  // 9.1.1.4: the global Environment Record's [[ObjectRecord]] IS the
  // global object. jillclimb vm_name::Lookup::Has resolves names with
  // has_key(host, ..., object, key) directly, so there is no binding
  // table apart from the object. set_global writes both `envs[0].vars`
  // (our projection cache) and this arena property; an ordinary
  // `globalThis.X = ...` only reached the arena, leaving identifier
  // resolution stale (tamper-with-global-object.js sanity check).
  // 9.1.1.4 / 9.3: the ObjectRecord of a Global Environment Record IS its
  // global object. A realm global carries `\0realm_global_env` pointing at
  // ITS OWN env; call_eval swaps rt.global[0] to that object, so the old
  // `id == rt.global[0] -> envs[0]` rule mirrored `other.eval('var x=...')`
  // writes into the MAIN realm's declarative record (eval-realm-indirect.js).
  // Conversely `g.hits = 0` from the main realm never touched the realm
  // env's binding, so `hits++` inside a realm setter read undefined -> NaN
  // (staging/sm/Reflect/set.js). NUL-prefixed keys stay out of own_keys.
  let ge = match rt.objs[id].props.get(char_of(0) + "realm_global_env") {
    Some(VNum(d)) => d.to_int()
    _ => if id == rt.global[0] { 0 } else { -1 }
  }
  if ge >= 0 && ge < rt.envs.length() && rt.envs[ge].vars.contains(key) {
    rt.envs[ge].vars[key] = v
  }
}

///|
/// 15.7: a PrivateIdentifier is NOT a property key. The engine stores
/// private fields/methods in the same object arena for lookup, so every
/// reflective API must hide those keys at its boundary.
fn is_private_identifier(name : String) -> Bool {
  name.length() > 0 && name[0].to_int() == 35
}

///|
/// True only for a brand-ENCODED private arena key (`#<brand>:#x`).
/// A computed ClassElementName such as `["#constructor"]` produces the
/// ordinary String property key "#constructor" and must remain visible
/// to hasOwnProperty / verifyProperty / Object.keys.
fn is_private_prop_key(key : String) -> Bool {
  is_private_identifier(key) && key_private_brand(key) >= 0
}

///|
/// 15.7: Private Names are unique per ClassDefinitionEvaluation. Encode the
/// brand into the arena key so `#x` in class C and `#x` in class D never
/// collide. The leading `#` keeps every reflective API's private filter.
/// Resolve a PrivateIdentifier through the lexical PrivateEnvironment
/// chain (15.7.14 / 9.4) and return the brand of the frame that DECLARED
/// it. A method of a nested class referencing an outer `#x` must use the
/// outer brand, otherwise PrivateFieldGet sees a foreign receiver.
fn private_name_brand_opt(rt : RT, name : String) -> Int32? {
  let mut i = rt.private_env.length()
  while i > 0 {
    i = i - 1
    let frame = rt.private_env[i]
    let mut j = 0
    while j < frame.length() {
      if frame[j] == name && i < rt.private_env_brands.length() {
        return Some(rt.private_env_brands[i])
      }
      j = j + 1
    }
  }
  None
}

///|
fn private_brand_key(rt : RT, name : String) -> String {
  // A `#`-prefixed String produced by a COMPUTED property key (or any
  // ordinary property lookup) is not a PrivateIdentifier: only names
  // declared in an active PrivateEnvironment frame are encoded. An
  // undeclared `#x` is already an Early Error from the parse goal.
  if is_private_identifier(name) == false || is_private_prop_key(name) {
    return name
  }
  match private_name_brand_opt(rt, name) {
    Some(b) => "#" + b.to_string() + ":" + name
    None => name
  }
}

///|
/// Extract the declaring brand from an encoded private arena key
/// (`#<brand>:#x`). The brand travels with the Reference, so
/// PrivateFieldGet/Set need not consult the execution context's brand.
fn key_private_brand(key : String) -> Int32 {
  let mut i = 1
  let mut n = 0
  while i < key.length() && key[i].to_int() >= 48 && key[i].to_int() <= 57 {
    n = n * 10 + (key[i].to_int() - 48)
    i = i + 1
  }
  if i < key.length() && key[i].to_int() == 58 {
    n
  } else {
    -1
  }
}

///|
/// The brand stamped on an object/function by [[Construct]] (instances) or
/// ClassDefinitionEvaluation (the constructor, for static private elements).
/// -1 means "never part of a class private environment".
fn object_private_brand(rt : RT, v : Value) -> Int32 {
  match v {
    VObj(id) =>
      if id >= 0 &&
        id < rt.objs.length() &&
        rt.objs[id].props.contains("_private_brand") {
        match rt.objs[id].props["_private_brand"] {
          VNum(d) => d.to_int()
          _ => -1
        }
      } else {
        -1
      }
    VFunc(fid) =>
      if fid >= 0 &&
        fid < rt.funcs.length() &&
        rt.funcs[fid].props.contains("_private_brand") {
        match rt.funcs[fid].props["_private_brand"] {
          VNum(d) => d.to_int()
          _ => -1
        }
      } else {
        -1
      }
    _ => -1
  }
}

///|
/// Stamp a brand on an object/function without exposing it as an ordinary
/// own property (own_keys filters `_private_brand`).
fn stamp_private_brand(rt : RT, v : Value, brand : Int32) -> Unit {
  let bv = VNum(brand.to_double())
  let marker = "|" + brand.to_string() + "|"
  match v {
    VObj(id) =>
      if id >= 0 && id < rt.objs.length() {
        rt.objs[id].props["_private_brand"] = bv
        // 15.7: an object accumulates the private brands of EVERY class
        // in its construction chain. Keeping only the last one made a
        // super-class method's `this.#m` fail on a derived instance
        // (private-*-brand-check-super-class.js).
        let cur = match rt.objs[id].props.get("_private_brands") {
          Some(VStr(x)) => x
          _ => ""
        }
        if cur.contains(marker) == false {
          rt.objs[id].props["_private_brands"] = VStr(cur + marker)
        }
      }
    VFunc(fid) =>
      if fid >= 0 && fid < rt.funcs.length() {
        rt.funcs[fid].props["_private_brand"] = bv
        let cur = match rt.funcs[fid].props.get("_private_brands") {
          Some(VStr(x)) => x
          _ => ""
        }
        if cur.contains(marker) == false {
          rt.funcs[fid].props["_private_brands"] = VStr(cur + marker)
        }
      }
    _ => ()
  }
}

///|
/// 15.7 PrivateElementFind: does the object carry the declaring brand at
/// all? `_private_brand` is only the LAST stamp, so brand checks must use
/// the accumulated set.
fn object_has_private_brand(rt : RT, v : Value, brand : Int32) -> Bool {
  let marker = "|" + brand.to_string() + "|"
  let s = match v {
    VObj(id) =>
      if id >= 0 && id < rt.objs.length() {
        match rt.objs[id].props.get("_private_brands") {
          Some(VStr(x)) => x
          _ => ""
        }
      } else {
        ""
      }
    VFunc(fid) =>
      if fid >= 0 && fid < rt.funcs.length() {
        match rt.funcs[fid].props.get("_private_brands") {
          Some(VStr(x)) => x
          _ => ""
        }
      } else {
        ""
      }
    _ => ""
  }
  s.contains(marker)
}

///|
/// 10.5.7 / 9.1.7.1: HasProperty with an abrupt channel. Same walk as
/// has_prop, but a Proxy in the middle of the prototype chain propagates
/// its `has` trap's abrupt completion instead of swallowing it into false
/// (abrupt-from-ordinary-has-parent-hasproperty.js).
fn has_prop_checked(rt : RT, id : Int32, key : String) -> Result[Bool, Flow] {
  if is_private_prop_key(key) {
    return Ok(false)
  }
  let (handled, ok) = ta_exotic_has(rt, id, key)
  if handled {
    return Ok(ok)
  }
  if id >= 0 && id < rt.objs.length() && rt.objs[id].ns_module.length() > 0 {
    return Ok(module_ns_has(rt, rt.objs[id].ns_module[0], key))
  }
  let mut cur = id
  let mut hops = 0
  while cur >= 0 && cur < rt.objs.length() && hops < 64 {
    let o = rt.objs[cur]
    // 10.4.6.6 / Import Defer: [[HasProperty]] on a namespace in the
    // prototype chain also goes through GetModuleExportsList, so
    // `key in Object.create(ns)` triggers EvaluateSync.
    if o.ns_module.length() > 0 {
      return Ok(module_ns_has(rt, o.ns_module[0], key))
    }
    if o.kind == "Proxy" {
      return match proxy_has(rt, VObj(cur), key) {
        Ok(b) => Ok(b)
        Err(e) => Err(e)
      }
    }
    if is_indexed_kind(o.kind) {
      if key == "length" {
        return Ok(true)
      }
      let idx = is_index_key(key)
      if idx >= 0 &&
        idx < o.elems.length() &&
        obj_is_hole(rt, cur, key) == false {
        return Ok(true)
      }
    }
    if o.props.contains(key) {
      return Ok(true)
    }
    cur = o.proto[0]
    hops = hops + 1
  }
  Ok(false)
}

///|
fn has_prop(rt : RT, id : Int32, key : String) -> Bool {
  if is_private_prop_key(key) {
    return false
  }
  // 10.4.5.2 [[HasProperty]]: a canonical index on a TypedArray is
  // decided by IsValidIntegerIndex alone; no prototype chain walk.
  let (handled, ok) = ta_exotic_has(rt, id, key)
  if handled {
    return ok
  }
  if id >= 0 && id < rt.objs.length() && rt.objs[id].ns_module.length() > 0 {
    return module_ns_has(rt, rt.objs[id].ns_module[0], key)
  }
  let mut cur = id
  let mut hops = 0
  while cur >= 0 && cur < rt.objs.length() && hops < 64 {
    let o = rt.objs[cur]
    if o.ns_module.length() > 0 {
      return module_ns_has(rt, o.ns_module[0], key)
    }
    // 10.5.7: a Proxy in the MIDDLE of the prototype chain owns a
    // [[HasProperty]] internal method. Walking its arena slots (empty)
    // and %Object.prototype% loses the target's property entirely.
    if o.kind == "Proxy" {
      // 10.5.7: enter this Proxy's [[HasProperty]] internal method so
      // an INNER Proxy's `has` trap is still observed. Flattening to
      // proxy_chain_leaf skipped every trap in the chain and lost
      // VFunc/VStr leaves (obj_id_of == -1 -> has_prop false).
      return match proxy_has(rt, VObj(cur), key) {
        Ok(b) => b
        Err(_) => false
      }
    }
    if is_indexed_kind(o.kind) {
      if key == "length" {
        return true
      }
      let idx = is_index_key(key)
      if idx >= 0 &&
        idx < o.elems.length() &&
        obj_is_hole(rt, cur, key) == false {
        return true
      }
      // A sparse index past the dense ceiling is an ordinary own property;
      // do not return false here or the prototype chain is never consulted.
    }
    if o.props.contains(key) {
      return true
    }
    cur = o.proto[0]
    hops = hops + 1
  }
  false
}

///|
fn delete_prop(rt : RT, id : Int32, key : String) -> Bool {
  if id < 0 || id >= rt.objs.length() {
    return true
  }
  // 10.4.6.9 [[Delete]]: namespace exports are non-configurable.
  if rt.objs[id].ns_module.length() > 0 {
    return false
  }
  let o = rt.objs[id]
  if is_indexed_kind(o.kind) &&
    key == "length" &&
    o.props.contains(ch20_desc_key(key)) == false {
    // 10.4.4 CreateUnmappedArgumentsObject: "length" is defined with
    // [[Configurable]]: true, so delete arguments.length succeeds even
    // though the arguments exotic keeps the Array arena kind.
    if o.props.contains(char_of(0) + "arguments") {
      let _ = o.props.remove(char_of(0) + "args_len_value")
      o.props[char_of(0) + "args_len_deleted"] = VBool(true)
      return true
    }
    // 10.4.2.1: an Array/TypedArray INSTANCE's virtual "length" is
    // non-configurable. %TypedArray%.prototype's `length` is instead a
    // configurable accessor installed by def_getter (it owns a hidden
    // attribute record), and spec_delete_prop already checked the flag.
    return false
  }
  if is_indexed_kind(o.kind) && is_index_key(key) >= 0 {
    let idx = is_index_key(key)
    if idx < o.elems.length() {
      o.elems[idx] = VUndefined
      if o.kind == "Array" {
        // 10.1.10 OrdinaryDelete: the own index property is gone, but
        // `length` is unchanged, so the dense slot becomes a HOLE rather
        // than an own property holding undefined.
        obj_mark_hole(rt, id, key)
        // An accessor or explicit data descriptor installed by
        // Object.defineProperty on this index also left a props/keys
        // record. [[Delete]] removes the WHOLE own property: the hidden
        // descriptor and getters/setters are cleared by spec_delete_prop,
        // so clear the exposed record here or hasOwnProperty stays true
        // afterwards and propertyHelper.js isConfigurable reports a
        // configurable descriptor as non-configurable
        // (Object/defineProperty 15.2.3.6-4-*.js, 62 CI regressions).
        if o.props.contains(key) {
          let _ = o.props.remove(key)
        }
        let mut j = o.keys.length() - 1
        while j >= 0 {
          if o.keys[j] == key {
            let _ = o.keys.remove(j)
          }
          j = j - 1
        }
      }
    } else if o.props.contains(key) {
      // An index key installed by Object.defineProperty on an object
      // whose dense store is shorter (e.g. Array.prototype[1]) still
      // lives in props/keys. [[Delete]] must remove the WHOLE own
      // property, otherwise hasOwnProperty / HasProperty keep seeing it
      // (15.4.4.15-8-a-14.js deletes Array.prototype[1] mid-loop).
      let _ = o.props.remove(key)
      let mut j = o.keys.length() - 1
      while j >= 0 {
        if o.keys[j] == key {
          let _ = o.keys.remove(j)
        }
        j = j - 1
      }
    }
    // 10.4.4.2 [[Delete]]: deleting a mapped index breaks the link with
    // the formal parameter (mapped-arguments-nonconfigurable-delete-*).
    if o.props.contains(char_of(0) + "arguments") {
      let _ = o.props.remove(args_pmap_key(key))
    }
    return true
  }
  if o.props.contains(key) {
    let _ = o.props.remove(key)
  }
  // 10.1.10 OrdinaryDelete: the key leaves the creation-order list too.
  // Leaving it behind makes a later re-add append a SECOND entry, so
  // [[OwnPropertyKeys]] reports the same key at both the old and the new
  // position (Object/values|keys|entries/return-order.js).
  let mut dj = o.keys.length() - 1
  while dj >= 0 {
    if o.keys[dj] == key {
      let _ = o.keys.remove(dj)
    }
    dj = dj - 1
  }
  true
}

///|
fn own_keys(rt : RT, id : Int32) -> Array[String] {
  let out : Array[String] = []
  if id < 0 || id >= rt.objs.length() {
    return out
  }
  let o = rt.objs[id]
  // 10.5.4.1: a Proxy's [[OwnPropertyKeys]] is redirected to the
  // handler's ownKeys trap before any ordinary arena projection.
  if o.kind == "Proxy" {
    return proxy_own_keys(rt, id)
  }
  // 10.4.6.10 [[OwnPropertyKeys]]: exports in UTF-16 code-unit order,
  // followed by @@toStringTag. This is the one ordering in the language
  // that is NOT insertion order.
  if o.ns_module.length() > 0 {
    // 10.4.6.10 [[OwnPropertyKeys]]: exports in UTF-16 order followed by
    // @@toStringTag. module_ns_keys returns only the string exports (so
    // Object.getOwnPropertyNames sees exactly those); Reflect.ownKeys must
    // additionally expose the symbol key.
    let nsks = module_ns_keys(rt, o.ns_module[0])
    nsks.push("Symbol(Symbol.toStringTag)")
    return nsks
  }
  if is_indexed_kind(o.kind) {
    let mut i = 0
    while i < o.elems.length() {
      let k = i.to_string()
      if obj_is_hole(rt, id, k) == false {
        out.push(k)
      }
      i = i + 1
    }
    // 10.4.2: ONLY array-exotic objects own a non-enumerable "length".
    // A TypedArray instance is an integer-indexed exotic object: its
    // `length` is an inherited getter on %TypedArray%.prototype, NOT an
    // own property (10.4.5.8). Emitting it here made every
    // Reflect.ownKeys(ta) / Object.getOwnPropertyNames(ta) result carry
    // a spurious "length" (internals/OwnPropertyKeys/ family).
    if o.kind == "Array" {
      out.push("length")
    }
  }
  // 10.1.11.1 OrdinaryOwnPropertyKeys: array-index keys in ascending
  // numeric order, then the remaining string keys in creation order, then
  // symbol keys in creation order. `o.keys` holds creation order only; the
  // rest is a projection computed here so every enumeration API sees the
  // same ordering without duplicating the rule at each call site.
  let int_keys : Array[String] = []
  let str_keys : Array[String] = []
  let sym_keys : Array[String] = []
  let mut j = 0
  while j < o.keys.length() {
    let k = o.keys[j]
    if o.props.contains(k) || o.getters.contains(k) || o.setters.contains(k) {
      // Internal-state slots are not ECMAScript own properties. Keeping
      // them out of [[OwnPropertyKeys]] makes Object.keys(/x/g) === [] and
      // prevents Object.defineProperties(obj, regexp) from treating them as
      // property descriptors. Only the RegExp arena uses these two names.
      // 15.7 PrivateIdentifier values are NOT property keys: they live in
      // a separate private-name environment, so [[OwnPropertyKeys]] (and
      // therefore Object.keys / getOwnPropertyNames / Reflect.ownKeys /
      // hasOwnProperty) must never expose them. The engine stores them in
      // the same arena for lookup, so filter at the projection boundary.
      let private_key = is_private_prop_key(k) ||
        k == "_private_brand" ||
        k == "_proxy_target" ||
        k == "_proxy_handler" ||
        k == "_proxy_callable" ||
        k == "_dispose_state" ||
        k == "_dispose_stack"
      let hidden = private_key ||
        (o.kind == "RegExp" && (k == "_pattern" || k == "_flags")) ||
        // 26.1.1 [[WeakRefTarget]] / 26.2 [[CleanupCallback]] [[Cells]]
        // are internal slots, not own properties. getOwnPropertyNames on
        // a freshly constructed WeakRef / FinalizationRegistry must be [].
        (o.kind == "WeakRef" && k == "_target") ||
        (
          o.kind == "FinalizationRegistry" &&
          (k == "_cleanup" || k == "_records")
        ) ||
        // 10.4.5: integer-indexed exotic objects keep their buffer/view
        // bookkeeping in the ordinary arena. These are internal slots,
        // not ECMAScript own properties, and must never show up in
        // [[OwnPropertyKeys]] / hasOwnProperty / getOwnPropertyNames.
        (
          is_ta_kind(o.kind) &&
          (
            k == "_byteLength" ||
            k == "_byteOffset" ||
            k == "_buf" ||
            k == "_tracking"
          )
        )
      if hidden == false {
        if ch20_is_symbol_key(k) {
          sym_keys.push(k)
        } else if ch20_array_index_d(rt, k) >= 0.0 {
          int_keys.push(k)
        } else {
          str_keys.push(k)
        }
      }
    }
    j = j + 1
  }
  // Insertion sort by numeric index. Ordinary objects carry few index keys
  // (dense ones live in `elems` above), so this is both O(k²) with a tiny k
  // and allocation-free.
  let mut a = 1
  while a < int_keys.length() {
    let key = int_keys[a]
    let n = ch20_array_index_d(rt, key)
    let mut b = a - 1
    while b >= 0 && ch20_array_index_d(rt, int_keys[b]) > n {
      int_keys[b + 1] = int_keys[b]
      b = b - 1
    }
    int_keys[b + 1] = key
    a = a + 1
  }
  let mut m = 0
  while m < int_keys.length() {
    out.push(int_keys[m])
    m = m + 1
  }
  let mut s = 0
  while s < str_keys.length() {
    out.push(str_keys[s])
    s = s + 1
  }
  let mut y = 0
  while y < sym_keys.length() {
    out.push(sym_keys[y])
    y = y + 1
  }
  out
}

///|
/// 20.4.1.1: a Symbol's identity string is `description NUL uniqueTag` for
/// user-created symbols, and just `description` for well-known / registered
/// ones. This projection recovers the human-readable description.
/// 8.4.5 SetFunctionName: a symbol property key contributes
/// "[" + description + "]" to the function name; an anonymous symbol
/// contributes the empty String. Internal symbol keys are
/// "Symbol(" + desc + NUL + counter + ")" (ch20_symbol_value), so a
/// plain String key that merely looks like "Symbol(foo)" is left alone.
fn sfn_name_key(key : String) -> String {
  if key.length() > 8 &&
    slice_str(key, 0, 7) == "Symbol(" &&
    slice_str(key, key.length() - 1, key.length()) == ")" {
    let inner = slice_str(key, 7, key.length() - 1)
    let d = symbol_description(inner)
    if d != inner {
      if d.length() == 0 {
        return ""
      }
      return "[" + d + "]"
    }
  }
  key
}

///|
fn symbol_description(s : String) -> String {
  let mut i = 0
  while i < s.length() {
    if s[i].to_int() == 0 {
      return slice_str(s, 0, i)
    }
    i = i + 1
  }
  s
}

///|
fn to_string(v : Value, rt : RT) -> String {
  match v {
    VUndefined => "undefined"
    VNull => "null"
    VBool(b) => if b { "true" } else { "false" }
    VNum(d) => format_num(d)
    VBigInt(s) => s
    VStr(s) => s
    // 7.1.12 ToString(Symbol) is the human-readable "Symbol(description)".
    // PROPERTY KEYS do not use this path: every computed-key site goes
    // through to_property_key(), which keeps the identity tag so
    // Object.getOwnPropertySymbols can round-trip a user-created symbol.
    VSymbol(s) => "Symbol(" + symbol_description(s) + ")"
    VObj(id) => {
      if id < 0 || id >= rt.objs.length() {
        return "[object Object]"
      }
      let o = rt.objs[id]
      // 7.1.17 ToPrimitive(string) / 20.x wrapper toString: a boxed
      // primitive stringifies to its [[*Data]] slot, NOT "[object Kind]".
      // Object("a") must stringify as "a" for deepEqual's comparePrimitive-
      // Equality (which unboxes via valueOf) and for String(Object("a")).
      if (
          o.kind == "String" ||
          o.kind == "Number" ||
          o.kind == "Boolean" ||
          o.kind == "BigInt" ||
          o.kind == "Symbol"
        ) &&
        o.elems.length() > 0 {
        return to_string(o.elems[0], rt)
      }
      if is_indexed_kind(o.kind) {
        let mut out = ""
        let mut i = 0
        while i < o.elems.length() {
          // Host memory guard. This path does not go through budget_concat,
          // so a million-element join could otherwise grow the wasm heap to
          // SIGTRAP. A truncated string is one failing case, not a dead host.
          if out.length() > 8388608 {
            rt.str_bytes[0] = 134217729
            return out
          }
          if i > 0 {
            out = out + ","
          }
          match o.elems[i] {
            VUndefined | VNull => ()
            x => out = out + to_string(x, rt)
          }
          i = i + 1
        }
        out
      } else if o.kind == "Error" {
        let m = get_prop(rt, id, "message")
        let nm = get_prop(rt, id, "name")
        let prefix = match nm {
          VStr(s) => s
          _ => "Error"
        }
        if m is VStr(s) {
          prefix + ": " + s
        } else {
          prefix
        }
      } else {
        "[object " + o.kind + "]"
      }
    }
    VFunc(_) => "function"
    VNative(_) => "function"
  }
}

///|
fn to_number_prim(p : Value, _rt : RT) -> Double {
  match p {
    VUndefined => nan()
    VNull => 0.0
    VBool(b) => if b { 1.0 } else { 0.0 }
    VNum(d) => d
    // 7.1.4.1 ToNumber Applied to the String Type (StringNumericLiteral).
    VBigInt(s) => spec_string_to_number(s)
    VStr(s) => spec_string_to_number(s)
    _ => nan()
  }
}

///|
/// 7.1.3 ToNumber: ToPrimitive(number) followed by ToNumber of the result.
/// Doing the coercion here (instead of at each operator) gives every
/// numeric abstract operation the same spec behaviour with one code path.
/// The Number() constructor's BigInt special case is expressed by calling
/// `to_number_prim` directly from `call_ch21`, never from `to_number_checked`.
fn to_number(v : Value, rt : RT) -> Double {
  to_number_prim(to_primitive(v, rt), rt)
}

///|
/// 7.1.4 ToNumber: a Symbol or BigInt argument is an abrupt TypeError.
/// Built-in methods that specify ToNumber / ToIntegerOrInfinity / ToLength
/// use this Result-carrying channel; the non-throwing `to_number` remains
/// for internal operator paths that handle NaN themselves and for the
/// `Number()` constructor's explicit BigInt exception.
fn to_number_checked(v : Value, rt : RT) -> Result[Double, Flow] {
  // 7.1.4: ToPrimitive(number) is an abrupt-capable step. Using the
  // non-throwing projection here swallowed getter / valueOf / toString
  // exceptions into a String value, which made every caller see NaN
  // instead of propagating the user-visible completion.
  let p = match to_primitive_input(rt, v, "number") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  match p {
    VSymbol(_) | VBigInt(_) =>
      Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Cannot convert a Symbol/BigInt value to a number",
          ),
        ),
      )
    _ => Ok(to_number_prim(p, rt))
  }
}

///|
/// 7.1.5 ToIntegerOrInfinity with the 7.1.4 abrupt check.
fn to_integer_checked(v : Value, rt : RT) -> Result[Int32, Flow] {
  let d = match to_number_checked(v, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // 7.1.5: ToIntegerOrInfinity preserves +/-Infinity; ToIndex callers
  // apply the < 0 / +Infinity RangeError check themselves.
  if is_nan(d) || d > 1.0e308 || d < -1.0e308 {
    return Ok(0)
  }
  Ok(d.to_int())
}

///|
/// 7.1.22 ToIndex: ? ToIntegerOrInfinity, then reject < 0 and +Infinity
/// with a RangeError. to_integer_checked cannot express infinity (Int32),
/// so callers that need the ToIndex abrupt check use this Result channel.
fn to_index_checked(v : Value, rt : RT) -> Result[Int32, Flow] {
  let d = match to_number_checked(v, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if is_nan(d) {
    return Ok(0)
  }
  if d == inf() || d == 0.0 - inf() {
    return Err(
      FThrow(error_obj(rt, "RangeError", "ToIndex: index out of range")),
    )
  }
  // 7.1.5 truncates toward zero BEFORE the 7.1.22 `integerIndex < 0`
  // check: -0.9 becomes -0, which is NOT < 0 (bits-toindex.js).
  let n = if d < 0.0 { ceil_d(d) } else { floor_d(d) }
  // 7.1.22 step 2: integerIndex > 2^53-1 is a RangeError.
  if n < 0.0 || n > 9007199254740991.0 {
    return Err(
      FThrow(error_obj(rt, "RangeError", "ToIndex: index out of range")),
    )
  }
  Ok(n.to_int())
}

///|
/// 7.1.18 ToString: a Symbol value (or an object whose ToPrimitive(string)
/// yields one) is an abrupt TypeError. `String()` has its own explicit
/// SymbolDescriptiveString path and does not use this channel.
fn to_string_checked(v : Value, rt : RT) -> Result[String, Flow] {
  let p = match to_primitive_input(rt, v, "string") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if is_symbol_value(p) {
    return Err(
      FThrow(error_obj(rt, "TypeError", "Cannot convert a Symbol to a string")),
    )
  }
  Ok(to_string(p, rt))
}

///|
fn to_integer(v : Value, rt : RT) -> Int32 {
  let d = to_number(v, rt)
  if is_nan(d) {
    return 0
  }
  if d > 1.0e308 {
    return 0
  }
  if d < -1.0e308 {
    return 0
  }
  d.to_int()
}

///|
fn is_html_dda_value(v : Value) -> Bool {
  v is VNative("host.IsHTMLDDA")
}

///|
/// Annex B.3.7: $262.IsHTMLDDA is an Object (with [[IsHTMLDDA]]) but is
/// represented by a VNative dispatch token with no arena object. When it
/// is used as a `prototype` (class heritage / instanceof), give it a
/// stable ordinary-object stand-in in the arena so [[Prototype]] chains
/// and OrdinaryHasInstance can name it. The token itself is unchanged.
fn html_dda_shadow_id(rt : RT) -> Int32 {
  let key = char_of(0) + "html_dda_shadow"
  if rt.envs.length() > 0 {
    match rt.envs[0].vars.get(key) {
      Some(VNum(d)) => return d.to_int()
      _ => ()
    }
  }
  let id = new_obj(rt, "HTMLDDA", proto_of(rt, "Object"))
  if rt.envs.length() > 0 {
    rt.envs[0].vars[key] = VNum(id.to_double())
  }
  id
}

///|
fn to_boolean(v : Value, _rt : RT) -> Bool {
  if is_html_dda_value(v) {
    return false
  }
  match v {
    VUndefined | VNull => false
    VBool(b) => b
    VNum(d) => d != 0.0 && is_nan(d) == false
    VBigInt(s) => s != "0"
    VStr(s) => s.length() > 0
    _ => true
  }
}

///|
fn js_typeof(v : Value, _rt : RT) -> String {
  if is_html_dda_value(v) {
    return "undefined"
  }
  match v {
    VUndefined => "undefined"
    VNull => "object"
    VBool(_) => "boolean"
    VNum(_) => "number"
    VBigInt(_) => "bigint"
    VStr(_) => "string"
    VSymbol(_) => "symbol"
    VFunc(_) | VNative(_) => "function"
    VObj(id) =>
      // 20.2.2: %Function.prototype% is a built-in FUNCTION object.
      if id == proto_of(_rt, "Function") {
        "function"
        // 10.5.12 / 13.5.4: a Proxy whose [[ProxyTarget]] is callable
        // HAS a [[Call]] internal method, so typeof is "function", not
        // "object". proxy_chain_leaf strips every Proxy layer; the leaf
        // being VFunc/VNative is exactly IsCallable(target).
      } else if id >= 0 &&
        id < _rt.objs.length() &&
        _rt.objs[id].kind == "Proxy" &&
        (
          ch20_callable(proxy_chain_leaf(_rt, id)) ||
          ch20_hidden_get(_rt, id, "_proxy_callable") is VBool(true)
        ) {
        "function"
      } else {
        "object"
      }
  }
}

///|
fn strict_eq(a : Value, b : Value) -> Bool {
  match (a, b) {
    (VUndefined, VUndefined) => true
    (VNull, VNull) => true
    (VBool(x), VBool(y)) => x == y
    (VNum(x), VNum(y)) => x == y
    (VBigInt(x), VBigInt(y)) => x == y
    (VStr(x), VStr(y)) => x == y
    (VSymbol(x), VSymbol(y)) => x == y
    (VObj(x), VObj(y)) => x == y
    (VFunc(x), VFunc(y)) => x == y
    (VNative(x), VNative(y)) => x == y
    _ => false
  }
}

///|
/// 7.2.13 IsLooselyEqual. Kept as a thin wrapper for any legacy callers;
/// the evaluator uses `spec_is_loosely_equal` directly.
fn loose_eq(a : Value, b : Value, rt : RT) -> Bool {
  spec_is_loosely_equal(a, b, rt)
}

///|
fn proto_of(rt : RT, name : String) -> Int32 {
  if rt.protos.contains(name) {
    rt.protos[name]
  } else {
    -1
  }
}

///|
fn set_proto(rt : RT, name : String, id : Int32) -> Unit {
  rt.protos[name] = id
  // 6.1.7.4: a well-known intrinsic prototype has NO instance internal
  // slots even when its arena `kind` matches instances (Error.prototype is
  // kind "Error", RegExp.prototype is kind "RegExp"). Mark it under a NUL
  // key that is never in `keys`, so brand checks can reject prototypes of
  // ANY realm: realm_clone_proto copies hidden props onto each clone.
  if id >= 0 && id < rt.objs.length() {
    rt.objs[id].props[char_of(0) + "intrinsic_proto"] = VStr(name)
  }
}

///|
fn intrinsic_proto_name(rt : RT, id : Int32) -> String {
  if id < 0 || id >= rt.objs.length() {
    return ""
  }
  match rt.objs[id].props.get(char_of(0) + "intrinsic_proto") {
    Some(VStr(s)) => s
    _ => ""
  }
}

///|
fn get_func_prop(rt : RT, fid : Int32, key : String) -> Value {
  if fid < 0 || fid >= rt.funcs.length() {
    return VUndefined
  }
  let f = rt.funcs[fid]
  if f.props.contains(key) {
    return f.props[key]
  }
  // 10.1.8 [[Get]] for a function object walks the [[Prototype]] chain
  // (15.7.14 derived class → superclass constructor, 23.2.2 concrete
  // TypedArray constructor → %TypedArray%). Static properties such as
  // BYTES_PER_ELEMENT, @@species and static methods are all inherited
  // through this chain, not through %Function.prototype% directly.
  let mut cur = spec_get_prototype_of(rt, VFunc(fid))
  let mut hops = 0
  while hops < 32 {
    match cur {
      VFunc(pid) =>
        if pid >= 0 && pid < rt.funcs.length() {
          let pf = rt.funcs[pid]
          if pf.getters.contains(key) || pf.setters.contains(key) {
            // Accessor descriptors on a prototype are resolved by
            // get_prop_accessor (which can run the getter); the plain
            // fast read must not silently return undefined here.
            return get_prop(rt, proto_of(rt, "Function"), key)
          }
          if pf.props.contains(key) {
            return pf.props[key]
          }
        } else {
          break
        }
      VObj(id) => return get_prop(rt, id, key)
      _ => break
    }
    cur = spec_get_prototype_of(rt, cur)
    hops = hops + 1
  }
  let fp = proto_of(rt, "Function")
  if fp >= 0 {
    return get_prop(rt, fp, key)
  }
  VUndefined
}

///|
fn set_func_prop(rt : RT, fid : Int32, key : String, v : Value) -> Unit {
  if fid < 0 || fid >= rt.funcs.length() {
    return
  }
  let f = rt.funcs[fid]
  if f.props.contains(key) == false {
    f.keys.push(key)
  }
  f.props[key] = v
}

///|
/// 10.1.8 [[Get]] for user-observable property reads inside built-in
/// algorithms. Unlike `get_value_prop` (a data-slot fast read), this runs
/// accessor descriptors with the original receiver and propagates abrupt
/// completions. Use ONLY where ecma262 writes `? Get(O, P)`; descriptor
/// projection and internal-slot reads must keep the fast path.
fn get_value_slot(rt : RT, v : Value, key : String) -> Result[Value, Flow] {
  get_prop_accessor(rt, v, key)
}

///|
fn get_value_prop(rt : RT, v : Value, key : String) -> Value {
  match v {
    VObj(id) => get_prop(rt, id, key)
    VFunc(fid) => get_func_prop(rt, fid, key)
    VNative(name) =>
      // 9.3.3: a built-in function owns `length` and `name`; other keys fall
      // through to Function.prototype. After [[Delete]] the derived key is
      // gone, so the lookup must continue on the prototype like an ordinary
      // missing own property.
      if is_native_own_key(key) &&
        rt.native_deleted.contains(native_deleted_key(name, key)) == false {
        native_own_value(name, key)
      } else {
        get_prop(rt, proto_of(rt, "Function"), key)
      }
    VStr(s) => {
      if key == "length" {
        return VNum(s.length().to_double())
      }
      let idx = is_index_key(key)
      if idx >= 0 && idx < s.length() {
        return VStr(slice_str(s, idx, idx + 1))
      }
      get_prop(rt, proto_of(rt, "String"), key)
    }
    VNum(_) => get_prop(rt, proto_of(rt, "Number"), key)
    VBool(_) => get_prop(rt, proto_of(rt, "Boolean"), key)
    VBigInt(_) => get_prop(rt, proto_of(rt, "BigInt"), key)
    VSymbol(_) => get_prop(rt, proto_of(rt, "Symbol"), key)
    _ => VUndefined
  }
}

///|
fn set_value_prop(rt : RT, v : Value, key : String, val : Value) -> Unit {
  match v {
    VObj(id) => set_prop(rt, id, key, val)
    VFunc(fid) => set_func_prop(rt, fid, key, val)
    _ => ()
  }
}

///|
/// 7.1.18 ToString: a Symbol is not implicitly convertible to a String.
/// The String() constructor has an explicit SymbolDescriptiveString path,
/// so this predicate is applied at ToString call sites instead of changing
/// the shared conversion helper.
fn is_symbol_value(v : Value) -> Bool {
  match v {
    VSymbol(_) => true
    _ => false
  }
}

///|
fn is_nullish(v : Value) -> Bool {
  if is_html_dda_value(v) {
    return true
  }
  match v {
    VUndefined | VNull => true
    _ => false
  }
}

///|

///|
/// 13.15 / 13.16 / 7.3.11: "is undefined or null" is a TYPE check.
/// is_nullish() also folds an [[IsHTMLDDA]] object into null for the
/// Annex B IsLooselyEqual semantics; short-circuit decisions must not
/// use it (coalesce/emulates-undefined.js).
fn is_undef_or_null(v : Value) -> Bool {
  match v {
    VUndefined | VNull => true
    _ => false
  }
}

///|
fn obj_id_of(v : Value) -> Int32 {
  match v {
    VObj(id) => id
    _ => -1
  }
}
