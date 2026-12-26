///|
/// Clause 24 — Map (24.1), Set (24.2), WeakMap (24.3), WeakSet (24.4).
///
/// Key equality uses SameValueZero (`spec_same_value_zero`), so object keys are
/// matched by *identity* (arena id), never by their debug string. Stored entries
/// live in the (otherwise unused for non-indexed kinds) `Obj.elems` array:
///   * Map / WeakMap  : [k0, v0, k1, v1, ...]  (insertion order)
///   * Set / WeakSet  : [e0, e1, ...]
/// Map/Set keep a real own `"size"` property in sync with the entry count, since
/// the engine has no property getters.
///
/// Documented limitations: WeakMap/WeakSet enforce object keys but do NOT
/// implement real weak reclamation (entries are strong until deleted); iteration
/// helpers return plain Array values (matching ch23, since for-of only handles
/// Array/String in this engine).

// ---------------------------------------------------------------------------
// Shared entry storage helpers.

fn ch24_valid_obj(rt : RT, id : Int32, kind : String) -> Bool {
  id >= 0 && id < rt.objs.length() && rt.objs[id].kind == kind
}

///|
fn ch24_pair_find(rt : RT, id : Int32, key : Value) -> Int32 {
  let e = rt.objs[id].elems
  let mut i = 0
  while i + 1 < e.length() {
    if spec_same_value_zero(e[i], key) {
      return i
    }
    i = i + 2
  }
  -1
}

///|
fn ch24_single_find(rt : RT, id : Int32, key : Value) -> Int32 {
  let e = rt.objs[id].elems
  let mut i = 0
  while i < e.length() {
    if spec_same_value_zero(e[i], key) {
      return i
    }
    i = i + 1
  }
  -1
}

///|
fn ch24_sync_size(rt : RT, id : Int32, pair : Bool) -> Unit {
  let n = if pair {
    rt.objs[id].elems.length() / 2
  } else {
    rt.objs[id].elems.length()
  }
  set_prop(rt, id, "size", VNum(n.to_double()))
}

///|
fn ch24_pair_delete(rt : RT, id : Int32, idx : Int32) -> Unit {
  let e = rt.objs[id].elems
  let mut j = idx
  while j + 2 < e.length() {
    e[j] = e[j + 2]
    e[j + 1] = e[j + 3]
    j = j + 2
  }
  let _ = e.pop()
  let _ = e.pop()
}

///|
fn ch24_single_delete(rt : RT, id : Int32, idx : Int32) -> Unit {
  let e = rt.objs[id].elems
  let mut j = idx
  while j + 1 < e.length() {
    e[j] = e[j + 1]
    j = j + 1
  }
  let _ = e.pop()
}

// ---------------------------------------------------------------------------
// Map.prototype

///|
/// 24.1.3.x / 24.3.3.x GetOrInsert / GetOrInsertComputed. `weak` selects
/// the CanBeHeldWeakly key restriction of WeakMap. The callback is only
/// validated and invoked on a cache miss, matching the spec's Has-first
/// ordering, so a poisoned callback on a present key is never observed.
fn ch24_get_or_insert(
  rt : RT,
  id : Int32,
  weak : Bool,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  // 24.1.3.x / 24.3.3.x RequireInternalSlot: the intrinsic prototype
  // itself is not a Map/WeakMap instance and must be rejected.
  if proto_of(rt, if weak { "WeakMap" } else { "Map" }) == id {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "getOrInsert called on incompatible receiver",
        ),
      ),
    )
  }
  // 24.1.3.x step 4: CanonicalizeKeyedCollectionKey maps -0𝔽 to +0𝔽
  // BEFORE the Has lookup and before the callback receives the key
  // (canonical-key-passed-to-callback.js). Reuse the same channel as
  // Set.add / ch24_obj_from_values.
  let key = ch24_plus_zero(arg(args, 0))
  if weak && ch24_can_be_held_weakly(rt, key) == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "Invalid key used in WeakMap")),
    )
  }
  // 24.1.3.x / 24.3.3.x: IsCallable(callbackfn) is checked BEFORE the
  // Has lookup, so an already-present key does not skip the validation.
  let cb = if m == "getOrInsertComputed" {
    let c = arg(args, 1)
    if c23_is_callable(c) == false {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "getOrInsertComputed callback is not callable",
          ),
        ),
      )
    }
    c
  } else {
    VUndefined
  }
  let idx = ch24_pair_find(rt, id, key)
  if idx >= 0 {
    return Ok(rt.objs[id].elems[idx + 1])
  }
  let val = if m == "getOrInsertComputed" {
    let cb_args : Array[Value] = [key]
    match call_value(rt, VUndefined, cb, cb_args) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  } else {
    arg(args, 1)
  }
  // 24.1.3.x: the callback may have inserted the SAME key (or deleted
  // and re-added it). Re-resolve so the computed value OVERWRITES the
  // callback's own set instead of creating a duplicate entry that
  // ch24_pair_find would return first.
  let again = ch24_pair_find(rt, id, key)
  if again >= 0 {
    rt.objs[id].elems[again + 1] = val
  } else {
    rt.objs[id].elems.push(key)
    rt.objs[id].elems.push(val)
    ch24_sync_size(rt, id, true)
  }
  Ok(val)
}

///|
/// CanBeHeldWeakly (24.3.3.x): objects, and symbols NOT in the
/// GlobalSymbolRegistry. Symbol.for-registered symbols are globally
/// reachable and therefore cannot be weakly held.
fn ch24_can_be_held_weakly(rt : RT, v : Value) -> Bool {
  match v {
    VObj(_) | VFunc(_) => true
    VSymbol(s) => {
      let reg = ch20_symbol_registry(rt)
      let ks = own_keys(rt, reg)
      let mut i = 0
      while i < ks.length() {
        match get_prop(rt, reg, ks[i]) {
          VSymbol(x) if x == s => return false
          _ => ()
        }
        i = i + 1
      }
      true
    }
    _ => false
  }
}

