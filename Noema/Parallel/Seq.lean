import Noema.Parallel.Context
/-!
# Sequential evaluation of independent parts is the combination of their separate results (WG-6306)

The reference machine evaluates the arguments of a primitive, the fields of a constructor, and the
function and the argument of an application one after the other, left to right, and then does one
step that consumes all of the values.  The parts do not depend on each other: each one is a
computation of its own (`Halts P (.eval e env [])`), whatever frames sit below it (`halts_pushK_iff`).

`Evs H parts lo` is the **combined result of independent parts**, given each part's own result
relation `H`: all the values in order, or the first part (from the left) that fails or gets stuck,
with the parts after it ignored.  `seq_list` proves that the machine's left-to-right evaluation of a
list is exactly this combination, and `halts_prim`, `halts_con`, `halts_app` that a whole primitive
application, constructor application and function application halts exactly when its parts' combined
result is joined by the final step (`JoinOut`).  This is what a parallel evaluation may do instead:
start all parts at once, in any order, and join.
-/
namespace Noema.Parallel
open Noema

/-- The combined result of a list of parts: their values, or the first failure or stuck state. -/
inductive LRes where
  | vals (vs : List Value)
  | failed (m : String)
  | stuck (w : String)

/-- Put one more value in front of the values of the rest (a failure of the rest stays). -/
def LRes.cons (v : Value) : LRes → LRes
  | .vals vs => .vals (v :: vs)
  | .failed m => .failed m
  | .stuck w => .stuck w

/-- Put already evaluated values in front. -/
def LRes.pre (pre : List Value) : LRes → LRes
  | .vals vs => .vals (pre ++ vs)
  | .failed m => .failed m
  | .stuck w => .stuck w

theorem LRes.pre_nil (lo : LRes) : lo.pre [] = lo := by cases lo <;> rfl

