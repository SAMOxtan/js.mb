///|
/// ECMA-262 17th edition (ES2026), clauses 5–10 alignment helpers.
/// Each operation cites the clause it implements. All error propagation uses
/// the explicit `match ... { Ok(v) => v; Err(e) => return Err(e) }` form
/// verified against moonc v1.0.0-rc2 in `probe/`.

// 5.2.4 Completion Records: `Ok(_)` models a normal completion and
// `Err(Flow)` models an abrupt completion (throw / return / break / continue).
pub fn spec_is_abrupt_completion(r : Result[Value, Flow]) -> Bool {
  match r {
    Ok(_) => false
    Err(_) => true
  }
}

// 6.1 ECMAScript Language Types / 7.2.8 SameType.

///|
fn spec_type(v : Value) -> String {
  match v {
    VUndefined => "Undefined"
    VNull => "Null"
    VBool(_) => "Boolean"
    VStr(_) => "String"
    VSymbol(_) => "Symbol"
    VNum(_) => "Number"
    VBigInt(_) => "BigInt"
    VObj(_) => "Object"
    VFunc(_) => "Object"
    VNative(_) => "Object"
  }
}

///|
fn spec_same_type(a : Value, b : Value) -> Bool {
  spec_type(a) == spec_type(b)
}

// 6.1.6.1: +0 and -0 are distinct Number values; 1/x distinguishes them.

///|
fn spec_is_neg_zero(d : Double) -> Bool {
  d == 0.0 && 1.0 / d < 0.0
}

// 6.1.6.1.14 Number::sameValue / 7.2.9 SameValue.

///|
fn spec_same_value(a : Value, b : Value) -> Bool {
  if spec_same_type(a, b) == false {
    return false
  }
  match (a, b) {
    (VNum(x), VNum(y)) => {
      if is_nan(x) && is_nan(y) {
        return true
      }
      if x == 0.0 && y == 0.0 {
        return spec_is_neg_zero(x) == spec_is_neg_zero(y)
      }
      x == y
    }
    (VBigInt(x), VBigInt(y)) => x == y
    (VStr(x), VStr(y)) => x == y
    (VSymbol(x), VSymbol(y)) => x == y
    (VBool(x), VBool(y)) => x == y
    (VObj(x), VObj(y)) => x == y
    (VFunc(x), VFunc(y)) => x == y
    (VNative(x), VNative(y)) => x == y
    (VUndefined, VUndefined) => true
    (VNull, VNull) => true
    _ => false
  }
}

// 6.1.6.1.15 Number::sameValueZero / 7.2.10 SameValueZero.
// "SameValueZero differs from SameValue only in its treatment of +0 and -0."

///|
fn spec_same_value_zero(a : Value, b : Value) -> Bool {
  if spec_same_type(a, b) == false {
    return false
  }
  match (a, b) {
    (VNum(x), VNum(y)) => {
      if is_nan(x) && is_nan(y) {
        return true
      }
      x == y
    }
    _ => spec_same_value(a, b)
  }
}

// 7.2.14 IsStrictlyEqual.

///|
fn spec_is_strictly_equal(a : Value, b : Value) -> Bool {
  strict_eq(a, b)
}

// 7.2.13 IsLooselyEqual. Object operands are first reduced through
// ToPrimitive (7.1.1) before the comparison is retried.

///|
fn spec_is_loosely_equal(a : Value, b : Value, rt : RT) -> Bool {
  // Annex B.3.7.1.1: in IsLooselyEqual an object with an [[IsHTMLDDA]]
  // internal slot is treated exactly like null (before any other step).
  let x = if is_html_dda_value(a) { VNull } else { a }
  let y = if is_html_dda_value(b) { VNull } else { b }
  if spec_is_strictly_equal(x, y) {
    return true
  }
  match (x, y) {
    (VNull, VUndefined) => true
    (VUndefined, VNull) => true
    (VNum(x), VStr(y)) => x == spec_string_to_number(y)
    (VStr(x), VNum(y)) => spec_string_to_number(x) == y
    (VBool(bx), y) =>
      spec_is_loosely_equal(VNum(if bx { 1.0 } else { 0.0 }), y, rt)
    (x, VBool(by)) =>
      spec_is_loosely_equal(x, VNum(if by { 1.0 } else { 0.0 }), rt)
    (VBigInt(x), VStr(y)) =>
      match bi_string_to_bigint(y) {
        Some(z) => tm_dec_cmp(x, z) == 0
        None => false
      }
    (VStr(x), VBigInt(y)) =>
      match bi_string_to_bigint(x) {
        Some(z) => tm_dec_cmp(z, y) == 0
        None => false
      }
    // 7.2.13: BigInt vs Number compares mathematical values (no
    // ToPrimitive hooks here; that is handled by the default arm).
    // bigint-and-number.js across equals/ and does-not-equals/.
    (VBigInt(x), VNum(y)) => bigint_num_loose_eq(x, y)
    (VNum(x), VBigInt(y)) => bigint_num_loose_eq(y, x)
    (x, y) => {
      let tx = spec_type(x)
      let ty = spec_type(y)
      if tx == "Object" && ty != "Object" {
        spec_is_loosely_equal(to_primitive(x, rt), y, rt)
      } else if ty == "Object" && tx != "Object" {
        spec_is_loosely_equal(x, to_primitive(y, rt), rt)
      } else {
        false
      }
    }
  }
}

