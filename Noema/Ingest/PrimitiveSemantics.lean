import Noema.Parallel.BigStep

/-!
# Evaluation rules for translated arithmetic

Each rule uses the reference machine's big-step relation. In the translations
with two lets, the second operand is evaluated with the first already bound.
The guard then sees the second at index 0 and the first at index 1.
-/
namespace Noema.Ingest
open Noema.Parallel

/-- A Lean natural number represented by a nonnegative kernel integer. -/
def natValue (n : Nat) : Value := .lit (.int (.ofNat n))

variable {P : Program} {env : List Value} {a b : Expr}

theorem ev_u8_nat {x : UInt8} (ha : Ev P env a (.lit (.u8 x))) :
    Ev P env (.prim (.iToInt .u8) [a]) (natValue x.toNat) :=
  ev_prim1 ha rfl

section
variable {x y : Nat}

theorem ev_nat_add (ha : Ev P env a (natValue x)) (hb : Ev P env b (natValue y)) :
    Ev P env (.prim .intAdd [a, b]) (natValue (x + y)) :=
  ev_prim2 ha hb rfl

theorem ev_nat_mul (ha : Ev P env a (natValue x)) (hb : Ev P env b (natValue y)) :
    Ev P env (.prim .intMul [a, b]) (natValue (x * y)) :=
  ev_prim2 ha hb rfl

theorem ev_nat_le (ha : Ev P env a (natValue x)) (hb : Ev P env b (natValue y)) :
    Ev P env (.prim .intLe [a, b]) (.lit (.bool (decide (x ≤ y)))) := by
  rw [show decide (x ≤ y) = decide ((x : Int) ≤ y) by simp]
  exact ev_prim2 ha hb rfl

theorem ev_nat_max (ha : Ev P env a (natValue x)) (hb : Ev P env b (natValue y)) :
    Ev P env (.ite (.prim .intLe [a, b]) b a) (natValue (max x y)) := by
  refine ev_ite (ev_nat_le ha hb) ?_
  by_cases h : x ≤ y
  · simpa only [h, decide_true, ↓reduceIte, Nat.max_eq_right h] using hb
  · simpa only [h, decide_false, Bool.false_eq_true, ↓reduceIte,
      Nat.max_eq_left (Nat.le_of_not_ge h)] using ha

/-- Saturating subtraction, including equality and underflow. -/
theorem ev_nat_sub (ha : Ev P env a (natValue x)) (hb : Ev P (natValue x :: env) b (natValue y)) :
    Ev P env (.letE a (.letE b (.ite (.prim .intLe [.var 1, .var 0])
      (.lit (.int 0)) (.prim .intSub [.var 1, .var 0])))) (natValue (x - y)) := by
  refine ev_let ha (ev_let hb (ev_ite (ev_nat_le (x := x) (y := y) (ev_var rfl) (ev_var rfl)) ?_))
  by_cases h : x ≤ y
  · simp only [h, decide_true, ↓reduceIte, Nat.sub_eq_zero_of_le h]
    exact ev_lit
  · simp only [h, decide_false, Bool.false_eq_true, ↓reduceIte]
    change Ev _ _ _ (.lit (.int ((x - y : Nat) : Int)))
    rw [Int.ofNat_sub (Nat.le_of_not_ge h)]
    exact ev_prim2 (ev_var rfl) (ev_var rfl) rfl

end

private theorem ev_guarded {x y r : Int} {p : Prim} {z : Expr}
    (ha : Ev P env a (.lit (.int x))) (hb : Ev P (.lit (.int x) :: env) b (.lit (.int y)))
    (hz : y = 0 → Ev P (.lit (.int y) :: .lit (.int x) :: env) z (.lit (.int r)))
    (hp : y ≠ 0 → primFinish p [.lit (.int x), .lit (.int y)] [] = .next (.ret (.lit (.int r)) [])) :
    Ev P env (.letE a (.letE b (.ite (.prim .intEq [.var 0, .lit (.int 0)])
      z (.prim p [.var 1, .var 0])))) (.lit (.int r)) := by
  refine ev_let ha (ev_let hb (ev_ite (b := decide (y = 0)) (ev_prim2 (ev_var rfl) ev_lit rfl) ?_))
  by_cases h : y = 0
  · rw [ite_eq_left (decide_eq_true h)]
    exact hz h
  · rw [ite_eq_right (by simp [h])]
    exact ev_prim2 (ev_var rfl) (ev_var rfl) (hp h)

/-- The guard implements Lean's division by zero, bypassing the failing primitive. -/
theorem ev_int_div {x y : Int}
    (ha : Ev P env a (.lit (.int x))) (hb : Ev P (.lit (.int x) :: env) b (.lit (.int y))) :
    Ev P env (.letE a (.letE b (.ite (.prim .intEq [.var 0, .lit (.int 0)])
      (.lit (.int 0)) (.prim .intDiv [.var 1, .var 0])))) (.lit (.int (x / y))) := by
  refine ev_guarded ha hb ?_ ?_
  · intro h
    rw [h, Int.ediv_zero]
    exact ev_lit
  · intro h
    simp [primFinish, Prim.arrOp?, Value.asLit, Prim.eval, litBin, Lit.getInt, Except.map, h]

/-- With zero divisor the translated remainder returns the dividend. -/
theorem ev_int_mod {x y : Int}
    (ha : Ev P env a (.lit (.int x))) (hb : Ev P (.lit (.int x) :: env) b (.lit (.int y))) :
    Ev P env (.letE a (.letE b (.ite (.prim .intEq [.var 0, .lit (.int 0)])
      (.var 1) (.prim .intMod [.var 1, .var 0])))) (.lit (.int (x % y))) := by
  refine ev_guarded ha hb ?_ ?_
  · intro h
    rw [h, Int.emod_zero]
    exact ev_var rfl
  · intro h
    simp [primFinish, Prim.arrOp?, Value.asLit, Prim.eval, litBin, Lit.getInt, Except.map, h]

theorem ev_nat_div {x y : Nat}
    (ha : Ev P env a (natValue x)) (hb : Ev P (natValue x :: env) b (natValue y)) :
    Ev P env (.letE a (.letE b (.ite (.prim .intEq [.var 0, .lit (.int 0)])
      (.lit (.int 0)) (.prim .intDiv [.var 1, .var 0])))) (natValue (x / y)) :=
  ev_int_div (x := x) (y := y) ha hb

theorem ev_nat_mod {x y : Nat}
    (ha : Ev P env a (natValue x)) (hb : Ev P (natValue x :: env) b (natValue y)) :
    Ev P env (.letE a (.letE b (.ite (.prim .intEq [.var 0, .lit (.int 0)])
      (.var 1) (.prim .intMod [.var 1, .var 0])))) (natValue (x % y)) :=
  ev_int_mod (x := x) (y := y) ha hb

end Noema.Ingest
