from core import *
import specs_common

TS = ['u64', 'i32', 'str']
TI = ['u64', 'i32']          # Copy types
P = 'std::option::Option::<T>::'


def opt(name, sig, rs, inst=None, nm=None, n=14, **kw):
    spec(P + name, sig, rs, nm=nm, inst=inst if inst is not None else {'T': TS}, n=n, **kw)


opt('map', ['?T', 'fn(T)>U'], '$0.map($1)',
    inst=[{'T': 'u64', 'U': 'u64'}, {'T': 'i32', 'U': 'str'}, {'T': 'str', 'U': 'u64'}, {'T': 'str', 'U': 'str'}, {'T': 'u8', 'U': 'u8'}])
opt('and_then', ['?T', 'fn(T)>?U'], '$0.and_then($1)',
    inst=[{'T': 'u64', 'U': 'u64'}, {'T': 'i32', 'U': 'i32'}, {'T': 'str', 'U': 'str'}])
opt('filter', ['?T', 'fn(T)>bool'], '$0.filter(|x| $1(x.clone()))', inst=[{'T': 'u64'}, {'T': 'i32'}, {'T': 'str'}])
opt('unwrap_or', ['?T', 'T'], '$0.unwrap_or($1)')
opt('unwrap_or_default', ['?T'], '$0.unwrap_or_default()', nm='("' + P + 'unwrap_or_default" @d(T) $0)',
    inst=[{'T': 'u64'}, {'T': 'i32'}, {'T': 'str'}, {'T': 'bool'}, {'T': '[u64]'}])
opt('unwrap_or_else', ['?T', 'fn()>T'], '$0.unwrap_or_else($1)', inst=[{'T': 'u64'}, {'T': 'i32'}, {'T': 'str'}])
opt('map_or', ['?T', 'U', 'fn(T)>U'], '$0.map_or($1, $2)',
    inst=[{'T': 'u64', 'U': 'u64'}, {'T': 'i32', 'U': 'str'}, {'T': 'str', 'U': 'u64'}])
opt('map_or_else', ['?T', 'fn()>U', 'fn(T)>U'], '$0.map_or_else($1, $2)',
    inst=[{'T': 'u64', 'U': 'u64'}, {'T': 'i32', 'U': 'i32'}])
opt('is_some', ['?T'], '$0.is_some()')
opt('is_none', ['?T'], '$0.is_none()')
opt('is_some_and', ['?T', 'fn(T)>bool'], '$0.is_some_and($1)', inst=[{'T': 'u64'}, {'T': 'i32'}, {'T': 'str'}])
opt('is_none_or', ['?T', 'fn(T)>bool'], '$0.is_none_or($1)', inst=[{'T': 'u64'}, {'T': 'i32'}, {'T': 'str'}])
opt('or', ['?T', '?T'], '$0.or($1)')
opt('or_else', ['?T', 'fn()>?T'], '$0.or_else($1)', inst=[{'T': 'u64'}, {'T': 'i32'}, {'T': 'str'}])
opt('and', ['?T', '?U'], '$0.and($1)', inst=[{'T': 'u64', 'U': 'str'}, {'T': 'str', 'U': 'u64'}])
opt('zip', ['?T', '?U'], '$0.zip($1)', inst=[{'T': 'u64', 'U': 'str'}, {'T': 'str', 'U': 'u64'}, {'T': 'i32', 'U': 'i32'}])
spec('std::option::Option::<std::option::Option<T>>::flatten', ['??T'], '$0.flatten()', inst={'T': TS})
opt('ok_or', ['?T', 'E'], '$0.ok_or($1)', inst=[{'T': 'u64', 'E': 'str'}, {'T': 'str', 'E': 'i32'}])
opt('ok_or_else', ['?T', 'fn()>E'], '$0.ok_or_else($1)', inst=[{'T': 'str', 'E': 'u64'}, {'T': 'u64', 'E': 'str'}])
opt('as_ref', ['?T'], '$0.as_ref().cloned()')
opt('as_mut', ['?T'], '{ let mut o = $0; let r = o.as_mut().map(|x| x.clone()); (r, o) }',
    nm='(case ("' + P + 'as_mut" $0) (T2 (r back) (T2 r (back r))))')
spec('std::option::Option::<&T>::copied', ['?T'], '$0.as_ref().copied()', inst={'T': TI})
spec('std::option::Option::<&T>::cloned', ['?T'], '$0.as_ref().cloned()',
     nm='("std::option::Option::<&T>::cloned" t.idn_@n(T) $0)', inst={'T': TS})
opt('as_deref', ['?T'], '$0.as_deref().map(|s| s.to_string())', nm='("' + P + 'as_deref" t.idn_str $0)', inst=[{'T': 'str'}])
opt('take', ['?T'], '{ let mut o = $0; let r = o.take(); (r, o) }')
opt('get_or_insert_with', ['?T', 'fn()>T'], '{ let mut o = $0; let r = o.get_or_insert_with($1).clone(); (r, o) }',
    nm='(case ("' + P + 'get_or_insert_with" $0 $1) (T2 (v back) (T2 v (back v))))',
    inst=[{'T': 'u64'}, {'T': 'i32'}, {'T': 'str'}])
