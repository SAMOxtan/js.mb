#!/usr/bin/env python3
"""Seconds-level leverage scan: cluster red cases by GENERATED TEMPLATE.

R73's 896-green breakthrough came from noticing 44 case-sources x 10
templates = one feature matrix. This tool makes that recognition a routine
command instead of an ad-hoc 2-minute script:
  python3 tools/t262/leverage_scan.py --run <id> --top 25 [--min 60]
Columns: cluster size, red rate, dominant directory, representative case,
frontmatter fingerprint (features/includes), skeleton hash.

Skeleton = source with frontmatter/copyright/strings/numbers/identifiers
normalised; generated templates share one skeleton. Also prints API-token
clusters (`X.prototype.Y`, `X.Y(`, `new X`), near-fully-red directory
prefixes (whole capability layers), and esid clusters.

SPEED: the 87 MB corpus decompression + regex pass is done ONCE and cached
in leverage_cache.pkl, keyed by (size, mtime_ns) of full_suite.json.gz.
First scan ~2.2 s, every later scan ~0.15 s.
"""
import argparse, collections, gzip, io, json, os, pickle, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, '..', '..'))
CACHE = os.path.join(HERE, 'leverage_cache.pkl')


def load_json_gz(path):
    return json.loads(gzip.decompress(io.open(path, 'rb').read()))


def frontmatter(src):
    m = re.search(r'/\*---(.*?)---\*/', src, re.S)
    if not m:
        return (), ()
    b = m.group(1)
    feats = re.search(r'features:\s*\[(.*?)\]', b, re.S)
    incs = re.search(r'includes:\s*\[(.*?)\]', b, re.S)
    f = tuple(sorted(x.strip().strip('\'"') for x in feats.group(1).split(',') if x.strip())) if feats else ()
    i = tuple(sorted(x.strip().strip('\'"') for x in incs.group(1).split(',') if x.strip())) if incs else ()
    return f, i


def skeleton(src):
    s = re.sub(r'/\*---.*?---\*/', '', src, flags=re.S)
    s = re.sub(r'//[^\n]*', '', s)
    s = re.sub(r'"(?:\\.|[^"\\])*"', '"S"', s)
    s = re.sub(r"'(?:\\.|[^'\\])*'", "'S'", s)
    s = re.sub(r'`(?:\\.|[^`\\])*`', '`S`', s)
    s = re.sub(r'\b\d+(?:\.\d+)?\b', 'N', s)
    s = re.sub(r'\b[A-Za-z_$][A-Za-z0-9_$]*\b', 'I', s)
    s = re.sub(r'\s+', '', s)
    return s[:400]


def api_tokens(src):
    t = set()
    for m in re.finditer(r'\b([A-Z][A-Za-z0-9]*)\.prototype\.([A-Za-z0-9_$]+)', src):
        t.add(m.group(1) + '.prototype.' + m.group(2))
    for m in re.finditer(r'\b([A-Z][A-Za-z0-9]*)\.([A-Za-z0-9_$]+)\s*\(', src):
        t.add(m.group(1) + '.' + m.group(2))
    return t


def esid(src):
    m = re.search(r'esid:\s*(\S+)', src)
    return m.group(1).strip() if m else ''


