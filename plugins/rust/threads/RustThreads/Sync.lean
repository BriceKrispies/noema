import RustThreads.Sched
/-!
# The synchronisation primitives as thread programs (WG-6544)

A thread computes in continuation-passing style over `Thr`: a computation that answers an `A` is `M S A`, a function
from what the thread does next (given the `A`) to the thread program.  Local computation is pure Lean (the
translated code between two actions); every operation on shared state is one atomic `Thr.step`.

Each primitive acts on its object through a `Lens` into the shared state: the translation keeps the objects in its
heap (`rust.heap`, docs/design/rust-memory-model.md), one array per content type, and the lens is the object's cell.

| Rust | Model |
|---|---|
| `std::thread::scope(f)` | `scope`: open a scope, run `f`, wait until every thread spawned into it has finished |
| `Scope::spawn(f)` | `spawn`: a new thread running `f` in the scope |
| `ScopedJoinHandle::join` | `join`: wait until the thread has finished |
| `AtomicUsize::{new, fetch_add, load, store}` | the value in its cell; `fetchAdd`, `load`, `store` are one action each |
| `OnceLock::{new, get_or_init, into_inner}` | `Once A`: `empty`, `busy` (a thread runs the initialiser), `full a` |
| `Mutex::{new, lock}`, the guard | `MutexSt A`: locked flag and value; `lock` blocks while locked; the guard reads and writes the value; its drop unlocks |
| `thread_local!` with `LocalKey::with` | a table from thread id to the thread's value, initialised by the thread on first use |

Orderings (`Relaxed`, `Acquire`, ...) are arguments of the Rust calls that the model takes as sequentially consistent
(see `Sched.lean`).  A panic is the kernel's failure of the whole program, so a lock is never poisoned in the model.
-/
namespace RustThreads

/-- A computation of a thread that answers an `A`. -/
def M (S A : Type) : Type := (A → Thr S) → Thr S

namespace M
variable {S A B : Type}

def pure (a : A) : M S A := fun k => k a
def bind (m : M S A) (f : A → M S B) : M S B := fun k => m (fun a => f a k)

/-- One atomic action on the shared state: `none` blocks. -/
def act (f : S → Option (A × S)) : M S A :=
  fun k => .step fun s => (f s).map fun (a, s') => (k a, s')

/-- Never moves again (a thread blocked for ever). -/
def stuck : M S A := fun _ => .step fun _ => none

/-- A thread program from a computation: it finishes after the computation. -/
def toThr (m : M S Unit) : Thr S := m fun _ => .done

end M

/-- Where an object lives in the shared state. -/
structure Lens (S A : Type) where
  get : S → A
  set : S → A → S

variable {S A B : Type}

/-! ## Scoped threads -/

/-- `std::thread::scope(body)`: `body` gets the scope's id; the scope waits for its threads before it answers. -/
def scope (body : Nat → M S A) : M S A :=
  fun k => .scope fun sid => body sid fun a => .wait sid (k a)

/-- `Scope::spawn(child)` in scope `sid`: answers the new thread's id. -/
def spawn (sid : Nat) (child : M S Unit) : M S Nat :=
  fun k => .spawn sid (M.toThr child) k

/-- `ScopedJoinHandle::join`: wait until thread `tid` has finished. -/
def join (tid : Nat) : M S Unit := fun k => .join tid (k ())

/-- The current thread's id. -/
def myId : M S Nat := fun k => .self k

/-! ## Atomics (`AtomicUsize`, `AtomicU32`, `AtomicBool`, ...) -/

/-- `fetch_add(n, _)`: answers the old value. -/
def fetchAdd [Add A] (l : Lens S A) (n : A) : M S A :=
  M.act fun s => some (l.get s, l.set s (l.get s + n))

def load (l : Lens S A) : M S A := M.act fun s => some (l.get s, s)

def store (l : Lens S A) (a : A) : M S Unit := M.act fun s => some ((), l.set s a)

/-! ## `OnceLock` -/

/-- The state of a `OnceLock<A>`. -/
inductive Once (A : Type) where
  | empty
  /-- A thread is running the initialiser. -/
  | busy
  | full (a : A)

/-- `OnceLock::into_inner` (and `get` once no thread runs). -/
def Once.toOption : Once A → Option A
  | .empty | .busy => none
  | .full a => some a

/-- `OnceLock::get_or_init(init)`: the value if it is set; blocked while another thread initialises; otherwise mark
it busy, run `init`, store its answer and answer it. -/
def getOrInit (l : Lens S (Once A)) (init : M S A) : M S A :=
  fun k => .step fun s =>
    match l.get s with
    | .full a => some (k a, s)
    | .busy => none
    | .empty => some (init fun a => .step fun s2 => some (k a, l.set s2 (.full a)), l.set s .busy)

/-! ## `Mutex` -/

structure MutexSt (A : Type) where
  locked : Bool
  val : A

/-- `Mutex::lock`: blocked while locked; the guard is the cell itself. -/
def lock (l : Lens S (MutexSt A)) : M S Unit :=
  M.act fun s => if (l.get s).locked then none else some ((), l.set s { l.get s with locked := true })

/-- The guard's `deref`. -/
def guardGet (l : Lens S (MutexSt A)) : M S A := M.act fun s => some ((l.get s).val, s)

/-- A write through the guard's `deref_mut`. -/
def guardSet (l : Lens S (MutexSt A)) (a : A) : M S Unit :=
  M.act fun s => some ((), l.set s { l.get s with val := a })

/-- The guard's drop: unlock. -/
def unlock (l : Lens S (MutexSt A)) : M S Unit :=
  M.act fun s => some ((), l.set s { l.get s with locked := false })

/-! ## `thread_local!` -/

def lookupTid : List (Nat × A) → Nat → Option A
  | [], _ => none
  | (t, a) :: rest, tid => if t == tid then some a else lookupTid rest tid

/-- `LocalKey::with(f)`: the calling thread's value, initialised by `init` on the thread's first use. -/
def withLocal (l : Lens S (List (Nat × A))) (init : M S A) (f : A → M S B) : M S B :=
  M.bind myId fun tid => fun k => .step fun s =>
    match lookupTid (l.get s) tid with
    | some a => some (f a k, s)
    | none => some (init fun a => .step fun s2 => some (f a k, l.set s2 ((tid, a) :: l.get s2)), s)

end RustThreads
