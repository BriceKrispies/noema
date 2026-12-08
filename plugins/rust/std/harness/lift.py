"""Heap-threading variants of the higher-order models (WG-6442): `rust.std.<id>@heap`.

The translation passes a closure that writes its captures as a function `(A, Heap) -> (B, Heap)` (NAMING.md).  This
tool lifts the pure models mechanically.  In the lifted universe every function value threads the heap, so a function
`A -> B` is `A -> Hp -> (B, Hp)`, and an iterator is an `IterH` (94_heapsupport.nm).  The lift is the state-monad
translation of the model language: an expression `e` becomes an expression of type `(e, Hp)` that evaluates the calls
inside `e` in order, left to right, and passes the heap from one to the next.  Calls that run a function value (a local
variable, a lifted definition) take the heap and return the new one; everything else stays as written.

Output: models/95_heap.nm.  Usage: python lift.py [std directory]   (run by run.sh before the models are read).
"""
import glob
import os
import sys

from sx import read_all, show, Str

HP = 'Hp'
CTOR = {'Mk': 'MkH', 'Done': 'DoneH', 'Yield': 'YieldH'}
TYPE_REN = {'Iter': 'IterH', 'Step': 'StepH'}
HOF_PRIMS = {'arr.fold': 'h.arr_fold_H', 'arr.map': 'h.arr_map_H'}
TYPE_ARG_HEADS = {'arr.empty', 'arr.lit'}
PURE_CTX_CTORS = {'TryMk'}          # their fields are pure functions: the try dictionary
EXCLUDE = ('std::fmt::', 'core::fmt::', 'rust.std.')
# the dictionary helpers are lifted too: an iterator dictionary (FromIterator, IntoIterator, Sum) is passed lifted
LIFTED_HELPERS = ('rust.std.h.dict.', 'rust.std.h.iter_mut.')


def excluded(path):
    return path.startswith(EXCLUDE) and not path.startswith(LIFTED_HELPERS)


# census items whose trailing function parameters are dictionaries, not closures: (path fragment, parameter names)
DICT_PARAMS = [('Iterator::partition', {'push'}), ('::concat', {'c'}), ('TryFrom<&[T]> for [T; N]>::try_from', {'c'}),
               ]
# census items whose leading function parameters are closures, not dictionaries: (path fragment, parameter names)
CLOSURE_PARAMS = [('std::cmp::max_by_key', {'f'}), ('std::cmp::min_by_key', {'f'})]
# 96_threads.nm (WG-6544) is its own universe: its models are polymorphic in the shared state, which the translation's
# threaded body mode instantiates with the heap (WG-6545, docs/design/rust-translation.md "Threads"); they take no
# dictionary and no effectful function, so there is nothing to lift
SKIP_FILES = ('94_', '95_', '96_', '99_')
PATFN = set()


def is_str(x):
    return isinstance(x, Str)


def is_atom(x):
    return isinstance(x, str) and not isinstance(x, Str)


def path_of(x):
    return x[1:-1] if is_str(x) else None


# ---------------------------------------------------------------- reading

def subst(x, sub):
    if isinstance(x, list):
        return [subst(y, sub) for y in x]
    s = str(x)
    for k, v in sub:
        s = s.replace(k, v)
    return Str(s) if is_str(x) else s


def expand(xs):
    out = []
    for x in xs:
        if isinstance(x, list) and x and x[0] == '@each':
            vars_, items, body = x[1], x[2], x[3:]
            for it in items:
                vals = [it] if len(vars_) == 1 else it
                sub = [(v, (w if isinstance(w, str) and not is_str(w) else (w[1:-1] if is_str(w) else show(w))))
                       for v, w in zip(vars_, vals)]
                out += expand([subst(b, sub) for b in body])
        elif isinstance(x, list):
            out.append(expand(x))
        else:
            out.append(x)
    return out


class Def:
    pass


