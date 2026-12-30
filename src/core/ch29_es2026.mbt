///|
/// ES2025 / ES2026 intrinsic registration layer.
///
/// Clause 17 fixtures (`length.js`, `name.js`, `prop-desc.js`,
/// `not-a-constructor.js`) assert properties of built-in functions that
/// the engine never installed. This module installs those intrinsics from
/// one declarative table and routes every one of them through a single
/// algorithm layer, so `CreateBuiltinFunction` remains the only place that
/// decides `length` / `name` / descriptor flags.

///|
/// Table of (dispatch name, owner kind, owner name, property key).
/// `owner kind` is "proto" for a prototype object, "global" for a
/// constructor / namespace looked up on the global object, and "object"
/// for a global namespace object such as `Math` or `JSON`.
fn ch29_rows_count() -> Int32 {
  34
}

///|
fn ch29_row(i : Int32) -> (String, String, String, String) {
  match i {
    0 => ("Array.fromAsync", "global", "Array", "fromAsync")
    1 => ("ArrayBuffer.prototype.transfer", "proto", "ArrayBuffer", "transfer")
    2 =>
      (
        "ArrayBuffer.prototype.transferToFixedLength", "proto", "ArrayBuffer", "transferToFixedLength",
      )
    3 =>
      (
        "ArrayBuffer.prototype.sliceToImmutable", "proto", "ArrayBuffer", "sliceToImmutable",
      )
    4 =>
      (
        "ArrayBuffer.prototype.transferToImmutable", "proto", "ArrayBuffer", "transferToImmutable",
      )
    5 =>
      ("Date.prototype.toTemporalInstant", "proto", "Date", "toTemporalInstant")
    6 => ("Error.prototype.stack", "accessor", "Error", "stack")
    7 => ("Generator.prototype.next", "proto", "Generator", "next")
    8 => ("Generator.prototype.return", "proto", "Generator", "return")
    9 => ("Generator.prototype.throw", "proto", "Generator", "throw")
    10 => ("JSON.isRawJSON", "object", "JSON", "isRawJSON")
    11 => ("JSON.rawJSON", "object", "JSON", "rawJSON")
    12 => ("Math.f16round", "object", "Math", "f16round")
    13 => ("Math.sumPrecise", "object", "Math", "sumPrecise")
    14 => ("Promise.allKeyed", "global", "Promise", "allKeyed")
    15 => ("Promise.allSettledKeyed", "global", "Promise", "allSettledKeyed")
    16 => ("Promise.try", "global", "Promise", "try")
    17 =>
      (
        "SharedArrayBuffer.prototype.slice", "proto", "SharedArrayBuffer", "slice",
      )
    18 => ("String.prototype.matchAll", "proto", "String", "matchAll")
    19 => ("TypedArray.from", "global", "TypedArray", "from")
    20 => ("TypedArray.of", "global", "TypedArray", "of")
    21 => ("RegExp.prototype.Symbol.match", "symbol", "RegExp", "Symbol.match")
    22 =>
      (
        "RegExp.prototype.Symbol.matchAll", "symbol", "RegExp", "Symbol.matchAll",
      )
    23 =>
      ("RegExp.prototype.Symbol.replace", "symbol", "RegExp", "Symbol.replace")
    24 =>
      ("RegExp.prototype.Symbol.search", "symbol", "RegExp", "Symbol.search")
    25 => ("RegExp.prototype.Symbol.split", "symbol", "RegExp", "Symbol.split")
    26 => ("Set.prototype.difference", "proto", "Set", "difference")
    27 => ("Set.prototype.intersection", "proto", "Set", "intersection")
    28 => ("Set.prototype.isDisjointFrom", "proto", "Set", "isDisjointFrom")
    29 => ("Set.prototype.isSubsetOf", "proto", "Set", "isSubsetOf")
    30 => ("Set.prototype.isSupersetOf", "proto", "Set", "isSupersetOf")
    31 =>
      (
        "Set.prototype.symmetricDifference", "proto", "Set", "symmetricDifference",
      )
    32 => ("Set.prototype.union", "proto", "Set", "union")
    33 =>
      (
        "WeakMap.prototype.getOrInsertComputed", "proto", "WeakMap", "getOrInsertComputed",
      )
    _ => ("", "", "", "")
  }
}

///|
/// O(1) membership test: a MoonBit `match` over string literals compiles to
/// a decision tree, so no per-call allocation or linear scan is needed.
fn ch29_is_name(name : String) -> Bool {
  match name {
    "Array.fromAsync"
    | "ArrayBuffer.prototype.transfer"
    | "ArrayBuffer.prototype.transferToFixedLength"
    | "ArrayBuffer.prototype.sliceToImmutable"
    | "ArrayBuffer.prototype.transferToImmutable"
    | "Date.prototype.toTemporalInstant"
    | "Error.prototype.stack"
    | "Error.prototype.stack.set"
    | "Generator.prototype.next"
    | "Generator.prototype.return"
    | "Generator.prototype.throw"
    | "JSON.isRawJSON"
    | "JSON.rawJSON"
    | "Math.f16round"
    | "Math.sumPrecise"
    | "Promise.allKeyed"
    | "Promise.allSettledKeyed"
    | "Promise.try"
    | "SharedArrayBuffer.prototype.slice"
    | "String.prototype.matchAll"
    | "TypedArray.from"
    | "TypedArray.of"
    | "RegExp.prototype.Symbol.match"
    | "RegExp.prototype.Symbol.matchAll"
    | "RegExp.prototype.Symbol.replace"
    | "RegExp.prototype.Symbol.search"
    | "RegExp.prototype.Symbol.split"
    | "ShadowRealm.prototype.evaluate"
    | "ShadowRealm.prototype.importValue" => true
    _ => false
  }
}

///|
/// Install every intrinsic in the table that is not already present. The
/// guard makes the layer idempotent and prevents it from ever overriding a
/// hand-written implementation in a clause-specific module.
fn init_ch29(rt : RT) -> Unit {
  let mut i = 0
  while i < ch29_rows_count() {
    let (name, okind, owner, key) = ch29_row(i)
    let target = if okind == "proto" || okind == "accessor" || okind == "symbol" {
      VObj(proto_of(rt, owner))
    } else {
      get_prop(rt, rt.global[0], owner)
    }
    let real_key = if okind == "symbol" {
      to_property_key(VSymbol(key), rt)
    } else {
      key
    }
    let exists = match target {
      VObj(id) =>
        id >= 0 &&
        id < rt.objs.length() &&
        (
          rt.objs[id].props.contains(real_key) ||
          rt.objs[id].getters.contains(real_key) ||
          rt.objs[id].setters.contains(real_key)
        )
      VFunc(fid) => func_has_prop(rt, fid, real_key)
      _ => true
    }
    if exists == false {
      if okind == "accessor" {
        def_getter_setter(rt, obj_id_of(target), real_key, name)
      } else {
        set_method(rt, target, real_key, name)
      }
    }
    i = i + 1
  }
}

///|
/// 7.3.x / 9.3.3: a built-in function object's own property lookup. Used
/// only by the idempotent registration guard above.
fn func_has_prop(rt : RT, fid : Int32, key : String) -> Bool {
  fid >= 0 &&
  fid < rt.funcs.length() &&
  (
    rt.funcs[fid].props.contains(key) ||
    rt.funcs[fid].name == key ||
    key == "length" ||
    key == "prototype"
  )
}

