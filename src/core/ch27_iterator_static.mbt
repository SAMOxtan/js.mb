///|
/// ES2026 Iterator Helpers static layer (27.1.3 / 27.1.4 / 27.1.5).
///
/// `Iterator.concat`, `Iterator.zip`, `Iterator.zipKeyed` and
/// `Iterator.from` all return lazy iterator objects created from a
/// closure (sec-createiteratorfromclosure). Instead of a second execution
/// machine, this layer keeps the generator's observable state in hidden
/// slots of one `IteratorHelper`-shaped object:
///
///   _skind   "concat" | "zip" | "zipKeyed"
///   _phase   0 suspended-start, 1 executing, 2 suspended-yield, 3 completed
///   _iters   underlying iterator records (objects) owned by this helper
///   _plan    sealed construction-time plan (open methods / iters / keys)
///   _mode    "shortest" | "strict" | "longest"
///
/// `next` and `return` are own native methods, so every Get(O, "next")
/// on the helper finds them before %Iterator.prototype%.next. Underlying
/// iterators are stepped EXCLUSIVELY through `iter_step_value` and closed
/// through `iter_close`, which keeps 7.4.1 [[NextMethod]] caching and
/// 7.4.6 return-hook semantics in one place.

///|
/// Create the single helper object shape used by all four static methods.
/// The `_slot` arrays are ordinary arrays held in own properties; their
/// element storage is mutated in place, so no re-allocation per step.
fn st_new(rt : RT, skind : String) -> Value {
  // 27.1.2 / sec-createiteratorfromclosure: all iterator helpers share
  // one %IteratorHelperPrototype% object; next/return are inherited from
  // it (result-is-iterator-helper.js asserts identity with [].values()
  // .map(...).next), and @@toStringTag is "Iterator Helper".
  let id = new_obj(rt, "IteratorHelper", st_helper_proto(rt))
  set_prop(rt, id, "_skind", VStr(skind))
  set_prop(rt, id, "_phase", VNum(0.0))
  set_prop(rt, id, "_iters", make_array(rt, []))
  set_prop(rt, id, "_plan", make_array(rt, []))
  set_prop(rt, id, "_open", make_array(rt, []))
  set_prop(rt, id, "_pad", make_array(rt, []))
  set_prop(rt, id, "_keys", make_array(rt, []))
  set_prop(rt, id, "_cur", VNum(0.0))
  set_prop(rt, id, "_active", VNum(-1.0))
  set_prop(rt, id, "_mode", VStr("shortest"))
  // %IteratorHelperPrototype%.next / .return are generator resumes. The
  // reentrancy TypeError and the phase transitions live in static_next /
  // static_return; the dispatch layer only routes here.
  VObj(id)
}

///|
/// The Realm-scoped %IteratorHelperPrototype% (one object per Realm).
/// Its [[Prototype]] is %Iterator.prototype%, so helper methods inherited
/// from %Iterator.prototype% remain reachable.
fn st_helper_proto(rt : RT) -> Int32 {
  let name = "IteratorHelper"
  let p = proto_of(rt, name)
  if p >= 0 {
    return p
  }
  let hp = new_obj(rt, name, proto_of(rt, "Iterator"))
  set_proto(rt, name, hp)
  set_prop(rt, hp, "next", VNative("IteratorStatic.next"))
  set_prop(rt, hp, "return", VNative("IteratorStatic.return"))
  set_prop(
    rt,
    hp,
    to_property_key(VSymbol("Symbol.toStringTag"), rt),
    VStr("Iterator Helper"),
  )
  hp
}

///|
/// 27.1.3.1 %WrapForValidIteratorPrototype%: one intrinsic object per
/// Realm, with [[Prototype]] = %Iterator.prototype% and own `next` /
/// `return` methods. It deliberately has NO own @@toStringTag (the
/// "Iterator" tag is inherited), and is shared by every wrapper created
/// by Iterator.from, including SubIterator.from.
fn st_wrap_proto(rt : RT) -> Int32 {
  let name = "WrapForValidIterator"
  let p = proto_of(rt, name)
  if p >= 0 {
    return p
  }
  let wp = new_obj(rt, name, proto_of(rt, "Iterator"))
  set_proto(rt, name, wp)
  set_prop(rt, wp, "next", VNative("IteratorWrap.next"))
  set_prop(rt, wp, "return", VNative("IteratorWrap.return"))
  wp
}

///|
fn st_oid(it : Value) -> Int32 {
  obj_id_of(it)
}

///|
fn st_phase(rt : RT, it : Value) -> Int32 {
  to_integer(get_prop(rt, st_oid(it), "_phase"), rt)
}

