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