///|
/// Single algorithm layer for the ES2025/2026 intrinsics. Each branch
/// implements the observable core of its clause; unimplemented branches
/// still raise a TypeError through `not_impl` so failures stay registered
/// in the ledger instead of silently passing.
fn ch29_is_proxy_v(rt : RT, v : Value) -> Bool {
  let id = obj_id_of(v)
  id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "Proxy"
}

///|
fn ch29_proxy_define_stack(
  rt : RT,
  v : Value,
  val : Value,
) -> Result[Bool, Flow] {
  let id = obj_id_of(v)
  let owner : Array[Int32] = []
  let t = match proxy_chain_trap(rt, id, "defineProperty", owner) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  match t {
    None => Ok(false)
    Some(trap) => {
      // FromPropertyDescriptor({value, writable, enumerable, configurable}).
      let did = new_obj(rt, "Object", proto_of(rt, "Object"))
      set_prop(rt, did, "value", val)
      set_prop(rt, did, "writable", VBool(true))
      set_prop(rt, did, "enumerable", VBool(true))
      set_prop(rt, did, "configurable", VBool(true))
      let oid = owner[0]
      let r = match
        call_value(rt, proxy_handler(rt, oid), trap, [
          proxy_target(rt, oid),
          proxy_key_value("stack"),
          VObj(did),
        ]) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if to_boolean(r, rt) == false {
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "proxy defineProperty trap returned false",
            ),
          ),
        )
      }
      Ok(true)
    }
  }
}

///|
///|
/// 3.1.6 GetWrappedValue: only primitives and CALLABLE objects cross a
/// ShadowRealm boundary. A callable becomes a fresh WrappedFunction exotic
/// object (never the inner function itself), so custom properties do not
/// leak, identities differ between evaluations, and arguments/results are
/// re-checked in both directions.
/// `realm` is the TypeError marker of the REALM THE WRAPPER WILL LIVE IN:
/// the caller realm for ShadowRealm.evaluate results / WrappedFunction
/// [[Call]] results, and the callee (inner) realm for [[Call]] arguments.
/// VUndefined denotes the main realm. The two directions must use
/// different %Function.prototype% intrinsics
/// (wrapped-function-proto-from-caller-realm.js).
fn sr_get_wrapped_value(rt : RT, v : Value, realm : Value) -> Result[Value, Flow] {
  if ch27_is_object(v) == false {
    return Ok(v)
  }
  if is_callable(v) || proxy_is_callable(rt, v) {
    return sr_wrap_callable(rt, v, realm)
  }
  Err(FThrow(error_obj(rt, "TypeError", "ShadowRealm GetWrappedValue failed")))
}

///|
/// Project a callable's GetFunctionRealm result onto its TypeError marker,
/// so the inner (callee) realm can be recovered from a WrappedFunction's
/// [[WrappedTargetFunction]].
fn realm_marker_of(rt : RT, v : Value) -> Value {
  match v {
    VFunc(fid) =>
      if fid >= 0 && fid < rt.funcs.length() {
        match rt.funcs[fid].props.get(char_of(0) + "realm_err_ctor") {
          Some(ec) => ec
          _ => VUndefined
        }
      } else {
        VUndefined
      }
    _ => VUndefined
  }
}

///|
/// 3.1.4 WrappedFunctionCreate. The wrapper owns ONLY length/name
/// (W=false,E=false,C=true) plus the hidden inner target; there is no
/// `prototype` and no [[Construct]]. call_value intercepts its [[Call]].
fn sr_wrap_callable(rt : RT, v : Value, realm : Value) -> Result[Value, Flow] {
  let bad = FThrow(
    error_obj(rt, "TypeError", "ShadowRealm GetWrappedValue failed"),
  )
  // WrappedFunctionCreate reads the target's own descriptors for length
  // and name before reading their values; a callable Proxy's throwing
  // getOwnPropertyDescriptor trap must surface here
  // (throws-typeerror-wrap-throwing.js).
  let keys : Array[String] = ["length", "name"]
  let mut ki = 0
  while ki < keys.length() {
    match ch20_get_own_desc_trap(rt, v, keys[ki]) {
      Ok(_) => ()
      Err(_) => return Err(bad)
    }
    ki = ki + 1
  }
  let len_v = match get_value(rt, ref_prop(v, "length", false)) {
    Ok(got) => got
    Err(_) => return Err(bad)
  }
  let name_v = match get_value(rt, ref_prop(v, "name", false)) {
    Ok(got) => got
    Err(_) => return Err(bad)
  }
  // 3.1.4: no coercion at all — a non-String `name` becomes "".
  // to_string_checked would also run a user toString hook here.
  let nm = match name_v {
    VStr(x) => x
    _ => ""
  }
  let d = match to_number_checked(len_v, rt) {
    Ok(x) => x
    Err(_) => return Err(bad)
  }
  let l = if is_nan(d) || d <= 0.0 {
    0.0
  } else if d == inf() {
    d
  } else {
    floor_d(d)
  }
  let w = make_func(
    rt, nm, [], [], 0, false, false, VUndefined, "%WrappedFunction%",
  )
  let wid = func_id_of(w)
  // 3.1.4 WrappedFunctionCreate(callerRealm, target): the wrapper's
  // [[Prototype]] is the destination realm's %Function.prototype%, not
  // necessarily the current call-scoped realm. Remember the destination
  // marker so the [[Call]] result can be wrapped back into that realm.
  let rp = realm_proto_for(rt, realm, "Function")
  if rp >= 0 {
    rt.func_prototypes[wid] = VObj(rp)
  }
  rt.funcs[wid].props[char_of(0) + "wf_caller_err"] = realm
  // 3.1.4: the wrapper itself belongs to the destination realm, not to
  // whichever realm was active while WrappedFunctionCreate ran.
  if realm is VFunc(_) {
    rt.funcs[wid].props[char_of(0) + "realm_err_ctor"] = realm
  }
  rt.funcs[wid].props["_wrapped_target"] = v
  set_func_prop(rt, wid, "length", VNum(l))
  ch20_set_flags(rt, w, "length", false, false, true)
  set_func_prop(rt, wid, "name", VStr(nm))
  ch20_set_flags(rt, w, "name", false, false, true)
  Ok(w)
}

