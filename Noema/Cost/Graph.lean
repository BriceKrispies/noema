/-!
# Cost graphs: work and span (WG-6305)

A *cost graph* is the series-parallel dependency graph of one evaluation.  Its leaves are unit
operations; `seq a b` runs `b` after `a`, `par a b` runs the two independently (fork and join are
free: a node that consumes the results of both is the join).

* `work` (W): the number of unit operations, the time on one processor;
* `span` (S): the longest chain of dependent unit operations, the time on unboundedly many;
* `steps`: how many leaves are *reference-machine steps* (`step` leaves).  `fan n` is the other
  kind of leaf: `n` independent unit operations of *data* work (copying `n` bytes, filling `n`
  array slots) that the machine performs inside one primitive step; they all depend on the same
  predecessors and run side by side.

`Noema.Cost.Machine` builds the cost graph of a run of the reference machine; `Noema.Cost.Greedy`
schedules a cost graph on `P` processors and proves the bound `time <= W / P + S`.
-/
namespace Noema.Cost

/-- A series-parallel cost graph. -/
inductive CG where
  /-- no operation -/
  | nil
  /-- one reference-machine step -/
  | step
  /-- `n` independent unit operations of data work -/
  | fan (n : Nat)
  /-- `k` unit operations that depend on each other, one after the other (the depth of a fork
  tree) -/
  | chain (k : Nat)
  | seq (a b : CG)
  | par (a b : CG)
  deriving Inhabited

/-- Work: total number of unit operations. -/
def CG.work : CG → Nat
  | .nil => 0
  | .step => 1
  | .fan n => n
  | .chain k => k
  | .seq a b => a.work + b.work
  | .par a b => a.work + b.work

/-- Span: the longest chain of dependent unit operations. -/
def CG.span : CG → Nat
  | .nil => 0
  | .step => 1
  | .fan n => if n = 0 then 0 else 1
  | .chain k => k
  | .seq a b => a.span + b.span
  | .par a b => max a.span b.span

/-- Number of reference-machine steps. -/
def CG.steps : CG → Nat
  | .nil => 0
  | .step => 1
  | .fan _ => 0
  | .chain _ => 0
  | .seq a b => a.steps + b.steps
  | .par a b => a.steps + b.steps

theorem CG.span_le_work : ∀ g : CG, g.span ≤ g.work
  | .nil => Nat.le_refl _
  | .step => Nat.le_refl _
  | .fan n => by simp only [CG.span, CG.work]; split <;> omega
  | .chain k => Nat.le_refl _
  | .seq a b => by have := a.span_le_work; have := b.span_le_work; simp only [CG.span, CG.work]; omega
  | .par a b => by have := a.span_le_work; have := b.span_le_work; simp only [CG.span, CG.work]; omega

theorem CG.steps_le_work : ∀ g : CG, g.steps ≤ g.work
  | .nil => Nat.le_refl _
  | .step => Nat.le_refl _
  | .fan _ => Nat.zero_le _
  | .chain _ => Nat.zero_le _
  | .seq a b => by have := a.steps_le_work; have := b.steps_le_work; simp only [CG.steps, CG.work]; omega
  | .par a b => by have := a.steps_le_work; have := b.steps_le_work; simp only [CG.steps, CG.work]; omega

theorem CG.span_eq_zero_of_work {g : CG} (h : g.work = 0) : g.span = 0 := by
  have := g.span_le_work; omega

/-- `⌈log₂ n⌉`: the depth of a balanced binary fork tree over `n` leaves. -/
def clog2F : Nat → Nat → Nat
  | 0, _ => 0
  | f + 1, n => if n ≤ 1 then 0 else clog2F f ((n + 1) / 2) + 1

/-- `⌈log₂ n⌉`, by structural recursion on a fuel of `n` (so that it reduces in the kernel). -/
def clog2 (n : Nat) : Nat := clog2F n n

theorem clog2F_stable : ∀ (f g n : Nat), n ≤ f → n ≤ g → clog2F f n = clog2F g n
  | 0, g, n, hf, _ => by
    have : n = 0 := by omega
    subst this; cases g <;> simp [clog2F]
  | f + 1, 0, n, _, hg => by
    have : n = 0 := by omega
    subst this; simp [clog2F]
  | f + 1, g + 1, n, hf, hg => by
    simp only [clog2F]
    by_cases h : n ≤ 1
    · simp [h]
    · simp only [h, ite_false]
      rw [clog2F_stable f g ((n + 1) / 2) (by omega) (by omega)]

theorem clog2_le_one {n : Nat} (h : n ≤ 1) : clog2 n = 0 := by
  cases hn : n with
  | zero => rfl
  | succ m => subst hn; have : m = 0 := by omega
              subst this; rfl

