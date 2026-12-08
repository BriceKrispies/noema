"""generic_array 0.14.7, a library of the trusted base (WG-6519), against the crate itself: `GenericArray<T, N>` is
`array T` and the models of `models/96_generic_array.nm` give what the crate's own (unsafe) code gives."""
import random
from core import raw

G = 'generic_array::GenericArray'
P = {
    'deref': f'<{G}<T, N> as std::ops::Deref>::deref',
    'as_slice': f'{G}::<T, N>::as_slice',
    'clone': f'generic_array::impls::<impl std::clone::Clone for {G}<T, N>>::clone',
    'default': f'generic_array::impls::<impl std::default::Default for {G}<T, N>>::default',
    'from_slice': f'{G}::<T, N>::from_slice',
}
rng = random.Random(20261207)
STRS = ['', 'a', 'sha', 'nyn', 'émoji ✓', 'x y']


def val(t):
    if t == 'u8': return rng.randrange(256)
    if t == 'u32': return rng.randrange(2 ** 32)
    if t == 'u64': return rng.randrange(2 ** 64)
    return rng.choice(STRS)


BS = chr(92)


def esc(v):
    return '"' + v.replace(BS, BS + BS).replace('"', BS + '"') + '"'


def nm_v(t, v):
    return f'{v}{t}' if t != 'str' else esc(v)


def rs_v(t, v):
    return f'{v}{t}' if t != 'str' else esc(v) + '.to_string()'


def rs_t(t):
    return 'String' if t == 'str' else t


def nm_arr(t, vs):
    return f'(arr.lit {t} ' + ' '.join(nm_v(t, v) for v in vs) + ')'


def rs_arr(t, vs):
    return '[' + ', '.join(rs_v(t, v) for v in vs) + ']'


def ga(t, n):
    return f'generic_array::GenericArray<{rs_t(t)}, generic_array::typenum::U{n}>'


ELEMS = ['u8', 'u32', 'str']
LENS = [1, 3, 4, 16, 32]
for t in ELEMS:
    for n in LENS:
        for i in range(3):
            vs = [val(t) for _ in range(n)]
            mk = f'{{ let g: {ga(t, n)} = {rs_arr(t, vs)}.into(); g }}'
            raw(f'ga.deref@{t},{n}#{i}', f'("{P["deref"]}" {nm_arr(t, vs)})', f'std::ops::Deref::deref(&{mk}).to_vec()')
            raw(f'ga.as_slice@{t},{n}#{i}', f'("{P["as_slice"]}" {nm_arr(t, vs)})', f'{mk}.as_slice().to_vec()')
            raw(f'ga.clone@{t},{n}#{i}', f'("{P["clone"]}" (lam ((x {t})) x) {nm_arr(t, vs)})', f'{mk}.clone().to_vec()')
            b = 13 + 6 * (n - 1)
            raw(f'ga.from_array@{t},{n}#{i}', f'("generic_array::impls::{{impl#{b}}}::from" {nm_arr(t, vs)})', f'{mk}.to_vec()')
            raw(f'ga.into_array@{t},{n}#{i}', f'("generic_array::impls::{{impl#{b + 1}}}::from" {nm_arr(t, vs)})',
                f'{{ let a: [{rs_t(t)}; {n}] = <[{rs_t(t)}; {n}]>::from({mk}); a.to_vec() }}')
            raw(f'ga.from_array_ref@{t},{n}#{i}', f'("generic_array::impls::{{impl#{b + 2}}}::from" {nm_arr(t, vs)})',
                f'{{ let a = {rs_arr(t, vs)}; <&{ga(t, n)}>::from(&a).to_vec() }}')
            # from_slice: the slice of the length, one shorter and one longer
            for k, m in enumerate([n, n - 1, n + 1]):
                ws = [val(t) for _ in range(m)]
                raw(f'ga.from_slice@{t},{n}#{i}.{k}', f'("{P["from_slice"]}" {n}u64 {nm_arr(t, ws)})',
                    f'{{ let v: Vec<{rs_t(t)}> = vec!{rs_arr(t, ws)}; {G}::<{rs_t(t)}, generic_array::typenum::U{n}>::from_slice(&v).to_vec() }}')
DEFAULTS = {'u8': '0u8', 'u32': '0u32', 'u64': '0u64', 'str': '""', 'bool': 'false'}
for t in ['u8', 'u32', 'u64', 'str', 'bool']:
    for n in [1, 7, 32, 64, 128]:
        raw(f'ga.default@{t},{n}', f'("{P["default"]}" {DEFAULTS[t]} {n}u64)',
            f'{{ let g: {ga(t, n)} = Default::default(); g.to_vec() }}')