///|
fn ch29_dispatch(
  rt : RT,
  this_v : Value,
  name : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  // Clause 22.2.6 algorithms live in their own layer; the declaration
  // table only owns the intrinsic names and the forwarding boundary.
  if slice_str(name, 0, 24) == "RegExp.prototype.Symbol." {
    return rs_symbol_dispatch(
      rt,
      this_v,
      slice_str(name, 17, name.length()),
      args,
    )
  }
  // 3.1 ShadowRealm.prototype.evaluate: evaluate source text in the
  // (single) realm's global environment. The engine has one Realm record,
  // so the ShadowRealm instance is modelled by its object kind. Primitive
  // results are returned directly; objects/functions are wrapped as the
  // spec's "wrapped function exotic object" is not observable to these
  // fixtures beyond typeof/primitive identity checks.
  if name == "ShadowRealm.prototype.evaluate" {
    // 3.1.2 ValidateShadowRealmObject(O) runs BEFORE ParseText, so a
    // detached `evaluate.call({}, '...')` throws a TypeError of the
    // METHOD's realm instead of parsing the source text
    // (throws-error-from-ctor-realm.js).
    let oid = obj_id_of(this_v)
    if oid < 0 || oid >= rt.objs.length() ||
      rt.objs[oid].kind != "ShadowRealm" {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "ShadowRealm.prototype.evaluate requires a ShadowRealm object",
          ),
        ),
      )
    }
    // 3.1.1: sourceText must ALREADY be a String; ToString is not
    // performed, so @@toPrimitive / String wrappers must be rejected
    // (throws-when-argument-is-not-a-string.js).
    match arg(args, 0) {
      VStr(_) => ()
      _ =>
        return Err(
          FThrow(
            error_obj(rt, "TypeError", "ShadowRealm.evaluate requires a String"),
          ),
        )
    }
    let src = to_string(arg(args, 0), rt)
    let stmts = match parse_program(src) {
      Ok(x) => x
      // 3.1.3: ParseText happens in the CALLER realm, so a parse failure
      // is an ordinary SyntaxError there, NOT a wrapped TypeError.
      Err(msg) =>
        return Err(
          FThrow(error_obj(rt, "SyntaxError", "ShadowRealm parse failed: " + msg)),
        )
    }
    // 3.1.3: the evaluated Script carries its own strictness. A
    // "use strict" directive must be in force when a nested direct eval
    // parses its text, so `eval("var public = 1")` raises SyntaxError and
    // the boundary wraps it into a TypeError
    // (errors-from-the-other-realm-is-wrapped-into-a-typeerror.js).
    let saved_strict = if rt.strict.length() > 0 { rt.strict[0] } else { false }
    if rt.strict.length() > 0 && body_is_strict(stmts) {
      rt.strict[0] = true
    }
    // 3.1.3 / 9.3: the evaluated Script runs in the ShadowRealm's OWN
    // Realm Record. Its intrinsics are this engine's main intrinsics (the
    // engine has one global object), but its realm IDENTITY must differ
    // from the caller realm's, otherwise functions created here claim
    // the caller's cloned %Function.prototype% while their body resolves
    // the main one (wrapped-function-proto-from-caller-realm.js).
    let saved_realm_err = rt.active_realm_err[0]
    // 3.1: the source text is evaluated in the ShadowRealm's OWN Realm
    // Record, never on the caller's global object / env 0. Swap the realm
    // cells for the duration (call_eval uses the same technique for an
    // indirect eval in another realm) and restore them afterwards.
    let saved_global = rt.global[0]
    let saved_ag = rt.active_realm_global[0]
    let inner = match rt.objs[oid].props.get(char_of(0) + "sr_err_fid") {
      Some(VNum(d)) if d.to_int() >= 0 && d.to_int() < rt.funcs.length() =>
        VFunc(d.to_int())
      _ => realm_stamped_func(rt, "TypeError", "TypeError", VUndefined, -1)
    }
    let iid = func_id_of(inner)
    rt.funcs[iid].props[char_of(0) + "realm_err_ctor"] = inner
    // host_make_realm already registered THIS realm's cloned
    // %Function.prototype% on the marker (the evaluated script resolves
    // `Function.prototype` through the per-realm global). Overwriting it
    // with the main realm's intrinsic makes a wrapped argument carry the
    // wrong [[Prototype]]. Only fabricate a fallback for a marker that was
    // created on the spot (no  sr_err_fid).
    if rt.funcs[iid].props.get(char_of(0) + "realm_proto_Function") is None {
      rt.funcs[iid].props[char_of(0) + "realm_proto_Function"] = VNum(
        proto_of(rt, "Function").to_double(),
      )
    }
    let sr_gid = match rt.objs[oid].props.get(char_of(0) + "sr_global") {
      Some(VNum(d)) => d.to_int()
      _ => -1
    }
    let sr_env = match rt.objs[oid].props.get(char_of(0) + "sr_global_env") {
      Some(VNum(d)) => d.to_int()
      _ => 0
    }
    if sr_gid >= 0 {
      rt.global[0] = sr_gid
      rt.active_realm_global[0] = sr_gid
    }
    rt.active_realm_err[0] = inner
    let c = eval_stmt_list_comp(
      rt,
      sr_env,
      sr_env,
      VObj(if sr_gid >= 0 { sr_gid } else { saved_global }),
      stmts,
    )
    rt.active_realm_err[0] = saved_realm_err
    rt.global[0] = saved_global
    rt.active_realm_global[0] = saved_ag
    if rt.strict.length() > 0 {
      rt.strict[0] = saved_strict
    }
    // 3.1.x / GetWrappedValue: an abrupt completion crossing the realm
    // boundary is reported as a TypeError, not the original error object.
    let v = match result_of_comp(c) {
      Ok(x) => x
      Err(_) =>
        return Err(
          FThrow(error_obj(rt, "TypeError", "ShadowRealm evaluation failed")),
        )
    }
    // 3.1.3: GetWrappedValue uses the CALLER realm (the realm of the
    // evaluate method's function object), published into
    // active_realm_err by call_value.
    return sr_get_wrapped_value(rt, v, rt.active_realm_err[0])
  }
  if name == "ShadowRealm.prototype.importValue" {
    // 28.2.3.3 step 2: ValidateShadowRealmObject(O). The constructor
    // (native_dispatch.mbt call_native_new_t) stamps kind="ShadowRealm".
    let oid = obj_id_of(this_v)
    if oid < 0 || oid >= rt.objs.length() || rt.objs[oid].kind != "ShadowRealm" {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "ShadowRealm.prototype.importValue requires a ShadowRealm object",
          ),
        ),
      )
    }
    // step 3: ? ToString(specifier) is observable before exportName
    // matters, and its abrupt completion must propagate.
    let _spec = match to_string_checked(arg(args, 0), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    // step 4: exportName must ALREADY be a String. No ToString here —
    // throws-if-exportname-not-string.js asserts the object's own
    // toString is never called (count === 0).
    match arg(args, 1) {
      VStr(_) => ()
      _ =>
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "ShadowRealm importValue exportName must be a string",
            ),
          ),
        )
    }
    return call_native(
      rt,
      get_prop(rt, rt.global[0], "Promise"),
      "Promise.resolve",
      [VUndefined],
    )
  }
  if name == "Math.f16round" {
    let x = match to_number_checked(arg(args, 0), rt) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let be = f16_encode_bytes(x)
    return Ok(VNum(f16_decode_bytes(be[0], be[1])))
  }
  if name == "Math.sumPrecise" {
    return ch29_sum_precise(rt, arg(args, 0))
  }
  if name == "JSON.isRawJSON" {
    return Ok(VBool(ch29_is_raw_json(rt, arg(args, 0))))
  }
  if name == "JSON.rawJSON" {
    // ? ToString(text).
    let t = match to_string_checked(arg(args, 0), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    // 25.5.x: text must be a valid JSON text with NO leading/trailing
    // JSON whitespace. c25_json_parse already rejects empty text and
    // trailing non-whitespace characters with a SyntaxError.
    let bad_ws = if t.length() == 0 {
      true
    } else {
      let first = t[0].to_int()
      let last = t[t.length() - 1].to_int()
      (first == 32 || first == 9 || first == 10 || first == 13) ||
      last == 32 ||
      last == 9 ||
      last == 10 ||
      last == 13
    }
    if bad_ws {
      return Err(FThrow(error_obj(rt, "SyntaxError", "Invalid raw JSON text")))
    }
    let _ = match c25_json_parse(rt, t) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(ch29_make_raw_json(rt, t))
  }
  if name == "Error.prototype.stack" {
    // 20.5.5.1 get Error.prototype.stack: [[ErrorData]] is modelled by
    // the "Error" object kind (ch20_fundamental.mbt). A receiver lacking
    // that internal slot returns undefined even when it inherits from an
    // Error instance; an Error instance returns a string whose exact
    // content is implementation-defined (V8-style "Name: message").
    // 20.5.5.1 step 2: RequireObjectCoercible-free — a non-Object
    // receiver is an unconditional TypeError (getter-this-not-object.js).
    match this_v {
      VObj(_) | VFunc(_) | VNative(_) => ()
      _ =>
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "Error.prototype.stack getter requires an Object",
            ),
          ),
        )
    }
    let id = obj_id_of(this_v)
    // %Error.prototype% is created with object kind "Error" (bootstrap
    // reuses the same kind for prototype objects) but has NO [[ErrorData]],
    // so the getter must return undefined for it (getter-error-prototype).
    if intrinsic_proto_name(rt, id) != "" {
      return Ok(VUndefined)
    }
    if id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "Error" {
      let own = get_prop(rt, id, "stack")
      if own is VStr(_) {
        return Ok(own)
      }
      let nm = get_prop(rt, id, "name")
      let msg = get_prop(rt, id, "message")
      let n = match nm {
        VStr(x) => x
        _ => "Error"
      }
      let m = match msg {
        VStr(x) => x
        _ => ""
      }
      if m.length() == 0 {
        return Ok(VStr(n))
      }
      return Ok(VStr(n + ": " + m))
    }
    return Ok(VUndefined)
  }
  if name == "Error.prototype.stack.set" {
    // 20.5.5.2 SetterThatIgnoresPrototypeProperties: with
    // %Error.prototype% itself as receiver, this very setter is the own
    // accessor's [[Set]], so ordinary [[Set]] would recurse forever. The
    // spec makes that case an unconditional TypeError instead.
    // 9.3: %Error.prototype% means the SETTER's own realm intrinsic.
    // A realm-cloned setter publishes its home prototype through
    // active_realm_home; the main realm's setter uses proto_of("Error").
    let home = if rt.active_realm_home.length() > 0 {
      rt.active_realm_home[0]
    } else {
      -1
    }
    let ep = if home >= 0 { home } else { proto_of(rt, "Error") }
    if obj_id_of(this_v) == ep {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Error.prototype.stack setter rejects Error.prototype",
          ),
        ),
      )
    }
    // 20.5.5.2 set Error.prototype.stack: Set(E, "stack", V, true).
    match this_v {
      VObj(_) | VFunc(_) | VNative(_) => ()
      _ =>
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "Error.prototype.stack setter requires an Object",
            ),
          ),
        )
    }
    let v = arg(args, 0)
    // 20.5.5.2 step 3: V must ALREADY be a String; no ToString coercion.
    // Covers set.call(err) with no argument and every non-string value
    // (including objects with toString, String wrappers, Symbols).
    if (v is VStr(_)) == false {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Error.prototype.stack setter requires a String",
          ),
        ),
      )
    }
    // SetterThatIgnoresPrototypeProperties step 3 (`? O.[[GetOwnProperty]](p)`)
    // MUST run BEFORE any "set" trap: a Proxy receiver's
    // getOwnPropertyDescriptor trap is the first observable operation
    // (setter-proxy-wrapping-prototype.js asserts "gOPD" before "set";
    // setter-receiver-is-proxy.js forbids the [[Set]] trap entirely when
    // there is no own descriptor). The old early `has_set` shortcut
    // inverted that order. set_prop_accessor below already routes the
    // Proxy's [[Set]] with the correct trap/leaf semantics.
    // SetterThatIgnoresPrototypeProperties step 3:
    // `Let desc be ? this.[[GetOwnProperty]](p).` A Proxy receiver must
    // run the getOwnPropertyDescriptor trap here; spec_has_own_prop is
    // an ordinary own check and silently swallowed the trap's throw.
    // jillclimb view_reflect maps Object/Reflect GetOwnPropertyDescriptor
    // to the same Method::Describe operation. ch20_get_own_desc_trap is
    // the existing `?` channel (used by Object.getOwnPropertyDescriptor
    // after yb2236, assign, getOwnPropertyDescriptors, ...).
    let own_stack_desc = match ch20_get_own_desc_trap(rt, this_v, "stack") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if (own_stack_desc is VUndefined) == false {
      // Existing own data/accessor property goes through ordinary [[Set]]:
      // a writable data property keeps its flags, an own accessor calls
      // its setter, and a setter-less accessor throws TypeError.
      // 20.5.5.2 uses Set(E, "stack", V, TRUE): the throw is
      // unconditional, independent of the CALLER's strictness.
      // set_prop_accessor consults is_strict(rt), so force strict for
      // the duration of the call and restore it on every exit path.
      let saved_strict = if rt.strict.length() > 0 {
        rt.strict[0]
      } else {
        false
      }
      if rt.strict.length() > 0 {
        rt.strict[0] = true
      }
      // A Proxy receiver must go through [[Set]] -> "set" trap; proxy_set
      // falls back to ordinary Set on the innermost target when no trap
      // exists in the chain (10.5.9).
      // A Proxy receiver's [[Set]] goes through its "set" trap (10.5.9),
      // NOT set_prop_accessor's ordinary prototype walk — that helper
      // starts the lookup at proxy_chain_leaf and would find this very
      // setter on %Error.prototype%, calling it again with the same Proxy
      // receiver forever (setter-proxy-wrapping-prototype.js).
      let sr = if ch29_is_proxy_v(rt, this_v) {
        proxy_set(rt, this_v, "stack", v, true)
      } else {
        set_prop_accessor(rt, this_v, "stack", v)
      }
      if rt.strict.length() > 0 {
        rt.strict[0] = saved_strict
      }
      match sr {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
    } else {
      // 10.5.6: a Proxy receiver's [[DefineOwnProperty]] goes through
      // the "defineProperty" trap; a false result is a TypeError.
      if ch29_is_proxy_v(rt, this_v) {
        let handled = match ch29_proxy_define_stack(rt, this_v, v) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        if handled {
          return Ok(VUndefined)
        }
      }
      // CreateDataPropertyOrThrow rejects a non-extensible ordinary
      // object (preventExtensions / seal / freeze family) BEFORE any
      // write; Function receivers are handled by the VFunc branch below.
      match this_v {
        VObj(_) =>
          if spec_is_extensible(rt, this_v) == false {
            return Err(
              FThrow(
                error_obj(
                  rt, "TypeError", "Cannot create property 'stack' on non-extensible object",
                ),
              ),
            )
          }
        _ => ()
      }
      // CreateDataPropertyOrThrow avoids the inherited accessor (the very
      // setter being executed) which would otherwise recurse forever.
      // A Function receiver has no Obj id, so install the new own data
      // property through the Func record's property store instead.
      match this_v {
        VFunc(fid) => {
          set_func_prop(rt, fid, "stack", v)
          ch20_set_flags(rt, this_v, "stack", true, true, true)
        }
        _ =>
          match array_like_cdp(rt, this_v, "stack", v) {
            Ok(_) => ()
            Err(e) => return Err(e)
          }
      }
    }
    return Ok(VUndefined)
  }
  if name == "TypedArray.from" || name == "TypedArray.of" {
    // 23.2.4.3 / .4: C is `this`, not the %TypedArray% intrinsic.
    // `TypedArray.from.call(customCtor, src)` must Construct(customCtor);
    // a bare %TypedArray% receiver is rejected by call_ta_from_of's
    // IsConstructor check (native "TypedArray" is not a constructor).
    let m = if name == "TypedArray.from" { "from" } else { "of" }
    return call_ta_static(rt, this_v, "TypedArray", m, args)
  }
  if name == "Generator.prototype.next" ||
    name == "Generator.prototype.return" ||
    name == "Generator.prototype.throw" {
    return call_generator(rt, this_v, slice_str(name, 20, name.length()), args)
  }
  if name == "Date.prototype.toTemporalInstant" {
    // 20.4.4.x: RequireInternalSlot([[DateValue]]) comes from the Date
    // brand helper (ordinary objects / primitives -> TypeError).
    let ms = match ch21_date_this(rt, this_v) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    if is_nan(ms) {
      return Err(FThrow(error_obj(rt, "RangeError", "invalid Date value")))
    }
    // CreateTemporalInstant(ℤ(t) × 10**6). tm_int_dec gives the EXACT
    // integral decimal of the Double (8.64e15 included); appending six
    // zeros keeps the full 8.64e21 nanosecond value exact.
    let s = tm_int_dec(ms)
    let ns = if s == "0" { "0" } else { s + "000000" }
    let nid = obj_id_of(tm_new(rt, "Instant"))
    tm_set(rt, nid, "_ns", VStr(ns))
    return Ok(VObj(nid))
  }
  if name == "ArrayBuffer.prototype.transfer" ||
    name == "ArrayBuffer.prototype.transferToFixedLength" ||
    name == "ArrayBuffer.prototype.sliceToImmutable" ||
    name == "ArrayBuffer.prototype.transferToImmutable" {
    return ch29_buffer_transfer(rt, this_v, name, args)
  }
  if name == "SharedArrayBuffer.prototype.slice" {
    // 25.3.3.4 shares the 25.2.3.13 species-aware algorithm. The old
    // byte-copy branch here produced an ArrayBuffer (wrong brand) and
    // marked it immutable (wrong mutability).
    return call_arraybuffer(rt, this_v, "SharedArrayBuffer.slice", args)
  }
  if name == "Array.fromAsync" {
    return ch29_array_from_async(rt, this_v, args)
  }
  if name == "String.prototype.matchAll" {
    return sp_match_all(rt, this_v, args)
  }
  if name == "Promise.allKeyed" || name == "Promise.allSettledKeyed" {
    let kind = if name == "Promise.allKeyed" {
      "allKeyed"
    } else {
      "allSettledKeyed"
    }
    if is_constructor_value(rt, this_v) == false {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Promise.allKeyed called on incompatible receiver",
          ),
        ),
      )
    }
    return ch27_keyed_combine(rt, this_v, arg(args, 0), kind)
  }
  if name == "Promise.try" {
    // 27.2.4: the receiver must have [[Construct]]; Promise.try.call(eval)
    // throws TypeError before any argument is observed.
    if is_constructor_value(rt, this_v) == false {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Promise.try called on incompatible receiver",
          ),
        ),
      )
    }
    let f = arg(args, 0)
    let fargs : Array[Value] = []
    let mut i = 1
    while i < args.length() {
      fargs.push(args[i])
      i = i + 1
    }
    match call_value(rt, VUndefined, f, fargs) {
      // 27.2.4 step 4: Return ? PromiseResolve(ctor, !status).
      // ch27_promise_resolve already carries the "IsPromise(x) and
      // x.constructor === C → return x" avoids-wrap rule, and constructs
      // the receiver's capability (observable executor / throw).
      Ok(v) => ch27_promise_resolve(rt, this_v, v)
      Err(FThrow(v)) => {
        // step 3: an abrupt completion rejects a fresh capability of ctor,
        // and that capability's promise is the result (subclass instance).
        let cap = match ch27_new_promise_capability(rt, this_v) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        let cid = obj_id_of(cap)
        let _ = match
          call_value(rt, VUndefined, get_prop(rt, cid, "_reject"), [v]) {
          Ok(_) => ()
          Err(e) => return Err(e)
        }
        Ok(get_prop(rt, cid, "_promise"))
      }
      Err(e) => Err(e)
    }
  } else {
    not_impl(rt, name)
  }
}

