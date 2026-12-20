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
* **Runtime check operands** (WG-7290). The NMRX header supplies the boolean value of
  `RuntimeChecks::OverflowChecks`. The other two operand tags identify a setting whose
  value is absent from the export. They give `rvalue:ub-checks-unrecorded` or
  `rvalue:contract-checks-unrecorded` until the exporter and wire format carry those settings.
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
  `harness/AGREEMENT.tsv`). 246 translated non-generic functions of the workspace and the fixture crate (arithmetic, bit and alignment
  helpers, string helpers, `&mut`, cells, closures that write their captures, returned `&mut`, `Into` through instances) with 11,831 fixed-seed cases, the standard-library models linked (edge classes plus seeded random values),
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

### The entry, the inputs and the effects of nyn's NMIR path (owner decisions, 2026-12-07)

**Entry.** The translated program starts at the function that compiles sources to NMIR, below the CLI driver, and not
at `nyn::main`. The entry set (`out/reach/entry-nmir.txt` in the worktree) is:

- `nyn::compile::resolve`: it finds and reads the package's sources;
- `nyn::compile::declare`, the `nyn_build::request` builders `build_resolved` uses, and `nyn::compile::compile_program`:
  together these make the request and run `nyn_build::BuildApi::program_on` / `report_on`;
- `nyn_build::BuiltProgram::nmir`: it encodes the module;
- the executors: `nyn::schedule::Pool` and `nyn_kernel::Sequential`.

Out of scope, because Noema replaces them:

- Probing clang and gcc (`nyn::llvm::find`), the shader tool, the experiment host, the link step and the C objects.
- The LLVM backend. `nyn_llvm::LlvmApi::module` is never entered. The NMIR path reads it only for its refusals: a
  module it refuses means no NMIR. That is an explicit input, *the LLVM module refuses nothing*, which holds for every
  build the oracle wrote NMIR for.

**Inputs with stated values.** Everything else outside the program that the NMIR path still reads becomes an input,
stated per run:

- environment variables (`std::env::var`/`var_os`, read by `nyn::inputs::read_environment`,
  `nyn::compile::base_search_roots`, and the tracing switches in `nyn_checking` and `nyn_lowering`, which are unset);
- the working directory (`std::env::current_dir`);
- path canonicalisation (`std::fs::canonicalize`: the stated map from each path the run names to its canonical form);
- the worker count (`std::thread::available_parallelism`);
- clocks (`std::time::Instant::now`). Only the telemetry spans read a clock, and the clock never reaches the NMIR.

**Effects with explicit authority.** The NMIR path performs only these effects, and only with the authority shown:

- reads under the source root (`read_to_string`, `read_dir`, `metadata`, `symlink_metadata`, `is_file`, `exists`);
- one write, the NMIR file;
- diagnostics written to stderr.

**Threads.** Scoped threads (`std::thread::scope`, spawn, join, the `WorkCursor` atomic, the `OnceLock` slots of
`map_indexed`) get a real model in WG-6544. The NMIR must not depend on the schedule: WG-6544 proves this, or
establishes it by agreement where no proof is reachable yet. Until then the pool runs through that model's sequential
schedule for testing, and that is not the accepted answer.

**sha2 and digest** are ingested from source like the workspace crates. `cpufeatures`' check was to be answered with
*no SHA extensions*, an explicit input. That is superseded: `compress256` is a model of both backends, and the check is
not reached (see "The pointer casts of `block_buffer` and `sha2`" below).

Reached from this entry at rho 51a5f328b, before sha2 and digest are ingested:

| Measure | Bodies |
|---|---|
| Reached | 37,607 |
| Translated | 35,851 |
| Refused | 1,756 |

`nyn::main` cut to its build arm reached 40,689 bodies, 2,115 of them refused. The effect-item refusals fell from 191
bodies to 57, and every one left is one of the inputs or effects listed above.

To ingest sha2 and digest from source, cargo must run the exporter as `RUSTC_WRAPPER` and not as
`RUSTC_WORKSPACE_WRAPPER`, so that it also sees crates from the registry. The crates are then listed in
`NOEMA_WORKSPACE_CRATES`: sha2, digest, block_buffer, crypto_common, generic_array, typenum, cpufeatures and cfg_if.

With those crates included, the reach from the entry above grows:

| Measure | Bodies |
|---|---|
| Reached | 38,310 |
| Refused | 2,239 |

The new bodies come from two places:

- `nyn::content` digests the sources it reads, through `nyn::artifact_digest`, inside `resolve_program`;
- `nyn::frame_descriptor::hex` digests through the experiment host's reader.

