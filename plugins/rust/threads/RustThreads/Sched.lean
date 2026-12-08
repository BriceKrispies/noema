/-!
# Scoped threads: programs, configurations and the interleaving semantics (WG-6544)

The model of Rust's scoped threads (`std::thread::scope`, `Scope::spawn`, the join at the end of a scope) that the
translation of Rust code into Noema uses.  It is a plugin model (layer 2): the kernel stays sequential and
deterministic, and the nondeterminism of real threads is an explicit input, the **schedule** (docs/VISION.md: a
language's nondeterminism is modelled as an explicit seed, never fixed silently).

* A thread is a program `Thr S` over the shared state `S`: it is finished, takes one atomic action on the state
  (or is blocked in that state), spawns a thread into a scope, opens a scope, waits for the end of a scope, waits for
  one thread, or asks for its own id.  Everything a thread does between two actions on shared state is local and is
  folded into the continuation.
* A configuration is the state and the threads.  `stepAt c i` is the move of the `i`-th thread; `Step` is "some
  thread moves", `Steps` its reflexive-transitive closure.  **The semantics of a program is the set of terminal
  configurations reachable by `Steps`: every interleaving.**
* `run fuel sched c` follows one interleaving: at each move, the schedule's next number picks among the threads that
  can move (modulo their count; an exhausted schedule picks the first).  `run_sound` says every run is an
  interleaving; `run_complete` says every terminating interleaving is the run of some schedule.  The **sequential
  schedule** is the empty one (always the first thread that can move: a thread runs until it blocks or ends), and
  `sequential_admissible` says it is one of the interleavings.
* A scope is joined before it returns: `wait sid k` can move only when every thread spawned into scope `sid` has
  finished (`wait_joined`).

Atomicity: an action is atomic and the interleaving is sequentially consistent.  Rust programs without data races
(every safe Rust program) can only communicate through synchronising operations, so interleaving those operations is
exact for them; the orderings of the atomics are taken as sequentially consistent, which is exact for the
single-location uses this model is applied to (a `Relaxed` `fetch_add` work cursor, a `Relaxed` counter, a flag
written before the threads start) and is a stated assumption elsewhere (docs/design/rust-threads.md).
-/
namespace RustThreads

/-- A thread program over the shared state `S`. -/
inductive Thr (S : Type) : Type where
  /-- Finished. -/
  | done : Thr S
  /-- One atomic action: in state `s`, `none` if the thread is blocked, else its continuation and the new state. -/
  | step : (S → Option (Thr S × S)) → Thr S
  /-- Spawn `child` into scope `sid`; the continuation gets the new thread's id. -/
  | spawn : (sid : Nat) → (child : Thr S) → (Nat → Thr S) → Thr S
  /-- Open a scope; the continuation gets its id. -/
  | scope : (Nat → Thr S) → Thr S
  /-- Leave scope `sid`: blocked until every thread spawned into it has finished. -/
  | wait : (sid : Nat) → Thr S → Thr S
  /-- Join thread `tid`: blocked until it has finished. -/
  | join : (tid : Nat) → Thr S → Thr S
  /-- The current thread's id. -/
  | self : (Nat → Thr S) → Thr S

def Thr.isDone {S : Type} : Thr S → Bool
  | .done => true
  | _ => false

/-- A running thread: its id, the scope it was spawned into (0 for the root thread) and its program. -/
structure Th (S : Type) where
  tid : Nat
  sc : Nat
  prog : Thr S

/-- The shared state, the threads in spawn order, and the next fresh thread and scope ids. -/
structure Cfg (S : Type) where
  st : S
  ths : List (Th S)
  nextTid : Nat
  nextScope : Nat

variable {S : Type}

/-- The configuration of a program run by one root thread (id 0, scope 0) from state `s`. -/
def Cfg.init (s : S) (p : Thr S) : Cfg S := { st := s, ths := [⟨0, 0, p⟩], nextTid := 1, nextScope := 1 }

/-- Every thread spawned into scope `sid` has finished. -/
def scopeDone (ths : List (Th S)) (sid : Nat) : Bool := ths.all fun u => u.sc != sid || u.prog.isDone

/-- Thread `tid` has finished. -/
def tidDone (ths : List (Th S)) (tid : Nat) : Bool := ths.all fun u => u.tid != tid || u.prog.isDone

/-- The move of the thread at position `i`, if it can move. -/
def stepAt (c : Cfg S) (i : Nat) : Option (Cfg S) :=
  match c.ths[i]? with
  | none => none
  | some t =>
    match t.prog with
    | .done => none
    | .step f =>
      match f c.st with
      | none => none
      | some (k, s') => some { c with st := s', ths := c.ths.set i { t with prog := k } }
    | .spawn sid ch k =>
      some { c with ths := c.ths.set i { t with prog := k c.nextTid } ++ [⟨c.nextTid, sid, ch⟩],
                    nextTid := c.nextTid + 1 }
    | .scope k => some { c with ths := c.ths.set i { t with prog := k c.nextScope }, nextScope := c.nextScope + 1 }
    | .wait sid k => if scopeDone c.ths sid then some { c with ths := c.ths.set i { t with prog := k } } else none
    | .join tid k => if tidDone c.ths tid then some { c with ths := c.ths.set i { t with prog := k } } else none
    | .self k => some { c with ths := c.ths.set i { t with prog := k t.tid } }

/-- One thread moves. -/
def Step (c c' : Cfg S) : Prop := ∃ i, stepAt c i = some c'

/-- Any number of moves: an interleaving prefix. -/
inductive Steps : Cfg S → Cfg S → Prop where
  | refl (c : Cfg S) : Steps c c
  | head {a b c : Cfg S} : Step a b → Steps b c → Steps a c

theorem Steps.trans {a b c : Cfg S} (h1 : Steps a b) (h2 : Steps b c) : Steps a c := by
  induction h1 with
  | refl => exact h2
  | head s _ ih => exact .head s (ih h2)

theorem Steps.tail {a b c : Cfg S} (h : Steps a b) (s : Step b c) : Steps a c :=
  h.trans (.head s (.refl c))

/-- Every thread has finished. -/
def Terminal (c : Cfg S) : Prop := ∀ t ∈ c.ths, t.prog = .done

def terminal (c : Cfg S) : Bool := c.ths.all fun t => t.prog.isDone

/-- The positions of the threads that can move. -/
def enabled (c : Cfg S) : List Nat := (List.range c.ths.length).filter fun i => (stepAt c i).isSome

/-- How a run ends: every thread finished, no thread can move but some have not finished, or the fuel ran out. -/
inductive Outcome (S : Type) where
  | ok (c : Cfg S)
  | deadlock (c : Cfg S)
  | fuel (c : Cfg S)

/-- One interleaving, picked by the schedule: each number picks among the threads that can move (modulo their
count); an exhausted schedule picks the first. -/
def run : Nat → List Nat → Cfg S → Outcome S
  | 0, _, c => .fuel c
  | n + 1, sched, c =>
    match enabled c with
    | [] => if terminal c then .ok c else .deadlock c
    | e :: es =>
      let pick := sched.headD 0
      match stepAt c ((e :: es).getD (pick % (es.length + 1)) e) with
      | some c' => run n sched.tail c'
      | none => .deadlock c

/-- The sequential schedule: always the first thread that can move, so a thread runs until it blocks or finishes. -/
def sequential : List Nat := []

/-! ## Facts -/

theorem isDone_iff {p : Thr S} : p.isDone = true ↔ p = .done := by
  cases p <;> simp [Thr.isDone]

theorem terminal_iff (c : Cfg S) : terminal c = true ↔ Terminal c := by
  simp [terminal, Terminal, List.all_eq_true, isDone_iff]

/-- A finished thread cannot move. -/
theorem stepAt_done {c : Cfg S} {i : Nat} {t : Th S} (h : c.ths[i]? = some t) (hd : t.prog = .done) :
    stepAt c i = none := by
  simp [stepAt, h, hd]

theorem stepAt_terminal {c : Cfg S} (h : Terminal c) (i : Nat) : stepAt c i = none := by
  cases hi : c.ths[i]? with
  | none => simp [stepAt, hi]
  | some t => exact stepAt_done hi (h t (List.mem_of_getElem? hi))

theorem enabled_terminal {c : Cfg S} (h : Terminal c) : enabled c = [] := by
  simp [enabled, stepAt_terminal h]

theorem mem_enabled {c : Cfg S} {i : Nat} : i ∈ enabled c ↔ (stepAt c i).isSome := by
  constructor
  · intro h
    simp only [enabled, List.mem_filter] at h
    exact h.2
  · intro h
    have hi : i < c.ths.length := by
      cases hc : c.ths[i]? with
      | none => simp [stepAt, hc] at h
      | some t => exact (List.getElem?_eq_some_iff.mp hc).1
    simp [enabled, hi, h]

/-- Every run that ends with all threads finished followed an interleaving. -/
theorem run_sound : ∀ (n : Nat) (sched : List Nat) (c c' : Cfg S), run n sched c = .ok c' → Steps c c' ∧ Terminal c'
  | 0, _, _, _, h => by simp [run] at h
  | n + 1, sched, c, c', h => by
    simp only [run] at h
    split at h
    · split at h
      · rename_i ht
        cases h
        exact ⟨.refl _, (terminal_iff _).mp ht⟩
      · cases h
    · split at h
      · rename_i c1 hs
        have ⟨h1, h2⟩ := run_sound n sched.tail c1 c' h
        exact ⟨.head ⟨_, hs⟩ h1, h2⟩
      · cases h

/-- **The sequential schedule is an admissible interleaving**: when it ends with every thread finished, the
configuration it reaches is reached by `Steps` and is terminal. -/
theorem sequential_admissible (n : Nat) (c c' : Cfg S) (h : run n sequential c = .ok c') : Steps c c' ∧ Terminal c' :=
  run_sound n sequential c c' h

theorem run_terminal {c : Cfg S} (h : Terminal c) (sched : List Nat) : run 1 sched c = .ok c := by
  simp [run, enabled_terminal h, (terminal_iff c).mpr h]

/-- Every interleaving that ends with all threads finished is the run of some schedule. -/
theorem run_complete {c c' : Cfg S} (h : Steps c c') (ht : Terminal c') :
    ∃ n sched, run n sched c = .ok c' := by
  induction h with
  | refl c => exact ⟨1, [], run_terminal ht []⟩
  | @head a b _ hab _ ih =>
    obtain ⟨n, sched, hr⟩ := ih ht
    obtain ⟨i, hi⟩ := hab
    have hm : i ∈ enabled a := mem_enabled.mpr (by simp [hi])
    obtain ⟨p, hp, hpe⟩ := List.getElem_of_mem hm
    refine ⟨n + 1, p :: sched, ?_⟩
    cases he : enabled a with
    | nil => simp [he] at hm
    | cons e es =>
      have hp' : p < es.length + 1 := by simpa [he] using hp
      have hpick : (e :: es).getD (p % (es.length + 1)) e = i := by
        rw [Nat.mod_eq_of_lt hp']
        simp only [List.getD_eq_getElem?_getD]
        have : (e :: es)[p]? = some i := by
          rw [← he]
          exact List.getElem?_eq_some_iff.mpr ⟨hp, hpe⟩
        simp [this]
      simp only [run, he, List.headD_cons, List.tail_cons, hpick, hi]
      exact hr

/-- **A scope is joined before it returns**: a thread leaves scope `sid` only when every thread spawned into it has
finished. -/
theorem wait_joined {c c' : Cfg S} {i sid : Nat} {t : Th S} {k : Thr S} (hi : c.ths[i]? = some t)
    (hp : t.prog = .wait sid k) (_ : stepAt c i = some c') : ∀ u ∈ c.ths, u.sc = sid → u.prog = .done := by
  have hs : scopeDone c.ths sid = true := by
    cases hd : scopeDone c.ths sid
    · simp [stepAt, hi, hp, hd] at *
    · rfl
  intro u hu hsc
  have := List.all_eq_true.mp hs u hu
  simp [hsc] at this
  exact isDone_iff.mp this

/-- A join returns only when the joined thread has finished. -/
theorem join_joined {c c' : Cfg S} {i tid : Nat} {t : Th S} {k : Thr S} (hi : c.ths[i]? = some t)
    (hp : t.prog = .join tid k) (_ : stepAt c i = some c') : ∀ u ∈ c.ths, u.tid = tid → u.prog = .done := by
  have hs : tidDone c.ths tid = true := by
    cases hd : tidDone c.ths tid
    · simp [stepAt, hi, hp, hd] at *
    · rfl
  intro u hu htid
  have := List.all_eq_true.mp hs u hu
  simp [htid] at this
  exact isDone_iff.mp this

end RustThreads
