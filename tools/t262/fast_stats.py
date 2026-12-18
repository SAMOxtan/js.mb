#!/usr/bin/env python3
"""Unified fast analysis entry point for the M7 loop.

Reads the columnar `meta_cache.pkl` (no gzip, no JSON, no 95 MB source blob)
plus one small `ci_failures_<run>.json.gz`. Typical call < 0.15 s.

Examples:
  # 近全红 feature 族（选下一轮巨量杠杆）
  python3 tools/t262/fast_stats.py --near-full-red
  # 按 feature / 目录 / ID / 失败消息 出表
  python3 tools/t262/fast_stats.py --by feature --limit 20
  python3 tools/t262/fast_stats.py --by dir --depth 4
  python3 tools/t262/fast_stats.py --by id
  python3 tools/t262/fast_stats.py --by actual
  # 两次 CI 对账（转绿 / 新红按 ID）
  python3 tools/t262/fast_stats.py --diff 50190236307 50199251718
  # 指定 run，或输出 JSON 给别的脚本
  python3 tools/t262/fast_stats.py --run 50202870046 --by feature --json
  # 只看某个族
  python3 tools/t262/fast_stats.py --by dir --filter 'Promise/allKeyed'

Auto-rebuilds the cache when `full_index.json.gz` changed.
Usage: python3 tools/t262/fast_stats.py [options] [--repo /path]
"""
import argparse
import collections
import gzip
import json
import os
import pickle
import sys
import time

T0 = time.perf_counter()


def opt():
    a = argparse.ArgumentParser()
    a.add_argument('--repo', default='/data/workspace/js.mb')
    a.add_argument('--run', default='')
    a.add_argument('--by', default='feature',
                   choices=['feature', 'dir', 'id', 'actual', 'tier', 'cap', 'expected'])
    a.add_argument('--depth', type=int, default=4)
    a.add_argument('--limit', type=int, default=25)
    a.add_argument('--filter', default='')
    a.add_argument('--near-full-red', action='store_true')
    a.add_argument('--diff', nargs=2, metavar=('BASE', 'NEW'))
    a.add_argument('--json', action='store_true')
    a.add_argument('--timing', action='store_true')
    return a.parse_args()


def load_meta(P):
    path = P + 'meta_cache.pkl'
    src = P + 'full_index.json.gz'
    st = os.stat(src)
    sig = (st.st_mtime_ns, st.st_size)
    need = not os.path.exists(path)
    if not need:
        with open(path, 'rb') as f:
            head = pickle.load(f)
        need = head.get('v') != 4 or head.get('src_sig') != sig
        m = head
    if need:
        os.system('python3 ' + P + 'build_meta.py --repo ' + P.rsplit('/tools', 1)[0])
        with open(path, 'rb') as f:
            m = pickle.load(f)
    if 'ids' not in m:
        pp, mo = m['path_pool'], m['mode_pool']
        m['ids'] = ['full-gap: ' + pp[m['paths'][i]] + ' [' + mo[m['modes'][i]] + ']'
                    for i in range(m['n'])]
    return m


def latest_run(P):
    xs = []
    for x in os.listdir(P):
        if x.startswith('ci_failures_') and x.endswith('.json.gz'):
            xs.append((os.path.getmtime(P + x), x[12:-8]))
    if not xs:
        raise SystemExit('no ci_failures_*.json.gz found')
    return sorted(xs)[-1][1]


def load_run(P, run):
    p = P + 'ci_failures_' + str(run) + '.json.gz'
    # json.loads(bytes) is ~2.3x faster than json.load(text stream).
    d = json.loads(gzip.decompress(open(p, 'rb').read()))
    return d


def red_of(d):
    return {c['id']: c.get('actual', '') for c in d['failed_cases']}


def path_of(m, i):
    return m['path_pool'][m['paths'][i]]


def keys_of(m, i, by, depth):
    """Return integer pool indices (never strings) for this case."""
    if by == 'feature':
        return m['feats'][i]
    if by == 'dir':
        # dir_at rows hold depths 2,3,4,5,6 at indices 0..4
        k = min(max(depth, 2), 6) - 2
        return (m['dir_at'][m['paths'][i]][k],)
    if by == 'tier':
        return (m['tier'][i],)
    if by == 'cap':
        return (m['cap'][i],)
    if by == 'expected':
        return (m['expected'][i],)
    return ()


SYNTAX_ACTUALS = {'THROW:SyntaxError:parse', 'THROW:SyntaxError:runtime'}


def iid_of(m, i, actual):
    """Same result as issue_map.classify(id, actual), but O(1) lookup."""
    col = m['issues_syntax'] if actual in SYNTAX_ACTUALS else m['issues']
    return m['issue_pool'][col[i]]


