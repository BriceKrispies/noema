# Memory model of the Rust translation (WG-6441)

The question: what does a Rust place, reference and pointer become in the kernel, which has values, no store, no
identity of a value and no mutation?

## The choice

**Values, with explicit rebinding.** A Rust local is a kernel variable. Assigning to a local, or to a field or an
element of it, builds a new value and rebinds the variable (`letE`; a projection assignment rebuilds with `case` and
`con`, or `arrSet`). There is no heap, no address, no aliasing in the translated program. A reference is not a pointer
and has no representation of its own:

| Rust | Kernel |
|---|---|
| `&T`, `T` free of interior mutability | the value of `T` |
| `&T`, `T` with interior mutability (`Cell`, `RefCell`, atomics, locks, `UnsafeCell`) | `Cell`, `RefCell`, `Ref`, `RefMut` with a closed content type: a cell id into the heap (below); `Rc`/`Arc` are the shared value. Atomics, locks, `UnsafeCell`, generic content (`type:cell-generic`): refused |
| `&mut T` | in-out parameter plus a static home (the place it borrows); a `&mut` from `RefMut::deref_mut` has the cell as home. A `&mut` a call derives from an argument (`get_mut`, `last_mut`, `iter_mut`, the entry API, the `Debug` builders) is the model's `(referent, back)`: `back` is kept and applied whenever the result is written; a struct built from `&mut` parameters holds the places they borrow. Shapes the analysis cannot place: refused (`call:returned-reference`, `place:mut-reference-alias`, `call:fnmut-argument`) |
| `*const T`, `*mut T`, `&raw`, pointer arithmetic, `transmute` | refused (`type:raw-pointer`, `rvalue:raw-pointer`, `place:deref-raw-pointer`, ...) |
| statics, thread-locals | refused (`item:static`, `rvalue:thread-local`) |
| `Box<T>`, `Rc<T>`, `Vec<T>`, ... | standard-library models (WG-6442); the translation only calls `rust.std.<path>` |

## Why

A shared reference to a type with no interior mutability is observationally its value: nothing reachable from it can
change while it lives, and Rust's rules forbid a `&mut` to the same place meanwhile. So `&T` as the value of `T` is
exact, not an approximation, and a function taking `&T` and a function taking `T` agree on every input. The condition
is the **Freeze rule**: a type is non-Freeze when it contains an interior-mutable cell, directly or through a field.
`World.nonFree` computes this as a fixpoint over the workspace's ADTs (recursive types converge). Type parameters are
assumed Freeze; a call that instantiates a Freeze-assuming item with a non-Freeze type is refused
(`call:instantiation-interior-mutable`), so the assumption is checked where it could fail.

The alternatives were a heap with addresses (an explicit store passed through every function) and in-out parameters.
A store makes every function effectful and every proof about a pure function a proof about a heap, which destroys the
## The hybrid and its boundary rule

Values and in-out for the Freeze and `&mut` part; an explicit heap for the rest.

* **Values / in-out.** A function with `&mut` parameters returns `(result, final value of each)`; the caller rebinds. A `&mut` local has a statically known home (the place it borrows) and writes through it. FnMut closures return `(result, env')` and the caller rebuilds the closure value. A body is translated this way only when the alias analysis (`analyseRefs`) places every `&mut`; otherwise it is refused by name.
* **Heap.** `Cell<T>`/`RefCell<T>` (closed `T`) are `u64` ids into `rust.heap`, a record with one array per content type found in the workspace (`Heap.lean`). A body that touches a cell, directly or through a callee (a world fixpoint, `heapBodies`), takes the heap as its last parameter and returns it as its last result component; the heap is a pseudo-local that is always live. A `RefCell` cell holds `(T, flag)`: 0 free, n>0 shared guards, -1 mutably borrowed. `borrow` fails with `already mutably borrowed: BorrowError` when the flag is negative, `borrow_mut` with `already borrowed: BorrowMutError` when it is not 0; dropping a guard releases it.
* **Boundary rule.** A place is on the heap side iff its type is non-Freeze (contains a cell). Everything reachable only through Freeze types and `&mut` with a known home is a value. References to cells are ids, so they can be copied and stored freely.
* **Why faithful.** Freeze data cannot change under a shared borrow, so value copies are indistinguishable. Everything that can change under sharing is a cell, and cells are the only aliased mutable state; threading the heap sequentially orders every access exactly as the program's evaluation order does, and the flag reproduces Rust's dynamic borrow check, including its panics.
* **Kernel gap.** There is no existential type, so a heap of generic-content cells cannot be typed; those are refused as `type:cell-generic`. A polymorphic heap would need a kernel proposal; none is made here.

No kernel change is needed.

## Panics, unwinding and drop

A panic is the kernel's `fail`: an assert terminator becomes `ite cond continue (fail ..)`. Cleanup and unwind blocks are
never entered: translated code observes only normal returns and failures, a stated assumption (no `catch_unwind`).
A drop is a no-op unless a `Drop` impl is reachable; then it is refused (`term:drop-impl`), because running user code at
a scope end needs the cleanup order the translation does not model.

## Integers

`Add`, `Sub`, `Mul` wrap (the rho release profile has overflow checks off, and the export is made with them off, so the
MIR never asserts overflow). The kernel's checked operations are used for the `*Unchecked` operators, which makes
undefined behaviour a failure (a refinement). `*WithOverflow` returns `rust.tuple.2[T, bool]`, the flag computed in the
unbounded integers. Shifts mask the amount; `ShlUnchecked` and `ShrUnchecked` fail out of range. Division and
remainder use the kernel's, which fail on zero and on `MIN / -1`, as Rust panics. Casts truncate or extend as the source
says, float to int saturates with NaN as zero. `usize` is `u64`, `isize` is `i64`. Each rule is stated once in
`IntRules.lean` and tested once per rule and width (`scripts/rusttranslate-rules.sh`, 79,217 cases, identical to Rust).
