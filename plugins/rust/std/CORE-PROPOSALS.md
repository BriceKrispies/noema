# Core primitive proposals from the Rust standard-library models (WG-6442)

Each proposal is a primitive the kernel does not have, that some std item cannot be modelled faithfully without. Evidence
is the census (`plugins/rust/std/census/std_items.json`, `calls` is the number of call sites in the code under study) and
the refusal list in `plugins/rust/std/models/99_refusals.nm`. Nothing here is implemented; every item is a one-way change
to the kernel and so is the owner's decision. Each option says what it costs and what it does to the evidence.

## 1. Float shortest-round-trip formatting (`Display`/`Debug`/`LowerExp` of `f32`/`f64`)

* **Blocked.** Rust prints a float as the shortest decimal string that parses back to the same bits (Grisu with a Dragon
  fallback in core). `{}`, `{:?}`, `{:.N}` and `{:e}` of a float all need it. Census evidence is partial: the formatting
  entry points show as `core::fmt::rt::Argument::new_lower_exp` (4 call sites, modelled as the argument wrapper only) and
  `new_display`/`new_debug` (2,754 and about 1,400 call sites, type of argument not in the census, so the float share is
  unknown). A census field recording the argument type of each `new_*` call would turn this into a number.
* **Option A, a kernel primitive** `f64.shortest : f64 -> str` (and `f32`): the exact digits and exponent of the shortest
  representation. Smallest change, verified against Rust over all seeded and edge values (subnormals, powers of two
  boundaries, `f64::MAX`). The kernel stays small; the proof obligation is the primitive's specification.
* **Option B, the algorithm as a model** (Ryu or Grisu with exact big integers) written in Noema. No kernel change, but
  slow on the reference machine (big-integer loops) and a long agreement surface. Feasible only if the unbounded `int` is
  fast enough; measure first.
* **Option C, refuse** floats in `fmt` and let the translation refuse any body that formats one.

## 2. Unicode tables (case mapping, `is_alphanumeric`, `Debug` of `str` and `char`)

* **Blocked.** `char::is_alphanumeric` (3 call sites), `str::to_lowercase` (1), `char::to_uppercase` (1). `Debug` for `str`
  and `char` (escapes, `Grapheme_Extend`, printable test) is not in the census as an item but is reached through every
  `{:?}` of a string.
* **Option A, tables generated from the oracle** into a model file (`Alphabetic`, `Numeric`, `Lowercase`, `Uppercase`,
  case-mapping ranges, the printable and grapheme-extend sets), compressed as range arrays. No kernel change; the tables
  are data and are checked against the real std over every scalar value in one agreement run (1,114,112 cases).
  Cost: a few hundred kilobytes of model data and a pinned Unicode version (the toolchain's).
* **Option B, a kernel `char` property primitive** reading a table built into the kernel. Smaller models, but the kernel
  carries data that changes with each Unicode version.
* Recommendation: option A; it needs no kernel change.

## 3. Layout query (`size_of`, `align_of`, `needs_drop`)

* **Blocked.** `mem::size_of` (12 call sites), `mem::needs_drop` (1). Also the hash-table model takes `size_of::<(K, V)>()`
  as an explicit argument today, because hashbrown chooses its bucket count from it.
* **Option A, the translation supplies the number**: it knows each type and emits `size_of@T` as a constant (a layout
  table keyed by type, computed from rustc's layout in the export). No kernel change, but the export must carry layouts.
* **Option B, a kernel `layout.size : type -> u64`** over the kernel's own types. Not the same numbers as rustc's (`Vec` is
  24 bytes in Rust, an `array` here), so it would answer for the wrong thing.
* Recommendation: option A; the question is about Rust's layout, so the Rust export is the only honest source.

## 4. Clock (`Instant`, `SystemTime`, `Duration` from time)

* **Blocked.** `Duration::as_nanos` (2 call sites) is arithmetic and could be modelled; the sources of time are not.
* **Option A, a clock capability** granted per run (scoped like the file kinds in `docs/SECURITY.md`): `now : unit -> u128`
  nanoseconds. Reads are effects, so the translation threads it like the heap.
* **Option B, refuse**: no model of a time source, only pure `Duration` arithmetic.
* Recommendation: model `Duration` arithmetic now (pure); the clock capability only when a program under study needs it.

## 5. Float rounding (`f64::trunc`, `floor`, `ceil`, `round`)

* **Blocked.** `f64::trunc` (1 call site). The kernel has `f.to_sat`/`of_int` conversions that lose the sign of zero and
  the exact value above 2^63.
* **Option A, kernel primitives** `f64.trunc/floor/ceil/round` (IEEE `roundToIntegral`). Exact, tiny, standard.
* **Option B, a model** by splitting the bits (`to_bits`, clear the fraction mask for the exponent). Exact, no kernel change,
  about forty lines; the agreement run covers it. Recommendation: B, unless more float items appear.

## Not core proposals

* `vec![..]` literals expand to `Box::new_uninit` and writes (462 call sites with `box_assume_init_into_vec_unsafe`). The fix
  belongs in the translation (WG-6441): lower the expansion to an array literal when it recognises the `vec!` pattern.
  Recorded in `plugins/rust/std/NAMING.md`, conflict 6.
* Cells, `RefCell`, atomics and `Mutex` are generated per workspace by the translation (its heap), conflict 4.
* Returned `&mut` is modelled in the (referent, back) encoding (`NAMING.md`, conflict 5); only `deref_mut` and `index_mut`
  stay the translation's place lowering.
* `HashMap::from_iter` and `HashSet::from_iter` reserve the iterator's `size_hint` lower bound, which fixes the table's
  capacity and so the iteration order. `Iter` carries no `size_hint`; modelling them exactly needs a lower-bound field on
  `Iter` (a change to every adapter) or the translation passing the hint. They are not modelled.
