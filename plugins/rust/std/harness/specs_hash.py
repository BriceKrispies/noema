"""HashMap and HashSet: the same RandomState seed and the same sequence of operations must give the same
iteration order, length and capacity as the real std (hashbrown's layout), and SipHash-1-3 hash values."""
import random
from core import *

# (key type, value type, size_of::<(K, V)>(), hash model of K, equality closure of K)
HASH = {'u64': 'hash.u64', 'u32': 'hash.u32', 'u8': 'hash.u8', 'i32': 'hash.i32', 'str': 'hash.String'}
MAP_KINDS = [('u64', 'u64', 16), ('u32', 'u32', 8), ('u8', 'u8', 2), ('str', 'u64', 32), ('i32', 'u8', 8)]
M = 'std::collections::HashMap::<K, V, S, A>::'
S = 'std::collections::HashSet::<T, S>::'

class _Seed:
    TEXT = ('let rs: std::hash::RandomState = unsafe { std::mem::transmute::<(u64, u64), std::hash::RandomState>'
            '((@K0@u64, @K1@u64)) };')

    def format(self, k0, k1):
        return self.TEXT.replace('@K0@', str(k0)).replace('@K1@', str(k1))


RS_RANDOM = _Seed()


def seeds(rng):
    return rng.choice([(0, 0), (1, 2), (rng.getrandbits(64), rng.getrandbits(64)), (rng.getrandbits(64), rng.getrandbits(64)),
                       (2 ** 64 - 1, 2 ** 64 - 1), (rng.getrandbits(8), rng.getrandbits(8))])


def pool(t, rng, n):
    vals = []
    tries = 0
    while len(vals) < n and tries < 400:
        tries += 1
        v = gen(ty(t), rng)
        if all(v.nm != w.nm for w in vals):
            vals.append(v)
    return vals


def ops(rng, n, kp, vp):
    out = []
    for _ in range(n):
        r = rng.random()
        k = rng.choice(kp)
        if r < 0.6:
            out.append(('ins', k, rng.choice(vp)))
        elif r < 0.85:
            out.append(('rem', k, None))
        else:
            out.append(('get', k, None))
    return out


def churn_ops(rng, kp, vp, n):
    """Insert a key, remove an old one: many tombstones, so tables rehash in place."""
    out, live = [], []
    for _ in range(n):
        if live and rng.random() < 0.5:
            k = live.pop(rng.randrange(len(live)))
            out.append(('rem', k, None))
        else:
            k = rng.choice(kp)
            out.append(('ins', k, rng.choice(vp)))
            live.append(k)
    return out


def churn2_ops(rng, vp, kp_all, fill):
    """Fill a table close to its load limit, then replace keys one by one (tombstones pile up)."""
    out, live, fresh = [], [], list(kp_all)
    rng.shuffle(fresh)
    for _ in range(fill):
        k = fresh.pop()
        out.append(('ins', k, rng.choice(vp)))
        live.append(k)
    for _ in range(200):
        k = live.pop(rng.randrange(len(live)))
        out.append(('rem', k, None))
        k2 = fresh.pop() if fresh else k
        out.append(('ins', k2, rng.choice(vp)))
        live.append(k2)
        if rng.random() < 0.2:
            out.append(('get', rng.choice(live), None))
    return out


def churn3_ops(rng, vp, kp_all, fill):
    """Fill to the load limit, remove most keys (DELETED bytes in dense runs), then insert again: in-place rehash."""
    out, live, fresh = [], [], list(kp_all)
    rng.shuffle(fresh)
    for _ in range(fill):
        k = fresh.pop()
        out.append(('ins', k, rng.choice(vp)))
        live.append(k)
    for _ in range(int(fill * 0.7)):
        k = live.pop(rng.randrange(len(live)))
        out.append(('rem', k, None))
    for _ in range(80):
        if live and rng.random() < 0.4:
            k = live.pop(rng.randrange(len(live)))
            out.append(('rem', k, None))
        else:
            k = fresh.pop() if fresh else rng.choice(kp_all)
            out.append(('ins', k, rng.choice(vp)))
            live.append(k)
    return out


