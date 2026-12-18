import Noema.Sim.Lockstep

/-!
# Finite private computation between observable requests

An administrative step is deterministic, takes no host input, and emits
nothing. A rank proves it cannot silently diverge. The next scheduler slot
is consumed only by the original system's move or stop, which can itself
be silent. Only those private steps whose erasure preserves the state
relation can be hidden. An optional budget charges each private step plus
one transition. It makes exhaustion an explicit terminal observation.
-/
namespace Noema.Lockstep

structure Administration (S : Type) where
  next : S → Option S
  rank : S → Nat
  decreases : ∀ s t, next s = some t → rank t < rank s

namespace Administration

variable {S T I X Y : Type} (a : Administration S)

/-- The unique stable state and the exact number of administrative steps. -/
def finish (s : S) : S × Nat :=
  match h : a.next s with
  | none => (s, 0)
  | some t => let r := finish t; (r.1, r.2 + 1)
termination_by a.rank s
decreasing_by exact a.decreases _ _ h

theorem finite (s : S) :
    a.next (a.finish s).1 = none ∧ (a.finish s).2 ≤ a.rank s := by
  rw [finish]
  split
  · exact ⟨by assumption, Nat.zero_le _⟩
  next t h =>
    obtain ⟨stable, cost⟩ := finite t
    exact ⟨stable, Nat.le_trans (Nat.succ_le_succ cost) (a.decreases _ _ h)⟩
termination_by a.rank s
decreasing_by apply a.decreases; assumption

def observe (sys : System I S X) : System I S X where
  move s := sys.move (a.finish s).1
  stop s := sys.stop (a.finish s).1

/-- A bounded observer reports timeout before the next observable request
if even its private preparation and the request do not fit. -/
def charged (sys : System I S X) : System I (S × Nat) (Option X) where
  move p i tr q :=
    let cost := (a.finish p.1).2 + 1
    cost ≤ p.2 ∧ q.2 = p.2 - cost ∧ sys.move (a.finish p.1).1 i tr q.1
  stop p i tr o q :=
    let cost := (a.finish p.1).2 + 1
    (p.2 < cost ∧ tr = [] ∧ o = none ∧ q = (p.1, 0)) ∨
    (cost ≤ p.2 ∧ q.2 = p.2 - cost ∧
      ∃ x, o = some x ∧ sys.stop (a.finish p.1).1 i tr x q.1)

variable {a : Administration S} {b : Administration T}
  {A : System I S X} {B : System I T Y} {R : S → T → Prop} {V : X → Y → Prop}

/-- Only stable states need a matching observable transition. -/
structure Refinement (a : Administration S) (b : Administration T)
    (A : System I S X) (B : System I T Y) (R : S → T → Prop) (V : X → Y → Prop) : Prop where
  left : ∀ {s t u}, R s t → a.next s = some u → R u t
  right : ∀ {s t u}, R s t → b.next t = some u → R s u
  move : ∀ {s t i tr u}, R s t → a.next s = none → b.next t = none →
    A.move s i tr u → ∃ v, B.move t i tr v ∧ R u v
  stop : ∀ {s t i tr x u}, R s t → a.next s = none → b.next t = none →
    A.stop s i tr x u → ∃ y v, B.stop t i tr y v ∧ V x y ∧ R u v

private theorem stableRel (s : S) (P : S → Prop) (hs : P s)
    (step : ∀ {v w}, P v → a.next v = some w → P w) : P (a.finish s).1 := by
  rw [finish]
  split
  · exact hs
  next t h => exact stableRel t P (step hs h) step
termination_by a.rank s
decreasing_by apply a.decreases; assumption

private theorem ready (f : Refinement a b A B R V) {s t} (h : R s t) :
    R (a.finish s).1 (b.finish t).1 :=
  stableRel t (R (a.finish s).1) (stableRel s (fun u => R u t) h f.left) f.right

private theorem simulate (f : Refinement a b A B R V) :
    Simulation (a.observe A) (b.observe B) R V where
  move h := f.move (ready f h) (a.finite _).1 (b.finite _).1
  stop h := f.stop (ready f h) (a.finite _).1 (b.finite _).1

theorem bisim (f : Refinement a b A B R V)
    (g : Refinement b a B A (fun t s => R s t) (fun y x => V x y)) :
    Bisimulation (a.observe A) (b.observe B) R V :=
  ⟨simulate f, simulate g⟩

def BudgetRel (R : S → T → Prop) (p : S × Nat) (q : T × Nat) := R p.1 q.1 ∧ p.2 = q.2

private theorem chargeSim (f : Refinement a b A B R V)
    (cost : ∀ s t, R s t → (a.finish s).2 = (b.finish t).2) :
    Simulation (a.charged A) (b.charged B) (BudgetRel R) (Related V) where
  move := by
    intro p q i tr u rel step
    obtain ⟨ok, spent, m⟩ := step
    obtain ⟨v, mv, r⟩ := (simulate f).move rel.1 m
    have eq := cost _ _ rel.1
    exact ⟨(v,u.2), ⟨by rw [← eq, ← rel.2]; exact ok, by simp only [← eq, ← rel.2]; exact spent,
      mv⟩, r, rfl⟩
  stop := by
    intro p q i tr x u rel step
    have eq := cost _ _ rel.1
    rcases step with ⟨short, rfl, rfl, rfl⟩ | ⟨ok, spent, z, rfl, m⟩
    · exact ⟨none, (q.1,0), .inl ⟨by rw [← eq, ← rel.2]; exact short, rfl, rfl, rfl⟩,
        trivial, rel.1, rfl⟩
    · obtain ⟨y, v, mv, out, r⟩ := (simulate f).stop rel.1 m
      exact ⟨some y, (v,u.2), .inr ⟨by rw [← eq, ← rel.2]; exact ok,
        by simp only [← eq, ← rel.2]; exact spent, y, rfl, mv⟩, out, r, rfl⟩

theorem charged_bisim (f : Refinement a b A B R V)
    (g : Refinement b a B A (fun t s => R s t) (fun y x => V x y))
    (cost : ∀ s t, R s t → (a.finish s).2 = (b.finish t).2) :
    Bisimulation (a.charged A) (b.charged B) (BudgetRel R) (Related V) where
  forward := chargeSim f cost
  backward := by
    have rev := chargeSim g (fun t s h => (cost s t h).symm)
    constructor
    · intro p q i tr u h step
      obtain ⟨v, mv, r⟩ := rev.move (s := p) (b := q) ⟨h.1,h.2.symm⟩ step
      exact ⟨v, mv, r.1, r.2.symm⟩
    · intro p q i tr x u h step
      obtain ⟨y,v,mv,out,r⟩ := rev.stop (s := p) (b := q) ⟨h.1,h.2.symm⟩ step
      exact ⟨y,v,mv,by cases x <;> cases y <;> exact out,r.1,r.2.symm⟩

end Administration
end Noema.Lockstep
