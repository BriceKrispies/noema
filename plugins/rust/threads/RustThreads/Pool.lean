import RustThreads.Sync
/-!
# nyn's worker pool and `map_indexed`: the result does not depend on the schedule (WG-6544)

The model of the code nyn's compiler runs concurrently (rho 51a5f328b):

* `nyn::schedule::Pool::run(count, task)` (`apps/nyn/src/schedule.rs`): with one worker or at most one index it runs
  `task(0) .. task(count - 1)` in order on the calling thread; otherwise it opens `std::thread::scope`, spawns
  `min(workers, count)` threads, and each loops `while let Some(i) = cursor.take(count) { task(i) }`.
* `nyn_kernel::WorkCursor::take` (`crates/nyn-kernel/src/schedule.rs`): `fetch_add(1, Relaxed)`, and the index if it
  is below `count`.
* `nyn_kernel::map_indexed(executor, count, f)`: one `OnceLock` slot per index, the task of index `i` is
  `slots.get(i).into_iter().for_each(|slot| { slot.get_or_init(|| f(i)); })`, and the slots are read back in index
  order with `OnceLock::into_inner`.

The task `f` writes only its own slot: its answer for index `i` is `f i`.

**`schedule_independent`**: every interleaving of every worker count that ends with all threads finished gives the
slots `[some (f 0), .., some (f (count - 1))]`.  **`terminates`**: every interleaving is finite (a measure falls at
every move), and one that cannot go on has every thread finished, so every schedule ends with that answer
(`run_answer`).

The loop of a worker is written with the cursor value it last saw (`workerFrom lo`), so that Lean accepts it as a
terminating definition; the branch for an index below that value is never taken (the cursor only grows,
`Good.lo`), and it is `M.stuck` so that taking it could not produce an answer.
-/
namespace RustThreads.Pool

/-- The shared state of `map_indexed` over the pool: the work cursor and the slots. -/
structure PSt (A : Type) where
  cursor : Nat
  slots : List (Once A)

variable {A : Type}

def cursorL : Lens (PSt A) Nat := ⟨PSt.cursor, fun s c => { s with cursor := c }⟩

def slotL (i : Nat) : Lens (PSt A) (Once A) :=
  ⟨fun s => s.slots.getD i .empty, fun s v => { s with slots := s.slots.set i v }⟩

/-- The task `map_indexed` gives the executor: initialise slot `i` with `f i` (when there is a slot `i`). -/
def slotTask (count : Nat) (f : Nat → A) (i : Nat) : M (PSt A) Unit :=
  if i < count then M.bind (getOrInit (slotL i) (M.pure (f i))) fun _ => M.pure () else M.pure ()

/-- A worker: `while let Some(i) = cursor.take(count) { task(i) }`, having last seen the cursor at `lo`. -/
def workerFrom {S : Type} (count : Nat) (task : Nat → M S Unit) (cur : Lens S Nat) (lo : Nat) : M S Unit :=
  M.bind (fetchAdd cur 1) fun i =>
    if h : lo ≤ i ∧ i < count then M.bind (task i) fun _ => workerFrom count task cur (i + 1)
    else if i < count then M.stuck else M.pure ()
termination_by count - lo
decreasing_by omega

/-- `for _ in 0..n { scope.spawn(w) }`. -/
def spawnAll {S : Type} (sid : Nat) (w : M S Unit) : Nat → M S Unit
  | 0 => M.pure ()
  | n + 1 => M.bind (spawn sid w) fun _ => spawnAll sid w n

/-- `for index in 0..count { task(index) }`. -/
def seqAll {S : Type} (task : Nat → M S Unit) : List Nat → M S Unit
  | [] => M.pure ()
  | i :: is => M.bind (task i) fun _ => seqAll task is

/-- `Pool::run(count, task)` with `workers` workers. -/
def poolRun {S : Type} (workers count : Nat) (task : Nat → M S Unit) (cur : Lens S Nat) : M S Unit :=
  if workers ≤ 1 ∨ count ≤ 1 then seqAll task (List.range count)
  else scope fun sid => spawnAll sid (workerFrom count task cur 0) (min workers count)

/-- `map_indexed(&pool, count, f)` as the program of the calling thread. -/
def program (workers count : Nat) (f : Nat → A) : Thr (PSt A) :=
  M.toThr (poolRun workers count (slotTask count f) cursorL)

/-- The slots are new (`OnceLock::new`) and the cursor is at 0 (`WorkCursor::new`). -/
def start (workers count : Nat) (f : Nat → A) : Cfg (PSt A) :=
  Cfg.init ⟨0, List.replicate count .empty⟩ (program workers count f)

/-- The slots read back in index order (`OnceLock::into_inner`). -/
def result (c : Cfg (PSt A)) : List (Option A) := c.st.slots.map Once.toOption

/-- What `map_indexed` answers when every index ran once. -/
def expected (count : Nat) (f : Nat → A) : List (Option A) := (List.range count).map fun i => some (f i)

end RustThreads.Pool
