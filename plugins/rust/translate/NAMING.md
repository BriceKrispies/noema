# Names, arities and calling convention of the Rust translation (WG-6441)

This is the contract between the translation rules (this plugin) and the standard-library models (WG-6442). A call to
a standard-library item is translated as a call to a definition with the name below; the model must be defined with the
arity, argument order and shapes below.

## Definition names

| Item | Kernel name |
|---|---|
| Item of a workspace crate (class local or ingest) | `rust.<unique_path>` |
| Standard-library or effect item (class std_model, effect) | `rust.std.<unique_path>` |
| Foreign item | `rust.foreign.<unique_path>` (refused at calls) |
| Basic block `n` of a body | `<body name>::bb<n>` |
| Tuple type of arity `n` | `rust.tuple.<n>`, one constructor, `n` type parameters |
| The never type | `rust.never`, no constructors |

`<unique_path>` is the exporter's path for the definition, the string in the NMRX defs table (FORMAT.md). It numbers
impls (`core::num::{impl#9}::wrapping_mul`), so a model name is stable only for one export of the standard library.
The readable path (`core::num::<impl u64>::wrapping_mul`) is in the same table; a model library keyed by the readable
path is the more durable choice, and the translation reports both.

## Instance-specific models

Some items are generic over a trait method: `Ord::max`, `str::starts_with` (the pattern type `P`), `From::from`.
A call that instantiates such an item at closed types may name the model of that instance:

`<name>@<type arguments>`, the arguments rendered as Rust prints them, separated by `,`: `rust.std.core::cmp::Ord::max@u32`,
`rust.std.core::str::{impl#0}::starts_with@&str`.

The translation uses the instance name when the model library offers it (`TCtx.instances`), and the generic name with
the type arguments otherwise.

## Calling convention

* Curried, in MIR argument order. A body with no arguments takes one `unit`.
* Generic parameters keep rustc's slots: parent parameters first, then the item's own. A type parameter `i` is
  `tvar i`. Lifetime and const arguments are `unit` placeholders, so an arity is always `parent_count + own`.
* Closure-typed (`F: Fn(A) -> B`) parameters are arrow types `A -[]-> B`, curried for more arguments.
* `usize` is `u64`, `isize` is `i64`. `()` is `unit`. `[T]` and `[T; N]` are `array T`. `&str` and `str` are `str`.
* A shared reference `&T` is the value of `T` (see `docs/design/rust-memory-model.md`). A model taking `&T` takes `T`.
* A panic is the kernel's `fail`. A model that panics fails the same way.

## Enum shapes of standard types

The exporter has ADT records only for workspace items, so the shapes of these come from a table and the models must
declare the same constructor order:

| Type | Constructors, in order |
|---|---|
| `Option<T>` | `None`, `Some(T)` |
| `Result<T, E>` | `Ok(T)`, `Err(E)` |
| `Ordering` | `Less`, `Equal`, `Greater` (discriminants -1, 0, 1) |
| `ControlFlow<B, C>` | `Continue(C)`, `Break(B)` |
| `Bound<T>` | `Included(T)`, `Excluded(T)`, `Unbounded` |
| `Cow<B>` | `Borrowed`, `Owned` |
| `Range`, `RangeInclusive`, `RangeFrom`, `RangeTo`, `RangeFull`, `PhantomData` | one constructor, fields in declaration order |

Any other standard type is a named refusal (`type:std-adt-shape`) until a shape is added to the table.

## `&mut` parameters (in-out)

A parameter of type `&mut T` where `T` is Freeze is the value of `T`, and the final value is returned: the result type
is `tuple (R, T1', ...)` with one component per `&mut` parameter in argument order (the result alone when there are
none). A model taking `&mut self` takes the value and returns `(result, self')`. A function with no arguments takes one
`unit`; a `unit` also precedes the heap argument when a heap-threading function has no other arguments.

## Closure parameters (`F: Fn*`) and the higher-order convention

* `F: Fn(A..) -> B` is the arrow `A.. -[]-> B`. A caller passes a closure, fn item, fn pointer or `dyn Fn` as that
  arrow.
* `F: FnMut(A..) -> B` and `F: FnOnce(A..) -> B` follow the **pair convention**. The parameter has type
  `tuple2 (F -> A.. -> tuple2 (B, F)) F`, a pair of code and state, where the type parameter `F` is the state type.
  The code takes the state first and returns the result with the final state. The parameter is in-out: the callee
  returns the final pair as an extra result component, after the result and in argument order with the other in-out
  components. A model that calls the closure `n` times threads the state through the `n` calls:
  `(r, s') = code s a`.
* A caller passes `(code, env)` for a closure of kind FnMut, and `(adapter, v)` for any other callable, where the
  adapter is `fun s a.. => (s a.., s)`. A FnOnce closure over `&mut` borrows is treated as FnMut.
* The type of an FnMut closure is the tuple of its captured values (its environment). A closure that threads the heap
  is refused as an argument (`call:heap-closure-argument`); a FnMut closure passed where the callee has no FnMut bound
  is refused (`call:fnmut-argument`).
* The generated cell operations (`get_or_init` and the like) take their closure as a plain arrow.
* `Option::map`, `and_then`, `map_or` and `is_some_and` follow this convention (`StdStandIn.lean` is the reference).

## Heap threading and cell operations

Bodies that use a non-Freeze cell (Cell, RefCell, Mutex, atomics, OnceCell/OnceLock) or a raw pointer take and return
the heap `rust.heap` as the last argument and last result component. The generated operations are named
`rust.heap.op.<op>@<Kind>@<T>`, `<Kind>` one of `Cell`, `RefCell`, `Mutex`, `Atomic`, `Once`. A cell operation call
takes the cell value, its arguments (a `unit` when there are none) and the heap. Borrow violations fail with the Rust
messages (`already borrowed: BorrowMutError`, `already mutably borrowed: BorrowError`); a locked mutex fails with
`deadlock`. Atomic operations take an `Ordering` argument. Models must not produce or consume these types.

