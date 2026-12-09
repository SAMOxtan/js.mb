// Single source of truth for the Node-side four-tuple observation.
//
// The differential corpus asserts that every semantics-preserving source
// transform leaves ALL FOUR observables unchanged within a group:
//   1. completion value
//   2. thrown error (constructor name; message text is not observable)
//   3. observable side-effect trace (console output)
//   4. final global state (own-key inventory of the global object)
//
// metamorphic.py and check_detectors.mjs both import `observe` from here, so
// the MoonBit host's `observe` (src/host/host.mbt) and the reference oracle
// cannot drift into two different notions of "equivalent".
import vm from 'node:vm';
import fs from 'node:fs';
import { pathToFileURL } from 'node:url';

export function observe(src) {
  const trace = [];
  // Each variant gets a FRESH context: global state must not leak between
  // variants, or the differential check would pass vacuously.
  const sandbox = {
    console: { log: (...args) => trace.push(args.map(x => String(x)).join(' ')) },
  };
  const ctx = vm.createContext(sandbox);
  let completion;
  let error = '';
  try {
    const v = vm.runInContext(src, ctx);
    completion = 'OK:' + String(v);
  } catch (e) {
    completion = 'ERR';
    error = e && e.name ? e.name : 'Error';
  }
  let keys = [];
  try {
    keys = Object.getOwnPropertyNames(sandbox).sort();
  } catch (_) {
    keys = [];
  }
  return [completion, error, trace.join('\n'), keys.join(',')];
}

export const FIELDS = ['completion', 'error', 'trace', 'global_keys'];

export function run(groups) {
  let bad = 0;
  let total = 0;
  const divergences = [];
  for (const g of groups) {
    const obs = g.srcs.map(observe);
    const base = obs[0];
    for (let i = 0; i < obs.length; i++) {
      total++;
      const changed = FIELDS.filter((_, k) => obs[i][k] !== base[k]);
      if (changed.length) {
        divergences.push({
          group: g.name, index: i, fields: changed,
          base, got: obs[i], src: g.srcs[i],
        });
        bad++;
      }
    }
  }
  return { total, bad, divergences };
}

const isMain = process.argv[1] &&
  import.meta.url === pathToFileURL(process.argv[1]).href;
if (isMain) {
  let data = '';
  process.stdin.on('data', d => (data += d));
  process.stdin.on('end', () => {
    const groups = JSON.parse(data);
    const result = run(groups);
    for (const d of result.divergences) {
      console.log('DIVERGE ' + d.group + ' #' + d.index +
                  ' fields=' + d.fields.join('+') +
                  ' base=' + JSON.stringify(d.base) +
                  ' got=' + JSON.stringify(d.got) +
                  ' src=' + JSON.stringify(d.src));
    }
    console.log(JSON.stringify({
      total: result.total, bad: result.bad, divergences: result.bad,
      node_major: parseInt(process.versions.node, 10), node: process.version,
    }));
    process.exit(result.bad ? 1 : 0);
  });
}