///|
fn call_map_method(
  rt : RT,
  this_v : Value,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  let id = obj_id_of(this_v)
  if ch24_valid_obj(rt, id, "Map") == false {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "Map.prototype method called on incompatible receiver",
        ),
      ),
    )
  }
  if m == "set" {
    let key = arg(args, 0)
    let val = arg(args, 1)
    let idx = ch24_pair_find(rt, id, key)
    if idx >= 0 {
      rt.objs[id].elems[idx + 1] = val
    } else {
      rt.objs[id].elems.push(key)
      rt.objs[id].elems.push(val)
    }
    ch24_sync_size(rt, id, true)
    return Ok(this_v)
  }
  if m == "get" {
    let idx = ch24_pair_find(rt, id, arg(args, 0))
    if idx >= 0 {
      return Ok(rt.objs[id].elems[idx + 1])
    }
    return Ok(VUndefined)
  }
  if m == "has" {
    return Ok(VBool(ch24_pair_find(rt, id, arg(args, 0)) >= 0))
  }
  if m == "delete" {
    let idx = ch24_pair_find(rt, id, arg(args, 0))
    if idx >= 0 {
      ch24_pair_delete(rt, id, idx)
      ch24_sync_size(rt, id, true)
      return Ok(VBool(true))
    }
    return Ok(VBool(false))
  }
  if m == "clear" {
    let e = rt.objs[id].elems
    while e.length() > 0 {
      let _ = e.pop()
    }
    ch24_sync_size(rt, id, true)
    return Ok(VUndefined)
  }
  if m == "forEach" {
    let cb = arg(args, 0)
    // 24.1.3.5 step 3: IsCallable(callbackfn) — EVERY non-callable
    // argument is a TypeError, not just null/undefined
    // (first-argument-is-not-callable.js).
    if ch27_callable(cb) == false {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Map.prototype.forEach callback is not a function",
          ),
        ),
      )
    }
    let this_arg = arg(args, 1)
    // 24.1.3.5 step 7: `entries` is a List whose deleted slots become
    // "empty"; set appends a NEW slot, so deleting a visited key and
    // re-adding it makes forEach revisit it. Our [[MapData]] is a
    // compressed [k,v,k,v,...] array, so model the empty bitmap over
    // ENTRY PAIRS (same algorithm as Set.prototype.forEach below).
    let ek : Array[Value] = []
    let ev : Array[Value] = []
    let empty : Array[Bool] = []
    let live0 = rt.objs[id].elems
    let mut q0 = 0
    while q0 + 1 < live0.length() {
      ek.push(live0[q0])
      ev.push(live0[q0 + 1])
      empty.push(false)
      q0 = q0 + 2
    }
    let mut j = 0
    while true {
      // Re-align: live elems == non-empty entries, in order, plus any
      // pairs appended by the callback. Map keys are unique and a
      // delete compacts the array, so the first mismatch is the entry
      // that was removed.
      let live = rt.objs[id].elems
      let mut li = 0
      let mut ei = 0
      while li + 1 < live.length() && ei < ek.length() {
        if empty[ei] {
          ei = ei + 1
          continue
        }
        if spec_same_value_zero(live[li], ek[ei]) == false {
          empty[ei] = true
          ei = ei + 1
          continue
        }
        li = li + 2
        ei = ei + 1
      }
      while ei < ek.length() {
        if empty[ei] == false {
          empty[ei] = true
        }
        ei = ei + 1
      }
      while li + 1 < live.length() {
        ek.push(live[li])
        ev.push(live[li + 1])
        empty.push(false)
        li = li + 2
      }
      if j >= ek.length() {
        break
      }
      if empty[j] == false {
        // A value re-set for an EXISTING key does not append a slot but
        // must be observed on the revisit (24.1.3.5 step 7.b): look up
        // the CURRENT value in live [[MapData]] by key.
        let k = ek[j]
        let mut use_v = ev[j]
        let live = rt.objs[id].elems
        let mut q = 0
        while q + 1 < live.length() {
          if spec_same_value_zero(live[q], k) {
            use_v = live[q + 1]
            q = live.length()
          } else {
            q = q + 2
          }
        }
        let call_args : Array[Value] = [use_v, k, this_v]
        let _ = match call_value(rt, this_arg, cb, call_args) {
          Ok(x) => x
          Err(err) => return Err(err)
        }
      }
      j = j + 1
    }
    return Ok(VUndefined)
  }
  if m == "keys" {
    let e = rt.objs[id].elems
    let out : Array[Value] = []
    let mut i = 0
    while i + 1 < e.length() {
      out.push(e[i])
      i = i + 2
    }
    return Ok(ch27_make_live_iterator(rt, out, id, "map:" + m, "MapIterator"))
  }
  if m == "values" {
    let e = rt.objs[id].elems
    let out : Array[Value] = []
    let mut i = 0
    while i + 1 < e.length() {
      out.push(e[i + 1])
      i = i + 2
    }
    return Ok(ch27_make_live_iterator(rt, out, id, "map:" + m, "MapIterator"))
  }
  if m == "entries" {
    let e = rt.objs[id].elems
    let out : Array[Value] = []
    let mut i = 0
    while i + 1 < e.length() {
      let pair : Array[Value] = [e[i], e[i + 1]]
      out.push(make_array(rt, pair))
      i = i + 2
    }
    return Ok(ch27_make_live_iterator(rt, out, id, "map:" + m, "MapIterator"))
  }
  // 24.1.3.x / 24.3.3.x: getOrInsert and getOrInsertComputed share one
  // algorithm — a Has lookup first, then either the supplied default or
  // the callback's result is inserted and returned.
  if m == "getOrInsert" || m == "getOrInsertComputed" {
    return ch24_get_or_insert(rt, id, false, m, args)
  }
  not_impl(rt, "Map.prototype." + m)
}

// ---------------------------------------------------------------------------
// Set.prototype

