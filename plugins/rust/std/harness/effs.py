"""Effect-carrying variants of the higher-order models (WG-6519, owner decision 2026-12-07): `rust.std.<id>@eff`.

A closure that performs host effects is passed to a model's `@eff` variant.  Every function value in this universe
performs the full program effect list E (the sorted union of the operations the effect models name, `->e` in the model
sources), so every arrow of a lifted type is `(->e E ...)` and an iterator is an `IterE`, whose functions perform E.
The bodies are the pure models' own: a lambda takes its effects from its expected type, so nothing else changes but the
names (a lifted definition calls lifted definitions) and the higher-order primitives, which take pure functions and are
replaced by recursive definitions.  The translation passes a function with fewer effects wrapped up to E (NAMING.md
"Effects").  The universe is lift.py's: the models that take a closure or an iterator, and what they call.

Output: models/95_eff.nm.  Usage: python effs.py [std directory]
"""
import glob
import os
import sys

from sx import read_all, show, Str
import lift
from lift import Lifter, is_atom, is_str, path_of

TYPE_REN = {'Iter': 'IterE', 'Step': 'StepE'}
CTOR = {'Mk': 'MkE', 'Done': 'DoneE', 'Yield': 'YieldE'}
HOF = {'arr.fold': 'h.arr_fold_E', 'arr.map': 'h.arr_map_E'}


def effect_ops(std):
    ops = set()

    def walk(x):
        if isinstance(x, list):
            if x and x[0] == '->e' and len(x) > 1 and isinstance(x[1], list):
                ops.update(path_of(o) for o in x[1])
            for y in x:
                walk(y)
    for f in sorted(glob.glob(os.path.join(std, 'models', '*.nm'))):
        if not os.path.basename(f).startswith(lift.SKIP_FILES):
            walk(read_all(open(f, encoding='utf-8').read()))
    return sorted(ops)