///|
fn st_set_phase(rt : RT, it : Value, p : Int32) -> Unit {
  set_prop(rt, st_oid(it), "_phase", VNum(p.to_double()))
}

///|
fn st_kind(rt : RT, it : Value) -> String {
  match get_prop(rt, st_oid(it), "_skind") {
    VStr(s) => s
    _ => ""
  }
}

///|
fn st_mode(rt : RT, it : Value) -> String {
  match get_prop(rt, st_oid(it), "_mode") {
    VStr(s) => s
    _ => "shortest"
  }
}

///|
fn st_arr(rt : RT, it : Value, key : String) -> Array[Value] {
  array_elems(rt, get_prop(rt, st_oid(it), key))
}

///|
fn st_num(rt : RT, it : Value, key : String) -> Int32 {
  to_integer(get_prop(rt, st_oid(it), key), rt)
}

///|
fn st_set_num(rt : RT, it : Value, key : String, n : Int32) -> Unit {
  set_prop(rt, st_oid(it), key, VNum(n.to_double()))
}

///|
fn st_type_error(rt : RT, msg : String) -> Result[Value, Flow] {
  Err(FThrow(error_obj(rt, "TypeError", msg)))
}

///|
/// 7.4.6 IteratorClose over a list of records, in REVERSE order, with
/// abrupt completions accumulated exactly as IteratorCloseAll specifies:
/// a later close error replaces the pending completion, and an earlier
/// pending throw does not stop the remaining closes.
fn st_close_all(
  rt : RT,
  iters : Array[Value],
  open : Array[Bool],
) -> Result[Unit, Flow] {
  let mut pending : Flow? = None
  let mut i = iters.length() - 1
  while i >= 0 {
    if i < open.length() && open[i] {
      match iter_close(rt, iters[i]) {
        Ok(_) => ()
        // IteratorCloseAll passes the accumulated completion into the
        // next IteratorClose, so a LATER close error is suppressed once
        // one has already been recorded (reverse order = first observed).
        Err(e) => if pending is None { pending = Some(e) }
      }
    }
    i = i - 1
  }
  match pending {
    None => Ok(())
    Some(e) => Err(e)
  }
}

///|
/// Read the open-flags slot as booleans.
fn st_open(rt : RT, it : Value) -> Array[Bool] {
  let arr = st_arr(rt, it, "_open")
  let out : Array[Bool] = []
  let mut i = 0
  while i < arr.length() {
    out.push(to_boolean(arr[i], rt))
    i = i + 1
  }
  out
}

///|
fn st_write_open(rt : RT, it : Value, flags : Array[Bool]) -> Unit {
  let arr = st_arr(rt, it, "_open")
  // `arr` is the live element storage of the slot array.
  let mut i = 0
  while i < flags.length() {
    if i < arr.length() {
      arr[i] = VBool(flags[i])
    } else {
      arr.push(VBool(flags[i]))
    }
    i = i + 1
  }
}

///|
/// 7.3.11 GetMethod via the ordinary [[Get]] path.
fn st_get_method(rt : RT, v : Value, key : String) -> Result[Value, Flow] {
  let m = match get_prop_accessor(rt, v, key) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if is_undef_or_null(m) {
    return Ok(VUndefined)
  }
  if ch27_callable(m) == false {
    return st_type_error(rt, key + " is not callable")
  }
  Ok(m)
}

///|
/// 7.4.1 GetIteratorDirect for an object already known to be an iterator:
/// capture [[NextMethod]] exactly once through the 10.1.8 [[Get]] path.
fn st_direct(rt : RT, it : Value) -> Result[Value, Flow] {
  match iter_record_next(rt, it) {
    Ok(_) => Ok(it)
    Err(e) => Err(e)
  }
}

///|
/// GetIteratorFlattenable with the `reject-primitives` hint used by
/// Iterator.zip: string primitives are NOT iterated by code point here.
fn st_flatten(
  rt : RT,
  v : Value,
  reject_primitives : Bool,
) -> Result[Value, Flow] {
  // GetMethod on a String PRIMITIVE boxes for the lookup but calls an
  // inherited accessor getter with the primitive as `this`
  // (iterable-primitives.js asserts `typeof this === "string"`).
  if v is VStr(s) {
    if reject_primitives {
      return st_type_error(rt, "zip does not accept string primitives")
    }
    let m = match st_string_iterator_method(rt, s) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let r = match call_value(rt, v, m, []) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if iter_is_object(r) == false {
      return st_type_error(rt, "@@iterator did not return an object")
    }
    return st_direct(rt, r)
  }
  if iter_is_object(v) == false {
    return st_type_error(rt, "value is not an object")
  }
  let m = match st_get_method(rt, v, ch20_iterator_key(rt)) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if m is VUndefined {
    // A boxed String exotic object iterates by CODE POINT when the
    // realm's String.prototype[@@iterator] has been removed.
    let oid = obj_id_of(v)
    if reject_primitives == false &&
      oid >= 0 &&
      rt.objs[oid].kind == "String" &&
      rt.objs[oid].elems.length() > 0 {
      match rt.objs[oid].elems[0] {
        VStr(s) => {
          let it = iter_string_code_points(rt, s)
          return st_direct(rt, it)
        }
        _ => ()
      }
    }
    return st_direct(rt, v)
  }
  let r = match call_value(rt, v, m, []) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if iter_is_object(r) == false {
    return st_type_error(rt, "@@iterator did not return an object")
  }
  st_direct(rt, r)
}

