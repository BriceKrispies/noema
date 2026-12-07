"""The remaining called items: byte conversions, operators on references, from_str_radix, ranges, match_indices ..."""
import random
from core import *

for W in ['u8', 'u16', 'u32', 'u64', 'u128', 'i8', 'i16', 'i32', 'i64', 'i128']:
    P = f'core::num::<impl {W}>::'
    spec(P + 'to_be_bytes', [W], '$0.to_be_bytes().to_vec()', n=20)
    nb = {'8': 1, '16': 2, '32': 4, '64': 8, '128': 16}[W[1:]]
    for i in range(20):
        rng = random.Random(f'beb:{W}:{i}')
        bs = [rng.choice([0, 1, 127, 128, 255, rng.randint(0, 255)]) for _ in range(nb)]
        raw(P + f'from_be_bytes#{i}', f'("{P}from_be_bytes" (arr.lit u8 ' + ' '.join(f'{b}u8' for b in bs) + '))',
            f'{W}::from_be_bytes([' + ', '.join(f'{b}u8' for b in bs) + '])')
spec('core::num::<impl u64>::wrapping_add_signed', ['u64', 'i64'], '$0.wrapping_add_signed($1)', n=40)
spec('core::num::<impl i128>::cast_unsigned', ['i128'], '$0.cast_unsigned()', n=24)
spec('core::num::<impl u32>::ilog10', ['u32'], '$0.ilog10()', n=40, pre=lambda a: a != 0)
spec('core::num::<impl u128>::isqrt', ['u128'], '$0.isqrt()', n=60)
spec('core::num::<impl u8>::is_ascii_graphic', ['u8'], '$0.is_ascii_graphic()', n=40)
spec('std::char::methods::<impl char>::len_utf16', ['char'], '$0.len_utf16() as u64', n=40)
spec('<&u64 as std::ops::BitAnd<u64>>::bitand', ['u64', 'u64'], '&$0 & $1', n=20)
spec('<&usize as std::ops::Sub<usize>>::sub', ['usize', 'usize'], '(&$0).wrapping_sub($1)', n=20)
spec('<&usize as std::ops::Add<usize>>::add', ['usize', 'usize'], '(&$0).wrapping_add($1)', n=20)
spec('<&u64 as std::ops::Add<u64>>::add', ['u64', 'u64'], '(&$0).wrapping_add($1)', n=20)
spec('<u64 as std::ops::Add<&u64>>::add', ['u64', 'u64'], '$0.wrapping_add($1)', n=20)
for i in range(30):
    rng = random.Random(f'shr:{i}')
    a, n = rng.getrandbits(64), rng.randint(0, 63)
    raw(f'<&u64 as std::ops::Shr<usize>>::shr#{i}', f'("<&u64 as std::ops::Shr<usize>>::shr" {a}u64 {n}u64)', f'(&{a}u64) >> {n}usize')
    b, m = rng.getrandbits(8), rng.randint(0, 7)
    raw(f'<u8 as std::ops::Shr<&usize>>::shr#{i}', f'("<u8 as std::ops::Shr<&usize>>::shr" {b}u8 {m}u64)', f'{b}u8 >> &{m}usize')
    c, k = rng.getrandbits(128), rng.randint(0, 127)
    raw(f'<u128 as std::ops::Shr<&u32>>::shr#{i}', f'("<u128 as std::ops::Shr<&u32>>::shr" {c}u128 {k}u32)', f'{c}u128 >> &{k}u32')

