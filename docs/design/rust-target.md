# The Rust target (WG-6501)

`Codegen.Rust` prints the code model (`Codegen.Code`) as safe Rust and conforms to the target contract
(`target-contract.md`). This note records what it prints, what it refuses, how it is compiled and how it is
checked. The mapping notes of `target-contract.md` section 7 are the design it follows.

## Constructs

The code model gained three families of value constructs (the decision of WG-6501, option (a) of the contract's
section 7): sums (`ty.sum`, `ex.mkSum`, `st.cases`, `decl.sum`), arrays (`ty.array`, `ex.mkArr`, `ex.arrLen`,
`ex.arrGet`, `ex.arrSet`, `ex.arrPush`) and, already present, records (`agg`). C does not list the new ids, so it
refuses them as `unlisted`; its output did not change (the valley's `valley.c` is byte-identical).

| construct | Rust |
|---|---|
| `ty.sint/uint 8..128`, `ty.float 32/64`, `ty.bool` | `i8..i128`, `u8..u128`, `f32`, `f64` (native) |
| `ex.bin add/sub/mul/shl/shr` | `wrapping_add/sub/mul/shl/shr` (shim; the model wraps, the shift amount is taken as `u32`) |
| `ex.bin div/rem` | `/` and `%`: Rust traps on zero and on `MIN / -1`, the model excludes both |
| `ex.conv`, `ex.sat` | `as` (truncating, extending, saturating float to int with NaN to 0) |
| `ex.bitcast` | `to_bits` / `from_bits`; two different widths are refused as `model.bitcast.width` (C too) |
| `ex.cmp ord/uno` | self-equality of each operand, evaluated once |
| records | `#[derive(Clone)] pub struct` |
| sums | `pub enum` behind an `Arc` (recursion needs no `Box`; a clone is a count) |
| arrays | `Arc<Vec<T>>`, updated in place when the array is the only reference (`Arc::make_mut`) |
| `st.cases` | `match` on the enum, binders bound from the fields |
| labelled blocks (`goto`, `branch`, `switch`) | `'__nm_d: loop { match __nm_bb { .. } }`; a single block with no jump prints straight |
| `st.loop`, `st.ite`, `st.sw` | `'l_<label>: loop`, `if`, `match` |
| `trap`, `unreachable`, array index out of range | a panic with exit code 101 |
| `ty.ptr`, `ex.load/offset/addr`, `st.store/copyBytes/zeroBytes`, `decl.data/externFunc/externData`, `host.*`, `prim.*` | refused by name: safe Rust has no byte-addressed memory, foreign code or host effect without an adapter |

Keywords print as raw identifiers (`r#match`). `self`, `Self`, `super`, `crate`, `_`, `main`, `std`, `core`,
`alloc`, the prelude and primitive type names are refused (`name.reserved`); the printer's own `__nm_` prefix is
refused (`name.printer-prefix`). The printed unit starts with `#![forbid(unsafe_code)]`.

## Toolchain

`rustc` 1.96.0 (ac68faa20 2026-05-25), host and target `x86_64-pc-windows-gnu`, pinned as a toolchain tree
(`codegen/toolchains/rustc-1.96.0-x86_64-pc-windows-gnu.tree.json`, 108 files, 506,549,337 bytes, key
`e884d42c6a0cdf8d14b255a9d773fa1d350653a4fedf87087a1fc54b38fef421`): rustc and its DLLs, the standard library of
the target with its start files and import libraries, and GNU `ld.exe` (the binutils of the mingw-w64 13.2.0 the C
target pins). It runs in the AppContainer with no network, in place in the staged tree, with 8 GiB and a wall
limit. The linker is GNU `ld`, not `rust-lld`: `rust-lld.exe` stops at startup inside the AppContainer with
"Permission denied" (also with no arguments), `ld.exe` links. No MSVC, no gcc driver and no host rustc is used.

Flags: required `--edition=2021` and `-Cpanic=unwind`; forbidden `-Cpanic=abort`, fast-math and fused-multiply
flags, `-Zunstable-options`, `-Ctarget-cpu=native`, `-Cno-prepopulate-passes`. Release is `-Copt-level=2
-Coverflow-checks=off`, debug `-Copt-level=0 -Coverflow-checks=on -Cdebug-assertions=on`; both use one codegen
unit, no debug information and the pinned target.

## Agreement

`NoemaTests.RustCorpus` is a code-model corpus: integer sweeps for every width, signedness and operation over a
pool of 51 operand patterns (wrapping, shifts, division, comparisons, conversions, saturation), float sweeps
(f32 and f64, ordered and unordered comparisons, conversions, bit casts, literals), control flow (blocks,
switches, nested labelled loops), recursion and function values, records, sums (lists, trees, options,
a zero sum), arrays (copy on write, nested). The operands arrive on standard input as hexadecimal words, so
`rustc` cannot fold them. The expected output is computed in Lean from independent arithmetic (`Int`, `Float`,
`Float32`), not from a model interpreter. Three trap modules (index out of range, `trap`, `unreachable`) expect
exit 101 and no output. `noema-rust-target-test --run` compiles each in the release and debug steps and compares.

## Lowering of store definitions (WG-6697)

`Codegen.Kernel` lowers the definitions a store holds (kernel terms, the ones the reference machine evaluates) to
`Codegen.Module`; `Codegen.Rust` prints it. The shape:

* **Types** are read from the program. `int` is `Ty.big` (unbounded, printed as a `Big` sign-and-limbs type in the
  generated prelude, no third-party crate); `bool` and `unit` are `uint 8`, `char` is `uint 32`, text is `Ty.str`, a
  function type is `Ty.clo`, a one-constructor type is a record, any other algebraic type a sum, instantiated per
  type arguments (a generic definition is lowered once per instance).
* **Terms** are lowered in A-normal form so that evaluation and failure order are the reference machine's. A `fn`
  is lambda-lifted (a function over its captured values and its argument, `mkClo` at the site, its own recursion
  rebuilt from the captured values). A `case` that rebuilds a one-constructor value with some fields unchanged is a
  record update (`recUpd`, Rust's `S { f: x, ..base }`).
* **Calls of several arguments** (WG-6867). A definition whose body takes `n ≥ 2` arguments at once (`fn a. fn b. ..`)
  gets a worker, `<instance>_u`, a function of the `n` arguments whose body is what lies under the `n` functions. A
  call that applies the definition to at least `n` arguments calls the worker; the curried instance is lowered only
  when something uses the definition as a value. The curried form allocated one closure per argument, and each closure
  held a second reference to the arguments before it, so an array passed down a call chain was shared at every level
  and every update of it copied it. Evaluating every argument before the call is the curried run: applying a
  definition to fewer than `n` arguments only builds a closure, which cannot fail. A fold whose function is such a
  definition applied to all but its last two arguments (`array.fold(f(A), Init, Xs)`) is a loop that calls the worker
  with the accumulator and the element, for the same reason (`lowerFoldCall`).
* **Moves at last use** (WG-6867). A variable read by a statement is printed `x.clone()`, since the value stays in the
  variable; when nothing reads that value afterwards the statement moves it (`x`). Arrays (`Arc<Vec>`) and sums are
  updated with `Arc::make_mut`, which copies only a shared value, so a clone made at every use turned every update of an
  array, a map (an association array) or a record holding one into a copy of the whole collection. Whether anything
  reads the value afterwards is liveness over the structured statements (`liveSts`; a loop is its fixpoint): a
  variable moves in a statement when it occurs once in what the statement evaluates itself and is not live after it.
  Rust's own check of moved values is the same liveness, so a wrong move is a compile error, never a silent change. A
  function printed as a jump dispatch clones as before.
* **Small functions** (`Codegen.Outline`). A definition that does something different for each of many constructors
  was one function: a `case` is one statement whose arms hold all of each constructor's code. Strata's rule-language
  evaluator was 188 KB with 6,031 locals; rustc took over twenty minutes on its crate at `opt-level=3` (nine to ten at
  1 and 2), crashed with debug information, and its frame held every arm's locals at once, so the emitted crates were
  built unoptimised and ran 3 to 80 times slower than the Rust they replaced. Every lowered function now goes through
  `Outline.split`: a function of more than `Cfg.maxNodes` (120) statements has each branch (an arm of `ite`, `sw`,
  `cases`, a default) of at least `Cfg.minNodes` (12) statements that can stand alone made a function
  `<function>_o<n>`, outermost first, and one made so is split again while too large; a function still too large after
  that (many small arms) has its branches of 3 statements or more cut. A branch stands alone when control leaves it
  only by completing or ending the program (no jump, no `ret`, no `brk` / `cont` of a loop outside it: an arm that
  continues a tail loop stays, its own branches are tried). Its parameters are the variables live at its head that it
  names, its result the one variable it assigns that is live after it (two: it stays); a branch that never completes
  is the call followed by `unreachable`. The meaning is unchanged: the same statements on the same values in the same
  order; the link name is the definition's, so failures and fuel are charged as before. `noema-rust-agree --outline N`
  cuts every function over `N` statements down to single statements, to check the outlining on the whole corpus.
* **Arms that are one computation** (`Outline.shareArms`). A source `_ -> e` reaches the kernel as one arm per
  constructor, each lowered on its own: Strata's `Expr.eq` was forty `cases` of forty arms. The largest group of at
  least two arms that bind no field they read and are the same statements up to their own fresh locals (`armKey`) is
  lowered once, as the `cases` default.
* **Locals in the narrowest block** (`Rust.placeLocals`). A local is declared at the head of the innermost block that
  holds every statement naming it, if it is dead there (no path from the head reads it first), else in the block
  around it: declared there without a value (`let mut x: T;`), since every read follows an assignment, which Rust's
  initialisation check, the same flow analysis, confirms. Only a local live at the head of the body keeps its zero.
  Each function's frame holds the locals of the branch it runs, a record or sum local no longer allocates a zero it
  never reads, and an arm's field that the arm never reads is not bound (no clone). A function printed as a jump
  dispatch declares its locals at its head as before.
* **Unsigned comparisons with zero** (`x < 0`, `x >= 0` and their mirrors on an unsigned type) print their fixed
  answer after evaluating the operand, so the emitted code has no `unused_comparisons` warning.
* **Machine indices** (`Kernel.machineIndex?`). A `str.byteAt`, `arrGet` or `arrSet` whose `int` index is `iToInt w x` (`w` of
  at most 64 bits) is checked in the machine word: `x as u64 >= len` holds exactly when `x` is negative or at or past
  the length, the same check and failure as through `int`. The library's searches (`std.unicode.range_find`,
  `lower_find`, `upper_find`, `fold_find`, `std.array.bsearch_go` behind `std.map` and `std.set`) count in `i64` for
  this, with no unbounded integer at all.
* **Texts only read are borrowed** (`Rust.withRefLits`). An operand of a text operation that only reads it (a length,
  a byte, a slice, a comparison, the right side of an append) that is a variable or a field not moved there is
  `x.as_str()`, not a clone of the `Arc` into a temporary (two atomic operations per read).
* **One body per curried definition** (`Kernel.lowerInstance`). A definition of `n ≥ 2` leading functions is lowered
  once, as its worker of `n` arguments (WG-6867); its curried form (used where the definition is a value or partly
  applied) is `fn x0. .. fn x(n-1). d x0 .. x(n-1)`, whose innermost function calls the worker. Before, the body was
  lowered twice (`_u` and `_l_N`), which doubled the code and the compile time of every such definition (Strata's
  `Selector::from_request`). A worker that is itself the curried applications (its body names an inner function)
  keeps the curried body.
* **Known function arguments** (`Kernel.knownArg?`, `getSpecial`, `lowerBeta`). A call of a definition of `n ≥ 2`
  arguments that passes a function known at the call site (a reference to a definition whose body is a function, or a
  `fn` whose free variables are all known; `closeE` makes it closed, reading the binders of a `case` arm from the
  scrutinee's type) calls an instance of the worker specialised to it (`<instance>_s`): the known parameters are not
  passed, and the callee's environment holds their closed terms (`Slot.known`). Applying one is a direct call of the
  definition's worker or the function's body (a beta reduction: each argument bound in order, a variable read in
  place, the function's own name a closure, `Slot.lam`, so a recursion is not unrolled); passing it on specialises the
  next callee the same way. A comparator was a curried closure, so every comparison of `std.array.sort` and every
  probe of `std.map.get` allocated a closure for the first argument and made two dynamic calls. A known argument is a
  value (it cannot fail or loop), so not evaluating it at the call is the same run. A definition has at most
  `maxSpecials` (64) such instances, a specialised instance calls its own definition specialised only with its own
  arguments (a recursion that builds a new function at each level calls the general worker), and a member of a merged
  tail-only cycle is never specialised. A specialised instance is placed with what uses it, as an instance at type
  arguments is. An `array.map` of a known function (`std.array.tabulate`) still calls it through its closure.
* **Moves into a `case` arm** (`Rust.armMoves`, `caseArmsMixed`). A `case` on a variable (or a field of one) that one
  arm still reads (it returns the value whole) does not move it, so it matched by reference and cloned the fields its
  arms bind: an arm that appended to such a field copied the array (a fold over `Some(a) -> Some(push(a, x))`,
  `None -> s` was quadratic). Each arm that binds a field and after which nothing reads the scrutinee now moves it:
  the statement matches the value in place to choose the arm (`C(..)`, binding nothing), and that arm matches the
  moved value by value (`Arc::unwrap_or_clone`), so its fields keep one owner. Rust's own check of moves confirms
  each one.
* **Library shapes for the targets** (`Noema.Stdlib`). `std.array.sort` is a top-down merge sort over index ranges
  of its input (`sort_go`, `merge_go`, in `i64`; the same comparisons in the same order as halving by slices, so the
  same result for any comparator), with no slice per level and no `std.array.range` per merge. `std.array.insert_at`
  pushes the element and moves the later ones up in place (`shift_in`), and `std.map.insert` reads the entries after
  its search, so an insertion into a map with one owner copies nothing (an insertion still moves the entries after
  it). `std.map.of_entries` and `std.set.of_array` sort once and keep the last (map) or first (set) of equal keys,
  and `std.json` objects collect their members and make the map once: `O(n log n)`, where inserting one by one
  copied the entries at every member.
* **Read-only texts are still passed by value.** A text argument is an `Arc<String>` moved or cloned into the
  callee (an atomic increment and decrement per call when the caller keeps it). Passing it as `&str` needs a borrowed
  parameter mode in the code model (it has no reference type), an interprocedural analysis of which parameters a
  callee only reads, and its consequences for tail loops (a parameter reassigned from a value the loop computes),
  closures and outlined arms; not done.
* **Straight-line functions are not split.** The outliner cuts at branches with one variable live after them; a long
  computation with no branch (Strata's `Selector::from_request` repeats one UUID normalisation, `lower_ascii` of five
  slices, dozens of times in one expression) stays one function. Splitting it needs either several results per
  outlined piece or sharing the repeated subexpressions; neither is done.
* **Failures** (`fail`, division by zero, checked overflow, out of range) are `st.fail` with the reference's message;
  the generated program prints the same `failed` outcome line and exits 10. `nm_entry` returns the outcome line of
  the root and the driver prints it.
* **Floats** follow the reference's NaN policy exactly (the first NaN operand quieted, the default NaN for an invalid
  operation, `f32`/`f64` conversions that keep sign and payload), written as bit operations so the compiler's
  constant folding cannot change a result.
* **Refusals before lowering** (`Codegen.Kernel.scan`, by construct id and definition): a reference to a definition
  the program does not have (`lowering.missing-callee`), a reachable hole (`lowering.hole`: a `fail` whose message
  starts `hole:`; `lowering.refused-body` for `refused:`, the convention of `reachableHoles` in
  `Noema/Lang/Gate.lean`), a host effect (`host.<op>`), a byte buffer (`kernel.ty.bytes`), a primitive the table does
  not list (`prim.fFma.*`, `prim.arrFoldK`, `prim.arrMapK`, byte-buffer primitives) and a closure as the result of the
  root (`lowering.result.closure`).

**Interim state: two lowerings.** C still takes the store through the IR route (`Noema.Compile`, the untyped
runtime-object backend) so its output stays byte-identical; Rust takes the typed lowering above. Moving C onto the
typed lowering is a follow-up.

**Agreement.** `NoemaTests.Agreement` is the shared harness: the reference run of a case, the comparison under a
target's hook, one corpus (`NoemaTests.AgreementCorpus`: the C backend corpus and 56 store definitions of the shapes
the first Eidovra slice needs). C (`noema-cbackend-test`) and Rust (`noema-rust-agree`) both run its cases.
`noema-rust-agree` lowers and prints every case in milliseconds; `--run` compiles each with the pinned rustc in the
sandbox and compares (heavy; `--debug` adds the debug step, `--only <text>` selects cases).

Known limits: host effects need the host adapter (WG-6581); byte buffers are refused until the target has a
buffer type.
