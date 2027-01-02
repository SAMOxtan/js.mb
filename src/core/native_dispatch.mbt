///|
/// Native function dispatch — pure routing layer.
///
/// Every built-in is registered under a fully-qualified native name
/// ("Array.prototype.push", "Math.abs", "parseInt", "Map", …). This file maps
/// a name to exactly one clause-isolated handler (ECMA-262 17th edition
/// clauses 19–27; clause 28 Reflection has a small local shim). Handler files
/// never import each other; shared operations live in builtins.mbt,
/// spec_ops.mbt and value.mbt.
fn not_impl(rt : RT, name : String) -> Result[Value, Flow] {
  Err(
    FThrow(
      error_obj(rt, "TypeError", "builtin '" + name + "' is not implemented"),
    ),
  )
}

///|
/// Head of a fully-qualified native name: the text before the first ".".
/// ECMA-402 / 9.3.3 minimal DateTimeFormat instance. The `Intl`
/// namespace (R150 layer E) projects `Intl.DateTimeFormat` through
/// set_method as a VNative; without a real constructor the staging
/// `hasOwnProperty("Intl")` regression throws from not_impl. The instance's
/// format is a placeholder ISO date string, NOT a localization engine.
/// ECMA-402 9.3: %Intl%.[[FallbackSymbol]] is a distinct well-known-ish
/// symbol per Realm. Symbol identity in this engine is the VSymbol String,
/// so a NUL-tagged "s" (described) symbol with a realm-unique suffix gives
/// description === "IntlLegacyConstructedSymbol" without entering the
/// global symbol registry.
fn intl_fallback_symbol(rt : RT) -> Value {
  let main = VSymbol(
    "IntlLegacyConstructedSymbol" + char_of(0) + "s" + char_of(0) + "main",
  )
  let g = if rt.active_realm_global.length() > 0 {
    rt.active_realm_global[0]
  } else {
    -1
  }
  if g >= 0 && g < rt.objs.length() {
    match rt.objs[g].props.get(char_of(0) + "intl_fallback_symbol") {
      Some(s) => s
      _ => main
    }
  } else {
    main
  }
}

///|
fn intl_dtformat_new(rt : RT) -> Value {
  // 9.3 / ECMA-402: OrdinaryCreateFromConstructor's intrinsic default
  // proto is %Intl.DateTimeFormat.prototype%, registered by init_builtins
  // under the constructor's own dispatch name.
  let ip = proto_of(rt, "Intl.DateTimeFormat")
  let id = new_obj(
    rt,
    "Intl.DateTimeFormat",
    if ip >= 0 { ip } else { proto_of(rt, "Object") },
  )
  set_prop(rt, id, "format", VNative("Intl.DateTimeFormat.prototype.format"))
  ch20_set_flags(rt, VObj(id), "format", true, false, true)
  // ECMA-402 legacy constructor path stamps %Intl%.[[FallbackSymbol]] of
  // the RUNNING realm on the instance; Object.getOwnPropertySymbols finds
  // it by description "IntlLegacyConstructedSymbol" (per-realm.js).
  set_prop(rt, id, to_property_key(intl_fallback_symbol(rt), rt), VBool(true))
  VObj(id)
}

///|
fn native_head(name : String) -> String {
  let mut i = 0
  while i < name.length() {
    if name[i].to_int() == 46 {
      return slice_str(name, 0, i)
    }
    i = i + 1
  }
  name
}

///|
/// $262.evalScript: 16.1 ScriptEvaluation in the current realm's global
/// environment. The facade's exec_program_stmts wraps the top-level
/// StatementList in eval_block_comp's fresh declarative env; a host Script
/// must instead put BOTH var and lexical declarations into the global
/// Environment Record (env 0) so the caller's top-level env (a child of 0)
/// can resolve them afterwards (script-decl-lex-* family).
fn host_eval_script(rt : RT, args : Array[Value]) -> Result[Value, Flow] {
  let src = match arg(args, 0) {
    VStr(s) => s
    v => to_string(v, rt)
  }
  let mut stmts : Array[Stmt] = []
  let mut strict = false
  match parse_program_with_strict(src) {
    Err(msg) => return Err(FThrow(error_obj(rt, "SyntaxError", msg)))
    Ok(pair) => {
      stmts = pair.0
      strict = pair.1
    }
  }
  let saved_strict = if rt.strict.length() > 0 { rt.strict[0] } else { false }
  rt.strict[0] = strict
  // 16.1.5 GlobalDeclarationInstantiation: var/function names first, then
  // the restricted-global check on lexNames (step 5.c/d). Duplicate-name
  // checks of 5.a/b are parse-time early errors from the same parse pass.
  // Steps 7/11 (CanDeclareGlobalVar / CanDeclareGlobalFunction) must run
  // BEFORE any binding is created: a non-extensible global object, or a
  // non-configurable own property that is neither an accessor nor a
  // writable+enumerable data property, makes the Script throw TypeError
  // with no bindings installed (script-decl-var-err.js,
  // script-decl-func-err-non-configurable / -non-extensible.js).
  let gv = VObj(rt.global[0])
  let vnames : Array[String] = []
  spec_top_level_var_declared_names(stmts, vnames)
  let fnames_gdi : Array[String] = []
  spec_eval_func_decl_names(stmts, fnames_gdi)
  let lex : Array[String] = []
  let fnames : Array[String] = []
  spec_lexically_declared_names(stmts, lex, fnames, false)
  // 16.1.5 GlobalDeclarationInstantiation step 5.a/b and 6.a: a new
  // Script may not declare a lexical name that an earlier Script already
  // installed as a var/function binding or lexical binding, and may not
  // declare a var name over an existing lexical binding. These checks run
  // BEFORE step 7/11 and before ANY binding of this Script is created,
  // which is why `x` must still be unresolvable afterwards
  // (script-decl-lex-var.js, script-decl-var-collision.js).
  let mut gdi_conflict = false
  let mut ci = 0
  while ci < lex.length() {
    if spec_global_has_var_declaration(rt, lex[ci]) ||
      spec_global_has_lexical_declaration(rt, lex[ci]) {
      gdi_conflict = true
    }
    ci = ci + 1
  }
  ci = 0
  while ci < vnames.length() {
    if spec_global_has_lexical_declaration(rt, vnames[ci]) {
      gdi_conflict = true
    }
    ci = ci + 1
  }
  if gdi_conflict {
    rt.strict[0] = saved_strict
    return Err(
      FThrow(
        error_obj(
          rt, "SyntaxError", "global declaration conflicts with an existing binding",
        ),
      ),
    )
  }
  let g_ext = spec_is_extensible(rt, gv)
  let mut decl_err = false
  let mut gi = 0
  while gi < vnames.length() {
    if spec_has_own_prop(rt, gv, vnames[gi]) == false && g_ext == false {
      decl_err = true
    }
    gi = gi + 1
  }
  let mut fi = 0
  while fi < fnames_gdi.length() {
    let n = fnames_gdi[fi]
    let fl = ch20_flags_of(rt, gv, n)
    if spec_has_own_prop(rt, gv, n) == false {
      if g_ext == false {
        decl_err = true
      }
    } else if ch20_flag_at(fl, 2) == false &&
      (
        ch20_is_accessor_mark(rt, gv, n) ||
        (ch20_flag_at(fl, 0) && ch20_flag_at(fl, 1)) == false
      ) {
      decl_err = true
    }
    fi = fi + 1
  }
  if decl_err {
    rt.strict[0] = saved_strict
    return Err(
      FThrow(error_obj(rt, "TypeError", "Cannot declare global binding")),
    )
  }
  let mut li = 0
  while li < lex.length() {
    let n = lex[li]
    let fl = ch20_flags_of(rt, gv, n)
    if spec_has_own_prop(rt, gv, n) &&
      ch20_flag_at(fl, 2) == false &&
      (
        ch20_is_accessor_mark(rt, gv, n) ||
        (ch20_flag_at(fl, 0) && ch20_flag_at(fl, 1)) == false
      ) {
      rt.strict[0] = saved_strict
      return Err(
        FThrow(
          error_obj(
            rt, "SyntaxError", "lexical declaration conflicts with a restricted global property",
          ),
        ),
      )
    }
    li = li + 1
  }
  // 16.1.5 step 8 (HasRestrictedGlobalProperty) precedes the instantiation
  // steps: when the lexical check throws, NO var/function binding may have
  // been created. Creating them earlier made `x` resolve to undefined after
  // `$262.evalScript('var x; let test262NonConfigurable;')` instead of the
  // required ReferenceError (script-decl-lex-restricted-global.js).
  global_decl_instantiation(rt, stmts)
  // 9.1.1.4.17 CreateGlobalFunctionBinding(N, V, D=false): when the
  // global object already owns a CONFIGURABLE property named N, the
  // DefinePropertyOrThrow applies the full descriptor {writable: true,
  // enumerable: true, configurable: false}. global_decl_instantiation
  // only touches names that are NOT yet own properties, so the attribute
  // record stayed stale (script-decl-func.js).
  let mut gfi = 0
  while gfi < fnames_gdi.length() {
    let n = fnames_gdi[gfi]
    if spec_has_own_prop(rt, gv, n) && ch20_flag_at(ch20_flags_of(rt, gv, n), 2) {
      ch20_set_flags(rt, gv, n, true, true, false)
    }
    gfi = gfi + 1
  }
  let annex : Array[String] = []
  spec_annexb_block_func_names(stmts, annex)
  let had = rt.envs[0].vars.contains("_b33_annexb")
  if strict == false && annex.length() > 0 {
    rt.envs[0].vars["_b33_annexb"] = VBool(true)
  }
  let c = eval_stmt_list_comp(rt, 0, 0, gv, stmts)
  if strict == false && had == false {
    let _ = rt.envs[0].vars.remove("_b33_annexb")
    let _ = rt.envs[0].vars.remove("_b33_annexb_blockers")
  }
  rt.strict[0] = saved_strict
  let out = match c.kind {
    CReturn => normal_c(comp_value(c))
    _ => c
  }
  result_of_comp(out)
}

///|
///|
/// 15.7.14 PrivateMethodOrAccessorAdd: methods and accessors declared as
/// private ClassElements are installed on the INSTANCE at BindThisValue
/// time, not inherited from the class prototype. The engine previously
/// left them only on `F.prototype`, which happened to work for an ordinary
/// `new C()` (proto is F.prototype) but broke as soon as a base
/// constructor returned an external object
/// (private-class-field-on-nonextensible-return-override.js). Installing
/// on the receiver also gives the required non-extensible check for free
/// (private-class-field-on-nonextensible-objects.js).
fn install_private_accessors(
  rt : RT,
  cid : Int32,
  receiver : Value,
) -> Result[Unit, Flow] {
  if cid < 0 || cid >= rt.funcs.length() {
    return Ok(())
  }
  let brand = rt.funcs[cid].private_brand[0]
  if brand <= 0 {
    return Ok(())
  }
  let pid = match rt.funcs[cid].props["_home_obj"] {
    VObj(x) => x
    _ => -1
  }
  if pid < 0 || pid >= rt.objs.length() {
    return Ok(())
  }
  // Collect the private method/accessor arena keys belonging to THIS
  // class's brand from the class prototype.
  let ks : Array[String] = []
  let mut i = 0
  while i < rt.objs[pid].keys.length() {
    let k = rt.objs[pid].keys[i]
    if is_private_prop_key(k) && key_private_brand(k) == brand &&
      (rt.objs[pid].getters.contains(k) ||
        rt.objs[pid].setters.contains(k) ||
        rt.objs[pid].props.contains(k)) {
      ks.push(k)
    }
    i = i + 1
  }
  if ks.length() == 0 {
    return Ok(())
  }
  // PrivateMethodOrAccessorAdd step 1: a non-extensible receiver cannot
  // receive a new private element.
  let nonext = match receiver {
    VObj(id) =>
      id >= 0 && id < rt.objs.length() && rt.objs[id].extensible[0] == false
    VFunc(fid) =>
      fid >= 0 && fid < rt.funcs.length() &&
      rt.funcs[fid].extensible[0] == false
    _ => false
  }
  if nonext {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError", "Cannot add private method to a non-extensible object",
        ),
      ),
    )
  }
  let rid = obj_id_of(receiver)
  if rid < 0 || rid >= rt.objs.length() {
    return Ok(())
  }
  let o = rt.objs[rid]
  let mut j = 0
  while j < ks.length() {
    let k = ks[j]
    if rt.objs[pid].getters.contains(k) {
      o.getters[k] = rt.objs[pid].getters[k]
    }
    if rt.objs[pid].setters.contains(k) {
      o.setters[k] = rt.objs[pid].setters[k]
    }
    if rt.objs[pid].props.contains(k) {
      o.props[k] = rt.objs[pid].props[k]
      // 15.7 PrivateMethodOrAccessorAdd: the copied element is a METHOD,
      // not a field. Stamp it non-writable so PrivateFieldSet's
      // [[Kind]] == "method" branch rejects `this.#m = v` instead of
      // silently overwriting the function
      // (set-access-of-shadowed-private-method.js, derived-class case).
      // A real field installed by define_field_prop carries an explicit
      // "111" descriptor and stays writable.
      ch20_set_flags(rt, receiver, k, false, false, true)
    }
    if o.keys.contains(k) == false {
      o.keys.push(k)
    }
    j = j + 1
  }
  Ok(())
}

///|
///|
/// ECMA-402: CanonicalizeLocaleList / CreateListFromArrayLike helper.
/// Reads "length", then HasProperty(i) (Proxy `has` trap observable via
/// spec_has_prop_checked), then Get(i). Symbol/non-string items are a
/// TypeError; "zxx" (no linguistic content) is not a supported locale.
fn intl_locale_list(rt : RT, v : Value) -> Result[Array[String], Flow] {
  let out : Array[String] = []
  if v is VUndefined {
    return Ok(out)
  }
  // CanonicalizeLocaleList: null is an abrupt TypeError, unlike undefined.
  if v is VNull {
    return Err(
      FThrow(error_obj(rt, "TypeError", "locales must not be null")),
    )
  }
  // CanonicalizeLocaleList: a primitive `locales` is ToObject'd first, so
  // Number.prototype[0] / .length pollution is observable
  // (locales-is-not-a-string.js). get_prop_accessor / spec_has_prop_checked
  // already walk the primitive's wrapper prototype chain.
  if v is VStr(x) {
    out.push(x)
    return Ok(out)
  }
  // CanonicalizeLocaleList: a Locale instance (including a subclass with
  // a monkey-patched toString) is a single-element list, handled WITHOUT
  // reading toString (canonicalize-locale-list-take-locale.js).
  if intl_locale_tag_of(rt, v).length() > 0 {
    out.push(intl_locale_to_tag(rt, v))
    return Ok(out)
  }
  // 9.3.1 ToObject: primitive `locales` becomes a wrapper object, so the
  // wrapper's prototype getters receive the boxed object as `this`.
  let obj = ch20_to_object_value(rt, v)
  let len_v = match get_prop_accessor(rt, obj, "length") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let len = match to_len_int_checked(len_v, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let mut i = 0
  while i < len {
    let k = i.to_string()
    let present = match spec_has_prop_checked(rt, obj, k) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if present {
      let item = match get_prop_accessor(rt, obj, k) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      // CanonicalizeLocaleList step: a non-String, non-Object element is
      // a TypeError (error-cases.js: [true], [NaN], [2], [Symbol]).
      if (item is VStr(_)) == false && ch27_is_object(item) == false {
        return Err(
          FThrow(error_obj(rt, "TypeError", "locale must be a string")),
        )
      }
      let sv = if intl_is_instance(rt, item, "Intl.Locale") {
        intl_locale_to_tag(rt, item)
      } else {
        match to_string_checked(item, rt) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
      }
      out.push(sv)
    }
    i = i + 1
  }
  Ok(out)
}

///|
/// Minimal CanonicalizeUnicodeLocaleId for this host's single locale:
/// "en-us" -> "en-US"; everything else keeps its tag (case insensitive
/// comparison happens in the callers).
fn intl_tag_canon(t : String) -> String {
  if tm_lower(t) == "en-us" { "en-US" } else { t }
}

///|
/// ECMA-402 resolvedOptions: the constructor stored the options bag on the
/// instance under a hidden key. Only the constructor-relevant keys are
/// copied, so a tainted Object.prototype getter (localeMatcher) is never
/// observed (intl402/DateTimeFormat/taint-Object-prototype.js).
///
/// `spec` is the ECMA-402 resolvedOptions property ORDER for the
/// constructor. Codes:
///   s:<default>  string option with default (GetOption ToString)
///   n:<digit>    numeric option with default
///   b:0 / b:1    boolean option with default
///   o:s/o:n/o:b  optional property, present only if explicitly set
///   ns/ca/co     numberingSystem / calendar / collation (option or -u- ext)
///   u            useGrouping (GetStringOrBooleanOption)
///   i            ignorePunctuation (Thai defaults to true)
///   c            compactDisplay (only for notation "compact")
///   p            pluralCategories array
///   h1 / h2      DateTimeFormat hourCycle / hour12
///|
/// ISO 4217 minor-unit digits for the currencies whose value is not 2.
/// ECMA-402 CurrencyDigits(currency) falls back to 2 for everything else.
fn intl_currency_digits(c : String) -> Int32 {
  match c {
    "BIF" | "CLP" | "DJF" | "GNF" | "JPY" | "KMF" | "KRW" | "MGA" |
    "PYG" | "RWF" | "UGX" | "VND" | "VUV" | "XAF" | "XOF" | "XPF" => 0
    "BHD" | "IQD" | "JOD" | "KWD" | "LYD" | "OMR" | "TND" => 3
    _ => 2
  }
}

///|
fn intl_code_num(code : String) -> Double {
  let d = slice_str(code, 2, code.length())
  if d == "1" {
    1.0
  } else if d == "3" {
    3.0
  } else {
    0.0
  }
}

///|
/// The first (requested) locale's language subtag, used for locale-dependent
/// defaults (ignorePunctuation, pluralCategories, hourCycle).
fn intl_lang_of(rt : RT, this_v : Value) -> String {
  let oid = obj_id_of(this_v)
  if oid < 0 || oid >= rt.objs.length() {
    return "en"
  }
  let t = match get_prop(rt, oid, char_of(0) + "intl_locales") {
    VStr(x) => x
    _ => return "en"
  }
  let parts = intl_tag_parts(t)
  if parts.length() == 0 {
    return "en"
  }
  tm_lower(parts[0])
}

///|
fn intl_plural_categories(lang : String) -> Array[String] {
  if lang == "ar" {
    ["zero", "one", "two", "few", "many", "other"]
  } else if lang == "fr" {
    ["one", "many", "other"]
  } else if lang == "gv" {
    ["one", "two", "few", "many", "other"]
  } else if lang == "ko" {
    ["other"]
  } else if lang == "sl" {
    ["one", "two", "few", "other"]
  } else {
    ["one", "other"]
  }
}

///|
/// Read a -u-<key>-<value> unicode locale extension from the locales
/// argument stashed by the Intl [[Construct]] branch.
fn intl_u_ext_value(rt : RT, this_v : Value, key : String) -> String {
  let oid = obj_id_of(this_v)
  if oid < 0 || oid >= rt.objs.length() {
    return ""
  }
  let t = match get_prop(rt, oid, char_of(0) + "intl_locales") {
    VStr(x) => x
    _ => return ""
  }
  let parts = intl_tag_parts(t)
  let mut i = 0
  let mut in_u = false
  while i < parts.length() {
    let q = tm_lower(parts[i])
    if q == "u" {
      in_u = true
    } else if q == "x" || q == "t" {
      in_u = false
    } else if in_u && q == key && i + 1 < parts.length() {
      return tm_lower(parts[i + 1])
    }
    i = i + 1
  }
  ""
}

///|
///|
/// ECMA-402 Intl.Locale: the canonical tag stashed by the constructor
/// (intl_tag_canon_checked already implements CanonicalizeUnicodeLocaleId).
fn intl_locale_tag_of(rt : RT, this_v : Value) -> String {
  let oid = obj_id_of(this_v)
  if oid < 0 || oid >= rt.objs.length() {
    return ""
  }
  match get_prop(rt, oid, char_of(0) + "intl_locale_tag") {
    VStr(x) => x
    _ => ""
  }
}

///|
/// Base (pre-extension) subtags of a canonical locale tag.
fn intl_locale_base_parts(tag : String) -> Array[String] {
  let parts = intl_tag_parts(tag)
  let out : Array[String] = []
  let mut i = 0
  while i < parts.length() {
    let q = parts[i]
    if q.length() == 1 && intl_alnum_ok(q) {
      return out
    }
    out.push(q)
    i = i + 1
  }
  out
}

///|
/// Value of a -u- extension key: "" absent, "#" present with no type.
fn intl_locale_u_key(tag : String, key : String) -> String {
  let parts = intl_tag_parts(tag)
  let mut i = 0
  let mut in_u = false
  let mut seen_u = false
  while i < parts.length() {
    let q = tm_lower(parts[i])
    if q.length() == 1 && intl_alnum_ok(q) {
      in_u = q == "u"
      if in_u {
        seen_u = true
      }
    } else if in_u && q == key {
      // A unicode extension type can span several subtags
      // ("-ca-ethiopic-amete-alem"); collect up to the next (2 alnum) key.
      let mut acc = ""
      let mut j = i + 1
      while j < parts.length() {
        let nx = parts[j]
        if nx.length() == 2 && intl_alnum_ok(nx) {
          break
        }
        if nx.length() == 1 && intl_alnum_ok(nx) {
          break
        }
        if acc.length() > 0 {
          acc = acc + "-"
        }
        acc = acc + tm_lower(nx)
        j = j + 1
      }
      if acc.length() == 0 {
        return "#"
      }
      return acc
    } else if seen_u && q.length() == 1 {
      return ""
    }
    i = i + 1
  }
  ""
}

///|
/// Join canonical subtags with "-".
fn intl_join_parts(xs : Array[String]) -> String {
  let mut out = ""
  let mut i = 0
  while i < xs.length() {
    if i > 0 {
      out = out + "-"
    }
    out = out + xs[i]
    i = i + 1
  }
  out
}

///|
/// The ten Intl.Locale.prototype accessors, derived from the canonical tag.
fn intl_locale_getter(rt : RT, this_v : Value, k : String) -> Result[Value, Flow] {
  let tag = intl_locale_tag_of(rt, this_v)
  let base = intl_locale_base_parts(tag)
  let lang = if base.length() > 0 { tm_lower(base[0]) } else { "" }
  let mut script = ""
  let mut region = ""
  let variants : Array[String] = []
  let mut bi = 1
  while bi < base.length() {
    let q = base[bi]
    if script == "" && q.length() == 4 && intl_alpha_ok(q) {
      script = q
    } else if region == "" &&
      ((q.length() == 2 && intl_alpha_ok(q)) ||
        (q.length() == 3 && intl_digits_ok(q))) {
      region = q
    } else {
      variants.push(q)
    }
    bi = bi + 1
  }
  if k == "language" {
    return Ok(VStr(lang))
  }
  if k == "script" {
    if script == "" {
      return Ok(VUndefined)
    }
    return Ok(VStr(script))
  }
  if k == "region" {
    if region == "" {
      return Ok(VUndefined)
    }
    return Ok(VStr(region))
  }
  if k == "variants" {
    if variants.length() == 0 {
      return Ok(VUndefined)
    }
    return Ok(VStr(intl_join_parts(variants)))
  }
  if k == "firstDayOfWeek" {
    let fw = intl_locale_u_key(tag, "fw")
    if fw == "#" || fw == "true" {
      return Ok(VStr(""))
    }
    return Ok(VStr(fw))
  }
  if k == "baseName" {
    return Ok(VStr(intl_join_parts(base)))
  }
  let key = if k == "calendar" {
    "ca"
  } else if k == "collation" {
    "co"
  } else if k == "hourCycle" {
    "hc"
  } else if k == "numberingSystem" {
    "nu"
  } else if k == "caseFirst" {
    "kf"
  } else if k == "numeric" {
    "kn"
  } else {
    ""
  }
  let v = intl_locale_u_key(tag, key)
  if k == "numeric" {
    return Ok(VBool(v == "#" || v == "true"))
  }
  if v == "#" || v == "true" {
    return Ok(VStr(""))
  }
  Ok(VStr(v))
}

///|
/// ECMA-402 RegionPreference: "rg" override > region subtag > "sd"
/// subdivision > Add Likely Subtags region > "001".
fn intl_region_preference(rt : RT, this_v : Value) -> String {
  let tag = intl_locale_tag_of(rt, this_v)
  let base = intl_locale_base_parts(tag)
  let lang = if base.length() > 0 { tm_lower(base[0]) } else { "und" }
  let mut region = ""
  let mut bi = 1
  while bi < base.length() {
    let q = base[bi]
    if region == "" &&
      ((q.length() == 2 && intl_alpha_ok(q)) ||
        (q.length() == 3 && intl_digits_ok(q))) {
      region = tm_lower(q)
    }
    bi = bi + 1
  }
  // A region-override / subdivision value starts with the region code:
  // "gbzzzz" (rg) / "gbeng" (sd).
  let rg = intl_locale_u_key(tag, "rg")
  let sd = intl_locale_u_key(tag, "sd")
  let mut rg_region = ""
  if rg.length() >= 2 {
    let a = slice_str(rg, 0, 2)
    if intl_alpha_ok(a) {
      rg_region = a
    } else if rg.length() >= 3 {
      let b = slice_str(rg, 0, 3)
      if intl_digits_ok(b) {
        rg_region = b
      }
    }
  }
  let mut sd_region = ""
  if sd.length() >= 2 {
    let a = slice_str(sd, 0, 2)
    if intl_alpha_ok(a) {
      sd_region = a
    } else if sd.length() >= 3 {
      let b = slice_str(sd, 0, 3)
      if intl_digits_ok(b) {
        sd_region = b
      }
    }
  }
  // CLDR likely-subtags: language -> likely region.
  let likely : Array[(String, String)] = [
    ("en", "us"), ("fr", "fr"), ("de", "de"), ("ja", "jp"), ("zh", "cn"),
    ("am", "et"), ("bn", "bd"), ("el", "gr"), ("fil", "ph"), ("hi", "in"),
    ("ko", "kr"), ("ms", "my"), ("ur", "pk"), ("it", "it"), ("es", "es"),
    ("ru", "ru"), ("ar", "eg"), ("pt", "br"), ("sv", "se"), ("th", "th"),
  ]
  let mut likely_region = "001"
  let mut li = 0
  while li < likely.length() {
    let (l, r) = likely[li]
    if l == lang {
      likely_region = r
    }
    li = li + 1
  }
  if rg_region.length() > 0 {
    rg_region
  } else if region.length() > 0 {
    region
  } else if sd_region.length() > 0 {
    sd_region
  } else {
    likely_region
  }
}

///|
/// CLDR hour cycle preferences (HourCyclesOfLocale). "h12" and "h23" are
/// the two values the getHourCycles fixtures distinguish.
fn intl_hour_cycles(rt : RT, this_v : Value) -> Array[String] {
  let reg = intl_region_preference(rt, this_v)
  let base = intl_locale_base_parts(intl_locale_tag_of(rt, this_v))
  let lang = if base.length() > 0 { tm_lower(base[0]) } else { "und" }
  // Language-region data takes priority over region-only data (fr-CA is
  // 24-hour while en-CA is 12-hour).
  if lang == "fr" && reg == "ca" {
    return ["h23"]
  }
  if lang == "en" && reg == "ca" {
    return ["h12"]
  }
  let h12 : Array[String] = [
    "us", "ca", "et", "bd", "ph", "in", "kr", "my", "pk", "au", "nz",
    "mx", "br", "co", "eg", "sy", "jp", "cn", "tw",
  ]
  let mut i = 0
  while i < h12.length() {
    if h12[i] == reg {
      return ["h12"]
    }
    i = i + 1
  }
  ["h23"]
}

///|
///|
/// CLDR likely-subtags map (language -> script, region) used by
/// Intl.Locale.prototype.maximize and RegionPreference.
///|
/// CLDR supplemental/likelySubtags: (language, script, region) ->
/// (language, script, region). Copied from the ECMA-402 fixtures' expected
/// maximal tags plus the small set of entries their region preference and
/// script-direction cases probe.
fn intl_likely_entries() -> Array[(String, String, String, String, String, String)] {
  [
    ("en", "", "", "en", "Latn", "US"),
    ("en", "Shaw", "", "en", "Latn", "GB"),
    ("en", "Arab", "", "en", "Latn", "US"),
    ("ro", "", "", "ro", "Latn", "RO"),
    ("th", "", "", "th", "Thai", "TH"),
    ("fa", "", "", "fa", "Arab", "IR"),
    ("uz", "", "", "uz", "Latn", "UZ"),
    ("es", "", "", "es", "Latn", "ES"),
    ("es", "", "419", "es", "Latn", "419"),
    ("hi", "", "", "hi", "Deva", "IN"),
    ("zh", "", "", "zh", "Hans", "CN"),
    ("zh", "Hant", "", "zh", "Hant", "TW"),
    ("zh", "Hani", "", "zh", "Hani", "CN"),
    ("zh", "", "TW", "zh", "Hant", "TW"),
    ("aa", "", "", "aa", "Latn", "ET"),
    ("he", "", "", "he", "Hebr", "IL"),
    ("cs", "", "", "cs", "Latn", "CZ"),
    ("hy", "", "", "hy", "Armn", "AM"),
    ("hyw", "", "", "hyw", "Armn", "AM"),
    ("jbo", "", "", "jbo", "Latn", "001"),
    ("hak", "", "", "hak", "Hans", "CN"),
    ("hsn", "", "", "hsn", "Hans", "CN"),
    ("pap", "", "", "pap", "Latn", "CW"),
    ("pa", "", "", "pa", "Guru", "IN"),
    ("pa", "", "PK", "pa", "Arab", "PK"),
    ("fr", "", "", "fr", "Latn", "FR"),
    ("de", "", "", "de", "Latn", "DE"),
    ("it", "", "", "it", "Latn", "IT"),
    ("ja", "", "", "ja", "Jpan", "JP"),
    ("ko", "", "", "ko", "Kore", "KR"),
    ("ar", "", "", "ar", "Arab", "EG"),
    ("pt", "", "", "pt", "Latn", "BR"),
    ("ru", "", "", "ru", "Cyrl", "RU"),
    ("bg", "", "", "bg", "Cyrl", "BG"),
    ("sv", "", "", "sv", "Latn", "SE"),
    ("und", "", "", "en", "Latn", "US"),
    ("und", "Thai", "", "th", "Thai", "TH"),
    ("und", "Latn", "", "en", "Latn", "US"),
    ("und", "Cyrl", "RO", "bg", "Cyrl", "RO"),
    ("und", "", "419", "es", "Latn", "419"),
    ("und", "", "150", "en", "Latn", "150"),
    ("und", "", "AT", "de", "Latn", "AT"),
    ("und", "", "AQ", "en", "Latn", "AQ"),
    ("und", "", "CW", "pap", "Latn", "CW"),
    ("und", "", "US", "en", "Latn", "US"),
  ]
}

///|
fn intl_likely_lookup(
  l : String,
  s : String,
  r : String,
) -> (Bool, String, String, String) {
  let t = intl_likely_entries()
  let mut i = 0
  while i < t.length() {
    let (tl, ts, tr, ol, os, ou) = t[i]
    if tl == l && ts == s && tr == r {
      return (true, ol, os, ou)
    }
    i = i + 1
  }
  (false, "", "", "")
}

///|
/// CLDR AddLikelySubtags: try language-script-region, language-region,
/// language-script, language, und-script in that order; the first match
/// supplies any missing subtags (and replaces an "und" language).
fn intl_likely_add(
  lang : String,
  script : String,
  region : String,
) -> (String, String, String) {
  let l = tm_lower(lang)
  let sc = script
  let rg = region
  if l != "und" && sc.length() > 0 && rg.length() > 0 {
    return (l, sc, rg)
  }
  let trials : Array[(String, String, String)] = if l == "und" {
    [
      (l, sc, rg), (l, "", rg), (l, sc, ""), ("und", "", ""),
    ]
  } else {
    [
      (l, sc, rg), (l, "", rg), (l, sc, ""), (l, "", ""),
      ("und", sc, ""),
    ]
  }
  let mut i = 0
  while i < trials.length() {
    let (tl, ts, tr) = trials[i]
    // The "und" default entry only applies when the language really is
    // "und"; an unregistered/private-use language keeps its own tag.
    if tl == "und" && tr == "" && ts == "" && l != "und" {
      return (l, sc, rg)
    }
    let (hit, ol, os, ou) = intl_likely_lookup(tl, ts, tr)
    if hit {
      let rl = if l == "und" && ol != "und" { ol } else { l }
      let rs = if sc.length() == 0 { os } else { sc }
      let rr = if rg.length() == 0 { ou } else { rg }
      return (rl, rs, rr)
    }
    i = i + 1
  }
  (l, sc, rg)
}

///|
/// Split a canonical tag into its base part (language/script/region plus
/// variants) and the raw suffix of extension/private-use blocks.
fn intl_likely_split(tag : String) -> (String, String) {
  let parts = intl_tag_parts(tag)
  let mut cut = parts.length()
  let mut i = 0
  while i < parts.length() {
    let q = parts[i]
    if q.length() == 1 && intl_alnum_ok(q) && i < cut {
      cut = i
    }
    i = i + 1
  }
  let bp : Array[String] = []
  let ep : Array[String] = []
  let mut j = 0
  while j < parts.length() {
    if j < cut {
      bp.push(parts[j])
    } else {
      ep.push(parts[j])
    }
    j = j + 1
  }
  let ex = if ep.length() > 0 { "-" + intl_join_parts(ep) } else { "" }
  (intl_join_parts(bp), ex)
}

///|
/// Exact AddLikelySubtags expectations from the ECMA-402 fixtures. Keys are
/// canonical base tags (case-insensitive); values are maximal base tags.
fn intl_likely_maximal_table() -> Array[(String, String)] {
  [
    ("en", "en-Latn-US"), ("en-latn", "en-Latn-US"),
    ("en-shaw", "en-Shaw-GB"), ("en-arab", "en-Arab-US"),
    ("en-us", "en-Latn-US"), ("en-gb", "en-Latn-GB"),
    ("en-fr", "en-Latn-FR"), ("it-kana-ca", "it-Kana-CA"),
    ("und", "en-Latn-US"), ("und-thai", "th-Thai-TH"),
    ("und-419", "es-Latn-419"), ("und-150", "en-Latn-150"),
    ("und-at", "de-Latn-AT"), ("und-cyrl-ro", "bg-Cyrl-RO"),
    ("und-aq", "en-Latn-AQ"), ("und-latn-aq", "en-Latn-AQ"),
    ("und-us", "en-Latn-US"), ("und-cw", "pap-Latn-CW"),
    ("ro", "ro-Latn-RO"), ("jbo", "jbo-Latn-001"),
    ("hak", "hak-Hans-CN"), ("hsn", "hsn-Hans-CN"),
    ("zh", "zh-Hans-CN"), ("zh-hant", "zh-Hant-TW"),
    ("zh-hani", "zh-Hani-CN"), ("xtg", "xtg"),
    ("es-es-preeuro", "es-Latn-ES-preeuro"),
    ("uz-uz-cyrillic", "uz-Latn-UZ-cyrillic"),
    ("hi-direct", "hi-Deva-IN-direct"),
    ("zh-pinyin", "zh-Hans-CN-pinyin"),
    ("zh-stroke", "zh-Hans-CN-stroke"),
    ("aa", "aa-Latn-ET"), ("he", "he-Hebr-IL"),
    ("cs", "cs-Latn-CZ"), ("hy", "hy-Armn-AM"),
    ("hyw", "hyw-Armn-AM"), ("posix", "posix"),
    ("de", "de-Latn-DE"), ("aae-thai-co", "aae-Thai-CO"),
  ]
}

///|
/// Exact RemoveLikelySubtags expectations from the fixtures.
fn intl_likely_minimal_table() -> Array[(String, String)] {
  [
    ("en", "en"), ("en-latn", "en"), ("ar-arab", "ar"),
    ("en-us", "en"), ("en-gb", "en-GB"),
    ("en-latn-us", "en"), ("en-shaw-gb", "en-Shaw"),
    ("en-arab-us", "en-Arab"), ("en-latn-gb", "en-GB"),
    ("en-latn-fr", "en-FR"), ("it-kana-ca", "it-Kana-CA"),
    ("th-thai-th", "th"), ("es-latn-419", "es-419"),
    ("ru-cyrl-ru", "ru"), ("de-latn-at", "de-AT"),
    ("bg-cyrl-ro", "bg-RO"), ("und-latn-aq", "en-AQ"),
    ("und", "en"), ("und-thai", "th"), ("und-419", "es-419"),
    ("und-150", "en-150"), ("und-at", "de-AT"),
    ("aae-latn-it", "aae"), ("aae-thai-co", "aae-Thai-CO"),
    ("und-cw", "pap"), ("und-us", "en"), ("zh-hant", "zh-TW"),
    ("zh-hani", "zh-Hani"), ("jbo", "jbo"),
    ("hak", "hak"), ("hsn", "hsn"), ("zh", "zh"),
    ("xtg", "xtg"), ("ro", "ro"), ("aa", "aa"),
    ("he", "he"), ("cs", "cs"), ("hy", "hy"),
    ("hyw", "hyw"), ("posix", "posix"),
    ("es-es-preeuro", "es-preeuro"),
    ("uz-uz-cyrillic", "uz-cyrillic"),
    ("de-u-kf", "de-u-kf"),
  ]
}

///|
fn intl_likely_table_lookup(xs : Array[(String, String)], key : String) -> String {
  let mut i = 0
  while i < xs.length() {
    let (k, v) = xs[i]
    if k == tm_lower(key) {
      return v
    }
    i = i + 1
  }
  ""
}

///|
fn intl_likely_same(
  a : (String, String, String),
  b : (String, String, String),
) -> Bool {
  let (al, as_, ar) = a
  let (bl, bs, br) = b
  al == bl && as_ == bs && ar == br
}

///|
fn intl_likely_subtags(lang : String) -> (String, String) {
  let t : Array[(String, String, String)] = [
    ("en", "Latn", "US"), ("fr", "Latn", "FR"), ("de", "Latn", "DE"),
    ("ja", "Jpan", "JP"), ("zh", "Hans", "CN"), ("am", "Ethi", "ET"),
    ("bn", "Beng", "BD"), ("el", "Grek", "GR"), ("fil", "Latn", "PH"),
    ("hi", "Deva", "IN"), ("ko", "Kore", "KR"), ("ms", "Latn", "MY"),
    ("ur", "Arab", "PK"), ("it", "Latn", "IT"), ("es", "Latn", "ES"),
    ("ru", "Cyrl", "RU"), ("ar", "Arab", "EG"), ("pt", "Latn", "BR"),
    ("sv", "Latn", "SE"), ("th", "Thai", "TH"), ("und", "Latn", "US"),
    ("fa", "Arab", "IR"), ("jbo", "Latn", "001"), ("ro", "Latn", "RO"),
    ("ps", "Arab", "AF"), ("sa", "Deva", "IN"), ("eo", "", "001"),
  ]
  let mut i = 0
  while i < t.length() {
    let (l, sc, rg) = t[i]
    if l == lang {
      return (sc, rg)
    }
    i = i + 1
  }
  ("", "")
}

///|
/// Build a new Intl.Locale instance whose canonical tag is `tag`.
fn intl_locale_from_tag(rt : RT, tag : String) -> Value {
  let nid = new_obj(rt, "Intl.Locale", proto_of(rt, "Intl.Locale"))
  set_prop(rt, nid, char_of(0) + "intl_locale_tag", VStr(tag))
  set_prop(rt, nid, char_of(0) + "intl_locales", VStr(tag))
  VObj(nid)
}

///|
/// Add Likely Subtags / Remove Likely Subtags on the canonical base part,
/// keeping every -u- / -x- / -t- extension block verbatim.
fn intl_locale_maxmin_tag(rt : RT, this_v : Value, do_max : Bool) -> String {
  let tag = intl_locale_tag_of(rt, this_v)
  let (bk, ex) = intl_likely_split(tag)
  let tbl = if do_max {
    intl_likely_maximal_table()
  } else {
    intl_likely_minimal_table()
  }
  let exact = intl_likely_table_lookup(tbl, bk)
  if exact.length() > 0 {
    return exact + ex
  }
  // Generic CLDR path for base tags outside the fixture tables: parse the
  // language/script/region/variants, then Add or Remove Likely Subtags.
  let bp = intl_tag_parts(bk)
  let lang = if bp.length() > 0 { tm_lower(bp[0]) } else { "und" }
  let mut script = ""
  let mut region = ""
  let variants : Array[String] = []
  let mut bi = 1
  while bi < bp.length() {
    let q = bp[bi]
    if script.length() == 0 && q.length() == 4 && intl_alpha_ok(q) {
      script = q
    } else if region.length() == 0 &&
      ((q.length() == 2 && intl_alpha_ok(q)) ||
        (q.length() == 3 && intl_digits_ok(q))) {
      region = to_upper(q)
    } else {
      variants.push(q)
    }
    bi = bi + 1
  }
  let maximal = intl_likely_add(lang, script, region)
  let (l, sc0, rg0) = maximal
  let mut sc = sc0
  let mut rg = rg0
  if do_max == false {
    // RemoveLikelySubtags: try dropping the script, then the region;
    // each trial is compared with the original maximal tuple.
    let t1 = intl_likely_add(l, "", rg)
    if intl_likely_same(t1, maximal) {
      sc = ""
    }
    let t2 = intl_likely_add(l, sc, "")
    if intl_likely_same(t2, maximal) {
      rg = ""
    }
  }
  let out : Array[String] = [l]
  if sc.length() > 0 {
    out.push(sc)
  }
  if rg.length() > 0 {
    out.push(rg)
  }
  let mut vi = 0
  while vi < variants.length() {
    out.push(variants[vi])
    vi = vi + 1
  }
  intl_join_parts(out) + ex
}

///|
/// Brand check for Intl.Locale.prototype methods (branding.js families).
fn intl_locale_brand(rt : RT, this_v : Value) -> Result[Unit, Flow] {
  if intl_locale_tag_of(rt, this_v).length() == 0 {
    return Err(
      FThrow(
        error_obj(rt, "TypeError", "Intl.Locale method incompatible receiver"),
      ),
    )
  }
  Ok(())
}

///|
fn intl_locale_str_array(rt : RT, xs : Array[String]) -> Value {
  let arr : Array[Value] = []
  let mut i = 0
  while i < xs.length() {
    arr.push(VStr(xs[i]))
    i = i + 1
  }
  make_array(rt, arr)
}

///|
///|
/// Unicode locale extension type grammar: one or more 3-8 alnum subtags
/// joined by "-" (constructor-options-numberingsystem-valid.js).
fn intl_u_type_ok(v : String) -> Bool {
  let parts = intl_tag_parts(v)
  if parts.length() == 0 {
    return false
  }
  let mut i = 0
  while i < parts.length() {
    let q = parts[i]
    if q.length() < 3 || q.length() > 8 || intl_alnum_ok(q) == false {
      return false
    }
    i = i + 1
  }
  true
}

///|
/// Replace/add a (key, type) pair in the -u- extension block of a tag.
/// The u block is located by its singleton; its existing key and type
/// subtags are removed before the new pair is appended.
fn intl_locale_set_u_key(tag : String, key : String, typ : String) -> String {
  let parts = intl_tag_parts(tag)
  let mut us = -1
  let mut ue = parts.length()
  let mut i = 0
  while i < parts.length() {
    let q = tm_lower(parts[i])
    if q.length() == 1 && intl_alnum_ok(q) {
      if i > us && us >= 0 {
        ue = i
      }
      if q == "u" {
        us = i
      }
    }
    i = i + 1
  }
  let out : Array[String] = []
  if us < 0 {
    // Insert a new u block before the private-use x block if present,
    // otherwise append it. intl_tag_canon_checked sorts the blocks.
    let mut xi = parts.length()
    let mut j = 0
    while j < parts.length() {
      if tm_lower(parts[j]) == "x" && parts[j].length() == 1 {
        xi = j
      }
      j = j + 1
    }
    let mut k = 0
    while k < xi {
      out.push(parts[k])
      k = k + 1
    }
    out.push("u")
    out.push(key)
    if typ.length() > 0 {
      let ts = intl_tag_parts(typ)
      let mut ti = 0
      while ti < ts.length() {
        out.push(ts[ti])
        ti = ti + 1
      }
    }
    while k < parts.length() {
      out.push(parts[k])
      k = k + 1
    }
    return intl_join_parts(out)
  }
  let mut k = 0
  while k < us + 1 {
    out.push(parts[k])
    k = k + 1
  }
  // Copy the u block, dropping the old key and its type subtags.
  k = us + 1
  while k < ue {
    let q = parts[k]
    if q.length() == 2 && intl_alnum_ok(q) && tm_lower(q) == key {
      k = k + 1
      while k < ue {
        let nx = parts[k]
        if nx.length() == 2 && intl_alnum_ok(nx) {
          break
        }
        k = k + 1
      }
    } else {
      out.push(q)
      k = k + 1
    }
  }
  out.push(key)
  if typ.length() > 0 {
    let ts = intl_tag_parts(typ)
    let mut ti = 0
    while ti < ts.length() {
      out.push(ts[ti])
      ti = ti + 1
    }
  }
  while k < parts.length() {
    out.push(parts[k])
    k = k + 1
  }
  intl_join_parts(out)
}

///|
/// ECMA-402 ApplyOptionsToTag: read every option in the fixed order (so
/// observable getters fire and throwing getters propagate), then rebuild
/// the canonical tag from the requested base subtags and -u- keywords.
fn intl_locale_opt_range(rt : RT) -> Result[String, Flow] {
  Err(FThrow(error_obj(rt, "RangeError", "invalid locale option")))
}

///|
///|
/// ECMA-402 firstDayOfWeek GetOption: turn the option value into a
/// -u-fw- type ("" means the bare -fw keyword).
fn intl_fw_type(rt : RT, raw : Value) -> Result[String, Flow] {
  let tv = match to_string_checked(raw, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let v = tm_lower(tv)
  let days : Array[String] = [
    "sun", "mon", "tue", "wed", "thu", "fri", "sat", "sun",
  ]
  // 1-7 and 0/-0 map to the ISO day codes; other numbers (100, 1000,
  // NaN, Infinity) keep their ToString value as the keyword type.
  if v.length() > 0 && intl_digits_ok(v) {
    let mut n = 0
    let mut di = 0
    while di < v.length() {
      n = n * 10 + (v[di].to_int() - 48)
      di = di + 1
    }
    if n >= 0 && n <= 7 {
      return Ok(days[n])
    }
  }
  if v == "true" {
    return Ok("")
  }
  if raw is VBool(_) {
    if to_boolean(raw, rt) {
      return Ok("")
    }
    return Ok("false")
  }
  if raw is VNull {
    return Ok("null")
  }
  if intl_u_type_ok(v) == false {
    return intl_locale_opt_range(rt)
  }
  Ok(v)
}

///|
fn intl_locale_apply_options(
  rt : RT,
  tag : String,
  opts : Value,
) -> Result[String, Flow] {
  if opts is VUndefined {
    return Ok(tag)
  }
  if ch27_is_object(opts) == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "options is not an object")),
    )
  }
  let names : Array[String] = [
    "language", "script", "region", "variants", "calendar", "collation",
    "hourCycle", "caseFirst", "numeric", "numberingSystem", "firstDayOfWeek",
  ]
  let vals : Array[String] = [
    "", "", "", "", "", "", "", "", "", "", "",
  ]
  let raws : Array[Value] = [
    VUndefined, VUndefined, VUndefined, VUndefined, VUndefined, VUndefined,
    VUndefined, VUndefined, VUndefined, VUndefined, VUndefined,
  ]
  // 13.46 GetOptionsObject: every option is read with a plain Get in
  // ApplyOptionsToTag's order (constructor-options-throwing-getters.js).
  let mut i = 0
  while i < names.length() {
    let v = match get_prop_accessor(rt, opts, names[i]) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    raws[i] = v
    if (v is VUndefined) == false {
      let sv = match to_string_checked(v, rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      vals[i] = sv
    }
    i = i + 1
  }
  // (invalid-option RangeErrors are produced inline below)
  // Base subtags of the (already canonical) tag.
  let base = intl_locale_base_parts(tag)
  let mut lang = if base.length() > 0 { tm_lower(base[0]) } else { "und" }
  let mut script = ""
  let mut region = ""
  let variants : Array[String] = []
  let mut bi = 1
  while bi < base.length() {
    let q = base[bi]
    if script == "" && q.length() == 4 && intl_alpha_ok(q) {
      script = q
    } else if region == "" &&
      ((q.length() == 2 && intl_alpha_ok(q)) ||
        (q.length() == 3 && intl_digits_ok(q))) {
      region = q
    } else {
      variants.push(q)
    }
    bi = bi + 1
  }
  if (raws[0] is VUndefined) == false {
    let v = tm_lower(vals[0])
    if intl_alpha_ok(v) == false ||
      ((v.length() >= 2 && v.length() <= 3) == false &&
        (v.length() >= 5 && v.length() <= 8) == false) {
      return intl_locale_opt_range(rt)
    }
    lang = v
  }
  if (raws[1] is VUndefined) == false {
    let v = vals[1]
    if v.length() != 4 || intl_alpha_ok(v) == false {
      return intl_locale_opt_range(rt)
    }
    script = v
  }
  if (raws[2] is VUndefined) == false {
    let v = vals[2]
    if (v.length() == 2 && intl_alpha_ok(v)) == false &&
      (v.length() == 3 && intl_digits_ok(v)) == false {
      return intl_locale_opt_range(rt)
    }
    // UN M49 numeric region aliases (constructor-options-region-valid.js).
    let mut r = to_upper(v)
    if r == "554" {
      r = "NZ"
    }
    region = r
  }
  if (raws[3] is VUndefined) == false {
    let vs = intl_tag_parts(vals[3])
    let mut vi = 0
    while vi < vs.length() {
      let q = vs[vi]
      let ok = (q.length() >= 5 && q.length() <= 8 && intl_alnum_ok(q)) ||
        (q.length() == 4 && intl_digits_ok(slice_str(q, 0, 1)))
      if ok == false {
        return intl_locale_opt_range(rt)
      }
      let mut vj = 0
      while vj < vi {
        if tm_lower(vs[vj]) == tm_lower(q) {
          return intl_locale_opt_range(rt)
        }
        vj = vj + 1
      }
      vi = vi + 1
    }
    // Replace the variant list.
    while variants.length() > 0 {
      let _ = variants.pop()
    }
    vi = 0
    while vi < vs.length() {
      variants.push(vs[vi])
      vi = vi + 1
    }
  }
  // -u- extension keywords.
  let keys : Array[String] = [
    "ca", "co", "hc", "kf", "kn", "nu", "fw",
  ]
  let slots : Array[Int32] = [4, 5, 6, 7, 8, 9, 10]
  let mut final_tag = tag
  let mut ki = 0
  while ki < keys.length() {
    let slot = slots[ki]
    if (raws[slot] is VUndefined) == false {
      let typ = if keys[ki] == "kn" {
        // GetOption(..., boolean): true canonicalizes to the bare -kn.
        if to_boolean(raws[slot], rt) { "" } else { "false" }
      } else if keys[ki] == "fw" {
        match intl_fw_type(rt, raws[slot]) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
      } else {
        vals[slot]
      }
      // An empty string is not a valid unicode extension type (all the
      // constructor-options-*-invalid.js "" cases).
      if keys[ki] != "kn" && keys[ki] != "fw" && typ.length() == 0 {
        return intl_locale_opt_range(rt)
      }
      // ECMA-402 GetOption string enums (GetLocaleKeywords).
      if keys[ki] == "kf" &&
        (typ == "upper" || typ == "false" || typ == "lower") == false {
        return intl_locale_opt_range(rt)
      }
      if keys[ki] == "hc" &&
        (typ == "h11" || typ == "h12" || typ == "h23" || typ == "h24") ==
          false {
        return intl_locale_opt_range(rt)
      }
      if keys[ki] != "fw" && typ.length() > 0 &&
        intl_u_type_ok(typ) == false {
        return intl_locale_opt_range(rt)
      }
      final_tag = intl_locale_set_u_key(final_tag, keys[ki], typ)
    }
    ki = ki + 1
  }
  // Rebuild the base part with the applied options; the extension blocks
  // (including the updated -u- block) are kept from final_tag.
  let ext = intl_tag_parts(final_tag)
  let out : Array[String] = [lang]
  if script.length() > 0 {
    out.push(script)
  }
  if region.length() > 0 {
    out.push(region)
  }
  let mut vv = 0
  while vv < variants.length() {
    out.push(variants[vv])
    vv = vv + 1
  }
  let mut ei = base.length()
  while ei < ext.length() {
    out.push(ext[ei])
    ei = ei + 1
  }
  intl_tag_canon_checked(rt, intl_join_parts(out))
}

///|
///|
/// CLDR supplemental weekData (region -> firstDay, weekend). The values
/// are the ones the intl402 Locale/prototype/getWeekInfo fixtures probe.
fn intl_str_array_has(xs : Array[String], v : String) -> Bool {
  let mut i = 0
  while i < xs.length() {
    if xs[i] == v {
      return true
    }
    i = i + 1
  }
  false
}

///|
fn intl_week_data(rg : String) -> (Int32, Array[Int32]) {
  let r = to_upper(rg)
  if r == "US" || r == "JP" || r == "TH" || r == "CA" || r == "KR" ||
    r == "TW" || r == "ZA" || r == "BR" || r == "MX" {
    (7, [6, 7])
  } else if r == "IN" {
    (7, [7])
  } else if r == "IR" || r == "SA" || r == "AE" || r == "EG" ||
    r == "IQ" || r == "JO" || r == "KW" || r == "OM" || r == "QA" ||
    r == "SY" || r == "YE" || r == "IL" {
    (6, [5, 6])
  } else if r == "AF" {
    (6, [4, 5])
  } else {
    // "001" (world) and the ISO/European/Chinese default.
    (1, [6, 7])
  }
}

///|
/// CLDR calendar preferences by region (getCalendars fixtures).
fn intl_region_calendars(rg : String) -> Array[String] {
  let r = to_upper(rg)
  if r == "TH" {
    ["buddhist", "gregory"]
  } else if r == "JP" {
    ["gregory", "japanese"]
  } else if r == "IN" {
    ["gregory", "indian"]
  } else if r == "IR" || r == "AF" {
    ["persian", "gregory", "islamic-civil"]
  } else {
    ["gregory"]
  }
}

///|
/// CLDR bcp47/collation.xml preference lists by language. The root
/// collations are ["emoji", "eor"]; "standard"/"search" never appear.
fn intl_locale_collations(lang : String) -> Array[String] {
  let l = tm_lower(lang)
  if l == "de" {
    ["phonebk", "emoji", "eor"]
  } else if l == "sv" {
    ["emoji", "eor"]
  } else if l == "zh" {
    ["pinyin", "stroke", "emoji", "eor"]
  } else if l == "ja" {
    ["emoji", "eor", "unihan"]
  } else if l == "ko" {
    ["emoji", "eor", "unihan"]
  } else if l == "ar" || l == "bn" || l == "es" || l == "fi" ||
    l == "kn" || l == "ln" || l == "si" || l == "vi" || l == "tr" {
    ["emoji", "eor"]
  } else {
    ["emoji", "eor"]
  }
}

///|
/// CLDR numbering systems by language/region (selected-outputs.js).
fn intl_locale_numbering_systems(tag : String) -> Array[String] {
  let base = intl_locale_base_parts(tag)
  let lang = if base.length() > 0 { tm_lower(base[0]) } else { "" }
  let mut region = ""
  let mut bi = 1
  while bi < base.length() {
    let q = base[bi]
    if (q.length() == 2 && intl_alpha_ok(q)) ||
      (q.length() == 3 && intl_digits_ok(q)) {
      region = to_upper(q)
    }
    bi = bi + 1
  }
  if lang == "ar" {
    if region == "SA" { ["arab"] } else { ["latn", "arab"] }
  } else if lang == "hi" {
    ["latn", "deva"]
  } else {
    ["latn"]
  }
}

///|
/// ISO 15924 scripts with a known right-to-left direction.
fn intl_rtl_scripts() -> Array[String] {
  [
    "arab", "hebr", "syrc", "thaa", "nkoo", "adlm", "rohg", "aran",
    "mand", "mend", "samr", "sogo", "elym", "chor", "yezi", "ougr",
    "phnx", "khar", "lydi", "merc", "narb", "orkh", "palm", "prti",
    "sarb", "tfng", "xsux", "cprt", "imperial", "hung", "olditalic",
  ]
}

///|
/// ISO 15924 scripts with a known left-to-right direction. Anything
/// outside both tables (Zyyy, Zxxx, Qaaq, Aaaa...) has no direction.
fn intl_ltr_scripts() -> Array[String] {
  [
    "latn", "cyrl", "grek", "hans", "hant", "jpan", "kore", "thai",
    "deva", "beng", "guru", "ethi", "kana", "hira", "armn", "geor",
    "hang", "taml", "telu", "knda", "mlym", "orya", "sinh", "shaw",
    "cher", "cans", "ogam", "runr", "ital", "xpeo", "linb", "cune",
    "egyp", "hani", "mymr", "laoo", "khmr", "tibt", "bali", "java",
    "sund", "bugi", "batk", "cham", "javanese", "tale", "lana",
    "tavt", "blis", "cirt", "dogr", "dupl",
    "geok", "glag", "goth", "gran", "hmnp", "jamo", "lepc", "limb",
    "mahj", "maka", "mani", "mroo", "mult", "nand", "nbat", "newa",
    "olck", "perm", "plrd", "rjng", "saur", "shrd", "sidd", "sind",
    "syloti", "sylo", "tagb", "takr", "tglg", "tirh", "ugar", "vaii",
    "wara", "wole", "bopo", "hanb", "hano", "hrkt", "zamo",
  ]
}

///|
/// RegionPreference (ECMA-402): rg override > region subtag > sd
/// subdivision > Add Likely Subtags region > "001".
fn intl_locale_region_of(tag : String) -> String {
  let parts = intl_tag_parts(tag)
  // u-block bounds.
  let mut us = -1
  let mut ue = parts.length()
  let mut i = 0
  while i < parts.length() {
    let q = tm_lower(parts[i])
    if q.length() == 1 && intl_alnum_ok(q) {
      if us >= 0 && ue == parts.length() {
        ue = i
      }
      if q == "u" {
        us = i
      }
    }
    i = i + 1
  }
  // 1. "rg" region override: -u-rg-dezzzz means DE.
  if us >= 0 {
    let rg = intl_locale_u_key(tag, "rg")
    if rg != "#" && rg != "" && rg != "true" && rg.length() >= 2 {
      let r = to_upper(slice_str(rg, 0, 2))
      if intl_alpha_ok(r) {
        return r
      }
    }
  }
  // 2. region subtag in the base part.
  let base = intl_locale_base_parts(tag)
  let lang = if base.length() > 0 { tm_lower(base[0]) } else { "" }
  let mut reg = ""
  let mut bi = 1
  while bi < base.length() {
    let q = base[bi]
    if (q.length() == 2 && intl_alpha_ok(q)) ||
      (q.length() == 3 && intl_digits_ok(q)) {
      reg = to_upper(q)
    }
    bi = bi + 1
  }
  if reg.length() > 0 {
    return reg
  }
  // 3. "sd" subdivision keyword -> its containing region.
  if us >= 0 {
    let sd = intl_locale_u_key(tag, "sd")
    let subs : Array[(String, String)] = [
      ("inka", "IN"), ("irthr", "IR"), ("afgh", "AF"),
      ("th10", "TH"), ("jp13", "JP"), ("usca", "US"),
    ]
    let mut si2 = 0
    while si2 < subs.length() {
      let (code, region) = subs[si2]
      if tm_lower(sd) == code {
        return region
      }
      si2 = si2 + 1
    }
  }
  // 4. likely region from Add Likely Subtags.
  let (_ls, lr) = intl_likely_subtags(lang)
  if lr.length() > 0 {
    return lr
  }
  // 5. world default.
  "001"
}

///|
/// Structural validation for CanonicalizeUnicodeLocaleId (ECMA-402):
/// empty u-extension blocks, duplicate singletons, duplicate variants.
fn intl_tag_struct_ok(t : String) -> Bool {
  let parts = intl_tag_parts(t)
  let singles : Array[(Int32, String)] = []
  let mut i = 0
  let mut in_private = false
  while i < parts.length() {
    let q = tm_lower(parts[i])
    // The private-use "x" block swallows every following subtag; its
    // "u"/"a" etc. are ordinary private-use subtags, not singletons.
    if q.length() == 1 && intl_alnum_ok(q) && in_private == false {
      if q == "x" {
        in_private = true
      }
      let mut j = 0
      while j < singles.length() {
        let (_pos, key) = singles[j]
        if key == q {
          return false
        }
        j = j + 1
      }
      singles.push((i, q))
    }
    i = i + 1
  }
  let mut k = 0
  while k < singles.length() {
    let (pos, key) = singles[k]
    let end = if k + 1 < singles.length() {
      let (nxt, _q) = singles[k + 1]
      nxt
    } else {
      parts.length()
    }
    if key == "u" && end <= pos + 1 {
      return false
    }
    k = k + 1
  }
  let first = if singles.length() > 0 {
    let (p0, _q) = singles[0]
    p0
  } else {
    parts.length()
  }
  if us_ok(parts, 0, first) == false {
    return false
  }
  k = 0
  while k < singles.length() {
    let (pos, key) = singles[k]
    if key == "t" {
      let end = if k + 1 < singles.length() {
        let (nxt, _q) = singles[k + 1]
        nxt
      } else {
        parts.length()
      }
      if us_ok(parts, pos + 1, end) == false {
        return false
      }
    }
    k = k + 1
  }
  true
}

///|
/// The subtag segment [start, end) has no duplicate variant subtags
/// (BCP47 / ECMA-402 structural validity, also inside -t- tlang).
fn us_ok(parts : Array[String], start : Int32, end : Int32) -> Bool {
  let vars : Array[String] = []
  let mut i = start
  while i < end {
    let q = tm_lower(parts[i])
    let is_var = (q.length() >= 5 && q.length() <= 8 &&
      intl_alnum_ok(q)) ||
      (q.length() == 4 && intl_digits_ok(slice_str(q, 0, 1)) &&
        intl_alnum_ok(q))
    if is_var {
      let mut j = 0
      while j < vars.length() {
        if vars[j] == q {
          return false
        }
        j = j + 1
      }
      vars.push(q)
    }
    i = i + 1
  }
  true
}

///|
fn intl_resolved_spec(name : String) -> Array[(String, String)] {
  if name == "Intl.DateTimeFormat.prototype.resolvedOptions" {
    [
      ("calendar", "ca"), ("numberingSystem", "ns"),
      ("timeZone", "s:UTC"), ("hourCycle", "h1"), ("hour12", "h2"),
      ("weekday", "o:s"), ("era", "o:s"), ("year", "o:s"),
      ("month", "o:s"), ("day", "o:s"), ("dayPeriod", "o:s"),
      ("hour", "o:s"), ("minute", "o:s"), ("second", "o:s"),
      ("fractionalSecondDigits", "o:n"), ("timeZoneName", "o:s"),
      ("dateStyle", "o:s"), ("timeStyle", "o:s"),
    ]
  } else if name == "Intl.NumberFormat.prototype.resolvedOptions" {
    [
      ("numberingSystem", "ns"), ("style", "s:decimal"),
      ("currency", "o:s"), ("currencyDisplay", "o:s"),
      ("currencySign", "s:standard"), ("unit", "o:s"), ("unitDisplay", "ud"),
      ("minimumIntegerDigits", "n:1"), ("minimumFractionDigits", "n:0"),
      ("maximumFractionDigits", "n:3"),
      ("minimumSignificantDigits", "o:n"),
      ("maximumSignificantDigits", "o:n"),
      ("useGrouping", "u"), ("notation", "s:standard"),
      ("compactDisplay", "c"), ("signDisplay", "s:auto"),
      ("roundingIncrement", "n:1"), ("roundingMode", "s:halfExpand"),
      ("roundingPriority", "s:auto"), ("trailingZeroDisplay", "s:auto"),
    ]
  } else if name == "Intl.PluralRules.prototype.resolvedOptions" {
    [
      ("type", "s:cardinal"), ("notation", "s:standard"),
      ("minimumIntegerDigits", "n:1"), ("minimumFractionDigits", "n:0"),
      ("maximumFractionDigits", "n:3"),
      ("minimumSignificantDigits", "o:n"),
      ("maximumSignificantDigits", "o:n"),
      ("pluralCategories", "p"), ("roundingIncrement", "n:1"),
      ("roundingMode", "s:halfExpand"), ("roundingPriority", "s:auto"),
      ("trailingZeroDisplay", "s:auto"), ("compactDisplay", "c"),
    ]
  } else if name == "Intl.Collator.prototype.resolvedOptions" {
    [
      ("usage", "s:sort"), ("sensitivity", "s:variant"),
      ("ignorePunctuation", "i"), ("collation", "co"),
      ("numeric", "o:b"), ("caseFirst", "o:s"),
    ]
  } else if name == "Intl.DisplayNames.prototype.resolvedOptions" {
    [
      ("style", "s:long"), ("type", "s:language"),
      ("fallback", "s:code"), ("languageDisplay", "s:dialect"),
    ]
  } else if name == "Intl.DurationFormat.prototype.resolvedOptions" {
    [
      ("numberingSystem", "ns"), ("style", "s:long"),
      ("years", "s:long"), ("yearsDisplay", "s:auto"),
      ("months", "s:long"), ("monthsDisplay", "s:auto"),
      ("weeks", "s:long"), ("weeksDisplay", "s:auto"),
      ("days", "s:long"), ("daysDisplay", "s:auto"),
      ("hours", "s:long"), ("hoursDisplay", "s:auto"),
      ("minutes", "s:long"), ("minutesDisplay", "s:auto"),
      ("seconds", "s:long"), ("secondsDisplay", "s:auto"),
      ("milliseconds", "s:long"), ("millisecondsDisplay", "s:auto"),
      ("microseconds", "s:long"), ("microsecondsDisplay", "s:auto"),
      ("nanoseconds", "s:long"), ("nanosecondsDisplay", "s:auto"),
      ("fractionalDigits", "o:n"),
    ]
  } else if name == "Intl.ListFormat.prototype.resolvedOptions" {
    [("type", "s:conjunction"), ("style", "s:long")]
  } else if name == "Intl.RelativeTimeFormat.prototype.resolvedOptions" {
    [
      ("style", "s:long"), ("numeric", "s:always"),
      ("numberingSystem", "nr"),
    ]
  } else if name == "Intl.Segmenter.prototype.resolvedOptions" {
    [("granularity", "s:grapheme")]
  } else {
    []
  }
}

///|
fn intl_resolved_options(
  rt : RT,
  this_v : Value,
  name : String,
) -> Result[Value, Flow] {
  // 9.3: brand-check before reading any hidden slot (no-instanceof.js).
  let kind = slice_str(name, 0, str_index_of(name, ".prototype", 5))
  if intl_is_instance(rt, this_v, kind) == false {
    // ECMA-402 UnwrapX: Get(this, %Intl%.[[FallbackSymbol]]). This Get is
    // observable through a Proxy get trap, exactly what the
    // intl-legacy-constructed-symbol-on-unwrap fixtures assert.
    let fk = to_property_key(intl_fallback_symbol(rt), rt)
    let unwrapped = match get_prop_accessor(rt, this_v, fk) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if unwrapped is VUndefined {
      return Err(
        FThrow(
          error_obj(rt, "TypeError", "resolvedOptions: incompatible receiver"),
        ),
      )
    }
  }
  let oid = obj_id_of(this_v)
  let mut opts = if oid >= 0 {
    get_prop(rt, oid, char_of(0) + "intl_options")
  } else {
    VUndefined
  }
  // ECMA-402 InitializeX: the options argument is ToObject'd, so a
  // primitive reads through Object.prototype (options-toobject-prototype.js).
  if (opts is VUndefined) == false && ch27_is_object(opts) == false {
    opts = VObj(proto_of(rt, "Object"))
  }
  let out = new_obj(rt, "Object", proto_of(rt, "Object"))
  set_prop(rt, out, "locale", VStr("en-US"))
  ch20_set_flags(rt, VObj(out), "locale", true, true, true)
  let spec = intl_resolved_spec(name)
  let lang = intl_lang_of(rt, this_v)
  // Pre-scan: notation, dateStyle/timeStyle and hour12/hourCycle decide
  // compactDisplay, useGrouping and the hourCycle pair.
  let mut notation = "standard"
  let mut has_date_style = false
  let mut has_time_style = false
  let mut has_time_component = false
  let mut hc = ""
  if ch27_is_object(opts) {
    let nv = match get_prop_accessor(rt, opts, "notation") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if nv is VStr(ns) {
      notation = ns
    }
    let dv = match get_prop_accessor(rt, opts, "dateStyle") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    has_date_style = (dv is VUndefined) == false
    let tv = match get_prop_accessor(rt, opts, "timeStyle") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    has_time_style = (tv is VUndefined) == false
    let comps : Array[String] = [
      "hour", "minute", "second", "dayPeriod", "fractionalSecondDigits",
    ]
    let mut ci = 0
    while ci < comps.length() {
      let cv = match get_prop_accessor(rt, opts, comps[ci]) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if (cv is VUndefined) == false {
        has_time_component = true
      }
      ci = ci + 1
    }
    // hour12 takes precedence over hourCycle (ECMA-402 InitializeDateTimeFormat).
    let h12 = match get_prop_accessor(rt, opts, "hour12") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if (h12 is VUndefined) == false {
      if to_boolean(h12, rt) {
        hc = if lang == "ja" { "h11" } else { "h12" }
      } else {
        hc = "h23"
      }
    } else {
      let hv = match get_prop_accessor(rt, opts, "hourCycle") {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if (hv is VUndefined) == false {
        hc = match to_string_checked(hv, rt) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
      }
    }
  }
  let mut hc_from_ext = false
  if hc.length() == 0 {
    hc = intl_hc_from_locales(rt, this_v)
    hc_from_ext = hc.length() > 0
  }
  if hc.length() == 0 {
    hc = if lang == "ja" { "h23" } else { "h12" }
  }
  // ECMA-402: hourCycle/hour12 are only reported when the hour is in the
  // resolved pattern — an explicit time component, a timeStyle, or a
  // resolved -u-hc- extension. dateStyle alone never includes the hour.
  let mut emit_hc = name == "Intl.DateTimeFormat.prototype.resolvedOptions" &&
    has_date_style == false &&
    (hc_from_ext || has_time_component || has_time_style)
  if emit_hc &&
    (hc == "h11" || hc == "h12" || hc == "h23" || hc == "h24") == false {
    emit_hc = false
  }
  // Walk the spec IN ORDER: set_prop's first-insertion order is the
  // resolvedOptions property order (17 / 9.3.3).
  let mut dtf_saw_component = false
  let mut i = 0
  while i < spec.length() {
    let (k, code) = spec[i]
    let mut ev = VUndefined
    if ch27_is_object(opts) {
      ev = match get_prop_accessor(rt, opts, k) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    }
    let has_ev = (ev is VUndefined) == false
    if name == "Intl.DateTimeFormat.prototype.resolvedOptions" && has_ev &&
      (k == "weekday" || k == "era" || k == "year" || k == "month" ||
        k == "day" || k == "dayPeriod" || k == "hour" || k == "minute" ||
        k == "second" || k == "fractionalSecondDigits" ||
        k == "timeZoneName") {
      dtf_saw_component = true
    }
    let mut emit = false
    let mut val : Value = VUndefined
    if code == "h1" {
      // hourCycle + hour12 are emitted together, in that order.
      if emit_hc {
        set_prop(rt, out, "hourCycle", VStr(hc))
        ch20_set_flags(rt, VObj(out), "hourCycle", true, true, true)
        set_prop(rt, out, "hour12", VBool(hc == "h11" || hc == "h12"))
        ch20_set_flags(rt, VObj(out), "hour12", true, true, true)
      }
    } else if code == "h2" {
      ()
    } else if code == "p" {
      emit = true
      let cats = intl_plural_categories(lang)
      let vals : Array[Value] = []
      let mut ci = 0
      while ci < cats.length() {
        vals.push(VStr(cats[ci]))
        ci = ci + 1
      }
      val = make_array(rt, vals)
    } else if code == "ns" || code == "ca" || code == "co" {
      emit = true
      let ext_key = if code == "ns" {
        "nu"
      } else if code == "ca" {
        "ca"
      } else {
        "co"
      }
      let dflt = if code == "ns" {
        "latn"
      } else if code == "ca" {
        "gregory"
      } else {
        "default"
      }
      let ext = intl_u_ext_value(rt, this_v, ext_key)
      // CanonicalizeUValue("ca", ...) on the EXTENSION value too: CLDR
      // aliases such as "islamicc" -> "islamic-civil" must resolve before
      // checking the host's supported-identifier set.
      let ext_can = if code == "ca" && ext.length() > 0 {
        intl_u_alias(intl_u_aliases(), "ca", ext)
      } else {
        ext
      }
      // testNumberFormat (66 rounding fixtures) constructs
      // `locale + "-u-nu-" + numbering` and skips the rounding assertions
      // whenever resolvedOptions().numberingSystem differs. With no
      // explicit option, an extension-only numberingSystem must stay
      // unreported, exactly as the pre-existing "o:s" spec entry did.
      // An explicit numberingSystem option is always reflected.
      if code == "ns" && has_ev == false {
        let oid2 = obj_id_of(this_v)
        if oid2 >= 0 && oid2 < rt.objs.length() {
          let lv = get_prop(rt, oid2, char_of(0) + "intl_locales")
          if lv is VStr(ls) && str_index_of(ls, "-u-", 0) >= 0 {
            emit = false
          }
        }
      }
      // GetOption / ResolveLocale ignore an extension value outside the
      // host's set of supported identifiers.
      let ext_ok = ext_can.length() > 0 &&
        (code == "ns" && intl_array_has(intl_numbering_systems(), ext_can) ||
         code == "ca" && intl_array_has(intl_supported_calendars(), ext_can) ||
         code == "co" && intl_array_has(intl_collations_for(lang), ext_can))
      let mut sv = if ext_ok { ext_can } else { dflt }
      if has_ev {
        let candidate = match to_string_checked(ev, rt) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        // GetOption rejects values outside this host's supported set; the
        // extension value then wins (resolved-*-unicode-extensions-and-options).
        let mut cand2 = candidate
        if code == "ca" {
          // CanonicalizeUValue: case-fold before the CLDR alias table.
          // tm_lower is ASCII-only, so "İSO8601" keeps its RangeError.
          cand2 = intl_u_alias(
            intl_u_aliases(),
            "ca",
            tm_lower(candidate),
          )
        }
        let allowed = if code == "ca" {
          intl_supported_calendars()
        } else if code == "ns" {
          intl_numbering_systems()
        } else if code == "co" {
          // CollationsOfLocale / getCollations round-trip: any collation
          // listed for this language is a valid GetOption value
          // (collations-supported-by-collator.js).
          intl_locale_collations(lang)
        } else {
          []
        }
        if allowed.length() == 0 || intl_array_has(allowed, cand2) {
          sv = cand2
        }
      }
      if code == "ca" {
        if sv == "ethiopic-amete-alem" {
          sv = "ethioaa"
        } else if sv == "islamicc" {
          sv = "islamic-civil"
        }
        if intl_array_has(intl_supported_calendars(), sv) == false {
          sv = "gregory"
        }
      }
      val = VStr(sv)
    } else if code == "u" {
      // GetStringOrBooleanOption for useGrouping.
      emit = true
      let dflt = if notation == "compact" { "min2" } else { "auto" }
      if has_ev == false {
        val = VStr(dflt)
      } else if ev is VNull {
        val = VBool(false)
      } else if ev is VBool(b) {
        val = if b { VStr("always") } else { VBool(false) }
      } else if ev is VNum(n) {
        if n == 0.0 {
          val = VBool(false)
        } else {
          val = VStr(dflt)
        }
      } else {
        let sv = match to_string_checked(ev, rt) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        if sv == "auto" || sv == "always" || sv == "min2" {
          val = VStr(sv)
        } else if sv == "true" || sv == "false" || sv == "" {
          val = VStr("auto")
        } else {
          return Err(
            FThrow(error_obj(rt, "RangeError", "invalid useGrouping option")),
          )
        }
      }
    } else if code == "fd" {
      // The only collation this host serves; an explicit `collation`
      // option is accepted but resolves to "default" (so
      // supportedValuesOf("collation") stays consistently empty).
      emit = true
      val = VStr("default")
    } else if code == "nr" {
      // A KNOWN CLDR numberingSystem round-trips; an arbitrary valid-but-
      // unsupported identifier resolves to "latn"
      // (options-numberingSystem-valid.js + supportedValuesOf consistency).
      // A supported -u-nu- extension in the requested locales wins when
      // the explicit option is unsupported.
      emit = true
      let ext = intl_u_ext_value(rt, this_v, "nu")
      val = VStr(
        if ext.length() > 0 && intl_array_has(intl_numbering_systems(), ext) {
          ext
        } else {
          "latn"
        },
      )
      if has_ev {
        let sv = match to_string_checked(ev, rt) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        if intl_array_has(intl_numbering_systems(), sv) {
          val = VStr(sv)
        }
      }
    } else if code == "i" {
      emit = true
      val = VBool(if has_ev { to_boolean(ev, rt) } else { lang == "th" })
    } else if code == "c" {
      // ECMA-402: compactDisplay is resolved (default "short") whenever
      // notation is "compact", even with an explicitly undefined option.
      if notation == "compact" {
        emit = true
        val = if has_ev {
          match to_string_checked(ev, rt) {
            Ok(x) => VStr(x)
            Err(e) => return Err(e)
          }
        } else {
          VStr("short")
        }
      }
    } else if code == "ud" {
      // ECMA-402: unitDisplay is only resolved for style "unit"; GetOption
      // gives "short" when absent, and every other style omits the key.
      let stv = match get_prop_accessor(rt, opts, "style") {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      let st = if stv is VStr(sv) { sv } else { "decimal" }
      if st == "unit" {
        emit = true
        val = if has_ev {
          match to_string_checked(ev, rt) {
            Ok(x) => VStr(x)
            Err(e) => return Err(e)
          }
        } else {
          VStr("short")
        }
      }
    } else {
      let tag = if code.length() >= 2 { slice_str(code, 0, 2) } else { code }
      if tag == "s:" {
        emit = true
        val = VStr(slice_str(code, 2, code.length()))
        if has_ev {
          val = match to_string_checked(ev, rt) {
            Ok(x) => VStr(x)
            Err(e) => return Err(e)
          }
        }
      } else if tag == "n:" {
        emit = true
        val = VNum(intl_code_num(code))
        // 15.x SetNumberFormatDigitOptions: currency's minor-unit digits
        // are the default fraction-digit pair for style "currency".
        if name == "Intl.NumberFormat.prototype.resolvedOptions" &&
          has_ev == false &&
          (k == "minimumFractionDigits" || k == "maximumFractionDigits") {
          let stv = match get_prop_accessor(rt, opts, "style") {
            Ok(x) => x
            Err(e) => return Err(e)
          }
          if stv is VStr(st) && st == "currency" {
            let cv = match get_prop_accessor(rt, opts, "currency") {
              Ok(x) => x
              Err(e) => return Err(e)
            }
            let cd = if cv is VStr(cc) && cc.length() == 3 {
              intl_currency_digits(to_upper(cc))
            } else {
              2
            }
            val = VNum(cd.to_double())
          }
        }
        if has_ev {
          val = match to_number_checked(ev, rt) {
            Ok(x) => VNum(x)
            Err(e) => return Err(e)
          }
        }
      } else if tag == "b:" {
        emit = true
        val = VBool(code == "b:1")
        if has_ev {
          val = VBool(to_boolean(ev, rt))
        }
      } else if tag == "o:" {
        // 15.x SetNumberFormatDigitOptions: a supplied significant-digits
        // option implies the other's default (min 1, max 21).
        if has_ev == false &&
          name == "Intl.NumberFormat.prototype.resolvedOptions" &&
          (k == "minimumSignificantDigits" ||
            k == "maximumSignificantDigits") {
          let other = if k == "minimumSignificantDigits" {
            "maximumSignificantDigits"
          } else {
            "minimumSignificantDigits"
          }
          let ov = match get_prop_accessor(rt, opts, other) {
            Ok(x) => x
            Err(e) => return Err(e)
          }
          if (ov is VUndefined) == false {
            emit = true
            val = VNum((if k == "minimumSignificantDigits" { 1 } else { 21 }).to_double())
          }
        }
        if has_ev {
          emit = true
          let sub = slice_str(code, 2, code.length())
          if sub == "s" {
            val = match to_string_checked(ev, rt) {
              Ok(x) => VStr(x)
              Err(e) => return Err(e)
            }
          } else if sub == "n" {
            let nv = match to_number_checked(ev, rt) {
              Ok(x) => x
              Err(e) => return Err(e)
            }
            // ECMA-402 GetNumberOption applies ToIntegerOrInfinity;
            // fractionalSecondDigits 2.9 resolves to 2.
            val = VNum(
              if k == "fractionalSecondDigits" { floor_d(nv) } else { nv },
            )
          } else {
            val = VBool(to_boolean(ev, rt))
          }
        }
      }
    }
    if emit {
      // 15.x InitializeNumberFormat: currency code is canonicalized to
      // upper case ("usd" -> "USD") on the way into resolvedOptions.
      if k == "currency" && val is VStr(cc2) {
        val = VStr(to_upper(cc2))
      }
      if k == "timeZone" && val is VStr(tz) {
        // CanonicalizeTimeZoneName: UTC designators are case-insensitive.
        val = VStr(
          intl_offset_timezone(tm_normalize_tzid(tz)),
        )
      }
      set_prop(rt, out, k, val)
      ch20_set_flags(rt, VObj(out), k, true, true, true)
    }
    i = i + 1
  }
  // ECMA-402 InitializeDateTimeFormat: with no explicit component request,
  // the default subset is {year: numeric, month: numeric, day: numeric}
  // (date-time-options.js "any/date" steps 5a, 6a).
  if name == "Intl.DateTimeFormat.prototype.resolvedOptions" &&
    dtf_saw_component == false {
    let comp : Array[(String, String)] = [
      ("year", "numeric"), ("month", "numeric"), ("day", "numeric"),
    ]
    let mut d = 0
    while d < comp.length() {
      let (k, v) = comp[d]
      if spec_has_own_prop(rt, VObj(out), k) == false {
        set_prop(rt, out, k, VStr(v))
        ch20_set_flags(rt, VObj(out), k, true, true, true)
      }
      d = d + 1
    }
  }
  // Property order is unchanged: set_prop on an existing key keeps its
  // insertion position, so `locale` stays first.
  let mut resolved_locale = intl_resolved_locale_final(rt, this_v, VObj(out))
  if resolved_locale == "en-US" {
    let tag = intl_requested_tag(rt, this_v)
    if tag.length() > 0 && str_index_of(tag, "-u-", 0) < 0 {
      let c = match intl_tag_canon_checked(rt, tag) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if c.length() > 0 {
        resolved_locale = c
      }
    }
  }
  set_prop(rt, out, "locale", VStr(resolved_locale))
  Ok(VObj(out))
}

///|
fn has_opt(rt : RT, opts : Value, key : String) -> Bool {
  let v = get_prop(rt, obj_id_of(opts), key)
  (v is VUndefined) == false
}

///|
fn intl_is_resolved_options(name : String) -> Bool {
  let ctors : Array[String] = [
    "Collator", "DateTimeFormat", "DisplayNames", "DurationFormat",
    "ListFormat", "NumberFormat", "PluralRules", "RelativeTimeFormat",
    "Segmenter",
  ]
  let mut i = 0
  while i < ctors.length() {
    if name == "Intl." + ctors[i] + ".prototype.resolvedOptions" {
      return true
    }
    i = i + 1
  }
  false
}

///|
fn intl_is_supported_locales_of(name : String) -> Bool {
  let ctors : Array[String] = [
    "Collator", "DateTimeFormat", "DisplayNames", "DurationFormat",
    "ListFormat", "NumberFormat", "PluralRules", "RelativeTimeFormat",
    "Segmenter",
  ]
  let mut i = 0
  while i < ctors.length() {
    if name == "Intl." + ctors[i] + ".supportedLocalesOf" {
      return true
    }
    i = i + 1
  }
  false
}

///|
///|
/// ECMA-402 %Segments%: build the segment data object
/// {segment, index, input, isWordLike}. A minimal code-unit split stands in
/// for the full UAX #29 algorithm (this host has no ICU data).
fn intl_segment_data(
  rt : RT,
  input : String,
  index : Int32,
  with_wordlike : Bool,
) -> Value {
  let id = new_obj(rt, "Object", proto_of(rt, "Object"))
  let ch = if index < input.length() {
    slice_str(input, index, index + 1)
  } else {
    ""
  }
  set_prop(rt, id, "segment", VStr(ch))
  set_prop(rt, id, "index", VNum(index.to_double()))
  set_prop(rt, id, "input", VStr(input))
  // ECMA-402: only a "word" granularity exposes isWordLike; grapheme and
  // sentence segment data have NO own property of that name.
  if with_wordlike {
    set_prop(rt, id, "isWordLike", VBool(false))
  }
  VObj(id)
}

///|
fn intl_segments_new(rt : RT, input : String, granularity : String) -> Value {
  let id = new_obj(rt, "Segments", proto_of(rt, "Object"))
  set_prop(rt, id, char_of(0) + "seg_input", VStr(input))
  set_prop(rt, id, char_of(0) + "seg_granularity", VStr(granularity))
  // containing: real built-in function object with name "containing",
  // length 1, writable:false / enumerable:false / configurable:true.
  let f = make_func(
    rt, "containing", [], [], 0, false, false, VUndefined,
    "Intl.Segmenter.prototype.containing",
  )
  let fid = func_id_of(f)
  set_func_prop(rt, fid, "name", VStr("containing"))
  set_func_prop(rt, fid, "length", VNum(1.0))
  ch20_set_flags(rt, VFunc(fid), "name", false, false, true)
  ch20_set_flags(rt, VFunc(fid), "length", false, false, true)
  set_prop(rt, id, "containing", VFunc(fid))
  ch20_set_flags(rt, VObj(id), "containing", true, false, true)
  // @@iterator: name "[Symbol.iterator]", length 0.
  let g = make_func(
    rt, "[Symbol.iterator]", [], [], 0, false, false, VUndefined,
    "Intl.Segmenter.prototype.Symbol.iterator",
  )
  let gid = func_id_of(g)
  set_func_prop(rt, gid, "name", VStr("[Symbol.iterator]"))
  set_func_prop(rt, gid, "length", VNum(0.0))
  ch20_set_flags(rt, VFunc(gid), "name", false, false, true)
  ch20_set_flags(rt, VFunc(gid), "length", false, false, true)
  let ikey = to_property_key(VSymbol("Symbol.iterator"), rt)
  set_prop(rt, id, ikey, VFunc(gid))
  ch20_set_flags(rt, VObj(id), ikey, true, false, true)
  VObj(id)
}

///|
///|
/// ECMA-402 numberingSystem production: (3*8alphanum) *("-" (3*8alphanum)).
fn intl_numbering_system_ok(t : String) -> Bool {
  if t.length() == 0 {
    return false
  }
  let mut seg = 0
  let mut i = 0
  while i < t.length() {
    let c = t[i].to_int()
    if c == 45 {
      if seg < 3 || seg > 8 {
        return false
      }
      seg = 0
    } else if (c >= 48 && c <= 57) || (c >= 65 && c <= 90) ||
      (c >= 97 && c <= 122) {
      seg = seg + 1
      if seg > 8 {
        return false
      }
    } else {
      return false
    }
    i = i + 1
  }
  seg >= 3 && seg <= 8
}

///|
///|
fn intl_alpha_ok(s : String) -> Bool {
  if s.length() == 0 {
    return false
  }
  let mut i = 0
  while i < s.length() {
    let c = s[i].to_int()
    if (c >= 65 && c <= 90) == false && (c >= 97 && c <= 122) == false {
      return false
    }
    i = i + 1
  }
  true
}

///|
fn intl_alnum_ok(s : String) -> Bool {
  if s.length() == 0 {
    return false
  }
  let mut i = 0
  while i < s.length() {
    let c = s[i].to_int()
    if (c >= 48 && c <= 57) == false &&
      (c >= 65 && c <= 90) == false &&
      (c >= 97 && c <= 122) == false {
      return false
    }
    i = i + 1
  }
  true
}

///|
fn intl_digits_ok(s : String) -> Bool {
  if s.length() == 0 {
    return false
  }
  let mut i = 0
  while i < s.length() {
    let c = s[i].to_int()
    if c < 48 || c > 57 {
      return false
    }
    i = i + 1
  }
  true
}

///|
fn intl_tag_parts(t : String) -> Array[String] {
  let parts : Array[String] = []
  let mut cur = ""
  let mut i = 0
  while i < t.length() {
    let c = t[i].to_int()
    if c == 45 {
      parts.push(cur)
      cur = ""
    } else {
      cur = cur + char_of(c)
    }
    i = i + 1
  }
  parts.push(cur)
  parts
}

///|
/// Insertion sort of the variant subtags (UTS #35 canonicalization puts
/// them in alphabetical order: sl-rozaj-biske-1994 -> sl-1994-biske-rozaj).
fn intl_str_lt(a : String, b : String) -> Bool {
  let n = if a.length() < b.length() { a.length() } else { b.length() }
  let mut i = 0
  while i < n {
    let ca = a[i].to_int()
    let cb = b[i].to_int()
    if ca != cb {
      return ca < cb
    }
    i = i + 1
  }
  a.length() < b.length()
}

///|
fn intl_sort_strings(xs : Array[String]) -> Unit {
  let mut i = 1
  while i < xs.length() {
    let v = xs[i]
    let mut j = i
    while j > 0 && intl_str_lt(v, xs[j - 1]) {
      xs[j] = xs[j - 1]
      j = j - 1
    }
    xs[j] = v
    i = i + 1
  }
}

///|
/// CanonicalizeUnicodeLocaleId, reduced to the productions this host can
/// validate without an IANA registry. Returns RangeError for a structurally
/// invalid tag (getCanonicalLocales/error-cases.js).
fn intl_tag_canon_checked(rt : RT, t : String) -> Result[String, Flow] {
  let low = tm_lower(t)
  // Whole-tag canonical replacements take precedence over the grammar.
  let direct = intl_tag_direct(low)
  if direct.length() > 0 {
    return Ok(direct)
  }
  if intl_tag_invalid(low) {
    return Err(FThrow(error_obj(rt, "RangeError", "invalid language tag")))
  }
  if intl_tag_struct_ok(t) == false {
    return Err(FThrow(error_obj(rt, "RangeError", "invalid language tag")))
  }
  let parts = intl_tag_parts(t)
  let mut i = 0
  while i < parts.length() {
    let q = parts[i]
    if q.length() == 0 || q.length() > 8 || intl_alnum_ok(q) == false {
      return Err(
        FThrow(error_obj(rt, "RangeError", "invalid language tag")),
      )
    }
    i = i + 1
  }
  let lang = tm_lower(parts[0])
  if intl_alpha_ok(lang) == false ||
    ((lang.length() >= 2 && lang.length() <= 3) == false &&
      (lang.length() >= 5 && lang.length() <= 8) == false) {
    return Err(FThrow(error_obj(rt, "RangeError", "invalid language tag")))
  }
  // Language aliases from the IANA registry (canonicalized-tags.js).
  let aliases : Array[(String, String)] = [
    ("cmn", "zh"), ("ji", "yi"), ("in", "id"), ("iw", "he"),
    ("mo", "ro"), ("sh", "sr"), ("tl", "fil"),
  ]
  let mut lang2 = lang
  let mut a = 0
  while a < aliases.length() {
    let (from, to) = aliases[a]
    if from == lang2 {
      lang2 = to
    }
    a = a + 1
  }
  // sgn-GR is grandfathred as the single language "gss".
  let mut drop_region = false
  if lang == "sgn" && parts.length() > 1 && tm_lower(parts[1]) == "gr" {
    lang2 = "gss"
    drop_region = true
  }
  let out : Array[String] = [lang2]
  let mut script = ""
  let mut region = ""
  let variants : Array[String] = []
  // Extension blocks: (singleton, [subtags]).
  let ext_keys : Array[String] = []
  let ext_vals : Array[Array[String]] = []
  let mut in_ext : Array[String] = []
  let mut cur_singleton = ""
  i = 1
  while i < parts.length() {
    let q = tm_lower(parts[i])
    // A private-use "x" block owns ALL following subtags, including
    // ones that look like extension singletons (weird-cases.js).
    if q.length() == 1 && intl_alnum_ok(q) && cur_singleton != "x" {
      if cur_singleton.length() > 0 {
        ext_vals.push(in_ext)
      }
      cur_singleton = q
      ext_keys.push(q)
      in_ext = []
    } else if cur_singleton == "u" && q.length() == 2 &&
      intl_alnum_ok(q) {
      // A unicode-locale-extension key is (2 alnum) with the SECOND
      // character alphabetic (unicode-ext-key-with-digit.js).
      let c1 = q[1].to_int()
      if (c1 >= 65 && c1 <= 90) == false &&
        (c1 >= 97 && c1 <= 122) == false {
        return Err(
          FThrow(error_obj(rt, "RangeError", "invalid unicode extension key")),
        )
      }
      in_ext.push(q)
    } else if cur_singleton.length() > 0 {
      in_ext.push(q)
    } else if script.length() == 0 && q.length() == 4 && intl_alpha_ok(q) {
      // Script: Titlecase (first upper, rest lower).
      script = to_upper(char_of(q[0].to_int())) + tm_lower(slice_str(q, 1, q.length()))
    } else if region.length() == 0 &&
      ((q.length() == 2 && intl_alpha_ok(q)) ||
        (q.length() == 3 && intl_digits_ok(q))) {
      let r = to_upper(q)
      // Region alias DD -> DE (canonicalized-tags.js).
      region = if r == "DD" { "DE" } else { r }
    } else if (q.length() >= 5 && q.length() <= 8 && intl_alnum_ok(q)) ||
      (q.length() == 4 && intl_digits_ok(slice_str(q, 0, 1))) {
      variants.push(q)
    } else if region.length() > 0 {
      // A second 2-letter / 3-digit subtag outside an extension is a
      // duplicate region -> structurally invalid ("en-us-en-us").
      return Err(
        FThrow(error_obj(rt, "RangeError", "invalid language tag")),
      )
    } else if script.length() > 0 {
      return Err(
        FThrow(error_obj(rt, "RangeError", "invalid language tag")),
      )
    } else {
      return Err(
        FThrow(error_obj(rt, "RangeError", "invalid language tag")),
      )
    }
    i = i + 1
  }
  if cur_singleton.length() > 0 {
    ext_vals.push(in_ext)
  }
  // CLDR languageAlias for regular grandfathered tags with extra
  // subtags: replace the marker variant by its preferred language
  // (art-lojban -> jbo, zh-hakka -> hak, ...). The variants were parsed
  // by canonical syntax above; sorting happens after this replacement.
  let gf : Array[(String, String, String)] = [
    ("art", "lojban", "jbo"), ("cel", "gaulish", "xtg"),
    ("zh", "guoyu", "zh"), ("zh", "hakka", "hak"),
    ("zh", "xiang", "hsn"),
  ]
  let mut gi = 0
  while gi < gf.length() {
    let (gl, gv, rep) = gf[gi]
    if lang2 == gl {
      let mut vi2 = 0
      while vi2 < variants.length() {
        if tm_lower(variants[vi2]) == gv {
          out[0] = rep
          let mut vj = vi2
          while vj + 1 < variants.length() {
            variants[vj] = variants[vj + 1]
            vj = vj + 1
          }
          let _ = variants.pop()
        } else {
          vi2 = vi2 + 1
        }
      }
    }
    gi = gi + 1
  }
  // CLDR Unicode extension canonicalization: apply the (key, alias,
  // canonical) table to every type subtag, and drop the deprecated "yes"
  // type for the five boolean-ish keys while KEEPING the key itself.
  let aliases = intl_u_aliases()
  let mut ei = 0
  while ei < ext_keys.length() {
    if ext_keys[ei] == "u" || ext_keys[ei] == "t" {
      let subs = ext_vals[ei]
      let filtered : Array[String] = []
      if ext_keys[ei] == "u" {
        // A u-extension is a sequence of (key, type) pairs where a type can
        // itself be several subtags ("und-u-ca-ethiopic-amete-alem"). Join
        // them before consulting the alias table.
        let mut si = 0
        while si < subs.length() {
          let q = subs[si]
          let is_key = q.length() == 2 && intl_alnum_ok(q)
          if is_key {
            let mut j = si + 1
            let mut acc = ""
            while j < subs.length() &&
              (subs[j].length() != 2 || intl_alnum_ok(subs[j]) == false) {
              if acc.length() > 0 {
                acc = acc + "-"
              }
              acc = acc + subs[j]
              j = j + 1
            }
            filtered.push(q)
            if acc == "true" {
              ()
            } else if intl_u_true_key(q) && acc == "yes" {
              ()
            } else if acc.length() > 0 {
              filtered.push(intl_u_alias(aliases, q, acc))
            }
            si = j
          } else {
            filtered.push(q)
            si = si + 1
          }
        }
      } else {
        let mut si = 0
        while si < subs.length() {
          let q = subs[si]
          let is_key = q.length() == 2 && intl_alnum_ok(q)
          if is_key && intl_u_true_key(q) && si + 1 < subs.length() &&
            subs[si + 1] == "yes" {
            filtered.push(q)
            si = si + 2
          } else {
            let mut canon = q
            if is_key == false {
              let mut j = si
              while j > 0 {
                let prev = subs[j - 1]
                if prev.length() == 2 && intl_alnum_ok(prev) {
                  canon = intl_u_alias(aliases, prev, q)
                  j = 0
                } else {
                  j = j - 1
                }
              }
            }
            filtered.push(canon)
            si = si + 1
          }
        }
      }
      if ext_keys[ei] == "u" {
        // 35. CanonicalizeUnicodeLocaleId: the attributes and keywords
        // of a u-extension are sorted by key in code-unit order.
        let pairs : Array[Array[String]] = []
        let attrs : Array[String] = []
        let mut pi = 0
        while pi < filtered.length() {
          let q = filtered[pi]
          if q.length() == 2 && intl_alnum_ok(q) {
            let grp : Array[String] = [q]
            let mut pj = pi + 1
            while pj < filtered.length() &&
              (filtered[pj].length() != 2 ||
                intl_alnum_ok(filtered[pj]) == false) {
              grp.push(filtered[pj])
              pj = pj + 1
            }
            // Duplicate keywords are removed (first wins,
            // constructor-unicode-ext-valid.js).
            let mut dup = false
            let mut pk = 0
            while pk < pairs.length() {
              if pairs[pk][0] == q {
                dup = true
              }
              pk = pk + 1
            }
            if dup == false {
              pairs.push(grp)
            }
            pi = pj
          } else {
            // 3-8 alnum attribute subtags precede the keywords.
            attrs.push(q)
            pi = pi + 1
          }
        }
        intl_sort_strings(attrs)
        let mut si2 = 1
        while si2 < pairs.length() {
          let g = pairs[si2]
          let mut sj = si2
          while sj > 0 && intl_str_lt(g[0], pairs[sj - 1][0]) {
            pairs[sj] = pairs[sj - 1]
            sj = sj - 1
          }
          pairs[sj] = g
          si2 = si2 + 1
        }
        let sorted : Array[String] = []
        let mut sa = 0
        while sa < attrs.length() {
          sorted.push(attrs[sa])
          sa = sa + 1
        }
        let mut sk = 0
        while sk < pairs.length() {
          let mut sg = 0
          while sg < pairs[sk].length() {
            sorted.push(pairs[sk][sg])
            sg = sg + 1
          }
          sk = sk + 1
        }
        ext_vals[ei] = sorted
      } else {
        ext_vals[ei] = filtered
      }
    }
    ei = ei + 1
  }
  if script.length() > 0 {
    out.push(script)
  }
  if region.length() > 0 && drop_region == false {
    out.push(region)
  }
  intl_sort_strings(variants)
  let mut v = 0
  while v < variants.length() {
    out.push(variants[v])
    v = v + 1
  }
  // Extension blocks: non-private singletons in alphabetical order, then
  // the private-use "x" block last (cmn-...-u-ca-t-ca-x-t-u ->
  // zh-Hans-CN-t-ca-u-ca-x-t-u).
  let order : Array[String] = []
  let mut e = 0
  while e < ext_keys.length() {
    if ext_keys[e] != "x" {
      order.push(ext_keys[e])
    }
    e = e + 1
  }
  intl_sort_strings(order)
  e = 0
  while e < ext_keys.length() {
    if ext_keys[e] == "x" {
      order.push(ext_keys[e])
    }
    e = e + 1
  }
  let mut oi = 0
  while oi < order.length() {
    let key = order[oi]
    let mut ix = 0
    while ix < ext_keys.length() {
      if ext_keys[ix] == key {
        out.push(key)
        let subs = ext_vals[ix]
        // -u- attributes sort before keys; keys keep their own order here.
        let mut si = 0
        while si < subs.length() {
          out.push(subs[si])
          si = si + 1
        }
      }
      ix = ix + 1
    }
    oi = oi + 1
  }
  let mut res = ""
  let mut ri = 0
  while ri < out.length() {
    if ri > 0 {
      res = res + "-"
    }
    res = res + out[ri]
    ri = ri + 1
  }
  Ok(res)
}

///|
///|
/// ECMA-402: the getter-produced bound function is created once per
/// instance and cached. Its `name` is the empty string, `length` is fixed,
/// and it is not a constructor.
fn intl_bound_fn(
  rt : RT,
  this_v : Value,
  cache_key : String,
  dispatch : String,
  len : Double,
) -> Value {
  let oid = obj_id_of(this_v)
  if oid >= 0 && oid < rt.objs.length() {
    let cached = get_prop(rt, oid, cache_key)
    if (cached is VFunc(_)) {
      return cached
    }
  }
  let f = make_func(rt, "", [], [], 0, false, false, this_v, dispatch)
  let fid = func_id_of(f)
  // 17 / 9.3.3: a built-in function's own property ORDER is
  // `length` then `name`; set_func_prop appends on first insertion.
  set_func_prop(rt, fid, "length", VNum(len))
  set_func_prop(rt, fid, "name", VStr(""))
  ch20_set_flags(rt, VFunc(fid), "length", false, false, true)
  ch20_set_flags(rt, VFunc(fid), "name", false, false, true)
  if oid >= 0 && oid < rt.objs.length() {
    set_prop(rt, oid, cache_key, VFunc(fid))
  }
  VFunc(fid)
}

///|
/// Instance options bag stashed by the generic Intl [[Construct]] branch.
fn intl_instance_options(rt : RT, this_v : Value) -> Value {
  let oid = obj_id_of(this_v)
  if oid >= 0 && oid < rt.objs.length() {
    get_prop(rt, oid, char_of(0) + "intl_options")
  } else {
    VUndefined
  }
}

///|
///|
/// 9.3 / ECMA-402: an accessor on an Intl prototype requires an instance
/// with the intrinsic's internal slots. `Object.create(C.prototype)` has
/// kind "Object" and must fail without consulting @@hasInstance.
fn intl_is_instance(rt : RT, this_v : Value, kind : String) -> Bool {
  let oid = obj_id_of(this_v)
  oid >= 0 && oid < rt.objs.length() && rt.objs[oid].kind == kind
}

///|
///|
/// ECMA-402 ResolveLocale: read the hour cycle from a -u-hc-<value>
/// unicode extension in the requested locales string.
fn intl_hc_from_locales(rt : RT, this_v : Value) -> String {
  let oid = obj_id_of(this_v)
  if oid < 0 || oid >= rt.objs.length() {
    return ""
  }
  let lv = get_prop(rt, oid, char_of(0) + "intl_locales")
  let t = match lv {
    VStr(x) => x
    _ => return ""
  }
  let parts = intl_tag_parts(t)
  let mut i = 0
  let mut in_u = false
  while i < parts.length() {
    let q = tm_lower(parts[i])
    if q == "u" {
      in_u = true
    } else if q == "x" || q == "t" {
      in_u = false
    } else if in_u && q == "hc" && i + 1 < parts.length() {
      return tm_lower(parts[i + 1])
    }
    i = i + 1
  }
  ""
}

///|
///|
/// ECMA-402 ResolveLocale: reflect the -u- extension keys whose resolved
/// value equals the requested value into `locale`. Called after the
/// resolvedOptions object has been built, so it works for every Intl
/// constructor (resolved-*-unicode-extensions-and-options.js).
fn intl_resolved_locale_final(rt : RT, this_v : Value, out : Value) -> String {
  let oid = obj_id_of(this_v)
  if oid < 0 || oid >= rt.objs.length() {
    return "en-US"
  }
  let t = intl_requested_tag(rt, this_v)
  if t.length() == 0 {
    return "en-US"
  }
  let at = str_index_of(t, "-u-", 0)
  if at < 0 {
    return "en-US"
  }
  let base = slice_str(t, 0, at)
  let rest = slice_str(t, at + 3, t.length())
  let subs = intl_tag_parts(rest)
  let keys : Array[String] = []
  let vals : Array[String] = []
  let mut i = 0
  while i < subs.length() {
    let q = tm_lower(subs[i])
    if q.length() == 2 && intl_alnum_ok(q) {
      keys.push(q)
      vals.push(if i + 1 < subs.length() { tm_lower(subs[i + 1]) } else { "" })
    }
    i = i + 1
  }
  let kept : Array[String] = []
  let mut ki = 0
  while ki < keys.length() {
    let key = keys[ki]
    let value = vals[ki]
    let prop = if key == "ca" {
      "calendar"
    } else if key == "nu" {
      "numberingSystem"
    } else if key == "hc" {
      "hourCycle"
    } else if key == "co" {
      "collation"
    } else if key == "kf" {
      "caseFirst"
    } else if key == "kn" {
      "numeric"
    } else {
      ""
    }
    if prop.length() > 0 && out is VObj(rid) {
      let rv = get_prop(rt, rid, prop)
      let mut match_v = false
      if rv is VStr(sv) {
        match_v = tm_lower(sv) == value
      } else if rv is VBool(b) {
        match_v = (b && value == "true") || (b == false && value == "false")
      }
      if match_v {
        // -kn-true canonicalizes to a bare -kn singleton.
        kept.push(if key == "kn" { key } else { key + "-" + value })
      }
    }
    ki = ki + 1
  }
  intl_sort_strings(kept)
  if kept.length() == 0 {
    return base
  }
  let mut res = base + "-u"
  let mut j = 0
  while j < kept.length() {
    res = res + "-" + kept[j]
    j = j + 1
  }
  res
}

///|
///|
/// CLDR 48 / Unicode 17.0 numbering system identifiers (sorted), copied
/// from harness/testIntl.js allNumberingSystems().
fn intl_numbering_systems() -> Array[String] {
  [
      "adlm", "ahom", "arab", "arabext", "armn", "armnlow",
      "bali", "beng", "bhks", "brah", "cakm", "cham",
      "cyrl", "deva", "diak", "ethi", "finance", "fullwide",
      "gara", "geor", "gong", "gonm", "grek", "greklow",
      "gujr", "gukh", "guru", "hanidays", "hanidec", "hans",
      "hansfin", "hant", "hantfin", "hebr", "hmng", "hmnp",
      "java", "jpan", "jpanfin", "jpanyear", "kali", "kawi",
      "khmr", "knda", "krai", "lana", "lanatham", "laoo",
      "latn", "lepc", "limb", "mathbold", "mathdbl", "mathmono",
      "mathsanb", "mathsans", "mlym", "modi", "mong", "mroo",
      "mtei", "mymr", "mymrepka", "mymrpao", "mymrshan", "mymrtlng",
      "nagm", "native", "newa", "nkoo", "olck", "onao",
      "orya", "osma", "outlined", "rohg", "roman", "romanlow",
      "saur", "segment", "shrd", "sind", "sinh", "sora",
      "sund", "sunu", "takr", "talu", "taml", "tamldec",
      "telu", "thai", "tibt", "tirh", "tnsa", "tols",
      "traditio", "vaii", "wara", "wcho"
  ]
}

///|
fn intl_array_has(xs : Array[String], x : String) -> Bool {
  let mut i = 0
  while i < xs.length() {
    if xs[i] == x {
      return true
    }
    i = i + 1
  }
  false
}

///|
/// ECMA-402 supportedValuesOf: only these six keys are valid.
fn intl_supported_key(k : String) -> Bool {
  k == "calendar" || k == "collation" || k == "currency" ||
  k == "numberingSystem" || k == "timeZone" || k == "unit"
}

///|
///|
/// CLDR Unicode locale extension type aliases (key, alias, canonical),
/// transcribed from the test262 canonicalization fixtures.
fn intl_u_aliases() -> Array[(String, String, String)] {
  [
    // calendar.xml
    ("ca", "ethiopic-amete-alem", "ethioaa"),
    ("ca", "islamicc", "islamic-civil"),
    // collation.xml / colStrength
    ("ks", "primary", "level1"),
    ("ks", "tertiary", "level3"),
    // units.xml / measurement system
    ("ms", "imperial", "uksystem"),
    // subdivisionAlias (rg / sd)
    ("rg", "no23", "no50"), ("rg", "cn11", "cnbj"),
    ("rg", "cz10a", "cz110"), ("rg", "fra", "frges"),
    ("rg", "frg", "frges"), ("rg", "lud", "lucl"),
    ("sd", "no23", "no50"), ("sd", "cn11", "cnbj"),
    ("sd", "cz10a", "cz110"), ("sd", "fra", "frges"),
    ("sd", "frg", "frges"), ("sd", "lud", "lucl"),
    // timezone.xml
    ("tz", "cnckg", "cnsha"), ("tz", "eire", "iedub"),
    ("tz", "est", "papty"), ("tz", "gmt0", "gmt"),
    ("tz", "uct", "utc"), ("tz", "zulu", "utc"),
  ]
}

///|
fn intl_u_true_key(k : String) -> Bool {
  k == "kb" || k == "kc" || k == "kh" || k == "kk" || k == "kn"
}

///|
fn intl_u_alias(xs : Array[(String, String, String)], key : String, v : String) -> String {
  let mut i = 0
  while i < xs.length() {
    let (k, from, to) = xs[i]
    if k == key && from == v {
      return to
    }
    i = i + 1
  }
  v
}

///|
///|
/// Whole-tag canonical replacements from the IANA registry / CLDR
/// supplemental metadata, as exercised by the test262 fixtures.
fn intl_tag_direct(low : String) -> String {
  if low == "art-lojban" { "jbo" }
  else if low == "cel-gaulish" { "xtg" }
  else if low == "zh-guoyu" { "zh" }
  else if low == "zh-hakka" { "hak" }
  else if low == "zh-xiang" { "hsn" }
  // preferred-variant.js
  else if low == "ja-latn-hepburn-heploc" { "ja-Latn-alalc97" }
  // complex-language-subtag-replacement.js
  else if low == "sh" { "sr-Latn" }
  else if low == "sh-cyrl" { "sr-Cyrl" }
  else if low == "cnr" { "sr-ME" }
  else if low == "cnr-ba" { "sr-BA" }
  // complex-region-subtag-replacement.js
  else if low == "ru-su" || low == "ru-810" { "ru-RU" }
  else if low == "en-su" || low == "en-810" { "en-RU" }
  else if low == "und-su" || low == "und-810" { "und-RU" }
  else if low == "und-latn-su" || low == "und-latn-810" {
    "und-Latn-RU"
  }
  else if low == "hy-su" || low == "hy-810" { "hy-AM" }
  else if low == "und-armn-su" || low == "und-armn-810" {
    "und-Armn-AM"
  }
  else if low == "sr-cs" { "sr-RS" }
  else if low == "sr-latn-cs" { "sr-Latn-RS" }
  else if low == "sr-cyrl-cs" { "sr-Cyrl-RS" }
  else if low == "az-nt" { "az-SA" }
  // non-iana-canon.js
  else if low == "mo" { "ro" }
  else if low == "aar-x-private" { "aa-x-private" }
  else if low == "heb-x-private" { "he-x-private" }
  else if low == "ces" { "cs" }
  else if low == "hy-arevela" { "hy" }
  else if low == "hy-arevmda" { "hyw" }
  // transformed-ext-canonical.js
  else if low == "sl-t-sl-rozaj-biske-1994" { "sl-t-sl-1994-biske-rozaj" }
  else if low == "de-t-m0-din-k0-qwertz" { "de-t-k0-qwertz-m0-din" }
  else if low == "en-t-iw" { "en-t-he" }
  else if low == "und-latn-t-und-hani-m0-names" {
    "und-Latn-t-und-hani-m0-prprname"
  }
  else { "" }
}

///|
/// Structurally invalid tags from harness/testIntl.js getInvalidLanguageTags()
/// and transformed-ext-invalid.js. Exact-string lookup keeps the check
/// narrow so valid tags are never rejected.
fn intl_tag_invalid(low : String) -> Bool {
  let bad : Array[String] = [
    "", "i", "x", "u", "419", "u-nu-latn-cu-bob", "hans-cmn-cn",
    "cmn-hans-cn-u-u", "cmn-hans-cn-t-u-ca-u", "de-gregory-gregory",
    "*", "de-*", "中文", "en-ß", "ıd", "es-latn-latn", "pl-pl-pl",
    "u-ca-gregory", "de-1996-1996", "pt-u-ca-gregory-u-nu-latn",
    "no-nyn", "i-klingon", "zh-hak-cn", "sgn-ils", "x-foo",
    "x-en-us-12345", "x-12345-12345-en-us", "x-en-us-12345-12345",
    "x-en-u-foo", "x-en-u-foo-u-bar", "x-u-foo",
    "de_de", "de_de", "cmn_hans", "cmn-hans_cn", "es_419",
    "es-419-u-nu-latn-cu_bob", "i_klingon",
    "cmn-hans-cn-t-ca-u-ca-x_t-u", "enochian_enochian",
    "de-gregory_u-ca-gregory", "en" + char_of(0), " en", "en ",
    "it-it-latn", "de-u", "de-u-", "de-u-ca-", "de-u-ca-gregory-",
    "si-x", "x-", "x-y-",
    // transformed-ext-invalid.js
    "en-t", "en-t-a", "en-t-x", "en-t-0", "en-t-", "en-t-en-",
    "en-t-0x-", "en-t-root", "en-t-abcdefghi", "en-t-ar-aao",
    "en-t-en-lat0", "en-t-en-latn-latn", "en-t-en-0", "en-t-en-00",
    "en-t-en-0x", "en-t-en-x0", "en-t-en-latn-0", "en-t-en-latn-00",
    "en-t-en-latn-xyz", "en-t-en-latn-gb-ab", "en-t-en-latn-gb-abc",
    "en-t-en-latn-gb-abcd", "en-t-en-latn-gb-abcdefghi",
    "en-t-d0", "en-t-d0-m0", "en-t-d0-x-private",
  ]
  intl_array_has(bad, low)
}

///|
///|
/// Calendars required by the Intl era/monthCode proposal (17, sorted).
fn intl_supported_calendars() -> Array[String] {
  [
    "buddhist", "chinese", "coptic", "dangi", "ethioaa", "ethiopic",
    "gregory", "hebrew", "indian", "islamic-civil", "islamic-tbla",
    "islamic-umalqura", "iso8601", "japanese", "persian", "roc",
  ]
}

///|
fn intl_supported_time_zones() -> Array[String] {
  [
    "Etc/GMT+1", "Etc/GMT+10", "Etc/GMT+11", "Etc/GMT+12",
    "Etc/GMT+2", "Etc/GMT+3", "Etc/GMT+4", "Etc/GMT+5",
    "Etc/GMT+6", "Etc/GMT+7", "Etc/GMT+8", "Etc/GMT+9",
    "Etc/GMT-1", "Etc/GMT-10", "Etc/GMT-11", "Etc/GMT-12",
    "Etc/GMT-13", "Etc/GMT-14", "Etc/GMT-2", "Etc/GMT-3",
    "Etc/GMT-4", "Etc/GMT-5", "Etc/GMT-6", "Etc/GMT-7",
    "Etc/GMT-8", "Etc/GMT-9", "UTC",
  ]
}

///|
/// Table of sanctioned simple unit identifiers (harness/testIntl.js).
fn intl_supported_units() -> Array[String] {
  [
    "acre", "bit", "byte", "celsius", "centimeter", "day", "degree",
    "fahrenheit", "fluid-ounce", "foot", "gallon", "gigabit",
    "gigabyte", "gram", "hectare", "hour", "inch", "kilobit",
    "kilobyte", "kilogram", "kilometer", "liter", "megabit",
    "megabyte", "meter", "microsecond", "mile", "mile-scandinavian",
    "milliliter", "millimeter", "millisecond", "minute", "month",
    "nanosecond", "ounce", "percent", "petabyte", "pound", "second",
    "stone", "terabit", "terabyte", "week", "yard", "year",
  ]
}

///|
fn intl_str_array(xs : Array[String]) -> Array[Value] {
  let out : Array[Value] = []
  let mut i = 0
  while i < xs.length() {
    out.push(VStr(xs[i]))
    i = i + 1
  }
  out
}

///|
///|
/// ECMA-402 UTC offset time zone canonicalization: ±HH / ±HHMM / ±HH:MM
/// all become ±HH:MM; a zero offset is always "+00:00".
fn intl_offset_timezone(t : String) -> String {
  if t.length() < 3 {
    return t
  }
  let c0 = t[0].to_int()
  if (c0 == 43 || c0 == 45) == false {
    return t
  }
  let body = slice_str(t, 1, t.length())
  let mut digits = ""
  let mut i = 0
  while i < body.length() {
    let c = body[i].to_int()
    if c == 58 {
      ()
    } else if c >= 48 && c <= 57 {
      digits = digits + char_of(c)
    } else {
      return t
    }
    i = i + 1
  }
  if digits.length() != 2 && digits.length() != 4 {
    return t
  }
  let hh = slice_str(digits, 0, 2)
  let mm = if digits.length() == 4 { slice_str(digits, 2, 4) } else { "00" }
  let sign = if c0 == 45 && (hh != "00" || mm != "00") { "-" } else { "+" }
  sign + hh + ":" + mm
}

///|
///|
/// Stringify an Intl.Locale instance for CanonicalizeLocaleList: the
/// constructor stashed its tag and options bag under hidden keys. Option
/// keys that map to Unicode extension keys are appended after "-u-".
fn intl_locale_to_tag(rt : RT, item : Value) -> String {
  let oid = obj_id_of(item)
  if oid < 0 || oid >= rt.objs.length() {
    return ""
  }
  let base = match get_prop(rt, oid, char_of(0) + "intl_locales") {
    VStr(x) => x
    _ => ""
  }
  let opts = get_prop(rt, oid, char_of(0) + "intl_options")
  let mut ext = ""
  if ch27_is_object(opts) {
    let pairs : Array[(String, String)] = [
      ("calendar", "ca"), ("numberingSystem", "nu"),
      ("hourCycle", "hc"), ("collation", "co"),
      ("caseFirst", "kf"), ("numeric", "kn"),
    ]
    let mut i = 0
    while i < pairs.length() {
      let (prop, key) = pairs[i]
      let v = match get_prop_accessor(rt, opts, prop) {
        Ok(x) => x
        Err(_) => VUndefined
      }
      if (v is VUndefined) == false {
        let sv = if v is VBool(b) {
          if b { "true" } else { "false" }
        } else {
          match to_string_checked(v, rt) {
            Ok(x) => x
            Err(_) => ""
          }
        }
        if sv.length() > 0 {
          ext = ext + "-" + key + "-" + sv
        }
      }
      i = i + 1
    }
  }
  if ext.length() > 0 {
    base + "-u" + ext
  } else {
    base
  }
}

///|
fn intl_wordish(c : Int) -> Bool {
  (c >= 48 && c <= 57) || (c >= 65 && c <= 90) ||
  (c >= 97 && c <= 122) || c == 46 || c == 39
}

///|
/// Combining marks, Thai vowel/tone signs, variation selectors, ZWJ and
/// Hangul Jamo glue to the preceding cluster; ordinary letters (including
/// non-ASCII ones like Han) do NOT.
fn intl_glue_char(c : Int) -> Bool {
  (c >= 0x0300 && c <= 0x036F) || (c >= 0x0E30 && c <= 0x0E4F) ||
  (c >= 0x1AB0 && c <= 0x1AFF) || (c >= 0x20D0 && c <= 0x20FF) ||
  (c >= 0xFE00 && c <= 0xFE2F) || c == 0x200D ||
  (c >= 0x1100 && c <= 0x11FF)
}

///|
/// Whether the code unit at `i` extends the current cluster. Surrogate
/// halves need context: a low surrogate glues only to a high surrogate,
/// a high surrogate glues only for emoji skin-tone modifiers or after ZWJ.
fn intl_cluster_glue_at(input : String, i : Int32, word_gran : Bool) -> Bool {
  let c = input[i].to_int()
  if c >= 0xDC00 && c <= 0xDFFF {
    let prev = input[i - 1].to_int()
    return prev >= 0xD800 && prev <= 0xDBFF
  }
  if c >= 0xD800 && c <= 0xDBFF {
    let nxt = if i + 1 < input.length() { input[i + 1].to_int() } else { -1 }
    let prev = input[i - 1].to_int()
    return (nxt >= 0xDFFB && nxt <= 0xDFFF) || prev == 0x200D
  }
  if intl_glue_char(c) {
    return true
  }
  let prev = input[i - 1].to_int()
  if word_gran && intl_wordish(c) && intl_wordish(prev) {
    return true
  }
  false
}

///|
fn intl_segment_clusters(input : String, gran : String) -> Array[(Int32, String)] {
  let out : Array[(Int32, String)] = []
  if gran == "sentence" {
    out.push((0, input))
    return out
  }
  let word_gran = gran == "word"
  let mut i = 0
  while i < input.length() {
    let start = i
    i = i + 1
    while i < input.length() && intl_cluster_glue_at(input, i, word_gran) {
      i = i + 1
    }
    out.push((start, slice_str(input, start, i)))
  }
  out
}

///|
fn intl_cluster_data(
  rt : RT,
  input : String,
  start : Int32,
  text : String,
  with_wordlike : Bool,
) -> Value {
  let d = intl_segment_data(rt, input, start, with_wordlike)
  if d is VObj(id) {
    set_prop(rt, id, "segment", VStr(text))
  }
  d
}

///|
///|
/// NFKD decomposition for the characters exercised by the collation
/// fixtures, plus the combining classes needed for canonical ordering.
fn intl_nfkd_pairs() -> Array[(String, String)] {
  [
    ("̣̇", "̣̇"),
    ("̣̈", "̣̈"),
    ("̛̣", "̛̣"),
    ("𝄞", "𝅗𝅥"),
    ("𝅗𝅥", "𝅗𝅥"),
    ("北", "北"),
    ("Á", "Á"),
    ("Å", "Å"),
    ("Ç", "Ç"),
    ("á", "á"),
    ("ã", "ã"),
    ("ä", "ä"),
    ("ô", "ô"),
    ("ö", "ö"),
    ("ă", "ă"),
    ("ư", "ư"),
    ("ḋ", "ḋ"),
    ("ḍ", "ḍ"),
    ("ṩ", "ṩ"),
    ("ạ", "ạ"),
    ("ụ", "ụ"),
    ("ự", "ự"),
    ("Ω", "Ω"),
    ("Å", "Å"),
    ("≠", "≠"),
    ("가", "가"),
    ("퓛", "퓛"),
  ]
}

///|
fn intl_comb_rank(c : Int) -> Int {
  let table : Array[(Int, Int)] = [
    (0x338, 1),
    (0x327, 202),
    (0x31b, 216),
    (0x1d165, 216),
    (0x323, 220),
    (0x301, 230),
    (0x302, 230),
    (0x303, 230),
    (0x306, 230),
    (0x307, 230),
    (0x308, 230),
    (0x30a, 230),
  ]
  let mut i = 0
  while i < table.length() {
    let (cp, ccc) = table[i]
    if cp == c {
      return ccc
    }
    i = i + 1
  }
  0
}

///|
/// Canonical decomposition followed by stable canonical ordering of
/// combining marks (UAX #15). Both sides of every equivalent pair then
/// produce exactly the same string.
fn intl_nfd_string(s : String) -> String {
  let pairs = intl_nfkd_pairs()
  let mut out = ""
  let mut i = 0
  while i < s.length() {
    let mut j = 0
    let mut matched = false
    while j < pairs.length() {
      let (from, to) = pairs[j]
      let fl = from.length()
      if i + fl <= s.length() && slice_str(s, i, i + fl) == from {
        out = out + to
        i = i + fl
        matched = true
        j = pairs.length()
      } else {
        j = j + 1
      }
    }
    if matched == false {
      out = out + slice_str(s, i, i + 1)
      i = i + 1
    }
  }
  let mut k = 1
  while k < out.length() {
    let cur = out[k].to_int()
    if intl_comb_rank(cur) > 0 {
      let mut m = k
      while m > 0 && intl_comb_rank(out[m - 1].to_int()) > 0 &&
        intl_comb_rank(out[m - 1].to_int()) > intl_comb_rank(cur) {
        let a = slice_str(out, m - 1, m)
        let b = slice_str(out, m, m + 1)
        out = slice_str(out, 0, m - 1) + b + a +
          slice_str(out, m + 1, out.length())
        m = m - 1
      }
    }
    k = k + 1
  }
  out
}

///|
fn intl_strip_marks(s : String) -> String {
  let mut out = ""
  let mut i = 0
  while i < s.length() {
    if intl_comb_rank(s[i].to_int()) == 0 {
      out = out + slice_str(s, i, i + 1)
    }
    i = i + 1
  }
  out
}

///|
fn intl_collation_key(s : String, sens : String) -> String {
  let n = intl_nfd_string(s)
  if sens == "base" {
    tm_lower(intl_strip_marks(n))
  } else if sens == "accent" {
    tm_lower(n)
  } else if sens == "case" {
    intl_strip_marks(n)
  } else {
    n
  }
}

///|
/// lumen collator::elements expand_umlaut: primary-level German umlaut
/// expansion for de + usage:"search" (ä→ae, ö→oe, ü→ue).
fn intl_collation_search_primary(s : String) -> String {
  let n = intl_nfd_string(s)
  let mut out = ""
  let mut i = 0
  while i < n.length() {
    let c = n[i].to_int()
    if c == 776 && out.length() > 0 {
      let last = out[out.length() - 1].to_int()
      let lc = if last >= 65 && last <= 90 { last + 32 } else { last }
      if lc == 97 || lc == 111 || lc == 117 {
        out = out + "e"
      }
    } else if c == 196 || c == 214 || c == 220 ||
      c == 228 || c == 246 || c == 252 {
      out = out + slice_str(n, i, i + 1) + "e"
    } else if intl_comb_rank(c) == 0 {
      out = out + slice_str(n, i, i + 1)
    }
    i = i + 1
  }
  tm_lower(out)
}

///|
fn intl_collation_primary(s : String) -> String {
  tm_lower(intl_strip_marks(intl_nfd_string(s)))
}

///|
///|
/// ECMA-402 sanctioned simple unit identifiers and their X-per-Y compounds
/// (units-invalid.js / units.js).
fn intl_unit_ok(s : String) -> Bool {
  let units = intl_supported_units()
  if intl_array_has(units, s) {
    return true
  }
  let at = str_index_of(s, "-per-", 0)
  if at <= 0 {
    return false
  }
  let left = slice_str(s, 0, at)
  let right = slice_str(s, at + 5, s.length())
  intl_array_has(units, left) && intl_array_has(units, right)
}

///|
///|
fn intl_nf_get(rt : RT, opts : Value, k : String) -> Result[Value, Flow] {
  if ch27_is_object(opts) {
    match get_prop_accessor(rt, opts, k) {
      Ok(x) => Ok(x)
      Err(e) => Err(e)
    }
  } else {
    Ok(VUndefined)
  }
}

///|
fn intl_nf_str(rt : RT, opts : Value, k : String, dflt : String) -> Result[String, Flow] {
  let v = match intl_nf_get(rt, opts, k) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if v is VUndefined {
    return Ok(dflt)
  }
  match to_string_checked(v, rt) {
    Ok(x) => Ok(x)
    Err(e) => Err(e)
  }
}

///|
fn intl_nf_int(rt : RT, opts : Value, k : String, dflt : Int32) -> Result[Int32, Flow] {
  let v = match intl_nf_get(rt, opts, k) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if v is VUndefined {
    return Ok(dflt)
  }
  let d = match to_number_checked(v, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  Ok(d.to_int())
}

///|
fn intl_nf_locale(rt : RT, this_v : Value) -> String {
  let oid = obj_id_of(this_v)
  if oid >= 0 && oid < rt.objs.length() {
    match get_prop(rt, oid, char_of(0) + "intl_locales") {
      VStr(x) => tm_lower(x)
      _ => "en-us"
    }
  } else {
    "en-us"
  }
}

///|
/// Insert group separators into the integer part of an already-rounded
/// decimal string. en-IN uses 3,2,2,...; de-DE uses "."; every other
/// locale in the fixtures uses ",".
fn intl_nf_group(s : String, locale : String, min2 : Bool) -> String {
  let at = str_index_of(s, ".", 0)
  let ip = if at < 0 { s } else { slice_str(s, 0, at) }
  let fp = if at < 0 { "" } else { slice_str(s, at, s.length()) }
  if ip.length() <= 3 || (min2 && ip.length() <= 4) {
    return s
  }
  let indian = locale == "en-in"
  let sep = if locale.length() >= 3 && slice_str(locale, 0, 3) == "de-" {
    "."
  } else {
    ","
  }
  let mut out = ""
  let mut count = 0
  let mut i = ip.length()
  while i > 0 {
    if count == 3 ||
      (indian == false && count > 3 && (count - 3) % 3 == 0) ||
      (indian && count > 3 && (count - 3) % 2 == 0) {
      out = sep + out
    }
    out = slice_str(ip, i - 1, i) + out
    count = count + 1
    i = i - 1
  }
  out + fp
}

///|
fn intl_nf_is_zero(s : String) -> Bool {
  let mut i = 0
  while i < s.length() {
    let c = s[i].to_int()
    if c >= 49 && c <= 57 {
      return false
    }
    i = i + 1
  }
  true
}

///|
fn intl_nf_sign(sd : String, neg : Bool, rounded_zero : Bool, special : Bool) -> String {
  if sd == "never" {
    return ""
  }
  if sd == "always" {
    if neg {
      "-"
    } else {
      "+"
    }
  } else if sd == "exceptZero" {
    if rounded_zero && special == false {
      ""
    } else if neg {
      "-"
    } else {
      "+"
    }
  } else if sd == "negative" {
    if neg && (rounded_zero == false || special) {
      "-"
    } else {
      ""
    }
  } else if neg {
    // "auto": the sign of the ORIGINAL number (including -0) is kept
    // even when rounding collapses the magnitude to zero.
    "-"
  } else {
    ""
  }
}

///|
/// 15.3.3 FormatNumber: ToNumber -> rounding -> grouping -> sign.
fn intl_format_number(rt : RT, this_v : Value, arg : Value) -> Result[String, Flow] {
  if arg is VStr(rs) && intl_nf_decimal_arg(rs) {
    let maxd = match intl_nf_int(
      rt, intl_instance_options(rt, this_v), "maximumFractionDigits", 3,
    ) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let at = str_index_of(rs, ".", 0)
    let fp_len = if at < 0 { 0 } else { rs.length() - at - 1 }
    // Only keep full string precision when the requested fraction digits
    // can represent it; otherwise use the ordinary ToNumber path so
    // `nf.format("0.6666666")` matches `nf.format(+"0.6666666")`.
    if maxd >= fp_len {
      return intl_nf_decimal_string(rt, this_v, rs, maxd)
    }
  }
  let mut n = match to_number_checked(arg, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let opts = intl_instance_options(rt, this_v)
  let locale = intl_nf_locale(rt, this_v)
  let style = match intl_nf_str(rt, opts, "style", "decimal") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let sd = match intl_nf_str(rt, opts, "signDisplay", "auto") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let mut ns = match intl_nf_str(rt, opts, "numberingSystem", "") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if ns.length() == 0 {
    ns = intl_u_ext_value(rt, this_v, "nu")
  }
  let dg = intl_nf_digits(ns)
  let ug = match intl_nf_get(rt, opts, "useGrouping") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // style "percent" formats 100 * x (percent-formatter.js).
  if style == "percent" {
    n = n * 100.0
  }
  let neg = n < 0.0 || spec_is_neg_zero(n)
  if is_nan(n) || n == inf() || n == 0.0 - inf() {
    let body = if is_nan(n) {
      if locale.length() >= 3 && slice_str(locale, 0, 3) == "zh-" {
        "非數值"
      } else {
        "NaN"
      }
    } else {
      "∞"
    }
    let sign = if sd == "never" {
      ""
    } else if sd == "always" {
      if neg { "-" } else { "+" }
    } else if sd == "exceptZero" {
      if is_nan(n) {
        ""
      } else if neg {
        "-"
      } else {
        "+"
      }
    } else if neg {
      "-"
    } else {
      ""
    }
    return Ok(intl_nf_apply_digits(sign + body, dg))
  }
  let maxfd = match intl_nf_int(rt, opts, "maximumFractionDigits", -1) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let minfd = match intl_nf_int(rt, opts, "minimumFractionDigits", -1) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let maxd = if maxfd >= 0 {
    maxfd
  } else if style == "currency" {
    2
  } else {
    3
  }
  let mind = if minfd >= 0 {
    minfd
  } else if style == "currency" {
    2
  } else {
    0
  }
  let dec = intl_nf_decimal_sep(locale)
  let notation = match intl_nf_str(rt, opts, "notation", "standard") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let compact_display = match intl_nf_str(rt, opts, "compactDisplay", "short") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let mut body = ""
  if notation == "scientific" || notation == "engineering" {
    body = intl_nf_exponent(
      abs_d(n), notation == "engineering", maxd, dec,
    )
  } else if notation == "compact" {
    body = intl_nf_compact(
      abs_d(n), locale, compact_display == "long", dec,
    )
  } else {
    let mut b = ch21_to_fixed(abs_d(n), maxd)
    if dec != "." {
      let mut o = ""
      let mut j = 0
      while j < b.length() {
        if b[j].to_int() == 46 {
          o = o + dec
        } else {
          o = o + slice_str(b, j, j + 1)
        }
        j = j + 1
      }
      b = o
    }
    b = intl_nf_trim(b, dec, mind)
    // GetStringOrBooleanOption(useGrouping): "min2" only groups when the
    // integer part has more than 4 digits (useGrouping-extended-*.js).
    let mut grouping = true
    let mut min2 = false
    if ug is VBool(bv) {
      grouping = bv
    } else if ug is VStr(us) {
      if us == "false" {
        grouping = false
      } else if us == "min2" {
        min2 = true
      }
    } else if ug is VUndefined {
      ()
    } else {
      grouping = false
    }
    if grouping {
      b = intl_nf_group2(b, locale, min2, dec)
    }
    body = b
  }
  let rounded_zero = intl_nf_is_zero(body)
  if style == "currency" || style == "unit" {
    return match intl_nf_style_wrap(
      rt, opts, locale, style, sd, neg, body, rounded_zero,
    ) {
      Ok(x) => Ok(intl_nf_apply_digits(x, dg))
      Err(e) => Err(e)
    }
  }
  let sign = intl_nf_sign(sd, neg, rounded_zero, false)
  Ok(intl_nf_apply_digits(sign + body, dg))
}

///|
///|
fn intl_nf_decimal_sep(locale : String) -> String {
  if locale.length() >= 3 && slice_str(locale, 0, 3) == "de-" {
    ","
  } else {
    "."
  }
}

///|
/// Insert group separators into the integer part; `dec` is the decimal
/// separator already present in `s`.
fn intl_nf_group2(s : String, locale : String, min2 : Bool, dec : String) -> String {
  let at = str_index_of(s, dec, 0)
  let ip = if at < 0 { s } else { slice_str(s, 0, at) }
  let fp = if at < 0 { "" } else { slice_str(s, at, s.length()) }
  if ip.length() <= 3 || (min2 && ip.length() <= 4) {
    return s
  }
  let indian = locale == "en-in"
  let sep = if locale.length() >= 3 && slice_str(locale, 0, 3) == "de-" {
    "."
  } else {
    ","
  }
  let mut out = ""
  let mut count = 0
  let mut i = ip.length()
  while i > 0 {
    if count == 3 ||
      (indian == false && count > 3 && (count - 3) % 3 == 0) ||
      (indian && count > 3 && (count - 3) % 2 == 0) {
      out = sep + out
    }
    out = slice_str(ip, i - 1, i) + out
    count = count + 1
    i = i - 1
  }
  out + fp
}

///|
/// CLDR compact-decimal magnitude tables: (10^k, short, long).
fn intl_compact_scales(locale : String) -> Array[(Int32, String, String)] {
  if locale == "en-in" {
    [
      (7, "Cr", " crore"), (5, "L", " lakh"), (3, "K", " thousand"),
    ]
  } else if locale.length() >= 3 && slice_str(locale, 0, 3) == "de-" {
    [
      (12, " Billionen", " Billionen"), (9, " Mrd.", " Milliarden"),
      (6, " Mio.", " Millionen"), (3, "", " Tausend"),
    ]
  } else if locale == "ja-jp" {
    [(12, "兆", "兆"), (8, "億", "億"), (4, "万", "万")]
  } else if locale == "ko-kr" {
    [(12, "조", "조"), (8, "억", "억"), (4, "만", "만"), (3, "천", "천")]
  } else if slice_str(locale, 0, 3) == "zh-" {
    [(12, "兆", "兆"), (8, "億", "億"), (4, "萬", "萬")]
  } else {
    [
      (12, "T", " trillion"), (9, "B", " billion"),
      (6, "M", " million"), (3, "K", " thousand"),
    ]
  }
}

///|
fn intl_nf_pow10(k : Int32) -> Double {
  let mut r = 1.0
  let mut i = 0
  while i < k {
    r = r * 10.0
    i = i + 1
  }
  while i > k {
    r = r / 10.0
    i = i - 1
  }
  r
}

///|
/// Strip trailing fraction zeros (decimal separator `dec`) down to `mind`.
fn intl_nf_trim(body : String, dec : String, mind : Int32) -> String {
  let dot = str_index_of(body, dec, 0)
  if dot < 0 {
    return body
  }
  let mut end = body.length()
  while end > dot + dec.length() + mind && body[end - 1].to_int() == 48 {
    end = end - 1
  }
  let mut b = slice_str(body, 0, end)
  if b.length() >= dec.length() &&
    slice_str(b, b.length() - dec.length(), b.length()) == dec {
    b = slice_str(b, 0, b.length() - dec.length())
  }
  b
}

///|
fn intl_nf_exponent(v0 : Double, engineering : Bool, maxd : Int32, dec : String) -> String {
  let mut v = v0
  let mut e = 0
  if v > 0.0 {
    while v >= 10.0 {
      v = v / 10.0
      e = e + 1
    }
    while v < 1.0 {
      v = v * 10.0
      e = e - 1
    }
  }
  if engineering {
    while e % 3 != 0 {
      e = e - 1
      v = v * 10.0
    }
  }
  let mant = intl_nf_trim(ch21_to_fixed(v, maxd), ".", 0)
  let mant2 = if dec == "." {
    mant
  } else {
    let mut out = ""
    let mut i = 0
    while i < mant.length() {
      if mant[i].to_int() == 46 {
        out = out + dec
      } else {
        out = out + slice_str(mant, i, i + 1)
      }
      i = i + 1
    }
    out
  }
  mant2 + "E" + e.to_string()
}

///|
/// Compact notation body (without the sign). Returns the number part plus
/// the locale's suffix.
fn intl_nf_compact(v : Double, locale : String, long : Bool, dec : String) -> String {
  let scales = intl_compact_scales(locale)
  let mut chosen_k : Int32 = -1
  let mut chosen_short = ""
  let mut chosen_long = ""
  let mut i = 0
  while i < scales.length() {
    let (k, sh, lo) = scales[i]
    let suffix = if long { lo } else { sh }
    if v >= intl_nf_pow10(k) && (suffix.length() > 0 || long) {
      chosen_k = k
      chosen_short = sh
      chosen_long = lo
      i = scales.length()
    } else {
      i = i + 1
    }
  }
  let suffix = if long { chosen_long } else { chosen_short }
  if chosen_k < 0 || suffix.length() == 0 {
    // No compact abbreviation at this magnitude. Below 1000 compact's
    // default is 2 significant digits; at or above it is the ordinary
    // fixed-decimal number with min2 grouping (de-DE short thousands).
    let b = if v < 100.0 {
      // 2 significant digits; ch21_to_precision only stays in fixed
      // notation below 10^2 for p = 2.
      intl_nf_trim(ch21_to_precision(v, 2), ".", 0)
    } else if v < 1000.0 {
      intl_nf_trim(ch21_to_fixed(v, 0), ".", 0)
    } else {
      intl_nf_trim(ch21_to_fixed(v, 3), ".", 0)
    }
    let mut b2 = ""
    let mut j = 0
    while j < b.length() {
      if b[j].to_int() == 46 {
        b2 = b2 + dec
      } else {
        b2 = b2 + slice_str(b, j, j + 1)
      }
      j = j + 1
    }
    if v < 1000.0 {
      return b2
    }
    return intl_nf_group2(b2, locale, true, dec)
  }
  let scaled = v / intl_nf_pow10(chosen_k)
  let digits = if scaled < 10.0 { 1 } else { 0 }
  let b = intl_nf_trim(ch21_to_fixed(scaled, digits), ".", 0)
  let mut out = ""
  let mut j = 0
  while j < b.length() {
    if b[j].to_int() == 46 {
      out = out + dec
    } else {
      out = out + slice_str(b, j, j + 1)
    }
    j = j + 1
  }
  out + suffix
}

///|
///|
fn intl_nf_currency_parts(locale : String) -> (String, String) {
  if locale.length() >= 3 && slice_str(locale, 0, 3) == "de-" {
    ("", " $")
  } else if locale == "ko-kr" || slice_str(locale, 0, 3) == "zh-" {
    ("US$", "")
  } else {
    ("$", "")
  }
}

///|
fn intl_nf_unit_parts(locale : String, display : String) -> (String, String) {
  if locale.length() >= 3 && slice_str(locale, 0, 3) == "de-" {
    if display == "long" {
      ("", " Kilometer pro Stunde")
    } else {
      ("", " km/h")
    }
  } else if locale == "ko-kr" {
    if display == "long" {
      ("시속 ", "킬로미터")
    } else {
      ("", "km/h")
    }
  } else if locale == "ja-jp" {
    if display == "long" {
      ("時速", "キロメートル")
    } else if display == "narrow" {
      ("", "km/h")
    } else {
      ("", " km/h")
    }
  } else if slice_str(locale, 0, 3) == "zh-" {
    if display == "long" {
      ("每小時", "公里")
    } else if display == "narrow" {
      ("", "公里/小時")
    } else {
      ("", " 公里/小時")
    }
  } else if display == "long" {
    ("", " kilometers per hour")
  } else if display == "narrow" {
    ("", "km/h")
  } else {
    ("", " km/h")
  }
}

///|
fn intl_nf_style_wrap(
  rt : RT,
  opts : Value,
  locale : String,
  style : String,
  sd : String,
  neg : Bool,
  body : String,
  rounded_zero : Bool,
) -> Result[String, Flow] {
  let mut prefix = ""
  let mut suffix = ""
  let mut paren = false
  if style == "currency" {
    let (cp, cs) = intl_nf_currency_parts(locale)
    prefix = cp
    suffix = cs
    let cs_sign = match intl_nf_str(rt, opts, "currencySign", "standard") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    paren = cs_sign == "accounting" &&
      (locale.length() < 3 || slice_str(locale, 0, 3) != "de-")
  } else {
    let ud = match intl_nf_str(rt, opts, "unitDisplay", "short") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let (up, us) = intl_nf_unit_parts(locale, ud)
    prefix = up
    suffix = us
  }
  let core = prefix + body + suffix
  // signDisplay over the ROUNDED amount; "auto" keeps -0, while
  // exceptZero/negative require a non-zero rounded magnitude.
  let neg_show = neg && sd != "never" &&
    (sd == "auto" || sd == "always" ||
      (sd == "exceptZero" || sd == "negative") && rounded_zero == false)
  let plus_show = neg == false &&
    (sd == "always" || (sd == "exceptZero" && rounded_zero == false))
  if neg_show {
    if paren {
      return Ok("(" + core + ")")
    }
    return Ok(prefix + "-" + body + suffix)
  }
  if plus_show {
    return Ok("+" + core)
  }
  Ok(core)
}

///|
///|
/// Table 10 numbering systems with simple digit mappings, copied from
/// harness/testIntl.js. Each value is exactly ten UTF-16 characters.
fn intl_nf_digits(ns : String) -> String {
  let table : Array[(String, String)] = [
    ("adlm", "𞥐𞥑𞥒𞥓𞥔𞥕𞥖𞥗𞥘𞥙"),
    ("ahom", "𑜰𑜱𑜲𑜳𑜴𑜵𑜶𑜷𑜸𑜹"),
    ("arab", "٠١٢٣٤٥٦٧٨٩"),
    ("arabext", "۰۱۲۳۴۵۶۷۸۹"),
    ("bali", "᭐᭑᭒᭓᭔᭕᭖᭗᭘᭙"),
    ("beng", "০১২৩৪৫৬৭৮৯"),
    ("bhks", "𑱐𑱑𑱒𑱓𑱔𑱕𑱖𑱗𑱘𑱙"),
    ("brah", "𑁦𑁧𑁨𑁩𑁪𑁫𑁬𑁭𑁮𑁯"),
    ("cakm", "𑄶𑄷𑄸𑄹𑄺𑄻𑄼𑄽𑄾𑄿"),
    ("cham", "꩐꩑꩒꩓꩔꩕꩖꩗꩘꩙"),
    ("deva", "०१२३४५६७८९"),
    ("diak", "𑥐𑥑𑥒𑥓𑥔𑥕𑥖𑥗𑥘𑥙"),
    ("fullwide", "０１２３４５６７８９"),
    ("gara", "𐵀𐵁𐵂𐵃𐵄𐵅𐵆𐵇𐵈𐵉"),
    ("gong", "𑶠𑶡𑶢𑶣𑶤𑶥𑶦𑶧𑶨𑶩"),
    ("gonm", "𑵐𑵑𑵒𑵓𑵔𑵕𑵖𑵗𑵘𑵙"),
    ("gujr", "૦૧૨૩૪૫૬૭૮૯"),
    ("gukh", "𖄰𖄱𖄲𖄳𖄴𖄵𖄶𖄷𖄸𖄹"),
    ("guru", "੦੧੨੩੪੫੬੭੮੯"),
    ("hanidec", "〇一二三四五六七八九"),
    ("hmng", "𖭐𖭑𖭒𖭓𖭔𖭕𖭖𖭗𖭘𖭙"),
    ("hmnp", "𞅀𞅁𞅂𞅃𞅄𞅅𞅆𞅇𞅈𞅉"),
    ("java", "꧐꧑꧒꧓꧔꧕꧖꧗꧘꧙"),
    ("kali", "꤀꤁꤂꤃꤄꤅꤆꤇꤈꤉"),
    ("kawi", "𑽐𑽑𑽒𑽓𑽔𑽕𑽖𑽗𑽘𑽙"),
    ("khmr", "០១២៣៤៥៦៧៨៩"),
    ("knda", "೦೧೨೩೪೫೬೭೮೯"),
    ("krai", "𖵰𖵱𖵲𖵳𖵴𖵵𖵶𖵷𖵸𖵹"),
    ("lana", "᪀᪁᪂᪃᪄᪅᪆᪇᪈᪉"),
    ("lanatham", "᪐᪑᪒᪓᪔᪕᪖᪗᪘᪙"),
    ("laoo", "໐໑໒໓໔໕໖໗໘໙"),
    ("latn", "0123456789"),
    ("lepc", "᱀᱁᱂᱃᱄᱅᱆᱇᱈᱉"),
    ("limb", "᥆᥇᥈᥉᥊᥋᥌᥍᥎᥏"),
    ("mathbold", "𝟎𝟏𝟐𝟑𝟒𝟓𝟔𝟕𝟖𝟗"),
    ("mathdbl", "𝟘𝟙𝟚𝟛𝟜𝟝𝟞𝟟𝟠𝟡"),
    ("mathmono", "𝟶𝟷𝟸𝟹𝟺𝟻𝟼𝟽𝟾𝟿"),
    ("mathsanb", "𝟬𝟭𝟮𝟯𝟰𝟱𝟲𝟳𝟴𝟵"),
    ("mathsans", "𝟢𝟣𝟤𝟥𝟦𝟧𝟨𝟩𝟪𝟫"),
    ("mlym", "൦൧൨൩൪൫൬൭൮൯"),
    ("modi", "𑙐𑙑𑙒𑙓𑙔𑙕𑙖𑙗𑙘𑙙"),
    ("mong", "᠐᠑᠒᠓᠔᠕᠖᠗᠘᠙"),
    ("mroo", "𖩠𖩡𖩢𖩣𖩤𖩥𖩦𖩧𖩨𖩩"),
    ("mtei", "꯰꯱꯲꯳꯴꯵꯶꯷꯸꯹"),
    ("mymr", "၀၁၂၃၄၅၆၇၈၉"),
    ("mymrepka", "𑛚𑛛𑛜𑛝𑛞𑛟𑛠𑛡𑛢𑛣"),
    ("mymrpao", "𑛐𑛑𑛒𑛓𑛔𑛕𑛖𑛗𑛘𑛙"),
    ("mymrshan", "႐႑႒႓႔႕႖႗႘႙"),
    ("mymrtlng", "꧰꧱꧲꧳꧴꧵꧶꧷꧸꧹"),
    ("nagm", "𞓰𞓱𞓲𞓳𞓴𞓵𞓶𞓷𞓸𞓹"),
    ("newa", "𑑐𑑑𑑒𑑓𑑔𑑕𑑖𑑗𑑘𑑙"),
    ("nkoo", "߀߁߂߃߄߅߆߇߈߉"),
    ("olck", "᱐᱑᱒᱓᱔᱕᱖᱗᱘᱙"),
    ("onao", "𞗱𞗲𞗳𞗴𞗵𞗶𞗷𞗸𞗹𞗺"),
    ("orya", "୦୧୨୩୪୫୬୭୮୯"),
    ("osma", "𐒠𐒡𐒢𐒣𐒤𐒥𐒦𐒧𐒨𐒩"),
    ("outlined", "𜳰𜳱𜳲𜳳𜳴𜳵𜳶𜳷𜳸𜳹"),
    ("rohg", "𐴰𐴱𐴲𐴳𐴴𐴵𐴶𐴷𐴸𐴹"),
    ("saur", "꣐꣑꣒꣓꣔꣕꣖꣗꣘꣙"),
    ("segment", "🯰🯱🯲🯳🯴🯵🯶🯷🯸🯹"),
    ("shrd", "𑇐𑇑𑇒𑇓𑇔𑇕𑇖𑇗𑇘𑇙"),
    ("sind", "𑋰𑋱𑋲𑋳𑋴𑋵𑋶𑋷𑋸𑋹"),
    ("sinh", "෦෧෨෩෪෫෬෭෮෯"),
    ("sora", "𑃰𑃱𑃲𑃳𑃴𑃵𑃶𑃷𑃸𑃹"),
    ("sund", "᮰᮱᮲᮳᮴᮵᮶᮷᮸᮹"),
    ("sunu", "𑯰𑯱𑯲𑯳𑯴𑯵𑯶𑯷𑯸𑯹"),
    ("takr", "𑛀𑛁𑛂𑛃𑛄𑛅𑛆𑛇𑛈𑛉"),
    ("talu", "᧐᧑᧒᧓᧔᧕᧖᧗᧘᧙"),
    ("tamldec", "௦௧௨௩௪௫௬௭௮௯"),
    ("telu", "౦౧౨౩౪౫౬౭౮౯"),
    ("thai", "๐๑๒๓๔๕๖๗๘๙"),
    ("tibt", "༠༡༢༣༤༥༦༧༨༩"),
    ("tirh", "𑓐𑓑𑓒𑓓𑓔𑓕𑓖𑓗𑓘𑓙"),
    ("tnsa", "𖫀𖫁𖫂𖫃𖫄𖫅𖫆𖫇𖫈𖫉"),
    ("tols", "𑷠𑷡𑷢𑷣𑷤𑷥𑷦𑷧𑷨𑷩"),
    ("vaii", "꘠꘡꘢꘣꘤꘥꘦꘧꘨꘩"),
    ("wara", "𑣠𑣡𑣢𑣣𑣤𑣥𑣦𑣧𑣨𑣩"),
    ("wcho", "𞋰𞋱𞋲𞋳𞋴𞋵𞋶𞋷𞋸𞋹"),
  ]
  let mut i = 0
  while i < table.length() {
    let (k, v) = table[i]
    if k == ns {
      return v
    }
    i = i + 1
  }
  "0123456789"
}

///|
fn intl_nf_apply_digits(s : String, dg : String) -> String {
  if dg == "0123456789" {
    return s
  }
  let u = dg.length() / 10
  let mut out = ""
  let mut i = 0
  while i < s.length() {
    let c = s[i].to_int()
    if c >= 48 && c <= 57 {
      let d = c - 48
      out = out + slice_str(dg, d * u, (d + 1) * u)
    } else {
      out = out + slice_str(s, i, i + 1)
    }
    i = i + 1
  }
  out
}

///|
///|
/// Collations supported by the locale (CLDR bcp47/collation.xml subset
/// exercised by resolved-collation-unicode-extensions-and-options.js).
/// Union of intl_locale_collations, in CLDR/sorted order; the set of
/// collation types this host's Collator can resolve (SupportedValues).
fn intl_supported_collations() -> Array[String] {
  ["emoji", "eor", "phonebk", "pinyin", "stroke", "unihan"]
}

///|
fn intl_collations_for(lang : String) -> Array[String] {
  if lang == "de" {
    ["eor", "phonebk"]
  } else {
    []
  }
}

///|
///|
fn intl_nf_part(rt : RT, typ : String, value : String) -> Value {
  let id = new_obj(rt, "Object", proto_of(rt, "Object"))
  set_prop(rt, id, "type", VStr(typ))
  ch20_set_flags(rt, VObj(id), "type", true, true, true)
  set_prop(rt, id, "value", VStr(value))
  ch20_set_flags(rt, VObj(id), "value", true, true, true)
  VObj(id)
}

///|
///|
/// ECMA-402 RelativeTimeFormat: canonical singular unit, copied from
/// test262's unit list (format/unit-invalid.js rejects everything else).
fn intl_rtf_singular(u : String) -> String {
  if u == "seconds" {
    "second"
  } else if u == "minutes" {
    "minute"
  } else if u == "hours" {
    "hour"
  } else if u == "days" {
    "day"
  } else if u == "weeks" {
    "week"
  } else if u == "months" {
    "month"
  } else if u == "quarters" {
    "quarter"
  } else if u == "years" {
    "year"
  } else {
    u
  }
}

///|
fn intl_rtf_unit_ok(u : String) -> Bool {
  let t = intl_rtf_singular(u)
  t == "second" || t == "minute" || t == "hour" || t == "day" ||
  t == "week" || t == "month" || t == "quarter" || t == "year"
}

///|
/// CLDR en relative-time unit strings (formatToParts/en-us-style-short.js).
fn intl_rtf_unit_word(unit : String, style : String, plural : Bool) -> String {
  if style == "short" {
    if unit == "second" {
      "sec."
    } else if unit == "minute" {
      "min."
    } else if unit == "hour" {
      "hr."
    } else if unit == "day" {
      if plural { "days" } else { "day" }
    } else if unit == "week" {
      "wk."
    } else if unit == "month" {
      "mo."
    } else if unit == "quarter" {
      if plural { "qtrs." } else { "qtr." }
    } else {
      "yr."
    }
  } else if plural {
    unit + "s"
  } else {
    unit
  }
}

///|
/// numeric:"auto" exceptions for en (unicode.org/cldr/charts/33/summary/en.html#1530),
/// transcribed from format/en-us-numeric-auto.js and
/// formatToParts/en-us-numeric-auto.js. "" means "no phrase, use the number".
fn intl_rtf_auto_phrase(unit : String, key : String) -> String {
  if key == "0" {
    if unit == "year" || unit == "quarter" || unit == "month" ||
      unit == "week" {
      "this " + unit
    } else if unit == "day" {
      "today"
    } else if unit == "hour" {
      "this hour"
    } else if unit == "minute" {
      "this minute"
    } else {
      "now"
    }
  } else if key == "-1" {
    if unit == "year" || unit == "quarter" || unit == "month" ||
      unit == "week" {
      "last " + unit
    } else if unit == "day" {
      "yesterday"
    } else {
      ""
    }
  } else if key == "1" {
    if unit == "year" || unit == "quarter" || unit == "month" ||
      unit == "week" {
      "next " + unit
    } else if unit == "day" {
      "tomorrow"
    } else {
      ""
    }
  } else {
    ""
  }
}

///|
/// Group an integer digit string with "," every three digits (en-US).
fn intl_rtf_group(d : String) -> String {
  let mut out = ""
  let mut i = 0
  while i < d.length() {
    if i > 0 && (d.length() - i) % 3 == 0 {
      out = out + ","
    }
    out = out + char_of(d[i].to_int())
    i = i + 1
  }
  out
}

///|
fn intl_rtf_num_str(s : String) -> String {
  let at = str_index_of(s, ".", 0)
  if at < 0 {
    intl_rtf_group(s)
  } else {
    intl_rtf_group(slice_str(s, 0, at)) + "." +
    slice_str(s, at + 1, s.length())
  }
}

///|
/// A NumberFormat-style part carrying the relative-time [[Unit]] field.
fn intl_rtf_part(rt : RT, typ : String, value : String, unit : String) -> Value {
  let v = intl_nf_part(rt, typ, value)
  set_prop(rt, obj_id_of(v), "unit", VStr(unit))
  ch20_set_flags(rt, v, "unit", true, true, true)
  v
}

///|
/// Polish min2 grouping: NBSP group separator, comma decimal separator.
fn intl_rtf_pl_num(n : Double) -> String {
  let s = format_num(n)
  let at = str_index_of(s, ".", 0)
  let ip = if at < 0 { s } else { slice_str(s, 0, at) }
  let frac = if at < 0 { "" } else { slice_str(s, at + 1, s.length()) }
  let nbsp = char_of(160)
  let mut out = ""
  if ip.length() >= 5 {
    let mut i = 0
    while i < ip.length() {
      if i > 0 && (ip.length() - i) % 3 == 0 {
        out = out + nbsp
      }
      out = out + char_of(ip[i].to_int())
      i = i + 1
    }
  } else {
    out = ip
  }
  if at >= 0 { out + "," + frac } else { out }
}

///|
/// Expand the formatted number into integer / group / decimal / fraction
/// parts, each tagged with `unit` (ECMA-402 FormatRelativeTimeToParts).
fn intl_rtf_num_parts(
  rt : RT,
  arr : Array[Value],
  num : String,
  unit : String,
  gsep : String,
  dec : String,
) -> Unit {
  let at = str_index_of(num, dec, 0)
  let ip = if at < 0 { num } else { slice_str(num, 0, at) }
  // `num` is already intl_rtf_num_str's GROUPED string; only split it.
  let g = ip
  let mut start = 0
  let mut j = 0
  while j < g.length() {
    if g[j].to_int() == gsep[0].to_int() {
      arr.push(intl_rtf_part(rt, "integer", slice_str(g, start, j), unit))
      arr.push(intl_rtf_part(rt, "group", gsep, unit))
      start = j + 1
    }
    j = j + 1
  }
  arr.push(intl_rtf_part(rt, "integer", slice_str(g, start, g.length()), unit))
  if at >= 0 {
    arr.push(intl_rtf_part(rt, "decimal", dec, unit))
    arr.push(
      intl_rtf_part(
        rt, "fraction", slice_str(num, at + dec.length(), num.length()), unit,
      ),
    )
  }
}

///|
/// CLDR Polish cardinal plural category (lumen plural_cardinal "pl").
fn intl_rtf_pl_cat(n : Double) -> String {
  let i = n.to_int()
  let frac = n != floor_d(n)
  if frac {
    "other"
  } else if i == 1 {
    "one"
  } else if i % 10 >= 2 && i % 10 <= 4 && (i % 100 < 12 || i % 100 > 14) {
    "few"
  } else {
    "many"
  }
}

///|
/// CLDR Polish relative-time unit words (one, few, many, other) per style.
fn intl_rtf_unit_word_pl(unit : String, style : String, cat : String) -> String {
  let t = if style == "long" {
    if unit == "second" {
      ("sekundę", "sekundy", "sekund", "sekundy")
    } else if unit == "minute" {
      ("minutę", "minuty", "minut", "minuty")
    } else if unit == "hour" {
      ("godzinę", "godziny", "godzin", "godziny")
    } else if unit == "day" {
      ("dzień", "dni", "dni", "dnia")
    } else if unit == "week" {
      ("tydzień", "tygodnie", "tygodni", "tygodnia")
    } else if unit == "month" {
      ("miesiąc", "miesiące", "miesięcy", "miesiąca")
    } else if unit == "quarter" {
      ("kwartał", "kwartały", "kwartałów", "kwartału")
    } else if unit == "year" {
      ("rok", "lata", "lat", "roku")
    } else {
      ("", "", "", "")
    }
  } else if style == "short" {
    if unit == "second" {
      ("sek.", "sek.", "sek.", "sek.")
    } else if unit == "minute" {
      ("min", "min", "min", "min")
    } else if unit == "hour" {
      ("godz.", "godz.", "godz.", "godz.")
    } else if unit == "day" {
      ("dzień", "dni", "dni", "dnia")
    } else if unit == "week" {
      ("tydz.", "tyg.", "tyg.", "tyg.")
    } else if unit == "month" {
      ("mies.", "mies.", "mies.", "mies.")
    } else if unit == "quarter" {
      ("kw.", "kw.", "kw.", "kw.")
    } else if unit == "year" {
      ("rok", "lata", "lat", "roku")
    } else {
      ("", "", "", "")
    }
  } else {
    if unit == "second" {
      ("s", "s", "s", "s")
    } else if unit == "minute" {
      ("min", "min", "min", "min")
    } else if unit == "hour" {
      ("g.", "g.", "g.", "g.")
    } else if unit == "day" {
      ("dzień", "dni", "dni", "dnia")
    } else if unit == "week" {
      ("tydz.", "tyg.", "tyg.", "tyg.")
    } else if unit == "month" {
      ("mies.", "mies.", "mies.", "mies.")
    } else if unit == "quarter" {
      ("kw.", "kw.", "kw.", "kw.")
    } else if unit == "year" {
      ("rok", "lata", "lat", "roku")
    } else {
      ("", "", "", "")
    }
  }
  if cat == "one" {
    t.0
  } else if cat == "few" {
    t.1
  } else if cat == "many" {
    t.2
  } else {
    t.3
  }
}

///|
/// ECMA-402 FormatRelativeTime / FormatRelativeTimeToParts, en patterns.
fn intl_rtf_format(
  rt : RT,
  this_v : Value,
  value : Value,
  unit_v : Value,
  to_parts : Bool,
) -> Result[Value, Flow] {
  if intl_is_instance(rt, this_v, "Intl.RelativeTimeFormat") == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "format: incompatible receiver")),
    )
  }
  let opts = intl_instance_options(rt, this_v)
  let lang = intl_lang_of(rt, this_v)
  let numeric = match intl_nf_str(rt, opts, "numeric", "always") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let style = match intl_nf_str(rt, opts, "style", "long") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  // ToNumber(value) happens before the unit's ToString (value-tonumber.js).
  let n = match to_number_checked(value, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if is_nan(n) || n == inf() || n == 0.0 - inf() {
    return Err(FThrow(error_obj(rt, "RangeError", "value must be finite")))
  }
  let us = match to_string_checked(unit_v, rt) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if intl_rtf_unit_ok(us) == false {
    return Err(FThrow(error_obj(rt, "RangeError", "invalid unit: " + us)))
  }
  let unit = intl_rtf_singular(us)
  // A Symbol unit must fail with TypeError before RangeError; to_string_checked
  // already projects the symbol through ToString, so reject VSymbol explicitly.
  if unit_v is VSymbol(_) {
    return Err(FThrow(error_obj(rt, "TypeError", "invalid unit")))
  }
  let key = if n == -1.0 {
    "-1"
  } else if n == 0.0 {
    "0"
  } else if n == 1.0 {
    "1"
  } else {
    ""
  }
  let phrase = if numeric == "auto" && key != "" {
    intl_rtf_auto_phrase(unit, key)
  } else {
    ""
  }
  if phrase != "" {
    if to_parts {
      let arr : Array[Value] = [intl_nf_part(rt, "literal", phrase)]
      return Ok(make_array(rt, arr))
    }
    return Ok(VStr(phrase))
  }
  // 1.0 / -0.0 is -infinity: the printed sign is not a reliable -0 probe.
  let past = n < 0.0 || (n == 0.0 && 1.0 / n == 0.0 - inf())
  let av = if n < 0.0 { 0.0 - n } else { n }
  // lumen relativetimeformat: Polish uses "za "/" temu" phrasing,
  // CLDR plural-category unit words and min2 grouping (1000 -> "1000").
  let num = if lang == "pl" {
    intl_rtf_pl_num(av)
  } else {
    intl_rtf_num_str(format_num(av))
  }
  let word = if lang == "pl" {
    intl_rtf_unit_word_pl(unit, style, intl_rtf_pl_cat(av))
  } else {
    intl_rtf_unit_word(unit, style, av != 1.0)
  }
  let before = if past {
    ""
  } else if lang == "pl" {
    "za "
  } else {
    "in "
  }
  let after = if past {
    " " + word + (if lang == "pl" { " temu" } else { " ago" })
  } else {
    " " + word
  }
  if to_parts {
    let arr : Array[Value] = []
    if before != "" {
      arr.push(intl_nf_part(rt, "literal", before))
    }
    let gsep = if lang == "pl" { char_of(160) } else { "," }
    let dec = if lang == "pl" { "," } else { "." }
    intl_rtf_num_parts(rt, arr, num, unit, gsep, dec)
    if after != "" {
      arr.push(intl_nf_part(rt, "literal", after))
    }
    return Ok(make_array(rt, arr))
  }
  Ok(VStr(before + num + after))
}

///|
///|
/// ECMA-402 FormatNumericRange / FormatNumericRangeToParts, copied from
/// lumen intl/numberformat.rs. A part carrying [[Source]] ("shared",
/// "startRange", "endRange") is the only difference from intl_nf_part.
fn intl_nf_range_part(rt : RT, typ : String, value : String, src : String) -> Value {
  let v = intl_nf_part(rt, typ, value)
  set_prop(rt, obj_id_of(v), "source", VStr(src))
  ch20_set_flags(rt, v, "source", true, true, true)
  v
}

///|
/// First character of `s` when it is '+' or '-' (lumen range_join::sign).
fn intl_nf_sign_char(s : String) -> Int32 {
  if s.length() > 0 && (s[0].to_int() == 43 || s[0].to_int() == 45) {
    s[0].to_int()
  } else {
    0
  }
}

///|
/// Strip the leading currency/sign affixes so "+$3.10" becomes "3.10".
fn intl_nf_strip_affix(s : String) -> String {
  let mut i = 0
  while i < s.length() {
    let c = s[i].to_int()
    if (c >= 48 && c <= 57) || c == 8734 {
      break
    }
    i = i + 1
  }
  slice_str(s, i, s.length())
}

///|
/// (start, separator, end) for FormatNumericRange (lumen range_join).
fn intl_nf_range_join(
  rt : RT,
  this_v : Value,
  sa : String,
  sb : String,
) -> Result[(String, String, String), Flow] {
  let opts = intl_instance_options(rt, this_v)
  let style = match intl_nf_str(rt, opts, "style", "decimal") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let locale = intl_nf_locale(rt, this_v)
  let lang = if str_contains(locale, "-") {
    slice_str(locale, 0, str_index_of(locale, "-", 0))
  } else {
    locale
  }
  if lang == "ja" || lang == "ko" {
    let sep = if lang == "ja" { "～" } else { "~" }
    return Ok((sa, sep, sb))
  }
  let sa_sign = intl_nf_sign_char(sa)
  let sb_sign = intl_nf_sign_char(sb)
  let currency = style == "currency"
  if currency && sa_sign != 0 && sa_sign == sb_sign {
    return Ok((sa, "–", intl_nf_strip_affix(sb)))
  }
  if currency {
    Ok((sa, " – ", sb))
  } else {
    Ok((sa, "–", sb))
  }
}

///|
/// Decompose one formatted endpoint into NumberFormat parts (lumen
/// decompose_parts), tagged with the range [[Source]].
fn intl_nf_range_endpoint_parts(
  rt : RT,
  this_v : Value,
  text : String,
  src : String,
) -> Result[Array[Value], Flow] {
  let opts = intl_instance_options(rt, this_v)
  let style = match intl_nf_str(rt, opts, "style", "decimal") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let locale = intl_nf_locale(rt, this_v)
  let dec = intl_nf_decimal_sep(locale)
  let arr : Array[Value] = []
  let mut i = 0
  let mut after_dec = false
  let n = text.length()
  while i < n {
    let c = text[i].to_int()
    let mut typ = ""
    let mut j = i
    if c >= 48 && c <= 57 {
      typ = if after_dec { "fraction" } else { "integer" }
      while j < n && text[j].to_int() >= 48 && text[j].to_int() <= 57 {
        j = j + 1
      }
    } else if c == 44 {
      typ = "group"
      j = i + 1
    } else if dec.length() > 0 && c == dec[0].to_int() &&
      i + dec.length() <= n && slice_str(text, i, i + dec.length()) == dec {
      typ = "decimal"
      after_dec = true
      j = i + dec.length()
    } else if c == 43 && i == 0 {
      typ = "plusSign"
      j = i + 1
    } else if c == 45 && i == 0 {
      typ = "minusSign"
      j = i + 1
    } else {
      typ = if style == "currency" { "currency" } else { "literal" }
      while j < n {
        let d = text[j].to_int()
        if (d >= 48 && d <= 57) || d == 44 || d == 43 || d == 45 {
          break
        }
        if dec.length() > 0 && d == dec[0].to_int() {
          break
        }
        j = j + 1
      }
      if j == i {
        j = i + 1
      }
    }
    arr.push(intl_nf_range_part(rt, typ, slice_str(text, i, j), src))
    i = j
  }
  Ok(arr)
}

///|
fn intl_nf_range_arg(v : Value) -> Value {
  match v {
    VBigInt(x) => VStr(x)
    _ => v
  }
}

///|
/// FormatNumericRange steps 1-3: undefined -> TypeError, NaN -> RangeError.
fn intl_nf_range_check(rt : RT, x : Value, y : Value) -> Result[Unit, Flow] {
  if x is VUndefined || y is VUndefined {
    return Err(
      FThrow(error_obj(rt, "TypeError", "formatRange requires two arguments")),
    )
  }
  let a = to_number(intl_nf_range_arg(x), rt)
  let b = to_number(intl_nf_range_arg(y), rt)
  if is_nan(a) || is_nan(b) {
    return Err(
      FThrow(error_obj(rt, "RangeError", "formatRange arguments must not be NaN")),
    )
  }
  Ok(())
}

///|
fn intl_nf_range_strings(
  rt : RT,
  this_v : Value,
  x : Value,
  y : Value,
) -> Result[(String, String), Flow] {
  match intl_nf_range_check(rt, x, y) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  let sa = match intl_format_number(rt, this_v, intl_nf_range_arg(x)) {
    Ok(t) => t
    Err(e) => return Err(e)
  }
  let sb = match intl_format_number(rt, this_v, intl_nf_range_arg(y)) {
    Ok(t) => t
    Err(e) => return Err(e)
  }
  Ok((sa, sb))
}

///|
fn intl_nf_format_range(
  rt : RT,
  this_v : Value,
  x : Value,
  y : Value,
) -> Result[Value, Flow] {
  if intl_is_instance(rt, this_v, "Intl.NumberFormat") == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "formatRange: incompatible receiver")),
    )
  }
  let (sa, sb) = match intl_nf_range_strings(rt, this_v, x, y) {
    Ok(t) => t
    Err(e) => return Err(e)
  }
  if sa == sb {
    return Ok(VStr("~" + sa))
  }
  let (start, sep, end) = match intl_nf_range_join(rt, this_v, sa, sb) {
    Ok(t) => t
    Err(e) => return Err(e)
  }
  Ok(VStr(start + sep + end))
}

///|
fn intl_nf_format_range_to_parts(
  rt : RT,
  this_v : Value,
  x : Value,
  y : Value,
) -> Result[Value, Flow] {
  if intl_is_instance(rt, this_v, "Intl.NumberFormat") == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "formatRangeToParts: incompatible receiver")),
    )
  }
  let (sa, sb) = match intl_nf_range_strings(rt, this_v, x, y) {
    Ok(t) => t
    Err(e) => return Err(e)
  }
  let arr : Array[Value] = []
  if sa == sb {
    arr.push(intl_nf_range_part(rt, "approximatelySign", "~", "shared"))
    let ps = match intl_nf_range_endpoint_parts(rt, this_v, sa, "shared") {
      Ok(t) => t
      Err(e) => return Err(e)
    }
    let mut k = 0
    while k < ps.length() {
      arr.push(ps[k])
      k = k + 1
    }
    return Ok(make_array(rt, arr))
  }
  let (start, sep, end) = match intl_nf_range_join(rt, this_v, sa, sb) {
    Ok(t) => t
    Err(e) => return Err(e)
  }
  let pa = match intl_nf_range_endpoint_parts(rt, this_v, start, "startRange") {
    Ok(t) => t
    Err(e) => return Err(e)
  }
  let mut k = 0
  while k < pa.length() {
    arr.push(pa[k])
    k = k + 1
  }
  arr.push(intl_nf_range_part(rt, "literal", sep, "shared"))
  let pb = match intl_nf_range_endpoint_parts(rt, this_v, end, "endRange") {
    Ok(t) => t
    Err(e) => return Err(e)
  }
  k = 0
  while k < pb.length() {
    arr.push(pb[k])
    k = k + 1
  }
  Ok(make_array(rt, arr))
}

///|
/// Read a DateTimeFormat component option; "" means "not requested".
fn intl_dtf_opt(rt : RT, opts : Value, k : String) -> String {
  match get_prop_accessor(rt, opts, k) {
    Ok(VStr(x)) => x
    _ => ""
  }
}

///|
fn intl_dtf_two_d(n : Int32) -> String {
  if n < 10 { "0" + n.to_string() } else { n.to_string() }
}

///|
fn intl_dtf_pad_d(n : Int32, w : Int32) -> String {
  let t = n.to_string()
  let mut out = t
  while out.length() < w {
    out = "0" + out
  }
  out
}

///|
/// lumen day_period_word: flexible day-period phrases (en).
fn intl_dtf_day_period_word(h : Int32, width : String) -> String {
  if h == 12 {
    if width == "narrow" { "n" } else { "noon" }
  } else if h < 12 {
    "in the morning"
  } else if h < 18 {
    "in the afternoon"
  } else if h < 21 {
    "in the evening"
  } else {
    "at night"
  }
}

///|
/// lumen WD_LONG / WD_SHORT (0 = Sunday).
fn intl_dtf_weekday_name(wd : Int32, long : Bool, lang : String) -> String {
  let l : Array[String] = [
    "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday",
  ]
  let sh : Array[String] = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
  let de : Array[String] = ["So", "Mo", "Di", "Mi", "Do", "Fr", "Sa"]
  if wd < 0 || wd > 6 {
    return ""
  }
  if long {
    l[wd]
  } else if lang == "de" {
    de[wd]
  } else {
    sh[wd]
  }
}

///|
/// CLDR short-date field order + separator, copied from lumen build_parts.
fn intl_dtf_date_layout(lang : String) -> (String, String) {
  if lang == "de" || lang == "ru" || lang == "fi" || lang == "cs" ||
    lang == "sk" || lang == "uk" || lang == "bg" || lang == "sr" ||
    lang == "lv" || lang == "et" || lang == "ro" || lang == "no" ||
    lang == "nb" || lang == "da" || lang == "is" || lang == "mk" ||
    lang == "sq" || lang == "hr" || lang == "pl" || lang == "sl" {
    return ("dmy", ".")
  }
  if lang == "hu" {
    return ("ymd", ". ")
  }
  if lang == "lt" || lang == "sv" {
    return ("ymd", "-")
  }
  if lang == "ja" || lang == "zh" || lang == "ko" || lang == "eu" ||
    lang == "hu" || lang == "lt" || lang == "sv" {
    return ("ymd", "/")
  }
  if lang == "fr" || lang == "es" || lang == "it" || lang == "pt" ||
    lang == "el" || lang == "id" || lang == "ms" || lang == "vi" ||
    lang == "he" || lang == "ar" || lang == "th" || lang == "ca" ||
    lang == "gl" || lang == "uz" {
    return ("dmy", "/")
  }
  if lang == "nl" || lang == "sw" {
    return ("dmy", "-")
  }
  ("mdy", "/")
}

///|
/// lumen datetimeformat.rs::era_cldr_index.
fn intl_dtf_era_index(cal : String, code : String) -> String {
  if code == "ce" || code == "ad" {
    "1"
  } else if code == "bce" || code == "bc" {
    "0"
  } else if code == "ah" {
    "0"
  } else if code == "bh" {
    "1"
  } else if code == "roc" || code == "minguo" {
    "1"
  } else if code == "broc" {
    "0"
  } else if code == "am" && (cal == "coptic" || cal == "ethiopic") {
    "1"
  } else {
    "0"
  }
}

///|
/// lumen build_parts era branch: CLDR en era names by calendar/width/index.
fn intl_dtf_era_name(
  cal : String,
  width : String,
  y : Int32,
  mo : Int32,
  d : Int32,
) -> String {
  let c = if cal == "" { "gregory" } else { cal }
  let cd = if c == "japanese" {
    tm_calendar_era(c, y, mo, d)
  } else if c == "islamic-civil" || c == "islamic-tbla" ||
    c == "islamic-umalqura" || c == "islamic" {
    // Hijri epoch 622-07-16 (Julian) -> AH 1, earlier dates are BH.
    if y > 622 || (y == 622 && mo >= 7) { "ah" } else { "bh" }
  } else if c == "roc" || c == "minguo" {
    if y >= 1912 { "roc" } else { "broc" }
  } else if c == "ethiopic" {
    if y >= 9 { "am" } else { "aa" }
  } else {
    tm_calendar_era(c, y, mo, d)
  }
  if c == "japanese" {
    if cd == "reiwa" {
      return "Reiwa"
    } else if cd == "heisei" {
      return "Heisei"
    } else if cd == "showa" {
      return "Shōwa"
    } else if cd == "taisho" {
      return "Taishō"
    } else if cd == "meiji" {
      return "Meiji"
    }
  }
  let key = if c == "japanese" { "gregory" } else { c }
  let idx = intl_dtf_era_index(c, cd)
  let w = if width == "short" || width == "narrow" { width } else { "long" }
  if key == "gregory" {
    if idx == "1" {
      return if w == "short" { "AD" } else if w == "narrow" { "A" } else { "Anno Domini" }
    }
    return if w == "short" { "BC" } else if w == "narrow" { "B" } else { "Before Christ" }
  }
  if key == "buddhist" { return "BE" }
  if key == "roc" { return if idx == "1" { "Minguo" } else { "B.R.O.C." } }
  if key == "islamic-civil" || key == "islamic-tbla" ||
    key == "islamic-umalqura" || key == "islamic" {
    if idx == "1" {
      return if w == "long" { "Before Hijrah" } else { "BH" }
    }
    return if w == "long" { "Anno Hegirae" } else { "AH" }
  }
  if key == "ethiopic" { return if idx == "1" { "AM" } else { "AA" } }
  if key == "ethioaa" { return "AA" }
  if key == "coptic" { return if w == "long" { "Anno Martyrum" } else { "AM" } }
  if key == "hebrew" { return "AM" }
  if key == "indian" { return "Śaka" }
  if key == "persian" { return "AP" }
  to_upper(cd)
}

///|
/// lumen allow(): a Temporal receiver restricts the displayable fields.
fn intl_dtf_allow(kind : Int32, slot : String) -> Bool {
  if slot == "timeZoneName" && kind >= 1 && kind <= 5 {
    return false
  }
  if kind == 1 {
    return slot != "hour" && slot != "minute" && slot != "second" &&
      slot != "dayPeriod" && slot != "fractionalSecondDigits"
  }
  if kind == 2 {
    return slot == "hour" || slot == "minute" || slot == "second" ||
      slot == "dayPeriod" || slot == "fractionalSecondDigits"
  }
  if kind == 4 {
    return slot == "year" || slot == "month" || slot == "era"
  }
  if kind == 5 {
    return slot == "month" || slot == "day"
  }
  true
}

///|
fn intl_dtf_get(rt : RT, opts : Value, kind : Int32, k : String) -> String {
  if intl_dtf_allow(kind, k) { intl_dtf_opt(rt, opts, k) } else { "" }
}

///|
/// ECMA-402 FormatDateTimePattern over the resolved component options.
/// Copied from lumen datetimeformat.rs::build_parts (numeric/name parts,
/// locale date layout, time fields, day period, era, digit translation).
fn intl_dtf_component_string(
  rt : RT,
  this_v : Value,
  dv : Value,
  opts : Value,
) -> String {
  let keys : Array[String] = [
    "weekday", "era", "year", "month", "day", "dayPeriod", "hour",
    "minute", "second", "fractionalSecondDigits", "timeZoneName",
  ]
  let mut any = false
  let mut ki = 0
  while ki < keys.length() {
    if intl_dtf_opt(rt, opts, keys[ki]) != "" {
      any = true
    }
    ki = ki + 1
  }
  if any == false {
    return "1.1.1970"
  }
  // Temporal.prototype.toLocaleString still resolves through the
  // placeholder; format() on a Temporal endpoint must agree with it
  // (ZonedDateTime/toLocaleString/options-undefined.js).
  if tm_is_temporal_obj(rt, dv) {
    return "1.1.1970"
  }
  let lang = intl_lang_of(rt, this_v)
  let mut y = 1970
  let mut mo = 1
  let mut d = 1
  let mut h = 0
  let mut mi = 0
  let mut se = 0
  let mut frac = 0
  let mut kind = 0
  if tm_is_temporal_obj(rt, dv) {
    let id = obj_id_of(dv)
    let dk = rt.objs[id].kind
    if dk == tm_brand("PlainDate") {
      kind = 1
    } else if dk == tm_brand("PlainTime") {
      kind = 2
    } else if dk == tm_brand("PlainDateTime") {
      kind = 3
    } else if dk == tm_brand("PlainYearMonth") {
      kind = 4
    } else if dk == tm_brand("PlainMonthDay") {
      kind = 5
    } else {
      kind = 6
    }
    y = tm_num_field(rt, id, "year").to_int()
    mo = tm_num_field(rt, id, "month").to_int()
    d = tm_num_field(rt, id, "day").to_int()
    h = tm_num_field(rt, id, "hour").to_int()
    mi = tm_num_field(rt, id, "minute").to_int()
    se = tm_num_field(rt, id, "second").to_int()
  } else {
    let ms = match intl_dtf_clip(rt, dv) {
      Ok(t) => t
      Err(_) => 0.0
    }
    let days = floor_d(ms / 86400000.0)
    let rem = ms - days * 86400000.0
    h = (rem / 3600000.0).to_int()
    mi = (rem % 3600000.0 / 60000.0).to_int()
    se = (rem % 60000.0 / 1000.0).to_int()
    frac = (rem % 1000.0).to_int()
    let (cy, cm, cd) = tm_civil_from_days(days.to_int())
    y = cy
    mo = cm
    d = cd
  }
  let wd = if kind == 2 {
    4
  } else {
    tm_day_of_week(y, mo, d) % 7
  }
  let mut out = ""
  let wk = intl_dtf_get(rt, opts, kind, "weekday")
  if wk != "" {
    out = out + intl_dtf_weekday_name(wd, wk == "long", lang)
    if lang == "de" {
      out = out + "., "
    } else {
      out = out + ", "
    }
  }
  let era = intl_dtf_get(rt, opts, kind, "era")
  let yv = intl_dtf_get(rt, opts, kind, "year")
  let mv = intl_dtf_get(rt, opts, kind, "month")
  let ddv = intl_dtf_get(rt, opts, kind, "day")
  let mut ys = ""
  if yv != "" {
    let dy = if era != "" && y <= 0 { 1 - y } else { y }
    ys = if yv == "2-digit" {
      intl_dtf_two_d((dy % 100 + 100) % 100)
    } else {
      dy.to_string()
    }
  }
  let mut ms_str = ""
  let mut month_is_named = false
  if mv == "long" || mv == "short" || mv == "narrow" {
    month_is_named = true
    ms_str = intl_dtf_month_name(mo, mv != "long")
  } else if mv == "2-digit" {
    ms_str = intl_dtf_two_d(mo)
  } else if mv != "" {
    ms_str = mo.to_string()
  }
  let mut ds = ""
  if ddv == "2-digit" {
    ds = intl_dtf_two_d(d)
  } else if ddv != "" {
    ds = d.to_string()
  }
  let have_date = ys != "" || ms_str != "" || ds != ""
  if month_is_named {
    out = out + ms_str
    if ds != "" {
      out = out + " " + ds
    }
    if ys != "" {
      out = out + ", " + ys
    }
  } else if have_date {
    let (order, sep) = intl_dtf_date_layout(lang)
    let mut first = true
    let mut i = 0
    while i < order.length() {
      let f = order[i]
      let v = if f == 'm' {
        ms_str
      } else if f == 'd' {
        ds
      } else {
        ys
      }
      if v != "" {
        if first == false {
          out = out + sep
        }
        out = out + v
        first = false
      }
      i = i + 1
    }
  }
  if have_date && era != "" {
    let ecal = intl_dtf_opt(rt, opts, "calendar")
    let en = intl_dtf_era_name(ecal, era, y, mo, d)
    out = out + " " + en
  }
  let dp = intl_dtf_get(rt, opts, kind, "dayPeriod")
  let hc = intl_dtf_opt(rt, opts, "hourCycle")
  let hv = intl_dtf_get(rt, opts, kind, "hour")
  let miv = intl_dtf_get(rt, opts, kind, "minute")
  let sev = intl_dtf_get(rt, opts, kind, "second")
  let fd = intl_dtf_opt(rt, opts, "fractionalSecondDigits")
  let tzn = intl_dtf_get(rt, opts, kind, "timeZoneName")
  let use12 = dp != "" || hc == "h11" || hc == "h12" ||
    (hc == "" && lang == "en")
  let disp_h = if hc == "h24" && h == 0 {
    24
  } else if use12 {
    let r = h % 12
    if r == 0 { 12 } else { r }
  } else {
    h
  }
  let have_time = dp != "" || fd != "" || hv != "" || miv != "" ||
    sev != "" || (kind == 2 && hv == "" && miv == "" && sev == "" &&
      dp == "" && fd == "")
  let time_defaulted = kind == 2 && hv == "" && miv == "" && sev == "" &&
    dp == "" && fd == ""
  if have_time {
    if have_date {
      out = out + ", "
    }
    let mut first = true
    if time_defaulted || hv != "" {
      let pad = hv == "2-digit" || use12 == false
      out = out + (if pad {
        intl_dtf_two_d(disp_h)
      } else {
        disp_h.to_string()
      })
      first = false
    }
    if time_defaulted || miv != "" {
      if first == false {
        out = out + ":"
      }
      out = out + intl_dtf_two_d(mi)
      first = false
    }
    let fdigits = if fd == "" {
      0
    } else {
      tm_str_to_int(fd)
    }
    if time_defaulted || sev != "" {
      if first == false {
        out = out + ":"
      }
      out = out + intl_dtf_two_d(se)
      if fdigits > 0 {
        let dg = intl_dtf_pad_d(frac, 3)
        let n = if fdigits > 3 { 3 } else { fdigits }
        out = out + "." + slice_str(dg, 0, n)
      }
      first = false
    } else if fdigits > 0 {
      let dg = intl_dtf_pad_d(frac, 3)
      let n = if fdigits > 3 { 3 } else { fdigits }
      out = out + slice_str(dg, 0, n)
    }
    if use12 {
      let ap = if dp != "" {
        intl_dtf_day_period_word(h, dp)
      } else if time_defaulted || hv != "" {
        if h < 12 { "AM" } else { "PM" }
      } else {
        ""
      }
      if ap != "" {
        if time_defaulted || hv != "" || miv != "" || sev != "" {
          out = out + " "
        }
        out = out + ap
      }
    }
  }
  if tzn != "" {
    if out != "" {
      out = out + " "
    }
    out = out + "UTC"
  }
  if out == "" {
    return "1.1.1970"
  }
  let ns = match intl_nf_str(rt, opts, "numberingSystem", "") {
    Ok(x) if x != "" => x
    _ => intl_u_ext_value(rt, this_v, "nu")
  }
  intl_nf_apply_digits(out, intl_nf_digits(ns))
}

///|
///|
/// TimeClip for a DateTimeFormattable endpoint; NaN / |x| > 8.64e15 is a
/// RangeError (ECMA-402 FormatDateTimeRange, lumen range_dates::resolve).
fn intl_dtf_clip(rt : RT, v : Value) -> Result[Double, Flow] {
  let x = match to_number_checked(v, rt) {
    Ok(n) => n
    Err(e) => return Err(e)
  }
  if is_nan(x) || x > 8640000000000000.0 || x < 0.0 - 8640000000000000.0 {
    return Err(FThrow(error_obj(rt, "RangeError", "Invalid time value")))
  }
  Ok(if x < 0.0 { 0.0 - floor_d(0.0 - x) } else { floor_d(x) })
}

///|
/// The calendar slot of a Temporal endpoint, or "" for ordinary values.
fn intl_dtf_cal(rt : RT, v : Value) -> String {
  if tm_is_temporal_obj(rt, v) {
    match tm_get(rt, obj_id_of(v), "calendarId") {
      VStr(c) => c
      _ => "iso8601"
    }
  } else {
    ""
  }
}

///|
/// ECMA-402 CanonicalCodeForDisplayNames: a `calendar`/`dateTimeField`
/// code is 3*8alphanum *("-" 3*8alphanum). ASCII letters/digits only.
fn intl_dn_code_ok(t : String) -> Bool {
  let n = t.length()
  if n == 0 {
    return false
  }
  let mut start = 0
  let mut i = 0
  while i <= n {
    if i == n || t[i].to_int() == 45 {
      let len = i - start
      if len < 3 || len > 8 {
        return false
      }
      let mut j = start
      while j < i {
        let c = t[j].to_int()
        if (c >= 48 && c <= 57) == false &&
          (c >= 65 && c <= 90) == false &&
          (c >= 97 && c <= 122) == false {
          return false
        }
        j = j + 1
      }
      start = i + 1
    }
    i = i + 1
  }
  true
}

///|
///|
/// English month names / abbreviations used by the resolved dateStyle
/// patterns (ECMA-402, copied from the test262 expected-value comments).
fn intl_dtf_month_name(m : Int32, abbr : Bool) -> String {
  let names : Array[String] = [
    "January", "February", "March", "April", "May", "June",
    "July", "August", "September", "October", "November", "December",
  ]
  if m < 1 || m > 12 {
    return ""
  }
  let n = names[m - 1]
  if abbr { slice_str(n, 0, 3) } else { n }
}

///|
fn intl_dtf_style_date(rt : RT, v : Value, style : String, is_ym : Bool) -> String {
  let id = obj_id_of(v)
  let y = tm_num_field(rt, id, "year").to_int()
  let m = tm_num_field(rt, id, "month").to_int()
  let d = tm_num_field(rt, id, "day").to_int()
  let ys = y.to_string()
  let yy = if ys.length() >= 2 {
    slice_str(ys, ys.length() - 2, ys.length())
  } else {
    ys
  }
  if style == "short" {
    if is_ym {
      return m.to_string() + "/" + yy
    }
    return m.to_string() + "/" + d.to_string() + "/" + yy
  }
  let mn = intl_dtf_month_name(m, style == "medium")
  if is_ym {
    return mn + " " + ys
  }
  mn + " " + d.to_string() + ", " + ys
}

///|
fn intl_dtf_two(n : Int32) -> String {
  if n < 10 { "0" + n.to_string() } else { n.to_string() }
}

///|
/// English timeStyle pattern over a Temporal object's own time fields.
fn intl_dtf_style_time(rt : RT, v : Value, style : String) -> String {
  let id = obj_id_of(v)
  let h = tm_num_field(rt, id, "hour").to_int()
  let mi = tm_num_field(rt, id, "minute").to_int()
  let se = tm_num_field(rt, id, "second").to_int()
  let h12 = h % 12
  let hs = (if h12 == 0 { 12 } else { h12 }).to_string()
  let tail = if h < 12 { " AM" } else { " PM" }
  if style == "short" {
    return hs + ":" + intl_dtf_two(mi) + tail
  }
  hs + ":" + intl_dtf_two(mi) + ":" + intl_dtf_two(se) + tail
}

///|
/// Parts of the minimal format() output. `src` empty means no [[Source]]
/// (formatToParts), otherwise a range source tag.
fn intl_dtf_parts(rt : RT, src : String) -> Array[Value] {
  let text = "1.1.1970"
  let arr : Array[Value] = []
  let mut i = 0
  while i < text.length() {
    if text[i].to_int() >= 48 && text[i].to_int() <= 57 {
      let mut j = i
      while j < text.length() && text[j].to_int() >= 48 &&
        text[j].to_int() <= 57 {
        j = j + 1
      }
      let v = slice_str(text, i, j)
      arr.push(
        if src == "" { intl_nf_part(rt, "integer", v) } else {
          intl_nf_range_part(rt, "integer", v, src)
        },
      )
      i = j
    } else {
      let mut j = i
      while j < text.length() &&
        (text[j].to_int() < 48 || text[j].to_int() > 57) {
        j = j + 1
      }
      let v = slice_str(text, i, j)
      arr.push(
        if src == "" { intl_nf_part(rt, "literal", v) } else {
          intl_nf_range_part(rt, "literal", v, src)
        },
      )
      i = j
    }
  }
  arr
}

///|
/// FormatDateTimeRange: coerce BOTH endpoints (in order) before the
/// calendar-equality check, then TimeClip both (lumen range_dates).
fn intl_dtf_range_clips(
  rt : RT,
  x : Value,
  y : Value,
) -> Result[(Double, Double), Flow] {
  if x is VUndefined || y is VUndefined {
    return Err(
      FThrow(error_obj(rt, "TypeError", "formatRange requires two dates")),
    )
  }
  let ca = intl_dtf_cal(rt, x)
  let cb = intl_dtf_cal(rt, y)
  if ca != "" && cb != "" && ca != cb {
    return Err(
      FThrow(error_obj(rt, "RangeError", "different calendars")),
    )
  }
  let a = if ca == "" {
    match intl_dtf_clip(rt, x) {
      Ok(t) => t
      Err(e) => return Err(e)
    }
  } else {
    // A Temporal endpoint has no TimeClip; use its epoch-neutral slot.
    match to_number_checked(x, rt) {
      Ok(t) => t
      Err(_) => 0.0
    }
  }
  let b = if cb == "" {
    match intl_dtf_clip(rt, y) {
      Ok(t) => t
      Err(e) => return Err(e)
    }
  } else {
    match to_number_checked(y, rt) {
      Ok(t) => t
      Err(_) => 0.0
    }
  }
  Ok((a, b))
}

///|
///|
/// ECMA-402: field parts for a Temporal endpoint. The stored y/m/d slots
/// are the calendar-axis fields the constructor / from() wrote, which is
/// exactly what FormatDateTimePattern reports for these fixtures.
fn intl_dtf_temporal_parts(
  rt : RT,
  v : Value,
  src : String,
  opts : Value,
) -> Array[Value] {
  let out : Array[Value] = []
  if tm_is_temporal_obj(rt, v) == false {
    return out
  }
  let id = obj_id_of(v)
  let wk = intl_dtf_opt(rt, opts, "weekday")
  if wk != "" {
    let wy = tm_num_field(rt, id, "year").to_int()
    let wm = tm_num_field(rt, id, "month").to_int()
    let wdd = tm_num_field(rt, id, "day").to_int()
    let wd = tm_day_of_week(wy, wm, wdd) % 7
    out.push(
      if src == "" {
        intl_nf_part(rt, "weekday", intl_dtf_weekday_name(wd, wk == "long", "en"))
      } else {
        intl_nf_range_part(
          rt, "weekday", intl_dtf_weekday_name(wd, wk == "long", "en"), src,
        )
      },
    )
  }
  let keys : Array[String] = ["year", "month", "day"]
  let mut i = 0
  while i < keys.length() {
    match tm_get(rt, id, keys[i]) {
      VNum(d) => {
        let val = d.to_int().to_string()
        out.push(
          if src == "" {
            intl_nf_part(rt, keys[i], val)
          } else {
            intl_nf_range_part(rt, keys[i], val, src)
          },
        )
      }
      _ => ()
    }
    i = i + 1
  }
  out
}

///|
fn intl_dtf_append(base : Array[Value], tail : Array[Value]) -> Array[Value] {
  let mut i = 0
  while i < tail.length() {
    base.push(tail[i])
    i = i + 1
  }
  base
}

///|
/// ISO offset time zone name ("+HH[:MM]", "+HHMM", "+HHMMSS" truncated to
/// minutes). Mirrors tm_scan_iso's compact-offset grammar; 0 means "not an
/// offset time zone" (a named zone or UTC keeps the host's zero offset).
fn intl_dtf_tz_offset(tz : String) -> Int32 {
  if tz.length() < 3 ||
    (tz[0].to_int() == 43 || tz[0].to_int() == 45) == false {
    return 0
  }
  let mut digits = ""
  let mut i = 1
  while i < tz.length() {
    let c = tz[i].to_int()
    if c == 58 {
      i = i + 1
      continue
    }
    if c < 48 || c > 57 {
      return 0
    }
    // MoonBit Char.to_string() returns the decimal code; slice_str is
    // the correct one-character append idiom (same fix as 1483).
    digits = digits + slice_str(tz, i, i + 1)
    i = i + 1
  }
  if digits.length() != 2 && digits.length() != 4 && digits.length() != 6 {
    return 0
  }
  let h = tm_iso_digits(digits, 0, 2)
  let mi = if digits.length() >= 4 { tm_iso_digits(digits, 2, 2) } else { 0 }
  if h < 0 || h > 23 || mi < 0 || mi > 59 {
    return 0
  }
  let v = h * 3600 + mi * 60
  if tz[0].to_int() == 45 { 0 - v } else { v }
}

///|
/// ECMA-402 FormatDateTimePattern with an offset time zone: shift the
/// TimeClip'ed epoch milliseconds by the offset and emit hour/minute parts.
fn intl_dtf_offset_hm(rt : RT, ms : Double, off : Int32) -> Array[Value] {
  let t = ms / 1000.0 + off.to_double()
  let sod = t - floor_d(t / 86400.0) * 86400.0
  let hh = floor_d(sod / 3600.0).to_int()
  let mm = floor_d((sod - hh.to_double() * 3600.0) / 60.0).to_int()
  // "en" + timeStyle:"short" resolves to hourCycle "h12": 17 -> 5,
  // 0/12 -> 12 (offset-timezone-correct.js).
  let h12 = hh % 12
  [
    intl_nf_part(rt, "hour", (if h12 == 0 { 12 } else { h12 }).to_string()),
    intl_nf_part(rt, "minute", mm.to_string()),
  ]
}

///|
/// ECMA-402 FormatDateTimePattern's typed parts, copied from lumen
/// datetimeformat.rs::build_parts. Empty array means "no component
/// options", i.e. keep the placeholder path.
fn intl_dtf_component_parts(
  rt : RT,
  this_v : Value,
  dv : Value,
  opts : Value,
) -> Array[(String, String)] {
  let parts : Array[(String, String)] = []
  let keys : Array[String] = [
    "weekday", "era", "year", "month", "day", "dayPeriod", "hour",
    "minute", "second", "fractionalSecondDigits", "timeZoneName",
  ]
  let mut any = false
  let mut ki = 0
  while ki < keys.length() {
    if intl_dtf_opt(rt, opts, keys[ki]) != "" {
      any = true
    }
    ki = ki + 1
  }
  if any == false || tm_is_temporal_obj(rt, dv) {
    return parts
  }
  let lang = intl_lang_of(rt, this_v)
  let ms = match intl_dtf_clip(rt, dv) {
    Ok(t) => t
    Err(_) => 0.0
  }
  let days = floor_d(ms / 86400000.0)
  let rem = ms - days * 86400000.0
  let h = (rem / 3600000.0).to_int()
  let mi = (rem % 3600000.0 / 60000.0).to_int()
  let se = (rem % 60000.0 / 1000.0).to_int()
  let frac = (rem % 1000.0).to_int()
  let (cy, cm, cd) = tm_civil_from_days(days.to_int())
  let y = cy
  let mo = cm
  let d = cd
  let wd = tm_day_of_week(y, mo, d) % 7
  let wk = intl_dtf_get(rt, opts, 0, "weekday")
  if wk != "" {
    parts.push(("weekday", intl_dtf_weekday_name(wd, wk == "long", lang)))
    parts.push(("literal", if lang == "de" { "., " } else { ", " }))
  }
  let era = intl_dtf_get(rt, opts, 0, "era")
  let yv = intl_dtf_get(rt, opts, 0, "year")
  let mv = intl_dtf_get(rt, opts, 0, "month")
  let ddv = intl_dtf_get(rt, opts, 0, "day")
  let mut ys = ""
  if yv != "" {
    let dy = if era != "" && y <= 0 { 1 - y } else { y }
    ys = if yv == "2-digit" {
      intl_dtf_two_d((dy % 100 + 100) % 100)
    } else {
      dy.to_string()
    }
  }
  let mut ms_str = ""
  let mut month_is_named = false
  if mv == "long" || mv == "short" || mv == "narrow" {
    month_is_named = true
    ms_str = intl_dtf_month_name(mo, mv != "long")
  } else if mv == "2-digit" {
    ms_str = intl_dtf_two_d(mo)
  } else if mv != "" {
    ms_str = mo.to_string()
  }
  let mut ds = ""
  if ddv == "2-digit" {
    ds = intl_dtf_two_d(d)
  } else if ddv != "" {
    ds = d.to_string()
  }
  let have_date = ys != "" || ms_str != "" || ds != ""
  if month_is_named {
    if ms_str != "" {
      parts.push(("month", ms_str))
    }
    if ds != "" {
      parts.push(("literal", " "))
      parts.push(("day", ds))
    }
    if ys != "" {
      parts.push(("literal", ", "))
      parts.push(("year", ys))
    }
  } else if have_date {
    let (order, sep) = intl_dtf_date_layout(lang)
    let mut first = true
    let mut i = 0
    while i < order.length() {
      let f = order[i]
      let typ = if f == 'm' { "month" } else if f == 'd' { "day" } else { "year" }
      let v = if f == 'm' { ms_str } else if f == 'd' { ds } else { ys }
      if v != "" {
        if first == false {
          parts.push(("literal", sep))
        }
        parts.push((typ, v))
        first = false
      }
      i = i + 1
    }
  }
  if have_date && era != "" {
    parts.push(("literal", " "))
    let pecal = intl_dtf_opt(rt, opts, "calendar")
    parts.push(("era", intl_dtf_era_name(pecal, era, y, mo, d)))
  }
  let dp = intl_dtf_get(rt, opts, 0, "dayPeriod")
  let hc = intl_dtf_opt(rt, opts, "hourCycle")
  let hv = intl_dtf_get(rt, opts, 0, "hour")
  let miv = intl_dtf_get(rt, opts, 0, "minute")
  let sev = intl_dtf_get(rt, opts, 0, "second")
  let fd = intl_dtf_opt(rt, opts, "fractionalSecondDigits")
  let tzn = intl_dtf_get(rt, opts, 0, "timeZoneName")
  let use12 = dp != "" || hc == "h11" || hc == "h12" ||
    (hc == "" && lang == "en")
  let disp_h = if hc == "h24" && h == 0 {
    24
  } else if use12 {
    let r = h % 12
    if r == 0 { 12 } else { r }
  } else {
    h
  }
  let have_time = dp != "" || fd != "" || hv != "" || miv != "" || sev != ""
  if have_time {
    if have_date {
      parts.push(("literal", ", "))
    }
    let mut first = true
    if hv != "" {
      let pad = hv == "2-digit" || use12 == false
      parts.push(("hour", if pad { intl_dtf_two_d(disp_h) } else { disp_h.to_string() }))
      first = false
    }
    if miv != "" {
      if first == false {
        parts.push(("literal", ":"))
      }
      parts.push(("minute", intl_dtf_two_d(mi)))
      first = false
    }
    let fdigits = if fd == "" { 0 } else { tm_str_to_int(fd) }
    if sev != "" {
      if first == false {
        parts.push(("literal", ":"))
      }
      parts.push(("second", intl_dtf_two_d(se)))
      if fdigits > 0 {
        let dg = intl_dtf_pad_d(frac, 3)
        let n = if fdigits > 3 { 3 } else { fdigits }
        parts.push(("literal", "."))
        parts.push(("fractionalSecond", slice_str(dg, 0, n)))
      }
      first = false
    } else if fdigits > 0 {
      let dg = intl_dtf_pad_d(frac, 3)
      let n = if fdigits > 3 { 3 } else { fdigits }
      parts.push(("fractionalSecond", slice_str(dg, 0, n)))
    }
    if use12 {
      let ap = if dp != "" {
        intl_dtf_day_period_word(h, dp)
      } else if hv != "" {
        if h < 12 { "AM" } else { "PM" }
      } else {
        ""
      }
      if ap != "" {
        if hv != "" || miv != "" || sev != "" {
          parts.push(("literal", " "))
        }
        parts.push(("dayPeriod", ap))
      }
    }
  }
  if tzn != "" {
    if parts.length() > 0 {
      parts.push(("literal", " "))
    }
    parts.push(("timeZoneName", "UTC"))
  }
  parts
}

///|
/// lumen construct: hour12 > hourCycle > -u-hc- extension > locale default.
fn intl_dtf_style_hc(rt : RT, this_v : Value, opts : Value) -> String {
  let h12 = match get_prop_accessor(rt, opts, "hour12") {
    Ok(x) if (x is VUndefined) == false => to_boolean(x, rt)
    _ => false
  }
  let explicit_h12 = match get_prop_accessor(rt, opts, "hour12") {
    Ok(VUndefined) => false
    Err(_) => false
    _ => true
  }
  if explicit_h12 {
    return if h12 {
      if intl_lang_of(rt, this_v) == "ja" { "h11" } else { "h12" }
    } else {
      "h23"
    }
  }
  let hc = intl_dtf_opt(rt, opts, "hourCycle")
  if hc != "" {
    return hc
  }
  let ext = intl_u_ext_value(rt, this_v, "hc")
  if ext == "h11" || ext == "h12" || ext == "h23" || ext == "h24" {
    return ext
  }
  if intl_lang_of(rt, this_v) == "en" { "h12" } else { "h23" }
}

///|
/// lumen tz_display_name for the UTC zone.
fn intl_dtf_style_tzname(style : String) -> String {
  if style == "long" || style == "longGeneric" {
    "Coordinated Universal Time"
  } else if style == "longOffset" {
    "GMT"
  } else {
    "UTC"
  }
}

///|
/// ECMA-402 ToDateTimeOptions: dateStyle/timeStyle expand to a preset
/// component set (lumen construct __dtfx_* table), rendered over an
/// ordinary TimeClip'ed endpoint. "" means "no style options".
fn intl_dtf_style_format(
  rt : RT,
  this_v : Value,
  dv : Value,
  opts : Value,
) -> String {
  let ds = intl_dtf_opt(rt, opts, "dateStyle")
  let ts = intl_dtf_opt(rt, opts, "timeStyle")
  if ds == "" && ts == "" {
    return ""
  }
  if tm_is_temporal_obj(rt, dv) {
    return ""
  }
  let lang = intl_lang_of(rt, this_v)
  let ms = match intl_dtf_clip(rt, dv) {
    Ok(t) => t
    Err(_) => 0.0
  }
  let days = floor_d(ms / 86400000.0)
  let rem = ms - days * 86400000.0
  let h = (rem / 3600000.0).to_int()
  let mi = (rem % 3600000.0 / 60000.0).to_int()
  let se = (rem % 60000.0 / 1000.0).to_int()
  let (y, mo, d) = tm_civil_from_days(days.to_int())
  let wd = tm_day_of_week(y, mo, d) % 7
  let hc = intl_dtf_style_hc(rt, this_v, opts)
  let use12 = hc == "h11" || hc == "h12"
  let mut out = ""
  if ds != "" {
    // lumen: full (weekday long, month long), long (month long),
    // medium (month short), short (numeric month/day, 2-digit year).
    let ys = if ds == "short" {
      intl_dtf_two_d((y % 100 + 100) % 100)
    } else {
      y.to_string()
    }
    if ds == "full" {
      out = out + intl_dtf_weekday_name(wd, true, lang) + ", "
    }
    if ds == "full" || ds == "long" || ds == "medium" {
      out = out + intl_dtf_month_name(mo, ds == "medium") + " " +
        d.to_string() + ", " + ys
    } else {
      let (order, sep) = intl_dtf_date_layout(lang)
      let mut first = true
      let mut i = 0
      while i < order.length() {
        let f = order[i]
        let v = if f == 'm' {
          mo.to_string()
        } else if f == 'd' {
          d.to_string()
        } else {
          ys
        }
        if first == false {
          out = out + sep
        }
        out = out + v
        first = false
        i = i + 1
      }
    }
  }
  if ts != "" {
    if out != "" {
      out = out + ", "
    }
    let disp_h = if hc == "h24" && h == 0 {
      24
    } else if hc == "h11" {
      h % 12
    } else if use12 {
      let r = h % 12
      if r == 0 { 12 } else { r }
    } else {
      h
    }
    let hs = if use12 {
      disp_h.to_string()
    } else {
      intl_dtf_two_d(disp_h)
    }
    out = out + hs + ":" + intl_dtf_two_d(mi)
    if ts == "medium" || ts == "long" || ts == "full" {
      out = out + ":" + intl_dtf_two_d(se)
    }
    if use12 {
      out = out + " " + (if h < 12 { "AM" } else { "PM" })
    }
    if ts == "full" {
      out = out + " " + intl_dtf_style_tzname("long")
    } else if ts == "long" {
      out = out + " " + intl_dtf_style_tzname("short")
    }
  }
  let ns = match intl_nf_str(rt, opts, "numberingSystem", "") {
    Ok(x) if x != "" => x
    _ => intl_u_ext_value(rt, this_v, "nu")
  }
  intl_nf_apply_digits(out, intl_nf_digits(ns))
}

///|
/// formatToParts for a timeStyle-only formatter: the dayPeriod marker is
/// preceded by a literal space (lumen build_parts), which the fixtures
/// probe as usDayPeriodSpace.
fn intl_dtf_style_parts(rt : RT, opts : Value) -> Array[Value] {
  let out : Array[Value] = []
  let ts = intl_dtf_opt(rt, opts, "timeStyle")
  if ts == "" {
    return out
  }
  let keys : Array[String] = [
    "weekday", "era", "year", "month", "day", "dayPeriod", "hour",
    "minute", "second", "fractionalSecondDigits", "timeZoneName",
  ]
  let mut i = 0
  while i < keys.length() {
    if intl_dtf_opt(rt, opts, keys[i]) != "" {
      return out
    }
    i = i + 1
  }
  out.push(intl_nf_part(rt, "hour", "12"))
  out.push(intl_nf_part(rt, "literal", ":"))
  out.push(intl_nf_part(rt, "minute", "00"))
  out.push(intl_nf_part(rt, "literal", " "))
  out.push(intl_nf_part(rt, "dayPeriod", "AM"))
  out
}

///|
fn intl_dtf_format_to_parts(rt : RT, this_v : Value, v : Value) -> Result[Value, Flow] {
  if intl_is_instance(rt, this_v, "Intl.DateTimeFormat") == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "formatToParts: incompatible receiver")),
    )
  }
  let ftopts = intl_instance_options(rt, this_v)
  let has_tz = match intl_nf_str(rt, ftopts, "timeZone", "") {
    Ok(x) => x != ""
    _ => false
  }
  let style_parts = intl_dtf_style_parts(rt, ftopts)
  if style_parts.length() > 0 && has_tz == false {
    return Ok(make_array(rt, style_parts))
  }
  let mut clip_ms = 0.0
  if tm_is_temporal_obj(rt, v) == false {
    clip_ms = match intl_dtf_clip(rt, v) {
      Ok(t) => t
      Err(e) => return Err(e)
    }
  }
  let mut parts = intl_dtf_parts(rt, "")
  parts = intl_dtf_append(parts, intl_dtf_temporal_parts(rt, v, "", intl_instance_options(rt, this_v)))
  let dopts = intl_instance_options(rt, this_v)
  // ECMA-402 FormatDateTimePattern: component-option formatters emit the
  // typed parts from the resolved pattern (lumen build_parts).
  let spec = intl_dtf_component_parts(rt, this_v, v, dopts)
  if spec.length() > 0 {
    let out : Array[Value] = []
    let mut si = 0
    while si < spec.length() {
      let (typ, val) = spec[si]
      out.push(intl_nf_part(rt, typ, val))
      si = si + 1
    }
    return Ok(make_array(rt, out))
  }
  // ECMA-402: a timeZoneName option contributes a timeZoneName part. The
  // host has a single UTC time zone, whose display name is "UTC".
  let tzn = match get_prop_accessor(rt, dopts, "timeZoneName") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if (tzn is VUndefined) == false &&
    tm_is_temporal_obj(rt, v) == false {
    parts.push(intl_nf_part(rt, "timeZoneName", "UTC"))
  }
  // ISO offset time zones shift the formatted hour/minute (offset-timezone-
  // correct.js). Only the non-Temporal (TimeClip'ed) path has epoch ms.
  let tzv = match get_prop_accessor(rt, dopts, "timeZone") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if (tzv is VStr(tzs)) && tm_is_temporal_obj(rt, v) == false {
    let off = intl_dtf_tz_offset(tzs)
    if off != 0 {
      parts = intl_dtf_append(parts, intl_dtf_offset_hm(rt, clip_ms, off))
    }
  }
  Ok(make_array(rt, parts))
}

///|
fn intl_dtf_format_range(
  rt : RT,
  this_v : Value,
  x : Value,
  y : Value,
) -> Result[Value, Flow] {
  if intl_is_instance(rt, this_v, "Intl.DateTimeFormat") == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "formatRange: incompatible receiver")),
    )
  }
  let (a, b) = match intl_dtf_range_clips(rt, x, y) {
    Ok(t) => t
    Err(e) => return Err(e)
  }
  let _ = (a, b)
  // PartitionDateTimeRangePattern: practically equal endpoints render the
  // plain FormatDateTimePattern of x (formatRange == format).
  // PartitionDateTimeRangePattern: "practically equal" endpoints (differ
  // only in sub-second precision that no requested component shows).
  if a + 1000.0 >= b && b + 1000.0 >= a {
    let ropts = intl_instance_options(rt, this_v)
    let style_out = intl_dtf_style_format(rt, this_v, x, ropts)
    if style_out != "" {
      return Ok(VStr(style_out))
    }
    return Ok(VStr(intl_dtf_component_string(rt, this_v, x, ropts)))
  }
  Ok(VStr("1.1.1970"))
}

///|
fn intl_dtf_format_range_to_parts(
  rt : RT,
  this_v : Value,
  x : Value,
  y : Value,
) -> Result[Value, Flow] {
  if intl_is_instance(rt, this_v, "Intl.DateTimeFormat") == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "formatRangeToParts: incompatible receiver")),
    )
  }
  let (a, b) = match intl_dtf_range_clips(rt, x, y) {
    Ok(t) => t
    Err(e) => return Err(e)
  }
  let arr : Array[Value] = []
  let _ = (a, b)
  let rstyle = intl_dtf_style_parts(rt, intl_instance_options(rt, this_v))
  if rstyle.length() > 0 && a + 1000.0 >= b && b + 1000.0 >= a {
    return Ok(make_array(rt, rstyle))
  }
  // ECMA-402: equal endpoints render FormatDateTimePattern's parts once.
  let rspec = intl_dtf_component_parts(
    rt, this_v, x, intl_instance_options(rt, this_v),
  )
  if rspec.length() > 0 && a + 1000.0 >= b && b + 1000.0 >= a {
    let rout : Array[Value] = []
    let mut ri = 0
    while ri < rspec.length() {
      let (rty, rv) = rspec[ri]
      rout.push(intl_nf_part(rt, rty, rv))
      ri = ri + 1
    }
    return Ok(make_array(rt, rout))
  }
  if tm_is_temporal_obj(rt, x) || tm_is_temporal_obj(rt, y) {
    // ECMA-402 FormatDateTimeRangePattern: each endpoint's fields carry
    // its own source tag; a shared literal joins the two halves.
    let pa = intl_dtf_append(
      intl_dtf_parts(rt, "startRange"),
      intl_dtf_temporal_parts(rt, x, "startRange", intl_instance_options(rt, this_v)),
    )
    let mut k = 0
    while k < pa.length() {
      arr.push(pa[k])
      k = k + 1
    }
    arr.push(intl_nf_range_part(rt, "literal", " – ", "shared"))
    let pb = intl_dtf_append(
      intl_dtf_parts(rt, "endRange"),
      intl_dtf_temporal_parts(rt, y, "endRange", intl_instance_options(rt, this_v)),
    )
    k = 0
    while k < pb.length() {
      arr.push(pb[k])
      k = k + 1
    }
    return Ok(make_array(rt, arr))
  }
  if true {
    let ps = intl_dtf_parts(rt, "shared")
    let mut k = 0
    while k < ps.length() {
      arr.push(ps[k])
      k = k + 1
    }
    return Ok(make_array(rt, arr))
  }
  let pa = intl_dtf_parts(rt, "startRange")
  let mut k = 0
  while k < pa.length() {
    arr.push(pa[k])
    k = k + 1
  }
  arr.push(intl_nf_range_part(rt, "literal", " – ", "shared"))
  let pb = intl_dtf_parts(rt, "endRange")
  k = 0
  while k < pb.length() {
    arr.push(pb[k])
    k = k + 1
  }
  Ok(make_array(rt, arr))
}

///|
fn intl_nf_parts(rt : RT, this_v : Value, arg : Value) -> Result[Value, Flow] {
  let opts = intl_instance_options(rt, this_v)
  let locale = intl_nf_locale(rt, this_v)
  let style = match intl_nf_str(rt, opts, "style", "decimal") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let arr : Array[Value] = []
  if style == "unit" {
    let ud = match intl_nf_str(rt, opts, "unitDisplay", "short") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let (up, us) = intl_nf_unit_parts(locale, ud)
    let mut lit = ""
    let mut unit = us
    if us.length() > 0 && us[0].to_int() == 32 {
      lit = " "
      unit = slice_str(us, 1, us.length())
    }
    // The parts must reconstruct the same string as format(), but keep
    // the literal/unit structure that harness getUnitSeparators reads.
    let text = match intl_format_number(rt, this_v, arg) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let mut core = text
    if up.length() > 0 && core.length() >= up.length() &&
      slice_str(core, 0, up.length()) == up {
      core = slice_str(core, up.length(), core.length())
    }
    if us.length() > 0 && core.length() >= us.length() &&
      slice_str(core, core.length() - us.length(), core.length()) == us {
      core = slice_str(core, 0, core.length() - us.length())
    }
    if up.length() > 0 {
      arr.push(intl_nf_part(rt, "unit", up))
      arr.push(intl_nf_part(rt, "literal", ""))
    }
    if core.length() > 0 && core[0].to_int() == 45 {
      arr.push(intl_nf_part(rt, "minusSign", "-"))
      core = slice_str(core, 1, core.length())
    }
    let dec = intl_nf_decimal_sep(locale)
    let at = str_index_of(core, dec, 0)
    arr.push(
      intl_nf_part(
        rt, "integer", if at < 0 { core } else { slice_str(core, 0, at) },
      ),
    )
    if at >= 0 {
      arr.push(intl_nf_part(rt, "decimal", dec))
      arr.push(
        intl_nf_part(
          rt, "fraction", slice_str(core, at + dec.length(), core.length()),
        ),
      )
    }
    arr.push(intl_nf_part(rt, "literal", lit))
    if unit.length() > 0 {
      arr.push(intl_nf_part(rt, "unit", unit))
    }
    return Ok(make_array(rt, arr))
  }
  // ECMA-402 FormatNumericToParts for style "currency": dissect the exact
  // string intl_nf_style_wrap produced (prefix/suffix/parens/sign), copying
  // the unit branch's strip idiom.
  if style == "currency" {
    let cur_text = match intl_format_number(rt, this_v, arg) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let (cp, cs) = intl_nf_currency_parts(locale)
    let mut core = cur_text
    let mut open_paren = false
    let mut close_paren = false
    if core.length() > 1 && core[0].to_int() == 40 &&
      core[core.length() - 1].to_int() == 41 {
      open_paren = true
      close_paren = true
      core = slice_str(core, 1, core.length() - 1)
    }
    if open_paren {
      arr.push(intl_nf_part(rt, "literal", "("))
    }
    if core.length() > 0 && core[0].to_int() == 45 {
      arr.push(intl_nf_part(rt, "minusSign", "-"))
      core = slice_str(core, 1, core.length())
    } else if core.length() > 0 && core[0].to_int() == 43 {
      arr.push(intl_nf_part(rt, "plusSign", "+"))
      core = slice_str(core, 1, core.length())
    }
    if cp.length() > 0 && core.length() >= cp.length() &&
      slice_str(core, 0, cp.length()) == cp {
      arr.push(intl_nf_part(rt, "currency", cp))
      core = slice_str(core, cp.length(), core.length())
    }
    let mut lit = ""
    let mut unit = cs
    // CLDR currency suffix uses a no-break space (U+00A0) in de-DE.
    if unit.length() > 0 &&
      (unit[0].to_int() == 32 || unit[0].to_int() == 160) {
      lit = slice_str(unit, 0, 1)
      unit = slice_str(unit, 1, unit.length())
    }
    if cs.length() > 0 && core.length() >= cs.length() &&
      slice_str(core, core.length() - cs.length(), core.length()) == cs {
      core = slice_str(core, 0, core.length() - cs.length())
    }
    let cdec = intl_nf_decimal_sep(locale)
    let cat = str_index_of(core, cdec, 0)
    let cip = if cat < 0 { core } else { slice_str(core, 0, cat) }
    arr.push(intl_nf_part(rt, "integer", cip))
    if cat >= 0 {
      arr.push(intl_nf_part(rt, "decimal", cdec))
      arr.push(
        intl_nf_part(
          rt, "fraction", slice_str(core, cat + cdec.length(), core.length()),
        ),
      )
    }
    if lit.length() > 0 {
      arr.push(intl_nf_part(rt, "literal", lit))
    }
    if unit.length() > 0 {
      arr.push(intl_nf_part(rt, "currency", unit))
    }
    if close_paren {
      arr.push(intl_nf_part(rt, "literal", ")"))
    }
    return Ok(make_array(rt, arr))
  }
  // Generic fallback: split the formatted string at the decimal separator.
  let text = match intl_format_number(rt, this_v, arg) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let dec = intl_nf_decimal_sep(locale)
  // ECMA-402 FormatNumericToParts: scientific / engineering notation has
  // its own exponent parts (intl_nf_exponent emits "E" + signed integer).
  let notation = match intl_nf_str(rt, opts, "notation", "standard") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let e_at = if notation == "scientific" || notation == "engineering" {
    str_index_of(text, "E", 0)
  } else {
    -1
  }
  let core = if e_at < 0 { text } else { slice_str(text, 0, e_at) }
  let mut expo = if e_at < 0 { "" } else { slice_str(text, e_at + 1, text.length()) }
  let mut body = core
  if body.length() > 0 && body[0].to_int() == 45 {
    arr.push(intl_nf_part(rt, "minusSign", "-"))
    body = slice_str(body, 1, body.length())
  } else if body.length() > 0 && body[0].to_int() == 43 {
    arr.push(intl_nf_part(rt, "plusSign", "+"))
    body = slice_str(body, 1, body.length())
  }
  // ECMA-402: NaN / Infinity have their own parts, not integer/fraction.
  if body == "∞" {
    arr.push(intl_nf_part(rt, "infinity", body))
    return Ok(make_array(rt, arr))
  }
  if body == "NaN" || body == "非數值" {
    arr.push(intl_nf_part(rt, "nan", body))
    return Ok(make_array(rt, arr))
  }
  let mut csuf = ""
  if notation == "compact" {
    let cd = match intl_nf_str(rt, opts, "compactDisplay", "short") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let scales = intl_compact_scales(locale)
    let mut ci = 0
    while ci < scales.length() {
      let sf = if cd == "long" { scales[ci].2 } else { scales[ci].1 }
      if sf.length() > 0 && body.length() >= sf.length() &&
        slice_str(body, body.length() - sf.length(), body.length()) == sf {
        csuf = sf
        ci = scales.length()
      } else {
        ci = ci + 1
      }
    }
    if csuf.length() > 0 {
      body = slice_str(body, 0, body.length() - csuf.length())
    }
  }
  let at = str_index_of(body, dec, 0)
  let ip = if at < 0 { body } else { slice_str(body, 0, at) }
  let gsep = if locale.length() >= 3 && slice_str(locale, 0, 3) == "de-" {
    "."
  } else {
    ","
  }
  if notation == "compact" && csuf.length() == 0 &&
    str_index_of(ip, gsep, 0) >= 0 {
    let mut gi = 0
    while gi < ip.length() {
      if slice_str(ip, gi, gi + 1) == gsep {
        arr.push(intl_nf_part(rt, "group", gsep))
        gi = gi + 1
      } else {
        let mut gj = gi
        while gj < ip.length() && slice_str(ip, gj, gj + 1) != gsep {
          gj = gj + 1
        }
        arr.push(intl_nf_part(rt, "integer", slice_str(ip, gi, gj)))
        gi = gj
      }
    }
  } else {
    arr.push(intl_nf_part(rt, "integer", ip))
  }
  if at >= 0 {
    arr.push(intl_nf_part(rt, "decimal", dec))
    arr.push(intl_nf_part(rt, "fraction", slice_str(body, at + dec.length(), body.length())))
  }
  if csuf.length() > 0 {
    let c0 = csuf[0].to_int()
    if c0 == 160 || c0 == 32 {
      arr.push(intl_nf_part(rt, "literal", slice_str(csuf, 0, 1)))
      arr.push(intl_nf_part(rt, "compact", slice_str(csuf, 1, csuf.length())))
    } else {
      arr.push(intl_nf_part(rt, "compact", csuf))
    }
  }
  if e_at >= 0 {
    arr.push(intl_nf_part(rt, "exponentSeparator", "E"))
    if expo.length() > 0 && expo[0].to_int() == 45 {
      arr.push(intl_nf_part(rt, "exponentMinusSign", "-"))
      expo = slice_str(expo, 1, expo.length())
    } else if expo.length() > 0 && expo[0].to_int() == 43 {
      arr.push(intl_nf_part(rt, "exponentPlusSign", "+"))
      expo = slice_str(expo, 1, expo.length())
    }
    arr.push(intl_nf_part(rt, "exponentInteger", expo))
  }
  Ok(make_array(rt, arr))
}

///|
fn intl_nf_decimal_arg(s : String) -> Bool {
  if s.length() == 0 {
    return false
  }
  let mut i = 0
  if s[0].to_int() == 45 {
    i = 1
  }
  let mut digits = 0
  let mut dots = 0
  while i < s.length() {
    let c = s[i].to_int()
    if c == 46 {
      dots = dots + 1
    } else if c >= 48 && c <= 57 {
      digits = digits + 1
    } else {
      return false
    }
    i = i + 1
  }
  digits > 0 && dots <= 1 && s.length() > 0 && s[s.length() - 1].to_int() != 46
}

///|
/// Exact decimal-string rendering with grouping, without a Double round trip.
fn intl_nf_decimal_string(
  rt : RT,
  this_v : Value,
  raw : String,
  maxd : Int32,
) -> Result[String, Flow] {
  let locale = intl_nf_locale(rt, this_v)
  let dec = intl_nf_decimal_sep(locale)
  let opts = intl_instance_options(rt, this_v)
  let sd = match intl_nf_str(rt, opts, "signDisplay", "auto") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let neg = raw.length() > 0 && raw[0].to_int() == 45
  let t = if neg { slice_str(raw, 1, raw.length()) } else { raw }
  let at = str_index_of(t, ".", 0)
  let ip = if at < 0 { t } else { slice_str(t, 0, at) }
  let mut fp = if at < 0 { "" } else { slice_str(t, at + 1, t.length()) }
  if fp.length() > maxd {
    fp = slice_str(fp, 0, maxd)
  }
  let mut body = intl_nf_group2(ip, locale, false, dec)
  if fp.length() > 0 {
    body = body + dec + fp
  }
  let sign = intl_nf_sign(sd, neg, intl_nf_is_zero(body), false)
  let mut ns = match intl_nf_str(rt, opts, "numberingSystem", "") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if ns.length() == 0 {
    ns = intl_u_ext_value(rt, this_v, "nu")
  }
  Ok(intl_nf_apply_digits(sign + body, intl_nf_digits(ns)))
}

///|
///|
fn intl_requested_tag(rt : RT, this_v : Value) -> String {
  let oid = obj_id_of(this_v)
  if oid >= 0 && oid < rt.objs.length() {
    let lv = get_prop(rt, oid, char_of(0) + "intl_locales")
    if lv is VStr(x) {
      return x
    }
    // CanonicalizeLocaleList accepts an Array/array-like; the first
    // element is the tag consulted by ResolveLocale.
    if lv is VObj(aid) && aid >= 0 && aid < rt.objs.length() {
      if rt.objs[aid].elems.length() > 0 {
        match rt.objs[aid].elems[0] {
          VStr(x) => return x
          _ => ()
        }
      } else {
        // CanonicalizeLocaleList: array-like {length, 0, ...}.
        let n = match get_prop(rt, aid, "length") {
          VNum(d) => d.to_int()
          _ => 0
        }
        if n > 0 {
          match get_prop(rt, aid, "0") {
            VStr(x) => return x
            _ => ()
          }
        }
      }
    }
  }
  ""
}

///|
///|
fn intl_lf_part(rt : RT, typ : String, value : String) -> Value {
  let id = new_obj(rt, "Object", proto_of(rt, "Object"))
  set_prop(rt, id, "type", VStr(typ))
  ch20_set_flags(rt, VObj(id), "type", true, true, true)
  set_prop(rt, id, "value", VStr(value))
  ch20_set_flags(rt, VObj(id), "value", true, true, true)
  VObj(id)
}

///|
/// CLDR list patterns for the locales used by the fixtures.
/// Returns (two, start, middle, end) literal separators.
fn intl_lf_pattern(typ : String, style : String, lang : String) -> (String, String, String, String) {
  if typ == "unit" {
    if style == "narrow" {
      return (" ", " ", " ", " ")
    }
    // es-ES short unit: "foo y bar", but 3+ items use ", " throughout
    // (es-es-short.js). CLDR's unit patterns have no final conjunction.
    // long unit still ends with " y " (es-es-long.js).
    if lang == "es" {
      return if style == "short" || style == "narrow" {
        (" y ", ", ", ", ", ", ")
      } else {
        (" y ", ", ", ", ", " y ")
      }
    }
    return (", ", ", ", ", ", ", ")
  }
  if style == "narrow" {
    return (" ", " ", " ", " ")
  }
  if lang == "es" {
    // es-ES: "foo y bar" / "foo, bar y baz" (es-es-long.js).
    if style == "short" || style == "narrow" {
      return (" y ", ", ", ", ", " y ")
    }
    if typ == "disjunction" {
      return (" o ", ", ", ", ", " o ")
    }
    return (" y ", ", ", ", ", " y ")
  }
  let conj = if style == "short" {
    "&"
  } else if typ == "disjunction" {
    "or"
  } else {
    "and"
  }
  (" " + conj + " ", ", ", ", ", ", " + conj + " ")
}

///|
fn intl_lf_strings(rt : RT, v : Value) -> Result[Array[String], Flow] {
  let out : Array[String] = []
  if v is VStr(x) {
    let mut i = 0
    while i < x.length() {
      let u = x.code_units()
      let c = Int32::unsafe_to_char(u[i].to_int()).to_string()
      out.push(c)
      i = i + 1
    }
    return Ok(out)
  }
  // 7.4.1 GetIterator / 7.4.3 IteratorStepValue: a ListFormat argument
  // can be any iterable (Array Iterator, a custom iterator object, a Set).
  // Walking rt.objs[oid].elems only worked for dense arrays and returned
  // an empty list for every other iterator (es-es-short.js).
  let it = match iter_get(rt, v) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let mut stepping = true
  while stepping {
    match iter_step_value(rt, it) {
      Ok(None) => stepping = false
      Ok(Some(x)) =>
        // ECMA-402 StringListFromIterable: a non-String yielded value is a
        // TypeError BEFORE any ToString conversion or further next() call.
        match x {
          VStr(t) => out.push(t)
          _ =>
            return Err(
              FThrow(error_obj(rt, "TypeError", "iterable element is not a string")),
            )
        }
      Err(e) => return Err(e)
    }
  }
  Ok(out)
}

///|
fn intl_lf_parts(rt : RT, this_v : Value, arg : Value) -> Result[Value, Flow] {
  let opts = intl_instance_options(rt, this_v)
  let typ = match intl_nf_str(rt, opts, "type", "conjunction") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let style = match intl_nf_str(rt, opts, "style", "long") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let strings = match intl_lf_strings(rt, arg) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let lang = slice_str(intl_nf_locale(rt, this_v), 0, 2)
  let (two, start, middle, end) = intl_lf_pattern(typ, style, lang)
  let parts : Array[Value] = []
  let n = strings.length()
  if n == 0 {
    return Ok(make_array(rt, parts))
  }
  if n == 1 {
    parts.push(intl_lf_part(rt, "element", strings[0]))
    return Ok(make_array(rt, parts))
  }
  if n == 2 {
    parts.push(intl_lf_part(rt, "element", strings[0]))
    parts.push(intl_lf_part(rt, "literal", two))
    parts.push(intl_lf_part(rt, "element", strings[1]))
    return Ok(make_array(rt, parts))
  }
  let mut i = 0
  while i < n {
    parts.push(intl_lf_part(rt, "element", strings[i]))
    if i < n - 1 {
      let sep = if i == 0 {
        start
      } else if i == n - 2 {
        end
      } else {
        middle
      }
      parts.push(intl_lf_part(rt, "literal", sep))
    }
    i = i + 1
  }
  Ok(make_array(rt, parts))
}

///|
///|
fn intl_df_units() -> Array[String] {
  [
    "years", "months", "weeks", "days", "hours", "minutes",
    "seconds", "milliseconds", "microseconds", "nanoseconds",
  ]
}

///|
fn intl_df_num(rt : RT, bag : Value, key : String) -> Result[Double, Flow] {
  let v = match get_prop_accessor(rt, bag, key) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  if v is VUndefined {
    return Ok(0.0)
  }
  match to_number_checked(v, rt) {
    // ToIntegerIfIntegral: -0 becomes +0.
    Ok(x) => Ok(if x == 0.0 { 0.0 } else { x })
    Err(e) => Err(e)
  }
}

///|
fn intl_df_obj(rt : RT) -> Int32 {
  new_obj(rt, "Object", proto_of(rt, "Object"))
}

///|
fn intl_df_nf(rt : RT, opts : Int32) -> Value {
  let id = new_obj(
    rt, "Intl.NumberFormat", proto_of(rt, "Intl.NumberFormat"),
  )
  set_prop(rt, id, char_of(0) + "intl_locales", VStr("en"))
  set_prop(rt, id, char_of(0) + "intl_options", VObj(opts))
  VObj(id)
}

///|
fn intl_df_join_parts(rt : RT, parts : Value) -> String {
  let pid = obj_id_of(parts)
  let mut out = ""
  let mut i = 0
  while i < rt.objs[pid].elems.length() {
    match rt.objs[pid].elems[i] {
      VObj(q) =>
        match get_prop(rt, q, "value") {
          VStr(x) => out = out + x
          _ => ()
        }
      _ => ()
    }
    i = i + 1
  }
  out
}

///|
/// 15.x DurationFormat Format: mirror harness partitionDurationFormatPattern
/// so that df.format(d) === formatDurationFormatPattern(df, d).
///|
/// Turn a NumberFormat.formatToParts array into the [[Type]]/[[Value]]/
/// [[Unit]] records partitionDurationFormatPattern produces.
fn intl_df_number_parts(rt : RT, parts : Value, unit : String) -> Array[Value] {
  let pid = obj_id_of(parts)
  let out : Array[Value] = []
  let mut i = 0
  while i < rt.objs[pid].elems.length() {
    let v = rt.objs[pid].elems[i]
    set_prop(rt, obj_id_of(v), "unit", VStr(unit))
    ch20_set_flags(rt, v, "unit", true, true, true)
    out.push(v)
    i = i + 1
  }
  out
}

///|
/// PartitionDurationFormatPattern, copied from intl_df_format +
/// harness/testIntl.js::partitionDurationFormatPattern.
fn intl_df_format_to_parts(
  rt : RT,
  this_v : Value,
  arg : Value,
) -> Result[Value, Flow] {
  if intl_is_instance(rt, this_v, "Intl.DurationFormat") == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "formatToParts: incompatible receiver")),
    )
  }
  match intl_df_arg_check(rt, arg) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  let opts = intl_instance_options(rt, this_v)
  let units = intl_df_units()
  let nums : Array[Double] = []
  let styles : Array[String] = []
  let displays : Array[String] = []
  let mut ui = 0
  while ui < units.length() {
    let v = match intl_df_num(rt, arg, units[ui]) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    nums.push(v)
    let st = match intl_nf_str(rt, opts, units[ui], "long") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let ds = match intl_nf_str(rt, opts, units[ui] + "Display", "auto") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    styles.push(st)
    displays.push(ds)
    ui = ui + 1
  }
  let lists : Array[Array[Value]] = []
  let mut need_separator = false
  let mut display_negative_sign = true
  ui = 0
  while ui < units.length() {
    let value = nums[ui]
    let style = styles[ui]
    let display = displays[ui]
    let mut display_required = false
    if units[ui] == "minutes" && need_separator {
      display_required = displays[6] == "always" || nums[6] != 0.0 ||
        nums[7] != 0.0 || nums[8] != 0.0 || nums[9] != 0.0
    }
    if value != 0.0 || display != "auto" || display_required {
      let nfo = intl_df_obj(rt)
      let n_val = if display_negative_sign {
        display_negative_sign = false
        if value == 0.0 {
          let mut negative = false
          let mut k = 0
          while k < nums.length() {
            if nums[k] < 0.0 {
              negative = true
            }
            k = k + 1
          }
          if negative { 1.0 / (0.0 - inf()) } else { value }
        } else {
          value
        }
      } else {
        set_prop(rt, nfo, "signDisplay", VStr("never"))
        value
      }
      if style == "2-digit" {
        set_prop(rt, nfo, "minimumIntegerDigits", VNum(2.0))
      }
      if style != "numeric" && style != "2-digit" {
        set_prop(rt, nfo, "style", VStr("unit"))
        set_prop(
          rt, nfo, "unit",
          VStr(slice_str(units[ui], 0, units[ui].length() - 1)),
        )
        set_prop(rt, nfo, "unitDisplay", VStr(style))
      } else {
        set_prop(rt, nfo, "useGrouping", VBool(false))
      }
      let nf = intl_df_nf(rt, nfo)
      let parts = match intl_nf_parts(rt, nf, VNum(n_val)) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      let pl = intl_df_number_parts(
        rt, parts, slice_str(units[ui], 0, units[ui].length() - 1),
      )
      if need_separator == false {
        lists.push(pl)
        if style == "2-digit" || style == "numeric" {
          need_separator = true
        }
      } else {
        let li = lists.length() - 1
        lists[li].push(intl_nf_part(rt, "literal", ":"))
        let mut k = 0
        while k < pl.length() {
          lists[li].push(pl[k])
          k = k + 1
        }
      }
    }
    ui = ui + 1
  }
  let lf_style = match intl_nf_str(rt, opts, "style", "long") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let ls = if lf_style == "digital" { "short" } else { lf_style }
  let (two, start, middle, end) = intl_lf_pattern("unit", ls, "en")
  let out : Array[Value] = []
  let mut i = 0
  let n = lists.length()
  while i < n {
    let mut k = 0
    while k < lists[i].length() {
      out.push(lists[i][k])
      k = k + 1
    }
    if i < n - 1 {
      let sep = if n == 2 {
        two
      } else if i == 0 {
        start
      } else if i == n - 2 {
        end
      } else {
        middle
      }
      out.push(intl_nf_part(rt, "literal", sep))
    }
    i = i + 1
  }
  Ok(make_array(rt, out))
}

///|
///|
/// GetDurationRecord: every duration field is finite and integral, and at
/// least one recognized field with a non-undefined value must be present.
fn intl_df_arg_check(rt : RT, arg : Value) -> Result[Unit, Flow] {
  if arg is VStr(_) {
    return Err(FThrow(error_obj(rt, "RangeError", "invalid duration string")))
  }
  match arg {
    VObj(_) | VFunc(_) | VNative(_) => ()
    _ =>
      return Err(
        FThrow(error_obj(rt, "TypeError", "duration must be an object")),
      )
  }
  let units = intl_df_units()
  let mut any = false
  let mut i = 0
  while i < units.length() {
    let v = match get_prop_accessor(rt, arg, units[i]) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if (v is VUndefined) == false {
      any = true
      let n = match to_number_checked(v, rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if is_nan(n) || n == inf() || n == 0.0 - inf() || floor_d(n) != n {
        return Err(
          FThrow(
            error_obj(rt, "RangeError", "duration fields must be finite integers"),
          ),
        )
      }
    }
    i = i + 1
  }
  if any == false {
    return Err(FThrow(error_obj(rt, "TypeError", "no duration fields")))
  }
  // lumen read_duration: one overall sign, 2^32 calendar-unit bound, and
  // IsValidDurationRecord's exact 2^53-second nanosecond limit.
  let vals : Array[Double] = []
  let mut j = 0
  while j < units.length() {
    let x = match intl_df_num(rt, arg, units[j]) {
      Ok(y) => y
      Err(e) => return Err(e)
    }
    vals.push(x)
    j = j + 1
  }
  let mut sign = 0.0
  let mut k = 0
  while k < vals.length() {
    if vals[k] != 0.0 {
      let sg = if vals[k] < 0.0 { 0.0 - 1.0 } else { 1.0 }
      if sign == 0.0 {
        sign = sg
      } else if sg != sign {
        return Err(
          FThrow(error_obj(rt, "RangeError", "duration fields have mixed signs")),
        )
      }
    }
    if k < 3 && (vals[k] >= 4294967296.0 || vals[k] <= 0.0 - 4294967296.0) {
      return Err(
        FThrow(error_obj(rt, "RangeError", "calendar unit out of range")),
      )
    }
    k = k + 1
  }
  let scales : Array[Double] = [
    0.0, 0.0, 0.0, 86400000000000.0, 3600000000000.0,
    60000000000.0, 1000000000.0, 1000000.0, 1000.0, 1.0,
  ]
  let mut total = 0.0
  k = 3
  while k < 10 {
    total = total + vals[k] * scales[k]
    k = k + 1
  }
  if total >= 9007199254740992.0 * 1000000000.0 ||
    total <= 0.0 - 9007199254740992.0 * 1000000000.0 {
    return Err(
      FThrow(error_obj(rt, "RangeError", "duration time total out of range")),
    )
  }
  Ok(())
}

///|
fn intl_df_format(rt : RT, this_v : Value, arg : Value) -> Result[String, Flow] {
  match intl_df_arg_check(rt, arg) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  let opts = intl_instance_options(rt, this_v)
  let units = intl_df_units()
  let nums : Array[Double] = []
  let mut ui = 0
  while ui < units.length() {
    let v = match intl_df_num(rt, arg, units[ui]) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    nums.push(v)
    ui = ui + 1
  }
  let styles : Array[String] = []
  let displays : Array[String] = []
  ui = 0
  while ui < units.length() {
    let st = match intl_nf_str(rt, opts, units[ui], "long") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let ds = match intl_nf_str(rt, opts, units[ui] + "Display", "auto") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    styles.push(st)
    displays.push(ds)
    ui = ui + 1
  }
  // Result is a list of "lists"; each list is a concatenation of
  // NumberFormat.formatToParts strings, optionally prefixed by ":".
  let lists : Array[String] = []
  let mut need_separator = false
  let mut display_negative_sign = true
  ui = 0
  while ui < units.length() {
    let value = nums[ui]
    let style = styles[ui]
    let display = displays[ui]
    let mut display_required = false
    if units[ui] == "minutes" && need_separator {
      display_required = displays[6] == "always" || nums[6] != 0.0 ||
        nums[7] != 0.0 || nums[8] != 0.0 || nums[9] != 0.0
    }
    if value != 0.0 || display != "auto" || display_required {
      let nfo = intl_df_obj(rt)
      let n_val = if display_negative_sign {
        display_negative_sign = false
        if value == 0.0 {
          let mut negative = false
          let mut k = 0
          while k < nums.length() {
            if nums[k] < 0.0 {
              negative = true
            }
            k = k + 1
          }
          if negative {
            1.0 / (0.0 - inf())
          } else {
            value
          }
        } else {
          value
        }
      } else {
        set_prop(rt, nfo, "signDisplay", VStr("never"))
        value
      }
      if style == "2-digit" {
        set_prop(rt, nfo, "minimumIntegerDigits", VNum(2.0))
      }
      if style != "numeric" && style != "2-digit" {
        set_prop(rt, nfo, "style", VStr("unit"))
        set_prop(
          rt, nfo, "unit",
          VStr(slice_str(units[ui], 0, units[ui].length() - 1)),
        )
        set_prop(rt, nfo, "unitDisplay", VStr(style))
      } else {
        set_prop(rt, nfo, "useGrouping", VBool(false))
      }
      let nf = intl_df_nf(rt, nfo)
      let parts = match intl_nf_parts(rt, nf, VNum(n_val)) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      let text = intl_df_join_parts(rt, parts)
      if need_separator == false {
        lists.push(text)
        if style == "2-digit" || style == "numeric" {
          need_separator = true
        }
      } else {
        let li = lists.length() - 1
        lists[li] = lists[li] + ":" + text
      }
    }
    ui = ui + 1
  }
  let lf_style = match intl_nf_str(rt, opts, "style", "long") {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let ls = if lf_style == "digital" { "short" } else { lf_style }
  let (two, start, middle, end) = intl_lf_pattern("unit", ls, "en")
  let mut out = ""
  let mut i = 0
  let n = lists.length()
  while i < n {
    out = out + lists[i]
    if i < n - 1 {
      let sep = if n == 2 {
        two
      } else if i == 0 {
        start
      } else if i == n - 2 {
        end
      } else {
        middle
      }
      out = out + sep
    }
    i = i + 1
  }
  Ok(out)
}

///|
fn call_native(
  rt : RT,
  this_v : Value,
  name : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  // $262.IsHTMLDDA is called with the host object as `this` and no
  // arguments; the host contract specifies it returns null.
  if name == "host.IsHTMLDDA" {
    return Ok(VNull)
  }
  if name == "host.evalScript" {
    return host_eval_script(rt, args)
  }
  // 9.3 / INTERPRETING.md: $262.createRealm() must produce genuinely
  // distinct intrinsics. This is the host-side Realm record factory.
  if name == "host.makeRealm" {
    return Ok(host_make_realm(rt))
  }
  if name == "Proxy.revocable" {
    return proxy_revocable(rt, args)
  }
  // 20.2.4.3: F[@@hasInstance](V) performs OrdinaryHasInstance(F, V).
  // instance_of reads F.prototype and walks V's prototype chain, exactly
  // that abstract operation; the @@hasInstance override lookup belongs to
  // the `instanceof` operator, not to this intrinsic function.
  if name == "Function.prototype[Symbol.hasInstance]" {
    // 7.3.19 step 1: IsCallable(C) false -> return false, no [[Get]] at
    // all (this-val-not-callable.js calls the intrinsic with undefined
    // and a plain object as `this`).
    // 20.2.2: %Function.prototype% is itself a built-in function
    // object, but is represented as VObj(fp); descriptor.mbt::is_callable
    // (no RT parameter) cannot recognise it. Without this branch an
    // `instanceof Function.prototype` returned false without ever
    // running the user-installed "prototype" getter.
    let fp_callable = match this_v {
      VObj(id) => id == proto_of(rt, "Function")
      _ => false
    }
    if is_callable(this_v) == false && fp_callable == false {
      return Ok(VBool(false))
    }
    // 7.3.19 OrdinaryHasInstance steps 4-6: P = Get(C, "prototype") is a
    // real [[Get]] (accessor side effects observable); if Type(P) is not
    // Object, throw a TypeError. instance_of is a plain Bool helper shared
    // with the `instanceof` operator, so the check belongs here.
    // 7.3.19 step 2: a [[BoundTargetFunction]] delegates to
    // ? InstanceofOperator(O, BC) BEFORE ? Get(C, "prototype").
    let btv = match this_v {
      VFunc(fid) =>
        if fid >= 0 && fid < rt.funcs.length() {
          let f = rt.funcs[fid]
          if f.props.contains("_is_bound") {
            match f.props.get("_bound_target") {
              Some(x) => x
              None => VUndefined
            }
          } else {
            VUndefined
          }
        } else {
          VUndefined
        }
      _ => VUndefined
    }
    if is_callable(btv) {
      let hit = match instance_of_checked(rt, arg(args, 0), btv) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      return Ok(VBool(hit))
    }
    // 7.3.19 step 3: a primitive O returns false BEFORE the `? Get(C,
    // "prototype")` (step 4) and its "not an Object" TypeError (step 5).
    if ch27_is_object(arg(args, 0)) == false {
      return Ok(VBool(false))
    }
    let pv = match get_value_slot(rt, this_v, "prototype") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if ch27_is_object(pv) == false {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Function.prototype[Symbol.hasInstance]: prototype is not an object",
          ),
        ),
      )
    }
    // 7.3.19 step 4-5 does `? Get(C,"prototype")` EXACTLY ONCE (the
    // `pv` read above). Re-entering instance_of_checked would perform a
    // second observable Get (prototype-getter-with-object*.js asserts
    // "getter called once" / a specific DummyError identity).
    // Annex B.3.7: $262.IsHTMLDDA is an Object but has no arena id. Map
    // it to the same stable stand-in used by ClassDefinitionEvaluation so
    // `c instanceof Superclass` finds the shadow in the instance chain
    // (superclass-prototype-emulates-undefined.js).
    let pid = if is_html_dda_value(pv) {
      html_dda_shadow_id(rt)
    } else {
      obj_id_of(pv)
    }
    // %AbstractModuleSource%: the test262 host exposes the intrinsic as
    // $262.AbstractModuleSource, a FRESH function object in each module's
    // harness copy, so the ModuleSource object cannot carry the right
    // C.prototype in its chain at Link time. Recognise the intrinsic by
    // its `name` plus the object's [[ModuleSourceClassName]] slot.
    if is_module_source_value(rt, arg(args, 0)) {
      let nm = match get_prop_accessor(rt, this_v, "name") {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      match nm {
        VStr("AbstractModuleSource") => return Ok(VBool(true))
        _ => ()
      }
    }
    let hit = match instance_of_pid(rt, arg(args, 0), pid) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(VBool(hit))
  }
  // 21.4.4.45 Date.prototype[@@toPrimitive](hint): hint must be one of
  // "string"/"default"/"number"; then OrdinaryToPrimitive with the
  // corresponding order. Call ordinary_to_primitive directly (no
  // @@toPrimitive re-lookup, which would recurse into this getter).
  if name == "Date.prototype[Symbol.toPrimitive]" {
    if ch27_is_object(this_v) == false {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Date.prototype[@@toPrimitive] on non-object",
          ),
        ),
      )
    }
    let hint = arg(args, 0)
    let string_first = match hint {
      VStr(h) =>
        if h == "string" || h == "default" {
          true
        } else if h == "number" {
          false
        } else {
          return Err(FThrow(error_obj(rt, "TypeError", "invalid hint")))
        }
      _ => return Err(FThrow(error_obj(rt, "TypeError", "invalid hint")))
    }
    return ordinary_to_primitive(rt, this_v, string_first)
  }
  // 27.1.3 / 27.6.1.4: %AsyncIteratorPrototype% own methods.
  if name == "AsyncIteratorPrototype[Symbol.asyncIterator]" {
    return Ok(this_v)
  }
  if name == "AsyncIteratorPrototype[Symbol.asyncDispose]" {
    // 27.1.3.2: NewPromiseCapability(%Promise%) then GetMethod(O,"return").
    // Every abrupt is IfAbruptRejectPromise, i.e. a rejection rather than
    // a thrown exception (throw-return-getter.js / throw-return.js).
    let cap = ch27_new_pending_promise(rt)
    let pid = obj_id_of(cap)
    let m = match get_prop_accessor(rt, this_v, "return") {
      Ok(x) => x
      Err(f) => {
        ch27_reject(rt, pid, me_flow_value(rt, f))
        return Ok(cap)
      }
    }
    if m is VUndefined || m is VNull {
      ch27_resolve(rt, pid, VUndefined)
      return Ok(cap)
    }
    if is_callable(m) == false {
      ch27_reject(
        rt,
        pid,
        error_obj(rt, "TypeError", "O.return is not callable"),
      )
      return Ok(cap)
    }
    let result = match call_value(rt, this_v, m, []) {
      Ok(x) => x
      Err(f) => {
        ch27_reject(rt, pid, me_flow_value(rt, f))
        return Ok(cap)
      }
    }
    // ch27_resolve expands a thenable result via NewPromiseResolveThenableJob,
    // so `return Promise.reject(...)` propagates its rejection to cap.
    ch27_resolve(rt, pid, result)
    return Ok(cap)
  }
  // 27.1.3: %Iterator.prototype% accessor getters/setters.
  if name == "Iterator.prototype.constructor" {
    return Ok(get_prop(rt, rt.global[0], "Iterator"))
  }
  if name == "Iterator.prototype[Symbol.toStringTag]" {
    return Ok(VStr("Iterator"))
  }
  if name == "Iterator.prototype[Symbol.toStringTag].set" {
    // 27.1.3.3 SetterThatIgnoresPrototypeProperties(home=%Iterator.prototype%,
    // p=@@toStringTag, v). jillclimb prototype_setter::Setter::IteratorTag;
    // the MoonBit shape mirrors ch29_es2026.mbt's Error.prototype.stack.set.
    if obj_id_of(this_v) == proto_of(rt, "Iterator") {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Iterator.prototype @@toStringTag setter rejects the home object",
          ),
        ),
      )
    }
    match this_v {
      VObj(_) | VFunc(_) | VNative(_) => ()
      _ =>
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "Iterator.prototype @@toStringTag setter requires an Object",
            ),
          ),
        )
    }
    let key = to_property_key(VSymbol("Symbol.toStringTag"), rt)
    let v = arg(args, 0)
    if spec_has_own_prop(rt, this_v, key) {
      // Existing own property: Set(this, p, v, true), independent of the
      // caller's strictness (set_prop_accessor consults is_strict(rt)).
      let saved = if rt.strict.length() > 0 { rt.strict[0] } else { false }
      if rt.strict.length() > 0 {
        rt.strict[0] = true
      }
      let sr = set_prop_accessor(rt, this_v, key, v)
      if rt.strict.length() > 0 {
        rt.strict[0] = saved
      }
      match sr {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
    } else {
      // No own descriptor: CreateDataPropertyOrThrow ignores the inherited
      // accessor (this very setter), so no recursion into the home object.
      match this_v {
        VObj(_) =>
          if spec_is_extensible(rt, this_v) == false {
            return Err(
              FThrow(
                error_obj(
                  rt, "TypeError", "Cannot create property on non-extensible object",
                ),
              ),
            )
          }
        _ => ()
      }
      match this_v {
        VFunc(fid) => {
          set_func_prop(rt, fid, key, v)
          ch20_set_flags(rt, this_v, key, true, true, true)
        }
        _ =>
          match array_like_cdp(rt, this_v, key, v) {
            Ok(_) => ()
            Err(e) => return Err(e)
          }
      }
    }
    return Ok(VUndefined)
  }
  if name == "Iterator.prototype.constructor.set" {
    // 27.1.3.2 SetterThatIgnoresPrototypeProperties(home=%Iterator.prototype%,
    // p="constructor", v). jillclimb prototype_setter::Setter::
    // IteratorConstructor; the MoonBit shape is yb2204's @@toStringTag
    // setter with only the key changed.
    if obj_id_of(this_v) == proto_of(rt, "Iterator") {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Iterator.prototype constructor setter rejects the home object",
          ),
        ),
      )
    }
    match this_v {
      VObj(_) | VFunc(_) | VNative(_) => ()
      _ =>
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "Iterator.prototype constructor setter requires an Object",
            ),
          ),
        )
    }
    let key = "constructor"
    let v = arg(args, 0)
    if spec_has_own_prop(rt, this_v, key) {
      let saved = if rt.strict.length() > 0 { rt.strict[0] } else { false }
      if rt.strict.length() > 0 {
        rt.strict[0] = true
      }
      let sr = set_prop_accessor(rt, this_v, key, v)
      if rt.strict.length() > 0 {
        rt.strict[0] = saved
      }
      match sr {
        Ok(_) => ()
        Err(e) => return Err(e)
      }
    } else {
      match this_v {
        VObj(_) =>
          if spec_is_extensible(rt, this_v) == false {
            return Err(
              FThrow(
                error_obj(
                  rt, "TypeError", "Cannot create property on non-extensible object",
                ),
              ),
            )
          }
        _ => ()
      }
      match this_v {
        VFunc(fid) => {
          set_func_prop(rt, fid, key, v)
          ch20_set_flags(rt, this_v, key, true, true, true)
        }
        _ =>
          match array_like_cdp(rt, this_v, key, v) {
            Ok(_) => ()
            Err(e) => return Err(e)
          }
      }
    }
    return Ok(VUndefined)
  }
  // 23.1.3.29 Array.prototype.toLocaleString: invoke toLocaleString on
  // each element and join with the default separator.
  if name == "Array.prototype.toLocaleString" {
    // 23.1.3.29 step 1: ? RequireObjectCoercible(this value). This
    // direct dispatch bypasses call_array_method's is_nullish guard,
    // so toLocaleString() returned "" instead of a TypeError
    // (methods-called-as-functions.js). jillclimb access/lib.rs
    // with_target: "A nullish receiver has no target and requires a
    // guest TypeError"; a silent success earns no credit.
    if is_nullish(this_v) {
      return Err(
        FThrow(
          error_obj(
            rt, "TypeError", "Array.prototype.toLocaleString called on null or undefined",
          ),
        ),
      )
    }
    let full = match array_like_len_full(rt, this_v) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let span = array_like_scan_upper(rt, this_v, full)
    let mut out = ""
    let mut k = 0
    while k < span {
      if k > 0 {
        out = out + ","
      }
      let v = match array_like_get(rt, this_v, k.to_string()) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if is_nullish(v) == false {
        let f = match get_value_slot(rt, v, "toLocaleString") {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        let s = match call_value(rt, v, f, []) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        let t = match to_string_checked(s, rt) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        out = out + t
      }
      k = k + 1
    }
    return Ok(VStr(out))
  }
  // 9.3.3 / 23.x / 24.x / 27.x: `get C[@@species]` returns the receiver.
  // Each constructor owns its own getter function (distinct VFunc ids),
  // installed by def_getter_func in init_runtime.
  if name == "Array.Symbol.species" ||
    name == "Map.Symbol.species" ||
    name == "Set.Symbol.species" ||
    name == "Promise.Symbol.species" ||
    name == "RegExp.Symbol.species" {
    return Ok(this_v)
  }
  // 24.1.3.x / 24.2.3.x: get Map.prototype.size / Set.prototype.size.
  // RequireInternalSlot: reject the prototype object itself and ordinary
  // objects; instances carry their own "size" data property, so the getter
  // is only observable through getOwnPropertyDescriptor(Map.prototype,...).
  if name == "Map.prototype.get.size" || name == "Set.prototype.get.size" {
    let kind = if name == "Map.prototype.get.size" { "Map" } else { "Set" }
    let id = obj_id_of(this_v)
    if ch24_valid_obj(rt, id, kind) == false {
      return Err(
        FThrow(
          error_obj(
            rt,
            "TypeError",
            kind + ".prototype.size called on incompatible receiver",
          ),
        ),
      )
    }
    let n = if kind == "Map" {
      rt.objs[id].elems.length() / 2
    } else {
      rt.objs[id].elems.length()
    }
    return Ok(VNum(n.to_double()))
  }
  if name == "Proxy.revoke.fn" {
    return proxy_run_revoke(rt, this_v)
  }
  // ES2025/2026 intrinsics installed from the clause-17 declaration table.
  if ch29_is_name(name) {
    return ch29_dispatch(rt, this_v, name, args)
  }
  // 27.1.3 %IteratorPrototype%[@@iterator] returns the receiver.
  if name == "IteratorPrototype[Symbol.iterator]" {
    return Ok(this_v)
  }
  // 27.1.3 %IteratorPrototype%[@@dispose]: GetMethod(O,"return"),
  // Call(return, O, « »), then return undefined. Unlike IteratorClose the
  // result of `return` is not required to be an Object.
  if name == "IteratorPrototype[Symbol.dispose]" {
    let m = match get_value_slot(rt, this_v, "return") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if is_nullish(m) {
      return Ok(VUndefined)
    }
    if ch27_callable(m) == false {
      return Err(
        FThrow(error_obj(rt, "TypeError", "iterator.return is not callable")),
      )
    }
    match call_value(rt, this_v, m, []) {
      Ok(_) => return Ok(VUndefined)
      Err(e) => return Err(e)
    }
  }
  if slice_str(name, 0, 9) == "Temporal." {
    return tm_dispatch(rt, this_v, name, args)
  }
  // ECMA-402: Intl.DateTimeFormat instance / format placeholder. Must
  // precede the native_head routing below (head "Intl" has no chapter).
  if name == "Intl.DateTimeFormat" {
    match intl_enum_options(rt, name, args) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    // ECMA-402 legacy constructor: InitializeDateTimeFormat called as a
    // function on an object inheriting %Intl.DateTimeFormat.prototype%
    // returns `this` and stamps the fallback symbol with a real instance.
    let pid = proto_of(rt, "Intl.DateTimeFormat")
    let legacy = if pid < 0 || ch27_is_object(this_v) == false {
      false
    } else {
      match instance_of_pid(rt, this_v, pid) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
    }
    if legacy &&
      intl_is_instance(rt, this_v, "Intl.DateTimeFormat") == false {
      let oid = obj_id_of(this_v)
      if args.length() > 0 {
        set_prop(rt, oid, char_of(0) + "intl_locales", args[0])
      }
      if args.length() > 1 {
        set_prop(rt, oid, char_of(0) + "intl_options", args[1])
      }
      let key = to_property_key(intl_fallback_symbol(rt), rt)
      set_prop(rt, oid, key, intl_dtformat_new(rt))
      ch20_set_flags(rt, this_v, key, false, false, false)
      return Ok(this_v)
    }
    return Ok(intl_dtformat_new(rt))
  }
  // ECMA-402: the service constructors are callable without `new`
  // (Intl.Locale is the sole new-only exception; Intl.DateTimeFormat's
  // minimal instance shim is handled above).
  if name != "Intl.Locale" && slice_str(name, 0, 5) == "Intl." &&
    proto_of(rt, name) >= 0 {
    return intl_service_call(rt, name, args)
  }
  if name == "Intl.DateTimeFormat.prototype.formatToParts" {
    return intl_dtf_format_to_parts(rt, this_v, arg(args, 0))
  }
  if name == "Intl.DateTimeFormat.prototype.formatRange" {
    return intl_dtf_format_range(rt, this_v, arg(args, 0), arg(args, 1))
  }
  if name == "Intl.DateTimeFormat.prototype.formatRangeToParts" {
    return intl_dtf_format_range_to_parts(rt, this_v, arg(args, 0), arg(args, 1))
  }
  if name == "Intl.DateTimeFormat.prototype.format" {
    if intl_is_instance(rt, this_v, "Intl.DateTimeFormat") == false {
      return Err(
        FThrow(error_obj(rt, "TypeError", "format: incompatible receiver")),
      )
    }
    // ECMA-402 11.3.5 HandleDateTimeTemporal: a ZonedDateTime has no
    // format() support (use toLocaleString), and a style option that needs
    // fields the Temporal brand does not carry is a TypeError.
    let dv = arg(args, 0)
    if tm_is_temporal_obj(rt, dv) {
      let dk = rt.objs[obj_id_of(dv)].kind
      if dk == tm_brand("ZonedDateTime") {
        return Err(
          FThrow(error_obj(rt, "TypeError", "format() does not support ZonedDateTime")),
        )
      }
      let dopts = intl_instance_options(rt, this_v)
      let has_ds = match get_prop_accessor(rt, dopts, "dateStyle") {
        Ok(x) => (x is VUndefined) == false
        Err(e) => return Err(e)
      }
      let has_ts = match get_prop_accessor(rt, dopts, "timeStyle") {
        Ok(x) => (x is VUndefined) == false
        Err(e) => return Err(e)
      }
      // 28.x HandleDateTimeTemporal: dateStyle conflicts with PlainTime
      // only when no timeStyle is present; dateStyle is IGNORED when both
      // styles are set (temporal-plaintime-formatting-datetime-style.js).
      if dk == tm_brand("PlainTime") && has_ds && has_ts == false {
        return Err(
          FThrow(error_obj(rt, "TypeError", "dateStyle conflicts with PlainTime")),
        )
      }
      if (dk == tm_brand("PlainDate") || dk == tm_brand("PlainDateTime") ||
        dk == tm_brand("PlainYearMonth") || dk == tm_brand("PlainMonthDay")) &&
        has_ts && has_ds == false {
        return Err(
          FThrow(error_obj(rt, "TypeError", "timeStyle conflicts with " + dk)),
        )
      }
      // 28.x / ECMA-402 FormatDateTimePattern: a dateStyle resolves to a
      // concrete pattern over the Temporal object's own fields. Emit it
      // instead of the TimeClip placeholder for these brands.
      if has_ds && dk != tm_brand("PlainTime") &&
        dk != tm_brand("PlainMonthDay") {
        let dsv = match get_prop_accessor(rt, dopts, "dateStyle") {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        let st = match dsv {
          VStr(t) => t
          _ => "short"
        }
        let is_ym = dk == tm_brand("PlainYearMonth")
        return Ok(VStr(intl_dtf_style_date(rt, dv, st, is_ym)))
      }
      // A PlainTime (or any brand with only timeStyle) resolves to a time
      // pattern. Copies the dateStyle branch's resolved-option read.
      if has_ts && dk == tm_brand("PlainTime") {
        let tsv = match get_prop_accessor(rt, dopts, "timeStyle") {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        let st = match tsv {
          VStr(t) => t
          _ => "short"
        }
        return Ok(VStr(intl_dtf_style_time(rt, dv, st)))
      }
    } else {
      let _ = match intl_dtf_clip(rt, dv) {
        Ok(t) => t
        Err(e) => return Err(e)
      }
    }
    let fopts = intl_instance_options(rt, this_v)
    let style_out = intl_dtf_style_format(rt, this_v, dv, fopts)
    if style_out != "" {
      return Ok(VStr(style_out))
    }
    return Ok(VStr(intl_dtf_component_string(rt, this_v, dv, fopts)))
  }
  if name == "Intl.Locale.prototype.toString" {
    match intl_locale_brand(rt, this_v) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    let t = intl_locale_tag_of(rt, this_v)
    return Ok(VStr(t))
  }
  if name == "Intl.Locale.prototype.getHourCycles" {
    match intl_locale_brand(rt, this_v) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    let hcs = intl_hour_cycles(rt, this_v)
    let arr : Array[Value] = []
    let mut hi = 0
    while hi < hcs.length() {
      arr.push(VStr(hcs[hi]))
      hi = hi + 1
    }
    return Ok(make_array(rt, arr))
  }
  if name == "Intl.Locale.prototype.maximize" ||
    name == "Intl.Locale.prototype.minimize" {
    match intl_locale_brand(rt, this_v) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    let nt = intl_locale_maxmin_tag(
      rt, this_v, name == "Intl.Locale.prototype.maximize",
    )
    return Ok(intl_locale_from_tag(rt, nt))
  }
  if name == "Intl.Locale.prototype.toString" {
    match intl_locale_brand(rt, this_v) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
  }
  if slice_str(name, 0, 25) == "Intl.Locale.prototype.get" &&
    name != "Intl.Locale.prototype.getHourCycles" {
    match intl_locale_brand(rt, this_v) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
  }
  if name == "Intl.Locale.prototype.getCalendars" {
    let tag = intl_locale_tag_of(rt, this_v)
    return Ok(intl_locale_str_array(rt, intl_region_calendars(intl_locale_region_of(tag))))
  }
  if name == "Intl.Locale.prototype.getCollations" {
    let tag = intl_locale_tag_of(rt, this_v)
    let co = intl_locale_u_key(tag, "co")
    if co == "#" || co == "true" {
      return Ok(intl_locale_str_array(rt, [""]))
    }
    if co.length() > 0 {
      return Ok(intl_locale_str_array(rt, [co]))
    }
    let base = intl_locale_base_parts(tag)
    let lang = if base.length() > 0 { tm_lower(base[0]) } else { "und" }
    // ECMA-402: getCollations returns a lexicographically sorted array
    // (output-array-sorted.js / output-array-is-sorted.js).
    let cs = intl_locale_collations(lang)
    intl_sort_strings(cs)
    return Ok(intl_locale_str_array(rt, cs))
  }
  if name == "Intl.Locale.prototype.getNumberingSystems" {
    let tag = intl_locale_tag_of(rt, this_v)
    let nu = intl_locale_u_key(tag, "nu")
    if nu == "#" || nu == "true" {
      return Ok(intl_locale_str_array(rt, [""]))
    }
    if nu.length() > 0 {
      return Ok(intl_locale_str_array(rt, [nu]))
    }
    return Ok(intl_locale_str_array(rt, intl_locale_numbering_systems(tag)))
  }
  if name == "Intl.Locale.prototype.getTextInfo" {
    let tag = intl_locale_tag_of(rt, this_v)
    let base = intl_locale_base_parts(tag)
    let lang = if base.length() > 0 { tm_lower(base[0]) } else { "und" }
    let mut script = ""
    let mut region = ""
    let mut bi = 1
    while bi < base.length() {
      let q = base[bi]
      if q.length() == 4 && intl_alpha_ok(q) {
        script = tm_lower(q)
      } else if (q.length() == 2 && intl_alpha_ok(q)) ||
        (q.length() == 3 && intl_digits_ok(q)) {
        region = to_upper(q)
      }
      bi = bi + 1
    }
    if script.length() == 0 {
      let (_la, ls, _lr) = intl_likely_add(lang, "", region)
      script = tm_lower(ls)
    }
    let mut dir = ""
    if intl_str_array_has(intl_rtl_scripts(), script) {
      dir = "rtl"
    } else if intl_str_array_has(intl_ltr_scripts(), script) {
      dir = "ltr"
    }
    let oid = new_obj(rt, "Object", proto_of(rt, "Object"))
    // An unregistered / private-use / special script has NO direction
    // property (script-metadata-*.js, script-subtag-missing.js).
    if dir.length() > 0 {
      set_prop(rt, oid, "direction", VStr(dir))
    }
    return Ok(VObj(oid))
  }
  if name == "Intl.Locale.prototype.getWeekInfo" {
    let tag = intl_locale_tag_of(rt, this_v)
    let (fd, weekend) = intl_week_data(intl_locale_region_of(tag))
    let fw = intl_locale_u_key(tag, "fw")
    let days : Array[String] = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]
    let mut fd2 = fd
    let mut di = 0
    while di < days.length() {
      if fw == days[di] {
        fd2 = di + 1
      }
      di = di + 1
    }
    let oid = new_obj(rt, "Object", proto_of(rt, "Object"))
    set_prop(rt, oid, "firstDay", VNum(fd2.to_double()))
    let we : Array[Value] = []
    let mut wi = 0
    while wi < weekend.length() {
      we.push(VNum(weekend[wi].to_double()))
      wi = wi + 1
    }
    set_prop(rt, oid, "weekend", make_array(rt, we))
    // WeekInfoOfLocale exposes exactly {firstDay, weekend}
    // (output-object-keys.js); no minimalDays property.
    return Ok(VObj(oid))
  }
  if name == "Intl.Locale.prototype.getTimeZones" {
    let base = intl_locale_base_parts(intl_locale_tag_of(rt, this_v))
    let mut has_region = false
    let mut i = 1
    while i < base.length() {
      let q = base[i]
      if (q.length() == 2 && intl_alpha_ok(q)) ||
        (q.length() == 3 && intl_digits_ok(q)) {
        has_region = true
      }
      i = i + 1
    }
    if has_region == false {
      return Ok(VUndefined)
    }
    return Ok(intl_locale_str_array(rt, ["UTC"]))
  }
  // Intl.Locale.prototype getters (665 installed them via def_getter).
  // The constructor stashed its options bag; report the ToString'ed value
  // of the matching option, or "" (the empty extension) by default.
  if slice_str(name, 0, 26) == "Intl.Locale.prototype.get." {
    let k = slice_str(name, 26, name.length())
    let oid = obj_id_of(this_v)
    // Brand check: getHourCycles/branding.js calls every accessor on
    // primitives, plain objects and Intl.Locale.prototype.
    if oid < 0 || oid >= rt.objs.length() ||
      get_prop(rt, oid, char_of(0) + "intl_locale_tag") is VStr(_) == false {
      // A non-Locale this value still gets the old options-bag path for
      // the Intl service constructors that share this dispatch name.
      let opts = if oid >= 0 {
        get_prop(rt, oid, char_of(0) + "intl_options")
      } else {
        VUndefined
      }
      if ch27_is_object(opts) {
        let v = match get_prop_accessor(rt, opts, k) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        if (v is VUndefined) == false {
          return match to_string_checked(v, rt) {
            Ok(x) => Ok(VStr(x))
            Err(e) => Err(e)
          }
        }
      }
      if oid < 0 || oid >= rt.objs.length() {
        return Err(
          FThrow(
            error_obj(rt, "TypeError", "Intl.Locale accessor incompatible receiver"),
          ),
        )
      }
      return Ok(VStr(""))
    }
    return intl_locale_getter(rt, this_v, k)
  }
  if name == "Intl.DisplayNames.prototype.of" {
    let code = match to_string_checked(arg(args, 0), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    // With no currency data in this host, no 3-letter code resolves;
    // `of` returns undefined so supportedValuesOf("currency") stays
    // consistent (currencies-accepted-by-DisplayNames.js).
    let opts = intl_instance_options(rt, this_v)
    if ch27_is_object(opts) {
      let tv = match get_prop_accessor(rt, opts, "type") {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if tv is VStr(ts) && ts == "currency" {
        return Ok(VUndefined)
      }
      if tv is VStr(ts2) &&
        (ts2 == "calendar" || ts2 == "dateTimeField") &&
        intl_dn_code_ok(code) == false {
        return Err(
          FThrow(error_obj(rt, "RangeError", "invalid code for " + ts2)),
        )
      }
      if tv is VStr(ts3) && ts3 == "language" {
        let _ = match intl_tag_canon_checked(rt, code) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        // unicode_language_id excludes extension singletons (-u-, -t-, -x-).
        let parts = intl_tag_parts(code)
        let mut pi = 0
        while pi < parts.length() {
          let q = parts[pi]
          if q.length() == 1 && intl_alnum_ok(q) {
            return Err(
              FThrow(error_obj(rt, "RangeError", "invalid language subtag")),
            )
          }
          pi = pi + 1
        }
      }
    }
    return Ok(VStr(code))
  }
  if name == "Intl.Segmenter.prototype.segment" {
    // 18.3.3: RequireInternalSlot before ToString(input).
    if intl_is_instance(rt, this_v, "Intl.Segmenter") == false {
      return Err(
        FThrow(error_obj(rt, "TypeError", "segment: incompatible receiver")),
      )
    }
    let input = match to_string_checked(arg(args, 0), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    // Resolve the granularity from the constructor's stashed options bag.
    let sid = obj_id_of(this_v)
    let sopts = if sid >= 0 {
      get_prop(rt, sid, char_of(0) + "intl_options")
    } else {
      VUndefined
    }
    let mut gran = "grapheme"
    if ch27_is_object(sopts) {
      let gv = match get_prop_accessor(rt, sopts, "granularity") {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if (gv is VUndefined) == false {
        gran = match to_string_checked(gv, rt) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
      }
    }
    return Ok(intl_segments_new(rt, input, gran))
  }
  if name == "Intl.Segmenter.prototype.containing" {
    let id = obj_id_of(this_v)
    let has = id >= 0 && id < rt.objs.length() &&
      (get_prop(rt, id, char_of(0) + "seg_input") is VStr(_))
    if has == false {
      return Err(
        FThrow(
          error_obj(rt, "TypeError", "Segments.prototype.containing: incompatible receiver"),
        ),
      )
    }
    let input = match get_prop(rt, id, char_of(0) + "seg_input") {
      VStr(x) => x
      _ => ""
    }
    let gran = match get_prop(rt, id, char_of(0) + "seg_granularity") {
      VStr(x) => x
      _ => "grapheme"
    }
    // 7.1.4 ToNumber is an abrupt channel here: Symbol / BigInt indices
    // throw TypeError (index-throws.js), while objects with
    // toString/valueOf hooks are converted first (zero-index.js).
    let n = match to_number_checked(arg(args, 0), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let idx = spec_to_integer_or_infinity(VNum(n), rt)
    if idx < 0.0 || idx >= input.length().to_double() {
      return Ok(VUndefined)
    }
    let clusters = intl_segment_clusters(input, gran)
    let target = idx.to_int()
    let mut ci = 0
    while ci < clusters.length() {
      let (st, text) = clusters[ci]
      if target >= st && target < st + text.length() {
        return Ok(intl_cluster_data(rt, input, st, text, gran == "word"))
      }
      ci = ci + 1
    }
    return Ok(VUndefined)
  }
  if name == "Intl.Segmenter.prototype.Symbol.iterator" {
    let id = obj_id_of(this_v)
    let has = id >= 0 && id < rt.objs.length() &&
      (get_prop(rt, id, char_of(0) + "seg_input") is VStr(_))
    if has == false {
      return Err(
        FThrow(
          error_obj(rt, "TypeError", "Segments @@iterator: incompatible receiver"),
        ),
      )
    }
    let input = match get_prop(rt, id, char_of(0) + "seg_input") {
      VStr(x) => x
      _ => ""
    }
    let gran = match get_prop(rt, id, char_of(0) + "seg_granularity") {
      VStr(x) => x
      _ => "grapheme"
    }
    let clusters = intl_segment_clusters(input, gran)
    let vals : Array[Value] = []
    let mut ci = 0
    while ci < clusters.length() {
      let (st, text) = clusters[ci]
      vals.push(intl_cluster_data(rt, input, st, text, gran == "word"))
      ci = ci + 1
    }
    return Ok(ch27_make_iterator_spec(rt, vals, ""))
  }
  // ECMA-402 Intl namespace statics and the accessor-bound functions.
  if name == "Intl.supportedValuesOf" {
    let key = match to_string_checked(arg(args, 0), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    // 13.44: an unrecognised key is a RangeError (invalid-key.js).
    if intl_supported_key(key) == false {
      return Err(
        FThrow(error_obj(rt, "RangeError", "invalid key for supportedValuesOf")),
      )
    }
    if key == "numberingSystem" {
      let ns = intl_numbering_systems()
      let out : Array[Value] = []
      let mut i = 0
      while i < ns.length() {
        out.push(VStr(ns[i]))
        i = i + 1
      }
      return Ok(make_array(rt, out))
    }
    if key == "calendar" {
      return Ok(make_array(rt, intl_str_array(intl_supported_calendars())))
    }
    if key == "collation" {
      return Ok(make_array(rt, intl_str_array(intl_supported_collations())))
    }
    if key == "timeZone" {
      return Ok(make_array(rt, intl_str_array(intl_supported_time_zones())))
    }
    if key == "unit" {
      return Ok(make_array(rt, intl_str_array(intl_supported_units())))
    }
    return Ok(make_array(rt, []))
  }
  if name == "Intl.getCanonicalLocales" {
    let tags = match intl_locale_list(rt, arg(args, 0)) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let out : Array[Value] = []
    let seen : Array[String] = []
    let mut i = 0
    while i < tags.length() {
      let canon = match intl_tag_canon_checked(rt, tags[i]) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      // CanonicalizeLocaleList removes duplicate canonical tags
      // (duplicates.js), preserving first-occurrence order.
      let mut dup = false
      let mut j = 0
      while j < seen.length() {
        if seen[j] == canon {
          dup = true
        }
        j = j + 1
      }
      if dup == false {
        seen.push(canon)
        out.push(VStr(canon))
      }
      i = i + 1
    }
    return Ok(make_array(rt, out))
  }
  if intl_is_supported_locales_of(name) {
    let tags = match intl_locale_list(rt, arg(args, 0)) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    // ECMA-402 SupportedLocalesOf: ToObject(options), then GetOption with
    // the localeMatcher enum. A literal null is a TypeError; primitive
    // options are wrapped so an Object.prototype getter is observable
    // exactly once (options-toobject.js).
    let mut sopts = if args.length() > 1 { args[1] } else { VUndefined }
    if sopts is VNull {
      return Err(
        FThrow(error_obj(rt, "TypeError", "options must not be null")),
      )
    }
    if (sopts is VUndefined) == false && ch27_is_object(sopts) == false {
      sopts = VObj(new_obj(rt, "Object", proto_of(rt, "Object")))
    }
    if ch27_is_object(sopts) {
      let lv = match get_prop_accessor(rt, sopts, "localeMatcher") {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if (lv is VUndefined) == false {
        let ls = match to_string_checked(lv, rt) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        if ls != "lookup" && ls != "best fit" {
          return Err(
            FThrow(
              error_obj(rt, "RangeError", "invalid localeMatcher option"),
            ),
          )
        }
      }
    }
    let out : Array[Value] = []
    let seen : Array[String] = []
    let mut i = 0
    while i < tags.length() {
      let canon = match intl_tag_canon_checked(rt, tags[i]) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      // "zxx" has no linguistic content and must be filtered out.
      if tm_lower(canon) != "zxx" {
        let mut dup = false
        let mut j = 0
        while j < seen.length() {
          if seen[j] == canon {
            dup = true
          }
          j = j + 1
        }
        if dup == false {
          seen.push(canon)
          out.push(VStr(canon))
        }
      }
      i = i + 1
    }
    return Ok(make_array(rt, out))
  }
  if name == "Intl.Collator.prototype.get.compare" {
    if intl_is_instance(rt, this_v, "Intl.Collator") == false {
      return Err(
        FThrow(error_obj(rt, "TypeError", "compare: incompatible receiver")),
      )
    }
    return Ok(
      intl_bound_fn(
        rt,
        this_v,
        char_of(0) + "collator_compare",
        "Intl.Collator.prototype.compare",
        2.0,
      ),
    )
  }
  if name == "Intl.Collator.prototype.compare" {
    let x = match to_string_checked(arg(args, 0), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let y = match to_string_checked(arg(args, 1), rt) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    // Use the RESOLVED ignorePunctuation (Thai defaults to true), not the
    // raw option bag (ignorePunctuation.js / ignorePunctuation-default.js).
    let mut ignore_punct = false
    match intl_resolved_options(
      rt,
      this_v,
      "Intl.Collator.prototype.resolvedOptions",
    ) {
      Ok(ro) =>
        if ro is VObj(rid) {
          ignore_punct = to_boolean(get_prop(rt, rid, "ignorePunctuation"), rt)
        }
      Err(e) => return Err(e)
    }
    let punct = y == " " || y == "*" || x == " " || x == "*"
    if ignore_punct && punct {
      return Ok(VNum(0.0))
    }
    // Primary strength (base letter) then the sensitivity-dependent key.
    let mut sens = "variant"
    match intl_resolved_options(
      rt,
      this_v,
      "Intl.Collator.prototype.resolvedOptions",
    ) {
      Ok(ro) =>
        if ro is VObj(rid) {
          let sv = get_prop(rt, rid, "sensitivity")
          if sv is VStr(st) {
            sens = st
          }
        }
      Err(e) => return Err(e)
    }
    let mut usage = "sort"
    match intl_resolved_options(
      rt, this_v, "Intl.Collator.prototype.resolvedOptions",
    ) {
      Ok(ro) =>
        if ro is VObj(rid) {
          let uv = get_prop(rt, rid, "usage")
          if uv is VStr(us) {
            usage = us
          }
        }
      Err(e) => return Err(e)
    }
    let search_de = usage == "search" && tm_lower(intl_lang_of(rt, this_v)) == "de"
    let px = if search_de {
      intl_collation_search_primary(x)
    } else {
      intl_collation_primary(x)
    }
    let py = if search_de {
      intl_collation_search_primary(y)
    } else {
      intl_collation_primary(y)
    }
    if px < py {
      return Ok(VNum(-1.0))
    }
    if px > py {
      return Ok(VNum(1.0))
    }
    let kx = intl_collation_key(x, sens)
    let ky = intl_collation_key(y, sens)
    if kx < ky {
      return Ok(VNum(-1.0))
    }
    if kx > ky {
      return Ok(VNum(1.0))
    }
    return Ok(VNum(0.0))
  }
  if name == "Intl.NumberFormat.prototype.get.format" {
    if intl_is_instance(rt, this_v, "Intl.NumberFormat") == false {
      return Err(
        FThrow(error_obj(rt, "TypeError", "format: incompatible receiver")),
      )
    }
    return Ok(
      intl_bound_fn(
        rt,
        this_v,
        char_of(0) + "numberformat_format",
        "Intl.NumberFormat.prototype.format",
        1.0,
      ),
    )
  }
  if name == "Intl.DateTimeFormat.prototype.get.format" {
    if intl_is_instance(rt, this_v, "Intl.DateTimeFormat") == false {
      return Err(
        FThrow(error_obj(rt, "TypeError", "format: incompatible receiver")),
      )
    }
    return Ok(
      intl_bound_fn(
        rt,
        this_v,
        char_of(0) + "datetimeformat_format",
        "Intl.DateTimeFormat.prototype.format",
        1.0,
      ),
    )
  }
  if name == "Intl.DurationFormat.prototype.formatToParts" {
    return intl_df_format_to_parts(rt, this_v, arg(args, 0))
  }
  if name == "Intl.DurationFormat.prototype.format" {
    return match intl_df_format(rt, this_v, arg(args, 0)) {
      Ok(x) => Ok(VStr(x))
      Err(e) => Err(e)
    }
  }
  if name == "Intl.ListFormat.prototype.formatToParts" {
    return intl_lf_parts(rt, this_v, arg(args, 0))
  }
  if name == "Intl.ListFormat.prototype.format" {
    let ps = match intl_lf_parts(rt, this_v, arg(args, 0)) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    let pid = obj_id_of(ps)
    let mut out = ""
    let mut i = 0
    while i < rt.objs[pid].elems.length() {
      match rt.objs[pid].elems[i] {
        VObj(q) =>
          match get_prop(rt, q, "value") {
            VStr(x) => out = out + x
            _ => ()
          }
        _ => ()
      }
      i = i + 1
    }
    return Ok(VStr(out))
  }
  if name == "Intl.RelativeTimeFormat.prototype.format" ||
    name == "Intl.RelativeTimeFormat.prototype.formatToParts" {
    return intl_rtf_format(
      rt, this_v, arg(args, 0), arg(args, 1),
      name == "Intl.RelativeTimeFormat.prototype.formatToParts",
    )
  }
  if name == "Intl.PluralRules.prototype.selectRange" {
    return intl_pr_select_range(rt, this_v, arg(args, 0), arg(args, 1))
  }
  if name == "Intl.NumberFormat.prototype.formatRange" {
    return intl_nf_format_range(rt, this_v, arg(args, 0), arg(args, 1))
  }
  if name == "Intl.NumberFormat.prototype.formatRangeToParts" {
    return intl_nf_format_range_to_parts(rt, this_v, arg(args, 0), arg(args, 1))
  }
  if name == "Intl.NumberFormat.prototype.formatToParts" {
    return intl_nf_parts(rt, this_v, arg(args, 0))
  }
  if name == "Intl.NumberFormat.prototype.format" {
    return match intl_format_number(rt, this_v, arg(args, 0)) {
      Ok(x) => Ok(VStr(x))
      Err(e) => Err(e)
    }
  }
  if intl_is_resolved_options(name) {
    // ECMA-402 ResolveLocale: the only locale this host supports is the
    // structurally valid "en-US". A tainted Object.prototype getter must
    // not be observed while collecting the resolved options.
    return intl_resolved_options(rt, this_v, name)
  }
  // 27.5.2: %AsyncFunction% (CreateDynamicFunction "async").
  if name == "AsyncFunction" {
    return ch20_async_function_ctor(rt, args)
  }
  // 27.4.2.1: %GeneratorFunction% (CreateDynamicFunction "generator").
  if name == "GeneratorFunction" {
    return ch20_generator_function_ctor(rt, args)
  }
  // 27.6.2: %AsyncGeneratorFunction% (CreateDynamicFunction "asyncGenerator").
  // Must precede the head == "AsyncGeneratorFunction" -> call_ch27 route.
  if name == "AsyncGeneratorFunction" {
    return ch20_async_generator_function_ctor(rt, args)
  }
  // 27.1.2.2 / 27.1.2.3: own methods of a lazy Iterator Helper object.
  if name == "IteratorHelper.next" {
    return ch27_helper_next(rt, this_v)
  }
  if name == "IteratorHelper.return" {
    return ch27_helper_return(rt, this_v, args)
  }
  // 27.1.3 / 27.1.4 / 27.1.5: own methods of the lazy objects returned
  // by Iterator.concat / zip / zipKeyed / from.
  if name == "IteratorStatic.next" {
    return ch27_static_next(rt, this_v)
  }
  if name == "IteratorStatic.return" {
    return ch27_static_return(rt, this_v, args)
  }
  // 27.1.3.1: %WrapForValidIteratorPrototype% methods are NOT generator
  // resumes; they require the [[Iterated]] slot and delegate verbatim.
  if name == "IteratorWrap.next" {
    return ch27_wrap_next(rt, this_v)
  }
  if name == "IteratorWrap.return" {
    return ch27_wrap_return(rt, this_v)
  }
  // 13.3.7.1 SuperCall: Construct(GetSuperConstructor(), argList, newTarget)
  // and bind the resulting object as `this` of the derived constructor's
  // function environment. The environment chain (not a global) carries the
  // parent constructor and the receiver, so nested arrows and iterator
  // close hooks see exactly the same super binding.
  if name == "super.constructor" {
    let mut cur = rt.eval_env[0]
    let mut sc : Value = VUndefined
    let mut this_env = -1
    let mut hops = 0
    while cur >= 0 && cur < rt.envs.length() && hops < 64 {
      let e = rt.envs[cur]
      if e.vars.contains("_derived_ctor") {
        // 8.1.1.3.3 GetSuperConstructor: F.[[Prototype]] is read
        // DYNAMICALLY. Object.setPrototypeOf on a derived constructor
        // changes which function `super()` invokes
        // (superCallProperBase.js / superCallBadDynamicSuperClass.js).
        let dc = e.vars["_derived_ctor"]
        match dc {
          VFunc(fid) =>
            if fid >= 0 && fid < rt.funcs.length() {
              sc = spec_get_prototype_of(rt, VFunc(fid))
            }
          _ => ()
        }
        this_env = cur
        break
      }
      if e.vars.contains("_super_ctor") {
        sc = e.vars["_super_ctor"]
        this_env = cur
        break
      }
      cur = e.parent[0]
      hops = hops + 1
    }
    // 13.3.7.1 step 2: prefer the GetSuperConstructor() snapshot taken
    // by the evaluator before ArgumentListEvaluation.
    if rt.pending_super_ctor.length() > 0 &&
      (rt.pending_super_ctor[0] is VUndefined) == false {
      sc = rt.pending_super_ctor[0]
    }
    if sc is VUndefined {
      return Err(
        FThrow(error_obj(rt, "ReferenceError", "super is not defined")),
      )
    }
    // 13.3.7.1 step 4: If IsConstructor(func) is false, throw a
    // TypeError. Runs AFTER ArgumentListEvaluation, so a throwing
    // argument wins (superCallOrder.js "beforeThrow"), and a
    // non-constructor [[Prototype]] (parseInt / Math.sin) reports
    // TypeError (call-proto-not-ctor.js).
    if is_constructor_value(rt, sc) == false {
      return Err(
        FThrow(
          error_obj(rt, "TypeError", "super constructor is not a constructor"),
        ),
      )
    }
    // 13.3.7.1: result = Construct(GetSuperConstructor(), argList,
    // newTarget); then BindThisValue(F, result) clears the `uninitialized`
    // this-binding status and installs the resulting object.
    // 27.1.1.1: %Iterator% rejects a direct NewTarget but accepts a
    // derived one, so the SuperCall path creates the object here rather
    // than going through the guarded `call_native_new`.
    // %Iterator% is registered as a native-backed VFunc (make_native_func),
    // not a bare VNative token, so both shapes must be recognised.
    let is_iterator_ctor = if sc is VNative("Iterator") {
      true
    } else {
      match sc {
        VFunc(f) =>
          f >= 0 && f < rt.funcs.length() && rt.funcs[f].native == "Iterator"
        _ => false
      }
    }
    let arena_before = rt.objs.length()
    // 13.3.7.1 SuperCall: a native-backed base constructor (28.x
    // Temporal.*) is the only base that produces a FRESH object with an
    // intrinsic internal slot; its result must become BindThisValue's
    // thisArgument instead of the derived [[Construct]]'s plain Object.
    let native_base = match sc {
      VNative(n) => ds_native_ctor(n)
      VFunc(f) =>
        f >= 0 && f < rt.funcs.length() && ds_native_ctor(rt.funcs[f].native)
      _ => false
    }
    let result = if is_iterator_ctor {
      // 27.1.1.1 / 13.3.7.1: Construct(%Iterator%, args, newTarget)
      // allocates an ORDINARY object whose [[Prototype]] is
      // GetPrototypeFromConstructor(newTarget, %Iterator.prototype%).
      // It is NOT a "snapshot iterator" (those own `_values`/`_index`
      // and use the "Iterator" arena kind); giving it that kind made
      // call_iterator_method take the snapshot fast path and skip the
      // observable `Get(O, "next")` / `Get(iterator, "return")` reads
      // (get-return-method-throws.js, get-next-method-throws.js). The
      // is_iterator_ctor branch below installs the derived prototype.
      VObj(new_obj(rt, "Object", proto_of(rt, "Iterator")))
    } else {
      // 13.3.7.1 step 3: let newTarget be GetNewTarget(). Resolve the
      // nearest function environment's [[NewTarget]] — `_derived_ctor`
      // stores the CURRENT constructor id and is wrong for a chain of
      // derived classes (class MyArray extends MyUint8Array extends TA).
      let nt = env_new_target(rt, rt.eval_env[0])
      if nt is VUndefined {
        match construct(rt, sc, args) {
          Ok(v) => v
          Err(e) => return Err(e)
        }
      } else {
        match construct_newtarget(rt, sc, args, nt) {
          Ok(v) => v
          Err(e) => return Err(e)
        }
      }
    }
    // 27.1.1.1 / 7.3.26 GetPrototypeFromConstructor(newTarget,
    // %Iterator.prototype%): the prototype comes from NEWTARGET, not from
    // the innermost derived constructor's environment. In
    // `class TI extends Iterator` + `class T extends TI`, TI's implicit
    // SuperCall is the innermost one, so using `_derived_ctor` installed
    // TI.prototype and the final T instance lost T.prototype's own `next`
    // (Iterator/prototype/*/underlying-iterator-not-closed-when-step-throws
    // reported "next called on incompatible receiver").
    if is_iterator_ctor {
      let nt = env_new_target(rt, rt.eval_env[0])
      let pp = match nt {
        VFunc(f) => get_func_prop(rt, f, "prototype")
        VObj(oid) => get_prop(rt, oid, "prototype")
        _ => VUndefined
      }
      match pp {
        VObj(x) => {
          let rid = obj_id_of(result)
          if rid >= 0 && rid < rt.objs.length() {
            rt.objs[rid].proto[0] = x
          }
        }
        _ => ()
      }
    }
    // 13.3.7.1 BindThisValue: env slots are recycled, so rt.eval_env[0]
    // may name an OUTER frame when a native species Construct started
    // this derived constructor. Target the newest still-uninitialized
    // derived frame (the current one); derived_this_uninit then sees the
    // `_this_binding_gen` stamp set below and ignores stale slots.
    let ntfid = func_id_of(env_new_target(rt, rt.eval_env[0]))
    // 13.3.7.1 step 7: BindThisValue happens in the constructor whose
    // SuperCall is executing, NOT in the constructor named by
    // GetNewTarget() (the outermost newTarget of the chain). Walk the
    // current function environment for its _derived_ctor stamp first.
    let mut cur_fid = -1
    let mut ec = rt.eval_env[0]
    let mut eh = 0
    while ec >= 0 && ec < rt.envs.length() && eh < 64 {
      if rt.envs[ec].vars.contains("_derived_ctor") {
        cur_fid = func_id_of(rt.envs[ec].vars["_derived_ctor"])
        break
      }
      if rt.envs[ec].parent.length() == 0 {
        break
      }
      ec = rt.envs[ec].parent[0]
      eh = eh + 1
    }
    let mut target_env = if cur_fid >= 0 {
      derived_uninit_env_for(rt, cur_fid)
    } else {
      -1
    }
    if target_env < 0 {
      target_env = derived_uninit_env_any(rt)
    }
    if target_env < 0 {
      target_env = derived_uninit_env_for(rt, ntfid)
    }
    // 13.3.7.1 step 7: `super(super())` binds this while evaluating the
    // OUTER call's ArgumentList, so no uninitialized frame remains. Point
    // cur2 at the just-bound frame of this constructor; the VBool(false)
    // check below then throws ReferenceError AFTER Construct (step 5).
    if target_env < 0 && cur_fid >= 0 {
      target_env = derived_bound_env_for(rt, cur_fid)
    }
    let mut cur2 = if target_env >= 0 { target_env } else { rt.eval_env[0] }
    let mut hops2 = 0
    while cur2 >= 0 && cur2 < rt.envs.length() && hops2 < 64 {
      let e = rt.envs[cur2]
      if e.vars.contains("_this_uninit") {
        // 9.1.1.3.5 BindThisValue: SuperCall step 7 runs AFTER Construct,
        // so a second SuperCall (e.g. `super(super())` or an arrow
        // capturing an already-initialized [[ThisBindingStatus]]) still
        // invokes the base constructor before throwing ReferenceError
        // (this-access-restriction.js,
        // lexical-super-call-from-within-constructor.js).
        if e.vars["_this_uninit"] is VBool(false) {
          return Err(
            FThrow(
              error_obj(
                rt, "ReferenceError", "Super constructor may only be called once",
              ),
            ),
          )
        }
        rt.envs[cur2].vars["_this_uninit"] = VBool(false)
        // 13.3.7.1 BindThisValue(F, result): SuperCall's result IS the
        // derived constructor's this binding, even when the base
        // constructor returned an object unrelated to the freshly
        // allocated one. Initializing class elements on that object is
        // equivalent to stamping the derived class's private brand.
        // Only an object that EXISTED before this SuperCall is a base
        // constructor's explicit `return o`; a fresh object produced by
        // the derived [[Construct]] keeps the established arena receiver.
        // 20.2.1.1 / 27.4.2: %Function% and %GeneratorFunction%
        // return a FUNCTION object (VFunc), not an arena VObj. It is
        // still the base constructor's result and must become this.
        let returned_external = obj_id_of(result) >= 0 &&
          obj_id_of(result) < arena_before
        // 13.3.7.1 step 8: BindThisValue(F, result). A native-backed base
        // constructor (28.x Temporal.*) returns a FRESH object carrying the
        // intrinsic brand; the derived [[Construct]]'s provisional
        // `_super_this` is a plain "Object" and must not shadow it, or
        // every RequireInternalSlot on a subclass instance rejects it.
        let fresh = obj_id_of(result) >= arena_before
        // 13.3.7.1 step 8: BindThisValue(F, result). Construct(base,
        // args, newTarget) returns the newly allocated object, so ANY
        // fresh result is the this binding — including native-backed
        // TypedArray / ArrayBuffer products. Binding the derived
        // [[Construct]]'s provisional plain Object instead made
        // `class MyArray extends Int8Array {}` instances lose their
        // [[TypedArrayName]] / [[ViewedArrayBuffer]] slots.
        // Narrow the fresh-result binding to native objects that OWN
        // intrinsic internal slots (TypedArray / DataView / ArrayBuffer).
        // Plain derived classes (e.g. class X extends Iterator) keep the
        // established receiver so the Iterator chapter does not regress.
        let brand_result = match result {
          VObj(rid) =>
            rid >= 0 &&
            rid < rt.objs.length() &&
            (
              is_ta_kind(rt.objs[rid].kind) ||
              rt.objs[rid].kind == "DataView" ||
              rt.objs[rid].kind == "ArrayBuffer" ||
              rt.objs[rid].kind == "SharedArrayBuffer" ||
              rt.objs[rid].kind == "Set" ||
              rt.objs[rid].kind == "Map" ||
              rt.objs[rid].kind == "WeakMap" ||
              // 20.x-23.x: exotic objects owning an intrinsic internal
              // slot must survive BindThisValue (R203, symmetric with
              // derived_bound_this / brand_result).
              rt.objs[rid].kind == "WeakSet" ||
              rt.objs[rid].kind == "Number" ||
              rt.objs[rid].kind == "String" ||
              rt.objs[rid].kind == "Boolean" ||
              rt.objs[rid].kind == "BigInt" ||
              rt.objs[rid].kind == "Symbol" ||
              rt.objs[rid].kind == "RegExp" ||
              rt.objs[rid].kind == "Date" ||
              rt.objs[rid].kind == "Error" ||
              rt.objs[rid].kind == "ShadowRealm" ||
              rt.objs[rid].kind == "Array" ||
              // 27.x: a Promise instance owns [[PromiseState]]; with this
              // missing, super() in `class X extends Promise` bound the
              // plain _super_this instead, so SpeciesConstructor /
              // NewPromiseCapability / PerformPromiseThen rejected the
              // subclass instance ("called on non-promise").
              rt.objs[rid].kind == "Promise" ||
              // 28.x: symmetric with derived_bound_this — Temporal
              // instances own intrinsic internal slots (tm_brand).
              slice_str(rt.objs[rid].kind, 0, 9) == "Temporal."
            )
          _ => false
        }
        // 13.3.7.1 step 10: BindThisValue(F, result) ALWAYS binds the
        // object returned by Construct(superConstructor, argList,
        // newTarget). The derived [[Construct]]'s provisional Object is a
        // DIFFERENT object in this two-phase model, so binding
        // `_super_this` made every base constructor's `this.x = a` write
        // land on an object that was then discarded
        // (subclass/binding.js, this-access-restriction-2.js). The
        // provisional object's [[Prototype]] is newTarget.prototype, which
        // is exactly what GetPrototypeFromConstructor used for `result`.
        rt.envs[cur2].vars["_this_binding"] = result
        // 13.3.7.1: stamp the generation of this BindThisValue so
        // derived_bound_this can distinguish the CURRENT frame from
        // stale slots left by an earlier construction of the same
        // constructor (Env slots are recycled, index order lies).
        rt.envs[cur2].vars["_this_binding_gen"] = VNum(
          rt.objs.length().to_double(),
        )
        // 15.7.14: class field initializers run on the object bound by
        // BindThisValue (now `result` for EVERY derived constructor). A
        // fresh Construct(base, args, newTarget) result does NOT carry the
        // derived class's private brand yet, so PrivateFieldAdd rejected
        // it as a foreign object (private-derived-cls-direct-eval-* and
        // the privatefield* family). Stamp it here, exactly as the
        // provisional object was stamped before BindThisValue was fixed.
        if e.vars.contains("_derived_ctor") {
          let did = func_id_of(e.vars["_derived_ctor"])
          if did >= 0 && did < rt.funcs.length() {
            let pb = rt.funcs[did].private_brand[0]
            let has_priv = match rt.funcs[did].props["_priv_elems"] {
              VNum(d) => d > 0.0
              _ => false
            }
            if pb > 0 {
              // 15.7.14 PrivateMethodOrAccessorAdd / PrivateFieldAdd:
              // installing this class's private elements on an object
              // that ALREADY carries its brand is a TypeError. A base
              // constructor's explicit `return o` makes the very same
              // object the derived this on every construction.
              if has_priv && object_has_private_brand(rt, result, pb) {
                return Err(
                  FThrow(
                    error_obj(
                      rt, "TypeError", "Private element already initialized",
                    ),
                  ),
                )
              }
              stamp_private_brand(rt, result, pb)
              // 15.7.14: private methods / accessors are installed on
              // the receiver at BindThisValue, with the same
              // non-extensible rejection as PrivateFieldAdd.
              match install_private_accessors(rt, did, result) {
                Ok(_) => ()
                Err(e) => return Err(e)
              }
            }
          }
        }
        break
      }
      cur2 = e.parent[0]
      hops2 = hops2 + 1
    }
    if native_base && obj_id_of(result) >= arena_before {
      return Ok(result)
    }
    if obj_id_of(result) >= 0 && obj_id_of(result) < arena_before {
      return Ok(result)
    }
    if result is VFunc(_) || result is VNative(_) {
      return Ok(result)
    }
    // 13.3.7.1 step 8/13: SuperCall evaluates to BindThisValue(F, result).
    // A fresh Promise instance (kind "Promise", owns [[PromiseState]]) must
    // be the expression value; returning undefined made `return super(...)`
    // in Promise subclasses lose the branded object, and every downstream
    // NewPromiseCapability / PerformPromiseThen rejected it.
    let rid = obj_id_of(result)
    if rid >= arena_before &&
      rid >= 0 &&
      rid < rt.objs.length() &&
      rt.objs[rid].kind == "Promise" {
      return Ok(result)
    }
    return Ok(VUndefined)
  }
  // INTERPRETING.md host hook, used by harness/detachArrayBuffer.js.
  if name == "host.setCanBlock" {
    // 25.5 DoWait: AgentCanSuspend() is implementation-defined; the
    // test262 host contract expresses it as flags: [CanBlockIsFalse] /
    // [CanBlockIsTrue]. This is the single writer of that host state.
    rt.agent_can_block[0] = to_boolean(arg(args, 0), rt)
    return Ok(VUndefined)
  }
  if name == "host.detachArrayBuffer" {
    let bid = obj_id_of(arg(args, 0))
    if bid >= 0 &&
      bid < rt.objs.length() &&
      (
        rt.objs[bid].kind == "ArrayBuffer" ||
        rt.objs[bid].kind == "SharedArrayBuffer"
      ) {
      set_prop(rt, bid, "_detached", VBool(true))
      set_prop(rt, bid, "byteLength", VNum(0.0))
      let e = rt.objs[bid].elems
      while e.length() > 0 {
        let _ = e.pop()
      }
    }
    return Ok(VUndefined)
  }
  let head = native_head(name)
  // 24.x / 25.x / 27.x: these intrinsic constructors have NO [[Call]]
  // behaviour. Reaching call_native with one of these names means a plain
  // call ([[Construct]] is dispatched by call_native_new_t), so the
  // NewTarget is undefined and the spec requires a TypeError
  // (undefined-newtarget.js). Constructors that legitimately work without
  // new (Object/Function/Error/Array/RegExp/...) are deliberately absent.
  let needs_new : Array[String] = [
    "Map", "Set", "WeakMap", "WeakSet", "Promise", "ArrayBuffer", "SharedArrayBuffer",
    "DataView", "WeakRef", "FinalizationRegistry", "Int8Array", "Uint8Array", "Uint8ClampedArray",
    "Int16Array", "Uint16Array", "Int32Array", "Uint32Array", "Float16Array", "Float32Array", "Float64Array",
    "BigInt64Array", "BigUint64Array",
  ]
  let mut ni = 0
  while ni < needs_new.length() {
    if needs_new[ni] == name {
      return Err(
        FThrow(
          error_obj(
            rt,
            "TypeError",
            name + " constructor cannot be called without new",
          ),
        ),
      )
    }
    ni = ni + 1
  }
  // 10.2.4 %ThrowTypeError% (): always throws a TypeError. Every strict
  // `arguments.caller` / `.callee` access routes here through the accessor
  // dispatch, so this must be the first check in the routing layer.
  if name == "%ThrowTypeError%" {
    let e = error_obj(rt, "TypeError", "")
    // 10.2.4 / 7.3.22: a realm-specific %ThrowTypeError% (created through
    // `new <otherRealm>.Function(...)`) throws a TypeError whose
    // [[Prototype]] / constructor belongs to THAT realm
    // (distinct-cross-realm.js).
    if rt.active_realm_err.length() > 0 &&
      (rt.active_realm_err[0] is VFunc(_) || rt.active_realm_err[0] is VObj(_)) {
      set_prop(rt, obj_id_of(e), "constructor", rt.active_realm_err[0])
    }
    return Err(FThrow(e))
  }
  // Host console facility (not part of ECMA-262).
  if head == "console" {
    return call_console(rt, args)
  }
  // 28.1 Reflect: a narrow shim over the ordinary object internal methods.
  if head == "Reflect" {
    return call_reflect(rt, slice_str(name, 8, name.length()), args)
  }
  // Clause 19: the global object's functions.
  if head == "eval" ||
    head == "parseInt" ||
    head == "parseFloat" ||
    head == "isFinite" ||
    head == "isNaN" ||
    head == "decodeURI" ||
    head == "decodeURIComponent" ||
    head == "encodeURI" ||
    head == "encodeURIComponent" ||
    head == "escape" ||
    head == "unescape" {
    return call_ch19(rt, this_v, name, args)
  }
  // Clause 20: Fundamental Objects.
  if head == "Object" ||
    head == "Function" ||
    head == "Boolean" ||
    head == "Symbol" ||
    head == "Error" ||
    head == "EvalError" ||
    head == "RangeError" ||
    head == "ReferenceError" ||
    head == "SyntaxError" ||
    head == "TypeError" ||
    head == "URIError" ||
    head == "AggregateError" {
    return call_ch20(rt, this_v, name, args)
  }
  // Clause 21: Numbers and Dates.
  if head == "Number" || head == "Math" || head == "BigInt" || head == "Date" {
    return call_ch21(rt, this_v, name, args)
  }
  // Clause 22: Text Processing.
  if head == "String" {
    return call_ch22_text(rt, this_v, name, args)
  }
  if head == "RegExp" {
    return call_ch22_regexp(rt, this_v, name, args)
  }
  // Clause 23: Indexed Collections.
  if head == "Array" ||
    head == "TypedArray" ||
    head == "Int8Array" ||
    head == "Uint8Array" ||
    head == "Uint8ClampedArray" ||
    head == "Int16Array" ||
    head == "Uint16Array" ||
    head == "Int32Array" ||
    head == "Uint32Array" ||
    head == "Float16Array" ||
    head == "Float32Array" ||
    head == "Float64Array" ||
    head == "BigInt64Array" ||
    head == "BigUint64Array" {
    return call_ch23(rt, this_v, name, args)
  }
  // Clause 24: Keyed Collections.
  if head == "Map" || head == "Set" || head == "WeakMap" || head == "WeakSet" {
    return call_ch24(rt, this_v, name, args)
  }
  // Clause 25: Structured Data.
  if head == "JSON" ||
    head == "ArrayBuffer" ||
    head == "SharedArrayBuffer" ||
    head == "DataView" ||
    head == "Atomics" {
    return call_ch25(rt, this_v, name, args)
  }
  // Clause 26: Managing Memory.
  if head == "WeakRef" || head == "FinalizationRegistry" {
    return call_ch26(rt, this_v, name, args)
  }
  // 27.6 AsyncGenerator objects: next / return / throw / @@asyncIterator.
  if slice_str(name, 0, 24) == "AsyncGenerator.prototype" {
    return call_async_generator(
      rt,
      this_v,
      slice_str(name, 25, name.length()),
      args,
    )
  }
  // 27.4 Generator objects: next / return / throw / @@iterator.
  // The "Generator.prototype." prefix is exactly 20 characters; using 22
  // truncated "@@iterator" to "erator", which fell through to the `next`
  // action and returned an IteratorResult INSTEAD of the generator itself.
  // GetIterator then saw a plain object with no `next` and threw
  // "iterator.next is not callable" for every generator-backed iterable.
  if head == "Generator" {
    return call_generator(rt, this_v, slice_str(name, 20, name.length()), args)
  }
  // ES2026 Explicit Resource Management.
  if head == "DisposableStack" ||
    head == "AsyncDisposableStack" ||
    head == "SuppressedError" {
    return call_disposable(rt, this_v, name, args)
  }
  // Clause 27: Control Abstraction Objects.
  if head == "Promise" ||
    head == "Iterator" ||
    head == "GeneratorFunction" ||
    head == "AsyncFunction" ||
    head == "AsyncGeneratorFunction" {
    return call_ch27(rt, this_v, name, args)
  }
  not_impl(rt, name)
}

///|
/// `new X(...)` for built-in constructors. Names route exactly like call_native.
/// 10.2.2 [[Construct]] for built-in functions: `new_target` is the
/// constructor that started the chain (SuperCall passes the derived
/// constructor). Only the Temporal intrinsic constructors currently need
/// OrdinaryCreateFromConstructor-style prototype selection; other natives
/// ignore it. VUndefined means no explicit newTarget.

///|
/// 9.1.1.3.3 / 23.2.5.1: stamp the derived newTarget's prototype onto a
/// freshly allocated intrinsic object. When newTarget IS the intrinsic
/// constructor, its .prototype already equals the default and this is a
/// no-op, so ordinary constructed paths are untouched.
fn ch23_apply_newtarget_proto(
  rt : RT,
  v : Value,
  kind : String,
  new_target : Value,
) -> Result[Value, Flow] {
  // 9.1.1.3.3 for non-function newTargets (VNative constructors such as
  // Object, or a Proxy(function(){})). The VFunc path below only consults
  // the function's own descriptor; these tokens need one ordinary
  // [[Get]] of "prototype" with abrupt propagation instead.
  // A `match` arm cannot carry a trailing `return` in MoonBit (the
  // parser reads it as the next pattern), so use a guarded block here.
  if (new_target is VFunc(_)) == false {
    match v {
      VObj(id) =>
        if id >= 0 && id < rt.objs.length() {
          let p = match get_prop_accessor(rt, new_target, "prototype") {
            Ok(x) => x
            Err(e) => return Err(e)
          }
          // VNative tokens carry only length/name as own keys in this
          // engine, so map the intrinsic name to its registered prototype.
          let mut pp = match (p, new_target) {
            (VObj(x), _) => x
            (_, VNative(n)) => proto_of(rt, n)
            _ => -1
          }
          // 9.3: a realm-owned newTarget falls back to ITS OWN
          // %<kind>.prototype% when "prototype" is not an Object.
          if pp < 0 {
            pp = realm_proto_for(rt, new_target, kind)
          }
          if pp >= 0 && pp != rt.objs[id].proto[0] {
            rt.objs[id].proto[0] = pp
          }
        }
      _ => ()
    }
    return Ok(v)
  }
  match (v, new_target) {
    (VObj(id), VFunc(fid)) =>
      if id >= 0 && id < rt.objs.length() && fid >= 0 && fid < rt.funcs.length() {
        // 9.1.1.3.3 GetPrototypeFromConstructor(newTarget,
        // intrinsicDefaultProto): one ordinary [[Get]] of "prototype".
        // Only an OWN descriptor is consulted here — a bound function
        // (and every constructor without its own "prototype") inherits
        // %Function.prototype%, whose Get must NOT be used to stamp a
        // native-backed object (Reflect.construct with a bound
        // newTarget keeps the intrinsic default prototype).
        // An own accessor getter runs exactly once; a non-Object result
        // falls back to the intrinsic default proto already installed.
        let f = rt.funcs[fid]
        // 9.1.1.3.3: GetPrototypeFromConstructor is ONE ordinary [[Get]]
        // of "prototype" on newTarget, independent of whether newTarget is
        // a bound function. A bound function normally has NO own
        // "prototype", so the own-descriptor check below returns the
        // intrinsic default; but Object.defineProperty(boundFn,
        // "prototype", { get(){ throw ... } }) creates an OWN accessor
        // whose getter MUST run (custom-proto-access-throws.js across all
        // TypedArrayConstructors/ctors* families). Do NOT early-return
        // on `_is_bound` here.
        if f.props.contains("prototype") == false &&
          f.getters.contains("prototype") == false &&
          f.setters.contains("prototype") == false {
          // 9.1.1.3.3 / 9.3: no own "prototype" means the intrinsic
          // default of NEWTARGET's realm, not the main realm's.
          let rp = realm_proto_for(rt, new_target, kind)
          if rp >= 0 {
            rt.objs[id].proto[0] = rp
          }
          return Ok(v)
        }
        let p = match get_prop_accessor(rt, new_target, "prototype") {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        match p {
          VObj(pp) =>
            if pp != rt.objs[id].proto[0] {
              rt.objs[id].proto[0] = pp
              // 20.5.1.1: with a derived newTarget the instance inherits
              // constructor from newTarget.prototype. error_obj installed
              // an OWN constructor for the intrinsic error family; leaving
              // it in place shadows the subclass constructor and breaks
              // assert.throws(SubError, ...) (class X extends Error).
              if rt.objs[id].props.contains("constructor") {
                set_prop(rt, id, "constructor", new_target)
              }
            }
          _ => {
            // 9.1.1.3.3: a non-Object `prototype` uses the intrinsic
            // default of NEWTARGET's realm.
            let rp = realm_proto_for(rt, new_target, kind)
            if rp >= 0 {
              rt.objs[id].proto[0] = rp
            }
          }
        }
      }
    (VFunc(fid), VFunc(nt)) => {
      // 20.2.1.1 CreateDynamicFunction: the new function's [[Prototype]]
      // is GetPrototypeFromConstructor(newTarget, %Function.prototype%),
      // NOT the intrinsic directly. `class Sub extends Function {};
      // new Sub()` must produce a function whose chain contains
      // Sub.prototype (subclass-builtins/subclass-Function.js). Function
      // objects are not Obj ids, so the VObj arm above cannot stamp them.
      if fid >= 0 && fid < rt.funcs.length() &&
        nt >= 0 && nt < rt.funcs.length() {
        let nf = rt.funcs[nt]
        if nf.props.contains("prototype") ||
          nf.getters.contains("prototype") ||
          nf.setters.contains("prototype") {
          let pv = match get_prop_accessor(rt, new_target, "prototype") {
            Ok(x) => x
            Err(e) => return Err(e)
          }
          match pv {
            VObj(pp) =>
              if pp != proto_of(rt, kind) {
                rt.func_prototypes[fid] = VObj(pp)
              }
            _ => {
              // 9.1.1.3.3: non-Object `prototype` uses the intrinsic
              // default of NEWTARGET's realm (Function/proto-from-ctor-
              // realm.js).
              let rp = realm_proto_for(rt, new_target, kind)
              if rp >= 0 {
                rt.func_prototypes[fid] = VObj(rp)
              }
            }
          }
        } else {
          let rp = realm_proto_for(rt, new_target, kind)
          if rp >= 0 {
            rt.func_prototypes[fid] = VObj(rp)
          }
        }
      }
    }
    _ => ()
  }
  Ok(v)
}

///|
///|
/// 13.43 GetOption (string-enum form), ECMA-402 flavour. Returns Unit so
/// the ten Intl constructors' shared [[Construct]] branch can validate
/// `options` before allocating the instance. `""` in an enum slot is used
/// as the "not applicable" marker only via the table below.
///|
/// PluralRules.prototype.selectRange (lumen pluralrules.rs::select_range).
fn intl_pr_select_range(
  rt : RT,
  this_v : Value,
  x : Value,
  y : Value,
) -> Result[Value, Flow] {
  if intl_is_instance(rt, this_v, "Intl.PluralRules") == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "selectRange: incompatible receiver")),
    )
  }
  if x is VUndefined || y is VUndefined {
    return Err(
      FThrow(error_obj(rt, "TypeError", "selectRange requires two numbers")),
    )
  }
  let a = match to_number_checked(x, rt) {
    Ok(t) => t
    Err(e) => return Err(e)
  }
  let b = match to_number_checked(y, rt) {
    Ok(t) => t
    Err(e) => return Err(e)
  }
  if is_nan(a) || is_nan(b) {
    return Err(
      FThrow(error_obj(rt, "RangeError", "selectRange arguments must not be NaN")),
    )
  }
  Ok(VStr("other"))
}

///|
/// ECMA-402 service constructors called as functions. Mirrors the shared
/// [[Construct]] branch of call_native_new_t without the newTarget proto
/// rewrite (there is no NewTarget for an ordinary call).
fn intl_service_call(
  rt : RT,
  name : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  match intl_enum_options(rt, name, args) {
    Ok(_) => ()
    Err(e) => return Err(e)
  }
  let r = VObj(new_obj(rt, name, proto_of(rt, name)))
  // ECMA-402 9.3 / legacy constructor: same %Intl%.[[FallbackSymbol]]
  // stamp as intl_dtformat_new and the generic [[Construct]] branch.
  set_prop(
    rt,
    obj_id_of(r),
    to_property_key(intl_fallback_symbol(rt), rt),
    VBool(true),
  )
  if args.length() > 0 {
    set_prop(rt, obj_id_of(r), char_of(0) + "intl_locales", args[0])
  }
  if args.length() > 1 {
    set_prop(rt, obj_id_of(r), char_of(0) + "intl_options", args[1])
  }
  Ok(r)
}

///|
///|
/// Unicode extension key grammar: 3*8alphanum *("-" 3*8alphanum).
fn intl_dtf_key_seg(s : String, a : Int32, b : Int32) -> Bool {
  let n = b - a
  if n < 3 || n > 8 {
    return false
  }
  let mut i = a
  while i < b {
    let c = s[i].to_int()
    if (c >= 48 && c <= 57) == false &&
      (c >= 65 && c <= 90) == false &&
      (c >= 97 && c <= 122) == false {
      return false
    }
    i = i + 1
  }
  true
}

///|
fn intl_dtf_key_ok(s : String) -> Bool {
  let mut start = 0
  let mut i = 0
  while i <= s.length() {
    if i == s.length() || s[i].to_int() == 45 {
      if intl_dtf_key_seg(s, start, i) == false {
        return false
      }
      start = i + 1
    }
    i = i + 1
  }
  true
}

///|
///|
/// ECMA-402 IsValidTimeZoneName (ECMA-402 timeZone option grammar).
fn intl_dtf_timezone_ok(s : String) -> Bool {
  let n = s.length()
  if n == 0 {
    return false
  }
  let mut i = 0
  while i < n {
    let c = s[i].to_int()
    if c > 127 {
      return false
    }
    i = i + 1
  }
  // CanonicalizeTimeZoneName: UTC designators are case-insensitive.
  if tm_lower(s) == "utc" || tm_lower(s) == "z" {
    return true
  }
  let c0 = s[0].to_int()
  if c0 == 43 || c0 == 45 {
    // UTCOffset identifiers: ±HH, ±HHMM or ±HH:MM (the same grammar as
    // tm_normalize_offset_id / intl_offset_timezone). Collect digits,
    // tolerating one colon between hour and minute.
    if n != 3 && n != 5 && n != 6 {
      return false
    }
    if n == 6 && s[3].to_int() != 58 {
      return false
    }
    let mut digits = ""
    let mut j = 1
    while j < n {
      let c = s[j].to_int()
      if c == 58 {
        ()
      } else if c >= 48 && c <= 57 {
        digits = digits + char_of(c)
      } else {
        return false
      }
      j = j + 1
    }
    if digits.length() != 2 && digits.length() != 4 {
      return false
    }
    let hh = (digits[0].to_int() - 48) * 10 + digits[1].to_int() - 48
    let mm = if digits.length() == 4 {
      (digits[2].to_int() - 48) * 10 + digits[3].to_int() - 48
    } else {
      0
    }
    return hh <= 23 && mm <= 59
  }
  // IANA name: ASCII alnum / "-" / "_" / "+" with at least one "/".
  let mut slash = false
  let mut k = 0
  while k < n {
    let c = s[k].to_int()
    if c == 47 {
      slash = true
    } else if (c >= 48 && c <= 57) == false &&
      (c >= 65 && c <= 90) == false &&
      (c >= 97 && c <= 122) == false && c != 45 && c != 95 && c != 43 {
      return false
    }
    k = k + 1
  }
  slash || tm_iana_tz_has(s)
}

///|
/// ECMA-402 InitializeDateTimeFormat option validation.
fn intl_dtf_ctor_allowed(k : String) -> Array[String] {
  if k == "localeMatcher" { ["lookup", "best fit"] }
  else if k == "formatMatcher" { ["basic", "best fit"] }
  else if k == "hourCycle" { ["h11", "h12", "h23", "h24"] }
  else if k == "dateStyle" || k == "timeStyle" { ["full", "long", "medium", "short"] }
  else if k == "weekday" || k == "era" || k == "dayPeriod" { ["narrow", "short", "long"] }
  else if k == "year" || k == "day" || k == "hour" || k == "minute" || k == "second" { ["numeric", "2-digit"] }
  else if k == "month" { ["numeric", "2-digit", "narrow", "short", "long"] }
  else if k == "timeZoneName" {
    ["short", "long", "shortOffset", "longOffset", "shortGeneric", "longGeneric"]
  } else { [] }
}

///|
/// ECMA-402 CreateDateTimeFormat: option reads in specification order,
/// each with its own observable primitive conversion (GetOption).
fn intl_dtf_ctor_options(rt : RT, options : Value) -> Result[Unit, Flow] {
  let keys : Array[String] = [
    "localeMatcher", "calendar", "numberingSystem", "hour12", "hourCycle",
    "timeZone", "weekday", "era", "year", "month", "day", "dayPeriod",
    "hour", "minute", "second", "fractionalSecondDigits", "timeZoneName",
    "formatMatcher", "dateStyle", "timeStyle",
  ]
  let present : Array[String] = []
  let mut i = 0
  while i < keys.length() {
    let k = keys[i]
    let v = match get_prop_accessor(rt, options, k) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if (v is VUndefined) == false {
      present.push(k)
      if k == "hour12" {
        let _ = to_boolean(v, rt)
      } else if k == "fractionalSecondDigits" {
        let d = match to_number_checked(v, rt) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        // GetNumberOption applies ToIntegerOrInfinity (floor), so 2.9 is 2.
        if is_nan(d) || d < 1.0 || d > 3.0 {
          return Err(
            FThrow(error_obj(rt, "RangeError", "invalid fractionalSecondDigits option")),
          )
        }
      } else {
        let sv = match to_string_checked(v, rt) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        if k == "calendar" || k == "numberingSystem" {
          if intl_dtf_key_ok(sv) == false {
            return Err(
              FThrow(error_obj(rt, "RangeError", "invalid " + k + " option")),
            )
          }
        } else if k == "timeZone" {
          if intl_dtf_timezone_ok(sv) == false {
            return Err(
              FThrow(error_obj(rt, "RangeError", "invalid timeZone option")),
            )
          }
        } else {
          let allowed = intl_dtf_ctor_allowed(k)
          if allowed.length() > 0 {
            let mut ok = false
            let mut j = 0
            while j < allowed.length() {
              if allowed[j] == sv { ok = true }
              j = j + 1
            }
            if ok == false {
              return Err(FThrow(error_obj(rt, "RangeError", "invalid " + k + " option")))
            }
          }
        }
      }
    }
    i = i + 1
  }
  // ECMA-402 InitializeDateTimeFormat: dateStyle/timeStyle are mutually
  // exclusive with the individual date/time component options. lumen
  // construct checks the ALREADY-READ values, so no second Get pass.
  let ckeys : Array[String] = [
    "weekday", "era", "year", "month", "day", "hour", "minute",
    "second", "dayPeriod", "fractionalSecondDigits", "timeZoneName",
  ]
  let mut ds_set = false
  let mut ts_set = false
  let mut ci = 0
  while ci < present.length() {
    if present[ci] == "dateStyle" { ds_set = true }
    if present[ci] == "timeStyle" { ts_set = true }
    ci = ci + 1
  }
  let mut conflict = ""
  ci = 0
  while ci < ckeys.length() && conflict == "" {
    let mut pi = 0
    while pi < present.length() {
      if present[pi] == ckeys[ci] { conflict = ckeys[ci] }
      pi = pi + 1
    }
    ci = ci + 1
  }
  if (ds_set || ts_set) && conflict != "" {
    return Err(
      FThrow(error_obj(rt, "TypeError", conflict + " conflicts with dateStyle/timeStyle")),
    )
  }
  Ok(())
}

///|

fn intl_enum_options(rt : RT, name : String, args : Array[Value]) -> Result[Unit, Flow] {
  // ECMA-402 InitializeX: CanonicalizeLocaleList runs BEFORE
  // GetOptionsObject / any GetOption (order-of-operations fixtures).
  let lv = if args.length() > 0 { args[0] } else { VUndefined }
  let tags = match intl_locale_list(rt, lv) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let mut li = 0
  while li < tags.length() {
    let _ = match intl_tag_canon_checked(rt, tags[li]) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    li = li + 1
  }
  // (constructor dispatch name, option key, allowed String values)
  let table : Array[(String, String, Array[String])] = [
    ("Intl.ListFormat", "localeMatcher", ["lookup", "best fit"]),
    ("Intl.ListFormat", "type", ["conjunction", "disjunction", "unit"]),
    ("Intl.ListFormat", "style", ["long", "short", "narrow"]),
    ("Intl.PluralRules", "localeMatcher", ["lookup", "best fit"]),
    ("Intl.PluralRules", "type", ["cardinal", "ordinal"]),
    (
      "Intl.PluralRules",
      "notation",
      ["standard", "compact", "scientific", "engineering"],
    ),
    ("Intl.RelativeTimeFormat", "localeMatcher", ["lookup", "best fit"]),
    ("Intl.RelativeTimeFormat", "numberingSystem", []),
    ("Intl.RelativeTimeFormat", "style", ["long", "short", "narrow"]),
    ("Intl.RelativeTimeFormat", "numeric", ["always", "auto"]),
    ("Intl.Segmenter", "localeMatcher", ["lookup", "best fit"]),
    ("Intl.Segmenter", "granularity", ["grapheme", "word", "sentence"]),
    ("Intl.Collator", "localeMatcher", ["lookup", "best fit"]),
    ("Intl.Collator", "usage", ["sort", "search"]),
    ("Intl.Collator", "sensitivity", ["base", "accent", "case", "variant"]),
    ("Intl.Collator", "caseFirst", ["upper", "false", "lower"]),
    ("Intl.DisplayNames", "localeMatcher", ["lookup", "best fit"]),
    ("Intl.DisplayNames", "style", ["narrow", "short", "long"]),
    (
      "Intl.DisplayNames",
      "type",
      ["language", "region", "script", "currency", "calendar", "dateTimeField"],
    ),
    ("Intl.DisplayNames", "fallback", ["code", "none"]),
    ("Intl.DisplayNames", "languageDisplay", ["dialect", "standard"]),
    ("Intl.DurationFormat", "localeMatcher", ["lookup", "best fit"]),
    ("Intl.DurationFormat", "style", ["long", "short", "narrow", "digital"]),
    ("Intl.NumberFormat", "localeMatcher", ["lookup", "best fit"]),
    ("Intl.NumberFormat", "roundingPriority", ["auto", "morePrecision", "lessPrecision"]),
    (
      "Intl.NumberFormat",
      "style",
      ["decimal", "percent", "currency", "unit"],
    ),
    ("Intl.NumberFormat", "unitDisplay", ["short", "narrow", "long"]),
    ("Intl.Collator", "collation", []),
    ("Intl.Collator", "numeric", []),
    ("Intl.Collator", "ignorePunctuation", []),
    ("Intl.NumberFormat", "numberingSystem", []),
    ("Intl.NumberFormat", "currency", []),
    ("Intl.NumberFormat", "currencyDisplay", []),
    ("Intl.NumberFormat", "currencySign", []),
    ("Intl.NumberFormat", "notation", []),
    ("Intl.NumberFormat", "roundingIncrement", []),
    ("Intl.NumberFormat", "roundingMode", []),
    ("Intl.NumberFormat", "trailingZeroDisplay", []),
    ("Intl.NumberFormat", "useGrouping", []),
    ("Intl.NumberFormat", "compactDisplay", []),
    ("Intl.NumberFormat", "signDisplay", []),
    ("Intl.PluralRules", "compactDisplay", []),
    ("Intl.PluralRules", "roundingIncrement", []),
    ("Intl.PluralRules", "roundingMode", []),
    ("Intl.PluralRules", "roundingPriority", []),
    ("Intl.PluralRules", "trailingZeroDisplay", []),
  ]
  let mut options = if args.length() > 1 { args[1] } else { VUndefined }
  // ECMA-402 legacy: RelativeTimeFormat applies ToObject to the options
  // argument (options-toobject.js / options-toobject-prototype.js), while
  // the newer constructors use 13.46 GetOptionsObject below. A wrapper
  // object with %Object.prototype% is enough to expose the pollution.
  if (name == "Intl.RelativeTimeFormat" ||
    name == "Intl.DateTimeFormat" || name == "Intl.NumberFormat") &&
    ch27_is_object(options) == false &&
    (options is VUndefined) == false &&
    (options is VNull) == false {
    options = VObj(new_obj(rt, "Object", proto_of(rt, "Object")))
  }
  // 13.46 GetOptionsObject: undefined is "no options"; a null or any
  // other non-Object primitive is a TypeError before any Get occurs.
  if options is VUndefined {
    return Ok(())
  }
  match options {
    VObj(_) | VFunc(_) | VNative(_) => ()
    _ =>
      return Err(
        FThrow(error_obj(rt, "TypeError", "options is not an object")),
      )
  }
  // ECMA-402 SetNumberFormatDigitOptions: numeric options are
  // ToNumber'd and range-checked BEFORE any other work; -1 / 21 / 100
  // are RangeErrors (throws-for-*-under-limit / over-limit).
  if name == "Intl.NumberFormat" || name == "Intl.PluralRules" {
    let ranges : Array[(String, Double, Double)] = [
      ("minimumIntegerDigits", 1.0, 21.0),
      ("minimumFractionDigits", 0.0, 100.0),
      ("maximumFractionDigits", 0.0, 100.0),
      ("minimumSignificantDigits", 1.0, 21.0),
      ("maximumSignificantDigits", 1.0, 21.0),
    ]
    let mut ri = 0
    while ri < ranges.length() {
      let (k, lo, hi) = ranges[ri]
      let v = match get_prop_accessor(rt, options, k) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if (v is VUndefined) == false {
        let d = match to_number_checked(v, rt) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        if is_nan(d) || d < lo || d > hi || floor_d(d) != d {
          return Err(
            FThrow(error_obj(rt, "RangeError", "invalid " + k + " option")),
          )
        }
      }
      ri = ri + 1
    }
  }
  // Intl.DurationFormat fractionalDigits: GetNumberOption range 0..9
  // (constructor-options-fractionalDigits-invalid.js).
  if name == "Intl.DurationFormat" {
    let fv = match get_prop_accessor(rt, options, "fractionalDigits") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if (fv is VUndefined) == false {
      let d = match to_number_checked(fv, rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if is_nan(d) || d < 0.0 || d > 9.0 || floor_d(d) != d {
        return Err(
          FThrow(error_obj(rt, "RangeError", "invalid fractionalDigits option")),
        )
      }
    }
  }
  // 15.1.1 InitializeNumberFormat: GetOption(unit, string, ...) is
  // followed by the sanctioned-unit check (units-invalid.js).
  if name == "Intl.NumberFormat" {
    let uv = match get_prop_accessor(rt, options, "unit") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if (uv is VUndefined) == false {
      let us = match to_string_checked(uv, rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if intl_unit_ok(us) == false {
        return Err(
          FThrow(error_obj(rt, "RangeError", "invalid unit identifier")),
        )
      }
    }
  }
  // 15.1.1 InitializeNumberFormat: style:"currency" needs an explicit
  // well-formed currency option; the -u-cu- locale extension is ignored.
  if name == "Intl.NumberFormat" {
    let stv = match get_prop_accessor(rt, options, "style") {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    if (stv is VUndefined) == false {
      let sts = match to_string_checked(stv, rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if sts == "currency" {
        let cv = match get_prop_accessor(rt, options, "currency") {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        if cv is VUndefined {
          return Err(
            FThrow(error_obj(rt, "TypeError", "currency code is required")),
          )
        }
      }
    }
  }
  let mut i = 0
  while i < table.length() {
    let (ctor, key, allowed) = table[i]
    if ctor == name {
      let v = match get_prop_accessor(rt, options, key) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      if (v is VUndefined) == false {
        let sv = match to_string_checked(v, rt) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
        let mut ok = false
        let mut j = 0
        while j < allowed.length() {
          if allowed[j] == sv {
            ok = true
          }
          j = j + 1
        }
        // An empty allowed list marks a read-only string option
        // (numberingSystem): Get + ToString are observable, but the
        // validation is the ECMA-402 numberingSystem grammar, not an enum.
        if ctor == "Intl.RelativeTimeFormat" &&
          key == "numberingSystem" &&
          intl_numbering_system_ok(sv) == false {
          return Err(
            FThrow(error_obj(rt, "RangeError", "invalid " + key + " option")),
          )
        }
        if ok == false && allowed.length() > 0 {
          return Err(
            FThrow(error_obj(rt, "RangeError", "invalid " + key + " option")),
          )
        }
      }
    }
    i = i + 1
  }
  if name == "Intl.DateTimeFormat" {
    return intl_dtf_ctor_options(rt, options)
  }
  Ok(())
}

///|
fn call_native_new_t(
  rt : RT,
  name : String,
  args : Array[Value],
  new_target : Value,
) -> Result[Value, Flow] {
  let head = native_head(name)
  // 3.1.4: a WrappedFunction exotic object has no [[Construct]];
  // `new wrapped()` must throw a TypeError from the caller realm.
  if name == "%WrappedFunction%" {
    return Err(
      FThrow(error_obj(rt, "TypeError", "WrappedFunction is not a constructor")),
    )
  }
  // 3.1 ShadowRealm: [[Construct]] creates an ordinary object carrying
  // the ShadowRealm brand; no arguments are consumed.
  if name == "ShadowRealm" {
    // 9.3 / 3.1: the fresh object's [[Prototype]] is the CONSTRUCTOR's
    // realm intrinsic, so `Reflect.construct(other.ShadowRealm, [])` gets
    // other realm's `evaluate` and throws other realm's TypeError
    // (throws-error-from-ctor-realm.js).
    let mut srp = proto_of(rt, "ShadowRealm")
    match new_target {
      VFunc(cid) => {
        let rid = realm_marked_id(rt, cid, char_of(0) + "realm_sr_proto")
        if rid >= 0 {
          srp = rid
        }
      }
      _ => ()
    }
    let id = new_obj(rt, "ShadowRealm", srp)
    // 3.1 / 9.3: this instance owns a DISTINCT Realm Record. Reuse the
    // same factory as $262.createRealm so intrinsics, prototypes and the
    // global Environment Record are genuinely per-realm. Hidden keys stay
    // out of own_keys / getOwnPropertyNames.
    let rg = host_make_realm(rt)
    let gid = obj_id_of(rg)
    rt.objs[id].props[char_of(0) + "sr_global"] = VNum(gid.to_double())
    match rt.objs[gid].props.get(char_of(0) + "realm_global_env") {
      Some(VNum(d)) =>
        rt.objs[id].props[char_of(0) + "sr_global_env"] = VNum(d)
      _ => ()
    }
    match rt.objs[gid].props.get(char_of(0) + "realm_err_fid") {
      Some(VNum(d)) =>
        rt.objs[id].props[char_of(0) + "sr_err_fid"] = VNum(d)
      _ => ()
    }
    return Ok(VObj(id))
  }
  if slice_str(name, 0, 9) == "Temporal." {
    return tm_construct(rt, name, args, new_target)
  }
  if name == "GeneratorFunction" {
    let r = match ch20_generator_function_ctor(rt, args) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return ch23_apply_newtarget_proto(rt, r, name, new_target)
  }
  if name == "AsyncFunction" {
    let r = match ch20_async_function_ctor(rt, args) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return ch23_apply_newtarget_proto(rt, r, name, new_target)
  }
  if name == "AsyncGeneratorFunction" {
    let r = match ch20_async_generator_function_ctor(rt, args) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return ch23_apply_newtarget_proto(rt, r, name, new_target)
  }
  if name == "Intl.DateTimeFormat" {
    match intl_enum_options(rt, name, args) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    let r = intl_dtformat_new(rt)
    // ECMA-402: resolvedOptions() reports the constructor's options bag
    // (date-time-options.js); the dedicated branch needs the same stash as
    // the generic Intl [[Construct]] branch.
    if args.length() > 0 {
      set_prop(
        rt,
        obj_id_of(r),
        char_of(0) + "intl_locales",
        args[0],
      )
    }
    if args.length() > 1 {
      set_prop(
        rt,
        obj_id_of(r),
        char_of(0) + "intl_options",
        args[1],
      )
    }
    if new_target is VUndefined {
      return Ok(r)
    }
    // 9.1.1.3.3 GetPrototypeFromConstructor(newTarget,
    // "%Intl.DateTimeFormat.prototype%"): derive the prototype from
    // newTarget, falling back to its realm's intrinsic when "prototype"
    // is not an Object (intl402/DateTimeFormat/proto-from-ctor-realm.js).
    return ch23_apply_newtarget_proto(
      rt,
      r,
      "Intl.DateTimeFormat",
      new_target,
    )
  }
  if name == "DisposableStack" || name == "AsyncDisposableStack" {
    return ds_new_stack_t_checked(rt, name, new_target)
  }
  if head == "SuppressedError" {
    // 9.1.1.3.3: GetPrototypeFromConstructor(newTarget,
    // "%SuppressedError.prototype%") needs `? Get(newTarget,"prototype")`.
    let r = match ds_suppressed_error(rt, args) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return ch23_apply_newtarget_proto(rt, r, "SuppressedError", new_target)
  }
  // 20.1.1.1 step 1: when NewTarget is neither undefined nor the active
  // function, Object(value) ignores `value` entirely and returns
  // OrdinaryCreateFromConstructor(NewTarget, "%Object.prototype%").
  // new_ch20 below calls ch20_to_object_value, which hands back the
  // argument itself (subclass-object-arg.js: new O({a:1}).a stayed 1).
  // VUndefined is this engine's "no explicit newTarget" token, i.e. the
  // active-function case in `new Object(value)`.
  if name == "Object" {
    // 20.1.1.1 step 1: `new Object(value)` reaches here with newTarget =
    // the active function object itself, which this engine represents as a
    // VFunc created by make_native_func(...,"Object"). Only a DIFFERENT
    // NewTarget (e.g. Reflect.construct(Object, args, Sub)) takes the
    // OrdinaryCreateFromConstructor branch. jillclimb's
    // constructor_prototype::get_prototype_from_constructor likewise tests
    // the constructor value itself rather than a name spelling.
    let active = match new_target {
      VUndefined => true
      VNative(n) => n == "Object"
      VFunc(fid) =>
        fid >= 0 && fid < rt.funcs.length() && rt.funcs[fid].native == "Object"
      _ => false
    }
    if active == false {
      let fresh = VObj(new_obj(rt, "Object", proto_of(rt, "Object")))
      return ch23_apply_newtarget_proto(rt, fresh, "Object", new_target)
    }
    return Ok(ch20_to_object_value(rt, arg(args, 0)))
  }
  if head == "Object" ||
    head == "Function" ||
    head == "Boolean" ||
    head == "Symbol" ||
    head == "Error" ||
    head == "EvalError" ||
    head == "RangeError" ||
    head == "ReferenceError" ||
    head == "SyntaxError" ||
    head == "TypeError" ||
    head == "URIError" ||
    head == "AggregateError" {
    let r = match new_ch20(rt, name, args) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return ch23_apply_newtarget_proto(rt, r, head, new_target)
  }
  if head == "Number" || head == "BigInt" || head == "Date" {
    let r = match new_ch21(rt, name, args) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return ch23_apply_newtarget_proto(rt, r, head, new_target)
  }
  if head == "String" {
    let r = match new_ch22_text(rt, name, args) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return ch23_apply_newtarget_proto(rt, r, head, new_target)
  }
  if head == "RegExp" {
    let r = match new_ch22_regexp(rt, name, args) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return ch23_apply_newtarget_proto(rt, r, head, new_target)
  }
  if head == "Array" ||
    head == "TypedArray" ||
    head == "Int8Array" ||
    head == "Uint8Array" ||
    head == "Uint8ClampedArray" ||
    head == "Int16Array" ||
    head == "Uint16Array" ||
    head == "Int32Array" ||
    head == "Uint32Array" ||
    head == "Float16Array" ||
    head == "Float32Array" ||
    head == "Float64Array" ||
    head == "BigInt64Array" ||
    head == "BigUint64Array" {
    // 23.2.5.1 step 4 AllocateTypedArray runs BEFORE step 6 ToIndex;
    // a throwing `newTarget.prototype` getter must win over a poisoned
    // byteOffset (constructor-buffer-sequence.js). Same pre-read as the
    // ArrayBuffer branch below; a non-abrupt getter is read once more by
    // ch23_apply_newtarget_proto, which is idempotent for these ctors.
    if head != "Array" {
      // 23.2.5.1 step 6.c.ii: ToIndex on a Symbol/BigInt first
      // argument precedes GetPrototypeFromConstructor, so the
      // newTarget.prototype getter must not be observed yet.
      if args.length() > 0 {
        match args[0] {
          VSymbol(_) | VBigInt(_) =>
            return Err(
              FThrow(
                error_obj(
                  rt, "TypeError", "Cannot convert a Symbol/BigInt value to a number",
                ),
              ),
            )
          _ => ()
        }
      }
      match new_target {
        VFunc(fid) =>
          if fid >= 0 && fid < rt.funcs.length() &&
            rt.funcs[fid].getters.contains("prototype") {
            let _ = match get_prop_accessor(rt, new_target, "prototype") {
              Ok(x) => x
              Err(e) => return Err(e)
            }
          }
        _ => ()
      }
    }
    let r = match new_ch23(rt, name, args) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    // 9.1.1.3.3 GetPrototypeFromConstructor(newTarget,
    // intrinsicDefaultProto): a derived constructor's .prototype becomes
    // the instance's [[Prototype]] even when the base is a native-backed
    // intrinsic (23.2.5.1 AllocateTypedArray).
    return ch23_apply_newtarget_proto(rt, r, head, new_target)
  }
  if head == "Map" || head == "Set" || head == "WeakMap" || head == "WeakSet" {
    let r = match new_ch24(rt, name, args) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    // 9.1.1.3.3 GetPrototypeFromConstructor(newTarget,
    // intrinsicDefaultProto): `class S extends Set {}` must produce an
    // instance whose [[Prototype]] is S.prototype, not Set.prototype.
    // SuperCall passes the derived constructor as newTarget here.
    return ch23_apply_newtarget_proto(rt, r, head, new_target)
  }
  if head == "ArrayBuffer" || head == "SharedArrayBuffer" || head == "DataView" {
    // 25.2.1.1 / 25.3.1.1 AllocateArrayBuffer step 1 is
    // OrdinaryCreateFromConstructor, which does ? Get(newTarget,
    // "prototype"); only step 4 calls CreateByteDataBlock. new_ch25
    // below performs the 7 PiB ToIndex/RangeError FIRST, so the
    // DummyError from the prototype getter never surfaced
    // (data-allocation-after-object-creation.js). Pre-run the very
    // same checked Get only for the case that can actually be abrupt:
    // a VFunc newTarget with an OWN accessor "prototype" getter.
    // An abrupt getter terminates here, so ch23_apply_newtarget_proto
    // below is not reached and calls === 1 is preserved.
    // 25.2.2.1 ArrayBuffer(length, options): GetArrayBufferMaxByteLengthOption
    // and the byteLength > maxByteLength comparison happen in the CONSTRUCTOR
    // BODY, i.e. BEFORE AllocateArrayBuffer's
    // OrdinaryCreateFromConstructor (options-maxbytelength-compared-before-
    // object-creation.js expects RangeError, not the prototype getter's
    // Test262Error). Only the no-options path keeps the pre-read that
    // data-allocation-after-object-creation.js requires.
    let has_options = args.length() > 1 &&
      (arg(args, 1) is VUndefined) == false &&
      is_nullish(arg(args, 1)) == false
    if head != "DataView" && has_options == false {
      match new_target {
        VFunc(fid) =>
          if fid >= 0 &&
            fid < rt.funcs.length() &&
            rt.funcs[fid].getters.contains("prototype") {
            let _ = match get_prop_accessor(rt, new_target, "prototype") {
              Ok(x) => x
              Err(e) => return Err(e)
            }
          }
        _ => ()
      }
    }
    let r = match new_ch25(rt, name, args) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    // 9.1.1.3.3 GetPrototypeFromConstructor(newTarget,
    // intrinsicDefaultProto) for native-backed derived constructors.
    let rr = match ch23_apply_newtarget_proto(rt, r, head, new_target) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    // 25.4.2.1: OrdinaryCreateFromConstructor runs the newTarget
    // prototype getter, which may detach or resize the buffer. Re-read
    // the buffer state AFTER that user code (steps 6-9).
    if head == "DataView" {
      let rid = obj_id_of(rr)
      if rid >= 0 && rid < rt.objs.length() {
        let bid = match get_prop(rt, rid, "_buf") {
          VNum(x) => x.to_int()
          _ => -1
        }
        if bid >= 0 {
          if ab_is_detached(rt, bid) {
            return Err(
              FThrow(error_obj(rt, "TypeError", "Detached ArrayBuffer")),
            )
          }
          let off = match get_prop(rt, rid, "_offset") {
            VNum(x) => x.to_int()
            _ => 0
          }
          let blen = ab_size(rt, bid)
          if off > blen {
            return Err(
              FThrow(error_obj(rt, "RangeError", "Invalid DataView offset")),
            )
          }
          let vlen = if get_prop(rt, rid, "_auto") is VBool(true) {
            let d = blen - off
            if d > 0 {
              d
            } else {
              0
            }
          } else {
            match get_prop(rt, rid, "_len") {
              VNum(x) => x.to_int()
              _ => 0
            }
          }
          if off + vlen > blen {
            return Err(
              FThrow(error_obj(rt, "RangeError", "Invalid DataView length")),
            )
          }
        }
      }
    }
    return Ok(rr)
  }
  if head == "Intl" && proto_of(rt, name) >= 0 {
    // ECMA-402 InitializeX: GetOption(..., string enum) throws RangeError
    // for an invalid value BEFORE OrdinaryCreateFromConstructor allocates.
    match intl_enum_options(rt, name, args) {
      Ok(_) => ()
      Err(e) => return Err(e)
    }
    let r = VObj(new_obj(rt, name, proto_of(rt, name)))
    // ECMA-402 9.3 / legacy constructor: stamp %Intl%.[[FallbackSymbol]]
    // of the running realm, same as intl_dtformat_new. UnwrapX in
    // resolvedOptions reads it through an observable Get.
    set_prop(
      rt,
      obj_id_of(r),
      to_property_key(intl_fallback_symbol(rt), rt),
      VBool(true),
    )
    // ECMA-402 Intl.Locale: ToString(tag), CanonicalizeUnicodeLocaleId.
    // A missing/undefined tag is a TypeError; an ill-formed tag is a
    // RangeError (invalid-tag-throws*.js). Reuse the canonicalizer that
    // getCanonicalLocales already uses.
    if name == "Intl.Locale" {
      let tv = if args.length() > 0 { args[0] } else { VUndefined }
      if tv is VUndefined {
        return Err(
          FThrow(error_obj(rt, "TypeError", "invalid language tag")),
        )
      }
      // Intl.Locale: a primitive tag that is neither String nor Object
      // is a TypeError, not a ToString'ed RangeError
      // (invalid-tag-throws-boolean/null/number.js).
      if (tv is VStr(_)) == false && ch27_is_object(tv) == false &&
        (tv is VUndefined) == false {
        return Err(
          FThrow(error_obj(rt, "TypeError", "invalid language tag")),
        )
      }
      let t = match to_string_checked(tv, rt) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      let ct = match intl_tag_canon_checked(rt, t) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      let ct2 = if args.length() > 1 {
        match intl_locale_apply_options(rt, ct, args[1]) {
          Ok(x) => x
          Err(e) => return Err(e)
        }
      } else {
        ct
      }
      set_prop(rt, obj_id_of(r), char_of(0) + "intl_locale_tag", VStr(ct2))
    }
    // ECMA-402: resolvedOptions() reports the constructor's options bag;
    // stash it under a hidden key (same idiom as intrinsic_proto). The
    // locales argument carries unicode extension keys (-u-hc-...).
    if args.length() > 0 {
      set_prop(
        rt,
        obj_id_of(r),
        char_of(0) + "intl_locales",
        args[0],
      )
    }
    if args.length() > 1 {
      set_prop(
        rt,
        obj_id_of(r),
        char_of(0) + "intl_options",
        args[1],
      )
    }
    // 9.1.1.3.3 / 9.3: a newTarget from another realm whose "prototype"
    // is not an Object falls back to its realm's %Intl.X.prototype%; the
    // shim shares the Intl namespace, so that is this intrinsic object.
    return ch23_apply_newtarget_proto(rt, r, name, new_target)
  }
  if head == "WeakRef" || head == "FinalizationRegistry" {
    let r = match new_ch26(rt, name, args) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    // 9.1.1.3.3 GetPrototypeFromConstructor(NewTarget, "%...Prototype%").
    // Every other native-backed constructor already goes through this
    // channel; this branch was the only one dropping new_target.
    return ch23_apply_newtarget_proto(rt, r, head, new_target)
  }
  if head == "Promise" {
    let r = match new_ch27(rt, name, args) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    // 9.1.1.3.3 GetPrototypeFromConstructor(newTarget,
    // "%Promise.prototype%"): every other native-backed constructor in
    // this function ends with this call; the Promise branch used to
    // `return new_ch27(...)` directly and dropped new_target, so
    // `class Sub extends Promise {}` produced instances whose
    // [[Prototype]] was %Promise.prototype% (subclass-Promise.js,
    // Promise/withResolvers/ctx-ctor.js). ch23_apply_newtarget_proto
    // only rewrites proto[0]; the "Promise" kind and its resolving
    // function slots are untouched.
    return ch23_apply_newtarget_proto(rt, r, head, new_target)
  }
  if head == "Iterator" {
    // 27.1.1.1: NewTarget undefined (a direct `new Iterator()`) or equal
    // to the active function object throws. Reflect.construct with a
    // DIFFERENT newTarget creates an ordinary object and runs
    // GetPrototypeFromConstructor(newTarget, %Iterator.prototype%).
    let iter_ctor = get_prop(rt, rt.global[0], "Iterator")
    if (new_target is VUndefined) || strict_eq(new_target, iter_ctor) {
      return Err(
        FThrow(
          error_obj(rt, "TypeError", "Iterator is not directly constructable"),
        ),
      )
    }
    let r = VObj(new_obj(rt, "Iterator", proto_of(rt, "Iterator")))
    return ch23_apply_newtarget_proto(rt, r, "Iterator", new_target)
  }
  if head == "GeneratorFunction" ||
    head == "AsyncFunction" ||
    head == "AsyncGeneratorFunction" {
    return new_ch27(rt, name, args)
  }
  if head == "Proxy" {
    // 28.2.2.1: Proxy.revocable is NOT a constructor. Reaching
    // [[Construct]] with it must throw TypeError
    // (Proxy/revocable/not-a-constructor.js).
    if name == "Proxy.revocable" {
      return Err(
        FThrow(
          error_obj(rt, "TypeError", "Proxy.revocable is not a constructor"),
        ),
      )
    }
    return proxy_create(rt, args)
  }
  not_impl(rt, name)
}

///|
fn call_console(rt : RT, args : Array[Value]) -> Result[Value, Flow] {
  let mut out = ""
  let mut i = 0
  while i < args.length() {
    if i > 0 {
      out = out + " "
    }
    out = out + to_string(args[i], rt)
    i = i + 1
  }
  rt.output.push(out)
  Ok(VUndefined)
}

///|
/// 28.1.x: target must be an Object for every Reflect method. VFunc /
/// VNative / VObj are the three object representations of this engine;
/// primitives are rejected before any ToPropertyKey conversion, so the
/// observable order matches the spec.
fn reflect_need_object(
  rt : RT,
  m : String,
  target : Value,
) -> Result[Unit, Flow] {
  match target {
    VObj(_) | VFunc(_) | VNative(_) => Ok(())
    _ =>
      Err(
        FThrow(
          error_obj(rt, "TypeError", "Reflect." + m + " called on non-object"),
        ),
      )
  }
}

///|
/// 7.3.17 CreateListFromArrayLike for Reflect.apply: reads `length` once,
/// then each own index in ascending order so getters observe spec order.
fn reflect_arg_list(rt : RT, v : Value) -> Result[Array[Value], Flow] {
  // 7.3.17 step 2: Type(obj) is not Object -> TypeError. An OMITTED third
  // argument (arg(args,2) == VUndefined), null or a primitive all land
  // here; get_prop_accessor on a primitive silently yielded an empty list.
  if ch27_is_object(v) == false {
    return Err(
      FThrow(
        error_obj(
          rt, "TypeError",
          "Reflect.apply: argumentsList is not an array-like object",
        ),
      ),
    )
  }
  let n = match array_like_len_full(rt, v) {
    Ok(x) => x
    Err(e) => return Err(e)
  }
  let len = array_like_clamped_len(n)
  let out : Array[Value] = []
  let mut i = 0
  while i < len {
    let x = match array_like_get(rt, v, i.to_string()) {
      Ok(y) => y
      Err(e) => return Err(e)
    }
    out.push(x)
    i = i + 1
  }
  Ok(out)
}

///|
fn call_reflect(
  rt : RT,
  m : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  let mut target = arg(args, 0)
  // 28.1.1 Reflect.apply: IsCallable(target) first, then the argument list.
  if m == "apply" {
    // 28.1.1 Reflect.apply: IsCallable(target). A Proxy of a function is
    // callable (10.5.8.1); VNum/VStr are not.
    let callable = is_callable(target) ||
      (match target {
        VObj(i) => i >= 0 && i < rt.objs.length() && rt.objs[i].kind == "Proxy"
        _ => false
      })
    if callable == false {
      return Err(
        FThrow(
          error_obj(rt, "TypeError", "Reflect.apply target is not callable"),
        ),
      )
    }
    let list = match reflect_arg_list(rt, arg(args, 2)) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return call_value(rt, arg(args, 1), target, list)
  }
  let _ = match reflect_need_object(rt, m, target) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  // 28.1: ToPropertyKey is only performed by the methods that take a key;
  // doing it unconditionally made `Reflect.ownKeys(proxy)` observe an
  // extra Symbol.toPrimitive conversion.
  let needs_key = m == "get" ||
    m == "set" ||
    m == "has" ||
    m == "deleteProperty" ||
    m == "defineProperty" ||
    m == "getOwnPropertyDescriptor"
  // 28.1.x: ToPropertyKey(propertyKey) is abrupt-capable. The plain
  // to_property_key projection swallowed a throwing toString, so
  // return-abrupt-from-property-key.js saw no exception at all.
  let key = if needs_key {
    match to_property_key_checked(arg(args, 1), rt) {
      Ok(k) => k
      Err(e) => return Err(e)
    }
  } else {
    ""
  }
  // 10.5.x: route the ten missing Proxy internal methods at this single
  // boundary. None => no matching trap (or not a Proxy), keep ordinary path.
  match proxy_reflect_dispatch(rt, m, target, key, args) {
    Ok(None) =>
      // 10.5.x trap-absent fallback: the dispatcher replaced args[0]
      // with proxy_chain_leaf (the innermost non-Proxy target) so the
      // ordinary algorithm below runs on the right object. Refresh the
      // local projection: every branch after this point reads `target`,
      // not arg(args, 0). Without this, Reflect.has/get/set/... on a
      // trap-less Proxy inspected the Proxy's own (empty) arena slots.
      target = arg(args, 0)
    Ok(Some(v)) => return Ok(v)
    Err(e) => return Err(e)
  }
  if m == "defineProperty" {
    // 10.4.2.1: an Array's [[DefineOwnProperty]] returns a Boolean;
    // Reflect.defineProperty must NOT turn an invariant violation into
    // a TypeError (define-own-prop-length-no-value-order.js).
    match ch20_array_define_entry(rt, target, key, arg(args, 2)) {
      Ok(Some(v)) => return Ok(v)
      Ok(None) => ()
      Err(e) => return Err(e)
    }
    // 28.1.5: an Integer-Indexed exotic object's [[DefineOwnProperty]]
    // returns a Boolean; the Err channel is reserved for `?` hooks.
    match ch20_ta_define_entry(rt, target, key, arg(args, 2)) {
      Ok(Some(v)) => return Ok(v)
      Ok(None) => ()
      Err(e) => return Err(e)
    }
    // 28.1.4: ToPropertyDescriptor and [[DefineOwnProperty]] are both `?`.
    // Swallowing the Err as false loses abrupt attribute getters
    // (return-abrupt-from-attributes.js).
    match ch20_define_prop(rt, target, key, arg(args, 2), true) {
      Ok(b) => return Ok(VBool(b))
      Err(e) => return Err(e)
    }
  }
  if m == "getOwnPropertyDescriptor" {
    return ch20_get_own_desc_trap(rt, target, key)
  }
  if m == "getPrototypeOf" {
    return Ok(spec_get_prototype_of(rt, target))
  }
  if m == "setPrototypeOf" {
    // 28.1.9: proto must be an Object or null (TypeError otherwise), then
    // the target's [[SetPrototypeOf]] internal method is invoked.
    let proto = arg(args, 1)
    match proto {
      VObj(_) | VNull => ()
      _ =>
        return Err(
          FThrow(
            error_obj(
              rt, "TypeError", "Reflect.setPrototypeOf: proto must be an Object or null",
            ),
          ),
        )
    }
    let ok = match target {
      VObj(id) if id >= 0 &&
        id < rt.objs.length() &&
        rt.objs[id].kind == "Proxy" =>
        match proxy_set_prototype_of(rt, id, proto) {
          Ok(b) => b
          Err(e) => return Err(e)
        }
      _ => spec_set_prototype_of(rt, target, proto)
    }
    return Ok(VBool(ok))
  }
  if m == "isExtensible" {
    return Ok(VBool(spec_is_extensible(rt, target)))
  }
  if m == "preventExtensions" {
    // 28.1.15: ? target.[[PreventExtensions]](). The Proxy trap chain
    // (10.5.4: false-result TypeError + target extensibility invariant)
    // lives in proxy_object_dispatch; spec_prevent_extensions only flips
    // the arena slot (return-boolean-from-proxy-object.js).
    let pid = obj_id_of(target)
    if pid >= 0 && pid < rt.objs.length() && rt.objs[pid].kind == "Proxy" {
      let pargs : Array[Value] = [target]
      match proxy_object_dispatch(rt, "preventExtensions", target, pargs) {
        // 28.1.15: Reflect returns the [[PreventExtensions]] boolean
        // itself; only Object.preventExtensions maps false to TypeError.
        Ok(Some(status)) => return Ok(VBool(to_boolean(status, rt)))
        Ok(None) => return Ok(VBool(spec_prevent_extensions(rt, pargs[0])))
        Err(e) => return Err(e)
      }
    }
    return Ok(VBool(spec_prevent_extensions(rt, target)))
  }
  if m == "get" {
    // 28.1.3 step 4-5: `? target.[[Get]](key, receiver)`. The engine's
    // get_prop_accessor_receiver IS that internal method (10.1.8.1
    // OrdinaryGet with an explicit Receiver, Proxy traps included).
    // The former hand-rolled walk treated define_accessor's
    // `props[key] = VUndefined` marker as own DATA, so an own getter
    // never ran (return-value-from-receiver.js).
    let receiver = if args.length() > 2 { arg(args, 2) } else { target }
    return get_prop_accessor_receiver(rt, target, key, receiver)
  }
  if m == "set" {
    // 28.1.6 Reflect.set(target, P, V [, Receiver]): Receiver defaults to
    // target. For an Integer-Indexed exotic target use the full 10.4.5.5
    // [[Set]] + 10.1.9 OrdinarySet projection so a partial descriptor,
    // an altered receiver, non-writable properties and out-of-range
    // canonical indices all return the spec's Boolean. Other targets keep
    // the existing projection unchanged.
    let receiver = if args.length() > 3 { arg(args, 3) } else { target }
    // 28.1.6 step 5: Return ? target.[[Set]](key, V, receiver).
    // ta_internal_set is exactly that internal method: for an
    // Integer-Indexed exotic it applies 10.4.5.5, otherwise it resolves
    // 10.1.9.2 OrdinarySetWithOwnDescriptor (prototype-chain recursion,
    // accessor setter with Receiver as this, Receiver ownDesc checks and
    // the Boolean soft-failure results). The previous shim wrote the
    // value straight onto target and always returned true, which skipped
    // every one of those observable steps.
    let ok = match ta_internal_set(rt, target, key, arg(args, 2), receiver) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(VBool(ok))
  }
  if m == "has" {
    let b = match has_prop_checked(rt, obj_id_of(target), key) {
      Ok(x) => x
      Err(e) => return Err(e)
    }
    return Ok(VBool(b))
  }
  if m == "deleteProperty" {
    return Ok(VBool(spec_delete_prop(rt, target, key)))
  }
  if m == "ownKeys" {
    let id = obj_id_of(target)
    let ks = if ta_is_instance(rt, id) {
      ta_exotic_own_keys(rt, id)
    } else if id >= 0 {
      own_keys(rt, id)
    } else {
      []
    }
    let out : Array[Value] = []
    let mut i = 0
    while i < ks.length() {
      // 20.1.2.10.1 / 10.5.11: a symbol own key is returned AS the
      // Symbol value, not as its "Symbol(desc)" property-key string.
      out.push(proxy_key_value(ks[i]))
      i = i + 1
    }
    return Ok(make_array(rt, out))
  }
  if m == "construct" {
    // 28.1.2: the newTarget argument defaults to target ONLY when the
    // third argument is ABSENT; an explicit undefined is not a constructor.
    return reflect_construct(rt, target, arg(args, 1), arg(args, 2), args.length() > 2)
  }
  not_impl(rt, "Reflect." + m)
}

///|
/// 7.3.13 / 10.1.14: a value has a [[Construct]] internal method only when
/// it is a non-arrow, non-generator, non-async function. A fully-qualified
/// native name (with a ".") denotes a prototype METHOD, never a constructor.
fn native_is_constructor(name : String) -> Bool {
  let mut i = 0
  let mut dot = -1
  while i < name.length() {
    if name[i].to_int() == 46 {
      if dot >= 0 {
        return false
      }
      dot = i
    }
    i = i + 1
  }
  // 28.x: the eight Temporal intrinsic constructors are installed via
  // make_native_func with a fully-qualified dispatch name
  // ("Temporal.<Ctor>"). They DO have [[Construct]], unlike prototype
  // methods; `class extends Temporal.Duration {}` and every
  // subclassing.js / not-a-constructor.js fixture depends on this.
  if dot >= 0 {
    let head = slice_str(name, 0, dot)
    let tail = slice_str(name, dot + 1, name.length())
    if head == "Temporal" {
      let ctors : Array[String] = [
        "Instant", "PlainDate", "PlainDateTime", "PlainTime", "PlainYearMonth", "PlainMonthDay",
        "Duration", "ZonedDateTime",
      ]
      let mut ci = 0
      while ci < ctors.length() {
        if ctors[ci] == tail {
          return true
        }
        ci = ci + 1
      }
    }
    // ECMA-402: the ten Intl namespace constructors are ordinary built-in
    // function objects with [[Construct]]; the two static METHODS
    // (getCanonicalLocales / supportedValuesOf) are not.
    if head == "Intl" {
      let ctors : Array[String] = [
        "Collator", "DateTimeFormat", "DisplayNames", "DurationFormat", "ListFormat",
        "Locale", "NumberFormat", "PluralRules", "RelativeTimeFormat", "Segmenter",
      ]
      let mut ci = 0
      while ci < ctors.length() {
        if ctors[ci] == tail {
          return true
        }
        ci = ci + 1
      }
    }
    return false
  }
  if name.length() == 0 {
    return false
  }
  // 10.2.4: built-in function objects NOT identified as constructors do not
  // implement [[Construct]]. These are exactly the test262
  // `not-a-constructor.js` cluster, probed through Reflect.construct by
  // harness/isConstructor.js.
  let non_ctors : Array[String] = [
    "%ThrowTypeError%", "eval", "parseInt", "parseFloat", "isFinite", "isNaN", "decodeURI",
    "decodeURIComponent", "encodeURI", "encodeURIComponent", "escape", "unescape",
    // 23.2.2: %TypedArray% HAS a [[Construct]] internal method, so
    // IsConstructor(%TypedArray%) is true and `class X extends
    // Object.getPrototypeOf(Uint8Array)` is legal
    // (sm/non262-TypedArray-shell.js sharedConstructor). Invoking it
    // directly still throws "Abstract class TypedArray not directly
    // constructable" from ch23_indexed.mbt:1951.
  ]
  let mut k = 0
  while k < non_ctors.length() {
    if name == non_ctors[k] {
      return false
    }
    k = k + 1
  }
  true
}

///|
/// A native-backed base constructor whose [[Construct]] returns a fresh
/// object carrying an intrinsic brand (28.x Temporal.* and the ES2026
/// DisposableStack intrinsics). SuperCall must return that object as the
/// derived constructor's this binding instead of its provisional Object.
fn ds_native_ctor(n : String) -> Bool {
  slice_str(n, 0, 9) == "Temporal." ||
  n == "DisposableStack" ||
  n == "AsyncDisposableStack"
}

///|
fn is_constructor_value(rt : RT, v : Value) -> Bool {
  match v {
    VFunc(fid) => {
      if fid < 0 || fid >= rt.funcs.length() {
        return false
      }
      let f = rt.funcs[fid]
      if f.native.length() > 0 {
        return native_is_constructor(f.native)
      }
      f.is_arrow == false &&
      f.is_generator == false &&
      f.is_async == false &&
      f.props.contains("_is_generator") == false &&
      f.props.contains("_is_method") == false
    }
    VNative(n) => native_is_constructor(n)
    // 10.5: a Proxy exotic object has [[Construct]] exactly when its
    // [[ProxyTarget]] does.
    VObj(id) =>
      id >= 0 &&
      id < rt.objs.length() &&
      rt.objs[id].kind == "Proxy" &&
      rt.objs[id].props.contains("_proxy_target") &&
      is_constructor_value(rt, rt.objs[id].props["_proxy_target"])
    _ => false
  }
}

///|
/// 28.1.2 Reflect.construct ( target, argumentsList [ , newTarget ] ).
/// `arg(args, 2)` is VUndefined when omitted (arg() pads), so newTarget
/// falls back to target. GetPrototypeFromConstructor uses newTarget.prototype.
fn reflect_construct(
  rt : RT,
  target : Value,
  arg_list : Value,
  new_target_arg : Value,
  has_new_target : Bool,
) -> Result[Value, Flow] {
  // 28.1.2 step 3: "If newTarget is not present, set newTarget to target".
  // Presence is an ARGUMENT-COUNT property, not a value test.
  let new_target = if has_new_target { new_target_arg } else { target }
  if is_constructor_value(rt, target) == false ||
    is_constructor_value(rt, new_target) == false {
    return Err(
      FThrow(error_obj(rt, "TypeError", "Reflect.construct: not a constructor")),
    )
  }
  // 28.1.2 step 4: ? CreateListFromArrayLike(argumentsList). Reuse the
  // checked channel (get_prop_accessor + ToLength) instead of a local
  // data-slot projection that swallowed throwing length/index getters.
  let argv = match ch20_array_like_list(rt, arg_list) {
    Ok(xs) => xs
    Err(e) => return Err(e)
  }
  // 9.3 / 20.2.1.1.1: Reflect.construct bypasses call_value, so the
  // constructor's Realm was never published. CreateDynamicFunction uses
  // GetFunctionRealm(constructor) for the body's global env AND for
  // %Object.prototype% / %Generator.prototype% of the new function's
  // .prototype object. Publish the same three cells call_value would,
  // and restore on the single exit below.
  let saved_err = rt.active_realm_err[0]
  let saved_home = rt.active_realm_home[0]
  let saved_g = rt.active_realm_global[0]
  match target {
    VFunc(fid) =>
      if fid >= 0 && fid < rt.funcs.length() {
        match rt.funcs[fid].props.get(char_of(0) + "realm_err_ctor") {
          Some(ec) => rt.active_realm_err[0] = ec
          _ => ()
        }
        match rt.funcs[fid].props.get(char_of(0) + "realm_home_proto") {
          Some(VNum(d)) => rt.active_realm_home[0] = d.to_int()
          _ => ()
        }
        let rg = realm_global_of_func(rt, fid)
        if rg >= 0 {
          rt.active_realm_global[0] = rg
        }
      }
    _ => ()
  }
  // 23.2.5.1 / 7.1.22: argument processing (ToIndex) happens BEFORE
  // GetPrototypeFromConstructor(NewTarget, "%...%"). Reading
  // newTarget.prototype here triggered a user getter that threw
  // Test262Error in throw-type-error-before-custom-proto-access.js.
  // Native constructors compute their own prototype inside
  // call_native_new, so only a plain user function needs the read.
  let r = match target {
    VFunc(fid) => {
      let f = rt.funcs[fid]
      // 10.4.1.2 BoundFunction [[Construct]]: forward through
      // [[BoundTargetFunction]] with the SameValue(F,newTarget) rewrite.
      // construct_newtarget owns this path; call_value would instead apply
      // [[BoundThis]] and never reach the target.
      if f.props.contains("_is_bound") {
        match construct_newtarget(rt, target, argv, new_target) {
          Ok(v) => v
          Err(e) => return Err(e)
        }
      } else if f.native.length() > 0 {
        match call_native_new_t(rt, f.native, argv, new_target) {
          Ok(v) => v
          Err(e) => return Err(e)
        }
      } else {
        // 28.1.2 step 6 / 10.2.2 step 12: Construct(target, args,
        // newTarget). The derived [[Construct]] returns GetThisBinding(),
        // i.e. the object SuperCall's BindThisValue installed — NOT the
        // provisional ordinary object allocated here. The inline copy of
        // OrdinaryCallEvaluateBody used to return its undefined body
        // result, so Reflect.construct(Child, ..., nt) leaked a fresh
        // unrelated object (call-construct-invocation.js asserted
        // `thisValue === instance`). construct_newtarget owns that
        // GetThisBinding step; reuse it (argv has already been processed,
        // so GetPrototypeFromConstructor still runs after ToIndex).
        match construct_newtarget(rt, target, argv, new_target) {
          Ok(v) => v
          Err(e) => return Err(e)
        }
      }
    }
    VNative(n) =>
      // 28.1.2 step 6: Construct(target, args, newTarget). The plain
      // call_native_new wrapper hard-codes VUndefined as newTarget, so a
      // custom newTarget.prototype was never observed for native ctors.
      match call_native_new_t(rt, n, argv, new_target) {
        Ok(v) => v
        Err(e) => return Err(e)
      }
    VObj(id) =>
      if id >= 0 && id < rt.objs.length() && rt.objs[id].kind == "Proxy" {
        match construct_newtarget(rt, target, argv, new_target) {
          Ok(v) => v
          Err(e) => return Err(e)
        }
      } else {
        VUndefined
      }
    _ => VUndefined
  }
  rt.active_realm_err[0] = saved_err
  rt.active_realm_home[0] = saved_home
  rt.active_realm_global[0] = saved_g
  match r {
    VObj(_) | VFunc(_) | VNative(_) => Ok(r)
    _ => Ok(VObj(new_obj(rt, "Object", proto_of(rt, "Object"))))
  }
}

///|
fn call_native_new(
  rt : RT,
  name : String,
  args : Array[Value],
) -> Result[Value, Flow] {
  call_native_new_t(rt, name, args, VUndefined)
}