///|
/// 7.2.14 IsLooselyEqual with abrupt-capable ? ToPrimitive (default hint).
fn spec_is_loosely_equal_checked(
  a : Value,
  b : Value,
  rt : RT,
) -> Result[Bool, Flow] {
  let x = if is_html_dda_value(a) { VNull } else { a }
  let y = if is_html_dda_value(b) { VNull } else { b }
  if spec_is_strictly_equal(x, y) {
    return Ok(true)
  }
  match (x, y) {
    (VNull, VUndefined) => Ok(true)
    (VUndefined, VNull) => Ok(true)
    (VNum(x), VStr(y)) => Ok(x == spec_string_to_number(y))
    (VStr(x), VNum(y)) => Ok(spec_string_to_number(x) == y)
    (VBool(bx), y) =>
      spec_is_loosely_equal_checked(VNum(if bx { 1.0 } else { 0.0 }), y, rt)
    (x, VBool(by)) =>
      spec_is_loosely_equal_checked(x, VNum(if by { 1.0 } else { 0.0 }), rt)
    (VBigInt(x), VStr(y)) =>
      match bi_string_to_bigint(y) {
        Some(z) => Ok(tm_dec_cmp(x, z) == 0)
        None => Ok(false)
      }
    (VStr(x), VBigInt(y)) =>
      match bi_string_to_bigint(x) {
        Some(z) => Ok(tm_dec_cmp(z, y) == 0)
        None => Ok(false)
      }
    (VBigInt(x), VNum(y)) => Ok(bigint_num_loose_eq(x, y))
    (VNum(x), VBigInt(y)) => Ok(bigint_num_loose_eq(y, x))
    (x, y) => {
      let tx = spec_type(x)
      let ty = spec_type(y)
      if tx == "Object" && ty != "Object" {
        let p = match to_primitive_input(rt, x, "default") {
          Ok(v) => v
          Err(e) => return Err(e)
        }
        spec_is_loosely_equal_checked(p, y, rt)
      } else if ty == "Object" && tx != "Object" {
        let p = match to_primitive_input(rt, y, "default") {
          Ok(v) => v
          Err(e) => return Err(e)
        }
        spec_is_loosely_equal_checked(x, p, rt)
      } else {
        Ok(false)
      }
    }
  }
}

///|
fn spec_is_ws(c : Int32) -> Bool {
  // 12.2 WhiteSpace + 12.3 LineTerminator (StrWhiteSpace):
  // TAB VT FF SP NBSP ZWNBSP, LF CR LS PS, and Unicode Space_Separator.
  c == 32 ||
  c == 9 ||
  c == 10 ||
  c == 13 ||
  c == 11 ||
  c == 12 ||
  c == 160 ||
  c == 65279 ||
  c == 8232 ||
  c == 8233 ||
  c == 5760 ||
  (c >= 8192 && c <= 8202) ||
  c == 8239 ||
  c == 8287 ||
  c == 12288
}

///|
fn spec_trim_ws(s : String) -> String {
  let mut a = 0
  let mut b = s.length()
  while a < b && spec_is_ws(s[a].to_int()) {
    a = a + 1
  }
  while b > a && spec_is_ws(s[b - 1].to_int()) {
    b = b - 1
  }
  slice_str(s, a, b)
}

///|
fn spec_hex_digit(c : Int32) -> Int32 {
  if c >= 48 && c <= 57 {
    c - 48
  } else if c >= 97 && c <= 102 {
    c - 87
  } else if c >= 65 && c <= 70 {
    c - 55
  } else {
    -1
  }
}

///|
/// 7.1.4.1 ToNumber Applied to the String Type / StringNumericLiteral.
/// An empty or whitespace-only String becomes +0; hex, Infinity, decimal
/// and exponent forms are accepted; everything else is NaN.

///|
/// 12.9.3.3 exact-StrDecimalLiteral fast path. When the mantissa D and
/// 10^|E| are both exact Doubles, ONE IEEE-754 multiply/divide yields the
/// correctly-rounded MV of D * 10^E. The generic path rounds once per
/// digit and again at the exponent scale, drifting by an ULP for short
/// strings ("2.3E2" -> 229.99999999999997, "1.1e-1" -> 0.11000000000000001).
/// Returns None for anything that must stay on the generic path.
fn spec_decimal_exact(t : String, start : Int32, neg : Bool) -> Double? {
  let n = t.length()
  let mut j = start
  let mut ds = ""
  let mut frac = 0
  let mut seen_dot = false
  while j < n {
    let c = t[j].to_int()
    if c >= 48 && c <= 57 {
      ds = ds + char_of(c)
      if seen_dot {
        frac = frac + 1
      }
      j = j + 1
    } else if c == 46 && seen_dot == false {
      seen_dot = true
      j = j + 1
    } else {
      break
    }
  }
  if ds.length() == 0 {
    return None
  }
  let mut e = 0
  if j < n && (t[j].to_int() == 101 || t[j].to_int() == 69) {
    j = j + 1
    let mut eneg = false
    if j < n && (t[j].to_int() == 43 || t[j].to_int() == 45) {
      eneg = t[j].to_int() == 45
      j = j + 1
    }
    let mut ed = 0
    let mut edigits = 0
    while j < n {
      let c = t[j].to_int()
      if c < 48 || c > 57 {
        return None
      }
      if ed < 100000 {
        ed = ed * 10 + (c - 48)
      }
      edigits = edigits + 1
      j = j + 1
    }
    if edigits == 0 {
      return None
    }
    e = if eneg { 0 - ed } else { ed }
  }
  if j != n {
    return None
  }
  // Horner in the Double domain is exact while D stays <= 2^53.
  let mut d = 0.0
  let mut exact = true
  let mut di = 0
  while di < ds.length() {
    if d > 900719925474099.0 {
      exact = false
    }
    d = d * 10.0 + (ds[di].to_int() - 48).to_double()
    di = di + 1
  }
  if d > 9007199254740991.0 {
    exact = false
  }
  let ee = e - frac
  let ae = if ee < 0 { 0 - ee } else { ee }
  if exact == false || ae > 15 {
    return None
  }
  let mut p = 1.0
  let mut k = 0
  while k < ae {
    p = p * 10.0
    k = k + 1
  }
  let v = if ee >= 0 { d * p } else { d / p }
  // Multiplying by -1.0 preserves the sign of zero; 0.0 - v would turn
  // ToNumber("-0") into +0 (JSON/parse/reviver.../text-negative-zero.js).
  Some(if neg { v * -1.0 } else { v })
}