/-- **The combined result of independent parts.**  Part `a` has the result relation `H a`.  The
first part (from the left) that does not give a value decides a failure; the parts after it are not
needed. -/
def Evs {α : Type} (H : α → Res → Prop) : List α → LRes → Prop
  | [], lo => lo = .vals []
  | a :: as, lo =>
      (∃ v lo', H a (.value v) ∧ Evs H as lo' ∧ lo = lo'.cons v) ∨
      (∃ m, H a (.failed m) ∧ lo = .failed m) ∨
      (∃ w, H a (.stuck w) ∧ lo = .stuck w)

/-- How the parts are combined: the final step of a primitive application, a constructor
application, or a function application. -/
inductive JK where
  | prim (p : Prim)
  | con (t : TypeId) (c : Nat)
  | app

/-- The step that consumes the parts' values (in order), with the continuation `k`. -/
def JK.apply : JK → List Value → List Frame → Step
  | .prim p, vs, k => primFinish p vs k
  | .con t c, vs, k => .next (.ret (.con t c vs) k)
  | .app, vs, k =>
    match vs with
    | [fv, av] =>
      match fv with
      | .clo cenv b => .next (.eval b (av :: fv :: cenv) k)
      | _ => .stuck "application of a non-function"
    | _ => .stuck "application: wrong number of parts"

/-- What the join does with the parts' combined result. -/
def JoinOut (P : Program) (J : JK) (k : List Frame) : LRes → Res → Prop
  | .vals vs, r => HaltsS P (J.apply vs k) r
  | .failed m, r => r = .failed m
  | .stuck w, r => r = .stuck w

/-- The result relation of an expression evaluated by itself in `env`. -/
def HE (P : Program) (env : List Value) (e : Expr) (r : Res) : Prop := Halts P (.eval e env []) r

/-- `Evs` only looks at the parts' result relations. -/
theorem Evs_congr {α : Type} {H H' : α → Res → Prop} (hh : ∀ a r, H a r ↔ H' a r) :
    ∀ (as : List α) (lo : LRes), Evs H as lo ↔ Evs H' as lo
  | [], lo => Iff.rfl
  | a :: as, lo => by
    simp only [Evs, hh, Evs_congr hh as]

theorem Halts.value_iff_fin {P : Program} {c : Config} {v : Value} :
    Halts P c (.value v) ↔ Reach P c (.fin v) := halts_fin_iff

/-- **Sequential evaluation of a list of parts is the combination of their separate results.**
`fr done rest` is the machine's frame while a part is evaluated with `rest` still to do and the
values `done` (latest first) already known. -/
theorem seq_list (P : Program) (J : JK) (env : List Value) (fr : List Value → List Expr → Frame)
    (hfin : ∀ done v k, step P (.ret v (fr done [] :: k)) = J.apply (v :: done).reverse k)
    (hnext : ∀ done v a rest k,
      step P (.ret v (fr done (a :: rest) :: k)) = .next (.eval a env (fr (v :: done) rest :: k)))
    (k : List Frame) :
    ∀ (rest : List Expr) (a : Expr) (done : List Value) (r : Res),
      Halts P (.eval a env (fr done rest :: k)) r ↔
        ∃ lo, Evs (HE P env) (a :: rest) lo ∧ JoinOut P J k (lo.pre done.reverse) r := by
  intro rest
  induction rest with
  | nil =>
    intro a done r
    show Halts P (Config.pushK (.eval a env []) (fr done [] :: k)) r ↔ _
    rw [halts_pushK_iff]
    constructor
    · rintro (⟨v, hv, hh⟩ | ⟨m, hm, rfl⟩ | ⟨w, hw, rfl⟩)
      · refine ⟨.vals [v], Or.inl ⟨v, .vals [], halts_fin_iff.2 hv, rfl, rfl⟩, ?_⟩
        rw [halts_iff_step, hfin] at hh
        simpa [JoinOut, LRes.pre] using hh
      · exact ⟨.failed m, Or.inr (Or.inl ⟨m, hm, rfl⟩), rfl⟩
      · exact ⟨.stuck w, Or.inr (Or.inr ⟨w, hw, rfl⟩), rfl⟩
    · rintro ⟨lo, h | h | h, hj⟩
      · obtain ⟨v, lo', hv, hl', rfl⟩ := h
        simp only [Evs] at hl'; subst hl'
        refine Or.inl ⟨v, halts_fin_iff.1 hv, ?_⟩
        rw [halts_iff_step, hfin]
        simpa [JoinOut, LRes.pre, LRes.cons] using hj
      · obtain ⟨m, hm, rfl⟩ := h
        exact Or.inr (Or.inl ⟨m, hm, by simpa [JoinOut, LRes.pre] using hj⟩)
      · obtain ⟨w, hw, rfl⟩ := h
        exact Or.inr (Or.inr ⟨w, hw, by simpa [JoinOut, LRes.pre] using hj⟩)
  | cons a' rest ih =>
    intro a done r
    show Halts P (Config.pushK (.eval a env []) (fr done (a' :: rest) :: k)) r ↔ _
    rw [halts_pushK_iff]
    constructor
    · rintro (⟨v, hv, hh⟩ | ⟨m, hm, rfl⟩ | ⟨w, hw, rfl⟩)
      · rw [halts_iff_step, hnext] at hh
        have hh' : Halts P (.eval a' env (fr (v :: done) rest :: k)) r := hh
        obtain ⟨lo, hl, hj⟩ := (ih a' (v :: done) r).1 hh'
        refine ⟨lo.cons v, Or.inl ⟨v, lo, halts_fin_iff.2 hv, hl, rfl⟩, ?_⟩
        cases lo <;> simpa [JoinOut, LRes.pre, LRes.cons] using hj
      · exact ⟨.failed m, Or.inr (Or.inl ⟨m, hm, rfl⟩), rfl⟩
      · exact ⟨.stuck w, Or.inr (Or.inr ⟨w, hw, rfl⟩), rfl⟩
    · rintro ⟨lo, h | h | h, hj⟩
      · obtain ⟨v, lo', hv, hl', rfl⟩ := h
        refine Or.inl ⟨v, halts_fin_iff.1 hv, ?_⟩
        rw [halts_iff_step, hnext]
        have : Halts P (.eval a' env (fr (v :: done) rest :: k)) r := by
          refine (ih a' (v :: done) r).2 ⟨lo', hl', ?_⟩
          cases lo' <;> simpa [JoinOut, LRes.pre, LRes.cons] using hj
        exact this
      · obtain ⟨m, hm, rfl⟩ := h
        exact Or.inr (Or.inl ⟨m, hm, by simpa [JoinOut, LRes.pre] using hj⟩)
      · obtain ⟨w, hw, rfl⟩ := h
        exact Or.inr (Or.inr ⟨w, hw, by simpa [JoinOut, LRes.pre] using hj⟩)

/-- **A primitive application** halts exactly when its arguments' combined result, joined by the
primitive's step, does. -/
theorem halts_prim (P : Program) (p : Prim) (args : List Expr) (env : List Value) (k : List Frame)
    (r : Res) :
    Halts P (.eval (.prim p args) env k) r ↔
      ∃ lo, Evs (HE P env) args lo ∧ JoinOut P (.prim p) k lo r := by
  cases args with
  | nil =>
    rw [halts_iff_step]
    simp only [step, Evs]
    constructor
    · intro h; exact ⟨.vals [], rfl, h⟩
    · rintro ⟨lo, rfl, h⟩; exact h
  | cons a rest =>
    rw [halts_iff_step]
    simp only [step]
    have := seq_list P (.prim p) env (fun done rest => Frame.primArgs p done env rest)
      (fun done v k => by cases done <;> simp [step, JK.apply] ) (fun done v a rest k => by simp [step])
      k rest a [] r
    simp only [LRes.pre_nil, List.reverse_nil] at this
    simpa [HaltsS] using this

/-- **A constructor application** likewise. -/
theorem halts_con (P : Program) (t : TypeId) (ts : List Ty) (c : Nat) (args : List Expr)
    (env : List Value) (k : List Frame) (r : Res) :
    Halts P (.eval (.con t ts c args) env k) r ↔
      ∃ lo, Evs (HE P env) args lo ∧ JoinOut P (.con t c) k lo r := by
  cases args with
  | nil =>
    rw [halts_iff_step]
    simp only [step, Evs]
    constructor
    · intro h; exact ⟨.vals [], rfl, h⟩
    · rintro ⟨lo, rfl, h⟩; exact h
  | cons a rest =>
    rw [halts_iff_step]
    simp only [step]
    have := seq_list P (.con t c) env (fun done rest => Frame.conArgs t c done env rest)
      (fun done v k => by simp [step, JK.apply]) (fun done v a rest k => by simp [step])
      k rest a [] r
    simp only [LRes.pre_nil, List.reverse_nil] at this
    simpa [HaltsS] using this

/-- **A function application** likewise, with the function and the argument as the two parts. -/
theorem halts_app (P : Program) (f a : Expr) (env : List Value) (k : List Frame) (r : Res) :
    Halts P (.eval (.app f a) env k) r ↔
      ∃ lo, Evs (HE P env) [f, a] lo ∧ JoinOut P .app k lo r := by
  rw [halts_iff_step]
  simp only [step]
  show Halts P (Config.pushK (.eval f env []) (Frame.appArg env a :: k)) r ↔ _
  rw [halts_pushK_iff]
  constructor
  · rintro (⟨fv, hf, hh⟩ | ⟨m, hm, rfl⟩ | ⟨w, hw, rfl⟩)
    · rw [halts_iff_step] at hh
      simp only [step] at hh
      have hh' : Halts P (Config.pushK (.eval a env []) (Frame.appFun fv :: k)) r := hh
      rw [halts_pushK_iff] at hh'
      rcases hh' with ⟨av, ha, h3⟩ | ⟨m, hm, rfl⟩ | ⟨w, hw, rfl⟩
      · refine ⟨.vals [fv, av], Or.inl ⟨fv, .vals [av], halts_fin_iff.2 hf, ?_, rfl⟩, ?_⟩
        · exact Or.inl ⟨av, .vals [], halts_fin_iff.2 ha, rfl, rfl⟩
        · rw [halts_iff_step] at h3
          simp only [step] at h3
          cases fv <;> simpa [JoinOut, JK.apply, HaltsS] using h3
      · exact ⟨.failed m, Or.inl ⟨fv, .failed m, halts_fin_iff.2 hf,
          Or.inr (Or.inl ⟨m, hm, rfl⟩), rfl⟩, rfl⟩
      · exact ⟨.stuck w, Or.inl ⟨fv, .stuck w, halts_fin_iff.2 hf,
          Or.inr (Or.inr ⟨w, hw, rfl⟩), rfl⟩, rfl⟩
    · exact ⟨.failed m, Or.inr (Or.inl ⟨m, hm, rfl⟩), rfl⟩
    · exact ⟨.stuck w, Or.inr (Or.inr ⟨w, hw, rfl⟩), rfl⟩
  · rintro ⟨lo, h | h | h, hj⟩
    · obtain ⟨fv, lo', hf, hl', rfl⟩ := h
      refine Or.inl ⟨fv, halts_fin_iff.1 hf, ?_⟩
      rw [halts_iff_step]
      simp only [step]
      show Halts P (Config.pushK (.eval a env []) (Frame.appFun fv :: k)) r
      rw [halts_pushK_iff]
      rcases hl' with ⟨av, lo'', ha, hl'', rfl⟩ | ⟨m, hm, rfl⟩ | ⟨w, hw, rfl⟩
      · simp only [Evs] at hl''; subst hl''
        refine Or.inl ⟨av, halts_fin_iff.1 ha, ?_⟩
        rw [halts_iff_step]
        simp only [step]
        cases fv <;> simpa [JoinOut, JK.apply, HaltsS, LRes.cons] using hj
      · exact Or.inr (Or.inl ⟨m, hm, by simpa [JoinOut, LRes.cons] using hj⟩)
      · exact Or.inr (Or.inr ⟨w, hw, by simpa [JoinOut, LRes.cons] using hj⟩)
    · obtain ⟨m, hm, rfl⟩ := h
      exact Or.inr (Or.inl ⟨m, hm, by simpa [JoinOut] using hj⟩)
    · obtain ⟨w, hw, rfl⟩ := h
      exact Or.inr (Or.inr ⟨w, hw, by simpa [JoinOut] using hj⟩)

end Noema.Parallel
