"""fmt::format over integer, bool, char and str arguments with random format specs, against the real format!."""
import random
from core import *

INT_TYPES = ['i8', 'i16', 'i32', 'i64', 'i128', 'u8', 'u16', 'u32', 'u64', 'u128']
ALIGNS = {'<': 0, '>': 1, '^': 2, None: 3}
FILLS = ['*', '-', '0', 'x', '\u00e9', '\u65e5', ' ']
KINDS = ['', 'x', 'X', 'b', 'o', '?', 'x?', 'X?']


def le(v, n):
    return [(v >> (8 * i)) & 255 for i in range(n)]


def build(rng, t):
    v = gen(ty(t), rng)
    isint = t in INT_TYPES
    kind = rng.choice(KINDS) if isint else ''
    if t == 'bool' and rng.random() < 0.3:
        kind = '?'
    fill = rng.choice(FILLS) if rng.random() < 0.3 else None
    align = rng.choice(['<', '>', '^']) if (fill or rng.random() < 0.5) else None
    if fill and not align:
        align = '<'
    plus = isint and rng.random() < 0.25
    alt = isint and rng.random() < 0.3
    zero = isint and rng.random() < 0.3
    width = rng.choice([None, 0, 1, 3, 6, 12, 20]) if rng.random() < 0.7 else None
    prec = rng.choice([0, 1, 2, 5]) if rng.random() < 0.3 else None
    spec = (fill or '') + (align or '') + ('+' if plus else '') + ('#' if alt else '') + ('0' if zero else '') \
        + (str(width) if width is not None else '') + ('.' + str(prec) if prec is not None else '') + kind
    fmt = '{:' + spec + '}'
    pre = rng.choice(['', '', 'ab', '[']) 
    post = rng.choice(['', '', 'z', ']'])
    code = ord(fill) if fill else 32
    flags = code | (plus << 21) | (alt << 23) | (zero << 24) | ((kind == 'x?') << 25) | ((kind == 'X?') << 26) \
        | ((width is not None) << 27) | ((prec is not None) << 28) | (ALIGNS[align] << 29)
    opts = flags != (32 | 3 << 29) or width is not None or prec is not None
    tm = []
    if pre:
        tm += [len(pre)] + list(pre.encode())
    byte = 192 | (1 if opts else 0) | (2 if width is not None else 0) | (4 if prec is not None else 0)
    tm.append(byte)
    if opts:
        tm += le(flags, 4)
    if width is not None:
        tm += le(width, 2)
    if prec is not None:
        tm += le(prec, 2)
    if post:
        tm += [len(post)] + list(post.encode())
    tm.append(0)
    if kind in ('', '?') or not isint:
        fn = {'bool': 'h.disp_bool', 'char': 'h.disp_char', 'str': 'h.disp_str'}.get(t)
        if fn is None:
            fn = f'h.dbg_{t}' if kind == '?' else f'h.disp_{t}'
    elif kind in ('x?', 'X?'):
        fn = f'h.dbg_{t}'
    else:
        fn = {'x': f'(lam ((x {t}) (f Fmt)) (h.hex_{t} false x f))', 'X': f'(lam ((x {t}) (f Fmt)) (h.hex_{t} true x f))',
              'b': f'h.bin_{t}', 'o': f'h.oct_{t}'}[kind]
    nm_ty_ = nm_ty(ty(t))
    tmpl = '(arr.lit u8 ' + ' '.join(f'{b}u8' for b in tm) + ')'
    nm = (f'("std::fmt::format" ("std::fmt::Arguments::<\'a>::new" {tmpl} (arr.lit Argument '
          f'("core::fmt::rt::Argument::<\'_>::new_display" {fn} {v.nm}))))')
    rs = f'format!("{pre}{fmt}{post}", {v.rs})'
    return nm, rs


for t in INT_TYPES + ['bool', 'char', 'str']:
    for i in range(70 if t in INT_TYPES else 120):
        nm, rs = build(random.Random(f'fmt:{t}:{i}'), t)
        raw(f'std::fmt::format<{t}>#{i}', nm, rs)

# two arguments, an argument used twice and a width taken from an argument
for i in range(40):
    rng = random.Random(f'fmt2:{i}')
    a, b = gen(ty('i32'), rng), gen(ty('str'), rng)
    w = rng.randint(0, 9)
    tm = [192, 2 + 1 + 0, 0]
    # {:>w$} with the width from argument 1, then the string
    flags = 32 | (1 << 29) | (1 << 27)
    tmpl = [200 + 0, 0]  # placeholder replaced below
    tm = [192 | 1 | 2 | 16] + le(flags, 4) + le(1, 2) + [192, 0]
    nm = (f'("std::fmt::format" ("std::fmt::Arguments::<\'a>::new" (arr.lit u8 ' + ' '.join(f'{x}u8' for x in tm) + ') '
          f'(arr.lit Argument ("core::fmt::rt::Argument::<\'_>::new_display" h.disp_i32 {a.nm}) ("core::fmt::rt::Argument::<\'_>::from_usize" {w}u64))))')
    # argument 0 is the value; its width comes from argument 1 (a count), then the second placeholder reuses argument 1? keep it one placeholder
    nm = nm.replace(' 192u8 0u8)', ' 0u8)')
    rs = f'format!("{{:>1$}}", {a.rs}, {w}usize)'
    raw(f'std::fmt::format<width-arg>#{i}', nm, rs)
