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
