"""Returned `&mut` models (NAMING.md, returned `&mut`): the (referent, back) encoding against the real std."""
import random
from core import *

K = 'mutref:'
SL = 'core::slice::<impl [T]>::'
BM = 'std::collections::BTreeMap::<K, V, A>::'
BE = "std::collections::btree_map::Entry::<'a, K, V, A>::"


def u64lit(xs):
    return '(arr.lit u64 ' + ' '.join(f'{x}u64' for x in xs) + ')' if xs else '(arr.empty u64)'


def u64vec(xs):
    return 'vec![' + ', '.join(f'{x}u64' for x in xs) + ']' if xs else 'Vec::<u64>::new()'


GM = 'dict.get_mut_'
for i in range(40):
    rng = random.Random(f'mr:{i}')
    xs = [rng.randint(0, 50) for _ in range(rng.randint(0, 7))]
    a, b = rng.randint(0, 8), rng.randint(0, 8)
    ix = rng.randint(0, 8)
    rev = lambda e: f'(h.collect_vec (h.rev (h.from_vec {e})))'
    raw(K + f'get_mut@u64#{i}',
        f'(case ("{SL}get_mut" {GM}u64 {u64lit(xs)} {ix}u64) (T2 (r back) (T2 r (back (case r (None (None)) (Some (x) (Some (+ x 5u64))))))))',
        f'{{ let mut v = {u64vec(xs)}; let r = v.get_mut({ix}usize).map(|x| {{ let o = *x; *x = o.wrapping_add(5); o }}); (r, v) }}')
    for nm_, d, rngn, rr in (('Range', 'Range', f'(RangeMk {a}u64 {b}u64)', f'{a}usize..{b}usize'),
                             ('RangeInclusive', 'RangeInclusive', f'(RangeInclusiveMk {a}u64 {b}u64 false)', f'{a}usize..={b}usize'),
                             ('RangeFrom', 'RangeFrom', f'(RangeFromMk {a}u64)', f'{a}usize..'),
                             ('RangeTo', 'RangeTo', f'(RangeToMk {b}u64)', f'..{b}usize'),
                             ('RangeFull', 'RangeFull', '(RangeFullMk)', '..')):
        raw(K + f'get_mut@{nm_}#{i}',
            f'(case ("{SL}get_mut" {GM}{d} {u64lit(xs)} {rngn}) (T2 (r back) (T2 r (back (case r (None (None)) (Some (s) (Some {rev("s")})))))))',
            f'{{ let mut v = {u64vec(xs)}; let r = v.get_mut({rr}).map(|s| {{ let o = s.to_vec(); s.reverse(); o }}); (r, v) }}')
    raw(K + f'last_mut#{i}',
        f'(case ("{SL}last_mut" {u64lit(xs)}) (T2 (r back) (T2 r (back (case r (None (None)) (Some (x) (Some (+ x 9u64))))))))',
        f'{{ let mut v = {u64vec(xs)}; let r = v.last_mut().map(|x| {{ let o = *x; *x = o.wrapping_add(9); o }}); (r, v) }}')
    raw(K + f'iter_mut.for_each#{i}',
        f'(case ("{SL}iter_mut" {u64lit(xs)}) (T2 (it back) (case ("<std::slice::IterMut<\'a, T> as std::iter::Iterator>::for_each" it (lam ((x u64)) (T2 () (+ x 3u64)))) (T2 (u it2) (back it2)))))',
        f'{{ let mut v = {u64vec(xs)}; v.iter_mut().for_each(|x| *x = x.wrapping_add(3)); v }}')
    OM = 'rust.std.h.iter_mut.'
    raw(K + f'option_iter_mut.for_each#{i}',
        f'(case ("{SL}get_mut" {GM}u64 {u64lit(xs)} {ix}u64) (T2 (r back) (case ("{OM}option_into_iter" r) (T2 (it back1) '
        f'(case ("{OM}for_each" it (lam ((x u64)) (T2 () (+ x 4u64)))) (T2 (u it2) (back (back1 it2))))))))',
        f'{{ let mut v = {u64vec(xs)}; v.get_mut({ix}usize).into_iter().for_each(|x| *x = x.wrapping_add(4)); v }}')
    ys = [rng.randint(0, 50) for _ in range(rng.randint(0, 7))]
    PAIR = "(lam ((p (Tuple2 u64 u64))) (case p (T2 (x y) (T2 () (T2 (+ x y) y)))))"
    for nm_, other, rs_other in (('zip', f'(h.from_vec {u64lit(ys)})', f'{u64vec(ys)}.iter().copied()'),
                                 ('zip_vec', u64lit(ys), u64vec(ys))):
        raw(K + f'iter_mut.{nm_}.for_each#{i}',
            f'(case ("{SL}iter_mut" {u64lit(xs)}) (T2 (it back) (case ("{OM}{nm_}" it {other}) (T2 (z back1) '
            f'(case ("{OM}for_each" z {PAIR}) (T2 (u z2) (back (back1 z2))))))))',
            f'{{ let mut v = {u64vec(xs)}; v.iter_mut().zip({rs_other}).for_each(|(x, y)| *x = x.wrapping_add(y)); v }}')

