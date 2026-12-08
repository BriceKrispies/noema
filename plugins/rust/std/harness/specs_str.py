"""str and String methods against the real std.  Patterns (&str needle, char, char predicate) are built by hand."""
import random
from core import *

S = 'core::str::<impl str>::'
S2 = 'std::str::<impl str>::'
BYTES = [0x41, 0x7f, 0x80, 0xc2, 0xc3, 0xe0, 0xa0, 0xed, 0xf0, 0x90, 0xf4, 0x8f, 0xbf, 0xff, 0x00, 0xe2, 0x82, 0xac]


def pat_of(h, rng, no_str=False):
    """(model pattern, Rust pattern, a name for the kind)"""
    r = rng.random()
    hs = h.py
    if r < 0.4 and not no_str:
        if hs and rng.random() < 0.7:
            i = rng.randrange(len(hs))
            j = min(len(hs), i + rng.randint(0, 3))
            n = hs[i:j]
        else:
            n = rng.choice(['', 'a', 'ab', ' ', ',', 'é', '日', 'xyz', '\n', '  '])
        lit = lit_of(n)
        return f'(h.pat_str {lit[0]})', f'{lit[1]}.as_str()', 'str'
    if r < 0.75:
        c = rng.choice(hs) if hs and rng.random() < 0.8 else rng.choice('a,. é日\n')
        return f'(h.pat_char (char {ord(c)}))', "'" + esc_char(c) + "'", 'char'
    return '(h.pat_pred t.isup_char)', '(|x: char| x as u32 > 64)', 'pred'


def esc_char(c):
    return {"'": "\\'", '\\': '\\\\', '\n': '\\n', '\r': '\\r', '\t': '\\t', '\0': '\\0'}.get(c, c if 32 <= ord(c) < 127 or ord(c) > 160 else f'\\u{{{ord(c):x}}}')


def lit_of(s):
    return esc_str(s), f'String::from({esc_str(s)})'


def hay(rng):
    return gen(ty('str'), rng)


def add(key, n, build):
    for i in range(n):
        rng = random.Random(f'{key}:{i}')
        nm, rs = build(rng)
        raw(f'{key}#{i}', nm, rs)


class PatNm:
    """A pattern as the model takes it: the dictionary and the pattern value (`(h.pat_str lit)` split)."""
    def __init__(self, text):
        inner = text[1:-1]
        self.d, self.v = inner.split(' ', 1)


def with_pat(key, n, nm_f, rs_f, no_str=False):
    def build(rng):
        h = hay(rng)
        pn, pr, kind = pat_of(h, rng, no_str)
        return nm_f(h.nm, PatNm(pn)), rs_f(h.rs, pr)
    add(key, n, build)


for m, rs in [('starts_with', 'bool'), ('ends_with', 'bool'), ('contains', 'bool')]:
    with_pat(S + m, 40, lambda h, p, m=m: f'("{S}{m}" {p.d} {h} {p.v})', lambda h, p, m=m: f'{h}.{m}({p})')
with_pat(S + 'find', 40, lambda h, p: f'("{S}find" {p.d} {h} {p.v})', lambda h, p: f'{h}.find({p}).map(|i| i as u64)')
with_pat(S + 'rfind', 40, lambda h, p: f'("{S}rfind" {p.d} {h} {p.v})', lambda h, p: f'{h}.rfind({p}).map(|i| i as u64)')
with_pat(S + 'strip_prefix', 40, lambda h, p: f'("{S}strip_prefix" {p.d} {h} {p.v})', lambda h, p: f'{h}.strip_prefix({p}).map(|s| s.to_string())')
with_pat(S + 'strip_suffix', 40, lambda h, p: f'("{S}strip_suffix" {p.d} {h} {p.v})', lambda h, p: f'{h}.strip_suffix({p}).map(|s| s.to_string())')
with_pat(S + 'split_once', 40, lambda h, p: f'("{S}split_once" {p.d} {h} {p.v})', lambda h, p: f'{h}.split_once({p}).map(|(a, b)| (a.to_string(), b.to_string()))')
with_pat(S + 'rsplit_once', 40, lambda h, p: f'("{S}rsplit_once" {p.d} {h} {p.v})', lambda h, p: f'{h}.rsplit_once({p}).map(|(a, b)| (a.to_string(), b.to_string()))')
with_pat(S + 'split', 60, lambda h, p: f'(h.collect_vec ("{S}split" {p.d} {h} {p.v}))', lambda h, p: f'{h}.split({p}).map(|s| s.to_string()).collect::<Vec<_>>()')
with_pat(S + 'rsplit', 40, lambda h, p: f'(h.collect_vec ("{S}rsplit" {p.d} {h} {p.v}))', lambda h, p: f'{h}.rsplit({p}).map(|s| s.to_string()).collect::<Vec<_>>()')
with_pat(S + 'split_inclusive', 40, lambda h, p: f'(h.collect_vec ("{S}split_inclusive" {p.d} {h} {p.v}))', lambda h, p: f'{h}.split_inclusive({p}).map(|s| s.to_string()).collect::<Vec<_>>()')
with_pat(S + 'trim_start_matches', 30, lambda h, p: f'("{S}trim_start_matches" {p.d} {h} {p.v})', lambda h, p: f'{h}.trim_start_matches({p}).to_string()')
with_pat(S + 'trim_end_matches', 30, lambda h, p: f'("{S}trim_end_matches" {p.d} {h} {p.v})', lambda h, p: f'{h}.trim_end_matches({p}).to_string()')
with_pat(S + 'trim_matches', 30, lambda h, p: f'("{S}trim_matches" {p.d} {h} {p.v})', lambda h, p: f'{h}.trim_matches({p}).to_string()', no_str=True)


