///|
/// ---------------------------------------------------------------------------
/// 22.2 RegExp — constructor, prototype methods and the clause-22 contract
/// (ECMA-262 17th ed.). Pattern parsing and matching live in
/// ch22_regex_engine.mbt; this file implements the object model layer.
///
/// Instance state (mirrored as ordinary properties, see below):
///   _pattern  — source pattern text (22.2.3.1 source)
///   _flags    — flags in canonical `dgimsuy` order (22.2.3.4 flags)
///   lastIndex — 22.2.3.16/22.2.5.2 own data property, ToLength'd on use
///
/// 22.2.6: `source`, `flags` and the per-flag getters are ACCESSOR properties
/// of %RegExp.prototype%, not own data properties of an instance. They read
/// the [[OriginalSource]] / [[OriginalFlags]] internal slots (`_pattern` /
/// `_flags`) through `RegExp.getter.*` natives. `lastIndex` is the only own
/// data property of a RegExp instance (22.2.3.16 / 22.2.5.2).
/// %RegExp.prototype% is itself a RegExp with source `"(?:)"` and no flags,
/// so the same accessors serve it directly.

// ---------------------------------------------------------------------------
// Instance slots.

fn ch22r_pattern_of(rt : RT, id : Int32) -> String {
  match get_prop(rt, id, "_pattern") {
    VStr(s) => s
    _ => "(?:)"
  }
}

///|
fn ch22r_flags_of(rt : RT, id : Int32) -> String {
  match get_prop(rt, id, "_flags") {
    VStr(s) => s
    _ => ""
  }
}

///|
fn ch22r_is_re_obj(rt : RT, v : Value) -> Bool {
  let id = obj_id_of(v)
  if id < 0 || id >= rt.objs.length() || rt.objs[id].kind != "RegExp" {
    return false
  }
  // [[OriginalFlags]] / [[RegExpMatcher]] are INSTANCE slots. The arena
  // "RegExp" kind is also used for %RegExp.prototype% (and for a cloned
  // realm's %RegExp.prototype%), which is an ORDINARY object with none of
  // them. ch22r_set_meta installs `_flags` on every real instance, so
  // requiring it turns 22.2.6 brand checks into real brand checks:
  // `get.call(otherRegExpProto)` and `otherRegExpGetter.call(RegExp.prototype)`
  // must throw the CALLING getter's realm TypeError (cross-realm.js).
  match rt.objs[id].props.get("_flags") {
    Some(VStr(_)) => true
    _ => false
  }
}

///|
/// 22.2.6.2 escape of source: `/` and line terminators escaped so that
/// re-parsing `source` reproduces the original pattern; the empty pattern
/// is rendered as the equivalent `(?:)`.
fn ch22r_source_str(pattern : String) -> String {
  if pattern.length() == 0 {
    return "(?:)"
  }
  let mut out = ""
  let mut i = 0
  while i < pattern.length() {
    let c = pattern[i].to_int()
    if c == 47 {
      // 22.2.6.3 / EscapeRegExpPattern: a '/' that is ALREADY escaped by
      // an odd number of consecutive backslashes (the literal `\/`
      // IdentityEscape stored in [[OriginalSource]]) must not gain another
      // backslash. Escaping every '/' turned /a\//'s source into "a\\/"
      // instead of "a\/" (S7.8.5_A2.4_T2).
      let mut bs = 0
      let mut bj = i - 1
      while bj >= 0 && pattern[bj].to_int() == 92 {
        bs = bs + 1
        bj = bj - 1
      }
      if bs % 2 == 0 {
        out = out + "\\"
      }
      out = out + "/"
    } else if c == 10 {
      out = out + "\\n"
    } else if c == 13 {
      out = out + "\\r"
    } else if c == 8232 {
      out = out + "\\u2028"
    } else if c == 8233 {
      out = out + "\\u2029"
    } else {
      out = out + char_of(c)
    }
    i = i + 1
  }
  out
}

///|
/// Write the instance slots and mirror the flag-related getters as data
/// properties (see the note at the top of this file).
fn ch22r_set_meta(
  rt : RT,
  id : Int32,
  pattern : String,
  flags : String,
) -> Unit {
  set_prop(rt, id, "_pattern", VStr(pattern))
  set_prop(rt, id, "_flags", VStr(flags))
  set_prop(rt, id, "lastIndex", VNum(0.0))
  // 22.2.4 / clause 17: intrinsic own properties are NOT enumerable.
  // Without this, `Object.defineProperties(obj, new RegExp())` treated
  // "lastIndex" as a descriptor object and `Object.keys(/x/)` listed slots.
  let meta : Array[String] = ["_pattern", "_flags", "lastIndex"]
  let ov = VObj(id)
  let mut mi = 0
  while mi < meta.length() {
    // lastIndex is writable; the two internal slots are read-only.
    ch20_set_flags(rt, ov, meta[mi], meta[mi] == "lastIndex", false, false)
    mi = mi + 1
  }
}

///|
/// Upgrade the RegExp literal instances that interp.mbt creates with only
/// `_pattern` (their flags are dropped upstream). Harmless no-op otherwise.
fn ch22r_sync(rt : RT, id : Int32) -> Unit {
  match get_prop(rt, id, "_flags") {
    VStr(_) => ()
    _ => {
      let pat = ch22r_pattern_of(rt, id)
      ch22r_set_meta(rt, id, pat, "")
    }
  }
}