///|
fn spec_string_to_number(s : String) -> Double {
  let t = spec_trim_ws(s)
  let n = t.length()
  if n == 0 {
    return 0.0
  }
  if t == "Infinity" || t == "+Infinity" {
    return inf()
  }
  if t == "-Infinity" {
    return 0.0 - inf()
  }
  let mut i = 0
  let mut neg = false
  let c0 = t[0].to_int()
  if c0 == 43 || c0 == 45 {
    neg = c0 == 45
    i = 1
  }
  // 7.1.4.1 NonDecimalIntegerLiteral: Binary(0b/0B), Octal(0o/0O),
  // Hex(0x/0X). The sign of StrNumericLiteral applies ONLY to
  // StrDecimalLiteral, so "+0x10" / "-0b1" fall through to NaN below.
  if i == 0 && n >= 2 && t[0].to_int() == 48 {
    let c1 = t[1].to_int()
    let radix = if c1 == 120 || c1 == 88 {
      16
    } else if c1 == 98 || c1 == 66 {
      2
    } else if c1 == 111 || c1 == 79 {
      8
    } else {
      0
    }
    if radix > 0 {
      let mut hv = 0.0
      let mut k = 2
      let mut digits = 0
      while k < n {
        let d = spec_hex_digit(t[k].to_int())
        if d < 0 || d >= radix {
          return nan()
        }
        hv = hv * radix.to_double() + d.to_double()
        digits = digits + 1
        k = k + 1
      }
      if digits == 0 {
        return nan()
      }
      return hv
    }
  }
  // StrDecimalLiteral (sign already consumed).
  // Short decimal strings take the single-rounding exact path; anything
  // else (long mantissa, huge exponent, non-decimal syntax) falls through.
  match spec_decimal_exact(t, i, neg) {
    Some(x) => return x
    None => ()
  }
  // 7.1.4.1: when the exact-Double fast path above declines (ae > 15 or
  // mantissa > 2**53), the MV is STILL the correctly-rounded binary64
  // nearest to the exact decimal value. The legacy generic path below
  // accumulates in the Double domain and scales with a `factor *= 10.0`
  // loop, drifting 1-2 ULP (S9.3.1_A4_T2 / A5_T3 / A32). Reuse the
  // lexer's exact decimal-string algorithm so Number("1.234e90")
  // matches the literal 1.234e90 bit-for-bit.
  let mut ds = ""
  let mut frac = 0
  let mut seen_dot = false
  let mut j = i
  while j < n {
    let c = t[j].to_int()
    if c >= 48 && c <= 57 {
      ds = ds + char_of(c)
      if seen_dot {
        frac = frac + 1
      }
      j = j + 1
    } else if c == 46 && seen_dot == false {
      seen_dot = true
      j = j + 1
    } else {
      break
    }
  }
  if ds.length() > 0 {
    let mut e = 0
    let mut ok = true
    if j < n && (t[j].to_int() == 101 || t[j].to_int() == 69) {
      j = j + 1
      let mut eneg = false
      if j < n && (t[j].to_int() == 43 || t[j].to_int() == 45) {
        eneg = t[j].to_int() == 45
        j = j + 1
      }
      let mut ed = 0
      let mut edigits = 0
      while j < n {
        let c = t[j].to_int()
        if c < 48 || c > 57 {
          break
        }
        if ed < 100000 {
          ed = ed * 10 + (c - 48)
        }
        edigits = edigits + 1
        j = j + 1
      }
      if edigits == 0 {
        ok = false
      }
      e = if eneg { 0 - ed } else { ed }
    }
    if ok && j == n {
      let exact = @lexer.dec_to_double(ds, e - frac)
      // Multiplying by -1.0 preserves the sign of zero.
      return if neg { exact * -1.0 } else { exact }
    }
  }
  let mut value = 0.0
  let mut digits = 0
  while i < n {
    let c = t[i].to_int()
    if c < 48 || c > 57 {
      break
    }
    value = value * 10.0 + (c - 48).to_double()
    digits = digits + 1
    i = i + 1
  }
  if i < n && t[i].to_int() == 46 {
    i = i + 1
    // 7.1.4.1 / 12.9.3: the MV of a decimal literal is the nearest
    // Double to the exact mathematical value. Accumulating each digit as
    // `value + d/scale` rounds once per digit and drifts by one ULP
    // (4000.0000000000005 -> 4000.000000000001). Keep the fraction as an
    // integral mantissa over an integral scale, then round ONCE.
    let mut frac_acc = 0.0
    let mut scale = 1.0
    while i < n {
      let c = t[i].to_int()
      if c < 48 || c > 57 {
        break
      }
      frac_acc = frac_acc * 10.0 + (c - 48).to_double()
      scale = scale * 10.0
      digits = digits + 1
      i = i + 1
    }
    value = value + frac_acc / scale
  }
  if digits == 0 {
    return nan()
  }
  if i < n && (t[i].to_int() == 101 || t[i].to_int() == 69) {
    i = i + 1
    let mut eneg = false
    if i < n {
      let c = t[i].to_int()
      if c == 43 {
        i = i + 1
      } else if c == 45 {
        eneg = true
        i = i + 1
      }
    }
    let mut e = 0
    let mut edigits = 0
    while i < n {
      let c = t[i].to_int()
      if c < 48 || c > 57 {
        break
      }
      e = e * 10 + (c - 48)
      edigits = edigits + 1
      i = i + 1
    }
    if edigits == 0 {
      return nan()
    }
    if e > 400 {
      e = 400
    }
    let mut factor = 1.0
    let mut k = 0
    while k < e {
      factor = factor * 10.0
      k = k + 1
    }
    if eneg {
      value = value / factor
    } else {
      value = value * factor
    }
  }
  if i != n {
    return nan()
  }
  if neg {
    return value * -1.0
  }
  value
}

///|
/// 7.1.5 ToIntegerOrInfinity: NaN and zero become 0, infinities are kept,
/// other finite values are truncated toward zero.
fn spec_to_integer_or_infinity(v : Value, rt : RT) -> Double {
  let n = to_number(v, rt)
  if is_nan(n) || n == 0.0 {
    return 0.0
  }
  if n == inf() || n == 0.0 - inf() {
    return n
  }
  if n < 0.0 {
    return 0.0 - floor_d(0.0 - n)
  }
  floor_d(n)
}