theorem clog2_step {n : Nat} (h : 2 ≤ n) : clog2 n = clog2 ((n + 1) / 2) + 1 := by
  obtain ⟨m, rfl⟩ : ∃ m, n = m + 1 := ⟨n - 1, by omega⟩
  unfold clog2
  simp only [clog2F]
  have : ¬ (m + 1 ≤ 1) := by omega
  simp only [this, ite_false]
  rw [clog2F_stable m ((m + 1 + 1) / 2) ((m + 1 + 1) / 2) (by omega) (by omega)]

theorem clog2_mono_aux : ∀ (n a b : Nat), b ≤ n → a ≤ b → clog2 a ≤ clog2 b
  | 0, a, b, hb, hab => by
    rw [clog2_le_one (by omega), clog2_le_one (by omega)]; exact Nat.le_refl _
  | n + 1, a, b, hb, hab => by
    by_cases hb1 : b ≤ 1
    · rw [clog2_le_one hb1, clog2_le_one (by omega)]; exact Nat.le_refl _
    · by_cases ha : a ≤ 1
      · rw [clog2_le_one ha]; exact Nat.zero_le _
      · rw [clog2_step (n := a) (by omega), clog2_step (n := b) (by omega)]
        have := clog2_mono_aux n ((a + 1) / 2) ((b + 1) / 2) (by omega) (by omega)
        omega

theorem clog2_mono {a b : Nat} (h : a ≤ b) : clog2 a ≤ clog2 b := clog2_mono_aux b a b (Nat.le_refl _) h

/-- **`n` independent unit operations launched by a binary fork tree**: `⌈log₂ n⌉` dependent
forks, then the `n` operations side by side.  Work `n + ⌈log₂ n⌉`, span `⌈log₂ n⌉ + 1` (none when
`n = 0`). -/
def CG.bulk (n : Nat) : CG := .seq (.chain (clog2 n)) (.fan n)

theorem CG.work_bulk (n : Nat) : (CG.bulk n).work = clog2 n + n := rfl
theorem CG.steps_bulk (n : Nat) : (CG.bulk n).steps = 0 := rfl
theorem CG.span_bulk (n : Nat) : (CG.bulk n).span = clog2 n + (if n = 0 then 0 else 1) := rfl

/-! ## Lists of graphs -/

/-- All of the graphs side by side. -/
def parAll : List CG → CG
  | [] => .nil
  | g :: gs => .par g (parAll gs)

/-- All of the graphs one after the other. -/
def seqAll : List CG → CG
  | [] => .nil
  | g :: gs => .seq g (seqAll gs)

/-- Maximum of a list (`0` for the empty list). -/
def listMax : List Nat → Nat
  | [] => 0
  | x :: xs => max x (listMax xs)

theorem le_listMax {x : Nat} : ∀ {xs : List Nat}, x ∈ xs → x ≤ listMax xs
  | [], h => absurd h List.not_mem_nil
  | _ :: _, h => by
      simp only [listMax]
      rcases List.mem_cons.1 h with rfl | h
      · exact Nat.le_max_left _ _
      · have := le_listMax h; exact Nat.le_trans this (Nat.le_max_right _ _)

theorem listMax_le {n : Nat} : ∀ {xs : List Nat}, (∀ x ∈ xs, x ≤ n) → listMax xs ≤ n
  | [], _ => Nat.zero_le _
  | x :: xs, h => by
      have h1 := h x List.mem_cons_self
      have h2 := listMax_le (xs := xs) (fun y hy => h y (List.mem_cons_of_mem _ hy))
      simp only [listMax]; omega

theorem listMax_reverse (xs : List Nat) : listMax xs.reverse = listMax xs :=
  Nat.le_antisymm (listMax_le fun _ hx => le_listMax (List.mem_reverse.1 hx))
    (listMax_le fun _ hx => le_listMax (List.mem_reverse.2 hx))

theorem work_parAll : ∀ gs : List CG, (parAll gs).work = (gs.map CG.work).sum
  | [] => rfl
  | g :: gs => by simp [parAll, CG.work, work_parAll gs]

theorem steps_parAll : ∀ gs : List CG, (parAll gs).steps = (gs.map CG.steps).sum
  | [] => rfl
  | g :: gs => by simp [parAll, CG.steps, steps_parAll gs]

theorem span_parAll : ∀ gs : List CG, (parAll gs).span = listMax (gs.map CG.span)
  | [] => rfl
  | g :: gs => by simp [parAll, CG.span, listMax, span_parAll gs]

theorem work_seqAll : ∀ gs : List CG, (seqAll gs).work = (gs.map CG.work).sum
  | [] => rfl
  | g :: gs => by simp [seqAll, CG.work, work_seqAll gs]

theorem steps_seqAll : ∀ gs : List CG, (seqAll gs).steps = (gs.map CG.steps).sum
  | [] => rfl
  | g :: gs => by simp [seqAll, CG.steps, steps_seqAll gs]

theorem span_seqAll : ∀ gs : List CG, (seqAll gs).span = (gs.map CG.span).sum
  | [] => rfl
  | g :: gs => by simp [seqAll, CG.span, span_seqAll gs]

end Noema.Cost