# BTreeMap
for i in range(40):
    rng = random.Random(f'mb:{i}')
    ps = [(rng.randint(0, 12), rng.randint(0, 200)) for _ in range(rng.randint(0, 9))]
    pl = '(arr.lit (Tuple2 u64 u8) ' + ' '.join(f'(T2 {k}u64 {v}u8)' for k, v in ps) + ')' if ps else '(arr.empty (Tuple2 u64 u8))'
    pr = 'vec![' + ', '.join(f'({k}u64, {v}u8)' for k, v in ps) + ']' if ps else 'Vec::<(u64, u8)>::new()'
    M0 = f'(h.bm_insert_all t.cmp_u64 (the (BMap u64 u8) BTreeMap.new) (h.from_vec {pl}))'
    R0 = f'{pr}.into_iter().collect::<std::collections::BTreeMap<u64, u8>>()'
    out = lambda m: f'(h.collect_vec ("{BM}iter" {m}))'
    ro = 'm.into_iter().collect::<Vec<(u64, u8)>>()'
    k = rng.randint(0, 14)
    d = rng.randint(0, 200)
    raw(K + f'BTreeMap.get_mut#{i}',
        f'(case ("{BM}get_mut" t.cmp_u64 {M0} {k}u64) (T2 (r back) (T2 r {out("(back (case r (None (None)) (Some (x) (Some (+ x 7u8)))))")})))',
        f'{{ let mut m = {R0}; let r = m.get_mut(&{k}u64).map(|x| {{ let o = *x; *x = o.wrapping_add(7); o }}); (r, {ro}) }}')
    ENT = f'(case ("{BM}entry" t.cmp_u64 {M0} {k}u64) (T2 (e back0) %s))'
    fin = lambda v: f'(T2 {v} {out("(back0 (back1 " + v + "))")})'
    raw(K + f'Entry.or_insert#{i}',
        ENT % f'(case ("{BE}or_insert" t.cmp_u64 e {d}u8) (T2 (v back1) {fin("(+ v 1u8)")}))',
        f'{{ let mut m = {R0}; let r = {{ let e = m.entry({k}u64).or_insert({d}u8); *e = e.wrapping_add(1); *e }}; (r, {ro}) }}')
    raw(K + f'Entry.or_insert_with#{i}',
        ENT % f'(case ("{BE}or_insert_with" t.cmp_u64 e (lam (u) {d}u8)) (T2 (v back1) {fin("(+ v 2u8)")}))',
        f'{{ let mut m = {R0}; let r = {{ let e = m.entry({k}u64).or_insert_with(|| {d}u8); *e = e.wrapping_add(2); *e }}; (r, {ro}) }}')
    raw(K + f'Entry.or_default#{i}',
        ENT % f'(case ("{BE}or_default" t.cmp_u64 0u8 e) (T2 (v back1) {fin("(+ v 3u8)")}))',
        f'{{ let mut m = {R0}; let r = {{ let e = m.entry({k}u64).or_default(); *e = e.wrapping_add(3); *e }}; (r, {ro}) }}')
    raw(K + f'Entry.and_modify#{i}',
        ENT % f'(case ("{BE}or_insert" t.cmp_u64 ("{BE}and_modify" t.cmp_u64 e (lam ((x u8)) (T2 () (+ x 10u8)))) {d}u8) (T2 (v back1) {fin("v")}))',
        f'{{ let mut m = {R0}; let r = *m.entry({k}u64).and_modify(|x| *x = x.wrapping_add(10)).or_insert({d}u8); (r, {ro}) }}')

    def loop(it, depth, lim=len(ps) + 2):
        if depth >= lim:
            return '(fail "too many")'
        n = f'o{depth}'
        return (f'(case ("<std::collections::btree_map::ValuesMut<\'a, K, V> as std::iter::Iterator>::next" {it}) (T2 ({n} s{depth}) '
                f'(case {n} (None (back0 s{depth})) (Some (p{depth}) (case p{depth} (T2 (v{depth} bk{depth}) {loop(f"(bk{depth} (+ v{depth} 1u8))", depth + 1, lim)}))))))')
    raw(K + f'BTreeMap.values_mut#{i}',
        f'(case ("{BM}values_mut" {M0}) (T2 (it0 back0) {out(loop("it0", 0))}))'.replace(out(loop("it0", 0)), out(loop("it0", 0))),
        f'{{ let mut m = {R0}; for v in m.values_mut() {{ *v = v.wrapping_add(1); }} {ro} }}')

