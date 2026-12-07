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

# ---- dictionaries at generic std types (models/93_collect.nm) ----
GD = 'rust.std.h.dict.'
G = {'Vec': 'dict.Default.Vec', 'Option': 'dict.Default.Option', 'String': 'dict.Default.String'}
raw(GD + 'Default.default@Vec', '(the (array u64) dict.Default.Vec)', 'Vec::<u64>::default()')
raw(GD + 'Default.default@VecDeque', '(the (array u64) dict.Default.VecDeque)', 'std::collections::VecDeque::<u64>::default().into_iter().collect::<Vec<u64>>()')
raw(GD + 'Default.default@Option', '(the (Option u64) dict.Default.Option)', 'Option::<u64>::default()')
raw(GD + 'Default.default@String', 'dict.Default.String', 'String::default()')
raw(GD + 'Default.default@BTreeMap', '(h.collect_vec ("std::collections::BTreeMap::<K, V, A>::iter" (the (BMap u64 u8) dict.Default.BTreeMap)))',
    'std::collections::BTreeMap::<u64, u8>::default().iter().map(|(k, v)| (*k, *v)).collect::<Vec<(u64, u8)>>()')
raw(GD + 'Default.default@BTreeSet', '(h.collect_vec ("std::collections::BTreeSet::<T, A>::iter" (the (BMap u64 unit) dict.Default.BTreeSet)))',
    'std::collections::BTreeSet::<u64>::default().iter().copied().collect::<Vec<u64>>()')
