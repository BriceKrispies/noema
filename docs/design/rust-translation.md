# Translation rules from Rust MIR to Noema definitions (WG-6441)

A pure plugin (`plugins/rust/translate`, library `RustTranslate`, executable `noema-rust-translate`) that takes the
generic MIR bodies of an NMRX export (WG-6440, `plugins/rust/mir-export/FORMAT.md`) to kernel `DefDecl`s and `TypeDecl`s.
The memory model is in `rust-memory-model.md`; names, arities and the calling convention that the standard-library
models (WG-6442) must follow are in `plugins/rust/translate/NAMING.md`. A construct the rules do not cover is a named
refusal (`Refusal.names`), never an approximation: the body is not translated and the census counts the refusal.

## Rules

* **Types** (`Ty.lean`). Rustc's generic slots are kept (`Param i` is `tvar i`; lifetime and const arguments are `unit`).
  Integers and floats map to the kernel's; `()` is `unit`; tuples are `rust.tuple.N`; `!` is `rust.never`; `str` is `str`;
  `[T]`, `[T; N]` are `array T`; `&T` is `T` (Freeze rule); `fn` pointers and closures are arrows; ADTs are named
  `TypeDecl`s from the export's ADT records, or from a table for `Option`, `Result`, `Ordering`, `ControlFlow`,
  `Bound`, `Cow`, the range types and `PhantomData`.
* **Places** (`Body.lean`). A local is a variable; field, downcast, index and constant index read with `case` and
  `array` get, and write by rebuilding. A dereference of a shared reference is the identity.
* **Rvalues**. Use, repeat, shared reference, discriminant, aggregates (tuples, arrays, ADTs, closures), unary and
  binary operators for all 26 binary codes, and casts (`IntRules.lean`, one rule each). Unchecked and overflow-checking
  operators follow the model's integer section.
* **Terminators** (`Fn.lean`). Every reachable block is a definition `<body>::bbN` over the body's type parameters; its
  one parameter is the live-in locals (none: `unit`, one: itself, more: a tuple). Liveness is a backward fixpoint.
  `goto` and a fall-through are calls of the successor; `switchInt` is `ite` or `case` on the scrutinee; `assert` is
  `ite … fail`; `return` yields the value; `unreachable` fails; `drop` is a no-op; `call` is an application of a named
  definition (item, closure or fn pointer resolution).
* **Closures.** A closure value is `app (ref closureDef targs) env`; its definition takes the environment tuple
  then the arguments. `Fn` and `FnOnce` closures are translated; `FnMut` is refused (`type:closure-fnmut`).
* **Calls to the standard library** are applications of `rust.std.<unique_path>` (or the instance-specific
  `<name>@<types>` when the model library has one). The translation does not define them.

## Coverage over the 33 crates

`plugins/rust/translate/COVERAGE.txt` is the census, per crate and in total, with the count of each refusal in
occurrences and in bodies. Over all 33 crates and the fixture crate: 48,011 bodies, 45,772 translated, 2,239 refused with the standard-library models linked (46,142 of 47,964 before the models, when calls of the standard library were not yet typed); 214,593 definitions
emitted; 1,400 ADTs translated, none refused. Every body that is not translated has at least one named refusal. The
largest are dictionaries and returned `&mut` (`call:model-dictionary`, `call:returned-reference`, `place:mut-reference-alias`), interior mutability
(`type:ref-to-interior-mutable`, `rvalue:borrow-interior-mutable`, `call:instantiation-interior-mutable`), `FnMut`
closures, trait objects (`rvalue:cast-unsize-dyn`, `call:virtual`, `type:dyn`) and promoted constants.

What closes each group:

| Group | What closes it |
|---|---|
| `&mut` | in-out parameters plus alias analysis (memory model); no kernel change |
| interior mutability, `FnMut` | the same analysis extended to cells; a store model only if aliasing cannot be eliminated (kernel decision) |
| trait objects, virtual calls | dispatch through a vtable definition as exported; needs the exporter's trait-impl table closed over the workspace |
| `const:promoted` | the exporter does not emit promoted bodies (FORMAT.md has no record for them); closing it needs an export change (WG-6440's format) |
| `const:pointer`, `const:indirect` | allocation graphs; needs the pointer model |
| `type:fn-item-std`, `call:generic-unresolved`, `type:std-adt-shape` | more standard-library shapes and models (WG-6442) |

## Evidence

* **Rule level** (`harness/rules.rs`, `Rules.lean`, `scripts/rusttranslate-rules.sh`). Rust computes the expected
  result of every integer rule at every width over edge values (0, 1, 2, MAX, MAX-1, MIN, MIN+1, halves, -1, powers
  and shift boundaries); the rule expression is evaluated on the reference machine. 79,217 cases, identical output.
  Rules covered: wrapping add/sub/mul, with-overflow, unchecked, shifts (masked and unchecked), div/rem including panics,
  `cmp`, `lt`, `le`, integer casts between all ten widths, bool, char, `u8 as char`, float to int saturating, int to
  float.
* **Per function** (`harness/gen_harness.py`, `Corpus.lean`, `scripts/rusttranslate-agreement.sh`,
  `harness/AGREEMENT.tsv`). 217 translated non-generic functions of the workspace and the fixture crate (arithmetic, bit and alignment
  helpers, string helpers, `&mut`, cells, closures that write their captures, returned `&mut`) with 10,306 fixed-seed cases, the standard-library models linked (edge classes plus seeded random values),
  run as built by Rust (a patched copy of the workspace, function bodies untouched, wrappers appended) and on the
  reference machine under the sandbox. Identical output on every case. The run found two bugs in the test stand-ins
  for standard-library items (a strict boolean `and` reading past the end of an empty string, a prefix test before the
  length test); they are fixed, and they are stand-ins only (`StdStandIn.lean`), to be replaced by WG-6442's models.

Limits: the corpus is the non-generic functions with scalar and `&str` signatures whose callees translate; generic and
`&mut` functions are outside it until their refusals close. The string stand-ins handle ASCII white space only.

## What a program reaches (WG-6519)

`noema-rust-translate reach OUT ENTRIES FILE.nmrx...` (`RustTranslate/Reach.lean`) computes the bodies a program
reaches from its entries (comma separated unique paths; a path written `!path` is a body the run never enters, and the
command names any reached body other than an entry that calls one). The MIR is generic, so the reach is rapid type
analysis: direct calls, closures built, function items used as values, constants, promoted constants and statics read;
dispatch (`virtual` and `generic` calls, function items of trait methods) to the implementations for the types the
reached bodies mention (blanket implementations always, trait defaults as well); the bounds of a standard-library
callee instantiated by the call (`<[T]>::sort` with `T = Key` reaches `Key`'s `Ord` and its supertraits); an unsizing
cast to `dyn Tr` reaches the implementations of `Tr` and its supertraits for the source type; a drop reaches the `Drop`
implementations of the types it drops. The result is an upper bound for one run, exact for direct calls. `OUT.tsv`
lists every reached body with its status under the rules, its refusals and the body that first reached it.

The export the reach runs on must contain the program's entry: nyn's driver is the `nyn` package (`apps/nyn`, a
library and a binary crate), exported beside the 33 compiler crates at the commit that wrote the NMIR being compared.
