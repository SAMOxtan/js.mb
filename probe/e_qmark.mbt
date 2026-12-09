// Legacy `?` on Result — NOT compilable on the current toolchain.
//
// The 2023 announcement introduced `expr?` for Option and Result:
//
//   fn may_error() -> Result[Int, String] { ... }
//   fn compose_may_error() -> Result[Int, String] {
//     let x = may_error()?
//     Ok(x + 1)
//   }
//
// Verified with moonc v1.0.0-rc2 (2026-12-04) through this repository's CI:
// the line `let x = may_error()?` now reports
//
//   Error: [3002] Parse error, unexpected token `?`, you may expect a statement
//   or expression on a new line, or `}` to close the block.
//
// The current official documentation (docs.moonbitlang.com, error-handling and
// moonbitlang/core Result) describes `match` / `unwrap` / `map` / `bind` for
// Result and `raise` / `noraise` / `try … catch … noraise` for error handling.
// This engine therefore uses explicit matches, as demonstrated in
// a_match_let.mbt / b_match_stmt.mbt / c_match_assign.mbt.
//
// Kept as documentation only; no active code in this file.