///|
/// 24.2.3.x GetSetRecord: the argument must expose a numeric `size`,
/// a callable `has` and a callable `keys`. Returns the object's iterable
/// elements as a plain Array so the combination algorithms can stay in
/// the SameValueZero domain of the engine's Set representation.
fn ch24_set_record(rt : RT, v : Value) -> Result[(Double, Value, Value), Flow] {
  if is_nullish(v) {
    return Err(FThrow(error_obj(rt, "TypeError", "Set-like argument expected")))
  }
  // 24.2.3.x GetSetRecord: `Get(setLike, "size")` is a real [[Get]]; an
  // accessor or user getter must be observable (get_value_prop only reads
  // the value slot and silently produced VUndefined for Set-like classes).
  let sz = match get_value_slot(rt, v, "size") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let size = match to_number_checked(sz, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if is_nan(size) || size < 0.0 || size != c25_floor(size) || size == 1.0 / 0.0 {
    return Err(FThrow(error_obj(rt, "TypeError", "Invalid Set-like size")))
  }
  // GetSetRecord performs exactly THREE Gets in this order: size, has,
  // keys. Neither [[Has]] nor [[Keys]] is CALLED here; each combination
  // method decides which one it needs (set-like-class-order.js).
  let has = match get_value_slot(rt, v, "has") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let keys = match get_value_slot(rt, v, "keys") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if c23_is_callable(has) == false || c23_is_callable(keys) == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "Set-like has/keys is not callable")),
    )
  }
  Ok((size, has, keys))
}

///|
/// 24.2.3.x GetIteratorFromMethod(setRec.[[Keys]], setLike) + full
/// iterator consumption. GetSetRecord does NOT impose any relation
/// between [[Size]] and the number of yielded keys.
fn ch24_array_remove(out : Array[Value], v : Value) -> Unit {
  let mut k = 0
  let mut found = -1
  while k < out.length() {
    if found < 0 && spec_same_value_zero(out[k], v) {
      found = k
    }
    k = k + 1
  }
  if found >= 0 {
    let mut q = found
    while q + 1 < out.length() {
      out[q] = out[q + 1]
      q = q + 1
    }
    let _ = out.pop()
  }
}

///|
/// 24.2.3.x GetIteratorFromMethod + LAZY consumption. Each combination
/// method processes a yielded key immediately, so predicate methods can
/// short-circuit after a single `IteratorStep` (set-like-class-order.js).
/// `out` is an inout Array pre-seeded with this's SetData by the caller
/// for the result-producing methods. Returns the predicate result (true
/// when the iterator is exhausted without a short-circuit).
fn ch24_keys_consume(
  rt : RT,
  v : Value,
  keys : Value,
  m : String,
  mine : Array[Value],
  out : Array[Value],
) -> Result[Bool, Flow] {
  let no_args : Array[Value] = []
  let it = match call_value(rt, v, keys, no_args) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // 24.2.3.9 / jillclimb set_operation Open::Copy: the result SetData
  // is a copy of the LIVE receiver AFTER GetIteratorFromMethod, while
  // accept() queries `source` (the live receiver), not `output`.
  // `mine` is a reference to rt.objs[id].elems, so a mutating first
  // next() call still affects only the query side, never this copy.
  if m == "symmetricDifference" {
    let mut ci = 0
    while ci < mine.length() {
      out.push(mine[ci])
      ci = ci + 1
    }
  }
  let mut gcount : Int32 = 0
  while gcount < 100000 {
    let next = match iter_record_next(rt, it) {
      Ok(x) => x
      Err(e) => {
        // IfAbruptCloseIterator: jillclimb Keys::step / Closing::failed.
        let _ = iter_close(rt, it)
        return Err(e)
      }
    }
    let step = match call_value(rt, it, next, no_args) {
      Ok(x) => x
      Err(e) => {
        let _ = iter_close(rt, it)
        return Err(e)
      }
    }
    if is_nullish(step) {
      break
    }
    let done = match get_prop_accessor(rt, step, "done") {
      Ok(x) => x
      Err(e) => {
        let _ = iter_close(rt, it)
        return Err(e)
      }
    }
    if to_boolean(done, rt) {
      break
    }
    let value = match get_prop_accessor(rt, step, "value") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if m == "union" || m == "intersection" {
      let keep = if m == "union" {
        ch24_array_has(out, value) == false
      } else {
        ch24_array_has(mine, value) && ch24_array_has(out, value) == false
      }
      if keep {
        out.push(value)
      }
    } else if m == "symmetricDifference" {
      // 24.2.3.9 step 5.d: append only when resultSetData does NOT
      // already have the value. A set-like iterator may yield the same
      // key more than once; appending blindly produced duplicate values
      // (set-like-class-mutation.js yields "c" twice).
      if ch24_array_has(mine, value) {
        ch24_array_remove(out, value)
      } else if ch24_array_has(out, value) == false {
        out.push(value)
      }
    } else if m == "difference" {
      ch24_array_remove(out, value)
    } else if m == "isDisjointFrom" {
      if ch24_array_has(mine, value) {
        // 24.2.3.11 / jillclimb set_operation::Prepared::Disjoint:
        // short-circuit goes through record.close(...), whose
        // completion is the result. `Progress::Done` (exhaustion)
        // deliberately does NOT close (returnCalls stays 0).
        let _ = match iter_close(rt, it) {
          Ok(_) => ()
          Err(e) => return Err(e)
        }
        return Ok(false)
      }
    } else if m == "isSupersetOf" {
      if ch24_array_has(mine, value) == false {
        let _ = match iter_close(rt, it) {
          Ok(_) => ()
          Err(e) => return Err(e)
        }
        return Ok(false)
      }
    }
    gcount = gcount + 1
  }
  Ok(true)
}

///|
/// Call(setRec.[[Has]], setLike, « value ») -> ToBoolean.
fn ch24_record_has(
  rt : RT,
  v : Value,
  has : Value,
  x : Value,
) -> Result[Bool, Flow] {
  match call_value(rt, v, has, [x]) {
    Ok(r) => Ok(to_boolean(r, rt))
    Err(e) => Err(e)
  }
}

