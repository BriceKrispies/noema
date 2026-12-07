"""Chars, byte conversions, ranges, deques, ToString and the derived Debug builders against the real std."""
import random
from core import *

INTS = ['u8', 'u16', 'u32', 'u64', 'u128', 'i8', 'i16', 'i32', 'i64', 'i128']
for W in INTS:
    P = f'core::num::<impl {W}>::'
    spec(P + 'to_le_bytes', [W], '$0.to_le_bytes().to_vec()', n=24)
    spec(P + 'from_le_bytes', [], f'{W}::from_le_bytes(todo)') if False else None
    nb = {'8': 1, '16': 2, '32': 4, '64': 8, '128': 16}[W[1:]]
    for i in range(24):
        rng = random.Random(f'leb:{W}:{i}')
        bs = [rng.choice([0, 1, 127, 128, 255, rng.randint(0, 255)]) for _ in range(nb)]
        raw(P + f'from_le_bytes#{i}', f'("{P}from_le_bytes" (arr.lit u8 ' + ' '.join(f'{b}u8' for b in bs) + '))',
            f'{W}::from_le_bytes([' + ', '.join(f'{b}u8' for b in bs) + '])')
for W in ['u8', 'u16', 'u32', 'u64', 'u128', 'usize']:
    P = f'core::num::<impl {W}>::'
    spec(P + 'is_power_of_two', [W], '$0.is_power_of_two()', n=30)
    spec(P + 'checked_next_power_of_two', [W], '$0.checked_next_power_of_two()', n=30)
for W, U in [('i8', 'u8'), ('i16', 'u16'), ('i32', 'u32'), ('i64', 'u64'), ('i128', 'u128'), ('isize', 'usize')]:
    spec(f'core::num::<impl {W}>::unsigned_abs', [W], '$0.unsigned_abs()', n=24)
spec('core::num::<impl u128>::cast_signed', ['u128'], '$0.cast_signed()', n=20)
for m in ['is_ascii_digit', 'is_ascii_alphabetic', 'is_ascii_alphanumeric', 'to_ascii_lowercase', 'len_utf8', 'is_whitespace']:
    spec(f'std::char::methods::<impl char>::{m}', ['char'], f'$0.{m}()', n=40)
for m in ['is_ascii_digit', 'is_ascii_alphabetic', 'is_ascii_alphanumeric', 'is_ascii_lowercase']:
    spec(f'core::num::<impl u8>::{m}', ['u8'], f'$0.{m}()', n=40)
for i in range(60):
    rng = random.Random(f'todigit:{i}')
    c = gen(ty('char'), rng)
    r = rng.choice([2, 8, 10, 16, 36])
    raw(f'std::char::methods::<impl char>::to_digit#{i}', f'("std::char::methods::<impl char>::to_digit" {c.nm} {r}u32)', f'{c.rs}.to_digit({r})')
for i in range(60):
    rng = random.Random(f'ws:{i}')
    n = rng.choice([9, 10, 13, 32, 0x85, 0xa0, 0x1680, 0x2000, 0x200a, 0x200b, 0x2028, 0x202f, 0x205f, 0x3000, 0x3001, 65, 0x180e])
    raw(f'std::char::methods::<impl char>::is_whitespace#c{i}', f'("std::char::methods::<impl char>::is_whitespace" (char {n}))', f"'\\u{{{n:x}}}'.is_whitespace()")
