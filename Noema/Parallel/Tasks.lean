import Noema.Parallel.Own
/-!
# Tasks that own what they write: any interleaving is the sequential order (WG-6306)

A task's in-place writes are `Act`s: overwrite the buffer at a location with a function of its
contents (an `arrSet`, an `arrPush`, a `bytesSet`, an initialising write of a fresh buffer: all are
of this shape).  A task **owns** a location when no other task's values can reach it (`Isolated`).

* `run_shuffle`, `run_shuffleAll`: if the tasks write to pairwise disjoint locations, then every
  interleaving of their writes (`Shuffle`, `ShuffleAll`: each task's own order is kept, the tasks'
  writes are mixed arbitrarily) produces the heap of running the tasks one after the other.
* `run_isolated`: a value held by another task cannot see any of a task's writes to the locations
  it owns: what it stands for, and its isolation from those locations, are unchanged by any number of
  writes (`Own.den_upd`).  This is the absence of data races.
-/
namespace Noema.Parallel.Own
open Noema

/-- One in-place write: the buffer at `loc` becomes `f` of its old contents. -/
structure Act where
  loc : Nat
  f : Cell → Cell

def Act.apply (a : Act) (H : Heap) : Heap := H.upd a.loc (a.f (H a.loc))

/-- The heap after the writes, in order. -/
def run : List Act → Heap → Heap
  | [], H => H
  | a :: as, H => run as (a.apply H)

theorem run_append (xs ys : List Act) (H : Heap) : run (xs ++ ys) H = run ys (run xs H) := by
  induction xs generalizing H with
  | nil => rfl
  | cons a xs ih => exact ih _

/-- Writes to different locations commute. -/
theorem Act.comm (a b : Act) (h : a.loc ≠ b.loc) (H : Heap) :
    b.apply (a.apply H) = a.apply (b.apply H) := by
  funext x
  by_cases hxa : x = a.loc
  · have hxb : x ≠ b.loc := fun e => h (hxa.symm.trans e)
    simp [Act.apply, Heap.upd, hxa, h]
  · by_cases hxb : x = b.loc
    · simp [Act.apply, Heap.upd, hxb, Ne.symm h]
    · simp [Act.apply, Heap.upd, hxa, hxb]

/-- Moving a write to the front across writes to other locations. -/
theorem run_move (b : Act) : ∀ (xs ys : List Act) (H : Heap), (∀ a ∈ xs, a.loc ≠ b.loc) →
    run (xs ++ b :: ys) H = run (xs ++ ys) (b.apply H)
  | [], ys, H, _ => rfl
  | a :: xs, ys, H, h => by
    have hab : a.loc ≠ b.loc := h a List.mem_cons_self
    have ih := run_move b xs ys (a.apply H) (fun c hc => h c (List.mem_cons_of_mem _ hc))
    simp only [List.cons_append, run] at ih ⊢
    rw [ih, Act.comm a b hab]

/-- `zs` is an interleaving of `xs` and `ys`: each keeps its own order. -/
inductive Shuffle : List Act → List Act → List Act → Prop
  | nil : Shuffle [] [] []
  | left {a xs ys zs} : Shuffle xs ys zs → Shuffle (a :: xs) ys (a :: zs)
  | right {b xs ys zs} : Shuffle xs ys zs → Shuffle xs (b :: ys) (b :: zs)

/-- **Two tasks that write to different locations: any interleaving is the sequential order.** -/
theorem run_shuffle {xs ys zs : List Act} (hs : Shuffle xs ys zs)
    (hd : ∀ a ∈ xs, ∀ b ∈ ys, a.loc ≠ b.loc) : ∀ H, run zs H = run (xs ++ ys) H := by
  induction hs with
  | nil => intro H; rfl
  | left hs ih =>
    intro H
    rename_i a xs ys zs
    have := ih (fun c hc d hd' => hd c (List.mem_cons_of_mem _ hc) d hd') (a.apply H)
    simpa [run] using this
  | right hs ih =>
    intro H
    rename_i b xs ys zs
    have h1 := ih (fun c hc d hd' => hd c hc d (List.mem_cons_of_mem _ hd')) (b.apply H)
    rw [run_move b xs ys H (fun a ha => hd a ha b List.mem_cons_self)]
    simpa [run] using h1

