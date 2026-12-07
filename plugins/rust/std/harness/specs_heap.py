"""The heap-threading variants (`rust.std.<id>@heap`) against the real std with closures that write their captures.

The heap of the model is a log (`array u64`); the Rust closures push the same numbers into a `RefCell<Vec<u64>>` they
capture.  A case answers the result together with the final log, so it fixes the value AND the order in which the
closures ran, including the closures that a lazy adapter runs only when its iterator is consumed.
"""
import random
from core import *

LT = '(array u64)'
IT = 'std::iter::Iterator::'
OP = 'std::option::Option::<T>::'
RS = 'std::result::Result::<T, E>::'


def vals(rng, nmax=8, hi=20):
    return [rng.randint(0, hi) for _ in range(rng.randint(0, nmax))]


def nmv(v):
    return '(arr.lit u64 ' + ' '.join(f'{x}u64' for x in v) + ')' if v else '(arr.empty u64)'


def rsv(v):
    return 'vec![' + ', '.join(f'{x}u64' for x in v) + ']' if v else 'Vec::<u64>::new()'


def src(v):
    """A pure iterator as a heap-threading one, and the same items in Rust."""
    return f'(h.iter_lift (h.from_vec {nmv(v)}))', f'{rsv(v)}.into_iter()'


def wrap(body):
    return '{ let log = std::cell::RefCell::new(Vec::<u64>::new()); let r = ' + body + '; let out = log.borrow().clone(); (r, out) }'


def wrap_it(body_it, tail):
    """An iterator terminal that leaves the iterator: answer the result, the rest of the items and the log."""
    return ('{ let log = std::cell::RefCell::new(Vec::<u64>::new()); let mut it = ' + body_it + '; ' + tail
            + ' let out = log.borrow().clone(); (r, rest, out) }')


LOG0 = '(arr.empty u64)'


def push(tag, e='x'):
    return f'(arr.push h (+ {e} {tag}u64))'


def rpush(tag, e='x'):
    return f'log.borrow_mut().push({e} + {tag});'


class Gen:
    def __init__(self, rng):
        self.rng = rng
        self.tag = 0

    def t(self):
        self.tag += 1000
        return self.tag

    def k(self, hi=12):
        return self.rng.randint(0, hi)

    # closures: (nm, rs); `ref` is True when Rust passes the item by reference
    def map(self):
        t, k = self.t(), self.k()
        return (f'(lam ((x u64) (h {LT})) (T2 (+ x {k}u64) {push(t)}))',
                f'|x| {{ {rpush(t)} x + {k} }}')

    def pred(self, ref=True):
        t, k = self.t(), self.k()
        d = '*x' if ref else 'x'
        return (f'(lam ((x u64) (h {LT})) (T2 (< x {k}u64) {push(t)}))', f'|x| {{ {rpush(t, d)} {d} < {k} }}')

    def opt(self):
        t, k = self.t(), self.k()
        return (f'(lam ((x u64) (h {LT})) (T2 (if (< x {k}u64) (Some (+ x 1u64)) (the (Option u64) None)) {push(t)}))',
                f'|x| {{ {rpush(t)} if x < {k} {{ Some(x + 1) }} else {{ None }} }}')

    def unit(self, ref=True):
        t = self.t()
        d = '*x' if ref else 'x'
        return (f'(lam ((x u64) (h {LT})) (T2 () {push(t)}))', f'|x| {{ {rpush(t, d)} }}')

    def fold(self):
        t = self.t()
        return (f'(lam ((a u64) (x u64) (h {LT})) (T2 (+ a (* x 2u64)) (arr.push h (+ a {t}u64))))',
                f'|a, x| {{ log.borrow_mut().push(a + {t}); a + x * 2 }}')

    def key(self):
        t = self.t()
        return (f'(lam ((x u64) (h {LT})) (T2 (* x 3u64) {push(t)}))', f'|x| {{ {rpush(t, "*x")} *x * 3 }}')

    def scan(self):
        t = self.t()
        return (f'(lam ((s u64) (x u64) (h {LT})) (T2 (T2 (+ s x) (Some (+ s x))) (arr.push h (+ s {t}u64))))',
                f'|s, x| {{ log.borrow_mut().push(*s + {t}); *s += x; Some(*s) }}')

    def flat(self):
        t = self.t()
        return (f'(lam ((x u64) (h {LT})) (T2 (arr.lit u64 x (+ x 1u64)) {push(t)}))',
                f'|x| {{ {rpush(t)} vec![x, x + 1] }}')

    def cmp2(self):
        t = self.t()
        return (f'(lam ((a u64) (b u64) (h {LT})) (T2 (if (< b a) Less (if (== a b) Equal Greater)) (arr.push h (+ (+ a b) {t}u64))))',
                f'|a, b| {{ log.borrow_mut().push(*a + *b + {t}); b.cmp(a) }}')