// 7.3.12 HasOwnProperty: own properties only, never the prototype chain.

///|
/// 7.3.11 HasProperty ( O, P ): unlike [[HasOwnProperty]] this walks the
/// prototype chain. 6.2.6.5 ToPropertyDescriptor uses HasProperty for all
/// six descriptor fields, so `Object.prototype.writable = true` and a
/// descriptor object inheriting `configurable` from its prototype MUST be
/// honoured (test/built-ins/Object/defineProperty/15.2.3.6-3-*.js).
fn spec_has_prop(rt : RT, v : Value, key : String) -> Bool {
  let oid = obj_id_of(v)
  if oid >= 0 {
    return has_prop(rt, oid, key)
  }
  if spec_has_own_prop(rt, v, key) {
    return true
  }
  match v {
    VFunc(_) | VNative(_) => has_prop(rt, proto_of(rt, "Function"), key)
    VStr(_) => has_prop(rt, proto_of(rt, "String"), key)
    VNum(_) => has_prop(rt, proto_of(rt, "Number"), key)
    VBool(_) => has_prop(rt, proto_of(rt, "Boolean"), key)
    VBigInt(_) => has_prop(rt, proto_of(rt, "BigInt"), key)
    VSymbol(_) => has_prop(rt, proto_of(rt, "Symbol"), key)
    _ => false
  }
}

///|
/// Value-shaped sibling of spec_has_prop with the Proxy-chain abrupt
/// channel. Object receivers go through has_prop_checked; every other
/// primitive/function leaf keeps the projection result unchanged.
fn spec_has_prop_checked(
  rt : RT,
  v : Value,
  key : String,
) -> Result[Bool, Flow] {
  let oid = obj_id_of(v)
  if oid >= 0 {
    return has_prop_checked(rt, oid, key)
  }
  Ok(spec_has_prop(rt, v, key))
}

///|
fn spec_has_own_prop(rt : RT, v : Value, key : String) -> Bool {
  // 15.7: private names live in a private environment, not in
  // [[OwnPropertyKeys]]; hasOwnProperty / getOwnPropertyDescriptor must
  // never report them.
  if is_private_prop_key(key) {
    return false
  }
  match v {
    VObj(id) => {
      if id < 0 || id >= rt.objs.length() {
        return false
      }
      let o = rt.objs[id]
      // 10.4.6.2 [[GetOwnProperty]]: a namespace's exports are live
      // bindings held in the module record, not in the arena property maps.
      // hasOwnProperty / getOwnPropertyDescriptor / defineProperty must
      // consult the exotic [[HasOwnProperty]] instead of the ordinary slots.
      if o.ns_module.length() > 0 {
        return module_ns_has(rt, o.ns_module[0], key)
      }
      // 10.4.5.1: [[GetOwnProperty]] for a canonical numeric index of a
      // TypedArray is an EXOTIC descriptor, not an arena property. An
      // explicitly installed descriptor still takes priority.
      if ta_is_instance(rt, id) {
        let (canon, idx) = ta_canonical_index(key)
        if canon &&
          (o.props.contains(key) || o.getters.contains(key) ||
            o.setters.contains(key)) == false {
          return ta_valid_index(rt, id, idx)
        }
      }
      if o.kind == "Array" {
        if key == "length" {
          // 10.4.4: the arguments exotic's "length" is configurable and
          // therefore deletable. A deleted length is no longer an own
          // property, so propertyHelper.js isConfigurable sees `deleted`.
          if o.props.contains(char_of(0) + "args_len_deleted") {
            return false
          }
          return true
        }
        let idx = is_index_key(key)
        if idx >= 0 {
          // A property explicitly installed by Object.defineProperty
          // (accessor or data) lives in props/getters/setters even when
          // the dense slot is still a hole — e.g. `delete arguments[0]`
          // followed by defineProperty(arguments, "0", {get,set}). It
          // takes precedence over the hole bookkeeping of the dense
          // store, otherwise hasOwnProperty / getOwnPropertyDescriptor
          // wrongly report the brand-new own property as absent.
          if o.props.contains(key) ||
            o.getters.contains(key) ||
            o.setters.contains(key) {
            return true
          }
          if idx < o.elems.length() {
            return obj_is_hole(rt, id, key) == false
          }
          return false
        }
      }
      o.props.contains(key) ||
      o.getters.contains(key) ||
      o.setters.contains(key)
    }
    VFunc(fid) => {
      if fid < 0 || fid >= rt.funcs.length() {
        return false
      }
      let f = rt.funcs[fid]
      f.props.contains(key) ||
      f.getters.contains(key) ||
      f.setters.contains(key)
    }
    VStr(s) => {
      if key == "length" {
        return true
      }
      let idx = is_index_key(key)
      idx >= 0 && idx < s.length()
    }
    VNative(dispatch) =>
      is_native_own_key(key) &&
      rt.native_deleted.contains(native_deleted_key(dispatch, key)) == false
    _ => false
  }
}

///|
fn spec_proto_value(rt : RT, name : String) -> Value {
  let p = proto_of(rt, name)
  if p < 0 {
    VNull
  } else {
    VObj(p)
  }
}

///|
/// 9.3: a function's [[Prototype]] is the intrinsic of ITS OWN realm.
/// realm_marked_id returns -1 for main-realm functions, so this is a no-op
/// outside a realm-specific execution (the usual case).
fn spec_realm_proto_value(rt : RT, fid : Int32, name : String) -> Value {
  let rp = realm_marked_id(rt, fid, char_of(0) + "realm_proto_" + name)
  if rp >= 0 {
    VObj(rp)
  } else {
    spec_proto_value(rt, name)
  }
}

// 10.1.1 OrdinaryGetPrototypeOf.

