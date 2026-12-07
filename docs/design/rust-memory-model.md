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
| `&T`, `T` with interior mutability (`Cell`, `RefCell`, atomics, locks, `UnsafeCell`) | refused: `type:ref-to-interior-mutable`, `rvalue:borrow-interior-mutable` |
| `&mut T` | refused: `type:mut-reference`, `rvalue:mut-borrow`, `call:mut-reference-argument`, `place:mut-reference-alias` |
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
reason to translate to a pure kernel. In-out parameters keep functions pure: a function with `&mut` parameters returns
its result paired with the final value of each, and the caller rebinds. That is the planned model for `&mut`. It needs a
static analysis of which `&mut` local aliases which place (borrow elimination), and refusals for the shapes that
escape (a `&mut` stored in a structure, returned, or captured by an FnMut closure). Until that analysis is written,
every `&mut` is refused by name rather than approximated. No kernel change is needed for either model.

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
