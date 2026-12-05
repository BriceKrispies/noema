import Noema.Incr.Cache
/-!
# Incremental planner

Given an old and a new snapshot the planner computes

* the changed identities (`changedIds`, exact by `mem_changedIds`);
* the affected objects: objects of the new snapshot whose dependency closure
  meets a changed identity (`Snapshot.affected`, complete by
  `Snapshot.affected_complete`);
* **layers** in dependency order: each layer is either the set of remaining
  objects whose remaining dependencies are all already planned (`readyIn`), or
  — when none is ready because of a cycle — a strongly connected group with no
  remaining outside dependencies (`sccOf`, chosen by `sinkScc`), or as a last
  resort everything remaining;
* within a layer, jobs sorted by a priority (`defaultPriority`: contracts,
  then definitions on the active deployment, then other code, then docs),
  and split into jobs of bounded size (`chunk`).

Guarantees:
* `plan_mem`, `plan_nodup`: every affected object is planned exactly once;
* `plan_order`: an affected dependency of a planned object is planned in the
  same layer or an earlier one (always — cycles share a layer);
* `plan_order_acyclic`: for acyclic dependencies it is in a strictly earlier
  layer;
* `plan_jobs_flatten`, `plan_jobs_size`: jobs preserve the layer order and
  respect the batch-size bound;
* `resume_eq`, `executeCancellable_prefix`: the cancellation model — executing
  until cancelled and then resuming with the remaining jobs equals executing
  all jobs.
-/
namespace Noema.Incr

/-! ## Layers -/

/-- `x`'s dependencies are all outside `rem` (self-dependency allowed). -/
def readyIn (s : Snapshot) (rem : List ObjId) (x : ObjId) : Bool :=
  (s.depsOf x).all fun d => d == x || !rem.contains d

/-- `x` lies in a sink component of `rem`: everything of `rem` in its closure
reaches back to it. -/
def sinkScc (s : Snapshot) (rem : List ObjId) (x : ObjId) : Bool :=
  rem.all fun y => !(s.closure [x]).contains y || (s.closure [y]).contains x

/-- The members of `rem` in the same (closure-approximated) component as `x`. -/
def sccOf (s : Snapshot) (rem : List ObjId) (x : ObjId) : List ObjId :=
  rem.filter fun y => (s.closure [x]).contains y && (s.closure [y]).contains x

/-- The next layer. -/
def nextBatch (s : Snapshot) (rem : List ObjId) : List ObjId :=
  match rem.filter (readyIn s rem) with
  | [] =>
    match rem.find? (sinkScc s rem) with
    | some x => sccOf s rem x
    | none => rem
  | r => r

/-- Dependency layers of `rem` (fuel: one layer per round). -/
def layers (s : Snapshot) : Nat → List ObjId → List (List ObjId)
  | _, [] => []
  | 0, rem => [rem]
  | n + 1, rem =>
    let b := nextBatch s rem
    b :: layers s n (rem.filter fun x => !b.contains x)

theorem nextBatch_sublist (s : Snapshot) (rem : List ObjId) : (nextBatch s rem).Sublist rem := by
  cases hf : rem.filter (readyIn s rem) with
  | nil =>
    cases hfind : rem.find? (sinkScc s rem) with
    | none => simp only [nextBatch, hf, hfind]; exact List.Sublist.refl _
    | some x0 => simp only [nextBatch, hf, hfind, sccOf]; exact List.filter_sublist
  | cons a l => simp only [nextBatch, hf]; rw [← hf]; exact List.filter_sublist

theorem mem_of_mem_nextBatch {s : Snapshot} {rem : List ObjId} {x : ObjId} (h : x ∈ nextBatch s rem) :
    x ∈ rem := (nextBatch_sublist s rem).subset h

