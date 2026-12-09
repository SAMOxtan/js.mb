// Case C: assignment into `let mut`, and match used inside another constructor.
fn fc() -> Result[Int, String] { Ok(7) }

fn case_c() -> Result[Int, String] {
  let mut acc = 0
  acc = match fc() { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) }
  let boxed = Some(match fc() { Ok(__jsmb_v) => __jsmb_v; Err(__jsmb_e) => return Err(__jsmb_e) })
  match boxed {
    Some(n) => Ok(acc + n)
    None => Err("no")
  }
}
