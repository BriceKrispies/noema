import Noema.Ingest.IR
import Noema.Ingest.PrimitiveSemantics

/-!
# Natural arithmetic from ingestion terms to reference evaluation

The source judgement uses Lean's natural-number operations. Its variables
exclude the temporary named `$a`, which the translator introduces around the
second operand of subtraction, division and remainder. The temporary `$b`
scopes only over the generated guard and its branches.
-/
namespace Noema.Ingest
open Noema.Parallel

/-- Source meaning of the natural arithmetic fragment of the ingestion IR. -/
inductive NatMeaning : (String → Option Nat) → IngestTerm → Nat → Prop where
  | var (h : ρ x = some n) (hx : x ≠ "$a") : NatMeaning ρ (.var x) n
  | natLit : NatMeaning ρ (.natLit n) n
  | add : NatMeaning ρ a m → NatMeaning ρ b n → NatMeaning ρ (.prim "Nat.add" [a, b]) (m + n)
  | mul : NatMeaning ρ a m → NatMeaning ρ b n → NatMeaning ρ (.prim "Nat.mul" [a, b]) (m * n)
  | sub : NatMeaning ρ a m → NatMeaning ρ b n → NatMeaning ρ (.prim "Nat.sub" [a, b]) (m - n)
  | div : NatMeaning ρ a m → NatMeaning ρ b n → NatMeaning ρ (.prim "Nat.div" [a, b]) (m / n)
  | mod : NatMeaning ρ a m → NatMeaning ρ b n → NatMeaning ρ (.prim "Nat.mod" [a, b]) (m % n)
  | letE : NatMeaning ρ a m → NatMeaning (fun y => if y = x then some m else ρ y) b n →
      NatMeaning ρ (.letE x a b) n

/-- Each usable source variable resolves to its value in the machine environment. -/
def NatEnvMatches (ρ : String → Option Nat) (ctx : List String) (env : List Value) : Prop :=
  ∀ x n, x ≠ "$a" → ρ x = some n →
    ∃ i, lookupIdx x ctx 0 = some i ∧ env[i]? = some (natValue n)

private theorem lookup_succ (x : String) (ctx : List String) (i : Nat) :
    lookupIdx x ctx (i + 1) = (lookupIdx x ctx i).map Nat.succ := by
  induction ctx generalizing i with
  | nil => rfl
  | cons y ys ih =>
    by_cases h : x = y
    · simp [lookupIdx, h]
    · simp only [lookupIdx, h, ↓reduceIte, ih (i + 1)]

private theorem lookup_under {x y : String} {ctx : List String} {i : Nat}
    (hne : x ≠ y) (hi : lookupIdx x ctx 0 = some i) :
    lookupIdx x (y :: ctx) 0 = some (i + 1) := by
  rw [lookupIdx, ite_eq_right hne, lookup_succ, hi]
  rfl

private theorem NatEnvMatches.temp {ρ : String → Option Nat} {ctx : List String} {env : List Value}
    (h : NatEnvMatches ρ ctx env) (v : Value) : NatEnvMatches ρ ("$a" :: ctx) (v :: env) := by
  intro x n hx hn
  obtain ⟨i, hi, hv⟩ := h x n hx hn
  exact ⟨i + 1, lookup_under hx hi, by simpa using hv⟩

private theorem NatEnvMatches.bind {ρ : String → Option Nat} {ctx : List String} {env : List Value}
    (h : NatEnvMatches ρ ctx env) (x : String) (m : Nat) :
    NatEnvMatches (fun y => if y = x then some m else ρ y) (x :: ctx) (natValue m :: env) := by
  intro y n hy hn
  by_cases he : y = x
  · simp only [he, ↓reduceIte, Option.some.injEq] at hn
    exact ⟨0, by simp [lookupIdx, he], by simp [hn]⟩
  · simp only [he, ↓reduceIte] at hn
    obtain ⟨i, hi, hv⟩ := h y n hy hn
    exact ⟨i + 1, lookup_under he hi, by simpa using hv⟩

private theorem tr_pair {pre op : String} {sg : Sig} {tps : List String}
    {a b : IngestTerm} {na nb : NExpr}
    (ha : a.tr pre sg tps = .ok na) (hb : b.tr pre sg tps = .ok nb) :
    (IngestTerm.prim op [a, b]).tr pre sg tps = trPrim op [na, nb] := by
  rw [IngestTerm.tr, IngestTerm.trList, ha, IngestTerm.trList, hb, IngestTerm.trList]
  rfl

private theorem db_pair {ctx : List String} {a b : NExpr} {ea eb : Expr} (p : Prim)
    (ha : a.toDB ctx = .ok ea) (hb : b.toDB ctx = .ok eb) :
    (NExpr.prim p [a, b]).toDB ctx = .ok (.prim p [ea, eb]) := by
  rw [NExpr.toDB, NExpr.toDBList, ha, NExpr.toDBList, hb, NExpr.toDBList]
  rfl

