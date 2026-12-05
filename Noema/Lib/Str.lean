import Noema.Core.Syntax
/-!
# String order (WG-6259)

`strLt` is the reference meaning of the kernel primitive `str.lt` (`Prim.strLt`, ingested from
`String.lt`): the lexicographic order on code points.  Lean's `String` order is the order of
the character lists, and the UTF-8 encoding preserves it, so this is the order of the bytes
too.  `strCmp` is the three-way comparison used as the key order of finite maps.
-/
namespace Noema.Lib

/-- Three-way comparison of keys (the key order of `Noema.Lib.Map`). -/
inductive Cmp where
  | lt
  | eq
  | gt

/-- Kernel primitive `str.lt`: `a < b` in the code point order. -/
def strLt (a b : String) : Bool := decide (a < b)

/-- Three-way string comparison. -/
def strCmp (a b : String) : Cmp :=
  if strLt a b then .lt else if a = b then .eq else .gt

theorem strCmp_def (a b : String) :
    strCmp a b = if a < b then Cmp.lt else if a = b then Cmp.eq else Cmp.gt := by
  unfold strCmp strLt
  simp

theorem strCmp_eq_iff (a b : String) : strCmp a b = .eq ↔ a = b := by
  rw [strCmp_def]
  by_cases h1 : a < b
  · have n : ¬ a = b := fun e => by subst e; exact Std.lt_irrefl h1
    simp [h1, n]
  · by_cases h2 : a = b
    · subst h2; simp [Std.lt_irrefl]
    · simp [h1, h2]

theorem strCmp_swap (a b : String) : strCmp a b = .gt ↔ strCmp b a = .lt := by
  rw [strCmp_def, strCmp_def]
  rcases Std.lt_trichotomy a b with h | h | h
  · have n1 : ¬ b < a := Std.not_gt_of_lt h
    have n2 : ¬ b = a := by intro e; subst e; exact Std.lt_irrefl h
    simp [h, n1, n2]
  · subst h
    simp [Std.lt_irrefl]
  · have n1 : ¬ a < b := Std.not_gt_of_lt h
    have n2 : ¬ a = b := by intro e; subst e; exact Std.lt_irrefl h
    simp [h, n1, n2]

theorem strCmp_trans (a b c : String) : strCmp a b = .lt → strCmp b c = .lt → strCmp a c = .lt := by
  intro h1 h2
  have hab : a < b := by
    by_cases hn : a < b
    · exact hn
    · simp [strCmp_def, hn] at h1
      by_cases e : a = b <;> simp [e] at h1
  have hbc : b < c := by
    by_cases hn : b < c
    · exact hn
    · simp [strCmp_def, hn] at h2
      by_cases e : b = c <;> simp [e] at h2
  simp [strCmp_def, Std.lt_trans hab hbc]

end Noema.Lib