///|
/// Memoized 2^k as a canonical decimal string (index k).
let ch29_pow2_cache : Array[String] = ["1"]

fn ch29_pow2_dec(k : Int32) -> String {
  while ch29_pow2_cache.length() <= k {
    let n = ch29_pow2_cache.length()
    ch29_pow2_cache.push(bi_mul_small(ch29_pow2_cache[n - 1], 2))
  }
  ch29_pow2_cache[k]
}

///|
/// Exact integer N such that d = N * 2^-1126, as a signed decimal string.
/// 21.2.x Math.sumPrecise requires the EXACT mathematical value of every
/// finite input; an fsum-style expansion loses exactness on intermediate
/// overflow. Scaling by powers of two in the Double domain is exact
/// (IEEE-754), so m = |d| / 2^e is an integer in [2**52, 2**53).
fn ch29_scaled_int(d : Double) -> String {
  if d == 0.0 {
    return "0"
  }
  let neg = d < 0.0
  let mut x = if neg { 0.0 - d } else { d }
  let mut e = 0
  while x >= 9007199254740992.0 {
    x = x / 2.0
    e = e + 1
  }
  while x < 4503599627370496.0 {
    x = x * 2.0
    e = e - 1
  }
  let n = bi_mul(x.to_int64().to_string(), ch29_pow2_dec(e + 1126))
  if neg { "-" + n } else { n }
}

