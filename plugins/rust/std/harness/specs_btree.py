"""BTreeMap and BTreeSet against the real std: operation sequences, set operations."""
import random
from core import *

KINDS = [('u64', 'u64'), ('i32', 'u8'), ('str', 'u64'), ('u8', 'u32')]
M = 'std::collections::BTreeMap::<K, V, A>::'
S = 'std::collections::BTreeSet::<T, A>::'


def pool(t, rng, n):
    vals, tries = [], 0
    while len(vals) < n and tries < 300:
        tries += 1
        v = gen(ty(t), rng)
        if all(v.nm != w.nm for w in vals):
            vals.append(v)
    return vals


def map_case(i, kt, vt, rng):
    kp = pool(kt, rng, rng.choice([3, 8, 20]))
    vp = pool(vt, rng, 5)
    seq = []
    for _ in range(rng.choice([4, 12, 40, 80])):
        r = rng.random()
        k = rng.choice(kp)
        seq.append(('ins', k, rng.choice(vp)) if r < 0.55 else ('rem', k, None) if r < 0.8 else ('get', k, None))
    cmp = f't.cmp_{kt}'
    kn, vn = nm_ty(ty(kt)), nm_ty(ty(vt))
    nm = f'(let m0 (the (BMap {kn} {vn}) ("std::collections::BTreeMap::<K, V>::new"))\n  (let r0 (arr.empty (Option {vn}))\n'
    rs = [f'let mut m: std::collections::BTreeMap<{rs_ty(ty(kt))}, {rs_ty(ty(vt))}> = std::collections::BTreeMap::new();',
          f'let mut r: Vec<Option<{rs_ty(ty(vt))}>> = Vec::new();']
    cur, rcur, depth = 'm0', 'r0', 2
    for j, (op, k, v) in enumerate(seq, 1):
        m1, r1, p = f'm{j}', f'r{j}', f'p{j}'
        if op == 'ins':
            nm += f'  (let {p} ("{M}insert" {cmp} {cur} {k.nm} {v.nm})\n  (let {m1} (case {p} (T2 (a b) b))\n  (let {r1} (arr.push {rcur} (case {p} (T2 (a b) a)))\n'
            rs.append(f'r.push(m.insert({k.rs}, {v.rs}));'); depth += 3
        elif op == 'rem':
            nm += f'  (let {p} ("{M}remove" {cmp} {cur} {k.nm})\n  (let {m1} (case {p} (T2 (a b) b))\n  (let {r1} (arr.push {rcur} (case {p} (T2 (a b) a)))\n'
            rs.append(f'r.push(m.remove(&{k.rs}));'); depth += 3
        else:
            nm += f'  (let {m1} {cur}\n  (let {r1} (arr.push {rcur} ("{M}get" {cmp} {cur} {k.nm}))\n'
            rs.append(f'r.push(m.get(&{k.rs}).copied());'); depth += 2
        cur, rcur = m1, r1
    nm += (f'  (T5 {rcur} (h.collect_vec ("{M}iter" {cur})) (h.collect_vec ("{M}keys" {cur})) (h.collect_vec ("{M}values" {cur})) ("{M}len" {cur}))' + ')' * depth)
    rs.append('(r, m.iter().map(|(k, v)| (k.clone(), *v)).collect::<Vec<_>>(), m.keys().cloned().collect::<Vec<_>>(), m.values().copied().collect::<Vec<_>>(), m.len() as u64)')
    raw(f'{M}map<{kt},{vt}>#{i}', nm.replace('\n', ' '), '{ ' + ' '.join(rs) + ' }')