def pool_of(m, by):
    return {
        'feature': m['feat_pool'], 'dir': m['dir_pool'],
        'tier': m['tier_pool'], 'cap': m['cap_pool'],
        'expected': m['expected_pool'],
    }.get(by, [])


def main():
    a = opt()
    P = a.repo.rstrip('/') + '/tools/t262/'
    m = load_meta(P)
    t_meta = time.perf_counter() - T0
    n = m['n']

    if a.diff:
        d0, d1 = load_run(P, a.diff[0]), load_run(P, a.diff[1])
        r0, r1 = red_of(d0), red_of(d1)
        green = set(r0) - set(r1)
        new = set(r1) - set(r0)
        t = time.perf_counter() - T0
        out = {
            'base': a.diff[0], 'new': a.diff[1],
            'base_red': len(r0), 'new_red': len(r1),
            'turned_green': len(green), 'newly_failed': len(new),
            'by_id': collections.Counter(),
        }
        idxmap = {x: i for i, x in enumerate(m['ids'])}
        def cid_of(xs, r):
            c = collections.Counter()
            for x in xs:
                i = idxmap.get(x)
                if i is not None:
                    c[iid_of(m, i, r.get(x, ''))] += 1
            return c
        cg = cid_of(green, r0)
        cn = cid_of(new, r1)
        out['green_by_id'] = cg.most_common()
        out['new_by_id'] = cn.most_common()
        if a.json:
            print(json.dumps(out, ensure_ascii=False, default=list))
        else:
            print(f"base {a.diff[0]}: {len(r0)} red | new {a.diff[1]}: {len(r1)} red")
            print(f"turned green: {len(green)}   newly failed: {len(new)}")
            print('green by ID:', cg.most_common())
            print('new by ID  :', cn.most_common())
        if a.timing:
            print('load_meta', round(t_meta, 4), 's | total', round(t, 4), 's')
        return

    run = a.run or latest_run(P)
    d = load_run(P, run)
    red = red_of(d)
    red_set = set(red)
    t_run = time.perf_counter() - T0 - t_meta
    # id -> row index, built once (strings only, no decompression).
    idx = {x: i for i, x in enumerate(m['ids'])}
    flt = a.filter

    if a.by == 'id':
        tot = collections.Counter(m['issue_pool'][k] for k in m['issues'])
        fail = collections.Counter()
        for x, act in red.items():
            i = idx.get(x)
            if i is not None:
                fail[iid_of(m, i, act)] += 1
        rows = [(k, v, fail[k]) for k, v in tot.items()]
        header = ('ID', 'total', 'red')
    elif a.by == 'actual':
        c = collections.Counter(red.values())
        rows = [(k, v, v) for k, v in c.most_common()]
        header = ('actual', 'red', 'red')
    else:
        tot = collections.Counter()
        fail = collections.Counter()
        for i in range(n):
            cid = m['ids'][i]
            if flt and flt not in path_of(m, i):
                continue
            ks = keys_of(m, i, a.by, a.depth)
            if a.by == 'feature' and not ks:
                continue
            for k in ks:
                tot[k] += 1
                if cid in red_set:
                    fail[k] += 1
        pool = pool_of(m, a.by)
        rows = [(pool[k] if k < len(pool) else str(k), v, fail[k])
                for k, v in tot.items()]
        header = (a.by, 'total', 'red')

    near = []
    if a.near_full_red:
        for k, v, f in rows:
            if v >= 80 and f / v >= 0.60:
                near.append((k, v, f, round(100 * f / v, 1)))
        near.sort(key=lambda x: -x[2])
        rows = [(k, v, f) for k, v, f, _ in near]
        if not a.json:
            print('=== 近全红族（total>=80, red>=60%）===')
            for k, v, f, pc in near[:a.limit]:
                print(f'  {f:5d} /{v:5d}  {pc:5.1f}%  {k}')
    rows.sort(key=lambda x: (-x[2], -x[1]))
    if a.json:
        print(json.dumps({
            'run': run, 'by': a.by,
            'rows': rows[:a.limit],
            'near_full_red': near[:a.limit],
        }, ensure_ascii=False))
    else:
        if not a.near_full_red:
            print(f"run {run} | {len(red)} red / {n} cases | by {a.by}")
            print(f"{header[0]:<60s} {header[1]:>7s} {header[2]:>7s} {'rate':>7s}")
            for k, v, f in rows[:a.limit]:
                print(f'  {str(k)[:58]:<58s} {v:7d} {f:7d} {100*f/v:6.1f}%')
    if a.timing:
        t = time.perf_counter() - T0
        print(f'[timing] meta {t_meta:.4f}s + run {t_run:.4f}s = total {t:.4f}s')


if __name__ == '__main__':
    main()
