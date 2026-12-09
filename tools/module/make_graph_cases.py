#!/usr/bin/env python3
"""Single source of truth for the P3 module-graph four-tuple corpus.

Each case is a whole in-memory module graph. `expect` is NOT typed by hand:
tools/module/graph_oracle.mjs independently evaluates the same graph with
Node vm.SourceTextModule and writes the four-tuple back into graph_cases.json.
MoonBit tests are then generated from that file.
"""
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "graph_cases.json")

C = []


def add(name, modules, note, entry="main.js"):
    C.append({
        "name": name,
        "entry": entry,
        "modules": modules,
        "note": note,
        "expect": "",           # filled by graph_oracle.mjs
        "oracle": "node",
    })


def m(src, **extra):
    d = {"main.js": src}
    d.update(extra)
    return d


# ---- T1: static graph shape (8) -------------------------------------------
add("g01_single_export",
    m("export const x = 1; console.log('m');"),
    "single module, one export")
add("g02_chain",
    m("import {x} from 'a.js'; console.log(x);",
      **{"a.js": "export const x = 2;"}),
    "two-module chain")
add("g03_diamond",
    m("import {x} from 'a.js'; import {y} from 'b.js'; console.log(x + y);",
      **{"a.js": "import {n} from 'c.js'; export const x = n + 1;",
         "b.js": "import {n} from 'c.js'; export const y = n + 2;",
         "c.js": "export const n = 3;"}),
    "diamond dependency, shared module evaluated once")
add("g04_duplicate_request",
    m("import {x} from 'a.js'; import {y} from 'a.js'; console.log(x + y);",
      **{"a.js": "export const x = 1, y = 2;"}),
    "same specifier twice, one ModuleRecord")
add("g05_namespace_import",
    m("import * as ns from 'a.js'; console.log(Object.keys(ns).join(','));",
      **{"a.js": "export const p = 1, q = 2;"}),
    "namespace own keys")
add("g06_default_import",
    m("import d from 'a.js'; console.log(d);",
      **{"a.js": "export default 7;"}),
    "default export expression")
add("g07_named_rename",
    m("import {p as q} from 'a.js'; console.log(q);",
      **{"a.js": "export const p = 4;"}),
    "named import with rename")
add("g08_side_effect_only",
    m("import 'a.js'; console.log('main');",
      **{"a.js": "console.log('side'); export const x = 1;"}),
    "side-effect-only import still evaluates dependency")

# ---- T2: live bindings (8) -------------------------------------------------
LIVE = "export let n = 0; export function inc() { n = n + 1; }"
add("g09_live_let",
    m("import {n, inc} from 'a.js'; inc(); inc(); console.log(n);",
      **{"a.js": LIVE}),
    "live let binding read after mutation")
add("g10_live_namespace",
    m("import * as ns from 'a.js'; ns.inc(); console.log(ns.n);",
      **{"a.js": LIVE}),
    "live binding through namespace object")
add("g11_export_function",
    m("import {f} from 'a.js'; console.log(f());",
      **{"a.js": "export function f() { return 5; }"}),
    "hoisted function export")
add("g12_export_const",
    m("import {k} from 'a.js'; console.log(k);",
      **{"a.js": "export const k = 9;"}),
    "immutable const export")
add("g13_export_var",
    m("import {v, bump} from 'a.js'; bump(); console.log(v);",
      **{"a.js": "export var v = 1; export function bump() { v = v + 1; }"}),
    "var-scoped export")
add("g14_reexport_live",
    m("import {n, inc} from 'a.js'; inc(); console.log(n);",
      **{"a.js": "export {n, inc} from 'b.js';",
         "b.js": LIVE}),
    "live binding through a named re-export")
add("g15_star_live",
    m("import {n} from 'a.js'; import {inc} from 'b.js'; inc(); console.log(n);",
      **{"a.js": "export * from 'b.js';", "b.js": LIVE}),
    "live binding through a star re-export")
