import Noema.Optimize.Cert
/-!
# Bounded self-optimisation

A greedy best-improvement search over rule applications of the verified
registry (`Noema.Rewrite.registry`, which contains the normalisation rules
constant folding and `if true/false` as well as let-elimination, beta,
case-of-constructor and the integer identities), at every position of a
definition body.

Cost model (`cost`): expression size (`Noema.Rewrite.size`) plus a static
step estimate (`work`: the machine steps of one evaluation path, counting the
larger branch of an `if`/`case` and not counting function bodies).

* A step is taken only when it strictly lowers the cost (so size grows only
  when cost strictly decreases).
* Budgets (`Budget`): total rule applications over the whole search
  (`maxSteps`), definitions examined (`maxObjects`), and the size growth a
  proposal may have (`maxGrowth`).
* Trusted namespaces (`trustedNs`: `noema.`, `host.`) and the reflection
  package (`meta.`) are never examined (`eligible`).

Each `Proposal` carries the certificate (the steps taken).  Guarantees, for
every proposal of `search s b`:
* `search_cert_ok`: its certificate checks (`checkCert`), by construction;
* `search_obsEq`: hence old and new bodies are observationally equivalent
  under every program;
* `search_refs`: the new body references nothing the old one did not (no new
  authority);
* `search_cost_lt`: the cost strictly decreases;
* `search_growth`, `search_source`, `search_eligible`, `search_steps_le`:
  budgets and provenance.
-/
namespace Noema.Optimize
open Noema.Rewrite

/-! ## Cost model -/

mutual
/-- Static step estimate of evaluating an expression once. -/
def work : Expr → Nat
  | .var _ | .lit _ | .ref _ _ | .fail _ _ | .fn _ _ _ _ => 1
  | .app f a => 2 + work f + work a
  | .letE v b => 1 + work v + work b
  | .con _ _ _ as => 1 + workList as
  | .case s alts => 2 + work s + workMax alts
  | .prim _ as => 1 + workList as
  | .ite c t e => 1 + work c + Nat.max (work t) (work e)
  | .perform _ a => 1 + work a
def workList : List Expr → Nat
  | [] => 0
  | e :: es => work e + workList es
def workMax : List Expr → Nat
  | [] => 0
  | e :: es => Nat.max (work e) (workMax es)
end

/-- The cost model: size plus static step estimate. -/
def cost (e : Expr) : Nat := size e + work e

/-! ## Positions -/

mutual
/-- Every position of an expression, as `applyAt` paths. -/
def paths : Expr → List (List Nat)
  | .fn _ _ _ b => [] :: (paths b).map (0 :: ·)
  | .app f a => [] :: ((paths f).map (0 :: ·) ++ (paths a).map (1 :: ·))
  | .letE v b => [] :: ((paths v).map (0 :: ·) ++ (paths b).map (1 :: ·))
  | .con _ _ _ as => [] :: pathsList 0 as
  | .case s alts => [] :: ((paths s).map (0 :: ·) ++ pathsList 1 alts)
  | .prim _ as => [] :: pathsList 0 as
  | .ite c t e => [] :: ((paths c).map (0 :: ·) ++ (paths t).map (1 :: ·) ++ (paths e).map (2 :: ·))
  | .perform _ a => [] :: (paths a).map (0 :: ·)
  | _ => [[]]
def pathsList (i : Nat) : List Expr → List (List Nat)
  | [] => []
  | e :: es => (paths e).map (i :: ·) ++ pathsList (i + 1) es
end

/-! ## One step -/

def ruleNames : List String := registry.map (·.name)

/-- Every successful application of a registered rule (looked up by name, as
the certificate checker does) at every position. -/
def candidates (e : Expr) : List (Step × Expr) :=
  (paths e).flatMap fun p => ruleNames.filterMap fun n =>
    match findRule? n with
    | some r => (r.applyAt p e).map fun e' => ((n, p), e')
    | none => none