# from_str_radix
ERR = '(case e (ParseIntErrEmpty "Empty") (ParseIntErrInvalidDigit "InvalidDigit") (ParseIntErrPosOverflow "PosOverflow") (ParseIntErrNegOverflow "NegOverflow") (ParseIntErrZero "Zero"))'
for W, bits in [('u64', 64), ('u128', 128)]:
    P = f'core::num::<impl {W}>::from_str_radix'
    for i in range(80):
        rng = random.Random(f'fsr:{W}:{i}')
        radix = rng.choice([2, 8, 10, 16, 36, 10, 10])
        n = rng.choice([0, 1, 255, rng.getrandbits(bits), rng.getrandbits(bits) * 3, 2 ** bits - 1, 2 ** bits])
        digs = '0123456789abcdefghijklmnopqrstuvwxyz'
        def conv(n, r):
            s = ''
            while True:
                s = digs[n % r] + s
                n //= r
                if n == 0: return s
        s = conv(n, radix)
        if rng.random() < 0.3: s = s.upper()
        s = rng.choice(['', '', '+', '-', '', '']) + s
        if rng.random() < 0.2: s = s + rng.choice(['z', ' ', '!', '_', 'é'])
        if rng.random() < 0.1: s = ''
        esc = esc_str(s)
        raw(P + f'#{i}', f'(case ("{P}" {esc} {radix}u32) (Ok (x) (Ok x)) (Err (e) (Err {ERR})))',
            f'{W}::from_str_radix({esc}, {radix}).map_err(|e| format!("{{:?}}", e.kind()))')

# ranges with a Step dictionary
RN = 'std::iter::range::<impl std::iter::Iterator for std::ops::Range<A>>::next'
RF = 'std::iter::range::<impl std::iter::Iterator for std::ops::RangeInclusive<A>>::fold'
RT = 'std::iter::range::<impl std::iter::Iterator for std::ops::RangeInclusive<A>>::try_fold'
for i in range(40):
    rng = random.Random(f'rng:{i}')
    a, b = rng.randint(0, 9), rng.randint(0, 12)
    raw(RN + f'#{i}', f'(case ("{RN}" t.lt_u64 t.inc_u64 (RangeMk {a}u64 {b}u64)) (T2 (o r) (T2 o (case r (RangeMk (x y) (T2 x y))))))',
        f'{{ let mut r = {a}u64..{b}u64; let v = r.next(); (v, (r.start, r.end)) }}')
    init = rng.randint(0, 30)
    raw(RF + f'#{i}', f'("{RF}" t.lt_u64 t.inc_u64 (RangeInclusiveMk {a}u64 {b}u64 false) {init}u64 t.add_u64)',
        f'({a}u64..={b}u64).fold({init}u64, |x, y| x.wrapping_add(y))')
    lim = rng.randint(5, 60)
    raw(RT + f'#{i}', f'(case ("{RT}" h.try_option t.lt_u64 t.inc_u64 (RangeInclusiveMk {a}u64 {b}u64 false) {init}u64 (lam ((x u64) (y u64)) (if (> (+ x y) {lim}u64) (None) (Some (+ x y))))) (T2 (o r) (T2 o (case r (RangeInclusiveMk (x y ex) (T3 x y (or ex (< y x))))))))',
        f'{{ let mut r = {a}u64..={b}u64; let v = r.try_fold({init}u64, |x, y| {{ let s = x + y; if s > {lim} {{ None }} else {{ Some(s) }} }}); (v, (*r.start(), *r.end(), r.is_empty())) }}')

# a range as an Iter (the conversion for Iterator methods at Range types)
for i in range(40):
    rng = random.Random(f'rit:{i}')
    a, b = rng.randint(0, 9), rng.randint(0, 12)
    lim = rng.randint(5, 40)
    for nmx, rsx, ra, na in (('Range', 'a..b', 'h.range_iter', f'(RangeMk {a}u64 {b}u64)'), ('RangeInclusive', 'a..=b', 'h.range_inclusive_iter', f'(RangeInclusiveMk {a}u64 {b}u64 false)')):
        rs_r = rsx.replace('a', f'{a}u64').replace('b', f'{b}u64')
        it = f'({ra} t.lt_u64 t.inc_u64 {na})'
        K = f'rust.std.h.{ra[2:]}#{nmx}'
        raw(f'{K}:collect#{i}', f'(h.collect_vec {it})', f'({rs_r}).collect::<Vec<u64>>()')
        raw(f'{K}:rev#{i}', f'(h.collect_vec (h.rev {it}))', f'({rs_r}).rev().collect::<Vec<u64>>()')
        raw(f'{K}:filter#{i}', f'(h.collect_vec (h.filter {it} (lam ((x u64)) (> x 4u64))))', f'({rs_r}).filter(|x| *x > 4).collect::<Vec<u64>>()')
        raw(f'{K}:try_fold#{i}', f'(case ("std::iter::Iterator::try_fold" h.try_option {it} 0u64 (lam ((x u64) (y u64)) (if (> (+ x y) {lim}u64) (None) (Some (+ x y))))) (T2 (r i) r))',
            f'({rs_r}).try_fold(0u64, |x, y| {{ let s = x + y; if s > {lim} {{ None }} else {{ Some(s) }} }})')