def lift_dict_vec():
    return f'(lam ((v (array u64)) (h {LT})) (T2 (h.iter_lift (h.from_vec v)) h))'


ID_DICT = 'IntoIterator.into_iter.H'


def adapters():
    """name -> (builder(gen, it_rs) -> (call(it, hp) -> nm, rs), keeps double-ended and exact size)"""
    def simple(name, mk, rsm, extra=''):
        def b(g, r):
            f = getattr(g, mk)() if isinstance(mk, str) else mk(g)
            return (lambda it, hp: f'("{IT}{name}@heap" {it} {extra}{f[0]} {hp})'), f'{r}.{rsm}({extra and "0u64, "}{f[1]})'
        return b

    def a_inspect(g, r):
        f = g.unit()
        return (lambda it, hp: f'("{IT}inspect@heap" {it} {f[0]} {hp})'), f'{r}.inspect({f[1]})'

    def a_flat_map(g, r):
        f = g.flat()
        return (lambda it, hp: f'("{IT}flat_map@heap" {lift_dict_vec()} {it} {f[0]} {hp})'), f'{r}.flat_map({f[1]})'

    def a_skip(g, r):
        k = g.k(5)
        return (lambda it, hp: f'("{IT}skip@heap" {it} {k}u64 {hp})'), f'{r}.skip({k})'

    def a_take(g, r):
        k = g.k(6)
        return (lambda it, hp: f'("{IT}take@heap" {it} {k}u64 {hp})'), f'{r}.take({k})'

    def a_rev(g, r):
        return (lambda it, hp: f'("{IT}rev@heap" {it} {hp})'), f'{r}.rev()'

    def a_chain(g, r):
        v = vals(g.rng, 5)
        sn, sr = src(v)
        if g.rng.random() < 0.6:
            f = g.map()
            return ((lambda it, hp: f'(case ("{IT}map@heap" {sn} {f[0]} {hp}) (T2 (s2 hq) ("{IT}chain@heap" {ID_DICT} {it} s2 hq)))'),
                    f'{r}.chain({sr}.map({f[1]}))')
        return (lambda it, hp: f'("{IT}chain@heap" {ID_DICT} {it} {sn} {hp})'), f'{r}.chain({sr})'

    return {
        'map': (simple('map', 'map', 'map'), lambda d, e: (d, e)),
        'filter': (simple('filter', 'pred', 'filter'), lambda d, e: (d, False)),
        'filter_map': (simple('filter_map', 'opt', 'filter_map'), lambda d, e: (d, False)),
        'take_while': (simple('take_while', 'pred', 'take_while'), lambda d, e: (False, False)),
        'skip_while': (simple('skip_while', 'pred', 'skip_while'), lambda d, e: (False, False)),
        'map_while': (simple('map_while', 'opt', 'map_while'), lambda d, e: (False, False)),
        'inspect': (a_inspect, lambda d, e: (d, e)),
        'scan': (simple('scan', 'scan', 'scan', '0u64 '), lambda d, e: (False, False)),
        'flat_map': (a_flat_map, lambda d, e: (d, False)),
        'skip': (a_skip, lambda d, e: (False, e)), 'take': (a_take, lambda d, e: (False, e)),
        'rev': (a_rev, lambda d, e: (d, e)), 'chain': (a_chain, lambda d, e: (d, False)),
    }


