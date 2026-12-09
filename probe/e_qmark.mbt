// Case E: legacy `?` on Result. Reported by the 2023 announcement; the current
// core/Result documentation no longer lists it. Kept as a probe so CI tells us
// definitively whether the latest toolchain still accepts it.
fn fe() -> Result[Int, String] { Ok(1) }

fn case_e() -> Result[Int, String] {
  let x = fe()?
  Ok(x + 1)
}