add("g16_export_default_fn",
    m("import f from 'a.js'; console.log(f());",
      **{"a.js": "export default function g() { return 8; }"}),
    "default export of a named function declaration")

# ---- T3: namespace exotic object (8) --------------------------------------
NS = "export const Z = 1, a_ = 2, _p = 3, n1 = 4;"
add("g17_ns_code_unit_sort",
    m("import * as ns from 'a.js'; console.log(Object.keys(ns).join(','));",
      **{"a.js": NS}),
    "exports sorted by UTF-16 code unit, not insertion order")
add("g18_ns_read_live",
    m("import * as ns from 'a.js'; console.log(ns.q);",
      **{"a.js": "export let q = 3;"}),
    "namespace Get re-resolves the binding")
add("g19_ns_readonly",
    m("import * as ns from 'a.js'; try { ns.q = 9; } catch (e) { console.log(e.name); } console.log(ns.q);",
      **{"a.js": "export let q = 3;"}),
    "assignment to a namespace export throws TypeError")
add("g20_ns_identity",
    m("import * as x from 'a.js'; import * as y from 'a.js'; console.log(x === y);",
      **{"a.js": "export const q = 1;"}),
    "GetModuleNamespace is cached")
add("g21_ns_star_as",
    m("import {inner} from 'a.js'; console.log(inner.q);",
      **{"a.js": "export * as inner from 'b.js';",
         "b.js": "export const q = 6;"}),
    "export * as ns produces a namespace binding")
add("g22_ns_extensible_false",
    m("import * as ns from 'a.js'; console.log(Object.isExtensible(ns));",
      **{"a.js": "export const q = 1;"}),
    "namespace object is non-extensible")
add("g23_ns_default_member",
    m("import * as ns from 'a.js'; console.log(ns.default);",
      **{"a.js": "export default 11;"}),
    "default is a normal namespace member")
add("g24_ns_missing_member",
    m("import * as ns from 'a.js'; console.log(ns.nope);",
      **{"a.js": "export const q = 1;"}),
    "unknown namespace member is undefined")

# ---- T4: re-exports, star cycles, import.meta (8) --------------------------
add("g25_named_reexport",
    m("import {y} from 'a.js'; console.log(y);",
      **{"a.js": "export {x as y} from 'b.js';", "b.js": "export const x = 12;"}),
    "named indirect export entry")
add("g26_star_chain",
    m("import {z} from 'a.js'; console.log(z);",
      **{"a.js": "export * from 'b.js';", "b.js": "export * from 'c.js';",
         "c.js": "export const z = 13;"}),
    "iterative ResolveExport over a star chain")
add("g27_ambiguous_excluded",
    m("import * as ns from 'a.js'; console.log(Object.keys(ns).join(','));",
      **{"a.js": "export * from 'b.js'; export * from 'c.js'; export const ok = 1;",
         "b.js": "export const dup = 1;", "c.js": "export const dup = 2;"}),
    "an ambiguous star name is silently omitted from [[Exports]]")
add("g28_local_shadows_star",
    m("import {dup} from 'a.js'; console.log(dup);",
      **{"a.js": "export * from 'b.js'; export const dup = 9;",
         "b.js": "export const dup = 1;"}),
    "a local export wins over a star export")
add("g29_default_not_through_star",
    m("import * as ns from 'a.js'; console.log(Object.keys(ns).join(','));",
      **{"a.js": "export * from 'b.js'; export const k = 1;",
         "b.js": "export default 5;"}),
    "export * never forwards default")
add("g30_default_named_reexport",
    m("import {d} from 'a.js'; console.log(d);",
      **{"a.js": "export {default as d} from 'b.js';",
         "b.js": "export default 3;"}),
    "default re-exported under a different name")
add("g31_import_meta_url",
    m("console.log(import.meta.url); export const q = 1;"),
    "HostGetImportMetaProperties supplies url")
