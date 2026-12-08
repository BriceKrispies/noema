"""Iterator adaptors and consumers, and Vec and slice methods, against the real std."""
from core import *
import specs_common

I = 'std::iter::Iterator::'
SL = '"core::slice::<impl [T]>::iter"'


def src(i):
    return f'({SL} ${i})'


def col(x):
    return f'(h.collect_vec {x})'


def it(name, sig, rs, nm, inst, n=14, small=(), pre=None):
    spec(I + name, sig, rs, nm=nm, inst=inst, n=n, small=small, pre=pre)


def pairs(*ts):
    return [{'T': t} for t in ts]


UU = [{'T': 'u64', 'U': 'u64'}, {'T': 'i32', 'U': 'str'}, {'T': 'str', 'U': 'u64'}, {'T': 'u8', 'U': 'u8'}, {'T': 'str', 'U': 'str'}]
TT = pairs('u64', 'i32', 'str', 'u8')
CL = lambda c: f'"{I}{c}"'

# adaptors, collected to a Vec
it('map', ['[T]', 'fn(T)>U'], '$0.iter().cloned().map($1).collect::<Vec<_>>()', col(f'({CL("map")} {src(0)} $1)'), UU)
it('filter', ['[T]', 'fn(T)>bool'], '$0.iter().cloned().filter(|x| $1(x.clone())).collect::<Vec<_>>()',
   col(f'({CL("filter")} {src(0)} $1)'), pairs('u64', 'i32'))
it('filter_map', ['[T]', 'fn(T)>?U'], '$0.iter().cloned().filter_map($1).collect::<Vec<_>>()',
   col(f'({CL("filter_map")} {src(0)} $1)'), [{'T': 'u64', 'U': 'u64'}, {'T': 'i32', 'U': 'i32'}, {'T': 'str', 'U': 'str'}])
it('flat_map', ['[T]', 'fn(T)>[U]'], '$0.iter().cloned().flat_map($1).collect::<Vec<_>>()',
   col(f'({CL("flat_map")} (lam ((x (array @nm(U)))) (h.from_vec x)) {src(0)} $1)'), [{'T': 'u64', 'U': 'u64'}, {'T': 'i32', 'U': 'i32'}, {'T': 'str', 'U': 'str'}])
it('enumerate', ['[T]'], '$0.iter().cloned().enumerate().collect::<Vec<_>>()', col(f'({CL("enumerate")} {src(0)})'), TT)
it('zip', ['[T]', '[U]'], '$0.iter().cloned().zip($1.iter().cloned()).collect::<Vec<_>>()',
   col(f'({CL("zip")} h.from_vec {src(0)} $1)'), [{'T': 'u64', 'U': 'str'}, {'T': 'i32', 'U': 'i32'}, {'T': 'str', 'U': 'u8'}])
it('chain', ['[T]', '[T]'], '$0.iter().cloned().chain($1.iter().cloned()).collect::<Vec<_>>()',
   col(f'({CL("chain")} h.from_vec {src(0)} $1)'), TT)
it('skip', ['[T]', 'u64'], '$0.iter().cloned().skip($1 as usize).collect::<Vec<_>>()', col(f'({CL("skip")} {src(0)} $1)'), TT, small=(1,))
it('take', ['[T]', 'u64'], '$0.iter().cloned().take($1 as usize).collect::<Vec<_>>()', col(f'({CL("take")} {src(0)} $1)'), TT, small=(1,))
it('rev', ['[T]'], '$0.iter().cloned().rev().collect::<Vec<_>>()', col(f'({CL("rev")} {src(0)})'), TT)
it('take_while', ['[T]', 'fn(T)>bool'], '$0.iter().cloned().take_while(|x| $1(x.clone())).collect::<Vec<_>>()',
   col(f'({CL("take_while")} {src(0)} $1)'), pairs('u64', 'i32'))
it('skip_while', ['[T]', 'fn(T)>bool'], '$0.iter().cloned().skip_while(|x| $1(x.clone())).collect::<Vec<_>>()',
   col(f'({CL("skip_while")} {src(0)} $1)'), pairs('u64', 'i32'))
