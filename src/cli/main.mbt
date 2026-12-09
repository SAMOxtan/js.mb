///|
fn main {
  let src = "const nums = [1, 2, 3, 4];\n" +
    "const doubled = nums.map(x => x * 2);\n" +
    "console.log('doubled:', doubled.join(','));\n" +
    "const sum = nums.reduce((a, b) => a + b, 0);\n" +
    "console.log('sum:', sum);\n" +
    "sum"
  match @jsmb.eval_with_output(src) {
    Ok(s) => println(s)
    Err(e) => println("error: " + e)
  }
}
