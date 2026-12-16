import Noema.Parallel.BigStep

/-!
# Constructor and case evaluation for ingested programs

The reference machine collects constructor fields in source order. When a case arm
binds those fields, its last field is the innermost de Bruijn variable.
-/
namespace Noema.Ingest
open Noema.Parallel

/-- Evaluating every field gives the constructor value with those fields in order. -/
theorem ev_con {P : Program} {env : List Value} {t : TypeId} {ts : List Ty} {i : Nat}
    {args : List Expr} {vs : List Value} (h : Forall2 (Ev P env) args vs) :
    Ev P env (.con t ts i args) (.con t i vs) := by
  have fields : Evs (HE P env) args (.vals vs) := by
    induction h with
    | nil => rfl
    | cons ha _ ih => exact Or.inl ⟨_, .vals _, ha, ih, rfl⟩
  unfold Ev
  rw [halts_con]
  refine ⟨.vals vs, fields, ?_⟩
  simp only [JoinOut, JK.apply, HaltsS]
  exact .done rfl

theorem ev_con0 {P : Program} {env : List Value} {t : TypeId} {ts : List Ty} {i : Nat} :
    Ev P env (.con t ts i []) (.con t i []) :=
  ev_con .nil

theorem ev_con1 {P : Program} {env : List Value} {t : TypeId} {ts : List Ty} {i : Nat}
    {a : Expr} {x : Value} (ha : Ev P env a x) :
    Ev P env (.con t ts i [a]) (.con t i [x]) :=
  ev_con (.cons ha .nil)

theorem ev_con2 {P : Program} {env : List Value} {t : TypeId} {ts : List Ty} {i : Nat}
    {a b : Expr} {x y : Value} (ha : Ev P env a x) (hb : Ev P env b y) :
    Ev P env (.con t ts i [a, b]) (.con t i [x, y]) :=
  ev_con (.cons ha (.cons hb .nil))

/-- The constructor index selects the arm. Its fields extend the original environment. -/
theorem ev_case {P : Program} {env : List Value} {s alt : Expr} {alts : List Expr}
    {t : TypeId} {i : Nat} {vs : List Value} {v : Value}
    (hs : Ev P env s (.con t i vs)) (hi : alts[i]? = some alt)
    (hb : Ev P (vs.reverse ++ env) alt v) : Ev P env (.case s alts) v := by
  unfold Ev
  rw [halts_iff_step]
  simp only [step]
  show Halts P (Config.pushK (.eval s env []) [Frame.caseAlts env alts]) _
  rw [halts_pushK_iff]
  refine Or.inl ⟨_, halts_fin_iff.1 hs, ?_⟩
  rw [halts_iff_step]
  simp only [step, hi]
  exact hb

/-- Encode lists using constructor 0 for nil and constructor 1 for cons. -/
def listValue {α : Type} (t : TypeId) (encode : α → Value) : List α → Value
  | [] => .con t 0 []
  | x :: xs => .con t 1 [encode x, listValue t encode xs]

theorem listValue_injective {α : Type} (t : TypeId) {encode : α → Value}
    (hencode : Function.Injective encode) : Function.Injective (listValue t encode) := by
  intro xs ys h
  induction xs generalizing ys with
  | nil => cases ys <;> simp [listValue] at *
  | cons x xs ih =>
    cases ys with
    | nil => simp [listValue] at h
    | cons y ys =>
      simp [listValue] at h
      rw [hencode h.1, ih h.2]

end Noema.Ingest