def map_case(idx, kt, vt, esz, rng, with_cap, churn=False, fill=None):
    k0, k1 = seeds(rng)
    kp = pool(kt, rng, rng.choice([4, 12, 40]))
    vp = pool(vt, rng, 6)
    if fill:
        kp = pool(kt, rng, 400)
    seq = (churn3_ops if fill and fill < 0 else churn2_ops)(rng, vp, kp, abs(fill)) if fill else churn_ops(rng, kp, vp, 160) if churn else ops(rng, rng.choice([3, 10, 30, 60, 100]), kp, vp)
    cap = rng.choice([0, 1, 5, 8, 20, 100]) if with_cap else None
    hk, eq = HASH[kt], f't.eq_{kt}'
    kn, vn = nm_ty(ty(kt)), nm_ty(ty(vt))
    if cap is None:
        nm = f'(let m0 (the (HMap {kn} {vn}) ("std::collections::HashMap::<K, V>::new" {k0}u64 {k1}u64 {esz}u64))\n'
        rs = [RS_RANDOM.format(k0=k0, k1=k1), f'let mut m: std::collections::HashMap<{rs_ty(ty(kt))}, {rs_ty(ty(vt))}, std::hash::RandomState> = std::collections::HashMap::with_hasher(rs);']
    else:
        nm = f'(let m0 (the (HMap {kn} {vn}) ("std::collections::HashMap::<K, V>::with_capacity" {k0}u64 {k1}u64 {esz}u64 {cap}u64))\n'
        rs = [RS_RANDOM.format(k0=k0, k1=k1), f'let mut m: std::collections::HashMap<{rs_ty(ty(kt))}, {rs_ty(ty(vt))}, std::hash::RandomState> = std::collections::HashMap::with_capacity_and_hasher({cap}, rs);']
    rs.append(f'let mut r: Vec<Option<{rs_ty(ty(vt))}>> = Vec::new();')
    nm += f'  (let r0 (arr.empty (Option {vn}))\n'
    cur, rcur = 'm0', 'r0'
    depth = 2
    for i, (op, k, v) in enumerate(seq, 1):
        m1, r1, p = f'm{i}', f'r{i}', f'p{i}'
        if op == 'ins':
            nm += f'  (let {p} ("{M}insert" {hk} {eq} {cur} {k.nm} {v.nm})\n  (let {m1} (case {p} (T2 (a b) b))\n  (let {r1} (arr.push {rcur} (case {p} (T2 (a b) a)))\n'
            rs.append(f'r.push(m.insert({k.rs}, {v.rs}));')
            depth += 3
        elif op == 'rem':
            nm += f'  (let {p} ("{M}remove" {hk} {eq} {cur} {k.nm})\n  (let {m1} (case {p} (T2 (a b) b))\n  (let {r1} (arr.push {rcur} (case {p} (T2 (a b) a)))\n'
            rs.append(f'r.push(m.remove(&{k.rs}));')
            depth += 3
        else:
            nm += f'  (let {m1} {cur}\n  (let {r1} (arr.push {rcur} ("{M}get" {hk} {eq} {cur} {k.nm}))\n'
            rs.append(f'r.push(m.get(&{k.rs}).copied());')
            depth += 2
        cur, rcur = m1, r1
    nm += (f'  (T4 {rcur} (h.collect_vec ("{M}iter" {cur})) ("{M}len" {cur}) ("{M}capacity" {cur}))' + ')' * depth + '\n')
    rs.append(f'(r, m.iter().map(|(k, v)| (k.clone(), *v)).collect::<Vec<_>>(), m.len() as u64, m.capacity() as u64)')
    raw(f'{M}map<{kt},{vt}>#{idx}', nm, '{ ' + ' '.join(rs) + ' }')