///|
/// 7.3.11 GetMethod on %String.prototype% with a primitive receiver.
fn st_string_iterator_method(rt : RT, s : String) -> Result[Value, Flow] {
  let sp = proto_of(rt, "String")
  let key = ch20_iterator_key(rt)
  let mut m = VUndefined
  if sp >= 0 && sp < rt.objs.length() {
    if rt.objs[sp].getters.contains(key) {
      let g = rt.objs[sp].getters[key]
      if g >= 0 {
        let r = match call_value(rt, VStr(s), VFunc(g), []) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        m = r
      }
    } else if rt.objs[sp].props.contains(key) {
      m = rt.objs[sp].props[key]
    }
  }
  if is_undef_or_null(m) {
    m = VNative("String.prototype.@@iterator")
  }
  if ch27_callable(m) == false {
    return st_type_error(rt, "String.prototype[@@iterator] is not callable")
  }
  Ok(m)
}

// ---------------------------------------------------------------------------
// Iterator.concat (sec-iterator.concat).

///|
/// Construction: validate the argument list and seal
/// Record{[[OpenMethod]], [[Iterable]]} pairs. No @@iterator method is
/// called and no iterator is opened at this point.
fn st_concat(rt : RT, args : Array[Value]) -> Result[Value, Flow] {
  let methods : Array[Value] = []
  let iters : Array[Value] = []
  let mut i = 0
  while i < args.length() {
    let a = args[i]
    if iter_is_object(a) == false {
      return st_type_error(rt, "Iterator.concat argument is not an object")
    }
    let m = match st_get_method(rt, a, ch20_iterator_key(rt)) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if m is VUndefined {
      return st_type_error(rt, "Iterator.concat argument is not iterable")
    }
    methods.push(m)
    iters.push(a)
    i = i + 1
  }
  let h = st_new(rt, "concat")
  let plan_methods = st_arr(rt, h, "_plan")
  let plan_iters = make_array(rt, iters)
  set_prop(rt, st_oid(h), "_plan_iters", plan_iters)
  let mut j = 0
  while j < methods.length() {
    plan_methods.push(methods[j])
    j = j + 1
  }
  Ok(h)
}

///|
/// Resume the concat closure for exactly one Yield. `_active` is the index
/// of the currently alive inner iterator (-1 when none is alive); `_cur`
/// is the index of the next iterable to open.
fn st_concat_step(rt : RT, it : Value) -> Result[Value, Flow] {
  let methods = st_arr(rt, it, "_plan")
  let iters = array_elems(rt, get_prop(rt, st_oid(it), "_plan_iters"))
  let active = st_arr(rt, it, "_iters")
  let mut cur = st_num(rt, it, "_cur")
  let mut alive = st_num(rt, it, "_active")
  let mut steps = 0
  while steps < 100000 {
    steps = steps + 1
    if alive < 0 {
      if cur >= methods.length() {
        st_set_phase(rt, it, 3)
        return Ok(helper_result(rt, VUndefined, true))
      }
      let r = match call_value(rt, iters[cur], methods[cur], []) {
        Ok(x) => x
        Err(e) => {
          st_set_phase(rt, it, 3)
          return Err(e)
        }
      }
      if iter_is_object(r) == false {
        st_set_phase(rt, it, 3)
        return st_type_error(rt, "@@iterator did not return an object")
      }
      match st_direct(rt, r) {
        Ok(_) => ()
        Err(e) => {
          st_set_phase(rt, it, 3)
          return Err(e)
        }
      }
      active.push(r)
      alive = cur
      st_set_num(rt, it, "_active", alive)
    }
    let inner = active[0]
    match iter_step_value(rt, inner) {
      Ok(Some(v)) => {
        st_set_phase(rt, it, 2)
        return Ok(helper_result(rt, v, false))
      }
      Ok(None) => {
        // innerAlive = false; the iterator has completed, so a later
        // return() must NOT forward to its `return` hook.
        active.clear()
        alive = -1
        st_set_num(rt, it, "_active", -1)
        cur = cur + 1
        st_set_num(rt, it, "_cur", cur)
      }
      Err(e) => {
        // An abrupt completion from the generator body completes it and
        // is NOT a Yield abrupt: IteratorClose must not run here.
        st_set_phase(rt, it, 3)
        return Err(e)
      }
    }
  }
  st_set_phase(rt, it, 3)
  st_type_error(rt, "Iterator.concat exceeded step bound")
}