private theorem db_let {ctx : List String} {a b : NExpr} {ea eb : Expr} {x : String}
    (ha : a.toDB ctx = .ok ea) (hb : b.toDB (x :: ctx) = .ok eb) :
    (NExpr.letE x a b).toDB ctx = .ok (.letE ea eb) := by
  rw [NExpr.toDB, ha, hb]
  rfl

/-- Translation, name resolution and reference evaluation succeed for every
derivation of the source meaning, in any matching environment. -/
theorem nat_translation (pre : String) (sg : Sig) (tps : List String) (P : Program)
    {ρ : String → Option Nat} {ctx : List String} {env : List Value} {term : IngestTerm} {n : Nat}
    (h : NatMeaning ρ term n) (henv : NatEnvMatches ρ ctx env) :
    ∃ named e, term.tr pre sg tps = .ok named ∧ named.toDB ctx = .ok e ∧
      Ev P env (e.substTy []) (natValue n) := by
  induction h generalizing ctx env with
  | var h hx =>
    obtain ⟨i, hi, hv⟩ := henv _ _ hx h
    exact ⟨.var _, .var i, rfl, by simp [NExpr.toDB, hi], ev_var hv⟩
  | natLit => exact ⟨.lit (.int _), .lit (.int _), rfl, rfl, ev_lit⟩
  | letE _ _ iha ihb =>
    obtain ⟨na, ea, ta, da, va⟩ := iha henv
    obtain ⟨nb, eb, tb, db, vb⟩ := ihb (henv.bind _ _)
    refine ⟨.letE _ na nb, .letE ea eb, ?_, db_let da db, ev_let va vb⟩
    rw [IngestTerm.tr, ta, tb]
    rfl
  | add _ _ iha ihb =>
    obtain ⟨na, ea, ta, da, va⟩ := iha henv
    obtain ⟨nb, eb, tb, db, vb⟩ := ihb henv
    exact ⟨N.add na nb, .prim .intAdd [ea, eb], (tr_pair ta tb).trans rfl,
      db_pair .intAdd da db, ev_nat_add va vb⟩
  | mul _ _ iha ihb =>
    obtain ⟨na, ea, ta, da, va⟩ := iha henv
    obtain ⟨nb, eb, tb, db, vb⟩ := ihb henv
    exact ⟨N.mul na nb, .prim .intMul [ea, eb], (tr_pair ta tb).trans rfl,
      db_pair .intMul da db, ev_nat_mul va vb⟩
  | sub _ _ iha ihb =>
    obtain ⟨na, ea, ta, da, va⟩ := iha henv
    obtain ⟨nb, eb, tb, db, vb⟩ := ihb (henv.temp (natValue _))
    exact ⟨.letE "$a" na (.letE "$b" nb (.ite (N.le (N.v "$a") (N.v "$b")) (N.int 0)
        (N.sub (N.v "$a") (N.v "$b")))),
      .letE ea (.letE eb (.ite (.prim .intLe [.var 1, .var 0]) (.lit (.int 0))
        (.prim .intSub [.var 1, .var 0]))),
      (tr_pair ta tb).trans rfl, db_let da (db_let db rfl), ev_nat_sub va vb⟩
  | div _ _ iha ihb =>
    obtain ⟨na, ea, ta, da, va⟩ := iha henv
    obtain ⟨nb, eb, tb, db, vb⟩ := ihb (henv.temp (natValue _))
    exact ⟨.letE "$a" na (.letE "$b" nb (.ite (N.eq (N.v "$b") (N.int 0)) (N.int 0)
        (.prim .intDiv [N.v "$a", N.v "$b"]))),
      .letE ea (.letE eb (.ite (.prim .intEq [.var 0, .lit (.int 0)]) (.lit (.int 0))
        (.prim .intDiv [.var 1, .var 0]))),
      (tr_pair ta tb).trans rfl, db_let da (db_let db rfl), ev_nat_div va vb⟩
  | mod _ _ iha ihb =>
    obtain ⟨na, ea, ta, da, va⟩ := iha henv
    obtain ⟨nb, eb, tb, db, vb⟩ := ihb (henv.temp (natValue _))
    exact ⟨.letE "$a" na (.letE "$b" nb (.ite (N.eq (N.v "$b") (N.int 0)) (N.v "$a")
        (.prim .intMod [N.v "$a", N.v "$b"]))),
      .letE ea (.letE eb (.ite (.prim .intEq [.var 0, .lit (.int 0)]) (.var 1)
        (.prim .intMod [.var 1, .var 0]))),
      (tr_pair ta tb).trans rfl, db_let da (db_let db rfl), ev_nat_mod va vb⟩

end Noema.Ingest