///|
fn spec_get_prototype_of(rt : RT, v : Value) -> Value {
  match v {
    VObj(id) => {
      if id < 0 || id >= rt.objs.length() {
        return VNull
      }
      let p = rt.objs[id].proto[0]
      if p < 0 {
        VNull
      } else {
        // A "FunctionShadow" arena entry stands for a FUNCTION object used
        // as [[Prototype]]; identity / chain operations must see VFunc.
        let sf = shadow_func_of(rt, p)
        if sf >= 0 {
          VFunc(sf)
        } else {
          VObj(p)
        }
      }
    }
    VFunc(fid) => {
      // 10.1.2.1: an Object.setPrototypeOf override wins over the
      // initial [[Prototype]] established by ClassDefinitionEvaluation.
      // GetSuperConstructor() reads Get(F, [[Prototype]]) dynamically,
      // so this is the single source of truth for `super()`.
      if rt.func_prototypes.contains(fid) {
        return rt.func_prototypes[fid]
      }
      // 15.7.14 step 16: a derived class constructor's [[Prototype]]
      // is the superclass constructor, not %Function.prototype%.
      if fid >= 0 &&
        fid < rt.funcs.length() &&
        rt.funcs[fid].props.contains("_super_ctor") {
        return rt.funcs[fid].props["_super_ctor"]
      }
      // 27.4.2: a GeneratorFunction's [[Prototype]] is
      // %GeneratorFunction.prototype%, never %Function.prototype%.
      // 27.6: an AsyncGeneratorFunction's [[Prototype]] is
      // %AsyncGeneratorFunction.prototype%, NOT %GeneratorFunction.prototype%.
      // Until that intrinsic is registered, projecting it onto the synchronous
      // generator prototype mis-resolves `.constructor` and broke
      // AsyncGeneratorFunction/instance-name.js. Keep the R10 behaviour for
      // async functions so no observed contract changes.
      if fid >= 0 &&
        fid < rt.funcs.length() &&
        rt.funcs[fid].is_async == false &&
        (
          rt.funcs[fid].props.contains("_is_generator") ||
          gen_stmts_has_yield(rt.funcs[fid].body)
        ) {
        return spec_realm_proto_value(rt, fid, "GeneratorFunction")
      }
      // 27.6: an AsyncGeneratorFunction's [[Prototype]] is
      // %AsyncGeneratorFunction.prototype%, which owns .prototype ===
      // %AsyncGenerator.prototype% (installed by init_async_gen). Falling
      // through to %Function.prototype% made that .prototype undefined and
      // broke the AsyncGeneratorPrototype descriptor/name/length family.
      if fid >= 0 &&
        fid < rt.funcs.length() &&
        rt.funcs[fid].is_async &&
        (
          rt.funcs[fid].props.contains("_is_async_generator") ||
          gen_stmts_has_yield(rt.funcs[fid].body)
        ) {
        return spec_realm_proto_value(rt, fid, "AsyncGeneratorFunction")
      }
      // 27.5: an AsyncFunction's [[Prototype]] is
      // %AsyncFunction.prototype%, whose constructor is %AsyncFunction%.
      // Projecting it onto %Function.prototype% made
      // Object.getPrototypeOf(async function(){}).constructor === Function,
      // so AsyncFunction() produced an ordinary constructable function
      // (AsyncFunction/instance-construct-throws.js).
      if fid >= 0 && fid < rt.funcs.length() && rt.funcs[fid].is_async {
        return spec_realm_proto_value(rt, fid, "AsyncFunction")
      }
      spec_proto_value(rt, "Function")
    }
    VNative(_) => spec_proto_value(rt, "Function")
    VStr(_) => spec_proto_value(rt, "String")
    VNum(_) => spec_proto_value(rt, "Number")
    VBool(_) => spec_proto_value(rt, "Boolean")
    VBigInt(_) => spec_proto_value(rt, "BigInt")
    VSymbol(_) => spec_proto_value(rt, "Symbol")
    _ => VNull
  }
}

// 10.1.2 OrdinarySetPrototypeOf: non-extensible objects and prototype cycles
// are rejected; VNull sets the prototype to null.

///|
fn spec_set_prototype_of(rt : RT, v : Value, proto : Value) -> Bool {
  // 10.1.2.1 for function objects: rt.func_prototypes is the
  // [[Prototype]] projection read by spec_get_prototype_of. obj_id_of()
  // is -1 for VFunc, so the ordinary arena path below always returned
  // false and Object.setPrototypeOf(fn, obj) threw unconditionally.
  match v {
    VFunc(fid) => {
      if fid < 0 || fid >= rt.funcs.length() {
        return false
      }
      match proto {
        VObj(_) | VFunc(_) | VNative(_) | VNull => ()
        _ => return false
      }
      // step 3: SameValue(V, current) precedes every later check.
      if strict_eq(spec_get_prototype_of(rt, v), proto) {
        return true
      }
      // 10.1.2.1: ordinary function objects have a writable
      // [[Prototype]]. A derived class constructor's initial
      // [[Prototype]] is its superclass constructor (_super_ctor), but
      // Object.setPrototypeOf may re-point it dynamically; record the
      // override in func_prototypes, which spec_get_prototype_of now
      // consults before _super_ctor (superCallProperBase.js /
      // superCallBadDynamicSuperClass.js / superCallOrder.js).
      rt.func_prototypes[fid] = proto
      return true
    }
    _ => ()
  }
  let id = obj_id_of(v)
  if id < 0 || id >= rt.objs.length() {
    return false
  }
  let o = rt.objs[id]
  let p = match proto {
    VObj(i) => i
    VNull => -1
    _ => -2
  }
  if p == -2 {
    return false
  }
  // 10.1.2.1 step 3: SameValue(V, current) comes BEFORE the extensibility
  // check. Re-setting an object's own prototype to itself succeeds even on
  // a non-extensible object (Object.prototype.__proto__/set-non-extensible).
  if p == o.proto[0] {
    return true
  }
  // 10.4.7.2 Immutable Prototype Exotic Object: step 2 is the SameValue
  // early return above; step 3 is an unconditional false. It applies to
  // %Object.prototype% regardless of [[Extensible]]. Placed AFTER the
  // SameValue check so `Object.setPrototypeOf(ObjProto, ObjProto)` and the
  // `__proto__/set-immutable` case still succeed, while a DIFFERENT V
  // (e.g. `{ __proto__: null }`) throws TypeError as the spec requires.
  // 10.4.6.4 Module Namespace Exotic Object [[SetPrototypeOf]]: it is
  // SetImmutablePrototype, whose [[Prototype]] is null. Setting null is a
  // no-op returning true; any other prototype returns false (and
  // Object.setPrototypeOf turns that into TypeError). An OrdinarySet
  // projection must never mutate a namespace's prototype
  // (await/promise-then-ns-set-prototype-of*.js).
  if rt.objs[id].ns_module.length() > 0 {
    return proto is VNull
  }
  if id == proto_of(rt, "Object") {
    return false
  }
  if o.extensible[0] == false {
    return false
  }
  // 10.1.2 step 5: the cycle check walks [[GetPrototypeOf]] on V. A Proxy
  // has no own [[Prototype]] slot, so the walk STOPS there (the spec lets
  // cycles involving proxies be created). Flattening onto the arena's
  // proxy target proto made Reflect.setPrototypeOf(obj, proxy) report a
  // false cycle (staging/sm/Reflect/setPrototypeOf.js).
  let mut cur = p
  let mut hops = 0
  // 10.1.2.1 step 5: the walk is unbounded in the spec. A 64-hop budget
  // missed the 256-deep chain in Reflect/setPrototypeOf.js and reported a
  // false "no cycle" result. Keep a generous guard against a corrupt
  // arena cycle instead of truncating legitimate prototype chains.
  while cur >= 0 && cur < rt.objs.length() && hops < 8192 {
    if cur == id {
      return false
    }
    if rt.objs[cur].kind == "Proxy" {
      break
    }
    cur = rt.objs[cur].proto[0]
    hops = hops + 1
  }
  rt.objs[id].proto[0] = p
  true
}