// ---------------------------------------------------------------------------
// Iterator.zip / Iterator.zipKeyed (sec-iterator.zip / sec-iterator.zipkeyed).

///|
/// GetOptionsObject: undefined / null behave as an empty object; every
/// other non-object is a TypeError.
fn st_options(rt : RT, v : Value) -> Result[Value, Flow] {
  if v is VUndefined {
    return Ok(VUndefined)
  }
  if iter_is_object(v) == false {
    return st_type_error(rt, "options is not an object")
  }
  Ok(v)
}

///|
/// Snapshot enumerable own keys, then Get each in order, dropping keys
/// whose value is undefined. Keys stay in [[OwnPropertyKeys]] order
/// (including symbol keys in their "Symbol(desc)" encoding).
/// sec-iterator.zipkeyed: enumerate the iterables object's own enumerable
/// string keys and open EACH underlying iterator immediately, in key order.
/// The spec's observable order is [[OwnPropertyKeys]] then, per key,
/// [[GetOwnProperty]] -> [[Get]] -> GetIteratorFlattenable (which reads
/// @@iterator / next). Collecting all the values first and flattening them
/// in a second pass put every [[Get]] before every iterator read
/// (zipKeyed/iterables-iteration.js). The already-opened iterators are
/// appended to the caller's live slots so IfAbruptCloseIterators can close
/// them in reverse when one of the later steps throws.
fn st_zip_keyed_values(
  rt : RT,
  iterables : Value,
  keys : Array[Value],
  iters : Array[Value],
  openf : Array[Value],
) -> Result[Unit, Flow] {
  let ks = ch20_own_keys(rt, iterables)
  let mut i = 0
  while i < ks.length() {
    // 10.5.4.4 [[GetOwnProperty]]: for a Proxy receiver the
    // getOwnPropertyDescriptor trap decides enumerability, and its abrupt
    // completion must propagate (iterables-iteration-get-own-property-
    // abrupt-completion.js). Ordinary receivers use the attribute record.
    let enumerated = match
      proxy_should_copy_key(rt, obj_id_of(iterables), ks[i]) {
      Ok(b) => b && ch20_is_enumerable(rt, iterables, ks[i])
      Err(e) => return Err(e)
    }
    if enumerated {
      let v = match get_prop_accessor(rt, iterables, ks[i]) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if (v is VUndefined) == false {
        let it = match st_flatten(rt, v, true) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        keys.push(VStr(ks[i]))
        iters.push(it)
        openf.push(VBool(true))
      }
    }
    i = i + 1
  }
  Ok(())
}

///|
/// Padding values for mode "longest": if the option is an iterator-like
/// object, expand it into a list; otherwise Get(padding, key) is done in
/// key order by the callers that have keys.
fn st_padding_list(
  rt : RT,
  v : Value,
  count : Int32,
) -> Result[Array[Value], Flow] {
  let out : Array[Value] = []
  // A padding object that is itself iterable is consumed once, up to
  // `count` values; padding objects in zipKeyed are read by key instead.
  if iter_is_object(v) {
    let m = match st_get_method(rt, v, ch20_iterator_key(rt)) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if (m is VUndefined) == false {
      let r = match call_value(rt, v, m, []) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if iter_is_object(r) == false {
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "padding @@iterator did not return an object",
            ),
          ),
        )
      }
      match st_direct(rt, r) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
      let mut exhausted = false
      let mut i = 0
      while i < count {
        match iter_step_value(rt, r) {
          Ok(Some(x)) => out.push(x)
          // sec-iterator.zip step 14: a `done` result IS the extra step
          // that verifies exhaustion. The padding iterator is already
          // exhausted, so IteratorClose must NOT run (padding-iteration.js
          // expects exactly min(count, available)+1 "call next" entries
          // and no "return" read).
          Ok(None) => {
            exhausted = true
            i = count
          }
          // IfAbruptCloseIterators closes the ALREADY OPENED source
          // iterators (handled by the caller), never the padding one:
          // its `return` must stay unobserved.
          Err(e) => return Err(e)
        }
        i = i + 1
      }
      if exhausted == false {
        // Padding iterator still has values: close it now. Its `return`
        // hook throwing is an abrupt completion of Iterator.zip itself
        // (padding-iteration-iterator-close-abrupt-completion.js).
        match iter_close(rt, r) {
          Ok(_) => ()
          Err(e) => return Err(e)
        }
      }
      return Ok(out)
    }
    // 27.1.x: a non-undefined padding option must be an ITERABLE object.
    return Err(FThrow(error_obj(rt, "TypeError", "padding is not iterable")))
  }
  let mut j = 0
  while j < count {
    out.push(VUndefined)
    j = j + 1
  }
  Ok(out)
}