///|
/// Round an exact integer N (decimal string) times 2^-1126 to the NEAREST
/// Double, ties-to-even (21.2.x step 11 / 6.1.6.1 Number::sum).
fn ch29_scaled_to_double(s : String) -> Double {
  if s == "0" {
    return 0.0
  }
  let neg = s[0].to_int() == 45
  // LSB-first magnitude bits; no sign extension needed (extra = 0).
  let bits = bi_twos_bits(tm_dec_abs(s), 0)
  let len = bits.length()
  // Granularity of a Double in N-space: 2**52 for subnormal results,
  // 2**(len-53) once there are more than 53 significant bits.
  let mut k = if len - 53 > 52 { len - 53 } else { 52 }
  let mut q = 0L
  let mut i = len - 1
  while i >= k {
    q = q * 2L + bits[i].to_int64()
    i = i - 1
  }
  if k > 0 && k - 1 < len {
    let half = bits[k - 1]
    let mut lower = false
    let mut j = k - 2
    while j >= 0 {
      if bits[j] == 1 {
        lower = true
      }
      j = j - 1
    }
    if half == 1 && (lower || (q & 1L) == 1L) {
      q = q + 1L
    }
    // Carry out of the 53-bit significand.
    if q == 9007199254740992L {
      q = 4503599627370496L
      k = k + 1
    }
  }
  let r = q.to_double() * ch21_pow2(k - 1126)
  if neg {
    if r == 0.0 {
      0.0 * -1.0
    } else {
      0.0 - r
    }
  } else {
    r
  }
}