/-- Interleaving of any number of tasks. -/
inductive ShuffleAll : List (List Act) → List Act → Prop
  | nil : ShuffleAll [] []
  | cons {t ts zs' zs} : ShuffleAll ts zs' → Shuffle t zs' zs → ShuffleAll (t :: ts) zs

/-- The tasks write to pairwise disjoint locations. -/
def TasksDisjoint : List (List Act) → Prop
  | [] => True
  | t :: ts => (∀ a ∈ t, ∀ u ∈ ts, ∀ b ∈ u, a.loc ≠ b.loc) ∧ TasksDisjoint ts

theorem Shuffle.mem {xs ys zs : List Act} (h : Shuffle xs ys zs) : ∀ c ∈ zs, c ∈ xs ∨ c ∈ ys := by
  induction h with
  | nil => intro c hc; simp at hc
  | left h ih =>
    intro c hc
    rcases List.mem_cons.1 hc with rfl | hc
    · exact .inl List.mem_cons_self
    · rcases ih c hc with h | h
      · exact .inl (List.mem_cons_of_mem _ h)
      · exact .inr h
  | right h ih =>
    intro c hc
    rcases List.mem_cons.1 hc with rfl | hc
    · exact .inr List.mem_cons_self
    · rcases ih c hc with h | h
      · exact .inl h
      · exact .inr (List.mem_cons_of_mem _ h)

theorem ShuffleAll.mem {ts : List (List Act)} {zs : List Act} (h : ShuffleAll ts zs) :
    ∀ c ∈ zs, ∃ u ∈ ts, c ∈ u := by
  induction h with
  | nil => intro c hc; simp at hc
  | cons h1 h2 ih =>
    rename_i t ts zs' zs
    intro c hc
    rcases h2.mem c hc with h | h
    · exact ⟨t, List.mem_cons_self, h⟩
    · obtain ⟨u, hu, hc'⟩ := ih c h
      exact ⟨u, List.mem_cons_of_mem _ hu, hc'⟩

/-- **Any number of tasks that write to disjoint locations: any interleaving of their writes gives
the heap of running them one after the other.** -/
theorem run_shuffleAll {ts : List (List Act)} {zs : List Act} (hs : ShuffleAll ts zs)
    (hd : TasksDisjoint ts) : ∀ H, run zs H = run ts.flatten H := by
  induction hs with
  | nil => intro H; rfl
  | cons h1 h2 ih =>
    rename_i t ts zs' zs
    intro H
    have hd' : ∀ a ∈ t, ∀ b ∈ zs', a.loc ≠ b.loc := by
      intro a ha b hb
      obtain ⟨u, hu, hbu⟩ := h1.mem b hb
      exact hd.1 a ha u hu b hbu
    rw [run_shuffle h2 hd' H, run_append, ih hd.2]
    simp [run_append]

/-! ## A task's writes are invisible to every value it does not share -/

/-- `o` cannot reach any of the locations `locs`. -/
def Isolated (H : Heap) (o : HVal) (locs : List Nat) : Prop := ∀ l ∈ locs, ¬ o.reaches H l

/-- **No data races.**  Any number of in-place writes to locations that `o` cannot reach leave what
`o` stands for unchanged, and leave `o` unable to reach them. -/
theorem run_isolated (o : HVal) (locs : List Nat) :
    ∀ (acts : List Act) (H : Heap), (∀ a ∈ acts, a.loc ∈ locs) → Isolated H o locs →
      (∀ v, Den H o v → Den (run acts H) o v) ∧ Isolated (run acts H) o locs
  | [], H, _, hi => ⟨fun _ h => h, hi⟩
  | a :: as, H, hl, hi => by
    have hal : a.loc ∈ locs := hl a List.mem_cons_self
    have hn : ¬ RefsReach H o.refs a.loc := hi a.loc hal
    have hd1 : ∀ v, Den H o v → Den (a.apply H) o v := fun v h => den_upd _ h hn
    have hi1 : Isolated (a.apply H) o locs := by
      intro l hlm ⟨r, hr, hreach⟩
      have hr' : ¬ Reach H r a.loc := fun h => hn ⟨r, hr, h⟩
      have := (reach_upd_of_not (a.f (H a.loc)) hr').1 hreach
      exact hi l hlm ⟨r, hr, this⟩
    have ih := run_isolated o locs as (a.apply H) (fun c hc => hl c (List.mem_cons_of_mem _ hc)) hi1
    exact ⟨fun v h => ih.1 v (hd1 v h), ih.2⟩

end Noema.Parallel.Own