///|
/// Shared construction for zip / zipKeyed. All observable Get / call
/// steps happen here; only stepping the underlying iterators is lazy.
fn st_zip(rt : RT, keyed : Bool, args : Array[Value]) -> Result[Value, Flow] {
  let iterables = arg(args, 0)
  // sec-iterator.zip step 1 / sec-iterator.zipkeyed step 1: the
  // iterables argument is type-checked BEFORE options are read.
  // iterables-primitive.js supplies a `mode` getter that throws a
  // Test262Error to detect the opposite order.
  if iter_is_object(iterables) == false {
    return st_type_error(rt, "iterables is not an object")
  }
  let opts = match st_options(rt, arg(args, 1)) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let mut mode = "shortest"
  if (opts is VUndefined) == false {
    let mv = match get_prop_accessor(rt, opts, "mode") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if (mv is VUndefined) == false {
      // 27.1.3.x GetOptions: mode must be a String primitive (or
      // undefined). A String wrapper or any object is a TypeError
      // WITHOUT ToString — toString/valueOf/@@toPrimitive must not run.
      match mv {
        VStr(t) => mode = t
        _ => return st_type_error(rt, "invalid zip mode")
      }
    }
  }
  if mode != "shortest" && mode != "strict" && mode != "longest" {
    return st_type_error(rt, "invalid zip mode")
  }
  let mut padding : Value = VUndefined
  if mode == "longest" && (opts is VUndefined) == false {
    padding = match get_prop_accessor(rt, opts, "padding") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if (padding is VUndefined) == false && iter_is_object(padding) == false {
      return st_type_error(rt, "padding is not an object")
    }
  }
  let h = st_new(rt, if keyed { "zipKeyed" } else { "zip" })
  set_prop(rt, st_oid(h), "_mode", VStr(mode))
  let iters = st_arr(rt, h, "_iters")
  let openf = st_arr(rt, h, "_open")
  let pad = st_arr(rt, h, "_pad")
  let keys = st_arr(rt, h, "_keys")
  let mut input_iter : Value = VUndefined
  // Open the underlying iterators in spec order. An abrupt completion
  // must close the already opened ones (IfAbruptCloseIterators).
  // The SOURCE iterables iterator is closed only when the abrupt came
  // from GetIteratorFlattenable on a value it had just yielded — an
  // abrupt IteratorStepValue on the source itself leaves it unclosed
  // (iterables-iteration-iterator-step-value-abrupt-completion.js).
  let mut close_input_on_failure = false
  let mut failure : Flow? = None
  if keyed {
    match st_zip_keyed_values(rt, iterables, keys, iters, openf) {
      Ok(_) => ()
      Err(e) => failure = Some(e)
    }
  } else {
    match iter_get(rt, iterables) {
      Ok(x) => input_iter = x
      Err(e) => failure = Some(e)
    }
    if failure is None {
      let mut loop_guard = 0
      while loop_guard < 100000 {
        loop_guard = loop_guard + 1
        match iter_step_value(rt, input_iter) {
          Ok(Some(v)) =>
            match st_flatten(rt, v, true) {
              Ok(x) => {
                iters.push(x)
                openf.push(VBool(true))
              }
              Err(e) => {
                failure = Some(e)
                close_input_on_failure = true
                loop_guard = 100000
              }
            }
          Ok(None) => loop_guard = 100000
          Err(e) => {
            failure = Some(e)
            loop_guard = 100000
          }
        }
      }
    }
  }
  match failure {
    Some(e) => {
      // 27.1.x IfAbruptCloseIterators closes the ALREADY-OPENED underlying
      // iterators first (reverse order), THEN IteratorClose on the source
      // iterables iterator. Appending input_iter to the same list reversed
      // that order (iterables-iteration-get-iterator-flattenable-abrupt-
      // completion.js expects "close second", "close first", "close
      // iterables iterator"). Both close-hook errors are suppressed by
      // the pending throw completion, so the original error wins.
      let flags : Array[Bool] = []
      let mut i = 0
      while i < iters.length() {
        flags.push(true)
        i = i + 1
      }
      let _ = st_close_all(rt, iters, flags)
      if close_input_on_failure && (input_iter is VUndefined) == false {
        let _ = iter_close(rt, input_iter)
      }
      return Err(e)
    }
    None => ()
  }
  // Padding for longest: zipKeyed reads Get(padding, key) in key order;
  // zip treats a padding iterable as a list, otherwise fills undefined.
  if mode == "longest" {
    let n = iters.length()
    if keyed && (padding is VUndefined) == false {
      let mut i = 0
      while i < n {
        let k = match keys[i] {
          VStr(s) => s
          _ => ""
        }
        let v = match get_prop_accessor(rt, padding, k) {
          Ok(x) => x
          Err(e) => {
            let flags : Array[Bool] = []
            let mut j = 0
            while j < iters.length() {
              flags.push(true)
              j = j + 1
            }
            let _ = st_close_all(rt, iters, flags)
            return Err(e)
          }
        }
        pad.push(v)
        i = i + 1
      }
    } else if (padding is VUndefined) == false {
      let list = match st_padding_list(rt, padding, n) {
        Ok(x) => x
        Err(e) => {
          // IfAbruptCloseIterators: close the source iterators opened
          // before the padding iteration failed, keeping the ORIGINAL
          // error (their `return` hooks' errors are ignored).
          let flags : Array[Bool] = []
          let mut j = 0
          while j < iters.length() {
            flags.push(true)
            j = j + 1
          }
          let _ = st_close_all(rt, iters, flags)
          return Err(e)
        }
      }
      let mut i = 0
      while i < n {
        pad.push(if i < list.length() { list[i] } else { VUndefined })
        i = i + 1
      }
    } else {
      let mut i = 0
      while i < n {
        pad.push(VUndefined)
        i = i + 1
      }
    }
  }
  Ok(h)
}

