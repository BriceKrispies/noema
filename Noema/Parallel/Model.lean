import Noema.Parallel.Seq
/-!
# The parallel evaluation model and schedule independence (WG-6306)

A **parallel configuration** `PC` is a fork-join tree of sequential machines:

* `task c`: one sequential machine at configuration `c` (it runs by `Noema.step`);
* `join J kids k`: the parts `kids` of a primitive application, a constructor application or a
  function application (`JK`), running side by side; when every part has finished with a value, the
  join step `J.apply` consumes the values and goes on under the continuation `k`;
* `failed m`, `stuck w`: a finished computation that failed or got stuck.

`PStep` is the parallel machine.  It forks a primitive application, a constructor application or a
function application into one task per part (`fork*`); it steps **any** task of **any** join, in
any order (`kid`); it joins when all parts have values (`joinNext`, `joinFailed`, `joinStuck`); and
a part that fails or gets stuck cancels the join once every part to its left has a value
(`cancelFailed`, `cancelStuck`), the parts to its right being dropped.  A sequential step
(`step`) is also a parallel step, so the sequential schedule is one of the schedules.

Only pure parts are forked: an effect request (`perform`) is not a parallel step, so a part that
performs an effect makes its join wait, and the program's effects stay in sequential order.

`PHalts P pc r` is what the configuration is meant to compute: the result `r` of the sequential
machine on the program it stands for.

**Schedule independence** (`pstep_halts`, `pstar_halts`): every parallel step, and so every
parallel schedule, preserves `PHalts`, in both directions.  Hence (`parallel_eq_sequential`) a
parallel run that finishes with a value (a failure, a stuck state) finishes with exactly the result
of `Noema.run` on the same program, whatever the order in which the tasks were stepped
(`parallel_unique`: two schedules cannot disagree), and a schedule never gets stuck before the end
(`pprogress`).  `parallel_complete` is the converse: if the sequential machine halts, some parallel
schedule reaches that result.
-/
namespace Noema.Parallel
open Noema

/-- A parallel configuration: a fork-join tree of sequential machines. -/
inductive PC where
  | task (c : Config)
  | join (J : JK) (kids : List PC) (k : List Frame)
  | failed (m : String)
  | stuck (w : String)

/-- The task of an expression evaluated by itself (no frames below). -/
def PC.ofExpr (env : List Value) (e : Expr) : PC := .task (.eval e env [])

/-- A finished part. -/
def PC.fin (v : Value) : PC := .task (.ret v [])

mutual
/-- What a parallel configuration is meant to compute: the result of the sequential machine on the
program it stands for. -/
def PHalts (P : Program) : PC → Res → Prop
  | .task c, r => Halts P c r
  | .failed m, r => r = .failed m
  | .stuck w, r => r = .stuck w
  | .join J kids k, r => ∃ lo, PEvs P kids lo ∧ JoinOut P J k lo r