it('map_while', ['[T]', 'fn(T)>?U'], '$0.iter().cloned().map_while($1).collect::<Vec<_>>()',
   col(f'({CL("map_while")} {src(0)} $1)'), [{'T': 'u64', 'U': 'u64'}, {'T': 'i32', 'U': 'i32'}])
it('scan', ['[T]', 'T', 'fn(T,T)>(?T,T)'], '$0.iter().cloned().scan($1, |s, x| { let (r, n) = $2(s.clone(), x); *s = n; r }).collect::<Vec<_>>()',
   col(f'({CL("scan")} {src(0)} $1 $2)'), pairs('u64', 'i32'))
it('copied', ['[T]'], '$0.iter().copied().collect::<Vec<_>>()', col(f'({CL("copied")} {src(0)})'), pairs('u64', 'i32'))
it('cloned', ['[T]'], '$0.iter().cloned().collect::<Vec<_>>()', col(f'({CL("cloned")} t.idn_@n(T) {src(0)})'), pairs('u64', 'i32', 'str'))
# consumers
it('count', ['[T]'], '$0.iter().count() as u64', f'({CL("count")} {src(0)})', TT)
it('last', ['[T]'], '$0.iter().cloned().last()', f'({CL("last")} {src(0)})', TT)
it('nth', ['[T]', 'u64'], '$0.iter().cloned().nth($1 as usize)', f'(case ({CL("nth")} {src(0)} $1) (T2 (a b) a))', TT, small=(1,))
it('position', ['[T]', 'fn(T)>bool'], '$0.iter().cloned().position(|x| $1(x)).map(|p| p as u64)',
   f'(case ({CL("position")} {src(0)} $1) (T2 (a b) a))', pairs('u64', 'i32'))
it('rposition', ['[T]', 'fn(T)>bool'], '$0.iter().cloned().rposition(|x| $1(x)).map(|p| p as u64)',
   f'(case ({CL("rposition")} {src(0)} $1) (T2 (a b) a))', pairs('u64', 'i32'))
it('find', ['[T]', 'fn(T)>bool'], '$0.iter().cloned().find(|x| $1(x.clone()))', f'(case ({CL("find")} {src(0)} $1) (T2 (a b) a))', pairs('u64', 'i32'))
it('find_map', ['[T]', 'fn(T)>?U'], '$0.iter().cloned().find_map($1)', f'(case ({CL("find_map")} {src(0)} $1) (T2 (a b) a))',
   [{'T': 'u64', 'U': 'u64'}, {'T': 'i32', 'U': 'i32'}])
it('any', ['[T]', 'fn(T)>bool'], '$0.iter().cloned().any(|x| $1(x))', f'(case ({CL("any")} {src(0)} $1) (T2 (a b) a))', pairs('u64', 'i32'))
it('all', ['[T]', 'fn(T)>bool'], '$0.iter().cloned().all(|x| $1(x))', f'(case ({CL("all")} {src(0)} $1) (T2 (a b) a))', pairs('u64', 'i32'))
it('fold', ['[T]', 'u64', 'fn(u64,T)>u64'], '$0.iter().cloned().fold($1, $2)', f'({CL("fold")} {src(0)} $1 $2)',
   [{'T': 'u64'}, {'T': 'u8'}, {'T': 'i32'}, {'T': 'str'}])
it('reduce', ['[T]', 'fn(T,T)>T'], '$0.iter().cloned().reduce($1)', f'({CL("reduce")} {src(0)} $1)', pairs('u64', 'i32', 'u8'))
it('min', ['[T]'], '$0.iter().cloned().min()', f'({CL("min")} t.cmp_@n(T) {src(0)})', pairs('u64', 'i32', 'str'))
it('max', ['[T]'], '$0.iter().cloned().max()', f'({CL("max")} t.cmp_@n(T) {src(0)})', pairs('u64', 'i32', 'str'))
it('min_by_key', ['[T]', 'fn(T)>u64'], '$0.iter().cloned().min_by_key(|x| $1(x.clone()))', f'({CL("min_by_key")} t.cmp_u64 {src(0)} $1)', [{'T': 'u64'}, {'T': 'i32'}, {'T': 'u8'}])
it('max_by_key', ['[T]', 'fn(T)>u64'], '$0.iter().cloned().max_by_key(|x| $1(x.clone()))', f'({CL("max_by_key")} t.cmp_u64 {src(0)} $1)', [{'T': 'u64'}, {'T': 'i32'}, {'T': 'u8'}])
it('eq', ['[T]', '[T]'], '$0.iter().cloned().eq($1.iter().cloned())', f'({CL("eq")} t.eq_@n(T) {src(0)} {src(1)})', pairs('u64', 'i32', 'str'), n=24)
it('unzip', ['[(T,U)]'], '{ let (a, b): (Vec<_>, Vec<_>) = $0.iter().cloned().unzip(); (a, b) }',
   f'({CL("unzip")} h.collect_vec h.collect_vec ({SL.replace("[T]", "[T]")} $0))',
   [{'T': 'u64', 'U': 'str'}, {'T': 'i32', 'U': 'i32'}])
