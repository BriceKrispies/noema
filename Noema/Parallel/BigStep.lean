import Noema.Parallel.Seq
/-!
# A big-step reading of the reference machine (WG-6306)

`Ev P env e v`: the expression `e` evaluated in `env` by itself halts with the value `v`.  The rules
below are the theorems of `Noema.Parallel.Context` and `Noema.Parallel.Seq` (a part of a bigger
computation is a computation of its own) read as the usual big-step rules; they are how the
reference definitions of data-parallel operations (`Noema.Parallel.reduceFn`) are proved correct
without stepping the machine.
-/
namespace Noema.Parallel
open Noema

/-- `e` in `env`, evaluated by itself, halts with the value `v`. -/
def Ev (P : Program) (env : List Value) (e : Expr) (v : Value) : Prop :=
  Halts P (.eval e env []) (.value v)

/-- Applying the function value `fv` to `av` (the join step of an application) gives `v`. -/
def ApV (P : Program) (fv av v : Value) : Prop := HaltsS P (JK.apply .app [fv, av] []) (.value v)

theorem ev_var {P : Program} {env : List Value} {i : Nat} {v : Value} (h : env[i]? = some v) :
    Ev P env (.var i) v :=
  .next (c' := .ret v []) (by simp [step, h]) (.done rfl)

theorem ev_lit {P : Program} {env : List Value} {l : Lit} : Ev P env (.lit l) (.lit l) :=
  .next (c' := .ret (.lit l) []) (by simp [step]) (.done rfl)

theorem ev_fn {P : Program} {env : List Value} {d : Ty} {e : List EffId} {c : Ty} {b : Expr} :
    Ev P env (.fn d e c b) (.clo env b) :=
  .next (c' := .ret (.clo env b) []) (by simp [step]) (.done rfl)

/-- A first-order primitive with two evaluated arguments. -/
theorem ev_prim2 {P : Program} {env : List Value} {p : Prim} {a b : Expr} {x y v : Value}
    (hx : Ev P env a x) (hy : Ev P env b y) (hp : primFinish p [x, y] [] = .next (.ret v [])) :
    Ev P env (.prim p [a, b]) v := by
  unfold Ev
  rw [halts_prim]
  refine ⟨.vals [x, y], Or.inl ⟨x, .vals [y], hx, Or.inl ⟨y, .vals [], hy, rfl, rfl⟩, rfl⟩, ?_⟩
  simp only [JoinOut, JK.apply, hp, HaltsS]
  exact .done rfl

/-- A primitive with one evaluated argument. -/
theorem ev_prim1 {P : Program} {env : List Value} {p : Prim} {a : Expr} {x v : Value}
    (hx : Ev P env a x) (hp : primFinish p [x] [] = .next (.ret v [])) : Ev P env (.prim p [a]) v := by
  unfold Ev
  rw [halts_prim]
  refine ⟨.vals [x], Or.inl ⟨x, .vals [], hx, rfl, rfl⟩, ?_⟩
  simp only [JoinOut, JK.apply, hp, HaltsS]
  exact .done rfl

theorem ev_ite {P : Program} {env : List Value} {c t e : Expr} {b : Bool} {v : Value}
    (hc : Ev P env c (.lit (.bool b))) (hb : Ev P env (if b then t else e) v) :
    Ev P env (.ite c t e) v := by
  unfold Ev
  rw [halts_iff_step]
  simp only [step]
  show Halts P (Config.pushK (.eval c env []) [Frame.iteBranch env t e]) _
  rw [halts_pushK_iff]
  refine Or.inl ⟨_, halts_fin_iff.1 hc, ?_⟩
  rw [halts_iff_step]
  simp only [step]
  exact hb

theorem ev_let {P : Program} {env : List Value} {a b : Expr} {x v : Value}
    (ha : Ev P env a x) (hb : Ev P (x :: env) b v) : Ev P env (.letE a b) v := by
  unfold Ev
  rw [halts_iff_step]
  simp only [step]
  show Halts P (Config.pushK (.eval a env []) [Frame.letBody env b]) _
  rw [halts_pushK_iff]
  refine Or.inl ⟨x, halts_fin_iff.1 ha, ?_⟩
  rw [halts_iff_step]
  simp only [step]
  exact hb

theorem ev_app {P : Program} {env : List Value} {F A : Expr} {fv av v : Value}
    (hF : Ev P env F fv) (hA : Ev P env A av) (hap : ApV P fv av v) : Ev P env (.app F A) v := by
  unfold Ev
  rw [halts_app]
  exact ⟨.vals [fv, av], Or.inl ⟨fv, .vals [av], hF, Or.inl ⟨av, .vals [], hA, rfl, rfl⟩, rfl⟩, hap⟩

/-- Applying a closure runs its body with the argument and the closure itself bound. -/
theorem apv_clo {P : Program} {cenv : List Value} {b : Expr} {av v : Value}
    (h : Ev P (av :: .clo cenv b :: cenv) b v) : ApV P (.clo cenv b) av v := h

end Noema.Parallel
