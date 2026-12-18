import Noema.Ingest.NatTranslation
import Noema.Ingest.Translation

/-!
# From arithmetic IR declarations to executable definitions

The target of each proof is the object produced by `IngestDecl.toObject`.
Translation and name resolution depend only on the syntax and binder names.
Their unique outputs therefore work for every input and every program that
contains the resulting definition.
-/
namespace Noema.Ingest
open Noema.Parallel

/-- Reuse a fixed translation in the actual closure environment of each call. -/
private theorem ev_translated {pre : String} {sg : Sig} {term : IngestTerm} {named : NExpr}
    {ctx : List String} {e : Expr} {ρ : String → Option Nat} {n : Nat} {env : List Value}
    (P : Program) (ht : term.tr pre sg [] = .ok named) (hd : named.toDB ctx = .ok e)
    (h : NatMeaning ρ term n) (henv : NatEnvMatches ρ ctx env) :
    Ev P env (e.substTy []) (natValue n) := by
  obtain ⟨_, _, ht', hd', he⟩ := nat_translation pre sg [] P h henv
  rw [ht] at ht'
  cases ht'
  rw [hd] at hd'
  cases hd'
  exact he

private theorem unary_env (x : String) (n : Nat) (self : Value) :
    NatEnvMatches (fun y => if y = x then some n else none) [x, "$self"] [natValue n, self] := by
  intro y m _ h
  dsimp only at h
  split at h
  · next hy => subst y; cases h; exact ⟨0, by simp [lookupIdx], rfl⟩
  · contradiction

/-- The translated unary body evaluates at every natural argument, independently
of the closure occupying the self slot. -/
theorem nat_unary_body (pre name x : String) (sg : Sig) (term : IngestTerm) (f : Nat → Nat)
    (h : ∀ n, NatMeaning (fun y => if y = x then some n else none) term (f n)) :
    ∃ e : Expr, (IngestDecl.func name [] [(x, .nat)] .nat term).toObject pre sg =
      .ok (objId pre name, .defn ⟨0, .arrow .int [] .int, .fn .int [] .int e⟩) ∧
      ∀ P n self, Ev P [natValue n, self] (e.substTy []) (natValue (f n)) := by
  obtain ⟨named, e, ht, hd, _⟩ :=
    nat_translation pre sg [] Snapshot.empty.toProgram (h 0) (unary_env x 0 (.lit .unit))
  refine ⟨e, ?_, ?_⟩
  · rw [IngestDecl.toObject, ht]
    simp only [List.mapM_cons, List.mapM_nil, IngestTy.toTy, pure, bind, Except.bind, Except.pure,
      List.map_cons, List.map_nil, curryFn, arrows, NExpr.toDB, hd]
    rfl
  · intro P n self
    exact ev_translated P ht hd (h n) (unary_env x n self)

/-- A single stored object implements `f` for all inputs. The only program premise
is lookup of that very object at the identifier assigned by the translator. -/
theorem nat_unary_translation (pre name x : String) (sg : Sig) (term : IngestTerm) (f : Nat → Nat)
    (h : ∀ n, NatMeaning (fun y => if y = x then some n else none) term (f n)) :
    ∃ d : DefDecl, (IngestDecl.func name [] [(x, .nat)] .nat term).toObject pre sg =
      .ok (objId pre name, .defn d) ∧
      ∀ P : Program, P.def? (objId pre name) = some d → ∀ n,
        ∃ fuel, (run P fuel (callConfig (objId pre name) [natValue n])).1 = .value (natValue (f n)) := by
  obtain ⟨e, lower, body⟩ := nat_unary_body pre name x sg term f h
  refine ⟨_, lower, ?_⟩
  intro P hp n
  exact unary_run hp (body := e.substTy []) (a := .int) (b := .int) rfl (body P n _)

private theorem binary_env {x : String} (hx : x ≠ "$self") (y : String) (n m : Nat)
    (inner outer : Value) :
    NatEnvMatches (fun z => if z = y then some m else if z = x then some n else none)
      [y, "$self", x, "$self"] [natValue m, inner, natValue n, outer] := by
  intro z k _ h
  dsimp only at h
  split at h
  · next hy => subst z; cases h; exact ⟨0, by simp [lookupIdx], rfl⟩
  · next hy =>
    split at h
    · next hz => subst z; cases h; exact ⟨2, by simp [lookupIdx, hy, hx], rfl⟩
    · contradiction

/-- Lower once and evaluate the resulting body in any matching curried
environment. Neither self slot is available as a source variable. -/
theorem nat_binary_body (pre name x y : String) (sg : Sig) (term : IngestTerm)
    (f : Nat → Nat → Nat) (hx : x ≠ "$self")
    (h : ∀ n m, NatMeaning (fun z => if z = y then some m else if z = x then some n else none)
      term (f n m)) :
    ∃ e : Expr, (IngestDecl.func name [] [(x, .nat), (y, .nat)] .nat term).toObject pre sg =
      .ok (objId pre name, .defn ⟨0, .arrow .int [] (.arrow .int [] .int),
        .fn .int [] (.arrow .int [] .int) (.fn .int [] .int e)⟩) ∧
      ∀ P n m inner outer, Ev P [natValue m, inner, natValue n, outer] (e.substTy []) (natValue (f n m)) := by
  obtain ⟨named, e, ht, hd, _⟩ := nat_translation pre sg [] Snapshot.empty.toProgram (h 0 0)
    (binary_env hx y 0 0 (.lit .unit) (.lit .unit))
  refine ⟨e, ?_, ?_⟩
  · rw [IngestDecl.toObject, ht]
    simp only [List.mapM_cons, List.mapM_nil, IngestTy.toTy, pure, bind, Except.bind, Except.pure,
      List.map_cons, List.map_nil, curryFn, arrows, NExpr.toDB, hd]
    rfl
  · intro P n m inner outer
    exact ev_translated P ht hd (h n m) (binary_env hx y n m inner outer)

/-- Two curried arguments introduce two self bindings. The outer argument must
remain visible past the inner self binding. The inner argument may shadow it. -/
theorem nat_binary_translation (pre name x y : String) (sg : Sig) (term : IngestTerm)
    (f : Nat → Nat → Nat) (hx : x ≠ "$self")
    (h : ∀ n m, NatMeaning (fun z => if z = y then some m else if z = x then some n else none)
      term (f n m)) :
    ∃ d : DefDecl, (IngestDecl.func name [] [(x, .nat), (y, .nat)] .nat term).toObject pre sg =
      .ok (objId pre name, .defn d) ∧
      ∀ P : Program, P.def? (objId pre name) = some d → ∀ n m,
        ∃ fuel, (run P fuel (callConfig (objId pre name) [natValue n, natValue m])).1 =
          .value (natValue (f n m)) := by
  obtain ⟨e, lower, body⟩ := nat_binary_body pre name x y sg term f hx h
  refine ⟨_, lower, ?_⟩
  intro P hp n m
  exact binary_run hp (body := e.substTy []) (a := .int) (b := .int) (c := .int) rfl (body P n m _ _)

end Noema.Ingest
