"""Numeric conversions, comparison and clone traits, Box/Rc/Arc against the real std."""
import re, os
from core import *

here = os.path.dirname(os.path.abspath(__file__))
for l in open(os.path.join(here, '..', 'models', '35_conv.nm'), encoding='utf-8'):
    m = re.match(r'\(def "(.*?<impl std::convert::(From|TryFrom)<(\w+)> for (\w+)>::(?:try_)?from)"', l)
    if not m:
        continue
    path, kind, a, b = m.groups()
    if kind == 'From':
        spec(path, [a], f'{b}::from($0)', n=30)
    else:
        spec(path, [a], f'<{b} as std::convert::TryFrom<{a}>>::try_from($0).map_err(|_| ())',
             nm=f'(case ("{path}" $0) (Ok (x) (Ok x)) (Err (e) (Err ())))', n=40)

INTS = ['u8', 'u16', 'u32', 'u64', 'u128', 'usize', 'i8', 'i16', 'i32', 'i64', 'i128', 'isize']
for W in INTS:
    spec(f'std::cmp::impls::<impl std::cmp::Ord for {W}>::clamp', [W, W, W], '{ let (lo, hi) = if $1 <= $2 { ($1, $2) } else { ($2, $1) }; $0.clamp(lo, hi) }',
         nm=f'("std::cmp::impls::<impl std::cmp::Ord for {W}>::clamp" $0 (if (<= $1 $2) $1 $2) (if (<= $1 $2) $2 $1))', n=24)
    for m, op in [('lt', '<'), ('le', '<='), ('gt', '>'), ('ge', '>=')]:
        spec(f'std::cmp::impls::<impl std::cmp::PartialOrd for {W}>::{m}', [W, W], f'$0 {op} $1', n=20)
    for m, op in [('eq', '=='), ('ne', '!=')]:
        spec(f'std::cmp::impls::<impl std::cmp::PartialEq for {W}>::{m}', [W, W], f'$0 {op} $1', n=20)
spec('std::cmp::impls::<impl std::cmp::PartialOrd for f64>::partial_cmp', ['f64', 'f64'], '$0.partial_cmp(&$1)', n=60)
TS = {'T': ['u64', 'i32', 'str', 'u8']}
spec('std::cmp::Ord::min', ['T', 'T'], 'std::cmp::Ord::min($0, $1)', nm='("std::cmp::Ord::min" t.cmp_@n(T) $0 $1)', inst=TS, n=20)
spec('std::cmp::Ord::max', ['T', 'T'], 'std::cmp::Ord::max($0, $1)', nm='("std::cmp::Ord::max" t.cmp_@n(T) $0 $1)', inst=TS, n=20)
spec('std::cmp::PartialEq::ne', ['T', 'T'], '$0 != $1', nm='("std::cmp::PartialEq::ne" t.eq_@n(T) $0 $1)', inst=TS, n=20)
spec('std::clone::Clone::clone', ['T'], '$0.clone()', nm='("std::clone::Clone::clone" t.idn_@n(T) $0)', inst=TS, n=10)
spec('std::cmp::PartialOrd::lt', ['T', 'T'], '$0 < $1', nm='("std::cmp::PartialOrd::lt" (lam ((a @nm(T)) (b @nm(T))) (Some (t.cmp_@n(T) a b))) $0 $1)', inst=TS, n=20)
spec('std::cmp::PartialOrd::ge', ['T', 'T'], '$0 >= $1', nm='("std::cmp::PartialOrd::ge" (lam ((a @nm(T)) (b @nm(T))) (Some (t.cmp_@n(T) a b))) $0 $1)', inst=TS, n=20)
spec('core::tuple::<impl std::cmp::PartialEq for (U, T)>::eq', ['(U,T)', '(U,T)'], '$0 == $1', nm='("core::tuple::<impl std::cmp::PartialEq for (U, T)>::eq" t.eq_@n(U) t.eq_@n(T) $0 $1)',
     inst=[{'U': 'u64', 'T': 'str'}, {'U': 'i32', 'T': 'u8'}, {'U': 'str', 'T': 'str'}], n=24)