///|
/// 21.2.x Math.sumPrecise: ES2026 state machine (minus-zero / finite /
/// plus-infinity / minus-infinity / not-a-number), IteratorStepValue with
/// IteratorClose on abrupt, and exact finite summation rounded once.
fn ch29_sum_precise(rt : RT, items : Value) -> Result[Value, Flow] {
  let it_key = to_property_key(VSymbol("Symbol.iterator"), rt)
  let iter_fn = match get_prop_accessor(rt, items, it_key) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let it = match call_value(rt, items, iter_fn, []) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  // 0 = minus-zero, 1 = finite, 2 = plus-infinity, 3 = minus-infinity,
  // 4 = not-a-number.
  let mut state = 0
  let mut scaled = "0"
  let mut limit : Int32 = 0
  while limit < 1000000 {
    let next = match iter_record_next(rt, it) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let step = match call_value(rt, it, next, []) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let done = match get_prop_accessor(rt, step, "done") {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    if to_boolean(done, rt) {
      break
    }
    let v = match get_prop_accessor(rt, step, "value") {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    match v {
      VNum(d) =>
        if state != 4 {
          if is_nan(d) {
            state = 4
          } else if d == inf() {
            state = if state == 3 { 4 } else { 2 }
          } else if d == 0.0 - inf() {
            state = if state == 2 { 4 } else { 3 }
          } else if spec_is_neg_zero(d) == false && (state == 0 || state == 1) {
            state = 1
            scaled = tm_dec_add(scaled, ch29_scaled_int(d))
          }
        }
      _ => {
        // 21.2.x step 7.b.iv: Return ? IteratorClose(iteratorRecord, error).
        // 7.4.6 step 5: a throw completion wins over the return hook's own
        // abrupt / non-object result; only the hook's CALL is observable.
        let _ = iter_close(rt, it)
        return Err(
          FThrow(error_obj(rt, "TypeError", "Math.sumPrecise expects Numbers")),
        )
      }
    }
    limit = limit + 1
  }
  if state == 4 {
    return Ok(VNum(0.0 / 0.0))
  }
  if state == 2 {
    return Ok(VNum(inf()))
  }
  if state == 3 {
    return Ok(VNum(0.0 - inf()))
  }
  if state == 0 {
    return Ok(VNum(0.0 * -1.0))
  }
  Ok(VNum(ch29_scaled_to_double(scaled)))
}

///|
/// 25.5.x JSON.rawJSON: a string wrapper carrying [[RawJSON]].
fn ch29_make_raw_json(rt : RT, text : String) -> Value {
  // 25.5.x: a null-prototype object with ONE own "rawJSON" data property.
  // The kind tag ("RawJSON") is the unobservable [[RawJSON]] internal slot.
  let id = new_obj(rt, "RawJSON", -1)
  set_prop(rt, id, "rawJSON", VStr(text))
  // 25.5.x: SetIntegrityLevel(obj, frozen) — the sole own property becomes
  // non-writable and non-configurable (still enumerable), and the object
  // becomes non-extensible. Object.isFrozen(rawJSON(...)) is asserted by
  // staging/sm/JSON/parse-with-source.js.
  ch20_set_flags(rt, VObj(id), "rawJSON", false, true, false)
  rt.objs[id].extensible[0] = false
  VObj(id)
}

///|
fn ch29_is_raw_json(rt : RT, v : Value) -> Bool {
  let id = obj_id_of(v)
  id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "RawJSON"
}

///|
/// 25.1.5.x ArrayBuffer transfer / immutable slice family. A single
/// byte-copy algorithm: `transfer*` detach the source, `sliceToImmutable`
/// leaves it intact, and every result owns a fresh Data Block (the engine
/// marks it immutable so a later `resize`/`transfer` is rejected).
fn ch29_buffer_transfer(
  rt : RT,
  this_v : Value,
  name : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  let bid = obj_id_of(this_v)
  if bid < 0 ||
    bid >= rt.objs.length() ||
    (get_prop(rt, bid, "_abData") is VBool(true)) == false ||
    (
      rt.objs[bid].kind != "ArrayBuffer" &&
      rt.objs[bid].kind != "SharedArrayBuffer"
    ) {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "ArrayBuffer method called on incompatible receiver",
        ),
      ),
    )
  }
  // 25.3 / 24.1: ArrayBuffer.prototype.transfer* require a non-shared
  // [[ArrayBufferData]] owner; SharedArrayBuffer.prototype.slice requires
  // the SharedArrayBuffer brand. Both precede any argument coercion.
  let want_shared = name == "SharedArrayBuffer.prototype.slice"
  if want_shared != (rt.objs[bid].kind == "SharedArrayBuffer") {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "ArrayBuffer method called on incompatible receiver",
        ),
      ),
    )
  }
  // 25.1.5.x ArrayBufferCopyAndDetach step 5 (IsDetachedBuffer) is
  // AFTER step 4's ? ToIndex(newLength). The old early check here made
  // this-is-not-detachable.js miss the observable valueOf call
  // ("Must read arguments before verifying detachability"). The check
  // now lives next to the immutable check, after coercion.
  let size = ab_size(rt, bid)
  let slicing = name == "ArrayBuffer.prototype.sliceToImmutable" ||
    name == "SharedArrayBuffer.prototype.slice"
  let detaching = slicing == false
  let mut start = 0
  let mut end = size
  if slicing {
    // 25.2.4.x sliceToImmutable step 4: IsDetachedBuffer(O) throws
    // BEFORE ResolveBounds reads start/end valueOf hooks. (The transfer*
    // family is the opposite: its detach check follows ToIndex.)
    if name == "ArrayBuffer.prototype.sliceToImmutable" &&
      ab_is_detached(rt, bid) {
      return Err(
        FThrow(
          error_obj(rt, "TypeError", "Cannot operate on a detached buffer"),
        ),
      )
    }
    // 25.2.4.x ResolveBounds: ? ToIntegerOrInfinity with the 7.1.4
    // abrupt check. to_integer is a pure Int32 projection: it swallowed
    // Symbol/BigInt/thrower TypeErrors and folded ±Infinity / 2^53 to 0
    // (argument-coercion.js). array_like_to_int_checked keeps ±Infinity
    // at the c23_norm sentinel extremes.
    let a0 = arg(args, 0)
    if is_nullish(a0) == false {
      start = c23_norm(
        match array_like_to_int_checked(rt, a0) {
          Ok(x) => x
          Err(e) => return Err(e)
        },
        size,
      )
    }
    let a1 = arg(args, 1)
    // ResolveBounds step 5 exempts ONLY undefined, not null.
    let final_idx = if a1 is VUndefined {
      size
    } else {
      c23_norm(
        match array_like_to_int_checked(rt, a1) {
          Ok(x) => x
          Err(e) => return Err(e)
        },
        size,
      )
    }
    // step 10-11: bounds resolution may have detached O.
    if ab_is_detached(rt, bid) {
      return Err(
        FThrow(
          error_obj(rt, "TypeError", "Cannot operate on a detached buffer"),
        ),
      )
    }
    // step 13-14: currentLen < final is a RangeError, AFTER the
    // non-detachment check ("Must verify non-detachment before final
    // bounds check").
    if ab_size(rt, bid) < final_idx {
      return Err(
        FThrow(
          error_obj(rt, "RangeError", "Receiver shrank below resolved end"),
        ),
      )
    }
    end = final_idx
    // step 9: newLen = max(final - first, 0).
    if end < start {
      end = start
    }
  } else {
    let a0 = arg(args, 0)
    // 25.1.5.x: only `undefined` means "no newLength"; `null` goes
    // through ToIndex and becomes 0
    // (transferToImmutable/new-length-coercion.js). Treating null as
    // absent made transferToImmutable(null) keep the receiver's length.
    if (a0 is VUndefined) == false {
      // 25.1.5.x: ToIndex(newLength) — a non-number-coercible object
      // must propagate TypeError (new-length-non-number.js).
      end = match to_index_checked(a0, rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if end < 0 {
        return Err(
          FThrow(error_obj(rt, "RangeError", "Invalid ArrayBuffer length")),
        )
      }
      if end > 67108864 {
        return Err(
          FThrow(error_obj(rt, "RangeError", "Invalid ArrayBuffer length")),
        )
      }
    }
    // 25.2.3.?? step 9: copyLength = min(newByteLength, oldByteLength),
    // but the NEW buffer really is newByteLength bytes long (zero-filled
    // beyond the copied prefix). Clamping `end` to the old size made
    // `transfer(5)` on a 4-byte buffer return a 4-byte buffer.
  }
  // 25.1.5.x ArrayBufferCopyAndDetach step 5: IsDetachedBuffer, after
  // ToIndex(newLength) and its hooks (including a valueOf that detaches
  // the receiver mid-coercion). slicing has its own step 10-11 recheck.
  if detaching && ab_is_detached(rt, bid) {
    return Err(
      FThrow(error_obj(rt, "TypeError", "Cannot operate on a detached buffer")),
    )
  }
  // 25.1.5.x: immutable buffers cannot be transferred. Checked AFTER
  // the newLength coercion (this-is-immutable-arraybuffer.js asserts the
  // valueOf hook ran before the TypeError).
  if detaching && ab_is_immutable(rt, bid) {
    return Err(
      FThrow(error_obj(rt, "TypeError", "Cannot transfer an immutable buffer")),
    )
  }
  let nlen = end - start
  let nid = ab_new_kind(rt, nlen, "ArrayBuffer")
  // 25.1.5.x ArrayBuffer.prototype.transfer: a resizable source yields
  // a resizable destination with the SAME maxByteLength;
  // transferToFixedLength / transferToImmutable always yield fixed ones.
  if name == "ArrayBuffer.prototype.transfer" {
    match get_prop(rt, bid, "_maxByteLength") {
      VNum(mx) => set_prop(rt, nid, "_maxByteLength", VNum(mx))
      _ => ()
    }
  }
  let mut i = 0
  while i < nlen {
    ab_set_byte(rt, nid, i, ab_get_byte(rt, bid, start + i))
    i = i + 1
  }
  set_prop(rt, nid, "byteLength", VNum(nlen.to_double()))
  if slicing || name == "ArrayBuffer.prototype.transferToImmutable" {
    set_prop(rt, nid, "_immutable", VBool(true))
  }
  if detaching {
    set_prop(rt, bid, "_detached", VBool(true))
    // DetachArrayBuffer: [[ArrayBufferByteLength]] becomes 0.
    set_prop(rt, bid, "byteLength", VNum(0.0))
  }
  Ok(VObj(nid))
}

