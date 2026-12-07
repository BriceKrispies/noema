"""The helper dictionaries `rust.std.h.dict.<Trait>.<method>@<type>`: each against the real trait method at that type."""
import random
from core import *

INTS = ['i8', 'i16', 'i32', 'i64', 'i128', 'u8', 'u16', 'u32', 'u64', 'u128']
D = 'rust.std.h.dict.'
PLAIN = '(arr.lit u8 192u8 0u8)'


def fmt_case(key, dict_name, v, rs_fmt):
    nm = (f'("std::fmt::format" ("std::fmt::Arguments::<\'a>::new" {PLAIN} (arr.lit Argument '
          f'("core::fmt::rt::Argument::<\'_>::new_display" {dict_name} {v.nm}))))')
    raw(key, nm, f'format!("{rs_fmt}", {v.rs})')


for t in INTS + ['bool', 'char', 'str']:
    for i in range(30):
        v = gen(ty(t), random.Random(f'dd:{t}:{i}'))
        fmt_case(f'{D}Display.fmt@{t}#{i}', 'dict.Display.' + t, v, '{}')
for t in INTS + ['bool', 'unit']:
    for i in range(30):
        v = gen(ty(t), random.Random(f'dg:{t}:{i}'))
        fmt_case(f'{D}Debug.fmt@{t}#{i}', 'dict.Debug.' + t, v, '{:?}')

# Debug of char and str: ASCII only (non-ASCII needs the Unicode tables)
ASCII = [chr(c) for c in range(128)]
for i in range(120):
    rng = random.Random(f'dgs:{i}')
    n = rng.choice([0, 1, 2, 5, 12])
    s = ''.join(rng.choice(ASCII + list('abc "\'\\n\t')) for _ in range(n))
    v = Val(ty('str'), f'String::from({esc_str(s)})', esc_str(s))
    fmt_case(f'{D}Debug.fmt@str#{i}', 'dict.Debug.str', v, '{:?}')
for i in range(60):
    rng = random.Random(f'dgc:{i}')
    c = rng.choice(ASCII)
    e = "'" + chr(92) + 'u{%x}' % ord(c) + "'"
    v = Val(ty('char'), e, f'(char {ord(c)})')
    fmt_case(f'{D}Debug.fmt@char#{i}', 'dict.Debug.char', v, '{:?}')

# Hash: the SipHash-1-3 value through hash_one
HASHES = {t: 'dict.Hash.' + t for t in INTS + ['bool', 'char', 'str']}
for t, d in HASHES.items():
    for i in range(20):
        rng = random.Random(f'dh:{t}:{i}')
        k0, k1 = rng.getrandbits(64), rng.getrandbits(64)
        v = gen(ty(t), rng)
        raw(f'{D}Hash.hash@{t}#{i}', f'("std::hash::BuildHasher::hash_one" {d} {k0}u64 {k1}u64 {v.nm})',
            '{ let rs: std::hash::RandomState = unsafe { std::mem::transmute::<(u64, u64), std::hash::RandomState>'
            f'(({k0}u64, {k1}u64)) }}; std::hash::BuildHasher::hash_one(&rs, &{v.rs}) }}')