it('partition', ['[T]', 'fn(T)>bool'], '{ let (a, b): (Vec<_>, Vec<_>) = $0.iter().cloned().partition(|x| $1(x.clone())); (a, b) }',
   f'({CL("partition")} (arr.empty @nm(T)) (lam ((a (array @nm(T))) (x @nm(T))) (arr.push a x)) {src(0)} $1)', pairs('u64', 'i32'))
it('try_fold', ['[T]', 'T', 'fn(T,T)>?T'], '$0.iter().cloned().try_fold($1, $2)',
   f'(case ({CL("try_fold")} h.try_option {src(0)} $1 $2) (T2 (a b) a))', pairs('u64', 'i32'))
spec('std::iter::once', ['T'], 'std::iter::once($0).collect::<Vec<_>>()', nm='(h.collect_vec ("std::iter::once" $0))', inst={'T': ['u64', 'str']}, n=4)
spec('std::iter::repeat_n', ['T', 'u64'], 'std::iter::repeat_n($0, $1 as usize).collect::<Vec<_>>()',
     nm='(h.collect_vec ("std::iter::repeat_n" t.idn_@n(T) $0 $1))', inst={'T': ['u64', 'str']}, n=10, small=(1,))
spec('std::iter::successors', ['?u64'], 'std::iter::successors($0, |&x| if x > 1 { Some(x / 2) } else { None }).collect::<Vec<_>>()',
     nm='(h.collect_vec ("std::iter::successors" $0 (lam ((x u64)) (if (> x 1u64) (Some (/ x 2u64)) (None)))))', n=12)

# Vec and slices
V = 'std::vec::Vec::<T, A>::'
SLI = 'core::slice::<impl [T]>::'
TS3 = pairs('u64', 'i32', 'str')


def vspec(path, sig, rs, nm=None, inst=None, n=14, small=(), pre=None, key=None):
    spec(path, sig, rs, nm=nm, inst=inst or {'T': ['u64', 'i32', 'str']}, n=n, small=small, pre=pre, key=key)


vspec(V + 'len', ['[T]'], '$0.len() as u64')
vspec(V + 'is_empty', ['[T]'], '$0.is_empty()')
vspec(V + 'push', ['[T]', 'T'], '{ let mut v = $0; v.push($1); ((), v) }')
vspec(V + 'pop', ['[T]'], '{ let mut v = $0; let r = v.pop(); (r, v) }')
vspec(V + 'clear', ['[T]'], '{ let mut v = $0; v.clear(); ((), v) }')
vspec(V + 'truncate', ['[T]', 'u64'], '{ let mut v = $0; v.truncate($1 as usize); ((), v) }', small=(1,))
vspec(V + 'insert', ['[T]', 'u64', 'T'], '{ let mut v = $0; v.insert($1 as usize, $2); ((), v) }', small=(1,), n=24)
vspec(V + 'remove', ['[T]', 'u64'], '{ let mut v = $0; let r = v.remove($1 as usize); (r, v) }', small=(1,), n=24)
vspec(V + 'split_off', ['[T]', 'u64'], '{ let mut v = $0; let r = v.split_off($1 as usize); (r, v) }', small=(1,), n=24)
vspec(V + 'retain', ['[T]', 'fn(T)>bool'], '{ let mut v = $0; v.retain(|x| $1(x.clone())); ((), v) }',
      inst=[{'T': 'u64'}, {'T': 'i32'}])