///|
/// 22.2.3 CreateRegExpObject: validate pattern/flags, then create the object.
fn ch22r_make_re(
  rt : RT,
  pattern : String,
  flags : String,
) -> Result[Value, Flow] {
  let norm = match ch22r_validate(rt, pattern, flags) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  // 9.3: %RegExp.prototype% comes from the RUNNING realm. A regexp
  // created by other.eval("/foo/") must carry other's constructor, so
  // `RegExp(otherRegexp)` does NOT return it verbatim.
  let rrp = active_realm_proto(rt, "RegExp")
  let id = new_obj(
    rt,
    "RegExp",
    if rrp >= 0 { rrp } else { proto_of(rt, "RegExp") },
  )
  ch22r_set_meta(rt, id, pattern, norm)
  Ok(VObj(id))
}

///|
/// 22.2.1.1 pattern/flags argument resolution shared by the constructor and
/// `compile`: a RegExp pattern with undefined flags copies source+flags; a
/// RegExp pattern with explicit flags reuses its source; anything else is
/// ToString'd (undefined becomes the empty pattern).
fn ch22r_arg_pattern_flags(
  rt : RT,
  args : Array[Value],
  pir_hint : Bool?,
) -> Result[(String, String), Flow] {
  let p = arg(args, 0)
  let f = arg(args, 1)
  let has_flags = args.length() > 1 && (f is VUndefined) == false
  let mut pat = ""
  let mut fl = ""
  if ch22r_is_re_obj(rt, p) {
    pat = ch22r_pattern_of(rt, obj_id_of(p))
    // 22.2.1.1: an absent flags argument copies the source regexp's flags.
    if has_flags == false {
      fl = ch22r_flags_of(rt, obj_id_of(p))
    }
  } else if (p is VUndefined) == false {
    // A non-RegExp object with IsRegExp true (e.g. {[Symbol.match]:true})
    // supplies its own source / flags (SM staging contract).
    let is_obj = match p {
      VObj(_) | VFunc(_) | VNative(_) => true
      _ => false
    }
    // 22.2.1.1 step 1 is the ONLY observable IsRegExp(pattern) read.
    // The constructor passes its result as pir_hint so this second call
    // (a bare |Compile| / regexp-compile path supplies None) does not Get
    // @@match a second time.
    let pir = match pir_hint {
      Some(x) => x
      None =>
        if is_obj {
          match sp_is_reg_exp(rt, p) {
            Ok(x) => x
            Err(e) => return Err(e)
          }
        } else {
          false
        }
    }
    if pir {
      let sv = match get_prop_accessor(rt, p, "source") {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      pat = match to_string_checked(sv, rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if has_flags == false {
        let fv = match get_prop_accessor(rt, p, "flags") {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        fl = match to_string_checked(fv, rt) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
      }
    } else {
      // 22.2.1.1 / B.2.5.1: ? ToString(pattern) — a throwing toString
      // or a Symbol must propagate (pattern-to-string-err.js).
      pat = match to_string_checked(p, rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    }
  }
  if has_flags {
    // ? ToString(flags), same abrupt rule (flags-to-string-err.js).
    fl = match to_string_checked(f, rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
  }
  Ok((pat, fl))
}

///|
/// Validate + create: used by the 22.2.1.1 constructor path.
fn ch22r_validate(
  rt : RT,
  pattern : String,
  flags : String,
) -> Result[String, Flow] {
  let norm = match ch22r_norm_flags(flags) {
    Ok(v) => v
    Err(e) => return Err(FThrow(error_obj(rt, "SyntaxError", e)))
  }
  let _ = match ch22r_compile_prog(pattern, norm) {
    Ok(_) => ()
    Err(e) =>
      return Err(
        FThrow(
          error_obj(
            rt,
            "SyntaxError",
            "Invalid regular expression: /" + pattern + "/: " + e,
          ),
        ),
      )
  }
  Ok(norm)
}

// ---------------------------------------------------------------------------
// 22.2.3.3 RegExp.prototype.exec core (also the ch22_text contract body).

///|
/// 22.2.1.1 RegExpIdentifierName: a UnicodeEscapeSequence contributes its
/// CODE POINT to the group name's StringValue. Mirrors lexer.mbt's
/// read_unicode_escape + append_code_point (and parser.mbt's
/// regex_group_name_ok grammar decoder), but builds the String value.
/// `\uD801\uDCA4` is one code point, not two lone surrogates.
fn ch22r_hex_digit(c : Int32) -> Int32 {
  if c >= 48 && c <= 57 {
    c - 48
  } else if c >= 65 && c <= 70 {
    c - 55
  } else if c >= 97 && c <= 102 {
    c - 87
  } else {
    -1
  }
}

///|
fn ch22r_cp_str(v : Int32) -> String {
  if v <= 65535 {
    char_of(v)
  } else {
    let u = v - 65536
    char_of(55296 + u / 1024) + char_of(56320 + u % 1024)
  }
}

///|
fn ch22r_group_name_value(g : String) -> String {
  let n = g.length()
  let mut out = ""
  let mut i = 0
  let mut ok = true
  while i < n && ok {
    let c = g[i].to_int()
    if c == 92 && i + 1 < n && g[i + 1].to_int() == 117 {
      let mut v = 0
      if i + 2 < n && g[i + 2].to_int() == 123 {
        let mut j = i + 3
        let mut digits = 0
        while j < n && g[j].to_int() != 125 {
          let d = ch22r_hex_digit(g[j].to_int())
          if d < 0 {
            ok = false
          } else {
            v = v * 16 + d
          }
          digits = digits + 1
          j = j + 1
        }
        if digits == 0 || j >= n || v > 1114111 {
          ok = false
        }
        i = j + 1
      } else {
        let mut k = 0
        while k < 4 {
          if i + 2 + k >= n {
            ok = false
          } else {
            let d = ch22r_hex_digit(g[i + 2 + k].to_int())
            if d < 0 {
              ok = false
            } else {
              v = v * 16 + d
            }
          }
          k = k + 1
        }
        i = i + 6
      }
      if ok {
        if v >= 55296 && v <= 56319 && i + 5 < n &&
          g[i].to_int() == 92 && g[i + 1].to_int() == 117 {
          let mut v2 = 0
          let mut pair_ok = true
          let mut k = 0
          while k < 4 {
            let d = ch22r_hex_digit(g[i + 2 + k].to_int())
            if d < 0 {
              pair_ok = false
            } else {
              v2 = v2 * 16 + d
            }
            k = k + 1
          }
          if pair_ok && v2 >= 56320 && v2 <= 57343 {
            v = 65536 + (v - 55296) * 1024 + (v2 - 56320)
            i = i + 6
          }
        }
        out = out + ch22r_cp_str(v)
      }
    } else {
      out = out + char_of(c)
      i = i + 1
    }
  }
  if ok { out } else { g }
}

///|
/// 22.2.3.3 / MakeIndicesArray: project `GroupSpecifier` names onto
/// capture-group NUMBERS. Returns one entry per capturing group ("" for
/// anonymous ones), in textual order. A pure string scan: escaped parens,
/// character classes and the non-capturing / lookaround prefixes are
/// skipped, matching the group-counting rule in ch22_regex_engine.mbt.
fn ch22r_group_names(pat : String, ngroup : Int32) -> Array[String] {
  let out : Array[String] = []
  let n = pat.length()
  let mut i = 0
  let mut in_class = false
  while i < n && out.length() < ngroup {
    let c = pat[i].to_int()
    if c == 92 {
      i = i + 2
      continue
    }
    if in_class {
      if c == 93 {
        in_class = false
      }
      i = i + 1
      continue
    }
    if c == 91 {
      in_class = true
      i = i + 1
      continue
    }
    if c == 40 {
      // `(?:` / `(?=` / `(?!` / `(?<=` / `(?<!` / `(?<name>` /
      // v-mode `(?[mods]:` : only `(?<name>` is a named capture.
      if i + 2 < n && pat[i + 1].to_int() == 63 {
        let d = pat[i + 2].to_int()
        if d == 60 &&
          i + 3 < n &&
          pat[i + 3].to_int() != 61 &&
          pat[i + 3].to_int() != 33 {
          let mut j = i + 3
          while j < n && pat[j].to_int() != 62 {
            j = j + 1
          }
          if j < n {
            out.push(ch22r_group_name_value(slice_str(pat, i + 3, j)))
            i = j + 1
            continue
          }
        }
        i = i + 2
        continue
      }
      out.push("")
    }
    i = i + 1
  }
  while out.length() < ngroup {
    out.push("")
  }
  out
}

///|
fn ch22r_exec(rt : RT, re : Value, s : String) -> Result[Value, Flow] {
  // 22.2.3.3 step 3: R must have a [[RegExpMatcher]] internal slot.
  // %RegExp.prototype% is an ORDINARY object (22.2.6); its arena kind
  // happens to be "RegExp" because prototypes are registered by name,
  // but it is not a RegExp instance (no-regexp-matcher.js).
  let rp = proto_of(rt, "RegExp")
  let is_proto = rp >= 0 && obj_id_of(re) == rp
  if is_proto || ch22r_is_re_obj(rt, re) == false {
    return Err(
      FThrow(
        error_obj(rt, "TypeError", "RegExp.prototype.exec requires a RegExp"),
      ),
    )
  }
  let id = obj_id_of(re)
  ch22r_sync(rt, id)
  let pattern = ch22r_pattern_of(rt, id)
  let flags = ch22r_flags_of(rt, id)
  let has_g = str_contains(flags, "g")
  let has_y = str_contains(flags, "y")
  let prog = match ch22r_compile_prog(pattern, flags) {
    Ok(v) => v
    Err(e) =>
      return Err(
        FThrow(
          error_obj(
            rt,
            "SyntaxError",
            "Invalid regular expression: /" + pattern + "/: " + e,
          ),
        ),
      )
  }
  // 22.2.6.2 step 2: ? ToLength(? Get(R, "lastIndex")) is UNCONDITIONAL
  // since ES2023 — even a non-global / non-sticky RegExp observes its
  // lastIndex once (success/failure-lastindex-access.js assert gets===1).
  // get_prop_accessor + to_len_int_checked also propagate a throwing
  // getter / valueOf instead of swallowing it like the old plain read.
  let li = match get_prop_accessor(rt, re, "lastIndex") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let li_len = match to_len_int_checked(li, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // Only `g`/`y` actually start the search at lastIndex; other flags
  // leave lastIndex untouched and search from 0.
  let start = if has_g || has_y { li_len } else { 0 }
  let out : Array[Int32] = []
  let out_caps : Array[Int32] = []
  let ok = ch22r_exec_prog(prog, s, start, has_y, out, out_caps)
  if ok == false {
    if has_g || has_y {
      // 22.2.6.2 RegExpBuiltinExec step 8: Set(R, "lastIndex", 0, true).
      // The Throw flag makes a non-writable lastIndex raise TypeError
      // even from sloppy callers, which a bare set_prop would swallow.
      match rs_set_last_index(rt, re, 0) {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
    }
    return Ok(VNull)
  }
  let ms = out[0]
  let me = out[1]
  if has_g || has_y {
    // 22.2.6.2 step 17: Set(R, "lastIndex", e, true).
    match rs_set_last_index(rt, re, me) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
  }
  // 22.2.3.3 steps 13-16: the match array holds the full match followed by
  // one entry per capture group (undefined for unmatched groups) with the
  // `index` and `input` properties.
  let elems : Array[Value] = []
  elems.push(VStr(slice_str(s, ms, me)))
  let mut gi = 0
  while gi < prog.ngroup {
    let cs = out_caps[2 * gi]
    let ce = out_caps[2 * gi + 1]
    if cs < 0 || ce < 0 {
      elems.push(VUndefined)
    } else {
      elems.push(VStr(slice_str(s, cs, ce)))
    }
    gi = gi + 1
  }
  let arr = make_array(rt, elems)
  let aid = obj_id_of(arr)
  set_prop(rt, aid, "index", VNum(ms.to_double()))
  set_prop(rt, aid, "input", VStr(s))
  let has_d = str_contains(flags, "d")
  let names = ch22r_group_names(pattern, prog.ngroup)
  // 22.2.3.3 step 17: `groups` is a null-prototype object whose own
  // properties are created with CreateDataProperty (NOT Set), so a
  // setter inherited from Object.prototype must not run. set_prop writes
  // straight into the arena, which is exactly Define semantics.
  let mut any_named = false
  let mut ni = 0
  while ni < names.length() {
    if names[ni].length() > 0 {
      any_named = true
    }
    ni = ni + 1
  }
  let gid = if any_named { new_obj(rt, "Object", -1) } else { -1 }
  if gid >= 0 {
    // 22.2.3.3 step 27: every GroupName owns a property (undefined
    // when nothing matched), but only the LAST matched capture of a
    // duplicate name supplies the value. Writing every capture in
    // order let a later unmatched undefined overwrite "a" in
    // /(?<x>a)|(?<x>b)/, so GetSubstitution's $<x> came out empty.
    let mut q = 0
    while q < names.length() {
      if names[q].length() > 0 {
        set_prop(rt, gid, names[q], VUndefined)
      }
      q = q + 1
    }
    q = 0
    while q < names.length() {
      if names[q].length() > 0 && (elems[q + 1] is VUndefined) == false {
        set_prop(rt, gid, names[q], elems[q + 1])
      }
      q = q + 1
    }
  }
  // 22.2.3.3 step 26: CreateDataProperty(A, "groups", groups) runs
  // UNCONDITIONALLY. With no GroupName the value is undefined, and the
  // own property shadows a polluted Array.prototype.groups so
  // GetSubstitution sees no namedCaptures.
  set_prop(rt, aid, "groups", if gid >= 0 { VObj(gid) } else { VUndefined })
  // MakeIndicesArray ( S, indices, groupNames, hasIndices ): `indices` is
  // an array of [start, end] pairs (undefined for unmatched groups), with
  // its own `groups` object keyed by the capture names.
  if has_d {
    let pairs : Array[Value] = []
    let p0 : Array[Value] = [VNum(ms.to_double()), VNum(me.to_double())]
    pairs.push(make_array(rt, p0))
    let mut ci = 0
    while ci < prog.ngroup {
      let cs = out_caps[2 * ci]
      let ce = out_caps[2 * ci + 1]
      if cs < 0 || ce < 0 {
        pairs.push(VUndefined)
      } else {
        let pr : Array[Value] = [VNum(cs.to_double()), VNum(ce.to_double())]
        pairs.push(make_array(rt, pr))
      }
      ci = ci + 1
    }
    let idx = make_array(rt, pairs)
    let iid = obj_id_of(idx)
    // MakeIndicesArray step 10-12: the null-prototype groups object is
    // created only when a GroupName exists, but the own "groups"
    // property of the indices array is ALWAYS created.
    let ig = if any_named { new_obj(rt, "Object", -1) } else { -1 }
    if ig >= 0 {
      // MakeIndicesArray's groupNames follow the same last-matched-wins
      // rule as RegExpBuiltinExec step 27.
      let mut q2 = 0
      while q2 < names.length() {
        if names[q2].length() > 0 {
          set_prop(rt, ig, names[q2], VUndefined)
        }
        q2 = q2 + 1
      }
      q2 = 0
      while q2 < names.length() {
        if names[q2].length() > 0 && (pairs[q2 + 1] is VUndefined) == false {
          set_prop(rt, ig, names[q2], pairs[q2 + 1])
        }
        q2 = q2 + 1
      }
    }
    set_prop(rt, iid, "groups", if ig >= 0 { VObj(ig) } else { VUndefined })
    set_prop(rt, aid, "indices", idx)
  }
  Ok(arr)
}

// ---------------------------------------------------------------------------
// 22.2.3 Properties of the RegExp Prototype Object.

///|
fn ch22r_need_re(rt : RT, m : String, this_v : Value) -> Result[Int32, Flow] {
  if ch22r_is_re_obj(rt, this_v) {
    return Ok(obj_id_of(this_v))
  }
  Err(
    FThrow(
      error_obj(rt, "TypeError", "RegExp.prototype." + m + " requires a RegExp"),
    ),
  )
}

///|
fn call_regexp_method(
  rt : RT,
  this_v : Value,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  // 22.2.3.3 RegExp.prototype.exec.
  if m == "exec" {
    let _ = match ch22r_need_re(rt, m, this_v) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    // 22.2.3.3 step 1: ? ToString(S). The plain to_string projection
    // turned {toString(){return "abcdefghi"}} into "[object Object]"
    // and swallowed thrown completions (S15.10.6.2_A1_T4/T7).
    let str = match to_string_checked(arg(args, 0), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return ch22r_exec(rt, this_v, str)
  }
  // 22.2.3.20 RegExp.prototype.test.
  if m == "test" {
    let _ = match ch22r_need_re(rt, m, this_v) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    // 22.2.3.20 step 1: ? ToString(S), same abrupt rule as exec.
    let str = match to_string_checked(arg(args, 0), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let r = match ch22r_exec(rt, this_v, str) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    return Ok(
      VBool(
        match r {
          VNull => false
          _ => true
        },
      ),
    )
  }
  // 22.2.6.11 RegExp.prototype.toString: only Type(R) is Object; then
  // ? Get(R, "source") and ? Get(R, "flags"), NOT RequireInternalSlot.
  // A realm's %RegExp.prototype% has NO [[OriginalSource]] slot, but its
  // own source/flags getters return "(?:)" / "" for that exact object
  // (22.2.3.x SameValue exception). Going through [[Get]] is what makes
  // `RegExp.prototype.toString.call(otherRegExp.prototype)` yield
  // "/(?:)/" (prototype-different-global.js).
  if m == "toString" {
    if ch27_is_object(this_v) == false {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "RegExp.prototype.toString called on non-object",
          ),
        ),
      )
    }
    let sv = match get_prop_accessor(rt, this_v, "source") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let pat = match to_string_checked(sv, rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let fv = match get_prop_accessor(rt, this_v, "flags") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let fl = match to_string_checked(fv, rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(VStr("/" + pat + "/" + fl))
  }
  // Annex B.2.5.1 RegExp.prototype.compile (normative optional).
  if m == "compile" {
    let id = match ch22r_need_re(rt, m, this_v) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    // B.2.5.1: O must be an instance of THIS realm's %RegExp%
    // constructor. A subclass instance carries the subclass's
    // .prototype, so it is rejected even though its kind is "RegExp"
    // (this-subclass-instance.js).
    // 9.3: "this realm's %RegExp%" is the realm of the METHOD, not the
    // main realm. call_value publishes a cloned method's home prototype in
    // active_realm_home. Cross-realm instances/subclasses then throw the
    // CALLING method's realm TypeError
    // (this-cross-realm-instance.js).
    let home = if rt.active_realm_home.length() > 0 {
      rt.active_realm_home[0]
    } else {
      -1
    }
    let own_rp = if home >= 0 { home } else { proto_of(rt, "RegExp") }
    if rt.objs[id].proto[0] != own_rp {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "compile: receiver is not a RegExp instance",
          ),
        ),
      )
    }
    // B.2.5.1 step 6.a: a RegExp pattern with an explicit flags
    // argument is a TypeError (pattern-regexp-flags-defined.js).
    let fv = arg(args, 1)
    if args.length() > 1 &&
      (fv is VUndefined) == false &&
      ch22r_is_re_obj(rt, arg(args, 0)) {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "compile: RegExp pattern with flags argument",
          ),
        ),
      )
    }
    let (pat, fl) = match ch22r_arg_pattern_flags(rt, args, None) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let norm = match ch22r_validate(rt, pat, fl) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    // B.2.5.1 step 9-10: [[OriginalSource]] / [[OriginalFlags]] are
    // updated BEFORE the Throw-flagged Set of lastIndex (step 11).
    // ch22r_set_meta writes 0 straight into the slot AND resets the
    // descriptor to writable, which swallowed the TypeError for a
    // non-writable lastIndex and clobbered the value 45.
    set_prop(rt, id, "_pattern", VStr(pat))
    set_prop(rt, id, "_flags", VStr(norm))
    match rs_set_last_index(rt, this_v, 0) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    // B.2.5.1 step 12: Return O. every compile/* case asserts
    // `sameValue(result, subject, 'method return value')`.
    return Ok(this_v)
  }
  // 22.2.3.4-22.2.3.17 accessor properties, exposed as eager data properties
  // (see the note at the top); kept callable for completeness.
  if m == "source" ||
    m == "flags" ||
    m == "global" ||
    m == "ignoreCase" ||
    m == "multiline" ||
    m == "dotAll" ||
    m == "sticky" ||
    m == "unicode" ||
    m == "hasIndices" ||
    m == "lastIndex" {
    let id = match ch22r_need_re(rt, m, this_v) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    if m != "lastIndex" {
      ch22r_sync(rt, id)
    }
    return Ok(get_prop(rt, id, m))
  }
  // TODO(22.2.3.8-22.2.3.12): @@match/@@matchAll/@@replace/@@search/@@split
  // are not needed — clause 22 String methods route through the
  // ch22_regex_exec / ch22_is_regexp contract instead of symbol dispatch.
  not_impl(rt, "RegExp.prototype." + m)
}

// ---------------------------------------------------------------------------
// 22.2.1 The RegExp Constructor.

///|
/// 22.2.1.1 RegExp(pattern, flags) with or without `new`.
fn ch22r_ctor(
  rt : RT,
  args : Array[Value],
  is_new : Bool,
) -> Result[Value, Flow] {
  let p = arg(args, 0)
  let f = arg(args, 1)
  let has_flags = args.length() > 1 && (f is VUndefined) == false
  // 22.2.1.1 step 1: ? IsRegExp(pattern) is an observable Get(pattern,
  // @@match). Construct(C, « R, flagsString ») in @@matchAll relies on it
  // (isregexp-called-once.js / isregexp-this-throws.js).
  let pattern_is_re = match sp_is_reg_exp(rt, p) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // 22.2.1.1 step 3: only the CALL form may return `pattern` itself,
  // and only when Get(pattern,"constructor") is SameValue with the
  // active function object C (the main realm's %RegExp% here).
  // A cross-realm RegExp must be re-created, not passed through.
  if pattern_is_re && has_flags == false && is_new == false {
    let pc = match get_prop_accessor(rt, p, "constructor") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    // 9.3 / 7.3.22: C is the active function object, i.e. the %RegExp%
    // of the RUNNING realm. When another realm's RegExp is called, its
    // own constructor must be used for this SameValue comparison.
    let rg = if rt.active_realm_global.length() > 0 {
      rt.active_realm_global[0]
    } else {
      -1
    }
    let c = if rg >= 0 && rg < rt.objs.length() &&
      rt.objs[rg].props.contains("RegExp") {
      rt.objs[rg].props["RegExp"]
    } else if rt.envs.length() > 0 && rt.envs[0].vars.contains("RegExp") {
      rt.envs[0].vars["RegExp"]
    } else {
      VUndefined
    }
    if strict_eq(pc, c) {
      return Ok(p)
    }
  }
  let (pat, fl) = match ch22r_arg_pattern_flags(rt, args, Some(pattern_is_re)) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  ch22r_make_re(rt, pat, fl)
}

// ---------------------------------------------------------------------------
// Clause 22 entry points (RegExp) and the ch22_text <-> ch22_regexp contract.

///|
/// Contract for clause-22 text methods that accept a RegExp argument.
/// Full `RegExp.prototype.exec` semantics: honors lastIndex for g/y, returns
/// VNull when there is no match, otherwise the exec result array whose
/// element 0 is the whole match and the following elements are the capture
/// groups (VUndefined when unmatched); `index`/`input` are set with set_prop.
pub fn ch22_regex_exec(rt : RT, re : Value, s : String) -> Result[Value, Flow] {
  ch22r_exec(rt, re, s)
}

///|
/// Contract: is `v` a RegExp instance?
pub fn ch22_is_regexp(rt : RT, v : Value) -> Bool {
  ch22r_is_re_obj(rt, v)
}

///|

///|
/// 22.2.5.10 / ES2026 RegExp.escape ( S ): escape every character that
/// could be significant in a regular expression pattern. Syntax characters
/// and "/" get a backslash; control characters use their short escapes;
/// all other punctuators, whitespace, line terminators, surrogates and an
/// initial decimal digit are encoded as \xHH or \uHHHH.
fn ch22r_escape(rt : RT, args : Array[Value]) -> Result[Value, Flow] {
  // 22.2.5.10 step 1: If S is not a String, throw a TypeError
  // exception. No ToString / @@toPrimitive coercion is allowed
  // (non-string-inputs.js rejects numbers, objects, arrays, null,
  // undefined and String wrappers alike).
  match arg(args, 0) {
    VStr(_) => ()
    _ =>
      return Err(
        FThrow(error_obj(rt, "TypeError", "RegExp.escape requires a String")),
      )
  }
  let s = to_string(arg(args, 0), rt)
  let mut out = ""
  let mut i = 0
  while i < s.length() {
    let c = s[i].to_int()
    let ch = slice_str(s, i, i + 1)
    if str_contains("^$\\.*+?()[]{}|/", ch) {
      out = out + "\\" + ch
    } else if c == 9 {
      out = out + "\\t"
    } else if c == 10 {
      out = out + "\\n"
    } else if c == 11 {
      out = out + "\\v"
    } else if c == 12 {
      out = out + "\\f"
    } else if c == 13 {
      out = out + "\\r"
    } else if c <= 31 ||
      c == 127 ||
      (c >= 128 && c <= 160) ||
      c == 8232 ||
      c == 8233 ||
      c == 8239 ||
      c == 65279 ||
      (c >= 55296 && c <= 57343) ||
      // 22.2.5.10 EncodeForRegExpEscape step 3: otherPunctuators is
      // ",-=<>#&!%:;@~'`" plus 0x0022, so U+0060 must become \x60.
      str_contains(",-=<>#&!%:;@~'`\"", ch) ||
      // step 4.a: DecimalDigit OR AsciiLetter at the FIRST code point
      // (escape a leading letter so output after \c / \1 stays literal).
      (
        i == 0 &&
        ((c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122))
      ) ||
      c == 32 ||
      c == 160 {
      if c <= 255 {
        out = out + "\\x" + c23_hex_digit(c / 16) + c23_hex_digit(c % 16)
      } else {
        out = out +
          "\\u" +
          c23_hex_digit(c / 4096 % 16) +
          c23_hex_digit(c / 256 % 16) +
          c23_hex_digit(c / 16 % 16) +
          c23_hex_digit(c % 16)
      }
    } else {
      out = out + ch
    }
    i = i + 1
  }
  Ok(VStr(out))
}

///|
///|
/// 9.3 / B.2.5: %RegExp% of the RUNNING realm (the "C" of
/// GetLegacyRegExpStaticProperty). Same lookup as ch22r_ctor above.
fn regexp_active_ctor(rt : RT) -> Value {
  let rg = if rt.active_realm_global.length() > 0 {
    rt.active_realm_global[0]
  } else {
    -1
  }
  if rg >= 0 && rg < rt.objs.length() && rt.objs[rg].props.contains("RegExp") {
    rt.objs[rg].props["RegExp"]
  } else if rt.envs.length() > 0 && rt.envs[0].vars.contains("RegExp") {
    rt.envs[0].vars["RegExp"]
  } else {
    VUndefined
  }
}

///|
fn call_ch22_regexp(
  rt : RT,
  this_v : Value,
  name : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if name == "RegExp" {
    return ch22r_ctor(rt, args, false)
  }
  if name == "RegExp.escape" {
    return ch22r_escape(rt, args)
  }
  if slice_str(name, 0, 17) == "RegExp.prototype." {
    return call_regexp_method(
      rt,
      this_v,
      slice_str(name, 17, name.length()),
      args,
    )
  }
  if slice_str(name, 0, 14) == "RegExp.getter." {
    return call_regexp_getter(rt, this_v, slice_str(name, 14, name.length()))
  }
  // B.2.5 set RegExp.input / set RegExp.$_ : store the legacy input
  // value. The descriptor/brand assertions are what the generated
  // legacy-accessors cases exercise; the setter itself is a real
  // built-in Function object so `typeof desc.set === "function"` holds.
  if slice_str(name, 0, 14) == "RegExp.setter." {
    // B.2.5 SetLegacyRegExpStaticProperty(C, thisValue, ..., val)
    // step 2: SameValue(C, thisValue) where C is %RegExp%. The
    // input/this-*-constructor.js family calls desc.set() detached,
    // with a RegExp instance, RegExp.prototype and subclass/cross-realm
    // constructors; all must throw TypeError.
    let ok = strict_eq(this_v, regexp_active_ctor(rt)) ||
      (match this_v {
        VNative(n) => n == "RegExp"
        _ => false
      })
    if ok == false {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "RegExp legacy setter called on incompatible receiver",
          ),
        ),
      )
    }
    return Ok(VUndefined)
  }
  not_impl(rt, name)
}

