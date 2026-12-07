# Rust standard-library models: names, representations and calling convention (WG-6442, aligned with WG-6441)

The models in `plugins/rust/std/models/*.nm` are Noema definitions, one per standard-library item the census
(`plugins/rust/mir`, WG-6440) found in the code under study. This file is the one contract between the translation
(`plugins/rust/translate`, WG-6441, whose memory model is `docs/design/rust-memory-model.md`) and the models. Where the two
sides do not yet meet, the section "Open conflicts" says exactly where, and the item is not guessed.

## Names

* A census item with unique path `I.id` (the census field `id`, for example `core::option::{impl#0}::map`) is the kernel
  definition `rust.std.<I.id>`; a std ADT is the kernel type `rust.std.<I.id>` (`rust.std.core::option::Option`). This is
  the translation's rule for "standard-library or effect item".
* The display path (census field `path`, readable) is what the model sources use; `census/ids.tsv` maps display path to id.
* Items outside the census are `rust.std.extra:<path>`; helpers are `rust.std.h.<name>` and are never called from MIR.
* Tuples are the translation's `rust.tuple.<n>` (one constructor, `n` type parameters); the models' `Tuple1..Tuple5`
  with constructors `T1..T5` are exactly those types.

## Types

| Rust | Kernel |
|---|---|
| `u8..u128`, `i8..i128`, `bool`, `char`, `f32`, `f64`, `()` | the kernel type of the same name |
| `usize`, `isize` | `u64`, `i64` |
| `&T`, `&mut T`, `Box<T>`, `Rc<T>`, `Arc<T>` (no interior mutability) | `T` |
| `str`, `String`, `&str`, `Cow<str>` | `str` (every offset is a byte offset) |
| `Vec<T>`, `[T]`, `[T; N]`, `VecDeque<T>` | `array T` |
| `Option`, `Result`, `Ordering`, `ControlFlow` | constructor order `None, Some` / `Ok, Err` / `Less, Equal, Greater` / `Continue, Break`, as in the translation's table |
| `Range`, `RangeInclusive` | `Range A` (`RangeMk start end`), `RangeInclusive A` (`RangeInclusiveMk start end exhausted`) |
| any iterator (`slice::Iter`, `Map<I, F>`, `Chars`, ...) | `Iter T` (`Mk next next_back`), `Step T = Done | Yield T (Iter T)` |
| `HashMap<K, V>`, `HashSet<T>` | `HMap K V` (hashbrown's control bytes and buckets) |
| `BTreeMap<K, V>`, `BTreeSet<T>` | `BMap K V` (sorted pairs) |
| `Formatter` | `Fmt`; `fmt::Arguments` | `Arguments` (template bytes and `Argument` thunks) |

## Calling convention

* **`&mut` is in-out** (the translation's rule): a function with `&mut` parameters returns the tuple (`rust.tuple.<1+k>`) of
  the declared result, then the final value of each `&mut` parameter in parameter order. `Vec::push v x` is `((), v')`,
  `Iterator::next it` is `(Option, it')`, `Hash::hash x s` is `((), s')`, `fmt(&self, f)` is `(Result, f')`. Models are
  written with the updated values first and listed in `models/98_inout.nm`, where the loader wraps them into this order.
* **Panics** are kernel `fail`.
* **Closures** are pure arrows; `FnOnce()` takes `unit`. A closure that mutates captured state is `(code, state)` in the
  translation (FnMut); the models take only pure closures.
* **Trait bounds are explicit leading dictionary arguments**: `T: Clone` is `T -> T`, `PartialEq` is `T -> T -> bool`, `Ord` is
  `T -> T -> Ordering`, `Default` is the value, `Hash` is `T -> Sip -> (unit, Sip)`, `IntoIterator` is `I -> Iter Item`,
  `Display`/`Debug::fmt` is `T -> Fmt -> (Result, Fmt)`. See conflict 1.
* **Model type parameters** are the semantically needed ones only. See conflict 2.
* **The `RandomState` seed is an input**: `HashMap::new k0 k1 esz` with `esz = size_of::<(K, V)>()`.

## Open conflicts with WG-6441 (stopped, not guessed)

1. **Trait-bound dictionaries.** The translation calls a std item with its type arguments only (and the instance name
   `<name>@<types>` when the library has one); it has no dictionary arguments. The models take dictionaries because the
   kernel has no dispatch. Options: the translation passes a dictionary for each bound, built by its `implFor` (the
   `fmt`, `Hash`, `PartialEq`, `Ord`, `Clone` impls of the code under study; for primitives the library supplies them in
   `rust.std.h.*`); or the library offers instance models `<name>@<type>` for closed types (derivable mechanically from
   the dictionary models for the primitive types, not for user types). Needs the owner of the translation to choose.
2. **Type-parameter slots.** The translation instantiates a std definition with rustc's slots (parent parameters first,
   lifetimes and consts as `unit`, allocators, closure types); the models declare only the needed parameters. The census
   export has no generics list, so the slot list of each item cannot be derived here. Needs the export to carry the
   generics of each std item, then a loader pass pads each model to its slots.
3. **Std struct types.** The translation refuses std ADTs outside its shape table (`type:std-adt-shape`); every std iterator,
   `Vec`, `String`, `HashMap`, `Formatter` is one of the models' types above. A type table `std type -> kernel type` is
   needed on the translation side (the right-hand column of the Types table is its content).
4. **Cells and the heap.** `Cell`, `RefCell`, `OnceCell`, atomics, `Mutex` and `Once` are generated per workspace by the
   translation (`Heap.lean`, one array per content type, `rust.heap.op.<op>@<key>`), because the kernel cannot type a
   heap of generic content. Their census items are therefore not library models: they are listed as provided by the
   translation (`models/99_refusals.nm`, reason prefix `provided by the translation`).
5. **Returned `&mut`.** `deref_mut`, `get_mut`, `index_mut`, `iter_mut`, `last_mut`, `values_mut` and the map `entry` API return a
   reference into their argument; the translation refuses `call:returned-reference` and the in-out rule only covers
   parameters. The result is a place, so it is the call site that must write the final value back (`arrSet`, a map update).
   The library can offer the read and write halves of each place (`rust.std.place.*`); that needs the translation to lower
   a returned `&mut` as a place projection. Not written until that lowering is agreed.
6. **`vec![..]` and `Box::new_uninit`.** The literal expands to `new_uninit`, writes and `assume_init_into_vec`. The right
   place to fix this is the translation: lower the expansion to an array literal. No model hack.
7. **Builders that hold a `&mut Formatter`.** `DebugStruct` and `DebugTuple` store the formatter reference in a struct; the
   translation refuses stored `&mut` (`type:mut-reference`), so the models do not offer the builder items (6 items,
   11 call sites). The finishers `debug_struct_fieldN_finish` and `debug_tuple_fieldN_finish`, which derived `Debug`
   uses, are modelled.

## Evidence

`plugins/rust/std/harness/run.sh` generates seeded cases (edge values included) from `specs_*.py`, runs them through the real
standard library in a Rust program under the sandbox (memory and wall limits), runs the same cases on the reference
machine and compares the canonical text of the answers. `run.sh --only SUBSTR` restricts a run to the cases whose key
contains SUBSTR. `plugins/rust/std/COVERAGE.md` (from `harness/coverage.py`) reports modelled, refused and pending items,
weighted by call sites.

## Items with no model

A refusal is `(refuse "path" "reason")` in `models/99_refusals.nm` (from `harness/refusals.py`); the reason names the missing
capability. The census has no `std::fs`, `std::io`, `std::env` or `std::process` item; if the code under study gains one it
goes only through the scoped native file kinds, never a direct effect.