raw(GD + 'Default.default@Tuple2', '(dict.Default.Tuple2 0u64 false)', '(u64::default(), bool::default())')
raw(GD + 'Default.default@Box', '(dict.Default.Box 0u64)', '*Box::<u64>::default()')
for i in range(40):
    rng = random.Random(f'gd:{i}')
    xs = [rng.randint(0, 50) for _ in range(rng.randint(0, 8))]
    lit = '(arr.lit u64 ' + ' '.join(f'{x}u64' for x in xs) + ')' if xs else '(arr.empty u64)'
    rv = 'vec![' + ', '.join(f'{x}u64' for x in xs) + ']' if xs else 'Vec::<u64>::new()'
    C = '"std::iter::Iterator::collect"'
    raw(GD + f'FromIterator.from_iter@Vec#{i}', f'({C} dict.FromIterator.Vec (h.from_vec {lit}))', f'{rv}.into_iter().collect::<Vec<u64>>()')
    raw(GD + f'FromIterator.from_iter@VecDeque#{i}', f'({C} dict.FromIterator.VecDeque (h.from_vec {lit}))',
        f'{rv}.into_iter().collect::<std::collections::VecDeque<u64>>().into_iter().collect::<Vec<u64>>()')
    s = ''.join(rng.choice(ASCII[32:127] + ['\u00e9', '\u65e5']) for _ in range(rng.randint(0, 8)))
    raw(GD + f'FromIterator.from_iter@String#{i}', f'({C} dict.FromIterator.String (h.chars {esc_str(s)} 0 (str.blen {esc_str(s)})))',
        f'{esc_str(s)}.chars().collect::<String>()')
    ws = [''.join(rng.choice('abc\u00e9') for _ in range(rng.randint(0, 3))) for _ in range(rng.randint(0, 5))]
    wl = '(arr.lit str ' + ' '.join(esc_str(w) for w in ws) + ')' if ws else '(arr.empty str)'
    wr = 'vec![' + ', '.join(esc_str(w) for w in ws) + ']' if ws else 'Vec::<&str>::new()'
    raw(GD + f'FromIterator.from_iter@String<str>#{i}', f'({C} dict.FromIterator.String_str (h.from_vec {wl}))', f'{wr}.into_iter().collect::<String>()')
    os_ = [None if rng.random() < 0.12 else rng.randint(0, 9) for _ in range(rng.randint(0, 6))]
    ol = '(arr.lit (Option u64) ' + ' '.join('(None)' if o is None else f'(Some {o}u64)' for o in os_) + ')' if os_ else '(arr.empty (Option u64))'
    orr = 'vec![' + ', '.join('None' if o is None else f'Some({o}u64)' for o in os_) + ']' if os_ else 'Vec::<Option<u64>>::new()'
    raw(GD + f'FromIterator.from_iter@Option#{i}', f'({C} (dict.FromIterator.Option dict.FromIterator.Vec) (h.from_vec {ol}))',
        f'{orr}.into_iter().collect::<Option<Vec<u64>>>()')
    rs_ = [rng.choice([('E', rng.randint(0, 9)), ('O', rng.randint(0, 9)), ('O', rng.randint(0, 9)), ('O', rng.randint(0, 9))]) for _ in range(rng.randint(0, 6))]
    rl = '(arr.lit (Result u64 u64) ' + ' '.join(f'(Err {v}u64)' if k == 'E' else f'(Ok {v}u64)' for k, v in rs_) + ')' if rs_ else '(arr.empty (Result u64 u64))'
    rr = 'vec![' + ', '.join(f'Err({v}u64)' if k == 'E' else f'Ok({v}u64)' for k, v in rs_) + ']' if rs_ else 'Vec::<Result<u64, u64>>::new()'
    raw(GD + f'FromIterator.from_iter@Result#{i}', f'({C} (dict.FromIterator.Result dict.FromIterator.Vec) (h.from_vec {rl}))',
        f'{rr}.into_iter().collect::<Result<Vec<u64>, u64>>()')
    ps = [(rng.randint(0, 12), rng.randint(0, 200)) for _ in range(rng.randint(0, 10))]
    pl = '(arr.lit (Tuple2 u64 u8) ' + ' '.join(f'(T2 {k}u64 {v}u8)' for k, v in ps) + ')' if ps else '(arr.empty (Tuple2 u64 u8))'
    pr = 'vec![' + ', '.join(f'({k}u64, {v}u8)' for k, v in ps) + ']' if ps else 'Vec::<(u64, u8)>::new()'
    raw(GD + f'FromIterator.from_iter@BTreeMap#{i}',
        f'(h.collect_vec ("std::collections::BTreeMap::<K, V, A>::iter" ({C} (dict.FromIterator.BTreeMap t.cmp_u64) (h.from_vec {pl}))))',
        f'{pr}.into_iter().collect::<std::collections::BTreeMap<u64, u8>>().iter().map(|(k, v)| (*k, *v)).collect::<Vec<(u64, u8)>>()')
    raw(GD + f'FromIterator.from_iter@BTreeSet#{i}',
        f'(h.collect_vec ("std::collections::BTreeSet::<T, A>::iter" ({C} (dict.FromIterator.BTreeSet t.cmp_u64) (h.from_vec {lit}))))',
        f'{rv}.into_iter().collect::<std::collections::BTreeSet<u64>>().iter().copied().collect::<Vec<u64>>()')
    raw(GD + f'From.from@Option#{i}', f'("std::convert::From::from" dict.From.Option {xs[0] if xs else 1}u64)', f'Option::from({xs[0] if xs else 1}u64)')
    raw(GD + f'From.from@Vec#{i}', f'("std::convert::From::from" dict.From.Vec {lit})', f'Vec::from({rv}.as_slice().to_vec())')
    raw(GD + f'From.from@String<char>#{i}', f'("std::convert::From::from" dict.From.String_char (char {ord(s[0]) if s else 97}))', f'String::from({repr(s[0]) if False else "char::from_u32(" + str(ord(s[0]) if s else 97) + ").unwrap()"})')
raw(GD + 'FromIterator.from_iter@unit', '(("std::iter::Iterator::collect" dict.FromIterator.unit (h.from_vec (arr.lit unit () () ()))))', 'vec![(), (), ()].into_iter().collect::<()>()')