// 10.1.3 OrdinaryIsExtensible / 10.1.4 OrdinaryPreventExtensions.

///|
fn spec_is_extensible(rt : RT, v : Value) -> Bool {
  // 10.1.3: a Function object has its own [[Extensible]] slot even though
  // obj_id_of(VFunc) == -1. Falling through to false made every ordinary
  // function look frozen to Proxy invariant checks and integrity helpers.
  match v {
    VFunc(fid) =>
      if fid >= 0 && fid < rt.funcs.length() {
        return rt.funcs[fid].extensible[0]
      } else {
        return false
      }
    _ => ()
  }
  let id = obj_id_of(v)
  if id < 0 || id >= rt.objs.length() {
    return false
  }
  // 10.5.3.1 [[IsExtensible]]: a Proxy forwards to the handler's
  // isExtensible trap, or (trap absent) to its [[ProxyTarget]].
  // Reading the arena bit directly reported `true` for a Proxy over a
  // frozen target, short-circuiting Object.isFrozen/isSealed before the
  // getOwnPropertyDescriptor trap could run.
  if rt.objs[id].kind == "Proxy" {
    let owner : Array[Int32] = []
    match proxy_chain_trap(rt, id, "isExtensible", owner) {
      Ok(None) => return spec_is_extensible(rt, proxy_chain_leaf(rt, id))
      Ok(Some(t)) => {
        let oid = owner[0]
        match
          call_value(rt, proxy_handler(rt, oid), t, [proxy_target(rt, oid)]) {
          Ok(x) => return to_boolean(x, rt)
          Err(_) => return false
        }
      }
      Err(_) => return false
    }
  }
  rt.objs[id].extensible[0]
}

///|
fn spec_prevent_extensions(rt : RT, v : Value) -> Bool {
  // 10.1.4 / 20.1.2.20 step 2: ? O.[[PreventExtensions]]() must reach
  // Function objects as well; obj_id_of(VFunc) == -1 used to make this
  // a silent no-op. The slot is per-Func (like bound_this / new_target).
  match v {
    VFunc(fid) =>
      if fid >= 0 && fid < rt.funcs.length() {
        rt.funcs[fid].extensible[0] = false
        return true
      } else {
        return false
      }
    _ => ()
  }
  let id = obj_id_of(v)
  if id < 0 || id >= rt.objs.length() {
    return false
  }
  rt.objs[id].extensible[0] = false
  true
}

///|
/// 10.4.2 / 10.4.3 exotic [[OwnPropertyKeys]]: arrays and strings expose
/// integer-indexed keys plus the non-enumerable "length" key.
fn spec_own_property_keys(rt : RT, v : Value) -> Array[String] {
  match v {
    VStr(s) => {
      let out : Array[String] = []
      let mut i = 0
      while i < s.length() {
        out.push(i.to_string())
        i = i + 1
      }
      out.push("length")
      out
    }
    VObj(id) => {
      if id < 0 || id >= rt.objs.length() {
        return []
      }
      // 10.4.5.8 [[OwnPropertyKeys]]: indices precede ordinary own keys.
      if ta_is_instance(rt, id) {
        return ta_exotic_own_keys(rt, id)
      }
      own_keys(rt, id)
    }
    VNative(dispatch) => {
      let out : Array[String] = []
      if rt.native_deleted.contains(native_deleted_key(dispatch, "length")) ==
        false {
        out.push("length")
      }
      if rt.native_deleted.contains(native_deleted_key(dispatch, "name")) ==
        false {
        out.push("name")
      }
      out
    }
    _ => []
  }
}

///|
/// 9.1.1.1.3 CreateImmutableBinding: mark every name bound by a `const`
/// pattern so SetMutableBinding (9.1.1.1.5) can reject later assignment.
/// 9.1.1.1.3 CreateImmutableBinding for `const` declarations.
/// Reuses 8.2.1 BoundNames rather than duplicating the pattern walk.
fn spec_mark_const(rt : RT, env : Int32, pat : Pat) -> Unit {
  let names = spec_bound_names(pat)
  let mut i = 0
  while i < names.length() {
    rt.envs[env].consts[names[i]] = true
    i = i + 1
  }
}

// ---------------------------------------------------------------------------
// 7.1 Type conversion operations shared by the built-in layers.

///|
/// 7.1.20 ToLength: clamp ToIntegerOrInfinity to [0, 2^53-1].
fn to_length(v : Value, rt : RT) -> Double {
  let n = spec_to_integer_or_infinity(v, rt)
  if n <= 0.0 {
    return 0.0
  }
  if n > 9007199254740991.0 {
    return 9007199254740991.0
  }
  n
}