/-- A layer contains every remaining dependency of its members. -/
theorem nextBatch_closed {s : Snapshot} {rem : List ObjId} {x d : ObjId} (hx : x ∈ nextBatch s rem)
    (hd : d ∈ s.depsOf x) (hdr : d ∈ rem) : d ∈ nextBatch s rem := by
  cases hf : rem.filter (readyIn s rem) with
  | nil =>
    cases hfind : rem.find? (sinkScc s rem) with
    | none => simp only [nextBatch, hf, hfind]; exact hdr
    | some x0 =>
      simp only [nextBatch, hf, hfind] at hx ⊢
      have hsink := List.find?_some hfind
      simp only [sccOf, List.mem_filter, Bool.and_eq_true, List.contains_iff_mem] at hx ⊢
      have hdc := s.closure_closed [x0] x hx.2.1 d hd
      refine ⟨hdr, hdc, ?_⟩
      simp only [sinkScc, List.all_eq_true, Bool.or_eq_true, Bool.not_eq_true',
        List.contains_iff_mem] at hsink
      rcases hsink d hdr with h | h
      · exact absurd hdc (by simpa using h)
      · exact h
  | cons a l =>
    simp only [nextBatch, hf] at hx ⊢
    rw [← hf] at hx ⊢
    rw [List.mem_filter] at hx ⊢
    have hr := hx.2
    simp only [readyIn, List.all_eq_true] at hr
    have h1 := hr d hd
    by_cases hdx : d = x
    · subst hdx; exact hx
    · simp [hdx, hdr] at h1

