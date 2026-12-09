// Case D: the official raise mechanism requires a `suberror` type, not String.
suberror ProbeError { Neg }

fn fd(x : Int) -> Int raise ProbeError {
  if x < 0 { raise Neg }
  x + 1
}

fn case_d() -> Int {
  try fd(3) catch { _ => 0 } noraise { v => v }
}
