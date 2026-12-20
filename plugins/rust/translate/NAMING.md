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

## Local translation accounting (WG-7275)

`noema-rust-translate [--std DIR] account FILE.nmrx...` writes one JSON object to stdout with
`schema` set to `noema.rust.account.v1` and `scope` set to `local-translation`. The command orders the
crates by name before translation and sorts `rows` by unique Rust `path`. A missing or duplicate
body identity, a missing entry block, or an out-of-range block target fails the command without
a report. Target checks cover ordinary, cleanup and imaginary edges, including unreachable blocks.
These checks do not validate every MIR operand or table reference.

The canonical instance key below omits lifetimes and some compiler-generated arguments.
It is not a lossless identity for exported records. A collision, including a shared instance
exported twice, is a named refusal (`account: duplicate body identity`). The command never picks
one record as the representative of several. Separate inventories can inspect overlapping exports.

Each row gives the exporting `crate`, `kind` (`body`, `instance`, or `promoted`), and `source` with
the NMRX file, line and column range when available. A promoted constant has no item span and
gets `null`. The `status` is `translated` when local rules produced definitions or `refused` with
all refusal occurrences in `refusals` (each has `name` and `detail`). A translated row alone makes
no claim about linking, type checking, execution or agreement with Rust.

- `dependencies` lists direct Rust body paths from the MIR reach analysis. `items` includes
  compiler intrinsics, unresolved calls and dispatch candidates. `traits` lists trait requirements.
  These sets precede dispatch resolution and do not describe a complete call graph.
- `definitions` lists every emitted Noema definition id, including blocks. `references` lists
  definition references in their expressions, including internal edges. These sets do not include
  dependencies on types or effects.
- `totals.bodies` counts the original body, promoted and instance records. It equals both the row
  count and `totals.translated + totals.refused`. The latter refusal count includes
  `totals.unselected_instances`, marked `account:instance-not-selected` because the translator
  retained the polymorphic route. Subtract these records from bodies and refusals to compare
  with `coverage` for the same prepared crates. ADT declarations are outside this inventory.

Use `python -B scripts/translation_blockers.py REPORT.json ROOT` on the saved output of
`account`. Supply an exact Rust path as ROOT. The query follows both direct Rust body edges
and references to emitted definitions. It reports one shortest path to each recorded refusal
or missing dependency. External items and trait requirements stay visible even if a model
exists. An empty blocker list applies only to the edges in this report.

## Instance-specific models

Some items are generic over a trait method: `Ord::max`, `str::starts_with` (the pattern type `P`), `From::from`.
A call that instantiates such an item at closed types may name the model of that instance:

`<name>@<type arguments>`, the arguments rendered as Rust prints them, separated by `,`: `rust.std.core::cmp::Ord::max@u32`,
`rust.std.core::str::{impl#0}::starts_with@&str`.

The translation uses the instance name when the model library offers it (`TCtx.instances`), and the generic name with
the type arguments otherwise.

## Monomorphised instances of workspace items (WG-6519)

A crate's export carries rustc's instances of the generic workspace items its monomorphic code reaches (FORMAT.md
5.8). Each instance is a definition of its own, with no type parameters:

`rust.<unique_path>@<arguments>`, for example
`rust.nyn_kernel::storage::{impl#0}::get@nyn_kernel::identity::NodeId`.