def corpus_features(suite_path):
    """(features, includes, skeleton, api tokens, esid) per path, cached."""
    st = os.stat(suite_path)
    sig = (st.st_size, st.st_mtime_ns)
    try:
        with open(CACHE, 'rb') as f:
            c = pickle.load(f)
        if c['sig'] == sig:
            return c['feats']
    except Exception:
        pass
    suite = load_json_gz(suite_path)['files']
    feats = {}
    for path, src in suite.items():
        f, i = frontmatter(src)
        feats[path] = (f, i, skeleton(src), api_tokens(src), esid(src))
    try:
        with open(CACHE, 'wb') as f:
            pickle.dump({'sig': sig, 'feats': feats}, f, protocol=4)
    except Exception:
        pass
    return feats


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--run', required=True)
    ap.add_argument('--top', type=int, default=25)
    ap.add_argument('--min', type=int, default=60)
    ap.add_argument('--timing', action='store_true')
    a = ap.parse_args()
    import time
    t0 = time.time()
    d = load_json_gz(ROOT + '/tools/t262/ci_failures_' + str(a.run) + '.json.gz')
    red = {c['id']: c['actual'] for c in d['failed_cases']}
    idx = load_json_gz(ROOT + '/tools/t262/full_index.json.gz')['cases']
    feats = corpus_features(ROOT + '/tools/t262/full_suite.json.gz')
    if a.timing:
        print('[timing] load %.4fs' % (time.time() - t0))

    bypath = collections.defaultdict(list)
    for c in idx:
        bypath[c['path']].append(c['id'])

    skel_cl = collections.defaultdict(list)
    token_cl = collections.defaultdict(list)
    es_cl = collections.defaultdict(lambda: [0, 0])
    for path, ids in bypath.items():
        r = [x for x in ids if x in red]
        if not r:
            continue
        f, i, sk, toks, es = feats.get(path, ((), (), '', set(), ''))
        skel_cl[(f, i, sk)].append((path, len(r), len(ids)))
        for t in toks:
            token_cl[t].append((path, len(r), len(ids)))
        if es:
            es_cl[es][0] += len(ids)
            es_cl[es][1] += len(r)

    # Whole-capability prefixes with >=90% red rate.
    pref = collections.defaultdict(lambda: [0, 0])
    for path, ids in bypath.items():
        r = sum(1 for x in ids if x in red)
        parts = path.split('/')
        for depth in range(3, min(len(parts), 9) + 1):
            k = '/'.join(parts[:depth])
            pref[k][0] += len(ids)
            pref[k][1] += r
    rows = [(v[1], v[0], k) for k, v in pref.items()
            if v[0] >= a.min and v[1] >= a.min and v[1] / v[0] >= 0.90]
    rows.sort(key=lambda x: (-x[2].count('/'), -x[0]))
    kept = []
    for r, t, k in rows:
        if any(k.startswith(j + '/') for j in kept):
            continue
        kept.append(k)
        print(f'{r:6d} /{t:6d}  {100.0 * r / t:5.1f}%  {k}')
        if len(kept) >= a.top * 2:
            break

    def dump(title, cl, keyfmt):
        rows = []
        for k, v in cl.items():
            nred = sum(x[1] for x in v)
            ntot = sum(x[2] for x in v)
            if nred < a.min:
                continue
            dom = collections.Counter('/'.join(x[0].split('/')[:5]) for x in v).most_common(1)[0][0]
            rows.append((nred, ntot, dom, v[0][0], keyfmt(k)))
        rows.sort(reverse=True)
        print('\n===', title, '===')
        for nred, ntot, dom, rep, key in rows[:a.top]:
            print(f'{nred:6d} /{ntot:6d}  {dom[:58]:58s} {rep.split("/")[-1][:48]:48s} {key[:120]}')

    print('\n=== near-fully-red directory prefixes (capability layers) ===')
    # (printed above; keep the section label adjacent for readability)
    dump('generated-template clusters (features | includes | skeleton)',
         skel_cl, lambda k: 'F:' + ','.join(k[0][:4]) + ' | I:' + ','.join(k[1][:3]))
    dump('API-token clusters', token_cl, lambda k: 'T:' + k)
    ers = sorted(((v[1], v[0], k) for k, v in es_cl.items() if v[1] >= a.min), reverse=True)
    print('\n=== esid clusters ===')
    for r, t, k in ers[:a.top]:
        print(f'{r:6d} /{t:6d}  {k}')
    if a.timing:
        print('[timing] total %.4fs' % (time.time() - t0))


if __name__ == '__main__':
    main()
