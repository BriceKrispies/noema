# Rust standard-library models: names and representations (WG-6442)

The models in `plugins/rust/std/models/*.nm` are Noema definitions, one per standard-library item the census
(`plugins/rust/mir`, WG-6440) found in the code under study.  This file says how a call in MIR finds its model and
what each Rust type is in the kernel.  WG-6441's translation calls models by the names below.

## Names

* A census item `I` with def path `I.id` (the census field `id`, for example `core::option::{impl#0}::map`) is the
  kernel definition `rust.std.<I.id>`, and a type item is the kernel type `rust.std.<I.id>`.  The table from the
  display path (the census field `path`, which the model sources use because it is readable) to the id is
  `plugins/rust/std/census/ids.tsv`.
* Items that are not in the census (a model written for evidence, such as `HashSet`) are `rust.std.extra:<path>`.
* Helpers are `rust.std.h.<name>`.  They are never called from MIR.
* A model is called with only the type parameters that matter to its meaning, in rustc's order, minus lifetime,
  allocator and closure-type parameters.  For an iterator item, `Item` replaces `Self`.

## Types

| Rust | Kernel |
|---|---|
| `u8..u128`, `i8..i128`, `bool`, `char`, `f32`, `f64`, `()` | the kernel type of the same name |
| `usize`, `isize` | `u64`, `i64` (the target is 64-bit) |
| `&T`, `&mut T`, `Box<T>`, `Rc<T>`, `Arc<T>` | `T` (no identity; see refusals for what needs it) |
| `str`, `String`, `&str`, `Cow<str>` | the kernel `str` (UTF-8 exact; every offset is a byte offset) |
| `Vec<T>`, `[T]`, `[T; N]`, `&[T]` | `array T` |
| `Option<T>`, `Result<T, E>`, `Ordering`, `ControlFlow<B, C>` | the types declared in `00_types.nm`; constructor order `None, Some`, `Ok, Err`, `Less, Equal, Greater`, `Continue, Break` |
| tuples | `Tuple1..Tuple5`, constructors `T1..T5` |
| any iterator (`slice::Iter`, `Map<I, F>`, `Chars`, ...) | `Iter T`, a `next` and a `next_back` function; `Step T = Done | Yield T (Iter T)` |
| `Range`, `RangeInclusive`, ... | `Range A` (constructor `RangeMk start end`), `RangeInclusive A` (`RangeInclusiveMk start end exhausted`) |
| `HashMap<K, V>`, `HashSet<T>` | `HMap K V` (hashbrown's control bytes and buckets) |
| `BTreeMap<K, V>`, `BTreeSet<T>` | `BMap K V` (sorted pairs) |

## Calling convention

* **Trait bounds are explicit leading arguments.**  A bound `T: Clone` is a function `T -> T` before the other
  arguments, `T: PartialEq` is `T -> T -> bool`, `T: Ord` is `T -> T -> Ordering`, `T: Default` is the default value,
  `T: Hash` is `T -> Sip -> (Sip, ())`, `I: IntoIterator` is `I -> Iter Item`, and `Try` is a `TryD` record.
  `FromIterator` is `Iter T -> C`.  A pattern argument of a `str` method is a `Pat`.
* **`&mut` arguments** are passed by value; a function that takes `&mut` parameters returns the tuple of the updated
  parameters followed by its result (`Vec::push v x` is `(v', ())`).  A function that returns `&mut` into its
  argument is a refusal (see below).
* **Closures** are pure arrows; `FnOnce() -> R` takes `unit`.  A closure that mutates captured state is not a
  pure arrow: it is a refusal (the capability needed is stated below).
* **Panics** are kernel failures (`fail`).
* **The `RandomState` seed is an input**: `HashMap::new k0 k1 esz` takes the two keys of the `RandomState`, and
  `esz = size_of::<(K, V)>()`, which hashbrown uses to choose the smallest table.  The hash function is
  SipHash-1-3 over the bytes the real `Hash` impls write.

## Evidence

`plugins/rust/std/harness/run.sh` generates seeded cases (edge values included), runs them through the real standard
library in a Rust program under the sandbox, runs the same cases on the reference machine and compares the canonical
text of the answers.  `plugins/rust/std/harness/README` of the cases is the generator itself (`specs_*.py`).
The report of one run is `plugins/rust/std/COVERAGE.md`.