spec('core::tuple::<impl std::cmp::Ord for (U, T)>::cmp', ['(U,T)', '(U,T)'], '$0.cmp(&$1)', nm='("core::tuple::<impl std::cmp::Ord for (U, T)>::cmp" t.cmp_@n(U) t.cmp_@n(T) $0 $1)',
     inst=[{'U': 'u64', 'T': 'str'}, {'U': 'i32', 'T': 'u8'}, {'U': 'str', 'T': 'str'}], n=24)
spec('<std::vec::Vec<T, A1> as std::cmp::PartialOrd<std::vec::Vec<T, A2>>>::partial_cmp', ['[T]', '[T]'], '$0.partial_cmp(&$1)',
     nm='("<std::vec::Vec<T, A1> as std::cmp::PartialOrd<std::vec::Vec<T, A2>>>::partial_cmp" (lam ((a @nm(T)) (b @nm(T))) (Some (t.cmp_@n(T) a b))) $0 $1)', inst=TS, n=24)
spec('std::array::equality::<impl std::cmp::PartialEq<[U; N]> for [T; N]>::eq', ['[T]', '[T]'], '$0 == $1',
     nm='("std::array::equality::<impl std::cmp::PartialEq<[U; N]> for [T; N]>::eq" t.eq_@n(T) $0 $1)', inst=TS, n=24)

# Box, Rc and Arc are their content
for P, D in [('std::boxed::Box::<T>::new', 'std::boxed::Box'), ('std::rc::Rc::<T>::new', 'std::rc::Rc'), ('std::sync::Arc::<T>::new', 'std::sync::Arc')]:
    spec(P, ['T'], f'(*{D}::new($0)).clone()', nm=f'("{P}" $0)', inst=TS, n=8)
spec('<std::rc::Rc<T, A> as std::ops::Deref>::deref', ['T'], '(*std::ops::Deref::deref(&std::rc::Rc::new($0))).clone()', nm='("<std::rc::Rc<T, A> as std::ops::Deref>::deref" $0)', inst=TS, n=8)
spec('<std::sync::Arc<T, A> as std::ops::Deref>::deref', ['T'], '(*std::ops::Deref::deref(&std::sync::Arc::new($0))).clone()', nm='("<std::sync::Arc<T, A> as std::ops::Deref>::deref" $0)', inst=TS, n=8)
spec('<std::rc::Rc<T, A> as std::clone::Clone>::clone', ['T'], '(*std::rc::Rc::clone(&std::rc::Rc::new($0))).clone()', nm='("<std::rc::Rc<T, A> as std::clone::Clone>::clone" $0)', inst=TS, n=8)
spec('<std::sync::Arc<T, A> as std::clone::Clone>::clone', ['T'], '(*std::sync::Arc::clone(&std::sync::Arc::new($0))).clone()', nm='("<std::sync::Arc<T, A> as std::clone::Clone>::clone" $0)', inst=TS, n=8)
spec('<std::rc::Rc<T, A> as std::cmp::PartialEq>::eq', ['T', 'T'], 'std::rc::Rc::new($0) == std::rc::Rc::new($1)', nm='("<std::rc::Rc<T, A> as std::cmp::PartialEq>::eq" t.eq_@n(T) $0 $1)', inst=TS, n=12)
spec('<std::sync::Arc<str> as std::convert::From<&str>>::from', ['str'], '(*std::sync::Arc::<str>::from($0.as_str())).to_string()', nm='("<std::sync::Arc<str> as std::convert::From<&str>>::from" $0)', n=10)
spec('<std::string::String as std::convert::From<&std::string::String>>::from', ['str'], 'String::from(&$0)', nm='("<std::string::String as std::convert::From<&std::string::String>>::from" $0)', n=10)
