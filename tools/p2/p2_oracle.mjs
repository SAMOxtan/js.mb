// Independent oracle for P2 runtime-semantics expectations (Node vm).
// Run: node tools/p2/p2_oracle.mjs
// The MoonBit tests in src/core/*_wbtest.mbt must agree with these results.
import vm from 'node:vm';

const cases = [
  ['{ 1; }', 'block completion'],
  ['{ }', 'empty block'],
  ['{ { 7; } }', 'nested block'],
  ['if (true) { 2; }', 'if block'],
  ['if (false) 1;', 'if no else'],
  ['if (false) 1; else 4;', 'if else'],
  ['1; ; 2;', 'empty stmt inherits'],
  ['1; var q = 9;', 'var inherits'],
  ['var x = 0; if (true) { x = 3; }', 'assignment value'],
  ['try { 5 } catch (e) {}', 'try body value'],
  ['try { 5 } finally { }', 'try finally empty'],
  ['try { 5 } finally { 9; }', 'normal finally does not override'],
  ["try { throw new Error('x'); 5 } catch (e) { 7 }", 'catch value'],
  ['L: { 4; }', 'labelled block'],
  ['while (false) { }', 'while no iter'],
  ['var a = 1;', 'var statement'],
  ['var r = eval("1; 2;"); r', 'direct eval completion'],
  ['var r = eval("return 3;"); r', 'direct eval return'],
  ['{ console.log(x); let x = 1; }', 'TDZ block'],
  ['var x = 1; { console.log(x); let x = 2; }', 'TDZ shadow'],
  ['{ typeof x; let x = 1; }', 'TDZ typeof'],
  ['{ y = 2; let y = 1; }', 'TDZ write'],
  ['{ c; const c = 1; }', 'const TDZ'],
  ['{ var v = 7; } v', 'var out of block'],
  ['if (true) { var w = 3; } w', 'var out of if'],
  ['typeof v2; var v2 = 1;', 'GDI pre-create'],
  ['var a = 0; { let a = 1; } a', 'let no leak'],
  ['{ let b = 4; b }', 'let value'],
  ['function f(){ { var q = 9; } return q } f()', 'var in function'],
  ['function f(){ var z = 1 } f(); typeof z', 'var no global leak'],
  ['typeof gv2; var gv2 = 5;', 'typeof hoisted var'],
  ['{ class K {} K.name }', 'class binding'],
  ['null.x', 'nullish property get'],
  ['undefined.x', 'undefined property get'],
  ['null.x = 1', 'nullish property set'],
  ['var t = function(){}; t.name', 'var NamedEvaluation'],
  ['let g = function(){}; g.name', 'let NamedEvaluation'],
  ['var o = {}; o.m = function(){}; o.m.name', 'member no NamedEvaluation'],
  ['var f = function named(){}; f.name', 'explicit name kept'],
  ["const o = {a:1,b:2}; var a,b; ({a,b} = o); a + ',' + b", 'object destructure'],
  ['var x,y; [x,y] = [3,4]; x + "," + y', 'array destructure'],
  ['var x,y; [x,,y] = [1,2,3]; x + "," + y', 'array hole'],
  ['var a,b; [a,...b] = [1,2,3]; a + "," + b.length', 'array rest'],
  ['var o={}; ({a: o.x} = {a:5}); o.x', 'member target'],
  ['var a,b; [[a],{b}] = [[7],{b:8}]; a + "," + b', 'nested destructure'],
  ['const a = 1; ({a} = {a:2})', 'const target'],
  ['var a; ({a} = null)', 'nullish RHS'],
  ['1; while (false) { }', 'prev then empty while'],
  ['1; for (var i=0;i<0;i++) { }', 'prev then empty for'],
  ['1; switch (2) { default: }', 'prev then empty switch'],
  ['for (var i = 0; i < 2; i++) { i }', 'for V accumulation'],
  ['var i=0; while (i < 2) { i; i++ }', 'while V accumulation'],
  ['switch (1) { case 1: 8; }', 'switch V'],
  ['switch (1) { case 1: 8; break; case 2: 9; }', 'switch break keeps V'],
  ['L: for (var i=0;i<2;i++) { i; break L; }', 'labelled break keeps V'],
  ['1; { }', 'prev then empty block'],
  ['1; if (false) 2;', 'prev then no-else if'],
  ['do { 3; } while (false)', 'do-while V'],
  ['for (var k in {a:1,b:2}) { k }', 'for-in V'],
  ['L: for (var i=0;i<3;i++) { if (i==1) continue L; i; }', 'labelled continue'],
  ['var n=0; L: while (n<3) { n++; if (n==2) continue L; n }', 'labelled continue while'],
  ['for (var i=0;i<2;i++) { break; }', 'bare break keeps V'],
];
for (const [src, label] of cases) {
  const ctx = vm.createContext({ console });
  let result;
  try {
    const r = vm.runInContext(src, ctx);
    result = { kind: 'ok', value: r === undefined ? 'undefined' : String(r) };
  } catch (e) {
    result = { kind: 'throw', name: e.name };
  }
  console.log(JSON.stringify({ label, src, ...result }));
}
