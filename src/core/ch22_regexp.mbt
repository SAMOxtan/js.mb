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
/// NOTE(engine limitation): this engine has no accessor properties (reads go
/// through plain `get_prop`), so the flag getters (`global`, `ignoreCase`,
/// `multiline`, `dotAll`, `sticky`, `unicode`, `hasIndices`) plus `source` and
/// `flags` are mirrored as eager data properties of each RegExp instance
/// whenever the pattern/flags change (construction and `compile`).
/// `%RegExp.prototype%` carries the spec defaults of a source-`"(?:)"` regexp
/// (22.2.3 note), which doubles as the fallback for the RegExp literal
/// instances that `interp.mbt` creates directly (those carry only `_pattern`;
/// `ch22r_sync` upgrades them on first method contact).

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
  id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "RegExp"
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
      out = out + "\\/"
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
  set_prop(rt, id, "source", VStr(ch22r_source_str(pattern)))
  set_prop(rt, id, "flags", VStr(flags))
  set_prop(rt, id, "global", VBool(str_contains(flags, "g")))
  set_prop(rt, id, "ignoreCase", VBool(str_contains(flags, "i")))
  set_prop(rt, id, "multiline", VBool(str_contains(flags, "m")))
  set_prop(rt, id, "dotAll", VBool(str_contains(flags, "s")))
  set_prop(rt, id, "sticky", VBool(str_contains(flags, "y")))
  set_prop(rt, id, "unicode", VBool(str_contains(flags, "u")))
  set_prop(rt, id, "hasIndices", VBool(str_contains(flags, "d")))
  // 22.2.4 / clause 17: intrinsic own properties are NOT enumerable.
  // Without this, `Object.defineProperties(obj, new RegExp())` treated
  // "source"/"flags"/"lastIndex" as descriptor objects and threw TypeError;
  // `Object.keys(/x/)` also falsely listed them.
  let meta : Array[String] = [
    "_pattern", "_flags", "lastIndex", "source", "flags", "global", "ignoreCase",
    "multiline", "dotAll", "sticky", "unicode", "hasIndices",
  ]
  let ov = VObj(id)
  let mut mi = 0
  while mi < meta.length() {
    // lastIndex is writable; every other intrinsic field is read-only.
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
  let id = new_obj(rt, "RegExp", proto_of(rt, "RegExp"))
  ch22r_set_meta(rt, id, pattern, norm)
  Ok(VObj(id))
}

///|
/// 22.2.1.1 pattern/flags argument resolution shared by the constructor and
/// `compile`: a RegExp pattern with undefined flags copies source+flags; a
/// RegExp pattern with explicit flags reuses its source; anything else is
/// ToString'd (undefined becomes the empty pattern).
fn ch22r_arg_pattern_flags(rt : RT, args : Array[Value]) -> (String, String) {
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
    pat = to_string(p, rt)
  }
  if has_flags {
    fl = to_string(f, rt)
  }
  (pat, fl)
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
fn ch22r_exec(rt : RT, re : Value, s : String) -> Result[Value, Flow] {
  if ch22r_is_re_obj(rt, re) == false {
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
  // 22.2.3.3 steps 5-7: lastIndex is consulted for `g`/`y`, else the search
  // starts at 0 and lastIndex is left untouched.
  let mut start = 0
  if has_g || has_y {
    start = to_len_int(get_prop(rt, id, "lastIndex"), rt)
  }
  let out : Array[Int32] = []
  let out_caps : Array[Int32] = []
  let ok = ch22r_exec_prog(prog, s, start, has_y, out, out_caps)
  if ok == false {
    if has_g || has_y {
      set_prop(rt, id, "lastIndex", VNum(0.0))
    }
    return Ok(VNull)
  }
  let ms = out[0]
  let me = out[1]
  if has_g || has_y {
    set_prop(rt, id, "lastIndex", VNum(me.to_double()))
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
    return ch22r_exec(rt, this_v, to_string(arg(args, 0), rt))
  }
  // 22.2.3.20 RegExp.prototype.test.
  if m == "test" {
    let _ = match ch22r_need_re(rt, m, this_v) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let r = match ch22r_exec(rt, this_v, to_string(arg(args, 0), rt)) {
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
  // 22.2.6.1 RegExp.prototype.toString.
  if m == "toString" {
    let id = match ch22r_need_re(rt, m, this_v) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    ch22r_sync(rt, id)
    return Ok(
      VStr(
        "/" +
        ch22r_source_str(ch22r_pattern_of(rt, id)) +
        "/" +
        ch22r_flags_of(rt, id),
      ),
    )
  }
  // Annex B.2.5.1 RegExp.prototype.compile (normative optional).
  if m == "compile" {
    let id = match ch22r_need_re(rt, m, this_v) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    let pair = ch22r_arg_pattern_flags(rt, args)
    let norm = match ch22r_validate(rt, pair.0, pair.1) {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    ch22r_set_meta(rt, id, pair.0, norm)
    return Ok(VUndefined)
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
  // RegExp(re) with no flags returns the same object; RegExp(re) with `new`
  // and explicit-flag variants are resolved through ch22r_resolve_args.
  if ch22r_is_re_obj(rt, p) && has_flags == false && is_new == false {
    return Ok(p)
  }
  let pair = ch22r_arg_pattern_flags(rt, args)
  ch22r_make_re(rt, pair.0, pair.1)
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
      str_contains(",-=<>#&!%:;@~'\"", ch) ||
      (i == 0 && c >= 48 && c <= 57) ||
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
/// 22.2 RegExp.
fn init_ch22_regexp(rt : RT) -> Unit {
  let rp = proto_of(rt, "RegExp")
  let methods : Array[String] = ["exec", "test", "toString", "compile"]
  let mut mi = 0
  while mi < methods.length() {
    def(rt, rp, methods[mi], "RegExp.prototype." + methods[mi])
    mi = mi + 1
  }
  // %RegExp.prototype% is itself a regexp with source "(?:)" and no flags;
  // these eager defaults also serve literal-created instances (ch22r_sync).
  set_prop(rt, rp, "source", VStr("(?:)"))
  set_prop(rt, rp, "flags", VStr(""))
  set_prop(rt, rp, "global", VBool(false))
  set_prop(rt, rp, "ignoreCase", VBool(false))
  set_prop(rt, rp, "multiline", VBool(false))
  set_prop(rt, rp, "dotAll", VBool(false))
  set_prop(rt, rp, "sticky", VBool(false))
  set_prop(rt, rp, "unicode", VBool(false))
  set_prop(rt, rp, "hasIndices", VBool(false))
  set_prop(rt, rp, "lastIndex", VNum(0.0))
  // Clause 17: intrinsic prototype fields are non-enumerable.
  let proto_meta : Array[String] = [
    "source", "flags", "global", "ignoreCase", "multiline", "dotAll", "sticky", "unicode",
    "hasIndices", "lastIndex",
  ]
  let mut pi = 0
  while pi < proto_meta.length() {
    // 22.2.6: the RegExp.prototype accessors (source/flags/global/...)
    // are enumerable=false, configurable=TRUE; only `lastIndex` is a
    // non-configurable own data property. `delete RegExp.prototype.global`
    // must therefore return true.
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
  set_global(rt, "RegExp", ctor)
}