///|
/// 24.2.3.x: one algorithm layer for all seven combination methods.
/// `result` methods return a fresh Set; `predicate` methods return a Bool.
fn ch24_set_combine(
  rt : RT,
  id : Int32,
  m : String,
  other : Value,
) -> Result[Value, Flow] {
  let (size, has, keys) = match ch24_set_record(rt, other) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let mine = rt.objs[id].elems
  let mine_size = mine.length().to_double()
  let out : Array[Value] = []
  // 24.2.3.6 union / 24.2.3.9 symmetricDifference always consume keys.
  // jillclimb set_operation::Visit::Open: "GetIteratorFromMethod
  // includes reading next. Both calls can mutate the receiver before
  // the copy." Only union can seed `out` here; symmetricDifference
  // copies AFTER the iterator opens (inside ch24_keys_consume) and
  // queries the LIVE receiver SetData, not the result copy.
  if m == "union" || m == "symmetricDifference" {
    if m == "union" {
      let mut i = 0
      while i < mine.length() {
        out.push(mine[i])
        i = i + 1
      }
    }
    let _ = match ch24_keys_consume(rt, other, keys, m, mine, out) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(VObj(ch24_obj_from_values(rt, "Set", out)))
  }
  // 24.2.3.12 isSupersetOf: an other larger than this can never be a
  // subset; otherwise consume keys with an eager short-circuit.
  if m == "isSupersetOf" {
    if size > mine_size {
      return Ok(VBool(false))
    }
    let ok = match ch24_keys_consume(rt, other, keys, m, mine, out) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(VBool(ok))
  }
  // 24.2.3.11 isSubsetOf: only the has branch is ever used.
  if m == "isSubsetOf" && mine_size > size {
    return Ok(VBool(false))
  }
  // 24.2.3.7 difference / 24.2.3.8 intersection / 24.2.3.10
  // isDisjointFrom pick the has branch iff this.size <= other.size.
  let use_has = mine_size <= size
  if use_has == false {
    if m == "difference" {
      let mut i = 0
      while i < mine.length() {
        out.push(mine[i])
        i = i + 1
      }
    }
    let ok = match ch24_keys_consume(rt, other, keys, m, mine, out) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if m == "isDisjointFrom" {
      return Ok(VBool(ok))
    }
    return Ok(VObj(ch24_obj_from_values(rt, "Set", out)))
  }
  let mut i = 0
  while i < mine.length() {
    let v = mine[i]
    let present = match ch24_record_has(rt, other, has, v) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if m == "difference" {
      if present == false && ch24_array_has(out, v) == false {
        out.push(v)
      }
    } else if m == "intersection" {
      if present && ch24_array_has(out, v) == false {
        out.push(v)
      }
    } else if m == "isDisjointFrom" && present {
      return Ok(VBool(false))
    } else if m == "isSubsetOf" && present == false {
      return Ok(VBool(false))
    }
    i = i + 1
  }
  if m == "isDisjointFrom" || m == "isSubsetOf" {
    return Ok(VBool(true))
  }
  Ok(VObj(ch24_obj_from_values(rt, "Set", out)))
}

///|
fn ch24_array_has(a : Array[Value], v : Value) -> Bool {
  let mut i = 0
  while i < a.length() {
    if spec_same_value_zero(a[i], v) {
      return true
    }
    i = i + 1
  }
  false
}

///|
/// 24.2.3.x: [[SetData]] and Map keys canonicalize -0𝔽 to +0𝔽.
fn ch24_plus_zero(v : Value) -> Value {
  match v {
    VNum(d) if d == 0.0 && 1.0 / d < 0.0 => VNum(0.0)
    _ => v
  }
}

///|
/// 24.2.3.x: allocate a fresh Set whose [[SetData]] is exactly `vals`.
fn ch24_obj_from_values(rt : RT, kind : String, vals : Array[Value]) -> Int32 {
  let id = new_obj(rt, kind, proto_of(rt, kind))
  let mut i = 0
  while i < vals.length() {
    rt.objs[id].elems.push(ch24_plus_zero(vals[i]))
    i = i + 1
  }
  ch24_sync_size(rt, id, false)
  id
}