///|
/// 27.1.x IteratorZip closure: step every still-open iterator in order
/// and produce one fresh result object. Abrupt completions and the
/// shortest / strict / longest branch rules are handled here.
fn st_zip_step(rt : RT, it : Value) -> Result[Value, Flow] {
  let iters = st_arr(rt, it, "_iters")
  let flags = st_open(rt, it)
  let pad = st_arr(rt, it, "_pad")
  let keys = st_arr(rt, it, "_keys")
  let mode = st_mode(rt, it)
  let n = iters.length()
  if n == 0 {
    st_set_phase(rt, it, 3)
    return Ok(helper_result(rt, VUndefined, true))
  }
  let results : Array[Value] = []
  let mut i = 0
  while i < n {
    if flags[i] == false {
      results.push(if i < pad.length() { pad[i] } else { VUndefined })
      i = i + 1
      continue
    }
    match iter_step_value(rt, iters[i]) {
      Ok(Some(v)) => results.push(v)
      Ok(None) => {
        flags[i] = false
        st_write_open(rt, it, flags)
        if mode == "shortest" {
          st_set_phase(rt, it, 3)
          match st_close_all(rt, iters, flags) {
            Ok(_) => ()
            Err(cf) => return Err(cf)
          }
          return Ok(helper_result(rt, VUndefined, true))
        }
        if mode == "strict" {
          st_set_phase(rt, it, 3)
          if i == 0 {
            // Verify the remaining iterators are ALSO done, using
            // IteratorStep (not StepValue) so the result object is seen.
            let mut k = 1
            let mut bad = false
            let mut pending_step : Flow? = None
            while k < n {
              if flags[k] {
                match iter_step(rt, iters[k]) {
                  Ok(Some(_)) => {
                    bad = true
                    k = n
                  }
                  Ok(None) => {
                    // The verified-done iterator is CLOSED (no return
                    // hook) and must not be closed again below.
                    flags[k] = false
                  }
                  Err(e) => {
                    // IfAbruptCloseIterators: an abrupt IteratorStep is
                    // the ORIGINAL completion. The iterator whose next()
                    // threw is NOT closed again; close the OTHER still-open
                    // iterators in reverse with a throw completion (their
                    // own close errors are suppressed) and propagate it,
                    // NOT "iterators have different lengths"
                    // (iterator-zip-iteration-strict-iterator-step-
                    // abrupt-completion.js expects no
                    // "unexpected call second return").
                    flags[k] = false
                    bad = true
                    pending_step = Some(e)
                    k = n
                  }
                }
              }
              k = k + 1
            }
            st_write_open(rt, it, flags)
            // 27.1.x strict mode: when all underlying iterators agree on
            // exhaustion the generators are simply done — IteratorCloseAll
            // is NOT called (strict-checks-remaining-done.js asserts no
            // return hook runs). Only a length mismatch closes the rest.
            if bad {
              let _ = st_close_all(rt, iters, flags)
              match pending_step {
                Some(e) => return Err(e)
                None => ()
              }
              return st_type_error(rt, "iterators have different lengths")
            }
            return Ok(helper_result(rt, VUndefined, true))
          }
          // IteratorCloseAll is called with a THROW completion, so a
          // close-hook error is suppressed and the original TypeError
          // is returned.
          let _ = st_close_all(rt, iters, flags)
          return st_type_error(rt, "iterators have different lengths")
        }
        results.push(if i < pad.length() { pad[i] } else { VUndefined })
      }
      Err(e) => {
        flags[i] = false
        st_write_open(rt, it, flags)
        st_set_phase(rt, it, 3)
        let _ = st_close_all(rt, iters, flags)
        return Err(e)
      }
    }
    i = i + 1
  }
  // sec-iterator.zip / IteratorZip: if this round exhausted the LAST
  // open underlying iterator, the closure returns
  // ReturnCompletion(undefined) instead of yielding one more padding row.
  let mut any_open = false
  let mut q = 0
  while q < flags.length() {
    if flags[q] {
      any_open = true
    }
    q = q + 1
  }
  if any_open == false {
    st_set_phase(rt, it, 3)
    return Ok(helper_result(rt, VUndefined, true))
  }
  // finishResults: a fresh Array for zip, a null-prototype object for
  // zipKeyed whose properties are written in key order.
  let value = if st_kind(rt, it) == "zipKeyed" {
    let oid = new_obj(rt, "Object", -1)
    let mut j = 0
    while j < results.length() && j < keys.length() {
      let k = match keys[j] {
        VStr(s) => s
        _ => ""
      }
      set_prop(rt, oid, k, results[j])
      j = j + 1
    }
    VObj(oid)
  } else {
    make_array(rt, results)
  }
  st_set_phase(rt, it, 2)
  Ok(helper_result(rt, value, false))
}

