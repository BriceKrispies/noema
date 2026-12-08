"""Case generation for the agreement evidence of the Rust standard-library models (WG-6442).

A *spec* names a model (by census path), the types of its arguments, and the Rust expression that calls the
real standard-library item.  The generator draws seeded argument values (edge cases first), and writes

  * `cases.txt`   one line per case: `ID<TAB>expression` in the model language, for `noema-rust-std agree`;
  * `rs/src/main.rs`  a Rust program that evaluates the Rust expression of every case with the real std and
                  prints `ID<TAB>answer` in the canonical text of `RustStd/Eval.lean`;
  * `support.nm`  the named closures the cases pass.

Types are small tuples: a primitive name (`u64`, `usize`, `str`, `bool`, `char`, `f64`, `unit`...), `('opt', t)`,
`('vec', t)`, `('res', t, e)`, `('tup', t..)`, `('ord',)`, `('fn', (args..), ret)`, and `('var', 'T')` before
instantiation.  `ty("?[u64]")` parses the compact text form.
"""
import random, re, itertools, sys

INTS = ['u8', 'u16', 'u32', 'u64', 'usize', 'u128', 'i8', 'i16', 'i32', 'i64', 'isize', 'i128']
BITS = {'u8': 8, 'u16': 16, 'u32': 32, 'u64': 64, 'usize': 64, 'u128': 128,
        'i8': 8, 'i16': 16, 'i32': 32, 'i64': 64, 'isize': 64, 'i128': 128}
PRIMS = set(INTS) | {'bool', 'char', 'f32', 'f64', 'str', 'unit'}


def signed(t):
    return t.startswith('i')


def rng_of(t):
    b = BITS[t]
    return (-(1 << (b - 1)), (1 << (b - 1)) - 1) if signed(t) else (0, (1 << b) - 1)


# ---------------------------------------------------------------- type parser

def ty(s):
    s = s.replace(' ', '')
    t, rest = _ty(s)
    assert rest == '', (s, rest)
    return t


def _ty(s):
    t, rest = _ty0(s)
    if rest.startswith('>'):
        r, rest2 = _ty(rest[1:])
        args = t[1] if t[0] == 'fnargs' else (t,)
        return ('fn', tuple(args), r), rest2
    return t, rest


def _ty0(s):
    if s.startswith('?'):
        t, rest = _ty0(s[1:])
        return ('opt', t), rest
    if s.startswith('['):
        t, rest = _ty(s[1:])
        assert rest[0] == ']', s
        return ('vec', t), rest[1:]
    if s.startswith('Res('):
        a, rest = _ty(s[4:])
        assert rest[0] == ',', s
        b, rest = _ty(rest[1:])
        assert rest[0] == ')', s
        return ('res', a, b), rest[1:]
    if s.startswith('fn()'):
        return ('fnargs', ()), s[4:]
    if s.startswith('fn('):
        ts = []
        rest = s[3:]
        while True:
            t, rest = _ty(rest)
            ts.append(t)
            if rest[0] == ',':
                rest = rest[1:]
                continue
            assert rest[0] == ')', s
            rest = rest[1:]
            break
        return ('fnargs', tuple(ts)), rest
    if s.startswith('('):
        ts = []
        rest = s[1:]
        if rest.startswith(')'):
            return 'unit', rest[1:]
        while True:
            t, rest = _ty(rest)
            ts.append(t)
            if rest[0] == ',':
                rest = rest[1:]
                continue
            assert rest[0] == ')', s
            rest = rest[1:]
            break
        return (('tup',) + tuple(ts)) if len(ts) > 1 else ts[0], rest
    m = re.match(r'[A-Za-z_][A-Za-z_0-9]*', s)
    assert m, s
    name = m.group(0)
    rest = s[m.end():]
    if name == 'ord':
        return ('ord',), rest
    if name in PRIMS:
        return name, rest
    return ('var', name), rest


def subst(t, env):
    if isinstance(t, str):
        return t
    if t[0] == 'var':
        return env[t[1]]
    if t[0] == 'fn':
        return ('fn', tuple(subst(a, env) for a in t[1]), subst(t[2], env))
    return (t[0],) + tuple(subst(x, env) for x in t[1:])


def rs_ty(t):
    if isinstance(t, str):
        return {'str': 'String', 'unit': '()'}.get(t, t)
    k = t[0]
    if k == 'opt': return f'Option<{rs_ty(t[1])}>'
    if k == 'vec': return f'Vec<{rs_ty(t[1])}>'
    if k == 'res': return f'Result<{rs_ty(t[1])},{rs_ty(t[2])}>'
    if k == 'tup': return '(' + ','.join(rs_ty(x) for x in t[1:]) + ')'
    if k == 'ord': return 'std::cmp::Ordering'
    raise ValueError(t)


