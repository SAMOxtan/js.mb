// Case A (official style): explicit match + early return from a Result function.
fn fa() -> Result[Int, String] { Ok(1) }

fn case_a() -> Result[Int, String] {
  let x = match fa() { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
  Ok(x + 1)
}