def replace_build(rng):
    h = hay(rng)
    pn, pr, kind = pat_of(h, rng)
    to = rng.choice(['', 'X', 'yy', 'é', '--'])
    tn, tr = lit_of(to)
    pn = PatNm(pn)
    return f'("{S2}replace" {pn.d} {h.nm} {pn.v} {tn})', f'{h.rs}.replace({pr}, {tr}.as_str())'


add(S2 + 'replace', 40, replace_build)


def replacen_build(rng):
    h = hay(rng)
    pn, pr, kind = pat_of(h, rng)
    to = rng.choice(['', 'X', 'yy'])
    n = rng.randint(0, 4)
    tn, tr = lit_of(to)
    pn = PatNm(pn)
    return f'("{S2}replacen" {pn.d} {h.nm} {pn.v} {tn} {n}u64)', f'{h.rs}.replacen({pr}, {tr}.as_str(), {n})'


add(S2 + 'replacen', 30, replacen_build)

# no pattern
for m in ['trim', 'trim_start', 'trim_end']:
    add(S + m, 40, lambda rng, m=m: ((lambda h: (f'("{S}{m}" {h.nm})', f'{h.rs}.{m}().to_string()'))(hay(rng))))
add(S + 'len', 20, lambda rng: ((lambda h: (f'("{S}len" {h.nm})', f'{h.rs}.len() as u64'))(hay(rng))))
add(S + 'is_empty', 10, lambda rng: ((lambda h: (f'("{S}is_empty" {h.nm})', f'{h.rs}.is_empty()'))(hay(rng))))
add(S + 'chars', 30, lambda rng: ((lambda h: (f'(h.collect_vec ("{S}chars" {h.nm}))', f'{h.rs}.chars().collect::<Vec<_>>()'))(hay(rng))))
add(S + 'char_indices', 30, lambda rng: ((lambda h: (f'(h.collect_vec ("{S}char_indices" {h.nm}))', f'{h.rs}.char_indices().map(|(i, c)| (i as u64, c)).collect::<Vec<_>>()'))(hay(rng))))
add(S + 'bytes', 20, lambda rng: ((lambda h: (f'(h.collect_vec ("{S}bytes" {h.nm}))', f'{h.rs}.bytes().collect::<Vec<_>>()'))(hay(rng))))
add(S + 'as_bytes', 20, lambda rng: ((lambda h: (f'("{S}as_bytes" {h.nm})', f'{h.rs}.as_bytes().to_vec()'))(hay(rng))))
add(S + 'lines', 40, lambda rng: ((lambda h: (f'(h.collect_vec ("{S}lines" {h.nm}))', f'{h.rs}.lines().map(|s| s.to_string()).collect::<Vec<_>>()'))(hay(rng))))
add(S + 'split_whitespace', 40, lambda rng: ((lambda h: (f'(h.collect_vec ("{S}split_whitespace" {h.nm}))', f'{h.rs}.split_whitespace().map(|s| s.to_string()).collect::<Vec<_>>()'))(hay(rng))))
add(S2 + 'to_ascii_lowercase', 30, lambda rng: ((lambda h: (f'("{S2}to_ascii_lowercase" {h.nm})', f'{h.rs}.to_ascii_lowercase()'))(hay(rng))))
add(S2 + 'to_ascii_uppercase', 30, lambda rng: ((lambda h: (f'("{S2}to_ascii_uppercase" {h.nm})', f'{h.rs}.to_ascii_uppercase()'))(hay(rng))))
add(S2 + 'repeat', 20, lambda rng: ((lambda h, n: (f'("{S2}repeat" {h.nm} {n}u64)', f'{h.rs}.repeat({n})'))(hay(rng), rng.randint(0, 4))))
add(S + 'is_char_boundary', 40, lambda rng: ((lambda h, n: (f'("{S}is_char_boundary" {h.nm} {n}u64)', f'{h.rs}.is_char_boundary({n})'))(hay(rng), rng.randint(0, 14))))
add(S + 'split_at', 40, lambda rng: ((lambda h, n: (f'("{S}split_at" {h.nm} {n}u64)', f'{{ let h = {h.rs}; let (a, b) = h.split_at({n}); (a.to_string(), b.to_string()) }}'))(hay(rng), rng.randint(0, 12))))