def terminals():
    """name -> (builder(gen, it_rs) -> (call(it, hp) -> nm, rs), needs)"""
    def plain(name, mk, rsc, pre=''):
        def b(g, r):
            f = mk(g) if mk else ('', '')
            fn = (lambda it, hp: f'("{IT}{name}@heap" {pre}{it} {f[0]} {hp})'.replace('  ', ' '))
            return fn, wrap(rsc(r, f[1]))
        return b

    def t_collect(g, r):
        return (lambda it, hp: f'("{IT}collect@heap" h.collect_vec.H {it} {hp})'), wrap(f'{r}.collect::<Vec<u64>>()')

    def t_fold(g, r):
        f = g.fold()
        return (lambda it, hp: f'("{IT}fold@heap" {it} 7u64 {f[0]} {hp})'), wrap(f'{r}.fold(7u64, {f[1]})')

    def t_sum(g, r):
        sumd = f'(lam ((it (IterH {LT} u64)) (hh {LT})) (h.fold.H it 0u64 (lam ((a u64) (x u64) (h2 {LT})) (T2 (+ a x) h2)) hh))'
        return (lambda it, hp: f'("{IT}sum@heap" {sumd} {it} {hp})'), wrap(f'{r}.sum::<u64>()')

    def collect_rest(call):
        return f'(case {call} (T3 (r it2 hh) (case (h.collect_vec.H it2 hh) (T2 (rest h2) (T3 r rest h2)))))'

    def inout(name, mk, rs_call):
        def b(g, r):
            f = mk(g)
            fn = lambda it, hp: collect_rest(f'("{IT}{name}@heap" {it} {f[0]} {hp})')
            return fn, wrap_it(r, f'let r = it.{rs_call(f[1])};' + ' let rest: Vec<u64> = it.collect();')
        return b

    def t_nth(g, r):
        k = g.k(5)
        fn = lambda it, hp: collect_rest(f'("{IT}nth@heap" {it} {k}u64 {hp})')
        return fn, wrap_it(r, f'let r = it.nth({k});' + ' let rest: Vec<u64> = it.collect();')

    def t_key(name):
        def b(g, r):
            f = g.key()
            cmpd = '(lam ((a u64) (b u64)) (if (< a b) Less (if (== a b) Equal Greater)))'
            return (lambda it, hp: f'("{IT}{name}@heap" {cmpd} {it} {f[0]} {hp})'), wrap(f'{r}.{name}({f[1]})')
        return b

    return {
        'collect': (t_collect, 0),
        'count': (plain('count', None, lambda r, f: f'{r}.count() as u64'), 0),
        'last': (plain('last', None, lambda r, f: f'{r}.last()'), 0),
        'for_each': (plain('for_each', lambda g: g.unit(False), lambda r, f: f'{r}.for_each({f})'), 0),
        'fold': (t_fold, 0),
        'reduce': (plain('reduce', lambda g: g.fold(), lambda r, f: f'{r}.reduce({f})'), 0),
        'sum': (t_sum, 0),
        'any': (inout('any', lambda g: g.pred(False), lambda c: f'any({c})'), 0),
        'all': (inout('all', lambda g: g.pred(False), lambda c: f'all({c})'), 0),
        'find': (inout('find', lambda g: g.pred(True), lambda c: f'find({c})'), 0),
        'find_map': (inout('find_map', lambda g: g.opt(), lambda c: f'find_map({c})'), 0),
        'position': (inout('position', lambda g: g.pred(False), lambda c: f'position({c}).map(|i| i as u64)'), 0),
        'rposition': (inout('rposition', lambda g: g.pred(False), lambda c: f'rposition({c}).map(|i| i as u64)'), 3),
        'nth': (t_nth, 0), 'min_by_key': (t_key('min_by_key'), 0), 'max_by_key': (t_key('max_by_key'), 0),
    }