## Trait objects

`dyn Fn*` is the arrow (a cast of a closure to it is the identity). Any other `dyn K` is `rust.dyn.<key>`, a closed
sum with one constructor per concrete source type found at an unsize cast in the workspace; a virtual call is a case
over the constructors. Models must not produce `dyn` values. `Box`, `Rc` and `Arc` are transparent.

## Other names

* A promoted constant at a use site is `rust.<owner>::{promoted#<i>}`.
* Further standard shapes: atomic `Ordering` (`Relaxed`, `Release`, `Acquire`, `AcqRel`, `SeqCst`), `PoisonError`.
* A byte string constant `b"..."` is an `array u8`.

## WG-6441 resolutions (single contract with the std models)

* Std models are generic with explicit trait-dictionary arguments, leading, in the order of the callee's trait predicates
  (Clone/Copy, PartialEq, PartialOrd, Ord, Default, Display, Debug, Hash, IntoIterator, FromIterator). The translation
  passes them: a primitive's is a kernel operation, a workspace type's is its translated impl method, any other type's is
  the helper `rust.std.h.dict.<Trait>.<method>@<type>`, which the models provide.
* Type arguments are found by one-way unification of the model's domains (after the dictionaries) with the argument and
  destination kernel types; unresolved parameters default to `unit`.
* Std ADT types table (Ty.lean `stdAdtTr`, `iterPaths`): Vec/VecDeque -> `array T`; String -> `str`; Cow, MaybeUninit,
  ManuallyDrop -> argument; BTreeMap K V -> `rust.std.h.BMap K V` (set: `BMap T unit`); HashMap/HashSet -> `rust.std.h.HMap`;
  Formatter -> `rust.std.h.Fmt`; fmt::Arguments -> `rust.std.h.Arguments`; fmt::rt::Argument -> `rust.std.h.Argument`;
  every iterator -> `rust.std.h.Iter[Item]`. Active only when models are linked.
* Cells (Cell, RefCell, Mutex, atomics, Once) are the translation's heap: ops `rust.heap.op.<op>@<Kind>@<T>`.
* `dyn Debug` / `dyn Display` are the thunk `Fmt -> (Result unit Error, Fmt)`; an unsizing cast is the dictionary's `fmt`.
* A parameter bounded by `core::hash::Hasher` is `rust.std.h.Sip`.
* `vec![..]` is lowered: `Box::new_uninit` is the empty array, a raw pointer taken from the box aliases it, and
  `box_assume_init_into_vec_unsafe` is the identity.
* Models take only pure closures. A closure that writes its captures is state-passing and is refused when passed to a model
  (`call:fnmut-argument`).
* Open conflicts for the models: `str` pattern functions take `(Pat, str)` but MIR passes `(str, pat)` and no dictionary;
  `Hash::hash` takes a concrete `Sip`; `debug_struct_fieldN_finish` wants Fmt thunks; `slice::get` with RangeFrom.
* Not yet lowered: returned `&mut` as place projections (`call:returned-reference`, `type:mut-reference`) and
  DebugStruct/DebugTuple holding `&mut Formatter` as in-out fields.

## Stateful closures: `rust.std.<id>@heap` (WG-6441)

A closure that writes its captures and is passed to a standard-library item holds an escaping `&mut`. The translation
calls the heap-threading variant of the item, named `rust.std.<id>@heap` (in a model file, the census path with the
suffix `@heap`; `Heap` is the heap type, `rust.heap`):

* the closure parameter `A1 -> .. -> An -> R` becomes `A1 -> .. -> An -> Heap -> (R, Heap)` (a closure with no arguments
  takes `unit`); the heap goes in last and comes out last, through every call of the closure in Rust's order;
* the variant takes the heap as its last argument and returns `(result, Heap)`;
* dictionaries and type parameters are those of the pure model.

At the call site the translation allocates a heap cell (`Cell@<closure type>`) holding the closure's environment, passes
a function that reads the environment from the cell, runs the closure's code, writes the final environment back and
returns the result with the heap, then reads the final environment out of the cell and assigns it to the captured places.
A closure that itself threads the heap (it calls a stateful item) is run with the heap after its arguments.
Where the item has no `@heap` variant the call is refused as `call:fnmut-argument`. Bodies that pass such a closure to a
standard-library item thread the heap. Provided so far (`models/96_heap_variants.nm`): `Option::map`, `and_then`,
`map_or`, `is_some_and`, `unwrap_or_else`, `bool::then`. Still to be provided by the models: the iterator adaptors and
consumers (`for_each`, `Iterator::map`, `filter`, `filter_map`, `try_fold`, `fold` and the rest), lifted the same way.

## Returned `&mut` (WG-6441)

A call whose result is a `&mut` into an argument is lowered as an alias of a place, not a call: the result is the place
read, a write through it writes the place. Provided: `Vec::deref_mut` (the vector), `Vec::index_mut` and
`<[T; N]>::index_mut` with an integer index (that element), and any non-generic getter of the same crate whose body
returns a borrow of `(*self).a.b` (the field). Not yet lowered: `get_mut`, `last_mut`, `iter_mut`, the entry API, and
getters that return a stored `&mut` field of a struct that itself holds `&mut` fields (`type:mut-reference`).
`vec_index` by an integer is the dictionary `array T -> int -> T` of `SliceIndex` (a panic out of range).
`mem::drop` of a guard releases its cell like the drop of a guard.