///|
fn call_set_method(
  rt : RT,
  this_v : Value,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  let id = obj_id_of(this_v)
  // 24.2.3.x RequireInternalSlot(O, [[SetData]]): %Set.prototype% has
  // the arena kind "Set" but NO [[SetData]], so a kind check alone lets
  // Set.prototype.forEach.call(Set.prototype, fn) and
  // union.call(Set.prototype, realSet) succeed silently.
  if ch24_valid_obj(rt, id, "Set") == false || id == proto_of(rt, "Set") {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "Set.prototype method called on incompatible receiver",
        ),
      ),
    )
  }
  if m == "add" {
    let key = ch24_plus_zero(arg(args, 0))
    let idx = ch24_single_find(rt, id, key)
    if idx < 0 {
      rt.objs[id].elems.push(key)
    }
    ch24_sync_size(rt, id, false)
    return Ok(this_v)
  }
  if m == "has" {
    return Ok(VBool(ch24_single_find(rt, id, arg(args, 0)) >= 0))
  }
  if m == "delete" {
    let idx = ch24_single_find(rt, id, arg(args, 0))
    if idx >= 0 {
      ch24_single_delete(rt, id, idx)
      ch24_sync_size(rt, id, false)
      return Ok(VBool(true))
    }
    return Ok(VBool(false))
  }
  if m == "clear" {
    let e = rt.objs[id].elems
    while e.length() > 0 {
      let _ = e.pop()
    }
    ch24_sync_size(rt, id, false)
    return Ok(VUndefined)
  }
  if m == "forEach" {
    let cb = arg(args, 0)
    if is_nullish(cb) {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Set.prototype.forEach callback is not a function",
          ),
        ),
      )
    }
    let this_arg = arg(args, 1)
    // 24.2.3.6 step 7: `entries` is a List whose deleted slots become
    // "empty"; add appends a NEW slot, so deleting a visited value and
    // re-adding it makes forEach revisit it. jillclimb
    // collection::tables.next walks a linked list with Slot::Cleared
    // and Cursor::After; our elems is a compressed array, so model the
    // empty bitmap explicitly as a second column.
    let entries : Array[Value] = []
    let empty : Array[Bool] = []
    let live0 = rt.objs[id].elems
    let mut q0 = 0
    while q0 < live0.length() {
      entries.push(live0[q0])
      empty.push(false)
      q0 = q0 + 1
    }
    let mut j = 0
    // 24.2.3.6 step 7: the List is re-examined AFTER every callback, so
    // a value appended by the last callback is still visited. Exiting on
    // `j < entries.length()` BEFORE the re-align drops exactly that value
    // (iterates-values-deleted-then-readded.js / -revisits-after-delete-
    // re-add.js / -added-after-foreach-begins.js).
    while true {
      // Re-align: live elems == non-empty entries, in order, plus any
      // values appended by the callback. Set values are unique and a
      // delete compacts the array, so the first mismatch is the slot
      // that was removed.
      let live = rt.objs[id].elems
      let mut li = 0
      let mut ei = 0
      while li < live.length() && ei < entries.length() {
        if empty[ei] {
          ei = ei + 1
          continue
        }
        if spec_same_value_zero(live[li], entries[ei]) == false {
          empty[ei] = true
          ei = ei + 1
          continue
        }
        li = li + 1
        ei = ei + 1
      }
      while ei < entries.length() {
        if empty[ei] == false {
          empty[ei] = true
        }
        ei = ei + 1
      }
      while li < live.length() {
        entries.push(live[li])
        empty.push(false)
        li = li + 1
      }
      if j >= entries.length() {
        break
      }
      if empty[j] == false {
        let v = entries[j]
        let call_args : Array[Value] = [v, v, this_v]
        let _ = match call_value(rt, this_arg, cb, call_args) {
          Ok(x) => x
          Err(err) => return Err(err)
        }
      }
      j = j + 1
    }
    return Ok(VUndefined)
  }
  if m == "values" || m == "keys" {
    let e = rt.objs[id].elems
    let out : Array[Value] = []
    let mut i = 0
    while i < e.length() {
      out.push(e[i])
      i = i + 1
    }
    let smode = if m == "entries" { "set:entries" } else { "set:values" }
    return Ok(ch27_make_live_iterator(rt, out, id, smode, "SetIterator"))
  }
  if m == "entries" {
    let e = rt.objs[id].elems
    let out : Array[Value] = []
    let mut i = 0
    while i < e.length() {
      let pair : Array[Value] = [e[i], e[i]]
      out.push(make_array(rt, pair))
      i = i + 1
    }
    let smode = if m == "entries" { "set:entries" } else { "set:values" }
    return Ok(ch27_make_live_iterator(rt, out, id, smode, "SetIterator"))
  }
  // 24.2.3.x Set methods (ES2025/2026): union, intersection, difference,
  // symmetricDifference, isSubsetOf, isSupersetOf, isDisjointFrom.
  // GetSetRecord reads `size`, `has`, `keys` from the argument, so a
  // Set-like object is accepted; the result is always a fresh Set with
  // this object's [[SetData]] insertion order preserved.
  if m == "union" ||
    m == "intersection" ||
    m == "difference" ||
    m == "symmetricDifference" ||
    m == "isSubsetOf" ||
    m == "isSupersetOf" ||
    m == "isDisjointFrom" {
    return ch24_set_combine(rt, id, m, arg(args, 0))
  }
  not_impl(rt, "Set.prototype." + m)
}

// ---------------------------------------------------------------------------
// WeakMap / WeakSet (object keys only).

///|
fn ch24_is_object_key(v : Value) -> Bool {
  match v {
    VObj(_) => true
    VFunc(_) => true
    VNative(_) => true
    // Symbols as WeakMap / WeakSet keys: regular AND well-known
    // symbols are both valid (adds-symbol-element.js).
    VSymbol(_) => true
    _ => false
  }
}

///|
fn call_weakmap_method(
  rt : RT,
  this_v : Value,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  let id = obj_id_of(this_v)
  if ch24_valid_obj(rt, id, "WeakMap") == false || proto_of(rt, "WeakMap") == id {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "WeakMap.prototype method called on incompatible receiver",
        ),
      ),
    )
  }
  if m == "set" {
    let key = arg(args, 0)
    // 24.3.3.x: CanBeHeldWeakly (objects and non-registered Symbols).
    if ch24_can_be_held_weakly(rt, key) == false {
      return Err(
        FThrow(error_obj(rt, "TypeError", "Invalid value used as weak map key")),
      )
    }
    let val = arg(args, 1)
    let idx = ch24_pair_find(rt, id, key)
    if idx >= 0 {
      rt.objs[id].elems[idx + 1] = val
    } else {
      rt.objs[id].elems.push(key)
      rt.objs[id].elems.push(val)
    }
    return Ok(this_v)
  }
  if m == "get" {
    let key = arg(args, 0)
    if ch24_is_object_key(key) == false {
      return Ok(VUndefined)
    }
    let idx = ch24_pair_find(rt, id, key)
    if idx >= 0 {
      return Ok(rt.objs[id].elems[idx + 1])
    }
    return Ok(VUndefined)
  }
  if m == "has" {
    let key = arg(args, 0)
    if ch24_is_object_key(key) == false {
      return Ok(VBool(false))
    }
    return Ok(VBool(ch24_pair_find(rt, id, key) >= 0))
  }
  if m == "delete" {
    let key = arg(args, 0)
    if ch24_is_object_key(key) == false {
      return Ok(VBool(false))
    }
    let idx = ch24_pair_find(rt, id, key)
    if idx >= 0 {
      ch24_pair_delete(rt, id, idx)
      return Ok(VBool(true))
    }
    return Ok(VBool(false))
  }
  if m == "getOrInsert" || m == "getOrInsertComputed" {
    return ch24_get_or_insert(rt, id, true, m, args)
  }
  not_impl(rt, "WeakMap.prototype." + m)
}