opt('inspect', ['?T', 'fn(T)>unit'], '$0.inspect(|x| { $1(x.clone()); })', inst=[{'T': 'u64'}, {'T': 'i32'}, {'T': 'str'}])
opt('iter', ['?T'], '$0.iter().cloned().collect::<Vec<_>>()', nm='(h.collect_vec ("' + P + 'iter" $0))')
spec('<std::option::Option<T> as std::iter::IntoIterator>::into_iter', ['?T'], '$0.into_iter().collect::<Vec<_>>()',
     nm='(h.collect_vec ("<std::option::Option<T> as std::iter::IntoIterator>::into_iter" $0))', inst={'T': TS})
spec('<std::option::Option<T> as std::cmp::PartialEq>::eq', ['?T', '?T'], '$0 == $1',
     nm='("<std::option::Option<T> as std::cmp::PartialEq>::eq" t.eq_@n(T) $0 $1)', inst={'T': TI + ['str']}, n=24)
spec('<std::option::Option<T> as std::cmp::PartialOrd>::partial_cmp', ['?T', '?T'], '$0.partial_cmp(&$1)',
     nm='("<std::option::Option<T> as std::cmp::PartialOrd>::partial_cmp" t.pcmp_@n(T) $0 $1)', inst={'T': TI})
spec('<std::option::Option<T> as std::cmp::Ord>::cmp', ['?T', '?T'], '$0.cmp(&$1)',
     nm='("<std::option::Option<T> as std::cmp::Ord>::cmp" t.cmp_@n(T) $0 $1)', inst={'T': TI})
spec('<std::option::Option<T> as std::clone::Clone>::clone', ['?T'], '$0.clone()',
     nm='("<std::option::Option<T> as std::clone::Clone>::clone" t.idn_@n(T) $0)', inst={'T': TS})
spec('<std::option::Option<T> as std::default::Default>::default', [], 'Option::<@rs(T)>::default()',
     nm='(the (Option @nm(T)) ("<std::option::Option<T> as std::default::Default>::default"))', inst={'T': TS}, n=1)
spec('<std::option::Option<T> as std::ops::Try>::branch', ['?T'], 'std::ops::Try::branch($0)', inst={'T': TS})
spec('<std::option::Option<T> as std::ops::FromResidual<std::option::Option<std::convert::Infallible>>>::from_residual', [],
     '<Option<@rs(T)> as std::ops::FromResidual<Option<std::convert::Infallible>>>::from_residual(None)',
     nm='(the (Option @nm(T)) ("<std::option::Option<T> as std::ops::FromResidual<std::option::Option<std::convert::Infallible>>>::from_residual" (the (Option Infallible) None)))',
     inst={'T': TS}, n=1)

# Result
R = 'std::result::Result::<T, E>::'


def res(name, sig, rs, inst, nm=None, n=14, **kw):
    spec(R + name, sig, rs, nm=nm, inst=inst, n=n, **kw)


RE = [{'T': 'u64', 'E': 'str'}, {'T': 'str', 'E': 'u64'}, {'T': 'i32', 'E': 'i32'}]
res('map', ['Res(T,E)', 'fn(T)>U'], '$0.map($1)', [{'T': 'u64', 'E': 'str', 'U': 'u64'}, {'T': 'str', 'E': 'u64', 'U': 'u64'}, {'T': 'i32', 'E': 'i32', 'U': 'str'}])
res('map_err', ['Res(T,E)', 'fn(E)>F'], '$0.map_err($1)', [{'T': 'u64', 'E': 'u64', 'F': 'str'}, {'T': 'str', 'E': 'str', 'F': 'u64'}])
res('and_then', ['Res(T,E)', 'fn(T)>Res(U,E)'], '$0.and_then($1)', [{'T': 'u64', 'E': 'str', 'U': 'u64'}, {'T': 'u64', 'E': 'str', 'U': 'str'}])
res('ok', ['Res(T,E)'], '$0.ok()', RE)
res('err', ['Res(T,E)'], '$0.err()', RE)
res('is_ok', ['Res(T,E)'], '$0.is_ok()', RE)
res('is_err', ['Res(T,E)'], '$0.is_err()', RE)
res('is_ok_and', ['Res(T,E)', 'fn(T)>bool'], '$0.is_ok_and($1)', [{'T': 'u64', 'E': 'str'}, {'T': 'i32', 'E': 'i32'}])
res('unwrap_or', ['Res(T,E)', 'T'], '$0.unwrap_or($1)', RE)
res('unwrap_or_else', ['Res(T,E)', 'fn(E)>T'], '$0.unwrap_or_else($1)', [{'T': 'u64', 'E': 'u64'}, {'T': 'str', 'E': 'str'}])
res('unwrap_or_default', ['Res(T,E)'], '$0.unwrap_or_default()', [{'T': 'u64', 'E': 'str'}, {'T': 'str', 'E': 'u64'}],
    nm='("' + R + 'unwrap_or_default" @d(T) $0)')