def read_models(std):
    forms = []
    for f in sorted(glob.glob(os.path.join(std, 'models', '*.nm'))):
        if os.path.basename(f).startswith(SKIP_FILES):
            continue
        forms += expand(read_all(open(f, encoding='utf-8').read()))
    return forms


def parse_defs(forms):
    defs = []
    inout = set()
    sames = []
    for f in forms:
        if not isinstance(f, list) or not f:
            continue
        if f[0] == 'inout':
            inout |= {path_of(p) for p in f[1:]}
        elif f[0] == 'patfn':
            PATFN.update(path_of(p) for p in f[1:])
        elif f[0] in ('same', 'sames'):
            sames.append(f)
        elif f[0] == 'def':
            d = Def()
            d.name = f[1]
            rest = f[2:]
            d.short = None
            if is_atom(rest[0]):
                d.short = rest[0]
                rest = rest[1:]
            d.tparams, d.ty, d.body = rest
            d.path = path_of(d.name)
            d.atom = d.name if is_atom(d.name) else d.short
            d.n = len(d.ty) - 2 if isinstance(d.ty, list) and d.ty and d.ty[0] == '->' else 0
            d.params = d.ty[1:-1] if d.n else []
            d.res = d.ty[-1] if d.n else d.ty
            defs.append(d)
    return defs, inout, sames


def mentions(x, names):
    if isinstance(x, list):
        return any(mentions(y, names) for y in x)
    return str(x) in names


def is_arrow(t):
    return isinstance(t, list) and t and t[0] == '->'


# ---------------------------------------------------------------- types

def lt(t):
    """The lifted type: arrows thread the heap, iterators and steps are the heap-threading ones."""
    if isinstance(t, list):
        if not t:
            return t
        if t[0] == '->':
            return ['->'] + [lt(a) for a in t[1:-1]] + [HP, ['Tuple2', lt(t[-1]), HP]]
        if is_atom(t[0]) and t[0] in TYPE_REN:
            return [TYPE_REN[t[0]], HP] + [lt(a) for a in t[1:]]
        return [lt(a) for a in t]
    return t


