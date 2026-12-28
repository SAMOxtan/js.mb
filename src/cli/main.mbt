///|
/// node-style CLI: `moon run src/cli -- <file.js>` / `-e <code>`.
///
/// The core facade only accepts a String, so the CLI owns the ONLY IO in the
/// project: it reads a file through the MoonBit runtime's host interface
/// (`__moonbit_fs_unstable`) and hands the text to `@jsmb.evaluate`.
/// No filesystem, argv or process API is visible to `src/core`.
///
/// Args come from `@env.args()`; `args[0]` is the wasm path, so parsing starts
/// at index 1 (moonrun puts everything after `--` there).

#external
priv type XExternString
#external
priv type XStringCreateHandle
#external
priv type XStringReadHandle

fn begin_create_string() -> XStringCreateHandle =
  "__moonbit_fs_unstable" "begin_create_string"

fn string_append_char(h : XStringCreateHandle, c : Char) =
  "__moonbit_fs_unstable" "string_append_char"

fn finish_create_string(h : XStringCreateHandle) -> XExternString =
  "__moonbit_fs_unstable" "finish_create_string"

fn begin_read_string(s : XExternString) -> XStringReadHandle =
  "__moonbit_fs_unstable" "begin_read_string"

/// -1 marks the end of the external string.
fn string_read_char(h : XStringReadHandle) -> Int32 =
  "__moonbit_fs_unstable" "string_read_char"

fn finish_read_string(h : XStringReadHandle) =
  "__moonbit_fs_unstable" "finish_read_string"

fn path_exists_ffi(p : XExternString) -> Bool =
  "__moonbit_fs_unstable" "path_exists"

fn is_file_ffi(p : XExternString) -> Bool =
  "__moonbit_fs_unstable" "is_file"

fn read_file_to_string_ffi(p : XExternString) -> XExternString =
  "__moonbit_fs_unstable" "read_file_to_string"

fn string_to_extern(s : String) -> XExternString {
  let h = begin_create_string()
  for cu in s.code_units() {
    string_append_char(h, cu.unsafe_to_char())
  }
  finish_create_string(h)
}

fn string_from_extern(e : XExternString) -> String {
  let buf = StringBuilder()
  let h = begin_read_string(e)
  while true {
    let c = string_read_char(h)
    if c == -1 {
      break
    } else {
      buf.write_char(c.unsafe_to_char())
    }
  }
  finish_read_string(h)
  buf.to_string()
}

///|
fn read_file(path : String) -> String {
  let p = string_to_extern(path)
  if path_exists_ffi(p) == false || is_file_ffi(p) == false {
    return ""
  }
  string_from_extern(read_file_to_string_ffi(p))
}

///|
fn usage() -> String {
  "Usage: moon run src/cli -- [options] [file.js]\n" +
  "\n" +
  "Options:\n" +
  "  -e, --eval <code>   evaluate a source string (like node -e)\n" +
  "  -v, --version       print the engine version\n" +
  "  -h, --help          print this message\n" +
  "\n" +
  "With no arguments, runs the embedded smoke script (used by CI).\n" +
  "console output is printed; the Script completion value is not.\n" +
  "Uncaught errors print a message and exit with status 1."
}

///|
/// Print a structured outcome the way node does: console lines on stdout,
/// no completion value; an abrupt completion becomes a non-zero exit.
fn run(src : String) -> Unit {
  let o = @jsmb.evaluate(src, true)
  if o.kind != "normal" {
    println(o.message)
    @env.exit(1)
  }
  let mut i = 0
  while i < o.output.length() {
    println(o.output[i])
    i = i + 1
  }
}

///|
fn smoke() -> Unit {
  let src = "const nums = [1, 2, 3, 4];\n" +
    "const doubled = nums.map(x => x * 2);\n" +
    "console.log('doubled:', doubled.join(','));\n" +
    "const sum = nums.reduce((a, b) => a + b, 0);\n" +
    "console.log('sum:', sum);\n" +
    "sum"
  match @jsmb.eval_with_output(src) {
    Ok(s) => println(s)
    Err(e) => {
      println("error: " + e)
      @env.exit(1)
    }
  }
}

///|
fn fail(msg : String) -> Unit {
  println("error: " + msg)
  @env.exit(1)
}

///|
fn main {
  let args = @env.args()
  let mut file = ""
  let mut eval_src : String? = None
  let mut show_version = false
  let mut show_help = false
  let mut i = 1
  while i < args.length() {
    let a = args[i]
    if a == "-v" || a == "--version" {
      show_version = true
    } else if a == "-h" || a == "--help" {
      show_help = true
    } else if a == "-e" || a == "--eval" {
      i = i + 1
      if i >= args.length() {
        fail("option '" + a + "' requires an argument")
      }
      eval_src = Some(args[i])
    } else if a.length() > 0 && a[0].to_int() == 45 {
      fail("unknown option '" + a + "'")
    } else if file == "" {
      file = a
    } else {
      fail("unexpected argument '" + a + "'")
    }
    i = i + 1
  }
  if show_help {
    println(usage())
    return
  }
  if show_version {
    println(@jsmb.version())
    return
  }
  if file != "" && eval_src is Some(_) {
    fail("cannot combine a file argument with -e/--eval")
  }
  match eval_src {
    Some(code) => run(code)
    None =>
      if file == "" {
        smoke()
      } else {
        let src = read_file(file)
        if src == "" {
          fail("cannot read file '" + file + "'")
        }
        run(src)
      }
  }
}