def chain_case(i):
    rng = random.Random(f'heapchain:{i}')
    g = Gen(rng)
    v = vals(rng)
    n, r = src(v)
    dei, exact = True, True
    ads = adapters()
    names = list(ads)
    used = []
    steps = []
    for _ in range(rng.randint(0, 3)):
        name = rng.choice(names)
        if name == 'rev' and not dei:
            continue
        b, upd = ads[name]
        call, r = b(g, r)
        steps.append(call)
        dei, exact = upd(dei, exact)
        used.append(name)
    ts = terminals()
    tn = rng.choice(list(ts))
    tb, need = ts[tn]
    if need == 3 and (used or not (dei and exact)):
        tn, (tb, need) = 'collect', ts['collect']
    if tn == 'nth' and 'take' in used:       # Take::nth is specialised in std (it sets its count to zero)
        tn, (tb, need) = 'collect', ts['collect']
    final, rs = tb(g, r)
    # the model side: thread the heap through the adapters, then the terminal
    body = final('it%d' % len(steps), 'hp%d' % len(steps))
    for k in range(len(steps) - 1, -1, -1):
        body = f'(case {steps[k]("it%d" % k, "hp%d" % k)} (T2 (it{k + 1} hp{k + 1}) {body}))'
    nm = f'(let it0 {n} (let hp0 {LOG0} {body}))'
    return 'heap:' + tn + ':' + '+'.join(used), nm, rs


for i in range(900):
    key, nm, rs = chain_case(i)
    raw(f'rust.std.heap:chain#{i}:{key}', nm, rs)


# ---------------------------------------------------------------- Option, Result, bool, Ordering
def opt(rng):
    if rng.random() < 0.3:
        return '(the (Option u64) None)', 'None::<u64>'
    v = rng.randint(0, 15)
    return f'(Some {v}u64)', f'Some({v}u64)'


def res(rng):
    v = rng.randint(0, 15)
    if rng.random() < 0.4:
        return f'(the (Result u64 u64) (Err {v}u64))', f'Err::<u64, u64>({v}u64)'
    return f'(the (Result u64 u64) (Ok {v}u64))', f'Ok::<u64, u64>({v}u64)'