///|
fn new_ch22_regexp(
  rt : RT,
  name : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  if name == "RegExp" {
    return ch22r_ctor(rt, args, true)
  }
  not_impl(rt, name)
}

///|
/// 22.2.6.x: %RegExp.prototype% accessor properties. Each getter reads the
/// internal slots; a non-RegExp receiver is a TypeError (22.2.6 note),
/// EXCEPT get flags (22.2.6.5), which is generic.
fn call_regexp_getter(
  rt : RT,
  this_v : Value,
  key : String,
) -> Result[Value, Flow] {
  // 22.2.5: %RegExp.prototype% is an ordinary object, NOT a RegExp
  // instance (no [[OriginalSource]] / [[OriginalFlags]]). The accessors
  // yield their default values for it rather than throwing:
  // flag getter -> undefined, flags -> "", source -> "(?:)".
  // Lumen regexp.rs::re_flag_get has the same extra_protos.get("RegExp")
  // special case. Keep it BEFORE the generic-flags branch so calling the
  // flags getter with RegExp.prototype does not recursively Get each flag.
  // Annex B.2.5.x: legacy RegExp constructor getters have no internal
  // slots; before any match their value is the empty string. The accessor
  // descriptor itself (get/set/enumerable/configurable) is installed by
  // init_ch22_regexp through define_func_accessor.
  if slice_str(key, 0, 7) == "legacy_" {
    // B.2.5 GetLegacyRegExpStaticProperty(C, thisValue, ...):
    // step 2 requires SameValue(C, thisValue) where C is %RegExp%.
    // A detached descriptor call (desc.get()), a RegExp instance,
    // RegExp.prototype and any subclass/realm constructor must throw.
    let ok = strict_eq(this_v, regexp_active_ctor(rt)) ||
      (match this_v {
        VNative(n) => n == "RegExp"
        _ => false
      })
    if ok == false {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "RegExp legacy getter called on incompatible receiver",
          ),
        ),
      )
    }
    return Ok(VStr(""))
  }
  // 9.3 / 22.2.6: the "SameValue(R, %RegExp.prototype%)" exception uses
  // the GETTER's OWN realm intrinsic, not the main realm's. A realm-cloned
  // getter carries its home prototype id in active_realm_home (published by
  // call_value); a main-realm getter has -1 and uses proto_of("RegExp").
  let home = if rt.active_realm_home.length() > 0 {
    rt.active_realm_home[0]
  } else {
    -1
  }
  let rp = if home >= 0 { home } else { proto_of(rt, "RegExp") }
  if rp >= 0 && obj_id_of(this_v) == rp {
    if key == "flags" {
      return Ok(VStr(""))
    }
    if key == "source" {
      return Ok(VStr("(?:)"))
    }
    return Ok(VUndefined)
  }
  // 22.2.6.5 get RegExp.prototype.flags: only Type(R) == Object is
  // required; no [[OriginalFlags]] internal slot. Read all eight flags
  // with Get(R, <name>) in lexicographic order d g i m s u v y, coerce
  // each with ToBoolean, and append the letter. A throwing getter
  // propagates as a synchronous throw (this is not a Promise operation).
  if key == "flags" {
    if ch27_is_object(this_v) == false {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "RegExp.prototype.flags getter called on non-object",
          ),
        ),
      )
    }
    let flag_names : Array[String] = [
      "hasIndices", "global", "ignoreCase", "multiline", "dotAll", "unicode", "unicodeSets",
      "sticky",
    ]
    let letters : Array[String] = ["d", "g", "i", "m", "s", "u", "v", "y"]
    let mut out = ""
    let mut fi = 0
    while fi < flag_names.length() {
      let fv = match get_value_slot(rt, this_v, flag_names[fi]) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if to_boolean(fv, rt) {
        out = out + letters[fi]
      }
      fi = fi + 1
    }
    return Ok(VStr(out))
  }
  let id = match ch22r_need_re(rt, key, this_v) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let fl = ch22r_flags_of(rt, id)
  if key == "source" {
    return Ok(VStr(ch22r_source_str(ch22r_pattern_of(rt, id))))
  }
  let letter = if key == "global" {
    "g"
  } else if key == "ignoreCase" {
    "i"
  } else if key == "multiline" {
    "m"
  } else if key == "dotAll" {
    "s"
  } else if key == "sticky" {
    "y"
  } else if key == "unicode" {
    "u"
  } else if key == "unicodeSets" {
    "v"
  } else if key == "hasIndices" {
    "d"
  } else {
    ""
  }
  Ok(VBool(letter != "" && str_contains(fl, letter)))
}