add("g32_string_export_name",
    m("import {'str-name' as s} from 'a.js'; console.log(s);",
      **{"a.js": "const v = 4; export {v as 'str-name'};"}),
    "string-literal ModuleExportName")

# ---- T5: cyclic graphs (6) -------------------------------------------------
add("g33_cycle_functions",
    m("import {fa} from 'a.js'; import {fb} from 'b.js'; console.log(fa() + fb());",
      **{"a.js": "import {fb} from 'b.js'; export function fa() { return fb() + 1; }",
         "b.js": "import {fa} from 'a.js'; export function fb() { return 2; }"}),
    "SCC with hoisted functions")
add("g34_cycle_namespace",
    m("import {f} from 'a.js'; console.log(f());",
      **{"a.js": "import * as b from 'b.js'; export function f() { return b.x; }",
         "b.js": "import * as a from 'a.js'; export const x = 1;"}),
    "cycle through namespace objects")
add("g35_cycle_three",
    m("import {x} from 'a.js'; console.log(x);",
      **{"a.js": "import {y} from 'b.js'; export const x = y + 1;",
         "b.js": "import {z} from 'c.js'; export const y = z + 1;",
         "c.js": "import * as a from 'a.js'; export const z = 1;"}),
    "three-module SCC")
add("g36_star_cycle",
    m("import {q} from 'a.js'; console.log(q);",
      **{"a.js": "export * from 'b.js'; export const p = 1;",
         "b.js": "export * from 'a.js'; export const q = 2;"}),
    "star-export cycle is transparent (resolveSet returns null)")
add("g37_cycle_live",
    m("import {setA, getA} from 'a.js'; setA(7); console.log(getA());",
      **{"a.js": "import {getA as peek} from 'b.js'; export let a = 0; export function setA(v) { a = v; } export function getA() { return a + peek(); }",
         "b.js": "import * as a from 'a.js'; export function getA() { return a.a; }"}),
    "live binding inside an SCC")
add("g38_diamond_cycle",
    m("import {v1} from 'l.js'; import {v2} from 'r.js'; console.log(v1 + v2);",
      **{"l.js": "import {base} from 'c.js'; export const v1 = base + 1;",
         "r.js": "import {base} from 'c.js'; export const v2 = base + 2;",
         "c.js": "import * as l from 'l.js'; export const base = 1;"}),
    "diamond whose shared tail points back into the graph")

# ---- T6: top-level await ordering / dynamic import (6) --------------------
add("g39_tla_single",
    m("const v = await Promise.resolve(3); console.log(v); export const q = v;"),
    "single async module")
add("g40_tla_parent_waits",
    m("import {x} from 'a.js'; console.log('main'); export const y = x + 1;",
      **{"a.js": "export const x = await Promise.resolve(1); console.log('a');"}),
    "a sync parent waits for an async child")
add("g41_tla_chain",
    m("import {p} from 'a.js'; console.log('main'); export const z = p;",
      **{"a.js": "import {q} from 'b.js'; console.log('a'); export const p = q + 1;",
         "b.js": "export const q = await Promise.resolve(2); console.log('b');"}),
    "async dependency chain, DFSIndex completion order")
add("g42_tla_namespace",
    m("import * as ns from 'a.js'; console.log(ns.v);",
      **{"a.js": "export let v = await Promise.resolve(2);"}),
    "async binding read through a namespace")
add("g43_tla_mixed",
    m("import {x} from 'a.js'; import {y} from 'b.js'; console.log('main'); console.log(x + y);",
      **{"a.js": "export const x = await Promise.resolve(1); console.log('a');",
         "b.js": "export const y = 2; console.log('b');"}),
    "mixed sync/async siblings")
add("g44_dynamic_import",
    m("const ns = await import('a.js'); console.log(ns.x); export const q = ns.x;",
      **{"a.js": "export const x = 21;"}),
    "ImportCall resolves to a module namespace")