vspec(V + 'dedup', ['[T]'], '{ let mut v = $0; v.dedup(); ((), v) }', nm='("std::vec::Vec::<T, A>::dedup" t.eq_@n(T) $0)', inst=TS3)
vspec(V + 'extend_from_slice', ['[T]', '[T]'], '{ let mut v = $0; v.extend_from_slice(&$1); ((), v) }',
      nm='("std::vec::Vec::<T, A>::extend_from_slice" t.idn_@n(T) $0 $1)')
vspec(V + 'resize', ['[T]', 'u64', 'T'], '{ let mut v = $0; v.resize($1 as usize, $2); ((), v) }', nm='("std::vec::Vec::<T, A>::resize" t.idn_@n(T) $0 $1 $2)', small=(1,))
vspec('std::vec::from_elem', ['T', 'u64'], 'vec![$0; $1 as usize]', nm='("std::vec::from_elem" t.idn_@n(T) $0 $1)', small=(1,))
vspec('<std::vec::Vec<T, A> as std::clone::Clone>::clone', ['[T]'], '$0.clone()', nm='("<std::vec::Vec<T, A> as std::clone::Clone>::clone" t.idn_@n(T) $0)')
vspec(SLI + 'first', ['[T]'], '$0.first().cloned()')
vspec(SLI + 'last', ['[T]'], '$0.last().cloned()')
SIX = 'rust.std.h.dict.SliceIndex.get@'
vspec(SLI + 'get', ['[T]', 'u64'], '$0.get($1 as usize).cloned()', nm='("core::slice::<impl [T]>::get" dict.get_u64 $0 $1)', small=(1,))
vspec(SLI + 'get', ['[T]', 'u64'], '$0.get($1 as usize..).map(|s| s.to_vec())',
      nm='("core::slice::<impl [T]>::get" dict.get_RangeFrom $0 (RangeFromMk $1))', small=(1,), n=24, key=SLI + 'get@RangeFrom')
vspec(SLI + 'get', ['[T]', 'u64', 'u64'], '$0.get($1 as usize..$2 as usize).map(|s| s.to_vec())',
      nm='("core::slice::<impl [T]>::get" dict.get_Range $0 (RangeMk $1 $2))', small=(1, 2), n=40, key=SLI + 'get@Range')
vspec(SLI + 'get', ['[T]', 'u64'], '$0.get(..$1 as usize).map(|s| s.to_vec())',
      nm='("core::slice::<impl [T]>::get" dict.get_RangeTo $0 (RangeToMk $1))', small=(1,), n=24, key=SLI + 'get@RangeTo')
vspec(SLI + 'get', ['[T]', 'u64', 'u64'], '$0.get($1 as usize..=$2 as usize).map(|s| s.to_vec())',
      nm='("core::slice::<impl [T]>::get" dict.get_RangeInclusive $0 (RangeInclusiveMk $1 $2 false))', small=(1, 2), n=40, key=SLI + 'get@RangeInclusive')
vspec(SLI + 'contains', ['[T]', 'T'], '$0.contains(&$1)', nm='("core::slice::<impl [T]>::contains" t.eq_@n(T) $0 $1)', n=24)
vspec('std::slice::<impl [T]>::to_vec', ['[T]'], '$0.to_vec()', nm='("std::slice::<impl [T]>::to_vec" t.idn_@n(T) $0)')
vspec(SLI + 'reverse', ['[T]'], '{ let mut v = $0; v.reverse(); ((), v) }')
vspec(SLI + 'starts_with', ['[T]', '[T]'], '$0.starts_with(&$1)', nm='("core::slice::<impl [T]>::starts_with" t.eq_@n(T) $0 $1)', n=24)
vspec(SLI + 'split_at', ['[T]', 'u64'], '{ let v = $0; let (a, b) = v.split_at($1 as usize); (a.to_vec(), b.to_vec()) }', small=(1,), n=24)
vspec(SLI + 'split_first', ['[T]'], '$0.split_first().map(|(a, b)| (a.clone(), b.to_vec()))')
vspec(SLI + 'split_last', ['[T]'], '$0.split_last().map(|(a, b)| (a.clone(), b.to_vec()))')
vspec(SLI + 'windows', ['[T]', 'u64'], '$0.windows($1 as usize).map(|w| w.to_vec()).collect::<Vec<_>>()',
      nm='(h.collect_vec ("core::slice::<impl [T]>::windows" $0 $1))', small=(1,), pre=lambda a, n: n != 0)