def small_cases():
    for i in range(30):
        rng = random.Random(f'heapopt:{i}')
        g = Gen(rng)
        on, orr = opt(rng)
        f = g.map()
        p = g.pred(False)
        o = g.opt()
        raw(f'rust.std.heap:Option::map#{i}', f'("{OP}map@heap" {on} {f[0]} {LOG0})', wrap(f'{orr}.map({f[1]})'))
        raw(f'rust.std.heap:Option::and_then#{i}', f'("{OP}and_then@heap" {on} {o[0]} {LOG0})', wrap(f'{orr}.and_then({o[1]})'))
        raw(f'rust.std.heap:Option::is_some_and#{i}', f'("{OP}is_some_and@heap" {on} {p[0]} {LOG0})', wrap(f'{orr}.is_some_and({p[1]})'))
        raw(f'rust.std.heap:Option::is_none_or#{i}', f'("{OP}is_none_or@heap" {on} {p[0]} {LOG0})', wrap(f'{orr}.is_none_or({p[1]})'))
        pr = g.pred(True)
        raw(f'rust.std.heap:Option::filter#{i}', f'("{OP}filter@heap" {on} {pr[0]} {LOG0})', wrap(f'{orr}.filter({pr[1]})'))
        t = g.t()
        z = f'(lam ((u unit) (h {LT})) (T2 9u64 (arr.push h {t}u64)))'
        zr = f'|| {{ log.borrow_mut().push({t}); 9u64 }}'
        raw(f'rust.std.heap:Option::unwrap_or_else#{i}', f'("{OP}unwrap_or_else@heap" {on} {z} {LOG0})', wrap(f'{orr}.unwrap_or_else({zr})'))
        t = g.t()
        z2 = f'(lam ((u unit) (h {LT})) (T2 (Some 9u64) (arr.push h {t}u64)))'
        z2r = f'|| {{ log.borrow_mut().push({t}); Some(9u64) }}'
        raw(f'rust.std.heap:Option::or_else#{i}', f'("{OP}or_else@heap" {on} {z2} {LOG0})', wrap(f'{orr}.or_else({z2r})'))
        t = g.t()
        z3 = f'(lam ((u unit) (h {LT})) (T2 4u64 (arr.push h {t}u64)))'
        z3r = f'|| {{ log.borrow_mut().push({t}); 4u64 }}'
        raw(f'rust.std.heap:Option::ok_or_else#{i}', f'("{OP}ok_or_else@heap" {on} {z3} {LOG0})', wrap(f'{orr}.ok_or_else({z3r})'))
        f2 = g.map()
        raw(f'rust.std.heap:Option::map_or#{i}', f'("{OP}map_or@heap" {on} 5u64 {f2[0]} {LOG0})', wrap(f'{orr}.map_or(5u64, {f2[1]})'))
        t = g.t()
        d = f'(lam ((u unit) (h {LT})) (T2 5u64 (arr.push h {t}u64)))'
        dr = f'|| {{ log.borrow_mut().push({t}); 5u64 }}'
        f3 = g.map()
        raw(f'rust.std.heap:Option::map_or_else#{i}', f'("{OP}map_or_else@heap" {on} {d} {f3[0]} {LOG0})',
            wrap(f'{orr}.map_or_else({dr}, {f3[1]})'))
        u = g.unit(True)
        raw(f'rust.std.heap:Option::inspect#{i}', f'("{OP}inspect@heap" {on} {u[0]} {LOG0})', wrap(f'{orr}.inspect({u[1]})'))
        # Result
        rn, rr = res(rng)
        fe = g.map()
        raw(f'rust.std.heap:Result::map#{i}', f'("{RS}map@heap" {rn} {f[0]} {LOG0})', wrap(f'{rr}.map({f[1]})'))
        raw(f'rust.std.heap:Result::map_err#{i}', f'("{RS}map_err@heap" {rn} {fe[0]} {LOG0})', wrap(f'{rr}.map_err({fe[1]})'))
        ra = g.t()
        rand = (f'(lam ((x u64) (h {LT})) (T2 (the (Result u64 u64) (if (< x 8u64) (Ok (+ x 1u64)) (Err x))) (arr.push h (+ x {ra}u64))))')
        randr = f'|x| {{ log.borrow_mut().push(x + {ra}); if x < 8 {{ Ok(x + 1) }} else {{ Err(x) }} }}'
        raw(f'rust.std.heap:Result::and_then#{i}', f'("{RS}and_then@heap" {rn} {rand} {LOG0})', wrap(f'{rr}.and_then({randr})'))
        raw(f'rust.std.heap:Result::is_ok_and#{i}', f'("{RS}is_ok_and@heap" {rn} {p[0]} {LOG0})', wrap(f'{rr}.is_ok_and({p[1]})'))
        raw(f'rust.std.heap:Result::unwrap_or_else#{i}', f'("{RS}unwrap_or_else@heap" {rn} {fe[0]} {LOG0})', wrap(f'{rr}.unwrap_or_else({fe[1]})'))
        raw(f'rust.std.heap:Result::map_or#{i}', f'("{RS}map_or@heap" {rn} 5u64 {f2[0]} {LOG0})', wrap(f'{rr}.map_or(5u64, {f2[1]})'))
        # bool and Ordering
        b = rng.random() < 0.5
        t = g.t()
        raw(f'rust.std.heap:bool::then#{i}', f'("core::bool::<impl bool>::then@heap" {"true" if b else "false"} '
            f'(lam ((u unit) (h {LT})) (T2 3u64 (arr.push h {t}u64))) {LOG0})',
            wrap(f'{"true" if b else "false"}.then(|| {{ log.borrow_mut().push({t}); 3u64 }})'))
        o = rng.choice(['Less', 'Equal', 'Greater'])
        raw(f'rust.std.heap:Ordering::then_with#{i}', f'("std::cmp::Ordering::then_with@heap" {o} '
            f'(lam ((u unit) (h {LT})) (T2 Greater (arr.push h {t}u64))) {LOG0})',
            wrap(f'std::cmp::Ordering::{o}.then_with(|| {{ log.borrow_mut().push({t}); std::cmp::Ordering::Greater }})'))