# ---- T7: negative / boundary corpus (12) -----------------------------------
# Expectations are independently derived by Node; these graphs deliberately
# exercise link errors, evaluation errors, TDZ in a cycle, namespace
# read-only-ness, dynamic-import rejection and early-error phases.
add("g45_link_missing_export",
    m("import {nope} from 'a.js'; console.log('unreachable');",
      **{"a.js": "export const x = 1;"}),
    "InitializeEnvironment: unresolvable named import is a link-time SyntaxError")
add("g46_link_ambiguous_import",
    m("import {dup} from 'a.js'; console.log('unreachable');",
      **{"a.js": "export * from 'b.js'; export * from 'c.js';",
         "b.js": "export const dup = 1;", "c.js": "export const dup = 2;"}),
    "ambiguous star export cannot be imported")
add("g47_cycle_tdz",
    m("import {x} from 'a.js'; console.log(x);",
      **{"a.js": "import {y} from 'b.js'; export const x = y; console.log('a');",
         "b.js": "import {x} from 'a.js'; export const y = x; console.log('b');"}),
    "cyclic import read before initialization raises ReferenceError")
add("g48_module_throws",
    m("import 'a.js'; console.log('after');",
      **{"a.js": "console.log('before'); throw new Error('boom');"}),
    "an evaluation error aborts the graph; side effects before it are observable")
add("g49_namespace_write",
    m("import * as ns from 'a.js'; try { ns.q = 2; } catch (e) { console.log(e.name); } console.log(ns.q);",
      **{"a.js": "export let q = 1;"}),
    "namespace [[Set]] throws TypeError in strict module code")
add("g50_dynamic_import_failure",
    m("try { await import('missing.js'); } catch (e) { console.log(e.name); } export const q = 1;"),
    "ImportCall failures are Promise rejections, never synchronous throws")
add("g51_import_meta_identity",
    m("console.log(import.meta === import.meta); export const q = 1;"),
    "[[ImportMeta]] is created once and cached per module")
add("g52_default_export_order",
    m("console.log('a'); export default (console.log('b'), 3); console.log('c');"),
    "export default AssignmentExpression is evaluated in source position")
add("g53_namespace_to_string_tag",
    m("import * as ns from 'a.js'; console.log(Object.prototype.toString.call(ns));",
      **{"a.js": "export const q = 1;"}),
    "@@toStringTag = 'Module' is observable through Object.prototype.toString")
add("g54_reexport_of_import",
    m("import {x} from 'a.js'; console.log(x);",
      **{"a.js": "import {x} from 'b.js'; export {x};",
         "b.js": "export const x = 5;"}),
    "ParseModule step 6.b: an exported import binding is not duplicated")
add("g55_deep_star_chain",
    m("import {deep} from 'm0.js'; console.log(deep);",
      **dict([("m%d.js" % i,
               "export * from 'm%d.js';" % (i + 1)
               if i < 19 else "export const deep = 20;")
              for i in range(20)])),
    "iterative ResolveExport over a 20-module star chain (no call-stack growth)")
add("g56_dynamic_import_same_ns",
    m("const a = await import('a.js'); const b = await import('a.js'); console.log(a === b); export const q = 1;",
      **{"a.js": "export const x = 1;"}),
    "GetModuleNamespace is cached across repeated dynamic imports")


def main():
    doc = {
        "schema": 1,
        "node_major": 24,
        "note": ("Whole module graphs. `expect` is derived independently by "
                 "Node vm.SourceTextModule in tools/module/graph_oracle.mjs; "
                 "no expectation is typed into a MoonBit file by hand. The "
                 "fourth observable is the sorted live export inventory, "
                 "replacing global_keys for module goals."),
        "cases": C,
    }
    with open(OUT, "w", encoding="utf-8") as f:
        json.dump(doc, f, ensure_ascii=False, indent=1)
        f.write("\n")
    print("wrote", len(C), "graph cases to", OUT)


if __name__ == "__main__":
    main()
