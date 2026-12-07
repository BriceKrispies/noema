"""Writes models/99_refusals.nm: the named refusals, for the census items that have no model.
usage: refusals.py MODELLED.txt   (the list output; items already modelled are left alone)"""
import json, re, sys, collections

items = json.load(open('plugins/rust/std/census/std_items.json'))
done = {l.rstrip(chr(10)).split(chr(9))[1] for l in open(sys.argv[1], encoding='utf-8') if l.startswith('M' + chr(9))}
BS = chr(92)
rules = [
    (r'object::', 'not the standard library: the `object` crate (COFF reader) that the census classified as std; it needs a library model of its own'),
    (r'DerefMut>::deref_mut|IndexMut|::get_mut|::iter_mut|::last_mut|::values_mut|::entry$|btree_map::Entry|make_mut|RefMut',
     'returns or consumes a mutable place into its argument: the kernel has no places or mutable references (propose: a place capability); the by-value `&mut` convention covers only functions that return the updated value'),
    (r'new_uninit|box_assume_init_into_vec_unsafe|Box<T, A> as std::ops::Drop|call_once',
     'writes through uninitialised memory or runs drop glue: needs a memory-place capability; the translation should lower the `vec![..]` literal to an array literal instead'),
    (r'std::cell::|std::sync::|atomic|OnceLock|PoisonError',
     'shared interior mutability or synchronisation: needs a heap-cell capability with scoped authority (propose); no pure model has the same behaviour'),
    (r'mem::size_of', 'layout query: the size of a Rust type is not a kernel concept (propose: a layout query supplied by the translation)'),
    (r'iter::from_fn|Iterator::by_ref', 'a closure that mutates captured state: closures are pure arrows (propose: state-threading closures)'),
    (r'sort_unstable_by|sort_by_cached_key', "the order of equal-comparing elements is the unspecified result of Rust's ipnsort: not reproducible without copying the algorithm"),
    (r'trunc$|is_alphanumeric|to_lowercase|to_uppercase', 'needs a float rounding primitive or Unicode tables that the kernel does not have (propose: generate the tables from the oracle)'),
    (r'Duration::as_nanos', 'time: needs a clock capability'),
]
by = collections.OrderedDict()
for e in items:
    p = e['path']
    if p in done:
        continue
    for rx, why in rules:
        if re.search(rx, p):
            by.setdefault(why, []).append(p)
            break
out = [';; Named refusals (WG-6442): census items with no pure model, and the capability that is missing.']
for why, ps in by.items():
    q = lambda s: '"' + s.replace(BS, BS + BS).replace('"', BS + '"') + '"'
    out.append('(refuse (' + ' '.join(q(p) for p in ps) + ') ' + q(why) + ')')
open('plugins/rust/std/models/99_refusals.nm', 'w', encoding='utf-8').write('\n'.join(out) + '\n')
print(sum(len(v) for v in by.values()), 'refused')