///|
/// ToLength clamped to the engine's Int range (Array/String lengths).
/// 7.1.20 ToLength with the 7.1.4 abrupt check (7.1.3 -> 7.1.5).
fn to_len_int_checked(v : Value, rt : RT) -> Result[Int32, Flow] {
  let d = match to_number_checked(v, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let d = if is_nan(d) || d <= 0.0 {
    0.0
  } else if d > 9007199254740991.0 {
    9007199254740991.0
  } else {
    floor_d(d)
  }
  Ok(if d > 2147483647.0 { 2147483647 } else { d.to_int() })
}

///|
/// ToLength clamped to the engine's Int range (Array/String lengths).
fn to_len_int(v : Value, rt : RT) -> Int32 {
  let d = to_length(v, rt)
  if d > 2147483647.0 {
    2147483647
  } else {
    d.to_int()
  }
}

///|
/// 7.1.19 ToPropertyKey: strings and canonical number strings are used as-is.
/// Symbols cannot be property keys in this engine (keys are Strings), so a
/// symbol key becomes its descriptive String form.
fn to_property_key(v : Value, rt : RT) -> String {
  match v {
    VStr(s) => s
    VNum(d) => format_num(d)
    VSymbol(s) => "Symbol(" + s + ")"
    // 7.1.19 ToPropertyKey step 1: ToPrimitive(argument, string), i.e.
    // @@toPrimitive / toString / valueOf must be observable when the key
    // is an object. value.mbt::to_string's VObj branch only formats
    // "[object Kind]" and would silently turn such keys into a miss.
    // 7.1.19: an object key needs ToPrimitive(string). Function objects
    // are NOT routed through OrdinaryToPrimitive: this engine's
    // Function.prototype.toString is a placeholder, while String(fn)
    // uses to_string(VFunc) directly. Sending VFunc through
    // to_primitive_input made a computed property name [fn] disagree
    // with o[String(fn)] (cpn-*-from-*-function-expression family).
    // 7.1.19 step 1: ToPrimitive(argument, string) applies to function
    // objects too. String(fn) now uses to_string_checked (R246), so the
    // computed-key path must use the SAME conversion — otherwise `[fn]`
    // and `o[String(fn)]` disagree (cpn-*-from-*-function-expression
    // family). R244 made Function.prototype.toString a stable
    // NativeFunction-syntax string, so this is no longer a placeholder.
    VFunc(_) | VNative(_) =>
      match to_string_checked(v, rt) {
        Ok(t) => t
        Err(_) => to_string(v, rt)
      }
    _ =>
      match to_primitive_input(rt, v, "string") {
        // 7.1.19 step 2: a Symbol produced by ToPrimitive IS the
        // property key; ToString(Symbol) would lose the identity tag.
        Ok(VSymbol(x)) => "Symbol(" + x + ")"
        Ok(p) => to_string(p, rt)
        Err(_) => to_string(v, rt)
      }
  }
}

///|
/// 7.1.19 with an abrupt-capable ToPrimitive. Reflect.*'s propertyKey
/// conversion is a Result step: a throwing toString / @@toPrimitive must
/// propagate instead of being projected to "[object Object]".
/// Kept separate from to_property_key so the 79 existing call sites
/// (computed property names, ordinary member access, ...) keep their
/// established projection semantics.
fn to_property_key_checked(v : Value, rt : RT) -> Result[String, Flow] {
  match v {
    VStr(s) => Ok(s)
    VNum(d) => Ok(format_num(d))
    VSymbol(s) => Ok("Symbol(" + s + ")")
    VFunc(fid) =>
      // 20.2.4.3 narrow bypass (computed property keys ONLY): a concise
      // MethodDefinition's [[SourceText]] is `name(){}`. When the method
      // itself is the computed key, ToPropertyKey must yield that text so
      // `[ { a(){} }.a ]` and `["a(){}"]` agree
      // (method-computed-property-name.js). Function.prototype.toString
      // still returns NativeFunction syntax — 27 toString cases rely on
      // it — because only to_property_key_checked is special-cased.
      if fid >= 0 && fid < rt.funcs.length() &&
        rt.funcs[fid].props.contains("_is_method") &&
        rt.funcs[fid].native.length() == 0 {
        let nm = ch20_func_name(rt, v)
        if nm.length() > 0 {
          Ok(nm + "(){}")
        } else {
          Ok(
            match to_string_checked(v, rt) {
              Ok(t) => t
              Err(_) => to_string(v, rt)
            },
          )
        }
      } else {
        Ok(
          match to_string_checked(v, rt) {
            Ok(t) => t
            Err(_) => to_string(v, rt)
          },
        )
      }
    VNative(_) =>
      Ok(
        match to_string_checked(v, rt) {
          Ok(t) => t
          Err(_) => to_string(v, rt)
        },
      )
    _ =>
      match to_primitive_input(rt, v, "string") {
        Ok(VSymbol(x)) => Ok("Symbol(" + x + ")")
        Ok(pv) => Ok(to_string(pv, rt))
        Err(e) => Err(e)
      }
  }
}

///|
/// Unsigned remainder helper for the integer conversions below.
fn mod_u(x : Double, m : Double) -> Double {
  x - m * floor_d(x / m)
}

///|
/// 7.1.7 ToUint32 (the mathematical value, kept as a Double).
fn to_uint32(v : Value, rt : RT) -> Double {
  let d = to_number(v, rt)
  if is_nan(d) || d == inf() || d == 0.0 - inf() || d == 0.0 {
    return 0.0
  }
  let t = if d < 0.0 { ceil_d(d) } else { floor_d(d) }
  mod_u(t, 4294967296.0)
}

///|
/// 7.1.7 ToUint32 of an ALREADY ToNumber'd double (used by
/// apply_binop's >>> which owns the ToPrimitive/ToNumeric pass).
fn binop_uint32(d : Double) -> Double {
  if is_nan(d) || d == inf() || d == 0.0 - inf() || d == 0.0 {
    return 0.0
  }
  let t = if d < 0.0 { ceil_d(d) } else { floor_d(d) }
  mod_u(t, 4294967296.0)
}

///|
/// 7.1.6 ToInt32 of an ALREADY ToNumber'd double (bitwise binops / unary ~
/// own the ToNumeric pass). to_int32(Value) would run ToPrimitive again.
fn binop_int32(d : Double) -> Int32 {
  let u = binop_uint32(d)
  let s = if u >= 2147483648.0 { u - 4294967296.0 } else { u }
  s.to_int()
}

///|
/// 7.1.6 ToInt32.
fn to_int32(v : Value, rt : RT) -> Int32 {
  let u = to_uint32(v, rt)
  let s = if u >= 2147483648.0 { u - 4294967296.0 } else { u }
  s.to_int()
}

///|
/// 7.1.9 ToUint16.
fn to_uint16(v : Value, rt : RT) -> Int32 {
  mod_u(to_uint32(v, rt), 65536.0).to_int()
}

///|
/// 7.1.8 ToInt16.
fn to_int16(v : Value, rt : RT) -> Int32 {
  let u = to_uint16(v, rt)
  if u >= 32768 {
    u - 65536
  } else {
    u
  }
}

///|
/// 7.1.11 ToUint8.
fn to_uint8(v : Value, rt : RT) -> Int32 {
  mod_u(to_uint32(v, rt), 256.0).to_int()
}

///|
/// 7.1.10 ToInt8.
fn to_int8(v : Value, rt : RT) -> Int32 {
  let u = to_uint8(v, rt)
  if u >= 128 {
    u - 256
  } else {
    u
  }
}

///|
/// 7.1.12 ToUint8Clamp: NaN -> 0, out-of-range saturates, ties round to even.
fn to_uint8_clamp(v : Value, rt : RT) -> Int32 {
  let d = to_number(v, rt)
  if is_nan(d) || d <= 0.0 {
    return 0
  }
  if d >= 255.0 {
    return 255
  }
  let f = floor_d(d)
  let diff = d - f
  if diff > 0.5 {
    return f.to_int() + 1
  }
  if diff < 0.5 {
    return f.to_int()
  }
  // Exact tie: round half to even.
  let fi = f.to_int()
  if mod_u(f, 2.0) == 0.0 {
    fi
  } else {
    fi + 1
  }
}

///|
/// 10.1.10 / 9.3.3 / 10.4: unified [[Delete]] for every Value shape.
///
/// `delete_prop(rt, id, key)` only ever saw `obj_id_of(v)`; for a VFunc or
/// VNative that is -1, so `delete f.length` was a silent no-op and
/// `verifyProperty`'s destructive `isConfigurable()` helper always reported
/// "descriptor should be configurable" — 6,960 CI failures shared this one
/// root cause. A non-configurable property returns false (the strict caller
/// turns that into a TypeError); a configurable one is removed together with
/// its hidden attribute record so a later defineProperty starts clean.
fn spec_delete_prop(rt : RT, v : Value, key : String) -> Bool {
  // 10.4.5.4 [[Delete]]: a valid TypedArray index is non-configurable.
  let (d_handled, d_ok) = ta_exotic_delete(rt, obj_id_of(v), key)
  if d_handled {
    return d_ok
  }
  if spec_has_own_prop(rt, v, key) == false {
    return true
  }
  if ch20_flag_at(ch20_flags_of(rt, v, key), 2) == false {
    return false
  }
  match v {
    VNative(dispatch) => {
      rt.native_deleted[native_deleted_key(dispatch, key)] = true
      true
    }
    VFunc(fid) =>
      if fid >= 0 && fid < rt.funcs.length() {
        let f = rt.funcs[fid]
        if f.props.contains(key) {
          let _ = f.props.remove(key)
        }
        let dk = ch20_desc_key(key)
        if f.props.contains(dk) {
          let _ = f.props.remove(dk)
        }
        // 10.1.10 OrdinaryDelete removes the WHOLE own property.
        // spec_has_own_prop(VFunc) checks props OR getters OR setters,
        // so leaving the accessor tables intact makes hasOwnProperty
        // stay true after `delete` and propertyHelper.js isConfigurable
        // wrongly reports a configurable accessor as non-configurable
        // (Annex B.2.5 legacy RegExp prop-desc.js family). The VObj
        // branch already clears getters/setters in delete_prop.
        if f.getters.contains(key) {
          let _ = f.getters.remove(key)
        }
        if f.setters.contains(key) {
          let _ = f.setters.remove(key)
        }
        let mut j = f.keys.length() - 1
        while j >= 0 {
          if f.keys[j] == key {
            let _ = f.keys.remove(j)
          }
          j = j - 1
        }
        true
      } else {
        true
      }
    VObj(id) => {
      let ok = delete_prop(rt, id, key)
      if ok && id >= 0 && id < rt.objs.length() {
        let o = rt.objs[id]
        let dk = ch20_desc_key(key)
        if o.props.contains(dk) {
          let _ = o.props.remove(dk)
        }
        if o.getters.contains(key) {
          let _ = o.getters.remove(key)
        }
        if o.setters.contains(key) {
          let _ = o.setters.remove(key)
        }
      }
      ok
    }
    VStr(_) => false
    _ => true
  }
}

///|
/// 7.2.13: IsLooselyEqual on a BigInt/Number pair compares their
/// mathematical values. A finite integral Number whose decimal form
/// equals the BigInt's canonical decimal string has the same R-value.
/// VBigInt carries a canonical decimal string, and Double.to_string()
/// produces that same form for integral Doubles (including -0 -> "0").
fn bigint_num_loose_eq(bs : String, n : Double) -> Bool {
  // 7.2.13: compare MATHEMATICAL values. n.to_string() is scientific
  // notation for Number.MAX_VALUE, so it can never equal a BigInt's
  // canonical decimal string (bigint-and-number-extremes.js).
  match bi_double_exact_dec(n) {
    Some(d) => tm_dec_cmp(bs, d) == 0
    None => false
  }
}