small_cases()


# ---------------------------------------------------------------- slices and collections
def slice_cases():
    for i in range(40):
        rng = random.Random(f'heapslice:{i}')
        g = Gen(rng)
        v = vals(rng, 20)
        # retain (in-out: the vector, then the log)
        p = g.pred(True)
        raw(f'rust.std.heap:Vec::retain#{i}', f'("std::vec::Vec::<T, A>::retain@heap" {nmv(v)} {p[0]} {LOG0})',
            '{ let log = std::cell::RefCell::new(Vec::<u64>::new()); let mut v = ' + rsv(v) + f'; v.retain({p[1]}); let out = log.borrow().clone(); ((), v, out) }}')
        # sort_by (stable merge: the comparison sequence is observable)
        c = g.cmp2()
        raw(f'rust.std.heap:slice::sort_by#{i}', f'("std::slice::<impl [T]>::sort_by@heap" {nmv(v)} {c[0]} {LOG0})',
            '{ let log = std::cell::RefCell::new(Vec::<u64>::new()); let mut v = ' + rsv(v) + f'; v.sort_by({c[1]}); let out = log.borrow().clone(); ((), v, out) }}')
        k = g.key()
        cmpd = '(lam ((a u64) (b u64)) (if (< a b) Less (if (== a b) Equal Greater)))'
        raw(f'rust.std.heap:slice::sort_by_key#{i}', f'("std::slice::<impl [T]>::sort_by_key@heap" {cmpd} {nmv(v)} {k[0]} {LOG0})',
            '{ let log = std::cell::RefCell::new(Vec::<u64>::new()); let mut v = ' + rsv(v) + f'; v.sort_by_key({k[1]}); let out = log.borrow().clone(); ((), v, out) }}')
        sv = sorted(v)
        pp = g.pred(True)
        raw(f'rust.std.heap:slice::partition_point#{i}', f'("core::slice::<impl [T]>::partition_point@heap" {nmv(sv)} {pp[0]} {LOG0})',
            wrap(f'{rsv(sv)}.partition_point({pp[1]}) as u64'))
        t = g.t()
        tgt = rng.randint(0, 20)
        bs = (f'(lam ((x u64) (h {LT})) (T2 (if (< x {tgt}u64) Less (if (== x {tgt}u64) Equal Greater)) (arr.push h (+ x {t}u64))))')
        bsr = f'|x| {{ log.borrow_mut().push(*x + {t}); x.cmp(&{tgt}u64) }}'
        raw(f'rust.std.heap:slice::binary_search_by#{i}', f'("core::slice::<impl [T]>::binary_search_by@heap" {nmv(sv)} {bs} {LOG0})',
            wrap(f'{rsv(sv)}.binary_search_by({bsr}).map(|o| o as u64).map_err(|e| e as u64)'))
        a = g.map()
        raw(f'rust.std.heap:array::map#{i}', f'("std::array::<impl [T; N]>::map@heap" {nmv(v)} {a[0]} {LOG0})',
            '{ let log = std::cell::RefCell::new(Vec::<u64>::new()); let r = ' + rsv(v) + f'.into_iter().map({a[1]}).collect::<Vec<u64>>(); let out = log.borrow().clone(); (r, out) }}')
        # Vec::extend with a lazily mapped iterator
        nsrc, rsrc = src(vals(rng, 6))
        f = g.map()
        raw(f'rust.std.heap:Vec::extend#{i}',
            f'(case ("{IT}map@heap" {nsrc} {f[0]} {LOG0}) (T2 (it hp) ("<std::vec::Vec<T, A> as std::iter::Extend<T>>::extend@heap" {ID_DICT} {nmv(v)} it hp)))',
            '{ let log = std::cell::RefCell::new(Vec::<u64>::new()); let mut v = ' + rsv(v) + f'; v.extend({rsrc}.map({f[1]})); let out = log.borrow().clone(); ((), v, out) }}')