# Option
OP = 'std::option::Option::<T>::'
for i in range(30):
    rng = random.Random(f'mo:{i}')
    o = None if rng.random() < 0.3 else rng.randint(0, 40)
    on = '(the (Option u64) (None))' if o is None else f'(Some {o}u64)'
    orr = 'None::<u64>' if o is None else f'Some({o}u64)'
    raw(K + f'Option.as_mut#{i}', f'(case ("{OP}as_mut" {on}) (T2 (r back) (T2 r (back (case r (None (None)) (Some (x) (Some (+ x 1u64))))))))',
        f'{{ let mut o = {orr}; let r = o.as_mut().map(|x| {{ let p = *x; *x = p.wrapping_add(1); p }}); (r, o) }}')
    d = rng.randint(0, 40)
    raw(K + f'Option.get_or_insert_with#{i}', f'(case ("{OP}get_or_insert_with" {on} (lam (u) {d}u64)) (T2 (v back) (T2 (+ v 4u64) (back (+ v 4u64)))))',
        f'{{ let mut o = {orr}; let x = o.get_or_insert_with(|| {d}u64); *x = x.wrapping_add(4); let r = *x; (r, o) }}')

# Debug builders: trees of structs and tuples with leaf and nested fields
DS = "std::fmt::Formatter::<'a>::debug_struct"
DT = "std::fmt::Formatter::<'a>::debug_tuple"
FS = "std::fmt::DebugStruct::<'a, 'b>::"
FT = "std::fmt::DebugTuple::<'a, 'b>::"
cnt = [0]


def fresh():
    cnt[0] += 1
    return cnt[0]


def tree(rng, depth):
    kind = rng.choice(['struct', 'tuple'])
    n = rng.choice([0, 1, 2, 3])
    name = rng.choice(['A', 'Pt', 'Node']) if (kind == 'struct' or rng.random() < 0.8) else ''
    fields = []
    for j in range(n):
        r = rng.random()
        if r < 0.3 and depth < 2:
            v = tree(rng, depth + 1)
        elif r < 0.65:
            v = ('u64', rng.randint(0, 99))
        else:
            v = ('str', rng.choice(['x', 'hello', 'a b', '']))
        fields.append((f'f{j}', v))
    return (kind, name, fields)


def nm_val(v):
    if v[0] == 'u64':
        return f'(lam ((f Fmt)) (dict.Debug.u64 {v[1]}u64 f))'
    if v[0] == 'str':
        return f'(lam ((f Fmt)) (dict.Debug.str "{v[1]}" f))'
    return nm_tree(v)


def nm_tree(t):
    kind, name, fields = t
    u = fresh()
    new = DS if kind == 'struct' else DT
    f, bk = f'f{u}', f'bk{u}'
    body = ''
    cur = f'b{u}_0'
    close = ''
    for j, (fn, v) in enumerate(fields):
        nxt = f'b{u}_{j + 1}'
        args = f'"{fn}" {nm_val(v)}' if kind == 'struct' else nm_val(v)
        body += f'(case ("{FS if kind == "struct" else FT}field" {cur} {args}) (T2 ({nxt} k{u}_{j}) '
        close += '))'
        cur = nxt
    fin = f'(case ("{FS if kind == "struct" else FT}finish" {cur}) (T2 (r{u} bf{u}) (T2 r{u} ({bk} bf{u}))))'
    return f'(lam (({f} Fmt)) (case ("{new}" {f} "{name}") (T2 (b{u}_0 {bk}) {body}{fin}{close})))'


def rs_val(v, d):
    if v[0] == 'u64':
        return f'&{v[1]}u64'
    if v[0] == 'str':
        return f'&"{v[1]}"'
    return f'&W(|g{d}| {rs_tree(v, d + 1)})'


def rs_tree(t, d=0):
    kind, name, fields = t
    f = 'f' if d == 0 else f'g{d - 1}'
    if kind == 'struct':
        return f'{f}.debug_struct("{name}")' + ''.join(f'.field("{fn}", {rs_val(v, d + 1)})' for fn, v in fields) + '.finish()'
    return f'{f}.debug_tuple("{name}")' + ''.join(f'.field({rs_val(v, d + 1)})' for fn, v in fields) + '.finish()'


WRAP = ('struct W<F: Fn(&mut std::fmt::Formatter<\'_>) -> std::fmt::Result>(F); '
        'impl<F: Fn(&mut std::fmt::Formatter<\'_>) -> std::fmt::Result> std::fmt::Debug for W<F> '
        '{ fn fmt(&self, f: &mut std::fmt::Formatter<\'_>) -> std::fmt::Result { (self.0)(f) } }')
for i in range(80):
    rng = random.Random(f'md:{i}')
    t = tree(rng, 0)
    alt = i % 2 == 1
    flags = '(| h.default_flags 8388608u32)' if alt else 'h.default_flags'
    raw(K + f'Debug.builders#{i}',
        f'(h.fm_buf (case ({nm_tree(t)} (FmtMk "" {flags} 0u16 0u16)) (T2 (r f) f)))',
        f'{{ {WRAP} format!("{{:{"#" if alt else ""}?}}", W(|f| {rs_tree(t)})) }}')