///|
fn call_weakset_method(
  rt : RT,
  this_v : Value,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  let id = obj_id_of(this_v)
  if ch24_valid_obj(rt, id, "WeakSet") == false || proto_of(rt, "WeakSet") == id {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "WeakSet.prototype method called on incompatible receiver",
        ),
      ),
    )
  }
  if m == "add" {
    let key = arg(args, 0)
    // 24.4.3.x step 3: CanBeHeldWeakly (objects and non-registered Symbols).
    if ch24_can_be_held_weakly(rt, key) == false {
      return Err(
        FThrow(error_obj(rt, "TypeError", "Invalid value used in weak set")),
      )
    }
    let idx = ch24_single_find(rt, id, key)
    if idx < 0 {
      rt.objs[id].elems.push(key)
    }
    return Ok(this_v)
  }
  if m == "has" {
    let key = arg(args, 0)
    if ch24_is_object_key(key) == false {
      return Ok(VBool(false))
    }
    return Ok(VBool(ch24_single_find(rt, id, key) >= 0))
  }
  if m == "delete" {
    let key = arg(args, 0)
    if ch24_is_object_key(key) == false {
      return Ok(VBool(false))
    }
    let idx = ch24_single_find(rt, id, key)
    if idx >= 0 {
      ch24_single_delete(rt, id, idx)
      return Ok(VBool(true))
    }
    return Ok(VBool(false))
  }
  not_impl(rt, "WeakSet.prototype." + m)
}

// ---------------------------------------------------------------------------
// Constructors.

///|
/// 24.x constructors: materialize a non-nullish iterable into an Array so
/// the existing entry/value consumers can stay unchanged. GetIterator,
/// IteratorStep and IteratorValue errors (including throwing `next`) are
/// propagated by ch20_collect_iterable.
fn ch24_iterable_to_array(rt : RT, v : Value) -> Result[Value, Flow] {
  let items = match ch20_collect_iterable(rt, v) {
    Ok(xs) => xs
    Err(e) => return Err(e)
  }
  Ok(make_array(rt, items))
}

///|
fn ch24_map_from_entries(
  rt : RT,
  id : Int32,
  iterable : Value,
) -> Result[Unit, Flow] {
  if is_array(rt, iterable) == false {
    return Ok(())
  }
  let els = array_elems(rt, iterable)
  let mut i = 0
  while i < els.length() {
    let entry = els[i]
    if is_array(rt, entry) == false {
      return Err(
        FThrow(
          error_obj(rt, "TypeError", "Iterator value is not an entry object"),
        ),
      )
    }
    let pair = array_elems(rt, entry)
    let k = if pair.length() > 0 { pair[0] } else { VUndefined }
    let v = if pair.length() > 1 { pair[1] } else { VUndefined }
    let idx = ch24_pair_find(rt, id, k)
    if idx >= 0 {
      rt.objs[id].elems[idx + 1] = v
    } else {
      rt.objs[id].elems.push(k)
      rt.objs[id].elems.push(v)
    }
    i = i + 1
  }
  Ok(())
}

///|
fn ch24_set_from_values(
  rt : RT,
  id : Int32,
  iterable : Value,
) -> Result[Unit, Flow] {
  if is_array(rt, iterable) == false {
    return Ok(())
  }
  let els = array_elems(rt, iterable)
  let mut i = 0
  while i < els.length() {
    let v = els[i]
    let v = ch24_plus_zero(v)
    if ch24_single_find(rt, id, v) < 0 {
      rt.objs[id].elems.push(v)
    }
    i = i + 1
  }
  Ok(())
}

///|
/// 24.1.1 / 24.2.1 / 24.3.1 / 24.4.1: GetIterator + the adder loop
/// (AddEntriesFromIterable for Map / WeakMap, single-value form for Set).
/// `pairwise` selects the entry-object form. 7.4.6 step 5: when the
/// completion is a throw, the return hook's own result is ignored, so
/// `let _ = iter_close(...)` followed by `return Err(e)` is normative.
fn ch24_from_iterable(
  rt : RT,
  target : Value,
  iterable : Value,
  adder : Value,
  pairwise : Bool,
) -> Result[Unit, Flow] {
  let it_key = to_property_key(VSymbol("Symbol.iterator"), rt)
  let iter_fn = match get_prop_accessor(rt, iterable, it_key) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let it = match call_value(rt, iterable, iter_fn, []) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let mut limit : Int32 = 0
  while limit < 1000000 {
    let next = match iter_record_next(rt, it) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let step = match call_value(rt, it, next, []) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let done = match get_prop_accessor(rt, step, "done") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if to_boolean(done, rt) {
      break
    }
    let v = match get_prop_accessor(rt, step, "value") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let cargs : Array[Value] = if pairwise {
      // AddEntriesFromIterable step 9.f: non-object nextItem closes the
      // iterator; then Get(nextItem,"0") and Get(nextItem,"1") in order.
      if iter_is_object(v) == false {
        let _ = iter_close(rt, it)
        return Err(
          FThrow(
            error_obj(rt, "TypeError", "Iterator value is not an entry object"),
          ),
        )
      }
      let k = match get_prop_accessor(rt, v, "0") {
        Ok(x) => x
        Err(e) => {
          let _ = iter_close(rt, it)
          return Err(e)
        }
      }
      let val = match get_prop_accessor(rt, v, "1") {
        Ok(x) => x
        Err(e) => {
          let _ = iter_close(rt, it)
          return Err(e)
        }
      }
      [k, val]
    } else {
      [v]
    }
    match call_value(rt, target, adder, cargs) {
      Ok(_) => ()
      Err(e) => {
        let _ = iter_close(rt, it)
        return Err(e)
      }
    }
    limit = limit + 1
  }
  Ok(())
}