The arguments are rendered from the types, not the tables, so two crates that instantiate an item with the same
arguments give the same name and the definition is shared: an algebraic type is its unique path with its arguments in
`<...>`, a reference `&T` or `&mut T`, an array `[T;n]`, a slice `[T]`, a tuple `(A,B)`, a fn pointer `fn(A)->R`, a fn
item `{fn <path><args>}`, a closure `{closure <path><parent args>}` (the three arguments rustc adds to a closure follow
from its path and its parent's arguments), an alias `{alias <path><args>}`; lifetimes are left out; a constant argument
is its value. The arguments of a closure instance are its parent's.

Instances are used only for the generic items whose polymorphic translation cannot work (`World.instanceRoots`): an
item one of whose bodies (its own or one of its closures') has a call that depends on a type parameter other than a
call of a closure parameter, a call of a `generic_array` model that takes the length at a length that is a type
parameter (`lengthItems`), or a local of an alias type, and, to a fixed point, an item that calls such an item at
arguments that mention its own type parameters. Every other generic item keeps its one polymorphic definition, with
its dictionaries and the closure-bound convention. For an item that needs instances, a call resolved to it at
arguments the crate has an instance for calls the instance, without type arguments; a closure of it built at such
arguments, and fn item and closure types at them, name the instance. Inside an instance every call is resolved at concrete
types, so a call to a standard-library item at a trait (`<&str as Into<String>>::into`) needs the impl's dictionary:
`From` at standard types is the model of the impl, found by its readable path
(`<std::string::String as std::convert::From<&str>>::from`), with `core::` and `alloc::` read as `std::`.

## ADTs whose declaration names associated types (WG-6519)

`CoreWrapper<T> { core: T, buffer: BlockBuffer<T::BlockSize, T::BufferKind> }` has field types that only a concrete `T`
resolves. Its **alias slots** are the distinct alias types of its declaration in the exporter's order (FORMAT.md 5.9,
`declSlots`); each slot is an extra type parameter of the kernel type, after the ADT's own:
`rust.digest::core_api::wrapper::CoreWrapper` has arity 3, `T` then the two slots. At a closed type `CoreWrapper<X>`
the slots' values are the export's projection record for that type (rustc normalised them; the translation resolves no
trait), translated in the crate that wrote the record, and appended to the type arguments wherever the type, a value of
it or a pattern over it is built (`slotArgsTr`). With no record (the arguments mention a parameter) the type is refused
`type:assoc-projection` with the type's key; a generic item with a local of such a type at parametric arguments uses its
instances.

## `generic_array`, a library of the trusted base (WG-6519)

`generic_array` 0.14.7 (which `sha2` reaches through `digest`, `crypto-common` and `block-buffer`) is built on unsafe
code: a `GenericArray<T, N>` is a nest of `GenericArrayImplEven`/`Odd` pairs of `T` cast to a slice by pointer. The
export classes it as a model crate (`NOEMA_MODEL_CRATES=generic_array`, FORMAT.md section 7), so its items are
library models, written in `plugins/rust/std/models/96_generic_array.nm` and checked against the crate itself
(`plugins/rust/std/harness/specs_generic_array.py`), like the standard library's.

* `GenericArray<T, N>` is `array T`. `N` is a `typenum` integer type (`UTerm` 0, `UInt<U, B0>` `2u`, `UInt<U, B1>`
  `2u + 1`); a model that needs the length (`Default::default`, `from_slice`) takes it as its first value argument, after
  the dictionaries, and the translation passes it as a `u64` read from the call's `N` (`lengthItems`). An `N` that is not
  a `typenum` integer is refused `call:typenum-length`.
* `deref`, `as_slice`, the `From` conversions between `[T; n]` and `GenericArray<T, Un>` (n = 1..32) and the `From`
  dictionary between them are the identity; `clone` maps the element's `Clone`.
* `DerefMut::deref_mut` is the place it borrows, as `Vec::deref_mut` (`aliasHome?`).
* `from_mut_slice` and the iterators (`GenericArrayIter`, `ArrayBuilder`) have no model: no workspace path that the
  valley compiler runs reaches them.

## Model items: the pointer casts of `block_buffer` and `sha2` (WG-6519)

Two workspace items reinterpret a byte slice as a slice of blocks by pointer: `block_buffer`'s
`Eager::split_blocks::<N>` (`block_buffer::sealed::{impl#0}::split_blocks`) and `sha2::sha256::compress256`. The export
names them in `NOEMA_MODEL_ITEMS` (FORMAT.md section 7): they are library models, everywhere, their own crate included,
and every other item of the two crates is translated from source. The models are in
`plugins/rust/std/models/97_sha2.nm`, checked against the crates (`plugins/rust/std/harness/specs_sha2.py`).

* `split_blocks` takes the block length from its typenum argument `N` (`lengthItems`, position 0) and gives the whole
  blocks (`array (array u8)`, each block an array as `GenericArray` is) and the tail.
* `compress256` is the SHA-256 compression function over the blocks, the state in-out. It is the portable computation;
  sha2's runtime choice between its `soft` backend and the SHA-extension backend (cpufeatures) gives the same state, so
  the choice is not reached and needs no input.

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

The heap's last field is the run's stated inputs (`rust.std.h.Inputs`, `plugins/rust/std/models/89b_inputs.nm`; owner
decision 2026-12-07): the environment, the working directory, the canonical form of each path, the worker count, the
clock. Nothing writes it. `rust.heap.start inputs` is the heap a run begins with; `rust.heap.empty` has no inputs stated
(the agreement harnesses); `rust.heap.inputs h` reads the field. A call of an input item (`World.inputItem?`:
`env::var`, `var_os`, `current_dir`, `fs::canonicalize`, `thread::available_parallelism`, `Instant::now`) makes its body
thread the heap and passes its model `rust.heap.inputs h` after the item's own arguments; the heap comes back unchanged.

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
* The bound's Rust types, from the call's generic arguments, pick a dictionary where the kernel type cannot (WG-6519,
  `dictAt`): `Pattern` (`P -> Pat`, the helper at the pattern's kernel type); `From` between the same Rust type is the
  identity, at a workspace type the impl whose trait argument is the source type, and a `From` bound takes a dictionary
  slot only when its Rust types give the slot's `S -> T`; `FromIterator` and `Default` at a standard type are the helpers
  `@<Head>` of `models/93_collect.nm`, their leading dictionaries made the same way at the Rust type arguments.
  `Default` is the value: a workspace impl's `default` is applied to `unit`.
* More bounds with dictionaries (WG-6519): `Deref` (the identity at `String`, `Vec`, `Box`, `Rc`, `Arc`, `Cow`, whose
  kernel value is their target's; a workspace impl's `deref` otherwise), `Join` (`@str`, `@elem`, `@slice` by the
  separator's relation to the elements), `Sum` and `FromStr` (named by the type produced), `LowerHex`/`UpperHex` (at the
  integer types), and `Index<I> for [T]` (the `SliceIndex.index@I` helper).  `From` between primitive types is std's impl
  model (`std::convert::num::<impl From<S> for D>::from`).  A collection built by `Default` then `Extend` (`unzip`) takes
  its `FromIterator` slot, which the std collections define as the same thing.
* A dictionary slot of an `@heap` model threads the heap (an iterator dictionary is passed lifted): the helper is the
  lifted one, `rust.std.h.dict.<Trait>.<method>@<Head>@heap`, which `harness/lift.py` generates from the pure helper.
* A range of integers (`Range`, `RangeInclusive`) where a model takes an iterator is the range's iterator,
  `rust.std.h.range_iter` with the integer `Step` (`<` and `+ 1`), lifted where the model takes an `IterH`.
* A standard-library fn item that takes dictionaries, used as a value (`.map(u64::from)`), is the function of its
  arguments that calls its model with the dictionaries made as for a call; where the call's types do not give them it is
  `const:fn-item-std-value`, as is a model with more parameters than the item's signature (a trait item whose model
  takes a dictionary first, `.map(Into::into)`). A model of no arguments used as a value (`map_or_else(Vec::new, ..)`)
  is `fun () => model`.
* A function-pointer type that some function or closure threading the heap is coerced to threads the heap
  (`World.heapPtrs`, keyed by the kernel rendering of the pointer's pure signature, found to a fixed point with the
  bodies that call through such a pointer or pass one to a standard-library item): the pointer is
  `A.. -> Heap -> (R, outs.., Heap)`, a pure function coerced to it is wrapped to pass the heap through, a call through it
  takes the heap last, and a standard-library item given one goes to its `@heap` model. A heap-threading function
  coerced to any other pointer type is `rvalue:heap-fn-pointer`.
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
* Models take pure closures; a closure that writes its captures goes to the `@heap` variant (below), and an iterator that
  holds one is an `IterH`.
* The str-pattern, `Hash`, `debug_struct_fieldN_finish` and `SliceIndex` conflicts are settled as WG-6442's NAMING.md says.
* The returned-`&mut` encoding is WG-6442's `(referent, back)` (`plugins/rust/std/NAMING.md`); the translation confirms it
  unchanged (section "Returned `&mut`" below). `SliceIndex.get_mut@<I>` is the dictionary of `get_mut`.
* `Option<&mut T>::into_iter` and `Iterator::zip` of an `IterMut` with an iterator or a vector are in-place iterators
  (`IterMut` in the types table; `core::option::IntoIter<&mut T>` is `IterMut T`, `Zip<IterMut<T>, I>` is
  `IterMut (T, Item)`): the call names `rust.std.h.iter_mut.option_into_iter`, `.zip` or `.zip_vec`, which return
  `(iterator, back)`, and `Iterator::for_each` over such an iterator names `rust.std.h.iter_mut.for_each`, which takes its
  closure in-out and gives the final iterator back (section "Returned `&mut`" below).
* Open for the models: an `Option<&mut T>` consumed by `and_then`, `zip`, `filter` or `map`, the other adapters of an
  `IterMut` (`filter`, `skip`, `map`, `flat_map`), and a `&mut` returned from a workspace function whose body is not a
  field borrow (`storage::get_mut`, `top_mut`): each is a named refusal.

## Stateful closures: the `@heap` variants (WG-6441; the variants are WG-6442's, `plugins/rust/std/NAMING.md`)

The translation calls `rust.std.<id>@heap` when an argument is a closure that writes its captures, an iterator that holds
one (`rust.std.h.IterH Hp T`; a type that holds such a closure, or a closure that uses a cell, is an `IterH` in the types
table, so a local's type and the value the `@heap` call gives it agree), or a closure that uses a cell. At the call site (`Fn.lean`, `heapCall`):

* the environment of each state-passing closure is put in a heap cell (`Cell@<closure type>`, generated like the other
  cells) and the closure is passed as `A -> .. -> Heap -> (R, Heap)`: it reads its environment out of the cell, runs the
  code, writes the final environment back; a closure that threads the heap itself is run with it after its arguments;
* a pure iterator argument is lifted with `rust.std.h.iter_lift`, a pure function is wrapped as `fun a hp => (f a, hp)`;
  a pure iterator passed in-out (`any`, `find` on `&mut self`) would come back as an `IterH` its local cannot hold:
  `call:heap-iterator-in-out`;
* the heap is the last argument and the last result component; the in-out arguments of the item come back before it; the
  final environment of each closure is read out of its cell and assigned to the captured places when the call returns.

A closure that a lazy iterator holds outlives the call that creates the iterator. Its environment cell is allocated at
that call (`CellSlot` kind 0, a pseudo-local holding the cell id, carried by every value that holds the iterator) and read
back to the captured places after the last call that uses the iterator or anything holding it (`syncCells`); only an
iterator that leaves the body (returned, written into a place the caller sees) is `call:closure-escapes`.
Bodies that pass such a closure to a std item thread the heap. `slice::get` takes the `get` of `SliceIndex`, the indexing
operators the `index`; a dictionary helper is named by the trait's last path segment and the type it is at
(`rust.std.h.dict.SliceIndex.index@u64`, generic over the element).

## Returned `&mut` (WG-6441)

A call whose result is a `&mut` into an argument is lowered as an alias of a place, not a call: the result is the place
read, a write through it writes the place. Provided: `Vec::deref_mut` (the vector), `Vec::index_mut` and
`<[T; N]>::index_mut` with an integer index (that element), and any getter of the same crate whose body returns a
borrow of `(*self).a.b` (the field), or a copy of a `&mut` field `(*self).a` (the place that field borrows, `arena_mut`),
and whose parameter and result types are closed (lifetime parameters allowed).

Any other call that returns a `&mut` derived from an argument (the item's signature shares a lifetime between that
argument and the result: `get_mut`, `last_mut`, `iter_mut`, `Option::as_mut`, `get_or_insert_with`, `BTreeMap::get_mut`,
`entry`, `Entry::or_insert`, `values_mut`, `debug_struct`, `DebugStruct::field`) is a call of a std model that returns
`(r, back)`. The result goes to the destination local, `back` to a pseudo-local (`CellSlot` kind 1, its `tgt` the place of
the borrowed argument, which is not an in-out component of that call). Whenever the destination local is assigned
(a write through the reference, or the final state of a consuming method such as `IterMut::for_each` or
`DebugStruct::finish`, which is passed in-out), the translation also assigns `tgt := back (local)`; chains compose because
the target is itself such a local. A struct built from `&mut` parameters (`Cursor { total, .. }`) holds the places those
arguments borrow, so a caller sees the struct's field writes land in them (`fieldHomes`, eager write-through, equivalent
to writing back when the borrow ends).
`vec_index` by an integer is the dictionary `array T -> int -> T` of `SliceIndex` (a panic out of range).
`mem::drop` of a guard releases its cell like the drop of a guard.

## Effects (WG-6519; owner decision 2026-12-07)

A body that performs host operations carries their exact set, sorted, on the innermost arrow of its type, and every block
definition of the body carries the same set (`World.effs`, `World.withEffects`). The set is a fixed point over the calls:
the spine effects of the models the body calls (an effect item with a model is called as a model is), and the sets of the
bodies and closures it calls or passes to a model (the call lists of `World.heapCalls`). The type of a fn item or a closure
carries its callee's set the same way (`sigTrOut`, `closureEffs`), so a caller's arrow types meet the callee's exactly.
Kernel arrows compare effect lists as lists, so the order is canonical: sorted, no repeats (`effUnion`).

A function value that performs effects, passed to a model, goes to the model's `@eff` variant (`plugins/rust/std/
NAMING.md` "Effect-carrying variants"): every function that variant takes performs the program effect list `World.effAll`
(the effect models' operations, together), so each function argument, dictionaries included, is passed eta-widened to
its slot (`widenTo`), and the calling body performs the whole list (`World.withEffects` sets it for a body with such a
call, then the fixed point carries it to the callers). An iterator type that holds an effectful function is the
variants' `IterE` (`iterEffectful`); a pure iterator passed where one is taken is lifted (`h.iter_lift_E`). A closure
that both writes its captures and performs effects goes to the `@heap@eff` variant, whose iterator is `IterHE`.
Where no variant exists the call is refused (`call:effect-closure-model`, `call:effect-heap-closure`); a function that
performs effects stored in a fn pointer (`rvalue:effect-fn-pointer`) or made a `dyn Fn` (`rvalue:effect-dyn-fn`) is
refused, since those types carry no effects.

## Threads (WG-6545)

A body that runs on a thread (`World.thrBodies`: closures given to `Scope::spawn`, `dyn Fn + Sync` values, and what they
call) also has a continuation-passing form `rust.<path>@thr`, with blocks `rust.<path>@thr::bbN`; a thread closure has
only that form, under its own name. Its type is `A1 -> .. -> An -> (R -> rust.std.h.Thr[rust.heap, unit]) ->
rust.std.h.Thr[rust.heap, unit]`. Each block is a `ThStep` over the heap: `none` when blocked (`Mutex::lock` while
held, `OnceLock::get_or_init` while another thread initialises), `some (next, heap)` otherwise. A `dyn Fn(A..) + Sync`
type, and the type of a closure that runs on a thread, is this form of its signature. `std::thread::scope` outside every
thread is `rust.std.std::thread::scoped::scope@main` with the schedule `rust.std.h.inputs_schedule (rust.heap.inputs h)`;
inside a thread, `spawn`, `join`, `scope` and `for_each` are the `@thr` models. A `ScopedJoinHandle` is the thread's id,
a `u64`. A `OnceLock<T>` cell holds `rust.std.h.OnceSt[T]` (empty, busy, full). Refusals: `call:effect-thread` (a thread
body with host effects), `call:thread-inout` (a thread closure capturing a `&mut`), `item:const-heap`.

## Portable kernel exports (WG-7275, WG-7276)

Run `noema-rust-translate snapshot crate::entry -- crate.lib.nmrx` with one
or more body paths before `--` and the workspace compiler exports after it.
The command uses only locally translated definitions and synthetic kernel
product types. Each source item reserves its identity even if its body was
refused. A generated helper cannot fill that slot. The command checks every
reachable kernel object for closure, well-formed types and body typing.

Decode the JSON field `snapshot_hex` into a binary file. Keep its `sha256`
and its inventory alongside it. The stable `snapshot_id` identifies the kernel
objects, while `sha256` pins the exact canonical bytes. For example, invoke
`noema-rust-translate typescript program.bin SHA256 entry=rust.crate::entry`
with the actual digest. Further `NAME=DEFINITION` arguments select more exports.
The second command takes no Rust files. It validates the canonical input and
emits a JSON module whose `source` is strict TypeScript. Join each symbol to
the input inventory by `id` and `content_id`. Helpers stay module-private.
A refused request returns a nonzero status and publishes no partial module.

The public calling convention uses numbers in each declared integer domain.
A sole unit argument is erased. The TypeScript target checks its supported
widths, operators and graph bounds. A successful export says nothing about
unselected Rust bodies, build flags, or whether the source was translated
faithfully. The coordinator comparison in `scripts/check-rust-typescript.py`
uses one explicit rustc profile and a fixed corpus.