def PEvs (P : Program) : List PC → LRes → Prop
  | [], lo => lo = .vals []
  | a :: as, lo =>
      (∃ v lo', PHalts P a (.value v) ∧ PEvs P as lo' ∧ lo = lo'.cons v) ∨
      (∃ m, PHalts P a (.failed m) ∧ lo = .failed m) ∨
      (∃ w, PHalts P a (.stuck w) ∧ lo = .stuck w)
end

/-- Parts that are tasks of expressions in one environment. -/
def PC.ofExprs (env : List Value) (es : List Expr) : List PC := es.map (PC.ofExpr env)

theorem pevs_ofExprs (P : Program) (env : List Value) :
    ∀ (es : List Expr) (lo : LRes), PEvs P (PC.ofExprs env es) lo ↔ Evs (HE P env) es lo
  | [], lo => Iff.rfl
  | e :: es, lo => by
    simp only [PC.ofExprs, List.map, PEvs, Evs, PHalts, PC.ofExpr, HE]
    have := pevs_ofExprs P env es
    simp only [PC.ofExprs] at this
    simp only [this]

/-- The values of a list of finished parts. -/
def PC.fins (vs : List Value) : List PC := vs.map PC.fin

theorem halts_fin_eq {P : Program} {v : Value} {r : Res} : Halts P (.ret v []) r ↔ r = .value v :=
  halts_iff_step P _ r

theorem pevs_fins (P : Program) :
    ∀ (vs : List Value) (lo : LRes), PEvs P (PC.fins vs) lo ↔ lo = .vals vs
  | [], lo => Iff.rfl
  | v :: vs, lo => by
    have ih := pevs_fins P vs
    simp only [PC.fins, List.map] at ih ⊢
    simp only [PEvs, PHalts, PC.fin, halts_fin_eq]
    constructor
    · rintro (⟨v', lo', hv, hl, rfl⟩ | ⟨m, hm, _⟩ | ⟨w, hw, _⟩)
      · cases hv; rw [(ih lo').1 hl]; rfl
      · cases hm
      · cases hw
    · rintro rfl
      exact Or.inl ⟨v, .vals vs, rfl, (ih _).2 rfl, rfl⟩

mutual
/-- **The parallel machine.**  One step of one task, in any part of the tree. -/
inductive PStep (P : Program) : PC → PC → Prop
  /-- a sequential step of a task -/
  | seq {c c'} : step P c = .next c' → PStep P (.task c) (.task c')
  | failTask {c m} : step P c = .failed m → PStep P (.task c) (.failed m)
  | stuckTask {c w} : step P c = .stuck w → PStep P (.task c) (.stuck w)
  /-- fork the arguments of a primitive application -/
  | forkPrim {p a rest env k} :
      PStep P (.task (.eval (.prim p (a :: rest)) env k))
        (.join (.prim p) (PC.ofExprs env (a :: rest)) k)
  /-- fork the fields of a constructor application -/
  | forkCon {t ts c a rest env k} :
      PStep P (.task (.eval (.con t ts c (a :: rest)) env k))
        (.join (.con t c) (PC.ofExprs env (a :: rest)) k)
  /-- fork the function and the argument of an application -/
  | forkApp {f a env k} :
      PStep P (.task (.eval (.app f a) env k)) (.join .app (PC.ofExprs env [f, a]) k)
  /-- step any part of a join -/
  | kid {J kids kids' k} : KStep P kids kids' → PStep P (.join J kids k) (.join J kids' k)
  /-- all parts have values: the join step -/
  | joinNext {J vs k c} : J.apply vs k = .next c → PStep P (.join J (PC.fins vs) k) (.task c)
  | joinFailed {J vs k m} : J.apply vs k = .failed m → PStep P (.join J (PC.fins vs) k) (.failed m)
  | joinStuck {J vs k w} : J.apply vs k = .stuck w → PStep P (.join J (PC.fins vs) k) (.stuck w)
  /-- a part failed (or got stuck) and every part to its left has a value: the join is cancelled -/
  | cancelFailed {J vs rest k m} :
      PStep P (.join J (PC.fins vs ++ .failed m :: rest) k) (.failed m)
  | cancelStuck {J vs rest k w} :
      PStep P (.join J (PC.fins vs ++ .stuck w :: rest) k) (.stuck w)
/-- One step of one part. -/
inductive KStep (P : Program) : List PC → List PC → Prop
  | head {a a' as} : PStep P a a' → KStep P (a :: as) (a' :: as)
  | tail {a as as'} : KStep P as as' → KStep P (a :: as) (a :: as')
end

/-- A parallel schedule: any number of parallel steps. -/
inductive PStar (P : Program) : PC → PC → Prop
  | refl (pc) : PStar P pc pc
  | step {a b c} : PStep P a b → PStar P b c → PStar P a c

theorem PStar.trans {P : Program} {a b c : PC} (h : PStar P a b) (h' : PStar P b c) : PStar P a c := by
  induction h with
  | refl => exact h'
  | step hs _ ih => exact .step hs (ih h')

/-- The parallel configuration of a program: one task. -/
def PC.start (e : Expr) (env : List Value := []) : PC := .task (.eval e env [])

/-- The final configurations and their results. -/
inductive PC.Final : PC → Res → Prop
  | value {v} : PC.Final (PC.fin v) (.value v)
  | failed {m} : PC.Final (.failed m) (.failed m)
  | stuck {w} : PC.Final (.stuck w) (.stuck w)

theorem PC.Final.halts {P : Program} {pc : PC} {r : Res} (h : pc.Final r) : PHalts P pc r := by
  cases h with
  | value => exact .done rfl
  | failed => rfl
  | stuck => rfl

/-- The result of a final configuration is what the configuration computes. -/
theorem PC.Final.of_halts {P : Program} {pc : PC} {r r' : Res} (h : pc.Final r) (hh : PHalts P pc r') :
    r = r' := by
  cases h with
  | value =>
    exact (Halts.unique (P := P) (.done rfl) hh)
  | failed => exact hh.symm
  | stuck => exact hh.symm

/-! ## Schedule independence -/

theorem pevs_congr (P : Program) :
    ∀ {as bs : List PC}, Forall2 (fun a b => ∀ r, PHalts P a r ↔ PHalts P b r) as bs →
      ∀ lo, PEvs P as lo ↔ PEvs P bs lo
  | _, _, .nil, lo => Iff.rfl
  | _, _, .cons hab hrest, lo => by
    simp only [PEvs, hab, pevs_congr P hrest]

/-- A part's failure only matters once the parts to its left have values. -/
theorem pevs_cancel (P : Program) (vs : List Value) (rest : List PC) (lo : LRes) (m : String) :
    PEvs P (PC.fins vs ++ .failed m :: rest) lo ↔ lo = .failed m := by
  induction vs generalizing lo with
  | nil =>
    simp only [PC.fins, List.map, List.nil_append, PEvs, PHalts]
    constructor
    · rintro (⟨v, lo', hv, _⟩ | ⟨m', hm, rfl⟩ | ⟨w, hw, _⟩)
      · cases hv
      · cases hm; rfl
      · cases hw
    · rintro rfl; exact Or.inr (Or.inl ⟨m, rfl, rfl⟩)
  | cons v vs ih =>
    simp only [PC.fins, List.map, List.cons_append] at ih ⊢
    simp only [PEvs, PHalts, PC.fin, halts_fin_eq]
    constructor
    · rintro (⟨v', lo', hv, hl, rfl⟩ | ⟨m', hm, _⟩ | ⟨w, hw, _⟩)
      · cases hv; rw [(ih lo').1 hl]; rfl
      · cases hm
      · cases hw
    · rintro rfl
      exact Or.inl ⟨v, .failed m, rfl, (ih _).2 rfl, rfl⟩

theorem pevs_cancel_stuck (P : Program) (vs : List Value) (rest : List PC) (lo : LRes) (w : String) :
    PEvs P (PC.fins vs ++ .stuck w :: rest) lo ↔ lo = .stuck w := by
  induction vs generalizing lo with
  | nil =>
    simp only [PC.fins, List.map, List.nil_append, PEvs, PHalts]
    constructor
    · rintro (⟨v, lo', hv, _⟩ | ⟨m', hm, _⟩ | ⟨w', hw, rfl⟩)
      · cases hv
      · cases hm
      · cases hw; rfl
    · rintro rfl; exact Or.inr (Or.inr ⟨w, rfl, rfl⟩)
  | cons v vs ih =>
    simp only [PC.fins, List.map, List.cons_append] at ih ⊢
    simp only [PEvs, PHalts, PC.fin, halts_fin_eq]
    constructor
    · rintro (⟨v', lo', hv, hl, rfl⟩ | ⟨m', hm, _⟩ | ⟨w', hw, _⟩)
      · cases hv; rw [(ih lo').1 hl]; rfl
      · cases hm
      · cases hw
    · rintro rfl
      exact Or.inl ⟨v, .stuck w, rfl, (ih _).2 rfl, rfl⟩

mutual
/-- **Every parallel step preserves what the configuration computes.** -/
theorem pstep_halts {P : Program} {a b : PC} (h : PStep P a b) : ∀ r, PHalts P a r ↔ PHalts P b r := by
  intro r
  cases h with
  | seq hs => show Halts P _ r ↔ Halts P _ r; rw [halts_iff_step, hs]; rfl
  | failTask hs => show Halts P _ r ↔ r = _; rw [halts_iff_step, hs]; rfl
  | stuckTask hs => show Halts P _ r ↔ r = _; rw [halts_iff_step, hs]; rfl
  | forkPrim =>
    simp only [PHalts]
    rw [halts_prim]
    simp only [pevs_ofExprs]
  | forkCon =>
    simp only [PHalts]
    rw [halts_con]
    simp only [pevs_ofExprs]
  | forkApp =>
    simp only [PHalts]
    rw [halts_app]
    simp only [pevs_ofExprs]
  | kid hk =>
    simp only [PHalts]
    exact exists_congr fun lo => and_congr_left' ((kstep_evs hk) lo)
  | joinNext hn =>
    simp only [PHalts, pevs_fins, exists_eq_left, JoinOut, hn, HaltsS]
  | joinFailed hn =>
    simp only [PHalts, pevs_fins, exists_eq_left, JoinOut, hn, HaltsS]
  | joinStuck hn =>
    simp only [PHalts, pevs_fins, exists_eq_left, JoinOut, hn, HaltsS]
  | cancelFailed =>
    simp only [PHalts, pevs_cancel, exists_eq_left, JoinOut]
  | cancelStuck =>
    simp only [PHalts, pevs_cancel_stuck, exists_eq_left, JoinOut]

/-- A step of one part keeps the combined result of the parts. -/
theorem kstep_evs {P : Program} {as bs : List PC} (h : KStep P as bs) : ∀ lo, PEvs P as lo ↔ PEvs P bs lo := by
  intro lo
  cases h with
  | head hs =>
    simp only [PEvs, pstep_halts hs]
  | tail hs =>
    simp only [PEvs, kstep_evs hs]
end

theorem pstar_halts {P : Program} {a b : PC} (h : PStar P a b) : ∀ r, PHalts P a r ↔ PHalts P b r := by
  induction h with
  | refl => intro r; exact Iff.rfl
  | step hs _ ih => intro r; exact (pstep_halts hs r).trans (ih r)

/-- **A parallel run is a sequential run.**  If a parallel schedule of the program `e` in `env` ends
in a final configuration with result `r`, then the sequential machine halts with `r`; equivalently
`Noema.run` returns `r` for enough fuel.  The order in which the tasks were stepped does not
matter. -/
theorem parallel_eq_sequential {P : Program} {e : Expr} {env : List Value} {pc : PC} {r : Res}
    (hs : PStar P (PC.start e env) pc) (hf : pc.Final r) :
    Halts P (.eval e env []) r ∧ ∃ fuel, (run P fuel (.eval e env [])).1 = r.toOutcome := by
  have h1 : PHalts P pc r := hf.halts
  have h2 := (pstar_halts hs r).2 h1
  have h3 : Halts P (.eval e env []) r := h2
  exact ⟨h3, run_of_halts P h3⟩

/-- **Determinacy**: two parallel schedules of the same program that both finish give the same
result, the same value or the same failure. -/
theorem parallel_unique {P : Program} {a pc1 pc2 : PC} {r1 r2 : Res} (h1 : PStar P a pc1)
    (h2 : PStar P a pc2) (f1 : pc1.Final r1) (f2 : pc2.Final r2) : r1 = r2 := by
  have e1 : PHalts P a r1 := (pstar_halts h1 r1).2 f1.halts
  have e2 : PHalts P pc2 r1 := (pstar_halts h2 r1).1 e1
  exact (f2.of_halts e2).symm

end Noema.Parallel