`generic_array` accounts for 427 of its 430 bodies refused as `type:adt-refused`. `GenericArray<T, N>` stores
`<N as ArrayLength<T>>::ArrayType`, a projection that typenum's type-level numbers resolve only at a concrete `N`. Its
iterator and builder use raw pointers and `MaybeUninit`. The cpufeatures answer reaches the translation as the static
`sha2::sha256::x86::shani_cpuid::STORAGE`, an `AtomicU8`.

### Closing refusals on the NMIR path

The dictionary refusals were closed first, then the getter rule. Each rule is stated once in `plugins/rust/translate/NAMING.md`.

| Step | Refused on the NMIR reach (of 38,310) | `call:model-dictionary` | `call:returned-reference` |
|---|---|---|---|
| sha2 and digest ingested | 2,239 | 574 | 274 |
| Heap-threading dictionaries, more bounds, ranges as iterators, std fn items as values | 1,673 | 121 | 274 |
| Field getters of lifetime-generic types | 1,599 | 121 | 198 |
| In-place iterators of `Option<&mut T>` and `IterMut::zip`; getters of a `&mut` field (`arena_mut`); `scan` state in-out; `str::get` and `concat` dictionaries | 1,459 | 117 | 81 |
| The silent type errors made refusals (in-out pure iterators lifted to the heap, heap-threading fn pointers) | 1,557 | 117 | 81 |
| A dead in-out iterator's final state dropped; fn-pointer types that thread the heap | 1,460 | 117 | 81 |

Two sets of checks back these rules:

- **Standard-library helpers:** 2,966 agreement cases against the real std methods, all equal. They cover:
  - the new helpers: Join, Sum, FromStr, LowerHex/UpperHex and IntoIterator;
  - the lifted `@heap` dictionaries, whose cases fix the order in which the closures write.
- **Translator:** the per-function agreement includes fixtures for each new rule.

Typechecking the whole export after the first three rows gives 391 ill-typed definitions, down from 501.

Two of the remaining type errors were whole classes, which the typechecker had been reporting while the reach counted
the bodies as translated:

- a pure iterator passed in-out to an `@heap` model (`iter.any(|x| ..)` with a closure that uses a cell) came back as an
  `IterH`, which the iterator's local cannot hold;
- a function that threads the heap stored in a function-pointer table (the `STEPS` and `HANDLERS` dispatch tables) had a
  type the pointer's pure signature did not match.

Both are now named refusals first, then translated:

- the iterator's final state is dropped when nothing reads the iterator after the call;
- a function-pointer type that some heap-threading function is stored in threads the heap, found to a fixed point with
  the bodies that call through such pointers (`World.withHeapPtrs`), and a pure function stored in one is wrapped.

Typechecking the export after all rows gives 129 ill-typed definitions. The full standard-library agreement run after
these rules: 34,349 cases over 1,001 models, all equal to the real std.

The returned-reference refusals left are led by `generic_array`'s `deref_mut` (the sha2 path below),
`Option::and_then` with a closure that returns a reference, the workspace `storage::get_mut`, and `index_mut` with a range.

**sha2's type-level ADTs: one translation per concrete instantiation (owner decision, 2026-12-07).**

- `GenericArray<T, N>` stores `<N as ArrayLength<T>>::ArrayType`. That projection resolves only at a concrete `N`.
- Such an ADT, and the bodies that mention it, are translated once for every concrete `N` the program reaches; kernel
  type-level functions are not added. If this hits a wall, kernel type-level functions are proposed, not built.
- generic_array's iterator and builder reinterpret the layout through raw pointers and `MaybeUninit`. They become
  trusted-base objects with a stated evidence class, backed by agreement tests against the Rust crate.

**The mechanism for one translation per instantiation: monomorphised instances from the exporter (owner decision,
2026-12-07).**

- The exporter also emits rustc's monomorphised instances of the generic items reached from concrete call sites, in an
  additive NMRX section: the instance's MIR with its arguments substituted and its projections normalised, keyed by the
  item and its arguments. The translator names an instance body `<path>@<arguments>` and calls it where the polymorphic
  body had an unresolved call. The translator does not resolve traits or projections itself.
- `GenericArray<T, N>` is `array T`, as `[T; N]` is. Its unsafe methods (`as_slice`, `from_slice`, the builder, its
  `IntoIter`) are trusted-base models with a stated evidence class, backed by agreement tests against the generic_array
  crate.