slice_cases()


# iter::from_fn: the closure's state is the log itself (its length); the iterator is not fused, so take(n) past the end
# calls the closure again
for i in range(40):
    rng = random.Random(f'heapfromfn:{i}')
    t, k, m = (rng.randint(1, 5) * 1000), rng.randint(0, 6), rng.randint(0, 10)
    f = (f'(lam ((u unit) (h {LT})) (T2 (if (< (u64.of_int (arr.len h)) {k}u64) (Some (u64.of_int (arr.len h))) (the (Option u64) None)) '
         f'(arr.push h (+ (u64.of_int (arr.len h)) {t}u64))))')
    fr = (f'|| {{ let n = log.borrow().len() as u64; log.borrow_mut().push(n + {t}); if n < {k} {{ Some(n) }} else {{ None }} }}')
    nm = (f'(case ("std::iter::from_fn@heap" {f} {LOG0}) (T2 (it hp) (case ("{IT}take@heap" it {m}u64 hp) (T2 (it2 hp2) '
          f'("{IT}collect@heap" h.collect_vec.H it2 hp2)))))')
    raw(f'rust.std.heap:from_fn#{i}', nm, wrap(f'std::iter::from_fn({fr}).take({m}).collect::<Vec<u64>>()'))


# WG-6519: the lifted dictionary helpers, as the translation passes them to the `@heap` models
FV = 'dict.FromIterator.Vec.H'   # the lifted helpers' bodies; the `@heap` names wrap them
for i in range(40):
    rng = random.Random(f'heapdict:{i}')
    g = Gen(rng)
    nsrc, rsrc = src(vals(rng, 7))
    f = g.map()
    raw(f'rust.std.heap:dict.FromIterator@Vec#{i}',
        f'(case ("{IT}map@heap" {nsrc} {f[0]} {LOG0}) (T2 (it hp) ("{IT}collect@heap" {FV} it hp)))',
        wrap(f'{rsrc}.map({f[1]}).collect::<Vec<u64>>()'))
    nsrc, rsrc = src(vals(rng, 7))
    f = g.opt()
    raw(f'rust.std.heap:dict.FromIterator@Option#{i}',
        f'(case ("{IT}map@heap" {nsrc} {f[0]} {LOG0}) (T2 (it hp) ("{IT}collect@heap" (dict.FromIterator.Option.H {FV}) it hp)))',
        wrap(f'{rsrc}.map({f[1]}).collect::<Option<Vec<u64>>>()'))
    nsrc, rsrc = src(vals(rng, 5))
    f = g.flat()
    raw(f'rust.std.heap:dict.IntoIterator@Vec#{i}',
        f'(case ("{IT}flat_map@heap" (lam ((v (array u64)) (hh {LT})) (T2 (h.iter_lift (dict.IntoIterator.Vec v)) hh)) {nsrc} {f[0]} {LOG0}) (T2 (it hp) ("{IT}collect@heap" {FV} it hp)))',
        wrap(f'{rsrc}.flat_map({f[1]}).collect::<Vec<u64>>()'))
