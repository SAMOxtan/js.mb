// Independent P2 oracle. Node runs every spec case and either emits the
// expectation table (--emit) or checks the checked-in expectations.
// Normalisation must match p2_obs() in the generated MoonBit test file.
import vm from 'node:vm';
import fs from 'node:fs';

const FILE = new URL('./spec_cases.json', import.meta.url);
const data = JSON.parse(fs.readFileSync(FILE, 'utf8'));
const emit = process.argv.includes('--emit');

function observe(src) {
  const ctx = vm.createContext({ console });
  try {
    const v = vm.runInContext(src, ctx);
    return v === undefined ? 'undefined' : String(v);
  } catch (e) {
    return 'ERR:' + (e && e.name ? e.name : 'Error');
  }
}

const out = [];
let bad = 0;
for (const c of data.cases) {
  const got = observe(c.src);
  if (emit) {
    out.push({ ...c, expect: got });
  } else if (got !== c.expect) {
    console.log('DIVERGE ' + c.id + ' [' + c.clause + '] expected=' +
                JSON.stringify(c.expect) + ' node=' + JSON.stringify(got) +
                ' src=' + JSON.stringify(c.src));
    bad++;
  }
}
if (emit) {
  console.log(JSON.stringify(out, null, 2));
} else {
  console.log(JSON.stringify({
    total: data.cases.length, bad, divergences: bad,
    node: process.version, node_major: parseInt(process.versions.node, 10),
  }));
  process.exit(bad ? 1 : 0);
}