vspec(SLI + 'chunks', ['[T]', 'u64'], '$0.chunks($1 as usize).map(|w| w.to_vec()).collect::<Vec<_>>()',
      nm='(h.collect_vec ("core::slice::<impl [T]>::chunks" $0 $1))', small=(1,), pre=lambda a, n: n != 0)
vspec('std::slice::<impl [T]>::sort', ['[T]'], '{ let mut v = $0; v.sort(); ((), v) }', nm='("std::slice::<impl [T]>::sort" t.cmp_@n(T) $0)', n=30)
vspec('std::slice::<impl [T]>::sort_by', ['[T]'], '{ let mut v = $0; v.sort_by(|a, b| b.cmp(a)); ((), v) }',
      nm='("std::slice::<impl [T]>::sort_by" $0 (lam ((a @nm(T)) (b @nm(T))) (t.cmp_@n(T) b a)))', n=30)
vspec('std::slice::<impl [T]>::sort_by_key', ['[T]', 'fn(T)>u64'], '{ let mut v = $0; v.sort_by_key(|x| $1(x.clone())); ((), v) }',
      nm='("std::slice::<impl [T]>::sort_by_key" t.cmp_u64 $0 $1)', inst=[{'T': 'u64'}, {'T': 'i32'}, {'T': 'u8'}], n=30)
vspec(SLI + 'sort_unstable', ['[T]'], '{ let mut v = $0; v.sort_unstable(); ((), v) }', nm='("core::slice::<impl [T]>::sort_unstable" t.cmp_@n(T) $0)', n=30)
vspec(SLI + 'binary_search', ['[T]', 'T'], '{ let mut v = $0; v.sort(); let r = v.binary_search(&$1); (r, v) }',
      nm='(let s (case ("std::slice::<impl [T]>::sort" t.cmp_@n(T) $0) (T2 (a b) b)) (T2 ("core::slice::<impl [T]>::binary_search" t.cmp_@n(T) s $1) s))', n=40)
vspec(SLI + 'partition_point', ['[T]', 'fn(T)>bool'], '{ let mut v = $0; v.sort(); let r = v.partition_point(|x| $1(x.clone())); (v, r as u64) }',
      nm='(let s (case ("std::slice::<impl [T]>::sort" t.cmp_@n(T) $0) (T2 (a b) b)) (T2 s ("core::slice::<impl [T]>::partition_point" s $1)))',
      inst=[{'T': 'u64'}, {'T': 'i32'}], n=30)
spec('std::slice::<impl [T]>::concat', ['[[T]]'], '$0.concat()', nm='("std::slice::<impl [T]>::concat" dict.Concat.slice $0)', inst={'T': ['u64', 'str']})
spec('std::slice::<impl [T]>::concat', ['[str]'], '$0.concat()', nm='("std::slice::<impl [T]>::concat" dict.Concat.str $0)', key='std::slice::<impl [T]>::concat@str')
spec('std::slice::<impl [T]>::join', ['[str]', 'str'], '$0.join($1.as_str())', nm='("std::slice::<impl [T]>::join" h.join_str $0 $1)', n=24)
spec('<std::vec::Vec<T, A> as std::cmp::Ord>::cmp', ['[T]', '[T]'], '$0.cmp(&$1)', nm='("<std::vec::Vec<T, A> as std::cmp::Ord>::cmp" t.cmp_@n(T) $0 $1)', inst={'T': ['u64', 'i32', 'str']}, n=24)
spec('std::vec::partial_eq::<impl std::cmp::PartialEq<std::vec::Vec<U, A2>> for std::vec::Vec<T, A1>>::eq', ['[T]', '[T]'], '$0 == $1',
     nm='("std::vec::partial_eq::<impl std::cmp::PartialEq<std::vec::Vec<U, A2>> for std::vec::Vec<T, A1>>::eq" t.eq_@n(T) $0 $1)', inst={'T': ['u64', 'i32', 'str']}, n=24)