class Lifter:
    def __init__(self, std):
        self.std = std
        forms = read_models(std)
        self.defs, self.inout, self.sames = parse_defs(forms)
        self.by_atom = {}
        self.by_path = {}
        for d in self.defs:
            if d.atom:
                self.by_atom[d.atom] = d
            if d.path:
                self.by_path[d.path] = d
        self.fresh_n = 0
        self.universe = {}          # def -> True
        self.entry = []             # (def, kind) seeds

    # ------------------------------------------------------------ analysis
    def lead_arrows(self, d):
        k = 0
        for p in d.params:
            if is_arrow(p):
                k += 1
            else:
                break
        return k

    def param_names(self, d):
        b = d.body
        if isinstance(b, list) and b and b[0] == 'lam' and isinstance(b[1], list):
            return [(p if is_atom(p) else p[0]) for p in b[1]]
        return [None] * d.n

    def dict_param(self, d, i):
        """Is parameter i of a census item a dictionary (passed as a pure function by the translation)?"""
        p = d.params[i]
        if not is_arrow(p):
            return False
        if mentions(p, TYPE_REN):
            return False              # an iterator dictionary is passed lifted
        names = self.param_names(d)
        for frag, ns in CLOSURE_PARAMS:
            if d.path and frag in d.path and names[i] in ns:
                return False
        if i < self.lead_arrows(d):
            return True
        for frag, ns in DICT_PARAMS:
            if d.path and frag in d.path and (names[i] in ns or not ns):
                return True
        return False

    def closure_params(self, d):
        return [i for i, p in enumerate(d.params) if is_arrow(p) and not self.dict_param(d, i)
                and not mentions(p, TYPE_REN)] + \
               [i for i, p in enumerate(d.params) if is_arrow(p) and mentions(p, TYPE_REN) and i >= self.lead_arrows(d)]

    def seeds(self):
        out = []
        for d in self.defs:
            if not d.path or d.path in PATFN or excluded(d.path) or d.n == 0 and not mentions(d.ty, TYPE_REN):
                continue
            if d.path in ('std::ops::Fn::call', 'std::ops::FnMut::call_mut', 'std::ops::FnOnce::call_once'):
                continue
            if isinstance(d.ty, list) and d.ty and d.ty[0] == '->e':
                continue              # an effect item (WG-6519) has no heap-threading variant
            closure = bool(self.closure_params(d))
            iter_param = any(mentions(p, TYPE_REN) for p in d.params)
            iter_res = mentions(d.res, TYPE_REN)
            if closure or iter_param:
                out.append((d, 'lift'))
            elif iter_res:
                out.append((d, 'producer'))
        return out

    def need_lift(self, d):
        return mentions(d.ty, TYPE_REN) or any(is_arrow(p) for p in d.params)

    def refs(self, e, scope, acc):
        if isinstance(e, list):
            if not e:
                return
            h = e[0]
            if is_atom(h) and h in ('lam',) and len(e) == 3:
                ps = {p if is_atom(p) else p[0] for p in e[1]}
                self.refs(e[2], scope | ps, acc)
                return
            if is_atom(h) and h == 'case' and len(e) >= 2:
                self.refs(e[1], scope, acc)
                for alt in e[2:]:
                    vs = set(alt[1]) if len(alt) == 3 and isinstance(alt[1], list) else set()
                    self.refs(alt[-1], scope | vs, acc)
                return
            if is_atom(h) and h == 'let' and len(e) == 4 and is_atom(e[1]):
                self.refs(e[2], scope, acc)
                self.refs(e[3], scope | {e[1]}, acc)
                return
            if is_str(h):
                d = self.by_path.get(path_of(h))
                if d:
                    acc.add(d)
            elif is_atom(h) and h not in scope and h in self.by_atom:
                acc.add(self.by_atom[h])
            for x in e[1:] if (is_atom(h) or is_str(h)) else e:
                self.refs(x, scope, acc)
        elif is_atom(e) and e not in scope and e in self.by_atom:
            acc.add(self.by_atom[e])

    def build_universe(self):
        seeds = self.seeds()
        self.entry = seeds
        work = [d for d, k in seeds if k == 'lift']
        uni = set()
        while work:
            d = work.pop()
            if d in uni:
                continue
            uni.add(d)
            acc = set()
            self.refs(d.body, set(), acc)
            for r in acc:
                if r not in uni and self.need_lift(r) and not self.is_support(r):
                    work.append(r)
        self.universe = uni

    def is_support(self, d):
        return d.atom in HOF_PRIMS.values() or (d.atom or '').startswith(('h.arr_fold', 'h.arr_map', 'h.step_lift', 'h.iter_lift'))

    # ------------------------------------------------------------ naming
    def core_name(self, d):
        """The definition that the lifted universe calls: (name form, short)."""
        if d.atom:
            return d.atom + '.H'
        return Str('"rust.std.hcore:' + d.path + '"')

    def core_ref(self, d):
        return self.core_name(d)

    def fresh(self, base='v'):
        self.fresh_n += 1
        return f'{base}%{self.fresh_n}'

    # ------------------------------------------------------------ expressions
    def norm(self, e):
        if not isinstance(e, list) or not e:
            return e
        h = e[0]
        if is_atom(h):
            if h == 'and' and len(e) == 3:
                return ['if', self.norm(e[1]), self.norm(e[2]), 'false']
            if h == 'or' and len(e) == 3:
                return ['if', self.norm(e[1]), 'true', self.norm(e[2])]
            if h == 'let' and len(e) == 3 and isinstance(e[1], list):
                bs, body = e[1], self.norm(e[2])
                for b in reversed(bs):
                    body = ['let', b[0], self.norm(b[1]), body]
                return body
            if h == 'lam':
                return ['lam', [(p if is_atom(p) else p) for p in e[1]], self.norm(e[2])]
            if h == 'case':
                alts = []
                for a in e[2:]:
                    alts.append(a[:-1] + [self.norm(a[-1])])
                return ['case', self.norm(e[1])] + alts
        return [self.norm(x) for x in e]

    def resolve(self, head):
        if is_str(head):
            return self.by_path.get(path_of(head))
        if is_atom(head):
            return self.by_atom.get(head)
        return None

    def call_kind(self, e, scope, pl):
        """'local', 'full' (universe, all arguments), 'partial', 'hof' or None for a pure application."""
        h = e[0]
        if is_atom(h) and h in pl:
            return None
        if is_atom(h) and h in scope:
            return 'local'
        if is_atom(h) and h in HOF_PRIMS:
            return 'hof'
        d = self.resolve(h)
        if d is not None and d in self.universe:
            if d.n == 0:
                return 'value'
            return 'full' if len(e) - 1 >= d.n else 'partial'
        return None

    def is_eff(self, e, scope, pl):
        if not isinstance(e, list) or not e:
            return False
        h = e[0]
        if is_atom(h):
            if h == 'lam':
                return False
            if h == 'let':
                return self.is_eff(e[2], scope, pl) or self.is_eff(e[3], scope | {e[1]}, pl)
            if h == 'case':
                if self.is_eff(e[1], scope, pl):
                    return True
                for a in e[2:]:
                    vs = set(a[1]) if len(a) == 3 else set()
                    pl2 = pl | vs if a[0] in PURE_CTX_CTORS else pl
                    if self.is_eff(a[-1], scope | vs, pl2):
                        return True
                return False
            if h in ('if', 'the', 'fail'):
                return any(self.is_eff(x, scope, pl) for x in (e[2:] if h == 'the' else e[1:]))
        k = self.call_kind(e, scope, pl)
        if k in ('local', 'full', 'hof'):
            return True
        args = e[1:] if (is_atom(h) or is_str(h)) else e
        return any(self.is_eff(x, scope, pl) for x in args)

    def tyann(self, p):
        return p if is_atom(p) else [p[0], lt(p[1])]

    def pure(self, e, scope, pl):
        """A pure expression (no heap-threading call runs in it): the lambdas become heap-threading."""
        if is_atom(e):
            if e in CTOR:
                return CTOR[e]
            if e not in scope:
                d = self.by_atom.get(e)
                if d is not None and d in self.universe:
                    return self.core_name(d)
            return e
        if not isinstance(e, list) or not e:
            return e
        h = e[0]
        if is_atom(h):
            if h == 'lam':
                ps = e[1]
                hv = self.fresh('hp')
                names = {p if is_atom(p) else p[0] for p in ps}
                body = self.tr(e[2], scope | names, hv, pl - names)
                return ['lam', [self.tyann(p) for p in ps] + [[hv, HP]], body]
            if h == 'the':
                return ['the', lt(e[1]), self.pure(e[2], scope, pl)]
            if h in TYPE_ARG_HEADS:
                return [h, lt(e[1])] + [self.pure(x, scope, pl) for x in e[2:]]
            if h == 'let':
                return ['let', e[1], self.pure(e[2], scope, pl), self.pure(e[3], scope | {e[1]}, pl - {e[1]})]
            if h == 'if':
                return ['if'] + [self.pure(x, scope, pl) for x in e[1:]]
            if h == 'case':
                return ['case', self.pure(e[1], scope, pl)] + [self.alt_pure(a, scope, pl) for a in e[2:]]
            if h in CTOR:
                return [CTOR[h]] + [self.pure(x, scope, pl) for x in e[1:]]
            if h in scope or h in pl:
                return [h] + [self.pure(x, scope, pl) for x in e[1:]]
        k = self.call_kind(e, scope, pl)
        if k in ('partial', 'value'):
            d = self.resolve(h)
            return [self.core_name(d)] + [self.pure(x, scope, pl) for x in e[1:]]
        if k in ('local', 'full', 'hof'):
            raise RuntimeError('pure: effectful call ' + show(e))
        head = h if (is_atom(h) or is_str(h)) else self.pure(h, scope, pl)
        return [head] + [self.pure(x, scope, pl) for x in e[1:]]

    def alt_pure(self, a, scope, pl):
        vs = set(a[1]) if len(a) == 3 else set()
        pat = CTOR.get(a[0], a[0]) if is_atom(a[0]) else a[0]
        pl2 = (pl | vs) if a[0] in PURE_CTX_CTORS else pl - vs
        body = self.pure(a[-1], scope | vs, pl2)
        return [pat] + ([a[1]] if len(a) == 3 else []) + [body]

    def pair(self, v, h):
        return ['T2', v, h]

    def bind(self, rhs, v, h1, rest):
        """(case rhs (T2 (v h1) rest))"""
        return ['case', rhs, ['T2', [v, h1], rest]]

    def tr(self, e, scope, h, pl):
        """The heap-threading form of e: an expression of type (value, heap) given the heap variable h."""
        if not self.is_eff(e, scope, pl):
            return self.pair(self.pure(e, scope, pl), h)
        hd = e[0]
        if is_atom(hd):
            if hd == 'let':
                x = e[1]
                if self.is_eff(e[2], scope, pl):
                    h1 = self.fresh('hp')
                    return self.bind(self.tr(e[2], scope, h, pl), x, h1, self.tr(e[3], scope | {x}, h1, pl - {x}))
                return ['let', x, self.pure(e[2], scope, pl), self.tr(e[3], scope | {x}, h, pl - {x})]
            if hd == 'if':
                if self.is_eff(e[1], scope, pl):
                    c, h1 = self.fresh('c'), self.fresh('hp')
                    return self.bind(self.tr(e[1], scope, h, pl), c, h1,
                                     ['if', c, self.tr(e[2], scope, h1, pl), self.tr(e[3], scope, h1, pl)])
                return ['if', self.pure(e[1], scope, pl), self.tr(e[2], scope, h, pl), self.tr(e[3], scope, h, pl)]
            if hd == 'case':
                def alts(hv):
                    out = []
                    for a in e[2:]:
                        vs = set(a[1]) if len(a) == 3 else set()
                        pat = CTOR.get(a[0], a[0]) if is_atom(a[0]) else a[0]
                        pl2 = (pl | vs) if a[0] in PURE_CTX_CTORS else pl - vs
                        out.append([pat] + ([a[1]] if len(a) == 3 else []) + [self.tr(a[-1], scope | vs, hv, pl2)])
                    return out
                if self.is_eff(e[1], scope, pl):
                    s, h1 = self.fresh('s'), self.fresh('hp')
                    return self.bind(self.tr(e[1], scope, h, pl), s, h1, ['case', s] + alts(h1))
                return ['case', self.pure(e[1], scope, pl)] + alts(h)
            if hd == 'the':
                v, h1 = self.fresh('v'), self.fresh('hp')
                return self.bind(self.tr(e[2], scope, h, pl), v, h1, self.pair(['the', lt(e[1]), v], h1))
        # an application
        kind = self.call_kind(e, scope, pl)
        args = e[1:]
        binds = []
        cur = h
        outs = []
        for a in args:
            if self.is_eff(a, scope, pl):
                v, h1 = self.fresh('v'), self.fresh('hp')
                binds.append((self.tr(a, scope, cur, pl), v, h1))
                cur = h1
                outs.append(v)
            else:
                outs.append(self.pure(a, scope, pl))
        head = hd
        if kind == 'local':
            call = [hd] + outs + [cur]
        elif kind == 'hof':
            call = [HOF_PRIMS[hd]] + outs + [cur]
        elif kind == 'full':
            d = self.resolve(hd)
            call = [self.core_name(d)] + outs + [cur]
            if is_str(hd) and d.path in self.inout:
                # the census item returns the result first; the lifted core returns the updated value first
                r, h2 = self.fresh('r'), self.fresh('hp')
                call = self.bind(call, r, h2, self.pair(self.swap_inout(d, r), h2))
        else:
            head = hd if (is_atom(hd) or is_str(hd)) else self.pure(hd, scope, pl)
            if kind in ('partial', 'value'):
                head = self.core_name(self.resolve(hd))
            if is_atom(head) and head in CTOR:
                head = CTOR[head]
            call = self.pair([head] + outs, cur)
        for rhs, v, h1 in reversed(binds):
            call = self.bind(rhs, v, h1, call)
        return call

    def swap_inout(self, d, r):
        res = d.res
        if isinstance(res, list) and res[0] == 'Tuple2':
            a, b = self.fresh('a'), self.fresh('b')
            return ['case', r, ['T2', [a, b], ['T2', b, a]]]
        a, b, c = self.fresh('a'), self.fresh('b'), self.fresh('c')
        return ['case', r, ['T3', [a, b, c], ['T3', c, a, b]]]

    # ------------------------------------------------------------ definitions
    def core_def(self, d):
        body = self.norm(d.body)
        tps = [HP] + list(d.tparams)
        name = self.core_name(d)
        if d.n == 0:
            return ['def', name, tps, lt(d.ty), self.pure(body, set(), frozenset())]
        ps = body[1] if isinstance(body, list) and body and body[0] == 'lam' else None
        if ps is None or len(ps) != d.n:
            vs = [self.fresh('x') for _ in range(d.n)]
            ps = vs
            inner = [body] + vs
            names = set(vs)
        else:
            inner = body[2]
            names = {p if is_atom(p) else p[0] for p in ps}
        hv = self.fresh('hp')
        ty = ['->'] + [lt(p) for p in d.params] + [HP, ['Tuple2', lt(d.res), HP]]
        lam = ['lam', [self.tyann(p) for p in ps] + [[hv, HP]], self.tr(inner, set(names), hv, frozenset())]
        return ['def', name, tps, ty, lam]

    def final_res(self, d):
        r = d.res
        if d.path in self.inout and isinstance(r, list):
            if r[0] == 'Tuple2':
                return ['Tuple2', r[2], r[1]]
            if r[0] == 'Tuple3':
                return ['Tuple3', r[3], r[1], r[2]]
        return r

    def wrapper(self, d, kind):
        tps = [HP] + list(d.tparams)
        xs = [f'x{i}' for i in range(d.n)]
        hv = 'hp'
        if d.n == 0:
            raise RuntimeError('a zero-argument item')
        ptys = []
        args = []
        for i, p in enumerate(d.params):
            if self.dict_param(d, i):
                k = len(p) - 2
                ys = [f'y{j}' for j in range(k)]
                lam = ['lam', [[y, a] for y, a in zip(ys, p[1:-1])] + [['hq', HP]],
                       ['T2', [xs[i]] + ys, 'hq']]
                args.append(lam)
                ptys.append(p)
            else:
                args.append(xs[i])
                ptys.append(lt(p))
        res = self.final_res(d)
        if kind == 'producer':
            ty = ['->'] + ptys + [HP, ['Tuple2', self.lift_type(res), HP]]
            call = [d.name] + xs
            body = self.bind_lift(res, call, hv)
            return ['def', Str('"' + d.path + '@heap"'), tps, ty,
                    ['lam', [[x, p] for x, p in zip(xs, d.params)] + [[hv, HP]], body]]
        if d.path in self.inout:
            raw = d.res
            if raw[0] == 'Tuple2':
                fin = ['Tuple3', lt(raw[2]), lt(raw[1]), HP]
                sw = ['case', 'r', ['T2', ['a', 'b'], ['T3', 'b', 'a', 'hq']]]
            else:
                fin = ['Tuple4', lt(raw[3]), lt(raw[1]), lt(raw[2]), HP]
                sw = ['case', 'r', ['T3', ['a', 'b', 'c'], ['T4', 'c', 'a', 'b', 'hq']]]
            ty = ['->'] + ptys + [HP, fin]
            body = ['case', [self.core_name(d)] + args + [hv], ['T2', ['r', 'hq'], sw]]
        else:
            ty = ['->'] + ptys + [HP, ['Tuple2', lt(res), HP]]
            body = [self.core_name(d)] + args + [hv]
        lam = ['lam', [[x, p] for x, p in zip(xs, ptys)] + [[hv, HP]], body]
        return ['def', Str('"' + d.path + '@heap"'), tps, ty, lam]

    def lift_type(self, t):
        return lt(t)

    def bind_lift(self, t, call, hv):
        """(T2 lifted-value hp) for the pure call whose result has type t."""
        if not mentions(t, TYPE_REN):
            return ['T2', call, hv]
        v = self.fresh('r')
        return ['let', v, call, ['T2', self.lift_val(t, v), hv]]

    def lift_val(self, t, e):
        if not mentions(t, TYPE_REN):
            return e
        if isinstance(t, list) and t[0] == 'Iter':
            return ['h.iter_lift', e]
        if isinstance(t, list) and t[0] in ('Tuple2', 'Tuple3'):
            n = len(t) - 1
            vs = [self.fresh('t') for _ in range(n)]
            return ['case', e, ['T%d' % n, vs, ['T%d' % n] + [self.lift_val(ti, v) for ti, v in zip(t[1:], vs)]]]
        if isinstance(t, list) and t[0] == 'Option':
            v = self.fresh('o')
            return ['case', e, ['None', ['the', lt(t), 'None']], ['Some', [v], ['Some', self.lift_val(t[1], v)]]]
        raise RuntimeError('lift_val: ' + show(t))

    # ------------------------------------------------------------ output
    def run(self):
        self.build_universe()
        out = ['; Heap-threading variants of the higher-order models: GENERATED by harness/lift.py, do not edit.',
               '; See lift.py for the translation.  Every function value in this universe takes the heap and returns it.', '']
        errors = []
        for d in sorted(self.universe, key=lambda d: (d.path or '', d.atom or '')):
            try:
                out.append(show(self.core_def(d)))
            except Exception as ex:      # noqa
                errors.append((d.path or d.atom, str(ex)[:200]))
        wrapped = set()
        for d, kind in self.entry:
            try:
                if kind == 'lift' and d not in self.universe:
                    continue
                out.append(show(self.wrapper(d, kind)))
                wrapped.add(d.path)
            except Exception as ex:      # noqa
                errors.append((d.path, str(ex)[:200]))
        for f in self.sames:
            if f[0] == 'sames':
                tgt = path_of(f[2])
                if tgt in wrapped:
                    out.append(show(['sames', [Str('"' + path_of(p) + '@heap"') for p in f[1]], Str('"' + tgt + '@heap"')]))
            elif path_of(f[2]) in wrapped:
                out.append(show(['same', Str('"' + path_of(f[1]) + '@heap"'), Str('"' + path_of(f[2]) + '@heap"')]))
        return '\n'.join(out) + '\n', errors


def main():
    std = sys.argv[1] if len(sys.argv) > 1 else os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    lf = Lifter(std)
    text, errors = lf.run()
    open(os.path.join(std, 'models', '95_heap.nm'), 'w', encoding='utf-8', newline='\n').write(text)
    print(f'lifted {len(lf.universe)} definitions, {len(lf.entry)} entry points, {len(errors)} errors')
    for p, m in errors:
        print('ERROR', p, m)


if __name__ == '__main__':
    main()
