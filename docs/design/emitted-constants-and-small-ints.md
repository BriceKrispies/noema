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
pub fn NAME() -> R { __nm_konst(KEY, "NAME", NAME__nm_init) }
```

`__nm_konst` (in the runtime prelude, `Rust.konstPrelude`) looks the value up in one per-thread table,
`thread_local! { static __NM_KONST: RefCell<HashMap<__nm_KK, Box<dyn Any>, BuildHasherDefault<__nm_KH>>> }`, keyed
by the first 64 bits of the SHA-256 of the name (computed at emission, so the hash is the identity) and the name
itself (so a key collision cannot confuse two constants).  On a miss it runs `NAME__nm_init()` and stores a clone.
One table, not one `thread_local!` per constant (WG-7259): the kernel lowering now also hoists closed constant
subterms (docs/design/app-runtime.md 7.5), the Strata kernel has about 7900 of them, and a thread-local each raised
its debug build time by half.  No `unsafe`, `OnceLock` or `static mut` is used.

- Evaluated at first use, then kept.  A thread-local, because a value may hold an `Arc<dyn Fn>` (not `Sync`) and the
  host runs a program on one thread.  Every result type is `Clone` (an `Arc`, a scalar, a derived-`Clone` aggregate).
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