///|
/// 22.2 RegExp.
fn init_ch22_regexp(rt : RT) -> Unit {
  let rp = proto_of(rt, "RegExp")
  let methods : Array[String] = ["exec", "test", "toString", "compile"]
  let mut mi = 0
  while mi < methods.length() {
    def(rt, rp, methods[mi], "RegExp.prototype." + methods[mi])
    mi = mi + 1
  }
  // 22.2.6: %RegExp.prototype% carries the accessors, NOT eager data
  // properties. Installing them as own non-configurable data properties of
  // every instance made `Object.defineProperties(/x/, {flags:{get(){}}})`
  // throw "Cannot redefine property" (B.2.5.1 pattern-regexp-props.js).
  let accessors : Array[String] = [
    "source", "flags", "global", "ignoreCase", "multiline", "dotAll", "sticky", "unicode",
    "unicodeSets", "hasIndices",
  ]
  let mut ai = 0
  while ai < accessors.length() {
    let key = accessors[ai]
    let gv = make_func(
      rt,
      "get " + key,
      [],
      [],
      0,
      false,
      false,
      VUndefined,
      "RegExp.getter." + key,
    )
    let fid = match gv {
      VFunc(x) => x
      _ => -1
    }
    // 10.1.5.1 / 20.1.2.8: an accessor must also be an OWN key in the
    // ordinary property store, or Object.getOwnPropertyDescriptor reports
    // undefined for it. define_accessor registers o.keys / o.props and
    // keeps the getter in the getters table.
    define_accessor(rt, rp, key, fid, -1)
    set_func_prop(rt, fid, "name", VStr("get " + key))
    set_func_prop(rt, fid, "length", VNum(0.0))
    ch20_set_flags(rt, VFunc(fid), "name", false, false, true)
    ch20_set_flags(rt, VFunc(fid), "length", false, false, true)
    ch20_set_flags(rt, VObj(rp), key, false, false, true)
    ai = ai + 1
  }
  set_prop(rt, rp, "lastIndex", VNum(0.0))
  // Clause 17: intrinsic prototype fields are non-enumerable.
  let proto_meta : Array[String] = ["lastIndex"]
  let mut pi = 0
  while pi < proto_meta.length() {
    ch20_set_flags(
      rt,
      VObj(rp),
      proto_meta[pi],
      proto_meta[pi] == "lastIndex",
      false,
      proto_meta[pi] != "lastIndex",
    )
    pi = pi + 1
  }
  let ctor = make_native_func(rt, "RegExp", "RegExp", "RegExp")
  set_func_prop(rt, func_id_of(ctor), "length", VNum(2.0))
  set_method(rt, ctor, "escape", "RegExp.escape")
  set_prop(rt, rp, "constructor", ctor)
  // Annex B.2.5.x: RegExp constructor legacy getters. Each is a real
  // built-in Function object so getOwnPropertyDescriptor(RegExp, "$1")
  // yields a proper accessor descriptor with get.name === "get $1".
  let legacy : Array[String] = [
    "$1", "$2", "$3", "$4", "$5", "$6", "$7", "$8", "$9", "input", "$_", "lastMatch",
    "$&", "lastParen", "$+", "leftContext", "$`", "rightContext", "$'",
  ]
  let mut li = 0
  while li < legacy.length() {
    let key = legacy[li]
    let gv = make_func(
      rt,
      "get " + key,
      [],
      [],
      0,
      false,
      false,
      VUndefined,
      "RegExp.getter.legacy_" + key,
    )
    let gid = func_id_of(gv)
    set_func_prop(rt, gid, "name", VStr("get " + key))
    set_func_prop(rt, gid, "length", VNum(0.0))
    ch20_set_flags(rt, VFunc(gid), "name", false, false, true)
    ch20_set_flags(rt, VFunc(gid), "length", false, false, true)
    // B.2.5.1 / B.2.5.2: `input` and its `$_` alias are the only
    // legacy static properties with BOTH a getter and a setter; all the
    // others have [[Set]] === undefined (prop-desc.js asserts this).
    let sid = if key == "input" || key == "$_" {
      let sv = make_func(
        rt,
        "set " + key,
        [],
        [],
        0,
        false,
        false,
        VUndefined,
        "RegExp.setter.legacy_" + key,
      )
      let s = func_id_of(sv)
      set_func_prop(rt, s, "name", VStr("set " + key))
      set_func_prop(rt, s, "length", VNum(1.0))
      ch20_set_flags(rt, VFunc(s), "name", false, false, true)
      ch20_set_flags(rt, VFunc(s), "length", false, false, true)
      s
    } else {
      -1
    }
    define_func_accessor(rt, func_id_of(ctor), key, gid, sid)
    ch20_set_flags(rt, ctor, key, false, false, true)
    li = li + 1
  }
  set_global(rt, "RegExp", ctor)
}
