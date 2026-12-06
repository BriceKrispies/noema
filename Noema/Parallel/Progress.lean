import Noema.Parallel.Model
/-!
# Parallel schedules do not get stuck, and the sequential schedule is one of them (WG-6306)

* `pprogress`: every parallel configuration is final, or has a parallel step, or is waiting for an
  effect (a task whose next step is an effect request).  A schedule therefore never stops in the
  middle of a pure computation.
* `parallel_complete`: if the configuration computes `r` then some schedule reaches a final
  configuration with result `r`.  With `parallel_eq_sequential` this says the schedules, taken
  together, are exactly the sequential machine's behaviour: nothing is lost and nothing is added.
-/
namespace Noema.Parallel
open Noema

theorem primFinish_ne_request (p : Prim) (vs : List Value) (k : List Frame) (op : EffId) (a : Value)
    (k' : List Frame) : primFinish p vs k ≠ .request op a k' := by
  unfold primFinish
  cases hop : p.arrOp? with
  | none =>
    simp only []
    cases hm : vs.mapM Value.asLit with
    | none => simp
    | some ls => dsimp only; cases p.eval ls <;> simp
  | some op => simp only []; cases arrStep Value.ops op vs <;> simp [ArrAct.toStep]

/-- A join step never finishes the machine and never asks for an effect. -/
theorem JK.apply_cases (J : JK) (vs : List Value) (k : List Frame) :
    (∃ c, J.apply vs k = .next c) ∨ (∃ m, J.apply vs k = .failed m) ∨ (∃ w, J.apply vs k = .stuck w) := by
  cases J with
  | prim p =>
    simp only [JK.apply]
    cases h : primFinish p vs k with
    | next c => exact .inl ⟨c, rfl⟩
    | done v => exact absurd h (primFinish_ne_done _ _ _ _)
    | request op a k' => exact absurd h (primFinish_ne_request _ _ _ _ _ _)
    | failed m => exact .inr (.inl ⟨m, rfl⟩)
    | stuck w => exact .inr (.inr ⟨w, rfl⟩)
  | con t c => exact .inl ⟨_, rfl⟩
  | app =>
    simp only [JK.apply]
    match vs with
    | [] => exact .inr (.inr ⟨_, rfl⟩)
    | [fv] => exact .inr (.inr ⟨_, rfl⟩)
    | [fv, av] =>
      cases fv <;> first | exact .inl ⟨_, rfl⟩ | exact .inr (.inr ⟨_, rfl⟩)
    | _ :: _ :: _ :: _ => exact .inr (.inr ⟨_, rfl⟩)

/-- A configuration waiting for an effect: some task's next step is an effect request. -/
inductive Blocked (P : Program) : PC → Prop
  | task {c op a k} : step P c = .request op a k → Blocked P (.task c)
  | kid {J kids k kid} : kid ∈ kids → Blocked P kid → Blocked P (.join J kids k)

/-- The first part of a list that is not a finished value decides what the list can do. -/
theorem kids_progress (P : Program) :
    ∀ (as : List PC), (∀ a ∈ as, (∃ r, a.Final r) ∨ (∃ a', PStep P a a') ∨ Blocked P a) →
      (∃ vs, as = PC.fins vs) ∨ (∃ vs m rest, as = PC.fins vs ++ .failed m :: rest) ∨
      (∃ vs w rest, as = PC.fins vs ++ .stuck w :: rest) ∨ (∃ as', KStep P as as') ∨
      (∃ a ∈ as, Blocked P a)
  | [], _ => .inl ⟨[], rfl⟩
  | a :: as, h => by
    have ha := h a List.mem_cons_self
    have ht := kids_progress P as (fun b hb => h b (List.mem_cons_of_mem _ hb))
    rcases ha with ⟨r, hf⟩ | ⟨a', hs⟩ | hb
    · cases hf with
      | value =>
        rcases ht with ⟨vs, rfl⟩ | ⟨vs, m, rest, rfl⟩ | ⟨vs, w, rest, rfl⟩ | ⟨as', hk⟩ | ⟨b, hb, hbb⟩
        · exact .inl ⟨_ :: vs, rfl⟩
        · exact .inr (.inl ⟨_ :: vs, m, rest, rfl⟩)
        · exact .inr (.inr (.inl ⟨_ :: vs, w, rest, rfl⟩))
        · exact .inr (.inr (.inr (.inl ⟨_, .tail hk⟩)))
        · exact .inr (.inr (.inr (.inr ⟨b, List.mem_cons_of_mem _ hb, hbb⟩)))
      | failed => exact .inr (.inl ⟨[], _, as, rfl⟩)
      | stuck => exact .inr (.inr (.inl ⟨[], _, as, rfl⟩))
    · exact .inr (.inr (.inr (.inl ⟨_, .head hs⟩)))
    · exact .inr (.inr (.inr (.inr ⟨a, List.mem_cons_self, hb⟩)))

mutual
theorem pprogress (P : Program) : ∀ pc : PC, (∃ r, pc.Final r) ∨ (∃ pc', PStep P pc pc') ∨ Blocked P pc
  | .task c => by
    cases hs : step P c with
    | next c' => exact .inr (.inl ⟨_, .seq hs⟩)
    | done v => rw [eq_fin_of_done hs]; exact .inl ⟨_, .value⟩
    | failed m => exact .inr (.inl ⟨_, .failTask hs⟩)
    | stuck w => exact .inr (.inl ⟨_, .stuckTask hs⟩)
    | request op a k => exact .inr (.inr (.task hs))
  | .failed m => .inl ⟨_, .failed⟩
  | .stuck w => .inl ⟨_, .stuck⟩
  | .join J kids k => by
    have := kids_progress P kids (pprogress_all P kids)
    rcases this with ⟨vs, rfl⟩ | ⟨vs, m, rest, rfl⟩ | ⟨vs, w, rest, rfl⟩ | ⟨kids', hk⟩ | ⟨b, hb, hbb⟩
    · rcases JK.apply_cases J vs k with ⟨c, hc⟩ | ⟨m, hc⟩ | ⟨w, hc⟩
      · exact .inr (.inl ⟨_, .joinNext hc⟩)
      · exact .inr (.inl ⟨_, .joinFailed hc⟩)
      · exact .inr (.inl ⟨_, .joinStuck hc⟩)
    · exact .inr (.inl ⟨_, .cancelFailed⟩)
    · exact .inr (.inl ⟨_, .cancelStuck⟩)
    · exact .inr (.inl ⟨_, .kid hk⟩)
    · exact .inr (.inr (.kid hb hbb))

theorem pprogress_all (P : Program) :
    ∀ (as : List PC), ∀ a ∈ as, (∃ r, a.Final r) ∨ (∃ a', PStep P a a') ∨ Blocked P a
  | [] => fun a h => by simp at h
  | b :: bs => fun a h => by
    rcases List.mem_cons.1 h with e | h'
    · rw [e]; exact pprogress P b
    · exact pprogress_all P bs a h'
end

/-! ## Completeness: the sequential run is a schedule -/

/-- Any number of steps of one part. -/
inductive KStar (P : Program) : List PC → List PC → Prop
  | refl (as) : KStar P as as
  | step {a b c} : KStep P a b → KStar P b c → KStar P a c

theorem KStar.trans {P : Program} {a b c : List PC} (h : KStar P a b) (h' : KStar P b c) : KStar P a c := by
  induction h with
  | refl => exact h'
  | step hs _ ih => exact .step hs (ih h')

theorem KStar.head {P : Program} {a a' : PC} {as : List PC} (h : PStar P a a') :
    KStar P (a :: as) (a' :: as) := by
  induction h with
  | refl => exact .refl _
  | step hs _ ih => exact .step (.head hs) ih

theorem KStar.tail {P : Program} {a : PC} {as as' : List PC} (h : KStar P as as') :
    KStar P (a :: as) (a :: as') := by
  induction h with
  | refl => exact .refl _
  | step hs _ ih => exact .step (.tail hs) ih

theorem pstar_join {P : Program} {J : JK} {k : List Frame} {kids kids' : List PC}
    (h : KStar P kids kids') : PStar P (.join J kids k) (.join J kids' k) := by
  induction h with
  | refl => exact .refl _
  | step hs _ ih => exact .step (.kid hs) ih

/-- A task that halts is driven to its result by sequential steps. -/
theorem task_complete {P : Program} {c : Config} {r : Res} (h : Halts P c r) :
    ∃ pc', PStar P (.task c) pc' ∧ pc'.Final r := by
  induction h with
  | done hs => rw [eq_fin_of_done hs]; exact ⟨_, .refl _, .value⟩
  | failed hs => exact ⟨_, .step (.failTask hs) (.refl _), .failed⟩
  | stuck hs => exact ⟨_, .step (.stuckTask hs) (.refl _), .stuck⟩
  | next hs _ ih =>
    obtain ⟨pc', h1, h2⟩ := ih
    exact ⟨pc', .step (.seq hs) h1, h2⟩

mutual
/-- **Completeness**: whatever a configuration computes, some schedule reaches it. -/
theorem parallel_complete (P : Program) : ∀ (pc : PC) (r : Res), PHalts P pc r →
    ∃ pc', PStar P pc pc' ∧ pc'.Final r
  | .task c, r, h => task_complete h
  | .failed m, r, h => by
    have : r = .failed m := h
    subst this; exact ⟨_, .refl _, .failed⟩
  | .stuck w, r, h => by
    have : r = .stuck w := h
    subst this; exact ⟨_, .refl _, .stuck⟩
  | .join J kids k, r, h => by
    obtain ⟨lo, hk, hj⟩ := h
    obtain ⟨kids', hs, hd⟩ := pevs_drive P kids lo hk
    cases lo with
    | vals vs =>
      subst hd
      have h1 := pstar_join (J := J) (k := k) hs
      rcases JK.apply_cases J vs k with ⟨c, hc⟩ | ⟨m, hc⟩ | ⟨w, hc⟩
      · simp only [JoinOut, hc, HaltsS] at hj
        obtain ⟨pc', h2, h3⟩ := task_complete hj
        exact ⟨pc', h1.trans (.step (.joinNext hc) h2), h3⟩
      · simp only [JoinOut, hc, HaltsS] at hj
        subst hj
        exact ⟨_, h1.trans (.step (.joinFailed hc) (.refl _)), .failed⟩
      · simp only [JoinOut, hc, HaltsS] at hj
        subst hj
        exact ⟨_, h1.trans (.step (.joinStuck hc) (.refl _)), .stuck⟩
    | failed m =>
      obtain ⟨vs, rest, rfl⟩ := hd
      simp only [JoinOut] at hj; subst hj
      exact ⟨_, (pstar_join (J := J) (k := k) hs).trans (.step .cancelFailed (.refl _)), .failed⟩
    | stuck w =>
      obtain ⟨vs, rest, rfl⟩ := hd
      simp only [JoinOut] at hj; subst hj
      exact ⟨_, (pstar_join (J := J) (k := k) hs).trans (.step .cancelStuck (.refl _)), .stuck⟩

/-- The parts of a join can be driven, by steps of the parts, to their combined result. -/
theorem pevs_drive (P : Program) : ∀ (kids : List PC) (lo : LRes), PEvs P kids lo →
    ∃ kids', KStar P kids kids' ∧
      (match lo with
        | .vals vs => kids' = PC.fins vs
        | .failed m => ∃ vs rest, kids' = PC.fins vs ++ .failed m :: rest
        | .stuck w => ∃ vs rest, kids' = PC.fins vs ++ .stuck w :: rest)
  | [], lo, h => by
    have : lo = .vals [] := h
    subst this; exact ⟨[], .refl _, rfl⟩
  | a :: as, lo, h => by
    rcases h with ⟨v, lo', hv, hl, rfl⟩ | ⟨m, hm, rfl⟩ | ⟨w, hw, rfl⟩
    · obtain ⟨a', ha, hf⟩ := parallel_complete P a _ hv
      cases hf
      obtain ⟨kids', hs, hd⟩ := pevs_drive P as lo' hl
      refine ⟨PC.fin v :: kids', (KStar.head ha).trans (KStar.tail hs), ?_⟩
      cases lo' with
      | vals vs => subst hd; rfl
      | failed m => obtain ⟨vs, rest, rfl⟩ := hd; exact ⟨v :: vs, rest, rfl⟩
      | stuck w => obtain ⟨vs, rest, rfl⟩ := hd; exact ⟨v :: vs, rest, rfl⟩
    · obtain ⟨a', ha, hf⟩ := parallel_complete P a _ hm
      cases hf
      exact ⟨.failed m :: as, KStar.head ha, [], as, rfl⟩
    · obtain ⟨a', ha, hf⟩ := parallel_complete P a _ hw
      cases hf
      exact ⟨.stuck w :: as, KStar.head ha, [], as, rfl⟩
end

end Noema.Parallel