**What the instances did (NMRX v4).** The exporter writes 4,200 instances over the workspace. A generic item uses them
only when its polymorphic translation cannot work (an unresolved call other than a closure call, or a local of an
alias type, to a fixed point over its callers; `plugins/rust/translate/NAMING.md`). Every other generic item keeps its
polymorphic definition, so the closure-bound convention and the dictionaries are unchanged. The exporter also writes
every body with its opaque types revealed and its parameter-free projections normalised (`TypingEnv::post_analysis`).
Inside an instance, `<&str as Into<String>>::into` needs `From<&str> for String`. Such a `From` at standard types is
now the impl's model, found by its readable path.

| Measure on the NMIR reach | Before | After |
|---|---|---|
| Refused bodies | 1,463 | 1,205 |
| `call:generic-unresolved` | 192 | 42 |
| `type:assoc-projection` | 120 | 65 |
| `type:adt-refused` | 457 | 391 |

Where the remaining `call:generic-unresolved` bodies come from:

- generic items that the entry list names directly as heads, which reach their polymorphic bodies;
- drop glue and trait-object paths into generic_array and digest.

Where the remaining `type:assoc-projection` occurrences come from:

- 58 of the 96 are `<T as ToOwned>::Owned` in the signatures of standard-library fn items used as values (`map(str::to_owned)`);
- 23 are `Iterator::Item` in such signatures.

`type:adt-refused` is led by `GenericArray`, which becomes `array T` next (below).

A standard-library fn item used as a value whose model takes more parameters than the item's signature (a trait item
such as `Into::into`, whose model takes the `From` dictionary first) is now refused (`const:fn-item-std-value`). It
used to be a silent type error: `.map(Into::into)` inside `host::Command::new`'s instances. Typechecking the whole
export, instances included, gives 128 ill-typed definitions. One of them is new: the instance twin of `effect_replay::replay`,
which is ill-typed in its generic form as well.

The checks on this export:

- every blob decodes and re-encodes to identical bytes;
- `verify_blob.py` passes;
- two exports give identical bytes;
- the graph's round trip is identical except for four crates whose item keys collide (WG-6570).

**`GenericArray` as `array T`, a library of the trusted base.** The export classes `generic_array` as a model crate
(`NOEMA_MODEL_CRATES`, FORMAT.md section 7): its items are library models like the standard library's, and its generic
items get no instances. `plugins/rust/std/models/96_generic_array.nm` models what the program calls: `deref`,
`as_slice`, `clone`, `Default::default`, `from_slice` and the `From` conversions between `[T; n]` and
`GenericArray<T, Un>`. `deref_mut` is the place it borrows, as `Vec::deref_mut`. The length that Rust carries in the
typenum type `N` is passed to the models that need it as a `u64` read from `N`; a generic item that calls such a model
at a parametric `N` uses its instances. The rules are in `plugins/rust/translate/NAMING.md` ("generic_array").

Evidence:

- the models: 430 agreement cases against generic_array 0.14.7 itself (`harness/specs_generic_array.py`), all equal,
  90 of them panics of `from_slice` at a wrong length;
- the translation: fixtures `ga_default_write` and `ga_roundtrip` (the length from `N` through a generic item's
  instance, `deref_mut` and indexing through it, `from_slice`, `clone`, both `From` directions, `as_slice`); the
  per-function agreement is now 248 functions, 12,071 cases, all equal.

| Measure on the NMIR reach | Before | After |
|---|---|---|
| Reached bodies | 36,724 | 36,226 |
| Refused bodies | 1,205 | 841 |
| `type:adt-refused` | 391 | 16 |
| `call:generic-unresolved` | 42 | 39 |

The reach is smaller because generic_array's own bodies (its `From` impls for every length, its iterator and builder)
are models now, not bodies. 40 bodies of sha2, digest, block-buffer and typenum stay refused; on the path the program
runs these are:

- `digest::core_api::wrapper::CoreWrapper` (13 bodies), whose `buffer` field is
  `BlockBuffer<T::BlockSize, T::BufferKind>`: an ADT with projections in its declaration, which needs the projections'
  values at each concrete `T`;