// ---------------------------------------------------------------------------
// Iterator.from: GetIteratorFlattenable + %WrapForValidIteratorPrototype%.

///|
/// OrdinaryHasInstance(%Iterator%, O): walk O's prototype chain looking
/// for the intrinsic %Iterator.prototype% object.
fn st_has_iterator_proto(rt : RT, v : Value) -> Bool {
  // 9.3: OrdinaryHasInstance(%Iterator%, ...) consults the intrinsic of
  // the REALM THAT OWNS THE METHOD. active_realm_proto returns -1 for the
  // main realm, so main-realm Iterator.from is unchanged.
  let rp = active_realm_proto(rt, "Iterator")
  let ip = if rp >= 0 { rp } else { proto_of(rt, "Iterator") }
  if ip < 0 {
    return false
  }
  let mut cur = obj_id_of(v)
  let mut hops = 0
  while cur >= 0 && cur < rt.objs.length() && hops < 64 {
    if cur == ip {
      return true
    }
    cur = rt.objs[cur].proto[0]
    hops = hops + 1
  }
  false
}

///|
/// sec-iterator.from. Returns an object whose `next` reads the captured
/// [[NextMethod]] of the underlying iterator and whose `return` forwards
/// the underlying `return` result verbatim (no CreateIterResultObject).
fn st_from(rt : RT, v : Value) -> Result[Value, Flow] {
  let iter = match st_flatten(rt, v, false) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // OrdinaryHasInstance(%Iterator%, record.[[Iterator]]): a generator
  // object or an Iterator subclass instance is returned verbatim.
  if st_has_iterator_proto(rt, iter) {
    return Ok(iter)
  }
  // OrdinaryObjectCreate(%WrapForValidIteratorPrototype%, « [[Iterated]] »).
  // The record is the underlying iterator object itself: 7.4.1
  // [[NextMethod]] was captured by st_flatten -> st_direct.
  let wid = new_obj(rt, "IteratorWrapper", st_wrap_proto(rt))
  set_prop(rt, wid, "_iterated", iter)
  Ok(VObj(wid))
}

///|
/// 27.1.3.1.1 %WrapForValidIteratorPrototype%.next: four steps —
/// Call(record.[[NextMethod]], record.[[Iterator]]) and return the result
/// VERBATIM. No done/value read, no object-shape check, no phase cache.
fn ch27_wrap_next(rt : RT, this_v : Value) -> Result[Value, Flow] {
  let inner = get_prop(rt, st_oid(this_v), "_iterated")
  let next = match iter_record_next(rt, inner) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if ch27_callable(next) == false {
    return st_type_error(rt, "iterator.next is not callable")
  }
  call_value(rt, inner, next, [])
}

