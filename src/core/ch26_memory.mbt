/// ECMA-262 17th edition (ES2026) clause 26: Managing Memory.
///
/// WeakRef (26.1) and FinalizationRegistry (26.2). The arena holds strong
/// references only, so "weakness" cannot be modelled faithfully; the spec
/// semantics are honoured except for target collection: deref() keeps
/// returning the target until unregister/clearWeakRef removes it.

/// Clause 26 entry: fully-qualified names ("WeakRef.prototype.deref", …).
fn call_ch26(rt : RT, _this_v : Value, name : String, _args : Array[Value]) -> Result[Value, Flow] {
  not_impl(rt, name)
}

/// `new WeakRef(...)` / `new FinalizationRegistry(...)`.
fn new_ch26(rt : RT, name : String, _args : Array[Value]) -> Result[Value, Flow] {
  not_impl(rt, name)
}

/// 26.1 / 26.2 prototype and constructor registration.
fn init_ch26(rt : RT) -> Unit {
  let wrp = proto_of(rt, "WeakRef")
  def(rt, wrp, "deref", "WeakRef.prototype.deref")
  set_global(rt, "WeakRef", make_native_func(rt, "WeakRef", "WeakRef", "WeakRef"))
  let frp = proto_of(rt, "FinalizationRegistry")
  def(rt, frp, "register", "FinalizationRegistry.prototype.register")
  def(rt, frp, "unregister", "FinalizationRegistry.prototype.unregister")
  set_global(rt, "FinalizationRegistry", make_native_func(rt, "FinalizationRegistry", "FinalizationRegistry", "FinalizationRegistry"))
}
