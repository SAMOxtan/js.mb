// Case B: Result[Unit, _] used as a statement.
fn fb() -> Result[Unit, String] { Ok(()) }

fn case_b() -> Result[Unit, String] {
  let _ = match fb() { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
  Ok(())
}