def get_build(rng):
    h = hay(rng)
    a, b = rng.randint(0, 8), rng.randint(0, 12)
    k = rng.randint(0, 2)
    if k == 0:
        return (f'("{S}get" dict.str_get_Range {h.nm} (RangeMk {a}u64 {b}u64))', f'{h.rs}.get({a}..{b}).map(|s| s.to_string())')
    if k == 1:
        return (f'("{S}get" dict.str_get_RangeFrom {h.nm} (RangeFromMk {a}u64))', f'{h.rs}.get({a}..).map(|s| s.to_string())')
    return (f'("{S}get" dict.str_get_RangeTo {h.nm} (RangeToMk {b}u64))', f'{h.rs}.get(..{b}).map(|s| s.to_string())')


add(S + 'get', 40, get_build)


def index_build(rng):
    h = hay(rng)
    a, b = rng.randint(0, 8), rng.randint(0, 12)
    I = '"core::str::traits::<impl std::ops::Index<I> for str>::index"'
    k = rng.randint(0, 2)
    if k == 0:
        return (f'({I} dict.str_index_Range {h.nm} (RangeMk {a}u64 {b}u64))', f'{h.rs}[{a}..{b}].to_string()')
    if k == 1:
        return (f'({I} dict.str_index_RangeFrom {h.nm} (RangeFromMk {a}u64))', f'{h.rs}[{a}..].to_string()')
    return (f'({I} dict.str_index_RangeTo {h.nm} (RangeToMk {b}u64))', f'{h.rs}[..{b}].to_string()')


add('core::str::traits::<impl std::ops::Index<I> for str>::index', 40, index_build)


def utf8_build(rng):
    n = rng.randint(0, 7)
    bs = [rng.choice(BYTES) if rng.random() < 0.6 else rng.randint(0, 127) for _ in range(n)]
    arr_nm = '(arr.lit u8 ' + ' '.join(f'{b}u8' for b in bs) + ')' if bs else '(arr.empty u8)'
    arr_rs = 'vec![' + ', '.join(f'{b}u8' for b in bs) + ']'
    return arr_nm, arr_rs


def from_utf8(rng):
    nm, rs = utf8_build(rng)
    return (f'(case ("std::str::from_utf8" {nm}) (Ok (s) (Ok s)) (Err (e) (Err (case e (Utf8ErrorMk (a b) (T2 a b))))))',
            f'std::str::from_utf8(&{rs}).map(|s| s.to_string()).map_err(|e| (e.valid_up_to() as u64, e.error_len().map(|n| n as u8)))')


add('std::str::from_utf8', 120, from_utf8)
add('std::string::String::from_utf8_lossy', 120, lambda rng: ((lambda p: (f'("std::string::String::from_utf8_lossy" {p[0]})', f'String::from_utf8_lossy(&{p[1]}).into_owned()'))(utf8_build(rng))))


def two(path, nm_f, rs_f, n=30):
    def build(rng):
        a, b = hay(rng), hay(rng)
        if rng.random() < 0.3:
            b = a
        return nm_f(a.nm, b.nm), rs_f(a.rs, b.rs)
    add(path, n, build)


two('<std::string::String as std::cmp::PartialEq>::eq', lambda a, b: f'("<std::string::String as std::cmp::PartialEq>::eq" {a} {b})', lambda a, b: f'{a} == {b}')
two('<std::string::String as std::cmp::Ord>::cmp', lambda a, b: f'("<std::string::String as std::cmp::Ord>::cmp" {a} {b})', lambda a, b: f'{a}.cmp(&{b})')
two('<std::string::String as std::cmp::PartialOrd>::partial_cmp', lambda a, b: f'("<std::string::String as std::cmp::PartialOrd>::partial_cmp" {a} {b})', lambda a, b: f'{a}.partial_cmp(&{b})')
two('std::string::String::push_str', lambda a, b: f'("std::string::String::push_str" {a} {b})', lambda a, b: f'{{ let mut s = {a}; s.push_str(&{b}); ((), s) }}')
two('<std::string::String as std::ops::Add<&str>>::add', lambda a, b: f'("<std::string::String as std::ops::Add<&str>>::add" {a} {b})', lambda a, b: f'{a} + &{b}')


def push_build(rng):
    h = hay(rng)
    c = rng.choice(['a', 'é', '日', '😀', ' ', '\n', 'Z'])
    return f'("std::string::String::push" {h.nm} (char {ord(c)}))', f'{{ let mut s = {h.rs}; s.push(\'{esc_char(c)}\'); ((), s) }}'


add('std::string::String::push', 30, push_build)