spec('core::f64::<impl f64>::to_bits', ['f64'], '$0.to_bits()', n=40)
spec('core::f64::<impl f64>::is_finite', ['f64'], '$0.is_finite()', n=40)
spec('core::f32::<impl f32>::to_bits', ['f32'], '$0.to_bits()', n=40)
spec('core::f64::<impl f64>::from_bits', ['u64'], 'f64::from_bits($0)', n=40)
spec('core::slice::<impl [T]>::rotate_left', ['[T]', 'u64'], '{ let mut v = $0; v.rotate_left($1 as usize); ((), v) }', inst={'T': ['u64', 'str']}, small=(1,), n=30, pre=lambda a, m: True)
spec('std::collections::VecDeque::<T, A>::pop_front', ['[T]'], '{ let mut d: std::collections::VecDeque<_> = $0.into(); let r = d.pop_front(); (r, d.into_iter().collect::<Vec<_>>()) }', inst={'T': ['u64', 'str']}, n=20)
spec('std::collections::VecDeque::<T, A>::push_back', ['[T]', 'T'], '{ let mut d: std::collections::VecDeque<_> = $0.into(); d.push_back($1); ((), d.into_iter().collect::<Vec<_>>()) }', inst={'T': ['u64', 'str']}, n=20)

# ToString and derived Debug
def dbg_case(i, rng):
    kinds = [('i32', 'h.dbg_i32'), ('u64', 'h.dbg_u64'), ('bool', 'h.disp_bool'), ('u8', 'h.dbg_u8')]
    k = rng.randint(1, 5)
    fields = [rng.choice(kinds) for _ in range(k)]
    vals = [gen(ty(t), rng) for t, _ in fields]
    alt = rng.random() < 0.4
    tuple_struct = rng.random() < 0.4 and k <= 3
    nmf = rng.choice(['S', 'Point'])
    names = [f'f{j}' for j in range(k)]
    rt = {'i32': 'i32', 'u64': 'u64', 'bool': 'bool', 'u8': 'u8'}
    if tuple_struct:
        decl = f'struct {nmf}(' + ', '.join(rt[t] for t, _ in fields) + ');'
        ctor = f'{nmf}(' + ', '.join(v.rs for v in vals) + ')'
    else:
        decl = f'struct {nmf} {{ ' + ', '.join(f'{n}: {rt[t]}' for n, (t, _) in zip(names, fields)) + ' }'
        ctor = f'{nmf} {{ ' + ', '.join(f'{n}: {v.rs}' for n, v in zip(names, vals)) + ' }'
    rs = '{ #[derive(Debug)] ' + decl + ' format!("' + ('{:#?}' if alt else '{:?}') + f'", {ctor}) }}'
    flags = (32 | (3 << 29)) | ((1 << 23) if alt else 0)
    tm = [193] + [flags & 255, (flags >> 8) & 255, (flags >> 16) & 255, (flags >> 24) & 255] + [0]
    tmpl = '(arr.lit u8 ' + ' '.join(f'{b}u8' for b in tm) + ')'
    def d(fn, v): return f'(lam ((f Fmt)) ({fn} {v.nm} f))'
    thunks = [d(fn, v) for (t, fn), v in zip(fields, vals)]
    if tuple_struct:
        call = f'("std::fmt::Formatter::<\'a>::debug_tuple_field{k}_finish" f "{nmf}" ' + ' '.join(thunks) + ')'
    else:
        call = f'("std::fmt::Formatter::<\'a>::debug_struct_field{k}_finish" f "{nmf}" ' + ' '.join(f'"{n}" {t}' for n, t in zip(names, thunks)) + ')'
    arg = f'(arr.lit Argument ("core::fmt::rt::Argument::<\'_>::new_debug" (lam ((u unit) (f Fmt)) {call}) ()))'
    nm = f'("std::fmt::format" ("std::fmt::Arguments::<\'a>::new" {tmpl} {arg}))'
    raw(f'std::fmt::Formatter::<\'a>::debug_struct_field_finish#{i}', nm, rs)


for i in range(60):
    dbg_case(i, random.Random(f'dbg:{i}'))
for t in ['i32', 'u64', 'bool', 'char', 'str', 'u8']:
    for i in range(10):
        v = gen(ty(t), random.Random(f'ts:{t}:{i}'))
        fn = {'bool': 'h.disp_bool', 'char': 'h.disp_char', 'str': 'h.disp_str'}.get(t, f'h.disp_{t}')
        raw(f'<T as std::string::ToString>::to_string<{t}>#{i}', f'("<T as std::string::ToString>::to_string" {fn} {v.nm})', f'{v.rs}.to_string()')
