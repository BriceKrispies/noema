"""The environment-variable models (WG-6519, models/89b_inputs.nm) against std.

The Rust side sets a variable in its own process, reads it back under another spelling of the name with
`std::env::var` / `var_os`, and removes it.  The Noema side states the same variable in the run's `Inputs` and reads it
with the model.  This checks the stated comparison of names (ASCII case ignored) and the answer for a missing name.  The
other inputs (working directory, canonical forms, worker count, clock) are the run's statement itself and have no std
behaviour to agree with."""
from core import raw

BS = chr(92)


def nq(s):
    return '"' + s.replace(BS, BS + BS).replace('"', BS + '"') + '"'


def rs_str(s):
    return '"' + s.replace(BS, BS + BS).replace('"', BS + '"') + '"'


# (name set, value, name read)
CASES = [
    ('NOEMA_T0', 'one', 'NOEMA_T0'), ('NOEMA_T1', 'two', 'noema_t1'), ('noema_t2', 'x y', 'NOEMA_T2'),
    ('NoEmA_T3', '', 'nOeMa_t3'), ('NOEMA_T4', 'café', 'NOEMA_T4'), ('NOEMA_T5', 'v', 'NOEMA_T5X'),
    ('NOEMA_T6', 'a=b', 'NOEMA_T6'), ('NOEMA_T7', 'p' + BS + 'q', 'Noema_T7'), ('NOEMA_T8', ' lead', 'NOEMA_T8 '),
    ('NOEMA_T9_LONG_NAME_WITH_DIGITS_123', 'z', 'noema_t9_long_name_with_digits_123'),
]
for i, (setn, val, getn) in enumerate(CASES):
    inp = (f'(InputsMk (arr.lit (Tuple2 str str) (T2 {nq(setn)} {nq(val)})) "" (arr.empty (Tuple2 str str)) 1u64 0u64 (arr.empty u64))')
    d = '(lam ((s str)) s)'
    pre = f'unsafe {{ std::env::set_var({rs_str(setn)}, {rs_str(val)}); }}'
    post = f'unsafe {{ std::env::remove_var({rs_str(setn)}); }}'
    raw(f'env.var_os#{i}', f'("std::env::var_os" {d} {nq(getn)} {inp})',
        f'{{ {pre} let r = std::env::var_os({rs_str(getn)}).map(|v| v.into_string().unwrap()); {post} r }}')
    raw(f'env.var#{i}', f'(case ("std::env::var" {d} {nq(getn)} {inp}) (Ok (v) (Some v)) (Err (e) (None)))',
        f'{{ {pre} let r = std::env::var({rs_str(getn)}).ok(); {post} r }}')


# std::env::split_paths (Windows rules: semicolons outside double quotes, quotes removed)
SPLITS = ['', ';', 'a', 'a;', ';a', 'a;b', 'a;;b', 'c:' + BS + 'foo;c:' + BS + 'som"e;di"r;c:' + BS + 'bar', '"x;y"', '"', 'a"b', ' a ; b ',
          'caf\u00e9;\u2603', '"";a', 'a;"";b', ';;']
for i, t in enumerate(SPLITS):
    raw(f'env.split_paths#{i}', f'(arr.map (h.collect_vec ("std::env::split_paths" (lam ((s str)) s) {nq(t)})) h.pb_str)',
        f'std::env::split_paths({rs_str(t)}).map(|q| q.to_str().unwrap().to_string()).collect::<Vec<_>>()')
