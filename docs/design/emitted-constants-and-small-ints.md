# Emitted constants and a small-integer fast path (WG-6865)

Status: design, implemented in `codegen/Codegen/Rust.lean`.  Found by measuring a live window resize of the Eidovra
app (docs/telemetry.md, `noema-app window --resize-drag`): 90% of a 120-160 ms `view` call was two things the
generated Rust did on every call, neither of which the program asked for.

## 1. Problems

1. **A constant is recomputed at every reference.**  A definition with no parameters (`ds.glyph.pencil`, a table, a
   padded icon) is emitted as a function and evaluated at every use.  In the app, 23 padded tool glyphs of 576 cells
   each were rebuilt on every frame that changed the window size.
2. **Every `int` operation allocates.**  `Big` was `{neg, mag: Vec<u32>}`: a literal, an index, a sum or a
   comparison allocated and freed a vector, `ediv` and `emod` were bit-serial long division, and a literal was parsed
   from its decimal text each time it ran.  Nearly every integer a program touches fits a machine word.

## 2. Constants

A `Func` with no parameters and a non-void result is a constant.  This holds for the Rust target because it refuses
memory, extern calls and clocks (`Rust.memoryWhy`): the function is pure, so its result is the same every time.  The
printer emits the body as `NAME__nm_init()` and

```rust
pub fn NAME() -> R { __NM_KS.with(|k| __nm_kget(&k.NAME, NAME__nm_init)) }
```

`__NM_KS` is the unit's (in a crate graph, each crate's) one table of shared values, a struct with one typed slot per
value, `NAME: RefCell<Option<R>>`, in one `thread_local!` initialised as a constant (every slot empty).  `__nm_kget`
(the runtime prelude, `Rust.konstPrelude`) clones the slot's value, or on the first use runs the initialiser, stores a
clone and returns it.  A use is a thread-local access, a `RefCell` borrow and a clone: no hash, no key comparison, no
downcast (WG-7259 used a `HashMap<(key, name), Box<dyn Any>>`, a lookup, a string comparison and a downcast at every
use).  One table per crate, not one `thread_local!` per constant (WG-7259: the Strata kernel has thousands of
constants, and a thread-local each raised its debug build time by half).  A slot is a field named by its value, so a
declaration's text does not depend on the crate it is placed in; each crate (`RustCrates.crates`) and each single file
(`Rust.unit`) prints the table of exactly the slots its declarations name (`Rust.declShared`, `Rust.sharedTableText`),
privately, so the tables of the crates a crate glob-imports never clash.  No `unsafe`, `OnceCell`, `OnceLock`, `static
mut` or atomic is used: only `thread_local!` and `RefCell`, the per-thread runtime state Strata's purity scan admits.

The same table shares two more kinds of value (WG-7259 follow-up, the costs Strata's profiling of its emitted kernel
found):

- **A constructor without fields** (`Lt`, `None`, `Nil`, an enumeration's value) is a slot per constructor,
  `__nm_c<hash>()`, holding the sum value `T { v: Arc::new(__nm_T::K) }`; each use clones that `Arc`.  The value's
  representation is unchanged (every sum is an `enum` behind an `Arc`, so a host and Strata's bridge see the same
  types), but building one allocates nothing.  A sum's zero (`T::__nm_zero()`) that is such a constructor is the same
  slot.  The kernel lowering no longer hoists such a constructor into a constant of its own (`Kernel.constAllocs`).
- **A text literal** used as a value is a slot per text, `__nm_t<hash>()` (each use a reference count, never a copy);
  a literal only read (the right operand of an append, an operand of a comparison, length, byte, slice or quote, a
  failure's message: `Rust.strByRef`) is printed as a Rust string literal, a `&'static str`, and costs nothing.  The
  kernel lowering no longer hoists a bare text literal (`Kernel.hoistable`).  An append whose left operand is a shared
  literal copies it (as for any shared text) and charges the whole result to `alloc.total`.

- Evaluated at first use, then kept.  A thread-local, because a value may hold an `Arc<dyn Fn>` (not `Sync`) and the
  host runs a program on one thread.  A slot is a `RefCell<Option<T>>`; no borrow is held while the initialiser runs, so
  it may read other slots.  Every result type is `Clone` (an `Arc`, a scalar, a derived-`Clone` aggregate).
- Same observable behaviour: the value, and a trap (a trap in the first evaluation leaves the cell empty, so the next
  use traps again, as a fresh evaluation would).  Replay and determinism are unchanged because a constant has no
  inputs.
- **C target: not done.**  A C function with no parameters may read or write memory (`load`, `store`, globals), so
  its result is not known to be constant, and the kernel types that make constants expensive (`big`, `str`,
  `array`, closures) are listed as unsupported by the C target.  If a C program form with the same purity guarantee
  appears, the same rule applies there with a `static` flag and value.

## 3. Small integers

`Big` becomes `enum Big { S(i64), L(Lg) }` where `Lg` is the previous `{neg, mag}` value.

- **Canonical:** `S` exactly when the value is in `i64::MIN..=i64::MAX`, otherwise `L`.  Every result that can leave
  the word range goes through `__nm_un`, which normalises, so the derived `==` is value equality.
- **Fast paths** (both operands `S`, no overflow): `+ - *` by `checked_*`, `ediv` and `emod` by
  `checked_div_euclid` / `checked_rem_euclid` (a zero divisor and `MIN / -1` take the slow path), negation by
  `checked_neg`, comparisons, `ofS`, `ofU`, `toS`, decimal text, float conversion (`i64 as f64` and `as f32` round to
  nearest even, as the exact-decimal parse did), and a literal of at most 18 characters by `str::parse`.
- **Slow path:** the old code, unchanged except for its names (`__nm_l*` on `Lg`).  An overflowing operation
  converts both operands to `Lg`, runs it and normalises.  Semantics are exactly the old ones: Euclidean division,
  never-negative remainder, the low 128 bits for `toS`.
- Nothing outside the prelude touches the fields (they are private), so emitted code is unchanged.

## 4. Evidence

`CBackendCorpus.bigCases` (the reference-agreement corpus every target runs) gains cases at the `i64` boundary:
`MAX + 1`, `MIN - 1`, `MIN / -1`, `MIN % -1`, `MAX * MAX`, `3037000500 * 3037000500` (first square past `MAX`), a
negation of `MIN`, `(MAX + 1) - 1 == MAX` (canonical form), and comparisons across the boundary.  Measured effect:
docs/telemetry.md resize numbers in the WG-6865 report.
