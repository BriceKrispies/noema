"""Writes models/99_refusals.nm: the named refusals, for the census items that have no model.
usage: refusals.py MODELLED.txt   (the list output; items already modelled are left alone)"""
import json, re, sys, collections

items = json.load(open('plugins/rust/std/census/std_items.json'))
done = {l.rstrip(chr(10)).split(chr(9))[1] for l in open(sys.argv[1], encoding='utf-8') if l.startswith('M' + chr(9))}
BS = chr(92)
rules = [
    (r'object::', 'not the standard library: the `object` crate (COFF reader) that the census classified as std; it needs a library model of its own'),
    (r'std::cell::|std::sync::|atomic|OnceLock|PoisonError|OnceCell',
     'provided by the translation: cells, atomics, locks and once cells are generated per workspace on its heap (Heap.lean), because the kernel cannot type a heap of generic content (NAMING.md, conflict 4)'),
    (r'DerefMut>::deref_mut|IndexMut|::get_mut|::iter_mut|::last_mut|::values_mut|::entry$|btree_map::Entry|make_mut|RefMut',
     'returns a mutable place into its argument: the translation refuses returned references (call:returned-reference) and the in-out rule covers only parameters; needs the translation to lower the call as a place projection (NAMING.md, conflict 5)'),
    (r'new_uninit|box_assume_init_into_vec_unsafe|Box<T, A> as std::ops::Drop|call_once',
     'the `vec![..]` expansion and drop glue write through uninitialised memory: the translation should lower the literal to an array literal (NAMING.md, conflict 6)'),
    (r'DebugStruct::|DebugTuple::|Formatter::<.a>::debug_struct$|Formatter::<.a>::debug_tuple$',
     'the builder holds a `&mut Formatter` in a struct: a stored mutable reference, which the translation refuses as well (NAMING.md, conflict 7)'),
    (r'impl std::default::Default for \[T; ', 'the array length N is a const generic argument that the census item identity does not carry (needs the generics of the export, NAMING.md conflict 2)'),
    (r'mem::size_of|mem::needs_drop', 'layout query: the size of a Rust type is not a kernel concept (CORE-PROPOSALS.md, 3)'),
    (r'iter::from_fn', 'its closure writes its captures: the model is the heap-threading variant `std::iter::from_fn@heap` (NAMING.md, stateful closures)'),
    (r'Iterator::by_ref', '`by_ref` is the iterator itself as a place (`&mut I` is an alias of it): a place operation of the translation, not a model'),
    (r'sort_unstable_by|sort_by_cached_key', "the order of equal-comparing elements is the unspecified result of Rust's ipnsort: not reproducible without copying the algorithm"),
    (r'trunc$|is_alphanumeric|to_lowercase|to_uppercase', 'needs a float rounding primitive or Unicode tables (CORE-PROPOSALS.md, 2 and 5)'),
    (r'Duration::as_nanos', 'time: needs a clock capability (CORE-PROPOSALS.md, 4)'),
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
