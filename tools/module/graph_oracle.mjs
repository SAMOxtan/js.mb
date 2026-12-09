// Independent four-tuple oracle for the P3 module-graph corpus.
//
// Run: node --experimental-vm-modules tools/module/graph_oracle.mjs
//
// It evaluates every graph with Node's real module graph (vm.SourceTextModule
// + linker + TLA), then writes the observed four-tuple back into
// graph_cases.json. Nothing in this file consults js.mb: the expectation is
// derived from a second, independent implementation.
import fs from 'node:fs';
import crypto from 'node:crypto';
import vm from 'node:vm';

const HERE = new URL('./', import.meta.url);
const FILE = new URL('./graph_cases.json', import.meta.url);

// js.mb's ToString / format_num projection. Keeping this in one place makes
// the comparison meaningful instead of "accidentally equal".
function fmt(v) {
  if (v === undefined) return 'undefined';
  if (v === null) return 'null';
  if (typeof v === 'boolean') return v ? 'true' : 'false';
  if (typeof v === 'number') {
    if (Number.isNaN(v)) return 'NaN';
    if (v === Infinity) return 'Infinity';
    if (v === -Infinity) return '-Infinity';
    if (v === 0) return '0';
    return String(v);
  }
  if (typeof v === 'string') return v;
  if (typeof v === 'bigint') return String(v);
  if (typeof v === 'symbol') return 'Symbol(' + String(v.description) + ')';
  if (typeof v === 'function') return 'function';
  if (Array.isArray(v)) {
    return v.map(x => (x === undefined || x === null) ? '' : fmt(x)).join(',');
  }
  if (v instanceof Error) return v.name + ': ' + v.message;
  // ECMAScript ToString for an object goes through
  // Object.prototype.toString, which honours @@toStringTag. A module
  // namespace therefore stringifies as "[object Module]" (10.4.6.4),
  // matching the engine's to_string projection.
  return Object.prototype.toString.call(v);
}

function logArgs(args) {
  return args.map(fmt).join(' ');
}

async function evaluateGraph(entry, modules) {
  const lines = [];
  const context = vm.createContext({
    console: { log: (...args) => { lines.push(logArgs(args)); } },
  });
  const cache = new Map();

  function getModule(spec) {
    if (cache.has(spec)) return cache.get(spec);
    if (!Object.prototype.hasOwnProperty.call(modules, spec)) {
      throw new Error('Failed to resolve module specifier ' + spec);
    }
    const mod = new vm.SourceTextModule(modules[spec], {
      context,
      identifier: spec,
      initializeImportMeta(meta, m) { meta.url = m.identifier; },
      importModuleDynamically: async (specifier) => {
        // Reject the returned Promise directly (instead of throwing through
        // vm's linker wrapper) so the reason keeps its TypeError identity,
        // exactly as the host hook contract does.
        if (!Object.prototype.hasOwnProperty.call(modules, specifier)) {
          return Promise.reject(new TypeError(
            'Failed to resolve module specifier ' + specifier));
        }
        const child = getModule(specifier);
        if (child.status === 'unlinked') await child.link(linker);
        if (child.status === 'linked') await child.evaluate();
        return child;
      },
    });
    cache.set(spec, mod);
    return mod;
  }

  const linker = (specifier) => getModule(specifier);
  const main = getModule(entry);
  let error = '';
  try {
    await main.link(linker);
    await main.evaluate();
    // Let TLA / dynamic-import microtasks settle before reading namespaces.
    for (let i = 0; i < 8; i += 1) await Promise.resolve();
  } catch (e) {
    error = (e && e.name ? e.name : 'Error') + ':runtime';
  }

  const state = [];
  for (const [spec, mod] of cache) {
    let ns;
    try { ns = mod.namespace; } catch { continue; }
    if (!ns) continue;
    for (const key of Object.getOwnPropertyNames(ns)) {
      let value;
      try { value = ns[key]; } catch { value = undefined; }
      state.push(spec + '.' + key + '=' + fmt(value));
    }
  }
  state.sort();
  const tuple = [
    error ? 'ERR' : 'OK:undefined',
    error,
    lines.join('\n'),
    error ? '' : state.join(';'),
  ].join('|');
  return tuple;
}

async function main() {
  const doc = JSON.parse(fs.readFileSync(FILE, 'utf8'));
  const major = Number(process.versions.node.split('.')[0]);
  if (major !== doc.node_major) {
    console.error('NODE_MAJOR_MISMATCH', major, doc.node_major);
    process.exit(1);
  }
  let bad = 0;
  for (const c of doc.cases) {
    const got = await evaluateGraph(c.entry, c.modules);
    if (c.expect && c.expect !== got) {
      console.error('ORACLE_DRIFT', c.name, '\n  old:', JSON.stringify(c.expect),
        '\n  new:', JSON.stringify(got));
    }
    c.expect = got;
    if (got.startsWith('ERR')) bad += 1;
  }
  fs.writeFileSync(FILE, JSON.stringify(doc, null, 1) + '\n');
  console.log(JSON.stringify({
    node: process.version, major, total: doc.cases.length, errors: bad,
    digest: crypto.createHash('sha256')
      .update(JSON.stringify(doc.cases)).digest('hex').slice(0, 16),
  }));
}

// ESM has no require(); recompute the digest inline instead.
await main();