# slices
spec('core::slice::<impl [T]>::chunk_by', ['[T]', 'fn(T,T)>bool'], '$0.chunk_by(|a, b| $1(a.clone(), b.clone())).map(|c| c.to_vec()).collect::<Vec<_>>()',
     nm='(h.collect_vec ("core::slice::<impl [T]>::chunk_by" $0 $1))', inst=[{'T': 'u64'}, {'T': 'i32'}, {'T': 'str'}], n=30)
spec('core::slice::<impl [T]>::chunks_exact', ['[T]', 'u64'], '$0.chunks_exact($1 as usize).map(|c| c.to_vec()).collect::<Vec<_>>()',
     nm='(h.collect_vec ("core::slice::<impl [T]>::chunks_exact" $0 $1))', inst={'T': ['u64', 'str']}, small=(1,), n=30, pre=lambda a, n: n != 0)
for i in range(40):
    rng = random.Random(f'spl:{i}')
    v = [rng.randint(0, 9) for _ in range(rng.randint(0, 8))]
    a = rng.randint(0, len(v)); b = rng.randint(a, len(v))
    r = [rng.randint(10, 19) for _ in range(rng.randint(0, 4))]
    lit = lambda xs: '(arr.lit u64 ' + ' '.join(f'{x}u64' for x in xs) + ')' if xs else '(arr.empty u64)'
    rv = lambda xs: 'vec![' + ', '.join(f'{x}u64' for x in xs) + ']' if xs else 'Vec::<u64>::new()'
    raw(f'std::vec::Vec::<T, A>::splice#{i}', f'(case ("std::vec::Vec::<T, A>::splice" h.from_vec {lit(v)} (RangeMk {a}u64 {b}u64) {lit(r)}) (T2 (it w) (T2 (h.collect_vec it) w)))',
        f'{{ let mut v = {rv(v)}; let removed: Vec<u64> = v.splice({a}..{b}, {rv(r)}).collect(); (removed, v) }}')
for i in range(40):
    rng = random.Random(f'rr:{i}')
    s = rng.choice(['hello', 'h\u00e9llo w\u00f6rld', '', 'a\u65e5b', 'abc'])
    bounds = [k for k in range(len(s.encode()) + 1) if len(s.encode()[:k].decode('utf-8', 'ignore').encode()) == k]
    a = rng.choice(bounds); b = rng.choice([x for x in bounds if x >= a])
    w = rng.choice(['', 'X', '\u00e9\u00e9'])
    raw(f'std::string::String::replace_range#{i}', f'("std::string::String::replace_range" {esc_str(s)} (RangeMk {a}u64 {b}u64) {esc_str(w)})',
        f'{{ let mut s = String::from({esc_str(s)}); s.replace_range({a}..{b}, {esc_str(w)}); ((), s) }}')
for i in range(60):
    rng = random.Random(f'mi:{i}')
    h = rng.choice(['abcabc', 'aaaa', 'h\u00e9llo h\u00e9llo', '', 'xyz', 'ab,ab,,'])
    if rng.random() < 0.6:
        lit = esc_str(rng.choice(['a', 'ab', '', chr(233), ',']))
        p, pr = ('h.pat_str', lit), lit
    else:
        c = rng.choice('abz,')
        p, pr = ('h.pat_char', f'(char {ord(c)})'), f"'{c}'"
    raw(f'core::str::<impl str>::match_indices#{i}', f'(h.collect_vec ("core::str::<impl str>::match_indices" {p[0]} {esc_str(h)} {p[1] if p[0] != "h.pat_str" else lit}))',
        f'{esc_str(h)}.match_indices({pr if pr.startswith(chr(39)) else pr}).map(|(i, m)| (i as u64, m.to_string())).collect::<Vec<_>>()')

