import Noema.Semantics.Equiv
/-!
# Stuttering simulations imply observational equivalence

A generic tool, independent of rewriting.  A relation `R` between
configurations of program `P₁` and configurations of program `P₂` is a
*stuttering bisimulation* (`IsSim`) when from any related pair both sides can
take finitely many silent (`.next`) steps to reach either

* again a related pair, with *both* sides having taken at least one step, or
* a pair of terminal steps that agree observationally (`TM`): equal observed
  values, equal failure messages, both stuck, or effect requests with the same
  operation and observed argument whose continuations are related for every
  response.

Because the condition is symmetric, one proof covers both directions, and
`xobsEq_of_isSim` concludes that related configurations have the same
terminating behaviours and the same reachable traces under every effect
environment (`XObsEq`, observational equivalence across two programs;
`XObsEq P P` is `CObsEq P`).
-/
namespace Noema.Rewrite

/-- `n` silent machine steps from `c` to `c'`. -/
def Silent (P : Program) : Nat → Config → Config → Prop
  | 0, c, c' => c = c'
  | n + 1, c, c' => ∃ c'', step P c = .next c'' ∧ Silent P n c'' c'

theorem Silent.refl (P : Program) (c : Config) : Silent P 0 c c := rfl

theorem Silent.cons {P : Program} {c c' c'' : Config} {n : Nat} (h : step P c = .next c')
    (h2 : Silent P n c' c'') : Silent P (n + 1) c c'' := ⟨c', h, h2⟩

theorem Silent.one {P : Program} {c c' : Config} (h : step P c = .next c') : Silent P 1 c c' :=
  ⟨c', h, rfl⟩

theorem Silent.trans {P : Program} : ∀ {a b : Nat} {c₁ c₂ c₃ : Config},
    Silent P a c₁ c₂ → Silent P b c₂ c₃ → Silent P (a + b) c₁ c₃
  | 0, b, _, _, _, h1, h2 => by
    have h1' : _ = _ := h1
    subst h1'; simpa using h2
  | a + 1, b, _, _, _, ⟨c'', hs, h⟩, h2 => by
    rw [Nat.add_right_comm]; exact ⟨c'', hs, Silent.trans h h2⟩

theorem behave_silent {P : Program} {σ : EffEnv} : ∀ {n : Nat} {c c' : Config},
    Silent P n c c' → ∀ (m : Nat) (h : List ObsEvent), behave P σ (m + n) h c = behave P σ m h c'
  | 0, _, _, hs, m, h => by
    have hs' : _ = _ := hs
    subst hs'; rfl
  | n + 1, _, _, ⟨c'', hs, h2⟩, m, h => by
    rw [← Nat.add_assoc]; simp only [behave, hs]; exact behave_silent h2 m h

theorem behave_silent_le {P : Program} {σ : EffEnv} : ∀ {n : Nat} {c c' : Config},
    Silent P n c c' → ∀ (m : Nat) (h : List ObsEvent), m ≤ n → behave P σ m h c = (h, .running)
  | _, _, _, _, 0, _, _ => rfl
  | 0, _, _, _, _ + 1, _, hle => absurd hle (by omega)
  | n + 1, _, _, ⟨c'', hs, h2⟩, m + 1, h, hle => by
    simp only [behave, hs]; exact behave_silent_le h2 m h (by omega)

/-- Observationally matching terminal steps. -/
def TM (R : Config → Config → Prop) : Step → Step → Prop
  | .done v, .done v' => v.observe = v'.observe
  | .failed m, .failed m' => m = m'
  | .stuck _, .stuck _ => True
  | .request op v k, .request op' v' k' =>
      op = op' ∧ v.observe = v'.observe ∧ ∀ r, R (.ret r k) (.ret r k')
  | _, _ => False

theorem TM.flip {R : Config → Config → Prop} : ∀ {s₁ s₂ : Step}, TM R s₁ s₂ → TM (fun a b => R b a) s₂ s₁
  | .done _, .done _, h => h.symm
  | .failed _, .failed _, h => h.symm
  | .stuck _, .stuck _, _ => trivial
  | .request _ _ _, .request _ _ _, ⟨h1, h2, h3⟩ => ⟨h1.symm, h2.symm, h3⟩
  | .next _, _, h | .done _, .next _, h | .done _, .request _ _ _, h | .done _, .failed _, h
  | .done _, .stuck _, h | .request _ _ _, .next _, h | .request _ _ _, .done _, h
  | .request _ _ _, .failed _, h | .request _ _ _, .stuck _, h | .failed _, .next _, h
  | .failed _, .done _, h | .failed _, .request _ _ _, h | .failed _, .stuck _, h
  | .stuck _, .next _, h | .stuck _, .done _, h | .stuck _, .request _ _ _, h
  | .stuck _, .failed _, h => h.elim

/-- One round of the stuttering simulation from a related pair. -/
def Joint (P₁ P₂ : Program) (R : Config → Config → Prop) (c₁ c₂ : Config) : Prop :=
  ∃ i j c₁' c₂', Silent P₁ i c₁ c₁' ∧ Silent P₂ j c₂ c₂' ∧
    ((0 < i ∧ 0 < j ∧ R c₁' c₂') ∨ TM R (step P₁ c₁') (step P₂ c₂'))

/-- `R` is a stuttering bisimulation. -/
def IsSim (P₁ P₂ : Program) (R : Config → Config → Prop) : Prop :=
  ∀ c₁ c₂, R c₁ c₂ → Joint P₁ P₂ R c₁ c₂

theorem Joint.flip {P₁ P₂ : Program} {R : Config → Config → Prop} {c₁ c₂ : Config}
    (h : Joint P₁ P₂ R c₁ c₂) : Joint P₂ P₁ (fun a b => R b a) c₂ c₁ := by
  obtain ⟨i, j, c₁', c₂', h1, h2, h3 | h3⟩ := h
  · exact ⟨j, i, c₂', c₁', h2, h1, .inl ⟨h3.2.1, h3.1, h3.2.2⟩⟩
  · exact ⟨j, i, c₂', c₁', h2, h1, .inr h3.flip⟩

theorem IsSim.flip {P₁ P₂ : Program} {R : Config → Config → Prop} (h : IsSim P₁ P₂ R) :
    IsSim P₂ P₁ (fun a b => R b a) :=
  fun _ _ hr => (h _ _ hr).flip

/-- Prefixing silent steps on both sides preserves a simulation round. -/
theorem Joint.prefix {P₁ P₂ : Program} {R : Config → Config → Prop} {c₁ c₂ d₁ d₂ : Config} {a b : Nat}
    (ha : Silent P₁ a c₁ d₁) (hb : Silent P₂ b c₂ d₂) (h : Joint P₁ P₂ R d₁ d₂) : Joint P₁ P₂ R c₁ c₂ := by
  obtain ⟨i, j, c₁', c₂', h1, h2, h3 | h3⟩ := h
  · exact ⟨a + i, b + j, c₁', c₂', ha.trans h1, hb.trans h2, .inl ⟨by omega, by omega, h3.2.2⟩⟩
  · exact ⟨a + i, b + j, c₁', c₂', ha.trans h1, hb.trans h2, .inr h3⟩

theorem Joint.step {P₁ P₂ : Program} {R : Config → Config → Prop} {c₁ c₂ c₁' c₂' : Config}
    (h1 : Noema.step P₁ c₁ = .next c₁') (h2 : Noema.step P₂ c₂ = .next c₂') (h : R c₁' c₂') :
    Joint P₁ P₂ R c₁ c₂ :=
  ⟨1, 1, c₁', c₂', .one h1, .one h2, .inl ⟨Nat.one_pos, Nat.one_pos, h⟩⟩

theorem Joint.term {P₁ P₂ : Program} {R : Config → Config → Prop} {c₁ c₂ : Config}
    (h : TM R (Noema.step P₁ c₁) (Noema.step P₂ c₂)) : Joint P₁ P₂ R c₁ c₂ :=
  ⟨0, 0, c₁, c₂, rfl, rfl, .inr h⟩

/-- Every fuel-bounded behaviour of the left side is one of the right side. -/
theorem sim_behave {P₁ P₂ : Program} {R : Config → Config → Prop} (hR : IsSim P₁ P₂ R) (σ : EffEnv) :
    ∀ (n : Nat) (h : List ObsEvent) (c₁ c₂ : Config), R c₁ c₂ →
      ∃ m, behave P₁ σ n h c₁ = behave P₂ σ m h c₂ := by
  intro n
  induction n using Nat.strongRecOn with
  | ind n ih =>
    intro h c₁ c₂ hr
    obtain ⟨i, j, c₁', c₂', h1, h2, h3⟩ := hR c₁ c₂ hr
    by_cases hn : n ≤ i
    · exact ⟨0, behave_silent_le h1 n h hn⟩
    obtain ⟨n', rfl⟩ : ∃ n', n = n' + i := ⟨n - i, by omega⟩
    rw [behave_silent h1]
    rcases h3 with ⟨hi, _, hr'⟩ | htm
    · obtain ⟨m', hm'⟩ := ih n' (by omega) h c₁' c₂' hr'
      exact ⟨m' + j, by rw [behave_silent h2, hm']⟩
    · obtain ⟨n'', rfl⟩ : ∃ n'', n' = n'' + 1 := ⟨n' - 1, by omega⟩
      revert htm
      cases hs₁ : Noema.step P₁ c₁' <;> cases hs₂ : Noema.step P₂ c₂' <;> intro htm <;>
        simp only [TM] at htm
      case done.done v v' =>
        exact ⟨1 + j, by rw [behave_silent h2]; simp [behave, hs₁, hs₂, htm]⟩
      case failed.failed m m' =>
        exact ⟨1 + j, by rw [behave_silent h2]; simp [behave, hs₁, hs₂, htm]⟩
      case stuck.stuck =>
        exact ⟨1 + j, by rw [behave_silent h2]; simp [behave, hs₁, hs₂]⟩
      case request.request op v k op' v' k' =>
        obtain ⟨hop, hv, hk⟩ := htm
        subst hop
        cases hσ : σ h op v.observe with
        | none =>
          exact ⟨1 + j, by rw [behave_silent h2]; simp [behave, hs₁, hs₂, hσ, ← hv]⟩
        | some r =>
          obtain ⟨m'', hm''⟩ := ih n'' (by omega) _ _ _ (hk r)
          refine ⟨(m'' + 1) + j, ?_⟩
          rw [behave_silent h2]
          simp only [behave, hs₁, hs₂, hσ, ← hv]
          exact hm''

/-- Observational equivalence of configurations of two programs. -/
def XObsEq (P₁ P₂ : Program) (c₁ c₂ : Config) : Prop :=
  ∀ σ : EffEnv, (∀ b, Converges P₁ σ c₁ b ↔ Converges P₂ σ c₂ b) ∧
    (∀ t, Reaches P₁ σ c₁ t ↔ Reaches P₂ σ c₂ t)

theorem xobsEq_iff_cobsEq {P : Program} {c₁ c₂ : Config} : XObsEq P P c₁ c₂ ↔ CObsEq P c₁ c₂ :=
  Iff.rfl

/-- **Simulation theorem.**  Configurations related by a stuttering
bisimulation are observationally equivalent. -/
theorem xobsEq_of_isSim {P₁ P₂ : Program} {R : Config → Config → Prop} (hR : IsSim P₁ P₂ R)
    {c₁ c₂ : Config} (hc : R c₁ c₂) : XObsEq P₁ P₂ c₁ c₂ := by
  intro σ
  have fwd := sim_behave hR σ
  have bwd := sim_behave hR.flip σ
  refine ⟨fun b => ⟨?_, ?_⟩, fun t => ⟨?_, ?_⟩⟩
  · rintro ⟨n, rfl, hn⟩
    obtain ⟨m, hm⟩ := fwd n [] c₁ c₂ hc
    exact ⟨m, hm.symm, hn⟩
  · rintro ⟨n, rfl, hn⟩
    obtain ⟨m, hm⟩ := bwd n [] c₂ c₁ hc
    exact ⟨m, hm.symm, hn⟩
  · rintro ⟨n, rfl⟩
    obtain ⟨m, hm⟩ := fwd n [] c₁ c₂ hc
    exact ⟨m, by rw [hm]⟩
  · rintro ⟨n, rfl⟩
    obtain ⟨m, hm⟩ := bwd n [] c₂ c₁ hc
    exact ⟨m, by rw [hm]⟩

theorem XObsEq.trans {P₁ P₂ P₃ : Program} {c₁ c₂ c₃ : Config} (h₁ : XObsEq P₁ P₂ c₁ c₂)
    (h₂ : XObsEq P₂ P₃ c₂ c₃) : XObsEq P₁ P₃ c₁ c₃ :=
  fun σ => ⟨fun b => ((h₁ σ).1 b).trans ((h₂ σ).1 b), fun t => ((h₁ σ).2 t).trans ((h₂ σ).2 t)⟩

theorem XObsEq.symm {P₁ P₂ : Program} {c₁ c₂ : Config} (h : XObsEq P₁ P₂ c₁ c₂) : XObsEq P₂ P₁ c₂ c₁ :=
  fun σ => ⟨fun b => ((h σ).1 b).symm, fun t => ((h σ).2 t).symm⟩

end Noema.Rewrite