/-- Resolve names once, preserving registry order and the certificate checker's
first-match semantics even if a name occurs more than once. -/
private def resolvedRules : List (String × RewriteRule) :=
  ruleNames.filterMap fun n => (findRule? n).map (n, ·)

/-- Compiled search shares the resolved rules across all positions and bodies. -/
def candidatesResolved (e : Expr) : List (Step × Expr) :=
  (paths e).flatMap fun p => resolvedRules.filterMap fun (n, r) =>
    (r.applyAt p e).map fun e' => ((n, p), e')

/-- The full ordered list agrees, including every step and rewritten body. -/
@[csimp] theorem candidates_eq_candidatesResolved : candidates = candidatesResolved := by
  funext e
  unfold candidates candidatesResolved resolvedRules
  apply congrArg (fun f => (paths e).flatMap f)
  funext p
  rw [List.filterMap_filterMap]
  apply congrArg (fun f => ruleNames.filterMap f)
  funext n
  cases findRule? n <;> rfl

theorem mem_candidates {e : Expr} {x : Step × Expr} (h : x ∈ candidates e) :
    replay e [x.1] = some x.2 := by
  obtain ⟨⟨n, p⟩, e'⟩ := x
  simp only [candidates, List.mem_flatMap, List.mem_filterMap] at h
  obtain ⟨_, _, n', _, hn⟩ := h
  split at hn
  · next r hr =>
    simp only [Option.map_eq_some_iff, Prod.mk.injEq] at hn
    obtain ⟨e'', he, ⟨rfl, rfl⟩, rfl⟩ := hn
    simp [replay, hr, he]
  · cases hn

/-- The cheapest candidate. -/
def minCost : List (Step × Expr) → Option (Step × Expr)
  | [] => none
  | x :: xs =>
    match minCost xs with
    | none => some x
    | some y => if cost y.2 < cost x.2 then some y else some x

theorem minCost_mem : ∀ {l : List (Step × Expr)} {x : Step × Expr}, minCost l = some x → x ∈ l
  | [], _, h => by simp [minCost] at h
  | y :: ys, x, h => by
    simp only [minCost] at h
    split at h
    · cases h; exact List.mem_cons_self
    · next z hz =>
      split at h
      · cases h; exact List.mem_cons_of_mem _ (minCost_mem hz)
      · cases h; exact List.mem_cons_self

/-- The best strictly cost-lowering step, if any. -/
def bestStep (e : Expr) : Option (Step × Expr) :=
  minCost ((candidates e).filter fun c => decide (cost c.2 < cost e))

theorem bestStep_spec {e e' : Expr} {s : Step} (h : bestStep e = some (s, e')) :
    replay e [s] = some e' ∧ cost e' < cost e := by
  have hm := List.mem_filter.1 (minCost_mem h)
  exact ⟨mem_candidates hm.1, of_decide_eq_true hm.2⟩

/-! ## Greedy improvement -/

