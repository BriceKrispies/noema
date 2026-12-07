from core import *

for t in ['u64', 'str']:
    pass

spec("std::option::Option::<T>::map", ['?T', 'fn(T)>U'], '$0.map($1)', inst={'T': ['u64', 'str'], 'U': ['u64']})
spec("std::option::Option::<T>::is_some", ['?T'], '$0.is_some()', inst={'T': ['u64', 'str']})

closure('inc_u64', 'u64>u64', '(+ x 1)', 'x.wrapping_add(1)')
closure('len_str', 'str>u64', '(u64.of_int (str.blen x))', 'x.len() as u64')