class Eff:
    def __init__(self, std):
        self.std = std
        self.lf = Lifter(std)
        self.lf.build_universe()
        self.ops = effect_ops(std)
        self.E = [Str('"' + o + '"') for o in self.ops]

    def lt(self, t):
        if isinstance(t, list) and t:
            if t[0] == '->':
                return ['->e', self.E] + [self.lt(a) for a in t[1:]]
            if t[0] == '->e':
                return t
            if is_atom(t[0]) and t[0] in TYPE_REN:
                return [TYPE_REN[t[0]]] + [self.lt(a) for a in t[1:]]
            return [self.lt(a) for a in t]
        return t

    def name(self, d):
        return Str('"' + d.path + '@eff"') if d.path else d.atom + '.E'

    def ref(self, x, scope):
        if is_str(x):
            d = self.lf.by_path.get(path_of(x))
            return self.name(d) if d in self.lf.universe else x
        if is_atom(x) and x not in scope:
            if x in CTOR:
                return CTOR[x]
            d = self.lf.by_atom.get(x)
            if d is not None and d in self.lf.universe:
                # by its short name: for an in-out item that is the definition in its own order (Load.expandInout)
                return d.atom + '.E'
        return x

    def tr(self, e, scope):
        if not isinstance(e, list):
            return self.ref(e, scope)
        if not e:
            return e
        h = e[0]
        if is_atom(h) and h == 'lam' and len(e) == 3:
            ps = [p if is_atom(p) else [p[0], self.lt(p[1])] for p in e[1]]
            names = {p if is_atom(p) else p[0] for p in e[1]}
            return ['lam', ps, self.tr(e[2], scope | names)]
        if is_atom(h) and h == 'case':
            alts = []
            for a in e[2:]:
                if len(a) == 3 and isinstance(a[1], list):
                    alts.append([CTOR.get(a[0], a[0]), a[1], self.tr(a[2], scope | set(a[1]))])
                else:
                    alts.append([CTOR.get(a[0], a[0])] + [self.tr(x, scope) for x in a[1:]])
            return ['case', self.tr(e[1], scope)] + alts
        if is_atom(h) and h == 'let' and len(e) == 4 and is_atom(e[1]):
            return ['let', e[1], self.tr(e[2], scope), self.tr(e[3], scope | {e[1]})]
        if is_atom(h) and h == 'the':
            return ['the', self.lt(e[1]), self.tr(e[2], scope)]
        if is_atom(h) and h in lift.TYPE_ARG_HEADS:
            return [h, self.lt(e[1])] + [self.tr(x, scope) for x in e[2:]]
        if is_atom(h) and h in HOF and h not in scope:
            return [HOF[h]] + [self.tr(x, scope) for x in e[1:]]
        return [self.tr(x, scope) for x in e]

    def lifted(self, d):
        short = [d.atom + '.E'] if d.path and d.atom else []
        return ['def', self.name(d)] + short + [d.tparams, self.lt(d.ty), self.tr(self.lf.norm(d.body), set())]

    def support(self):
        E = show(self.E)
        return [
            '(type StepE (T) (DoneE (IterE T)) (YieldE T (IterE T)))',
            f'(type IterE (T) (MkE (->e {E} unit (StepE T)) (->e {E} unit (StepE T))))',
            '(def h.iter_lift_E (T) (-> (Iter T) (IterE T))',
            '  (lam (it) (case it (Mk (n b) (MkE (lam (u) (h.step_lift_E (n u))) (lam (u) (h.step_lift_E (b u))))))))',
            '(def h.step_lift_E (T) (-> (Step T) (StepE T))',
            '  (lam (s) (case s (Done (r) (DoneE (h.iter_lift_E r))) (Yield (x r) (YieldE x (h.iter_lift_E r))))))',
            f'(def h.arr_fold_E_go (A B) (->e {E} (array A) int B (->e {E} B A B) B)',
            '  (lam (a i acc f) (if (int.lt i (arr.len a)) (h.arr_fold_E_go a (+ i 1) (f acc (arr.get a i)) f) acc)))',
            f'(def h.arr_fold_E (A B) (->e {E} (array A) B (->e {E} B A B) B) (lam (a acc f) (h.arr_fold_E_go a 0 acc f)))',
            f'(def h.arr_map_E_go (A B) (->e {E} (array A) (->e {E} A B) int (array B) (array B))',
            '  (lam (a f i acc) (if (int.lt i (arr.len a)) (h.arr_map_E_go a f (+ i 1) (arr.push acc (f (arr.get a i)))) acc)))',
            f'(def h.arr_map_E (A B) (->e {E} (array A) (->e {E} A B) (array B)) (lam (a f) (h.arr_map_E_go a f 0 (arr.empty B))))',
        ]

    # ------------------------------------------------------------ the heap-threading universe with effects
    def heap_forms(self):
        """`@heap@eff`: the `@heap` universe (94_heapsupport.nm, 95_heap.nm) with every arrow performing E, for a closure
        that writes its captures and performs effects.  Its definitions are renamed (`X@heap@eff`, `atom.HE`-style
        `atomE`), its iterator is the `IterHE`."""
        std = self.std
        forms = []
        for f in ('94_heapsupport.nm', '95_heap.nm'):
            forms += read_all(open(os.path.join(std, 'models', f), encoding='utf-8').read())
        paths, atoms = set(), set()
        for f in forms:
            if isinstance(f, list) and f and f[0] == 'def':
                if is_str(f[1]):
                    paths.add(path_of(f[1]))
                    if len(f) > 5 and is_atom(f[2]):
                        atoms.add(f[2])
                else:
                    atoms.add(f[1])
        ren_t = {'IterH': 'IterHE', 'StepH': 'StepHE'}
        ren_c = {'MkH': 'MkHE', 'DoneH': 'DoneHE', 'YieldH': 'YieldHE'}

        def lt(t):
            if isinstance(t, list) and t:
                if t[0] == '->':
                    return ['->e', self.E] + [lt(a) for a in t[1:]]
                if t[0] == '->e':
                    return t
                if is_atom(t[0]) and t[0] in ren_t:
                    return [ren_t[t[0]]] + [lt(a) for a in t[1:]]
                return [lt(a) for a in t]
            return t

        def ref(x, scope):
            if is_str(x):
                q = path_of(x)
                return Str('"' + q + '@eff"') if q in paths else x
            if is_atom(x) and x not in scope:
                if x in ren_c:
                    return ren_c[x]
                if x in atoms:
                    return x + 'E'
            return x

        def tr(e, scope):
            if not isinstance(e, list):
                return ref(e, scope)
            if not e:
                return e
            h = e[0]
            if is_atom(h) and h == 'lam' and len(e) == 3:
                ps = [p if is_atom(p) else [p[0], lt(p[1])] for p in e[1]]
                names = {p if is_atom(p) else p[0] for p in e[1]}
                return ['lam', ps, tr(e[2], scope | names)]
            if is_atom(h) and h == 'case':
                alts = []
                for a in e[2:]:
                    if len(a) == 3 and isinstance(a[1], list):
                        alts.append([ren_c.get(a[0], a[0]), a[1], tr(a[2], scope | set(a[1]))])
                    else:
                        alts.append([ren_c.get(a[0], a[0])] + [tr(x, scope) for x in a[1:]])
                return ['case', tr(e[1], scope)] + alts
            if is_atom(h) and h == 'let' and len(e) == 4 and is_atom(e[1]):
                return ['let', e[1], tr(e[2], scope), tr(e[3], scope | {e[1]})]
            if is_atom(h) and h == 'the':
                return ['the', lt(e[1]), tr(e[2], scope)]
            if is_atom(h) and h in lift.TYPE_ARG_HEADS:
                return [h, lt(e[1])] + [tr(x, scope) for x in e[2:]]
            return [tr(x, scope) for x in e]

        out = []
        for f in forms:
            if not isinstance(f, list) or not f:
                continue
            if f[0] == 'type':
                name = f[1]
                ctors = [[ren_c.get(c[0], c[0])] + [lt(a) for a in c[1:]] for c in f[3:]]
                out.append(['type', ren_t.get(name, name), f[2]] + ctors)
            elif f[0] == 'def':
                # a producer (a pure model's iterator, lifted) takes no closure: it has no `@heap@eff` variant
                bd = f[-1]
                if (isinstance(bd, list) and len(bd) == 3 and bd[0] == 'lam' and isinstance(bd[2], list) and bd[2]
                        and bd[2][0] == 'let' and isinstance(bd[2][2], list) and bd[2][2] and is_str(bd[2][2][0])
                        and path_of(bd[2][2][0]) not in paths):
                    continue
                rest = f[2:]
                short = []
                if len(rest) == 4 and is_atom(rest[0]):
                    short = [rest[0] + 'E']
                    rest = rest[1:]
                tps, ty, body = rest
                out.append(['def', ref(f[1], set())] + short + [tps, lt(ty), tr(body, set())])
            elif f[0] in ('sames', 'same'):
                out.append([f[0]] + [[ref(x, set()) for x in y] if isinstance(y, list) else ref(y, set()) for y in f[1:]])
        defined = {x[1] for x in out if x[0] == 'def' and is_str(x[1])}
        return [x for x in out if x[0] not in ('sames', 'same') or x[-1] in defined]

    def run(self):
        out = ['; Effect-carrying variants of the higher-order models: GENERATED by harness/effs.py, do not edit.',
               '; Every function value in this universe performs the program effect list ' + show(self.E) + '.', '']
        out += self.support()
        errors = []
        done = set()
        for d in sorted(self.lf.universe, key=lambda d: (d.path or '', d.atom or '')):
            try:
                out.append(show(self.lifted(d)))
                if d.path:
                    done.add(d.path)
            except Exception as ex:      # noqa
                errors.append((d.path or d.atom, str(ex)[:200]))
        ins = sorted(p for p in done if p in self.lf.inout)
        if ins:
            out.append(show(['inout'] + [Str('"' + p + '@eff"') for p in ins]))
        for f in self.lf.sames:
            if f[0] == 'sames':
                tgt = path_of(f[2])
                if tgt in done:
                    out.append(show(['sames', [Str('"' + path_of(p) + '@eff"') for p in f[1]], Str('"' + tgt + '@eff"')]))
            elif path_of(f[2]) in done:
                out.append(show(['same', Str('"' + path_of(f[1]) + '@eff"'), Str('"' + path_of(f[2]) + '@eff"')]))
        out.append('')
        out.append('; ---- `@heap@eff`: the heap-threading universe, every arrow performing the list ----')
        for f in self.heap_forms():
            out.append(show(f))
        return '\n'.join(out) + '\n', errors


def main():
    std = sys.argv[1] if len(sys.argv) > 1 else os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    ef = Eff(std)
    text, errors = ef.run()
    open(os.path.join(std, 'models', '95_eff.nm'), 'w', encoding='utf-8', newline='\n').write(text)
    print(f'lifted {len(ef.lf.universe)} definitions with effects {ef.ops}, {len(errors)} errors')
    for p, m in errors:
        print('ERROR', p, m)


if __name__ == '__main__':
    main()
