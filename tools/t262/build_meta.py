#!/usr/bin/env python3
"""Build the compact columnar analysis cache once.

Why: `full_index.json.gz` is 35 MB of text / 99,014 dicts and costs ~0.3-0.7s
+ ~130 MB peak to parse on EVERY analysis process; `full_suite.json.gz` is
95 MB of source text that we only ever read for frontmatter, even though
`full_index` already carries features/includes/tier/capability/expected.

This script turns that into a ~5 MB pickle of integer-coded columns:
  - string pools for paths, features, dirs, expected, tier, capability
  - per-case integer indices (modes packed into a bytearray)
so subsequent analysis is pure integer counting, no gzip / no JSON / no
54,319 Python source strings. The 99,014 `id` strings are NOT stored:
they are rebuilt in ~0.04s from (path_pool index, mode index).

Rebuild only when `full_index.json.gz`'s sha changes (detected automatically
by fast_stats.py) or test262 is updated.

Usage: python3 tools/t262/build_meta.py [--repo /data/workspace/js.mb]
"""
import gzip
import json
import os
import pickle
import sys
import time

R = sys.argv[2] if len(sys.argv) > 2 and sys.argv[1] == '--repo' else '/data/workspace/js.mb'
P = R + '/tools/t262/'
OUT = P + 'meta_cache.pkl'


def main():
    t0 = time.perf_counter()
    raw = gzip.decompress(open(P + 'full_index.json.gz', 'rb').read())
    d = json.loads(raw)
    cases = d['cases']
    n = len(cases)
    print('parsed', n, 'cases in', round(time.perf_counter() - t0, 3), 's')

    def pool(getter):
        p, seen = [], {}
        out = []
        for c in cases:
            v = getter(c)
            if v not in seen:
                seen[v] = len(p)
                p.append(v)
            out.append(seen[v])
        return p, out

    t1 = time.perf_counter()
    path_pool, paths = pool(lambda c: c['path'])
    feat_pool_src = {}
    feats = []
    for c in cases:
        fs = c.get('features') or []
        t = []
        for f in fs:
            if f not in feat_pool_src:
                feat_pool_src[f] = len(feat_pool_src)
            t.append(feat_pool_src[f])
        feats.append(tuple(t))
    feat_pool = list(feat_pool_src)
    # Directory prefixes at several depths, coded once per unique path.
    dir_pool, dir_seen = [], {}
    dir_at = []
    for q in path_pool:
        parts = q.split('/')
        row = []
        for dep in (2, 3, 4, 5, 6):
            key = '/'.join(parts[:dep])
            if key not in dir_seen:
                dir_seen[key] = len(dir_pool)
                dir_pool.append(key)
            row.append(dir_seen[key])
        dir_at.append(tuple(row))
    expected_pool, expected = pool(lambda c: c.get('expected', ''))
    tier_pool, tier = pool(lambda c: c.get('tier', ''))
    cap_pool, cap = pool(lambda c: c.get('capability', ''))
    mode_pool, mode_idx = pool(lambda c: c.get('mode', ''))
    modes = bytearray(mode_idx)
    inc_pool, inc_src = {}, []
    for c in cases:
        row = []
        for x in (c.get('includes') or []):
            if x not in inc_pool:
                inc_pool[x] = len(inc_pool)
            row.append(inc_pool[x])
        inc_src.append(tuple(row))
    src_len = [c.get('src_len', 0) for c in cases]

    # Pre-classify the debt ID once (99,014 `classify` calls cost ~1s on
    # every --by id / --diff invocation); store it as an integer column.
    sys.path.insert(0, P)
    from issue_map import classify
    issue_pool, issue_seen = [], {}
    def issue_idx(x):
        if x not in issue_seen:
            issue_seen[x] = len(issue_pool)
            issue_pool.append(x)
        return issue_seen[x]
    # classify() depends on `actual` ONLY for the I-001 SyntaxError rule.
    # Precompute both outcomes per unique path so runtime is a pure lookup
    # and stays bit-identical with close_issue.py's classify(id, actual).
    path_iid = {}
    for q in path_pool:
        path_iid[q] = (issue_idx(classify(q, '')),
                       issue_idx(classify(q, 'THROW:SyntaxError:parse')))
    issues = []
    issues_syntax = []
    for i in range(len(cases)):
        a, b = path_iid[path_pool[paths[i]]]
        issues.append(a)
        issues_syntax.append(b)

    st = os.stat(P + 'full_index.json.gz')
    meta = {
        'v': 4,
        'src_sig': (st.st_mtime_ns, st.st_size),
        'sha': d.get('sha', ''),
        'digest': d.get('digest', ''),
        'n': n,
        'paths': paths,
        'path_pool': path_pool,
        'modes': modes,
        'mode_pool': mode_pool,
        'feats': feats,
        'feat_pool': feat_pool,
        'dir_at': dir_at,
        'dir_pool': dir_pool,
        'expected': expected,
        'expected_pool': expected_pool,
        'tier': tier,
        'tier_pool': tier_pool,
        'cap': cap,
        'cap_pool': cap_pool,
        'includes': inc_src,
        'inc_pool': list(inc_pool),
        'src_len': src_len,
        'issues': issues,
        'issues_syntax': issues_syntax,
        'issue_pool': issue_pool,
    }
    with open(OUT, 'wb') as f:
        pickle.dump(meta, f, protocol=5)
    print('wrote', OUT, os.path.getsize(OUT), 'bytes in',
          round(time.perf_counter() - t1, 3), 's')
    print('pools: paths', len(path_pool), 'feats', len(feat_pool),
          'dirs', len(dir_pool), 'expected', len(expected_pool))
    print('TOTAL build', round(time.perf_counter() - t0, 3), 's')


if __name__ == '__main__':
    main()