///|
fn ch24_new_map(rt : RT, args : Array[Value]) -> Result[Value, Flow] {
  let id = new_obj(rt, "Map", proto_of(rt, "Map"))
  set_prop(rt, id, "size", VNum(0.0))
  if args.length() > 0 && is_nullish(args[0]) == false {
    // 24.1.1 step 7: Get(map,"set") BEFORE GetIterator; IsCallable is
    // checked even when the iterator turns out to be empty.
    let adder = match get_prop_accessor(rt, VObj(id), "set") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if c23_is_callable(adder) == false {
      return Err(
        FThrow(error_obj(rt, "TypeError", "Map adder is not callable")),
      )
    }
    let _ = match ch24_from_iterable(rt, VObj(id), args[0], adder, true) {
      Ok(u) => u
      Err(e) => return Err(e)
    }
  }
  ch24_sync_size(rt, id, true)
  Ok(VObj(id))
}

///|
fn ch24_new_set(rt : RT, args : Array[Value]) -> Result[Value, Flow] {
  let id = new_obj(rt, "Set", proto_of(rt, "Set"))
  set_prop(rt, id, "size", VNum(0.0))
  if args.length() > 0 && is_nullish(args[0]) == false {
    // 24.2.1 step 7: Get(set,"add") BEFORE GetIterator.
    let adder = match get_prop_accessor(rt, VObj(id), "add") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if c23_is_callable(adder) == false {
      return Err(
        FThrow(error_obj(rt, "TypeError", "Set adder is not callable")),
      )
    }
    let _ = match ch24_from_iterable(rt, VObj(id), args[0], adder, false) {
      Ok(u) => u
      Err(e) => return Err(e)
    }
  }
  ch24_sync_size(rt, id, false)
  Ok(VObj(id))
}

///|
fn ch24_new_weakmap(rt : RT, args : Array[Value]) -> Result[Value, Flow] {
  let id = new_obj(rt, "WeakMap", proto_of(rt, "WeakMap"))
  if args.length() > 0 && is_nullish(args[0]) == false {
    // 24.3.1.1: Get(map,"set") → IsCallable → AddEntriesFromIterable.
    let adder = match get_prop_accessor(rt, VObj(id), "set") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if c23_is_callable(adder) == false {
      return Err(
        FThrow(error_obj(rt, "TypeError", "WeakMap adder is not callable")),
      )
    }
    let _ = match ch24_from_iterable(rt, VObj(id), args[0], adder, true) {
      Ok(u) => u
      Err(e) => return Err(e)
    }
  }
  Ok(VObj(id))
}