theorem layers_mem (s : Snapshot) : ∀ (n : Nat) (rem : List ObjId) (x : ObjId),
    x ∈ (layers s n rem).flatten ↔ x ∈ rem
  | _, [], x => by simp [layers]
  | 0, a :: rem, x => by simp [layers]
  | n + 1, a :: rem, x => by
    simp only [layers, List.flatten_cons, List.mem_append, layers_mem s n, List.mem_filter,
      Bool.not_eq_true']
    constructor
    · rintro (h | ⟨h, _⟩)
      · exact mem_of_mem_nextBatch h
      · exact h
    · intro h
      by_cases hb : x ∈ nextBatch s (a :: rem)
      · exact .inl hb
      · exact .inr ⟨h, by simpa using hb⟩

theorem layers_nodup (s : Snapshot) : ∀ (n : Nat) (rem : List ObjId), rem.Nodup →
    (layers s n rem).flatten.Nodup
  | _, [], _ => by simp [layers]
  | 0, a :: rem, h => by simpa [layers] using h
  | n + 1, a :: rem, h => by
    simp only [layers, List.flatten_cons]
    rw [List.nodup_append]
    refine ⟨(nextBatch_sublist s _).nodup h, layers_nodup s n _ (List.filter_sublist.nodup h), ?_⟩
    intro y hy z hz hyz
    subst hyz
    rw [layers_mem, List.mem_filter] at hz
    simp [hy] at hz

/-- General dependency order: an affected dependency is in the same or an
earlier layer. -/
theorem layers_order (s : Snapshot) : ∀ (n : Nat) (rem : List ObjId) (i : Nat) (b : List ObjId)
    (x d : ObjId), (layers s n rem)[i]? = some b → x ∈ b → d ∈ s.depsOf x → d ∈ rem →
    ∃ j ≤ i, ∃ b', (layers s n rem)[j]? = some b' ∧ d ∈ b'
  | _, [], i, b, x, d, h, _, _, _ => by simp [layers] at h
  | 0, a :: rem, i, b, x, d, h, _, _, hdr => by
    simp only [layers] at h ⊢
    cases i with
    | zero => exact ⟨0, Nat.le_refl _, _, rfl, hdr⟩
    | succ i => simp at h
  | n + 1, a :: rem, i, b, x, d, h, hx, hd, hdr => by
    simp only [layers] at h ⊢
    by_cases hnb : d ∈ nextBatch s (a :: rem)
    · exact ⟨0, Nat.zero_le _, _, rfl, hnb⟩
    · cases i with
      | zero =>
        simp only [List.getElem?_cons_zero, Option.some.injEq] at h
        subst h
        exact absurd (nextBatch_closed hx hd hdr) hnb
      | succ i =>
        simp only [List.getElem?_cons_succ] at h
        have hd' : d ∈ (a :: rem).filter fun y => !(nextBatch s (a :: rem)).contains y := by
          simp [hdr, hnb]
        obtain ⟨j, hj, b', hb', hdb'⟩ := layers_order s n _ i b x d h hx hd hd'
        exact ⟨j + 1, by omega, b', by simpa using hb', hdb'⟩

/-! ## Acyclic dependencies -/

/-- No dependency edge lies on a cycle (self-dependencies included). -/
def Acyclic (s : Snapshot) : Prop := ∀ a b, b ∈ s.depsOf a → ¬ Reach s b a

theorem countP_lt {α : Type} {p q : α → Bool} : ∀ {l : List α},
    (∀ y ∈ l, p y = true → q y = true) → (∃ y ∈ l, q y = true ∧ ¬ p y = true) →
    l.countP p < l.countP q
  | [], _, ⟨_, hy, _⟩ => by simp at hy
  | a :: l, hpq, ⟨y, hy, hqy, hpy⟩ => by
    rw [List.countP_cons, List.countP_cons]
    have hpq' : ∀ y ∈ l, p y = true → q y = true := fun y h => hpq y (List.mem_cons_of_mem _ h)
    rcases List.mem_cons.1 hy with rfl | hy
    · have := List.countP_mono_left hpq'
      simp [hqy, hpy]; omega
    · have := countP_lt hpq' ⟨y, hy, hqy, hpy⟩
      by_cases ha : p a = true
      · have hqa := hpq a (List.mem_cons_self ..) ha
        simp [ha, hqa]; omega
      · simp only [ha, Bool.false_eq_true, ite_false]; split <;> omega

/-- In an acyclic snapshot every non-empty set has a member whose
dependencies all lie outside it. -/
theorem exists_ready {s : Snapshot} (hac : Acyclic s) {rem : List ObjId} (hne : rem ≠ []) :
    ∃ x ∈ rem, readyIn s rem x = true := by
  classical
  let R : ObjId → Nat := fun x => rem.countP fun y => decide (Reach s x y)
  have key : ∀ x ∈ rem, ¬ readyIn s rem x = true → ∃ d ∈ rem, R d < R x := by
    intro x hx hr
    have hf : readyIn s rem x = false := by simpa using hr
    rw [readyIn, List.all_eq_false] at hf
    obtain ⟨d, hd, hnd⟩ := hf
    have hdr : d ∈ rem := Classical.byContradiction fun hn => hnd (by simp [hn])
    refine ⟨d, hdr, countP_lt ?_ ⟨x, hx, by simpa using Reach.refl, by simpa using hac x d hd⟩⟩
    intro y _ hy
    simp only [decide_eq_true_eq] at hy ⊢
    exact .step hd hy
  have main : ∀ n, ∀ x ∈ rem, R x ≤ n → ∃ y ∈ rem, readyIn s rem y = true := by
    intro n
    induction n with
    | zero =>
      intro x hx hR
      by_cases hr : readyIn s rem x = true
      · exact ⟨x, hx, hr⟩
      · obtain ⟨d, _, hlt⟩ := key x hx hr; omega
    | succ n ih =>
      intro x hx hR
      by_cases hr : readyIn s rem x = true
      · exact ⟨x, hx, hr⟩
      · obtain ⟨d, hd, hlt⟩ := key x hx hr; exact ih d hd (by omega)
  obtain ⟨x, hx⟩ := List.exists_mem_of_ne_nil rem hne
  exact main _ x hx (Nat.le_refl _)

theorem nextBatch_of_ready {s : Snapshot} {rem : List ObjId} (h : ∃ x ∈ rem, readyIn s rem x = true) :
    nextBatch s rem = rem.filter (readyIn s rem) := by
  obtain ⟨x, hx, hr⟩ := h
  cases hf : rem.filter (readyIn s rem) with
  | nil =>
    have : x ∈ rem.filter (readyIn s rem) := List.mem_filter.2 ⟨hx, hr⟩
    rw [hf] at this; simp at this
  | cons a l => simp [nextBatch, hf]

/-- Acyclic dependency order: an affected dependency is in a strictly earlier
layer. -/
theorem layers_order_acyclic {s : Snapshot} (hac : Acyclic s) : ∀ (n : Nat) (rem : List ObjId),
    rem.length ≤ n → ∀ (i : Nat) (b : List ObjId) (x d : ObjId),
    (layers s n rem)[i]? = some b → x ∈ b → d ∈ s.depsOf x → d ∈ rem →
    ∃ j < i, ∃ b', (layers s n rem)[j]? = some b' ∧ d ∈ b'
  | _, [], _, i, b, x, d, h, _, _, _ => by simp [layers] at h
  | 0, a :: rem, hlen, _, _, _, _, _, _, _, _ => by simp at hlen
  | n + 1, a :: rem, hlen, i, b, x, d, h, hx, hd, hdr => by
    have hready := exists_ready hac (rem := a :: rem) (by simp)
    have hnb := nextBatch_of_ready hready
    simp only [layers] at h ⊢
    cases i with
    | zero =>
      simp only [List.getElem?_cons_zero, Option.some.injEq] at h
      subst h
      rw [hnb, List.mem_filter] at hx
      have hr := hx.2
      simp only [readyIn, List.all_eq_true] at hr
      have h1 := hr d hd
      by_cases hdx : d = x
      · subst hdx; exact absurd .refl (hac d d hd)
      · simp [hdx, hdr] at h1
    | succ i =>
      simp only [List.getElem?_cons_succ] at h
      by_cases hin : d ∈ nextBatch s (a :: rem)
      · exact ⟨0, by omega, _, rfl, hin⟩
      · have hd' : d ∈ (a :: rem).filter fun y => !(nextBatch s (a :: rem)).contains y := by
          simp [hdr, hin]
        have hshort : ((a :: rem).filter fun y => !(nextBatch s (a :: rem)).contains y).length ≤ n := by
          obtain ⟨y, hy, hry⟩ := hready
          have hyb : y ∈ nextBatch s (a :: rem) := by rw [hnb]; exact List.mem_filter.2 ⟨hy, hry⟩
          have := List.length_filter_lt_length_iff_exists (p := fun y => !(nextBatch s (a :: rem)).contains y) |>.2 ⟨y, hy, by simp [hyb]⟩
          simp only [List.length_cons] at hlen this ⊢
          omega
        obtain ⟨j, hj, b', hb', hdb'⟩ := layers_order_acyclic hac n _ hshort i b x d h hx hd hd'
        exact ⟨j + 1, by omega, b', by simpa using hb', hdb'⟩

/-! ## Priorities and batch-size bound -/

/-- Default priority: contracts first, then definitions on the active
deployment, then other objects, then non-contract propositions, then docs. -/
def defaultPriority (s : Snapshot) (active : List ObjId) (id : ObjId) : Nat :=
  match s.get? id with
  | some (.prop p) => if p.role = .contract then 0 else 3
  | some (.defn _) => if active.contains id then 1 else 2
  | some (.note _ _) => 4
  | _ => 2

/-- Sort a layer by priority (stable). -/
def sortByPriority (prio : ObjId → Nat) (b : List ObjId) : List ObjId :=
  b.mergeSort fun x y => decide (prio x ≤ prio y)

/-- Split a list into consecutive pieces of at most `max size 1` elements. -/
def chunk {α : Type} (size : Nat) (l : List α) : List (List α) :=
  match l with
  | [] => []
  | a :: rest => (a :: rest).take (max size 1) :: chunk size ((a :: rest).drop (max size 1))
termination_by l.length
decreasing_by simp; omega

theorem chunk_flatten {α : Type} (size : Nat) (l : List α) : (chunk size l).flatten = l := by
  match l with
  | [] => simp [chunk]
  | a :: rest =>
    rw [chunk, List.flatten_cons, chunk_flatten size ((a :: rest).drop (max size 1)), List.take_append_drop]
termination_by l.length
decreasing_by simp; omega

theorem chunk_length {α : Type} (size : Nat) (l : List α) : ∀ c ∈ chunk size l, c.length ≤ max size 1 := by
  match l with
  | [] => simp [chunk]
  | a :: rest =>
    rw [chunk]
    intro c hc
    rcases List.mem_cons.1 hc with rfl | hc
    · simp; omega
    · exact chunk_length size ((a :: rest).drop (max size 1)) c hc
termination_by l.length
decreasing_by simp; omega

/-! ## The plan -/

/-- Duplicate-free list with the same members. -/
def dedup : List ObjId → List ObjId
  | [] => []
  | x :: xs => if (dedup xs).contains x then dedup xs else x :: dedup xs

theorem mem_dedup {x : ObjId} : ∀ {l : List ObjId}, x ∈ dedup l ↔ x ∈ l
  | [] => by simp [dedup]
  | y :: ys => by
    simp only [dedup]
    split
    · next h =>
      rw [mem_dedup]
      simp only [List.contains_iff_mem, mem_dedup] at h
      constructor
      · exact List.mem_cons_of_mem _
      · intro hx; rcases List.mem_cons.1 hx with rfl | hx
        · exact h
        · exact hx
    · simp [mem_dedup]

theorem nodup_dedup : ∀ (l : List ObjId), (dedup l).Nodup
  | [] => by simp [dedup]
  | y :: ys => by
    simp only [dedup]
    split
    · exact nodup_dedup ys
    · next h =>
      simp only [List.contains_iff_mem] at h
      exact List.nodup_cons.2 ⟨h, nodup_dedup ys⟩

structure Plan where
  changed : List ObjId
  affected : List ObjId
  /-- Dependency layers, each sorted by priority. -/
  layers : List (List ObjId)
  /-- The layers split into jobs of bounded size, in order. -/
  jobs : List (List ObjId)

/-- Plan the work for moving from `old` to `new`. -/
def planWith (old new : Snapshot) (prio : ObjId → Nat) (batchSize : Nat) : Plan :=
  let changed := changedIds old new
  let affected := dedup (new.affected changed)
  let ls := (layers new affected.length affected).map (sortByPriority prio)
  { changed, affected, layers := ls, jobs := ls.flatMap (chunk batchSize) }

theorem flatten_map_perm {f : List ObjId → List ObjId} (hf : ∀ b, (f b).Perm b) :
    ∀ ls : List (List ObjId), (ls.map f).flatten.Perm ls.flatten
  | [] => by simp
  | b :: ls => by simpa using (hf b).append (flatten_map_perm hf ls)

theorem sortByPriority_perm (prio : ObjId → Nat) (b : List ObjId) : (sortByPriority prio b).Perm b :=
  List.mergeSort_perm _ _

section
variable (old new : Snapshot) (prio : ObjId → Nat) (batchSize : Nat)

/-- Every affected object is planned … -/
theorem plan_mem (x : ObjId) :
    x ∈ (planWith old new prio batchSize).layers.flatten ↔ x ∈ new.affected (changedIds old new) := by
  simp only [planWith]
  rw [(flatten_map_perm (sortByPriority_perm prio) _).mem_iff, layers_mem, mem_dedup]

/-- … exactly once. -/
theorem plan_nodup : (planWith old new prio batchSize).layers.flatten.Nodup := by
  simp only [planWith]
  rw [(flatten_map_perm (sortByPriority_perm prio) _).nodup_iff]
  exact layers_nodup _ _ _ (nodup_dedup _)

/-- Impact completeness carried to the plan: every object of the new snapshot
that reaches a changed identity is planned. -/
theorem plan_complete {x c : ObjId} (hx : x ∈ new.entries.map Prod.fst) (hc : c ∈ changedIds old new)
    (h : Reach new x c) : x ∈ (planWith old new prio batchSize).layers.flatten :=
  (plan_mem old new prio batchSize x).2 (new.affected_complete _ hx hc h)

/-- Dependency order (always): an affected dependency of a planned object is
planned in the same layer (cycles) or an earlier one. -/
theorem plan_order {i : Nat} {b : List ObjId} {x d : ObjId}
    (h : (planWith old new prio batchSize).layers[i]? = some b) (hx : x ∈ b)
    (hd : d ∈ new.depsOf x) (hda : d ∈ new.affected (changedIds old new)) :
    ∃ j ≤ i, ∃ b', (planWith old new prio batchSize).layers[j]? = some b' ∧ d ∈ b' := by
  simp only [planWith, List.getElem?_map] at h ⊢
  cases hl : (layers new _ (dedup (new.affected (changedIds old new))))[i]? with
  | none => rw [hl] at h; simp at h
  | some b0 =>
    rw [hl] at h
    simp only [Option.map_some, Option.some.injEq] at h
    subst h
    obtain ⟨j, hj, b', hb', hdb'⟩ := layers_order new _ _ i b0 x d hl
      ((sortByPriority_perm prio b0).mem_iff.1 hx) hd (mem_dedup.2 hda)
    exact ⟨j, hj, _, by rw [hb']; rfl, (sortByPriority_perm prio b').mem_iff.2 hdb'⟩

/-- Dependency order for acyclic snapshots: an affected dependency of a
planned object is planned in a strictly earlier layer. -/
theorem plan_order_acyclic (hac : Acyclic new) {i : Nat} {b : List ObjId} {x d : ObjId}
    (h : (planWith old new prio batchSize).layers[i]? = some b) (hx : x ∈ b)
    (hd : d ∈ new.depsOf x) (hda : d ∈ new.affected (changedIds old new)) :
    ∃ j < i, ∃ b', (planWith old new prio batchSize).layers[j]? = some b' ∧ d ∈ b' := by
  simp only [planWith, List.getElem?_map] at h ⊢
  cases hl : (layers new _ (dedup (new.affected (changedIds old new))))[i]? with
  | none => rw [hl] at h; simp at h
  | some b0 =>
    rw [hl] at h
    simp only [Option.map_some, Option.some.injEq] at h
    subst h
    obtain ⟨j, hj, b', hb', hdb'⟩ := layers_order_acyclic hac _ _ (Nat.le_refl _) i b0 x d hl
      ((sortByPriority_perm prio b0).mem_iff.1 hx) hd (mem_dedup.2 hda)
    exact ⟨j, hj, _, by rw [hb']; rfl, (sortByPriority_perm prio b').mem_iff.2 hdb'⟩

/-- Jobs are the layers, in order, cut into pieces. -/
theorem plan_jobs_flatten :
    (planWith old new prio batchSize).jobs.flatten = (planWith old new prio batchSize).layers.flatten := by
  simp only [planWith]
  generalize (layers new _ _).map (sortByPriority prio) = ls
  induction ls with
  | nil => simp
  | cons b ls ih => simp [List.flatten_append, chunk_flatten, ih]

/-- Batch-size bound. -/
theorem plan_jobs_size : ∀ j ∈ (planWith old new prio batchSize).jobs, j.length ≤ max batchSize 1 := by
  intro j hj
  simp only [planWith, List.mem_flatMap] at hj
  obtain ⟨b, _, hb⟩ := hj
  exact chunk_length _ _ j hb

end

/-! ## Cancellation -/

/-- Execute jobs in order. -/
def execute {σ α : Type} (step : σ → α → σ) (st : σ) (jobs : List α) : σ := jobs.foldl step st

/-- Execute jobs in order, polling the cancellation token before job `i`;
returns the state reached and the jobs not yet run. -/
def executeCancellable {σ α : Type} (cancelled : Nat → Bool) (step : σ → α → σ) :
    Nat → σ → List α → σ × List α
  | _, st, [] => (st, [])
  | i, st, j :: js =>
    if cancelled i then (st, j :: js) else executeCancellable cancelled step (i + 1) (step st j) js

/-- A cancelled run stopped after a prefix of the jobs. -/
theorem executeCancellable_prefix {σ α : Type} (cancelled : Nat → Bool) (step : σ → α → σ) :
    ∀ (i : Nat) (st : σ) (jobs : List α), ∃ k,
      (executeCancellable cancelled step i st jobs).1 = execute step st (jobs.take k) ∧
      (executeCancellable cancelled step i st jobs).2 = jobs.drop k
  | i, st, [] => ⟨0, by simp [executeCancellable, execute]⟩
  | i, st, j :: js => by
    simp only [executeCancellable]
    split
    · exact ⟨0, by simp [execute]⟩
    · obtain ⟨k, h1, h2⟩ := executeCancellable_prefix cancelled step (i + 1) (step st j) js
      exact ⟨k + 1, by simpa [execute] using h1, by simpa using h2⟩

/-- **Cancellation is safe**: running until cancelled and then resuming with
the remaining jobs gives exactly the result of running all jobs. -/
theorem resume_eq {σ α : Type} (cancelled : Nat → Bool) (step : σ → α → σ) (i : Nat) (st : σ)
    (jobs : List α) :
    execute step (executeCancellable cancelled step i st jobs).1
      (executeCancellable cancelled step i st jobs).2 = execute step st jobs := by
  obtain ⟨k, h1, h2⟩ := executeCancellable_prefix cancelled step i st jobs
  rw [h1, h2]
  simp only [execute]
  rw [← List.foldl_append, List.take_append_drop]

/-- Without cancellation everything runs. -/
theorem executeCancellable_never {σ α : Type} (cancelled : Nat → Bool) (step : σ → α → σ)
    (hnever : ∀ i, cancelled i = false) :
    ∀ (i : Nat) (st : σ) (jobs : List α),
      executeCancellable cancelled step i st jobs = (execute step st jobs, [])
  | i, st, [] => by simp [executeCancellable, execute]
  | i, st, j :: js => by
    simp only [executeCancellable, hnever i]
    rw [executeCancellable_never cancelled step hnever (i + 1) (step st j) js]
    simp [execute]

end Noema.Incr