# ranges of ordered maps
def bmap(kvs):
    return '(the (BMap u64 u64) ("<std::collections::BTreeMap<K, V> as std::convert::From<[(K, V); N]>>::from" t.cmp_u64 (arr.lit (Tuple2 u64 u64) ' + ' '.join(f'(T2 {k}u64 {v}u64)' for k, v in kvs) + ')))' if kvs else '(the (BMap u64 u64) ("std::collections::BTreeMap::<K, V>::new"))'
for i in range(40):
    rng = random.Random(f'bmr:{i}')
    ks = sorted(set(rng.randint(0, 15) for _ in range(rng.randint(0, 9))))
    kvs = [(k, k * 3) for k in ks]
    a = rng.randint(0, 15); b = rng.randint(a, 16)
    incl = rng.random() < 0.5
    rsb = f'{a}u64..={b}u64' if incl else f'{a}u64..{b}u64'
    bd = f'(lam ((r (RangeInclusive u64))) (case r (RangeInclusiveMk (x y e) (T2 (Included x) (Included y)))))' if incl else f'(lam ((r (Range u64))) (case r (RangeMk (x y) (T2 (Included x) (Excluded y)))))'
    rv = f'(RangeInclusiveMk {a}u64 {b}u64 false)' if incl else f'(RangeMk {a}u64 {b}u64)'
    if (not incl) and a > b:
        continue
    src = '[' + ', '.join(f'({k}u64, {k*3}u64)' for k in ks) + ']' if ks else 'Vec::<(u64, u64)>::new()'
    raw(f'std::collections::BTreeMap::<K, V, A>::range#{i}', f'(h.collect_vec ("std::collections::BTreeMap::<K, V, A>::range" t.cmp_u64 {bd} {bmap(kvs)} {rv}))',
        f'{{ let m: std::collections::BTreeMap<u64, u64> = {src}.into_iter().collect(); m.range({rsb}).map(|(k, v)| (*k, *v)).collect::<Vec<_>>() }}')
    ssrc = '[' + ', '.join(f'{k}u64' for k in ks) + ']' if ks else 'Vec::<u64>::new()'
    sarr = '(arr.lit u64 ' + ' '.join(f'{k}u64' for k in ks) + ')' if ks else '(arr.empty u64)'
    raw(f'std::collections::BTreeSet::<T, A>::range#{i}', f'(h.collect_vec ("std::collections::BTreeSet::<T, A>::range" t.cmp_u64 {bd} ("<std::collections::BTreeSet<T> as std::convert::From<[T; N]>>::from" t.cmp_u64 {sarr}) {rv}))',
        f'{{ let m: std::collections::BTreeSet<u64> = {ssrc}.into_iter().collect(); m.range({rsb}).cloned().collect::<Vec<_>>() }}')
# arrays: Ord, PartialOrd
spec('std::array::<impl std::cmp::Ord for [T; N]>::cmp', ['[T]', '[T]'], '$0.cmp(&$1)', nm='("std::array::<impl std::cmp::Ord for [T; N]>::cmp" t.cmp_@n(T) $0 $1)', inst={'T': ['u64', 'str']}, n=20)
spec('std::array::<impl std::cmp::PartialOrd for [T; N]>::lt', ['[T]', '[T]'], '$0 < $1', nm='("std::array::<impl std::cmp::PartialOrd for [T; N]>::lt" (lam ((a @nm(T)) (b @nm(T))) (Some (t.cmp_@n(T) a b))) $0 $1)', inst={'T': ['u64', 'str']}, n=20)
spec('std::cmp::max_by_key', ['T', 'T', 'fn(T)>u64'], 'std::cmp::max_by_key($0, $1, |x| $2(x.clone()))', nm='("std::cmp::max_by_key" t.cmp_u64 $2 $0 $1)', inst=[{'T': 'u64'}, {'T': 'u8'}], n=24)
spec('std::clone::Clone::clone_from', ['T', 'T'], '{ let mut a = $0; a.clone_from(&$1); ((), a) }', nm='("std::clone::Clone::clone_from" t.idn_@n(T) $0 $1)', inst={'T': ['u64', 'str']}, n=8)
spec('std::iter::Iterator::peekable', ['[T]'], '$0.iter().cloned().peekable().collect::<Vec<_>>()', nm='(h.collect_vec ("std::iter::Iterator::peekable" ("core::slice::<impl [T]>::iter" $0)))', inst={'T': ['u64', 'str']}, n=8)