///|
fn ch24_new_weakset(rt : RT, args : Array[Value]) -> Result[Value, Flow] {
  let id = new_obj(rt, "WeakSet", proto_of(rt, "WeakSet"))
  if args.length() > 0 && is_nullish(args[0]) == false {
    // 23.4.1.1 step 7: Get(set, "add") BEFORE GetIterator, and the
    // IsCallable check must happen even for an empty iterator.
    let adder = match get_prop_accessor(rt, VObj(id), "add") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if c23_is_callable(adder) == false {
      return Err(
        FThrow(error_obj(rt, "TypeError", "WeakSet adder is not callable")),
      )
    }
    let it_key = to_property_key(VSymbol("Symbol.iterator"), rt)
    let iter_fn = match get_prop_accessor(rt, args[0], it_key) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let it = match call_value(rt, args[0], iter_fn, []) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    // step 9: IteratorStepValue, then Call(adder, set, « next »).
    // An abrupt adder completion returns ? IteratorClose(iter, status).
    let mut limit : Int32 = 0
    while limit < 1000000 {
      let next = match iter_record_next(rt, it) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      let step = match call_value(rt, it, next, []) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      let done = match get_prop_accessor(rt, step, "done") {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if to_boolean(done, rt) {
        break
      }
      let v = match get_prop_accessor(rt, step, "value") {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      match call_value(rt, VObj(id), adder, [v]) {
        Ok(_) => ()
        Err(e) => {
          // 7.4.6 step 5: the original throw completion wins; the return
          // hook's own abrupt / non-object result must not mask it.
          let _ = iter_close(rt, it)
          return Err(e)
        }
      }
      limit = limit + 1
    }
  }
  Ok(VObj(id))
}

// ---------------------------------------------------------------------------
// Clause 24 entry points.

///|
fn call_ch24(
  rt : RT,
  this_v : Value,
  name : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if name == "Map.groupBy" {
    // 24.1.2.x Map.groupBy ( items, callbackfn ):
    // GroupBy with keyCoercion = collection, so the callback result is
    // used verbatim as a SameValueZero Map key (Symbol / object keys are
    // NOT coerced to property keys as in Object.groupBy).
    let items = match ch20_collect_iterable(rt, arg(args, 0)) {
      Ok(xs) => xs
      Err(e) => return Err(e)
    }
    let cb = arg(args, 1)
    if ch20_callable(cb) == false {
      return Err(
        FThrow(
          error_obj(rt, "TypeError", "Map.groupBy callback is not callable"),
        ),
      )
    }
    let mapv = match ch24_new_map(rt, []) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let mid = obj_id_of(mapv)
    let mut i = 0
    while i < items.length() {
      let key = match
        call_value(rt, VUndefined, cb, [items[i], VNum(i.to_double())]) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      let idx = ch24_pair_find(rt, mid, key)
      let found = if idx >= 0 {
        match rt.objs[mid].elems[idx + 1] {
          VObj(b) => b
          _ => -1
        }
      } else {
        -1
      }
      let arr = if found >= 0 {
        found
      } else {
        let a = new_obj(rt, "Array", proto_of(rt, "Array"))
        rt.objs[mid].elems.push(key)
        rt.objs[mid].elems.push(VObj(a))
        ch24_sync_size(rt, mid, true)
        a
      }
      rt.objs[arr].elems.push(items[i])
      i = i + 1
    }
    return Ok(mapv)
  }
  if name == "Map" {
    return ch24_new_map(rt, args)
  }
  if name == "Set" {
    return ch24_new_set(rt, args)
  }
  if name == "WeakMap" {
    return ch24_new_weakmap(rt, args)
  }
  if name == "WeakSet" {
    return ch24_new_weakset(rt, args)
  }
  if slice_str(name, 0, 14) == "Map.prototype." {
    return call_map_method(rt, this_v, slice_str(name, 14, name.length()), args)
  }
  if slice_str(name, 0, 14) == "Set.prototype." {
    return call_set_method(rt, this_v, slice_str(name, 14, name.length()), args)
  }
  if slice_str(name, 0, 18) == "WeakMap.prototype." {
    return call_weakmap_method(
      rt,
      this_v,
      slice_str(name, 18, name.length()),
      args,
    )
  }
  if slice_str(name, 0, 18) == "WeakSet.prototype." {
    return call_weakset_method(
      rt,
      this_v,
      slice_str(name, 18, name.length()),
      args,
    )
  }
  not_impl(rt, name)
}

///|
fn new_ch24(rt : RT, name : String, args : Array[Value]) -> Result[Value, Flow] {
  if name == "Map" {
    return ch24_new_map(rt, args)
  }
  if name == "Set" {
    return ch24_new_set(rt, args)
  }
  if name == "WeakMap" {
    return ch24_new_weakmap(rt, args)
  }
  if name == "WeakSet" {
    return ch24_new_weakset(rt, args)
  }
  not_impl(rt, name)
}

///|
/// 24.1 Map / 24.2 Set / 24.3 WeakMap / 24.4 WeakSet.
fn init_ch24(rt : RT) -> Unit {
  // 24.1-24.4: each collection prototype owns @@toStringTag as a
  // non-enumerable, configurable value property (Lumen strong.rs:230 /
  // weak.rs:145 set_to_string_tag(it, &proto, name)). Object.prototype
  // .toString reads it through Get(); `delete` falls back to "Object".
  let tag_key = to_property_key(VSymbol("Symbol.toStringTag"), rt)
  let keyed_protos : Array[(Int32, String)] = [
    (proto_of(rt, "Map"), "Map"),
    (proto_of(rt, "Set"), "Set"),
    (proto_of(rt, "WeakMap"), "WeakMap"),
    (proto_of(rt, "WeakSet"), "WeakSet"),
  ]
  let mut ki = 0
  while ki < keyed_protos.length() {
    let (kp, kt) = keyed_protos[ki]
    if kp >= 0 {
      set_prop(rt, kp, tag_key, VStr(kt))
      ch20_set_flags(rt, VObj(kp), tag_key, false, false, true)
    }
    ki = ki + 1
  }
  let mp = proto_of(rt, "Map")
  let mm : Array[String] = [
    "set", "get", "has", "delete", "clear", "forEach", "keys", "values", "entries",
    "getOrInsert", "getOrInsertComputed",
  ]
  let mut mi = 0
  while mi < mm.length() {
    def(rt, mp, mm[mi], "Map.prototype." + mm[mi])
    mi = mi + 1
  }
  // 24.1.3.9 / 24.2.3.10: @@iterator is the SAME function as entries/values.
  let iter_key = to_property_key(VSymbol("Symbol.iterator"), rt)
  set_prop(rt, mp, iter_key, VNative("Map.prototype.entries"))
  ch20_set_flags(rt, VObj(mp), iter_key, true, false, true)
  let map_ctor = make_native_func(rt, "Map", "Map", "Map")
  set_func_prop(rt, func_id_of(map_ctor), "groupBy", VNative("Map.groupBy"))
  ch20_set_flags(rt, map_ctor, "groupBy", true, false, true)
  set_global(rt, "Map", map_ctor)

  let stp = proto_of(rt, "Set")
  let stm : Array[String] = [
    "add", "has", "delete", "clear", "forEach", "values", "entries", "union", "intersection",
    "difference", "symmetricDifference", "isSubsetOf", "isSupersetOf", "isDisjointFrom",
  ]
  let mut sti = 0
  while sti < stm.length() {
    def(rt, stp, stm[sti], "Set.prototype." + stm[sti])
    sti = sti + 1
  }
  // 24.2.3.7: the initial value of "keys" IS %Set.prototype.values%,
  // the same function object (name "values", length 0). Installing a
  // separate VNative token made Set.prototype.keys !== values.
  // jillclimb bootstrap installs one Builtin value under several keys.
  def(rt, stp, "keys", "Set.prototype.values")
  set_prop(rt, stp, iter_key, VNative("Set.prototype.values"))
  ch20_set_flags(rt, VObj(stp), iter_key, true, false, true)
  set_global(rt, "Set", make_native_func(rt, "Set", "Set", "Set"))

  let wmp = proto_of(rt, "WeakMap")
  def(rt, wmp, "get", "WeakMap.prototype.get")
  def(rt, wmp, "set", "WeakMap.prototype.set")
  def(rt, wmp, "has", "WeakMap.prototype.has")
  def(rt, wmp, "delete", "WeakMap.prototype.delete")
  def(rt, wmp, "getOrInsert", "WeakMap.prototype.getOrInsert")
  def(rt, wmp, "getOrInsertComputed", "WeakMap.prototype.getOrInsertComputed")
  set_global(
    rt,
    "WeakMap",
    make_native_func(rt, "WeakMap", "WeakMap", "WeakMap"),
  )

  let wsp = proto_of(rt, "WeakSet")
  def(rt, wsp, "add", "WeakSet.prototype.add")
  def(rt, wsp, "has", "WeakSet.prototype.has")
  def(rt, wsp, "delete", "WeakSet.prototype.delete")
  set_global(
    rt,
    "WeakSet",
    make_native_func(rt, "WeakSet", "WeakSet", "WeakSet"),
  )
}