def set_case(idx, kt, esz, rng):
    k0, k1 = seeds(rng)
    kp = pool(kt, rng, rng.choice([4, 12, 40]))
    seq = ops(rng, rng.choice([3, 10, 30, 60, 100]), kp, [None])
    hk, eq = HASH[kt], f't.eq_{kt}'
    kn = nm_ty(ty(kt))
    nm = f'(let m0 (the (HMap {kn} unit) ("std::collections::HashSet::<T>::new" {k0}u64 {k1}u64 {esz}u64))\n  (let r0 (arr.empty bool)\n'
    rs = [RS_RANDOM.format(k0=k0, k1=k1), f'let mut m: std::collections::HashSet<{rs_ty(ty(kt))}, std::hash::RandomState> = std::collections::HashSet::with_hasher(rs);',
          'let mut r: Vec<bool> = Vec::new();']
    cur, rcur = 'm0', 'r0'
    depth = 2
    for i, (op, k, v) in enumerate(seq, 1):
        m1, r1, p = f'm{i}', f'r{i}', f'p{i}'
        if op == 'ins':
            nm += f'  (let {p} ("{S}insert" {hk} {eq} {cur} {k.nm})\n  (let {m1} (case {p} (T2 (a b) b))\n  (let {r1} (arr.push {rcur} (case {p} (T2 (a b) a)))\n'
            rs.append(f'r.push(m.insert({k.rs}));')
            depth += 3
        elif op == 'rem':
            nm += f'  (let {p} ("{S}remove" {hk} {eq} {cur} {k.nm})\n  (let {m1} (case {p} (T2 (a b) b))\n  (let {r1} (arr.push {rcur} (case {p} (T2 (a b) a)))\n'
            rs.append(f'r.push(m.remove(&{k.rs}));')
            depth += 3
        else:
            nm += f'  (let {m1} {cur}\n  (let {r1} (arr.push {rcur} ("{S}contains" {hk} {eq} {cur} {k.nm}))\n'
            rs.append(f'r.push(m.contains(&{k.rs}));')
            depth += 2
        cur, rcur = m1, r1
    nm += (f'  (T3 {rcur} (h.collect_vec ("{S}iter" {cur})) ("{S}len" {cur}))' + ')' * depth + '\n')
    rs.append('(r, m.iter().cloned().collect::<Vec<_>>(), m.len() as u64)')
    raw(f'{S}set<{kt}>#{idx}', nm, '{ ' + ' '.join(rs) + ' }')


rng0 = random.Random('hash-cases-1')
for kt, vt, esz in MAP_KINDS:
    for i in range(28):
        map_case(i, kt, vt, esz, random.Random(f'map:{kt}:{i}'), False)
    for i in range(10):
        map_case(100 + i, kt, vt, esz, random.Random(f'mapcap:{kt}:{i}'), True)
for kt, vt, esz in MAP_KINDS:
    for i in range(12):
        map_case(200 + i, kt, vt, esz, random.Random(f'churn:{kt}:{i}'), i % 3 == 0, churn=True)
for kt, vt, esz in MAP_KINDS[:3] + MAP_KINDS[4:]:
    for i, fill in enumerate([13, 14, 27, 28, 55, 56, 12, 26, 54]):
        map_case(300 + i, kt, vt, esz, random.Random(f'churn2:{kt}:{i}'), False, fill=fill)
for kt, vt, esz in MAP_KINDS[:3] + MAP_KINDS[4:]:
    for i, fill in enumerate([-14, -28, -56, -28, -14, -56, -28]):
        map_case(400 + i, kt, vt, esz, random.Random(f'churn3:{kt}:{i}'), False, fill=fill)
for kt, esz in [('u64', 8), ('u32', 4), ('u8', 1), ('str', 24)]:
    for i in range(20):
        set_case(i, kt, esz, random.Random(f'set:{kt}:{i}'))

# SipHash-1-3 values of the primitive Hash impls (hash_one), keyed by (k0, k1)
HASH1 = 'std::hash::BuildHasher::hash_one'
for kt in ['u64', 'u32', 'u8', 'i32', 'str']:
    for i in range(30):
        rng = random.Random(f'h1:{kt}:{i}')
        k0, k1 = seeds(rng)
        v = gen(ty(kt), rng)
        raw(f'{HASH1}<{kt}>#{i}', f'("{HASH1}" {HASH[kt]} {k0}u64 {k1}u64 {v.nm})',
            '{ ' + RS_RANDOM.format(k0=k0, k1=k1) + f' std::hash::BuildHasher::hash_one(&rs, &{v.rs}) }}')