def nm_ty(t):
    if isinstance(t, str):
        return {'usize': 'u64', 'isize': 'i64'}.get(t, t)
    k = t[0]
    if k == 'opt': return f'(Option {nm_ty(t[1])})'
    if k == 'vec': return f'(array {nm_ty(t[1])})'
    if k == 'res': return f'(Result {nm_ty(t[1])} {nm_ty(t[2])})'
    if k == 'tup': return f'(Tuple{len(t) - 1} ' + ' '.join(nm_ty(x) for x in t[1:]) + ')'
    if k == 'ord': return 'Ordering'
    if k == 'fn': return '(-> ' + (' '.join(nm_ty(a) for a in t[1]) if t[1] else 'unit') + ' ' + nm_ty(t[2]) + ')'
    raise ValueError(t)


def canon(t):
    """Canonical text of a type (a key for the closure library)."""
    if isinstance(t, str): return t
    k = t[0]
    if k == 'opt': return '?' + canon(t[1])
    if k == 'vec': return '[' + canon(t[1]) + ']'
    if k == 'res': return f'Res({canon(t[1])},{canon(t[2])})'
    if k == 'tup': return '(' + ','.join(canon(x) for x in t[1:]) + ')'
    if k == 'ord': return 'ord'
    if k == 'fn': return 'fn(' + ','.join(canon(a) for a in t[1]) + ')>' + canon(t[2])
    raise ValueError(t)


# ---------------------------------------------------------------- escaping

def esc_str(s):
    out = []
    for c in s:
        n = ord(c)
        if c in '"\\' or n < 0x20 or n >= 0x7f:
            out.append('\\u{%x}' % n)
        else:
            out.append(c)
    return '"' + ''.join(out) + '"'


# ---------------------------------------------------------------- values

class Val:
    __slots__ = ('ty', 'rs', 'nm', 'py')

    def __init__(self, ty, rs, nm, py=None):
        self.ty, self.rs, self.nm, self.py = ty, rs, nm, py


STRS = ['', ' ', 'a', 'ab', 'abc', 'hello', 'Hello World', '  padded  ', 'a,b,,c', 'x=1;y=2', 'héllo', 'straße',
        '日本語', 'a😀b', '\n', '\t tab', 'line1\nline2\r\nline3', 'ǅ', 'İ', 'ΑΣ', '0123', '-12', '+7', '12ab', 'a b  c',
        'ünï', ',', 'abcabc', 'ß', ' x ', '\u0000z']

CHARS = ['a', 'b', 'z', 'A', 'Z', '0', '9', ' ', '\n', '\t', '_', '-', ',', 'é', 'ß', 'ǅ', '日', '😀', ' ',
         ' ', '\u0000', '\u007f', 'İ', 'Σ', 'ς', 'x']


def int_val(t, v):
    sfx = t
    nmv = f'{v}{sfx}' if v >= 0 else f'{v}{sfx}'
    rsv = f'{v}{sfx}' if v >= 0 else f'({v}{sfx})'
    return Val(t, rsv, nmv, v)


