from core import *

U = ['u8', 'u16', 'u32', 'u64', 'u128', 'usize']
S = ['i8', 'i16', 'i32', 'i64', 'i128', 'isize']
for W in U + S:
    P = f'core::num::<impl {W}>::'
    for m in ['saturating_add', 'saturating_sub', 'saturating_mul', 'checked_add', 'checked_sub', 'checked_mul',
              'wrapping_add', 'wrapping_sub', 'wrapping_mul']:
        spec(P + m, [W, W], f'$0.{m}($1)', n=40)
    for m in ['checked_div', 'checked_rem']:
        spec(P + m, [W, W], f'$0.{m}($1)', n=40)
    spec(P + 'wrapping_neg', [W], '$0.wrapping_neg()', n=20)
    for m in ['wrapping_shl', 'wrapping_shr', 'checked_shl', 'checked_shr']:
        spec(P + m, [W, 'u32'], f'$0.{m}($1)', n=40)
    for m in ['count_ones', 'trailing_zeros', 'leading_zeros']:
        spec(P + m, [W], f'$0.{m}()', n=24)
    spec(f'std::cmp::impls::<impl std::cmp::Ord for {W}>::cmp', [W, W], '$0.cmp(&$1)', n=24)
    spec(f'std::cmp::impls::<impl std::cmp::PartialOrd for {W}>::partial_cmp', [W, W], '$0.partial_cmp(&$1)', n=24)
    spec(f'std::clone::impls::<impl std::clone::Clone for {W}>::clone', [W], '$0.clone()', n=8)
    spec(f'<{W} as std::default::Default>::default', [], f'<{W}>::default()', n=1)
    spec(P + 'MAX', [], f'{W}::MAX', n=1)
for W in U:
    spec(f'core::num::<impl {W}>::div_ceil', [W, W], '$0.div_ceil($1)', n=30, pre=lambda a, b: b != 0)
for W in S:
    P = f'core::num::<impl {W}>::'
    spec(P + 'MIN', [], f'{W}::MIN', n=1)
    spec(P + 'is_negative', [W], '$0.is_negative()', n=20)
    spec(P + 'saturating_neg', [W], '$0.saturating_neg()', n=20)
    spec(P + 'saturating_abs', [W], '$0.saturating_abs()', n=20)