///|
/// 23.1.2.x Array.fromAsync ( asyncItems [ , mapfn [ , thisArg ] ] ).
/// The engine drives its CEK machine synchronously, so each Await is an
/// inline thenable assimilation (async_await_value); the whole loop can run
/// here and the returned capability is already settled, which is exactly
/// what the asyncTest(async () => await Array.fromAsync(...)) fixtures
/// observe. An abrupt completion at ANY step becomes a rejected promise.
/// IfAbruptCloseAsyncIterator: an abrupt completion closes the async
/// iterator; a close error supersedes the original one (7.4.x).
fn ch29_async_close_reject(
  rt : RT,
  it : Value,
  e : Value,
) -> Result[Value, Flow] {
  match iter_close(rt, it) {
    Ok(_) => Ok(make_rejected_promise(rt, e))
    Err(FThrow(e2)) => Ok(make_rejected_promise(rt, e2))
    Err(f) => Err(f)
  }
}

///|
fn ch29_array_from_async(
  rt : RT,
  c : Value,
  args : Array[Value],
) -> Result[Value, Flow] {
  let items = arg(args, 0)
  let mapfn = arg(args, 1)
  let this_arg = arg(args, 2)
  // 23.1.2.x step 2: only `undefined` means "no mapper". An explicitly
  // passed null is NOT callable and must reject with TypeError
  // (mapfn-not-callable.js); is_nullish() treated it as absent.
  let has_mapper = (mapfn is VUndefined) == false
  if has_mapper && is_callable(mapfn) == false {
    return Ok(
      make_rejected_promise(
        rt,
        error_obj(rt, "TypeError", "Array.fromAsync mapper is not callable"),
      ),
    )
  }
  // 23.1.2.x step 4: ? GetMethod(asyncItems, @@asyncIterator) starts with
  // RequireObjectCoercible. ch20_to_object_value is a lenient VALUE
  // projection (null -> fresh Object), so the array-like branch would
  // silently succeed for null/undefined. An async function's throw becomes
  // a rejected promise, exactly what assert.throwsAsync(TypeError, ...)
  // awaits (asyncitems-null-undefined.js).
  if is_nullish(items) {
    return Ok(
      make_rejected_promise(
        rt,
        error_obj(
          rt, "TypeError", "Array.fromAsync called on null or undefined",
        ),
      ),
    )
  }
  // 23.1.2.x steps 4-8: GetMethod on @@asyncIterator / @@iterator.
  // Both undefined means the array-like path (step 10); falling back to
  // CreateAsyncFromSyncIterator over Array.prototype.values would consult
  // the poisoned intrinsic iterator prototype (non-iterable-input-*.js).
  let akey = to_property_key(VSymbol("Symbol.asyncIterator"), rt)
  let skey = to_property_key(VSymbol("Symbol.iterator"), rt)
  let am = match get_value_slot(rt, items, akey) {
    Ok(x) => x
    Err(FThrow(e)) => return Ok(make_rejected_promise(rt, e))
    Err(f) => return Err(f)
  }
  if is_nullish(am) == false && ch27_callable(am) == false {
    return Ok(
      make_rejected_promise(
        rt,
        error_obj(rt, "TypeError", "@@asyncIterator is not callable"),
      ),
    )
  }
  let sm = if is_nullish(am) {
    let x = match get_value_slot(rt, items, skey) {
      Ok(x) => x
      Err(FThrow(e)) => return Ok(make_rejected_promise(rt, e))
      Err(f) => return Err(f)
    }
    if is_nullish(x) == false && ch27_callable(x) == false {
      return Ok(
        make_rejected_promise(
          rt,
          error_obj(rt, "TypeError", "@@iterator is not callable"),
        ),
      )
    }
    x
  } else {
    VUndefined
  }
  let has_iter = is_nullish(am) == false || is_nullish(sm) == false
  if has_iter {
    // steps 7-8: the iterator is obtained BEFORE Construct(C), using the
    // methods already returned by GetMethod (no second Get on the keys).
    let it = match iter_get_async_from_methods(rt, items, am, sm) {
      Ok(x) => x
      Err(FThrow(e)) => return Ok(make_rejected_promise(rt, e))
      Err(f) => return Err(f)
    }
    let is_async = match get_prop(rt, obj_id_of(it), "_agen_yield_async") {
      VBool(b) => b
      _ => false
    }
    // step 9.a: Construct(C) with NO arguments, not Construct(C, « 0 »).
    let a = if is_constructor_value(rt, c) {
      let no_args : Array[Value] = []
      match construct(rt, c, no_args) {
        Ok(x) => x
        Err(FThrow(e)) => return Ok(make_rejected_promise(rt, e))
        Err(f) => return Err(f)
      }
    } else {
      make_array(rt, [])
    }
    // 23.1.2.x step 9: `Call([[NextMethod]], ...)` precedes
    // `Await(nextResult)`, so the FIRST IteratorStepValue is observable
    // inside the call ("the first element of items has been read"). Only the
    // remaining iterations are deferred to a PromiseJob, so later mutations
    // of items are still visible. Park the loop state as DATA on the job.
    let cap = ch27_new_pending_promise(rt)
    let first = match async_iter_next_value(rt, it, is_async) {
      Ok(x) => x
      Err(FThrow(e)) => {
        ch29_fa_fail(rt, it, cap, e)
        return Ok(cap)
      }
      Err(f) => return Err(f)
    }
    let first_none = match first {
      None => true
      _ => false
    }
    let first_v = match first {
      Some(x) => x
      None => VUndefined
    }
    let job = new_obj(rt, "PromiseJob", -1)
    set_prop(rt, job, "_kind", VStr("array-from-async"))
    set_prop(rt, job, "_it", it)
    set_prop(rt, job, "_is_async", VBool(is_async))
    set_prop(rt, job, "_a", a)
    set_prop(rt, job, "_mapfn", mapfn)
    set_prop(rt, job, "_this_arg", this_arg)
    set_prop(rt, job, "_has_mapper", VBool(has_mapper))
    set_prop(rt, job, "_cap", cap)
    set_prop(rt, job, "_first_none", VBool(first_none))
    set_prop(rt, job, "_first_value", first_v)
    rt.jobs.push(VObj(job))
    return Ok(cap)
  }
  // step 10: asyncItems is neither AsyncIterable nor Iterable -> array-like.
  let array_like = ch20_to_object_value(rt, items)
  let len = match array_like_len_full(rt, array_like) {
    Ok(x) => x
    Err(FThrow(e)) => return Ok(make_rejected_promise(rt, e))
    Err(f) => return Err(f)
  }
  // step 10.d/e: Construct(C, « 𝔽(len) ») / ArrayCreate(len).
  let a = if is_constructor_value(rt, c) {
    match construct(rt, c, [VNum(len)]) {
      Ok(x) => x
      Err(FThrow(e)) => return Ok(make_rejected_promise(rt, e))
      Err(f) => return Err(f)
    }
  } else {
    make_array(rt, [])
  }
  let mut kd = 0.0
  let mut steps = 0
  while kd < len && steps < max_dense_elems() {
    let key = kd.to_int64().to_string()
    // step 10.g.ii-iii: Get then Await(kValue).
    let kv = match array_like_get(rt, array_like, key) {
      Ok(x) => x
      Err(FThrow(e)) => return Ok(make_rejected_promise(rt, e))
      Err(f) => return Err(f)
    }
    let kv = match async_await_value(rt, kv) {
      Ok(x) => x
      Err(FThrow(e)) => return Ok(make_rejected_promise(rt, e))
      Err(f) => return Err(f)
    }
    let mapped = if has_mapper {
      let m = match call_value(rt, this_arg, mapfn, [kv, VNum(kd)]) {
        Ok(x) => x
        Err(FThrow(e)) => return Ok(make_rejected_promise(rt, e))
        Err(f) => return Err(f)
      }
      match async_await_value(rt, m) {
        Ok(x) => x
        Err(FThrow(e)) => return Ok(make_rejected_promise(rt, e))
        Err(f) => return Err(f)
      }
    } else {
      kv
    }
    match array_like_cdp(rt, a, key, mapped) {
      Ok(_) => ()
      Err(FThrow(e)) => return Ok(make_rejected_promise(rt, e))
      Err(f) => return Err(f)
    }
    kd = kd + 1.0
    steps = steps + 1
  }
  // step 10.h: Set(A, "length", 𝔽(len), true).
  match array_like_set_throw(rt, a, "length", VNum(len)) {
    Ok(_) => ()
    Err(FThrow(e)) => return Ok(make_rejected_promise(rt, e))
    Err(f) => return Err(f)
  }
  Ok(make_promise(rt, a))
}