def int_choices(t):
    lo, hi = rng_of(t)
    base = [0, 1, 2, 3, 5, 7, 10, 100, hi, hi - 1, lo, lo + 1, hi // 2, hi // 2 + 1]
    if signed(t):
        base += [-1, -2, -3, -10, -100, lo // 2]
    return sorted(set(v for v in base if lo <= v <= hi))


def gen(t, rng, small=False):
    """A random value of type t; `small` keeps integers small (for indices and lengths)."""
    if isinstance(t, str):
        if t in INTS:
            lo, hi = rng_of(t)
            if small:
                return int_val(t, rng.randint(max(lo, -3) if signed(t) else 0, 6))
            r = rng.random()
            if r < 0.45:
                return int_val(t, rng.choice(int_choices(t)))
            if r < 0.75:
                return int_val(t, rng.randint(max(lo, -20), min(hi, 40)))
            return int_val(t, rng.randint(lo, hi))
        if t == 'bool':
            b = rng.random() < 0.5
            return Val(t, 'true' if b else 'false', 'true' if b else 'false', b)
        if t == 'char':
            c = rng.choice(CHARS)
            return Val(t, "'\\u{%x}'" % ord(c), f'(char {ord(c)})', c)
        if t == 'str':
            s = rng.choice(STRS) if rng.random() < 0.7 else ''.join(rng.choice('abc d,éx日') for _ in range(rng.randint(0, 6)))
            return Val(t, f'String::from({esc_str(s)})', esc_str(s), s)
        if t == 'unit':
            return Val(t, '()', '()', ())
        if t in ('f32', 'f64'):
            return gen_float(t, rng)
        raise ValueError(t)
    k = t[0]
    if k == 'opt':
        if rng.random() < 0.35:
            return Val(t, f'None::<{rs_ty(t[1])}>', f'(the {nm_ty(t)} None)', None)
        v = gen(t[1], rng, small)
        return Val(t, f'Some::<{rs_ty(t[1])}>({v.rs})', f'(the {nm_ty(t)} (Some {v.nm}))', ('some', v.py))
    if k == 'vec':
        n = rng.choice([0, 0, 1, 2, 3, 4, 5, 6, 8])
        vs = [gen(t[1], rng, small) for _ in range(n)]
        return vec_val(t, vs)
    if k == 'res':
        if rng.random() < 0.5:
            v = gen(t[1], rng, small)
            return Val(t, f'Ok::<{rs_ty(t[1])},{rs_ty(t[2])}>({v.rs})', f'(the {nm_ty(t)} (Ok {v.nm}))', ('ok', v.py))
        v = gen(t[2], rng, small)
        return Val(t, f'Err::<{rs_ty(t[1])},{rs_ty(t[2])}>({v.rs})', f'(the {nm_ty(t)} (Err {v.nm}))', ('err', v.py))
    if k == 'tup':
        vs = [gen(x, rng, small) for x in t[1:]]
        return tup_val(t, vs)
    if k == 'ord':
        i = rng.randint(0, 2)
        n = ['Less', 'Equal', 'Greater'][i]
        return Val(t, f'std::cmp::Ordering::{n}', n, i)
    raise ValueError(t)


def vec_val(t, vs):
    e = t[1]
    rs = f'Vec::<{rs_ty(e)}>::from([' + ', '.join(v.rs for v in vs) + '])'
    nm = f'(arr.lit {nm_ty(e)} ' + ' '.join(v.nm for v in vs) + ')'
    return Val(t, rs, nm, [v.py for v in vs])


def tup_val(t, vs):
    rs = '(' + ', '.join(v.rs for v in vs) + ',)'
    nm = f'(T{len(vs)} ' + ' '.join(v.nm for v in vs) + ')'
    return Val(t, rs, nm, tuple(v.py for v in vs))


F64_BITS = [0x0000000000000000, 0x8000000000000000, 0x3ff0000000000000, 0xbff0000000000000, 0x3fe0000000000000,
            0x4004000000000000, 0xc004000000000000, 0x7ff0000000000000, 0xfff0000000000000, 0x0000000000000001,
            0x7fefffffffffffff, 0x4059000000000000, 0x3fb999999999999a, 0x4024000000000000, 0x4330000000000000]
F32_BITS = [0x00000000, 0x80000000, 0x3f800000, 0xbf800000, 0x3f000000, 0x40200000, 0xc0200000, 0x7f800000,
            0xff800000, 0x00000001, 0x7f7fffff, 0x42c80000, 0x3dcccccd, 0x41200000]


def gen_float(t, rng):
    bits = rng.choice(F64_BITS if t == 'f64' else F32_BITS)
    return float_val(t, bits)


def float_val(t, bits):
    return Val(t, f'{t}::from_bits({bits:#x})', f'(bits {t} {bits:#x})', bits)


# ---------------------------------------------------------------- closures

class Closure:
    def __init__(self, name, sig, nm_body, rs_body, params=('x', 'y', 'z')):
        self.name, self.sig, self.nm_body, self.rs_body = name, sig, nm_body, rs_body
        self.params = params


CLOSURES = {}   # canonical signature -> [Closure]


def closure(name, sig, nm_body, rs_body):
    """Registers a closure: `sig` like 'u64>u64' or 'fn(u64,u64)>u64'; params are x, y, z."""
    t = ty(sig)
    if t[0] != 'fn':
        t = ('fn', (t,), None)
    c = Closure(name, t, nm_body, rs_body)
    CLOSURES.setdefault(canon(t), []).append(c)
    return c


EXTRA_NM = []   # support definitions written out by hand (model language)
EXTRA_RS = []   # support functions written out by hand (Rust)


def support_nm():
    out = list(EXTRA_NM)
    seen = set()
    for lst in CLOSURES.values():
        for c in lst:
            if c.name in seen:
                continue
            seen.add(c.name)
            args, r = c.sig[1], c.sig[2]
            ps = ' '.join(f'({c.params[i]} {nm_ty(a)})' for i, a in enumerate(args)) if args else '(u unit)'
            dom = ' '.join(nm_ty(a) for a in args) if args else 'unit'
            out.append(f'(def t.{c.name} () (-> {dom} {nm_ty(r)})\n  (lam ({ps}) {c.nm_body}))')
    return '\n'.join(out) + '\n'


def support_rs():
    out = list(EXTRA_RS)
    seen = set()
    for lst in CLOSURES.values():
        for c in lst:
            if c.name in seen:
                continue
            seen.add(c.name)
            args, r = c.sig[1], c.sig[2]
            ps = ', '.join(f'{c.params[i]}: {rs_ty(a)}' for i, a in enumerate(args))
            out.append(f'#[allow(unused_variables, unused_mut)]\npub fn t_{c.name}({ps}) -> {rs_ty(r)} {{ {c.rs_body} }}')
    return '\n'.join(out) + '\n'


def pick_closure(t, rng):
    key = canon(t)
    lst = CLOSURES.get(key)
    if not lst:
        raise KeyError(f'no closure registered for {key}')
    c = rng.choice(lst)
    return Val(t, f't_{c.name}', f't.{c.name}', c.name)


# ---------------------------------------------------------------- specs

SPECS = []
RAW = []      # (key, model expression, Rust expression): cases written out by hand
MISSING = set()


def raw(key, nm, rs):
    RAW.append((key, nm.replace(chr(10) + '  ', ' ').replace(chr(10), ' '), rs))


class Spec:
    def __init__(self, path, sig, rs, nm=None, inst=None, n=18, small=(), key=None, pre=None):
        self.path, self.sig, self.rs, self.nm = path, sig, rs, nm
        self.inst, self.n, self.small = (inst if inst is not None else {}), n, small
        self.key = key or path
        self.pre = pre


def spec(path, sig, rs, nm=None, inst=None, n=18, small=(), key=None, pre=None):
    """`sig`: argument types as compact text (variables like T are instantiated from `inst`, a dict of lists of
    type texts); `rs`: the Rust expression with `$0..`; `nm`: the model expression (default: the item applied to
    the arguments); `small`: argument indices drawn small (indices, counts); `pre`: a filter on the argument values."""
    s = Spec(path, sig, rs, nm, inst, n, small, key, pre)
    SPECS.append(s)
    return s


def default_nm(t):
    if isinstance(t, str):
        if t in INTS: return f'0{t}'
        return {'bool': 'false', 'char': '(char 0)', 'str': '""', 'unit': '()', 'f64': '(bits f64 0x0)', 'f32': '(bits f32 0x0)'}[t]
    if t[0] == 'opt': return f'(the {nm_ty(t)} None)'
    if t[0] == 'vec': return f'(arr.empty {nm_ty(t[1])})'
    if t[0] == 'tup': return f'(T{len(t) - 1} ' + ' '.join(default_nm(x) for x in t[1:]) + ')'
    raise ValueError(t)


def default_rs(t):
    return f'<{rs_ty(t)} as Default>::default()'


def env_subst(template, env):
    def rep(m):
        kind, v = m.group(1), env[m.group(2)]
        return {'rs': rs_ty, 'nm': nm_ty, 'd': default_nm, 'rd': default_rs, 'n': canon}[kind](v)
    return re.sub(r'@(rs|nm|d|rd|n)\((\w+)\)', rep, template)


def fill(template, args):
    def rep(m):
        return args[int(m.group(1))]
    return re.sub(r'\$(\d+)', rep, template)


def instances(s):
    if isinstance(s.inst, list):
        for d in s.inst:
            yield {k: ty(v) if isinstance(v, str) else v for k, v in d.items()}
        return
    names = list(s.inst.keys())
    if not names:
        yield {}
        return
    for combo in itertools.product(*[s.inst[k] for k in names]):
        yield {k: ty(v) if isinstance(v, str) else v for k, v in zip(names, combo)}


def expand(specs, seed=20241206):
    cases = []   # (id, nm, rs)
    for s in specs:
        count = 0
        for env in instances(s):
            tag = ','.join(canon(v) for v in env.values())
            rng = random.Random(f'{seed}:{s.key}:{tag}')
            sig = [subst(ty(a), env) if isinstance(a, str) else a for a in s.sig]
            attempts = 0
            made = 0
            while made < s.n and attempts < s.n * 20:
                attempts += 1
                vals = []
                missing = False
                for i, a in enumerate(sig):
                    if not isinstance(a, str) and a[0] == 'fn':
                        if canon(a) not in CLOSURES:
                            MISSING.add((s.path, canon(a)))
                            missing = True
                            break
                        vals.append(pick_closure(a, rng))
                    else:
                        vals.append(gen(a, rng, small=(i in s.small)))
                if missing:
                    break
                if s.pre and not s.pre(*[v.py for v in vals]):
                    continue
                nm_args = [v.nm for v in vals]
                rs_args = [v.rs for v in vals]
                if s.nm:
                    nm = env_subst(fill(s.nm, nm_args), env)
                else:
                    nm = '(' + ' '.join([f'"{s.path}"'] + nm_args) + ')'
                rs = env_subst(fill(s.rs, rs_args), env)
                made += 1
                cases.append((f'{s.key}#{count}', nm, rs))
                count += 1
    return cases