/-- At most `k` best-improvement steps. -/
def improve : Nat → Expr → Expr × List Step
  | 0, e => (e, [])
  | k + 1, e =>
    match bestStep e with
    | none => (e, [])
    | some (s, e') => ((improve k e').1, s :: (improve k e').2)

theorem replay_cons {e e' : Expr} {s : Step} (h : replay e [s] = some e') (rest : List Step) :
    replay e (s :: rest) = replay e' rest := by
  obtain ⟨n, p⟩ := s
  simp only [replay] at h ⊢
  split at h
  · cases h
  · split at h
    · cases h
    · next e₁ he => simp only [Option.some.injEq] at h; subst h; simp [*]

theorem improve_replay : ∀ (k : Nat) (e : Expr), replay e (improve k e).2 = some (improve k e).1
  | 0, e => rfl
  | k + 1, e => by
    simp only [improve]
    split
    · rfl
    · next s e' hb =>
      rw [replay_cons (bestStep_spec hb).1]
      exact improve_replay k e'

theorem improve_cost_le : ∀ (k : Nat) (e : Expr), cost (improve k e).1 ≤ cost e
  | 0, e => Nat.le_refl _
  | k + 1, e => by
    simp only [improve]
    split
    · exact Nat.le_refl _
    · next s e' hb =>
      exact Nat.le_trans (improve_cost_le k e') (Nat.le_of_lt (bestStep_spec hb).2)

theorem improve_steps_le : ∀ (k : Nat) (e : Expr), (improve k e).2.length ≤ k
  | 0, e => Nat.le_refl _
  | k + 1, e => by
    simp only [improve]
    split
    · exact Nat.zero_le _
    · next s e' _ => simpa using improve_steps_le k e'

/-! ## Search over a snapshot -/

structure Budget where
  /-- Total rule applications over the whole search. -/
  maxSteps : Nat := 256
  /-- Definitions examined. -/
  maxObjects : Nat := 1024
  /-- Size growth a proposal may have (steps always strictly lower the cost). -/
  maxGrowth : Nat := 0
  deriving Repr, Inhabited, DecidableEq

/-- A proposed rewrite of one definition body, with its certificate. -/
structure Proposal where
  id : ObjId
  oldBody : Expr
  newBody : Expr
  steps : List Step
  costBefore : Nat
  costAfter : Nat
  deriving Repr, Inhabited, DecidableEq

/-- Identities the optimiser may examine: never trusted namespaces or the
reflection package. -/
def eligible (id : ObjId) : Bool :=
  !trustedNs id && !id.startsWith "meta." && !id.startsWith "host."

/-- Eligible definitions of a snapshot, with their bodies. -/
def targets (s : Snapshot) : List (ObjId × Expr) :=
  s.entries.filterMap fun e =>
    match e.2 with
    | .defn d => if eligible e.1 then some (e.1, d.body) else none
    | _ => none

def searchGo (b : Budget) : Nat → List (ObjId × Expr) → List Proposal
  | _, [] => []
  | fuel, (id, body) :: rest =>
    let r := improve fuel body
    if decide (cost r.1 < cost body) && decide (size r.1 ≤ size body + b.maxGrowth) then
      { id, oldBody := body, newBody := r.1, steps := r.2, costBefore := cost body, costAfter := cost r.1 } ::
        searchGo b (fuel - r.2.length) rest
    else searchGo b fuel rest

/-- Proposals for a snapshot within the budgets. -/
def search (s : Snapshot) (b : Budget) : List Proposal :=
  searchGo b b.maxSteps ((targets s).take b.maxObjects)

/-- What every proposal of `searchGo` satisfies. -/
structure GoodProposal (b : Budget) (l : List (ObjId × Expr)) (p : Proposal) : Prop where
  source : (p.id, p.oldBody) ∈ l
  replay : replay p.oldBody p.steps = some p.newBody
  costBefore : p.costBefore = cost p.oldBody
  costAfter : p.costAfter = cost p.newBody
  lt : cost p.newBody < cost p.oldBody
  growth : size p.newBody ≤ size p.oldBody + b.maxGrowth

theorem searchGo_good (b : Budget) : ∀ (fuel : Nat) (l : List (ObjId × Expr)) (p : Proposal),
    p ∈ searchGo b fuel l → GoodProposal b l p
  | _, [], p, h => by simp [searchGo] at h
  | fuel, (id, body) :: rest, p, h => by
    simp only [searchGo] at h
    split at h
    · next hc =>
      simp only [Bool.and_eq_true, decide_eq_true_eq] at hc
      rcases List.mem_cons.1 h with rfl | h
      · exact ⟨List.mem_cons_self, improve_replay fuel body, rfl, rfl, hc.1, hc.2⟩
      · have g := searchGo_good b _ rest p h
        exact { g with source := List.mem_cons_of_mem _ g.source }
    · have g := searchGo_good b _ rest p h
      exact { g with source := List.mem_cons_of_mem _ g.source }

theorem searchGo_steps_le (b : Budget) : ∀ (fuel : Nat) (l : List (ObjId × Expr)),
    ((searchGo b fuel l).map fun p => p.steps.length).sum ≤ fuel
  | _, [] => by simp [searchGo]
  | fuel, (id, body) :: rest => by
    simp only [searchGo]
    split
    · have h1 := improve_steps_le fuel body
      have h2 := searchGo_steps_le b (fuel - (improve fuel body).2.length) rest
      simp only [List.map_cons, List.sum_cons]
      omega
    · exact searchGo_steps_le b fuel rest

theorem mem_targets {s : Snapshot} {id : ObjId} {body : Expr} (h : (id, body) ∈ targets s) :
    eligible id = true ∧ ∃ d : DefDecl, (id, SemObject.defn d) ∈ s.entries ∧ d.body = body := by
  simp only [targets, List.mem_filterMap] at h
  obtain ⟨⟨k, o⟩, hm, ho⟩ := h
  cases o with
  | defn d =>
    simp only at ho
    split at ho
    · next he => simp only [Option.some.injEq, Prod.mk.injEq] at ho; obtain ⟨rfl, rfl⟩ := ho; exact ⟨he, d, hm, rfl⟩
    · cases ho
  | _ => simp at ho

theorem search_good {s : Snapshot} {b : Budget} {p : Proposal} (h : p ∈ search s b) :
    GoodProposal b ((targets s).take b.maxObjects) p :=
  searchGo_good b _ _ p h

/-- **Every proposal's certificate checks** (by construction). -/
theorem search_cert_ok {s : Snapshot} {b : Budget} {p : Proposal} (h : p ∈ search s b) :
    checkCert p.oldBody p.newBody p.steps = true :=
  decide_eq_true (search_good h).replay

/-- Every proposal preserves observational equivalence under every program. -/
theorem search_obsEq {s : Snapshot} {b : Budget} {p : Proposal} (h : p ∈ search s b) (P : Program) :
    ObsEq P p.oldBody p.newBody :=
  checkCert_obsEq (search_cert_ok h) P

/-- **No new references** (hence no new authority). -/
theorem search_refs {s : Snapshot} {b : Budget} {p : Proposal} (h : p ∈ search s b) :
    ∀ x ∈ p.newBody.refs, x ∈ p.oldBody.refs :=
  checkCert_refs (search_cert_ok h)

/-- **Cost strictly decreases.** -/
theorem search_cost_lt {s : Snapshot} {b : Budget} {p : Proposal} (h : p ∈ search s b) :
    p.costAfter < p.costBefore := by
  have g := search_good h
  rw [g.costAfter, g.costBefore]; exact g.lt

/-- Size growth stays within the budget. -/
theorem search_growth {s : Snapshot} {b : Budget} {p : Proposal} (h : p ∈ search s b) :
    size p.newBody ≤ size p.oldBody + b.maxGrowth :=
  (search_good h).growth

/-- A proposal rewrites the current body of an eligible definition of the snapshot. -/
theorem search_source {s : Snapshot} {b : Budget} {p : Proposal} (h : p ∈ search s b) :
    eligible p.id = true ∧ ∃ d : DefDecl, (p.id, SemObject.defn d) ∈ s.entries ∧ d.body = p.oldBody :=
  mem_targets (List.mem_of_mem_take (search_good h).source)

/-- Trusted namespaces and the reflection package are never touched. -/
theorem search_eligible {s : Snapshot} {b : Budget} {p : Proposal} (h : p ∈ search s b) :
    trustedNs p.id = false ∧ p.id.startsWith "meta." = false := by
  have he := (search_source h).1
  simp only [eligible, Bool.and_eq_true, Bool.not_eq_true'] at he
  exact ⟨he.1.1, he.1.2⟩

/-- The total number of rule applications is within `maxSteps`. -/
theorem search_steps_le (s : Snapshot) (b : Budget) :
    ((search s b).map fun p => p.steps.length).sum ≤ b.maxSteps :=
  searchGo_steps_le b _ _

end Noema.Optimize
