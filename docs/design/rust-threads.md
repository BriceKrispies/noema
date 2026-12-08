# Rust scoped threads (WG-6544)

nyn's compiler runs part of its work on a worker pool: `nyn::schedule::Pool::run` opens `std::thread::scope`, spawns
`min(workers, count)` threads, and each takes indices from a `WorkCursor` (`AtomicUsize::fetch_add`) until they run
out. `nyn_kernel::schedule::map_indexed` stores each index's answer in its own `OnceLock` and reads the slots back in
index order. Telemetry numbers threads with a `thread_local!` initialised from an atomic counter, and the pipeline's
staging uses a `Mutex` per unit. Noema models these as real threads, not as a fixed sequential order (owner decision).

## The model

The kernel is pure and deterministic, so nondeterminism is an explicit input (docs/VISION.md). Here that input is the
schedule.

* **Threads** (`plugins/rust/threads/RustThreads/Sched.lean`). A thread is a resumption `Thr S` over the shared state:
  it is done, takes one atomic step on the state (or is blocked), spawns a child into a scope, opens a scope, waits
  for a scope's threads, joins a thread, or asks for its own id. A configuration is the state and the threads. `Step`
  moves any one thread that can move. The semantics of a program is the set of its interleavings: the `Steps`
  sequences that reach a `Terminal` configuration, where every thread has finished.
* **Scope join on exit.** `scope body` runs `body` with a fresh scope id and then waits for that scope. The wait moves
  only when every thread spawned into the scope has finished (`wait_joined`), so a scope cannot return before its
  threads are joined. `join_joined` states the same for `ScopedJoinHandle::join`.
* **The schedule.** `run fuel sched cfg` follows one interleaving: move k runs the enabled thread at position
  `sched[k] mod (number enabled)`, or the first one once the schedule runs out. `run_sound`: what `run` reaches is an
  interleaving. `run_complete`: every interleaving is reached by some schedule. `sequential_admissible`: the empty
  schedule, which always runs the first thread that can move, is one admissible interleaving.
* **Primitives** (`RustThreads/Sync.lean`). Code inside a thread is in continuation-passing style (`M S A`). Each
  operation on shared state is one atomic step on its object's cell, located by a `Lens` into the translation's heap
  (docs/design/rust-memory-model.md):
  * `AtomicUsize::{new, fetch_add, load, store}` (and the `u32`, `u64` and `bool` forms) act on the value in the cell.
  * `OnceLock` has three states: empty, busy (a thread runs the initialiser) and full. `get_or_init` blocks while the
    lock is busy.
  * A `Mutex` cell is the value and a lock flag. `lock` blocks while the flag is set; the guard's `deref` and
    `deref_mut` read and write the value; dropping the guard clears the flag.
  * `thread_local!` with `LocalKey::with` is a table from thread id to the thread's value, filled on each thread's
    first use.

The same model is written in the model language in `plugins/rust/std/models/96_threads.nm`:

* `thr.run` transcribes `run`, and `thr.move` transcribes `stepAt`.
* Each `@thr` item is the continuation-passing form, used inside a thread.
* Each `@main` item is the form called from code outside every scope. `std::thread::scope@main` takes the schedule
  as an argument and runs the scope's threads to the end.

## Assumptions

* **Sequential consistency.** Atomic operations are SC at the granularity of the synchronisation operations, and the
  orderings (`Relaxed`, `Acquire`, ...) are ignored. Safe Rust is data-race-free, and every atomic on nyn's path is
  used on one location only: the cursor, the thread counter and the telemetry switch. For these uses, `Relaxed` gives
  the same results as SC, because the modification order of a single location is total and `fetch_add` is a
  read-modify-write. A program that coordinates through several `Relaxed` locations may have outcomes this model does
  not have.
* **Panics.** A panic is the kernel's failure of the whole program, so a lock is never seen poisoned.
* **Tasks write only their own slot.** `map_indexed`'s task for index `i` produces `f i` and touches no other shared
  state. This holds for nyn's uses: each task is a pure function of its index.
* **The cursor does not wrap.** The cursor grows by at most `workers + count`, far below `usize::MAX`.

## Schedule independence: a Lean theorem

The independence of `map_indexed` over the pool from the schedule is a **Lean theorem**, not an agreement run
(`plugins/rust/threads/RustThreads/PoolProof.lean`, with no `sorry`; checked by `lake build` and `lake exe noemaaudit`).
It covers every worker count and every index count, for any task `f`:

* `Pool.schedule_independent`: every interleaving that reaches a terminal configuration leaves the slots
  `[some (f 0), .., some (f (count - 1))]`.
* `Pool.every_schedule_answers`: for every schedule, `run` ends without deadlock, and with that answer. Termination is
  proved by a measure that falls at every move, and deadlock freedom by showing that a configuration in which no
  thread can move has every thread finished.
* `Pool.sequential_answer`: the sequential schedule gives the same answer.

The theorems depend only on the axioms `propext`, `Classical.choice` and `Quot.sound`.

## Agreement with real threads

`plugins/rust/std/harness/specs_threads.py` checks the model-language transcription against the real std running on
operating-system threads, with 49 cases:

* `map_indexed` over `Pool` for workers 1..4 and count 0..8;
* a scope adding to an atomic counter with joined handles;
* a Mutex counter;
* `thread_local!` numbering.

Each case runs the Rust program four times and the model under four schedules. A case agrees only if all eight
answers are equal. Run it with `plugins/rust/std/harness/run.sh --only thread::`. This checks the transcription; the
independence result itself is the theorem above.

## What the translation needs

Translating `Pool::run`, `map_indexed` and `WorkCursor::take` onto these models (WG-6544's remaining criteria) needs:

1. **A threaded body mode** in `plugins/rust/translate`. Bodies reachable from a spawned closure are translated to
   `@thr` (continuation-passing) form; a call of `std::thread::scope` from direct-style code becomes
   `std::thread::scope@main` with the schedule as an argument.
2. **Generic cells.** `map_indexed`'s `OnceLock<T>` is refused as `type:cell-generic`. The chosen route is
   monomorphisation at closed instantiations: option 1 of `docs/design/kernel-proposal-existential-cells.md`. It is
   plugin-side and reversible.
3. **Executor dispatch and range iteration.** `&dyn Executor` virtual calls and `Range::into_iter` are refused today.
   This is WG-6519's work.

Then the translated compiler must write the valley NMIR byte-identical at 1 and 4 workers. That needs the WG-6519
build.