res('map_or', ['Res(T,E)', 'U', 'fn(T)>U'], '$0.map_or($1, $2)', [{'T': 'u64', 'E': 'str', 'U': 'u64'}, {'T': 'str', 'E': 'u64', 'U': 'u64'}])
res('map_or_else', ['Res(T,E)', 'fn(E)>U', 'fn(T)>U'], '$0.map_or_else($1, $2)', [{'T': 'u64', 'E': 'u64', 'U': 'u64'}, {'T': 'i32', 'E': 'i32', 'U': 'i32'}])
res('as_ref', ['Res(T,E)'], '$0.as_ref().cloned().map_err(|e| e.clone())', RE)
res('iter', ['Res(T,E)'], '$0.iter().cloned().collect::<Vec<_>>()', RE, nm='(h.collect_vec ("' + R + 'iter" $0))')
spec('<std::result::Result<T, E> as std::cmp::PartialEq>::eq', ['Res(T,E)', 'Res(T,E)'], '$0 == $1',
     nm='("<std::result::Result<T, E> as std::cmp::PartialEq>::eq" t.eq_@n(T) t.eq_@n(E) $0 $1)',
     inst=[{'T': 'u64', 'E': 'u64'}, {'T': 'i32', 'E': 'i32'}, {'T': 'str', 'E': 'str'}], n=24)
spec('<std::result::Result<T, E> as std::clone::Clone>::clone', ['Res(T,E)'], '$0.clone()',
     nm='("<std::result::Result<T, E> as std::clone::Clone>::clone" t.idn_@n(T) t.idn_@n(E) $0)',
     inst=[{'T': 'u64', 'E': 'u64'}, {'T': 'str', 'E': 'str'}])
spec('<std::result::Result<T, E> as std::ops::Try>::branch', ['Res(T,E)'], 'std::ops::Try::branch($0)', inst=RE)
spec('<std::result::Result<T, F> as std::ops::FromResidual<std::result::Result<std::convert::Infallible, E>>>::from_residual',
     ['E'], '<Result<@rs(T), @rs(F)> as std::ops::FromResidual<Result<std::convert::Infallible, @rs(E)>>>::from_residual(Err($0))',
     nm='(the (Result @nm(T) @nm(F)) ("<std::result::Result<T, F> as std::ops::FromResidual<std::result::Result<std::convert::Infallible, E>>>::from_residual" t.idn_@n(E) (the (Result Infallible @nm(E)) (Err $0))))',
     inst=[{'T': 'u64', 'E': 'str', 'F': 'str'}, {'T': 'str', 'E': 'u64', 'F': 'u64'}])
spec('std::ops::ControlFlow::<B, C>::break_value', ['(u64,u64)'], 'std::ops::ControlFlow::<u64, u64>::Break($0.0).break_value()',
     nm='("std::ops::ControlFlow::<B, C>::break_value" (the (ControlFlow u64 u64) (Break (case $0 (T2 (a b) a)))))', n=6)

# bool
spec('core::bool::<impl bool>::then', ['bool', 'fn()>T'], '$0.then($1)', inst=[{'T': 'u64'}, {'T': 'i32'}, {'T': 'str'}])
spec('core::bool::<impl bool>::then_some', ['bool', 'T'], '$0.then_some($1)', inst={'T': TS})
spec('std::clone::impls::<impl std::clone::Clone for bool>::clone', ['bool'], '$0.clone()', n=4)
spec('<bool as std::default::Default>::default', [], 'bool::default()', n=1)
spec('std::cmp::impls::<impl std::cmp::PartialOrd for bool>::partial_cmp', ['bool', 'bool'], '$0.partial_cmp(&$1)', n=8)
spec('std::cmp::impls::<impl std::cmp::Ord for bool>::cmp', ['bool', 'bool'], '$0.cmp(&$1)', n=8)
spec('<&bool as std::ops::Not>::not', ['bool'], '!&$0', n=4)
spec('<bool as std::ops::BitOr<&bool>>::bitor', ['bool', 'bool'], '$0 | &$1', n=8)

# Ordering
spec('std::cmp::Ordering::then_with', ['ord', 'fn()>ord'], '$0.then_with($1)', n=12)
for m in ['is_eq', 'is_ne', 'is_lt', 'is_gt', 'is_le', 'is_ge']:
    spec(f'std::cmp::Ordering::{m}', ['ord'], f'$0.{m}()', n=6)

# mem / hint
spec('std::mem::take', ['T', 'T'], '{ let mut d = $1; let r = std::mem::take(&mut d); (r, d) }',
     nm='("std::mem::take" @d(T) $1)', inst={'T': ['u64', 'str', '[u64]', '?u64']}, n=6)
spec('std::mem::replace', ['T', 'T'], '{ let mut d = $0; let r = std::mem::replace(&mut d, $1); (r, d) }', inst={'T': TS + ['[u64]']}, n=6)
spec('std::mem::drop', ['T'], 'std::mem::drop($0)', inst={'T': TS}, n=4)
spec('std::hint::must_use', ['T'], 'std::hint::must_use($0)', inst={'T': TS}, n=4)