///|
/// 27.1.3.1.2 %WrapForValidIteratorPrototype%.return: GetMethod on the
/// underlying iterator (a fresh observable Get, never cached), then Call
/// and return the result VERBATIM. Only the undefined-method case builds
/// a fresh CreateIterResultObject.
fn ch27_wrap_return(rt : RT, this_v : Value) -> Result[Value, Flow] {
  let inner = get_prop(rt, st_oid(this_v), "_iterated")
  // 27.1.3.1.2 step 2: RequireInternalSlot(O, [[Iterated]]). A plain
  // object borrowed as the receiver has no wrapper internal slot.
  if inner is VUndefined || iter_is_object(inner) == false {
    return st_type_error(rt, "incompatible receiver")
  }
  let m = match get_prop_accessor(rt, inner, "return") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if is_undef_or_null(m) {
    return Ok(iter_result(rt, VUndefined, true))
  }
  if ch27_callable(m) == false {
    return st_type_error(rt, "iterator.return is not callable")
  }
  call_value(rt, inner, m, [])
}

// ---------------------------------------------------------------------------
// Public dispatch surface of this layer (package-internal by design;
// call_native / call_ch27 own the routing).

///|
/// %IteratorHelperPrototype%.next: phase validation followed by exactly
/// one resumption of the generator closure.
fn ch27_static_next(rt : RT, this_v : Value) -> Result[Value, Flow] {
  let phase = st_phase(rt, this_v)
  if phase == 3 {
    return Ok(helper_result(rt, VUndefined, true))
  }
  if phase == 1 {
    return st_type_error(rt, "Iterator helper is already running")
  }
  let kind = st_kind(rt, this_v)
  if kind == "" {
    // 27.1.2.2: a %Iterator.prototype% helper object shares
    // %IteratorHelperPrototype% with the static-method helpers but has
    // its own `_helper_kind` state machine.
    return ch27_helper_next(rt, this_v)
  }
  st_set_phase(rt, this_v, 1)
  let r = if kind == "concat" {
    st_concat_step(rt, this_v)
  } else {
    st_zip_step(rt, this_v)
  }
  match r {
    Ok(v) => Ok(v)
    Err(e) => {
      st_set_phase(rt, this_v, 3)
      Err(e)
    }
  }
}

///|
/// %IteratorHelperPrototype%.return: GeneratorResumeAbrupt. In
/// suspended-start the UnderlyingIterators list is closed in reverse; in
/// suspended-yield only the still-open records are closed.
fn ch27_static_return(
  rt : RT,
  this_v : Value,
  _args : Array[Value],
) -> Result[Value, Flow] {
  let phase = st_phase(rt, this_v)
  if phase == 3 {
    return Ok(helper_result(rt, VUndefined, true))
  }
  if phase == 1 {
    return st_type_error(rt, "Iterator helper is already running")
  }
  let kind = st_kind(rt, this_v)
  if kind == "" {
    return ch27_helper_return(rt, this_v, _args)
  }
  let iters = st_arr(rt, this_v, "_iters")
  let mut flags : Array[Bool] = []
  if kind == "concat" {
    // Only the currently alive inner iterator is owned by the closure.
    if st_num(rt, this_v, "_active") >= 0 && iters.length() > 0 {
      flags.push(true)
    }
  } else if phase == 0 {
    let mut i = 0
    while i < iters.length() {
      flags.push(true)
      i = i + 1
    }
  } else {
    flags = st_open(rt, this_v)
  }
  // 27.1.x %IteratorHelperPrototype%.return: suspended-start sets the
  // generator state to completed BEFORE IteratorCloseAll (so a nested
  // return() from a close hook is a no-op), while suspended-yield resumes
  // the generator (state executing) and closes from inside the Yield.
  if phase == 0 {
    st_set_phase(rt, this_v, 3)
  } else {
    st_set_phase(rt, this_v, 1)
  }
  let closed = if kind == "concat" && iters.length() == 0 {
    let none : Array[Value] = []
    st_close_all(rt, none, flags)
  } else {
    st_close_all(rt, iters, flags)
  }
  st_set_phase(rt, this_v, 3)
  match closed {
    Ok(_) => Ok(helper_result(rt, VUndefined, true))
    Err(e) => Err(e)
  }
}

///|
/// Routing entry for the four static intrinsics (called from call_ch27).
fn ch27_iterator_static(
  rt : RT,
  name : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if name == "Iterator.concat" {
    return st_concat(rt, args)
  }
  if name == "Iterator.zip" {
    return st_zip(rt, false, args)
  }
  if name == "Iterator.zipKeyed" {
    return st_zip(rt, true, args)
  }
  if name == "Iterator.from" {
    return st_from(rt, arg(args, 0))
  }
  not_impl(rt, name)
}