- `block_buffer`'s `split_blocks` and `sha2::compress256`, which cast a byte slice to a slice of blocks by pointer;
- the cpufeatures check (`shani_cpuid`'s static `AtomicU8`), to be answered as the input *no SHA extensions*;
- `sha2::sha256::soft::compress` and `finalize_variable_core`, refused for in-out and returned-reference shapes.

The rest are polymorphic bodies reached only through trait objects and `Clone`/`Debug` impls that the reach
over-approximates.

**ADTs whose declaration names associated types (NMRX v5).** The exporter now writes, for every closed type of a
workspace ADT whose declaration names associated types of its parameters, the values rustc normalises those
projections to (FORMAT.md 5.9). The translator makes each such projection, an alias slot, an extra type parameter of
the ADT and fills it from the record; it resolves no trait itself (`plugins/rust/translate/NAMING.md`). A version-4
blob is refused by name. `CoreWrapper<CtVariableCoreWrapper<Sha256VarCore, U32, OidSha256>>` is the type that needed it:
its instances (`new`, `update`, `finalize_into`, `default`) now translate.

| Measure on the NMIR reach | v4 | v5 |
|---|---|---|
| Refused bodies | 841 | 833 |
| `type:adt-refused` | 16 | 0 |
| Ill-typed definitions | 128 | 128 (the same set) |

The checks on the v5 export:

- seven projection records over the workspace (one in `nyn`, six in `sha2`), none unnormalisable;
- every blob decodes and re-encodes to identical bytes, and `verify_blob.py` passes;
- two exports give identical bytes;
- the graph round trip is identical except for the four crates of WG-6570.

The translator agreement on the v5 export, with a fixture whose ADT names an associated type of its parameter
(`slot_projection`): 249 functions, 12,191 cases, all equal (`plugins/rust/translate/harness/AGREEMENT.tsv`).

**The pointer casts of `block_buffer` and `sha2` (model items).** Two workspace items reinterpret a byte slice as a
slice of blocks by pointer: `Eager::split_blocks` and `sha2::sha256::compress256`. Rather than general pointer support,
the export names them in `NOEMA_MODEL_ITEMS` (FORMAT.md section 7), the item-level form of `NOEMA_MODEL_CRATES`. They
are models of the trusted base, in `plugins/rust/std/models/97_sha2.nm`:

- `split_blocks` reads its block length from the typenum argument;
- `compress256` is the SHA-256 compression function of FIPS 180-4.

Every other item of the two crates is still translated from source. `plugins/rust/std/harness/specs_sha2.py` checks
both models against the crates themselves: 67 cases, all equal. The `compress256` cases call sha2's own `compress256`,
whichever backend it picks at run time.

With `compress256` a model, sha2's runtime backend choice is no longer reached: cpufeatures' SHA-extension probe, and
the `soft` and `x86` backends. Both backends compute the same function, so the "no SHA extensions" input the plan
expected would decide nothing, and none is needed.

The stated assumption is that the `compress256` model replaces both backends, which compute the same function. It is
written in the model's header too. On the machine that ran the 67 agreement cases (an Intel Core i7-8700K),
`shani_cpuid` is false: the CPU has no SHA extensions (checked with cpufeatures 0.2.17 and
`is_x86_feature_detected!("sha")`). So the crate used the `soft` backend in those cases, and the agreement does not
exercise the SHA-extension backend.

NMIR reach: refused 833 to 826. What is still refused on the hashing path:

- `block_buffer`'s `digest_blocks` and `digest_pad`, which use `index_mut` with a returned reference;
- `len64_padding_be`, which takes an `FnMut` argument;
- `sha2`'s `finalize_variable_core`, through `ChunksExactMut` and `zip`.

**Effects and inputs on the NMIR path (owner decision, 2026-12-07; no kernel change).**

- Every translated function carries its exact effect set on its innermost arrow, computed to a fixed point over the
  call graph (as the bodies that thread the heap are).
- A standard-library model given an effectful closure uses its `@eff` variant, which `harness/lift.py` generates with
  the program's full effect list; a function with fewer effects is wrapped up to that list where it is passed.
- The stated inputs (environment variables, the working directory, the canonicalize map, `available_parallelism`, the
  clocks) are a read-only part of the threaded heap. Implemented: the heap's last field is an `Inputs` value (`plugins/rust/std/models/89b_inputs.nm`), and the
  items that read an input take it as their last argument (`plugins/rust/translate/NAMING.md`, "Heap threading").
  Environment names are compared without ASCII case, as Windows compares them; `env::var` and `var_os` agree with
  std on that (`harness/specs_inputs.py`). A path missing from the canonicalize map is not found (os error 2).

### Threads (WG-6545)

The worker pool (`nyn::schedule::Pool::run`, `nyn_kernel::schedule::map_indexed`, `WorkCursor::take`) is translated
onto the scoped-thread models of `docs/design/rust-threads.md` (`plugins/rust/std/models/96_threads.nm`). No kernel
change.

**Which bodies run on a thread.** `World.withThreads` seeds the closures passed to `std::thread::Scope::spawn` and every
`dyn Fn + Sync` value, then follows the calls of those bodies to a fixed point. It stops at:

- the initialiser of `OnceLock::get_or_init`, which runs as one step (below);
- the `core::ops::function::` items, and closures called through a type parameter;
- closures that are only made, not called, in a thread body.

The bodies found are the thread bodies (`World.thrBodies`).

**The thread form.** A thread body is translated a second time in continuation-passing form, named `<path>@thr`. Its
type is `A1 -> .. -> An -> (R -> Thr Heap unit) -> Thr Heap unit`, where `Thr` is the models' `rust.std.h.Thr`. A closure
that runs on a thread has only this form. A named function keeps its direct form as well, for its callers outside
threads.

- Each block is one atomic step on the heap: `ThStep (fun heap => ...)`.
- A jump, or the return to the continuation, ends the step with `Some (next, heap)`.
- A call of a thread computation ends the block's step. The rest of the block becomes the callee's continuation, so
  each block holds at most one such call.
- `Mutex::lock` gives `None` (blocked) while the mutex's flag is set. `OnceLock::get_or_init` in a thread gives `None`
  while another thread is initialising the lock (the lock is `OnceSt`: empty, busy or full).
- `Scope::spawn`, `ScopedJoinHandle::join` and a nested `std::thread::scope` are the `@thr` models.
- `for` over an iterator inside a thread body uses `Iterator::for_each@thr`.

**How it meets the direct code and the heap.**

- `std::thread::scope` called from a body outside every thread becomes `std::thread::scope@main`. Its schedule argument
  is the run's stated schedule: the sixth field of the heap's `Inputs` (`rust.std.h.inputs_schedule`, empty unless the
  run states one). The scope runs all of its threads to the end under that schedule.
- A `dyn Fn + Sync` value is a thread computation. When it is called, or passed to a direct-style function, outside
  every thread, it runs to its end on the calling thread (`thr.run_main`). The sequential branch of `Pool::run` and
  `Sequential::run` take this route.
- The heap is the threads' shared state. Every cell operation in a thread step uses the same heap accessors as the
  direct code, so an atomic, a `Mutex` or a `OnceLock` is a cell like any other (docs/design/rust-memory-model.md).
- A closure that runs on a thread takes its captures by value, or by reference to cells. It gives nothing back through
  its environment. A thread closure that captures a `&mut` is refused (`call:thread-inout`).

**Effects.** A thread body that performs host effects is refused (`call:effect-thread`), and so is an effectful closure
made a `dyn Fn` (`rvalue:effect-dyn-fn`). The reason is that `thr.can` decides whether a thread can move by running its
step, so an effect inside a step would run more than once. Two `map_indexed` instances on nyn's path are refused for this
reason: the tasks of `declare::{closure#5}` and `attempt_all`. The route proposed for them is an always-enabled step
constructor that holds an effectful action, together with a `dyn Fn + Sync` type that carries the program effect list.
It changes `96_threads.nm` and the schedule theorems, not the kernel, and needs the owner's decision first.

**Assumptions** (in addition to those of docs/design/rust-threads.md):

- An initialiser passed to `OnceLock::get_or_init`, and a closure called through a type parameter, runs as one step of
  its thread. This is exact when it touches no shared state except its own slot, or only state whose operations
  commute. It extends "tasks write only their own slot".
- Generic cells are monomorphised at closed instantiations (`type:cell-generic` is closed for nyn's path by the
  instances `World` collects). The generic bodies are not reached.

**Evidence.**

- Agreement fixtures (`harness/fixtures/src/lib.rs`): a scoped spawn and join, a `fetch_add` work cursor, `OnceLock`
  slots filled by a pool and read back in order, and a `Mutex` counter. `corpus-run` runs a body that reaches
  `scope@main` under four schedules: the sequential one, all ones, alternating, and a seeded xorshift. If the four
  answers differ it prints `SCHEDULE-DEPENDENT`, which cannot equal the Rust side. The Rust side runs on real threads.
- Full translator agreement on this branch: 12,799 cases compared, 0 disagreements. The 4 thread fixtures account for
  383 of them, and every thread fixture ran under all four schedules. The std harness also agrees on the thread models
  (49 cases) and the inputs models (36 cases).
- NMIR reach: 36,241 reached and 778 refused, against 36,196 and 783 before. `Pool::run`, `WorkCursor::take` and 8 of
  the 10 `map_indexed` instances translate. The 2 instances left are the effectful ones above. Of the 59 ill-typed
  definitions on the reach, none is a thread or schedule definition.
