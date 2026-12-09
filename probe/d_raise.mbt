// Case D: the official raise / try-catch-noraise mechanism (for reference).
fn fd(x : Int) -> Int raise String {
  if x < 0 { raise "negative" }
  x + 1
}

fn case_d() -> Int {
  try fd(3) catch { _ => 0 } noraise { v => v }
}
