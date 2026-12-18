import Noema.Sim.Administrative

open Noema.Lockstep Noema.Lockstep.Administration

private def countdown : Administration Nat where
  next n := if n = 0 then none else some (n - 1)
  rank n := n
  decreases := by
    intro s t h
    split at h
    · contradiction
    · cases h
      omega

private def done : System Unit Nat Bool where
  move _ _ _ _ := False
  stop s _ t x f := t = [] ∧ x = true ∧ f = s

#guard countdown.finish 3 == (0,3)
#guard countdown.finish 0 == (0,0)

private theorem costThree : countdown.finish 3 = (0,3) := by
  have step (n : Nat) : countdown.finish (n+1) =
      ((countdown.finish n).1, (countdown.finish n).2+1) := by
    rw [finish]
    simp [countdown]
  have zero : countdown.finish 0 = (0,0) := by rw [finish]; rfl
  rw [step 2, step 1, step 0, zero]

-- Hiding computation must not hide a resource limit.
example : (countdown.charged done).stop (3,3) () [] none (3,0) :=
  Or.inl ⟨by simp [costThree], rfl, rfl, rfl⟩

example : (countdown.charged done).stop (3,4) () [] (some true) (0,0) :=
  Or.inr ⟨by simp [costThree], by simp [costThree], true, rfl, rfl, rfl, by simp [costThree]⟩

example : ¬ (countdown.charged done).stop (3,3) () [] (some true) (0,0) := by
  rintro (⟨_, _, h, _⟩ | ⟨h, _⟩)
  · cases h
  · simp [costThree] at h