def set_case(i, kt, rng):
    kp = pool(kt, rng, rng.choice([3, 8, 20]))
    seq = []
    for _ in range(rng.choice([4, 12, 40, 80])):
        r = rng.random()
        k = rng.choice(kp)
        seq.append(('ins', k) if r < 0.55 else ('rem', k) if r < 0.85 else ('has', k))
    cmp = f't.cmp_{kt}'
    kn = nm_ty(ty(kt))
    nm = f'(let m0 (the (BMap {kn} unit) ("std::collections::BTreeSet::<T>::new"))\n  (let r0 (arr.empty bool)\n'
    rs = [f'let mut m: std::collections::BTreeSet<{rs_ty(ty(kt))}> = std::collections::BTreeSet::new();', 'let mut r: Vec<bool> = Vec::new();']
    cur, rcur, depth = 'm0', 'r0', 2
    for j, (op, k) in enumerate(seq, 1):
        m1, r1, p = f'm{j}', f'r{j}', f'p{j}'
        if op in ('ins', 'rem'):
            f = 'insert' if op == 'ins' else 'remove'
            nm += f'  (let {p} ("{S}{f}" {cmp} {cur} {k.nm})\n  (let {m1} (case {p} (T2 (a b) b))\n  (let {r1} (arr.push {rcur} (case {p} (T2 (a b) a)))\n'
            rs.append(f'r.push(m.{f}({"" if op == "ins" else "&"}{k.rs}));'); depth += 3
        else:
            nm += f'  (let {m1} {cur}\n  (let {r1} (arr.push {rcur} ("{S}contains" {cmp} {cur} {k.nm}))\n'
            rs.append(f'r.push(m.contains(&{k.rs}));'); depth += 2
        cur, rcur = m1, r1
    nm += (f'  (T4 {rcur} (h.collect_vec ("{S}iter" {cur})) ("{S}len" {cur}) ("{S}first" {cur}))' + ')' * depth)
    rs.append('(r, m.iter().cloned().collect::<Vec<_>>(), m.len() as u64, m.first().cloned())')
    raw(f'{S}set<{kt}>#{i}', nm.replace('\n', ' '), '{ ' + ' '.join(rs) + ' }')


for kt, vt in KINDS:
    for i in range(30):
        map_case(i, kt, vt, random.Random(f'bmap:{kt}:{i}'))
for kt, _ in KINDS:
    for i in range(30):
        set_case(i, kt, random.Random(f'bset:{kt}:{i}'))

# set operations over two arrays
for op in ['union', 'difference', 'intersection']:
    spec(S + op, ['[T]', '[T]'], f'{{ let a: std::collections::BTreeSet<_> = $0.into_iter().collect(); let b: std::collections::BTreeSet<_> = $1.into_iter().collect(); a.{op}(&b).cloned().collect::<Vec<_>>() }}',
         nm=f'(h.collect_vec ("{S}{op}" t.cmp_@n(T) ("<std::collections::BTreeSet<T> as std::convert::From<[T; N]>>::from" t.cmp_@n(T) $0) ("<std::collections::BTreeSet<T> as std::convert::From<[T; N]>>::from" t.cmp_@n(T) $1)))',
         inst={'T': ['u64', 'i32', 'str', 'u8']}, n=24)
spec(S + 'is_disjoint', ['[T]', '[T]'], '{ let a: std::collections::BTreeSet<_> = $0.into_iter().collect(); let b: std::collections::BTreeSet<_> = $1.into_iter().collect(); a.is_disjoint(&b) }',
     nm='("' + S + 'is_disjoint" t.cmp_@n(T) ("<std::collections::BTreeSet<T> as std::convert::From<[T; N]>>::from" t.cmp_@n(T) $0) ("<std::collections::BTreeSet<T> as std::convert::From<[T; N]>>::from" t.cmp_@n(T) $1))',
     inst={'T': ['u64', 'i32', 'str', 'u8']}, n=24)
spec('<std::collections::BTreeSet<T, A> as std::cmp::PartialEq>::eq', ['[T]', '[T]'], '{ let a: std::collections::BTreeSet<_> = $0.into_iter().collect(); let b: std::collections::BTreeSet<_> = $1.into_iter().collect(); a == b }',
     nm='("<std::collections::BTreeSet<T, A> as std::cmp::PartialEq>::eq" t.eq_@n(T) ("<std::collections::BTreeSet<T> as std::convert::From<[T; N]>>::from" t.cmp_@n(T) $0) ("<std::collections::BTreeSet<T> as std::convert::From<[T; N]>>::from" t.cmp_@n(T) $1))',
     inst={'T': ['u64', 'u8']}, n=20)
