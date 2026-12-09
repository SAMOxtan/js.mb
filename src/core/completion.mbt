/// ECMA-262 17th edition, 6.2.4 The Completion Record Specification Type.
///
/// A Completion Record has three fields: [[Type]], [[Value]] and [[Target]].
/// [[Value]] may be *empty* (not the JS value `undefined`); 6.2.4.4
/// UpdateEmpty fills it exactly once. This is the semantic carrier for all
/// runtime semantics in clauses 13-17 and, later, module evaluation (16.2).
///
/// P2-S1 migration note: `exec_program` already returns `Comp`. The two
/// bridge helpers are now one-directional boundaries -- `comp_of_result`
/// upgrades a statement-level Result at the program boundary, and
/// `result_of_comp` projects down to the legacy Result for the facade's
/// existing match arms. Both disappear once `eval_expr` / `eval_stmt`
/// return `Comp` directly.

pub(all) enum CompKind {
  CNormal
  CThrow
  CReturn
  CBreak
  CContinue
  CInternal
}

/// 6.2.4: [[Value]] is either empty or an ECMAScript value.
pub(all) enum CompValue {
  CVEmpty
  CVHas(Value)
}

pub(all) struct Comp {
  kind : CompKind
  value : CompValue
  target : String
}

fn abrupt_c(k : CompKind, v : Value, target : String) -> Comp {
  { kind: k, value: CVHas(v), target: target }
}

fn empty_c(k : CompKind, target : String) -> Comp {
  { kind: k, value: CVEmpty, target: target }
}

/// 6.2.4.1 NormalCompletion.
fn normal_c(v : Value) -> Comp { abrupt_c(CNormal, v, "") }

/// 6.2.4.2 ThrowCompletion.
fn throw_c(v : Value) -> Comp { abrupt_c(CThrow, v, "") }

/// 6.2.4.3 ReturnCompletion.
fn return_c(v : Value) -> Comp { abrupt_c(CReturn, v, "") }

/// 13.2.14 / 13.2.15: break and continue carry a label in [[Target]] and
/// start with an empty [[Value]], to be filled by UpdateEmpty.
fn break_c(t : String) -> Comp { empty_c(CBreak, t) }
fn continue_c(t : String) -> Comp { empty_c(CContinue, t) }

/// Host-internal failure. Not observable JS semantics; kept distinct from
/// ThrowCompletion so the facade can report InternalError without inventing
/// an ECMAScript error object.
fn internal_c(m : String) -> Comp { abrupt_c(CInternal, VStr(m), "") }

/// 6.2.4.4 UpdateEmpty ( completionRecord, value ):
///   If completionRecord.[[Value]] is not empty, return completionRecord.
///   Otherwise return the same record with [[Value]] set to value.
/// Note that this applies to *abrupt* records too: the spec does not
/// special-case [[Type]].
fn update_empty(c : Comp, v : Value) -> Comp {
  match c.value {
    CVEmpty => { ..c, value: CVHas(v) }
    CVHas(_) => c
  }
}

fn is_abrupt(c : Comp) -> Bool {
  match c.kind {
    CNormal => false
    _ => true
  }
}

/// Observe [[Value]]; an unfilled record is projected as `undefined`.
fn comp_value(c : Comp) -> Value {
  match c.value {
    CVHas(v) => v
    CVEmpty => VUndefined
  }
}

/// Bridge from the pre-P2 evaluator. Every Flow variant maps to exactly one
/// Completion Record, with no loss of label or error object identity.
fn comp_of_result(r : Result[Value, Flow]) -> Comp {
  match r {
    Ok(v) => normal_c(v)
    Err(FThrow(v)) => throw_c(v)
    Err(FReturn(v)) => return_c(v)
    Err(FBreak(t)) => break_c(t)
    Err(FContinue(t)) => continue_c(t)
    Err(FError(m)) => internal_c(m)
  }
}

/// Inverse bridge. An empty [[Value]] is filled with `undefined` before
/// projection (6.2.4.4), so no completion silently loses its value.
fn result_of_comp(c : Comp) -> Result[Value, Flow] {
  let filled = update_empty(c, VUndefined)
  let v = comp_value(filled)
  if is_abrupt(filled) == false { return Ok(v) }
  match filled.kind {
    // Unreachable (guarded above); retained for exhaustiveness.
    CNormal => Ok(v)
    CThrow => Err(FThrow(v))
    CReturn => Err(FReturn(v))
    CBreak => Err(FBreak(filled.target))
    CContinue => Err(FContinue(filled.target))
    CInternal => {
      let msg = match v {
        VStr(s) => s
        _ => "internal error"
      }
      Err(FError(msg))
    }
  }
}