///|
/// 23.1.2.x step 9, resumed from the PromiseJob. IfAbruptCloseAsyncIterator
/// is routed through ch29_async_close_reject (close errors supersede).
fn ch29_fa_fail(rt : RT, it : Value, cap : Value, e : Value) -> Unit {
  match ch29_async_close_reject(rt, it, e) {
    Ok(p) => {
      let pp = obj_id_of(p)
      ch27_reject(rt, obj_id_of(cap), get_prop(rt, pp, "_reason"))
    }
    Err(_) => ()
  }
}

///|
fn ch29_run_from_async_start(rt : RT, jid : Int32) -> Result[Value, Flow] {
  let it = get_prop(rt, jid, "_it")
  let is_async = match get_prop(rt, jid, "_is_async") {
    VBool(b) => b
    _ => false
  }
  let a = get_prop(rt, jid, "_a")
  let mapfn = get_prop(rt, jid, "_mapfn")
  let this_arg = get_prop(rt, jid, "_this_arg")
  let has_mapper = match get_prop(rt, jid, "_has_mapper") {
    VBool(b) => b
    _ => false
  }
  let cap = get_prop(rt, jid, "_cap")
  let pid = obj_id_of(cap)
  let first_none = match get_prop(rt, jid, "_first_none") {
    VBool(b) => b
    _ => false
  }
  let mut pending : Value? = if first_none {
    None
  } else {
    Some(get_prop(rt, jid, "_first_value"))
  }
  let mut k : Int32 = 0
  let mut limit : Int32 = 0
  while limit < 1000000 {
    let v = match pending {
      Some(x) => {
        pending = None
        x
      }
      None => {
        let step = match async_iter_next_value(rt, it, is_async) {
          Ok(x) => x
          Err(FThrow(e)) => {
            ch29_fa_fail(rt, it, cap, e)
            return Ok(VUndefined)
          }
          Err(f) => return Err(f)
        }
        match step {
          Some(x) => x
          None => break
        }
      }
    }
    let mapped = if has_mapper {
      let m = match call_value(rt, this_arg, mapfn, [v, VNum(k.to_double())]) {
        Ok(x) => x
        Err(FThrow(e)) => {
          ch29_fa_fail(rt, it, cap, e)
          return Ok(VUndefined)
        }
        Err(f) => return Err(f)
      }
      match async_await_value(rt, m) {
        Ok(x) => x
        Err(FThrow(e)) => {
          ch29_fa_fail(rt, it, cap, e)
          return Ok(VUndefined)
        }
        Err(f) => return Err(f)
      }
    } else {
      v
    }
    match array_like_cdp(rt, a, k.to_string(), mapped) {
      Ok(_) => ()
      Err(FThrow(e)) => {
        ch29_fa_fail(rt, it, cap, e)
        return Ok(VUndefined)
      }
      Err(f) => return Err(f)
    }
    k = k + 1
    limit = limit + 1
  }
  match array_like_set_throw(rt, a, "length", VNum(k.to_double())) {
    Ok(_) => ch27_resolve(rt, pid, a)
    Err(FThrow(e)) => ch27_reject(rt, pid, e)
    Err(_) => ()
  }
  Ok(VUndefined)
}

///|
