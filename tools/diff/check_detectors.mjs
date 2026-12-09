// Prove that each of the four observables is INDEPENDENTLY effective.
//
// Every negative control is a pair (src, bad) designed to change exactly one
// field of the four-tuple. If any field of the observation were a constant,
// or if two fields were collapsed into one, the corresponding control would
// stop diverging and this gate fails. A self-consistency oracle alone cannot
// detect a dumb observation function; this is that missing check.
import { observe, FIELDS } from './quad_oracle.mjs';
import fs from 'node:fs';

const doc = JSON.parse(fs.readFileSync(
  new URL('./negative_controls.json', import.meta.url), 'utf8'));
let bad = 0;
for (const c of doc.controls) {
  const a = observe(c.src);
  const b = observe(c.bad);
  const changed = FIELDS.filter((_, k) => a[k] !== b[k]);
  const ok = changed.length === 1 && changed[0] === c.detector;
  if (!ok) {
    console.log('DETECTOR FAIL ' + c.name +
                ' expected=' + c.detector + ' changed=' + changed.join('+') +
                ' base=' + JSON.stringify(a) + ' bad=' + JSON.stringify(b));
    bad++;
  } else {
    console.log('  detector ' + c.detector + ': isolated OK');
  }
}
console.log(JSON.stringify({ controls: doc.controls.length, bad }));
process.exit(bad ? 1 : 0);
