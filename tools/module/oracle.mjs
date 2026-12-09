// Independent syntax oracle for ParseModule / ParseScript.
// Run with: node --experimental-vm-modules tools/module/oracle.mjs
// It re-derives `expect` from Node for every node-oracle case and fails if
// any expectation in cases.json is wrong. Engine-only cases (explicit
// non-goals rejected by js.mb) are listed but not judged here.
import fs from 'node:fs';
import vm from 'node:vm';
const doc = JSON.parse(fs.readFileSync(new URL('./cases.json', import.meta.url), 'utf8'));
const major = Number(process.versions.node.split('.')[0]);
if (major !== doc.node_major) {
  console.error(`NODE_MAJOR_MISMATCH expected ${doc.node_major}, got ${major}`);
  process.exit(1);
}
let bad = 0;
const out = [];
for (const c of doc.cases) {
  let expect = c.expect;
  if (c.oracle === 'node') {
    let ok = true;
    try {
      if (c.goal === 'module') new vm.SourceTextModule(c.src);
      else new vm.Script(c.src);
    } catch (e) { ok = false; }
    const derived = ok ? 'ok' : 'syntax';
    if (derived !== c.expect) {
      console.error(`ORACLE_MISMATCH ${c.name}: cases.json=${c.expect} node=${derived} src=${JSON.stringify(c.src)}`);
      bad++;
    }
    expect = derived;
  }
  out.push({ name: c.name, goal: c.goal, expect, oracle: c.oracle,
             summary: c.summary ?? null });
}
if (bad) { console.error(`oracle: ${bad} mismatch(es)`); process.exit(1); }
console.log(JSON.stringify({ node: process.version, major, total: out.length,
  node_checked: out.filter(x => x.oracle === 'node').length, bad }));
